import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';

import '../models/contact.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/dock.dart';
import '../widgets/echo.dart';

const quickReplies = [
  "Can't talk right now",
  "I'll call you back soon",
  'In class, message me',
  'On my way',
];

class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({
    super.key,
    required this.caller,
    required this.video,
    required this.onAnswer,
    required this.onDecline,
    required this.onReply,
    this.onVisible,
  });

  final Contact caller;
  final bool video;
  final void Function({required bool video}) onAnswer;
  final VoidCallback onDecline;
  final void Function(String message, DateTime? remindAt) onReply;

  /// The screen is in front of the person, so the notification can go.
  final VoidCallback? onVisible;

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with WidgetsBindingObserver {
  final _player = FlutterRingtonePlayer();
  Timer? _buzz;
  bool _ringing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _ring();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ring();
  }

  void _ring() {
    if (_ringing) return;
    _ringing = true;
    widget.onVisible?.call();
    _player.playRingtone(looping: true).catchError(_ignore);
    HapticFeedback.vibrate();
    _buzz = Timer.periodic(
        const Duration(milliseconds: 1400), (_) => HapticFeedback.vibrate());
  }

  void _hush() {
    _buzz?.cancel();
    if (_ringing) _player.stop().catchError(_ignore);
  }

  static void _ignore(Object e) => debugPrint('Ringtone: $e');

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hush();
    super.dispose();
  }

  Future<void> _reply() async {
    _hush();
    final result = await showModalBottomSheet<(String, DateTime?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReplySheet(widget.caller),
    );
    if (result != null) widget.onReply(result.$1, result.$2);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return PopScope(
      canPop: false,
      child: CallBackdrop(
        person: widget.caller,
        status: widget.video ? 'Incoming video call' : 'Incoming voice call',
        middle: Echo(person: widget.caller, ringing: true),
        dock: Dock(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DockRow(
                children: [
                  DockButton(
                    icon: Icons.call_end_rounded,
                    label: 'Decline',
                    fill: colors.end,
                    size: 76,
                    onPressed: widget.onDecline,
                  ),
                  DockButton(
                    icon: Icons.chat_bubble_outline_rounded,
                    label: 'Reply',
                    size: 76,
                    onPressed: _reply,
                  ),
                  DockButton(
                    icon: widget.video
                        ? Icons.videocam_rounded
                        : Icons.call_rounded,
                    label: 'Answer',
                    fill: colors.answer,
                    size: 76,
                    onPressed: () => widget.onAnswer(video: widget.video),
                  ),
                ],
              ),
              if (widget.video)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: () => widget.onAnswer(video: false),
                    child: const Text('Answer with camera off'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The caller's colour, edge to edge, with their name set as large as it fits.
class CallBackdrop extends StatelessWidget {
  const CallBackdrop({
    super.key,
    required this.person,
    required this.status,
    required this.middle,
    required this.dock,
    this.headline,
    this.besideSelfView = false,
  });

  final Contact person;
  final String status;

  /// Replaces the person's name, for outcomes like "Asha didn't answer".
  final String? headline;
  final Widget middle;
  final Widget dock;

  /// Leaves room on the right for your own camera.
  final bool besideSelfView;

  @override
  Widget build(BuildContext context) {
    final color = PersonColor.of(person);
    return Scaffold(
      backgroundColor: color.fill,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: color.on == Colors.white
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, box) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Scrolls if large text leaves it no room.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight),
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                              24, 24, besideSelfView ? 132 : 24, 0),
                          child: CallTitle(
                            name: headline ?? person.name,
                            status: status,
                            color: color.on,
                          ),
                        ),
                      ),
                      Expanded(child: SizedBox.expand(child: middle)),
                    ],
                  ),
                ),
              ),
            ),
            dock,
          ],
        ),
      ),
    );
  }
}

class CallTitle extends StatelessWidget {
  const CallTitle({
    super.key,
    required this.name,
    required this.status,
    required this.color,
  });

  final String name;
  final String status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < 560;
    // One long word can't wrap, so it needs smaller type.
    final longest = name.split(' ').fold(0, (n, w) => max(n, w.length));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: short ? 1 : 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: displayFont,
            fontSize: short
                ? 34
                : longest > 11
                    ? 38
                    : name.length > 18
                        ? 44
                        : 56,
            height: 1,
            letterSpacing: -.8,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            status,
            style: TextStyle(
              fontSize: 19,
              height: 1.35,
              fontWeight: FontWeight.w500,
              fontFeatures: tabular,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// Decline with a message, and optionally a reminder to call back.
class ReplySheet extends StatefulWidget {
  const ReplySheet(this.caller, {super.key});
  final Contact caller;

  @override
  State<ReplySheet> createState() => _ReplySheetState();
}

class _ReplySheetState extends State<ReplySheet> {
  final _message = TextEditingController();
  final _choices = reminderChoices(DateTime.now());
  int? _reminder;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _send(String message) {
    if (message.trim().isEmpty) return;
    Navigator.pop(
      context,
      (message.trim(), _reminder == null ? null : _choices[_reminder!].$2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 28, 0, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Decline and reply', style: text.titleLarge),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Remind me to call ${widget.caller.firstName}',
                    style: text.bodyMedium!
                        .copyWith(color: AppColors.of(context).muted)),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < _choices.length; i++)
                      ChoiceChip(
                        label: Text(_choices[i].$1),
                        selected: _reminder == i,
                        onSelected: (on) =>
                            setState(() => _reminder = on ? i : null),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final reply in quickReplies)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(reply),
                  trailing: const Icon(Icons.send_rounded, size: 20),
                  onTap: () => _send(reply),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: TextField(
                  controller: _message,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _send,
                  decoration: InputDecoration(
                    hintText: 'Write your own',
                    counterText: '',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.send_rounded),
                      tooltip: 'Send reply',
                      onPressed: () => _send(_message.text),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
