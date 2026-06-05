import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../incoming_call_screen.dart';
import '../call_service.dart';
import 'all_call_logs_screen.dart';
import '../call_screen.dart';
import '../video_call_screen.dart';
import '../notification_service.dart';
import '../call_log_service.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  // Stream subscriptions
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _incomingCallSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _missedCallSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _notificationSub;

  // State
  bool _inCall = false;
  bool _reminderDialogOpen = false;
  String? _activeReminderId;
  Timer? _reminderTimer;
  DateTime _now = DateTime.now();
  final Set<String> _shownReminderNotificationIds = {};
  final currentUser = FirebaseAuth.instance.currentUser;
  final CallService _callService = CallService();
  final CallLogService _callLogService = CallLogService();
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final Set<String> _processedIncomingCallIds = {};
  final Set<String> _processedMissedCallIds = {};
  final Set<String> _seenNotificationIds = {};

  @override
  void initState() {
    super.initState();
    _listenForIncomingCalls();
    _listenForMissedCalls();
    _listenForCallbackMessages();
    _reminderTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _incomingCallSub?.cancel();
    _missedCallSub?.cancel();
    _notificationSub?.cancel();
    _reminderTimer?.cancel();
    super.dispose();
  }

  /// Listen for incoming calls with proper filtering and deduplication
  void _listenForIncomingCalls() {
    _incomingCallSub?.cancel();

    _incomingCallSub = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverId', isEqualTo: currentUser?.uid)
        .where('status',
            isEqualTo: 'calling') // ✅ Filter by status at Firestore level
        .snapshots()
        .listen(
      (QuerySnapshot<Map<String, dynamic>> snapshot) {
        if (!mounted) return;

        for (final doc in snapshot.docs) {
          // ✅ Deduplication: Skip if already processed
          if (_processedIncomingCallIds.contains(doc.id)) continue;
          _processedIncomingCallIds.add(doc.id);

          final data = doc.data();
          final callerName = data['callerName'] ?? 'Unknown';
          final callerEmail = data['callerEmail'] ?? '';

          NotificationService.instance.showIncomingCallNotification(
            title: 'Incoming call from $callerName',
            body: callerEmail,
            id: doc.id.hashCode,
            callStyle: true,
            payload: {
              'type': 'incoming_call',
              'callId': doc.id,
              'callerId': data['callerId'],
              'callerEmail': callerEmail,
              'callType': data['callType'] ?? 'audio',
            },
          );

          _showIncomingCallDialog(
            callerId: data['callerId'] ?? '',
            callerName: callerName,
            callerEmail: callerEmail,
            callType: data['callType'] ?? 'audio',
            callId: doc.id,
          );
        }
      },
      onError: (error) {
        debugPrint('Error listening to incoming calls: $error');
      },
    );
  }

  void _listenForMissedCalls() {
    _missedCallSub?.cancel();

    _missedCallSub = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverId', isEqualTo: currentUser?.uid)
        .where('status', isEqualTo: 'missed')
        .snapshots()
        .listen(
      (QuerySnapshot<Map<String, dynamic>> snapshot) async {
        if (!mounted || currentUser == null) return;

        for (final doc in snapshot.docs) {
          if (_processedMissedCallIds.contains(doc.id)) continue;
          _processedMissedCallIds.add(doc.id);

          // 1) Log missed call in call_logs
          await _callLogService.logMissedIncomingCallFromCallDoc(
            doc,
            currentUserId: currentUser!.uid,
          );

          // 2) Optional: create callback reminder for missed call
          final data = doc.data();
          final callerId = data['callerId'] as String?;
          final callerEmail = data['callerEmail'] as String?;
          if (callerId != null &&
              callerId.isNotEmpty &&
              callerEmail != null &&
              callerEmail.isNotEmpty) {
            final remindAt = DateTime.now().add(const Duration(minutes: 15));
            await _callService.createCallbackReminder(
              targetId: callerId,
              targetEmail: callerEmail,
              message: 'You missed a call from this contact.',
              remindAt: remindAt,
              channel:
                  (data['callType'] as String?) == 'video' ? 'Video' : 'Phone',
            );
          }
        }
      },
      onError: (error) {
        debugPrint('Error listening to missed calls: $error');
      },
    );
  }

  Future<void> _markPreviousMissedAsCancelled(String otherUserId) async {
    final currentId = currentUser?.uid;
    if (currentId == null) return;

    await _callLogService.markLatestMissedAsCancelledByCallback(
      currentUserId: currentId,
      otherUserId: otherUserId,
    );
  }

  void _listenForCallbackMessages() {
    _notificationSub?.cancel();
    _notificationSub = _callService.unreadNotificationsStream().listen(
      (snapshot) {
        for (final doc in snapshot.docs) {
          if (_seenNotificationIds.contains(doc.id)) continue;
          _seenNotificationIds.add(doc.id);

          final data = doc.data();
          if (data['type'] != 'callback_message') continue;

          final fromEmail = data['fromEmail'] as String? ?? 'Unknown';
          final message = data['message'] as String? ?? '';

          NotificationService.instance.showIncomingCallNotification(
            title: 'Callback message from $fromEmail',
            body: message,
            id: doc.id.hashCode,
            callStyle: false,
            payload: {
              'type': 'callback_message',
              'notificationId': doc.id,
              'callId': data['callId'],
            },
          );

          _callService.markNotificationRead(doc.id).catchError((_) {});
        }
      },
      onError: (error) {
        debugPrint('Notification listener error: $error');
      },
    );
  }

  /// Show incoming call dialog with proper navigation handling
  void _showIncomingCallDialog({
    required String callerId,
    required String callerName,
    required String callerEmail,
    required String callType,
    required String callId,
  }) {
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: IncomingCallScreen(
            callerId: callerId,
            callerName: callerName,
            callerEmail: callerEmail,
            callType: callType,
            callId: callId,
            // ✅ FIX: Return action instead of handling navigation here
            onAccept: () async => Navigator.of(dialogContext).pop('accept'),
            onReject: () async => Navigator.of(dialogContext).pop('reject'),
            onCallback: () async => Navigator.of(dialogContext).pop('callback'),
          ),
        );
      },
    ).then((action) async {
      // ✅ FIX: Handle navigation result in UsersScreen context
      if (!mounted) return;

      if (action == 'accept') {
        await NotificationService.instance.cancelNotification(callId.hashCode);
        // Update call status to accepted
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'accepted'}).catchError((_) {});

        final current = FirebaseAuth.instance.currentUser;
        final isVideo = callType == 'video';
        // Navigate to call screen
        if (mounted) {
          setState(() => _inCall = true);
          if (isVideo && current != null) {
            await Navigator.push(
              context,
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => VideoCallScreen(
                  callId: callId,
                  isCaller: false,
                  callerId: callerId,
                  calleeId: current.uid,
                ),
              ),
            );
          } else {
            await Navigator.push(
              context,
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => CallScreen(
                  callId: callId,
                  isCaller: false,
                ),
              ),
            );
          }
          if (mounted) {
            setState(() => _inCall = false);
          }
        }
      } else if (action == 'reject') {
        await NotificationService.instance.cancelNotification(callId.hashCode);
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'rejected'}).catchError((_) {});
      } else if (action == 'callback') {
        await NotificationService.instance.cancelNotification(callId.hashCode);
        if (!mounted) return;

        // Ask for custom callback message to send to caller.
        final customMessage = await _askCallbackMessage(context);
        if (customMessage == null || customMessage.isEmpty) {
          return;
        }

        // 1) Mark call as "call back later"
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'callback_later'}).catchError((_) {});

        // 2) Create callback reminder for current user
        final remindAt = DateTime.now().add(const Duration(minutes: 10));
        await _callService.createCallbackReminder(
          targetId: callerId,
          targetEmail: callerEmail,
          message: customMessage,
          remindAt: remindAt,
          channel: callType == 'video' ? 'Video' : 'Phone',
        );

        // 3) Notify caller
        await _callService.sendCallbackMessageToCaller(
          toUserId: callerId,
          toEmail: callerEmail,
          callId: callId,
          message: customMessage,
        );
      }
    });
  }

  /// Initiate outgoing call
  Future<void> _initiateCall(
    String recipientId,
    String recipientName,
    String recipientEmail, {
    String callType = 'video',
    String? callbackId,
  }) async {
    try {
      setState(() => _inCall = true);
      await _markPreviousMissedAsCancelled(recipientId);
      final callId = await _callService.createCall(
        recipientId,
        recipientEmail,
        callType: callType,
        callbackId: callbackId,
      );

      // Add UI-friendly fields to call document
      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'callerName': currentUser?.displayName ?? 'User',
        'receiverName': recipientName,
        'callType': callType,
      }).catchError((_) {});

      if (!mounted) return;

      if (callType == 'video' && currentUser != null) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => VideoCallScreen(
              callId: callId,
              isCaller: true,
              callerId: currentUser!.uid,
              calleeId: recipientId,
            ),
          ),
        );
      } else {
        await Navigator.push(
          context,
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => CallScreen(
              callId: callId,
              isCaller: true,
            ),
          ),
        );
      }

      if (callbackId != null) {
        final callDoc = await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .get();
        final data = callDoc.data();
        final hasAcceptedAt = data?['acceptedAt'] != null;
        final hasConnectedAt = data?['callConnectedAt'] != null;
        final status = data?['status'] as String?;
        final isAnswered = hasAcceptedAt ||
            hasConnectedAt ||
            status == 'accepted' ||
            status == 'connected' ||
            status == 'active';

        await _callService.updateCallbackStatus(
          callbackId,
          isAnswered ? 'completed' : 'unanswered',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error initiating call: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _inCall = false);
      }
    }
  }

  Future<void> _showReminderDialog(Map<String, dynamic> callback) async {
    if (_reminderDialogOpen || _inCall) return;

    final callbackId = callback['id'] as String?;
    if (callbackId != null && callbackId == _activeReminderId) return;

    _reminderDialogOpen = true;
    _activeReminderId = callbackId;

    final targetEmail = callback['targetEmail'] as String? ?? 'Unknown';
    final message = callback['message'] as String? ?? '';
    final channel = callback['channel'] as String? ?? 'Phone';

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Callback Reminder'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(targetEmail),
            const SizedBox(height: 6),
            Text('Channel: $channel'),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(message),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'snooze_10'),
            child: const Text('Snooze 10m'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'unanswered'),
            child: const Text('Unanswered'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'call_now'),
            child: const Text('Call Now'),
          ),
        ],
      ),
    );

    _reminderDialogOpen = false;

    if (action == null || callbackId == null) {
      _activeReminderId = null;
      return;
    }

    if (action == 'snooze_10') {
      await _callService.rescheduleCallback(
        callbackId,
        const Duration(minutes: 10),
      );
      _activeReminderId = null;
      return;
    }

    if (action == 'unanswered') {
      await _callService.updateCallbackStatus(callbackId, 'unanswered');
      _activeReminderId = null;
      return;
    }

    if (action == 'call_now') {
      final targetId = callback['targetId'] as String?;
      final targetEmailValue = callback['targetEmail'] as String?;
      if (targetId != null && targetEmailValue != null) {
        await _callService.updateCallbackStatus(callbackId, 'calling_back');
        await _initiateCall(
          targetId,
          targetEmailValue,
          targetEmailValue,
          callType: 'audio',
          callbackId: callbackId,
        );
      }
      _activeReminderId = null;
    }
  }

  /// Get users stream for display
  Stream<List<Map<String, dynamic>>> _getUsersStream() {
    final uid = currentUser?.uid;
    if (uid == null) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }

    return FirebaseFirestore.instance
        .collection('users')
        .where('uid', isNotEqualTo: uid)
        .snapshots()
        .map((snapshot) {
      var users = snapshot.docs.map((doc) {
        final data = doc.data();
        return {
          'uid': doc.id,
          'email': (data['email'] as String?) ?? '',
          'displayName': (data['displayName'] as String?) ?? 'User',
          'isOnline': (data['isOnline'] as bool?) ?? false,
          'lastSeen': data['lastSeen'],
        };
      }).toList();

      // Apply search filter
      if (_searchQuery.isNotEmpty) {
        users = users
            .where((user) =>
                user['email']
                    .toString()
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                user['displayName']
                    .toString()
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()))
            .toList();
      }

      // Sort: online first, then offline
      users.sort(
        (a, b) => (b['isOnline'] ? 1 : 0).compareTo(a['isOnline'] ? 1 : 0),
      );
      return users;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.blue,
        title: const Text(
          'Contacts',
          style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history, color: Colors.white),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AllCallLogsScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: _showLogoutDialog,
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Search bar
              _buildSearchBar(),

              // Users list
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _getUsersStream(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    if (snapshot.hasError) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 64,
                              color: Colors.red.shade300,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Error loading contacts',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      );
                    }

                    final users = snapshot.data ?? [];

                    if (users.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.people_outline,
                              size: 80,
                              color: Colors.grey.shade300,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'No contacts found',
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: users.length,
                      itemBuilder: (context, index) {
                        return _buildUserCard(users[index]);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _callService.pendingCallbacksStream(),
            builder: (context, snapshot) {
              if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                final docs = snapshot.data!.docs;
                QueryDocumentSnapshot<Map<String, dynamic>>? dueDoc;
                for (final doc in docs) {
                  final remindAt = doc.data()['remindAt'];
                  if (remindAt is Timestamp &&
                      (remindAt.toDate().isBefore(_now) ||
                          remindAt.toDate().isAtSameMomentAs(_now))) {
                    dueDoc = doc;
                    break;
                  }
                }

                if (dueDoc != null) {
                  final data = Map<String, dynamic>.from(dueDoc.data());
                  data['id'] = dueDoc.id;
                  if (!_shownReminderNotificationIds.contains(dueDoc.id)) {
                    _shownReminderNotificationIds.add(dueDoc.id);
                    NotificationService.instance.showCallbackReminder(
                      targetName:
                          (data['targetEmail'] as String?) ?? 'Unknown contact',
                      message: (data['message'] as String?) ?? '',
                      id: dueDoc.id.hashCode,
                      payload: {
                        'type': 'callback_reminder',
                        'callbackId': dueDoc.id,
                        'targetEmail': data['targetEmail'],
                        'message': data['message'],
                      },
                    );
                  }
                  Future.microtask(() => _showReminderDialog(data));
                }
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200),
        ),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (value) {
          setState(() => _searchQuery = value);
        },
        decoration: InputDecoration(
          hintText: 'Search contacts...',
          prefixIcon: const Icon(Icons.search, color: Colors.blue),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.blue, width: 2),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user) {
    final isOnline = user['isOnline'] ?? false;
    final initials = user['displayName']
        .toString()
        .split(' ')
        .take(2)
        .map((e) => e.isEmpty ? '?' : e[0].toUpperCase())
        .join();

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: _buildAvatarWithStatus(initials, isOnline),
        title: Text(
          user['displayName'] ?? 'User',
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        subtitle: Text(
          isOnline ? 'Online' : 'Offline',
          style: TextStyle(
            color: isOnline ? Colors.green : Colors.grey.shade600,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: _buildCallButtons(user, isOnline),
        onTap: () => _showUserDetails(user),
      ),
    );
  }

  Widget _buildAvatarWithStatus(String initials, bool isOnline) {
    return Stack(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            gradient: isOnline
                ? LinearGradient(
                    colors: [Colors.blue.shade400, Colors.blue.shade600],
                  )
                : LinearGradient(
                    colors: [Colors.grey.shade300, Colors.grey.shade400],
                  ),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          right: 0,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isOnline ? Colors.green : Colors.grey,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCallButtons(Map<String, dynamic> user, bool isOnline) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          icon: const Icon(Icons.call, color: Colors.blue, size: 22),
          onPressed: () => _initiateCall(
            user['uid'],
            user['displayName'],
            user['email'],
            callType: 'audio',
          ),
          tooltip: 'Audio Call',
        ),
        IconButton(
          icon: const Icon(Icons.videocam, color: Colors.blue, size: 22),
          onPressed: () => _initiateCall(
            user['uid'],
            user['displayName'],
            user['email'],
            callType: 'video',
          ),
          tooltip: 'Video Call',
        ),
      ],
    );
  }

  void _showUserDetails(Map<String, dynamic> user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _buildUserDetailsSheet(user),
    );
  }

  Widget _buildUserDetailsSheet(Map<String, dynamic> user) {
    return Container(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 24),
          _buildAvatarWithStatus(
            user['displayName']
                .toString()
                .split(' ')
                .take(2)
                .map((e) => e.isEmpty ? '?' : e[0].toUpperCase())
                .join(),
            user['isOnline'] ?? false,
          ),
          const SizedBox(height: 20),
          Text(
            user['displayName'],
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            user['email'],
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.green.shade100,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              '● Online',
              style: TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(height: 32),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _initiateCall(
                      user['uid'],
                      user['displayName'],
                      user['email'],
                      callType: 'audio',
                    );
                  },
                  icon: const Icon(Icons.call),
                  label: const Text('Audio'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _initiateCall(
                      user['uid'],
                      user['displayName'],
                      user['email'],
                      callType: 'video',
                    );
                  },
                  icon: const Icon(Icons.videocam),
                  label: const Text('Video'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Ask user for custom callback text.
  Future<String?> _askCallbackMessage(BuildContext context) async {
    final controller = TextEditingController(
      text: 'I could not answer. I will call you back later.',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Send a message?'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Message to caller',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('Are you sure you want to logout?'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await FirebaseAuth.instance.signOut();
              if (!mounted) return;
              Navigator.of(context).pushNamedAndRemoveUntil(
                '/login',
                (route) => false,
              );
            },
            child: const Text('Logout', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}
