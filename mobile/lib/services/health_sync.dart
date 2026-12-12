import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../util/format.dart';

enum HealthState { checking, unavailable, needsUpdate, notGranted, granted }

/// Reads daily step totals from Health Connect.
/// Health Connect collects steps from the phone, Google Fit, Samsung Health,
/// Fitbit, watches, etc. This app only reads; it never writes there.
class HealthSync {
  final Health _health = Health();
  bool _configured = false;

  static const _types = [HealthDataType.STEPS];

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  Future<HealthState> state() async {
    try {
      await _configure();
      final status = await _health.getHealthConnectSdkStatus();
      if (status == HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) return HealthState.needsUpdate;
      if (status != HealthConnectSdkStatus.sdkAvailable) return HealthState.unavailable;
      final ok = await _health.hasPermissions(_types, permissions: const [HealthDataAccess.READ]);
      return ok == true ? HealthState.granted : HealthState.notGranted;
    } catch (e) {
      debugPrint('Health state failed: $e');
      return HealthState.unavailable;
    }
  }

  Future<void> installOrUpdate() => _health.installHealthConnect();

  /// Opens Health Connect's permission screen. Returns true if steps are readable afterwards.
  Future<bool> requestAccess() async {
    await _configure();
    await _health.requestAuthorization(_types, permissions: const [HealthDataAccess.READ]);
    return await _health.hasPermissions(_types, permissions: const [HealthDataAccess.READ]) == true;
  }

  /// Total steps per local day for the last [days] days (today included).
  /// Health Connect only shares about 30 days of history by default.
  Future<Map<String, int>> dailySteps({int days = 30}) async {
    await _configure();
    final now = DateTime.now();
    final out = <String, int>{};
    for (var i = 0; i < days; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final next = DateTime(day.year, day.month, day.day + 1);
      final end = next.isAfter(now) ? now : next;
      out[dayKey(day)] = await _health.getTotalStepsInInterval(day, end);
    }
    return out;
  }
}
