import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../data/db.dart' show schemaVersion;
import '../services/health_sync.dart';
import '../services/platform.dart';
import '../state.dart';
import '../ui/common.dart';
import '../ui/sheets.dart';
import '../util/format.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, int>? _counts;

  Future<void> _loadCounts(AppState s) async {
    final c = await s.db.counts();
    if (mounted) setState(() => _counts = c);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadCounts(AppScope.of(context));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const PageHeader(title: 'Settings'),
        Card(
          child: Column(children: [
            ListTile(
              title: const Text('Weight unit'),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: 'kg', label: Text('kg')), ButtonSegment(value: 'lb', label: Text('lb'))],
                selected: {s.units.unit},
                onSelectionChanged: (v) => s.setSetting('unit', v.first),
              ),
            ),
            ListTile(
              title: const Text('Daily step goal'),
              trailing: Text(fmtInt(s.stepGoal), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              onTap: () async {
                final v = await askNumber(context, title: 'Daily step goal', initial: '${s.stepGoal}', suffix: 'steps', decimal: false);
                if (v != null && v >= 0) await s.setSetting('stepGoal', v.round());
              },
            ),
            ListTile(
              title: const Text('Default fasting goal'),
              trailing: Text('${hoursLabel(s.fastTarget)} h', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              onTap: () async {
                final v = await askNumber(context, title: 'Default fasting goal', initial: hoursLabel(s.fastTarget), suffix: 'hours');
                if (v != null && v >= 1 && v <= 168) await s.setSetting('fastTarget', v);
              },
            ),
          ]),
        ),
        const SectionHeader(title: 'Steps'),
        _StepsSourceCard(),
        const SectionHeader(title: 'Your data'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Everything is stored on this phone in one SQLite database file. Export it regularly as a backup, '
                  'or to move it into another database later. Files from the web version can be restored here too.',
                  style: TextStyle(color: Palette.muted(context)),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => _exportDb(context, s),
                  child: const Text('Export database (.sqlite)'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  for (final (t, label) in const [('weight_entries', 'Weight CSV'), ('step_entries', 'Steps CSV'), ('fasts', 'Fasts CSV')])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size.fromHeight(44)),
                          onPressed: () => _exportCsv(context, s, t),
                          child: Text(label, style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => _import(context, s),
                  child: const Text('Restore from .sqlite file'),
                ),
                const SizedBox(height: 12),
                _info(context, 'Weigh-ins', '${_counts?['weight_entries'] ?? '…'}'),
                _info(context, 'Step days', '${_counts?['step_entries'] ?? '…'}'),
                _info(context, 'Fasts', '${_counts?['fasts'] ?? '…'}'),
                _info(context, 'File size', '${(s.db.fileSize / 1024).toStringAsFixed(0)} KB'),
                _info(context, 'Schema version', 'v$schemaVersion'),
                _info(context, 'Last export', _ago(s.lastExport)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(child: Text('Daily Tracker · works offline · no account', style: TextStyle(color: Palette.muted(context), fontSize: 13))),
      ],
    );
  }

  String _ago(DateTime? t) {
    if (t == null) return 'never';
    final d = DateTime.now().difference(t).inDays;
    return d == 0 ? 'today' : '$d day${d == 1 ? '' : 's'} ago';
  }

  Widget _info(BuildContext context, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(color: Palette.muted(context)))),
          Text(v),
        ]),
      );

  Future<void> _exportDb(BuildContext context, AppState s) async {
    try {
      final ok = await PlatformBridge.saveFile('daily-tracker-${todayKey()}.sqlite', 'application/octet-stream', await s.db.exportBytes());
      if (ok) {
        await s.markExported();
        if (context.mounted) toast(context, 'Database exported');
      }
    } catch (e) {
      if (context.mounted) toast(context, 'Export failed: $e');
    }
  }

  Future<void> _exportCsv(BuildContext context, AppState s, String table) async {
    try {
      final csv = await s.db.tableCsv(table);
      final ok = await PlatformBridge.saveFile('$table-${todayKey()}.csv', 'text/csv', Uint8List.fromList(utf8.encode(csv)));
      if (ok && context.mounted) toast(context, 'CSV exported');
    } catch (e) {
      if (context.mounted) toast(context, 'Export failed: $e');
    }
  }

  Future<void> _import(BuildContext context, AppState s) async {
    final ok = await confirm(
      context,
      'Replace all data?',
      'Everything in the app will be replaced with the contents of the file you pick. '
          'Your current data is kept as a backup file inside the app.',
      'Pick file',
    );
    if (!ok) return;
    try {
      final bytes = await PlatformBridge.openFile();
      if (bytes == null) return;
      await s.importBytes(bytes);
      await _loadCounts(s);
      if (context.mounted) toast(context, 'Database restored');
    } on FormatException catch (e) {
      if (context.mounted) toast(context, e.message);
    } catch (e) {
      if (context.mounted) toast(context, 'Restore failed: $e');
    }
  }
}

class _StepsSourceCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.healthState;
    final String status = switch (st) {
      HealthState.checking => 'Checking…',
      HealthState.unavailable => 'Health Connect is not available on this phone.',
      HealthState.needsUpdate => 'Health Connect needs to be installed or updated.',
      HealthState.notGranted => s.stepsFromHealth ? 'Not connected yet.' : 'Off. You enter steps yourself.',
      HealthState.granted => s.syncing
          ? 'Syncing…'
          : (s.lastSync == null ? 'Connected.' : 'Connected · last sync ${clock(s.lastSync!)}'),
    };
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('Read steps from Health Connect'),
            subtitle: Text(status),
            value: s.stepsFromHealth,
            onChanged: st == HealthState.unavailable
                ? null
                : (on) async {
                    await s.setSetting('stepsFromHealth', on ? 1 : 0);
                    if (on && st != HealthState.granted && st != HealthState.needsUpdate) {
                      await s.connectHealth();
                    } else {
                      await s.refreshHealth();
                    }
                  },
          ),
          if (s.stepsFromHealth && st == HealthState.needsUpdate)
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Get Health Connect'),
              onTap: () => s.health.installOrUpdate(),
            ),
          if (s.stepsFromHealth && st == HealthState.notGranted)
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('Connect Health Connect'),
              onTap: () async {
                final ok = await s.connectHealth();
                if (context.mounted) toast(context, ok ? 'Steps connected' : 'Steps permission was not granted');
              },
            ),
          if (s.stepsFromHealth && st == HealthState.granted)
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sync now'),
              subtitle: const Text('Reads the last 30 days. Days you entered yourself are kept.'),
              onTap: () async {
                final n = await s.syncSteps();
                if (context.mounted) toast(context, s.syncError ?? (n == 0 ? 'Steps are up to date' : 'Updated $n day${n == 1 ? '' : 's'}'));
              },
            ),
          if (s.syncError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(s.syncError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    );
  }
}
