import json
import struct
import unittest
import wave
from pathlib import Path
from Scripts.pack_weapons import validate

ROOT = Path(__file__).resolve().parents[1] / 'Resources'
WEAPONS = ('p9', 'm45', 'smg9', 'pdw57', 'ar556', 'ak762', 'lx1', 'lxc', 'sg12', 'sr8', 'mg5', 'gl40', 'tz9', 'vx6')
# Pezzi che non si vendono: come WeaponUpgrade.fits.
MISSING = {'sight': ('sr8', 'gl40', 'vx6'), 'stock': ('lx1', 'lxc', 'gl40', 'tz9', 'vx6')}


class WeaponAssets(unittest.TestCase):
    def test_articulated_models(self):
        for name in WEAPONS:
            with self.subTest(name=name):
                layer = validate(ROOT / 'Weapons' / (name + '.usdz'))
                self.assertRegex(layer, r'def Xform "(Slide|Bolt)"')

    def test_upgrade_parts_and_pictures(self):
        for name in WEAPONS:
            layer = validate(ROOT / 'Weapons' / (name + '.usdz'))
            self.assertTrue((ROOT / 'WeaponArt' / (name + '.png')).exists())
            for part, node in (('sight', 'AddSight'), ('stock', 'AddStock'),
                               ('extendedMagazine', 'AddExtended'), ('quickMagazine', 'AddQuick')):
                self.assertIn(f'def Xform "{node}"', layer)
                self.assertNotEqual(name in MISSING.get(part, ()), (ROOT / 'WeaponArt' / f'{name}_{part}.png').exists(), (name, part))
        for part in ('sight', 'stock', 'extendedMagazine', 'quickMagazine', 'rounds'):
            self.assertTrue((ROOT / 'WeaponArt' / f'part_{part}.png').exists())

    def test_simulator_shapes(self):
        for name in WEAPONS:
            data = (ROOT / 'Weapons' / f'{name}_simulator.bin').read_bytes()
            offset, labels = 0, set()
            while offset < len(data):
                labels.add(data[offset:offset + 16].rstrip(b'\0').decode())
                offset += 20 + 48 * struct.unpack_from('<I', data, offset + 16)[0]
            self.assertEqual(offset, len(data))
            self.assertTrue({'Body', 'Magazine', 'Trigger'} <= labels, name)
            self.assertEqual('AddSight' in labels, name not in MISSING['sight'], name)

    def test_credits(self):
        # La licenza dei modelli chiede di nominare gli autori, nel gioco e nel deposito.
        screen = (ROOT.parent / 'App' / 'UI' / 'CreditsScreen.swift').read_text(encoding='utf-8')
        notes = (ROOT / 'LICENZE.md').read_text(encoding='utf-8')
        for name in WEAPONS:
            self.assertIn(f'(.{name}, ', screen)
            self.assertIn(f'| {name} | [', notes)

    def test_hands(self):
        places = json.loads((ROOT / 'Weapons' / 'hands.json').read_text())
        self.assertEqual(set(places), set(WEAPONS))
        for name, spots in places.items():
            self.assertEqual('support' in spots, name not in ('p9', 'm45', 'lx1'))
            self.assertTrue({'right', 'magazine'} <= set(spots))
            self.assertTrue(all(len(matrix) == 16 for matrix in spots.values()))
        for name in ('hand', 'hand_simulator'):
            data = (ROOT / 'Weapons' / (name + '.bin')).read_bytes()
            vertices, indices, parts, shapes = struct.unpack_from('<4I', data)
            self.assertEqual((parts, shapes), (4, 4))
            self.assertEqual(len(data), 16 + parts * 8 + indices * 4 + vertices * shapes * 24)
            self.assertLess(max(struct.unpack_from(f'<{indices}I', data, 16 + parts * 8)), vertices)

    def test_stereo_variants(self):
        for name in WEAPONS + ('explosion', 'spinup',
                               'emptyClick', 'slide', 'casing', 'reload', 'charging'):
            samples = set()
            for index in range(1, 4):
                with wave.open(str(ROOT / 'Audio' / f'{name}_{index}.wav')) as audio:
                    self.assertEqual((audio.getnchannels(), audio.getsampwidth(), audio.getframerate()), (2, 2, 44100))
                    data = audio.readframes(audio.getnframes())
                    self.assertTrue(any(data))
                    samples.add(data)
            self.assertEqual(len(samples), 3, name)
