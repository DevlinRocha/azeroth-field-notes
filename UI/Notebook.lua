local _, ns = ...

local Widgets, ItemLinks = ns.Widgets, ns.ItemLinks
local Store, Folders, Settings = ns.Store, ns.Folders, ns.Settings
local Notebook = {}
Notebook.__index = Notebook
ns.Notebook = Notebook

local NAME = "AzerothFieldNotesFrame"
local ROW_HEIGHT = 54
local PINNED_HEADER_HEIGHT = 30
local MIN_WINDOW_WIDTH = 660
local MIN_FOLDER_WIDTH = 790

local function Row(self)
    local row = CreateFrame("Button", nil, self.listChild)
    row:SetHeight(ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.selected = Widgets.Swatch(row, "BACKGROUND", 0.51, 0.33, 0.10, 0.36)
    row.selected:SetAllPoints()
    row.edge = Widgets.Swatch(row, "ARTWORK", 0.91, 0.68, 0.27, 0.92)
    row.edge:SetWidth(2)
    row.edge:SetPoint("TOPLEFT", 0, -1)
    row.edge:SetPoint("BOTTOMLEFT", 0, 1)
    row.divider = Widgets.Swatch(row, "BORDER", 0.37, 0.29, 0.17, 0.6)
    row.divider:SetPoint("BOTTOMLEFT", 8, 0)
    row.divider:SetPoint("BOTTOMRIGHT", -5, 0)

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
    row.detail:SetPoint("BOTTOMRIGHT", -8, 5)
    row.detail:SetMaxLines(1)
    row.detail:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(button, mouseButton)
        if mouseButton == "RightButton" then
            self:NoteMenu(button, button.note)
        else
            self:SelectFromList(button.note)
        end
    end)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(button)
        if not button.note.deleted then
            self.folders:BeginDrag(button.note)
        end
    end)
    row:SetScript("OnDragStop", function() self.folders:EndDrag() end)
    return row
end

function Notebook:ListLayout()
    local headerHeight = self.pinnedCount > 0 and PINNED_HEADER_HEIGHT or 0
    local hiddenCount = self.pinnedCollapsed and self.pinnedCount or 0
    return headerHeight, hiddenCount
end

function Notebook:SizeList()
    local headerHeight, hiddenCount = self:ListLayout()
    local disclosure = self.pinnedCollapsed and "Plus" or "Minus"
    self.pinnedHeader.disclosure:SetTexture("Interface\\Buttons\\UI-" .. disclosure .. "Button-Up")
    self.pinnedHeader:SetShown(headerHeight > 0)
    Widgets.SizeScroll(self.list, self.listChild, headerHeight + (#self.notes - hiddenCount) * ROW_HEIGHT)
end

function Notebook:DrawRows()
    if not self.list:IsVisible() then
        return
    end
    local headerHeight, hiddenCount = self:ListLayout()
    local offset = math.max(0, self.list:GetVerticalScroll() - headerHeight)
    local first = math.floor(offset / ROW_HEIGHT) + 1
    local slots = math.ceil(self.list:GetHeight() / ROW_HEIGHT) + 1
    for slot = 1, slots do
        local index = first + slot - 1
        local noteIndex = hiddenCount + index
        local note = self.notes[noteIndex]
        local row = self.rows[slot]
        if note then
            if not row then
                row = Row(self)
                self.rows[slot] = row
            end
            local title, excerpt = self.store:Summary(note)
            local detail = date("%b %d, %Y", note.deleted or note.updated)
            row.note = note
            row:ClearAllPoints()
            local y = -headerHeight - (index - 1) * ROW_HEIGHT
            row:SetPoint("TOPLEFT", self.listChild, "TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", self.listChild, "TOPRIGHT", 0, y)
            row.title:SetText(Widgets.Literal(title))
            row.excerpt:SetText(Widgets.Literal(excerpt or ""))
            if note.deleted then
                local scope = self.store:GetScope(self.store:FolderScope(note.folderID))
                detail = scope.label .. "  ·  " .. detail
            else
                local folder = self.store:GetFolder(note.folderID)
                detail = detail .. "  ·  " .. (folder and folder.name or Store.DEFAULT_FOLDER_NAME)
            end
            row.detail:SetText(Widgets.Literal(detail))
            row.selected:SetShown(note == self.note)
            row.edge:SetShown(note == self.note)
            local endsPinned = noteIndex == self.pinnedCount and noteIndex < #self.notes
            row.divider:SetHeight(endsPinned and 2 or 1)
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
    local query = Store.DecodeEditorText(self.search:GetText() or "")
    local searching = query:find("%S") ~= nil
    local folderID = not searching and type(self.view) == "number" and self.view or nil
    local folder = self.store:GetFolder(self.view)
    local scopeID = not self.inTrash and Folders.ViewScope(self.store, self.view) or nil
    local title, searchHint = "Recently Deleted", "Search Deleted Notes"
    local scope = scopeID and self.store:GetScope(scopeID)
    if scope then
        local folderTitle = folder and folder.name or self.view == Store.UNFILED and Store.DEFAULT_FOLDER_NAME
        title = searching and "Search Results" or folderTitle or ("All " .. scope.label .. " Notes")
        searchHint = "Search " .. scope.label .. " Notes"
    end
    self.listTitle:SetText(Widgets.Literal(title))
    if self.search.Instructions then
        self.search.Instructions:SetText(searchHint)
    end
    self.notes = self.store:List(self.inTrash, query, folderID, scopeID)
    -- Store:List sorts active pinned notes first.
    self.pinnedCount = 0
    for index, note in ipairs(self.notes) do
        if note.deleted or not note.pinned then
            break
        end
        self.pinnedCount = index
    end
    local count = #self.notes
    local detail = ("%d %s"):format(count, count == 1 and "note" or "notes")
    self.listCount:SetText(scope and (detail .. "  ·  " .. scope.label) or detail)
    self.move:SetEnabled(self.store:HasFolders())
    self:SizeList()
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

local function ShowRestoreTooltip(self)
    local scope = self.store:GetScope(self.store:FolderScope(self.note.folderID))
    GameTooltip:SetOwner(self.restore, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Restore to " .. scope.label)
    GameTooltip:AddLine(Widgets.Literal(self.store:RestorePath(self.note)), 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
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
    self.move:SetShown(editable)
    self.pin:SetShown(editable)
    self.trash:SetShown(editable)
    self.restore:SetShown(note ~= nil and note.deleted ~= nil)
    self.remove:SetShown(note ~= nil and note.deleted ~= nil)
    if self.restore:IsShown() and GameTooltip:IsOwned(self.restore) then
        ShowRestoreTooltip(self)
    end
    self.mode:SetText(writing and "View" or "Edit")
    self.pin:SetText(note and note.pinned and "Unpin" or "Pin")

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

function Notebook:NoteMenu(owner, note)
    if not note or note.deleted then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateButton(note.pinned and "Unpin" or "Pin", function() self:ChangePin(note) end)
        menu:CreateButton("New Note", function() self:NewNote() end)
        menu:CreateButton("Duplicate Note", function() self:DuplicateNote(note) end)
        self.folders:NoteDestinations(menu:CreateButton("Move Note To"), note)
        menu:CreateDivider()
        menu:CreateButton("Delete", function() self:ChangeTrash(self.store.Trash, note) end)
    end)
end

function Notebook:OpenChecklist(noteID, checklistID)
    local note = self.store:Get(noteID)
    if not note or note.deleted then
        return
    end
    if note.pinned then
        self.pinnedCollapsed = false
    end
    self:SetSettingsShown(false)
    self.frame:Show()
    self:SetView(note.folderID or Store.UNFILED, note)
    self.preview:JumpToChecklist(checklistID)
end

local function AvailableView(store, view)
    if view == Folders.TRASH then
        return view
    end
    if view == Store.UNFILED or store:GetFolder(view) then
        return view
    end
    local scopeID = Folders.ViewScope(store, view)
    local scope = store:GetScope(scopeID) or store:GetScope(Store.ACCOUNT)
    if store:HasCustomFolders(scope.id) then
        return Folders.AllView(scope.id)
    end
    return Folders.UnfiledView(scope)
end

function Notebook:RevealNote(note)
    for index, candidate in ipairs(self.notes) do
        if candidate == note then
            local headerHeight, hiddenCount = self:ListLayout()
            if index > hiddenCount then
                local offset = self.list:GetVerticalScroll()
                local top = headerHeight + (index - hiddenCount - 1) * ROW_HEIGHT
                local desired = math.min(top, math.max(offset, top + ROW_HEIGHT - self.list:GetHeight()))
                self.list:SetVerticalScroll(math.min(desired, self.list:GetVerticalScrollRange()))
            end
            return true
        end
    end
end

function Notebook:SelectAndReveal(preferred)
    self:Select(self:RevealNote(preferred) and preferred or self.notes[1])
end

function Notebook:SetView(view, preferred)
    view = AvailableView(self.store, view)
    local inTrash = view == Folders.TRASH
    self.view, self.inTrash = view, inTrash
    self.new:SetShown(not inTrash)
    if not self.inTrash then
        self.store.data.lastFolderView = view
    end
    self.search:SetText("")
    self.search:ClearFocus()
    self.folders:SetView(view)
    self:RefreshList(true)
    self:SelectAndReveal(preferred or (not self.inTrash and self.store:Get(self.store.data.lastNote)))
end

function Notebook:NewNote()
    if self.inTrash then
        return
    end
    self.search:SetText("")
    self.search:ClearFocus()
    local folder = self.store:GetFolder(self.view)
    local scope = self.store:GetScope(Folders.ViewScope(self.store, self.view))
    local note = self.store:Create(folder and folder.id or scope.unfiledFolderID)
    self:Select(note, true, true)
    self:RefreshList(true)
    self:RevealNote(note)
end

function Notebook:DuplicateNote(note)
    local copy = self.store:Duplicate(note)
    if copy then
        self:RefreshList()
        self:SelectAndReveal(copy)
    end
end

function Notebook:MoveNote(note, folderID)
    if self.store:MoveNote(note, folderID) then
        self:RefreshList(false, true)
    end
end

function Notebook:FoldersChanged(parentID, scopeID)
    local view = self.view
    if type(view) == "number" and view ~= Store.UNFILED and not self.store:GetFolder(view) then
        view = parentID or Folders.AllView(scopeID or Store.ACCOUNT)
    end
    view = AvailableView(self.store, view)
    if view ~= self.view then
        self:SetView(view, self.note)
    else
        self.folders:SetView(view)
        self:RefreshList(false, true)
    end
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
    end
    if self.frame:IsShown() then
        self:RefreshList()
    end
end

function Notebook:ChangePin(note)
    self.store:Pin(note)
    if note == self.note then
        self.pin:SetText(note.pinned and "Unpin" or "Pin")
    end
    self:RefreshList()
end

function Notebook:ChangeTrash(action, note)
    local folderID = note.folderID
    action(self.store, note)
    if note.folderID ~= folderID then
        self.folders:Refresh()
    end
    self:RefreshList(false, true)
end

function Notebook:ConfirmDelete()
    local note = self.note
    Widgets.Dialog(self.frame, "Delete Note", "Permanently delete this note?", nil, function()
        self:ChangeTrash(self.store.Remove, note)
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

function Notebook:SettingChanged(key)
    if key == "readerSize" then
        self.preview:SetTextSize(Store.ReaderTextSize(self.store.data.settings.readerSize))
    elseif key == "noteSort" then
        self:RefreshList()
    end
    if self.settings then
        self.settings:Refresh(key)
    end
end

function Notebook:SetSettingsShown(shown)
    if shown and not self.settings then
        self.settings = Settings.New(self.frame, function()
            self:SetSettingsShown(false)
        end)
    end
    if not self.settings then
        return
    end
    if shown then
        self.edit:ClearFocus()
        self.search:ClearFocus()
    end
    self.toolbar:SetShown(not shown)
    self.content:SetShown(not shown)
    self.settings:SetShown(shown)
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

local function MakePinnedHeader(self)
    local header = CreateFrame("Button", nil, self.listChild)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(PINNED_HEADER_HEIGHT)
    header:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    local label = Widgets.Label(header, "GameFontNormal")
    label:SetPoint("LEFT", 9, 0)
    label:SetText("Pinned")
    header.disclosure = header:CreateTexture(nil, "ARTWORK")
    header.disclosure:SetSize(12, 12)
    header.disclosure:SetPoint("RIGHT", -8, 0)
    local line = Widgets.Swatch(header, "BORDER", 0.45, 0.33, 0.21, 0.83)
    line:SetPoint("BOTTOMLEFT", 8, 0)
    line:SetPoint("BOTTOMRIGHT", -5, 0)
    line:SetHeight(1)
    header:SetScript("OnClick", function()
        self.pinnedCollapsed = not self.pinnedCollapsed
        self:SizeList()
        self:DrawRows()
    end)
    header:Hide()
    return header
end

local function SetupList(self, parent, width)
    local sidebar = Widgets.Column(parent, width, 0.44)

    self.listTitle = Widgets.Label(sidebar, "GameFontNormal")
    self.listTitle:SetPoint("TOPLEFT", 12, -10)
    self.listTitle:SetPoint("TOPRIGHT", -12, -10)
    self.listTitle:SetMaxLines(1)
    self.listTitle:SetWordWrap(false)
    self.listCount = Widgets.Label(sidebar, "GameFontDisableSmall")
    self.listCount:SetPoint("TOPLEFT", self.listTitle, "BOTTOMLEFT", 0, -3)

    self.list, self.listChild = Widgets.Scroll(sidebar, "ListScroll")
    self.list:SetPoint("TOPLEFT", self.listCount, "BOTTOMLEFT", -9, -6)
    self.list:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -25, 5)
    self.list.scrollBarHideable = true
    self.pinnedHeader = MakePinnedHeader(self)
    self.list:HookScript("OnVerticalScroll", function() self:DrawRows() end)
    self.list:HookScript("OnSizeChanged", function() self:DrawRows() end)
    self.list:HookScript("OnShow", function() self:DrawRows() end)
    return sidebar
end

local function SetupToolbar(self, listPanel)
    local frame = self.frame
    local toolbar = CreateFrame("Frame", nil, frame)
    toolbar:SetPoint("TOPLEFT")
    toolbar:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, -60 - self.toolbarOffset)
    self.toolbar = toolbar
    local toggle = CreateFrame("Button", nil, toolbar)
    toggle:SetSize(24, 23)
    toggle:SetPoint("TOPLEFT", 15, -30)
    toggle:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    self.new = Widgets.Button(toolbar, "New Note", 83, function() self:NewNote() end)
    self.new:SetPoint("LEFT", toggle, "RIGHT", 6, 0)
    local paneCollapsed

    local function ShowFolderTooltip()
        GameTooltip:SetOwner(toggle, "ANCHOR_RIGHT")
        GameTooltip:SetText(paneCollapsed and "Show Folders" or "Hide Folders")
        GameTooltip:Show()
    end
    local function HideTooltip(button)
        if GameTooltip:IsOwned(button) then
            GameTooltip:Hide()
        end
    end
    self.new:SetScript("OnEnter", function(button)
        local folder = self.store:GetFolder(self.view)
        local scopeID = Folders.ViewScope(self.store, self.view)
        local scope = self.store:GetScope(scopeID)
        GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
        GameTooltip:SetText(Widgets.Literal("New Note in " .. (folder and folder.name or Store.DEFAULT_FOLDER_NAME)))
        GameTooltip:AddLine("Visible " .. scope.visibility, 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    self.new:SetScript("OnLeave", HideTooltip)
    self.new:SetScript("OnHide", HideTooltip)
    local function UpdateFolderPane()
        local collapsed = self.store.data.folderPaneCollapsed == true or frame:GetWidth() < self.folderMinWidth
        if collapsed == paneCollapsed then
            return
        end
        paneCollapsed = collapsed
        local folders = self.folders.frame
        listPanel:ClearAllPoints()
        if collapsed then
            listPanel:SetPoint("TOPLEFT", self.content, "TOPLEFT", 2, -1)
            listPanel:SetPoint("BOTTOMLEFT", self.content, "BOTTOMLEFT", 2, 2)
        else
            listPanel:SetPoint("TOPLEFT", folders, "TOPRIGHT", 1, 0)
            listPanel:SetPoint("BOTTOMLEFT", folders, "BOTTOMRIGHT", 1, 0)
        end
        folders:SetShown(not collapsed)
        local texture = "Interface\\Buttons\\UI-SpellbookIcon-" .. (collapsed and "NextPage-" or "PrevPage-")
        toggle:SetNormalTexture(texture .. "Up")
        toggle:SetPushedTexture(texture .. "Down")
        if GameTooltip:IsOwned(toggle) then
            ShowFolderTooltip()
        end
    end
    toggle:SetScript("OnEnter", ShowFolderTooltip)
    toggle:SetScript("OnLeave", HideTooltip)
    toggle:SetScript("OnHide", HideTooltip)
    toggle:SetScript("OnClick", function()
        self.store.data.folderPaneCollapsed = not paneCollapsed
        if paneCollapsed and frame:GetWidth() < self.folderMinWidth then
            frame:SetWidth(self.folderMinWidth)
            self:StoreGeometry()
        end
        UpdateFolderPane()
    end)
    frame:HookScript("OnSizeChanged", UpdateFolderPane)
    UpdateFolderPane()

    local search = CreateFrame("EditBox", "AzerothFieldNotesSearch", toolbar, "SearchBoxTemplate")
    search:ClearAllPoints()
    search:SetAutoFocus(false)
    search:SetSize(208, 20)
    search:SetPoint("TOPRIGHT", -16, -31 - self.toolbarOffset)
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

    self.trash = Widgets.Button(toolbar, "Delete", 61, function() self:ChangeTrash(self.store.Trash, self.note) end)
    self.trash:SetPoint("RIGHT", search, "LEFT", -10, -1)
    self.move = Widgets.Button(toolbar, "Move…", 64, function(button) self.folders:MoveNoteMenu(button, self.note) end)
    self.move:SetPoint("RIGHT", self.trash, "LEFT", -8, 0)
    self.pin = Widgets.Button(toolbar, "Pin", 55, function() self:ChangePin(self.note) end)
    self.pin:SetPoint("RIGHT", self.move, "LEFT", -4, 0)
    self.mode = Widgets.Button(toolbar, "Edit", 58, function() self:ChangeMode() end)
    self.mode:SetPoint("RIGHT", self.pin, "LEFT", -4, 0)

    self.remove = Widgets.Button(toolbar, "Delete Permanently…", 138, function() self:ConfirmDelete() end)
    self.remove:SetPoint("RIGHT", search, "LEFT", -10, -1)
    self.restore = Widgets.Button(toolbar, "Restore", 75, function() self:ChangeTrash(self.store.Restore, self.note) end)
    self.restore:SetPoint("RIGHT", self.remove, "LEFT", -8, 0)
    self.restore:SetScript("OnEnter", function() ShowRestoreTooltip(self) end)
    self.restore:SetScript("OnLeave", HideTooltip)
    self.restore:SetScript("OnHide", HideTooltip)
end

local function SetupSettingsButton(self)
    local frame = self.frame
    local button = CreateFrame("Button", nil, frame)
    button:SetFrameLevel(math.max(frame.TitleContainer:GetFrameLevel(), frame.CloseButton:GetFrameLevel()) + 1)
    button:SetSize(22, 22)
    button:SetPoint("RIGHT", frame.CloseButton, "LEFT", -3, 0)
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Buttons\\UI-OptionsButton")

    local function HideTooltip()
        if GameTooltip:IsOwned(button) then
            GameTooltip:Hide()
        end
    end
    button:SetScript("OnEnter", function()
        GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
        GameTooltip:SetText(self.content:IsShown() and "Settings" or "Back to Notes")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
    button:SetScript("OnHide", HideTooltip)
    button:SetScript("OnClick", function()
        HideTooltip()
        self:SetSettingsShown(self.content:IsShown())
    end)
end

local function SetupWindow(self)
    local frame = self.frame
    local saved = self.store.data.window
    saved = type(saved) == "table" and saved or {}
    local maxWidth, maxHeight = math.max(550, UIParent:GetWidth() - 20), math.max(330, UIParent:GetHeight() - 20)
    local minWidth, minHeight = math.min(MIN_WINDOW_WIDTH, maxWidth), math.min(380, maxHeight)
    self.folderMinWidth = math.min(MIN_FOLDER_WIDTH, maxWidth)
    self.toolbarOffset = maxWidth < MIN_FOLDER_WIDTH and 27 or 0
    frame:Hide()
    frame:SetTitle("Azeroth Field Notes")
    if self.toolbarOffset > 0 then
        FrameTemplate_SetAtticHeight(frame, 60 + self.toolbarOffset)
    end
    ButtonFrameTemplate_HidePortrait(frame)
    ButtonFrameTemplate_HideButtonBar(frame)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    self.folderWidth = math.min(182, math.floor(maxWidth * 0.25))
    self.listWidth = math.min(230, math.floor(maxWidth * 0.30))
    frame:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
    frame:SetSize(math.max(minWidth, math.min(maxWidth, tonumber(saved.width) or 910)),
        math.max(minHeight, math.min(maxHeight, tonumber(saved.height) or 510)))
    frame:SetPoint("CENTER", UIParent, "CENTER", tonumber(saved.x) or 0, tonumber(saved.y) or 0)
    frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)

    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 4, 0)
    drag:SetPoint("TOPRIGHT", -62, 0)
    drag:SetHeight(25)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        self:StoreGeometry()
    end)
    SetupSettingsButton(self)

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
        if frame.noteDialog then
            frame.noteDialog:Hide()
        end
        self:SetSettingsShown(false)
    end)
    tinsert(UISpecialFrames, NAME)
end

function Notebook.New(store, tracking, tracker)
    local frame = CreateFrame("Frame", NAME, UIParent, "ButtonFrameTemplate")
    local self = setmetatable({
        frame = frame, store = store, tracking = tracking, rows = {}, notes = {}, pinnedCount = 0,
    }, Notebook)
    SetupWindow(self)
    self.content = CreateFrame("Frame", nil, frame.Inset)
    self.content:SetAllPoints()
    self.folders = Folders.New(self, self.content, self.folderWidth)
    local listPanel = SetupList(self, self.content, self.listWidth)
    local pane = CreateFrame("Frame", nil, self.content)
    pane:SetPoint("TOPLEFT", listPanel, "TOPRIGHT", 1, 0)
    pane:SetPoint("BOTTOMRIGHT", self.content, "BOTTOMRIGHT", -2, 2)
    SetupToolbar(self, listPanel)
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
    self.preview:SetTextSize(Store.ReaderTextSize(store.data.settings.readerSize))
    SetupEditor(self, pane)
    self:SetView(store.data.lastFolderView)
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
