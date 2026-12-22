import unittest
from Scripts.compare_performance import compare


class PerformanceTests(unittest.TestCase):
    def test_limit_and_incomplete_samples(self):
        def report(value, count=120):
            return {"game": {"metrics": {"automaticFrames": count,
                    "fourDroneAutomatic": {"p50": 1, "p95": value}}}}
        self.assertAlmostEqual(compare(report(2), report(2.3))["p95"], 15)
        self.assertGreater(compare(report(2), report(2.31))["p95"], 15)
        for invalid in [report(1, 119), report(float("nan")), {}]:
            with self.assertRaises(ValueError):
                compare(report(1), invalid)
