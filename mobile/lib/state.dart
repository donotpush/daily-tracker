import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'data/db.dart';
import 'data/models.dart';
import 'services/health_sync.dart';
import 'services/notify.dart';
import 'util/format.dart';

/// Holds everything the screens show. The data set is small (a few rows a
/// day), so after every write it is simply re-read from SQLite.
class AppState extends ChangeNotifier {
  AppState(this.db);

  final AppDb db;
  final HealthSync health = HealthSync();

  Map<String, String> settings = {};
  List<WeightEntry> weights = [];
  List<StepEntry> steps = [];
  List<Fast> fasts = []; // finished, newest first
  Fast? active;

  HealthState healthState = HealthState.checking;
  bool syncing = false;
  DateTime? lastSync;
  String? syncError;

  Units get units => Units(settings['unit'] ?? 'kg');
  int get stepGoal => int.tryParse(settings['stepGoal'] ?? '') ?? 10000;
  double get fastTarget => double.tryParse(settings['fastTarget'] ?? '') ?? 16;
  bool get stepsFromHealth => (settings['stepsFromHealth'] ?? '1') == '1';
  DateTime? get lastExport => DateTime.tryParse(settings['lastExport'] ?? '')?.toLocal();

  Future<void> reload() async {
    settings = await db.settings();
    weights = await db.weights();
    steps = await db.steps();
    final all = await db.fasts();
    active = all.where((f) => f.active).firstOrNull;
    fasts = all.where((f) => !f.active).toList();
    notifyListeners();
  }

  Future<T> _write<T>(Future<T> Function() op) async {
    final r = await op();
    await reload();
    return r;
  }

  // ---------- lookups ----------
  WeightEntry? weightOn(String date) => weights.where((w) => w.date == date).firstOrNull;
  WeightEntry? get latestWeight => weights.isEmpty ? null : weights.last;
  WeightEntry? weightOnOrBefore(String date) {
    for (final w in weights.reversed) {
      if (w.date.compareTo(date) <= 0) return w;
    }
    return null;
  }
  StepEntry? stepsOn(String date) => steps.where((s) => s.date == date).firstOrNull;
  List<WeightEntry> weightsFrom(String from) => weights.where((w) => w.date.compareTo(from) >= 0).toList();
  List<StepEntry> stepsFrom(String from) => steps.where((s) => s.date.compareTo(from) >= 0).toList();
  List<Fast> fastsFrom(DateTime from) => fasts.where((f) => !f.start.isBefore(from)).toList();

  // ---------- writes ----------
  Future<void> setSetting(String k, Object v) => _write(() => db.setSetting(k, v));

  Future<void> saveWeight(String date, double kg, String? note, {WeightEntry? existing}) => _write(() =>
      existing != null ? db.updateWeight(existing.id, date, kg, note) : db.saveWeight(date, kg, note));
  Future<void> deleteWeight(int id) => _write(() => db.deleteWeight(id));

  Future<void> saveSteps(String date, int n, {StepEntry? existing}) =>
      _write(() => existing != null ? db.updateSteps(existing.id, date, n) : db.saveSteps(date, n));
  Future<void> deleteSteps(int id) => _write(() => db.deleteSteps(id));
  Future<void> releaseSteps(StepEntry e) async {
    await _write(() => db.releaseStepsToHealth(e.id));
    await syncSteps();
  }

  Future<void> startFast() async {
    await _write(() => db.startFast(fastTarget, DateTime.now()));
    await Notifier.requestPermission();
    await Notifier.syncFast(active);
  }

  Future<void> endFast() async {
    final f = active;
    if (f == null) return;
    await _write(() => db.endFast(f.id, DateTime.now()));
    await Notifier.syncFast(null);
  }

  Future<void> setFastTarget(double h) async {
    final f = active;
    if (f != null) {
      await _write(() => db.updateFast(f.id, start: f.start, targetHours: h, note: f.note));
      await Notifier.syncFast(active);
    } else {
      await setSetting('fastTarget', h);
    }
  }

  Future<void> saveFast({Fast? existing, required DateTime start, DateTime? end, required double target, String? note}) async {
    if (existing == null) {
      await _write(() => db.addPastFast(start, end!, target, note));
    } else {
      await _write(() => db.updateFast(existing.id, start: start, end: end, targetHours: target, note: note));
    }
    await Notifier.syncFast(active);
  }

  Future<void> deleteFast(int id) async {
    await _write(() => db.deleteFast(id));
    await Notifier.syncFast(active);
  }

  Future<void> importBytes(Uint8List bytes) async {
    await db.importBytes(bytes);
    await reload();
    await Notifier.syncFast(active);
  }

  Future<void> markExported() => setSetting('lastExport', DateTime.now().toUtc().toIso8601String());

  // ---------- Health Connect ----------
  Future<void> refreshHealth({bool sync = true}) async {
    if (!stepsFromHealth) {
      healthState = HealthState.notGranted;
      notifyListeners();
      return;
    }
    healthState = await health.state();
    notifyListeners();
    if (sync && healthState == HealthState.granted) await syncSteps();
  }

  Future<bool> connectHealth() async {
    final ok = await health.requestAccess();
    if (ok && !stepsFromHealth) await setSetting('stepsFromHealth', 1);
    await refreshHealth();
    return ok;
  }

  /// Pull the last 30 days of step totals into the database.
  Future<int> syncSteps() async {
    if (syncing || healthState != HealthState.granted) return 0;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final byDay = await health.dailySteps(days: 30);
      final n = await db.mergeHealthSteps(byDay);
      lastSync = DateTime.now();
      await reload();
      return n;
    } catch (e) {
      syncError = 'Could not read steps from Health Connect.';
      debugPrint('Step sync failed: $e');
      return 0;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }
}
