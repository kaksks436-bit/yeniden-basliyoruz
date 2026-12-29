#!/usr/bin/env python3
"""Behaviour fixes to the script's own code, applied after the rename pass.

The port has always been an interface port: `script` decides what the features do.  These are
the exceptions -- cases where the shipped feature itself misbehaves in a way the user reported
and the fix belongs to the feature, not to the menu.  Each rule has to fire exactly once, so a
rule that stops matching after an upstream change fails the build instead of shipping the bug
back.

  control object   the ridden body no longer trails ten studs under the target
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

RULES = (
    ("control object: the ridden body is stowed below the map", CONTROL_STOW_OLD, CONTROL_STOW),
    ("control object: every frame re-stows it, not ten studs under the target",
     CONTROL_LOOP_OLD, CONTROL_LOOP),
    ("control object: the local character is hidden while control lasts",
     CONTROL_MEASURE_OLD, CONTROL_MEASURE),
    ("control object: hiding and anchoring are undone on the way out",
     CONTROL_RESTORE_OLD, CONTROL_RESTORE),
)


def apply(text):
    """Rewrite the four places control object touches the local character."""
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
    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text
