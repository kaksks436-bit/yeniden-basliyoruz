#!/usr/bin/env python3
"""Post-build gate: compile the generated file AND every module embedded in it with
the real Luau compiler (luau-web), so a patch can never ship a broken chunk.

Skips quietly when node / luau-web are unavailable (npm install in .tools).
"""
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile

# a module's source may begin on the same line as its assignment, so the anchor is
# deliberately not anchored to end-of-line
OPEN = re.compile(r"^sources\.([A-Za-z_][A-Za-z_0-9]*) = \[====\[", re.M)
CLOSE = "\n]====]\n"


def extract(path, outdir):
    text = io.open(path, encoding="utf-8").read()
    names = []
    pos = 0
    while True:
        match = OPEN.search(text, pos)
        if not match:
            break
        name = match.group(1)
        start = match.end()
        end = text.find(CLOSE, start)
        if end < 0:
            raise SystemExit("build check: unterminated module " + name)
        io.open(os.path.join(outdir, name + ".luau"), "w", encoding="utf-8").write(text[start:end])
        names.append(name)
        pos = end + len(CLOSE)
    return names


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "ana-script.lua")
    checker = os.path.join(root, ".tools", "luau-check.mjs")
    if not os.path.isfile(checker):
        print("build check: skipped (no .tools/luau-check.mjs)")
        return 0
    workdir = tempfile.mkdtemp(prefix="valkyrie-check-")
    try:
        names = extract(target, workdir)
        argv = ["node", checker, target, os.path.basename(target)]
        for name in names:
            argv += [os.path.join(workdir, name + ".luau"), name]
        proc = subprocess.run(argv, capture_output=True, text=True, timeout=600)
        print((proc.stdout or "").rstrip())
        if proc.stderr:
            print(proc.stderr.rstrip()[:400])
        if proc.returncode != 0:
            raise SystemExit("build check FAILED: a chunk does not compile as Luau")
        print("build check: %d embedded modules + the loader compile as Luau" % len(names))
        return 0
    finally:
        shutil.rmtree(workdir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
