local _, A = ...
local D, V = A.Data, {}
A.Availability = V

-- Monday through Sunday, with morning, afternoon and evening in realm time.
V.Roles = { "Tank", "Healer", "Damage" }
local role = { Tank = true, Healer = true, Damage = true }
local LIMIT = 2147483647
local cachedRecords, profiles, rosterRows, rosterByName, rosterScope, rosterPlayer
local observedPlayerLevel, observedPlayer

local function read(value)
    if not (issecretvalue and issecretvalue(value)) then return value end
end

local function text(value)
    value = read(value)
    if type(value) == "string" and value ~= "" then return value end
end

local function level(value)
    value = read(value)
    if type(value) == "number" and value > 0 and value < math.huge and value == math.floor(value) then return value end
end

-- A level-up event can arrive before UnitLevel reflects the new value.
function V.PlayerLevelChanged(value)
    local current = D.Player()
    value = level(value)
    if current and value then
        if observedPlayer ~= current then observedPlayerLevel = nil end
        observedPlayer, observedPlayerLevel = current, math.max(value, observedPlayerLevel or 0)
    end
    V.RosterChanged()
end

local function classToken(value)
    value = text(value)
    if value and #value <= 32 and value:match("^[A-Z][A-Z0-9_]*$") then return value end
end

local function normalizedToken(value)
    value = text(value)
    if value then return classToken((value:upper():gsub("[%s%-]", ""))) end
end

-- Values are used only when the client supplies no localized labels/colors.
local classes = {
    DEATHKNIGHT = { "Death Knight", .77, .12, .23 }, DEMONHUNTER = { "Demon Hunter", .64, .19, .79 },
    DRUID = { "Druid", 1, .49, .04 }, EVOKER = { "Evoker", .20, .58, .50 },
    HUNTER = { "Hunter", .67, .83, .45 }, MAGE = { "Mage", .25, .78, .92 },
    MONK = { "Monk", 0, 1, .60 }, PALADIN = { "Paladin", .96, .55, .73 },
    PRIEST = { "Priest", 1, 1, 1 }, ROGUE = { "Rogue", 1, .96, .41 },
    SHAMAN = { "Shaman", 0, .44, .87 }, WARLOCK = { "Warlock", .53, .53, .93 },
    WARRIOR = { "Warrior", .78, .61, .43 },
}
function V.ClassName(token)
    token = normalizedToken(token)
    local client = token and ((LOCALIZED_CLASS_NAMES_MALE or {})[token] or (LOCALIZED_CLASS_NAMES_FEMALE or {})[token])
    local fallback = classes[token]
    return text(client) or (fallback and fallback[1]) or "Unknown class"
end

function V.ClassColor(token)
    token = normalizedToken(token)
    local color = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if color then
        local r, g, b = read(color.r), read(color.g), read(color.b)
        if type(r) == "number" and type(g) == "number" and type(b) == "number"
            and r >= 0 and g >= 0 and b >= 0 and r <= 1 and g <= 1 and b <= 1 then return r, g, b end
    end
    local c = classes[token]
    if c then return c[2], c[3], c[4] end
    return .66, .69, .74
end

local function identifyClass(token, localized)
    local t = normalizedToken(token)
    if t and t ~= "UNKNOWN" then return t end
    localized = text(localized)
    if localized then
        for key, ref in pairs(classes) do
            if localized == ref[1] or localized == (LOCALIZED_CLASS_NAMES_MALE or {})[key]
                or localized == (LOCALIZED_CLASS_NAMES_FEMALE or {})[key] then return key end
        end
    end
    return "UNKNOWN"
end

local function playerClass()
    if UnitClass then
        local localized, token = UnitClass("player")
        return identifyClass(token, localized), text(localized)
    end
    return "UNKNOWN"
end

local function slotString(value)
    if type(value) == "string" then
        if #value == 21 and value:match("^[01]+$") then return value end
    elseif type(value) == "table" then
        local bits = {}
        for i = 1, 21 do
            if type(value[i]) ~= "boolean" then return nil end
            bits[i] = value[i] and "1" or "0"
        end
        for key in pairs(value) do
            if type(key) ~= "number" or key < 1 or key > 21 or key ~= math.floor(key) then return nil end
        end
        return table.concat(bits)
    end
end

function V.HasSlot(profile, index)
    return type(profile) == "table" and type(profile.slots) == "string" and type(index) == "number"
        and index >= 1 and index <= 21 and index == math.floor(index) and profile.slots:sub(index, index) == "1" or false
end

-- Unknown schema versions stay in the extension store but do not appear as a schedule.
function V.ValidFields(r)
    return type(r) == "table" and r.kind == "A" and (r.availabilityVersion == nil or r.availabilityVersion == 1)
        and type(r.revision) == "number" and r.revision >= 1 and r.revision <= LIMIT and r.revision == math.floor(r.revision)
        and type(r.slots) == "string" and slotString(r.slots) ~= nil and classToken(r.classToken) ~= nil
        and role[r.primary] == true and (r.secondary == nil or (role[r.secondary] == true and r.secondary ~= r.primary))
end

local plainKeys = { kind=true, id=true, author=true, at=true, availabilityVersion=true,
    revision=true, slots=true, primary=true, secondary=true, classToken=true }
function V.IsPlain(r)
    if not V.ValidFields(r) or not D.ValidRecord(r) then return false end
    for key in pairs(r) do if not plainKeys[key] then return false end end
    return true
end

function V.IsNewer(candidate, prior)
    if not prior or candidate.revision ~= prior.revision then return not prior or candidate.revision > prior.revision end
    if candidate.at ~= prior.at then return candidate.at > prior.at end
    return candidate.id > prior.id
end

function V.RosterChanged()
    rosterRows, rosterByName, rosterScope, rosterPlayer = nil, nil, nil, nil
end
function V.Invalidate()
    cachedRecords, profiles = nil, nil
    V.RosterChanged()
end

local function lookup(index, name)
    if not name then return nil end
    local key = name:lower()
    if not index[key] and strcmputf8i and name:find("[\128-\255]") then
        for old in pairs(index) do
            if strcmputf8i(name, old) == 0 then key = old; break end
        end
    end
    return index[key], key
end

function V.LatestRecords()
    local records = D.Records()
    if profiles and cachedRecords == records then return profiles end
    local latest = {}
    for id, record in pairs(records or {}) do
        if V.ValidFields(record) and D.ValidRecord(record, id) then
            local prior, key = lookup(latest, record.author)
            if V.IsNewer(record, prior) then latest[key] = record end
        end
    end
    cachedRecords, profiles = records, latest
    return latest
end

function V.Mine()
    local p = lookup(V.LatestRecords(), D.Player())
    return p
end

-- The guild club roster can include names hidden by the social frame's
-- offline filter. Read the current guild club only; don't change that filter.
local function clubMembers(add)
    local club = C_Club
    if not club or not club.GetGuildClubId or not club.GetClubMembers or not club.GetMemberInfo then return end
    local ok, id = pcall(club.GetGuildClubId)
    if not ok or not read(id) then return end
    local got, ids = pcall(club.GetClubMembers, id)
    if not got or type(read(ids)) ~= "table" then return end
    for _, member in ipairs(ids) do
        if read(member) then
            local found, info = pcall(club.GetMemberInfo, id, member)
            if found and type(read(info)) == "table" then
                local localized, token
                local classID = read(info.classID)
                if type(classID) == "number" then
                    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
                        local c = read(C_CreatureInfo.GetClassInfo(classID))
                        if type(c) == "table" then localized, token = c.className, c.classFile end
                    elseif GetClassInfo then
                        localized, token = GetClassInfo(classID)
                    end
                end
                add(info.name, token, localized, nil, info.level)
            end
        end
    end
end

function V.Roster()
    local records, me = D.Records(), D.Player()
    if not records then return {} end
    if rosterRows and rosterScope == records and rosterPlayer == me then return rosterRows end
    local rows, byName, latest = {}, {}, V.LatestRecords()
    local function add(raw, class, localized, online, memberLevel)
        local name = D.FullName(raw)
        if not name then return end
        local row, key = lookup(byName, name)
        if not row then
            row = { name = name, classToken = "UNKNOWN", isSelf = me ~= nil and D.SameName(me, name), profile = lookup(latest, name) }
            byName[key], rows[#rows + 1] = row, row
        end
        local token = identifyClass(class, localized)
        if row.classToken == "UNKNOWN" and token ~= "UNKNOWN" then row.classToken = token end
        if text(localized) and not row.className then row.className = localized end
        if type(read(online)) == "boolean" then row.online = online end
        -- Sources are visited in order: current player, guild roster, guild club.
        if not row.level then row.level = level(memberLevel) end
    end
    -- The current player's live class and canonical name take precedence.
    if me then
        local token, localized = playerClass()
        local ownLevel = level(UnitLevel and UnitLevel("player"))
        if observedPlayer == me and observedPlayerLevel then
            ownLevel = math.max(ownLevel or 0, observedPlayerLevel)
        end
        add(me, token, localized, true, ownLevel)
    end
    local n = GetNumGuildMembers and read(GetNumGuildMembers())
    if type(n) == "number" and GetGuildRosterInfo then
        for i = 1, n do
            local name, _, _, memberLevel, class, _, _, _, online, _, token = GetGuildRosterInfo(i)
            add(name, token, class, online, memberLevel)
        end
    end
    clubMembers(add)
    for _, row in ipairs(rows) do
        if row.classToken == "UNKNOWN" and row.profile then row.classToken = row.profile.classToken end
        row.className = row.className or V.ClassName(row.classToken)
    end
    table.sort(rows, function(a, b) return a.name:lower() < b.name:lower() end)
    rosterRows, rosterByName, rosterScope, rosterPlayer = rows, byName, records, me
    return rows
end

-- Counts describe characters in the supplied complete roster, not accounts or
-- the current table page. Missing schedules never imply a role or availability.
function V.Stats(rows)
    local result = {
        total = 0, published = 0, knownLevels = 0, unknownLevels = 0,
        classes = {}, primary = { Tank = 0, Healer = 0, Damage = 0, Unpublished = 0 },
        secondary = { Tank = 0, Healer = 0, Damage = 0 },
        levels = { 0, 0, 0, 0, 0, 0, 0 },
    }
    for _, member in ipairs(rows or {}) do
        result.total = result.total + 1
        local token = normalizedToken(member.classToken) or "UNKNOWN"
        result.classes[token] = (result.classes[token] or 0) + 1
        local memberLevel = level(member.level)
        if memberLevel then
            local band = math.min(7, math.floor(memberLevel / 10) + 1)
            result.levels[band] = result.levels[band] + 1
            result.knownLevels = result.knownLevels + 1
        else result.unknownLevels = result.unknownLevels + 1 end
        local profile = member.profile
        if profile and role[profile.primary] then
            result.published = result.published + 1
            result.primary[profile.primary] = result.primary[profile.primary] + 1
            if role[profile.secondary] and profile.secondary ~= profile.primary then
                result.secondary[profile.secondary] = result.secondary[profile.secondary] + 1
            end
        else result.primary.Unpublished = result.primary.Unpublished + 1 end
    end
    return result
end

-- Use the complete loaded roster, independently of search and table pagination.
-- An unpublished schedule is unknown, whereas a published empty week is unavailable.
function V.Distribution(rows)
    local result = { total = 0, published = 0, unpublished = 0, slots = {}, peak = 0, bestSlots = {} }
    for index = 1, 21 do
        result.slots[index] = { available = 0, unavailable = 0, unpublished = 0,
            primary = { Tank = 0, Healer = 0, Damage = 0 } }
    end
    for _, member in ipairs(rows or {}) do
        result.total = result.total + 1
        local profile = member.profile
        if V.ValidFields(profile) then
            result.published = result.published + 1
            for index, slot in ipairs(result.slots) do
                if V.HasSlot(profile, index) then
                    slot.available = slot.available + 1
                    slot.primary[profile.primary] = slot.primary[profile.primary] + 1
                end
            end
        end
    end
    result.unpublished = result.total - result.published
    for index, slot in ipairs(result.slots) do
        slot.unavailable = result.published - slot.available
        slot.unpublished = result.unpublished
        if slot.available > result.peak then
            result.peak, result.bestSlots = slot.available, { index }
        elseif slot.available > 0 and slot.available == result.peak then
            result.bestSlots[#result.bestSlots + 1] = index
        end
    end
    return result
end

function V.Get(raw)
    if not D.Channel() then return nil end
    V.Roster()
    local row = rosterByName and lookup(rosterByName, D.FullName(raw))
    return row and row.profile
end

function V.Publish(slots, primary, secondary)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    if not D.Channel() or not D.Player() then return nil, "Join your guild channel before publishing availability." end
    local bits = slotString(slots)
    if not bits then return nil, "Choose availability for all 21 weekly periods." end
    if not role[primary] then return nil, "Choose your primary raid role." end
    if secondary == "" then secondary = nil end
    if secondary ~= nil and (not role[secondary] or primary == secondary) then
        return nil, "Choose a different secondary role, or leave it empty."
    end
    local prior = V.Mine()
    local class = playerClass()
    if prior and class == "UNKNOWN" then class = prior.classToken end
    if prior and bits == prior.slots and primary == prior.primary and secondary == prior.secondary and class == prior.classToken then
        return true, prior
    end
    if prior and prior.revision >= LIMIT then return nil, "This profile has reached its revision limit." end
    return D.CommitAvailability(bits, primary, secondary, class, prior and prior.revision + 1 or 1)
end
