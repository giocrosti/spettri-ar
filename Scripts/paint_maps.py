"""Dove va la vernice su ogni arma, e come ci si avvolge il motivo:

    python Scripts/paint_maps.py <cartella modelli>/pezzi [armi]
    python Scripts/paint_maps.py <cartella modelli>/pezzi --prova <cartella> [armi] [vernici]

Si verniciano solo alcuni pezzi: canna, slitte, viti, caricatore e meccanica restano com'erano, o
l'arma sembrerebbe immersa nel colore. Per ogni pelle scrive in Resources/WeaponPaint:
  <arma>_Skin<n>.jpg   rosso = rilievo da lasciare sopra la vernice, verde = quanta vernice c'e'
  <arma>_Skin<n>.wrap  i triangoli verniciati: posto nella texture e posto sull'arma vista di fianco
Il gioco ne fa la texture finale (PaintShop in Core); `--prova` la compone allo stesso modo qui, per
i disegni del negozio.
"""
import io
import json
import struct
import sys
import zipfile
import zlib
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from Scripts.pack_weapons import BRANDS, branded

OUT = ROOT / "Resources" / "WeaponPaint"
ORDER = ("Body", "Slide", "Bolt", "Magazine", "Trigger", "Irons")
SIZE = 1024
# Quanto e' lunga la pellicola del motivo, in metri: sulle pistole piu' corta, o si vedrebbe una macchia sola.
FILM = {"p9": .30, "m45": .30, "lx1": .32}
FILM_LONG = .56
# I pezzi da verniciare: numero d'ordine per superficie (vedi `pieces`), ed eventualmente il gruppo e il tono
# della texture originale. Il tono separa i pezzi che nel modello sono fusi insieme.
PARTS = {
    "p9": [(0, "Slide", None), (3, None, None), ("mirror", 3, None)],
    "m45": [(0, "Slide", None), (4, None, None), ("mirror", 4, None)],
    "ar556": [(i, None, None) for i in (2, 3, 4, 5, 9, 10, 0)],
    "ak762": [(i, None, None) for i in (0, 3, 5, 6, 21)],
    "smg9": [(i, None, None) for i in (1, 2, 3)],
    "pdw57": [(i, None, None) for i in (0, 6)],
    "sg12": [(3, None, None), (0, None, "dark")],
    "sr8": [(i, None, None) for i in (0, 1, 9, 13, 29)],
    "mg5": [(i, None, None) for i in (0, 1, 2)],
    "lx1": [(i, None, None) for i in (1, 4)],
    "lxc": [(i, None, None) for i in (0, 1)],
    "gl40": [(i, None, None) for i in (1, 2, 3)],
    "tz9": [(i, None, "purple") for i in (0, 1, 2, 5, 10, 32)],
    "vx6": [(i, None, None) for i in (1, 12, 23)],
}
# Ruvidita', metallo, luce: come WeaponPaint.finish.
FINISH = {"black": (.40, .30, 0), "sand": (.74, 0, 0), "forest": (.74, 0, 0), "snow": (.68, 0, 0),
          "blood": (.30, .10, 0), "ecto": (.18, .25, 0), "phosphor": (.44, .10, 1.4), "gold": (.26, 1, 0)}


def load(folder, name):
    source = np.load(folder / f"{name}.npz")
    alias = json.loads((folder / f"{name}.json").read_text())["alias"]
    P, UV, M, K = [], [], [], []
    for key in ORDER:
        if f"{key}.P" not in source: continue
        P.append(source[f"{key}.P"].astype(float))
        UV.append(source[f"{key}.UV"].astype(float))
        used = source[f"{key}.names"][source[f"{key}.M"]]
        M += [alias[m] for m in used]
        K += [key] * len(used)
    return np.concatenate(P), np.concatenate(UV), np.array(M), np.array(K)


def welded(P):
    _, index = np.unique(np.round(P.reshape(-1, 3) / 2e-4).astype(int), axis=0, return_inverse=True)
    return index.ravel().reshape(-1, 3)


def pieces(P):
    """Pezzi staccati, numerati dal piu' esteso: 0 e' quasi sempre il corpo."""
    index = welded(P)
    count = index.max() + 1
    graph = coo_matrix((np.ones(len(index) * 2), (np.r_[index[:, 0], index[:, 1]], np.r_[index[:, 1], index[:, 2]])), (count, count))
    tag = connected_components(graph, False)[1][index[:, 0]]
    area = np.bincount(tag, np.linalg.norm(np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]), axis=1))
    rank = np.empty(len(area), int)
    rank[np.argsort(-area, kind="stable")] = np.arange(len(area))
    return rank[tag]


def original(name, skin, key):
    with zipfile.ZipFile(ROOT / "Resources" / "Weapons" / f"{name}.usdz") as box:
        path = f"textures/{skin}_{key}.jpg"
        return Image.open(io.BytesIO(box.read(path))) if path in box.namelist() else None


def chosen(name, P, UV, M, K):
    """Un sì o un no per triangolo, e il tono richiesto a chi e' fuso con pezzi da non toccare."""
    tag, center = pieces(P), P.mean(1)
    result, tone = np.zeros(len(P), bool), np.full(len(P), "", object)
    for which, group, filter in PARTS[name]:
        if which == "mirror":
            # La guancia dall'altra parte dell'impugnatura: stesso ingombro, x opposta.
            here = center[tag == group].mean(0) * [-1, 1, 1]
            tags = [t for t in np.unique(tag) if t != group and np.linalg.norm(center[tag == t].mean(0) - here) < .006 and (tag == t).sum() > 30]
            hit = np.isin(tag, tags)
        else: hit = tag == which
        if group and which != "mirror": hit &= K == group
        hit &= np.char.startswith(M.astype(str), "Skin")
        result |= hit
        if filter: tone[hit] = filter
    return result, tone


def triangles(uv, size):
    """Per ogni triangolo i punti di texture che copre: indici e coordinate baricentriche, anche poco fuori dal bordo."""
    for t, corner in enumerate(uv):
        corner = corner - np.floor(corner.min(0))
        x, y = corner[:, 0] * size - .5, (1 - corner[:, 1]) * size - .5
        area = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
        if abs(area) < 1e-7: continue
        gx, gy = np.meshgrid(np.arange(int(np.floor(x.min())) - 2, int(np.ceil(x.max())) + 3), np.arange(int(np.floor(y.min())) - 2, int(np.ceil(y.max())) + 3))
        b = ((gx - x[0]) * (y[2] - y[0]) - (gy - y[0]) * (x[2] - x[0])) / area
        c = ((gy - y[0]) * (x[1] - x[0]) - (gx - x[0]) * (y[1] - y[0])) / area
        a = 1 - b - c
        # Distanza in punti dal lato opposto a ogni vertice: positiva dentro.
        long = np.hypot(np.roll(x, -1) - np.roll(x, 1), np.roll(y, -1) - np.roll(y, 1))
        edge = np.minimum(np.minimum(a * abs(area) / long[0], b * abs(area) / long[1]), c * abs(area) / long[2])
        near = edge > -2.5
        yield t, gx[near] % size, gy[near] % size, a[near], b[near], c[near], edge[near]


def ridges(P):
    """Altezza in millimetri di ogni vertice sul lato opposto, infinita se quel lato non e' uno spigolo vivo."""
    index = welded(P)
    normal = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    double = np.linalg.norm(normal, axis=1)
    normal /= np.maximum(double, 1e-12)[:, None]
    sides = {}
    for t, (i, j, k) in enumerate(index.tolist()):
        for corner, pair in enumerate(((j, k), (k, i), (i, j))): sides.setdefault(tuple(sorted(pair)), []).append((t, corner))
    height = np.full((len(P), 3), np.inf)
    center = P.mean(1)
    for owners in sides.values():
        if len(owners) != 2: continue
        (s, a), (t, b) = owners
        if normal[s] @ normal[t] > .82 or normal[s] @ (center[t] - center[s]) > 0: continue
        for u, corner in owners:
            length = np.linalg.norm(P[u, (corner + 1) % 3] - P[u, (corner + 2) % 3])
            height[u, corner] = double[u] / max(length, 1e-9) * 1000
    return height


def build(folder, name):
    P, UV, M, K = load(folder, name)
    paint, tone = chosen(name, P, UV, M, K)
    film = FILM.get(name, FILM_LONG)
    # Il motivo si legge di fianco; sopra e sotto continua, perche' la larghezza si somma all'altezza.
    place = np.stack([P[..., 2] / film, -(P[..., 1] - np.abs(P[..., 0])) / film * 2], -1)
    height = ridges(P)
    for skin in sorted(set(M[paint])):
        on = np.flatnonzero(paint & (M == skin))
        # Prima il lato sinistro, quello che si vede giocando: l'altro spesso usa gli stessi punti.
        on = on[np.argsort(P[on].mean(1)[:, 0] > 0, kind="stable")]
        base = np.asarray(original(name, skin, "base").convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)).astype(np.float32) / 255
        light = base @ np.array([.30, .59, .11], np.float32)
        cover, taken, chip = np.zeros((SIZE, SIZE), np.float32), np.zeros((SIZE, SIZE), bool), np.full((SIZE, SIZE), 9., np.float32)
        off = np.flatnonzero(~paint & (M == skin))
        for t, x, y, a, b, c, edge in triangles(UV[off], SIZE): taken[y[edge > 0], x[edge > 0]] = True
        inside = np.zeros((SIZE, SIZE), bool)
        for t, x, y, a, b, c, edge in triangles(UV[on], SIZE):
            solid = edge > -.5
            inside[y[solid], x[solid]] = True
            cover[y, x] = np.maximum(cover[y, x], 1)
            h = height[on[t]]
            if np.isfinite(h).any():
                far = np.min([side * tall for side, tall in zip((a, b, c), h) if np.isfinite(tall)], axis=0)
                chip[y, x] = np.minimum(chip[y, x], np.maximum(far, 0))
        shared = (inside & taken).sum() / max(1, inside.sum())
        cover[taken & ~inside] = 0
        # Rilievo: graffi, giunti e ombre si leggono dal contrasto col circondario, non dal tono.
        around = gaussian_filter(light, 30, mode="wrap") + .07
        relief = np.clip((light + .07) / around, .30, 1.6) ** .75
        # Consumo: sugli spigoli la vernice salta a scaglie, e dove l'originale era graffiato si vede il graffio.
        rng = np.random.default_rng(12)
        grain = gaussian_filter(rng.random((SIZE, SIZE)).astype(np.float32), 1.6, mode="wrap")
        broad = gaussian_filter(rng.random((SIZE, SIZE)).astype(np.float32), 14, mode="wrap")
        grain = (grain - grain.mean()) / grain.std(); broad = (broad - broad.mean()) / broad.std()
        lost = np.clip((.30 + .16 * grain + .16 * broad - chip) / .12, 0, 1)
        scratch = np.clip((relief - 1.32) / .16, 0, 1) * np.clip(.6 + .5 * broad, 0, 1)
        mask = cover * (1 - np.maximum(lost, scratch))
        kinds = set(tone[on])
        if "dark" in kinds: mask *= np.clip((.27 - gaussian_filter(light, 3)) / .05, 0, 1)
        if "purple" in kinds: mask *= np.clip((base[..., 2] - base[..., 1] - .10) / .08, 0, 1)
        # I medaglioni dell'impugnatura sono lisci: verniciati d'oro rifletterebbero un tondo nero.
        discs = [mark for mark in BRANDS.get(name, []) if len(mark) > 3]
        if discs: mask[branded(name, P[on], UV[on], SIZE, discs)] = 0
        mask = gaussian_filter(mask, .6)
        Image.fromarray((np.dstack([np.clip(relief / 1.6, 0, 1), mask, np.zeros_like(mask)]) * 255 + .5).astype(np.uint8)).save(OUT / f"{name}_{skin}.jpg", quality=84, subsampling=0)
        wrap(OUT / f"{name}_{skin}.wrap", UV[on], place[on])
        print("VERNICE", name, skin, len(on), "triangoli, coperto", f"{(mask > .5).sum() / max(1, (cover > 0).sum()):.0%}", f"condiviso {shared:.1%}",
              *(f"{(OUT / f'{name}_{skin}.{e}').stat().st_size // 1000} kB" for e in ("jpg", "wrap")))
    mark(name, P, paint)


def wrap(path, uv, place):
    """Vertici in sedicesimi di bit, compressi: posto nella texture (y verso il basso) e posto sulla pellicola."""
    uv = uv - np.floor(uv.min(1, keepdims=True))
    uv = np.stack([uv[..., 0], 1 - uv[..., 1]], -1)
    low, high = place.reshape(-1, 2).min(0), place.reshape(-1, 2).max(0)
    # Una texture ripetuta puo' passare il bordo: si tiene un giro di margine da ogni parte.
    a = np.round((uv + 1) / 3 * 65535).clip(0, 65535)
    b = np.round((place - low) / (high - low) * 65535)
    rows = np.concatenate([a, b], -1).astype("<u2").reshape(-1, 12)
    _, first = np.unique(rows[:, [0, 1, 4, 5, 8, 9]], axis=0, return_index=True)
    rows = rows[np.sort(first)]
    points, index = np.unique(rows.reshape(-1, 4), axis=0, return_inverse=True)
    if len(points) > 65535: raise ValueError(f"{path.name}: troppi vertici")
    body = points.astype("<u2").tobytes() + index.ravel().astype("<u2").tobytes()
    packed = zlib.compress(body, 9)[2:-4]      # senza cornice: e' il formato che legge Foundation
    path.write_bytes(struct.pack("<2I4f", len(points), len(rows), *low, *high) + packed)


def mark(name, P, paint):
    """Nella sagoma del simulatore le facce verniciate hanno il rosso alzato di 8: li' il gioco mette il motivo."""
    path = ROOT / "Resources" / "Weapons" / f"{name}_simulator.bin"
    data, offset = bytearray(path.read_bytes()), 0
    with zipfile.ZipFile(ROOT / "Resources" / "Weapons" / f"{name}.usdz") as box: layer = box.read(f"{name}.usda").decode("ascii")
    tree = cKDTree(P.mean(1))
    while offset < len(data):
        label = bytes(data[offset:offset + 16]).rstrip(b"\0").decode()
        count = struct.unpack_from("<I", data, offset + 16)[0]
        faces = np.frombuffer(data, "<f4", count * 12, offset + 20).reshape(-1, 12).copy()
        faces[:, 9] = np.where(faces[:, 9] >= 8, faces[:, 9] - 8, faces[:, 9])
        if not label.startswith("Add"):
            at = layer.split(f'def Xform "{label}"')[1].split("xformOp:translate = (")[1].split(")")[0]
            center = faces[:, :9].reshape(-1, 3, 3).mean(1) + np.array([float(v) for v in at.split(",")])
            _, near = tree.query(center, k=5)
            faces[paint[near].mean(1) > .5, 9] += 8
        data[offset + 20:offset + 20 + count * 48] = faces.astype("<f4").tobytes()
        offset += 20 + count * 48
    path.write_bytes(data)


@lru_cache(maxsize=1)
def unwrap(name, skin, size):
    """Per ogni punto della texture, il suo posto sulla pellicola; e dove un posto c'e'."""
    raw = (OUT / f"{name}_{skin}.wrap").read_bytes()
    count, faces, x0, y0, x1, y1 = struct.unpack_from("<2I4f", raw)
    body = zlib.decompress(raw[24:], -15)
    points = np.frombuffer(body, "<u2", count * 4).reshape(-1, 4) / 65535
    index = np.frombuffer(body, "<u2", faces * 3, count * 8).reshape(-1, 3)
    uv = points[index][..., :2] * 3 - 1
    place = points[index][..., 2:] * [x1 - x0, y1 - y0] + [x0, y0]
    spot, best = np.zeros((size, size, 2), np.float32), np.full((size, size), -9., np.float32)
    for t, x, y, a, b, c, edge in triangles(np.stack([uv[..., 0], 1 - uv[..., 1]], -1), size):
        level = np.minimum(edge, 0)
        win = level > best[y, x]
        x, y = x[win], y[win]
        best[y, x] = level[win]
        spot[y, x] = a[win, None] * place[t, 0] + b[win, None] * place[t, 1] + c[win, None] * place[t, 2]
    return spot, best > -9


def compose(name, skin, paint, size):
    """La stessa ricetta di PaintShop.swift: colore, ruvidita', metallo e luce."""
    spot, known = unwrap(name, skin, size)
    pattern = np.asarray(Image.open(OUT / f"pattern_{paint}.jpg")).astype(np.float32) / 255
    h, w = pattern.shape[:2]
    at = [spot[..., 1] * h - .5, spot[..., 0] * w - .5]
    film = np.stack([map_coordinates(pattern[..., i], at, order=1, mode="grid-wrap") for i in range(3)], -1)
    def fit(image, mode): return np.asarray(image.convert(mode).resize((size, size), Image.BILINEAR)).astype(np.float32) / 255
    guide = fit(Image.open(OUT / f"{name}_{skin}.jpg"), "RGB")
    mask = guide[..., 1] * known
    rough, metal, glow = FINISH[paint]
    shade = film @ np.array([.30, .59, .11], np.float32)
    def over(under, value): return under + (value - under) * (mask if under.ndim == 2 else mask[..., None])
    result = {"base": over(fit(original(name, skin, "base"), "RGB"), np.clip(film * (guide[..., :1] * 1.6), 0, 1)),
              "rough": over(fit(original(name, skin, "rough"), "L"), np.clip(rough * (1.25 - .5 * shade), 0, 1)),
              "metal": over(fit(original(name, skin, "metal"), "L"), np.full((size, size), metal, np.float32))}
    if glow: result["glow"] = film * film * mask[..., None]
    return {k: Image.fromarray((np.clip(v, 0, 1) * 255 + .5).astype(np.uint8)) for k, v in result.items()}


def main():
    folder, *rest = sys.argv[1:]
    trial = Path(rest[1]) if rest[:1] == ["--prova"] else None
    asked = rest[2 if trial else 0:]
    names, paints = [n for n in asked if n in PARTS] or list(PARTS), [n for n in asked if n in FINISH] or list(FINISH)
    OUT.mkdir(exist_ok=True)
    for name in names:
        if not trial: build(Path(folder), name); continue
        for path in sorted(OUT.glob(f"{name}_Skin*.wrap")):
            skin = path.stem.split("_")[1]
            size = min(2048, original(name, skin, "base").width)
            for paint in paints:
                for key, image in compose(name, skin, paint, size).items(): image.save(trial / f"{name}_{skin}_{paint}_{key}.jpg", quality=92)


if __name__ == "__main__": main()
