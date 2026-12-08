local _, ns = ...

local Store, Widgets = ns.Store, ns.Widgets
local Settings = {}
ns.Settings = Settings

local function Choices(parent, label, options, selected, onChange)
    local buttons = {}
    local function Select(value)
        selected = value
        for key, button in pairs(buttons) do
            button.selection:SetShown(key == value)
        end
    end
    local first, previous
    for _, option in ipairs(options) do
        local value = option[1]
        local button = Widgets.Button(parent, option[2], option[3], function()
            if value ~= selected then
                Select(value)
                onChange(value)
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
    Select(selected)
    return first
end

function Settings.New(parent, preferences, onBack, onReaderSize, onNoteSort)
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
    textSize:SetText("Reader text size")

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
    sample:SetFont(font, Store.READER_TEXT_SIZES[preferences.readerSize])

    local sizes = Choices(form, textSize, {
        { "small", "Small", 74 }, { "standard", "Default", 74 }, { "large", "Large", 74 },
    }, preferences.readerSize, function(value)
        local size = Store.READER_TEXT_SIZES[value]
        preferences.readerSize = value
        sample:SetFont(font, size)
        onReaderSize(size)
    end)
    example:SetPoint("TOPLEFT", sizes, "BOTTOMLEFT", 0, -9)

    local divider = Widgets.Swatch(form, "BORDER", 0.45, 0.33, 0.21, 0.65)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", example, "BOTTOMLEFT", 0, -13)
    divider:SetPoint("TOPRIGHT", example, "BOTTOMRIGHT", 0, -13)

    local sort = Widgets.Label(form, "GameFontHighlight")
    sort:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -12)
    sort:SetText("Note sort order")
    Choices(form, sort, {
        { "recent", "Last Edited", 102 }, { "title", "Title (A–Z)", 102 },
    }, preferences.noteSort, function(value)
        preferences.noteSort = value
        onNoteSort()
    end)
    return page
end
