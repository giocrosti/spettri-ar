"""Compare two matching, four-drone automatic-fire diagnostic exports."""
import argparse
import json
import math
from pathlib import Path


def sample(data):
    if not isinstance(data, dict):
        return None
    if "fourDroneAutomatic" in data:
        if data.get("automaticFrames", 0) < 120:
            raise ValueError("Occorrono almeno 120 frame con quattro droni e fuoco automatico")
        stats = data["fourDroneAutomatic"]
        for key in ("p50", "p95"):
            value = stats.get(key)
            if not isinstance(value, (int, float)) or not math.isfinite(value) or value <= 0:
                raise ValueError("Percentile non valido")
        return stats
    for value in data.values():
        result = sample(value)
        if result is not None:
            return result
    return None


def compare(before, after):
    a, b = sample(before), sample(after)
    if a is None or b is None:
        raise ValueError("Campione di fuoco automatico mancante")
    return {key: 100 * (b[key] - a[key]) / a[key] for key in ("p50", "p95")}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("current", type=Path)
    args = parser.parse_args()
    try:
        changes = compare(*(json.loads(path.read_text(encoding="utf-8")) for path in (args.baseline, args.current)))
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
    for name, change in changes.items():
        print(f"{name} {change:+.2f}%")
    raise SystemExit(int(max(changes.values()) > 15 + 1e-9))
