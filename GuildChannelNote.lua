local _, A = ...
local D, N = A.Data, {}
A.GuildChannelNote = N

local knownScope, lastScope, awaitingRoster, joining
local WAITING = "Waiting for a fresh guild roster. Try again after it loads."
local function readable(value)
    return not (issecretvalue and issecretvalue(value))
end
local function scope()
    local ok, key, _, reason = pcall(D.GuildKey)
    if not ok or not readable(key) then return nil, "Your guild information is unavailable." end
    if knownScope and key ~= lastScope then awaitingRoster = true end
    knownScope, lastScope = true, key
    return key, reason
end

-- Roster rows do not carry a guild ID. A changed guild must receive its
-- roster event before a previous guild's cached rows can be considered.
function N.RosterUpdated()
    scope()
    awaitingRoster = false
end

local function noteCode(note)
    if not readable(note) or type(note) ~= "string" or #note > 64 then return end
    if note:find("[^%x %-]") then return end
    local code = note:gsub("[ %-]", ""):upper()
    if #code == 16 and code:match("^[0-9A-F]+$") then return code end
end

function N.Find()
    local guild, reason = scope()
    if not guild then return nil, reason or "Join an in-game guild before using its note." end
    if awaitingRoster then return nil, WAITING end
    if type(IsInGuild) == "function" then
        local ok, member = pcall(IsInGuild)
        if not ok or not readable(member) or member ~= true then return nil, "Your guild information is unavailable." end
    end
    if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then
        return nil, "Guild roster notes are unavailable on this client."
    end
    -- Older clients accept an include-offline argument. Newer clients ignore
    -- it and already return the total. Never change the user's roster filter.
    local ok, count = pcall(GetNumGuildMembers, true)
    if not ok then ok, count = pcall(GetNumGuildMembers) end
    if not ok or not readable(count) or type(count) ~= "number" or count < 0 or count > 10000 or count ~= math.floor(count) then
        return nil, "The guild roster is unavailable. Try again after it loads."
    end
    if count == 0 then return nil, WAITING end
    local found, code = 0, nil
    for index = 1, count do
        -- Capture only the public note (return 7), never the officer note.
        local success, name, _, _, _, _, _, note = pcall(GetGuildRosterInfo, index)
        if not success or not readable(name) or type(name) ~= "string" then return nil, WAITING end
        local full = D.FullName(name)
        if not full then return nil, WAITING end
        local character = full:match("^([^%-]+)") or full
        local surname = character:match("%s+([^%s]+)$")
        if surname and surname:lower() == "member" then
            found = found + 1
            local candidate = noteCode(note)
            if candidate then
                if code and candidate ~= code then return nil, "Members with the surname Member have conflicting guild codes. Choose a channel manually." end
                code = candidate
            end
        end
    end
    if scope() ~= guild or awaitingRoster then return nil, WAITING end
    if found == 0 then return nil, "No character with the surname Member was found in the loaded guild roster." end
    if not code then return nil, "No Member character has a valid public note. Use only a 16-character guild code, with optional spaces or hyphens." end
    return code, "Guild channel code found in a Member character's public note."
end

function N.TryJoin()
    scope()
    if joining then return false, "Guild channel setup is already in progress." end
    local allowed, reason = D.CanAutoJoin()
    if not allowed then return false, reason end
    local code, message = N.Find()
    if not code then return false, message end
    -- Recheck immediately before the write: discovery never replaces a
    -- channel chosen manually, nor a channel deliberately left previously.
    allowed, reason = D.CanAutoJoin()
    if not allowed then return false, reason end
    joining = true
    local ok, joined, failure = pcall(D.Join, code)
    joining = false
    if not ok then return false, "The guild channel could not be joined." end
    return joined == true, failure or (joined and "Joined the channel from the guild's public note." or "The guild channel could not be joined.")
end
