#!/usr/bin/env python3
"""Rewrites tests/unit_times.txt, which tests/run.sh balances its slices with.

Usage: tests/unit_times.py JUNIT.xml...
The files are what tests/run.sh writes with -gjunit_xml_file=. Give those of every slice, and
of several runs if you have them: a script's time is then its median over the runs.
"""
import collections
import pathlib
import statistics
import sys
import xml.etree.ElementTree as ET

SHORTEST = 1.5  # Seconds. Anything quicker counts as 1 (tests/run.sh) and is left out.

times = collections.defaultdict(list)
for path in sys.argv[1:]:
    took = collections.Counter()  # A script is always whole in one file.
    for case in ET.parse(path).iter("testcase"):
        took[case.get("classname").rsplit("/", 1)[-1]] += float(case.get("time"))
    for script, seconds in took.items():
        times[script].append(seconds)
if not times:
    sys.exit(__doc__)

lines = ["# Seconds each slow test script takes, written by tests/unit_times.py. Only weights for",
         "# dealing scripts to slices (tests/run.sh): a script missing here still runs."]
for script, took in sorted(times.items()):
    if statistics.median(took) >= SHORTEST:
        lines.append(f"{round(statistics.median(took))} {script}")
pathlib.Path(__file__).with_name("unit_times.txt").write_text("\n".join(lines) + "\n")
