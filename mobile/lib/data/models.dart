class WeightEntry {
  WeightEntry({required this.id, required this.date, required this.kg, this.note});

  final int id;
  final String date; // local YYYY-MM-DD
  final double kg;
  final String? note;

  factory WeightEntry.fromMap(Map<String, Object?> m) => WeightEntry(
        id: m['id'] as int,
        date: m['entry_date'] as String,
        kg: (m['weight_kg'] as num).toDouble(),
        note: m['note'] as String?,
      );
}

class StepEntry {
  StepEntry({required this.id, required this.date, required this.steps, required this.source});

  final int id;
  final String date;
  final int steps;
  final String source; // 'manual' | 'health'

  bool get fromHealth => source == 'health';

  factory StepEntry.fromMap(Map<String, Object?> m) => StepEntry(
        id: m['id'] as int,
        date: m['entry_date'] as String,
        steps: (m['steps'] as num).toInt(),
        source: (m['source'] as String?) ?? 'manual',
      );
}

class Fast {
  Fast({required this.id, required this.start, this.end, required this.targetHours, this.note});

  final int id;
  final DateTime start; // local time
  final DateTime? end;
  final double targetHours;
  final String? note;

  bool get active => end == null;
  Duration get target => Duration(minutes: (targetHours * 60).round());
  DateTime get goalAt => start.add(target);
  Duration elapsed([DateTime? now]) => (end ?? now ?? DateTime.now()).difference(start);
  bool get hitGoal => elapsed() >= target;

  factory Fast.fromMap(Map<String, Object?> m) => Fast(
        id: m['id'] as int,
        start: DateTime.parse(m['started_at'] as String).toLocal(),
        end: m['ended_at'] == null ? null : DateTime.parse(m['ended_at'] as String).toLocal(),
        targetHours: (m['target_hours'] as num).toDouble(),
        note: m['note'] as String?,
      );
}
