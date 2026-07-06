import 'package:shared_preferences/shared_preferences.dart';

/// Thin wrapper around [SharedPreferences] holding all the player's
/// persistent progress. The app is fully offline-capable: everything lives
/// on-device only.
class StorageService {
  StorageService._(this._prefs);

  static StorageService? _instance;
  final SharedPreferences _prefs;

  static Future<StorageService> instance() async {
    if (_instance != null) return _instance!;
    final prefs = await SharedPreferences.getInstance();
    _instance = StorageService._(prefs);
    return _instance!;
  }

  static const _kCurrentLevel = 'current_level';
  static const _kTotalPoints = 'total_points';
  static const _kTotalHints = 'total_hints_used';
  static const _kTotalCrystals = 'total_crystals_collected';
  static const _kTotalFruits = 'total_fruits_sorted';
  static const _kVesselUses = 'vessel_uses';
  static const _kWinStreak = 'win_streak';
  static const _kBestStreak = 'best_streak';
  static const _kBestMovesPrefix = 'best_moves_level_';

  int get currentLevel => _prefs.getInt(_kCurrentLevel) ?? 1;
  Future<void> setCurrentLevel(int value) => _prefs.setInt(_kCurrentLevel, value);

  int get totalPoints => _prefs.getInt(_kTotalPoints) ?? 0;
  Future<void> addPoints(int amount) =>
      _prefs.setInt(_kTotalPoints, totalPoints + amount);

  int get totalHintsUsed => _prefs.getInt(_kTotalHints) ?? 0;
  Future<void> incrementHints() =>
      _prefs.setInt(_kTotalHints, totalHintsUsed + 1);

  int get totalCrystalsCollected => _prefs.getInt(_kTotalCrystals) ?? 0;
  Future<void> addCrystals(int amount) =>
      _prefs.setInt(_kTotalCrystals, totalCrystalsCollected + amount);

  int get totalFruitsSorted => _prefs.getInt(_kTotalFruits) ?? 0;
  Future<void> addFruitsSorted(int amount) =>
      _prefs.setInt(_kTotalFruits, totalFruitsSorted + amount);

  int get vesselUses => _prefs.getInt(_kVesselUses) ?? 0;
  Future<void> incrementVesselUses() =>
      _prefs.setInt(_kVesselUses, vesselUses + 1);

  int get winStreak => _prefs.getInt(_kWinStreak) ?? 0;
  int get bestStreak => _prefs.getInt(_kBestStreak) ?? 0;

  Future<void> registerWin() async {
    final streak = winStreak + 1;
    await _prefs.setInt(_kWinStreak, streak);
    if (streak > bestStreak) {
      await _prefs.setInt(_kBestStreak, streak);
    }
  }

  Future<void> resetWinStreak() => _prefs.setInt(_kWinStreak, 0);

  int bestMovesFor(int level) => _prefs.getInt('$_kBestMovesPrefix$level') ?? 0;

  Future<void> recordBestMoves(int level, int moves) async {
    final key = '$_kBestMovesPrefix$level';
    final current = _prefs.getInt(key);
    if (current == null || moves < current) {
      await _prefs.setInt(key, moves);
    }
  }

  // --- Daily tasks -----------------------------------------------------

  static const _kDailyDate = 'daily_date';
  static const _kDailyLevels = 'daily_levels_played';
  static const _kDailyFruits = 'daily_fruits_sorted';
  static const _kDailyCrystals = 'daily_crystals_sorted';
  static const _kDailyVessel = 'daily_vessel_uses';
  static const _kDailyNoHintWins = 'daily_no_hint_wins';
  static const _kDailyClaimed = 'daily_claimed';

  String get todayKey {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  Future<void> ensureFreshDay() async {
    final stored = _prefs.getString(_kDailyDate);
    if (stored != todayKey) {
      await _prefs.setString(_kDailyDate, todayKey);
      await _prefs.setInt(_kDailyLevels, 0);
      await _prefs.setInt(_kDailyFruits, 0);
      await _prefs.setInt(_kDailyCrystals, 0);
      await _prefs.setInt(_kDailyVessel, 0);
      await _prefs.setInt(_kDailyNoHintWins, 0);
      await _prefs.setStringList(_kDailyClaimed, <String>[]);
    }
  }

  int get dailyLevelsPlayed => _prefs.getInt(_kDailyLevels) ?? 0;
  int get dailyFruitsSorted => _prefs.getInt(_kDailyFruits) ?? 0;
  int get dailyCrystalsSorted => _prefs.getInt(_kDailyCrystals) ?? 0;
  int get dailyVesselUses => _prefs.getInt(_kDailyVessel) ?? 0;
  int get dailyNoHintWins => _prefs.getInt(_kDailyNoHintWins) ?? 0;
  Set<String> get dailyClaimed =>
      (_prefs.getStringList(_kDailyClaimed) ?? <String>[]).toSet();

  Future<void> addDailyLevelPlayed() =>
      _prefs.setInt(_kDailyLevels, dailyLevelsPlayed + 1);
  Future<void> addDailyFruits(int amount) =>
      _prefs.setInt(_kDailyFruits, dailyFruitsSorted + amount);
  Future<void> addDailyCrystals(int amount) =>
      _prefs.setInt(_kDailyCrystals, dailyCrystalsSorted + amount);
  Future<void> addDailyVesselUse() =>
      _prefs.setInt(_kDailyVessel, dailyVesselUses + 1);
  Future<void> addDailyNoHintWin() =>
      _prefs.setInt(_kDailyNoHintWins, dailyNoHintWins + 1);

  Future<void> claimDailyTask(String taskId) async {
    final claimed = dailyClaimed..add(taskId);
    await _prefs.setStringList(_kDailyClaimed, claimed.toList());
  }
}
