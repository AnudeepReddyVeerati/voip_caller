import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voip_caller/calls/call_controls.dart';
import 'package:voip_caller/calls/call_status.dart';
import 'package:voip_caller/models/contact.dart';
import 'package:voip_caller/screens/call_screen.dart';
import 'package:voip_caller/screens/incoming_call_screen.dart';
import 'package:voip_caller/theme.dart';

const _ravi = Contact(id: 'r', name: 'Ravi Teja', email: 'ravi@example.com');

class _FakeCall extends CallControls {
  bool hungUp = false;

  @override
  Contact get other => _ravi;
  @override
  bool get isCaller => true;

  void set(void Function(_FakeCall) change) {
    change(this);
    notifyListeners();
  }

  @override
  Future<void> toggleMute() async => set((c) => c.muted = !c.muted);
  @override
  Future<void> toggleSpeaker() async => set((c) => c.speaker = !c.speaker);
  @override
  Future<bool> toggleVideo() async => false;
  @override
  Future<void> flipCamera() async {}
  @override
  Future<void> hangUp() async => hungUp = true;
}

void main() {
  late _FakeCall call;
  late int calledAgain;

  Future<void> open(WidgetTester tester, {Size size = const Size(390, 844)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    call = _FakeCall();
    calledAgain = 0;
    return tester
        .pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => CallScreen(
                call: call,
                onCallAgain: () => calledAgain++,
                onRemind: (_) {},
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ))
        .then((_) async {
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });
  }

  testWidgets('no timer until the call is answered', (tester) async {
    await open(tester);
    expect(find.text('Calling…'), findsOneWidget);
    call.set((c) => c.phase = CallPhase.ringing);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Ringing…'), findsOneWidget);
    expect(find.textContaining('0:0'), findsNothing);

    call.set((c) {
      c.phase = CallPhase.active;
      c.connectedAt = DateTime.now().subtract(const Duration(seconds: 65));
    });
    await tester.pump();
    expect(find.text('1:05'), findsOneWidget);
  });

  testWidgets('a declined call stays up and can be retried', (tester) async {
    await open(tester);
    call.set((c) {
      c.phase = CallPhase.ended;
      c.endReason = EndReason.declined;
    });
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Ravi declined'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.call_rounded));
    await tester.pumpAndSettle();
    expect(calledAgain, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a finished call closes by itself', (tester) async {
    await open(tester);
    call.set((c) {
      c.phase = CallPhase.ended;
      c.endReason = EndReason.completed;
      c.duration = const Duration(seconds: 72);
    });
    await tester.pump();
    expect(find.text('1 min 12 s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('End call hangs up', (tester) async {
    await open(tester);
    await tester.tap(find.text('End call'));
    expect(call.hungUp, isTrue);
  });

  for (final size in const [Size(320, 568), Size(844, 390), Size(1024, 768)]) {
    testWidgets('fits ${size.width}x${size.height} with large text',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, size: size);
      expect(tester.takeException(), isNull);
      call.set((c) {
        c.phase = CallPhase.ended;
        c.endReason = EndReason.failed;
      });
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Reply sends the message and the reminder', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    (String, DateTime?)? sent;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: IncomingCallScreen(
        caller: _ravi,
        video: false,
        onAnswer: ({required video}) {},
        onDecline: () {},
        onReply: (message, at) => sent = (message, at),
      ),
    ));
    await tester.tap(find.text('Reply').hitTestable(), warnIfMissed: false);
    await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('In 1 hour'));
    await tester.pump();
    await tester.tap(find.text("Can't talk right now"));
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent!.$1, "Can't talk right now");
    expect(sent!.$2!.isAfter(DateTime.now()), isTrue);
  });
}
