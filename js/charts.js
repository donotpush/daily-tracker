// Small dependency-free SVG charts: a line chart (weight) and a bar chart (steps,
// fasts). Both redraw at the element's real width and show a tooltip on touch.

// The UI text is English, so dates and numbers use an English locale too
// (the phone's own English variant if it has one, otherwise en-GB: 24h clock, day-month).
export const LOCALE = (navigator.language || '').toLowerCase().startsWith('en') ? navigator.language : 'en-GB';

const NS = 'http://www.w3.org/2000/svg';
const el = (tag, attrs = {}, text) => {
  const n = document.createElementNS(NS, tag);
  for (const k in attrs) n.setAttribute(k, attrs[k]);
  if (text !== undefined) n.textContent = text;
  return n;
};
const DAY = 86400000;
const parseDay = (s) => {
  const [y, m, d] = s.split('-').map(Number);
  return new Date(y, m - 1, d).getTime();
};

function niceTicks(min, max, count = 4) {
  if (min === max) { min -= 1; max += 1; }
  const span = max - min;
  const step0 = span / count;
  const mag = 10 ** Math.floor(Math.log10(step0));
  const step = [1, 2, 2.5, 5, 10].map((m) => m * mag).find((s) => s >= step0);
  const lo = Math.floor(min / step) * step;
  const hi = Math.ceil(max / step) * step;
  const ticks = [];
  for (let v = lo; v <= hi + step / 2; v += step) ticks.push(+v.toFixed(6));
  return ticks;
}

const shortDate = (t) => new Date(t).toLocaleDateString(LOCALE, { day: 'numeric', month: 'short' });

function frame(container, height) {
  container.innerHTML = '';
  const w = Math.max(container.clientWidth, 260);
  const svg = el('svg', { width: w, height, viewBox: `0 0 ${w} ${height}`, class: 'chart-svg', role: 'img' });
  const tip = document.createElement('div');
  tip.className = 'chart-tip';
  tip.hidden = true;
  container.append(svg, tip);
  return { svg, tip, w };
}

function axes(svg, { w, h, pad, ticks, y, fmt }) {
  const g = el('g', { class: 'axis' });
  for (const t of ticks) {
    const yy = y(t);
    g.append(el('line', { x1: pad.l, x2: w - pad.r, y1: yy, y2: yy, class: 'grid' }));
    g.append(el('text', { x: pad.l - 8, y: yy + 4, 'text-anchor': 'end' }, fmt(t)));
  }
  svg.append(g);
}

function xLabels(svg, { x, t0, t1, h, pad }) {
  const g = el('g', { class: 'axis' });
  const span = t1 - t0;
  const n = 3;
  for (let i = 0; i < n; i++) {
    const t = t0 + (span * i) / (n - 1);
    const anchor = i === 0 ? 'start' : i === n - 1 ? 'end' : 'middle';
    g.append(el('text', { x: x(t), y: h - 6, 'text-anchor': anchor }, shortDate(t)));
  }
  svg.append(g);
}

function attachTip(svg, tip, points, render) {
  const cross = el('line', { class: 'cross', y1: 0, y2: svg.getAttribute('height'), visibility: 'hidden' });
  svg.insertBefore(cross, svg.firstChild);
  const show = (ev) => {
    const r = svg.getBoundingClientRect();
    const px = ev.clientX - r.left;
    let best = null, bd = Infinity;
    for (const p of points) {
      const d = Math.abs(p.cx - px);
      if (d < bd) { bd = d; best = p; }
    }
    if (!best) return;
    cross.setAttribute('x1', best.cx);
    cross.setAttribute('x2', best.cx);
    cross.setAttribute('visibility', 'visible');
    tip.innerHTML = render(best);
    tip.hidden = false;
    const tw = tip.offsetWidth;
    tip.style.left = Math.min(Math.max(best.cx - tw / 2, 0), r.width - tw) + 'px';
    tip.style.top = Math.max(best.cy - 54, 0) + 'px';
    svg.querySelectorAll('.hot').forEach((n) => n.classList.remove('hot'));
    best.node?.classList.add('hot');
  };
  const hide = () => {
    tip.hidden = true;
    cross.setAttribute('visibility', 'hidden');
    svg.querySelectorAll('.hot').forEach((n) => n.classList.remove('hot'));
  };
  svg.addEventListener('pointerdown', show);
  svg.addEventListener('pointermove', show);
  svg.addEventListener('pointerleave', hide);
}

// data: [{date:'YYYY-MM-DD', value:Number, label:String}]
export function lineChart(container, data, { color, fmt = String, height = 200, from, to } = {}) {
  const { svg, tip, w } = frame(container, height);
  if (!data.length) return empty(container);
  const pad = { l: 44, r: 12, t: 14, b: 26 };
  const ts = data.map((d) => parseDay(d.date));
  const t0 = from ?? Math.min(...ts);
  const t1 = Math.max(to ?? Math.max(...ts), t0 + DAY);
  const vals = data.map((d) => d.value);
  const ticks = niceTicks(Math.min(...vals), Math.max(...vals));
  const x = (t) => pad.l + ((t - t0) / (t1 - t0)) * (w - pad.l - pad.r);
  const y = (v) => pad.t + (1 - (v - ticks[0]) / (ticks.at(-1) - ticks[0])) * (height - pad.t - pad.b);
  axes(svg, { w, h: height, pad, ticks, y, fmt });
  xLabels(svg, { x, t0, t1, h: height, pad });
  const pts = data.map((d, i) => ({ ...d, cx: x(ts[i]), cy: y(d.value) }));
  const path = pts.map((p, i) => `${i ? 'L' : 'M'}${p.cx.toFixed(1)},${p.cy.toFixed(1)}`).join('');
  const area = `${path}L${pts.at(-1).cx},${height - pad.b}L${pts[0].cx},${height - pad.b}Z`;
  svg.append(el('path', { d: area, fill: color, opacity: 0.1 }));
  svg.append(el('path', { d: path, fill: 'none', stroke: color, 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' }));
  const showDots = pts.length <= 45;
  for (const p of pts) {
    p.node = el('circle', { cx: p.cx, cy: p.cy, r: showDots ? 4 : 0, fill: color, class: 'dot' });
    svg.append(p.node);
  }
  const last = pts.at(-1);
  svg.append(el('circle', { cx: last.cx, cy: last.cy, r: 5, fill: color, class: 'ring' }));
  attachTip(svg, tip, pts, (p) => `<b>${p.label}</b><span>${shortDate(parseDay(p.date))}</span>`);
}

// data: [{date, value, label}] one bar per day; goal draws a dashed line.
export function barChart(container, data, { color, fmt = String, height = 200, goal, from, to, step = 1 } = {}) {
  const { svg, tip, w } = frame(container, height);
  if (!data.length) return empty(container);
  const pad = { l: 44, r: 12, t: 14, b: 26 };
  const ts = data.map((d) => parseDay(d.date));
  const t0 = from ?? Math.min(...ts);
  const t1 = to ?? Math.max(...ts);
  const days = Math.round((t1 - t0) / (DAY * step)) + 1;
  const slot = (w - pad.l - pad.r) / days;
  const bw = Math.max(Math.min(slot - 2, 28), 1);
  const max = Math.max(...data.map((d) => d.value), goal || 0);
  const ticks = niceTicks(0, max);
  const x = (t) => pad.l + Math.round((t - t0) / (DAY * step)) * slot + slot / 2;
  const y = (v) => pad.t + (1 - v / ticks.at(-1)) * (height - pad.t - pad.b);
  axes(svg, { w, h: height, pad, ticks, y, fmt });
  xLabels(svg, { x, t0, t1, h: height, pad });
  const base = y(0);
  const r = Math.min(4, bw / 2);
  const pts = data.map((d, i) => {
    const cx = x(ts[i]);
    const top = Math.min(y(d.value), base - 1);
    const left = cx - bw / 2;
    // rounded top corners, square base
    const dPath = `M${left},${base}V${top + r}Q${left},${top} ${left + r},${top}H${left + bw - r}Q${left + bw},${top} ${left + bw},${top + r}V${base}Z`;
    const node = el('path', { d: dPath, fill: color, class: 'bar' + (goal && d.value < goal ? ' under' : '') });
    svg.append(node);
    return { ...d, cx, cy: top, node };
  });
  if (goal) {
    const gy = y(goal);
    svg.append(el('line', { x1: pad.l, x2: w - pad.r, y1: gy, y2: gy, class: 'goal' }));
    svg.append(el('text', { x: w - pad.r, y: gy - 5, 'text-anchor': 'end', class: 'goal-label' }, 'Goal'));
  }
  attachTip(svg, tip, pts, (p) => `<b>${p.label}</b><span>${shortDate(parseDay(p.date))}</span>`);
}

function empty(container) {
  container.innerHTML = '<p class="chart-empty">Nothing logged in this range yet.</p>';
}

// Tiny trend line for cards (no axes, no interaction).
export function sparkline(container, values, color) {
  container.innerHTML = '';
  if (values.length < 2) return;
  const w = container.clientWidth || 120, h = container.clientHeight || 36;
  const min = Math.min(...values), max = Math.max(...values);
  const span = max - min || 1;
  const pts = values.map((v, i) => [(i / (values.length - 1)) * (w - 4) + 2, h - 3 - ((v - min) / span) * (h - 6)]);
  const svg = el('svg', { width: w, height: h, viewBox: `0 0 ${w} ${h}`, 'aria-hidden': 'true' });
  svg.append(el('path', { d: pts.map((p, i) => `${i ? 'L' : 'M'}${p[0].toFixed(1)},${p[1].toFixed(1)}`).join(''), fill: 'none', stroke: color, 'stroke-width': 2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }));
  container.append(svg);
}
