import 'package:flutter_test/flutter_test.dart';
import 'package:thunderfruits/game/board_state.dart';
import 'package:thunderfruits/game/container_model.dart';
import 'package:thunderfruits/game/item_type.dart';
import 'package:thunderfruits/game/level.dart';
import 'package:thunderfruits/game/solver.dart';

void main() {
  group('BoardState core rules', () {
    test('a container only accepts an empty slot or a matching top item', () {
      final basket = GameContainer(id: 0, kind: ContainerKind.basket, capacity: 4)
        ..items.addAll([ItemType.apple, ItemType.apple]);
      expect(basket.canAccept(ItemType.apple), isTrue);
      expect(basket.canAccept(ItemType.orange), isFalse);

      final empty = GameContainer(id: 1, kind: ContainerKind.vase, capacity: 4);
      expect(empty.canAccept(ItemType.orange), isTrue);
    });

    test('the thunder vessel accepts any item regardless of its top', () {
      final vessel = GameContainer(id: 0, kind: ContainerKind.thunderVessel, capacity: 3)
        ..items.add(ItemType.apple);
      expect(vessel.canAccept(ItemType.orange), isTrue);
    });

    test('win requires every container homogeneous and the vessel empty', () {
      final sorted = BoardState([
        GameContainer(id: 0, kind: ContainerKind.basket, capacity: 2, items: [ItemType.apple, ItemType.apple]),
        GameContainer(id: 1, kind: ContainerKind.vase, capacity: 2),
        GameContainer(id: 2, kind: ContainerKind.thunderVessel, capacity: 3),
      ]);
      expect(sorted.isSolved, isTrue);

      sorted.byId(2).items.add(ItemType.orange);
      expect(sorted.isSolved, isFalse);
    });

    test('a board with no legal moves and not solved is deadlocked', () {
      final stuck = BoardState([
        GameContainer(id: 0, kind: ContainerKind.basket, capacity: 2, items: [ItemType.apple, ItemType.orange]),
        GameContainer(id: 1, kind: ContainerKind.vase, capacity: 2, items: [ItemType.orange, ItemType.apple]),
      ]);
      expect(stuck.isSolved, isFalse);
      expect(stuck.allLegalMoves(), isEmpty);
      expect(stuck.isDeadlocked, isTrue);
    });
  });

  group('LevelGenerator', () {
    test('generates solvable levels across a wide range of difficulties', () {
      final generator = LevelGenerator();
      final solver = GreedySolver();

      for (final levelNumber in [1, 2, 5, 8, 10, 15, 20, 25, 30, 50]) {
        final level = generator.generate(levelNumber);
        expect(level.board.isSolved, isFalse,
            reason: 'Level $levelNumber should not start already solved');

        final solution = solver.solveWithRetries(level.board, attempts: 60, maxSteps: 3000);
        expect(solution, isNotNull,
            reason: 'Level $levelNumber must be solvable');

        final replay = level.board.clone();
        for (final move in solution!) {
          expect(replay.canMove(move.from, move.to), isTrue);
          replay.applyMove(move.from, move.to);
        }
        expect(replay.isSolved, isTrue);
      }
    });

    test('level generation is deterministic for a given level number', () {
      final generator = LevelGenerator();
      final a = generator.generate(7);
      final b = generator.generate(7);
      expect(a.board.signature(), b.board.signature());
    });
  });
}
