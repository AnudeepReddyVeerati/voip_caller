import 'package:cloud_firestore/cloud_firestore.dart';

import 'contact.dart';

/// A promise to call someone back. Backed by a document in `callbacks`.
class Reminder {
  final String id;
  final String targetId;
  final String targetName;
  final String targetEmail;
  final String note;
  final DateTime at;

  const Reminder({
    required this.id,
    required this.targetId,
    required this.targetName,
    required this.targetEmail,
    required this.note,
    required this.at,
  });

  factory Reminder.fromMap(String id, Map<String, dynamic> d) {
    final email = (d['targetEmail'] as String?) ?? '';
    final at = d['remindAt'];
    return Reminder(
      id: id,
      targetId: (d['targetId'] as String?) ?? '',
      targetName: Contact.displayNameFrom(d['targetName'] as String?, email),
      targetEmail: email,
      note: (d['message'] as String?) ?? '',
      at: at is Timestamp ? at.toDate() : DateTime.now(),
    );
  }

  bool isDue(DateTime now) => !at.isAfter(now);
}
