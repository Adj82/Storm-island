"""Synthesises the board's sound effects (no recordings, so nothing to license).

python tools/sound/make_sounds.py [name ...]
Writes assets/sounds/isles_*.wav: short cues at 44.1 kHz mono, and a rain-and-surf loop (only the
named ones if names are given, e.g. `flood strike`).

The disasters' sounds follow their animations on the boards (board_fx.dart, disasters.js): the
Flood's and the Volcano's play from the moment it strikes; lava, strike and shield play once per
landing or building struck, at its moment.
"""
from contextlib import contextmanager
import os
import wave

import numpy as np
from scipy import signal

SR = 44100
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'sounds')
rng = np.random.default_rng(7)


@contextmanager
def seeded(seed):
    """Its own random numbers, so remaking one sound leaves the others as they were."""
    global rng
    kept, rng = rng, np.random.default_rng(seed)
    try:
        yield
    finally:
        rng = kept


def t(seconds):
    return np.arange(int(SR * seconds)) / SR


def noise(seconds):
    return rng.standard_normal(int(SR * seconds))


def env(n, attack, decay, curve=4.0):
    """An attack-then-exponential-decay envelope over n samples."""
    x = np.arange(n) / SR
    a = np.clip(x / max(attack, 1e-4), 0, 1)
    d = np.exp(-curve * np.clip(x - attack, 0, None) / max(decay, 1e-4))
    return a * d


def band(x, lo, hi, order=4):
    sos = signal.butter(order, [lo, hi], btype='band', fs=SR, output='sos')
    return signal.sosfilt(sos, x)


def low(x, hz, order=4):
    return signal.sosfilt(signal.butter(order, hz, btype='low', fs=SR, output='sos'), x)


def high(x, hz, order=2):
    return signal.sosfilt(signal.butter(order, hz, btype='high', fs=SR, output='sos'), x)


def place(dst, src, at):
    i = int(at * SR)
    n = min(len(src), len(dst) - i)
    if n > 0:
        dst[i:i + n] += src[:n]


def hall(x, room=0.35, tail=1.2):
    """The sound in a cheap hall: a decaying noise impulse response, tail appended."""
    n = int(SR * tail)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / SR * (6 / tail))
    ir = low(ir, 5000)
    ir[0] = 1 / room
    wet = np.pad(signal.fftconvolve(x, ir), (0, 1))[:len(x) + n] * room * 0.08
    dry = np.concatenate([x, np.zeros(n)])
    return dry + wet[:len(dry)]


def save(name, x, gain_db=-3.0):
    x = x / (np.max(np.abs(x)) + 1e-9) * 10 ** (gain_db / 20)
    fade = min(len(x), int(SR * 0.01))
    x[-fade:] *= np.linspace(1, 0, fade)
    pcm = (x * 32767).astype(np.int16)
    path = os.path.join(OUT, f'isles_{name}.wav')
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print('wrote', path, '%.2fs' % (len(x) / SR))


def clack(pitch=1.0):
    """One bone die striking wood: a click plus two short resonances."""
    n = int(SR * 0.09)
    click = band(noise(0.09), 1800 * pitch, 7000) * env(n, 0.0005, 0.012)
    body = sum(np.sin(2 * np.pi * f * pitch * t(0.09)) * env(n, 0.001, d) * a
               for f, d, a in [(820, 0.04, 0.5), (1430, 0.025, 0.35), (2650, 0.015, 0.2)])
    return click * 0.8 + body


def dice():
    x = np.zeros(int(SR * 1.1))
    at = 0.0
    for i, gap in enumerate([0.0, 0.07, 0.05, 0.11, 0.06, 0.13, 0.09, 0.16, 0.12, 0.2]):
        at += gap
        loud = 1.0 * (0.93 ** i)
        place(x, clack(rng.uniform(0.85, 1.2)) * loud, at)
        if i % 2 == 0:
            place(x, clack(rng.uniform(0.9, 1.15)) * loud * 0.7, at + rng.uniform(0.01, 0.03))
    # felt-and-wood rumble of the roll
    roll = low(noise(0.75), 900) * env(int(SR * 0.75), 0.05, 0.5, 2.5) * 0.25
    place(x, roll, 0.0)
    save('dice', hall(x, 0.25, 0.5))


def build():
    """A stone block set down: a deep thud and a scatter of grit."""
    d = 0.9
    n = int(SR * d)
    sweep = 2 * np.pi * np.cumsum(np.linspace(95, 48, n)) / SR
    thud = np.sin(sweep) * env(n, 0.002, 0.28, 5)
    knock = low(noise(d), 600) * env(n, 0.001, 0.06, 5) * 0.9
    grit = high(noise(d), 2500) * env(n, 0.01, 0.35, 4) * 0.12
    x = thud + knock + grit
    save('build', hall(x, 0.3, 0.8))


def harvest():
    """A soft warm chime: two bell tones a fifth apart."""
    d = 1.6
    n = int(SR * d)
    x = np.zeros(n)
    for start, base in [(0.0, 523.25), (0.09, 783.99)]:
        part = sum(np.sin(2 * np.pi * base * r * t(d)) * a * env(n, 0.003, d * dk, 4)
                   for r, a, dk in [(1, 1.0, 0.8), (2.0, 0.35, 0.45), (2.76, 0.22, 0.3), (5.4, 0.08, 0.15)])
        place(x, part * 0.6, start)
    save('harvest', hall(x, 0.35, 1.4), -6)


def thunder():
    """Distant thunder: a crack, then a long rolling rumble."""
    d = 4.5
    n = int(SR * d)
    crack = band(noise(d), 300, 3000) * env(n, 0.005, 0.25, 6) * 0.5
    rumble = low(noise(d), 160, 2)
    wobble = 0.6 + 0.4 * np.abs(low(noise(d), 3, 1)) * 30
    rumble = rumble * env(n, 0.25, 3.4, 3) * np.clip(wobble, 0, 2)
    x = crack + rumble * 2.0
    save('thunder', hall(x, 0.4, 2.0))


def rise(d, at, power=2.0):
    """0 at the start, 1 at [at] seconds, held after."""
    return np.clip(t(d) / at, 0, 1) ** power


def after(d, at):
    """Seconds since [at] (0 before it)."""
    return np.clip(t(d) - at, 0, None)


def sweep_sine(d, f0, f1, attack, decay, curve=4.0):
    n = int(SR * d)
    return np.sin(2 * np.pi * np.cumsum(np.geomspace(f0, f1, n)) / SR) * env(n, attack, decay, curve)


def flood():
    """The Flood, as the boards show it: a swell building out at sea, the wave breaking over the
    coast (1.75 s), the water rushing over the land, then draining off in streams and gurgles."""
    with seeded(101):
        d, hit = 4.6, 1.75
        n = int(SR * d)
        before = t(d) < hit
        # the swell: a low roar and a rising hiss, louder as the wave nears
        swell = low(noise(d), 200) * rise(d, hit, 1.4) * 3.2 + low(band(noise(d), 200, 1800, 2), 2200) * rise(d, hit, 1.8) * 2.0
        swell += band(noise(d), 1800, 5000, 2) * rise(d, hit, 3) * 0.3
        swell *= before + (~before) * np.exp(-after(d, hit) * 6)
        # the break: a heavy slam of water and a boom
        slam = np.zeros(n)
        place(slam, low(band(noise(2.0), 60, 6000, 2), 2500) * env(int(SR * 2.0), 0.012, 0.9, 3) * 2.4, hit)
        place(slam, band(noise(1.0), 2500, 7000, 2) * env(int(SR * 1.0), 0.01, 0.35, 3) * 0.5, hit)
        place(slam, sweep_sine(1.4, 70, 34, 0.004, 0.9, 4) * 1.6, hit)
        place(slam, low(noise(1.6), 160) * env(int(SR * 1.6), 0.01, 1.0, 3) * 2.0, hit)
        # the rush over the land: broad, grainy water, dying down
        grains = np.clip(np.abs(low(noise(d), 12, 2)) * 30, 0.2, 1.4)
        rush = low(band(noise(d), 250, 4000, 2), 2000) * grains * np.exp(-after(d, hit + 0.1) * 0.8) * (t(d) > hit + 0.05) * 1.5
        # the drain: a trickling hiss and gurgles as it runs off the walls
        drain_env = np.clip((t(d) - 2.5) / 0.4, 0, 1) * np.clip((4.5 - t(d)) / 1.4, 0, 1)
        drain = band(noise(d), 1200, 4500, 2) * grains * drain_env * 0.3
        for _ in range(34):
            at = rng.uniform(2.55, 4.2)
            dur = rng.uniform(0.03, 0.07)
            f0 = rng.uniform(280, 520)
            place(drain, sweep_sine(dur, f0, f0 * rng.uniform(1.6, 2.4), 0.003, dur, 3) * rng.uniform(0.05, 0.16), at)
        x = swell + slam + rush + drain
        x[:int(SR * 0.05)] *= np.linspace(0, 1, int(SR * 0.05))
        save('flood', hall(x, 0.3, 1.5))


def volcano():
    """The Volcano, as the boards show it: the ground rumbling as it builds, the crater blowing
    (0.6 s), the roar of the fountain with rock crackling, the rumble dying away."""
    with seeded(202):
        d, blow = 4.4, 0.6
        n = int(SR * d)
        build = low(noise(d), 130) * rise(d, blow, 1.3) * (t(d) < blow + 0.05) * 4.0
        build += np.sin(2 * np.pi * 38 * t(d)) * rise(d, blow, 1.3) * (t(d) < blow + 0.05) * 0.8
        blast = np.zeros(n)
        place(blast, sweep_sine(1.6, 95, 28, 0.003, 1.2, 4) * 2.2, blow)
        place(blast, low(noise(1.8), 260) * env(int(SR * 1.8), 0.004, 1.0, 3) * 2.8, blow)
        place(blast, band(noise(0.4), 200, 3500) * env(int(SR * 0.4), 0.001, 0.15, 5) * 1.2, blow)
        # the fountain's roar: up fast, gone by the time the bombs have landed
        k = after(d, blow)
        roar = band(noise(d), 140, 1200) * (1 - np.exp(-k * 12)) * np.exp(-k * 1.1) * (t(d) > blow) * 1.3
        tail = low(noise(d), 120) * np.exp(-k * 0.9) * (t(d) > blow) * 0.9
        x = build + blast + roar + tail
        for _ in range(70):
            at = rng.uniform(0.65, 3.0)
            pop = band(noise(0.05), 900, 6500) * env(int(SR * 0.05), 0.0005, 0.01, 5)
            place(x, pop * rng.uniform(0.1, 0.45) * (1.2 - at / 3.2), at)
        save('volcano', hall(x, 0.35, 1.8))


def lava():
    """A lava bomb landing on a tile: a heavy thud, a spatter, and the sizzle of it cooling."""
    with seeded(303):
        d = 1.3
        n = int(SR * d)
        thud = sweep_sine(d, 88, 38, 0.002, 0.45, 5) * 2.2 + low(noise(d), 400) * env(n, 0.001, 0.12, 5) * 2.0
        grains = np.clip(np.abs(low(noise(d), 25, 2)) * 30, 0.1, 1.5)
        sizzle = band(noise(d), 2500, 7000, 2) * grains * env(n, 0.05, 0.8, 3) * 0.22
        x = thud + sizzle
        for _ in range(14):
            at = rng.uniform(0.01, 0.5)
            place(x, band(noise(0.04), 800, 5000) * env(int(SR * 0.04), 0.0005, 0.008, 5) * rng.uniform(0.1, 0.35), at)
        save('lava', hall(x, 0.3, 0.8), -4)


def strike_sound(name, seed, boom_hz):
    """Lightning hitting a building close by: a tearing crack, a boom, a short roll."""
    with seeded(seed):
        d = 2.0
        n = int(SR * d)
        x = np.zeros(n)
        for i, (at, a) in enumerate([(0.0, 1.0), (0.018, 0.6), (0.045, 0.75), (0.09, 0.35)]):
            place(x, band(noise(0.12), 1500, 9500) * env(int(SR * 0.12), 0.0004, 0.025, 5) * a * 1.4, at + rng.uniform(0, 0.006))
        x += band(noise(d), 300, 3000) * env(n, 0.002, 0.28, 5) * 1.0
        x += low(noise(d), boom_hz) * env(n, 0.01, 0.8, 3) * 2.0
        wobble = np.clip(0.6 + np.abs(low(noise(d), 3, 1)) * 40, 0, 2)
        x += low(noise(d), 150, 2) * env(n, 0.15, 1.3, 3) * wobble * 0.9
        save(name, hall(x, 0.35, 1.2))


def strike():
    strike_sound('strike', 404, 220)


def strike2():
    strike_sound('strike2', 405, 180)


def shield():
    """A bolt turned by a shield of light (a Home Inn, a Ward): a crack, a bright ringing, a zing."""
    with seeded(505):
        d = 1.8
        n = int(SR * d)
        crack = band(noise(d), 1500, 8000) * env(n, 0.0005, 0.03, 5) * 0.9 + low(noise(d), 200) * env(n, 0.01, 0.4, 3) * 0.9
        shimmer = 1 + 0.25 * np.sin(2 * np.pi * 7 * t(d))
        ring = sum(np.sin(2 * np.pi * f * t(d)) * a * env(n, 0.004, d * dk, 4)
                   for f, a, dk in [(740, 1.0, 0.8), (1112, 0.6, 0.6), (1665, 0.45, 0.45), (2493, 0.25, 0.3), (3320, 0.12, 0.2)]) * shimmer
        zing = sweep_sine(0.35, 900, 4200, 0.01, 0.3, 3) * 0.15
        x = crack + ring * 0.55
        place(x, zing, 0.01)
        save('shield', hall(x, 0.35, 1.2), -5)


def storm():
    """The Reckoning gathering: the wind rising to a howl and thunder rolling far off."""
    with seeded(606):
        d = 4.5
        n = int(SR * d)
        shape = np.clip(t(d) / 1.2, 0, 1) ** 1.5 * np.clip((d - t(d)) / 2.2, 0, 1)
        gust = 0.7 + 0.3 * np.sin(2 * np.pi * 0.6 * t(d) + 1)
        wind = band(noise(d), 300, 1100, 2) * shape * gust * 0.8 + band(noise(d), 900, 1300, 4) * shape * gust * 0.5
        rumble = low(noise(d), 120, 2) * env(n, 0.6, 2.6, 3) * np.clip(0.5 + np.abs(low(noise(d), 2, 1)) * 40, 0, 2) * 1.6
        save('storm', hall(wind + rumble, 0.4, 1.5), -5)


def ruin():
    """A building falling: a crash and settling rubble."""
    d = 2.4
    n = int(SR * d)
    crash = band(noise(d), 80, 2500) * env(n, 0.005, 0.7, 4) * 1.4
    x = crash
    for i in range(30):
        at = rng.uniform(0.05, 1.8)
        place(x, build_piece(rng.uniform(0.6, 1.4)) * rng.uniform(0.15, 0.5) * (1 - at / 2), at)
    save('ruin', hall(x, 0.35, 1.5))


def build_piece(pitch):
    n = int(SR * 0.12)
    return band(noise(0.12), 400 * pitch, 3000 * pitch) * env(n, 0.001, 0.03, 5)


def turn():
    """Your turn: a low bronze bell."""
    d = 2.2
    n = int(SR * d)
    base = 196.0
    x = sum(np.sin(2 * np.pi * base * r * t(d)) * a * env(n, 0.002, d * dk, 4)
            for r, a, dk in [(1, 1.0, 1.0), (2.0, 0.5, 0.6), (2.4, 0.35, 0.5), (3.0, 0.25, 0.35), (4.2, 0.12, 0.2)])
    save('turn', hall(x, 0.35, 1.6), -6)


def seven():
    """A seven: a low ominous drum and a hiss of wind."""
    d = 2.0
    n = int(SR * d)
    sweep = 2 * np.pi * np.cumsum(np.linspace(70, 38, n)) / SR
    drum = np.sin(sweep) * env(n, 0.003, 0.9, 4)
    wind = band(noise(d), 400, 1600, 2) * np.sin(np.pi * np.clip(t(d) / d, 0, 1)) * 0.25
    x = drum + wind
    save('seven', hall(x, 0.4, 1.6))


def ambience():
    """A seamless loop: steady rain, surf breaking on the cliffs now and then, wind."""
    d = 24.0
    n = int(SR * d)
    rain = low(band(noise(d), 900, 7000, 2), 4500, 2) * 0.22
    drops = np.zeros(n)
    for i in range(1800):
        at = rng.uniform(0, d - 0.03)
        place(drops, band(noise(0.02), 2500, 8000) * env(int(SR * 0.02), 0.0005, 0.004, 5) * rng.uniform(0.05, 0.25), at)
    surf = np.zeros(n)
    for at in np.arange(0.5, d, 6.0):
        k = int(SR * 5.0)
        shape = np.sin(np.pi * np.clip(np.arange(k) / k, 0, 1)) ** 3
        place(surf, low(noise(5.0), 700, 2) * shape * 0.9, at + rng.uniform(-0.4, 0.4))
    wind = band(noise(d), 200, 700, 2) * (0.5 + 0.5 * np.sin(2 * np.pi * t(d) / 12)) * 0.35
    x = rain + drops + surf + wind
    # crossfade the ends so the loop has no seam
    k = int(SR * 2.0)
    x[:k] = x[:k] * np.linspace(0, 1, k) + x[-k:] * np.linspace(1, 0, k)
    x = x[:-k]
    save('ambience', x, -14)


ALL = (dice, build, harvest, thunder, flood, volcano, ruin, turn, seven, ambience,
       lava, strike, strike2, shield, storm)

if __name__ == '__main__':
    import sys
    os.makedirs(OUT, exist_ok=True)
    wanted = set(sys.argv[1:])
    for f in ALL:
        if not wanted or f.__name__ in wanted:
            f()
