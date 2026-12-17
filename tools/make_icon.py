# class icon for the subclass picker, in the style of the vanilla school icons: a silver brain
# cracked open with pink light, set on pointed gold blades like the diviner's eye
import sys, math, random
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

out = sys.argv[1]
S = 1200
random.seed(11)


def smooth(pts, steps=14):
    res = []
    n = len(pts)
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for k in range(steps):
            t = k / steps
            t2, t3 = t * t, t * t * t
            res.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) for j in (0, 1)))
    return res


def to_px(pts, scale, ox, oy):
    return [((x - 0.5) * scale * S + ox * S, (y - 0.46) * scale * S + oy * S) for x, y in pts]


def layer(draw_fn):
    im = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(im))
    return np.array(im, np.float32) / 255


# brain in profile, no stem or cerebellum
brain_pts = [(0.13, 0.50), (0.15, 0.34), (0.27, 0.21), (0.45, 0.15), (0.64, 0.17), (0.80, 0.27),
             (0.89, 0.42), (0.87, 0.58), (0.76, 0.68), (0.61, 0.73), (0.46, 0.75), (0.36, 0.72),
             (0.31, 0.63), (0.24, 0.60), (0.16, 0.58)]
BS, BX, BY = 0.74, 0.5, 0.5
brain = layer(lambda d: d.polygon(smooth(to_px(brain_pts, BS, BX, BY)), fill=255))


rng = np.random.default_rng(4)
field = ndimage.gaussian_filter(rng.standard_normal((S, S)).astype(np.float32), 46)
field = (field - field.mean()) / field.std()
bands = 0.5 + 0.5 * np.cos(field * 5.5)
side_line = layer(lambda d: d.line(to_px([(0.27, 0.61), (0.38, 0.555), (0.50, 0.53), (0.62, 0.47), (0.69, 0.40)], BS, BX, BY), fill=255, width=22, joint="curve"))
folds = np.clip((1 - bands) * 1.2 - 0.25, 0, 1) * ndimage.binary_erosion(brain > 0.5, iterations=10)
folds = np.maximum(folds, ndimage.gaussian_filter(side_line, 3)) * (brain > 0.5)


def crack_fn(d):
    x, y = 0.49 * S, 0.17 * S
    path = [(x, y)]
    while y < 0.52 * S:
        y += 0.022 * S
        x += random.uniform(-0.022, 0.018) * S
        path.append((x, y))
    d.line(path, fill=255, width=26, joint="curve")
    for k in range(2, len(path) - 1, 3):
        px, py = path[k]
        ang = random.choice([0.25, math.pi - 0.25]) + random.uniform(-0.4, 0.4)
        w = 8
        for _ in range(random.randint(3, 6)):
            ang += random.uniform(-0.5, 0.5)
            nx, ny = px + math.cos(ang) * 18, py + math.sin(ang) * 18
            d.line([(px, py), (nx, ny)], fill=255, width=max(2, int(w)))
            px, py, w = nx, ny, w * 0.85


crack = layer(crack_fn) * (brain > 0.5)

# gold setting: two pointed blades sweeping out left and right like the diviner's eye, and a spike below
cx, cy = 0.5 * S, 0.5 * S
T = 0.03 * S


def blade_fn(d):
    for sgn in (-1, 1):
        for up in (-1, 1):
            pts = []
            for i in range(41):
                t = i / 40
                x = cx + sgn * (0.44 * S) * t
                bulge = math.sin(math.pi * (1 - t) ** 0.9) * 0.12 * S * (1 - 0.3 * t)
                y = cy + 0.02 * S + up * bulge
                w = (0.05 * S) * (1 - t) ** 0.8 + 2
                pts.append((x, y, w))
            for x, y, w in pts:
                d.ellipse([x - w, y - w, x + w, y + w], fill=255)
    # spike under the brain
    d.polygon([(cx - 0.035 * S, cy + 0.2 * S), (cx + 0.035 * S, cy + 0.2 * S), (cx, cy + 0.42 * S)], fill=255)
    # small notch points at the blade roots, top and bottom
    for up in (-1, 1):
        d.polygon([(cx - 0.03 * S, cy + up * 0.16 * S), (cx + 0.03 * S, cy + up * 0.16 * S), (cx, cy + up * 0.26 * S)], fill=255)


ring = layer(blade_fn)
ring = ring * (1 - ndimage.binary_dilation(brain > 0.5, iterations=14))


def star(d, x, y, r, tall=1.0):
    ry = r * tall
    d.polygon([(x, y - ry), (x + r * 0.18, y - r * 0.18), (x + r, y), (x + r * 0.18, y + r * 0.18),
               (x, y + ry), (x - r * 0.18, y + r * 0.18), (x - r, y), (x - r * 0.18, y - r * 0.18)], fill=255)


spark = layer(lambda d: (star(d, 0.5 * S, 0.12 * S, 0.045 * S, 2.0), star(d, 0.63 * S, 0.2 * S, 0.018 * S)))


def height(m, bevel):
    dist = ndimage.distance_transform_edt(m > 0.5)
    u = np.clip(dist / bevel, 0, 1)
    return np.sqrt(u * (2 - u))


hb = height(brain, 0.09 * S)
hb -= ndimage.gaussian_filter(folds, 6) * 0.3
hb -= ndimage.gaussian_filter(crack, 2) * 0.6
hr = height(ring, T * 0.6) * 0.5
hs = height(spark, 0.012 * S) * 0.4
H = np.maximum(np.maximum(hb, hr), hs) * 0.06 * S


def shade(Hmap, ramp, mask_):
    gy, gx = np.gradient(ndimage.gaussian_filter(Hmap, 1.2))
    n = np.stack([-gx, -gy, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    L = np.array([-0.55, -0.65, 0.55]); L /= np.linalg.norm(L)
    lam = np.clip((n * L).sum(-1), 0, 1)
    Hv = L + np.array([0, 0, 1.0]); Hv /= np.linalg.norm(Hv)
    spec = np.clip((n * Hv).sum(-1), 0, 1) ** 40
    t = np.clip(lam * 0.85 + 0.1, 0, 1)
    stops = np.array([p for p, _ in ramp]); cols = np.array([c for _, c in ramp], np.float32)
    col = np.stack([np.interp(t, stops, cols[:, i]) for i in range(3)], -1)
    col += spec[..., None] * 255 * 0.7
    edge = mask_ - ndimage.binary_erosion(mask_ > 0.5, iterations=6)
    col *= (1 - 0.55 * np.clip(edge, 0, 1))[..., None]
    return col


silver = [(0.0, (26, 22, 20)), (0.35, (92, 86, 80)), (0.65, (162, 154, 144)), (0.85, (214, 206, 192)), (1.0, (246, 240, 226))]
gold = [(0.0, (40, 22, 6)), (0.3, (120, 74, 22)), (0.6, (196, 146, 60)), (0.85, (236, 200, 120)), (1.0, (255, 240, 200))]

col_b = shade(H, silver, brain)
col_r = shade(H, gold, ring)
col_s = shade(H, silver, spark)

rgb = np.zeros((S, S, 3), np.float32)
alpha = np.zeros((S, S), np.float32)
for c, m in [(col_r, ring), (col_s, spark), (col_b, brain)]:
    rgb = rgb * (1 - m[..., None]) + c * m[..., None]
    alpha = np.maximum(alpha, m)

# crack: dark inside, pink glow over it, the one bit of colour like the others' accents
glow_wide = ndimage.gaussian_filter(crack, 34) * 4.5
glow_near = ndimage.gaussian_filter(crack, 10) * 3.6
core = ndimage.gaussian_filter(crack, 1.5)
rgb *= (1 - 0.8 * crack)[..., None]
pink = np.array([255, 60, 190], np.float32)
hot = np.array([255, 225, 245], np.float32)
rgb = rgb * (1 - 0.35 * np.clip(glow_near, 0, 1)[..., None]) + pink * np.clip(glow_near, 0, 1)[..., None] * 1.0
rgb = rgb * (1 - core[..., None]) + hot * core[..., None]
alpha = np.clip(np.maximum(alpha, np.clip(glow_wide, 0, 1) * 0.55), 0, 1)
rgb += pink * (np.clip(glow_wide, 0, 1) * (1 - np.maximum(brain, ring)))[..., None] * 0.6

# soft shadow underneath, the vanilla icons sit on one
shadow = ndimage.gaussian_filter(np.maximum(np.maximum(brain, ring), spark), 14)
shadow = np.roll(np.roll(shadow, 10, 0), 6, 1) * 0.65
a_out = np.clip(alpha + shadow * (1 - alpha), 0, 1)
rgb_out = np.where(a_out[..., None] > 0, rgb * alpha[..., None] / np.maximum(a_out[..., None], 1e-4), 0)

img = Image.fromarray(np.dstack([np.clip(rgb_out, 0, 255), a_out * 255]).astype(np.uint8), "RGBA")
# the vanilla icons leave a good margin, so shrink into the middle of the frame
inner = img.resize((int(S * 0.74), int(S * 0.74)), Image.LANCZOS)
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
img.alpha_composite(inner, (int(S * 0.13), int(S * 0.12)))
for size, name in [(300, "main"), (140, "hotbar"), (152, "low"), (72, "lowhotbar")]:
    small = img.resize((size, size), Image.LANCZOS)
    small.save(f"{out}/{name}.png")
    small.save(f"{out}/{name}.DDS", pixel_format="DXT5")
print("ok")
