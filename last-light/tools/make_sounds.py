"""Synthesizes every sound and music track in Islander (no recordings, no licences).

Run from the repo root:  python3 last-light/tools/make_sounds.py
Needs numpy and ffmpeg (with libvorbis). Writes OGG files to last-light/game/sounds/.
"""
import os
import subprocess
import tempfile
import wave

import numpy as np

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "game", "sounds")
rng = np.random.default_rng(20261119)


def t(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def noise(seconds):
    return rng.uniform(-1, 1, int(seconds * RATE))


def band(x, lo, hi):
    """Keeps frequencies between lo and hi (Hz) using the FFT."""
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1 / RATE)
    spec[(freqs < lo) | (freqs > hi)] = 0
    return np.fft.irfft(spec, len(x))


def env(n, attack, decay_rate):
    """Quick attack, then exponential decay."""
    a = max(1, int(attack * RATE))
    e = np.exp(-np.arange(n) / RATE * decay_rate)
    e[:a] *= np.linspace(0, 1, a)
    return e


def sweep(f0, f1, seconds, shape=1.0):
    """A sine whose pitch glides from f0 to f1."""
    tt = t(seconds)
    f = f0 + (f1 - f0) * (tt / seconds) ** shape
    return np.sin(2 * np.pi * np.cumsum(f) / RATE)


def norm(x, peak=0.9):
    m = np.max(np.abs(x)) or 1
    return x / m * peak


def fade(x, seconds=0.01):
    n = min(len(x) // 2, int(seconds * RATE))
    x = x.copy()
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def loopable(x, seconds=0.25):
    """Crossfades the end into the start so the sound loops without a click."""
    n = int(seconds * RATE)
    head, body, tail = x[:n], x[n:-n], x[-n:]
    ramp = np.linspace(0, 1, n)
    return np.concatenate([body, tail * (1 - ramp) + head * ramp])


def save(name, x, quality=4):
    os.makedirs(OUT, exist_ok=True)
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        path = f.name
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())
    out = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", path, "-c:a", "libvorbis",
                    "-q:a", str(quality), out], check=True)
    os.remove(path)
    print(f"{name}.ogg  {len(x) / RATE:.1f}s  {os.path.getsize(out) // 1024} KB")


# ---------- Effects ----------

def chop():
    n = noise(0.3)
    knock = band(n, 300, 2200) * env(len(n), 0.002, 28)
    body = sweep(210, 120, 0.3) * env(len(n), 0.002, 18)
    return fade(norm(knock * 0.8 + body * 0.6))


def mine():
    tt = t(0.45)
    ring = sum(np.sin(2 * np.pi * f * tt) * a for f, a in [(1250, 1), (1910, .6), (2780, .4), (3400, .25)])
    click = band(noise(0.45), 1500, 7000) * env(len(tt), 0.001, 70)
    return fade(norm(ring * env(len(tt), 0.001, 14) * 0.6 + click))


def pick():
    n = band(noise(0.35), 1500, 6000)
    e = np.sin(np.linspace(0, np.pi, len(n))) ** 2
    return fade(norm(n * e * (0.6 + 0.4 * np.sin(np.linspace(0, 40, len(n))))))


def step():
    n = band(noise(0.13), 120, 1600)
    return fade(norm(n * env(len(n), 0.004, 35)))


def eat():
    parts = []
    for i in range(3):
        n = band(noise(0.09), 800, 5000) * env(int(0.09 * RATE), 0.001, 45)
        parts += [n, np.zeros(int(0.07 * RATE))]
    return fade(norm(np.concatenate(parts)))


def build():
    thud = sweep(140, 70, 0.35) * env(int(0.35 * RATE), 0.001, 16)
    knock = band(noise(0.35), 400, 3000) * env(int(0.35 * RATE), 0.001, 40)
    x = thud + knock * 0.7
    return fade(norm(np.concatenate([x, np.zeros(int(0.05 * RATE)), x * 0.7])))


def craft():
    k = band(noise(0.12), 600, 4000) * env(int(0.12 * RATE), 0.001, 50)
    tt = t(0.6)
    chime = (np.sin(2 * np.pi * 880 * tt) + 0.5 * np.sin(2 * np.pi * 1320 * tt)) * env(len(tt), 0.005, 6)
    return fade(norm(np.concatenate([k, np.zeros(1500), k, np.zeros(1500), chime * 0.5])))


def swing():
    n = noise(0.22)
    e = np.sin(np.linspace(0, np.pi, len(n))) ** 3
    return fade(norm(band(n, 400, 2500) * e) * 0.6)


def hit():
    thump = sweep(160, 60, 0.2) * env(int(0.2 * RATE), 0.001, 22)
    slap = band(noise(0.2), 500, 4000) * env(int(0.2 * RATE), 0.001, 55)
    return fade(norm(thump + slap * 0.8))


def hurt():
    tt = t(0.35)
    groan = np.sign(np.sin(2 * np.pi * np.cumsum(np.linspace(190, 120, len(tt))) / RATE)) * 0.3
    groan = band(groan, 80, 1200) * env(len(tt), 0.01, 9)
    h = hit()
    groan[: len(h)] += h * 0.5
    return fade(norm(groan))


def wolf_howl():
    secs = 2.6
    tt = t(secs)
    shape = np.interp(tt, [0, 0.5, 1.6, secs], [380, 640, 600, 430])
    vib = 1 + 0.012 * np.sin(2 * np.pi * 5.5 * tt)
    phase = 2 * np.pi * np.cumsum(shape * vib) / RATE
    voice = np.sin(phase) + 0.35 * np.sin(2 * phase) + 0.15 * np.sin(3 * phase)
    breath = band(noise(secs), 600, 3000) * 0.05
    e = np.interp(tt, [0, 0.35, 2.0, secs], [0, 1, 0.8, 0])
    return fade(norm((voice + breath) * e) * 0.8)


def wolf_bite():
    secs = 0.5
    tt = t(secs)
    growl = band(noise(secs), 80, 900) * (0.6 + 0.4 * np.sin(2 * np.pi * 30 * tt))
    snap = band(noise(secs), 1500, 7000) * env(len(tt), 0.001, 60)
    return fade(norm(growl * env(len(tt), 0.02, 6) + snap))


def wolf_yelp():
    return fade(norm(sweep(900, 450, 0.3, 0.6) * env(int(0.3 * RATE), 0.005, 9)) * 0.7)


def discover():
    out = []
    for f in [523.25, 659.25, 783.99, 1046.5]:
        tt = t(0.5)
        out.append((np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(4 * np.pi * f * tt)) * env(len(tt), 0.005, 5))
    x = np.zeros(int(1.6 * RATE))
    for i, note in enumerate(out):
        s = int(i * 0.14 * RATE)
        x[s:s + len(note)] += note
    return fade(norm(x) * 0.7)


def shrine():
    tt = t(3.0)
    bell = sum(np.sin(2 * np.pi * f * tt) * a for f, a in [(392, 1), (784.6, .5), (1176, .25), (1571, .12)])
    return fade(norm(bell * env(len(tt), 0.003, 1.4)) * 0.7)


def ui():
    tt = t(0.06)
    return fade(norm(np.sin(2 * np.pi * 1400 * tt) * env(len(tt), 0.001, 70)) * 0.5)


# ---------- Loops ----------

def fire_loop():
    secs = 6.0
    rumble = band(noise(secs), 40, 400) * 0.35
    hiss = band(noise(secs), 2000, 8000) * 0.05
    pops = np.zeros(int(secs * RATE))
    for _ in range(110):
        at = rng.integers(0, len(pops) - 800)
        size = rng.uniform(0.2, 1.0)
        n = band(noise(0.03), 1000, 9000) * env(int(0.03 * RATE), 0.0005, 160) * size
        pops[at:at + len(n)] += n
    return loopable(norm(rumble + hiss + pops * 0.9) * 0.8)


def day_loop():
    secs = 12.0
    breeze = band(noise(secs), 80, 700) * (0.5 + 0.5 * np.sin(np.linspace(0, 2 * np.pi, int(secs * RATE)))) * 0.15
    birds = np.zeros(int(secs * RATE))
    for _ in range(26):
        at = rng.integers(0, len(birds) - 9000)
        f0 = rng.uniform(2200, 3600)
        for k in range(rng.integers(2, 5)):
            c = sweep(f0, f0 * rng.uniform(1.15, 1.5), 0.08) * env(int(0.08 * RATE), 0.005, 25)
            s = at + int(k * 0.11 * RATE)
            birds[s:s + len(c)] += c * rng.uniform(0.2, 0.5)
    return loopable(norm(breeze + birds) * 0.6)


def night_loop():
    secs = 12.0
    tt = t(secs)
    wind = band(noise(secs), 60, 500) * (0.55 + 0.45 * np.sin(2 * np.pi * tt / secs)) * 0.5
    crickets = np.zeros(len(tt))
    for voice in range(3):
        f = 4300 + voice * 380
        rate = 2.6 + voice * 0.7
        gate = (np.sin(2 * np.pi * rate * tt + voice) > 0.55).astype(float)
        trill = (np.sin(2 * np.pi * 45 * tt) > 0).astype(float)
        crickets += np.sin(2 * np.pi * f * tt) * gate * trill * 0.12
    return loopable(norm(wind + band(crickets, 3000, 6000)) * 0.6)


# ---------- Music ----------

NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def hz(name, octave):
    return 440.0 * 2 ** ((NOTE[name[0]] + (1 if "#" in name else -1 if "b" in name else 0) - 9) / 12 + (octave - 4))


def pad(freqs, seconds):
    tt = t(seconds)
    x = np.zeros(len(tt))
    for f in freqs:
        for detune in (-0.4, 0.4):
            ff = f + detune
            x += np.sin(2 * np.pi * ff * tt) + 0.25 * np.sin(4 * np.pi * ff * tt)
    e = np.interp(tt, [0, seconds * 0.35, seconds * 0.7, seconds], [0, 1, 0.9, 0])
    return x * e


def pluck(f, seconds):
    tt = t(seconds)
    return (np.sin(2 * np.pi * f * tt) + 0.4 * np.sin(4 * np.pi * f * tt) + 0.15 * np.sin(6 * np.pi * f * tt)) \
        * env(len(tt), 0.004, 3.2)


def music(chords, scale, bar_seconds, bars, melody_density, seed):
    local = np.random.default_rng(seed)
    total = bar_seconds * bars
    x = np.zeros(int(total * RATE))
    overlap = 1.2
    for b in range(bars):
        root, quality, octave = chords[b % len(chords)]
        third = 3 if quality == "m" else 4
        r = hz(root, octave)
        freqs = [r / 2, r, r * 2 ** (third / 12), r * 2 ** (7 / 12)]
        p = pad(freqs, bar_seconds + overlap) * 0.09
        s = int(b * bar_seconds * RATE)
        end = min(len(x), s + len(p))
        x[s:end] += p[: end - s]
        # A few soft plucked notes from the scale over each chord.
        for beat in range(4):
            if local.random() < melody_density:
                name, octv = scale[local.integers(0, len(scale))]
                note = pluck(hz(name, octv), 2.0) * 0.12
                ps = s + int(beat * bar_seconds / 4 * RATE)
                pe = min(len(x), ps + len(note))
                x[ps:pe] += note[: pe - ps]
    # Wrap the tail that spills past the end back onto the start, so it loops.
    return norm(x) * 0.75


def music_day():
    chords = [("C", "", 3), ("A", "m", 2), ("F", "", 2), ("G", "", 2)]
    scale = [("C", 5), ("D", 5), ("E", 5), ("G", 5), ("A", 5), ("C", 6)]
    return music(chords, scale, 4.0, 12, 0.55, 7)


def music_night():
    chords = [("D", "m", 2), ("Bb", "", 2), ("G", "m", 2), ("A", "", 2)]
    scale = [("D", 4), ("F", 4), ("G", 4), ("A", 4), ("C", 5), ("D", 5)]
    return music(chords, scale, 6.0, 8, 0.3, 11)


# ---------- Phase 6C ambience (GRAPHICS_PHASE_6C_AMBIENT_AUDIO.md) ----------
# Generated here like every other sound: no recordings, no licences. Run with
# "ambience" to make only these (their own random numbers, so the sounds above
# are not touched): python3 last-light/tools/make_sounds.py ambience
# No animal sounds: wind, leaves, water, rain, thunder and village work only.

amb = np.random.default_rng(6036)


def anoise(seconds):
    return amb.uniform(-1, 1, int(seconds * RATE))


def aband(seconds, lo, hi):
    return band(anoise(seconds), lo, hi)


def drift(seconds, every, lo=0.0, hi=1.0, power=1.0):
    """A slow random curve between lo and hi, a new value about every `every` s."""
    n = int(seconds * RATE)
    k = max(3, int(seconds / every) + 2)
    pts = amb.uniform(0, 1, k) ** power
    pts[-1] = pts[0]  # loops
    xs = np.linspace(0, n, k)
    c = np.interp(np.arange(n), xs, pts)
    # smooth the corners
    w = int(every * RATE * 0.5) or 1
    c = np.convolve(c, np.ones(w) / w, mode="same")
    return lo + (hi - lo) * c


def bursts(seconds, per_second, length, lo, hi, decay, level=(0.3, 1.0)):
    """Short noise bursts (drops, taps, rustles) scattered at random."""
    n = int(seconds * RATE)
    out = np.zeros(n)
    count = int(seconds * per_second)
    m = int(length * RATE)
    for _ in range(count):
        at = amb.integers(0, n - m - 1)
        b = band(anoise(length), lo, hi) * env(m, 0.0005, decay) * amb.uniform(*level)
        out[at:at + m] += b
    return out


def tone_hits(seconds, per_second, f_lo, f_hi, decay, length=0.08):
    """Short decaying tones (water drops, taps on wood)."""
    n = int(seconds * RATE)
    out = np.zeros(n)
    m = int(length * RATE)
    tt = np.arange(m) / RATE
    for _ in range(int(seconds * per_second)):
        at = amb.integers(0, n - m - 1)
        f = amb.uniform(f_lo, f_hi)
        out[at:at + m] += np.sin(2 * np.pi * f * tt * (1 + tt * amb.uniform(0, 3))) * np.exp(-tt * decay) * amb.uniform(0.3, 1.0)
    return out


def wind_soft():
    s = 20.0
    gust = drift(s, 3.0, 0.35, 1.0)
    body = aband(s, 80, 900) * gust
    air = aband(s, 300, 1600) * gust ** 2 * 0.3
    return loopable(norm(body + air) * 0.7, 1.0)


def wind_strong():
    s = 20.0
    gust = drift(s, 1.6, 0.3, 1.0, 1.3)
    body = aband(s, 60, 1600) * gust
    rumble = aband(s, 25, 120) * drift(s, 2.5, 0.4, 1.0) * 0.8
    whistle = aband(s, 520, 600) * gust ** 3 * 0.9 + aband(s, 780, 830) * drift(s, 2.0, 0, 1, 2) * 0.6
    return loopable(norm(body + rumble + whistle) * 0.8, 1.0)


def forest_rustle():
    s = 18.0
    gust = drift(s, 2.5, 0.3, 1.0)
    flutter = drift(s, 0.12, 0.0, 1.0, 2.0)
    leaves = aband(s, 1500, 7000) * flutter * gust * 0.6
    through = aband(s, 150, 600) * gust * 0.5
    return loopable(norm(leaves + through) * 0.65, 1.0)


def ocean_waves():
    s = 24.0
    n = int(s * RATE)
    surf = aband(s, 40, 220) * 0.5
    waves = np.zeros(n)
    at = 0.0
    while at < s - 0.5:
        length = amb.uniform(5.5, 8.0)
        m = int(min(length, s - at) * RATE)
        x = np.arange(m) / RATE
        rise = np.clip(x / (length * 0.35), 0, 1) ** 2
        fall = np.exp(-np.clip(x - length * 0.35, 0, None) * 0.9)
        shape = rise * fall
        crash = band(anoise(m / RATE), 300, 2500) * shape
        hiss = band(anoise(m / RATE), 1800, 7000) * np.exp(-np.clip(x - length * 0.4, 0, None) * 0.6) * np.clip(x / (length * 0.4), 0, 1) * 0.35
        i = int(at * RATE)
        waves[i:i + m] += (crash + hiss) * amb.uniform(0.7, 1.0)
        at += length * amb.uniform(0.85, 1.0)
    return loopable(norm(surf + waves) * 0.75, 1.5)


def shore_lap():
    s = 16.0
    base = aband(s, 200, 1500) * drift(s, 1.2, 0.15, 0.5)
    laps = bursts(s, 1.1, 0.45, 300, 3000, 7.0, (0.4, 1.0))
    drops = tone_hits(s, 6, 500, 1200, 45, 0.06) * 0.15
    return loopable(norm(base + laps + drops) * 0.6, 1.0)


def river():
    s = 16.0
    babble = aband(s, 350, 4000) * drift(s, 0.05, 0.3, 1.0, 1.5)
    low = aband(s, 80, 400) * 0.5
    bubbles = tone_hits(s, 40, 300, 1400, 60, 0.05) * 0.25
    return loopable(norm(babble + low + bubbles) * 0.6, 1.0)


def rain_light():
    s = 16.0
    hiss = aband(s, 3000, 9000) * 0.08
    patter = bursts(s, 70, 0.006, 2000, 8000, 500, (0.2, 1.0))
    return loopable(norm(hiss + patter) * 0.55, 1.0)


def rain_heavy():
    s = 16.0
    hiss = aband(s, 800, 9000) * drift(s, 1.5, 0.7, 1.0) * 0.5
    rumble = aband(s, 60, 300) * 0.35
    patter = bursts(s, 300, 0.006, 1500, 8000, 500, (0.2, 1.0)) * 0.6
    return loopable(norm(hiss + rumble + patter) * 0.7, 1.0)


def rain_roof():
    s = 16.0
    taps = tone_hits(s, 28, 650, 1500, 90, 0.05) * 0.6
    clicks = bursts(s, 40, 0.005, 1500, 6000, 600, (0.2, 0.8)) * 0.5
    drips = tone_hits(s, 3, 900, 1400, 25, 0.12) * 0.4
    return loopable(norm(taps + clicks + drips) * 0.55, 1.0)


def rain_leaves():
    s = 16.0
    patter = bursts(s, 140, 0.015, 1500, 6000, 220, (0.15, 0.7))
    hiss = aband(s, 2500, 8000) * 0.12
    return loopable(norm(patter + hiss) * 0.55, 1.0)


def snow_wind():
    s = 20.0
    gust = drift(s, 3.5, 0.3, 1.0)
    hollow = aband(s, 100, 500) * gust
    whistle = aband(s, 340, 400) * gust ** 3 * 0.8
    return loopable(norm(hollow + whistle) * 0.6, 1.0)


def thunder():
    s = 7.0
    n = int(s * RATE)
    x = np.arange(n) / RATE
    crack = band(anoise(s), 200, 3000) * np.exp(-x * 9.0) * np.clip(x / 0.02, 0, 1) * 0.6
    roll = aband(s, 25, 180) * np.exp(-x * 0.55) * drift(s, 0.4, 0.3, 1.0, 1.5) * np.clip(x / 0.3, 0, 1)
    out = norm(crack + roll * 1.4) * 0.9
    m = int(0.8 * RATE)
    out[-m:] *= np.linspace(1, 0, m)   # fades out; the crack starts at once
    return out


def village_loop():
    s = 20.0
    n = int(s * RATE)
    out = aband(s, 80, 300) * 0.05
    at = amb.uniform(0.5, 2.0)
    while at < s - 3.0:
        # A few strikes on metal or wood, somewhere off in the village.
        metal = amb.uniform() < 0.6
        for k in range(amb.integers(2, 6)):
            m = int(0.25 * RATE)
            x = np.arange(m) / RATE
            if metal:
                f = amb.uniform(1300, 1700)
                hit = (np.sin(2 * np.pi * f * x) + 0.5 * np.sin(2 * np.pi * f * 2.76 * x)) * np.exp(-x * 30)
            else:
                f = amb.uniform(180, 320)
                hit = np.sin(2 * np.pi * f * x) * np.exp(-x * 45) + band(anoise(0.25), 500, 2500) * np.exp(-x * 80) * 0.5
            i = int((at + k * amb.uniform(0.45, 0.7)) * RATE)
            if i + m < n:
                out[i:i + m] += hit * amb.uniform(0.25, 0.5)
        at += amb.uniform(3.0, 6.0)
    # A creak of wood now and then.
    for _ in range(3):
        m = int(0.6 * RATE)
        x = np.arange(m) / RATE
        f = amb.uniform(170, 240) * (1 + 0.15 * np.sin(2 * np.pi * 3 * x))
        creak = np.sign(np.sin(2 * np.pi * np.cumsum(f) / RATE)) * np.sin(np.pi * x / x[-1]) * 0.06
        i = amb.integers(0, n - m - 1)
        out[i:i + m] += band(creak, 150, 1800)
    return loopable(norm(band(out, 60, 5000)) * 0.5, 1.0)


def forge_loop():
    s = 12.0
    tt = t(s)
    roar = aband(s, 60, 600) * 0.5
    bellows = aband(s, 150, 900) * (0.5 + 0.5 * np.sin(2 * np.pi * tt / 3.0)) ** 2 * 0.6
    sparks = bursts(s, 12, 0.02, 2000, 8000, 160, (0.1, 0.5))
    return loopable(norm(roar + bellows + sparks) * 0.6, 1.0)


AMBIENCE = [wind_soft, wind_strong, forest_rustle, ocean_waves, shore_lap, river, rain_light, rain_heavy,
            rain_roof, rain_leaves, snow_wind, village_loop, forge_loop]


if __name__ == "__main__":
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == "ambience":
        for fn in AMBIENCE:
            save("amb_" + fn.__name__, fn(), 0)
        save("amb_thunder", thunder(), 2)
        sys.exit(0)
    for fn in [chop, mine, pick, step, eat, build, craft, swing, hit, hurt, wolf_howl, wolf_bite,
               wolf_yelp, discover, shrine, ui]:
        save(fn.__name__, fn())
    save("fire_loop", fire_loop(), 3)
    save("day_loop", day_loop(), 3)
    save("night_loop", night_loop(), 3)
    save("music_day", music_day(), 3)
    save("music_night", music_night(), 3)
