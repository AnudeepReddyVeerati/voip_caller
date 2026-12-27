import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/contact.dart';
import '../services/call_log_service.dart';
import '../services/call_service.dart';
import '../services/device.dart';
import 'call_controls.dart';
import 'call_status.dart';
import 'ice_servers.dart';

/// One call, voice or video, from dialing to hanging up.
///
/// Both kinds are the same connection. A video channel is always agreed up
/// front and simply carries nothing until someone turns their camera on, so
/// switching to video mid-call needs no new handshake.
///
/// The two phones talk through `calls/{id}`:
///  * the caller writes `offer`, the receiver writes `answer`. Each has a
///    `rev`, raised when the caller restarts a dropped connection.
///  * network candidates go in the `callerIce` and `receiverIce` collections.
///  * `callerVideo` / `receiverVideo` say whose camera is on.
class CallSession extends CallControls {
  CallSession({
    required this.callId,
    required this.other,
    required this.isCaller,
    required bool video,
  }) : startedWithVideo = video {
    phase = isCaller ? CallPhase.dialing : CallPhase.connecting;
    remoteVideoOn = !isCaller && video;
    speaker = video;
  }

  final String callId;
  @override
  final Contact other;
  @override
  final bool isCaller;

  final bool startedWithVideo;
  final _calls = CallService();
  final _logs = CallLogService();
  late final CallDoc _doc = _calls.doc(callId);

  RTCPeerConnection? _pc;
  MediaStream? _mic;
  MediaStream? _camera;
  MediaStream? _remoteFallback;
  RTCRtpSender? _videoSender;

  StreamSubscription<Object?>? _docSub;
  StreamSubscription<Object?>? _iceSub;
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _statsTimer;
  Timer? _restartTimer;

  Map<String, dynamic> _call = {};
  int _offerRev = 0;
  int _answeredRev = 0;
  bool _hasRemoteDescription = false;
  final _theirIce = <RTCIceCandidate>[];
  bool _finished = false;
  bool _disposed = false;
  bool _usedVideo = false;
  int _lastLost = 0, _lastReceived = 0;

  String get _mine => isCaller ? 'caller' : 'receiver';
  String get _theirs => isCaller ? 'receiver' : 'caller';

  static bool get _hasEarpiece =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------- starting

  Future<void> start() async {
    try {
      _docSub = _doc.snapshots().listen(
            (snap) => _onCallChanged(snap.data()),
            onError: (Object e) => debugPrint('Call updates failed: $e'),
          );

      if (!(await Permission.microphone.request()).isGranted) {
        await _finish(EndReason.noMicrophone, writeStatus: CallStatus.failed);
        return;
      }
      if (_finished) return;

      if (isCaller) {
        _ringTimer = Timer(ringTimeout, _onNoAnswer);
      } else {
        _startConnectTimer();
      }

      await _setUpMedia();
      if (_finished) return;
      await Device.startCallService(other.name);

      if (isCaller) {
        await _sendOffer();
      }
      // The receiver answers from _onCallChanged, once the offer is there.
      await _maybeAnswer();
    } catch (e, stack) {
      debugPrint('Call failed to start: $e\n$stack');
      await _finish(EndReason.failed, writeStatus: CallStatus.failed);
    }
  }

  Future<void> _setUpMedia() async {
    final pc =
        _pc = await createPeerConnection(await IceServers.instance.config());

    pc.onIceCandidate = (c) {
      if (c.candidate == null || c.candidate!.isEmpty || _finished) return;
      _doc
          .collection('${_mine}Ice')
          .add(Map<String, dynamic>.from(c.toMap() as Map))
          .then((_) {}, onError: (Object e) => debugPrint('ICE send: $e'));
    };
    pc.onConnectionState = _onConnectionState;
    pc.onTrack = _onTrack;

    _mic = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    if (_finished) return _releaseMedia();
    _mic!.getAudioTracks().first.enabled = !muted;

    if (isCaller) {
      await pc.addTrack(_mic!.getAudioTracks().first, _mic!);
      final video = await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendRecv,
          streams: [_mic!],
        ),
      );
      _videoSender = video.sender;
    }

    if (startedWithVideo) await _turnCameraOn();
    await _applySpeaker();

    _iceSub = _doc.collection('${_theirs}Ice').snapshots().listen((snap) {
      for (final change in snap.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final d = change.doc.data() ?? const {};
        _addIce(RTCIceCandidate(
          d['candidate'] as String?,
          d['sdpMid'] as String?,
          (d['sdpMLineIndex'] as num?)?.toInt(),
        ));
      }
    }, onError: (Object e) => debugPrint('ICE updates failed: $e'));
  }

  // --------------------------------------------------------------- handshake

  Future<void> _sendOffer({bool restart = false}) async {
    final pc = _pc;
    if (pc == null) return;
    final rev = _offerRev + 1;
    _offerRev = rev;
    final offer = await pc.createOffer(restart ? {'iceRestart': true} : {});
    await pc.setLocalDescription(offer);
    await _doc.update({
      'offer': {'sdp': offer.sdp, 'type': offer.type, 'rev': rev},
    });
  }

  /// Answers the newest offer, if there is one we haven't answered.
  Future<void> _maybeAnswer() async {
    final pc = _pc;
    final offer = _call['offer'];
    if (isCaller || pc == null || _mic == null || offer is! Map) return;
    final rev = (offer['rev'] as num?)?.toInt() ?? 1;
    if (rev <= _answeredRev) return;
    final first = _answeredRev == 0;
    _answeredRev = rev;

    await pc.setRemoteDescription(RTCSessionDescription(
        offer['sdp'] as String?, offer['type'] as String?));

    if (first) {
      await pc.addTrack(_mic!.getAudioTracks().first, _mic!);
      for (final t in await pc.getTransceivers()) {
        if (t.receiver.track?.kind != 'video') continue;
        await t.setDirection(TransceiverDirection.SendRecv);
        _videoSender = t.sender;
        try {
          await t.sender.setStreams([_mic!]);
        } catch (e) {
          // Only labels the video. _onTrack copes without it.
          debugPrint('setStreams: $e');
        }
        final track = _camera?.getVideoTracks().firstOrNull;
        if (track != null) await t.sender.replaceTrack(track);
      }
    }

    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await _doc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type, 'rev': rev},
    });
    _useAllIce();
  }

  Future<void> _maybeApplyAnswer() async {
    final pc = _pc;
    final answer = _call['answer'];
    if (!isCaller || pc == null || answer is! Map) return;
    final rev = (answer['rev'] as num?)?.toInt() ?? 1;
    if (rev != _offerRev || rev <= _answeredRev) return;
    _answeredRev = rev;
    await pc.setRemoteDescription(RTCSessionDescription(
        answer['sdp'] as String?, answer['type'] as String?));
    _useAllIce();
  }

  /// Candidates can arrive before the description they belong to, and are lost
  /// if added too early. Keep them all, and offer them again after each new
  /// description. Ones already in use, or from an old route, are ignored.
  void _addIce(RTCIceCandidate c) {
    _theirIce.add(c);
    if (_hasRemoteDescription) _useIce(c);
  }

  void _useIce(RTCIceCandidate c) =>
      _pc?.addCandidate(c).catchError((Object e) => debugPrint('ICE add: $e'));

  void _useAllIce() {
    _hasRemoteDescription = true;
    List.of(_theirIce).forEach(_useIce);
  }

  // ------------------------------------------------------------------ events

  Future<void> _onCallChanged(Map<String, dynamic>? data) async {
    if (data == null || _finished) return;
    _call = data;
    final status = data['status'] as String?;

    if (CallStatus.isTerminal(status)) {
      reply = (data['replyMessage'] as String?) ?? '';
      await _finish(endReasonFor(status!, wasConnected: connectedAt != null));
      return;
    }

    if (isCaller) {
      if (status == CallStatus.accepted &&
          (phase == CallPhase.dialing || phase == CallPhase.ringing)) {
        _ringTimer?.cancel();
        phase = CallPhase.connecting;
        _startConnectTimer();
      } else if (phase == CallPhase.dialing &&
          data['incomingReceivedAt'] != null) {
        phase = CallPhase.ringing;
      }
    }
    final theirVideo = data['${_theirs}Video'] == true;
    if (theirVideo != remoteVideoOn) {
      remoteVideoOn = theirVideo;
      _applySpeaker();
    }
    if (remoteVideoOn) _usedVideo = true;
    _changed();

    try {
      await _maybeAnswer();
      await _maybeApplyAnswer();
    } catch (e) {
      debugPrint('Handshake failed: $e');
      if (connectedAt == null) {
        await _finish(EndReason.failed, writeStatus: CallStatus.failed);
      }
    }
  }

  void _onConnectionState(RTCPeerConnectionState state) {
    if (_finished) return;
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _connectTimer?.cancel();
        _restartTimer?.cancel();
        if (connectedAt == null) {
          connectedAt = DateTime.now();
          if (isCaller) {
            _doc.update({
              'status': CallStatus.connected,
              'callConnectedAt': FieldValue.serverTimestamp(),
            }).catchError((Object e) => debugPrint('Mark connected: $e'));
          }
          _statsTimer = Timer.periodic(
              const Duration(milliseconds: 250), (_) => _readStats());
        }
        phase = CallPhase.active;
        _applySpeaker();
        _changed();
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        if (connectedAt == null) return; // the connect timer handles this
        if (phase == CallPhase.reconnecting) return;
        phase = CallPhase.reconnecting;
        _startConnectTimer();
        _scheduleRestart(firstRestartAfter);
        _changed();
      default:
        break;
    }
  }

  void _scheduleRestart(Duration wait) {
    _restartTimer?.cancel();
    if (!isCaller) return;
    _restartTimer = Timer(wait, () {
      if (_finished || phase != CallPhase.reconnecting) return;
      restartConnection();
      _scheduleRestart(nextRestartAfter);
    });
  }

  /// Finds a new route to the other phone, after switching from Wi-Fi to
  /// mobile data for instance. Only the caller does this, so the two sides
  /// never restart over each other.
  Future<void> restartConnection() async {
    if (!isCaller || _finished) return;
    try {
      await _sendOffer(restart: true);
    } catch (e) {
      debugPrint('Restart failed: $e');
    }
  }

  Future<void> _onTrack(RTCTrackEvent event) async {
    if (event.track.kind != 'video') return;
    final stream = event.streams.isNotEmpty
        ? event.streams.first
        : _remoteFallback ??= await createLocalMediaStream('remote');
    if (event.streams.isEmpty) await stream.addTrack(event.track);
    if (_finished) return;
    remoteView ??= await _newView();
    if (_finished) return;
    remoteView!.srcObject = stream;
    _changed();
  }

  void _startConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer =
        Timer(connectedAt == null ? connectTimeout : reconnectTimeout, () {
      _finish(
        connectedAt == null ? EndReason.failed : EndReason.completed,
        writeStatus: connectedAt == null ? CallStatus.failed : CallStatus.ended,
      );
    });
  }

  Future<void> _onNoAnswer() async {
    // They may answer in the same moment, so let the database decide.
    final mine = await _calls
        .finish(callId, CallStatus.missed, onlyIfRinging: true)
        .catchError((_) => true);
    if (mine) await _finish(EndReason.noAnswer);
  }

  Future<void> _readStats() async {
    final pc = _pc;
    if (pc == null || _finished) return;
    try {
      double? level;
      double rtt = 0;
      var lost = 0, received = 0;
      for (final r in await pc.getStats()) {
        final v = r.values;
        if (r.type == 'inbound-rtp') {
          lost += (v['packetsLost'] as num?)?.toInt() ?? 0;
          received += (v['packetsReceived'] as num?)?.toInt() ?? 0;
          if (v['kind'] == 'audio') {
            level = (v['audioLevel'] as num?)?.toDouble();
          }
        } else if (r.type == 'candidate-pair' && v['nominated'] == true) {
          rtt = (v['currentRoundTripTime'] as num?)?.toDouble() ?? 0;
        }
      }
      if (_finished || _disposed) return;
      voiceLevel.value = (level ?? 0).clamp(0, 1).toDouble();

      // Judge the connection on a few seconds of packets at a time.
      final dReceived = received - _lastReceived;
      if (dReceived >= 150) {
        final dLost = (lost - _lastLost).clamp(0, 1 << 30);
        _lastReceived = received;
        _lastLost = lost;
        final weak = dLost / (dLost + dReceived) > .08 || rtt > .8;
        if (weak != weakConnection) {
          weakConnection = weak;
          _changed();
        }
      }
    } catch (_) {
      // Stats are decoration. Never let them disturb a call.
    }
  }

  // ---------------------------------------------------------------- controls

  @override
  Future<void> toggleMute() async {
    muted = !muted;
    for (final t in _mic?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
    _changed();
  }

  @override
  Future<void> toggleSpeaker() async {
    speaker = !speaker;
    _changed();
    await _applySpeaker();
  }

  Future<void> _applySpeaker() async {
    if (!_hasEarpiece || _finished) return;
    try {
      await Helper.setSpeakerphoneOn(speaker);
    } catch (e) {
      debugPrint('Speaker: $e');
    }
    await Device.earSensor(!speaker && !videoOn && !remoteVideoOn);
    await Device.keepScreenOn(videoOn || remoteVideoOn);
  }

  @override
  Future<bool> toggleVideo() async {
    if (_finished) return false;
    if (videoOn) {
      videoOn = false;
      _changed();
      await _videoSender?.replaceTrack(null);
      await _stopCamera();
    } else {
      if (!await _turnCameraOn()) return false;
      // Holding a video call to your ear makes no sense.
      speaker = true;
    }
    await _applySpeaker();
    await _doc.update({'${_mine}Video': videoOn}).catchError(
        (Object e) => debugPrint('Video flag: $e'));
    return true;
  }

  Future<bool> _turnCameraOn() async {
    if (!(await Permission.camera.request()).isGranted) {
      await _doc.update({'${_mine}Video': false}).catchError((_) {});
      return false;
    }
    try {
      _camera = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': frontCamera ? 'user' : 'environment',
          'width': 1280,
          'height': 720,
        },
      });
    } catch (e) {
      debugPrint('Camera: $e');
      await _doc.update({'${_mine}Video': false}).catchError((_) {});
      return false;
    }
    if (_finished) {
      await _stopCamera();
      return false;
    }
    localView ??= await _newView();
    localView!.srcObject = _camera;
    await _videoSender?.replaceTrack(_camera!.getVideoTracks().first);
    videoOn = true;
    _usedVideo = true;
    _changed();
    return true;
  }

  static Future<RTCVideoRenderer> _newView() async {
    final view = RTCVideoRenderer();
    await view.initialize();
    return view;
  }

  Future<void> _stopCamera() async {
    localView?.srcObject = null;
    final camera = _camera;
    _camera = null;
    for (final t in camera?.getTracks() ?? const <MediaStreamTrack>[]) {
      await t.stop();
    }
    await camera?.dispose();
  }

  @override
  Future<void> flipCamera() async {
    final track = _camera?.getVideoTracks().firstOrNull;
    if (track == null || kIsWeb) return;
    try {
      frontCamera = await Helper.switchCamera(track);
      _changed();
    } catch (e) {
      debugPrint('Flip camera: $e');
    }
  }

  // ------------------------------------------------------------------ ending

  @override
  Future<void> hangUp() {
    if (connectedAt != null || !isCaller || phase == CallPhase.connecting) {
      return _finish(
        connectedAt != null ? EndReason.completed : EndReason.cancelled,
        writeStatus: CallStatus.ended,
      );
    }
    return _finish(EndReason.cancelled, writeStatus: CallStatus.cancelled);
  }

  /// Whether this is a call you placed that nobody has picked up yet.
  bool get isUnanswered =>
      isCaller &&
      !_finished &&
      (phase == CallPhase.dialing || phase == CallPhase.ringing);

  /// Drops this call without a trace, because the same two people are now
  /// talking on another one.
  Future<void> giveWay() async {
    if (_finished) return;
    _finished = true;
    await _stopListening();
    await _releaseMedia();
    await _calls
        .finish(callId, CallStatus.merged, onlyIfRinging: true)
        .catchError((_) => false);
  }

  Future<void> _stopListening() async {
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _statsTimer?.cancel();
    _restartTimer?.cancel();
    await _docSub?.cancel();
    await _iceSub?.cancel();
  }

  Future<void> _finish(EndReason reason, {String? writeStatus}) async {
    if (_finished) return;
    _finished = true;
    if (connectedAt != null) {
      duration = DateTime.now().difference(connectedAt!);
    }
    endReason = reason;
    phase = CallPhase.ended;
    videoOn = remoteVideoOn = false;
    _changed();

    await _stopListening();

    // Let go of the microphone first: the writes below can be slow offline.
    await _releaseMedia();
    if (writeStatus != null) {
      await _calls.finish(callId, writeStatus).catchError((Object e) {
        debugPrint('Could not mark the call finished: $e');
        return false;
      });
    }
    if (_call.isNotEmpty) {
      await _logs
          .save(
            callId: callId,
            call: _call,
            status: logStatusFor(reason),
            video: _usedVideo || _call['callType'] == 'video',
            startedAt: connectedAt,
            duration: duration,
            note: reply,
          )
          .catchError((Object e) => debugPrint('Call log: $e'));
    }
  }

  Future<void> _releaseMedia() async {
    try {
      await Device.earSensor(false);
      await Device.keepScreenOn(false);
      await Device.stopCallService();
      await _stopCamera();
      final mic = _mic;
      _mic = null;
      for (final t in mic?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await mic?.dispose();
      remoteView?.srcObject = null;
      await _remoteFallback?.dispose();
      final pc = _pc;
      _pc = null;
      await pc?.close();
    } catch (e) {
      debugPrint('Clean up: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (!_finished) hangUp();
    localView?.dispose();
    remoteView?.dispose();
    super.dispose();
  }
}
