#!/usr/bin/env python3
"""Draws the game's portraits: 15 player avatars, Mark and the employees.

All art is original and made of the parts below. Output: SVG files in
<out>/svg, which tools/art/render_svg.js turns into PNG textures.
    python3 tools/art/gen_avatars.py <out>
"""
import colorsys, os, sys

SKIN = {"pale": "#FBDCC4", "fair": "#F6C9A3", "tan": "#E3A97A", "olive": "#D49A6A", "brown": "#A96F46", "dark": "#7A4A2E"}
INK = "#22314A"


def shade(c, f):
    r, g, b = [int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    if f < 0:
        r, g, b = r * (1 + f), g * (1 + f), b * (1 + f)
    else:
        r, g, b = r + (1 - r) * f, g + (1 - g) * f, b + (1 - b) * f
    return "#%02X%02X%02X" % tuple(int(max(0, min(1, v)) * 255) for v in (r, g, b))


def p(d, fill="none", stroke=None, w=0, extra=""):
    s = f' stroke="{stroke}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"' if stroke else ""
    return f'<path d="{d}" fill="{fill}"{s} {extra}/>'


def el(x, y, rx, ry, fill, extra=""):
    return f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{fill}" {extra}/>'


def rect(x, y, w, h, fill, r=0, extra=""):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" {extra}/>'


# --- Backgrounds ----------------------------------------------------------------
def background(c, motif):
    lo, hi = shade(c, -0.22), shade(c, 0.35)
    m = shade(c, 0.22)
    out = (f'<defs><radialGradient id="bg" cx="50%" cy="34%" r="75%"><stop offset="0" stop-color="{hi}"/>'
           f'<stop offset="1" stop-color="{lo}"/></radialGradient></defs><rect width="256" height="256" fill="url(#bg)"/>')
    g = {
        "derrick": p("M30 214L52 62h12l22 152M38 160h40M44 118h28M48 88h20M38 160l34-42M44 118l24-30M78 160l-34-42M200 214l16-110h10l16 110M206 176h30M210 140h22", "none", m, 6),
        "city": rect(8, 110, 34, 146, m, 4) + rect(48, 70, 30, 186, m, 4) + rect(178, 88, 32, 168, m, 4) + rect(216, 126, 34, 130, m, 4)
                + "".join(rect(x, y, 7, 10, shade(c, 0.42)) for x, y in [(56, 86), (56, 108), (67, 97), (18, 128), (29, 146), (186, 104), (198, 122), (186, 140), (224, 144), (236, 162)]),
        "gear": "".join(f'<g transform="translate({x} {y}) scale({k})">' + "".join(f'<rect x="-9" y="-52" width="18" height="26" rx="4" fill="{m}" transform="rotate({a})"/>' for a in range(0, 360, 45))
                + f'<circle r="38" fill="{m}"/><circle r="17" fill="{shade(c, -0.02)}"/></g>' for x, y, k in [(46, 70, 1.0), (214, 112, .8)]),
        "chart": p("M14 190L58 132L96 158L160 84L196 104L246 40", "none", m, 11) + p("M246 40l-28 4M246 40l-6 28", "none", m, 11),
        "road": p("M88 256L118 60h20L168 256z", m) + p("M128 74v20M128 112v24M128 156v30", "none", shade(c, .5), 7) + p("M0 118q44-46 96-20M160 98q50-30 96 18", "none", m, 12),
        "globe": f'<circle cx="128" cy="104" r="98" fill="none" stroke="{m}" stroke-width="7"/>' + p("M30 104h196M128 6v196M44 54q84 40 168 0M44 154q84-40 168 0", "none", m, 6)
                 + el(128, 104, 46, 98, "none", f'stroke="{m}" stroke-width="6"'),
        "coins": "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{m}"/><circle cx="{x}" cy="{y}" r="{r*.68}" fill="none" stroke="{shade(c,.45)}" stroke-width="4"/>' for x, y, r in [(38, 60, 24), (218, 82, 28), (24, 158, 18), (236, 170, 17), (80, 22, 14), (178, 24, 15)]),
        "bolt": p("M52 20L22 100h26l-14 70 58-92H62l20-58zM214 60l-24 62h20l-10 52 44-70h-22l14-44z", m),
        "waves": "".join(p(f"M-10 {y}q22-20 44 0t44 0t44 0t44 0t44 0t44 0t44 0", "none", m, 8) for y in (150, 176, 202)) + p("M24 142V60h38v82M34 60V34h18v26M196 142V80h42v62M207 80l10-30 10 30", "none", m, 7),
        "rays": "".join(f'<path d="M128 110L{128+300*__import__("math").cos(a)} {110+300*__import__("math").sin(a)}L{128+300*__import__("math").cos(a+.19)} {110+300*__import__("math").sin(a+.19)}z" fill="{m}" opacity=".6"/>' for a in [i * .4488 for i in range(14)]),
        "dots": "".join(f'<circle cx="{x}" cy="{y}" r="7" fill="{m}"/>' for x in range(18, 256, 44) for y in range(22, 240, 44)),
    }
    return out + g[motif]


# --- Clothes --------------------------------------------------------------------
BODY = "M22 256C22 214 58 199 100 190L128 200L156 190C198 199 234 214 234 256Z"
SLIM = "M40 256C40 216 70 202 104 192L128 200L152 192C186 202 216 216 216 256Z"


def folds(c, slim=False):
    x = 10 if slim else 0
    return p(f"M{58+x} 256q-2-22 6-34M{198-x} 256q2-22-6-34", "none", shade(c, -.2), 4)


def suit(c, shirt="#FFFFFF", tie=None, slim=False, bow=None, square=None, pin=None, stripe=False):
    b = SLIM if slim else BODY
    o = p(b, c)
    if stripe:
        o += "".join(p(f"M{x} 256V{y}", "none", shade(c, .16), 1.6) for x, y in [(44, 224), (58, 214), (72, 207), (184, 207), (198, 214), (212, 224)])
    o += folds(c, slim) + p("M100 186L128 252L156 186L128 200Z", shirt) + p("M100 186L128 256H112L84 196Z", shade(c, .1)) + p("M156 186L128 256H144L172 196Z", shade(c, -.12))
    o += p("M84 196l-6 26 16-2zM172 196l6 26-16-2z", shade(c, .18))
    if tie:
        o += p("M121 204h14l-3 13 8 39h-24l8-39z", tie) + p("M121 204h14l-3 11h-8z", shade(tie, -.2))
    if bow:
        o += p("M128 208l-22-11v24zM128 208l22-11v24z", bow) + el(128, 208, 6, 7, shade(bow, -.2))
    o += p("M100 186L128 208L112 220L94 194ZM156 186L128 208L144 220L162 194Z", shade(shirt, -.06))
    if square:
        o += p("M170 226l8-10 6 8 8-7 2 13h-24z", square)
    if pin:
        o += f'<circle cx="88" cy="222" r="5" fill="{pin}"/>'
    return o


def coverall(c, tape="#FFE45C", zip_c="#D8DEE8", slim=False):
    b = SLIM if slim else BODY
    return (p(b, c) + folds(c, slim) + p("M100 188L128 218L156 188L166 196L128 236L90 196Z", shade(c, .16)) + p("M128 226V256", "none", zip_c, 5)
            + p("M62 206L74 256H92L80 200ZM194 206L182 256H164L176 200Z", tape) + p("M67 206L79 256M189 206L177 256", "none", "#FFFFFF", 4))


def hoodie(c, inner):
    return (p(BODY, c) + folds(c) + p("M84 196Q128 250 172 196Q166 176 128 178Q90 176 84 196Z", shade(c, -.18)) + p("M98 190L128 226L158 190L128 200Z", inner)
            + p("M112 220v24M144 220v24", "none", "#FFFFFF", 5) + p("M92 256q0-14 14-14h44q14 0 14 14", shade(c, -.1)))


def polo(c, trim, badge=None):
    o = p(BODY, c) + folds(c) + p("M100 188L128 230L156 188L128 198Z", shade(c, -.25)) + p("M98 184L128 212L108 226L88 194ZM158 184L128 212L148 226L168 194Z", trim) + p("M128 214v22", "none", shade(c, -.25), 3)
    if badge:
        o += rect(160, 222, 34, 18, "#FFFFFF", 4) + rect(165, 227, 24, 3, badge) + rect(165, 233, 16, 3, "#A9B2C2")
    return o


def leather(c, shirt):
    return (p(BODY, c) + folds(c) + p("M102 188L128 256L154 188L128 200Z", shirt) + p("M100 186L122 256H92L72 206Z", shade(c, .14)) + p("M156 186L134 256H164L184 206Z", shade(c, .06))
            + p("M84 216l22 12M172 216l-22 12", "none", "#C9D1DD", 4))


def turtleneck(c, coat, slim=True):
    b = SLIM if slim else BODY
    return p(b, coat) + folds(coat, slim) + p("M102 170h52v24L128 256L102 194Z", c) + p("M102 170h52v18q-26 12-52 0z", shade(c, .14)) + p("M100 190L122 256H100L80 202ZM156 190L134 256H156L176 202Z", shade(coat, .13))


def blouse(c, coat, necklace=None):
    o = p(SLIM, coat) + folds(coat, True) + p("M104 190L128 250L152 190L128 196Z", c) + p("M104 188L126 256H102L82 202Z", shade(coat, .12)) + p("M152 188L130 256H154L174 202Z", shade(coat, -.1))
    if necklace:
        o += p("M108 190Q128 226 148 190", "none", necklace, 3.4) + f'<circle cx="128" cy="211" r="5.5" fill="{necklace}"/>'
    return o


def vest(c, shirt, tie=None):
    o = p(BODY, shirt) + folds(shirt) + p("M78 201L128 256H70ZM178 201L128 256H186Z", c) + p("M78 201L92 196L128 246L164 196L178 201L186 256H70Z", c) + p("M92 196L128 242L164 196L128 200Z", shirt)
    if tie:
        o += p("M121 204h14l-3 11 5 28-9 8-9-8 5-28z", tie)
    return o + p("M100 186L128 208L112 220L94 194ZM156 186L128 208L144 220L162 194Z", shade(shirt, -.08)) + "".join(f'<circle cx="128" cy="{y}" r="2.6" fill="{shade(c,.45)}"/>' for y in (249,))


def overalls(c, shirt):
    return p(BODY, shirt) + folds(shirt) + p("M102 188L128 214L154 188L160 196L128 226L96 196Z", shade(shirt, .2)) + p("M70 202L86 197L94 230H162L170 197L186 202L190 256H66Z", c) + rect(104, 238, 48, 18, shade(c, -.14), 3) \
        + '<circle cx="93" cy="233" r="5" fill="#FFD34D"/><circle cx="163" cy="233" r="5" fill="#FFD34D"/>'


# --- Head -----------------------------------------------------------------------
HEADS = {
    "oval": "M84 104C84 70 104 54 128 54S172 70 172 104C172 140 152 168 128 168S84 140 84 104Z",
    "round": "M80 108C80 72 102 56 128 56S176 72 176 108C176 142 156 165 128 165S80 142 80 108Z",
    "square": "M82 100C82 70 102 54 128 54S174 70 174 100V128C174 154 152 170 128 170S82 154 82 128Z",
    "long": "M87 100C87 68 106 52 128 52S169 68 169 100C169 146 150 174 128 174S87 146 87 100Z",
    "heart": "M84 100C84 68 104 54 128 54S172 68 172 100C172 134 146 168 128 168S84 134 84 100Z",
}


def head(shape, skin):
    s = SKIN[skin]
    neck = p("M106 146V188Q128 212 150 188V146Z", shade(s, -.14)) + p("M106 158Q128 186 150 158V170Q128 194 106 170Z", shade(s, -.26))
    ears = "".join(el(x, 114, 11, 15, s) + el(x + d, 114, 5.5, 8.5, shade(s, -.16)) for x, d in ((82, 1), (174, -1)))
    face = p(HEADS[shape], s)
    cheeks = el(98, 132, 11, 7, "#F0705A", 'opacity=".22"') + el(158, 132, 11, 7, "#F0705A", 'opacity=".22"')
    return neck, ears + face + cheeks


def eyes(kind="normal", iris="#5B3A22", lash=False):
    o = ""
    for x, d in ((108, -1), (148, 1)):
        if kind == "happy":
            o += p(f"M{x-9} 114Q{x} 103 {x+9} 114", "none", INK, 5)
            continue
        ry = {"normal": 8.6, "wide": 10, "narrow": 6.2}[kind]
        o += el(x, 112, 9.6, ry, "#FFFFFF") + el(x + .6, 112.6, 5.6, min(6.2, ry), iris) + el(x + .6, 112.6, 2.9, 3.2, "#1B2536") + el(x + 2.4, 110, 1.9, 1.9, "#FFFFFF")
        o += p(f"M{x-10} {112-ry*.55}Q{x} {112-ry*1.45} {x+10} {112-ry*.55}", "none", INK, 3.4 if not lash else 4.4)
        if lash:
            o += p(f"M{x+d*9.5} {112-ry*.6}l{d*5}-4", "none", INK, 3.2)
    return o


def brows(c, kind="soft", w=5.5):
    d = {"soft": "M97 97Q107 90 118 95M159 97Q149 90 138 95", "stern": "M96 92L118 98M160 92L138 98", "up": "M97 93Q107 84 118 91M159 97Q149 91 138 95",
         "flat": "M97 95H118M159 95H138", "thin": "M97 95Q107 87 119 93M159 95Q149 87 137 93"}[kind]
    return p(d, "none", c, w)


def nose(skin, kind="soft"):
    s = shade(SKIN[skin], -.24)
    return {"soft": p("M124 129Q128 133 133 129", "none", s, 4), "big": p("M129 112Q121 128 122 131Q128 137 136 131", "none", s, 4.4), "small": p("M126 128Q128 130 131 128", "none", s, 3.6),
            "straight": p("M129 114V128Q129 132 123 131", "none", s, 4)}[kind]


def mouth(kind="smile"):
    c = "#8E3B32"
    return {
        "smile": p("M112 143Q128 157 144 143", "none", c, 4.6),
        "grin": p("M109 141Q128 145 147 141Q143 160 128 160T109 141Z", "#7A2A28") + p("M113 142.5Q128 146 143 142.5L141 149Q128 152 115 149Z", "#FFFFFF"),
        "smirk": p("M114 147Q130 152 145 141", "none", c, 4.6),
        "serious": p("M114 147Q128 144 142 147", "none", c, 4.6),
        "lips": p("M114 144Q121 139 128 142Q135 139 142 144Q128 157 114 144Z", "#D2473F") + p("M116 144.5Q128 147 140 144.5", "none", "#A5302C", 2.2),
        "open": p("M116 143H140Q138 156 128 156T116 143Z", "#7A2A28") + p("M119 143h18v4h-18z", "#FFFFFF"),
    }[kind]


def beard(kind, c):
    return {
        "full": p("M81 112C86 128 98 131 110 132Q128 124 146 132C158 131 170 128 175 112C178 158 154 180 128 180S78 158 81 112Z", c) + p("M110 140Q128 133 146 140Q143 152 128 152T110 140Z", shade(c, -.22)),
        "goatee": p("M110 137Q128 129 146 137Q150 170 128 174Q106 170 110 137Z", c),
        "stubble": p("M83 118C88 132 100 134 112 134Q128 128 144 134C156 134 168 132 173 118C174 152 152 170 128 170S82 152 83 118Z", c, extra='opacity=".28"'),
        "moustache": p("M128 134Q117 128 102 140Q114 148 128 140Q142 148 154 140Q139 128 128 134Z", c),
        "handlebar": p("M128 133Q114 128 100 141Q92 146 90 136Q90 152 106 149Q120 148 128 140Q136 148 150 149Q166 152 166 136Q164 146 156 141Q142 128 128 133Z", c),
        "chin": p("M118 157Q128 152 138 157Q138 174 128 175Q118 174 118 157Z", c),
        "sides": p("M81 100L90 96L94 132Q106 150 128 152Q150 150 162 132L166 96L175 100Q176 178 128 180Q80 178 81 100Z", c),
    }[kind]


# --- Hair: (behind the head, over the head) ---------------------------------------
def hair(kind, c):
    d, l = shade(c, -.18), shade(c, .2)
    none = ""
    H = {
        "quiff": (none, p("M80 106C76 62 98 34 140 36C166 32 182 54 176 106C172 96 170 88 166 80C150 86 122 82 106 70C96 80 86 90 80 106Z", c) + p("M104 62Q128 42 160 54", "none", l, 5)),
        "side": (none, p("M80 104C74 60 98 42 130 42C164 42 182 62 176 104C172 94 170 86 166 78C140 82 118 78 102 62C96 76 86 86 80 104Z", c) + p("M102 62Q124 50 154 56", "none", d, 4)),
        "slick": (none, p("M81 100C78 58 100 42 128 42S178 58 175 100C170 84 160 70 128 70S86 84 81 100Z", c) + "".join(p(f"M{x} 66Q{x2} 52 {x2+2} 46", "none", l, 3) for x, x2 in ((104, 112), (118, 122), (134, 134), (150, 146)))),
        "buzz": (none, p("M82 98C80 62 102 48 128 48S176 62 174 98C168 80 158 74 128 74S88 80 82 98Z", c, extra='opacity=".9"')),
        "bald": (none, p("M81 118C76 104 78 92 84 84Q86 98 90 112ZM175 118C180 104 178 92 172 84Q170 98 166 112Z", c) + el(112, 68, 14, 7, "#FFFFFF", 'opacity=".28" transform="rotate(-24 112 68)"')),
        "receding": (none, p("M80 112C74 78 88 56 108 50Q98 66 94 84Q86 96 80 112ZM176 112C182 78 168 56 148 50Q158 66 162 84Q170 96 176 112Z", c) + p("M108 50Q128 42 148 50Q128 58 108 50Z", c)),
        "curly": (none, "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}"/>' for x, y, r in [(84, 88, 15), (90, 68, 17), (106, 52, 18), (128, 46, 19), (150, 52, 18), (166, 68, 17), (172, 88, 15), (116, 64, 15), (140, 64, 15)])
                  + "".join(p(f"M{x-6} {y}q6-8 12 0", "none", l, 3) for x, y in [(92, 62), (110, 48), (132, 42), (154, 52), (166, 74)])),
        "afro": ("".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}"/>' for x, y, r in [(128, 74, 66), (74, 100, 26), (182, 100, 26)]), p("M82 100C84 70 104 62 128 62S172 70 174 100C176 60 158 40 128 40S80 60 82 100Z", c)),
        "long": (p("M72 100C68 46 98 32 128 32S188 46 184 100C184 140 196 176 188 214Q168 222 156 200H100Q88 222 68 214C60 176 72 140 72 100Z", c),
                 p("M81 110C76 60 100 42 132 42C164 42 180 62 175 110C168 92 156 74 136 66C122 84 96 88 81 110Z", c) + p("M136 64Q150 72 164 92", "none", l, 4)),
        "bob": (p("M74 104C68 50 98 34 128 34S188 50 182 104C182 128 186 146 178 160Q162 164 154 150H102Q94 164 78 160C70 146 74 128 74 104Z", c),
                p("M80 112C76 62 98 44 128 44S180 62 176 112Q170 84 150 78Q120 84 98 76Q86 88 80 112Z", c) + p("M100 62Q124 52 150 60", "none", l, 5)),
        "bun": (f'<circle cx="128" cy="34" r="22" fill="{c}"/>' + p("M114 30q14-14 28 0", "none", l, 4) + p("M78 104C74 56 100 40 128 40S182 56 178 104Q180 120 174 128H82Q76 120 78 104Z", c),
                p("M81 108C78 62 100 46 128 46S178 62 175 108C170 86 154 70 128 68C102 70 86 86 81 108Z", c) + p("M128 48V66", "none", d, 3)),
        "ponytail": (p("M164 60C206 52 216 96 200 146Q196 160 184 152C194 116 190 88 160 84Z", c) + p("M78 104C74 54 100 38 128 38S182 54 178 104V120H78Z", c),
                     p("M81 108C76 60 102 44 128 44S180 60 175 108C170 88 158 78 140 70C120 78 96 78 81 108Z", c)),
        "wavy": (p("M72 104C62 50 98 30 130 32C166 30 192 54 184 102C192 122 184 134 190 152C196 176 178 190 164 176H94C78 192 60 176 66 152C72 134 64 122 72 104Z", c),
                 p("M80 112C74 62 98 42 120 42C126 50 134 50 140 42C166 44 182 66 176 112C170 94 166 84 158 76C140 84 126 74 122 62C110 82 90 88 80 112Z", c) + p("M74 128q8 12 0 26M182 128q-8 12 0 26", "none", l, 4)),
        "silver": (none, p("M80 108C72 66 92 40 126 40C164 38 184 64 176 108C172 98 172 88 166 78C156 68 138 72 116 62C102 66 92 84 80 108Z", c) + p("M112 58Q132 46 160 62M104 68Q100 72 96 80", "none", l, 4)),
        "undercut": (none, p("M80 100C80 84 82 74 88 66L92 96ZM176 100C176 84 174 74 168 66L164 96Z", d) + p("M86 80C80 44 116 28 150 36C178 40 182 62 170 84C156 72 120 78 86 80Z", c) + p("M104 56Q128 40 160 52", "none", l, 5)),
        "spiky": (none, p("M80 108L76 76L88 80L84 54L102 64L106 38L122 54L134 32L144 54L162 40L162 62L180 56L172 80L180 82L175 108Q168 82 150 80Q128 74 104 80Q88 88 80 108Z", c)),
        "none": (none, none),
    }
    return H[kind]


# --- Hats and accessories -----------------------------------------------------------
def hardhat(c):
    return p("M78 92C76 52 98 34 128 34S180 52 178 92Z", c) + p("M112 36Q128 28 144 36L140 90H116Z", shade(c, .3)) + p("M66 90Q128 74 190 90Q194 100 186 102Q128 86 70 102Q62 100 66 90Z", shade(c, -.14)) + p("M90 74Q92 52 108 44", "none", "#FFFFFF", 5, 'opacity=".5"')


def cap(c, logo="#FFFFFF"):
    return p("M80 92C78 54 100 40 128 40S178 54 176 92Z", c) + p("M80 86Q128 70 176 86L196 100Q190 106 176 101Q128 88 80 98Z", shade(c, -.2)) + f'<circle cx="128" cy="62" r="11" fill="{logo}"/>' + p("M128 54q8 9 0 15q-8-6 0-15z", c)


def cowboy(c):
    return p("M44 84Q60 98 128 86Q196 98 212 84Q206 108 128 106Q50 108 44 84Z", c) + p("M84 90C80 52 92 30 108 34Q128 44 148 34C164 30 176 52 172 90Q128 80 84 90Z", shade(c, .1)) + p("M84 88Q128 76 172 88V78Q128 66 84 78Z", shade(c, -.35)) + p("M108 36Q128 52 148 36", "none", shade(c, -.16), 4)


def flatcap(c):
    return p("M76 88C70 56 104 40 134 42C170 42 186 64 180 90Q128 74 76 88Z", c) + p("M76 88Q120 72 168 84L190 92Q184 104 160 98Q116 90 76 96Z", shade(c, -.2)) + p("M100 58Q124 48 150 54M96 70Q128 60 166 70", "none", shade(c, .16), 3)


def captain(c="#FFFFFF"):
    return p("M66 66Q76 34 128 32T190 66Q172 78 128 76T66 66Z", c) + p("M80 72Q128 82 176 72V88Q128 98 80 88Z", "#1F2C44") + p("M80 88Q128 98 176 88Q172 104 128 106T80 88Z", "#111A2B") + '<circle cx="128" cy="80" r="9" fill="#FFC531"/>'


def glasses(c, kind="round", tint=None):
    f = tint or "#FFFFFF"
    op = ".92" if tint else ".22"
    if kind == "round":
        lens = "".join(f'<circle cx="{x}" cy="112" r="16" fill="{f}" fill-opacity="{op}" stroke="{c}" stroke-width="4.4"/>' for x in (107, 149))
    elif kind == "aviator":
        lens = p("M89 102H121Q124 126 107 128Q90 126 89 102ZM135 102H167Q166 126 149 128Q132 126 135 102Z", f, c, 3.6, f'fill-opacity="{op}"')
    elif kind == "cat":
        lens = p("M86 98L122 104Q122 126 106 126Q90 126 86 98ZM170 98L134 104Q134 126 150 126Q166 126 170 98Z", f, c, 4.4, f'fill-opacity="{op}"')
    else:
        lens = p("M90 101H122V118Q122 124 116 124H96Q90 124 90 118ZM134 101H166V118Q166 124 160 124H140Q134 124 134 118Z", f, c, 4.4, f'fill-opacity="{op}"')
    out = lens + p("M122 108Q128 104 134 108M90 108L82 106M166 108L174 106", "none", c, 4)
    if tint:
        out += p("M97 108l8-5M139 108l8-5", "none", "#FFFFFF", 3.4, 'opacity=".7"')
    return out


def goggles(c):
    return p("M80 74Q128 58 176 74V92Q128 76 80 92Z", "#2B3446") + p("M88 68Q108 60 124 64V86Q108 82 90 90ZM168 68Q148 60 132 64V86Q148 82 166 90Z", c, "#D8DEE8", 4) + p("M96 74l12-6M140 74l12-4", "none", "#FFFFFF", 3.5, 'opacity=".8"')


def headset(c="#22314A"):
    return p("M78 108C74 54 100 34 128 34S182 54 178 108", "none", c, 8) + rect(68, 98, 18, 32, c, 8) + rect(170, 98, 18, 32, c, 8) + p("M76 130Q80 152 108 152", "none", c, 4.5) + el(111, 152, 7, 5, "#FF9F1C")


def earrings(c):
    return f'<circle cx="80" cy="134" r="5" fill="{c}"/><circle cx="176" cy="134" r="5" fill="{c}"/>'


def scarf(c):
    return p("M92 178Q128 206 164 178Q172 192 162 202Q128 222 94 202Q84 192 92 178Z", c) + p("M140 206l22 44 16-6-20-44z", shade(c, -.14)) + p("M98 190Q128 212 158 190", "none", shade(c, .24), 4)


def smudge():
    return el(158, 128, 10, 4.5, "#3A3A44", 'opacity=".45" transform="rotate(-20 158 128)"') + el(100, 88, 7, 3.5, "#3A3A44", 'opacity=".35" transform="rotate(15 100 88)"')


def freckles():
    return "".join(f'<circle cx="{x}" cy="{y}" r="1.8" fill="#C9764A"/>' for x, y in [(94, 126), (101, 129), (97, 132), (155, 129), (162, 126), (159, 132)])


def wrinkles(skin):
    s = shade(SKIN[skin], -.2)
    return p("M108 78Q128 73 148 78M90 124q-4-2-6-6M166 124q4-2 6-6", "none", s, 3)


def compose(bg, body, shape, skin, hair_kind, hair_c, parts, over=""):
    back, front = hair(hair_kind, hair_c)
    neck, face = head(shape, skin)
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">' + background(*bg)
            + f'<g transform="translate(-7.7 6) scale(1.06)">' + back + neck + body + face + parts + front + over + "</g></svg>\n")


def player_avatars():
    A = {}
    A["01_young_entrepreneur"] = compose(("#38B6A6", "bolt"), hoodie("#FF8A1E", "#FFFFFF"), "oval", "fair", "quiff", "#8A4B22",
        eyes("wide", "#3B7A4B") + brows("#6E3A18", "up") + nose("fair", "small") + mouth("grin") + freckles())
    A["02_businessman"] = compose(("#5B7FB5", "city"), suit("#2C3E5C", tie="#C8372D", square="#FFFFFF"), "square", "fair", "silver", "#8D95A3",
        eyes("normal", "#3E6EA8") + brows("#6F7787", "flat", 6.5) + nose("fair", "big") + mouth("smirk") + wrinkles("fair") + beard("stubble", "#6F7787"))
    A["03_oil_engineer"] = compose(("#F2A53B", "derrick"), coverall("#2468B8"), "oval", "olive", "none", "#2B2320",
        eyes("normal", "#4A2F1C") + brows("#2B2320", "soft", 6.5) + beard("goatee", "#2B2320") + nose("olive", "straight") + mouth("smile"), hardhat("#FFFFFF") + glasses("#22314A", "rect"))
    A["04_network_director"] = compose(("#8E6BD6", "road"), blouse("#FFFFFF", "#7A2FA0", "#FFD34D"), "heart", "brown", "bob", "#2A1A16",
        eyes("normal", "#3A2416", True) + brows("#2A1A16", "thin", 4.6) + nose("brown", "soft") + mouth("lips"), earrings("#FFD34D"))
    A["05_mechanic"] = compose(("#D9634C", "gear"), overalls("#3B5C86", "#E9EEF5"), "round", "tan", "none", "#5A3318",
        eyes("happy") + brows("#5A3318", "soft", 7) + beard("full", "#7B4420") + nose("tan", "big") + mouth("grin") + smudge(), cap("#D8392B"))
    A["06_oil_owner"] = compose(("#C98B4A", "derrick"), suit("#F1E3C8", "#7B2B22", bow="#22314A"), "square", "fair", "receding", "#E9E6DF",
        eyes("narrow", "#3E6EA8") + brows("#D9D5CC", "stern", 7) + nose("fair", "big") + mouth("smile") + beard("handlebar", "#E9E6DF"), cowboy("#A3663A"))
    A["07_woman_entrepreneur"] = compose(("#F07FA0", "chart"), blouse("#FFE9D6", "#E2453C"), "heart", "pale", "long", "#C4511F",
        eyes("wide", "#3B8A5A", True) + brows("#9C3E14", "thin", 4.6) + nose("pale", "small") + mouth("lips") + freckles(), earrings("#FFFFFF"))
    A["08_young_manager"] = compose(("#4FA8E8", "dots"), polo("#2FA866", "#FFFFFF", "#FF9F1C"), "round", "tan", "side", "#1E1B1D",
        eyes("wide", "#3A2416") + brows("#1E1B1D", "soft") + nose("tan", "soft") + mouth("open"), glasses("#22314A", "round"))
    A["09_corporate_director"] = compose(("#6A7488", "city"), turtleneck("#E9EDF3", "#1C2433"), "long", "pale", "bun", "#1D1D24",
        eyes("narrow", "#5A6B7D", True) + brows("#1D1D24", "stern", 4.8) + nose("pale", "straight") + mouth("serious"), glasses("#C8372D", "cat") + earrings("#C9D1DD"))
    A["10_platform_worker"] = compose(("#3C9BC4", "waves"), coverall("#F26A21", "#D9FF5C"), "square", "dark", "none", "#17120F",
        eyes("normal", "#2A1A10") + brows("#17120F", "flat", 7) + beard("stubble", "#17120F") + nose("dark", "big") + mouth("grin"), hardhat("#FFC21F") + goggles("#7FD4F2"))
    A["11_fleet_owner"] = compose(("#56A95B", "road"), leather("#5B3A29", "#EDE7DC"), "round", "fair", "none", "#A8622C",
        eyes("normal", "#3E6EA8") + brows("#A8622C", "soft", 6.5) + beard("sides", "#A8622C") + nose("fair", "big") + mouth("smirk"), flatcap("#4A5563"))
    A["12_finance_director"] = compose(("#3FA57C", "coins"), vest("#22314A", "#DCEBFA", "#E0A526"), "long", "brown", "buzz", "#1A1412",
        eyes("normal", "#3A2416") + brows("#1A1412", "flat", 5.5) + nose("brown", "straight") + mouth("smile") + beard("chin", "#1A1412"), glasses("#E0A526", "round"))
    A["13_energy_magnate"] = compose(("#F4B72E", "rays"), suit("#5A1F2B", "#1B1B22", stripe=True, pin="#FFD34D"), "oval", "olive", "slick", "#17161B",
        brows("#17161B", "stern", 6.5) + nose("olive", "straight") + mouth("smirk") + beard("moustache", "#17161B"), glasses("#E0A526", "aviator", "#33241C"))
    A["14_logistician"] = compose(("#5CB8D6", "dots"), polo("#1F5FA8", "#FF9F1C", "#2F7DE1"), "oval", "tan", "ponytail", "#4A2A1A",
        eyes("wide", "#4A2F1C", True) + brows("#4A2A1A", "thin", 5) + nose("tan", "small") + mouth("grin"), headset())
    A["15_corporation_founder"] = compose(("#3E62B8", "globe"), suit("#F4F6FA", "#22314A", tie=None, square="#FF9F1C", pin="#FFC531"), "oval", "dark", "afro", "#CDD3DC",
        eyes("normal", "#2A1A10") + brows("#B9C0CB", "up", 6.5) + nose("dark", "soft") + mouth("smile") + wrinkles("dark") + beard("goatee", "#CDD3DC") + mouth("smile"))
    return A


def staff_portraits():
    """Mark and 24 employees; odd numbers are women (see Avatar.FEMALE)."""
    out = {"00": compose(("#FFB648", "rays"), polo("#FF8A1E", "#FFFFFF", "#28A960"), "round", "fair", "none", "#B9BEC7",
        eyes("happy") + brows("#9BA2AE", "soft", 7) + beard("moustache", "#C6CBD4") + nose("fair", "big") + mouth("smile") + wrinkles("fair"),
        p("M80 100l4 20 8-4-3-18zM176 100l-4 20-8-4 3-18z", "#B9BEC7") + cap("#FF8A1E"))}
    skins = ["fair", "tan", "brown", "pale", "olive", "dark"]
    hairs = ["#2A1D18", "#6B4226", "#A8622C", "#1B1B20", "#D9A441", "#8D95A3", "#C4511F"]
    men = ["side", "curly", "buzz", "quiff", "receding", "undercut", "spiky", "slick", "bald", "afro"]
    women = ["long", "bun", "bob", "ponytail", "wavy", "curly", "afro"]
    beards = [None, "stubble", None, "full", "moustache", None, "goatee", "sides"]
    shapes = ["oval", "round", "square", "heart", "long"]
    tops = [("#4FA8E8", polo("#2F7DE1", "#FFFFFF")), ("#6CC08B", vest("#3B5C48", "#FFFFFF", "#FF9F1C")), ("#F3B457", overalls("#3B5C86", "#FFE9C9")), ("#B79BEA", hoodie("#6C4FB8", "#FFFFFF")),
            ("#F08F7A", polo("#D8392B", "#FFE0A8")), ("#6BB8C9", suit("#35506E", tie="#28A960")), ("#E9C36A", leather("#6B4A2E", "#FFFFFF")), ("#8FB4D8", coverall("#E57A1C"))]
    for i in range(1, 25):
        woman = i % 2 == 1
        sk, hc = skins[(i * 5 + i // 6) % 6], hairs[(i * 3 + i // 7) % 7]
        if sk in ("dark", "brown") and hc in ("#D9A441", "#C4511F", "#A8622C"):
            hc = "#1B1B20"
        bg, top = tops[(i * 3 + i // 8) % 8]
        hk = women[(i // 2) % 7] if woman else men[(i // 2) % 10]
        parts = eyes(["normal", "wide", "happy", "normal"][i % 4], ["#4A2F1C", "#3E6EA8", "#3B7A4B"][i % 3], woman) + brows(shade(hc, -.15), "thin" if woman else ["soft", "flat", "up"][i % 3], 4.8 if woman else 6)
        b = None if woman else beards[(i // 2) % 8]
        if b:
            parts += beard(b, hc)
        parts += nose(sk, ["soft", "small"][i // 2 % 2] if woman else ["big", "soft", "straight"][i % 3]) + mouth(["lips", "smile", "grin"][i // 2 % 3] if woman else ["smile", "grin", "smirk", "open"][i // 2 % 4])
        over = ""
        if i % 5 == 2:
            over += glasses("#22314A", ["round", "rect"][i // 5 % 2])
        if woman and i % 3 == 0:
            over += earrings("#FFD34D")
        out["%02d" % i] = compose((bg, "dots"), top, shapes[(i * 2 + 1) % 5] if not woman else ["heart", "oval", "round"][i % 3], sk, hk, hc, parts, over)
    return out


if __name__ == "__main__":
    base = sys.argv[1]
    for folder, items in (("avatars", player_avatars()), ("portraits", staff_portraits())):
        os.makedirs(f"{base}/svg/{folder}", exist_ok=True)
        for name, svg in items.items():
            open(f"{base}/svg/{folder}/{name}.svg", "w").write(svg)
    print("ok")
