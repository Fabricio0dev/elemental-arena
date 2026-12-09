#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ELEMENTAL ARENA - Gerador deterministico de assets originais.

Produz, sem nenhum arquivo externo:
  * Spritesheets (atlas 2048x2048, frames 256x256) dos lutadores Fabricio (fogo) e Fabio (gelo)
    com 23 animacoes cada (21 obrigatorias + knockdown/getup) e o SpriteFrames .tres do Godot.
  * Projeteis, meteoros, explosoes, faiscas, ondas de choque.
  * Cenario "Floresta Destruida" em 6 camadas parallax (1920x720).
  * UI: logotipo vetorial original, emblemas, botoes A/B/C/D, analogico, retratos, fundo de menu.
  * Icone do app (512 + adaptativos Android) e splash.
  * Audio WAV 16-bit: 2 trilhas em loop perfeito + ~30 efeitos sonoros.

Uso:  python tools/generate_assets.py [--only fighters,vfx,stage,ui,audio]
Requer: Pillow, numpy  (pip install Pillow numpy)
"""
import json
import math
import os
import random
import struct
import sys
import time
import wave

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_LONG_PREFIX = "\\\\?\\"
if os.name == "nt" and not ROOT.startswith(_LONG_PREFIX):
    # Suporte a caminhos longos no Windows (limite MAX_PATH de 260 caracteres)
    ROOT = _LONG_PREFIX + os.path.normpath(ROOT)


def _norm(*parts):
    return os.path.join(*[q.replace("/", os.sep) for q in parts])


def apath(*parts):
    p = _norm(ROOT, "assets", *parts)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    return p


def rpath(*parts):
    p = _norm(ROOT, *parts)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    return p


# ---------------------------------------------------------------------------------------------
# Utilidades de cor / desenho
# ---------------------------------------------------------------------------------------------

def clamp(v, a, b):
    return a if v < a else b if v > b else v


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c1, c2, t):
    return tuple(int(round(lerp(c1[i], c2[i], t))) for i in range(len(c1)))


def shade(c, f):
    out = [int(clamp(c[i] * f, 0, 255)) for i in range(3)]
    if len(c) == 4:
        out.append(c[3])
    return tuple(out)


def with_alpha(c, a):
    return (c[0], c[1], c[2], int(clamp(a, 0, 255)))


def smooth(t):
    t = clamp(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)


def color_layer(size, color, mask):
    """RGBA layer of solid color whose alpha = mask * color alpha."""
    layer = Image.new("RGBA", size, color[:3] + (0,))
    a = color[3] if len(color) == 4 else 255
    if a < 255:
        mask = mask.point(lambda v, a=a: v * a // 255)
    layer.putalpha(mask)
    return layer


def composite_mask(canvas, mask, color, offset=(0, 0)):
    canvas.alpha_composite(color_layer(mask.size, color, mask), offset)


def glow_composite(canvas, layer, radius, strength=1.0):
    """Composite a blurred copy (glow) and then the sharp layer."""
    if radius > 0:
        g = layer.filter(ImageFilter.GaussianBlur(radius))
        if strength != 1.0:
            a = g.getchannel("A").point(lambda v: int(clamp(v * strength, 0, 255)))
            g.putalpha(a)
        canvas.alpha_composite(g)
    canvas.alpha_composite(layer)


def rot_pt(p, c, ang_deg):
    a = math.radians(ang_deg)
    ca, sa = math.cos(a), math.sin(a)
    dx, dy = p[0] - c[0], p[1] - c[1]
    return (c[0] + dx * ca - dy * sa, c[1] + dx * sa + dy * ca)


def vadd(a, b, s=1.0):
    return (a[0] + b[0] * s, a[1] + b[1] * s)


def vsub(a, b):
    return (a[0] - b[0], a[1] - b[1])


def vlen(a):
    return math.hypot(a[0], a[1])


def vnorm(a):
    l = vlen(a) or 1.0
    return (a[0] / l, a[1] / l)


def vperp(a):
    return (-a[1], a[0])


def ellipse_box(c, rx, ry):
    return [c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry]


def star_poly(c, r_out, r_in, n, rot=0.0):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = rot + math.pi * i / n
        pts.append((c[0] + math.cos(a) * r, c[1] + math.sin(a) * r))
    return pts


# ---------------------------------------------------------------------------------------------
# Ruido (value noise + fBm) em numpy
# ---------------------------------------------------------------------------------------------

def _hash2(ix, iy, seed):
    n = (ix.astype(np.uint64) * np.uint64(374761393) + iy.astype(np.uint64) * np.uint64(668265263)
         + np.uint64(seed * 1442695041 % 4294967296)) & np.uint64(0xFFFFFFFF)
    n = ((n ^ (n >> np.uint64(13))) * np.uint64(1274126177)) & np.uint64(0xFFFFFFFF)
    n = n ^ (n >> np.uint64(16))
    return (n & np.uint64(0xFFFF)).astype(np.float64) / 65535.0


def vnoise(x, y, seed=0):
    xi = np.floor(x)
    yi = np.floor(y)
    xf = x - xi
    yf = y - yi
    xi = xi.astype(np.int64) & 0xFFFFF
    yi = yi.astype(np.int64) & 0xFFFFF
    u = xf * xf * (3 - 2 * xf)
    v = yf * yf * (3 - 2 * yf)
    a = _hash2(xi, yi, seed)
    b = _hash2(xi + 1, yi, seed)
    c = _hash2(xi, yi + 1, seed)
    d = _hash2(xi + 1, yi + 1, seed)
    return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


def fbm(x, y, seed=0, octaves=5, lac=2.0, gain=0.5):
    total = np.zeros_like(x, dtype=np.float64)
    amp = 0.5
    freq = 1.0
    norm = 0.0
    for o in range(octaves):
        total += amp * vnoise(x * freq, y * freq, seed + o * 101)
        norm += amp
        amp *= gain
        freq *= lac
    return total / norm


def grid(w, h):
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
    return xs, ys


def ramp(values, stops):
    """values: float array 0..1; stops: list of (t, (r,g,b,a)). returns uint8 HxWx4."""
    v = np.clip(values, 0.0, 1.0)
    out = np.zeros(v.shape + (4,), dtype=np.float64)
    ts = [s[0] for s in stops]
    cs = [np.array(s[1], dtype=np.float64) for s in stops]
    for i in range(4):
        out[..., i] = np.interp(v, ts, [c[i] for c in cs])
    return np.clip(out, 0, 255).astype(np.uint8)


def np_img(arr):
    return Image.fromarray(arr, "RGBA")


# ---------------------------------------------------------------------------------------------
# Fonte vetorial original (letras poligonais anguladas) para logotipo / letras dos botoes
# ---------------------------------------------------------------------------------------------

GLYPHS = {
    "E": {"w": 6.2, "polys": [[(0, 0), (6.2, 0), (6.2, 1.8), (1.8, 1.8), (1.8, 4.1), (5.2, 4.1), (5.2, 5.9),
                               (1.8, 5.9), (1.8, 8.2), (6.2, 8.2), (6.2, 10), (0, 10)]]},
    "L": {"w": 6.0, "polys": [[(0, 0), (1.8, 0), (1.8, 8.2), (6.0, 8.2), (6.0, 10), (0, 10)]]},
    "M": {"w": 8.6, "polys": [[(0, 10), (0, 0), (2.0, 0), (4.3, 4.4), (6.6, 0), (8.6, 0), (8.6, 10), (6.8, 10),
                               (6.8, 3.6), (4.9, 7.2), (3.7, 7.2), (1.8, 3.6), (1.8, 10)]]},
    "N": {"w": 7.2, "polys": [[(0, 10), (0, 0), (1.9, 0), (5.4, 6.4), (5.4, 0), (7.2, 0), (7.2, 10), (5.3, 10),
                               (1.8, 3.6), (1.8, 10)]]},
    "T": {"w": 7.0, "polys": [[(0, 0), (7.0, 0), (7.0, 1.8), (4.4, 1.8), (4.4, 10), (2.6, 10), (2.6, 1.8), (0, 1.8)]]},
    "A": {"w": 7.8, "polys": [[(0, 10), (3.0, 0), (4.8, 0), (7.8, 10), (5.9, 10), (5.3, 7.9), (2.5, 7.9),
                               (1.9, 10)], ], "holes": [[(3.0, 6.2), (4.8, 6.2), (3.9, 3.0)]]},
    "R": {"w": 7.0, "polys": [[(0, 0), (5.2, 0), (6.8, 1.6), (6.8, 4.2), (5.4, 5.6), (7.2, 10), (5.2, 10),
                               (3.6, 6.0), (1.8, 6.0), (1.8, 10), (0, 10)]],
          "holes": [[(1.8, 1.7), (4.6, 1.7), (5.0, 2.1), (5.0, 3.8), (4.6, 4.3), (1.8, 4.3)]]},
    "B": {"w": 7.0, "polys": [[(0, 0), (5.2, 0), (6.6, 1.4), (6.6, 3.6), (5.6, 4.8), (7.0, 6.0), (7.0, 8.6),
                               (5.6, 10), (0, 10)]],
          "holes": [[(1.8, 1.7), (4.4, 1.7), (4.8, 2.1), (4.8, 3.5), (4.4, 4.0), (1.8, 4.0)],
                    [(1.8, 5.7), (4.8, 5.7), (5.2, 6.1), (5.2, 7.9), (4.8, 8.3), (1.8, 8.3)]]},
    "C": {"w": 6.6, "polys": [[(1.6, 0), (6.6, 0), (6.6, 1.8), (2.3, 1.8), (1.8, 2.3), (1.8, 7.7), (2.3, 8.2),
                               (6.6, 8.2), (6.6, 10), (1.6, 10), (0, 8.4), (0, 1.6)]]},
    "D": {"w": 7.0, "polys": [[(0, 0), (4.9, 0), (7.0, 2.1), (7.0, 7.9), (4.9, 10), (0, 10)]],
          "holes": [[(1.8, 1.8), (4.2, 1.8), (5.2, 2.8), (5.2, 7.2), (4.2, 8.2), (1.8, 8.2)]]},
    "S": {"w": 6.8, "polys": [[(1.5, 0), (6.6, 0), (6.6, 1.8), (2.2, 1.8), (1.7, 2.3), (1.7, 3.6), (2.2, 4.1),
                               (5.3, 4.1), (6.8, 5.6), (6.8, 8.5), (5.3, 10), (0.2, 10), (0.2, 8.2), (4.6, 8.2),
                               (5.1, 7.7), (5.1, 6.4), (4.6, 5.9), (1.5, 5.9), (0, 4.4), (0, 1.5)]]},
    "V": {"w": 7.6, "polys": [[(0, 0), (1.9, 0), (3.8, 7.3), (5.7, 0), (7.6, 0), (4.7, 10), (2.9, 10)]]},
    "O": {"w": 7.2, "polys": [[(1.8, 0), (5.4, 0), (7.2, 1.8), (7.2, 8.2), (5.4, 10), (1.8, 10), (0, 8.2), (0, 1.8)]],
          "holes": [[(2.4, 1.8), (4.8, 1.8), (5.4, 2.4), (5.4, 7.6), (4.8, 8.2), (2.4, 8.2), (1.8, 7.6), (1.8, 2.4)]]},
    "G": {"w": 7.0, "polys": [[(1.6, 0), (6.8, 0), (6.8, 1.8), (2.3, 1.8), (1.8, 2.3), (1.8, 7.7), (2.3, 8.2),
                               (5.2, 8.2), (5.2, 6.4), (3.8, 6.4), (3.8, 4.7), (7.0, 4.7), (7.0, 10), (1.6, 10),
                               (0, 8.4), (0, 1.6)]]},
    "!": {"w": 2.0, "polys": [[(0.1, 0), (1.9, 0), (1.5, 7.0), (0.5, 7.0)], [(0.1, 8.2), (1.9, 8.2), (1.9, 10), (0.1, 10)]]},
    " ": {"w": 3.2, "polys": []},
}


def text_masks(text, height, slant=0.18, spacing=1.1, pad=8):
    """Render text with the original vector glyphs. Returns (mask L, width, height)."""
    s = height / 10.0
    total_w = 0.0
    for ch in text:
        total_w += GLYPHS[ch]["w"] + spacing
    total_w -= spacing
    W = int(total_w * s + slant * height + pad * 2)
    H = int(height + pad * 2)
    mask = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(mask)
    x = 0.0
    for ch in text:
        g = GLYPHS[ch]

        def tr(p, x=x):
            px = (x + p[0]) * s + pad + (10 - p[1]) * slant * s
            py = p[1] * s + pad
            return (px, py)

        for poly in g["polys"]:
            d.polygon([tr(p) for p in poly], fill=255)
        for hole in g.get("holes", []):
            d.polygon([tr(p) for p in hole], fill=0)
        x += g["w"] + spacing
    return mask


def styled_text(text, height, grad_top, grad_bottom, outline=(10, 6, 14, 255), outline_px=6,
                glow=None, glow_radius=10, slant=0.18, bevel=True):
    m = text_masks(text, height, slant=slant, pad=outline_px + glow_radius * 2 + 6)
    W, H = m.size
    xs, ys = grid(W, H)
    t = np.clip((ys - (glow_radius * 2 + outline_px + 6)) / max(1.0, height), 0, 1)
    arr = np.zeros((H, W, 4), dtype=np.float64)
    for i in range(3):
        arr[..., i] = grad_top[i] * (1 - t) + grad_bottom[i] * t
    # metallic band
    band = np.exp(-((t - 0.47) ** 2) / 0.004) * 70
    arr[..., :3] += band[..., None]
    arr[..., 3] = 255
    fill = np_img(np.clip(arr, 0, 255).astype(np.uint8))
    fill.putalpha(m)
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    if glow:
        gm = m.filter(ImageFilter.MaxFilter(outline_px * 2 + 1)).filter(ImageFilter.GaussianBlur(glow_radius))
        out.alpha_composite(color_layer((W, H), glow, gm))
    om = m.filter(ImageFilter.MaxFilter(outline_px * 2 + 1))
    out.alpha_composite(color_layer((W, H), outline, om))
    out.alpha_composite(fill)
    if bevel:
        hi = ImageChops.multiply(m, ImageChops.invert(ImageChops.offset(m, 0, 3)))
        out.alpha_composite(color_layer((W, H), (255, 255, 255, 170), hi))
    return out


# ---------------------------------------------------------------------------------------------
# Personagens: esqueleto, poses e renderizacao cel-shaded
# ---------------------------------------------------------------------------------------------

FRAME = 256
SS = 2  # supersampling
BASE_Y = 240.0
HIP_X = 112.0
HIP_Y = 140.0
L_TORSO = 58.0
L_NECK = 9.0
R_HEAD = 17.0
L_UARM = 33.0
L_FARM = 31.0
L_THIGH = 45.0
L_SHIN = 46.0
L_FOOT = 19.0

LIGHT = (0.45, -0.89)      # luz principal: superior frontal
RIM_DIR = (-1.0, -0.25)    # luz de contorno elemental vinda de tras

DEFAULT_POSE = dict(dx=0.0, dy=0.0, rot=0.0, lean=6.0, head=-4.0, fsa=48.0, fel=95.0, bsa=28.0, bel=118.0,
                    fth=24.0, fkn=-30.0, bth=-16.0, bkn=-20.0, ffoot=0.0, bfoot=0.0, ground=True, hand="fist")


def P(**kw):
    p = dict(DEFAULT_POSE)
    p.update(kw)
    return p


def vdir(theta):
    t = math.radians(theta)
    return (math.sin(t), math.cos(t))


def updir(lean):
    t = math.radians(lean)
    return (math.sin(t), -math.cos(t))


def solve_pose(p):
    H = (HIP_X + p["dx"], HIP_Y + p["dy"])
    up = updir(p["lean"])
    right = (math.cos(math.radians(p["lean"])), math.sin(math.radians(p["lean"])))
    S = vadd(H, up, L_TORSO)
    J = {}
    J["hip"] = H
    J["sh"] = S
    J["head"] = vadd(S, updir(p["lean"] + p["head"]), L_NECK + R_HEAD)
    J["neck"] = vadd(S, updir(p["lean"] + p["head"] * 0.5), L_NECK * 0.6)
    fsh = vadd(vadd(S, right, 3), up, -3)
    bsh = vadd(vadd(S, right, -5), up, -2)
    J["fsh"], J["bsh"] = fsh, bsh
    J["felb"] = vadd(fsh, vdir(p["fsa"]), L_UARM)
    J["fwr"] = vadd(J["felb"], vdir(p["fsa"] + p["fel"]), L_FARM)
    J["belb"] = vadd(bsh, vdir(p["bsa"]), L_UARM)
    J["bwr"] = vadd(J["belb"], vdir(p["bsa"] + p["bel"]), L_FARM)
    J["ffist"] = vadd(J["fwr"], vdir(p["fsa"] + p["fel"]), 6)
    J["bfist"] = vadd(J["bwr"], vdir(p["bsa"] + p["bel"]), 6)
    fhip = vadd(H, right, 4)
    bhip = vadd(H, right, -4)
    J["fhip"], J["bhip"] = fhip, bhip
    for side, th, kn, ft in (("f", p["fth"], p["fkn"], p["ffoot"]), ("b", p["bth"], p["bkn"], p["bfoot"])):
        hip = J[side + "hip"]
        knee = vadd(hip, vdir(th), L_THIGH)
        ank = vadd(knee, vdir(th + kn), L_SHIN)
        sdir = vdir(th + kn)
        fdir = vdir(th + kn + 90 + ft)
        J[side + "knee"] = knee
        J[side + "ank"] = ank
        J[side + "sdir"] = sdir
        J[side + "fdir"] = fdir
        J[side + "foot"] = [
            vadd(ank, fdir, -6),
            vadd(vadd(ank, fdir, -6), sdir, 8),
            vadd(vadd(ank, fdir, L_FOOT), sdir, 8),
            vadd(vadd(ank, fdir, L_FOOT - 1), sdir, 3),
            vadd(vadd(ank, fdir, 7), sdir, -3),
        ]
    # torso polygon (local u,r)
    def T(u, r):
        return vadd(vadd(H, up, u), right, r)
    J["torso"] = [T(-2, -16), T(10, -15), T(24, -14), T(40, -19), T(54, -18), T(61, -11), T(62, 7), T(57, 19),
                  T(44, 22), T(28, 17), T(14, 17), T(-2, 17)]
    J["chest"] = [T(30, -16), T(44, -18), T(55, -16), T(61, -9), T(61, 7), T(56, 18), T(44, 21), T(32, 15)]
    J["belt"] = [T(1, -17), T(11, -16), T(11, 18), T(1, 18)]
    J["up"], J["right"] = up, right
    J["head_ang"] = p["lean"] + p["head"]
    # whole body rotation
    rot = p["rot"]
    if abs(rot) > 1e-6:
        for k, v in list(J.items()):
            if k in ("up", "right", "fsdir", "bsdir", "ffdir", "bfdir"):
                J[k] = rot_pt(v, (0, 0), rot)
            elif k == "head_ang":
                J[k] = v + rot
            elif isinstance(v, list):
                J[k] = [rot_pt(q, H, rot) for q in v]
            elif isinstance(v, tuple):
                J[k] = rot_pt(v, H, rot)
    # auto ground
    if p["ground"]:
        ys = [q[1] for q in J["ffoot"] + J["bfoot"]]
        ys += [J["fknee"][1] + 9, J["bknee"][1] + 9, J["head"][1] + R_HEAD + 2, J["hip"][1] + 14]
        ys += [q[1] + 4 for q in J["torso"]]
        shift = BASE_Y - max(ys)
        for k, v in list(J.items()):
            if k in ("up", "right", "fsdir", "bsdir", "ffdir", "bfdir", "head_ang"):
                continue
            if isinstance(v, list):
                J[k] = [(q[0], q[1] + shift) for q in v]
            elif isinstance(v, tuple):
                J[k] = (v[0], v[1] + shift)
    return J


class Palette:
    def __init__(self, **kw):
        self.__dict__.update(kw)


FABRICIO = Palette(
    name="fabricio", element="fire",
    outline=(26, 6, 8, 255),
    skin=((200, 134, 96, 255), (138, 78, 56, 255), (255, 176, 90, 255)),
    armor=((138, 20, 34, 255), (78, 8, 18, 255), (255, 128, 50, 255)),
    gold=((226, 174, 52, 255), (150, 98, 22, 255), (255, 234, 150, 255)),
    pants=((56, 22, 26, 255), (30, 10, 14, 255), (255, 110, 50, 255)),
    boots=((96, 18, 28, 255), (52, 8, 14, 255), (255, 120, 60, 255)),
    sash=((210, 34, 34, 255), (122, 12, 18, 255), (255, 150, 80, 255)),
    hair=((44, 18, 14, 255), (20, 8, 6, 255), (255, 120, 40, 255)),
    bracer=((90, 20, 26, 255), (48, 8, 14, 255), (255, 170, 80, 255)),
    eye=(255, 196, 50, 255),
    e1=(255, 110, 24, 255), e2=(255, 200, 70, 255), e3=(255, 248, 210, 255), e0=(200, 30, 10, 255),
)

FABIO = Palette(
    name="fabio", element="ice",
    outline=(8, 14, 32, 255),
    skin=((228, 192, 172, 255), (162, 122, 112, 255), (150, 240, 255, 255)),
    armor=((28, 66, 146, 255), (12, 32, 86, 255), (130, 232, 255, 255)),
    gold=((190, 204, 220, 255), (112, 124, 144, 255), (240, 252, 255, 255)),
    pants=((22, 32, 64, 255), (10, 16, 36, 255), (120, 220, 255, 255)),
    boots=((206, 220, 236, 255), (124, 140, 166, 255), (200, 250, 255, 255)),
    sash=((236, 244, 255, 255), (150, 176, 214, 255), (160, 240, 255, 255)),
    hair=((224, 232, 246, 255), (140, 160, 196, 255), (140, 240, 255, 255)),
    bracer=((120, 220, 250, 230), (50, 130, 190, 230), (230, 255, 255, 255)),
    eye=(70, 240, 255, 255),
    e1=(80, 196, 255, 255), e2=(180, 238, 255, 255), e3=(240, 255, 255, 255), e0=(30, 90, 200, 255),
)


class Painter:
    """Draws cel-shaded parts on a supersampled canvas."""

    def __init__(self, size, k):
        self.size = size
        self.k = k
        self.canvas = Image.new("RGBA", size, (0, 0, 0, 0))

    def S(self, p):
        return (p[0] * self.k, p[1] * self.k)

    def SP(self, pts):
        return [self.S(p) for p in pts]

    def new_mask(self):
        return Image.new("L", self.size, 0)

    def part(self, mask, pal3, outline, outline_px=3, shade_px=7, rim_px=3, detail=None, rim=True):
        bbox = mask.getbbox()
        if not bbox:
            return
        pad = 18
        x0 = max(0, bbox[0] - pad)
        y0 = max(0, bbox[1] - pad)
        x1 = min(self.size[0], bbox[2] + pad)
        y1 = min(self.size[1], bbox[3] + pad)
        m = mask.crop((x0, y0, x1, y1))
        sz = m.size
        base, shadow, rimc = pal3
        if outline_px > 0:
            op = max(1, int(round(outline_px * self.k / SS)))
            o = m.filter(ImageFilter.MaxFilter(op * 2 + 1))
            composite_mask(self.canvas, o, outline, (x0, y0))
        composite_mask(self.canvas, m, base, (x0, y0))
        sp = shade_px * self.k / 2
        sh = ImageChops.offset(m, int(round(LIGHT[0] * sp)), int(round(LIGHT[1] * sp)))
        smask = ImageChops.multiply(m, ImageChops.invert(sh))
        composite_mask(self.canvas, smask, shadow, (x0, y0))
        if detail is not None:
            dl = Image.new("RGBA", sz, (0, 0, 0, 0))
            detail(ImageDraw.Draw(dl), (x0, y0))
            a = ImageChops.multiply(dl.getchannel("A"), m)
            dl.putalpha(a)
            self.canvas.alpha_composite(dl, (x0, y0))
        if rim and rim_px > 0:
            rp = rim_px * self.k / 2
            rs = ImageChops.offset(m, int(round(-RIM_DIR[0] * rp)), int(round(-RIM_DIR[1] * rp)))
            rmask = ImageChops.multiply(m, ImageChops.invert(rs))
            composite_mask(self.canvas, rmask, with_alpha(rimc, 200), (x0, y0))

    # shape helpers ---------------------------------------------------------------------------
    def m_capsule(self, p1, p2, r1, r2):
        m = self.new_mask()
        d = ImageDraw.Draw(m)
        k = self.k
        a, b = self.S(p1), self.S(p2)
        d.ellipse(ellipse_box(a, r1 * k, r1 * k), fill=255)
        d.ellipse(ellipse_box(b, r2 * k, r2 * k), fill=255)
        dirv = vnorm(vsub(b, a))
        n = vperp(dirv)
        d.polygon([vadd(a, n, r1 * k), vadd(b, n, r2 * k), vadd(b, n, -r2 * k), vadd(a, n, -r1 * k)], fill=255)
        return m

    def m_poly(self, pts):
        m = self.new_mask()
        ImageDraw.Draw(m).polygon(self.SP(pts), fill=255)
        return m

    def m_ellipse(self, c, rx, ry):
        m = self.new_mask()
        ImageDraw.Draw(m).ellipse(ellipse_box(self.S(c), rx * self.k, ry * self.k), fill=255)
        return m


def ribbon_points(start, direction, length, width, t, phase, amp=5.0, segs=8, droop=0.25):
    pts_l, pts_r = [], []
    d = vnorm(direction)
    for i in range(segs + 1):
        s = i / segs
        wave_off = math.sin(t * 2 * math.pi + phase + s * 4.0) * amp * s
        base = vadd(start, d, length * s)
        base = (base[0], base[1] + droop * length * s * s)
        n = vperp(d)
        c = vadd(base, n, wave_off)
        w = width * (1 - 0.65 * s)
        pts_l.append(vadd(c, n, w / 2))
        pts_r.append(vadd(c, n, -w / 2))
    return pts_l + pts_r[::-1]


class ElementFX:
    """Elemental effects (fire / ice) drawn on an RGBA layer in supersampled space."""

    def __init__(self, pal, k):
        self.pal = pal
        self.k = k
        self.fire = pal.element == "fire"

    def S(self, p):
        return (p[0] * self.k, p[1] * self.k)

    def flame(self, d, base, r, h, t, seed, alpha=1.0, upward=(0, -1)):
        pal = self.pal
        rnd = random.Random(seed)
        layers = [(pal.e0, 1.0, 0.75), (pal.e1, 0.78, 0.85), (pal.e2, 0.55, 0.92), (pal.e3, 0.3, 1.0)]
        for col, sc, a in layers:
            rr = r * sc
            hh = h * sc * (1.0 + 0.18 * math.sin(t * 9 + rnd.random() * 6))
            sway = math.sin(t * 7 + seed) * rr * 0.6
            tip = (base[0] + upward[0] * hh + sway, base[1] + upward[1] * hh)
            pts = []
            for i in range(14):
                ang = math.pi * i / 13
                pts.append((base[0] + math.cos(ang) * rr, base[1] + math.sin(ang) * rr * 0.9))
            left = (base[0] - rr * 0.9, base[1] - hh * 0.25)
            right = (base[0] + rr * 0.9, base[1] - hh * 0.3)
            poly = [right] + pts + [left, (lerp(left[0], tip[0], 0.6) - rr * 0.2, lerp(left[1], tip[1], 0.6)), tip,
                                    (lerp(right[0], tip[0], 0.55) + rr * 0.15, lerp(right[1], tip[1], 0.55))]
            d.polygon([self.S(p) for p in poly], fill=with_alpha(col, 255 * a * alpha))

    def crystal(self, d, c, size, ang, alpha=1.0, col=None):
        pal = self.pal
        col = col or pal.e2
        pts = []
        for i, (r, a) in enumerate([(size, 0), (size * 0.38, 90), (size * 0.75, 180), (size * 0.38, 270)]):
            aa = math.radians(ang + a)
            pts.append((c[0] + math.cos(aa) * r, c[1] + math.sin(aa) * r))
        d.polygon([self.S(p) for p in pts], fill=with_alpha(col, 230 * alpha),
                  outline=with_alpha(pal.e3, 255 * alpha))
        d.line([self.S(pts[0]), self.S(pts[2])], fill=with_alpha(pal.e3, 200 * alpha), width=max(1, int(self.k)))

    def fist_fx(self, d, fist, t, seed, power=1.0):
        if self.fire:
            self.flame(d, fist, 7.5 * power, 20 * power, t, seed)
        else:
            rnd = random.Random(seed)
            for i in range(4):
                a = t * 160 + i * 90 + rnd.random() * 20
                off = (math.cos(math.radians(a)) * 10 * power, math.sin(math.radians(a)) * 6 * power)
                self.crystal(d, vadd(fist, off), 4.5 * power, a * 1.5)
            d.ellipse(ellipse_box(self.S(fist), 9 * power * self.k, 9 * power * self.k),
                      fill=with_alpha(self.pal.e1, 90))

    def aura(self, d, J, t, seed, n=10, intensity=1.0):
        rnd = random.Random(seed)
        pal = self.pal
        cx, cy = J["hip"][0], J["hip"][1] - 30
        for i in range(n):
            ph = rnd.random()
            prog = (ph + t * (0.5 + rnd.random() * 0.5)) % 1.0
            x = cx + (rnd.random() - 0.5) * 90
            y = cy + 70 - prog * 150
            s = (1.0 - prog) * (1.6 + rnd.random() * 1.8) * intensity
            a = 255 * math.sin(prog * math.pi) * intensity
            if self.fire:
                col = pal.e2 if rnd.random() < 0.5 else pal.e1
                d.ellipse(ellipse_box(self.S((x, y)), s * self.k, s * self.k * 1.4), fill=with_alpha(col, a))
            else:
                self.crystal(d, (x, y), s * 1.8, prog * 360 + i * 40, alpha=a / 255.0, col=pal.e3)

    def spark(self, d, c, size, t, rot=0.0):
        pal = self.pal
        d.polygon([self.S(p) for p in star_poly(c, size, size * 0.3, 7, rot)], fill=with_alpha(pal.e2, 230))
        d.polygon([self.S(p) for p in star_poly(c, size * 0.55, size * 0.18, 7, rot + 0.2)], fill=with_alpha(pal.e3, 255))
        d.ellipse(ellipse_box(self.S(c), size * 0.35 * self.k, size * 0.35 * self.k), fill=(255, 255, 255, 255))

    def arc(self, d, pts, width, alpha=1.0):
        pal = self.pal
        if len(pts) < 2:
            return
        n = len(pts)
        for i in range(n - 1):
            s = (i + 1) / n
            w = width * s
            col = mix(pal.e1, pal.e3, s)
            d.line([self.S(pts[i]), self.S(pts[i + 1])], fill=with_alpha(col, 220 * alpha * s),
                   width=max(1, int(w * self.k)))
            d.ellipse(ellipse_box(self.S(pts[i + 1]), w * self.k / 2, w * self.k / 2),
                      fill=with_alpha(col, 220 * alpha * s))

    def swoosh(self, d, c, radius, a0, a1, alpha=1.0, width=18):
        pal = self.pal
        steps = 22
        outer, inner = [], []
        for i in range(steps + 1):
            s = i / steps
            a = math.radians(lerp(a0, a1, s))
            w = width * math.sin(s * math.pi * 0.92 + 0.08)
            outer.append((c[0] + math.cos(a) * (radius + w * 0.25), c[1] + math.sin(a) * (radius + w * 0.25)))
            inner.append((c[0] + math.cos(a) * (radius - w), c[1] + math.sin(a) * (radius - w)))
        poly = [self.S(p) for p in outer + inner[::-1]]
        d.polygon(poly, fill=with_alpha(pal.e1, 170 * alpha))
        outer2 = [self.S((c[0] + math.cos(math.radians(lerp(a0, a1, i / steps))) * radius,
                          c[1] + math.sin(math.radians(lerp(a0, a1, i / steps))) * radius)) for i in range(steps + 1)]
        d.line(outer2, fill=with_alpha(pal.e3, 230 * alpha), width=int(3 * self.k))

    def orb(self, d, c, r, t, alpha=1.0):
        pal = self.pal
        k = self.k
        for rr, col, a in ((1.45, pal.e0, 70), (1.15, pal.e1, 150), (0.9, pal.e2, 220), (0.55, pal.e3, 255),
                           (0.25, (255, 255, 255, 255), 255)):
            d.ellipse(ellipse_box(self.S(c), r * rr * k, r * rr * k), fill=with_alpha(col, a * alpha))
        if self.fire:
            for i in range(6):
                a = t * 4 + i * math.pi / 3
                p = vadd(c, (math.cos(a), math.sin(a)), r * 1.2)
                d.ellipse(ellipse_box(self.S(p), r * 0.22 * k, r * 0.22 * k), fill=with_alpha(pal.e2, 200 * alpha))
        else:
            for i in range(5):
                a = t * 3 + i * 2 * math.pi / 5
                p = vadd(c, (math.cos(a), math.sin(a) * 0.6), r * 1.35)
                self.crystal(d, p, r * 0.35, math.degrees(a) * 2, alpha)

    def pillar(self, d, x, base_y, height, width, t, alpha=1.0):
        pal = self.pal
        k = self.k
        top = base_y - height
        for wf, col, a in ((1.0, pal.e0, 90), (0.72, pal.e1, 140), (0.45, pal.e2, 190), (0.2, pal.e3, 230)):
            w = width * wf
            pts = []
            steps = 12
            for i in range(steps + 1):
                yy = lerp(base_y, top, i / steps)
                wob = math.sin(t * 8 + i * 1.3) * w * 0.12
                pts.append((x - w / 2 + wob, yy))
            for i in range(steps, -1, -1):
                yy = lerp(base_y, top, i / steps)
                wob = math.sin(t * 8 + i * 1.3 + 1.7) * w * 0.12
                pts.append((x + w / 2 + wob, yy))
            d.polygon([self.S(p) for p in pts], fill=with_alpha(col, a * alpha))
        rnd = random.Random(int(t * 100))
        for i in range(10):
            yy = lerp(base_y, top, rnd.random())
            xx = x + (rnd.random() - 0.5) * width * 1.4
            if self.fire:
                d.ellipse(ellipse_box(self.S((xx, yy)), 2 * k, 3 * k), fill=with_alpha(pal.e3, 230 * alpha))
            else:
                self.crystal(d, (xx, yy), 4, rnd.random() * 360, alpha)

    def shield(self, d, c, r, t, alpha=1.0):
        pal = self.pal
        k = self.k
        box = ellipse_box(self.S(c), r * 0.55 * k, r * k)
        d.ellipse(box, fill=with_alpha(pal.e1, 70 * alpha), outline=with_alpha(pal.e3, 230 * alpha), width=int(2 * k))
        if self.fire:
            for i in range(7):
                a = -math.pi / 2 + (i - 3) * 0.42
                p = (c[0] + math.cos(a) * r * 0.55, c[1] + math.sin(a) * r)
                self.flame(d, p, 3.0, 9, t + i, 77 + i, alpha=alpha * 0.8)
        else:
            for i in range(5):
                yy = c[1] - r + (i + 0.5) * (2 * r / 5)
                d.line([self.S((c[0] - r * 0.4, yy)), self.S((c[0] + r * 0.4, yy + 6))],
                       fill=with_alpha(pal.e3, 140 * alpha), width=max(1, int(k)))

    def burst(self, d, c, size, t, alpha=1.0):
        pal = self.pal
        rnd = random.Random(int(t * 1000) + 5)
        for i in range(16):
            a = rnd.random() * math.pi * 2
            l = size * (0.5 + rnd.random() * 0.6)
            p2 = vadd(c, (math.cos(a), math.sin(a) - 0.6), l)
            d.line([self.S(c), self.S(p2)], fill=with_alpha(pal.e2, 200 * alpha), width=int(3 * self.k))
        if self.fire:
            for i in range(9):
                bx = c[0] + (i - 4) * size * 0.16
                self.flame(d, (bx, c[1]), size * 0.12, size * (0.6 + 0.4 * math.sin(i * 1.7 + t * 5)), t, 900 + i, alpha)
        else:
            for i in range(9):
                bx = c[0] + (i - 4) * size * 0.16
                h = size * (0.5 + 0.4 * abs(math.sin(i * 1.9)))
                pts = [(bx - size * 0.07, c[1]), (bx, c[1] - h), (bx + size * 0.07, c[1])]
                d.polygon([self.S(p) for p in pts], fill=with_alpha(pal.e2, 220 * alpha),
                          outline=with_alpha(pal.e3, 255 * alpha))

    def trail(self, d, c, r, t, alpha=1.0, back=1):
        pal = self.pal
        for i in range(5):
            off = (-back * (i + 1) * 9, 0)
            p = vadd(c, off)
            a = alpha * (1 - i / 5)
            d.ellipse(ellipse_box(self.S(p), r * (1 - i * 0.12) * self.k, r * 0.7 * (1 - i * 0.12) * self.k),
                      fill=with_alpha(pal.e1 if i % 2 == 0 else pal.e2, 120 * a))

    def mist(self, d, c, t, seed, alpha=1.0):
        rnd = random.Random(seed)
        for i in range(6):
            ph = (t * 0.8 + rnd.random()) % 1.0
            p = (c[0] - 6 - ph * 22 + rnd.random() * 8, c[1] - ph * 18 + rnd.random() * 6)
            r = 4 + ph * 9
            d.ellipse(ellipse_box(self.S(p), r * self.k, r * 0.8 * self.k),
                      fill=(225, 245, 255, int(90 * (1 - ph) * alpha)))


def render_character(pal, pose, fx, t, scale=1.0, offset=(0.0, 0.0)):
    """Render one frame (FRAME*scale px). fx: dict of effect flags. t: animation time (s)."""
    k = SS * scale
    size = (int(round(FRAME * scale)), int(round(FRAME * scale)))
    J = solve_pose(pose)
    if offset != (0.0, 0.0):
        for kk, v in list(J.items()):
            if kk in ("up", "right", "fsdir", "bsdir", "ffdir", "bfdir", "head_ang"):
                continue
            if isinstance(v, list):
                J[kk] = [(q[0] + offset[0], q[1] + offset[1]) for q in v]
            elif isinstance(v, tuple):
                J[kk] = (v[0] + offset[0], v[1] + offset[1])
    W, H = int(round(FRAME * k)), int(round(FRAME * k))
    pt = Painter((W, H), k)
    efx = ElementFX(pal, k)
    back_fx = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    front_fx = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(back_fx)
    fd = ImageDraw.Draw(front_fx)
    seed = fx.get("seed", 1)
    ol = pal.outline
    dark = lambda p3: tuple(shade(c, 0.78) for c in p3)

    # ---------------- back effects ---------------------------------------------------------------
    if fx.get("pillar"):
        h, a = fx["pillar"]
        efx.pillar(bd, J["hip"][0] - 6, BASE_Y + 4, h, 70, t, a)
    if fx.get("burst"):
        sz, a = fx["burst"]
        efx.burst(bd, (J["hip"][0] - 4, BASE_Y), sz, t, a)
    if fx.get("trail"):
        efx.trail(bd, J["hip"], 26, t, fx["trail"], back=fx.get("trail_dir", 1))
    if fx.get("aura", 0) > 0:
        efx.aura(bd, J, t, seed + 3, n=int(8 + 10 * fx["aura"]), intensity=min(1.0, fx["aura"]))
    if fx.get("arc"):
        efx.arc(bd, fx["arc"], 9)
    if fx.get("swoosh"):
        a0, a1, al = fx["swoosh"]
        efx.swoosh(bd, J["hip"], vlen(vsub(J["ffoot"][2], J["hip"])) + 4, a0, a1, al)
    if not efx.fire and fx.get("mist", True):
        efx.mist(bd, J["fsh"], t, seed + 11, 0.8)
        efx.mist(bd, J["bsh"], t + 0.37, seed + 12, 0.6)
    glow_composite(pt.canvas, back_fx, 6 * k)

    # ---------------- sashes / headband tails (behind body) ------------------------------------
    wind = fx.get("wind", 0.0)
    belt_back = vadd(J["hip"], J["right"], -13)
    belt_back = vadd(belt_back, J["up"], 6)
    sdir = vnorm(vadd((-1.0, 0.25 - wind * 0.15), J["up"], -0.1))
    for i, (ln, ph) in enumerate(((44, 0.0), (36, 1.4))):
        pts = ribbon_points(belt_back, sdir, ln + wind * 10, 9 - i * 2, t * 0.9, ph + seed, amp=5 + wind * 4)
        pt.part(pt.m_poly(pts), dark(pal.sash) if i else pal.sash, ol, outline_px=2, shade_px=3, rim_px=2)

    hd = J["head"]
    ha = J["head_ang"]
    if pal.element == "fire":
        knot = vadd(hd, rot_pt((-15, -5), (0, 0), ha))
        for i, (ln, ph) in enumerate(((30, 0.5), (24, 2.2))):
            pts = ribbon_points(knot, vnorm((-1.0, 0.15 - wind * 0.2 + i * 0.25)), ln + wind * 8, 6 - i, t * 1.1, ph,
                                amp=4 + wind * 3, droop=0.15)
            pt.part(pt.m_poly(pts), pal.sash, ol, outline_px=2, shade_px=2, rim_px=2)

    # ---------------- back arm -------------------------------------------------------------------
    sleeve = pal.armor if pal.element == "ice" else pal.armor
    pt.part(pt.m_capsule(J["bsh"], J["belb"], 8.2, 7), dark(sleeve), ol)
    forearm_pal = pal.skin if pal.element == "fire" else pal.armor
    pt.part(pt.m_capsule(J["belb"], J["bwr"], 7, 6.2), dark(forearm_pal), ol)
    bwr_mid = vadd(J["belb"], vsub(J["bwr"], J["belb"]), 0.55)
    pt.part(pt.m_capsule(bwr_mid, J["bwr"], 7.6, 7.0), dark(pal.bracer), ol, outline_px=2)
    pt.part(pt.m_ellipse(J["bfist"], 7.8, 7.8), dark(pal.skin if pal.element == "fire" else pal.gold), ol)

    # ---------------- back leg -------------------------------------------------------------------
    pt.part(pt.m_capsule(J["bhip"], J["bknee"], 11.5, 9.2), dark(pal.pants), ol)
    pt.part(pt.m_capsule(J["bknee"], J["bank"], 9.2, 7.2), dark(pal.pants), ol)
    boot_top = vadd(J["bknee"], J["bsdir"], L_SHIN * 0.45)
    pt.part(pt.m_capsule(boot_top, J["bank"], 8.8, 7.8), dark(pal.boots), ol)
    pt.part(pt.m_poly(J["bfoot"]), dark(pal.boots), ol)

    # ---------------- torso ----------------------------------------------------------------------
    def torso_detail(d, off, J=J):
        ox, oy = off
        S = lambda p: (p[0] * k - ox, p[1] * k - oy)
        chest = [S(p) for p in J["chest"]]
        if pal.element == "fire":
            d.polygon(chest, fill=shade(pal.armor[0], 1.12))
            # gold trims & flame emblem
            d.line(chest[3:7], fill=pal.gold[0], width=int(3 * k))
            c = S(vadd(vadd(J["hip"], J["up"], 44), J["right"], 6))
            fl = [(c[0], c[1] - 9 * k), (c[0] + 4 * k, c[1] - 1 * k), (c[0] + 2 * k, c[1] + 6 * k),
                  (c[0] - 3 * k, c[1] + 6 * k), (c[0] - 4 * k, c[1])]
            d.polygon(fl, fill=pal.gold[0], outline=pal.gold[1])
            # abdomen wraps
            for u in (16, 22):
                a = S(vadd(vadd(J["hip"], J["up"], u), J["right"], -12))
                b = S(vadd(vadd(J["hip"], J["up"], u + 2), J["right"], 15))
                d.line([a, b], fill=pal.armor[1], width=int(2 * k))
        else:
            d.polygon(chest, fill=shade(pal.armor[0], 1.1))
            # white polar lapel (diagonal gi collar)
            a = S(vadd(vadd(J["hip"], J["up"], 60), J["right"], -6))
            b = S(vadd(vadd(J["hip"], J["up"], 60), J["right"], 4))
            c = S(vadd(vadd(J["hip"], J["up"], 22), J["right"], 15))
            e = S(vadd(vadd(J["hip"], J["up"], 22), J["right"], 8))
            d.polygon([a, b, c, e], fill=pal.sash[0])
            sp = S(vadd(vadd(J["hip"], J["up"], 46), J["right"], -8))
            d.ellipse(ellipse_box(sp, 6 * k, 9 * k), fill=pal.gold[0], outline=pal.gold[1])
    pt.part(pt.m_poly(J["torso"]), pal.armor, ol, detail=torso_detail, outline_px=3, shade_px=9, rim_px=3)
    pt.part(pt.m_poly(J["belt"]), pal.gold, ol, outline_px=2, shade_px=3, rim_px=2)
    buckle = vadd(vadd(J["hip"], J["up"], 6), J["right"], 9)
    pt.part(pt.m_ellipse(buckle, 4.5, 4.5), (pal.e2, pal.e1, pal.e3), ol, outline_px=2, shade_px=2)

    # ---------------- front leg ------------------------------------------------------------------
    pt.part(pt.m_capsule(J["fhip"], J["fknee"], 12, 9.6), pal.pants, ol)
    pt.part(pt.m_capsule(J["fknee"], J["fank"], 9.6, 7.4), pal.pants, ol)
    boot_top = vadd(J["fknee"], J["fsdir"], L_SHIN * 0.45)
    pt.part(pt.m_capsule(boot_top, J["fank"], 9.2, 8), pal.boots, ol)
    pt.part(pt.m_poly(J["ffoot"]), pal.boots, ol)
    pt.part(pt.m_ellipse(J["fknee"], 7.2, 6.6), pal.gold, ol, outline_px=2, shade_px=3)

    # ---------------- head -----------------------------------------------------------------------
    R = lambda off: vadd(hd, rot_pt(off, (0, 0), ha))
    # hair back layer
    if pal.element == "fire":
        spikes = [(-4, -18), (-24, -22), (-12, -12), (-30, -10), (-15, -5), (-30, 2), (-14, 4), (-22, 12), (-8, 8)]
        sway = math.sin(t * 6) * 1.5
        hair_pts = [R((10, -12)), R((4, -19))] + [R((x + (sway if i % 2 else 0), y)) for i, (x, y) in enumerate(spikes)]
        hair_pts += [R((-4, 10)), R((2, -4))]
    else:
        sway = math.sin(t * 4) * 2
        hair_pts = [R((12, -10)), R((4, -19)), R((-10, -19)), R((-20, -12)), R((-26, -2 + sway)), R((-30, 14 + sway)),
                    R((-22, 22 + sway)), R((-14, 12)), R((-8, 16)), R((-4, 6)), R((2, -4))]
    pt.part(pt.m_poly(hair_pts), pal.hair, ol, outline_px=2, shade_px=4, rim_px=3)
    neck_m = pt.m_capsule(J["neck"], vadd(hd, rot_pt((0, 10), (0, 0), ha)), 6, 6)
    pt.part(neck_m, pal.skin, ol, outline_px=2)

    def face_detail(d, off):
        ox, oy = off
        S = lambda p: (p[0] * k - ox, p[1] * k - oy)
        # brow (determined)
        d.line([S(R((4, -6))), S(R((14, -3)))], fill=shade(pal.hair[1], 0.8), width=int(2.4 * k))
        # mouth line
        d.line([S(R((10, 9))), S(R((15, 8)))], fill=shade(pal.skin[1], 0.7), width=max(1, int(1.2 * k)))
        # ear
        d.ellipse(ellipse_box(S(R((-4, 1))), 3 * k, 4 * k), fill=pal.skin[1])
    head_poly = []
    for i in range(24):
        a = 2 * math.pi * i / 24
        head_poly.append(R((math.cos(a) * 15.5, math.sin(a) * 17.5)))
    jaw = [R((6, 6)), R((16, 1)), R((17, 6)), R((14, 13)), R((7, 17)), R((0, 15))]
    m = pt.m_poly(head_poly)
    m2 = pt.m_poly(jaw)
    m = ImageChops.lighter(m, m2)
    pt.part(m, pal.skin, ol, detail=face_detail, outline_px=3, shade_px=5, rim_px=3)
    # front hair / fringe
    if pal.element == "fire":
        fr = [R((-6, -17)), R((8, -18)), R((17, -12)), R((12, -9)), R((15, -4)), R((6, -8)), R((2, -2)), R((-4, -8))]
        band = [R((-14, -9)), R((14, -14)), R((15, -10)), R((-13, -4))]
    else:
        fr = [R((-8, -18)), R((8, -19)), R((17, -11)), R((11, -8)), R((13, 0)), R((5, -6)), R((0, 0)), R((-6, -9))]
        band = [R((-10, -13)), R((10, -16)), R((11, -13)), R((-10, -9))]
    pt.part(pt.m_poly(fr), pal.hair, ol, outline_px=2, shade_px=3, rim_px=2)
    pt.part(pt.m_poly(band), pal.sash if pal.element == "fire" else pal.gold, ol, outline_px=2, shade_px=2, rim_px=1)
    # glowing eye
    eye_l = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ed = ImageDraw.Draw(eye_l)
    e1, e2 = R((7, -2)), R((13, -2.6))
    ed.line([pt.S(e1), pt.S(e2)], fill=pal.eye, width=int(2.6 * k))
    ed.ellipse(ellipse_box(pt.S(R((11, -2.2))), 1.4 * k, 1.4 * k), fill=(255, 255, 255, 255))
    glow_composite(pt.canvas, eye_l, 3 * k, 1.6)

    # ---------------- front arm ------------------------------------------------------------------
    pt.part(pt.m_capsule(J["fsh"], J["felb"], 8.8, 7.4), sleeve, ol)
    pt.part(pt.m_capsule(J["felb"], J["fwr"], 7.4, 6.6), forearm_pal, ol)
    fwr_mid = vadd(J["felb"], vsub(J["fwr"], J["felb"]), 0.5)
    pt.part(pt.m_capsule(fwr_mid, J["fwr"], 8.2, 7.6), pal.bracer, ol, outline_px=2)
    if pose.get("hand") == "open":
        d_ = vdir(pose["fsa"] + pose["fel"])
        palm = [vadd(J["fwr"], vperp(d_), 5), vadd(vadd(J["fwr"], d_, 11), vperp(d_), 5),
                vadd(vadd(J["fwr"], d_, 12), vperp(d_), -4), vadd(J["fwr"], vperp(d_), -5)]
        pt.part(pt.m_poly(palm), pal.skin, ol, outline_px=2, shade_px=3)
    else:
        pt.part(pt.m_ellipse(J["ffist"], 8.4, 8.4), pal.skin if pal.element == "fire" else pal.gold, ol)
    # pauldron
    pd = pt.m_ellipse(vadd(J["fsh"], (1, 1)), 12, 9.5)
    pt.part(pd, pal.gold, ol, outline_px=2, shade_px=4, rim_px=2)
    if pal.element == "ice":
        # crystalline shards on bracer
        crys = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        cd = ImageDraw.Draw(crys)
        dd = vnorm(vsub(J["fwr"], J["felb"]))
        for i in range(3):
            base = vadd(J["felb"], dd, L_FARM * (0.55 + i * 0.14))
            tip = vadd(base, vperp(dd), -9 + i)
            tip = vadd(tip, dd, -3)
            cd.polygon([pt.S(vadd(base, dd, -2.5)), pt.S(tip), pt.S(vadd(base, dd, 2.5))],
                       fill=with_alpha(pal.e2, 230), outline=pal.e3)
        glow_composite(pt.canvas, crys, 2 * k)

    # ---------------- front effects --------------------------------------------------------------
    if fx.get("fists", True):
        efx.fist_fx(fd, J["ffist"], t, seed + 21, fx.get("fist_power", 1.0))
        efx.fist_fx(fd, J["bfist"], t + 0.3, seed + 22, fx.get("fist_power", 1.0) * 0.8)
    if fx.get("spark"):
        where, sz = fx["spark"]
        efx.spark(fd, J[where] if isinstance(where, str) else where, sz, t, rot=t * 3)
    if fx.get("orb"):
        where, r = fx["orb"]
        c = where if isinstance(where, tuple) else (
            vadd(J["ffist"], vsub(J["bfist"], J["ffist"]), 0.5) if where == "between" else J[where])
        efx.orb(fd, c, r, t)
    if fx.get("shield"):
        c = vadd(J["hip"], (30, -50))
        efx.shield(fd, c, 62, t, fx["shield"])
    if fx.get("flash"):
        where, sz = fx["flash"]
        c = J[where]
        efx.spark(fd, c, sz, t, rot=0.4)
    if fx.get("impact"):
        c = vadd(J["sh"], (6, 10))
        fd.polygon([pt.S(p) for p in star_poly(c, 18, 6, 8, t)], fill=(255, 255, 255, 220))
    if fx.get("sigil"):
        a = fx["sigil"]
        c = J["ffist"]
        r = 14
        fd.ellipse(ellipse_box(pt.S(c), r * k, r * k), outline=with_alpha(pal.e3, 255 * a), width=int(2 * k))
        fd.polygon([pt.S(p) for p in star_poly(c, r * 0.9, r * 0.35, 6, t * 2)], outline=with_alpha(pal.e2, 255 * a))
    if fx.get("embers") is not None:
        a = fx["embers"]
        rnd = random.Random(seed + 99)
        for i in range(14):
            x = J["hip"][0] + (rnd.random() - 0.5) * 110
            y = BASE_Y - 6 - rnd.random() * 40 * (1 - a) - rnd.random() * 10
            if efx.fire:
                fd.ellipse(ellipse_box(pt.S((x, y)), 1.8 * k, 1.8 * k), fill=with_alpha(pal.e1, 255 * a))
            else:
                efx.crystal(fd, (x, y), 3, rnd.random() * 360, alpha=a)
    if fx.get("dust"):
        a = fx["dust"]
        for i in range(6):
            x = J["hip"][0] + (i - 2.5) * 16
            fd.ellipse(ellipse_box(pt.S((x, BASE_Y - 4)), 9 * k, 5 * k), fill=(150, 130, 120, int(110 * a)))
    glow_composite(pt.canvas, front_fx, 5 * k, 1.2)
    out = pt.canvas.resize(size, Image.LANCZOS)
    return out, J


# ---------------------------------------------------------------------------------------------
# Animacoes (keyframes -> frames)
# ---------------------------------------------------------------------------------------------

NUM_KEYS = [k for k, v in DEFAULT_POSE.items() if isinstance(v, float)]


def interp_pose(a, b, t):
    out = dict(a)
    for kk in NUM_KEYS:
        out[kk] = lerp(a[kk], b[kk], t)
    out["ground"] = a["ground"] if t < 0.5 else b["ground"]
    out["hand"] = a["hand"] if t < 0.5 else b["hand"]
    return out


def keyed(keys, n, loop=False, ease=True):
    frames = []
    for i in range(n):
        t = i / n if loop else (i / (n - 1) if n > 1 else 0)
        if loop:
            ks = keys + [(1.0, keys[0][1])]
        else:
            ks = keys
        for j in range(len(ks) - 1):
            if ks[j][0] <= t <= ks[j + 1][0]:
                span = ks[j + 1][0] - ks[j][0]
                lt = (t - ks[j][0]) / span if span > 0 else 0
                frames.append(interp_pose(ks[j][1], ks[j + 1][1], smooth(lt) if ease else lt))
                break
        else:
            frames.append(dict(ks[-1][1]))
    return frames


def build_animations():
    A = {}
    tau = 2 * math.pi
    STANCE = P()

    # 1 idle
    n = 6
    fr = []
    for i in range(n):
        s = math.sin(tau * i / n)
        fr.append((P(dy=1.6 * s, lean=6 + 1.2 * s, head=-4 - 1.0 * s, fel=95 + 4 * s, bel=118 - 3 * s,
                     fkn=-30 - 3 * s, bkn=-20 - 3 * s), dict(aura=0.6)))
    A["idle"] = dict(frames=fr, fps=8, loop=True)

    # 2/3 walk
    for name, sign, lean in (("walk_forward", 1, 10), ("walk_backward", -1, 0)):
        fr = []
        for i in range(6):
            ph = tau * i / 6 * sign
            s, c = math.sin(ph), math.cos(ph)
            fr.append((P(lean=lean, fth=18 + 18 * s, fkn=-26 - 18 * max(0.0, c), bth=-12 - 18 * s,
                         bkn=-20 - 18 * max(0.0, -c), fsa=50 + 3 * s, bsa=30 - 3 * s,
                         fel=95 if sign > 0 else 105, bel=118 if sign > 0 else 125), dict(aura=0.4, wind=0.3)))
        A[name] = dict(frames=fr, fps=10, loop=True)

    # 4 run
    fr = []
    for i in range(6):
        ph = tau * i / 6
        s, c = math.sin(ph), math.cos(ph)
        fr.append((P(lean=28, head=-22, fth=12 + 42 * s, fkn=-30 - 55 * max(0.0, -c), bth=12 - 42 * s,
                     bkn=-30 - 55 * max(0.0, c), fsa=25 - 45 * s, fel=80, bsa=25 + 45 * s, bel=80),
                   dict(aura=0.5, wind=1.0, trail=0.35)))
    A["run"] = dict(frames=fr, fps=14, loop=True)

    # 5 crouch
    CROUCH = P(lean=18, head=-16, fth=80, fkn=-125, bth=5, bkn=-95, fsa=62, fel=92, bsa=42, bel=112)
    fr = [(f, dict(aura=0.5)) for f in keyed([(0, STANCE), (1, CROUCH)], 3)]
    A["crouch"] = dict(frames=fr, fps=18, loop=False)

    # 6/7/8 jumps
    SQUAT = P(lean=15, head=-10, fth=55, fkn=-90, bth=20, bkn=-85, fsa=40, fel=80, bsa=20, bel=100)
    TAKE = P(lean=4, head=-10, fth=10, fkn=-8, bth=-6, bkn=-12, fsa=150, fel=20, bsa=130, bel=30, ground=False, dy=-4)
    TUCK = P(lean=20, head=-8, fth=95, fkn=-130, bth=70, bkn=-130, fsa=60, fel=90, bsa=40, bel=110, ground=False, dy=-4)
    DESC = P(lean=8, head=-6, fth=40, fkn=-50, bth=8, bkn=-40, fsa=70, fel=70, bsa=40, bel=100, ground=False, dy=-2)
    LAND = P(lean=6, fth=26, fkn=-24, bth=-10, bkn=-26, ground=False)
    A["jump_neutral"] = dict(frames=[(SQUAT, dict(aura=0.5)), (TAKE, dict(wind=0.8)), (interp_pose(TAKE, TUCK, 0.5), {}),
                                     (TUCK, dict(aura=0.4)), (DESC, {}), (LAND, {})], fps=8, loop=False)
    FLIP = dict(TUCK, lean=60, head=20)
    fr = [(SQUAT, dict(aura=0.5)), (TAKE, dict(wind=0.8))]
    for r in (100, 200, 290):
        fr.append((dict(FLIP, rot=r), dict(trail=0.3)))
    fr.append((dict(DESC, rot=0), {}))
    A["jump_forward"] = dict(frames=fr, fps=8, loop=False)
    fr = [(SQUAT, dict(aura=0.5)), (dict(TAKE, lean=-8), dict(wind=0.8))]
    for r in (-100, -200, -290):
        fr.append((dict(FLIP, rot=r), dict(trail=0.3, trail_dir=-1)))
    fr.append((dict(DESC, rot=0, lean=0), {}))
    A["jump_backward"] = dict(frames=fr, fps=8, loop=False)

    # 9/10 rolls
    BALL = P(lean=72, head=30, fth=112, fkn=-150, bth=98, bkn=-150, fsa=105, fel=55, bsa=95, bel=65,
             ground=False, dy=58)
    for name, sign in (("roll_forward", 1), ("roll_backward", -1)):
        fr = [(dict(CROUCH, lean=40), dict(aura=0.4))]
        for j, r in enumerate((70, 150, 230, 310)):
            fr.append((dict(BALL, rot=r * sign), dict(trail=0.9, trail_dir=sign, fists=False)))
        fr.append((dict(CROUCH), dict(aura=0.4)))
        A[name] = dict(frames=fr, fps=14, loop=False)

    # 11 punch
    PW = P(lean=4, fsa=40, fel=112, bsa=32, bel=118)
    PX = P(lean=18, head=-12, dx=8, fsa=92, fel=2, bsa=2, bel=128, fth=30, fkn=-26, bth=-24, bkn=-10)
    A["punch"] = dict(frames=[(PW, {}), (interp_pose(PW, PX, 0.55), dict(wind=0.3)),
                              (PX, dict(spark=("ffist", 12), fist_power=1.4)), (PX, dict(spark=("ffist", 8))),
                              (interp_pose(PX, STANCE, 0.55), {})], fps=18, loop=False)

    # 12 kick
    KC = P(lean=-4, fth=72, fkn=-112, fsa=30, fel=80, bsa=-25, bel=60, bth=-4, bkn=-10)
    KX = P(lean=-24, head=10, fth=100, fkn=-4, ffoot=-80, fsa=20, fel=70, bsa=-40, bel=50, bth=-8, bkn=-6, dx=-4)
    kick_frames = [KC, interp_pose(KC, KX, 0.55), KX, KX, interp_pose(KX, KC, 0.5), interp_pose(KC, STANCE, 0.6)]
    A["kick"] = dict(frames=[(kick_frames[0], {}), (kick_frames[1], dict(swoosh=(75, 30, 0.6))),
                             (kick_frames[2], dict(swoosh=(82, -6, 1.0))),
                             (kick_frames[3], dict(swoosh=(40, -8, 0.55))), (kick_frames[4], {}), (kick_frames[5], {})],
                     fps=15, loop=False)

    # 13 hurt
    H1 = P(lean=-18, head=-26, dx=-6, fsa=-10, fel=40, bsa=150, bel=30, fth=30, fkn=-40, bth=-24, bkn=-20)
    H2 = P(lean=-26, head=-30, dx=-10, fsa=-30, fel=30, bsa=170, bel=20, fth=34, fkn=-50, bth=-28, bkn=-24)
    A["hurt"] = dict(frames=[(H1, dict(impact=True, fists=False)), (H2, dict(fists=False)),
                             (interp_pose(H2, STANCE, 0.5), {}), (interp_pose(H2, STANCE, 0.85), {})],
                     fps=12, loop=False)

    # 14 block
    BL = P(lean=-4, head=4, fsa=72, fel=102, bsa=80, bel=95, fth=26, fkn=-38, bth=-20, bkn=-26)
    A["block"] = dict(frames=[(interp_pose(STANCE, BL, 0.6), {}), (BL, dict(shield=0.9)), (BL, dict(shield=0.7))],
                      fps=12, loop=False)

    # 15 weak cast
    W0 = P(lean=0, fsa=-25, fel=95, bsa=40, bel=100, hand="open")
    W1 = P(lean=8, fsa=50, fel=50, hand="open")
    W2 = P(lean=16, dx=6, fsa=90, fel=0, bsa=10, bel=120, hand="open", fth=30, fkn=-28)
    A["weak_magic_cast"] = dict(frames=[(W0, dict(orb=("ffist", 7))), (W1, dict(orb=("ffist", 9))),
                                        (W2, dict(flash=("ffist", 14))), (W2, {}), (interp_pose(W2, STANCE, 0.6), {})],
                                fps=12, loop=False)

    # 16 strong charge (loop)
    fr = []
    for i in range(6):
        s = math.sin(tau * i / 6)
        fr.append((P(lean=12, head=-6, fsa=-8 + 3 * s, fel=82, bsa=-18 + 3 * s, bel=92, fth=34, fkn=-52, bth=-28,
                     bkn=-36, dy=1.5 * s, hand="open"),
                   dict(orb=("between", 16 + 4 * s + i * 0.8), aura=1.2, fists=False)))
    A["strong_magic_charge"] = dict(frames=fr, fps=14, loop=True)

    # 17 strong cast
    S0 = P(lean=22, head=-12, dx=10, fsa=88, fel=4, bsa=84, bel=8, fth=36, fkn=-30, bth=-30, bkn=-8, hand="open")
    A["strong_magic_cast"] = dict(frames=[(S0, dict(orb=("ffist", 30), fists=False)),
                                          (S0, dict(flash=("ffist", 26), fists=False)),
                                          (dict(S0, lean=12, dx=4), {}), (interp_pose(S0, STANCE, 0.5), {}),
                                          (interp_pose(S0, STANCE, 0.85), {})], fps=13, loop=False)

    # 18 special startup
    G0 = P(lean=24, head=10, fsa=80, fel=110, bsa=85, bel=105, fth=50, fkn=-80, bth=10, bkn=-70)
    G1 = P(lean=0, head=-25, fsa=150, fel=14, bsa=140, bel=24, fth=14, fkn=-10, bth=-10, bkn=-10, hand="open")
    fr = [(G0, dict(aura=1.0, pillar=(40, 0.4))), (interp_pose(G0, G1, 0.5), dict(aura=1.4, pillar=(90, 0.7)))]
    for i in range(4):
        fr.append((dict(G1, dy=-1.5 * (i % 2)), dict(aura=2.0, pillar=(150 + i * 25, 1.0), wind=1.0, fist_power=1.5)))
    A["special_startup"] = dict(frames=fr, fps=8, loop=False)

    # 19 special execute
    E0 = P(lean=-4, head=-28, fsa=172, fel=0, bsa=-12, bel=118, fth=18, fkn=-14, bth=-14, bkn=-14, hand="open")
    E1 = P(lean=14, head=-4, fsa=110, fel=4, bsa=-12, bel=118, fth=30, fkn=-30, bth=-22, bkn=-14, hand="open")
    E2 = P(lean=18, head=0, fsa=92, fel=4, bsa=-12, bel=118, fth=34, fkn=-36, bth=-24, bkn=-14, hand="open")
    A["special_execute"] = dict(frames=[(E0, dict(sigil=1.0, aura=1.6, fist_power=1.6)), (E0, dict(sigil=0.8, aura=1.6)),
                                        (E1, dict(sigil=0.6, aura=1.4, wind=0.6)), (E2, dict(flash=("ffist", 18), aura=1.2)),
                                        (E2, dict(aura=1.0)), (interp_pose(E2, STANCE, 0.6), dict(aura=0.8))],
                                fps=10, loop=False)

    # 20 victory (loop)
    fr = []
    for i in range(6):
        s = math.sin(tau * i / 6)
        fr.append((P(lean=-2, head=-18, fsa=176, fel=4 + 3 * s, bsa=-14, bel=122, fth=8, fkn=-6, bth=-8, bkn=-6,
                     dy=-1.0 * s),
                   dict(burst=(60 + 10 * s, 0.9), aura=1.5, fist_power=1.6, wind=0.6)))
    A["victory"] = dict(frames=fr, fps=8, loop=True)

    # 21 defeat
    D0 = P(lean=-20, head=-20, fth=40, fkn=-70, bth=-10, bkn=-60, fsa=-20, fel=40, bsa=-10, bel=30)
    D1 = dict(D0, rot=-35)
    D2 = dict(P(lean=-10, head=-10, fth=40, fkn=-30, bth=20, bkn=-40, fsa=-60, fel=20, bsa=-40, bel=20), rot=-70)
    LIE = dict(P(lean=0, head=-6, fth=20, fkn=-20, bth=34, bkn=-50, fsa=-100, fel=10, bsa=-80, bel=20), rot=-90)
    A["defeat"] = dict(frames=[(D0, dict(embers=1.0, aura=0.3)), (D1, dict(embers=0.9)), (D2, dict(embers=0.8)),
                               (LIE, dict(embers=0.7, dust=1.0, fists=False)), (LIE, dict(embers=0.35, dust=0.5, fists=False)),
                               (LIE, dict(embers=0.0, fists=False))], fps=8, loop=False)

    # 22 knockdown (extra)
    A["knockdown"] = dict(frames=[(H2, dict(impact=True, fists=False)), (D1, {}), (D2, {}),
                                  (LIE, dict(dust=1.0, fists=False)), (LIE, dict(fists=False))], fps=12, loop=False)
    # 23 getup (extra)
    SIT = dict(P(lean=30, head=-10, fth=80, fkn=-120, bth=60, bkn=-130, fsa=10, fel=30, bsa=-20, bel=30))
    A["getup"] = dict(frames=[(dict(LIE, rot=-60), {}), (SIT, dict(aura=0.3)), (CROUCH, dict(aura=0.5)),
                              (interp_pose(CROUCH, STANCE, 0.6), dict(aura=0.6))], fps=12, loop=False)
    return A


ANIM_ORDER = ["idle", "walk_forward", "walk_backward", "run", "crouch", "jump_neutral", "jump_forward",
              "jump_backward", "roll_forward", "roll_backward", "punch", "kick", "hurt", "block", "weak_magic_cast",
              "strong_magic_charge", "strong_magic_cast", "special_startup", "special_execute", "victory", "defeat",
              "knockdown", "getup"]


def generate_fighter(pal):
    t0 = time.time()
    anims = build_animations()
    frames_img = []
    meta = {"frame_size": [FRAME, FRAME], "origin": [HIP_X, BASE_Y], "animations": {}}
    for name in ANIM_ORDER:
        a = anims[name]
        idxs = []
        for i, (pose, fx) in enumerate(a["frames"]):
            fx = dict(fx)
            fx = {k: v for k, v in fx.items() if v is not None}
            fx["seed"] = sum(map(ord, name)) * 31 + i * 7
            t = i / a["fps"]
            img, _ = render_character(pal, pose, fx, t)
            idxs.append(len(frames_img))
            frames_img.append(img)
        meta["animations"][name] = {"frames": idxs, "fps": a["fps"], "loop": a["loop"]}
    # pack into 2048x2048 pages (8x8 grid)
    per_page = 64
    pages = []
    rects = []
    for i, img in enumerate(frames_img):
        pi = i // per_page
        if pi >= len(pages):
            pages.append(Image.new("RGBA", (2048, 2048), (0, 0, 0, 0)))
        li = i % per_page
        x, y = (li % 8) * FRAME, (li // 8) * FRAME
        pages[pi].paste(img, (x, y))
        rects.append((pi, x, y))
    # crop last page height to used rows
    used_last = len(frames_img) - (len(pages) - 1) * per_page
    rows = (used_last + 7) // 8
    pages[-1] = pages[-1].crop((0, 0, 2048, rows * FRAME))
    base = f"sprites/fighters/{pal.name}/"
    for pi, pg in enumerate(pages):
        pg.save(apath(base + f"{pal.name}_atlas_{pi}.png"), optimize=True)
    meta["pages"] = [f"{pal.name}_atlas_{pi}.png" for pi in range(len(pages))]
    meta["rects"] = rects
    with open(apath(base + f"{pal.name}_atlas.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    # SpriteFrames .tres
    lines = []
    lines.append(f'[gd_resource type="SpriteFrames" load_steps={len(pages) + len(rects) + 1} format=3]\n')
    for pi in range(len(pages)):
        lines.append(f'[ext_resource type="Texture2D" path="res://assets/{base}{pal.name}_atlas_{pi}.png" id="{pi + 1}_page"]')
    lines.append("")
    for i, (pi, x, y) in enumerate(rects):
        lines.append(f'[sub_resource type="AtlasTexture" id="f{i}"]')
        lines.append(f'atlas = ExtResource("{pi + 1}_page")')
        lines.append(f"region = Rect2({x}, {y}, {FRAME}, {FRAME})")
        lines.append("filter_clip = true")
        lines.append("")
    lines.append("[resource]")
    anim_strs = []
    for name in ANIM_ORDER:
        m = meta["animations"][name]
        fr = ", ".join('{"duration": 1.0, "texture": SubResource("f%d")}' % i for i in m["frames"])
        anim_strs.append('{"frames": [%s], "loop": %s, "name": &"%s", "speed": %.1f}' % (
            fr, "true" if m["loop"] else "false", name, m["fps"]))
    lines.append("animations = [" + ", ".join(anim_strs) + "]")
    with open(apath(base + f"{pal.name}_frames.tres"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    # Portrait (head & shoulders, large)
    portrait = render_portrait(pal)
    portrait.save(apath(f"sprites/ui/portrait_{pal.name}.png"))
    # full body showcase (character select) 512x512
    showcase, _ = render_character(pal, P(), dict(aura=1.0, seed=5), 0.3, scale=2.0)
    showcase.save(apath(f"sprites/ui/fullart_{pal.name}.png"))
    print(f"  {pal.name}: {len(frames_img)} frames, {len(pages)} pages ({time.time() - t0:.1f}s)")
    return meta


def render_portrait(pal):
    size = 256
    bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    xs, ys = grid(size, size)
    r = np.sqrt((xs - 128) ** 2 + (ys - 110) ** 2) / 180
    arr = ramp(r, [(0, pal.e1[:3] + (255,)), (0.45, shade(pal.e0, 0.7)[:3] + (255,)),
                   (1.0, (12, 10, 16, 255))])
    bg = np_img(arr)
    # Character at 2.6x zoom focused on head/upper torso
    zoom = 2.6
    big, J = render_character(pal, P(head=-2), dict(aura=0.8, seed=9), 0.2, scale=zoom)
    hx, hy = J["head"][0] * zoom, J["head"][1] * zoom
    crop = big.crop((int(hx - 120), int(hy - 80), int(hx - 120) + size, int(hy - 80) + size))
    bg.alpha_composite(crop)
    # frame border
    d = ImageDraw.Draw(bg)
    d.rectangle([0, 0, size - 1, size - 1], outline=pal.e2, width=4)
    return bg


# ---------------------------------------------------------------------------------------------
# Projeteis, meteoros e VFX (spritesheets horizontais / grade)
# ---------------------------------------------------------------------------------------------

def save_sheet(frames, path, cols=None):
    n = len(frames)
    w, h = frames[0].size
    if cols is None:
        cols = n
        while cols * w > 2048:
            cols = (cols + 1) // 2
    rows = (n + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * w, rows * h), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f, ((i % cols) * w, (i // cols) * h))
    sheet.save(apath(path), optimize=True)
    return {"path": path, "hframes": cols, "vframes": rows, "count": n, "size": [w, h]}


ELEM = {
    "fire": dict(c0=(150, 20, 8), c1=(255, 90, 20), c2=(255, 190, 60), c3=(255, 248, 215), dark=(40, 10, 8)),
    "ice": dict(c0=(20, 70, 170), c1=(70, 180, 255), c2=(170, 236, 255), c3=(240, 255, 255), dark=(10, 26, 60)),
}


def energy_sphere(size, radius, elem, t, seed, tail=0.0, turbulence=0.35):
    """Fire: turbulent plasma. Ice: faceted crystal sphere. Returns RGBA Image."""
    w, h = size
    cx, cy = w * 0.5 + (w * 0.12 if tail > 0 else 0), h * 0.5
    xs, ys = grid(w, h)
    dx, dy = xs - cx, ys - cy
    r = np.sqrt(dx * dx + dy * dy) / radius
    ang = np.arctan2(dy, dx)
    E = ELEM[elem]
    if elem == "fire":
        n = fbm(np.cos(ang) * 2.2 + t * 1.7 + 10, np.sin(ang) * 2.2 + r * 3.0 - t * 2.5, seed, 5)
        # tail stretched to the left
        tail_term = 0.0
        if tail > 0:
            tx = np.clip(-(dx) / (radius * (1 + tail * 2.2)), 0, 1)
            front_fade = np.clip(1 - dx / (radius * 0.8), 0, 1)
            tail_term = np.exp(-(dy / (radius * (0.9 - 0.5 * tx))) ** 2) * (1 - tx) * 0.9 * front_fade
            tn = fbm(xs / radius * 2.5 + t * 4, ys / radius * 2.5, seed + 7, 4)
            tail_term = tail_term * (0.6 + 0.8 * tn)
        v = np.clip(1.15 - r + (n - 0.5) * turbulence * 2.2, 0, 1)
        v = np.maximum(v, tail_term)
        arr = ramp(v, [(0.0, (0, 0, 0, 0)), (0.12, E["c0"] + (120,)), (0.3, E["c1"] + (220,)), (0.55, E["c2"] + (255,)),
                       (0.8, E["c3"] + (255,)), (1.0, (255, 255, 255, 255))])
        img = np_img(arr)
    else:
        # crystalline sphere: voronoi facets
        rnd = random.Random(seed)
        pts = [(cx + (rnd.random() - 0.5) * radius * 2, cy + (rnd.random() - 0.5) * radius * 2) for _ in range(14)]
        dmin = np.full((h, w), 1e9)
        d2 = np.full((h, w), 1e9)
        idx = np.zeros((h, w))
        for i, (px, py) in enumerate(pts):
            dd = np.sqrt((xs - px) ** 2 + (ys - py) ** 2)
            closer = dd < dmin
            d2 = np.where(closer, dmin, np.minimum(d2, dd))
            idx = np.where(closer, i, idx)
            dmin = np.where(closer, dd, dmin)
        edge = np.clip(1 - (d2 - dmin) / (radius * 0.08), 0, 1)
        facet = (np.sin(idx * 12.9898 + t * 0.6) * 0.5 + 0.5) * 0.35
        light = np.clip(1 - np.sqrt((dx + radius * 0.35) ** 2 + (dy + radius * 0.4) ** 2) / (radius * 1.2), 0, 1)
        inside = r < 1.0
        v = np.clip(0.35 + facet + light * 0.55 + edge * 0.45, 0, 1)
        arr = ramp(v, [(0.0, E["c0"] + (255,)), (0.45, E["c1"] + (255,)), (0.75, E["c2"] + (255,)), (1.0, E["c3"] + (255,))])
        alpha = np.where(inside, 235, 0).astype(np.float64)
        rim = np.clip(1 - np.abs(r - 1.0) / 0.06, 0, 1)
        alpha = np.maximum(alpha, rim * 255)
        arr[..., 3] = alpha.astype(np.uint8)
        img = np_img(arr)
        halo = np.clip(1 - (r - 1.0) / 0.6, 0, 1) * (r >= 1.0)
        if tail > 0:
            tx = np.clip(-(dx) / (radius * (1 + tail * 2.2)), 0, 1)
            mist = np.exp(-(dy / (radius * (0.85 - 0.45 * tx))) ** 2) * (1 - tx) * np.clip(1 - dx / (radius * 0.8), 0, 1)
            mn = fbm(xs / radius * 2 + t * 3, ys / radius * 2, seed + 3, 4)
            halo = np.maximum(halo, mist * (0.5 + 0.7 * mn))
        harr = ramp(halo, [(0, (0, 0, 0, 0)), (0.4, E["c1"] + (90,)), (1.0, E["c3"] + (200,))])
        himg = np_img(harr)
        himg.alpha_composite(img)
        img = himg
        d = ImageDraw.Draw(img)
        # orbiting crystals
        for i in range(5):
            a = t * 2.4 + i * 2 * math.pi / 5
            p = (cx + math.cos(a) * radius * 1.25, cy + math.sin(a) * radius * 0.55)
            s = radius * 0.22
            poly = [(p[0], p[1] - s), (p[0] + s * 0.4, p[1]), (p[0], p[1] + s), (p[0] - s * 0.4, p[1])]
            d.polygon(poly, fill=E["c2"] + (230,), outline=E["c3"] + (255,))
        # specular
        d.ellipse(ellipse_box((cx - radius * 0.35, cy - radius * 0.4), radius * 0.18, radius * 0.12),
                  fill=(255, 255, 255, 230))
    glow = img.filter(ImageFilter.GaussianBlur(max(2, radius * 0.25)))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.alpha_composite(glow)
    out.alpha_composite(img)
    return out


def explosion_frame(size, elem, prog, seed, scale=1.0):
    w, h = size
    cx, cy = w / 2, h / 2
    xs, ys = grid(w, h)
    dx, dy = xs - cx, ys - cy
    rmax = min(w, h) * 0.46
    r = np.sqrt(dx * dx + dy * dy) / rmax
    ang = np.arctan2(dy, dx)
    E = ELEM[elem]
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    grow = smooth(min(1.0, prog * 1.8))
    fade = 1.0 - smooth(max(0.0, (prog - 0.35) / 0.65))
    if elem == "fire":
        n = fbm(np.cos(ang) * 3 + 5, np.sin(ang) * 3 + r * 4 - prog * 3, seed, 5)
        rad = 0.25 + 0.75 * grow
        v = np.clip((rad - r) / max(0.1, rad) * 1.6 + (n - 0.5) * 0.9, 0, 1) * fade
        smoke = np.clip((rad * 1.05 - r) * 2.0 + (n - 0.5), 0, 1) * smooth(prog) * (1 - prog) * 1.6
        sarr = ramp(smoke, [(0, (0, 0, 0, 0)), (1, (60, 46, 44, 170))])
        out.alpha_composite(np_img(sarr))
        arr = ramp(v, [(0, (0, 0, 0, 0)), (0.15, E["c0"] + (160,)), (0.4, E["c1"] + (235,)), (0.7, E["c2"] + (255,)),
                       (1.0, E["c3"] + (255,))])
        out.alpha_composite(np_img(arr))
        # shock ring
        ring = np.clip(1 - np.abs(r - grow * 1.05) / 0.05, 0, 1) * fade * 0.8
        out.alpha_composite(np_img(ramp(ring, [(0, (0, 0, 0, 0)), (1, E["c3"] + (220,))])))
    else:
        ring = np.clip(1 - np.abs(r - grow) / 0.07, 0, 1) * fade
        core = np.clip(1 - r / max(0.05, 0.6 * (1 - prog)), 0, 1) * fade
        mist_n = fbm(xs / rmax * 2.5, ys / rmax * 2.5 + prog, seed, 4)
        mist = np.clip((grow * 1.1 - r) * 1.5, 0, 1) * mist_n * fade * 1.3
        out.alpha_composite(np_img(ramp(mist, [(0, (0, 0, 0, 0)), (1, (230, 248, 255, 190))])))
        out.alpha_composite(np_img(ramp(np.maximum(ring, core), [(0, (0, 0, 0, 0)), (0.4, E["c1"] + (200,)),
                                                                 (1.0, E["c3"] + (255,))])))
        d = ImageDraw.Draw(out)
        rnd = random.Random(seed)
        for i in range(18):
            a = rnd.random() * 2 * math.pi
            dist = rmax * (0.15 + grow * (0.6 + rnd.random() * 0.45))
            p = (cx + math.cos(a) * dist, cy + math.sin(a) * dist)
            s = rmax * (0.06 + rnd.random() * 0.07) * (1 - prog * 0.5)
            ang2 = a + prog * 6 * (1 if i % 2 else -1)
            poly = [(p[0] + math.cos(ang2) * s * 1.6, p[1] + math.sin(ang2) * s * 1.6),
                    (p[0] + math.cos(ang2 + 2.2) * s * 0.6, p[1] + math.sin(ang2 + 2.2) * s * 0.6),
                    (p[0] + math.cos(ang2 + math.pi) * s, p[1] + math.sin(ang2 + math.pi) * s),
                    (p[0] + math.cos(ang2 - 2.2) * s * 0.6, p[1] + math.sin(ang2 - 2.2) * s * 0.6)]
            d.polygon(poly, fill=E["c2"] + (int(240 * fade),), outline=E["c3"] + (int(255 * fade),))
    g = out.filter(ImageFilter.GaussianBlur(max(2, rmax * 0.06)))
    res = Image.new("RGBA", size, (0, 0, 0, 0))
    res.alpha_composite(g)
    res.alpha_composite(out)
    return res


def meteor_frame(size, elem, t, seed):
    w, h = size
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    E = ELEM[elem]
    # tail goes up-left (meteor travels down-right)
    cx, cy = w * 0.62, h * 0.62
    radius = w * 0.2
    xs, ys = grid(w, h)
    # rotate coords so tail axis is along -x'
    ang = math.radians(-40)
    ux, uy = math.cos(ang), math.sin(ang)
    dx, dy = xs - cx, ys - cy
    along = dx * ux + dy * uy        # forward axis (down-right is positive)
    across = -dx * uy + dy * ux
    tail_len = w * 0.62
    tx = np.clip(-along / tail_len, 0, 1)
    width = radius * (1.0 - 0.75 * tx)
    n = fbm(along / radius * 1.5 + t * 6, across / radius * 1.5, seed, 5)
    tail = np.where(along < radius * 0.3, np.exp(-(across / np.maximum(width, 1)) ** 2) * (1 - tx) ** 1.2, 0)
    tail = np.clip(tail * (0.55 + 0.9 * n), 0, 1)
    if elem == "fire":
        tarr = ramp(tail, [(0, (0, 0, 0, 0)), (0.2, E["c0"] + (150,)), (0.5, E["c1"] + (230,)), (0.8, E["c2"] + (255,)),
                           (1.0, E["c3"] + (255,))])
    else:
        tarr = ramp(tail, [(0, (0, 0, 0, 0)), (0.25, E["c0"] + (110,)), (0.55, E["c1"] + (200,)), (0.85, E["c2"] + (240,)),
                           (1.0, E["c3"] + (255,))])
    img.alpha_composite(np_img(tarr))
    # body
    r = np.sqrt(dx * dx + dy * dy)
    a2 = np.arctan2(dy, dx)
    rough = fbm(np.cos(a2) * 2 + 3, np.sin(a2) * 2 + 3, seed + 5, 4)
    body = r < radius * (0.82 + 0.3 * rough)
    if elem == "fire":
        crack = fbm(xs / radius * 3 + 1, ys / radius * 3 + 1, seed + 9, 5)
        lava = np.clip(1 - np.abs(crack - 0.5) / 0.05, 0, 1)
        shade_ = np.clip(1 - np.sqrt((dx + radius * 0.3) ** 2 + (dy + radius * 0.35) ** 2) / (radius * 1.6), 0, 1)
        base = ramp(shade_ * 0.6, [(0, (30, 14, 12, 255)), (1, (110, 60, 44, 255))])
        lav = ramp(lava, [(0, (0, 0, 0, 0)), (0.5, E["c1"] + (255,)), (1, E["c3"] + (255,))])
        bimg = np_img(base)
        bimg.alpha_composite(np_img(lav))
    else:
        rnd = random.Random(seed)
        bimg = Image.new("RGBA", size, (0, 0, 0, 0))
        d = ImageDraw.Draw(bimg)
        for i in range(9):
            a = i * 2 * math.pi / 9 + t * 0.5
            l = radius * (0.9 + rnd.random() * 0.6)
            p1 = (cx + math.cos(a - 0.35) * radius * 0.4, cy + math.sin(a - 0.35) * radius * 0.4)
            p2 = (cx + math.cos(a) * l, cy + math.sin(a) * l)
            p3 = (cx + math.cos(a + 0.35) * radius * 0.4, cy + math.sin(a + 0.35) * radius * 0.4)
            d.polygon([p1, p2, p3, (cx, cy)], fill=mix(E["c1"], E["c3"], rnd.random() * 0.6) + (245,),
                      outline=E["c3"] + (255,))
        d.ellipse(ellipse_box((cx, cy), radius * 0.62, radius * 0.62), fill=E["c2"] + (255,), outline=E["c3"] + (255,))
        d.ellipse(ellipse_box((cx - radius * 0.2, cy - radius * 0.22), radius * 0.2, radius * 0.14), fill=(255, 255, 255, 240))
        body = np.ones_like(body)
    if elem == "fire":
        m = Image.fromarray((body * 255).astype(np.uint8), "L")
        bimg.putalpha(ImageChops.multiply(bimg.getchannel("A"), m))
    glow = bimg.filter(ImageFilter.GaussianBlur(radius * 0.35))
    gl = glow.getchannel("A").point(lambda v: min(255, v * 2))
    halo = Image.new("RGBA", size, E["c1"] + (0,))
    halo.putalpha(gl)
    img.alpha_composite(halo)
    img.alpha_composite(bimg)
    return img


def generate_vfx():
    t0 = time.time()
    info = {}
    for elem in ("fire", "ice"):
        # weak projectile 64x48 (6 frames)
        fr = [energy_sphere((64, 48), 15, elem, i * 0.18, 11, tail=0.9) for i in range(6)]
        info[f"{elem}_weak"] = save_sheet(fr, f"sprites/projectiles/{elem}_weak.png")
        fr = [explosion_frame((112, 112), elem, i / 6, 21) for i in range(7)]
        info[f"{elem}_weak_impact"] = save_sheet(fr, f"sprites/vfx/{elem}_weak_impact.png")
        fr = [energy_sphere((224, 208), 58, elem, i * 0.2, 31, tail=0.35, turbulence=0.45) for i in range(6)]
        info[f"{elem}_strong"] = save_sheet(fr, f"sprites/projectiles/{elem}_strong.png")
        fr = [explosion_frame((224, 224), elem, i / 7, 41) for i in range(8)]
        info[f"{elem}_strong_impact"] = save_sheet(fr, f"sprites/vfx/{elem}_strong_impact.png", cols=4)
        fr = [meteor_frame((256, 256), elem, i * 0.15, 51) for i in range(6)]
        info[f"{elem}_meteor"] = save_sheet(fr, f"sprites/projectiles/{elem}_meteor.png", cols=6)
        fr = [explosion_frame((320, 320), elem, i / 7, 61) for i in range(8)]
        info[f"{elem}_meteor_explosion"] = save_sheet(fr, f"sprites/vfx/{elem}_meteor_explosion.png", cols=4)
    # generic white/grey effects (tinted in engine)
    fr = []
    for i in range(6):
        im = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        p = i / 5
        s = 20 + p * 44
        a = int(255 * (1 - p) ** 0.7)
        d.polygon(star_poly((64, 64), s, s * 0.22, 8, p * 0.6), fill=(255, 245, 200, a))
        d.polygon(star_poly((64, 64), s * 0.55, s * 0.15, 8, p * 0.6 + 0.2), fill=(255, 255, 255, a))
        for j in range(10):
            ang = j * 0.628 + 0.3
            r1, r2 = s * 0.8, s * 1.25
            d.line([(64 + math.cos(ang) * r1, 64 + math.sin(ang) * r1), (64 + math.cos(ang) * r2, 64 + math.sin(ang) * r2)],
                   fill=(255, 230, 150, a), width=3)
        g = im.filter(ImageFilter.GaussianBlur(4))
        g.alpha_composite(im)
        fr.append(g)
    info["hit_spark"] = save_sheet(fr, "sprites/vfx/hit_spark.png")
    fr = []
    for i in range(6):
        im = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        p = i / 5
        a = int(255 * (1 - p))
        d.arc([20 - p * 10, 10 - p * 8, 108 + p * 10, 118 + p * 8], -70, 70, fill=(200, 240, 255, a), width=6)
        rnd = random.Random(3 + i)
        for j in range(12):
            ang = (rnd.random() - 0.5) * 2.2
            r1 = 30 + p * 40
            r2 = r1 + 10 + rnd.random() * 16
            d.line([(54 + math.cos(ang) * r1, 64 + math.sin(ang) * r1), (54 + math.cos(ang) * r2, 64 + math.sin(ang) * r2)],
                   fill=(255, 255, 255, a), width=2)
        g = im.filter(ImageFilter.GaussianBlur(3))
        g.alpha_composite(im)
        fr.append(g)
    info["block_spark"] = save_sheet(fr, "sprites/vfx/block_spark.png")
    fr = []
    for i in range(6):
        im = Image.new("RGBA", (384, 128), (0, 0, 0, 0))
        p = i / 5
        xs, ys = grid(384, 128)
        r = np.sqrt(((xs - 192) / (60 + p * 130)) ** 2 + ((ys - 96) / (12 + p * 34)) ** 2)
        v = np.clip(1 - np.abs(r - 1) / 0.18, 0, 1) * (1 - p)
        im = np_img(ramp(v, [(0, (0, 0, 0, 0)), (1, (255, 255, 255, 230))]))
        fr.append(im)
    info["shockwave"] = save_sheet(fr, "sprites/vfx/shockwave.png", cols=3)
    fr = []
    for i in range(6):
        im = Image.new("RGBA", (128, 64), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        p = i / 5
        rnd = random.Random(8)
        for j in range(7):
            x = 64 + (j - 3) * (10 + p * 10) + rnd.random() * 6
            y = 50 - p * 12 * rnd.random()
            r = 8 + p * 12
            d.ellipse([x - r, y - r * 0.6, x + r, y + r * 0.6], fill=(170, 150, 135, int(150 * (1 - p))))
        fr.append(im.filter(ImageFilter.GaussianBlur(2)))
    info["dust"] = save_sheet(fr, "sprites/vfx/dust.png")
    # super flash radial lines
    im = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    rnd = random.Random(4)
    for j in range(60):
        a = rnd.random() * 2 * math.pi
        w_ = rnd.random() * 0.03 + 0.008
        d.polygon([(256, 256), (256 + math.cos(a - w_) * 380, 256 + math.sin(a - w_) * 380),
                   (256 + math.cos(a + w_) * 380, 256 + math.sin(a + w_) * 380)], fill=(255, 255, 255, 120))
    im = im.filter(ImageFilter.GaussianBlur(1.5))
    im.save(apath("sprites/vfx/super_flash.png"))
    # soft glow & particle textures
    for name, sz in (("glow", 128), ("particle", 32)):
        xs, ys = grid(sz, sz)
        r = np.sqrt((xs - sz / 2 + 0.5) ** 2 + (ys - sz / 2 + 0.5) ** 2) / (sz / 2)
        v = np.clip(1 - r, 0, 1) ** 2
        np_img(ramp(v, [(0, (255, 255, 255, 0)), (1, (255, 255, 255, 255))])).save(apath(f"sprites/vfx/{name}.png"))
    # snowflake / ember / leaf particles
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for j in range(6):
        a = j * math.pi / 3
        d.line([(16, 16), (16 + math.cos(a) * 14, 16 + math.sin(a) * 14)], fill=(255, 255, 255, 255), width=2)
    im.save(apath("sprites/vfx/snowflake.png"))
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(4, 16), (14, 8), (28, 12), (24, 22), (10, 24)], fill=(120, 70, 30, 255))
    d.line([(6, 16), (26, 16)], fill=(70, 40, 20, 255), width=1)
    im.save(apath("sprites/vfx/leaf.png"))
    for elem in ("fire", "ice"):
        E = ELEM[elem]
        im = Image.new("RGBA", (96, 160), (0, 0, 0, 0))
        xs, ys = grid(96, 160)
        r = np.sqrt(((xs - 48) / 40) ** 2 + ((ys - 80) / 74) ** 2)
        v = np.clip(1 - np.abs(r - 0.92) / 0.1, 0, 1) + np.clip(1 - r, 0, 1) * 0.25
        n = fbm(xs / 14, ys / 14, 7, 3)
        v = v * (0.7 + 0.6 * n) * (r < 1.05)
        np_img(ramp(v, [(0, (0, 0, 0, 0)), (0.5, E["c1"] + (160,)), (1, E["c3"] + (240,))])).save(
            apath(f"sprites/vfx/{elem}_shield.png"))
    with open(apath("sprites/vfx/vfx_sheets.json"), "w", encoding="utf-8") as f:
        json.dump(info, f, indent=1)
    print(f"  vfx: {len(info)} sheets ({time.time() - t0:.1f}s)")
    return info


# ---------------------------------------------------------------------------------------------
# Cenario: Floresta Destruida (parallax)
# ---------------------------------------------------------------------------------------------

SW, SH = 1920, 720


def ridge_line(width, base, amp, seed, freq=0.004, octaves=5):
    x = np.arange(width, dtype=np.float64)
    n = fbm(x * freq, np.full_like(x, seed * 0.37), seed, octaves)
    return base - (n - 0.3) * amp


def broken_tree(d, x, base_y, height, width, col, rim, rnd, broken=True, lean=0.0):
    top_w = width * 0.55
    pts = []
    top_y = base_y - height
    # trunk with jagged broken top
    left = [(x - width / 2 - rnd.random() * 6, base_y + 10), (x - width / 2 + lean * 0.3, base_y - height * 0.5),
            (x - top_w / 2 + lean, top_y)]
    right = [(x + top_w / 2 + lean, top_y), (x + width / 2 + lean * 0.3, base_y - height * 0.5),
             (x + width / 2 + rnd.random() * 6, base_y + 10)]
    jag = []
    if broken:
        n = 6
        for i in range(n + 1):
            xx = lerp(x - top_w / 2 + lean, x + top_w / 2 + lean, i / n)
            yy = top_y - (rnd.random() * height * 0.12 if i % 2 else rnd.random() * height * 0.03)
            jag.append((xx, yy))
    pts = left + jag + right
    d.polygon(pts, fill=col)
    # roots
    for i in range(4):
        side = -1 if i % 2 == 0 else 1
        rx = x + side * width * (0.3 + rnd.random() * 0.2)
        d.polygon([(rx, base_y - 30), (rx + side * (width * 0.9 + rnd.random() * 30), base_y + 12),
                   (rx + side * 8, base_y + 12)], fill=col)
    # rim light on one edge (fire glow from the right)
    d.line([pts[-3], pts[-2]], fill=rim, width=3)
    # broken branch stubs
    for i in range(3):
        by = base_y - height * (0.35 + rnd.random() * 0.45)
        side = 1 if rnd.random() < 0.5 else -1
        bx = x + side * width * 0.45 + lean * (1 - (base_y - by) / height)
        d.polygon([(bx, by), (bx + side * (30 + rnd.random() * 50), by - 20 - rnd.random() * 30), (bx, by - 12)], fill=col)


def generate_stage():
    t0 = time.time()
    base = "stages/destroyed_forest/"
    xs, ys = grid(SW, SH)
    # 1) SKY -------------------------------------------------------------------------------------
    t = ys / SH
    sky = np.zeros((SH, SW, 4), dtype=np.float64)
    top = np.array([22, 14, 40])
    mid = np.array([92, 34, 60])
    hor = np.array([226, 104, 52])
    for i in range(3):
        sky[..., i] = np.where(t < 0.6, top[i] + (mid[i] - top[i]) * (t / 0.6),
                               mid[i] + (hor[i] - mid[i]) * ((t - 0.6) / 0.4))
    sky[..., 3] = 255
    clouds = fbm(xs / 380.0, ys / 140.0, 3, 6)
    clouds2 = fbm(xs / 160.0 + 40, ys / 60.0, 9, 5)
    cl = np.clip((clouds - 0.42) * 2.4, 0, 1) * np.clip(1.05 - t * 1.1, 0, 1)
    lit = np.clip((clouds2 - 0.5) * 3, 0, 1) * cl
    cloud_col = np.array([46, 26, 52])
    lit_col = np.array([255, 140, 80])
    for i in range(3):
        sky[..., i] = sky[..., i] * (1 - cl * 0.85) + cloud_col[i] * cl * 0.85
        sky[..., i] += lit * lit_col[i] * 0.35
    # distant lightning glows
    for (lx, ly, rr) in ((420, 150, 160), (1500, 110, 200), (1050, 220, 120)):
        g = np.exp(-(((xs - lx) ** 2 + (ys - ly) ** 2) / (2 * rr * rr)))
        sky[..., 0] += g * 60
        sky[..., 1] += g * 55
        sky[..., 2] += g * 110
    sky_img = np_img(np.clip(sky, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(sky_img)
    rnd = random.Random(5)
    # lightning bolt
    x, y = 1500, 60
    pts = [(x, y)]
    for i in range(10):
        x += rnd.randint(-28, 28)
        y += rnd.randint(14, 26)
        pts.append((x, y))
    bolt = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bolt)
    bd.line(pts, fill=(220, 210, 255, 255), width=3)
    glow_composite(sky_img, bolt, 8)
    sky_img.save(apath(base + "sky.png"))

    # 2) MOUNTAINS + SMOKE ------------------------------------------------------------------------
    img = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    arr = np.zeros((SH, SW, 4), dtype=np.float64)
    r1 = ridge_line(SW, 430, 260, 11, 0.0025)
    r2 = ridge_line(SW, 500, 200, 23, 0.004)
    for ridge, col, a in ((r1, (58, 30, 50), 255), (r2, (40, 20, 34), 255)):
        mask = ys >= ridge[None, :]
        fade = np.clip((ys - ridge[None, :]) / 220, 0, 1)
        for i in range(3):
            arr[..., i] = np.where(mask, col[i] * (1 - fade * 0.3) + 120 * (1 - fade) * (0.25 if i == 0 else 0.08), arr[..., i])
        arr[..., 3] = np.where(mask, a, arr[..., 3])
    # horizon haze glow
    haze = np.exp(-((ys - 520) / 90) ** 2) * 0.5
    arr[..., 0] = arr[..., 0] + haze * 160 * (arr[..., 3] > 0)
    arr[..., 1] = arr[..., 1] + haze * 60 * (arr[..., 3] > 0)
    img = np_img(np.clip(arr, 0, 255).astype(np.uint8))
    # smoke columns
    smoke = np.zeros((SH, SW))
    for sx in (260, 780, 1340, 1720):
        n = fbm(xs / 60 + sx, ys / 90, sx, 5)
        widthc = 30 + (520 - ys) * 0.25
        col = np.exp(-((xs - sx - (520 - ys) * 0.35 - (n - 0.5) * 80) / np.maximum(widthc, 10)) ** 2)
        col *= (ys < 520) * np.clip((ys - 40) / 200, 0, 1)
        smoke = np.maximum(smoke, col * (0.5 + 0.7 * n))
    simg = np_img(ramp(np.clip(smoke, 0, 1), [(0, (0, 0, 0, 0)), (0.5, (70, 50, 60, 120)), (1, (110, 80, 80, 190))]))
    out = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    out.alpha_composite(simg)
    out.alpha_composite(img)
    out.save(apath(base + "mountains.png"))

    # 3) GIANT BROKEN FOREST (far) ----------------------------------------------------------------
    img = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rnd = random.Random(31)
    x = -40
    while x < SW + 80:
        h = rnd.randint(260, 420)
        w = rnd.randint(70, 130)
        broken_tree(d, x, 600, h, w, (34, 18, 26, 255), (190, 80, 50, 255), rnd, broken=rnd.random() < 0.8,
                    lean=rnd.uniform(-30, 30))
        x += rnd.randint(160, 260)
    d.rectangle([0, 600, SW, SH], fill=(30, 16, 22, 255))
    mist = np_img(ramp(np.exp(-((ys - 560) / 70) ** 2) * fbm(xs / 120, ys / 40, 4, 4) * 1.4,
                       [(0, (0, 0, 0, 0)), (1, (150, 70, 70, 140))]))
    img.alpha_composite(mist)
    img.save(apath(base + "forest_far.png"))

    # 4) MID: charred trunks & ruins ---------------------------------------------------------------
    img = Image.new("RGBA", (SW, SH), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rnd = random.Random(47)
    x = 40
    while x < SW:
        if rnd.random() < 0.35:
            # stone ruin (broken pillar/arch)
            w = rnd.randint(60, 110)
            h = rnd.randint(140, 260)
            d.polygon([(x, 640), (x + 6, 640 - h), (x + w * 0.5, 640 - h - rnd.randint(0, 30)), (x + w - 4, 640 - h + 20),
                       (x + w, 640)], fill=(62, 52, 58, 255))
            for k_ in range(4):
                yy = 640 - h * (k_ + 1) / 5
                d.line([(x + 4, yy), (x + w - 4, yy + rnd.randint(-4, 4))], fill=(40, 32, 38, 255), width=3)
            d.line([(x + w - 3, 640 - h + 20), (x + w, 640)], fill=(210, 100, 60, 255), width=3)
        else:
            h = rnd.randint(180, 330)
            w = rnd.randint(46, 80)
            broken_tree(d, x, 650, h, w, (22, 12, 14, 255), (255, 120, 50, 255), rnd, broken=True, lean=rnd.uniform(-20, 20))
            # embers in cracks
            for k_ in range(6):
                ey = 650 - rnd.random() * h * 0.8
                ex = x + (rnd.random() - 0.5) * w * 0.5
                d.line([(ex, ey), (ex + rnd.randint(-6, 6), ey + rnd.randint(6, 18))], fill=(255, 120, 40, 255), width=2)
        x += rnd.randint(170, 300)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    img.save(apath(base + "forest_mid.png"))

    # 5) GROUND (arena floor) 1920x300 -----------------------------------------------------------
    GH = 300
    gx, gy = grid(SW, GH)
    n = fbm(gx / 50, gy / 30, 77, 6)
    n2 = fbm(gx / 12, gy / 12, 78, 4)
    tt = gy / GH
    g = np.zeros((GH, SW, 4))
    c_top = np.array([84, 60, 54])
    c_bot = np.array([30, 20, 22])
    for i in range(3):
        g[..., i] = (c_top[i] * (1 - tt) + c_bot[i] * tt) * (0.7 + 0.5 * n) * (0.85 + 0.3 * n2)
    g[..., 3] = 255
    # top edge irregular
    edge = 22 + (fbm(gx[0] / 40, np.zeros(SW), 79, 4) - 0.5) * 18
    g[..., 3] = np.where(gy >= edge[None, :], 255, 0)
    top_band = np.clip(1 - np.abs(gy - edge[None, :] - 6) / 6, 0, 1)
    for i, cv in enumerate((150, 110, 90)):
        g[..., i] = g[..., i] * (1 - top_band * 0.6) + cv * top_band * 0.6
    # lava cracks
    crack = fbm(gx / 140 + 3, gy / 50, 81, 5)
    lava = np.clip(1 - np.abs(crack - 0.5) / 0.012, 0, 1) * (gy > edge[None, :] + 20)
    for i, cv in enumerate((255, 110, 30)):
        g[..., i] = g[..., i] * (1 - lava) + cv * lava
    gimg = np_img(np.clip(g, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(gimg)
    rnd = random.Random(83)
    for i in range(40):
        # rocks
        rx = rnd.randint(0, SW)
        ry = rnd.randint(40, GH - 10)
        rr = rnd.randint(6, 22)
        d.ellipse([rx - rr, ry - rr * 0.6, rx + rr, ry + rr * 0.6], fill=(54, 42, 42, 255), outline=(20, 14, 16, 255))
        d.arc([rx - rr, ry - rr * 0.6, rx + rr, ry + rr * 0.6], 200, 320, fill=(140, 100, 80, 255), width=2)
    for i in range(14):
        # twisted roots
        rx = rnd.randint(0, SW)
        pts = []
        yy = rnd.randint(30, 80)
        for k_ in range(8):
            pts.append((rx + k_ * 22, yy + math.sin(k_ * 0.9 + i) * 10 + k_ * 3))
        d.line(pts, fill=(42, 26, 22, 255), width=8)
        d.line(pts, fill=(80, 52, 40, 255), width=3)
    gimg.save(apath(base + "ground.png"))

    # 6) FOREGROUND (burnt grass, roots) 1920x220 ------------------------------------------------
    FH = 220
    img = Image.new("RGBA", (SW, FH), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rnd = random.Random(91)
    for i in range(260):
        x = rnd.randint(-10, SW + 10)
        h = rnd.randint(20, 90)
        lean = rnd.uniform(-18, 18)
        col = (rnd.randint(20, 40), rnd.randint(10, 20), rnd.randint(8, 14), 255)
        d.polygon([(x - 3, FH), (x + lean, FH - h), (x + 3, FH)], fill=col)
        if rnd.random() < 0.15:
            d.ellipse([x + lean - 2, FH - h - 2, x + lean + 2, FH - h + 2], fill=(255, 120, 40, 255))
    for i in range(10):
        x = rnd.randint(0, SW)
        rr = rnd.randint(30, 70)
        d.ellipse([x - rr, FH - rr * 0.7, x + rr, FH + rr * 0.7], fill=(18, 10, 12, 255))
    d.rectangle([0, FH - 14, SW, FH], fill=(14, 8, 10, 255))
    img.save(apath(base + "foreground.png"))

    # Preview 480x270 composite
    prev = Image.new("RGBA", (SW, SH), (0, 0, 0, 255))
    for nm in ("sky", "mountains", "forest_far", "forest_mid"):
        prev.alpha_composite(Image.open(apath(base + nm + ".png")).convert("RGBA"))
    prev.alpha_composite(Image.open(apath(base + "ground.png")).convert("RGBA"), (0, SH - 300 + 40))
    fg = Image.open(apath(base + "foreground.png")).convert("RGBA")
    prev.alpha_composite(fg, (0, SH - 220 + 80))
    for name, xoff in (("fabricio", 600), ("fabio", 1100)):
        fa = Image.open(apath(f"sprites/ui/fullart_{name}.png")).convert("RGBA").resize((380, 380), Image.LANCZOS)
        if name == "fabio":
            fa = fa.transpose(Image.FLIP_LEFT_RIGHT)
        prev.alpha_composite(fa, (xoff, SH - 300 + 40 + 24 - int(380 * BASE_Y / FRAME)))
    prev = prev.crop((240, 0, 240 + 1440, 810 if SH >= 810 else SH)).resize((480, 240), Image.LANCZOS)
    prev.save(apath(base + "preview.png"))
    print(f"  stage: 6 layers + preview ({time.time() - t0:.1f}s)")


# ---------------------------------------------------------------------------------------------
# UI, icone e splash
# ---------------------------------------------------------------------------------------------

def emblem(elem, size=128):
    E = ELEM[elem]
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    xs, ys = grid(size, size)
    r = np.sqrt((xs - size / 2) ** 2 + (ys - size / 2) ** 2) / (size / 2)
    disc = ramp(np.where(r < 0.96, 1 - r * 0.6, 0), [(0, (0, 0, 0, 0)), (0.4, E["dark"] + (255,)), (1, E["c0"] + (255,))])
    im = np_img(disc)
    d = ImageDraw.Draw(im)
    d.ellipse([3, 3, size - 4, size - 4], outline=E["c2"] + (255,), width=max(3, size // 32))
    c = size / 2
    s = size / 128
    if elem == "fire":
        layers = [(E["c1"], 1.0), (E["c2"], 0.68), (E["c3"], 0.38)]
        for col, k in layers:
            pts = [(c, c - 44 * s * k - 6 * s), (c + 18 * s * k, c - 6 * s * k), (c + 22 * s * k, c + 18 * s * k),
                   (c, c + 34 * s * k), (c - 22 * s * k, c + 18 * s * k), (c - 14 * s * k, c - 10 * s * k),
                   (c - 6 * s * k, c + 2 * s * k)]
            d.polygon(pts, fill=col + (255,))
    else:
        for j in range(6):
            a = j * math.pi / 3 - math.pi / 2
            p = (c + math.cos(a) * 42 * s, c + math.sin(a) * 42 * s)
            d.line([(c, c), p], fill=E["c3"] + (255,), width=int(6 * s))
            for bb in (0.55, 0.78):
                q = (c + math.cos(a) * 42 * s * bb, c + math.sin(a) * 42 * s * bb)
                for side in (-1, 1):
                    a2 = a + side * 0.7
                    d.line([q, (q[0] + math.cos(a2) * 12 * s, q[1] + math.sin(a2) * 12 * s)], fill=E["c2"] + (255,),
                           width=int(4 * s))
        d.polygon(star_poly((c, c), 14 * s, 6 * s, 6, -math.pi / 2), fill=E["c3"] + (255,))
    g = im.filter(ImageFilter.GaussianBlur(2 * s))
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.alpha_composite(g)
    out.alpha_composite(im)
    return out


def button_icon(letter, kind, size=160):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    xs, ys = grid(size, size)
    c = size / 2
    r = np.sqrt((xs - c) ** 2 + (ys - c) ** 2) / (size * 0.46)
    cols = {"A": (240, 160, 40), "B": (230, 70, 60), "C": (90, 170, 255), "D": (250, 220, 90)}
    col = cols[letter]
    body = ramp(np.where(r < 1, 1 - r * 0.7, 0), [(0, (0, 0, 0, 0)), (0.3, (14, 12, 20, 230)), (1, (46, 40, 60, 230))])
    im = np_img(body)
    d = ImageDraw.Draw(im)
    d.ellipse([c - size * 0.46, c - size * 0.46, c + size * 0.46, c + size * 0.46], outline=col + (255,), width=5)
    d.ellipse([c - size * 0.40, c - size * 0.40, c + size * 0.40, c + size * 0.40], outline=col + (90,), width=2)
    s = size / 160
    # icon
    if kind == "kick":
        boot = [(52, 92), (52, 60), (72, 60), (74, 86), (108, 92), (112, 104), (52, 104)]
        d.polygon([(p[0] * s, p[1] * s - 10 * s) for p in boot], fill=col + (255,))
        for i in range(3):
            d.line([(30 * s, (70 + i * 10) * s), (46 * s, (70 + i * 10) * s)], fill=col + (180,), width=int(3 * s))
    elif kind == "punch":
        d.rounded_rectangle([56 * s, 46 * s, 104 * s, 86 * s], radius=int(10 * s), fill=col + (255,))
        for i in range(3):
            d.line([((66 + i * 12) * s, 48 * s), ((66 + i * 12) * s, 62 * s)], fill=(30, 24, 30, 255), width=int(2 * s))
        d.rectangle([64 * s, 84 * s, 96 * s, 100 * s], fill=col + (255,))
        for i in range(3):
            d.line([(34 * s, (54 + i * 12) * s), (50 * s, (54 + i * 12) * s)], fill=col + (180,), width=int(3 * s))
    elif kind == "weak":
        d.ellipse([62 * s, 48 * s, 98 * s, 84 * s], fill=col + (255,))
        d.ellipse([72 * s, 58 * s, 88 * s, 74 * s], fill=(255, 255, 230, 255))
        d.polygon([(62 * s, 58 * s), (36 * s, 66 * s), (62 * s, 76 * s)], fill=col + (170,))
    elif kind == "strong":
        d.ellipse([50 * s, 36 * s, 110 * s, 96 * s], fill=col + (255,))
        d.ellipse([66 * s, 52 * s, 94 * s, 80 * s], fill=(240, 255, 255, 255))
        for j in range(8):
            a = j * math.pi / 4
            d.line([(80 * s + math.cos(a) * 34 * s, 66 * s + math.sin(a) * 34 * s),
                    (80 * s + math.cos(a) * 44 * s, 66 * s + math.sin(a) * 44 * s)], fill=col + (255,), width=int(3 * s))
    # letter (vector glyph)
    m = text_masks(letter, 30 * s, slant=0.1, pad=4)
    lt = Image.new("RGBA", m.size, (255, 255, 255, 0))
    lt.putalpha(m)
    om = m.filter(ImageFilter.MaxFilter(5))
    ol = color_layer(m.size, (10, 8, 14, 255), om)
    ol.alpha_composite(lt)
    im.alpha_composite(ol, (int(c - m.size[0] / 2), int(size * 0.86 - m.size[1])))
    return im


def generate_ui():
    t0 = time.time()
    # logo
    top = styled_text("ELEMENTAL", 150, (255, 236, 160), (210, 50, 20), glow=(255, 110, 30, 200), outline_px=7)
    bot = styled_text("ARENA", 120, (230, 252, 255), (40, 120, 230), glow=(80, 200, 255, 200), outline_px=7)
    W = max(top.size[0], bot.size[0])
    logo = Image.new("RGBA", (W, top.size[1] + bot.size[1] - 70), (0, 0, 0, 0))
    logo.alpha_composite(top, ((W - top.size[0]) // 2, 0))
    logo.alpha_composite(bot, ((W - bot.size[0]) // 2, top.size[1] - 70))
    logo.save(apath("sprites/ui/logo.png"))
    vs = styled_text("VS", 140, (255, 255, 255), (255, 170, 40), glow=(255, 255, 255, 160), outline_px=8)
    vs.save(apath("sprites/ui/vs.png"))
    for elem in ("fire", "ice"):
        emblem(elem, 128).save(apath(f"sprites/ui/emblem_{elem}.png"))
    for letter, kind in (("A", "kick"), ("B", "weak"), ("C", "strong"), ("D", "punch")):
        button_icon(letter, kind).save(apath(f"sprites/ui/btn_{letter.lower()}.png"))
    # joystick base & knob
    size = 280
    xs, ys = grid(size, size)
    c = size / 2
    r = np.sqrt((xs - c) ** 2 + (ys - c) ** 2) / (size * 0.48)
    base = ramp(np.where(r < 1, 0.4 + r * 0.6, 0), [(0, (0, 0, 0, 0)), (0.4, (10, 10, 18, 110)), (1, (40, 40, 60, 160))])
    im = np_img(base)
    d = ImageDraw.Draw(im)
    d.ellipse([c - size * 0.48, c - size * 0.48, c + size * 0.48, c + size * 0.48], outline=(255, 200, 120, 220), width=4)
    d.ellipse([c - size * 0.30, c - size * 0.30, c + size * 0.30, c + size * 0.30], outline=(140, 210, 255, 120), width=2)
    for j in range(8):
        a = j * math.pi / 4
        p1 = (c + math.cos(a) * size * 0.40, c + math.sin(a) * size * 0.40)
        p2 = (c + math.cos(a) * size * 0.46, c + math.sin(a) * size * 0.46)
        d.line([p1, p2], fill=(255, 255, 255, 200), width=4)
        tri = [(c + math.cos(a) * size * 0.36, c + math.sin(a) * size * 0.36),
               (c + math.cos(a + 0.09) * size * 0.32, c + math.sin(a + 0.09) * size * 0.32),
               (c + math.cos(a - 0.09) * size * 0.32, c + math.sin(a - 0.09) * size * 0.32)]
        d.polygon(tri, fill=(255, 255, 255, 120))
    im.save(apath("sprites/ui/joystick_base.png"))
    size = 120
    xs, ys = grid(size, size)
    c = size / 2
    r = np.sqrt((xs - c + 8) ** 2 + (ys - c + 10) ** 2) / (size * 0.55)
    rr = np.sqrt((xs - c) ** 2 + (ys - c) ** 2) / (size * 0.46)
    knob = ramp(np.where(rr < 1, 1 - r * 0.8, 0), [(0, (0, 0, 0, 0)), (0.2, (90, 60, 80, 230)), (1, (250, 230, 255, 240))])
    im = np_img(knob)
    ImageDraw.Draw(im).ellipse([c - size * 0.46, c - size * 0.46, c + size * 0.46, c + size * 0.46],
                               outline=(255, 255, 255, 230), width=3)
    im.save(apath("sprites/ui/joystick_knob.png"))
    # pause icon
    im = Image.new("RGBA", (96, 96), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([4, 4, 92, 92], fill=(12, 10, 18, 190), outline=(255, 255, 255, 220), width=3)
    d.rounded_rectangle([32, 28, 42, 68], radius=3, fill=(255, 255, 255, 255))
    d.rounded_rectangle([54, 28, 64, 68], radius=3, fill=(255, 255, 255, 255))
    im.save(apath("sprites/ui/pause.png"))
    # menu background 1920x1080 (fire vs ice clash)
    W, H = 1920, 1080
    xs, ys = grid(W, H)
    tx = xs / W
    arr = np.zeros((H, W, 4))
    fire = np.array([120, 20, 10])
    ice = np.array([10, 40, 120])
    dark = np.array([10, 8, 16])
    blend = np.clip((tx - 0.5) * 3 + 0.5, 0, 1)
    vign = np.clip(1 - np.sqrt(((xs - W / 2) / (W * 0.7)) ** 2 + ((ys - H / 2) / (H * 0.8)) ** 2), 0, 1)
    n = fbm(xs / 220, ys / 220, 5, 5)
    for i in range(3):
        arr[..., i] = (fire[i] * (1 - blend) + ice[i] * blend) * (0.35 + 0.9 * n) * vign + dark[i] * (1 - vign)
    clash = np.exp(-(((xs - W / 2) / 120) ** 2 + ((ys - H * 0.45) / 300) ** 2))
    for i, cv in enumerate((255, 230, 240)):
        arr[..., i] += clash * cv * 0.8
    arr[..., 3] = 255
    bg = np_img(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(bg)
    rnd = random.Random(12)
    x = -40
    while x < W + 60:
        h = rnd.randint(300, 600)
        w = rnd.randint(60, 120)
        broken_tree(d, x, H, h, w, (8, 6, 10, 255), (120, 60, 70, 255), rnd, broken=True, lean=rnd.uniform(-30, 30))
        x += rnd.randint(200, 340)
    bg.save(apath("sprites/ui/menu_bg.png"))
    # app icon
    icon = make_icon(512)
    icon.save(rpath("icon.png"))
    icon.resize((192, 192), Image.LANCZOS).save(apath("sprites/ui/icon_192.png"))
    fg, bgl = make_adaptive_icon(432)
    fg.save(apath("sprites/ui/icon_adaptive_fg.png"))
    bgl.save(apath("sprites/ui/icon_adaptive_bg.png"))
    # splash
    sp = Image.new("RGBA", (1280, 720), (8, 6, 12, 255))
    lg = logo.copy()
    sc = 900 / lg.size[0]
    lg = lg.resize((int(lg.size[0] * sc), int(lg.size[1] * sc)), Image.LANCZOS)
    sp.alpha_composite(lg, ((1280 - lg.size[0]) // 2, (720 - lg.size[1]) // 2))
    sp.save(apath("sprites/ui/splash.png"))
    print(f"  ui: logo, emblems, buttons, joystick, icons ({time.time() - t0:.1f}s)")


def make_icon(size):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    xs, ys = grid(size, size)
    c = size / 2
    rr = np.sqrt((xs - c) ** 2 + (ys - c) ** 2) / (size / 2)
    left = np.array([150, 24, 10])
    right = np.array([14, 56, 160])
    t = np.clip((xs - ys) / size * 1.5 + 0.5, 0, 1)
    arr = np.zeros((size, size, 4))
    for i in range(3):
        arr[..., i] = (left[i] * (1 - t) + right[i] * t) * (1.1 - rr * 0.6)
    arr[..., 3] = 255
    im = np_img(np.clip(arr, 0, 255).astype(np.uint8))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=int(size * 0.2), fill=255)
    draw_icon_symbol(im, size, 1.0)
    im.putalpha(mask)
    return im


def draw_icon_symbol(im, size, scale):
    c = size / 2
    s = size / 512 * scale
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    E1, E2 = ELEM["fire"], ELEM["ice"]
    # flame diagonal (bottom-left -> top-right) and crystal diagonal (crossed)
    for col, k in ((E1["c1"], 1.0), (E1["c2"], 0.65), (E1["c3"], 0.33)):
        pts = [(c - 150 * s, c + 150 * s), (c - 60 * s * k, c + 10 * s), (c + 150 * s * k, c - 150 * s * k),
               (c + 10 * s, c + 60 * s * k)]
        d.polygon(pts, fill=col + (255,))
    for col, w in ((E2["c1"], 52), (E2["c2"], 34), (E2["c3"], 14)):
        pts = [(c - 150 * s, c - 150 * s), (c + w * s, c - w * 0.2 * s), (c + 150 * s, c + 150 * s),
               (c - w * s, c + w * 0.2 * s)]
        d.polygon(pts, fill=col + (255,))
    glow_composite(im, layer, int(10 * s) + 1)
    txt = styled_text("EA", int(150 * s), (255, 255, 255), (255, 200, 120), glow=(0, 0, 0, 200), outline_px=max(3, int(8 * s)),
                      glow_radius=max(2, int(8 * s)))
    im.alpha_composite(txt, (int(c - txt.size[0] / 2), int(c - txt.size[1] / 2)))


def make_adaptive_icon(size):
    bg = Image.new("RGBA", (size, size), (0, 0, 0, 255))
    xs, ys = grid(size, size)
    t = np.clip((xs - ys) / size * 1.5 + 0.5, 0, 1)
    arr = np.zeros((size, size, 4))
    for i, (a, b) in enumerate(((150, 14), (24, 56), (10, 160))):
        arr[..., i] = a * (1 - t) + b * t
    arr[..., 3] = 255
    bg = np_img(np.clip(arr, 0, 255).astype(np.uint8))
    fg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw_icon_symbol(fg, size, 0.62)
    return fg, bg


# ---------------------------------------------------------------------------------------------
# Audio (numpy -> WAV 16-bit)
# ---------------------------------------------------------------------------------------------

SR = 22050


def write_wav(path, data, sr=SR):
    data = np.asarray(data, dtype=np.float64)
    peak = np.max(np.abs(data)) or 1.0
    data = data / peak * 0.89
    pcm = (np.clip(data, -1, 1) * 32767).astype("<i2")
    with wave.open(apath(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def tvec(dur):
    return np.arange(int(dur * SR)) / SR


def env_adsr(n, a=0.005, d=0.05, s=0.6, r=0.1, sustain_time=None):
    total = n / SR
    st = sustain_time if sustain_time is not None else max(0.0, total - a - d - r)
    seg = []
    seg.append(np.linspace(0, 1, max(1, int(a * SR)), endpoint=False))
    seg.append(np.linspace(1, s, max(1, int(d * SR)), endpoint=False))
    seg.append(np.full(max(0, int(st * SR)), s))
    seg.append(np.linspace(s, 0, max(1, int(r * SR))))
    e = np.concatenate(seg)
    if len(e) < n:
        e = np.concatenate([e, np.zeros(n - len(e))])
    return e[:n]


def lowpass(x, cutoff):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= 1 / np.sqrt(1 + (f / cutoff) ** 4)
    return np.fft.irfft(X, len(x))


def highpass(x, cutoff):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= 1 / np.sqrt(1 + (cutoff / np.maximum(f, 1e-3)) ** 4)
    return np.fft.irfft(X, len(x))


def bandpass(x, lo, hi):
    return highpass(lowpass(x, hi), lo)


def noise(n, seed=0):
    return np.random.default_rng(seed).uniform(-1, 1, n)


def saw(freq, t, detune=0.0):
    ph = (freq * (1 + detune)) * t
    return 2 * (ph - np.floor(ph + 0.5))


def sq(freq, t, duty=0.5):
    ph = (freq * t) % 1.0
    return np.where(ph < duty, 1.0, -1.0)


def sine(freq, t):
    return np.sin(2 * np.pi * freq * t)


def sweep(f0, f1, dur, curve=2.0):
    t = tvec(dur)
    k = (t / dur) ** curve
    f = f0 + (f1 - f0) * k
    ph = np.cumsum(f) / SR
    return np.sin(2 * np.pi * ph), t


def reverb(x, decay=1.2, mix_=0.3, seed=1):
    n = int(decay * SR)
    ir = noise(n, seed) * np.exp(-np.linspace(0, 6, n))
    ir = lowpass(ir, 5000)
    L = len(x) + n
    nfft = 1 << (L - 1).bit_length()
    y = np.fft.irfft(np.fft.rfft(x, nfft) * np.fft.rfft(ir, nfft), nfft)[:L]
    y /= np.max(np.abs(y)) or 1
    out = np.concatenate([x, np.zeros(n)]) * (1 - mix_) + y * mix_ * np.max(np.abs(x))
    return out


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def sfx_all():
    out = {}
    # punch: thump + snap
    t = tvec(0.22)
    th, _ = sweep(180, 50, 0.22, 0.6)
    out["punch"] = th * np.exp(-t * 22) * 0.9 + lowpass(noise(len(t), 1), 3000) * np.exp(-t * 45) * 0.7
    # kick: whoosh + thump
    t = tvec(0.32)
    wh = bandpass(noise(len(t), 2), 400, 2500) * np.sin(np.pi * np.clip(t / 0.18, 0, 1)) * 0.6
    th, _ = sweep(150, 45, 0.32, 0.5)
    out["kick"] = wh + np.concatenate([np.zeros(int(0.12 * SR)), (th * np.exp(-t * 18))[: len(t) - int(0.12 * SR)]])
    t = tvec(0.25)
    th, _ = sweep(220, 70, 0.25, 0.5)
    out["hit_light"] = th * np.exp(-t * 20) + bandpass(noise(len(t), 3), 800, 6000) * np.exp(-t * 35) * 0.8
    t = tvec(0.7)
    th, _ = sweep(120, 30, 0.7, 0.7)
    out["hit_heavy"] = reverb(th * np.exp(-t * 7) + lowpass(noise(len(t), 4), 1800) * np.exp(-t * 12) * 0.9, 0.6, 0.25)
    t = tvec(0.45)
    ping = sum(sine(f, t) * np.exp(-t * dcy) for f, dcy in ((1320, 9), (2210, 12), (3170, 16), (4420, 20)))
    out["block"] = ping * 0.35 + bandpass(noise(len(t), 5), 2000, 8000) * np.exp(-t * 40) * 0.6
    t = tvec(0.5)
    wh = bandpass(noise(len(t), 6), 300, 3000) * np.sin(np.pi * t / 0.5) ** 2
    crack = (noise(len(t), 7) > 0.97) * noise(len(t), 8) * np.exp(-t * 4)
    out["fire_cast"] = wh * 0.8 + crack * 0.6 + sweep(200, 600, 0.5, 1)[0] * 0.15 * np.exp(-t * 4)
    t = tvec(0.9)
    out["fire_explode"] = reverb(lowpass(noise(len(t), 9), 2200) * np.exp(-t * 6) +
                                 sweep(100, 35, 0.9, 0.6)[0] * np.exp(-t * 5) * 0.8 +
                                 (noise(len(t), 10) > 0.96) * noise(len(t), 11) * np.exp(-t * 3) * 0.5, 0.5, 0.25)
    t = tvec(0.6)
    chimes = sum(sine(midi(n), t) * np.exp(-t * (6 + i)) for i, n in enumerate((88, 91, 95, 100)))
    out["ice_cast"] = chimes * 0.35 + bandpass(noise(len(t), 12), 3000, 9000) * np.sin(np.pi * t / 0.6) * 0.4
    t = tvec(0.8)
    clicks = (noise(len(t), 13) > 0.93) * noise(len(t), 14) * np.exp(-t * 5)
    shimmer = sum(sine(midi(n), t) * np.exp(-t * 5) for n in (84, 89, 96, 101, 103))
    out["ice_shatter"] = reverb(highpass(clicks, 2500) * 0.9 + shimmer * 0.25 + lowpass(noise(len(t), 15), 900) * np.exp(-t * 15) * 0.6, 0.7, 0.3)
    t = tvec(0.6)
    out["charge"] = sweep(120, 900, 0.6, 1.4)[0] * np.linspace(0.2, 1, len(t)) * 0.5 + bandpass(
        noise(len(t), 16), 500, 4000) * np.linspace(0, 1, len(t)) ** 2 * 0.5
    t = tvec(1.3)
    rumble = lowpass(noise(len(t), 17), 220) * np.linspace(0.2, 1, len(t))
    roar = bandpass(noise(len(t), 18), 300, 2500) * np.linspace(0, 1, len(t)) ** 2
    out["meteor_fire_summon"] = reverb(rumble * 1.2 + roar * 0.6 + sweep(60, 220, 1.3, 2)[0] * 0.4, 1.0, 0.3)
    t = tvec(2.2)
    boom = sweep(90, 24, 2.2, 0.5)[0] * np.exp(-t * 2.2)
    out["meteor_fire_impact"] = reverb(boom * 1.2 + lowpass(noise(len(t), 19), 1600) * np.exp(-t * 3) +
                                       (noise(len(t), 20) > 0.97) * noise(len(t), 21) * np.exp(-t * 1.5) * 0.5, 1.4, 0.35)
    t = tvec(1.3)
    wind = bandpass(noise(len(t), 22), 600, 5000) * np.linspace(0.2, 1, len(t))
    ch = sum(sine(midi(n), t) * (0.5 + 0.5 * np.sin(t * 9 + n)) for n in (79, 86, 91, 98))
    out["meteor_ice_summon"] = reverb(wind * 0.7 + ch * 0.18 + lowpass(noise(len(t), 23), 200) * 0.6, 1.0, 0.35)
    t = tvec(2.2)
    out["meteor_ice_impact"] = reverb(boom * 1.1 + highpass((noise(len(t), 24) > 0.9) * noise(len(t), 25), 3000) *
                                      np.exp(-t * 2.5) * 0.9 +
                                      sum(sine(midi(n), t) * np.exp(-t * 3) for n in (96, 100, 103)) * 0.25, 1.4, 0.35)
    for i, n in enumerate((72, 72, 72)):
        t = tvec(0.35)
        out[f"count_{3 - i}"] = (sq(midi(n + i * 2), t, 0.3) * 0.25 + sine(midi(n + i * 2 - 12), t) * 0.6) * env_adsr(len(t), 0.003, 0.08, 0.4, 0.2)
    t = tvec(1.0)
    chord = sum(saw(midi(n), t, 0.003) + saw(midi(n), t, -0.004) for n in (60, 67, 72, 76, 79))
    out["go"] = reverb(lowpass(chord, 3500) * env_adsr(len(t), 0.005, 0.2, 0.5, 0.5) * 0.25 +
                       sweep(120, 40, 1.0, 0.5)[0] * np.exp(-tvec(1.0) * 6) * 0.9, 0.8, 0.25)
    # victory fanfare
    seq = [(60, 0.14), (64, 0.14), (67, 0.14), (72, 0.5)]
    parts = []
    for n, d in seq:
        t = tvec(d)
        tone = (saw(midi(n), t, 0.002) + saw(midi(n), t, -0.003)) * 0.5 + sine(midi(n - 12), t) * 0.4
        parts.append(lowpass(tone, 3000) * env_adsr(len(t), 0.01, 0.05, 0.8, min(0.1, d * 0.5)))
    out["victory"] = reverb(np.concatenate(parts), 1.2, 0.3)
    seq = [(64, 0.25), (63, 0.25), (62, 0.25), (55, 0.8)]
    parts = []
    for n, d in seq:
        t = tvec(d)
        parts.append(lowpass(saw(midi(n), t) + saw(midi(n - 12), t, 0.004), 1500) * env_adsr(len(t), 0.02, 0.1, 0.7, d * 0.4))
    out["defeat"] = reverb(np.concatenate(parts), 1.2, 0.35)
    t = tvec(0.07)
    out["ui_click"] = sine(1800, t) * np.exp(-t * 80) + sine(900, t) * np.exp(-t * 60) * 0.5
    t = tvec(0.12)
    out["ui_back"] = sweep(900, 500, 0.12, 1)[0] * np.exp(-t * 30)
    t = tvec(0.25)
    out["ui_confirm"] = (sine(midi(79), t) * env_adsr(len(t), 0.002, 0.05, 0.5, 0.15) +
                         np.concatenate([np.zeros(int(0.06 * SR)), sine(midi(86), tvec(0.19)) * np.exp(-tvec(0.19) * 14)]) * 0.8)
    t = tvec(0.4)
    out["roll"] = bandpass(noise(len(t), 26), 300, 2200) * np.sin(np.pi * t / 0.4) * 0.8
    t = tvec(0.25)
    out["jump"] = bandpass(noise(len(t), 27), 500, 3000) * np.exp(-t * 10) * 0.6 + sweep(200, 420, 0.25, 1)[0] * np.exp(-t * 14) * 0.3
    t = tvec(0.2)
    out["land"] = lowpass(noise(len(t), 28), 600) * np.exp(-t * 30) + sweep(120, 50, 0.2, 0.5)[0] * np.exp(-t * 25) * 0.7
    t = tvec(0.25)
    out["whoosh"] = bandpass(noise(len(t), 29), 700, 4000) * np.sin(np.pi * t / 0.25) ** 2 * 0.8
    t = tvec(2.0)
    out["ko"] = reverb(sweep(80, 28, 2.0, 0.4)[0] * np.exp(-t * 1.8) + lowpass(noise(len(t), 30), 900) * np.exp(-t * 2.5) * 0.6, 1.5, 0.4)
    t = tvec(0.9)
    rev = bandpass(noise(len(t), 31), 2000, 9000) * (t / 0.9) ** 3
    out["super_flash"] = rev * 0.8 + np.concatenate([np.zeros(int(0.8 * SR)), (sweep(300, 60, 0.1, 0.5)[0])])[: len(t)] * 0.8
    t = tvec(0.6)
    out["invite"] = sum(sine(midi(n), t) * np.exp(-((t - o) * 8).clip(0) ) * (t >= o) for n, o in ((76, 0), (81, 0.12), (88, 0.24))) * 0.4
    for name, data in out.items():
        write_wav(f"audio/sfx/{name}.wav", data)
    print(f"  audio: {len(out)} sfx")


def render_music(bpm, bars, pattern_fn, seed):
    beat = 60.0 / bpm
    total = bars * 4 * beat
    n = int(round(total * SR))
    buf = np.zeros(n + SR * 3)
    pattern_fn(buf, beat, bars, seed)
    # wrap tail for seamless loop
    out = buf[:n].copy()
    out[: len(buf) - n] += buf[n:]
    return out


def add(buf, start, sig):
    i = int(start * SR)
    if i >= len(buf):
        return
    j = min(len(buf), i + len(sig))
    buf[i:j] += sig[: j - i]


def drum_kick(dur=0.45):
    t = tvec(dur)
    s, _ = sweep(140, 42, dur, 0.35)
    return s * np.exp(-t * 7) + lowpass(noise(len(t), 40), 800) * np.exp(-t * 60) * 0.3


def drum_taiko(dur=0.8, seed=41):
    t = tvec(dur)
    s, _ = sweep(110, 55, dur, 0.4)
    return s * np.exp(-t * 4.5) + lowpass(noise(len(t), seed), 500) * np.exp(-t * 18) * 0.6


def drum_snare(dur=0.25, seed=42):
    t = tvec(dur)
    return bandpass(noise(len(t), seed), 900, 7000) * np.exp(-t * 18) * 0.7 + sine(190, t) * np.exp(-t * 25) * 0.5


def drum_hat(dur=0.06, seed=43):
    t = tvec(dur)
    return highpass(noise(len(t), seed), 7000) * np.exp(-t * 70) * 0.35


def pad(notes, dur, bright=1800, seed=0):
    t = tvec(dur)
    s = np.zeros(len(t))
    for n in notes:
        f = midi(n)
        s += saw(f, t, 0.004) + saw(f, t, -0.005) + 0.5 * saw(f * 0.5, t, 0.002)
    s = lowpass(s, bright)
    return s * env_adsr(len(t), 0.4, 0.3, 0.8, 0.6) / max(1, len(notes))


def brass(note, dur, bright=2600):
    t = tvec(dur)
    f = midi(note)
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.5 * t) * np.clip(t / 0.3, 0, 1)
    ph = np.cumsum(f * vib) / SR
    s = 2 * (ph - np.floor(ph + 0.5)) + 0.6 * (2 * ((ph * 1.002) - np.floor(ph * 1.002 + 0.5)))
    s = lowpass(s, bright)
    return s * env_adsr(len(t), 0.05, 0.1, 0.85, min(0.25, dur * 0.4))


def bass(note, dur):
    t = tvec(dur)
    f = midi(note)
    s = saw(f, t) * 0.6 + sq(f, t, 0.5) * 0.3 + sine(f / 2, t) * 0.6
    return lowpass(s, 900) * env_adsr(len(t), 0.005, 0.08, 0.7, min(0.08, dur * 0.3))


def pluck(note, dur, seed=0):
    t = tvec(dur)
    f = midi(note)
    s = saw(f, t) + 0.5 * sq(f * 2, t, 0.25)
    return lowpass(s, 4200) * np.exp(-t * 9)


def menu_music(buf, beat, bars, seed):
    # D minor epic: i - VI - III - VII  (Dm, Bb, F, C)
    chords = [[50, 53, 57], [46, 50, 53], [53, 57, 60], [48, 52, 55]]
    melody = [(74, 1.5), (72, 0.5), (69, 1.0), (72, 1.0), (70, 2.0), (69, 1.0), (65, 1.0),
              (69, 1.5), (67, 0.5), (65, 1.0), (64, 1.0), (62, 3.0), (None, 1.0)]
    for bar in range(bars):
        t0 = bar * 4 * beat
        ch = chords[bar % 4]
        add(buf, t0, pad([n + 12 for n in ch] + [ch[0]], 4 * beat + 0.4, 1600) * 0.55)
        add(buf, t0, bass(ch[0] - 12, 4 * beat * 0.95) * 0.5)
        # taiko pattern
        for b, v in ((0, 1.0), (1.5, 0.6), (2, 0.9), (3, 0.5), (3.5, 0.7)):
            add(buf, t0 + b * beat, drum_taiko(0.8, 41 + bar) * v * 0.8)
        # arpeggio pluck
        for i in range(8):
            n = ch[i % 3] + 24 + (12 if i in (3, 7) else 0)
            add(buf, t0 + i * beat * 0.5, pluck(n, 0.4) * 0.12)
    if bars >= 8:
        pos = 4 * 4 * beat
        for rep in range(max(1, (bars - 4) // 8)):
            tt = pos + rep * 8 * 4 * beat
            for n, d in melody:
                if n is not None:
                    add(buf, tt, brass(n, d * beat * 0.98) * 0.35)
                tt += d * beat


def battle_music(buf, beat, bars, seed):
    # E minor driving: Em - C - D - B
    roots = [40, 36, 38, 35]
    stabs = [[52, 55, 59], [48, 52, 55], [50, 54, 57], [47, 51, 54]]
    lead = [(76, 0.5), (79, 0.5), (81, 1.0), (79, 0.5), (76, 0.5), (74, 1.0), (76, 0.75), (74, 0.25), (71, 1.0),
            (72, 1.0), (74, 1.0), (76, 2.0), (None, 2.0), (83, 0.5), (81, 0.5), (79, 1.0), (78, 1.0), (76, 3.0), (None, 1.0)]
    for bar in range(bars):
        t0 = bar * 4 * beat
        r = roots[bar % 4]
        for i in range(8):
            n = r + (12 if i % 4 == 3 else 0)
            add(buf, t0 + i * beat * 0.5, bass(n, beat * 0.45) * 0.55)
        for b in (0, 1.5, 2, 2.75):
            add(buf, t0 + b * beat, drum_kick() * 0.85)
        for b in (1, 3):
            add(buf, t0 + b * beat, drum_snare(0.25, 42 + bar) * 0.8)
        for i in range(8):
            add(buf, t0 + i * beat * 0.5, drum_hat(0.06, 43 + i) * (0.9 if i % 2 else 0.6))
        for b in (0, 0.75, 1.5, 2.5, 3.0):
            add(buf, t0 + b * beat, pad(stabs[bar % 4], beat * 0.35, 2600) * 0.35)
        if bar % 4 == 3:
            for i in range(4):
                add(buf, t0 + (3 + i * 0.25) * beat, drum_taiko(0.4, 50 + i) * 0.4)
    if bars >= 8:
        for rep in range(bars // 8):
            tt = (rep * 8 + 0) * 4 * beat
            if rep % 2 == 0 and rep > 0 or rep == 0 and bars >= 16:
                pass
            for n, d in lead:
                if n is not None:
                    add(buf, tt, brass(n, d * beat * 0.95, 3200) * 0.28)
                tt += d * beat


def generate_audio():
    t0 = time.time()
    sfx_all()
    m = render_music(92, 16, menu_music, 1)
    m = reverb(m, 1.6, 0.22)[: len(m)]
    write_wav("audio/music/menu_theme.wav", m)
    b = render_music(144, 16, battle_music, 2)
    b = reverb(b, 0.8, 0.12)[: len(b)]
    write_wav("audio/music/battle_theme.wav", b)
    print(f"  audio: music menu {len(m) / SR:.1f}s, battle {len(b) / SR:.1f}s ({time.time() - t0:.1f}s)")


# ---------------------------------------------------------------------------------------------

def main():
    only = None
    if "--only" in sys.argv:
        only = set(sys.argv[sys.argv.index("--only") + 1].split(","))
    random.seed(1234)
    np.random.seed(1234)
    t0 = time.time()
    print("ELEMENTAL ARENA - gerando assets...")
    if not only or "fighters" in only:
        generate_fighter(FABRICIO)
        generate_fighter(FABIO)
    if not only or "vfx" in only:
        generate_vfx()
    if not only or "ui" in only:
        generate_ui()
    if not only or "stage" in only:
        generate_stage()
    if not only or "audio" in only:
        generate_audio()
    print(f"Concluido em {time.time() - t0:.1f}s")


if __name__ == "__main__":
    main()
