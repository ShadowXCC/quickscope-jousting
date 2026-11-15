#!/usr/bin/env python3
"""Generates every sound in the build, from numbers (M11).

Run it from the project root; it writes resources/audio/*.wav and prints what
it wrote. Nothing is downloaded, so there is no sample to licence, credit or
remove - the same call docs/DESIGN.md's M8 note made for the camo patterns,
and for the same reason: a sound that is a handful of parameters can be
re-tuned by editing them, and it travels as a hundred lines of Python rather
than as a megabyte of somebody else's recording.

    tools/gen_audio.py              # write them all
    tools/gen_audio.py rifle_near   # just one, while tuning it
    tools/gen_audio.py --out=DIR    # somewhere else, which is how
                                    # tools/pageant_check.sh proves the files
                                    # in the repository are the ones this
                                    # script writes

Standard library only: wave, struct, math, random. No numpy, no ffmpeg, no sox.

The register is a sincere medieval world with an MLG-nostalgia meta layer
(docs/DESIGN.md), so the horns are natural-harmonic brass and the rifle is a
sharp modern crack. That contrast is the joke the whole game is built on and
the audio is allowed to state it.
"""

import math
import os
import random
import struct
import sys
import wave
import zlib

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "resources", "audio")


# --- the toolkit -----------------------------------------------------------

def silence(seconds):
    return [0.0] * int(seconds * RATE)


def noise(seconds, rng):
    return [rng.uniform(-1.0, 1.0) for _ in range(int(seconds * RATE))]


def sine(seconds, freq, phase=0.0):
    n = int(seconds * RATE)
    return [math.sin(phase + 2.0 * math.pi * freq * i / RATE) for i in range(n)]


def sweep(seconds, start, end):
    """A sine whose frequency glides from start to end."""
    n = int(seconds * RATE)
    out = []
    phase = 0.0
    for i in range(n):
        f = start + (end - start) * (i / max(1, n - 1))
        phase += 2.0 * math.pi * f / RATE
        out.append(math.sin(phase))
    return out


def envelope(samples, attack, decay, curve=2.0):
    """Attack in seconds, then an exponential decay over the rest."""
    n = len(samples)
    rise = max(1, int(attack * RATE))
    out = []
    for i, s in enumerate(samples):
        if i < rise:
            a = i / rise
        else:
            t = (i - rise) / max(1.0, decay * RATE)
            a = math.exp(-curve * t)
        out.append(s * a)
    return out


def lowpass(samples, cutoff, poles=1):
    """A one-pole lowpass, run `poles` times. Dull is what distance sounds like."""
    out = list(samples)
    for _ in range(poles):
        alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
        last = 0.0
        run = []
        for s in out:
            last += alpha * (s - last)
            run.append(last)
        out = run
    return out


def highpass(samples, cutoff):
    low = lowpass(samples, cutoff)
    return [s - l for s, l in zip(samples, low)]


def mix(*tracks):
    """Sum tracks of any lengths."""
    n = max(len(t) for t in tracks)
    out = [0.0] * n
    for track in tracks:
        for i, s in enumerate(track):
            out[i] += s
    return out


def after(seconds, samples):
    return silence(seconds) + samples


def gain(samples, factor):
    return [s * factor for s in samples]


def normalise(samples, peak=0.89):
    high = max(1e-9, max(abs(s) for s in samples))
    return [s * peak / high for s in samples]


def seamless(samples, fade=0.25):
    """Wrap the tail into the head so a loop has no seam."""
    n = len(samples)
    cross = int(fade * RATE)
    out = list(samples[:n - cross])
    for i in range(cross):
        a = i / cross
        out[i] = out[i] * a + samples[n - cross + i] * (1.0 - a)
    return out


def write(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.normpath(os.path.join(OUT, name + ".wav"))
    data = b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767))
                    for s in samples)
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(data)
    print("  %-14s %5.2fs  %6.1f KB" % (name, len(samples) / RATE, len(data) / 1024.0))


# --- the rifle ---------------------------------------------------------------

def rifle_near(rng):
    """The crack of your own shot: a transient, a body, and a short tail.

    Three parts, because a rifle report is three things: the muzzle blast
    (broadband, gone in 3 ms), the pressure wave behind it (low, 80-160 Hz) and
    the tail the ground gives back.
    """
    crack = envelope(highpass(noise(0.05, rng), 900.0), 0.0004, 0.010, curve=6.0)
    body = envelope(mix(sweep(0.14, 170.0, 70.0), gain(sine(0.14, 95.0), 0.6)),
                    0.001, 0.05, curve=4.0)
    tail = envelope(lowpass(noise(0.34, rng), 2200.0, poles=2), 0.004, 0.11, curve=3.0)
    return normalise(mix(gain(crack, 1.0), gain(body, 0.75), gain(tail, 0.30)))


def rifle_far(rng):
    """The same shot heard across the lists: no transient left, a long tail.

    Air swallows the top of a report over a few hundred metres, which is why a
    distant rifle is a thump and a rolling echo rather than a snap. The
    simulation already delays this by the distance over the speed of sound; the
    timbre is the other half of saying "that was a long way off".
    """
    thump = envelope(mix(sweep(0.20, 120.0, 58.0), gain(sine(0.2, 74.0), 0.7)),
                     0.004, 0.07, curve=3.0)
    roll = envelope(lowpass(noise(0.75, rng), 700.0, poles=3), 0.02, 0.26, curve=2.2)
    return normalise(mix(gain(thump, 0.8), gain(roll, 0.55)), peak=0.75)


def bolt(rng):
    """The bolt cycled: back, and then forward into battery."""
    def click(bright, length):
        tick = envelope(highpass(noise(length, rng), 1600.0), 0.0003, 0.012, curve=7.0)
        ring = envelope(sine(length, bright), 0.0005, 0.016, curve=6.0)
        return mix(gain(tick, 1.0), gain(ring, 0.35))
    return normalise(mix(click(2400.0, 0.08), after(0.11, click(1700.0, 0.10))),
                     peak=0.55)


def chamber(rng):
    """A round dropping into the chamber: smaller, brighter, one event."""
    tick = envelope(highpass(noise(0.06, rng), 2200.0), 0.0003, 0.009, curve=8.0)
    ring = envelope(sine(0.06, 3100.0), 0.0004, 0.010, curve=7.0)
    return normalise(mix(gain(tick, 1.0), gain(ring, 0.4)), peak=0.42)


def dry(rng):
    """The hammer on an empty chamber. Deliberately small and disappointing."""
    return normalise(envelope(highpass(noise(0.05, rng), 2600.0), 0.0002, 0.006,
                              curve=9.0), peak=0.34)


# --- what a round arrives at -------------------------------------------------

def hit_body(rng):
    """A round into a rider: a wet low thud with almost no top."""
    thud = envelope(sweep(0.13, 260.0, 90.0), 0.001, 0.035, curve=4.0)
    slap = envelope(lowpass(noise(0.09, rng), 1400.0, poles=2), 0.0008, 0.022, curve=5.0)
    return normalise(mix(gain(thud, 0.9), gain(slap, 0.6)), peak=0.70)


def hit_horse(rng):
    """Heavier, lower, and it carries: the animal is half a tonne."""
    thud = envelope(sweep(0.22, 170.0, 55.0), 0.001, 0.07, curve=3.0)
    slap = envelope(lowpass(noise(0.14, rng), 900.0, poles=2), 0.001, 0.04, curve=4.0)
    return normalise(mix(gain(thud, 1.0), gain(slap, 0.5)), peak=0.76)


def hit_plate(rng):
    """The second's plate taking it: struck steel, and then it is gone.

    Three inharmonic partials rather than a chord. A plate is not tuned, and
    anything that rings on a scale reads as a bell instead of as armour.
    """
    partials = [(740.0, 1.0), (1163.0, 0.62), (1987.0, 0.35), (2931.0, 0.18)]
    rings = [gain(envelope(sine(0.9, f), 0.0006, 0.22 / (i + 1), curve=2.4), a)
             for i, (f, a) in enumerate(partials)]
    strike = envelope(highpass(noise(0.05, rng), 1800.0), 0.0003, 0.01, curve=8.0)
    return normalise(mix(gain(strike, 0.8), *rings), peak=0.80)


def hit_ground(rng):
    """Into the turf: a dull slap and a spray of dirt."""
    slap = envelope(lowpass(noise(0.10, rng), 600.0, poles=2), 0.001, 0.028, curve=5.0)
    grit = envelope(highpass(noise(0.18, rng), 2500.0), 0.004, 0.05, curve=3.0)
    return normalise(mix(gain(slap, 1.0), gain(grit, 0.22)), peak=0.52)


def hit_wood(rng):
    """Into an outer rail: a hard knock with a little splinter in it.

    The rails are a wooden fence and this is what a round into one sounds
    like. It used to say "the lists or a rail", which was written before
    anything played either - the lists are stone and have hit_stone now.
    """
    knock = envelope(mix(sine(0.12, 320.0), gain(sine(0.12, 193.0), 0.7)),
                     0.0006, 0.03, curve=5.0)
    chips = envelope(highpass(noise(0.12, rng), 3000.0), 0.001, 0.025, curve=5.0)
    return normalise(mix(gain(knock, 1.0), gain(chips, 0.3)), peak=0.58)


def hit_stone(rng):
    """Into the lists: a dry crack with dust off it and no ring at all.

    hit_wood's opposite number. The lists are stone and the outer rails are
    wood - ArenaDressing says so in as many words - so the two surfaces get
    two sounds. Wood is hollow and keeps a splinter; stone is higher, shorter
    and inharmonic, and what comes off it is dust.
    """
    crack = envelope(mix(sine(0.07, 540.0), gain(sine(0.07, 921.0), 0.55)),
                     0.0004, 0.014, curve=7.0)
    dust = envelope(highpass(noise(0.09, rng), 4200.0), 0.0008, 0.030, curve=4.0)
    return normalise(mix(gain(crack, 1.0), gain(dust, 0.42)), peak=0.58)


def marker(rng):
    """The hit marker. Not a sound in the world - a sound in the meta layer.

    docs/DESIGN.md's tone is a sincere medieval world with an MLG-nostalgia
    layer over it, and this is the clearest place that layer is allowed to
    speak: a short bright two-tone tick, straight out of a 2009 killfeed.
    """
    one = envelope(sine(0.05, 1760.0), 0.0005, 0.013, curve=6.0)
    two = after(0.035, envelope(sine(0.07, 2640.0), 0.0005, 0.016, curve=6.0))
    return normalise(mix(one, gain(two, 0.75)), peak=0.44)


# --- the horse ---------------------------------------------------------------

def hoof(rng):
    """One hoof on turf. Played on a cadence from the horse's own speed."""
    body = envelope(sweep(0.09, 150.0, 62.0), 0.0008, 0.022, curve=5.0)
    turf = envelope(lowpass(noise(0.08, rng), 1100.0, poles=2), 0.0008, 0.018, curve=6.0)
    return normalise(mix(gain(body, 1.0), gain(turf, 0.55)), peak=0.46)


def snort(rng):
    """A horse clearing its nose. Breathy, voiced, and short."""
    breath = envelope(lowpass(noise(0.34, rng), 1700.0, poles=2), 0.02, 0.10, curve=2.5)
    voice = envelope(mix(sweep(0.30, 185.0, 128.0), gain(sweep(0.30, 370.0, 256.0), 0.4)),
                     0.03, 0.09, curve=2.5)
    flutter = [1.0 + 0.45 * math.sin(2.0 * math.pi * 31.0 * i / RATE)
               for i in range(len(breath))]
    shaped = [b * f for b, f in zip(breath, flutter)]
    return normalise(mix(gain(shaped, 1.0), gain(voice, 0.5)), peak=0.40)


# --- the herald --------------------------------------------------------------

def brass(seconds, fundamental, attack=0.035, decay=0.5, bite=1.0):
    """A natural horn: harmonics 1..8, falling away, with a little rasp.

    A medieval herald's trumpet has no valves, so every note it can play is a
    harmonic of one tube - which is why these all sound related. The rasp is a
    touch of the odd harmonics lifted, because a clean sine stack reads as an
    organ.
    """
    parts = []
    for h in range(1, 9):
        amp = (1.0 / (h ** 1.25)) * (1.0 + (0.5 * bite if h % 2 else 0.0))
        parts.append(gain(sine(seconds, fundamental * h), amp))
    tone = mix(*parts)
    # A breath of air through the tube.
    return envelope(tone, attack, decay, curve=2.2)


def note(start, seconds, freq, level=1.0, **kw):
    return after(start, gain(brass(seconds, freq, **kw), level))


HORN = 233.08  # B flat, the natural pitch of a long straight herald's trumpet


def horn_short(_rng):
    """One call. A phase begins."""
    return normalise(note(0.0, 0.55, HORN * 3.0), peak=0.62)


def horn_double(_rng):
    """Two rising calls: a round has been won."""
    return normalise(mix(note(0.0, 0.30, HORN * 3.0),
                         note(0.26, 0.60, HORN * 4.0)), peak=0.66)


def horn_low(_rng):
    """A long low call. Something has gone against you."""
    return normalise(mix(note(0.0, 1.10, HORN * 2.0, decay=0.8, bite=0.6),
                         note(0.0, 1.10, HORN * 1.0, level=0.5, decay=0.8)), peak=0.58)


def fanfare(_rng):
    """The match. Four notes up the harmonic series and a held fifth."""
    return normalise(mix(
        note(0.00, 0.22, HORN * 3.0),
        note(0.18, 0.22, HORN * 4.0),
        note(0.36, 0.22, HORN * 5.0),
        note(0.54, 0.95, HORN * 6.0, decay=0.65),
        note(0.54, 0.95, HORN * 4.0, level=0.55, decay=0.65),
    ), peak=0.72)


def sting_kill(_rng):
    """A rider is down, and it was yours. Short, bright, no ceremony."""
    return normalise(mix(note(0.0, 0.16, HORN * 6.0, attack=0.004, decay=0.11),
                         note(0.10, 0.34, HORN * 8.0, attack=0.004, decay=0.16)),
                     peak=0.58)


def sting_down(_rng):
    """You are the one who went down. The same shape, falling."""
    return normalise(mix(note(0.0, 0.18, HORN * 4.0, attack=0.006, decay=0.12, bite=0.4),
                         note(0.12, 0.55, HORN * 2.0, attack=0.01, decay=0.3, bite=0.4)),
                     peak=0.54)


# --- the ground ---------------------------------------------------------------

def wind(rng):
    """Four seconds of wind that loops without a seam."""
    base = lowpass(noise(4.6, rng), 420.0, poles=3)
    gust = [1.0 + 0.5 * math.sin(2.0 * math.pi * 0.11 * i / RATE)
            + 0.25 * math.sin(2.0 * math.pi * 0.29 * i / RATE + 1.3)
            for i in range(len(base))]
    shaped = [b * g for b, g in zip(base, gust)]
    return normalise(seamless(shaped, 0.6), peak=0.30)


def crowd(rng):
    """A distant gallery, murmuring. Never words, or they would be words."""
    body = lowpass(noise(5.2, rng), 900.0, poles=2)
    body = highpass(body, 180.0)
    swell = [0.7 + 0.3 * math.sin(2.0 * math.pi * 0.17 * i / RATE)
             + 0.15 * math.sin(2.0 * math.pi * 0.41 * i / RATE + 2.1)
             for i in range(len(body))]
    shaped = [b * s for b, s in zip(body, swell)]
    return normalise(seamless(shaped, 0.7), peak=0.22)


# --- the crowd's voice (M20) -----------------------------------------------------
#
# docs/DESIGN.md, "The crowd": cheers on a kill, a gasp at a near miss, a groan at a
# broken plate, and a roar when the underdog wins. Built from the same noise as the
# gallery's murmur, shaped by how a few hundred throats would move together: a
# cheer rises and spreads, a gasp is one sharp breath in, a groan sags.

def swell(samples, rise, hold, fall):
    """Up over `rise` seconds, flat for `hold`, down over `fall`: a crowd, not a hit."""
    n = len(samples)
    r = max(1, int(rise * RATE))
    h = int(hold * RATE)
    f = max(1, int(fall * RATE))
    out = []
    for i, x in enumerate(samples):
        if i < r:
            a = (i / r) ** 1.5
        elif i < r + h:
            a = 1.0
        else:
            a = max(0.0, 1.0 - (i - r - h) / f) ** 1.6
        out.append(x * a)
    return out


def throats(seconds, rng, low, high):
    """Many voices at once: noise held between `low` and `high` hertz."""
    return highpass(lowpass(noise(seconds, rng), high, poles=2), low)


def whoops(seconds, rng, count, lo, hi):
    """A few voices standing out of the roar, each a short gliding vowel."""
    parts = []
    for _ in range(count):
        start = rng.uniform(0.05, seconds * 0.6)
        length = rng.uniform(0.25, 0.55)
        f0 = rng.uniform(lo, hi)
        voice = sweep(length, f0, f0 * rng.uniform(1.2, 1.6))
        voice = [math.tanh(2.2 * v) for v in voice]
        voice = lowpass(voice, 1800.0)
        parts.append(after(start, envelope(voice, 0.05, length * 0.6, curve=1.4)))
    return mix(*parts) if parts else silence(seconds)


def crowd_cheer(rng):
    """A kill: the stands go up, a rising, spreading cheer with a few voices out of it."""
    body = swell(throats(1.9, rng, 260.0, 2600.0), 0.18, 0.55, 1.1)
    return normalise(mix(body, gain(whoops(1.9, rng, 6, 300.0, 520.0), 0.22)), peak=0.62)


def crowd_gasp(rng):
    """A near miss: one sharp breath in from everyone, and gone."""
    breath = throats(0.8, rng, 700.0, 4200.0)
    return normalise(swell(breath, 0.07, 0.05, 0.55), peak=0.45)


def crowd_groan(rng):
    """A plate broken: a low sagging "ohhh", voices falling together."""
    body = swell(throats(1.5, rng, 110.0, 700.0), 0.12, 0.35, 0.95)
    voices = mix(*[gain(lowpass(sweep(1.4, f, f * 0.72), 600.0), 0.18)
                   for f in (196.0, 233.0, 262.0, 311.0)])
    return normalise(mix(body, swell(voices, 0.1, 0.4, 0.85)), peak=0.52)


def crowd_roar(rng):
    """The underdog wins: the whole crowd, on its feet, with whistles."""
    body = swell(throats(2.8, rng, 200.0, 3000.0), 0.25, 1.2, 1.3)
    whistles = []
    for _ in range(4):
        start = rng.uniform(0.2, 1.6)
        f0 = rng.uniform(2200.0, 3000.0)
        whistles.append(after(start, envelope(sweep(0.45, f0, f0 * 1.25), 0.02, 0.35, curve=1.2)))
    return normalise(mix(body, gain(whoops(2.8, rng, 10, 280.0, 560.0), 0.25),
                         gain(mix(*whistles), 0.10)), peak=0.70)


# --- the weather and the hour (M18) ---------------------------------------------
#
# docs/DESIGN.md, "Time and weather": rain and storm beds with thunder claps and
# rolls; at night crickets, an owl and the torches' crackle; birdsong at dawn and
# by day; and a snow hush, which is the wind with the top taken off it. Every bed
# loops without a seam, as the wind and the crowd do.

def drops(seconds, rng, per_second, bright, length=0.004):
    """Raindrops: short ticks of filtered noise scattered at random."""
    track = [0.0] * int(seconds * RATE)
    count = int(seconds * per_second)
    for _ in range(count):
        at = rng.randrange(0, len(track))
        n = int(length * RATE * rng.uniform(0.6, 1.6))
        level = rng.uniform(0.2, 1.0)
        tick = envelope(noise(n / RATE, rng), 0.0005, length * 0.5, curve=5.0)
        tick = highpass(tick, bright)
        for i, v in enumerate(tick):
            if at + i < len(track):
                track[at + i] += v * level
    return track


def rain(rng):
    """Steady rain: a hiss with drops in it, loud enough to be weather."""
    hiss = highpass(lowpass(noise(6.0, rng), 5200.0, poles=2), 500.0)
    patter = drops(6.0, rng, 260, 1800.0)
    body = lowpass(noise(6.0, rng), 900.0, poles=2)
    shaped = mix(gain(hiss, 0.6), gain(patter, 0.35), gain(body, 0.35))
    return normalise(seamless(shaped, 0.8), peak=0.34)


def storm(rng):
    """A storm: heavy rain, gusts, and a low rumble that never quite stops."""
    hiss = highpass(lowpass(noise(7.0, rng), 4200.0, poles=2), 300.0)
    patter = drops(7.0, rng, 520, 1200.0, 0.006)
    gusts = lowpass(noise(7.0, rng), 320.0, poles=3)
    swell = [0.55 + 0.45 * math.sin(2.0 * math.pi * 0.14 * i / RATE)
             * math.sin(2.0 * math.pi * 0.31 * i / RATE + 0.7) for i in range(len(gusts))]
    gusts = [g * w for g, w in zip(gusts, swell)]
    rumble = lowpass(noise(7.0, rng), 70.0, poles=3)
    roll = [0.6 + 0.4 * math.sin(2.0 * math.pi * 0.07 * i / RATE + 1.9) for i in range(len(rumble))]
    rumble = [r * w for r, w in zip(rumble, roll)]
    shaped = mix(gain(normalise(hiss), 0.55), gain(normalise(patter), 0.30),
                 gain(normalise(gusts), 0.50), gain(normalise(rumble), 0.45))
    return normalise(seamless(shaped, 0.9), peak=0.42)


def thunder_clap(rng):
    """Lightning close by: the crack, the rip across the sky, and the boom under it."""
    crack = highpass(envelope(noise(0.06, rng), 0.0005, 0.018, curve=4.0), 900.0)
    rip = noise(0.7, rng)
    gate = []
    level = 0.0
    for i in range(len(rip)):
        if rng.random() < 0.004:
            level = rng.uniform(0.4, 1.0)
        level *= 0.9993
        gate.append(level)
    rip = highpass([r * g for r, g in zip(rip, gate)], 400.0)
    rip = envelope(rip, 0.01, 0.5, curve=2.5)
    boom = lowpass(noise(4.4, rng), 140.0, poles=3)
    boom = envelope(boom, 0.03, 2.2, curve=2.2)
    tail = lowpass(noise(4.4, rng), 60.0, poles=3)
    tail = envelope(tail, 0.4, 3.0, curve=1.6)
    return normalise(mix(gain(crack, 0.9), after(0.02, gain(normalise(rip), 0.55)),
                         after(0.05, gain(normalise(boom), 1.0)),
                         after(0.2, gain(normalise(tail), 0.7))), peak=0.89)


def thunder_roll(rng):
    """Lightning far off: no crack, only the roll, swelling and falling away."""
    body = lowpass(noise(6.0, rng), 110.0, poles=3)
    swells = [0.0] * len(body)
    for k in range(4):
        centre = rng.uniform(0.4, 3.2)
        width = rng.uniform(0.4, 1.1)
        height = rng.uniform(0.5, 1.0)
        for i in range(len(body)):
            t = i / RATE
            swells[i] += height * math.exp(-((t - centre) / width) ** 2)
    rolled = [b * w for b, w in zip(body, swells)]
    rolled = envelope(rolled, 0.3, 4.5, curve=1.2)
    return normalise(rolled, peak=0.80)


def crickets(rng):
    """A summer night: a few crickets at different pitches and rates."""
    seconds = 6.0
    track = [0.0] * int(seconds * RATE)
    for k in range(5):
        pitch = rng.uniform(3900.0, 4900.0)
        period = rng.uniform(0.45, 0.9)
        level = rng.uniform(0.35, 1.0)
        start = rng.uniform(0.0, period)
        t = start
        while t < seconds - 0.2:
            for pulse in range(rng.choice([2, 3, 3, 4])):
                at = int((t + pulse * 0.033) * RATE)
                n = int(0.016 * RATE)
                for i in range(n):
                    if at + i < len(track):
                        a = math.sin(math.pi * i / n)
                        track[at + i] += level * a * math.sin(2.0 * math.pi * pitch * (at + i) / RATE)
            t += period * rng.uniform(0.9, 1.1)
    bed = lowpass(noise(seconds, rng), 2000.0)
    return normalise(seamless(mix(track, gain(bed, 0.04)), 0.4), peak=0.22)


def owl(_rng):
    """A tawny owl, far off in the wood: hoo... hoo-hoo-hoo."""
    def hoot(seconds, freq, glide):
        n = int(seconds * RATE)
        out = []
        phase = 0.0
        for i in range(n):
            t = i / n
            f = freq * (1.0 + glide * t) * (1.0 + 0.006 * math.sin(2.0 * math.pi * 6.0 * i / RATE))
            phase += 2.0 * math.pi * f / RATE
            a = math.sin(math.pi * min(1.0, t * 1.4)) ** 1.5
            out.append(a * (math.sin(phase) + 0.25 * math.sin(2.0 * phase)))
        return out
    call = mix(hoot(0.55, 390.0, -0.04),
               after(1.05, hoot(0.18, 410.0, 0.02)),
               after(1.30, hoot(0.20, 400.0, 0.0)),
               after(1.55, hoot(0.42, 385.0, -0.05)))
    return normalise(lowpass(call, 1600.0), peak=0.50)


def torch(rng):
    """Torches burning: a low roar and the pop and tick of the pitch."""
    roar = lowpass(noise(5.0, rng), 500.0, poles=2)
    roar = highpass(roar, 60.0)
    waver = [0.7 + 0.3 * math.sin(2.0 * math.pi * 0.6 * i / RATE)
             * math.sin(2.0 * math.pi * 1.7 * i / RATE + 0.4) for i in range(len(roar))]
    roar = [r * w for r, w in zip(roar, waver)]
    pops = drops(5.0, rng, 14, 2500.0, 0.005)
    ticks = drops(5.0, rng, 40, 4000.0, 0.002)
    shaped = mix(gain(normalise(roar), 0.55), gain(normalise(pops), 0.60), gain(normalise(ticks), 0.25))
    return normalise(seamless(shaped, 0.5), peak=0.26)


def birds(rng):
    """Birdsong at dawn and by day: a few birds, phrases of quick chirps."""
    seconds = 7.0
    track = [0.0] * int(seconds * RATE)
    for bird in range(4):
        base = rng.uniform(2400.0, 4600.0)
        level = rng.uniform(0.4, 1.0)
        t = rng.uniform(0.0, 1.5)
        while t < seconds - 0.8:
            notes = rng.randint(2, 6)
            for k in range(notes):
                length = rng.uniform(0.04, 0.11)
                start = base * rng.uniform(0.85, 1.25)
                end = start * rng.uniform(0.7, 1.4)
                chirp = envelope(sweep(length, start, end), 0.004, length * 0.6, curve=3.0)
                at = int(t * RATE)
                for i, v in enumerate(chirp):
                    if at + i < len(track):
                        track[at + i] += v * level
                t += length + rng.uniform(0.02, 0.08)
            t += rng.uniform(0.8, 2.2)
    return normalise(seamless(lowpass(track, 7000.0), 0.4), peak=0.24)


def hush(rng):
    """Snow: the wind with the top taken off it, slow and close."""
    base = lowpass(noise(5.4, rng), 220.0, poles=3)
    gust = [0.8 + 0.35 * math.sin(2.0 * math.pi * 0.07 * i / RATE)
            + 0.15 * math.sin(2.0 * math.pi * 0.19 * i / RATE + 0.8)
            for i in range(len(base))]
    shaped = [b * g for b, g in zip(base, gust)]
    return normalise(seamless(shaped, 0.8), peak=0.26)


# --- the menus ----------------------------------------------------------------

def ui_move(_rng):
    return normalise(envelope(sine(0.05, 880.0), 0.001, 0.012, curve=6.0), peak=0.26)


def ui_confirm(_rng):
    return normalise(mix(envelope(sine(0.07, 880.0), 0.001, 0.016, curve=5.0),
                         after(0.045, envelope(sine(0.10, 1318.5), 0.001, 0.022,
                                               curve=5.0))), peak=0.34)


# --- the main menu (M14) --------------------------------------------------------
#
# docs/UI_FLOW.md §2.3: the menus are an even mashup, so their sounds are too.
# The airhorn, the hitmarker tick and the denied buzz are the MLG half; the music
# is both halves at once - a fanfare-and-lute loop and a wobble-bass loop on the
# same tempo and the same chords, played together with one of them silent, so the
# drop is a fade between two layers rather than a cut between two files.

BPM = 120.0
BEAT = 60.0 / BPM
BAR = 4 * BEAT
BARS = 16
LOOP = BARS * BAR

# B flat, so the loop is in the herald's key: the horn calls (HORN above) are
# harmonics of the same tube and land on the music rather than against it.
# Two bars a chord: B flat, A flat, E flat, F - the flat seventh is what makes it
# sound like a field and not a hymn.
CHORDS = [(58.27, (0, 4, 7)), (51.91, (0, 4, 7)), (77.78, (0, 4, 7)), (87.31, (0, 4, 7))] * 2


def semis(freq, n):
    return freq * (2.0 ** (n / 12.0))


def place(track, start, samples):
    """Add samples into a track at start seconds, wrapping past the loop's end,
    so the tail of the last note rings into the head of the first and the loop
    has no seam to hear."""
    n = len(track)
    i0 = int(start * RATE)
    for i, s in enumerate(samples):
        track[(i0 + i) % n] += s


def chord_at(bar):
    return CHORDS[(bar // 2) % len(CHORDS)]


def pluck(freq, seconds, rng, damp=0.996):
    """Karplus-Strong: a burst of noise round a delay line. The lute."""
    period = max(2, int(RATE / freq))
    line = [rng.uniform(-1.0, 1.0) for _ in range(period)]
    out = []
    for i in range(int(seconds * RATE)):
        a = line[i % period]
        b = line[(i + 1) % period]
        line[i % period] = damp * 0.5 * (a + b)
        out.append(a)
    return out


def saw(seconds, freq):
    n = int(seconds * RATE)
    return [2.0 * ((freq * i / RATE) % 1.0) - 1.0 for i in range(n)]


def square(seconds, freq, duty=0.5):
    n = int(seconds * RATE)
    return [1.0 if (freq * i / RATE) % 1.0 < duty else -1.0 for i in range(n)]


def music_medieval(rng):
    """The fanfare-and-lute half: a tabor, a lute picking the chord, a drone, and
    a horn tune in the harmonics of the herald's B flat."""
    track = [0.0] * int(LOOP * RATE)
    for bar in range(BARS):
        root, shape = chord_at(bar)
        t0 = bar * BAR
        # The tabor: a dull thump on one and three, a light tap on the and of four.
        for beat, level in ((0.0, 1.0), (2.0, 0.8), (3.5, 0.35)):
            hit = envelope(mix(sweep(0.18, 120.0, 70.0),
                               gain(lowpass(noise(0.12, rng), 900.0), 0.5)), 0.002, 0.05, curve=4.0)
            place(track, t0 + beat * BEAT, gain(hit, 0.32 * level))
        # The lute: eighth notes up and down the chord, two octaves up.
        pattern = (0, 1, 2, 1, 0, 2, 1, 2)
        for step, which in enumerate(pattern):
            f = semis(root * 4.0, shape[which])
            place(track, t0 + step * BEAT / 2.0,
                  gain(envelope(pluck(f, 0.6, rng), 0.002, 0.35, curve=2.0), 0.16))
        # The drone: root and fifth, a reedy saw kept low and dull.
        drone = mix(saw(BAR, root * 2.0), gain(saw(BAR, semis(root * 2.0, 7)), 0.6))
        place(track, t0, gain(lowpass(drone, 600.0, poles=2), 0.05))
    # The tune: four-bar phrases on the horn's harmonics, call and answer.
    call = [(0.0, 0.5, 3), (0.5, 0.5, 4), (1.0, 1.0, 5), (2.0, 0.5, 4), (2.5, 0.5, 5),
            (3.0, 1.5, 6), (5.0, 0.5, 5), (5.5, 0.5, 4), (6.0, 2.0, 3)]
    answer = [(0.0, 0.5, 4), (0.5, 0.5, 5), (1.0, 1.0, 6), (2.0, 1.0, 5), (3.0, 1.0, 4),
              (4.0, 0.5, 6), (4.5, 0.5, 5), (5.0, 1.0, 4), (6.0, 2.0, 4)]
    for phrase in range(BARS // 4):
        notes = call if phrase % 2 == 0 else answer
        for start, length, harmonic in notes:
            place(track, phrase * 4 * BAR + start * BEAT,
                  gain(brass(length * BEAT + 0.15, HORN * harmonic / 2.0, attack=0.03,
                             decay=length * BEAT * 0.8, bite=0.6), 0.10))
    return normalise(track, peak=0.70)


def wobble_lowpass(samples, rate_hz, low, high):
    """A lowpass whose cutoff swings between low and high rate_hz times a
    second: the wobble. One pole, so it is a growl and not a whistle."""
    out = []
    last = 0.0
    for i, s in enumerate(samples):
        lfo = 0.5 - 0.5 * math.cos(2.0 * math.pi * rate_hz * i / RATE)
        cutoff = low + (high - low) * lfo
        alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
        last += alpha * (s - last)
        out.append(last)
    return out


def music_wobble(rng):
    """The wobble-bass half: half-time drums, a sub that growls in eighths, and
    a square-wave stab on the chord. Same tempo, same chords, same length."""
    track = [0.0] * int(LOOP * RATE)
    for bar in range(BARS):
        root, shape = chord_at(bar)
        t0 = bar * BAR
        # Half time: the kick on one, the snare on three, hats in sixteenths.
        kick = envelope(sweep(0.35, 160.0, 42.0), 0.001, 0.12, curve=3.0)
        place(track, t0, gain(kick, 0.55))
        place(track, t0 + 2.5 * BEAT, gain(kick, 0.35))
        snare = envelope(mix(gain(highpass(noise(0.25, rng), 1200.0), 0.9),
                             gain(sweep(0.12, 240.0, 180.0), 0.5)), 0.001, 0.07, curve=3.0)
        place(track, t0 + 2.0 * BEAT, gain(snare, 0.42))
        for step in range(16):
            level = 0.10 if step % 2 == 0 else 0.06
            # A roll into the next bar on the last beat of every fourth one.
            hats = 2 if (bar % 4 == 3 and step >= 12) else 1
            for k in range(hats):
                hat = envelope(highpass(noise(0.03, rng), 6000.0), 0.0005, 0.012, curve=5.0)
                place(track, t0 + step * BEAT / 4.0 + k * BEAT / 8.0, gain(hat, level))
        # The sub: a saw an octave under the root, growling in eighth notes,
        # then a little bite of distortion so it reads on small speakers.
        bass = saw(BAR, root)
        rate = 4.0 if bar % 2 == 0 else 6.0
        bass = wobble_lowpass(bass, rate, 90.0, 1400.0)
        bass = [math.tanh(2.2 * b) for b in bass]
        place(track, t0, gain(bass, 0.30))
        # The stab: a short square chord on the and of two.
        stab = mix(*[square(0.16, semis(root * 8.0, n), 0.25) for n in shape])
        place(track, t0 + 1.5 * BEAT, gain(envelope(lowpass(stab, 2500.0), 0.002, 0.06, curve=4.0), 0.06))
    return normalise(track, peak=0.72)


def airhorn(_rng):
    """BWAAP BWAP BWAAAAP. Three blasts of a distorted brass stack that sags in
    pitch as the can runs out - the confirm for Ride, Host, Join and Ready."""
    def blast(seconds, droop):
        n = int(seconds * RATE)
        out = []
        phases = [0.0, 0.0, 0.0]
        for i in range(n):
            t = i / RATE
            sag = 1.0 - droop * (t / max(seconds, 1e-6))
            wob = 1.0 + 0.012 * math.sin(2.0 * math.pi * 7.0 * t)
            s = 0.0
            for k, f in enumerate((466.16, 587.33, 698.46)):
                phases[k] += 2.0 * math.pi * f * sag * wob / RATE
                s += math.sin(phases[k]) + 0.5 * math.sin(2.0 * phases[k]) + 0.33 * math.sin(3.0 * phases[k])
            out.append(math.tanh(1.6 * s))
        return envelope(out, 0.01, seconds * 0.9, curve=0.6)
    return normalise(mix(blast(0.17, 0.02), after(0.22, blast(0.11, 0.02)),
                         after(0.38, blast(0.62, 0.05))), peak=0.62)


def ui_tick(_rng):
    """The select: a hitmarker's tick, drier and shorter than the one in a match."""
    tick = envelope(sine(0.04, 2960.0), 0.0003, 0.008, curve=7.0)
    click = envelope(highpass(noise(0.01, random.Random(7)), 3000.0), 0.0002, 0.003, curve=6.0)
    return normalise(mix(tick, gain(click, 0.5)), peak=0.34)


def denied(_rng):
    """Nuh-uh: two low square buzzes, the second lower. A locked tile."""
    one = envelope(lowpass(square(0.12, 140.0), 1800.0), 0.003, 0.10, curve=1.0)
    two = after(0.16, envelope(lowpass(square(0.20, 104.0), 1800.0), 0.003, 0.18, curve=1.0))
    return normalise(mix(one, two), peak=0.40)


def intro_slam(rng):
    """The emblem landing: a sub drop, a crash of noise, and an anvil ring."""
    sub = envelope(sweep(1.1, 95.0, 28.0), 0.002, 0.45, curve=2.5)
    crash = envelope(lowpass(noise(1.2, rng), 5000.0), 0.001, 0.30, curve=3.0)
    ring = envelope(mix(sine(1.0, 1245.0), gain(sine(1.0, 2490.0 * 1.007), 0.5),
                        gain(sine(1.0, 3735.0 * 1.013), 0.25)), 0.001, 0.35, curve=2.5)
    return normalise(mix(gain(sub, 1.0), gain(crash, 0.45), gain(ring, 0.18)), peak=0.82)


def sparkle(_rng):
    """Bells up an arpeggio, glittering: the wordmark arriving, a tile focused."""
    notes = (2093.0, 2637.0, 3136.0, 4186.0)
    parts = [after(0.045 * k, envelope(mix(sine(0.35, f), gain(sine(0.35, f * 2.01), 0.3)),
                                       0.001, 0.12, curve=3.0)) for k, f in enumerate(notes)]
    return normalise(mix(*parts), peak=0.30)


SOUNDS = {
    "rifle_near": rifle_near, "rifle_far": rifle_far, "bolt": bolt,
    "chamber": chamber, "dry": dry,
    "hit_body": hit_body, "hit_horse": hit_horse, "hit_plate": hit_plate,
    "hit_ground": hit_ground, "hit_wood": hit_wood,
    "hit_stone": hit_stone, "marker": marker,
    "hoof": hoof, "snort": snort,
    "horn_short": horn_short, "horn_double": horn_double, "horn_low": horn_low,
    "fanfare": fanfare, "sting_kill": sting_kill, "sting_down": sting_down,
    "wind": wind, "crowd": crowd,
    "crowd_cheer": crowd_cheer, "crowd_gasp": crowd_gasp, "crowd_groan": crowd_groan,
    "crowd_roar": crowd_roar,
    "rain": rain, "storm": storm, "thunder_clap": thunder_clap, "thunder_roll": thunder_roll,
    "crickets": crickets, "owl": owl, "torch": torch, "birds": birds, "hush": hush,
    "ui_move": ui_move, "ui_confirm": ui_confirm,
    "music_medieval": music_medieval, "music_wobble": music_wobble,
    "airhorn": airhorn, "ui_tick": ui_tick, "denied": denied,
    "intro_slam": intro_slam, "sparkle": sparkle,
}


def main(argv):
    global OUT
    args = []
    for arg in argv[1:]:
        if arg.startswith("--out="):
            OUT = arg.split("=", 1)[1]
        else:
            args.append(arg)
    wanted = args or sorted(SOUNDS)
    unknown = [name for name in wanted if name not in SOUNDS]
    if unknown:
        print("unknown: %s" % ", ".join(unknown))
        print("known:   %s" % ", ".join(sorted(SOUNDS)))
        return 1
    print("writing %d sound(s) at %d Hz into %s" % (
        len(wanted), RATE, os.path.normpath(OUT)))
    for name in wanted:
        # Seeded per sound by name, so re-running this writes the same bytes
        # and a regenerated file is not a diff. crc32 rather than hash(): the
        # built-in one is salted per process, which would have made every run
        # of this script a different set of files.
        rng = random.Random(0xC0FFEE ^ zlib.crc32(name.encode("utf-8")))
        write(name, SOUNDS[name](rng))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
