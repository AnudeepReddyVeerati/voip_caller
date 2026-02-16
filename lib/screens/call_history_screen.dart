import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../incoming_call_screen.dart';
import '../call_service.dart';
import 'all_call_logs_screen.dart';
import '../call_screen.dart';
import '../call_log_service.dart';

class UsersScreenEnhanced extends StatefulWidget {
  const UsersScreenEnhanced({super.key});

  @override
  State<UsersScreenEnhanced> createState() => _UsersScreenEnhancedState();
}

class _UsersScreenEnhancedState extends State<UsersScreenEnhanced> {
  // Stream subscriptions
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _incomingCallSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _missedCallSub;

  // State
  final currentUser = FirebaseAuth.instance.currentUser;
  final CallService _callService = CallService();
  final CallLogService _callLogService = CallLogService();
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final Set<String> _processedIncomingCallIds = {};
  final Set<String> _processedMissedCallIds = {};

  @override
  void initState() {
    super.initState();
    _updateOnlineStatus(true);
    _listenForIncomingCalls();
    _listenForMissedCalls();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _incomingCallSub?.cancel();
    _missedCallSub?.cancel();
    _updateOnlineStatus(false);
    super.dispose();
  }

  /// Listen for incoming calls with proper filtering and deduplication
  void _listenForIncomingCalls() {
    _incomingCallSub?.cancel();

    _incomingCallSub = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverId', isEqualTo: currentUser?.uid)
        .where('status', isEqualTo: 'calling') // ✅ Filter by status
        .snapshots()
        .listen(
      (QuerySnapshot<Map<String, dynamic>> snapshot) {
        if (!mounted) return;

        for (final doc in snapshot.docs) {
          // ✅ Deduplication: Skip if already processed
          if (_processedIncomingCallIds.contains(doc.id)) continue;
          _processedIncomingCallIds.add(doc.id);

          final data = doc.data();
          _showIncomingCallDialog(
            callerId: data['callerId'] ?? '',
            callerName: data['callerName'] ?? 'Unknown',
            callerEmail: data['callerEmail'] ?? '',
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
          await _callLogService.logMissedIncomingCallFromCallDoc(
            doc,
            currentUserId: currentUser!.uid,
          );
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
        // Update call status to accepted
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'accepted'}).catchError((_) {});

        // Navigate to call screen
        if (mounted) {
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
      } else if (action == 'reject') {
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'rejected'}).catchError((_) {});
      } else if (action == 'callback') {
        await FirebaseFirestore.instance
            .collection('calls')
            .doc(callId)
            .update({'status': 'callback_later'}).catchError((_) {});
      }
    });
  }

  /// Initiate outgoing call
  Future<void> _initiateCall(
    String recipientId,
    String recipientName,
    String recipientEmail, {
    String callType = 'video',
  }) async {
    try {
      await _markPreviousMissedAsCancelled(recipientId);
      final callId = await _callService.createCall(
        recipientId,
        recipientEmail,
        callType: callType,
      );

      // Add UI-friendly fields to call document
      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'callerName': currentUser?.displayName ?? 'User',
        'receiverName': recipientName,
        'callType': callType,
      }).catchError((_) {});

      if (!mounted) return;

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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error initiating call: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Update user's online status
  Future<void> _updateOnlineStatus(bool isOnline) async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser?.uid)
          .update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error updating online status: $e');
    }
  }

  /// Get users stream for display
  Stream<List<Map<String, dynamic>>> _getUsersStream() {
    return FirebaseFirestore.instance
        .collection('users')
        .where('uid', isNotEqualTo: currentUser?.uid)
        .snapshots()
        .map((snapshot) {
      var users = snapshot.docs.map((doc) {
        return {
          'uid': doc.id,
          'email': doc['email'] ?? '',
          'displayName': doc['displayName'] ?? 'User',
          'isOnline': doc['isOnline'] ?? false,
          'lastSeen': doc['lastSeen'],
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
      appBar: _buildAppBar(),
      body: Column(
        children: [
          // Search bar with modern design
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      elevation: 0,
      backgroundColor: Colors.blue,
      toolbarHeight: 70,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Contacts',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontSize: 24,
            ),
          ),
          Text(
            'Stay connected',
            style: TextStyle(
              fontWeight: FontWeight.w400,
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 12,
            ),
          ),
        ],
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
          tooltip: 'Call History',
        ),
        IconButton(
          icon: const Icon(Icons.logout, color: Colors.white),
          onPressed: _showLogoutDialog,
          tooltip: 'Logout',
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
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
          hintText: 'Search by name or email...',
          hintStyle: TextStyle(color: Colors.grey.shade500),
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
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Colors.blue, width: 2),
          ),
          filled: true,
          fillColor: Colors.grey.shade50,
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
      margin: const EdgeInsets.symmetric(vertical: 8),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        leading: _buildAvatarWithStatus(initials, isOnline),
        title: Text(
          user['displayName'] ?? 'User',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        subtitle: Text(
          isOnline ? '● Online' : '● Offline',
          style: TextStyle(
            color: isOnline ? Colors.green : Colors.grey.shade600,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: _buildCallButtons(user, isOnline),
        onTap: isOnline ? () => _showUserDetails(user) : null,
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
            boxShadow: [
              BoxShadow(
                color: (isOnline ? Colors.blue : Colors.grey)
                    .withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Center(
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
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
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 4,
                ),
              ],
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
          onPressed: isOnline
              ? () => _initiateCall(
                    user['uid'],
                    user['displayName'],
                    user['email'],
                    callType: 'audio',
                  )
              : null,
          tooltip: 'Audio Call',
        ),
        IconButton(
          icon: const Icon(Icons.videocam, color: Colors.green, size: 22),
          onPressed: isOnline
              ? () => _initiateCall(
                    user['uid'],
                    user['displayName'],
                    user['email'],
                    callType: 'video',
                  )
              : null,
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
          const SizedBox(height: 24),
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
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 2,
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
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Logout?'),
        content: const Text('Are you sure you want to logout?'),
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
