#!/usr/bin/env python3
"""Run the boot harness and show the first failure with source context."""
import io
import re
import subprocess
import sys

runs = int(sys.argv[1]) if len(sys.argv) > 1 else 1
for attempt in range(runs):
    proc = subprocess.run(["node", ".tools/compose.mjs", "--boot"], capture_output=True,
                          text=True, timeout=280, cwd="/home/user/yeniden-basliyoruz")
    out = (proc.stdout or "") + (proc.stderr or "")
    if "Main ok: true" in out:
        print(out)
        break
    lines = out.split("\n")
    keep = [l for l in lines if re.search(r"\[boot\]|^\s+\|\s+composed|warn:", l)]
    print("--- attempt %d ---" % (attempt + 1))
    print("\n".join(keep[:14]))
    hit = re.search(r"composed:(\d+): (.+)", out)
    if not hit:
        print(out[:2000])
        break
    lineno, message = int(hit.group(1)), hit.group(2)
    composed = io.open("/tmp/composed-boot.lua", encoding="utf-8").read().split("\n")
    print("  !! %s" % message[:160])
    for i in range(max(0, lineno - 3), min(len(composed), lineno + 2)):
        print("  %6d| %s" % (i + 1, composed[i].strip()[:150]))
    print()
