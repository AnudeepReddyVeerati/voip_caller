import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Servers that help two phones reach each other.
///
/// STUN is enough when both phones are on ordinary home Wi-Fi. On mobile data,
/// or a strict network such as a college one, calls need a TURN relay.
///
/// The relay is set in Firestore at `config/calls`, so it can be added or
/// changed without a new build:
///
///  * `turnUrls`: one or more addresses, separated by commas
///  * `turnUsername`, `turnPassword`
///  * `relayOnly` (optional): true sends every call through the relay, which
///    is the way to check that it works
class IceServers {
  IceServers._();
  static final instance = IceServers._();

  Map<String, dynamic>? _settings;
  StreamSubscription<Object?>? _sub;
  Completer<void> _loaded = Completer<void>();

  /// Keeps the settings up to date while signed in.
  void start() {
    _loaded = Completer<void>();
    _sub = FirebaseFirestore.instance.doc('config/calls').snapshots().listen(
      (snap) {
        _settings = snap.data();
        if (!_loaded.isCompleted) _loaded.complete();
      },
      onError: (Object e) {
        debugPrint('Relay settings: $e');
        if (!_loaded.isCompleted) _loaded.complete();
      },
    );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  /// Waits briefly if the settings are still loading, as when a notification
  /// has just started the app, but never holds a call up for long.
  Future<Map<String, dynamic>> config() async {
    await _loaded.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    return rtcConfig(_settings);
  }
}

/// The WebRTC configuration for [settings], the contents of `config/calls`.
Map<String, dynamic> rtcConfig(Map<String, dynamic>? settings) {
  final urls = '${settings?['turnUrls'] ?? ''}'
      .split(',')
      .map((u) => u.trim())
      .where((u) => u.startsWith('turn:') || u.startsWith('turns:'))
      .toList();
  return {
    'sdpSemantics': 'unified-plan',
    'iceCandidatePoolSize': 2,
    if (urls.isNotEmpty && settings?['relayOnly'] == true)
      'iceTransportPolicy': 'relay',
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      for (final url in urls)
        {
          'urls': url,
          'username': '${settings?['turnUsername'] ?? ''}'.trim(),
          'credential': '${settings?['turnPassword'] ?? ''}'.trim(),
        },
    ],
  };
}
