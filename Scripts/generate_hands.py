#!/usr/bin/env python3
"""Genera il guanto che impugna le armi: Resources/Weapons/hand.bin.

La forma e' un campo di distanza (falangi, palmo, polso fusi insieme) trasformato in
superficie una volta sola, con le dita distese. Le pose nascono piegando quella
superficie sulle ossa: stessi vertici in tutte, quindi l'app passa dall'una all'altra
con una media, senza scheletro ne' file di terzi.

Mano destra: dita verso -z, palmo verso -x, pollice verso +y, polso nell'origine.
La sinistra e' la stessa allo specchio.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import struct

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Resources" / "Weapons"
POSES = ("trigger", "clasp", "cup", "open")
# Colore, metallo, ruvidita', luce. Lo stesso ordine di HandModel.swift.
PARTS = {"glove": ((0.050, 0.047, 0.045), 0.0, 0.72, (0, 0, 0)),
         "plate": ((0.105, 0.120, 0.135), 0.35, 0.42, (0, 0, 0)),
         "sleeve": ((0.085, 0.110, 0.150), 0.0, 0.92, (0, 0, 0)),
         "accent": ((0.42, 0.66, 0.80), 0.0, 0.45, (0.05, 0.10, 0.13))}

KNUCKLES = np.array([[0.002, 0.030, -0.086], [0.004, 0.010, -0.091], [0.002, -0.010, -0.087], [-0.002, -0.029, -0.078]])
LENGTHS = np.array([[0.043, 0.026, 0.021], [0.047, 0.030, 0.022], [0.044, 0.028, 0.022], [0.034, 0.021, 0.020]])
RADII = np.array([[0.0106, 0.0098, 0.0090, 0.0078], [0.0108, 0.0100, 0.0092, 0.0080],
                  [0.0104, 0.0096, 0.0088, 0.0077], [0.0094, 0.0086, 0.0079, 0.0070]])
THUMB_RADII = (0.0150, 0.0125, 0.0108, 0.0086)
FAN = (8, 2, -4, -12)
REST = {"curl": [(8, 14, 10)] * 4, "fan": FAN,
        "thumb": [(-0.010, 0.022, -0.020), (-0.028, 0.044, -0.048), (-0.036, 0.057, -0.078), (-0.040, 0.063, -0.101)],
        "arm": (0, 0, 1)}
SHAPES = {
    # Impugnatura a pistola: tre dita attorno al calcio, indice sul grilletto, pollice disteso.
    "trigger": {"curl": [(10, 42, 34), (32, 82, 58), (34, 84, 58), (36, 84, 56)], "fan": (3, 1, -1, -3),
                "thumb": [(-0.012, 0.022, -0.026), (-0.034, 0.042, -0.056), (-0.050, 0.044, -0.086), (-0.054, 0.038, -0.109)],
                "arm": (0.10, -0.42, 0.90)},
    # Pugno attorno al caricatore.
    "clasp": {"curl": [(34, 74, 48), (36, 78, 50), (38, 78, 50), (40, 78, 50)], "fan": (3, 1, -1, -3),
              "thumb": [(-0.012, 0.022, -0.026), (-0.036, 0.040, -0.052), (-0.058, 0.040, -0.074), (-0.066, 0.034, -0.096)],
              "arm": (0.05, -0.25, 0.96)},
    # Astina appoggiata sul palmo, dita che salgono sul lato opposto.
    "cup": {"curl": [(30, 48, 26), (32, 50, 28), (33, 50, 28), (35, 50, 28)], "fan": (5, 1, -2, -6),
            "thumb": [(-0.012, 0.024, -0.020), (-0.034, 0.046, -0.036), (-0.060, 0.056, -0.040), (-0.082, 0.058, -0.040)],
            "arm": (0.68, -0.62, 0.39)},
    "open": {"curl": [(14, 26, 18), (17, 30, 20), (20, 34, 22), (24, 38, 24)], "fan": (7, 2, -3, -9),
             "thumb": [(-0.010, 0.022, -0.020), (-0.030, 0.044, -0.046), (-0.044, 0.056, -0.072), (-0.054, 0.060, -0.093)],
             "arm": (0.05, -0.15, 0.98)},
}


# Dove sta la mano su ogni arma: (palmo, pollice, punto dell'arma, punto della mano che lo tocca).
FIST, CUPPED = (-0.030, 0, -0.100), (-0.020, 0.002, -0.062)


def grip(*at):
    return (-1, 0, 0), (0, 0.97, -0.24), at, FIST


def rest(*at):
    return (0.50, 0.84, 0.10), (-0.42, 0.22, -0.88), at, CUPPED


def flank(*at):
    """Di lato, dove il caricatore non sta sotto."""
    return (0.88, -0.47, 0), (0, 0.1, 1), at, FIST


def pull(*at):
    return (1, 0, 0), (0, 0.90, 0.42), at, FIST


PLACES = {
    "p9": {"right": grip(0, -0.064, 0.028), "magazine": pull(0, -0.130, 0.040)},
    "m45": {"right": grip(0, -0.064, 0.028), "magazine": pull(0, -0.142, 0.040)},
    "lx1": {"right": grip(0, -0.068, 0.030), "magazine": pull(0, -0.122, 0.056)},
    "lxc": {"right": grip(0, -0.074, 0.070), "support": rest(0, -0.046, -0.190), "magazine": pull(-0.002, -0.085, -0.070)},
    "smg9": {"right": grip(0, -0.074, 0.070), "support": rest(0, -0.018, -0.160), "magazine": pull(0, -0.115, -0.068)},
    "ar556": {"right": grip(0, -0.074, 0.070), "support": rest(0, -0.022, -0.200), "magazine": pull(0, -0.125, -0.060)},
    "ak762": {"right": grip(0, -0.074, 0.070), "support": rest(0, -0.034, -0.205), "magazine": pull(0, -0.125, -0.092)},
    # Il caricatore sta sopra: la mano lo prende di lato, con le dita oltre il bordo.
    "pdw57": {"right": grip(0, -0.070, -0.060), "support": rest(0, -0.034, -0.178),
              "magazine": ((0.88, -0.47, 0), (0, 0.1, 1), (0, 0.050, -0.055), FIST)},
    "sg12": {"right": grip(0, -0.074, 0.070), "support": rest(0, -0.032, -0.300), "magazine": pull(0, -0.040, -0.110)},
    "gl40": {"right": grip(0, -0.074, 0.042), "support": rest(0, -0.020, -0.165), "magazine": flank(-0.012, 0.048, -0.020)},
    "tz9": {"right": grip(0, -0.086, 0.074), "support": rest(0, -0.128, -0.270), "magazine": flank(-0.030, -0.048, -0.130)},
    "mg5": {"right": grip(0, -0.074, 0.034), "support": rest(0, -0.048, -0.250), "magazine": pull(-0.010, -0.130, -0.100)},
    # La maniglia davanti si impugna da dietro, col braccio che torna in basso verso chi spara.
    "vx6": {"right": grip(0, -0.074, 0.070), "support": ((0, -0.50, -0.85), (1, 0, 0), (-0.004, -0.018, -0.262), FIST),
            "magazine": pull(-0.020, -0.300, -0.110)},
    "sr8": {"right": grip(0, -0.074, 0.063), "support": rest(0, -0.098, -0.270), "magazine": flank(-0.016, -0.004, -0.086)},
}


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def frame(origin, forward, side):
    """Assi di un osso: z lungo l'osso, y il piu' vicino possibile a `side`."""
    z = unit(forward)
    y = unit(np.asarray(side, float) - z * np.dot(side, z))
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2], m[:3, 3] = np.cross(y, z), y, z, origin
    return m


def skeleton(shape):
    """Ossa come (matrice, lunghezza). Ordine: palmo, avambraccio, 4 x 3 falangi, 3 del pollice."""
    bones = [(np.eye(4), 0.0), (frame((0, 0, 0.012), shape["arm"], (0, 1, 0)), 0.25)]
    for knuckle, lengths, curls, fan in zip(KNUCKLES, LENGTHS, shape["curl"], shape["fan"]):
        joint, bend, f = knuckle.copy(), 0.0, np.radians(fan)
        side = np.array([0, np.cos(f), np.sin(f)])
        for length, curl in zip(lengths, curls):
            bend += np.radians(curl)
            ahead = np.array([0, np.sin(f), -np.cos(f)])
            direction = np.array([-1.0, 0, 0]) * np.sin(bend) + ahead * np.cos(bend)
            bones.append((frame(joint, direction, side), length))
            joint = joint + direction * length
    thumb = np.array(shape["thumb"], float)
    for a, b in zip(thumb, thumb[1:]):
        bones.append((frame(a, b - a, (-0.5, 0.2, 0.4)), np.linalg.norm(b - a)))
    return bones


def cone(p, a, b, ra, rb):
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * ab, axis=-1) - (ra + (rb - ra) * t)


def blend(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


def limbs():
    """Segmenti (a, b, raggio a, raggio b, osso) nella posa distesa."""
    bones, out = skeleton(REST), []
    for finger in range(4):
        for part in range(3):
            m, length = bones[2 + finger * 3 + part]
            out.append((m[:3, 3], m[:3, 3] + m[:3, 2] * length, RADII[finger][part], RADII[finger][part + 1], 2 + finger * 3 + part))
    for part in range(3):
        m, length = bones[14 + part]
        out.append((m[:3, 3], m[:3, 3] + m[:3, 2] * length, THUMB_RADII[part], THUMB_RADII[part + 1], 14 + part))
    return out


def glove(p):
    palm = np.full(p.shape[:-1], 1.0)
    # Metacarpi piu' il cuscino del pollice e quello del mignolo: insieme fanno un palmo, non una scatola.
    for knuckle, radius in zip(KNUCKLES, (0.0132, 0.0134, 0.0130, 0.0122)):
        start = np.array([0.0, knuckle[1] * 0.62, -0.006])
        palm = blend(palm, cone(p, start, knuckle, 0.0165, radius), 0.010)
    palm = blend(palm, cone(p, np.array([-0.012, -0.018, -0.012]), np.array([-0.011, -0.024, -0.058]), 0.013, 0.011), 0.012)
    palm = blend(palm, cone(p, np.array([-0.010, 0.012, -0.012]), np.array([-0.018, 0.032, -0.042]), 0.0155, 0.013), 0.012)
    q = (p - np.array([0, 0, 0.022])) * np.array([1.18, 0.92, 1])
    wrist = np.maximum(np.hypot(q[..., 0], q[..., 1]) - 0.0265 - 0.05 * np.clip(q[..., 2], -0.02, 0.03), np.abs(q[..., 2]) - 0.030)
    body = blend(palm, wrist, 0.014)
    fingers = np.full(p.shape[:-1], 1.0)
    for finger in range(4):
        one = np.full(p.shape[:-1], 1.0)
        for a, b, ra, rb, bone in limbs()[finger * 3:finger * 3 + 3]:
            one = np.minimum(one, cone(p, a, b, ra, rb))
            # Nocche appena sporgenti: e' il dettaglio che fa leggere un dito e non un tubo.
            one = blend(one, np.linalg.norm(p - a - np.array([0.0022, 0, 0]), axis=-1) - ra * 0.98, 0.003)
        fingers = np.minimum(fingers, one)
    thumb = np.full(p.shape[:-1], 1.0)
    for a, b, ra, rb, bone in limbs()[12:]:
        thumb = blend(thumb, cone(p, a, b, ra, rb), 0.004)
    body = blend(body, fingers, 0.0055)
    body = blend(body, thumb, 0.009)
    # Cuciture trasversali vicino alle punte e sul dorso.
    for a, b, ra, rb, bone in limbs():
        if bone in (4, 7, 10, 13, 16):
            along = (p - a) @ unit(b - a)
            near = cone(p, a, b, ra, rb) < 0.004
            body = np.where(near, body + 0.0010 * np.exp(-((along - 0.003) / 0.0016) ** 2), body)
    return body


def surface(field, low, high, step):
    """Reti di superficie: un vertice per cella attraversata, una faccia per spigolo attraversato."""
    axes = [np.arange(a, b + step, step) for a, b in zip(low, high)]
    grid = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    v = field(grid)
    inside = v < 0
    cells = tuple(s - 1 for s in v.shape)
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    cut = lambda a, c: a[c[0]:c[0] + cells[0], c[1]:c[1] + cells[1], c[2]:c[2] + cells[2]]
    total, count = np.zeros(cells + (3,)), np.zeros(cells)
    for a in corners:
        for axis in range(3):
            if a[axis]:
                continue
            b = tuple(1 if i == axis else c for i, c in enumerate(a))
            va, vb = cut(v, a), cut(v, b)
            crossing = (va < 0) != (vb < 0)
            t = np.where(crossing, va / np.where(crossing, va - vb, 1), 0)
            point = np.stack([a[i] + (t if i == axis else 0) * np.ones(cells) for i in range(3)], -1)
            total += np.where(crossing[..., None], point, 0)
            count += crossing
    active = count > 0
    ids = np.full(cells, -1)
    ids[active] = np.arange(active.sum())
    base = np.stack(np.nonzero(active), -1)
    points = (base + total[active] / count[active][:, None]) * step + np.array(low)
    quads = []
    for axis in range(3):
        u, w = (axis + 1) % 3, (axis + 2) % 3
        size = [s - 1 for s in v.shape]
        idx = np.stack(np.meshgrid(*[np.arange(1 if i != axis else 0, size[i]) for i in range(3)], indexing="ij"), -1).reshape(-1, 3)
        nxt = idx.copy(); nxt[:, axis] += 1
        a, b = inside[tuple(idx.T)], inside[tuple(nxt.T)]
        idx, a = idx[a != b], a[a != b]
        def cell(du, dw):
            c = idx.copy(); c[:, u] -= du; c[:, w] -= dw
            return ids[tuple(c.T)]
        q = np.stack([cell(1, 1), cell(0, 1), cell(0, 0), cell(1, 0)], -1)
        q[~a] = q[~a][:, ::-1]
        quads.append(q)
    quads = np.concatenate(quads)
    faces = np.concatenate([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]])
    # La griglia lascia gradini sottili: due passate piu' una di ritorno, senza sgonfiare le dita.
    for amount in (0.5, -0.52, 0.5, -0.52, 0.4):
        points = points + amount * (average(points, faces) - points)
    return points, faces


def average(values, faces):
    total, count = np.zeros_like(values), np.zeros(len(values))
    for a, b in ((0, 1), (1, 2), (2, 0), (1, 0), (2, 1), (0, 2)):
        np.add.at(total, faces[:, a], values[faces[:, b]])
        np.add.at(count, faces[:, a], 1)
    return total / np.maximum(1, count)[:, None]


def weigh(points, faces):
    distance = np.full((len(points), 17), 1.0)
    for a, b, ra, rb, bone in limbs():
        distance[:, bone] = cone(points, a, b, ra, rb)
    for knuckle in KNUCKLES:
        distance[:, 0] = np.minimum(distance[:, 0], cone(points, np.array([0, knuckle[1] * 0.6, -0.004]), knuckle * [1, 1, 0.97], 0.0165, 0.0115))
    distance[:, 1] = np.where(points[:, 2] > 0.012, -0.01, 1)
    distance[:, 1] = np.where(np.abs(points[:, 2] - 0.012) < 0.006, distance[:, 0], distance[:, 1])
    distance -= distance.min(1, keepdims=True)
    weights = np.exp(-distance / 0.0014)
    weights /= weights.sum(1, keepdims=True)
    # Le giunture si piegano su un tratto, non su uno spigolo.
    for _ in range(5):
        weights = 0.4 * weights + 0.6 * average(weights, faces)
    return weights / weights.sum(1, keepdims=True)


def pad(bone, center, size, power=4.0, rings=5, sides=14):
    """Placca bombata: un superellissoide appoggiato a un osso, in coordinate dell'osso."""
    points, faces = [], []
    signed = lambda c, e: np.sign(c) * np.abs(c) ** e
    e = 2 / power
    for i in range(rings + 1):
        lat = -np.pi / 2 + np.pi * i / rings
        for j in range(sides):
            lon = 2 * np.pi * j / sides
            points.append((signed(np.cos(lat), e) * signed(np.cos(lon), e) * size[0], signed(np.cos(lat), e) * signed(np.sin(lon), e) * size[1],
                           signed(np.sin(lat), e) * size[2]))
    for i in range(rings):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            faces += [(a, b, b + sides), (a, b + sides, a + sides)]
    m = skeleton(REST)[bone][0]
    local = np.array(points) + np.array(center)
    return local @ m[:3, :3].T + m[:3, 3], np.array(faces), bone


def sleeve(sides, rings):
    """Manica: un tubo che si allarga, con pieghe vere vicino al polso."""
    points, faces = [], []
    profile = [(0.030, 0.0300), (0.028, 0.0345), (0.031, 0.0370), (0.045, 0.0372)]
    profile += [(0.045 + 0.32 * (i + 1) / rings, 0.0372 + 0.018 * (i + 1) / rings) for i in range(rings)]
    for z, radius in profile:
        for j in range(sides):
            a = 2 * np.pi * j / sides
            fold = 0.0022 * np.sin(z * 210 + 1.7 * np.sin(a + 0.6)) * np.clip((z - 0.05) / 0.03, 0, 1) * np.clip((0.30 - z) / 0.12, 0.25, 1)
            fold += 0.0010 * np.sin(z * 90 + a * 3)
            r = radius + fold
            points.append((np.cos(a) * r * 0.93, np.sin(a) * r * 1.06, z))
    for i in range(len(profile) - 1):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            faces += [(a, b, b + sides), (a, b + sides, a + sides)]
    return np.array(points), np.array(faces), 1


def ring(z, half, radius, thick, sides, scale=(0.86, 1.06)):
    points, faces = [], []
    profile = [(z - half, radius - 0.003), (z - half, radius + thick), (z + half, radius + thick), (z + half, radius - 0.003)]
    for zz, r in profile:
        for j in range(sides):
            a = 2 * np.pi * j / sides
            points.append((np.cos(a) * r * scale[0], np.sin(a) * r * scale[1], zz))
    for i in range(3):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            faces += [(a, b, b + sides), (a, b + sides, a + sides)]
    return np.array(points), np.array(faces), 1


def build(step=0.0034, coarse=False):
    points, faces = surface(glove, (-0.075, -0.066, -0.215), (0.030, 0.086, 0.060), step)
    weights = weigh(points, faces)
    groups = {"glove": [(points, faces, weights)], "plate": [], "sleeve": [], "accent": []}

    def rigid(part, piece):
        p, f, bone = piece
        w = np.zeros((len(p), 17)); w[:, bone] = 1
        # Il verso delle facce si decide dal volume, non a mente.
        if np.einsum("ij,ij->i", p[f[:, 0]] - p.mean(0), np.cross(p[f[:, 1]] - p.mean(0), p[f[:, 2]] - p.mean(0))).sum() < 0:
            f = f[:, ::-1]
        groups[part].append((p, f, w))

    sides = 12 if coarse else 32
    rigid("sleeve", sleeve(sides, 4 if coarse else 20))
    rigid("plate", ring(0.024, 0.0085, 0.0310, 0.0016, sides))
    rigid("accent", ring(0.060, 0.0030, 0.0385, 0.0014, sides, (0.93, 1.06)))
    if not coarse:
        # Dorso delle dita: nell'osso, x punta verso il dorso o verso il palmo a seconda del verso.
        for finger in range(4):
            for part, length in ((0, 0.62), (1, 0.55)):
                bone = 2 + finger * 3 + part
                m = skeleton(REST)[bone][0]
                back = 1 if m[0, 0] > 0 else -1
                radius = RADII[finger][part]
                rigid("plate", pad(bone, (back * radius * 0.86, 0, LENGTHS[finger][part] * 0.52),
                                   (0.0030, radius * 0.70, LENGTHS[finger][part] * length / 2)))
        rigid("plate", pad(0, (0.0128, 0.002, -0.074), (0.0052, 0.036, 0.0095)))
        rigid("accent", pad(0, (0.0166, 0.002, -0.050), (0.0016, 0.0105, 0.0025)))
    return groups


def pose(groups, shape):
    """Vertici e normali di ogni parte per una posa."""
    rest, posed = skeleton(REST), skeleton(shape)
    moves = np.stack([b[0] @ np.linalg.inv(a[0]) for a, b in zip(rest, posed)])
    out = []
    for name in PARTS:
        for points, faces, weights in groups[name]:
            m = np.einsum("vb,bij->vij", weights, moves)
            p = np.einsum("vij,vj->vi", m[:, :3, :3], points) + m[:, :3, 3]
            n = np.zeros_like(p)
            cross = np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]])
            for i in range(3):
                np.add.at(n, faces[:, i], cross)
            out.append((name, p, n / np.maximum(1e-12, np.linalg.norm(n, axis=1, keepdims=True)), faces))
    return out


def place(left, palm, thumb, at, touch):
    """Matrice della mano sull'arma. La sinistra si intende gia' specchiata (x cambiata di segno)."""
    p = unit(palm)
    t = unit(np.array(thumb, float) - p * np.dot(p, thumb))
    fingers = np.cross(t, p) if left else np.cross(p, t)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2] = p if left else -p, t, -fingers
    touch = np.array(touch, float) * ([-1, 1, 1] if left else [1, 1, 1])
    m[:3, 3] = np.array(at) - m[:3, :3] @ touch
    return m


def places():
    """Colonne delle matrici, come le legge simd."""
    return {kind: {name: [round(float(v), 6) for v in place(name != "right", *spot).T.reshape(-1)]
                   for name, spot in spots.items()} for kind, spots in PLACES.items()}


def pack(groups):
    poses = [pose(groups, SHAPES[name]) for name in POSES]
    indices, parts, offset, start = [], [], 0, 0
    for name in PARTS:
        begin = start
        for part, p, _, faces in poses[0]:
            if part == name:
                indices.append(faces + offset); start += faces.size
                offset += len(p)
        parts.append((begin, start - begin))
    # L'ordine dei vertici e' quello di `pose`, che scorre le parti nello stesso ordine.
    data = struct.pack("<4I", offset, start, len(parts), len(poses))
    for part in parts:
        data += struct.pack("<2I", *part)
    data += np.concatenate(indices).astype("<u4").tobytes()
    for one in poses:
        block = np.concatenate([np.concatenate([p, n], 1) for _, p, n, _ in one])
        data += block.astype("<f4").tobytes()
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    options = parser.parse_args()
    for name, step, coarse in (("hand", 0.0034, False), ("hand_simulator", 0.0075, True)):
        data = pack(build(step, coarse))
        (options.output / f"{name}.bin").write_bytes(data)
        print(name, struct.unpack_from("<4I", data), f"{len(data):,} byte")
    (options.output / "hands.json").write_text(json.dumps(places(), indent=1) + "\n", encoding="ascii")


if __name__ == "__main__":
    main()
