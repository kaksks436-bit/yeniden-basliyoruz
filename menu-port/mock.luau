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

---------------------------------------------------------------- cooperative scheduler
-- Real Roblox yields on task.wait / Heartbeat:Wait; running spawned bodies inline
-- would spin forever in their render loops. Queue them and step with a budget.
local queue = {}
local clock = 0
local TICK = 0.01

local function yieldable()
	return coroutine.isyieldable()
end

local function schedule(fn, delaySeconds, args)
	if type(fn) ~= "function" then return nil end
	local co = coroutine.create(fn)
	table.insert(queue, { co = co, due = delaySeconds and (clock + delaySeconds) or clock, args = args or {} })
	return co
end

local function sleep(seconds)
	if coroutine.isyieldable() then
		coroutine.yield(seconds or 0)
	end
	return seconds or 0
end

task = {
	wait = sleep,
	spawn = function(fn, ...) return schedule(fn, nil, { ... }) end,
	defer = function(fn, ...) return schedule(fn, nil, { ... }) end,
	delay = function(seconds, fn, ...) return schedule(fn, seconds or 0, { ... }) end,
}

local function mockRun(budget)
	local steps = 0
	local limit = budget or 2000
	while #queue > 0 and steps < limit do
		steps = steps + 1
		-- one pass == one frame: the clock always moves, otherwise threads that
		-- re-queue with due == clock would starve every task.delay forever
		clock = clock + TICK
		local ready = {}
		for index = #queue, 1, -1 do
			local entry = queue[index]
			if entry.due <= clock then
				table.remove(queue, index)
				entry.args = entry.resumed and {} or (entry.args or {})
				entry.resumed = true
				table.insert(ready, entry)
			end
		end
		if #ready == 0 then
			local soonest = nil
			for _, entry in ipairs(queue) do
				if soonest == nil or entry.due < soonest then soonest = entry.due end
			end
			if soonest ~= nil and soonest > clock then clock = soonest end
		else
			for _, entry in ipairs(ready) do
				local ok, yielded = coroutine.resume(entry.co, unpack(entry.args))
				if not ok then
					local trace = yielded
					if debug and debug.traceback then
						trace = tostring(yielded) .. " << " .. tostring(debug.traceback(entry.co, 0)):gsub("\n", " | ")
					end
					table.insert(warnings, "[mock] thread: " .. trace)
				elseif coroutine.status(entry.co) == "suspended" then
					-- it slept: put it back with the requested wake time
					table.insert(queue, {
						co = entry.co, args = {}, due = clock + (tonumber(yielded) or 0), resumed = true,
					})
				end
			end
		end
	end
	return steps, #queue
end

warnings = {}
function warn(message, ...)
	table.insert(warnings, tostring(message))
end
MockWarnings = warnings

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
local udimMeta = {}
function udimMeta.__add(a, b) return UDim.new(a.Scale + b.Scale, a.Offset + b.Offset) end
function udimMeta.__sub(a, b) return UDim.new(a.Scale - b.Scale, a.Offset - b.Offset) end
function udimMeta.__mul(a, b)
	if type(b) == "number" then return UDim.new(a.Scale * b, a.Offset * b) end
	return UDim.new(a.Scale * b.Scale, a.Offset * b.Scale)
end
function udimMeta.__eq(a, b) return a.Scale == b.Scale and a.Offset == b.Offset end
function udimMeta.__tostring(a) return "UDim.new(" .. tostring(a.Scale) .. ", " .. tostring(a.Offset) .. ")" end

function UDim.new(scale, offset)
	return setmetatable({ __rbxtype = "UDim", Scale = scale or 0, Offset = offset or 0 }, udimMeta)
end
local UDim2
local udim2Meta = {}
function udim2Meta.__index(self, key)
	if key == "Width" or key == "Height" then return nil end
	return nil
end
function udim2Meta.__add(a, b) return UDim2.new(a.X.Scale + b.X.Scale, a.X.Offset + b.X.Offset, a.Y.Scale + b.Y.Scale, a.Y.Offset + b.Y.Offset) end
function udim2Meta.__sub(a, b) return UDim2.new(a.X.Scale - b.X.Scale, a.X.Offset - b.X.Offset, a.Y.Scale - b.Y.Scale, a.Y.Offset - b.Y.Offset) end
function udim2Meta.__mul(a, b)
	if type(b) == "number" then return UDim2.new(a.X.Scale * b, a.X.Offset * b, a.Y.Scale * b, a.Y.Offset * b) end
	return UDim2.new(a.X.Scale * b.X.Scale, a.X.Offset * b.X.Scale, a.Y.Scale * b.Y.Scale, a.Y.Offset * b.Y.Scale)
end
function udim2Meta.__eq(a, b) return a.X.Scale == b.X.Scale and a.X.Offset == b.X.Offset and a.Y.Scale == b.Y.Scale and a.Y.Offset == b.Y.Offset end
function udim2Meta.__tostring(a) return "UDim2.new(" .. tostring(a.X.Scale) .. ", " .. tostring(a.X.Offset) .. ", " .. tostring(a.Y.Scale) .. ", " .. tostring(a.Y.Offset) .. ")" end

UDim2 = {}
function UDim2.new(a, b, c, d)
	local value = setmetatable({ __rbxtype = "UDim2" }, udim2Meta)
	value.X = UDim.new(a, b)
	value.Y = UDim.new(c, d)
	return value
end
function UDim2.fromScale(x, y) return UDim2.new(x, 0, y or 0, 0) end
function UDim2.fromOffset(x, y) return UDim2.new(0, x or 0, 0, y or 0) end

local Vector2, Vector3
local vector2Meta = {}
function vector2Meta.__index(self, key)
	if key == "Magnitude" or key == "Magic" then
		return math.sqrt((self.X or 0) ^ 2 + (self.Y or 0) ^ 2)
	end
	if key == "Unit" then return Vector3.new(0, 0, 0) end
	return nil
end
function vector2Meta.__add(a, b) return Vector2.new((a.X or 0) + (b.X or 0), (a.Y or 0) + (b.Y or 0)) end
function vector2Meta.__sub(a, b) return Vector2.new((a.X or 0) - (b.X or 0), (a.Y or 0) - (b.Y or 0)) end
function vector2Meta.__mul(a, b)
	if type(b) == "number" then return Vector2.new((a.X or 0) * b, (a.Y or 0) * b) end
	return Vector2.new((a.X or 0) * (b.X or 0), (a.Y or 0) * (b.Y or 0))
end
function vector2Meta.__div(a, b) return Vector2.new((a.X or 0) / b, (a.Y or 0) / b) end
function vector2Meta.__unm(a) return Vector2.new(-(a.X or 0), -(a.Y or 0)) end
function vector2Meta.__eq(a, b) return a.X == b.X and a.Y == b.Y end
function vector2Meta.__tostring(a) return "Vector2.new(" .. tostring(a.X) .. ", " .. tostring(a.Y) .. ")" end

Vector2 = {}
function Vector2.new(x, y)
	return setmetatable({ __rbxtype = "Vector2", X = x or 0, Y = y or 0 }, vector2Meta)
end
Vector2.zero = Vector2.new(0, 0)
local vectorMeta = {}
function vectorMeta.__index(self, key)
	if key == "Magnitude" then
		return math.sqrt((self.X or 0) ^ 2 + (self.Y or 0) ^ 2 + (self.Z or 0) ^ 2)
	end
	if key == "Unit" then
		local mag = math.sqrt((self.X or 0) ^ 2 + (self.Y or 0) ^ 2 + (self.Z or 0) ^ 2)
		if mag == 0 then return Vector3.new(0, 0, 0) end
		return Vector3.new(self.X / mag, self.Y / mag, self.Z / mag)
	end
	if key == "Dot" then return function(a, b) return (a.X or 0) * (b.X or 0) + (a.Y or 0) * (b.Y or 0) + (a.Z or 0) * (b.Z or 0) end end
	if key == "Cross" then return function(a, b) return Vector3.new((a.Y or 0) * (b.Z or 0) - (a.Z or 0) * (b.Y or 0), (a.Z or 0) * (b.X or 0) - (a.X or 0) * (b.Z or 0), (a.X or 0) * (b.Y or 0) - (a.Y or 0) * (b.X or 0)) end end
	if key == "Lerp" then return function(a, b, t) return Vector3.new((a.X or 0) + ((b.X or 0) - (a.X or 0)) * (t or 0), (a.Y or 0) + ((b.Y or 0) - (a.Y or 0)) * (t or 0), (a.Z or 0) + ((b.Z or 0) - (a.Z or 0)) * (t or 0)) end end
	if key == "ToWorldSpace" then return function(a) return a.X, a.Y, a.Z end end
	return nil
end
function vectorMeta.__add(a, b) return Vector3.new((a.X or 0) + (b.X or 0), (a.Y or 0) + (b.Y or 0), (a.Z or 0) + (b.Z or 0)) end
function vectorMeta.__sub(a, b) return Vector3.new((a.X or 0) - (b.X or 0), (a.Y or 0) - (b.Y or 0), (a.Z or 0) - (b.Z or 0)) end
function vectorMeta.__mul(a, b)
	if type(b) == "number" then return Vector3.new((a.X or 0) * b, (a.Y or 0) * b, (a.Z or 0) * b) end
	return Vector3.new((a.X or 0) * (b.X or 0), (a.Y or 0) * (b.Y or 0), (a.Z or 0) * (b.Z or 0))
end
function vectorMeta.__div(a, b)
	if type(b) == "number" then return Vector3.new((a.X or 0) / b, (a.Y or 0) / b, (a.Z or 0) / b) end
	return Vector3.new((a.X or 0) / (b.X or 1), (a.Y or 0) / (b.Y or 1), (a.Z or 0) / (b.Z or 1))
end
function vectorMeta.__unm(a) return Vector3.new(-(a.X or 0), -(a.Y or 0), -(a.Z or 0)) end
function vectorMeta.__eq(a, b) return a.X == b.X and a.Y == b.Y and a.Z == b.Z end
function vectorMeta.__tostring(a) return "Vector3.new(" .. tostring(a.X) .. ", " .. tostring(a.Y) .. ", " .. tostring(a.Z) .. ")" end

Vector3 = {}
function Vector3.new(x, y, z)
	return setmetatable({ __rbxtype = "Vector3", X = x or 0, Y = y or 0, Z = z or 0 }, vectorMeta)
end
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

-- Real Roblox RAISES ("X is not a valid member of \"Enum.Y\"") when an enum is
-- indexed with an unknown name, and GetEnumItems() reports the true member list.
-- Modelling that here is what lets the harness catch dynamic-enum-index bugs at all.
local declaredEnumMembers = {
	Font = {
		"Legacy", "Arial", "ArialBold", "SourceSans", "SourceSansBold", "SourceSansLight",
		"SourceSansItalic", "Bodoni", "Garamond", "Cartoon", "Code", "Highway",
		"SciFi", "Arcade", "Fantasy", "Antique", "SourceSansSemibold", "Gotham",
		"GothamMedium", "GothamBold", "GothamBlack", "AmaticSC", "Bangers", "Creepster",
		"DenkOne", "Fondamento", "FredokaOne", "GrenzeGotisch", "IndieFlower", "JosefinSans",
		"Jura", "Kalam", "LuckiestGuy", "Merriweather", "Michroma", "Nunito",
		"Oswald", "PatrickHand", "PermanentMarker", "Roboto", "RobotoCondensed", "RobotoMono",
		"Sarpanch", "SpecialElite", "TitilliumWeb", "Ubuntu", "BuilderSans", "BuilderSansMedium",
		"BuilderSansBold", "BuilderSansExtraBold", "Arimo", "ArimoBold", "Unknown",
	},
	KeyCode = (function()
		local out = { "Unknown", "Backspace", "Tab", "Clear", "Return", "Pause", "Escape",
			"Space", "Quote", "LeftParen", "RightParen", "Comma", "Period", "Slash", "Semicolon",
			"Colon", "Equals", "LeftBracket", "Backslash", "RightBracket", "Comma", "Tilde",
			"Insert", "Delete", "Home", "End", "PageUp", "PageDown", "NumLock", "NumSeparator",
			"ScrollLock", "RightShift", "LeftShift", "RightControl", "LeftControl", "RightAlt",
			"LeftAlt", "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
			"MouseButton1", "MouseButton2", "MouseButton3", "MouseButton4", "MouseButton5",
			"WheelUp", "WheelDown", "WheelLeft", "WheelRight", "Up", "Down", "Left", "Right" }
		for code = string.byte("A"), string.byte("Z") do table.insert(out, string.char(code)) end
		for _, digit in ipairs({ "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven",
			"Eight", "Nine" }) do table.insert(out, digit) end
		return out
	end)(),
}

-- only these enums reject unknown names
local strictEnumMembers = { Font = true }
local declaredMembers = {}
for enumName, list in pairs(declaredEnumMembers) do
	local set = {}
	for _, member in ipairs(list) do set[member] = true end
	declaredMembers[enumName] = set
end

Enum = setmetatable({}, {
	__index = function(_, name)
		if enumTypes[name] then return enumTypes[name] end
		local members = declaredMembers[name]
		local strict = strictEnumMembers[name] == true
		-- no raw Name field: Roblox's EnumType sends every string index through its
		-- member lookup, so a raw field here would hide the raise from __index
		local enumType = setmetatable({ __rbxtype = "Enum" }, {
			__index = function(self, key)
				if key == "GetEnumItems" then
					return function()
						local out = {}
						if members then
							for _, member in ipairs(declaredEnumMembers[name]) do
								table.insert(out, makeEnumItem(name, member))
							end
							return out
						end
						for id, item in pairs(enumItems) do
							if id:sub(1, #name + 1) == name .. "." then table.insert(out, item) end
						end
						if #out == 0 then table.insert(out, makeEnumItem(name, "Default")) end
						return out
					end
				end
				-- An EnumType is NOT an EnumItem: it has no Name/Value/EnumType
				-- property, and Roblox resolves such an index as a member lookup, so
				-- `Enum.Font.Name` raises.  The port once built cache keys out of
				-- `enumType.Name` and crashed every CreateWindow in a real client while
				-- this mock happily returned the enum name.
				if key == "Name" or key == "Value" or key == "EnumType" then
					error(([[%s is not a valid member of "Enum.%s"]]):format(key, name), 2)
				end
				if type(key) == "string" then
					if strict and not members[key] then
						error(([[%s is not a valid member of "Enum.%s"]]):format(key, name), 2)
					end
					return makeEnumItem(name, key)
				end
				return nil
			end,
			__tostring = function() return "Enum." .. name end,
		})
		enumTypes[name] = enumType
		return enumType
	end,
})

-- Font values carry the asset family path ("rbxasset://fonts/families/GothamSSm.json"),
-- which is exactly the thing that broke the port's theme pipeline in a real client
local fontFamilyFiles = {
	Gotham = "GothamSSm",
	GothamBlack = "GothamSSm",
	Montserrat = "Montserrat",
	MontserratMedium = "MontserratMedium",
	GothamMedium = "GothamMedium",
	GothamBold = "GothamBold",
	GothamBlack = "GothamSSm",
	SourceSans = "SourceSans",
	SourceSansBold = "SourceSansBold",
	SourceSansSemibold = "SourceSansSemibold",
	SourceSansItalic = "SourceSansItalic",
	BuilderSans = "BuilderSans",
	BuilderSansBold = "BuilderSansBold",
	Legacy = "Legacy",
	Arial = "Arial",
	ArialBold = "ArialBold",
	FredokaOne = "FredokaOne",
	Logofont = "Logofont",
	MartianMono = "MartianMono",
	Scibe = "Scibe",
	Zoneol = "Zoneol",
}

function Font.fromEnum(value)
	local faceName = tostring((value and value.Name) or "Gotham")
	local file = fontFamilyFiles[faceName] or faceName
	return setmetatable({
		__rbxtype = "Font", Family = "rbxasset://fonts/families/" .. file .. ".json",
		Weight = 0, Style = "Normal", Name = faceName,
	}, { __tostring = function(self) return self.Name end })
end

function Font.new(family, weight, style)
	return setmetatable({
		__rbxtype = "Font", Family = tostring(family or "rbxasset://fonts/families/GothamSSm.json"),
		Weight = weight or 0, Style = style or "Normal",
	}, { __tostring = function(self) return tostring(self.Family) end })
end
function Font.new(family, style, weight)
	return { __rbxtype = "Font", Family = tostring(family or "Gotham"), Style = tostring(style or "Normal"), Weight = weight or 0 }
end

local mockCFrame
local cframeMeta = {}
cframeMeta.__index = function(self, key)
	if key == "Position" then return Vector3.new(self.x or 0, self.y or 0, self.z or 0) end
	if key == "LookVector" then return Vector3.new(-1, 0, 0) end
	if key == "RightVector" then return Vector3.new(0, 0, 1) end
	if key == "UpVector" then return Vector3.new(0, 1, 0) end
	if key == "Rotation" then return mockCFrame(0, 0, 0) end
	if key == "X" then return self.x or 0 end
	if key == "Y" then return self.y or 0 end
	if key == "Z" then return self.z or 0 end
	if key == "Inverse" then
		return function(other) return mockCFrame(-(other.x or 0), -(other.y or 0), -(other.z or 0)) end
	end
	if key == "ToWorldSpace" or key == "PointToWorldSpace" or key == "VectorToWorldSpace" then
		return function(other, value) return value end
	end
	if key == "ToObjectSpace" or key == "PointToObjectSpace" or key == "VectorToObjectSpace" then
		return function(other, value) return value end
	end
	if key == "Lerp" then
		return function(other, goal, alpha) return goal end
	end
	if key == "GetOrientation" then
		return function() return 0, 0, 0 end
	end
	if key == "Orbit" or key == "Pivot" then
		return function() return mockCFrame() end
	end
	return nil
end
cframeMeta.__mul = function(a, b)
	if typeof(b) == "Vector3" then
		return Vector3.new((a.x or 0) + (b.X or 0), (a.y or 0) + (b.Y or 0), (a.z or 0) + (b.Z or 0))
	end
	return mockCFrame((a.x or 0) + (b.x or 0), (a.y or 0) + (b.y or 0), (a.z or 0) + (b.z or 0))
end
cframeMeta.__add = cframeMeta.__mul
cframeMeta.__tostring = function(self) return "CFrame.new(" .. tostring(self.x) .. ", " .. tostring(self.y) .. ", " .. tostring(self.z) .. ")" end

function mockCFrame(x, y, z)
	return setmetatable({ __rbxtype = "CFrame", x = x or 0, y = y or 0, z = z or 0 }, cframeMeta)
end

local CFrame = {}
function CFrame.new(...) local a = { ... } return mockCFrame(a[1], a[2], a[3]) end
function CFrame.lookAt(at, look, up) return mockCFrame(0, 3, 0) end
CFrame.identity = mockCFrame()
CFrame.Angles = function() return mockCFrame() end


------------------------------------------------------------------ more rbx types
PhysicalProperties = {}
function PhysicalProperties.new(density, friction, elasticity, frictionWeight, elasticityWeight)
	return { __rbxtype = "PhysicalProperties", Density = density or 1, CustomPhysics = true }
end

NumberRange = {}
function NumberRange.new(min, max) return { __rbxtype = "NumberRange", Min = min or 0, Max = max or min or 0 } end

Ray = {}
function Ray.new(origin, direction, length)
	return { __rbxtype = "Ray", Origin = origin or Vector3.new(), Direction = direction or Vector3.new(0, -1, 0), Length = length or 1 }
end

Faces = {}
function Faces.new(value) return { __rbxtype = "Faces", Value = value or 0 } end
Axes = {}
function Axes.new(value) return { __rbxtype = "Axes", Value = value or 0 } end

BrickColor = {}
local brickCache = {}
function BrickColor.new(name)
	local key = tostring(name)
	if brickCache[key] then return brickCache[key] end
	local value = setmetatable({
		__rbxtype = "BrickColor", Name = key, Number = 1,
		Color = Color3.fromRGB(163, 162, 165),
	}, { __index = function(self, key2)
		if key2 == "r" then return function(self2) return self2.Color.r end end
		if key2 == "g" then return function(self2) return self2.Color.g end end
		if key2 == "b" then return function(self2) return self2.Color.b end end
		return nil
	end })
	brickCache[key] = value
	return value
end
function BrickColor.random() return BrickColor.new("Medium stone grey") end
for _, name in ipairs({ "White", "Black", "Red", "Blue", "Green", "NewYellol", "ReallyBlack", "ReallyWhite",
	"Dark stone grey", "Medium stone grey", "Liger orange", "Crimson", "Maroon", "Navy", "Bright blue",
	"Bright green", "Bright red", "Bright yellow", "Earth orange", "Hot pink", "Lilac", "Mint", "Pastel blue" }) do
	BrickColor[name] = BrickColor.new(name)
end

RaycastParams = {}
function RaycastParams.new()
	return setmetatable({ __rbxtype = "RaycastParams", FilterType = Enum.RaycastFilterType.Exclude,
		FilterDescendantsInstances = {}, IgnoreWater = false, RaycastDirection = nil }, { __index = function() return nil end })
end
OverlapParams = {}
function OverlapParams.new()
	return setmetatable({ __rbxtype = "OverlapParams", FilterType = Enum.RaycastFilterType.Exclude,
		FilterDescendantsInstances = {}, BruteForceAllSlow = false }, { __index = function() return nil end })
end
Drawing = {}
function Drawing.new(kind)
	local item = { __rbxtype = "Drawing", Kind = kind, Visible = true, Remove = function(self) self.Visible = false end }
	return setmetatable(item, { __index = function(self, key)
		if item[key] ~= nil then return item[key] end
		return nil
	end, __newindex = function(self, key, value) item[key] = value end })
end

PathWaypoint = {}
function PathWaypoint.new(position, state)
	return { __rbxtype = "PathWaypoint", Position = position or Vector3.new(), Action = state or Enum.HumanoidStateType.Running }
end

local HumanoidDescription = {}
function HumanoidDescription.new() return setmetatable({ __rbxtype = "HumanoidDescription" }, { __index = function() return nil end }) end

function workspace_setfallback() end

--------------------------------------------------------------------- instances

local childrenOf = {}
local created = {}
local propertyDefaults = {
	CanCollide = function() return true end,
	CanQuery = function() return true end,
	CanTouch = function() return true end,
	Anchored = function() return false end,
-- a weld that was never pointed at anything has no other side: Roblox answers nil here, and a
-- wildcard node in its place makes "something is in the grab slot" undetectable from outside
Part0 = function() return nil end,
Part1 = function() return nil end,
	Massless = function() return false end,
	-- a part the client only renders, never a gameplay property: it hides a body on one screen and
	-- on that screen only, so nothing in the port writes it
	LocalTransparencyModifier = function() return 0 end,
	-- where a part that falls out of the world is deleted; the script's own void features move it
	-- around, and its Disable Void toggle (default on) sets it to a number that is not one
	FallenPartsDestroyHeight = function() return -500 end,
	-- the joystick readout a humanoid publishes; the control-character loop steers with it
	MoveDirection = function() return Vector3.new(0, 0, 0) end,
	JumpHeight = function() return 7.2 end,
	WalkSpeed = function() return 16 end,
	AutoRotate = function() return true end,
	Sit = function() return false end,
	Archivable = function() return true end,
	Transparency = function() return 1 end,
	AbsolutePosition = function() return Vector2.new(0, 0) end,
	AbsoluteSize = function() return Vector2.new(220, 220) end,
	AbsoluteContentSize = function() return Vector2.new(220, 260) end,
	Text = function() return "" end,
	Position = function() return UDim2.new(0, 0, 0, 0) end,
	Size = function() return UDim2.new(0, 0, 0, 0) end,
	AnchorPoint = function() return Vector2.new(0, 0) end,
	LayoutOrder = function() return 1 end,
	ViewportSize = function() return Vector2.new(1280, 720) end,
	CFrame = function() return mockCFrame() end,
	Velocity = function() return Vector3.new(0, 0, 0) end,
	Rot_velocity = function() return Vector3.new(0, 0, 0) end,
	FieldOfView = function() return 70 end,
	Character = function() return nil end,
	CanvasPosition = function() return Vector2.new(0, 0) end,
	CanvasSize = function() return UDim2.new(0, 0, 0, 0) end,
	ZIndex = function() return 1 end,
	-- every GuiObject really starts at AutomaticSize.None; without this the harness
	-- cannot tell an explicit size from an auto-sized one (toast blow-up bug)
	AutomaticSize = function() return Enum.AutomaticSize.None end,
	TextTruncate = function() return Enum.TextTruncate.None end,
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
		Wait = function(self) return sleep(nil) end,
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
methods.QueryDescendants = function(self, class)
	local out = {}
	for _, item in ipairs(methods.GetDescendants(self)) do
		if methods.IsA(item, class) then table.insert(out, item) end
	end
	return out
end
methods.FilterDescendants = methods.QueryDescendants
methods.FindFirstChild = function(self, name)
	for _, child in ipairs(childrenOf[self] or {}) do
		if child.Name == name then return child end
	end
	return nil
end
-- Humanoid:Move is how the control-character render loop walks the body it rides.  Nothing here
-- simulates, so the call only has to exist and record where it was pointed.
methods.Move = function(self, direction, relative)
	self.LastMove = direction
	self.MoveWasRelative = relative and true or false
	return true
end
-- Every request to change a humanoid's state is recorded, including the ones the game refuses:
-- a driver needs to tell "the ride never tried" apart from "the ride tried and was told no".
MockStateAsks = setmetatable({}, { __mode = "k" })
-- which states this humanoid was told to refuse outright.  SetStateEnabled is how a script takes
-- a state away from a body -- the only answer that stops a humanoid the engine keeps seating --
-- so a driver has to see both the taking and the giving back.
MockStateDisabled = setmetatable({}, { __mode = "k" })
methods.SetStateEnabled = function(self, state, enabled)
	local refused = MockStateDisabled[self]
	if refused == nil then
		refused = setmetatable({}, { __mode = "k" })
		MockStateDisabled[self] = refused
	end
	refused[state] = not (enabled and true or false)
	if refused[state] and self.State == state then
		-- the engine does not leave a body in a state that has just been taken away
		self.State = Enum.HumanoidStateType.Running
	end
	return true
end
methods.GetStateEnabled = function(self, state)
	local refused = MockStateDisabled[self]
	if refused == nil then return true end
	return refused[state] ~= true
end
methods.ChangeState = function(self, state)
	local asked = MockStateAsks[self] or { total = 0, last = nil }
	asked.total = asked.total + 1
	asked.last = state
	MockStateAsks[self] = asked
	-- a body the game is holding down: the client may ask for Running, and the ask is refused,
	-- which is what a server-owned ragdoll looks like from here
	if MockRagdollKeeper ~= nil and MockRagdollKeeper[self]
		and self.State == Enum.HumanoidStateType.Physics then
		return false
	end
	local refused = MockStateDisabled[self]
	if refused ~= nil and refused[state] == true then
		return false
	end
	self.State = state
	return true
end
-- was this humanoid told to refuse this state?  nil = never touched, false = free, true = refused
function MockStateRefused(instance, state)
	if instance == nil or state == nil then return nil end
	local refused = MockStateDisabled[instance]
	if refused == nil then return false end
	return refused[state] == true
end

function MockStateAsk(instance)
	local asked = instance ~= nil and MockStateAsks[instance] or nil
	if asked == nil then return 0, nil end
	return asked.total, asked.last
end
-- Humanoid:GetState() is how a driver (and the ride's own ragdoll check) reads back what
-- ChangeState put there; a humanoid that was never moved has no state of its own.
methods.GetState = function(self)
	return self.State
end
methods.ViewportPointToRay = function(self, x, y)
	return { Origin = Vector3.new(0, 6, 0), Direction = Vector3.new(0, -1, 0) }
end
methods.FindFirstChildWhichIsA = function(self, class)
	for _, child in ipairs(childrenOf[self] or {}) do
		if methods.IsA(child, class) then return child end
	end
	return nil
end
methods.FindFirstAncestorOfClass = function(self, class)
	local item = self.Parent
	while item do
		if item.__class == class then return item end
		item = item.Parent
	end
	return nil
end
methods.FindFirstAncestorWhichIsA = function(self, class)
	local item = self.Parent
	while item do
		if methods.IsA(item, class) then return item end
		item = item.Parent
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
	if class == "BasePart" then
		for _, candidate in ipairs({ "Part", "SpawnLocation", "MeshPart", "UnionOperation", "TrussPart",
			"WedgePart", "Node", "FlagStand", "SkateboardPlatform", "Airship", "Seat", "VehicleSeat" }) do
			if self.__class == candidate then return true end
		end
		return false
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
-- RemoteEvents answer the client-side call with a counted no-op, both per instance and by name.
-- The script resolves its grab remotes once when it starts and fires SetNetworkOwner on every
-- frame that it holds a part, so this is how a driver can see an infinite hold from outside.
MockRemoteCalls = setmetatable({}, { __mode = "k" })
MockRemoteNames = {}
MockRemoteArgs = {}
-- which instance each fire was aimed at: the game fires SetNetworkOwner for every grab in the
-- place, so counting the remote alone cannot tell our ride's line from somebody else's hold
MockRemoteTargets = setmetatable({}, { __mode = "k" })
methods.FireServer = function(self, ...)
	MockRemoteCalls[self] = (MockRemoteCalls[self] or 0) + 1
	local label = tostring(self.Name)
	MockRemoteNames[label] = (MockRemoteNames[label] or 0) + 1
	local args = { ... }
	MockRemoteArgs[label] = args
	local aimed = args[1]
	if aimed ~= nil then
		local byTarget = MockRemoteTargets[self]
		if byTarget == nil then
			byTarget = setmetatable({}, { __mode = "k" })
			MockRemoteTargets[self] = byTarget
		end
		byTarget[aimed] = (byTarget[aimed] or 0) + 1
	end
	-- what the server does with those two calls: taking ownership of a part welds it into the one
	-- grab slot, and handing it back welds it out again -- which is the whole reason holding an
	-- object and holding a ridden player are the same decision
	if MockGrabSlot ~= nil and MockGrabSlot.Weld ~= nil and aimed ~= nil then
		if label == "SetNetworkOwner" then
			MockGrabSlot.Weld.Part1 = aimed
		elseif label == "DestroyGrabLine" and MockGrabSlot.Weld.Part1 == aimed then
			MockGrabSlot.Weld.Part1 = nil
		end
	end
	return nil
end
-- how many times a named remote was fired, and the arguments of the last call
function MockRemoteLast(name)
	return MockRemoteNames[name] or 0, MockRemoteArgs[name]
end
function MockRemoteHits(instance)
	if instance == nil then return -1 end
	return MockRemoteCalls[instance] or 0
end

-- how many times the game's grab remote with this name was fired at this one instance: the ride
-- takes the body with SetNetworkOwner and hands it back with DestroyGrabLine, and both are fired
-- for every other grab in the place, so "our body, our remote" is the only reading that tells a
-- yield from a re-claim
function MockFiresOn(instance, name)
	if instance == nil then return -1 end
	local remote = MockGrabRemotes and MockGrabRemotes[name]
	if remote == nil then return -1 end
	local byTarget = MockRemoteTargets[remote]
	if byTarget == nil then return 0 end
	return byTarget[instance] or 0
end

methods.AddToTag = function() end
methods.HasTag = function() return false end
methods.GetFullName = function(self) return self.Name end
methods.Play = function(self) self.IsPlaying = true end
methods.Pause = function(self) self.IsPlaying = false end
methods.Stop = function(self) self.IsPlaying = false end
methods.SetPrimaryPart = function() end
methods.PivotTo = function() end
methods.TweenTo = function() end
methods.IsFocused = function(self) return false end
methods.GetAttribute = function() return nil end
methods.SetAttribute = function() end


-- Boot-mode catch-all: an unknown Capitalised key is treated as a world child, so
-- the script can walk a game tree the harness never modelled. The returned node is
-- an Instance *and* callable, so obj:Method() and obj.Child.Position both work.
-- Only enabled by MOCK_AUTO_STUB, so the strict drivers still fail loudly.
local wildcard
local function looksLikeName(key)
	return type(key) == "string" and #key > 1 and key:sub(1, 1) == string.upper(key:sub(1, 1))
end

local function wildcardNode(name)
	local base = Instance.new("Folder")
	base.Name = tostring(name)
	local meta = {
		__index = function(self, key)
			local value = instanceMeta.__index(self, key)
			if value ~= nil then return value end
			if looksLikeName(key) then return wildcard(key) end
			return function() return nil end
		end,
		__newindex = function(self, key, value) instanceMeta.__newindex(self, key, value) end,
		__call = function(self, ...) return nil end,
		__tostring = function(self) return tostring(name) end,
		__eq = function(a, b) return a == b end,
		-- the script treats missing game data as numbers/strings in places, so a
		-- wildcard has to survive arithmetic, concatenation and comparison too
		__mul = function(a, b) if type(b) == "number" then return b * 0.5 end return 0.5 end,
		__div = function(a, b) if type(b) == "number" and b ~= 0 then return 0.5 / b end return 0.5 end,
		__add = function(a, b) if type(b) == "number" then return 0.5 + b end return 0.5 end,
		__sub = function(a, b) if type(b) == "number" then return 0.5 - b end return 0.5 end,
		__mod = function() return 0 end,
		__pow = function() return 1 end,
		__unm = function() return -0.5 end,
		__concat = function(a, b) if type(b) == "string" then return b end return tostring(name) end,
		__len = function() return 0 end,
		__lt = function() return false end,
		__le = function() return false end,
	}
	return setmetatable(base, meta)
end

function wildcard(name)
	return wildcardNode(name)
end

local guiClasses = {
	Frame = true, ScrollingFrame = true, ViewportFrame = true, TextLabel = true, TextButton = true,
	TextBox = true, ImageLabel = true, ImageButton = true, ScreenGui = true, BillboardGui = true,
	SurfaceGui = true, CanvasGroup = true,
}


-- MOCK_AUTO_STUB lets the boot driver get past plain Roblox API that this harness
-- has not modelled (CFrame maths, humanoids, raycasts...). Library objects are
-- plain tables, so a missing facade method still errors loudly -- which is the
-- whole point of the boot run.
local function autoStub(key)
	local name = tostring(key)
	if name:sub(1, 3) == "Get" or name:sub(1, 4) == "Find" or name:sub(1, 5) == "Query" or name:sub(1, 4) == "Rayc" then
		return function() return {} end
	end
	if name:sub(1, 2) == "Is" or name:sub(1, 3) == "Has" then
		return function() return false end
	end
	return function() return nil end
end

-- per-instance property-change signals that have been asked for
local firingProp = setmetatable({}, { __mode = "k" })


-- Roblox refuses both reads and writes of a member an Instance does not have. The harness
-- used to answer every unknown key with nil, which hides exactly the crash the real client
-- shows ("SearchCaption is not a valid member of TextButton"), so when the global
-- MockMemberAudit is a table the harness records the first touches per class+key.
local realMembers = {
	-- Instance
	Name = true, Parent = true, Archivable = true, ClassName = true, DataCost = true,
	-- GuiBase2d / LayerCollector
	Position = true, Rotation = true, Size = true, Visible = true, ZIndex = true,
	Active = true, ClipsDescendants = true, SelectionImageColor = true, Style = true,
	IgnoreGuiInset = true, DisplayOrder = true, ResetOnSpawn = true, AutoLocalize = true,
	ScreenInsets = true, TopbarInsetAlignment = true, TopbarInsetConfiguration = true,
	-- GuiObject
	AnchorPoint = true, LayoutOrder = true, AutoButtonColor = true, Modal = true,
	Selectable = true, SizeConstraint = true, InputBegan = true, InputChanged = true,
	-- GuiLabelBase / TextLabel / TextButton / TextBox
	Text = true, TextColor3 = true, TextTransparency = true, TextXAlignment = true,
	TextYAlignment = true, TextScaled = true, TextSize = true, TextWrapped = true,
	TextTruncate = true, TextStrokeColor3 = true, TextStrokeTransparency = true,
	TextBounds = true, PlaceholderText = true, PlaceholderColor3 = true,
	ClearTextOnFocus = true, MultiLine = true, Security = true, HyperlinkEnabled = true,
	RichText = true, LocalizedText = true,
	-- GuiBase3d / ImageLabel / ImageButton / ViewportFrame
	Image = true, ImageColor3 = true, ImageTransparency = true, ImageRectOffset = true,
	ImageRectSize = true, ImageStretched = true, ScaleType = true, ImageOffset = true,
	ImageFilled = true,
	-- Frame / CanvasGroup
	BackgroundColor3 = true, BackgroundTransparency = true, BorderMode = true,
	BorderSizePixel = true, CanvasPosition = true, ScrollDirection = true,
	ScrollBehaviorHorizontal = true, ScrollBehaviorVertical = true,
	AutomaticSize = true, AutomaticSizeDirection = true, ContentRadius = true,
	-- GUI objects used by the shell
	AlwaysOnTop = true,
	-- the rest of the real members the shell writes
	Font = true, FontFace = true, TextEditable = true, PlaceholderColor3 = true,
	ZIndexBehavior = true, ZIndexSortingScheme = true, GroupTransparency = true,
	ApplyStrokeMode = true, Thickness = true, StrokeColor = true, StrokeTransparency = true,
	PaddingTop = true, PaddingBottom = true, PaddingLeft = true, PaddingRight = true,
	FillDirection = true, AspectRatio = true, LineJoinMode = true, LineThickness = true,
	MaxSize = true, MinSize = true, CellPadding = true, CellPosition = true,
	Spannable = true, AbsoluteSize = true, AbsolutePosition = true, Localize = true,
	AutoLocalize = true, TextRatio = true, ResponsiveText = true, CanScroll = true,
}
local realConstraints = {
	Padding = true, FillDirection = true, SortOrder = true, HorizontalAlignment = true,
	VerticalAlignment = true, AspectRatio = true, MinSize = true, MaxSize = true,
	CornerRadius = true, Color = true, Transparency = true, Diagonal = true,
	Rotation = true, Offset = true, Gap = true, CellPadding = true,
	Columns = true, Rows = true, HorizontalCellAlignment = true, VerticalCellAlignment = true,
}
for _, name in ipairs({ "UIListLayout", "UICornerRadius", "UIGradient", "UIStroke",
	"UISizeConstraint", "UIAspectRatioConstraint", "UIPadding" }) do realMembers[name] = nil end
for key in pairs(realConstraints) do realMembers[key] = true end
local guiTags = {
	Instance = true, Folder = true,BindableEvent = true,BindableFunction = true,
	ScreenGui = true, Frame = true, CanvasGroup = true, TextLabel = true, TextButton = true,
	TextBox = true, ImageLabel = true, ImageButton = true, ViewportFrame = true,
	UIListLayout = true, UIGridLayout = true, UICornerRadius = true, UIGradient = true,
	UIStroke = true, UISizeConstraint = true, UIAspectRatioConstraint = true,
	UIPadding = true, UITextSizeConstraint = true, BillboardGui = true, SurfaceGui = true,
}
local modelledClasses = {
	BasePart = true, Part = true, MeshPart = true, Model = true, Humanoid = true,
	CharacterModel = true, Player = true, Players = true, Workspace = true,
	RunService = true, TweenService = true, UserInputService = true, GuiService = true,
	HttpService = true, TextService = true, SoundService = true, Sound = true,
	Decal = true, Texture = true, Animation = true, AnimationTrack = true,
	RemoteEvent = true, RemoteFunction = true, BindingEvent = true,
	Vector3 = true, Vector2 = true, CFrame = true, Color3 = true, UDim2 = true,
	RaycastResult = true, RenderingTest = true,
}

local function unknownMember(instance, key)
	if type(key) ~= "string" then return false end
	if string.sub(key, 1, 2) == "__" then return false end
	if realMembers[key] then return false end
	if methods[key] ~= nil then return false end
	if propertyDefaults[key] ~= nil then return false end
	if eventNames[key] then return false end
	if rawget(instance, "__props")[key] ~= nil then return false end
	local siblings = childrenOf[instance]
	if siblings then
		for _, child in ipairs(siblings) do
			if child.Name == key then return false end
		end
	end
	local class = rawget(instance, "__class")
	-- world instances are modelled loosely, so only the shell's own classes are judged
	if not guiTags[class] then return false end
	return not modelledClasses[class]
end

local function auditMember(instance, key, how)
	local sink = MockMemberAudit
	if type(sink) ~= "table" then return end
	if not unknownMember(instance, key) then return end
	local token = tostring(rawget(instance, "__class")) .. "." .. tostring(key) .. " " .. how
	local hit = sink[token]
	if hit == nil then
		sink[token] = { count = 1, trace = debug and debug.traceback and debug.traceback("", 3) or "" }
	else
		hit.count = hit.count + 1
	end
end

instanceMeta = {}

function instanceMeta.__index(instance, key)
	-- Instance.ClassName is always present (and read-only) in Roblox; without it the
	-- auto-stub answers those reads with a table and the script's four ClassName uses
	-- silently take the wrong branch
	if key == "ClassName" then return rawget(instance, "__class") end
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
	-- Roblox answers instance.ChildName with the child of that name, so the harness has to
	-- as well; handing back a wildcard node instead let code like option.Caption.TextColor3
	-- write onto a phantom instance and never show the real bug
	local siblings = childrenOf[instance]
	if siblings then
		for _, child in ipairs(siblings) do
			if rawget(child, "__props") and child.Name == key then return child end
		end
	end
	if MOCK_AUTO_STUB then
		if looksLikeName(key) then return wildcardNode(key) end
		auditMember(instance, key, "read")
		return autoStub(key)
	end
	auditMember(instance, key, "read")
	return nil
end

-- A ragdoll this game will not give back: while an instance is kept, writing Value = false is
-- refused.  That is a server-owned ragdoll -- the ride asks the body to stand up, the server
-- says no, and the body stays down.  It is the one case in which driving really would fight the
-- game's own forces, so a driver can turn this on to see whether the ride stops writing.
MockRagdollKeeper = setmetatable({}, { __mode = "k" })

function instanceMeta.__newindex(instance, key, value)
	if key == "Value" and MockRagdollKeeper[instance] then
		value = true
	end
	-- The harness models positions, not rotations, so a driver that has to know whether a loop
	-- touched a body at all counts the writes instead: MockWatchCFrame starts the counter for one
	-- instance and MockCFrameHits reads it back (-1 for an instance nobody is watching).
	local watched = MockWriteCounts[instance]
	if watched ~= nil then
		local slot = watched[key]
		if slot ~= nil then
			slot.total = slot.total + 1
			if value == true then slot.set = slot.set + 1 end
		end
	end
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
	auditMember(instance, key, "write")
	-- Properties live in __props only: writing straight onto the instance would make the
	-- key a plain field, and Lua then skips __newindex for existing keys, so every later
	-- write would go unnoticed and no property signal could ever fire.
	local props = rawget(instance, "__props")
	if props == nil then
		rawset(instance, key, value)
	else
		props[key] = value
	end
	-- Writing a property is a property change: on Roblox GetPropertyChangedSignal("Text")
	-- and TextChanged both fire, and the menu's search boxes only work because of that.
	-- A handler that writes the same property again must not recurse forever, so the
	-- notification is skipped while one is already running for that instance and key.
	local cache = signalsCache[instance]
	local guard = firingProp[instance]
	if cache ~= nil then
		if guard == nil then
			guard = {}
			firingProp[instance] = guard
		end
	end
	if cache ~= nil and guard ~= nil and not guard[key] then
		local function notify(signal, first)
			if signal ~= nil and signal.Fire ~= nil then
				guard[key] = true
				local ok, err = pcall(function() signal:Fire(first) end)
				guard[key] = nil
				if not ok then warn("[mock] property handler " .. tostring(key) .. ": " .. tostring(err)) end
			end
		end
		notify(cache["prop:" .. tostring(key)], instance)
		notify(cache[tostring(key) .. "Changed"], value)
		if key == "Text" then notify(cache.TextChanged, value) end
	end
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
	table.insert(created, instance)
	return instance
end

-------------------- Per-instance property-write counters, declared before the first instance is built.  The
-- harness models positions and not rotations, so a driver that has to know whether a loop
-- touched a body -- or how often it armed a flag -- counts the writes instead of reading the
-- value back.  Both counters read -1 for something nobody is watching.
MockWriteCounts = setmetatable({}, { __mode = "k" })
function MockWatchWrite(instance, key)
	if instance == nil then return instance end
	local slots = MockWriteCounts[instance]
	if slots == nil then
		slots = {}
		MockWriteCounts[instance] = slots
	end
	slots[key] = { total = 0, set = 0 }
	return instance
end
function MockWriteHits(instance, key)
	local slots = instance ~= nil and MockWriteCounts[instance] or nil
	local slot = slots ~= nil and key ~= nil and slots[key] or nil
	if slot == nil then return -1, -1 end
	return slot.total, slot.set
end
function MockWatchCFrame(instance) return MockWatchWrite(instance, "CFrame") end
function MockCFrameHits(instance)
	local total = MockWriteHits(instance, "CFrame")
	return total
end

--------------------------------------------------- services

-- extra executor / Roblox globals the script reaches for
if tick == nil then
	function tick() return os.clock() end
end
if time == nil then
	function time() return os.clock() end
end
if wait == nil then
	function wait(seconds) return sleep(seconds) end
end
if spawn == nil then
	function spawn(fn, ...) return schedule(fn, nil, { ... }) end
end
if delay == nil then
	function delay(seconds, fn, ...) return schedule(fn, seconds, { ... }) end
end
if newproxy == nil then
	function newproxy() return setmetatable({}, {}) end
end
if getnilreferences == nil then
	function getnilreferences() return {} end
end
if firetouchinterest == nil then
	function firetouchinterest() end
end
if setreadonly == nil then
	function setreadonly() end
end
if isreadonly == nil then
	function isreadonly() return false end
end
if gethiddenproperty == nil then
	function gethiddenproperty() return nil end
end
-- `MockHiddenPropertyWorks` is what an executor actually reports; a driver that needs the
-- ownership-dependent paths (control object) turns it on and the rest of the harness keeps the
-- conservative answer it was written against.
MockRaycastHit = nil
MockHiddenPropertyWorks = false
if sethiddenproperty == nil then
	function sethiddenproperty() return MockHiddenPropertyWorks and true or false end
end
if getproperties == nil then
	function getproperties() return {} end
end
if getinstances == nil then
	function getinstances() return {} end
end
if getclosedbeads == nil then
	function getclosedbeads() return {} end
end
if getloadedmodules == nil then
	function getloadedmodules() return {} end
end
if getconnections == nil then
	function getconnections() return {} end
end
if fire_signal == nil then
	function fire_signal() end
end
if getscriptbytecode == nil then
	function getscriptbytecode() return "" end
end
if setscript == nil then
	function setscript() end
end
if checkcaller == nil then
	function checkcaller() return true end
end
if iscclosure == nil then
	function iscclosure() return false end
end
if islclosure == nil then
	function islclosure() return false end
end
if getinfo == nil then
	function getinfo() return {} end
end
if getconstants == nil then
	function getconstants() return {} end
end
if setconstants == nil then
	function setconstants() end
end
if decompile == nil then
	function decompile() return "" end
end
if disassemble == nil then
	function disassemble() return {} end
end
if dumpstring == nil then
	function dumpstring() return "" end
end
if getgc == nil then
	function getgc() return {} end
end
if getregistry == nil then
	function getregistry() return {} end
end
if hookfunction == nil then
	function hookfunction(fn) return fn end
end


local services = {}
local serviceMethods = {}
local filesystem = {}
local folders = {}

local signalNames = {
	InputBegan = true, InputChanged = true, InputEnded = true, RenderStepped = true, Stepped = true,
	Heartbeat = true, PlayerAdded = true, PlayerRemoving = true, CharacterAdded = true,
	AncestryChanged = true, ChildAdded = true, ChildRemoved = true, DescendantAdded = true,
	DescendantRemoving = true, Spawned = true,
	Changed = true, Destroying = true, Destroyed = true, MouseEnter = true, MouseLeave = true,
	MouseMove = true, Activated = true, Focused = true, FocusLost = true, IsPlayingChanged = true,
	MouseButton1Click = true, MouseButton2Click = true, MouseButton1Up = true, MouseButton1Down = true,
	ThemeChanged = true, LocalPlayerChanged = true, CameraChanged = true, ViewportSizeChanged = true,
	WindowFocused = true, WindowFocusReleased = true, MovementStateChanged = true, StateChanged = true,
	PromptTriggered = true, Triggered = true, Changed2 = true, Stepped2 = true,
	-- a keybind listening for the jump press is a real signal, and the driver has to be able to
	-- press it; without this entry the read falls through to a stub and the press goes nowhere
	JumpRequest = true, CharAdded = true,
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

-- Stats is a nested read-only tree in Roblox; model it as self-similar nodes.
local function makeStat(name)
	local node = setmetatable({
		Name = name,
		GetValue = function() return 24 end,
		GetMaxValue = function() return 100 end,
		SetValue = function() end,
	}, {
		__index = function(self, key)
			if type(key) == "string" then return makeStat(key) end
			return nil
		end,
		__call = function(self) return 24 end,
		__tostring = function(self) return "Stats." .. tostring(name) end,
	})
	return node
end
serviceMethods.Stats = {
	Network = makeStat("Network"),
	Workspace = makeStat("Workspace"),
	Players = makeStat("Players"),
	JobHealth = makeStat("JobHealth"),
	DirectoryTreeHeight = makeStat("DirectoryTreeHeight"),
}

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
serviceMethods.Debris = {
	AddItem = function(self, object, time)
		if type(object) == "table" and object.Destroy then
			-- the harness runs synchronously; leave the instance alone
		end
	end,
}
serviceMethods.CoreGui = {}
-- The script picks its target by casting from the middle of the viewport, so the harness needs a
-- real answer there: `MockRaycastHit` is what the driver aims that cast at, and while it is nil
-- the cast hits nothing, which is what it used to do by accident.
serviceMethods.Workspace = {
	-- an average place leaves this around -500; the control-character stow maths keeps the
	-- ridden body above it, so the harness has to answer with a number
	FallenPartsDestroyHeight = -500,
	Raycast = function(self, origin, direction, params)
		if MockRaycastHit == nil then return nil end
		return {
			Instance = MockRaycastHit,
			Position = MockRaycastHit.Position or Vector3.new(0, 5, 0),
			Normal = Vector3.new(0, 1, 0),
			Material = Enum.Material.Plastic,
		}
	end,
}
serviceMethods.Lightning = {}
serviceMethods.Teams = {}
-- Players thumbnail API.  The interface asks for a head shot per player row; recording the
-- request is what lets the harness prove the row really fetched one instead of trusting a
-- placeholder image url that no mock can resolve.
local thumbnailRequests = {}
local accounts = {}
-- A real thumbnail service refuses some requests for some accounts. `MockRefuseThumbnail` makes
-- the next N requests for one user fail, which is how a driver checks that a row keeps looking for
-- a picture instead of giving up on the first answer it does not like.
MockRefusals = {}
function MockRefuseThumbnail(userId, times)
	local id = math.floor(tonumber(userId) or 0)
	MockRefusals[id] = (MockRefusals[id] or 0) + (times or 1)
end
serviceMethods.Players = {
	GetUserThumbnailAsync = function(self, userId, kind, size)
		local id = math.floor(tonumber(userId) or 0)
		if id <= 0 then return "" end
		if (MockRefusals[id] or 0) > 0 then
			MockRefusals[id] = MockRefusals[id] - 1
			error("the thumbnail service has no picture for this request", 0)
		end
		table.insert(thumbnailRequests, id)
		return "rbxasset://faces/" .. tostring(id) .. "-bust.png"
	end,
	GetUserThumbnail = function(self, userId, kind, size)
		return serviceMethods.Players.GetUserThumbnailAsync(nil, userId, kind, size)
	end,
	-- the account directory: a name the server does not hold a player for can still resolve to
	-- an id, which is what a saved target list needs a face for
	GetUserIdFromNameAsync = function(self, name)
		local wanted = string.lower(tostring(name or ""))
		if wanted == "" then return nil end
		if accounts[wanted] ~= nil then return accounts[wanted] end
		for _, player in ipairs(childrenOf[services.Players] or {}) do
			local named = string.lower(tostring(rawget(player, "Name") or ""))
			local shown = string.lower(tostring(rawget(player, "DisplayName") or ""))
			if named == wanted or shown == wanted then
				return player.UserId
			end
		end
		return tonumber(wanted)
	end,
}
function MockRememberAccount(name, userId)
	accounts[string.lower(tostring(name))] = userId
end
function MockThumbnailRequests()
	local unique = {}
	for _, id in ipairs(thumbnailRequests) do unique[id] = true end
	return #thumbnailRequests, unique
end

local function makeService(name)
	if services[name] then return services[name] end
	local signals = {}
	local overrides = serviceMethods[name] or {}
	serviceMethods[name] = overrides
	local service = { __rbxtype = "Instance", __class = name, Name = name }
	services[name] = service
	setmetatable(service, {
		__index = function(self, key)
			if childrenOf[service] and childrenOf[service][key] ~= nil then end
		if overrides[key] ~= nil then return overrides[key] end
			if key == "GetPropertyChangedSignal" then
				return function(self2, prop)
					local token = "prop:" .. tostring(prop)
					if signals[token] == nil then signals[token] = newSignal() end
					return signals[token]
				end
			end
			if key == "GetChildren" then
				return function(self2) return childrenOf[self2] or {} end
			end
			if key == "GetDescendants" then
				return function(self2) return allDescendants(self2) end
			end
			if key == "GetPlayers" then
				return function()
					local out = {}
					for _, child in ipairs(childrenOf[service] or {}) do
						if rawget(child, "__class") == "Player" then table.insert(out, child) end
					end
					return out
				end
			end
			if key == "FindFirstChild" then
				return function(self2, name)
					for _, child in ipairs(childrenOf[self2] or {}) do
						if child.Name == name then return child end
					end
					return nil
				end
			end
			if key == "WaitForChild" then
				return function(self2, name)
					local found = methods.FindFirstChild(self2, name)
					if found then return found end
					-- the harness never yields for game content: hand back a stub
					return Instance.new("Folder")
				end
			end
			if key == "FindFirstDescendant" then
				return function(self2, name) return methods.FindFirstDescendant(self2, name) end
			end
			if key == "FindFirstChildOfClass" then
				return function(self2, class) return methods.FindFirstChildOfClass(self2, class) end
			end
			if key == "GetChildren" then
				return function(self2) return childrenOf[self2] or {} end
			end
			if key == "IsA" then return function() return false end end
			if key == "Destroy" or key == "Remove" then return function() end end
			if type(key) == "string" then
				if signalNames[key] then
					if signals[key] == nil then signals[key] = newSignal() end
					return signals[key]
				end
			end
			if MOCK_AUTO_STUB then
				if looksLikeName(key) then
					local child = methods.FindFirstChild(service, key)
					if child then return child end
					return wildcardNode(key)
				end
				return autoStub(key)
			end
			return nil
		end,
		__newindex = function(self, key, value) overrides[key] = value end,
	})
	return service
end

-- a descendants walk that works for services too (used by GetDescendants)
function allDescendants(root)
	local out = {}
	local stack = { childrenOf[root] or {} }
	local index = 1
	while stack[index] do
		for _, child in ipairs(stack[index]) do
			table.insert(out, child)
			table.insert(stack, childrenOf[child] or {})
		end
		index = index + 1
	end
	return out
end

-- build a player (+ optional character with the parts the script looks for)
function MockAddPlayer(name, withCharacter)
	local Players2 = makeService("Players")
	local player = Instance.new("Player")
	player.Name = name
	player.DisplayName = name
	player.UserId = 1000 + #childrenOf[Players2]
	player.Parent = Players2
	if withCharacter ~= false then
		local character = Instance.new("Model")
		character.Name = name
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.CFrame = CFrame.new(0, 5, 0)
		root.Position = Vector3.new(0, 5, 0)
		local humanoid = Instance.new("Humanoid")
		humanoid.Health = 100
		humanoid.MaxHealth = 100
		root.Parent = character
		humanoid.Parent = character
		for _, limbName in ipairs({ "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }) do
			local limb = Instance.new("Part")
			limb.Name = limbName
			limb.Parent = character
		end
		character.Parent = workspace
		player.Character = character
	end
	local mouse = { __rbxtype = "Mouse", Target = nil, X = 0, Y = 0 }
	function mouse.Move() end
	function mouse.GetKeys() return {} end
	player.GetMouse = function(self) return mouse end
	local added = Players2.PlayerAdded
	if added and added.Fire then pcall(function() added:Fire(player) end) end
	return player
end

function MockRemovePlayer(player)
	local Players2 = makeService("Players")
	local removing = Players2.PlayerRemoving
	if removing and removing.Fire then pcall(function() removing:Fire(player) end) end
	if player and player.Destroy then pcall(function() player:Destroy() end) end
end

local localPlayer = Instance.new("Folder")
localPlayer.Name = "Tester"
localPlayer.DisplayName = "Tester"
localPlayer.UserId = 1
localPlayer.Character = nil
rawset(localPlayer, "__class", "Player")
-- the mouse the script aims with: a driver sets MockMouse.Target to put a body under the cursor,
-- which is how point-targeted features (grab, control character) pick their victim
MockMouse = { __rbxtype = "Mouse", Target = nil, X = 320, Y = 179 }
function MockMouse.Move() end
function MockMouse.GetKeys() return {} end
localPlayer.GetMouse = function() return MockMouse end
serviceMethods.Players.LocalPlayer = localPlayer
localPlayer.Parent = makeService("Players")

game = setmetatable({ PlaceId = 6961824067, PlaceVersion = 1, GameId = 1, Name = "Mock" }, {
	__index = function(self, key)
		if key == "GetService" then return function(self2, name) return makeService(name) end end
		if key == "service" then return function(self2, name) return makeService(name) end end
		if key == "Workspace" then return makeService("Workspace") end
		if key == "Players" then return makeService("Players") end
		if key == "ReplicatedStorage" then return makeService("ReplicatedStorage") end
		if key == "GetPlayers" then return function() return {} end end
		if key == "IsLoaded" then return function() return true end end
		if key == "GetDescendants" or key == "FindFirstChild" or key == "WaitForChild" then
			return function() return nil end
		end
		if MOCK_AUTO_STUB then return autoStub(key) end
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
-- the game's own grab remotes, present before the script resolves them.  Without real children
-- here every lookup handed the script a fresh anonymous stub, so nothing that fires a grab could
-- be followed from the harness -- and the control rides are exactly that.
do
	local storage = makeService("ReplicatedStorage")
	-- the game's own character remotes: the script resolves these as
	-- ReplicatedStorage:WaitForChild(name .. "Events"):WaitForChild(remote), and ending a ragdoll
	-- is one of them -- the only answer that stands a body back up for every player
	local characterEvents = Instance.new("Folder")
	characterEvents.Name = "CharacterEvents"
	characterEvents.Parent = storage
	local function seedInto(folder, name)
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	MockGameRemotes = {
		Struggle = seedInto(characterEvents, "Struggle"),
		RagdollRemote = seedInto(characterEvents, "RagdollRemote"),
	}
	local grabEvents = Instance.new("Folder")
	grabEvents.Name = "GrabEvents"
	grabEvents.Parent = storage
	local function seedRemote(name)
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = grabEvents
		return remote
	end
	MockGrabRemotes = {
		SetNetworkOwner = seedRemote("SetNetworkOwner"),
		CreateGrabLine = seedRemote("CreateGrabLine"),
		DestroyGrabLine = seedRemote("DestroyGrabLine"),
	}

	-- The one slot the game holds things with, seeded before the script runs: whatever the player
	-- picks up -- a part, a model, a body somebody else grabbed -- shares this single
	-- WeldConstraint.Part1, which is exactly why a ride that re-fires its own grab on every frame
	-- leaves nothing else in the world holdable.
	local world = makeService("Workspace")
	local grabParts = Instance.new("Folder")
	grabParts.Name = "GrabParts"
	grabParts.Parent = world
	local grabPart = Instance.new("Part")
	grabPart.Name = "GrabPart"
	grabPart.Parent = grabParts
	local grabWeld = Instance.new("WeldConstraint")
	grabWeld.Name = "WeldConstraint"
	grabWeld.Part0 = grabPart
	grabWeld.Parent = grabPart
	local beamPart = Instance.new("Part")
	beamPart.Name = "BeamPart"
	beamPart.Parent = grabParts
	local grabBeam = Instance.new("Beam")
	grabBeam.Name = "GrabBeam"
	grabBeam.Parent = beamPart
	local dragPart = Instance.new("Part")
	dragPart.Name = "DragPart"
	dragPart.Parent = grabParts
	MockGrabSlot = {
		Parts = grabParts,
		Grab = grabPart,
		Weld = grabWeld,
		Beam = beamPart,
		Drag = dragPart,
	}
end

MockInstances = function() return instanceCount end
MockServices = services
MockFilesystem = filesystem
rawset(_G, "MockInstances", MockInstances)
MockRun = mockRun
function MockFind(class, name)
	for index = #created, 1, -1 do
		local item = created[index]
		if rawget(item, "__destroyed") ~= true and item.__class == class and (name == nil or item.Name == name) then
			return item
		end
	end
	return nil
end

function MockCount(class, name)
	local total = 0
	for _, item in ipairs(created) do
		if item.__class == class and (name == nil or item.Name == name) then total = total + 1 end
	end
	return total
end

function MockDescendants(root)
	local total = 0
	for _, item in ipairs(created) do
		local node = item
		local depth = 0
		while node ~= nil and depth < 64 do
			if node == root then
				total = total + 1
				break
			end
			local props = rawget(node, "__props")
			node = props and props.Parent
			depth = depth + 1
		end
	end
	return total
end

function MockAll(class)
	local out = {}
	for _, item in ipairs(created) do
		if rawget(item, "__destroyed") ~= true and item.__class == class then table.insert(out, item) end
	end
	return out
end

function MockLiveInstances()
	local total = 0
	for _, item in ipairs(created) do
		if rawget(item, "__destroyed") ~= true then total = total + 1 end
	end
	return total
end

MockClock = function() return clock end

return true
