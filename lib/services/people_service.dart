import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/contact.dart';

/// Private to you: who's on your speed dial, and which missed calls you've
/// already looked at.
class UserSettings {
  final List<String> speedDial;
  final DateTime? missedSeenAt;
  const UserSettings({this.speedDial = const [], this.missedSeenAt});
}

class PeopleService {
  final _db = FirebaseFirestore.instance;

  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  DocumentReference<Map<String, dynamic>> get _me =>
      _db.collection('users').doc(_uid);
  DocumentReference<Map<String, dynamic>> get _settings =>
      _me.collection('private').doc('settings');

  /// Everyone on the app, including you, keyed by id.
  Stream<Map<String, Contact>> watchEveryone() =>
      _db.collection('users').snapshots().map((snap) => {
            for (final d in snap.docs) d.id: Contact.fromMap(d.id, d.data()),
          });

  Stream<UserSettings> watchSettings() => _settings.snapshots().map((snap) {
        final d = snap.data() ?? const {};
        final seen = d['missedSeenAt'];
        return UserSettings(
          speedDial: List<String>.from(d['speedDial'] as List? ?? const []),
          missedSeenAt: seen is Timestamp ? seen.toDate() : null,
        );
      });

  Future<void> setPresence(bool online) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await _me.set({
      'uid': user.uid,
      'email': user.email,
      'isOnline': online,
      'lastSeen': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> saveProfile({
    required String name,
    required String about,
    required int color,
  }) async {
    await FirebaseAuth.instance.currentUser!.updateDisplayName(name);
    await _me.set({
      'displayName': name,
      'bio': about,
      'color': color,
    }, SetOptions(merge: true));
  }

  Future<void> setSpeedDial(String personId, bool on) => _settings.set({
        'speedDial': on
            ? FieldValue.arrayUnion([personId])
            : FieldValue.arrayRemove([personId]),
      }, SetOptions(merge: true));

  Future<void> markMissedSeen() => _settings.set({
        'missedSeenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
}
