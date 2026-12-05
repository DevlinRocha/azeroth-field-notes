local _, ns = ...

local Tracking = {}
Tracking.__index = Tracking
ns.Tracking = Tracking

local function SharedEdges(before, after)
    local limit = math.min(#before, #after)
    local prefix, suffix = 0, 0
    while prefix < limit and before:byte(prefix + 1) == after:byte(prefix + 1) do
        prefix = prefix + 1
    end
    while suffix < limit and before:byte(#before - suffix) == after:byte(#after - suffix) do
        suffix = suffix + 1
    end
    -- A repeated list prefix can match both sides of an insertion or deletion.
    -- Give overlapping bytes to the longer unchanged span.
    if prefix + suffix > limit then
        if prefix >= suffix then
            suffix = limit - prefix
        else
            prefix = limit - suffix
        end
    end
    return prefix, #before - suffix, #after - #before
end

local function ShiftAnchors(tracked, before, after)
    local prefix, oldEnd, delta = SharedEdges(before, after)
    for id, anchors in pairs(tracked) do
        local shifted = {}
        for _, position in ipairs(anchors) do
            if type(position) == "number" and (position <= prefix or position > oldEnd) then
                shifted[#shifted + 1] = position > oldEnd and position + delta or position
            end
        end
        tracked[id] = shifted
    end
end

local function AttachTrackedGroups(tracked, byAnchor)
    local ids = {}
    for id in pairs(tracked) do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local votes, best, bestCount = {}, nil, 0
        for _, position in ipairs(tracked[id]) do
            local group = byAnchor[position]
            if group and not group.trackID then
                local count = (votes[group] or 0) + 1
                votes[group] = count
                if count > bestCount then
                    best, bestCount = group, count
                end
            end
        end
        if best then
            best.trackID = id
        end
        tracked[id] = best and best.anchors or nil
    end
end

function Tracking.New(store)
    local self = setmetatable({ store = store, notes = {}, cache = {} }, Tracking)
    local nextID = math.max(1, math.floor(tonumber(store.data.nextChecklistID) or 1))
    for id, note in pairs(store.data.notes) do
        if type(note.trackedChecklists) == "table" then
            for trackID, anchors in pairs(note.trackedChecklists) do
                if type(trackID) ~= "number" or type(anchors) ~= "table" then
                    note.trackedChecklists[trackID] = nil
                else
                    nextID = math.max(nextID, trackID + 1)
                end
            end
            if next(note.trackedChecklists) then
                self.notes[id] = note
            else
                note.trackedChecklists = nil
            end
        else
            note.trackedChecklists = nil
        end
    end
    store.data.nextChecklistID = nextID
    store.onNoteChanged = function(note, previous) self:OnNoteChanged(note, previous) end
    return self
end

function Tracking:Read(note)
    local cached = self.cache[note.id]
    if cached and cached.body == note.body then
        return cached.document, cached.groups
    end
    local document = ns.Markdown.Parse(note.body)
    local groups, byAnchor = ns.Checklists.Index(document, self.store:Summary(note))
    local tracked = note.trackedChecklists
    if tracked then
        AttachTrackedGroups(tracked, byAnchor)
        if next(tracked) then
            self.cache[note.id] = { body = note.body, document = document, groups = groups }
        else
            note.trackedChecklists = nil
            self.notes[note.id] = nil
            self.cache[note.id] = nil
        end
    end
    return document, groups
end

function Tracking:Notify()
    if self.onChanged then
        self.onChanged()
    end
end

function Tracking:OnNoteChanged(note, previous)
    if not self.notes[note.id] then
        return
    end
    self.cache[note.id] = nil
    if self.store:Get(note.id) ~= note then
        self.notes[note.id] = nil
    elseif previous then
        ShiftAnchors(note.trackedChecklists, previous, note.body)
    end
    self:Notify()
end

function Tracking:Toggle(note, source, group)
    if not note or note.deleted or self.store:Get(note.id) ~= note or note.body ~= source then
        return false
    end

    local tracked = note.trackedChecklists or {}
    if group.trackID and tracked[group.trackID] then
        tracked[group.trackID] = nil
        group.trackID = nil
    else
        local id = self.store.data.nextChecklistID
        self.store.data.nextChecklistID = id + 1
        tracked[id] = group.anchors
        group.trackID = id
    end
    note.trackedChecklists = next(tracked) and tracked or nil
    self.notes[note.id] = note.trackedChecklists and note or nil
    self.cache[note.id] = nil
    self:Notify()
    return true
end

function Tracking:ToggleTask(row, task)
    local note = self.store:Get(row.noteID)
    if not note or note.deleted or note.body ~= row.source
        or not note.trackedChecklists or not note.trackedChecklists[row.id] then
        return
    end
    local body, checked = ns.Markdown.ToggleTask(note.body, task.offset)
    if body then
        self.store:Write(note, body)
        return note, checked
    end
end

function Tracking:Rows()
    local rows = {}
    for id, note in pairs(self.notes) do
        if not note.deleted and self.store:Get(id) == note then
            local _, groups = self:Read(note)
            for _, group in ipairs(groups) do
                if group.trackID then
                    rows[#rows + 1] = {
                        id = group.trackID, noteID = note.id, title = group.title, tasks = group.tasks, source = note.body,
                    }
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.id < b.id end)
    return rows
end
