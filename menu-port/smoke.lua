-- Smoke harness: runs the generated VALKYRIE module against a mock Roblox DOM.
-- Not a Roblox test; it only proves the code executes and the API wiring holds.

local clearTable
clearTable = function(t) for k in pairs(t) do t[k] = nil end end

local allInstances = {}

local function typeofMarker(value)
	if type(value) == "table" then return rawget(value, "__rbxtype") end
	return nil
end

function typeof(value) -- luacheck: ignore
	local marker = typeofMarker(value)
	if marker then return marker end
	if type(value) == "userdata" then return "userdata" end
	return type(value)
end

function warn(...) end
function spawn(fn, ...) if type(fn) == "function" then coroutine.resume(coroutine.create(fn), ...) end end
function tick() return os.clock() end
function string.split(input, sep)
	local out, pos = {}, 1
	while true do
		local found = string.find(input, sep, pos, true)
		if not found then table.insert(out, string.sub(input, pos)); break end
		table.insert(out, string.sub(input, pos, found - 1))
		pos = found + #sep
	end
	return out
end

local realTableFind = table.find or function(list, value)
	for index = 1, #list do if list[index] == value then return index end end
	return nil
end
table.find = table.find or realTableFind
table.clear = table.clear or clearTable
table.clone = table.clone or function(t) local out = {} for k, v in pairs(t) do out[k] = v end return out end
math.clamp = math.clamp or function(v, lo, hi) if v < lo then return lo end if v > hi then return hi end return v end

------------------------------------------------------------------ value types
Color3 = {}
UDim = {}
UDim2 = {}
Vector2 = {}
Vector3 = {}
TweenInfo = {}
NumberSequence = {}
NumberSequenceKeypoint = {}
ColorSequence = {}
ColorSequenceKeypoint = {}
Random = {}
Font = {}
Instance = {}
task = {}

local colorCache = {}
local Color3meta = {}
function Color3meta.__eq(a, b) return a.r == b.r and a.g == b.g and a.b == b.b end
function Color3meta.__index(t, k)
	if k == "R" then return rawget(t, "r") end
	if k == "G" then return rawget(t, "g") end
	if k == "B" then return rawget(t, "b") end
	if k == "ToHex" then
		return function(self)
			return string.format("%02X%02X%02X", math.floor(self.r * 255 + 0.5), math.floor(self.g * 255 + 0.5), math.floor(self.b * 255 + 0.5))
		end
	elseif k == "Lerp" then
		return function(self, other, alpha)
			return Color3.new(self.r + (other.r - self.r) * alpha, self.g + (other.g - self.g) * alpha, self.b + (other.b - self.b) * alpha)
		end
	elseif k == "ToHSV" then
		return function(self) return self.r, self.g, self.b end
	end
	return nil
end
function Color3.fromRGB(r, g, b)
	local key = table.concat({ r, g, b }, ",")
	if colorCache[key] then return colorCache[key] end
	local value = setmetatable({ r = r / 255, g = g / 255, b = b / 255, __rbxtype = "Color3" }, Color3meta)
	colorCache[key] = value
	return value
end
function Color3.new(r, g, b) return Color3.fromRGB((r or 0) * 255, (g or 0) * 255, (b or 0) * 255) end
function Color3.fromHSV(h, s, v)
	local value = Color3.new(0, 0, 0)
	value.r = v or 0
	value.g = (v or 0) * (1 - (s or 0) / 2)
	value.b = (v or 0) * (1 - (h or 0) / 2)
	return value
end
function Color3.fromHex(hex)
	hex = tostring(hex):gsub("#", "")
	local r = tonumber(string.sub(hex, 1, 2), 16) or 0
	local g = tonumber(string.sub(hex, 3, 4), 16) or 0
	local b = tonumber(string.sub(hex, 5, 6), 16) or 0
	return Color3.fromRGB(r, g, b)
end

function UDim.new(scale, offset) return { Scale = scale or 0, Offset = offset or 0, __rbxtype = "UDim" } end
function UDim2.new(a, b, c, d)
	return { X = UDim.new(a, b), Y = UDim.new(c, d), __rbxtype = "UDim2" }
end
function UDim2.fromScale(x, y) return UDim2.new(x, 0, y, 0) end
function UDim2.fromOffset(x, y) return UDim2.new(0, x or 0, 0, y or 0) end
function Vector2.new(x, y) return { X = x or 0, Y = y or 0, __rbxtype = "Vector2" } end
Vector2.zero = Vector2.new(0, 0)
function Vector3.new(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0, __rbxtype = "Vector3" } end
function TweenInfo.new(...) return { __rbxtype = "TweenInfo" } end
function NumberSequence.new(...) return { __rbxtype = "NumberSequence" } end
function NumberSequenceKeypoint.new(...) return { __rbxtype = "NumberSequenceKeypoint" } end
function ColorSequence.new(...) return { Color = { __rbxtype = "ColorSequenceKeypoint" }, __rbxtype = "ColorSequence" } end
function ColorSequenceKeypoint.new(...) return { __rbxtype = "ColorSequenceKeypoint" } end
function Random.new() return { NextNumber = function() return 0.5 end, NextInteger = function() return 1 end } end

local enumTypes, enumMembers = {}, {}
local enumMeta = {}
function enumMeta.__index(self, key)
	local id = tostring(self.__name) .. "." .. tostring(key)
	if enumMembers[id] then return enumMembers[id] end
	local member = setmetatable({
		__rbxtype = "EnumItem", Name = tostring(key), EnumType = self, Value = 1,
	}, { __index = function(_, k) if k == "Name" then return tostring(key) end return nil end,
	    __tostring = function() return tostring(key) end })
	enumMembers[id] = member
	return member
end
local enumIndex = {}
function enumIndex.__index(_, name)
	if enumTypes[name] then return enumTypes[name] end
	local enumType = setmetatable({ __name = name, __rbxtype = "Enum" }, {
		__index = function(self, key)
			if key == "GetEnumItems" then
				return function()
					local out = {}
					for _, member in pairs(enumMembers) do table.insert(out, member) end
					if #out == 0 then table.insert(out, setmetatable({ Name = "Default", __rbxtype = "EnumItem" }, {}) ) end
					return out
				end
			end
			return enumMeta.__index(self, key)
		end,
	})
	enumTypes[name] = enumType
	return enumType
end
Enum = setmetatable({}, enumIndex)

function Font.fromEnum(value) return { Family = tostring(value and value.Name or "Gotham"), Weight = 0, Style = "Normal", __rbxtype = "Font" } end
function Font.new(...) return { Family = "Gotham", Weight = 0, Style = "Normal", __rbxtype = "Font" } end

----------------------------------------------------------------------- instance

local function newSignal()
	local handlers = {}
	local signal = {
		__rbxtype = "RBXScriptSignal",
		Connect = function(_, fn) table.insert(handlers, fn) return { Disconnect = function() end, __rbxtype = "RBXScriptConnection" } end,
		Once = function(_, fn) table.insert(handlers, fn) return { Disconnect = function() end } end,
		Wait = function() return nil end,
		Fire = function(_, ...) for _, fn in ipairs(handlers) do fn(...) end end,
		__handlers = handlers,
	}
	return signal
end

local childrenOf, signalsOf = {}, {}
local methods = {}

methods.ChangedFired = function(target, name)
	local store = target.__props ~= nil and target or nil
	if store == nil then return end
	local events = rawget(target, "__events") or (target.__props and target.__props.__events)
	if events and events[name] then events[name]:Fire() end
end

methods.GetChildren = function(self) return childrenOf[self] or {} end
methods.GetDescendants = function(self)
	local out = {}
	for _, child in ipairs(childrenOf[self] or {}) do
		table.insert(out, child)
		for _, nested in ipairs(methods.GetDescendants(child)) do table.insert(out, nested) end
	end
	return out
end
methods.FindFirstChild = function(self, name)
	for _, child in ipairs(childrenOf[self] or {}) do if child.Name == name then return child end end
	return nil
end
methods.FindFirstChildOfClass = function(self, class)
	for _, child in ipairs(childrenOf[self] or {}) do if child.__class == class then return child end end
	return nil
end
methods.FindFirstDescendant = function(self, name)
	for _, child in ipairs(methods.GetDescendants(self)) do if child.Name == name then return child end end
	return nil
end
methods.WaitForChild = function(self, name) return methods.FindFirstChild(self, name) or Instance.new("Frame") end
methods.IsA = function(self, class)
	if self.__class == class then return true end
	if class == "GuiObject" then
		for _, candidate in ipairs({ "Frame", "GuiButton", "TextLabel", "TextButton", "TextBox", "ScrollingFrame", "ImageLabel" }) do
			if self.__class == candidate then return true end
		end
	end
	if class == "GuiButton" and (self.__class == "TextButton" or self.__class == "ImageButton") then return true end
	if class == "Instance" then return true end
	return false
end
methods.GetPropertyChangedSignal = function(self, name)
	local map = signalsOf[self] or {}
	if map[name] == nil then map[name] = newSignal() signalsOf[self] = map end
	return map[name]
end
methods.Destroy = function(self)
	local siblings = childrenOf[self.Parent]
	if siblings then
		local index = table.find(siblings, self)
		if index then table.remove(siblings, index) end
	end
	self.__props.Parent = nil
	self.__destroyed = true
end
methods.Remove = methods.Destroy
methods.Clone = function(self) return Instance.new(self.__class) end
methods.AddToTag = function() end
methods.Play = function(self) self.__props.IsPlaying = true end
methods.Pause = function(self) self.__props.IsPlaying = false end
methods.Stop = function(self) self.__props.IsPlaying = false end

local eventsCache = {}
local instanceMeta
local propertyDefaults = {
	AbsolutePosition = function() return Vector2.new(0, 0) end,
	AbsoluteSize = function() return Vector2.new(200, 200) end,
	AbsoluteContentSize = function() return Vector2.new(200, 240) end,
	Text = function() return "" end,
	Position = function() return UDim2.new(0, 0, 0, 0) end,
	Size = function() return UDim2.new(0, 0, 0, 0) end,
	AnchorPoint = function() return Vector2.new(0, 0) end,
	LayoutOrder = function() return 1 end,
	CanvasPosition = function() return Vector2.new(0, 0) end,
	CanvasSize = function() return UDim2.new(0, 0, 0, 0) end,
	ZIndex = function() return 1 end,
}

instanceMeta = {
	__index = function(instance, key)
		if methods[key] then return methods[key] end
		local props = rawget(instance, "__props")
		if props ~= nil and props[key] ~= nil then return props[key] end
		local cached = eventsCache[instance]
		if cached and cached[key] then return cached[key] end
		local fallback = propertyDefaults[key]
		if fallback ~= nil then return fallback() end
		if key == "Changed" or key == "Destroyed" or key == "Destroying" or key == "Activated"
			or key == "MouseButton1Click" or key == "MouseButton2Click" or key == "MouseButton1Up"
			or key == "MouseButton1Down" or key == "InputBegan" or key == "InputChanged" or key == "InputEnded"
			or key == "MouseEnter" or key == "MouseLeave" or key == "MouseMoved" or key == "Focused"
			or key == "FocusLost" or key == "FocusReceived" or key == "IsPlayingChanged"
			or key == "AncestryChanged" or key == "ParentChanged" or key == "ChildAdded" or key == "DescendantAdded" then
			eventsCache[instance] = cached or {}
			eventsCache[instance][key] = newSignal()
			return eventsCache[instance][key]
		end
		return nil
	end,
	__newindex = function(instance, key, value)
		if key == "Parent" then
			local props = rawget(instance, "__props")
			local previous = props.Parent
			if previous and childrenOf[previous] then
				local index = table.find(childrenOf[previous], instance)
				if index then table.remove(childrenOf[previous], index) end
			end
			props.Parent = value
			if value ~= nil then
				childrenOf[value] = childrenOf[value] or {}
				table.insert(childrenOf[value], instance)
			end
			return
		end
		rawset(instance, key, value)
		if instance.__props ~= nil then instance.__props[key] = value end
	end,
}

function Instance.new(className)
	if className == "BindableEvent" or className == "BindableFunction" then
		local event = newSignal()
		return {
			__rbxtype = "Instance", __class = className, Name = className, Parent = nil,
			Event = event,
			Fire = function(self, ...) event:Fire(...) end,
			Invoke = function(self, ...) return nil end,
			Destroy = function() end,
		}
	end
	local instance = setmetatable({
		__class = className,
		__rbxtype = "Instance",
		__props = { Name = className, Parent = nil },
	}, instanceMeta)
	childrenOf[instance] = {}
	table.insert(allInstances, instance)
	return instance
end

-- helper used by the harness
local function fire(instance, event, ...)
	local cache = eventsCache[instance]
	if cache and cache[event] then cache[event]:Fire(...) end
end
local function click(instance) fire(instance, "Activated") end

------------------------------------------------------------------------ services

function getgenv() return _G end
function cloneref(value) return value end
function isfile() return false end
function readfile() return nil end
function writefile() return true end
function delfile() return true end
function isfolder() return true end
makefolder = function() end
listfiles = function() return {} end

local serviceOverrides = {}
local services = {}
local signalNames = {
	InputBegan = true, InputChanged = true, InputEnded = true,
	RenderStepped = true, Stepped = true, Heartbeat = true,
	PlayerAdded = true, PlayerRemoving = true, CharacterAdded = true,
	AncestryChanged = true, ChildAdded = true, DescendantAdded = true,
	DescendantRemoving = true, Changed = true, Destroying = true, Destroyed = true,
	MouseEnter = true, MouseLeave = true, MouseMove = true, Activated = true,
	Focused = true, FocusLost = true, IsPlayingChanged = true,
	MouseButton1Click = true, MouseButton2Click = true, MouseButton1Up = true, MouseButton1Down = true,
	ThemeChanged = true, LocalPlayerChanged = true, CameraChanged = true, ViewportSizeChanged = true,
	WindowFocused = true, WindowFocusReleased = true,
}

local function getService(name)
	if services[name] then return services[name] end
	local events = {}
	local self = { __rbxtype = "Instance", __name = name }
	local overrides = serviceOverrides[name] or {}
	services[name] = self
	setmetatable(self, {
		__index = function(_, key)
			if overrides[key] ~= nil then return overrides[key] end
			if key == "GetPropertyChangedSignal" then
				return function(self2, name)
					local token = "Prop:" .. tostring(name)
					if events[token] == nil then events[token] = newSignal() end
					return events[token]
				end
			end
			if key == "GetChildren" then return function() return {} end end
			if key == "GetDescendants" then return function() return {} end end
			if key == "FindFirstChild" then return function() return nil end end
			if key == "FindFirstChildOfClass" then return function() return nil end end
			if key == "WaitForChild" then return function() return nil end end
			if key == "IsA" then return function() return false end end
			if key == "Destroy" or key == "Remove" then return function() end end
			if signalNames[key] then
				if events[key] == nil then events[key] = newSignal() end
				return events[key]
			end
			if key == "GetPlayers" then return function() return {} end end
			if key == "GetPartBoundsInBox" or key == "GetPartBoundsInRadius" then return function() return {} end end
			if key == "FindPartsInRegion3" then return function() return {} end end
			return nil
		end,
		__newindex = function(_, key, value) overrides[key] = value end,
	})
	serviceOverrides[name] = overrides
	return self
end

game = setmetatable({}, {
	__index = function(_, key)
		if key == "GetService" then return function(_, name) return getService(name) end end
		if key == "PlaceId" then return 6961824067 end
		if key == "Name" then return "MockPlace" end
		return nil
	end,
})

local counter = 0
serviceOverrides.HttpService = {
	JSONEncode = function(self, value) return "{}" end,
	JSONDecode = function(self, text) return {} end,
	GenerateGUID = function(self) counter = counter + 1; return "guid-" .. counter end,
	GenerateUUID = function(self) counter = counter + 1; return "uuid-" .. counter end,
}
serviceOverrides.UserInputService = {
	TouchEnabled = false,
	KeyboardEnabled = true,
	GamepadEnabled = false,
	GetFocusedTextBox = function() return nil end,
	IsKeyDown = function(_, code) return false end,
	IsMouseButtonPressed = function(_, code) return false end,
	GetMouseLocation = function() return Vector2.new(10, 10) end,
}
serviceOverrides.TweenService = {
	Create = function(self, item, info, goal)
		return {
			Play = function() end, Cancel = function() end, Pause = function() end,
			__rbxtype = "Tween",
		}
	end,
}
serviceOverrides.ReplicatedStorage = {
	FindFirstChild = function() return nil end,
	WaitForChild = function() return nil end,
}
serviceOverrides.Workspace = {
	CurrentCamera = nil,
	FindPartOnRay = function() return nil, Vector3.new(0, 0, 0) end,
}
serviceOverrides.StarterGui = {}
serviceOverrides.ContextActionService = {}

local localPlayer = Instance.new("LocalPlayer")
localPlayer.Name = "Tester"
localPlayer.DisplayName = "Tester"
localPlayer.UserId = 1
serviceOverrides.Players = { LocalPlayer = localPlayer }

task = {
	wait = function() return nil end,
	defer = function(fn, ...) if type(fn) == "function" then fn(...) end end,
	delay = function(duration, fn, ...) if type(fn) == "function" then fn(...) end end,
	spawn = function(fn, ...) if type(fn) == "function" then fn(...) end end,
}

gethui = function() return getService("CoreGui") end

-------------------------------------------------------------------- run the module

local chunk, err = loadfile("valkyrie.lua")
assert(chunk, err)
local lib = chunk(function(name) error("unexpected requireModule(" .. tostring(name) .. ")") end)
assert(type(lib) == "table", "module did not return a table")
assert(getgenv().ValkyrieUI ~= nil, "ui module was not published")

local function step(label, fn)
	local ok, result = pcall(fn)
	if not ok then
		print("FAIL  " .. label .. " :: " .. tostring(result))
		os.exit(1)
	end
	print("ok    " .. label)
	return result
end

step("CreateWindow", function()
	return lib:CreateWindow({
		Title = "<b>VALKYRIE</b>",
		Footer = "VALKYRIE  /  UI 5.1",
		ToggleKeybind = Enum.KeyCode.RightShift,
		Center = true,
		AutoShow = false,
		EnableSidebarResize = false,
		Icon = "command",
		CornerRadius = 6,
		Size = UDim2.fromOffset(960, 650),
		GlobalSearch = true,
		Font = Enum.Font.Gotham,
		Animations = { ToggleWindow = true, TabSwitch = true, Dropdown = true, Groupbox = true, KeyPicker = true },
	})
end)

local window = lib.Window
assert(window ~= nil, "no window")
assert(window.MainFrame ~= nil, "window.MainFrame missing")
assert(lib.ScreenGui ~= nil, "lib.ScreenGui missing")
assert(lib.WindowContainer ~= nil, "lib.WindowContainer missing")
assert(lib.KeybindFrame ~= nil, "lib.KeybindFrame missing")

step("AddTab x3", function()
	for _, name in ipairs({ "Player", "Combat", "Configs" }) do
		window:AddTab(name, "shield", "group")
	end
end)

local tab = lib.Tabs.Player
assert(tab ~= nil, "tab registry empty")

local left, right
step("groupboxes", function()
	left = tab:AddLeftGroupbox("Movement", "footprints", "desc")
	right = tab:AddRightGroupbox("Aim", "crosshair")
end)

step("build-order patcher (BoxHolder.LayoutOrder)", function()
	left.BoxHolder.LayoutOrder = 10
	right.BoxHolder.LayoutOrder = 20
	assert(left.BoxHolder == left.Frame, "BoxHolder should be the section frame")
end)

local toggle, slider, dropdown, multi, input2, button, label, divider, color, picker, depbox, subtabs
step("elements", function()
	toggle = left:AddToggle("WalkspeedToggle", { Title = "Walkspeed", Default = false, Callback = function() end })
	slider = left:AddSlider("WalkspeedSlider", { Title = "Walkspeed", Min = 16, Max = 500, Default = 26, Decimals = 0 })
	dropdown = left:AddDropdown("MethodDropdown", { Title = "Method", Values = { "A", "B", "C" }, Default = "A" })
	multi = left:AddMultiDropdown("GroupNoclip", { Title = "Group", Values = { "x", "y" } })
	input2 = left:AddInput("CustomText", { Title = "Text", Default = "hi", Placeholder = "..." })
	button = left:AddButton("DoThing", { Title = "Do thing", Func = function() end })
	label = left:AddLabel("CurrentTime", { Text = "Current time: 00:00", DoesWrap = true })
	divider = left:AddDivider()
	color = right:AddColorPicker("FillColour", { Title = "Fill", Default = Color3.fromRGB(200, 25, 35) })
	picker = right:AddKeyPicker("TestBind", { Text = "Test bind", Mode = "Toggle", Default = "RightShift", NoUI = false, SyncToggleState = true })
	depbox = right:AddDependencyBox()
	depbox:SetupDependencies({ { dropdown, "B" } })
	depbox:AddToggle("NestedToggle", { Title = "Nested", Default = true })
	subtabs = right:AddRightTabbox("NetworkTools")
	local sub = subtabs:AddTab("Advanced")
	sub:AddToggle("SubToggle", { Title = "Sub toggle", Default = false })
end)

step("chaining", function()
	local chained = right:AddLabel("Menu Keybind"):AddKeyPicker("menukey", { Text = "Menu Keybind", Mode = "Toggle", Default = "RightShift", NoUI = false })
	assert(chained ~= nil, "chained keypicker missing")
	local btn = right:AddButton("Add Object", function() end):AddButton("Clear", function() end)
	assert(btn ~= nil, "chained button missing")
end)

step("registries", function()
	assert(lib.Toggles.WalkspeedToggle == toggle, "toggle registry")
	assert(lib.Options.WalkspeedSlider == slider, "option registry")
	assert(lib.Labels.CurrentTime == label, "label registry")
	assert(lib.Tabs.Player == tab, "tab registry")
	assert(toggle.Type == "Toggle" and slider.Type == "Slider", "Type fields for the config parser")
	assert(dropdown.Multi == false and multi.Multi == true, "Multi field")
	assert(type(picker.Modifiers) == "table" and picker.Mode == "Toggle", "keypicker fields")
end)

step("values + callbacks", function()
	local fired = 0
	toggle.Callback = function(value) fired = fired + 1 end
	toggle:SetValue(true)
	assert(toggle.Value == true, "toggle value")
	slider:SetValue(120)
	assert(slider.Value == 120, "slider value " .. tostring(slider.Value))
	dropdown:SetValue("B")
	assert(dropdown.Value == "B", "dropdown value")
	multi:SetValues({ "x" })
	assert(type(multi.Value) == "table", "multi value")
	input2:SetValue("typed")
	assert(input2.Value == "typed", "input value")
	color:SetValueRGB(Color3.fromRGB(10, 20, 30), 0.25)
	assert(typeof(color.Value) == "Color3" and color.Transparency == 0.25, "color value")
	label:SetText("Current time: 12:00")
	assert(label.Value == "Current time: 12:00", "label text")
	button:SetText("Renamed")
	picker:SetValue({ "Q", "Hold", { "LCtrl" } })
	assert(picker.Value == "Q" and picker.Mode == "Hold" and picker.Modifiers[1] == "LCtrl", "keypicker setvalue")
	picker:SetMenuVisibility(false)
	dropdown:SetValues({ "A", "B", "C", "D" })
	dropdown:AddValues({ "E" })
	dropdown:SetDisabledValues({ "C" })
	slider:SetMin(10)
	slider:SetMax(999)
	toggle:SetupDependencies({ { label, true } })
end)

step("dependency box", function()
	depbox:SetupDependencies({ { lib.Options.MethodDropdown, "B" } })
	depbox:SetupDependencies({ { lib.Options.MethodDropdown, "C" } })
end)

step("visibility + destroy", function()
	toggle:SetVisible(false)
	toggle:SetVisible(true)
	toggle:SetDisabled(true)
	toggle:SetDisabled(false)
	local doomed = right:AddToggle("Doomed", { Title = "Doomed" })
	doomed:Destroy()
	assert(lib.Toggles.Doomed == nil, "destroy should clear the registry")
end)

step("dialogs", function()
	local dialog = window:AddDialog("RenameTheme", {
		Title = "Rename theme",
		Description = "New name",
		FooterButtons = {
			ok = { Title = "Rename", Variant = "Primary", Callback = function() end, Order = 2 },
			cancel = { Title = "Cancel", Variant = "Ghost", Callback = function() end, Order = 1 },
		},
	})
	dialog:SetButtonDisabled("ok", true)
	dialog:SetButtonOrder("ok", 3)
	dialog:SetTitle("relabelled")
	assert(dialog:GetTitle() == "relabelled", "dialog GetTitle round-trip")
	dialog:SetDescription("changed")
	assert(dialog:GetDescription() == "changed", "dialog GetDescription round-trip")
	dialog:ChangeDescription("changed again")
	dialog:AddFooterButton("extra", { Title = "Extra", Callback = function() end })
	dialog:RemoveFooterButton("extra")
	dialog:Dismiss()
	local second = window:AddDialog("Plain", { Title = "Plain", OutsideClickDismiss = false })
	second:Destroy()
end)

-- every widget method the consumer script reaches for outside the library itself
step("consumer call sites", function()
	-- Main: task.spawn -> for tab in lib.Tabs -> for box in tab.Groupboxes -> box:Resize()
	local resized = 0
	for _, iterationTab in pairs(lib.Tabs) do
		assert(type(iterationTab.Groupboxes) == "table", "tabs must expose Groupboxes")
		for _, box in pairs(iterationTab.Groupboxes) do
			assert(type(box.Resize) == "function", "groupboxes must be Resize()-able")
			box:Resize()
			box:SetCollapsed(true)
			box:SetCollapsed(false)
			resized = resized + 1
		end
	end
	assert(resized > 0, "the Resize loop has to have something to resize")
	-- Main: local note = lib:Notify{ Persist = true } ... note:ChangeDescription(...) ... note:Destroy()
	local note = lib:Notify({
		Title = "VALKYRIE",
		Description = "Destroyed 0/3 toys",
		Persist = true,
		SoundId = n34,
		BigIcon = "bell",
		Volume = 4,
		IconColor = Color3.new(1, 1, 1),
	})
	assert(type(note.ChangeDescription) == "function", "notify ChangeDescription")
	assert(type(note.Destroy) == "function", "notify Destroy")
	note:ChangeDescription("Destroyed 1/3 toys")
	note:SetTitle("VALKYRIE")
	note:Destroy()
end)

step("notify", function()
	local note = lib:Notify({ Title = "Saved", Description = "config saved", Time = 3, SoundId = "rbxassetid://9112629783", Volume = 4, Persist = false })
	note:ChangeDescription("still saving")
	note:Dismiss()
	lib:Notify("positional string")
end)

step("draggables", function()
	local dragged = lib:AddDraggableLabel("Object Info")
	dragged:SetVisible(false)
	dragged:SetText("hello")
	local mobileButton = lib:AddDraggableButton("Break Part", function() end)
	mobileButton.Button.Position = UDim2.fromOffset(20, 40)
	mobileButton:Destroy()
end)

step("theme pipeline", function()
	lib:AddToRegistry(Instance.new("TextLabel"), { TextColor3 = "FontColor", BackgroundColor3 = "AccentColor", FontFace = "Font" })
	lib.Scheme.BackgroundColor = Color3.fromRGB(18, 18, 18)
	lib.Scheme["AccentColor"] = Color3.fromRGB(210, 40, 40)
	local swapped = { BackgroundColor = Color3.fromRGB(22, 22, 22), MainColor = Color3.fromRGB(40, 40, 40),
		AccentColor = Color3.fromRGB(180, 20, 30), OutlineColor = Color3.fromRGB(80, 20, 28),
		FontColor = Color3.fromRGB(240, 240, 240), Font = Font.fromEnum(Enum.Font.Gotham) }
	lib.Scheme = swapped
	assert(lib.Scheme.BackgroundColor == Color3.fromRGB(22, 22, 22), "scheme swap should stay live")
	lib:UpdateColorsUsingRegistry()
	lib:SetDPIScale(100)
	lib:SetFont(Enum.Font.Gotham)
	lib:SetNotifySide("Left")
	lib:SetBackgroundImage("123456")
end)

step("animations + window api", function()
	window:SetAnimations({ ToggleWindow = false, TabSwitch = true })
	window:SetSidebarWidth(200)
	assert(window:GetSidebarWidth() == 200, "sidebar width")
	window:SetFooterHeight(24)
	window:SetFooter("footer")
	window:SetTitle("renamed")
	window:Toggle(true)
	window:Toggle(false)
	tab:Select()
	window:Home()
end)

step("neon-shaped consumer", function()
	-- what requireModule("Neon") reads off the library/window pair
	assert(lib.Options ~= nil and lib.Toggles ~= nil, "registries")
	lib:OnUnload(function() end)
	lib:GiveSignal(Instance.new("Frame").GetPropertyChangedSignal(Instance.new("Frame"), "Size"))
	lib.ValkyrieNeon = { ApplyTheme = function() end }
	lib.ValkyrieNeon:ApplyTheme()
	lib.ToggleKeybind = lib.Options.menukey
	assert(lib.ToggleKeybind ~= nil, "toggle keybind assignment")
end)

step("save/load contract", function()
	-- mirrors SaveManager's ElementParser expectations
	assert(lib.Toggles.WalkspeedToggle.Value ~= nil, "Toggle.Value")
	assert(lib.Options.WalkspeedSlider.Value ~= nil, "Slider.Value")
	assert(lib.Options.MethodDropdown.Value ~= nil and lib.Options.MethodDropdown.Multi ~= nil, "Dropdown.Value/Multi")
	assert(typeof(lib.Options.FillColour.Value) == "Color3" and lib.Options.FillColour.Transparency ~= nil, "ColorPicker")
	assert(lib.Options.TestBind.Mode and lib.Options.TestBind.Value and lib.Options.TestBind.Modifiers and lib.Options.TestBind.Toggled ~= nil, "KeyPicker")
	assert(lib.Options.CustomText.Value ~= nil, "Input")
	local indexed = 0
	for _ in pairs(lib.Toggles) do indexed = indexed + 1 end
	for _ in pairs(lib.Options) do indexed = indexed + 1 end
	assert(indexed > 0, "SaveManager iterates these tables")
	for index, element in pairs(lib.Options) do
		assert(type(index) == "string" and element.Type, "options must be string-keyed with a Type")
	end
end)

step("unload", function()
	lib:Unload()
end)

print("SMOKE OK  (" .. tostring(#allInstances) .. " instances created)")
