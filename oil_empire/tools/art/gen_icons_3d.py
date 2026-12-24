"""Game icons with volume. Flat drawings (assets/icons/*.svg, some redrawn
here) get a bevel, light from the top left and a dark outline.

    python3 tools/art/gen_icons_3d.py          (needs Chromium, numpy, scipy)
"""
import glob, os, subprocess, sys, tempfile
import numpy as np
from PIL import Image
from scipy import ndimage as nd

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "../../assets/icons")
OUT = os.path.join(SRC, "3d")
SKIP = ("logo_", "toggle_", "icon", "pending", "arrow_down", "close")
N, T, O, G, R, B, Y, P, S, W, C = "#2B4A7E", "#17C3C0", "#FF9226", "#2FC46F", "#F4523F", "#3A8DFF", "#FFC93C", "#9B6BFF", "#A9B8CC", "#FFFFFF", "#FFF0D2"
D = "#1D3157"

def L(d, c, w=4, extra=""): return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" {extra}/>'
def Q(x, y, w, h, r, c): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{c}"/>'
def K(x, y, r, c): return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}"/>'
def F(d, c): return f'<path d="{d}" fill="{c}"/>'
def ST(cx, cy, r, c):
    import math
    pts = [f"{cx + math.sin(i*math.pi/5)*(r if i%2==0 else r*0.48):.1f},{cy - math.cos(i*math.pi/5)*(r if i%2==0 else r*0.48):.1f}" for i in range(10)]
    return f'<polygon points="{" ".join(pts)}" fill="{c}" stroke="{c}" stroke-width="3" stroke-linejoin="round"/>'

NEW = {
 "rest": Q(28.5, 30, 7, 26, 2, "#8B5A2B") + K(32, 20, 15, G) + K(20, 27, 9, "#4FD07F") + K(44, 27, 9, "#1FA85A") + Q(6, 42, 52, 6, 3, O) + Q(11, 46, 5, 13, 1.5, "#8B5A2B") + Q(48, 46, 5, 13, 1.5, "#8B5A2B"),
 "office": Q(14, 5, 36, 53, 4, B) + "".join(Q(19 + i * 10, 11 + j * 10, 6.5, 6, 1, C if (i + j) % 3 else Y) for i in range(3) for j in range(3)) + Q(26, 43, 12, 15, 2, N) + Q(4, 55, 56, 5, 2.5, N),
 "restaurant": K(32, 33, 19, W) + K(32, 33, 12, Y) + L("M7 8v12M12 8v12M7 20c0 5 5 5 5 0M9.500 24v33", S, 4) + F("M52 6c6 4 7 16 5 26h-5z", S) + Q(51.5, 30, 5, 28, 2.5, S),
 "dispatch": Q(25, 28, 14, 30, 2, W) + F("M13 13h38l-6 17H19z", T) + F("M18 16h28l-3 9H21z", "#D5F3FF") + Q(10, 9, 44, 6, 3, N) + Q(30.500, 1, 3, 10, 1.5, N) + K(32, 4, 4, R) + Q(8, 55, 48, 5, 2.5, N),
 "tankfarm": Q(4, 22, 25, 35, 4, S) + Q(35, 22, 25, 35, 4, S) + '<ellipse cx="16.5" cy="22" rx="12.5" ry="5" fill="#EAF1FA"/><ellipse cx="47.5" cy="22" rx="12.5" ry="5" fill="#EAF1FA"/>' + Q(4, 32, 25, 7, 0, O) + Q(35, 32, 25, 7, 0, O) + L("M16 14V8h32v6", Y, 5) + Q(2, 55, 60, 5, 2.5, N),
 "terminal": Q(5, 38, 26, 10, 1.5, R) + Q(5, 48, 26, 10, 1.5, B) + Q(33, 48, 26, 10, 1.5, G) + Q(46, 6, 7, 42, 1, Y) + Q(14, 7, 44, 7, 2, Y) + L("M20 13v13", N, 3) + Q(14, 25, 13, 8, 1.5, O),
 "home": F("M4 32L32 7l28 25-5 6-5-4v23H14V34l-5 4z", R) + F("M14 33L32 17l18 16v24H14z", C) + Q(26, 38, 12, 19, 3, B) + K(34.5, 48, 1.6, W) + Q(44, 9, 7, 12, 1, N),
 "station": F("M4 12c0-3 2-5 5-5h46c3 0 5 2 5 5v9H4z", O) + Q(4, 18, 56, 4, 0, W) + Q(8, 22, 5, 34, 1, S) + Q(51, 22, 5, 34, 1, S) + Q(19, 29, 12, 26, 3, R) + Q(33, 29, 12, 26, 3, T) + Q(21.5, 33, 7, 6, 1, C) + Q(35.5, 33, 7, 6, 1, C) + Q(3, 54, 58, 6, 3, N),
 "industry": F("M5 58V34l13-9v9l13-9v9l13-9v33z", P) + F("M46 58l2-50h9l2 50z", S) + Q(47.6, 15, 9.8, 6, 0, R) + Q(11, 42, 7, 8, 1.5, Y) + Q(23, 42, 7, 8, 1.5, Y) + Q(35, 42, 7, 8, 1.5, Y) + Q(3, 56, 58, 5, 2.5, N),
 "company": Q(8, 6, 30, 52, 4, B) + Q(36, 24, 22, 34, 4, O) + "".join(Q(13 + i * 8, 12 + j * 10, 5, 6, 1, C) for i in range(3) for j in range(3)) + "".join(Q(42 + i * 7, 30 + j * 9, 4.5, 5, 1, C) for i in range(2) for j in range(2)) + Q(18, 44, 10, 14, 2, N) + Q(4, 56, 56, 5, 2.5, N),
 "missions": Q(10, 8, 44, 50, 6, O) + Q(15, 15, 34, 38, 3, C) + Q(22, 4, 20, 10, 4, N) + L("M20 25l3 3 5-6M20 38l3 3 5-6", G, 3.5) + L("M33 26h11M33 39h11", S, 4),
 "settings": '<g fill="%s">' % S + "".join(f'<rect x="26.5" y="3" width="11" height="14" rx="3" transform="rotate({a} 32 32)"/>' for a in range(0, 360, 45)) + "</g>" + K(32, 32, 20, S) + K(32, 32, 12, N) + K(32, 32, 6.5, T),
 "calendar": Q(7, 10, 50, 48, 7, W) + F("M7 26V17c0-4 3-7 7-7h36c4 0 7 3 7 7v9z", R) + Q(17, 4, 7, 13, 3.5, N) + Q(40, 4, 7, 13, 3.5, N) + L("M21 42l8 8 15-16", G, 6.5),
 "contract": Q(11, 5, 42, 54, 5, W) + L("M20 16h24M20 25h24M20 34h13", S, 4) + L("M18 47c4-8 7 3 10-1s4 1 8-1", B, 3.5) + K(45, 47, 8, R) + ST(45, 47, 4.5, Y),
 "dispenser": Q(9, 6, 29, 52, 6, O) + Q(14, 12, 19, 14, 2.5, C) + F("M23.500 14c4 5 5 6 5 8a5 5 0 0 1-10 0c0-2 1-3 5-8z", N) + Q(9, 34, 29, 5, 0, W) + L("M38 24h5c3 0 4 2 4 4v18c0 7 9 7 9 0V22l-7-8", N, 5) + Q(5, 55, 37, 6, 3, N),
 "fuel": F("M32 4c11 15 20 24 20 36a20 20 0 0 1-40 0C12 28 21 19 32 4z", O) + F("M32 26c6 8 10 12 10 18a10 10 0 0 1-20 0c0-6 4-10 10-18z", Y),
 "gasoline": F("M12 20c0-4 3-7 7-7h20l13 12v27c0 4-3 7-7 7H19c-4 0-7-3-7-7z", R) + Q(19, 5, 17, 10, 3, N) + F("M32 27c6 8 9 11 9 16a9 9 0 0 1-18 0c0-5 3-8 9-16z", W),
 "diesel": F("M12 20c0-4 3-7 7-7h20l13 12v27c0 4-3 7-7 7H19c-4 0-7-3-7-7z", Y) + Q(19, 5, 17, 10, 3, N) + f'<path d="M24 29h8a10 10 0 0 1 0 21h-8z" fill="none" stroke="{N}" stroke-width="6" stroke-linejoin="round"/>',
 "barrel": Q(12, 5, 40, 54, 9, D) + Q(9, 17, 46, 5.5, 2.7, S) + Q(9, 42, 46, 5.5, 2.7, S) + F("M32 23c5 6 7 8 7 11a7 7 0 0 1-14 0c0-3 2-5 7-11z", Y),
 "tank": Q(9, 13, 46, 45, 6, S) + '<ellipse cx="32" cy="14" rx="23" ry="8" fill="#EAF1FA"/>' + Q(9, 27, 46, 7, 0, O) + Q(40, 14, 5, 42, 1, N) + F("M24 37c4 5 6 7 6 10a6 6 0 0 1-12 0c0-3 2-5 6-10z", O) + Q(5, 55, 54, 6, 3, N),
 "truck": Q(3, 17, 38, 25, 11, O) + Q(8, 26, 28, 5, 2.5, W) + F("M43 20h9l9 13v12H43z", B) + F("M47 24h4l5 8h-9z", "#D5F3FF") + Q(3, 41, 58, 6, 2, N) + K(15, 50, 7.5, D) + K(29, 50, 7.5, D) + K(51, 50, 7.5, D) + K(15, 50, 3, W) + K(29, 50, 3, W) + K(51, 50, 3, W),
 "car": F("M4 36c0-6 5-7 9-8l6-12c1-2 3-3 5-3h17c3 0 5 1 6 3l6 12c4 1 8 3 8 8v11H4z", R) + F("M20 27l4-8h7v8zM35 19h6l5 8H35z", "#C7F0FF") + K(16, 47, 8, D) + K(48, 47, 8, D) + K(16, 47, 3.5, W) + K(48, 47, 3.5, W) + Q(5, 34, 7, 5, 2, Y) + Q(52, 34, 7, 5, 2, Y),
 "income": Q(5, 5, 54, 54, 12, G) + L("M13 45l12-13 9 8 15-20", W, 7) + L("M38 18h12v12", W, 7),
 "report": Q(9, 5, 46, 54, 7, W) + Q(16, 36, 8, 15, 2, B) + Q(28, 26, 8, 25, 2, O) + Q(40, 16, 8, 35, 2, G) + Q(16, 13, 16, 5, 2.5, S),
 "research": F("M24 8h16v16l15 26c3 5 0 9-5 9H14c-5 0-8-4-5-9l15-26z", "#D9F6FF") + F("M17 40h30l7 11c2 4 0 6-4 6H14c-4 0-6-2-4-6z", P) + Q(20, 4, 24, 7, 3.5, N) + K(26, 49, 3.5, W) + K(38, 46, 2.5, W) + K(33, 32, 2.6, T),
 "trophy": L("M17 13H7c0 13 6 17 13 17M47 13h10c0 13-6 17-13 17", O, 5) + F("M15 6h34c0 20-4 32-17 32S15 26 15 6z", Y) + Q(28, 36, 8, 12, 1, O) + Q(17, 47, 30, 11, 4, N) + ST(32, 19, 7.5, W),
 "star": ST(32, 34, 27, Y),
 "xp": F("M32 3l25 14v30L32 61 7 47V17z", P) + ST(32, 33, 15, W),
 "level": F("M32 4c9 5 16 7 25 7 2 24-5 39-25 49C12 50 5 35 7 11c9 0 16-2 25-7z", O) + L("M19 31l13-11 13 11M19 45l13-11 13 11", W, 6.5),
 "upgrade": K(32, 32, 28, G) + F("M32 12l17 19H39v19H25V31H15z", W),
 "check": K(32, 32, 28, G) + L("M18 33l10 10 19-21", W, 8),
 "history": K(32, 33, 26, B) + K(32, 33, 18, W) + L("M32 22v12l8 5", N, 5) + F("M3 20l15 1-9 12z", O),
 "worker": F("M8 60c0-28 48-28 48 0z", O) + F("M25 38h14l-7 12z", W) + K(32, 25, 14, "#F7CFA8") + F("M15 21C15 0 49 0 49 21z", Y) + Q(11, 18, 42, 6, 3, "#F0AF1E") + K(27, 28, 1.9, D) + K(37, 28, 1.9, D),
 "staff": F("M2 58c0-24 32-24 34 0z", T) + F("M28 58c1-26 34-26 34 0z", B) + K(19, 24, 10.5, "#F7CFA8") + F("M8 23C8 6 30 6 30 23c-6-5-16-5-22 0z", "#7A4A2B") + K(45, 22, 11, "#E3AC7E") + F("M33 20C33 2 57 2 57 20z", Y) + Q(31, 17, 28, 5, 2.5, "#F0AF1E"),
 "pumpjack": F("M22 56l9-30h7l9 30h-7l-5-18-6 18z", S) + F("M6 22l45-13 3 8L9 31z", Y) + F("M48 6c9 1 12 9 9 20l-7-1c1-6 0-10-4-12z", O) + Q(5, 28, 13, 18, 3, R) + L("M54 26v28", N, 3) + K(34, 21, 5, W) + Q(3, 54, 58, 6, 3, N),
 "refinery": Q(7, 17, 13, 41, 4, S) + Q(23, 6, 12, 52, 4, T) + Q(38, 32, 22, 26, 5, O) + Q(7, 27, 13, 5, 0, R) + Q(23, 18, 12, 5, 0, W) + Q(38, 41, 22, 5, 0, W) + F("M13 2c7 5 7 9 4 13h-7c-3-5 0-7 3-13z", Y) + Q(3, 55, 58, 6, 3, N),
 "service": F("M43 5a15 15 0 0 0-13 20L7 47a7 7 0 0 0 10 10l22-23A15 15 0 0 0 58 15l-9 8-8-2-2-8 8-7z", S) + K(13, 52, 3, N),
 "speaker": F("M5 23h12L34 8v48L17 41H5z", B) + L("M42 22c5 6 5 14 0 20M49 14c10 10 10 26 0 36", O, 5.5),
 "price": F("M8 10c0-3 2-5 5-5h20c2 0 4 1 5 2l20 20c3 3 3 6 0 9L36 58c-3 3-6 3-9 0L10 41c-1-1-2-3-2-5z", G) + K(21, 18, 4.5, W) + L("M41 31c-4-4-11-1-9 4s10 3 8 8-8 3-10 0M44 27l-3 4M29 46l3-4", W, 3.8),
 "profile": Q(4, 10, 56, 44, 8, B) + K(21, 27, 7, C) + F("M10 46c0-14 22-14 22 0z", C) + L("M39 24h13M39 33h13M39 42h8", W, 4.5),
 "event": F("M37 3L12 36h15l-5 25 30-36H36z", Y),
 "boost": F("M32 3c13 9 16 25 12 40H20C16 28 19 12 32 3z", W) + F("M20 28L8 44l12 1zM44 28l12 16-12 1z", R) + K(32, 24, 7, B) + F("M24 45h16L32 62z", O),
 "exchange": K(32, 32, 28, B) + L("M17 25h27l-8-8", W, 5.5) + L("M47 39H20l8 8", Y, 5.5),
 "garage": F("M3 25L32 6l29 19v8H3z", R) + Q(8, 30, 48, 28, 2, C) + Q(15, 36, 34, 22, 2, S) + L("M16 42h32M16 48h32M16 54h32", N, 2.4),
 "video": Q(4, 10, 56, 44, 9, P) + Q(10, 16, 44, 32, 5, W) + F("M26 22l17 10-17 10z", O),
 "lock": L("M19 30V21c0-17 26-17 26 0v9", S, 7) + Q(10, 27, 44, 32, 8, Y) + K(32, 40, 5, N) + Q(29.6, 41, 4.8, 11, 2.4, N),
}

def solid(name): return not any(name.startswith(s) for s in SKIP)

def volume(im):
    a = np.asarray(im.convert("RGBA")).astype(np.float32) / 255.0
    rgb, al = a[..., :3], a[..., 3]
    n = al.shape[0]
    inside = al > 0.5
    # Every colour area is its own puffy shape: edges are the outline and
    # the borders between colours.
    edge = np.zeros_like(al)
    for k in range(3):
        c = np.where(inside, rgb[..., k], 0)
        edge = np.maximum(edge, np.abs(nd.sobel(c, 0)) + np.abs(nd.sobel(c, 1)))
    flat = inside & (edge < 0.35)
    dist = nd.distance_transform_edt(flat)
    rad = n * 0.055
    h = np.sqrt(np.clip(1 - (1 - np.clip(dist / rad, 0, 1)) ** 2, 0, 1)) * rad
    h = nd.gaussian_filter(h, n * 0.008)
    gy, gx = np.gradient(h)
    lit = (-gx * -0.55 + -gy * -0.83)
    lit = np.clip(lit, -1.2, 1.2)
    y = np.linspace(0, 1, n)[:, None]
    base = rgb * (1.09 - 0.24 * y)[..., None]
    base = base + np.clip(lit, 0, 1)[..., None] * 0.42 * (1 - base * 0.4)
    base = base * (1 - np.clip(-lit, 0, 1)[..., None] * 0.36)
    # Dark outline and a soft shadow under everything.
    d_out = nd.distance_transform_edt(~inside)
    w = n * 0.032
    ring = np.clip(w - d_out + 0.5, 0, 1)
    out_a = np.maximum(ring, al)
    ink = np.array([0x12, 0x20, 0x3D]) / 255.0
    col = ink * (1 - al[..., None]) + np.clip(base, 0, 1) * al[..., None]
    sh = nd.gaussian_filter(np.roll(out_a, int(n * 0.022), 0), n * 0.012) * 0.45
    fa = out_a + sh * (1 - out_a)
    col = np.where(fa[..., None] > 0, (col * out_a[..., None] + ink * 0.6 * (sh * (1 - out_a))[..., None]) / np.maximum(fa, 1e-4)[..., None], 0)
    return Image.fromarray((np.dstack([np.clip(col, 0, 1), fa]) * 255).astype(np.uint8), "RGBA")

def main():
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as t:
        src, png = t + "/svg", t + "/png"
        os.makedirs(src)
        for n in sorted({os.path.basename(f)[:-4] for f in glob.glob(SRC + "/*.svg")} | set(NEW)):
            if solid(n):
                body = NEW.get(n) or open(f"{SRC}/{n}.svg").read().split(">", 1)[1].rsplit("</svg>", 1)[0]
                open(f"{src}/{n}.svg", "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="-3 -3 70 70">{body}</svg>')
        subprocess.check_call(["node", HERE + "/render_svg.js", src, png, "512", "512", "transparent"])
        for f in sorted(glob.glob(png + "/*.png")):
            im = volume(Image.open(f))
            im.convert("RGBa").resize((160, 160), Image.LANCZOS).convert("RGBA").save(os.path.join(OUT, os.path.basename(f)), optimize=True)

main()
