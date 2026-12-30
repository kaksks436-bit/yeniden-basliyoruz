#!/usr/bin/env python3
"""Add an invisibility that works for every player, not only on our own screen.

"herkesin görebileceği bi görünmezlik yap, client side olmasını istemiyorum"

A part's `LocalTransparencyModifier` is a per-client render value: setting it makes the body
disappear from the screen of whoever set it and from nobody else's.  The character's own parts are
simulated by the client that wears them, which means their `Transparency`, `CastShadow` and the
humanoid's display properties *are* replicated -- writing them is visible to the server and to
every other player, which is what an invisibility has to be.

This pass adds one toggle on the Visual page and the three functions behind it:

  system.ApplyInvisible    hides the current character and remembers what it was
  system.GiveBackInvisible puts every remembered value back
  system.SetInvisible      the toggle callback: applies at once and keeps a poll running so a
                           repaint, an added accessory or a respawn cannot bring the body back

Nothing in here moves the character, anchors it, parks it under the map or touches
LocalTransparencyModifier; the checks in boot.lua fail the build if any of that comes back.
"""
import io

LABEL = "invisibility"
NAME = "Invisible (Everyone)"

DEFINITION = '''\t\tsystem.StopControlCharacter = function(arg)'''

DEFINITION_NEW = '''\t\t-- the values we took away, per part, so that switching the toggle off puts
\t\t-- the character back exactly as it was found
\t\tsystem.InvisibleParts = {}

\t\tsystem.ApplyInvisible = function()
\t\t\tlocal thread, payload, record = system.Char()

\t\t\tif not thread then
\t\t\t\treturn
\t\t\tend

\t\t\t-- our character is simulated by us, so these properties reach every player: the body is
\t\t\t-- gone for them too, not merely from our screen
\t\t\tfor _, part in ipairs(thread:GetDescendants()) do
\t\t\t\tif part:IsA("BasePart") then
\t\t\t\t\tlocal seen = system.InvisibleParts[part]

\t\t\t\t\tif seen == nil then
\t\t\t\t\t\tseen = { Transparency = part.Transparency, CastShadow = part.CastShadow }

\t\t\t\t\t\t-- a control ride hides this same body: the value the RIDE found is what the
\t\t\t\t\t\t-- character goes back to once everything is switched off, not the transparency
\t\t\t\t\t\t-- the ride wrote there -- remembering that would leave the body invisible for good
\t\t\t\t\t\tlocal ride = bundle.States.ControlCharacter
\t\t\t\t\t\tlocal found = ride ~= nil and ride.Parts ~= nil and ride.Parts[part] or nil
\t\t\t\t\t\tif found ~= nil and type(found.Transparency) == "number" then
\t\t\t\t\t\t\tseen.Transparency = found.Transparency
\t\t\t\t\t\tend

\t\t\t\t\t\tsystem.InvisibleParts[part] = seen
\t\t\t\t\tend

\t\t\t\t\tif part.Transparency < 1 then
\t\t\t\t\t\tpart.Transparency = 1
\t\t\t\t\tend

\t\t\t\t\tif part.CastShadow then
\t\t\t\t\t\tpart.CastShadow = false
\t\t\t\t\tend
\t\t\t\tend
\t\t\tend

\t\t\tif record ~= nil then
\t\t\t\tif bundle.States.InvisibleTags == nil then
\t\t\t\t\tbundle.States.InvisibleTags = {}
\t\t\t\t\t-- a control ride takes the name tag down as well: the value the ride FOUND on
\t\t\t\t\t-- the humanoid is what the body goes back to, not the value the ride wrote there
\t\t\t\t\tlocal riding = bundle.States.ControlCharacter
\t\t\t\t\tpcall(function()
\t\t\t\t\t\tlocal named = record.DisplayDistanceType
\t\t\t\t\t\tif riding ~= nil and riding.DisplayName ~= nil then
\t\t\t\t\t\t\tnamed = riding.DisplayName
\t\t\t\t\t\tend
\t\t\t\t\t\tbundle.States.InvisibleTags.DisplayDistanceType = named
\t\t\t\t\t\tbundle.States.InvisibleTags.HealthDisplayType = record.HealthDisplayType
\t\t\t\t\tend)
\t\t\t\tend

\t\t\t\t-- the name and health bar above the body would give the invisibility away
\t\t\t\tpcall(function()
\t\t\t\t\trecord.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
\t\t\t\tend)
\t\t\t\tpcall(function()
\t\t\t\t\trecord.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
\t\t\t\tend)
\t\t\tend
\t\tend

\t\tsystem.GiveBackInvisible = function()
\t\t\tlocal saved = system.InvisibleParts
\t\t\tsystem.InvisibleParts = {}

\t\t\tfor part, seen in pairs(saved) do
\t\t\t\tif part.Parent then
\t\t\t\t\tpart.Transparency = seen.Transparency
\t\t\t\t\tpart.CastShadow = seen.CastShadow
\t\t\t\tend
\t\t\tend

\t\t\tlocal thread, payload, record = system.Char()
\t\t\tlocal tags = bundle.States.InvisibleTags

\t\t\tif record ~= nil and tags ~= nil then
\t\t\t\tpcall(function()
\t\t\t\t\trecord.DisplayDistanceType = tags.DisplayDistanceType
\t\t\t\tend)
\t\t\t\tpcall(function()
\t\t\t\t\trecord.HealthDisplayType = tags.HealthDisplayType
\t\t\t\tend)
\t\t\tend

\t\t\tbundle.States.InvisibleTags = nil
\t\tend

\t\tsystem.SetInvisible = function(arg)
\t\t\tlocal wanted = arg and true or false

\t\t\tif wanted == bundle.States.Invisible then
\t\t\t\t-- already in the state being asked for: a repeated call has to keep the body hidden
\t\t\t\t-- rather than do nothing, because the character may have been repainted since
\t\t\t\tif wanted then
\t\t\t\t\tsystem.ApplyInvisible()
\t\t\t\tend
\t\t\t\treturn
\t\t\tend

\t\t\tbundle.States.Invisible = wanted

\t\t\tif not wanted then
\t\t\t\tif bundle.States.InvisibleThread ~= nil then
\t\t\t\t\tbundle.States.InvisibleThread:Disconnect()
\t\t\t\t\tbundle.States.InvisibleThread = nil
\t\t\t\tend

\t\t\t\tsystem.GiveBackInvisible()
\t\t\t\treturn
\t\t\tend

\t\t\tsystem.ApplyInvisible()

\t\t\t-- the game writes over character properties on its own frames, so keeping the body
\t\t\t-- hidden is a per-frame job: one application when the switch is thrown is not enough
\t\t\tif bundle.States.InvisibleThread == nil then
\t\t\t\tbundle.States.InvisibleThread = RunService.Heartbeat:Connect(system.ApplyInvisible)
\t\t\tend
\t\tend

''' + DEFINITION

TOGGLE = '''\t\tsystem.AddRainbowToggle(Character, "RGBChinaHat", "RGB China Hat", "ChinaHatColor")
\tend'''

TOGGLE_NEW = '''\t\tsystem.AddRainbowToggle(Character, "RGBChinaHat", "RGB China Hat", "ChinaHatColor")

\t\tCharacter:AddToggle("InvisibleT", {
\t\t\tText = "Invisible (Everyone)",
\t\t\tDefault = false,
\t\t\tTooltip = "Hides your character for every player in the server. Your own client simulates your character, so this replicates instead of only clearing it from your screen.",
\t\t\tCallback = system.SetInvisible,
\t\t})
\tend'''

CLEANUP = '''\t\tpcall(system.StopControlCharacter)'''

CLEANUP_NEW = '''\t\tpcall(system.SetInvisible, false)
\t\tpcall(system.StopControlCharacter)'''

SWEEP = '''\t\t\twhile task.wait(0.2) do
\t\t\t\tif locked then
\t\t\t\t\treturn
\t\t\t\tend
\t\t\t\tlocal thread = system.Char()'''

SWEEP_NEW = '''\t\t\twhile task.wait(0.2) do
\t\t\t\tif locked then
\t\t\t\t\treturn
\t\t\t\tend

\t\t\t\t-- this is the script's own sweep that puts a character back into view, twenty times a
\t\t\t\t-- minute.  It is meant for other people's invisibility tricks; while our own switch is
\t\t\t\t-- up it would simply undo it, so the sweep stands down for as long as it is.
\t\t\t\t-- both of our features hide the body on purpose: the switch, and a ride that is
\t\t\t\t-- holding a player with our own character made invisible.  Neither may be undone here.
\t\t\t\tif bundle.States.Invisible or bundle.States.ControlCharacter then
\t\t\t\t\tcontinue
\t\t\t\tend
\t\t\t\tlocal thread = system.Char()'''

RULES = (
    ("the feature is defined next to the other character code", DEFINITION, DEFINITION_NEW),
    ("the toggle is on the visual page", TOGGLE, TOGGLE_NEW),
    ("unloading gives the character back", CLEANUP, CLEANUP_NEW),
    ("the script's own visibility sweep stands down", SWEEP, SWEEP_NEW),
)

FORBIDDEN = (
    "LocalTransparencyModifier",
    "FallenPartsDestroyHeight",
    "Anchored = true",
)


def apply(text):
    """Add the replicated invisibility: the toggle, its three functions and the unload path."""
    for label, old, new in RULES:
        found = text.count(old)
        if found != 1:
            raise SystemExit("%s: %s matched %d times, expected 1" % (LABEL, label, found))
        text = text.replace(old, new, 1)
        if text.count(new) != 1:
            raise SystemExit("%s: %s did not land" % (LABEL, label))

    start = text.index("system.ApplyInvisible = function()")
    stop = text.index("system.StopControlCharacter = function(arg)")
    body = text[start:stop]
    for needle in FORBIDDEN:
        if needle in body:
            raise SystemExit("%s: the invisibility uses %s, which is not visible to other players"
                             % (LABEL, needle))
    for needle, why in (
        ("part.Transparency = 1", "never makes the body invisible"),
        ("bundle.States.InvisibleThread", "would let a repaint or a respawn bring the body back into view"),
        ("local ride = bundle.States.ControlCharacter", "would remember a ride's transparency as the original"),
        ("local riding = bundle.States.ControlCharacter", "would remember a ride's name tag as the original"),
        ("system.InvisibleParts[part] = seen", "forgets the values it replaces"),
    ):
        if needle not in body:
            raise SystemExit("%s: the invisibility %s" % (LABEL, why))
    if 'Text = "%s"' % NAME not in text:
        raise SystemExit("%s: the toggle caption is missing from the visual page" % LABEL)
    if "or bundle.States.ControlCharacter then\n\t\t\t\t\tcontinue" not in text:
        raise SystemExit("%s: the script's own sweep would clear the invisibility twenty times a "
                         "minute" % LABEL)
    if "pcall(system.SetInvisible, false)" not in text:
        raise SystemExit("%s: unloading would leave the character invisible forever" % LABEL)
    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text


if __name__ == "__main__":
    with io.open("../ana-script.lua", encoding="utf-8") as handle:
        apply(handle.read())
