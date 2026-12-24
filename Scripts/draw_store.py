"""Le immagini del negozio, dai disegni di Blender:

    python Scripts/draw_store.py volto <volto.png>
    python Scripts/draw_store.py guanti <cartella coi quattro strati>
    python Scripts/draw_store.py armi <cartella di draw_weapons.py ... vernici>
    python Scripts/draw_store.py pistola <cartella modelli>/pezzi

I guanti diventano grigi e luminosi: il colore lo mette il gioco moltiplicando. Le armi verniciate invece
sono disegni finiti, uno per vernice, con le stesse texture che si vedono in mano.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import binary_closing, binary_dilation, binary_opening, gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts.paint_maps import FINISH, load, pieces, triangles

ROOT = Path(__file__).resolve().parents[1]
STORE = ROOT / "Resources" / "StoreArt"


def lifted(path, floor=0.16, power=0.6):
    """Chiaro quanto basta per prendere qualunque tinta, con le ombre al loro posto."""
    data = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255
    light = data[..., :3] @ np.array([.30, .59, .11], np.float32)
    solid = data[..., 3] > 0.5
    top = np.percentile(light[solid], 97)
    value = floor + (1 - floor) * np.clip(light / top, 0, 1) ** power
    grey = np.where(data[..., 3] > 0.004, value * 255, 0).astype(np.uint8)
    return Image.fromarray(np.dstack([grey, (data[..., 3] * 255).astype(np.uint8)]), "LA")


def face(path):
    data = np.array(Image.open(path).convert("RGBA").resize((1000, 1000), Image.LANCZOS))
    data[data[..., 3] < 2] = 0
    Image.fromarray(data).save(STORE / "ghost_face.png", optimize=True)


def gloves(folder):
    for part in range(4): lifted(Path(folder) / f"glove{part}.png", 0.10, 0.8).save(STORE / f"glove_{part}.png", optimize=True)


def weapons(folder):
    """WebP: con la trasparenza pesa un quinto del PNG, e qui le immagini sono piu' di cento."""
    total = 0
    for paint in FINISH:
        for path in sorted(Path(folder).glob(f"*_{paint}.png")):
            data = np.array(Image.open(path).convert("RGBA"))
            data[data[..., 3] < 2] = 0
            target = STORE / f"{path.stem}.webp"
            Image.fromarray(data).save(target, quality=86, method=6)
            total += target.stat().st_size
    print("armi", total // 1000, "kB")


def pistol(folder):
    """La P9 di profilo, bianca e piatta come le altre icone del menu: le fessure staccano carrello, fusto e guancia."""
    P, _, _, K = load(Path(folder), "p9")
    tag = pieces(P)
    group = np.select([K == "Trigger", tag == 3, tag == 2, K == "Slide"], [4, 3, 2, 1], 0)
    size, flat = 1200, P[..., [2, 1]]
    low, span = flat.reshape(-1, 2).min(0), np.ptp(flat.reshape(-1, 2), 0).max()
    near, own = np.full((size, size), -9.), np.full((size, size), -1)
    for t, x, y, a, b, c, edge in triangles((flat - low) / span * .96 + .02, size):
        keep = edge > -.5
        x, y, depth = x[keep], y[keep], -(a[keep] * P[t, 0, 0] + b[keep] * P[t, 1, 0] + c[keep] * P[t, 2, 0])
        win = depth > near[y, x]
        near[y[win], x[win]], own[y[win], x[win]] = depth[win], group[t]
    solid = binary_closing(own >= 0, iterations=3)
    gap = np.zeros_like(solid)
    for part in range(1, 4):
        area = binary_closing(binary_opening(own == part, iterations=4), iterations=40)
        gap |= binary_dilation(area, iterations=17) & ~binary_dilation(area, iterations=1)
    alpha = gaussian_filter((solid & ~gap).astype(float), 1.5)
    ys, xs = np.where(alpha > .3)
    alpha = alpha[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    alpha = (np.clip((alpha - .3) / .4, 0, 1) * 255).astype(np.uint8)
    image = Image.fromarray(np.dstack([np.full_like(alpha, 255), alpha]), "LA")
    image.resize((240, round(240 * image.height / image.width)), Image.LANCZOS).save(STORE / "icon_pistol.png", optimize=True)


TASKS = {"volto": face, "guanti": gloves, "armi": weapons, "pistola": pistol}

if __name__ == "__main__":
    STORE.mkdir(exist_ok=True)
    TASKS[sys.argv[1]](sys.argv[2])
