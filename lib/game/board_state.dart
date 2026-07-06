import 'container_model.dart';
import 'item_type.dart';

/// A single legal move from one container to another.
class Move {
  const Move(this.from, this.to);
  final int from;
  final int to;
}

/// Mutable snapshot of all containers on the board for a level in progress.
class BoardState {
  BoardState(this.containers);

  final List<GameContainer> containers;

  BoardState clone() => BoardState(containers.map((c) => c.clone()).toList());

  GameContainer byId(int id) => containers.firstWhere((c) => c.id == id);

  bool canMove(int fromId, int toId) {
    if (fromId == toId) return false;
    final from = byId(fromId);
    final to = byId(toId);
    if (from.isEmpty) return false;
    final item = from.topItem!;
    return to.canAccept(item);
  }

  /// Applies the move, mutating this board. Returns the moved item.
  ItemType applyMove(int fromId, int toId) {
    final from = byId(fromId);
    final to = byId(toId);
    final item = from.items.removeLast();
    to.items.add(item);
    return item;
  }

  List<Move> allLegalMoves() {
    final moves = <Move>[];
    for (final from in containers) {
      if (from.isEmpty) continue;
      for (final to in containers) {
        if (identical(from, to)) continue;
        if (to.canAccept(from.topItem!)) {
          moves.add(Move(from.id, to.id));
        }
      }
    }
    return moves;
  }

  bool get isSolved {
    for (final c in containers) {
      if (c.isWildcard) {
        if (!c.isEmpty) return false;
        continue;
      }
      if (!c.isHomogeneous) return false;
    }
    return true;
  }

  bool get isDeadlocked => !isSolved && allLegalMoves().isEmpty;

  /// A compact string signature of the current arrangement, used for
  /// cycle-detection while searching for a solution.
  String signature() {
    final buf = StringBuffer();
    for (final c in containers) {
      buf.write(c.id);
      buf.write(':');
      for (final it in c.items) {
        buf.write(it.index);
        buf.write(',');
      }
      buf.write(';');
    }
    return buf.toString();
  }
}
