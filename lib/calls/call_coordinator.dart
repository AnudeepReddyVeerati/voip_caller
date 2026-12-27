import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/call_log.dart';
import '../models/contact.dart';
import '../models/reminder.dart';
import '../screens/call_screen.dart';
import '../screens/incoming_call_screen.dart';
import '../services/app_error.dart';
import '../services/app_navigator.dart';
import '../services/call_log_service.dart';
import '../services/call_service.dart';
import '../services/notification_service.dart';
import '../services/people_service.dart';
import '../services/reminder_service.dart';
import 'call_session.dart';
import 'call_status.dart';
import 'ice_servers.dart';

/// Lives for as long as you're signed in. Holds the lists every screen reads
/// from, and is the only place calls are placed, answered or turned away.
class CallCoordinator with WidgetsBindingObserver {
  CallCoordinator({required this.myId});

  final String myId;

  final calls = CallService();
  final logService = CallLogService();
  final peopleService = PeopleService();
  final reminderService = ReminderService();

  /// Null until the first load finishes.
  final people = ValueNotifier<Map<String, Contact>?>(null);
  final logs = ValueNotifier<List<CallLog>?>(null);
  final reminders = ValueNotifier<List<Reminder>?>(null);
  final settings = ValueNotifier<UserSettings>(const UserSettings());

  /// True if a list couldn't be loaded.
  final loadFailed = ValueNotifier<bool>(false);

  final _subs = <StreamSubscription<Object?>>[];
  CallSession? _session;
  _Ringing? _ringing;
  String? _answerWhenItArrives;
  final _handled = <String>{};
  bool _placing = false;
  bool _joining = false;

  /// Calls that arrived while one was being placed.
  QuerySnapshot<Map<String, dynamic>>? _waiting;

  bool get onCall => _session != null;

  Contact get me =>
      people.value?[myId] ?? Contact(id: myId, name: 'You', email: '');

  Contact contact(String id, {String name = '', String email = ''}) =>
      people.value?[id] ??
      Contact(
        id: id,
        name: Contact.displayNameFrom(name, email),
        email: email,
      );

  int get newMissedCalls {
    final seen = settings.value.missedSeenAt;
    return (logs.value ?? const [])
        .where((l) => l.missed && (seen == null || l.at.isAfter(seen)))
        .length;
  }

  void start() {
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.onAnswer = _answerFromNotification;
    NotificationService.instance.start();
    _presence(true);
    IceServers.instance.start();

    _listen(peopleService.watchEveryone(), (v) => people.value = v);
    _listen(logService.watch(), (v) => logs.value = v);
    _listen(reminderService.watchPending(), (v) => reminders.value = v);
    _listen(peopleService.watchSettings(), (v) => settings.value = v);
    _listen(calls.incoming(), _onIncoming);
    _listen(calls.unanswered(), _onUnanswered);
  }

  void _listen<T>(Stream<T> stream, void Function(T) onData) {
    _subs.add(stream.listen(onData, onError: (Object e) {
      debugPrint('Listening failed: $e');
      loadFailed.value = true;
    }));
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.onAnswer = null;
    IceServers.instance.stop();
    _ringing?.limit?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` is deliberately ignored: it fires for permission prompts and
    // the notification shade, while the app is still in front of you.
    if (state == AppLifecycleState.resumed) {
      _presence(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _presence(onCall);
    }
  }

  void _presence(bool online) => peopleService
      .setPresence(online)
      .catchError((Object e) => debugPrint('Presence: $e'));

  // ----------------------------------------------------------- placing calls

  Future<void> call(Contact to, {required bool video}) async {
    if (_placing || onCall || _ringing != null) return;
    _placing = true;
    try {
      final id = await calls.create(me: me, to: to, video: video);
      _clearMissedFrom(to.id);
      final session =
          CallSession(callId: id, other: to, isCaller: true, video: video);
      _openCall(session);
    } on AppException catch (e) {
      _say(e.userMessage);
    } catch (e) {
      debugPrint('Placing call: $e');
      _say("Couldn't place the call. Check your connection and try again.");
    } finally {
      _placing = false;
      final waiting = _waiting;
      _waiting = null;
      if (waiting != null) _onIncoming(waiting);
    }
  }

  /// Calling someone deals with their missed calls and any reminder for them.
  void _clearMissedFrom(String personId) {
    for (final l in logs.value ?? const <CallLog>[]) {
      if (l.missed && l.otherId == personId) {
        logService.markCalledBack(l.id).catchError((_) {});
      }
    }
    for (final r in reminders.value ?? const <Reminder>[]) {
      if (r.targetId == personId && r.isDue(DateTime.now())) {
        reminderService.complete(r.id).catchError((_) {});
      }
    }
  }

  void _openCall(CallSession session, {bool replace = false}) {
    _session = session;
    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'call'),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => CallScreen(
        call: session,
        onCallAgain: () => call(session.other, video: session.startedWithVideo),
        onRemind: (at) => remind(session.other, at),
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    final nav = appNavigatorKey.currentState!;
    final done = replace ? nav.pushReplacement(route) : nav.push(route);
    // The session is over the moment it ends, not when its screen closes, so
    // "Call again" works from that screen.
    void onChange() {
      if (session.phase == CallPhase.ended && _session == session) {
        _session = null;
      }
    }

    session.addListener(onChange);
    done.whenComplete(() {
      if (_session == session) _session = null;
      // Let the closing animation finish with the views it's showing.
      Future.delayed(const Duration(milliseconds: 400), session.dispose);
    });
    session.start();
  }

  // --------------------------------------------------------- receiving calls

  void _onIncoming(QuerySnapshot<Map<String, dynamic>> snap) {
    // Whether this is a second call or both of you calling at once depends on
    // the one being placed right now, so finish that first.
    if (_placing) {
      _waiting = snap;
      return;
    }

    final ringing = _ringing;
    if (ringing != null &&
        !ringing.busy &&
        !snap.docs.any((d) => d.id == ringing.callId)) {
      // They hung up, or it was answered or declined elsewhere.
      _stopRinging();
    }

    for (final doc in snap.docs) {
      final data = doc.data();
      if (!_handled.add(doc.id)) continue;

      final created = data['createdAt'];
      if (isStale(
          created is Timestamp ? created.toDate() : null, DateTime.now())) {
        calls
            .finish(doc.id, CallStatus.missed, onlyIfRinging: true)
            .catchError((_) => false);
        continue;
      }
      final session = _session;
      if (session != null &&
          session.isUnanswered &&
          session.other.id == data['callerId']) {
        // You're calling each other. One of you joins the other's call.
        if (!keepsOwnCall(myId: myId, theirId: session.other.id)) {
          _joinInstead(session, doc.id,
              theirVideo: data['callType'] == 'video');
        }
        continue;
      }
      if (onCall || _ringing != null) {
        calls
            .finish(doc.id, CallStatus.busy, onlyIfRinging: true)
            .catchError((_) => false);
        continue;
      }
      _ring(doc.id, data);
    }
  }

  Future<void> _joinInstead(
    CallSession mine,
    String theirCallId, {
    required bool theirVideo,
  }) async {
    if (_joining) return;
    _joining = true;
    try {
      final video = mine.startedWithVideo;
      if (!await calls.accept(theirCallId, video: video)) return;
      await mine.giveWay();
      _openCall(
        CallSession(
          callId: theirCallId,
          other: mine.other,
          isCaller: false,
          video: video,
        )
          ..remoteVideoOn = theirVideo
          ..speaker = theirVideo || video,
        replace: true,
      );
    } catch (e) {
      // Your own call is still ringing, so nothing is lost.
      debugPrint('Joining their call: $e');
    } finally {
      _joining = false;
    }
  }

  void _ring(String callId, Map<String, dynamic> data) {
    final caller = contact(
      data['callerId'] as String? ?? '',
      name: data['callerName'] as String? ?? '',
      email: data['callerEmail'] as String? ?? '',
    );
    final video = data['callType'] == 'video';
    calls.markRinging(callId).catchError((_) {});

    if (_answerWhenItArrives == callId) {
      _answerWhenItArrives = null;
      _ringing = _Ringing(callId, caller, video, data, null);
      _answer(video: video);
      return;
    }

    // In front of you, the screen rings. Otherwise a notification does, and
    // the screen is waiting behind it.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed &&
        WidgetsBinding.instance.lifecycleState != null) {
      NotificationService.instance
          .showIncomingCall(callId: callId, name: caller.name, video: video);
    }

    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'incoming'),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => IncomingCallScreen(
        caller: caller,
        video: video,
        onAnswer: ({required bool video}) => _answer(video: video),
        onDecline: _decline,
        onReply: _reply,
        onVisible: () => NotificationService.instance.cancelFor(callId),
      ),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    _ringing = _Ringing(callId, caller, video, data, route)
      ..limit = Timer(ringLimit, () {
        if (_ringing?.callId != callId || _ringing!.busy) return;
        _stopRinging();
        calls
            .finish(callId, CallStatus.missed, onlyIfRinging: true)
            .catchError((_) => false);
      });
    appNavigatorKey.currentState!.push(route);
  }

  void _answerFromNotification(String callId) {
    if (_ringing?.callId == callId) {
      _answer(video: _ringing!.video);
    } else {
      _answerWhenItArrives = callId;
    }
  }

  void _stopRinging() {
    final ringing = _ringing;
    if (ringing == null) return;
    _ringing = null;
    ringing.limit?.cancel();
    NotificationService.instance.cancelFor(ringing.callId);
    final route = ringing.route;
    if (route != null && route.isActive) {
      appNavigatorKey.currentState?.popUntil((r) => r == route);
      appNavigatorKey.currentState?.pop();
    }
  }

  Future<void> _answer({required bool video}) async {
    final ringing = _ringing;
    if (ringing == null || ringing.busy) return;
    ringing.busy = true;
    NotificationService.instance.cancelFor(ringing.callId);
    bool accepted;
    try {
      accepted = await calls.accept(ringing.callId, video: video);
    } catch (e) {
      debugPrint('Answer: $e');
      ringing.busy = false;
      _say("Couldn't answer. Check your connection and try again.");
      return;
    }
    if (!accepted) {
      _stopRinging();
      _say('${ringing.caller.firstName} hung up.');
      return;
    }
    _ringing = null;
    ringing.limit?.cancel();
    final session = CallSession(
      callId: ringing.callId,
      other: ringing.caller,
      isCaller: false,
      video: video,
    )
      ..remoteVideoOn = ringing.video
      ..speaker = ringing.video;
    _openCall(session, replace: ringing.route?.isActive ?? false);
  }

  Future<void> _decline() => _turnAway(CallStatus.rejected);

  /// Declines with a message, and optionally sets a reminder to call back.
  Future<void> _reply(String message, DateTime? remindAt) async {
    final caller = _ringing?.caller;
    await _turnAway(CallStatus.replied, message: message);
    if (caller != null && remindAt != null) await remind(caller, remindAt);
  }

  Future<void> _turnAway(String status, {String? message}) async {
    final ringing = _ringing;
    if (ringing == null || ringing.busy) return;
    _stopRinging();
    try {
      final mine = await calls.finish(ringing.callId, status,
          onlyIfRinging: true, message: message);
      if (!mine) return;
      await logService.save(
        callId: ringing.callId,
        call: ringing.data,
        status: status,
        video: ringing.video,
        note: message ?? '',
      );
    } catch (e) {
      debugPrint('Turning call away: $e');
    }
  }

  /// Adds calls you never got to answer to your history.
  void _onUnanswered(QuerySnapshot<Map<String, dynamic>> snap) {
    final oldest = DateTime.now().subtract(const Duration(days: 7));
    for (final change in snap.docChanges) {
      if (change.type == DocumentChangeType.removed) continue;
      final data = change.doc.data();
      final created = data?['createdAt'];
      if (data == null || created is! Timestamp) continue;
      if (data['missedLogged'] == true || created.toDate().isBefore(oldest)) {
        continue;
      }
      () async {
        try {
          await logService.save(
            callId: change.doc.id,
            call: data,
            status: CallStatus.missed,
            video: data['callType'] == 'video',
          );
          // So that deleting it from your history doesn't bring it back.
          await change.doc.reference.update({'missedLogged': true});
        } catch (e) {
          debugPrint('Logging missed call: $e');
        }
      }();
    }
  }

  // --------------------------------------------------------------- reminders

  Future<void> remind(Contact person, DateTime at, {String note = ''}) async {
    try {
      await reminderService.add(person, at, note: note);
      _say('Reminder set to call ${person.firstName}.');
    } catch (e) {
      debugPrint('Reminder: $e');
      _say("Couldn't set the reminder. Try again.");
    }
  }

  void _say(String message) => appMessengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _Ringing {
  _Ringing(this.callId, this.caller, this.video, this.data, this.route);
  final String callId;
  final Contact caller;
  final bool video;
  final Map<String, dynamic> data;
  final Route<void>? route;
  bool busy = false;
  Timer? limit;
}

/// Gives every screen below it the [CallCoordinator].
class CallScope extends InheritedWidget {
  const CallScope({super.key, required this.coordinator, required super.child});

  /// Null while signed out.
  final CallCoordinator? coordinator;

  static CallCoordinator of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CallScope>()!.coordinator!;

  @override
  bool updateShouldNotify(CallScope old) => coordinator != old.coordinator;
}
