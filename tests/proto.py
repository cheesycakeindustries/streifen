"""Prototyp der Umrechnung für die App „Streifen“ (Vorlage für Swift).
Bildkoordinaten: x nach rechts, y nach unten, Strahl z nach vorn."""
import numpy as np
from math import radians, sin, cos, tan, atan, asin, sqrt, pi

def r_mm(theta, f, model):  # Abstand von der Bildmitte in mm für den Winkel theta zur Achse
    return 2 * f * np.sin(theta / 2) if model == "equisolid" else f * theta

def theta_from_r(r, f, model):
    return 2 * np.arcsin(np.clip(r / (2 * f), -1, 1)) if model == "equisolid" else r / f

def plan(W, H, s):
    """Ausgabegröße und Maßstab. s: Einstellungen (dict)."""
    p = s["sensor"] / max(W, H)             # mm pro Quellpixel
    hf = radians(s["hfov"])
    fp = s["f"] / p                         # Quellpixel pro Radiant in der Bildmitte
    proj = s["proj"]
    if proj == "zyl": wo = fp * hf
    elif proj == "rect": wo = 2 * fp * tan(hf / 2)
    elif proj == "panini": wo = fp * 2 * 2 * tan(hf / 4)
    else: wo = 2 * r_mm(hf / 2, s["f"], s["model"]) / p
    wo = min(wo, 1.6 * max(W, H))
    wo = int(np.floor(wo + 0.5)); ho = int(np.floor(wo / s["aspect"] + 0.5))
    return wo, ho, p

def source_coords(W, H, s, wo, ho, p):
    u, v = np.meshgrid(np.arange(wo) + 0.5, np.arange(ho) + 0.5)
    cxo, cyo = wo / 2, ho / 2
    hf = radians(s["hfov"])
    shift = s["shift"]                      # Anteil der Ausgabehöhe, + = Ausschnitt tiefer
    du = u - cxo; dv = v - cyo + shift * ho

    def to_src(x, y, z):
        # Neigung (um x) und Drehung (um z)
        b = radians(s["pitch"]); a = radians(s["roll"])
        y, z = y * cos(b) - z * sin(b), y * sin(b) + z * cos(b)
        x, y = x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)
        n = np.sqrt(x * x + y * y + z * z)
        th = np.arccos(np.clip(z / n, -1, 1))
        psi = np.arctan2(y, x)
        r = r_mm(th, s["f"], s["model"]) / p
        return W / 2 + r * np.cos(psi), H / 2 + r * np.sin(psi)

    # Fisheye behalten: Ausgabe ist selbst ein Fisheye, Rand = halber Bildwinkel
    k = r_mm(hf / 2, s["f"], s["model"]) / p / (wo / 2)       # Quellpx pro Ausgabepx
    rr = np.sqrt(du * du + dv * dv) * k * p                    # mm
    th = theta_from_r(rr, s["f"], s["model"]); ps = np.arctan2(dv, du)
    fx, fy = to_src(np.sin(th) * np.cos(ps), np.sin(th) * np.sin(ps), np.cos(th))

    proj = s["proj"]
    if proj == "fish":
        return fx, fy
    if proj == "zyl":
        sc = wo / hf
        lon = du / sc; h = dv / sc
        px, py = to_src(np.sin(lon), h, np.cos(lon))
    elif proj == "rect":
        sc = (wo / 2) / tan(hf / 2)
        px, py = to_src(du / sc, dv / sc, np.ones_like(du))
    else:  # Panini (d = 1)
        sc = (wo / 2) / (2 * tan(hf / 4))
        x = du / sc; y = dv / sc
        lon = 2 * np.arctan(x / 2); S = 2 / (1 + np.cos(lon))
        px, py = to_src(np.sin(lon), y / S, np.cos(lon))
    t = s["strength"]
    return fx + (px - fx) * t, fy + (py - fy) * t

def sample(img, sx, sy):
    H, W = img.shape[:2]
    x0 = np.floor(sx - 0.5).astype(int); y0 = np.floor(sy - 0.5).astype(int)
    ax = (sx - 0.5) - x0; ay = (sy - 0.5) - y0
    ok = (x0 >= 0) & (y0 >= 0) & (x0 + 1 < W) & (y0 + 1 < H)
    x0c = np.clip(x0, 0, W - 2); y0c = np.clip(y0, 0, H - 2)
    a = img[y0c, x0c]; b = img[y0c, x0c + 1]; c = img[y0c + 1, x0c]; d = img[y0c + 1, x0c + 1]
    ax = ax[..., None]; ay = ay[..., None]
    out = (a * (1 - ax) + b * ax) * (1 - ay) + (c * (1 - ax) + d * ax) * ay
    out[~ok] = 0
    return out

def synthetic(W=1800, H=1200, f=16.0, model="equisolid", sensor=36.0):
    """Künstliches Fisheye-Bild: senkrechte Linien alle 15° Azimut (rot), Horizont (blau),
    waagerechte Linien auf einer Wand 5 m voraus (grün)."""
    p = sensor / W
    u, v = np.meshgrid(np.arange(W) + 0.5, np.arange(H) + 0.5)
    dx = (u - W / 2) * p; dy = (v - H / 2) * p
    r = np.sqrt(dx * dx + dy * dy)
    th = theta_from_r(r, f, model); ps = np.arctan2(dy, dx)
    x = np.sin(th) * np.cos(ps); y = np.sin(th) * np.sin(ps); z = np.cos(th)
    lon = np.degrees(np.arctan2(x, z)); el = np.degrees(np.arctan2(-y, np.sqrt(x * x + z * z)))
    img = np.full((H, W, 3), 235.0)
    img[np.abs(((lon + 7.5) % 15) - 7.5) < 0.35] = (200, 30, 30)
    img[np.abs(el) < 0.3] = (30, 30, 200)
    return img

def settings(args):
    s = dict(sensor=36.0, f=16.0, model="equisolid", hfov=120, aspect=65 / 24,
             shift=0.0, pitch=0.0, roll=0.0, strength=1.0, proj="zyl")
    for a in args:
        k, v = a.split("=", 1)
        s[{"strength": "strength", "hfov": "hfov", "aspect": "aspect", "shift": "shift", "pitch": "pitch",
           "roll": "roll", "f": "f", "sensor": "sensor"}.get(k, k)] = v if k in ("proj", "model") else float(v)
    return s

if __name__ == "__main__":
    # proto.py fish <aus.png>                     künstliches Fisheye
    # proto.py ref <ein.png> <aus.png> [k=v ...]  Referenz-Umrechnung
    # proto.py compare <a.png> <b.png>            Abweichung zweier Bilder
    # proto.py check <zyl.png>                    senkrechte Linien gerade?
    import sys
    from PIL import Image
    cmd = sys.argv[1]
    if cmd == "fish":
        Image.fromarray(synthetic().astype(np.uint8)).save(sys.argv[2])
    elif cmd == "ref":
        src = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(float)
        H, W = src.shape[:2]
        s = settings(sys.argv[4:])
        wo, ho, p = plan(W, H, s)
        sx, sy = source_coords(W, H, s, wo, ho, p)
        Image.fromarray(np.clip(np.round(sample(src, sx, sy)), 0, 255).astype(np.uint8)).save(sys.argv[3])
        print(f"Referenz {wo}x{ho}")
    elif cmd == "compare":
        a = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(float)
        b = np.asarray(Image.open(sys.argv[3]).convert("RGB")).astype(float)
        if a.shape != b.shape:
            print("Größe verschieden", a.shape, b.shape); sys.exit(1)
        d = np.abs(a - b)
        bad = (d.max(axis=2) > 40).mean()
        print(f"{a.shape[1]}x{a.shape[0]}: mittlere Abweichung {d.mean():.3f}, Pixel mit großer Abweichung {bad*100:.3f} %")
        sys.exit(0 if d.mean() < 1.5 and bad < 0.002 else 1)
    elif cmd == "check":
        out = np.asarray(Image.open(sys.argv[2]).convert("RGB")).astype(float)
        ho = out.shape[0]
        red = (out[..., 0] > 150) & (out[..., 1] < 80)
        cols = []
        for row in (int(ho * 0.2), int(ho * 0.4), int(ho * 0.8)):
            xs = np.where(red[row])[0]
            groups = np.split(xs, np.where(np.diff(xs) > 3)[0] + 1)
            cols.append([g.mean() for g in groups if len(g)])
        n = min(map(len, cols))
        dev = max(abs(cols[0][i] - cols[2][i]) for i in range(n))
        print(f"{n} senkrechte Linien, größte Abweichung oben/unten {dev:.2f} px")
        sys.exit(0 if n >= 7 and dev < 1.5 else 1)
