#!/usr/bin/env python3
"""Draws the pine branch texture used on the Woodland Outpost's conifer branch cards
(Phase 23, conifer.gd). Original work, made for Iron Line (no third-party source).

    python3 tools/env/make_pine_branch.py

A branch seen from above, running left (where it meets the trunk) to right (its tip):
a woody twig with side twigs, covered in short needles in varied greens; transparent
around it (alpha-tested in the game). Drawn at 2x and scaled down for smooth edges.
Writes game/textures/env_hq/pine_branch_albedo.png (1024 x 512, Windows) and
game/textures/env/pine_branch_albedo.png (512 x 256, browser). Needs Pillow.
"""
import math, os, random
from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
W, H = 2048, 1024


def needle_colour(rng: random.Random, t: float) -> tuple:
    # Darker near the twig and the base, fresher at the tips.
    g = rng.uniform(70, 118) * (0.72 + 0.4 * t)
    r = g * rng.uniform(0.42, 0.55)
    b = g * rng.uniform(0.3, 0.42)
    return (int(r), int(min(g, 160)), int(b), 255)


def draw_twig(d: ImageDraw.ImageDraw, rng: random.Random, x0, y0, x1, y1, width, needle_len, density):
    d.line([(x0, y0), (x1, y1)], fill=(58, 44, 30, 255), width=int(width))
    length = math.hypot(x1 - x0, y1 - y0)
    ang = math.atan2(y1 - y0, x1 - x0)
    n = int(length / 6 * density)
    for i in range(n):
        t = rng.random()
        px, py = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
        for side in (-1, 1):
            a = ang + side * rng.uniform(0.45, 1.05) + rng.uniform(-0.12, 0.12)
            L = needle_len * rng.uniform(0.6, 1.05) * (1.0 - 0.45 * t)
            ex, ey = px + math.cos(a) * L, py + math.sin(a) * L
            d.line([(px, py), (ex, ey)], fill=needle_colour(rng, t), width=rng.choice([3, 4, 4, 5]))


def main() -> None:
    rng = random.Random(23017)
    img = Image.new("RGBA", (W, H), (40, 62, 30, 0))
    d = ImageDraw.Draw(img)
    cy = H * 0.5
    # Side twigs first (under the main twig).
    for i in range(16):
        t = 0.06 + i * 0.056
        x = W * (0.03 + 0.9 * t)
        side = -1 if i % 2 else 1
        L = H * 0.42 * (1.0 - 0.6 * t) * rng.uniform(0.85, 1.1)
        a = side * rng.uniform(0.5, 0.85)
        ex, ey = x + math.cos(a) * L, cy + math.sin(a) * L
        draw_twig(d, rng, x, cy, ex, ey, 7, 95 * (1.0 - 0.35 * t), 1.6)
    draw_twig(d, rng, W * 0.0, cy, W * 0.97, cy + rng.uniform(-20, 20), 16, 120, 2.2)
    for folder, size in [("env_hq", (1024, 512)), ("env", (512, 256))]:
        out = os.path.join(ROOT, "game", "textures", folder, "pine_branch_albedo.png")
        img.resize(size, Image.LANCZOS).save(out)
        print(os.path.relpath(out, ROOT))


if __name__ == "__main__":
    main()
