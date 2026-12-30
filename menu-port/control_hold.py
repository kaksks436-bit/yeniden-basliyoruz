#!/usr/bin/env python3
"""Rename the ride after what it controls and give it a second way of holding.

"control objects ismini control player yap" and "arada control v1.1 yap oda fark olarak
tutmada hani grab & auras sayfasındaki infinite varya o olsun öyle tutsun control edilen
oyuncuları"

The feature has always ridden another player: the caption "Control Objects" described the
code path (it takes the root part) rather than the thing the user is doing, and on the grab
page it sat in a list of object binds where it read as one more object tool.  It is now
"Control Player" everywhere the menu shows it.

The second variant is about the hold.  "Control Player" takes the target's body once, with
system.SNO, and drives it -- the way the original ride did.  The grab & auras page has a
mode called "Infinite" (bundle.Grabs.Infinite) whose whole trick is that it never lets go:

        system.DisableEndGrabEarly()
        while part and child and child.Parent and not locked do
            system.Grab(part)          -- re-fire the grab on every single frame
            RunService.Heartbeat:Wait()
        end
        system.RNO(part)

"Control v1.1" holds the controlled player exactly like that: the game's own end-grab remote
is taken out of the way when the ride starts and the grab is re-fired every frame of it, so a
server that tries to hand the body back mid-ride gets it taken again on the next frame.  Both
variants stay reachable, both share one state, so a ride is never held twice.

Nothing here moves our own body: it still follows the target from the same ten studs below it,
which is what keeps every reach check in the script happy.
"""
import io

LABEL = "control hold"

RIDE_LABEL = "Control Player"
HOLD_LABEL = "Control v1.1"
HOLD_MODE = "Infinite"

SIGNATURE = ("before", '''\t\tsystem.ControlCharacter = function(arg)''')
SIGNATURE_AFTER = '''\t\tsystem.ControlCharacter = function(arg, options)'''

GUARD = ("before", '''\t\t\tif bundle.States.ControlCharacter then
\t\t\t\t-- still asking the game for the body: a press in this window is the same press that
\t\t\t\t-- started it arriving twice, not a request to stop
\t\t\t\tif not bundle.States.ControlCharacter.Starting then
\t\t\t\t\tsystem.StopControlCharacter()
\t\t\t\tend
\t\t\t\treturn
\t\t\tend''')
GUARD_AFTER = '''\t\t\tlocal wanted = type(options) == "table" and options.Mode or "Follow"
\t\t\tlocal running = bundle.States.ControlCharacter

\t\t\tif running then
\t\t\t\tif wanted == running.Mode then
\t\t\t\t\t-- still asking the game for the body: a press in this window is the same press that
\t\t\t\t\t-- started it arriving twice, not a request to stop
\t\t\t\t\tif not running.Starting then
\t\t\t\t\t\tsystem.StopControlCharacter()
\t\t\t\t\tend
\t\t\t\t\treturn
\t\t\t\tend

\t\t\t\t-- asking for the other variant switches the hold instead of refusing it: the body is
\t\t\t\t-- handed back and taken again the way the ride that is starting holds it
\t\t\t\tsystem.StopControlCharacter()
\t\t\tend'''

STATE = ("before", '''\t\t\t\tParts = {},
\t\t\t\tOurs = {},
\t\t\t\tStarting = true,''')
STATE_AFTER = '''\t\t\t\tParts = {},
\t\t\t\tOurs = {},
\t\t\t\tMode = wanted,
\t\t\t\tHolding = wanted == "%s",
\t\t\t\tStarting = true,''' % HOLD_MODE

CLAIM = ("before", '''\t\t\tif not system.SNO(humanoidRootPart) or not controlCharacter.Active or bundle.States.ControlCharacter ~= controlCharacter then''')
CLAIM_AFTER = '''\t\t\t-- "Control v1.1" holds the target the way the grab & auras page holds a part it
\t\t\t-- never lets go of: the game's own end-grab is removed and the grab is re-fired for
\t\t\t-- every frame of the ride, so a server handing the body back loses it again at once
\t\t\tif controlCharacter.Holding then
\t\t\t\tsystem.DisableEndGrabEarly()
\t\t\t\tpcall(system.Grab, humanoidRootPart)
\t\t\tend

\t\t\tif not system.SNO(humanoidRootPart) or not controlCharacter.Active or bundle.States.ControlCharacter ~= controlCharacter then'''

HOLD = ("before", '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)''')
HOLD_AFTER = '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)

\t\t\t\t\t\t\t-- the infinite hold, frame after frame, exactly like bundle.Grabs.Infinite
\t\t\t\t\t\t\tif controlCharacter.Holding then
\t\t\t\t\t\t\t\tpcall(system.Grab, humanoidRootPart)
\t\t\t\t\t\t\tend'''

BINDS = ("before", '''\t\tsystem.AddKeybind(catalog.ControlBinds, "ControlObject", "Control Object", nil, "Press", function()
\t\t\tlocal parent2 = system.GetTarget()
\t\t\tparent2 = parent2 and parent2.Parent

\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\t-- the ride runs a render loop until it ends: called from this handler it would keep
\t\t\t\t-- the handler busy and the next press of the same key would never get through
\t\t\t\ttask.spawn(system.ControlCharacter, parent2)
\t\t\tend
\t\tend)''')
BINDS_AFTER = '''\t\tsystem.AddKeybind(catalog.ControlBinds, "ControlObject", "%s", nil, "Press", function()
\t\t\tlocal parent2 = system.GetTarget()
\t\t\tparent2 = parent2 and parent2.Parent

\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\t-- the ride runs a render loop until it ends: called from this handler it would keep
\t\t\t\t-- the handler busy and the next press of the same key would never get through
\t\t\t\ttask.spawn(system.ControlCharacter, parent2)
\t\t\tend
\t\tend)

\t\tsystem.AddKeybind(catalog.ControlBinds, "ControlObjectHold", "%s", nil, "Press", function()
\t\t\tlocal parent2 = system.GetTarget()
\t\t\tparent2 = parent2 and parent2.Parent

\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\t-- same ride, held the way the grab & auras page's Infinite mode holds a part
\t\t\t\ttask.spawn(system.ControlCharacter, parent2, { Mode = "%s" })
\t\t\tend
\t\tend)''' % (RIDE_LABEL, HOLD_LABEL, HOLD_MODE)

RESTORE = ("before", '''\t\t\tfor k, thread in controlCharacter.Parts, nil, nil do
\t\t\t\tif k.Parent then
\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery
\t\t\t\t\tk.Transparency = thread.Transparency
\t\t\t\tend
\t\t\tend''')
RESTORE_AFTER = '''\t\t\t-- our own parts are only on loan: the "Invisible (Everyone)" switch owns
\t\t\t-- the body\'s transparency while it is up, and handing back the value the ride found
\t\t\t-- there would clear a switch the player never turned off
\t\t\tlocal ours = {}
\t\t\tfor _, part in ipairs(controlCharacter.Ours) do
\t\t\t\tours[part] = true
\t\t\tend

\t\t\tfor k, thread in controlCharacter.Parts, nil, nil do
\t\t\t\tif k.Parent then
\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery
\t\t\t\t\tk.Transparency = (ours[k] and bundle.States.Invisible) and 1 or thread.Transparency
\t\t\t\tend
\t\t\tend'''

RAGDOLL = ("before", '''\t\tsystem.ControlCharacter = function(arg, options)''')
RAGDOLL_AFTER = '''\t\tlocal ridePhysicsState = nil
\t\tpcall(function()
\t\t\tridePhysicsState = Enum.HumanoidStateType.Physics
\t\tend)

\t\t-- Is the body lying in a ragdoll right now?  This game keeps a Ragdolled value inside the
\t\t-- humanoid (system.Ragdoll is written against exactly that), and the plain Roblox answer for
\t\t-- a game that does not is the Physics state.  Anything else is a body the ride drives.
\t\tsystem.IsRagdolled = function(humanoid)
\t\t\tif humanoid == nil then
\t\t\t\treturn false
\t\t\tend

\t\t\tlocal marker = nil
\t\t\tpcall(function()
\t\t\t\tmarker = humanoid:FindFirstChild("Ragdolled")
\t\t\tend)

\t\t\tif marker ~= nil then
\t\t\t\tlocal held = nil
\t\t\t\tpcall(function()
\t\t\t\t\theld = marker.Value
\t\t\t\tend)

\t\t\t\tif held == true or held == 1 then
\t\t\t\t\treturn true
\t\t\t\tend
\t\t\tend

\t\t\tlocal state = nil
\t\t\tpcall(function()
\t\t\t\tstate = humanoid:GetState()
\t\t\tend)

\t\t\treturn ridePhysicsState ~= nil and state == ridePhysicsState
\t\tend

\t\tsystem.ControlCharacter = function(arg, options)'''

REST = ("before", '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false''')
REST_AFTER = '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false

\t\t\t\t\t\t\t-- "adam ragdoll girince infjump gibi bişi oluyo": a ragdolled body is being
\t\t\t\t\t\t\t-- thrown around by the game\'s own constraints, and a CFrame written on top of
\t\t\t\t\t\t\t-- that every single frame is the two forces fighting -- the body pops upward
\t\t\t\t\t\t\t-- once per frame, which is the infinite-jump look.  So nothing is written onto
\t\t\t\t\t\t\t-- a body that is down: no re-levelling, no push, and the endless re-grab waits
\t\t\t\t\t\t\t-- with it.  Our own body stays where it stands instead of being parked ten
\t\t\t\t\t\t\t-- studs under a flying one.  The ride is NOT ended -- the next frame drives
\t\t\t\t\t\t\t-- them again the moment they are back on their feet.
\t\t\t\t\t\t\tif system.IsRagdolled(humanoid) then
\t\t\t\t\t\t\t\thumanoid.Jump = false
\t\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\t\tRunService.Heartbeat:Wait()
\t\t\t\t\t\t\t\tcontinue
\t\t\t\t\t\t\tend'''

PULSE = ("before", '''\t\t\t\tif controlCharacter.Active and humanoid.Parent then
\t\t\t\t\thumanoid.Jump = true
\t\t\t\tend''')
PULSE_AFTER = '''\t\t\t\tif controlCharacter.Active and humanoid.Parent then
\t\t\t\t\t-- the press is queued, not written: a Humanoid.Jump left standing is the classic
\t\t\t\t\t-- infinite jump, and a body that cannot jump (ragdolled, mid-air, dead) never
\t\t\t\t\t-- consumes the flag, so it fires again the moment it touches the ground
\t\t\t\t\tcontrolCharacter.JumpQueued = true
\t\t\t\tend'''

# the drive lines are spliced directly in front of the two lines the ride already opens its
# movement with, and that pair has to be unique: an upstream refactor that moves or copies the
# movement block stops the build instead of arming the flag somewhere else
DRIVE_TAIL = (
    "\t\t\t\t\t\tlocal moveDirection = record.MoveDirection\n"
    "\t\t\t\t\t\t\tlocal ticket = humanoid\n"
)
DRIVE = ("before", DRIVE_TAIL)
DRIVE_AFTER = (
    "\t\t\t\t\t\t-- one press, one jump: the flag is held for exactly one frame of the ride,\n"
    "\t\t\t\t\t\t-- which is what lets the engine start the jump and be done with it\n"
    "\t\t\t\t\t\thumanoid.Jump = controlCharacter.JumpQueued == true\n"
    "\t\t\t\t\t\tcontrolCharacter.JumpQueued = false\n\n"
) + DRIVE_TAIL

RULES = (
    ("the ride takes a hold mode", SIGNATURE, SIGNATURE_AFTER),
    ("the two variants switch between each other", GUARD, GUARD_AFTER),
    ("the ride remembers which hold it is using", STATE, STATE_AFTER),
    ("the infinite hold is armed before the body is taken", CLAIM, CLAIM_AFTER),
    ("the infinite hold is re-fired every frame", HOLD, HOLD_AFTER),
    ("both rides are reachable from the menu", BINDS, BINDS_AFTER),
    ("an ending ride leaves a switched-on invisibility alone", RESTORE, RESTORE_AFTER),
    ("the ride can tell a ragdolled body", RAGDOLL, RAGDOLL_AFTER),
    ("a ragdolled target is left to the game's own forces", REST, REST_AFTER),
    ("a jump press is armed, not stuck", PULSE, PULSE_AFTER),
    ("the ride spends the press on one frame", DRIVE, DRIVE_AFTER),
)

# the hold must not be paid for with our own body: no walking away, no anchoring, no
# client-only tricks -- the same lines invisibility.py refuses to ship
FORBIDDEN = (
    "LocalTransparencyModifier =",
    "FallenPartsDestroyHeight =",
    "Anchored = true",
)

# the old caption, in every shape it took
RETIRED = ("Control Object", "Control Objects")


def apply(text):
    """Rename the ride, add the second hold, and refuse the shapes this must not take."""
    for label, (_, old), new in RULES:
        found = text.count(old)
        if found != 1:
            raise SystemExit("%s: %s matched %d times, expected 1" % (LABEL, label, found))
        text = text.replace(old, new, 1)
        if text.count(new) != 1:
            raise SystemExit("%s: %s did not land" % (LABEL, label))

    for caption in RETIRED:
        if '"%s"' % caption in text:
            raise SystemExit("%s: the menu still carries the caption %r" % (LABEL, caption))

    for needle, why in (
        ('system.AddKeybind(catalog.ControlBinds, "ControlObject", "%s"' % RIDE_LABEL,
         "the ride is not captioned in the keybind list"),
        ('system.AddKeybind(catalog.ControlBinds, "ControlObjectHold", "%s"' % HOLD_LABEL,
         "the infinite hold is not offered as its own bind"),
        ('["%s"]' % RIDE_LABEL, "the methods list cannot dispatch the ride"),
        ('["%s"]' % HOLD_LABEL, "the methods list cannot dispatch the infinite hold"),
        ("Mode = wanted", "a ride does not record the hold it was asked for"),
        ("controlCharacter.Holding then", "nothing ever uses the recorded hold"),
        ("system.IsRagdolled(humanoid) then", "a ragdolled target is driven on top of its own forces"),
        ("humanoid.Jump = controlCharacter.JumpQueued == true", "the jump flag is left on the body"),
        ('payload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)',
         "the riding body no longer follows the target from where the ride needs to be"),
    ):
        if needle not in text:
            raise SystemExit("%s: %s" % (LABEL, why))

    start = text.index("system.ControlCharacter = function(arg, options)")
    stop = text.index("\n\t\tsystem.", start)
    body = text[start:stop]
    for needle in FORBIDDEN:
        if needle in body:
            raise SystemExit("%s: the ride uses %s, which is not how a ride should hold"
                             % (LABEL, needle))
    if "humanoid.Jump = true" in body:
        raise SystemExit("%s: the ride leaves the jump flag set, which is an infinite jump" % LABEL)
    if "continue" not in text[text.index("if system.IsRagdolled(humanoid) then"):]:
        raise SystemExit("%s: resting on a ragdoll would end the ride instead of waiting it out"
                         % LABEL)
    if body.count("pcall(system.Grab, humanoidRootPart)") < 2:
        raise SystemExit("%s: the infinite hold has to be fired at the start and on every frame"
                         % LABEL)

    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text


if __name__ == "__main__":
    with io.open("../ana-script.lua", encoding="utf-8") as handle:
        apply(handle.read())
