local _, ns = ...

local Store = {}
Store.__index = Store
Store.UNFILED = 0
Store.DEFAULT_FOLDER_NAME = "Notes"
Store.ACCOUNT = "account"
ns.Store = Store

local READER_SIZE = {
    key = "readerSize", label = "Reader text size", default = "standard",
    tooltip = "Choose the text size when reading a note.",
    options = {
        { value = "small", label = "Small", size = 12 },
        { value = "standard", label = "Default", size = 14 },
        { value = "large", label = "Large", size = 17 },
    },
}

Store.PREFERENCES = {
    READER_SIZE,
    {
        key = "noteSort", label = "Note sort order", default = "recent",
        tooltip = "Choose how notes are sorted within folders and search results. Pinned notes appear first.",
        options = {
            { value = "recent", label = "Last Edited" },
            { value = "title", label = "Title (A–Z)" },
        },
    },
    {
        key = "hideCompletedTrackerItems", label = "Hide completed items in Objectives", default = true,
        tooltip = "Hide checked items from tracked checklists in the Objectives tracker.",
    },
}

local function FindOption(definition, value)
    for _, option in ipairs(definition.options) do
        if option.value == value then
            return option
        end
    end
end

function Store.ReaderTextSize(value)
    return (FindOption(READER_SIZE, value) or FindOption(READER_SIZE, READER_SIZE.default)).size
end

local RECOVERED_NOTES = "Recovered Notes"

-- EditBox uses doubled pipes and backslashes. Store note bodies as Markdown.
function Store.EncodeEditorText(text)
    return (text:gsub("[|\\]", "%0%0"))
end

function Store.DecodeEditorText(text, removed)
    return (text:gsub("()([|\\])%2", function(position, char)
        if removed then
            removed[#removed + 1] = position + 1
        end
        return char
    end))
end

local function DecodePosition(position, removed)
    local first, last = 1, #removed + 1
    while first < last do
        local middle = math.floor((first + last) / 2)
        if removed[middle] < position then
            first = middle + 1
        else
            last = middle
        end
    end
    return position - (first - 1)
end

local function MigrateEditorText(note)
    local tracked = note.trackedChecklists
    local removed = type(tracked) == "table" and {}
    note.body = Store.DecodeEditorText(note.body, removed)
    if removed and #removed > 0 then
        -- Tracking anchors are byte positions in the saved note body.
        for _, anchors in pairs(tracked) do
            if type(anchors) == "table" then
                for index, position in ipairs(anchors) do
                    if type(position) == "number" then
                        anchors[index] = DecodePosition(position, removed)
                    end
                end
            end
        end
    end
end

local function Trim(text)
    return (text:match("^%s*(.-)%s*$"))
end

local function InFolder(folders, folderID, ancestorID)
    local seen = {}
    while folderID and not seen[folderID] do
        if folderID == ancestorID then
            return true
        end
        seen[folderID] = true
        local folder = folders[folderID]
        folderID = folder and folder.parentID
    end
    return false
end

-- The root owns the entire branch. Moving a folder changes its descendants' visibility too.
local function FolderScope(folders, id)
    local folder = folders[id]
    while folder and folder.parentID do
        folder = folders[folder.parentID]
    end
    return folder and folder.scopeID or Store.ACCOUNT
end

local function FindSibling(data, name, parentID, scopeID, except)
    local folded = ns.Unicode.Fold(name)
    for _, folder in pairs(data.folders) do
        if folder ~= except and not folder.deleted and not folder.unfiled and folder.parentID == parentID
            and (parentID or folder.scopeID == scopeID) and ns.Unicode.Fold(folder.name) == folded then
            return folder
        end
    end
end

local function NewFolder(data, name, parentID, scopeID)
    local id = data.nextFolderID
    local folder = { id = id, name = name, parentID = parentID }
    if not parentID then
        folder.scopeID = scopeID
    end
    data.nextFolderID = id + 1
    data.folders[id] = folder
    return folder
end

local function RecoveryFolder(data, scopeID)
    return FindSibling(data, RECOVERED_NOTES, nil, scopeID) or NewFolder(data, RECOVERED_NOTES, nil, scopeID)
end

local function LoadFolders(data)
    local folders = type(data.folders) == "table" and data.folders or {}
    local nextID = math.max(1, math.floor(tonumber(data.nextFolderID) or 1))
    for id, folder in pairs(folders) do
        if type(id) ~= "number" or id < 1 or id % 1 ~= 0 or type(folder) ~= "table"
            or type(folder.name) ~= "string" or not folder.name:find("%S") then
            folders[id] = nil
        else
            folder.id = id
            folder.deleted = folder.deleted == true or nil
            folder.unfiled = folder.unfiled == true and not folder.deleted
                and type(folder.scopeID) == "string" and folder.scopeID ~= Store.ACCOUNT or nil
            if folder.unfiled then
                folder.name = Store.DEFAULT_FOLDER_NAME
            end
            nextID = math.max(nextID, id + 1)
        end
    end
    for id, folder in pairs(folders) do
        local parent = folders[folder.parentID]
        if folder.deleted or folder.unfiled or not parent or parent.deleted or parent.unfiled
            or InFolder(folders, folder.parentID, id) then
            folder.parentID = nil
        end
    end
    for _, folder in pairs(folders) do
        if folder.parentID then
            folder.scopeID = nil
        elseif type(folder.scopeID) ~= "string" then
            folder.scopeID = Store.ACCOUNT
        end
    end
    data.folders, data.nextFolderID = folders, nextID
end

function Store.Open(data, clock)
    data = type(data) == "table" and data or {}
    local settings = type(data.settings) == "table" and data.settings or {}
    for _, definition in ipairs(Store.PREFERENCES) do
        local value = settings[definition.key]
        if type(value) ~= type(definition.default) or (definition.options and not FindOption(definition, value)) then
            settings[definition.key] = definition.default
        end
    end
    data.settings = settings
    LoadFolders(data)
    local accountView = tonumber(data.version) == 4 and type(data.scopeViews) == "table" and data.scopeViews[Store.ACCOUNT]
    if type(accountView) == "table" then
        data.collapsedFolders = accountView.collapsedFolders
        data.lastFolderView, data.lastNote = accountView.lastFolderView, accountView.lastNote
    end
    data.scopeViews, data.lastScopes = nil, nil
    data.collapsedFolders = type(data.collapsedFolders) == "table" and data.collapsedFolders or {}
    data.notes = type(data.notes) == "table" and data.notes or {}
    local migrateEditorText = tonumber(data.version) == 1
    for id, note in pairs(data.notes) do
        if type(id) ~= "number" or type(note) ~= "table" or type(note.body) ~= "string" then
            data.notes[id] = nil
        else
            note.id = id
            note.updated = tonumber(note.updated) or 0
            note.deleted = tonumber(note.deleted)
            note.pinned = note.pinned == true
            if not data.folders[note.folderID] then
                note.folderID = nil
            end
            -- A previous development build allowed unfiled character notes.
            if type(note.scopeID) == "string" and note.scopeID ~= Store.ACCOUNT
                and FolderScope(data.folders, note.folderID) ~= note.scopeID then
                note.folderID = RecoveryFolder(data, note.scopeID).id
            end
            note.scopeID = nil
            if migrateEditorText then
                MigrateEditorText(note)
            end
        end
    end
    local nextID = math.max(1, math.floor(tonumber(data.nextID) or 1))
    for id in pairs(data.notes) do
        nextID = math.max(nextID, id + 1)
    end
    data.nextID = nextID
    data.version = 6
    local scopes = {
        { id = Store.ACCOUNT, label = "Account", visibility = "to all characters on this account" },
    }
    return setmetatable({ data = data, clock = clock, summaries = {}, scopes = scopes }, Store)
end

function Store:SetCharacter(guid)
    if type(guid) == "string" and guid ~= "" and not self.characterScopeID then
        self.characterScopeID = "character:" .. guid
        local unfiled
        for _, folder in pairs(self.data.folders) do
            if folder.scopeID == self.characterScopeID and folder.unfiled then
                unfiled = folder
                break
            end
        end
        if not unfiled then
            unfiled = NewFolder(self.data, Store.DEFAULT_FOLDER_NAME, nil, self.characterScopeID)
            unfiled.unfiled = true
        end
        self.scopes[#self.scopes + 1] = {
            id = self.characterScopeID, label = "Character", visibility = "only on this character",
            unfiledFolderID = unfiled.id,
        }
        return true
    end
end

function Store:GetScope(scopeID)
    for _, scope in ipairs(self.scopes) do
        if scope.id == scopeID then
            return scope
        end
    end
end

function Store:FolderScope(id)
    return FolderScope(self.data.folders, id)
end

function Store:Get(id)
    local note = id and self.data.notes[id]
    if note and self:GetScope(self:FolderScope(note.folderID)) then
        return note
    end
end

function Store:Create(folderID)
    if folderID and not self:GetFolder(folderID) then
        return
    end
    local id = self.data.nextID
    local note = { id = id, body = "", updated = self.clock(), pinned = false, folderID = folderID }
    self.data.nextID = id + 1
    self.data.notes[id] = note
    return note
end

function Store:Duplicate(note)
    if self:Get(note.id) == note and not note.deleted then
        local copy = self:Create(note.folderID)
        copy.body = note.body
        return copy
    end
end

function Store:GetFolder(id)
    local folder = id and self.data.folders[id]
    if folder and not folder.deleted and self:GetScope(self:FolderScope(id)) then
        return folder
    end
end

function Store:HasFolders()
    for id in pairs(self.data.folders) do
        if self:GetFolder(id) then
            return true
        end
    end
    return false
end

function Store:HasCustomFolders(scopeID)
    for _, folder in pairs(self.data.folders) do
        if folder.scopeID == scopeID and not folder.unfiled and not folder.deleted then
            return true
        end
    end
    return false
end

function Store:FolderTree()
    local children, names = {}, {}
    for id in pairs(self.data.folders) do
        local folder = self:GetFolder(id)
        if folder and not folder.unfiled then
            local parent = folder.parentID or folder.scopeID
            children[parent] = children[parent] or {}
            table.insert(children[parent], folder)
            names[id] = ns.Unicode.Fold(folder.name)
        end
    end
    for _, siblings in pairs(children) do
        table.sort(siblings, function(a, b)
            if names[a.id] == names[b.id] then
                return a.id < b.id
            end
            return names[a.id] < names[b.id]
        end)
    end
    return children
end

function Store:FolderPath(id)
    local names = {}
    local folder = self:GetFolder(id)
    while folder do
        table.insert(names, 1, folder.name)
        folder = self:GetFolder(folder.parentID)
    end
    return #names > 0 and table.concat(names, " › ") or Store.DEFAULT_FOLDER_NAME
end

function Store:RestorePath(note)
    local folder = self.data.folders[note.folderID]
    if folder and folder.deleted then
        return RECOVERED_NOTES
    end
    return self:FolderPath(note.folderID)
end

function Store:SaveFolder(name, parentID, folder, scopeID)
    if folder then
        if self:GetFolder(folder.id) ~= folder or folder.unfiled then
            return nil, "This folder is no longer available."
        end
        parentID = folder.parentID
        scopeID = self:FolderScope(folder.id)
    elseif parentID then
        local parent = self:GetFolder(parentID)
        if not parent or parent.unfiled then
            return nil, "The parent folder is no longer available."
        end
    end
    scopeID = parentID and self:FolderScope(parentID) or scopeID or Store.ACCOUNT
    if not self:GetScope(scopeID) then
        return nil, "This folder location is no longer available."
    end
    name = Trim(name)
    if name == "" or name:find("%c") then
        return nil, "Enter a folder name."
    end
    if FindSibling(self.data, name, parentID, scopeID, folder) then
        return nil, "That name is already in use at this level."
    end
    folder = folder or NewFolder(self.data, name, parentID, scopeID)
    folder.name = name
    return folder
end

function Store:CanMoveFolder(folder, parentID, scopeID)
    local currentScope = self:FolderScope(folder.id)
    local parent = self:GetFolder(parentID)
    scopeID = parent and self:FolderScope(parentID) or scopeID or currentScope
    return self:GetFolder(folder.id) == folder and not folder.unfiled
        and (parentID ~= folder.parentID or scopeID ~= currentScope)
        and self:GetScope(scopeID) ~= nil
        and (not parentID or (parent and not parent.unfiled))
        and not InFolder(self.data.folders, parentID, folder.id)
        and not FindSibling(self.data, folder.name, parentID, scopeID, folder)
end

function Store:MoveFolder(folder, parentID, scopeID)
    if self:CanMoveFolder(folder, parentID, scopeID) then
        local rootScope = scopeID or self:FolderScope(folder.id)
        folder.parentID = parentID
        folder.scopeID = not parentID and rootScope or nil
        return true
    end
end

function Store:MoveNote(note, folderID)
    if self:Get(note.id) == note and not note.deleted and note.folderID ~= folderID
        and (not folderID or self:GetFolder(folderID)) then
        note.folderID = folderID
        return true
    end
end

function Store:DeleteFolder(folder)
    if self:GetFolder(folder.id) ~= folder or folder.unfiled then
        return
    end
    local removed = {}
    local scopeID = self:FolderScope(folder.id)
    for id in pairs(self.data.folders) do
        if InFolder(self.data.folders, id, folder.id) then
            removed[id] = true
        end
    end
    local retainsTrash = false
    for _, note in pairs(self.data.notes) do
        if removed[note.folderID] then
            note.folderID = scopeID ~= Store.ACCOUNT and folder.id or nil
            retainsTrash = retainsTrash or note.folderID ~= nil
            if not note.deleted then
                self:Trash(note)
            end
        end
    end
    for id in pairs(removed) do
        self.data.collapsedFolders[id] = nil
        if not retainsTrash or id ~= folder.id then
            self.data.folders[id] = nil
        end
    end
    if retainsTrash then
        -- Keep a hidden folder for its trashed notes until the last one is restored or removed.
        folder.parentID, folder.scopeID, folder.deleted = nil, scopeID, true
    end
    return true
end

function Store:Write(note, body)
    if self:Get(note.id) ~= note or note.deleted or note.body == body then
        return
    end
    local previous = note.body
    note.body = body
    note.updated = self.clock()
    self.summaries[note.id] = nil
    self:Notify(note, previous)
end

function Store:Notify(note, previous)
    if self.onNoteChanged then
        self.onNoteChanged(note, previous)
    end
end

function Store:Pin(note)
    if self:Get(note.id) == note and not note.deleted then
        note.pinned = not note.pinned
    end
end

function Store:Trash(note)
    if self:Get(note.id) == note and not note.deleted then
        note.deleted = self.clock()
        self:Notify(note)
    end
end

local function ReleaseTrashFolder(data, folderID)
    local folder = data.folders[folderID]
    if folder and folder.deleted then
        for _, note in pairs(data.notes) do
            if note.folderID == folderID then
                return
            end
        end
        data.folders[folderID] = nil
    end
end

function Store:Restore(note)
    if self:Get(note.id) == note and note.deleted then
        local folderID = note.folderID
        local folder = self.data.folders[folderID]
        if folder and folder.deleted then
            note.folderID = RecoveryFolder(self.data, self:FolderScope(folderID)).id
            ReleaseTrashFolder(self.data, folderID)
        end
        note.deleted = nil
        self:Notify(note)
    end
end

function Store:Remove(note)
    if self:Get(note.id) == note and note.deleted then
        self.data.notes[note.id] = nil
        self.summaries[note.id] = nil
        ReleaseTrashFolder(self.data, note.folderID)
        self:Notify(note)
    end
end

local function SummaryLine(line)
    line = Trim(line):gsub("^#+%s+", ""):gsub("^>%s*", ""):gsub("^[-+*]%s+", "")
    line = line:gsub("!?(%b[])%b()", "%1"):gsub("%[([^%[%]]+)%]", "%1")
    line = line:gsub("[`*]", ""):gsub("%s+", " ")
    return Trim(line)
end

function Store:Summary(note)
    local summary = self.summaries[note.id]
    if summary then
        return summary.title, summary.excerpt
    end
    summary = {}
    for line in note.body:gmatch("[^\r\n]+") do
        local text = SummaryLine(line)
        if text ~= "" and not text:match("^[%-=_~]+$") then
            if summary.title then
                summary.excerpt = text
                break
            end
            summary.title = text
        end
    end
    summary.title = summary.title or "New Note"
    self.summaries[note.id] = summary
    return summary.title, summary.excerpt
end

local function RecentFirst(a, b)
    if a.deleted and a.deleted ~= b.deleted then
        return a.deleted > b.deleted
    end
    if not a.deleted and a.pinned ~= b.pinned then
        return a.pinned
    end
    if a.updated ~= b.updated then
        return a.updated > b.updated
    end
    return a.id > b.id
end

function Store:List(inTrash, query, folderID, scopeID)
    local Fold = ns.Unicode.Fold
    query = Fold(Trim(query))
    local results = {}
    local titles = not inTrash and self.data.settings.noteSort == "title" and {}
    for _, note in pairs(self.data.notes) do
        local scope = self:FolderScope(note.folderID)
        if (note.deleted ~= nil) == inTrash and (not folderID or (note.folderID or Store.UNFILED) == folderID)
            and (not scopeID or scope == scopeID) and self:GetScope(scope) then
            local matches = query == "" or Fold(note.body):find(query, 1, true)
            if not matches then
                local title = self:Summary(note)
                matches = Fold(title):find(query, 1, true)
            end
            if matches then
                results[#results + 1] = note
                if titles then
                    titles[note] = Fold(self:Summary(note))
                end
            end
        end
    end
    if titles then
        table.sort(results, function(a, b)
            if a.pinned == b.pinned and titles[a] ~= titles[b] then
                return titles[a] < titles[b]
            end
            return RecentFirst(a, b)
        end)
    else
        table.sort(results, RecentFirst)
    end
    return results
end
