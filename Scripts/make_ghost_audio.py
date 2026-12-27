"""Sintetizza i suoni della partita coi fantasmi: voci, buio, colpi a vuoto e musica.

Uso: python Scripts/make_ghost_audio.py [nome ...]
Sono originali del progetto. Una registrazione vera con lo stesso nome li sostituisce: chi l'aggiunge
la toglie da questo elenco, o rilanciando lo script tornerebbe la voce sintetica.
"""

import sys
import wave
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 44100
OUTPUT = Path(__file__).resolve().parents[1] / "Resources" / "Audio"


def clock(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def band(signal, low, high, order=2):
    low, high = max(20, low), min(high, RATE * 0.45)
    return sosfilt(butter(order, [low, high], "band", fs=RATE, output="sos"), signal)


def lowpass(signal, cut, order=2):
    return sosfilt(butter(order, cut, "low", fs=RATE, output="sos"), signal)


def room(signal, seconds, wet, random, dark=3500):
    """Una stanza vuota: senza coda una voce sembra uscire dal telefono."""
    t = clock(seconds)
    tail = lowpass(random.standard_normal(len(t)) * np.exp(-t * 6.5 / seconds), dark)
    tail /= np.sqrt(np.sum(tail ** 2))
    return np.concatenate([signal, np.zeros(len(tail) - 1)]) + wet * fftconvolve(signal, tail)


def shape(t, seconds, attack, release):
    return np.clip(t / attack, 0, 1) * np.clip((seconds - t) / release, 0, 1)


def voice(random, seconds, pitch, vowels, breath, rough=0.0, cents=22, attack=0.18, release=0.5):
    """Corda vocale piu' fiato, dentro tre risonanze che si spostano: `vowels` sono le forme della bocca nel tempo."""
    t = clock(seconds)
    part = t / seconds
    curve = np.interp(part, np.linspace(0, 1, len(pitch)), pitch)
    wander = np.interp(t, np.linspace(0, seconds, max(3, int(seconds * 7))), random.standard_normal(max(3, int(seconds * 7))))
    curve = curve * 2 ** ((wander * cents + 18 * np.sin(2 * np.pi * 5.1 * t) * part) / 1200)
    phase = np.cumsum(curve) / RATE
    # Due corde appena scordate: una sola suona come un sintetizzatore.
    cord = (phase % 1) ** 1.7 + 0.6 * (((phase * 1.007) + 0.3) % 1) ** 1.7
    if rough:
        cord *= 1 + rough * np.sign(np.sin(2 * np.pi * phase / 2)) * 0.5
    air = random.standard_normal(len(t))
    source = (1 - breath) * (cord - cord.mean()) + breath * 0.55 * air
    result = np.zeros(len(t))
    # Le risonanze si muovono a tratti sovrapposti: un filtro che cambia di colpo schiocca.
    steps = max(6, int(seconds * 14))
    centers = np.linspace(0, seconds, steps)
    width = centers[1] - centers[0]
    for center in centers:
        window = np.clip(1 - np.abs(t - center) / width, 0, 1)
        first, last = np.argmax(window > 0), len(window) - np.argmax(window[::-1] > 0)
        begin = max(0, first - 2000)
        piece = source[begin:last]
        mouth = [np.interp(center / seconds, np.linspace(0, 1, len(vowels)), [v[k] for v in vowels]) for k in range(3)]
        mixed = sum(gain * band(piece, freq / 1.13, freq * 1.13) for freq, gain in zip(mouth, (1.0, 0.65, 0.32)))
        result[begin:last] += mixed * window[begin:last]
    return result * shape(t, seconds, attack, release)


OO, AH, UH, EE, AA = (330, 760, 2300), (720, 1150, 2500), (520, 1000, 2350), (310, 2150, 2900), (850, 1600, 2900)


def moan(random, i):
    pitch = [(118, 142, 128, 92), (104, 98, 126, 84), (150, 132, 138, 104), (96, 121, 113, 78)][i]
    vowels = [(OO, UH, OO), (UH, OO, OO), (OO, AH, UH, OO), (UH, AH, OO)][i]
    return room(voice(random, (1.9, 2.3, 1.7, 2.1)[i], pitch, vowels, 0.42, attack=0.35, release=0.8), 1.1, 0.75, random)


def attack(random, i):
    pitch = [(150, 260, 210), (130, 215, 240), (175, 290, 180)][i]
    return room(voice(random, (0.72, 0.82, 0.62)[i], pitch, (UH, AA, AH), 0.45, rough=0.9, attack=0.05, release=0.25), 0.5, 0.45, random)


def death(random, i):
    pitch = [(260, 210, 90, 50), (220, 240, 120, 60), (300, 180, 110, 44), (240, 150, 130, 58)][i]
    seconds = (1.5, 1.7, 1.3, 1.6)[i]
    body = voice(random, seconds, pitch, (AA, AH, OO), 0.55, rough=0.4, attack=0.03, release=0.9)
    t = clock(seconds)
    # Lo sfiato della stoffa che si svuota.
    body += 0.35 * np.abs(body).max() * band(random.standard_normal(len(t)), 500, 3800) * np.exp(-t * 3) / 2.5
    return room(body, 1.3, 0.8, random)


def inhale(random, i):
    seconds = 0.9
    t = clock(seconds)
    air = random.standard_normal(len(t))
    rise = band(air, 900, 2200) * (t / seconds) + band(air, 2400, 5200) * (t / seconds) ** 2 * 0.8
    choke = voice(random, seconds, [(190, 330), (170, 380)][i], (UH, EE), 0.75, rough=1.2, attack=0.3, release=0.06)
    return room(rise / np.abs(rise).max() + 0.8 * choke / np.abs(choke).max(), 0.3, 0.25, random) * 1.0


def scream(random, i):
    pitch = [(420, 760, 700, 430), (500, 690, 820, 380), (380, 840, 640, 460)][i]
    cry = voice(random, 1.15, pitch, (AA, AA, AH), 0.34, rough=1.1, cents=45, attack=0.03, release=0.35)
    return room(np.tanh(cry / np.abs(cry).max() * 2.6), 0.9, 0.5, random, dark=5500)


def growl(random, i):
    pitch = [(62, 70, 48), (55, 64, 58, 44), (70, 52, 46)][i]
    low = voice(random, (2.2, 2.5, 2.0)[i], pitch, (OO, UH, OO), 0.30, rough=1.4, attack=0.3, release=0.8)
    return room(np.tanh(low / np.abs(low).max() * 1.8), 1.2, 0.6, random, dark=1800)


def cast(random, i):
    roar = voice(random, 0.85, [(80, 170, 120), (92, 150, 175)][i], (UH, AA, AH), 0.42, rough=1.5, attack=0.04, release=0.3)
    t = clock(0.85)
    whoosh = band(random.standard_normal(len(t)), 250, 1400) * np.exp(-((t - 0.42) / 0.16) ** 2)
    return room(np.tanh(roar / np.abs(roar).max() * 2) + 0.7 * whoosh / np.abs(whoosh).max(), 0.6, 0.45, random, dark=2500)


def giggle(random, i):
    count = (4, 5, 6, 5)[i]
    base = (430, 480, 395, 520)[i]
    out = np.zeros(int(1.1 * RATE))
    at = 0.0
    for step in range(count):
        length = random.uniform(0.085, 0.12)
        note = base * (1.16 - 0.06 * step) * random.uniform(0.96, 1.05)
        piece = voice(random, length, (note * 1.12, note * 0.9), (EE, AA), 0.32, cents=30, attack=0.012, release=0.05)
        start = int(at * RATE)
        out[start:start + len(piece)] += piece / np.abs(piece).max() * (1 - 0.09 * step)
        at += length + random.uniform(0.03, 0.06)
    return room(out[:int((at + 0.02) * RATE)], 0.6, 0.45, random)


def land(random, i):
    t = clock(0.3)
    thud = np.sin(2 * np.pi * (95 - 20 * i) * t * (1 - 0.5 * t)) * np.exp(-t * 26)
    cloth = band(random.standard_normal(len(t)), 700, 3600) * np.exp(-((t - 0.05) / 0.045) ** 2)
    return room(thud + 0.35 * cloth / np.abs(cloth).max(), 0.25, 0.2, random)


def flicker(random, i):
    t = clock(0.42)
    buzz = np.sign(np.sin(2 * np.pi * 100 * t)) * 0.4 + np.sin(2 * np.pi * 200 * t) * 0.3
    gate = np.zeros(len(t))
    for start, length in ((0.0, 0.05), (0.09, 0.03), (0.16, 0.11), (0.31, 0.05)):
        gate[(t >= start) & (t < start + length)] = 1
    gate = lowpass(gate, 220)
    ticks = np.zeros(len(t))
    for start in (0.0, 0.09, 0.16, 0.31):
        far = t - start
        ticks += np.where(far >= 0, np.exp(-np.maximum(far, 0) * 900), 0) * random.standard_normal(len(t))
    return room(band(buzz, 90, 5200) * gate + 0.8 * band(ticks, 1800, 9000), 0.3, 0.2, random)


def clack(random, i, tones, length, thump):
    t = clock(length)
    out = np.zeros(len(t))
    for start, weight in ((0.0, 0.55), (0.028, 1.0)):
        far = np.maximum(t - start, 0)
        hit = sum(np.sin(2 * np.pi * tone * far) * np.exp(-far * (130 + tone / 14)) for tone in tones)
        out += weight * np.where(t >= start, hit + 0.8 * band(random.standard_normal(len(t)), 1500, 8000) * np.exp(-far * 420), 0)
        out += weight * thump * np.where(t >= start, np.sin(2 * np.pi * 85 * far) * np.exp(-far * 40), 0)
    return out


def switch(random, i):
    return room(clack(random, i, (820, 1370, 2210), 0.16, 1.1), 0.9, 0.55, random)


def torch(random, i):
    return clack(random, i, (2350, 3720, 5100), 0.09, 0.15)


def wall(random, i):
    t = clock(0.34)
    out = band(random.standard_normal(len(t)), 300, 6500) * np.exp(-t * 48) + 1.4 * np.sin(2 * np.pi * 130 * t) * np.exp(-t * 55)
    # I calcinacci che cadono.
    for _ in range(14):
        far = np.maximum(t - random.uniform(0.05, 0.28), 0)
        out += random.uniform(0.04, 0.14) * np.sin(2 * np.pi * random.uniform(1800, 5200) * far) * np.exp(-far * 260) * (far > 0)
    return room(out, 0.35, 0.3, random)


def wood(random, i):
    t = clock(0.28)
    modes = sum(g * np.sin(2 * np.pi * f * t) * np.exp(-t * d) for f, g, d in ((210, 1, 30), (445, 0.8, 42), (790, 0.5, 60), (1320, 0.3, 85)))
    crack = band(random.standard_normal(len(t)), 900, 7000) * np.exp(-t * 120)
    return room(modes + 0.9 * crack, 0.3, 0.25, random)


def glass(random, i):
    t = clock(0.7)
    out = 0.8 * band(random.standard_normal(len(t)), 2500, 12000) * np.exp(-t * 90)
    for _ in range(26):
        far = np.maximum(t - random.exponential(0.09), 0)
        out += random.uniform(0.05, 0.28) * np.sin(2 * np.pi * random.uniform(2600, 9800) * far) * np.exp(-far * random.uniform(14, 60)) * (far > 0)
    return room(out, 0.4, 0.2, random, dark=8000)


def banished(random, i):
    t = clock(0.42)
    bell = sum(g * np.sin(2 * np.pi * f * t) * np.exp(-t * d) for f, g, d in ((784, 1, 11), (1176, 0.7, 13), (1870, 0.25, 22)))
    air = band(random.standard_normal(len(t)), 1200, 6000) * np.exp(-((t - 0.05) / 0.05) ** 2)
    return bell * np.clip(t / 0.004, 0, 1) + 0.12 * air


# La musica: sedici secondi che girano in tondo a 90 battiti. Le due tracce partono insieme e si sommano.
LOOP = 16.0


def looped(signal):
    """Le code oltre la fine rientrano all'inizio: la giunta non si sente."""
    size = int(LOOP * RATE)
    out = np.zeros(size)
    for start in range(0, len(signal), size):
        piece = signal[start:start + size]
        out[:len(piece)] += piece
    return out


def tension(random, i):
    t = clock(LOOP)
    whole = lambda f: round(f * LOOP) / LOOP  # Un numero intero di giri nel ciclo.
    swell = lambda turns, at: 0.5 - 0.5 * np.cos(2 * np.pi * (turns * t / LOOP + at))
    drone = np.zeros(len(t))
    for note, gain in ((36.7, 0.9), (55.0, 0.8), (73.4, 0.5), (77.8, 0.22), (110.0, 0.22)):
        for detune in (-0.125, 0.0625, 0.1875):
            drone += gain * np.sin(2 * np.pi * whole(note + detune) * t + random.uniform(0, 6)) / 3
    drone *= 0.65 + 0.35 * swell(2, 0)
    strings = np.zeros(len(t))
    for note, at in ((293.7, 0.0), (311.1, 0.35), (440.0, 0.6)):
        saw = sum(np.sin(2 * np.pi * whole(note) * h * t + random.uniform(0, 6)) / h for h in range(1, 7))
        strings += saw * swell(1, at) ** 3 * 0.10
    wind = np.fft.irfft(np.fft.rfft(random.standard_normal(len(t))) * np.exp(-((np.fft.rfftfreq(len(t), 1 / RATE) - 420) / 160) ** 2), len(t))
    wind *= (0.3 + 0.7 * swell(3, 0.2)) / np.abs(wind).max()
    return drone + strings + 0.30 * wind


def fight(random, i):
    beat = 60 / 90
    out = np.zeros(int((LOOP + 3) * RATE))

    def put(at, sound):
        start = int(at * RATE)
        out[start:start + len(sound)] += sound

    d = clock(0.55)
    drum = np.sin(2 * np.pi * np.cumsum(48 + 70 * np.exp(-d * 34)) / RATE) * np.exp(-d * 7.5)
    drum += 0.18 * band(random.standard_normal(len(d)), 200, 1800) * np.exp(-d * 60)
    s = clock(0.14)
    tick = band(random.standard_normal(len(s)), 3500, 9500) * np.exp(-s * 55)
    for index in range(24):
        put(index * beat, drum * (1.0 if index % 4 == 0 else 0.72))
        if index % 4 == 3:
            put((index + 0.5) * beat, drum * 0.55)
            put((index + 0.75) * beat, drum * 0.65)
        for half in (0, 0.5):
            put((index + half) * beat, tick * (0.05 if half == 0 else 0.09))
    n = clock(0.30)
    for index in range(48):
        note = (73.4, 73.4, 77.8, 73.4, 73.4, 69.3, 73.4, 87.3)[index % 8] * (2 if index >= 24 and index % 8 == 7 else 1)
        saw = sum(np.sin(2 * np.pi * note * h * n) / h for h in range(1, 9))
        put(index * beat / 2, lowpass(saw, 620) * np.exp(-n * 9) * np.clip(n / 0.006, 0, 1) * 0.30)
    return looped(room(out[:int(LOOP * RATE)], 1.4, 0.35, random, dark=2200))


SOUNDS = {
    "ghostMoan": (moan, 4, 0.62), "ghostAttack": (attack, 3, 0.85), "ghostDeath": (death, 4, 0.80),
    "ghostInhale": (inhale, 2, 0.72), "ghostScream": (scream, 3, 0.95), "crimsonMoan": (growl, 3, 0.85),
    "crimsonCast": (cast, 2, 0.90), "miniGiggle": (giggle, 4, 0.62), "miniLand": (land, 2, 0.70),
    "lampFlicker": (flicker, 1, 0.50), "lampSwitch": (switch, 1, 0.92), "torchClick": (torch, 1, 0.60),
    "impactWall": (wall, 1, 0.70), "impactWood": (wood, 1, 0.75), "impactGlass": (glass, 1, 0.62),
    "banished": (banished, 1, 0.55), "ghostTension": (tension, 1, 0.50), "ghostFight": (fight, 1, 0.72),
}


def main():
    wanted = sys.argv[1:] or list(SOUNDS)
    for name in wanted:
        make, count, level = SOUNDS[name]
        for i in range(count):
            random = np.random.default_rng(sum(map(ord, name)) * 100 + i)
            sound = make(random, i)
            sound = sound - sound.mean()
            loop = name in ("ghostTension", "ghostFight")
            if not loop:
                # Il silenzio in coda occupa spazio e tiene impegnata una voce.
                loud = np.nonzero(np.abs(sound) > np.abs(sound).max() * 0.004)[0]
                sound = sound[:loud[-1] + 1]
                fade = min(len(sound) // 4, 900)
                sound[-fade:] *= np.linspace(1, 0, fade)
                sound[:44] *= np.linspace(0, 1, 44)
            sound = sound / np.abs(sound).max() * level
            path = OUTPUT / (f"{name}_{i + 1}.wav" if count > 1 else f"{name}.wav")
            with wave.open(str(path), "wb") as out:
                out.setnchannels(1)
                out.setsampwidth(2)
                out.setframerate(RATE)
                out.writeframes((sound * 32767).astype("<i2").tobytes())
            print(f"{path.name:22} {len(sound) / RATE:5.2f} s  rms {np.sqrt(np.mean(sound ** 2)):.3f}")


if __name__ == "__main__":
    main()
