local _, ns = ...

local Widgets, ItemLinks = ns.Widgets, ns.ItemLinks
local Notebook = {}
Notebook.__index = Notebook
ns.Notebook = Notebook

local NAME = "AzerothFieldNotesFrame"
local SIDEBAR = 238
local ROW_HEIGHT = 54

local function SetNoteDate(label, note)
    if not note then
        label:SetText("")
    elseif note.deleted then
        label:SetText("Deleted " .. date("%b %d, %Y", note.deleted))
    else
        label:SetText("Edited " .. date("%b %d, %Y  %H:%M", note.updated))
    end
end

local function Row(parent, onSelect)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.selected = Widgets.Swatch(row, "BACKGROUND", 0.51, 0.33, 0.10, 0.36)
    row.selected:SetAllPoints()
    row.edge = Widgets.Swatch(row, "ARTWORK", 0.91, 0.68, 0.27, 0.92)
    row.edge:SetWidth(2)
    row.edge:SetPoint("TOPLEFT", 0, -1)
    row.edge:SetPoint("BOTTOMLEFT", 0, 1)
    local line = Widgets.Swatch(row, "BORDER", 0.37, 0.29, 0.17, 0.6)
    line:SetPoint("BOTTOMLEFT", 8, 0)
    line:SetPoint("BOTTOMRIGHT", -5, 0)
    line:SetHeight(1)

    row.title = Widgets.Label(row, "GameFontNormal")
    row.title:SetPoint("TOPLEFT", 9, -8)
    row.title:SetPoint("TOPRIGHT", -8, -8)
    row.title:SetMaxLines(1)
    row.title:SetWordWrap(false)

    row.excerpt = Widgets.Label(row, "GameFontHighlightSmall")
    row.excerpt:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.excerpt:SetPoint("TOPRIGHT", row.title, "BOTTOMRIGHT", 0, -3)
    row.excerpt:SetMaxLines(1)
    row.excerpt:SetWordWrap(false)
    row.excerpt:SetTextColor(0.76, 0.70, 0.59)

    row.detail = Widgets.Label(row, "GameFontDisableSmall")
    row.detail:SetPoint("BOTTOMLEFT", 9, 5)
    row:SetScript("OnClick", function(self) onSelect(self.note) end)
    return row
end

function Notebook:DrawRows()
    if not self.list:IsVisible() then
        return
    end
    local first = math.floor(self.list:GetVerticalScroll() / ROW_HEIGHT) + 1
    local slots = math.ceil(self.list:GetHeight() / ROW_HEIGHT) + 1
    for slot = 1, slots do
        local index = first + slot - 1
        local note = self.notes[index]
        local row = self.rows[slot]
        if note then
            if not row then
                row = Row(self.listChild, function(selected) self:SelectFromList(selected) end)
                self.rows[slot] = row
            end
            local title, excerpt = self.store:Summary(note)
            local time = date("%b %d, %Y", note.deleted or note.updated)
            row.note = note
            row:ClearAllPoints()
            local y = -(index - 1) * ROW_HEIGHT
            row:SetPoint("TOPLEFT", self.listChild, "TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", self.listChild, "TOPRIGHT", 0, y)
            row.title:SetText(Widgets.Literal(title))
            row.excerpt:SetText(Widgets.Literal(excerpt or ""))
            row.detail:SetText(note.pinned and not note.deleted and ("Pinned  •  " .. time) or time)
            row.selected:SetShown(note == self.note)
            row.edge:SetShown(note == self.note)
            row:Show()
        elseif row then
            row:Hide()
        end
    end
    for slot = slots + 1, #self.rows do
        self.rows[slot]:Hide()
    end
end

function Notebook:RefreshList(resetScroll, selectMatch)
    local query = ns.Store.DecodeEditorText(self.search:GetText() or "")
    self.notes = self.store:List(self.inTrash, query)
    Widgets.SizeScroll(self.list, self.listChild, #self.notes * ROW_HEIGHT)
    if resetScroll then
        self.list:SetVerticalScroll(0)
    end
    if selectMatch then
        local found = false
        for _, note in ipairs(self.notes) do
            if note == self.note then
                found = true
                break
            end
        end
        if not found then
            self:Select(self.notes[1])
        end
    end
    self.count:SetText(("%d %s"):format(#self.notes, #self.notes == 1 and "note" or "notes"))
    self:DrawRows()
end

function Notebook:FindEmptyMessage()
    if #self.notes == 0 and self.search:GetText():find("%S") then
        return "No matching notes."
    elseif self.inTrash then
        return "No recently deleted notes."
    end
    return "Create a new note to get started."
end

function Notebook:SyncDetail(focus)
    local note = self.note
    local editable = note ~= nil and not note.deleted
    local writing = editable and self.writing
    local hasBody = note ~= nil and note.body:find("%S") ~= nil
    self.editScroll:SetShown(writing == true)
    self.preview.scroll:SetShown(not writing and hasBody)
    self.empty:SetShown(not writing and not hasBody)
    if not writing and not hasBody then
        self.empty:SetText(note and "This note is empty." or self:FindEmptyMessage())
    end
    self.mode:SetShown(editable)
    self.pin:SetShown(editable)
    self.trash:SetShown(editable)
    self.restore:SetShown(note ~= nil and note.deleted ~= nil)
    self.remove:SetShown(note ~= nil and note.deleted ~= nil)
    self.mode:SetText(writing and "View" or "Edit")
    self.pin:SetText(note and note.pinned and "Unpin" or "Pin")
    SetNoteDate(self.modified, note)

    if writing then
        self.preview:SetBody(nil)
        self.loading = true
        local text = ItemLinks.ToEditor(note.body)
        self.edit:SetText(text)
        self.edit:SetCursorPosition(#text)
        self.loading = false
        if focus then
            self.edit:SetFocus()
        end
    else
        self.edit:ClearFocus()
        local body = hasBody and note.body or nil
        local document = body and body ~= self.preview.bodySource and self.tracking:Read(note)
        self.preview:SetBody(body, editable, document)
    end
end

function Notebook:Select(note, writing, focus)
    if self.note ~= note then
        self.preview:SetBody(nil)
    end
    self.note = note
    self.writing = writing and note ~= nil and not note.deleted or false
    if note and not note.deleted then
        self.store.data.lastNote = note.id
    end
    self:SyncDetail(focus)
    self:DrawRows()
end

function Notebook:SelectFromList(note)
    if note and note ~= self.note then
        self:Select(note)
        self:RefreshList()
    end
end

function Notebook:OpenChecklist(noteID, checklistID)
    local note = self.store:Get(noteID)
    if not note or note.deleted then
        return
    end
    self:SetScope(false)
    self.search:SetText("")
    self.search:ClearFocus()
    self:Select(note)
    self:RefreshList()
    self.frame:Show()
    self.preview:JumpToChecklist(checklistID)
end

function Notebook:SetScope(inTrash)
    if self.inTrash == inTrash then
        return
    end
    self.inTrash = inTrash
    self.allTab:SetEnabled(inTrash)
    self.deletedTab:SetEnabled(not inTrash)
    self.search:SetText("")
    self.search:ClearFocus()
    self:RefreshList(true)
    local active = not inTrash and self.store:Get(self.store.data.lastNote)
    self:Select(active and not active.deleted and active or self.notes[1])
end

function Notebook:NewNote()
    self:SetScope(false)
    self.search:SetText("")
    self.search:ClearFocus()
    self:Select(self.store:Create(), true, true)
    self:RefreshList(true)
end

function Notebook:ChangeMode()
    if self.note and not self.note.deleted then
        self:Select(self.note, not self.writing, not self.writing)
        self:RefreshList()
    end
end

function Notebook:SaveTask(previous, body)
    local note = self.note
    if not note or note.deleted or self.writing or note.body ~= previous then
        return false
    end
    self.store:Write(note, body)
    SetNoteDate(self.modified, note)
    self:RefreshList()
    return true
end

function Notebook:TrackedTaskChanged(note)
    if self.note == note then
        if self.writing then
            local cursor = self.edit:GetCursorPosition()
            local scroll = self.editScroll:GetVerticalScroll()
            self.loading = true
            self.edit:SetText(ItemLinks.ToEditor(note.body))
            self.edit:SetCursorPosition(cursor)
            self.loading = false
            self.editScroll:SetVerticalScroll(math.min(scroll, self.editScroll:GetVerticalScrollRange()))
        else
            self.preview:SetBody(note.body, true, self.tracking:Read(note), true)
        end
        SetNoteDate(self.modified, note)
    end
    if self.frame:IsShown() then
        self:RefreshList()
    end
end

function Notebook:ChangePin()
    self.store:Pin(self.note)
    self.pin:SetText(self.note.pinned and "Unpin" or "Pin")
    self:RefreshList()
end

function Notebook:ChangeTrash(action)
    local note = self.note
    action(self.store, note)
    self:RefreshList()
    self:Select(self.notes[1])
end

function Notebook:ConfirmDelete()
    local note = self.note
    Widgets.Dialog(self.frame, "Delete Note", "Permanently delete this note?", nil, function()
        self.store:Remove(note)
        self:RefreshList(false, true)
    end)
end

function Notebook:StoreGeometry()
    local frame = self.frame
    local x, y = frame:GetCenter()
    local cx, cy = UIParent:GetCenter()
    if x and y and cx and cy then
        self.store.data.window = { x = x - cx, y = y - cy, width = frame:GetWidth(), height = frame:GetHeight() }
    end
end

local function ArrangeScroll(scroll, parent, inset)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -5)
    scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -25, 5)
    scroll.scrollBarHideable = true
end

local function SetupEditor(self, parent)
    local scroll, edit = Widgets.Scroll(parent, "EditorScroll", "EditBox")
    ArrangeScroll(scroll, parent, 6)
    scroll:Hide()
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetTextInsets(9, 5, 6, 6)
    edit:SetAltArrowKeyMode(false)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            edit:SetFocus()
        end
    end)
    local hint = Widgets.Label(edit, "GameFontDisable")
    hint:SetPoint("TOPLEFT", 9, -6)
    hint:SetText("Write in Markdown. Shift-click an item to link it.")
    edit:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    edit:SetScript("OnTabPressed", function(box)
        local text = box:GetText() or ""
        local edited, cursor = ns.Markdown.ChangeListIndent(text, box:GetCursorPosition(), IsShiftKeyDown())
        if not edited then
            box:Insert("    ")
        elseif edited ~= text then
            box:SetText(edited)
            box:SetCursorPosition(cursor)
        end
    end)
    edit:SetScript("OnCursorChanged", function(_, _, y, _, height)
        local offset, window = scroll:GetVerticalScroll(), scroll:GetHeight()
        local top = math.max(0, -y)
        local desired = math.min(top, math.max(offset, top + height + 8 - window))
        scroll:UpdateScrollChildRect()
        scroll:SetVerticalScroll(math.min(desired, scroll:GetVerticalScrollRange()))
    end)
    local function UpdateText(box)
        local body = box:GetText() or ""
        hint:SetShown(body == "")
        scroll:UpdateScrollChildRect()
        if self.note and self.writing and not self.loading then
            self.store:Write(self.note, ItemLinks.ToMarkdown(body))
            SetNoteDate(self.modified, self.note)
        end
    end
    edit:SetScript("OnTextChanged", UpdateText)
    edit:SetScript("OnEnterPressed", function(box)
        local text = box:GetText() or ""
        local cursor = box:GetCursorPosition()
        local prefix, clearFrom = ns.Markdown.ContinueList(text, cursor, IsShiftKeyDown())
        if not prefix then
            box:Insert("\n")
            return
        end

        -- Insert the newline through the edit box so Enter still replaces highlighted text.
        self.loading = true
        box:Insert("\n")
        local after = box:GetCursorPosition()
        if after == cursor + 1 and #box:GetText() == #text + 1 then
            if clearFrom then
                box:HighlightText(clearFrom, after)
            end
            box:Insert(prefix)
        end
        self.loading = false
        UpdateText(box)
    end)
    self.editScroll, self.edit = scroll, edit
    hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
        if not self.writing or not self.note or self.note.deleted or not edit:IsVisible() or not edit:HasFocus()
            or not IsModifiedClick("CHATLINK") or ChatFrameUtil.GetActiveWindow() then
            return
        end
        local url, name = ItemLinks.Parts(link)
        if url then
            edit:Insert(ItemLinks.EditorLink(url, name))

            -- The chat hook does not consume the click, so a bag or vendor can also open the stack split popup.
            local split = StackSplitFrame
            if split and not split:IsShown() and IsModifiedClick("SPLITSTACK") then
                local clicked = GetMouseFoci()[1]
                C_Timer.After(0, function()
                    if clicked and split:IsShown() and select(2, split:GetPoint(1)) == clicked then
                        split:Hide()
                    end
                end)
            end
        end
    end)
end

local function SetupList(self, parent)
    local sidebar = CreateFrame("Frame", nil, parent)
    sidebar:SetPoint("TOPLEFT", 2, -1)
    sidebar:SetPoint("BOTTOMLEFT", 2, 2)
    sidebar:SetWidth(SIDEBAR)

    local shading = Widgets.Swatch(sidebar, "BACKGROUND", 0.10, 0.08, 0.05, 0.53)
    shading:SetAllPoints()
    local divider = Widgets.Swatch(sidebar, "BORDER", 0.45, 0.33, 0.21, 0.83)
    divider:SetPoint("TOPRIGHT")
    divider:SetPoint("BOTTOMRIGHT")
    divider:SetWidth(1)

    self.list, self.listChild = Widgets.Scroll(sidebar, "ListScroll")
    ArrangeScroll(self.list, sidebar, 3)
    self.list:HookScript("OnVerticalScroll", function() self:DrawRows() end)
    self.list:HookScript("OnSizeChanged", function() self:DrawRows() end)
    return sidebar
end

local function SetupToolbar(self)
    local frame = self.frame
    local new = Widgets.Button(frame, "New Note", 83, function() self:NewNote() end)
    new:SetPoint("TOPLEFT", 15, -30)
    self.allTab = Widgets.Button(frame, "All Notes", 79, function() self:SetScope(false) end)
    self.allTab:SetPoint("LEFT", new, "RIGHT", 9, 0)
    self.allTab:Disable()
    self.deletedTab = Widgets.Button(frame, "Recently Deleted", 126, function() self:SetScope(true) end)
    self.deletedTab:SetPoint("LEFT", self.allTab, "RIGHT", 5, 0)

    local search = CreateFrame("EditBox", "AzerothFieldNotesSearch", frame, "SearchBoxTemplate")
    search:ClearAllPoints()
    search:SetAutoFocus(false)
    search:SetSize(208, 20)
    search:SetPoint("TOPRIGHT", -16, -31)
    search:HookScript("OnTextChanged", function()
        if self.pendingSearch then
            return
        end
        self.pendingSearch = true
        C_Timer.After(0, function()
            self.pendingSearch = false
            if frame:IsShown() then
                self:RefreshList(true, true)
            end
        end)
    end)
    self.search = search
end

local function SetupFooter(self)
    local frame = self.frame
    self.count = Widgets.Label(frame, "GameFontDisableSmall")
    self.count:SetPoint("BOTTOMLEFT", 16, 8)
    self.modified = Widgets.Label(frame, "GameFontDisableSmall")
    self.modified:SetPoint("BOTTOMLEFT", SIDEBAR + 20, 8)

    self.mode = Widgets.Button(frame, "Edit", 58, function() self:ChangeMode() end)
    self.mode:SetPoint("BOTTOMRIGHT", -22, 4)
    self.pin = Widgets.Button(frame, "Pin", 55, function() self:ChangePin() end)
    self.pin:SetPoint("RIGHT", self.mode, "LEFT", -4, 0)
    self.trash = Widgets.Button(frame, "Trash", 61, function() self:ChangeTrash(self.store.Trash) end)
    self.trash:SetPoint("RIGHT", self.pin, "LEFT", -4, 0)
    self.restore = Widgets.Button(frame, "Restore", 75, function() self:ChangeTrash(self.store.Restore) end)
    self.restore:SetPoint("BOTTOMRIGHT", -22, 4)
    self.remove = Widgets.Button(frame, "Delete…", 75, function() self:ConfirmDelete() end)
    self.remove:SetPoint("RIGHT", self.restore, "LEFT", -4, 0)
end

local function SetupWindow(self)
    local frame = self.frame
    local saved = self.store.data.window
    saved = type(saved) == "table" and saved or {}
    frame:Hide()
    frame:SetTitle("Azeroth Field Notes")
    ButtonFrameTemplate_HidePortrait(frame)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    local maxWidth, maxHeight = math.max(550, UIParent:GetWidth() - 20), math.max(330, UIParent:GetHeight() - 20)
    local minWidth, minHeight = math.min(660, maxWidth), math.min(380, maxHeight)
    frame:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
    frame:SetSize(math.max(minWidth, math.min(maxWidth, tonumber(saved.width) or 746)),
        math.max(minHeight, math.min(maxHeight, tonumber(saved.height) or 510)))
    frame:SetPoint("CENTER", UIParent, "CENTER", tonumber(saved.x) or 0, tonumber(saved.y) or 0)
    frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)

    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 4, 0)
    drag:SetPoint("TOPRIGHT", -25, 0)
    drag:SetHeight(25)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        self:StoreGeometry()
    end)

    local handle = CreateFrame("Button", nil, frame)
    handle:SetSize(17, 17)
    handle:SetPoint("BOTTOMRIGHT", -3, 3)
    handle:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    handle:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    handle:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    handle:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            frame:StartSizing("BOTTOMRIGHT")
        end
    end)
    handle:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        self:StoreGeometry()
    end)
    frame:SetScript("OnHide", function()
        frame:StopMovingOrSizing()
        self:StoreGeometry()
        self.edit:ClearFocus()
        self.search:ClearFocus()
    end)
    tinsert(UISpecialFrames, NAME)
end

function Notebook.New(store, tracking, tracker)
    local frame = CreateFrame("Frame", NAME, UIParent, "ButtonFrameTemplate")
    local self = setmetatable({
        frame = frame, store = store, tracking = tracking, rows = {}, notes = {}, inTrash = false,
    }, Notebook)
    SetupWindow(self)
    SetupToolbar(self)
    SetupFooter(self)
    local sidebar = SetupList(self, frame.Inset)
    local pane = CreateFrame("Frame", nil, frame.Inset)
    pane:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 1, 0)
    pane:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -2, 2)
    self.empty = Widgets.Label(pane, "GameFontHighlight")
    self.empty:SetPoint("CENTER", -4, 9)
    local function ToggleTrack(source, checklist)
        return tracking:Toggle(self.note, source, checklist)
    end
    self.preview = ns.Preview.New(pane, function(url)
        Widgets.Dialog(frame, "Copy Link", "Press Ctrl+C to copy the destination.", url)
    end, function(previous, body)
        return self:SaveTask(previous, body)
    end, tracker:IsAvailable() and ToggleTrack or nil, function(kind, text)
        if kind == "code" then
            Widgets.Dialog(frame, "Copy Code", "Press Ctrl+C to copy the code.", text, nil, true)
        else
            Widgets.Dialog(frame, "Copy Quote", "Press Ctrl+C to copy the quote.", text, nil, true)
        end
    end)
    ArrangeScroll(self.preview.scroll, pane, 6)
    SetupEditor(self, pane)
    self:RefreshList()
    local saved = store:Get(store.data.lastNote)
    self:Select(saved and not saved.deleted and saved or self.notes[1])
    return self
end

function Notebook:Toggle()
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.frame:Show()
        self:RefreshList(false, true)
    end
end
