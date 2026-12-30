#!/usr/bin/env python3
"""Behaviour fixes to the script's own code, applied after the rename pass.

The port has always been an interface port: `script` decides what the features do.  These are
the exceptions -- cases where the shipped feature itself misbehaves in a way the user reported
and the fix belongs to the feature, not to the menu.  Each rule has to fire exactly once, so a
rule that stops matching after an upstream change fails the build instead of shipping the bug
back.

  control object   the ridden body is parked out of sight, the bind stops what it started,
                   and a momentary loss of ownership no longer ends the ride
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
# The park spot is now below the map instead of below the target: at least 250 studs under the
# body being ridden, never closer than 40 studs to FallenPartsDestroyHeight (so the character
# survives to be returned), and anchored so it cannot fall out of the world while waiting.  Its
# parts are also made locally transparent, and everything is put back on the way out.
CONTROL_STOW = '''\t\t\tcurrentCamera.CameraSubject = humanoid

\t\t\t-- the ridden body stays out of sight: below the map rather than below the target, so
\t\t\t-- a grab, a fling or a thrash cannot lift our own character into the frame
\t\t\tlocal function stow()
\t\t\t\tlocal floor = -500
\t\t\t\t-- the game moves the kill plane around and the host may answer with anything, so
\t\t\t\t-- only a sane one is worth parking against
\t\t\t\tpcall(function()
\t\t\t\t\tlocal plane = tonumber(workspace.FallenPartsDestroyHeight)
\t\t\t\t\tif plane ~= nil and plane < 0 and plane > -20000 then
\t\t\t\t\t\tfloor = plane
\t\t\t\t\tend
\t\t\t\tend)
\t\t\t\tlocal target = humanoidRootPart.Position
\t\t\t\tlocal depth = math.max(math.min(target.Y - 250, floor + 120), floor + 40)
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
\t\t\t\t\t\tAnchored = ticket.Anchored, LocallyHidden = ticket.LocalTransparencyModifier,
\t\t\t\t\t}
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\telse
\t\t\t\t\t\t-- our own body is not on screen while we are in someone else's
\t\t\t\t\t\tpcall(function()
\t\t\t\t\t\t\tticket.LocalTransparencyModifier = 1
\t\t\t\t\t\tend)
\t\t\t\t\tend'''

CONTROL_MEASURE_OLD = '''\t\t\t\t\tcontrolCharacter.Parts[ticket] = { CanCollide = ticket.CanCollide, CanQuery = ticket.CanQuery }
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\tend'''

CONTROL_RESTORE = '''\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery
\t\t\t\t\tpcall(function()
\t\t\t\t\t\tk.LocalTransparencyModifier = thread.LocallyHidden or 0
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
    ("control object: the ridden body is stowed below the map", CONTROL_STOW_OLD, CONTROL_STOW),
    ("control object: every frame re-stows it, not ten studs under the target",
     CONTROL_LOOP_OLD, CONTROL_LOOP),
    ("control object: the local character is hidden while control lasts",
     CONTROL_MEASURE_OLD, CONTROL_MEASURE),
    ("control object: hiding and anchoring are undone on the way out",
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
    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text
