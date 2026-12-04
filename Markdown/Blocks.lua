local _, ns = ...

local Inline = ns.Inline
local HTML = ns.HTML
local Trim = Inline.Trim
local Markdown = {}
ns.Markdown = Markdown

local TASK_MARKER = "^%[([ \txX])%]"

local function NewLines()
    return { offsets = {}, lazy = {} }
end

local function AppendLine(lines, content, offset, lazy)
    local index = #lines + 1
    lines[index] = content
    lines.offsets[index] = offset
    lines.lazy[index] = lazy
end

local function AppendContent(lines, source, index, content, lazy)
    -- Container prefixes change, but the line's non-whitespace suffix stays aligned.
    local offset = source.offsets[index] + #source[index] - #content
    AppendLine(lines, content, offset, lazy)
end

local function Leading(line)
    local index, width = 1, 0
    while index <= #line do
        local char = line:sub(index, index)
        if char == " " then
            width = width + 1
        elseif char == "\t" then
            width = width + (4 - width % 4)
        else
            break
        end
        index = index + 1
    end
    return index, width
end

local function Outdent(line, amount)
    local index, width = 1, 0
    while width < amount do
        local char = line:sub(index, index)
        if char == " " then
            width = width + 1
        elseif char == "\t" then
            width = width + (4 - width % 4)
        else
            return line:sub(index)
        end
        index = index + 1
    end
    if amount % 4 ~= 0 then
        while index <= #line do
            local char = line:sub(index, index)
            if char == " " then
                width = width + 1
            elseif char == "\t" then
                width = width + (4 - width % 4)
            else
                break
            end
            index = index + 1
        end
    end
    return string.rep(" ", width - amount) .. line:sub(index)
end

local function Blank(line)
    return not line or not line:find("%S")
end

local function Heading(text)
    local hashes, content = text:match("^(#+)[ \t]+(.*)$")
    if not hashes then
        hashes = text:match("^(#+)$")
        content = ""
    end
    if hashes and #hashes <= 6 then
        content = (#content > 0 and content:match("^#+[ \t]*$")) and "" or content:gsub("[ \t]+#+[ \t]*$", "")
        return #hashes, content
    end
end

local function Thematic(text)
    local compact = text:gsub("[ \t]", "")
    return #compact >= 3 and (compact:match("^%-+$") or compact:match("^%*+$") or compact:match("^_+$"))
end

local function Fence(text)
    local marker, info = text:match("^(```+)(.*)$")
    if not marker then
        marker, info = text:match("^(~~~+)(.*)$")
    end
    if marker and (marker:sub(1, 1) ~= "`" or not info:find("`", 1, true)) then
        return marker, Trim(info)
    end
end

local function Quote(text, indent)
    if text:sub(1, 1) == ">" then
        local rest = text:sub(2)
        if rest:match("^[ \t]") then
            indent = indent or 0
            return Outdent(string.rep(" ", indent + 1) .. rest, indent + 2)
        end
        return rest
    end
end

local function ListMarker(text, indent)
    local ordered, delimiter, rest = text:match("^(%d+)([.)])(.*)$")
    if ordered and #ordered > 9 then
        return
    end
    if not delimiter then
        delimiter, rest = text:match("^([*+%-])(.*)$")
    end
    if not delimiter or (rest ~= "" and not rest:match("^[ \t]")) then
        return
    end
    local number = tonumber(ordered)
    local markerEnd = indent + 1 + #(ordered or "")
    local content
    local padding = 1
    if Blank(rest) then
        content = ""
    else
        local _, width = Leading(string.rep(" ", markerEnd) .. rest)
        padding = width - markerEnd
        if padding > 4 then
            padding = 1
        end
        content = Outdent(string.rep(" ", markerEnd) .. rest, markerEnd + padding)
    end
    return { delimiter = delimiter, number = number, indent = indent, column = markerEnd + padding, content = content }
end

local function StartsBlock(text, indent, inParagraph)
    if indent >= 4 then
        return not inParagraph
    end
    if Heading(text) or Thematic(text) or Fence(text) or Quote(text) ~= nil or HTML.BlockStart(text, inParagraph) then
        return true
    end
    local marker = ListMarker(text, indent)
    return marker and (not inParagraph or ((not marker.number or marker.number == 1) and marker.content ~= ""))
end

local function SplitRow(text)
    text = Trim(text)
    local cells, current = {}, {}
    local pos = text:sub(1, 1) == "|" and 2 or 1
    local foundPipe = pos == 2
    while pos <= #text do
        local char = text:sub(pos, pos)
        if char == "\\" and text:sub(pos + 1, pos + 1) == "|" then
            current[#current + 1] = "|"
            pos = pos + 1
        elseif char == "\\" and text:sub(pos + 1, pos + 1) == "\\" then
            current[#current + 1] = "\\\\"
            pos = pos + 1
        elseif char == "|" then
            cells[#cells + 1] = Trim(table.concat(current))
            current = {}
            foundPipe = true
        else
            current[#current + 1] = char
        end
        pos = pos + 1
    end
    if #current > 0 or not foundPipe then
        cells[#cells + 1] = Trim(table.concat(current))
    end
    return cells, foundPipe
end

local function TableHeader(lines, index, text)
    local delimiter = lines[index + 1]
    if not delimiter or lines.lazy[index + 1] or not delimiter:match("^[ \t]*[|:%-]") then
        return
    end
    local _, indent = Leading(delimiter)
    if indent >= 4 then
        return
    end
    local columns, headerHasPipe = SplitRow(text)
    local cells, delimiterHasPipe = SplitRow(delimiter)
    if #columns == 0 or #columns ~= #cells or not (headerHasPipe or delimiterHasPipe) then
        return
    end
    local alignment = {}
    for index, cell in ipairs(cells) do
        if not cell:match("^:?%-+:?$") then
            return
        end
        local left, right = cell:sub(1, 1) == ":", cell:sub(-1) == ":"
        alignment[index] = right and (left and "CENTER" or "RIGHT") or "LEFT"
    end
    return columns, alignment
end

local ParseBlocks

local function ReadFence(lines, index, indent, marker, info)
    local code = {}
    local char = marker:sub(1, 1)
    index = index + 1
    while lines[index] do
        local line = lines[index]
        local start, width = Leading(line)
        local close = Trim(line:sub(start))
        if width <= 3 and #close >= #marker and close:sub(1, 1) == char and close == string.rep(char, #close) then
            index = index + 1
            break
        end
        code[#code + 1] = Outdent(line, indent)
        index = index + 1
    end
    return { kind = "code", lines = code, info = Inline.Unescape(info) }, index
end

local function ReadIndentedCode(lines, index)
    local code, last = {}, 0
    while lines[index] do
        local _, width = Leading(lines[index])
        if width < 4 and not Blank(lines[index]) then
            break
        end
        code[#code + 1] = Outdent(lines[index], 4)
        if not Blank(lines[index]) then
            last = #code
        end
        index = index + 1
    end
    index = index - (#code - last)
    while #code > last do
        code[#code] = nil
    end
    return { kind = "code", lines = code }, index
end

local function ReadHTML(lines, index, close, ignoreCase)
    local content = {}
    while lines[index] and (close ~= "" or not Blank(lines[index])) do
        local line = lines[index]
        content[#content + 1] = line
        index = index + 1
        if close ~= "" and (ignoreCase and line:lower() or line):find(close, 1, true) then
            break
        end
    end
    return { kind = "html", lines = content }, index
end

local function CanContinue(line)
    local start, indent = Leading(line)
    local text = line:sub(start)
    while indent < 4 do
        local inner = Quote(text, indent)
        if inner == nil then
            local item = ListMarker(text, indent)
            inner = item and item.content
        end
        if inner == nil then
            break
        end
        start, indent = Leading(inner)
        text = inner:sub(start)
    end
    return indent < 4 and not Blank(text) and not StartsBlock(text, indent, true) and not HTML.BlockStart(text)
end

local function ReadQuote(lines, index, context, depth)
    local quoted = NewLines()
    local lazy = false
    while lines[index] do
        local start, indent = Leading(lines[index])
        local text = lines[index]:sub(start)
        local content = indent < 4 and Quote(text, indent)
        if content ~= nil and content ~= false then
            AppendContent(quoted, lines, index, content)
            lazy = CanContinue(content)
        elseif lazy and not Blank(text) and not StartsBlock(text, indent, true) then
            AppendContent(quoted, lines, index, lines[index], true)
        else
            break
        end
        index = index + 1
    end
    return { kind = "quote", children = ParseBlocks(quoted, context, depth + 1), lines = quoted }, index
end

local function ReadListItem(lines, index, marker)
    local item = NewLines()
    AppendContent(item, lines, index, marker.content)
    local lazy = CanContinue(marker.content)
    index = index + 1
    while lines[index] do
        local line = lines[index]
        local start, indent = Leading(line)
        local text = line:sub(start)
        if Blank(text) then
            AppendContent(item, lines, index, "")
            lazy = false
        elseif indent >= marker.column then
            if #item > 1 and Blank(item[1]) and Blank(item[2]) then
                break
            end
            local content = Outdent(line, marker.column)
            AppendContent(item, lines, index, content)
            lazy = CanContinue(content)
        elseif lazy and not StartsBlock(text, indent, true) and (indent >= 4 or not ListMarker(text, indent)) then
            AppendContent(item, lines, index, line, true)
        else
            break
        end
        index = index + 1
    end
    return item, index
end

local function ReadList(lines, index, first, context, depth)
    local node = { kind = "list", start = first.number, children = {} }
    local marker, trailing = first, 0
    repeat
        if context.listOffset and (not context.nestedOnly or depth > 0) then
            local start = Leading(lines[index])
            if lines.offsets[index] + start - 1 == context.listOffset then
                context.listMarker = marker
            end
        end
        local item
        item, index = ReadListItem(lines, index, marker)
        local children, separated = ParseBlocks(item, context, depth + 1)
        local entry = { kind = "item", children = children }
        local firstChild = children[1]
        if context.gfm and firstChild and firstChild.offset then
            local checkbox, label = firstChild.raw:match(TASK_MARKER .. "(.*)$")
            if checkbox and (label == "" or label:match("^%s")) then
                entry.checked = checkbox == "x" or checkbox == "X"
                entry.taskOffset = firstChild.offset + 1
                firstChild.raw = label:gsub("^%s+", "")
            end
        end
        node.children[#node.children + 1] = entry
        if lines[index] then
            local start, indent = Leading(lines[index])
            local text = lines[index]:sub(start)
            marker = indent < 4 and not Thematic(text) and ListMarker(text, indent)
        else
            marker = nil
        end
        local hasNextItem = marker and marker.delimiter == first.delimiter
        trailing = 0
        for i = #item, 2, -1 do
            if not Blank(item[i]) then
                break
            end
            trailing = trailing + 1
        end
        node.loose = node.loose or separated or (hasNextItem and trailing > 0)
    until not hasNextItem
    return node, index - trailing
end

local function ReadTable(lines, index, header, alignment)
    local node = { kind = "table", header = header, alignment = alignment, rows = {} }
    index = index + 2
    while not Blank(lines[index]) do
        local start, indent = Leading(lines[index])
        local text = lines[index]:sub(start)
        if StartsBlock(text, indent) then
            break
        end
        local cells = SplitRow(text)
        if #cells == 0 then
            break
        end
        for col = 1, #header do
            cells[col] = cells[col] or ""
        end
        for col = #cells, #header + 1, -1 do
            cells[col] = nil
        end
        node.rows[#node.rows + 1] = cells
        index = index + 1
    end
    return node, index
end

local function ReadDefinition(lines, index, text, references)
    if text:sub(1, 1) ~= "[" then
        return
    end
    local key, definition, incomplete = Inline.Definition(text)
    local after, nextIndex = index + 1, index + 1
    while not Blank(lines[nextIndex]) and #text < 8192 do
        local nextLine = Trim(lines[nextIndex])
        if not incomplete and not (definition and not definition.title and nextLine:match("^[\"'(]")) then
            break
        end
        text = text .. "\n" .. nextLine
        nextIndex = nextIndex + 1
        local nextKey, nextDefinition
        nextKey, nextDefinition, incomplete = Inline.Definition(text)
        if nextKey then
            key, definition, after = nextKey, nextDefinition, nextIndex
        end
        if nextDefinition and nextDefinition.title then
            break
        end
    end
    if key then
        references[key] = references[key] or definition
        return after
    end
end

local function ReadParagraph(lines, index, context)
    local paragraph = {}
    local offset = lines.offsets[index] + Leading(lines[index]) - 1
    while not Blank(lines[index]) do
        local start, indent = Leading(lines[index])
        local text = lines[index]:sub(start)
        local lazy = lines.lazy[index]
        if #paragraph > 0 and not lazy then
            local trimmed = Trim(text)
            if indent < 4 and (trimmed:match("^=+$") or trimmed:match("^%-+$")) then
                local level = trimmed:sub(1, 1) == "=" and 1 or 2
                return { kind = "heading", level = level, raw = table.concat(paragraph, "\n") }, index + 1
            end
            if StartsBlock(text, indent, true) then
                break
            end
        end
        if context.gfm and not lazy and indent < 4 then
            local header, alignment = TableHeader(lines, index, text)
            if header then
                if #paragraph == 0 then
                    return ReadTable(lines, index, header, alignment)
                end
                break
            end
        end
        paragraph[#paragraph + 1] = text
        index = index + 1
    end
    return { kind = "paragraph", raw = table.concat(paragraph, "\n"), offset = offset }, index
end

ParseBlocks = function(lines, context, depth)
    local nodes = {}
    if depth > 24 then
        return { { kind = "paragraph", raw = table.concat(lines, "\n") } }
    end
    local index, separated, pendingBlank = 1, false, false
    while index <= #lines do
        local line = lines[index]
        local start, indent = Leading(line)
        local text = line:sub(start)
        local node
        if Blank(text) then
            pendingBlank = #nodes > 0
            index = index + 1
        elseif indent >= 4 then
            node, index = ReadIndentedCode(lines, index)
        else
            local level, heading = Heading(text)
            local marker, info = Fence(text)
            local afterDefinition = ReadDefinition(lines, index, text, context.references)
            local list = ListMarker(text, indent)
            local htmlClose, ignoreCase = HTML.BlockStart(text)
            if marker then
                node, index = ReadFence(lines, index, indent, marker, info)
            elseif level then
                node, index = { kind = "heading", level = level, raw = heading }, index + 1
            elseif Thematic(text) then
                node, index = { kind = "rule" }, index + 1
            elseif Quote(text) ~= nil then
                node, index = ReadQuote(lines, index, context, depth)
            elseif list then
                node, index = ReadList(lines, index, list, context, depth)
            elseif htmlClose then
                node, index = ReadHTML(lines, index, htmlClose, ignoreCase)
            elseif afterDefinition then
                separated = separated or pendingBlank
                index = afterDefinition
            else
                node, index = ReadParagraph(lines, index, context)
            end
        end
        if node then
            separated = separated or pendingBlank
            pendingBlank = false
            nodes[#nodes + 1] = node
        end
    end
    return nodes, separated
end

local function CompileRow(row, context)
    for col, cell in ipairs(row) do
        row[col] = Inline.Parse(cell, context)
    end
end

local function Compile(nodes, context)
    for _, node in ipairs(nodes) do
        if node.raw then
            node.runs = Inline.Parse(node.raw, context)
            node.raw = nil
            node.offset = nil
        elseif node.kind == "table" then
            CompileRow(node.header, context)
            for _, row in ipairs(node.rows) do
                CompileRow(row, context)
            end
        elseif node.children then
            Compile(node.children, context)
        end
    end
end

local function SplitLines(text)
    local lines = NewLines()
    local start = 1
    while start <= #text do
        local ending = text:find("[\r\n]", start)
        local line = ending and text:sub(start, ending - 1) or text:sub(start)
        AppendLine(lines, line:gsub("%z", "�"), start)
        if not ending then
            break
        end
        start = ending + (text:sub(ending, ending + 1) == "\r\n" and 2 or 1)
    end
    return lines
end

function Markdown.Parse(text, extensions)
    local context = { references = {}, gfm = extensions ~= false }
    local nodes = ParseBlocks(SplitLines(text), context, 0)
    Compile(nodes, context)
    return nodes
end

local function FindListMarker(text, offset, nestedOnly)
    local context = { references = {}, gfm = true, listOffset = offset, nestedOnly = nestedOnly }
    ParseBlocks(SplitLines(text), context, 0)
    return context.listMarker
end

function Markdown.ContinueList(text, cursor, nested)
    local nextChar = text:sub(cursor + 1, cursor + 1)
    if nextChar ~= "" and nextChar ~= "\n" and nextChar ~= "\r" then
        return
    end
    local before = text:sub(1, cursor)
    local lineStart = (before:match("^.*()[\r\n]") or 0) + 1
    local line = before:sub(lineStart)
    local start, width = Leading(line)
    local candidate = ListMarker(line:sub(start), width)
    if not candidate then
        return
    end

    -- Use block parsing to distinguish list items from dividers and literal text in code blocks.
    local offset = lineStart + start - 1
    local marker = FindListMarker(before, offset)
    if not marker then
        -- An empty first child cannot interrupt its parent's paragraph until it has text.
        if width > 0 and Blank(candidate.content) and line:match("[ \t]$") then
            local previous = before:sub(1, lineStart - 1):gsub("[\r\n]+$", "")
            local parentLine = previous:sub((previous:match("^.*()[\r\n]") or 0) + 1)
            local parentStart, parentIndent = Leading(parentLine)
            if parentIndent < width and ListMarker(parentLine:sub(parentStart), parentIndent)
                and FindListMarker(before .. "item", offset, true) then
                return "", lineStart - 1
            end
        end
        return
    end

    local checkbox, label = marker.content:match(TASK_MARKER .. "(.*)$")
    local task = checkbox and (label == "" or label:match("^[ \t]"))
    local content = task and label or marker.content
    if Blank(content) then
        return "", lineStart - 1
    end

    local indent = line:sub(1, start - 1)
    if nested then
        indent = indent .. string.rep(" ", marker.column - marker.indent)
    end
    local prefix = marker.delimiter
    if marker.number then
        local number = nested and 1 or math.min(marker.number + 1, 999999999)
        prefix = number .. prefix
    end
    return indent .. prefix .. (task and " [ ] " or " ")
end

function Markdown.ToggleTask(text, offset)
    local marker = text:sub(offset - 1, offset + 1):match(TASK_MARKER)
    if marker then
        local checked = marker ~= "x" and marker ~= "X"
        return text:sub(1, offset - 1) .. (checked and "x" or " ") .. text:sub(offset + 1), checked
    end
end

function Markdown.QuoteText(quote, body)
    local lines, text = quote.lines, {}
    for i, line in ipairs(lines) do
        local start = line:find("%S")
        if start then
            -- Keep the quote's indentation and read the current contents, including any toggled tasks.
            local offset = lines.offsets[i] - 1
            text[i] = line:sub(1, start - 1) .. body:sub(offset + start, offset + #line)
        else
            text[i] = line
        end
    end
    return table.concat(text, "\n")
end
