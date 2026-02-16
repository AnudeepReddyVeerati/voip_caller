import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class UserService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> registerOrGetUser(String email, String password) async {
    try {
      final userCred = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = userCred.user;
      if (user == null) {
        // ignore: avoid_print
        debugPrint('Sign-in succeeded but user is null');
        return;
      }

      await _firestore.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'email': user.email ?? email,
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // ignore: avoid_print
      debugPrint('User already exists: ${user.uid}');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        try {
          final userCred = await _auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
          final user = userCred.user;
          if (user == null) {
            // ignore: avoid_print
            debugPrint('User creation succeeded but user is null');
            return;
          }

          await _firestore.collection('users').doc(user.uid).set({
            'uid': user.uid,
            'email': user.email ?? email,
            'createdAt': FieldValue.serverTimestamp(),
            'lastSeen': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          // ignore: avoid_print
          debugPrint('User created: ${user.uid}');
        } on FirebaseAuthException catch (ce) {
          // ignore: avoid_print
          debugPrint('User creation error: ${ce.code} - ${ce.message}');
          rethrow;
        }
      } else {
        // ignore: avoid_print
        debugPrint('Auth Error: ${e.code} - ${e.message}');
        rethrow;
      }
    }
  }
}
