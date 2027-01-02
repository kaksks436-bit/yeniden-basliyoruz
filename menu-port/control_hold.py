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
\t\t\t\t-- an object already in the slot stays there; the ride waits for it to be let go
\t\t\t\tif not system.HoldBusy(humanoidRootPart) then
\t\t\t\t\tcontrolCharacter.Grabbed = humanoidRootPart
\t\t\t\t\tpcall(system.Grab, humanoidRootPart)
\t\t\t\tend
\t\t\tend

\t\t\tif not system.SNO(humanoidRootPart) or not controlCharacter.Active or bundle.States.ControlCharacter ~= controlCharacter then'''

HOLD = ("before", '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)''')
HOLD_AFTER = '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)

\t\t\t\t\t\t\t-- the infinite hold, frame after frame, exactly like bundle.Grabs.Infinite --
\t\t\t\t\t\t\t-- but only while the slot is free: the moment the player picks an object up, the
\t\t\t\t\t\t\t-- ride gives its own grab line back and owns the body for the server again, so the
\t\t\t\t\t\t\t-- object can be held and the ridden player cannot be grabbed a second time
\t\t\t\t\t\t\tif controlCharacter.Holding then
\t\t\t\t\t\t\t\tif system.HoldBusy(humanoidRootPart) then
\t\t\t\t\t\t\t\t\tif controlCharacter.Grabbed then
\t\t\t\t\t\t\t\t\t\tcontrolCharacter.Grabbed = nil
\t\t\t\t\t\t\t\t\t\tpcall(system.RNO, humanoidRootPart)
\t\t\t\t\t\t\t\t\tend
\t\t\t\t\t\t\t\telse
\t\t\t\t\t\t\t\t\tcontrolCharacter.Grabbed = humanoidRootPart
\t\t\t\t\t\t\t\t\tpcall(system.Grab, humanoidRootPart)
\t\t\t\t\t\t\t\tend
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
RAGDOLL_AFTER = '''\t\t-- The game's grab system keeps a single slot: workspace.GrabParts.GrabPart is\n\t\t-- welded to whatever the local player is holding, and system.Grab is only one\n\t\t-- SetNetworkOwner fire.  So a ride that re-fires it every frame takes that slot back for\n\t\t-- itself on every frame, and nothing else in the world can be held: the player grabs the\n\t\t-- body they are riding instead of the object under their hands.  The ride asks this first\n\t\t-- and hands its own line back for as long as the slot belongs to something else.\n\t\tsystem.HoldBusy = function(root)\n\t\t\tlocal grabParts = workspace:FindFirstChild("GrabParts")\n\t\t\tif grabParts == nil then\n\t\t\t\treturn false\n\t\t\tend\n\n\t\t\tlocal grabPart = grabParts:FindFirstChild("GrabPart")\n\t\t\tif grabPart == nil then\n\t\t\t\treturn false\n\t\t\tend\n\n\t\t\tlocal grabWeld = grabPart:FindFirstChildOfClass("WeldConstraint")\n\t\t\tif grabWeld == nil then\n\t\t\t\treturn false\n\t\t\tend\n\n\t\t\tlocal held = grabWeld.Part1\n\t\t\tif held == nil or held.Parent == nil then\n\t\t\t\treturn false\n\t\t\tend\n\n\t\t\treturn held ~= root\n\t\tend\n\n\t\tlocal ridePhysicsState = nil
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

\t\t-- A ragdolled body has no working joints, so it cannot be driven at all: waiting for a
\t\t-- ragdoll to pass is losing the player, not steering them.  Here a ragdoll is the marker
\t\t-- above and the joints the game swapped out for it, so both are put back -- the marker
\t\t-- first, because system.ToggleMotor6D restores nothing while it still says ragdolled, then
\t\t-- the game's own helper when the game has one and the plain joint writes when it does not,
\t\t-- then the state so the Humanoid takes its controls back.  Every step is pcall'd, because
\t\t-- a game that keeps its own grip on the body is answered by the caller, not here.
\t\tsystem.StandTarget = function(character, humanoid)
\t\t\tif humanoid == nil then
\t\t\t\treturn
\t\t\tend

\t\t\tlocal marker = nil
\t\t\tpcall(function()
\t\t\t\tmarker = humanoid:FindFirstChild("Ragdolled")
\t\t\tend)

\t\t\tpcall(function()
\t\t\t\tif marker ~= nil then
\t\t\t\t\tmarker.Value = false
\t\t\t\tend
\t\t\tend)

\t\t\t-- the joints, both ways: the game's own helper where the game has one -- it only works
\t\t\t-- on the rig it was written for -- and the plain writes, which reach a body whose joints
\t\t\t-- live on the limbs instead of on a Torso.
\t\t\tpcall(function()
\t\t\t\tif system.ToggleMotor6D ~= nil and character ~= nil then
\t\t\t\t\tsystem.ToggleMotor6D(character, true, false)
\t\t\t\tend
\t\t\tend)

\t\t\tpcall(function()
\t\t\t\tfor _, part in character:GetChildren() do
\t\t\t\t\tif part:IsA("BasePart") then
\t\t\t\t\t\tfor _, joint in part:GetChildren() do
\t\t\t\t\t\t\tif joint:IsA("Motor6D") then
\t\t\t\t\t\t\t\tjoint.Enabled = true
\t\t\t\t\t\t\telseif joint:IsA("BallSocketConstraint") then
\t\t\t\t\t\t\t\tjoint.Enabled = false
\t\t\t\t\t\t\tend
\t\t\t\t\tend
\t\t\t\tend
\t\t\t\tend
\t\t\tend)

\t\t\t-- and the game's own answer to a ragdoll: this is the remote the script fires to end one,
\t\t\t-- so it is asked along with the rest.  It is the only part of standing a body up that
\t\t\t-- could reach the other players; a server that honours it for its own player only says
\t\t\t-- nothing back, which the ride finds out by looking at the marker again.
\t\t\tpcall(function()
\t\t\t\tlocal events = ReplicatedStorage and ReplicatedStorage:FindFirstChild("CharacterEvents")
\t\t\t\tlocal ended = events and events:FindFirstChild("RagdollRemote")
\t\t\t\tlocal root = character and character:FindFirstChild("HumanoidRootPart")

\t\t\t\tif ended ~= nil and root ~= nil then
\t\t\t\t\tended:FireServer(root, 0)
\t\t\t\tend
\t\t\tend)

\t\t\tpcall(function()
\t\t\t\thumanoid:ChangeState(Enum.HumanoidStateType.Running)
\t\t\tend)
\t\tend

\t\tsystem.ControlCharacter = function(arg, options)'''

REST = ("before", '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false''')
REST_AFTER = '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false

\t\t\t\t\t\t\t-- "adam ragdoll girince infjump gibi bi\u015fi oluyo" and "bu seferde ragdoll
\t\t\t\t\t\t\t-- girince kontrol edemiyoruz" are the same body seen from two sides: a ragdoll
\t\t\t\t\t\t\t-- writes a CFrame over the game's own constraints every frame, which throws the
\t\t\t\t\t\t\t-- player upward once per frame, while writing nothing at all hands them to the
\t\t\t\t\t\t\t-- ragdoll and loses the ride.  So the ride stands them up and keeps driving.
\t\t\t\t\t\t\t-- Only a ragdoll the game refuses to give back is waited out -- that one body is
\t\t\t\t\t\t\t-- genuinely being thrown around, and writing onto it is the launch.  Nothing is
\t\t\t\t\t\t\t-- pushed, nothing is re-grabbed, our own body is not parked under a flying one,
\t\t\t\t\t\t\t-- and the ride is not ended either: it takes them back the frame they are up.
\t\t\t\t\t\t\tif system.IsRagdolled(humanoid) then
\t\t\t\t\t\t\t\tlocal downFor = (controlCharacter.DownFor or 0) + 1
\t\t\t\t\t\t\t\tcontrolCharacter.DownFor = downFor

\t\t\t\t\t\t\t\t-- once for the ragdoll, then again every quarter second in case the game
\t\t\t\t\t\t\t\t-- only stands the body up for the frame it was asked
\t\t\t\t\t\t\t\tif downFor == 1 or downFor % 20 == 0 then
\t\t\t\t\t\t\t\t\tsystem.StandTarget(humanoid.Parent, humanoid)
\t\t\t\t\t\t\t\tend

\t\t\t\t\t\t\t\thumanoid.Jump = false
\t\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\t\tRunService.Heartbeat:Wait()

\t\t\t\t\t\t\t\tif system.IsRagdolled(humanoid) then
\t\t\t\t\t\t\t\t\tcontinue
\t\t\t\t\t\t\t\tend
\t\t\t\t\t\t\tend
\t\t\t\t\t\t\tcontrolCharacter.DownFor = nil'''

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

# the ride's ownership ask reaches into the game's own grab: system.SNO re-fires system.Grab
# from inside itself while the body is not ours, so it takes the single slot back off whatever
# the player is holding -- every twentieth frame, which is how an object still never stayed
# in the player's hands while a ride was running
YIELD = ('before', '''\t\t\t\t\t\t\tif missed % 20 == 1 then''')
YIELD_AFTER = '''\t\t\t\t\t\t\t-- and not while the slot belongs to something else: asking for the body back
\t\t\t\t\t\t\t-- reaches into the game's own grab, which would tear the object out of the
\t\t\t\t\t\t\t-- player's hands on the very frame they picked it up
\t\t\t\t\t\t\tif missed % 20 == 1 and not system.HoldBusy(humanoidRootPart) then'''

# a ridden body is held by the game's own grab weld, and the engine reads a welded humanoid
# as sitting on something: the Seated state is what drives the animation, so the target
# looked seated the whole ride and only walked while a jump forced another state
SEAT = ('before', '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false''')
SEAT_AFTER = '''\t\t\t\t\t\t\tcurrentCamera.CameraSubject = humanoid
\t\t\t\t\t\t\thumanoid.Sit = false

\t\t\t\t\t\t\t-- \u201eoyuncu hep oturuyo g\u00f6z\u00fck\u00fcyo ... y\u00fcr\u00fcyo gibi g\u00f6sterebilir misin\u201d: a body
\t\t\t\t\t\t\t-- the game holds with a grab weld is treated by the engine as sitting on
\t\t\t\t\t\t\t-- something, and the Seated state is what the animation controller plays off
\t\t\t\t\t\t\t-- -- which is exactly why a jump showed a walking player for a second and a
\t\t\t\t\t\t\t-- half before the state pulled them back down.  The ride refuses the state for
\t\t\t\t\t\t\t-- as long as it rides, once, and only for as long as it rides.
\t\t\t\t\t\t\tif controlCharacter.SeatOff == nil then
\t\t\t\t\t\t\t\tcontrolCharacter.SeatOff = true
\t\t\t\t\t\t\t\tpcall(function()
\t\t\t\t\t\t\t\t\thumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
\t\t\t\t\t\t\t\tend)
\t\t\t\t\t\t\tend
\t\t\t\t\t\t\t-- a body already in the seated pose is stood out of it, and only while it is
\t\t\t\t\t\t\t-- actually seated: a target that is walking is never pushed
\t\t\t\t\t\t\tif humanoid.Sit or humanoid:GetState() == Enum.HumanoidStateType.Seated then
\t\t\t\t\t\t\t\thumanoid.Sit = false
\t\t\t\t\t\t\t\tpcall(humanoid.ChangeState, humanoid, Enum.HumanoidStateType.Running)
\t\t\t\t\t\t\tend'''

# and the refusal is on loan: ending the ride gives the state back
GIVEBACK = ('before', '''\t\t\t\tcontrolCharacter.Humanoid:Move(Vector3.zero, false)''')
GIVEBACK_AFTER = '''\t\t\t\t-- the refusal was ours and only for the ride: a player who is given back has to be
\t\t\t\t-- able to sit in a chair again
\t\t\t\tif controlCharacter.SeatOff then
\t\t\t\t\tcontrolCharacter.SeatOff = nil
\t\t\t\t\tpcall(function()
\t\t\t\t\t\tcontrolCharacter.Humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
\t\t\t\t\tend)
\t\t\t\tend

\t\t\t\tcontrolCharacter.Humanoid:Move(Vector3.zero, false)'''

# a shape-shifting game puts new limbs on the body it is wearing after the ride started; the
# ride noclied only the parts it found at the claim, so the rest stayed solid and the physics
# correction vibrated the riding body a few centimetres up and down, forever, which is what the
# player sees as a chicken that will not stop hopping
ADOPT = ('before', '''\t\t\tmeasure(thread, false)
\t\t\tmeasure(arg, true)
\t\t\thumanoid.AutoRotate = false''')
ADOPT_AFTER = '''\t\t\tmeasure(thread, false)
\t\t\tmeasure(arg, true)
\t\t\t-- A body can grow new parts while the ride runs: this game dresses the player as a
\t\t\t-- chicken, and the costume's limbs are not there when the ride records the body it
\t\t\t-- hides and noclips.  Those new parts stay solid, and a body parked ten studs under
\t\t\t-- another one gets shoved back up by the physics correction on every step -- a small
\t\t\t-- endless vibration, which is exactly what the player's own anti-fling switch removes
\t\t\t-- by turning collisions off.  So anything that arrived since is adopted here, on loan
\t\t\t-- like the rest: recorded with the value it was found at and given back at the end.
\t\t\tlocal function adoptShapes(model, ours)
\t\t\t\tfor _, part in ipairs(model:GetDescendants()) do
\t\t\t\t\tif part:IsA(\"BasePart\") and part.Parent and controlCharacter.Parts[part] == nil then
\t\t\t\t\t\tcontrolCharacter.Parts[part] = {
\t\t\t\t\t\t\tCanCollide = part.CanCollide, CanQuery = part.CanQuery,
\t\t\t\t\t\t\tTransparency = part.Transparency,
\t\t\t\t\t\t}
\t\t\t\t\t\tpart.CanCollide = false

\t\t\t\t\t\tif ours then
\t\t\t\t\t\t\ttable.insert(controlCharacter.Ours, part)
\t\t\t\t\t\t\tpart.Transparency = 1
\t\t\t\t\t\telse
\t\t\t\t\t\t\tpart.CanQuery = false
\t\t\t\t\t\tend
\t\t\t\t\tend
\t\t\t\tend
\t\t\tend
\t\t\thumanoid.AutoRotate = false'''

SHAPE = ('before', '''\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)''')
SHAPE_AFTER = '''\t\t\t\t\t\t\t-- looked for on a quarter second, not every frame: a costume swap is a slow
\t\t\t\t\t\t\t-- event and the walk over every part of two characters is not free
\t\t\t\t\t\t\tif controlCharacter.Shape == nil or controlCharacter.Shape <= 0 then
\t\t\t\t\t\t\t\tcontrolCharacter.Shape = 20
\t\t\t\t\t\t\t\tadoptShapes(thread, true)
\t\t\t\t\t\t\t\tadoptShapes(arg, false)
\t\t\t\t\t\t\telse
\t\t\t\t\t\t\t\tcontrolCharacter.Shape = controlCharacter.Shape - 1
\t\t\t\t\t\t\tend
\t\t\t\t\t\t\tconceal()
\t\t\t\t\t\t\tpayload.CFrame = humanoidRootPart.CFrame * CFrame.new(0, -10, 0)'''

GIVENBACK = ('before', '''\t\t\tfor k, thread in controlCharacter.Parts, nil, nil do
\t\t\t\tif k.Parent then
\t\t\t\t\tk.CanCollide = thread.CanCollide''')
GIVENBACK_AFTER = '''\t\t\t-- every part the ride ever took -- including a costume's limbs that arrived after it
\t\t\t-- started -- is handed back with the value it was found at
\t\t\tfor k, thread in controlCharacter.Parts, nil, nil do
\t\t\t\tif k.Parent then
\t\t\t\t\tk.CanCollide = thread.CanCollide'''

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
    ("the ride does not take the slot back through ownership either", YIELD, YIELD_AFTER),
    ("the ride refuses the seated state the grab weld puts the target in", SEAT, SEAT_AFTER),
    ("the seated state is given back with the character", GIVEBACK, GIVEBACK_AFTER),
    ("a body that grows parts mid-ride is noclipped too", ADOPT, ADOPT_AFTER),
    ("the new parts are looked for on a schedule, not every frame", SHAPE, SHAPE_AFTER),
    ("parts that arrived mid-ride are given back as they were found", GIVENBACK, GIVENBACK_AFTER),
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
        ("system.HoldBusy(humanoidRootPart)", "the ride does not look at the grab slot it shares"),
        ("return held ~= root", "the ride does not tell its own line from somebody else's hold"),
        ("pcall(system.RNO, humanoidRootPart)",
         "a yielding ride keeps the grab line it never gave up"),
        ("if missed % 20 == 1 and not system.HoldBusy(humanoidRootPart) then",
         "the ownership ask still reaches into the shared grab slot"),
        ("SetStateEnabled(Enum.HumanoidStateType.Seated, false)",
         "nothing stops the ridden body from looking seated"),
        ("SetStateEnabled(Enum.HumanoidStateType.Seated, true)",
         "the seated state is never given back to a released player"),
        ("local function adoptShapes(model, ours)",
         "a costume that arrives after the ride started is never taken out of the way"),
        ("adoptShapes(thread, true)", "our own new limbs stay solid and visible mid-ride"),
        ("adoptShapes(arg, false)", "the ridden body's new limbs stay solid mid-ride"),
        ("controlCharacter.Shape = 20", "the shape of both bodies would be walked every frame"),
        ("system.IsRagdolled(humanoid) then", "a ragdolled target is driven on top of its own forces"),
        ("system.StandTarget(humanoid.Parent, humanoid)",
         "a ragdolled target is left on the ground instead of stood back up"),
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
    rest = text[text.index("if system.IsRagdolled(humanoid) then"):]
    rest = rest[:rest.index("\n\t\t\t\t\t\t\tlocal lookVector")]
    if "continue" not in rest:
        raise SystemExit("%s: resting on a ragdoll would end the ride instead of waiting it out"
                         % LABEL)
    if rest.count("system.IsRagdolled(humanoid)") < 2:
        raise SystemExit("%s: a body the game still holds down would be driven anyway" % LABEL)
    if "downFor %" not in rest:
        raise SystemExit("%s: standing a target up would be attempted on every single frame"
                         % LABEL)
    if body.count("system.HoldBusy(humanoidRootPart)") < 2:
        raise SystemExit("%s: one of the two grab fires ignores the shared grab slot" % LABEL)
    if body.count("adoptShapes(thread, true)") != 1 or body.count("adoptShapes(arg, false)") != 1:
        raise SystemExit("%s: the mid-ride shape check would run more than once per frame" % LABEL)
    if body.count("if humanoid.Sit or humanoid:GetState()") != 1:
        raise SystemExit("%s: the seated pose would be rewritten on every single frame" % LABEL)
    if body.count("if controlCharacter.SeatOff == nil then") != 1:
        raise SystemExit("%s: the seated state would be refused on every single frame" % LABEL)
    if "if controlCharacter.Grabbed then" not in body:
        raise SystemExit("%s: the ride would hand its grab line back on every frame" % LABEL)
    if body.count("pcall(system.Grab, humanoidRootPart)") < 2:
        raise SystemExit("%s: the infinite hold has to be fired at the start and on every frame"
                         % LABEL)

    print("%s: %d rules fired" % (LABEL, len(RULES)))
    return text


if __name__ == "__main__":
    with io.open("../ana-script.lua", encoding="utf-8") as handle:
        apply(handle.read())
