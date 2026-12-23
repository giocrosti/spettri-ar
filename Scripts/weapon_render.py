"""Piccolo disegnatore a scansione, per le immagini del negozio e le prove delle mani.

Serve a guardare armi e mani senza un Mac: legge le stesse geometrie che finiscono
nell'app. Solo numpy, nessuna scheda grafica, stesso risultato a ogni esecuzione.
"""
from __future__ import annotations

import numpy as np

from Scripts.generate_weapons import MATERIALS


class Mesh:
    """Triangoli gia' nel sistema del mondo, con normale per vertice e materiale per triangolo."""

    def __init__(self, points, normals, colors, metal, rough, glow, owner=0):
        self.points, self.normals = points, normals          # (n, 3, 3)
        self.colors, self.metal, self.rough, self.glow = colors, metal, rough, glow
        self.owner = np.full(len(points), owner)

    @staticmethod
    def join(meshes):
        result = Mesh.__new__(Mesh)
        for key in ("points", "normals", "colors", "metal", "rough", "glow", "owner"):
            setattr(result, key, np.concatenate([getattr(m, key) for m in meshes]))
        return result

    def moved(self, matrix):
        result = Mesh.join([self])
        result.points = self.points @ matrix[:3, :3].T + matrix[:3, 3]
        result.normals = self.normals @ matrix[:3, :3].T
        return result


def from_weapon(weapon, groups=None, owner=0, offsets=None):
    points, normals, colors, metal, rough, glow = [], [], [], [], [], []
    for name, group in weapon.groups.items():
        if groups is not None and name not in groups:
            continue
        shift = np.array((offsets or {}).get(name, (0, 0, 0)), float)
        for mesh in group.meshes:
            color, m, r, e = MATERIALS[mesh.material]
            p = np.array(mesh.points, float) + shift
            for face in mesh.faces:
                normal = np.cross(p[face[1]] - p[face[0]], p[face[2]] - p[face[0]])
                normal = normal / max(1e-12, np.linalg.norm(normal))
                for i in range(1, len(face) - 1):
                    points.append((p[face[0]], p[face[i]], p[face[i + 1]]))
                    normals.append((normal,) * 3)
                    colors.append(color); metal.append(m); rough.append(r); glow.append(e)
    n = len(points)
    return Mesh(np.array(points).reshape(n, 3, 3), np.array(normals).reshape(n, 3, 3), np.array(colors).reshape(n, 3),
                np.array(metal, float), np.array(rough, float), np.array(glow).reshape(n, 3), owner)


LIGHTS = [((-0.45, 0.80, 0.45), (1.0, 0.97, 0.92), 2.5), ((0.85, 0.25, 0.35), (0.72, 0.86, 1.0), 1.0),
          ((0.1, 0.35, -0.95), (0.75, 0.90, 1.0), 1.7)]


def studio(direction, rough):
    """Uno studio finto: senza qualcosa da riflettere il metallo sarebbe nero."""
    y = direction[..., 1:2]
    sky = np.array([0.42, 0.48, 0.55]) * (0.55 + 0.45 * y) + np.array([0.05, 0.05, 0.06])
    for axis, color, power in LIGHTS:
        axis = np.array(axis) / np.linalg.norm(axis)
        width = 6 + 90 * (1 - rough[..., None]) ** 3
        lobe = np.exp((direction @ axis)[..., None] * width - width)
        sky = sky + lobe * np.array(color) * power * (0.35 + 0.65 * (1 - rough[..., None]))
    return sky


def render(mesh, view, half_tan, size, background=None, near=0.02, ortho=None):
    """`view` porta dal mondo alla camera (guarda verso -z). Restituisce rgba lineare e proprietario."""
    width, height = size
    p = mesh.points @ view[:3, :3].T + view[:3, 3]
    n = mesh.normals @ view[:3, :3].T
    zbuf = np.full((height, width), np.inf)
    index = np.full((height, width), -1)
    bary = np.zeros((height, width, 3))
    if ortho:
        visible = np.ones(len(p), bool)
        sx = (p[..., 0] / ortho[0] + 1) * width / 2
        sy = (1 - p[..., 1] / ortho[1]) * height / 2
    else:
        # Chi attraversa il piano vicino si scarta: succede solo al bordo della manica.
        visible = (p[..., 2] < -near).all(1)
        z = np.minimum(p[..., 2], -near)
        sx = (p[..., 0] / -z / half_tan[0] + 1) * width / 2
        sy = (1 - p[..., 1] / -z / half_tan[1]) * height / 2
    for t in np.nonzero(visible)[0]:
        x, y = sx[t], sy[t]
        x0, x1 = max(0, int(x.min())), min(width - 1, int(x.max()) + 1)
        y0, y1 = max(0, int(y.min())), min(height - 1, int(y.max()) + 1)
        if x0 > x1 or y0 > y1:
            continue
        area = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
        if abs(area) < 1e-9 or area > 0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        w0 = ((x[1] - gx) * (y[2] - gy) - (x[2] - gx) * (y[1] - gy)) / area
        w1 = ((x[2] - gx) * (y[0] - gy) - (x[0] - gx) * (y[2] - gy)) / area
        w2 = 1 - w0 - w1
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not inside.any():
            continue
        depth = p[t, :, 2]
        if ortho:
            z = -(w0 * depth[0] + w1 * depth[1] + w2 * depth[2])
            weights = np.stack([w0, w1, w2], -1)
        else:
            q = np.stack([w0 / -depth[0], w1 / -depth[1], w2 / -depth[2]], -1)
            z = 1 / q.sum(-1)
            weights = q * z[..., None]
        cell = zbuf[y0:y1 + 1, x0:x1 + 1]
        win = inside & (z < cell)
        cell[win] = z[win]
        index[y0:y1 + 1, x0:x1 + 1][win] = t
        bary[y0:y1 + 1, x0:x1 + 1][win] = weights[win]
    hit = index >= 0
    ids, w = index[hit], bary[hit]
    normal = (n[ids] * w[..., None]).sum(1)
    normal /= np.maximum(1e-9, np.linalg.norm(normal, axis=1, keepdims=True))
    place = (p[ids] * w[..., None]).sum(1)
    eye = np.tile([0.0, 0, 1], (len(ids), 1)) if ortho else -place / np.linalg.norm(place, axis=1, keepdims=True)
    rough, metal, base = mesh.rough[ids], mesh.metal[ids][:, None], mesh.colors[ids]
    facing = np.clip((normal * eye).sum(1, keepdims=True), 0.02, 1)
    reflected = 2 * facing * normal - eye
    spec = 0.04 * (1 - metal) + base * metal
    fresnel = spec + (np.maximum(1 - rough[:, None], spec) - spec) * (1 - facing) ** 5
    diffuse = np.zeros_like(base) + (np.array([0.40, 0.44, 0.50]) * (0.65 + 0.35 * normal[:, 1:2]))
    for axis, color, power in LIGHTS:
        axis = np.array(axis) / np.linalg.norm(axis)
        diffuse += np.clip(normal @ axis, 0, 1)[:, None] * np.array(color) * power * 0.8
    shade = base * (1 - metal) * diffuse + studio(reflected, rough) * fresnel * 1.6 + mesh.glow[ids]
    image = np.zeros((height, width, 4))
    if background is not None:
        image[..., :3], image[..., 3] = background, 1
    image[hit] = np.concatenate([shade, np.ones((len(ids), 1))], 1)
    owner = np.full((height, width), -1)
    owner[hit] = mesh.owner[ids]
    return image, owner


def develop(image, scale, exposure=1.35):
    """Riduce (antialias) e porta in sRGB a 8 bit, alfa non premoltiplicata."""
    h, w = image.shape[0] // scale, image.shape[1] // scale
    block = image[:h * scale, :w * scale].reshape(h, scale, w, scale, 4)
    tone = 1 - np.exp(-block[..., :3] * exposure)
    srgb = np.clip(tone, 0, 1) ** (1 / 2.2)
    alpha = block[..., 3:].mean((1, 3))
    color = (srgb * block[..., 3:]).sum((1, 3)) / np.maximum(1e-6, block[..., 3:].sum((1, 3)))
    return (np.concatenate([color, alpha], -1) * 255 + 0.5).astype(np.uint8)


def turn(axis, degrees):
    a = np.radians(degrees)
    c, s = np.cos(a), np.sin(a)
    m = np.eye(4)
    i, j = {"x": (1, 2), "y": (2, 0), "z": (0, 1)}[axis]
    m[i, i], m[i, j], m[j, i], m[j, j] = c, -s, s, c
    return m


def shift(x, y, z):
    m = np.eye(4)
    m[:3, 3] = x, y, z
    return m
