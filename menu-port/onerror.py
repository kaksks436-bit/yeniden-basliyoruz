#!/usr/bin/env python3
"""Bootstrap failure reporter: turns "nothing happened" into an on-screen error.

Main runs inside Bootstrap's xpcall. When it throws, Bootstrap pcall's the unload
cleanup (which destroys the whole interface, loading card included) and only
warn()s to the executor console — so the user sees a loading screen appear,
vanish, and no menu. This inserts a dependency-free reporter that paints the
error text into its own ScreenGui.
"""

DEFINITION_ANCHOR = "local reloadPath\nlocal ok, result = xpcall(function()"
CALL_ANCHOR = ('    warn("Resonance initialization failed: " .. tostring(result))\n'
               "    return nil, result")

REPORTER = '''local reloadPath
-- VALKYRIE: surface loader failures on screen instead of only in the console.
local function reportFailure(detail)
    return pcall(function()
        local gui = Instance.new("ScreenGui")
        gui.Name = "VALKYRIEError"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.DisplayOrder = 2147483647
        local parent
        if type(gethui) == "function" then
            local okGet, hub = pcall(gethui)
            if okGet then parent = hub end
        end
        local okParent = pcall(function() gui.Parent = parent or game:GetService("CoreGui") end)
        if not okParent then
            gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
        end

        local frame = Instance.new("Frame")
        frame.AnchorPoint = Vector2.new(0.5, 0.5)
        frame.Position = UDim2.fromScale(0.5, 0.5)
        frame.Size = UDim2.fromOffset(540, 250)
        frame.BackgroundColor3 = Color3.fromRGB(22, 22, 22)
        frame.BorderSizePixel = 0
        frame.Parent = gui

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = frame
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(200, 25, 35)
        stroke.Thickness = 1
        stroke.Parent = frame

        local function label(text, y, height, size, color)
            local item = Instance.new("TextLabel")
            item.BackgroundTransparency = 1
            item.Position = UDim2.new(0, 18, 0, y)
            item.Size = UDim2.new(1, -36, 0, height)
            item.Font = Enum.Font.Gotham
            item.TextSize = size
            item.TextColor3 = color
            item.TextXAlignment = Enum.TextXAlignment.Left
            item.TextYAlignment = Enum.TextYAlignment.Top
            item.TextWrapped = true
            item.Text = text
            item.Parent = frame
            return item
        end

        label("VALKYRIE failed to start", 14, 24, 17, Color3.fromRGB(235, 235, 235))
        label("The interface was rolled back because the loader threw. Full text below"
            .. " (also printed to the executor console):", 40, 34, 12, Color3.fromRGB(150, 150, 150))
        label(tostring(detail or "unknown error"):sub(1, 1200), 78, 132, 13, Color3.fromRGB(255, 150, 150))
        label("Click anywhere on this box to dismiss it.", 216, 24, 12, Color3.fromRGB(150, 150, 150))

        local dismiss = Instance.new("TextButton")
        dismiss.BackgroundTransparency = 1
        dismiss.Size = UDim2.fromScale(1, 1)
        dismiss.Text = ""
        dismiss.Parent = frame
        dismiss.MouseButton1Click:Connect(function() pcall(function() gui:Destroy() end) end)
        game:GetService("Debris"):AddItem(gui, 120)
    end)
end

local ok, result = xpcall(function()
'''

CALLED = '''    warn("Resonance initialization failed: " .. tostring(result))
    reportFailure(result)
    return nil, result'''


def apply(merged, check):
    check(DEFINITION_ANCHOR, merged, "bootstrap reporter anchor")
    merged = merged.replace(DEFINITION_ANCHOR, REPORTER, 1)
    check(CALL_ANCHOR, merged, "bootstrap reporter call site")
    merged = merged.replace(CALL_ANCHOR, CALLED, 1)
    return merged
