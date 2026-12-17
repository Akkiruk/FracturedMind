# class icon for the subclass picker, in the style of the vanilla school icons: a silver bust in
# profile with the top of the skull broken off and lifting away, pink light pouring out of the gap,
# gold trim on the shoulders. make_icon_brain.py is the older brain version.
import sys, math, random
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

out = sys.argv[1]
S = 1200
random.seed(3)


def smooth(pts, steps=6):
    res = []
    n = len(pts)
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for k in range(steps):
            t = k / steps
            t2, t3 = t * t, t * t * t
            res.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) * S for j in (0, 1)))
    return res


def layer(draw_fn):
    im = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(im))
    return np.array(im, np.float32) / 255


# head and shoulders, facing left
bust_pts = [(0.68, 0.24), (0.57, 0.15), (0.45, 0.16), (0.38, 0.22), (0.36, 0.29), (0.35, 0.325),
            (0.335, 0.345), (0.325, 0.37), (0.29, 0.415), (0.325, 0.43), (0.335, 0.445), (0.32, 0.46), (0.335, 0.475),
            (0.325, 0.49), (0.34, 0.51), (0.37, 0.545),
            (0.43, 0.565), (0.46, 0.62), (0.46, 0.67), (0.31, 0.72), (0.23, 0.78), (0.21, 0.84), (0.33, 0.89), (0.5, 0.905),
            (0.67, 0.89), (0.79, 0.84), (0.78, 0.77), (0.67, 0.70), (0.59, 0.65), (0.59, 0.57), (0.66, 0.46), (0.71, 0.34)]
bust = layer(lambda d: d.polygon(smooth(bust_pts), fill=255))

# the broken-off cap of the skull: a jagged line across the top of the head
crack_line = [(0.35, 0.255)]
x = 0.35
while x < 0.74:
    x += random.uniform(0.025, 0.04)
    crack_line.append((x, 0.255 + (x - 0.35) * 0.18 + random.uniform(-0.02, 0.02)))
crack_line[-1] = (0.76, crack_line[-1][1])
cap_region = layer(lambda d: d.polygon([(p[0] * S, p[1] * S) for p in crack_line] + [(0.8 * S, 0.0), (0.3 * S, 0.0)], fill=255))
cap = bust * cap_region
body = bust * (1 - cap_region)
body = body * (1 - ndimage.binary_dilation(cap > 0.5, iterations=6))
# the cap swings open like a lid hinged at the forehead
cap_img = Image.fromarray((cap * 255).astype(np.uint8))
cap_img = cap_img.rotate(22, center=(0.37 * S, 0.25 * S), resample=Image.BICUBIC, translate=(0.0, -0.025 * S))
cap = np.array(cap_img, np.float32) / 255

# light pouring out of the open skull, plus a few cracks running down from the break
rays = layer(lambda d: d.line([(p[0] * S, p[1] * S) for p in crack_line], fill=255, width=26, joint="curve"))


def crack_fn(d):
    for sx in (0.42, 0.53, 0.63):
        px, py = sx * S, (0.255 + (sx - 0.35) * 0.18) * S
        ang = math.pi / 2 + random.uniform(-0.4, 0.4)
        w = 10
        for _ in range(random.randint(4, 7)):
            ang += random.uniform(-0.45, 0.45)
            nx, ny = px + math.cos(ang) * 20, py + math.sin(ang) * 20
            d.line([(px, py), (nx, ny)], fill=255, width=max(2, int(w)))
            px, py, w = nx, ny, w * 0.82


cracks = layer(crack_fn) * (body > 0.5)


def fan_fn(d):
    ox, oy = 0.58 * S, 0.29 * S
    for ang, length, w in [(-75, 0.2, 0.03), (-55, 0.17, 0.025), (-95, 0.15, 0.022), (-38, 0.13, 0.018)]:
        a = math.radians(ang)
        tx, ty = ox + math.cos(a) * length * S, oy + math.sin(a) * length * S
        px, py = -math.sin(a) * w * S, math.cos(a) * w * S
        d.polygon([(ox - px * 0.3, oy - py * 0.3), (tx - px, ty - py), (tx + px, ty + py), (ox + px * 0.3, oy + py * 0.3)], fill=255)


fan = ndimage.gaussian_filter(layer(fan_fn), 20)

# gold trim along the shoulder line and the base, and a small brooch
shoulder_band = layer(lambda d: d.line(smooth([(0.20, 0.86), (0.23, 0.78), (0.31, 0.725), (0.44, 0.69),
                                                (0.56, 0.69), (0.69, 0.72), (0.79, 0.79), (0.81, 0.86), (0.5, 1.2)], 10)[:-12],
                                       fill=255, width=int(0.035 * S), joint="curve"))
base_band = layer(lambda d: d.rectangle([0.18 * S, 0.86 * S, 0.82 * S, 0.895 * S], fill=255))
brooch = layer(lambda d: d.polygon([(0.5 * S, 0.745 * S), (0.53 * S, 0.775 * S), (0.5 * S, 0.83 * S), (0.47 * S, 0.775 * S)], fill=255))
gold = np.clip(shoulder_band * (bust > 0.5) + brooch, 0, 1)
silver = np.clip(body - gold, 0, 1)


def star(d, x, y, r, tall=1.0):
    ry = r * tall
    d.polygon([(x, y - ry), (x + r * 0.18, y - r * 0.18), (x + r, y), (x + r * 0.18, y + r * 0.18),
               (x, y + ry), (x - r * 0.18, y + r * 0.18), (x - r, y), (x - r * 0.18, y - r * 0.18)], fill=255)


spark = layer(lambda d: (star(d, 0.27 * S, 0.12 * S, 0.035 * S, 1.8), star(d, 0.2 * S, 0.21 * S, 0.016 * S)))


def height(m, bevel):
    dist = ndimage.distance_transform_edt(m > 0.5)
    u = np.clip(dist / bevel, 0, 1)
    return np.sqrt(u * (2 - u))


solid = np.clip(body + cap, 0, 1)
hs_body = height(solid, 0.07 * S)
hs_body -= ndimage.gaussian_filter(cracks, 2) * 0.5
hg = height(gold, 0.012 * S) * 0.25 + hs_body * (gold > 0.5)
hsp = height(spark, 0.01 * S) * 0.4
H = np.maximum(np.maximum(hs_body, hg), hsp) * 0.06 * S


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


silver_ramp = [(0.0, (26, 22, 20)), (0.35, (92, 86, 80)), (0.65, (162, 154, 144)), (0.85, (214, 206, 192)), (1.0, (246, 240, 226))]
gold_ramp = [(0.0, (40, 22, 6)), (0.3, (120, 74, 22)), (0.6, (196, 146, 60)), (0.85, (236, 200, 120)), (1.0, (255, 240, 200))]

rgb = np.zeros((S, S, 3), np.float32)
alpha = np.zeros((S, S), np.float32)
for c, m in [(shade(H, silver_ramp, silver), silver), (shade(H, silver_ramp, cap), cap),
             (shade(H, gold_ramp, gold), gold), (shade(H, silver_ramp, spark), spark)]:
    rgb = rgb * (1 - m[..., None]) + c * m[..., None]
    alpha = np.maximum(alpha, m)

pink = np.array([255, 60, 190], np.float32)
hot = np.array([255, 228, 246], np.float32)
glow_src = np.clip(rays * (1 - cap) + cracks, 0, 1)
glow_wide = np.clip(ndimage.gaussian_filter(glow_src, 40) * 5.0 + fan * 1.1, 0, 1)
glow_near = np.clip(ndimage.gaussian_filter(glow_src, 10) * 3.0, 0, 1)
core = ndimage.gaussian_filter(np.clip(rays * (1 - cap) * (1 - silver) + cracks, 0, 1), 2)
rgb *= (1 - 0.7 * cracks)[..., None]
rgb = rgb * (1 - 0.3 * glow_near[..., None]) + pink * glow_near[..., None] * 0.9
rgb = rgb * (1 - core[..., None]) + hot * core[..., None]
# glow as its own pink light layer behind the bust, then the shadow behind that
glow_a = np.clip(glow_wide * 0.85, 0, 1) * (1 - alpha)
a1 = alpha + glow_a
rgb1 = (rgb * alpha[..., None] + pink * glow_a[..., None]) / np.maximum(a1[..., None], 1e-4)
alpha = np.clip(np.maximum(a1, core), 0, 1)
rgb = rgb1

shadow = ndimage.gaussian_filter(np.clip(solid + gold + spark, 0, 1), 14)
shadow = np.roll(np.roll(shadow, 10, 0), 6, 1) * 0.65 * (1 - alpha)
a_out = np.clip(alpha + shadow, 0, 1)
rgb_out = rgb * (alpha / np.maximum(a_out, 1e-4))[..., None]

img = Image.fromarray((cap * 255).astype(np.uint8))
cap_img = cap_img.rotate(22, center=(0.37 * S, 0.25 * S), resample=Image.BICUBIC, translate=(0.0, -0.025 * S))
cap = np.array(cap_img, np.float32) / 255

# light pouring out of the open skull, plus a few cracks running down from the break
rays = layer(lambda d: d.line([(p[0] * S, p[1] * S) for p in crack_line], fill=255, width=26, joint="curve"))


def crack_fn(d):
    for sx in (0.42, 0.53, 0.63):
        px, py = sx * S, (0.255 + (sx - 0.35) * 0.18) * S
        ang = math.pi / 2 + random.uniform(-0.4, 0.4)
        w = 10
        for _ in range(random.randint(4, 7)):
            ang += random.uniform(-0.45, 0.45)
            nx, ny = px + math.cos(ang) * 20, py + math.sin(ang) * 20
            d.line([(px, py), (nx, ny)], fill=255, width=max(2, int(w)))
            px, py, w = nx, ny, w * 0.82


cracks = layer(crack_fn) * (body > 0.5)


def fan_fn(d):
    ox, oy = 0.58 * S, 0.29 * S
    for ang, length, w in [(-75, 0.2, 0.03), (-55, 0.17, 0.025), (-95, 0.15, 0.022), (-38, 0.13, 0.018)]:
        a = math.radians(ang)
        tx, ty = ox + math.cos(a) * length * S, oy + math.sin(a) * length * S
        px, py = -math.sin(a) * w * S, math.cos(a) * w * S
        d.polygon([(ox - px * 0.3, oy - py * 0.3), (tx - px, ty - py), (tx + px, ty + py), (ox + px * 0.3, oy + py * 0.3)], fill=255)


fan = ndimage.gaussian_filter(layer(fan_fn), 20)

# gold trim along the shoulder line and the base, and a small brooch
shoulder_band = layer(lambda d: d.line(smooth([(0.20, 0.86), (0.23, 0.78), (0.31, 0.725), (0.44, 0.69),
                                                (0.56, 0.69), (0.69, 0.72), (0.79, 0.79), (0.81, 0.86), (0.5, 1.2)], 10)[:-12],
                                       fill=255, width=int(0.035 * S), joint="curve"))
base_band = layer(lambda d: d.rectangle([0.18 * S, 0.86 * S, 0.82 * S, 0.895 * S], fill=255))
brooch = layer(lambda d: d.polygon([(0.5 * S, 0.745 * S), (0.53 * S, 0.775 * S), (0.5 * S, 0.83 * S), (0.47 * S, 0.775 * S)], fill=255))
gold = np.clip(shoulder_band * (bust > 0.5) + brooch, 0, 1)
silver = np.clip(body - gold, 0, 1)


def star(d, x, y, r, tall=1.0):
    ry = r * tall
    d.polygon([(x, y - ry), (x + r * 0.18, y - r * 0.18), (x + r, y), (x + r * 0.18, y + r * 0.18),
               (x, y + ry), (x - r * 0.18, y + r * 0.18), (x - r, y), (x - r * 0.18, y - r * 0.18)], fill=255)


spark = layer(lambda d: (star(d, 0.27 * S, 0.12 * S, 0.035 * S, 1.8), star(d, 0.2 * S, 0.21 * S, 0.016 * S)))


def height(m, bevel):
    dist = ndimage.distance_transform_edt(m > 0.5)
    u = np.clip(dist / bevel, 0, 1)
    return np.sqrt(u * (2 - u))


solid = np.clip(body + cap, 0, 1)
hs_body = height(solid, 0.07 * S)
hs_body -= ndimage.gaussian_filter(cracks, 2) * 0.5
hg = height(gold, 0.012 * S) * 0.25 + hs_body * (gold > 0.5)
hsp = height(spark, 0.01 * S) * 0.4
H = np.maximum(np.maximum(hs_body, hg), hsp) * 0.06 * S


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


silver_ramp = [(0.0, (26, 22, 20)), (0.35, (92, 86, 80)), (0.65, (162, 154, 144)), (0.85, (214, 206, 192)), (1.0, (246, 240, 226))]
gold_ramp = [(0.0, (40, 22, 6)), (0.3, (120, 74, 22)), (0.6, (196, 146, 60)), (0.85, (236, 200, 120)), (1.0, (255, 240, 200))]

rgb = np.zeros((S, S, 3), np.float32)
alpha = np.zeros((S, S), np.float32)
for c, m in [(shade(H, silver_ramp, silver), silver), (shade(H, silver_ramp, cap), cap),
             (shade(H, gold_ramp, gold), gold), (shade(H, silver_ramp, spark), spark)]:
    rgb = rgb * (1 - m[..., None]) + c * m[..., None]
    alpha = np.maximum(alpha, m)

pink = np.array([255, 60, 190], np.float32)
hot = np.array([255, 228, 246], np.float32)
glow_src = np.clip(rays * (1 - cap) + cracks, 0, 1)
glow_wide = np.clip(ndimage.gaussian_filter(glow_src, 40) * 5.0 + fan * 1.1, 0, 1)
glow_near = np.clip(ndimage.gaussian_filter(glow_src, 10) * 3.0, 0, 1)
core = ndimage.gaussian_filter(np.clip(rays * (1 - cap) * (1 - silver) + cracks, 0, 1), 2)
rgb *= (1 - 0.7 * cracks)[..., None]
rgb = rgb * (1 - 0.3 * glow_near[..., None]) + pink * glow_near[..., None] * 0.9
rgb = rgb * (1 - core[..., None]) + hot * core[..., None]
outside = 1 - np.clip(solid + gold, 0, 1)
rgb += pink * (glow_wide * outside)[..., None] * 0.7
alpha = np.clip(np.maximum(alpha, np.maximum(glow_wide * 0.55, core)), 0, 1)

shadow = ndimage.gaussian_filter(np.clip(solid + gold + spark, 0, 1), 14)
shadow = np.roll(np.roll(shadow, 10, 0), 6, 1) * 0.65
a_out = np.clip(alpha + shadow * (1 - alpha), 0, 1)
rgb_out = np.where(a_out[..., None] > 0, rgb * alpha[..., None] / np.maximum(a_out[..., None], 1e-4), 0)

img = Image.fromarray(np.dstack([np.clip(rgb_out, 0, 255), a_out * 255]).astype(np.uint8), "RGBA")
inner = img.resize((int(S * 0.72), int(S * 0.72)), Image.LANCZOS)
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
img.alpha_composite(inner, (int(S * 0.14), int(S * 0.15)))
for size, name in [(300, "main"), (140, "hotbar"), (152, "low"), (72, "lowhotbar")]:
    small = img.resize((size, size), Image.LANCZOS)
    small.save(f"{out}/{name}.png")
    small.save(f"{out}/{name}.DDS", pixel_format="DXT5")
print("ok")
