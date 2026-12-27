#!/usr/bin/env python3
"""Insert the professional UI pass into build-ui.py (before the file write)."""
import io

PATH = "menu-port/build-ui.py"
ANCHOR = '    io.open(DST, "w", encoding="utf-8").write(text)'

SECTION = r'''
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
'''

TAIL = '''
    # section geometry constants, shared by every groupbox
    text = sub(
        text,
        """    local colors = {""",
        """    local SECTION_HEADER, SECTION_TOP, SECTION_BOTTOM, SECTION_SIDE = 28, 8, 10, 12
    local colors = {""",
    )

'''


MARK = "\n    # ============================================================= polish: a real UI pass"


def main():
    text = io.open(PATH, encoding="utf-8").read()
    assert text.count(ANCHOR) == 1, "write anchor"
    if MARK in text:
        text = text[:text.index(MARK)] + "\n" + text[text.index(ANCHOR):]
    text = text.replace(ANCHOR, SECTION + TAIL + ANCHOR, 1)
    io.open(PATH, "w", encoding="utf-8").write(text)
    print("polish section inserted into build-ui.py")


if __name__ == "__main__":
    main()
