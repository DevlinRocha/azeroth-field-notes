local _, ns = ...

local Inline, Store, Widgets = ns.Inline, ns.Store, ns.Widgets
local ItemLinks = {}
ns.ItemLinks = ItemLinks

local EDITOR_COLOR = "|cff87ccff"
local EDITOR_LINK = EDITOR_COLOR .. "|H(item:[%w:%-]+)|h%[([^\r\n]-)%]|h|r"

function ItemLinks.IsTarget(url)
    -- Crafted item links can include a Player-... GUID after the numeric item ID.
    return url and (url:match("^item:[1-9]%d*$") or url:match("^item:[1-9]%d*:[%w:%-]*$")) ~= nil
end

function ItemLinks.Parts(link)
    if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then
        return
    end
    local url, label = link:match("|H([^|\r\n]+)|h([^\r\n]-)|h")
    if ItemLinks.IsTarget(url) then
        label = label:gsub("|A[^|]*|a", ""):gsub("|T[^|]*|t", "")
        local name = label:match("^%s*%[(.+)%]%s*$")
        if name then
            return url, (name:gsub("||", "|"))
        end
    end
end

function ItemLinks.Lookup(name)
    name = Inline.Trim(name)
    local itemName, link = C_Item.GetItemInfo(name)
    if itemName and not (issecretvalue and issecretvalue(itemName))
        and ns.Unicode.Fold(itemName) == ns.Unicode.Fold(name) then
        local url, label = ItemLinks.Parts(link)
        return url, label, link
    end
end

local function MarkdownLink(url, name)
    return ("[%s](%s)"):format(name:gsub("([\\%[%]*_`~&<|])", "\\%1"), url)
end

function ItemLinks.Hyperlink(url, name)
    return ("|H%s|h[%s]|h"):format(url, Widgets.Literal(name))
end

function ItemLinks.EditorLink(url, name)
    return EDITOR_COLOR .. ItemLinks.Hyperlink(url, name) .. "|r"
end

function ItemLinks.ToEditor(body)
    if not body:find("](item:", 1, true) then
        return Store.EncodeEditorText(body)
    end
    return Inline.RewriteItemLinks(body, function(label, url, source)
        local name = Inline.Unescape(label)
        -- Only compact links that can round-trip to the exact original Markdown.
        if ItemLinks.IsTarget(url) and name ~= "" and not name:find("[%c]") and source == MarkdownLink(url, name) then
            return ItemLinks.EditorLink(url, name)
        end
    end, Store.EncodeEditorText)
end

function ItemLinks.ToMarkdown(text)
    if not text:find(EDITOR_COLOR, 1, true) then
        return Store.DecodeEditorText(text)
    end
    local out, pos = {}, 1
    while true do
        local start, finish, url, label = text:find(EDITOR_LINK, pos)
        if not start then
            break
        end
        if ItemLinks.IsTarget(url) and label ~= "" then
            out[#out + 1] = Store.DecodeEditorText(text:sub(pos, start - 1))
            out[#out + 1] = MarkdownLink(url, (label:gsub("||", "|")))
        else
            out[#out + 1] = Store.DecodeEditorText(text:sub(pos, finish))
        end
        pos = finish + 1
    end
    out[#out + 1] = Store.DecodeEditorText(text:sub(pos))
    return table.concat(out)
end
