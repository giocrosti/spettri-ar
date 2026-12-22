import unittest

from Scripts.compare_frames import compare


def report(thermal, p95):
    timing = dict(count=100, p50=16, p95=p95)
    group = dict.fromkeys(["interval", "perception", "movement", "coverMask", "spawn", "hud"], timing)
    group["spawnInterval"] = dict(count=0)
    return {"game": {"metrics": {"frames": {f"wave3plus.drones4.{thermal}.fps60": group}}}}


class FrameComparisonTests(unittest.TestCase):
    def test_different_thermal_states(self):
        lines = list(compare(report("fair", 18), report("nominal", 17)))
        self.assertIn("Nessun gruppo confrontabile", lines[0])

    def test_threshold_and_missing_spawns(self):
        output = list(compare(report("fair", 20), report("fair", 19)))
        self.assertIn("oltre soglia", output[1])
        self.assertIn("Nessuna comparsa", output[2])
        self.assertTrue(any("(OK)" in line for line in output))
