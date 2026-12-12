import 'package:material_ui/material_ui.dart';

import '../services/health_sync.dart';
import '../state.dart';
import '../ui/charts.dart';
import '../ui/common.dart';
import '../ui/sheets.dart';
import '../util/format.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, required this.onOpenFast, required this.onOpenHistory, required this.onOpenSettings});

  final VoidCallback onOpenFast;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return RefreshIndicator(
      onRefresh: () async {
        await s.refreshHealth();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          PageHeader(title: 'Today', eyebrow: fmtDateLong(DateTime.now())),
          _FastCard(onTap: onOpenFast),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Expanded(child: _WeightCard()),
                const SizedBox(width: 12),
                Expanded(child: _StepsCard(onOpenSettings: onOpenSettings)),
              ],
            ),
          ),
          if (s.stepsFromHealth && (s.healthState == HealthState.notGranted || s.healthState == HealthState.needsUpdate)) ...[
            const SizedBox(height: 12),
            _ConnectCard(),
          ],
          const SizedBox(height: 12),
          _WeekCard(onOpenHistory: onOpenHistory),
        ],
      ),
    );
  }
}

class _FastCard extends StatelessWidget {
  const _FastCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final fast = Palette.fast(context);
    return Material(
      color: Palette.fastSoft(context),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Ticker1s(builder: (context) {
            final f = s.active;
            final last = s.fasts.firstOrNull;
            final p = f == null ? 0.0 : f.elapsed().inSeconds / f.target.inSeconds;
            final String big;
            final String sub;
            if (f != null) {
              big = hms(f.elapsed());
              sub = p >= 1
                  ? '${hoursLabel(f.targetHours)}h goal reached · tap to end'
                  : '${hoursLabel(f.targetHours)}h goal · ${when(f.goalAt)}';
            } else {
              big = 'Not fasting';
              sub = last == null ? 'Tap to start a fast' : 'Last: ${hm(last.elapsed())} · ended ${when(last.end!).replaceFirst('Today', 'today').replaceFirst('Yesterday', 'yesterday')}';
            }
            return Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: CustomPaint(painter: RingPainter(progress: p, color: fast, track: fast.withValues(alpha: 0.18), stroke: 7)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Fasting', style: TextStyle(color: fast, fontWeight: FontWeight.w600)),
                      Text(big, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                      Text(sub, style: TextStyle(color: Palette.muted(context), fontSize: 14)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Palette.muted(context)),
              ],
            );
          }),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Container(width: 8, height: 8, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

class _WeightCard extends StatelessWidget {
  const _WeightCard();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final u = s.units;
    final c = Palette.weight(context);
    final lw = s.latestWeight;
    String sub = 'No entries yet';
    if (lw != null) {
      final prev = s.weightOnOrBefore(addDays(lw.date, -7));
      final whenTxt = lw.date == todayKey() ? 'Today' : fmtDayShort(lw.date);
      sub = prev != null && prev.id != lw.id ? '$whenTxt · ${u.delta(lw.kg - prev.kg)} in 7d' : whenTxt;
    }
    final spark = s.weightsFrom(addDays(todayKey(), -29)).map((w) => w.kg).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [_Dot(c), Text('Weight', style: TextStyle(color: Palette.muted(context), fontWeight: FontWeight.w600))]),
            const SizedBox(height: 2),
            Text.rich(TextSpan(children: [
              TextSpan(text: lw == null ? '—' : u.w(lw.kg), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              if (lw != null) TextSpan(text: ' ${u.unit}', style: TextStyle(fontSize: 15, color: Palette.muted(context), fontWeight: FontWeight.w600)),
            ])),
            Text(sub, style: TextStyle(color: Palette.muted(context), fontSize: 13)),
            const SizedBox(height: 8),
            Sparkline(values: spark, color: c),
            const Spacer(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(backgroundColor: Palette.weightSoft(context), foregroundColor: c, minimumSize: const Size.fromHeight(46)),
                onPressed: () => showWeightSheet(context),
                child: const Text('Log weight'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepsCard extends StatelessWidget {
  const _StepsCard({required this.onOpenSettings});
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = Palette.steps(context);
    final today = s.stepsOn(todayKey());
    final n = today?.steps ?? 0;
    final goal = s.stepGoal;
    final auto = s.healthState == HealthState.granted && s.stepsFromHealth;
    final String source;
    if (s.syncing) {
      source = 'Syncing…';
    } else if (auto && today != null && !today.fromHealth) {
      source = 'Entered by you';
    } else if (auto) {
      source = s.lastSync == null ? 'From Health Connect' : 'Health Connect · ${clock(s.lastSync!)}';
    } else {
      source = 'Entered by you';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [_Dot(c), Text('Steps', style: TextStyle(color: Palette.muted(context), fontWeight: FontWeight.w600))]),
            const SizedBox(height: 2),
            Text(fmtInt(n), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            Text(goal > 0 ? (n >= goal ? 'Goal reached' : '${fmtInt(goal - n)} to go') : 'steps today',
                style: TextStyle(color: Palette.muted(context), fontSize: 13)),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: goal > 0 ? (n / goal).clamp(0.0, 1.0) : 0,
                minHeight: 8,
                color: c,
                backgroundColor: Palette.stepsSoft(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(source, style: TextStyle(color: Palette.muted(context), fontSize: 12)),
            const Spacer(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(backgroundColor: Palette.stepsSoft(context), foregroundColor: c, minimumSize: const Size.fromHeight(46)),
                onPressed: auto ? () => s.syncSteps() : () => showStepsSheet(context),
                child: Text(auto ? 'Sync now' : 'Log steps'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final update = s.healthState == HealthState.needsUpdate;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Count steps automatically', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              update
                  ? 'Health Connect needs to be installed or updated first.'
                  : 'Allow this app to read your steps from Health Connect. It only reads steps, and nothing leaves your phone.',
              style: TextStyle(color: Palette.muted(context)),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                if (update) {
                  await s.health.installOrUpdate();
                  return;
                }
                final ok = await s.connectHealth();
                if (context.mounted) toast(context, ok ? 'Steps connected' : 'Steps permission was not granted');
              },
              child: Text(update ? 'Get Health Connect' : 'Connect Health Connect'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.onOpenHistory});
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final today = todayKey();
    final from = addDays(today, -6);
    final steps7 = s.stepsFrom(from);
    final avgSteps = steps7.isEmpty ? null : steps7.fold<int>(0, (a, e) => a + e.steps) / steps7.length;
    final w7 = s.weightsFrom(from);
    final base = s.weightOnOrBefore(addDays(today, -7)) ?? w7.firstOrNull;
    final change = (w7.isNotEmpty && base != null && w7.last.id != base.id) ? w7.last.kg - base.kg : null;
    final f7 = s.fastsFrom(parseDay(from));
    final avgFast = f7.isEmpty ? null : f7.fold<int>(0, (a, f) => a + f.elapsed().inMinutes) / f7.length / 60;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 16),
        child: Column(
          children: [
            Row(children: [
              Expanded(child: Text('Last 7 days', style: TextStyle(color: Palette.muted(context), fontWeight: FontWeight.w600))),
              TextButton(onPressed: onOpenHistory, child: const Text('History ›')),
            ]),
            const SizedBox(height: 4),
            StatRow([
              Stat(avgSteps == null ? '—' : fmtInt(avgSteps), 'avg steps'),
              Stat(change == null ? '—' : s.units.delta(change), 'weight change'),
              Stat(avgFast == null ? '${f7.length}' : '${f7.length} · ${avgFast.round()}h', avgFast == null ? 'fasts' : 'fasts · avg'),
            ]),
          ],
        ),
      ),
    );
  }
}
