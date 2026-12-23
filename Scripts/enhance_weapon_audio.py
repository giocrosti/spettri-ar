"""Costruisce gli spari del gioco dai colpi registrati in Scripts/weapon_audio.

Le registrazioni CC0 erano tagliate dopo un quarto di secondo: restava lo schiocco e
mancavano la spinta e la stanza che risponde, cioe' quello che fa sembrare vero uno
sparo al chiuso. Qui si aggiungono, sempre in modo deterministico.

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


def main():
    for name, profile in GUNS.items():
        for index in (1, 2, 3):
            write(OUTPUT / f"{name}_{index}.wav", build(name, index, **profile))


if __name__ == "__main__":
    main()
