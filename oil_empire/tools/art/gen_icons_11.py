#!/usr/bin/env python3
"""Icons added in 1.1 (same palette and 64x64 grid as the others).
   python3 tools/art/gen_icons_11.py assets/icons"""
import sys
D = sys.argv[1].rstrip("/") + "/"
O, B, I, G, R, Y, S, L = "#FF9F1C", "#2F7DE1", "#2E4A62", "#28A960", "#EE5440", "#FFC531", "#8C96A3", "#EADBC0"


def w(n, b):
    open(D + n + ".svg", "w").write('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">' + b + "</svg>\n")


STAR = "M32 6l7.6 16 17.4 2.4-12.7 12.2 3.1 17.4L32 45.6 16.6 54l3.1-17.4L7 24.4 24.4 22z"
w("xp", f'<path d="{STAR}" fill="#8B5CF6" stroke="#6D3FD8" stroke-width="3" stroke-linejoin="round"/><path d="M32 14l4.6 10L47 25.600" stroke="#fff" stroke-width="3.500" fill="none" stroke-linecap="round" opacity=".55"/>')
w("level", f'<path d="M32 4l24 9v17c0 16-10 25-24 30C18 55 8 46 8 30V13z" fill="{O}" stroke="#D97700" stroke-width="3" stroke-linejoin="round"/><path d="M20 34l12-12 12 12M20 46l12-12 12 12" stroke="#fff" stroke-width="6" fill="none" stroke-linecap="round" stroke-linejoin="round"/>')
w("upgrade", f'<circle cx="32" cy="32" r="27" fill="{G}"/><path d="M32 14l15 17h-9v18H26V31h-9z" fill="#fff"/>')
w("build", f'<path d="M8 56V22h8v34zM4 22L40 8l4 8-28 8z" fill="{Y}" stroke="#D99A00" stroke-width="2" stroke-linejoin="round"/><path d="M40 12v14" stroke="{I}" stroke-width="3"/><rect x="28" y="26" width="24" height="12" rx="2" fill="{R}"/><rect x="28" y="42" width="30" height="14" rx="2" fill="{O}"/><path d="M38 42v14M48 42v14M28 49h30" stroke="#fff" stroke-width="2"/>')
w("gift", f'<rect x="8" y="26" width="48" height="32" rx="5" fill="{R}"/><rect x="4" y="18" width="56" height="13" rx="4" fill="#FF7A66"/><rect x="26" y="18" width="12" height="40" fill="{Y}"/><path d="M32 18C14 18 14 4 22 4c6 0 10 8 10 14zM32 18c18 0 18-14 10-14-6 0-10 8-10 14z" fill="{Y}" stroke="#D99A00" stroke-width="2.500"/>')
w("boost", f'<path d="M34 4c14 4 20 16 16 32L38 46H26L14 36C10 20 20 8 34 4z" fill="#fff" stroke="{I}" stroke-width="3" stroke-linejoin="round"/><circle cx="32" cy="24" r="7" fill="{B}" stroke="{I}" stroke-width="3"/><path d="M14 34L6 48l14-4zM50 34l8 14-14-4z" fill="{R}"/><path d="M26 47h12l-6 14z" fill="{O}"/>')
w("report", f'<rect x="8" y="4" width="48" height="56" rx="6" fill="#fff" stroke="{I}" stroke-width="3"/><rect x="17" y="34" width="8" height="16" rx="2" fill="{B}"/><rect x="28" y="24" width="8" height="26" rx="2" fill="{O}"/><rect x="39" y="14" width="8" height="36" rx="2" fill="{G}"/><path d="M16 14h14" stroke="{S}" stroke-width="4" stroke-linecap="round"/>')
w("history", f'<circle cx="33" cy="33" r="25" fill="#fff" stroke="{B}" stroke-width="5"/><path d="M33 18v16l11 7" stroke="{I}" stroke-width="5" fill="none" stroke-linecap="round" stroke-linejoin="round"/><path d="M2 20l6 12 11-8z" fill="{B}"/>')
w("edit", f'<path d="M44 6l14 14-34 34-18 4 4-18z" fill="{O}" stroke="#D97700" stroke-width="3" stroke-linejoin="round"/><path d="M37 13l14 14" stroke="#fff" stroke-width="4"/><path d="M10 40l14 14-18 4z" fill="#FFE3B8"/><path d="M7 52l5 5-6 1z" fill="{I}"/>')
w("profile", f'<rect x="4" y="8" width="56" height="48" rx="8" fill="{B}"/><circle cx="22" cy="27" r="8" fill="#FFD9B0"/><path d="M9 48c0-16 26-16 26 0z" fill="{O}"/><path d="M41 22h13M41 32h13M41 42h8" stroke="#fff" stroke-width="4.500" stroke-linecap="round"/>')
w("close", f'<path d="M16 16l32 32M48 16L16 48" stroke="{I}" stroke-width="9" stroke-linecap="round"/>')
w("arrow_down", f'<path d="M14 24l18 18 18-18" stroke="{I}" stroke-width="9" fill="none" stroke-linecap="round" stroke-linejoin="round"/>')
w("hand", f'<path d="M24 30V10c0-7 10-7 10 0v16l16 4c5 1 7 4 6 9l-3 14c-1 5-4 7-9 7H31c-4 0-6-1-8-4L11 41c-3-5 3-9 7-6z" fill="#FFE0BD" stroke="{I}" stroke-width="3.500" stroke-linejoin="round"/>')
w("speaker", f'<path d="M6 24h12L34 10v44L18 40H6z" fill="{I}"/><path d="M42 22c6 5 6 15 0 20M49 14c11 9 11 27 0 36" stroke="{O}" stroke-width="5" fill="none" stroke-linecap="round"/>')
w("coins", "".join(f'<ellipse cx="{x}" cy="{y}" rx="17" ry="7" fill="#FFC531" stroke="#C98A00" stroke-width="3"/>' for x, y in [(22, 54), (22, 46), (22, 38), (42, 50), (42, 42), (42, 34), (42, 26)]) + '<ellipse cx="42" cy="25" rx="9" ry="3" fill="#FFE695"/><ellipse cx="22" cy="37" rx="9" ry="3" fill="#FFE695"/>')
w("dice", '<rect x="10" y="10" width="44" height="44" rx="11" fill="#FF9F1C" stroke="#C96A00" stroke-width="3"/><g fill="#fff"><circle cx="22" cy="22" r="4.5"/><circle cx="42" cy="22" r="4.5"/><circle cx="32" cy="32" r="4.5"/><circle cx="22" cy="42" r="4.5"/><circle cx="42" cy="42" r="4.5"/></g>')
