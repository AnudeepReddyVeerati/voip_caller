import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/call_log.dart';

/// Your call history. Each side of a call keeps its own copy, stored as
/// `call_logs/{callId}_{userId}`, so deleting yours never touches theirs.
class CallLogService {
  final _logs = FirebaseFirestore.instance.collection('call_logs');

  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  /// Newest first. Sorted here rather than in the query so it needs no index.
  Stream<List<CallLog>> watch() {
    final uid = _uid;
    return _logs.where('participants', arrayContains: uid).snapshots().map(
        (snap) => snap.docs
            .where((d) => d.id.endsWith('_$uid'))
            .map((d) => CallLog.fromMap(d.id, d.data(), uid))
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at)));
  }

  /// Saves your side of a finished call.
  ///
  /// [call] is the `calls` document, which already names both people.
  Future<void> save({
    required String callId,
    required Map<String, dynamic> call,
    required String status,
    required bool video,
    DateTime? startedAt,
    Duration duration = Duration.zero,
    String note = '',
  }) {
    final created = call['createdAt'];
    final start =
        startedAt ?? (created is Timestamp ? created.toDate() : DateTime.now());
    return _logs.doc('${callId}_$_uid').set({
      'callId': callId,
      'ownerId': _uid,
      for (final key in const [
        'callerId',
        'callerName',
        'callerEmail',
        'receiverId',
        'receiverName',
        'receiverEmail',
      ])
        key: call[key] ?? '',
      'participants': [call['callerId'], call['receiverId']],
      'direction': call['callerId'] == _uid ? 'outgoing' : 'incoming',
      'callType': video ? 'video' : 'audio',
      'callStatus': status,
      'note': note,
      'durationSeconds': duration.inSeconds,
      'callStartTime': Timestamp.fromDate(start),
      'callEndTime': Timestamp.fromDate(start.add(duration)),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> markCalledBack(String logId) =>
      _logs.doc(logId).update({'callStatus': 'cancelled_by_callback'});

  Future<void> delete(String logId) => _logs.doc(logId).delete();

  Future<void> deleteAll(Iterable<CallLog> logs) async {
    final ids = logs.map((l) => l.id).toList();
    // A Firestore batch holds at most 500 writes.
    for (var i = 0; i < ids.length; i += 400) {
      final batch = FirebaseFirestore.instance.batch();
      for (final id in ids.skip(i).take(400)) {
        batch.delete(_logs.doc(id));
      }
      await batch.commit();
    }
  }
}
