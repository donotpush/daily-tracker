import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'common.dart';

Future<void> _sheet(BuildContext context, Widget child) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(child: child),
      ),
    );

String _friendly(Object e) {
  final m = e.toString();
  if (m.contains('UNIQUE') && m.contains('entry_date')) return 'There is already an entry for that date. Edit that one instead.';
  if (m.contains('idx_fasts_one_active')) return 'Only one fast can be running at a time.';
  if (m.contains('CHECK')) return 'Check the values: the end must be after the start.';
  if (e is FormatException) return e.message;
  return m;
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, required this.value, required this.onChanged});

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: parseDay(value),
          firstDate: DateTime(2000),
          lastDate: DateTime.now(),
        );
        if (d != null) onChanged(dayKey(d));
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), suffixIcon: const Icon(Icons.calendar_today, size: 20)),
        child: Text(fmtDay(value)),
      ),
    );
  }
}

class _DateTimeField extends StatelessWidget {
  const _DateTimeField({required this.label, required this.value, required this.onChanged});

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final d = await showDatePicker(context: context, initialDate: value, firstDate: DateTime(2000), lastDate: DateTime.now());
        if (d == null || !context.mounted) return;
        final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(value));
        if (t == null) return;
        onChanged(DateTime(d.year, d.month, d.day, t.hour, t.minute));
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), suffixIcon: const Icon(Icons.schedule, size: 20)),
        child: Text(when(value)),
      ),
    );
  }
}

Widget _bigNumber(TextEditingController c, {required String hint, required bool decimal}) => TextField(
      controller: c,
      autofocus: true,
      textAlign: TextAlign.center,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimal ? r'[0-9.,]' : r'[0-9]'))],
      style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
      decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
    );

Widget _actions(BuildContext context, {required VoidCallback onSave, VoidCallback? onDelete, String deleteLabel = 'Delete entry'}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: onSave,
          child: const Text('Save', style: TextStyle(fontSize: 16)),
        ),
        if (onDelete != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error, minimumSize: const Size.fromHeight(48)),
            onPressed: onDelete,
            child: Text(deleteLabel),
          ),
      ],
    );

Widget _error(BuildContext context, String? msg) => msg == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(msg, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
      );

// ---------------- weight ----------------
Future<void> showWeightSheet(BuildContext context, {WeightEntry? entry, String? date}) =>
    _sheet(context, _WeightForm(entry: entry, date: date ?? todayKey()));

class _WeightForm extends StatefulWidget {
  const _WeightForm({this.entry, required this.date});
  final WeightEntry? entry;
  final String date;

  @override
  State<_WeightForm> createState() => _WeightFormState();
}

class _WeightFormState extends State<_WeightForm> {
  late String date;
  late final TextEditingController w;
  late final TextEditingController note;
  WeightEntry? existing;
  String? err;

  @override
  void initState() {
    super.initState();
    final s = AppScope.of(context, listen: false);
    existing = widget.entry ?? s.weightOn(widget.date);
    date = existing?.date ?? widget.date;
    final ref = existing ?? s.latestWeight;
    w = TextEditingController(text: ref == null ? '' : s.units.w(ref.kg));
    note = TextEditingController(text: existing?.note ?? '');
  }

  void _step(double d) {
    final v = double.tryParse(w.text.replaceAll(',', '.')) ?? 0;
    w.text = (v + d).clamp(0, 999).toStringAsFixed(1);
  }

  Future<void> _save() async {
    final s = AppScope.of(context, listen: false);
    final v = double.tryParse(w.text.replaceAll(',', '.'));
    if (v == null || v <= 0 || s.units.toKg(v) > 500) return setState(() => err = 'Enter a valid weight.');
    try {
      await s.saveWeight(date, s.units.toKg(v), note.text, existing: existing);
      if (mounted) {
        Navigator.pop(context);
        toast(context, 'Saved ${v.toStringAsFixed(1)} ${s.units.unit}');
      }
    } on DatabaseException catch (e) {
      setState(() => err = _friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context, listen: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(existing != null ? 'Edit weight' : 'Log weight', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        _DateField(label: 'Date', value: date, onChanged: (d) => setState(() => date = d)),
        const SizedBox(height: 12),
        _bigNumber(w, hint: '0.0', decimal: true),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Text(s.units.unit, textAlign: TextAlign.center, style: TextStyle(color: Palette.muted(context))),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            for (final d in [-0.5, -0.1, 0.1, 0.5])
              ActionChip(label: Text('${d > 0 ? '+' : ''}$d'), onPressed: () => _step(d)),
          ],
        ),
        const SizedBox(height: 12),
        TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder())),
        _error(context, err),
        _actions(
          context,
          onSave: _save,
          onDelete: existing == null
              ? null
              : () async {
                  await s.deleteWeight(existing!.id);
                  if (context.mounted) {
                    Navigator.pop(context);
                    toast(context, 'Weight entry deleted');
                  }
                },
        ),
      ],
    );
  }
}

// ---------------- steps ----------------
Future<void> showStepsSheet(BuildContext context, {StepEntry? entry, String? date}) =>
    _sheet(context, _StepsForm(entry: entry, date: date ?? todayKey()));

class _StepsForm extends StatefulWidget {
  const _StepsForm({this.entry, required this.date});
  final StepEntry? entry;
  final String date;

  @override
  State<_StepsForm> createState() => _StepsFormState();
}

class _StepsFormState extends State<_StepsForm> {
  late String date;
  late final TextEditingController n;
  StepEntry? existing;
  String? err;

  @override
  void initState() {
    super.initState();
    final s = AppScope.of(context, listen: false);
    existing = widget.entry ?? s.stepsOn(widget.date);
    date = existing?.date ?? widget.date;
    n = TextEditingController(text: existing?.steps.toString() ?? '');
  }

  Future<void> _save() async {
    final s = AppScope.of(context, listen: false);
    final v = int.tryParse(n.text);
    if (v == null || v < 0 || v > 200000) return setState(() => err = 'Enter a valid step count.');
    try {
      await s.saveSteps(date, v, existing: existing);
      if (mounted) {
        Navigator.pop(context);
        toast(context, 'Saved ${fmtInt(v)} steps');
      }
    } on DatabaseException catch (e) {
      setState(() => err = _friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context, listen: false);
    final e = existing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(e != null ? 'Edit steps' : 'Log steps', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        if (e != null && e.fromHealth)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('This day comes from Health Connect. Saving your own number keeps it from being updated.',
                style: TextStyle(color: Palette.muted(context))),
          ),
        const SizedBox(height: 16),
        _DateField(label: 'Date', value: date, onChanged: (d) => setState(() => date = d)),
        const SizedBox(height: 12),
        _bigNumber(n, hint: '0', decimal: false),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            for (final d in [500, 1000, 2500, 5000])
              ActionChip(label: Text('+${fmtInt(d)}'), onPressed: () => n.text = ((int.tryParse(n.text) ?? 0) + d).toString()),
          ],
        ),
        _error(context, err),
        _actions(
          context,
          onSave: _save,
          onDelete: e == null
              ? null
              : () async {
                  await s.deleteSteps(e.id);
                  if (context.mounted) {
                    Navigator.pop(context);
                    toast(context, 'Steps entry deleted');
                  }
                },
        ),
        if (e != null && !e.fromHealth && s.healthState.name == 'granted')
          TextButton(
            onPressed: () async {
              await s.releaseSteps(e);
              if (context.mounted) {
                Navigator.pop(context);
                toast(context, 'This day now follows Health Connect');
              }
            },
            child: const Text('Use Health Connect for this day'),
          ),
      ],
    );
  }
}

// ---------------- fasts ----------------
Future<void> showFastSheet(BuildContext context, {Fast? fast}) => _sheet(context, _FastForm(fast: fast));

class _FastForm extends StatefulWidget {
  const _FastForm({this.fast});
  final Fast? fast;

  @override
  State<_FastForm> createState() => _FastFormState();
}

class _FastFormState extends State<_FastForm> {
  late DateTime start;
  DateTime? end;
  late final TextEditingController goal;
  late final TextEditingController note;
  String? err;

  bool get running => widget.fast != null && widget.fast!.active;

  @override
  void initState() {
    super.initState();
    final s = AppScope.of(context, listen: false);
    final f = widget.fast;
    final now = DateTime.now();
    start = f?.start ?? now.subtract(const Duration(hours: 16));
    end = running ? null : (f?.end ?? now);
    goal = TextEditingController(text: hoursLabel(f?.targetHours ?? s.fastTarget));
    note = TextEditingController(text: f?.note ?? '');
  }

  Future<void> _save() async {
    final s = AppScope.of(context, listen: false);
    final g = double.tryParse(goal.text.replaceAll(',', '.'));
    if (g == null || g < 1 || g > 168) return setState(() => err = 'Goal must be between 1 and 168 hours.');
    if (start.isAfter(DateTime.now())) return setState(() => err = 'The start cannot be in the future.');
    if (end != null && !end!.isAfter(start)) return setState(() => err = 'The end must be after the start.');
    try {
      await s.saveFast(existing: widget.fast, start: start, end: end, target: g, note: note.text);
      if (mounted) {
        Navigator.pop(context);
        toast(context, 'Fast saved');
      }
    } on DatabaseException catch (e) {
      setState(() => err = _friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context, listen: false);
    final f = widget.fast;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(running ? 'Edit current fast' : (f != null ? 'Edit fast' : 'Add past fast'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        _DateTimeField(label: 'Started', value: start, onChanged: (d) => setState(() => start = d)),
        if (!running) ...[
          const SizedBox(height: 12),
          _DateTimeField(label: 'Ended', value: end!, onChanged: (d) => setState(() => end = d)),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: goal,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Goal (hours)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder())),
        _error(context, err),
        _actions(
          context,
          onSave: _save,
          deleteLabel: running ? 'Discard this fast' : 'Delete fast',
          onDelete: f == null
              ? null
              : () async {
                  await s.deleteFast(f.id);
                  if (context.mounted) {
                    Navigator.pop(context);
                    toast(context, running ? 'Fast discarded' : 'Fast deleted');
                  }
                },
        ),
      ],
    );
  }
}

/// Simple number prompt used by Settings and the custom fasting goal.
Future<double?> askNumber(BuildContext context, {required String title, required String initial, String? suffix, bool decimal = true}) {
  final c = TextEditingController(text: initial);
  return showDialog<double>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        decoration: InputDecoration(suffixText: suffix),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.replaceAll(',', '.'))),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
