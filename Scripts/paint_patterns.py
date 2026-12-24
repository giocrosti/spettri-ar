"""I motivi delle vernici, come pellicole da avvolgere sull'arma:

    python Scripts/paint_patterns.py [nomi]

Scrive Resources/WeaponPaint/pattern_<vernice>.jpg. Ogni motivo si ripete senza giunte in tutte e due
le direzioni: un fucile e' piu' lungo della pellicola. Una tinta unita sembrerebbe un filtro, quindi
nessuna vernice lo e': anche il nero ha le sue scaglie di carbonio.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree

OUT = Path(__file__).resolve().parents[1] / "Resources" / "WeaponPaint"
W, H = 2048, 1024


def noise(cells, seed, octaves=4, gain=0.5):
    """Rumore morbido da 0 a 1 che si ripete ai bordi. `cells` conta le celle in altezza."""
    total, weight, amount = np.zeros((H, W), np.float32), 0.0, 1.0
    for octave in range(octaves):
        n = cells << octave
        if n > H // 2: break
        grid = np.random.default_rng(seed * 97 + octave).random((n, n * 2)).astype(np.float32)
        y, x = np.mgrid[0:H, 0:W].astype(np.float32)
        total += amount * map_coordinates(grid, [y * n / H, x * n / H], order=3, mode="grid-wrap")
        weight += amount
        amount *= gain
    total /= weight
    low, high = np.percentile(total, (0.5, 99.5))
    return np.clip((total - low) / (high - low), 0, 1)


def warped(field, dx, dy):
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    return map_coordinates(field, [y + dy, x + dx], order=1, mode="grid-wrap")


def ramp(field, stops):
    at = [s[0] for s in stops]
    return np.stack([np.interp(field, at, [s[1][c] for s in stops]) for c in range(3)], -1).astype(np.float32)


def mix(a, b, amount): return a + (b - a) * amount[..., None]


def step(low, high, x):
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def blurred(field, sigma): return gaussian_filter(field, sigma, mode="wrap")


def liquid(seed, reach=260, cells=3):
    """Un campo stirato due volte su se' stesso: fa i riccioli dell'inchiostro nell'acqua."""
    a, b = noise(cells, seed, 3) - 0.5, noise(cells, seed + 1, 3) - 0.5
    c = warped(noise(cells, seed + 2, 4), a * reach * 2, b * reach * 2)
    d = warped(noise(cells, seed + 3, 4), b * reach * 2, a * reach * 2)
    return warped(noise(cells, seed + 4, 5), (c - 0.5) * reach * 2.4, (d - 0.5) * reach * 2.4), c, d


def ecto():
    """Resina blu notte e verde acqua, con lampi chiari nelle pieghe, come una pietra lucida."""
    f, c, d = liquid(11, 190, 4)
    color = ramp(f, [(0, (.004, .015, .06)), (.28, (.005, .05, .20)), (.48, (.00, .16, .42)), (.64, (.00, .36, .50)), (.80, (.02, .50, .42)), (1, (.20, .74, .55))])
    color = mix(color, np.array([.10, .04, .34], np.float32), step(.60, .85, c) * .8)
    color = mix(color, np.array([.07, .40, .06], np.float32), step(.70, .92, d) * .75)
    # I lampi stanno dove il campo piega di colpo.
    gy, gx = np.gradient(blurred(f, 1.4))
    fold = np.hypot(gx, gy)
    fold = step(.34, 1, fold / np.percentile(fold, 99.2))
    color = mix(color, np.array([.45, .95, .92], np.float32), fold * .85)
    wisp = 1 - np.abs(warped(noise(6, 63, 4), (c - .5) * 420, (d - .5) * 420) * 2 - 1)
    color = mix(color, np.array([.16, .72, .80], np.float32), step(.86, .99, wisp) * .7)
    return color * (0.70 + 0.55 * blurred(noise(5, 60), 6))[..., None]


def blood():
    """Rosso quasi nero, venato e schizzato di sangue vivo."""
    f, c, _ = liquid(31, 170, 4)
    color = ramp(f, [(0, (.035, .004, .008)), (.4, (.13, .008, .014)), (.7, (.30, .012, .02)), (1, (.46, .02, .03))])
    vein = 1 - np.abs(warped(noise(5, 41, 4), (c - .5) * 220, (f - .5) * 160) * 2 - 1)
    color = mix(color, np.array([.012, .004, .006], np.float32), step(.90, .985, vein) * .92)
    rng = np.random.default_rng(8)
    spots = np.zeros((H, W), np.float32)
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    # Ogni schizzo: una chiazza e le gocce lanciate attorno, piu' piccole quanto piu' lontane.
    for _ in range(15):
        cx, cy, size, aim = rng.random() * W, rng.random() * H, rng.uniform(20, 52), rng.uniform(0, 6.28)
        drops = [(cx, cy, size)]
        for _ in range(46):
            far, turn = size * (1 + rng.exponential(1.5)), aim + rng.normal(0, 0.75)
            drops.append((cx + far * np.cos(turn), cy + far * np.sin(turn), max(1.8, size * rng.uniform(.05, .32) * np.exp(-far / size / 6))))
        for px, py, r in drops:
            reach = int(r * 2.6) + 3
            ys, xs = np.arange(int(py) - reach, int(py) + reach), np.arange(int(px) - reach, int(px) + reach)
            gx, gy = np.meshgrid(xs - px, ys - py)
            spots[np.ix_(ys % H, xs % W)] += np.exp(-(gx * gx + gy * gy) / (r * r) * 1.1)
    wet = step(.42, .50, spots + (noise(20, 44, 3) - .5) * .16)
    shine = step(.0, .16, np.clip(blurred(wet, 5) - .55, 0, 1))
    color = mix(color, np.array([.56, .012, .02], np.float32), wet * .95)
    return mix(color, np.array([.78, .05, .05], np.float32), wet * shine * .45 * noise(9, 45, 3))


def gold():
    """Oro inciso: volute scavate, col fondo scuro che le fa leggere."""
    f, c, d = liquid(51, 150, 3)
    line = np.abs((f * 9 + c * 3) % 1 - .5) * 2
    groove = 1 - step(.05, .17, line)
    lip = step(.16, .30, line) * (1 - step(.30, .52, line))
    color = ramp(noise(3, 57, 4), [(0, (.86, .56, .17)), (.5, (.98, .72, .28)), (1, (1., .84, .44))])
    brushed = blurred(np.random.default_rng(5).random((H, W)).astype(np.float32), (.6, 16))
    color *= (1 + (brushed - .5) * 1.6)[..., None]
    color = mix(color, np.array([1, .90, .58], np.float32), lip * .5)
    return mix(color, np.array([.22, .12, .035], np.float32), groove * .85)


def phosphor():
    """Nero, con le curve di livello accese: di notte si vedono solo quelle."""
    f, c, _ = liquid(71, 120, 3)
    # Mai un numero intero agli estremi: dove il campo e' piatto la linea riempirebbe tutta la macchia.
    height = f * 10.4 + .3
    near = np.abs(height % 1 - .5) * 2
    gy, gx = np.gradient(height)
    slope = np.maximum(np.minimum(np.hypot(gx, gy), .2), .004)
    line = 1 - step(1.6, 3.4, (1 - near) / 2 / slope)      # spessore costante in punti, non in quota
    strong = (np.floor(height + .5) % 4 == 0) * 1.0
    glow = blurred(line, 7) * 1.1 + blurred(line, 2) * .5
    base = ramp(noise(7, 77, 4), [(0, (.010, .014, .012)), (1, (.040, .052, .046))])
    amount = np.clip(line * (.55 + .45 * strong) + glow * .38, 0, 1) * (.35 + .65 * step(.2, .6, c))
    return mix(base, np.array([.34, 1, .22], np.float32), np.clip(amount, 0, 1))


def black():
    """Carbonio forgiato: scaglie schiacciate, ognuna con le fibre nel suo verso."""
    rng = np.random.default_rng(91)
    count = 1500
    seeds = rng.random((count, 2)) * [W, H]
    tiled = np.concatenate([seeds + [i * W, j * H] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    bend = noise(8, 93, 4)
    px, py = x + (bend - .5) * 46, y * 1.0 + (noise(8, 94, 4) - .5) * 46
    # Le scaglie sono lunghe: la distanza si misura stirata lungo il verso del pezzo.
    _, near = cKDTree(tiled * [.55, 1.25]).query(np.stack([px * .55, py * 1.25], -1).reshape(-1, 2), k=2)
    flake = (near % count).reshape(H, W, 2)
    turn, tone = rng.uniform(-1.2, 1.2, count), rng.random(count) ** 1.7
    a = turn[flake[..., 0]]
    # Un'onda lungo la fibra si romperebbe al bordo della pellicola: si legge dal rumore, che si ripete.
    grain = np.random.default_rng(6).random((H, W)).astype(np.float32)
    fibre = np.zeros((H, W), np.float32)
    for k in range(-9, 10): fibre += map_coordinates(grain, [y + np.sin(a) * k * 1.5, x + np.cos(a) * k * 1.5], order=1, mode="grid-wrap")
    fibre = (fibre / 19 - .5) * 4.2
    value = .030 + .115 * tone[flake[..., 0]] + fibre * (.018 + .05 * tone[flake[..., 0]])
    value = np.clip(blurred(value, .7), .008, .30)
    return np.stack([value * .97, value, value * 1.06], -1)


def camouflage(tones, seeds, cells, cuts):
    """Macchie a bordo netto; dentro, un velo di grana e di sbiadito o sembrerebbero ritagli di carta."""
    out = np.empty((H, W, 3), np.float32)
    out[:] = tones[0]
    for tone, seed, cell, cut in zip(tones[1:], seeds, cells, cuts):
        field = .72 * noise(cell, seed, 2) + .28 * noise(cell * 3, seed + 50, 2)
        out = mix(out, np.array(tone, np.float32), step(cut - .008, cut + .008, field))
    grain = blurred(np.random.default_rng(3).random((H, W)).astype(np.float32), .8)
    return out * (0.90 + .16 * noise(6, 99, 4) + (grain - .5) * .22)[..., None]


def forest(): return camouflage([(.135, .155, .080), (.050, .070, .038), (.170, .112, .062), (.016, .018, .015)], (1, 3, 5), (8, 9, 10), (.56, .63, .74))


def snow(): return camouflage([(.50, .53, .56), (.27, .30, .34), (.11, .13, .155), (.68, .70, .72)], (11, 13, 15), (8, 9, 10), (.57, .66, .66))


def sand():
    """Tela del deserto: strisce mosse dal vento, non una tinta unita."""
    f, _, d = liquid(81, 90, 3)
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    drift = noise(3, 83, 3)
    # Un numero intero di giri in altezza: cosi' in fondo la striscia ritrova la prima.
    band = np.sin((y / H * 7 + (f - .5) * 2.6 + (drift - .5) * 2.4) * 2 * np.pi)
    color = np.empty((H, W, 3), np.float32)
    color[:] = (.33, .245, .150)
    color = mix(color, np.array([.190, .130, .072], np.float32), step(.42, .50, band + (noise(12, 85, 3) - .5) * .9))
    color = mix(color, np.array([.075, .052, .032], np.float32), step(.80, .86, band * .75 + (noise(9, 87, 3) - .5) * 1.1))
    color = mix(color, np.array([.45, .36, .24], np.float32), step(.62, .70, -band * .6 + (d - .5) * 1.1))
    grain = blurred(np.random.default_rng(4).random((H, W)).astype(np.float32), .8)
    return color * (.90 + .16 * noise(6, 89, 4) + (grain - .5) * .24)[..., None]


PATTERNS = {"black": black, "sand": sand, "forest": forest, "snow": snow, "blood": blood, "ecto": ecto, "phosphor": phosphor, "gold": gold}


def main():
    OUT.mkdir(exist_ok=True)
    for name in sys.argv[1:] or PATTERNS:
        # I colori qui sopra sono come si vedono, non lineari: vanno nel file cosi'.
        picture = Image.fromarray((np.clip(PATTERNS[name](), 0, 1) ** (1 / 1.35) * 255).astype(np.uint8))
        path = OUT / f"pattern_{name}.jpg"
        picture.save(path, quality=84)
        print(name, path.stat().st_size // 1000, "kB")


if __name__ == "__main__": main()
