import 'package:cloud_firestore/cloud_firestore.dart';

import 'contact.dart';

/// One entry in your call history, seen from your side of the call.
class CallLog {
  final String id;
  final String callId;
  final String otherId;
  final String otherName;
  final String otherEmail;
  final bool outgoing;
  final bool video;
  final String status;
  final String note;
  final Duration duration;
  final DateTime at;

  const CallLog({
    required this.id,
    required this.callId,
    required this.otherId,
    required this.otherName,
    required this.otherEmail,
    required this.outgoing,
    required this.video,
    required this.status,
    required this.duration,
    required this.at,
    this.note = '',
  });

  factory CallLog.fromMap(String id, Map<String, dynamic> d, String myId) {
    final outgoing = d['callerId'] == myId;
    final side = outgoing ? 'receiver' : 'caller';
    final email = (d['${side}Email'] as String?) ?? '';
    final started = d['callStartTime'] ?? d['createdAt'];
    return CallLog(
      id: id,
      callId: (d['callId'] as String?) ?? id,
      otherId: (d['${side}Id'] as String?) ?? '',
      otherName: Contact.displayNameFrom(d['${side}Name'] as String?, email),
      otherEmail: email,
      outgoing: outgoing,
      video: d['callType'] == 'video',
      status: (d['callStatus'] as String?) ?? 'completed',
      note: (d['note'] as String?) ?? '',
      duration: Duration(seconds: (d['durationSeconds'] as num?)?.toInt() ?? 0),
      at: started is Timestamp ? started.toDate() : DateTime.now(),
    );
  }

  bool get answered => status == 'completed';

  /// A call you didn't pick up and haven't dealt with yet.
  bool get missed => !outgoing && status == 'missed';

  /// What happened, in words.
  String get summary {
    switch (status) {
      case 'completed':
        return outgoing ? 'Outgoing' : 'Incoming';
      case 'missed':
        return outgoing ? 'No answer' : 'Missed';
      case 'cancelled':
        return 'Cancelled';
      case 'cancelled_by_callback':
        return 'Missed, called back';
      case 'rejected':
        return outgoing ? 'Declined' : 'You declined';
      case 'callback_later':
        return outgoing ? 'Replied' : 'You replied';
      case 'busy':
        return 'On another call';
      case 'failed':
        return "Couldn't connect";
      default:
        return outgoing ? 'Outgoing' : 'Incoming';
    }
  }
}
