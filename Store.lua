local _, ns = ...

local Store = {}
Store.__index = Store
Store.UNFILED = 0
ns.Store = Store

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

local function LoadFolders(data)
    local folders = type(data.folders) == "table" and data.folders or {}
    local nextID = math.max(1, math.floor(tonumber(data.nextFolderID) or 1))
    for id, folder in pairs(folders) do
        if type(id) ~= "number" or id < 1 or id % 1 ~= 0 or type(folder) ~= "table"
            or type(folder.name) ~= "string" or not folder.name:find("%S") then
            folders[id] = nil
        else
            folder.id = id
            nextID = math.max(nextID, id + 1)
        end
    end
    for id, folder in pairs(folders) do
        if not folders[folder.parentID] or InFolder(folders, folder.parentID, id) then
            folder.parentID = nil
        end
    end
    data.folders, data.nextFolderID = folders, nextID
end

function Store.Open(data, clock)
    data = type(data) == "table" and data or {}
    LoadFolders(data)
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
    data.version = 3
    return setmetatable({ data = data, clock = clock, summaries = {} }, Store)
end

function Store:Get(id)
    return id and self.data.notes[id]
end

function Store:Create(folderID)
    local id = self.data.nextID
    local note = { id = id, body = "", updated = self.clock(), pinned = false, folderID = self:GetFolder(folderID) and folderID }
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
    return id and self.data.folders[id]
end

function Store:FolderTree()
    local children, names = {}, {}
    for id, folder in pairs(self.data.folders) do
        local parent = folder.parentID or Store.UNFILED
        children[parent] = children[parent] or {}
        table.insert(children[parent], folder)
        names[id] = ns.Unicode.Fold(folder.name)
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
    return #names > 0 and table.concat(names, " › ") or "Unfiled"
end

local function NameInUse(store, name, parentID, except)
    local folded = ns.Unicode.Fold(name)
    for _, folder in pairs(store.data.folders) do
        if folder ~= except and folder.parentID == parentID and ns.Unicode.Fold(folder.name) == folded then
            return true
        end
    end
    return false
end

function Store:SaveFolder(name, parentID, folder)
    if folder then
        if self:GetFolder(folder.id) ~= folder then
            return nil, "This folder is no longer available."
        end
        parentID = folder.parentID
    elseif parentID and not self:GetFolder(parentID) then
        return nil, "The parent folder is no longer available."
    end
    name = Trim(name)
    if name == "" or name:find("%c") then
        return nil, "Enter a folder name."
    end
    if NameInUse(self, name, parentID, folder) then
        return nil, "That name is already in use at this level."
    end
    if not folder then
        local id = self.data.nextFolderID
        folder = { id = id, parentID = parentID }
        self.data.nextFolderID = id + 1
        self.data.folders[id] = folder
    end
    folder.name = name
    return folder
end

function Store:CanMoveFolder(folder, parentID)
    return self:GetFolder(folder.id) == folder and parentID ~= folder.parentID
        and (not parentID or self:GetFolder(parentID) ~= nil)
        and not InFolder(self.data.folders, parentID, folder.id)
        and not NameInUse(self, folder.name, parentID, folder)
end

function Store:MoveFolder(folder, parentID)
    if self:CanMoveFolder(folder, parentID) then
        folder.parentID = parentID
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
    if self:GetFolder(folder.id) ~= folder then
        return
    end
    local removed = {}
    for id in pairs(self.data.folders) do
        if InFolder(self.data.folders, id, folder.id) then
            removed[id] = true
        end
    end
    for id in pairs(removed) do
        self.data.folders[id] = nil
        self.data.collapsedFolders[id] = nil
    end
    for _, note in pairs(self.data.notes) do
        if removed[note.folderID] then
            note.folderID = nil
            if not note.deleted then
                self:Trash(note)
            end
        end
    end
    return true
end

function Store:Write(note, body)
    if note.deleted or note.body == body then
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
    if not note.deleted then
        note.pinned = not note.pinned
    end
end

function Store:Trash(note)
    note.deleted = self.clock()
    self:Notify(note)
end

function Store:Restore(note)
    note.deleted = nil
    self:Notify(note)
end

function Store:Remove(note)
    if note.deleted then
        self.data.notes[note.id] = nil
        self.summaries[note.id] = nil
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

function Store:List(inTrash, query, folderID)
    local Fold = ns.Unicode.Fold
    query = Fold(Trim(query))
    local results = {}
    for _, note in pairs(self.data.notes) do
        if (note.deleted ~= nil) == inTrash and (not folderID or (note.folderID or Store.UNFILED) == folderID) then
            local matches = query == "" or Fold(note.body):find(query, 1, true)
            if not matches then
                local title = self:Summary(note)
                matches = Fold(title):find(query, 1, true)
            end
            if matches then
                results[#results + 1] = note
            end
        end
    end
    table.sort(results, RecentFirst)
    return results
end
