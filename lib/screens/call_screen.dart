import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../calls/call_controls.dart';
import '../calls/call_status.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/dock.dart';
import '../widgets/echo.dart';
import '../widgets/when.dart';
import 'incoming_call_screen.dart';

/// A call in progress, voice or video, and how it ended.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.call,
    required this.onCallAgain,
    required this.onRemind,
  });

  final CallControls call;
  final VoidCallback onCallAgain;
  final void Function(DateTime at) onRemind;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  CallControls get call => widget.call;

  Timer? _clock;
  Timer? _close;
  bool _controlsHidden = false;

  @override
  void initState() {
    super.initState();
    call.addListener(_onChange);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (call.phase == CallPhase.active) setState(() {});
    });
    _onChange();
  }

  @override
  void dispose() {
    call.removeListener(_onChange);
    _clock?.cancel();
    _close?.cancel();
    super.dispose();
  }

  bool get _showsRemote => call.remoteVideoOn && call.remoteView != null;

  /// Calls that ended the normal way close themselves. Anything else stays up
  /// so you can see what happened and decide what to do.
  bool get _endedNormally =>
      call.endReason == EndReason.completed ||
      call.endReason == EndReason.cancelled ||
      !call.isCaller && call.endReason != EndReason.noMicrophone;

  void _onChange() {
    if (!mounted) return;
    if (call.phase == CallPhase.ended && _endedNormally && _close == null) {
      _close = Timer(const Duration(milliseconds: 1400), _leave);
    }
    if (!_showsRemote) _controlsHidden = false;
    setState(() {});
  }

  void _leave() {
    if (mounted) Navigator.of(context).pop();
  }

  String get _status {
    switch (call.phase) {
      case CallPhase.dialing:
        return 'Calling…';
      case CallPhase.ringing:
        return 'Ringing…';
      case CallPhase.connecting:
        return 'Connecting…';
      case CallPhase.reconnecting:
        return 'Reconnecting…';
      case CallPhase.active:
        final time = timer(call.elapsed);
        return call.weakConnection ? '$time, weak connection' : time;
      case CallPhase.ended:
        return _outcome.$2;
    }
  }

  /// What happened, and what to know about it.
  (String, String) get _outcome {
    final first = call.other.firstName;
    switch (call.endReason!) {
      case EndReason.completed:
        return ('Call ended', spoken(call.duration));
      case EndReason.cancelled:
        return ('Call ended', call.other.name);
      case EndReason.declined:
        return ('$first declined', 'They may be busy right now.');
      case EndReason.replied:
        return ('$first replied', call.reply);
      case EndReason.busy:
        return ('$first is on another call', 'Try again in a few minutes.');
      case EndReason.noAnswer:
        return ("$first didn't answer", "They'll see that you called.");
      case EndReason.failed:
        return (
          "Couldn't connect",
          'One of you may be on a network that blocks calls. Try switching '
              'between Wi-Fi and mobile data.'
        );
      case EndReason.noMicrophone:
        return (
          'Microphone is off',
          'Allow microphone access in settings, then call again.'
        );
    }
  }

  Future<void> _toggleVideo() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await call.toggleVideo() && mounted) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Allow camera access in settings to turn on video.'),
        action: SnackBarAction(label: 'Settings', onPressed: openAppSettings),
      ));
    }
  }

  Future<void> _remind() async {
    final at = await pickReminder(context, call.other.firstName);
    if (at == null) return;
    widget.onRemind(at);
    _leave();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: call.phase == CallPhase.ended
            ? _ended(context)
            : _showsRemote
                ? _videoCall(context)
                : _voiceCall(context),
      );

  Widget _voiceCall(BuildContext context) => Stack(
        children: [
          CallBackdrop(
            person: call.other,
            status: _status,
            besideSelfView: _selfView != null,
            middle: Echo(
              person: call.other,
              ringing: call.phase == CallPhase.dialing ||
                  call.phase == CallPhase.ringing,
              level: call.voiceLevel,
            ),
            dock: _controls(),
          ),
          if (_selfView != null) _selfView!,
        ],
      );

  Widget _videoCall(BuildContext context) => AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _controlsHidden = !_controlsHidden),
                child: RTCVideoView(
                  call.remoteView!,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
              if (!_controlsHidden) ...[
                // Keeps the name readable over a bright picture.
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 220,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xB3000000), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: IgnorePointer(
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 140, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              call.other.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium!
                                  .copyWith(color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _status,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                                fontFeatures: tabular,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _controls(overVideo: true),
                ),
              ],
              if (_selfView != null) _selfView!,
            ],
          ),
        ),
      );

  Widget? get _selfView => call.videoOn && call.localView != null
      ? SelfView(
          key: const ValueKey('self'),
          clearOfDock: !_controlsHidden,
          child: RTCVideoView(
            call.localView!,
            mirror: call.frontCamera,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
        )
      : null;

  Widget _controls({bool overVideo = false}) => Dock(
        overVideo: overVideo,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DockRow(
              children: [
                DockButton(
                  icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  label: 'Mute',
                  selected: call.muted,
                  onPressed: call.toggleMute,
                ),
                DockButton(
                  icon: Icons.volume_up_rounded,
                  label: 'Speaker',
                  selected: call.speaker,
                  onPressed: call.toggleSpeaker,
                ),
                DockButton(
                  icon: call.videoOn
                      ? Icons.videocam_rounded
                      : Icons.videocam_off_rounded,
                  label: 'Video',
                  selected: call.videoOn,
                  onPressed: _toggleVideo,
                ),
                if (call.videoOn)
                  DockButton(
                    icon: Icons.cameraswitch_rounded,
                    label: 'Flip',
                    onPressed: call.flipCamera,
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.of(context).end,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(60),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
              ),
              onPressed: call.hangUp,
              icon: const Icon(Icons.call_end_rounded),
              label: const Text('End call'),
            ),
          ],
        ),
      );

  Widget _ended(BuildContext context) => CallBackdrop(
        person: call.other,
        headline: _outcome.$1,
        status: _status,
        middle: const SizedBox.shrink(),
        dock: _endedNormally
            ? const SizedBox.shrink()
            : Dock(
                child: DockRow(
                  children: [
                    DockButton(
                      icon: Icons.close_rounded,
                      label: 'Close',
                      size: 68,
                      onPressed: _leave,
                    ),
                    if (call.endReason == EndReason.noMicrophone)
                      const DockButton(
                        icon: Icons.settings_rounded,
                        label: 'Settings',
                        size: 68,
                        onPressed: openAppSettings,
                      )
                    else
                      DockButton(
                        icon: Icons.alarm_add_rounded,
                        label: 'Remind me',
                        size: 68,
                        onPressed: _remind,
                      ),
                    DockButton(
                      icon: Icons.call_rounded,
                      label: 'Call again',
                      fill: AppColors.of(context).answer,
                      size: 68,
                      onPressed: () {
                        _leave();
                        widget.onCallAgain();
                      },
                    ),
                  ],
                ),
              ),
      );
}

/// Your own camera, in a small window you can drag to any corner.
class SelfView extends StatefulWidget {
  const SelfView({super.key, required this.child, required this.clearOfDock});

  final Widget child;

  /// Whether the controls are showing, and so whether to stay above them.
  final bool clearOfDock;

  @override
  State<SelfView> createState() => _SelfViewState();
}

class _SelfViewState extends State<SelfView> {
  static const _size = Size(104, 150);
  bool _left = false;
  bool _bottom = false;
  Offset? _drag;

  Offset _corner(Size area, EdgeInsets inset) => Offset(
        _left ? 16 : area.width - _size.width - 16,
        _bottom
            ? area.height -
                _size.height -
                16 -
                (widget.clearOfDock ? 218 + inset.bottom : inset.bottom)
            : inset.top + 16,
      );

  @override
  Widget build(BuildContext context) {
    final area = MediaQuery.sizeOf(context);
    final inset = MediaQuery.paddingOf(context);
    final at = _drag ?? _corner(area, inset);
    return AnimatedPositioned(
      duration:
          _drag == null ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOutCubic,
      left: at.dx,
      top: at.dy,
      width: _size.width,
      height: _size.height,
      child: GestureDetector(
        onPanStart: (_) => setState(() => _drag = _corner(area, inset)),
        onPanUpdate: (d) => setState(() => _drag = _drag! + d.delta),
        onPanEnd: (_) => setState(() {
          final center = _drag! + _size.center(Offset.zero);
          _left = center.dx < area.width / 2;
          _bottom = center.dy > area.height / 2;
          _drag = null;
        }),
        child: Semantics(
          label: 'Your camera',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: ColoredBox(color: Colors.black, child: widget.child),
          ),
        ),
      ),
    );
  }
}
