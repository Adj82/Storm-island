"""Synthesises the match music: a calm, seamless loop for harp, strings, flute and frame drum.

    python tools/sound/make_music.py          (needs numpy, scipy and ffmpeg)

Writes assets/sounds/isles_music.mp3: about 2.5 minutes in D minor (dorian colour) at 76 beats
a minute, 48 bars that loop without a seam (the reverb tail of the end is folded onto the start).
Nothing is recorded, so there is nothing to license.
"""
import os
import subprocess
import tempfile
import wave

import numpy as np
from scipy import signal

SR = 44100
BPM = 76
BEAT = 60 / BPM
BAR = 4 * BEAT
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'sounds', 'isles_music.mp3')
rng = np.random.default_rng(1214)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def n_of(seconds):
    return int(round(seconds * SR))


# ---- chords and the tune --------------------------------------------------------------------

NOTE = {'C': 0, 'C#': 1, 'D': 2, 'Eb': 3, 'E': 4, 'F': 5, 'F#': 6, 'G': 7, 'Ab': 8, 'A': 9, 'Bb': 10, 'B': 11}
CHORDS = {
    'Dm': (50, [0, 3, 7]),
    'Bb': (46, [0, 4, 7]),
    'F': (41, [0, 4, 7]),
    'C': (48, [0, 4, 7]),
    'Gm': (43, [0, 3, 7]),
    'A': (45, [0, 4, 7]),
}
SECTION_A = ['Dm', 'Dm', 'Bb', 'Bb', 'F', 'F', 'C', 'C', 'Dm', 'Dm', 'Gm', 'Gm', 'Bb', 'C', 'Dm', 'Dm']
SECTION_B = ['Bb', 'Bb', 'F', 'F', 'Gm', 'Gm', 'Dm', 'Dm', 'Bb', 'Bb', 'C', 'C', 'Gm', 'A', 'Dm', 'Dm']
BARS = SECTION_A + SECTION_B + SECTION_A  # 48 bars


def m(name):
    """'F5' -> MIDI number."""
    pitch, octave = name[:-1], int(name[-1])
    return 12 * (octave + 1) + NOTE[pitch]


# (note, beats) per bar, over SECTION_B and over the last SECTION_A
TUNE_B = [
    [('F5', 2), ('D5', 1), ('C5', 1)], [('Bb4', 2), ('C5', 1), ('D5', 1)],
    [('C5', 3), ('A4', 1)], [('F4', 2), ('G4', 1), ('A4', 1)],
    [('Bb4', 2), ('A4', 1), ('G4', 1)], [('D5', 3), ('C5', 1)],
    [('A4', 2), ('F4', 1), ('E4', 1)], [('D4', 4)],
    [('D5', 2), ('F5', 1), ('D5', 1)], [('Bb4', 2), ('D5', 1), ('F5', 1)],
    [('G5', 3), ('E5', 1)], [('C5', 2), ('D5', 1), ('E5', 1)],
    [('D5', 2), ('Bb4', 1), ('G4', 1)], [('A4', 2), ('C#5', 1), ('E5', 1)],
    [('D5', 3), ('A4', 1)], [('D5', 4)],
]
TUNE_A2 = [
    [('A4', 2), ('D5', 1), ('E5', 1)], [('F5', 3), ('E5', 1)],
    [('D5', 2), ('C5', 1), ('Bb4', 1)], [('F4', 4)],
    [('A4', 2), ('C5', 1), ('F5', 1)], [('E5', 2), ('D5', 1), ('C5', 1)],
    [('E5', 3), ('D5', 1)], [('C5', 2), ('G4', 2)],
    [('A4', 1), ('D5', 1), ('F5', 2)], [('A5', 3), ('G5', 1)],
    [('F5', 2), ('D5', 1), ('Bb4', 1)], [('G4', 4)],
    [('F5', 2), ('D5', 1), ('Bb4', 1)], [('C5', 2), ('E5', 1), ('G5', 1)],
    [('F5', 2), ('E5', 1), ('D5', 1)], [('D5', 4)],
]

# ---- instruments ----------------------------------------------------------------------------


def pluck(f, seconds, bright=0.5, decay=0.996):
    """A Karplus-Strong string: a burst of noise ringing in a tuned delay line."""
    n = n_of(seconds)
    period = max(2, int(round(SR / f - 0.5)))
    burst = rng.uniform(-1, 1, period)
    # a softer pick: smooth the burst
    burst = signal.lfilter([bright], [1, -(1 - bright)], burst)
    burst -= burst.mean()
    x = np.zeros(n)
    x[:period] = burst
    a = np.zeros(period + 2)
    a[0] = 1
    a[period] = -0.5 * decay
    a[period + 1] = -0.5 * decay
    y = signal.lfilter([1.0], a, x)
    fade = np.ones(n)
    tail = min(n, n_of(0.05))
    fade[-tail:] = np.linspace(1, 0, tail)
    return y * fade


def flute(f, seconds):
    """A breathy wooden flute: soft harmonics, a slow vibrato and a little air."""
    n = n_of(seconds)
    t = np.arange(n) / SR
    vib = 1 + 0.006 * np.sin(2 * np.pi * 5.2 * t) * np.clip((t - 0.25) / 0.4, 0, 1)
    phase = 2 * np.pi * f * np.cumsum(vib) / SR
    tone = np.sin(phase) + 0.22 * np.sin(2 * phase) + 0.08 * np.sin(3 * phase)
    air = signal.sosfilt(signal.butter(2, [f * 0.8, f * 3.5], btype='band', fs=SR, output='sos'), rng.standard_normal(n))
    attack = np.clip(t / 0.07, 0, 1)
    release = np.clip((seconds - t) / 0.18, 0, 1)
    return (tone + 0.12 * air) * attack * release * (0.9 + 0.1 * np.exp(-t * 3))


def pad(freqs, seconds):
    """A bowed string section: detuned saws, filtered dark, swelling in and out."""
    n = n_of(seconds)
    t = np.arange(n) / SR
    left, right = np.zeros(n), np.zeros(n)
    for f in freqs:
        for k, det in enumerate([-0.11, 0.0, 0.13]):
            ff = f * 2 ** (det / 12)
            ph = rng.uniform(0, 1)
            saw = 2 * ((ff * t + ph) % 1) - 1
            (left if k != 2 else right)[:] += saw * (1.0 if k == 1 else 0.7)
            if k == 1:
                right += saw * 0.7
    sos = signal.butter(2, 1100, btype='low', fs=SR, output='sos')
    left, right = signal.sosfilt(sos, left), signal.sosfilt(sos, right)
    swell = np.clip(t / 0.9, 0, 1) * np.clip((seconds - t) / 0.9, 0, 1)
    return np.stack([left, right]) * swell / (len(freqs) * 3)


def drum(seconds=0.9, deep=1.0):
    """A frame drum: a falling thump and the skin's rattle."""
    n = n_of(seconds)
    t = np.arange(n) / SR
    f = 52 + 60 * np.exp(-t * 18)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 6.5)
    skin = signal.sosfilt(signal.butter(2, [180, 900], btype='band', fs=SR, output='sos'), rng.standard_normal(n))
    return deep * body + 0.25 * skin * np.exp(-t * 22)


def shaker(seconds=0.12):
    n = n_of(seconds)
    t = np.arange(n) / SR
    s = signal.sosfilt(signal.butter(2, 6000, btype='high', fs=SR, output='sos'), rng.standard_normal(n))
    return s * np.clip(t / 0.01, 0, 1) * np.exp(-t * 40)


# ---- the score -------------------------------------------------------------------------------


def render():
    total = len(BARS) * BAR
    tail = 5.0
    mix = np.zeros((2, n_of(total + tail)))

    def put(sound, at, gain=1.0, pan=0.0):
        """Adds a mono or stereo [sound] at [at] seconds, panned -1 (left) to 1 (right)."""
        i = n_of(at)
        if sound.ndim == 1:
            l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
            sound = np.stack([sound * l, sound * r])
        if i < 0:  # starts before the loop does: that part ends the loop instead
            put(sound[:, :-i], total + at, gain)
            sound, i = sound[:, -i:], 0
        j = min(mix.shape[1], i + sound.shape[1])
        mix[:, i:j] += gain * sound[:, : j - i]

    for b, name in enumerate(BARS):
        start = b * BAR
        root, shape = CHORDS[name]
        tones = [root + s for s in shape]
        section = b // 16  # 0 intro, 1 tune, 2 full
        local = b % 16

        # drone on D and A, a breath under everything
        if b % 2 == 0:
            put(pad([hz(38), hz(45)], 2 * BAR + 0.6), start, 0.20)
        # strings hold the chord
        put(pad([hz(t + 12) for t in tones], BAR + 0.8), start - 0.2, 0.42 if section else 0.32)

        # harp: rising and falling eighths over two octaves
        up = [tones[0] + 12, tones[1] + 12, tones[2] + 12, tones[0] + 24]
        figure = up + [tones[2] + 12, tones[1] + 24, up[3], tones[1] + 12]
        if local % 4 == 3:  # a turn at the end of each phrase
            figure = [tones[0] + 24, tones[2] + 12, tones[1] + 12, tones[0] + 12] * 2
        for k, note in enumerate(figure):
            at = start + k * BEAT / 2 + rng.normal(0, 0.006)
            vel = (0.9 if k % 2 == 0 else 0.7) * rng.uniform(0.85, 1.0)
            put(pluck(hz(note), 2.2, bright=0.45), at, 0.33 * vel, pan=0.35)

        # bass string on beats 1 and 3
        put(pluck(hz(tones[0] - 12), 3.0, bright=0.25, decay=0.998), start, 0.5, pan=-0.1)
        put(pluck(hz(tones[0] - 12 + (7 if local % 2 else 0)), 3.0, bright=0.25, decay=0.998), start + 2 * BEAT, 0.38, pan=-0.1)

        # frame drum from the ninth bar on, a shaker once the tune comes in
        if b >= 8:
            put(drum(), start, 0.55)
            put(drum(deep=0.6), start + 2 * BEAT, 0.3)
            if local % 4 == 3:
                put(drum(deep=0.5), start + 3.5 * BEAT, 0.22)
        if section >= 1:
            for k in range(8):
                put(shaker(), start + k * BEAT / 2, 0.05 if k % 2 else 0.08, pan=0.6)

        # the flute
        tune = TUNE_B if section == 1 else TUNE_A2 if section == 2 else None
        if tune is not None:
            at = start
            for note, beats in tune[local]:
                put(flute(hz(m(note)), beats * BEAT * 0.96), at + rng.normal(0, 0.004), 0.30, pan=-0.25)
                at += beats * BEAT

    # a stone hall: decaying noise as the room
    ir_n = n_of(2.6)
    t = np.arange(ir_n) / SR
    irs = []
    for ch in range(2):
        ir = rng.standard_normal(ir_n) * np.exp(-t * 2.6)
        ir = signal.sosfilt(signal.butter(2, 4200, btype='low', fs=SR, output='sos'), ir)
        ir[: n_of(0.012)] = 0  # pre-delay
        irs.append(ir / np.sqrt(np.sum(ir**2)))
    wet = np.stack([signal.fftconvolve(mix[c], irs[c])[: mix.shape[1]] for c in range(2)])
    out = mix * 0.82 + wet * 0.55

    # fold the tail onto the start, so the loop has no seam
    loop_n = n_of(total)
    looped = out[:, :loop_n].copy()
    rest = out[:, loop_n:]
    looped[:, : rest.shape[1]] += rest

    # warm it a touch and level it
    looped = signal.sosfilt(signal.butter(1, 30, btype='high', fs=SR, output='sos'), looped)
    looped = np.tanh(1.2 * looped / np.max(np.abs(looped))) / np.tanh(1.2)
    return looped * 0.89


def main():
    audio = render()
    pcm = (np.clip(audio.T, -1, 1) * 32767).astype('<i2')
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, 'music.wav')
        with wave.open(path, 'wb') as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        subprocess.run(
            ['ffmpeg', '-y', '-loglevel', 'error', '-i', path, '-codec:a', 'libmp3lame', '-b:a', '128k', OUT],
            check=True,
        )
    print(f'{OUT}: {audio.shape[1] / SR:.1f} s')


if __name__ == '__main__':
    main()
