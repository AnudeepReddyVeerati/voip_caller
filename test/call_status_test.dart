import 'package:flutter_test/flutter_test.dart';
import 'package:voip_caller/calls/call_status.dart';
import 'package:voip_caller/calls/ice_servers.dart';
import 'package:voip_caller/models/call_log.dart';
import 'package:voip_caller/models/contact.dart';
import 'package:voip_caller/services/notification_service.dart';
import 'package:voip_caller/widgets/when.dart';

void main() {
  group('call outcomes', () {
    test('a hang-up after talking is completed', () {
      expect(endReasonFor(CallStatus.ended, wasConnected: true),
          EndReason.completed);
    });

    test('a hang-up before connecting is not logged as a finished call', () {
      final reason = endReasonFor(CallStatus.ended, wasConnected: false);
      expect(logStatusFor(reason), 'cancelled');
    });

    test('every finished status has a reason and a log entry', () {
      for (final status in CallStatus.terminal) {
        final reason = endReasonFor(status, wasConnected: false);
        expect(logStatusFor(reason), isNotEmpty);
      }
    });

    test('statuses in progress are not finished', () {
      for (final s in [
        CallStatus.calling,
        CallStatus.accepted,
        CallStatus.connected,
        null,
      ]) {
        expect(CallStatus.isTerminal(s), isFalse);
      }
    });

    test('an abandoned call goes stale, a new one does not', () {
      final now = DateTime(2026, 1, 1, 12);
      expect(isStale(now.subtract(const Duration(minutes: 5)), now), isTrue);
      expect(isStale(now.subtract(const Duration(seconds: 20)), now), isFalse);
      expect(isStale(null, now), isFalse);
    });

    test('a call is still fresh for as long as the caller waits', () {
      expect(staleAfter, greaterThan(ringTimeout));
    });
  });

  group('calling each other at once', () {
    test('both phones keep the same call', () {
      expect(keepsOwnCall(myId: 'asha', theirId: 'ravi'), isTrue);
      expect(keepsOwnCall(myId: 'ravi', theirId: 'asha'), isFalse);
    });

    test('the call that gave way is not a missed call', () {
      expect(CallStatus.isTerminal(CallStatus.merged), isTrue);
      expect(CallStatus.missedByReceiver, isNot(contains(CallStatus.merged)));
    });
  });

  test('the receiver never gives up before the caller does', () {
    expect(ringLimit, greaterThan(ringTimeout));
  });

  group('relay settings', () {
    List<dynamic> relays(Map<String, dynamic>? s) =>
        (rtcConfig(s)['iceServers'] as List)
            .where((e) => '${(e as Map)['urls']}'.startsWith('turn'))
            .toList();

    test('takes several addresses and ignores stray spaces', () {
      final found = relays({
        'turnUrls': ' turn:a:80, turn:a:443?transport=tcp ,',
        'turnUsername': 'me ',
        'turnPassword': ' pw',
      });
      expect(found, [
        {'urls': 'turn:a:80', 'username': 'me', 'credential': 'pw'},
        {
          'urls': 'turn:a:443?transport=tcp',
          'username': 'me',
          'credential': 'pw',
        },
      ]);
    });

    test('still works with nothing set, or nonsense', () {
      expect(relays(null), isEmpty);
      expect(relays({'turnUrls': 'http://a', 'relayOnly': true}), isEmpty);
      expect(rtcConfig({'relayOnly': true}).containsKey('iceTransportPolicy'),
          isFalse);
    });
  });

  group('history', () {
    Map<String, dynamic> log(String status) => {
          'callId': 'c',
          'callerId': 'asha',
          'callerName': 'Asha Menon',
          'receiverId': 'ravi',
          'receiverName': 'Ravi Teja',
          'callStatus': status,
        };

    test('shows the other person, whichever side you were on', () {
      expect(CallLog.fromMap('1', log('completed'), 'asha').otherName,
          'Ravi Teja');
      expect(CallLog.fromMap('1', log('completed'), 'ravi').otherName,
          'Asha Menon');
    });

    test('only the person who was called has missed it', () {
      expect(CallLog.fromMap('1', log('missed'), 'ravi').missed, isTrue);
      final caller = CallLog.fromMap('1', log('missed'), 'asha');
      expect(caller.missed, isFalse);
      expect(caller.summary, 'No answer');
    });
  });

  group('names', () {
    test('old accounts without a name use their email', () {
      expect(Contact.displayNameFrom('User', 'asha@example.com'), 'asha');
      expect(Contact.displayNameFrom(null, 'asha@example.com'), 'asha');
      expect(Contact.displayNameFrom('asha@example.com', ''), 'asha');
      expect(Contact.displayNameFrom(null, ''), 'Unknown');
    });

    test('initials survive odd spacing and emoji', () {
      expect(const Contact(id: '1', name: ' asha   menon ', email: '').initials,
          'AM');
      expect(
          const Contact(id: '1', name: '🎧 Ravi', email: '').initials, '🎧R');
    });
  });

  test('notification ids are stable and fit in 32 bits', () {
    final id = NotificationService.idFor('1767000000000123456');
    expect(id, NotificationService.idFor('1767000000000123456'));
    expect(id, isNot(NotificationService.idFor('1767000000000123457')));
    expect(id, inInclusiveRange(0, 0x7fffffff));
  });

  test('times read naturally', () {
    final now = DateTime(2026, 11, 5, 9);
    expect(dayLabel(DateTime(2026, 11, 5, 1), now), 'Today');
    expect(dayLabel(DateTime(2026, 11, 4, 23), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 11, 6), now), 'Tomorrow');
    expect(dayLabel(DateTime(2025, 11, 3), now), 'Mon 3 Nov 2025');
    expect(timer(const Duration(minutes: 4, seconds: 5)), '4:05');
    expect(timer(const Duration(hours: 1, minutes: 4, seconds: 12)), '1:04:12');
    expect(lastActive(now.subtract(const Duration(days: 1)), now),
        'Active 1 day ago');
  });
}
