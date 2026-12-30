#!/usr/bin/env python3
"""Behaviour fixes to the script's own code, applied after the rename pass.

The port has always been an interface port: `script` decides what the features do.  These are
the exceptions -- cases where the shipped feature itself misbehaves in a way the user reported
and the fix belongs to the feature, not to the menu.  Each rule has to fire exactly once, so a
rule that stops matching after an upstream change fails the build instead of shipping the bug
back.

  control object   the ridden body is parked under the map for every player, the bind stops
                   what it started, and a momentary loss of ownership no longer ends the ride
"""

LABEL = "script fixes"

# --------------------------------------------------------------------------- control object
# "kontrol ederken adam çırpınınca bizim karakterimiz yukarı çıkıyor, hiç görünmemesi lazım"
#
# While riding another player the script parks its own character under the body it is driving,
# ten studs below it, on every Heartbeat.  As soon as that target is grabbed, flung or thrashed
# the local character is lifted with it -- straight into the frame, because the camera is
# looking at the target.  It is supposed to be out of sight entirely while control lasts.
#
# The park spot is now below the map instead of below the target, at a fixed depth that always
# stays clear of FallenPartsDestroyHeight (the game moves that plane, and dying in the void is
# what ended the ride), and anchored so it cannot fall out of the world while it waits.  There is
# deliberately no client-side trick in it: "eğer o görünmemezlik client sidesa kaldır, herkesde
# görünmememiz lazım" -- the body is hidden by being under the floor for every player, not by
# LocalTransparencyModifier, which only ever hides it on our own screen.
CONTROL_STOW = '''\t\t\tcurrentCamera.CameraSubject = humanoid

\t\t\t-- the ridden body is put where nobody can see it: under the map, for every player, not
\t\t\t-- merely on our own screen.  It is parked at a fixed depth instead of underneath the
\t\t\t-- target, so a grab, a fling or a thrash cannot lift it back into the frame.
\t\t\tlocal function stow()
\t\t\t\tlocal plane = -500

\t\t\t\t-- the game, and this script's own void features, move that plane around and it is
\t\t\t\t-- regularly not even a number.  Parking below it would destroy the character and
\t\t\t\t-- end the ride, which is what "tutmak bir süre sonra bırakıyo" was, so only a sane
\t\t\t\t-- plane is worth parking against and the spot always stays above it.
\t\t\t\tpcall(function()
\t\t\t\t\tlocal value = tonumber(workspace.FallenPartsDestroyHeight)

\t\t\t\t\tif value ~= nil and value < 0 and value > -20000 then
\t\t\t\t\t\tplane = value
\t\t\t\t\tend
\t\t\t\tend)

\t\t\t\tlocal floor = plane + 40
\t\t\t\tlocal target = humanoidRootPart.Position
\t\t\t\tlocal depth = math.max(-120, floor)

\t\t\t\tif target.Y - 40 < depth then
\t\t\t\t\tdepth = math.max(target.Y - 40, floor)
\t\t\t\tend

\t\t\t\tpayload.Anchored = true
\t\t\t\tpayload.CFrame = CFrame.new(target.X, depth, target.Z)
\t\t\tend
\t\t\tstow()

\t\t\tcontrolCharacter.JumpConnection = UserInputService.JumpRequest:Connect(function()'''

CONTROL_STOW_OLD = '''\t\t\tcurrentCamera.CameraSubject = humanoid

\t\t\tcontrolCharacter.JumpConnection = UserInputService.JumpRequest:Connect(function()'''

CONTROL_LOOP = "\t\t\t\t\t\t\tstow()"
CONTROL_LOOP_OLD = "\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)"

CONTROL_MEASURE = '''\t\t\t\t\tcontrolCharacter.Parts[ticket] = {
\t\t\t\t\t\tCanCollide = ticket.CanCollide, CanQuery = ticket.CanQuery,
\t\t\t\t\t\tAnchored = ticket.Anchored,
\t\t\t\t\t}
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\tend'''

CONTROL_MEASURE_OLD = '''\t\t\t\t\tcontrolCharacter.Parts[ticket] = { CanCollide = ticket.CanCollide, CanQuery = ticket.CanQuery }
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\tend'''

CONTROL_RESTORE = '''\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery

\t\t\t\t\tpcall(function()
\t\t\t\t\t\tk.Anchored = thread.Anchored and true or false
\t\t\t\t\tend)'''

CONTROL_RESTORE_OLD = '''\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery'''

# "tekrar T'ye bastığımda kontrolü durdursun"
#
# The ride holds a render loop until it ends, and the bind called it from inside the key handler,
# so that handler never returned: the picker kept its "already firing" guard and every later press
# of the same key was swallowed.  Started on its own thread the handler returns, and the bind
# behaves like the toggle its label promises.
CONTROL_BIND = '''\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\t-- the ride runs a render loop until it ends: called from this handler it would keep
\t\t\t\t-- the handler busy and the next press of the same key would never get through
\t\t\t\ttask.spawn(system.ControlCharacter, parent2)
\t\t\tend'''

CONTROL_BIND_OLD = '''\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\tsystem.ControlCharacter(parent2)
\t\t\tend'''

# "adamı kontrol ediyom kontrol etmeyi bırakıyo"
#
# Every frame the loop asked whether the target's body was ours and, when it was not, spent up to
# 0.2 s of Heartbeats trying to take it back -- and if that failed the ride was over.  The server
# reclaims ownership on every ragdoll, teleport and fling, so a ride rarely lasted.  It now holds
# the target through those moments, re-asks for ownership only every so often (the attempt blocks),
# and stops for the reasons that actually mean something.
CONTROL_HOLD = '''\t\t\tlocal ok, result = pcall(function()
\t\t\t\twhile true do'''

CONTROL_HOLD_NEW = '''\t\t\t-- how many frames the target has been out of our hands so far; the loop
\t\t\t-- below uses it to decide when it is worth asking for the body back
\t\t\tlocal missed = 0

\t\t\tlocal ok, result = pcall(function()
\t\t\t\twhile true do'''

CONTROL_GRAB = '''\t\t\t\t\t\tif not (not system.IsPartOwner(humanoidRootPart) and not system.SNO(humanoidRootPart, 0.2)) then'''

CONTROL_GRAB_NEW = '''\t\t\t\t\t\tif not system.IsPartOwner(humanoidRootPart) then
\t\t\t\t\t\t\tmissed = missed + 1

\t\t\t\t\t\t\t-- taking the body back is a blocking call, so it is worth asking for now
\t\t\t\t\t\t\t-- and then rather than on every frame of the ride
\t\t\t\t\t\t\tif missed % 20 == 1 then
\t\t\t\t\t\t\t\t-- a failed ownership attempt has no business ending the ride: it reaches
\t\t\t\t\t\t\t\t-- into the game's own parts and can throw on any of them
\t\t\t\t\t\t\t\tpcall(system.SNO, humanoidRootPart, 0.2)
\t\t\t\t\t\t\tend
\t\t\t\t\t\tend

\t\t\t\t\t\t-- the attempt above yields, and the ride can have been ended from the keybind
\t\t\t\t\t\t-- while it was in there, so the state is checked again before driving the body
\t\t\t\t\t\tif controlCharacter.Active and bundle.States.ControlCharacter == controlCharacter then'''

RULES = (
    ("control object: the ridden body is parked under the map, clear of the kill plane",
     CONTROL_STOW_OLD, CONTROL_STOW),
    ("control object: every frame re-parks it, instead of trailing the target",
     CONTROL_LOOP_OLD, CONTROL_LOOP),
    ("control object: the parts remember their anchoring",
     CONTROL_MEASURE_OLD, CONTROL_MEASURE),
    ("control object: the anchoring is undone on the way out",
     CONTROL_RESTORE_OLD, CONTROL_RESTORE),
    ("control object: the bind can be pressed again to stop the ride",
     CONTROL_BIND_OLD, CONTROL_BIND),
    ("control object: the loop counts the frames it is not holding the target",
     CONTROL_HOLD, CONTROL_HOLD_NEW),
    ("control object: an ownership flicker does not end the ride",
     CONTROL_GRAB, CONTROL_GRAB_NEW),
)


def apply(text):
    """Rewrite the places control object parks, hides, starts and keeps the ridden body."""
    for label, old, new in RULES:
        found = text.count(old)
        if found != 1:
            raise SystemExit("%s: %s matched %d times, expected 1" % (LABEL, label, found))
        text = text.replace(old, new, 1)
        if text.count(new) != 1:
            raise SystemExit("%s: %s did not land" % (LABEL, label))
    start = text.index("system.ControlCharacter = function")
    stop = text.find("handles = {", start)
    body = text[start:stop if stop > start else len(text)]
    if "CFrame.new(0, -10, 0)" in body:
        raise SystemExit("control object still parks the local body under the target")
    if "if not (not system.IsPartOwner(humanoidRootPart)" in body:
        raise SystemExit("control object still ends the ride on the first ownership flicker")
    if "LocalTransparencyModifier" in body:
        raise SystemExit("control object still hides the body with a client-side trick")
    if "bundle.States.ControlCharacter = controlCharacter" not in body:
        raise SystemExit("control body region lost its state guard")
    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text
