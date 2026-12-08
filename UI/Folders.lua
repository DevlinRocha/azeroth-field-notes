local _, ns = ...

local Store, Widgets = ns.Store, ns.Widgets
local Folders = { TRASH = "trash" }
Folders.__index = Folders
ns.Folders = Folders

local HEIGHT = 24
local SECTION_HEIGHT = 30
local FOLDER_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local TRASH_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"

function Folders.AllView(scopeID)
    return "all:" .. scopeID
end

function Folders.UnfiledView(scope)
    return scope.unfiledFolderID or Store.UNFILED
end

function Folders.ViewScope(store, view)
    local scopeID = type(view) == "string" and view:match("^all:(.+)$")
    return scopeID or store:FolderScope(view)
end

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

function Folders:Edit(parentID, folder, scope)
    local title = folder and "Rename Folder" or (parentID and "New Subfolder" or ("New " .. scope.label .. " Folder"))
    local initial = folder and Store.EncodeEditorText(folder.name) or ""
    Widgets.Prompt(self.notebook.frame, title, "Folder name", initial, folder and "Save" or "Create", function(name)
        local saved, message = self.store:SaveFolder(name, parentID, folder, scope and scope.id)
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
        local parentID = folder.parentID
        local scopeID = self.store:FolderScope(folder.id)
        if self.store:DeleteFolder(folder) then
            self.notebook:FoldersChanged(parentID, scopeID)
        end
    end)
end

function Folders:MoveFolder(folder, parentID, scopeID)
    if not self.store:CanMoveFolder(folder, parentID, scopeID) then
        return
    end
    local current = self.store:FolderScope(folder.id)
    local destination = parentID and self.store:FolderScope(parentID) or scopeID or current
    local function move()
        if self.store:MoveFolder(folder, parentID, scopeID) then
            self.collapsed[destination] = nil
            self.notebook:FoldersChanged()
        end
    end
    if destination == current then
        move()
    else
        local scope = self.store:GetScope(destination)
        local prompt = ("This folder, its subfolders, and their notes will be visible %s."):format(scope.visibility)
        Widgets.Dialog(self.notebook.frame, "Move to " .. scope.label .. " Folders?", prompt, nil, move, nil, "Move")
    end
end

function Folders:Destinations(menu, movingFolder, enabled, move)
    local tree = self.store:FolderTree()
    for _, scope in ipairs(self.store.scopes) do
        local scopeID = scope.id
        local group = menu:CreateButton(scope.label .. " Folders")
        group:SetScrollMode(252)
        group:SetMaximumWidth(285)
        local rootTitle = movingFolder and "Top Level" or Store.DEFAULT_FOLDER_NAME
        local rootID = not movingFolder and scope.unfiledFolderID or nil
        group:CreateButton(rootTitle, function() move(rootID, scopeID) end):SetEnabled(enabled(rootID, scopeID))
        Visit(tree, scopeID, 0, nil, function(folder, depth)
            local id = folder.id
            local label = string.rep("   ", math.min(depth, 8)) .. Widgets.Literal(folder.name)
            local entry = group:CreateButton(label, function() move(id) end)
            entry:SetEnabled(enabled(id))
            entry:SetTooltip(function(tooltip)
                GameTooltip_SetTitle(tooltip, Widgets.Literal(self.store:FolderPath(id)))
            end)
        end)
    end
end

function Folders:NoteDestinations(menu, note)
    self:Destinations(menu, false, function(id) return id ~= note.folderID end,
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
        self:Destinations(menu:CreateButton("Move Folder To"), true,
            function(id, scopeID) return self.store:CanMoveFolder(folder, id, scopeID) end,
            function(id, scopeID) self:MoveFolder(folder, id, scopeID) end)
        menu:CreateDivider()
        menu:CreateButton("Delete Folder…", function() self:Delete(folder) end)
    end)
end

function Folders:CanDrop(row)
    if self.dragFolder then
        return (row.folder or row.scopeID)
            and self.store:CanMoveFolder(self.dragFolder, row.folder and row.folder.id, row.scopeID)
    end
    local folderID = row.folder and row.folder.id or row.unfiledFolderID
    return self.dragNote and (folderID or row.view == Store.UNFILED) and self.dragNote.folderID ~= folderID
end

function Folders:DropRow()
    if self.scroll:IsMouseOver() then
        for _, row in pairs(self.sections) do
            if row:IsShown() and row:IsMouseOver() and self:CanDrop(row) then
                return row
            end
            local unfiled = row.unfiled
            if unfiled:IsShown() and unfiled:IsMouseOver() and self:CanDrop(unfiled) then
                return unfiled
            end
        end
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
            self:MoveFolder(folder, folderID, row.scopeID)
        else
            self.notebook:MoveNote(note, folderID or row.unfiledFolderID)
        end
    end
end

local function AddDropMarker(row)
    row.drop = Widgets.Swatch(row, "ARTWORK", 0.8, 0.61, 0.25, 0.6)
    row.drop:SetHeight(2)
    row.drop:SetPoint("BOTTOMLEFT", 3, 1)
    row.drop:SetPoint("BOTTOMRIGHT", -3, 1)
    row.drop:Hide()
end

local function MakeRow(self, parent, view, label, icon)
    local row = CreateFrame("Button", nil, parent)
    row.view = view
    row:SetHeight(HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.selected = Widgets.Swatch(row, "BACKGROUND", 0.51, 0.33, 0.10, 0.56)
    row.selected:SetAllPoints()
    AddDropMarker(row)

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
    local function UpdateMore()
        row.more:SetShown(row.folder.id == self.view or row:IsMouseOver())
    end
    row.more:SetScript("OnLeave", UpdateMore)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(button) self:BeginDrag(nil, button.folder) end)
    row:SetScript("OnDragStop", function() self:EndDrag() end)
    row:SetScript("OnEnter", function(button)
        UpdateMore()
        if not self.dragNote and not self.dragFolder and button.label:IsTruncated() then
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            GameTooltip:SetText(Widgets.Literal(self.store:FolderPath(button.folder.id)))
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(button)
        UpdateMore()
        if GameTooltip:IsOwned(button) then
            GameTooltip:Hide()
        end
    end)
    return row
end

local function MakeSection(self, scope)
    local row = CreateFrame("Button", nil, self.child)
    row.scopeID = scope.id
    row:SetHeight(SECTION_HEIGHT)
    AddDropMarker(row)
    row.all = MakeRow(self, self.child, Folders.AllView(scope.id), "All " .. scope.label .. " Notes",
        "Interface\\Icons\\INV_Misc_Book_09")
    row.unfiled = MakeRow(self, self.child, Folders.UnfiledView(scope), Store.DEFAULT_FOLDER_NAME,
        "Interface\\Icons\\INV_Misc_Note_01")
    row.unfiled.unfiledFolderID = scope.unfiledFolderID

    local label = Widgets.Label(row, "GameFontDisableSmall")
    label:SetPoint("LEFT", 21, -2)
    label:SetPoint("RIGHT", -22, -2)
    label:SetTextColor(0.77, 0.72, 0.62)
    label:SetText(scope.label)
    row.disclosure = row:CreateTexture(nil, "ARTWORK")
    row.disclosure:SetSize(10, 10)
    row.disclosure:SetPoint("LEFT", 6, -2)
    row:SetScript("OnClick", function()
        self.collapsed[scope.id] = not self.collapsed[scope.id] or nil
        self:Refresh()
    end)

    local add = CreateFrame("Button", nil, row)
    add:SetSize(20, 22)
    add:SetPoint("RIGHT", -1, -2)
    add:SetNormalFontObject(GameFontNormalLarge)
    add:SetHighlightFontObject(GameFontHighlightLarge)
    add:SetText("+")
    add:SetScript("OnClick", function() self:Edit(nil, nil, scope) end)
    add:SetScript("OnEnter", function(button)
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText("New " .. scope.label .. " Folder")
        GameTooltip:Show()
    end)
    local function HideTooltip(button)
        if GameTooltip:IsOwned(button) then
            GameTooltip:Hide()
        end
    end
    add:SetScript("OnLeave", HideTooltip)
    add:SetScript("OnHide", HideTooltip)
    return row
end

function Folders:Refresh(reveal)
    local tree = self.store:FolderTree()
    self.trash.selected:SetShown(self.view == Folders.TRASH)
    local index, top, selectedTop = 0, 0, nil
    local function Position(row)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -top)
        row:SetPoint("TOPRIGHT", 0, -top)
    end
    local function AddView(row)
        Position(row)
        row:Show()
        local selected = row.view == self.view
        row.selected:SetShown(selected)
        if selected then
            selectedTop = top
        end
        top = top + HEIGHT
    end
    local function AddFolder(folder, depth, hasChildren)
        index = index + 1
        local row = self.rows[index]
        if not row then
            row = MakeRow(self, self.child)
            self.rows[index] = row
        end
        Position(row)
        local selected = folder.id == self.view
        row.folder = folder
        row.icon:SetPoint("LEFT", 20 + math.min(depth, 5) * 11, 0)
        row.label:SetText(Widgets.Literal(folder.name))
        row.selected:SetShown(selected)
        row.more:SetShown(selected or row:IsMouseOver())
        row.toggle:SetShown(hasChildren)
        local texture = "Interface\\Buttons\\UI-" .. (self.collapsed[folder.id] and "Plus" or "Minus") .. "Button-"
        row.toggle:SetNormalTexture(texture .. "Up")
        row.toggle:SetPushedTexture(texture .. "Down")
        row:Show()
        if selected then
            selectedTop = top
        end
        top = top + HEIGHT
    end
    for _, scope in ipairs(self.store.scopes) do
        local id = scope.id
        local row = self.sections[id] or MakeSection(self, scope)
        self.sections[id] = row
        Position(row)
        local texture = self.collapsed[id] and "Plus" or "Minus"
        row.disclosure:SetTexture("Interface\\Buttons\\UI-" .. texture .. "Button-Up")
        top = top + SECTION_HEIGHT
        local expanded = not self.collapsed[id]
        if expanded and tree[id] then
            AddView(row.all)
        else
            row.all:Hide()
        end
        if expanded then
            AddView(row.unfiled)
            Visit(tree, id, 0, self.collapsed, AddFolder)
        else
            row.unfiled:Hide()
        end
    end
    for i = index + 1, #self.rows do
        self.rows[i]:Hide()
    end
    Widgets.SizeScroll(self.scroll, self.child, top)
    if reveal and selectedTop then
        local offset = self.scroll:GetVerticalScroll()
        local desired = math.min(selectedTop, math.max(offset, selectedTop + HEIGHT - self.scroll:GetHeight()))
        self.scroll:SetVerticalScroll(math.min(desired, self.scroll:GetVerticalScrollRange()))
    end
end

function Folders:SetView(view)
    self.view = view
    if view ~= Folders.TRASH then
        self.collapsed[Folders.ViewScope(self.store, view)] = nil
    end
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
        rows = {}, sections = {}, collapsed = notebook.store.data.collapsedFolders }, Folders)

    local trash = MakeRow(self, frame, Folders.TRASH, "Recently Deleted", TRASH_ICON)
    trash:SetPoint("BOTTOMLEFT", 3, 4)
    trash:SetPoint("BOTTOMRIGHT", -5, 4)
    self.trash = trash

    local divider = Widgets.Swatch(frame, "BORDER", 0.45, 0.33, 0.21, 0.65)
    divider:SetPoint("BOTTOMLEFT", trash, "TOPLEFT", 0, 2)
    divider:SetPoint("BOTTOMRIGHT", trash, "TOPRIGHT", 0, 2)
    divider:SetHeight(1)

    self.scroll, self.child = Widgets.Scroll(frame, "FoldersScroll")
    self.scroll:SetPoint("TOPLEFT", 3, -5)
    self.scroll:SetPoint("BOTTOMRIGHT", trash, "TOPRIGHT", -13, 6)
    self.scroll.scrollBarHideable = true
    frame:SetScript("OnHide", function() self:CancelDrag() end)
    return self
end
