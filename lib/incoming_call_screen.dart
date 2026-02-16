import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'call_service.dart';
import 'app_error.dart';

typedef AsyncVoidCallback = Future<void> Function();

class IncomingCallScreen extends StatefulWidget {
  final String callerId;
  final String callerName;
  final String callerEmail;
  final String callType;
  final String callId;

  final AsyncVoidCallback onAccept;
  final AsyncVoidCallback onReject;
  final AsyncVoidCallback onCallback;

  const IncomingCallScreen({
    super.key,
    required this.callerId,
    required this.callerName,
    required this.callerEmail,
    required this.callType,
    required this.callId,
    required this.onAccept,
    required this.onReject,
    required this.onCallback,
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  final CallService _callService = CallService();
  final FlutterRingtonePlayer _ringtonePlayer = FlutterRingtonePlayer();
  bool _isProcessing = false;
  bool _ringtonePlaying = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);

    _logIncomingCall();
    _startRingtone();
  }

  Future<void> _logIncomingCall() async {
    await FirebaseFirestore.instance
        .collection('calls') // ⚠️ USE SAME COLLECTION EVERYWHERE
        .doc(widget.callId)
        .update({
      'incomingReceivedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  void dispose() {
    _stopRingtone();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _startRingtone() async {
    if (_ringtonePlaying) return;
    try {
      await _ringtonePlayer.playRingtone(
        asAlarm: false,
        looping: true,
        volume: 1.0,
      );
      _ringtonePlaying = true;
    } catch (e) {
      debugPrint('Failed to start ringtone: $e');
    }
  }

  Future<void> _stopRingtone() async {
    if (!_ringtonePlaying) return;
    try {
      await _ringtonePlayer.stop();
      _ringtonePlaying = false;
    } catch (e) {
      debugPrint('Failed to stop ringtone: $e');
    }
  }

  // ================= ACCEPT =================

  Future<void> _acceptCall() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      await _stopRingtone();
      // Let parent (UsersScreen) handle status + navigation.
      if (!mounted) return;
      await widget.onAccept();
    } catch (e) {
      debugPrint("Accept error: $e");
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // ================= REJECT =================

  Future<void> _rejectCall() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      await _stopRingtone();
      if (mounted) {
        await widget.onReject();
      }
    } catch (e) {
      debugPrint("Reject error: $e");
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // ================= CALLBACK =================

  Future<void> _callbackCall() async {
    if (_isProcessing) return;
    await _stopRingtone();
    if (!mounted) return;
    final controller = TextEditingController();
    String channel = 'Phone';
    int remindMinutes = 30;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text("Send Message"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: "I'll call you back soon...",
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: channel,
                  decoration: const InputDecoration(labelText: 'Channel'),
                  items: const [
                    DropdownMenuItem(value: 'Phone', child: Text('Phone')),
                    DropdownMenuItem(
                      value: 'WhatsApp',
                      child: Text('WhatsApp'),
                    ),
                    DropdownMenuItem(value: 'Google', child: Text('Google')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() => channel = value);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: remindMinutes,
                  decoration: const InputDecoration(labelText: 'Remind in'),
                  items: const [
                    DropdownMenuItem(value: 10, child: Text('10 minutes')),
                    DropdownMenuItem(value: 30, child: Text('30 minutes')),
                    DropdownMenuItem(value: 60, child: Text('1 hour')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() => remindMinutes = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text("Send"),
            ),
          ],
        ),
      ),
    );

    final message = controller.text.trim();
    controller.dispose();

    if (confirmed != true || message.isEmpty) {
      await _startRingtone();
      return;
    }
    setState(() => _isProcessing = true);
    try {
      await _callService.sendCallbackRequest(
        callId: widget.callId,
        targetUserId: widget.callerId,
        targetEmail: widget.callerEmail,
        message: message,
        channel: channel,
        remindIn: Duration(minutes: remindMinutes),
      );

      // Status and call-level callback fields are handled by parent.
      await widget.onCallback();
    } on AppException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.userMessage)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to set callback reminder.')),
      );
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // ================= UI =================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.blue.shade900,
                Colors.blue.shade700,
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ScaleTransition(
                        scale: Tween(begin: 0.9, end: 1.1)
                            .animate(_pulseController),
                        child: CircleAvatar(
                          radius: 70,
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          child: Text(
                            widget.callerName.isNotEmpty
                                ? widget.callerName[0].toUpperCase()
                                : "?",
                            style: const TextStyle(
                                fontSize: 50, color: Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(height: 30),
                      Text(
                        widget.callerName,
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Colors.white),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.callerEmail,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        widget.callType == "video"
                            ? "📹 Video Call"
                            : "🎙️ Audio Call",
                        style:
                            const TextStyle(color: Colors.white, fontSize: 16),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        "Incoming Call...",
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      )
                    ],
                  ),
                ),
              ),

              // Buttons
              Padding(
                padding: const EdgeInsets.only(bottom: 60),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    FloatingActionButton(
                      heroTag: 'incoming_reject_${widget.callId}',
                      backgroundColor: Colors.red,
                      onPressed: _rejectCall,
                      child: const Icon(Icons.call_end),
                    ),
                    FloatingActionButton(
                      heroTag: 'incoming_accept_${widget.callId}',
                      backgroundColor: Colors.green,
                      onPressed: _acceptCall,
                      child: const Icon(Icons.call),
                    ),
                    FloatingActionButton(
                      heroTag: 'incoming_callback_${widget.callId}',
                      backgroundColor: Colors.orange,
                      onPressed: _callbackCall,
                      child: const Icon(Icons.schedule),
                    ),
                  ],
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}
