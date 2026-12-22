import unittest
import wave
from pathlib import Path
from Scripts.generate_weapons import validate

ROOT = Path(__file__).resolve().parents[1] / 'Resources'
WEAPONS = ('p9', 'm45', 'smg9', 'pdw57', 'ar556', 'ak762', 'lx1', 'lxc')


class WeaponAssets(unittest.TestCase):
    def test_articulated_models(self):
        for name in WEAPONS:
            with self.subTest(name=name):
                layer = validate(ROOT / 'Weapons' / (name + '.usdz'))
                self.assertRegex(layer, r'def Xform "(Slide|Bolt)"')

    def test_stereo_variants(self):
        for name in WEAPONS + ('emptyClick', 'slide', 'casing', 'reload', 'charging'):
            samples = set()
            for index in range(1, 4):
                with wave.open(str(ROOT / 'Audio' / f'{name}_{index}.wav')) as audio:
                    self.assertEqual((audio.getnchannels(), audio.getsampwidth(), audio.getframerate()), (2, 2, 44100))
                    data = audio.readframes(audio.getnframes())
                    self.assertTrue(any(data))
                    samples.add(data)
            self.assertEqual(len(samples), 3, name)
