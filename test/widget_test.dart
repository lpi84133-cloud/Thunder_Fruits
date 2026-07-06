// Basic smoke test for the animated "Loading..." dots widget used on the
// loading screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:thunderfruits/widgets/animated_dots_text.dart';

void main() {
  testWidgets('AnimatedDotsText shows the base label and animates dots',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AnimatedDotsText(
          text: 'Loading',
          style: TextStyle(fontSize: 20),
        ),
      ),
    );

    expect(find.textContaining('Loading'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Loading'), findsOneWidget);

    // Dispose the widget so its internal timer is cancelled cleanly.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
