// Draws the Cinegraph logo directions from glyphs.json; writes svg/*.svg and logos.js (read by index.html).
//   node mockups/brand/build.mjs
// Rule, as with razrfly's Cut: the idea lives in the letters, never as an icon parked beside them.
// Ink is currentColor; the one accent is .accent (cg.amber), so each logo works on light and on dark.
import fs from 'node:fs';

const here = new URL('.', import.meta.url).pathname;
const G = JSON.parse(fs.readFileSync(here + 'glyphs.json', 'utf8'));
const f = (n) => +(+n).toFixed(2);
const INK = '#0b0d0e'; // mist-950, approx
const PAPER = '#f1f3f3'; // mist-100, approx
const ACCENT = { light: '#a36a1d', dark: '#e0a458' }; // cg.amber, and a lighter amber for dark grounds

// ---------- type ----------
// Sets a word; s = px per font unit. Returns glyphs placed on a baseline at y = 0 with scaled bounds.
function set(word, face, { s, tracking = 0 }) {
  const font = G[word][face];
  const glyphs = font.glyphs.map((g, i) => {
    const x = (g.x + i * tracking * font.upm) * s;
    const parts = g.contours.map((c) => ({ d: c.d, b: [x + c.bounds[0] * s, c.bounds[1] * s, x + c.bounds[2] * s, c.bounds[3] * s] }));
    return { char: g.char, x, s, d: g.contours.map((c) => c.d).join(''), parts, b: union(parts.map((p) => p.b)) };
  });
  return { glyphs, b: union(glyphs.map((g) => g.b)), font };
}
const union = (bs) => bs.reduce((a, b) => [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[2], b[2]), Math.max(a[3], b[3])], [1e9, 1e9, -1e9, -1e9]);
const at = (g, dy = 0, d = g.d, extra = '') => `<path${extra} transform="translate(${f(g.x)} ${f(dy)}) scale(${f(g.s * 1e5) / 1e5})" d="${d}"/>`;
const topPart = (g) => g.parts.reduce((a, b) => (b.b[1] < a.b[1] ? b : a)); // the dot of an i
const box = (b, pad = 0) => `${f(b[0] - pad)} ${f(b[1] - pad)} ${f(b[2] - b[0] + 2 * pad)} ${f(b[3] - b[1] + 2 * pad)}`;
const polar = (cx, cy, r, deg) => [cx + r * Math.cos((deg * Math.PI) / 180), cy + r * Math.sin((deg * Math.PI) / 180)];

// smooth curve through points (Catmull-Rom as cubic Béziers)
function curve(p) {
  let d = `M${f(p[0][0])} ${f(p[0][1])}`;
  for (let i = 0; i < p.length - 1; i++) {
    const p0 = p[i - 1] ?? p[i], p1 = p[i], p2 = p[i + 1], p3 = p[i + 2] ?? p2;
    const c1 = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6];
    const c2 = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6];
    d += ` C${f(c1[0])} ${f(c1[1])} ${f(c2[0])} ${f(c2[1])} ${f(p2[0])} ${f(p2[1])}`;
  }
  return d;
}

// =====================================================================================
// 1 · Letterbox: the word in a widescreen frame. Where letters run into the black bars
// (the h's ascender, the i's dot, the g and p's tails) they carry on in negative, and
// the dot of the i is the one light in the bar.
// =====================================================================================
function letterbox(uid, word = 'cinegraph', face = 'display-900', crop = null) {
  const s = 100 / G[word][face].xHeight; // x-height = 100, baseline at y = 100
  const w = set(word, face, { s, tracking: -0.035 });
  const glyphs = crop ? w.glyphs.filter((g, i) => crop.includes(i)) : w.glyphs;
  const shift = glyphs[0].b[0];
  glyphs.forEach((g) => { g.x -= shift; g.b[0] -= shift; g.b[2] -= shift; g.parts.forEach((p) => { p.b[0] -= shift; p.b[2] -= shift; }); });
  const b = union(glyphs.map((g) => g.b));
  const pad = crop ? 16 : 26;
  const W = b[2] - b[0] + 2 * pad;
  const band = [-14, 116]; // the picture: x-height and a little air
  const mid = (band[0] + band[1]) / 2;
  const reach = Math.max(mid - (b[1] + 100), b[3] + 100 - mid) + 12; // bars just hold the ascenders and tails
  const H = crop ? Math.max(W, 2 * reach) : 2 * reach;
  const top = mid - H / 2, bottom = mid + H / 2;
  const x0 = b[0] - pad;
  const dotted = glyphs.find((g) => g.char === 'i');
  const words = glyphs.map((g) => at(g, 100, g.char === 'i' ? g.parts.filter((p) => p !== topPart(g)).map((p) => p.d).join('') : g.d)).join('');
  const dot = dotted ? at(dotted, 100, topPart(dotted).d, ' class="accent"') : '';
  const art = `<defs><clipPath id="${uid}-band"><rect x="${f(x0)}" y="${band[0]}" width="${f(W)}" height="${band[1] - band[0]}"/></clipPath><mask id="${uid}-bars" maskUnits="userSpaceOnUse" x="${f(x0)}" y="${f(top)}" width="${f(W)}" height="${f(H)}"><rect x="${f(x0)}" y="${f(top)}" width="${f(W)}" height="${f(H)}" fill="#fff"/><g fill="#000">${words}${dot.replace(' class="accent"', '')}</g></mask></defs><g mask="url(#${uid}-bars)" fill="currentColor"><rect x="${f(x0)}" y="${f(top)}" width="${f(W)}" height="${f(band[0] - top)}"/><rect x="${f(x0)}" y="${band[1]}" width="${f(W)}" height="${f(bottom - band[1])}"/></g><g clip-path="url(#${uid}-band)" fill="currentColor">${words}</g>${dot}`;
  return { viewBox: `${f(x0)} ${f(top)} ${f(W)} ${f(H)}`, art };
}

// =====================================================================================
// 2 · Negative: the name read as its two halves. "cine" is a strip of film, the letters
// in negative with sprocket holes running above and below; "graph" is printed in ink
// beside it. The dot of the i sits in the row of holes, lit amber: the frame being projected.
// =====================================================================================
function negative(uid, word = 'cinegraph', face = 'display-800', mark = false) {
  const s = 100 / G[word][face].xHeight; // x-height = 100, baseline at y = 100
  const w = set(word, face, { s, tracking: -0.025 });
  const film = mark ? w.glyphs.slice(0, 1) : w.glyphs.slice(0, 4); // c i n e
  const print = mark ? [] : w.glyphs.slice(4); // g r a p h
  const tops = w.glyphs.map((g) => g.b[1]), bots = w.glyphs.map((g) => g.b[3]);
  const y0 = 100 + Math.min(...tops) - 12, y1 = 100 + Math.max(...bots) + 12; // ascender to descender, with room
  const padL = 30, padR = mark ? 30 : 22;
  const x0 = film[0].b[0] - padL, x1 = film.at(-1).b[2] + padR;
  const hole = 11, pitch = 24.5;
  const i = film.find((g) => g.char === 'i'), dot = i && topPart(i);
  // the top row runs level with the dot of the i, which takes the place of the holes it covers
  const rowY = dot ? 100 + (dot.b[1] + dot.b[3]) / 2 - hole / 2 : y0 + 12;
  const inset = rowY - y0;
  const n = Math.floor((x1 - x0 - 8) / pitch);
  const hx0 = x0 + (x1 - x0 - (n - 1) * pitch) / 2 - hole / 2;
  const holes = [];
  for (let k = 0; k < n; k++) for (const y of [rowY, y1 - inset - hole]) {
    const x = hx0 + k * pitch;
    if (dot && y === rowY && x + hole > dot.b[0] - 7 && x < dot.b[2] + 7) continue;
    holes.push({ x, y, lit: !dot && k === n - 1 && y === rowY });
  }
  const rect = (h, extra = '') => `<rect${extra} x="${f(h.x)}" y="${f(h.y)}" width="${hole}" height="${hole}" rx="2.2"/>`;
  const filmLetters = film.map((g) => at(g, 100, g === i ? g.parts.filter((p) => p !== dot).map((p) => p.d).join('') : g.d)).join('');
  const lamp = dot ? at(i, 100, dot.d, ' class="accent"') : '';
  const printLetters = print.map((g) => at(g, 100)).join('');
  const b = mark ? [x0, y0, x1, y1] : union([[x0, y0, x1, y1], ...print.map((g) => [g.b[0], g.b[1] + 100, g.b[2], g.b[3] + 100])]);
  const r = mark ? 16 : 10;
  const art = `<defs><mask id="${uid}-m" maskUnits="userSpaceOnUse" x="${f(x0)}" y="${f(y0)}" width="${f(x1 - x0)}" height="${f(y1 - y0)}"><rect x="${f(x0)}" y="${f(y0)}" width="${f(x1 - x0)}" height="${f(y1 - y0)}" fill="#fff"/><g fill="#000">${filmLetters}${holes.map((h) => rect(h)).join('')}</g></mask></defs><rect x="${f(x0)}" y="${f(y0)}" width="${f(x1 - x0)}" height="${f(y1 - y0)}" rx="${r}" fill="currentColor" mask="url(#${uid}-m)"/>${holes.filter((h) => h.lit).map((h) => rect(h, ' class="accent"')).join('')}${lamp}<g fill="currentColor">${printLetters}</g>`;
  if (mark) { // square it up
    const side = Math.max(x1 - x0, y1 - y0), cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    return { viewBox: `${f(cx - side / 2)} ${f(cy - side / 2)} ${f(side)} ${f(side)}`, art };
  }
  return { viewBox: box(b, 3), art };
}

// =====================================================================================
// 3 · Leader: the C is the countdown at the head of a reel of film: a ring, cross-hairs,
// and the amber sweep running round to the opening, where the film starts.
// =====================================================================================
function dial(cx, cy, r, stem, open = 40) {
  const rr = r - stem / 2;
  const [ax, ay] = polar(cx, cy, rr, open), [bx, by] = polar(cx, cy, rr, -open);
  const ring = `<path d="M${f(ax)} ${f(ay)} A${f(rr)} ${f(rr)} 0 1 1 ${f(bx)} ${f(by)}" fill="none" stroke="currentColor" stroke-width="${f(stem)}"/>`;
  const hair = stem * 0.34, ri = r - stem;
  const cross = `<g stroke="currentColor" stroke-width="${f(hair)}"><line x1="${f(cx)}" y1="${f(cy - ri)}" x2="${f(cx)}" y2="${f(cy + ri)}"/><line x1="${f(cx - ri)}" y1="${f(cy)}" x2="${f(cx + ri)}" y2="${f(cy)}"/></g>`;
  const inner = `<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(ri * 0.52)}" fill="none" stroke="currentColor" stroke-width="${f(hair)}"/>`;
  const [sx, sy] = polar(cx, cy, ri, -90), [ex, ey] = polar(cx, cy, ri, -open);
  const sweep = `<path class="accent" d="M${f(cx)} ${f(cy)} L${f(sx)} ${f(sy)} A${f(ri)} ${f(ri)} 0 0 1 ${f(ex)} ${f(ey)} Z"/>`;
  return sweep + ring + cross + inner;
}
function leader() {
  const word = 'Cinegraph', face = 'display-700';
  const s = 100 / G[word][face].capHeight; // cap height = 100, baseline at y = 100
  const w = set(word, face, { s, tracking: -0.03 });
  const C = w.glyphs[0];
  const i = w.glyphs.find((g) => g.char === 'i');
  const stem = topPart(i).b[2] - topPart(i).b[0]; // the dot of the i is as wide as a stem
  const r = (C.b[3] - C.b[1]) / 2;
  const cx = C.b[0] + r, cy = 100 + (C.b[1] + C.b[3]) / 2;
  const rest = w.glyphs.slice(1).map((g) => at(g, 100)).join('');
  const b = union([[cx - r, cy - r, cx + r, cy + r], ...w.glyphs.slice(1).map((g) => [g.b[0], g.b[1] + 100, g.b[2], g.b[3] + 100])]);
  return { viewBox: box(b, 3), art: `${dial(cx, cy, r, stem)}<g fill="currentColor">${rest}</g>` };
}

// =====================================================================================
// 4 · Projector: the dot of the i is the lamp. Its beam crosses the rest of the word,
// and every letter it touches is lit amber; the edge of the beam slices the letters.
// =====================================================================================
function projector(uid, word = 'Cinegraph', face = 'serif-italic') {
  const s = 100 / G[word][face].capHeight;
  const w = set(word, face, { s, tracking: 0.01 });
  const i = w.glyphs.find((g) => g.char === 'i');
  const dot = topPart(i);
  const lamp = [(dot.b[0] + dot.b[2]) / 2, 100 + (dot.b[1] + dot.b[3]) / 2];
  const b = union(w.glyphs.map((g) => [g.b[0], g.b[1] + 100, g.b[2], g.b[3] + 100]));
  const far = b[2] + 60;
  const up = Math.tan((-5 * Math.PI) / 180), down = Math.tan((15 * Math.PI) / 180);
  const beam = `${f(lamp[0])},${f(lamp[1])} ${f(far)},${f(lamp[1] + up * (far - lamp[0]))} ${f(far)},${f(lamp[1] + down * (far - lamp[0]))}`;
  const all = w.glyphs.map((g) => at(g, 100, g === i ? g.parts.filter((p) => p !== dot).map((p) => p.d).join('') : g.d)).join('');
  const X = f(b[0] - 10), Y = f(b[1] - 10), WW = f(far - b[0] + 20), HH = f(b[3] - b[1] + 20);
  const art = `<defs><clipPath id="${uid}-beam"><polygon points="${beam}"/></clipPath><mask id="${uid}-dark" maskUnits="userSpaceOnUse" x="${X}" y="${Y}" width="${WW}" height="${HH}"><rect x="${X}" y="${Y}" width="${WW}" height="${HH}" fill="#fff"/><polygon points="${beam}" fill="#000"/></mask></defs><g fill="currentColor" mask="url(#${uid}-dark)">${all}</g><g class="accent" clip-path="url(#${uid}-beam)">${all}</g>${at(i, 100, dot.d, ' class="accent"')}`;
  return { viewBox: box(b, 3), art };
}
function projectorMark(uid) {
  // the italic C in a tile; a lamp at the top right lights the part of the C its beam crosses
  const g = G['Cinegraph']['serif-italic'].glyphs[0];
  const bb = union(g.contours.map((c) => c.bounds));
  const s = 66 / (bb[3] - bb[1]);
  const tx = 46 - ((bb[0] + bb[2]) / 2) * s, ty = 52 - ((bb[1] + bb[3]) / 2) * s;
  const C = `<path transform="translate(${f(tx)} ${f(ty)}) scale(${f(s * 1e5) / 1e5})" d="${g.contours.map((c) => c.d).join('')}"/>`;
  const lamp = [80, 22];
  const p1 = polar(lamp[0], lamp[1], 150, 172), p2 = polar(lamp[0], lamp[1], 150, 138); // fans down and left
  const beam = `${lamp[0]},${lamp[1]} ${f(p1[0])},${f(p1[1])} ${f(p2[0])},${f(p2[1])}`;
  return { viewBox: '0 0 100 100', art: `<defs><clipPath id="${uid}-b"><polygon points="${beam}"/></clipPath><mask id="${uid}-m" maskUnits="userSpaceOnUse" x="0" y="0" width="100" height="100"><rect width="100" height="100" fill="#fff"/><g fill="#000">${C}</g><circle cx="${lamp[0]}" cy="${lamp[1]}" r="10" fill="#000"/></mask></defs><rect width="100" height="100" rx="22" fill="currentColor" mask="url(#${uid}-m)"/><g class="accent" clip-path="url(#${uid}-b)">${C}</g><circle class="accent" cx="${lamp[0]}" cy="${lamp[1]}" r="6.5"/>` };
}

const directions = [
  { id: 'letterbox', name: 'Letterbox',
    idea: 'The word framed widescreen, between the black bars of a letterboxed film. Where the h, the g and the p run into the bars they carry on in negative, and the dot of the i is the one light in the dark.',
    lockup: (u) => letterbox(u), mark: (u) => letterbox(u, 'cinegraph', 'display-900', [0, 1]) },
  { id: 'negative', name: 'Negative',
    idea: 'The name read as its two halves. “cine” is a strip of film, its letters in negative between rows of sprocket holes; “graph” is printed in ink beside it. The dot of the i sits in the row of holes, lit amber: the frame on screen.',
    lockup: (u) => negative(u), mark: (u) => negative(u, 'cinegraph', 'display-800', true) },
  { id: 'leader', name: 'Leader',
    idea: 'The C is the countdown at the head of a reel: ring, cross-hairs and the amber sweep running round to the opening, where the film starts. The rest is set plainly so the C does the talking.',
    lockup: () => leader(), mark: () => ({ viewBox: '0 0 100 100', art: dial(50, 50, 46, 11) }) },
  { id: 'projector', name: 'Projector',
    idea: 'The dot of the i is the lamp. Its beam crosses the rest of the word, set in the site’s own Instrument Serif italic, and every letter it touches is lit; the beam’s edge slices them, like Cut.',
    lockup: (u) => projector(u), mark: (u) => projectorMark(u) },
];

const styleFor = (accent) => `<style>.accent{fill:${accent}}.accent-stroke{stroke:${accent}}</style>`;
const svgFile = ({ viewBox, art }, colour, accent) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${viewBox}" color="${colour}">${styleFor(accent)}${art}</svg>\n`;

const out = {};
fs.rmSync(here + 'svg', { recursive: true, force: true });
fs.mkdirSync(here + 'svg');
for (const d of directions) {
  const l = d.lockup(`${d.id}-__UID__`), m = d.mark(`${d.id}m-__UID__`);
  out[d.id] = { name: d.name, idea: d.idea, lockup: l, mark: m };
  const fix = (o) => ({ ...o, art: o.art.replaceAll('__UID__', 'f') });
  fs.writeFileSync(here + `svg/${d.id}.svg`, svgFile(fix(l), INK, ACCENT.light));
  fs.writeFileSync(here + `svg/${d.id}-reversed.svg`, svgFile(fix(l), PAPER, ACCENT.dark));
  fs.writeFileSync(here + `svg/${d.id}-mark.svg`, svgFile(fix(m), INK, ACCENT.light));
}
fs.writeFileSync(here + 'logos.js', `// written by build.mjs\nwindow.LOGOS = ${JSON.stringify(out)};\n`);
console.log('wrote', Object.keys(out).join(', '));

// ---------- apply: node mockups/brand/build.mjs apply [letterbox] ----------
// Writes the chosen logo into the app: the CinegraphWeb.BrandLogo component, and the downloads and favicon in
// priv/static/images/brand/. Never hand-edit those files; change this script and run it again.
if (process.argv[2] === 'apply') {
  const id = process.argv[3] ?? 'letterbox';
  const d = out[id];
  const root = new URL('../../', import.meta.url).pathname;
  const lit = 'fill-lamp dark:fill-lamp-light';
  const forApp = (art) => art.replaceAll('class="accent"', `class="${lit}"`);
  const ex = `# Generated by mockups/brand/build.mjs ("node mockups/brand/build.mjs apply ${id}"). Do not edit by hand.
defmodule CinegraphWeb.BrandLogo do
  @moduledoc """
  The Cinegraph logo, "${d.name}": ${d.idea}

  Ink follows the text colour (\`currentColor\`), so the logo reverses wherever the text does; the dot of the i
  is the \`lamp\` colour. Size it with a height class, e.g. \`<.logo class="h-6" />\`. Give each logo on a page its
  own \`id\` so the masks inside don't clash. The lamp brightens in dark mode; on a dark panel inside a light page,
  add \`dark\` to the class (\`class="dark h-6"\`) so it brightens there too.
  """
  use Phoenix.Component

  @lockup_view "${d.lockup.viewBox}"
  @lockup_art ~S"""
${forApp(d.lockup.art)}
"""
  @mark_view "${d.mark.viewBox}"
  @mark_art ~S"""
${forApp(d.mark.art)}
"""

  @doc "The wordmark (\`:lockup\`) or its square mark (\`:mark\`, for favicons and avatars)."
  attr :variant, :atom, default: :lockup, values: [:lockup, :mark]
  attr :id, :string, default: "cg-logo"
  attr :class, :any, default: nil
  attr :title, :string, default: nil, doc: "accessible name; leave empty when a link already says Cinegraph"
  attr :rest, :global

  def logo(assigns) do
    {view, art} =
      if assigns.variant == :mark, do: {@mark_view, @mark_art}, else: {@lockup_view, @lockup_art}

    assigns =
      assign(assigns, view: view, art: Phoenix.HTML.raw(String.replace(art, "__UID__", assigns.id)))

    ~H"""
    <svg
      viewBox={@view}
      class={["block w-auto shrink-0 overflow-visible", @class]}
      role={@title && "img"}
      aria-label={@title}
      aria-hidden={if @title, do: nil, else: "true"}
      {@rest}
    >{@art}</svg>
    """
  end

  @doc "Width ÷ height of the wordmark, for layouts that need to reserve its space."
  def lockup_ratio do
    [_, _, w, h] = @lockup_view |> String.split() |> Enum.map(&(&1 |> Float.parse() |> elem(0)))
    w / h
  end
end
`;
  const fixed = (o) => ({ ...o, art: o.art.replaceAll('__UID__', 'cg') });
  const dir = root + 'priv/static/images/brand/';
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(root + 'lib/cinegraph_web/components/brand_logo.ex', ex);
  fs.writeFileSync(dir + 'cinegraph-logo.svg', svgFile(fixed(d.lockup), INK, ACCENT.light));
  fs.writeFileSync(dir + 'cinegraph-logo-reversed.svg', svgFile(fixed(d.lockup), PAPER, ACCENT.dark));
  fs.writeFileSync(dir + 'cinegraph-mark.svg', svgFile(fixed(d.mark), INK, ACCENT.light));
  fs.writeFileSync(dir + 'cinegraph-mark-reversed.svg', svgFile(fixed(d.mark), PAPER, ACCENT.dark));
  console.log('applied', id, '→ lib/cinegraph_web/components/brand_logo.ex, priv/static/images/brand/');
}
