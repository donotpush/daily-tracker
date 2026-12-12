// Data layer: a real SQLite database (sql.js / WebAssembly) kept on the phone.
// The whole database file is saved to IndexedDB after every write, and can be
// exported as a standard .sqlite file at any time.
//
// Everything the UI needs goes through the functions exported here, so moving to
// a server database later means re-implementing this one module (e.g. with fetch()
// calls to an API) without touching the UI.

const IDB_NAME = 'daily-tracker';
const IDB_STORE = 'files';
const DB_KEY = 'tracker.sqlite';
const BACKUP_KEY = 'tracker.before-import.sqlite';

let SQL = null;
let db = null;

// ---------- schema & migrations ----------
// Each entry upgrades the schema by one version (PRAGMA user_version).
// Never edit a migration that has shipped; append a new one instead.
const MIGRATIONS = [
  // v1
  `
  CREATE TABLE weight_entries (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    entry_date  TEXT    NOT NULL UNIQUE,              -- local date, YYYY-MM-DD
    weight_kg   REAL    NOT NULL CHECK (weight_kg > 0),
    note        TEXT,
    created_at  TEXT    NOT NULL,                     -- ISO-8601 UTC
    updated_at  TEXT    NOT NULL
  );
  CREATE TABLE step_entries (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    entry_date  TEXT    NOT NULL UNIQUE,
    steps       INTEGER NOT NULL CHECK (steps >= 0),
    created_at  TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL
  );
  CREATE TABLE fasts (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    started_at    TEXT NOT NULL,                      -- ISO-8601 UTC
    ended_at      TEXT,                               -- NULL while the fast is running
    target_hours  REAL NOT NULL CHECK (target_hours > 0),
    note          TEXT,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL,
    CHECK (ended_at IS NULL OR ended_at >= started_at)
  );
  CREATE INDEX idx_fasts_started_at ON fasts (started_at);
  -- at most one running fast
  CREATE UNIQUE INDEX idx_fasts_one_active ON fasts ((ended_at IS NULL)) WHERE ended_at IS NULL;
  CREATE TABLE settings (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
  );
  `,
  // v2: where a day's steps came from ('manual' or 'health'). The Android app
  // fills 'health' days from Health Connect and never overwrites 'manual' ones.
  `
  ALTER TABLE step_entries ADD COLUMN source TEXT NOT NULL DEFAULT 'manual';
  `,
];
export const SCHEMA_VERSION = MIGRATIONS.length;

function migrate(d) {
  let v = d.exec('PRAGMA user_version')[0].values[0][0];
  if (v > MIGRATIONS.length) throw new Error(`Database is from a newer app version (v${v}).`);
  while (v < MIGRATIONS.length) {
    d.exec('BEGIN');
    try {
      d.exec(MIGRATIONS[v]);
      d.exec(`PRAGMA user_version = ${v + 1}`);
      d.exec('COMMIT');
    } catch (e) {
      d.exec('ROLLBACK');
      throw e;
    }
    v++;
  }
}

// ---------- IndexedDB file storage ----------
function idb() {
  return new Promise((res, rej) => {
    const r = indexedDB.open(IDB_NAME, 1);
    r.onupgradeneeded = () => r.result.createObjectStore(IDB_STORE);
    r.onsuccess = () => res(r.result);
    r.onerror = () => rej(r.error);
  });
}
async function idbGet(key) {
  const h = await idb();
  return new Promise((res, rej) => {
    const r = h.transaction(IDB_STORE).objectStore(IDB_STORE).get(key);
    r.onsuccess = () => res(r.result || null);
    r.onerror = () => rej(r.error);
  });
}
async function idbPut(key, val) {
  const h = await idb();
  return new Promise((res, rej) => {
    const t = h.transaction(IDB_STORE, 'readwrite');
    t.objectStore(IDB_STORE).put(val, key);
    t.oncomplete = () => res();
    t.onerror = () => rej(t.error);
  });
}

// Writes are chained so saves never overlap or land out of order.
let saving = Promise.resolve();
function persist() {
  const bytes = db.export();
  saving = saving.then(() => idbPut(DB_KEY, bytes)).catch((e) => {
    console.error('Saving database failed', e);
    window.dispatchEvent(new CustomEvent('db-save-error', { detail: e }));
  });
  return saving;
}

// ---------- open ----------
export async function openDb() {
  SQL = await window.initSqlJs({ locateFile: (f) => `vendor/${f}` });
  const bytes = await idbGet(DB_KEY);
  db = bytes ? new SQL.Database(new Uint8Array(bytes)) : new SQL.Database();
  db.exec('PRAGMA foreign_keys = ON');
  const before = db.exec('PRAGMA user_version')[0].values[0][0];
  migrate(db);
  if (!bytes || before !== SCHEMA_VERSION) await persist();
  // Ask the browser not to evict our data under storage pressure.
  try { await navigator.storage?.persist?.(); } catch {}
}

// ---------- query helpers ----------
function all(sql, params = []) {
  const st = db.prepare(sql);
  try {
    st.bind(params);
    const rows = [];
    while (st.step()) rows.push(st.getAsObject());
    return rows;
  } finally {
    st.free();
  }
}
const one = (sql, params) => all(sql, params)[0] || null;
async function write(sql, params = []) {
  db.run(sql, params);
  const id = db.exec('SELECT last_insert_rowid()')[0].values[0][0];
  await persist();
  return id;
}
const now = () => new Date().toISOString();

// ---------- settings ----------
const DEFAULTS = { unit: 'kg', stepGoal: '10000', fastTarget: '16' };
export function getSettings() {
  const s = { ...DEFAULTS };
  for (const r of all('SELECT key, value FROM settings')) s[r.key] = r.value;
  return s;
}
export function setSetting(key, value) {
  return write(
    'INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
    [key, String(value)]
  );
}

// ---------- weight ----------
export function listWeights(fromDate = '0000-00-00') {
  return all('SELECT * FROM weight_entries WHERE entry_date >= ? ORDER BY entry_date', [fromDate]);
}
export function latestWeights(n = 2) {
  return all('SELECT * FROM weight_entries ORDER BY entry_date DESC LIMIT ?', [n]);
}
export function weightOn(date) {
  return one('SELECT * FROM weight_entries WHERE entry_date = ?', [date]);
}
export function weightOnOrBefore(date) {
  return one('SELECT * FROM weight_entries WHERE entry_date <= ? ORDER BY entry_date DESC LIMIT 1', [date]);
}
export function saveWeight(date, kg, note = null) {
  const t = now();
  return write(
    `INSERT INTO weight_entries (entry_date, weight_kg, note, created_at, updated_at) VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(entry_date) DO UPDATE SET weight_kg = excluded.weight_kg, note = excluded.note, updated_at = excluded.updated_at`,
    [date, kg, note || null, t, t]
  );
}
export function moveWeight(id, date, kg, note = null) {
  return write('UPDATE weight_entries SET entry_date = ?, weight_kg = ?, note = ?, updated_at = ? WHERE id = ?', [
    date, kg, note || null, now(), id,
  ]);
}
export const deleteWeight = (id) => write('DELETE FROM weight_entries WHERE id = ?', [id]);

// ---------- steps ----------
export function listSteps(fromDate = '0000-00-00') {
  return all('SELECT * FROM step_entries WHERE entry_date >= ? ORDER BY entry_date', [fromDate]);
}
export function stepsOn(date) {
  return one('SELECT * FROM step_entries WHERE entry_date = ?', [date]);
}
export function saveSteps(date, steps) {
  const t = now();
  return write(
    `INSERT INTO step_entries (entry_date, steps, source, created_at, updated_at) VALUES (?, ?, 'manual', ?, ?)
     ON CONFLICT(entry_date) DO UPDATE SET steps = excluded.steps, source = 'manual', updated_at = excluded.updated_at`,
    [date, steps, t, t]
  );
}
export function moveSteps(id, date, steps) {
  return write("UPDATE step_entries SET entry_date = ?, steps = ?, source = 'manual', updated_at = ? WHERE id = ?", [date, steps, now(), id]);
}
export const deleteSteps = (id) => write('DELETE FROM step_entries WHERE id = ?', [id]);

// ---------- fasts ----------
export function activeFast() {
  return one('SELECT * FROM fasts WHERE ended_at IS NULL LIMIT 1');
}
export function listFasts({ fromIso = '0000', limit = 1000 } = {}) {
  return all('SELECT * FROM fasts WHERE ended_at IS NOT NULL AND started_at >= ? ORDER BY started_at DESC LIMIT ?', [
    fromIso, limit,
  ]);
}
export function startFast(targetHours, startedAt = now()) {
  if (activeFast()) throw new Error('A fast is already running.');
  const t = now();
  return write('INSERT INTO fasts (started_at, target_hours, created_at, updated_at) VALUES (?, ?, ?, ?)', [
    startedAt, targetHours, t, t,
  ]);
}
export function endFast(id, endedAt = now()) {
  return write('UPDATE fasts SET ended_at = ?, updated_at = ? WHERE id = ?', [endedAt, now(), id]);
}
export function updateFast(id, { started_at, ended_at, target_hours, note }) {
  return write(
    'UPDATE fasts SET started_at = ?, ended_at = ?, target_hours = ?, note = ?, updated_at = ? WHERE id = ?',
    [started_at, ended_at ?? null, target_hours, note || null, now(), id]
  );
}
export function addPastFast(started_at, ended_at, target_hours, note = null) {
  const t = now();
  return write(
    'INSERT INTO fasts (started_at, ended_at, target_hours, note, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
    [started_at, ended_at, target_hours, note || null, t, t]
  );
}
export const deleteFast = (id) => write('DELETE FROM fasts WHERE id = ?', [id]);

// ---------- import / export ----------
export function exportBytes() {
  return db.export();
}

const TABLES = ['weight_entries', 'step_entries', 'fasts', 'settings'];

export function stats() {
  const c = {};
  for (const t of TABLES) c[t] = one(`SELECT COUNT(*) AS n FROM ${t}`).n;
  return { counts: c, bytes: db.export().byteLength, version: SCHEMA_VERSION };
}

export function tableCsv(table) {
  if (!TABLES.includes(table)) throw new Error('Unknown table');
  const res = db.exec(`SELECT * FROM ${table} ORDER BY 1`);
  const cols = res[0]?.columns || all(`PRAGMA table_info(${table})`).map((r) => r.name);
  const rows = res[0]?.values || [];
  const esc = (v) => {
    if (v === null || v === undefined) return '';
    const s = String(v);
    return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  return [cols, ...rows].map((r) => r.map(esc).join(',')).join('\r\n') + '\r\n';
}
export const csvTables = TABLES.filter((t) => t !== 'settings');

// Replace the database with an uploaded .sqlite file. The current file is kept
// as a backup in IndexedDB first.
export async function importBytes(buf) {
  const bytes = new Uint8Array(buf);
  const head = new TextDecoder().decode(bytes.slice(0, 15));
  if (head !== 'SQLite format 3') throw new Error('That file is not a SQLite database.');
  const next = new SQL.Database(bytes);
  try {
    migrate(next);
    for (const t of TABLES) next.exec(`SELECT 1 FROM ${t} LIMIT 1`);
  } catch (e) {
    next.close();
    throw new Error('That database does not match this app: ' + e.message);
  }
  await idbPut(BACKUP_KEY, db.export());
  db.close();
  db = next;
  db.exec('PRAGMA foreign_keys = ON');
  await persist();
}
