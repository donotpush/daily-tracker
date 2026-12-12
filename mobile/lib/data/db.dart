// SQLite data layer. Same schema (and PRAGMA user_version) as the web app's
// js/db.js, so a .sqlite file exported from either app opens in the other.
// See ../../../schema.sql. Never edit a shipped migration; append a new one.

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

const List<List<String>> _migrations = [
  // v1 (identical to the web app's v1)
  [
    '''CREATE TABLE weight_entries (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      entry_date  TEXT    NOT NULL UNIQUE,
      weight_kg   REAL    NOT NULL CHECK (weight_kg > 0),
      note        TEXT,
      created_at  TEXT    NOT NULL,
      updated_at  TEXT    NOT NULL
    )''',
    '''CREATE TABLE step_entries (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      entry_date  TEXT    NOT NULL UNIQUE,
      steps       INTEGER NOT NULL CHECK (steps >= 0),
      created_at  TEXT    NOT NULL,
      updated_at  TEXT    NOT NULL
    )''',
    '''CREATE TABLE fasts (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      started_at    TEXT NOT NULL,
      ended_at      TEXT,
      target_hours  REAL NOT NULL CHECK (target_hours > 0),
      note          TEXT,
      created_at    TEXT NOT NULL,
      updated_at    TEXT NOT NULL,
      CHECK (ended_at IS NULL OR ended_at >= started_at)
    )''',
    'CREATE INDEX idx_fasts_started_at ON fasts (started_at)',
    'CREATE UNIQUE INDEX idx_fasts_one_active ON fasts ((ended_at IS NULL)) WHERE ended_at IS NULL',
    '''CREATE TABLE settings (
      key   TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )''',
  ],
  // v2: where a day's steps came from ('manual' or 'health'). Health Connect
  // syncs never overwrite a day you entered or edited by hand.
  [
    "ALTER TABLE step_entries ADD COLUMN source TEXT NOT NULL DEFAULT 'manual'",
  ],
];

const int schemaVersion = 2;
const List<String> tables = ['weight_entries', 'step_entries', 'fasts', 'settings'];

String _now() => DateTime.now().toUtc().toIso8601String();

class AppDb {
  AppDb._(this._db, this.path);

  Database _db;
  final String path;

  static Future<String> _dir() => getDatabasesPath();

  static Future<Database> _open(String path) => openDatabase(
        path,
        version: schemaVersion,
        onCreate: (db, version) async {
          for (final m in _migrations) {
            for (final sql in m) {
              await db.execute(sql);
            }
          }
        },
        onUpgrade: (db, from, to) async {
          for (var v = from; v < to; v++) {
            for (final sql in _migrations[v]) {
              await db.execute(sql);
            }
          }
        },
        onDowngrade: (db, from, to) =>
            throw StateError('This database was made by a newer version of the app (v$from).'),
      );

  static Future<AppDb> open() async {
    final path = p.join(await _dir(), 'tracker.sqlite');
    return AppDb._(await _open(path), path);
  }

  // ---------- settings ----------
  Future<Map<String, String>> settings() async {
    final rows = await _db.query('settings');
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  Future<void> setSetting(String key, Object value) => _db.insert(
        'settings',
        {'key': key, 'value': value.toString()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  // ---------- weight ----------
  Future<List<WeightEntry>> weights() async =>
      (await _db.query('weight_entries', orderBy: 'entry_date')).map(WeightEntry.fromMap).toList();

  /// Insert or replace the weight for [date].
  Future<void> saveWeight(String date, double kg, String? note) {
    final t = _now();
    return _db.rawInsert(
      '''INSERT INTO weight_entries (entry_date, weight_kg, note, created_at, updated_at) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(entry_date) DO UPDATE SET weight_kg = excluded.weight_kg, note = excluded.note, updated_at = excluded.updated_at''',
      [date, kg, _blank(note), t, t],
    );
  }

  Future<void> updateWeight(int id, String date, double kg, String? note) => _db.update(
        'weight_entries',
        {'entry_date': date, 'weight_kg': kg, 'note': _blank(note), 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> deleteWeight(int id) => _db.delete('weight_entries', where: 'id = ?', whereArgs: [id]);

  // ---------- steps ----------
  Future<List<StepEntry>> steps() async =>
      (await _db.query('step_entries', orderBy: 'entry_date')).map(StepEntry.fromMap).toList();

  /// Manual entry: always wins over Health Connect for that day.
  Future<void> saveSteps(String date, int steps) {
    final t = _now();
    return _db.rawInsert(
      '''INSERT INTO step_entries (entry_date, steps, source, created_at, updated_at) VALUES (?, ?, 'manual', ?, ?)
         ON CONFLICT(entry_date) DO UPDATE SET steps = excluded.steps, source = 'manual', updated_at = excluded.updated_at''',
      [date, steps, t, t],
    );
  }

  Future<void> updateSteps(int id, String date, int steps) => _db.update(
        'step_entries',
        {'entry_date': date, 'steps': steps, 'source': 'manual', 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> deleteSteps(int id) => _db.delete('step_entries', where: 'id = ?', whereArgs: [id]);

  /// Health Connect totals per day. Days entered by hand are left alone.
  /// Returns how many days changed.
  Future<int> mergeHealthSteps(Map<String, int> byDay) async {
    if (byDay.isEmpty) return 0;
    var changed = 0;
    await _db.transaction((tx) async {
      final t = _now();
      final marks = List.filled(byDay.length, '?').join(',');
      final existing = {
        for (final r in await tx.query('step_entries',
            where: 'entry_date IN ($marks)', whereArgs: byDay.keys.toList()))
          r['entry_date'] as String: r,
      };
      for (final e in byDay.entries) {
        final row = existing[e.key];
        if (row == null) {
          if (e.value <= 0) continue;
          await tx.insert('step_entries', {
            'entry_date': e.key,
            'steps': e.value,
            'source': 'health',
            'created_at': t,
            'updated_at': t,
          });
          changed++;
        } else if (row['source'] == 'health' && row['steps'] != e.value) {
          await tx.update('step_entries', {'steps': e.value, 'updated_at': t},
              where: 'id = ?', whereArgs: [row['id']]);
          changed++;
        }
      }
    });
    return changed;
  }

  /// Give a day back to Health Connect (the next sync fills it in).
  Future<void> releaseStepsToHealth(int id) => _db.update(
        'step_entries',
        {'source': 'health', 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [id],
      );

  // ---------- fasts ----------
  Future<List<Fast>> fasts() async =>
      (await _db.query('fasts', orderBy: 'started_at DESC')).map(Fast.fromMap).toList();

  Future<int> startFast(double targetHours, DateTime start) {
    final t = _now();
    return _db.insert('fasts', {
      'started_at': start.toUtc().toIso8601String(),
      'target_hours': targetHours,
      'created_at': t,
      'updated_at': t,
    });
  }

  Future<void> endFast(int id, DateTime end) => _db.update(
        'fasts',
        {'ended_at': end.toUtc().toIso8601String(), 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> updateFast(int id, {required DateTime start, DateTime? end, required double targetHours, String? note}) =>
      _db.update(
        'fasts',
        {
          'started_at': start.toUtc().toIso8601String(),
          'ended_at': end?.toUtc().toIso8601String(),
          'target_hours': targetHours,
          'note': _blank(note),
          'updated_at': _now(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<int> addPastFast(DateTime start, DateTime end, double targetHours, String? note) {
    final t = _now();
    return _db.insert('fasts', {
      'started_at': start.toUtc().toIso8601String(),
      'ended_at': end.toUtc().toIso8601String(),
      'target_hours': targetHours,
      'note': _blank(note),
      'created_at': t,
      'updated_at': t,
    });
  }

  Future<void> deleteFast(int id) => _db.delete('fasts', where: 'id = ?', whereArgs: [id]);

  // ---------- export / import ----------
  Future<Uint8List> exportBytes() async {
    try {
      await _db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {}
    return File(path).readAsBytes();
  }

  Future<String> tableCsv(String table) async {
    if (!tables.contains(table)) throw ArgumentError(table);
    final rows = await _db.rawQuery('SELECT * FROM $table ORDER BY 1');
    final cols = rows.isNotEmpty
        ? rows.first.keys.toList()
        : (await _db.rawQuery('PRAGMA table_info($table)')).map((r) => r['name'] as String).toList();
    String esc(Object? v) {
      if (v == null) return '';
      final s = v.toString();
      return RegExp(r'[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
    }

    final b = StringBuffer()..write('${cols.map(esc).join(',')}\r\n');
    for (final r in rows) {
      b.write('${cols.map((c) => esc(r[c])).join(',')}\r\n');
    }
    return b.toString();
  }

  Future<Map<String, int>> counts() async => {
        for (final t in tables)
          t: Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM $t')) ?? 0,
      };

  int get fileSize => File(path).existsSync() ? File(path).lengthSync() : 0;

  /// Replace the whole database with [bytes] (a .sqlite file from either app).
  /// The current file is kept as tracker.before-import.sqlite.
  Future<void> importBytes(Uint8List bytes) async {
    if (bytes.length < 100 || String.fromCharCodes(bytes.sublist(0, 15)) != 'SQLite format 3') {
      throw const FormatException('That file is not a SQLite database.');
    }
    final dir = await _dir();
    final candidate = p.join(dir, 'import-candidate.sqlite');
    await File(candidate).writeAsBytes(bytes, flush: true);
    // Validate on a copy first.
    final check = await openDatabase(candidate, singleInstance: false);
    try {
      final v = Sqflite.firstIntValue(await check.rawQuery('PRAGMA user_version')) ?? 0;
      if (v < 1) throw const FormatException('That database was not made by Daily Tracker.');
      if (v > schemaVersion) throw const FormatException('That database is from a newer version of the app.');
      for (final t in tables) {
        await check.rawQuery('SELECT 1 FROM $t LIMIT 1');
      }
    } on DatabaseException {
      throw const FormatException('That database does not match this app.');
    } finally {
      await check.close();
    }

    await _db.close();
    final current = File(path);
    if (current.existsSync()) await current.copy(p.join(dir, 'tracker.before-import.sqlite'));
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (f.existsSync()) await f.delete();
    }
    await File(candidate).copy(path);
    await File(candidate).delete();
    _db = await _open(path); // runs any newer migrations on the imported file
  }
}

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
