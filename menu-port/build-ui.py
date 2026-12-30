#!/usr/bin/env python3
"""Generate menu-port/valkyrie-ui.lua from menu-port/valkyrie-core.lua.

valkyrie-core.lua is the interface layer He built in ana-menu.lua (lines 1-68 + 107-648,
with the obfuscated chunk that had been spliced into the middle of button() removed).
This script keeps that code intact and only injects what the port needs:

  * live color/font tracking        -> theme + font support (Library.Scheme, SetFont)
  * richer window handles           -> MainFrame/Sidebar/Content/footer, sidebar geometry
  * dialogs, dependency boxes, sub-tabs, key pickers, color pickers, labels, dividers
  * notification stack with sound + live description updates
  * keybind panel, draggable labels/buttons
"""
import io
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "valkyrie-core.lua")
DST = os.path.join(HERE, "valkyrie-ui.lua")


def sub(text, anchor, replacement):
    hits = text.count(anchor)
    if hits == 0:
        raise SystemExit("anchor not found:\n" + anchor[:300])
    if hits > 1:
        raise SystemExit("anchor not unique (%d matches):\n%s" % (hits, anchor[:300]))
    return text.replace(anchor, replacement, 1)


def replace_block(text, start_marker, close_marker, replacement):
    """Replace the span from start_marker through the first close_marker after it."""
    if text.count(start_marker) != 1:
        raise SystemExit("block start not unique (%d): %s" % (text.count(start_marker), start_marker[:120]))
    i = text.index(start_marker)
    j = text.find(close_marker, i)
    if j < 0:
        raise SystemExit("block end not found: " + close_marker[:120])
    return text[:i] + replacement + text[j + len(close_marker):]


def main():
    text = io.open(SRC, encoding="utf-8").read()

    # ============================================================ color/font tracking
    text = sub(
        text,
        """    local function make(className, properties, parent)
        local instance = Instance.new(className)
        for key, value in pairs(properties or {}) do instance[key] = value end
        instance.Parent = parent
        return instance
    end""",
        """    local colorBindings = {}
    local fontInstances = {}

    local function keyForColor(value)
        if typeof(value) ~= "Color3" then return nil end
        for key, base in pairs(colors) do
            if base == value then return key end
        end
        return nil
    end

    local function trackInstance(instance, properties)
        local bound
        for property, value in pairs(properties or {}) do
            local colorKey = keyForColor(value)
            if colorKey then
                bound = bound or {}
                bound[property] = colorKey
            end
            if property == "Font" or property == "FontFace" then
                fontInstances[instance] = true
            end
        end
        if bound then colorBindings[instance] = bound end
    end

    local function isAlive(instance)
        if instance == nil then return false end
        return pcall(function() return instance.Name end) and true or false
    end

    local function make(className, properties, parent)
        local instance = Instance.new(className)
        for key, value in pairs(properties or {}) do instance[key] = value end
        trackInstance(instance, properties)
        instance.Parent = parent
        return instance
    end""",
    )

    text = sub(
        text,
        """    local function callback(options, ...)""",
        """    api.Colors = colors
    api.FontFace = nil
    api.Toggled = true
    api.ActiveDialog = nil

    function api:RefreshFonts()
        local face = api.FontFace
        if face == nil then return end
        for instance in pairs(fontInstances) do
            if not isAlive(instance) then
                fontInstances[instance] = nil
            else
                pcall(function() instance.FontFace = face end)
            end
        end
    end

    function api:RefreshColors()
        for instance, bound in pairs(colorBindings) do
            if not isAlive(instance) then
                colorBindings[instance] = nil
            else
                for property, key in pairs(bound) do
                    pcall(function() instance[property] = colors[key] end)
                end
            end
        end
    end

    function api:SetColors(values)
        for key, value in pairs(values or {}) do
            if value ~= nil then colors[key] = value end
        end
        api:RefreshColors()
    end

    function api:SetFont(face)
        if face ~= nil then api.FontFace = face end
        api:RefreshFonts()
    end

    function api:GetScreen() return screen end
    function api:GetMain() return main end

    local function callback(options, ...)""",
    )

    # ======================================================================== Notify
    text = sub(
        text,
        """    function api:Notify(options)
        if not screen or not screen.Parent then return end
        options = options or {}
        local note = make("Frame", {
            AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -12),
            Size = UDim2.fromOffset(300, 56), BackgroundColor3 = colors.panel, BorderSizePixel = 0,
            ZIndex = 20,
        }, screen)
        round(note, 7)
        outline(note)
        local heading = text(note, options.Title or "VALKYRIE", 14, colors.silver)
        heading.Position, heading.Size, heading.ZIndex = UDim2.fromOffset(10, 5), UDim2.new(1, -20, 0, 19), 21
        local body = text(note, options.Content or "", 12, colors.muted)
        body.Position, body.Size, body.ZIndex = UDim2.fromOffset(10, 25), UDim2.new(1, -20, 0, 24), 21
        task.delay(math.max(tonumber(options.Duration) or 3, 0), function()
            if note.Parent then note:Destroy() end
        end)
    end""",
        """    local notifyStack, notifyEntries = nil, {}
    -- One row per notice, written like a log line: [tag] text, with a fuse bar under it
    -- that drains over its lifetime.  Every row carries an explicit pixel height and every
    -- child is placed in pixels: a parent with AutomaticSize plus scale-sized children is a
    -- layout feedback loop that once turned a single toast into a full-screen column.
    local NOTIFY_WIDTH, NOTIFY_MAX = 340, 6
    local NOTIFY_ROW, NOTIFY_TAIL, NOTIFY_CHARS = 26, 13, 37
    local notifyLevels = {
        ok = Color3.fromRGB(74, 214, 138),
        warn = Color3.fromRGB(255, 196, 96),
        fail = Color3.fromRGB(255, 108, 132),
        loop = Color3.fromRGB(150, 240, 210),
        note = Color3.fromRGB(0, 229, 255),
    }
    local function notifyLevel(raw)
        local key = string.lower(tostring(raw or ""))
        if key:find("fail") or key:find("error") or key:find("denied") or key:find("block")
            or key:find("kick") or key:find("boot") or key:find("cannot") or key:find("unable") then
            return "fail"
        elseif key:find("warn") or key:find("caut") or key:find("unsafe") or key:find("beta")
            or key:find("cooldown") or key:find("missing") then
            return "warn"
        elseif key:find("saved") or key:find("loaded") or key:find("ready") or key:find("done")
            or key:find("success") or key:find("added") or key:find("joined") then
            return "ok"
        elseif key:find("loop") or key:find("auto") or key:find("scan") or key:find("watch")
            or key:find("run") or key:find("wait") then
            return "loop"
        end
        return "note"
    end
    local function notifyTag(raw)
        local token = string.lower(tostring(raw or ""))
        token = token:gsub("[^%w%s%-]", ""):gsub("%s+", "-"):gsub("%-+", "-")
        token = token:gsub("^%-", ""):gsub("%-$", "")
        if #token > 12 then token = string.sub(token, 1, 12) end
        if token == "" then token = "note" end
        return "[" .. token .. "]"
    end
    local function notifyBody(options)
        local value = tostring(options.Content or options.Description or options.Text
            or options.Message or options.Title or "")
        value = value:gsub("[%c]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return value
    end
    local function notifyHeight(body)
        if #body > NOTIFY_CHARS then return NOTIFY_ROW + NOTIFY_TAIL end
        return NOTIFY_ROW
    end

    local function relayout()
        if not notifyStack then return end
        local offset = 0
        for index = #notifyEntries, 1, -1 do
            local entry = notifyEntries[index]
            if entry.row and entry.row.Parent then
                entry.row.Position = UDim2.fromOffset(0, -offset)
                offset = offset + entry.height + 5
            end
        end
        notifyStack.Size = UDim2.fromOffset(NOTIFY_WIDTH, math.max(0, offset - 5))
    end

    local function notifyRoot()
        if not screen or not screen.Parent then return nil end
        if notifyStack and notifyStack.Parent then return notifyStack end
        notifyStack = make("Frame", {
            Name = "NotifyStack", BackgroundTransparency = 1, BorderSizePixel = 0,
            AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16),
            Size = UDim2.fromOffset(NOTIFY_WIDTH, 0), ZIndex = 20,
        }, screen)
        return notifyStack
    end

    function api:Notify(options)
        options = type(options) == "table" and options or {}
        local root = notifyRoot()
        if not root then return nil end

        local duration = math.clamp(tonumber(options.Time or options.Duration) or 4, 1, 20)
        local level = notifyLevel(options.Kind or options.Type or options.Title)
        local accent = notifyLevels[level]
        local tag = notifyTag(options.Kind or options.Type or options.Title or "note")
        local body = notifyBody(options)
        local height = notifyHeight(body)

        while #notifyEntries >= NOTIFY_MAX do notifyEntries[1].dismiss() end

        local entry = { height = height, dismissed = false }
        local row = make("Frame", {
            Name = "NotifyLine", BackgroundColor3 = colors.panel, BorderSizePixel = 0,
            AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(NOTIFY_WIDTH, height), LayoutOrder = #notifyEntries + 1, ZIndex = 21,
        }, root)
        entry.row = row
        round(row, 5)
        outline(row).ZIndex = 22

        local stripe = make("Frame", {
            Name = "Level", BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 22,
            Position = UDim2.fromOffset(3, 6), Size = UDim2.fromOffset(3, height - 12),
        }, row)
        round(stripe, 2)

        local tagLabel = text(row, tag, 11, accent)
        tagLabel.Font = Enum.Font.GothamMedium
        tagLabel.TextXAlignment = Enum.TextXAlignment.Left
        tagLabel.Position, tagLabel.Size, tagLabel.ZIndex = UDim2.fromOffset(12, 4), UDim2.fromOffset(94, 18), 22
        tagLabel.TextTruncate = Enum.TextTruncate.AtEnd

        local bodyLabel = text(row, string.upper(string.sub(body, 1, NOTIFY_CHARS)), 11, colors.silver)
        bodyLabel.Font = Enum.Font.GothamMedium
        bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
        bodyLabel.Position, bodyLabel.Size, bodyLabel.ZIndex = UDim2.fromOffset(110, 4), UDim2.fromOffset(216, 18), 22
        bodyLabel.TextTruncate = Enum.TextTruncate.AtEnd

        local tailLabel = nil
        if height > NOTIFY_ROW then
            tailLabel = text(row, string.sub(body, NOTIFY_CHARS + 1, NOTIFY_CHARS * 2), 11, colors.muted)
            tailLabel.Font = Enum.Font.Gotham
            tailLabel.TextXAlignment = Enum.TextXAlignment.Left
            tailLabel.Position = UDim2.fromOffset(110, NOTIFY_ROW - 2)
            tailLabel.Size = UDim2.fromOffset(216, NOTIFY_TAIL - 2)
            tailLabel.ZIndex = 22
            tailLabel.TextTruncate = Enum.TextTruncate.AtEnd
        end

        local fuse = make("Frame", {
            Name = "Fuse", BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 23,
            Position = UDim2.fromOffset(0, height - 2), Size = UDim2.fromOffset(NOTIFY_WIDTH, 2),
        }, row)

        table.insert(notifyEntries, entry)
        relayout()

        local soundId = options.SoundId
        if soundId ~= nil and tostring(soundId) ~= "" and tostring(soundId) ~= "false" then
            local digits = string.match(tostring(soundId), "%d+")
            if digits then
                pcall(function()
                    local sound = Instance.new("Sound")
                    sound.SoundId = "rbxassetid://" .. digits
                    sound.Volume = math.clamp((tonumber(options.Volume) or 3) / 10, 0, 1)
                    sound.Parent = row
                    sound:Play()
                    task.delay(8, function() if sound.Parent then sound:Destroy() end end)
                end)
            end
        end

        local handle = { Frame = row, Level = level }

        local function repaint()
            bodyLabel.Text = string.upper(string.sub(body, 1, NOTIFY_CHARS))
            if tailLabel then
                tailLabel.Text = string.sub(body, NOTIFY_CHARS + 1, NOTIFY_CHARS * 2)
            end
        end

        -- reachable both as a method (note:ChangeDescription("txt")) and as a plain function:
        -- the first argument is only the object when it is the handle itself
        local function setBody(self, value)
            if self ~= handle then value = self end
            if entry.dismissed then return end
            body = notifyBody({ Content = value })
            local nextHeight = notifyHeight(body)
            if nextHeight ~= entry.height then
                if nextHeight > NOTIFY_ROW and not tailLabel then
                    tailLabel = text(row, "", 11, colors.muted)
                    tailLabel.Font = Enum.Font.Gotham
                    tailLabel.TextXAlignment = Enum.TextXAlignment.Left
                    tailLabel.Position = UDim2.fromOffset(110, NOTIFY_ROW - 2)
                    tailLabel.Size = UDim2.fromOffset(216, NOTIFY_TAIL - 2)
                    tailLabel.ZIndex = 22
                    tailLabel.TextTruncate = Enum.TextTruncate.AtEnd
                end
                entry.height = nextHeight
                row.Size = UDim2.fromOffset(NOTIFY_WIDTH, nextHeight)
                stripe.Size = UDim2.fromOffset(3, nextHeight - 12)
                fuse.Position = UDim2.fromOffset(0, nextHeight - 2)
                relayout()
            end
            repaint()
        end

        local function setTag(self, value)
            if self ~= handle then value = self end
            if entry.dismissed then return end
            level = notifyLevel(value)
            accent = notifyLevels[level]
            tag = notifyTag(value)
            tagLabel.Text = tag
            tagLabel.TextColor3 = accent
            stripe.BackgroundColor3 = accent
            fuse.BackgroundColor3 = accent
        end

        function entry:Dismiss()
            if entry.dismissed then return end
            entry.dismissed = true
            local index = table.find(notifyEntries, entry)
            if index then table.remove(notifyEntries, index) end
            relayout()
            pcall(function() row:Destroy() end)
        end
        entry.dismiss = entry.Dismiss
        entry.Destroy = entry.Dismiss

        -- the handle mirrors the notify object the consumers already talk to
        handle.Dismiss = entry.Dismiss
        handle.Destroy = entry.Dismiss
        handle.ChangeTitle = setTag
        handle.SetTitle = setTag
        handle.ChangeDescription = setBody
        handle.SetDescription = setBody
        handle.ChangeStep = function() end
        handle.Resize = function() setBody(handle, body) end
        handle.Duration = duration
        handle.Time = duration
        setmetatable(handle, { __index = function(_, key)
            if key == "Title" then return tag end
            if key == "Description" or key == "Text" or key == "Content" then return body end
            if key == "Destroyed" then return entry.dismissed end
            return nil
        end, __newindex = function(self, key, value)
            if key == "Title" then setTag(value) return end
            if key == "Description" or key == "Text" or key == "Content" then setBody(value) return end
            rawset(self, key, value)
        end })

        if options.Persist ~= true then
            task.delay(duration, entry.Dismiss)
        end
        return handle
    end""",
    )

    # =================================================== window-scope geometry helpers
    text = sub(
        text,
        """        local pages, order, firstPage = {}, 0, nil""",
        """        local sidebarWidth = 170
        local footerHeight = 22
        -- the row captions the sidebar search matches against.  they cannot live on the row
        -- instances themselves: Roblox rejects a member an instance does not have.
        local searchCaptions = setmetatable({}, { __mode = "k" })
        local pages, order, firstPage = {}, 0, nil""",
    )
    text = sub(
        text,
        """            local columns, layouts = {}, {}

            local function logicalHeight(layout)
                return math.ceil(layout.AbsoluteContentSize.Y / math.max(scale.Scale, 0.001) - 0.000001)
            end
            local function updateCanvas()""",
        """            local columns, layouts, groups = {}, {}, {}
            local logicalHeight = window.logicalHeight
            local function updateCanvas()""",
    )
    text = sub(
        text,
        """        local window = {}
        function window:Home() if firstPage then show(firstPage) end end""",
        """        local window = {}
        function window.logicalHeight(layout)
            return math.ceil(layout.AbsoluteContentSize.Y / math.max(scale.Scale, 0.001) - 0.000001)
        end
        local footer = text(main, "", 11, colors.muted)
        footer.Font = Enum.Font.Gotham
        footer.TextTransparency = 0.2
        local function applyGeometry()
            sidebar.Size = UDim2.new(0, sidebarWidth, 1, -38)
            content.Position = UDim2.fromOffset(sidebarWidth, 38)
            content.Size = UDim2.new(1, -sidebarWidth, 1, -38 - footerHeight)
            footer.Position = UDim2.new(0, sidebarWidth + 12, 1, -20)
            footer.Size = UDim2.new(1, -sidebarWidth - 24, 0, 16)
        end
        applyGeometry()
        function window:Home() if firstPage then show(firstPage) end end""",
    )

    # ================================================== tab: host + group bookkeeping
    text = sub(
        text,
        """            local tab, nextOrder, sectionOrder, group = {}, 0, 0, nil""",
        """            local tab, nextOrder, sectionOrder, group, host = {}, 0, 0, nil, nil""",
    )
    text = sub(
        text,
        """                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                return group""",
        """                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                table.insert(groups, { frame = thisGroup, resize = resizeGroup })
                return group""",
    )
    text = sub(
        text,
        """            local function currentGroup() return group or createGroup("General") end""",
        """            local function currentGroup() return host or group or createGroup("General") end""",
    )

    # ==================================================== existing elements: handles
    text = sub(
        text,
        """            function tab:Toggle(config)
                config = config or {}
                local frame = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)""",
        """            function tab:Toggle(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)""",
    )
    text = sub(
        text,
        """                switch.Activated:Connect(function() control:Set(not value) end)
                switch.MouseLeave:Connect(render)
                render()
                return control""",
        """                switch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Set(not value)
                end)
                switch.MouseLeave:Connect(render)
                render()
                control.Frame, control.TitleLabel, control.Switch = frame, label, switch
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    switch.Active = not self.Disabled
                    switch.BackgroundTransparency = self.Disabled and 0.55 or 0
                    render()
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                return control""",
    )

    text = sub(
        text,
        """                local frame = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28)""",
        """                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28)""",
    )
    text = sub(
        text,
        """                local value = min
                local control = {}
                function control:Set(v, silent)
                    local number = tonumber(v)
                    if not number or number ~= number or number == math.huge or number == -math.huge then return end
                    number = math.clamp(number, min, max)
                    value = math.clamp(min + math.floor((number - min) / step + 0.5) * step, min, max)
                    value = tonumber(string.format("%.6f", value))
                    box.Text = tostring(value)
                    fill.Size = UDim2.fromScale(max == min and 0 or (value - min) / (max - min), 1)
                    if not silent then callback(config, value) end
                end""",
        """                local value = min
                local control = { Bounds = { Min = min, Max = max, Step = step } }
                function control:Set(v, silent)
                    local number = tonumber(v)
                    if not number or number ~= number or number == math.huge or number == -math.huge then return end
                    local bounds = control.Bounds
                    local low, high = tonumber(bounds.Min) or min, tonumber(bounds.Max) or max
                    if high < low then low, high = high, low end
                    local grid = tonumber(bounds.Step) or step
                    if not grid or grid <= 0 then grid = 1 end
                    number = math.clamp(number, low, high)
                    value = math.clamp(low + math.floor((number - low) / grid + 0.5) * grid, low, high)
                    value = tonumber(string.format("%.6f", value))
                    box.Text = tostring(value)
                    fill.Size = UDim2.fromScale(high == low and 0 or math.clamp((value - low) / (high - low), 0, 1), 1)
                    if not silent then callback(config, value) end
                end""",
    )
    text = sub(
        text,
        """                local function update(x)
                    if bar.AbsoluteSize.X > 0 then control:Set(min + math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1) * (max - min)) end
                end""",
        """                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        local bounds = control.Bounds
                        local low, high = tonumber(bounds.Min) or min, tonumber(bounds.Max) or max
                        if high < low then low, high = high, low end
                        control:Set(low + math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1) * (high - low))
                    end
                end""",
    )
    text = sub(
        text,
        """                local initial = spec.Default
                if initial == nil and type(config.Value) ~= "table" then initial = config.Value end
                control:Set(initial == nil and min or initial, true)
                return control""",
        """                box:GetPropertyChangedSignal("Text"):Connect(function()
                    if not box:IsFocused() then
                        local typed = tonumber(box.Text)
                        if typed and math.abs(typed - value) > 0.0000001 then control:Set(typed) end
                    end
                end)
                control.Frame, control.TitleLabel, control.Box, control.Bar = frame, label, box, bar
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    bar.Active = not self.Disabled
                    box.Active = not self.Disabled
                    bar.BackgroundTransparency = self.Disabled and 0.6 or 0
                    box.TextTransparency = self.Disabled and 0.5 or 0
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                function control:SetMin(value2) control.Bounds.Min = tonumber(value2) or control.Bounds.Min end
                function control:SetMax(value2) control.Bounds.Max = tonumber(value2) or control.Bounds.Max end
                local initial = spec.Default
                if initial == nil and type(config.Value) ~= "table" then initial = config.Value end
                control:Set(initial == nil and min or initial, true)
                return control""",
    )

    text = sub(
        text,
        """                choice.Activated:Connect(function() list.Visible = not list.Visible end)
                control:Refresh(config.Values)
                render()
                return control""",
        """                choice.Activated:Connect(function()
                    if control.Disabled then return end
                    list.Visible = not list.Visible
                end)
                control:Refresh(config.Values)
                render()
                control.Frame, control.TitleLabel, control.Choice, control.List = outer, label, choice, list
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    choice.Active = not self.Disabled
                    choice.BackgroundTransparency = self.Disabled and 0.55 or 0
                end
                function control:SetVisible(state) outer.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                function control:AddValues(additions)
                    local merged = {}
                    for _, item in ipairs(values) do table.insert(merged, item) end
                    for _, item in ipairs(additions or {}) do
                        if not table.find(merged, item) then table.insert(merged, item) end
                    end
                    control:Refresh(merged)
                end
                return control""",
    )

    text = sub(
        text,
        """            function tab:Input(config)
                config = config or {}
                local frame = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 0.49)""",
        """            function tab:Input(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 0.49)""",
    )
    text = sub(
        text,
        """                box.FocusLost:Connect(function() control:Set(box.Text) end)
                control:Set(value, true)
                return control""",
        """                box.FocusLost:Connect(function() control:Set(box.Text) end)
                box:GetPropertyChangedSignal("Text"):Connect(function()
                    if not box:IsFocused() and box.Text ~= value then control:Set(box.Text) end
                end)
                control:Set(value, true)
                control.Frame, control.TitleLabel, control.Box = frame, label, box
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    box.Active = not self.Disabled
                    box.BackgroundTransparency = self.Disabled and 0.5 or 0
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                function control:SetPlaceholder(text2) box.PlaceholderText = tostring(text2 or "") end
                return control""",
    )

    text = sub(
        text,
        """                b.Activated:Connect(function() callback(config) end)
                return { SetText = function(_, value) label.Text = tostring(value) end }""",
        """                local control = { Frame = b, TitleLabel = label, Disabled = false }
                function control:SetText(value) label.Text = tostring(value) end
                function control:SetVisible(state) b.Visible = state and true or false end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    b.Active = not control.Disabled
                    b.BackgroundTransparency = control.Disabled and 0.55 or 0
                end
                b.Activated:Connect(function()
                    if control.Disabled then return end
                    callback(config)
                end)
                return control""",
    )

    # ============================================ new tab elements (label, divider...)
    text = sub(
        text,
        """            function tab:Notice(config)""",
        """            local function createStacked(parent, open, onResize)
                local frame = nextItem(make("Frame", {
                    BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true,
                }, parent), 0)
                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, frame)
                local entry = { Frame = frame, Layout = layout, open = open ~= false }
                function entry:Resize()
                    frame.Size = UDim2.new(1, 0, 0, entry.open and logicalHeight(layout) or 0)
                    if onResize then pcall(onResize) end
                end
                function entry:SetOpen(state)
                    self.open = state and true or false
                    self:Resize()
                end
                function entry:SetVisible(state) entry:SetOpen(state) end
                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                    if entry.open then entry:Resize() end
                end)
                entry:Resize()
                return entry
            end

            function tab:SetHost(frame) host = frame end
            function tab:GetHost() return host end
            function tab:GetGroup() return currentGroup() end
            function tab:Invalidate()
                for _, entry in ipairs(groups) do pcall(entry.resize) end
                updateCanvas()
            end

            function tab:Label(config)
                config = config or {}
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), 22)
                local label, layout = textStack(frame, config, 1, false)
                local resize = fitRow(frame, layout, 22, 8)
                resize()
                return {
                    Frame = frame, TitleLabel = label,
                    SetText = function(self, value) label.Text = tostring(value or "") resize() end,
                    SetVisible = function(self, value) frame.Visible = value and true or false end,
                }
            end

            function tab:Divider(config)
                config = config or {}
                local caption = config.Title or config.Text
                local hasCaption = typeof(caption) == "string" and caption ~= ""
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), hasCaption and 28 or 14)
                if hasCaption then
                    local label = text(frame, caption, 11, colors.muted)
                    label.Position, label.Size = UDim2.fromOffset(2, 0), UDim2.new(1, -4, 0, 16)
                end
                local line = make("Frame", {
                    BackgroundColor3 = colors.border, BorderSizePixel = 0,
                    Position = hasCaption and UDim2.new(0, 2, 0, 20) or UDim2.new(0, 2, 0.5, 0),
                    Size = UDim2.new(1, -4, 0, 1),
                }, frame)
                return {
                    Frame = frame, Line = line,
                    SetVisible = function(self, value) frame.Visible = value and true or false end,
                }
            end

            function tab:DependencyBox(config)
                config = config or {}
                local entry = createStacked(currentGroup(), config.Open)
                return {
                    Frame = entry.Frame,
                    SetVisible = function(self, value) entry:SetOpen(value) end,
                    Refresh = function() entry:Resize() end,
                }
            end

            function tab:Subtabs(config)
                config = config or {}
                local section = createGroup(config.Title or "Tabs")
                local bar = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, section), 30)
                make("UIListLayout", {
                    SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4),
                    FillDirection = Enum.FillDirection.Horizontal,
                }, bar)
                local stage = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, section), 0)
                local stageLayout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, stage)
                local pages2, chips, count = {}, {}, 0
                local function restage()
                    stage.Size = UDim2.new(1, 0, 0, logicalHeight(stageLayout))
                end
                stageLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(restage)
                local function showPage(index)
                    for position, page in ipairs(pages2) do
                        page:SetOpen(position == index)
                        local chip = chips[position]
                        chip.BackgroundColor3 = position == index and colors.hover or colors.card
                        chip.TextColor3 = position == index and colors.silver or colors.muted
                    end
                    restage()
                end
                local host2 = {}
                function host2:AddTab(titleText)
                    count = count + 1
                    local index = count
                    local caption = tostring(titleText or ("Tab " .. index))
                    local chip = button(bar, caption)
                    chip.LayoutOrder, chip.TextSize = index, 12
                    chip.Size = UDim2.new(0, math.max(64, 16 + #caption * 7), 0, 24)
                    table.insert(chips, chip)
                    chip.Activated:Connect(function() showPage(index) end)
                    local page = createStacked(stage, index == 1, restage)
                    page.Frame.LayoutOrder = index
                    table.insert(pages2, page)
                    if index == 1 then showPage(1) end
                    return page
                end
                return host2
            end

            function tab:Notice(config)""",
    )

    # ================================================ key picker + color picker rows
    text = sub(
        text,
        """            return tab
        end""",
        """            function tab:KeyPicker(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)
                local chip = button(frame, "")
                chip.AnchorPoint, chip.Position, chip.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.fromOffset(104, 24)
                chip.TextSize = 12
                local control = { Frame = frame, TitleLabel = label, Chip = chip, Display = "None" }
                local listening, active = false, false
                local function paint()
                    if listening then
                        chip.Text = "[ press key... ]"
                        chip.BackgroundColor3 = colors.hover
                        chip.TextColor3 = colors.silver
                    else
                        chip.Text = tostring(control.Display or "None")
                        chip.BackgroundColor3 = active and colors.hover or colors.recess
                        chip.TextColor3 = control.Disabled and colors.muted or colors.text
                    end
                    chip.BackgroundTransparency = control.Disabled and 0.5 or 0
                end
                function control:SetText(value)
                    control.Display = tostring(value or "None")
                    paint()
                end
                function control:SetListening(state) listening = state and true or false; paint() end
                function control:SetActive(state)
                    if listening then return end
                    active = state and true or false
                    paint()
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    chip.Active = not control.Disabled
                    paint()
                end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                chip.Activated:Connect(function()
                    if control.Disabled then return end
                    if type(config.OnPress) == "function" then
                        local ok, err = pcall(config.OnPress)
                        if not ok then warn("[VALKYRIE UI] " .. tostring(config.Title) .. ": " .. tostring(err)) end
                    end
                end)
                pcall(function()
                    chip.MouseButton2Click:Connect(function()
                        if control.Disabled then return end
                        if type(config.OnSecondary) == "function" then pcall(config.OnSecondary) end
                    end)
                end)
                paint()
                return control
            end

            local function dragBar(parent, sequence, onValue, orderValue)
                local holder = make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 20) }, parent)
                holder.LayoutOrder = (orderValue or 1) * 10 + 1
                local bar = button(holder, "")
                bar.BackgroundColor3 = colors.recess
                bar.AnchorPoint, bar.Position, bar.Size = Vector2.new(0, 0.5), UDim2.new(0, 50, 0.5, 0), UDim2.new(1, -54, 0, 18)
                local gradient
                if sequence then
                    gradient = make("UIGradient", { Rotation = 0 }, bar)
                    gradient.Color = sequence
                end
                local knob = make("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = colors.silver, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(5, 14), Position = UDim2.new(0, 0, 0.5, 0),
                }, bar)
                round(knob, 2)
                local stroke = outline(knob)
                stroke.Color = Color3.fromRGB(15, 15, 15)
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        onValue(math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1))
                    end
                end
                bar.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        activeSlider = { input = input, update = update }
                        update(input.Position.X)
                    end
                end)
                return {
                    Bar = bar, Gradient = gradient,
                    Update = function(x) update(x) end,
                    Place = function(t) knob.Position = UDim2.new(math.clamp(t, 0, 1), 0, 0.5, 0) end,
                }
            end

            function tab:ColorPicker(config)
                config = config or {}
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), 30)
                local label = text(frame, tostring(config.Title or "Color"), 13)
                label.Position, label.Size = UDim2.fromOffset(4, 6), UDim2.new(1, -60, 0, 18)
                local swatch = button(frame, "")
                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.fromOffset(32, 22)
                local editor = make("Frame", {
                    BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, -8, 0, 0),
                    AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2,
                }, frame)
                editor.Position = UDim2.new(0, 4, 0, 32)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, editor)

                local hue, sat, vib, alpha = 1, 1, 1, 1
                local rainbow = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
                    ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 255, 0)),
                    ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
                    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(0, 255, 255)),
                    ColorSequenceKeypoint.new(0.66, Color3.fromRGB(0, 0, 255)),
                    ColorSequenceKeypoint.new(0.83, Color3.fromRGB(255, 0, 255)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
                })

                local control = { Frame = frame, Swatch = swatch, Editor = editor, Channels = {} }
                local function rampSat()
                    return ColorSequence.new(Color3.fromHSV(hue, 0, 1), Color3.fromHSV(hue, 1, 1))
                end
                local function rampVib()
                    return ColorSequence.new(Color3.new(0, 0, 0), Color3.fromHSV(hue, sat, 1))
                end
                local function syncRamps()
                    if control.Channels.sat and control.Channels.sat.Gradient then
                        control.Channels.sat.Gradient.Color = rampSat()
                    end
                    if control.Channels.vib and control.Channels.vib.Gradient then
                        control.Channels.vib.Gradient.Color = rampVib()
                    end
                end
                local function emit()
                    swatch.BackgroundColor3 = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundTransparency = 1 - alpha
                    if type(config.Callback) == "function" then
                        local ok, err = pcall(config.Callback, Color3.fromHSV(hue, sat, vib), 1 - alpha)
                        if not ok then warn("[VALKYRIE UI] " .. tostring(config.Title) .. ": " .. tostring(err)) end
                    end
                end
                function control:GetColor() return Color3.fromHSV(hue, sat, vib) end
                function control:GetTransparency() return 1 - alpha end
                local function caption(textValue, orderValue)
                    local tag = text(editor, textValue, 10, colors.muted)
                    tag.LayoutOrder = orderValue * 10
                    tag.Size = UDim2.new(1, 0, 0, 14)
                end
                caption("Hue", 1)
                control.Channels.hue = dragBar(editor, rainbow, function(t) hue = t; syncRamps(); emit() end, 1)
                caption("Sat", 2)
                control.Channels.sat = dragBar(editor, rampSat(), function(t) sat = t; syncRamps(); emit() end, 2)
                caption("Val", 3)
                control.Channels.vib = dragBar(editor, rampVib(), function(t) vib = t; emit() end, 3)
                caption("Alpha", 4)
                control.Channels.alpha = dragBar(editor, ColorSequence.new(Color3.fromRGB(235, 225, 225), Color3.fromRGB(20, 20, 20)), function(t) alpha = t; emit() end, 4)

                function control:Open(state)
                    editor.Visible = state == nil and not editor.Visible or (state and true or false)
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and 128 or 30)
                    tab:Invalidate()
                end
                function control:SetColor(color, transparency)
                    if typeof(color) == "Color3" then
                        hue, sat, vib = color:ToHSV()
                    end
                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    control.Channels.hue.Place(hue)
                    control.Channels.sat.Place(sat)
                    control.Channels.vib.Place(vib)
                    control.Channels.alpha.Place(alpha)
                    syncRamps()
                    swatch.BackgroundColor3 = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundTransparency = 1 - alpha
                    emit()
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    swatch.Active = not control.Disabled
                end
                function control:SetTitle(newText) label.Text = tostring(newText or "") end
                swatch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open()
                end)
                control:SetColor(config.Value or Color3.fromRGB(255, 255, 255), config.Transparency or 0)
                return control
            end

            return tab
        end""",
    )

    # ============================================================== window extra api
    text = sub(
        text,
        """        local function setVisible(visible)
            main.Visible = visible
            reopen.Visible = not visible
        end""",
        """        local function setVisible(visible)
            main.Visible = visible
            reopen.Visible = not visible
            api.Toggled = visible
            if type(api.OnVisibility) == "function" then
                local ok, err = pcall(api.OnVisibility, visible)
                if not ok then warn("[VALKYRIE UI] visibility hook: " .. tostring(err)) end
            end
        end""",
    )
    text = sub(
        text,
        """        trackConn(UserInputService.InputBegan:Connect(function(input, processed)
            if not processed and not UserInputService:GetFocusedTextBox()
                and (input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert) then
                setVisible(not main.Visible)
            end
        end))""",
        """        trackConn(UserInputService.InputBegan:Connect(function(input, processed)
            if processed or UserInputService:GetFocusedTextBox() then return end
            if api.ToggleKeybind ~= nil then
                if not (input.KeyCode == api.ToggleKeybind) then return end
            elseif not (input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert) then
                return
            end
            setVisible(not main.Visible)
        end))""",
    )
    text = sub(
        text,
        """        return window
    end
    return api""",
        """        local dialogCount = 0
        function window:Dialog(config)
            config = config or {}
            dialogCount = dialogCount + 1
            local overlay = make("TextButton", {
                Name = "Dialog" .. dialogCount, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1,
                BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Text = "", AutoButtonColor = false,
                ZIndex = 900, Active = true,
            }, main)
            pcall(function()
                TweenService:Create(overlay, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.45 }):Play()
            end)
            local panel = make("Frame", {
                Name = "DialogPanel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
                Size = UDim2.fromOffset(380, 120), BackgroundColor3 = colors.window, BorderSizePixel = 0, ZIndex = 901,
            }, overlay)
            round(panel, 9)
            local panelStroke = outline(panel)
            panelStroke.Color = colors.accent
            panelStroke.Transparency = 0.25
            local stack = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, panel)
            local panelPadding = make("UIPadding", {}, panel)
            panelPadding.PaddingTop, panelPadding.PaddingBottom = UDim.new(0, 14), UDim.new(0, 14)
            panelPadding.PaddingLeft, panelPadding.PaddingRight = UDim.new(0, 14), UDim.new(0, 14)
            local heading = text(panel, config.Title or "Dialog", 15, colors.silver)
            heading.Font = Enum.Font.GothamBold
            heading.LayoutOrder, heading.Size, heading.ZIndex = 1, UDim2.new(1, 0, 0, 0), 902
            heading.AutomaticSize, heading.TextWrapped, heading.TextTruncate = Enum.AutomaticSize.Y, true, Enum.TextTruncate.None
            local body = text(panel, config.Description or "", 12, colors.muted)
            body.LayoutOrder, body.Size, body.ZIndex = 2, UDim2.new(1, 0, 0, 0), 902
            body.AutomaticSize, body.TextWrapped, body.TextTruncate = Enum.AutomaticSize.Y, true, Enum.TextTruncate.None
            local footerRow = make("Frame", {
                BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 3, ZIndex = 902,
            }, panel)
            make("UIListLayout", {
                SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6),
                FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
            }, footerRow)

            local handle = { Panel = panel, Buttons = {}, Destroyed = false, Overlay = overlay }
            local function resize()
                panel.Size = UDim2.fromOffset(380, math.max(110, window.logicalHeight(stack) + 30))
            end
            stack:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resize)

            function handle:AddFooterButton(idx, info)
                handle:RemoveFooterButton(idx)
                info = info or {}
                local caption = tostring(info.Title or "OK")
                local btn = button(footerRow, caption)
                btn.ZIndex = 903
                btn.TextSize = 12
                btn.LayoutOrder = tonumber(info.Order) or 10
                btn.Size = UDim2.fromOffset(math.max(64, 18 + #caption * 7), 28)
                if string.lower(tostring(info.Variant or "")) == "destructive" then
                    btn.BackgroundColor3 = Color3.fromRGB(92, 22, 28)
                    btn.TextColor3 = Color3.fromRGB(255, 214, 214)
                end
                btn.Activated:Connect(function()
                    if not btn.Active then return end
                    local action = info.Callback or info.Func
                    if type(action) == "function" then
                        local ok, err = pcall(action, handle)
                        if not ok then warn("[VALKYRIE UI] dialog button: " .. tostring(err)) end
                    end
                    if config.AutoDismiss ~= false then handle:Dismiss() end
                end)
                handle.Buttons[idx] = btn
                resize()
                return btn
            end

            function handle:RemoveFooterButton(idx)
                local existing = handle.Buttons[idx]
                if existing then
                    pcall(function() existing:Destroy() end)
                    handle.Buttons[idx] = nil
                end
            end

            function handle:SetButtonDisabled(idx, disabled)
                local btn = handle.Buttons[idx]
                if btn then
                    btn.Active = not (disabled and true or false)
                    btn.BackgroundTransparency = disabled and 0.55 or 0
                end
            end

            function handle:SetButtonOrder(idx, orderValue)
                local btn = handle.Buttons[idx]
                if btn then btn.LayoutOrder = tonumber(orderValue) or btn.LayoutOrder end
            end

            function handle:SetTitle(value) heading.Text = tostring(value or "") resize() end
            function handle:GetTitle() return heading.Text end
            function handle:SetDescription(value) body.Text = tostring(value or "") resize() end
            function handle:GetDescription() return body.Text end
            function handle:ChangeDescription(value) handle:SetDescription(value) end
            function handle:Resize() resize() end
            function handle:Dismiss()
                if handle.Destroyed then return end
                handle.Destroyed = true
                if api.ActiveDialog == handle then api.ActiveDialog = nil end
                pcall(function()
                    TweenService:Create(overlay, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
                end)
                task.delay(0.16, function() pcall(function() overlay:Destroy() end) end)
            end
            handle.Destroy = handle.Dismiss

            for idx, info in pairs(config.FooterButtons or {}) do handle:AddFooterButton(idx, info) end
            if config.OutsideClickDismiss ~= false then
                overlay.Activated:Connect(function() handle:Dismiss() end)
            end
            api.ActiveDialog = handle
            resize()
            return handle
        end

        function window:Toggle(value)
            if value == nil then setVisible(not main.Visible) else setVisible(value and true or false) end
        end
        function window:SetVisible(value) setVisible(value and true or false) end
        function window:IsVisible() return main.Visible end
        function window:SetTitle(value) title.Text = tostring(value or "") end
        function window:GetTitle() return title.Text end
        function window:SetFooter(value) footer.Text = tostring(value or "") end
        function window:GetFooter() return footer.Text end
        function window:GetSidebarWidth() return sidebarWidth end
        function window:SetSidebarWidth(value)
            sidebarWidth = math.clamp(tonumber(value) or 170, 120, 320)
            applyGeometry()
        end
        function window:SetFooterHeight(value)
            footerHeight = math.max(0, tonumber(value) or 22)
            applyGeometry()
        end
        window.MainFrame = main
        window.Sidebar = sidebar
        window.Content = content
        window.TopBar = top
        window.TabList = tabList
        window.TitleLabel = title
        window.FPSLabel = fpsLabel
        window.FooterLabel = footer
        window.Pages = pages
        window.Scale = scale
        window.Visible = main.Visible

        setVisible(false)
        return window
    end

    local function makeDraggable(handle, dragFrame)
        local dragging, dragStart, startPosition = nil, nil, nil
        dragFrame.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging, dragStart, startPosition = input, input.Position, handle.Position
            end
        end)
        trackConn(UserInputService.InputChanged:Connect(function(input)
            if dragging and (input == dragging or input.UserInputType == dragging.UserInputType) then
                local delta = input.Position - dragStart
                handle.Position = UDim2.new(
                    startPosition.X.Scale, startPosition.X.Offset + delta.X,
                    startPosition.Y.Scale, startPosition.Y.Offset + delta.Y
                )
            end
        end))
        trackConn(UserInputService.InputEnded:Connect(function(input)
            if input == dragging then dragging = nil end
        end))
    end

    function api:EnsureGui(name, order)
        if screen and screen.Parent then return screen end
        local gui = make("ScreenGui", {
            Name = name, ResetOnSpawn = false, IgnoreGuiInset = true,
            ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = order or 1000,
        })
        local parent
        if type(gethui) == "function" then
            local ok, result = pcall(gethui)
            if ok then parent = result end
        end
        local attached = pcall(function() gui.Parent = parent or game:GetService("CoreGui") end)
        if not attached then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        return gui
    end

    function api:DraggableLabel(options)
        options = options or {}
        local gui = api:EnsureGui("VALKYRIE Floats", 999)
        local card = make("TextLabel", {
            Name = tostring(options.Text or "Label"),
            Position = UDim2.fromOffset(16, 96),
            AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0),
            BackgroundColor3 = colors.panel, BorderSizePixel = 0, Font = Enum.Font.GothamMedium,
            TextColor3 = colors.text, TextSize = tonumber(options.TextSize) or 15, Text = "",
            TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2,
        }, gui)
        round(card, 7)
        outline(card)
        local padding = make("UIPadding", {}, card)
        padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
        padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 12), UDim.new(0, 12)
        card.Text = tostring(options.Text or "Label")
        if options.Position then card.Position = options.Position end
        makeDraggable(card, card)

        local handle = { Label = card, Base = card, SubButtons = {}, Destroyed = false }
        function handle:SetText(value) card.Text = tostring(value or "") end
        function handle:GetText() return card.Text end
        function handle:SetVisible(value) card.Visible = value and true or false end
        function handle:SetIcon() end
        function handle:SetIconPosition() end
        function handle:AddButton(info)
            info = info or {}
            local sub = make("TextButton", {
                BackgroundColor3 = colors.card, BorderSizePixel = 0, AutoButtonColor = false,
                Font = Enum.Font.Code, TextSize = 12, TextColor3 = colors.text,
                Text = tostring(info.Text or "Button"), Size = UDim2.new(1, 0, 0, 22), ZIndex = 3,
            }, card)
            round(sub, 4)
            local entry = {
                Button = sub,
                SetText = function(self, value) sub.Text = tostring(value or "") end,
                SetVisible = function(self, value) sub.Visible = value and true or false end,
                SetDisabled = function(self, value) sub.Active = not (value and true or false) end,
                Destroy = function() pcall(function() sub:Destroy() end) end,
            }
            sub.Activated:Connect(function()
                local action = info.Func or info.Callback
                if type(action) == "function" then pcall(action) end
            end)
            table.insert(handle.SubButtons, entry)
            return entry
        end
        function handle:Destroy()
            if handle.Destroyed then return end
            handle.Destroyed = true
            pcall(function() card:Destroy() end)
        end
        handle:SetVisible(options.Visible ~= false)
        return handle
    end

    function api:DraggableButton(options)
        options = options or {}
        local gui = api:EnsureGui("VALKYRIE Floats", 999)
        local card = make("Frame", {
            Name = "DraggableButton", Position = UDim2.fromOffset(16, 132),
            BackgroundColor3 = colors.panel, BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.Y,
            Size = UDim2.fromOffset(150, 0), ZIndex = 2,
        }, gui)
        round(card, 7)
        outline(card)
        make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, card)
        local padding = make("UIPadding", {}, card)
        padding.PaddingTop, padding.PaddingBottom = UDim.new(0, 5), UDim.new(0, 5)
        padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 5), UDim.new(0, 5)
        local click = button(card, tostring(options.Text or "Button"))
        click.Size = UDim2.new(1, 0, 0, 26)
        makeDraggable(card, click)

        local handle = { Button = click, Base = click, Frame = card, SubButtons = {}, Destroyed = false }
        function handle:SetText(value) click.Text = tostring(value or "") end
        function handle:SetVisible(value) card.Visible = value and true or false end
        function handle:SetDisabled(value) click.Active = not (value and true or false) end
        function handle:AddButton(info)
            info = info or {}
            local sub = button(card, tostring(info.Text or "Button"))
            sub.Size = UDim2.new(1, 0, 0, 24)
            sub.TextSize = 12
            sub.LayoutOrder = #handle.SubButtons + 2
            local entry = {
                Button = sub,
                SetText = function(self, value) sub.Text = tostring(value or "") end,
                SetVisible = function(self, value) sub.Visible = value and true or false end,
                SetDisabled = function(self, value) sub.Active = not (value and true or false) end,
                Destroy = function() pcall(function() sub:Destroy() end) end,
            }
            sub.Activated:Connect(function()
                local action = info.Func or info.Callback
                if type(action) == "function" then pcall(action) end
            end)
            table.insert(handle.SubButtons, entry)
            return entry
        end
        function handle:Destroy()
            if handle.Destroyed then return end
            handle.Destroyed = true
            pcall(function() card:Destroy() end)
        end
        click.Activated:Connect(function()
            local action = options.Func or options.Callback
            if type(action) == "function" then pcall(action) end
        end)
        handle:SetVisible(options.Visible ~= false)
        return handle
    end

    function api:CreateKeybindPanel(options)
        options = options or {}
        local gui = api:EnsureGui("VALKYRIE Keybinds", 999)
        local frame = make("Frame", {
            Name = "KeybindPanel", Position = UDim2.fromOffset(16, 16),
            Size = UDim2.fromOffset(286, 300), BackgroundColor3 = colors.window,
            BorderSizePixel = 0, ClipsDescendants = true, Visible = false, ZIndex = 5,
        }, gui)
        if options.Position then frame.Position = options.Position end
        round(frame, 8)
        local border = outline(frame)
        border.Color = colors.accent
        border.Transparency = 0.35
        local header = make("Frame", {
            BackgroundColor3 = Color3.fromRGB(12, 8, 10), BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 30), Active = true, ZIndex = 6,
        }, frame)
        local caption = text(header, tostring(options.Title or "Keybinds"), 12, colors.text)
        caption.Font = Enum.Font.GothamBold
        caption.Position, caption.Size = UDim2.fromOffset(10, 0), UDim2.new(1, -60, 1, 0)
        local close = button(header, "×")
        close.Font, close.TextSize = Enum.Font.GothamBold, 18
        close.AnchorPoint, close.Position, close.Size = Vector2.new(1, 0.5), UDim2.new(1, -4, 0.5, 0), UDim2.fromOffset(24, 20)
        close.Activated:Connect(function() frame.Visible = false end)
        makeDraggable(frame, header)
        local search = make("TextBox", {
            PlaceholderText = "Search binds", ClearTextOnFocus = false, BorderSizePixel = 0,
            BackgroundColor3 = colors.recess, Font = Enum.Font.Code, TextSize = 12,
            TextColor3 = colors.text, PlaceholderColor3 = colors.muted, Text = "",
            Position = UDim2.new(0, 8, 0, 34), Size = UDim2.new(1, -16, 0, 26), ZIndex = 6,
        }, frame)
        round(search, 5)
        outline(search)
        local list = make("ScrollingFrame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
            ScrollBarImageColor3 = colors.accent, Position = UDim2.new(0, 6, 0, 66),
            Size = UDim2.new(1, -12, 1, -72), CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 6,
        }, frame)
        make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, list)
        make("UIPadding", { PaddingRight = UDim.new(0, 4) }, list)

        local panel = { Frame = frame, Rows = {}, Order = 0, Search = search, List = list, Filter = "" }
        local function applyFilter()
            for _, row in ipairs(panel.Rows) do
                row.Frame.Visible = row.Open ~= false and row:Matches(panel.Filter)
            end
        end
        search:GetPropertyChangedSignal("Text"):Connect(function()
            panel.Filter = search.Text or ""
            applyFilter()
        end)

        function panel:AddRow(info)
            info = info or {}
            panel.Order = panel.Order + 1
            local rowFrame = make("Frame", {
                BackgroundColor3 = colors.recess, BorderSizePixel = 0,
                Size = UDim2.new(1, -6, 0, 28), LayoutOrder = panel.Order, ZIndex = 7,
            }, list)
            round(rowFrame, 5)
            local label = text(rowFrame, info.Text or "Bind", 12, colors.text)
            label.Position, label.Size = UDim2.fromOffset(12, 0), UDim2.new(1, -20, 1, 0)
            label.TextTruncate = Enum.TextTruncate.AtEnd
            label.ZIndex = 8
            local dot = make("Frame", {
                BackgroundColor3 = Color3.fromRGB(120, 60, 66), BorderSizePixel = 0,
                Size = UDim2.fromOffset(6, 6), Position = UDim2.new(0, 3, 0.5, -3), ZIndex = 8,
            }, rowFrame)
            round(dot, 3)
            local row = {
                Frame = rowFrame, Label = label, Dot = dot, Open = true,
                Text = info.Text or "Bind", Normal = true,
            }
            function row:Matches(query)
                if query == nil or query == "" then return true end
                return string.find(string.lower(self.Text), string.lower(query), 1, true) ~= nil
            end
            function row:SetText(value)
                row.Text = tostring(value or "")
                label.Text = row.Text
                applyFilter()
            end
            function row:SetVisibility(value)
                row.Open = value and true or false
                applyFilter()
            end
            function row:SetNormal(value)
                row.Normal = value ~= false
                label.TextColor3 = row.Normal and colors.text or colors.muted
            end
            function row:Display(state)
                dot.BackgroundColor3 = state and Color3.fromRGB(46, 204, 113) or Color3.fromRGB(120, 60, 66)
                rowFrame.BackgroundTransparency = state and 0.1 or 0.45
            end
            function row:Destroy()
                local index = table.find(panel.Rows, row)
                if index then table.remove(panel.Rows, index) end
                pcall(function() rowFrame:Destroy() end)
            end
            local hit = make("TextButton", {
                BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
                Text = "", AutoButtonColor = false, ZIndex = 9,
            }, rowFrame)
            hit.Activated:Connect(function()
                if type(info.OnClick) == "function" then pcall(info.OnClick) end
            end)
            table.insert(panel.Rows, row)
            return row
        end

        function panel:SetVisible(value) frame.Visible = value and true or false end
        function panel:Refresh() applyFilter() end
        function panel:Destroy() pcall(function() frame:Destroy() end) end
        return panel
    end

    return api""",
    )


    # ================================================ second pass: refinements
    # rich text titles (Main passes <b> markup into label/toggle text)
    text = sub(
        text,
        """    local function text(parent, value, size, color)
        return make("TextLabel", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.Code,""",
        """    local function text(parent, value, size, color)
        return make("TextLabel", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.Code, RichText = true,""",
    )

    # section column override (left / right groupboxes)
    text = sub(
        text,
        """            local function createGroup(titleText)
                sectionOrder = sectionOrder + 1
                group = make("Frame", {""",
        """            local function createGroup(titleText, column)
                sectionOrder = sectionOrder + 1
                group = make("Frame", {""",
    )
    text = sub(
        text,
        """                }, columns[(sectionOrder - 1) % 2 + 1])""",
        """                }, columns[column or ((sectionOrder - 1) % 2 + 1)])""",
    )
    text = sub(
        text,
        """            function tab:Section(config)
                return createGroup((config or {}).Title or "General")
            end""",
        """            function tab:Section(config)
                config = config or {}
                return createGroup(config.Title or "General", tonumber(config.Column))
            end""",
    )

    # tab handles
    text = sub(
        text,
        """            function tab:Select() show(page) end""",
        """            tab.Frame, tab.NavButton, tab.Title = page, nav, tostring(config.Title or "Page")
            function tab:Select() show(page) end""",
    )

    # auto-sized body container exposed to the facade
    text = sub(
        text,
        """            function tab:SetHost(frame) host = frame end""",
        """            function tab:Stack(config)
                config = config or {}
                local parent = config.Parent or currentGroup()
                local entry = createStacked(parent, config.Open ~= false, config.OnResize)
                return entry
            end
            function tab:SetHost(frame) host = frame end""",
    )

    # ------------------------------------------- dropdown: search, disabled values
    text = replace_block(
        text,
        """            function tab:Dropdown(config)""",
        """                return control
            end""",
        """            function tab:Dropdown(config)
                config = config or {}
                local outer = nextItem(make("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y }, currentGroup()), 0)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, outer)
                local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, (config.Desc and config.Desc ~= "") and 44 or 34), LayoutOrder = 1 }, outer)
                local label, headerLayout = textStack(header, config, 0.49, false)
                local choice = button(header, "")
                choice.AnchorPoint, choice.Position, choice.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.new(0.49, 0, 0, 28)
                choice.TextSize, choice.TextWrapped, choice.TextTruncate = 12, true, Enum.TextTruncate.None
                choice.AutomaticSize = Enum.AutomaticSize.Y
                local resizeHeader = fitRow(header, headerLayout, (config.Desc and config.Desc ~= "") and 44 or 34, 8, function()
                    return math.ceil(choice.AbsoluteSize.Y / math.max(scale.Scale, 0.001))
                end)
                choice:GetPropertyChangedSignal("AbsoluteSize"):Connect(resizeHeader)
                resizeHeader()
                local list = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2 }, outer)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, list)

                local values, value = {}, config.Value
                local multi = config.Multi == true
                local selected, disabledSet = {}, {}
                local search, filter = nil, ""

                -- a multi value is keyed by item (Player instances included), but
                -- callers also pass plain lists, so accept either shape
                local function absorb(target, source)
                    if type(source) ~= "table" then return end
                    if #source > 0 then
                        for _, item in ipairs(source) do target[item] = true end
                    else
                        for item, flag in pairs(source) do
                            if flag then target[item] = true end
                        end
                    end
                end

                if multi then
                    absorb(selected, config.Value)
                end
                if config.Value == nil and config.Default ~= nil then value = config.Default end
                for _, item in ipairs(type(config.DisabledValues) == "table" and config.DisabledValues or {}) do disabledSet[item] = true end

                local control = {}
                local paintOptions

                local function captionFor(item)
                    if type(config.FormatOption) == "function" then
                        local ok, result = pcall(config.FormatOption, item)
                        if ok and result ~= nil then return tostring(result) end
                    end
                    return tostring(item)
                end

                local function displayValue()
                    if multi then
                        local out = {}
                        for _, item in ipairs(values) do
                            if selected[item] then table.insert(out, captionFor(item)) end
                        end
                        -- The original Library gives a multi callback a table keyed by
                        -- the chosen item, not an array: Main reads TargetMethods.Kick,
                        -- Auras["Sky"], Grabs.Ragdoll, and SelectedPlayers is keyed by
                        -- Player instances (which cannot be array values at all).
                        value = {}
                        for _, item in ipairs(values) do
                            if selected[item] then value[item] = true end
                        end
                        if #out == 0 then return tostring(config.NullText or "Select") end
                        return table.concat(out, ", ")
                    end
                    if value == nil then return tostring(config.NullText or "Select") end
                    if type(config.FormatDisplay) == "function" then
                        local ok, result = pcall(config.FormatDisplay, value)
                        if ok and result ~= nil then return tostring(result) end
                    end
                    return tostring(value)
                end

                local function render()
                    choice.Text = displayValue() .. "  ▾"
                end

                local function visibleValues()
                    if filter == nil or filter == "" then return values end
                    local needle = string.lower(filter)
                    local out = {}
                    for _, item in ipairs(values) do
                        if string.find(string.lower(captionFor(item)), needle, 1, true) then table.insert(out, item) end
                    end
                    return out
                end

                function paintOptions()
                    for _, child in ipairs(list:GetChildren()) do
                        if child:IsA("TextButton") then child:Destroy() end
                    end
                    local shown = visibleValues()
                    if config.MaxVisibleItems and #shown > config.MaxVisibleItems then
                        list.ClipsDescendants = true
                        local height = 0
                        local clipped = {}
                        for index = 1, config.MaxVisibleItems do table.insert(clipped, shown[index]) end
                        shown = clipped
                        height = config.MaxVisibleItems * 31
                        list.Size = UDim2.new(1, -8, 0, height)
                        list.AutomaticSize = Enum.AutomaticSize.None
                        list.CanvasSize = UDim2.fromOffset(0, #values * 31)
                    else
                        list.AutomaticSize = Enum.AutomaticSize.Y
                        list.Size = UDim2.new(1, -8, 0, 0)
                    end
                    for index, item in ipairs(shown) do
                        local option = button(list, captionFor(item))
                        option.LayoutOrder = index
                        option.Size = UDim2.new(1, 0, 0, 28)
                        option.TextSize, option.TextWrapped, option.TextTruncate = 12, true, Enum.TextTruncate.None
                        option.AutomaticSize = Enum.AutomaticSize.Y
                        if disabledSet[item] then
                            option.Active = false
                            option.BackgroundTransparency = 0.55
                            option.TextColor3 = colors.muted
                        else
                            option.Activated:Connect(function()
                                if multi then
                                    selected[item] = not selected[item] or nil
                                    render()
                                    callback(config, value)
                                else
                                    list.Visible = false
                                    control:Set(item)
                                end
                            end)
                        end
                        if multi and selected[item] then
                            option.BackgroundColor3 = colors.hover
                            option.TextColor3 = colors.silver
                        end
                    end
                end

                function control:Set(v, silent)
                    if multi then
                        selected = {}
                        absorb(selected, v)
                    elseif type(v) == "table" then
                        selected = {}
                        absorb(selected, v)
                        if v[1] == nil then
                            -- a single-select value passed as {item = true}
                            for item, flag in pairs(v) do
                                if flag then
                                    v = item
                                    break
                                end
                            end
                        else
                            v = v[1]
                        end
                    end
                    if not multi then value = v end
                    render()
                    paintOptions()
                    if not silent then callback(config, value) end
                end
                function control:Get() return value end
                function control:Refresh(newValues)
                    values = type(newValues) == "table" and newValues or {}
                    paintOptions()
                end
                function control:SetDisabledValues(newDisabled)
                    disabledSet = {}
                    for _, item in ipairs(type(newDisabled) == "table" and newDisabled or {}) do disabledSet[item] = true end
                    paintOptions()
                end
                function control:AddValues(additions)
                    for _, item in ipairs(additions or {}) do
                        if not table.find(values, item) then table.insert(values, item) end
                    end
                    paintOptions()
                end
                function control:Open(state)
                    list.Visible = state == nil and not list.Visible or (state and true or false)
                    if list.Visible and search then search.Text = ""; filter = ""; paintOptions() end
                end
                choice.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open()
                end)
                if config.Searchable == true then
                    search = make("TextBox", {
                        BackgroundColor3 = colors.recess, BorderSizePixel = 0, Font = Enum.Font.Code,
                        TextSize = 12, TextColor3 = colors.text, PlaceholderColor3 = colors.muted,
                        PlaceholderText = "Search", ClearTextOnFocus = false, Text = "",
                        Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 0,
                    }, list)
                    round(search, 5)
                    outline(search)
                    search:GetPropertyChangedSignal("Text"):Connect(function()
                        filter = search.Text or ""
                        paintOptions()
                    end)
                end
                control:Refresh(config.Values)
                render()
                control.Frame, control.TitleLabel, control.Choice, control.List = outer, label, choice, list
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    choice.Active = not self.Disabled
                    choice.BackgroundTransparency = self.Disabled and 0.55 or 0
                end
                function control:SetVisible(state) outer.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                return control
            end""",
    )

    # ------------------------------------------------------- group collapse support
    text = sub(
        text,
        """                local groupTitle = text(group, "  " .. tostring(titleText), 12, colors.silver)
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, 24)""",
        """                local groupTitle = text(group, "  " .. tostring(titleText), 12, colors.silver)
                groupTitle.Name = "GroupTitle"
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, 24)""",
    )
    text = sub(
        text,
        """            function tab:Invalidate()""",
        """            function tab:SetCollapsed(frame, state)
                if frame == nil then return end
                local collapsed = state and true or false
                for _, child in ipairs(frame:GetChildren()) do
                    if child:IsA("UIGridLayout") or child:IsA("UIListLayout")
                        or child:IsA("UIPadding") or child:IsA("UIStroke") or child:IsA("UICorner") then
                        -- layout services stay active
                    elseif child.Name == "GroupTitle" then
                        child.Visible = true
                    else
                        child.Visible = not collapsed
                    end
                end
                if collapsed then
                    frame.Size = UDim2.new(1, 0, 0, 30)
                else
                    for _, entry in ipairs(groups) do
                        if entry.frame == frame then pcall(entry.resize) end
                    end
                end
                updateCanvas()
            end
            function tab:Invalidate()""",
    )

    # ============================================ sidebar search + gui lifecycle
    text = sub(
        text,
        """        local tabList = make("ScrollingFrame", {
            Name = "TabList", BackgroundTransparency = 1, BorderSizePixel = 0,
            Size = UDim2.new(1, -1, 1, -68), CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 2,
            ScrollBarImageColor3 = colors.accent, ScrollingDirection = Enum.ScrollingDirection.Y,
        }, sidebar)""",
        """        local search = make("TextBox", {
            Name = "SearchBox", PlaceholderText = "Search controls", ClearTextOnFocus = false,
            BackgroundColor3 = colors.recess, BorderSizePixel = 0, Font = Enum.Font.Code,
            TextSize = 12, TextColor3 = colors.text, PlaceholderColor3 = colors.muted, Text = "",
            Position = UDim2.new(0, 10, 0, 10), Size = UDim2.new(1, -28, 0, 28),
        }, sidebar)
        round(search, 6)
        outline(search)
        local tabList = make("ScrollingFrame", {
            Name = "TabList", BackgroundTransparency = 1, BorderSizePixel = 0,
            Position = UDim2.new(0, 0, 0, 46), Size = UDim2.new(1, -1, 1, -106), CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 2,
            ScrollBarImageColor3 = colors.accent, ScrollingDirection = Enum.ScrollingDirection.Y,
        }, sidebar)""",
    )
    text = sub(
        text,
        """        window.Pages = pages""",
        """        window.Pages = pages
        window.SearchBox = search""",
    )

    # gui lifecycle: remember every ScreenGui we own so Unload can clean them up
    text = sub(
        text,
        """    local api = {}
    local screen, main""",
        """    local api = {}
    local screen, main
    local ownedGuis = {}""",
    )
    text = sub(
        text,
        """        local ok = pcall(function() screen.Parent = parent or game:GetService("CoreGui") end)
        if not ok then screen.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        env.VALKYRIEGUI = screen""",
        """        local ok = pcall(function() screen.Parent = parent or game:GetService("CoreGui") end)
        if not ok then screen.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        env.VALKYRIEGUI = screen
        table.insert(ownedGuis, screen)""",
    )
    text = sub(
        text,
        """        local attached = pcall(function() gui.Parent = parent or game:GetService("CoreGui") end)
        if not attached then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        return gui""",
        """        local attached = pcall(function() gui.Parent = parent or game:GetService("CoreGui") end)
        if not attached then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        table.insert(ownedGuis, gui)
        return gui""",
    )
    text = sub(
        text,
        """    return api""",
        """    function api:DestroyAll()
        for _, gui in ipairs(ownedGuis) do pcall(function() gui:Destroy() end) end
        table.clear(ownedGuis)
        screen, main = nil, nil
        notifyStack, notifyEntries = nil, {}
        api.ActiveDialog = nil
        api.Toggled = false
    end

    return api""",
    )

    # --------------------------------------------------- window size / chrome opts
    text = sub(
        text,
        """        main = make("Frame", {
            Name = "MainFrame", AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(830, 600),""",
        """        local windowWidth, windowHeight = 830, 600
        do
            local size = options.Size
            if typeof(size) == "UDim2" then
                if size.X.Offset > 0 then windowWidth = size.X.Offset end
                if size.Y.Offset > 0 then windowHeight = size.Y.Offset end
            else
                if tonumber(options.Width) then windowWidth = tonumber(options.Width) end
                if tonumber(options.Height) then windowHeight = tonumber(options.Height) end
            end
            if windowWidth < 560 then windowWidth = 560 end
            if windowHeight < 380 then windowHeight = 380 end
        end
        local mainPosition = UDim2.fromScale(0.5, 0.5)
        if typeof(options.Position) == "UDim2" then mainPosition = options.Position end
        main = make("Frame", {
            Name = "MainFrame", AnchorPoint = Vector2.new(0.5, 0.5),
            Position = mainPosition, Size = UDim2.fromOffset(windowWidth, windowHeight),""",
    )
    text = sub(
        text,
        """        local title = text(top, "VALKYRIE v1.1  |  [RIGHT SHIFT / INSERT] Toggle Menu", 13, colors.text)""",
        """        local title = text(top, tostring(options.Title or "VALKYRIE v1.1"), 13, colors.text)""",
    )
    text = sub(
        text,
        """        local sidebarWidth = 170
        local footerHeight = 22""",
        """        local sidebarWidth = math.clamp(tonumber(options.SideBarWidth) or tonumber(options.SidebarWidth) or 170, 120, 340)
        local footerHeight = tonumber(options.FooterHeight) or 22""",
    )
    text = sub(
        text,
        """        window.Pages = pages
        window.SearchBox = search""",
        """        window.Pages = pages
        window.SearchBox = search
        window.Info = options
        if options.Footer ~= nil then footer.Text = tostring(options.Footer) end
        function window:SetBackgroundImage(imageId)
            if imageId == nil or imageId == "" then
                main.BackgroundTransparency = tonumber(options.Transparency) and 0 or 0
                local existing = main:FindFirstChild("ValkBackgroundImage")
                if existing then existing:Destroy() end
                return
            end
            local image = main:FindFirstChild("ValkBackgroundImage")
            if image == nil then
                image = make("ImageLabel", {
                    Name = "ValkBackgroundImage", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Size = UDim2.fromScale(1, 1), ZIndex = 0,
                }, main)
            end
            image.Image = "rbxassetid://" .. tostring(string.match(tostring(imageId), "%d+") or imageId)
        end
        function window:SetAnimations(values)
            window.Animations = type(values) == "table" and values or {}
        end
        function window:SetPosition(value)
            if typeof(value) == "UDim2" then main.Position = value end
        end
        function window:GetPosition() return main.Position end
        function window:SetSize(value)
            if typeof(value) == "UDim2" then main.Size = value end
        end
        window.Animations = {}
""",
    )







    # ============================================================= polish: a real UI pass
    # Three things were wrong in a running client: section boxes were 1px hard-bordered and
    # their titles could wrap under the first row; the colour picker opened to a fixed 128px
    # while its own content measured ~160px, so its last rows painted over whatever came
    # next; and every row's title was sized by a scale, so a wide title could run under the
    # switch/dropdown chip on the right.  Rows now reserve a pixel column for their control,
    # sections are flat cards with a hairline header, and the picker lays itself out from
    # measured constants instead of a guess.

    # --- titles: center the text block, reserve pixels instead of a scale slice
    text = sub(
        text,
        """                local stack = make("Frame", {
                    Name = "TextStack", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Position = UDim2.fromOffset(4, 4), Size = UDim2.new(width, -8, 0, 0),
                    AutomaticSize = Enum.AutomaticSize.Y,
                }, parent)""",
        """                local slice = tonumber(width) or 0.65
                -- a value below 1 is a legacy scale; 1 and up is a pixel column held free
                local stackWidth = slice < 1 and UDim2.new(slice, -8, 0, 0) or UDim2.new(1, -(slice + 10), 0, 0)
                local stack = make("Frame", {
                    Name = "TextStack", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Position = UDim2.new(0, 5, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5),
                    Size = stackWidth, AutomaticSize = Enum.AutomaticSize.Y,
                }, parent)""",
    )

    # --- sections: flat card, hairline header, padding the height math actually matches
    text = sub(
        text,
        """                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, group)
                local pad = make("UIPadding", {}, group)
                pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 5), UDim.new(0, 7), UDim.new(0, 8), UDim.new(0, 8)""",
        """                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, group)
                local pad = make("UIPadding", {}, group)
                pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, SECTION_TOP), UDim.new(0, SECTION_BOTTOM), UDim.new(0, SECTION_SIDE), UDim.new(0, SECTION_SIDE)""",
    )
    text = sub(
        text,
        """                local groupTitle = text(group, "  " .. tostring(titleText), 12, colors.silver)
                groupTitle.Name = "GroupTitle"
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, 24)
                groupTitle.AutomaticSize, groupTitle.TextWrapped, groupTitle.TextTruncate = Enum.AutomaticSize.Y, true, Enum.TextTruncate.None
                local accent = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.new(0, 2, 1, -8), Position = UDim2.fromOffset(0, 4) }, groupTitle)""",
        """                local groupTitle = text(group, tostring(titleText), 12, colors.silver)
                groupTitle.Name = "GroupTitle"
                groupTitle.Font = Enum.Font.GothamMedium
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, SECTION_HEADER)
                groupTitle.AutomaticSize, groupTitle.TextWrapped = Enum.AutomaticSize.None, false
                groupTitle.TextTruncate, groupTitle.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local accent = make("Frame", {
                    BackgroundColor3 = colors.accent, BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0),
                    Size = UDim2.fromOffset(3, 12),
                }, groupTitle)
                round(accent, 2)
                make("Frame", {
                    Name = "Rule", BackgroundColor3 = colors.border, BackgroundTransparency = 0.55,
                    BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 1),
                    Position = UDim2.new(0.5, 0, 1, -1), Size = UDim2.new(1, -18, 0, 1),
                }, groupTitle)""",
    )
    text = sub(
        text,
        """                group = make("Frame", {
                    Name = "Section_" .. tostring(titleText), BackgroundColor3 = colors.recess,
                    BorderColor3 = Color3.fromRGB(50, 50, 50), BorderSizePixel = 1,
                    Size = UDim2.new(1, 0, 0, 32), LayoutOrder = sectionOrder,
                },""",
        """                group = make("Frame", {
                    Name = "Section_" .. tostring(titleText), BackgroundColor3 = colors.recess,
                    BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = sectionOrder,
                },""",
    )
    text = sub(
        text,
        """                local thisGroup = group
                local function resizeGroup()
                    thisGroup.Size = UDim2.new(1, 0, 0, logicalHeight(layout) + 12)
                end""",
        """                local thisGroup = group
                round(thisGroup, 7)
                local groupEdge = outline(thisGroup)
                groupEdge.Color = colors.border
                groupEdge.Transparency = 0.62
                local function resizeGroup()
                    thisGroup.Size = UDim2.new(1, 0, 0, logicalHeight(layout) + SECTION_TOP + SECTION_BOTTOM)
                end""",
    )
    # a collapsed section shows only its header row
    text = sub(
        text,
        """                if collapsed then
                    frame.Size = UDim2.new(1, 0, 0, 30)""",
        """                if collapsed then
                    frame.Size = UDim2.new(1, 0, 0, SECTION_HEADER + SECTION_TOP + 3)""",
    )

    # --- switch: a real track with a knob, not a floating red square
    text = sub(
        text,
        """                local switch = button(frame, "")
                switch.AnchorPoint, switch.Position, switch.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.fromOffset(46, 24)
                local dot = make("Frame", { BackgroundColor3 = colors.silver, BorderSizePixel = 0, Size = UDim2.fromOffset(18, 18), Position = UDim2.fromOffset(3, 3) }, switch)
                round(dot, 5)""",
        """                local switch = button(frame, "")
                switch.AnchorPoint, switch.Position, switch.Size = Vector2.new(1, 0.5), UDim2.new(1, -4, 0.5, 0), UDim2.fromOffset(40, 20)
                round(switch, 10)
                local switchEdge = outline(switch)
                switchEdge.Color = colors.border
                switchEdge.Transparency = 0.4
                local dot = make("Frame", {
                    BackgroundColor3 = colors.muted, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3),
                }, switch)
                round(dot, 7)""",
    )
    text = sub(
        text,
        """                    dot.Position = value and UDim2.new(1, -21, 0, 3) or UDim2.fromOffset(3, 3)
                    dot.BackgroundColor3 = value and Color3.fromRGB(46, 204, 113) or Color3.fromRGB(255, 65, 65)
                    switch.BackgroundColor3 = value and colors.hover or colors.recess""",
        """                    dot.Position = value and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
                    dot.BackgroundColor3 = value and Color3.fromRGB(248, 246, 246) or colors.muted
                    switch.BackgroundColor3 = value and colors.accent or colors.recess
                    switchEdge.Transparency = value and 0.45 or 0.4
                    switch.Size = UDim2.fromOffset(40, 20)""",
    )

    # --- rows hold a pixel column free for their control (the old 0.65 slice underlapped)
    for old, new in [
        ('                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)\n                local switch = button(frame, "")',
         '                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 52)\n                local switch = button(frame, "")'),
        ('                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)\n                local chip = button(frame, "")',
         '                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 112)\n                local chip = button(frame, "")'),
        ('                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28)',
         '                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28, 76)'),
    ]:
        text = sub(text, old, new)

    text = sub(
        text,
        """                local bar = button(frame, "")
                bar.Position, bar.Size = UDim2.new(0, 5, 1, -20), UDim2.new(1, -10, 0, 13)
                bar.BackgroundColor3 = colors.recess
                local fill = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, bar)
                round(fill, 6)""",
        """                local bar = button(frame, "")
                bar.Position, bar.Size = UDim2.new(0, 4, 1, -14), UDim2.new(1, -68, 0, 8)
                bar.BackgroundColor3 = colors.window
                round(bar, 4)
                local barEdge = outline(bar)
                barEdge.Color = colors.border
                barEdge.Transparency = 0.5
                local fill = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, bar)
                round(fill, 4)
                local thumb = make("Frame", {
                    BackgroundColor3 = Color3.fromRGB(248, 246, 246), BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0),
                    Size = UDim2.fromOffset(3, 14),
                }, bar)
                round(thumb, 2)""",
    )
    text = sub(
        text,
        """                    box.Text = tostring(value)
                    fill.Size = UDim2.fromScale(high == low and 0 or math.clamp((value - low) / (high - low), 0, 1), 1)""",
        """                    box.Text = tostring(value)
                    local ratio = high == low and 0 or math.clamp((value - low) / (high - low), 0, 1)
                    fill.Size = UDim2.fromScale(ratio, 1)
                    thumb.Position = UDim2.new(ratio, (0.5 - ratio) * 3, 0.5, 0)""",
    )
    text = sub(
        text,
        """                local box = make("TextBox", {
                    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -3, 0, 3), Size = UDim2.fromOffset(68, 27),
                    BackgroundColor3 = colors.recess, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 14,
                    TextColor3 = colors.text, ClearTextOnFocus = false,
                }, frame)""",
        """                local box = make("TextBox", {
                    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 2), Size = UDim2.fromOffset(56, 22),
                    BackgroundColor3 = colors.window, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 12,
                    TextColor3 = colors.text, ClearTextOnFocus = false,
                }, frame)""",
    )

    # --- colour picker: measured layout, inset knobs, no fixed-height overflow
    text = replace_block(
        text,
        """            local function dragBar(parent, sequence, onValue, orderValue)""",
        """
            return tab
        end""",
        """            local function dragBar(parent, sequence, onValue, caption, orderValue)
                -- one 18px row: caption column on the left, the track filling the rest
                local holder = make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 18) }, parent)
                holder.LayoutOrder = (orderValue or 1) * 10
                local tag = text(holder, caption, 10, colors.muted)
                tag.Position, tag.Size, tag.ZIndex = UDim2.fromOffset(0, 0), UDim2.fromOffset(34, 18), 2
                tag.TextXAlignment = Enum.TextXAlignment.Left
                tag.TextTruncate = Enum.TextTruncate.AtEnd
                local bar = button(holder, "")
                bar.AnchorPoint, bar.Position, bar.Size = Vector2.new(0, 0.5), UDim2.new(0, 40, 0.5, 0), UDim2.new(1, -44, 0, 12)
                bar.BackgroundColor3 = colors.window
                round(bar, 6)
                local barEdge = outline(bar)
                barEdge.Color = colors.border
                barEdge.Transparency = 0.5
                local gradient
                if sequence then
                    gradient = make("UIGradient", { Rotation = 0 }, bar)
                    gradient.Color = sequence
                end
                local knob = make("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = colors.silver, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(4, 16), Position = UDim2.new(0, 2, 0.5, 0),
                }, bar)
                round(knob, 2)
                local stroke = outline(knob)
                stroke.Color = Color3.fromRGB(15, 15, 15)
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        onValue(math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1))
                    end
                end
                bar.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        activeSlider = { input = input, update = update }
                        update(input.Position.X)
                    end
                end)
                return {
                    Bar = bar, Gradient = gradient, Knob = knob, Edge = barEdge,
                    Update = function(x) update(x) end,
                    -- the knob is nudged back by half its own width at both ends so it
                    -- never hangs outside the rounded track
                    Place = function(t)
                        local ratio = math.clamp(t, 0, 1)
                        knob.Position = UDim2.new(ratio, (0.5 - ratio) * 4, 0.5, 0)
                    end,
                }
            end

            local PICKER_HEADER, PICKER_ROWS, PICKER_ROW_H, PICKER_GAP = 30, 4, 18, 6
            local PICKER_READOUT, PICKER_PAD = 16, 10
            local function pickerHeight()
                return PICKER_HEADER + 4 + PICKER_ROWS * PICKER_ROW_H + (PICKER_ROWS - 1) * PICKER_GAP
                    + PICKER_READOUT + PICKER_PAD * 2 + 6
            end

            function tab:ColorPicker(config)
                config = config or {}
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), PICKER_HEADER)
                local label = text(frame, tostring(config.Title or "Color"), 12, colors.text)
                label.Font = Enum.Font.Gotham
                label.Position, label.Size = UDim2.fromOffset(5, 0), UDim2.new(1, -62, 1, 0)
                label.TextTruncate, label.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local swatch = button(frame, "")
                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0.5), UDim2.new(1, -4, 0.5, 0), UDim2.fromOffset(44, 22)
                round(swatch, 5)
                local swatchEdge = outline(swatch)
                swatchEdge.Color = colors.border
                swatchEdge.Transparency = 0.3
                local editor = make("Frame", {
                    Name = "Editor", BackgroundColor3 = colors.window, BorderSizePixel = 0,
                    Position = UDim2.new(0, 2, 0, PICKER_HEADER + 4), Size = UDim2.new(1, -4, 0, 0),
                    Visible = false, LayoutOrder = 2,
                }, frame)
                round(editor, 6)
                outline(editor)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, PICKER_GAP) }, editor)
                local editorPad = make("UIPadding", {}, editor)
                editorPad.PaddingTop, editorPad.PaddingBottom = UDim.new(0, PICKER_PAD), UDim.new(0, PICKER_PAD)
                editorPad.PaddingLeft, editorPad.PaddingRight = UDim.new(0, 12), UDim.new(0, 12)

                local hue, sat, vib, alpha = 1, 1, 1, 1
                local rainbow = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
                    ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 255, 0)),
                    ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
                    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(0, 255, 255)),
                    ColorSequenceKeypoint.new(0.66, Color3.fromRGB(0, 0, 255)),
                    ColorSequenceKeypoint.new(0.83, Color3.fromRGB(255, 0, 255)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
                })
                local control = { Frame = frame, Swatch = swatch, Editor = editor, Channels = {} }
                local function rampSat()
                    return ColorSequence.new(Color3.fromHSV(hue, 0, 1), Color3.fromHSV(hue, 1, 1))
                end
                local function rampVib()
                    return ColorSequence.new(Color3.new(0, 0, 0), Color3.fromHSV(hue, sat, 1))
                end
                local readout = text(editor, "#ffffff", 10, colors.muted)
                readout.LayoutOrder = 90
                readout.Size = UDim2.new(1, 0, 0, PICKER_READOUT)
                readout.TextTruncate = Enum.TextTruncate.AtEnd
                local function syncRamps()
                    if control.Channels.sat and control.Channels.sat.Gradient then
                        control.Channels.sat.Gradient.Color = rampSat()
                    end
                    if control.Channels.vib and control.Channels.vib.Gradient then
                        control.Channels.vib.Gradient.Color = rampVib()
                    end
                end
                local function emit()
                    local picked = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundColor3 = picked
                    swatch.BackgroundTransparency = 1 - alpha
                    readout.Text = ("#%02x%02x%02x  %d%%"):format(
                        math.floor(picked.R * 255 + 0.5), math.floor(picked.G * 255 + 0.5),
                        math.floor(picked.B * 255 + 0.5), math.floor(alpha * 100 + 0.5))
                    if type(config.Callback) == "function" then
                        local ok, err = pcall(config.Callback, picked, 1 - alpha)
                        if not ok then warn("[VALKYRIE UI] " .. tostring(config.Title) .. ": " .. tostring(err)) end
                    end
                end
                function control:GetColor() return Color3.fromHSV(hue, sat, vib) end
                function control:GetTransparency() return 1 - alpha end
                control.Channels.hue = dragBar(editor, rainbow, function(t) hue = t; syncRamps(); emit() end, "Hue", 1)
                control.Channels.sat = dragBar(editor, rampSat(), function(t) sat = t; syncRamps(); emit() end, "Sat", 2)
                control.Channels.vib = dragBar(editor, rampVib(), function(t) vib = t; emit() end, "Val", 3)
                control.Channels.alpha = dragBar(editor, ColorSequence.new(Color3.fromRGB(235, 225, 225), Color3.fromRGB(20, 20, 20)), function(t) alpha = t; emit() end, "Apl", 4)
                editor.Size = UDim2.new(1, -4, 0, pickerHeight() - PICKER_HEADER - 4)

                function control:Open(state)
                    editor.Visible = state == nil and not editor.Visible or (state and true or false)
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and pickerHeight() or PICKER_HEADER)
                    tab:Invalidate()
                end
                function control:SetColor(color, transparency)
                    if typeof(color) == "Color3" then
                        hue, sat, vib = color:ToHSV()
                    end
                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    control.Channels.hue.Place(hue)
                    control.Channels.sat.Place(sat)
                    control.Channels.vib.Place(vib)
                    control.Channels.alpha.Place(alpha)
                    syncRamps()
                    swatch.BackgroundColor3 = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundTransparency = 1 - alpha
                    emit()
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    swatch.Active = not control.Disabled
                end
                function control:SetTitle(newText) label.Text = tostring(newText or "") end
                swatch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open()
                end)
                control:SetColor(config.Value or Color3.fromRGB(255, 255, 255), config.Transparency or 0)
                return control
            end

            return tab
        end""",
    )

    # section geometry constants, shared by every groupbox
    text = sub(
        text,
        """    local colors = {""",
        """    local SECTION_HEADER, SECTION_TOP, SECTION_BOTTOM, SECTION_SIDE = 28, 8, 10, 12
    local colors = {""",
    )

    # ================================================= polish 2: client defects
    # Each of these came out of looking at the interface on screen rather than out of the
    # layout maths; the guards in luau-drive.lua hold all of them in place now.

    # --- 1. header accent: it lives in the gutter, never over the title
    text = sub(
        text,
        """                local accent = make("Frame", {
                    BackgroundColor3 = colors.accent, BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0),
                    Size = UDim2.fromOffset(3, 12),
                }, groupTitle)
                round(accent, 2)""",
        """                local accent = make("Frame", {
                    BackgroundColor3 = colors.accent, BorderSizePixel = 0, ZIndex = 2,
                    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -9, 0.5, 0),
                    Size = UDim2.fromOffset(3, 12),
                }, groupTitle)
                round(accent, 2)""",
    )

    # --- 2. dropdown: drawn caret, no glyph the font cannot render
    text = sub(
        text,
        """                local resizeHeader = fitRow(header, headerLayout, (config.Desc and config.Desc ~= "") and 44 or 34, 8, function()""",
        """                local caret = make("Frame", {
                    Name = "Caret", BackgroundColor3 = colors.muted, BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0.5, 0),
                    Size = UDim2.fromOffset(3, 10), ZIndex = 3,
                }, choice)
                round(caret, 1)
                local resizeHeader = fitRow(header, headerLayout, (config.Desc and config.Desc ~= "") and 44 or 34, 8, function()""",
    )
    text = sub(
        text,
        """                    choice.Text = displayValue() .. "  \u25be\"""",
        """                    -- that trailing glyph rendered as a hollow box ("Select []"), and the
                    -- drawn caret above already says that this row opens a list
                    choice.Text = displayValue()""",
    )

    # --- 3. notifications: counted in codepoints, wrapped, never half an emoji
    text = sub(
        text,
        """    local NOTIFY_WIDTH, NOTIFY_MAX = 340, 6
    local NOTIFY_ROW, NOTIFY_TAIL, NOTIFY_CHARS = 26, 13, 37
""",
        """    local NOTIFY_WIDTH, NOTIFY_MAX = 404, 6
    local NOTIFY_ROW, NOTIFY_TAIL, NOTIFY_CHARS = 30, 14, 46
    local NOTIFY_LINES, NOTIFY_TEXT_X = 4, 116
    local NOTIFY_TEXT_W = NOTIFY_WIDTH - NOTIFY_TEXT_X - 16

    -- UTF-8 aware measuring.  An emoji is one character and four bytes: counting bytes is
    -- what used to cut a message mid-glyph and leave a box on the screen.
    local function glyphStep(raw, index)
        local byte = string.byte(raw, index)
        if byte < 0x80 then return 1 end
        if byte < 0xE0 then return 2 end
        if byte < 0xF0 then return 3 end
        return 4
    end

    local function countGlyphs(raw)
        local total, index, length = 0, 1, #raw
        while index <= length do
            index = index + glyphStep(raw, index)
            total = total + 1
        end
        return total
    end

    local function notifyLines(body)
        return math.max(1, math.ceil(countGlyphs(body) / NOTIFY_CHARS))
    end

    -- the whole message fits, or it is cut at the last word boundary inside the budget
    local function notifyClip(body)
        local raw = tostring(body)
        if notifyLines(raw) <= NOTIFY_LINES then return raw end
        local budget, index, seen, lastSpace, length = NOTIFY_LINES * NOTIFY_CHARS, 1, 0, 1, #raw
        while index <= length and seen < budget do
            if string.byte(raw, index) == 32 then lastSpace = index end
            index = index + glyphStep(raw, index)
            seen = seen + 1
        end
        if lastSpace > 1 and lastSpace < index then index = lastSpace end
        return string.sub(raw, 1, index - 1) .. " ..."
    end
""",
    )
    text = sub(
        text,
        """    local function notifyHeight(body)
        if #body > NOTIFY_CHARS then return NOTIFY_ROW + NOTIFY_TAIL end
        return NOTIFY_ROW
    end""",
        """    local function notifyHeight(body)
        local lines = math.min(NOTIFY_LINES, notifyLines(body))
        return math.max(NOTIFY_ROW, 6 + lines * NOTIFY_TAIL + 2)
    end""",
    )
    text = sub(
        text,
        """        tagLabel.Position, tagLabel.Size, tagLabel.ZIndex = UDim2.fromOffset(12, 4), UDim2.fromOffset(94, 18), 22""",
        """        tagLabel.TextYAlignment = Enum.TextYAlignment.Top
        tagLabel.Position, tagLabel.Size, tagLabel.ZIndex = UDim2.fromOffset(12, 6), UDim2.fromOffset(98, 18), 22""",
    )
    text = sub(
        text,
        """        local bodyLabel = text(row, string.upper(string.sub(body, 1, NOTIFY_CHARS)), 11, colors.silver)
        bodyLabel.Font = Enum.Font.GothamMedium
        bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
        bodyLabel.Position, bodyLabel.Size, bodyLabel.ZIndex = UDim2.fromOffset(110, 4), UDim2.fromOffset(216, 18), 22
        bodyLabel.TextTruncate = Enum.TextTruncate.AtEnd

""",
        """        local bodyLabel = text(row, notifyClip(body), 11, colors.silver)
        bodyLabel.Font = Enum.Font.GothamMedium
        bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
        bodyLabel.TextYAlignment = Enum.TextYAlignment.Top
        bodyLabel.TextWrapped = true
        bodyLabel.TextTruncate = Enum.TextTruncate.None
        bodyLabel.AutomaticSize = Enum.AutomaticSize.None
        bodyLabel.Position = UDim2.fromOffset(NOTIFY_TEXT_X, 6)
        bodyLabel.Size = UDim2.fromOffset(NOTIFY_TEXT_W, math.min(NOTIFY_LINES, notifyLines(body)) * NOTIFY_TAIL)
        bodyLabel.ZIndex = 22

""",
    )
    text = sub(
        text,
        """        local tailLabel = nil
        if height > NOTIFY_ROW then
            tailLabel = text(row, string.sub(body, NOTIFY_CHARS + 1, NOTIFY_CHARS * 2), 11, colors.muted)
            tailLabel.Font = Enum.Font.Gotham
            tailLabel.TextXAlignment = Enum.TextXAlignment.Left
            tailLabel.Position = UDim2.fromOffset(110, NOTIFY_ROW - 2)
            tailLabel.Size = UDim2.fromOffset(216, NOTIFY_TAIL - 2)
            tailLabel.ZIndex = 22
            tailLabel.TextTruncate = Enum.TextTruncate.AtEnd
        end

""",
        "",
    )
    text = sub(
        text,
        """        local function repaint()
            bodyLabel.Text = string.upper(string.sub(body, 1, NOTIFY_CHARS))
            if tailLabel then
                tailLabel.Text = string.sub(body, NOTIFY_CHARS + 1, NOTIFY_CHARS * 2)
            end
        end
""",
        """        local function repaint()
            bodyLabel.Text = notifyClip(body)
            -- the label only takes the lines the message actually needs, so a short notice
            -- never leaves an invisible five-line box hanging past its row
            bodyLabel.Size = UDim2.fromOffset(NOTIFY_TEXT_W, math.min(NOTIFY_LINES, notifyLines(body)) * NOTIFY_TAIL)
        end
""",
    )
    text = sub(
        text,
        """            local nextHeight = notifyHeight(body)
            if nextHeight ~= entry.height then
                if nextHeight > NOTIFY_ROW and not tailLabel then
                    tailLabel = text(row, "", 11, colors.muted)
                    tailLabel.Font = Enum.Font.Gotham
                    tailLabel.TextXAlignment = Enum.TextXAlignment.Left
                    tailLabel.Position = UDim2.fromOffset(110, NOTIFY_ROW - 2)
                    tailLabel.Size = UDim2.fromOffset(216, NOTIFY_TAIL - 2)
                    tailLabel.ZIndex = 22
                    tailLabel.TextTruncate = Enum.TextTruncate.AtEnd
                end
                entry.height = nextHeight
                row.Size = UDim2.fromOffset(NOTIFY_WIDTH, nextHeight)
                stripe.Size = UDim2.fromOffset(3, nextHeight - 12)
                fuse.Position = UDim2.fromOffset(0, nextHeight - 2)
                relayout()
            end
""",
        """            local nextHeight = notifyHeight(body)
            repaint()
            if nextHeight ~= entry.height then
                entry.height = nextHeight
                row.Size = UDim2.fromOffset(NOTIFY_WIDTH, nextHeight)
                stripe.Size = UDim2.fromOffset(3, nextHeight - 12)
                fuse.Position = UDim2.fromOffset(0, nextHeight - 2)
                relayout()
            end
""",
    )

    # --- 4. colour picker: bright tracks, an indicator that follows the value
    # the constants have to be declared ahead of dragBar -- Lua locals are only visible
    # below their declaration, and dragBar is the first thing that uses them
    text = sub(
        text,
        """            local function dragBar(parent, sequence, onValue, caption, orderValue)
                -- one 18px row: caption column on the left, the track filling the rest
""",
        """            local PICKER_HEADER, PICKER_ROWS, PICKER_ROW_H, PICKER_GAP = 30, 4, 22, 6
            local PICKER_READOUT, PICKER_PAD = 16, 12
            local PICKER_LABEL, PICKER_KNOB, PICKER_TRACK = 58, 5, 14

            local function dragBar(parent, sequence, onValue, caption, orderValue)
                -- one row: a caption column wide enough for the whole word, then the track
                local holder = make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, PICKER_ROW_H) }, parent)
""",
    )
    text = sub(
        text,
        """            local PICKER_HEADER, PICKER_ROWS, PICKER_ROW_H, PICKER_GAP = 30, 4, 18, 6
            local PICKER_READOUT, PICKER_PAD = 16, 10
""",
        "",
    )
    text = sub(
        text,
        """                local holder = make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 18) }, parent)
                holder.LayoutOrder = (orderValue or 1) * 10
""",
        """                holder.LayoutOrder = (orderValue or 1) * 10
""",
    )
    text = sub(
        text,
        """                local tag = text(holder, caption, 10, colors.muted)
                tag.Position, tag.Size, tag.ZIndex = UDim2.fromOffset(0, 0), UDim2.fromOffset(34, 18), 2
                tag.TextXAlignment = Enum.TextXAlignment.Left
                tag.TextTruncate = Enum.TextTruncate.AtEnd
                local bar = button(holder, "")
                bar.AnchorPoint, bar.Position, bar.Size = Vector2.new(0, 0.5), UDim2.new(0, 40, 0.5, 0), UDim2.new(1, -44, 0, 12)
                bar.BackgroundColor3 = colors.window
""",
        """                local tag = text(holder, caption, 10, colors.silver)
                tag.Position, tag.Size, tag.ZIndex = UDim2.fromOffset(0, 0), UDim2.fromOffset(PICKER_LABEL, PICKER_ROW_H), 2
                tag.TextXAlignment = Enum.TextXAlignment.Left
                tag.TextYAlignment = Enum.TextYAlignment.Center
                tag.TextTruncate = Enum.TextTruncate.AtEnd
                local bar = button(holder, "")
                bar.AnchorPoint = Vector2.new(0, 0.5)
                bar.Position = UDim2.new(0, PICKER_LABEL + 10, 0.5, 0)
                -- the track stops short of the row's right edge: that gap is where the
                -- indicator sits when the value is 1, so it never leaves the rounded end
                bar.Size = UDim2.new(1, -(PICKER_LABEL + 10 + PICKER_KNOB + 8), 0, PICKER_TRACK)
                -- a track is a colour ramp and nothing else.  Tinting it with the window
                -- colour is what made Hue/Saturation/Value look like four black bars.
                bar.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
""",
    )
    text = sub(
        text,
        """                round(bar, 6)
                local barEdge = outline(bar)
                barEdge.Color = colors.border
                barEdge.Transparency = 0.5
""",
        """                round(bar, PICKER_TRACK / 2)
                local barEdge = outline(bar)
                barEdge.Color = colors.border
                barEdge.Transparency = 0.45
""",
    )
    text = sub(
        text,
        """                local knob = make("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = colors.silver, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(4, 16), Position = UDim2.new(0, 2, 0.5, 0),
                }, bar)
                round(knob, 2)
                local stroke = outline(knob)
                stroke.Color = Color3.fromRGB(15, 15, 15)
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        onValue(math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1))
                    end
                end
""",
        """                local knob = make("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(248, 248, 252),
                    BorderSizePixel = 0, ZIndex = 4,
                    Size = UDim2.fromOffset(PICKER_KNOB, PICKER_ROW_H - 6), Position = UDim2.new(0, 0, 0.5, 0),
                }, bar)
                round(knob, 2)
                local stroke = outline(knob)
                stroke.Color = Color3.fromRGB(18, 18, 22)
                local channel = { Bar = bar, Gradient = gradient, Knob = knob, Edge = barEdge, Value = 0 }
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        local ratio = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
                        -- the indicator is moved here, not in the value callback: dragging
                        -- used to repaint the swatch and leave the white line where it was
                        channel.Place(ratio)
                        onValue(ratio)
                    end
                end
""",
    )
    text = sub(
        text,
        """                return {
                    Bar = bar, Gradient = gradient, Knob = knob, Edge = barEdge,
                    Update = function(x) update(x) end,
                    -- the knob is nudged back by half its own width at both ends so it
                    -- never hangs outside the rounded track
                    Place = function(t)
                        local ratio = math.clamp(t, 0, 1)
                        knob.Position = UDim2.new(ratio, (0.5 - ratio) * 4, 0.5, 0)
                    end,
                }
""",
        """                -- one door for the indicator, so the pointer, the value setters and opening
                -- the editor cannot disagree about where it stands
                function channel.Place(t)
                    local ratio = math.clamp(t, 0, 1)
                    channel.Value = ratio
                    knob.Position = UDim2.new(ratio, (0.5 - ratio) * PICKER_KNOB, 0.5, 0)
                end
                channel.Update = update
                return channel
""",
    )
    text = sub(
        text,
        """                local function rampVib()
                    return ColorSequence.new(Color3.new(0, 0, 0), Color3.fromHSV(hue, sat, 1))
                end
""",
        """                local function rampVib()
                    return ColorSequence.new(Color3.new(0, 0, 0), Color3.fromHSV(hue, sat, 1))
                end
                local function rampAlpha()
                    return ColorSequence.new(Color3.fromRGB(250, 250, 252), Color3.fromHSV(hue, sat, vib))
                end
""",
    )
    text = sub(
        text,
        """                local function syncRamps()
                    if control.Channels.sat and control.Channels.sat.Gradient then
                        control.Channels.sat.Gradient.Color = rampSat()
                    end
                    if control.Channels.vib and control.Channels.vib.Gradient then
                        control.Channels.vib.Gradient.Color = rampVib()
                    end
                end
""",
        """                local function syncRamps()
                    -- every ramp depends on channels other than its own, so all three are
                    -- rebuilt together: dragging Saturation used to leave Value stale
                    local tracks = {
                        { key = "sat", ramp = rampSat() },
                        { key = "vib", ramp = rampVib() },
                        { key = "alpha", ramp = rampAlpha() },
                    }
                    for _, track in ipairs(tracks) do
                        local channel = control.Channels[track.key]
                        if channel and channel.Gradient then
                            channel.Gradient.Color = track.ramp
                        end
                    end
                end
""",
    )
    text = sub(
        text,
        """                control.Channels.hue = dragBar(editor, rainbow, function(t) hue = t; syncRamps(); emit() end, "Hue", 1)
                control.Channels.sat = dragBar(editor, rampSat(), function(t) sat = t; syncRamps(); emit() end, "Sat", 2)
                control.Channels.vib = dragBar(editor, rampVib(), function(t) vib = t; emit() end, "Val", 3)
                control.Channels.alpha = dragBar(editor, ColorSequence.new(Color3.fromRGB(235, 225, 225), Color3.fromRGB(20, 20, 20)), function(t) alpha = t; emit() end, "Apl", 4)
""",
        """                control.Channels.hue = dragBar(editor, rainbow, function(t) hue = t; syncRamps(); emit() end, "Hue", 1)
                control.Channels.sat = dragBar(editor, rampSat(), function(t) sat = t; syncRamps(); emit() end, "Saturation", 2)
                control.Channels.vib = dragBar(editor, rampVib(), function(t) vib = t; syncRamps(); emit() end, "Value", 3)
                control.Channels.alpha = dragBar(editor, rampAlpha(), function(t) alpha = t; emit() end, "Alpha", 4)

                local function placeAll()
                    for _, key in ipairs({ "hue", "sat", "vib", "alpha" }) do
                        control.Channels[key].Place(({ hue = hue, sat = sat, vib = vib, alpha = alpha })[key])
                    end
                end
                -- the alpha bar fades from clear to the picked colour instead of going
                -- light-grey-to-black, which is why it reads as alpha
                pcall(function()
                    control.Channels.alpha.Gradient.Transparency = NumberSequence.new(
                        NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0))
                end)
                syncRamps()
                placeAll()
""",
    )
    text = sub(
        text,
        """                function control:Open(state)
                    editor.Visible = state == nil and not editor.Visible or (state and true or false)
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and pickerHeight() or PICKER_HEADER)
                    tab:Invalidate()
                end
""",
        """                function control:Open(state)
                    editor.Visible = state == nil and not editor.Visible or (state and true or false)
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and pickerHeight() or PICKER_HEADER)
                    placeAll()
                    tab:Invalidate()
                    -- AbsoluteContentSize settles a heartbeat after the child is resized, so
                    -- a group measured synchronously here ends up one step short and clips
                    -- the hex readout at the bottom of the card
                    task.defer(function()
                        placeAll()
                        tab:Invalidate()
                    end)
                end
""",
    )
    text = sub(
        text,
        """                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    control.Channels.hue.Place(hue)
                    control.Channels.sat.Place(sat)
                    control.Channels.vib.Place(vib)
                    control.Channels.alpha.Place(alpha)
                    syncRamps()
""",
        """                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    syncRamps()
                    placeAll()
""",
    )
    text = sub(
        text,
        """                control:SetColor(config.Value or Color3.fromRGB(255, 255, 255), config.Transparency or 0)
""",
        """                control:SetColor(config.Value or config.Default or Color3.fromRGB(255, 255, 255), config.Transparency or 0)
                control:Open(false)
""",
    )
    # ------------------------------------------------------------------ knobs
    # Photo feedback on the switch: the knob turned white when a toggle was on
    # and it teleported between ends. Red = off, green = on, and it slides.
    text = sub(
        text,
        r"""                local dot = make("Frame", {
                    BackgroundColor3 = colors.muted, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3),
                }, switch)
                round(dot, 7)
                local value = config.Value == true
                local control = {}
                local function render()
                    dot.Position = value and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
                    dot.BackgroundColor3 = value and Color3.fromRGB(248, 246, 246) or colors.muted
                    switch.BackgroundColor3 = value and colors.accent or colors.recess
                    switchEdge.Transparency = value and 0.45 or 0.4
                    switch.Size = UDim2.fromOffset(40, 20)
                end
""",
        r"""                local KNOB_ON, KNOB_OFF = Color3.fromRGB(96, 214, 140), Color3.fromRGB(226, 84, 84)
                local TRACK_ON, TRACK_OFF = Color3.fromRGB(24, 54, 40), Color3.fromRGB(56, 30, 32)
                local dot = make("Frame", {
                    Name = "Knob", BackgroundColor3 = KNOB_OFF, BorderSizePixel = 0,
                    Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3),
                }, switch)
                round(dot, 7)
                local value = config.Value == true
                local control = {}
                local function render(instant)
                    -- the knob carries the state: red off, green on, never white
                    local target = value and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
                    local tint = value and KNOB_ON or KNOB_OFF
                    dot.BackgroundColor3 = tint
                    switch.BackgroundColor3 = value and TRACK_ON or TRACK_OFF
                    switchEdge.Color = tint
                    switchEdge.Transparency = value and 0.45 or 0.5
                    switch.Size = UDim2.fromOffset(40, 20)
                    if instant then
                        dot.Position = target
                    else
                        local slid = pcall(function()
                            TweenService:Create(dot, TweenInfo.new(0.18, Enum.EasingStyle.Quad,
                                Enum.EasingDirection.Out), { Position = target }):Play()
                        end)
                        if not slid then dot.Position = target end
                    end
                end
""",
    )
    text = sub(
        text,
        r"""                switch.MouseLeave:Connect(render)
                render()
                control.Frame, control.TitleLabel, control.Switch = frame, label, switch""",
        r"""                switch.MouseLeave:Connect(function() render(true) end)
                render(true)
                control.Frame, control.TitleLabel, control.Switch = frame, label, switch""",
    )

    # ------------------------------------------------------------ color picker
    # The card could only be dismissed by hitting the same swatch that opens it,
    # and once closed the swatch sat on a dark row with a dark border, so a picked
    # colour looked identical to no colour. Now: a plate + light edge behind the
    # swatch, the hex printed in the row, and a Close button inside the card.
    text = sub(
        text,
        r"""                local label = text(frame, tostring(config.Title or "Color"), 12, colors.text)
                label.Font = Enum.Font.Gotham
                label.Position, label.Size = UDim2.fromOffset(5, 0), UDim2.new(1, -62, 1, 0)
                label.TextTruncate, label.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local swatch = button(frame, "")""",
        r"""                local label = text(frame, tostring(config.Title or "Color"), 12, colors.text)
                label.Font = Enum.Font.Gotham
                label.Position, label.Size = UDim2.fromOffset(5, 0), UDim2.new(1, -118, 1, 0)
                label.TextTruncate, label.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local swatch = button(frame, "")""",
    )
    text = sub(
        text,
        r"""                local swatchEdge = outline(swatch)
                swatchEdge.Color = colors.border
                swatchEdge.Transparency = 0.3
                local editor = make("Frame", {""",
        r"""                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0.5), UDim2.new(1, -5, 0.5, 0), UDim2.fromOffset(46, 24)
                local swatchEdge = outline(swatch)
                swatchEdge.Color = colors.silver
                swatchEdge.Transparency = 0.45
                -- plate behind the swatch: without it a dark picked colour read as
                -- "nothing selected" once the card was closed
                local swatchPlate = make("Frame", {
                    Name = "SwatchPlate", BackgroundColor3 = Color3.fromRGB(18, 18, 20),
                    BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
                    Position = UDim2.new(1, -3, 0.5, 0), Size = UDim2.fromOffset(50, 28),
                }, frame)
                round(swatchPlate, 7)
                swatchPlate.ZIndex = swatch.ZIndex - 1
                swatch.ZIndex = swatchPlate.ZIndex + 1
                local swatchHex = text(frame, "#ffffff", 11, colors.silver)
                swatchHex.Name = "SwatchHex"
                swatchHex.Font = Enum.Font.Code
                swatchHex.AnchorPoint = Vector2.new(1, 0.5)
                swatchHex.Position = UDim2.new(1, -58, 0.5, 0)
                swatchHex.Size = UDim2.fromOffset(46, 16)
                swatchHex.TextXAlignment = Enum.TextXAlignment.Right
                local editor = make("Frame", {""",
    )
    text = sub(
        text,
        r"""                local readout = text(editor, "#ffffff", 10, colors.muted)
                readout.LayoutOrder = 90
                readout.Size = UDim2.new(1, 0, 0, PICKER_READOUT)
                readout.TextTruncate = Enum.TextTruncate.AtEnd""",
        r"""                local readout = text(editor, "#ffffff", 10, colors.muted)
                readout.LayoutOrder = 90
                readout.Size = UDim2.new(1, 0, 0, PICKER_READOUT)
                readout.TextTruncate = Enum.TextTruncate.AtEnd
                local closeRow = make("Frame", {
                    Name = "CloseRow", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 91,
                }, editor)
                local closePicker = button(closeRow, "Close")
                closePicker.Font, closePicker.TextSize = Enum.Font.GothamMedium, 11
                closePicker.TextColor3 = colors.silver
                closePicker.BackgroundColor3 = colors.card
                closePicker.Position, closePicker.Size = UDim2.new(1, -1, 0, 0), UDim2.fromOffset(60, 22)
                round(closePicker, 5)
                local closeEdge = outline(closePicker)
                closeEdge.Color = colors.border
                closeEdge.Transparency = 0.3
                closePicker.Activated:Connect(function() control:Open(false) end)""",
    )
    text = sub(
        text,
        r"""                local function emit()
                    local picked = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundColor3 = picked
                    swatch.BackgroundTransparency = 1 - alpha
                    readout.Text = ("#%02x%02x%02x  %d%%"):format(
                        math.floor(picked.R * 255 + 0.5), math.floor(picked.G * 255 + 0.5),
                        math.floor(picked.B * 255 + 0.5), math.floor(alpha * 100 + 0.5))""",
        r"""                local function emit()
                    local picked = Color3.fromHSV(hue, sat, vib)
                    local hex = ("#%02x%02x%02x"):format(
                        math.floor(picked.R * 255 + 0.5), math.floor(picked.G * 255 + 0.5),
                        math.floor(picked.B * 255 + 0.5))
                    swatch.BackgroundColor3 = picked
                    swatch.BackgroundTransparency = 1 - alpha
                    swatchHex.Text = hex
                    swatchHex.TextColor3 = (sat < 0.2 and vib < 0.35) and colors.silver or picked
                    readout.Text = hex .. "  " .. math.floor(alpha * 100 + 0.5) .. "%"
""",
    )
    text = sub(
        text,
        r"""                function control:Open(state)
                    editor.Visible = state == nil and not editor.Visible or (state and true or false)""",
        r"""                function control:Open(state)
                    if state == nil then
                        editor.Visible = not editor.Visible
                    else
                        editor.Visible = state and true or false
                    end""",
    )
    text = sub(
        text,
        r"""                swatch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open()
                end)
                control:SetColor(config.Value or config.Default or Color3.fromRGB(255, 255, 255), config.Transparency or 0)
                control:Open(false)""",
        r"""                swatch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open(not editor.Visible)
                end)
                local function setColor(picked, transparency)
                    if typeof(picked) == "Color3" then
                        hue, sat, vib = picked:ToHSV()
                    end
                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    syncRamps()
                    placeAll()
                    swatch.BackgroundColor3 = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundTransparency = 1 - alpha
                    emit()
                end
                control.SetColor = function(_, picked, transparency)
                    setColor(picked, transparency)
                end
                local seeded = config.Value or config.Default or Color3.fromRGB(255, 255, 255)
                hue, sat, vib = seeded:ToHSV()
                alpha = math.clamp(1 - (tonumber(config.Transparency) or 0), 0, 1)
                syncRamps()
                placeAll()
                setColor(seeded, config.Transparency or 0)
                control:Open(false)""",
    )

    # --------------------------------------------------------- dropdown avatars
    # Player rows in the target / player lists used to be plain text. The script
    # hands the dropdown Player instances (and some lists print "name (id)"), so
    # wherever a numeric user id can be recovered the row now gets a head shot.
    text = sub(
        text,
        r"""                local function captionFor(item)
                    if type(config.FormatOption) == "function" then
                        local ok, result = pcall(config.FormatOption, item)
                        if ok and result ~= nil then return tostring(result) end
                    end
                    return tostring(item)
                end
""",
        r"""                local function captionFor(item)
                    if type(config.FormatOption) == "function" then
                        local ok, result = pcall(config.FormatOption, item)
                        -- "???" is what the script's own formatter answers for any value it
                        -- cannot resolve to a player that is still here: a list of names would
                        -- print three question marks where the row should print the name
                        if ok and result ~= nil and not tostring(result):find("^%?+") then
                            return tostring(result)
                        end
                    end
                    if typeof ~= nil and typeof(item) == "Instance" and item.Name ~= nil then
                        return "@" .. tostring(item.Name)
                    end
                    return tostring(item)
                end

                -- Player rows.  The head shot used to be drawn only where a numeric user id
                -- could be recovered from the row, so in a list of names most rows had no
                -- profile slot at all, and the ones that did pointed at an rbxthumb url that
                -- many clients never resolve -- the row showed its dark plate and nothing else.
                -- Now: the player is looked up by name when the value is only a caption, every
                -- row of a player list reserves its slot, the picture is fetched through the
                -- same API the script's own ESP uses, and an unresolvable player still gets a
                -- plate with their initial instead of a hole.
                local function nameHint(item)
                    local caption = captionFor(item)
                    -- the script's own formatter prints "???" for a value it cannot resolve to
                    -- a player any more; the raw string is still the best name available here
                    if caption == nil or tostring(caption):find("?", 1, true) == 1 then
                        caption = tostring(item)
                    end
                    caption = tostring(caption):gsub("%s*%([^)]*%)%s*$", "")
                    caption = tostring(caption):gsub("^@", "")
                    return (tostring(caption):match("^%s*(.-)%s*$")) or ""
                end

                local function playerFor(item)
                    local direct = nil
                    pcall(function()
                        if typeof(item) == "Instance" and item:IsA("Player") then direct = item end
                    end)
                    if direct ~= nil then return direct end
                    local wanted = string.lower(nameHint(item))
                    if wanted == "" then return nil end
                    wanted = string.gsub(wanted, "^@", "")
                    local roster = {}
                    pcall(function() roster = Players:GetPlayers() end)
                    for _, player in ipairs(roster) do
                        local names = {
                            string.lower(tostring(player.Name or "")),
                            string.lower(tostring(player.DisplayName or player.Name or "")),
                        }
                        for _, name in ipairs(names) do
                            if name ~= "" and (name == wanted or string.find(wanted, name, 1, true)) then
                                return player
                            end
                        end
                    end
                    return nil
                end

                -- a row belongs to a player list when the list says so, when the value is a
                -- Player, or when a caption resolves to somebody in the server.  A team list is
                -- excluded by hand: it is filled from the same Places service and its names can
                -- collide with a player's.
                local specialPlayer = config.SpecialType == "Player"
                local teamList = config.SpecialType == "Team"

                local function playerRow(item)
                    if teamList then return false end
                    return specialPlayer or playerFor(item) ~= nil
                end

                -- An id is worth having even when the row cannot be matched to somebody in this
                -- server.  The script's own caption prints "name (@userid)" for rows it cannot
                -- resolve to a live player, and a name can be turned into an id by the players
                -- service, so a row only falls back to an initial when neither route answers.
                local function idFromValue(value)
                    local id = tonumber(value)
                    if id == nil then return nil end
                    id = math.floor(id)
                    -- roblox user ids are int64; the recent ranges sit far above 1e10, so an
                    -- upper bound this low silently cost rows their faces
                    if id > 0 and id < 1000000000000000 then return id end
                    return nil
                end
                local function idFromText(value)
                    local words = tostring(value)
                    for digits in words:gmatch("@(%d+)") do return idFromValue(digits) end
                    for digits in words:gmatch("%((%d+)%)") do return idFromValue(digits) end
                    for digits in words:gmatch("(%d%d%d%d%d+)") do return idFromValue(digits) end
                    return nil
                end
                local function avatarIdFor(item)
                    if teamList then return nil end
                    local probe = playerFor(item)
                    if probe == nil and specialPlayer then probe = item end
                    local id = nil
                    if probe ~= nil then
                        pcall(function() id = idFromValue(probe.UserId) end)
                        if id == nil and type(probe) == "table" then
                            id = idFromValue(rawget(probe, "UserId"))
                        end
                    end
                    -- a whitelist saved as bare ids, and the "@<id>" handles the formatter prints
                    if id == nil then id = idFromText(item) end
                    if id == nil then id = idFromValue(item) end
                    return id
                end

                -- every face goes through the same worker: a cache, then the thumbnail api in
                -- the shapes a rate-limited or partially blocked client still answers, then a
                -- single retry a second later
                local fetchedFaces = {}
                local function headShotUrl(id)
                    return "rbxthumb://type=AvatarHeadShot&id=" .. tostring(id) .. "&w=144&h=144"
                end
                local function showFace(face, mark, content)
                    if type(content) ~= "string" or content == "" then return false end
                    if face.Parent ~= nil then face.Image = content end
                    if mark ~= nil and mark.Parent ~= nil then mark:Destroy() end
                    return true
                end
                local function fetchFace(face, mark, id, name, retry)
                    if face.Parent == nil then return end

                    -- a row that names somebody this server holds no player for: the players
                    -- service can still answer for the account, and that id is the face
                    if id == nil and type(name) == "string" and name:find("%a") then
                        local looked = nil
                        pcall(function() looked = Players:GetUserIdFromNameAsync(name) end)
                        id = idFromValue(looked)
                        if id ~= nil then fetchedFaces[name] = id end
                    elseif id == nil then
                        id = fetchedFaces[name]
                    end

                    if id == nil then return end
                    local cached = fetchedFaces[id]
                    if showFace(face, mark, cached) then return end

                    local content
                    local shapes = {
                        { Enum.ThumbnailType.AvatarBust, Enum.ThumbnailSize.Size150x150 },
                        { Enum.ThumbnailType.AvatarBust, Enum.ThumbnailSize.Size48x48 },
                        { Enum.ThumbnailType.AvatarImage, Enum.ThumbnailSize.Size150x150 },
                    }
                    for _, shape in ipairs(shapes) do
                        pcall(function()
                            content = Players:GetUserThumbnailAsync(id, shape[1], shape[2])
                        end)
                        if type(content) == "string" and content ~= "" then break end
                        pcall(function()
                            content = Players:GetUserThumbnail(id, shape[1], shape[2])
                        end)
                        if type(content) == "string" and content ~= "" then break end
                    end

                    if showFace(face, mark, content) then
                        fetchedFaces[id] = content
                        return
                    end

                    if retry ~= false then
                        task.delay(1, fetchFace, face, mark, id, name, false)
                        return
                    end

                    -- nothing answered: the head-shot url is still a better guess than a letter,
                    -- and an id we hold is worth keeping for the next repaint
                    if face.Parent ~= nil and tostring(face.Image) == "" then
                        face.Image = headShotUrl(id)
                    end
                    if mark ~= nil and mark.Parent ~= nil then mark:Destroy() end
                end

                local function decorateOption(option, item)
                    if not playerRow(item) then
                        return
                    end
                    local id = avatarIdFor(item)
                    local word = nameHint(item)
                    option.AutomaticSize = Enum.AutomaticSize.None
                    option.Size = UDim2.new(1, 0, 0, 28)
                    option.Text = ""
                    local plate = make("Frame", {
                        Name = "AvatarPlate", BackgroundColor3 = Color3.fromRGB(40, 25, 28),
                        BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
                        Position = UDim2.new(0, 6, 0.5, 0), Size = UDim2.fromOffset(22, 22),
                    }, option)
                    round(plate, 11)
                    local face = make("ImageLabel", {
                        Name = "Avatar", BackgroundTransparency = 1, BorderSizePixel = 0,
                        Position = UDim2.fromOffset(1, 1), Size = UDim2.fromOffset(20, 20),
                        Image = id and headShotUrl(id) or (fetchedFaces[word] or ""),
                    }, plate)
                    round(face, 10)
                    if type(fetchedFaces[id]) == "string" then
                        face.Image = fetchedFaces[id]
                    end
                    local mark = nil
                    if id == nil and tostring(face.Image) == "" then
                        local head = string.upper(string.sub(word, 1, 1))
                        pcall(function()
                            if utf8 ~= nil and word ~= "" then
                                head = string.upper(utf8.char(utf8.codepoint(word, 1)))
                            end
                        end)
                        mark = text(plate, head, 11, colors.silver)
                        mark.Name = "AvatarFallback"
                        mark.Position = UDim2.fromOffset(0, 0)
                        mark.Size = UDim2.new(1, 0, 1, 0)
                        mark.BackgroundTransparency = 1
                    end
                    -- GetUserThumbnailAsync yields, so the row paints at once and the worker
                    -- fills the face in; a row without an id asks the players service for one
                    task.spawn(fetchFace, face, mark, id, word)
                    local caption = text(option, captionFor(item), 12, colors.text)
                    caption.Name = "Caption"
                    caption.Font = Enum.Font.Gotham
                    caption.Position = UDim2.new(0, 34, 0, 0)
                    caption.Size = UDim2.new(1, -40, 1, 0)
                    caption.TextXAlignment = Enum.TextXAlignment.Left
                    caption.TextYAlignment = Enum.TextYAlignment.Center
                    caption.TextWrapped, caption.TextTruncate = true, Enum.TextTruncate.AtEnd
                end
""",
    )
    text = sub(
        text,
        r"""                        option.AutomaticSize = Enum.AutomaticSize.Y
                        if disabledSet[item] then
                            option.Active = false
                            option.BackgroundTransparency = 0.55
                            option.TextColor3 = colors.muted
                        else""",
        r"""                        option.AutomaticSize = Enum.AutomaticSize.Y
                        decorateOption(option, item)
                        if disabledSet[item] then
                            option.Active = false
                            option.BackgroundTransparency = 0.55
                            option.TextColor3 = colors.muted
                            local caption = option:FindFirstChild("Caption")
                            if caption then caption.TextColor3 = colors.muted end
                        else""",
    )
    text = sub(
        text,
        r"""                        if multi and selected[item] then
                            option.BackgroundColor3 = colors.hover
                            option.TextColor3 = colors.silver
                        end""",
        r"""                        if multi and selected[item] then
                            option.BackgroundColor3 = colors.hover
                            option.TextColor3 = colors.silver
                            local caption = option:FindFirstChild("Caption")
                            if caption then caption.TextColor3 = colors.silver end
                        end""",
    )

    # ------------------------------------------------------------ sidebar search
    # The box in the sidebar was never connected to anything. It now indexes every
    # section header and every control caption on every page, hides what does not
    # match, marks the page buttons that hold matches and opens the best page.
    text = sub(
        text,
        r"""            local tab, nextOrder, sectionOrder, group, host = {}, 0, 0, nil, nil""",
        r"""            local tab, nextOrder, sectionOrder, group, host = {}, 0, 0, nil, nil
            local searchRows, searchSections = {}, {}""",
    )
    text = sub(
        text,
        r"""                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                table.insert(groups, { frame = thisGroup, resize = resizeGroup })""",
        r"""                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                table.insert(groups, { frame = thisGroup, resize = resizeGroup })
                table.insert(searchSections, {
                    frame = thisGroup, page = page,
                    title = string.lower(tostring(titleText)), hits = 0,
                })""",
    )
    text = sub(
        text,
        r"""            local function nextItem(instance, height)
                nextOrder = nextOrder + 1
                instance.LayoutOrder = nextOrder
                instance.Size = UDim2.new(1, 0, 0, height)
                return instance
            end""",
        r"""            local function nextItem(instance, height)
                nextOrder = nextOrder + 1
                instance.LayoutOrder = nextOrder
                instance.Size = UDim2.new(1, 0, 0, height)
                table.insert(searchRows, { frame = instance, group = instance.Parent, page = page, shown = nil })
                return instance
            end""",
    )
    text = sub(
        text,
        r"""                local label = text(stack, (config.Parent and "  " or "") .. tostring(config.Title or ""), 13)
                label.Name, label.LayoutOrder = "Title", 1""",
        r"""                local label = text(stack, (config.Parent and "  " or "") .. tostring(config.Title or ""), 13)
                label.Name, label.LayoutOrder = "Title", 1
                searchCaptions[parent] = tostring(config.Title or "")""",
    )
    text = sub(
        text,
        r"""            tab.Frame, tab.NavButton, tab.Title = page, nav, tostring(config.Title or "Page")""",
        r"""            for _, entry in ipairs(pages) do
                if entry.page == page then
                    entry.title = string.lower(tostring(config.Title or "Page"))
                    entry.searchRows, entry.searchSections = searchRows, searchSections
                end
            end
            tab.Frame, tab.NavButton, tab.Title = page, nav, tostring(config.Title or "Page")""",
    )
    text = sub(
        text,
        r"""        window.SearchBox = search""",
        r"""        local searchBadge = text(search, "", 10, colors.muted)
        searchBadge.Name = "SearchBadge"
        searchBadge.AnchorPoint = Vector2.new(1, 0.5)
        searchBadge.Position = UDim2.new(1, -6, 0.5, 0)
        searchBadge.Size = UDim2.fromOffset(46, 14)
        searchBadge.TextXAlignment = Enum.TextXAlignment.Right
        search.PlaceholderText = "Search all pages"

        local function applySearch()
            local needle = string.lower(string.match(tostring(search.Text or ""), "^%s*(.-)%s*$") or "")
            local bestPage, bestCount = nil, 0
            local grandTotal = 0
            for _, entry in ipairs(pages) do
                local rows, sections = entry.searchRows, entry.searchSections
                if rows then
                    local counts = {}
                    for _, section in ipairs(sections) do
                        section.hits = 0
                        counts[section.frame] = 0
                    end
                    for _, rowEntry in ipairs(rows) do
                        local frame = rowEntry.frame
                        local caption = searchCaptions[frame]
                        -- a row with no caption of its own (dividers, sub-tab panels,
                        -- spacers) is structure: it never hides and never counts as a hit
                        local named = caption ~= nil and needle ~= ""
                        local matched = named
                            and string.find(string.lower(tostring(caption)), needle, 1, true) ~= nil
                        if named and not matched then
                            if rowEntry.shown == nil then rowEntry.shown = frame.Visible end
                            frame.Visible = false
                        else
                            if rowEntry.shown ~= nil then
                                frame.Visible = rowEntry.shown and true or false
                                rowEntry.shown = nil
                            end
                            if matched then
                                entry.hits = (entry.hits or 0) + 1
                                if counts[frame.Parent] ~= nil then
                                    counts[frame.Parent] = counts[frame.Parent] + 1
                                end
                            end
                        end
                    end
                    for _, section in ipairs(sections) do
                        local named = needle ~= "" and string.find(section.title, needle, 1, true) ~= nil
                        if named then section.hits = section.hits + 1 end
                        section.frame.Visible = needle == "" or named or counts[section.frame] > 0
                    end
                end
                local titled = needle ~= "" and string.find(entry.title or "", needle, 1, true) ~= nil
                entry.nav.Visible = needle == "" or titled or (entry.hits or 0) > 0
                grandTotal = grandTotal + (entry.hits or 0)
                if (entry.hits or 0) > bestCount then bestPage, bestCount = entry.page, entry.hits end
            end
            for _, entry in ipairs(pages) do entry.hits = 0 end
            searchBadge.Text = (needle == "" and "" or tostring(grandTotal) .. " hit" .. (grandTotal == 1 and "" or "s"))
            if needle ~= "" and bestPage then show(bestPage) end
        end
        search:GetPropertyChangedSignal("Text"):Connect(applySearch)
        window.SearchBox = search
        window.ApplySearch = applySearch""",
    )

    # ============================================ polish 3: colour picker dismissal
    #
    # Straight off the Visuals screenshot: opening a colour row grows it from 30px to the full
    # height of the editor, and every control in its header was anchored to the *middle* of that
    # row.  The chip, its plate and the hex readout slid down with the panel, so the chip ended
    # up as a stray box at the bottom-right of the open editor -- and since the chip was the
    # only thing that closed it, that box was the only way out.  Fixes: the header band is
    # measured from the top of the row, the whole band toggles the editor, one editor is open at
    # a time, and a click anywhere outside the open row dismisses it.
    text = sub(
        text,
        """            function tab:ColorPicker(config)
                config = config or {}""",
        """            local openColor = nil

            -- the editor lives inside its row rather than in a floating window, so it has to
            -- dismiss itself the way a popup does: on any press that lands outside the row
            trackConn(UserInputService.InputBegan:Connect(function(input)
                if openColor == nil then return end
                if input.UserInputType ~= Enum.UserInputType.MouseButton1
                    and input.UserInputType ~= Enum.UserInputType.Touch then
                    return
                end
                local row = openColor.Frame
                if row == nil then
                    openColor = nil
                    return
                end
                -- a press that lands on the row itself belongs to its controls
                local inside = true
                pcall(function()
                    local origin, extent = row.AbsolutePosition, row.AbsoluteSize
                    local point = input.Position
                    inside = not (point.X < origin.X or point.X > origin.X + extent.X
                        or point.Y < origin.Y or point.Y > origin.Y + extent.Y)
                end)
                if inside then return end
                local dismiss = openColor
                openColor = nil
                pcall(function() dismiss:Open(false) end)
            end))

            function tab:ColorPicker(config)
                config = config or {}""",
    )
    text = sub(
        text,
        """                label.Position, label.Size = UDim2.fromOffset(5, 0), UDim2.new(1, -118, 1, 0)""",
        """                label.Position, label.Size = UDim2.fromOffset(18, 0), UDim2.new(1, -131, 0, PICKER_HEADER)""",
    )
    text = sub(
        text,
        """                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0.5), UDim2.new(1, -5, 0.5, 0), UDim2.fromOffset(46, 24)""",
        """                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0), UDim2.new(1, -5, 0, 3), UDim2.fromOffset(46, 24)""",
    )
    text = sub(
        text,
        """                    BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
                    Position = UDim2.new(1, -3, 0.5, 0), Size = UDim2.fromOffset(50, 28),
                }, frame)
                round(swatchPlate, 7)""",
        """                    BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
                    Position = UDim2.new(1, -3, 0, 1), Size = UDim2.fromOffset(50, 28),
                }, frame)
                round(swatchPlate, 7)""",
    )
    text = sub(
        text,
        """                swatchHex.AnchorPoint = Vector2.new(1, 0.5)
                swatchHex.Position = UDim2.new(1, -58, 0.5, 0)""",
        """                swatchHex.AnchorPoint = Vector2.new(1, 0)
                swatchHex.Position = UDim2.new(1, -58, 0, 7)""",
    )
    text = sub(
        text,
        """                local editor = make("Frame", {
                    Name = "Editor", BackgroundColor3 = colors.window, BorderSizePixel = 0,""",
        """                -- an expandable row says so, and the whole band answers the click: hitting a
                -- 46 pixel chip exactly was the other half of the complaint
                local headerHit = button(frame, "")
                headerHit.Name = "HeaderHit"
                headerHit.BackgroundTransparency = 1
                headerHit.AutoButtonColor = false
                headerHit.Position, headerHit.Size = UDim2.fromOffset(0, 0), UDim2.new(1, -56, 0, PICKER_HEADER)
                local caret = make("Frame", {
                    Name = "Caret", BackgroundColor3 = colors.muted, BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 7, 0.5, 0),
                    Size = UDim2.fromOffset(4, 12), ZIndex = 3,
                }, headerHit)
                round(caret, 2)
                local editor = make("Frame", {
                    Name = "Editor", BackgroundColor3 = colors.window, BorderSizePixel = 0,""",
    )
    text = sub(
        text,
        """                function control:Open(state)
                    if state == nil then
                        editor.Visible = not editor.Visible
                    else
                        editor.Visible = state and true or false
                    end
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and pickerHeight() or PICKER_HEADER)""",
        """                function control:Open(state)
                    if state == nil then
                        editor.Visible = not editor.Visible
                    else
                        editor.Visible = state and true or false
                    end
                    if editor.Visible then
                        -- two open editors in one section stack into each other; the second one
                        -- to be opened takes the room
                        local other = openColor
                        openColor = control
                        if other ~= nil and other ~= control then pcall(function() other:Open(false) end) end
                    elseif openColor == control then
                        openColor = nil
                    end
                    caret.BackgroundColor3 = editor.Visible and colors.accent or colors.muted
                    frame.Size = UDim2.new(1, 0, 0, editor.Visible and pickerHeight() or PICKER_HEADER)""",
    )
    text = sub(
        text,
        """                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    swatch.Active = not control.Disabled
                end""",
        """                function control:SetVisible(state)
                    frame.Visible = state and true or false
                    if not frame.Visible and openColor == control then openColor = nil end
                end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    swatch.Active = not control.Disabled
                    headerHit.Active = not control.Disabled
                end
                function control:IsOpen() return editor.Visible == true end""",
    )
    text = sub(
        text,
        """                swatch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Open(not editor.Visible)
                end)""",
        """                local function toggle()
                    if control.Disabled then return end
                    control:Open(not editor.Visible)
                end
                swatch.Activated:Connect(toggle)
                headerHit.Activated:Connect(toggle)
                control.Header, control.SwatchPlate = headerHit, swatchPlate
                control.Caret, control.Label = caret, label""",
    )

    io.open(DST, "w", encoding="utf-8").write(text)
    print("wrote %s (%d bytes, %d lines)" % (DST, len(text), text.count("\n")))


if __name__ == "__main__":
    main()
