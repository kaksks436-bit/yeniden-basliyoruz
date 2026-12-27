#!/usr/bin/env python3
"""Put the menu back on the pages the script was built with.

The interface redesign renamed the sidebar and folded the script's own pages into fewer,
shorter ones ("Targets", "Grab", "System"), which moved features off the page their code sits
on.  The user asked for the opposite: the script's terminology, its features in its places,
its order intact -- "sayfasina kadar ayni".

This pass runs after the wording has been restored, and it:

  * rebuilds the page list from the source script -- titles, icons, tooltips and the order the
    script creates them in, including the page added at the end of the build;
  * keeps the redesign's short handle names working by aliasing each one onto the page it was
    cut from, because code all over the file (tab switching, binds, config) still uses them;
  * puts every section on the page, in the column, and in the position the source script
    builds it in;
  * fails when the built menu contains a section the source script never had, or loses one it
    did have -- the only allowed absences are the two panels that carried the upstream author's
    name and telemetry;
  * writes the resulting layout into menu-port/boot.lua between its parity markers, so the boot
    harness walks the live menu and compares the real sidebar order and the real section order
    of every page against the script this menu came from.

Nothing here changes what the script does: it is placement and naming, recovered from
`script`, verified by the harness.
"""
import io
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
PRISTINE = os.path.join(HERE, "..", "script")
AUDIT = os.path.join(HERE, "layout-audit.txt")
BOOT = os.path.join(HERE, "boot.lua")

BEGIN = "-- <<layout-parity begin>>"
END = "-- <<layout-parity end>>"

# panels that were dropped on purpose: the upstream author's own page, and the telemetry panel
# that announced it.  Neither holds a feature.
DROPPED = {"About bvc.dabest", "Session activity"}

# the redesign's short handles -> the page each one was cut from.  Section calls already name
# the real pages; this keeps the rest of the file pointing at them.
RETIRED = {
    "Mark": "Target",
    "Grip": "Combat",
    "Ward": "Invincibility",
    "Core": "Player",
    "Fold": "Travel",
    "Focus": "Aim",
    "Props": "Toys",
    "Bloom": "Effects",
    "Scene": "World",
    "Puppet": "Blobman",
    "Loop": "AutoClicker",
    "Keys": "Keybinds",
    "Vault": "Settings",  # held four pages at once; the shell settings named it
}

TAB_LINE = re.compile(r'\n\t\t(\w+)\.(\w+) = ([\w.]+):AddTab\("[^"]*", "[^"]*", "[^"]*"\)')
ADD_TAB = re.compile(r'([\w.]+):AddTab\("([^"]*)", "([^"]*)", "([^"]*)"\)')
SECTION = re.compile(
    r'(\w+)\.(\w+):Add(Left|Right)(Groupbox|Tabbox)\(\s*"([^"]*)"(?:\s*,\s*"([^"]*)")?'
    r'((?:\s*,\s*[^()\n]*)?)\)')
PRISTINE_TAB = re.compile(r'tbl15\.(\w+) = \w+:AddTab\("([^"]*)", "([^"]*)", "([^"]*)"\)')
PRISTINE_SECTION = re.compile(
    r'tbl15\.(\w+):Add(Left|Right)(Groupbox|Tabbox)\(\s*"([^"]*)"(?:\s*,\s*"([^"]*)")?')


def read_pristine():
    """The script's own layout: pages in order, then the sections exactly as built."""
    text = io.open(PRISTINE, encoding="utf-8").read()
    tabs = [match.groups() for match in PRISTINE_TAB.finditer(text)]
    if len(tabs) != 17:
        raise SystemExit("layout: the source script has %d pages, expected 17" % len(tabs))
    after = text.index("\n", text.index("tbl15.Settings =")) + 1
    tail = ADD_TAB.search(text, after)
    if tail is None:
        raise SystemExit("layout: the source script has no closing page")
    tabs.append(("Tail", tail.group(2), tail.group(3), tail.group(4)))
    sections = [(m.group(1), m.group(2), m.group(3), m.group(4), m.group(5) or None)
                for m in PRISTINE_SECTION.finditer(text)]
    return tabs, sections


def restore_tabs(text, tabs, note=print):
    """Write the script's page list over the redesign's."""
    match = TAB_LINE.search(text)
    if match is None:
        raise SystemExit("layout: the page list is not where it used to be")
    table, window = match.group(1), match.group(3)
    end = match.start()
    while True:
        nxt = TAB_LINE.match(text, end)
        if not nxt or nxt.group(1) != table:
            break
        end = nxt.end()
    block = "".join(
        '\n\t\t%s.%s = %s:AddTab("%s", "%s", "%s")' % (table, handle, window, title, icon, tip)
        for handle, title, icon, tip in tabs if handle != "Tail")
    text = text[:match.start()] + block + text[end:]
    note("layout: %d pages restored in the script's own order" % (len(tabs) - 1))

    # the page added at the end of the build, once the config sections exist
    closing = [tab for tab in tabs if tab[0] == "Tail"][0]
    _, title, icon, tip = closing
    extra = None
    for found in ADD_TAB.finditer(text):
        if found.group(1) == "marker" or found.group(1).endswith(window):
            if found.group(2) not in [tab[1] for tab in tabs] and found.group(2) != title:
                extra = found
                break
    if extra is None:
        note("layout: the closing page already reads %s" % title)
    if extra is not None:
        text = (text[:extra.start()] + '%s:AddTab("%s", "%s", "%s")'
                % (extra.group(1), title, icon, tip) + text[extra.end():])
        note("layout: the closing page is %s again (was %s)" % (title, extra.group(2)))

    return inject_aliases(text, table, note)


def inject_aliases(text, table, note=print):
    """Clear the redesign's alias run, then alias any short handle the file still uses."""
    anchor = re.compile(r"box\.BoxHolder then box\.BoxHolder\.LayoutOrder = [^\n]*\* 10 end")
    found = anchor.search(text)
    if found is None:
        raise SystemExit("layout: the section patcher is not where it used to be")
    # the patcher block ends at the first blank line after it
    stop = text.index("\n\n", found.end())

    # whatever alias run sits there (the redesign merged pages onto short handles) is removed,
    # because the pages are built under their own names again
    stale = re.match(r'\n\n-- [^\n]*\n(?:\t\t%s\.\w+ = %s\.\w+\s*\n)+' % (table, table),
                     text[stop:])
    if stale is not None:
        text = text[:stop] + text[stop + stale.end():]
        note("layout: the redesign's page aliases were removed")

    used = [(retired, page) for retired, page in sorted(RETIRED.items())
            if re.search(r'\b%s\.%s\b' % (re.escape(table), re.escape(retired)), text[stop:])]
    if not used:
        note("layout: no renamed handle is used any more")
        return text
    named = set(re.findall(r'\b%s\.(\w+)\s*=\s*%s:AddTab' % (table, table), text))
    lines = "".join("\t\t%s.%s = %s.%s\n" % (table, retired, table, page)
                    for retired, page in used if page in named)
    comment = "\n\n-- the pages were renamed during the redesign; these handles still work\n" + lines
    text = text[:stop] + comment + text[stop:]
    note("layout: %d renamed handles aliased onto their original pages"
         % len(lines.count("\n\t\t") if False else [l for l in lines.split("\n") if l.strip()]))
    return text


def place_sections(text, tabs, sections, note=print):
    """Build every section on the page, in the column and in the position the script has it."""
    want, sequence = {}, {}
    for handle, side, kind, title, icon in sections:
        if title in DROPPED:
            continue
        if title in want:
            raise SystemExit("layout: the source script builds %s twice" % title)
        want[title] = (handle, side, kind, icon)
        sequence.setdefault((handle, side), []).append(title)

    fired, fixed = set(), []

    def rewrite(match):
        table, handle, side, kind, title, icon, rest = match.groups()
        target = want.get(title)
        if target is None:
            raise SystemExit("layout: the section %r is not in the source script" % title)
        page, wanted_side, wanted_kind, wanted_icon = target
        fired.add(title)
        if (handle, side, kind) != (page, wanted_side, wanted_kind):
            fixed.append((title, handle, side, page, wanted_side))
        shown = wanted_icon or icon
        tail = ', "%s"' % shown if shown else ""
        return '%s.%s:Add%s%s("%s"%s%s)' % (table, page, wanted_side, wanted_kind, title, tail,
                                            (rest or "").rstrip())

    text = SECTION.sub(rewrite, text)
    missing = sorted(set(want) - fired)
    if missing:
        raise SystemExit("layout: %d sections of the source script are not built: %s"
                         % (len(missing), ", ".join(missing)))
    note("layout: %d sections placed on the script's own pages (%d put back in place)"
         % (len(fired), len(fixed)))
    return text, want, sequence, fixed


def by_title(tabs, want, sequence):  # noqa: D401
    """Re-key the layout data from the script's handle names onto its page titles."""
    named = {handle: title for handle, title, _, _ in tabs}
    titled = {(named.get(handle, handle), side): names for (handle, side), names in sequence.items()}
    pages = {title: (named.get(handle, handle), side, kind, icon)
             for title, (handle, side, kind, icon) in want.items()}
    return pages, titled


def boot_block(tabs, want, sequence):
    """The layout the boot harness has to find in the live menu."""
    want, sequence = by_title(tabs, want, sequence)
    titles = ", ".join('"%s"' % title for _, title, _, _ in tabs)
    pages = []
    for _, title, _, _ in tabs:
        columns = []
        for side in ("Left", "Right"):
            rows = ["%s" % name for name in sequence.get((title, side), [])
                    if want[name][2] == "Groupbox"]
            columns.append("%s = { %s }" % (side, ", ".join('"%s"' % name for name in rows)))
        # tab panels keep their own tabs and report no column, so only their page is compared
        panels = ", ".join('"%s"' % name for name in tabbox_titles(want, title))
        columns.append("Tabbox = { %s }" % panels)
        # the closing page holds the interface module's own settings, which the script never
        # wrote out as call sites, so its columns cannot be compared - only its place
        own = ", Own = true" if title == closing_title(tabs) else ""
        pages.append('\t["%s"] = { %s, %s, %s%s },'
                     % (title, columns[0], columns[1], columns[2], own))
    return "\n".join([
        BEGIN,
        "-- generated by menu-port/layout.py from the source script: the pages the menu has to",
        "-- offer in the order it has to offer them, then each page's sections in the column and",
        "-- the position the script stacks them, then its tab panels (which hold their own tabs).",
        "local scriptTabs = { %s }" % titles,
        "local scriptSections = {",
        "\n".join(pages),
        "}",
        END,
    ])


def closing_title(tabs):
    """The page that is added at the very end of the build."""
    for handle, title, _, _ in tabs:
        if handle == "Tail":
            return title
    return None


def tabbox_titles(want, title):
    """The tab panels a page holds, in the order the script builds them."""
    return [name for name, (page, _, kind, _) in want.items() if page == title and kind == "Tabbox"]


def tabbox_count(want, title):
    """How many tabbox panels the script builds on a page (their column is the panel's own)."""
    return sum(1 for page, _, kind, _ in want.values() if title in (page, title) and kind == "Tabbox"
               and page == title)


def update_boot(tabs, want, sequence, note=print):
    text = io.open(BOOT, encoding="utf-8").read()
    if BEGIN not in text or END not in text:
        raise SystemExit("layout: boot.lua lost its parity markers")
    head, rest = text.split(BEGIN, 1)
    _, tail = rest.split(END, 1)
    block = boot_block(tabs, want, sequence)
    # write only once the replacement is known to be good: a failed pass must not eat the file
    io.open(BOOT, "w", encoding="utf-8").write(head + block + tail)
    note("layout: the expected layout is written into boot.lua")


def write_audit(tabs, want, sequence, fixed, path=AUDIT):
    want, sequence = by_title(tabs, want, sequence)
    with io.open(path, "w", encoding="utf-8") as out:
        out.write("# the menu layout, taken from the source script\n")
        out.write("# pages in the sidebar order the script creates them, sections in the order\n"
                  "# each column stacks them.  (L) near column, (R) far column.\n\n")
        for handle, title, icon, tip in tabs:
            out.write("%s  [%s]  %s\n" % (title, icon, tip))
            for side, label in (("Left", "L"), ("Right", "R")):
                for index, section in enumerate(sequence.get((title, side), []), 1):
                    out.write("    %s %d.  %s\n" % (label, index, section))
            out.write("\n")
        if fixed:
            out.write("# moved back by this pass:\n")
            for title, old_handle, old_side, page, side in fixed:
                out.write("    %s: %s/%s -> %s/%s\n" % (title, old_handle, old_side, page, side))
        out.write("\n# dropped on purpose: %s\n" % ", ".join(sorted(DROPPED)))


def apply(text, note=print):
    tabs, sections = read_pristine()
    text = restore_tabs(text, tabs, note)
    text, want, sequence, fixed = place_sections(text, tabs, sections, note)
    write_audit(tabs, want, sequence, fixed)
    update_boot(tabs, want, sequence, note)
    return text


def main():
    text = io.open(os.path.join(HERE, "..", "ana-script.lua"), encoding="utf-8").read()
    apply(text)
    print("layout: done")


if __name__ == "__main__":
    main()
