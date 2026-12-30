#!/usr/bin/env python3
"""Behaviour fixes to the script's own code, applied after the rename pass.

The port has always been an interface port: `script` decides what the features do.  These are
the exceptions -- cases where the shipped feature itself misbehaves in a way the user reported
and the fix belongs to the feature, not to the menu.  Each rule has to fire exactly once, so a
rule that stops matching after an upstream change fails the build instead of shipping the bug
back.

  control object   the ride keeps holding the target, stays within reach of everything else the
                   script does, and hides our own character with a property every player sees
"""

LABEL = "script fixes"

# --------------------------------------------------------------------------- control object
# "eski control object kullanak ... hem arada karakteri bırakıyo hemde başka şeyleri tutamıyorum"
#
# Getting the riding body out of sight was tried two ways and both of them broke something:
#
#   LocalTransparencyModifier -- hides the body on our own screen only, so every other player
#                                still saw it ("herkesde görünmememiz lazım").  Never used here.
#   parking it under the map -- invisible for everyone, but it also moved us out of reach of the
#                                script's own grab machinery: SNO only takes a body within 31
#                                studs, the auto clicker works at 20, and a body below the map is
#                                what the game's void checks delete.  Nothing else could be held
#                                any more and the ride kept falling over.
#
# So the geometry goes back to what the original did -- our root trails the ridden body, ten
# studs under it, which is precisely the distance those ownership checks expect -- and the hiding
# is done with Transparency instead.  The client simulates its own character, so its parts'
# Transparency is a replicated property: everyone in the server stops seeing us, and we stay
# within arm's reach of whatever we grab next.  The parts remember what they were and get it back
# when the ride ends, so nothing is left behind.
CONTROL_STATE = '''\t\t\t\tAutoRotate = humanoid.AutoRotate,
\t\t\t\tParts = {},'''

CONTROL_STATE_NEW = '''\t\t\t\tAutoRotate = humanoid.AutoRotate,
\t\t\t\tDisplayName = record.DisplayDistanceType,
\t\t\t\tParts = {},
\t\t\t\tOurs = {},'''

CONTROL_MEASURE = '''\t\t\t\t\tcontrolCharacter.Parts[ticket] = { CanCollide = ticket.CanCollide, CanQuery = ticket.CanQuery }
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\tend'''

CONTROL_MEASURE_NEW = '''\t\t\t\t\tcontrolCharacter.Parts[ticket] = {
\t\t\t\t\t\tCanCollide = ticket.CanCollide, CanQuery = ticket.CanQuery,
\t\t\t\t\t\tTransparency = ticket.Transparency,
\t\t\t\t\t}
\t\t\t\t\tticket.CanCollide = false

\t\t\t\t\tif request then
\t\t\t\t\t\tticket.CanQuery = false
\t\t\t\t\telse
\t\t\t\t\t\t-- ours, and only ours: the body we ride from is made invisible with a property
\t\t\t\t\t\t-- that replicates, because the client is the one simulating its own character.
\t\t\t\t\t\t-- LocalTransparencyModifier is deliberately nowhere in here -- it hides the body
\t\t\t\t\t\t-- on our screen only and every other player keeps seeing us.
\t\t\t\t\t\ttable.insert(controlCharacter.Ours, ticket)
\t\t\t\t\t\tticket.Transparency = 1
\t\t\t\t\tend'''

CONTROL_CONCEAL = '''\t\t\tcurrentCamera.CameraSubject = humanoid

\t\t\tcontrolCharacter.JumpConnection = UserInputService.JumpRequest:Connect(function()'''

CONTROL_CONCEAL_NEW = '''\t\t\tcurrentCamera.CameraSubject = humanoid

\t\t\t-- the riding body is left where the original put it -- just under the target, which is
\t\t\t-- what keeps every reach check happy -- and it is hidden by a property that reaches the
\t\t\t-- server rather than by walking away.  Put back on every frame, because a game that
\t\t\t-- repaints its characters would otherwise bring us back into view mid-ride.
\t\t\tlocal function conceal()
\t\t\t\tfor _, ticket in ipairs(controlCharacter.Ours) do
\t\t\t\t\tif ticket.Transparency ~= 1 then
\t\t\t\t\t\tticket.Transparency = 1
\t\t\t\t\tend
\t\t\t\tend

\t\t\t\tpcall(function()
\t\t\t\t\trecord.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
\t\t\t\tend)
\t\t\tend
\t\t\tconceal()

\t\t\tcontrolCharacter.JumpConnection = UserInputService.JumpRequest:Connect(function()'''

CONTROL_LOOP = '''\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)'''

CONTROL_LOOP_NEW = '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)'''

CONTROL_RESTORE = '''\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery'''

CONTROL_RESTORE_NEW = '''\t\t\t\t\tk.CanCollide = thread.CanCollide
\t\t\t\t\tk.CanQuery = thread.CanQuery
\t\t\t\t\tk.Transparency = thread.Transparency'''

CONTROL_SHOWN = '''\t\t\tif controlCharacter.Humanoid.Parent then
\t\t\t\tcontrolCharacter.Humanoid:Move(Vector3.zero, false)
\t\t\t\tcontrolCharacter.Humanoid.Jump = false
\t\t\t\tcontrolCharacter.Humanoid.AutoRotate = controlCharacter.AutoRotate
\t\t\tend'''

CONTROL_SHOWN_NEW = '''\t\t\tif controlCharacter.Humanoid.Parent then
\t\t\t\tcontrolCharacter.Humanoid:Move(Vector3.zero, false)
\t\t\t\tcontrolCharacter.Humanoid.Jump = false
\t\t\t\tcontrolCharacter.Humanoid.AutoRotate = controlCharacter.AutoRotate
\t\t\tend

\t\t\t-- our own character is visible and named again, exactly as it was before the ride
\t\t\tif controlCharacter.LocalHumanoid.Parent then
\t\t\t\tpcall(function()
\t\t\t\t\tcontrolCharacter.LocalHumanoid.DisplayDistanceType = controlCharacter.DisplayName
\t\t\t\tend)
\t\t\tend'''

# "tuttu sanıyordum, arada bırakıyor"
#
# Taking the body takes up to 0.65 s: the ride asks the game for it, waits, and only then starts
# driving.  A second press inside that window used to run straight into the "already riding
# someone" branch and stop the ride that was about to begin -- a double tap, or a key that repeats
# while it is held, killed the control on itself.  Starting up is now a state of its own: a press
# during it is ignored instead of cancelling, and once the ride is actually driving the same press
# stops it, as the label promises.
CONTROL_STARTING = '''\t\t\t\tDisplayName = record.DisplayDistanceType,
\t\t\t\tParts = {},
\t\t\t\tOurs = {},'''

CONTROL_STARTING_NEW = '''\t\t\t\tDisplayName = record.DisplayDistanceType,
\t\t\t\tParts = {},
\t\t\t\tOurs = {},
\t\t\t\tStarting = true,'''

CONTROL_EARLY = '''\t\t\tif bundle.States.ControlCharacter then
\t\t\t\tsystem.StopControlCharacter()
\t\t\t\treturn
\t\t\tend'''

CONTROL_EARLY_NEW = '''\t\t\tif bundle.States.ControlCharacter then
\t\t\t\t-- still asking the game for the body: a press in this window is the same press that
\t\t\t\t-- started it arriving twice, not a request to stop
\t\t\t\tif not bundle.States.ControlCharacter.Starting then
\t\t\t\t\tsystem.StopControlCharacter()
\t\t\t\tend
\t\t\t\treturn
\t\t\tend'''

CONTROL_DRIVING = '''\t\t\tlocal function measure(params, request)'''

CONTROL_DRIVING_NEW = '''\t\t\t-- the ride is driving now: from here on the same key stops it
\t\t\tcontrolCharacter.Starting = false

\t\t\tlocal function measure(params, request)'''

# "tekrar T'ye bastığımda kontrolü durdursun"
#
# The ride holds a render loop until it ends, and the bind called it from inside the key handler,
# so that handler never returned: the picker kept its "already firing" guard and every later press
# of the same key was swallowed.  Started on its own thread the handler returns, and the bind
# behaves like the toggle its label promises.
CONTROL_BIND = '''\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\tsystem.ControlCharacter(parent2)
\t\t\tend'''

CONTROL_BIND_NEW = '''\t\t\tif parent2 or records.ControllingSomeone then
\t\t\t\t-- the ride runs a render loop until it ends: called from this handler it would keep
\t\t\t\t-- the handler busy and the next press of the same key would never get through
\t\t\t\ttask.spawn(system.ControlCharacter, parent2)
\t\t\tend'''

# "adamı kontrol ediyom kontrol etmeyi bırakıyo"
#
# Every frame the loop asked whether the target's body was ours and, when it was not, spent up to
# 0.2 s of Heartbeats trying to take it back -- and if that failed the ride was over.  The server
# reclaims ownership on every ragdoll, teleport and fling, so a ride rarely lasted.  It now holds
# the target through those moments, re-asks for ownership only every so often (the attempt blocks
# and it holds the ownership lock every other feature needs), and stops for the reasons that
# actually mean something.
CONTROL_HOLD = '''\t\t\tlocal ok, result = pcall(function()
\t\t\t\twhile true do'''

CONTROL_HOLD_NEW = '''\t\t\t-- how many frames the target has been out of our hands so far; the loop
\t\t\t-- below uses it to decide when it is worth asking for the body back
\t\t\tlocal missed = 0

\t\t\tlocal ok, result = pcall(function()
\t\t\t\twhile true do'''

CONTROL_GRAB = '''\t\t\t\t\t\tif not (not system.IsPartOwner(humanoidRootPart) and not system.SNO(humanoidRootPart, 0.2)) then'''

CONTROL_GRAB_NEW = '''\t\t\t\t\t\t\tif not system.IsPartOwner(humanoidRootPart) then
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
    ("control object: the ride remembers its own parts and the name tag",
     CONTROL_STATE, CONTROL_STATE_NEW),
    ("control object: our parts remember their transparency and go invisible for everyone",
     CONTROL_MEASURE, CONTROL_MEASURE_NEW),
    ("control object: the hiding is re-applied while the ride lasts",
     CONTROL_CONCEAL, CONTROL_CONCEAL_NEW),
    ("control object: the ride keeps trailing the target it holds",
     CONTROL_LOOP, CONTROL_LOOP_NEW),
    ("control object: the parts get their transparency back",
     CONTROL_RESTORE, CONTROL_RESTORE_NEW),
    ("control object: the name tag comes back with the body",
     CONTROL_SHOWN, CONTROL_SHOWN_NEW),
    ("control object: a ride that is still starting cannot be cancelled by the same press",
     CONTROL_STARTING, CONTROL_STARTING_NEW),
    ("control object: a press during the hand-over is ignored, not a stop",
     CONTROL_EARLY, CONTROL_EARLY_NEW),
    ("control object: the ride is stoppable from the moment it drives",
     CONTROL_DRIVING, CONTROL_DRIVING_NEW),
    ("control object: the bind can be pressed again to stop the ride",
     CONTROL_BIND, CONTROL_BIND_NEW),
    ("control object: the loop counts the frames it is not holding the target",
     CONTROL_HOLD, CONTROL_HOLD_NEW),
    ("control object: an ownership flicker does not end the ride",
     CONTROL_GRAB, CONTROL_GRAB_NEW),
)


def apply(text):
    """Rewrite the places control object remembers, hides, starts and gives back the body."""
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
    if "CFrame.new(0, -10, 0)" not in body:
        raise SystemExit("control object no longer follows the body it rides, so nothing else is in reach")
    if "ticket.Transparency = 1" not in body:
        raise SystemExit("control object no longer hides the local body for every player")
    if "FallenPartsDestroyHeight" in body:
        raise SystemExit("control object parks the local body against the kill plane again")
    if ".LocalTransparencyModifier" in body or "LocalTransparencyModifier =" in body:
        raise SystemExit("control object still hides the body with a client-side trick")
    for probe, why in (
        ("Starting = true,", "a press that arrives during the hand-over can cancel a ride that is about to run"),
        ("bundle.States.ControlCharacter.Starting", "the same-window guard is not in the stop branch"),
        ("controlCharacter.Starting = false", "the ride is never marked as driving, so it cannot be stopped"),
    ):
        if probe not in body:
            raise SystemExit("control object: " + why)
    if "if not (not system.IsPartOwner(humanoidRootPart) and" in body:
        raise SystemExit("control object still ends the ride on the first ownership flicker")
    if "bundle.States.ControlCharacter = controlCharacter" not in body:
        raise SystemExit("control body region lost its state guard")
    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text
