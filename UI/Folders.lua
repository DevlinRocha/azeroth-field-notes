local _, ns = ...

local Store, Widgets = ns.Store, ns.Widgets
local Folders = { ALL = "all", TRASH = "trash" }
Folders.__index = Folders
ns.Folders = Folders

local HEIGHT = 24
local FOLDER_ICON = "Interface\\Icons\\INV_Misc_Map_01"

local function Visit(tree, parentID, depth, collapsed, visit)
    local children = tree[parentID]
    if children then
        for _, folder in ipairs(children) do
            visit(folder, depth, tree[folder.id] ~= nil)
            if not collapsed or not collapsed[folder.id] then
                Visit(tree, folder.id, depth + 1, collapsed, visit)
            end
        end
    end
end

function Folders:Edit(parentID, folder)
    local title = folder and "Rename Folder" or (parentID and "New Subfolder" or "New Folder")
    local initial = folder and Store.EncodeEditorText(folder.name) or ""
    Widgets.Prompt(self.notebook.frame, title, "Folder name", initial, folder and "Save" or "Create", function(name)
        local saved, message = self.store:SaveFolder(name, parentID, folder)
        if saved then
            self.notebook:SetView(saved.id)
        end
        return saved, message
    end)
end

function Folders:Delete(folder)
    local prompt = ("Delete “%s” and its subfolders? Their notes go to Recently Deleted.")
        :format(Widgets.Literal(folder.name))
    Widgets.Dialog(self.notebook.frame, "Delete Folder", prompt, nil, function()
        if self.store:DeleteFolder(folder) then
            self.notebook:FoldersChanged(folder.parentID)
        end
    end)
end

function Folders:MoveFolder(folder, parentID)
    if self.store:MoveFolder(folder, parentID) then
        self:SetView(self.notebook.view)
        self.notebook:RefreshList()
    end
end

function Folders:Destinations(menu, rootTitle, enabled, move)
    menu:SetScrollMode(252)
    menu:SetMaximumWidth(285)
    menu:CreateButton(rootTitle, function() move(nil) end):SetEnabled(enabled(nil))
    Visit(self.store:FolderTree(), Store.UNFILED, 0, nil, function(folder, depth)
        local id = folder.id
        local label = string.rep("   ", math.min(depth, 8)) .. Widgets.Literal(folder.name)
        local entry = menu:CreateButton(label, function() move(id) end)
        entry:SetEnabled(enabled(id))
        entry:SetTooltip(function(tooltip)
            GameTooltip_SetTitle(tooltip, Widgets.Literal(self.store:FolderPath(id)))
        end)
    end)
end

function Folders:NoteDestinations(menu, note)
    self:Destinations(menu, "Unfiled", function(id) return id ~= note.folderID end,
        function(id) self.notebook:MoveNote(note, id) end)
end

function Folders:MoveNoteMenu(owner, note)
    if note and not note.deleted then
        MenuUtil.CreateContextMenu(owner, function(_, menu)
            menu:CreateTitle("Move Note To")
            self:NoteDestinations(menu, note)
        end)
    end
end

function Folders:FolderMenu(owner, folder)
    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateButton("New Subfolder…", function() self:Edit(folder.id) end)
        menu:CreateButton("Rename Folder…", function() self:Edit(nil, folder) end)
        self:Destinations(menu:CreateButton("Move Folder To"), "Top Level",
            function(id) return self.store:CanMoveFolder(folder, id) end,
            function(id) self:MoveFolder(folder, id) end)
        menu:CreateDivider()
        menu:CreateButton("Delete Folder…", function() self:Delete(folder) end)
    end)
end

function Folders:CanDrop(row)
    local folderID = row.folder and row.folder.id
    if self.dragFolder then
        return (folderID or row.view == Folders.ALL) and self.store:CanMoveFolder(self.dragFolder, folderID)
    end
    return self.dragNote and (folderID or row.view == Store.UNFILED) and self.dragNote.folderID ~= folderID
end

function Folders:DropRow()
    for _, row in ipairs(self.fixed) do
        if row:IsMouseOver() and self:CanDrop(row) then
            return row
        end
    end
    if self.scroll:IsMouseOver() then
        for _, row in ipairs(self.rows) do
            if row:IsShown() and row:IsMouseOver() and self:CanDrop(row) then
                return row
            end
        end
    end
end

function Folders:HighlightDrop(row)
    if self.dropRow then
        self.dropRow.drop:Hide()
    end
    self.dropRow = row
    if row then
        row.drop:Show()
    end
end

function Folders:BeginDrag(note, folder)
    if not self.frame:IsVisible() then
        return
    end
    self.dragNote, self.dragFolder = note, folder
    self.frame:SetScript("OnUpdate", function()
        local row = self:DropRow()
        if row ~= self.dropRow then
            self:HighlightDrop(row)
        end
    end)
end

function Folders:CancelDrag()
    self.frame:SetScript("OnUpdate", nil)
    self:HighlightDrop(nil)
    self.dragNote, self.dragFolder = nil, nil
end

function Folders:EndDrag()
    local row = self:DropRow()
    local note, folder = self.dragNote, self.dragFolder
    self:CancelDrag()
    if row then
        local folderID = row.folder and row.folder.id
        if folder then
            self:MoveFolder(folder, folderID)
        else
            self.notebook:MoveNote(note, folderID)
        end
    end
end

local function MakeRow(self, parent, view, label, icon)
    local row = CreateFrame("Button", nil, parent)
    row.view = view
    row:SetHeight(HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.selected = Widgets.Swatch(row, "BACKGROUND", 0.51, 0.33, 0.10, 0.56)
    row.selected:SetAllPoints()
    row.drop = Widgets.Swatch(row, "ARTWORK", 0.8, 0.61, 0.25, 0.6)
    row.drop:SetHeight(2)
    row.drop:SetPoint("BOTTOMLEFT", 3, 1)
    row.drop:SetPoint("BOTTOMRIGHT", -3, 1)
    row.drop:Hide()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", 7, 0)
    row.icon:SetTexture(icon or FOLDER_ICON)
    row.label = Widgets.Label(row, "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.label:SetPoint("RIGHT", view and -4 or -22, 0)
    row.label:SetMaxLines(1)
    row.label:SetWordWrap(false)
    row.label:SetText(label or "")
    row:SetScript("OnClick", function(button, mouseButton)
        if mouseButton == "LeftButton" then
            self.notebook:SetView(button.view or button.folder.id)
        elseif button.folder then
            self:FolderMenu(button, button.folder)
        end
    end)
    if view then
        return row
    end

    row.toggle = CreateFrame("Button", nil, row)
    row.toggle:SetSize(14, 14)
    row.toggle:SetPoint("RIGHT", row.icon, "LEFT", -3, 0)
    row.toggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    row.toggle:SetScript("OnClick", function()
        local id = row.folder.id
        self.collapsed[id] = not self.collapsed[id] or nil
        self:Refresh()
    end)
    row.more = CreateFrame("Button", nil, row)
    row.more:SetSize(20, HEIGHT)
    row.more:SetPoint("RIGHT", -1, 0)
    row.more:SetNormalFontObject(GameFontNormal)
    row.more:SetHighlightFontObject(GameFontHighlight)
    row.more:SetText("…")
    row.more:SetScript("OnClick", function(button) self:FolderMenu(button, row.folder) end)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(button) self:BeginDrag(nil, button.folder) end)
    row:SetScript("OnDragStop", function() self:EndDrag() end)
    row:SetScript("OnEnter", function(button)
        if not self.dragNote and not self.dragFolder and button.label:IsTruncated() then
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            GameTooltip:SetText(Widgets.Literal(self.store:FolderPath(button.folder.id)))
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(button)
        if GameTooltip:IsOwned(button) then
            GameTooltip:Hide()
        end
    end)
    return row
end

function Folders:Refresh(reveal)
    local index, selectedIndex = 0, nil
    Visit(self.store:FolderTree(), Store.UNFILED, 0, self.collapsed, function(folder, depth, hasChildren)
        index = index + 1
        local row = self.rows[index]
        if not row then
            row = MakeRow(self, self.child)
            local top = -(index - 1) * HEIGHT
            row:SetPoint("TOPLEFT", 0, top)
            row:SetPoint("TOPRIGHT", 0, top)
            self.rows[index] = row
        end
        local selected = folder.id == self.view
        row.folder = folder
        row.icon:SetPoint("LEFT", 20 + math.min(depth, 5) * 11, 0)
        row.label:SetText(Widgets.Literal(folder.name))
        row.selected:SetShown(selected)
        row.more:SetShown(selected)
        row.toggle:SetShown(hasChildren)
        local texture = "Interface\\Buttons\\UI-" .. (self.collapsed[folder.id] and "Plus" or "Minus") .. "Button-"
        row.toggle:SetNormalTexture(texture .. "Up")
        row.toggle:SetPushedTexture(texture .. "Down")
        row:Show()
        if selected then
            selectedIndex = index
        end
    end)
    for i = index + 1, #self.rows do
        self.rows[i]:Hide()
    end
    for _, row in ipairs(self.fixed) do
        row.selected:SetShown(row.view == self.view)
    end
    Widgets.SizeScroll(self.scroll, self.child, index * HEIGHT)
    if reveal and selectedIndex then
        local offset = self.scroll:GetVerticalScroll()
        local top = (selectedIndex - 1) * HEIGHT
        local desired = math.min(top, math.max(offset, top + HEIGHT - self.scroll:GetHeight()))
        self.scroll:SetVerticalScroll(math.min(desired, self.scroll:GetVerticalScrollRange()))
    end
end

function Folders:SetView(view)
    self.view = view
    local folder = self.store:GetFolder(view)
    while folder and folder.parentID do
        self.collapsed[folder.parentID] = nil
        folder = self.store:GetFolder(folder.parentID)
    end
    self:Refresh(true)
end

function Folders.New(notebook, parent, width)
    local frame = Widgets.Column(parent, width, 0.82)
    frame:SetPoint("TOPLEFT", 2, -1)
    frame:SetPoint("BOTTOMLEFT", 2, 2)
    local self = setmetatable({ notebook = notebook, store = notebook.store, frame = frame,
        rows = {}, collapsed = notebook.store.data.collapsedFolders }, Folders)

    local all = MakeRow(self, frame, Folders.ALL, "All Notes", "Interface\\Icons\\INV_Misc_Book_09")
    all:SetPoint("TOPLEFT", 3, -5)
    all:SetPoint("TOPRIGHT", -5, -5)
    local unfiled = MakeRow(self, frame, Store.UNFILED, "Unfiled", "Interface\\Icons\\INV_Misc_Note_01")
    unfiled:SetPoint("TOPLEFT", all, "BOTTOMLEFT")
    unfiled:SetPoint("TOPRIGHT", all, "BOTTOMRIGHT")
    local trash = MakeRow(self, frame, Folders.TRASH, "Recently Deleted", "Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    trash:SetPoint("BOTTOMLEFT", 3, 4)
    trash:SetPoint("BOTTOMRIGHT", -5, 4)
    self.fixed = { all, unfiled, trash }

    self.scroll, self.child = Widgets.Scroll(frame, "FoldersScroll")
    self.scroll:SetPoint("TOPLEFT", unfiled, "BOTTOMLEFT", 0, -5)
    self.scroll:SetPoint("BOTTOMRIGHT", trash, "TOPRIGHT", -18, 5)
    self.scroll.scrollBarHideable = true
    frame:SetScript("OnHide", function() self:CancelDrag() end)
    return self
end
