import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'call_model.dart';

class CallLogService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  String? get currentUserId => _auth.currentUser?.uid;

  Future<List<CallLog>> getUserCallLogs({int limit = 50}) async {
    try {
      final uid = currentUserId;
      if (uid == null) return [];

      final snap = await _firestore
          .collection('call_logs')
          .where('participants', arrayContains: uid)
          .orderBy('callStartTime', descending: true)
          .limit(limit)
          .get();

      return snap.docs.map((d) => CallLog.fromDoc(d)).toList();
    } on FirebaseException catch (e) {
      debugPrint('Error fetching user call logs [${e.code}]: ${e.message}');
      return [];
    } catch (e) {
      debugPrint('Error fetching user call logs: $e');
      return [];
    }
  }

  Future<List<CallLog>> getAllCallLogs({int limit = 500}) async {
    try {
      final snap = await _firestore
          .collection('call_logs')
          .orderBy('callStartTime', descending: true)
          .limit(limit)
          .get();

      return snap.docs.map((d) => CallLog.fromDoc(d)).toList();
    } on FirebaseException catch (e) {
      debugPrint('Error fetching all call logs [${e.code}]: ${e.message}');
      return [];
    } catch (e) {
      debugPrint('Error fetching all call logs: $e');
      return [];
    }
  }

  Future<bool> deleteCallLog(String callLogId) async {
    try {
      await _firestore.collection('call_logs').doc(callLogId).delete();
      return true;
    } catch (e) {
      debugPrint('Error deleting call log: $e');
      return false;
    }
  }

  Future<bool> clearAllCallLogs() async {
    try {
      final uid = currentUserId;
      if (uid == null) return false;

      final snap = await _firestore
          .collection('call_logs')
          .where('participants', arrayContains: uid)
          .get();

      // Use batch for better performance on call_logs only
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();

      return true;
    } catch (e) {
      debugPrint('Error clearing call logs: $e');
      return false;
    }
  }

  Future<bool> saveCallLog({
    required String callId,
    required String callerId,
    required String callerName,
    required String callerEmail,
    required String receiverId,
    required String receiverName,
    required String receiverEmail,
    required DateTime callStartTime,
    required DateTime callEndTime,
    required String callStatus,
    required String callType,
    required String direction,
    String? callLogId,
  }) async {
    try {
      // Validate inputs
      if (callId.isEmpty || callerId.isEmpty || receiverId.isEmpty) {
        debugPrint('Error: Invalid user IDs');
        return false;
      }

      final durationSeconds = callEndTime.difference(callStartTime).inSeconds;

      final payload = {
        'callId': callId,
        'callerId': callerId,
        'callerName': callerName,
        'callerEmail': callerEmail,
        'receiverId': receiverId,
        'receiverName': receiverName,
        'receiverEmail': receiverEmail,
        'callStartTime': Timestamp.fromDate(callStartTime),
        'callEndTime': Timestamp.fromDate(callEndTime),
        'durationSeconds': durationSeconds < 0 ? 0 : durationSeconds,
        'callStatus': callStatus,
        'callType': callType,
        'direction': direction,
        'participants': [callerId, receiverId],
        'createdAt': FieldValue.serverTimestamp(), // Use server timestamp
      };

      if (callLogId != null && callLogId.isNotEmpty) {
        await _firestore
            .collection('call_logs')
            .doc(callLogId)
            .set(payload, SetOptions(merge: true));
      } else {
        await _firestore.collection('call_logs').add(payload);
      }

      return true;
    } on FirebaseException catch (e) {
      debugPrint('Error saving call log [${e.code}]: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('Error saving call log: $e');
      return false;
    }
  }

  // Additional useful method
  Stream<List<CallLog>> getUserCallLogsStream({int limit = 50}) {
    final uid = currentUserId;
    if (uid == null) return Stream.value([]);

    return _firestore
        .collection('call_logs')
        .where('participants', arrayContains: uid)
        .orderBy('callStartTime', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => CallLog.fromDoc(d)).toList());
  }

  Future<bool> logMissedIncomingCallFromCallDoc(
    DocumentSnapshot<Map<String, dynamic>> callDoc, {
    required String currentUserId,
  }) async {
    try {
      final data = callDoc.data();
      if (data == null) return false;

      final callerId = data['callerId'] as String?;
      final receiverId = data['receiverId'] as String?;
      if (callerId == null ||
          receiverId == null ||
          receiverId != currentUserId) {
        return false;
      }

      final alreadyLogged = await _firestore
          .collection('call_logs')
          .where('callId', isEqualTo: callDoc.id)
          .where('receiverId', isEqualTo: receiverId)
          .where('direction', isEqualTo: 'incoming')
          .where('callStatus', isEqualTo: 'missed')
          .limit(1)
          .get();

      if (alreadyLogged.docs.isNotEmpty) return true;

      final callerUser =
          await _firestore.collection('users').doc(callerId).get();
      final receiverUser =
          await _firestore.collection('users').doc(receiverId).get();

      await saveCallLog(
        callId: callDoc.id,
        callLogId: '${callDoc.id}_$receiverId',
        callerId: callerId,
        callerName: (data['callerName'] as String?) ??
            (callerUser.data()?['displayName'] as String?) ??
            'User',
        callerEmail: (data['callerEmail'] as String?) ??
            (callerUser.data()?['email'] as String?) ??
            '',
        receiverId: receiverId,
        receiverName: (data['receiverName'] as String?) ??
            (receiverUser.data()?['displayName'] as String?) ??
            'User',
        receiverEmail: (data['receiverEmail'] as String?) ??
            (receiverUser.data()?['email'] as String?) ??
            '',
        callStartTime: _toDateTime(data['createdAt']) ?? DateTime.now(),
        callEndTime: _toDateTime(data['callEndTime']) ?? DateTime.now(),
        callStatus: 'missed',
        callType: (data['callType'] as String?) ?? 'audio',
        direction: 'incoming',
      );
      return true;
    } catch (e) {
      debugPrint('Error logging missed incoming call: $e');
      return false;
    }
  }

  Future<bool> markLatestMissedAsCancelledByCallback({
    required String currentUserId,
    required String otherUserId,
  }) async {
    try {
      final missedQuery = await _firestore
          .collection('call_logs')
          .where('callerId', isEqualTo: otherUserId)
          .where('receiverId', isEqualTo: currentUserId)
          .where('callStatus', isEqualTo: 'missed')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get();

      if (missedQuery.docs.isEmpty) return false;

      await missedQuery.docs.first.reference.update({
        'callStatus': 'cancelled_by_callback',
        'callbackUpdatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      debugPrint('Error marking missed call as cancelled by callback: $e');
      return false;
    }
  }

  DateTime? _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
