#!/usr/bin/env python3
"""OpenSkill's reference, for the service's ratings (M26).

Runs openskill.py itself (6.2.0, Plackett-Luce, defaults) from its own venv in .tools/openskill-ref,
made by tools/setup_cloud.sh. The service's C# (service/src/Qsj.Service/Ratings/OpenSkill.cs) is
checked against it two ways:

  --vectors            print test vectors as JSON: the unit tests hold a copy
                       (service/tests/Qsj.Service.Tests/openskill_vectors.json)
  --replay FILE        FILE is JSON: {"matches": [{"winner": [ids], "loser": [ids], "spared": [ids]}, ...]}
                       in the order they were rated, from fresh ratings; each match's ladder is its
                       own, so a 1v1 and a 2v2 replay go in separate files. "spared" (M28) are a
                       ranked 2v2's stayers beside a leaver: rated as a team, their own rating kept.
                       Prints {id: {mu, sigma}} for tools/queue_check.sh and team_queue_check.sh.
  --pool               the simulated pool the ladder's steps were chosen from (Ratings/Ladder.cs)

  .tools/openskill-ref/bin/python -I tools/openskill_ref.py --vectors
"""
import json
import math
import random
import statistics
import sys

from openskill.models import PlackettLuce

MODEL = PlackettLuce()


def rate(teams, ranks):
    out = MODEL.rate([[MODEL.rating(mu=m, sigma=s) for (m, s) in team] for team in teams], ranks=ranks)
    return [[[p.mu, p.sigma] for p in team] for team in out]


def vectors():
    cases = []
    fresh = (25.0, 25.0 / 3.0)
    cases.append({"teams": [[fresh], [fresh]], "ranks": [0, 1]})
    cases.append({"teams": [[(30.0, 3.0)], [(20.0, 6.0)]], "ranks": [1, 0]})
    cases.append({"teams": [[(41.2, 1.9)], [(12.5, 2.2)]], "ranks": [0, 1]})
    cases.append({"teams": [[(41.2, 1.9)], [(12.5, 2.2)]], "ranks": [1, 0]})
    cases.append({"teams": [[(25.0, 8.0), (28.0, 4.0)], [(22.0, 5.0), (31.0, 2.5)]], "ranks": [1, 0]})
    cases.append({"teams": [[fresh], [(27.0, 6.0)], [(19.0, 3.0)]], "ranks": [2, 0, 1]})
    rng = random.Random(26)
    for _ in range(8):
        a = (rng.uniform(5, 45), rng.uniform(0.8, 8.3))
        b = (rng.uniform(5, 45), rng.uniform(0.8, 8.3))
        cases.append({"teams": [[a], [b]], "ranks": rng.choice([[0, 1], [1, 0]])})
    # 2v2 (M28): teams of two, fresh and settled, close and far apart.
    cases.append({"teams": [[fresh, fresh], [fresh, fresh]], "ranks": [0, 1]})
    rng2 = random.Random(28)
    for _ in range(6):
        team = lambda: [(rng2.uniform(5, 45), rng2.uniform(0.8, 8.3)) for _ in range(2)]
        cases.append({"teams": [team(), team()], "ranks": rng2.choice([[0, 1], [1, 0]])})
    for c in cases:
        c["teams"] = [[list(p) for p in t] for t in c["teams"]]
        c["expected"] = rate(c["teams"], c["ranks"])
    # A run of ten from fresh, one player winning seven: the placements' shape.
    run = {"run": [], "a": [25.0, 25.0 / 3.0], "b": [25.0, 25.0 / 3.0]}
    a, b = MODEL.rating(), MODEL.rating()
    for i in range(10):
        a_won = i % 10 not in (2, 5, 8)
        [[a2], [b2]] = MODEL.rate([[a], [b]], ranks=[0, 1] if a_won else [1, 0])
        a, b = a2, b2
        run["run"].append({"a_won": a_won, "a": [a.mu, a.sigma], "b": [b.mu, b.sigma]})
    return {"openskill": "6.2.0", "model": "PlackettLuce", "cases": cases, "run": run}


def replay(path):
    with open(path) as f:
        data = json.load(f)
    ratings = {}
    for m in data["matches"]:
        teams = [m["winner"], m["loser"]]
        for side in teams:
            for pid in side:
                ratings.setdefault(pid, MODEL.rating())
        out = MODEL.rate([[ratings[p] for p in t] for t in teams], ranks=[0, 1])
        spared = set(m.get("spared", []))
        for t, team in zip(teams, out):
            for pid, r in zip(t, team):
                if pid not in spared:
                    ratings[pid] = r
    return {pid: {"mu": r.mu, "sigma": r.sigma} for pid, r in ratings.items()}


def pool():
    """A pool of 200 with logistic true skills, paired at random for five placements and then by
    mu with noise: the ordinal's percentiles after 5, 10, 20 and 60 matches."""
    rng = random.Random(7)
    n = 200
    true = [rng.gauss(0, 1) for _ in range(n)]
    r = [MODEL.rating() for _ in range(n)]
    for rnd in range(60):
        idx = list(range(n))
        rng.shuffle(idx)
        if rnd >= 5:
            idx.sort(key=lambda i: r[i].mu + rng.gauss(0, 1.5))
        for k in range(0, n, 2):
            a, b = idx[k], idx[k + 1]
            p = 1 / (1 + math.exp(-(true[a] - true[b]) * 1.15))
            w, l = (a, b) if rng.random() < p else (b, a)
            [[rw], [rl]] = MODEL.rate([[r[w]], [r[l]]])
            r[w], r[l] = rw, rl
        if rnd in (4, 9, 19, 59):
            o = sorted(x.ordinal() for x in r)
            q = lambda p: o[int(p * (n - 1))]
            print(f"after {rnd + 1:2d}: sigma median {statistics.median(x.sigma for x in r):.2f}; "
                  f"ordinal at 2/10/25/50/75/90/97%: " + " ".join(f"{q(p):.1f}" for p in (.02, .1, .25, .5, .75, .9, .97)))


if __name__ == "__main__":
    if "--vectors" in sys.argv:
        print(json.dumps(vectors(), indent=1))
    elif "--replay" in sys.argv:
        print(json.dumps(replay(sys.argv[sys.argv.index("--replay") + 1])))
    elif "--pool" in sys.argv:
        pool()
    else:
        print(__doc__)
        sys.exit(2)
