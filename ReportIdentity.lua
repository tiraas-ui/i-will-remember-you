local _, A = ...
local D, I = A.Data, {}
A.ReportIdentity = I

local classNames = {
    DEATHKNIGHT = "Death Knight", DEMONHUNTER = "Demon Hunter", DRUID = "Druid", EVOKER = "Evoker",
    HUNTER = "Hunter", MAGE = "Mage", MONK = "Monk", PALADIN = "Paladin", PRIEST = "Priest",
    ROGUE = "Rogue", SHAMAN = "Shaman", WARLOCK = "Warlock", WARRIOR = "Warrior",
}
local roleNames = { "Tank", "Healer", "Damage" }
local roleBits = { TANK = "100", HEALER = "010", DAMAGER = "001" }

local function read(value)
    if not (issecretvalue and issecretvalue(value)) then return value end
end
local function call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b = pcall(fn, ...)
    if ok then return read(a), read(b) end
end
local function classToken(token, localized)
    token, localized = read(token), read(localized)
    if type(token) == "string" then
        token = token:upper():gsub("[%s%-]", "")
        if classNames[token] then return token end
    end
    if type(localized) == "string" then
        for key, fallback in pairs(classNames) do
            if localized == fallback or localized == (LOCALIZED_CLASS_NAMES_MALE or {})[key]
                or localized == (LOCALIZED_CLASS_NAMES_FEMALE or {})[key] then return key end
        end
    end
    return "UNKNOWN"
end
local function roles(value)
    value = read(value)
    return type(value) == "string" and #value == 3 and value:match("^[01]+$") and value or "000"
end
function I.ClassLabel(token)
    token = classToken(token)
    local label = read((LOCALIZED_CLASS_NAMES_MALE or {})[token]) or read((LOCALIZED_CLASS_NAMES_FEMALE or {})[token])
    return type(label) == "string" and label or classNames[token] or "Unknown"
end
function I.Classes()
    local result = {}
    for token in pairs(classNames) do result[#result + 1] = { token = token, label = I.ClassLabel(token) } end
    table.sort(result, function(a, b) return a.label < b.label end)
    table.insert(result, 1, { token = "UNKNOWN", label = "Unknown" })
    return result
end
function I.RolesLabel(mask)
    mask = roles(mask)
    local labels = {}
    for i, label in ipairs(roleNames) do if mask:sub(i, i) == "1" then labels[#labels + 1] = label end end
    return #labels > 0 and table.concat(labels, ", ") or "Unknown"
end

-- Only assigned combat roles are evidence. A class, raid leader, or party
-- assignment cannot tell us whether a character actually tanks or heals.
function I.FromUnit(unit)
    if call(UnitIsPlayer, unit) ~= true then return end
    if type(UnitName) ~= "function" then return end
    local ok, first, second = pcall(UnitName, unit)
    -- A hidden realm/surname cannot safely be treated as a missing one.
    if not ok or (issecretvalue and (issecretvalue(first) or issecretvalue(second)))
        or type(first) ~= "string" or first == UNKNOWN or first == UNKNOWNOBJECT then return end
    local name = D.FullName(first, second)
    if not name then return end
    local localized, token = call(UnitClass, unit)
    local role = call(UnitGroupRolesAssigned, unit)
    return { name = name, classToken = classToken(token, localized), roles = roleBits[role] or "000", source = "Current group" }
end

local function whoAPI()
    local api = C_FriendList
    if api and type(api.GetNumWhoResults) == "function" and type(api.GetWhoInfo) == "function" then
        return api.GetNumWhoResults, api.GetWhoInfo, api.SendWho, true
    end
    if type(GetNumWhoResults) == "function" and type(GetWhoInfo) == "function" then
        return GetNumWhoResults, GetWhoInfo, SendWho, false
    end
end
local function whoResult(name)
    local countFn, infoFn, _, modern = whoAPI()
    local count = call(countFn)
    if type(count) ~= "number" or count < 0 or count ~= math.floor(count) then return end
    for index = 1, math.min(count, 100) do
        local raw, localized, token
        if modern then
            local info = call(infoFn, index)
            if type(info) == "table" then raw, localized, token = read(info.fullName), read(info.classStr), read(info.filename) end
        else
            local ok, first, _, _, _, class, _, filename = pcall(infoFn, index)
            if ok then raw, localized, token = read(first), read(class), read(filename) end
        end
        local full = D.FullName(raw)
        local class = classToken(token, localized)
        if full and D.SameName(full, name) and class ~= "UNKNOWN" then
            return { name = full, classToken = class, roles = "000", source = "Who cache" }
        end
    end
end

function I.Resolve(raw)
    local result = { classToken = "UNKNOWN", roles = "000", source = "Unknown" }
    local name = D.FullName(raw)
    if not name then return result end
    result.name = name
    local teamed, observed = false, { classToken = "UNKNOWN", roles = "000" }
    local newestClass, newestRoles = -1, -1
    local function merge(info, source)
        if not info then return end
        local token, mask = classToken(info.classToken), roles(info.roles)
        if result.classToken == "UNKNOWN" and token ~= "UNKNOWN" then result.classToken, result.source = token, source end
        if result.roles == "000" and mask ~= "000" then result.roles, result.source = mask, source end
    end
    local function current(unit, isTeam)
        local info = I.FromUnit(unit)
        if info and D.SameName(info.name, name) then
            teamed = teamed or isTeam
            merge(info, unit == "target" and "Current target" or "Current group")
        end
    end
    current("target", false)
    current("player", true)
    for i = 1, 4 do current("party" .. i, true) end
    for i = 1, 40 do current("raid" .. i, true) end
    local function past(row, at, source)
        if type(row) ~= "table" or not D.SameName(row.name, name) then return end
        teamed = true
        at = type(at) == "number" and at or 0
        local token, mask = classToken(row.classToken), roles(row.roles)
        if at > newestClass and token ~= "UNKNOWN" then observed.classToken, observed.source, newestClass = token, source, at end
        if at > newestRoles and mask ~= "000" then observed.roles, observed.source, newestRoles = mask, source, at end
    end
    if A.History and A.History.List then
        for _, row in ipairs(A.History.List()) do past(row, row.at, "Recent teammate") end
    end
    if A.Runs and A.Runs.List then
        for _, run in ipairs(A.Runs.List()) do
            for _, member in pairs(run.members or {}) do
                past(member, type(member) == "table" and (member.lastSeen or run.startedAt), "Previous run")
            end
        end
    end
    if teamed and A.Availability and A.Availability.Get then
        local profile = A.Availability.Get(name)
        if profile then
            local bits = {}
            for i, label in ipairs(roleNames) do bits[i] = (profile.primary == label or profile.secondary == label) and "1" or "0" end
            merge({ classToken = profile.classToken, roles = table.concat(bits) }, "Published availability")
        end
    end
    merge(observed, observed and observed.source)
    merge(whoResult(name), "Who cache")
    return result
end

local frame = type(CreateFrame) == "function" and CreateFrame("Frame")
local pending, lastSent = nil, -math.huge
local COOLDOWN, TIMEOUT = 30, 8
local function finish(info, status)
    local request = pending
    if not request then return end
    pending = nil
    frame:SetScript("OnUpdate", nil)
    request.callback(request.name, info, status)
end
local function receive()
    if not pending then return end
    local info = whoResult(pending.name)
    if info then info.source = "Who lookup"; finish(info, "found") end
end
local function update(_, elapsed)
    if not pending then return end
    pending.elapsed, pending.poll = pending.elapsed + elapsed, pending.poll + elapsed
    if pending.poll >= 0.2 then pending.poll = 0; receive() end
    if pending and pending.elapsed >= TIMEOUT then finish(nil, "timeout") end
end
if frame then
    -- Do not change SetWhoToUi: there is no matching getter on these clients.
    -- Explicit lookup uses the user's existing routing, without suppressing
    -- their Who frame or chat. Poll too, for clients that update the cache
    -- without WHO_LIST_UPDATE when a small result set is routed to chat.
    pcall(frame.RegisterEvent, frame, "WHO_LIST_UPDATE")
    frame:SetScript("OnEvent", receive)
end
function I.RequestWho(raw, callback)
    local name = D.FullName(raw)
    if not name or type(callback) ~= "function" then return false, "invalid" end
    local cached = whoResult(name)
    if cached then callback(name, cached, "cached"); return true, "cached" end
    local _, _, send = whoAPI()
    if type(send) ~= "function" or not frame then return false, "unavailable" end
    if pending then return false, "busy" end
    local at = call(GetTime) or call(time)
    if type(at) ~= "number" then return false, "unavailable" end
    if at - lastSent < COOLDOWN then return false, "cooldown" end
    -- D.FullName validates character names. Keep the query quoted so Forever
    -- surnames are one name filter, and reject query metacharacters defensively.
    if name:find('["\\%c]') then return false, "invalid" end
    local query = 'n-"' .. (name:match("^([^%-]+)") or name) .. '"'
    pending = { name = name, callback = callback, elapsed = 0, poll = 0 }
    lastSent = at
    frame:SetScript("OnUpdate", update)
    local ok, sent = pcall(send, query)
    if not ok or read(sent) == false then pending = nil; frame:SetScript("OnUpdate", nil); return false, "failed" end
    return true, "pending"
end
