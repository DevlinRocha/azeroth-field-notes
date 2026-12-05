local _, ns = ...

local Inline = {}
ns.Inline = Inline
local Unicode = ns.Unicode

local function Trim(text)
    return (text:match("^%s*(.-)%s*$"))
end
Inline.Trim = Trim

local function ToUTF8(value)
    if not value or value == 0 or value > 0x10FFFF or (value >= 0xD800 and value <= 0xDFFF) then
        return "�"
    elseif value < 0x80 then
        return string.char(value)
    elseif value < 0x800 then
        return string.char(0xC0 + math.floor(value / 64), 0x80 + value % 64)
    elseif value < 0x10000 then
        return string.char(0xE0 + math.floor(value / 4096), 0x80 + math.floor(value / 64) % 64, 0x80 + value % 64)
    end
    return string.char(0xF0 + math.floor(value / 262144), 0x80 + math.floor(value / 4096) % 64,
        0x80 + math.floor(value / 64) % 64, 0x80 + value % 64)
end
Inline.ToUTF8 = ToUTF8

local function EntityAt(text, pos)
    local name = text:match("^&([#%w]+);", pos)
    if not name then
        return
    end
    local hex = name:match("^#[xX]([%da-fA-F]+)$")
    local decimal = name:match("^#(%d+)$")
    local value
    if hex and #hex <= 6 then
        value = ToUTF8(tonumber(hex, 16))
    elseif decimal and #decimal <= 7 then
        value = ToUTF8(tonumber(decimal))
    elseif ns.Entity then
        value = ns.Entity(name)
    end
    if value then
        return value, pos + #name + 2
    end
end

function Inline.Unescape(text)
    local out = {}
    local i = 1
    while i <= #text do
        local plain = text:match("^[^\\&]+", i)
        if plain then
            out[#out + 1], i = plain, i + #plain
        elseif text:sub(i, i) == "\\" and text:sub(i + 1, i + 1):match("%p") then
            out[#out + 1], i = text:sub(i + 1, i + 1), i + 2
        else
            local value, after = EntityAt(text, i)
            out[#out + 1], i = value or text:sub(i, i), after or i + 1
        end
    end
    return table.concat(out)
end

function Inline.ReferenceKey(label)
    return Unicode.Fold(Trim(label):gsub("%s+", " "))
end

local function SkipWhitespace(text, pos)
    local _, finish = text:find("^%s*", pos)
    return finish + 1
end

local function Destination(text, pos, allowEmpty)
    local start = pos
    if text:sub(pos, pos) == "<" then
        pos = pos + 1
        while pos <= #text do
            local char = text:sub(pos, pos)
            if char == ">" then
                return Inline.Unescape(text:sub(start + 1, pos - 1)), pos + 1
            elseif char == "\n" or char == "<" then
                return
            end
            pos = pos + ((char == "\\" and text:sub(pos + 1, pos + 1):match("%p")) and 2 or 1)
        end
        return
    end
    local depth = 0
    while pos <= #text do
        local char = text:sub(pos, pos)
        if char:match("[%s%c]") or (char == ")" and depth == 0) then
            break
        end
        if char == "\\" and text:sub(pos + 1, pos + 1):match("%p") then
            pos = pos + 1
        elseif char == "(" then
            depth = depth + 1
        elseif char == ")" then
            depth = depth - 1
        end
        pos = pos + 1
    end
    if depth == 0 and (pos > start or allowEmpty) then
        return Inline.Unescape(text:sub(start, pos - 1)), pos
    end
end

local function LinkTitle(text, pos)
    local opener = text:sub(pos, pos)
    if opener ~= "'" and opener ~= '"' and opener ~= "(" then
        return
    end
    local closer = opener == "(" and ")" or opener
    local start = pos + 1
    pos = start
    while pos <= #text do
        local char = text:sub(pos, pos)
        if char == closer then
            return Inline.Unescape(text:sub(start, pos - 1)), pos + 1
        elseif opener == "(" and char == "(" then
            return
        end
        pos = pos + ((char == "\\" and text:sub(pos + 1, pos + 1):match("%p")) and 2 or 1)
    end
end

local function ReadTarget(text, pos, terminator)
    local start = SkipWhitespace(text, pos)
    local url, afterURL = Destination(text, start, terminator ~= "")
    if not url then
        return
    end
    local title
    pos = SkipWhitespace(text, afterURL)
    if pos > afterURL then
        local afterTitle
        title, afterTitle = LinkTitle(text, pos)
        if afterTitle then
            pos = SkipWhitespace(text, afterTitle)
        end
    end
    if (terminator == "" and pos > #text) or text:sub(pos, pos) == terminator then
        return url, title, pos + 1
    end
end

local function RunEnd(text, pos, char)
    while text:sub(pos, pos) == char do
        pos = pos + 1
    end
    return pos
end

local function CodeSpan(text, pos, after)
    local cursor = after
    while cursor <= #text do
        local found = text:find("`", cursor, true)
        if not found then
            return
        end
        cursor = RunEnd(text, found, "`")
        if cursor - found == after - pos then
            local value = text:sub(after, found - 1):gsub("\n", " ")
            if value:sub(1, 1) == " " and value:sub(-1) == " " and value:find("[^ ]") then
                value = value:sub(2, -2)
            end
            return value, cursor
        end
    end
end

local AngleLink

local function LabelEnd(text, pos, nested, code)
    local depth = 0
    while pos <= #text do
        local char = text:sub(pos, pos)
        if char == "\\" and text:sub(pos + 1, pos + 1):match("%p") then
            pos = pos + 1
        elseif char == "`" and code then
            local after = RunEnd(text, pos, char)
            local _, close = CodeSpan(text, pos, after)
            pos = (close or after) - 1
        elseif char == "<" and code then
            local _, _, linkEnd = AngleLink(text, pos)
            local after = linkEnd or ns.HTML.InlineEnd(text, pos)
            pos = after and after - 1 or pos
        elseif char == "[" then
            if not nested then
                return
            end
            depth = depth + 1
        elseif char == "]" then
            if depth == 0 then
                return pos
            end
            depth = depth - 1
        end
        pos = pos + 1
    end
end

function Inline.Definition(text)
    if text:sub(1, 1) ~= "[" then
        return
    end
    local close = LabelEnd(text, 2)
    if not close then
        return nil, nil, #text <= 1000
    end
    if close > 1001 or text:sub(close + 1, close + 1) ~= ":" then
        return
    end
    local key = Inline.ReferenceKey(text:sub(2, close - 1))
    if key == "" then
        return
    end
    local start = SkipWhitespace(text, close + 2)
    local url, afterURL = Destination(text, start, false)
    if not url then
        return nil, nil, start > #text
    end
    local after = SkipWhitespace(text, afterURL)
    if after > #text then
        return key, { url = url }
    end
    if after > afterURL and text:sub(after, after):match("^[\"'(]") then
        local title, finish = LinkTitle(text, after)
        if finish and SkipWhitespace(text, finish) > #text then
            return key, { url = url, title = title }
        end
        return nil, nil, not finish
    end
end

local function LinkAt(text, pos, references, image)
    local open = pos + (image and 1 or 0)
    local close = LabelEnd(text, open + 1, true, true)
    if not close then
        return
    end
    local label = text:sub(open + 1, close - 1)
    local nextChar = text:sub(close + 1, close + 1)
    if nextChar == "(" then
        local url, title, after = ReadTarget(text, close + 2, ")")
        if url then
            return label, url, title, after
        end
    end
    local key, after = label, close + 1
    if nextChar == "[" then
        local refEnd = LabelEnd(text, close + 2)
        if refEnd then
            local explicit = text:sub(close + 2, refEnd - 1)
            key, after = explicit == "" and label or explicit, refEnd + 1
        end
    end
    local reference = references[Inline.ReferenceKey(key)]
    if reference then
        return label, reference.url, reference.title, after
    end
end

function Inline.RewriteItemLinks(text, rewrite, literal)
    local out, start, pos = {}, 1, 1
    while pos <= #text do
        local at = text:find("[\\`%[<]", pos)
        if not at then
            break
        end
        local char = text:sub(at, at)
        pos = at + 1
        if char == "\\" and text:sub(pos, pos):match("%p") then
            pos = pos + 1
        elseif char == "`" then
            local after = RunEnd(text, at, char)
            local _, close = CodeSpan(text, at, after)
            pos = close or after
        elseif char == "<" then
            local _, _, after = AngleLink(text, at)
            pos = after or ns.HTML.InlineEnd(text, at) or pos
        elseif char == "[" and (at == 1 or text:sub(at - 1, at - 1) ~= "!") then
            local close = LabelEnd(text, pos, false)
            if close then
                local url, after = text:match("^%((item:[%w:%-]+)%)()", close + 1)
                if url then
                    local replacement = rewrite(text:sub(pos, close - 1), url, text:sub(at, after - 1))
                    if replacement then
                        out[#out + 1] = literal(text:sub(start, at - 1))
                        out[#out + 1] = replacement
                        start, pos = after, after
                    end
                end
            end
        end
    end
    out[#out + 1] = literal(text:sub(start))
    return table.concat(out)
end

AngleLink = function(text, pos)
    local value = text:match("^<([^<>%s]+)>", pos)
    if not value then
        return
    end
    local scheme = value:match("^([%a][%w+%.%-]+):")
    if scheme and #scheme <= 32 then
        return value, value, pos + #value + 2
    end
    if value:match("^[%w.!#$%%&'*+/=?^_`{}|~%-]+@[%w%-]+[%.%w%-]*$") then
        return value, "mailto:" .. value, pos + #value + 2
    end
end

local function BareLink(text, pos)
    local before = text:sub(pos - 1, pos - 1)
    if pos > 1 and not before:match("[%s%(%[%*_~]") then
        return
    end
    local value = text:match("^https?://[^%s<>]+", pos) or text:match("^www%.[^%s<>]+", pos)
    if not value then
        return
    end
    value = value:gsub("[?!.,:;*_'\"~]+$", "")
    local _, opens = value:gsub("%(", "")
    local _, closes = value:gsub("%)", "")
    while closes > opens and value:sub(-1) == ")" do
        value, closes = value:sub(1, -2), closes - 1
    end
    if value:match("^https?://[%w]") or value:match("^www%.[%w]") then
        local url = value:match("^www%.") and "https://" .. value or value
        return value, url, pos + #value
    end
end

local function Delimiter(text, pos, after, marker)
    local start = pos - 1
    while start > 0 and text:byte(start) >= 128 and text:byte(start) < 192 do
        start = start - 1
    end
    local prev = pos > 1 and text:sub(start, pos - 1) or ""
    local nextChar = text:match("^.[\128-\191]*", after) or ""
    local prevSpace, nextSpace = Unicode.IsSpace(prev), Unicode.IsSpace(nextChar)
    local prevPunct, nextPunct = Unicode.IsPunctuation(prev), Unicode.IsPunctuation(nextChar)
    local left = not nextSpace and (not nextPunct or prevSpace or prevPunct)
    local right = not prevSpace and (not prevPunct or nextSpace or nextPunct)
    local canOpen, canClose = left, right
    if marker == "_" then
        canOpen = left and (not right or prevPunct)
        canClose = right and (not left or nextPunct)
    end
    return { kind = "text", marker = marker, count = after - pos, open = canOpen, close = canClose }
end

local function Append(nodes, node)
    nodes[#nodes + 1] = node
end

local function AppendText(nodes, value)
    if value ~= "" then
        Append(nodes, { kind = "text", text = value })
    end
end

local function DelimiterMatches(opener, closer)
    if opener.marker ~= closer.marker or not opener.open then
        return false
    end
    if opener.marker == "~" then
        return opener.count == closer.count
    end
    return not ((opener.close or closer.open) and (opener.count + closer.count) % 3 == 0
        and (opener.count % 3 ~= 0 or closer.count % 3 ~= 0))
end

local function ResolveDelimiters(tokens)
    local nodes, openers = {}, {}
    for _, token in ipairs(tokens) do
        if token.close then
            local bottom = #openers
            while token.count > 0 and bottom > 0 do
                local opener = openers[bottom]
                if DelimiterMatches(opener, token) then
                    local used = math.min(opener.count, token.count, 2)
                    local children = {}
                    for j = opener.index + 1, #nodes do
                        local node = nodes[j]
                        children[#children + 1] = node
                        nodes[j] = nil
                    end
                    opener.count, token.count = opener.count - used, token.count - used
                    if opener.count == 0 then
                        nodes[opener.index] = nil
                    end
                    for j = #openers, bottom + (opener.count == 0 and 0 or 1), -1 do
                        openers[j] = nil
                    end
                    local kind = token.marker == "~" and "strike" or (used == 2 and "strong" or "em")
                    Append(nodes, { kind = kind, children = children })
                    bottom = #openers
                else
                    bottom = bottom - 1
                end
            end
        end
        if not token.marker or token.count > 0 then
            Append(nodes, token)
            if token.open then
                token.index = #nodes
                Append(openers, token)
            end
        end
    end
    return nodes
end

local function ContainsLink(nodes)
    for _, node in ipairs(nodes) do
        if node.kind == "link" or (node.children and ContainsLink(node.children)) then
            return true
        end
    end
    return false
end

local function Parse(text, context, allowBareLinks, depth)
    if depth > 24 then
        return { { kind = "text", text = text } }
    end
    local tokens = {}
    local pos = 1
    while pos <= #text do
        local char = text:sub(pos, pos)
        local nextChar = text:sub(pos + 1, pos + 1)
        local nextPos
        if char == "\\" and (nextChar == "\n" or nextChar:match("%p")) then
            if nextChar == "\n" then
                Append(tokens, { kind = "break" })
            else
                AppendText(tokens, nextChar)
            end
            nextPos = pos + 2
        elseif char == "&" then
            local value
            value, nextPos = EntityAt(text, pos)
            if value then
                AppendText(tokens, value)
            end
        elseif char == "`" then
            local after = RunEnd(text, pos, char)
            local value, close = CodeSpan(text, pos, after)
            Append(tokens, { kind = close and "code" or "text", text = value or text:sub(pos, after - 1) })
            nextPos = close or after
        elseif char == "*" or char == "_" or (context.gfm and char == "~") then
            nextPos = RunEnd(text, pos, char)
            if char == "~" and nextPos - pos > 2 then
                AppendText(tokens, text:sub(pos, nextPos - 1))
            else
                Append(tokens, Delimiter(text, pos, nextPos, char))
            end
        elseif char == " " or char == "\t" or char == "\n" then
            local whitespace = text:match("^[ \t]*", pos)
            local after = pos + #whitespace
            if text:sub(after, after) == "\n" then
                Append(tokens, { kind = whitespace:match("  $") and "break" or "softbreak" })
                nextPos = SkipWhitespace(text, after + 1)
            else
                AppendText(tokens, whitespace)
                nextPos = after
            end
        elseif char == "[" or (char == "!" and nextChar == "[") then
            local image = char == "!"
            local label, url, title, after = LinkAt(text, pos, context.references, image)
            if after then
                local children = Parse(label, context, false, depth + 1)
                if image or not ContainsLink(children) then
                    Append(tokens, { kind = image and "image" or "link", url = url, title = title, children = children })
                    nextPos = after
                end
            elseif not image and depth == 0 and context.gfm and (pos == 1 or text:sub(pos - 1, pos - 1) ~= "]") then
                local name, ending = text:match("^%[([^%[%]\n]+)%]()", pos)
                if name and name:find("%S") and not name:find("[\\`*_~<&]")
                    and not text:sub(ending, ending):match("[(:%[]") then
                    Append(tokens, { kind = "itemName", text = text:sub(pos, ending - 1), name = name })
                    nextPos = ending
                end
            end
        elseif char == "<" or (allowBareLinks and (char == "h" or char == "w")) then
            local label, url
            if char == "<" then
                label, url, nextPos = AngleLink(text, pos)
            else
                label, url, nextPos = BareLink(text, pos)
            end
            if url then
                Append(tokens, { kind = "link", url = url, children = { { kind = "text", text = label } } })
            end
        end
        if not nextPos and char == "<" then
            nextPos = ns.HTML.InlineEnd(text, pos)
            if nextPos then
                Append(tokens, { kind = "literal", text = text:sub(pos, nextPos - 1) })
            end
        end
        if not nextPos then
            local plain = text:match("^.[^\\&`*_~%s%[!<hw]*", pos)
            AppendText(tokens, plain)
            nextPos = pos + #plain
        end
        pos = nextPos
    end
    return ResolveDelimiters(tokens)
end

function Inline.Parse(text, context)
    return Parse(Trim(text), context, context.gfm, 0)
end

function Inline.Text(node)
    return node.text or string.rep(node.marker, node.count)
end

local function Flatten(nodes, out, omitItemBrackets)
    for _, node in ipairs(nodes) do
        if node.children then
            Flatten(node.children, out, omitItemBrackets)
        elseif node.kind == "break" or node.kind == "softbreak" then
            Append(out, " ")
        elseif omitItemBrackets and node.kind == "itemName" then
            Append(out, node.name)
        else
            Append(out, Inline.Text(node))
        end
    end
end

function Inline.Plain(nodes, omitItemBrackets)
    local out = {}
    Flatten(nodes, out, omitItemBrackets)
    return table.concat(out)
end
