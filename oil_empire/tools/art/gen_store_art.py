#!/usr/bin/env python3
"""Launcher icon layers, splash, store icon and feature graphic (original art).

    python3 tools/art/gen_store_art.py <project dir>

Writes assets/launcher/*.png, assets/icons/icon.svg and store/graphics/*.png.
Uses tools/art/render_svg.js (Chromium) and the bundled Nunito font.
"""
import base64, os, subprocess, sys, tempfile

P = sys.argv[1]
font = base64.b64encode(open(f"{P}/assets/fonts/Nunito-Variable.ttf", "rb").read()).decode()
FONT = f'<style>@font-face{{font-family:N;src:url(data:font/ttf;base64,{font});font-weight:200 1000}}text{{font-family:N;font-weight:950}}</style>'
BG = '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFB43A"/><stop offset="1" stop-color="#F58A07"/></linearGradient></defs><rect width="432" height="432" fill="url(#g)"/>' + "".join(
    f'<path d="M216 216L{216+600*__import__("math").cos(a):.0f} {216+600*__import__("math").sin(a):.0f}L{216+600*__import__("math").cos(a+.2):.0f} {216+600*__import__("math").sin(a+.2):.0f}z" fill="#fff" opacity=".13"/>' for a in [i * 6.2832 / 14 for i in range(14)])


def mark(mono=False):
    """A pumpjack-crowned drop: oil and empire. Centre 216,216; inside the safe circle."""
    ink, hi, gold, edge = ("#fff",) * 4 if mono else ("#22304A", "#5C7298", "#FFD84D", "#B8720A")
    drop = f'<path d="M216 122C216 122 146 208 146 258a70 70 0 0 0 140 0C286 208 216 122 216 122z" fill="{ink}"' + ('' if mono else ' stroke="#fff" stroke-width="12" stroke-linejoin="round" paint-order="stroke"') + '/>'
    crown = f'<path d="M166 150l-10-54 34 24 26-38 26 38 34-24-10 54z" fill="{gold}" stroke="{edge}" stroke-width="7" stroke-linejoin="round"/>'
    if mono:
        return f'<g transform="translate(0 6)">{drop}<path d="M166 132l-10-46 34 20 26-34 26 34 34-20-10 46-26 0-24-28-24 28z" fill="#fff"/></g>'
    shine = f'<path d="M172 262a44 44 0 0 0 26 38" fill="none" stroke="{hi}" stroke-width="13" stroke-linecap="round"/>'
    gems = '<circle cx="216" cy="84" r="8" fill="#FFF3C4"/><circle cx="156" cy="97" r="7" fill="#FFF3C4"/><circle cx="276" cy="97" r="7" fill="#FFF3C4"/><path d="M168 141h96" stroke="#E3A21A" stroke-width="7"/>'
    return f'<g transform="translate(0 8)">{drop}{shine}{crown}{gems}</g>'


def svg(w, h, body, view=None):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="{view or f"0 0 {w} {h}"}">{body}</svg>'


def logo(x, y, s):
    return (f'<g transform="translate({x} {y}) scale({s})"><rect width="560" height="190" rx="46" fill="#B85A00" y="12"/><rect width="560" height="190" rx="46" fill="#FF9F1C"/>'
            '<rect x="9" y="9" width="542" height="172" rx="38" fill="none" stroke="#fff" stroke-opacity=".6" stroke-width="4"/>'
            '<path d="M86 34C86 34 46 84 46 114a40 40 0 0 0 80 0C126 84 86 34 86 34z" fill="#22304A"/><circle cx="72" cy="120" r="9" fill="#fff" opacity=".8"/>'
            '<g fill="#fff" stroke="#B85A00" stroke-width="14" paint-order="stroke" stroke-linejoin="round" font-size="62" text-anchor="middle"><text x="342" y="84">PETROLEUM</text><text x="342" y="150">EMPIRE</text></g></g>')


ROUND = '<clipPath id="r"><rect width="432" height="432" rx="96"/></clipPath>'
JOBS = {
    ("assets/launcher", 432, 432, True): {"foreground": svg(432, 432, mark()), "background": svg(432, 432, BG), "monochrome": svg(432, 432, mark(True))},
    ("assets/launcher", 192, 192, True): {"icon_192": svg(192, 192, ROUND + f'<g clip-path="url(#r)">{BG}<g transform="translate(216 216) scale(1.3) translate(-216 -204)">{mark()}</g></g>', "0 0 432 432")},
    ("store/graphics", 512, 512, False): {"icon_512": svg(512, 512, BG + f'<g transform="translate(216 216) scale(1.3) translate(-216 -204)">{mark()}</g>', "0 0 432 432")},
    ("assets/launcher", 720, 720, True): {"splash": svg(720, 720, FONT + logo(80, 265, 1))},
}
shot = f"{P}/store/graphics/_scene.png"
if os.path.exists(shot):
    img = base64.b64encode(open(shot, "rb").read()).decode()
    JOBS[("store/graphics", 1024, 500, False)] = {"feature_1024x500": svg(1024, 500, FONT + f'<image href="data:image/png;base64,{img}" width="1024" height="500" preserveAspectRatio="xMidYMid slice"/><rect width="1024" height="500" fill="#1D3A1A" opacity=".08"/>' + logo(212, 40, 1.07))}
for (out, w, h, tr), files in JOBS.items():
    with tempfile.TemporaryDirectory() as d:
        for n, s in files.items():
            open(f"{d}/{n}.svg", "w").write(s)
        subprocess.run(["node", f"{P}/tools/art/render_svg.js", d, f"{P}/{out}", str(w), str(h)] + (["1"] if tr else []), check=True)
open(f"{P}/assets/icons/icon.svg", "w").write(svg(512, 512, ROUND + f'<g clip-path="url(#r)">{BG}<g transform="translate(216 216) scale(1.3) translate(-216 -204)">{mark()}</g></g>', "0 0 432 432"))
