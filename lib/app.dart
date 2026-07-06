import 'package:flutter/material.dart';

import 'screens/loading_screen.dart';

class ThunderFruitsApp extends StatelessWidget {
  const ThunderFruitsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Thunder Fruits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFFFFC107),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        fontFamily: 'Roboto',
      ),
      home: const LoadingScreen(),
    );
  }
}
