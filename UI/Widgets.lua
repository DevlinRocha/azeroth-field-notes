local _, ns = ...

local Widgets = {}
ns.Widgets = Widgets

function Widgets.Literal(text)
    return (text:gsub("|", "||"))
end

function Widgets.Label(parent, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    return label
end

function Widgets.Swatch(parent, layer, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(r, g, b, a)
    return texture
end

function Widgets.Button(parent, label, width, action)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 23)
    button:SetText(label)
    button:SetScript("OnClick", action)
    return button
end

function Widgets.Scroll(parent, name, childType)
    local scroll = CreateFrame("ScrollFrame", "AzerothFieldNotes" .. name, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame(childType or "Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    scroll:HookScript("OnSizeChanged", function(self, width)
        child:SetWidth(math.max(1, width))
    end)
    return scroll, child
end

function Widgets.SizeScroll(scroll, child, height)
    child:SetHeight(math.max(1, height))
    scroll:UpdateScrollChildRect()
    local limit = scroll:GetVerticalScrollRange()
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), limit))
end

local function MakeDialog(parent)
    local frame = CreateFrame("Frame", nil, parent, "ButtonFrameTemplate")
    frame:Hide()
    frame:SetSize(390, 126)
    frame:SetPoint("CENTER", parent, "CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    ButtonFrameTemplate_HidePortrait(frame)
    ButtonFrameTemplate_HideButtonBar(frame)
    frame.Inset:Hide()
    frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)

    local prompt = Widgets.Label(frame, "GameFontHighlight")
    prompt:SetPoint("TOPLEFT", 18, -37)
    prompt:SetPoint("TOPRIGHT", -18, -37)
    frame.prompt = prompt

    local edit = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    edit:SetAutoFocus(false)
    edit:SetHeight(24)
    edit:SetPoint("TOPLEFT", prompt, "BOTTOMLEFT", 6, -7)
    edit:SetPoint("TOPRIGHT", prompt, "BOTTOMRIGHT", 0, -7)
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    edit:SetScript("OnEnterPressed", function() frame:Hide() end)
    frame.edit = edit

    local cancel = Widgets.Button(frame, CLOSE, 84, function() frame:Hide() end)
    cancel:SetPoint("BOTTOMRIGHT", -13, 12)
    frame.cancel = cancel
    local accept = Widgets.Button(frame, DELETE, 84, function()
        local action = frame.action
        frame:Hide()
        if action then
            action()
        end
    end)
    accept:SetPoint("RIGHT", cancel, "LEFT", -5, 0)
    frame.accept = accept

    frame:SetScript("OnHide", function()
        frame.edit:ClearFocus()
        frame.action = nil
    end)
    return frame
end

function Widgets.Dialog(parent, title, prompt, url, action)
    parent.noteDialog = parent.noteDialog or MakeDialog(parent)
    local frame = parent.noteDialog
    frame:SetTitle(title)
    frame.prompt:SetText(prompt)
    frame.edit:SetShown(url ~= nil)
    frame.accept:SetShown(action ~= nil)
    frame.cancel:SetText(action and CANCEL or CLOSE)
    frame.action = action
    frame:Show()
    if url then
        frame.edit:SetText(url)
        frame.edit:SetFocus()
        frame.edit:HighlightText()
    end
end
