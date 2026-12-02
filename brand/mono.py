"""MR monogram explorer: glyph outlines from open fonts -> SVG paths, M and R sharing a stem.
usage: uv run --with fonttools python mono.py out.html"""
import json
import sys
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

D = Path("/var/tmp/mr-brand/fonts")
FONTS = {"bodoni": ("BodoniModa%5Bopsz,wght%5D.ttf", {"wght": 600, "opsz": 96}),
         "playfair": ("PlayfairDisplay%5Bwght%5D.ttf", {"wght": 700}),
         "fraunces": ("Fraunces%5BSOFT,WONK,opsz,wght%5D.ttf", {"wght": 650, "opsz": 144, "SOFT": 50, "WONK": 0}),
         "cormorant": ("CormorantGaramond%5Bwght%5D.ttf", {"wght": 600})}
_cache = {}


def font(name):
    if name not in _cache:
        f, axes = FONTS[name]
        tt = TTFont(D / f)
        axes = {k: v for k, v in axes.items() if k in [a.axisTag for a in tt["fvar"].axes]}
        _cache[name] = instancer.instantiateVariableFont(tt, axes)
    return _cache[name]


def glyph(name, ch, dx=0.0, scale=1.0):
    tt = font(name)
    gs = tt.getGlyphSet()
    gname = tt.getBestCmap()[ord(ch)]
    bp = BoundsPen(gs)
    gs[gname].draw(bp)
    sp = SVGPathPen(gs)
    tp = TransformPen(sp, (scale, 0, 0, -scale, dx, 0))
    gs[gname].draw(tp)
    return sp.getCommands(), bp.bounds, gs[gname].width


def mono(name, overlap, gap_y=0):
    pm, bm, wm = glyph(name, "M")
    # place R so its left bound sits `overlap` font units left of M's right bound
    _, br, _ = glyph(name, "R")
    dx = bm[2] - overlap - br[0]
    pr, br2, _ = glyph(name, "R", dx=dx)
    x0, x1 = bm[0], dx + br[2]
    y0, y1 = min(bm[1], br[1]), max(bm[3], br[3])
    return {"paths": [pm, pr], "box": [x0, -y1, x1 - x0, y1 - y0]}


if __name__ == "__main__":
    out = []
    for name in FONTS:
        um = font(name)["head"].unitsPerEm
        for ov in (0, 0.06, 0.12, 0.18):
            m = mono(name, ov * um)
            out.append({"name": f"{name} ov{ov}", **m})
    Path(sys.argv[1]).write_text(json.dumps(out))
