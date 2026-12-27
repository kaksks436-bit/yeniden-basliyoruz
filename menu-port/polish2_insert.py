#!/usr/bin/env python3
"""Second UI pass: the defects that only show up in a real client.

This script edits menu-port/build-ui.py (the generator) so the fixes survive every
rebuild; re-running it strips the previous block and inserts a fresh one.  The Lua
surgery itself happens when build-ui.py runs, through its own sub() helper, which
refuses to apply an anchor that is missing or ambiguous -- so if a future change moves
one of these blocks the build fails instead of shipping a half-patched interface.

What it fixes:

  1. Section headers drew the accent pill on top of the first letter of the title
     ("|oster", "|ulkheads").  The pill now sits in the card's left gutter.
  2. Dropdown chips ended in "  ▾" -- a glyph the client font does not have, so a label
     read "Select []".  The glyph is gone and the affordance is drawn with a Frame.
  3. Notification bodies were cut to two fixed 37-character chunks, which hid the end of
     longer messages and could split a multi-byte emoji in half.  Bodies are now measured
     in codepoints, wrapped across up to four lines and clipped on a word boundary.
  4. Colour picker tracks were dark-based (colors.window), which read as black bars; the
     white indicator never moved while dragging because only the value callback ran; and
     "Sat/Val/Apl" were truncated or misspelled captions.  Tracks are now white-based,
     one shared Place() moves the indicator from every code path, all three dependent
     ramps are rebuilt together, and the captions are real words.
"""
import io
import os

HERE = os.path.dirname(os.path.abspath(__file__))
TARGET = os.path.join(HERE, "build-ui.py")
MARK = "    # ================================================= polish 2: client defects"
END = '    io.open(DST, "w", encoding="utf-8").write(text)'

BLOCK = MARK + r'''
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
'''


def main():
    text = io.open(TARGET, encoding="utf-8").read()
    if MARK in text:
        start = text.index(MARK)
        stop = text.index(END, start)
        text = text[:start] + text[stop:]
        print("polish 2: previous block removed (re-inserting)")
    if END not in text:
        raise SystemExit("polish 2: build-ui.py write anchor not found")
    anchor = text.index(END)
    text = text[:anchor] + BLOCK + text[anchor:]
    io.open(TARGET, "w", encoding="utf-8").write(text)
    print("polish 2: block inserted into build-ui.py")


if __name__ == "__main__":
    main()
