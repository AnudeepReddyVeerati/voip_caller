import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import 'calls/call_coordinator.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'services/app_navigator.dart';
import 'services/notification_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(onBackgroundPush);
  runApp(const VoipApp());
}

class VoipApp extends StatefulWidget {
  const VoipApp({super.key});

  @override
  State<VoipApp> createState() => _VoipAppState();
}

class _VoipAppState extends State<VoipApp> {
  CallCoordinator? _coordinator;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    FirebaseAuth.instance.authStateChanges().listen(_onUser);
  }

  void _onUser(User? user) {
    if (_ready && user?.uid == _coordinator?.myId) return;
    // Leave any screen that belonged to whoever was signed in before.
    appNavigatorKey.currentState?.popUntil((r) => r.isFirst);
    _coordinator?.dispose();
    setState(() {
      _ready = true;
      _coordinator = user == null ? null : CallCoordinator(myId: user.uid);
    });
    _coordinator?.start();
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = _coordinator;
    // Above the navigator, so sheets and pushed screens can reach it too.
    return CallScope(
      coordinator: coordinator,
      child: MaterialApp(
        navigatorKey: appNavigatorKey,
        scaffoldMessengerKey: appMessengerKey,
        debugShowCheckedModeBanner: false,
        title: 'VoIP Caller',
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: !_ready
            ? const Scaffold()
            : coordinator == null
                ? const LoginScreen()
                : HomeShell(key: ValueKey(coordinator.myId)),
      ),
    );
  }
}
