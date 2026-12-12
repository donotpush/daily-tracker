import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../ui/charts.dart';
import '../ui/common.dart';
import '../ui/sheets.dart';
import '../util/format.dart';
import 'fast_screen.dart' show FastTile;

enum _Metric { weight, steps, fasts }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _Metric metric = _Metric.weight;
  int range = 30; // days; 0 = all

  static const _ranges = [(7, '7D'), (30, '30D'), (90, '90D'), (365, '1Y'), (0, 'All')];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final today = todayKey();
    final from = range == 0 ? '0000-00-00' : addDays(today, -(range - 1));
    final fromT = range == 0 ? null : parseDay(from);
    final toT = parseDay(today);

    final List<Widget> body = switch (metric) {
      _Metric.weight => _weight(context, s, from, fromT, toT),
      _Metric.steps => _steps(context, s, from, fromT, toT),
      _Metric.fasts => _fasts(context, s, fromT, toT),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const PageHeader(title: 'History'),
        SegmentedButton<_Metric>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Metric.weight, label: Text('Weight')),
            ButtonSegment(value: _Metric.steps, label: Text('Steps')),
            ButtonSegment(value: _Metric.fasts, label: Text('Fasts')),
          ],
          selected: {metric},
          onSelectionChanged: (v) => setState(() => metric = v.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          children: [
            for (final (d, label) in _ranges)
              ChoiceChip(
                label: Text(label),
                selected: range == d,
                showCheckmark: false,
                onSelected: (_) => setState(() => range = d),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ...body,
      ],
    );
  }

  Widget _chartCard(Widget chart) => Card(child: Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 6), child: chart));

  List<Widget> _weight(BuildContext context, AppState s, String from, DateTime? fromT, DateTime toT) {
    final u = s.units;
    final rows = s.weightsFrom(from);
    final vals = rows.map((r) => r.kg).toList();
    return [
      if (rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: StatRow([
            Stat(u.w(vals.last), 'latest ${u.unit}'),
            Stat(rows.length > 1 ? u.delta(vals.last - vals.first) : '—', 'change'),
            Stat(u.w(vals.reduce(math.min)), 'lowest'),
            Stat(u.w(vals.reduce(math.max)), 'highest'),
          ]),
        ),
      _chartCard(DayChart(
        kind: ChartKind.line,
        color: Palette.weight(context),
        points: [for (final r in rows) ChartPoint(r.date, u.show(r.kg), '${u.w(r.kg)} ${u.unit}')],
        yLabel: (v) => v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1),
        from: fromT,
        to: toT,
      )),
      SectionHeader(
        title: '${rows.length} weigh-in${rows.length == 1 ? '' : 's'}',
        action: 'Add entry',
        onAction: () => showWeightSheet(context),
      ),
      if (rows.isNotEmpty)
        _list(context, [
          for (var i = rows.length - 1; i >= 0; i--)
            _tile(
              context,
              title: fmtDay(rows[i].date),
              subtitle: [
                if (i > 0) u.delta(rows[i].kg - rows[i - 1].kg),
                if (rows[i].note != null) rows[i].note!,
              ].join(' · '),
              value: '${u.w(rows[i].kg)} ${u.unit}',
              onTap: () => showWeightSheet(context, entry: rows[i]),
            ),
        ]),
    ];
  }

  List<Widget> _steps(BuildContext context, AppState s, String from, DateTime? fromT, DateTime toT) {
    final rows = s.stepsFrom(from);
    final goal = s.stepGoal;
    final total = rows.fold<int>(0, (a, r) => a + r.steps);
    final first = rows.isEmpty ? toT : parseDay(rows.first.date);
    final span = toT.difference(fromT ?? first).inDays;
    Widget chart;
    if (span > 100) {
      final weeks = _weekly(rows);
      chart = DayChart(
        kind: ChartKind.bar,
        color: Palette.steps(context),
        goal: goal > 0 ? goal.toDouble() : null,
        stepDays: 7,
        points: [for (final w in weeks) ChartPoint(w.$1, w.$2, '${fmtInt(w.$2)} avg/day')],
        yLabel: _k,
      );
    } else {
      chart = DayChart(
        kind: ChartKind.bar,
        color: Palette.steps(context),
        goal: goal > 0 ? goal.toDouble() : null,
        points: [for (final r in rows) ChartPoint(r.date, r.steps.toDouble(), '${fmtInt(r.steps)} steps')],
        yLabel: _k,
        from: fromT,
        to: toT,
      );
    }
    return [
      if (rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: StatRow([
            Stat(fmtInt(total / rows.length), 'avg / day'),
            Stat(fmtInt(rows.map((r) => r.steps).reduce(math.max)), 'best day'),
            Stat(goal > 0 ? '${rows.where((r) => r.steps >= goal).length}/${rows.length}' : '—', 'days at goal'),
            Stat(total >= 1000000 ? '${(total / 1e6).toStringAsFixed(1)}M' : fmtInt(total), 'total'),
          ]),
        ),
      _chartCard(chart),
      SectionHeader(
        title: '${rows.length} day${rows.length == 1 ? '' : 's'} logged',
        action: 'Add entry',
        onAction: () => showStepsSheet(context),
      ),
      if (rows.isNotEmpty)
        _list(context, [
          for (final r in rows.reversed)
            _tile(
              context,
              title: fmtDay(r.date),
              subtitle: [
                if (goal > 0) r.steps >= goal ? 'Goal reached' : '${(r.steps / goal * 100).round()}% of goal',
                r.fromHealth ? 'Health Connect' : 'entered by you',
              ].join(' · '),
              value: fmtInt(r.steps),
              onTap: () => showStepsSheet(context, entry: r),
            ),
        ]),
    ];
  }

  List<Widget> _fasts(BuildContext context, AppState s, DateTime? fromT, DateTime toT) {
    final rows = fromT == null ? s.fasts : s.fastsFrom(fromT);
    final durs = rows.map((f) => f.elapsed()).toList();
    final hits = rows.where((f) => f.hitGoal).length;
    // longest fast per start day
    final byDay = <String, Duration>{};
    for (final f in rows) {
      final k = dayKey(f.start);
      final d = f.elapsed();
      if (!byDay.containsKey(k) || byDay[k]! < d) byDay[k] = d;
    }
    final keys = byDay.keys.toList()..sort();
    final points = [for (final k in keys) ChartPoint(k, byDay[k]!.inMinutes / 60, hm(byDay[k]!))];
    final avgMin = durs.isEmpty ? 0 : durs.fold<int>(0, (a, d) => a + d.inMinutes) / durs.length;
    return [
      if (rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: StatRow([
            Stat('${rows.length}', 'fasts'),
            Stat('${(avgMin / 60).toStringAsFixed(1)}h', 'average'),
            Stat('${(durs.map((d) => d.inMinutes).reduce(math.max) / 60).toStringAsFixed(1)}h', 'longest'),
            Stat('${(hits / rows.length * 100).round()}%', 'hit goal'),
          ]),
        ),
      _chartCard(DayChart(
        kind: ChartKind.bar,
        color: Palette.fast(context),
        goal: s.fastTarget,
        points: points,
        yLabel: (v) => '${v.round()}h',
        from: fromT ?? (keys.isEmpty ? null : parseDay(keys.first)),
        to: toT,
      )),
      SectionHeader(
        title: '${rows.length} fast${rows.length == 1 ? '' : 's'}',
        action: 'Add past fast',
        onAction: () => showFastSheet(context),
      ),
      if (rows.isNotEmpty)
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, f) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: Palette.line(context)),
              FastTile(fast: f),
            ],
          ]),
        ),
    ];
  }

  static String _k(double v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}k' : v.toStringAsFixed(0);

  static List<(String, double)> _weekly(List<StepEntry> rows) {
    final m = <String, (int, int)>{};
    for (final r in rows) {
      final d = parseDay(r.date);
      final monday = DateTime(d.year, d.month, d.day - (d.weekday - 1));
      final k = dayKey(monday);
      final g = m[k] ?? (0, 0);
      m[k] = (g.$1 + r.steps, g.$2 + 1);
    }
    final keys = m.keys.toList()..sort();
    return [for (final k in keys) (k, m[k]!.$1 / m[k]!.$2)];
  }

  Widget _list(BuildContext context, List<Widget> tiles) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) Divider(height: 1, color: Palette.line(context)),
            t,
          ],
        ]),
      );

  Widget _tile(BuildContext context, {required String title, required String subtitle, required String value, required VoidCallback onTap}) =>
      ListTile(
        onTap: onTap,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle.isEmpty ? null : Text(subtitle),
        trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      );
}
