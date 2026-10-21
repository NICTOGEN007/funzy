#!/usr/bin/env python3
"""Synthesises Funzy's sound effects into app/assets/sfx/*.wav (pure Python).

Run from the repo root: python3 tools/gen_sfx.py
"""
import math
import os
import random
import struct
import wave

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "app", "assets", "sfx")
rng = random.Random(42)


def env(i, n, attack=0.004, decay=6.0):
    """Fast attack, exponential decay envelope for sample i of n."""
    t = i / RATE
    a = min(1.0, t / attack) if attack else 1.0
    return a * math.exp(-decay * i / n)


def tone(freq, dur, decay=6.0, harmonics=((1, 1.0),), attack=0.004):
    n = int(RATE * dur)
    out = []
    for i in range(n):
        t = i / RATE
        s = sum(a * math.sin(2 * math.pi * freq * h * t) for h, a in harmonics)
        out.append(s * env(i, n, attack, decay))
    return out


def sweep(f0, f1, dur, decay=3.0, wobble=0.0, wobble_hz=12.0, harmonics=((1, 1.0),)):
    n = int(RATE * dur)
    out, phase = [], 0.0
    for i in range(n):
        u = i / n
        f = f0 + (f1 - f0) * u
        f *= 1 + wobble * math.sin(2 * math.pi * wobble_hz * i / RATE)
        phase += 2 * math.pi * f / RATE
        s = sum(a * math.sin(phase * h) for h, a in harmonics)
        out.append(s * env(i, n, 0.01, decay))
    return out


def noise_burst(dur, decay=20.0, lowpass=0.5):
    n = int(RATE * dur)
    out, prev = [], 0.0
    for i in range(n):
        prev = prev + lowpass * (rng.uniform(-1, 1) - prev)
        out.append(prev * env(i, n, 0.0005, decay))
    return out


def mix(*parts):
    n = max(len(p) for p in parts)
    return [sum(p[i] for p in parts if i < len(p)) for i in range(n)]


def place(base, part, at, gain=1.0):
    start = int(at * RATE)
    need = start + len(part)
    if len(base) < need:
        base.extend([0.0] * (need - len(base)))
    for i, v in enumerate(part):
        base[start + i] += v * gain


def save(name, samples, peak=0.85):
    top = max(1e-9, max(abs(s) for s in samples))
    scale = peak / top
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))
    print(f"{name}.wav  {len(samples) / RATE:.2f}s")


NOTE = {"C5": 523.25, "D5": 587.33, "E5": 659.25, "G5": 783.99, "A5": 880.0,
        "C6": 1046.5, "E6": 1318.5, "G6": 1568.0}
BELL = ((1, 1.0), (2, 0.35), (3, 0.15))


def dice_roll():
    """Plastic dice rattling in a cup: clicks that get sparser as it settles."""
    out, t = [], 0.0
    gap = 0.028
    while t < 0.75:
        click = mix(noise_burst(0.02, 40, 0.8),
                    tone(rng.uniform(900, 1700), 0.02, 120, attack=0.0005))
        place(out, click, t, rng.uniform(0.5, 1.0) * (1 - t / 1.1))
        t += gap * (1 + (t / 0.75) ** 2 * 2.5) * rng.uniform(0.8, 1.2)
    return out


def land():
    return mix(sweep(170, 60, 0.18, 14, harmonics=((1, 1.0), (2, 0.3))),
               noise_burst(0.03, 60, 0.6))


def step():
    return mix(tone(740, 0.09, 30, ((1, 1.0), (2, 0.4))),
               noise_burst(0.01, 100, 0.9))


def ladder():
    out = []
    for k, n in enumerate(["C5", "E5", "G5", "C6", "E6"]):
        place(out, tone(NOTE[n], 0.28, 9, BELL), k * 0.085)
    return out


def snake():
    hiss = noise_burst(0.5, 4.0, 0.15)
    glide = sweep(760, 110, 0.85, 2.2, wobble=0.07, wobble_hz=9,
                  harmonics=((1, 1.0), (2, 0.5), (3, 0.25)))
    out = list(glide)
    place(out, hiss, 0.0, 0.35)
    return out


def win():
    out = []
    for at, n, dur in [(0.0, "C5", 0.18), (0.14, "E5", 0.18), (0.28, "G5", 0.18),
                       (0.42, "C6", 0.9)]:
        place(out, tone(NOTE[n], dur + 0.3, 3.5, BELL), at)
    place(out, tone(NOTE["E6"], 0.9, 3.5, BELL), 0.42, 0.6)
    place(out, tone(NOTE["G6"], 0.9, 3.5, BELL), 0.42, 0.4)
    return out


def turn():
    out = []
    place(out, tone(NOTE["A5"], 0.25, 9, BELL), 0.0)
    place(out, tone(NOTE["E6"], 0.35, 7, BELL), 0.09)
    return out


def blocked():
    out = []
    place(out, sweep(230, 160, 0.16, 9, harmonics=((1, 1.0), (2, 0.4))), 0.0)
    place(out, sweep(190, 120, 0.2, 9, harmonics=((1, 1.0), (2, 0.4))), 0.13)
    return out


def puck_hit():
    """Hard plastic knock: short bright click over a low thump."""
    return mix(noise_burst(0.025, 70, 0.7),
               tone(1250, 0.07, 55, ((1, 1.0), (2, 0.5)), attack=0.0005),
               sweep(220, 90, 0.09, 30, harmonics=((1, 1.0),)))


def puck_wall():
    """Softer, duller bounce off the rail."""
    return mix(noise_burst(0.02, 80, 0.35),
               tone(620, 0.06, 70, ((1, 1.0), (2, 0.25)), attack=0.0005))


def goal():
    """Arena horn: two stacked buzzy notes with a rising swell."""
    horn = ((1, 1.0), (2, 0.7), (3, 0.5), (4, 0.3))
    out = []
    place(out, sweep(196, 262, 0.9, 1.6, harmonics=horn), 0.0)
    place(out, sweep(294, 392, 0.9, 1.6, harmonics=horn), 0.0, 0.6)
    place(out, noise_burst(0.06, 30, 0.5), 0.0, 0.4)
    return out


def beep():
    """Countdown tick."""
    return tone(NOTE["A5"], 0.16, 14, ((1, 1.0), (2, 0.2)))


def go():
    """Countdown finish: a higher, longer beep."""
    return tone(NOTE["E6"], 0.4, 7, BELL)


def hit_light():
    """Punchy slap with a short low body."""
    return mix(noise_burst(0.05, 45, 0.55),
               sweep(260, 110, 0.1, 22, harmonics=((1, 1.0), (2, 0.3))),
               tone(900, 0.03, 90, attack=0.0005))


def hit_heavy():
    """Big thud: deep drop, crunchy noise, long tail."""
    return mix(noise_burst(0.12, 22, 0.4),
               sweep(180, 40, 0.28, 9, harmonics=((1, 1.0), (2, 0.5))),
               tone(520, 0.05, 80, ((1, 1.0), (3, 0.3)), attack=0.0005))


def block_hit():
    """Dull clack: something solid stopping the blow."""
    return mix(noise_burst(0.03, 70, 0.25),
               tone(340, 0.08, 45, ((1, 1.0), (2, 0.6), (5, 0.2)), attack=0.0005))


def whoosh():
    """Air cut: filtered noise swelling up then dying."""
    n = int(RATE * 0.18)
    out, prev = [], 0.0
    for i in range(n):
        u = i / n
        prev = prev + (0.15 + 0.5 * u) * (rng.uniform(-1, 1) - prev)
        out.append(prev * math.sin(math.pi * u) ** 1.5)
    return out


def fireball():
    """Rising energy burst with a crackle."""
    return mix(sweep(300, 900, 0.35, 3.0, wobble=0.04, wobble_hz=30,
                     harmonics=((1, 1.0), (2, 0.5), (3, 0.3))),
               noise_burst(0.3, 6.0, 0.2))


def ko():
    """Heavy impact, then a falling tone."""
    out = list(hit_heavy())
    place(out, sweep(520, 70, 0.9, 3.0, harmonics=((1, 1.0), (2, 0.4))), 0.12, 0.7)
    return out


def eat():
    """Bright two-note blip: a snake swallowing an apple."""
    out = []
    place(out, tone(NOTE["G5"], 0.12, 28, BELL), 0.0)
    place(out, tone(NOTE["C6"], 0.16, 22, BELL), 0.055)
    return out


def crash():
    """A snake hitting something: dull smack, then a short falling groan."""
    return mix(noise_burst(0.2, 18, 0.35),
               sweep(320, 55, 0.32, 8, harmonics=((1, 1.0), (2, 0.5))),
               tone(480, 0.04, 90, ((1, 1.0), (3, 0.3)), attack=0.0005))


def scaled(part, gain):
    return [s * gain for s in part]


def tap():
    """Soft bubble pop for any button press."""
    return mix(sweep(380, 920, 0.085, 26, harmonics=((1, 1.0), (2, 0.2))),
               scaled(noise_burst(0.012, 140, 0.85), 0.25))


def select():
    """A pick: two quick rising marimba notes."""
    out = []
    place(out, tone(NOTE["G5"], 0.22, 14, BELL), 0.0)
    place(out, tone(NOTE["C6"], 0.3, 11, BELL), 0.07)
    return out


def back():
    """Stepping back: a short bubble that slides down."""
    return mix(sweep(760, 340, 0.11, 22, harmonics=((1, 1.0), (2, 0.15))),
               scaled(noise_burst(0.01, 150, 0.8), 0.2))


def ready():
    """Ready: a fast, bright three-note sparkle."""
    out = []
    for k, n in enumerate(["E5", "G5", "C6"]):
        place(out, tone(NOTE[n], 0.2, 13, BELL), k * 0.055)
    place(out, tone(NOTE["E6"], 0.3, 10, BELL), 0.17, 0.45)
    return out


def join():
    """Someone walked in: a friendly two-note door chime."""
    out = []
    place(out, tone(NOTE["G5"], 0.4, 7, BELL), 0.0)
    place(out, tone(NOTE["E6"], 0.55, 6, BELL), 0.13, 0.8)
    place(out, scaled(sweep(300, 700, 0.1, 25), 0.35), 0.0)
    return out


def start():
    """Game on: a rising swoosh into a bright major chord."""
    out = []
    swoosh = mix(sweep(180, 900, 0.34, 2.5, harmonics=((1, 1.0), (2, 0.3))),
                 scaled(noise_burst(0.34, 5.0, 0.12), 0.35))
    place(out, swoosh, 0.0, 0.7)
    for n, gain in [("C5", 1.0), ("E5", 0.8), ("G5", 0.8), ("C6", 0.9)]:
        place(out, tone(NOTE[n], 0.9, 3.8, BELL), 0.3, gain)
    return out


SQUARE = ((1, 1.0), (3, 0.33), (5, 0.2))  # a buzzy, arcade-ish voice


def hockey_hit():
    """Arcade zap: a bright falling square sweep over a thump and a click."""
    return mix(noise_burst(0.012, 90, 0.8),
               sweep(1500, 420, 0.11, 22, harmonics=SQUARE),
               scaled(sweep(170, 70, 0.09, 28), 0.8))


def hockey_wall():
    """Rail ping: a short rising chirp."""
    return mix(sweep(900, 1700, 0.06, 28, harmonics=((1, 1.0), (2, 0.3))),
               scaled(noise_burst(0.01, 100, 0.5), 0.4))


def hockey_post():
    """Goal post: a metallic clang from inharmonic partials."""
    base = 540
    parts = [scaled(tone(base * r, 0.5, d, ((1, 1.0),), attack=0.0006), g)
             for r, d, g in ((1.0, 7, 1.0), (2.76, 9, 0.7),
                             (5.4, 12, 0.5), (8.93, 16, 0.35))]
    return mix(noise_burst(0.01, 100, 0.8), *parts)


def hockey_bump():
    """A mallet meeting a wall or a team-mate: a soft low blip."""
    return mix(sweep(210, 95, 0.09, 25, harmonics=((1, 1.0), (2, 0.4))),
               scaled(noise_burst(0.015, 60, 0.2), 0.5))


def hockey_goal():
    """Goal! A rising run of arcade notes landing on a bright chord."""
    out = []
    place(out, sweep(220, 1300, 0.32, 2.2, harmonics=SQUARE), 0.0, 0.5)
    for i, n in enumerate(["C5", "E5", "G5", "C6", "E6"]):
        place(out, tone(NOTE[n], 0.16, 7, SQUARE), 0.1 + i * 0.07, 0.8)
    for n, gain in [("C6", 0.9), ("E6", 0.8), ("G6", 0.7)]:
        place(out, tone(NOTE[n], 0.7, 3.6, SQUARE), 0.5, gain)
    for _ in range(10):  # sparkles
        place(out, tone(rng.uniform(2200, 4200), 0.05, 40), rng.uniform(0.4, 1.0), 0.18)
    return out


def cheer():
    """A crowd roaring and clapping: band-limited noise swelling then fading."""
    n = int(RATE * 1.6)
    out, a, b = [], 0.0, 0.0
    for i in range(n):
        u = i / n
        a += 0.22 * (rng.uniform(-1, 1) - a)
        b += 0.03 * (a - b)
        swell = math.sin(math.pi * min(1.0, u * 1.15)) ** 0.8
        out.append((a - b) * swell * 2.2)
    for _ in range(26):
        place(out, noise_burst(0.012, 80, 0.6), rng.uniform(0.15, 1.4), 0.5)
    return out


def dash():
    """Quick burst: a short whoosh rising in pitch."""
    n = int(RATE * 0.14)
    air, prev = [], 0.0
    for i in range(n):
        u = i / n
        prev = prev + (0.3 + 0.5 * u) * (rng.uniform(-1, 1) - prev)
        air.append(prev * math.sin(math.pi * u) ** 1.2)
    return mix(air, sweep(300, 700, 0.12, 8, harmonics=((1, 0.4),)))


def grab():
    """Meaty grab: a dull thump with cloth rustle."""
    return mix(noise_burst(0.08, 30, 0.2),
               sweep(150, 70, 0.14, 12, harmonics=((1, 1.0), (2, 0.4))))


def parry():
    """Bright metallic clang: a perfect deflect."""
    return mix(noise_burst(0.02, 90, 0.7),
               tone(1480, 0.35, 9, ((1, 1.0), (2.76, 0.6), (5.4, 0.4)),
                    attack=0.0005),
               tone(880, 0.25, 12, ((1, 0.8), (2.4, 0.5))))


def jump():
    """Light hop: a quick rising chirp."""
    return sweep(280, 520, 0.12, 9, harmonics=((1, 1.0), (2, 0.2)))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name, fn in [("roll", dice_roll), ("land", land), ("step", step),
                     ("ladder", ladder), ("snake", snake), ("win", win),
                     ("turn", turn), ("blocked", blocked), ("puckHit", puck_hit),
                     ("puckWall", puck_wall), ("goal", goal), ("beep", beep),
                     ("go", go), ("hitLight", hit_light), ("hitHeavy", hit_heavy),
                     ("blockHit", block_hit), ("whoosh", whoosh),
                     ("fireball", fireball), ("ko", ko), ("eat", eat),
                     ("crash", crash), ("tap", tap), ("select", select),
                     ("back", back), ("ready", ready), ("join", join),
                     ("start", start), ("hockeyHit", hockey_hit),
                     ("hockeyWall", hockey_wall), ("hockeyPost", hockey_post),
                     ("hockeyBump", hockey_bump), ("hockeyGoal", hockey_goal),
                     ("cheer", cheer), ("dash", dash), ("grab", grab),
                     ("parry", parry), ("jump", jump)]:
        save(name, fn())
