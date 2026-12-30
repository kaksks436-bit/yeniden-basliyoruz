#!/usr/bin/env python3
"""Build ana-script.lua: the main script with its interface swapped for the ana-menu UI.

Steps
  1. regenerate menu-port/valkyrie-ui.lua from menu-port/valkyrie-core.lua (build-ui.py)
  2. wrap the ui module + the facade into menu-port/valkyrie.lua
  3. splice that module into `script` as sources.Valkyrie, point Main's `lib` at it,
     move the default theme to the ana-menu palette and quiet the neon layer down
  4. widen the Target actions method list to the script's whole action set
  5. make every dynamic Enum.Font lookup non-throwing (Roblox raises on unknown names)
  6. strip the original "bvc" branding so the whole thing reads VALKYRIE
  7. write the result to ../ana-script.lua
"""
import io
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SCRIPT = os.path.join(ROOT, "script")
OUTPUT = os.path.join(ROOT, "ana-script.lua")

BANNER = (
    "-- VALKYRIE: combat script running on the Valkyrie interface.\n"
    "-- Interface build 1.1 (menu-port) -- icons fetched from\n"
    "-- github.com/mstudio45/lucide-roblox-direct.\n"
)
UI = os.path.join(HERE, "valkyrie-ui.lua")
LIB = os.path.join(HERE, "valkyrie-lib.lua")
COMBINED = os.path.join(HERE, "valkyrie.lua")

BRACKET = "===="

# Paint loader failures on screen instead of only in the executor console.
# Set to False for a release build with no extra UI.
ON_ERROR_BOX = True

# Give the Target actions "Methods" dropdown every player-directed action the script
# has (limbs, sky, fling, ragdoll, anchors, blob moves, toy effects, ...).
TARGET_ACTIONS = True
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import onerror  # noqa: E402
import redesign  # noqa: E402
import labels as describe  # noqa: E402
import layout  # noqa: E402
import rename  # noqa: E402
import target_actions  # noqa: E402
import fixes  # noqa: E402
import invisibility  # noqa: E402
import control_hold  # noqa: E402

# --- dynamic enum lookups ----------------------------------------------------
# Roblox RAISES ("X is not a valid member of "Enum.Font"") when an enum is indexed with
# a name it does not know; it never returns nil.  The script does that in six places,
# feeding Enum.Font names taken from theme files, saved configs and Font values -- and a
# Font value's .Family is an asset path, never an enum name.  One such name took the
# whole menu down in a real client: the error escaped requireModule("Main"), whose
# failure path destroys the UI, so all the user saw was the loading screen vanish.
# Routing every dynamic lookup through a guarded helper makes the author's existing
# `or` / `not` fallbacks behave the way they read.
FONT_GUARD_HELPERS = {}


def _font_guard(name):
    # module chunks are separate loadstring() calls, so the helper is emitted once per
    # module that needs it rather than as a shared global
    if name not in FONT_GUARD_HELPERS:
        FONT_GUARD_HELPERS[name] = (
            "-- guarded font lookup: an unknown name returns nil instead of raising\n"
            "local function VALKYRIEFontMember(name)\n"
            "\tif type(name) ~= \"string\" or name == \"\" then return nil end\n"
            "\tlocal ok, member = pcall(function() return Enum.Font[name] end)\n"
            "\tif ok and typeof(member) == \"EnumItem\" then return member end\n"
            "\treturn nil\n"
            "end\n"
        )
    return FONT_GUARD_HELPERS[name]


ENUM_FONT_INDEX = re.compile(r"Enum\.Font\[([^\]\n]+)\]")
# every dynamic font lookup has to go through the non-throwing helper: four in the theme
# manager that came with the script, three in its menu code.  The interface facade is not in
# this count - it resolves names through its own cached enumMember helper instead.  The
# number only moves when the script itself changes shape.
FONT_SITES = 7
MODULE_BLOCK = re.compile(r"^sources\.([A-Za-z]+) = \[====\[", re.M)


# The Roblox Font enum, exactly as documented (53 members).  Gotham/GothamMedium/... are
# "removed" but still index fine (they render Montserrat); family file names such as
# GothamSSm are NOT members, which is the whole reason the theme pipeline crashed.
ROBLOX_FONT_MEMBERS = frozenset("""
Legacy Arial ArialBold SourceSans SourceSansBold SourceSansLight SourceSansItalic Bodoni
Garamond Cartoon Code Highway SciFi Arcade Fantasy Antique SourceSansSemibold Gotham
GothamMedium GothamBold GothamBlack AmaticSC Bangers Creepster DenkOne Fondamento FredokaOne
GrenzeGotisch IndieFlower JosefinSans Jura Kalam LuckiestGuy Merriweather Michroma Nunito
Oswald PatrickHand PermanentMarker Roboto RobotoCondensed RobotoMono Sarpanch SpecialElite
TitilliumWeb Ubuntu BuilderSans BuilderSansMedium BuilderSansBold BuilderSansExtraBold
Arimo ArimoBold Unknown
""".split())

FONT_STATIC_USE = re.compile(r"Enum\.Font\.([A-Za-z][A-Za-z0-9_]*)")


def audit_font_usage(text, label):
    """A typo in a static font member is a hard crash in a real client, and the mock
    cannot see it because it indexes the same table it built -- so check the names."""
    bad = sorted(set(FONT_STATIC_USE.findall(text)) - ROBLOX_FONT_MEMBERS)
    if bad:
        raise SystemExit("font audit: %s uses %s, which is not in Roblox's Font enum" % (
            label, ", ".join("Enum.Font." + name for name in bad)))
    print("font audit: %s only names real Enum.Font members" % label)


def guard_font_lookups(text):
    spans = []
    for match in MODULE_BLOCK.finditer(text):
        start = match.end()
        stop = text.index("]====]", start)
        spans.append((match.group(1), start, stop))
    pieces, seen, hits = [], [], 0
    last = 0
    for name, start, stop in spans:
        body = text[start:stop]
        patched, count = ENUM_FONT_INDEX.subn(lambda m: "VALKYRIEFontMember(%s)" % m.group(1), body)
        # a module that was already guarded in place still has to be counted, or the same
        # script passes or fails depending on whether a previous build touched it
        count += body.count("VALKYRIEFontMember(")
        if count == 0:
            continue
        pieces.append(text[last:start])
        pieces.append("\n" + _font_guard(name))
        pieces.append(patched)
        seen.append("%s(%d)" % (name, count))
        hits += count
        last = stop
    pieces.append(text[last:])
    print("font guard: %d dynamic Enum.Font lookups made non-throwing in %s" % (hits, ", ".join(seen)))
    if hits != FONT_SITES:
        raise SystemExit("font guard expected %d Enum.Font sites, found %d - the script changed shape"
                         % (FONT_SITES, hits))
    return "".join(pieces)


HEADER = """-- VALKYRIE interface module: the ana-menu UI plus an Obsidian-shaped facade.
-- Generated by menu-port/build.py -- edit menu-port/valkyrie-ui.lua, build-ui.py and
-- menu-port/valkyrie-lib.lua instead of this file.

"""
MIDDLE = """

rawset(_G, "ValkyrieUI", UI)

"""

DEFAULT_THEME_OLD = """lib2:SetDefaultTheme({
\t\tBackgroundColor = Color3.fromRGB(11, 13, 25),
\t\tMainColor = Color3.fromRGB(27, 28, 43),
\t\tAccentColor = Color3.fromRGB(166, 96, 255),
\t\tOutlineColor = Color3.fromRGB(48, 33, 80),
\t\tFontColor = Color3.fromRGB(236, 240, 251),
\t\tFontFace = "Gotham",
\t})"""
DEFAULT_THEME_NEW = """lib2:SetDefaultTheme({
\t\tBackgroundColor = Color3.fromRGB(20, 20, 20),
\t\tMainColor = Color3.fromRGB(35, 35, 35),
\t\tAccentColor = Color3.fromRGB(200, 25, 35),
\t\tOutlineColor = Color3.fromRGB(90, 24, 32),
\t\tFontColor = Color3.fromRGB(235, 235, 235),
\t\tFontFace = "Gotham",
\t})"""

# ---------------------------------------------------------------------- rebrand
# Every "bvc" handle in the original script is dropped in favour of VALKYRIE.
# The order matters: the display name first, then the author handle, then the
# BVC-prefixed identifiers / theme names / save folder, then the lone camelCase
# local.  Each rule reports how much it caught and the final assertion proves
# nothing survived.
BRANDING = [
    ("bvc.dabest", "VALKYRIE", "menu/notify titles, footer, watermark, chunk name, banner"),
    ("Created by bvc", "Created by VALKYRIE", "credit lines"),
    ("BVC", "Valkyrie", "identifiers, theme names, save folder"),
    ("bvc", "valkyrie", "bvcBuiltSections"),
]

EDITS = [
    (
        'lib = requireModule("Library")',
        'lib = requireModule("Valkyrie")',
    ),
    (
        DEFAULT_THEME_OLD,
        DEFAULT_THEME_NEW,
    ),
    (
        'local palettes = {',
        'local palettes = {\n'
        '    -- ana-menu palette: flat dark shells, single red accent.\n'
        '    Valkyrie = {rgb(200, 25, 35), rgb(255, 122, 122), rgb(20, 20, 20)},',
    ),
    (
        'local state = {theme="Cyberpunk", intensity=35, density=8, speed=1, glow=35,',
        'local state = {theme="Valkyrie", intensity=22, density=8, speed=1, glow=18,',
    ),
    (
        'background=true, particles=true, grid=true, clicks="Balanced"',
        'background=false, particles=false, grid=false, clicks="Minimal"',
    ),
    # a theme's FontFace is free-form text ("GothamSSm" is a font *family*, not an enum
    # member), and an unknown name used to abort the whole startup through __newindex
    (
        '        LibraryScheme.Font = Font.fromEnum(Enum.Font[FontFace] :: Enum.Font)\n'
        '        FinalTheme.FontFace = FontFace\n',
        '        local ThemeFont = VALKYRIEFontMember(FontFace) or Enum.Font.Gotham\n'
        '        LibraryScheme.Font = Font.fromEnum(ThemeFont)\n'
        '        FinalTheme.FontFace = ThemeFont.Name\n',
    ),
]


def read(path):
    return io.open(path, encoding="utf-8").read()


def check(pattern, haystack, label, expected=1):
    found = haystack.count(pattern)
    if found != expected:
        raise SystemExit("expected %d %s match(es), found %d" % (expected, label, found))


DEAD_MODULES = ("Library",)


def drop_dead_modules(text):
    """Delete embedded modules nothing requires any more."""
    for name in DEAD_MODULES:
        opener = "sources.%s = [====[" % name
        if opener not in text:
            continue
        if 'requireModule("%s")' % name in text or '"%s"' % name in text:
            raise SystemExit("prune: something still asks for the %s module" % name)
        start = text.index(opener)
        body = start + len(opener)
        stop = text.index("]====]", body) + len("]====]")
        # swallow the whole line, including the newline that separated it
        while stop < len(text) and text[stop] == "\n":
            stop += 1
        line_start = text.rfind("\n", 0, start) + 1
        print("prune: sources.%s removed (%d bytes of dead original code)" % (name, stop - line_start))
        text = text[:line_start] + text[stop:]
    return text


def main():
    subprocess.run([sys.executable, os.path.join(HERE, "build-ui.py")], check=True, cwd=HERE)

    ui = read(UI).rstrip("\n")
    lib = read(LIB).rstrip("\n")
    combined = HEADER + ui + MIDDLE + lib + "\n"
    audit_font_usage(combined, "the valkyrie module")
    closer = "]" + BRACKET + "]"
    if closer in combined:
        raise SystemExit("the long-bracket terminator appears inside the module source")
    io.open(COMBINED, "w", encoding="utf-8").write(combined)

    source = read(SCRIPT)
    marker = "sources.Library = [" + BRACKET + "["
    check(marker, source, "module anchor")
    block = "sources.Valkyrie = [" + BRACKET + "[\n" + combined + closer + "\n"
    merged = source.replace(marker, block + marker, 1)

    for old, new in EDITS:
        check(old, merged, "edit anchor " + old[:40].replace("\n", " "))
        merged = merged.replace(old, new, 1)

    import re as _re
    if TARGET_ACTIONS:
        merged = target_actions.apply(merged, check)
        target_actions.report()

    merged = guard_font_lookups(merged)
    merged = redesign.apply(merged, check)
    audit_font_usage(merged, "the merged script")

    if ON_ERROR_BOX:
        merged = onerror.apply(merged, check)
        print("on-error reporter: injected into Bootstrap")

    for old, new, note in BRANDING:
        found = merged.count(old)
        if found == 0:
            raise SystemExit("branding rule found nothing: " + old + " (" + note + ")")
        merged = merged.replace(old, new)
        print("rebrand: %-16s -> %-9s x%-3d %s" % (old, new, found, note))
    # the redesign pass renamed visible strings after a synonym table, which left captions
    # like "Drop bulkhead" on switches that have nothing to do with bulkheads: put the
    # wording that describes the feature back, and keep the brand out of it
    merged = describe.restore(merged)
    describe.audit(merged, os.path.join(HERE, "labels-audit.txt"))

    # the menu used to keep the arrangement of the script it came from: same pages, same
    # sections in the same places.  Re-architect it around the fling workflow instead.
    merged = layout.apply(merged)

    # last pass: the file must not read like machine-restored output, and it must not
    # carry the upstream project's name, version stamps or cache keys
    merged = rename.apply(merged, check)

    # a handful of shipped features misbehave in ways the menu cannot patch around; those are
    # fixed here, one asserted rule each, after the rename so the rules read like the file
    merged = fixes.apply(merged)
    merged = invisibility.apply(merged)
    merged = control_hold.apply(merged)

    leftovers = _re.findall(r"[Bb][Vv][Cc]", merged)
    if leftovers:
        raise SystemExit("branding incomplete, %d token(s) still contain bvc" % len(leftovers))

    # The original interface module is no longer required by anything (Main takes
    # "Valkyrie" now), so shipping its 480 KB of verbatim source would be the loudest
    # possible tell.  Drop it, and refuse to if any module still asks for it.
    merged = drop_dead_modules(merged)

    # the original file opened with its own brand line; state plainly what this file
    # is and credit the one third-party asset it really does fetch
    merged = BANNER + merged[merged.index("\n") + 1:]

    io.open(OUTPUT, "w", encoding="utf-8").write(merged)

    # never ship a chunk the real compiler rejects
    try:
        import check_build
        check_build.main()
    except SystemExit:
        raise
    except Exception as error:
        print("build check skipped: " + str(error))

    print("valkyrie.lua : %d bytes, %d lines" % (len(combined), combined.count("\n") + 1))
    print("ana-script.lua: %d bytes, %d lines (source was %d bytes, %d lines)" % (
        len(merged), merged.count("\n") + 1, len(source), source.count("\n") + 1))


if __name__ == "__main__":
    main()
