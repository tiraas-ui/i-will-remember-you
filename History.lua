local _, A = ...
local D, H = A.Data, {}
A.History = H

local LIMIT = 200

local function readable(value)
    return not (issecretvalue and issecretvalue(value))
end

local function newestFirst(a, b)
    if a.at == b.at then return a.name < b.name end
    return a.at > b.at
end

local function historyRow(row)
    return type(row) == "table" and type(row.name) == "string" and D.FullName(row.name)
        and type(row.instance) == "string" and row.instance ~= ""
        and type(row.at) == "number" and row.at >= 1 and row.at <= 4102444800
        and row.at == math.floor(row.at)
end

local function store(create)
    if not D.StorageWritable() then return end
    local db = IWillRememberYouDB
    if db.localHistory ~= nil and type(db.localHistory) ~= "table" then return end
    local key = D.CharacterKey()
    if not key then return end
    if db.localHistory == nil then
        if not create then return end
        db.localHistory = {}
    end
    local rows = db.localHistory[key]
    if rows == nil and create then
        rows = {}
        db.localHistory[key] = rows
    end
    if type(rows) ~= "table" then return end
    local total, last, clean = 0, 0, true
    for index, row in pairs(rows) do
        if type(index) ~= "number" or index < 1 or index ~= math.floor(index) or not historyRow(row) then
            clean = false
            break
        end
        total, last = total + 1, math.max(last, index)
    end
    if clean and total == last then return rows end
    -- A malformed list stays intact. Valid array entries still appear in the picker.
    if not create then
        local view = {}
        for index, row in pairs(rows) do
            if type(index) == "number" and index >= 1 and index == math.floor(index) and historyRow(row) then
                view[#view + 1] = row
            end
        end
        table.sort(view, newestFirst)
        return view
    end
end

local function instanceName()
    if not IsInInstance then return nil end
    local inside, kind = IsInInstance()
    if not readable(inside) or not inside or not readable(kind) then return nil end
    if kind ~= "party" and kind ~= "raid" then return nil end
    local name = GetInstanceInfo and GetInstanceInfo()
    if not readable(name) or type(name) ~= "string" or name == "" then return nil end
    return name
end

-- UnitPosition sometimes conceals coordinates inside instances. Use only a
-- readable map ID. A visible party or raid player is also evidence that the
-- teammate entered with us; someone still in town should not be added.
local function unitMap(unit)
    if UnitPosition then
        local ok, _, _, _, mapID = pcall(UnitPosition, unit)
        if ok and readable(mapID) and type(mapID) == "number" and mapID >= 0 then return mapID end
    end
end

local function teammate(unit, ourMap, ownName)
    if not UnitIsPlayer then return nil end
    local player = UnitIsPlayer(unit)
    if not readable(player) or not player then return nil end
    if UnitIsUnit then
        local self = UnitIsUnit(unit, "player")
        if not readable(self) or self then return nil end
    end
    if UnitIsConnected then
        local online = UnitIsConnected(unit)
        if not readable(online) or not online then return nil end
    end
    local mapID = ourMap and unitMap(unit)
    if mapID then
        if mapID ~= ourMap then return nil end
    elseif UnitIsVisible then
        local visible = UnitIsVisible(unit)
        if not readable(visible) or not visible then return nil end
    else
        return nil
    end
    local first, second = UnitName(unit)
    if not readable(first) or not readable(second) or not first or first == UNKNOWNOBJECT or first == UNKNOWN then return nil end
    local name = D.FullName(first, second)
    if name and not D.SameName(name, ownName) then return name end
end

function H.Capture()
    if not D.StorageWritable() then return false end
    local instance = instanceName()
    if not instance then return false end
    local player = D.Player()
    if not player then return true end
    local raid = IsInRaid and IsInRaid()
    if not readable(raid) then return true end
    -- Enumerate slots rather than assuming the roster has no gaps while a
    -- replacement is zoning in or its former member is leaving.
    local maxUnits = raid and 40 or 4
    local ourMap = unitMap("player")
    local seen = {}
    for i = 1, maxUnits do
        local unit = (raid and "raid" or "party") .. i
        local name = teammate(unit, ourMap, player)
        if name then
            local info = A.ReportIdentity and A.ReportIdentity.FromUnit(unit)
            if info and not D.SameName(info.name, name) then info = nil end
            seen[name:lower()] = { name = name, classToken = info and info.classToken, roles = info and info.roles }
        end
    end
    if not next(seen) then return true end
    local rows = store(true)
    if not rows then return false end
    local now = GetServerTime and GetServerTime() or time()
    for _, row in ipairs(rows) do
        local key = row.name:lower()
        if seen[key] then
            local info = seen[key]
            row.name, row.instance, row.at = info.name, instance, now
            if info.classToken and info.classToken ~= "UNKNOWN" then row.classToken = info.classToken end
            if info.roles and info.roles ~= "000" then row.roles = info.roles end
            seen[key] = nil
        end
    end
    for _, info in pairs(seen) do
        rows[#rows + 1] = { name = info.name, instance = instance, at = now, classToken = info.classToken, roles = info.roles }
    end
    table.sort(rows, newestFirst)
    for i = #rows, LIMIT + 1, -1 do rows[i] = nil end
    return true
end

function H.List()
    H.Capture()
    return store(false) or {}
end

-- Personal evidence only: keep older run participants after they have fallen
-- out of the recent-teammate picker. Neither guild reports nor the guild roster
-- establish that this character has played with someone.
function H.Teammates()
    local names, own = {}, D.Player()
    local function add(raw)
        local name = D.FullName(raw)
        if name and not D.SameName(name, own) then names[name:lower()] = name end
    end
    for _, row in ipairs(H.List()) do add(row.name) end
    if A.Runs and A.Runs.List then
        for _, run in ipairs(A.Runs.List()) do
            for _, member in pairs(run.members) do add(member.name) end
        end
    end
    return names
end

function H.HasTeamedWith(raw, names)
    local name = D.FullName(raw)
    if not name then return false end
    names = names or H.Teammates()
    if names[name:lower()] then return true end
    -- Lua's lower() does not fold accented character names; use the game's
    -- case-insensitive comparison when the direct lookup misses.
    for _, other in pairs(names) do
        if D.SameName(name, other) then return true end
    end
    return false
end

-- Sample once after a burst of roster events. A periodic pass inside a
-- dungeon catches names that resolve late, teammates entering through the
-- portal later, and identity restrictions lifting during a run.
local frame = CreateFrame("Frame")
local remaining, retries = 0, 0
local function update(self, elapsed)
    remaining = remaining - elapsed
    if remaining > 0 then return end
    if H.Capture() then
        remaining, retries = 12, 0
    elseif retries > 0 then
        remaining, retries = (retries == 2 and 2 or 6), retries - 1
    else
        self:SetScript("OnUpdate", nil)
    end
end
local function schedule(self, event, unit)
    if not D.StorageWritable() then
        self:SetScript("OnUpdate", nil)
        return
    end
    if event == "UNIT_NAME_UPDATE" or event == "UNIT_CONNECTION" then
        if not readable(unit) or type(unit) ~= "string" or not (unit == "player" or unit:match("^party%d+$") or unit:match("^raid%d+$")) then return end
    end
    if remaining <= 0 or remaining > 0.3 then remaining = 0.3 end
    retries = 2
    self:SetScript("OnUpdate", update)
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA",
    "UNIT_NAME_UPDATE", "UNIT_CONNECTION", "PLAYER_REGEN_ENABLED" }) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", schedule)
