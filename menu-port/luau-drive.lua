-- Luau-side driver: executes the generated VALKYRIE module inside the real Luau
-- VM (luau-web) against mock.luau. Mirrors the shape of the Main module's calls.
-- MODULE_SOURCE is injected by the runner.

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

-- the runner provides a Bootstrap-shaped requireModule (luau-web has no loadstring)
assert(type(requireModule) == "function", "driver needs the runner's requireModule")
local lib = requireModule("Valkyrie")
assert(type(lib) == "table", "module must return a table, got " .. typeof(lib))

local window, tab, box
local made = {}

step("module surface", function()
	local expected = {
		"CreateWindow", "Notify", "Unload", "OnUnload", "GiveSignal", "AddToRegistry",
		"UpdateColorsUsingRegistry", "AddDraggableLabel", "AddDraggableButton", "SetDPIScale",
		"SetNotifySide", "SetFont", "Toggle", "CreateLoading",
	}
	for _, name in ipairs(expected) do
		assert(lib[name] ~= nil, "missing Library." .. name)
	end
	assert(lib.Tabs ~= nil and lib.Options ~= nil and lib.Toggles ~= nil, "registries")
	assert(lib.Scheme ~= nil, "scheme")
end)

step("CreateWindow", function()
	window = lib:CreateWindow({
		Title = "VALKYRIE",
		Footer = "VALKYRIE",
		Size = UDim2.fromOffset(820, 560),
		Position = UDim2.fromOffset(120, 120),
		SideBarWidth = 190,
		ShowSideBar = true,
	})
	assert(window ~= nil, "window")
	assert(window.MainFrame ~= nil, "window.MainFrame")
	assert(lib.ScreenGui ~= nil, "Library.ScreenGui")
	assert(lib.WindowContainer ~= nil, "Library.WindowContainer")
end)

step("AddTab x3", function()
	tab = window:AddTab({ Title = "Movement", Tooltip = "move", Icon = "runner" })
	local second = window:AddTab({ Title = "Combat", Icon = "sword" })
	local third = window:AddTab({ Title = "Config", Icon = "cog" })
	assert(tab ~= nil and second ~= nil and third ~= nil, "tabs")
	second:Select()
	tab:Select()
end)

step("groupboxes", function()
	box = tab:AddLeftGroupbox("Walkspeed")
	local right = tab:AddRightGroupbox("Combat")
	assert(box ~= nil and right ~= nil, "groupboxes")
	assert(box.BoxHolder ~= nil, "Groupbox.BoxHolder")
	assert(tab.Groupboxes ~= nil, "tab.Groupboxes")
end)

step("build-order patcher", function()
	local order = 0
	for _, iterationTab in pairs(lib.Tabs) do
		for _, iterationBox in pairs(iterationTab.Groupboxes) do
			order = order + 1
			iterationBox.BoxHolder.LayoutOrder = order * 10
			assert(iterationBox.BoxHolder.LayoutOrder == order * 10, "LayoutOrder must stick")
		end
	end
	assert(order > 0, "the patcher has nothing to patch")
end)

step("elements", function()
	made.toggle = box:AddToggle("WalkspeedToggle", { Text = "Walkspeed", Default = 16, Callback = function() end })
	made.slider = box:AddSlider("WalkspeedSlider", { Text = "Amount", Min = 0, Max = 500, Default = 16, Callback = function() end })
	made.dropdown = box:AddDropdown("MethodDropdown", { Text = "Method", Options = { "Classic", "Modern" }, Default = 1, Callback = function() end })
	made.input = box:AddInput("CustomText", { Text = "Text", Default = "", Placeholder = "type", Callback = function() end })
	made.color = box:AddColorPicker("FillColour", { Text = "Fill", Default = Color3.fromRGB(255, 0, 0), Transparency = 0, Callback = function() end })
	made.key = box:AddKeyPicker("TestBind", { Text = "Bind", Mode = "Toggle", Default = Enum.KeyCode.Q, Callback = function() end })
	made.label = box:AddLabel("Status")
	made.button = box:AddButton({ Text = "Apply", Func = function() end })
	made.divider = box:AddDivider()
	made.area = box:AddTextArea("Note", { Text = "Note", Default = "" })
	made.search = box:AddSearchBar("Search", { Text = "Search", Placeholder = "", Callback = function() end })
	assert(made.toggle and made.slider and made.dropdown and made.input, "core elements")
	assert(made.color and made.key and made.label and made.button, "second half")
end)

step("chaining", function()
	local chained = box:AddLabel("SilentAimMethod"):AddKeyPicker("SilentAimBind", {
		Text = "Silent bind",
		Mode = "Toggle",
		Default = Enum.KeyCode.MouseButton1,
		NoUI = true,
		SyncToggleState = true,
		Callback = function() end,
	})
	assert(chained ~= nil, "AddLabel():AddKeyPicker()")
	local buttonBind = box:AddButton({ Text = "Panic", Func = function() end }):AddKeyPicker("PanicBind", {
		Text = "Panic bind",
		Mode = "Hold",
		Default = "None",
		Callback = function() end,
	})
	assert(buttonBind ~= nil, "AddButton():AddKeyPicker()")
	local wrapped = lib.Labels.LabelHi
	if wrapped == nil then
		wrapped = box:AddLabel("LabelHi", { Text = "hi", DoesWrap = true })
	end
	if wrapped and wrapped.SetText then wrapped:SetText("updated") end
	local positional = box:AddButton("Quick", function() end)
	assert(positional ~= nil, "AddButton(name, func)")
end)

step("tabbox + subtabs", function()
	local tabbox = tab:AddRightTabbox("Presets")
	assert(tabbox ~= nil, "AddRightTabbox")
	local inner = tabbox:AddTab("Inner")
	assert(inner ~= nil, "tabbox:AddTab")
	inner:AddToggle("InnerToggle", { Text = "Inner", Default = false, Callback = function() end })
end)

step("values + callbacks", function()
	local seen = nil
	made.toggle.Callback = function(state) seen = state end
	made.toggle:SetValue(true)
	assert(seen == true, "toggle callback fired with state")
	assert(made.toggle.Value == true, "toggle value")
	made.slider:SetValue(120)
	assert(made.slider.Value == 120, "slider value")
	made.slider:SetMin(1)
	made.slider:SetMax(1000)
	made.dropdown:SetValue(2)
	assert(made.dropdown.Value == 2, "dropdown value")
	made.dropdown:AddValues({ "Extra" })
	made.dropdown:SetDisabledValues({ "Classic" })
	made.input:SetValue("hello")
	assert(made.input.Value == "hello", "input value")
	made.color:SetValueRGB(Color3.fromHex("#FF0000"), 0.25)
	assert(typeof(made.color.Value) == "Color3", "color value type")
	assert(made.color.Transparency == 0.25, "color transparency")
	made.color:SetValue("#00FF00")
	made.key:SetValue({ key = "E", mode = "Toggle", modifiers = { "Shift" } })
	made.button:SetDisabled(true)
	made.button:SetDisabled(false)
	made.label:SetText("changed")
	made.label:SetVisible(false)
	made.label:SetVisible(true)
end)

step("set values bulk", function()
	if made.dropdown.SetValues then made.dropdown:SetValues({ "A", "B", "C" }) end
	if made.slider.SetValues then made.slider:SetValues({ Min = 0, Max = 10 }) end
end)

step("dependency box", function()
	local dependency = box:AddDependencyBox()
	assert(dependency ~= nil, "AddDependencyBox")
	dependency:SetupDependencies({ { lib.Options.WalkspeedSlider, "Value" } })
	local dependent = dependency:AddToggle("Dependent", { Text = "Dep", Default = false, Callback = function() end })
	assert(dependent ~= nil, "dependency element")
end)

step("visibility", function()
	-- SaveManager's groupbox parser contract
	assert(box.Collapsed ~= nil, "Groupbox.Collapsed")
	assert(box.PopOutEnabled ~= nil, "Groupbox.PopOutEnabled")
	assert(box.PoppedOut ~= nil, "Groupbox.PoppedOut")
	box:SetCollapsed(true)
	assert(box.Collapsed == true, "SetCollapsed must stick")
	box:SetCollapsed(false)
	box:SetPoppedOut(true, UDim2.fromOffset(40, 40))
	assert(box.PoppedOut == true, "SetPoppedOut must stick")
	box:SetPoppedOut(false)
	window:Toggle(false)
	window:Toggle(true)
	window:SetVisible(true)
	if window.SetSidebarWidth then window:SetSidebarWidth(210) end
	if window.GetSidebarWidth then assert(window:GetSidebarWidth() == 210, "sidebar width") end
	if window.SetFooterHeight then window:SetFooterHeight(28) end
	window:SetFooter("footer text")
	window:SetTitle("renamed")
	if window.SetSize then window:SetSize(UDim2.fromOffset(900, 600)) end
	if window.SetPosition then window:SetPosition(UDim2.fromOffset(50, 60)) end
	if window.SetScale then window:SetScale(1) end
	if window.SetBackgroundImage then window:SetBackgroundImage("123456") end
	window:Home()
end)

step("dialogs", function()
	local dialog = window:AddDialog("RenameTheme", {
		Title = "Rename theme",
		Description = "New name",
		FooterButtons = {
			ok = { Title = "Rename", Callback = function() end, Order = 2 },
			cancel = { Title = "Cancel", Callback = function() end, Order = 1 },
		},
	})
	assert(dialog ~= nil, "AddDialog")
	if dialog.SetButtonDisabled then dialog:SetButtonDisabled("ok", true) end
	if dialog.SetButtonOrder then dialog:SetButtonOrder("ok", 3) end
	dialog:SetTitle("relabelled")
	dialog:SetDescription("changed")
	dialog:ChangeDescription("changed again")
	if dialog.AddFooterButton then dialog:AddFooterButton("extra", { Title = "Extra", Callback = function() end }) end
	if dialog.RemoveFooterButton then dialog:RemoveFooterButton("extra") end
	local second = window:AddDialog("Plain", { Title = "Plain", OutsideClickDismiss = false })
	second:Dismiss()
	dialog:Dismiss()
end)

step("notify + consumer call sites", function()
	-- Main's own call shapes first: persisted rows, direct field writes, positional string
	local kept = lib:Notify({
		Title = "VALKYRIE",
		Description = "Destroyed 0/3 toys",
		Persist = true,
		BigIcon = "bell",
		IconColor = Color3.new(1, 1, 1),
	})
	assert(kept ~= nil, "notify handle")
	kept:ChangeDescription("Destroyed 1/3 toys")
	if kept.SetTitle then kept:SetTitle("VALKYRIE") end
	assert(kept.Title == "[valkyrie]", "the tag follows the title, got " .. tostring(kept.Title))
	kept:Destroy()
	lib:Notify("positional string")

	-- 1) the handle contract, both call styles
	local live = lib:Notify({ Title = "Auto return", Content = "short line", Duration = 4 })
	assert(live ~= nil, "notify must return a handle")
	for _, name in ipairs({ "ChangeTitle", "SetTitle", "ChangeDescription", "SetDescription",
		"ChangeStep", "Resize", "Dismiss", "Destroy" }) do
		assert(type(live[name]) == "function", "handle method " .. name)
	end
	assert(live.Duration == 4, "Duration must be readable, got " .. tostring(live.Duration))
	assert(live.Frame ~= nil, "Frame")
	assert(live.Title == "[auto-return]", "the tag comes from the title, got " .. tostring(live.Title))
	assert(live.Description == "short line", "Description")
	live.ChangeTitle("Renamed")
	assert(live.Title == "[renamed]", "ChangeTitle must rewrite the tag, got " .. tostring(live.Title))
	live:ChangeDescription("this one carries on for quite a while beyond a single row")
	assert(live.Description == "this one carries on for quite a while beyond a single row", "ChangeDescription (colon)")
	live.ChangeDescription("plain call")
	assert(live.Description == "plain call", "Description after a dot call")
	live:ChangeTitle("Colon call")
	live.ChangeStep("[1/4] waiting")
	live.Resize()
	local toast = live.Frame
	assert(toast.Name == "NotifyLine", "rows are named NotifyLine, got " .. toast.Name)
	local size = toast.Size
	assert(size.X.Scale == 0 and size.Y.Scale == 0, "a row must be pixel sized, not scaled")
	assert(size.Y.Offset == 30, "a one-line row is 30px, got " .. size.Y.Offset)

	-- The whole message has to be reachable.  Bodies used to be cut into two fixed chunks
	-- of 37 characters, so the end of every hop notice was invisible and an emoji sitting
	-- on the seam came out as a broken glyph.
	local chatter = "server hop queued for the chosen region, waiting on a free slot 🟢 then retrying the whole list until the target shows up in it"
	live:ChangeDescription(chatter)
	local tall = live.Frame
	assert(tall.Size.Y.Offset > 30, "a long message must grow its row, got " .. tall.Size.Y.Offset)
	local body
	for _, child in ipairs(tall:GetChildren()) do
		if child:IsA("TextLabel") and (body == nil or #child.Text > #body.Text) then body = child end
	end
	assert(body ~= nil, "the row keeps a body label")
	assert(body.Text == chatter, "a message inside the budget is shown whole")
	assert(body.TextWrapped == true and body.TextTruncate == Enum.TextTruncate.None, "bodies wrap instead of truncating")
	assert(body.Position.X.Offset + body.Size.X.Offset <= tall.Size.X.Offset, "the body stays inside the row")

	local endless = string.rep("alpha beta gamma delta ", 14)
	local flood = lib:Notify({ Title = "Flood", Content = endless, Duration = 4 })
	local floodRow = flood.Frame
	local floodBody
	for _, child in ipairs(floodRow:GetChildren()) do
		if child:IsA("TextLabel") and (floodBody == nil or #child.Text > #floodBody.Text) then floodBody = child end
	end
	assert(floodBody ~= nil and floodBody.Text ~= endless, "past four lines something has to give")
	assert(floodBody.Text:sub(-4) == " ...", "an overlong message says so, got " .. floodBody.Text:sub(-12))
	assert(floodRow.Size.Y.Offset == 6 + 4 * 14 + 2, "four lines is the tallest row, got " .. floodRow.Size.Y.Offset)
	flood:Dismiss()

	-- Gotham has no box-drawing or geometric-shape glyphs: "Select ▾" reached the screen as
	-- "Select []".  Nothing the interface writes may use that range.
	local function renderable(value)
		local index, length = 1, #value
		while index <= length do
			local byte = string.byte(value, index)
			if byte == 0xE2 then
				local pair = string.byte(value, index + 1) or 0
				if pair >= 0x80 and pair <= 0x9F then return false end
			end
			index = index + (byte < 0x80 and 1 or (byte < 0xE0 and 2 or (byte < 0xF0 and 3 or 4)))
		end
		return true
	end
	local function auditText(node, depth)
		if depth > 9 then return end
		for _, child in ipairs(node:GetChildren()) do
			if child:IsA("TextLabel") or child:IsA("TextButton") or child:IsA("TextBox") then
				assert(renderable(child.Text), "unrenderable glyph in " .. child.Name .. ": " .. child.Text)
				assert(renderable(tostring(child.PlaceholderText or "")), "unrenderable placeholder in " .. child.Name)
			end
			auditText(child, depth + 1)
		end
	end
	auditText(window.MainFrame, 1)
	-- the notices live outside the window frame, so they are audited where they hang
	if toast.Parent ~= nil then auditText(toast.Parent, 1) end
	assert(toast.AutomaticSize == Enum.AutomaticSize.None, "the row itself must never auto-size")
	local tag, body = nil, nil
	for _, child in ipairs(toast:GetChildren()) do
		if child:IsA("TextLabel") then
			if tag == nil then tag = child elseif body == nil then body = child end
		end
	end
	assert(tag ~= nil and body ~= nil, "a row needs its tag and its text")
	-- Both stay pixel-sized with AutomaticSize off, which is what keeps the old feedback
	-- loop from coming back; only the body is now allowed to use more than one line.
	assert(tag.Size.Y.Offset <= 18, "the tag stays one line tall, got " .. tag.Size.Y.Offset)
	assert(tag.TextTruncate == Enum.TextTruncate.AtEnd, "the tag truncates instead of wrapping")
	assert(tag.AutomaticSize == Enum.AutomaticSize.None, "the tag must not auto-size")
	assert(body.Size.Y.Offset <= 4 * 14, "a wrapped body is still bounded, got " .. body.Size.Y.Offset)
	assert(body.TextWrapped == true and body.TextTruncate == Enum.TextTruncate.None, "the body wraps instead of cutting")
	assert(body.AutomaticSize == Enum.AutomaticSize.None, "the body must not auto-size")
	assert(toast:FindFirstChildOfClass("Frame") ~= nil, "the level stripe and fuse bar must be there")
	live.Dismiss()
	assert(live.Destroyed == true, "Destroy must report through __index")

	-- 2) every notify call site in the shipped script must survive contact with it
	local calls = {
		{ Title = "Notification Test", Content = "Content test", Duration = 4 },
		{ Title = "Failed to get accessory id for " .. tostring(9999), Duration = 5 },
		{ Title = "Clothes", Content = "No clothes to show for you!", Duration = 5 },
	}
	local notes = {}
	for _, config in ipairs(calls) do
		local note = lib:Notify(config)
		assert(note ~= nil, "notify returned nil for " .. tostring(config.Title))
		note.ChangeTitle("RENAMED")
		note.ChangeDescription("plain call")
		note:ChangeDescription("colon call")
		if note.ChangeStep then note.ChangeStep("[1/4] waiting") end
		if note.Resize then note.Resize() end
		local text = note.Description or note.Text or note.Content or ""
		assert(type(text) == "string", "notify text must stay a string")
		table.insert(notes, note)
	end
	notes[2].ChangeTitle("[1/4] waiting")
	notes[1].ChangeDescription("Auto returned")
	assert(notes[1].Description == "Auto returned", "consumers write Description directly")

	-- 3) geometry: bounded rows, fixed pixels, no auto-size anywhere in the stack
	local longText = string.rep("rejoined and was restored ", 12)
	local handles = {}
	for index = 1, 8 do
		handles[index] = lib:Notify({ Title = "Player " .. index, Content = longText, Persist = true })
		assert(handles[index] ~= nil, "notify handle " .. index)
	end
	local screen = (window and window.MainFrame and window.MainFrame.Parent) or lib.ScreenGui
	local stack
	local function findStack(node)
		if node == nil or stack then return end
		for _, child in ipairs(node:GetChildren()) do
			if child:IsA("Frame") and child.Name == "NotifyStack" then stack = child return end
			findStack(child)
		end
	end
	findStack(screen)
	assert(stack ~= nil, "NotifyStack must exist after notifying")
	assert(stack.AutomaticSize == Enum.AutomaticSize.None,
		"the stack must place its rows itself; AutomaticSize is what blew the toast up once")
	assert(stack.Size.X.Scale == 0 and stack.Size.Y.Scale == 0, "the stack must be pixel sized")
	assert(stack.Position.X.Scale == 1 and stack.Position.Y.Scale == 1,
		"the stack must be pinned to a viewport corner, got scale "
		.. tostring(stack.Position.X.Scale) .. "," .. tostring(stack.Position.Y.Scale))
	assert(stack.AnchorPoint.X == 1 and stack.AnchorPoint.Y == 1, "the stack anchor must match its corner")

	local rows, problems, reach, grew = 0, 0, 0, false
	local seenHeights = {}
	for _, child in ipairs(stack:GetChildren()) do
		if child:IsA("Frame") then
			rows += 1
			local height = child.Size.Y.Offset
			assert(child.Name == "NotifyLine", "unexpected frame in the stack: " .. child.Name)
			assert(child.AutomaticSize == Enum.AutomaticSize.None, "row must not auto-size: " .. child.Name)
			assert(child.Size.X.Scale == 0 and child.Size.Y.Scale == 0, "row must be pixel sized: " .. child.Name)
			assert(child.Size.X.Offset == 404, "row width is fixed, got " .. tostring(child.Size.X.Offset))
			-- one row per wrapped line: 30 for a single line, then 14 more each
			assert(height == 30 or height == 36 or height == 50 or height == 64,
				"a row is 30px plus 14 per wrapped line, got " .. height)
			seenHeights[height] = true
			if height > 30 then grew = true end
			assert(child.Position.X.Scale == 0 and child.Position.Y.Scale == 0, "rows stack by offset")
			reach = math.max(reach, -child.Position.Y.Offset + height)
			for _, inner in ipairs(child:GetChildren()) do
				if inner:IsA("GuiObject") then
					local iscale, pos = inner.Size, inner.Position
					assert(iscale.X.Scale == 0 and iscale.Y.Scale == 0,
						"no scale-sized child inside a row: " .. inner.ClassName .. " " .. inner.Name)
					assert(iscale.X.Offset > 0 and iscale.Y.Offset > 0,
						"every row child needs a real height: " .. inner.Name)
					assert(inner.AutomaticSize == Enum.AutomaticSize.None,
						"no auto-sizing text inside a row: " .. inner.Name)
					assert(pos.X.Scale == 0 and pos.Y.Scale == 0, "row children are placed in pixels: " .. inner.Name)
					if pos.X.Offset + iscale.X.Offset > child.Size.X.Offset + 1 then problems += 1 end
					if pos.Y.Offset + iscale.Y.Offset > height + 1 then problems += 1 end
				end
			end
		end
	end
	assert(problems == 0, problems .. " row children fall outside their row")
	assert(rows <= 6, "the stack must cap its rows, got " .. rows)
	assert(rows == 6, "the cap should keep the newest six, got " .. rows)
	-- the single-line case is checked on its own row above; here it only matters that a
	-- message past one line takes the space for it
	assert(grew == true, "a long message must have grown past its single line")
	assert(reach <= 6 * 64 + 5 * 6, "the whole stack must stay in one corner, got " .. reach)

	-- 4) dismissal removes rows instead of leaving them stretched
	for _, note in ipairs(notes) do
		if type(note.Dismiss) == "function" then note.Dismiss() end
	end
	for _, handle in ipairs(handles) do
		if type(handle.Dismiss) == "function" then handle.Dismiss() end
	end
	local left = 0
	for _, child in ipairs(stack:GetChildren()) do
		if child:IsA("Frame") then left += 1 end
	end
	assert(left == 0, "dismissed rows must leave the stack, " .. left .. " remained")
	-- Main unloads by walking Tabs -> Groupboxes -> Resize()
	for _, iterationTab in pairs(lib.Tabs) do
		for _, iterationBox in pairs(iterationTab.Groupboxes) do
			assert(type(iterationBox.Resize) == "function", "groupbox Resize")
			iterationBox:Resize()
		end
	end
end)

step("row layout is clean", function()
	-- A professional menu is mostly arithmetic: nothing may reach under its control, and a
	-- section must be tall enough to hold what it opens.  The colour picker used to open to
	-- a fixed 128px with 160px of content, so its last rows painted over the next control.
	local probe = tab:AddLeftGroupbox("Layout probe", "square")
	local holder = probe.BoxHolder
	assert(holder ~= nil, "the probe section needs its row holder")

	local section, title
	local node = holder
	for _ = 1, 5 do
		if node == nil then break end
		title = node:FindFirstChild("GroupTitle")
		if title ~= nil then section = node break end
		node = node.Parent
	end
	assert(title ~= nil, "every section keeps a GroupTitle header")
	assert(title:IsA("TextLabel"), "the header stays a label so theming can reach it")
	assert(title.TextWrapped == false, "a section header that wraps shoves the first row down")
	assert(title.TextTruncate == Enum.TextTruncate.AtEnd, "long titles must truncate")
	assert(title.Size.Y.Offset >= 24, "the header needs a real row, got " .. title.Size.Y.Offset)
	assert(title.AutomaticSize == Enum.AutomaticSize.None, "the header must not auto-size")
	assert(section.BorderSizePixel == 0, "sections are flat cards, no 1px borders")

	-- rows reserve a pixel column for their control instead of a scale slice
	local function stackOf(frame)
		return frame and frame:FindFirstChild("TextStack")
	end
	local switched = (probe:AddToggle({ Text = "Probe switch", Default = false }).UIElement)
	local srow = switched.Frame
	local sstack = stackOf(srow)
	local switch = srow:FindFirstChildOfClass("TextButton")
	assert(switch ~= nil, "the switch is a button")
	assert(switch.Size.X.Offset == 40 and switch.Size.Y.Offset == 20,
		"switch track is 40x20, got " .. switch.Size.X.Offset .. "x" .. switch.Size.Y.Offset)
	local knob = nil
	for _, child in ipairs(switch:GetChildren()) do
		if child:IsA("Frame") then knob = child end
	end
	assert(knob ~= nil, "the switch needs a knob")
	assert(knob.Size.X.Offset == 14 and knob.Size.Y.Offset == 14, "knob is 14px")
	local free = srow.Size.X.Scale * 1000 - sstack.Size.X.Offset
	assert(sstack.Size.X.Scale == 1, "the title block spans the row and gives pixels back")
	assert(-sstack.Size.X.Offset >= 62, "the title must give up room for the switch, got " .. (-sstack.Size.X.Offset))
	assert(sstack.AnchorPoint.Y == 0.5, "row titles sit centred, not top-aligned")
	assert(sstack.Position.Y.Scale == 0.5, "row titles are anchored to the middle line")

	local picked = probe:AddColorPicker({ Title = "Probe colour", Value = Color3.fromRGB(255, 0, 0) }).UIElement
	local proot = picked.Frame
	assert(proot.Size.Y.Offset == 30, "a closed picker is one row, got " .. proot.Size.Y.Offset)
	picked:Open(true)
	local open = proot.Size.Y.Offset
	local editor = picked.Editor
	assert(editor.Visible == true, "the editor opens")
	local content = 0
	for _, child in ipairs(editor:GetChildren()) do
		if child:IsA("GuiObject") then content += child.Size.Y.Offset end
	end
	local editorPad = editor:FindFirstChildOfClass("UIPadding")
	local chrome = (editorPad and (editorPad.PaddingTop.Offset + editorPad.PaddingBottom.Offset) or 0)
	assert(editor.Size.Y.Offset >= content + chrome,
		"the editor must hold its rows: " .. editor.Size.Y.Offset .. " vs " .. (content + chrome))
	assert(open >= 34 + content + chrome,
		"the row must grow to the editor it shows, got " .. open .. " for " .. (34 + content + chrome))
	assert(open >= 164, "an opened picker needs ~166px, got " .. open)
	local bar = picked.Channels.hue.Bar
	assert(bar.Size.Y.Offset == 14, "channel tracks are 14px, got " .. bar.Size.Y.Offset)
	assert(bar.BackgroundColor3.R > 0.9 and bar.BackgroundColor3.G > 0.9 and bar.BackgroundColor3.B > 0.9,
		"tracks are white-based, otherwise the tinted ramp reads as four black bars")
	for _, key in ipairs({ "hue", "sat", "vib", "alpha" }) do
		local track = picked.Channels[key]
		assert(track.Bar.Position.X.Offset >= 60, "the caption column has to hold the whole word")
		assert(track.Bar.Size.X.Offset <= -70, "and still give the track most of the row")
	end
	local function captionOf(track)
		for _, child in ipairs(track.Bar.Parent:GetChildren()) do
			if child:IsA("TextLabel") then return child.Text end
		end
		return nil
	end
	assert(captionOf(picked.Channels.sat) == "Saturation", "the ramp rows are labelled with real words")
	assert(captionOf(picked.Channels.vib) == "Value", "not truncated captions")
	assert(captionOf(picked.Channels.alpha) == "Alpha", "and never 'Apl'")

	picked.Channels.hue.Place(0)
	assert(picked.Channels.hue.Knob.Position.X.Offset >= 0, "a knob at 0 may not hang off the left end")
	picked.Channels.hue.Place(1)
	assert(picked.Channels.hue.Knob.Position.X.Offset <= 0, "a knob at 1 may not hang off the right end")
	picked.Channels.hue.Place(0.5)
	assert(math.abs(picked.Channels.hue.Knob.Position.X.Scale - 0.5) < 0.001, "Place moves the indicator")
	local rampBefore = picked.Channels.sat.Gradient.Color
	picked.Channels.hue.Update(33)
	assert(math.abs(picked.Channels.hue.Knob.Position.X.Scale - 0.15) < 0.001,
		"dragging moves the indicator, got " .. picked.Channels.hue.Knob.Position.X.Scale)
	assert(picked.Channels.sat.Gradient.Color ~= rampBefore, "a hue change repaints the saturation ramp")
	assert(math.abs(picked.Channels.hue.Value - 0.15) < 0.001, "the channel remembers where it is")
	picked:SetColor(Color3.fromRGB(0, 128, 255), 0.25)
	local hex = editor:FindFirstChildOfClass("TextLabel")
	assert(hex ~= nil and hex.Text:find("#0080ff", 1, true) ~= nil,
		"the picker shows a hex readout, got " .. (hex and hex.Text or "nil"))
	picked:Open(false)
	assert(proot.Size.Y.Offset == 30, "closing must give the space back")

	-- From the Visuals screenshot: opening a colour row grew it from 30px to the height of the
	-- editor, and every control in its header was anchored to the middle of that row -- so the
	-- colour chip, its plate and the hex readout slid down to the bottom of the open panel and
	-- the chip, which was the only thing that closed it, read as a stray box.  Header controls
	-- are now measured from the top, the whole band toggles the editor, one editor is open at a
	-- time, and a press anywhere outside the row dismisses it.
	picked:Open(true)
	assert(picked.Swatch.Position.Y.Scale == 0, "the colour chip stays in the header band")
	assert(picked.Swatch.AnchorPoint.Y == 0, "the chip is measured from the top of the row")
	assert(picked.SwatchPlate ~= nil and picked.SwatchPlate.Position.Y.Scale == 0,
		"the plate behind the chip follows it")
	assert(picked.Label ~= nil and picked.Label.Size.Y.Scale == 0,
		"the title stops stretching down the grown row")
	assert(picked.Caret ~= nil, "an expandable row carries a caret")
	local caretOpen = picked.Caret.BackgroundColor3
	picked:Open(false)
	local caretShut = picked.Caret.BackgroundColor3
	assert(caretOpen.R ~= caretShut.R or caretOpen.G ~= caretShut.G or caretOpen.B ~= caretShut.B,
		"the caret marks the open state")
	picked:Open(true)
	assert(proot.Size.Y.Offset > 30 and picked.Swatch.Position.Y.Offset < 30,
		"the chip is inside the header while the editor is open, at "
		.. picked.Swatch.Position.Y.Offset)
	picked:Open(false)
	assert(picked.Header ~= nil, "the whole band answers the click")
	picked.Header.Activated:Fire()
	assert(picked:IsOpen() == true, "clicking the header opens the editor")
	picked.Header.Activated:Fire()
	assert(picked:IsOpen() == false, "clicking it again closes the editor")
	picked.Header.Activated:Fire()
	local second = probe:AddColorPicker({ Title = "Second colour", Value = Color3.fromRGB(0, 255, 0) }).UIElement
	second:Open(true)
	assert(picked:IsOpen() == false, "only one colour editor is open at a time")
	local inputs = game:GetService("UserInputService")
	local function press(x, y)
		inputs.InputBegan:Fire({
			UserInputType = Enum.UserInputType.MouseButton1, KeyCode = Enum.KeyCode.Unknown,
			Position = Vector3.new(x, y, 0),
		}, false)
	end
	assert(second:IsOpen() == true, "the second editor is open")
	press(10, 10)
	assert(second:IsOpen() == true, "a press on the row keeps the editor up")
	press(900, 900)
	assert(second:IsOpen() == false, "a press outside the row closes it")
	second.Header.Activated:Fire()
	assert(second:IsOpen() == true, "and the row can be reopened after being dismissed")
	second:Open(false)

	-- a slider keeps its thumb inside the track and its box clear of the title
	local slid = probe:AddSlider({ Text = "Probe slider", Value = { Min = 0, Max = 10 } })
	local sliderUI = slid.UIElement or slid
	local srow2 = sliderUI.Frame
	local stack2 = stackOf(srow2)
	assert(-stack2.Size.X.Offset >= 86, "the slider title must clear its value box")
	local setter = slid.SetValue or sliderUI.Set
	assert(type(setter) == "function", "a slider is settable")
	setter(slid, 5)
	local track = nil
	local valueBox = nil
	for _, child in ipairs(srow2:GetChildren()) do
		if child:IsA("TextBox") then valueBox = child end
		if child:IsA("TextButton") then track = child end
	end
	assert(track ~= nil and valueBox ~= nil, "slider needs a track and a box")
	assert(track.Size.X.Scale == 1 and track.Size.X.Offset <= -66,
		"the track must stop before the value box, got " .. track.Size.X.Offset)
	assert(valueBox.Size.X.Offset <= 56 and valueBox.Size.Y.Offset <= 22, "value box stays small")
end)

step("draggables", function()
	local dragged = lib:AddDraggableLabel("Object Info")
	dragged:SetVisible(false)
	if dragged.SetText then dragged:SetText("hello") end
	local mobileButton = lib:AddDraggableButton("Break Part", function() end)
	assert(mobileButton.Button ~= nil, "draggable button frame")
	mobileButton.Button.Position = UDim2.fromOffset(20, 40)
	if mobileButton.Destroy then mobileButton:Destroy() end
end)

step("theme pipeline", function()
	lib:AddToRegistry(Instance.new("TextLabel"), { TextColor3 = "FontColor", BackgroundColor3 = "AccentColor", FontFace = "Font" })
	lib.Scheme.BackgroundColor = Color3.fromRGB(18, 18, 18)
	lib.Scheme.AccentColor = Color3.fromRGB(210, 40, 40)
	lib.Scheme = {
		BackgroundColor = Color3.fromRGB(22, 22, 22),
		MainColor = Color3.fromRGB(40, 40, 40),
		AccentColor = Color3.fromRGB(180, 20, 30),
		OutlineColor = Color3.fromRGB(80, 20, 28),
		FontColor = Color3.fromRGB(240, 240, 240),
		Font = Font.fromEnum(Enum.Font.Gotham),
	}
	assert(lib.Scheme.BackgroundColor == Color3.fromRGB(22, 22, 22), "scheme swap stays live")
	lib:UpdateColorsUsingRegistry()
	lib:SetDPIScale(100)
	lib:SetFont(Enum.Font.Gotham)
	lib:SetNotifySide("Left")
	lib:SetBackgroundImage("123456")
end)

-- Roblox RAISES on Enum.Font[<unknown name>] instead of returning nil, and a Font value's
-- .Family is an asset path ("rbxasset://fonts/families/GothamSSm.json") that is never a
-- valid member name.  Feeding such a name through the theme pipeline used to abort the
-- whole startup, so the resolution rules below are pinned rather than assumed.
step("font resolution is total", function()
	local okRaw, rawError = pcall(function() return Enum.Font["GothamSSm"] end)
	assert(okRaw == false and string.find(tostring(rawError), "valid member", 1, true) ~= nil,
		"the mock must reproduce Roblox's raising enum index")
	assert(Enum.Font.Gotham ~= nil, "a known member still indexes")
	-- an EnumType is not an EnumItem: it has no Name/Value/EnumType property, and Roblox
	-- treats such an index as a member lookup, so each of these raises
	for _, property in ipairs({ "Name", "Value", "EnumType" }) do
		local okProperty = pcall(function() return Enum.Font[property] end)
		assert(okProperty == false, "mock: Enum.Font." .. property .. " must raise, not return a value")
	end
	assert(#Enum.Font:GetEnumItems() > 40, "GetEnumItems still enumerates the real members")
	local okKey = pcall(function() return Enum.KeyCode.RightShift.EnumType == Enum.KeyCode end)
	assert(okKey, "EnumItem.EnumType is a real property and stays readable")

	local okScheme = pcall(function()
		lib.Scheme = { Font = Font.fromEnum(Enum.Font.GothamMedium) }
	end)
	assert(okScheme, "scheme swap with a Font value must not raise")
	assert(typeof(lib.Font) == "EnumItem" and lib.Font.Name == "GothamMedium",
		"got " .. tostring(lib.Font and lib.Font.Name))
	assert(typeof(lib.FontFace) == "Font", "FontFace stays a Font value")

	assert(pcall(function() lib:SetFont("rbxasset://fonts/families/GothamSSm.json") end),
		"family asset path must not raise")
	assert(lib.Font.Name == "Gotham", "family path resolves to its enum member, got " .. tostring(lib.Font.Name))

	assert(pcall(function() lib:SetFont("NoSuchFontAtAll") end), "unknown font name must not raise")
	assert(typeof(lib.Font) == "EnumItem", "unknown font name falls back to a real member")

	assert(pcall(function() lib:SetFont(Font.fromEnum(Enum.Font.SourceSans)) end), "Font value through SetFont")
	assert(lib.Font.Name == "SourceSans", "got " .. tostring(lib.Font.Name))

	assert(pcall(function() lib:SetFont(Enum.Font.Arcade) end), "EnumItem path intact")
	assert(lib.Font.Name == "Arcade", "Enum.Font member round trip")
end)

step("keybind engine", function()
	lib.ToggleKeybind = Enum.KeyCode.RightShift
	lib.KeybindFrame = lib.KeybindFrame or { Visible = true }
	lib.KeybindFrame.Visible = true
	local option = lib.Options.menukey or box:AddKeybind("menukey", { Name = "Menu", Mode = "Toggle", CurrentKeybind = "RightShift" })
	assert(option ~= nil, "menu keybind option")
	if option.SetMode then option:SetMode("Always") end
	-- Main: keypicker:SetMenuVisibility(bool) and keypicker:RunChanged(...)
	assert(type(option.SetMenuVisibility) == "function", "KeyPicker.SetMenuVisibility")
	option:SetMenuVisibility(false)
	option:SetMenuVisibility(true)
	assert(type(option.RunChanged) == "function", "KeyPicker.RunChanged")
	option:RunChanged(true, Enum.KeyCode.Q)
	lib:Toggle(true)
	lib:Toggle(false)
end)

step("multi dropdown value shape", function()
	local shapeBox = tab:AddLeftGroupbox("Multi shape", "list-checks")
	local picked = nil
	local dd = shapeBox:AddDropdown("MultiShapeDD", {
		Text = "Shape",
		Values = { "Kick", "Sky", "Fling" },
		Multi = true,
		AllowNull = true,
		Callback = function(value) picked = value end,
	})
	assert(type(dd.Value) == "table", "a multi dropdown starts with a table value")

	-- Main reads these as sets: targetMethods.Kick, tbl7.Auras["Sky"], and
	-- SelectedPlayers keyed by Player instances
	dd:SetValue({ Sky = true, Fling = true })
	assert(type(picked) == "table", "the callback receives a table")
	assert(picked.Sky == true and picked.Fling == true, "value must be keyed by the item")
	assert(picked[1] == nil, "value must not be an array, got #" .. tostring(#picked))
	assert(dd.Value.Sky == true, "the stored value matches")

	-- the shape it emits has to survive being fed back in (save files, SetValue)
	dd:SetValue(picked)
	assert(dd.Value.Sky == true and dd.Value.Fling == true, "SetValue round-trips the keyed shape")

	-- non-string keys (Player objects) must work too
	local who = Instance.new("Folder")
	who.Name = "TargetPlayer"
	local dd2 = shapeBox:AddDropdown("ObjectKeyDD", {
		Text = "Objects", Values = { who }, Multi = true, Callback = function() end,
	})
	dd2:SetValue({ [who] = true })
	assert(dd2.Value[who] == true, "multi dropdowns must support instance keys")

	-- dependency boxes have to notice membership in that shape
	local dep = shapeBox:AddDependencyBox()
	dep:AddToggle("DependentToggle", { Text = "Dependent", Default = false, Callback = function() end })
	dep:SetupDependencies({ { dd, "Sky" } })
	assert(dep.Visibility == true, "dependency met through a keyed multi value")
	local dep2 = shapeBox:AddDependencyBox()
	dep2:AddToggle("DependentToggle2", { Text = "Dependent2", Default = false, Callback = function() end })
	dep2:SetupDependencies({ { dd, "Kick" } })
	assert(dep2.Visibility == false, "unselected item must keep the dependency hidden")
end)

step("special player dropdowns are populated", function()
	local targetBox = tab:AddRightGroupbox("Choose players", "scan-face")
	local peer = MockAddPlayer("MockPeer")
	local dd = targetBox:AddDropdown("TargetPick", {
		Text = "Targets", SpecialType = "Player", ExcludeLocalPlayer = true, Multi = true,
		AllowNull = true, Callback = function() end,
	})
	local names = {}
	for _, player in ipairs(dd.Values) do names[tostring(player.Name)] = true end
	assert(#dd.Values >= 1, "SpecialType Player must fill values, got " .. #dd.Values)
	assert(names["Tester"] == nil, "ExcludeLocalPlayer must drop the local player")
	local keyed = true
	for _, player in ipairs(dd.Values) do
		if typeof(player) ~= "Instance" then keyed = false end
	end
	assert(keyed, "values must be the Player objects themselves")

	-- joining must refresh every special dropdown
	local joiner = MockAddPlayer("LateJoiner")
	local found = false
	for _, player in ipairs(dd.Values) do
		if player == joiner then found = true end
	end
	assert(found, "PlayerAdded must refresh the dropdown (values " .. #dd.Values .. ")")

	-- and selecting a Player must survive the round trip
	dd:SetValue({ [joiner] = true })
	assert(dd.Value[joiner] == true, "instance keys round-trip through a special dropdown")
end)

step("save/load contract", function()
	assert(lib.Toggles.WalkspeedToggle.Value ~= nil, "Toggle.Value")
	assert(lib.Options.WalkspeedSlider.Value ~= nil, "Slider.Value")
	assert(lib.Options.MethodDropdown.Value ~= nil, "Dropdown.Value")
	assert(typeof(lib.Options.FillColour.Value) == "Color3", "ColorPicker value")
	assert(lib.Options.FillColour.Transparency ~= nil, "ColorPicker transparency")
	assert(lib.Options.TestBind.Mode ~= nil, "KeyPicker mode")
	assert(lib.Options.TestBind.Value ~= nil, "KeyPicker value")
	assert(lib.Options.TestBind.Modifiers ~= nil, "KeyPicker modifiers")
	assert(lib.Options.TestBind.Toggled ~= nil, "KeyPicker toggled")
	assert(lib.Options.CustomText.Value ~= nil, "Input value")
	for index, element in pairs(lib.Options) do
		assert(type(index) == "string" and element.Type ~= nil, "options string-keyed with a Type")
	end
	assert(lib.Boxes ~= nil and lib.Keybinds ~= nil and lib.Registry ~= nil, "extra registries")
end)

step("unload", function()
	local ran = false
	lib:OnUnload(function() ran = true end)
	lib:Unload()
	assert(ran == true, "unload callbacks must run")
end)

print("LUAU DRIVER: " .. passed .. " passed, " .. failures .. " failed, " .. tostring(MockInstances and MockInstances() or "?") .. " instances")
if failures > 0 then error("[drive] " .. tostring(failures) .. " check(s) failed", 0) end
return failures
