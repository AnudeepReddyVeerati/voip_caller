import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/contact.dart';
import 'call_status.dart';

/// Everything the call screen shows and can do.
///
/// [CallSession] is the real one. Tests use a fake so the screen can be put in
/// any state without a network.
abstract class CallControls extends ChangeNotifier {
  Contact get other;
  bool get isCaller;

  CallPhase phase = CallPhase.dialing;
  EndReason? endReason;

  /// The message sent back when they declined with one.
  String reply = '';

  DateTime? connectedAt;
  Duration duration = Duration.zero;

  bool muted = false;
  bool speaker = false;
  bool videoOn = false;
  bool remoteVideoOn = false;
  bool frontCamera = true;
  bool weakConnection = false;

  RTCVideoRenderer? localView;
  RTCVideoRenderer? remoteView;

  /// How loud the other person is, from 0 to 1.
  final ValueNotifier<double> voiceLevel = ValueNotifier(0);

  Duration get elapsed => connectedAt == null
      ? Duration.zero
      : phase == CallPhase.ended
          ? duration
          : DateTime.now().difference(connectedAt!);

  Future<void> toggleMute();
  Future<void> toggleSpeaker();

  /// Returns false if the camera couldn't be turned on.
  Future<bool> toggleVideo();
  Future<void> flipCamera();
  Future<void> hangUp();

  @override
  void dispose() {
    voiceLevel.dispose();
    super.dispose();
  }
}
