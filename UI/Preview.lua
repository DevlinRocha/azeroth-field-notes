local addonName, ns = ...

local Widgets, Inline, ItemLinks, QuoteShare = ns.Widgets, ns.Inline, ns.ItemLinks, ns.QuoteShare
local Preview = {}
Preview.__index = Preview
ns.Preview = Preview

local Layout = {}
Layout.__index = Layout

local PAPER = { 0.91, 0.87, 0.78 }
local GOLD = { 1, 0.81, 0.34 }
local AMBER = { 0.78, 0.65, 0.44 }
local LINK = { 0.53, 0.80, 1 }
local RULE = { 0.37, 0.29, 0.17, 0.84 }
local CODE_BG = { 0.31, 0.24, 0.15, 0.38 }
local CODE_TEXT = { 0.84, 0.90, 0.74 }
local HEAD_BG = { 0.43, 0.31, 0.14, 0.38 }
local PADDING = 15
local STRIP = 72
local CHECKBOX_SIZE = 20
local COPY_BUTTON_SIZE = 20
local COPY_GUTTER = COPY_BUTTON_SIZE + 4
local QUOTE_BUTTON_GAP = 2
local QUOTE_BUTTON_HEIGHT = COPY_BUTTON_SIZE + QUOTE_BUTTON_GAP + QuoteShare.buttonSize
local QUOTE_GUTTER = QuoteShare.buttonSize + 4
local COPY_ICON = {
    { 8, -4, 8, 1 }, { 15, -5, 1, 8 }, { 13, -12, 2, 1 },
    { 4, -7, 9, 1 }, { 4, -8, 1, 8 }, { 12, -8, 1, 8 }, { 4, -16, 9, 1 },
}
local TRACK_BUTTON_WIDTH = 72
local TRACK_BUTTON_HEIGHT = 23
local DEFAULT_TEXT_SIZE = ns.Store.ReaderTextSize()
local HEADING_SIZE = { 23, 19, 16, 14, 13, 12 }
local ITALIC_FONT = "Interface\\AddOns\\" .. addonName .. "\\Media\\Cardo-Italic.ttf"
local SELECTION_COLOR = { 0.22, 0.46, 0.75, 0.64 }
local DRAG_THRESHOLD = 3

local function Copy(source)
    local clone = {}
    for key, value in pairs(source) do
        clone[key] = value
    end
    return clone
end

local function ApplyFont(label, style)
    label:SetFont(style.font, style.size, style.strong and "OUTLINE" or "")
end

local function CanUseItalic(text)
    for char in text:gmatch("[\194-\244][\128-\191]+") do
        local point = ns.Unicode.Decode(char)
        local latin = point <= 0x024F
        local combining = point >= 0x0300 and point <= 0x036F
        local punctuation = point >= 0x2000 and point <= 0x206F
        if not (latin or combining or punctuation) then
            return false
        end
    end
    return true
end

local function MeasureText(ruler, text, style)
    ApplyFont(ruler, style)
    ruler:SetText(Widgets.Literal(text))
    return ruler:GetStringWidth()
end

function Layout:AppendText(text)
    self.textLength = self.textLength + #text
    local index = #self.textParts + 1
    self.textParts[index] = text
    return index
end

function Layout:AddSelectable(record, leading)
    if leading and leading > 0 then
        self:AppendText(string.rep(" ", leading))
    end
    record.textOffset = self.textLength
    record.textPart = self:AppendText(record.text)
    self.textTop = math.min(self.textTop, record.y)
    self.textBottom = math.max(self.textBottom, record.y + record.height)
    self.records[#self.records + 1] = record
end

function Layout:Rect(x, y, width, height, color)
    for top = y, y + height - 1, STRIP do
        self.records[#self.records + 1] = {
            kind = "rect", x = x, y = top, width = width, height = math.min(STRIP, y + height - top), color = color,
        }
    end
end

local function ImageSource(url)
    local id = url:match("^[Ff]ile[Ii][Dd]:(%d+)$")
    if id then
        id = tonumber(id)
        return id > 0 and id <= 0x7FFFFFFF and id or nil
    end
    local path = url:gsub("/", "\\")
    if path:lower():match("^interface\\") and not path:find("..", 1, true) and not path:find("[|%c]") then
        return path
    end
end

local function Runs(nodes, style, out)
    for _, node in ipairs(nodes) do
        local kind = node.kind
        if kind == "itemName" then
            local url, name = ItemLinks.Lookup(node.name)
            local runStyle = style
            if url then
                runStyle = Copy(style)
                runStyle.url = url
                runStyle.itemHyperlink = ItemLinks.Hyperlink(url, name)
            end
            out[#out + 1] = { text = name or node.text, style = runStyle }
        elseif kind == "text" or kind == "code" or kind == "literal" then
            local runStyle = style
            if kind == "code" then
                runStyle = Copy(style)
                runStyle.code = true
            end
            out[#out + 1] = { text = Inline.Text(node), style = runStyle }
        elseif kind == "break" or kind == "softbreak" then
            out[#out + 1] = { lineBreak = true }
        elseif kind == "image" then
            local alt = Inline.Plain(node.children)
            local source = ImageSource(node.url)
            if source then
                out[#out + 1] = { image = source, alt = alt, style = style }
            else
                local imageStyle = Copy(style)
                imageStyle.url = style.url or (node.url ~= "" and node.url or nil)
                out[#out + 1] = { text = "[Image: " .. alt .. "]", style = imageStyle }
            end
        elseif node.children then
            local childStyle = Copy(style)
            if kind == "link" then
                childStyle.url = node.url
                childStyle.title = node.title
                if ItemLinks.IsTarget(node.url) then
                    childStyle.itemHyperlink = ItemLinks.Hyperlink(node.url, Inline.Plain(node.children))
                end
            else
                childStyle[kind] = true
            end
            Runs(node.children, childStyle, out)
        end
    end
end

function Layout:Flow(runs, x, y, width, base, alignment, preserveSpaces)
    local row, advance, pending = {}, 0, 0
    local parts = {}
    local lineHeight = base.size + 6
    local afterImage
    local function Flush()
        -- A word wider than the available line fits on its own at a smaller scale.
        local scale = advance > width and width / advance or 1
        local remaining = math.max(0, width - advance * scale)
        local offset = 0
        if alignment == "CENTER" then
            offset = remaining / 2
        elseif alignment == "RIGHT" then
            offset = remaining
        end
        for _, record in ipairs(row) do
            record.x = record.x * scale + x + offset
            record.y = y
            record.width = record.width * scale
            record.height = lineHeight
            record.scale = scale
            record.leadingWidth = record.leadingWidth * scale
            self:AddSelectable(record, record.leading)
            if record.style.code then
                self:Rect(record.x - 1, y - 1, record.width + 2, lineHeight * scale, CODE_BG)
            end
        end
        y = y + lineHeight
        row, advance, pending = {}, 0, 0
    end
    local function Put(value, style, measured, gap, space)
        local last = row[#row]
        if last and last.style == style then
            last.text = last.text .. (gap > 0 and string.rep(" ", gap) or "") .. value
            last.width = advance + measured - last.x
        else
            row[#row + 1] = {
                kind = "text", text = value, x = advance, width = measured, style = style,
                leading = gap, leadingWidth = space,
            }
        end
        advance = advance + measured
    end
    local function PutWord()
        local first = parts[1]
        if not first then
            return
        end
        local measured = 0
        for _, part in ipairs(parts) do
            part.width = MeasureText(self.ruler, part.text, part.style)
            measured = measured + part.width
        end
        local gap = pending
        local style = first.style
        local space = gap > 0 and (MeasureText(self.ruler, "M M", style) - MeasureText(self.ruler, "MM", style)) * gap or 0
        if #row > 0 and advance + space + measured > width then
            Flush()
            self:AppendText(string.rep(" ", gap))
            space, gap = 0, 0
        end
        advance = advance + space
        for _, part in ipairs(parts) do
            Put(part.text, part.style, part.width, gap, space)
            gap, space = 0, 0
        end
        parts, pending = {}, 0
    end
    for _, run in ipairs(runs) do
        if run.lineBreak then
            PutWord()
            Flush()
            self:AppendText("\n")
            afterImage = nil
        elseif run.image then
            PutWord()
            if #row > 0 then
                Flush()
                self:AppendText("\n")
            elseif afterImage then
                self:AppendText("\n")
            end
            local size = math.min(64, width)
            self:AddSelectable({
                kind = "image", x = x, y = y + 2, width = size, height = size, texture = run.image,
                alt = run.alt, style = run.style, text = run.alt ~= "" and run.alt or "Image",
            })
            y = y + size + 6
            afterImage = true
        else
            if afterImage then
                self:AppendText("\n")
                afterImage = nil
            end
            local style = run.style
            if style.code then
                style.font = self.code.font
            elseif style.em and self.italic and CanUseItalic(run.text) then
                style = Copy(style)
                style.font = self.italic
            end
            local value = run.text:gsub("\t", preserveSpaces and "    " or " ")
            for spaces, text in value:gmatch("( *)([^ ]*)") do
                if #spaces > 0 then
                    PutWord()
                    if preserveSpaces or #row > 0 then
                        pending = preserveSpaces and pending + #spaces or 1
                    end
                end
                -- Markdown can change styles in the middle of a word.
                if text ~= "" then
                    local last = parts[#parts]
                    if last and last.style == style then
                        last.text = last.text .. text
                    else
                        parts[#parts + 1] = { text = text, style = style }
                    end
                end
            end
        end
    end
    PutWord()
    if #row > 0 or preserveSpaces then
        Flush()
    end
    return y
end

function Layout:Inline(nodes, x, y, width, style, alignment)
    local runs = {}
    Runs(nodes, style, runs)
    return self:Flow(runs, x, y, width, style, alignment)
end

function Layout:Table(node, x, y, width)
    local columns = #node.header
    local cellWidth = width / columns
    if cellWidth < 38 then
        local inset = math.min(10, width / 4)
        local rows = #node.rows > 0 and node.rows or { {} }
        for rowIndex, row in ipairs(rows) do
            for col, cell in ipairs(node.header) do
                if rowIndex > 1 or col > 1 then
                    self:AppendText("\n")
                end
                y = self:Inline(cell, x, y, width, self.heading)
                if row[col] then
                    self:AppendText("\n")
                    y = self:Inline(row[col], x + inset, y, width - inset, self.body)
                end
                y = y + 3
            end
            self:Rect(x, y, width, 1, RULE)
            y = y + 7
        end
        return y + 5
    end

    local function DrawRow(row, style, background)
        local start = y
        local finish = start + style.size + 13
        for col, cell in ipairs(row) do
            if col > 1 then
                self:AppendText("\t")
            end
            local left = x + (col - 1) * cellWidth
            local cellBottom = self:Inline(cell, left + 4, start + 4, cellWidth - 8, style, node.alignment[col])
            finish = math.max(finish, cellBottom + 4)
        end
        self:Rect(x, start, width, finish - start, background)
        for col = 0, columns do
            self:Rect(x + col * cellWidth, start, 1, finish - start, RULE)
        end
        self:Rect(x, finish, width, 1, RULE)
        y = finish + 1
    end
    DrawRow(node.header, self.heading, HEAD_BG)
    for index, row in ipairs(node.rows) do
        self:AppendText("\n")
        DrawRow(row, self.body, index % 2 == 0 and CODE_BG or { 0.14, 0.11, 0.07, 0.65 })
    end
    return y + 8
end

function Layout:List(node, x, y, width)
    if self.canTrack and node.checklist then
        local buttonWidth = math.min(TRACK_BUTTON_WIDTH, width)
        self.records[#self.records + 1] = {
            kind = "track", x = x + width - buttonWidth, y = y, width = buttonWidth,
            height = TRACK_BUTTON_HEIGHT, checklist = node.checklist,
        }
        y = y + TRACK_BUTTON_HEIGHT + 2
    end
    local depth = self.listDepth
    local textIndent = string.rep("  ", depth)
    for index, entry in ipairs(node.children) do
        if index > 1 then
            self:AppendText(node.loose and "\n\n" or "\n")
        end
        if depth > 0 then
            self:AppendText(textIndent)
        end
        local indent, markerBottom
        if entry.taskOffset then
            indent = math.min(width / 4, CHECKBOX_SIZE + 6)
            local size = math.min(indent, CHECKBOX_SIZE)
            self:AddSelectable({
                kind = "task", x = x, y = y, width = size, height = size, task = entry,
                text = entry.checked and "[x]" or "[ ]",
            })
            markerBottom = y + CHECKBOX_SIZE
        else
            local marker = node.start and (node.start + index - 1) .. "." or "•"
            indent = math.min(width / 4, math.max(20, MeasureText(self.ruler, marker, self.heading) + 8))
            markerBottom = self:Flow({ { text = marker, style = self.heading } }, x + 2, y, indent, self.heading)
        end
        self:AppendText(" ")
        self.listDepth = depth + 1
        local bodyBottom = self:Blocks(entry.children, x + indent, y, width - indent, not node.loose)
        self.listDepth = depth
        y = math.max(markerBottom, bodyBottom)
    end
    return y + 5
end

function Layout:AddCopyBlock(node, x, top, width, bottom)
    self.copyBlocks[#self.copyBlocks + 1] = { x = x, right = x + width, y = top, bottom = bottom, node = node }
end

function Layout:Blocks(nodes, x, y, width, compact)
    for index, node in ipairs(nodes) do
        local kind = node.kind
        if index > 1 and kind ~= "rule" then
            self:AppendText(compact and "\n" or "\n\n")
        end
        if kind == "heading" then
            local style = Copy(self.heading)
            style.size = HEADING_SIZE[node.level] + self.textSizeOffset
            y = self:Inline(node.runs, x, y + 3, width, style) + 5
        elseif kind == "paragraph" then
            y = self:Inline(node.runs, x, y, width, self.body) + (compact and 2 or 7)
        elseif kind == "rule" then
            self:Rect(x, y + 5, width, 1, RULE)
            y = y + 15
        elseif kind == "quote" then
            local inset = math.min(13, width / 8)
            local gutter = math.min(QUOTE_GUTTER, width / 3)
            local bottom = self:Blocks(node.children, x + inset, y + 3, width - inset - gutter, compact)
            bottom = math.max(bottom, y + QUOTE_BUTTON_HEIGHT)
            self:Rect(x + 1, y, 2, bottom - y, RULE)
            self:AddCopyBlock(node, x, y, width, bottom)
            y = bottom + 5
        elseif kind == "list" then
            y = self:List(node, x, y, width)
        elseif kind == "code" or kind == "html" then
            local top = y
            local inset = math.min(9, width / 8)
            local gutter = kind == "code" and math.min(COPY_GUTTER, width / 3) or 0
            local textWidth = width - inset - math.max(inset, gutter)
            y = y + 6
            if node.info and node.info ~= "" then
                y = self:Flow({ { text = node.info, style = self.heading } }, x + inset, y, textWidth, self.heading)
            end
            for index, line in ipairs(node.lines) do
                if index > 1 or (node.info and node.info ~= "") then
                    self:AppendText("\n")
                end
                y = self:Flow({ { text = line, style = self.code } }, x + inset, y, textWidth, self.code, nil, true)
            end
            local bottom = y + 6
            if kind == "code" then
                bottom = math.max(bottom, top + COPY_BUTTON_SIZE)
                self:AddCopyBlock(node, x, top, width, bottom)
            end
            self:Rect(x, top, width, bottom - top, CODE_BG)
            y = bottom + 7
        elseif kind == "table" then
            y = self:Table(node, x, y, width)
        end
    end
    return y
end

local function MakeCopyButton(scroll, action)
    local button = CreateFrame("Button", nil, scroll)
    button:SetFrameLevel(scroll:GetFrameLevel() + 3)
    button:SetSize(COPY_BUTTON_SIZE, COPY_BUTTON_SIZE)
    button:SetAlpha(0.55)
    button:Hide()
    for _, segment in ipairs(COPY_ICON) do
        local stroke = Widgets.Swatch(button, "ARTWORK", PAPER[1], PAPER[2], PAPER[3], 1)
        stroke:SetPoint("TOPLEFT", segment[1], segment[2])
        stroke:SetSize(segment[3], segment[4])
    end
    button:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.block.node.kind == "code" and "Copy code" or "Copy quote")
        GameTooltip:Show()
    end)
    local function ClearHover(self)
        self:SetAlpha(0.55)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end
    button:SetScript("OnLeave", ClearHover)
    button:SetScript("OnHide", ClearHover)
    button:SetScript("OnClick", function(self)
        if self.block then
            action(self.block.node)
        end
    end)
    return button
end

function Preview:HideBlockButtons()
    self.shareButton:Hide()
    self.copyButton:Hide()
    self.copyButton.block = nil
end

function Preview:CursorInReader()
    local x, y = GetCursorPosition()
    local scale = self.scroll:GetEffectiveScale()
    return x / scale - self.scroll:GetLeft(), self.scroll:GetTop() - y / scale + self.scroll:GetVerticalScroll()
end

function Preview:UpdateBlockButtons()
    local scroll, button, share = self.scroll, self.copyButton, self.shareButton
    if share:IsMenuOpen() then
        return
    end
    if #self.copyBlocks > 0 and scroll:IsMouseOver() then
        local focus = GetMouseFoci()[1]
        while focus and focus ~= scroll do
            focus = focus:GetParent()
        end
        if focus then
            local offset, height = scroll:GetVerticalScroll(), scroll:GetHeight()
            local x, y = self:CursorInReader()
            local overButton = button:IsShown() and button:IsMouseOver() or share:IsShown() and share:IsMouseOver()
            local block = overButton and button.block
            if not block or block.bottom <= offset or block.y >= offset + height then
                block = nil
                -- Nested blocks are laid out before the enclosing quote.
                for _, candidate in ipairs(self.copyBlocks) do
                    if x >= candidate.x and x < candidate.right and y >= candidate.y and y < candidate.bottom then
                        block = candidate
                        break
                    end
                end
            end
            if block then
                local isQuote = block.node.kind == "quote"
                local buttonsHeight = isQuote and QUOTE_BUTTON_HEIGHT or COPY_BUTTON_SIZE
                local top = math.min(math.max(0, block.y - offset), math.max(0, height - buttonsHeight))
                if button.block ~= block or button.top ~= top then
                    button:ClearAllPoints()
                    button:SetPoint("TOPRIGHT", scroll, "TOPLEFT", block.right, -top)
                    button.block, button.top = block, top
                end
                button:Show()
                share:SetShown(isQuote)
                return
            end
        end
    end
    self:HideBlockButtons()
end

function Preview:SelectionX(record, bytes)
    if bytes < 0 then
        return record.leadingWidth * bytes / record.leading
    elseif bytes == 0 then
        return 0
    elseif bytes == #record.text or record.kind ~= "text" then
        return record.width
    end
    local widths = record.caretWidths or {}
    record.caretWidths = widths
    if widths[bytes] == nil then
        local prefix = record.text:sub(1, bytes)
        local width = MeasureText(self.ruler, prefix .. "M", record.style) - MeasureText(self.ruler, "M", record.style)
        widths[bytes] = math.max(0, math.min(record.width, width * record.scale))
    end
    return widths[bytes]
end

function Preview:PositionAt(x, y)
    if y < self.textTop then
        return 0
    elseif y >= self.textBottom then
        return self.textLength
    end

    local closest, bestX, bestY
    for index in pairs(self.active) do
        local record = self.records[index]
        if record.textOffset then
            local dy = math.max(record.y - y, y - record.y - record.height, 0)
            local dx = math.max(record.x - (record.leadingWidth or 0) - x, x - record.x - record.width, 0)
            if not closest or dy < bestY or (dy == bestY and (dx < bestX
                or (dx == bestX and record.textOffset < closest.textOffset))) then
                closest, bestX, bestY = record, dx, dy
            end
        end
    end
    if not closest then
        return
    end

    local localX = x - closest.x
    local offset = closest.textOffset
    if localX <= 0 then
        local spaces = closest.leading or 0
        if spaces > 0 and closest.leadingWidth > 0 then
            return offset - math.min(spaces, math.floor(-localX * spaces / closest.leadingWidth + 0.5))
        end
        return offset
    elseif localX >= closest.width or closest.kind ~= "text" then
        return localX >= closest.width / 2 and offset + #closest.text or offset
    end

    local carets = closest.carets
    if not carets then
        carets = { 0 }
        for nextByte in closest.text:gmatch("[^\128-\191][\128-\191]*()") do
            carets[#carets + 1] = nextByte - 1
        end
        closest.carets = carets
    end
    local first, last = 1, #carets
    while first < last do
        local middle = math.floor((first + last) / 2)
        local boundary = (self:SelectionX(closest, carets[middle]) + self:SelectionX(closest, carets[middle + 1])) / 2
        if localX < boundary then
            last = middle
        else
            first = middle + 1
        end
    end
    return offset + carets[first]
end

function Preview:PaintSelection(item, record)
    local offset = record.textOffset
    if offset and self.selectionStart then
        local first = math.max(self.selectionStart - offset, -(record.leading or 0))
        local last = math.min(self.selectionEnd - offset, #record.text)
        if first < last then
            local left = self:SelectionX(record, first)
            local right = self:SelectionX(record, last)
            item.selection = item.selection or Widgets.Swatch(self.child, "ARTWORK", unpack(SELECTION_COLOR))
            item.selection:ClearAllPoints()
            item.selection:SetPoint("TOPLEFT", self.child, "TOPLEFT", record.x + left, -record.y)
            item.selection:SetSize(math.max(1, right - left), record.height)
            item.selection:Show()
            return
        end
    end
    if item.selection then
        item.selection:Hide()
    end
end

function Preview:SetSelection(first, last)
    if first == last then
        first, last = nil, nil
    end
    if self.selectionStart == first and self.selectionEnd == last then
        return
    end
    self.selectionStart, self.selectionEnd = first, last
    for index, item in pairs(self.active) do
        self:PaintSelection(item, self.records[index])
    end
end

function Preview:ClearSelection()
    self.drag = nil
    self:SetSelection(nil, nil)
    self.copyEdit:Hide()
    self.copyEdit:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    self.copyEdit:UnregisterEvent("MODIFIER_STATE_CHANGED")
end

function Preview:UpdateCopyFocus()
    local edit = self.copyEdit
    if not IsControlKeyDown() then
        edit:Hide()
    elseif self.selectionStart and not GetCurrentKeyBoardFocus() then
        local text = table.concat(self.textParts):sub(self.selectionStart + 1, self.selectionEnd)
        edit:SetText(text)
        edit:Show()
        edit:SetFocus()
        edit:HighlightText()
    end
end

function Preview:BeginSelection(item)
    self:ClearSelection()
    local x, y = self:CursorInReader()
    if self.textLength > 0 then
        self.drag = { x = x, y = y, anchor = self:PositionAt(x, y), record = item and item.record }
    end
end

function Preview:MoveSelection()
    local drag = self.drag
    local x, y = self:CursorInReader()
    if not drag.moved then
        if math.max(math.abs(x - drag.x), math.abs(y - drag.y)) < DRAG_THRESHOLD then
            return
        end
        drag.moved = true
        self:HideBlockButtons()
    end
    if drag.lastX == x and drag.lastY == y then
        return
    end
    drag.lastX, drag.lastY = x, y
    local offset, height = self.scroll:GetVerticalScroll(), self.scroll:GetHeight()
    local position = self:PositionAt(x, math.max(offset, math.min(y, offset + height)))
    if position then
        drag.anchor = drag.anchor or position
        self:SetSelection(math.min(drag.anchor, position), math.max(drag.anchor, position))
    end
end

function Preview:EndSelection(item)
    local drag = self.drag
    if not drag then
        return false
    end
    self:MoveSelection()
    self.drag = nil
    if self.selectionStart then
        local focus = GetCurrentKeyBoardFocus()
        if focus then
            focus:ClearFocus()
        end
        self.copyEdit:RegisterEvent("GLOBAL_MOUSE_DOWN")
        self.copyEdit:RegisterEvent("MODIFIER_STATE_CHANGED")
        self:UpdateCopyFocus()
    end
    return not drag.moved and item and drag.record == item.record and self.scroll:IsMouseOver() and GetMouseFoci()[1] == item
end

function Preview:UpdateSelection(elapsed)
    if not self.drag then
        return
    end
    if not IsMouseButtonDown("LeftButton") then
        self:EndSelection()
        return
    end
    self:MoveSelection()
    if self.drag.moved then
        local _, y = self:CursorInReader()
        local scroll = self.scroll
        local offset, height = scroll:GetVerticalScroll(), scroll:GetHeight()
        local outside = y - math.max(offset, math.min(y, offset + height))
        if outside ~= 0 then
            local speed = math.max(-600, math.min(600, outside * 12))
            scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), offset + elapsed * speed)))
            self:MoveSelection()
        end
    end
end

local function HideTooltip(item)
    if GameTooltip:IsOwned(item) then
        GameTooltip:Hide()
    end
end

local function MakeItem(parent, kind, preview)
    if kind == "rect" then
        return parent:CreateTexture(nil, "BACKGROUND")
    end
    if kind == "track" then
        return Widgets.Button(parent, "Track", TRACK_BUTTON_WIDTH, function(self)
            local checklist = self.checklist
            if checklist and preview.toggleTrack(preview.bodySource, checklist) then
                self:SetText(checklist.trackID and "Untrack" or "Track")
            end
        end)
    end
    if kind == "task" then
        local item = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        item:SetScript("OnClick", function(self)
            local task = self.task
            if task then
                preview:ToggleTask(self.record)
                self:SetChecked(task.checked)
            end
        end)
        return item
    end
    local item = CreateFrame("Button", nil, parent)
    local label = Widgets.Label(item)
    label:SetPoint("TOPLEFT")
    label:SetWordWrap(false)
    item.label = label
    item.line = item:CreateTexture(nil, "ARTWORK")
    item.icon = kind == "image" and item:CreateTexture(nil, "ARTWORK") or nil
    if item.icon then
        item.icon:SetAllPoints()
    end
    local function OpenLink(self, button)
        if self.itemHyperlink then
            SetItemRef(self.url, self.itemHyperlink, button, self)
        elseif self.url then
            preview.openLink(self.url)
        end
    end
    if kind == "text" then
        item:SetScript("OnMouseDown", function(self, button)
            if button == "LeftButton" then
                preview:BeginSelection(self)
            end
        end)
        item:SetScript("OnMouseUp", function(self, button)
            if button == "LeftButton" and preview:EndSelection(self) then
                OpenLink(self, button)
            end
        end)
    else
        item:SetScript("OnClick", OpenLink)
    end
    item:SetScript("OnEnter", function(self)
        local text = self.hint or self.url
        if self.itemHyperlink then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetHyperlink(self.itemHyperlink)
        elseif text and text ~= "" then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:AddLine(Widgets.Literal(text), 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    item:SetScript("OnLeave", HideTooltip)
    item:SetScript("OnHide", HideTooltip)
    return item
end

local function Paint(item, record, parent, tasksEditable)
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", parent, "TOPLEFT", record.x, -record.y)
    item:SetSize(math.max(1, record.width), record.height)
    if record.kind == "rect" then
        item:SetColorTexture(unpack(record.color))
        return
    end
    item.record = record
    if record.kind == "track" then
        item.checklist = record.checklist
        item:SetText(record.checklist.trackID and "Untrack" or "Track")
    elseif record.kind == "task" then
        item.task = record.task
        item:SetChecked(record.task.checked)
        item:SetEnabled(tasksEditable)
    else
        local style = record.style
        item.url = style.url
        item.itemHyperlink = style.itemHyperlink
        item.hint = style.title or record.alt
        item:EnableMouse(record.kind == "text" or item.url ~= nil or (item.hint ~= nil and item.hint ~= ""))
        item.line:Hide()
        if record.kind == "image" then
            local loaded = item.icon:SetTexture(record.texture)
            item.icon:SetShown(loaded ~= false)
            item.label:SetFontObject(GameFontHighlightSmall)
            item.label:SetText(Widgets.Literal(record.text))
            item.label:SetShown(loaded == false)
        else
            local color = (item.url and LINK) or (style.strong and GOLD) or (style.em and AMBER)
                or (style.code and CODE_TEXT) or PAPER
            ApplyFont(item.label, style)
            item.label:SetSmoothScaling(record.scale < 1)
            item.label:SetTextScale(record.scale)
            item.label:SetTextColor(unpack(color))
            item.label:SetText(Widgets.Literal(record.text))
            item.label:Show()
            if style.strike or item.url then
                item.line:ClearAllPoints()
                local lineOffset = style.strike and style.size / 2 or style.size + 1
                item.line:SetPoint("TOPLEFT", item, "TOPLEFT", 0, -lineOffset * record.scale)
                item.line:SetSize(math.max(1, record.width), 1)
                item.line:SetColorTexture(color[1], color[2], color[3], 0.85)
                item.line:Show()
            end
        end
    end
end

function Preview:Release(index, item)
    local kind = self.records[index].kind
    if item.selection then
        item.selection:Hide()
    end
    item:Hide()
    if kind == "task" then
        item.task = nil
    elseif kind == "track" then
        item.checklist = nil
    end
    self.active[index] = nil
    local pool = self.pools[kind]
    pool[#pool + 1] = item
end

function Preview:Visible()
    if not self.scroll:IsVisible() then
        return
    end
    local offset = self.scroll:GetVerticalScroll()
    local low, high = 1, #self.records + 1
    local limit = offset - STRIP - 16
    while low < high do
        local middle = math.floor((low + high) / 2)
        if self.records[middle].y < limit then
            low = middle + 1
        else
            high = middle
        end
    end
    local first = low
    local bottom = offset + self.scroll:GetHeight() + 16
    local last = first
    while self.records[last] and self.records[last].y <= bottom do
        last = last + 1
    end
    for index, item in pairs(self.active) do
        if index < first or index >= last then
            self:Release(index, item)
        end
    end
    for index = first, last - 1 do
        if not self.active[index] then
            local record = self.records[index]
            local item = table.remove(self.pools[record.kind]) or MakeItem(self.child, record.kind, self)
            self.active[index] = item
            Paint(item, record, self.child, self.tasksEditable)
            self:PaintSelection(item, record)
            item:Show()
        end
    end
end

function Preview:Reflow(resetScroll)
    self:ClearSelection()
    local width = self.scroll:GetWidth() - 2 * PADDING
    if width < 30 then
        return
    end
    for index, item in pairs(self.active) do
        self:Release(index, item)
    end
    self:HideBlockButtons()
    local layout = setmetatable({
        records = {}, copyBlocks = {}, ruler = self.ruler, body = self.body, heading = self.heading, code = self.code,
        italic = self.italic, textSizeOffset = self.body.size - DEFAULT_TEXT_SIZE,
        canTrack = self.tasksEditable and self.toggleTrack ~= nil,
        textParts = {}, textLength = 0, textTop = math.huge, textBottom = 0, listDepth = 0,
    }, Layout)
    local bottom = layout:Blocks(self.document or {}, PADDING, 12, width)
    table.sort(layout.records, function(a, b) return a.y < b.y end)
    self.records = layout.records
    self.copyBlocks = layout.copyBlocks
    self.textParts, self.textLength = layout.textParts, layout.textLength
    self.textTop, self.textBottom = layout.textTop, layout.textBottom
    Widgets.SizeScroll(self.scroll, self.child, bottom + 12)
    if resetScroll then
        self.scroll:SetVerticalScroll(0)
    end
    self:Visible()
end

function Preview:SetTextSize(size)
    if size == self.body.size then
        return
    end
    self.body.size, self.heading.size, self.code.size = size, size - 1, size - 1
    self:Reflow()
end

function Preview:SetBody(body, tasksEditable, document, keepScroll)
    local changed = body ~= self.bodySource
    local wasEditable = self.tasksEditable
    self.tasksEditable = tasksEditable == true
    if changed then
        self.bodySource = body
        self.document = body and (document or ns.Markdown.Parse(body)) or nil
    end
    if changed or self.tasksEditable ~= wasEditable then
        self:Reflow(changed and not keepScroll)
    end
end

function Preview:JumpToChecklist(id)
    for _, record in ipairs(self.records) do
        if record.kind == "track" and record.checklist.trackID == id then
            self.scroll:SetVerticalScroll(math.min(math.max(0, record.y - 8), self.scroll:GetVerticalScrollRange()))
            return
        end
    end
end

function Preview:ToggleTask(record)
    if not self.tasksEditable then
        return
    end
    local task = record.task
    local body, checked = ns.Markdown.ToggleTask(self.bodySource, task.taskOffset)
    if body and self.saveTask(self.bodySource, body) then
        self.bodySource = body
        task.checked = checked
        record.text = checked and "[x]" or "[ ]"
        self.textParts[record.textPart] = record.text
    end
end

function Preview.New(parent, openLink, saveTask, toggleTrack, showCopy)
    local scroll, child = Widgets.Scroll(parent, "PreviewScroll")
    local ruler = Widgets.Label(child)
    ruler:SetWordWrap(false)
    ruler:Hide()
    local bodyFont = GameFontHighlight:GetFont()
    local codeFont = ChatFontSmall:GetFont()
    local italicFont = ruler:SetFont(ITALIC_FONT, DEFAULT_TEXT_SIZE) and ITALIC_FONT or nil
    local self = setmetatable({
        scroll = scroll, child = child, ruler = ruler, openLink = openLink, saveTask = saveTask, italic = italicFont,
        toggleTrack = toggleTrack,
        body = { font = bodyFont, size = DEFAULT_TEXT_SIZE },
        heading = { font = bodyFont, size = DEFAULT_TEXT_SIZE - 1, strong = true },
        code = { font = codeFont, size = DEFAULT_TEXT_SIZE - 1 },
        pools = { text = {}, image = {}, rect = {}, task = {}, track = {} },
        records = {}, copyBlocks = {}, active = {}, tasksEditable = false, textLength = 0,
    }, Preview)
    self.copyButton = MakeCopyButton(scroll, function(node)
        local text = node.kind == "code" and table.concat(node.lines, "\n") or ns.Markdown.QuoteText(node, self.bodySource)
        showCopy(node.kind, text)
    end)
    self.shareButton = QuoteShare.Button(scroll, function()
        local block = self.copyButton.block
        if block and block.node.kind == "quote" then
            return block.node
        end
    end)
    self.shareButton:SetPoint("TOPRIGHT", self.copyButton, "BOTTOMRIGHT", 0, -QUOTE_BUTTON_GAP)
    -- Keep native EditBox selection and cursor rendering outside the game window.
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetAutoFocus(false)
    edit:Hide()
    edit:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 0, -32)
    edit:SetSize(320, 1)
    edit:SetFontObject(ChatFontNormal)
    edit:SetMultiLine(true)
    edit:SetAlpha(0)
    edit:EnableMouse(false)
    edit:SetScript("OnEvent", function(_, event, key)
        if event == "GLOBAL_MOUSE_DOWN" then
            self:ClearSelection()
        elseif key == "LCTRL" or key == "RCTRL" then
            self:UpdateCopyFocus()
        end
    end)
    edit:SetScript("OnEscapePressed", function() self:ClearSelection() end)
    edit:SetScript("OnHide", function(box)
        box:ClearFocus()
        box:ClearHighlightText()
    end)
    edit:SetScript("OnTextChanged", function(box, userInput)
        if userInput then
            box:Hide()
        end
    end)
    self.copyEdit = edit

    scroll:EnableMouse(true)
    scroll:HookScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            self:BeginSelection()
        end
    end)
    scroll:HookScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            self:EndSelection()
        end
    end)
    scroll:HookScript("OnUpdate", function(_, elapsed)
        self:UpdateSelection(elapsed)
        if edit:IsShown() and not IsControlKeyDown() then
            edit:Hide()
        end
        if not (self.drag and self.drag.moved) then
            self:UpdateBlockButtons()
        end
    end)
    scroll:HookScript("OnHide", function()
        self:ClearSelection()
        self:HideBlockButtons()
    end)
    scroll:HookScript("OnShow", function() self:Visible() end)
    scroll:HookScript("OnVerticalScroll", function()
        if self.shareButton:IsMenuOpen() then
            self.shareButton:CloseMenu()
        end
        self:Visible()
    end)
    scroll:HookScript("OnSizeChanged", function(_, width)
        if width ~= self.width then
            self.width = width
            self:Reflow()
        else
            self:Visible()
        end
    end)
    return self
end
