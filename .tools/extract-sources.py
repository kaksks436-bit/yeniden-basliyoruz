#!/usr/bin/env python3
"""Extract every `sources.NAME = [====[ ... ]====]` body out of a loader file.

usage: extract-sources.py <loader-file> <output-dir>
"""
import io
import os
import re
import sys

OPEN = re.compile(r"^sources\.([A-Za-z_][A-Za-z_0-9]*) = \[====\[$", re.M)
CLOSE = "\n]====]\n"


def main():
    path, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    text = io.open(path, encoding="utf-8").read()
    pos = 0
    found = []
    while True:
        match = OPEN.search(text, pos)
        if not match:
            break
        name = match.group(1)
        start = match.end()
        end = text.find(CLOSE, start)
        if end < 0:
            raise SystemExit("unterminated module: " + name)
        body = text[start:end]
        io.open(os.path.join(outdir, name + ".luau"), "w", encoding="utf-8").write(body)
        found.append((name, len(body), body.count("\n") + 1))
        pos = end + len(CLOSE)
    for name, size, lines in found:
        print("%-14s %8d bytes %6d lines" % (name, size, lines))


if __name__ == "__main__":
    main()
