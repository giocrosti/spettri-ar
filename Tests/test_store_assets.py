"""Il negozio disegna quel che trova: un'immagine che manca sarebbe un riquadro vuoto e nessun errore."""
import re
import struct
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Resources"


class StoreAssetsTests(unittest.TestCase):
    def test_every_weapon_can_be_painted(self):
        skins = {"ar556": (0, 1), "lx1": (0, 7), "smg9": (0, 1), "sg12": (1,)}
        for path in (RESOURCES / "Weapons").glob("*.usdz"):
            self.assertTrue((RESOURCES / "StoreArt" / f"{path.stem}_grey.png").exists(), path.stem)
            for skin in skins.get(path.stem, (0,)):
                self.assertTrue((RESOURCES / "WeaponPaint" / f"{path.stem}_Skin{skin}.jpg").exists(), (path.stem, skin))
                self.assertTrue(re.search(rb'def Mesh "\w+_Skin%d"' % skin, path.read_bytes()), (path.stem, skin))
        # Le stesse pelli nel gioco e nello strumento.
        game = (ROOT / "App/Rendering/WeaponSkin.swift").read_text(encoding="utf-8")
        for name, numbers in skins.items(): self.assertIn(f".{name}: [{', '.join(map(str, numbers))}]", game)

    def test_store_pictures(self):
        for name in ["camo_forest", "camo_snow", "ghost_face", *(f"glove_{i}" for i in range(4))]:
            data = (RESOURCES / "StoreArt" / f"{name}.png").read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n", name)
            self.assertGreaterEqual(struct.unpack(">I", data[16:20])[0], 400, name)

    def test_menu_languages_match(self):
        def keys(language):
            text = (ROOT / f"App/{language}.lproj/InfoPlist.strings").read_text(encoding="utf-8")
            return set(re.findall(r'^"(\w+)"', text, re.M))
        self.assertEqual(keys("it"), keys("en"))


if __name__ == "__main__": unittest.main()
