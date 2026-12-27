-- Boot driver: run the script's real Main exactly the way sources.Bootstrap does,
-- including the cleanup path that wipes the interface when Main throws.
-- Prints the error text that Bootstrap normally only sends to warn().

MOCK_AUTO_STUB = true

-- The script is game-specific: it WaitForChild's a Prison-Life-ish world tree at
-- startup. Seed just enough of it that Main can reach the interface code.
local function seed(parent, name, class)
	local item = Instance.new(class or "Folder")
	item.Name = name
	item.Parent = parent
	return item
end

local Players = game:GetService("Players")
local localPlayer = Players.LocalPlayer
local map = seed(workspace, "Map")
local tweened = seed(map, "AlwaysHereTweenedObjects")
local train = seed(tweened, "Train", "Model")
seed(train, "Prime", "Part")
seed(workspace, "Waypoints")
seed(workspace, "Terrain", "Terrain")
seed(workspace, "Spawns")
local camera = seed(workspace, "CurrentCamera", "Camera")
workspace.CurrentCamera = camera
local character = seed(workspace, localPlayer.Name, "Model")
local humanoid = seed(character, "Humanoid", "Humanoid")
local root = seed(character, "HumanoidRootPart", "Part")
humanoid.MaxHealth = 100
humanoid.Health = 100
root.CFrame = CFrame.new(0, 5, 0)
localPlayer.Character = character

-- two other players so the target pickers and the target actions have something
-- to select, with the character parts the actions look for
local peers = { MockAddPlayer("PeerOne"), MockAddPlayer("PeerTwo") }

print("[boot] world seeded (" .. #Players:GetPlayers() .. " players), running Main the way Bootstrap does")
local ok, result = xpcall(function()
	return requireModule("Main")
end, function(message)
	if debug and debug.traceback then return debug.traceback(tostring(message), 2) end
	return tostring(message)
end)

print("[boot] Main ok: " .. tostring(ok))
if not ok then
	print("[boot] ERROR (this is what warn() would swallow):")
	for _, line in ipairs(string.split(tostring(result):sub(1, 1400), "\n")) do
		print("      | " .. line:sub(1, 190))
	end
	local cleanup = getCleanup()
	print("[boot] cleanup registered: " .. tostring(cleanup ~= nil))
	if cleanup then pcall(cleanup) end
end

-- Instrument the reveal path before the deferred callbacks run, so we can see
-- exactly who shows or hides the window and in what order.
local lib = requireModule("Valkyrie")
local window = lib.Window or _G.__window
visibilityLog = {}
if window ~= nil then
	local realSetVisible = window.SetVisible
	window.SetVisible = function(self, state)
		table.insert(visibilityLog, "SetVisible(" .. tostring(state) .. ")")
		return realSetVisible(self, state)
	end
	local realToggle = window.Toggle
	window.Toggle = function(self, state)
		table.insert(visibilityLog, "Toggle(" .. tostring(state) .. ")")
		return realToggle(self, state)
	end
end

print("[boot] pre-run: building=" .. tostring(lib.ValkyrieBuildingUI)
	.. " finishStartup=" .. type(lib.ValkyrieFinishStartup)
	.. " unloaded=" .. tostring(lib.Unloaded)
	.. " windowVisibleField=" .. tostring(window and window.Visible))

local steps, pending = MockRun(8000)
print("[boot] scheduler: " .. steps .. " ticks, " .. pending .. " threads pending")
print("[boot] visibility calls: " .. #visibilityLog)
for index, entry in ipairs(visibilityLog) do
	if index <= 24 then print("   " .. index .. ". " .. entry) end
end
print("[boot] post-run: finishStartup=" .. type(lib.ValkyrieFinishStartup)
	.. " unloaded=" .. tostring(lib.Unloaded)
	.. " window.Visible=" .. tostring(window and window.Visible))

local menu = MockFind("ScreenGui", "VALKYRIEGUI")
print("[boot] menu ScreenGui: " .. (menu and "present" or "MISSING"))
if menu then
	local main = MockFind("Frame", "MainFrame")
	print("[boot] MainFrame: " .. (main and ("visible=" .. tostring(main.Visible)
		.. " size=" .. tostring(main.Size and main.Size.X.Offset) .. "x"
		.. tostring(main.Size and main.Size.Y.Offset)) or "MISSING"))
	print("[boot] live nodes under the menu: " .. MockDescendants(menu))
end
print("[boot] live instances: " .. MockLiveInstances() .. " | ScreenGuis: " .. MockCount("ScreenGui"))
for _, gui in ipairs(MockAll("ScreenGui")) do
	print("   gui: " .. tostring(gui.Name) .. " children=" .. #gui:GetChildren() .. " descendants=" .. MockDescendants(gui))
end

--------------------------------------------------------------------------- checks
-- the widened Target actions list, the special player dropdowns and the dispatch
local expectations = 0
local failures = 0
local function expect(label, condition, detail)
	expectations = expectations + 1
	if condition then
		print("[boot] ok    " .. label)
	else
		failures = failures + 1
		print("[boot] FAIL  " .. label .. (detail and (" :: " .. tostring(detail)) or ""))
	end
end

local methods = lib.Options and lib.Options.MethodSettingsTargets
local targetPick = lib.Options and lib.Options.TargetDropdown
local limbPicker = lib.Options and lib.Options.TargetActionsLimbDD

local wanted = {
	"Kick", "Void", "Kill", "Bring", "Destroy Food", "Remove Gucci", "Remove Invisibility",
	"Delete Seatables", "Delete Limbs", "Delete Legs", "Delete Arms", "Fling", "Sky",
	"Ragdoll", "Banana Ragdoll", "Grab", "Anchor", "Unstick", "Teleport to Spawn",
	"Kick [Slow]", "No Collision", "Oven", "Microwave", "Campfire", "Blob-Grab",
	"Blob-Kill", "Blob-Kick", "Blob-Bring", "Blob-Follow",
}
if methods then
	local present = {}
	for _, label in ipairs(methods.Values or {}) do present[tostring(label)] = true end
	local missing = {}
	for _, label in ipairs(wanted) do
		if not present[label] then table.insert(missing, label) end
	end
	expect("Methods dropdown offers all " .. #wanted .. " actions", #missing == 0,
		"missing: " .. table.concat(missing, ", ") .. " (of " .. #(methods.Values or {}) .. ")")
	expect("Methods dropdown is searchable", methods.Searchable == true)
else
	expect("Methods dropdown exists", false, "lib.Options.MethodSettingsTargets nil")
end

expect("Delete Limbs ships its own limb picker", limbPicker ~= nil
	and #(limbPicker.Values or {}) == 3, limbPicker and #limbPicker.Values)
expect("Apply Target Methods keybind registered", lib.Options and lib.Options.ApplyTargetMethodsKey ~= nil)

if targetPick then
	local names, keyed = {}, true
	for _, player in ipairs(targetPick.Values or {}) do
		table.insert(names, tostring(player.Name))
		if typeof(player) ~= "Instance" then keyed = false end
	end
	expect("SpecialType Player dropdown is filled", #names >= #peers, table.concat(names, ", "))
	expect("dropdown values are the Player objects", keyed)
else
	expect("SpecialType Player dropdown exists", false, "lib.Options.TargetDropdown nil")
end

-- select every peer and every action, then run the real apply path the way the
-- Target actions button does
if targetPick then
	local chosen = {}
	for _, peer in ipairs(peers) do chosen[peer] = true end
	targetPick:SetValue(chosen)
end

if methods then
	local selection = {}
	for _, label in ipairs(methods.Values) do selection[label] = true end
	methods:SetValue(selection)
	expect("multi dropdown value is keyed by item", methods.Value["Delete Limbs"] == true
		and methods.Value[1] == nil, "type=" .. typeof(methods.Value) .. " #" .. tostring(#methods.Value))

	-- the untouched "Remove Invisibility" method is a canary for the original eight,
	-- "No Collision" is a canary for the new dispatch: both write root properties
	local watched = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local body = player.Character
		local part = body and body:FindFirstChild("HumanoidRootPart")
		if part then
			part.Massless = true
			part.CanCollide = true
			table.insert(watched, { name = tostring(player.Name), root = part, selected = peers[1] == player
				or peers[2] == player })
		end
	end

	-- several tabs build an "Apply Method ..." button, so take the Target actions one
	local applyButton, serverButton = nil, nil
	for _, option in pairs(lib.Options) do
		if option.Type == "Button" and option.Tab and tostring(option.Tab.Name) == "Target actions"
			and tostring(option.Name):sub(1, 12) == "Apply Method" then
			if option.Name == "Apply Method Selected" then applyButton = option end
			if option.Name == "Apply Method Server" then serverButton = option end
		end
	end
	expect("Target actions apply buttons found", applyButton ~= nil and serverButton ~= nil)

	if applyButton then
		local ran, err = pcall(applyButton.Func)
		expect("apply did not throw", ran, err)
		MockRun(12)

		local touched, untouched = 0, 0
		for _, entry in ipairs(watched) do
			if entry.root.CanCollide == false and entry.root.Massless == false then
				touched = touched + 1
			else
				untouched = untouched + 1
			end
			if entry.selected then
				expect("selected target " .. entry.name .. " got the actions",
					entry.root.Massless == false and entry.root.CanCollide == false,
					"massless=" .. tostring(entry.root.Massless) .. " cancollide=" .. tostring(entry.root.CanCollide))
			else
				expect("unselected target " .. entry.name .. " was left alone",
					entry.root.Massless == true and entry.root.CanCollide == true,
					"massless=" .. tostring(entry.root.Massless) .. " cancollide=" .. tostring(entry.root.CanCollide))
			end
		end
		print("[boot] target actions applied to " .. touched .. " of " .. #watched .. " characters")
	end

	-- the "Server" variant walks tbl7.PlayerList instead of the selection.  Deselect
	-- everything except the one action whose effect is observable under the harness,
	-- so an unrelated game-API stub cannot abort the thread.
	if serverButton then
		local single = { ["No Collision"] = true }
		methods:SetValue(single)
		for _, entry in ipairs(watched) do entry.root.CanCollide = true end
		local ran, err = pcall(serverButton.Func)
		expect("server apply did not throw", ran, err)
		MockRun(12)
		local spread, expected = 0, 0
		for _, entry in ipairs(watched) do
			if entry.name ~= "Tester" then
				expected = expected + 1
				if entry.root.CanCollide == false then spread = spread + 1 end
			else
				expect("the local player is never a target", entry.root.CanCollide == true)
			end
		end
		expect("server apply reaches the whole roster", spread == expected, spread .. "/" .. expected)
		methods:SetValue(selection)
	end
end

local warnings = MockWarnings or {}
print("[boot] warnings captured: " .. #warnings)
for index = 1, math.min(#warnings, 30) do
	local line = tostring(warnings[index])
	if not line:find("%[Resonance%] Target ") then print("   warn: " .. line:sub(1, 190)) end
end
print("[boot] VERDICT: " .. (ok and (menu and "MENU BUILT" or "no menu gui") or "MAIN THREW")
	.. " | checks " .. (expectations - failures) .. "/" .. expectations)
return ok and failures == 0 and 0 or 1
