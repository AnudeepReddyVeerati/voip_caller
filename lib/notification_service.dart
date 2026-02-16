import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'app_navigator.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  StreamSubscription<RemoteMessage>? _messageSub;
  StreamSubscription<RemoteMessage>? _messageOpenedSub;
  StreamSubscription<String>? _tokenRefreshSub;

  static const String _channelId = 'incoming_call_channel';
  static const String _channelName = 'Incoming Calls';
  static const String _channelDescription = 'Notifications for incoming calls';
  static const String _ongoingCallChannelId = 'ongoing_call_channel';
  static const String _ongoingCallChannelName = 'Ongoing Calls';
  static const String _ongoingCallChannelDescription =
      'Persistent notification while a call is active';

  Future<void> init() async {
    if (_initialized) return;

    try {
      // Initialize local notifications
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      await _local.initialize(
        settings: const InitializationSettings(android: android, iOS: ios),
        onDidReceiveNotificationResponse: _onNotificationTapped,
      );

      // Create notification channel for Android
      final AndroidFlutterLocalNotificationsPlugin? androidImpl =
          _local.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      await _ensureChannel(androidImpl);

      // Request FCM permissions
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
        criticalAlert: false,
        announcement: false,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        debugPrint('User granted notification permission');
      } else if (settings.authorizationStatus ==
          AuthorizationStatus.provisional) {
        debugPrint('User granted provisional notification permission');
      } else {
        debugPrint('User declined or has not accepted notification permission');
      }

      // Listen to foreground messages
      _messageSub = FirebaseMessaging.onMessage.listen((message) async {
        debugPrint('Received foreground message: ${message.messageId}');
        await _handleIncomingMessage(message);
      });

      // Listen to messages that opened the app
      _messageOpenedSub =
          FirebaseMessaging.onMessageOpenedApp.listen((message) {
        debugPrint('App opened from notification: ${message.messageId}');
        _handleNotificationOpen(message);
      });

      // Check if app was opened from a terminated state
      final initialMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        debugPrint(
            'App opened from terminated state: ${initialMessage.messageId}');
        _handleNotificationOpen(initialMessage);
      }

      // Register device token
      await registerDeviceToken();

      // Listen for token refresh
      _tokenRefreshSub =
          FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        debugPrint('FCM token refreshed: $newToken');
        _updateDeviceToken(newToken);
      });

      _initialized = true;
    } catch (e) {
      debugPrint('Failed to initialize notifications: $e');
      rethrow;
    }
  }

  Future<void> _ensureChannel(
    AndroidFlutterLocalNotificationsPlugin? androidImpl,
  ) async {
    if (androidImpl == null) return;

    try {
      const channel = AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        enableLights: true,
        showBadge: true,
      );
      await androidImpl.createNotificationChannel(channel);
      const ongoingChannel = AndroidNotificationChannel(
        _ongoingCallChannelId,
        _ongoingCallChannelName,
        description: _ongoingCallChannelDescription,
        importance: Importance.low,
        playSound: false,
      );
      await androidImpl.createNotificationChannel(ongoingChannel);
      debugPrint('Notification channel created successfully');
    } catch (e) {
      debugPrint('Failed to create notification channel: $e');
    }
  }

  Future<void> _handleIncomingMessage(RemoteMessage message) async {
    final notification = message.notification;
    final data = message.data;
    final type = data['type'] as String?;
    final isCallType = type == 'call' || type == 'incoming_call';

    if (notification != null) {
      final title = notification.title ?? 'Incoming Call';
      final body = notification.body ?? 'Tap to answer';
      await showIncomingCallNotification(
        title: title,
        body: body,
        callStyle: isCallType,
        payload: data,
      );
    } else if (data.isNotEmpty) {
      // Handle data-only messages
      final title = data['title'] ?? 'Incoming Call';
      final body = data['body'] ?? 'Tap to answer';
      await showIncomingCallNotification(
        title: title,
        body: body,
        callStyle: isCallType,
        payload: data,
      );
    }
  }

  void _handleNotificationOpen(RemoteMessage message) {
    final data = message.data;
    debugPrint('Notification opened with data: $data');
    _routeFromPayload(data);
  }

  Future<void> _onNotificationTapped(NotificationResponse response) async {
    debugPrint('Notification tapped: ${response.payload}');
    final payload = response.payload;
    if (payload == null) return;

    Map<String, dynamic> data;
    try {
      data = jsonDecode(payload) as Map<String, dynamic>;
      debugPrint('Parsed local notification payload: $data');
    } catch (e) {
      debugPrint('Failed to parse notification payload: $e');
      return;
    }

    final actionId = response.actionId;
    if (actionId == 'ACCEPT') {
      _routeFromPayload(data);
      return;
    }

    if (actionId == 'REJECT') {
      final callId = data['callId'] as String?;
      if (callId != null && callId.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('calls')
              .doc(callId)
              .update({
            'status': 'ended',
            'endedAt': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          debugPrint('Failed to reject call from notification: $e');
        }
      }
      return;
    }

    _routeFromPayload(data);
  }

  void _routeFromPayload(Map<String, dynamic> data) {
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;

    final type = data['type'] as String?;
    if (type == 'incoming_call' ||
        type == 'callback_reminder' ||
        data['callId'] != null) {
      nav.pushNamedAndRemoveUntil('/users', (route) => false);
    }
  }

  Future<void> showIncomingCallNotification({
    required String title,
    required String body,
    Map<String, dynamic>? payload,
    int id = 1001,
    bool callStyle = true,
  }) async {
    try {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 1000, 500, 1000]),
          enableLights: true,
          color: const Color(0xFF2196F3),
          icon: '@mipmap/ic_launcher',
          sound: callStyle
              ? const RawResourceAndroidNotificationSound('incoming_call')
              : null,
          fullScreenIntent: callStyle,
          category: callStyle ? AndroidNotificationCategory.call : null,
          visibility: NotificationVisibility.public,
          ongoing: callStyle,
          autoCancel: !callStyle,
          actions: callStyle
              ? <AndroidNotificationAction>[
                  const AndroidNotificationAction(
                    'ACCEPT',
                    'Accept',
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                  const AndroidNotificationAction(
                    'REJECT',
                    'Reject',
                    cancelNotification: true,
                  ),
                ]
              : <AndroidNotificationAction>[],
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: 'default',
          interruptionLevel: InterruptionLevel.critical,
        ),
      );

      final String? payloadString =
          payload != null ? jsonEncode(payload) : null;

      await _local.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payloadString,
      );
    } catch (e) {
      debugPrint('Failed to show notification: $e');
    }
  }

  Future<void> cancelNotification(int id) async {
    try {
      await _local.cancel(id: id);
    } catch (e) {
      debugPrint('Failed to cancel notification: $e');
    }
  }

  Future<void> showOngoingCallNotification({
    required String title,
    required String body,
    int id = 9001,
  }) async {
    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _ongoingCallChannelId,
          _ongoingCallChannelName,
          channelDescription: _ongoingCallChannelDescription,
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          category: AndroidNotificationCategory.call,
        ),
      );

      await _local.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (e) {
      debugPrint('Failed to show ongoing call notification: $e');
    }
  }

  Future<void> cancelAllNotifications() async {
    try {
      await _local.cancelAll();
    } catch (e) {
      debugPrint('Failed to cancel all notifications: $e');
    }
  }

  Future<void> registerDeviceToken() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        debugPrint('No user logged in, skipping token registration');
        return;
      }

      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        debugPrint('Failed to get FCM token');
        return;
      }

      await _updateDeviceToken(token);
    } catch (e) {
      debugPrint('Failed to register device token: $e');
    }
  }

  Future<void> _updateDeviceToken(String token) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'fcmToken': token,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
        'platform': _getPlatform(),
      }, SetOptions(merge: true));

      debugPrint('FCM token updated successfully: $token');
    } catch (e) {
      debugPrint('Failed to update device token: $e');
    }
  }

  String _getPlatform() {
    // You can use Platform.isAndroid/Platform.isIOS if you import dart:io
    // For now, returning generic platform info
    return 'mobile';
  }

  Future<void> unregisterDeviceToken() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({
        'fcmToken': FieldValue.delete(),
      });

      await FirebaseMessaging.instance.deleteToken();
      debugPrint('FCM token unregistered successfully');
    } catch (e) {
      debugPrint('Failed to unregister device token: $e');
    }
  }

  Future<void> dispose() async {
    await _messageSub?.cancel();
    await _messageOpenedSub?.cancel();
    await _tokenRefreshSub?.cancel();
    _initialized = false;
  }

  // Get current notification permission status
  Future<bool> areNotificationsEnabled() async {
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint('Failed to check notification permission: $e');
      return false;
    }
  }

  // Show a callback reminder notification
  Future<void> showCallbackReminder({
    required String targetName,
    required String message,
    Map<String, dynamic>? payload,
    int id = 2001,
  }) async {
    await showIncomingCallNotification(
      title: 'Callback Reminder',
      body: 'Time to call back $targetName: $message',
      payload: payload,
      id: id,
      callStyle: false,
    );
  }

  Future<void> sendIncomingCallPush({
    required String token,
    required String callId,
    required String callerId,
    required String callerEmail,
    required String callType,
  }) async {
    debugPrint(
      'sendIncomingCallPush requires backend/Cloud Function. '
      'token=$token, callId=$callId, callerId=$callerId, callType=$callType',
    );
  }

  // Show a missed call notification
  Future<void> showMissedCallNotification({
    required String callerName,
    int id = 3001,
  }) async {
    await showIncomingCallNotification(
      title: 'Missed Call',
      body: 'You missed a call from $callerName',
      id: id,
      callStyle: false,
    );
  }
}

// Import this in main.dart
