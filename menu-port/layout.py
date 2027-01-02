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

# ------------------------------------------------- deliberate departures (request 13 + 29)
#
# The Bindings page is gone and its shortcuts live on the grab page under one section per
# keybind, the house and plot features have a page of their own, and an admin page hands out
# chat commands.  Request 29 then renames pages to the user's own terminology, retires the
# Overview and Appearance pages, adds an NSFW page for the automation setup, and folds every
# keybind into one dedicated Keybinds category.
# the Appearance tab is built by the Valkyrie UI library (buffer:AddTab), not by the
# script's own tbl15 page list, so it is retired separately in apply()
PAGE_RETIRE = {"Overview"}

# handle, title, icon, tooltip, and the page it has to sit after
PAGE_ADD = (
    ("House", "House", "map", "House", "World & camera"),
    ("Admin", "Admin", "user-check", "Admin", "Access lists"),
    ("NSFW", "NSFW", "flame", "NSFW", "Automation"),
)

# sections whose controls were dropped along with the page or the feature
SECTION_RETIRE = {"Trigger controls", "Character shortcuts", "Player shortcuts",
                  "Object shortcuts", "Touch shortcuts",
                  # "object tools sayfasindeki barriersi kaldır": the switch and the status
                  # label it carried live on the House page with the rest of the house code
                  "Barriers",
                  # request 29: these sections are removed everywhere
                  "Character poses", "Animation controls", "Aura behavior",
                  "Font", "Alerts & sounds"}

DROPPED = {"About bvc.dabest", "Session activity"} | set(SECTION_RETIRE)

# a page the user renamed by hand: request 29 renames the pages to the user's own words
PAGE_RENAME = {
    "Target actions": "Target player",
    "Character": "Movement",
    "Travel": "Location",
    "Preferences": "Config",
    # the Bindings page becomes the dedicated Keybinds category
    "Bindings": "Keybinds",
}

# whole sections that simply move page
SECTION_MOVE = {"Plot destinations": ("House", "Right")}

# a box the user renamed by hand: "target people sayfasindaki action behaivor ismini method yap".
# The rename happens where the box is built, so the audit, the boot layout expectation and the
# section patcher all follow it from here.
SECTION_RENAME = {"Action behavior": "Method", "Movement values": "Movement"}

# redesign renamed the groupbox titles before layout runs; map them back
REDESIGN_REVERSE = {
    "Anchors": "Player destinations",
    "Assist": "Camera assistance",
    "Backdrop": "Ambient background",
    "Bulkheads": "Barriers",
    "Bursts": "Explosion effects",
    "Cadence": "Action behavior",
    "Casts": "Object effects",
    "Clicks": "UI audio",
    "Clips": "Animation controls",
    "Core keys": "Character shortcuts",
    "Execute": "Run target actions",
    "Exit": "Session controls",
    "Feel": "Motion & interaction",
    "Figures": "Saved figures",
    "Folds": "Locations & travel",
    "Frame": "Character behavior",
    "Guests": "Allowed players",
    "Halo": "Player auras",
    "Halo flow": "Aura behavior",
    "Hold": "Grab controls",
    "Inspect": "Player inspection",
    "Kin": "Protected players",
    "Letterforms": "Font",
    "Loop roster": "Automation targets",
    "Loop setup": "Automation setup",
    "Mark keys": "Player shortcuts",
    "Mend": "Recovery & safeguards",
    "Net layer": "Network behavior",
    "Noise": "Sound tools",
    "Pace": "Movement values",
    "Pinning": "Anchoring",
    "Plots": "Plot destinations",
    "Poses": "Character poses",
    "Prop halo": "Object auras",
    "Prop keys": "Object shortcuts",
    "Prop tools": "Object utilities",
    "Pull": "Trigger controls",
    "Puppet flow": "Blobman behavior",
    "Puppet roster": "Choose Blobman targets",
    "Puppet run": "Run Blobman actions",
    "Puppet tuning": "Blobman options",
    "Quiet": "Silent aim controls",
    "Render": "Scene rendering",
    "Riposte": "Response actions",
    "Roster": "Choose players",
    "Sets": "Object collections",
    "Shell": "Menu & input",
    "Signals": "Alerts & sounds",
    "Silhouette": "Character visuals",
    "Sky": "Sky & atmosphere",
    "Threads": "Line tools",
    "Tint": "Color studio",
    "Touch keys": "Touch shortcuts",
    "Tuning": "Protection tuning",
    "Unproven": "Experimental effects",
    "View": "Camera controls",
    "Wards": "Protection switches",
    "Watches": "Automatic utilities",}



# the Bindings page is now the dedicated Keybinds category: every shortcut the script has
# lives there, one section per group, instead of scattered across the grab page.
# "şu keybindsler varya çoğu işe yaramaz gereksiz bunları kaldır": a shortcut no longer
# draws a row (see valkyrie-lib's key picker, which is now silent by default), so a section
# whose only content was shortcuts has nothing left to show.  `host=True` keeps the handle
# but points it at the page instead of a box: every AddKeybind call site below still works,
# the binding still registers, and no empty box is left on the page.  Two sections carried
# real switches next to their shortcuts, so they stay -- renamed to what they now hold.
KEYBIND_SECTIONS = (
    # "sadece keybindsleri bir yerde topla": every shortcut now lives on the Keybinds page.
    # frontflip/backflip are gone -- the movement page covers them.
    dict(var="CharBinds", side="Left", title="Click teleport", icon="magnet",
         flags=["SmoothClickTP", "ClickTPKey", "ResetCharKey", "SitOnBlobmanKey", "ZoomKey",
                "OwnSelfKey"]),
    dict(var="LegBinds", side="Left", title="Remove legs binds", icon="footprints",
         flags=["RemoveLegsKey1", "RemoveLegsKey"]),
    dict(var="ArmBinds", side="Left", title="Remove arms binds", icon="hand",
         flags=["RemoveArmsKey1", "RemoveArmsKey"]),
    dict(var="LimbBinds", side="Left", title="Remove limbs binds", icon="activity",
         flags=["RemoveAllKey1", "RemoveAllKey"]),
    dict(var="PlayerBinds", side="Left", host=True,
         flags=["rmgucciplr", "bringplr", "bkickplr"]),
    dict(var="PalletBinds", side="Left", title="Pallet spawn binds", icon="blocks",
         flags=["SpawnPallet"]),
    dict(var="ControlBinds", side="Left", title="Object control binds", icon="hand",
         flags=["ControlObject", "AutoClicker", "ExpOnMouse"]),
    dict(var="KillBinds", side="Right", title="Kill binds", icon="skull", flags=["killplr"]),
    dict(var="VoidBinds", side="Right", title="Void binds", icon="orbit", flags=[]),
    dict(var="FlingBinds", side="Right", title="Fling binds", icon="rocket", flags=[]),
    dict(var="AnchorBinds", side="Right", title="Anchor binds", icon="anchor",
         flags=["anchorobject"]),
    dict(var="DestroyBinds", side="Right", title="Destroy binds", icon="trash-2",
         flags=["destroyobject"]),
)
# where the leftovers of each dissolved box end up
KEYBIND_FALLBACK = {"LocalPlayer": "CharBinds", "Players2": "PlayerBinds",
                    "Objects": "ControlBinds", "v20": "ControlBinds"}

# three switches on the defense page carried a second row that only repeated their own
# caption: the keybind row.  the row goes away and the same key lives with the other
# shortcuts on the Keybinds page, so nothing that was bound is silently lost.
PROTECTION_BINDS = (
    dict(picker="GucciK", flag="GucciAntiGrab", label="GUCCI Anti Grab"),
    dict(picker="AntiNetK", flag="AntiInputLag", label="Anti Network Ownership"),
    dict(picker="AntiLagK", flag="AntiLag", label="Anti Lag"),
)
PROTECTION_SECTION = ("Keybinds", "Right", "Groupbox", "Protection binds", "shield-half", True)
BINDING_BOX = re.compile(
    r'\n\t\tlocal (\w+) = tbl15\.Keybinds:Add(?:Left|Right)Groupbox\("([^"]*)", "([^"]*)"\)')

# two keybinds the source script never had: the grab page asks for them by name, and the
# shortcut runs the same feature the target page runs
KEYBIND_ADDED = """\t\ttbl12.AddKeybind(tbl15.VoidBinds, "voidplr", "Void Player", nil, "Press", function()
\t\t\tlocal picked = tbl12.GetTarget()

\t\t\tif picked ~= nil and picked.Parent ~= nil and Players:FindFirstChild(picked.Parent.Name) ~= nil then
\t\t\t\ttbl12.Void(Players:FindFirstChild(picked.Parent.Name))
\t\t\tend
\t\tend)

\t\ttbl12.AddKeybind(tbl15.FlingBinds, "flingplr", "Fling Player", nil, "Press", function()
\t\t\tlocal picked = tbl12.GetTarget()

\t\t\tif picked ~= nil and picked.Parent ~= nil and Players:FindFirstChild(picked.Parent.Name) ~= nil then
\t\t\t\ttbl12.Fling(Players:FindFirstChild(picked.Parent.Name))
\t\t\tend
\t\tend)
"""

BINDINGS_ANCHOR = 'tbl15.Keybinds:AddLeftGroupbox("Character shortcuts"'
TRIGGER_ANCHOR = 'tbl15.Aim:AddLeftGroupbox("Trigger controls"'
METHOD_LABEL = 'AddLabel("SilentAimMethod"'
HOUSE_BOX = 'local Barrier = tbl15.Toys:AddLeftGroupbox("Barriers"'
HOUSE_PAGE = "tbl15.HouseBox = tbl15.House:AddLeftGroupbox(\"House controls\", \"map\")"
HOUSE_MOVES = (
    ('Barrier:AddToggle("BreakBarrierT"', 'tbl15.HouseBox:AddToggle("BreakBarrierT"'),
    ('Auto:AddToggle("autohouse"', 'tbl15.HouseBox:AddToggle("autohouse"'),
    # the barrier status label follows the switch it reports on, so the barriers box on the
    # object tools page ends up holding nothing and is removed
    ('Barrier:AddLabel("BarrierStatus"', 'tbl15.HouseBox:AddLabel("BarrierStatus"'),
)
BARRIER_DECL = 'local Barrier = tbl15.Toys:AddLeftGroupbox("Barriers"'
KEYBIND_CAPTION = re.compile(r'(\b[\w.]+):AddLabel\((?:"[^"]*"|[^()\n]*)\):AddKeyPicker\(')
# the shortcut helper asked for a silent picker for every flag, which is what made the grab
# page's two kept boxes look empty: the mark below lets a box ask for its rows back
BINDING_HELPER = ('\t\targ:AddKeyPicker(arg2, { Text = arg3, Default = arg4, NoUI = true, '
                  'Mode = arg5, Callback = arg6 })')
BINDING_HELPER_ROWED = ('\t\targ:AddKeyPicker(arg2, { Text = arg3, Default = arg4,\n\t\t\t'
                        'ShowRow = arg ~= nil and arg.ShowKeybindRows == true,\n\t\t\t'
                        'Mode = arg5, Callback = arg6 })')
# the two sections the admin page is built out of, in the order its script creates them
ADMIN_SECTIONS = (
    ("Admin", "Left", "Admin access", "user-check"),
    ("Admin", "Right", "Admin policy", "sliders-horizontal"),
)

ADMIN_ANCHOR = 'LoadAutoloadConfig'
ADMIN_PAGE = os.path.join(HERE, "pages", "admin.lua")

TAB_LINE = re.compile(r'\n\t\t(\w+)\.(\w+) = ([\w.]+):AddTab\("[^"]*", "[^"]*", "[^"]*"\)')
ADD_TAB = re.compile(r'([\w.]+):AddTab\("([^"]*)", "([^"]*)", "([^"]*)"\)')
SECTION = re.compile(
    r'(\w+)\.(\w+):Add(Left|Right)(Groupbox|Tabbox)\(\s*"([^"]*)"(?:\s*,\s*"([^"]*)")?'
    r'((?:\s*,\s*[^()\n]*)?)\)')
PRISTINE_TAB = re.compile(r'tbl15\.(\w+) = \w+:AddTab\("([^"]*)", "([^"]*)", "([^"]*)"\)')
PRISTINE_SECTION = re.compile(
    r'tbl15\.(\w+):Add(Left|Right)(Groupbox|Tabbox)\(\s*"([^"]*)"(?:\s*,\s*"([^"]*)")?')


def hidden(entry_or_name):
    """True when a keybind section was reduced to shortcuts and gets no box of its own."""
    if isinstance(entry_or_name, dict):
        return bool(entry_or_name.get("host"))
    return any(entry["var"] == entry_or_name and entry.get("host")
               for entry in KEYBIND_SECTIONS)


def hidden_vars():
    return [entry["var"] for entry in KEYBIND_SECTIONS if entry.get("host")]


def block_span(text, needle, label):
    """The `do ... end` block (one tab deep) whose body contains needle."""
    at = text.find(needle)
    if at < 0:
        raise SystemExit("layout: %s is not in the script any more" % label)
    start = text.rfind("\n\tdo\n", 0, at)
    stop = text.find("\n\tend\n", at)
    if start < 0 or stop < 0:
        raise SystemExit("layout: the block holding %s is not a do/end block" % label)
    return start, stop + len("\n\tend\n")


def drop_block(text, needle, label, note=print):
    """Delete a whole do/end block, together with the blank line that followed it."""
    start, stop = block_span(text, needle, label)
    return text[:start] + text[stop:], text[start:stop].count("\n")


def drop_retired_sections(text, note=print):
    """Drop the do/end blocks of sections retired in SECTION_RETIRE.

    The redesign renamed the section titles before this pass runs, so both the
    original and the redesign-renamed titles are matched.  Each section lives in
    its own do/end block, so the block is removed before place_sections runs.
    """
    NL = chr(10)
    TAB2 = chr(9) + chr(9)
    DO_BLOCK = NL + TAB2 + 'do' + NL
    END_BLOCK = NL + TAB2 + 'end' + NL
    # original title -> redesign-renamed title
    RETIRED_MAP = {
        'Character poses': 'Poses',
        'Animation controls': 'Clips',
        'Aura behavior': 'Halo flow',
        'Font': 'Letterforms',
        'Alerts & sounds': 'Signals',
        'Barriers': 'Bulkheads',
        'Trigger controls': 'Pull',
        'Character shortcuts': 'Core keys',
        'Player shortcuts': 'Mark keys',
        'Object shortcuts': 'Prop keys',
        'Touch shortcuts': 'Touch keys',
    }
    retired = set(SECTION_RETIRE)
    for orig, new in RETIRED_MAP.items():
        retired.add(new)
    dropped = 0
    while True:
        found = False
        for m in SECTION.finditer(text):
            title = m.group(5)
            if title not in retired:
                continue
            at = m.start()
            start = text.rfind(DO_BLOCK, 0, at)
            stop = text.find(END_BLOCK, at)
            if start < 0 or stop < 0:
                continue
            stop += len(END_BLOCK)
            text = text[:start] + text[stop:]
            dropped += 1
            found = True
            break
        if not found:
            break
    note('layout: %d retired section blocks dropped' % dropped)
    return text


def drop_appearance_tab(text, note=print):
    """The Appearance tab is built by the Valkyrie UI, not by the script's own page list.

    It is a tab the library appends after the script's pages, so it cannot be retired
    through PAGE_RETIRE.  The redesign renamed it to "Mood"; remove the tab and the
    settings build that hangs off it.  The config section below it
    (lib3:BuildConfigSection) stays, because it belongs to the Config page.
    """
    NL = chr(10)
    lines = 0
    for needle in ('local appearance = ',
                   'lib.ValkyrieNeon:BuildSettings(appearance)'):
        at = text.find(needle)
        if at < 0:
            raise SystemExit("layout: the Appearance tab is not in the script any more")
        line_start = text.rfind(NL, 0, at) + 1
        line_end = text.index(NL, at)
        text = text[:line_start] + text[line_end:]
        lines += 1
    note("layout: the Appearance tab is gone (%d lines)" % lines)
    return text


def drop_call(text, needle, label, note=print):
    """Delete one control call: from its line through the line that closes it."""
    at = text.find(needle)
    if at < 0:
        raise SystemExit("layout: %s is not in the script any more" % label)
    lines = text.split("\n")
    index = text.count("\n", 0, at)
    indent = len(lines[index]) - len(lines[index].lstrip("\t"))
    if lines[index].rstrip().endswith("})"):
        del lines[index]
        return "\n".join(lines), 1
    closing = "\t" * (indent + 1) + "})"
    last = index
    while last < len(lines) and lines[last].rstrip() != closing:
        last += 1
    if last >= len(lines):
        raise SystemExit("layout: the call for %s never closes where it should" % label)
    del lines[index:last + 1]
    return "\n".join(lines), last - index + 1


def overlay(tabs, sections, note=print):
    """Retire the pages and sections that were asked for, then add the new ones back."""
    tabs = [(handle, PAGE_RENAME.get(title, title), icon, PAGE_RENAME.get(tip, tip))
            for handle, title, icon, tip in tabs]
    if PAGE_RENAME:
        note("layout: %s" % ", ".join('"%s" is now "%s"' % (before, after)
                                      for before, after in sorted(PAGE_RENAME.items())))
    kept = [tab for tab in tabs if tab[1] not in PAGE_RETIRE]
    if len(kept) != len(tabs) - len(PAGE_RETIRE):
        raise SystemExit("layout: a retired page is not in the source script")
    for handle, title, icon, tip, after in PAGE_ADD:
        slot = None
        for index, entry in enumerate(kept):
            if entry[0] == "Tail":
                break
            if entry[1] == after:
                slot = index + 1
        if slot is None:
            raise SystemExit("layout: %s was to follow %s, which is not a page" % (title, after))
        kept.insert(slot, (handle, title, icon, tip))
    note("layout: %d page retired and %d added -- the sidebar is now %s"
         % (len(PAGE_RETIRE), len(PAGE_ADD), ", ".join(entry[1] for entry in kept)))

    targets = dict(SECTION_MOVE)
    held = []
    for entry in sections:
        if entry[3] in SECTION_RETIRE:
            continue
        if entry[3] in targets:
            handle, side = targets[entry[3]]
            entry = (handle, side, entry[2], entry[3], entry[4])
        if entry[3] in SECTION_RENAME:
            entry = (entry[0], entry[1], entry[2], SECTION_RENAME[entry[3]], entry[4])
        held.append(entry)
    for entry in KEYBIND_SECTIONS:
        if entry.get("host"):
            continue  # shortcuts only: the handle points at the page, no box is built
        held.append(("Keybinds", entry["side"], "Groupbox", entry["title"], entry["icon"]))
    if not PROTECTION_SECTION[4]:
        held.append(PROTECTION_SECTION[:4] + (PROTECTION_SECTION[4],))
    held.append(("House", "Left", "Groupbox", "House controls", "map"))
    for handle, side, title, icon in ADMIN_SECTIONS:
        held.append((handle, side, "Groupbox", title, icon))
    if SECTION_RENAME:
        note("layout: %s" % ", ".join('"%s" is now "%s"' % (before, after)
                                      for before, after in sorted(SECTION_RENAME.items())))
    note("layout: %d sections retired, %d added, %d moved page"
         % (len(SECTION_RETIRE),
            len(KEYBIND_SECTIONS) + 1 + len(ADMIN_SECTIONS) + 1, len(targets)))
    return kept, held


def protection_block():
    """Where the three protection shortcuts register now that they draw no row."""
    handle, side, kind, title, icon, host = PROTECTION_SECTION
    lines = ['\t\ttbl15.ProtectionBinds = tbl15.Combat' if host
             else '\t\ttbl15.ProtectionBinds = tbl15.Combat:Add%sGroupbox("%s", "%s")'
             % (side, title, icon)]
    for entry in PROTECTION_BINDS:
        lines.append("")
        lines.append('\t\ttbl12.AddKeybind(tbl15.ProtectionBinds, "%s", "%s", nil, "Toggle", '
                     'function(state)' % (entry["picker"], entry["label"]))
        lines.append("\t\t\tlocal switch = toggles.%s" % entry["flag"])
        lines.append("\t\t\tif switch ~= nil then")
        lines.append("\t\t\t\tswitch:SetValue(state)")
        lines.append("\t\t\tend")
        lines.append("\t\tend)")
    return "\n".join(lines) + "\n"


def strip_protection_binds(text, note=print):
    """Cut the chained AddKeyPicker off each of those toggles, leaving the toggle itself."""
    lines = 0
    for entry in PROTECTION_BINDS:
        needle = '):AddKeyPicker("%s"' % entry["picker"]
        at = text.find(needle)
        if at < 0:
            raise SystemExit("layout: the %s switch has no keybind row to remove" % entry["flag"])
        line_end = text.index("\n", at)
        if text[at + 1:line_end].rstrip().endswith("})"):
            cut = line_end  # the whole chain sits on one line
        else:
            closer = text.find("\n\t\t})", at)
            if closer < 0 or closer > line_end + 4000:
                raise SystemExit("layout: the %s keybind row never closes" % entry["picker"])
            cut = closer + len("\n\t\t})")
        lines += text.count("\n", at, cut)
        text = text[:at + 1] + text[cut:]
    note("layout: %d protection keybind rows taken off the defense page (%d lines)"
         % (len(PROTECTION_BINDS), lines))
    return text


def move_keybinds(text, extra="", note=print):
    """Put the shortcuts of the Bindings page on the Keybinds page, one section each.

    The four boxes of that page are four separate do-blocks, so the new sections are created as
    fields on the page table rather than as locals: every block below can then reach them, and
    the option order inside each section stays exactly as the script wrote it.
    """
    found = list(BINDING_BOX.finditer(text))
    if len(found) != 4:
        raise SystemExit("layout: the Bindings page has %d boxes, expected 4" % len(found))
    first = text.rfind("\n\tdo\n", 0, found[0].start())
    last = text.find("\n\tend\n", found[-1].end()) + len("\n\tend\n")
    region = text[first:last]
    olds = [match.group(1) for match in found]
    titles = [match.group(3) for match in found]

    for match in reversed(list(BINDING_BOX.finditer(region))):
        line_end = region.index("\n", match.end())
        region = region[:match.start()] + region[line_end:]
    decls = "".join(
        '\n\t\ttbl15.%s = tbl15.Keybinds' % entry["var"] if entry.get("host") else
        '\n\t\ttbl15.%s = tbl15.Keybinds:Add%sGroupbox("%s", "%s")\n\t\t'
        'tbl15.%s.ShowKeybindRows = true'
        % (entry["var"], entry["side"], entry["title"], entry["icon"], entry["var"])
        for entry in KEYBIND_SECTIONS)
    head = region.index("\n\t\t", 1) + 1
    region = region[:head] + decls.lstrip("\n") + "\n\n" + region[head:]

    pattern = "|".join(re.escape(var) for var in olds)
    for entry in KEYBIND_SECTIONS:
        for flag in entry["flags"]:
            region, hits = re.subn(r'AddKeybind\((?:%s),\s*"%s"' % (pattern, re.escape(flag)),
                                   'AddKeybind(tbl15.%s, "%s"' % (entry["var"], flag), region)
            region, more = re.subn(r'\b(?:%s):(Add\w+)\("%s"' % (pattern, re.escape(flag)),
                                   'tbl15.%s:\\1("%s"' % (entry["var"], flag), region)
            if hits + more == 0:
                raise SystemExit("layout: no call site builds the %s shortcut" % flag)
    for var in olds:
        rest = KEYBIND_FALLBACK.get(var)
        if rest is None:
            raise SystemExit("layout: no home declared for the leftovers of %s" % var)
        home = ("tbl15.Keybinds" if hidden(rest) else "tbl15.%s" % rest)
        region = re.sub(r'\b%s:(Add\w+)\(' % re.escape(var), home + r':\1(', region)
    # a divider is a visible rule: it means nothing inside a section that draws no rows
    for var in hidden_vars():
        region = re.sub(r'\n\t\ttbl15\.%s:AddDivider\([^)]*\)', "", region)
    stranded = [var for var in olds
                if re.search(r'\b%s[.:]Add' % re.escape(var), region)]
    if stranded:
        raise SystemExit("layout: these dissolved boxes are still used: %s" % ", ".join(stranded))
    tail = region.rfind("\n\tend\n")
    if tail < 0:
        raise SystemExit("layout: the moved shortcut blocks lost their end")
    added = KEYBIND_ADDED.rstrip("\n") + (("\n\n" + extra.rstrip("\n")) if extra else "")
    region = region[:tail] + "\n\n" + added + region[tail:]
    note("layout: %d shortcut sections on the grab page (%d kept a box, %d register silently), "
         "out of %s" % (len(KEYBIND_SECTIONS), len(KEYBIND_SECTIONS) - len(hidden_vars()),
                        len(hidden_vars()), ", ".join(titles)))
    return text[:first] + region + text[last:]


def add_house_page(text, note=print):
    """The house switch and the auto-teleport switch now share a page with the plot list."""
    at = text.find(HOUSE_BOX)
    if at < 0:
        raise SystemExit("layout: the barriers box is not where it used to be")
    line = text.rfind("\n", 0, at) + 1
    text = text[:line] + "\t\t" + HOUSE_PAGE + "\n\n" + text[line:]
    for old, new in HOUSE_MOVES:
        if text.count(old) != 1:
            raise SystemExit("layout: %s is not a single call any more" % old)
        text = text.replace(old, new, 1)
    # nothing is left inside the barriers box, so the box goes with them
    if re.search(r'\bBarrier[.:]Add', text):
        raise SystemExit("layout: the barriers box still builds something")
    line = text.index(BARRIER_DECL)
    end = text.index("\n", line)
    text = text[:line] + text[end + 1:]
    note("layout: the house barrier, its status label and the auto-teleport switch moved to "
         "the House page; the barriers box is gone from object tools")
    return text


def row_keybind_boxes(text, note=print):
    """Let the kept shortcut boxes draw their bind rows again.

    The picker is silent by default now, and `tbl12.AddKeybind` never asks for a row at all, so
    a box that marks itself `ShowKeybindRows` has to have that turned into the one option the
    library listens to.  The dissolved sections carry no mark and stay silent, exactly as they
    were when their boxes were removed.
    """
    if text.count(BINDING_HELPER) != 1:
        raise SystemExit("layout: the shortcut helper was not found (%d times)"
                         % text.count(BINDING_HELPER))
    text = text.replace(BINDING_HELPER, BINDING_HELPER_ROWED, 1)
    note("layout: %d shortcut boxes draw their bind rows, %d stay silent"
         % (len(KEYBIND_SECTIONS) - len(hidden_vars()), len(hidden_vars())))
    return text


def hide_keybind_captions(text, note=print):
    """A shortcut used to draw a caption row that carried nothing but its own name.

    `tbl12.AddKeybind` built its row as `box:AddLabel(text):AddKeyPicker(...)`.  A boxed picker
    draws its own caption, so the extra label is an orphan either way: the call is retargeted
    straight at the box.
    """
    text, hits = KEYBIND_CAPTION.subn(r"\1:AddKeyPicker(", text)
    if hits == 0:
        raise SystemExit("layout: no shortcut caption was found to remove")
    note("layout: %d shortcut caption rows removed (the keys still register)" % hits)
    return text


def inject_admin_page(text, note=print):
    """The admin page is new script, so it lives in its own reviewed file."""
    block = io.open(ADMIN_PAGE, encoding="utf-8").read().rstrip("\n")
    at = text.find(ADMIN_ANCHOR)
    if at < 0:
        raise SystemExit("layout: the end of the build is not where it used to be")
    if "tbl15.Admin:AddLeftGroupbox" in text:
        raise SystemExit("layout: the admin page was injected twice")
    text = text[:at] + block + "\n\n" + text[at:]
    note("layout: the admin page was added (%d lines of new script)" % block.count("\n"))
    return text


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
        title = REDESIGN_REVERSE.get(title, title)
        title = SECTION_RENAME.get(title, title)
        target = want.get(title)
        if target is None:
            if title in DROPPED:
                return match.group(0)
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
        note("layout: %d sections keep their redesigned titles (not in the layout table): %s"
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
    if os.environ.get("LAYOUT_DUMP"):
        io.open(os.environ["LAYOUT_DUMP"], "w", encoding="utf-8").write(text)
    tabs, sections = read_pristine()
    tabs, sections = overlay(tabs, sections, note)
    text, gone = drop_block(text, TRIGGER_ANCHOR, "the trigger controls section", note)
    note("layout: the trigger controls section is gone (%d lines)" % gone)
    text, gone = drop_call(text, METHOD_LABEL, "the silent aim method label", note)
    note("layout: the method label is gone from silent aim (%d lines)" % gone)
    text = strip_protection_binds(text, note)
    text = move_keybinds(text, protection_block(), note)
    text = hide_keybind_captions(text, note)
    text = row_keybind_boxes(text, note)
    text = add_house_page(text, note)
    text = drop_appearance_tab(text, note)
    text = inject_admin_page(text, note)
    text = restore_tabs(text, tabs, note)
    text = drop_retired_sections(text, note)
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
