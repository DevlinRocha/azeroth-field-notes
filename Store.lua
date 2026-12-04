local _, ns = ...

local Store = {}
Store.__index = Store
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

function Store.Open(data, clock)
    data = type(data) == "table" and data or {}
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
    data.version = 2
    return setmetatable({ data = data, clock = clock, summaries = {} }, Store)
end

function Store:Get(id)
    return id and self.data.notes[id]
end

function Store:Create()
    local id = self.data.nextID
    local note = { id = id, body = "", updated = self.clock(), pinned = false }
    self.data.nextID = id + 1
    self.data.notes[id] = note
    return note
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

function Store:List(inTrash, query)
    local Fold = ns.Unicode.Fold
    query = Fold(Trim(query))
    local results = {}
    for _, note in pairs(self.data.notes) do
        if (note.deleted ~= nil) == inTrash then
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
