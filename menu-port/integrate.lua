-- Integration driver: runs the REAL Presentation / Startup / Neon modules from the
-- script against the generated facade, in the same order Bootstrap + Main use them.
-- Goal: reproduce "loading card shows, then disappears, menu never appears".

local failures = 0
local passed = 0

local function step(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
		print("ok    " .. name)
	else
		failures = failures + 1
		print("FAIL  " .. name .. " :: " .. tostring(err))
	end
end

step("require through the loader contract", function()
	local lib = requireModule("Valkyrie")
	assert(type(lib) == "table", "Valkyrie must return a table")
	assert(type(requireModule("Presentation")) == "table", "Presentation")
	assert(type(requireModule("Startup")) == "table", "Startup")
	assert(type(requireModule("Neon")) == "table", "Neon")
	assert(rawequal(requireModule("Valkyrie"), lib), "modules must be cached by name")
	_G.__lib = lib
end)

local lib = _G.__lib

-- The exact chain that killed a real client.  Main installs its fixed palette through
-- ThemeManager, ThemeManager stores a Font *value* on Library.Scheme, and the facade then
-- indexed Enum.Font with that value's family asset path.  In Roblox an unknown enum name
-- RAISES, so the error escaped requireModule("Main"), whose failure path destroys the UI:
-- Valkyrie:1984 __newindex <- Valkyrie:3767 <- ThemeManager:465 SetDefaultTheme <- Main.
step("ThemeManager:SetDefaultTheme survives the facade", function()
	local themeManager = requireModule("ThemeManager")
	themeManager:SetLibrary(lib)
	local ok, err = pcall(function()
		themeManager:SetDefaultTheme({
			BackgroundColor = Color3.fromRGB(20, 20, 20),
			MainColor = Color3.fromRGB(35, 35, 35),
			AccentColor = Color3.fromRGB(200, 25, 35),
			OutlineColor = Color3.fromRGB(90, 24, 32),
			FontColor = Color3.fromRGB(235, 235, 235),
			FontFace = "Gotham",
		})
	end)
	assert(ok, "SetDefaultTheme must not raise: " .. tostring(err))
	assert(typeof(lib.Font) == "EnumItem" and lib.Font.Name == "Gotham",
		"the font has to survive the swap, got " .. tostring(lib.Font and lib.Font.Name))
	assert(typeof(lib.FontFace) == "Font", "FontFace stays a Font value")
	-- a theme file may name a font FAMILY ("GothamSSm") instead of an enum member
	local okFamily = pcall(function()
		themeManager:SetDefaultTheme({ BackgroundColor = "#141414", FontFace = "GothamSSm" })
	end)
	assert(okFamily, "a family-name theme must fall back instead of raising")
	assert(typeof(lib.Font) == "EnumItem" and lib.Font ~= nil, "font is always a real member after a bad name")
end)

step("Main: CreateWindow exactly as the script calls it", function()
	Window = lib:CreateWindow({
		Title = "<b>VALKYRIE</b>",
		Footer = "VALKYRIE  /  UI 5.1  ·  FTAP  ·  Right Shift",
		ToggleKeybind = Enum.KeyCode.RightShift,
		Center = true,
		AutoShow = false,
		EnableSidebarResize = false,
		Icon = "command",
		IconSize = UDim2.fromOffset(20, 20),
		CornerRadius = 6,
		Compact = false,
		Size = UDim2.fromOffset(960, 650),
		GlobalSearch = true,
		Font = Enum.Font.Gotham,
		ShowCustomCursor = false,
		TabTransitionTime = 0.16,
		TabSwipeOffset = 10,
		Animations = { ToggleWindow = true, TabSwitch = true, Dropdown = true, Groupbox = true, KeyPicker = true },
		TabSwipeFrom = "right",
		TabButtonsStyle = { Gap = 4, Padding = 8, CornerRadius = 6, Indicator = true, IndicatorWidth = 3, IndicatorHeight = 18 },
	})
	assert(Window ~= nil, "window")
	-- Main hides the menu on purpose (AutoShow = false) and reveals it through Startup.
	assert(Window.MainFrame.Visible == false, "window should start hidden (AutoShow=false)")
end)

step("Presentation.Attach(lib, window)", function()
	requireModule("Presentation").Attach(lib, Window)
end)

step("Startup.Start(lib, window)", function()
	requireModule("Startup").Start(lib, Window)
	assert(type(lib.ValkyrieFinishStartup) == "function",
		"Startup.Start must install lib.ValkyrieFinishStartup")
end)

step("Neon.Attach(lib, window)", function()
	requireModule("Neon").Attach(lib, Window)
	assert(type(lib.ValkyrieNeon) == "table", "Neon must install lib.ValkyrieNeon")
end)

step("Main: footer/corner patcher is safe either way", function()
	-- script:35497-35540 hunts two bottom-left anchored frames inside MainFrame and
	-- only runs when it finds BOTH; assert the scan cannot hurt us.
	local cornered, labelled = nil, nil
	for _, child in ipairs(Window.MainFrame:GetChildren()) do
		if child:IsA("Frame") and child.AnchorPoint == Vector2.new(0, 1) and child.Position == UDim2.fromScale(0, 1) then
			if child:FindFirstChildOfClass("UICorner") then cornered = child
			elseif child:FindFirstChildOfClass("TextLabel") then labelled = child end
		end
	end
	if cornered ~= nil and labelled ~= nil then
		print("      patcher matches: the script will re-parent the footer into a FooterClip")
	else
		print("      patcher finds " .. (cornered and "one" or "no") .. " node(s) -> guarded, skips")
	end
	assert(#Window.MainFrame:GetChildren() > 0, "MainFrame has children to scan")
end)

step("Main: tabs + build order + elements", function()
	local home = Window:AddTab({ Title = "Home", Icon = "home", Tooltip = "home" })
	_G.__tab = home
	local box = home:AddLeftGroupbox("Movement")
	box:AddToggle("WalkspeedToggle", { Text = "Walkspeed", Default = 16, Callback = function() end })
	box:AddSlider("WalkspeedSlider", { Text = "Amount", Min = 0, Max = 500, Default = 16, Callback = function() end })
	local order = 0
	for _, iterationTab in pairs(lib.Tabs) do
		for _, iterationBox in pairs(iterationTab.Groupboxes) do
			order = order + 1
			iterationBox.BoxHolder.LayoutOrder = order * 10
		end
	end
	assert(order > 0, "boxes")
end)

step("Neon settings panel (BuildSettings / ApplyTheme / RefreshMotion)", function()
	lib.ValkyrieNeon:BuildSettings(_G.__tab)
	lib.ValkyrieNeon:ApplyTheme()
	lib.ValkyrieNeon:RefreshMotion()
end)

step("Main: theme + font + finish startup", function()
	lib:SetFont(Enum.Font[lib.Options.ValkyrieFont and lib.Options.ValkyrieFont.Value or "Gotham"])
	lib.ValkyrieBuildingUI = false
	lib.ValkyrieFinishStartup()
	-- the reveal sits behind two nested task.delay(0.15 / 0.2) calls
	local steps, pending = MockRun(400)
	print("      scheduler: " .. steps .. " ticks, " .. pending .. " threads pending, clock=" .. tostring(MockClock()))
end)

step("THE MENU ACTUALLY SHOWS", function()
	MockRun(100)
	local main = Window.MainFrame
	assert(main.Visible == true,
		"window must be visible after FinishStartup (this is the reported bug)")
	local screen = main.Parent
	assert(screen ~= nil, "MainFrame still parented to a ScreenGui")
	local reopened = false
	for _, child in ipairs(screen:GetChildren()) do
		if child:IsA("TextButton") and child.Visible and child ~= main then reopened = true end
	end
	assert(not reopened, "the reopen pill must be hidden once the menu is shown")
	local tabs = Window.UIWindow.TabList and #Window.UIWindow.TabList or 0
	assert(tabs > 0 or Window.CurrentTab ~= nil, "a tab must be selected/rendered")
end)

step("right-shift style toggle still works after the reveal", function()
	lib:Toggle(false)
	assert(Window.MainFrame.Visible == false, "toggle off")
	lib:Toggle(true)
	assert(Window.MainFrame.Visible == true, "toggle on")
end)

print("WARNINGS captured from pcall'd blocks: " .. #(MockWarnings or {}))
for index, message in ipairs(MockWarnings or {}) do
	if index <= 12 then print("  warn: " .. tostring(message):sub(1, 160)) end
end
print("INTEGRATION: " .. passed .. " passed, " .. failures .. " failed")
if failures > 0 then error("[integrate] " .. tostring(failures) .. " check(s) failed", 0) end
return failures
