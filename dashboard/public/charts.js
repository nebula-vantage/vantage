// Small SVG charts with no library: columns (stacked, with negatives below the line, and an
// optional line over them), a sparkline, and labelled bars. Each redraws at its box's width.

const NS = "http://www.w3.org/2000/svg";
/** @type {Record<string, string>} */
const ENTITIES = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" };
/** @param {unknown} s */
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ENTITIES[c]);

/** Round tick steps (1, 2, 5 × 10ⁿ) covering min to max in about four steps. @param {number} min @param {number} max */
function ticks(min, max, count = 4, integers = false) {
  if (max === min) max = min + 1;
  const raw = (max - min) / count;
  const power = 10 ** Math.floor(Math.log10(raw));
  // 10 × power is always at least raw, so find() finds a step.
  let step = /** @type {number} */ ([1, 2, 5, 10].map((m) => m * power).find((s) => s >= raw));
  if (integers) step = Math.max(1, Math.round(step));
  const out = [];
  for (let v = Math.floor(min / step) * step; v <= max + step * 1e-9; v += step) out.push(+v.toFixed(10));
  if (out[out.length - 1] < max) out.push(out[out.length - 1] + step);
  return out;
}

/**
 * @typedef {{ labels: string[], tips?: string[], series: { name: string, color: string, values: (number|null)[] }[],
 *   stacked?: boolean, line?: { name: string, color: string, values: number[] }, yFormat?: (v: number) => string,
 *   yMax?: number, valueLabels?: (v: number) => string, height?: number }} ColumnOptions
 */
/** @typedef {HTMLElement & { _observer?: ResizeObserver, _width?: number }} ChartBox  It keeps its observer and width. */

/**
 * Columns, one group per label.
 * @param {ChartBox} box
 * @param {ColumnOptions} options
 */
export function columns(box, options) {
  const draw = () => drawColumns(box, options);
  draw();
  if (!box._observer) {
    box._observer = new ResizeObserver(() => {
      if (box.clientWidth !== box._width) draw();
    });
    box._observer.observe(box);
  }
}

/** @param {ChartBox} box @param {ColumnOptions} options */
function drawColumns(box, { labels, tips, series, stacked = false, line, yFormat = String, yMax, valueLabels, height = 184 }) {
  box._width = box.clientWidth;
  const width = Math.max(box.clientWidth, 240);
  const n = labels.length;
  let lo = 0;
  let hi = 0;
  for (let i = 0; i < n; i++) {
    let up = 0;
    let down = 0;
    for (const s of series) {
      const v = s.values[i] ?? 0;
      if (stacked) v >= 0 ? (up += v) : (down += v);
      else { up = Math.max(up, v); down = Math.min(down, v); }
    }
    hi = Math.max(hi, up, line ? (line.values[i] ?? 0) : 0);
    lo = Math.min(lo, down);
  }
  // Counts of people get whole-number ticks: no 0.5 of a person.
  /** @param {number | null} v */
  const whole = (v) => v == null || Number.isInteger(v);
  const integers = series.every((s) => s.values.every(whole)) && (!line || line.values.every(whole));
  const scale = ticks(lo, yMax ?? Math.max(hi, 1), 4, integers && yMax == null);
  const top = scale[scale.length - 1];
  const bottom = Math.min(scale[0], 0);
  const labelWidth = Math.max(...scale.map((t) => yFormat(t).length)) * 7 + 10;
  const pad = { l: labelWidth, r: 6, t: valueLabels ? 18 : 8, b: 24 };
  const plotW = width - pad.l - pad.r;
  const plotH = height - pad.t - pad.b;
  /** @param {number} v */
  const y = (v) => pad.t + ((top - v) / (top - bottom)) * plotH;
  const slot = plotW / Math.max(1, n);
  const groupWidth = Math.min(72, slot - Math.min(8, slot * 0.22));
  const barW = groupWidth / (stacked ? 1 : series.length);
  /** @type {string[]} */
  const parts = [];
  for (const t of scale) {
    parts.push(`<line class="${t === 0 ? "zero" : "grid-line"}" x1="${pad.l}" x2="${width - pad.r}" y1="${y(t)}" y2="${y(t)}"/>`);
    parts.push(`<text class="axis" x="${pad.l - 8}" y="${y(t) + 4}" text-anchor="end">${esc(yFormat(t))}</text>`);
  }
  // Show as many x labels as fit: always the last, and none crowding it.
  const every = Math.max(1, Math.ceil((n * 64) / plotW));
  for (let i = 0; i < n; i++) {
    const cx = pad.l + slot * (i + 0.5);
    let up = 0;
    let down = 0;
    series.forEach((s, k) => {
      const v = s.values[i];
      if (v == null || v === 0) return;
      let y0;
      let y1;
      let x = cx - barW / 2;
      if (stacked) {
        if (v > 0) { y0 = y(up + v); y1 = y(up); up += v; } else { y0 = y(down); y1 = y(down + v); down += v; }
      } else {
        x = cx - (barW * series.length) / 2 + k * barW;
        y0 = y(Math.max(v, 0));
        y1 = y(Math.min(v, 0));
      }
      parts.push(`<rect x="${x}" y="${y0}" width="${barW}" height="${Math.max(1, y1 - y0)}" fill="${s.color}"/>`);
      if (valueLabels && !stacked) parts.push(`<text class="value-label" x="${x + barW / 2}" y="${y0 - 5}" text-anchor="middle">${esc(valueLabels(v))}</text>`);
    });
    if ((i % every === 0 && n - 1 - i >= every) || i === n - 1) {
      // Keep the edge dates inside the plot on narrow screens and long time windows.
      const halfLabel = labels[i].length * 3.25;
      const labelX = Math.max(pad.l + halfLabel, Math.min(cx, width - pad.r - halfLabel));
      parts.push(`<text class="axis" x="${labelX}" y="${height - 6}" text-anchor="middle">${esc(labels[i])}</text>`);
    }
    parts.push(`<rect class="hit" data-i="${i}" x="${pad.l + slot * i}" y="${pad.t}" width="${slot}" height="${plotH}"/>`);
  }
  if (line) {
    const points = line.values.map((v, i) => `${pad.l + slot * (i + 0.5)},${y(v ?? 0)}`).join(" ");
    parts.push(`<polyline points="${points}" fill="none" stroke="${line.color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" pointer-events="none"/>`);
  }
  box.innerHTML = `<svg viewBox="0 0 ${width} ${height}" height="${height}" role="img">${parts.join("")}</svg>`;
  const svg = /** @type {SVGSVGElement} */ (box.firstElementChild);
  // Targets inside the drawing are its SVG elements.
  svg.addEventListener("pointermove", (e) => tip(/** @type {SVGElement} */ (e.target)));
  svg.addEventListener("click", (e) => tip(/** @type {SVGElement} */ (e.target)));
  svg.addEventListener("pointerleave", () => hide());
  function hide() {
    box.querySelector(".tooltip")?.remove();
    box.querySelectorAll(".hit.on").forEach((r) => r.classList.remove("on"));
  }
  /** @param {SVGElement} target */
  function tip(target) {
    if (!target.classList?.contains("hit")) return;
    const i = Number(target.dataset.i);
    hide();
    target.classList.add("on");
    const rows = series
      .filter((s) => s.values[i] != null)
      .map((s) => `<div><span class="key" style="--c:${s.color}"></span>${esc(s.name)} <b>${esc((valueLabels ?? yFormat)(Math.abs(/** @type {number} */ (s.values[i]))))}</b></div>`);
    if (line) rows.push(`<div><span class="key" style="--c:${line.color}"></span>${esc(line.name)} <b>${esc(yFormat(line.values[i] ?? 0))}</b></div>`);
    const el = document.createElement("div");
    el.className = "tooltip";
    el.innerHTML = `<strong>${esc(tips?.[i] ?? labels[i])}</strong>${rows.join("") || "<div>No data</div>"}`;
    box.appendChild(el);
    const cx = ((pad.l + slot * (i + 0.5)) / width) * box.clientWidth;
    const left = Math.min(Math.max(cx - el.offsetWidth / 2, 0), box.clientWidth - el.offsetWidth);
    el.style.left = `${left}px`;
    el.style.top = `${Math.max(0, (pad.t / height) * box.clientHeight - el.offsetHeight - 4)}px`;
  }
}

/** The legend under a chart. @param {{ name: string, color: string }[]} items */
export const legend = (items) =>
  `<div class="legend">${items.map((s) => `<span style="--c:${s.color}">${esc(s.name)}</span>`).join("")}</div>`;

/** Weekly activity in miniature, with a small baseline mark for quiet weeks. @param {number[]} values */
export function sparkline(values, color = "var(--new)", w = 76, h = 24) {
  const max = Math.max(1, ...values);
  const slot = w / Math.max(1, values.length);
  const gap = Math.min(2, slot * 0.25);
  const marks = values.map((v, i) => {
    const height = v ? Math.max(1, v / max * h) : 1;
    return `<rect x="${i * slot + gap / 2}" y="${h - height}" width="${slot - gap}" height="${height}" fill="${v ? color : "var(--hairline)"}"/>`;
  });
  return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" aria-hidden="true">${marks.join("")}</svg>`;
}

/**
 * Labelled bars, each as wide as its share of `of` (or of the largest).
 * @param {{ name: string, people: number }[]} rows
 * @param {number} [of]
 */
export function bars(rows, of) {
  const top = of || Math.max(1, ...rows.map((r) => r.people));
  return `<ul class="bars">${rows
    .map((r) => {
      const width = Math.max(r.people ? 2 : 0, (r.people / top) * 100);
      const value = of ? `${r.people} (${Math.round((r.people / of) * 100)}%)` : r.people;
      return `<li><div class="row"><span>${esc(r.name)}</span><span>${value}</span></div><div class="track"><div class="fill" style="width:${width}%"></div></div></li>`;
    })
    .join("")}</ul>`;
}

export { esc, NS };
