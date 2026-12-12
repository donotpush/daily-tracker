import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../ui/common.dart';
import '../ui/sheets.dart';
import '../util/format.dart';

const _presets = <(double, String)>[
  (12.0, '12:12'), (14.0, '14:10'), (16.0, '16:8'), (18.0, '18:6'), (20.0, '20:4'), (24.0, 'OMAD'), (36.0, ''), (48.0, ''),
];

class FastScreen extends StatelessWidget {
  const FastScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final f = s.active;
    final target = f?.targetHours ?? s.fastTarget;
    final isPreset = _presets.any((p) => p.$1 == target);
    final fastC = Palette.fast(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Ticker1s(builder: (context) {
          final over = f != null && f.elapsed() >= f.target;
          return PageHeader(
            title: 'Fasting',
            eyebrow: f == null ? 'Ready when you are' : (over ? 'Goal reached. End whenever you like' : 'Fasting now'),
          );
        }),
        Center(
          child: SizedBox(
            width: 280,
            height: 280,
            child: Ticker1s(builder: (context) {
              final p = f == null ? 0.0 : f.elapsed().inSeconds / f.target.inSeconds;
              final over = p >= 1;
              final color = over ? Palette.steps(context) : fastC;
              return Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(280, 280),
                    painter: RingPainter(
                      progress: p,
                      color: color,
                      track: Palette.fastSoft(context),
                      stroke: 20,
                      knob: f != null,
                      knobFill: Palette.card(context),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        f == null ? 'Goal' : (over ? 'Goal reached' : '${(p * 100).floor()}% · elapsed'),
                        style: TextStyle(color: Palette.muted(context), fontWeight: FontWeight.w600),
                      ),
                      Text(
                        f == null ? hms(Duration(minutes: (target * 60).round())) : hms(f.elapsed()),
                        style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                      Text(
                        f == null
                            ? 'Pick a goal, then start'
                            : (over ? '+${hm(f.elapsed() - f.target)} past ${hoursLabel(f.targetHours)}h' : '${hm(f.target - f.elapsed())} left'),
                        style: TextStyle(color: Palette.muted(context)),
                      ),
                    ],
                  ),
                ],
              );
            }),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _TimeBox(
                label: 'Started',
                value: f == null ? 'Not started' : when(f.start),
                onTap: f == null ? null : () => showFastSheet(context, fast: f),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: _TimeBox(label: 'Goal reached', value: f == null ? '—' : when(f.goalAt))),
          ],
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (h, name) in _presets)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(name.isEmpty ? '${hoursLabel(h)}h' : '${hoursLabel(h)}h  $name'),
                    selected: h == target,
                    selectedColor: fastC,
                    labelStyle: TextStyle(color: h == target ? Colors.white : null, fontWeight: FontWeight.w600),
                    showCheckmark: false,
                    onSelected: (_) => s.setFastTarget(h),
                  ),
                ),
              ChoiceChip(
                label: Text(isPreset ? 'Custom' : '${hoursLabel(target)}h'),
                selected: !isPreset,
                selectedColor: fastC,
                labelStyle: TextStyle(color: !isPreset ? Colors.white : null, fontWeight: FontWeight.w600),
                showCheckmark: false,
                onSelected: (_) async {
                  final h = await askNumber(context, title: 'Custom goal', initial: hoursLabel(target), suffix: 'hours');
                  if (h == null) return;
                  if (h < 1 || h > 168) {
                    if (context.mounted) toast(context, 'Choose between 1 and 168 hours');
                    return;
                  }
                  await s.setFastTarget(h);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(58),
            backgroundColor: f == null ? fastC : Theme.of(context).colorScheme.onSurface,
            foregroundColor: f == null ? Colors.white : Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          onPressed: () async {
            if (f == null) {
              await s.startFast();
              if (context.mounted) toast(context, 'Fast started · ${hoursLabel(s.fastTarget)}h goal');
              return;
            }
            final ok = await confirm(
              context,
              'End fast?',
              "You've fasted ${hm(f.elapsed())} of your ${hoursLabel(f.targetHours)}h goal. You can still edit the times afterwards.",
              'End fast',
            );
            if (!ok) return;
            final took = f.elapsed();
            await s.endFast();
            if (context.mounted) toast(context, 'Fast ended · ${hm(took)}');
          },
          child: Text(f == null ? 'Start fast' : 'End fast', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
        SectionHeader(title: 'Recent fasts', action: 'Add past fast', onAction: () => showFastSheet(context)),
        if (s.fasts.isEmpty)
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text('Finished fasts will show up here.', style: TextStyle(color: Palette.muted(context))),
          )
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (i, x) in s.fasts.take(15).indexed) ...[
                if (i > 0) Divider(height: 1, color: Palette.line(context)),
                FastTile(fast: x),
              ],
            ]),
          ),
      ],
    );
  }
}

class _TimeBox extends StatelessWidget {
  const _TimeBox({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: Palette.muted(context), fontSize: 13)),
              Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if (onTap != null) Text('Edit', style: TextStyle(color: Palette.fast(context), fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class FastTile extends StatelessWidget {
  const FastTile({super.key, required this.fast});
  final Fast fast;

  @override
  Widget build(BuildContext context) {
    final hit = fast.hitGoal;
    final c = hit ? Palette.steps(context) : Palette.muted(context);
    return ListTile(
      onTap: () => showFastSheet(context, fast: fast),
      title: Text(hm(fast.elapsed()), style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('${when(fast.start)} → ${clock(fast.end!)}${fast.note == null ? '' : ' · ${fast.note}'}'),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: hit ? Palette.stepsSoft(context) : Palette.line(context),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text('${hit ? 'Goal ' : ''}${hoursLabel(fast.targetHours)}h', style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
