import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thunderfruits/game/container_model.dart';
import 'package:thunderfruits/game/item_type.dart';
import 'package:thunderfruits/widgets/container_widget.dart';

Widget _wrap(Widget child, Size cellSize) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: cellSize.width,
          height: cellSize.height,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a full basket (4 items) never overflows, at several cell sizes',
      (WidgetTester tester) async {
    final container = GameContainer(
      id: 0,
      kind: ContainerKind.basket,
      capacity: 4,
      items: [ItemType.apple, ItemType.orange, ItemType.apple, ItemType.apple],
    );

    for (final cellSize in [
      const Size(80, 130),
      const Size(100, 160),
      const Size(130, 210),
      const Size(70, 200),
    ]) {
      await tester.pumpWidget(
        _wrap(
          ContainerWidget(
            container: container,
            isSelected: false,
            isHintSource: false,
            isHintTarget: false,
            onTap: () {},
          ),
          cellSize,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull,
          reason: 'Overflow or render error at cell size $cellSize');
    }
  });

  testWidgets('a full thunder vessel (3 mixed items) never overflows',
      (WidgetTester tester) async {
    final vessel = GameContainer(
      id: 0,
      kind: ContainerKind.thunderVessel,
      capacity: 3,
      items: [ItemType.apple, ItemType.blueCrystal, ItemType.watermelon],
    );

    await tester.pumpWidget(
      _wrap(
        ContainerWidget(
          container: vessel,
          isSelected: true,
          isHintSource: false,
          isHintTarget: false,
          onTap: () {},
        ),
        const Size(90, 150),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  });
}
