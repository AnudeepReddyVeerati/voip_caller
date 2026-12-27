import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../calls/call_status.dart';
import '../models/contact.dart';
import 'app_error.dart';

typedef CallDoc = DocumentReference<Map<String, dynamic>>;

/// Reads and writes `calls`, the documents two phones use to find each other.
class CallService {
  final _db = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) throw AppException('You are not signed in.');
    return user.uid;
  }

  CallDoc doc(String callId) => _db.collection('calls').doc(callId);

  static const _patience = Duration(seconds: 12);

  static String _newId() =>
      '${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(999999)}';

  Future<String> create({
    required Contact me,
    required Contact to,
    required bool video,
  }) async {
    final id = _newId();
    // A transaction, because a plain write made offline is kept and sent later,
    // which would ring their phone long after you gave up.
    final write = _db.runTransaction((tx) async {
      tx.set(doc(id), {
        'callId': id,
        'callerId': _uid,
        'callerName': me.name,
        'callerEmail': me.email,
        'receiverId': to.id,
        'receiverName': to.name,
        'receiverEmail': to.email,
        'participants': [_uid, to.id],
        'callType': video ? 'video' : 'audio',
        'callerVideo': video,
        'receiverVideo': false,
        'status': CallStatus.calling,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    try {
      await write.timeout(_patience);
    } on TimeoutException {
      write
          .then((_) => finish(id, CallStatus.cancelled))
          .catchError((_) => false);
      throw AppException(
          "Couldn't place the call. Check your connection and try again.");
    } on FirebaseException catch (e) {
      throw mapFirestoreException(e);
    }
    return id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> incoming() => _db
      .collection('calls')
      .where('receiverId', isEqualTo: _uid)
      .where('status', isEqualTo: CallStatus.calling)
      .snapshots();

  /// Calls to you that ended before you could answer.
  Stream<QuerySnapshot<Map<String, dynamic>>> unanswered() => _db
      .collection('calls')
      .where('receiverId', isEqualTo: _uid)
      .where('status', whereIn: CallStatus.missedByReceiver)
      .snapshots();

  /// Tells the caller your phone is ringing.
  Future<void> markRinging(String callId) =>
      doc(callId).update({'incomingReceivedAt': FieldValue.serverTimestamp()});

  /// Answers the call. Returns false if the caller has already given up.
  Future<bool> accept(String callId, {required bool video}) =>
      _db.runTransaction<bool>((tx) async {
        final snap = await tx.get(doc(callId));
        if (snap.data()?['status'] != CallStatus.calling) return false;
        tx.update(doc(callId), {
          'status': CallStatus.accepted,
          'receiverVideo': video,
          'acceptedAt': FieldValue.serverTimestamp(),
        });
        return true;
      }).timeout(_patience);

  /// Moves the call to a finished [status], unless it's already finished.
  ///
  /// With [onlyIfRinging] the call is left alone once it has been answered.
  /// Returns true if this side is the one that finished it.
  Future<bool> finish(
    String callId,
    String status, {
    bool onlyIfRinging = false,
    String? message,
  }) =>
      _db.runTransaction((tx) async {
        final snap = await tx.get(doc(callId));
        final current = snap.data()?['status'] as String?;
        if (!snap.exists || CallStatus.isTerminal(current)) return false;
        if (onlyIfRinging && current != CallStatus.calling) return false;
        tx.update(doc(callId), {
          'status': status,
          'endedAt': FieldValue.serverTimestamp(),
          if (message != null) 'replyMessage': message,
        });
        return true;
      });
}
