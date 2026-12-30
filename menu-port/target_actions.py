#!/usr/bin/env python3
"""Target actions: make every player-directed action reachable from one dropdown.

The original script scatters its "do something to another player" actions across
five places -- Target actions (8 methods), Player auras (15), Counter-attack (7),
Toy effects (6) and the Bindings page (7 shortcuts).  The Target actions "Methods"
dropdown only ever offered its own eight, so selecting targets could not delete
limbs, throw someone to the sky, fling, ragdoll, anchor or blob-kick.

This stage
  1. extends that dropdown with every target-capable action,
  2. adds the shared tbl12.TargetExtras table (one body per action, mirroring the
     implementation the other pages already use, so nothing new is invented),
  3. dispatches it from tbl12.ProcessPlayer, which gives the new actions the loop
     queue, the server-side apply button and the per-call pcall for free,
  4. adds a "Limbs to delete" picker for Delete Limbs, plus an "Apply Target
     Methods" keybind so the whole set is reachable from a bind as well.

The dropdown labels and the dispatch table come from one Python list and apply()
asserts they agree, so the two can never drift apart.
"""

# (dropdown label, lua body).  A body is written with relative indentation and runs
# inside function(player); it reuses the script's own tbl12 / tbl14 primitives.
ACTIONS = [
    ("Delete Limbs", 'tbl12.BreakLimb(player, tbl9.TargetedLimbTAct or "All")'),
    ("Delete Legs", 'tbl12.BreakLimb(player, "Legs")'),
    ("Delete Arms", 'tbl12.BreakLimb(player, "Arms")'),
    ("Fling", "tbl12.Fling(player)"),
    ("Oven", "tbl12.MakeBlack(player)"),
    ("Microwave", "tbl12.Microwave(player)"),
    ("Campfire", "tbl12.Campfire(player)"),
    ("Banana Ragdoll", "tbl12.BananaRagdoll(player)"),
    ("Ragdoll", """
\tlocal character = tbl12.Char(player)

\tif character then
\t\ttbl12.Ragdoll(character)
\tend
"""),
    ("Unstick", """
\tlocal character = tbl12.Char(player)

\tif character then
\t\ttbl12.RemoveSticky(character, tbl9.UnstickGrab == "Only Sticked")
\tend
"""),
    ("Grab", """
\tlocal _, root = tbl12.Char(player)

\tif root then
\t\ttbl12.Grab(root)
\tend
"""),
    ("Anchor", """
\tif not tbl7.Anchored[player] then
\t\ttask.spawn(tbl12.SetAnchored, player, true)
\tend
"""),
    ("Teleport to Spawn", """
\tlocal _, root = tbl12.Char(player)

\tif root and tbl12.SNO(root) then
\t\ttbl12.Teleport(root, CFrame.new(0, 100, 0))
\tend
"""),
    ("Sky", """
\tlocal _, root = tbl12.Char(player)

\tif not root or root:FindFirstChild("SkyBV") or not tbl12.SNO(root) then
\t\treturn
\tend
\tlocal bodyVelocity = Instance.new("BodyVelocity")
\tbodyVelocity.Velocity = Vector3.new(0, 50, 0)
\tbodyVelocity.Name = "SkyBV"
\tbodyVelocity.Parent = root

\ttask.spawn(function()
\t\tlocal started = tick()

\t\twhile root.Parent and tick() - started < 2.5 and tbl12.IsPartOwner(root) do
\t\t\ttask.wait()
\t\tend

\t\tif bodyVelocity.Parent then
\t\t\tbodyVelocity:Destroy()
\t\tend

\t\ttbl12.RNO(root)
\tend)
"""),
    # "methods kısmına control ekle, control objects ekle": riding another player is the one
    # action that has to keep running once it starts, so it refuses a second ride (the feature
    # toggles itself off when called again) and gets its own thread -- ControlCharacter holds a
    # render loop until the ride ends, and it must not hold the apply queue with it.
    ("Control Player", """
\tif not tbl7.States.ControlCharacter then
\t\tlocal character = tbl12.Char(player)

\t\tif character then
\t\t\ttask.spawn(tbl12.ControlCharacter, character)
\t\tend
\tend
"""),
    # the same ride held the way the grab & auras page's "Infinite" mode holds a part: the grab
    # is re-fired on every frame of the ride so the target cannot be handed back mid-ride.
    # ("arada control v1.1 yap oda fark olarak tutmada ... infinite varya o olsun")
    ("Control v1.1", """
\tlocal running = tbl7.States.ControlCharacter
\tlocal character = tbl12.Char(player)

\tif character and not (running and running.Mode == "Infinite") then
\t\ttask.spawn(tbl12.ControlCharacter, character, { Mode = "Infinite" })
\tend
"""),
]

# the seven the user called useless ("çoğu işe yaramaz gereksiz bunları kaldır"): each one
# either repeats something that stays under a better name (Kick [Slow] beside Kick, Blob-Kill
# beside Kill) or is a blobman aura that belongs on the aura pages rather than in a target
# dropdown.  They are listed here, out of ACTIONS, so the boot harness can assert they are
# really gone instead of trusting a screenshot.
RETIRED_LABELS = [
    "Kick [Slow]", "No Collision", "Blob-Grab", "Blob-Kill", "Blob-Kick", "Blob-Bring",
    "Blob-Follow",
]

LABELS = [label for label, _ in ACTIONS]

# ------------------------------------------------------------------- anchors
# exact text from script (tab indented); each asserted to appear exactly once
DROPDOWN_ANCHOR = '''\t\t\t\t"Delete Seatables",
\t\t\t},
\t\t\tMulti = true,
\t\t\tAllowNull = true,
\t\t\tText = "Methods",
\t\t\tCallback = function(targetMethods)
\t\t\t\ttbl7.TargetMethods = targetMethods
\t\t\tend,
\t\t})
'''

DISPATCH_HEAD = '''\t\t\tif targetMethods["Delete Seatables"] then
\t\t\t\tfn21("Delete Seatables", tbl12.DeleteSeatables)
\t\t\tend
'''
DISPATCH_TAIL = "\t\tend\n"
DISPATCH_ANCHOR = DISPATCH_HEAD + DISPATCH_TAIL

DEFINITION_ANCHOR = "\t\ttbl12.ProcessPlayer = function(arg, arg2, arg3, arg4, arg5)\n"

DEFAULTS_ANCHOR = '\t\t\t\t\t\t\tTargetedLimbTE = "All",\n'

ORIGINAL_LABELS = {"Kick", "Void", "Kill", "Bring", "Destroy Food", "Remove Gucci",
                   "Remove Invisibility", "Delete Seatables"}

TABLE_INDENT = 4          # statements inside function(player)


def indent_body(text, base=TABLE_INDENT):
    raw = text.strip("\n").split("\n")
    widths = [len(line) - len(line.lstrip("\t")) for line in raw if line.strip()]
    margin = min(widths) if widths else 0
    lines = []
    for line in raw:
        stripped = line.strip()
        if not stripped:
            lines.append("")
            continue
        level = len(line) - len(line.lstrip("\t")) - margin
        lines.append("\t" * (base + level) + stripped)
    return "\n".join(lines)


def dropdown_patch():
    patch = DROPDOWN_ANCHOR.replace(
        '\t\t\t\t"Delete Seatables",\n\t\t\t},\n',
        '\t\t\t\t"Delete Seatables",\n'
        '\t\t\t\t-- every other action the script knows how to do to a player:\n'
        '\t\t\t\t-- player auras, counter-attack, toy effects and the bind shortcuts\n'
        + "".join('\t\t\t\t"%s",\n' % name for name in LABELS)
        + "\t\t\t},\n",
    ).replace(
        '\t\t\tAllowNull = true,\n\t\t\tText = "Methods",\n',
        '\t\t\tAllowNull = true,\n'
        '\t\t\tSearchable = true,\n'
        '\t\t\tTooltip = "Everything this script can do to the selected players",\n'
        '\t\t\tText = "Methods",\n',
    )
    return patch + '''
\t\tlocal targetLimbDeps = v20:AddDependencyBox()
\t\ttargetLimbDeps:SetupDependencies({ { options.MethodSettingsTargets, "Delete Limbs" } })
\t\ttargetLimbDeps:AddDivider("Delete Limb Settings")

\t\ttargetLimbDeps:AddDropdown("TargetActionsLimbDD", {
\t\t\tValues = { "Legs", "Arms", "All" },
\t\t\tDefault = 3,
\t\t\tMulti = false,
\t\t\tSearchable = true,
\t\t\tText = "Limbs to delete",
\t\t\tTooltip = "What limbs the Delete Limbs target action breaks",
\t\t\tCallback = function(targetedLimbTAct)
\t\t\t\ttbl9.TargetedLimbTAct = targetedLimbTAct
\t\t\tend,
\t\t})

\t\tlocal function applyTargetMethodsToSelection()
\t\t\ttask.spawn(function()
\t\t\t\tfor _, target in ipairs(tbl12.GetTargets(false, tbl7.SelectedPlayers)) do
\t\t\t\t\ttbl12.ProcessPlayer(target, false, false, false)
\t\t\t\tend
\t\t\tend)
\t\tend

\t\t-- raw elements rather than tbl12.AddKeybind: that helper is defined further down
\t\t-- Main, and this groupbox gets built before it exists
\t\tv20:AddLabel("Apply Target Methods"):AddKeyPicker("ApplyTargetMethodsKey", {
\t\t\tText = "Apply Target Methods",
\t\t\tMode = "Press",
\t\t\tNoUI = true,
\t\t\tCallback = applyTargetMethodsToSelection,
\t\t})

\t\ttbl7.RegisteredKeybinds["Apply Target Methods"] = applyTargetMethodsToSelection
\t\ttable.insert(tbl7.KeybindNames, "Apply Target Methods")
'''


def dispatch_patch():
    return DISPATCH_HEAD + '''
\t\t\t-- VALKYRIE: the full action set, dispatched in a fixed order so a repeated
\t\t\t-- apply is predictable.  Loop/server variants come along for free because
\t\t\t-- fn21 routes through tbl10.Enqueue / pcall exactly like the eight above.
\t\t\tlocal targetExtras = tbl12.TargetExtras
\t\t\tlocal targetExtrasOrder = tbl12.TargetExtrasOrder

\t\t\tif targetExtras and targetExtrasOrder then
\t\t\t\tfor _, targetAction in ipairs(targetExtrasOrder) do
\t\t\t\t\tif targetMethods[targetAction] then
\t\t\t\t\t\tfn21("Target " .. targetAction, targetExtras[targetAction])
\t\t\t\t\tend
\t\t\t\tend
\t\t\tend
''' + DISPATCH_TAIL


def definitions_patch():
    order = ", ".join('"%s"' % name for name in LABELS)
    bodies = []
    for label, body in ACTIONS:
        bodies.append('\t\t\t["%s"] = function(player)\n%s\n\t\t\tend,' % (label, indent_body(body)))
    return '''\t\t-- VALKYRIE: one table holding every action this script can perform against
\t\t-- another player.  Each body copies the implementation already used by the
\t\t-- auras / counter-attack / toy-effect / bindings code, so the same action
\t\t-- behaves identically no matter which page it was reached from.
\t\ttbl12.TargetExtrasOrder = { %s }
\t\ttbl12.TargetExtras = {
%s
\t\t}

''' % (order, "\n".join(bodies)) + DEFINITION_ANCHOR


def apply(merged, check):
    check(DROPDOWN_ANCHOR, merged, "target dropdown anchor")
    check(DISPATCH_ANCHOR, merged, "target dispatch anchor")
    check(DEFINITION_ANCHOR, merged, "ProcessPlayer anchor")
    check(DEFAULTS_ANCHOR, merged, "limb defaults anchor")

    if len(set(LABELS)) != len(LABELS):
        raise SystemExit("target actions: duplicate dropdown label")
    came_back = [label for label in RETIRED_LABELS if label in LABELS]
    if came_back:
        raise SystemExit("target actions: retired labels are back: %s" % ", ".join(came_back))
    clash = ORIGINAL_LABELS.intersection(LABELS)
    if clash:
        raise SystemExit("target actions: label already handled by the original code: %s"
                         % ", ".join(sorted(clash)))
    for label, body in ACTIONS:
        if not any(handle in body for handle in ("tbl12.", "tbl14.", "Instance.new")):
            raise SystemExit("target action %r dispatches to nothing" % label)

    merged = merged.replace(DEFAULTS_ANCHOR,
                            DEFAULTS_ANCHOR + '\t\t\t\t\t\t\tTargetedLimbTAct = "All",\n', 1)
    merged = merged.replace(DROPDOWN_ANCHOR, dropdown_patch(), 1)
    merged = merged.replace(DISPATCH_ANCHOR, dispatch_patch(), 1)
    merged = merged.replace(DEFINITION_ANCHOR, definitions_patch(), 1)

    # belt and braces: every label now has a body and a dispatch entry
    for label in LABELS:
        if merged.count('["%s"] = function(player)' % label) != 1:
            raise SystemExit("target actions: body missing for %r" % label)
    # scoped to what this stage owns: the Methods dropdown and the dispatch table.  Several of
    # these labels are also plain aura names elsewhere in the script ("Kick [Slow]" is a player
    # aura), and those pages were never ours to prune.
    start = merged.index('\t\t\t\t"Delete Seatables",\n')
    stop = merged.index("\n\t\t\t},\n", start)
    order_at = merged.index("tbl12.TargetExtrasOrder = {")
    order_end = merged.index("\n", order_at)
    for label in RETIRED_LABELS:
        in_list = merged.count('"%s",' % label, start, stop)
        in_order = merged.count('"%s"' % label, order_at, order_end)
        in_body = merged.count('["%s"] = function(player)' % label)
        if in_list or in_order or in_body:
            raise SystemExit("target actions: %r is still wired (%d dropdown, %d order, %d body)"
                             % (label, in_list, in_order, in_body))
    if merged.count("tbl12.TargetExtrasOrder = {") != 1:
        raise SystemExit("target actions: order table not inserted")
    return merged


def report():
    print("target actions: %d new labels (8 original + %d = %d total in the Methods list)"
          % (len(LABELS), len(LABELS), len(ORIGINAL_LABELS) + len(LABELS)))
    print("  " + ", ".join(LABELS))
    print("target actions: %d labels retired: %s"
          % (len(RETIRED_LABELS), ", ".join(RETIRED_LABELS)))


if __name__ == "__main__":
    report()
