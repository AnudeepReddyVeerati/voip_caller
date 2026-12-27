import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/contact.dart';
import '../models/reminder.dart';
import 'notification_service.dart';

/// Reminders to call someone back.
///
/// The document is the source of truth; a matching notification is scheduled
/// on this phone so the reminder still arrives if the app is closed.
class ReminderService {
  final _callbacks = FirebaseFirestore.instance.collection('callbacks');

  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  /// Soonest first.
  Stream<List<Reminder>> watchPending() => _callbacks
      .where('ownerId', isEqualTo: _uid)
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((snap) =>
          snap.docs.map((d) => Reminder.fromMap(d.id, d.data())).toList()
            ..sort((a, b) => a.at.compareTo(b.at)));

  Future<void> add(Contact person, DateTime at, {String note = ''}) async {
    final ref = _callbacks.doc();
    await ref.set({
      'callbackId': ref.id,
      'ownerId': _uid,
      'targetId': person.id,
      'targetName': person.name,
      'targetEmail': person.email,
      'message': note,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'remindAt': Timestamp.fromDate(at),
    });
    await NotificationService.instance
        .scheduleReminder(id: ref.id, name: person.name, note: note, at: at);
  }

  Future<void> snooze(Reminder r, Duration by) async {
    final at = DateTime.now().add(by);
    await _callbacks.doc(r.id).update({
      'remindAt': Timestamp.fromDate(at),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await NotificationService.instance
        .scheduleReminder(id: r.id, name: r.targetName, note: r.note, at: at);
  }

  Future<void> complete(String id) async {
    await _callbacks.doc(id).update({
      'status': 'completed',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await NotificationService.instance.cancelFor(id);
  }
}
