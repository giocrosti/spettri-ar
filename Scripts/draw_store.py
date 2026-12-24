"""Le immagini del negozio, dai disegni di Blender:

    python Scripts/draw_store.py <volto.png> <cartella coi quattro strati del guanto>

Armi e guanti diventano grigi e luminosi: il colore lo mette il gioco moltiplicando, cosi' una vernice
nuova non chiede immagini nuove. Le mimetiche seguono la stessa formula di WeaponPaint.tone.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "Resources" / "WeaponArt"
STORE = ROOT / "Resources" / "StoreArt"
CAMO = {"forest": [(.30, .33, .20), (.15, .19, .11), (.42, .32, .20)], "snow": [(.90, .92, .94), (.60, .65, .70), (.33, .37, .42)]}


def lifted(path, floor=0.16, power=0.6):
    """Chiaro quanto basta per prendere qualunque tinta, con le ombre al loro posto."""
    data = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255
    light = data[..., :3] @ np.array([.30, .59, .11], np.float32)
    solid = data[..., 3] > 0.5
    top = np.percentile(light[solid], 97)
    value = floor + (1 - floor) * np.clip(light / top, 0, 1) ** power
    grey = np.where(data[..., 3] > 0.004, value * 255, 0).astype(np.uint8)
    return Image.fromarray(np.dstack([grey, (data[..., 3] * 255).astype(np.uint8)]), "LA")


def chance(x, y, cells, seed):
    x, y = (x % cells).astype(np.uint32), (y % cells).astype(np.uint32)
    n = x * np.uint32(374761393) + y * np.uint32(668265263) + np.uint32(seed * 2246822519 & 0xffffffff)
    n = (n ^ (n >> np.uint32(13))) * np.uint32(1274126177)
    return ((n ^ (n >> np.uint32(16))) & np.uint32(0xffff)).astype(np.float32) / 65535


def noise(u, v, cells, seed):
    x, y = u * cells, v * cells
    i, j = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    f, g = x - i, y - j
    f, g = f * f * (3 - 2 * f), g * g * (3 - 2 * g)
    low = chance(i, j, cells, seed) * (1 - f) + chance(i + 1, j, cells, seed) * f
    high = chance(i, j + 1, cells, seed) * (1 - f) + chance(i + 1, j + 1, cells, seed) * f
    return low * (1 - g) + high * g


def camouflage(tones, width, height):
    v, u = np.mgrid[0:height, 0:width].astype(np.float32) / width
    out = np.empty((height, width, 3), np.float32)
    out[:] = tones[0]
    out[.7 * noise(u, v, 14, 1) + .3 * noise(u, v, 34, 2) > .56] = tones[1]
    out[.7 * noise(u, v, 16, 3) + .3 * noise(u, v, 38, 4) > .62] = tones[2]
    return Image.fromarray((out * 255).astype(np.uint8))


def main(face, gloves):
    STORE.mkdir(exist_ok=True)
    for path in sorted(ART.glob("*.png")):
        if "_" not in path.stem: lifted(path).save(STORE / f"{path.stem}_grey.png", optimize=True)
    for name, tones in CAMO.items(): camouflage(tones, 840, 420).save(STORE / f"camo_{name}.png", optimize=True)
    for part in range(4): lifted(Path(gloves) / f"glove{part}.png", 0.10, 0.8).save(STORE / f"glove_{part}.png", optimize=True)
    image = Image.open(face).convert("RGBA").resize((1000, 1000), Image.LANCZOS)
    data = np.array(image)
    data[data[..., 3] < 2] = 0
    Image.fromarray(data).save(STORE / "ghost_face.png", optimize=True)
    print({p.name: p.stat().st_size // 1000 for p in sorted(STORE.glob("*.png"))})


if __name__ == "__main__": main(*sys.argv[1:])
