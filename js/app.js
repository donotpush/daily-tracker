import * as db from './db.js';
import { lineChart, barChart, sparkline, LOCALE } from './charts.js';

// ---------- helpers ----------
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const pad2 = (n) => String(n).padStart(2, '0');
const dayStr = (d = new Date()) => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
const parseDay = (s) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
const addDays = (s, n) => { const d = parseDay(s); d.setDate(d.getDate() + n); return dayStr(d); };
const LB = 2.2046226218;
const H = 3600000;

let S = {}; // settings
const unit = () => S.unit;
const toDisplay = (kg) => (unit() === 'lb' ? kg * LB : kg);
const toKg = (v) => (unit() === 'lb' ? v / LB : v);
const fmtW = (kg, digits = 1) => toDisplay(kg).toFixed(digits);
const fmtDelta = (kg) => {
  const v = toDisplay(kg);
  if (Math.abs(v) < 0.05) return `±0.0 ${unit()}`;
  return `${v > 0 ? '+' : '−'}${Math.abs(v).toFixed(1)} ${unit()}`;
};
const fmtInt = (n) => Math.round(n).toLocaleString(LOCALE);
const hms = (ms) => {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${pad2(Math.floor(s / 3600))}:${pad2(Math.floor((s % 3600) / 60))}:${pad2(s % 60)}`;
};
const hm = (ms) => {
  const m = Math.max(0, Math.round(ms / 60000));
  const h = Math.floor(m / 60);
  return h ? `${h}h ${pad2(m % 60)}m` : `${m}m`;
};
const fmtClock = (d) => d.toLocaleTimeString(LOCALE, { hour: '2-digit', minute: '2-digit' });
function fmtWhen(iso) {
  const d = new Date(iso);
  const today = dayStr();
  const ds = dayStr(d);
  if (ds === today) return `Today ${fmtClock(d)}`;
  if (ds === addDays(today, -1)) return `Yesterday ${fmtClock(d)}`;
  if (ds === addDays(today, 1)) return `Tomorrow ${fmtClock(d)}`;
  return `${d.toLocaleDateString(LOCALE, { weekday: 'short', day: 'numeric', month: 'short' })} ${fmtClock(d)}`;
}
const fmtDay = (s, opts = { weekday: 'short', day: 'numeric', month: 'short' }) => parseDay(s).toLocaleDateString(LOCALE, opts);
const toLocalInput = (iso) => { const d = new Date(iso); return `${dayStr(d)}T${pad2(d.getHours())}:${pad2(d.getMinutes())}`; };
const fromLocalInput = (v) => new Date(v).toISOString();
const hoursLabel = (h) => (Number.isInteger(+h) ? `${+h}` : (+h).toFixed(1));

function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toast.t);
  toast.t = setTimeout(() => (t.hidden = true), 2400);
}

// ---------- bottom sheet ----------
let sheetHandler = null;
function closeSheet() {
  $('#sheet').hidden = true;
  $('#sheet-backdrop').hidden = true;
  sheetHandler = null;
}
// actions: [{label, cls, id, submit:true}] – onAction(id, form) may throw to show an error.
function openSheet({ title, body, actions, onAction }) {
  $('#sheet-title').textContent = title;
  $('#sheet-body').innerHTML = body;
  $('#sheet-error').hidden = true;
  $('#sheet-actions').innerHTML = actions
    .map((a) => `<button class="btn ${a.cls || 'soft'}" type="${a.submit ? 'submit' : 'button'}" data-id="${a.id}">${esc(a.label)}</button>`)
    .join('');
  sheetHandler = onAction;
  $('#sheet').hidden = false;
  $('#sheet-backdrop').hidden = false;
  const first = $('#sheet input:not([type=hidden])');
  if (first && first.dataset.autofocus !== undefined) setTimeout(() => first.focus(), 50);
}
async function runSheetAction(id) {
  if (!sheetHandler) return;
  if (id === 'cancel') return closeSheet();
  try {
    const keep = await sheetHandler(id, $('#sheet'));
    if (keep !== true) closeSheet();
  } catch (e) {
    const er = $('#sheet-error');
    er.textContent = e.message || String(e);
    er.hidden = false;
  }
}
$('#sheet').addEventListener('submit', (e) => {
  e.preventDefault();
  runSheetAction(e.submitter?.dataset.id || $('#sheet-actions [type=submit]')?.dataset.id);
});
$('#sheet-actions').addEventListener('click', (e) => {
  const b = e.target.closest('button[type=button]');
  if (b) runSheetAction(b.dataset.id);
});
$('#sheet-backdrop').addEventListener('click', closeSheet);
document.addEventListener('keydown', (e) => e.key === 'Escape' && closeSheet());

function confirmSheet(title, msg, okLabel, cls = 'primary') {
  return new Promise((res) => {
    openSheet({
      title,
      body: `<p class="msg">${esc(msg)}</p>`,
      actions: [{ id: 'ok', label: okLabel, cls }, { id: 'cancel', label: 'Cancel', cls: 'soft' }],
      onAction: (id) => res(id === 'ok'),
    });
    $('#sheet-backdrop').addEventListener('click', () => res(false), { once: true });
  });
}

const val = (form, name) => form.elements[name]?.value.trim();
const friendly = (e) => {
  const m = String(e.message || e);
  if (m.includes('UNIQUE') && m.includes('entry_date')) return new Error('There is already an entry for that date. Edit that one instead.');
  if (m.includes('idx_fasts_one_active')) return new Error('Only one fast can be running at a time.');
  if (m.includes('CHECK') && m.includes('ended_at')) return new Error('The end time must be after the start time.');
  return e;
};

// ---------- entry sheets ----------
function weightSheet(entry = null, date = dayStr()) {
  const existing = entry || db.weightOn(date);
  const ref = existing || db.latestWeights(1)[0];
  openSheet({
    title: existing ? 'Edit weight' : 'Log weight',
    body: `
      <label class="f"><span>Date</span><input type="date" name="date" value="${existing?.entry_date || date}" max="${dayStr()}" required></label>
      <input class="big-input" type="number" name="w" inputmode="decimal" step="0.1" min="1" placeholder="0.0" value="${ref ? fmtW(ref.weight_kg) : ''}" data-autofocus aria-label="Weight">
      <p class="unit-hint">${unit()}${!existing && ref ? ' · prefilled with your last weigh-in' : ''}</p>
      <div class="quick">${['-0.5', '-0.1', '+0.1', '+0.5'].map((d) => `<button type="button" data-step="${d}">${d}</button>`).join('')}</div>
      <label class="f"><span>Note (optional)</span><input type="text" name="note" value="${esc(existing?.note || '')}" maxlength="200" placeholder="e.g. after workout"></label>`,
    actions: [
      { id: 'save', label: 'Save', cls: 'primary', submit: true },
      ...(existing ? [{ id: 'delete', label: 'Delete entry', cls: 'danger' }] : []),
      { id: 'cancel', label: 'Cancel' },
    ],
    onAction: async (id, f) => {
      if (id === 'delete') {
        await db.deleteWeight(existing.id);
        toast('Weight entry deleted');
        return renderAll();
      }
      const w = parseFloat(val(f, 'w').replace(',', '.'));
      const d = val(f, 'date');
      if (!d) throw new Error('Pick a date.');
      if (!(w > 0) || toKg(w) > 500) throw new Error('Enter a valid weight.');
      try {
        if (existing && existing.entry_date !== d) await db.moveWeight(existing.id, d, toKg(w), val(f, 'note'));
        else await db.saveWeight(d, toKg(w), val(f, 'note'));
      } catch (e) { throw friendly(e); }
      toast(`Saved ${w.toFixed(1)} ${unit()}`);
      renderAll();
    },
  });
  $$('#sheet [data-step]').forEach((b) =>
    b.addEventListener('click', () => {
      const i = $('#sheet [name=w]');
      i.value = Math.max(0, (parseFloat(i.value.replace(',', '.')) || 0) + parseFloat(b.dataset.step)).toFixed(1);
    })
  );
}

function stepsSheet(entry = null, date = dayStr()) {
  const existing = entry || db.stepsOn(date);
  openSheet({
    title: existing ? 'Edit steps' : 'Log steps',
    body: `
      <label class="f"><span>Date</span><input type="date" name="date" value="${existing?.entry_date || date}" max="${dayStr()}" required></label>
      <input class="big-input" type="number" name="s" inputmode="numeric" step="1" min="0" placeholder="0" value="${existing?.steps ?? ''}" data-autofocus aria-label="Steps">
      <p class="unit-hint">steps for the whole day · copy the number from your phone's health app</p>
      <div class="quick">${[500, 1000, 2500, 5000].map((d) => `<button type="button" data-add="${d}">+${d.toLocaleString(LOCALE)}</button>`).join('')}</div>`,
    actions: [
      { id: 'save', label: 'Save', cls: 'primary', submit: true },
      ...(existing ? [{ id: 'delete', label: 'Delete entry', cls: 'danger' }] : []),
      { id: 'cancel', label: 'Cancel' },
    ],
    onAction: async (id, f) => {
      if (id === 'delete') {
        await db.deleteSteps(existing.id);
        toast('Steps entry deleted');
        return renderAll();
      }
      const s = parseInt(val(f, 's').replace(/[^\d]/g, ''), 10);
      const d = val(f, 'date');
      if (!d) throw new Error('Pick a date.');
      if (!(s >= 0) || s > 200000) throw new Error('Enter a valid step count.');
      try {
        if (existing && existing.entry_date !== d) await db.moveSteps(existing.id, d, s);
        else await db.saveSteps(d, s);
      } catch (e) { throw friendly(e); }
      toast(`Saved ${s.toLocaleString(LOCALE)} steps`);
      renderAll();
    },
  });
  $$('#sheet [data-add]').forEach((b) =>
    b.addEventListener('click', () => {
      const i = $('#sheet [name=s]');
      i.value = (parseInt(i.value, 10) || 0) + +b.dataset.add;
    })
  );
}

// fast: existing row (active or finished) or null for "add past fast"
function fastSheet(fast = null) {
  const active = fast && !fast.ended_at;
  const nowIso = new Date().toISOString();
  const start = fast?.started_at || new Date(Date.now() - 16 * H).toISOString();
  const end = fast?.ended_at || nowIso;
  openSheet({
    title: active ? 'Edit current fast' : fast ? 'Edit fast' : 'Add past fast',
    body: `
      <label class="f"><span>Started</span><input type="datetime-local" name="start" value="${toLocalInput(start)}" max="${toLocalInput(nowIso)}" required></label>
      ${active ? '' : `<label class="f"><span>Ended</span><input type="datetime-local" name="end" value="${toLocalInput(end)}" max="${toLocalInput(nowIso)}" required></label>`}
      <label class="f"><span>Goal (hours)</span><input type="number" name="goal" inputmode="decimal" min="1" max="168" step="0.5" value="${hoursLabel(fast?.target_hours || S.fastTarget)}"></label>
      <label class="f"><span>Note (optional)</span><input type="text" name="note" maxlength="200" value="${esc(fast?.note || '')}"></label>`,
    actions: [
      { id: 'save', label: 'Save', cls: 'primary', submit: true },
      ...(fast ? [{ id: 'delete', label: active ? 'Discard this fast' : 'Delete fast', cls: 'danger' }] : []),
      { id: 'cancel', label: 'Cancel' },
    ],
    onAction: async (id, f) => {
      if (id === 'delete') {
        await db.deleteFast(fast.id);
        toast(active ? 'Fast discarded' : 'Fast deleted');
        return renderAll();
      }
      const s = val(f, 'start');
      const e = active ? null : val(f, 'end');
      const g = parseFloat(val(f, 'goal'));
      if (!s || (!active && !e)) throw new Error('Fill in the start and end times.');
      if (!(g > 0 && g <= 168)) throw new Error('Goal must be between 1 and 168 hours.');
      const sIso = fromLocalInput(s);
      const eIso = e ? fromLocalInput(e) : null;
      if (new Date(sIso) > new Date()) throw new Error('The start time cannot be in the future.');
      if (eIso && eIso <= sIso) throw new Error('The end time must be after the start time.');
      try {
        if (fast) await db.updateFast(fast.id, { started_at: sIso, ended_at: eIso, target_hours: g, note: val(f, 'note') });
        else await db.addPastFast(sIso, eIso, g, val(f, 'note'));
      } catch (err) { throw friendly(err); }
      toast('Fast saved');
      renderAll();
    },
  });
}

// ---------- navigation ----------
const VIEWS = ['today', 'fast', 'history', 'settings'];
let view = 'today';
function go(v, push = true) {
  if (!VIEWS.includes(v)) v = 'today';
  view = v;
  $$('.view').forEach((s) => (s.hidden = s.dataset.view !== v));
  $$('#tabbar button').forEach((b) => b.classList.toggle('on', b.dataset.go === v));
  if (push && location.hash !== '#' + v) history.replaceState(null, '', '#' + v);
  window.scrollTo(0, 0);
  render();
}
document.addEventListener('click', (e) => {
  const g = e.target.closest('[data-go]');
  if (g) return go(g.dataset.go);
  const a = e.target.closest('[data-action]');
  if (!a) return;
  const act = a.dataset.action;
  if (act === 'log-weight') weightSheet();
  else if (act === 'log-steps') stepsSheet();
  else if (act === 'add-fast') fastSheet(null);
  else if (act === 'export-db') exportDb();
  else if (act === 'export-csv') exportCsv(a.dataset.t);
});
window.addEventListener('hashchange', () => go(location.hash.slice(1), false));

// ---------- TODAY ----------
function renderToday() {
  const today = dayStr();
  $('#today-date').textContent = new Date().toLocaleDateString(LOCALE, { weekday: 'long', day: 'numeric', month: 'long' });

  // weight
  const [lw] = db.latestWeights(1);
  if (lw) {
    $('#today-weight').innerHTML = `${fmtW(lw.weight_kg)}<small>${unit()}</small>`;
    const prev = db.weightOnOrBefore(addDays(lw.entry_date, -7));
    const when = lw.entry_date === today ? 'Today' : fmtDay(lw.entry_date, { day: 'numeric', month: 'short' });
    $('#today-weight-sub').textContent = prev ? `${when} · ${fmtDelta(lw.weight_kg - prev.weight_kg)} in 7d` : when;
  } else {
    $('#today-weight').textContent = '—';
    $('#today-weight-sub').textContent = 'No entries yet';
  }
  const wl = db.listWeights(addDays(today, -29));
  sparkline($('#today-weight-spark'), wl.map((r) => r.weight_kg), getComputedStyle(document.documentElement).getPropertyValue('--weight').trim());

  // steps
  const st = db.stepsOn(today)?.steps || 0;
  const goal = +S.stepGoal || 0;
  $('#today-steps').textContent = fmtInt(st);
  $('#today-steps-sub').textContent = goal ? (st >= goal ? 'Goal reached' : `${fmtInt(goal - st)} to go`) : 'steps today';
  $('#today-steps-bar').style.width = goal ? Math.min(100, (st / goal) * 100) + '%' : '0';

  // last 7 days
  const from = addDays(today, -6);
  const steps7 = db.listSteps(from);
  const avgSteps = steps7.length ? steps7.reduce((a, r) => a + r.steps, 0) / steps7.length : null;
  const w7 = db.listWeights(from);
  const before = db.weightOnOrBefore(addDays(today, -7));
  const base = before || w7[0];
  const wChange = w7.length && base && w7.at(-1).id !== base.id ? w7.at(-1).weight_kg - base.weight_kg : null;
  const f7 = db.listFasts({ fromIso: parseDay(from).toISOString() });
  const avgFast = f7.length ? f7.reduce((a, f) => a + (new Date(f.ended_at) - new Date(f.started_at)), 0) / f7.length : null;
  $('#week-stats').innerHTML = `
    <div><b>${avgSteps === null ? '—' : fmtInt(avgSteps)}</b><span>avg steps</span></div>
    <div><b>${wChange === null ? '—' : fmtDelta(wChange)}</b><span>weight change</span></div>
    <div><b>${f7.length}${avgFast ? ` · ${Math.round(avgFast / H)}h` : ''}</b><span>fasts${avgFast ? ' · avg' : ''}</span></div>`;
  renderTodayFast();
}

function renderTodayFast() {
  const f = db.activeFast();
  const prog = $('#mini-ring-prog');
  const C = 169.65;
  if (f) {
    const el = Date.now() - new Date(f.started_at);
    const target = f.target_hours * H;
    prog.style.strokeDashoffset = C * (1 - Math.min(el / target, 1));
    $('#today-fast-time').textContent = hms(el);
    const goalAt = new Date(new Date(f.started_at).getTime() + target);
    $('#today-fast-sub').textContent = el >= target ? `${hoursLabel(f.target_hours)}h goal reached · tap to end` : `${hoursLabel(f.target_hours)}h goal · ${fmtWhen(goalAt.toISOString())}`;
  } else {
    prog.style.strokeDashoffset = C;
    $('#today-fast-time').textContent = 'Not fasting';
    const [last] = db.listFasts({ limit: 1 });
    $('#today-fast-sub').textContent = last
      ? `Last: ${hm(new Date(last.ended_at) - new Date(last.started_at))} · ended ${fmtWhen(last.ended_at).replace(/^(Today|Yesterday)/, (w) => w.toLowerCase())}`
      : 'Tap to start a fast';
  }
}

// ---------- FAST ----------
const PRESETS = [
  [12, '12:12'], [14, '14:10'], [16, '16:8'], [18, '18:6'], [20, '20:4'], [24, 'OMAD'], [36, ''], [48, ''],
];
let notifiedFor = null;

function renderFast() {
  const f = db.activeFast();
  const target = f ? f.target_hours : +S.fastTarget;
  const isPreset = PRESETS.some(([h]) => h === +target);
  $('#presets').innerHTML =
    PRESETS.map(([h, n]) => `<button type="button" role="radio" aria-checked="${h === +target}" class="${h === +target ? 'on' : ''}" data-h="${h}">${h}h${n ? `<small>${n}</small>` : ''}</button>`).join('') +
    `<button type="button" role="radio" aria-checked="${!isPreset}" class="${!isPreset ? 'on' : ''}" data-h="custom">${isPreset ? 'Custom' : `${hoursLabel(target)}h`}</button>`;

  const btn = $('#fast-toggle');
  btn.textContent = f ? 'End fast' : 'Start fast';
  btn.className = `btn big-btn ${f ? 'end' : 'primary'}`;
  $('#fast-start-box').disabled = !f;

  const list = db.listFasts({ limit: 15 });
  $('#fast-list').innerHTML = list.map(fastRow).join('');
  tickFast();
}

function fastRow(f) {
  const dur = new Date(f.ended_at) - new Date(f.started_at);
  const hit = dur >= f.target_hours * H;
  return `<li><button type="button" data-fast="${f.id}">
    <div class="main"><b>${hm(dur)}</b><span>${esc(fmtWhen(f.started_at))} → ${esc(fmtClock(new Date(f.ended_at)))}${f.note ? ' · ' + esc(f.note) : ''}</span></div>
    <span class="badge ${hit ? '' : 'miss'}">${hit ? 'Goal ' : ''}${hoursLabel(f.target_hours)}h</span></button></li>`;
}

function tickFast() {
  const f = db.activeFast();
  const ring = $('.ring');
  const prog = $('#ring-prog');
  const knob = $('#ring-knob');
  const C = 766.55;
  if (!f) {
    ring.classList.remove('over');
    prog.style.strokeDashoffset = C;
    knob.style.opacity = 0;
    $('#ring-label').textContent = 'Goal';
    $('#ring-time').textContent = hms(S.fastTarget * H);
    $('#ring-sub').textContent = 'Pick a goal, then start';
    $('#fast-state').textContent = 'Ready when you are';
    $('#fast-start').textContent = 'Not started';
    $('#fast-goal').textContent = '—';
    return;
  }
  const start = new Date(f.started_at).getTime();
  const el = Date.now() - start;
  const target = f.target_hours * H;
  const p = Math.min(el / target, 1);
  prog.style.strokeDashoffset = C * (1 - p);
  const a = 2 * Math.PI * p;
  knob.setAttribute('cx', 140 + 122 * Math.cos(a));
  knob.setAttribute('cy', 140 + 122 * Math.sin(a));
  knob.style.opacity = 1;
  const over = el >= target;
  ring.classList.toggle('over', over);
  $('#ring-label').textContent = over ? 'Goal reached' : `${Math.floor(p * 100)}% · elapsed`;
  $('#ring-time').textContent = hms(el);
  $('#ring-sub').textContent = over ? `+${hm(el - target)} past ${hoursLabel(f.target_hours)}h` : `${hm(target - el)} left`;
  $('#fast-state').textContent = over ? 'You did it — end whenever you like' : 'Fasting now';
  $('#fast-start').textContent = fmtWhen(f.started_at);
  $('#fast-goal').textContent = fmtWhen(new Date(start + target).toISOString());
  if (over && notifiedFor !== f.id) {
    if (notifiedFor !== null || el - target < 60000) {
      try { navigator.vibrate?.([200, 100, 200]); } catch {}
      toast(`${hoursLabel(f.target_hours)}h fasting goal reached`);
    }
    notifiedFor = f.id;
  } else if (!over && notifiedFor === f.id) notifiedFor = null;
}

$('#presets').addEventListener('click', async (e) => {
  const b = e.target.closest('button');
  if (!b) return;
  const apply = async (h) => {
    const f = db.activeFast();
    if (f) await db.updateFast(f.id, { ...f, target_hours: h });
    else { await db.setSetting('fastTarget', h); S = db.getSettings(); }
    renderFast();
    renderTodayFast();
  };
  if (b.dataset.h !== 'custom') return apply(+b.dataset.h);
  const cur = db.activeFast()?.target_hours || S.fastTarget;
  openSheet({
    title: 'Custom goal',
    body: `<input class="big-input" type="number" name="h" inputmode="decimal" min="1" max="168" step="0.5" value="${hoursLabel(cur)}" data-autofocus aria-label="Hours"><p class="unit-hint">hours</p>`,
    actions: [{ id: 'ok', label: 'Set goal', cls: 'primary', submit: true }, { id: 'cancel', label: 'Cancel' }],
    onAction: async (id, f) => {
      const h = parseFloat(val(f, 'h').replace(',', '.'));
      if (!(h >= 1 && h <= 168)) throw new Error('Choose between 1 and 168 hours.');
      await apply(h);
    },
  });
});

$('#fast-toggle').addEventListener('click', async () => {
  const f = db.activeFast();
  if (!f) {
    await db.startFast(+S.fastTarget);
    toast(`Fast started · ${hoursLabel(S.fastTarget)}h goal`);
    renderFast();
    renderTodayFast();
    return;
  }
  const el = Date.now() - new Date(f.started_at);
  const ok = await confirmSheet('End fast?', `You've fasted ${hm(el)} of your ${hoursLabel(f.target_hours)}h goal. You can still edit the times afterwards.`, 'End fast', 'end');
  if (!ok) return;
  await db.endFast(f.id);
  toast(`Fast ended · ${hm(el)}`);
  renderFast();
  renderTodayFast();
});
$('#fast-start-box').addEventListener('click', () => { const f = db.activeFast(); if (f) fastSheet(f); });
document.addEventListener('click', (e) => {
  const b = e.target.closest('[data-fast]');
  if (!b) return;
  const id = +b.dataset.fast;
  const f = db.listFasts().find((x) => x.id === id);
  if (f) fastSheet(f);
});

// ---------- HISTORY ----------
let hMetric = 'weight';
let hRange = 30;
const color = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

$('#hist-metric').addEventListener('click', (e) => {
  const b = e.target.closest('button');
  if (!b) return;
  hMetric = b.dataset.m;
  $$('#hist-metric button').forEach((x) => x.classList.toggle('on', x === b));
  renderHistory();
});
$('#hist-range').addEventListener('click', (e) => {
  const b = e.target.closest('button');
  if (!b) return;
  hRange = +b.dataset.r;
  $$('#hist-range button').forEach((x) => x.classList.toggle('on', x === b));
  renderHistory();
});
$('#hist-add').addEventListener('click', () => {
  if (hMetric === 'weight') weightSheet(null, dayStr());
  else if (hMetric === 'steps') stepsSheet(null, dayStr());
  else fastSheet(null);
});
$('#hist-list').addEventListener('click', (e) => {
  const b = e.target.closest('button[data-id]');
  if (!b) return;
  const id = +b.dataset.id;
  if (hMetric === 'weight') weightSheet(db.listWeights().find((r) => r.id === id));
  else if (hMetric === 'steps') stepsSheet(db.listSteps().find((r) => r.id === id));
});

const stat = (v, l) => `<div><b>${v}</b><span>${l}</span></div>`;

// Weekly averages keep long ranges readable.
function weekly(rows, key) {
  const m = new Map();
  for (const r of rows) {
    const d = parseDay(r.entry_date);
    d.setDate(d.getDate() - ((d.getDay() + 6) % 7));
    const k = dayStr(d);
    const g = m.get(k) || { sum: 0, n: 0 };
    g.sum += r[key];
    g.n++;
    m.set(k, g);
  }
  return [...m].map(([date, g]) => ({ date, value: g.sum / g.n }));
}

function renderHistory() {
  const today = dayStr();
  const from = hRange ? addDays(today, -(hRange - 1)) : '0000-00-00';
  const fromT = hRange ? parseDay(from).getTime() : undefined;
  const toT = parseDay(today).getTime();
  const chart = $('#hist-chart');
  const list = $('#hist-list');
  $('#hist-add').textContent = hMetric === 'fasts' ? 'Add past fast' : 'Add entry';

  if (hMetric === 'weight') {
    const rows = db.listWeights(from);
    const vals = rows.map((r) => r.weight_kg);
    $('#hist-stats').innerHTML = rows.length
      ? stat(fmtW(vals.at(-1)), `latest ${unit()}`) + stat(rows.length > 1 ? fmtDelta(vals.at(-1) - vals[0]) : '—', 'change') + stat(fmtW(Math.min(...vals)), 'lowest') + stat(fmtW(Math.max(...vals)), 'highest')
      : '';
    lineChart(chart, rows.map((r) => ({ date: r.entry_date, value: toDisplay(r.weight_kg), label: `${fmtW(r.weight_kg)} ${unit()}` })), {
      color: color('--weight'), fmt: (v) => (Math.abs(v) >= 100 ? v.toFixed(0) : v.toFixed(1)), from: fromT, to: toT,
    });
    $('#hist-list-title').textContent = `${rows.length} weigh-in${rows.length === 1 ? '' : 's'}`;
    list.innerHTML = rows
      .map((r, i) => {
        const prev = rows[i - 1];
        const d = prev ? fmtDelta(r.weight_kg - prev.weight_kg) : '';
        return `<li><button type="button" data-id="${r.id}"><div class="main"><b>${fmtDay(r.entry_date)}</b><span>${d}${r.note ? (d ? ' · ' : '') + esc(r.note) : ''}</span></div><span class="val">${fmtW(r.weight_kg)} ${unit()}</span></button></li>`;
      })
      .reverse()
      .join('');
  } else if (hMetric === 'steps') {
    const rows = db.listSteps(from);
    const goal = +S.stepGoal || 0;
    const total = rows.reduce((a, r) => a + r.steps, 0);
    $('#hist-stats').innerHTML = rows.length
      ? stat(fmtInt(total / rows.length), 'avg / day') + stat(fmtInt(Math.max(...rows.map((r) => r.steps))), 'best day') + stat(goal ? `${rows.filter((r) => r.steps >= goal).length}/${rows.length}` : '—', 'days at goal') + stat(total >= 1e6 ? (total / 1e6).toFixed(1) + 'M' : fmtInt(total), 'total')
      : '';
    const firstT = rows.length ? parseDay(rows[0].entry_date).getTime() : toT;
    const span = (toT - (fromT ?? firstT)) / 864e5;
    if (span > 100) {
      const w = weekly(rows, 'steps');
      barChart(chart, w.map((x) => ({ ...x, label: `${fmtInt(x.value)} avg/day · week` })), {
        color: color('--steps'), goal, step: 7, fmt: (v) => (v >= 1000 ? v / 1000 + 'k' : v), from: w[0] && parseDay(w[0].date).getTime(), to: w.at(-1) && parseDay(w.at(-1).date).getTime(),
      });
    } else {
      barChart(chart, rows.map((r) => ({ date: r.entry_date, value: r.steps, label: `${fmtInt(r.steps)} steps` })), {
        color: color('--steps'), goal, fmt: (v) => (v >= 1000 ? v / 1000 + 'k' : v), from: fromT, to: toT,
      });
    }
    $('#hist-list-title').textContent = `${rows.length} day${rows.length === 1 ? '' : 's'} logged`;
    list.innerHTML = rows
      .map((r) => `<li><button type="button" data-id="${r.id}"><div class="main"><b>${fmtDay(r.entry_date)}</b><span>${goal ? (r.steps >= goal ? 'Goal reached' : `${Math.round((r.steps / goal) * 100)}% of goal`) : ''}</span></div><span class="val">${fmtInt(r.steps)}</span></button></li>`)
      .reverse()
      .join('');
  } else {
    const rows = db.listFasts({ fromIso: hRange ? parseDay(from).toISOString() : '0000' });
    const durs = rows.map((f) => new Date(f.ended_at) - new Date(f.started_at));
    const hits = rows.filter((f, i) => durs[i] >= f.target_hours * H).length;
    $('#hist-stats').innerHTML = rows.length
      ? stat(rows.length, 'fasts') + stat((durs.reduce((a, b) => a + b, 0) / rows.length / H).toFixed(1) + 'h', 'average') + stat((Math.max(...durs) / H).toFixed(1) + 'h', 'longest') + stat(Math.round((hits / rows.length) * 100) + '%', 'hit goal')
      : '';
    // longest fast per start day
    const byDay = new Map();
    rows.forEach((f, i) => {
      const d = dayStr(new Date(f.started_at));
      if (!byDay.has(d) || byDay.get(d) < durs[i]) byDay.set(d, durs[i]);
    });
    const data = [...byDay].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([date, ms]) => ({ date, value: ms / H, label: hm(ms) }));
    barChart(chart, data, { color: color('--fast'), goal: +S.fastTarget, fmt: (v) => v + 'h', from: fromT ?? (data[0] && parseDay(data[0].date).getTime()), to: toT });
    $('#hist-list-title').textContent = `${rows.length} fast${rows.length === 1 ? '' : 's'}`;
    list.innerHTML = rows.map(fastRow).join('');
  }
  if (!list.innerHTML) list.innerHTML = '';
}

// ---------- SETTINGS ----------
function renderSettings() {
  $$('#set-unit button').forEach((b) => b.classList.toggle('on', b.dataset.u === S.unit));
  $('#set-stepgoal').value = S.stepGoal;
  $('#set-fast').value = hoursLabel(S.fastTarget);
  renderDbInfo();
}
async function renderDbInfo() {
  const s = db.stats();
  let persisted = 'unknown';
  try { persisted = (await navigator.storage?.persisted?.()) ? 'yes' : 'not guaranteed'; } catch {}
  const last = S.lastExport ? new Date(S.lastExport) : null;
  const days = last ? Math.floor((Date.now() - last) / 864e5) : null;
  $('#db-info').innerHTML = `
    <dt>Weigh-ins</dt><dd>${s.counts.weight_entries}</dd>
    <dt>Step days</dt><dd>${s.counts.step_entries}</dd>
    <dt>Fasts</dt><dd>${s.counts.fasts}</dd>
    <dt>File size</dt><dd>${(s.bytes / 1024).toFixed(0)} KB</dd>
    <dt>Schema version</dt><dd>v${s.version}</dd>
    <dt>Protected storage</dt><dd>${persisted}</dd>
    <dt>Last export</dt><dd>${last ? (days === 0 ? 'today' : `${days} day${days === 1 ? '' : 's'} ago`) : 'never'}</dd>`;
}
$('#set-unit').addEventListener('click', async (e) => {
  const b = e.target.closest('button');
  if (!b) return;
  await db.setSetting('unit', b.dataset.u);
  S = db.getSettings();
  renderAll();
});
$('#set-stepgoal').addEventListener('change', async (e) => {
  const v = Math.max(0, parseInt(e.target.value, 10) || 0);
  await db.setSetting('stepGoal', v);
  S = db.getSettings();
  toast('Step goal saved');
  renderAll();
});
$('#set-fast').addEventListener('change', async (e) => {
  const v = parseFloat(e.target.value);
  if (!(v >= 1 && v <= 168)) { e.target.value = hoursLabel(S.fastTarget); return toast('Goal must be 1–168 hours'); }
  await db.setSetting('fastTarget', v);
  S = db.getSettings();
  toast('Default goal saved');
  renderAll();
});

async function deliverFile(blob, name) {
  const file = new File([blob], name, { type: blob.type });
  if (navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file], title: name });
      return true;
    } catch (e) {
      if (e.name === 'AbortError') return false;
    }
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  return true;
}
async function exportDb() {
  const blob = new Blob([db.exportBytes()], { type: 'application/x-sqlite3' });
  if (await deliverFile(blob, `daily-tracker-${dayStr()}.sqlite`)) {
    await db.setSetting('lastExport', new Date().toISOString());
    S = db.getSettings();
    renderDbInfo();
  }
}
function exportCsv(table) {
  const blob = new Blob([db.tableCsv(table)], { type: 'text/csv' });
  deliverFile(blob, `${table}-${dayStr()}.csv`);
}
$('#import-file').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  e.target.value = '';
  if (!file) return;
  const ok = await confirmSheet('Replace all data?', `Everything in the app will be replaced with the contents of "${file.name}". Your current data is kept as a hidden backup on this phone.`, 'Replace data', 'end');
  if (!ok) return;
  try {
    await db.importBytes(await file.arrayBuffer());
    S = db.getSettings();
    toast('Database restored');
    renderAll();
  } catch (err) {
    toast(err.message);
  }
});

// ---------- render loop ----------
function render() {
  if (view === 'today') renderToday();
  else if (view === 'fast') renderFast();
  else if (view === 'history') renderHistory();
  else renderSettings();
}
function renderAll() {
  S = db.getSettings();
  render();
}
setInterval(() => {
  if (document.hidden) return;
  if (view === 'fast') tickFast();
  else if (view === 'today') renderTodayFast();
}, 1000);
document.addEventListener('visibilitychange', () => !document.hidden && render());
let rz;
window.addEventListener('resize', () => { clearTimeout(rz); rz = setTimeout(() => view === 'history' && renderHistory(), 150); });
window.addEventListener('db-save-error', () => toast('Could not save to phone storage. Export a backup now.'));

// ---------- boot ----------
(async () => {
  try {
    await db.openDb();
    S = db.getSettings();
    $('#boot').remove();
    go(location.hash.slice(1) || 'today', false);
  } catch (e) {
    console.error(e);
    const b = $('#boot');
    b.classList.add('err');
    b.innerHTML = `<p>Could not open the database.<br>${esc(e.message)}</p>`;
  }
  if ('serviceWorker' in navigator && location.protocol !== 'file:') {
    navigator.serviceWorker.register('sw.js').catch((e) => console.warn('SW registration failed', e));
  }
})();
