import 'item_type.dart';

/// Visual/behavioral kind of a container on the board.
enum ContainerKind { basket, vase, thunderVessel }

/// A single basket / vase / thunder vessel holding a stack of items.
///
/// Items are stored bottom-to-top (index 0 = bottom, last = top).
class GameContainer {
  GameContainer({
    required this.id,
    required this.kind,
    required this.capacity,
    List<ItemType>? items,
  }) : items = items ?? <ItemType>[];

  final int id;
  final ContainerKind kind;
  final int capacity;
  final List<ItemType> items;

  bool get isEmpty => items.isEmpty;
  bool get isFull => items.length >= capacity;
  ItemType? get topItem => items.isEmpty ? null : items.last;

  /// The thunder vessel is a wildcard buffer: it accepts any item type
  /// regardless of what it currently holds (no need to match the top item).
  bool get isWildcard => kind == ContainerKind.thunderVessel;

  /// Whether the container currently holds only a single item type
  /// (an empty container counts as sorted).
  bool get isHomogeneous {
    if (items.isEmpty) return true;
    final first = items.first;
    return items.every((e) => e == first);
  }

  GameContainer clone() => GameContainer(
        id: id,
        kind: kind,
        capacity: capacity,
        items: List<ItemType>.from(items),
      );

  /// Can [item] legally be placed on top of this container?
  bool canAccept(ItemType item) {
    if (isFull) return false;
    if (isWildcard) return true;
    if (isEmpty) return true;
    return topItem == item;
  }
}
