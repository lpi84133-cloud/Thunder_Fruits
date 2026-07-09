import 'package:flutter/material.dart';

import 'portal/entry_pilot.dart';

/// Root MaterialApp. Owns a global navigator key so callbacks that
/// outlive individual routes (FCM token refresh replays, offline
/// snackbars, etc.) can navigate without a subtree context.
class ThunderFruitsApp extends StatelessWidget {
  const ThunderFruitsApp({super.key});

  static final GlobalKey<NavigatorState> navKey =
      GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Thunder Fruits',
      navigatorKey: navKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFFFFC107),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        fontFamily: 'Roboto',
      ),
      home: const EntryPilot(),
    );
  }
}
