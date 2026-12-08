local addonName, ns = ...

local DEFAULT_KEY = "CTRL-N"
local BINDING = "AZEROTHFIELDNOTES_TOGGLE"
local events = CreateFrame("Frame")
local store, notebook, tracking, tracker, defaultActive

local STARTER_NOTE = [[
# Elwynn Field Journal
*Sample entry from the roads around Goldshire.*

## Route
1. Leave **Goldshire** by the eastern road.
2. Follow *Crystal Lake* and scout these landmarks:
   - The old bridge
   - The murloc camp

## Pack before departure
- [x] Fill the water flask
- [ ] Bring a spare torch

> The innkeeper says to ~~take the shortcut~~ stay on the road.

---

### Supplies
| Item | Packed |
| --- | ---: |
| Bread | 2 |
| Torches | 1 |

Camp marker: `ELWYNN-02`\
Return before dusk &rarr; Goldshire Inn.
A \*star\* on the map marks the rendezvous.

~~~text
Camp: Goldshire Inn
Watch: East road
~~~

![Scout's map](Interface/Icons/INV_Misc_Map_01)

More about Azeroth at [World of Warcraft][wow].
https://worldofwarcraft.blizzard.com/

[wow]: https://worldofwarcraft.blizzard.com/
]]

BINDING_HEADER_AZEROTHFIELDNOTES = "Azeroth Field Notes"
BINDING_NAME_AZEROTHFIELDNOTES_TOGGLE = "Toggle Azeroth Field Notes"

local function UpdateShortcut()
    if InCombatLockdown() then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local current = GetBindingAction(DEFAULT_KEY) or ""
    local active = GetBindingAction(DEFAULT_KEY, true) or ""
    local isFree = current == "" and (active == "" or (defaultActive and active == BINDING))
    local useDefault = not GetBindingKey(BINDING) and isFree
    if useDefault == defaultActive then
        return
    end
    defaultActive = useDefault
    if useDefault then
        SetOverrideBinding(events, false, DEFAULT_KEY, BINDING)
    else
        ClearOverrideBindings(events)
    end
end

local function GetNotebook()
    notebook = notebook or ns.Notebook.New(store, tracking, tracker)
    return notebook
end

function AzerothFieldNotes_Toggle()
    GetNotebook():Toggle()
end

local function LoadCharacter()
    if store:SetCharacter(UnitGUID("player")) then
        events:UnregisterEvent("PLAYER_ENTERING_WORLD")
        if tracking then
            tracking:Notify()
        end
        if notebook then
            notebook:FoldersChanged()
        end
    end
end

SLASH_AZEROTHFIELDNOTES1 = "/fieldnotes"
SLASH_AZEROTHFIELDNOTES2 = "/afn"
SLASH_AZEROTHFIELDNOTES3 = "/fn"
SlashCmdList.AZEROTHFIELDNOTES = AzerothFieldNotes_Toggle

events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, loaded)
    if event == "ADDON_LOADED" then
        if loaded == addonName then
            self:UnregisterEvent("ADDON_LOADED")
            local savedData = AzerothFieldNotesDB
            store = ns.Store.Open(savedData, time)
            if savedData == nil then
                store:Write(store:Create(), STARTER_NOTE)
            end
            AzerothFieldNotesDB = store.data
            ns.Settings.RegisterNative(store.data.settings, function(key)
                if notebook then
                    notebook:SettingChanged(key)
                end
            end)
            self:RegisterEvent("PLAYER_ENTERING_WORLD")
            LoadCharacter()
            tracking = ns.Tracking.New(store)
            tracker = ns.ObjectiveTracker.New(tracking, function(noteID, checklistID)
                GetNotebook():OpenChecklist(noteID, checklistID)
            end, function(note)
                if notebook then
                    notebook:TrackedTaskChanged(note)
                end
            end)
            self:RegisterEvent("PLAYER_LOGIN")
            self:RegisterEvent("UPDATE_BINDINGS")
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        LoadCharacter()
    else
        if event == "PLAYER_LOGIN" then
            LoadCharacter()
        end
        UpdateShortcut()
    end
end)
