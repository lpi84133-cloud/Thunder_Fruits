import 'dart:math';

import 'board_state.dart';
import 'item_type.dart';

/// A best-effort greedy solver used both to sanity-check freshly generated
/// levels (they must be solvable) and to power the in-game hint button.
///
/// It is not a perfect/optimal solver, but it is fast, bounded and never
/// hangs: every loop has an explicit step cap, which is important since a
/// stuck/looping "solver" was the root cause of past loading/progress bugs.
class GreedySolver {
  GreedySolver({Random? random}) : _random = random ?? Random();

  final Random _random;

  /// Attempts to fully solve [start] (without mutating it), returning the
  /// list of moves if a solution was found within [maxSteps].
  List<Move>? findSolution(BoardState start, {int maxSteps = 600}) {
    final state = start.clone();
    final moves = <Move>[];
    final visited = <String>{state.signature()};

    for (var step = 0; step < maxSteps; step++) {
      if (state.isSolved) return moves;
      final candidates = state.allLegalMoves();
      if (candidates.isEmpty) return null;

      Move? best;
      double bestScore = double.negativeInfinity;
      candidates.shuffle(_random);
      for (final move in candidates) {
        final trial = state.clone();
        trial.applyMove(move.from, move.to);
        final sig = trial.signature();
        if (visited.contains(sig)) continue;
        final score = _score(state, trial, move);
        if (score > bestScore) {
          bestScore = score;
          best = move;
        }
      }

      best ??= candidates.first;
      state.applyMove(best.from, best.to);
      visited.add(state.signature());
      moves.add(best);
    }
    return state.isSolved ? moves : null;
  }

  /// Runs several randomized attempts to fully solve [start], returning the
  /// first solution found. Used both to verify freshly generated levels and
  /// to give the hint button a good chance of finding a real path forward.
  List<Move>? solveWithRetries(BoardState start, {int attempts = 20, int maxSteps = 600}) {
    for (var i = 0; i < attempts; i++) {
      final solution = findSolution(start, maxSteps: maxSteps);
      if (solution != null) return solution;
    }
    return null;
  }

  /// Suggests a single good next move for the current [state], used by the
  /// in-game hint button. Falls back to any legal move if a full solution
  /// can't be found quickly.
  Move? suggestHint(BoardState state) {
    if (state.isSolved) return null;
    final solution = solveWithRetries(state, attempts: 8, maxSteps: 500);
    if (solution != null && solution.isNotEmpty) return solution.first;

    final candidates = state.allLegalMoves();
    if (candidates.isEmpty) return null;

    Move? best;
    double bestScore = double.negativeInfinity;
    for (final move in candidates) {
      final trial = state.clone();
      trial.applyMove(move.from, move.to);
      final score = _score(state, trial, move);
      if (score > bestScore) {
        bestScore = score;
        best = move;
      }
    }
    return best ?? candidates[_random.nextInt(candidates.length)];
  }

  /// Runs several randomized attempts to solve [start], used to verify a
  /// freshly generated level is actually beatable.
  bool isSolvable(BoardState start, {int attempts = 20, int maxSteps = 600}) =>
      solveWithRetries(start, attempts: attempts, maxSteps: maxSteps) != null;

  double _score(BoardState before, BoardState after, Move move) {
    double score = 0;
    score += _solvedContainerCount(after) * 10.0;
    score -= _fragmentation(after) * 2.0;

    final fromBefore = before.byId(move.from);
    if (fromBefore.isFull && fromBefore.isHomogeneous && !fromBefore.isWildcard) {
      score -= 6.0;
    }

    final toContainer = after.byId(move.to);
    if (toContainer.isWildcard) {
      score -= 1.5 * toContainer.items.length;
    }
    if (toContainer.isFull && toContainer.isHomogeneous && !toContainer.isWildcard) {
      score += 8.0;
    }

    score += _random.nextDouble() * 0.05;
    return score;
  }

  int _solvedContainerCount(BoardState state) {
    var count = 0;
    for (final c in state.containers) {
      if (c.isWildcard) {
        if (c.isEmpty) count++;
      } else if (c.isHomogeneous) {
        count++;
      }
    }
    return count;
  }

  int _fragmentation(BoardState state) {
    final containersPerType = <ItemType, Set<int>>{};
    for (final c in state.containers) {
      for (final item in c.items) {
        containersPerType.putIfAbsent(item, () => <int>{}).add(c.id);
      }
    }
    var total = 0;
    for (final set in containersPerType.values) {
      total += set.length;
    }
    return total;
  }
}
