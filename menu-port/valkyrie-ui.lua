local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Teams = game:GetService("Teams")

local LocalPlayer = Players.LocalPlayer

local function trackConn(conn)
    local env = (typeof(getgenv) == "function" and getgenv()) or _G
    env._NF_Conns = env._NF_Conns or {}
    if conn then table.insert(env._NF_Conns, conn) end
    return conn
end
do
    local env = (typeof(getgenv) == "function" and getgenv()) or _G
    if type(env._NF_Conns) == "table" then
        for _, c in ipairs(env._NF_Conns) do
            pcall(function() c:Disconnect() end)
        end
    end
    env._NF_Conns = {}
end

local UI = (function()
    local SECTION_HEADER, SECTION_TOP, SECTION_BOTTOM, SECTION_SIDE = 28, 8, 10, 12
    local colors = {
        window = Color3.fromRGB(20, 20, 20),
        panel = Color3.fromRGB(14, 10, 12),
        card = Color3.fromRGB(35, 35, 35),
        hover = Color3.fromRGB(55, 23, 27),
        border = Color3.fromRGB(60, 60, 60),
        text = Color3.fromRGB(235, 225, 225),
        muted = Color3.fromRGB(165, 150, 152),
        accent = Color3.fromRGB(200, 25, 35),
        recess = Color3.fromRGB(25, 25, 25),
        silver = Color3.fromRGB(255, 255, 255),
    }
    local api = {}
    local screen, main
    local ownedGuis = {}

    local colorBindings = {}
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
    end

    local function round(parent, radius)
        return make("UICorner", { CornerRadius = UDim.new(0, radius or 6) }, parent)
    end

    local function outline(parent)
        return make("UIStroke", { Color = colors.border, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
    end

    local function text(parent, value, size, color)
        return make("TextLabel", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.Code, RichText = true,
            Text = tostring(value or ""), TextSize = size or 15, TextColor3 = color or colors.text,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        }, parent)
    end

    local function button(parent, value)
        local b = make("TextButton", {
            BackgroundColor3 = colors.card, BorderSizePixel = 0, AutoButtonColor = false,
            Font = Enum.Font.Code, Text = value or "", TextSize = 15, TextColor3 = colors.text,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, parent)
        round(b, 3)
        outline(b)
        b.MouseEnter:Connect(function() b.BackgroundColor3 = colors.hover end)
        b.MouseLeave:Connect(function() b.BackgroundColor3 = colors.card end)
        return b
    end

    api.Colors = colors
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

    local function callback(options, ...)
        if type(options.Callback) ~= "function" then return end
        local ok, err = pcall(options.Callback, ...)
        if not ok then warn("[VALKYRIE UI] " .. tostring(options.Title) .. ": " .. tostring(err)) end
    end

    local notifyStack, notifyEntries = nil, {}
    -- One row per notice, written like a log line: [tag] text, with a fuse bar under it
    -- that drains over its lifetime.  Every row carries an explicit pixel height and every
    -- child is placed in pixels: a parent with AutomaticSize plus scale-sized children is a
    -- layout feedback loop that once turned a single toast into a full-screen column.
    local NOTIFY_WIDTH, NOTIFY_MAX = 404, 6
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
        local lines = math.min(NOTIFY_LINES, notifyLines(body))
        return math.max(NOTIFY_ROW, 6 + lines * NOTIFY_TAIL + 2)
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
        tagLabel.TextYAlignment = Enum.TextYAlignment.Top
        tagLabel.Position, tagLabel.Size, tagLabel.ZIndex = UDim2.fromOffset(12, 6), UDim2.fromOffset(98, 18), 22
        tagLabel.TextTruncate = Enum.TextTruncate.AtEnd

        local bodyLabel = text(row, notifyClip(body), 11, colors.silver)
        bodyLabel.Font = Enum.Font.GothamMedium
        bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
        bodyLabel.TextYAlignment = Enum.TextYAlignment.Top
        bodyLabel.TextWrapped = true
        bodyLabel.TextTruncate = Enum.TextTruncate.None
        bodyLabel.AutomaticSize = Enum.AutomaticSize.None
        bodyLabel.Position = UDim2.fromOffset(NOTIFY_TEXT_X, 6)
        bodyLabel.Size = UDim2.fromOffset(NOTIFY_TEXT_W, math.min(NOTIFY_LINES, notifyLines(body)) * NOTIFY_TAIL)
        bodyLabel.ZIndex = 22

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
            bodyLabel.Text = notifyClip(body)
            -- the label only takes the lines the message actually needs, so a short notice
            -- never leaves an invisible five-line box hanging past its row
            bodyLabel.Size = UDim2.fromOffset(NOTIFY_TEXT_W, math.min(NOTIFY_LINES, notifyLines(body)) * NOTIFY_TAIL)
        end

        -- reachable both as a method (note:ChangeDescription("txt")) and as a plain function:
        -- the first argument is only the object when it is the handle itself
        local function setBody(self, value)
            if self ~= handle then value = self end
            if entry.dismissed then return end
            body = notifyBody({ Content = value })
            local nextHeight = notifyHeight(body)
            repaint()
            if nextHeight ~= entry.height then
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
    end

    function api:CreateWindow(options)
        options = options or {}
        local env = (typeof(getgenv) == "function" and getgenv()) or _G
        if env.VALKYRIEGUI then pcall(function() env.VALKYRIEGUI:Destroy() end) end

        screen = make("ScreenGui", {
            Name = "VALKYRIEGUI", ResetOnSpawn = false, IgnoreGuiInset = true,
            ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 1000,
        })
        local parent
        if type(gethui) == "function" then
            local ok, result = pcall(gethui)
            if ok then parent = result end
        end
        local ok = pcall(function() screen.Parent = parent or game:GetService("CoreGui") end)
        if not ok then screen.Parent = LocalPlayer:WaitForChild("PlayerGui") end
        env.VALKYRIEGUI = screen
        table.insert(ownedGuis, screen)

        local windowWidth, windowHeight = 830, 600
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
            Position = mainPosition, Size = UDim2.fromOffset(windowWidth, windowHeight),
            BackgroundColor3 = colors.window, BorderSizePixel = 0, ClipsDescendants = true,
            Active = true,
        }, screen)
        local frameBorder = outline(main)
        frameBorder.Color = colors.accent
        local scale = make("UIScale", { Scale = tonumber(options.Scale) or 0.9 }, main)
        local top = make("Frame", {
            BackgroundColor3 = Color3.fromRGB(12, 8, 10), BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 38), Active = true,
        }, main)
        local logo = make("ImageLabel", {
            Name = "ValkLogo", Size = UDim2.fromOffset(24, 24), Position = UDim2.fromOffset(14, 7),
            BackgroundTransparency = 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Fit,
            Image = "rbxthumb://type=Asset&id=100969753210820&w=420&h=420",
        }, top)
        local title = text(top, tostring(options.Title or "VALKYRIE v1.1"), 13, colors.text)
        title.Font = Enum.Font.GothamBold
        title.Position, title.Size = UDim2.fromOffset(52, 0), UDim2.new(0, 410, 1, 0)
        local fpsLabel = text(top, "| FPS: --", 11, Color3.fromRGB(0, 229, 255))
        fpsLabel.Position, fpsLabel.Size = UDim2.fromOffset(470, 0), UDim2.fromOffset(105, 38)
        local frameCount, frameTime = 0, 0
        local fpsConnection = trackConn(RunService.RenderStepped:Connect(function(dt)
            frameCount, frameTime = frameCount + 1, frameTime + dt
            if frameTime >= 0.5 then
                fpsLabel.Text = string.format("| FPS: %d", math.floor(frameCount / frameTime + 0.5))
                frameCount, frameTime = 0, 0
            end
        end))
        screen.Destroying:Connect(function() fpsConnection:Disconnect() end)
        local minimize = button(top, "×")
        minimize.Font, minimize.TextSize = Enum.Font.GothamBold, 20
        minimize.AnchorPoint, minimize.Position, minimize.Size = Vector2.new(1, 0.5), UDim2.new(1, -5, 0.5, 0), UDim2.fromOffset(32, 30)
        local sheen = make("Frame", {
            BackgroundColor3 = colors.accent, BackgroundTransparency = 0.25, BorderSizePixel = 0,
            Position = UDim2.fromOffset(0, 37), Size = UDim2.new(1, 0, 0, 1),
        }, main)
        local sidebar = make("Frame", {
            Name = "Sidebar", BackgroundColor3 = colors.panel, BorderSizePixel = 0,
            Position = UDim2.fromOffset(0, 38), Size = UDim2.new(0, 170, 1, -38),
        }, main)
        make("Frame", { BackgroundColor3 = Color3.fromRGB(45, 15, 18), BorderSizePixel = 0, Position = UDim2.new(1, -1, 0, 0), Size = UDim2.new(0, 1, 1, 0) }, sidebar)
        local search = make("TextBox", {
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
        }, sidebar)
        make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, tabList)
        local tabsPadding = make("UIPadding", {}, tabList)
        tabsPadding.PaddingTop, tabsPadding.PaddingLeft, tabsPadding.PaddingRight = UDim.new(0, 10), UDim.new(0, 8), UDim.new(0, 8)
        local card = make("Frame", {
            Name = "PlayerCard", BackgroundColor3 = Color3.fromRGB(24, 15, 18), BorderSizePixel = 0,
            Position = UDim2.new(0, 8, 1, -56), Size = UDim2.new(1, -17, 0, 48),
        }, sidebar)
        round(card, 8)
        local avatar = make("ImageLabel", {
            BackgroundColor3 = Color3.fromRGB(40, 25, 28), BorderSizePixel = 0,
            Position = UDim2.fromOffset(8, 7), Size = UDim2.fromOffset(34, 34),
            Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(LocalPlayer.UserId) .. "&w=100&h=100",
        }, card)
        round(avatar, 18)
        local playerName = text(card, LocalPlayer.DisplayName or LocalPlayer.Name or "Player", 12, colors.text)
        playerName.Font = Enum.Font.GothamBold
        playerName.Position, playerName.Size = UDim2.fromOffset(50, 7), UDim2.new(1, -56, 0, 18)
        local playerHandle = text(card, "@" .. tostring(LocalPlayer.Name or "Player"), 10, colors.muted)
        playerHandle.Font = Enum.Font.Gotham
        playerHandle.Position, playerHandle.Size = UDim2.fromOffset(50, 25), UDim2.new(1, -56, 0, 14)
        local content = make("Frame", {
            BackgroundTransparency = 1, Position = UDim2.fromOffset(170, 38),
            Size = UDim2.new(1, -170, 1, -38), ClipsDescendants = true,
        }, main)
        local reopen = button(screen, "VALKYRIE  +")
        reopen.AnchorPoint, reopen.Position, reopen.Size = Vector2.new(0, 0.5), UDim2.new(0, 12, 0.5, 0), UDim2.fromOffset(125, 32)
        reopen.Visible = false
        local function setVisible(visible)
            main.Visible = visible
            reopen.Visible = not visible
            api.Toggled = visible
            if type(api.OnVisibility) == "function" then
                local ok, err = pcall(api.OnVisibility, visible)
                if not ok then warn("[VALKYRIE UI] visibility hook: " .. tostring(err)) end
            end
        end
        minimize.Activated:Connect(function() setVisible(false) end)
        reopen.Activated:Connect(function() setVisible(true) end)
        trackConn(UserInputService.InputBegan:Connect(function(input, processed)
            if processed or UserInputService:GetFocusedTextBox() then return end
            if api.ToggleKeybind ~= nil then
                if not (input.KeyCode == api.ToggleKeybind) then return end
            elseif not (input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert) then
                return
            end
            setVisible(not main.Visible)
        end))

        local dragging, dragStart, startPosition
        top.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging, dragStart, startPosition = input, input.Position, main.Position
            end
        end)
        local activeSlider
        trackConn(UserInputService.InputChanged:Connect(function(input)
            if dragging and (input == dragging or (dragging.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
                local delta = input.Position - dragStart
                main.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
            end
            if activeSlider and (input == activeSlider.input or (activeSlider.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
                activeSlider.update(input.Position.X)
            end
        end))
        trackConn(UserInputService.InputEnded:Connect(function(input)
            if input == dragging then dragging = nil end
            if activeSlider and input == activeSlider.input then activeSlider = nil end
        end))

        local sidebarWidth = math.clamp(tonumber(options.SideBarWidth) or tonumber(options.SidebarWidth) or 170, 120, 340)
        local footerHeight = tonumber(options.FooterHeight) or 22
        -- the row captions the sidebar search matches against.  they cannot live on the row
        -- instances themselves: Roblox rejects a member an instance does not have.
        local searchCaptions = setmetatable({}, { __mode = "k" })
        local pages, order, firstPage = {}, 0, nil
        local function show(page)
            for _, entry in ipairs(pages) do
                local selected = entry.page == page
                entry.page.Visible = selected
                entry.nav.BackgroundTransparency = selected and 0.1 or 1
                entry.bar.Visible = selected
                entry.dot.BackgroundColor3 = selected and colors.accent or Color3.fromRGB(90, 60, 64)
                entry.label.TextColor3 = selected and colors.silver or colors.muted
            end
        end
        local window = {}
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
        function window:Home() if firstPage then show(firstPage) end end
        function window:Center() main.Position = UDim2.fromScale(0.5, 0.5) end
        local requestedScale = 0.9
        local function applyScale()
            local fitted = requestedScale
            local camera = Workspace.CurrentCamera
            if camera then
                local size = camera.ViewportSize
                if size.X > 0 and size.Y > 0 then
                    fitted = math.min(fitted, math.max(0.15, math.min((size.X - 20) / 830, (size.Y - 20) / 600)))
                end
            end
            scale.Scale = fitted
        end
        function window:SetScale(value)
            requestedScale = math.clamp(tonumber(value) or 0.9, 0.3, 1.2)
            applyScale()
        end
        function window:SetSmoke(enabled) sheen.Visible = enabled == true end
        local viewportConnection
        local function bindCamera()
            if viewportConnection then viewportConnection:Disconnect(); viewportConnection = nil end
            local camera = Workspace.CurrentCamera
            if camera then
                viewportConnection = trackConn(camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale))
            end
            applyScale()
        end
        trackConn(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera))
        window:SetScale(options.Scale or 0.9)
        bindCamera()

        function window:Tab(config)
            config = config or {}
            order = order + 1
            local page = make("ScrollingFrame", {
                Name = tostring(config.Title or "Page") .. "Page", BackgroundTransparency = 1, BorderSizePixel = 0,
                Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(), ScrollBarThickness = 4,
                ScrollBarImageColor3 = colors.accent, ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false,
            }, content)
            local nav = make("TextButton", {
                Name = tostring(config.Title or "Page"), Text = "", AutoButtonColor = false,
                Size = UDim2.new(1, 0, 0, 38), LayoutOrder = order,
                BackgroundColor3 = Color3.fromRGB(45, 15, 20), BackgroundTransparency = 1, BorderSizePixel = 0,
            }, tabList)
            round(nav, 8)
            local bar = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.fromOffset(3, 18), Position = UDim2.new(0, 0, 0.5, -9), Visible = false }, nav)
            round(bar, 3)
            local dot = make("Frame", { BackgroundColor3 = Color3.fromRGB(90, 60, 64), BorderSizePixel = 0, Size = UDim2.fromOffset(8, 8), Position = UDim2.new(0, 16, 0.5, -4) }, nav)
            round(dot, 4)
            local label = text(nav, config.Title or "Page", 13, colors.muted)
            label.Font = Enum.Font.GothamMedium
            label.Position, label.Size = UDim2.fromOffset(36, 0), UDim2.new(1, -44, 1, 0)
            table.insert(pages, { page = page, nav = nav, bar = bar, dot = dot, label = label })
            if not firstPage then firstPage = page; show(page) end
            nav.Activated:Connect(function() show(page) end)
            nav.MouseEnter:Connect(function() if not page.Visible then nav.BackgroundTransparency = 0.65 end end)
            nav.MouseLeave:Connect(function() if not page.Visible then nav.BackgroundTransparency = 1 end end)
            local heading = text(page, string.upper(tostring(config.Title or "Page")), 18, colors.text)
            heading.Font = Enum.Font.GothamBold
            heading.Position, heading.Size = UDim2.fromOffset(18, 12), UDim2.new(1, -36, 0, 27)
            local subtitle = text(page, "VALKYRIE  /  PRISON LIFE", 11, colors.muted)
            subtitle.Position, subtitle.Size = UDim2.fromOffset(18, 39), UDim2.new(1, -36, 0, 17)
            local columns, layouts, groups = {}, {}, {}
            local logicalHeight = window.logicalHeight
            local function updateCanvas()
                local left, right = logicalHeight(layouts[1]), logicalHeight(layouts[2])
                columns[1].Size = UDim2.new(0.5, -21, 0, left)
                columns[2].Size = UDim2.new(0.5, -21, 0, right)
                page.CanvasSize = UDim2.fromOffset(0, math.max(left, right) + 82)
            end
            for i = 1, 2 do
                columns[i] = make("Frame", {
                    Name = "Column" .. i, BackgroundTransparency = 1, BorderSizePixel = 0,
                    Position = UDim2.new(i == 1 and 0 or 0.5, i == 1 and 14 or 7, 0, 68),
                    Size = UDim2.new(0.5, -21, 0, 0),
                }, page)
                layouts[i] = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 14) }, columns[i])
            end
            for i = 1, 2 do layouts[i]:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(updateCanvas) end
            local tab, nextOrder, sectionOrder, group, host = {}, 0, 0, nil, nil
            local searchRows, searchSections = {}, {}
            local function createGroup(titleText, column)
                sectionOrder = sectionOrder + 1
                group = make("Frame", {
                    Name = "Section_" .. tostring(titleText), BackgroundColor3 = colors.recess,
                    BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = sectionOrder,
                }, columns[column or ((sectionOrder - 1) % 2 + 1)])
                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, group)
                local pad = make("UIPadding", {}, group)
                pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, SECTION_TOP), UDim.new(0, SECTION_BOTTOM), UDim.new(0, SECTION_SIDE), UDim.new(0, SECTION_SIDE)
                local groupTitle = text(group, tostring(titleText), 12, colors.silver)
                groupTitle.Name = "GroupTitle"
                groupTitle.Font = Enum.Font.GothamMedium
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, SECTION_HEADER)
                groupTitle.AutomaticSize, groupTitle.TextWrapped = Enum.AutomaticSize.None, false
                groupTitle.TextTruncate, groupTitle.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local accent = make("Frame", {
                    BackgroundColor3 = colors.accent, BorderSizePixel = 0, ZIndex = 2,
                    AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -9, 0.5, 0),
                    Size = UDim2.fromOffset(3, 12),
                }, groupTitle)
                round(accent, 2)
                make("Frame", {
                    Name = "Rule", BackgroundColor3 = colors.border, BackgroundTransparency = 0.55,
                    BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 1),
                    Position = UDim2.new(0.5, 0, 1, -1), Size = UDim2.new(1, -18, 0, 1),
                }, groupTitle)
                local thisGroup = group
                round(thisGroup, 7)
                local groupEdge = outline(thisGroup)
                groupEdge.Color = colors.border
                groupEdge.Transparency = 0.62
                local function resizeGroup()
                    thisGroup.Size = UDim2.new(1, 0, 0, logicalHeight(layout) + SECTION_TOP + SECTION_BOTTOM)
                end
                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                table.insert(groups, { frame = thisGroup, resize = resizeGroup })
                table.insert(searchSections, {
                    frame = thisGroup, page = page,
                    title = string.lower(tostring(titleText)), hits = 0,
                })
                return group
            end
            local function currentGroup() return host or group or createGroup("General") end
            local function nextItem(instance, height)
                nextOrder = nextOrder + 1
                instance.LayoutOrder = nextOrder
                instance.Size = UDim2.new(1, 0, 0, height)
                table.insert(searchRows, { frame = instance, group = instance.Parent, page = page, shown = nil })
                return instance
            end
            local function textStack(parent, config, width, centered)
                local slice = tonumber(width) or 0.65
                -- a value below 1 is a legacy scale; 1 and up is a pixel column held free
                local stackWidth = slice < 1 and UDim2.new(slice, -8, 0, 0) or UDim2.new(1, -(slice + 10), 0, 0)
                local stack = make("Frame", {
                    Name = "TextStack", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Position = UDim2.new(0, 5, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5),
                    Size = stackWidth, AutomaticSize = Enum.AutomaticSize.Y,
                }, parent)
                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, stack)
                local label = text(stack, (config.Parent and "  " or "") .. tostring(config.Title or ""), 13)
                label.Name, label.LayoutOrder = "Title", 1
                searchCaptions[parent] = tostring(config.Title or "")
                label.Size, label.AutomaticSize = UDim2.new(1, 0, 0, 0), Enum.AutomaticSize.Y
                label.TextWrapped, label.TextTruncate, label.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
                if centered then label.TextXAlignment = Enum.TextXAlignment.Center end
                if config.Desc and config.Desc ~= "" then
                    local description = text(stack, config.Desc, 10, colors.muted)
                    description.Name, description.LayoutOrder = "Description", 2
                    description.Size, description.AutomaticSize = UDim2.new(1, 0, 0, 0), Enum.AutomaticSize.Y
                    description.TextWrapped, description.TextTruncate, description.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
                    if centered then description.TextXAlignment = Enum.TextXAlignment.Center end
                end
                return label, layout
            end
            local function fitRow(frame, layout, minimum, extra, otherHeight)
                local function resize()
                    local needed = logicalHeight(layout) + extra
                    if otherHeight then needed = math.max(needed, otherHeight() + 8) end
                    frame.Size = UDim2.new(1, 0, 0, math.max(minimum, needed))
                end
                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resize)
                return resize
            end
            local function row(config, minimum, extra, width)
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), minimum)
                local label, layout = textStack(frame, config, width or 0.65, false)
                fitRow(frame, layout, minimum, extra or 8)()
                return frame, label
            end
            for _, entry in ipairs(pages) do
                if entry.page == page then
                    entry.title = string.lower(tostring(config.Title or "Page"))
                    entry.searchRows, entry.searchSections = searchRows, searchSections
                end
            end
            tab.Frame, tab.NavButton, tab.Title = page, nav, tostring(config.Title or "Page")
            function tab:Select() show(page) end
            function tab:Section(config)
                config = config or {}
                return createGroup(config.Title or "General", tonumber(config.Column))
            end
            function tab:Button(config)
                config = config or {}
                local full = (config.Desc and config.Desc ~= "") and 42 or 28
                local b = nextItem(button(currentGroup(), ""), full)
                local label, layout = textStack(b, config, 1, true)
                local resize = fitRow(b, layout, full, 8)
                resize()
                local control = { Frame = b, TitleLabel = label, Disabled = false }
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
                return control
            end
            function tab:Toggle(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 52)
                local switch = button(frame, "")
                switch.AnchorPoint, switch.Position, switch.Size = Vector2.new(1, 0.5), UDim2.new(1, -4, 0.5, 0), UDim2.fromOffset(40, 20)
                round(switch, 10)
                local switchEdge = outline(switch)
                switchEdge.Color = colors.border
                switchEdge.Transparency = 0.4
                local KNOB_ON, KNOB_OFF = Color3.fromRGB(96, 214, 140), Color3.fromRGB(226, 84, 84)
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
                function control:Set(v, silent) value = v == true; render(); if not silent then callback(config, value) end end
                function control:Get() return value end
                switch.Activated:Connect(function()
                    if control.Disabled then return end
                    control:Set(not value)
                end)
                switch.MouseLeave:Connect(function() render(true) end)
                render(true)
                control.Frame, control.TitleLabel, control.Switch = frame, label, switch
                function control:SetDisabled(state)
                    self.Disabled = state and true or false
                    switch.Active = not self.Disabled
                    switch.BackgroundTransparency = self.Disabled and 0.55 or 0
                    render()
                end
                function control:SetVisible(state) frame.Visible = state and true or false end
                function control:SetTitle(newText) if label then label.Text = tostring(newText or "") end end
                return control
            end
            function tab:Slider(config)
                config = config or {}
                local spec = type(config.Value) == "table" and config.Value or {}
                local min, max = tonumber(spec.Min) or 0, tonumber(spec.Max) or 100
                if max < min then min, max = max, min end
                local step = tonumber(config.Step or spec.Step)
                if not step or step <= 0 then step = (max - min <= 2 and 0.01) or (max - min <= 10 and 0.1) or 1 end
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28, 76)
                local box = make("TextBox", {
                    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 2), Size = UDim2.fromOffset(56, 22),
                    BackgroundColor3 = colors.window, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 12,
                    TextColor3 = colors.text, ClearTextOnFocus = false,
                }, frame)
                round(box, 5); outline(box)
                local bar = button(frame, "")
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
                round(thumb, 2)
                local value = min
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
                    local ratio = high == low and 0 or math.clamp((value - low) / (high - low), 0, 1)
                    fill.Size = UDim2.fromScale(ratio, 1)
                    thumb.Position = UDim2.new(ratio, (0.5 - ratio) * 3, 0.5, 0)
                    if not silent then callback(config, value) end
                end
                function control:Get() return value end
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then
                        local bounds = control.Bounds
                        local low, high = tonumber(bounds.Min) or min, tonumber(bounds.Max) or max
                        if high < low then low, high = high, low end
                        control:Set(low + math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1) * (high - low))
                    end
                end
                bar.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        activeSlider = { input = input, update = update }
                        update(input.Position.X)
                    end
                end)
                box.FocusLost:Connect(function() local v = tonumber(box.Text); if v then control:Set(v) else box.Text = tostring(value) end end)
                box:GetPropertyChangedSignal("Text"):Connect(function()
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
                return control
            end
            function tab:Dropdown(config)
                config = config or {}
                local outer = nextItem(make("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y }, currentGroup()), 0)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, outer)
                local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, (config.Desc and config.Desc ~= "") and 44 or 34), LayoutOrder = 1 }, outer)
                local label, headerLayout = textStack(header, config, 0.49, false)
                local choice = button(header, "")
                choice.AnchorPoint, choice.Position, choice.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.new(0.49, 0, 0, 28)
                choice.TextSize, choice.TextWrapped, choice.TextTruncate = 12, true, Enum.TextTruncate.None
                choice.AutomaticSize = Enum.AutomaticSize.Y
                local caret = make("Frame", {
                    Name = "Caret", BackgroundColor3 = colors.muted, BorderSizePixel = 0,
                    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0.5, 0),
                    Size = UDim2.fromOffset(3, 10), ZIndex = 3,
                }, choice)
                round(caret, 1)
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
                    -- that trailing glyph rendered as a hollow box ("Select []"), and the
                    -- drawn caret above already says that this row opens a list
                    choice.Text = displayValue()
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
                        decorateOption(option, item)
                        if disabledSet[item] then
                            option.Active = false
                            option.BackgroundTransparency = 0.55
                            option.TextColor3 = colors.muted
                            local caption = option:FindFirstChild("Caption")
                            if caption then caption.TextColor3 = colors.muted end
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
                            local caption = option:FindFirstChild("Caption")
                            if caption then caption.TextColor3 = colors.silver end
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
            end
            function tab:Input(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 0.49)
                local box = make("TextBox", {
                    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -3, 0.5, 0), Size = UDim2.new(0.48, 0, 0, 28),
                    BackgroundColor3 = colors.recess, BorderSizePixel = 0, Font = Enum.Font.Code,
                    TextSize = 14, TextColor3 = colors.text, PlaceholderColor3 = colors.muted,
                    PlaceholderText = tostring(config.Placeholder or ""), ClearTextOnFocus = false,
                }, frame)
                round(box, 5); outline(box)
                local value = tostring(config.Value or "")
                local control = {}
                function control:Set(v, silent) value = tostring(v or ""); box.Text = value; if not silent then callback(config, value) end end
                function control:Get() return value end
                box.FocusLost:Connect(function() control:Set(box.Text) end)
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
                return control
            end
            local function createStacked(parent, open, onResize)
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

            function tab:Stack(config)
                config = config or {}
                local parent = config.Parent or currentGroup()
                local entry = createStacked(parent, config.Open ~= false, config.OnResize)
                return entry
            end
            function tab:SetHost(frame) host = frame end
            function tab:GetHost() return host end
            function tab:GetGroup() return currentGroup() end
            function tab:SetCollapsed(frame, state)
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
                    frame.Size = UDim2.new(1, 0, 0, SECTION_HEADER + SECTION_TOP + 3)
                else
                    for _, entry in ipairs(groups) do
                        if entry.frame == frame then pcall(entry.resize) end
                    end
                end
                updateCanvas()
            end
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

            function tab:Notice(config)
                config = config or {}
                local outer = nextItem(make("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y }, currentGroup()), 0)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, outer)
                local bar = make("Frame", {
                    BackgroundColor3 = colors.recess,
                    BackgroundTransparency = 0.25,
                    Size = UDim2.new(1, 0, 0, tonumber(config.Height) or 64),
                    LayoutOrder = 1,
                }, outer)
                round(bar, 8)
                outline(bar)
                local strike = make("TextLabel", {
                    BackgroundTransparency = 1,
                    Position = UDim2.fromOffset(12, 0),
                    Size = UDim2.new(0, 0, 1, 0),
                    AutomaticSize = Enum.AutomaticSize.X,
                    Font = Enum.Font.GothamBold, TextSize = 16,
                    TextColor3 = colors.muted,
                    Text = tostring(config.Strike or ""),
                    TextXAlignment = Enum.TextXAlignment.Left,
                }, bar)
                make("Frame", {
                    BackgroundColor3 = colors.muted,
                    Size = UDim2.new(1, 0, 0, 2),
                    Position = UDim2.new(0, 0, 0.5, -3),
                }, strike)
                make("TextLabel", {
                    BackgroundTransparency = 1,
                    Position = UDim2.fromOffset(140, 0),
                    Size = UDim2.new(1, -152, 1, 0),
                    Font = Enum.Font.GothamBold, TextSize = 16,
                    TextColor3 = Color3.fromRGB(255, 70, 70),
                    Text = tostring(config.Text or "coming soon.."),
                    TextXAlignment = Enum.TextXAlignment.Left,
                }, bar)
                return { Set = function() end, Get = function() return config.Text end }
            end
            function tab:KeyPicker(config)
                config = config or {}
                local frame, label = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 112)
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

            local PICKER_HEADER, PICKER_ROWS, PICKER_ROW_H, PICKER_GAP = 30, 4, 22, 6
            local PICKER_READOUT, PICKER_PAD = 16, 12
            local PICKER_LABEL, PICKER_KNOB, PICKER_TRACK = 58, 5, 14

            local function dragBar(parent, sequence, onValue, caption, orderValue)
                -- one row: a caption column wide enough for the whole word, then the track
                local holder = make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, PICKER_ROW_H) }, parent)
                holder.LayoutOrder = (orderValue or 1) * 10
                local tag = text(holder, caption, 10, colors.silver)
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
                round(bar, PICKER_TRACK / 2)
                local barEdge = outline(bar)
                barEdge.Color = colors.border
                barEdge.Transparency = 0.45
                local gradient
                if sequence then
                    gradient = make("UIGradient", { Rotation = 0 }, bar)
                    gradient.Color = sequence
                end
                local knob = make("Frame", {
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
                bar.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        activeSlider = { input = input, update = update }
                        update(input.Position.X)
                    end
                end)
                -- one door for the indicator, so the pointer, the value setters and opening
                -- the editor cannot disagree about where it stands
                function channel.Place(t)
                    local ratio = math.clamp(t, 0, 1)
                    channel.Value = ratio
                    knob.Position = UDim2.new(ratio, (0.5 - ratio) * PICKER_KNOB, 0.5, 0)
                end
                channel.Update = update
                return channel
            end

            local function pickerHeight()
                return PICKER_HEADER + 4 + PICKER_ROWS * PICKER_ROW_H + (PICKER_ROWS - 1) * PICKER_GAP
                    + PICKER_READOUT + PICKER_PAD * 2 + 6
            end

            local openColor = nil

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
                config = config or {}
                local frame = nextItem(make("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 }, currentGroup()), PICKER_HEADER)
                local label = text(frame, tostring(config.Title or "Color"), 12, colors.text)
                label.Font = Enum.Font.Gotham
                label.Position, label.Size = UDim2.fromOffset(18, 0), UDim2.new(1, -131, 0, PICKER_HEADER)
                label.TextTruncate, label.TextYAlignment = Enum.TextTruncate.AtEnd, Enum.TextYAlignment.Center
                local swatch = button(frame, "")
                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0.5), UDim2.new(1, -4, 0.5, 0), UDim2.fromOffset(44, 22)
                round(swatch, 5)
                swatch.AnchorPoint, swatch.Position, swatch.Size = Vector2.new(1, 0), UDim2.new(1, -5, 0, 3), UDim2.fromOffset(46, 24)
                local swatchEdge = outline(swatch)
                swatchEdge.Color = colors.silver
                swatchEdge.Transparency = 0.45
                -- plate behind the swatch: without it a dark picked colour read as
                -- "nothing selected" once the card was closed
                local swatchPlate = make("Frame", {
                    Name = "SwatchPlate", BackgroundColor3 = Color3.fromRGB(18, 18, 20),
                    BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0),
                    Position = UDim2.new(1, -3, 0, 1), Size = UDim2.fromOffset(50, 28),
                }, frame)
                round(swatchPlate, 7)
                swatchPlate.ZIndex = swatch.ZIndex - 1
                swatch.ZIndex = swatchPlate.ZIndex + 1
                local swatchHex = text(frame, "#ffffff", 11, colors.silver)
                swatchHex.Name = "SwatchHex"
                swatchHex.Font = Enum.Font.Code
                swatchHex.AnchorPoint = Vector2.new(1, 0)
                swatchHex.Position = UDim2.new(1, -58, 0, 7)
                swatchHex.Size = UDim2.fromOffset(46, 16)
                swatchHex.TextXAlignment = Enum.TextXAlignment.Right
                -- an expandable row says so, and the whole band answers the click: hitting a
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
                local function rampAlpha()
                    return ColorSequence.new(Color3.fromRGB(250, 250, 252), Color3.fromHSV(hue, sat, vib))
                end
                local readout = text(editor, "#ffffff", 10, colors.muted)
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
                closePicker.Activated:Connect(function() control:Open(false) end)
                local function syncRamps()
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
                local function emit()
                    local picked = Color3.fromHSV(hue, sat, vib)
                    local hex = ("#%02x%02x%02x"):format(
                        math.floor(picked.R * 255 + 0.5), math.floor(picked.G * 255 + 0.5),
                        math.floor(picked.B * 255 + 0.5))
                    swatch.BackgroundColor3 = picked
                    swatch.BackgroundTransparency = 1 - alpha
                    swatchHex.Text = hex
                    swatchHex.TextColor3 = (sat < 0.2 and vib < 0.35) and colors.silver or picked
                    readout.Text = hex .. "  " .. math.floor(alpha * 100 + 0.5) .. "%"

                    if type(config.Callback) == "function" then
                        local ok, err = pcall(config.Callback, picked, 1 - alpha)
                        if not ok then warn("[VALKYRIE UI] " .. tostring(config.Title) .. ": " .. tostring(err)) end
                    end
                end
                function control:GetColor() return Color3.fromHSV(hue, sat, vib) end
                function control:GetTransparency() return 1 - alpha end
                control.Channels.hue = dragBar(editor, rainbow, function(t) hue = t; syncRamps(); emit() end, "Hue", 1)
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
                editor.Size = UDim2.new(1, -4, 0, pickerHeight() - PICKER_HEADER - 4)

                function control:Open(state)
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
                function control:SetColor(color, transparency)
                    if typeof(color) == "Color3" then
                        hue, sat, vib = color:ToHSV()
                    end
                    alpha = math.clamp(1 - (tonumber(transparency) or 0), 0, 1)
                    syncRamps()
                    placeAll()
                    swatch.BackgroundColor3 = Color3.fromHSV(hue, sat, vib)
                    swatch.BackgroundTransparency = 1 - alpha
                    emit()
                end
                function control:SetVisible(state)
                    frame.Visible = state and true or false
                    if not frame.Visible and openColor == control then openColor = nil end
                end
                function control:SetDisabled(state)
                    control.Disabled = state and true or false
                    swatch.Active = not control.Disabled
                    headerHit.Active = not control.Disabled
                end
                function control:IsOpen() return editor.Visible == true end
                function control:SetTitle(newText) label.Text = tostring(newText or "") end
                local function toggle()
                    if control.Disabled then return end
                    control:Open(not editor.Visible)
                end
                swatch.Activated:Connect(toggle)
                headerHit.Activated:Connect(toggle)
                control.Header, control.SwatchPlate = headerHit, swatchPlate
                control.Caret, control.Label = caret, label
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
                control:Open(false)
                return control
            end

            return tab
        end
        local dialogCount = 0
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
        local searchBadge = text(search, "", 10, colors.muted)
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
        window.ApplySearch = applySearch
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
        table.insert(ownedGuis, gui)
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

    function api:DestroyAll()
        for _, gui in ipairs(ownedGuis) do pcall(function() gui:Destroy() end) end
        table.clear(ownedGuis)
        screen, main = nil, nil
        notifyStack, notifyEntries = nil, {}
        api.ActiveDialog = nil
        api.Toggled = false
    end

    return api
end)()
