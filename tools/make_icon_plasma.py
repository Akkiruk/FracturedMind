# class icon: a silver head and shoulders facing out, no eyes, mouth open in agony, inside a gold ring
# like a plasma globe, pink lightning crawling from the head to the glass
import sys, math, random
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

out = sys.argv[1]
S = 1200
random.seed(21)
cx, cy = 0.5 * S, 0.5 * S
R = 0.40 * S          # ring radius
T = 0.028 * S         # ring thickness


def layer(draw_fn):
    im = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(im))
    return np.array(im, np.float32) / 255


# bust: head, neck and shoulders, cut off by the inside of the ring
def bust_fn(d):
    # egg-shaped head, wider at the crown, tapering to the chin
    hx0, hy0, ha, hb_ = cx, cy - 0.105 * S, 0.12 * S, 0.165 * S
    head = []
    for i in range(200):
        t = i / 200 * 2 * math.pi
        sy = math.sin(t)
        x = math.cos(t) * ha * (1 - 0.22 * max(sy, 0))
        head.append((hx0 + x, hy0 + sy * hb_))
    d.polygon(head, fill=255)
    d.polygon([(cx - 0.05 * S, cy + 0.0 * S), (cx + 0.05 * S, cy + 0.0 * S),
               (cx + 0.06 * S, cy + 0.14 * S), (cx - 0.06 * S, cy + 0.14 * S)], fill=255)          # neck
    d.chord([cx - 0.25 * S, cy + 0.12 * S, cx + 0.25 * S, cy + 0.56 * S], 180, 360, fill=255)    # shoulders
inside = layer(lambda d: d.ellipse([cx - R + T, cy - R + T, cx + R - T, cy + R - T], fill=255))
bust = layer(bust_fn) * ndimage.binary_erosion(inside > 0.5, iterations=4)

# agony: an open mouth, no eyes
mouth = layer(lambda d: d.ellipse([cx - 0.024 * S, cy - 0.045 * S, cx + 0.024 * S, cy + 0.01 * S], fill=255))
brow = layer(lambda d: (d.arc([cx - 0.07 * S, cy - 0.16 * S, cx - 0.005 * S, cy - 0.10 * S], 200, 320, fill=255, width=9),
                        d.arc([cx + 0.005 * S, cy - 0.16 * S, cx + 0.07 * S, cy - 0.10 * S], 220, 340, fill=255, width=9)))

# gold ring with small points at the compass marks, like the ornaments on the other icons
def ring_fn(d):
    d.ellipse([cx - R, cy - R, cx + R, cy + R], outline=255, width=int(T))
    for ang in (0, 90, 180, 270):
        a = math.radians(ang)
        ox, oy = cx + math.cos(a) * R, cy + math.sin(a) * R
        px, py = -math.sin(a), math.cos(a)
        tip = 0.07 * S
        d.polygon([(ox + px * 0.03 * S, oy + py * 0.03 * S), (ox + math.cos(a) * tip, oy + math.sin(a) * tip),
                   (ox - px * 0.03 * S, oy - py * 0.03 * S), (ox - math.cos(a) * 0.02 * S, oy - math.sin(a) * 0.02 * S)], fill=255)
ring = layer(ring_fn)

# lightning: jagged arcs from the head out to the glass, with a few forks
contacts = []


def bolt(d, x0, y0, x1, y1, w, depth):
    n = 9
    pts = [(x0, y0)]
    for i in range(1, n):
        t = i / n
        jx = random.uniform(-1, 1) * 0.03 * S * math.sin(math.pi * t)
        jy = random.uniform(-1, 1) * 0.03 * S * math.sin(math.pi * t)
        pts.append((x0 + (x1 - x0) * t + jx, y0 + (y1 - y0) * t + jy))
    pts.append((x1, y1))
    d.line(pts, fill=255, width=int(w), joint="curve")
    if depth < 1:
        for k in (3, 6):
            if random.random() < 0.6:
                bx, by = pts[k]
                a = math.atan2(y1 - y0, x1 - x0) + random.choice([-1, 1]) * random.uniform(0.4, 0.8)
                L = random.uniform(0.05, 0.09) * S
                bolt(d, bx, by, bx + math.cos(a) * L, by + math.sin(a) * L, w * 0.6, depth + 1)


def bolts_fn(d):
    for ang in (-150, -120, -95, -70, -40, -15, 200, 340):
        a = math.radians(ang + random.uniform(-6, 6))
        # start on the head's edge
        hx, hy = cx + math.cos(a) * 0.115 * S, (cy - 0.105 * S) + math.sin(a) * 0.16 * S
        ex, ey = cx + math.cos(a) * (R - T * 0.6), cy + math.sin(a) * (R - T * 0.6)
        if ey > cy + 0.12 * S:
            continue
        contacts.append((ex, ey))
        bolt(d, hx, hy, ex, ey, 12, 0)


bolts = layer(bolts_fn) * (inside > 0.5) * (1 - (bust > 0.5))
touch = layer(lambda d: [d.ellipse([x - 0.03 * S, y - 0.03 * S, x + 0.03 * S, y + 0.03 * S], fill=255) for x, y in contacts])


def height(m, bevel):
    dist = ndimage.distance_transform_edt(m > 0.5)
    u = np.clip(dist / bevel, 0, 1)
    return np.sqrt(u * (2 - u))


hb = height(bust, 0.06 * S)
hb -= ndimage.gaussian_filter(mouth, 3) * 0.7
hr = height(ring, T * 0.55) * 0.5
H = np.maximum(hb, hr) * 0.06 * S


def shade(Hmap, ramp, mask_):
    gy, gx = np.gradient(ndimage.gaussian_filter(Hmap, 1.2))
    n = np.stack([-gx, -gy, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    L = np.array([-0.5, -0.7, 0.55]); L /= np.linalg.norm(L)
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


silver_ramp = [(0.0, (26, 22, 20)), (0.35, (92, 86, 80)), (0.65, (162, 154, 144)), (0.85, (214, 206, 192)), (1.0, (246, 240, 226))]
gold_ramp = [(0.0, (40, 22, 6)), (0.3, (120, 74, 22)), (0.6, (196, 146, 60)), (0.85, (236, 200, 120)), (1.0, (255, 240, 200))]

col_bust = shade(H, silver_ramp, bust)
# the open mouth is a dark hole
col_bust *= (1 - 0.85 * ndimage.gaussian_filter(mouth, 2))[..., None]
col_ring = shade(H, gold_ramp, ring)

pink = np.array([255, 60, 190], np.float32)
hot = np.array([255, 232, 248], np.float32)

# faint haze inside the globe
haze = (inside > 0.5) * 0.2 * (1 - np.clip(np.hypot((np.arange(S)[None, :] - cx) / R, (np.arange(S)[:, None] - cy) / R), 0, 1) ** 2 * 0.6)
haze_col = np.array([70, 20, 70], np.float32)

rgb = np.zeros((S, S, 3), np.float32) + haze_col
alpha = haze.astype(np.float32)

glow = np.clip(ndimage.gaussian_filter(np.clip(bolts + touch * 0.7, 0, 1), 14) * 2.6, 0, 1)
a2 = glow * 0.9
rgb = (rgb * alpha[..., None] * (1 - a2[..., None]) + pink * a2[..., None]) / np.maximum((alpha + a2 * (1 - alpha))[..., None], 1e-4)
alpha = alpha + a2 * (1 - alpha)
core = np.clip(ndimage.gaussian_filter(bolts, 1.5) * 1.3 + ndimage.gaussian_filter(touch, 6) * 0.8, 0, 1)
rgb = rgb * (1 - core[..., None]) + hot * core[..., None]
alpha = np.maximum(alpha, core)

for c, m in [(col_bust, bust), (col_ring, ring)]:
    rgb = rgb * (1 - m[..., None]) + c * m[..., None]
    alpha = np.maximum(alpha, m)

# pink light on the head where the bolts leave it
rim = np.clip(ndimage.gaussian_filter(bolts, 18) * 2.2, 0, 1) * bust
rgb = rgb * (1 - 0.4 * rim[..., None]) + pink * 0.4 * rim[..., None]

shadow = ndimage.gaussian_filter(np.clip(ring + bust, 0, 1), 14)
shadow = np.roll(np.roll(shadow, 10, 0), 6, 1) * 0.6 * (1 - alpha)
a_out = np.clip(alpha + shadow, 0, 1)
rgb_out = rgb * (alpha / np.maximum(a_out, 1e-4))[..., None]

img = Image.fromarray(np.dstack([np.clip(rgb_out, 0, 255), a_out * 255]).astype(np.uint8), "RGBA")
inner = img.resize((int(S * 0.74), int(S * 0.74)), Image.LANCZOS)
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
img.alpha_composite(inner, (int(S * 0.13), int(S * 0.13)))
for size, name in [(300, "main"), (140, "hotbar"), (152, "low"), (72, "lowhotbar")]:
    small = img.resize((size, size), Image.LANCZOS)
    small.save(f"{out}/{name}.png")
    small.save(f"{out}/{name}.DDS", pixel_format="DXT5")
print("ok")
