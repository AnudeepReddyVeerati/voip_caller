/// Servers that help two phones reach each other.
///
/// STUN is enough on most home Wi-Fi. When both people are on mobile data or a
/// strict network such as a college one, a TURN relay is needed. Set your own
/// at build time:
///
///     flutter build apk \
///       --dart-define=TURN_URL=turn:your.server:3478 \
///       --dart-define=TURN_USER=... --dart-define=TURN_PASS=...
const _turnUrl = String.fromEnvironment('TURN_URL');
const _turnUser = String.fromEnvironment('TURN_USER');
const _turnPass = String.fromEnvironment('TURN_PASS');

final Map<String, dynamic> rtcConfig = {
  'sdpSemantics': 'unified-plan',
  'iceCandidatePoolSize': 2,
  'iceServers': [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    if (_turnUrl.isNotEmpty)
      {'urls': _turnUrl, 'username': _turnUser, 'credential': _turnPass}
    else
      // Shared public relay. No uptime guarantee.
      for (final url in const [
        'turn:openrelay.metered.ca:80',
        'turn:openrelay.metered.ca:443',
        'turn:openrelay.metered.ca:443?transport=tcp',
      ])
        {
          'urls': url,
          'username': 'openrelayproject',
          'credential': 'openrelayproject',
        },
  ],
};
