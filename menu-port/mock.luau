-- Mock Roblox environment for the VALKYRIE integration harness.
-- Plain-Luau compatible; only what the interface modules touch.

-- typeof must be overridden globally (the modules branch on typeof(x) == "Color3").
local realTypeof = typeof
function typeof(value)
	if type(value) == "table" then
		local marker = rawget(value, "__rbxtype")
		if marker then return marker end
	end
	return realTypeof(value)
end

-- luau-web ships a read-only _G; the modules under test rawset onto it, so give
-- them a plain writable table instead (Roblox _G is writable, this only emulates).
if not pcall(function() rawset(_G, "__valkyrieProbe", true) end) then
	_G = {}
end

-- builtin libraries are read-only too: only fill in what is genuinely missing.
local function ensure(namespace, name, fallback)
	if namespace and namespace[name] == nil then
		pcall(function() namespace[name] = fallback end)
	end
end
ensure(os, "clock", function() return 0 end)
ensure(os, "time", function() return 1700000000 end)
ensure(os, "date", function() return "01.01.2026 00:00:00" end)

task = {
	_now = 0,
	wait = function(seconds) return nil end,
	defer = function(fn, ...)
		if type(fn) == "function" then task.spawn(fn, ...) end
	end,
	spawn = function(fn, ...)
		if type(fn) == "function" then
			local co = coroutine.create(fn)
			coroutine.resume(co, ...)
		end
	end,
	delay = function(seconds, fn, ...)
		if type(fn) == "function" then
			local co = coroutine.create(fn)
			coroutine.resume(co, ...)
		end
	end,
}

local warnings = {}
function warn(message, ...)
	table.insert(warnings, tostring(message))
end
rawset(_G, "MockWarnings", warnings)

------------------------------------------------------------------ value types

local Color3 = {}
local colorCache = {}
local colorMeta = {}
colorMeta.__index = function(self, key)
	if key == "R" then return rawget(self, "r") end
	if key == "G" then return rawget(self, "g") end
	if key == "B" then return rawget(self, "b") end
	if key == "ToHex" then
		return function(self2)
			return string.format("%02X%02X%02X",
				math.floor((self2.r or 0) * 255 + 0.5),
				math.floor((self2.g or 0) * 255 + 0.5),
				math.floor((self2.b or 0) * 255 + 0.5))
		end
	end
	if key == "Lerp" then
		return function(self2, other, alpha)
			return Color3.new(
				(self2.r or 0) + ((other.r or 0) - (self2.r or 0)) * alpha,
				(self2.g or 0) + ((other.g or 0) - (self2.g or 0)) * alpha,
				(self2.b or 0) + ((other.b or 0) - (self2.b or 0)) * alpha)
		end
	end
	if key == "ToHSV" then
		return function(self2)
			local r, g, b = self2.r or 0, self2.g or 0, self2.b or 0
			local max, min = math.max(r, g, b), math.min(r, g, b)
			local h, s, v = 0, 0, max
			if max > 0 then s = (max - min) / max end
			if max ~= min then
				local delta = max - min
				if r == max then
					h = (g - b) / delta
				elseif g == max then
					h = 2 + (b - r) / delta
				else
					h = 4 + (r - g) / delta
				end
				h = h / 6
				if h < 0 then h = h + 1 end
			end
			return h, s, v
		end
	end
	return nil
end
colorMeta.__eq = function(a, b)
	return a.r == b.r and a.g == b.g and a.b == b.b
end
colorMeta.__tostring = function(self)
	return string.format("Color3.fromRGB(%d, %d, %d)",
		math.floor((self.r or 0) * 255 + 0.5), math.floor((self.g or 0) * 255 + 0.5), math.floor((self.b or 0) * 255 + 0.5))
end

function Color3.fromRGB(r, g, b)
	local key = tostring(r) .. "," .. tostring(g) .. "," .. tostring(b)
	if colorCache[key] then return colorCache[key] end
	local value = setmetatable({
		__rbxtype = "Color3", r = (r or 0) / 255, g = (g or 0) / 255, b = (b or 0) / 255,
	}, colorMeta)
	colorCache[key] = value
	return value
end
function Color3.new(r, g, b) return Color3.fromRGB((r or 0) * 255, (g or 0) * 255, (b or 0) * 255) end
function Color3.fromHSV(hue, sat, value)
	local h = ((hue or 0) % 1) * 6
	local s = math.clamp(sat or 0, 0, 1)
	local v = math.clamp(value or 0, 0, 1)
	local i = math.floor(h)
	local f = h - i
	local p = v * (1 - s)
	local q = v * (1 - (s * f))
	local r = v * (1 - (s * (1 - f)))
	if i == 0 then return Color3.new(v, r, p)
	elseif i == 1 then return Color3.new(q, v, p)
	elseif i == 2 then return Color3.new(p, v, r)
	elseif i == 3 then return Color3.new(p, q, v)
	elseif i == 4 then return Color3.new(r, p, v)
	end
	return Color3.new(v, p, q)
end
function Color3.fromHex(hex)
	hex = tostring(hex):gsub("#", "")
	if #hex == 3 then
		hex = hex:sub(1, 1) .. hex:sub(1, 1) .. hex:sub(2, 2) .. hex:sub(2, 2) .. hex:sub(3, 3) .. hex:sub(3, 3)
	end
	return Color3.fromRGB(
		tonumber(string.sub(hex, 1, 2), 16) or 0,
		tonumber(string.sub(hex, 3, 4), 16) or 0,
		tonumber(string.sub(hex, 5, 6), 16) or 0)
end

local UDim = {}
function UDim.new(scale, offset) return { __rbxtype = "UDim", Scale = scale or 0, Offset = offset or 0 } end
local UDim2 = {}
function UDim2.new(a, b, c, d) return { __rbxtype = "UDim2", X = UDim.new(a, b), Y = UDim.new(c, d) } end
function UDim2.fromScale(x, y) return UDim2.new(x, 0, y, 0) end
function UDim2.fromOffset(x, y) return UDim2.new(0, x or 0, 0, y or 0) end

local Vector2 = {}
function Vector2.new(x, y) return { __rbxtype = "Vector2", X = x or 0, Y = y or 0 } end
Vector2.zero = Vector2.new(0, 0)
local Vector3 = {}
function Vector3.new(x, y, z) return { __rbxtype = "Vector3", X = x or 0, Y = y or 0, Z = z or 0 } end
Vector3.zero = Vector3.new(0, 0, 0)

local TweenInfo = {}
function TweenInfo.new(...) return { __rbxtype = "TweenInfo", args = { ... } } end
local NumberSequence = {}
function NumberSequence.new(...) return { __rbxtype = "NumberSequence", keys = { ... } } end
local NumberSequenceKeypoint = {}
function NumberSequenceKeypoint.new(time, value, transparency)
	return { __rbxtype = "NumberSequenceKeypoint", Time = time, Value = value, Transparency = transparency or 0 }
end
local ColorSequence = {}
function ColorSequence.new(...) return { __rbxtype = "ColorSequence", keys = { ... } } end
local ColorSequenceKeypoint = {}
function ColorSequenceKeypoint.new(time, value)
	return { __rbxtype = "ColorSequenceKeypoint", Time = time, Value = value }
end
local Rect = {}
function Rect.new(...) return { __rbxtype = "Rect" } end

local Random = {}
local randomSeed = 12345
function Random.new(seed)
	local state = seed or randomSeed
	return {
		__rbxtype = "Random",
		NextNumber = function(self, lo, hi)
			state = (state * 1103515245 + 12345) % 2147483648
			local unit = (state / 2147483648)
			local low = lo or 0
			local high = hi or 1
			return low + (high - low) * unit
		end,
		NextInteger = function(self, lo, hi) return math.floor((lo or 0) + ((hi or 2) - (lo or 0)) / 2) end,
	}
end

--------------------------------------------------- Font.fromEnum + enum types

local Font = {}
local enumTypes = {}
local enumItems = {}

local function makeEnumItem(enumName, itemName)
	local id = enumName .. "." .. itemName
	if enumItems[id] then return enumItems[id] end
	local item = setmetatable({
		__rbxtype = "EnumItem", Name = itemName, Value = #enumItems,
	}, {
		__index = function(self, key)
			if key == "EnumType" then return Enum[enumName] end
			return nil
		end,
		__tostring = function() return "Enum." .. enumName .. "." .. itemName end,
	})
	enumItems[id] = item
	return item
end

Enum = setmetatable({}, {
	__index = function(_, name)
		if enumTypes[name] then return enumTypes[name] end
		local enumType = setmetatable({ __rbxtype = "Enum", Name = name }, {
			__index = function(self, key)
				if key == "GetEnumItems" then
					return function()
						local out = {}
						for id, item in pairs(enumItems) do
							if id:sub(1, #name + 1) == name .. "." then table.insert(out, item) end
						end
						if #out == 0 then table.insert(out, makeEnumItem(name, "Default")) end
						return out
					end
				end
				if key == "Name" then return name end
				if type(key) == "string" then return makeEnumItem(name, key) end
				return nil
			end,
			__tostring = function() return "Enum." .. name end,
		})
		enumTypes[name] = enumType
		return enumType
	end,
})

function Font.fromEnum(value)
	return { __rbxtype = "Font", Family = tostring(value and value.Name or "Gotham"), Weight = 0, Style = "Normal" }
end
function Font.new(family, style, weight)
	return { __rbxtype = "Font", Family = tostring(family or "Gotham"), Style = tostring(style or "Normal"), Weight = weight or 0 }
end
local CFrame = {}
function CFrame.new(...) return { __rbxtype = "CFrame" } end
function CFrame.lookAt(...) return { __rbxtype = "CFrame" } end

--------------------------------------------------------------------- instances

local childrenOf = {}
local propertyDefaults = {
	AbsolutePosition = function() return Vector2.new(0, 0) end,
	AbsoluteSize = function() return Vector2.new(220, 220) end,
	AbsoluteContentSize = function() return Vector2.new(220, 260) end,
	Text = function() return "" end,
	Position = function() return UDim2.new(0, 0, 0, 0) end,
	Size = function() return UDim2.new(0, 0, 0, 0) end,
	AnchorPoint = function() return Vector2.new(0, 0) end,
	LayoutOrder = function() return 1 end,
	CanvasPosition = function() return Vector2.new(0, 0) end,
	CanvasSize = function() return UDim2.new(0, 0, 0, 0) end,
	ZIndex = function() return 1 end,
	Style = function() return Enum.SurfaceType.Smooth end,
}
local eventNames = {
	Changed = true, Destroyed = true, Destroying = true, Activated = true,
	MouseButton1Click = true, MouseButton2Click = true, MouseButton1Up = true, MouseButton1Down = true,
	MouseEnter = true, MouseLeave = true, MouseMoved = true, MouseWheelForward = true, MouseWheelBackward = true,
	InputBegan = true, InputChanged = true, InputEnded = true, Focused = true, FocusLost = true,
	IsPlayingChanged = true, AncestryChanged = true, ParentChanged = true, ChildAdded = true,
	ChildRemoved = true, DescendantAdded = true, DescendantRemoving = true, Location = true, Touched = true,
	Detection = true, UnDetection = true, Removed = true,
}
local signalsCache = {}
local methods = {}
local instanceCount = 0

local function newSignal()
	local handlers = {}
	local signal = {
		__rbxtype = "RBXScriptSignal",
		Connect = function(self, fn)
			table.insert(handlers, fn)
			return {
				__rbxtype = "RBXScriptConnection", Connected = true,
				Disconnect = function(self2)
					self2.Connected = false
					local index = table.find(handlers, fn)
					if index then table.remove(handlers, index) end
				end,
			}
		end,
		Once = function(self, fn) return signal:Connect(fn) end,
		Wait = function() return nil end,
		Fire = function(self, ...)
			for _, fn in ipairs(handlers) do fn(...) end
		end,
	}
	return signal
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
	for _, child in ipairs(childrenOf[self] or {}) do
		if child.Name == name then return child end
	end
	return nil
end
methods.FindFirstChildOfClass = function(self, class)
	for _, child in ipairs(childrenOf[self] or {}) do
		if child.__class == class then return child end
	end
	return nil
end
methods.FindFirstDescendant = function(self, name)
	for _, child in ipairs(methods.GetDescendants(self)) do
		if child.Name == name then return child end
	end
	return nil
end
methods.WaitForChild = function(self, name)
	return methods.FindFirstChild(self, name) or Instance.new("Frame")
end
methods.IsA = function(self, class)
	if self.__class == class then return true end
	if class == "Instance" then return true end
	if class == "GuiObject" then
		for _, candidate in ipairs({ "Frame", "TextLabel", "TextButton", "TextBox", "ScrollingFrame", "ImageLabel", "ImageButton", "ViewportFrame" }) do
			if self.__class == candidate then return true end
		end
	end
	if class == "GuiBase2d" then
		for _, candidate in ipairs({ "UIListLayout", "UICorner", "UIStroke", "UIGradient", "UIPadding", "UIScale", "UIGridLayout" }) do
			if self.__class == candidate then return true end
		end
	end
	if class == "GuiButton" and (self.__class == "TextButton" or self.__class == "ImageButton") then return true end
	if class == "BasePart" and self.__class == "Part" then return true end
	if class == "DataRow" then return false end
	return false
end
methods.GetPropertyChangedSignal = function(self, name)
	local cache = signalsCache[self]
	if cache == nil then
		cache = {}
		signalsCache[self] = cache
	end
	if cache["prop:" .. tostring(name)] == nil then cache["prop:" .. tostring(name)] = newSignal() end
	return cache["prop:" .. tostring(name)]
end
methods.Destroy = function(self)
	local siblings = childrenOf[self.Parent]
	if siblings then
		local index = table.find(siblings, self)
		if index then table.remove(siblings, index) end
	end
	rawset(self, "Parent", nil)
	self.__destroyed = true
end
methods.Remove = methods.Destroy
methods.Clone = function(self) return Instance.new(self.__class) end
methods.AddToTag = function() end
methods.HasTag = function() return false end
methods.GetFullName = function(self) return self.Name end
methods.Play = function(self) self.IsPlaying = true end
methods.Pause = function(self) self.IsPlaying = false end
methods.Stop = function(self) self.IsPlaying = false end
methods.SetPrimaryPart = function() end
methods.PivotTo = function() end
methods.TweenTo = function() end
methods.GetAttribute = function() return nil end
methods.SetAttribute = function() end

local guiClasses = {
	Frame = true, ScrollingFrame = true, ViewportFrame = true, TextLabel = true, TextButton = true,
	TextBox = true, ImageLabel = true, ImageButton = true, ScreenGui = true, BillboardGui = true,
	SurfaceGui = true, CanvasGroup = true,
}

local instanceMeta = {}

function instanceMeta.__index(instance, key)
	if methods[key] ~= nil then return methods[key] end
	local props = rawget(instance, "__props")
	if props and props[key] ~= nil then return props[key] end
	local cache = signalsCache[instance]
	if cache and cache[key] then return cache[key] end
	local fallback = propertyDefaults[key]
	if fallback ~= nil then return fallback() end
	if eventNames[key] then
		if cache == nil then
			cache = {}
			signalsCache[instance] = cache
		end
		cache[key] = newSignal()
		return cache[key]
	end
	if guiClasses[instance.__class] and key == "Parent" then return props and props.Parent end
	return nil
end

function instanceMeta.__newindex(instance, key, value)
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
	local props = rawset and rawget(instance, "__props")
	if props then props[key] = value end
end

Instance = {}
function Instance.new(className)
	instanceCount = instanceCount + 1
	if className == "BindableEvent" then
		local event = newSignal()
		return setmetatable({
			__rbxtype = "BindableEvent", __class = className, Name = className,
			Event = event,
			Fire = function(self, ...) event:Fire(...) end,
			Destroy = function() end,
		}, {})
	end
	if className == "BindableFunction" then
		return setmetatable({
			__rbxtype = "BindableFunction", __class = className, Name = className,
			OnInvoke = newSignal(),
			Invoke = function() return nil end,
			Destroy = function() end,
		}, {})
	end
	local instance = setmetatable({
		__rbxtype = "Instance", __class = className,
		__props = { Name = className, Parent = nil },
	}, instanceMeta)
	childrenOf[instance] = {}
	return instance
end

--------------------------------------------------------------------- services

local services = {}
local serviceMethods = {}
local filesystem = {}
local folders = {}

local signalNames = {
	InputBegan = true, InputChanged = true, InputEnded = true, RenderStepped = true, Stepped = true,
	Heartbeat = true, PlayerAdded = true, PlayerRemoving = true, CharacterAdded = true,
	AncestryChanged = true, ChildAdded = true, DescendantAdded = true, DescendantRemoving = true,
	Changed = true, Destroying = true, Destroyed = true, MouseEnter = true, MouseLeave = true,
	MouseMove = true, Activated = true, Focused = true, FocusLost = true, IsPlayingChanged = true,
	MouseButton1Click = true, MouseButton2Click = true, MouseButton1Up = true, MouseButton1Down = true,
	ThemeChanged = true, LocalPlayerChanged = true, CameraChanged = true, ViewportSizeChanged = true,
	WindowFocused = true, WindowFocusReleased = true, MovementStateChanged = true, StateChanged = true,
	PromptTriggered = true, Triggered = true, Changed2 = true, Stepped2 = true,
}

local function jsonEncode(value, indent, seen)
	local kind = typeof(value)
	if kind == "table" then
		if seen[value] then return "null" end
		seen[value] = true
		local isArray = #value > 0
		local parts = {}
		if isArray then
			for _, item in ipairs(value) do table.insert(parts, jsonEncode(item, indent + 1, seen)) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for key in pairs(value) do table.insert(keys, key) end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, key in ipairs(keys) do
			table.insert(parts, string.format("%q:%s", tostring(key), jsonEncode(value[key], indent + 1, seen)))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif kind == "string" then
		return string.format("%q", value)
	elseif kind == "boolean" then
		return tostring(value)
	elseif kind == "number" then
		return tostring(value)
	end
	return "null"
end

local function jsonDecode(text)
	local pos = 1
	local skip, value, object, array, str, number
	skip = function()
		while pos <= #text do
			local char = text:sub(pos, pos)
			if char == " " or char == "\t" or char == "\n" or char == "\r" then
				pos = pos + 1
			else
				break
			end
		end
	end
	str = function()
		local out = {}
		pos = pos + 1
		while pos <= #text do
			local char = text:sub(pos, pos)
			if char == '"' then
				pos = pos + 1
				return table.concat(out)
			elseif char == "\\" then
				local next2 = text:sub(pos + 1, pos + 1)
				table.insert(out, next2)
				pos = pos + 2
			else
				table.insert(out, char)
				pos = pos + 1
			end
		end
		return table.concat(out)
	end
	number = function()
		local start = pos
		while pos <= #text and text:sub(pos, pos):match("[%d%.%-eE%+]") do pos = pos + 1 end
		return tonumber(text:sub(start, pos - 1))
	end
	value = function()
		skip()
		local char = text:sub(pos, pos)
		if char == "{" then
			return object()
		elseif char == "[" then
			return array()
		elseif char == '"' then
			return str()
		elseif text:sub(pos, pos + 3) == "true" then
			pos = pos + 4
			return true
		elseif text:sub(pos, pos + 4) == "false" then
			pos = pos + 5
			return false
		elseif text:sub(pos, pos + 3) == "null" then
			pos = pos + 4
			return nil
		end
		return number()
	end
	object = function()
		local out = {}
		pos = pos + 1
		skip()
		if text:sub(pos, pos) == "}" then
			pos = pos + 1
			return out
		end
		while true do
			skip()
			local key = str()
			skip()
			pos = pos + 1
			out[key] = value()
			skip()
			local char = text:sub(pos, pos)
			pos = pos + 1
			if char == "}" then break end
		end
		return out
	end
	array = function()
		local out = {}
		pos = pos + 1
		skip()
		if text:sub(pos, pos) == "]" then
			pos = pos + 1
			return out
		end
		while true do
			table.insert(out, value())
			skip()
			local char = text:sub(pos, pos)
			pos = pos + 1
			if char == "]" then break end
		end
		return out
	end
	local ok, result = pcall(value)
	if ok then return result end
	return nil
end

serviceMethods.HttpService = {
	JSONEncode = function(self, value) return jsonEncode(value, 0, {}) end,
	JSONDecode = function(self, text) return jsonDecode(tostring(text)) end,
	GenerateGUID = function(self, shared)
		guidCounter = guidCounter + 1
		return "mock-guid-" .. guidCounter
	end,
	GenerateUUID = function(self)
		guidCounter = guidCounter + 1
		return "mock-uuid-" .. guidCounter
	end,
	GetLastHttpError = function() return "" end,
}
guidCounter = 0

serviceMethods.UserInputService = {
	TouchEnabled = false,
	KeyboardEnabled = true,
	GamepadEnabled = false,
	GetFocusedTextBox = function() return nil end,
	IsKeyDown = function(self, code) return false end,
	IsMouseButtonPressed = function(self, code) return false end,
	GetMouseLocation = function() return Vector2.new(30, 30) end,
	GetDeviceInfo = function(self, info) return "" end,
}
serviceMethods.TweenService = {
	Create = function(self, instance, info, goal)
		return {
			__rbxtype = "Tween",
			Play = function() end,
			Pause = function() end,
			Cancel = function() end,
		}
	end,
}
serviceMethods.RunService = {
	IsClient = true, IsStudio = false, IsRBX = true,
}
serviceMethods.ReplicatedStorage = {}
serviceMethods.MarketplaceService = {
	UserOwnsProductAsync = function() return true end,
	UserOwnsGamePassAsync = function() return true end,
}
serviceMethods.ContextActionService = {
	BindAction = function() end, UnbindAction = function() end, GetButton = function() return nil end,
}
serviceMethods.VirtualUser = {}
serviceMethods.StarterGui = {
	SetCoreGuiEnabled = function() end, GetCore = function() return {} end,
}
serviceMethods.SoundService = {}
serviceMethods.CoreGui = {}
serviceMethods.Workspace = {}
serviceMethods.Lightning = {}
serviceMethods.Teams = {}
serviceMethods.Players = {}

local function makeService(name)
	if services[name] then return services[name] end
	local signals = {}
	local overrides = serviceMethods[name] or {}
	serviceMethods[name] = overrides
	local service = { __rbxtype = "Instance", __class = name, Name = name }
	services[name] = service
	setmetatable(service, {
		__index = function(self, key)
			if overrides[key] ~= nil then return overrides[key] end
			if key == "GetPropertyChangedSignal" then
				return function(self2, prop)
					local token = "prop:" .. tostring(prop)
					if signals[token] == nil then signals[token] = newSignal() end
					return signals[token]
				end
			end
			if key == "GetChildren" or key == "GetDescendants" or key == "GetPlayers" then
				return function() return {} end
			end
			if key == "FindFirstChild" or key == "WaitForChild" or key == "FindFirstDescendant" then
				return function() return nil end
			end
			if key == "FindFirstChildOfClass" then return function() return nil end end
			if key == "IsA" then return function() return false end end
			if key == "Destroy" or key == "Remove" then return function() end end
			if type(key) == "string" then
				if signalNames[key] then
					if signals[key] == nil then signals[key] = newSignal() end
					return signals[key]
				end
			end
			return nil
		end,
		__newindex = function(self, key, value) overrides[key] = value end,
	})
	return service
end

local localPlayer = Instance.new("Folder")
localPlayer.Name = "Tester"
localPlayer.DisplayName = "Tester"
localPlayer.UserId = 1
localPlayer.Character = nil
rawset(localPlayer, "__class", "Player")
serviceMethods.Players.LocalPlayer = localPlayer

game = setmetatable({ PlaceId = 6961824067, PlaceVersion = 1, GameId = 1, Name = "Mock" }, {
	__index = function(self, key)
		if key == "GetService" then return function(self2, name) return makeService(name) end end
		if key == "service" then return function(self2, name) return makeService(name) end end
		if key == "Workspace" then return makeService("Workspace") end
		if key == "Players" then return makeService("Players") end
		if key == "ReplicatedStorage" then return makeService("ReplicatedStorage") end
		if key == "GetPlayers" then return function() return {} end end
		return nil
	end,
})
workspace = makeService("Workspace")

function getgenv() return _G end
function gethui() return makeService("CoreGui") end
function gethwid() return "mock" end
function identifyexecutor() return "MockExecutor", "1.0" end
function isexecutorclosure() return false end
function getcallingscript() return nil end
function request(options)
	return { Success = false, StatusCode = 0, Body = "" }
end
function http_request(options) return request(options) end
function syn(...) end
function getservice(name) return makeService(name) end
function toproxy() return nil end
function checkfilecall() end
function getrensyn() end

-- file system
function isfile(path) return filesystem[tostring(path)] ~= nil end
function readfile(path) return filesystem[tostring(path)] end
function writefile(path, content) filesystem[tostring(path)] = tostring(content) return true end
function appendfile(path, content)
	filesystem[tostring(path)] = (filesystem[tostring(path)] or "") .. tostring(content)
	return true
end
function delfile(path)
	filesystem[tostring(path)] = nil
	return true
end
function isfolder(path) return folders[tostring(path)] == true end
function makefolder(path)
	folders[tostring(path)] = true
	return true
end
function delfolder(path)
	folders[tostring(path)] = nil
	return true
end
function listfiles(path)
	local out = {}
	for file in pairs(filesystem) do
		if tostring(file):sub(1, #path) == path then table.insert(out, file) end
	end
	return out
end
function getassets() return {} end
function getcustomasset(path) return path end
function queue_on_teleport() end
function setclipboard() end
function setfflag() end
function getgenvsafe() return _G end

-- luau-web keeps _G separate from the real global table, so publish both.
MockInstances = function() return instanceCount end
MockServices = services
MockFilesystem = filesystem
rawset(_G, "MockInstances", MockInstances)

return true
