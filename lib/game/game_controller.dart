import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/storage_service.dart';
import 'board_state.dart';
import 'container_model.dart';
import 'item_type.dart';
import 'level.dart';
import 'solver.dart';

enum GameStatus { playing, won, lost }

class GameController extends ChangeNotifier {
  GameController(this._storage)
      : _generator = LevelGenerator(),
        _solver = GreedySolver();

  final StorageService _storage;
  final LevelGenerator _generator;
  final GreedySolver _solver;

  Level? _level;
  Level? get level => _level;

  int? selectedContainerId;
  GameStatus status = GameStatus.playing;

  int moves = 0;
  int hintsUsed = 0;
  int crystalsCollectedThisLevel = 0;
  int sessionPoints = 0;
  Move? hintMove;
  Move? lastMove;
  ItemType? lastMovedItem;

  bool get isWon => status == GameStatus.won;
  bool get isLost => status == GameStatus.lost;

  int get totalPoints => _storage.totalPoints;
  int get bestMovesForCurrentLevel =>
      _level == null ? 0 : _storage.bestMovesFor(_level!.number);

  BoardState get board => _level!.board;

  void startLevel(int number) {
    _level = _generator.generate(number);
    selectedContainerId = null;
    status = GameStatus.playing;
    moves = 0;
    hintsUsed = 0;
    crystalsCollectedThisLevel = 0;
    sessionPoints = 0;
    hintMove = null;
    lastMove = null;
    lastMovedItem = null;
    notifyListeners();
  }

  void restart() {
    if (_level == null) return;
    startLevel(_level!.number);
  }

  /// Handles a tap on a container: selects it as the move source, or (if a
  /// source is already selected) attempts to move the top item into it.
  void tapContainer(int id) {
    if (status != GameStatus.playing) return;
    hintMove = null;

    if (selectedContainerId == null) {
      final c = board.byId(id);
      if (c.isEmpty) return;
      selectedContainerId = id;
      notifyListeners();
      return;
    }

    if (selectedContainerId == id) {
      selectedContainerId = null;
      notifyListeners();
      return;
    }

    final from = selectedContainerId!;
    if (board.canMove(from, id)) {
      _performMove(from, id);
    } else {
      // Tapping a different, invalid target re-selects it if it has items.
      final c = board.byId(id);
      selectedContainerId = c.isEmpty ? null : id;
    }
    notifyListeners();
  }

  void _performMove(int from, int to) {
    final fromContainer = board.byId(from);
    final toContainer = board.byId(to);
    final item = fromContainer.topItem!;
    board.applyMove(from, to);

    moves += 1;
    selectedContainerId = null;
    lastMove = Move(from, to);
    lastMovedItem = item;

    if (toContainer.kind == ContainerKind.thunderVessel) {
      unawaited(_storage.incrementVesselUses());
      unawaited(_storage.addDailyVesselUse());
    }

    if (item.isCrystal) {
      crystalsCollectedThisLevel += 1;
    }

    _checkEndConditions();
  }

  void _checkEndConditions() {
    if (board.isSolved) {
      _handleWin();
    } else if (board.isDeadlocked) {
      status = GameStatus.lost;
      handleLoss();
    }
  }

  Future<void> _handleWin() async {
    status = GameStatus.won;
    final lvl = _level!;
    final basePoints = 100 + lvl.number * 5;
    final movesBonus = moves <= lvl.parMoves ? 60 : 0;
    final noHintBonus = hintsUsed == 0 ? 40 : 0;
    sessionPoints = basePoints + movesBonus + noHintBonus;

    await _storage.addPoints(sessionPoints);
    await _storage.addFruitsSorted(_countNonCrystalItemsSorted());
    await _storage.addCrystals(crystalsCollectedThisLevel);
    await _storage.addDailyFruits(_countNonCrystalItemsSorted());
    await _storage.addDailyCrystals(crystalsCollectedThisLevel);
    await _storage.addDailyLevelPlayed();
    await _storage.recordBestMoves(lvl.number, moves);
    await _storage.registerWin();
    if (hintsUsed == 0) {
      await _storage.addDailyNoHintWin();
    }
    if (lvl.number >= _storage.currentLevel) {
      await _storage.setCurrentLevel(lvl.number + 1);
    }
    notifyListeners();
  }

  int _countNonCrystalItemsSorted() {
    var total = 0;
    for (final c in board.containers) {
      if (c.kind == ContainerKind.thunderVessel) continue;
      total += c.items.where((i) => !i.isCrystal).length;
    }
    return total;
  }

  void useHint() {
    if (status != GameStatus.playing) return;
    final suggestion = _solver.suggestHint(board);
    if (suggestion == null) return;
    hintsUsed += 1;
    hintMove = suggestion;
    selectedContainerId = suggestion.from;
    unawaited(_storage.incrementHints());
    notifyListeners();
  }

  void handleLoss() {
    unawaited(_storage.resetWinStreak());
  }
}
