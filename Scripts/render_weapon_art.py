#!/usr/bin/env python3
"""Disegna le immagini di zaino e negozio: Resources/WeaponArt.

Per ogni arma un'immagine di base e un livello per ogni pezzo montabile, gia' tagliato
dove l'arma lo copre: l'app li sovrappone e mostra l'arma com'e' davvero.
"""
from __future__ import annotations

from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import sys

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from Scripts import generate_weapons as weapons  # noqa: E402
from Scripts.weapon_render import Mesh, develop, from_weapon, render, shift, turn  # noqa: E402

OUTPUT = ROOT / "Resources" / "WeaponArt"
PARTS = {"sight": "AddSight", "stock": "AddStock", "extendedMagazine": "AddExtended", "quickMagazine": "AddQuick"}
SIZE, SCALE = (840, 420), 2
VIEW = turn("x", 9) @ turn("y", 90 - 24)


def frame(meshes, size, margin=1.06, look=VIEW):
    """Vista che inquadra tutto, uguale per l'arma e i suoi livelli."""
    points = np.concatenate([m.points.reshape(-1, 3) for m in meshes]) @ look[:3, :3].T
    low, high = points.min(0), points.max(0)
    half = (high - low)[:2] / 2 * margin
    tall = max(half[1], half[0] * size[1] / size[0])
    center = (low + high) / 2
    return shift(-center[0], -center[1], 0) @ look, (tall * size[0] / size[1], tall)


def save(image, name):
    Image.fromarray(image, "RGBA").save(OUTPUT / f"{name}.png", optimize=True)


def weapon(name):
    model = next(w for w in weapons.models() if w.name == name)
    base = from_weapon(model, [g for g in model.groups if not g.startswith("Add")])
    parts = {key: from_weapon(model, [group], owner=1) for key, group in PARTS.items()}
    parts = {key: mesh for key, mesh in parts.items() if len(mesh.points)}
    if name.startswith("lx"):
        parts.pop("stock", None)
    view, ortho = frame([base, *parts.values()], SIZE)
    big = (SIZE[0] * SCALE, SIZE[1] * SCALE)
    save(develop(render(base, view, None, big, ortho=ortho)[0], SCALE), name)
    for key, mesh in parts.items():
        image, owner = render(Mesh.join([base, mesh]), view, None, big, ortho=ortho)
        image[owner != 1] = 0
        save(develop(image, SCALE), f"{name}_{key}")


def cartridges():
    model = weapons.Weapon("rounds", (0, 0, 0), (0, 0, 0), (0, 0, 0), "Bolt", (0, 0, 0))
    for i, x in enumerate((-0.017, 0, 0.017)):
        lift = 0.004 * (i % 2)
        model.cylinder("Case", (0, -0.012 + lift, x), 0.0068, 0.034, "Brass", axis="y", sides=28)
        model.cylinder("Rim", (0, -0.0285 + lift, x), 0.0074, 0.003, "Brass", axis="y", sides=28)
        for step, (radius, height) in enumerate(((0.0058, 0.005), (0.0053, 0.004), (0.0043, 0.004), (0.0028, 0.003))):
            model.cylinder("Tip", (0, 0.007 + lift + step * 0.0036, x), radius, height, "Band", axis="y", sides=28)
    return from_weapon(model)


def icons():
    """Un'icona per tipo di pezzo, dal fucile, che li ha tutti ben leggibili."""
    model = next(w for w in weapons.models() if w.name == "ar556")
    found = {"sight": ["AddSight"], "stock": ["AddStock"], "quickMagazine": ["Magazine", "AddQuick"],
             "extendedMagazine": ["Magazine", "AddExtended"]}
    meshes = {key: from_weapon(model, groups) for key, groups in found.items()}
    meshes["rounds"] = cartridges()
    for key, mesh in meshes.items():
        # Il mirino si riconosce dalla finestra: di fianco sembrerebbe un blocco.
        look = turn("x", 12) @ turn("y", 32) if key == "sight" else VIEW
        view, ortho = frame([mesh], (200, 200), 1.15, look)
        save(develop(render(mesh, view, None, (600, 600), ortho=ortho)[0], 3), f"part_{key}")


def job(name):
    icons() if name == "icons" else weapon(name)


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(3) as pool:
        list(pool.map(job, ("icons", *weapons.WEAPONS)))
    print(len(list(OUTPUT.glob("*.png"))), "immagini", sum(p.stat().st_size for p in OUTPUT.glob("*.png")) // 1024, "KB")
