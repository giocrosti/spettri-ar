"""Confronta due esportazioni Diagnostica VECTOR AR senza unire gruppi diversi."""
import json
from argparse import ArgumentParser
from pathlib import Path


def select(report):
    frames = report["game"]["metrics"]["frames"]
    return {key: values for key, values in frames.items()
            if key.startswith("wave3plus.drones4.") and key.endswith(".fps60")
            and values["interval"]["count"] > 0}


def compare(first, second):
    a, b = select(first), select(second)
    if not a.keys() & b.keys():
        yield "Nessun gruppo confrontabile con 4 droni a 60 fps dalla terza ondata."
    for key in sorted(a.keys() | b.keys()):
        yield key
        for label, groups in (("A", a), ("B", b)):
            if key not in groups:
                yield f"  {label} senza campioni"
                continue
            group = groups[key]
            frame, spawn = group["interval"], group["spawnInterval"]
            result = "OK" if frame["p95"] < 20 else "oltre soglia"
            yield (f"  {label} {frame['count']} frame, p50 {frame['p50']:.2f} ms, "
                   f"p95 {frame['p95']:.2f} ms ({result})")
            if spawn["count"]:
                yield (f"    {spawn['count']} comparse, massimo {spawn['maximum']:.2f} ms, "
                       f"oltre 50 ms {spawn['over50ms']}")
            else:
                yield "    Nessuna comparsa misurata"
            for name in ("perception", "movement", "coverMask", "spawn", "hud"):
                yield f"    {name} p50/p95 {group[name]['p50']:.3f}/{group[name]['p95']:.3f} ms"


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path, nargs=2, metavar="JSON")
    try:
        for line in compare(*(json.loads(p.read_text(encoding="utf-8")) for p in parser.parse_args().reports)):
            print(line)
    except (OSError, ValueError, TypeError, KeyError) as error:
        parser.error(f"Servono due JSON diagnostici A e B completi ({error})")
