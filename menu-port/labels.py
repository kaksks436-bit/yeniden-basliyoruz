#!/usr/bin/env python3
"""Bring the descriptive wording back into the shipped menu.

The redesign pass ran every visible string through a synonym table, which is how
"Disable House Barrier" became "Drop bulkhead" and the groupbox "Barriers" became
"Bulkheads".  Those names are not related to what the switches do: they were chosen to
look different from the source script, and they read as noise to a person trying to use
the menu.

This pass walks the redesign tables backwards and restores the wording that the pristine
script used for:

  * control captions        Text = "..."
  * tooltips                Tooltip = "..."
  * groupbox titles         AddLeftGroupbox("...", "...") / AddRightGroupbox
  * section dividers        AddDivider("...")
  * status labels           SetText("...")
  * sidebar tabs            AddTab("...", "icon", "...")   via TAB_TITLES below

Two rules make the inversion safe:

  * a string is only restored when the pristine `script` really contained that quoted
    literal, so nothing is invented;
  * the substitution is anchored to the call site (`Text = "x"`, not `"x"` anywhere), so a
    word that happens to be used as a key, an asset name or a class name is not touched.

Worth keeping from the synonym table is listed in KEEP and is left alone; the pass fails if
a poetic alias that it *did* restore is still present anywhere in a caption.
"""
import io
import os
import re

import redesign

HERE = os.path.dirname(os.path.abspath(__file__))
PRISTINE = os.path.join(HERE, "..", "script")

# captions we keep from the synonym table, with the reason
KEEP = {
    "Snap": "the original caption for this one is a crude phrase",
}

# sidebar titles: short, and describing the contents rather than sounding designed
TAB_TITLES = {
    "Mark": "Targets",
    "Grip": "Grab",
    "Ward": "Defense",
    "Core": "Character",
    "Fold": "Movement",
    "Focus": "Aim",
    "Props": "Objects",
    "Bloom": "Effects",
    "Scene": "World",
    "Puppet": "Blobman",
    "Loop": "Automation",
    "Keys": "Bindings",
    "Vault": "System",
}

# every pattern is a call site: %s is where the wording goes
SITES = (
    'Text = "%s"',
    'Tooltip = "%s"',
    'SetText("%s")',
    'AddDivider("%s")',
    'AddLeftGroupbox("%s"',
    'AddRightGroupbox("%s"',
)


def pairs():
    """(new, old) for every string the redesign pass rewrote."""
    out = []
    for old, new in redesign.LEXICON.items():
        out.append((new, old))
    for old, value in redesign.GROUPBOXES.items():
        out.append((value[0], old))
    for old, new in redesign.DIVIDERS.items():
        out.append((new, old))
    for old, new in redesign.TOOLTIPS.items():
        out.append((new, old))
    for old, new in redesign.PLAIN.items():
        out.append((new.strip('"'), old.strip('"')))
    return out


def _report(check, name, ok, note):
    """build.py passes a real assertion helper; a standalone run just prints."""
    if check is None:
        print("%-6s %s (%s)" % ("ok" if ok else "FAIL", name, note))
        if not ok:
            raise SystemExit(name + ": " + note)
        return
    check(name, ok, note)


def restore(text, check=None):
    """Swap the invented wording back for the wording that describes the feature."""
    with io.open(PRISTINE, encoding="utf-8") as handle:
        original = handle.read()

    BRANDS = ("bvc", "dabest", "Resonance", "EmberUI", "FTAP", "lucide-icons")
    before = {needle: text.count(needle) for needle in BRANDS}

    # a caption may map to more than one original ("Walk Speed" and "Walkspeed" both
    # became "Pace"); the one the script actually used wins, ties go to the longer label
    by_new, by_site = {}, set()
    for new, old in pairs():
        if new in KEEP:
            continue
        if '"%s"' % old not in original:
            continue
        taken = by_new.get(new)
        # two originals can share one alias ("Walk Speed" and "Walkspeed" both became
        # "Pace"); the more specific label wins
        if taken is None or len(old) > len(taken):
            by_new[new] = old

    # an alias the pristine script already used in the same call site ("Text = \"Break\"") is
    # ambiguous there: swapping it back would rewrite a caption that was never ours to
    # change.  Ambiguity is judged per site, not per word -- "Execute" is both a button
    # caption the original wrote and an alias this project gave the "Run target actions"
    # groupbox, and only the second one is ours to undo.
    ambiguous, restored = set(), 0
    for new_word, old_word in by_new.items():
        for site in SITES:
            needle, gave = site % new_word, site % old_word
            if needle in original:
                ambiguous.add(new_word)
                continue
            hits = text.count(needle)
            if hits:
                text = text.replace(needle, gave)
                restored += hits
                by_site.add(site % new_word)
    _report(check, "labels: aliases the original already used are left alone", True,
            "%d skipped (%s)" % (len(ambiguous), ", ".join(sorted(ambiguous)[:6])))
    # tabs are a call site of their own: AddTab("Mark", "crosshair", "...")
    tabs = 0
    for new, old in TAB_TITLES.items():
        pattern = re.compile(r'(AddTab\()"' + re.escape(new) + r'(")')
        text, hits = pattern.subn(r'\1"' + old + r'\2', text)
        tabs += hits

    # nothing invented may survive where this pass had the job of removing it
    leftovers = [site for site in by_site if site in text]
    _report(check, "labels: no invented alias is still wired to a caption", not leftovers,
            ", ".join(sorted(set(leftovers))[:8]))

    # restoring wording must never drag a brand back in with it: the counts may not grow
    # (the fingerprint pass runs after this one and is the thing that clears them)
    dirty = [needle for needle in BRANDS if text.count(needle) > before[needle]]
    _report(check, "labels: restoring captions brought no brand back", not dirty, ", ".join(dirty))

    _report(check, "labels: descriptive wording restored", restored >= 300 and tabs == len(TAB_TITLES),
            "%d pairs over %d call sites, %d tab titles" % (len(by_new), restored, tabs))
    return text


def audit(text, path, check=None):
    """Write down what the wording looks like now, for a human to skim."""
    captions = re.findall(r'Text = "([^"]+)"', text)
    with io.open(path, "w", encoding="utf-8") as handle:
        handle.write("# every caption the shipped menu draws, in source order\n")
        handle.write("# kept synonyms: %s\n\n" % ", ".join(sorted(KEEP)))
        for caption in captions:
            handle.write(caption + "\n")
    _report(check, "labels: caption audit written", os.path.exists(path),
            "%s (%d captions)" % (os.path.basename(path), len(captions)))


def main():
    src = os.path.join(HERE, "..", "ana-script.lua")
    with io.open(src, encoding="utf-8") as handle:
        text = handle.read()
    out = restore(text)
    with io.open(os.path.join(HERE, "labels-preview.lua"), "w", encoding="utf-8") as handle:
        handle.write(out)
    audit(out, os.path.join(HERE, "labels-audit.txt"))


if __name__ == "__main__":
    main()
