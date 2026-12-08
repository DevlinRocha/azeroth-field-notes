local _, ns = ...

local Tracker = {}
Tracker.__index = Tracker
ns.ObjectiveTracker = Tracker

local COMPLETION_DELAY = 1.25
local COMPLETION_FADE = 0.25

local function ChecklistHeader(row)
    local complete = 0
    for _, task in ipairs(row.tasks) do
        complete = complete + (task.checked and 1 or 0)
    end
    return ns.Widgets.Literal(("%s (%d/%d)"):format(row.title, complete, #row.tasks))
end

local function TaskColor(task)
    local colors = OBJECTIVE_TRACKER_COLOR
    return colors and colors[task.checked and "Complete" or "Normal"]
end

local function ShowTaskTooltip(check)
    if check.task then
        GameTooltip:SetOwner(check, "ANCHOR_LEFT")
        GameTooltip:SetText(check.task.checked and "Mark incomplete" or "Mark complete")
        GameTooltip:Show()
    end
end

local function HideTaskTooltip(check)
    if GameTooltip:IsOwned(check) then
        GameTooltip:Hide()
    end
end

local function SyncTaskCheck(check)
    check:SetChecked(check.task.checked)
    if GameTooltip:IsOwned(check) then
        ShowTaskTooltip(check)
    end
end

local function ResetCompletion(line)
    if line.completionElapsed then
        line.completionElapsed = nil
        line:SetScript("OnUpdate", nil)
        line:SetAlpha(1)
    end
end

local function UpdateCompletion(line, elapsed)
    local check = line.TaskCheck
    local tracker = check.tracker
    if not tracker.preferences.hideCompletedTrackerItems then
        ResetCompletion(line)
        return
    end
    -- Keep the row visible while it can be undone or the tracker cannot relayout.
    if line:IsMouseOver() or check:IsMouseOver() or InCombatLockdown() then
        if line.completionElapsed > COMPLETION_DELAY then
            line:SetAlpha(1)
        end
        line.completionElapsed = 0
        return
    end

    line.completionElapsed = line.completionElapsed + elapsed
    if line.completionElapsed > COMPLETION_DELAY then
        local alpha = math.max(0, 1 - (line.completionElapsed - COMPLETION_DELAY) / COMPLETION_FADE)
        line:SetAlpha(alpha)
        if alpha == 0 then
            line:SetScript("OnUpdate", nil)
            tracker:QueueRefresh(0)
        end
    end
end

local function ReleaseTaskLine(line)
    ResetCompletion(line)
    line.TaskCheck.row, line.TaskCheck.task = nil, nil
end

local function ClickTaskCheck(check)
    check.tracker:ClickTask(check)
end

local function BindTaskCheck(tracker, line, row, task)
    local check = line.TaskCheck
    if not check.tracker then
        check.tracker = tracker
        check:RegisterForClicks("LeftButtonUp")
        check:SetScript("OnClick", ClickTaskCheck)
        check:SetScript("OnEnter", ShowTaskTooltip)
        check:SetScript("OnLeave", HideTaskTooltip)
        check:SetScript("OnHide", HideTaskTooltip)
        line.OnFree = ReleaseTaskLine
    end
    check.row, check.task = row, task
    SyncTaskCheck(check)
end

local function IsWaitingToHide(line, row, task)
    -- A refresh reparses tasks. Match the same item by its note snapshot and offset.
    return line and line.completionElapsed and line.completionElapsed < COMPLETION_DELAY + COMPLETION_FADE
        and line.TaskCheck.row.source == row.source and line.TaskCheck.task.offset == task.offset
end

local function AddChecklist(tracker, module, row)
    local block = module:GetBlock(row.id)
    block.fieldNoteID = row.noteID
    block:SetHeader(ChecklistHeader(row))

    if not module:IsCollapsed() then
        local hideCompleted = tracker.preferences.hideCompletedTrackerItems
        for index, task in ipairs(row.tasks) do
            local shouldHide = hideCompleted and task.checked
            local waitingToHide = shouldHide and IsWaitingToHide(block:GetExistingLine(index), row, task)
            if not shouldHide or waitingToHide then
                local height, lastRegion = block.height, block.lastRegion
                local line = block:AddObjective(index, ns.Widgets.Literal(task.text), nil, false,
                    OBJECTIVE_DASH_STYLE_HIDE_AND_COLLAPSE, TaskColor(task))
                if not module:CanFitBlock(block) then
                    block:FreeLine(line)
                    block.height, block.lastRegion = height, lastRegion
                    break
                end
                if not waitingToHide then
                    ResetCompletion(line)
                end
                BindTaskCheck(tracker, line, row, task)
            end
        end
    end
    return module:LayoutBlock(block)
end

local function UpdateSnapshot(rows, note, before, offset, checked)
    for _, row in ipairs(rows) do
        if row.noteID == note.id and row.source == before then
            row.source = note.body
            for _, task in ipairs(row.tasks) do
                if task.offset == offset then
                    task.checked = checked
                    break
                end
            end
        end
    end
end

function Tracker:ClickTask(check)
    local row, task = check.row, check.task
    if not row then
        return
    end
    local before = row.source
    local note, checked = self.tracking:ToggleTask(row, task)
    if not note then
        SyncTaskCheck(check)
        self:QueueRefresh(0)
        return
    end

    -- This change replaces one byte, so the other displayed task offsets stay valid.
    UpdateSnapshot(self.displayedRows, note, before, task.offset, checked)
    if self.rows ~= self.displayedRows then
        UpdateSnapshot(self.rows, note, before, task.offset, checked)
    end
    SyncTaskCheck(check)
    local line = check:GetParent()
    if checked and self.preferences.hideCompletedTrackerItems then
        line.completionElapsed = 0
        line:SetScript("OnUpdate", UpdateCompletion)
    else
        ResetCompletion(line)
    end
    local color = TaskColor(task)
    if color then
        line.Text:SetTextColor(color.r, color.g, color.b)
        line.Text.colorStyle = color
    end
    line.parentBlock.HeaderText:SetText(ChecklistHeader(row))
    self.taskChanged(note)
end

function Tracker:IsAvailable()
    return ObjectiveTrackerFrame ~= nil and type(ObjectiveTrackerFrame.HasModule) == "function"
        and ObjectiveTrackerManager ~= nil and type(ObjectiveTrackerManager.SetModuleContainer) == "function"
end

function Tracker:Refresh()
    if InCombatLockdown() then
        self.events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self.events:UnregisterEvent("PLAYER_REGEN_ENABLED")

    if not self:IsAvailable() then
        return
    end
    local manager, container = ObjectiveTrackerManager, ObjectiveTrackerFrame
    if not manager.containers[container] then
        return
    end

    self.rows = self.tracking:Rows()
    if not self.module then
        if #self.rows == 0 then
            return
        end
        local module = CreateFrame("Frame", "AzerothFieldNotesObjectiveTracker", container, "ObjectiveTrackerModuleTemplate")
        module:SetHeader("Field Notes")
        module.lineTemplate = "AzerothFieldNotesObjectiveLineTemplate"
        -- Append to the native module order; earlier objectives keep their space.
        module.uiOrder = 1000
        module.LayoutContents = function(nativeModule)
            self.displayedRows = self.rows
            for _, row in ipairs(self.rows) do
                if not AddChecklist(self, nativeModule, row) then
                    return
                end
            end
        end
        module.OnBlockHeaderClick = function(_, block, mouseButton)
            if mouseButton ~= "RightButton" then
                self.openChecklist(block.fieldNoteID, block.id)
            end
        end
        self.module = module
    end

    if not container:HasModule(self.module) then
        manager:SetModuleContainer(self.module, container)
    end
    self.module:MarkDirty()
end

function Tracker:QueueRefresh(delay)
    if self.pending then
        return
    end
    self.pending = true
    C_Timer.After(delay, function()
        self.pending = false
        self:Refresh()
    end)
end

function Tracker.New(tracking, preferences, openChecklist, taskChanged)
    local self = setmetatable({
        tracking = tracking, preferences = preferences, openChecklist = openChecklist, taskChanged = taskChanged,
        rows = {}, events = CreateFrame("Frame"),
    }, Tracker)
    self.events:RegisterEvent("PLAYER_ENTERING_WORLD")
    self.events:SetScript("OnEvent", function() self:QueueRefresh(0) end)
    tracking.onChanged = function() self:QueueRefresh(0.15) end
    self:QueueRefresh(0)
    return self
end
