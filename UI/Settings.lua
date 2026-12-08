local addonName, ns = ...

local Store, Widgets = ns.Store, ns.Widgets
local Settings = {}
ns.Settings = Settings

local READER_SIZE = {
    key = "readerSize", label = "Reader text size",
    options = { { "small", "Small" }, { "standard", "Default" }, { "large", "Large" } },
    tooltip = "Choose the text size when reading a note.",
}
local NOTE_SORT = {
    key = "noteSort", label = "Note sort order",
    options = { { "recent", "Last Edited" }, { "title", "Title (A–Z)" } },
    tooltip = "Choose how notes are sorted within folders and search results. Pinned notes appear first.",
}
local registered = {}

function Settings.RegisterNative(preferences, onChanged)
    local native = _G.Settings
    local category = native.RegisterVerticalLayoutCategory("Azeroth Field Notes")
    for _, definition in ipairs({ READER_SIZE, NOTE_SORT }) do
        local key = definition.key
        local setting = native.RegisterAddOnSetting(category, addonName .. "_" .. key, key,
            preferences, native.VarType.String, definition.label, Store.SETTING_DEFAULTS[key])
        registered[key] = setting
        setting:SetValueChangedCallback(function()
            onChanged(key)
        end)
        native.CreateDropdown(category, setting, function()
            local choices = native.CreateControlTextContainer()
            for _, option in ipairs(definition.options) do
                choices:Add(option[1], option[2])
            end
            return choices:GetData()
        end, definition.tooltip)
    end
    native.RegisterAddOnCategory(category)
end

local function AddChoices(parent, label, definition, width)
    local setting = registered[definition.key]
    local buttons = {}
    local function Refresh()
        local value = setting:GetValue()
        for key, button in pairs(buttons) do
            button.selection:SetShown(key == value)
        end
        return value
    end
    local first, previous
    for _, option in ipairs(definition.options) do
        local value = option[1]
        local button = Widgets.Button(parent, option[2], width, function()
            if value ~= setting:GetValue() then
                setting:SetValue(value)
            end
        end)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else
            button:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -7)
            first = button
        end
        button.selection = Widgets.Swatch(button, "OVERLAY", 1, 0.81, 0.34, 0.95)
        button.selection:SetPoint("BOTTOMLEFT", 10, 2)
        button.selection:SetPoint("BOTTOMRIGHT", -10, 2)
        button.selection:SetHeight(2)
        buttons[value], previous = button, button
    end
    return first, Refresh
end

function Settings.New(parent, onBack)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    page:Hide()

    local back = Widgets.Button(page, "Back to Notes", 108, onBack)
    back:SetPoint("TOPLEFT", 15, -30)

    local form = CreateFrame("Frame", nil, page)
    form:SetPoint("TOP", parent.Inset, "TOP", 0, -20)
    form:SetSize(440, 198)

    local title = Widgets.Label(form, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT")
    title:SetText("Settings")

    local textSize = Widgets.Label(form, "GameFontHighlight")
    textSize:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
    textSize:SetText(READER_SIZE.label)

    local example = CreateFrame("Frame", nil, form)
    example:SetSize(form:GetWidth(), 44)
    Widgets.Swatch(example, "BACKGROUND", 0.18, 0.14, 0.09, 0.65):SetAllPoints()
    local sample = Widgets.Label(example)
    sample:SetPoint("LEFT", 12, 0)
    sample:SetPoint("RIGHT", -12, 0)
    sample:SetJustifyV("MIDDLE")
    sample:SetTextColor(0.91, 0.87, 0.78)
    sample:SetText("The road to Goldshire winds through Elwynn Forest.")
    local font = GameFontHighlight:GetFont()

    local sizes, RefreshReaderSize = AddChoices(form, textSize, READER_SIZE, 74)
    example:SetPoint("TOPLEFT", sizes, "BOTTOMLEFT", 0, -9)

    local divider = Widgets.Swatch(form, "BORDER", 0.45, 0.33, 0.21, 0.65)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", example, "BOTTOMLEFT", 0, -13)
    divider:SetPoint("TOPRIGHT", example, "BOTTOMRIGHT", 0, -13)

    local sort = Widgets.Label(form, "GameFontHighlight")
    sort:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -12)
    sort:SetText(NOTE_SORT.label)
    local _, RefreshNoteSort = AddChoices(form, sort, NOTE_SORT, 102)

    function page:Refresh()
        local size = RefreshReaderSize()
        sample:SetFont(font, Store.READER_TEXT_SIZES[size])
        RefreshNoteSort()
    end
    page:Refresh()
    return page
end
