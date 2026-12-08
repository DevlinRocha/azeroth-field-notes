local _, ns = ...

local ACTION = "AZEROTHFIELDNOTES_TOGGLE"
local DEFAULT_KEY = "CTRL-N"
local Shortcut = { action = ACTION }
ns.Shortcut = Shortcut

local function Context()
    return C_KeyBindings.GetBindingContextForAction(ACTION)
end

local function KeyInUse(key, context)
    return (GetBindingAction(key, nil, context) or "") ~= ""
        or (GetBindingAction(key, true, context) or "") ~= ""
end

function Shortcut.GetKeys()
    return GetBindingKey(ACTION, nil, Context())
end

function Shortcut.InitializeDefault(data)
    if InCombatLockdown() then
        return false
    end
    local bindingSet = GetCurrentBindingSet()
    local scope = bindingSet == Enum.BindingSet.Account and "account" or UnitGUID("player")
    if not scope then
        return false
    end
    local initialized = type(data.shortcutInitialized) == "table" and data.shortcutInitialized or {}
    data.shortcutInitialized = initialized
    if initialized[scope] then
        return true
    end
    -- Mark this set before SetBinding can fire UPDATE_BINDINGS.
    initialized[scope] = true
    local context = Context()
    if not Shortcut.GetKeys() and not KeyInUse(DEFAULT_KEY, context) then
        if SetBinding(DEFAULT_KEY, ACTION, context) then
            SaveBindings(bindingSet)
        else
            initialized[scope] = nil
        end
    end
    return true
end

local function ReplaceKeys(context, first, current, desired)
    for index = first, #current do
        if not SetBinding(current[index], nil, context) then
            return false
        end
    end
    for index = first, #desired do
        if not SetBinding(desired[index], ACTION, context) then
            return false
        end
    end
    return true
end

function Shortcut.SetKey(slot, key)
    if InCombatLockdown() then
        return false, "Shortcuts can be changed out of combat."
    end

    local previous = { Shortcut.GetKeys() }
    slot = math.min(slot, #previous + 1)
    if key == previous[slot] then
        return true
    end
    local context = Context()
    if key and KeyInUse(key, context) then
        return false, "That shortcut is already in use."
    end

    local desired = { unpack(previous) }
    if key then
        desired[slot] = key
    else
        table.remove(desired, slot)
    end
    if not ReplaceKeys(context, slot, previous, desired) then
        ReplaceKeys(context, slot, { Shortcut.GetKeys() }, previous)
        return false, "WoW could not change that shortcut."
    end
    SaveBindings(GetCurrentBindingSet())
    return true
end
