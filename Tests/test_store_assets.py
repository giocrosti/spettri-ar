"""Il negozio disegna quel che trova: un'immagine che manca sarebbe un riquadro vuoto e nessun errore."""
import re
import struct
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Resources"


class StoreAssetsTests(unittest.TestCase):
    def test_every_weapon_can_be_painted(self):
        skins = {"ar556": (0, 1), "smg9": (1,), "sg12": (1,)}
        paints = ("black", "sand", "forest", "snow", "blood", "ecto", "phosphor", "gold")
        for paint in paints: self.assertTrue((RESOURCES / "WeaponPaint" / f"pattern_{paint}.jpg").exists(), paint)
        for path in (RESOURCES / "Weapons").glob("*.usdz"):
            for paint in paints:
                data = (RESOURCES / "StoreArt" / f"{path.stem}_{paint}.webp").read_bytes()
                self.assertEqual((data[:4], data[8:12]), (b"RIFF", b"WEBP"), (path.stem, paint))
            for skin in skins.get(path.stem, (0,)):
                for kind in ("jpg", "wrap"): self.assertTrue((RESOURCES / "WeaponPaint" / f"{path.stem}_Skin{skin}.{kind}").exists(), (path.stem, skin))
                self.assertTrue(re.search(rb'def Mesh "\w+_Skin%d"' % skin, path.read_bytes()), (path.stem, skin))
        # Le stesse pelli nel gioco e nello strumento.
        game = (ROOT / "App/Rendering/WeaponSkin.swift").read_text(encoding="utf-8")
        for name, numbers in skins.items(): self.assertIn(f".{name}: [{', '.join(map(str, numbers))}]", game)
        self.assertEqual(len(list((RESOURCES / "WeaponPaint").glob("*.wrap"))), len(list((RESOURCES / "Weapons").glob("*.usdz"))) + 1)
        # E la stessa ricetta: ruvidita', metallo, luce.
        recipe = (ROOT / "Scripts/paint_maps.py").read_text(encoding="utf-8")
        catalog = (ROOT / "Core/Sources/VectorARCore/Catalog.swift").read_text(encoding="utf-8")
        for paint in paints:
            mine = [float(x) for x in re.search(rf'"{paint}": \(([^)]+)\)', recipe)[1].split(",")]
            theirs = [float(x) for x in re.search(rf"case [^:]*\.{paint}\b[^:]*: \((0[^)]+)\)", catalog)[1].split(",")]
            self.assertEqual(mine, theirs, paint)

    def test_store_pictures(self):
        for name in ["ghost_face", *(f"glove_{i}" for i in range(4))]:
            data = (RESOURCES / "StoreArt" / f"{name}.png").read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n", name)
            self.assertGreaterEqual(struct.unpack(">I", data[16:20])[0], 400, name)

    def test_armory_icon(self):
        data = (RESOURCES / "StoreArt" / "icon_pistol.png").read_bytes()
        self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
        self.assertIn('image("icon_pistol")', (ROOT / "App/UI/Theme.swift").read_text(encoding="utf-8"))

    def test_menu_languages_match(self):
        def keys(language):
            text = (ROOT / f"App/{language}.lproj/InfoPlist.strings").read_text(encoding="utf-8")
            return set(re.findall(r'^"(\w+)"', text, re.M))
        self.assertEqual(keys("it"), keys("en"))


if __name__ == "__main__": unittest.main()
