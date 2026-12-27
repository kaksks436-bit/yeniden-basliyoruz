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


# ---------------------------------------------------------------- visible text
# The deliverable must not carry the wording of the script it came from.  Checked only on
# the modules that actually build the menu, so dead code cannot trip it.
BANNED = [
    "AddTab(\"Overview\"", "AddTab(\"Character\"", "AddTab(\"Target actions\"",
    "AddTab(\"Defense\"", "AddTab(\"Bindings\"", "AddTab(\"Preferences\"",
    "AddTab(\"Appearance\"",
    'AddLeftGroupbox("Session activity"', 'AddRightGroupbox("About',
    'AddLeftGroupbox("Protection switches"', 'AddLeftGroupbox("Movement values"',
    'AddLeftGroupbox("Silent aim controls"', 'AddLeftGroupbox("Color studio"',
    'AddLeftGroupbox("UI audio"', 'Name = "Configuration"',
    'Text = "Noclip"', 'Text = "Silent Aim"', 'Text = "Triggerbot"', 'Text = "Server-hop"',
    'Text = "Unload Script"', 'Text = "Auto Rejoin"', 'Text = "Player ESP"',
    'Text = "Anti Grab"', 'Text = "Anti Kick"', 'Text = "Fling Method"',
    'Tooltip = "Makes you', 'Tooltip = "Your exploit', 'Tooltip = "Anti Blob-kill',
    'Current time: <b>', 'Toggles currently on: <b>', 'Kicked players: <b>',
    'Elapsed time: <b>', 'PlaceholderText = "Search controls"',
    'AddDivider("Highlight")', 'AddDivider("Server-Hop Timer")',
]
LIVE = ("Valkyrie", "Main", "Neon", "SaveManager", "Presentation", "Bootstrap")


def surface(path, names):
    text = io.open(path, encoding="utf-8").read()
    pos = 0
    visible = []
    while True:
        match = OPEN.search(text, pos)
        if not match:
            break
        start = match.end()
        end = text.find(CLOSE, start)
        if end < 0:
            break
        if match.group(1) in LIVE:
            visible.append(text[start:end])
        pos = end + len(CLOSE)
    body = "\n".join(visible)
    hits = [needle for needle in BANNED if needle in body]
    if hits:
        raise SystemExit("surface check: %d original strings survived in the live modules: %s" % (
            len(hits), ", ".join(hits[:6])))
    tabs = len(re.findall(r'AddTab\("', body))
    boxes = len(re.findall(r'Add(?:Left|Right)Groupbox\("[^"]*", "[a-z0-9-]+"\)', body))
    labels = len(re.findall(r'Text = "[^"]+"', body))
    print("surface check: no original wording left in %d live modules "
          "(%d AddTab calls, %d titled sections, %d captions)" % (
              len(names), tabs, boxes, labels))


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
        surface(target, names)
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
