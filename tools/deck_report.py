#!/usr/bin/env python3
"""The table tools/deck_check.sh prints, from the logs it pulled off the Deck (v0.18.1).

    python3 tools/deck_report.py OUT [--record docs/perf/deck.tsv] [--history docs/perf/deck.tsv]
                                     [--version V] [--commit C]

OUT holds env.txt and one folder per pass (pass1, pass2 ...), each with <arm>.log (the game's
output, PERF lines and all), <arm>.csv (tools/deck/telemetry.sh) and arms.txt (arm.sh's verdicts).
A number in the table is the median over the passes; the frame mean's spread across them is
printed beside it, because a difference smaller than the spread is not a difference.

Two tables: the frame (what the 60 Hz budget is about) and the machine (what it costs the Deck).
GPU ms is the whole frame's GPU time - the window's own pass plus every view's - which is the
figure that has to fit in 16.67 ms; "view" is the most expensive single view.

Battery life is an estimate and is labelled as one: the battery's capacity over the APU's power
plus REST_W for the screen, memory, storage and radios, which the APU sensor does not see. It is
given only for the shipped arms, whose frames are paced as a player's are; an uncapped arm's
power is what full tilt costs. With
--record the rows are appended to the history, and "vs last" compares each arm with the newest
row recorded for it from another commit.
"""
import argparse
import csv
import datetime
import glob
import os
import statistics
import sys

BUDGET_MS = 1000.0 / 60.0
# Watts the APU sensor does not see: screen at a middling brightness, LPDDR5, NVMe, Wi-Fi, fan.
REST_W = 4.0
# Rated capacities, for a Deck whose fuel gauge reports nothing.
RATED_WH = {"Jupiter": 40.0, "Galileo": 50.0}

FIELDS = [
    "date", "version", "commit", "model", "steamos", "mesa", "arm", "passes",
    "frame_mean_ms", "frame_mean_min", "frame_mean_max", "frame_p99_ms", "under_60hz_pct",
    "dropped_pct", "hitches", "gpu_ms", "view_gpu_ms", "cpu_ms", "draw_calls", "primitives",
    "load_ms", "world_compute_ms", "apu_w", "gpu_busy_pct", "gpu_mhz", "cpu_mhz",
    "cpu_busy_pct", "gpu_c_max", "cpu_c_max", "fan_rpm", "battery_h_est", "pacing",
    "vsync", "quality", "world", "resolution", "scale", "cap_end",
]


def perf_lines(path):
    """Every key=value on the PERF lines of a log."""
    out = {}
    with open(path, errors="replace") as f:
        for line in f:
            if not line.startswith("PERF "):
                continue
            for token in line[5:].split():
                if "=" in token:
                    key, value = token.split("=", 1)
                    out.setdefault(key, value)
    return out


def num(d, key):
    try:
        return float(d[key])
    except (KeyError, ValueError):
        return None


def telemetry(path):
    """Means over the samples, and the peaks of the temperatures."""
    if not os.path.exists(path):
        return {}
    cols = {}
    with open(path) as f:
        for row in csv.DictReader(f):
            for key, value in row.items():
                try:
                    cols.setdefault(key, []).append(float(value))
                except (TypeError, ValueError):
                    pass
    out = {}
    for key, name in [("apu_w", "apu_w"), ("gpu_busy", "gpu_busy_pct"), ("gpu_mhz", "gpu_mhz"),
                      ("cpu_mhz", "cpu_mhz"), ("cpu_busy", "cpu_busy_pct"), ("fan_rpm", "fan_rpm")]:
        if cols.get(key):
            out[name] = statistics.fmean(cols[key])
    for key, name in [("gpu_c", "gpu_c_max"), ("cpu_c", "cpu_c_max")]:
        if cols.get(key):
            out[name] = max(cols[key])
    return out


def one_run(log, csv_path, verdict):
    p = perf_lines(log)
    run = {k: num(p, k) for k in ["frame_mean_ms", "frame_p99_ms", "under_60hz_pct",
                                  "dropped_pct", "hitches", "draw_calls", "primitives",
                                  "load_ms", "world_compute_ms"]}
    views = [num(p, k) for k in p if k.startswith("view") and k.endswith("_gpu_ms")
             and "_p95" not in k]
    views = [v for v in views if v is not None]
    cpus = [num(p, k) for k in p if k.endswith("_cpu_ms")]
    window = num(p, "window_gpu_ms") or 0.0
    run["gpu_ms"] = window + sum(views)
    run["view_gpu_ms"] = max(views) if views else window
    run["cpu_ms"] = sum(c for c in cpus if c is not None)
    run.update(telemetry(csv_path))
    for key in ["pacing", "vsync", "quality", "world", "resolution", "scale", "version"]:
        run[key] = p.get(key, "")
    run["cap_end"] = ""
    for token in verdict.split():
        if token.startswith("cap_end="):
            run["cap_end"] = token.split("=", 1)[1]
    return run


def median(values):
    values = [v for v in values if isinstance(v, (int, float))]
    return statistics.median(values) if values else None


def fmt(v, digits=1):
    if v is None:
        return "-"
    return f"{v:.{digits}f}"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out")
    ap.add_argument("--record")
    ap.add_argument("--history")
    ap.add_argument("--version", default="")
    ap.add_argument("--commit", default="")
    a = ap.parse_args()

    env = {}
    env_path = os.path.join(a.out, "env.txt")
    if os.path.exists(env_path):
        for line in open(env_path):
            if "=" in line:
                k, v = line.rstrip("\n").split("=", 1)
                env[k] = v
    model = env.get("model", "")
    try:
        battery_wh = float(env.get("battery_wh") or "nan")
    except ValueError:
        battery_wh = float("nan")
    rated = battery_wh != battery_wh or battery_wh <= 0
    if rated:
        battery_wh = RATED_WH.get(model, 40.0)

    passes = sorted(d for d in glob.glob(os.path.join(a.out, "pass*")) if os.path.isdir(d))
    if not passes:
        print("deck report: no passes in", a.out, file=sys.stderr)
        return 1
    arms, verdicts = [], {}
    for d in passes:
        path = os.path.join(d, "arms.txt")
        if not os.path.exists(path):
            continue
        for line in open(path):
            parts = line.split()
            if len(parts) >= 3 and parts[0] == "ARM":
                if parts[1] not in arms:
                    arms.append(parts[1])
                verdicts[(d, parts[1])] = line.strip()

    rows, problems = [], []
    for arm in arms:
        runs = []
        for d in passes:
            verdict = verdicts.get((d, arm), "")
            log = os.path.join(d, arm + ".log")
            if " ok " not in verdict + " " or not os.path.exists(log):
                problems.append(f"{arm} ({os.path.basename(d)}): {verdict or 'no verdict'}")
                continue
            runs.append(one_run(log, os.path.join(d, arm + ".csv"), verdict))
        if not runs:
            continue
        row = {"arm": arm, "passes": len(runs)}
        for key in runs[0]:
            values = [r.get(key) for r in runs]
            row[key] = median(values) if any(isinstance(v, float) for v in values) else values[0]
        means = [r["frame_mean_ms"] for r in runs if r.get("frame_mean_ms") is not None]
        row["frame_mean_min"] = min(means) if means else None
        row["frame_mean_max"] = max(means) if means else None
        # Only where the frame is paced as a player's is: an uncapped arm draws as many frames as
        # it can, and its power says what full tilt costs, not how long a charge lasts.
        if row.get("apu_w") and row.get("pacing") == "shipped":
            row["battery_h_est"] = battery_wh / (row["apu_w"] + REST_W)
        # A headroom arm that reads one refresh interval with the GPU well inside it was capped.
        if row.get("pacing") == "uncapped" and row.get("frame_mean_ms") and row.get("gpu_ms") \
                and abs(row["frame_mean_ms"] - BUDGET_MS) < 0.3 and row["gpu_ms"] < BUDGET_MS * 0.75:
            problems.append(f"{arm}: reads {row['frame_mean_ms']:.2f} ms with {row['gpu_ms']:.2f} ms "
                            "of GPU - the screen paced it (the gamescope WSI bypass in "
                            "tools/deck/arm.sh, or the frame limit, did not take)")
        if row.get("pacing") == "uncapped" and row.get("vsync") == "on":
            problems.append(f"{arm}: vsync was on - this machine offered neither no-vsync nor "
                            "mailbox, so the frame was paced by the screen")
        if row.get("pacing") == "uncapped" and row.get("cap_end") not in ("", "0"):
            problems.append(f"{arm}: gamescope's frame limit was {row['cap_end']} by the end, not 0")
        rows.append(row)

    history = {}
    if a.history and os.path.exists(a.history):
        with open(a.history) as f:
            for h in csv.DictReader(f, delimiter="\t"):
                if h.get("commit") != a.commit:
                    history[h["arm"]] = h  # later rows win: the newest per arm

    def vs(row, key):
        h = history.get(row["arm"])
        if not h or row.get(key) is None:
            return ""
        try:
            return f"{row[key] - float(h[key]):+.2f}"
        except (KeyError, ValueError):
            return ""

    print(f"== the frame · {model} · SteamOS {env.get('steamos', '?')} · RADV {env.get('mesa', '?')}"
          f" · {rows[0].get('resolution', '')} · {len(passes)} pass(es), medians")
    head = (f"   {'arm':<25} {'mean':>6} {'spread':>11} {'p99':>6} {'<=16.7':>6} {'drop%':>5} "
            f"{'GPU':>6} {'view':>6} {'CPU':>5} {'calls':>5} {'prims':>6} {'load':>5}  vs last")
    print(head)
    for r in rows:
        spread = f"{fmt(r['frame_mean_min'], 2)}-{fmt(r['frame_mean_max'], 2)}" if r["passes"] > 1 else ""
        prims = f"{r['primitives'] / 1000:.0f}k" if r.get("primitives") else "-"
        load = f"{r['load_ms'] / 1000:.1f}s" if r.get("load_ms") else "-"
        last = " ".join(x for x in [vs(r, "frame_mean_ms"), vs(r, "gpu_ms")] if x)
        print(f"   {r['arm']:<25} {fmt(r['frame_mean_ms'], 2):>6} {spread:>11} "
              f"{fmt(r['frame_p99_ms'], 1):>6} {fmt(r['under_60hz_pct']):>6} "
              f"{fmt(r['dropped_pct']):>5} {fmt(r['gpu_ms'], 2):>6} {fmt(r['view_gpu_ms'], 2):>6} "
              f"{fmt(r['cpu_ms'], 2):>5} {fmt(r['draw_calls'], 0):>5} {prims:>6} {load:>5}  {last}")
    print("   ms throughout; <=16.7 is the share of frames inside 60 Hz, drop% the share over 25 ms;"
          " GPU is the whole frame, view the dearest view")

    print()
    print(f"== the machine · battery {battery_wh:.0f} Wh"
          f"{' (rated: the fuel gauge reports nothing)' if rated else ''} · hours on the shipped arms"
          f" only, adding {REST_W:.0f} W for the screen and the rest")
    print(f"   {'arm':<25} {'APU W':>6} {'GPU%':>5} {'GPU MHz':>7} {'CPU%':>5} {'CPU MHz':>7} "
          f"{'GPU C':>6} {'CPU C':>6} {'fan':>5} {'hours':>6}")
    for r in rows:
        print(f"   {r['arm']:<25} {fmt(r.get('apu_w')):>6} {fmt(r.get('gpu_busy_pct'), 0):>5} "
              f"{fmt(r.get('gpu_mhz'), 0):>7} {fmt(r.get('cpu_busy_pct'), 0):>5} "
              f"{fmt(r.get('cpu_mhz'), 0):>7} {fmt(r.get('gpu_c_max'), 0):>6} "
              f"{fmt(r.get('cpu_c_max'), 0):>6} {fmt(r.get('fan_rpm'), 0):>5} "
              f"{fmt(r.get('battery_h_est')):>6}")

    if a.record:
        os.makedirs(os.path.dirname(a.record) or ".", exist_ok=True)
        new = not os.path.exists(a.record)
        with open(a.record, "a", newline="") as f:
            w = csv.DictWriter(f, FIELDS, delimiter="\t", extrasaction="ignore")
            if new:
                w.writeheader()
            for r in rows:
                out = {"date": datetime.date.today().isoformat(), "version": a.version,
                       "commit": a.commit, "model": model, "steamos": env.get("steamos", ""),
                       "mesa": env.get("mesa", "")}
                for key in FIELDS:
                    if key in out:
                        continue
                    v = r.get(key)
                    out[key] = f"{v:.2f}" if isinstance(v, float) else ("" if v is None else v)
                w.writerow(out)
        print(f"\n   recorded {len(rows)} arm(s) in {a.record}")

    if problems:
        print("\n== problems")
        for p in problems:
            print("   " + p)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
