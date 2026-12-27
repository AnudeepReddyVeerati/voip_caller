import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'login_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final name = _name.text.trim();
    final email = _email.text.trim();
    // Signing in moves the app to the home screen, which closes this one, so
    // nothing after the first line may rely on it still being here.
    await runAuth(
      () async {
        final created = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(
                email: email, password: _password.text);
        final user = created.user!;
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'email': email,
          'displayName': name,
          'bio': '',
          'isOnline': true,
          'createdAt': FieldValue.serverTimestamp(),
          'lastSeen': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        await user.updateDisplayName(name);
      },
      onError: (message) => _error = message,
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Create an account',
      error: _error,
      back: true,
      form: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  helperText: 'Shown on their screen when you call',
                  counterText: '',
                ),
                validator: (v) => (v ?? '').trim().length < 2
                    ? 'Use at least 2 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Email'),
                validator: checkEmail,
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _password,
                hint: AutofillHints.newPassword,
                helper: 'At least 6 characters',
                onSubmitted: _create,
                validator: (v) =>
                    (v ?? '').length < 6 ? 'Use at least 6 characters' : null,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: Text(_busy ? 'Creating account…' : 'Create account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
