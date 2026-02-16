import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ActiveCallScreenEnhanced extends StatefulWidget {
  final String otherUserId;
  final String otherUserName;
  final String otherUserEmail;
  final String callType;
  final Function(bool) onMuteToggle;
  final Function(bool) onSpeakerToggle;
  final Function(bool) onVideoToggle;
  final Function() onEndCall;
  final Widget? videoWidget;
  final String callId;

  const ActiveCallScreenEnhanced({
    super.key,
    required this.otherUserId,
    required this.otherUserName,
    required this.otherUserEmail,
    required this.callType,
    required this.onMuteToggle,
    required this.onSpeakerToggle,
    required this.onVideoToggle,
    required this.onEndCall,
    required this.callId,
    this.videoWidget,
  });

  @override
  State<ActiveCallScreenEnhanced> createState() =>
      _ActiveCallScreenEnhancedState();
}

class _ActiveCallScreenEnhancedState extends State<ActiveCallScreenEnhanced> {
  // Call control state
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isVideoOn = true;
  bool _isEnding = false;

  // Timer state
  late DateTime _callStartTime;
  int _callDurationSeconds = 0;
  late Timer _callTimer; // ✅ Explicit timer

  @override
  void initState() {
    super.initState();
    _callStartTime = DateTime.now();
    _initializeCallTimer(); // ✅ Proper timer initialization
    _logCallStarted();
  }

  @override
  void dispose() {
    _callTimer.cancel(); // ✅ CRITICAL: Cancel timer explicitly
    super.dispose();
  }

  /// Initialize the call timer with explicit management
  void _initializeCallTimer() {
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _callDurationSeconds =
              DateTime.now().difference(_callStartTime).inSeconds;
        });
      }
    });
  }

  /// Log call start to Firestore
  Future<void> _logCallStarted() async {
    try {
      await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.callId)
          .update({
        'callConnectedAt': FieldValue.serverTimestamp(),
        'callStartTime': _callStartTime,
        'status': 'active',
      });

      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(currentUser.uid)
            .update({
          'currentCall': widget.callId,
          'isInCall': true,
          'lastCallStart': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('Error logging call start: $e');
    }
  }

  /// Format duration as HH:MM:SS
  String _formatDuration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    } else {
      return '${minutes.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    }
  }

  /// Show end call confirmation dialog
  Future<void> _endCallConfirm() async {
    if (_isEnding) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('End Call?'),
        content: Text(
          'Are you sure you want to end the call with ${widget.otherUserName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End Call', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _endCall();
    }
  }

  /// End the call and cleanup resources
  Future<void> _endCall() async {
    if (_isEnding) return;
    setState(() => _isEnding = true);

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      final callEndTime = DateTime.now();
      final duration = callEndTime.difference(_callStartTime).inSeconds;
      final callDoc = await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.callId)
          .get();
      final callData = callDoc.data() ?? <String, dynamic>{};
      final direction = (callData['callerId'] as String?) == currentUser.uid
          ? 'outgoing'
          : 'incoming';

      // Update call status
      await FirebaseFirestore.instance
          .collection('calls')
          .doc(widget.callId)
          .update({
        'status': 'ended',
        'callEndTime': callEndTime,
        'durationSeconds': duration,
        'endedAt': FieldValue.serverTimestamp(),
      });

      // Save call log (same schema/collection used by CallLogService)
      await FirebaseFirestore.instance.collection('call_logs').add({
        'callId': widget.callId,
        'callerId': currentUser.uid,
        'callerName': currentUser.displayName ?? 'User',
        'callerEmail': currentUser.email ?? '',
        'receiverId': widget.otherUserId,
        'receiverName': widget.otherUserName,
        'receiverEmail': widget.otherUserEmail,
        'callStartTime': Timestamp.fromDate(_callStartTime),
        'callEndTime': Timestamp.fromDate(callEndTime),
        'durationSeconds': duration,
        'callStatus': 'completed',
        'callType': widget.callType,
        'direction': direction,
        'participants': [currentUser.uid, widget.otherUserId],
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Save in user's call history
      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .collection('callHistory')
          .add({
        'contactId': widget.otherUserId,
        'contactName': widget.otherUserName,
        'contactEmail': widget.otherUserEmail,
        'callType': widget.callType,
        'duration': duration,
        'timestamp': FieldValue.serverTimestamp(),
        'callStatus': 'completed',
      });

      // Update user's call status
      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .update({
        'currentCall': FieldValue.delete(),
        'isInCall': false,
        'lastCallEnd': FieldValue.serverTimestamp(),
      });

      widget.onEndCall();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('Error ending call: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error ending call: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isEnding = false);
    }
  }

  /// Toggle microphone
  void _toggleMute() {
    setState(() => _isMuted = !_isMuted);
    widget.onMuteToggle(_isMuted);
    _logCallAction('mute', _isMuted);
  }

  /// Toggle speaker
  void _toggleSpeaker() {
    setState(() => _isSpeakerOn = !_isSpeakerOn);
    widget.onSpeakerToggle(_isSpeakerOn);
    _logCallAction('speaker', _isSpeakerOn);
  }

  /// Toggle video
  void _toggleVideo() {
    setState(() => _isVideoOn = !_isVideoOn);
    widget.onVideoToggle(_isVideoOn);
    _logCallAction('video', _isVideoOn);
  }

  /// Log call action to Firestore
  Future<void> _logCallAction(String action, bool state) async {
    try {
      await FirebaseFirestore.instance.collection('callActions').add({
        'callId': widget.callId,
        'userId': FirebaseAuth.instance.currentUser?.uid,
        'action': action,
        'state': state ? 'on' : 'off',
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error logging call action: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _endCallConfirm();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            // Video/Background Layer
            if (widget.callType == 'video' && widget.videoWidget != null)
              widget.videoWidget!
            else
              _buildAudioPlaceholder(),

            // Top Info Bar
            _buildTopInfoBar(),

            // Bottom Controls
            _buildBottomControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildAudioPlaceholder() {
    return Container(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue.shade600, Colors.blue.shade800],
                ),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  widget.otherUserName.isNotEmpty
                      ? widget.otherUserName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    fontSize: 56,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text(
              widget.otherUserName,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Call in progress',
              style: TextStyle(
                fontSize: 14,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              _formatDuration(_callDurationSeconds),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w600,
                color: Colors.greenAccent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopInfoBar() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black87, Colors.transparent],
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.otherUserName,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    _formatDuration(_callDurationSeconds),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.greenAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      widget.callType == 'video' ? '📹' : '🎙️',
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.callType == 'video' ? 'Video' : 'Audio',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Colors.black87, Colors.transparent],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Control Buttons Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildControlButton(
                    icon: _isMuted ? Icons.mic_off : Icons.mic,
                    label: _isMuted ? 'Unmute' : 'Mute',
                    color:
                        _isMuted ? Colors.red.shade600 : Colors.grey.shade700,
                    onTap: _toggleMute,
                  ),
                  _buildControlButton(
                    icon: _isSpeakerOn ? Icons.volume_up : Icons.volume_down,
                    label: _isSpeakerOn ? 'Speaker' : 'Earpiece',
                    color: _isSpeakerOn
                        ? Colors.blue.shade600
                        : Colors.grey.shade700,
                    onTap: _toggleSpeaker,
                  ),
                  if (widget.callType == 'video')
                    _buildControlButton(
                      icon: _isVideoOn ? Icons.videocam : Icons.videocam_off,
                      label: _isVideoOn ? 'Video' : 'No Video',
                      color: _isVideoOn
                          ? Colors.blue.shade600
                          : Colors.red.shade600,
                      onTap: _toggleVideo,
                    ),
                ],
              ),
              const SizedBox(height: 28),

              // End Call Button
              GestureDetector(
                onTap: _isEnding ? null : _endCallConfirm,
                child: Container(
                  width: double.infinity,
                  height: 60,
                  decoration: BoxDecoration(
                    color: Colors.red.shade600,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.red.withValues(alpha: 0.5),
                        blurRadius: 12,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isEnding)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      else
                        const Icon(
                          Icons.call_end,
                          color: Colors.white,
                          size: 24,
                        ),
                      const SizedBox(width: 12),
                      const Text(
                        'End Call',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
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
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.5),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
