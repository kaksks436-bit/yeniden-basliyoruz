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

print("[boot] world seeded, running Main the way Bootstrap does")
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

local earlyLib = requireModule("Valkyrie")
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
	.. " toggled=" .. tostring(lib.Toggled)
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
for _, name in ipairs({ "VALKYRIEGUI", "VALKYRIEError", "VALKYRIE Floats", "VALKYRIE Keybinds" }) do
	local gui = MockFind("ScreenGui", name)
	if gui then print("   gui: " .. name .. " (children " .. #gui:GetChildren() .. ", descendants " .. MockDescendants(gui) .. ")") end
end
print("[boot] library registries: tabs=" .. (function()
	local n = 0
	for _ in pairs((requireModule("Valkyrie") or {}).Tabs or {}) do n = n + 1 end
	return n
end)())

local warnings = MockWarnings or {}
print("[boot] warnings captured: " .. #warnings)
for index = 1, math.min(#warnings, 25) do
	print("   warn: " .. tostring(warnings[index]):sub(1, 190))
end
print("[boot] VERDICT: " .. (ok and (menu and "MENU BUILT" or "no menu gui") or "MAIN THREW"))
return ok and 0 or 1
