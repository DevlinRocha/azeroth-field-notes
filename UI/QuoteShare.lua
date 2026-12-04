local _, ns = ...

local Inline, ItemLinks, Widgets = ns.Inline, ns.ItemLinks, ns.Widgets
local QuoteShare = { buttonSize = 23 }
ns.QuoteShare = QuoteShare

local function AddText(message, text)
    text = text:gsub("[%c]+", " ")
    message[#message + 1] = Widgets.Literal(text)
    message.visible = message.visible + #text
end

local function AddItem(message, url, name, link)
    local id = url:match("^item:(%d+)")
    if not link then
        link = select(2, C_Item.GetItemInfo(url))
    end
    local target, itemName = ItemLinks.Parts(link)
    if not target or id ~= target:match("^item:(%d+)") then
        local itemID = tonumber(id)
        if itemID and itemID <= 0x7FFFFFFF and C_Item.DoesItemExistByID(itemID) then
            C_Item.RequestLoadItemDataByID(itemID)
        end
        message.missing = message.missing or name
        return
    end

    -- Use Blizzard's chat color and label with the original item variant from the note.
    if url ~= target and not url:match("^item:%d+$") then
        link = link:gsub("|H[^|]+|h", "|H" .. url .. "|h", 1)
    end
    local visible = #itemName + 2
    message[#message + 1] = link
    message.visible = message.visible + visible
    message.invisible = message.invisible + #link - visible
end

local function AddInline(message, runs)
    for _, node in ipairs(runs) do
        if node.kind == "itemName" then
            local url, name, link = ItemLinks.Lookup(node.name)
            if url then
                AddItem(message, url, name, link)
            else
                AddText(message, node.text)
            end
        elseif node.kind == "link" and ItemLinks.IsTarget(node.url) then
            AddItem(message, node.url, Inline.Plain(node.children))
        elseif node.children then
            AddInline(message, node.children)
            if node.kind == "link" and node.url ~= "" and node.url ~= Inline.Plain(node.children) then
                AddText(message, " (" .. node.url .. ")")
            end
        elseif node.kind == "break" or node.kind == "softbreak" then
            AddText(message, " ")
        else
            AddText(message, Inline.Text(node))
        end
    end
end

local function AddRow(message, row)
    for index, cell in ipairs(row) do
        if index > 1 then
            AddText(message, " / ")
        end
        AddInline(message, cell)
    end
end

local function AddBlocks(message, blocks)
    for index, node in ipairs(blocks) do
        if index > 1 then
            AddText(message, " ")
        end
        if node.runs then
            AddInline(message, node.runs)
        elseif node.kind == "table" then
            AddRow(message, node.header)
            for _, row in ipairs(node.rows) do
                AddText(message, " / ")
                AddRow(message, row)
            end
        elseif node.children then
            if node.taskOffset then
                AddText(message, node.checked and "[x] " or "[ ] ")
            end
            AddBlocks(message, node.children)
        elseif node.lines then
            AddText(message, table.concat(node.lines, " "))
        end
    end
end

local function OpenChat(quote, channel)
    local message = { visible = 0, invisible = 0 }
    AddBlocks(message, quote.children)
    local raw = table.concat(message)
    local text = Inline.Trim(raw)
    local visible = message.visible - (#raw - #text) + #channel + 1
    if text:sub(1, 1) == "/" then
        -- Chat parses slash commands again after consuming the channel prefix.
        text = "> " .. text
        visible = visible + 2
    end
    local draft = channel .. " " .. text
    local chat = DEFAULT_CHAT_FRAME.editBox
    local maxVisible, maxBytes = chat:GetVisibleTextByteLimit(), chat:GetMaxBytes()
    local reason
    if message.missing then
        reason = ("Item data is unavailable for %s. Try sharing again."):format(Widgets.Literal(message.missing))
    elseif text == "" then
        reason = "This quote is empty."
    elseif (maxVisible > 0 and visible > maxVisible) or (maxBytes > 0 and #draft > maxBytes)
        or message.invisible > 1023 then
        reason = "Shorten the quote so it fits in one chat message."
    end
    if reason then
        UIErrorsFrame:AddMessage(reason, 1, 0.2, 0.2)
    else
        ChatFrameUtil.OpenChat(draft, DEFAULT_CHAT_FRAME)
    end
end

function QuoteShare.Button(parent, getQuote)
    local button = CreateFrame("DropdownButton", nil, parent)
    button:SetSize(QuoteShare.buttonSize, QuoteShare.buttonSize)
    button:SetFrameLevel(parent:GetFrameLevel() + 3)
    button:SetNormalAtlas("common-button-tertiary-square-normal")
    button:SetPushedAtlas("common-button-tertiary-square-pressed")
    local icon = button:CreateTexture(nil, "OVERLAY")
    icon:SetAtlas("common-icon-chatlink", true)
    icon:SetPoint("CENTER")
    button:Hide()
    button:HookScript("OnEnter", function(self)
        self:SetNormalAtlas("common-button-tertiary-square-hover")
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("Click here to share this quote in chat.", nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    local function ClearHover(self)
        self:SetNormalAtlas("common-button-tertiary-square-normal")
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end
    button:HookScript("OnLeave", ClearHover)
    button:HookScript("OnHide", function(self)
        if self:IsMenuOpen() then
            self:CloseMenu()
        end
        ClearHover(self)
    end)
    button:SetupMenu(function(_, root)
        local quote = getQuote()
        if not quote then
            return
        end
        root:SetTag("MENU_AZEROTH_FIELD_NOTES_SHARE_QUOTE")
        root:CreateTitle("Share Quote")
        local function AddChannel(label, command, enabled)
            local entry = root:CreateButton(label, function() OpenChat(quote, command) end)
            entry:SetEnabled(enabled)
        end
        AddChannel(GUILD, SLASH_GUILD1, IsInGuild())
        AddChannel(PARTY, SLASH_PARTY1, GetNumSubgroupMembers() > 0)
        AddChannel(RAID, SLASH_RAID1, IsInRaid())
        local channels = { GetChannelList() }
        for index = 1, #channels, 3 do
            local command = ChatFrameUtil.GetSlashCommandForChannelOpenChat(channels[index])
            AddChannel(ChatFrameUtil.ResolveChannelName(channels[index + 1]), command, not channels[index + 2])
        end
    end)
    return button
end
