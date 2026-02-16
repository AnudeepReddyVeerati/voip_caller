import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'call_service.dart';
import 'app_error.dart';
import 'package:permission_handler/permission_handler.dart';
import 'video_call_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'call_log_service.dart';
import 'notification_service.dart';

class CallScreen extends StatefulWidget {
  final String callId;
  final bool isCaller;

  const CallScreen({
    super.key,
    required this.callId,
    required this.isCaller,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  static const int _ongoingCallNotificationId = 9001;
  final WebRTCCall call = WebRTCCall();
  final CallService service = CallService();
  final CallLogService _callLogService = CallLogService();
  final TextEditingController _messageController = TextEditingController();

  bool _muted = false;
  bool _sendingCallback = false;
  bool _callReady = false;
  bool _isEnding = false;
  late DateTime _callStartTime;
  bool _loggedCall = false;
  String _callDuration = "00:00";
  late StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> _callListener;

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<bool> _ensurePermissions() async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      return false;
    }
    await Permission.camera.request();
    return true;
  }

  void _startCallTimer() {
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted || !_callReady) return;
      final duration = DateTime.now().difference(_callStartTime);
      final minutes = duration.inMinutes.toString().padLeft(2, '0');
      final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
      setState(() {
        _callDuration = "$minutes:$seconds";
      });
      _startCallTimer();
    });
  }

  @override
  void initState() {
    super.initState();
    _callStartTime = DateTime.now();
    _callListener = FirebaseFirestore.instance
        .collection('calls')
        .doc(widget.callId)
        .snapshots()
        .listen((snapshot) async {
      if (!snapshot.exists) return;
      final data = snapshot.data();
      final status = data?['status'] as String?;
      if (status == null) return;
      if (_isTerminalStatus(status) && !_isEnding) {
        await _logTerminalStatus(data ?? <String, dynamic>{}, status);
      }
      if (_isTerminalStatus(status) && mounted && !_isEnding) {
        Navigator.of(context).pop();
      }
    });

    Future.microtask(() async {
      try {
        debugPrint(
            'CallScreen.initState -> callId=${widget.callId}, isCaller=${widget.isCaller}');
        final permitted = await _ensurePermissions();
        if (!permitted) {
          _showError('Microphone permission is required to start a call.');
          if (mounted) Navigator.pop(context);
          return;
        }
        await call.start(widget.callId, widget.isCaller, video: false);
        if (mounted) {
          setState(() => _callReady = true);
          _startCallTimer();
        }
        await _startForegroundCallService();
        await NotificationService.instance.showOngoingCallNotification(
          id: _ongoingCallNotificationId,
          title: 'Call in progress',
          body: 'Tap to return to call',
        );
        if (!widget.isCaller) {
          await service.updateCallStatus(widget.callId, "accepted");
        }
      } on AppException catch (e) {
        _showError(e.userMessage);
        if (mounted) Navigator.pop(context);
      } catch (e) {
        _showError('Failed to start the call.');
        if (mounted) Navigator.pop(context);
      }
    });
  }

  @override
  void dispose() {
    _callListener.cancel();
    call.close(widget.callId).catchError((_) {});
    _stopForegroundCallService();
    NotificationService.instance
        .cancelNotification(_ongoingCallNotificationId)
        .catchError((_) {});
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _startForegroundCallService() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'ongoing_call_channel',
          channelName: 'Ongoing Calls',
          channelDescription: 'Persistent notification while a call is active',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
          visibility: NotificationVisibility.VISIBILITY_PUBLIC,
          isSticky: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(),
        foregroundTaskOptions: const ForegroundTaskOptions(
          interval: 5000,
          autoRunOnBoot: false,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );

      final isRunning = await FlutterForegroundTask.isRunningService;
      if (!isRunning) {
        await FlutterForegroundTask.startService(
          notificationTitle: 'Call in progress',
          notificationText: 'Tap to return to call',
        );
      } else {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Call in progress',
          notificationText: 'Tap to return to call',
        );
      }
    } catch (e) {
      debugPrint('Failed to start foreground call service: $e');
    }
  }

  Future<void> _stopForegroundCallService() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final isRunning = await FlutterForegroundTask.isRunningService;
      if (isRunning) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('Failed to stop foreground call service: $e');
    }
  }

  Future<void> _logCall({
    required String status,
    required String callType,
    required String targetUserId,
    required String targetEmail,
    required String direction,
  }) async {
    if (_loggedCall) return;
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    try {
      final isCaller = widget.isCaller;
      final callerId = isCaller ? currentUser.uid : targetUserId;
      final receiverId = isCaller ? targetUserId : currentUser.uid;

      final callerEmail = isCaller ? (currentUser.email ?? '') : targetEmail;
      final receiverEmail = isCaller ? targetEmail : (currentUser.email ?? '');

      final callerName =
          (isCaller ? currentUser.displayName : null) ?? callerEmail;
      final receiverName =
          (isCaller ? null : currentUser.displayName) ?? receiverEmail;

      await _callLogService.saveCallLog(
        callId: widget.callId,
        callLogId: '${widget.callId}_${currentUser.uid}',
        callerId: callerId,
        callerName: callerName,
        callerEmail: callerEmail,
        receiverId: receiverId,
        receiverName: receiverName,
        receiverEmail: receiverEmail,
        callStartTime: _callStartTime,
        callEndTime: DateTime.now(),
        callStatus: status,
        callType: callType,
        direction: direction,
      );
      _loggedCall = true;
    } catch (e) {
      // Silent fail for logging
      debugPrint('Failed to log call: $e');
    }
  }

  Future<void> _toggleMute() async {
    if (!_callReady) return;
    final tracks = call.localStream?.getAudioTracks() ?? [];

    if (tracks.isEmpty) return;
    final current = tracks.first.enabled;
    setState(() => _muted = !current);
    for (final t in tracks) {
      t.enabled = !current;
    }
  }

  Future<void> _showCallbackDialog({
    required String targetUserId,
    required String targetEmail,
  }) async {
    int remindMinutes = 10;
    String channel = "WhatsApp";
    _messageController.text = "I will call you back soon.";

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                "Set Callback Reminder",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _messageController,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: "Message to caller",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: channel,
                      decoration: InputDecoration(
                        labelText: "Notification Channel",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: "WhatsApp", child: Text("WhatsApp")),
                        DropdownMenuItem(
                            value: "Google", child: Text("Google")),
                        DropdownMenuItem(value: "Phone", child: Text("Phone")),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDialogState(() => channel = v);
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      initialValue: remindMinutes,
                      decoration: InputDecoration(
                        labelText: "Remind me in",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 5, child: Text("5 minutes")),
                        DropdownMenuItem(value: 10, child: Text("10 minutes")),
                        DropdownMenuItem(value: 30, child: Text("30 minutes")),
                        DropdownMenuItem(value: 60, child: Text("1 hour")),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDialogState(() => remindMinutes = v);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text("Set Reminder"),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return;
    if (_sendingCallback) return;
    setState(() => _sendingCallback = true);

    try {
      await service.sendCallbackRequest(
        callId: widget.callId,
        targetUserId: targetUserId,
        targetEmail: targetEmail,
        message: _messageController.text.trim(),
        channel: channel,
        remindIn: Duration(minutes: remindMinutes),
      );
      if (mounted) {
        _showSuccess("Callback reminder set successfully!");
      }
    } on AppException catch (e) {
      _showError(e.userMessage);
    } catch (e) {
      _showError('Failed to set the callback reminder.');
    } finally {
      if (mounted) setState(() => _sendingCallback = false);
    }
  }

  Future<void> _endCall(String? targetUserId, String? targetEmail) async {
    if (_isEnding) return;
    setState(() => _isEnding = true);

    try {
      final callSnapshot = await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.callId)
          .get();
      final data = callSnapshot.data() ?? <String, dynamic>{};
      final isConnected = _wasConnected(data);
      final localStatus = isConnected
          ? 'completed'
          : (widget.isCaller ? 'cancelled' : 'missed');
      final callDocStatus = isConnected ? 'ended' : localStatus;

      await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.callId)
          .update({
        'status': callDocStatus,
        'callEndTime': FieldValue.serverTimestamp(),
        'endedAt': FieldValue.serverTimestamp(),
      });

      if (targetUserId != null && targetEmail != null) {
        await _logCall(
          status: localStatus,
          callType: 'audio',
          targetUserId: targetUserId,
          targetEmail: targetEmail,
          direction: widget.isCaller ? 'outgoing' : 'incoming',
        );
      }
      if (!mounted) return;
      await _stopForegroundCallService();
      await NotificationService.instance
          .cancelNotification(_ongoingCallNotificationId);
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      _showError('Failed to end the call.');
    } finally {
      if (mounted) {
        setState(() => _isEnding = false);
      }
    }
  }

  bool _isTerminalStatus(String status) {
    return status == 'ended' ||
        status == 'missed' ||
        status == 'rejected' ||
        status == 'cancelled';
  }

  bool _wasConnected(Map<String, dynamic> data) {
    final status = data['status'] as String?;
    return data['acceptedAt'] != null ||
        data['callConnectedAt'] != null ||
        status == 'accepted' ||
        status == 'connected' ||
        status == 'active' ||
        status == 'ended';
  }

  Future<void> _logTerminalStatus(
    Map<String, dynamic> data,
    String status,
  ) async {
    if (_loggedCall) return;

    final targetUserId = widget.isCaller
        ? data["receiverId"] as String?
        : data["callerId"] as String?;
    final targetEmail = widget.isCaller
        ? data["receiverEmail"] as String?
        : data["callerEmail"] as String?;
    if (targetUserId == null || targetEmail == null) return;

    String finalStatus = status;
    if (status == 'ended') {
      finalStatus = _wasConnected(data) ? 'completed' : 'cancelled';
    }

    await _logCall(
      status: finalStatus,
      callType: (data['callType'] as String?) ?? 'audio',
      targetUserId: targetUserId,
      targetEmail: targetEmail,
      direction: widget.isCaller ? 'outgoing' : 'incoming',
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: StreamBuilder(
        stream: service.callStream(widget.callId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.white,
                      size: 64,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Failed to load call details.',
                      style: TextStyle(color: Colors.white, fontSize: 18),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Go Back'),
                    ),
                  ],
                ),
              ),
            );
          }

          final data = snapshot.data?.data() ?? <String, dynamic>{};
          final targetUserId = widget.isCaller
              ? data["receiverId"] as String?
              : data["callerId"] as String?;
          final targetEmail = widget.isCaller
              ? data["receiverEmail"] as String?
              : data["callerEmail"] as String?;

          return Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: Column(
                children: [
                  // Header section
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // User avatar
                        Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.grey.shade800,
                            border: Border.all(color: Colors.white24, width: 2),
                          ),
                          child: Icon(
                            Icons.person,
                            size: 50,
                            color: Colors.grey.shade400,
                          ),
                        ),
                        const SizedBox(height: 24),

                        // User name/email
                        if (targetEmail != null)
                          Text(
                            targetEmail,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        const SizedBox(height: 12),

                        // Call status and duration
                        if (_callReady)
                          Text(
                            _callDuration,
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 18,
                            ),
                          )
                        else
                          Text(
                            'Connecting...',
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 16,
                            ),
                          ),

                        // Audio indicator
                        const SizedBox(height: 32),
                        if (_callReady)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white10,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _muted ? Icons.mic_off : Icons.mic,
                                  color: _muted ? Colors.red : Colors.green,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _muted ? 'Muted' : 'Active',
                                  style: TextStyle(
                                    color: _muted ? Colors.red : Colors.green,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Control buttons
                  Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      children: [
                        // Top row buttons
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _buildControlButton(
                              icon: _muted ? Icons.mic_off : Icons.mic,
                              label: _muted ? "Unmute" : "Mute",
                              onPressed: _callReady ? _toggleMute : null,
                              backgroundColor:
                                  _muted ? Colors.red.shade700 : Colors.white24,
                            ),
                            _buildControlButton(
                              icon: Icons.videocam,
                              label: "Video",
                              onPressed: (targetUserId == null)
                                  ? null
                                  : () {
                                      final currentUser =
                                          FirebaseAuth.instance.currentUser;
                                      if (currentUser == null) {
                                        _showError(
                                            'Unable to start video call.');
                                        return;
                                      }
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => VideoCallScreen(
                                            callId: widget.callId,
                                            isCaller: widget.isCaller,
                                            callerId: widget.isCaller
                                                ? currentUser.uid
                                                : targetUserId,
                                            calleeId: widget.isCaller
                                                ? targetUserId
                                                : currentUser.uid,
                                          ),
                                        ),
                                      );
                                    },
                              backgroundColor: Colors.white24,
                            ),
                            _buildControlButton(
                              icon: Icons.schedule,
                              label: _sendingCallback ? "..." : "Callback",
                              onPressed: (targetUserId == null ||
                                      targetEmail == null ||
                                      _sendingCallback)
                                  ? null
                                  : () => _showCallbackDialog(
                                        targetUserId: targetUserId,
                                        targetEmail: targetEmail,
                                      ),
                              backgroundColor: Colors.white24,
                            ),
                          ],
                        ),

                        const SizedBox(height: 24),

                        // End call button
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(28),
                              ),
                              elevation: 4,
                            ),
                            onPressed: _isEnding
                                ? null
                                : () => _endCall(targetUserId, targetEmail),
                            child: _isEnding
                                ? const SizedBox(
                                    height: 24,
                                    width: 24,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.call_end, size: 28),
                                      SizedBox(width: 8),
                                      Text(
                                        "End Call",
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    required Color backgroundColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: onPressed == null ? Colors.grey.shade800 : backgroundColor,
            boxShadow: onPressed != null
                ? [
                    BoxShadow(
                      color: backgroundColor.withValues(alpha: 0.3),
                      blurRadius: 8,
                      spreadRadius: 2,
                    ),
                  ]
                : null,
          ),
          child: IconButton(
            icon: Icon(icon, size: 28),
            color: onPressed == null ? Colors.grey.shade600 : Colors.white,
            onPressed: onPressed,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: onPressed == null ? Colors.grey.shade600 : Colors.white,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
