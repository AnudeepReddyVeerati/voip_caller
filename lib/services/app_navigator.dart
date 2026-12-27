import 'package:flutter/material.dart';

/// Lets calls open their screen from anywhere, without a BuildContext.
final appNavigatorKey = GlobalKey<NavigatorState>();
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();
