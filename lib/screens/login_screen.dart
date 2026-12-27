import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/app_error.dart';
import '../theme.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // On success the app swaps this screen for the home screen by itself.
    await runAuth(
      () => FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      ),
      onError: (message) => _error = message,
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _resetPassword() async {
    final problem = checkEmail(_email.text);
    if (problem != null) {
      setState(() => _error = 'Type your email above, then tap this again.');
      return;
    }
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    final sent = await runAuth(
      () => FirebaseAuth.instance
          .sendPasswordResetEmail(email: _email.text.trim()),
      onError: (message) => _error = message,
    );
    if (sent) {
      messenger.showSnackBar(const SnackBar(
        content: Text('If that address has an account, a reset link is on its '
            'way. Check your spam folder too.'),
      ));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Sign in',
      error: _error,
      form: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                hint: AutofillHints.password,
                onSubmitted: _signIn,
                validator: (v) =>
                    (v ?? '').isEmpty ? 'Enter your password' : null,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _resetPassword,
                  child: const Text('Reset password'),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _signIn,
                child: Text(_busy ? 'Signing in…' : 'Sign in'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => const RegisterScreen()),
                        ),
                child: const Text('Create an account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Runs a sign-in step and turns failures into a sentence. True if it worked.
Future<bool> runAuth(
  Future<void> Function() action, {
  required void Function(String message) onError,
}) async {
  try {
    await action();
    return true;
  } on FirebaseAuthException catch (e) {
    onError(authErrorMessage(e.code));
  } catch (e) {
    debugPrint('Auth: $e');
    onError('Something went wrong. Check your connection and try again.');
  }
  return false;
}

String? checkEmail(String? value) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((value ?? '').trim())
        ? null
        : 'Enter an email address like name@example.com';

/// The layout shared by signing in and creating an account: a keypad of
/// people's colours above the form.
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.title,
    required this.form,
    this.error,
    this.back = false,
  });

  final String title;
  final Widget form;
  final String? error;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (back)
                    const Align(
                        alignment: Alignment.centerLeft, child: BackButton())
                  else
                    const _ColorKeys(),
                  const SizedBox(height: 24),
                  Text(title, style: theme.textTheme.displaySmall),
                  const SizedBox(height: 20),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: theme.textTheme.bodyLarge!
                              .copyWith(color: theme.colorScheme.error),
                        ),
                      ),
                    ),
                  form,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorKeys extends StatelessWidget {
  const _ColorKeys();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (var i = 0; i < PersonColor.all.length; i++)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: PersonColor.all[i].fill,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: i == 0
                    ? Icon(Icons.call_rounded,
                        color: PersonColor.all[i].on, size: 34)
                    : null,
              ),
          ],
        ),
      );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.validator,
    required this.hint,
    required this.onSubmitted,
    this.helper,
  });

  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final String hint;
  final String? helper;
  final VoidCallback onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        autofillHints: [widget.hint],
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => widget.onSubmitted(),
        decoration: InputDecoration(
          labelText: 'Password',
          helperText: widget.helper,
          suffixIcon: IconButton(
            icon: Icon(_hidden
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined),
            tooltip: _hidden ? 'Show password' : 'Hide password',
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
        validator: widget.validator,
      );
}
