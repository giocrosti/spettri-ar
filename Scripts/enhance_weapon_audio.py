"""Costruisce gli spari del gioco dai colpi registrati in Scripts/weapon_audio.

Le registrazioni CC0 erano tagliate dopo un quarto di secondo: restava lo schiocco e
mancavano la spinta e la stanza che risponde, cioe' quello che fa sembrare vero uno
sparo al chiuso. Qui si aggiungono, sempre in modo deterministico.

Da quelle stesse registrazioni, abbassate e sommate, o da sintesi, nascono anche
i segnali delle armi senza un campione proprio (vedi EXTRAS).

Uso: python Scripts/enhance_weapon_audio.py   (serve numpy)
"""

import wave
from pathlib import Path

import numpy as np

RATE = 44100
SOURCE = Path(__file__).resolve().parent / "weapon_audio"
OUTPUT = Path(__file__).resolve().parents[1] / "Resources" / "Audio"
# spinta: saturazione del colpo; tonfo: frequenza e livello; stanza: durata e livello;
# meccanica: ritardo e livello del carrello.
GUNS = {
    "p9": dict(spinta=2.6, tonfo=(150, 0.42), stanza=(0.42, 0.30), meccanica=(0.048, 0.10)),
    "m45": dict(spinta=3.0, tonfo=(110, 0.60), stanza=(0.52, 0.34), meccanica=(0.055, 0.12)),
    "smg9": dict(spinta=2.4, tonfo=(126, 0.50), stanza=(0.34, 0.24), meccanica=(0.036, 0.07)),
    "pdw57": dict(spinta=2.6, tonfo=(140, 0.42), stanza=(0.34, 0.26), meccanica=(0.034, 0.06)),
    "ar556": dict(spinta=3.2, tonfo=(96, 0.70), stanza=(0.55, 0.36), meccanica=(0.042, 0.06)),
    "ak762": dict(spinta=3.6, tonfo=(92, 0.75), stanza=(0.62, 0.38), meccanica=(0.050, 0.08)),
}


def read(path):
    with wave.open(str(path)) as file:
        data = np.frombuffer(file.readframes(file.getnframes()), dtype="<i2")
    return data.reshape(-1, 2) / 32768


def write(path, samples):
    with wave.open(str(path), "wb") as file:
        file.setnchannels(2)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes((samples * 32767).round().astype("<i2").tobytes())


def band(samples, low, high):
    """Filtro morbido nel dominio della frequenza, un canale per colonna."""
    size = 2 * len(samples)
    spectrum = np.fft.rfft(samples, size, axis=0)
    f = np.fft.rfftfreq(size, 1 / RATE)
    gain = 1 / np.sqrt(1 + (f / high) ** 4)
    if low > 0:
        gain = gain * np.sqrt((f / low) ** 4 / (1 + (f / low) ** 4))
    return np.fft.irfft(spectrum * gain[:, None], size, axis=0)[: len(samples)]


def room(duration, rng):
    """Risposta di una stanza arredata: riflessi netti, poi una coda che si scurisce."""
    count = int(duration * RATE)
    t = np.arange(count) / RATE
    noise = rng.standard_normal((count, 2))
    decay = np.exp(-6.9 * t / duration)[:, None]
    bright = band(noise, 160, 6500) * np.exp(-26 * t)[:, None]
    dark = band(noise, 110, 1900)
    tail = (bright + dark) * decay * np.minimum(1, t / 0.012)[:, None]
    tail /= np.sqrt((tail ** 2).sum(axis=0))
    for delay, level in ((0.0061, 0.55), (0.0098, -0.46), (0.0147, 0.38), (0.0213, -0.30), (0.0302, 0.22)):
        for channel in range(2):
            place = int((delay * (1 + 0.13 * channel) + rng.uniform(0, 0.0012)) * RATE)
            tail[place, channel] += level
    return tail


def convolve(samples, response):
    count = len(samples) + len(response) - 1
    size = 1 << (count - 1).bit_length()
    product = np.fft.rfft(samples, size, axis=0) * np.fft.rfft(response, size, axis=0)
    return np.fft.irfft(product, size, axis=0)[:count]


def build(name, index, spinta, tonfo, stanza, meccanica):
    rng = np.random.default_rng(sum(map(ord, name)) * 10 + index)
    dry = read(SOURCE / f"{name}_{index}.wav")
    dry = band(dry, 110, 16000)
    dry = dry / np.abs(dry).max()
    # Lo schiocco: e' la banda che un telefono riproduce meglio.
    crack = band(dry, 1300, 9000)
    dry = dry + 0.7 * crack / np.abs(crack).max() * np.exp(-np.arange(len(dry)) / (0.05 * RATE))[:, None]
    dry = dry / np.abs(dry).max()
    count = int((0.16 + stanza[0]) * RATE)
    shot = np.zeros((count, 2))
    length = min(count, len(dry))
    # La saturazione schiaccia il picco e alza il corpo: piu' forte senza superare il massimo.
    shot[:length] = np.tanh(spinta * dry[:length]) / np.tanh(spinta)

    t = np.arange(count) / RATE
    base, level = tonfo
    base *= 1 + (index - 2) * 0.04
    # La frequenza scende di colpo. Le armoniche servono all'altoparlante del telefono,
    # che sotto i 200 Hz non rende quasi niente.
    phase = 2 * np.pi * (base * t + base * 1.6 * 0.018 * (1 - np.exp(-t / 0.018)))
    thump = np.tanh(2.4 * np.sin(phase) * np.exp(-t / 0.045)) * np.minimum(1, t / 0.0012)
    shot += level * thump[:, None]
    # Il soffio dei gas subito dopo lo schiocco.
    gas = band(rng.standard_normal((count, 2)), 220, 2600) * np.exp(-t / 0.030)[:, None]
    shot += 0.30 * gas / np.abs(gas).max() * np.minimum(1, t / 0.002)[:, None]

    delay, amount = meccanica
    action = read(OUTPUT / f"slide_{index}.wav")
    action = action / np.abs(action).max()
    start = int(delay * RATE)
    room_left = min(len(action), count - start, int(0.16 * RATE))
    fade = np.linspace(1, 0, room_left)[:, None]
    shot[start : start + room_left] += amount * action[:room_left] * fade

    wet = convolve(shot, room(stanza[0], rng))[:count]
    mix = shot + stanza[1] * wet / np.abs(wet).max() * np.abs(shot).max()
    mix = band(mix, 48, 15000)
    mix = np.tanh(1.5 * mix / np.abs(mix).max())
    mix *= 0.96 / np.abs(mix).max()
    mix *= np.minimum(1, (count - 1 - np.arange(count)) / (0.06 * RATE))[:, None]
    return mix


def recording(name, index, speed):
    """Una registrazione rallentata (speed < 1 = piu' grave), portata al picco 1."""
    data = read(SOURCE / f"{name}_{index}.wav")
    cursor = np.arange(int((len(data) - 1) / speed)) * speed
    old = np.arange(len(data))
    slow = np.stack([np.interp(cursor, old, data[:, c]) for c in (0, 1)], axis=1)
    return slow / np.abs(slow).max()


def stack(count, layers):
    """Somma strati (campioni, ritardo in secondi, livello) in un buffer lungo count."""
    mix = np.zeros((count, 2))
    for samples, delay, level in layers:
        start = int(delay * RATE)
        length = max(0, min(len(samples), count - start))
        mix[start : start + length] += level * samples[:length]
    return mix


def noise(count, rng, low, high, decay):
    samples = band(rng.standard_normal((count, 2)), low, high)
    samples /= np.abs(samples).max()
    return samples * np.exp(-np.arange(count) / (decay * RATE))[:, None]


def boom(count, start, drop, decay):
    """Spinta bassa che cala di tono; la saturazione la rende udibile dal telefono."""
    t = np.arange(count) / RATE
    phase = 2 * np.pi * (start * t + start * drop * 0.03 * (1 - np.exp(-t / 0.03)))
    wave_ = np.tanh(2.6 * np.sin(phase) * np.exp(-t / decay)) * np.minimum(1, t / 0.0012)
    return np.repeat(wave_[:, None], 2, axis=1)


def finish(mix, peak, drive, fade):
    mix = band(mix, 40, 15000)
    mix = np.tanh(drive * mix / np.abs(mix).max())
    mix *= peak / np.abs(mix).max()
    count = len(mix)
    ramp = np.minimum(1, np.arange(count) / 30)
    ramp *= np.minimum(1, (count - 1 - np.arange(count)) / (fade * RATE))
    return mix * ramp[:, None]


def with_room(dry, duration, level, rng):
    wet = convolve(dry, room(duration, rng))[: len(dry)]
    return dry + level * wet / np.abs(wet).max() * np.abs(dry).max()


def click(index, speed, length):
    """Il primo scatto netto del carrello, rallentato: serve alla pompa."""
    data = read(OUTPUT / f"slide_{index}.wav")
    level = np.abs(data).max(axis=1)
    onset = max(0, int(np.argmax(level > 0.25 * level.max())) - 40)
    cursor = onset + np.arange(int(length * RATE)) * speed
    old = np.arange(len(data))
    part = np.stack([np.interp(cursor, old, data[:, c], right=0) for c in (0, 1)], axis=1)
    part *= np.minimum(1, np.linspace(3, 0, len(part)))[:, None]
    return part / np.abs(part).max()


def sg12(index, rng, pitch):
    count = int(0.80 * RATE)
    shot = stack(count, [
        (recording("m45", index, 0.62 * pitch), 0, 1.0),
        (recording("ak762", index, 0.70 * pitch), 0.004, 0.9),
        (boom(count, 66 * pitch, 1.7, 0.085), 0, 1.0),
        (noise(count, rng, 90, 2400, 0.055), 0, 0.8),
    ])
    shot = finish(with_room(np.tanh(1.1 * shot), 0.55, 0.30, rng), 0.96, 0.8, 0.08)
    # La pompa va dopo la compressione, altrimenti la coda del boato la coprirebbe.
    shot += stack(count, [(click(index, 0.78 * pitch, 0.10), 0.35, 0.34),
                          (click(index, 0.96 * pitch, 0.11), 0.49, 0.42)])
    return shot * min(1, 0.96 / np.abs(shot).max())


def mg5(index, rng, pitch):
    count = int(0.66 * RATE)
    shot = stack(count, [
        (recording("ak762", index, 0.84 * pitch), 0, 1.0),
        (recording("ar556", index, 0.76 * pitch), 0.003, 0.7),
        (boom(count, 76 * pitch, 1.6, 0.060), 0, 0.85),
        (noise(count, rng, 180, 2800, 0.032), 0, 0.35),
    ])
    return finish(with_room(np.tanh(1.0 * shot), 0.48, 0.30, rng), 0.96, 0.6, 0.07)


def gl40(index, rng, pitch):
    """Solo il tonfo del tubo: senza schiocco, l'esplosione e' un altro segnale."""
    count = int(0.48 * RATE)
    t = np.arange(count) / RATE
    # L'altoparlante del telefono sotto i 300 Hz rende poco: il tubo suona anche sulle armoniche.
    tube = sum(k * np.sin(2 * np.pi * 172 * n * pitch * t) * np.exp(-t / d) for n, k, d in ((1, 0.6, 0.060), (3, 1.0, 0.050), (5, 0.6, 0.030)))
    tube *= np.minimum(1, t / 0.002)
    shot = stack(count, [
        (band(recording("m45", index, 0.42 * pitch), 60, 900), 0, 0.8),
        (boom(count, 68 * pitch, 1.3, 0.075), 0, 0.55),
        (np.repeat(tube[:, None], 2, axis=1), 0.004, 0.75),
        (noise(count, rng, 350, 1800, 0.040), 0, 0.90),
    ])
    shot = band(with_room(shot, 0.30, 0.22, rng), 0, 3200)
    return finish(shot, 0.92, 1.8, 0.08)


def tz9(index, rng, pitch):
    """Sintesi: ronzio di rete distorto e scintille a caso, diverse fra i canali."""
    count = int(0.38 * RATE)
    t = np.arange(count) / RATE
    hum = 2 * np.pi * 104 * pitch * t
    buzz = np.tanh(3 * (np.sin(hum) + 0.6 * np.sin(3.01 * hum))) * (0.65 + 0.35 * np.sign(np.sin(2 * np.pi * 47 * t)))
    buzz = band(np.repeat(buzz[:, None], 2, axis=1), 280, 6500)
    sparks = (rng.random((count, 2)) < 0.016) * rng.standard_normal((count, 2))
    sparks = band(convolve_short(sparks, rng), 1400, 11000)
    # Sul percentile e non sul picco: una scintilla fortunata abbasserebbe tutte le altre.
    sparks = np.clip(sparks / np.percentile(np.abs(sparks), 99.5), -1, 1)
    buzz /= np.abs(buzz).max()
    mix = 0.55 * buzz * np.exp(-t / 0.20)[:, None] + 1.0 * sparks * np.exp(-t / 0.16)[:, None]
    mix += 0.7 * noise(count, rng, 2000, 9000, 0.012)
    return finish(mix, 0.80, 2.4, 0.06)


def convolve_short(impulses, rng):
    """Ogni scintilla e' uno scoppiettio di due millisecondi, non un campione solo."""
    length = int(0.002 * RATE)
    grain = rng.standard_normal((length, 2)) * np.exp(-np.arange(length) / (0.0004 * RATE))[:, None]
    return convolve(impulses, grain)[: len(impulses)]


def vx6(index, rng, pitch):
    """Si ripete 20 volte al secondo: corto e asciutto, con pochi bassi."""
    count = int(0.13 * RATE)
    shot = stack(count, [
        (recording("ar556", index, 1.04 * pitch), 0, 1.0),
        (recording("pdw57", index, 0.90 * pitch), 0, 0.5),
        (boom(count, 118 * pitch, 1.4, 0.018), 0, 0.45),
    ])
    shot = band(shot, 140, 12000) * np.exp(-np.arange(count) / (0.032 * RATE))[:, None]
    return finish(with_room(shot, 0.07, 0.16, rng), 0.82, 1.8, 0.03)


def sr8(index, rng, pitch):
    count = int(1.55 * RATE)
    crack = band(recording("ar556", index, 0.92 * pitch), 1200, 10000)
    shot = stack(count, [
        (recording("ak762", index, 0.74 * pitch), 0, 1.0),
        (recording("m45", index, 0.60 * pitch), 0.005, 0.7),
        (crack / np.abs(crack).max(), 0, 0.9),
        (boom(count, 72 * pitch, 2.0, 0.095), 0, 0.9),
        (noise(count, rng, 150, 5000, 0.045), 0, 0.6),
    ])
    shot = np.tanh(2.2 * shot)
    # Un'eco lontana prima della coda: e' quello che dice "calibro grosso".
    shot += stack(count, [(band(shot, 100, 2400), 0.11, 0.22), (band(shot, 100, 1400), 0.23, 0.12)])
    return finish(with_room(shot, 1.35, 0.52, rng), 0.98, 1.8, 0.25)


def explosion(index, rng, pitch):
    count = int(1.20 * RATE)
    debris = (rng.random((count, 2)) < 0.0025) * rng.standard_normal((count, 2))
    debris = band(convolve_short(debris, rng), 500, 6000)
    debris *= np.exp(-np.arange(count) / (0.35 * RATE))[:, None] / np.abs(debris).max()
    blast = stack(count, [
        (recording("ak762", index, 0.34 * pitch), 0, 0.9),
        (recording("m45", index, 0.27 * pitch), 0.018, 0.7),
        (boom(count, 46 * pitch, 2.2, 0.28), 0, 1.0),
        (noise(count, rng, 50, 900, 0.30), 0, 0.9),
        (noise(count, rng, 700, 8000, 0.050), 0, 0.7),
    ])
    mix = with_room(np.tanh(1.0 * blast), 0.90, 0.34, rng) + stack(count, [(debris, 0.09, 0.30)])
    return finish(mix, 0.97, 0.7, 0.30)


def spinup(index, rng, pitch):
    """Sintesi: motore elettrico che sale e canne che scattano fino a 20 al secondo."""
    count = int(0.70 * RATE)
    t = np.arange(count) / RATE
    rise = t / t[-1]
    turns = 2 * np.pi * np.cumsum((38 + 300 * rise ** 1.6) * pitch) / RATE
    motor = np.sin(turns) + 0.45 * np.sin(2 * turns) + 0.25 * np.sin(5.03 * turns)
    motor = np.repeat((motor * (0.25 + 0.75 * rise))[:, None], 2, axis=1)
    barrels = np.cumsum(20 * rise ** 1.2) / RATE
    ticks = np.concatenate(([0], np.nonzero(np.diff(np.floor(barrels)))[0]))
    tick = click(index, 1.5 * pitch, 0.022)
    mix = 0.45 * motor + stack(count, [(tick, place / RATE, 0.30) for place in ticks[1:]])
    mix += noise(count, rng, 600, 4000, 10) * (0.18 * rise ** 2)[:, None]
    mix *= np.minimum(1, t / 0.02)[:, None]
    return finish(mix, 0.50, 1.2, 0.025)


# Segnali delle armi nuove: nessuna registrazione propria, si ricavano dalle altre.
EXTRAS = (sg12, mg5, gl40, tz9, vx6, sr8, explosion, spinup)


def build_extra(recipe, index):
    rng = np.random.default_rng(sum(map(ord, recipe.__name__)) * 10 + index)
    return recipe(index, rng, 1 + (index - 2) * 0.035)


def main():
    for name, profile in GUNS.items():
        for index in (1, 2, 3):
            write(OUTPUT / f"{name}_{index}.wav", build(name, index, **profile))
    for recipe in EXTRAS:
        for index in (1, 2, 3):
            write(OUTPUT / f"{recipe.__name__}_{index}.wav", build_extra(recipe, index))


if __name__ == "__main__":
    main()
