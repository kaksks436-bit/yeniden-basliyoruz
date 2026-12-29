-- VALKYRIE interface facade.
--
-- The library surface the main script talks to (Library:CreateWindow, tab:AddToggle,
-- Library.Options / Toggles / Labels / Tabs / KeybindFrame, UpdateColorsUsingRegistry,
-- Scheme, AddDialog, AddDraggableButton, Notify, GiveSignal, OnUnload, Unload) with every
-- widget drawn by the ana-menu interface module instead of the old library.

local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Players = game:GetService("Players")

local UI = rawget(_G, "ValkyrieUI")
if UI == nil then
	error("[VALKYRIE] the interface module has to be loaded before the library")
end

local signals = {}
local unloadCallbacks = {}
local unloading = false
local themeRegistry = {}
local keybinds = {}
local createdWindows = {}
local activeWindow = nil
local audioPool = nil
local clickSound = nil
local keybindPanel = nil
local engineStarted = false

local scheme = {}
local palette = {}
local fontFace = "Gotham"
local toggleSoundId = "8783260316"

local Library = {}
local schemeEvent = Instance.new("BindableEvent")
local pushPalette

-------------------------------------------------------------------- small helpers

local function trim(value)
	return (tostring(value == nil and "" or value):gsub("^%s*(.-)%s*$", "%1"))
end

local function sanitize(value)
	local text = trim(tostring(value == nil and "" or value))
	text = text:gsub("[^%w_%-%. ]", "")
	if text == "" then text = "Element" end
	return text
end

local function mix(a, b, amount)
	if typeof(a) ~= "Color3" then return b end
	if typeof(b) ~= "Color3" then return a end
	local t = math.clamp(tonumber(amount) or 0, 0, 1)
	return Color3.new(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

local function fireSignal(func, ...)
	if type(func) ~= "function" then return end
	local ok, err = pcall(func, ...)
	if not ok then
		warn("[VALKYRIE] callback: " .. tostring(err))
	end
end

local function uniqueIdx(preferred, suffix)
	local base = sanitize(preferred)
	if base ~= "Element" and Library.Options[base] == nil and Library.Toggles[base] == nil then
		return base
	end
	return (base ~= "Element" and base or "Element") .. "_" .. tostring(suffix or HttpService:GenerateGUID(false))
end

local function notifyWatchers(element)
	if element == nil or element.WatchList == nil then return end
	for _, watcher in ipairs(element.WatchList) do pcall(watcher) end
end

local function playToggleSound()
	local setting = scheme.ToggleAudio
	if setting == false then return end
	local digits = string.match(tostring(setting), "%d+")
	if digits == nil then digits = string.match(toggleSoundId, "%d+") end
	if digits == nil then return end
	if audioPool == nil or not audioPool.Parent then
		audioPool = Instance.new("Folder")
		audioPool.Name = "VALKYRIEAudio"
		audioPool.Parent = SoundService
	end
	if clickSound == nil then clickSound = Instance.new("Sound") end
	if not clickSound.Parent then clickSound.Parent = audioPool end
	local target = "rbxassetid://" .. digits
	if clickSound.SoundId ~= target then clickSound.SoundId = target end
	clickSound.Volume = math.clamp((tonumber(scheme.ToggleVolume) or 4) / 10, 0, 1)
	pcall(function() clickSound:Play() end)
end

-------------------------------------------------------------------------- palette

local defaultColors = {
	BackgroundColor = Color3.fromRGB(20, 20, 20),
	MainColor = Color3.fromRGB(35, 35, 35),
	AccentColor = Color3.fromRGB(200, 25, 35),
	OutlineColor = Color3.fromRGB(90, 24, 32),
	FontColor = Color3.fromRGB(235, 235, 235),
	Border = Color3.fromRGB(50, 50, 50),
	Dropdown = Color3.fromRGB(28, 28, 28),
	Disabled = Color3.fromRGB(70, 70, 70),
	Danger = Color3.fromRGB(255, 96, 128),
	Black = Color3.fromRGB(0, 0, 0),
	White = Color3.fromRGB(255, 255, 255),
	Gray = Color3.fromRGB(128, 128, 128),
	Dark = Color3.fromRGB(20, 20, 20),
	Red = Color3.fromRGB(200, 25, 35),
	Green = Color3.fromRGB(46, 204, 113),
	Blue = Color3.fromRGB(0, 229, 255),
	Yellow = Color3.fromRGB(255, 196, 96),
}

local schemeAlias = {
	RedColor = "Red",
	WhiteColor = "White",
	DarkColor = "Dark",
	BlackColor = "Black",
	GrayColor = "Gray",
	BlueColor = "Blue",
	GreenColor = "Green",
	YellowColor = "Yellow",
	DangerColor = "Danger",
	DestructiveColor = "Danger",
	BorderColor = "Border",
	DropdownColor = "Dropdown",
	DisabledColor = "Disabled",
	Background = "BackgroundColor",
	Main = "MainColor",
	Accent = "AccentColor",
	Outline = "OutlineColor",
}

-- Roblox raises ("X is not a valid member of "Enum.Font"") whenever an enum is indexed
-- with a name it does not know -- it never returns nil, so an `or fallback` written after
-- a dynamic index is dead code.  Worse, an EnumType is not an EnumItem: it has no Name,
-- Value or EnumType property, and such an index is resolved as a member lookup, so asking
-- an enum type for its own name raises too.  That is how the first version of this fix
-- broke startup on its own (Valkyrie:1963 enumMember).  Themes, save files and Font values
-- all hand names to this module, so every dynamic lookup goes through enumMember, which
-- is given the enum's name as a plain string and never asks the enum for one.
local memberCache = {}

local function enumMember(enumName, enumType, name)
	if enumType == nil or type(name) ~= "string" or name == "" then return nil end
	local cacheKey = enumName .. "." .. name
	local cached = memberCache[cacheKey]
	if cached ~= nil then return cached == false and nil or cached end
	local ok, member = pcall(function() return enumType[name] end)
	if ok and member ~= nil and typeof(member) == "EnumItem" then
		memberCache[cacheKey] = member
		return member
	end
	memberCache[cacheKey] = false
	return nil
end

-- a Font value reports its family as an asset path, never as an enum name, and some
-- families are spelled differently from the Enum.Font member that stands for them
-- ("GothamSSm.json" is Enum.Font.Gotham).  Anything not listed here is tried verbatim.
local fontFamilies = {
	GothamSSm = "Gotham",
	Gotham = "Gotham",
	Montserrat = "Gotham",
	MontserratMedium = "GothamMedium",
	MontserratBold = "GothamBold",
	MontserratBlack = "GothamBlack",
	Inconsolata = "Code",
	PressStart2P = "Arcade",
	Zekton = "SciFi",
	ComicNeueAngular = "Cartoon",
	Guru = "Garamond",
	AccanthisADFStdNoThree = "Bodoni",
	RobotoLight = "Roboto",
	SourceSansPro = "SourceSans",
	BuilderSansExtrabold = "BuilderSansExtraBold",
	BuilderSansSemibold = "BuilderSansBold",
}

local function fontEnum(value)
	if value == nil then return nil end
	local candidates = {}
	local kind = typeof(value)
	if kind == "EnumItem" then
		table.insert(candidates, value.Name)
	elseif kind == "Font" then
		table.insert(candidates, tostring(value.Family))
		table.insert(candidates, tostring(value))
	elseif kind == "string" then
		table.insert(candidates, trim(value))
	end
	local path = candidates[1]
	if type(path) == "string" then
		path = (path:gsub("^rbxasset://fonts/families/", ""))
		path = (path:gsub("%.json$", ""))
		path = (path:gsub("%.ttf$", ""))
		table.insert(candidates, 1, fontFamilies[path] or path)
	end
	for _, candidate in ipairs(candidates) do
		local found = enumMember("Font", Enum.Font, candidate)
		if found ~= nil then return found end
	end
	return nil
end

local function resolvePalette()
	for key, fallback in pairs(defaultColors) do
		local value = scheme[key]
		palette[key] = (typeof(value) == "Color3") and value or fallback
	end
	for alias, target in pairs(schemeAlias) do
		local value = scheme[alias]
		if typeof(value) == "Color3" then
			palette[alias] = value
			palette[target] = value
		else
			palette[alias] = palette[target]
		end
	end
	local fontValue = scheme.Font
	if typeof(fontValue) == "EnumItem" then
		fontFace = fontValue.Name
	elseif typeof(fontValue) == "Font" then
		fontFace = tostring(fontValue.Family)
	elseif typeof(fontValue) == "string" and trim(fontValue) ~= "" then
		fontFace = trim(fontValue)
	elseif typeof(scheme.FontFace) == "string" and trim(scheme.FontFace) ~= "" then
		fontFace = trim(scheme.FontFace)
	end
end

pushPalette = function()
	resolvePalette()
	-- fontFace can be a family asset path coming out of a Font value
	local enum = fontEnum(fontFace) or fontEnum(scheme.Font) or Enum.Font.Gotham
	fontFace = enum.Name
	Library.Font = enum
	Library.FontFace = Font.fromEnum(enum)
	UI:SetColors({
		window = palette.BackgroundColor,
		card = palette.MainColor,
		recess = mix(palette.BackgroundColor, palette.MainColor, 0.45),
		border = palette.OutlineColor,
		top = mix(palette.BackgroundColor, Color3.new(0, 0, 0), 0.4),
		hover = mix(palette.MainColor, palette.AccentColor, 0.34),
		text = palette.FontColor,
		muted = mix(palette.FontColor, palette.BackgroundColor, 0.42),
		silver = mix(palette.FontColor, Color3.new(1, 1, 1), 0.2),
		accent = palette.AccentColor,
		tabIdle = mix(palette.FontColor, palette.BackgroundColor, 0.42),
		tabActive = palette.FontColor,
		panel = mix(palette.BackgroundColor, palette.MainColor, 0.3),
	})
	Library:UpdateColorsUsingRegistry()
	Library:ApplyFont()
	schemeEvent:Fire()
end

------------------------------------------------------------------------ library

Library.ColorChanged = schemeEvent.Event
Library.Registry = themeRegistry
Library.Options = {}
Library.Toggles = {}
Library.Labels = {}
Library.Tabs = {}
Library.Boxes = {}
Library.Keybinds = keybinds
Library.DependencyBoxes = {}
Library.DraggableLabels = {}
Library.DraggableButtons = {}
Library.Dialogs = {}
Library.Windows = createdWindows
Library.Notifications = {}
Library.DPIScale = 1
Library.Scale = 1
Library.NotifySide = "Right"
Library.Unloaded = false
Library.IsPicking = false
Library.IsRobloxFocused = false
Library.Toggled = true
Library.ShowToggleFrameInKeybinds = true
Library.AutoShow = true
Library.ToggleKeybind = Enum.KeyCode.RightShift
Library.Font = Enum.Font.Gotham
Library.FontFace = Font.fromEnum(Enum.Font.Gotham)
Library.Window = nil
Library.CurrentTab = nil
Library.Palette = palette
Library.RawScheme = scheme
Library.CornerRadius = 6
Library.ForceCheckbox = false
Library.IsMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
Library.Animations = { ToggleWindow = true, TabSwitch = true, Dropdown = true, Groupbox = true, KeyPicker = true }
Library.ScreenGui = nil
Library.WindowContainer = nil

local schemeClass = {}
schemeClass.__index = function(self, key)
	if key == "Font" then return Library.FontFace end
	if key == "FontFace" or key == "FontName" then return fontFace end
	if key == "ToggleAudio" then
		if scheme.ToggleAudio == nil then return toggleSoundId end
		return scheme.ToggleAudio
	end
	if key == "ToggleBinds" then return scheme.ToggleBinds or {} end
	return palette[key]
end
schemeClass.__newindex = function(self, key, value)
	if key == "Font" or key == "FontFace" or key == "FontName" then
		scheme.Font = value
		scheme.FontFace = value
	else
		scheme[key] = value
	end
	pushPalette()
end
rawset(Library, "Scheme", setmetatable({}, schemeClass))

function Library:ApplyScheme()
	pushPalette()
end

-------------------------------------------------------------------- theme hooks

local function schemeValue(index)
	if index == "Font" then
		return Library.FontFace
	end
	if typeof(index) == "function" then
		return index()
	elseif typeof(index) == "Color3" then
		return index
	elseif typeof(index) == "string" then
		if palette[index] ~= nil then return palette[index] end
		local target = schemeAlias[index]
		if target ~= nil then return palette[target] end
	end
	return nil
end

function Library:AddToRegistry(instance, properties)
	if instance == nil then return end
	themeRegistry[instance] = properties
end

function Library:RemoveFromRegistry(instance)
	themeRegistry[instance] = nil
end

function Library:UpdateColorsUsingRegistry()
	for instance, properties in pairs(themeRegistry) do
		if not pcall(function() return instance.Name end) then
			themeRegistry[instance] = nil
		else
			for property, index in pairs(properties or {}) do
				local value = schemeValue(index)
				if value ~= nil then
					pcall(function() instance[property] = value end)
				end
			end
		end
	end
end

----------------------------------------------------------------- signal storage

function Library:GiveSignal(connection)
	if connection == nil then return nil end
	table.insert(signals, connection)
	return connection
end

function Library:OnUnload(callback)
	if type(callback) == "function" then
		table.insert(unloadCallbacks, callback)
	end
end

function Library:SetDPIScale(value)
	local number = tonumber(value) or 100
	Library.DPIScale = number > 8 and number / 100 or number
	Library.Scale = Library.DPIScale
	if activeWindow ~= nil then activeWindow:ApplyScale() end
end

function Library:SetNotifySide(side)
	Library.NotifySide = tostring(side or "Right")
	local screen = UI:GetScreen()
	local stack = screen and screen:FindFirstChild("NotifyStack")
	if stack == nil then return end
	local layout = stack:FindFirstChildOfClass("UIListLayout")
	local left = string.lower(Library.NotifySide) == "left"
	stack.AnchorPoint = left and Vector2.new(0, 1) or Vector2.new(1, 1)
	stack.Position = left and UDim2.new(0, 14, 1, -14) or UDim2.new(1, -14, 1, -14)
	if layout then
		layout.HorizontalAlignment = left and Enum.HorizontalAlignment.Left or Enum.HorizontalAlignment.Right
	end
end

function Library:ApplyFont()
	if type(UI.SetFont) == "function" then
		UI:SetFont(Library.FontFace)
	end
end

function Library:SetFont(value)
	if typeof(value) == "EnumItem" then
		Library.Font = value
		Library.FontFace = Font.fromEnum(value)
		fontFace = value.Name
		scheme.Font = value
	elseif typeof(value) == "Font" then
		Library.FontFace = value
		local match = fontEnum(value) or Enum.Font.Gotham
		Library.Font = match
		fontFace = match.Name
		scheme.Font = value
	elseif typeof(value) == "string" then
		-- an unknown name must fall back, never reach a dynamic enum index
		Library:SetFont(fontEnum(value) or Enum.Font.Gotham)
		return
	else
		return
	end
	Library:ApplyFont()
end

function Library:SetBackgroundImage(imageId)
	if activeWindow ~= nil then activeWindow:SetBackgroundImage(imageId) end
end

function Library:Notify(...)
	local options = select(1, ...)
	if typeof(options) ~= "table" then
		options = { Content = tostring(options == nil and "" or options) }
	end
	if options.Content == nil then options.Content = options.Description end
	if options.Duration == nil then options.Duration = options.Time end
	if options.Kind == nil then options.Kind = options.Type end
	local handle = UI:Notify(options)
	if handle == nil then return nil end
	table.insert(Library.Notifications, handle)
	return handle
end

function Library:CreateLoading(options)
	options = options or {}
	return Library:Notify({
		Title = options.Title or "VALKYRIE",
		Content = options.Text or options.Content or "Loading",
		Duration = options.Duration or 4,
		Kind = "info",
	})
end

function Library:Toggle(state)
	if activeWindow == nil then return end
	if state == nil then
		activeWindow:Toggle(not Library.Toggled)
	else
		activeWindow:SetVisible(state)
	end
end

function Library:SafeCallback(func, ...) fireSignal(func, ...) end
function Library:GetSignal() return schemeEvent.Event end
function Library:GetFlags()
	local flags = {}
	for key, value in pairs(Library.Toggles) do flags[key] = value end
	for key, value in pairs(Library.Options) do flags[key] = value end
	return flags
end

function Library:Unload()
	if unloading then return end
	unloading = true
	Library.Unloaded = true
	for _, callback in ipairs(unloadCallbacks) do pcall(callback) end
	for _, connection in ipairs(signals) do pcall(function() connection:Disconnect() end) end
	table.clear(signals)
	table.clear(unloadCallbacks)
	table.clear(keybinds)
	table.clear(themeRegistry)
	table.clear(Library.DependencyBoxes)
	pcall(function() UI:DestroyAll() end)
	table.clear(Library.Options)
	table.clear(Library.Toggles)
	table.clear(Library.Labels)
	table.clear(Library.Tabs)
end

------------------------------------------------------------------------ keybinds

local specialKeys = {
	MB1 = Enum.UserInputType.MouseButton1,
	MB2 = Enum.UserInputType.MouseButton2,
	MB3 = Enum.UserInputType.MouseButton3,
}
local specialInput = {
	[Enum.UserInputType.MouseButton1] = "MB1",
	[Enum.UserInputType.MouseButton2] = "MB2",
	[Enum.UserInputType.MouseButton3] = "MB3",
}
local modifierNames = {
	LAlt = Enum.KeyCode.LeftAlt,
	RAlt = Enum.KeyCode.RightAlt,
	LCtrl = Enum.KeyCode.LeftControl,
	RCtrl = Enum.KeyCode.RightControl,
	LShift = Enum.KeyCode.LeftShift,
	RShift = Enum.KeyCode.RightShift,
	Tab = Enum.KeyCode.Tab,
	CapsLock = Enum.KeyCode.CapsLock,
}
local modifierFromKey = {}
for name, code in pairs(modifierNames) do modifierFromKey[code] = name end

local function modifiersHeld(required)
	if type(required) ~= "table" or #required == 0 then return true end
	for _, name in ipairs(required) do
		local code = modifierNames[name]
		if code == nil or not UserInputService:IsKeyDown(code) then return false end
	end
	return true
end

local function pickerDown(self)
	if self.Value == nil or self.Value == "None" then return false end
	local special = specialKeys[self.Value]
	if special ~= nil then
		return UserInputService:IsMouseButtonPressed(special)
	end
	local code = enumMember("KeyCode", Enum.KeyCode, self.Value)
	return code ~= nil and UserInputService:IsKeyDown(code)
end

local function keyMatches(self, input)
	local special = specialKeys[self.Value]
	if special ~= nil then
		return input.UserInputType == special
	end
	return input.KeyCode.Name == self.Value
end

local updatePickerText
local refreshPicker

local function panelRefresh(self)
	local row = self.Row
	if row == nil then return end
	row:SetText(("[%s] %s (%s)"):format(tostring(self.DisplayValue or self.Value or "None"), tostring(self.Text or self.Name), tostring(self.Mode)))
	row:Display(self.Toggled == true or self.Active == true)
	row:SetVisibility(self.MenuVisible ~= false)
	row:SetNormal(self.Mode ~= "Toggle")
end

updatePickerText = function(self)
	local display = tostring(self.Value or "None")
	if type(self.Modifiers) == "table" and #self.Modifiers > 0 then
		display = table.concat(self.Modifiers, " + ") .. " + " .. display
	end
	self.DisplayValue = display
	if self.Picking then
		self.UIElement:SetText("[ key... ]")
	else
		self.UIElement:SetText(display)
	end
	panelRefresh(self)
end

refreshPicker = function(self, state)
	self.Toggled = state == true
	self.Active = self.Toggled
	self.UIElement:SetActive(self.Toggled)
	panelRefresh(self)
end

local function pickerFire(self, pressed)
	if self.Firing then return end
	self.Firing = true
	local state = pressed == true
	if self.Mode == "Press" then
		state = true
		self.Toggled = false
	end
	self.Active = state
	local owner = self.Parent
	if owner ~= nil and owner.Type == "Toggle" and self.SyncToggleState then
		owner:SetValue(state)
	end
	fireSignal(self.Callback, state)
	fireSignal(self.Changed, state)
	fireSignal(self.Clicked, state)
	if owner ~= nil and (owner.Type == "Button" or owner.Type == "SubButton") then
		fireSignal(owner.Func, state)
	end
	if Library.ToggleKeybind == self and Library.Toggle then
		Library:Toggle()
	end
	notifyWatchers(self)
	panelRefresh(self)
	self.Firing = false
end

local function listenForBind(self)
	if Library.IsPicking then return end
	Library.IsPicking = true
	self.Picking = true
	updatePickerText(self)

	local picked, mods, cancelled = nil, {}, false
	local began, ended
	began = UserInputService.InputBegan:Connect(function(input)
		if picked ~= nil or UserInputService:GetFocusedTextBox() ~= nil then return end
		if input.KeyCode == Enum.KeyCode.Escape then
			cancelled = true
			return
		end
		local name = specialInput[input.UserInputType]
		if name == nil and input.UserInputType == Enum.UserInputType.Keyboard then
			name = modifierFromKey[input.KeyCode] or input.KeyCode.Name
		end
		if name == nil then return end
		if modifierFromKey[input.KeyCode] ~= nil then
			if not table.find(mods, name) then table.insert(mods, name) end
			self.UIElement:SetText(table.concat(mods, " + ") .. " + ...")
			return
		end
		picked = name
	end)
	ended = UserInputService.InputEnded:Connect(function(input)
		local name = modifierFromKey[input.KeyCode]
		if name ~= nil then
			local index = table.find(mods, name)
			if index then table.remove(mods, index) end
		end
	end)

	local deadline = os.clock() + 15
	while picked == nil and not cancelled and os.clock() < deadline and not Library.Unloaded do
		task.wait(0.04)
	end

	Library.IsPicking = false
	self.Picking = false
	if began then began:Disconnect() end
	if ended then ended:Disconnect() end

	if not cancelled and picked ~= nil then
		self.Value = picked
		self.Modifiers = mods
		self.Toggled = false
	end
	updatePickerText(self)
	fireSignal(self.Changed, self.Value)
end

local function ensurePanel()
	if keybindPanel ~= nil then return keybindPanel end
	keybindPanel = UI:CreateKeybindPanel({ Title = "Keybinds" })
	Library.KeybindFrame = keybindPanel.Frame
	Library.KeybindsToggle = keybindPanel
	Library.KeybindPanel = keybindPanel
	return keybindPanel
end

local function panelRow(self)
	if self.Row ~= nil then return self.Row end
	self.Row = ensurePanel():AddRow({
		Text = "",
		OnClick = function()
			if self.Disabled or (self.Parent ~= nil and self.Parent.Disabled) then return end
			if self.Mode == "Toggle" then
				refreshPicker(self, not self.Toggled)
				pickerFire(self, self.Toggled)
			else
				listenForBind(self)
			end
		end,
	})
	return self.Row
end

function Library:UpdateKeybindPanel()
	for _, self in ipairs(keybinds) do panelRefresh(self) end
	if keybindPanel ~= nil then keybindPanel:Refresh() end
end

function Library:SetKeybindPanelVisible(state)
	ensurePanel():SetVisible(state)
end

local function startKeybindEngine()
	ensurePanel()
	if engineStarted then return end
	engineStarted = true

	Library:GiveSignal(UserInputService.InputBegan:Connect(function(input, processed)
		if processed or Library.IsPicking or Library.Unloaded then return end
		if UserInputService:GetFocusedTextBox() ~= nil then return end
		if typeof(Library.ToggleKeybind) == "EnumItem" and input.KeyCode == Library.ToggleKeybind then
			Library:Toggle()
			return
		end
		for _, self in ipairs(keybinds) do
			if self.Value ~= nil and self.Value ~= "None" and not (self.Parent ~= nil and self.Parent.Disabled) then
				if keyMatches(self, input) and modifiersHeld(self.Modifiers) then
					if self.Mode == "Toggle" then
						refreshPicker(self, not self.Toggled)
						pickerFire(self, self.Toggled)
					elseif self.Mode == "Always" then
						self.Active = true
						pickerFire(self, true)
					else
						refreshPicker(self, true)
						pickerFire(self, true)
					end
				end
			end
		end
	end))

	Library:GiveSignal(UserInputService.InputEnded:Connect(function(input)
		if Library.IsPicking or Library.Unloaded then return end
		for _, self in ipairs(keybinds) do
			if (self.Mode == "Hold" or self.Mode == "Pressed") and self.Value ~= nil and self.Value ~= "None" then
				if keyMatches(self, input) and (self.Active or self.Toggled) then
					self.Active = false
					refreshPicker(self, false)
					pickerFire(self, false)
				end
			end
		end
	end))

	Library:GiveSignal(UserInputService.WindowFocused:Connect(function()
		Library.IsRobloxFocused = true
	end))
	Library:GiveSignal(UserInputService.WindowFocusReleased:Connect(function()
		Library.IsRobloxFocused = false
		for _, self in ipairs(keybinds) do
			if (self.Mode == "Hold" or self.Mode == "Pressed") and (self.Active or self.Toggled) then
				self.Active = false
				refreshPicker(self, false)
				pickerFire(self, false)
			end
		end
	end))

	Library:GiveSignal(RunService.RenderStepped:Connect(function()
		if Library.IsPicking or Library.Unloaded then return end
		for _, self in ipairs(keybinds) do
			if self.Mode == "Hold" and self.Value ~= nil and self.Value ~= "None" and not (self.Parent ~= nil and self.Parent.Disabled) then
				local down = pickerDown(self) and modifiersHeld(self.Modifiers)
				if down ~= (self.Active == true) then
					self.Active = down
					refreshPicker(self, down)
					pickerFire(self, down)
				end
			end
		end
	end))
end

---------------------------------------------------------------------- containers

local addons = {}

local function hostOf(subject)
	if subject == nil then return nil, nil end
	if subject.UITab ~= nil then return nil, subject end
	if subject.Frame ~= nil then return subject.Frame, subject end
	if subject.Tab ~= nil then return subject.Container, subject.Tab end
	return nil, subject
end

local function newElement(typeName, subject, idx, options, store)
	local tab = subject
	if subject.Type ~= "Tab" and subject.Tab ~= nil then tab = subject.Tab end
	local id = nil
	if typeof(idx) == "string" or typeof(idx) == "number" then
		id = sanitize(idx)
	end
	if id == nil then
		id = uniqueIdx(options.Title or options.Text or options.Name or typeName, nil)
	end
	local self = {
		Type = typeName,
		ElementType = typeName,
		Idx = id,
		ElementName = id,
		Name = tostring(options.Title or options.Text or options.Name or id),
		Flag = options.Flag or id,
		Tab = tab,
		Parent = subject,
		Options = options,
		Callback = options.Callback or options.Func,
		Disabled = false,
		Visibility = true,
		Disconnected = false,
		Destroyed = false,
		WatchList = nil,
	}
	self.Container, self.Owner = hostOf(subject)
	self.Indent = options.Parent == true or (self.Owner ~= nil and self.Owner.Type ~= "Tab" and self.Owner.Type ~= "Groupbox")
	if store ~= nil then store[id] = self end
	return self
end

local elementClass = {}
elementClass.__index = addons

local function attach(self)
	return setmetatable(self, elementClass)
end

local function inContainer(self, create)
	local uiTab = self.Tab.UITab
	uiTab:SetHost(self.Container)
	local widget = create(uiTab)
	uiTab:SetHost(nil)
	return widget
end

function addons:SetWatch(watcher)
	if type(watcher) ~= "function" then return end
	self.WatchList = self.WatchList or {}
	table.insert(self.WatchList, watcher)
end

function addons:SetupDependencies(dependencies)
	self.Dependencies = dependencies
	self:RunChanged()
	return self
end

function addons:RunChanged()
	notifyWatchers(self)
	if self.Dependencies == nil then
		if self.Type == "Dropdown" and self.Values ~= nil and self.UIElement then
			self.UIElement:Refresh(self.Values)
		end
		return
	end
	local met = true
	for _, condition in pairs(self.Dependencies) do
		local source, expected = condition, nil
		if typeof(condition) == "table" then
			source = condition[1] or condition.Option or condition.Object
			expected = condition[2]
			if expected == nil then expected = condition.Value end
		end
		if typeof(source) == "string" then
			source = Library.Options[source] or Library.Toggles[source]
		end
		if typeof(source) ~= "table" then
			met = false
		else
			local value = source.Value
			if expected == nil then
				if not value then met = false end
		elseif typeof(value) == "table" then
			-- multi values are keyed by item, so a plain table.find would miss them
			if value[expected] == nil and not table.find(value, expected) then met = false end
			elseif value ~= expected then
				met = false
			end
		end
	end
	self:SetVisibility(met)
end

function addons:SetVisibility(state) self:SetVisible(state) end

function addons:SetVisible(state)
	self.Visibility = state ~= false
	local widget = self.UIElement or self.Frame
	if widget == nil then return end
	if type(widget.SetVisible) == "function" then
		widget:SetVisible(self.Visibility)
	else
		pcall(function() widget.Visible = self.Visibility end)
	end
end

function addons:SetDisabled(state)
	self.Disabled = state == true
	local widget = self.UIElement
	if widget ~= nil and type(widget.SetDisabled) == "function" then
		widget:SetDisabled(self.Disabled)
	end
end

function addons:SetText(text)
	self.Name = tostring(text or self.Name)
	local widget = self.UIElement
	if widget ~= nil and type(widget.SetTitle) == "function" then
		widget:SetTitle(self.Name)
	end
end

function addons:SetValue(value, silent)
	local widget = self.UIElement
	if widget ~= nil and type(widget.Set) == "function" then
		widget:Set(value, silent)
	end
end

function addons:Get() return self.Value end
addons.Set = addons.SetValue
addons.ChangeName = addons.SetText
addons.SetTitle = addons.SetText
addons.OnChanged = function(self, func)
	if func == nil then return end
	local handlers = rawget(self, "ChangedHandlers")
	if handlers == nil then
		handlers = {}
		-- a Callback registered first must keep running
		if type(rawget(self, "Changed")) == "function" then
			table.insert(handlers, rawget(self, "Changed"))
		end
		rawset(self, "ChangedHandlers", handlers)
		self.Changed = function(...)
			local snapshot = {}
			for index = 1, #handlers do snapshot[index] = handlers[index] end
			for _, handler in ipairs(snapshot) do fireSignal(handler, ...) end
		end
	end
	table.insert(handlers, func)
end

-- generic fallback: element types that got a bespoke SetValues override it above,
-- everything else still has to tolerate the call (Main uses it on dropdowns)
function addons:SetValues(values)
	if typeof(values) ~= "table" then return end
	if tonumber(values.Min) ~= nil then self.Min = tonumber(values.Min) end
	if tonumber(values.Max) ~= nil then self.Max = tonumber(values.Max) end
	if values.Values ~= nil or #values > 0 then
		self.Values = values.Values or values
		if self.UIElement ~= nil and type(self.UIElement.Refresh) == "function" then
			self.UIElement:Refresh(self.Values)
		end
	end
end
addons.OnClick = function(self, func) self.Clicked = func end
addons.RunCallback = function(self) self:DoClick() end

function addons:Destroy()
	if self.Destroyed then return end
	self.Destroyed = true
	self.Disconnected = true
	local store = self.Type == "Toggle" and Library.Toggles or Library.Options
	if store[self.Idx] == self then store[self.Idx] = nil end
	if self.Type == "Label" and Library.Labels[self.Idx] == self then Library.Labels[self.Idx] = nil end
	local index = table.find(Library.DependencyBoxes, self)
	if index then table.remove(Library.DependencyBoxes, index) end
	local widget = self.UIElement or self.Frame
	if widget ~= nil then
		if type(widget.Destroy) == "function" then
			pcall(function() widget:Destroy() end)
		else
			pcall(function() widget:Remove() end)
		end
	end
end

local containerClass = setmetatable({}, { __index = function(_, key) return addons[key] end })
containerClass.__index = containerClass

function containerClass:HostFrame() return self.Frame end
function containerClass:GetColumn() return self.Column end

function containerClass:Resize()
	if self.Stack ~= nil and type(self.Stack.Resize) == "function" then pcall(self.Stack.Resize) end
end

function containerClass:SetCollapsed(state)
	self.Collapsed = state == true
	local tab = self.Tab
	if tab ~= nil and tab.UITab ~= nil then
		tab.UITab:SetCollapsed(self.BoxHolder or self.Frame, self.Collapsed)
	end
end

function containerClass:Collapse() self:SetCollapsed(true) end
function containerClass:Expand() self:SetCollapsed(false) end
function containerClass:SetPoppedOut(state) self.PoppedOut = state == true end

function containerClass:SetVisible(state)
	self.Visibility = state ~= false
	local frame = self.BoxHolder or self.Frame
	if frame ~= nil then pcall(function() frame.Visible = self.Visibility end) end
end

function containerClass:ToggleVisible() self:SetVisible(not self.Visibility) end

function containerClass:AddLeftGroupbox(name, icon, description) return self.Tab:_Groupbox(name, 1, icon, description) end
function containerClass:AddRightGroupbox(name, icon, description) return self.Tab:_Groupbox(name, 2, icon, description) end
function containerClass:AddGroupbox(name, icon, description) return self.Tab:_Groupbox(name, nil, icon, description) end
function containerClass:AddLeftTabbox(name) return self.Tab:AddSubtabs(nil, { Title = name }) end
function containerClass:AddRightTabbox(name) return self.Tab:AddSubtabs(nil, { Title = name }) end
function containerClass:AddTabbox(name) return self.Tab:AddSubtabs(nil, { Title = name }) end

function containerClass:Destroy()
	self.Destroyed = true
	local frame = self.BoxHolder or self.Frame
	if frame ~= nil then pcall(function() frame:Destroy() end) end
end

------------------------------------------------------------------------ elements

local function normalise(idx, options)
	if typeof(idx) == "table" and options == nil then
		options = idx
		idx = nil
	end
	if typeof(options) ~= "table" then options = {} end
	return idx, options
end

local function makeToggle(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("Toggle", subject, idx, options, Library.Toggles)
	self.Default = options.Default == true
	self.Value = self.Default
	self.History = {}
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Toggle({
			Title = self.Name,
			Desc = options.Desc or options.Description,
			Value = self.Value,
			Parent = self.Indent,
			Callback = function(value)
				if self.Disabled then return end
				self.Value = value == true
				playToggleSound()
				fireSignal(self.Callback, value)
				fireSignal(self.Changed, value)
				notifyWatchers(self)
				self:RunChanged()
			end,
		})
	end)
	self.SetValue = function(target, value, silent)
		local state = value == true
		target.Value = state
		target.UIElement:Set(state, true)
		notifyWatchers(target)
		if not silent then
			fireSignal(target.Callback, state)
			fireSignal(target.Changed, state)
		end
	end
	self.Set = self.SetValue
	self.Get = function() return self.Value end
	self.Toggle = function(target, value)
		target:SetValue(value == nil and not target.Value or value)
	end
	self.DoClick = function(target) target:Toggle() end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeSlider(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("Slider", subject, idx, options, Library.Options)
	self.Min = tonumber(options.Min) or 0
	self.Max = tonumber(options.Max) or self.Min + 10
	self.Decimals = tonumber(options.Decimals) or 1
	self.Rounding = self.Decimals
	self.Prefix = options.Prefix or ""
	self.Suffix = options.Suffix or ""
	self.Default = tonumber(options.Default) or self.Min
	self.Value = self.Default
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Slider({
			Title = self.Name,
			Desc = options.Desc,
			Parent = self.Indent,
			Value = {
				Min = self.Min,
				Max = self.Max,
				Default = self.Default,
				Rounding = self.Decimals,
				Precision = self.Decimals,
				Prefix = self.Prefix,
				Suffix = self.Suffix,
				NoPercentage = options.NoPercentage,
			},
			Callback = function(value)
				if self.Disabled then return end
				self.Value = value
				fireSignal(self.Callback, value)
				fireSignal(self.Changed, value)
				notifyWatchers(self)
			end,
		})
	end)
	self.SetMin = function(target, value)
		target.Min = tonumber(value) or target.Min
		target.UIElement:SetMin(target.Min)
	end
	self.SetMax = function(target, value)
		target.Max = tonumber(value) or target.Max
		target.UIElement:SetMax(target.Max)
	end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

-- SpecialType dropdowns: the original Library fills these from the game and keeps
-- them in sync when players join/leave or teams change.  Main creates its target
-- pickers with SpecialType = "Player" and no Values, so without this the target
-- lists would be empty and nothing could be selected.
local specialDropdowns = {}

local function collectPlayers(excludeLocalPlayer)
	local list = {}
	local me = Players.LocalPlayer
	for _, player in ipairs(Players:GetPlayers()) do
		if not (excludeLocalPlayer and player == me) then
			table.insert(list, player)
		end
	end
	table.sort(list, function(a, b) return tostring(a.Name):lower() < tostring(b.Name):lower() end)
	return list
end

local function collectTeams()
	local list = {}
	local ok, teams = pcall(function() return game:GetService("Teams"):GetChildren() end)
	if ok and typeof(teams) == "table" then
		for _, team in ipairs(teams) do table.insert(list, team) end
	end
	return list
end

local function refreshSpecialDropdowns()
	for dropdown in pairs(specialDropdowns) do
		local goal = dropdown.SpecialType == "Team" and collectTeams() or collectPlayers(dropdown.ExcludeLocalPlayer)
		pcall(function() dropdown:SetValues(goal) end)
	end
end

local specialWatched = false

local function watchSpecialDropdowns()
	if specialWatched then return end
	specialWatched = true
	Library:GiveSignal(Players.PlayerAdded:Connect(refreshSpecialDropdowns))
	Library:GiveSignal(Players.PlayerRemoving:Connect(refreshSpecialDropdowns))
	local ok, teams = pcall(function() return game:GetService("Teams") end)
	if ok and teams then
		Library:GiveSignal(teams.ChildAdded:Connect(refreshSpecialDropdowns))
		Library:GiveSignal(teams.ChildRemoved:Connect(refreshSpecialDropdowns))
	end
end

local function makeDropdown(subject, idx, options, forceMulti)
	idx, options = normalise(idx, options)
	local self = newElement("Dropdown", subject, idx, options, Library.Options)
	self.Multi = forceMulti == true or options.Multi == true or options.Multiple == true
	self.Multiple = self.Multi
	self.SpecialType = options.SpecialType
	self.ExcludeLocalPlayer = options.ExcludeLocalPlayer == true
	if options.SpecialType == "Player" or options.SpecialType == "Team" then
		watchSpecialDropdowns()
		specialDropdowns[self] = true
		self.Values = (options.SpecialType == "Team") and collectTeams() or collectPlayers(self.ExcludeLocalPlayer)
	else
		self.Values = options.Values or {}
	end
	self.Placeholder = tostring(options.Placeholder or options.NullText or "Select")
	self.Searchable = options.Searchable == true
	self.DisabledValues = options.DisabledValues or {}
	self.CantUpdate = options.CantUpdate == true
	self.Default = options.Default
	self.Value = self.Multi and {} or nil
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Dropdown({
			Title = self.Name,
			Desc = options.Desc,
			Values = self.Values,
			Value = self.Multi and self.Value or nil,
			Multi = self.Multi,
				Searchable = self.Searchable,
				MaxVisibleItems = options.MaxVisibleItems,
				DisabledValues = self.DisabledValues,
				NullText = self.Placeholder,
				-- Main formats player rows through these names; the interface calls
				-- them FormatOption / FormatDisplay
				FormatOption = options.FormatListValue or options.FormatOption,
				FormatDisplay = options.FormatDisplayValue or options.FormatDisplay,
				-- the UI needs to know a list holds players: those rows carry a profile picture,
				-- and one has to be reserved even for a value that is only a caption
				SpecialType = options.SpecialType,
			Parent = self.Indent,
			Callback = function(value)
				if self.Disabled then return end
				self.Value = value
				fireSignal(self.Callback, value)
				fireSignal(self.Changed, value)
				notifyWatchers(self)
			end,
		})
	end)
	self.SetValues = function(target, values)
		target.Values = type(values) == "table" and values or {}
		target.UIElement:Refresh(target.Values)
	end
	self.Update = function(target) target.UIElement:Refresh(target.Values) end
	self.Refresh = self.Update
	self.AddValues = function(target, values)
		for _, value in ipairs(type(values) == "table" and values or {}) do
			if not table.find(target.Values, value) then table.insert(target.Values, value) end
		end
		target.UIElement:AddValues(type(values) == "table" and values or {})
	end
	self.SetDisabledValues = function(target, values)
		target.DisabledValues = type(values) == "table" and values or {}
		target.UIElement:SetDisabledValues(target.DisabledValues)
	end
	self.SetValue = function(target, value, silent)
		target.Value = value
		target.UIElement:Set(value, silent)
	end
	self.SetSelected = self.SetValue
	self.Open = function(target, state) target.UIElement:Open(state) end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeInput(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("Input", subject, idx, options, Library.Options)
	self.Value = tostring(options.Default or options.Value or "")
	self.Placeholder = tostring(options.Placeholder or "")
	self.IsNumeric = options.IsNumeric == true
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Input({
			Title = self.Name,
			Desc = options.Desc,
			Value = self.Value,
			Placeholder = self.Placeholder,
			IsNumeric = self.IsNumeric,
			PersistenceMode = options.PersistenceMode,
			Parent = self.Indent,
			Callback = function(value)
				if self.Disabled then return end
				self.Value = value
				fireSignal(self.Callback, value)
				fireSignal(self.Changed, value)
				notifyWatchers(self)
			end,
		})
	end)
	self.SetValue = function(target, value, silent) target.UIElement:Set(value, silent) end
	self.SetText = function(target, value) target:SetValue(value) end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeButton(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("Button", subject, idx, options, Library.Options)
	self.Func = options.Func or options.Callback
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Button({
			Title = self.Name,
			Desc = options.Desc,
			Parent = self.Indent,
			Callback = function()
				if self.Disabled then return end
				playToggleSound()
				fireSignal(self.Func)
				fireSignal(self.Clicked)
			end,
		})
	end)
	self.SetFunc = function(target, func) target.Func = func end
	self.ChangeFunc = function(target, func) target.Func = func end
	self.SetText = function(target, value)
		target.Name = tostring(value or target.Name)
		target.UIElement:SetText(target.Name)
	end
	self.Click = function() fireSignal(self.Func) end
	self.DoClick = self.Click
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeLabel(subject, idx, options)
	local wrap = false
	if typeof(idx) == "table" then
		options = idx
		idx = nil
	end
	if typeof(options) == "boolean" then
		wrap = options
		options = nil
	end
	if typeof(options) ~= "table" then options = {} end
	local caption
	if options.Text ~= nil then
		caption = options.Text
	elseif options.Title ~= nil then
		caption = options.Title
	elseif typeof(idx) == "string" then
		caption = idx
	else
		caption = "Label"
	end
	if options.DoesWrap ~= nil then wrap = options.DoesWrap end
	local id = nil
	if typeof(idx) == "string" and options.Text ~= nil then id = sanitize(idx) end
	local self = newElement("Label", subject, id, { Title = tostring(caption), Desc = options.Desc }, Library.Labels)
	self.Value = self.Name
	self.Wrapped = wrap
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Label({
			Title = self.Name,
			Desc = options.Description,
			Parent = self.Indent,
		})
	end)
	self.SetText = function(target, value)
		target.Value = tostring(value == nil and "" or value)
		target.Name = target.Value
		target.UIElement:SetText(target.Value)
	end
	self.Set = function(target, value) target:SetText(value) end
	self.ChangeTitle = self.SetText
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeDivider(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("Divider", subject, idx, options, Library.Options)
	local caption = options.Title or options.Text
	if caption == nil and typeof(idx) == "string" then caption = idx end
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:Divider({ Title = caption })
	end)
	self.SetText = function(target, value) target.Name = tostring(value or "") end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeColorPicker(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("ColorPicker", subject, idx, options, Library.Options)
	local initial = options.Default
	if typeof(initial) ~= "Color3" then initial = options.Value end
	if typeof(initial) ~= "Color3" then initial = Color3.fromRGB(255, 255, 255) end
	self.Value = initial
	self.Transparency = tonumber(options.Transparency) or 0
	self.UIElement = inContainer(self, function(uiTab)
		return uiTab:ColorPicker({
			Title = self.Name,
			Desc = options.Desc,
			Value = self.Value,
			Transparency = self.Transparency,
			Parent = self.Indent,
			Callback = function(color, transparency)
				if self.Disabled then return end
				self.Value = color
				self.Transparency = transparency
				fireSignal(self.Callback, color, transparency)
				fireSignal(self.Changed, color)
				fireSignal(self.OnChanged, color, transparency)
				notifyWatchers(self)
			end,
		})
	end)
	self.SetColor = function(target, color, transparency)
		if typeof(color) == "Color3" then target.Value = color end
		target.Transparency = tonumber(transparency) or target.Transparency
		target.UIElement:SetColor(target.Value, target.Transparency)
	end
	self.SetValue = function(target, color, transparency) target:SetColor(color, transparency) end
	self.SetValueRGB = function(target, color, transparency)
		target:SetColor(color, transparency)
		fireSignal(target.Callback, target.Value, target.Transparency)
	end
	self.GetColor = function() return self.Value end
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local dummyPicker = {
	SetText = function() end,
	SetActive = function() end,
	SetListening = function() end,
	SetTitle = function() end,
	SetVisible = function() end,
	SetDisabled = function() end,
}

local function makeKeyPicker(subject, idx, options)
	idx, options = normalise(idx, options)
	local self = newElement("KeyPicker", subject, idx, options, Library.Options)
	self.Text = self.Name
	self.Value = "None"
	self.Mode = tostring(options.Mode or "Always")
	self.Modifiers = {}
	self.Toggled = false
	self.Active = false
	self.SpecialKeys = modifierNames
	self.ModifierCodes = modifierNames
	self.SyncToggleState = options.SyncToggleState == true
	-- Which shortcuts draw a row is the script's own decision and is honoured as written: a
	-- toggle that carries a key (Flight, Walkspeed, Noclip) asks for NoUI = false and has to be
	-- clickable, while a shortcut whose row only repeated its own caption asks for NoUI = true.
	-- The port does add one thing: `tbl12.AddKeybind` passes NoUI = true for every shortcut, so
	-- the two grab-page boxes that were kept for their binds mark themselves ShowKeybindRows and
	-- the helper flips that one call -- a bind you cannot see is a bind you cannot set.
	self.NoUI = options.NoUI == true
	self.MenuVisible = true
	local default = options.Default
	if typeof(default) == "EnumItem" then
		self.Value = default.Name
	elseif typeof(default) == "string" and trim(default) ~= "" and trim(default) ~= "None" then
		self.Value = trim(default)
	elseif typeof(default) == "table" then
		self.Value = tostring(default[1] or "None")
		self.Mode = tostring(default[2] or self.Mode)
		if type(default[3]) == "table" then self.Modifiers = default[3] end
	end
	self.DisplayValue = self.Value

	if self.NoUI then
		self.UIElement = dummyPicker
	else
		self.UIElement = inContainer(self, function(uiTab)
			return uiTab:KeyPicker({
				Title = self.Name,
				Desc = options.Desc,
				Parent = self.Indent,
				OnPress = function()
					if self.Parent ~= nil and self.Parent.Disabled then return end
					if self.Mode == "Toggle" then
						refreshPicker(self, not self.Toggled)
						pickerFire(self, self.Toggled)
					else
						listenForBind(self)
					end
				end,
				OnSecondary = function()
					self.Value = "None"
					self.Modifiers = {}
					self.Toggled = false
					updatePickerText(self)
				end,
			})
		end)
	end

	self.Display = function(target, text)
		if text == nil then
			updatePickerText(target)
		else
			target.UIElement:SetText(tostring(text))
		end
	end
	self.Update = function(target) updatePickerText(target) end
	self.SetMode = function(target, mode)
		if mode ~= nil then target.Mode = tostring(mode) end
		updatePickerText(target)
	end
	self.SetValue = function(target, data)
		local key, mode, mods
		if typeof(data) == "table" then
			key, mode, mods = data[1], data[2], data[3]
		else
			key = data
		end
		if key == nil or key == "None" then
			target.Value = "None"
		elseif typeof(key) == "EnumItem" then
			target.Value = key.Name
		else
			target.Value = tostring(key)
		end
		if mode ~= nil then target.Mode = tostring(mode) end
		if type(mods) == "table" then target.Modifiers = mods end
		target.Toggled = false
		updatePickerText(target)
	end
	self.Set = self.SetValue
	self.SetKeybind = self.SetValue
	self.SetValues = function(target, values)
		if typeof(values) ~= "table" then return end
		if values.Mode ~= nil then target.Mode = tostring(values.Mode) end
		if values.Key ~= nil then target.Value = tostring(values.Key) end
		if values.Modifiers ~= nil then target.Modifiers = values.Modifiers end
		updatePickerText(target)
	end
	self.SetMenuVisibility = function(target, state)
		assert(typeof(state) == "boolean", "Visible must be a boolean")
		target.MenuVisible = state
		panelRefresh(target)
	end
	self.DoClick = function(target)
		if target.Mode == "Toggle" then
			refreshPicker(target, not target.Toggled)
			pickerFire(target, target.Toggled)
		else
			pickerFire(target, true)
		end
	end
	self.Bind = function(target) listenForBind(target) end
	self.SetText = function(target, value)
		target.Name = tostring(value or target.Name)
		target.Text = target.Name
		target.UIElement:SetTitle(target.Name)
		panelRefresh(target)
	end
	addons.SetDisabled(self, options.Disabled)

	table.insert(keybinds, self)
	Library.Boxes[self.Idx] = self
	self.Row = panelRow(self)
	updatePickerText(self)
	local element = attach(self)
	element:SetVisible(options.Visibility ~= false)
	return element
end

local function makeDependencyBox(subject, idx, options)
	idx, options = normalise(idx, options)
	local tab = subject.Type == "Tab" and subject or subject.Tab
	local parent = subject.Frame
	if parent == nil then parent = tab:HostFrame() end
	local stack = tab.UITab:Stack({ Parent = parent, Open = options.Open == true })
	local self = {
		Type = "DependencyBox",
		Tab = tab,
		Parent = subject,
		Owner = subject,
		Stack = stack,
		Frame = stack.Frame,
		BoxHolder = stack.Frame,
		Container = stack.Frame,
		Elements = {},
		DependencyBoxes = {},
		Visibility = true,
		Collapsed = false,
		Destroyed = false,
	}
	table.insert(Library.DependencyBoxes, self)
	return setmetatable(self, containerClass)
end

local function makeSection(subject, idx, options)
	idx, options = normalise(idx, options)
	local tab = subject.Type == "Tab" and subject or subject.Tab
	local title = tostring(options.Title or options.Text or options.Name or idx or "Section")
	local column = tonumber(options.Column) or subject.Column
	local frame = tab.UITab:Section({ Title = title, Column = column })
	local self = {
		Type = "Groupbox",
		Name = title,
		Title = title,
		Tab = tab,
		Parent = subject,
		Owner = subject,
		Column = column,
		Frame = frame,
		BoxHolder = frame,
		Container = frame,
		Elements = {},
		DependencyBoxes = {},
		Visibility = true,
		Collapsed = false,
		PoppedOut = false,
		PopOutEnabled = false,
		Destroyed = false,
	}
	return setmetatable(self, containerClass)
end

local function makeSubtabs(subject, idx, options)
	idx, options = normalise(idx, options)
	local tab = subject.Type == "Tab" and subject or subject.Tab
	local title = tostring(options.Title or options.Text or idx or "Tabs")
	local host = tab.UITab:Subtabs({ Title = title })
	local self = {
		Type = "Tabbox",
		Name = title,
		Title = title,
		Tab = tab,
		Parent = subject,
		Owner = subject,
		Host = host,
		TabsById = {},
		SubTabs = {},
		TabCount = 0,
		Elements = {},
		DependencyBoxes = {},
		Visibility = true,
		PoppedOut = false,
		PopOutEnabled = false,
		Destroyed = false,
	}
	local box = setmetatable(self, containerClass)

	function box:AddTab(name, icon)
		self.TabCount = self.TabCount + 1
		local caption
		if typeof(name) == "table" then
			caption = name.Title or name.Name
		else
			caption = name
		end
		caption = tostring(caption or ("Tab " .. self.TabCount))
		local page = host:AddTab(caption)
		local subtab = {
			Type = "SubTab",
			Name = caption,
			Tab = tab,
			Parent = self,
			Owner = self,
			Frame = page.Frame,
			BoxHolder = page.Frame,
			Container = page.Frame,
			Stack = page,
			Elements = {},
			DependencyBoxes = {},
			Visibility = true,
			Destroyed = false,
			Order = self.TabCount,
		}
		local entry = setmetatable(subtab, containerClass)
		function entry:Select() page:SetOpen(true) end
		function entry:SetCollapsed(state) subtab.Collapsed = state == true end
		self.SubTabs[self.TabCount] = entry
		self.TabsById[caption] = self.TabCount
		return entry
	end

	function box:SetVisible(state)
		self.Visibility = state ~= false
	end

	function box:AddRightTab(name, icon) return box:AddTab(name, icon) end
	function box:AddLeftTab(name, icon) return box:AddTab(name, icon) end
	function box:HostFrame()
		if self.TabCount == 0 then return box:AddTab("Tab 1").Frame end
		return self.SubTabs[self.TabCount].Frame
	end
	return box
end

addons.AddToggle = makeToggle
addons.AddCheckbox = makeToggle
addons.AddSlider = makeSlider
addons.AddDropdown = makeDropdown
addons.AddMultiDropdown = function(subject, idx, options) return makeDropdown(subject, idx, options, true) end
addons.AddInput = makeInput
addons.AddSearchBar = makeInput
addons.AddTextArea = makeInput
addons.AddButton = makeButton
addons.AddLabel = makeLabel
addons.AddDivider = makeDivider
addons.AddColorPicker = makeColorPicker
addons.AddKeyPicker = makeKeyPicker
addons.AddKeybind = makeKeyPicker
addons.AddDependencyBox = makeDependencyBox
addons.AddSection = makeSection
addons.AddGroupbox = makeSection
addons.AddSubtabs = makeSubtabs
addons.AddTabbox = makeSubtabs
addons.AddImageButton = makeButton
addons.AddViewport = makeSection

-------------------------------------------------------------------------- tabs

local tabClass = setmetatable({}, { __index = function(_, key) return addons[key] end })
tabClass.__index = tabClass

function tabClass:HostFrame()
	if self.LastGroup == nil then
		return self:_Groupbox("General", nil).Frame
	end
	return self.LastGroup
end

function tabClass:_Groupbox(name, column, icon, description)
	local title
	if typeof(name) == "table" then
		title = name.Title or name.Name
	else
		title = name
	end
	title = tostring(title or "Group")
	local frame = self.UITab:Section({
		Title = title,
		Column = tonumber(column) or (typeof(name) == "table" and tonumber(name.Column)),
	})
	self.LastGroup = frame
	self.GroupCount = (self.GroupCount or 0) + 1
	local box = {
		Type = "Groupbox",
		Name = title,
		Title = title,
		Icon = icon,
		Description = description,
		Tab = self,
		Column = tonumber(column),
		Frame = frame,
		BoxHolder = frame,
		Container = frame,
		Elements = {},
		DependencyBoxes = {},
		Visibility = true,
		Collapsed = false,
		PoppedOut = false,
		PopOutEnabled = false,
		Destroyed = false,
		Order = self.GroupCount,
	}
	local key = sanitize(title) .. "_" .. self.GroupCount
	self.Groupboxes[key] = box
	self.Groupboxes[title] = box
	table.insert(Library.Boxes, box)
	if typeof(name) == "table" and name.Collapsed then
		box:SetCollapsed(true)
	end
	return setmetatable(box, containerClass)
end

function tabClass:AddLeftGroupbox(name, icon, description) return self:_Groupbox(name, 1, icon, description) end
function tabClass:AddRightGroupbox(name, icon, description) return self:_Groupbox(name, 2, icon, description) end
function tabClass:AddLeftTabbox(name) return self:AddSubtabs(nil, { Title = name }) end
function tabClass:AddRightTabbox(name) return self:AddSubtabs(nil, { Title = name }) end

function tabClass:Select()
	if self.UITab ~= nil and type(self.UITab.Select) == "function" then self.UITab:Select() end
end

function tabClass:SetVisible(state)
	self.Visibility = state ~= false
	if self.UITab ~= nil and self.UITab.NavButton ~= nil then
		self.UITab.NavButton.Visible = self.Visibility
	end
end

function tabClass:Destroy()
	self.Destroyed = true
	Library.Tabs[self.Name] = nil
	if self.UITab ~= nil then
		pcall(function()
			self.UITab.Frame:Destroy()
			self.UITab.NavButton:Destroy()
		end)
	end
end

----------------------------------------------------------------------- windows

local windowClass = {}
windowClass.__index = windowClass

function windowClass:AddTab(name, icon, description)
	local title
	if typeof(name) == "table" then
		title = name.Title or name.Name
	else
		title = name
	end
	title = tostring(title or "Tab")
	local uiTab = self.UIWindow:Tab({ Title = title, Icon = icon, Tooltip = description, Description = description })
	self.TabCount = self.TabCount + 1
	local tab = {
		Type = "Tab",
		Name = title,
		Title = title,
		Icon = icon,
		Description = description,
		Window = self,
		UITab = uiTab,
		Groupboxes = {},
		Tabboxes = {},
		Elements = {},
		DependencyBoxes = {},
		GroupCount = 0,
		Visibility = true,
		Collapsed = false,
		PoppedOut = false,
		Destroyed = false,
		Order = self.TabCount,
	}
	self.Tabs[title] = tab
	self.TabList[self.TabCount] = tab
	Library.Tabs[title] = tab
	if Library.CurrentTab == nil then Library.CurrentTab = tab end
	self.CurrentTab = tab
	return setmetatable(tab, tabClass)
end

function windowClass:Toggle(state)
	if state == nil then
		self:SetVisible(not self.Visible)
	else
		self:SetVisible(state)
	end
end

function windowClass:SetVisible(state)
	self.Visible = state ~= false
	self.UIWindow:SetVisible(self.Visible)
	Library.Toggled = self.Visible
	if keybindPanel ~= nil and Library.KeybindFrame ~= nil then
		keybindPanel:SetVisible(Library.KeybindFrame.Visible == true)
	end
end

function windowClass:SetMenuVisibility(state) self:SetVisible(state) end
function windowClass:Show() self:SetVisible(true) end
function windowClass:Hide() self:SetVisible(false) end
function windowClass:IsVisible() return self.Visible end
function windowClass:SetSidebarWidth(value)
	self.SidebarWidth = tonumber(value) or 190
	self.UIWindow:SetSidebarWidth(self.SidebarWidth)
end
function windowClass:GetSidebarWidth() return self.UIWindow:GetSidebarWidth() end
function windowClass:SetFooterHeight(value) self.UIWindow:SetFooterHeight(value) end
function windowClass:GetFooterHeight() return 22 end
function windowClass:SetFooter(value)
	self.Footer = tostring(value or "")
	self.UIWindow:SetFooter(self.Footer)
end
function windowClass:GetFooter() return self.Footer end
function windowClass:SetTitle(value)
	self.Title = tostring(value or "")
	self.UIWindow:SetTitle(self.Title)
end
function windowClass:GetTitle() return self.Title end
function windowClass:SetBackgroundImage(imageId)
	self.BackgroundImage = imageId
	self.UIWindow:SetBackgroundImage(imageId)
end
function windowClass:SetAnimations(values)
	self.Animations = type(values) == "table" and values or {}
	Library.Animations = self.Animations
end
function windowClass:ApplyScale()
	self.UIWindow:SetScale((tonumber(self.BaseScale) or 0.9) * (tonumber(Library.DPIScale) or 1))
end
function windowClass:Center() self.UIWindow:Center() end
function windowClass:SetPosition(value) self.UIWindow:SetPosition(value) end
function windowClass:GetPosition() return self.UIWindow:GetPosition() end
function windowClass:SetSmoke(state) self.UIWindow:SetSmoke(state) end
function windowClass:Home() self.UIWindow:Home() end
function windowClass:SetMenuOpen(state) self:SetVisible(state) end
function windowClass:Open() self:SetVisible(true) end
function windowClass:Close() self:SetVisible(false) end

function windowClass:Select(target)
	if typeof(target) == "string" then
		local tab = self.Tabs[target]
		if tab ~= nil then tab:Select() end
	elseif typeof(target) == "number" then
		local tab = self.TabList[target]
		if tab ~= nil then tab:Select() end
	elseif typeof(target) == "table" and target.Select ~= nil then
		target:Select()
	end
end

function windowClass:AddDialog(idx, options)
	if typeof(idx) == "table" then
		options = idx
		idx = nil
	end
	if typeof(options) ~= "table" then options = {} end
	local id = sanitize(idx or options.Title or "Dialog")
	local handle = self.UIWindow:Dialog({
		Title = options.Title,
		Description = options.Description,
		AutoDismiss = options.AutoDismiss,
		OutsideClickDismiss = options.OutsideClickDismiss,
		FooterButtons = options.FooterButtons,
	})
	Library.Dialogs[id] = handle
	self.Dialogs[id] = handle
	return handle
end

function windowClass:Destroy()
	self.Destroyed = true
end

---------------------------------------------------------------------- window api

function Library:CreateWindow(info)
	if typeof(info) ~= "table" then info = {} end
	Library.Info = info
	local uiWindow = UI:CreateWindow({
		Title = info.Title or "VALKYRIE",
		Footer = info.Footer,
		Scale = tonumber(info.Scale) or 0.9,
		SideBarWidth = tonumber(info.SideBarWidth) or 190,
		Size = info.Size,
		Width = info.Width,
		Height = info.Height,
		Position = info.Position,
	})
	Library.UIWindow = uiWindow
	Library.ScreenGui = uiWindow.MainFrame and uiWindow.MainFrame.Parent or nil
	Library.WindowContainer = Library.ScreenGui

	local self = {
		Type = "Window",
		Title = tostring(info.Title or "VALKYRIE"),
		Footer = tostring(info.Footer or ""),
		Info = info,
		UIWindow = uiWindow,
		Tabs = {},
		TabList = {},
		TabCount = 0,
		Dialogs = {},
		BaseScale = tonumber(info.Scale) or 0.9,
		SidebarWidth = tonumber(info.SideBarWidth) or 190,
		Animations = type(info.Animations) == "table" and info.Animations or {},
		TabButtonsStyle = info.TabButtonsStyle,
		Visible = false,
		Destroyed = false,
		MainFrame = uiWindow.MainFrame,
		Sidebar = uiWindow.Sidebar,
		Content = uiWindow.Content,
		TopBar = uiWindow.TopBar,
		TitleBar = uiWindow.TopBar,
		CurrentTab = nil,
	}
	Library.ToggleKeybind = info.ToggleKeybind or Enum.KeyCode.RightShift
	Library.AutoShow = info.AutoShow ~= false
	Library.CornerRadius = tonumber(info.CornerRadius) or 6
	activeWindow = self
	Library.Window = self
	table.insert(createdWindows, self)
	startKeybindEngine()

	self.Visible = info.AutoShow ~= false
	Library.Toggled = self.Visible
	uiWindow:SetVisible(self.Visible)
	if Library.KeybindFrame ~= nil and info.KeybindFrameVisible ~= nil then
		Library.KeybindFrame.Visible = info.KeybindFrameVisible == true
	end
	pushPalette()
	return setmetatable(self, windowClass)
end

function Library:SetWindow(info)
	if activeWindow ~= nil and typeof(info) == "table" then
		if info.Title ~= nil then activeWindow:SetTitle(info.Title) end
		if info.Footer ~= nil then activeWindow:SetFooter(info.Footer) end
	end
end

---------------------------------------------------------------------- draggables

function Library:AddDraggableLabel(text, options)
	if typeof(text) == "table" then
		options = text
		text = nil
	end
	if typeof(options) ~= "table" then options = {} end
	local handle = UI:DraggableLabel({
		Text = tostring(text or options.Text or options.Title or "Label"),
		Position = options.Position,
		TextSize = options.TextSize,
		Visible = options.Visible,
	})
	table.insert(Library.DraggableLabels, handle)
	Library.DraggableLabels[handle] = handle
	return handle
end

function Library:AddDraggableButton(text, func, options)
	if typeof(text) == "table" then
		options = text
		func = options.Func or options.Callback
		text = options.Text or options.Title
	end
	if typeof(options) ~= "table" then options = {} end
	local handle = UI:DraggableButton({
		Text = tostring(text or options.Text or options.Title or "Button"),
		Func = func or options.Func,
		Position = options.Position,
		Visible = options.Visible,
	})
	handle.Callback = func or options.Callback
	table.insert(Library.DraggableButtons, handle)
	Library.DraggableButtons[handle] = handle
	return handle
end

function Library:RemoveDraggable(handle)
	if handle == nil then return end
	local index = table.find(Library.DraggableLabels, handle)
	if index then table.remove(Library.DraggableLabels, index) end
	pcall(function() handle:Destroy() end)
end

------------------------------------------------------- public proxy (Scheme swap)

local exposed = setmetatable({}, {
	__index = Library,
	__newindex = function(self, key, value)
		if key == "Scheme" and typeof(value) == "table" then
			local target = Library.Scheme
			for schemeKey, schemeValue2 in pairs(value) do
				scheme[schemeKey] = schemeValue2
				palette[schemeKey] = schemeValue2
			end
			pushPalette()
			return
		end
		rawset(Library, key, value)
		rawset(self, key, value)
	end,
})

return exposed
