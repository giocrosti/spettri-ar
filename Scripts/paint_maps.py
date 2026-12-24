"""Il disegno in grigio di ogni arma, da colorare nel gioco con la vernice scelta:

    python Scripts/paint_maps.py

La texture originale moltiplicata per un colore darebbe solo armi scure, perche' quasi tutte sono nere.
Qui resta il rilievo (graffi, giunti, ombre) e sparisce il tono: Resources/WeaponPaint/<arma>_<pelle>.jpg.
"""
import io
import sys
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = Path(__file__).resolve().parents[1]
SIZE = 1024
# Le pelli da verniciare; di solito ce n'e' una sola. Cartucce, vetri e spie restano com'erano.
SKINS = {"ar556": (0, 1), "lx1": (0, 7), "smg9": (0, 1), "sg12": (1,)}


def detail(image):
    light = np.asarray(image.convert("L").resize((SIZE, SIZE), Image.LANCZOS)).astype(np.float32) / 255
    # Il pavimento evita di gonfiare la grana JPEG delle zone quasi nere.
    around = gaussian_filter(light, 36, mode="wrap") + 0.06
    return np.clip(0.74 * ((light + 0.06) / around) ** 0.8, 0.12, 1)


def main():
    out = ROOT / "Resources" / "WeaponPaint"
    out.mkdir(exist_ok=True)
    for path in sorted((ROOT / "Resources" / "Weapons").glob("*.usdz")):
        with zipfile.ZipFile(path) as box:
            for skin in SKINS.get(path.stem, (0,)):
                image = Image.open(io.BytesIO(box.read(f"textures/Skin{skin}_base.jpg")))
                target = out / f"{path.stem}_Skin{skin}.jpg"
                Image.fromarray((detail(image) * 255).astype(np.uint8)).save(target, quality=80)
                print(target.name, target.stat().st_size)


if __name__ == "__main__": sys.exit(main())
