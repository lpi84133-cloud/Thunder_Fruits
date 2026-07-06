import 'storage_service.dart';

class DailyTask {
  const DailyTask({
    required this.id,
    required this.title,
    required this.progress,
    required this.target,
    required this.reward,
  });

  final String id;
  final String title;
  final int progress;
  final int target;
  final int reward;

  bool get isComplete => progress >= target;
}

class DailyTasksService {
  DailyTasksService(this._storage);

  final StorageService _storage;

  Future<List<DailyTask>> loadTasks() async {
    await _storage.ensureFreshDay();
    final claimed = _storage.dailyClaimed;
    return [
      DailyTask(
        id: 'play_levels',
        title: 'Complete 5 levels',
        progress: _storage.dailyLevelsPlayed,
        target: 5,
        reward: 150,
      ),
      DailyTask(
        id: 'sort_fruits',
        title: 'Sort 60 fruits',
        progress: _storage.dailyFruitsSorted,
        target: 60,
        reward: 120,
      ),
      DailyTask(
        id: 'sort_crystals',
        title: 'Sort 15 crystals',
        progress: _storage.dailyCrystalsSorted,
        target: 15,
        reward: 130,
      ),
      DailyTask(
        id: 'use_vessel',
        title: "Use Zeus' Thunder Vessel 5 times",
        progress: _storage.dailyVesselUses,
        target: 5,
        reward: 100,
      ),
      DailyTask(
        id: 'no_hint_win',
        title: 'Win 3 levels without hints',
        progress: _storage.dailyNoHintWins,
        target: 3,
        reward: 200,
      ),
    ].where((t) => !claimed.contains(t.id) || true).toList();
  }

  bool isClaimed(String id) => _storage.dailyClaimed.contains(id);

  Future<int?> claim(DailyTask task) async {
    if (!task.isComplete || isClaimed(task.id)) return null;
    await _storage.claimDailyTask(task.id);
    await _storage.addPoints(task.reward);
    return task.reward;
  }
}
