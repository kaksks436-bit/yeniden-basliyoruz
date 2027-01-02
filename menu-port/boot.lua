-- Boot driver: run the script's real Main exactly the way sources.Bootstrap does,
-- including the cleanup path that wipes the interface when Main throws.
-- Prints the error text that Bootstrap normally only sends to warn().

MOCK_AUTO_STUB = true

-- Roblox throws when a script touches a member an Instance does not have ("SearchCaption is
-- not a valid member of TextButton"); the harness used to answer those reads with nil and the
-- crash only ever showed up in the real client. Collect them instead and fail on them below.
MockMemberAudit = {}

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

-- The script reads its target off the mouse stub the host installs at load.  It stays aimless
-- here -- the control-character gate below points it at a peer for as long as it needs a
-- victim, because a mouse that always has a target changes what half the target features do.
local mouseStub = MockMouse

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

-- the target page under the name the user asked for
local TARGET_PAGE = "Target people"

local methods = lib.Options and lib.Options.MethodSettingsTargets
local targetPick = lib.Options and lib.Options.TargetDropdown
-- the target page's own "Apply Method (Selected players)" button; the control gate below rides
-- a target through it, so it has to outlive the block that finds it
local applyMethodsButton = nil
local limbPicker = lib.Options and lib.Options.TargetActionsLimbDD

local wanted = {
	"Kick", "Void", "Kill", "Bring", "Destroy Food", "Remove Gucci", "Remove Invisibility",
	"Delete Seatables", "Delete Limbs", "Delete Legs", "Delete Arms", "Fling", "Sky",
	"Ragdoll", "Banana Ragdoll", "Grab", "Anchor", "Unstick", "Teleport to Spawn",
	"Oven", "Microwave", "Campfire",
}

-- "çoğu işe yaramaz gereksiz bunları kaldır": these seven were taken out of the list, so the
-- harness fails if any of them creeps back in -- as a dropdown entry or as a dispatch body.
local retired = {
	"Kick [Slow]", "No Collision", "Blob-Grab", "Blob-Kill", "Blob-Kick", "Blob-Bring",
	"Blob-Follow",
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
	local back = {}
	for _, label in ipairs(retired) do
		if present[label] then table.insert(back, label) end
	end
	expect("the " .. #retired .. " retired actions are out of the list", #back == 0,
		table.concat(back, ", "))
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

	-- "Remove Invisibility" is the script's own method and it writes a root property, so it is
	-- the canary for "apply reached exactly the selected characters".  The ported extras all
	-- need network ownership or game toys, which no mock can hand out, so their wiring is
	-- proven at build time instead (menu-port/target_actions.py asserts one body and one
	-- dispatch entry per label, and that the retired ones are in neither).
	local watched = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local body = player.Character
		local part = body and body:FindFirstChild("HumanoidRootPart")
		if part then
			part.Massless = true
			table.insert(watched, { name = tostring(player.Name), root = part, selected = peers[1] == player
				or peers[2] == player })
		end
	end

	-- several sections build a "Run ..." button, so take the target page's pair.  The page is
	-- named what the user asked for ("target people"), not what the script called it.
	local applyButton, serverButton = nil, nil
	for _, option in pairs(lib.Options) do
		if option.Type == "Button" and option.Tab and tostring(option.Tab.Name) == TARGET_PAGE
			and (tostring(option.Name):find("Apply Method", 1, true) or tostring(option.Name):sub(1, 3) == "Run") then
			if option.Name:find("Selected", 1, true) then applyButton = option end
			if option.Name:find("Server", 1, true) then serverButton = option end
		end
	end
	expect("the renamed target page still has its apply buttons",
	applyButton ~= nil and serverButton ~= nil)
	applyMethodsButton = applyButton

	if applyButton then
		local ran, err = pcall(applyButton.Func)
		expect("apply did not throw", ran, err)
		-- one frame per queued target: the world seed now lets more of the action bodies run to
		-- completion, so the queue needs room to drain before the writes can be read
		MockRun(40)

		local reached = 0
		for _, entry in ipairs(watched) do
			if entry.selected then
				expect("selected target " .. entry.name .. " got the methods",
					entry.root.Massless == false, "massless=" .. tostring(entry.root.Massless))
				reached = reached + 1
			else
				expect("unselected target " .. entry.name .. " was left alone",
					entry.root.Massless == true, "massless=" .. tostring(entry.root.Massless))
			end
		end
		print("[boot] methods applied to " .. reached .. " of " .. #watched .. " characters")
	end

	-- the "Server" variant walks tbl7.PlayerList instead of the selection.  Deselect
	-- everything except the one action whose effect is observable under the harness,
	-- so an unrelated game-API stub cannot abort the thread.
	if serverButton then
		local single = { ["Remove Invisibility"] = true }
		methods:SetValue(single)
		for _, entry in ipairs(watched) do entry.root.Massless = true end
		local ran, err = pcall(serverButton.Func)
		expect("server apply did not throw", ran, err)
		MockRun(12)
		local spread, expected = 0, 0
		for _, entry in ipairs(watched) do
			if entry.name ~= "Tester" then
				expected = expected + 1
				if entry.root.Massless == false then spread = spread + 1 end
			else
				expect("the local player is never a target", entry.root.CanCollide == true)
			end
		end
		expect("server apply reaches the whole roster", spread == expected, spread .. "/" .. expected)
		methods:SetValue(selection)
	end
end

--------------------------------------------------------------------------- surface
-- The interface is ours; the menu is the script's own.  menu-port/layout.py reads the page list
-- and every section's page, column and position out of `script` and rewrites the block below,
-- so the harness compares the live menu against the script it came from: the same pages, in the
-- same order, holding the same sections where the script puts them.
local tabs, sections, captions = {}, 0, 0

-- <<layout-parity begin>>
-- generated by menu-port/layout.py from the source script: the pages the menu has to
-- offer in the order it has to offer them, then each page's sections in the column and
-- the position the script stacks them, then its tab panels (which hold their own tabs).
local scriptTabs = { "Overview", "Character", "Travel", "Target people", "Grab & auras", "Defense", "Aim controls", "Object tools", "Effects", "Blobman", "Automation", "Visual overlays", "World & camera", "House", "Access lists", "Admin", "Utilities", "Preferences", "Appearance" }
local scriptSections = {
	["Overview"] = { Left = {  }, Right = { "Session controls" }, Tabbox = {  } },
	["Character"] = { Left = { "Movement values", "Animation controls" }, Right = { "Character behavior", "Character poses" }, Tabbox = {  } },
	["Travel"] = { Left = { "Locations & travel" }, Right = { "Player destinations" }, Tabbox = {  } },
	["Target people"] = { Left = { "Choose players", "Method" }, Right = { "Run target actions" }, Tabbox = {  } },
	["Grab & auras"] = { Left = { "Grab controls", "Click teleport", "Remove legs binds", "Remove arms binds", "Remove limbs binds", "Pallet spawn binds", "Object control binds" }, Right = { "Line tools", "Player auras", "Kill binds", "Void binds", "Fling binds", "Anchor binds", "Destroy binds" }, Tabbox = {  } },
	["Defense"] = { Left = { "Protection switches", "Protection tuning" }, Right = { "Recovery & safeguards", "Response actions", "Network behavior" }, Tabbox = {  } },
	["Aim controls"] = { Left = { "Silent aim controls" }, Right = { "Camera assistance" }, Tabbox = {  } },
	["Object tools"] = { Left = { "Anchoring", "Object utilities" }, Right = { "Object auras", "Aura behavior", "Object collections" }, Tabbox = {  } },
	["Effects"] = { Left = { "Object effects", "Sound tools" }, Right = { "Explosion effects", "Experimental effects" }, Tabbox = {  } },
	["Blobman"] = { Left = { "Choose Blobman targets", "Blobman behavior" }, Right = { "Run Blobman actions", "Blobman options" }, Tabbox = {  } },
	["Automation"] = { Left = { "Automation setup", "Saved figures", "Automatic utilities" }, Right = { "Automation targets" }, Tabbox = { "Transform tuning" } },
	["Visual overlays"] = { Left = {  }, Right = { "Character visuals" }, Tabbox = { "Overlay controls", "Game overlays" } },
	["World & camera"] = { Left = { "Camera controls", "Sky & atmosphere" }, Right = { "Scene rendering" }, Tabbox = {  } },
	["House"] = { Left = { "House controls" }, Right = { "Plot destinations" }, Tabbox = {  } },
	["Access lists"] = { Left = { "Protected players" }, Right = { "Allowed players" }, Tabbox = {  } },
	["Admin"] = { Left = { "Admin access" }, Right = { "Admin policy" }, Tabbox = {  } },
	["Utilities"] = { Left = { "Player inspection" }, Right = {  }, Tabbox = { "Advanced network tools", "Gamepass utilities" } },
	["Preferences"] = { Left = { "Font", "Alerts & sounds" }, Right = { "Menu & input" }, Tabbox = {  } },
	["Appearance"] = { Left = {  }, Right = {  }, Tabbox = {  }, Own = true },
}
-- <<layout-parity end>>

local sidebar, pagesOf = {}, {}
for _, tab in pairs(lib.Tabs or {}) do
	local title = tostring(tab.Name or tab.Title or "")
	if title ~= "" and not tab.Destroyed then
		table.insert(sidebar, { order = tonumber(tab.Order) or 0, title = title })
		pagesOf[title] = tab
	end
end
table.sort(sidebar, function(left, right) return left.order < right.order end)
local names = {}
for _, entry in ipairs(sidebar) do table.insert(names, entry.title) end

local known, extra, gone = {}, {}, {}
for _, title in ipairs(scriptTabs) do known[title] = true end
for _, title in ipairs(names) do
	if not known[title] then table.insert(extra, title) end
end
for index, title in ipairs(scriptTabs) do
	if names[index] ~= title then
		table.insert(gone, title .. " should be page " .. index .. ", found " .. tostring(names[index]))
	end
end
expect("the sidebar offers the script's own pages", #extra == 0 and #gone == 0,
	"extra: " .. table.concat(extra, ", ") .. "  out of place: " .. table.concat(gone, ", "))
expect("no page was merged away or invented", #names == #scriptTabs,
	#names .. " pages, the script builds " .. #scriptTabs)

-- only the panels that were deleted outright stay forbidden here
local bannedSections = { "Session activity", "About VALKYRIE" }
local stackOf, sections = {}, 0
for _, tab in pairs(lib.Tabs or {}) do
	local page = tostring(tab.Name or tab.Title or "")
	local seen = {}
	for _, box in pairs(tab.Groupboxes or {}) do
		if not seen[box] then
			seen[box] = true
			sections += 1
			local title = tostring(box.Name or box.Title or "")
			for _, bad in ipairs(bannedSections) do
				if title == bad then error("forbidden section survived: " .. bad) end
			end
			local frame = box.BoxHolder or box.Frame
			local column = tonumber(box.Column)
			local side = (column == 2 and "Right") or (column == 1 and "Left") or nil
			local key = page .. "/" .. tostring(side)
			local list = stackOf[key]
			if list == nil then list = {}; stackOf[key] = list end
			table.insert(list, {
				order = tonumber(frame and frame.LayoutOrder) or tonumber(box.Order) or 0,
				seq = tonumber(box.Order) or 0,
				title = title,
			})
		end
	end
end
expect("the sections of the script are all still built", sections >= 55, sections)

-- tab panels carry their own sub-tabs, are never registered by the shell, and report no
-- column, so they are tracked through the controls inside them and matched as a set
local panels, panelCount = {}, 0
for _, option in pairs(lib.Options or {}) do
	local sub = option.Parent
	local panel = sub and sub.Parent
	if sub ~= nil and sub.Type == "SubTab" and panel ~= nil and panel.Type == "Tabbox" then
		local page = panel.Tab and tostring(panel.Tab.Name or "") or ""
		local title = tostring(panel.Name or "")
		if page ~= "" and title ~= "" and not panels[page .. "|" .. title] then
			panels[page .. "|" .. title] = true
			panelCount += 1
			local list = panels[page]
			if list == nil then list = {}; panels[page] = list end
			table.insert(list, title)
		end
	end
end

-- every page has to hold the sections the script builds there, in the column and the order the
-- script stacks them in
local misplaced, missingPage = {}, {}
local stacked = {}
for key, list in pairs(stackOf) do
	table.sort(list, function(left, right)
		if left.order ~= right.order then return left.order < right.order end
		return left.seq < right.seq
	end)
	local page, side = key:match("^(.-)/(.*)$")
	if side ~= "nil" then
		local rows = stacked[page]
		if rows == nil then rows = {}; stacked[page] = rows end
		rows[side] = list
	end
end
for _, title in ipairs(scriptTabs) do
	local expected = scriptSections[title]
	if expected == nil then error("the layout table lost the page " .. title) end
	if pagesOf[title] == nil then table.insert(missingPage, title) end
	for _, side in ipairs({ "Left", "Right" }) do
		if expected.Own == nil then
		local want, have = expected[side] or {}, {}
		for _, entry in ipairs((stacked[title] or {})[side] or {}) do
			table.insert(have, entry.title)
		end
			if #want > 0 or #have > 0 then
				if table.concat(have, " | ") ~= table.concat(want, " | ") then
					table.insert(misplaced, title .. "/" .. side .. ": [" .. table.concat(have, ", ")
						.. "] should be [" .. table.concat(want, ", ") .. "]")
				end
			end
		end
	end
end
local panelBad = {}
for page, tracked in pairs(panels) do
	if type(tracked) == "table" then
		local allowed = {}
		for _, name in ipairs((scriptSections[page] or {}).Tabbox or {}) do allowed[name] = true end
		for _, name in ipairs(tracked) do
			if not allowed[name] then
				table.insert(panelBad, name .. " is a panel of " .. page .. " in the live menu")
			end
		end
	end
end
expect("the tab panels sit on the pages the script builds them on", #panelBad == 0,
	table.concat(panelBad, "  "))
expect("the menu still carries the script's tab panels", panelCount >= 3, panelCount)
expect("every page exists", #missingPage == 0, table.concat(missingPage, ", "))
expect("each page stacks the script's sections in its own order", #misplaced == 0,
	table.concat(misplaced, "  "))

-- the captions have to describe the switch: the aliases the synonym pass invented must be
-- gone, and the words the feature is actually called must be present
local inventedWords = { "bulkhead", "Bulkhead", "Apl", "Puppet roster", "Puppet run", "Echo name",
	"Quiet lock", "Auto pull", "Mark sight", "Wide hat", "Odds and ends", "Shape drift",
	"Frame headroom", "Boot guards", "Gucci removal", "Halo flow", "Endless spring", "Strong hold" }
local stale, sample = 0, {}
for key, option in pairs(lib.Options or {}) do
	local caption = tostring(option.Text or option.Name or key)
	for _, word in ipairs(inventedWords) do
		if caption:find(word, 1, true) then
			stale += 1
			if #sample < 6 then table.insert(sample, caption) end
		end
	end
	captions += 1
end
expect("no invented caption survived", stale == 0, table.concat(sample, " | "))

-- "Triggerbot" is deliberately absent: the trigger controls section was removed from the
-- aim page on request, so the sample counts the thirteen features that still ship.
local descriptive = { "Noclip", "Silent Aim", "Player ESP", "Water Walk",
	"Auto Rejoin", "Fling Method", "Anti Kick", "China Hat", "Server-hop", "Hitbox Size",
	"Third Person", "Walk Speed", "Jump Power" }
local back, missing = 0, {}
local registry = {}
for key, option in pairs(lib.Options or {}) do
	registry[tostring(option.Text or option.Name or key)] = true
end
for _, word in ipairs(descriptive) do
	local seen = false
	for caption in pairs(registry) do
		if caption:find(word, 1, true) then seen = true break end
	end
	if seen then back += 1 else table.insert(missing, word) end
end
expect("captions describe their switches", back >= 8, back .. "/" .. #descriptive .. " missing: " .. table.concat(missing, ", "))
expect("the option registry is populated", captions >= 200, captions)

-- "target people sayfasindaki action behaivor ismini method yap": the box that carries the
-- Methods dropdown is titled what was asked for, and the old title is gone.  This pair is
-- pinned by hand on purpose -- the layout table above is regenerated from the layout stage, so
-- it follows whatever that stage does and cannot notice the rename itself being lost.
local renamedOn, staleBoxes = nil, {}
for page, sides in pairs(stacked) do
	for _, side in ipairs({ "Left", "Right" }) do
		for _, entry in ipairs(sides[side] or {}) do
			if entry.title == "Method" then renamedOn = page end
			if entry.title == "Action behavior" then
				table.insert(staleBoxes, page .. "/" .. side)
			end
		end
	end
end
expect("the methods box carries the requested name", renamedOn == TARGET_PAGE,
	"Method is on " .. tostring(renamedOn))
expect("the box is not called action behavior any more", #staleBoxes == 0,
	table.concat(staleBoxes, ", "))

print("[boot] surface: " .. #names .. " pages, " .. sections .. " sections, "
	.. captions .. " options, " .. panelCount .. " tab panels, " .. #scriptTabs
	.. " pages in the source script")

-- the defense page showed a second "[GUCCI] Anti Grab" row that was only the keybind of the
-- switch above it; those rows are gone and the three keys live with the other shortcuts
local strays, homeless = {}, {}
for _, flag in ipairs({ "GucciK", "AntiNetK", "AntiLagK" }) do
	local bind = (lib.Options or {})[flag]
	if bind == nil or bind.NoUI ~= true then table.insert(strays, flag) end
	if bind ~= nil and tostring((bind.Tab or {}).Name or "") ~= "Grab & auras" then
		table.insert(homeless, flag .. "=" .. tostring(bind.Tab and bind.Tab.Name))
	end
end
expect("no protection switch repeats itself as a keybind row", #strays == 0, table.concat(strays, ", "))
expect("the protection shortcuts still register, silently, on the grab page",
	#homeless == 0, table.concat(homeless, ", "))

-- ------------------------------------------------ the request-15 surface
-- five screenshots, five asks: no keybind rows, avatars in the player lists, no barriers box
-- on object tools, working admin commands, and a slimmer renamed target page.
-- the parity block above already proves no page holds a barriers box; this proves the label
-- that box carried is still reachable, now on the house page next to the switch it reports
local status = (lib.Labels or {}).BarrierStatus
expect("the barrier status line moved to the house page with its switch",
	status ~= nil and tostring((status.Tab or {}).Name or "") == "House",
	status == nil and "no BarrierStatus label" or tostring(status.Tab and status.Tab.Name))

-- "sadece grabs & auras'daki keybindsleri geri getirecektin": the shortcut rows belong to the
-- grab page and to nothing else.  Every bind listed there has to draw a row (a bind you cannot
-- see is a bind you cannot set), while the target-page player shortcuts and every shortcut the
-- script carries on other pages stay silent.
local GRAB_PAGE = "Grab & auras"
local rowedFlags = {
	-- remove legs / arms / both
	RemoveLegsKey1 = true, RemoveLegsKey = true, RemoveArmsKey1 = true, RemoveArmsKey = true,
	RemoveAllKey1 = true, RemoveAllKey = true,
	-- click teleport and the rest of the character binds
	ClickTPKey = true, ResetCharKey = true, SitOnBlobmanKey = true, ZoomKey = true,
	OwnSelfKey = true, FrontflipKey = true, BackflipKey = true,
	-- object control, pallet, and the object moves
	ControlObject = true, ControlObjectHold = true, AutoClicker = true, ExpOnMouse = true,
	SpawnPallet = true,
	anchorobject = true, destroyobject = true,
	-- the three player moves the grab page grew its own shortcuts for
	killplr = true, voidplr = true, flingplr = true,
}
local silentFlags = { rmgucciplr = true, bringplr = true, bkickplr = true,
	GucciK = true, AntiNetK = true, AntiLagK = true }

local function drawnRow(option)
	local widget = option.UIElement
	return type(widget) == "table" and widget.Frame ~= nil and widget.Chip ~= nil
end

local wanted, shown, missing, strays, offPage = 0, 0, {}, {}, {}
for _ in pairs(rowedFlags) do wanted = wanted + 1 end
for flag, option in pairs(lib.Options or {}) do
	if option.Type == "KeyPicker" then
		local drawn = drawnRow(option)
		local page = tostring((option.Tab or {}).Name or "")
		if rowedFlags[flag] then
			if not drawn then
				table.insert(missing, flag)
			else
				shown = shown + 1
				if page ~= GRAB_PAGE then
					table.insert(strays, flag .. " drawn on " .. page)
				end
			end
		elseif silentFlags[flag] and drawn then
			table.insert(strays, flag .. " still draws a row")
		elseif drawn and page ~= GRAB_PAGE then
			-- the rest of the menu keeps its shortcuts silent, exactly as the last round asked
			table.insert(offPage, flag .. " on " .. page)
		end
	end
end
expect("all " .. wanted .. " grab page shortcuts draw a row", #missing == 0 and shown == wanted,
	shown .. " rows, missing: " .. table.concat(missing, ", "))
expect("those rows sit on the grab page", #strays == 0, table.concat(strays, ", "))
expect("no other page draws a keybind row", #offPage == 0, table.concat(offPage, ", "))

-- and the row is not decoration: the bound key has to reach the shortcut
local zoom = lib.Options.ZoomKey
if zoom ~= nil and drawnRow(zoom) then
	local input = game:GetService("UserInputService")
	zoom:SetValue("Q")
	local pressed = { KeyCode = Enum.KeyCode.Q, UserInputType = Enum.UserInputType.Keyboard }
	input.InputBegan:Fire(pressed, false)
	local lit = zoom.Active == true
	input.InputBegan:Fire(pressed, false)
	expect("pressing a grab page shortcut fires it", lit and zoom.Active == false,
		"lit=" .. tostring(lit) .. ", after two presses active=" .. tostring(zoom.Active))
else
	expect("pressing a grab page shortcut fires it", false, "no ZoomKey row to press")
end
expect("a shortcut keeps the key it shipped with", (lib.Options.ClickTPKey or {}).Value == "Z",
	tostring((lib.Options.ClickTPKey or {}).Value))
local clickRow = (lib.Options.ClickTPKey or {}).UIElement
expect("the row shows that key on its chip", clickRow ~= nil and clickRow.Display == "Z"
	and tostring((clickRow.TitleLabel or {}).Text or "") == "Click TP",
	clickRow == nil and "no row" or (tostring(clickRow.Display) .. " / " .. tostring((clickRow.TitleLabel or {}).Text)))

-- ------------------------------------------------ the request-13 surface
-- knobs, color cards, avatars, the sidebar search and the admin page are behaviour the
-- screenshots complained about, so they are pinned here rather than eyeballed.

local probe = nil
for _, option in pairs(lib.Toggles or {}) do
	local widget = option.UIElement
	if widget ~= nil and widget.Switch ~= nil and widget.Switch:FindFirstChild("Knob") ~= nil then
		probe = option
		break
	end
end
if probe ~= nil then
	local knob = probe.UIElement.Switch:FindFirstChild("Knob")
	probe:SetValue(false)
	local offR, offG, offB = knob.BackgroundColor3.R * 255, knob.BackgroundColor3.G * 255, knob.BackgroundColor3.B * 255
	probe:SetValue(true)
	local onR, onG, onB = knob.BackgroundColor3.R * 255, knob.BackgroundColor3.G * 255, knob.BackgroundColor3.B * 255
	local warm = offR > 150 and offG < 140 and onG > 150 and onR < 180
	local notWhite = not (offR > 240 and offG > 240 and offB > 240)
	expect("the switch knob is red off and green on", warm and notWhite,
		("off %d,%d,%d on %d,%d,%d"):format(offR, offG, offB, onR, onG, onB))
	expect("the knob is a child of the switch it slides in", knob.Parent == probe.UIElement.Switch,
		tostring(knob.Parent and knob.Parent.Name))
else
	expect("the switch knob is red off and green on", false, "no toggle with a knob was built")
end

local picker = nil
for _, option in pairs(lib.Options or {}) do
	local widget = option.UIElement
	if widget ~= nil and widget.Editor ~= nil and widget.Swatch ~= nil then
		picker = option
		break
	end
end
if picker ~= nil then
	local card = picker.UIElement
	card:Open(true)
	local opened = card.Editor.Visible
	card:Open(false)
	local closed = not card.Editor.Visible
	local picked = Color3.fromRGB(20, 130, 60)
	card:SetColor(picked, 0)
	local shown = card.Swatch.BackgroundColor3
	local near = math.abs(shown.R * 255 - 20) < 3 and math.abs(shown.G * 255 - 130) < 3
		and math.abs(shown.B * 255 - 60) < 3
	local hex = card.Frame:FindFirstChild("SwatchHex", true)
	expect("a color card opens and closes again", opened and closed,
		"opened=" .. tostring(opened) .. " closed=" .. tostring(closed))
	expect("the closed card still shows the picked color", near and card.Swatch.BackgroundTransparency < 0.01
		and hex ~= nil and tostring(hex.Text):find("#", 1, true) ~= nil,
		tostring(shown) .. " / " .. tostring(hex and hex.Text))
else
	expect("a color card opens and closes again", false, "no color picker was built")
end

-- "oyuncuların profili gözükmüyo ve bi çoğunda o profil gözükecek yer bile yok": a player
-- row used to get a profile slot only when the value happened to be a Player instance, and
-- the slot itself pointed at a url no client resolved.  So: every row of every player list
-- must hold a plate, that plate must hold a picture or an initial, and the picture must have
-- been asked for through the game's own thumbnail API.
local function rowsOf(option)
	local list = option and option.UIElement and option.UIElement.List
	if list == nil then return {} end
	local out = {}
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("TextButton") then table.insert(out, child) end
	end
	return out
end

local function plateOf(row)
	for _, child in ipairs(row:GetChildren()) do
		if child.Name == "AvatarPlate" then return child end
	end
	return nil
end

-- an account that exists but holds no player in this server, and a row that only carries the
-- numeric handle the script's own formatter prints for a player it could not resolve
if MockRememberAccount then MockRememberAccount("OldFriend", 55501) end
local byName, unknown = nil, "Ghost (@nobody)"
if targetPick and peers[2] ~= nil then byName = tostring(peers[2].Name) end
if targetPick then
	local mixed = {}
	for _, player in ipairs(targetPick.Values or {}) do table.insert(mixed, player) end
	-- four row kinds have to work: the Player instance, a caption that names a real player
	-- (the admin / whitelist lists store those), a row that only carries an id, and a name
	-- nobody in the server has
	table.insert(mixed, byName)
	table.insert(mixed, "Handle (@24681357)")
	table.insert(mixed, "OldFriend")
	table.insert(mixed, unknown)
	targetPick:SetValues(mixed)
end
MockRun(8)

local bare, faceless, plates, initials = 0, 0, 0, 0
for _, option in pairs(lib.Options or {}) do
	if option.SpecialType == "Player" then
		for _, row in ipairs(rowsOf(option)) do
			local plate = plateOf(row)
			if plate == nil then
				bare += 1
			else
				plates += 1
				local face = plate:FindFirstChild("Avatar")
				local mark = plate:FindFirstChild("AvatarFallback")
				if mark ~= nil then initials += 1 end
				-- a slot is filled when it shows a picture, or an initial for the one row whose
				-- player cannot be found at all; an empty plate is the bug that was reported
				if face == nil or (tostring(face.Image) == "" and mark == nil) then faceless += 1 end
			end
		end
	end
end
local fetched, fetchedIds = 0, {}
if MockThumbnailRequests then fetched, fetchedIds = MockThumbnailRequests() end
expect("every player row reserves a profile slot", bare == 0, bare .. " rows with no plate")
expect("a row that only names a player still gets their head shot",
	byName == nil or (peers[2] ~= nil and fetchedIds[peers[2].UserId] == true),
	"name=" .. tostring(byName) .. " fetched=" .. tostring(fetched))
expect("a name nobody has gets an initial instead of a hole",
	initials > 0 and byName ~= nil, initials .. " initials")
expect("every profile slot shows a face or an initial", faceless == 0 and plates > 0,
	plates .. " plates, " .. faceless .. " empty, " .. initials .. " initials")
expect("the head shots come from the game's thumbnail API", fetched > 0, fetched .. " fetches")
expect("a row that only carries a user id still asks for that head shot",
	fetchedIds[24681357] == true, "fetched=" .. tostring(fetched))
expect("a player who is not in this server is looked up by name",
	fetchedIds[55501] == true, "fetched=" .. tostring(fetched))

local function rowLike(needle)
	for _, option in pairs(lib.Options or {}) do
		if option.SpecialType == "Player" then
			for _, row in ipairs(rowsOf(option)) do
				local caption = row:FindFirstChild("Caption", true)
				if caption ~= nil and tostring(caption.Text):find(needle, 1, true) then return row end
			end
		end
	end
	return nil
end
local function faceOfRow(needle)
	local row = rowLike(needle)
	if row == nil then return false, "no row printed " .. needle end
	local plate = plateOf(row)
	local face = plate ~= nil and plate:FindFirstChild("Avatar") or nil
	local mark = plate ~= nil and plate:FindFirstChild("AvatarFallback") or nil
	return face ~= nil and tostring(face.Image) ~= "" and mark == nil,
		needle .. " image=" .. tostring(face and face.Image) .. " initial=" .. tostring(mark ~= nil)
end

-- "avatar olan yerde avatar gösterilecek": a service that answers the first request with nothing
-- must not leave the row empty -- the dropdown keeps asking in other shapes
if MockRefuseThumbnail and targetPick and MockRememberAccount then
	MockRememberAccount("Bustless", 55502)
	MockRefuseThumbnail(55502, 2)
	local extra = {}
	for _, player in ipairs(targetPick.Values or {}) do table.insert(extra, player) end
	table.insert(extra, "Bustless")
	targetPick:SetValues(extra)
	MockRun(10)
	local bustShown, bustWhy = faceOfRow("Bustless")
	expect("a row whose first thumbnail requests fail still shows a face", bustShown, bustWhy)
else
	expect("a row whose first thumbnail requests fail still shows a face", false,
		"lookup=" .. tostring(MockRefuseThumbnail ~= nil))
end
local handleShown, handleWhy = faceOfRow("24681357")
expect("the row that carries an id shows a face, not an initial", handleShown, handleWhy)
local friendShown, friendWhy = faceOfRow("OldFriend")
expect("the row for a player who is not here shows a face too", friendShown, friendWhy)

local uiWindow = (window and window.UIWindow) or lib.UIWindow or window
local search = uiWindow and uiWindow.SearchBox
local tabList = search and search.Parent and search.Parent:FindFirstChild("TabList")
if search ~= nil and tabList ~= nil then
	local function shownPages()
		local out = {}
		for _, child in ipairs(tabList:GetChildren()) do
			if child:IsA("TextButton") and child.Visible then table.insert(out, child.Name) end
		end
		return out
	end
	local before = #shownPages()
	search.Text = "fling"
	local during = shownPages()
	search.Text = ""
	local after = #shownPages()
	expect("the sidebar search really filters", before >= #scriptTabs and #during > 0 and #during < before
		and after == before, ("%d -> %d -> %d (%s)"):format(before, #during, after, table.concat(during, ", ")))
	local rows = 0
	for _, option in pairs(lib.Options or {}) do
		local widget = option.UIElement
		if widget ~= nil and widget.Frame ~= nil and widget.Frame.Visible then rows += 1 end
	end
	expect("a page opened by search shows its rows", rows > 40, rows)
else
	expect("the sidebar search really filters", false, "no SearchBox on the window")
end

local Players2 = game:GetService("Players")
local peers = {}
for _, player in ipairs(Players2:GetPlayers()) do
	if player.Name ~= "Tester" then table.insert(peers, player) end
end
local roster = lib.AdminRoster
local run = lib.RunAdminCommand
if roster ~= nil and run ~= nil and #peers >= 2 then
	local holder = lib.Options.AdminDropdown
	local grant = lib.Toggles.GiveAdmin
	local allowed = lib.Options.AdminCommands
	expect("the admin page ships its controls", holder ~= nil and grant ~= nil and allowed ~= nil
		and lib.AdminCommandNames ~= nil and #lib.AdminCommandNames == 12,
		tostring(holder) .. " " .. tostring(grant) .. " " .. tostring(allowed))
	if holder ~= nil and grant ~= nil and allowed ~= nil then
		allowed:SetValue({ kick = true, kill = true })
		holder:SetValue({ [peers[1]] = true })
		grant:SetValue(true)
		expect("giving admin puts the player on the roster", roster[peers[1]] ~= nil,
			roster[peers[1]] ~= nil and "granted" or "empty")
		expect("a command that was not permitted is refused",
			run(peers[1], ";sky " .. peers[2].Name) == false, "refused")
		local ran, result = pcall(run, peers[1], ";kill " .. peers[2].Name)
		expect("a permitted command runs without throwing", ran, tostring(result))
		grant:SetValue(false)
		run(peers[1], ";kill " .. peers[2].Name)
		expect("taking admin back empties the roster", roster[peers[1]] == nil, "cleared")

		-- the reported failure: the switch was already on when the friend was put on the list,
		-- and the grant table was only ever filled by the switch's own callback, so their chat
		-- line was thrown away without a word
		grant:SetValue(true)
		holder:SetValue({ [peers[1]] = true, [peers[2]] = true })
		expect("a player picked after the switch still gets admin", roster[peers[2]] ~= nil,
			roster[peers[2]] ~= nil and "granted" or "stale cache")

		-- and the command has to leave a mark.  The shipped tbl12.Kill refuses to act more than
		-- 15000 studs from workspace.SpawnLocation -- a part most experiences do not have -- so
		-- the old reply was "Ran kill" about a player who was still standing
		local body = workspace:FindFirstChild(peers[1].Name)
		local life = body ~= nil and body:FindFirstChild("Humanoid") or nil
		if life ~= nil then
			life.Health = 100
			local spoken = pcall(run, peers[2], ";kill " .. peers[1].Name)
			MockRun(2)
			expect(";kill from chat puts the target down", spoken and life.Health <= 0,
				"health " .. tostring(life.Health))
			life.Health = 0
			expect("killing a player who is already down is refused",
				run(peers[2], ";kill " .. peers[1].Name) == false, "refused twice")
		else
			expect(";kill from chat puts the target down", false, "the mock has no humanoid to kill")
			expect("killing a player who is already down is refused", false, "no humanoid")
		end
	end
else
	expect("the admin page ships its controls", false,
		"roster=" .. tostring(roster ~= nil) .. " run=" .. tostring(run ~= nil) .. " peers=" .. #peers)
end

-- "eski control object kullanak ... hem arada karakteri bırakıyo hemde başka şeyleri tutamıyorum":
-- the invisible-under-the-map version of the ride worked against the script's own reach checks --
-- ownership is only granted for a body within 31 studs, the auto clicker grabs at 20 -- so nothing
-- else could be held while it ran, and the game's void checks reached the parked body and ended the
-- ride.  It follows its target again, like the original did, and it is hidden with a replicated
-- property (Transparency on parts we simulate ourselves) instead of by walking away.
local controlBind = lib.Options and lib.Options.ControlObject
local myRoot = character:FindFirstChild("HumanoidRootPart")
local peerBody = workspace:FindFirstChild(peers[1].Name)
local peerRoot = peerBody and peerBody:FindFirstChild("HumanoidRootPart")
local peerFrame = peerBody and peerBody:FindFirstChildWhichIsA("Humanoid")
if controlBind ~= nil and myRoot ~= nil and peerRoot ~= nil and peerFrame ~= nil then
	-- the feature is gated on checks an average place answers: a head the local client owns
	-- (Head > PartOwner), the Ragdolled child the humanoid guard looks for, a SpawnLocation to
	-- measure distance against, and a body under the cursor to ride.  They are seeded here rather
	-- than with the rest of the world because every one of them opens code paths the other gates
	-- expect to stay closed.
	local myHead = seed(character, "Head", "Part")
	seed(myHead, "PartOwner", "StringValue").Value = localPlayer.Name
	seed(humanoid, "Ragdolled", "Attachment")
	local spawnPoint = seed(workspace, "SpawnLocation", "SpawnLocation")
	spawnPoint.Position = Vector3.new(0, 5, 0)
	local victimOwner = nil
	for index, peer in ipairs(peers) do
		local body = workspace:FindFirstChild(peer.Name)
		local frame = body and body:FindFirstChildWhichIsA("Humanoid")
		if frame ~= nil then
			frame.Health = frame.MaxHealth
		end
		local head = body and body:FindFirstChild("Head")
		local tag = head and head:FindFirstChild("PartOwner")
		if tag == nil and head ~= nil then
			tag = seed(head, "PartOwner", "StringValue")
		end
		if tag ~= nil then
			tag.Value = localPlayer.Name
		end
		if index == 1 then
			victimOwner = tag
		end
	end

	-- a visible baseline: our own parts are opaque and collidable, and the name tag is on, so
	-- that "hidden" and "given back" both mean something below
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Transparency = 0
			part.CanCollide = true
			part.CanQuery = true
			part.Anchored = false
		end
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.AlwaysShow
	local shownTag = Enum.HumanoidDisplayDistanceType.AlwaysShow
	local hiddenTag = Enum.HumanoidDisplayDistanceType.None

	mouseStub.Target = peerRoot
	MockRaycastHit = peerRoot

	local controlKey = "K"
	controlBind:SetValue(controlKey)
	local pressed = { KeyCode = Enum.KeyCode.K, UserInputType = Enum.UserInputType.Keyboard }
	local input = game:GetService("UserInputService")

	-- the ride is alive while our root keeps trailing the body it drives, ten studs under it
	local function riding()
		local here = myRoot.CFrame.Position
		local there = peerRoot.CFrame.Position
		local gap = (here - (there + Vector3.new(0, -10, 0))).Magnitude
		return gap < 2, "gap=" .. string.format("%.1f", gap) .. " ours y=" .. tostring(here.Y)
			.. " target y=" .. tostring(there.Y)
	end
	-- how our body sits against the reach limits the script's own grab code uses: 31 studs for
	-- ownership, 20 for the auto clicker, and never below the plane parts are deleted at
	local function inReach()
		local here = myRoot.CFrame.Position
		local there = peerRoot.CFrame.Position
		-- the script's own Disable Void toggle sets this to (0/0) at load, and a nan plane is
		-- "never delete anything": only a number here can be compared against
		local plane = tonumber(workspace.FallenPartsDestroyHeight)
		if plane == nil or plane ~= plane then
			plane = -500
		end
		local gap = (here - there).Magnitude
		return gap <= 40 and here.Y > -40 and here.Y > plane,
			"gap=" .. string.format("%.1f", gap) .. " ours y=" .. tostring(here.Y)
			.. " plane=" .. tostring(plane)
	end
	-- invisible for every player means the replicated property, not a local one
	local function seeThrough()
		local hidden, opaque = 0, 0
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") then
				if part.Transparency == 1 then
					hidden = hidden + 1
				else
					opaque = opaque + 1
				end
			end
		end
		return hidden, opaque
	end
	local function localOnly()
		local count = 0
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") and part.LocalTransparencyModifier ~= 0 then
				count = count + 1
			end
		end
		return count
	end
	-- our character has to come back exactly as it was found: a part left non-colliding,
	-- unqueryable or transparent is a body that cannot hold anything afterwards
	local function givenBack()
		local wrong = 0
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart")
			and (part.Transparency ~= 0 or part.CanCollide ~= true or part.CanQuery ~= true
				or part.Anchored ~= false) then
				wrong = wrong + 1
			end
		end
		local named = humanoid.DisplayDistanceType
		return wrong == 0 and named == shownTag, wrong .. " parts still changed"
			.. " named=" .. tostring(named)
	end
	local function press()
		task.spawn(function() input.InputBegan:Fire(pressed, false) end)
		MockRun(8)
	end

	press()
	local hidden, opaque = seeThrough()
	expect("the ride makes our character invisible to every player", hidden > 0 and opaque == 0
		and humanoid.DisplayDistanceType == hiddenTag,
		hidden .. "/" .. (hidden + opaque) .. " parts invisible, named="
		.. tostring(humanoid.DisplayDistanceType))
	expect("the hiding is not a client-side trick", localOnly() == 0,
		localOnly() .. " parts hidden only on our screen")

	local held, where = riding()
	expect("the ride keeps holding the target it was pressed on", held, where)
	local reach, reachWhy = inReach()
	expect("the ride stays within reach of everything else we hold", reach, reachWhy)

	-- a game that repaints its characters must not bring us back into view mid-ride
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Transparency = 0
		end
	end
	MockRun(4)
	local repainted, stillVisible = seeThrough()
	expect("the hiding survives the game repainting our character", stillVisible == 0,
		stillVisible .. " parts visible again")

	-- the target is thrown upward: the ride follows it, it does not strand the body it drives
	peerRoot.CFrame = CFrame.new(0, 900, 0)
	peerRoot.Position = Vector3.new(0, 900, 0)
	MockRun(6)
	local followed, followWhy = riding()
	expect("a flailing target does not strand our character", followed, followWhy)
	local stillReach, stillWhy = inReach()
	expect("the ride is never left below the map while following", stillReach, stillWhy)

	-- "adamı kontrol ediyom kontrol etmeyi bırakıyo": the game takes the target back for a moment
	-- on every ragdoll, teleport and fling, and the ride used to end on the first one
	if victimOwner ~= nil then
		victimOwner.Value = "Nobody"
		MockRun(14)
		local kept, keptWhere = riding()
		expect("an ownership flicker does not drop the ride", kept, keptWhere)
		victimOwner.Value = localPlayer.Name
		MockRun(6)
	else
		expect("an ownership flicker does not drop the ride", false,
			"the victim has no PartOwner tag to take away")
	end

	-- "tekrar T'ye bastığımda kontrolü durdursun": the same press has to give the body back
	press()
	local back, backWhy = givenBack()
	expect("pressing the bind a second time gives our character back", back and not riding(),
		backWhy)

	-- and the ride has to arm again afterwards: a state left behind is a feature that cannot be
	-- used a second time, which is what "başka şeyleri tutamıyorum" felt like
	press()
	local again, againWhere = riding()
	expect("another target can be ridden after the first ride ended", again, againWhere)

	press()
	local clean, cleanWhy = givenBack()
	expect("the ride leaves nothing of our character changed", clean, cleanWhy)

	-- the ride still ends when the body under it stops being a body: the loop's own guard
	peerFrame.Health = 0
	MockRun(8)
	local dropped, droppedWhy = givenBack()
	expect("control player gives the character back when the ride ends", dropped, droppedWhy)

	for _, peer in ipairs(peers) do
		local body = workspace:FindFirstChild(peer.Name)
		local frame = body and body:FindFirstChildWhichIsA("Humanoid")
		if frame ~= nil then
			frame.Health = frame.MaxHealth
		end
	end
	peerRoot.CFrame = CFrame.new(0, 5, 0)
	peerRoot.Position = Vector3.new(0, 5, 0)
	MockRun(4)

	-- "methods kısmına control ekle, control objects ekle": the Method page's dropdown now carries
	-- the ride as well, so selecting that entry and pressing the page's own apply button has to
	-- hold the target and hide our body exactly like the bind does.
	local rideLabel = "Control Player"
	local offered = false
	for _, label in ipairs(methods ~= nil and methods.Values or {}) do
		if label == rideLabel then offered = true break end
	end
	expect("the methods list offers riding a target", offered,
		rideLabel .. " is" .. (offered and "" or " not") .. " in the methods list")

	if offered and methods ~= nil and applyMethodsButton ~= nil and targetPick ~= nil then
		mouseStub.Target = peerRoot
		MockRaycastHit = peerRoot
		targetPick:SetValue({ [peers[1]] = true })
		methods:SetValue({ [rideLabel] = true })
		applyMethodsButton.Func()
		MockRun(8)
		local applied, appliedWhere = riding()
		expect("applying the methods list holds the target", applied, appliedWhere)
		local appliedHidden, appliedVisible = seeThrough()
		expect("the methods list hides our character too", appliedVisible == 0,
			appliedVisible .. " parts left visible")

		-- the two entry points share one state, so the bind has to end a ride the dropdown started
		press()
		local letGo, why = givenBack()
		expect("the bind also stops a ride started from the methods list", letGo and not riding(), why)

		local ridden = workspace:FindFirstChild(peers[1].Name)
		local riddenFrame = ridden and ridden:FindFirstChildWhichIsA("Humanoid")
		if riddenFrame ~= nil then
			riddenFrame.Health = riddenFrame.MaxHealth
		end

		-- "arada control v1.1 yap oda fark olarak tutmada hani grab & auras sayfasındaki infinite
		-- varya o olsun öyle tutsun": the same list offers the ride held the way that mode holds a
		-- part, so choosing it has to take the target over as well.
		local holdLabel = "Control v1.1"
		local holdOffered = false
		for _, label in ipairs(methods.Values or {}) do
			if label == holdLabel then holdOffered = true break end
		end
		expect("the methods list offers the infinite hold as well", holdOffered,
			holdLabel .. " is" .. (holdOffered and "" or " not") .. " in the methods list")

		if holdOffered then
			mouseStub.Target = peerRoot
			MockRaycastHit = peerRoot
			targetPick:SetValue({ [peers[1]] = true })
			methods:SetValue({ [holdLabel] = true })
			applyMethodsButton.Func()
			MockRun(8)
			local v11Held, v11Why = riding()
			expect("applying the infinite hold takes the target too", v11Held, v11Why)
			local v11Hidden, v11Shown = seeThrough()
			expect("the infinite hold hides our character as well", v11Shown == 0,
				v11Shown .. " parts left visible")

			-- the ride is running in the other mode, so the bind of the ride that is running is
			-- the one that ends it
			local holdBind = lib.Options and lib.Options.ControlObjectHold
			if holdBind ~= nil then
				holdBind:SetValue("L")
				task.spawn(function()
					input.InputBegan:Fire({ KeyCode = Enum.KeyCode.L,
						UserInputType = Enum.UserInputType.Keyboard }, false)
				end)
				MockRun(8)
				local ended, endWhy = givenBack()
				expect("the infinite hold gives the character back when it is pressed again",
					ended and not riding(), endWhy)
			else
				expect("the infinite hold gives the character back when it is pressed again", false,
					"no Control v1.1 bind row")
			end
			local ridden2 = workspace:FindFirstChild(peers[1].Name)
			local frame2 = ridden2 and ridden2:FindFirstChildWhichIsA("Humanoid")
			if frame2 ~= nil then frame2.Health = frame2.MaxHealth end
		else
			expect("applying the infinite hold takes the target too", false, "not offered")
			expect("the infinite hold hides our character as well", false, "not offered")
			expect("the infinite hold gives the character back when it is pressed again", false,
				"not offered")
		end
		methods:SetValue({})
	else
		expect("applying the methods list holds the target", false,
			"dropdown=" .. tostring(methods ~= nil)
			.. " button=" .. tostring(applyMethodsButton ~= nil))
		expect("the methods list hides our character too", false, "nothing applied")
		expect("the bind also stops a ride started from the methods list", false, "nothing applied")
	end
	-- "arada control v1.1 yap oda fark olarak tutmada hani grab & auras sayfasındaki infinite
	-- varya o olsun öyle tutsun control edilen oyuncuları": the second variant is its own row on
	-- the grab page, and what differs is the frames in between.  The renamed ride takes the body
	-- and drives it; the infinite hold keeps firing the game's own grab for the target, which is
	-- the whole of what bundle.Grabs.Infinite does to a part it never lets go of.
	local holdBind = lib.Options and lib.Options.ControlObjectHold
	local ownerRemote = MockGrabRemotes and MockGrabRemotes.SetNetworkOwner
	local function ticks(count)
		local beat = game:GetService("RunService").Heartbeat
		for _ = 1, count do
			beat:Fire(0.016, 0.016)
			MockRun(1)
		end
	end
	local function grabbed()
		if MockRemoteHits == nil or ownerRemote == nil then return -1 end
		return MockRemoteHits(ownerRemote)
	end
	local holdReady = holdBind ~= nil and ownerRemote ~= nil and MockRemoteHits ~= nil

	if holdReady then
		local holdPressed = { KeyCode = Enum.KeyCode.J, UserInputType = Enum.UserInputType.Keyboard }
		holdBind:SetValue("J")
		local function pressHold()
			task.spawn(function() input.InputBegan:Fire(holdPressed, false) end)
			MockRun(8)
		end

		mouseStub.Target = peerRoot
		MockRaycastHit = peerRoot

		press()
		local followHeld, followWhy = riding()
		local claimed = grabbed()
		ticks(12)
		local followFires = grabbed() - claimed

		expect("the renamed ride holds the player from its own bind row", followHeld, followWhy)
		expect("the infinite hold has a keybind row of its own",
			holdBind ~= nil and drawnRow(holdBind), "row=" .. tostring(holdBind ~= nil))

		press()
		pressHold()
		local holdHeld, holdWhy = riding()
		local holdBefore = grabbed()
		ticks(12)
		local holdFires = grabbed() - holdBefore
		expect("the infinite hold re-fires the grab on every frame of the ride",
			holdHeld and holdFires >= 8 and holdFires > followFires + 4,
			"infinite=" .. holdFires .. " follow=" .. followFires .. " held=" .. tostring(holdHeld)
			.. " " .. holdWhy)

		-- asking for the other variant switches the hold; it does not end the ride, and it does
		-- not leave a second one running behind the first
		press()
		local switched, switchedWhy = riding()
		local switchedBefore = grabbed()
		ticks(12)
		expect("switching variants keeps the same target held", switched, switchedWhy)
		expect("switching back to the plain ride stops the endless re-fire",
			grabbed() - switchedBefore < 8, "fires=" .. tostring(grabbed() - switchedBefore))
		press()

		local letGo, letGoWhy = givenBack()
		expect("the infinite hold leaves nothing of our character changed", letGo and not riding(),
			letGoWhy)

		-- the ride and the invisibility switch hide the same body: ending a ride may not clear a
		-- switch the player never turned off, and switching off may not leave the body hidden
		local invisibleToggle = (lib.Toggles or {}).InvisibleT
		if invisibleToggle ~= nil then
			press()
			invisibleToggle:SetValue(true)
			press()
			local stillHidden = 0
			for _, part in ipairs(character:GetDescendants()) do
				if part:IsA("BasePart") and part.Transparency ~= 1 then stillHidden += 1 end
			end
			expect("an ending ride does not undo a switched-on invisibility", stillHidden == 0,
				stillHidden .. " parts visible again")
			invisibleToggle:SetValue(false)
			local cameBack = 0
			for _, part in ipairs(character:GetDescendants()) do
				if part:IsA("BasePart") and part.Transparency ~= 0 then cameBack += 1 end
			end
			expect("switching the invisibility off after a ride brings the body back", cameBack == 0,
				cameBack .. " parts still hidden")
		else
			expect("an ending ride does not undo a switched-on invisibility", false, "no toggle")
			expect("switching the invisibility off after a ride brings the body back", false,
				"no toggle")
		end
		-- "alttaki bi eşyayı tutcam derken targetlediğimiz adamı tutuyoruz sürekli bu yüzden
		-- eşyaları tutamyoruz ... şey yap, targetlenen oyuncuyu tutamayalım": the game holds one
		-- thing at a time.  Everything the player picks up shares a single weld
		-- (workspace.GrabParts.GrabPart.WeldConstraint.Part1), and the endless re-fire took that one
		-- slot back for the ridden body on every frame, so an object left the player's hands the
		-- instant it was grabbed.  The ride now yields the slot, and takes it back when it is free.
		local slot = MockGrabSlot
		local crate = nil
		if slot ~= nil and slot.Weld ~= nil and MockFiresOn ~= nil then
			peerFrame.Health = peerFrame.MaxHealth
			mouseStub.Target = peerRoot
			MockRaycastHit = peerRoot
			crate = seed(slot.Parts, "WoodenCrate", "Part")

			-- pressed while the player already has something in hand: no line is taken at all
			slot.Weld.Part1 = crate
			local heldBefore = MockFiresOn(peerRoot, "SetNetworkOwner")
			pressHold()
			ticks(12)
			expect("a ride pressed while an object is held leaves that object in the slot",
				MockFiresOn(peerRoot, "SetNetworkOwner") == heldBefore and slot.Weld.Part1 == crate,
				"fires=" .. (MockFiresOn(peerRoot, "SetNetworkOwner") - heldBefore)
				.. " rewelded=" .. tostring(slot.Weld.Part1 ~= crate))
			local yieldOn, yieldOnWhy = riding()
			expect("a ride that yields the grab slot is still a ride", yieldOn, yieldOnWhy)

			-- the object is let go: the hold is a hold again, frame after frame
			slot.Weld.Part1 = nil
			ticks(6)
			local freeBefore = MockFiresOn(peerRoot, "SetNetworkOwner")
			ticks(12)
			expect("the ride takes the grab slot back once the object is let go",
				MockFiresOn(peerRoot, "SetNetworkOwner") - freeBefore >= 8 and slot.Weld.Part1 == peerRoot,
				"fires=" .. (MockFiresOn(peerRoot, "SetNetworkOwner") - freeBefore)
				.. " slot=" .. tostring(slot.Weld.Part1 ~= peerRoot))

			-- and an object picked up mid-ride is not torn away: the line the ride held is handed
			-- back once, and then nothing is re-claimed while the slot is busy
			local backBefore = MockFiresOn(peerRoot, "DestroyGrabLine")
			slot.Weld.Part1 = crate
			ticks(3)
			local handed = MockFiresOn(peerRoot, "DestroyGrabLine") - backBefore
			local idleBefore = MockFiresOn(peerRoot, "SetNetworkOwner")
			ticks(12)
			expect("the infinite hold gives its grab line back to an object the player picks up",
				handed == 1, "lines handed back=" .. handed)
			expect("the ride leaves the object in the slot while it waits",
				MockFiresOn(peerRoot, "SetNetworkOwner") == idleBefore and slot.Weld.Part1 == crate,
				"fires=" .. (MockFiresOn(peerRoot, "SetNetworkOwner") - idleBefore)
				.. " rewelded=" .. tostring(slot.Weld.Part1 ~= crate))

			-- handing the line back may not be the end of the ride: the whole point of yielding the
			-- slot is to hold the object and keep driving the target at the same time
			MockWatchCFrame(peerRoot)
			-- a ride that is still driving follows a target that moves; a dead one leaves our body
			-- parked where it stopped, so the target is thrown across the map and chased
			peerRoot.CFrame = CFrame.new(140, 60, 140)
			ticks(4)
			local droveBack, droveWhy = riding()
			expect("the ride keeps driving the target after handing its grab line back",
				droveBack and MockCFrameHits(peerRoot) > 0,
				"writes=" .. MockCFrameHits(peerRoot) .. " " .. droveWhy)
			press()
		else
			expect("a ride pressed while an object is held leaves that object in the slot", false,
				"no grab slot")
			expect("a ride that yields the grab slot is still a ride", false, "no grab slot")
			expect("the ride takes the grab slot back once the object is let go", false, "no grab slot")
			expect("the infinite hold gives its grab line back to an object the player picks up", false,
				"no grab slot")
			expect("the ride leaves the object in the slot while it waits", false, "no grab slot")
			expect("the ride keeps driving the target after handing its grab line back", false,
				"no grab slot")
		end
		if crate ~= nil then
			crate:Destroy()
		end
		-- two shapes the yielding hold leaves behind.  First: the ride also asks for the body back
		-- every twentieth frame through system.SNO, and that call reaches into the game's own grab
		-- from the inside -- without the same guard an object stayed in the player's hands for at
		-- most nineteen frames, which is the "şimdi oldu, az önce oldu" flicker.  Second: a body the
		-- game holds with a grab weld is read by the engine as sitting on something, and the Seated
		-- state is what the animation plays off -- "oyuncu hep oturuyo gözüküyo ... zıplayınca
		-- 1-2 saniyeliğine yürüyo gibi gözüküyo" is that state, and a jump is the only thing that
		-- ever escaped it.
		if slot ~= nil and slot.Weld ~= nil and MockFiresOn ~= nil and MockStateRefused ~= nil then
			peerFrame.Health = peerFrame.MaxHealth
			mouseStub.Target = peerRoot
			MockRaycastHit = peerRoot
			crate = seed(slot.Parts, "WoodenCrate", "Part")
			pressHold()
			ticks(8)
			expect("the ride takes the seated state away from the body it is holding",
				MockStateRefused(peerFrame, Enum.HumanoidStateType.Seated) == true,
				"refused=" .. tostring(MockStateRefused(peerFrame, Enum.HumanoidStateType.Seated)))

			-- a body left in the seated pose is stood out of it, and a body that is already walking
			-- is left alone: the push happens on the pose, not on every frame
			peerFrame.Sit = true
			peerFrame.State = Enum.HumanoidStateType.Seated
			local pushedBefore = MockStateAsk(peerFrame)
			ticks(3)
			local pushedAfter = MockStateAsk(peerFrame)
			expect("a target left in the seated pose is stood out of it",
				peerFrame.Sit == false and pushedAfter > pushedBefore
				and peerFrame.State ~= Enum.HumanoidStateType.Seated,
				"sit=" .. tostring(peerFrame.Sit) .. " asks=" .. (pushedAfter - pushedBefore)
				.. " state=" .. tostring(peerFrame.State))
			local idleBefore = MockStateAsk(peerFrame)
			ticks(12)
			expect("a target that is already walking is not pushed every frame",
				MockStateAsk(peerFrame) == idleBefore,
				"asks=" .. (MockStateAsk(peerFrame) - idleBefore))

			-- the ride has to be stepped down before it can be let go: the first press switches the
			-- hold back to the plain ride, the second one ends it and calls the restore
			press()
			press()
			expect("the seated state is given back with the character",
				MockStateRefused(peerFrame, Enum.HumanoidStateType.Seated) == false,
				"still refused")
		else
			expect("the ride takes the seated state away from the body it is holding", false,
				"no state refusal in the harness")
			expect("a target left in the seated pose is stood out of it", false,
				"no state refusal in the harness")
			expect("a target that is already walking is not pushed every frame", false,
				"no state refusal in the harness")
			expect("the seated state is given back with the character", false,
				"no state refusal in the harness")
		end
		-- "mesala tavuk oluyorum ... o tavukta surekli bi yukarı inip cıkıyorum ... bos bos
		-- dursam bile zıplıyo gibi duruyo, 3 cm 3 cm cıkıp iniyor" -- and the player's own answer to
		-- it: "defense sayfasındaki anti-fling [objects noclip] onu acınca bu olmuyo".  Turning
		-- collisions off stops the hopping, which pins it: the ride noclips the parts of both bodies
		-- that exist when it is pressed, and a costume that dresses the player afterwards grows
		-- limbs the ride never saw.  Those stay solid, and a body parked under another one is
		-- pushed up by the physics correction on every step -- a few centimetres, forever.
		if peerBody ~= nil and character ~= nil then
			peerFrame.Health = peerFrame.MaxHealth
			humanoid.Health = humanoid.MaxHealth
			mouseStub.Target = peerRoot
			MockRaycastHit = peerRoot
			pressHold()
			ticks(4)
			local wing = seed(peerBody, "ChickenWing", "Part")
			local ourWing = seed(character, "ChickenCostume", "Part")
			wing.Transparency = 0
			ourWing.Transparency = 0
			ticks(24)
			expect("a limb the costume grew mid-ride is taken out of the way",
				wing.CanCollide == false,
				"collide=" .. tostring(wing.CanCollide))
			expect("our own new limb is hidden like the rest of the riding body",
				ourWing.CanCollide == false and ourWing.Transparency == 1,
				"collide=" .. tostring(ourWing.CanCollide)
				.. " transparency=" .. tostring(ourWing.Transparency))
			MockWatchWrite(wing, "CanCollide")
			MockWatchWrite(ourWing, "Transparency")
			ticks(24)
			local wingWrites = MockWriteHits(wing, "CanCollide")
			local ourWrites = MockWriteHits(ourWing, "Transparency")
			expect("a part that is already out of the way is not rewritten every frame",
				wingWrites == 0 and ourWrites == 0,
				"collide=" .. wingWrites .. " transparency=" .. ourWrites)
			-- the ride has to be stepped down before it can be let go, and both parts handed back
			press()
			press()
			expect("a part that arrived mid-ride is given back as it was found",
				wing.CanCollide == true and ourWing.Transparency == 0,
				"collide=" .. tostring(wing.CanCollide)
				.. " transparency=" .. tostring(ourWing.Transparency))
			wing:Destroy()
			ourWing:Destroy()
		else
			expect("a limb the costume grew mid-ride is taken out of the way", false, "no bodies")
			expect("our own new limb is hidden like the rest of the riding body", false, "no bodies")
			expect("a part that is already out of the way is not rewritten every frame", false,
				"no bodies")
			expect("a part that arrived mid-ride is given back as it was found", false, "no bodies")
		end

		-- "adam ragdoll girince infjump gibi bişi oluyo" and, one report later, "bu seferde
		-- ragdoll girince kontrol edemiyoruz" are the same body seen from two sides.  A ragdolled
		-- humanoid has no working joints, so it cannot be driven at all: a ride that writes a
		-- CFrame onto it every frame fights the game's own forces and throws the player upward
		-- once per frame, while a ride that writes nothing hands them to the ragdoll and loses
		-- control.  The ride has to stand the target back up, and only wait when the game refuses.
		local targetTag = seed(peerFrame, "Ragdolled", "BoolValue")
		local ragdollEnded = MockGameRemotes.RagdollRemote
		MockWatchCFrame(peerRoot)
		MockWatchCFrame(myRoot)

		pressHold()
		ticks(6)
		local droveTarget = MockCFrameHits(peerRoot)
		local droveUs = MockCFrameHits(myRoot)
		expect("the ride writes onto the target it is driving", droveTarget > 0 and droveUs > 0,
			"target=" .. droveTarget .. " ours=" .. droveUs)

		-- a Humanoid.Jump left set is the classic infinite jump, so the press is spent for exactly
		-- one frame and then cleared -- including while the target is on the ground
		MockWatchWrite(peerFrame, "Jump")
		input.JumpRequest:Fire()
		ticks(3)
		local jumpWrites, jumpArmed = MockWriteHits(peerFrame, "Jump")
		expect("a jump press makes the target jump once, not forever",
			jumpArmed == 1 and jumpWrites >= 2 and peerFrame.Jump == false,
			"armed " .. jumpArmed .. " of " .. jumpWrites .. " frames, flag=" .. tostring(peerFrame.Jump))

		-- the ragdoll this game actually uses: the marker goes, the joints come back, and the
		-- target is driven again instead of being lost
		local peerJoint = seed(peerRoot, "RootJoint", "Motor6D")
		local peerSocket = seed(peerRoot, "NeckSocket", "BallSocketConstraint")
		peerJoint.Enabled = false
		peerSocket.Enabled = true
		targetTag.Value = true
		local stoodTarget = MockCFrameHits(peerRoot)
		local stoodAsk = MockRemoteHits(ragdollEnded)
		ticks(8)
		expect("the ride stands a ragdolled target back up and keeps driving them",
			targetTag.Value == false and MockCFrameHits(peerRoot) > stoodTarget,
			"marker=" .. tostring(targetTag.Value) .. " writes=" .. MockCFrameHits(peerRoot))
		expect("the ride ends the ragdoll through the game's own remote",
			MockRemoteHits(ragdollEnded) > stoodAsk, "never fired")
		expect("the ride puts the target's own joints back when they ragdoll",
			peerJoint.Enabled == true and peerSocket.Enabled == false,
			"joint=" .. tostring(peerJoint.Enabled) .. " socket=" .. tostring(peerSocket.Enabled))

		-- but a ragdoll the game insists on is a body being thrown around, and writing onto that
		-- one is the launch: no CFrame, no push, no re-grab, and the ride is not ended either
		MockRagdollKeeper[targetTag] = true
		targetTag.Value = true
		MockWatchWrite(peerFrame, "Jump")
		local restTarget, restUs = MockCFrameHits(peerRoot), MockCFrameHits(myRoot)
		local restFires, restAsk = grabbed(), MockRemoteHits(ragdollEnded)
		ticks(8)
		local restFrames, restArmed = MockWriteHits(peerFrame, "Jump")
		expect("a ragdoll the game insists on is left to the game's own forces",
			MockCFrameHits(peerRoot) == restTarget and restFrames >= 6 and restArmed == 0,
			tostring(MockCFrameHits(peerRoot) - restTarget) .. " writes onto a body that is down, "
			.. restFrames .. " waiting frames, " .. restArmed .. " of them armed")
		expect("our body is not parked under a ragdolled target",
			MockCFrameHits(myRoot) == restUs,
			tostring(MockCFrameHits(myRoot) - restUs) .. " writes while the target is down")
		expect("the infinite hold does not re-grab a body that is down",
			grabbed() - restFires == 0, tostring(grabbed() - restFires) .. " re-grabs")
		local asked = MockRemoteHits(ragdollEnded) - restAsk
		expect("the ride keeps asking a game that will not stand the target up",
			asked >= 1, "asked once and gave up")
		expect("the ride asks the game on a schedule, not on every frame", asked == 1,
			asked .. " asks in eight frames")
		local heldOn, heldWhy = riding()
		expect("a ride waiting on a ragdoll does not drop the player", heldOn, heldWhy)

		-- the moment the game lets go, the ride has them again
		MockRagdollKeeper[targetTag] = nil
		targetTag.Value = false
		ticks(8)
		local took, tookWhy = riding()
		expect("the ride takes the target back once the ragdoll is over",
			took and MockCFrameHits(peerRoot) > restTarget,
			tookWhy .. " writes=" .. tostring(MockCFrameHits(peerRoot) - restTarget))

		-- a game that only reports the ragdoll through the humanoid's state, and keeps it there,
		-- has to be waited out the same way
		MockRagdollKeeper[peerFrame] = true
		peerFrame:ChangeState(Enum.HumanoidStateType.Physics)
		local stateTarget, stateUs = MockCFrameHits(peerRoot), MockCFrameHits(myRoot)
		local stateAsks = MockStateAsk(peerFrame)
		ticks(8)
		local stateAsked, stateWanted = MockStateAsk(peerFrame)
		expect("the ride asks a body held down by state to stand up too",
			stateAsked > stateAsks and stateWanted == Enum.HumanoidStateType.Running,
			stateAsked - stateAsks .. " asks, last=" .. tostring(stateWanted))
		expect("a ragdoll the game reports by state is waited out too",
			MockCFrameHits(peerRoot) == stateTarget and MockCFrameHits(myRoot) == stateUs,
			"target=" .. tostring(MockCFrameHits(peerRoot) - stateTarget)
			.. " ours=" .. tostring(MockCFrameHits(myRoot) - stateUs))
		MockRagdollKeeper[peerFrame] = nil
		peerFrame:ChangeState(Enum.HumanoidStateType.Running)
		ticks(8)
		local stateBack, stateWhy = riding()
		expect("the ride drives again once the body is off the ground", stateBack, stateWhy)

		-- a target that never gets up still has to be let go: the guard sits after the "is this
		-- ride still wanted" check, so the release wins on a body that is down too
		peerFrame:ChangeState(Enum.HumanoidStateType.Physics)
		pressHold()
		ticks(4)
		local released, releasedWhy = riding()
		expect("the ride lets go of a target that is still down", released == false,
			"still driven: " .. releasedWhy)

		targetTag:Destroy()
		local restClean, restCleanWhy = givenBack()
		expect("a ride that waited out a ragdoll still gives the character back", restClean,
			restCleanWhy)
	else
		expect("the renamed ride holds the player from its own bind row", false,
			"bind=" .. tostring(holdBind ~= nil) .. " remote=" .. tostring(ownerRemote ~= nil))
		expect("the infinite hold has a keybind row of its own", false, "no row")
		expect("the infinite hold re-fires the grab on every frame of the ride", false,
			"the grab remote is not reachable")
		expect("switching variants keeps the same target held", false, "no hold bind")
		expect("switching back to the plain ride stops the endless re-fire", false, "no hold bind")
		expect("the infinite hold leaves nothing of our character changed", false, "no hold bind")
		expect("an ending ride does not undo a switched-on invisibility", false, "no hold bind")
		expect("switching the invisibility off after a ride brings the body back", false,
			"no hold bind")
		expect("the ride writes onto the target it is driving", false, "no hold bind")
		expect("a jump press makes the target jump once, not forever", false, "no hold bind")
		expect("the ride stands a ragdolled target back up and keeps driving them", false,
			"no hold bind")
		expect("the ride ends the ragdoll through the game's own remote", false, "no hold bind")
		expect("the ride puts the target's own joints back when they ragdoll", false,
			"no hold bind")
		expect("a ragdoll the game insists on is left to the game's own forces", false,
			"no hold bind")
		expect("the ride keeps asking a game that will not stand the target up", false,
			"no hold bind")
		expect("the ride asks the game on a schedule, not on every frame", false, "no hold bind")
		expect("a ride waiting on a ragdoll does not drop the player", false, "no hold bind")
		expect("the ride takes the target back once the ragdoll is over", false, "no hold bind")
		expect("our body is not parked under a ragdolled target", false, "no hold bind")
		expect("the infinite hold does not re-grab a body that is down", false, "no hold bind")
		expect("the ride takes the target back when they stand up", false, "no hold bind")
		expect("the ride asks a body held down by state to stand up too", false, "no hold bind")
		expect("a ragdoll the game reports by state is waited out too", false, "no hold bind")
		expect("the ride drives again once the body is off the ground", false, "no hold bind")
		expect("the ride lets go of a target that is still down", false, "no hold bind")
		expect("a ride that waited out a ragdoll still gives the character back", false,
			"no hold bind")
	end

	-- "control objects ismini control player yap": nowhere in the built menu may the ride still be
	-- called an object -- the option keys stay, the words the player reads do not
	local stale, staleWhere = 0, ""
	local function readCaptions(node, depth)
		if node == nil or depth > 14 then return end
		local ok, value = pcall(function() return node.Text end)
		if ok and type(value) == "string" and value:find("Control Object", 1, true) then
			stale += 1
			if staleWhere == "" then staleWhere = value end
		end
		local listed, kids = pcall(function() return node:GetChildren() end)
		if listed and type(kids) == "table" then
			for _, child in ipairs(kids) do
				if child ~= nil then readCaptions(child, depth + 1) end
			end
		end
	end
	readCaptions(game:GetService("CoreGui"), 0)
	expect("no caption in the menu calls the ride an object any more", stale == 0,
		stale .. " captions, first: " .. staleWhere)
else
	-- the harness lost something the ride needs: say which, rather than pass silently
	local missing = "bind=" .. tostring(controlBind ~= nil) .. " root=" .. tostring(myRoot ~= nil)
		.. " target=" .. tostring(peerRoot ~= nil) .. " frame=" .. tostring(peerFrame ~= nil)
	expect("the ride makes our character invisible to every player", false, missing)
	expect("the hiding is not a client-side trick", false, missing)
	expect("the ride keeps holding the target it was pressed on", false, missing)
	expect("the ride stays within reach of everything else we hold", false, missing)
	expect("the hiding survives the game repainting our character", false, missing)
	expect("a flailing target does not strand our character", false, missing)
	expect("the ride is never left below the map while following", false, missing)
	expect("an ownership flicker does not drop the ride", false, missing)
	expect("pressing the bind a second time gives our character back", false, missing)
	expect("another target can be ridden after the first ride ended", false, missing)
	expect("the ride leaves nothing of our character changed", false, missing)
	expect("control player gives the character back when the ride ends", false, missing)
	expect("the methods list offers riding a target", false, missing)
	expect("applying the methods list holds the target", false, missing)
	expect("the methods list hides our character too", false, missing)
	expect("the bind also stops a ride started from the methods list", false, missing)
end

-- whatever happened above, the cursor is nobody's body again
mouseStub.Target = nil
MockRaycastHit = nil

-- "herkesin görebilceği bi görünmezlik yap, client side olmasını istemiyorum": an invisibility that
-- reaches the server.  Our own client simulates our character, so its parts' Transparency and
-- CastShadow replicate to every player; LocalTransparencyModifier -- what a client-side invisibility
-- is built out of -- hides the body on one screen and on that screen only, and is not used here.
local runService = game:GetService("RunService")
-- the shell's own signals are never fired by MockRun: a feature that keeps something applied
-- every frame has to be driven the way a real client drives it
local function frames(count)
	for _ = 1, count do
		runService.Heartbeat:Fire(0.016, 0.016)
	end
	MockRun(2)
end
local invisible = (lib.Toggles and lib.Toggles.InvisibleT) or (lib.Options and lib.Options.InvisibleT)
if invisible ~= nil and myRoot ~= nil then
	local section = invisible.Parent
	local titled = section ~= nil and tostring(section.Name or section.Title or "?") or "no parent"
	expect("the invisibility is offered next to the other character looks",
		titled:find("Character", 1, true) ~= nil, "the toggle sits in " .. titled)

	-- a baseline to be reversed against: partly see-through parts, shadows on, name and health
	-- bar above the head
	local BASE = 0.25
	local function dressUp()
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") then
				part.Transparency = BASE
				part.CastShadow = true
			end
		end
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.AlwaysShow
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysShow
	end
	local function survey()
		local hidden, visible = 0, 0
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") then
				if part.Transparency == 1 then
					hidden = hidden + 1
				else
					visible = visible + 1
				end
			end
		end
		return hidden, visible
	end
	-- the difference between an invisibility and a screensaver: a part made invisible for us only
	-- is still drawn for everyone else
	local function onlyOnOurScreen()
		local count = 0
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") and part.LocalTransparencyModifier ~= 0 then
				count = count + 1
			end
		end
		return count
	end
	local function repaint(value)
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") then
				part.Transparency = value
			end
		end
	end

	dressUp()
	local standing = myRoot.CFrame.Position.Y

	invisible:SetValue(true)
	frames(20)
	local gone, left = survey()
	expect("the invisibility hides our character from every player", gone > 0 and left == 0,
		gone .. "/" .. (gone + left) .. " parts invisible")
	expect("the invisibility is not a client-side trick", onlyOnOurScreen() == 0 and left == 0,
		onlyOnOurScreen() .. " parts hidden on our screen only")
	expect("the name tag goes with the body",
		humanoid.DisplayDistanceType == Enum.HumanoidDisplayDistanceType.None,
		tostring(humanoid.DisplayDistanceType))
	expect("the body casts no shadow either", myRoot.CastShadow == false,
		tostring(myRoot.CastShadow))

	-- nothing about it moves us: parking the body out of sight is what broke every grab the
	-- script makes, so an invisibility has to leave the character standing where it stands
	expect("the invisibility leaves the body where it stands",
		myRoot.Anchored == false and myRoot.CanCollide == true
		and math.abs(myRoot.CFrame.Position.Y - standing) < 1,
		"anchored=" .. tostring(myRoot.Anchored) .. " collide=" .. tostring(myRoot.CanCollide)
		.. " y=" .. tostring(myRoot.CFrame.Position.Y) .. " was=" .. tostring(standing))

	-- the game dresses its characters on its own frames, so a single application would be
	-- undone the moment it repaints
	repaint(0)
	frames(20)
	local kept, lost = survey()
	expect("the invisibility survives the game repainting our character", lost == 0,
		lost .. " parts visible again")

	-- and neither can something that appears on the body afterwards: a respawn, an accessory,
	-- a tool handed to us
	local late = seed(character, "LateHat", "Part")
	late.Transparency = 0
	frames(20)
	expect("what appears on the body afterwards is hidden too", late.Transparency == 1,
		"the new part is at " .. tostring(late.Transparency))

	invisible:SetValue(false)
	frames(20)
	local stillGone = 0
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") and part.Transparency == 1 then
			stillGone = stillGone + 1
		end
	end
	expect("switching it off gives the character back", stillGone == 0
		and myRoot.Transparency == BASE and myRoot.CastShadow == true
		and humanoid.DisplayDistanceType == Enum.HumanoidDisplayDistanceType.AlwaysShow
		and humanoid.HealthDisplayType == Enum.HumanoidHealthDisplayType.AlwaysShow,
		stillGone .. " parts left invisible, root=" .. tostring(myRoot.Transparency)
		.. " shadow=" .. tostring(myRoot.CastShadow)
		.. " named=" .. tostring(humanoid.DisplayDistanceType))

	-- the per-frame keeper has to die with the toggle, otherwise it fights every feature that
	-- dresses the character afterwards
	repaint(0.5)
	frames(20)
	local creeping = 0
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") and part.Transparency == 1 then
			creeping = creeping + 1
		end
	end
	expect("switching it off stops the loop that keeps the body hidden", creeping == 0,
		creeping .. " parts were hidden again after the toggle was switched off")

	-- and the whole thing has to work twice, not be a one-shot
	invisible:SetValue(true)
	frames(20)
	local again, againVisible = survey()
	expect("the invisibility can be switched on a second time", againVisible == 0 and again > 0,
		againVisible .. " parts visible on the second switch")
	invisible:SetValue(false)
	frames(20)

	dressUp()
	local stray = character:FindFirstChild("LateHat")
	if stray ~= nil then
		stray:Destroy()
	end
else
	expect("the invisibility is offered next to the other character looks", false,
		"the visual page has no invisibility toggle")
	expect("the invisibility hides our character from every player", false, "no toggle")
	expect("the invisibility is not a client-side trick", false, "no toggle")
	expect("the name tag goes with the body", false, "no toggle")
	expect("the body casts no shadow either", false, "no toggle")
	expect("the invisibility leaves the body where it stands", false, "no toggle")
	expect("the invisibility survives the game repainting our character", false, "no toggle")
	expect("what appears on the body afterwards is hidden too", false, "no toggle")
	expect("switching it off gives the character back", false, "no toggle")
	expect("switching it off stops the loop that keeps the body hidden", false, "no toggle")
	expect("the invisibility can be switched on a second time", false, "no toggle")
end


-- every member the shell touched that its instances do not have
local audit = MockMemberAudit or {}
local touched, reported = 0, {}
for token, hit in pairs(audit) do
	touched += 1
	if #reported < 12 then table.insert(reported, token .. " x" .. tostring(hit.count)) end
end
table.sort(reported)
if touched > 0 then
	print("[boot] unknown instance members touched: " .. touched)
	for _, line in ipairs(reported) do print("   " .. line) end
end
expect("the menu never touches a member Roblox does not have", touched == 0,
	touched .. " kinds: " .. table.concat(reported, ", "))

local warnings = MockWarnings or {}
print("[boot] warnings captured: " .. #warnings)
for index = 1, math.min(#warnings, 30) do
	local line = tostring(warnings[index])
	if not line:find("%[Resonance%] Target ") then print("   warn: " .. line:sub(1, 190)) end
end
print("[boot] VERDICT: " .. (ok and (menu and "MENU BUILT" or "no menu gui") or "MAIN THREW")
	.. " | checks " .. (expectations - failures) .. "/" .. expectations)

-- compose.mjs cannot read a Lua return value, so a failed check has to throw: that is what
-- makes `.tools/ship.sh --check` able to stop a ship.
if failures > 0 or not ok then
	error("[boot] " .. tostring(failures) .. " check(s) failed" .. (ok and "" or " (Main threw)"), 0)
end
return ok and failures == 0 and 0 or 1
