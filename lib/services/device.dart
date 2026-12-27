import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Things the phone itself does during a call. All of these are Android only
/// and quietly do nothing elsewhere.
abstract final class Device {
  static const _channel = MethodChannel('voip_caller/device');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Keeps the screen awake, for video.
  static Future<void> keepScreenOn(bool on) => _invoke('keepScreenOn', on);

  /// Turns the screen off while the phone is held to your ear.
  static Future<void> earSensor(bool on) => _invoke('earSensor', on);

  static Future<void> _invoke(String method, bool on) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>(method, on);
    } catch (e) {
      debugPrint('$method failed: $e');
    }
  }

  /// Keeps the microphone working when the app is in the background. Android
  /// requires microphone permission before this is called.
  static Future<void> startCallService(String name) async {
    if (!_android) return;
    try {
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'ongoing_call_channel',
          channelName: 'Ongoing calls',
          channelDescription: 'Shown while you are on a call',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
        ),
        iosNotificationOptions: const IOSNotificationOptions(),
        foregroundTaskOptions: const ForegroundTaskOptions(
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
      await FlutterForegroundTask.startService(
        notificationTitle: 'On a call with $name',
        notificationText: 'Tap to return to the call',
      );
    } catch (e) {
      debugPrint('Call service failed to start: $e');
    }
  }

  static Future<void> stopCallService() async {
    if (!_android) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('Call service failed to stop: $e');
    }
  }
}
