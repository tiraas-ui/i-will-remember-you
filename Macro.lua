local _, A = ...
local Macro = {}
A.Macro = Macro

local baseName = "IWRY Report"
local command = "/iwry report @player"
local icon = "Interface\\Icons\\INV_Scroll_03"
local frame = CreateFrame("Frame")
local status = "The report macro will be checked at login."

local function result(ready, message)
    status = message
    return ready, message
end

local function readyMessage(name, scope)
    return result(true, scope .. " macro '" .. name .. "' is ready in /macro.")
end

-- The game stores character macros after the account section, even when the
-- account section is partly empty. A renamed report macro is still usable.
local function inspect(first, count, names)
    for index = first, first + count - 1 do
        local name, _, body = GetMacroInfo(index)
        if name then
            names[name:lower()] = true
            if type(body) == "string" and body:match("^%s*(.-)%s*$") == command then
                return name
            end
        end
    end
end

local function freeName(names)
    local name, suffix = baseName, 1
    while names[name:lower()] or (GetMacroIndexByName and (GetMacroIndexByName(name) or 0) > 0) do
        suffix = suffix + 1
        name = baseName .. " " .. suffix
    end
    return name
end

local function create(name, character)
    local ok, index = pcall(CreateMacro, name, icon, command, character)
    if not ok or type(index) ~= "number" or index <= 0 then return false end
    local createdName, _, body = GetMacroInfo(index)
    return createdName == name and type(body) == "string" and body:match("^%s*(.-)%s*$") == command
end

function Macro.Ensure()
    if not (GetNumMacros and GetMacroInfo and CreateMacro) then
        return result(false, "This client did not expose its macro list. Use " .. command .. " in chat.")
    end
    local accountCount, characterCount = GetNumMacros()
    if type(accountCount) ~= "number" or type(characterCount) ~= "number" then
        return result(false, "The macro list is loading. Try /iwry macro again.")
    end
    local limits = Constants and Constants.MacroConsts
    local accountLimit = MAX_ACCOUNT_MACROS or (limits and limits.MAX_ACCOUNT_MACROS) or 120
    local characterLimit = MAX_CHARACTER_MACROS or (limits and limits.MAX_CHARACTER_MACROS) or 30
    local names = {}
    local name = inspect(1, accountCount, names)
    if name then return readyMessage(name, "General") end
    name = inspect(accountLimit + 1, characterCount, names)
    if name then return readyMessage(name, "Character") end

    if accountCount >= accountLimit and characterCount >= characterLimit then
        return result(false, "Both macro lists are full. Free a slot in /macro, then run /iwry macro.")
    end
    if InCombatLockdown and InCombatLockdown() then
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return result(false, "The report macro will be created when combat ends.")
    end
    name = freeName(names)
    if accountCount < accountLimit and create(name, nil) then return readyMessage(name, "General") end
    if characterCount < characterLimit and create(name, true) then return readyMessage(name, "Character") end
    return result(false, "WoW could not create the report macro. Open /macro and retry /iwry macro.")
end

function Macro.Status()
    return status
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent(event)
    local ready, message = Macro.Ensure()
    if event == "PLAYER_REGEN_ENABLED" or not ready then
        print("|cffe4be7cI Will Remember You|r   " .. message)
    end
end)
