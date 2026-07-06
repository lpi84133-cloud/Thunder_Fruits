import 'dart:math';

import 'board_state.dart';
import 'container_model.dart';
import 'item_type.dart';
import 'solver.dart';

const int kContainerCapacity = 4;
const int kVesselCapacity = 3;

class Level {
  Level({
    required this.number,
    required this.board,
    required this.typeCount,
    required this.hasVessel,
    required this.parMoves,
  });

  final int number;
  final BoardState board;
  final int typeCount;
  final bool hasVessel;

  /// Target move count used to award the "efficient solve" bonus.
  final int parMoves;
}

class LevelGenerator {
  LevelGenerator({GreedySolver? solver}) : _solver = solver ?? GreedySolver();

  final GreedySolver _solver;

  Level generate(int levelNumber) {
    final typeCount = _typeCountFor(levelNumber);
    final wantsVessel = _vesselChanceFor(levelNumber);
    var emptyCount = _emptyCountFor(levelNumber);

    final baseSeed = levelNumber * 7919 + 13;
    BoardState? solvedBoard;
    bool usedVessel = wantsVessel;
    var globalAttempt = 0;

    // Keep trying, giving the board progressively more breathing room (extra
    // empty containers), until the solver can actually prove a solution
    // exists. This must never accept an unverified (possibly unsolvable)
    // board - that would be a much worse bug than taking a few extra ms.
    for (var round = 0; round < 6 && solvedBoard == null; round++) {
      final roundEmptyCount = emptyCount + round;
      for (var attempt = 0; attempt < 10 && solvedBoard == null; attempt++) {
        final random = Random(baseSeed + globalAttempt * 104729);
        globalAttempt++;
        usedVessel = wantsVessel && random.nextDouble() < _vesselProbability(levelNumber);
        final board = _buildRandomBoard(
          random: random,
          typeCount: typeCount,
          emptyCount: roundEmptyCount,
          includeVessel: usedVessel,
        );
        if (_solver.isSolvable(board, attempts: 30, maxSteps: 1500)) {
          solvedBoard = board;
          emptyCount = roundEmptyCount;
        }
      }
    }

    // Should be unreachable in practice (a board with enough empty
    // containers is always solvable), but guarantees the app can never hang
    // or crash while generating a level.
    solvedBoard ??= _buildRandomBoard(
      random: Random(baseSeed + 999),
      typeCount: typeCount,
      emptyCount: emptyCount + 6,
      includeVessel: false,
    );

    final parMoves = _parMovesFor(typeCount, emptyCount);
    return Level(
      number: levelNumber,
      board: solvedBoard,
      typeCount: typeCount,
      hasVessel: usedVessel,
      parMoves: parMoves,
    );
  }

  BoardState _buildRandomBoard({
    required Random random,
    required int typeCount,
    required int emptyCount,
    required bool includeVessel,
  }) {
    final types = ItemType.values.take(typeCount).toList();
    final pool = <ItemType>[
      for (final t in types) ...List.filled(kContainerCapacity, t),
    ]..shuffle(random);

    final regularCount = typeCount + emptyCount;
    final fillTargets = List<int>.generate(regularCount, (i) => i)..shuffle(random);
    final fillSet = fillTargets.take(typeCount).toSet();

    final containers = <GameContainer>[];
    var poolIndex = 0;
    for (var i = 0; i < regularCount; i++) {
      final kind = i.isEven ? ContainerKind.basket : ContainerKind.vase;
      final container = GameContainer(id: i, kind: kind, capacity: kContainerCapacity);
      if (fillSet.contains(i)) {
        for (var s = 0; s < kContainerCapacity; s++) {
          container.items.add(pool[poolIndex++]);
        }
      }
      containers.add(container);
    }

    if (includeVessel) {
      containers.add(
        GameContainer(
          id: regularCount,
          kind: ContainerKind.thunderVessel,
          capacity: kVesselCapacity,
        ),
      );
    }

    return BoardState(containers);
  }

  int _typeCountFor(int level) {
    final count = 3 + ((level - 1) ~/ 2);
    return count.clamp(3, ItemType.values.length);
  }

  int _emptyCountFor(int level) => 2;

  bool _vesselChanceFor(int level) => level >= 6;

  double _vesselProbability(int level) {
    final p = (level - 5) * 0.08;
    return p.clamp(0.0, 0.6);
  }

  int _parMovesFor(int typeCount, int emptyCount) {
    // A rough heuristic par: enough moves to fully re-sort every item once,
    // plus a little slack per empty container available as a buffer.
    return typeCount * kContainerCapacity + emptyCount * 2;
  }
}
