"""Archive tool for the original onboarding day series: one alpine landscape, six times of day.

Procedural, layered and softened with a paint filter so it reads as an illustration rather than a vector diagram.
Usage: python3 Tools/paint_onboarding_day.py <outdir> [name ...]. The shipped onboarding uses a photo series.
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

W, H = 1024, 1536
RNG = np.random.default_rng(7)  # one landscape for the whole series


def hexc(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)


def lerp(a, b, t):
    return a + (b - a) * t


def smooth(t):
    return t * t * (3 - 2 * t)


def noise1d(n, scale, seed, octaves=5):
    """Fractal value noise over n samples."""
    rng = np.random.default_rng(seed)
    out = np.zeros(n, dtype=np.float32)
    amp, freq, total = 1.0, 1.0, 0.0
    x = np.arange(n, dtype=np.float32) / scale
    for _ in range(octaves):
        pts = rng.random(int(n / scale * freq) + 3).astype(np.float32)
        xi = x * freq
        i0 = np.floor(xi).astype(int)
        f = smooth(xi - i0)
        out += amp * lerp(pts[i0], pts[i0 + 1], f)
        total += amp
        amp *= 0.5
        freq *= 2.0
    return out / total


def noise2d(h, w, cell, seed, octaves=4):
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w), dtype=np.float32)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        c = max(2, int(cell / (2 ** o)))
        gh, gw = h // c + 2, w // c + 2
        grid = rng.random((gh, gw)).astype(np.float32)
        img = Image.fromarray((grid * 255).astype(np.uint8)).resize((gw * c, gh * c), Image.BICUBIC)
        out += amp * (np.asarray(img, dtype=np.float32)[:h, :w] / 255.0)
        total += amp
        amp *= 0.5
    return out / total


YY, XX = np.mgrid[0:H, 0:W].astype(np.float32)

# ---- The fixed landscape -------------------------------------------------------------------------------------

PEAK_X, PEAK_Y = 640, 560
xs = np.arange(W, dtype=np.float32)


def peak(cx, cy, steep):
    return cy + (np.abs(xs - cx) / steep) ** 1.12


# The main mountain: a summit with two lower shoulders, roughened along the crest.
main_ridge = np.minimum.reduce([peak(PEAK_X, PEAK_Y, 1.5), peak(455, 735, 1.25), peak(860, 705, 1.35)])
main_ridge = main_ridge + (noise1d(W, 40, 11) - 0.5) * 44 + (noise1d(W, 9, 12) - 0.5) * 10
main_ridge = np.minimum(main_ridge, 950)
far_ridge = np.minimum(700 + (noise1d(W, 120, 21) - 0.5) * 120, peak(140, 630, 1.4) + 30)
far_ridge = np.minimum(far_ridge, peak(990, 655, 1.3) + 20) + (noise1d(W, 12, 22) - 0.5) * 10
mid_ridge = 880 + (noise1d(W, 110, 31) - 0.5) * 70
FOREST_Y = 958
forest_ridge = FOREST_Y + (noise1d(W, 50, 41) - 0.5) * 16
LAKE_TOP, LAKE_BOTTOM, LAKE_LEFT = 978, 1052, 250
meadow_top = 1050 + (noise1d(W, 150, 51) - 0.5) * 30 + np.clip((LAKE_LEFT - xs) / 6, 0, 40) * 0

# The path: from the bottom centre through the meadow, round the left end of the lake, up the hills and in
# switchbacks up the left shoulder to the summit.
PATH = [(520, 1570), (420, 1420), (560, 1290), (430, 1170), (230, 1080), (160, 1010), (210, 930),
        (360, 905), (430, 862), (400, 820), (480, 790), (520, 745), (575, 700), (560, 650), (610, 610),
        (PEAK_X, PEAK_Y + 8)]


def bezier_chain(points, steps=400):
    pts = np.array(points, dtype=np.float32)
    out = []
    for i in range(len(pts) - 1):
        p0 = pts[max(i - 1, 0)]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[min(i + 2, len(pts) - 1)]
        for t in np.linspace(0, 1, steps // (len(pts) - 1), endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(pts[-1])
    return np.array(out)


PATH_PTS = bezier_chain(PATH)


def path_point(t):
    i = min(len(PATH_PTS) - 1, max(0, int(t * (len(PATH_PTS) - 1))))
    return PATH_PTS[i]


# ---- Times of day ----------------------------------------------------------------------------------------------

DAYS = {
    "day1-dawn": dict(sky=["#1f2d55", "#5c6aa0", "#c99bb4", "#f6c3a2"], light="#ffcaa8", amb=(0.70, 0.76, 0.92),
                      sun=(170, 700), sun_size=320, sun_power=0.55, mist=0.85, fig=0.17, pose="stand",
                      grass="#4e7a5e", snow_tint="#f5d2d4", water="#8e93c0", stars=0.25, clouds=0.25),
    "day2-morning": dict(sky=["#3d7fd0", "#78b1e6", "#bfe0f3", "#f1f6ef"], light="#fff1cf", amb=(0.96, 1.0, 1.0),
                         sun=(140, 300), sun_size=300, sun_power=0.5, mist=0.35, fig=0.27, pose="run",
                         grass="#5fa04f", snow_tint="#ffffff", water="#7fb6e0", flowers=1.0, clouds=0.5),
    "day3-midday": dict(sky=["#2a72cf", "#5ea4e8", "#a6d2f2", "#e2f1f8"], light="#ffffff", amb=(1.0, 1.0, 1.0),
                        sun=(540, -160), sun_size=420, sun_power=0.35, mist=0.0, fig=0.50, pose="walk",
                        grass="#62a64a", snow_tint="#ffffff", water="#5aa2dc", flowers=0.6, clouds=0.8),
    "day4-afternoon": dict(sky=["#3a74c0", "#77ade0", "#c9def0", "#f6e6c4"], light="#ffe2a6", amb=(1.0, 0.97, 0.9),
                           sun=(940, 260), sun_size=340, sun_power=0.5, mist=0.0, fig=0.72, pose="rest",
                           grass="#6c9f45", snow_tint="#fff4dc", water="#6aa3cf", flowers=0.4, clouds=0.6),
    "day5-golden": dict(sky=["#34497f", "#b47a78", "#f0a467", "#ffd88f"], light="#ffb45e", amb=(1.0, 0.86, 0.7),
                        sun=(900, 560), sun_size=380, sun_power=0.75, mist=0.15, fig=0.90, pose="run",
                        grass="#7b9640", snow_tint="#ffd2a0", water="#d79a72", flowers=0.3, clouds=0.45),
    "day6-summit": dict(sky=["#221d4d", "#6c4a8e", "#d27a7c", "#f8b36e"], light="#ffad78", amb=(0.86, 0.72, 0.82),
                        sun=(930, 690), sun_size=360, sun_power=0.8, mist=0.3, fig=1.0, pose="look",
                        grass="#5f7046", snow_tint="#ffc2a8", water="#b98aa6", stars=0.5, clouds=0.35),
}


def vertical_gradient(stops, top, bottom):
    cols = [hexc(s) for s in stops]
    t = np.clip((YY - top) / max(1, bottom - top), 0, 1)
    n = len(cols) - 1
    seg = np.minimum((t * n).astype(int), n - 1)
    f = smooth(t * n - seg)
    out = np.zeros((H, W, 3), dtype=np.float32)
    for i in range(n):
        m = (seg == i)[..., None]
        out = np.where(m, lerp(cols[i], cols[i + 1], f[..., None]), out)
    return out


def layer_mask(ridge, soft=1.5):
    return np.clip((YY - ridge[None, :]) / soft, 0, 1)


def composite(base, color, mask):
    m = mask[..., None]
    return base * (1 - m) + color * m


def glow(cx, cy, radius):
    d = np.sqrt((XX - cx) ** 2 + (YY - cy) ** 2)
    return np.exp(-(d / radius) ** 2)


def paint(name, d, out_dir):
    light = hexc(d["light"])
    amb = np.array(d["amb"], dtype=np.float32)
    sky = vertical_gradient(d["sky"], 0, 880)
    img = sky.copy()
    horizon = hexc(d["sky"][-1])

    # Stars on the dark ends of the day.
    if d.get("stars"):
        star = RNG.random((H, W)) > 0.9993
        fade = np.clip(1 - YY / 520, 0, 1) * d["stars"]
        img += (star * fade)[..., None] * 200

    # Sun glow in the sky.
    sx, sy = d["sun"]
    g = glow(sx, sy, d["sun_size"]) * d["sun_power"]
    img = img + (light - img) * g[..., None] * 0.9

    # Soft clouds.
    if d.get("clouds"):
        cl = Image.new("L", (W, H), 0)
        dr = ImageDraw.Draw(cl)
        crng = np.random.default_rng(99)
        for _ in range(int(14 * d["clouds"])):
            cx, cy = crng.uniform(-100, W + 100), crng.uniform(80, 470)
            for _ in range(7):
                rx, ry = crng.uniform(60, 150), crng.uniform(18, 40)
                ox, oy = crng.uniform(-120, 120), crng.uniform(-18, 18)
                dr.ellipse([cx + ox - rx, cy + oy - ry, cx + ox + rx, cy + oy + ry], fill=int(150 * d["clouds"]) + 60)
        cl = np.asarray(cl.filter(ImageFilter.GaussianBlur(22)), dtype=np.float32) / 255.0
        top_lit = np.clip(np.roll(cl, 14, axis=0) - cl + 0.5, 0, 1)
        cloud_col = lerp(hexc("#ffffff"), light, 0.45)[None, None, :] * amb * (0.82 + 0.3 * top_lit[..., None])
        cloud_col = lerp(cloud_col, horizon, 0.15)
        img = composite(img, cloud_col, cl * 0.8)

    # Far range, pale with distance.
    far_col = lerp(hexc("#6a7a9c") * amb, horizon, 0.5)
    far = far_col[None, None, :] * (0.92 + 0.12 * noise2d(H, W, 20, 8)[..., None])
    far = lerp(far, horizon, np.clip((YY - 640) / 300, 0, 1)[..., None] * 0.5)
    far = lerp(far, light, (g * 0.3)[..., None])
    img = composite(img, far, layer_mask(far_ridge))

    # Main mountain: lit and shadow faces, rock streaks, snow on the upper slopes.
    rock_light = hexc("#9a948f") * amb
    rock_dark = hexc("#454656") * amb
    # Faces: the spine below each summit wanders, gullies run down the slopes, the sun's side is lit.
    # Couloirs fan out from the summits: noise along the angle around each peak, broken up by fine noise.
    def fan(cx, cy, seed):
        theta = np.arctan2(XX - cx, np.maximum(YY - cy, 1))
        idx = ((theta + np.pi / 2) / np.pi * 900).astype(int).clip(0, 899)
        return noise1d(900, 14, seed, octaves=4)[idx]
    gully = np.maximum.reduce([fan(PEAK_X, PEAK_Y - 20, 3), fan(455, 715, 31) * (XX < 560),
                               fan(860, 690, 33) * (XX > 740)])
    gully = 0.7 * gully + 0.3 * noise2d(H, W, 10, 34)
    sun_left = sx < PEAK_X
    # The shadow face is a wedge that widens downhill, its edge broken by the rock.
    lean = 0.32 if sun_left else -0.32
    spine = PEAK_X + (YY - PEAK_Y) * lean + (noise2d(H, W, 50, 4) - 0.5) * 60 * np.clip((YY - PEAK_Y) / 200, 0, 1)
    lit = (XX < spine) if sun_left else (XX >= spine)
    for cx in (455, 860):
        local = (np.abs(XX - cx) < 160) & (YY > main_ridge[None, :])
        lit = np.where(local & (np.abs(XX - cx) < np.abs(XX - PEAK_X)), (XX < cx) if sun_left else (XX >= cx), lit)
    litf = np.asarray(Image.fromarray((lit * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(5)),
                      dtype=np.float32) / 255.0
    shadow = lerp(rock_dark, horizon * amb, 0.28)
    face = lerp(shadow, rock_light, (0.15 + 0.7 * litf * (0.7 + 0.3 * gully))[..., None])
    face = face * (0.92 + 0.16 * gully[..., None])
    face = lerp(face, light * amb, (litf * 0.22)[..., None])
    depth = np.clip((YY - 800) / 140, 0, 1)[..., None]
    face = lerp(face, lerp(hexc("#4a6150"), hexc(d["grass"]), 0.3) * amb * (0.85 + 0.25 * litf[..., None]), depth * 0.7)
    snowline = main_ridge[None, :] + 40 + 150 * np.clip(gully - 0.35, 0, 1) + (noise2d(H, W, 16, 35) - 0.5) * 30
    snow = np.clip((snowline - YY) / 8, 0, 1) * np.clip((gully - 0.3) * 4, 0, 1)
    snow = snow * (YY < PEAK_Y + 300)
    snow = np.maximum(snow, np.clip((main_ridge[None, :] + 26 - YY) / 10, 0, 1) * (YY < PEAK_Y + 190))
    snow_col = lerp(hexc(d["snow_tint"]) * amb, light, 0.3) * (0.72 + 0.28 * litf[..., None])
    face = lerp(face, snow_col, snow[..., None])
    img = composite(img, face, layer_mask(main_ridge))

    # Middle hills, green and soft.
    hill = lerp(hexc("#4b6b4f"), hexc(d["grass"]), 0.4) * amb
    hill = hill[None, None, :] * (0.9 + 0.2 * noise2d(H, W, 30, 7))[..., None]
    img = composite(img, hill, layer_mask(mid_ridge))

    # The lake reflects the sky, with a light shimmer.
    lake = np.zeros((H, W), dtype=np.float32)
    cy = (LAKE_TOP + LAKE_BOTTOM) / 2
    end = ((XX - LAKE_LEFT - 60) / 60) ** 2 + ((YY - cy) / ((LAKE_BOTTOM - LAKE_TOP) / 2)) ** 2 < 1
    body = (XX > LAKE_LEFT + 60) & (YY > LAKE_TOP) & (YY < LAKE_BOTTOM)
    lake = np.asarray(Image.fromarray(((end | body) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)),
                      dtype=np.float32) / 255.0
    refl_y = np.clip(2 * LAKE_TOP - YY - 120, 0, H - 1).astype(int)
    refl = sky[refl_y, XX.astype(int)] * 0.75 + hexc(d["water"]) * 0.25
    shimmer = (np.sin(YY * 1.3 + noise2d(H, W, 8, 9) * 9) > 0.93) * 0.35
    refl = refl + (light - refl) * (shimmer + g * 0.5)[..., None]
    img = composite(img, refl, lake)

    # Mist over the water and the hills.
    if d["mist"]:
        mist = np.exp(-((YY - 990) / 70) ** 2) * (0.6 + 0.4 * noise2d(H, W, 60, 12)) * d["mist"]
        img = composite(img, lerp(hexc("#ffffff"), light, 0.4) * amb, mist * 0.75)

    # Pine forest along the far shore.
    trees = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    td = ImageDraw.Draw(trees)
    trng = np.random.default_rng(17)
    base_tree = hexc("#23402f") * amb
    for x in np.arange(-10, W + 10, 6):
        if 140 < x < 300 and trng.random() < 0.7:
            continue  # a clearing where the path climbs past the lake's end
        h = trng.uniform(26, 62)
        y = forest_ridge[int(np.clip(x, 0, W - 1))] + trng.uniform(0, 20)
        shade = base_tree * trng.uniform(0.75, 1.25)
        lit = lerp(shade, light * amb, 0.18)
        col = tuple(int(c) for c in np.clip(shade, 0, 255)) + (255,)
        td.polygon([(x, y - h), (x - h * 0.28, y), (x + h * 0.28, y)], fill=col)
        side_x = x + (h * 0.14 if sx > x else -h * 0.14)
        td.polygon([(x, y - h), (side_x, y), (x, y)], fill=tuple(int(c) for c in np.clip(lit, 0, 255)) + (255,))
    trees = trees.filter(ImageFilter.GaussianBlur(0.6))
    tr = np.asarray(trees, dtype=np.float32)
    img = composite(img, tr[..., :3], tr[..., 3] / 255.0)
    shore = lerp(hexc("#2c4733"), hexc(d["grass"]), 0.3) * amb
    img = composite(img, shore[None, None, :] * np.ones((H, W, 1)),
                    layer_mask(forest_ridge + 16) * (YY < LAKE_TOP + 2) * (1 - lake))

    # The lake mirrors what stands above it now: the forest, the hills and the mountain, softened and darker.
    mirror_y = np.clip(2 * LAKE_TOP - YY, 0, H - 1).astype(int)
    mirrored = img[mirror_y, XX.astype(int)]
    mirrored = np.asarray(Image.fromarray(np.clip(mirrored, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.5)),
                          dtype=np.float32)
    water = lerp(mirrored * 0.8, hexc(d["water"]) * amb, 0.25)
    ripple = (np.sin(YY * 1.6 + noise2d(H, W, 8, 9) * 10) > 0.9) * 0.28
    water = water + (light - water) * (ripple * (0.5 + g))[..., None]
    img = composite(img, water, lake)

    # The meadow, lit from the sun's side and darker towards the bottom.
    grass = hexc(d["grass"]) * amb
    tex = noise2d(H, W, 26, 13)
    mead = lerp(lerp(grass * 1.1, horizon, 0.18), grass * 0.6, np.clip((YY - 1060) / 480, 0, 1)[..., None])
    mead = mead * (0.85 + 0.3 * tex[..., None])
    mead = lerp(mead, light * amb, (g * 0.35 + 0.08)[..., None])
    img = composite(img, mead, layer_mask(meadow_top, 3) * (1 - lake))

    # The path: wide at the bottom, a thread up the mountain.
    pimg = Image.new("L", (W, H), 0)
    pd = ImageDraw.Draw(pimg)
    for i, (x, y) in enumerate(PATH_PTS):
        t = i / (len(PATH_PTS) - 1)
        w = 1.6 + 62 * (1 - t) ** 2.6
        pd.ellipse([x - w, y - w * 0.32, x + w, y + w * 0.32], fill=255)
    pmask = np.asarray(pimg.filter(ImageFilter.GaussianBlur(1.6)), dtype=np.float32) / 255.0
    path_col = lerp(hexc("#c9b48c"), light, 0.35) * amb * (0.88 + 0.2 * noise2d(H, W, 6, 14)[..., None])
    img = composite(img, path_col, pmask * 0.92)

    # Grass blades and flowers in the foreground.
    fg = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fg)
    grng = np.random.default_rng(23)
    for _ in range(5200):
        x = grng.uniform(0, W)
        y = grng.uniform(1120, H + 10)
        if pmask[int(min(y, H - 1)), int(min(x, W - 1))] > 0.3:
            continue
        s = (y - 1080) / 460
        ln = 4 + 26 * s * grng.uniform(0.5, 1.2)
        lean = grng.uniform(-0.35, 0.35) * ln
        c = grass * grng.uniform(0.55, 1.3)
        c = lerp(c, light * amb, grng.uniform(0, 0.25))
        fd.line([(x, y), (x + lean, y - ln)], fill=tuple(int(v) for v in np.clip(c, 0, 255)) + (200,),
                width=max(1, int(1 + 2 * s)))
    for _ in range(int(900 * d.get("flowers", 0))):
        x, y = grng.uniform(0, W), grng.uniform(1130, H)
        if pmask[int(y), int(x)] > 0.2:
            continue
        r = 1.5 + 4.5 * (y - 1100) / 440
        col = [hexc("#ffffff"), hexc("#ffe066"), hexc("#f48fb1"), hexc("#b39ddb")][grng.integers(0, 4)]
        col = lerp(col, light, 0.15) * amb
        fd.ellipse([x - r, y - r, x + r, y + r], fill=tuple(int(v) for v in np.clip(col, 0, 255)) + (235,))
    fg = np.asarray(fg.filter(ImageFilter.GaussianBlur(0.4)), dtype=np.float32)
    img = composite(img, fg[..., :3], fg[..., 3] / 255.0)

    # The runner, small, with a coral top so the eye finds her.
    fx, fy = path_point(d["fig"])
    # Small with distance, but never lost: on the summit she is the point of the picture.
    scale = max(0.44 if d["pose"] == "look" else 0.3, 0.30 + 0.70 * np.clip((fy - PEAK_Y) / (H - PEAK_Y), 0, 1))
    figure = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw_runner(ImageDraw.Draw(figure), fx, fy, 64 * scale, d["pose"], light, amb, sx < fx)
    fig = np.asarray(figure.filter(ImageFilter.GaussianBlur(0.35)), dtype=np.float32)
    img = composite(img, fig[..., :3], fig[..., 3] / 255.0)

    # Overall light: the sun's glow over everything, a gentle vignette.
    img = img + (light - img) * (g * 0.22)[..., None]
    vign = 1 - 0.28 * (((XX - W / 2) / (W * 0.75)) ** 2 + ((YY - H * 0.55) / (H * 0.8)) ** 2)
    img = img * vign[..., None]

    out = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    # Paint: blotch the colour into strokes, soften the edges, bring a little detail back.
    out = out.filter(ImageFilter.ModeFilter(5)).filter(ImageFilter.SMOOTH_MORE)
    out = out.filter(ImageFilter.UnsharpMask(radius=2, percent=40, threshold=2))
    canvas = noise2d(H, W, 3, 99, octaves=2)
    arr = np.asarray(out, dtype=np.float32) * (0.965 + 0.07 * canvas[..., None])
    out = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    out.save(out_dir / f"{name}.png", optimize=True)
    out.convert("RGB").save(out_dir / f"{name}.jpg", quality=86, optimize=True, progressive=True)


def draw_runner(dr, x, y, h, pose, light, amb, facing_left):
    """A small woman in running clothes; h is her height in pixels, (x, y) her feet."""
    body = tuple(int(c) for c in np.clip(hexc("#2c2a35") * amb, 0, 255)) + (255,)
    top = tuple(int(c) for c in np.clip(lerp(hexc("#ff6f61"), light, 0.15) * amb, 0, 255)) + (255,)
    skin = tuple(int(c) for c in np.clip(lerp(hexc("#c58c6c"), light, 0.2) * amb, 0, 255)) + (255,)
    k = -1 if facing_left else 1
    head_r = h * 0.085
    hip = (x, y - h * 0.47)
    neck = (x + k * h * (0.05 if pose == "run" else 0.0), y - h * 0.80)
    lw = max(1, int(h * 0.075))
    if pose == "run":
        dr.line([hip, (x + k * h * 0.22, y - h * 0.22), (x + k * h * 0.12, y)], fill=body, width=lw)
        dr.line([hip, (x - k * h * 0.16, y - h * 0.2), (x - k * h * 0.30, y - h * 0.08)], fill=body, width=lw)
        dr.line([(neck[0], neck[1] + h * 0.06), (x + k * h * 0.18, y - h * 0.62), (x + k * h * 0.26, y - h * 0.72)],
                fill=skin, width=max(1, lw - 1))
        dr.line([(neck[0], neck[1] + h * 0.06), (x - k * h * 0.16, y - h * 0.6)], fill=skin, width=max(1, lw - 1))
    elif pose == "rest":
        dr.line([hip, (x + k * h * 0.2, y - h * 0.25), (x + k * h * 0.24, y)], fill=body, width=lw)
        dr.line([hip, (x - k * h * 0.05, y)], fill=body, width=lw)
        dr.line([(neck[0], neck[1] + h * 0.06), (x - k * h * 0.12, y - h * 0.5)], fill=skin, width=max(1, lw - 1))
        dr.line([(neck[0], neck[1] + h * 0.06), (x + k * h * 0.14, y - h * 0.86)], fill=skin, width=max(1, lw - 1))
    else:
        spread = 0.12 if pose == "walk" else 0.07
        dr.line([hip, (x + k * h * spread, y)], fill=body, width=lw)
        dr.line([hip, (x - k * h * spread, y)], fill=body, width=lw)
        dr.line([(neck[0], neck[1] + h * 0.06), (x + k * h * 0.1, y - h * 0.5)], fill=skin, width=max(1, lw - 1))
        dr.line([(neck[0], neck[1] + h * 0.06), (x - k * h * 0.1, y - h * 0.5)], fill=skin, width=max(1, lw - 1))
    dr.polygon([(neck[0] - h * 0.09, neck[1] + h * 0.05), (neck[0] + h * 0.09, neck[1] + h * 0.05),
                (hip[0] + h * 0.08, hip[1]), (hip[0] - h * 0.08, hip[1])], fill=top)
    hx, hy = neck[0], neck[1] - head_r * 0.9
    dr.ellipse([hx - head_r, hy - head_r, hx + head_r, hy + head_r], fill=skin)
    hair = tuple(int(c) for c in np.clip(hexc("#3a2a22") * amb, 0, 255)) + (255,)
    dr.chord([hx - head_r, hy - head_r * 1.05, hx + head_r, hy + head_r * 0.6], 180, 360, fill=hair)
    tail = -k
    dr.line([(hx + tail * head_r * 0.6, hy - head_r * 0.3), (hx + tail * head_r * 2.0, hy + head_r * 0.4)], fill=hair,
            width=max(1, int(head_r * 0.7)))


if __name__ == "__main__":
    out_dir = Path(sys.argv[1])
    out_dir.mkdir(parents=True, exist_ok=True)
    only = sys.argv[2:] or list(DAYS)
    for name in only:
        paint(name, DAYS[name], out_dir)
        print("painted", name)
