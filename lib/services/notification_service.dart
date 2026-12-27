import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../calls/call_status.dart';
import '../models/contact.dart';
import 'call_service.dart';

const _actionAnswer = 'ACCEPT';
const _actionDecline = 'REJECT';

/// A push arriving while the app is in the background or closed.
@pragma('vm:entry-point')
Future<void> onBackgroundPush(RemoteMessage message) async {
  await Firebase.initializeApp();
  final notifications = NotificationService.instance;
  await notifications.init();

  final data = message.data;
  final callId = data['callId'] as String? ?? '';
  if (callId.isEmpty) return;

  final email = data['callerEmail'] as String? ?? '';
  final name = Contact.displayNameFrom(data['callerName'] as String?, email);

  switch (data['type']) {
    case 'call':
    case 'incoming_call':
      // A push can be delivered late. Don't ring for a call that's over.
      if (isStale(message.sentTime, DateTime.now())) return;
      await notifications.showIncomingCall(
        callId: callId,
        name: name,
        video: data['callType'] == 'video',
      );
    case 'call_ended':
      await notifications.cancelFor(callId);
      if (data['missed'] == 'true') {
        await notifications.showMissedCall(callId: callId, name: name);
      }
  }
}

/// "Decline" pressed on a notification. Runs in its own isolate, without the
/// app's screens.
@pragma('vm:entry-point')
Future<void> onBackgroundAction(NotificationResponse response) async {
  if (response.actionId != _actionDecline) return;
  final callId = NotificationService.callIdIn(response.payload);
  if (callId == null) return;
  await Firebase.initializeApp();
  await CallService()
      .finish(callId, CallStatus.rejected, onlyIfRinging: true)
      .catchError((Object e) {
    debugPrint('Could not decline from notification: $e');
    return false;
  });
}

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _local = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  StreamSubscription<String>? _tokenSub;

  /// Called when "Answer" is pressed on an incoming call notification.
  void Function(String callId)? onAnswer;

  // A channel's sound is fixed the first time it's created, so the ringtone
  // needed a new channel id.
  static const _callChannel = AndroidNotificationChannel(
    'incoming_call_v2',
    'Incoming calls',
    description: 'Rings when someone calls you',
    importance: Importance.max,
    sound: RawResourceAndroidNotificationSound('incoming_call'),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  );
  static const _quietChannel = AndroidNotificationChannel(
    'missed_and_reminders',
    'Missed calls and reminders',
    description: 'Calls you missed, and reminders to call people back',
    importance: Importance.high,
  );

  /// Sets up local notifications. Safe to call more than once, and from the
  /// background isolate.
  Future<void> init() => _ready ??= _init();

  Future<void> _init() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: onBackgroundAction,
    );
    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_callChannel);
    await android?.createNotificationChannel(_quietChannel);
  }

  /// Asks for permission and starts receiving calls on this phone. Call after
  /// signing in, so the token is stored against the right person.
  Future<void> start() async {
    try {
      await init();
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final response = launch!.notificationResponse;
        if (response != null) _onResponse(response);
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null) await _saveToken(token);
      await _tokenSub?.cancel();
      _tokenSub = messaging.onTokenRefresh.listen(_saveToken);
    } catch (e) {
      // Calls still ring while the app is open, so carry on without push.
      debugPrint('Notifications unavailable: $e');
    }
  }

  /// Stops calls for this account reaching this phone. Call before signing out.
  Future<void> stop() async {
    await _tokenSub?.cancel();
    _tokenSub = null;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({'fcmToken': FieldValue.delete()});
      }
      await _local.cancelAll();
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Could not unregister this phone: $e');
    }
  }

  Future<void> _saveToken(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'fcmToken': token,
      'fcmUpdatedAt': FieldValue.serverTimestamp(),
      'platform': defaultTargetPlatform.name,
    }, SetOptions(merge: true));
  }

  void _onResponse(NotificationResponse response) {
    if (response.actionId != _actionAnswer) return;
    final callId = callIdIn(response.payload);
    if (callId != null) onAnswer?.call(callId);
  }

  static String? callIdIn(String? payload) {
    if (payload == null) return null;
    try {
      final id = (jsonDecode(payload) as Map<String, dynamic>)['callId'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }

  /// The same key always gives the same id, in every isolate, so a push and
  /// the running app replace each other's notification instead of stacking.
  static int idFor(String key) {
    var hash = 7;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return hash;
  }

  Future<void> showIncomingCall({
    required String callId,
    required String name,
    required bool video,
  }) =>
      _try(() => _local.show(
            id: idFor(callId),
            title: name,
            body: video ? 'Incoming video call' : 'Incoming voice call',
            payload: jsonEncode({'type': 'incoming_call', 'callId': callId}),
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                _callChannel.id,
                _callChannel.name,
                channelDescription: _callChannel.description,
                importance: Importance.max,
                priority: Priority.max,
                category: AndroidNotificationCategory.call,
                visibility: NotificationVisibility.public,
                sound: _callChannel.sound,
                audioAttributesUsage: _callChannel.audioAttributesUsage,
                vibrationPattern: Int64List.fromList([0, 900, 600, 900]),
                // FLAG_INSISTENT: keep ringing until it's dealt with.
                additionalFlags: Int32List.fromList([4]),
                timeoutAfter: ringTimeout.inMilliseconds,
                fullScreenIntent: true,
                ongoing: true,
                autoCancel: false,
                actions: const [
                  AndroidNotificationAction(_actionDecline, 'Decline'),
                  AndroidNotificationAction(
                    _actionAnswer,
                    'Answer',
                    showsUserInterface: true,
                  ),
                ],
              ),
              iOS: const DarwinNotificationDetails(
                interruptionLevel: InterruptionLevel.timeSensitive,
              ),
            ),
          ));

  Future<void> showMissedCall({
    required String callId,
    required String name,
  }) =>
      _try(() => _local.show(
            id: idFor('missed_$callId'),
            title: 'Missed call',
            body: name,
            notificationDetails: _quiet(AndroidNotificationCategory.missedCall),
          ));

  Future<void> scheduleReminder({
    required String id,
    required String name,
    required String note,
    required DateTime at,
  }) =>
      _try(() => _local.zonedSchedule(
            id: idFor(id),
            title: 'Call $name back',
            body: note.isEmpty ? null : note,
            scheduledDate: tz.TZDateTime.from(at, tz.UTC),
            notificationDetails: _quiet(AndroidNotificationCategory.reminder),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          ));

  /// Removes the notification for a call or reminder.
  Future<void> cancelFor(String key) =>
      _try(() => _local.cancel(id: idFor(key)));

  NotificationDetails _quiet(AndroidNotificationCategory category) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          _quietChannel.id,
          _quietChannel.name,
          channelDescription: _quietChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          category: category,
        ),
        iOS: const DarwinNotificationDetails(),
      );

  Future<void> _try(Future<void> Function() action) async {
    try {
      await init();
      await action();
    } catch (e) {
      debugPrint('Notification failed: $e');
    }
  }
}
