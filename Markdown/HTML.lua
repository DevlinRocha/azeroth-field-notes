local _, ns = ...

-- Recognize Markdown's HTML boundaries so their contents stay literal in the reader.
local HTML = {}
ns.HTML = HTML

local rawTags = { pre = true, script = true, style = true, textarea = true }
local blockTags = {}
for tag in ([[
    address article aside base basefont blockquote body caption center col colgroup dd details dialog
    dir div dl dt fieldset figcaption figure footer form frame frameset h1 h2 h3 h4 h5 h6 head header
    hr html iframe legend li link main menu menuitem nav noframes ol optgroup option p param search
    section summary table tbody td tfoot th thead title tr track ul
]]):gmatch("%S+") do
    blockTags[tag] = true
end

local function ClosingToken(text, pos)
    if text:sub(pos, pos + 3) == "<!--" then
        return "-->"
    elseif text:sub(pos, pos + 1) == "<?" then
        return "?>"
    elseif text:sub(pos, pos + 8) == "<![CDATA[" then
        return "]]>"
    elseif text:match("^<!%a", pos) then
        return ">"
    end
end

function HTML.InlineEnd(text, start)
    local close = ClosingToken(text, start)
    if close then
        local _, finish = text:find(close, start + 2, true)
        return finish and finish + 1
    end
    local _, finish, slash = text:find("^<(/?)[%a][%w%-]*", start)
    if not finish then
        return
    end
    local pos = finish + 1
    if slash == "/" then
        local _, after = text:find("^%s*>", pos)
        return after and after + 1
    end
    while pos <= #text do
        local _, spaces = text:find("^%s*", pos)
        local char = text:sub(spaces + 1, spaces + 1)
        if char == ">" then
            return spaces + 2
        elseif text:sub(spaces + 1, spaces + 2) == "/>" then
            return spaces + 3
        elseif spaces < pos then
            return
        end
        local _, name = text:find("^[:_%a][:_%.%w%-]*", spaces + 1)
        if not name then
            return
        end
        pos = name + 1
        local _, equals = text:find("^%s*=%s*", pos)
        if equals then
            local quote = text:sub(equals + 1, equals + 1)
            if quote == '"' or quote == "'" then
                local closing = text:find(quote, equals + 2, true)
                if not closing then
                    return
                end
                pos = closing + 1
            else
                local _, value = text:find("^[^%s\"'=<>`]+", equals + 1)
                if not value then
                    return
                end
                pos = value + 1
            end
        end
    end
end

function HTML.BlockStart(text, interrupting)
    local tag, limit = text:match("^</?([%a][%w%-]*)()")
    if tag then
        tag = tag:lower()
        local tail = text:sub(limit)
        if rawTags[tag] and text:sub(2, 2) ~= "/" and (tail == "" or tail:match("^[%s>]")) then
            return "</" .. tag .. ">", true
        end
        if blockTags[tag] and (tail == "" or tail:match("^[%s>]") or tail:sub(1, 2) == "/>") then
            return ""
        end
    end
    local close = ClosingToken(text, 1)
    if close then
        return close
    end
    if not interrupting and text:sub(1, 1) == "<" then
        local after = HTML.InlineEnd(text, 1)
        if after and not text:sub(after):find("%S") then
            return ""
        end
    end
end
