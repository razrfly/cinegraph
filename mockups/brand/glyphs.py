"""Outline "Cinegraph" in the site's own fonts (Inter, Instrument Serif) as SVG path data, so the logo never
depends on a loaded font.

Needs fonttools, brotli and uharfbuzz (run in a throwaway venv), and the font files in FONT_DIR:
    python -m venv /tmp/ft && /tmp/ft/bin/pip install fonttools brotli uharfbuzz
    FONT_DIR=/path/to/woff2s /tmp/ft/bin/python mockups/brand/glyphs.py > mockups/brand/glyphs.json

FONT_DIR holds inter-latin-opsz-normal.woff2 (@fontsource-variable/inter) and
instrument-serif-latin-400-{italic,normal}.woff2 (@fontsource/instrument-serif).

Prints JSON: for each word, for each face, every glyph with its path (font units, y down, baseline at 0), shaped x and advance,
plus the face's x-height and cap-height.
"""
import io
import json
import os
import sys
from pathlib import Path

import uharfbuzz as hb
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

DIR = Path(os.environ["FONT_DIR"])
INTER = DIR / "inter-latin-opsz-normal.woff2"  # opsz + wght axes; opsz 32 is Inter Display
FACES = {
    "display-900": (INTER, {"opsz": 32, "wght": 900}),
    "display-800": (INTER, {"opsz": 32, "wght": 800}),
    "display-700": (INTER, {"opsz": 32, "wght": 700}),
    "display-600": (INTER, {"opsz": 32, "wght": 600}),
    "serif-italic": (DIR / "instrument-serif-latin-400-italic.woff2", None),
    "serif": (DIR / "instrument-serif-latin-400-normal.woff2", None),
}
WORDS = sys.argv[1:] or ["Cinegraph", "cinegraph"]


def load(path, axes):
    font = TTFont(path)
    if axes:
        font = instancer.instantiateVariableFont(font, axes)
    font.flavor = None
    buf = io.BytesIO()
    font.save(buf)
    return TTFont(io.BytesIO(buf.getvalue())), buf.getvalue()


out = {}
for name, (path, axes) in FACES.items():
    font, data = load(path, axes)
    for WORD in WORDS:
        hbfont = hb.Font(hb.Face(data))
        buf = hb.Buffer()
        buf.add_str(WORD)
        buf.guess_segment_properties()
        hb.shape(hbfont, buf, {"kern": True, "liga": False})
        glyph_set = font.getGlyphSet()
        order = font.getGlyphOrder()
        x = 0
        glyphs = []
        for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
            rec = DecomposingRecordingPen(glyph_set)  # composites (Inter's i) drawn as plain contours
            glyph_set[order[info.codepoint]].draw(TransformPen(rec, (1, 0, 0, -1, 0, 0)))
            # one entry per contour, so a part (the dot of an i) can be coloured on its own
            contours, current = [], []
            for op, args in rec.value:
                current.append((op, args))
                if op in ("closePath", "endPath"):
                    contours.append(current)
                    current = []
            parts = []
            for contour in contours:
                svg, bounds = SVGPathPen(glyph_set), BoundsPen(glyph_set)
                for op, args in contour:
                    getattr(svg, op)(*args)
                    getattr(bounds, op)(*args)
                parts.append({"d": svg.getCommands(), "bounds": bounds.bounds})
            glyphs.append({"char": WORD[info.cluster], "contours": parts, "x": x + pos.x_offset, "advance": pos.x_advance})
            x += pos.x_advance
        os2 = font["OS/2"]
        out.setdefault(WORD, {})[name] = {"upm": font["head"].unitsPerEm, "xHeight": os2.sxHeight, "capHeight": os2.sCapHeight,
                     "ascender": font["hhea"].ascent, "descender": font["hhea"].descent, "width": x, "glyphs": glyphs}

json.dump(out, sys.stdout, indent=1)
