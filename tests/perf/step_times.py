#!/usr/bin/env python3
"""ms a step from the files tests/perf/step_ref.gd writes with TIMES=<file> (run it several times into
the same file). The game is deterministic: a given step does the same work in every run, so each step
is taken from its quickest run, which leaves out most of what else the PC was doing.
  python3 tests/perf/step_times.py now.txt            one version
  python3 tests/perf/step_times.py before.txt now.txt two versions side by side
"""
import sys


def load(path):
    runs = {}
    for line in open(path):
        p = line.split()
        if len(p) > 3 and p[0] == "T":
            runs.setdefault((p[1], p[2]), []).append([int(v) for v in p[3:]])
    out = {}
    for key, rs in runs.items():
        n = min(len(r) for r in rs)
        out[key] = (sum(min(r[i] for r in rs) for i in range(n)) / 1000.0 / n, len(rs), n)
    return out


def main():
    files = sys.argv[1:]
    if not files:
        sys.exit(__doc__)
    data = [load(f) for f in files]
    for key in sorted(data[0]):
        cells = []
        for d in data:
            cells.append("%8.2f ms (%d runs, %d steps)" % d[key] if key in d else "       -")
        line = "%-8s %-5s %s" % (key[0], key[1], "   ".join(cells))
        if len(data) == 2 and key in data[1] and data[0][key][0] > 0:
            line += "   %+.1f%%" % ((data[1][key][0] / data[0][key][0] - 1) * 100)
        print(line)


if __name__ == "__main__":
    main()
