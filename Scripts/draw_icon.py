"""Disegna l'icona nelle tre versioni di iOS 18 (chiara, scura, colorata) dal volto del menu.

Uso: python Scripts/draw_icon.py [foglio.png]   (il foglio mostra le tre icone anche piccole)
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
SIDE = 1024
# Riquadro del volto nell'immagine del menu: occhi e bocca devono restare leggibili a 60 punti.
FACE = (225, 5, 795, 575)


def glow(center, radius, color, strength):
    y, x = np.mgrid[0:SIDE, 0:SIDE].astype(np.float32)
    far = np.hypot(x - center[0], y - center[1]) / radius
    return np.clip(1 - far, 0, 1)[..., None] ** 1.7 * np.array(color, np.float32) * strength


def draw(background, red):
    source = Image.open(ROOT / "Resources" / "StoreArt" / "ghost_face.png").convert("RGBA")
    face = source.crop(FACE).resize((SIDE, SIDE), Image.LANCZOS)
    pixels = np.asarray(face).astype(np.float32)
    alpha = pixels[..., 3:] / 255
    base = np.ones((SIDE, SIDE, 3), np.float32) * np.array(background, np.float32)
    base += glow((SIDE * 0.86, SIDE * 0.42), SIDE * 0.72, (235, 24, 22), red)
    # Un filo d'ombra attorno alla stoffa, o sul rosso il bordo si perde.
    shadow = face.getchannel("A").filter(ImageFilter.GaussianBlur(26))
    base *= 1 - 0.55 * np.asarray(shadow).astype(np.float32)[..., None] / 255
    cloth = pixels[..., :3]
    # Piu' contrasto: rimpicciolita, la stoffa grigia diventerebbe una macchia.
    cloth = np.clip((cloth / 255) ** 0.86 * 1.10, 0, 1) * 255
    y = np.linspace(0, 1, SIDE, dtype=np.float32)[:, None, None]
    cloth *= 1 - 0.55 * np.clip((y - 0.62) / 0.38, 0, 1)
    return Image.fromarray(np.clip(base * (1 - alpha) + cloth * alpha, 0, 255).astype(np.uint8), "RGB")


def main():
    any_icon = draw((13, 6, 8), 0.72)
    dark = draw((2, 2, 3), 0.42)
    # iOS colora da solo la versione in grigi: conta solo la luminosita', col fondo nero.
    tinted = draw((0, 0, 0), 0).convert("L")
    tinted = tinted.point(lambda value: min(255, int(value * 1.12))).convert("RGB")
    icons = {"AppIcon.png": any_icon, "AppIcon-dark.png": dark, "AppIcon-tinted.png": tinted}
    for name, icon in icons.items():
        icon.save(FOLDER / name, optimize=True)
    images = [{"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]
    for kind in ("dark", "tinted"):
        images.append({"appearances": [{"appearance": "luminosity", "value": kind}], "filename": f"AppIcon-{kind}.png",
                       "idiom": "universal", "platform": "ios", "size": "1024x1024"})
    (FOLDER / "Contents.json").write_text(json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n", encoding="utf-8")
    if len(sys.argv) > 1:
        sheet = Image.new("RGB", (1500, 620), (120, 126, 134))
        for column, icon in enumerate(icons.values()):
            left = 20 + column * 495
            for size, top in ((440, 20), (120, 480), (60, 480), (29, 480)):
                small = icon.resize((size, size), Image.LANCZOS)
                mask = Image.new("L", (size * 4, size * 4), 0)
                ImageDraw.Draw(mask).rounded_rectangle((0, 0, size * 4 - 1, size * 4 - 1), radius=int(size * 0.9), fill=255)
                sheet.paste(small, (left, top), mask.resize((size, size), Image.LANCZOS))
                if size < 440:
                    left += size + 24
        sheet.save(sys.argv[1])


if __name__ == "__main__":
    main()
