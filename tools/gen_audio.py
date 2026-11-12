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


# --- the menus ----------------------------------------------------------------

def ui_move(_rng):
    return normalise(envelope(sine(0.05, 880.0), 0.001, 0.012, curve=6.0), peak=0.26)


def ui_confirm(_rng):
    return normalise(mix(envelope(sine(0.07, 880.0), 0.001, 0.016, curve=5.0),
                         after(0.045, envelope(sine(0.10, 1318.5), 0.001, 0.022,
                                               curve=5.0))), peak=0.34)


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
    "ui_move": ui_move, "ui_confirm": ui_confirm,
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
