"""Renders the Learning Path's legal world (assets/path/*.webp) with a small ray marcher: still-life objects and three wide
architectural backdrops (courtroom, law library, court dome). Each appears once on the map.

Every object is real 3D geometry (signed distance fields) lit by a warm key light, a cool indigo fill and soft shadows,
with a transparent background and its own contact shadow. Colours stay within the app theme: indigo leather, champagne
gold, pale marble and warm wood.

    python tool/render_path_art.py            # all objects
    python tool/render_path_art.py books      # one of them
"""
import math
import os
import sys
from multiprocessing import Pool

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'path')
SIZE, SS = 360, 2
F = np.float32

# ------------------------------------------------------------------ distance functions (p is N x 3, y is up)


def length(v):
    return np.sqrt(np.sum(v * v, axis=-1))


def box(p, c, h, r=0.0):
    q = np.abs(p - np.array(c, F)) - (np.array(h, F) - r)
    return length(np.maximum(q, 0)) + np.minimum(np.max(q, axis=-1), 0) - r


def sphere(p, c, r):
    return length(p - np.array(c, F)) - r


def capsule(p, a, b, r, r2=None):
    a, b = np.array(a, F), np.array(b, F)
    pa, ba = p - a, b - a
    h = np.clip(pa @ ba / np.dot(ba, ba), 0, 1)
    return length(pa - h[:, None] * ba) - (r if r2 is None else r + (r2 - r) * h)


def cylinder(p, a, b, r, round_=0.0):
    a, b = np.array(a, F), np.array(b, F)
    ba = b - a
    h = math.sqrt(float(np.dot(ba, ba)))
    n = ba / h
    pa = p - (a + b) / 2
    y = pa @ n
    x = length(pa - y[:, None] * n)
    dx, dy = x - (r - round_), np.abs(y) - (h / 2 - round_)
    return np.minimum(np.maximum(dx, dy), 0) + np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2) - round_


def torus_y(p, c, R, r):
    q = p - np.array(c, F)
    return np.sqrt((np.sqrt(q[:, 0] ** 2 + q[:, 2] ** 2) - R) ** 2 + q[:, 1] ** 2) - r


def bowl(p, c, r, t):
    """The lower half of a thin spherical shell."""
    d = np.abs(sphere(p, c, r)) - t
    return np.maximum(d, p[:, 1] - (c[1] - r * 0.45))


def noise(p, s):
    x, y, z = p[:, 0] * s, p[:, 1] * s, p[:, 2] * s
    return (np.sin(x * 1.7 + np.sin(z * 2.3)) + np.sin(y * 2.1 + np.sin(x * 1.3)) + np.sin(z * 1.9 + np.sin(y * 2.7))) / 3


# ------------------------------------------------------------------ materials: (colour, specular, gloss, metal, kind)

GOLD = ((0.86, 0.69, 0.36), 0.9, 40, 0.85, None)
GOLD_DARK = ((0.62, 0.47, 0.22), 0.7, 30, 0.8, None)
MARBLE = ((0.89, 0.87, 0.93), 0.25, 30, 0.0, 'marble')
MARBLE_SHADE = ((0.66, 0.63, 0.80), 0.15, 20, 0.0, 'marble')
WOOD = ((0.46, 0.24, 0.12), 0.45, 45, 0.0, 'wood')
WOOD_DARK = ((0.29, 0.14, 0.08), 0.45, 45, 0.0, 'wood')
INDIGO = ((0.26, 0.17, 0.62), 0.3, 18, 0.0, 'leather')
INK = ((0.13, 0.11, 0.27), 0.3, 18, 0.0, 'leather')
PLUM = ((0.20, 0.12, 0.42), 0.3, 18, 0.0, 'leather')
PAGES = ((0.93, 0.89, 0.78), 0.05, 8, 0.0, 'pages')
PARCHMENT = ((0.93, 0.87, 0.70), 0.06, 8, 0.0, 'parchment')
INKLINE = ((0.33, 0.27, 0.36), 0.0, 4, 0.0, None)
FEATHER = ((0.90, 0.88, 0.96), 0.15, 12, 0.0, None)
GLASS = ((0.20, 0.15, 0.45), 1.0, 90, 0.2, None)
RIBBON = ((0.84, 0.64, 0.24), 0.5, 25, 0.4, None)
GLOW = ((1.00, 0.86, 0.55), 0.0, 4, 0.0, 'glow')  # gives its own light

# ------------------------------------------------------------------ scenes: each returns a list of (distance, material)


def gavel(p):
    head_a, head_b = np.array((-0.62, 0.62, -0.30), F), np.array((0.02, 0.62, 0.34), F)
    axis = head_b - head_a
    axis = axis / np.linalg.norm(axis)
    mid = (head_a + head_b) / 2
    parts = [
        (cylinder(p, (-0.28, 0, 0.02), (-0.28, 0.14, 0.02), 0.66, 0.05), WOOD_DARK),
        (cylinder(p, (-0.28, 0.14, 0.02), (-0.28, 0.27, 0.02), 0.52, 0.04), WOOD),
        (torus_y(p, (-0.28, 0.14, 0.02), 0.60, 0.022), GOLD),
        (cylinder(p, head_a, head_b, 0.24, 0.05), WOOD),
        (capsule(p, mid, (1.00, 0.20, -0.42), 0.085, 0.075), WOOD),
        (sphere(p, (1.02, 0.19, -0.43), 0.115), WOOD_DARK),
    ]
    for t in (0.10, 0.90):
        c = head_a + (head_b - head_a) * t
        parts.append((cylinder(p, c - axis * 0.055, c + axis * 0.055, 0.262, 0.02), GOLD))
    parts.append((cylinder(p, mid - axis * 0.04, mid + axis * 0.04, 0.255, 0.015), GOLD_DARK))
    return parts


def _book(p, y, h, w, d, dx, leather):
    """A closed book lying flat, spine towards the viewer (+z)."""
    cover_top = box(p, (dx, y + h - 0.022, 0), (w, 0.022, d), 0.015)
    cover_bot = box(p, (dx, y + 0.022, 0), (w, 0.022, d), 0.015)
    spine = box(p, (dx, y + h / 2, d - 0.04), (w, h / 2, 0.06), 0.045)
    pages = box(p, (dx, y + h / 2, -0.02), (w - 0.035, h / 2 - 0.035, d - 0.05), 0.008)
    bands = np.minimum(box(p, (dx - w * 0.82, y + h / 2, d - 0.035), (0.025, h / 2 + 0.004, 0.062), 0.008),
                       box(p, (dx + w * 0.82, y + h / 2, d - 0.035), (0.025, h / 2 + 0.004, 0.062), 0.008))
    return [(np.minimum(np.minimum(cover_top, cover_bot), spine), leather), (pages, PAGES), (bands, GOLD)]


BOOKS = [(0.00, 0.34, 0.98, 0.56, 0.00, INDIGO), (0.34, 0.30, 0.90, 0.52, 0.05, INK), (0.64, 0.24, 0.72, 0.46, -0.10, PLUM)]
TITLES = ['CONSTITUTION OF INDIA', 'BHARATIYA NYAYA SANHITA', '']


def books(p):
    parts = []
    for y, h, w, d, dx, leather in BOOKS:
        parts += _book(p, y, h, w, d, dx, leather)
    # A small brass pair of balls on the top book, like a paperweight.
    parts.append((sphere(p, (-0.10, 0.98, 0), 0.10), GOLD))
    parts.append((torus_y(p, (-0.10, 0.89, 0), 0.09, 0.022), GOLD_DARK))
    return parts


def courthouse(p):
    parts = []
    for i in range(3):
        parts.append((box(p, (0, 0.05 + i * 0.10, 0), (1.28 - i * 0.09, 0.052, 0.62 - i * 0.07), 0.012), MARBLE if i % 2 == 0 else MARBLE_SHADE))
    for x in (-0.88, -0.53, -0.18, 0.18, 0.53, 0.88):
        q = p - np.array((x, 0, 0.30), F)
        r = 0.088 + 0.008 * np.cos(12 * np.arctan2(q[:, 2], q[:, 0])) - 0.012 * np.clip((p[:, 1] - 0.3) / 0.8, 0, 1)
        shaft = np.maximum(np.sqrt(q[:, 0] ** 2 + q[:, 2] ** 2) - r, np.abs(p[:, 1] - 0.74) - 0.40)
        parts.append((shaft * 0.8, MARBLE))
        parts.append((box(p, (x, 0.34, 0.30), (0.12, 0.035, 0.12), 0.012), MARBLE))
        parts.append((box(p, (x, 1.16, 0.30), (0.125, 0.04, 0.125), 0.012), GOLD))
    parts.append((box(p, (0, 0.74, -0.16), (1.00, 0.44, 0.12)), ((0.25, 0.20, 0.48), 0.1, 10, 0.0, None)))
    parts.append((box(p, (0, 0.62, -0.03), (0.15, 0.32, 0.02), 0.01), WOOD_DARK))
    parts.append((box(p, (0, 1.27, 0.02), (1.10, 0.075, 0.46), 0.012), MARBLE))
    parts.append((box(p, (0, 1.36, 0.02), (1.16, 0.022, 0.50), 0.008), GOLD))
    # Pediment: a triangular prism.
    x, y, z = np.abs(p[:, 0]), p[:, 1] - 1.38, p[:, 2] - 0.02
    slope = (x * 0.40 + (y - 0.46) * 1.15) / math.hypot(0.40, 1.15)
    tri = np.maximum(np.maximum(slope, -y), np.abs(z) - 0.46)
    inner = np.maximum(np.maximum((x * 0.40 + (y - 0.34) * 1.15) / math.hypot(0.40, 1.15), -(y - 0.07)), -(z - 0.40))
    parts.append((np.maximum(tri, -inner), MARBLE))
    parts.append((sphere(p, (0, 1.54, 0.40), 0.085), GOLD))
    parts.append((sphere(p, (0, 1.90, 0.40), 0.055), GOLD))
    return parts


def justice(p):
    """Lady Justice in pale marble: blindfolded, scales raised, sword lowered."""
    q = p.copy()
    ang = np.arctan2(q[:, 2], q[:, 0])
    t = np.clip((p[:, 1] - 0.36) / 0.88, 0, 1)
    folds = 0.022 * np.sin(11 * ang + 2.5 * p[:, 1]) * (1 - t)
    radius = 0.34 - 0.20 * t + folds
    robe = np.maximum(np.sqrt(p[:, 0] ** 2 + p[:, 2] ** 2) - radius, np.abs(p[:, 1] - 0.80) - 0.44) * 0.75
    parts = [
        (cylinder(p, (0, 0, 0), (0, 0.14, 0), 0.50, 0.03), INK),
        (cylinder(p, (0, 0.14, 0), (0, 0.36, 0), 0.40, 0.03), MARBLE_SHADE),
        (torus_y(p, (0, 0.36, 0), 0.39, 0.022), GOLD),
        (robe, MARBLE),
        (capsule(p, (0, 1.16, 0), (0, 1.42, 0), 0.15, 0.17), MARBLE),
        (torus_y(p, (0, 1.20, 0), 0.155, 0.028), GOLD),
        (capsule(p, (0, 1.50, 0), (0, 1.60, 0), 0.055), MARBLE),
        (sphere(p, (0, 1.72, 0.01), 0.14), MARBLE),
        (sphere(p, (0, 1.80, -0.10), 0.10), MARBLE_SHADE),
        (cylinder(p, (0, 1.715, 0.01), (0, 1.765, 0.01), 0.146, 0.008), GOLD),
        # raised arm
        (capsule(p, (-0.15, 1.42, 0), (-0.42, 1.52, 0.04), 0.062, 0.05), MARBLE),
        (capsule(p, (-0.42, 1.52, 0.04), (-0.56, 1.82, 0.08), 0.05, 0.038), MARBLE),
        (sphere(p, (-0.565, 1.85, 0.08), 0.048), MARBLE),
        (capsule(p, (-0.86, 1.82, 0.08), (-0.27, 1.82, 0.08), 0.017), GOLD),
        # lowered arm and sword
        (capsule(p, (0.15, 1.42, 0), (0.36, 1.18, 0.10), 0.062, 0.048), MARBLE),
        (capsule(p, (0.36, 1.18, 0.10), (0.44, 1.02, 0.22), 0.048, 0.038), MARBLE),
        (box(p, (0.46, 0.68, 0.23), (0.030, 0.32, 0.012), 0.008), GOLD),
        (box(p, (0.46, 1.00, 0.23), (0.12, 0.018, 0.022), 0.008), GOLD_DARK),
        (capsule(p, (0.46, 1.00, 0.23), (0.45, 1.09, 0.23), 0.022), GOLD_DARK),
    ]
    for x in (-0.86, -0.27):
        for dx in (-0.12, 0.12):
            parts.append((capsule(p, (x, 1.82, 0.08), (x + dx, 1.46, 0.08), 0.007), GOLD_DARK))
        parts.append((bowl(p, (x, 1.57, 0.08), 0.15, 0.012), GOLD))
    return parts


def scroll(p):
    """An open parchment with rolled ends and a gold seal, lying slightly raised."""
    q = p.copy()
    q[:, 1] = p[:, 1] - 0.16 - 0.34 * (0.62 - p[:, 2]) - 0.025 * np.sin(p[:, 0] * 4.0)
    sheet = box(q, (0, 0, 0), (0.72, 0.012, 0.60), 0.006) * 0.85
    parts = [(sheet, PARCHMENT)]
    for i, z in enumerate((-0.42, -0.30, -0.18, -0.06, 0.06, 0.18)):
        w = (0.34, 0.54, 0.56, 0.50, 0.55, 0.30)[i]
        parts.append((box(q, (0 if i == 0 else -0.56 + w, 0.014, z), (w, 0.004, 0.018 if i == 0 else 0.010)) * 0.85, INKLINE))
    parts.append((cylinder(q, (0.36, 0.0, 0.36), (0.36, 0.05, 0.36), 0.13, 0.02), GOLD))
    parts.append((torus_y(q, (0.36, 0.055, 0.36), 0.08, 0.014), GOLD_DARK))
    for z, y in ((-0.62, 0.60), (0.62, 0.17)):
        parts.append((cylinder(p, (-0.76, y, z), (0.76, y, z), 0.10, 0.02), PARCHMENT))
        for s in (-1, 1):
            parts.append((cylinder(p, (s * 0.76, y, z), (s * 0.86, y, z), 0.065, 0.02), GOLD))
            parts.append((sphere(p, (s * 0.90, y, z), 0.075), GOLD))
    return parts


def deskgavel(p):
    """The gavel and its block resting on a corner of the judge's desk."""
    q = p - np.array((0, 0.42, 0), F)
    parts = [
        (box(p, (0, 0.36, 0), (1.32, 0.065, 0.78), 0.03), WOOD),
        (box(p, (0, 0.285, 0), (1.34, 0.018, 0.80), 0.008), GOLD_DARK),
        (box(p, (0, 0.13, -0.05), (1.20, 0.15, 0.66), 0.02), WOOD_DARK),
        (box(p, (-0.55, 0.13, 0.61), (0.42, 0.10, 0.02), 0.01), WOOD),
        (box(p, (0.55, 0.13, 0.61), (0.42, 0.10, 0.02), 0.01), WOOD),
        (sphere(p, (-0.55, 0.13, 0.65), 0.035), GOLD),
        (sphere(p, (0.55, 0.13, 0.65), 0.035), GOLD),
    ]
    return parts + [(d, m) for d, m in gavel(q)]


def quill(p):
    """A glass inkwell with a feather quill."""
    parts = [
        (box(p, (0, 0.05, 0), (0.70, 0.05, 0.45), 0.02), WOOD_DARK),
        (cylinder(p, (-0.16, 0.10, 0), (-0.16, 0.44, 0), 0.30, 0.12), GLASS),
        (torus_y(p, (-0.16, 0.46, 0), 0.13, 0.045), GOLD),
        (cylinder(p, (-0.16, 0.44, 0), (-0.16, 0.52, 0), 0.10, 0.02), INK),
        (capsule(p, (0.14, 0.11, 0.30), (0.62, 0.11, 0.10), 0.022), GOLD),
    ]
    a, b = np.array((-0.16, 0.50, 0), F), np.array((0.58, 1.72, -0.10), F)
    axis = (b - a) / np.linalg.norm(b - a)
    side = np.array((axis[1], -axis[0], 0), F)
    side /= np.linalg.norm(side)
    rel = p - a
    u = rel @ axis / np.linalg.norm(b - a)
    v = rel @ side
    w = np.abs(rel @ np.cross(axis, side).astype(F))
    half = 0.23 * np.clip(np.sin(np.clip((u - 0.22) / 0.80, 0, 1) * math.pi), 0, 1) ** 0.7 + 0.004
    barbs = 0.018 * np.abs(np.sin((u * 26) + np.abs(v) * 18))
    vane = np.maximum(np.maximum(np.abs(v) - half + barbs, w - 0.012), np.maximum(0.22 - u, u - 1.02) * 1.4) * 0.6
    parts.append((vane, FEATHER))
    parts.append((capsule(p, a, b, 0.022, 0.006), GOLD_DARK))
    return parts


def lamp(p):
    """A brass library lamp throwing warm light."""
    q = p - np.array((0, 1.30, 0), F)
    shade = np.sqrt(q[:, 1] ** 2 + q[:, 2] ** 2) - 0.30
    shade = np.maximum(np.maximum(shade, np.abs(q[:, 0]) - 0.62), -q[:, 1])
    shade = np.maximum(shade, -(np.sqrt(q[:, 1] ** 2 + q[:, 2] ** 2) - 0.25))
    return [
        (cylinder(p, (0, 0, 0), (0, 0.09, 0), 0.46, 0.04), GOLD_DARK),
        (cylinder(p, (0, 0.09, 0), (0, 0.16, 0), 0.30, 0.03), GOLD),
        (capsule(p, (0, 0.14, -0.04), (0, 1.02, -0.20), 0.055), GOLD),
        (capsule(p, (0, 1.02, -0.20), (0, 1.50, -0.04), 0.045), GOLD),
        (sphere(p, (0, 1.02, -0.20), 0.085), GOLD),
        (shade * 0.9, INDIGO),
        (capsule(p, (-0.62, 1.30, 0.28), (0.62, 1.30, 0.28), 0.028), GOLD),
        (capsule(p, (-0.46, 1.33, 0.02), (0.46, 1.33, 0.02), 0.10), GLOW),
        (capsule(p, (0.34, 1.26, 0.08), (0.34, 0.80, 0.10), 0.008), GOLD_DARK),
        (sphere(p, (0.34, 0.77, 0.10), 0.035), GOLD),
    ]


def files(p):
    """A bundle of case papers tied with ribbon and sealed."""
    parts = []
    for i, (w, d, dx, dz, m) in enumerate(((0.86, 0.60, 0.0, 0.0, INDIGO), (0.82, 0.57, 0.04, -0.02, PARCHMENT), (0.80, 0.58, -0.05, 0.02, PAGES), (0.78, 0.55, 0.03, 0.0, PARCHMENT), (0.80, 0.56, -0.02, -0.01, PLUM))):
        parts.append((box(p, (dx, 0.07 + i * 0.125, dz), (w, 0.058, d), 0.012), m))
    parts.append((box(p, (-0.22, 0.32, 0), (0.055, 0.325, 0.625), 0.01), RIBBON))
    parts.append((box(p, (0, 0.32, 0.06), (0.885, 0.325, 0.045), 0.01), RIBBON))
    for s_ in (-1, 1):
        parts.append((torus_y(p, (-0.22 + s_ * 0.13, 0.66, 0.06), 0.11, 0.030), RIBBON))
    parts.append((cylinder(p, (0.34, 0.63, -0.12), (0.34, 0.69, -0.12), 0.16, 0.025), GOLD))
    parts.append((torus_y(p, (0.34, 0.695, -0.12), 0.095, 0.016), GOLD_DARK))
    return parts


# ------------------------------------------------------------------ wide backdrops (drawn faintly behind the road)


def courtroom(p):
    """A tall arched window over the judge's bench, with the bar rail in front."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]

    def arch(cx, half, spring, grow=0.0):
        r = np.sqrt((x - cx) ** 2 + np.maximum(y - spring, 0) ** 2) - (half + grow)
        return np.maximum(r, -y + 0.9 - grow)

    wall = z + 1.0
    holes = np.minimum(np.minimum(arch(0, 0.85, 3.0), arch(-2.35, 0.48, 2.5)), arch(2.35, 0.48, 2.5))
    wall = np.maximum(wall, -holes)
    parts = [(wall, MARBLE_SHADE), (z + 1.45, GLOW), (y, WOOD_DARK)]
    for cx, half, spring in ((0, 0.85, 3.0), (-2.35, 0.48, 2.5), (2.35, 0.48, 2.5)):
        frame = np.maximum(np.maximum(arch(cx, half, spring, 0.12), -arch(cx, half, spring)), np.abs(z + 0.96) - 0.09)
        bars = np.minimum(np.abs(x - cx) - 0.025, np.abs(np.mod(y + 0.2, 0.62) - 0.31) - 0.022)
        parts.append((frame, MARBLE))
        parts.append((np.maximum(np.maximum(bars, arch(cx, half, spring)), np.abs(z + 1.0) - 0.04), INK))
    parts += [
        (box(p, (0, 0.62, -0.35), (1.55, 0.62, 0.30), 0.03), WOOD),
        (box(p, (0, 1.27, -0.33), (1.68, 0.05, 0.38), 0.02), WOOD_DARK),
        (box(p, (0, 1.75, -0.75), (0.42, 0.55, 0.08), 0.20), WOOD_DARK),
        (sphere(p, (0, 0.68, -0.02), 0.20), GOLD_DARK),
    ]
    for cx in (-1.05, -0.5, 0.5, 1.05):
        parts.append((box(p, (cx, 0.62, -0.05), (0.20, 0.40, 0.025), 0.02), WOOD_DARK))
    rail = np.maximum(np.sqrt((np.mod(x + 0.15, 0.30) - 0.15) ** 2 + (z - 0.75) ** 2) - (0.035 + 0.025 * np.sin(np.clip((y - 0.05) / 0.55, 0, 1) * math.pi)), np.maximum(y - 0.62, np.abs(np.abs(x) - 2.15) - 1.25))
    parts.append((rail * 0.7, WOOD))
    for s_ in (-1, 1):
        parts.append((box(p, (s_ * 2.15, 0.67, 0.75), (1.30, 0.055, 0.09), 0.02), WOOD))
    return parts


def library(p):
    """A law library wall: shelves of books of different sizes, with a rolling ladder."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    bw, sh = 0.17, 0.82
    col, row = np.floor(x / bw), np.clip(np.floor(y / sh), 0, 3)
    rnd = np.mod(np.sin(col * 12.9898 + row * 78.233) * 43758.5453, 1.0)
    height = 0.46 + 0.24 * rnd
    lx = x - (col + 0.5) * bw
    ly = y - (row * sh + 0.07 + height / 2)
    book = np.maximum(np.maximum(np.abs(lx) - bw * (0.36 + 0.09 * np.mod(rnd * 7, 1.0)), np.abs(ly) - height / 2), np.abs(z + 0.12 - 0.07 * np.mod(rnd * 13, 1.0)) - 0.16)
    book = np.where(np.mod(rnd * 31, 1.0) < 0.08, 0.06, book)  # a few gaps
    book = np.maximum(book, np.maximum(np.abs(x) - 2.55, y - 3.25)) * 0.55
    group = np.mod(col * 3 + row * 5 + np.floor(rnd * 4), 3)
    parts = [(np.where(group == i, book, 9.0), m) for i, m in enumerate((INDIGO, WOOD, PLUM))]
    band = np.maximum(book, np.abs(np.abs(ly) - height * 0.30) - 0.018)
    parts.append((band - 0.004, GOLD))
    parts.append((box(p, (0, 1.65, -0.42), (2.72, 1.68, 0.06), 0.01), WOOD_DARK))
    for i in range(5):
        parts.append((box(p, (0, i * sh + 0.035, -0.14), (2.66, 0.040, 0.28), 0.008), WOOD))
    for cx in (-2.66, -0.89, 0.89, 2.66):
        parts.append((box(p, (cx, 1.66, -0.10), (0.075, 1.68, 0.32), 0.015), WOOD))
    parts.append((box(p, (0, 3.42, -0.08), (2.84, 0.13, 0.38), 0.03), WOOD))
    for i, m in ((0, GOLD), (1, WOOD_DARK)):
        parts.append((box(p, (0, 3.57 + i * 0.09, -0.08), (2.90 - i * 0.4, 0.035, 0.40), 0.015), m))
    for s_ in (1.30, 1.90):
        parts.append((capsule(p, (s_, 0.0, 0.95), (s_ - 0.28, 3.05, 0.22), 0.040), GOLD_DARK))
    for i in range(1, 9):
        t = i / 9.6
        parts.append((capsule(p, (1.30 - 0.28 * t, 3.05 * t, 0.95 - 0.73 * t), (1.90 - 0.28 * t, 3.05 * t, 0.95 - 0.73 * t), 0.022), GOLD_DARK))
    return parts


def dome(p):
    """The crown of a court building: a ribbed dome on a windowed drum."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ang = np.arctan2(z, x)
    rho = np.sqrt(x * x + z * z)
    cap = np.sqrt(rho ** 2 + ((y - 1.75) / 1.05) ** 2 + 0.0) - (1.30 + 0.022 * np.maximum(np.cos(20 * ang), 0) ** 6)
    cap = np.maximum(cap, 1.75 - y) * 0.8
    drum = np.maximum(rho - 1.34, np.abs(y - 1.38) - 0.36)
    niche = np.maximum(np.maximum(np.abs(np.mod(ang + math.pi / 16, math.pi / 8) - math.pi / 16) * rho - 0.11, np.sqrt((np.abs(np.mod(ang + math.pi / 16, math.pi / 8) - math.pi / 16) * rho) ** 2 + np.maximum(y - 1.50, 0) ** 2) - 0.11), np.maximum(1.14 - y, 1.22 - rho))
    parts = [
        (cap, MARBLE),
        (np.maximum(drum, -niche) * 0.8, MARBLE),
        (np.maximum(rho - 1.25, np.abs(y - 1.35) - 0.27), GLOW),
        (cylinder(p, (0, 1.70, 0), (0, 1.80, 0), 1.44, 0.02), GOLD),
        (cylinder(p, (0, 0.92, 0), (0, 1.03, 0), 1.52, 0.02), MARBLE_SHADE),
        (box(p, (0, 0.72, 0), (2.05, 0.20, 1.55), 0.02), MARBLE),
        (box(p, (0, 0.48, 0), (2.30, 0.06, 1.70), 0.02), MARBLE_SHADE),
        (cylinder(p, (0, 3.08, 0), (0, 3.36, 0), 0.24, 0.02), MARBLE),
        (sphere(p, (0, 3.42, 0), 0.22), GOLD),
        (capsule(p, (0, 3.55, 0), (0, 3.95, 0), 0.035, 0.008), GOLD),
    ]
    for s_ in (-1, 1):
        parts.append((cylinder(p, (s_ * 1.72, 0.92, 0.95), (s_ * 1.72, 1.34, 0.95), 0.26, 0.02), MARBLE))
        parts.append((np.maximum(sphere(p, (s_ * 1.72, 1.34, 0.95), 0.29), 1.34 - y), MARBLE_SHADE))
        parts.append((sphere(p, (s_ * 1.72, 1.66, 0.95), 0.06), GOLD))
    steps = [(box(p, (0, 0.32 - i * 0.11, 0), (2.45 + i * 0.16, 0.055, 1.80 + i * 0.14), 0.01), MARBLE) for i in range(3)]
    return parts + steps


# Objects: name: (scene, yaw, pitch in degrees, look-at height, half-width of the view)
SCENES = {
    'deskgavel': (deskgavel, 20, 30, 0.55, 1.62),
    'books': (books, 27, 25, 0.48, 1.25),
    'courthouse': (courthouse, 24, 17, 0.92, 1.48),
    'justice': (justice, 16, 10, 1.00, 1.14),
    'scroll': (scroll, 20, 40, 0.33, 1.14),
    'quill': (quill, 12, 20, 0.88, 1.10),
    'lamp': (lamp, 28, 14, 0.80, 1.05),
    'files': (files, 26, 32, 0.38, 1.16),
}

# Backdrops, seen in perspective: name: (scene, eye, look at, half-width of the view at the target)
BACKDROPS = {
    'courtroom': (courtroom, (1.1, 2.3, 7.5), (0, 1.85, -0.4), 3.3),
    'library': (library, (-2.3, 2.1, 7.2), (0, 1.80, 0), 3.0),
    'dome': (dome, (1.9, 1.0, 9.0), (0, 1.90, 0), 2.9),
}

# ------------------------------------------------------------------ renderer


def evaluate(scene, p):
    parts = scene(p)
    d = np.stack([x[0] for x in parts])
    return d, parts


def dist(scene, p):
    d = None
    for part, _ in scene(p):
        d = part if d is None else np.minimum(d, part)
    return d


def march(scene, o, d, steps=150, far=12.0):
    t = np.zeros(len(o), F)
    hit = np.zeros(len(o), bool)
    live = np.arange(len(o))
    for _ in range(steps):
        if not len(live):
            break
        s = dist(scene, o[live] + (d[live] if d.ndim == 2 else d) * t[live, None])
        near = s < 0.0015
        hit[live[near]] = True
        t[live] += np.maximum(s, 0.0008)
        live = live[~near & (t[live] < far)]
    return t, hit


def soft_shadow(scene, o, light):
    res = np.ones(len(o), F)
    t = np.full(len(o), 0.02, F)
    live = np.arange(len(o))
    for _ in range(48):
        if not len(live):
            break
        s = dist(scene, o[live] + light * t[live, None])
        res[live] = np.minimum(res[live], np.clip(9 * s / t[live], 0, 1))
        t[live] += np.clip(s, 0.015, 0.2)
        live = live[(res[live] > 0.01) & (t[live] < 4.0)]
    return res


def title_texture(text):
    img = Image.new('L', (1024, 128), 0)
    d = ImageDraw.Draw(img)
    path = os.path.join(ROOT, 'assets', 'fonts', 'PlusJakartaSans-800.ttf')
    size = 84
    while size > 20:
        font = ImageFont.truetype(path, size)
        if d.textlength(text, font=font) <= 980:
            break
        size -= 2
    d.text((512, 64), text, font=font, fill=255, anchor='mm')
    return np.asarray(img, F) / 255


def surface(name, p, mat_colour, kind):
    c = np.tile(np.array(mat_colour, F), (len(p), 1))
    if kind == 'marble':
        vein = np.clip(1 - np.abs(noise(p, 4.0) + 0.3 * noise(p, 11.0)) * 5, 0, 1)
        c *= (1 - 0.16 * vein + 0.03 * noise(p, 23.0))[:, None]
    elif kind == 'wood':
        rings = np.sin((p[:, 0] * 0.7 + p[:, 2] * 1.3 + p[:, 1] * 2.2) * 26 + 5 * noise(p, 3.0))
        c *= (1 + 0.20 * rings + 0.08 * noise(p, 31.0))[:, None]
    elif kind == 'leather':
        c *= (1 + 0.07 * noise(p, 55.0) * noise(p, 23.0) + 0.05 * noise(p, 6.0))[:, None]
    elif kind == 'pages':
        c *= (1 - 0.13 * (np.sin(p[:, 1] * 420) > 0.2))[:, None]
    elif kind == 'parchment':
        c *= (1 + 0.07 * noise(p, 5.0) + 0.03 * noise(p, 37.0))[:, None]
    return c


def render(name):
    scene, yaw, pitch, look, half = SCENES[name]
    n = SIZE * SS
    ya, pi = math.radians(yaw), math.radians(pitch)
    back = np.array((math.sin(ya) * math.cos(pi), math.sin(pi), math.cos(ya) * math.cos(pi)), F)
    right = np.array((math.cos(ya), 0, -math.sin(ya)), F)
    up = np.cross(back, right).astype(F)
    xs = ((np.arange(n, dtype=F) + 0.5) / n * 2 - 1) * half
    gx, gy = np.meshgrid(xs, -xs)
    origin = np.array((0, look, 0), F) + back * 5 + gx.reshape(-1, 1) * right + gy.reshape(-1, 1) * up
    origin = origin.astype(F)
    ray = (-back).astype(F)
    t, hit = march(scene, origin, ray)

    light = np.array((-0.55, 0.78, 0.50), F)
    light /= np.linalg.norm(light)
    rgb = np.zeros((n * n, 3), F)
    alpha = np.zeros(n * n, F)

    idx = np.nonzero(hit)[0]
    p = origin[idx] + ray * t[idx, None]
    e = 0.002
    normal = np.zeros_like(p)
    for k in ((1, -1, -1), (-1, -1, 1), (-1, 1, -1), (1, 1, 1)):
        k = np.array(k, F)
        normal += k * dist(scene, p + k * e)[:, None]
    normal /= length(normal)[:, None] + 1e-6

    d, parts = evaluate(scene, p)
    which = np.argmin(d, axis=0)
    base = np.zeros((len(p), 3), F)
    spec, gloss, metal = np.zeros(len(p), F), np.ones(len(p), F), np.zeros(len(p), F)
    for i, (_, m) in enumerate(parts):
        sel = which == i
        if not sel.any():
            continue
        base[sel] = surface(name, p[sel], m[0], m[4])
        spec[sel], gloss[sel], metal[sel] = m[1], m[2], m[3]

    if name == 'books':  # gilt titles on the spines
        for (y, h, w, bd, dx, _), text in zip(BOOKS, TITLES):
            if not text:
                continue
            tex = title_texture(text)
            u = (p[:, 0] - (dx - w * 0.76)) / (w * 1.52)
            v = (y + h * 0.82 - p[:, 1]) / (h * 0.64)
            sel = (u >= 0) & (u < 1) & (v >= 0) & (v < 1) & (p[:, 2] > bd - 0.01)
            ink = tex[(v[sel] * 127).astype(int), (u[sel] * 1023).astype(int)][:, None]
            where = np.nonzero(sel)[0]
            base[where] = base[where] * (1 - ink) + np.array((0.98, 0.83, 0.48), F) * ink
            metal[where] = np.maximum(metal[where], ink[:, 0] * 0.5)

    shade = soft_shadow(scene, p + normal * 0.006, light)
    ao = np.ones(len(p), F)
    for i, h in enumerate((0.03, 0.08, 0.16)):
        ao -= np.clip(h - dist(scene, p + normal * h), 0, h) / h * (0.22 - i * 0.05)

    lam = np.clip(normal @ light, 0, 1) * (0.25 + 0.75 * shade)
    sky = 0.5 + 0.5 * normal[:, 1]
    fill = np.array((0.34, 0.30, 0.52), F) + sky[:, None] * np.array((0.20, 0.20, 0.26), F)
    col = base * (fill * ao[:, None] + lam[:, None] * np.array((0.92, 0.85, 0.74), F))
    halfway = light - ray
    halfway /= np.linalg.norm(halfway)
    s = (np.clip(normal @ halfway, 0, 1) ** gloss * spec * (0.3 + 0.7 * shade))[:, None]
    tint = 1 - metal[:, None] + metal[:, None] * base
    col += s * tint * np.array((1.0, 0.95, 0.85), F)
    # Metals mirror a soft studio: bright above, a warm band at the horizon, dim below.
    refl = ray - 2 * (normal @ ray)[:, None] * normal
    env = 0.25 + 0.55 * np.clip(refl[:, 1], 0, 1) + 0.55 * np.exp(-((refl[:, 1] - 0.12) * 6) ** 2) + 0.35 * np.clip(-refl[:, 0], 0, 1) ** 3
    col += metal[:, None] * base * (env - 0.45)[:, None] * 0.75
    rim = np.clip(1 + normal @ ray, 0, 1) ** 3
    col += rim[:, None] * np.array((0.22, 0.18, 0.42), F) * ao[:, None]
    glow = np.array([m[4] == 'glow' for _, m in parts])[which]
    col[glow] = base[glow]
    rgb[idx] = np.clip(col, 0, 1)
    alpha[idx] = 1

    # Contact shadow on the invisible floor.
    miss = np.nonzero(~hit)[0]
    if ray[1] < -1e-3:
        tf = -origin[miss, 1] / ray[1]
        floor = origin[miss] + ray * tf[:, None]
        near = (tf > 0) & (np.abs(floor[:, 0]) < 2.6) & (np.abs(floor[:, 2]) < 2.2)
        miss, floor = miss[near], floor[near]
        sh = soft_shadow(scene, floor + np.array((0, 0.004, 0), F), light)
        d0 = dist(scene, floor + np.array((0, 0.05, 0), F))
        a = np.clip((1 - sh) * 0.22 * np.exp(-np.clip(d0, 0, None) * 1.4) + np.exp(-np.clip(d0, 0, None) * 9) * 0.34, 0, 0.5)
        rgb[miss] = np.array((0.12, 0.09, 0.30), F)
        alpha[miss] = a

    # Premultiplied downsample, so edges stay clean on any background.
    pm = (rgb * alpha[:, None]).reshape(SIZE, SS, SIZE, SS, 3).mean(axis=(1, 3))
    a = alpha.reshape(SIZE, SS, SIZE, SS).mean(axis=(1, 3))
    # Never let the floor shadow end on a hard picture edge.
    edge = np.minimum.outer(np.minimum(np.arange(SIZE), np.arange(SIZE)[::-1]), np.minimum(np.arange(SIZE), np.arange(SIZE)[::-1]))
    fade = np.clip(edge / 14, 0, 1)
    pm, a = pm * fade[..., None], a * fade
    out = np.dstack([pm / np.maximum(a, 1e-5)[..., None], a])
    img = Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), 'RGBA')
    img = img.crop(img.point(lambda v: 255 if v > 3 else 0).getbbox())
    os.makedirs(OUT, exist_ok=True)
    img.save(os.path.join(OUT, name + '.webp'), quality=88, method=6)
    return name, img.size


def render_backdrop(name):
    """A wide scene in the theme's indigo (deep to lavender) with champagne light, fading out at every edge."""
    scene, eye, target, half = BACKDROPS[name]
    w, h = 600, 520
    eye, target = np.array(eye, F), np.array(target, F)
    fwd = target - eye
    reach = float(np.linalg.norm(fwd))
    fwd /= reach
    right = np.cross(fwd, np.array((0, 1, 0), F))
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    gx, gy = np.meshgrid((np.arange(w) + 0.5) / w * 2 - 1, (1 - (np.arange(h) + 0.5) / h * 2) * h / w)
    rays = fwd * reach + gx.reshape(-1, 1) * half * right + gy.reshape(-1, 1) * half * up
    rays = (rays / length(rays)[:, None]).astype(F)
    origin = np.tile(eye, (w * h, 1))
    t, hit = march(scene, origin, rays, steps=220, far=22.0)

    idx = np.nonzero(hit)[0]
    p = origin[idx] + rays[idx] * t[idx, None]
    normal = np.zeros_like(p)
    for k in ((1, -1, -1), (-1, -1, 1), (-1, 1, -1), (1, 1, 1)):
        k = np.array(k, F)
        normal += k * dist(scene, p + k * 0.003)[:, None]
    normal /= length(normal)[:, None] + 1e-6
    d, parts = evaluate(scene, p)
    which = np.argmin(d, axis=0)
    tone = np.array([float(np.dot(m[0], (0.30, 0.55, 0.15))) for _, m in parts], F)[which]
    glow = np.array([m[4] == 'glow' for _, m in parts])[which]
    gold = np.array([m in (GOLD, GOLD_DARK) for _, m in parts])[which]

    light = np.array((-0.45, 0.70, 0.55), F)
    light /= np.linalg.norm(light)
    shade = soft_shadow(scene, p + normal * 0.01, light)
    ao = np.ones(len(p), F)
    for i, step in enumerate((0.05, 0.14, 0.30)):
        ao -= np.clip(step - dist(scene, p + normal * step), 0, step) / step * (0.24 - i * 0.05)
    lum = (0.30 + 0.45 * tone) * (0.55 + 0.45 * ao) + 0.45 * np.clip(normal @ light, 0, 1) * (0.2 + 0.8 * shade)
    lum = np.clip(lum, 0, 1)[:, None]
    deep, pale = np.array((0.23, 0.16, 0.55), F), np.array((0.80, 0.76, 0.96), F)
    col = deep + (pale - deep) * lum
    champagne = np.array((1.0, 0.82, 0.45), F)
    col = np.where(gold[:, None], col * 0.35 + champagne * 0.65 * (0.55 + 0.6 * lum), col)
    col[glow] = champagne + (1 - champagne) * np.clip((p[glow, 1:2] - 1.0) / 3.0, 0, 1) * 0.6
    # Aerial perspective: what is farther away is paler.
    far = np.clip((t[idx] - reach) / 4.0, 0, 1)[:, None]
    col = col + (pale - col) * far * 0.45

    rgb = np.zeros((w * h, 3), F)
    alpha = np.zeros(w * h, F)
    rgb[idx] = np.clip(col, 0, 1)
    alpha[idx] = 1
    u = (np.arange(w) + 0.5) / w * 2 - 1
    v = (np.arange(h) + 0.5) / h * 2 - 1
    soft = lambda a: np.clip((1 - np.abs(a)) / 0.30, 0, 1) ** 1.4
    alpha *= np.outer(soft(v), soft(u)).reshape(-1)
    out = np.dstack([rgb.reshape(h, w, 3), alpha.reshape(h, w)])
    img = Image.fromarray((out * 255 + 0.5).astype(np.uint8), 'RGBA')
    img = img.crop(img.point(lambda a: 255 if a > 3 else 0).split()[3].getbbox())
    os.makedirs(OUT, exist_ok=True)
    img.save(os.path.join(OUT, name + '.webp'), quality=82, method=6)
    return name, img.size


def render_any(name):
    return render_backdrop(name) if name in BACKDROPS else render(name)


if __name__ == '__main__':
    names = sys.argv[1:] or [*SCENES, *BACKDROPS]
    with Pool(min(len(names), os.cpu_count() or 1)) as pool:
        for result in pool.imap_unordered(render_any, names):
            print(*result, flush=True)
