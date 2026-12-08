local addonName, ns = ...

local Store, Widgets, Shortcut = ns.Store, ns.Widgets, ns.Shortcut
local Settings = {}
ns.Settings = Settings

local registered = {}

function Settings.RegisterNative(preferences, onChanged)
    local native = _G.Settings
    local category = native.RegisterVerticalLayoutCategory("Azeroth Field Notes")
    for _, definition in ipairs(Store.PREFERENCES) do
        local key = definition.key
        local valueType = definition.options and native.VarType.String or native.VarType.Boolean
        local setting = native.RegisterAddOnSetting(category, addonName .. "_" .. key, key,
            preferences, valueType, definition.label, definition.default)
        registered[key] = setting
        setting:SetValueChangedCallback(function()
            onChanged(key)
        end)
        if definition.options then
            native.CreateDropdown(category, setting, function()
                local choices = native.CreateControlTextContainer()
                for _, option in ipairs(definition.options) do
                    choices:Add(option.value, option.label)
                end
                return choices:GetData()
            end, definition.tooltip)
        else
            native.CreateCheckbox(category, setting, definition.tooltip)
        end
    end
    native.RegisterAddOnCategory(category)
    return category
end

function Settings.RegisterShortcut(category)
    for index = 1, GetNumBindings() do
        if GetBinding(index) == Shortcut.action then
            local initializer = CreateKeybindingEntryInitializer(index, false)
            initializer:AddSearchTags(GetBindingName(Shortcut.action))
            _G.Settings.RegisterInitializer(category, initializer)
            return
        end
    end
end

local function AddChoices(parent, label, definition)
    local setting = registered[definition.key]
    local buttons = {}
    local function Refresh()
        local value = setting:GetValue()
        for key, button in pairs(buttons) do
            button.selection:SetShown(key == value)
        end
        return value
    end
    local previous
    for _, option in ipairs(definition.options) do
        local value = option.value
        local button = Widgets.Button(parent, option.label, 102, function()
            if value ~= setting:GetValue() then
                setting:SetValue(value)
            end
        end)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else
            button:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -7)
        end
        button.selection = Widgets.Swatch(button, "OVERLAY", 1, 0.81, 0.34, 0.95)
        button.selection:SetPoint("BOTTOMLEFT", 10, 2)
        button.selection:SetPoint("BOTTOMRIGHT", -10, 2)
        button.selection:SetHeight(2)
        buttons[value], previous = button, button
    end
    return Refresh
end

local function AddCheckbox(parent, label, definition, offset)
    local setting = registered[definition.key]
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", 0, -offset)
    check:SetScript("OnClick", function(self)
        setting:SetValue(self:GetChecked())
    end)
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
    return function()
        check:SetChecked(setting:GetValue())
    end
end

local function AddReaderSample(parent, offset)
    local example = CreateFrame("Frame", nil, parent)
    example:SetSize(parent:GetWidth(), 44)
    example:SetPoint("TOPLEFT", 0, -offset)
    Widgets.Swatch(example, "BACKGROUND", 0.18, 0.14, 0.09, 0.65):SetAllPoints()
    local sample = Widgets.Label(example)
    sample:SetPoint("LEFT", 12, 0)
    sample:SetPoint("RIGHT", -12, 0)
    sample:SetJustifyV("MIDDLE")
    sample:SetTextColor(0.91, 0.87, 0.78)
    sample:SetText("The road to Goldshire winds through Elwynn Forest.")
    local font = GameFontHighlight:GetFont()
    return function(value)
        sample:SetFont(font, Store.ReaderTextSize(value))
    end
end

local function AddShortcut(parent, offset)
    local row = CreateFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", 0, -offset)
    row:SetSize(parent:GetWidth(), 46)

    local label = Widgets.Label(row)
    label:SetPoint("TOPLEFT")
    label:SetText(GetBindingName(Shortcut.action))

    local buttons, listening = {}
    local function Refresh()
        local keys = { Shortcut.GetKeys() }
        for slot, button in ipairs(buttons) do
            local key = keys[slot]
            button:SetText(listening == slot and "Press a key…" or (key and GetBindingText(key) or "Unbound"))
        end
    end
    local function StopListening()
        listening = nil
        row:EnableKeyboard(false)
        Refresh()
    end
    local function ChangeKey(slot, key)
        StopListening()
        local ok, message = Shortcut.SetKey(slot, key)
        if not ok then
            UIErrorsFrame:AddMessage(message, 1, 0.2, 0.2)
        end
        Refresh()
    end

    for index = 1, 2 do
        local slot = index
        local button = Widgets.Button(row, "", 142, function(_, mouseButton)
            if mouseButton == "RightButton" then
                ChangeKey(slot)
            elseif InCombatLockdown() then
                UIErrorsFrame:AddMessage("Shortcuts can be changed out of combat.", 1, 0.2, 0.2)
            else
                listening = slot
                row:EnableKeyboard(true)
                Refresh()
            end
        end)
        button:SetPoint("TOPLEFT", 148 * (slot - 1), -21)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Click to change. Right-click to clear.")
            GameTooltip:Show()
        end)
        local function HideTooltip(self)
            if GameTooltip:IsOwned(self) then
                GameTooltip:Hide()
            end
        end
        button:SetScript("OnLeave", HideTooltip)
        button:SetScript("OnHide", HideTooltip)
        buttons[slot] = button
    end
    row:SetScript("OnKeyDown", function(_, input)
        if not listening then
            return
        end
        if input == "ESCAPE" then
            StopListening()
            return
        end
        local key = GetConvertedKeyOrButton(input)
        if not IsKeyPressIgnoredForBinding(key) then
            ChangeKey(listening, CreateKeyChordStringUsingMetaKeyState(key))
        end
    end)
    row:RegisterEvent("UPDATE_BINDINGS")
    row:RegisterEvent("PLAYER_REGEN_DISABLED")
    row:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            StopListening()
        else
            Refresh()
        end
    end)
    row:SetScript("OnShow", function()
        EventRegistry:RegisterCallback("Settings.UpdateKeybinds", Refresh, row)
        Refresh()
    end)
    row:SetScript("OnHide", function()
        EventRegistry:UnregisterCallback("Settings.UpdateKeybinds", row)
        StopListening()
    end)
    Refresh()
end

function Settings.New(parent, onBack)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    page:Hide()

    local back = Widgets.Button(page, "Back to Notes", 108, onBack)
    back:SetPoint("TOPLEFT", 15, -30)

    local scroll, canvas = Widgets.Scroll(page, "SettingsScroll")
    scroll:SetPoint("TOPLEFT", parent.Inset, "TOPLEFT", 5, -5)
    scroll:SetPoint("BOTTOMRIGHT", parent.Inset, "BOTTOMRIGHT", -25, 5)
    scroll.scrollBarHideable = true

    local form = CreateFrame("Frame", nil, canvas)
    form:SetPoint("TOP", 0, -15)
    form:SetWidth(440)

    local title = Widgets.Label(form, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT")
    title:SetText("Settings")

    local offset = 33
    local refreshers = {}
    for _, definition in ipairs(Store.PREFERENCES) do
        local label = Widgets.Label(form)
        label:SetText(definition.label)
        if definition.options then
            label:SetPoint("TOPLEFT", 0, -offset)
            local RefreshChoices = AddChoices(form, label, definition)
            refreshers[definition.key] = RefreshChoices
            offset = offset + 47
            if definition.key == "readerSize" then
                local RefreshSample = AddReaderSample(form, offset + 4)
                refreshers.readerSize = function()
                    RefreshSample(RefreshChoices())
                end
                offset = offset + 50
            end
        else
            refreshers[definition.key] = AddCheckbox(form, label, definition, offset)
            offset = offset + 26
        end
        local divider = Widgets.Swatch(form, "BORDER", 0.45, 0.33, 0.21, 0.65)
        divider:SetSize(form:GetWidth(), 1)
        divider:SetPoint("TOPLEFT", 0, -offset - 5)
        offset = offset + 17
    end
    AddShortcut(form, offset)
    form:SetHeight(offset + 46)
    Widgets.SizeScroll(scroll, canvas, form:GetHeight() + 30)

    function page:Refresh(key)
        if key then
            refreshers[key]()
        else
            for _, refresh in pairs(refreshers) do
                refresh()
            end
        end
    end
    page:Refresh()
    return page
end
