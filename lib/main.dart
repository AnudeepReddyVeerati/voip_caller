import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'call_service.dart';
import 'screens/login_screen.dart';
import 'screens/users_screen.dart'; // Users / contacts screen
import 'app_error.dart';
import 'notification_service.dart';
import 'app_navigator.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  await NotificationService.instance.init();

  final data = message.data;
  if (data['type'] == 'call' || data['type'] == 'incoming_call') {
    final callId = data['callId'] ?? '';
    await NotificationService.instance.showIncomingCallNotification(
      title: 'Incoming Call',
      body: 'Someone is calling you...',
      id: callId.hashCode,
      callStyle: true,
      payload: data,
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    await NotificationService.instance.init();
  } on FirebaseException catch (e) {
    final appError = mapFirestoreException(e);
    debugPrint(
        'Firebase init failed: ${appError.code} - ${appError.originalMessage}');
  } catch (e) {
    debugPrint('Firebase init failed: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final CallService service = CallService();
  StreamSubscription<User?>? _authSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeApp();
    _listenToAuthChanges();
  }

  @override
  void dispose() {
    _cleanup();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _initializeApp() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      await service.setUserOnline().catchError((e) {
        debugPrint('Failed to set user online: $e');
      });
    }
  }

  void _listenToAuthChanges() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        service.setUserOnline().catchError((_) {});
      } else {
        _cleanup();
      }
    });
  }

  void _cleanup() {
    _authSub?.cancel();
    _authSub = null;
    service.setUserOffline().catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        service.setUserOnline().catchError((_) {});
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        // Strict presence: mark offline as soon as app leaves foreground.
        service.setUserOffline().catchError((_) {});
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        service.setUserOffline().catchError((_) {});
        break;
    }
  }

  // Incoming call detection is handled in UsersScreen.

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'VOIP App',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.blue,
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.black,
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
        ),
      ),
      routes: {
        '/login': (_) => const LoginScreen(),
        '/users': (_) => const UsersScreen(),
      },
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }

          if (snapshot.hasData && snapshot.data != null) {
            // Go directly to the users / contacts screen after login
            return const UsersScreen();
          }

          return const LoginScreen();
        },
      ),
    );
  }
}
