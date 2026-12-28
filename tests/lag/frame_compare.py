#!/usr/bin/env python3
"""Compares where clients draw other ships and their shots relative to Babylon 5
with where the server has them, from --frame-log output (boot/frame_probe.gd).

    python3 tests/lag/frame_compare.py SERVER_LOG CLIENT_LOG...

A client draws other ships at server tick `at` (Galaxy.shown_tick), shifted so
that they sit at their offset from their body as the body is shown now
(FrameShift). So a drawn ship's offset from the drawn Babylon 5 should equal the
server's offset at tick `at`; the difference is the drawing error. Server offsets
between ticks are interpolated linearly. Shots: the server's shot is a straight
line from its origin, so its offset at `at` is computed exactly.

Prints, per client and per ship (and for shots), how many frames were compared
and the error's median, 95th percentile and maximum in metres, split by distance
from B5 (inside its 300 km frame or not), the client's own predicted ship (against
the server's at `shown`, the tick it stands for; its worst second by second), and the frames around a change of the
drawn body (FrameShift's 1 s blend). Each error is measured from the body the
client drew it with: B5, or one FrameShift holds still (zone frame).
"""
import math
import re
import sys
from collections import defaultdict

ANSI = re.compile(r"\x1b\[[0-9;]*m")
TICK_SECONDS = 1.0 / 60.0
FRAME_M = 300_000.0


def lines(path):
    with open(path, errors="replace") as f:
        for line in f:
            line = ANSI.sub("", line)
            i = line.find("FRAMELOG ")
            if i >= 0:
                yield line[i + 9:].split()


def vec(parts):
    return tuple(float(p) for p in parts)


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def length(v):
    return math.sqrt(v[0] ** 2 + v[1] ** 2 + v[2] ** 2)


def lerp_series(series, at):
    """series: dict tick -> vector. Linear between the ticks either side of at."""
    lo = math.floor(at)
    hi = lo + 1
    if lo not in series or hi not in series:
        return series.get(at) if at == lo else None
    u = at - lo
    a, b = series[lo], series[hi]
    return tuple(a[i] + (b[i] - a[i]) * u for i in range(3))


def read_server(path):
    b5 = {}
    ships = defaultdict(dict)  # id -> tick -> offset
    names = {}
    shots = {}  # (shooter, fire_tick, gun) -> (origin, velocity)
    for p in lines(path):
        if p[0] != "S":
            continue
        tick = int(p[1])
        if p[2] == "B5":
            b5[tick] = vec(p[3:6])
        elif p[2] == "SHIP":
            ships[int(p[3])][tick] = vec(p[5:8])
            names[int(p[3])] = p[4]
        elif p[2] == "SHOT":
            shots[(int(p[3]), int(p[4]), int(p[5]))] = (vec(p[6:9]), vec(p[9:12]))
    return b5, ships, names, shots


def drawing_error(b5, body, drawn, truth, at, shown):
    """How far from the server's position a client drew something, measured
    from the body it was drawn relative to: Babylon 5 (offsets from it, the
    server's at `at`, the drawn one from B5 as shown), else a body FrameShift
    holds still (Epsilon III, the star) or none yet ("-", not shifted):
    positions in the zone frame. None when
    the server's numbers don't cover `at` or `shown`."""
    if truth is None:
        return None
    if body == "babylon_5":
        return length(sub(drawn, truth))
    then, now = lerp_series(b5, at), lerp_series(b5, shown)
    if then is None or now is None:
        return None
    return length(sub(sub(drawn, sub(then, now)), truth))


def stats(errors):
    if not errors:
        return "none"
    e = sorted(errors)
    pick = lambda q: e[min(len(e) - 1, int(q * len(e)))]
    return "n=%6d  median %8.3f  p95 %8.3f  max %9.3f m" % (len(e), pick(0.5), pick(0.95), e[-1])


def compare(server, client_path):
    b5, ships, names, shots = server
    by_ship = defaultdict(lambda: defaultdict(list))  # name -> bucket -> errors
    shot_errors = defaultdict(list)
    body_errors = []
    last_body = {}
    changes = defaultdict(list)  # ship id -> at of each change of drawn body
    rows = []
    own_errors = {}  # name -> [(shown, error)]
    for p in lines(client_path):
        if p[0] != "C":
            continue
        at, shown, kind = float(p[1]), float(p[2]), p[3]
        if kind == "B5":
            body_errors.append(float(p[4]))
        elif kind == "SHIP":
            sid, body, drawn = int(p[4]), p[6], vec(p[7:10])
            if last_body.get(sid, body) != body:
                changes[sid].append(at)
            last_body[sid] = body
            rows.append((sid, at, shown, body, drawn))
        elif kind == "OWN":
            truth = lerp_series(ships.get(int(p[4]), {}), shown)
            if truth is not None:
                own_errors.setdefault(p[5], []).append((shown, length(sub(vec(p[6:9]), truth))))
        elif kind == "SHOT":
            key = (int(p[4]), int(p[5]), int(p[6]))
            if key not in shots:
                continue
            origin, velocity = shots[key]
            body_at = lerp_series(b5, at)
            if body_at is None:
                continue
            t = (at - key[1]) * TICK_SECONDS
            truth = sub(tuple(origin[i] + velocity[i] * t for i in range(3)), body_at)
            error = drawing_error(b5, p[7], vec(p[8:11]), truth, at, shown)
            if error is not None:
                shot_errors["%s B5 (with %s)" % ("near" if length(truth) < FRAME_M else "far from", p[7])].append(error)
    for sid, at, shown, body, drawn in rows:
        truth = lerp_series(ships.get(sid, {}), at)
        error = drawing_error(b5, body, drawn, truth, at, shown)
        if error is None:
            continue
        name = names.get(sid, str(sid))
        bucket = "%s 300 km, with %s" % ("inside" if length(truth) < FRAME_M else "outside", body)
        if any(0 <= at - c <= 90 for c in changes[sid]):
            bucket = "1.5 s after body change"
        by_ship[name][bucket].append(error)
        by_ship[name]["max distance from B5 (km)"].append(length(truth) / 1000.0)
    print("Client %s" % client_path)
    own = sorted(names[i] for i in ships if names[i] not in by_ship)
    print("  Not drawn from snapshots here (its own ship, or never seen): %s" % ", ".join(own))
    print("  B5 node vs Ephemeris at rails_tick: %s" % stats(body_errors))
    for name, errors in sorted(own_errors.items()):
        print("  Own ship %s, relative to B5: %s" % (name, stats([e for _, e in errors])))
        seconds = defaultdict(float)
        for shown, e in errors:
            seconds[int(shown // 60)] = max(seconds[int(shown // 60)], e)
        bad = ["%d: %.0f m" % (s * 60, e) for s, e in sorted(seconds.items()) if e > 20.0]
        print("    Over 20 m, by server tick (worst in that second): %s" % (", ".join(bad) or "never"))
    for name, buckets in sorted(by_ship.items()):
        far = buckets.pop("max distance from B5 (km)", [])
        print("  Ship %s (up to %.1f km from B5):" % (name, max(far) if far else 0.0))
        for bucket, errors in sorted(buckets.items()):
            print("    %-38s %s" % (bucket, stats(errors)))
    for sid, ats in changes.items():
        print("  Ship %s changed drawn body at server ticks %s" % (
            names.get(sid, sid), ", ".join("%.0f" % a for a in ats)))
    for bucket, errors in sorted(shot_errors.items()):
        print("  Shots %-28s %s" % (bucket, stats(errors)))


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    server = read_server(sys.argv[1])
    print("Server: %d ticks of B5, %d ships, %d shots" % (len(server[0]), len(server[1]), len(server[3])))
    for path in sys.argv[2:]:
        compare(server, path)


if __name__ == "__main__":
    main()
