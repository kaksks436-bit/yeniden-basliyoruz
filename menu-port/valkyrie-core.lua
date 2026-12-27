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

    local function make(className, properties, parent)
        local instance = Instance.new(className)
        for key, value in pairs(properties or {}) do instance[key] = value end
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
            BackgroundTransparency = 1, BorderSizePixel = 0, Font = Enum.Font.Code,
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

    local function callback(options, ...)
        if type(options.Callback) ~= "function" then return end
        local ok, err = pcall(options.Callback, ...)
        if not ok then warn("[VALKYRIE UI] " .. tostring(options.Title) .. ": " .. tostring(err)) end
    end

    function api:Notify(options)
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

        main = make("Frame", {
            Name = "MainFrame", AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(830, 600),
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
        local title = text(top, "VALKYRIE v1.1  |  [RIGHT SHIFT / INSERT] Toggle Menu", 13, colors.text)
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
        local tabList = make("ScrollingFrame", {
            Name = "TabList", BackgroundTransparency = 1, BorderSizePixel = 0,
            Size = UDim2.new(1, -1, 1, -68), CanvasSize = UDim2.new(),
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
        end
        minimize.Activated:Connect(function() setVisible(false) end)
        reopen.Activated:Connect(function() setVisible(true) end)
        trackConn(UserInputService.InputBegan:Connect(function(input, processed)
            if not processed and not UserInputService:GetFocusedTextBox()
                and (input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert) then
                setVisible(not main.Visible)
            end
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
            local columns, layouts = {}, {}

            local function logicalHeight(layout)
                return math.ceil(layout.AbsoluteContentSize.Y / math.max(scale.Scale, 0.001) - 0.000001)
            end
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
            local tab, nextOrder, sectionOrder, group = {}, 0, 0, nil
            local function createGroup(titleText)
                sectionOrder = sectionOrder + 1
                group = make("Frame", {
                    Name = "Section_" .. tostring(titleText), BackgroundColor3 = colors.recess,
                    BorderColor3 = Color3.fromRGB(50, 50, 50), BorderSizePixel = 1,
                    Size = UDim2.new(1, 0, 0, 32), LayoutOrder = sectionOrder,
                }, columns[(sectionOrder - 1) % 2 + 1])
                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, group)
                local pad = make("UIPadding", {}, group)
                pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 5), UDim.new(0, 7), UDim.new(0, 8), UDim.new(0, 8)
                local groupTitle = text(group, "  " .. tostring(titleText), 12, colors.silver)
                groupTitle.LayoutOrder, groupTitle.Size = 0, UDim2.new(1, 0, 0, 24)
                groupTitle.AutomaticSize, groupTitle.TextWrapped, groupTitle.TextTruncate = Enum.AutomaticSize.Y, true, Enum.TextTruncate.None
                local accent = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.new(0, 2, 1, -8), Position = UDim2.fromOffset(0, 4) }, groupTitle)
                local thisGroup = group
                local function resizeGroup()
                    thisGroup.Size = UDim2.new(1, 0, 0, logicalHeight(layout) + 12)
                end
                layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(resizeGroup)
                return group
            end
            local function currentGroup() return group or createGroup("General") end
            local function nextItem(instance, height)
                nextOrder = nextOrder + 1
                instance.LayoutOrder = nextOrder
                instance.Size = UDim2.new(1, 0, 0, height)
                return instance
            end
            local function textStack(parent, config, width, centered)
                local stack = make("Frame", {
                    Name = "TextStack", BackgroundTransparency = 1, BorderSizePixel = 0,
                    Position = UDim2.fromOffset(4, 4), Size = UDim2.new(width, -8, 0, 0),
                    AutomaticSize = Enum.AutomaticSize.Y,
                }, parent)
                local layout = make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, stack)
                local label = text(stack, (config.Parent and "  " or "") .. tostring(config.Title or ""), 13)
                label.Name, label.LayoutOrder = "Title", 1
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
            function tab:Select() show(page) end
            function tab:Section(config)
                return createGroup((config or {}).Title or "General")
            end
            function tab:Button(config)
                config = config or {}
                local full = (config.Desc and config.Desc ~= "") and 42 or 28
                local b = nextItem(button(currentGroup(), ""), full)
                local label, layout = textStack(b, config, 1, true)
                local resize = fitRow(b, layout, full, 8)
                resize()
                b.Activated:Connect(function() callback(config) end)
                return { SetText = function(_, value) label.Text = tostring(value) end }
            end
            function tab:Toggle(config)
                config = config or {}
                local frame = row(config, (config.Desc and config.Desc ~= "") and 44 or 30)
                local switch = button(frame, "")
                switch.AnchorPoint, switch.Position, switch.Size = Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UDim2.fromOffset(46, 24)
                local dot = make("Frame", { BackgroundColor3 = colors.silver, BorderSizePixel = 0, Size = UDim2.fromOffset(18, 18), Position = UDim2.fromOffset(3, 3) }, switch)
                round(dot, 5)
                local value = config.Value == true
                local control = {}
                local function render()
                    dot.Position = value and UDim2.new(1, -21, 0, 3) or UDim2.fromOffset(3, 3)
                    dot.BackgroundColor3 = value and Color3.fromRGB(46, 204, 113) or Color3.fromRGB(255, 65, 65)
                    switch.BackgroundColor3 = value and colors.hover or colors.recess
                end
                function control:Set(v, silent) value = v == true; render(); if not silent then callback(config, value) end end
                function control:Get() return value end
                switch.Activated:Connect(function() control:Set(not value) end)
                switch.MouseLeave:Connect(render)
                render()
                return control
            end
            function tab:Slider(config)
                config = config or {}
                local spec = type(config.Value) == "table" and config.Value or {}
                local min, max = tonumber(spec.Min) or 0, tonumber(spec.Max) or 100
                if max < min then min, max = max, min end
                local step = tonumber(config.Step or spec.Step)
                if not step or step <= 0 then step = (max - min <= 2 and 0.01) or (max - min <= 10 and 0.1) or 1 end
                local frame = row(config, (config.Desc and config.Desc ~= "") and 68 or 52, 28)
                local box = make("TextBox", {
                    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -3, 0, 3), Size = UDim2.fromOffset(68, 27),
                    BackgroundColor3 = colors.recess, BorderSizePixel = 0, Font = Enum.Font.Code, TextSize = 14,
                    TextColor3 = colors.text, ClearTextOnFocus = false,
                }, frame)
                round(box, 5); outline(box)
                local bar = button(frame, "")
                bar.Position, bar.Size = UDim2.new(0, 5, 1, -20), UDim2.new(1, -10, 0, 13)
                bar.BackgroundColor3 = colors.recess
                local fill = make("Frame", { BackgroundColor3 = colors.accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, bar)
                round(fill, 6)
                local value = min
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
                end
                function control:Get() return value end
                local function update(x)
                    if bar.AbsoluteSize.X > 0 then control:Set(min + math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1) * (max - min)) end
                end
                bar.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        activeSlider = { input = input, update = update }
                        update(input.Position.X)
                    end
                end)
                box.FocusLost:Connect(function() local v = tonumber(box.Text); if v then control:Set(v) else box.Text = tostring(value) end end)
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
                local resizeHeader = fitRow(header, headerLayout, (config.Desc and config.Desc ~= "") and 44 or 34, 8, function()
                    return math.ceil(choice.AbsoluteSize.Y / math.max(scale.Scale, 0.001))
                end)
                choice:GetPropertyChangedSignal("AbsoluteSize"):Connect(resizeHeader)
                resizeHeader()
                local list = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 2 }, outer)
                make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, list)
                local values, value = {}, config.Value
                local multi = config.Multi == true
                local selected = {}
                if multi then
                    for _, item in ipairs(type(config.Value) == "table" and config.Value or {}) do selected[item] = true end
                end
                local control = {}
                local function multiList()
                    local out = {}
                    for _, item in ipairs(values) do if selected[item] then table.insert(out, tostring(item)) end end
                    return out
                end
                local function render()
                    if multi then
                        value = multiList()
                        choice.Text = (#value == 0 and "Select" or table.concat(value, ", ")) .. "  ▾"
                    else
                        choice.Text = tostring(value == nil and "Select" or value) .. "  ▾"
                    end
                end
                function control:Set(v, silent)
                    if multi then
                        selected = {}
                        for _, item in ipairs(type(v) == "table" and v or {}) do selected[item] = true end
                    else
                        value = v
                    end
                    render()
                    if not silent then callback(config, value) end
                end
                function control:Get() return value end
                function control:Refresh(newValues)
                    values = type(newValues) == "table" and newValues or {}
                    for _, child in ipairs(list:GetChildren()) do if child:IsA("TextButton") then child:Destroy() end end
                    for index, item in ipairs(values) do
                        local option = button(list, tostring(item))
                        option.LayoutOrder, option.Size = index, UDim2.new(1, 0, 0, 28)
                        option.TextSize, option.TextWrapped, option.TextTruncate = 12, true, Enum.TextTruncate.None
                        option.AutomaticSize = Enum.AutomaticSize.Y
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
                end
                choice.Activated:Connect(function() list.Visible = not list.Visible end)
                control:Refresh(config.Values)
                render()
                return control
            end
            function tab:Input(config)
                config = config or {}
                local frame = row(config, (config.Desc and config.Desc ~= "") and 44 or 30, 8, 0.49)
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
                control:Set(value, true)
                return control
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
            return tab
        end
        return window
    end
    return api
end)()
