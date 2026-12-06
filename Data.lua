local _, A = ...
local D = {}
A.Data = D

local defaults = {
    negative = { "Loot dispute", "Harassment", "Griefing", "Group abandonment", "Trade dispute", "Other" },
    positive = { "Helpful teammate", "Fair loot", "Good leadership", "Kept an agreement", "Patient mentor", "Teamwork" },
}
local polarities = { "negative", "positive" }
local defaultKeys = { negative = {}, positive = {} }
for _, polarity in ipairs(polarities) do
    for _, label in ipairs(defaults[polarity]) do defaultKeys[polarity][label:lower()] = label end
end

local interface = GetBuildInfo and select(4, GetBuildInfo())
local forever = tonumber(interface) and tonumber(interface) >= 16000 and tonumber(interface) < 20000
local db, rosterGuild, roster, rosterOnline, indexed, view
local initialized, boundRoot, boundVersion, readOnlyReason
local unsupported = "Saved data has an unsupported format. Changes are disabled."

local function invalidateViews(kind)
    if kind ~= "A" then indexed, view = nil, nil end
    if A.Availability and (kind == nil or kind == "A") then A.Availability.Invalidate() end
end

local function readable(value)
    return not (issecretvalue and issecretvalue(value))
end

local function trim(value)
    if not readable(value) or type(value) ~= "string" then return nil end
    return (value:match("^%s*(.-)%s*$"))
end

-- Reject malformed UTF-8, including truncated characters at field boundaries.
local function validUTF8(s)
    local i = 1
    while i <= #s do
        local first = s:byte(i)
        local count = 0
        if first >= 240 and first <= 244 then count = 3
        elseif first >= 224 and first <= 239 then count = 2
        elseif first >= 194 and first <= 223 then count = 1
        elseif first >= 128 then return false end
        if i + count > #s then return false end
        if count > 0 then
            local second = s:byte(i + 1)
            if (first == 224 and second < 160) or (first == 237 and second >= 160)
                or (first == 240 and second < 144) or (first == 244 and second >= 144) then return false end
            for offset = 1, count do
                local byte = s:byte(i + offset)
                if byte < 128 or byte > 191 then return false end
            end
        end
        i = i + count + 1
    end
    return true
end

local function plain(value, maxBytes, multiline)
    if not readable(value) or type(value) ~= "string" or #value > maxBytes * 2 then return nil end
    if value:find("|", 1, true) then return nil end
    if multiline then value = value:gsub("\r\n?", "\n") end
    local checked = multiline and value:gsub("\n", "") or value
    if checked:find("%c") then return nil end
    value = trim(value)
    if value == "" or #value > maxBytes or not validUTF8(value) then return nil end
    return value
end

local function realmName(raw)
    if not readable(raw) then return nil end
    local realm = plain(raw, 80)
    if not realm then return nil end
    realm = realm:gsub("[%s%-]", "")
    if realm == "" or realm:find("[^%w'%.%(%)\128-\255]") then return nil end
    return realm
end

local function localRealm()
    return realmName(GetNormalizedRealmName and GetNormalizedRealmName()) or realmName(GetRealmName and GetRealmName())
end

local function regionNumber()
    local region = GetCurrentRegion and GetCurrentRegion()
    if readable(region) and type(region) == "number" then return region end
    return 0 -- Keep the original key on clients without the numeric region API.
end

local function realmNumber(value)
    if not readable(value) or type(value) ~= "number" or value <= 0 or value > 4294967295 or value ~= math.floor(value) then return nil end
    return string.format("%.0f", value)
end

local function localRealmID()
    local id = realmNumber(GetRealmID and GetRealmID())
    if id then return id end
    local guid = UnitGUID and UnitGUID("player")
    if not readable(guid) or type(guid) ~= "string" then return nil end
    local server = guid:match("^Player%-(%d+)%-%x+$")
    return realmNumber(tonumber(server))
end

-- Keep the original named realm key where possible. Remember a name only
-- after observing it alongside a positive local realm/server ID. A realm
-- reported for a foreign guild is never evidence of the player's realm.
local function realmKeys(region, guildRealm)
    local named = localRealm()
    local id = forever and localRealmID()
    local numeric = id and ("id:" .. id) or nil
    if id and db then
        local alias = region .. ":" .. id
        if named and not readOnlyReason and (db.realmNames == nil or type(db.realmNames) == "table") then
            db.realmNames = db.realmNames or {}
            db.realmNames[alias] = named
        elseif not named and type(db.realmNames) == "table" then
            named = realmName(db.realmNames[alias])
        end
    end
    local explicit = realmName(guildRealm)
    if explicit and (not named or explicit:lower() ~= named:lower()) then
        return explicit, nil
    end
    return named, numeric
end

-- Only reconcile keys when the client has demonstrated the name/ID
-- association. Old entries are never matched by guild or character name alone.
-- Merge additive keys without replacing a value owned by another version.
-- If two opaque values conflict, keep both backing scopes intact.
local function addMissing(dst, src, depth)
    if dst == src then return true, false end
    if depth > 12 then return false, false end
    local compatible, changed = true, false
    for k, value in pairs(src) do
        local prior = dst[k]
        if prior == nil then
            dst[k], changed = value, true
        elseif prior ~= value then
            if type(prior) == "table" and type(value) == "table" then
                local ok, added = addMissing(prior, value, depth + 1)
                compatible, changed = compatible and ok, changed or added
            else
                compatible = false
            end
        end
    end
    return compatible, changed
end

local function reconcileGuild(named, numeric)
    local guilds = db and db.guilds
    local src = type(guilds) == "table" and guilds[numeric]
    if type(src) ~= "table" or type(src.channels) ~= "table" then return end
    local dst = db.guilds[named]
    if readOnlyReason then return dst == nil and numeric or nil end
    if dst ~= nil then
        if type(dst) ~= "table" or type(dst.channels) ~= "table" then return end
        local additions = {}
        for k, v in pairs(src) do if k ~= "active" then additions[k] = v end end
        local compatible, changed = addMissing(dst, additions, 0)
        if changed then invalidateViews() end
        if not compatible then
            -- Keep the source copy, including the conflicting opaque value.
            return
        end
        dst.active = src.active
    else
        db.guilds[named] = src
    end
    db.guilds[numeric] = nil
    invalidateViews()
end

local function reconcileCharacter(named, numeric)
    local features = db and db.features
    if not readOnlyReason and type(features) == "table" and type(features[numeric]) == "table" then
        if features[named] == nil then
            features[named],features[numeric] = features[numeric],nil
        elseif type(features[named]) == "table" and addMissing(features[named],features[numeric],0) then
            features[numeric] = nil
        end
    end
    local histories = db and db.localHistory
    local src = type(histories) == "table" and histories[numeric]
    if type(src) ~= "table" then return end
    local dst = histories[named]
    if readOnlyReason then return dst == nil and numeric or nil end
    if dst ~= nil and type(dst) ~= "table" then return end
    -- An unfamiliar future history representation must survive a realm
    -- change in its original scope, including a standalone numeric entry.
    for _, list in ipairs({ src, dst }) do
        local count = 0
        for k, row in pairs(list) do
            if type(k) ~= "number" or k < 1 or k > #list or k ~= math.floor(k)
                or type(row) ~= "table" or type(row.name) ~= "string" or type(row.at) ~= "number"
                or type(row.instance) ~= "string" then return end
            count = count + 1
        end
        if count ~= #list then return end
    end
    if dst == nil then
        histories[named] = src
    else
        local byName = {}
        for _, row in ipairs(dst) do byName[row.name:lower()] = row end
        for _, row in ipairs(src) do
            local prior = byName[row.name:lower()]
            if not prior then
                byName[row.name:lower()] = row
            else
                local recent, older = prior, row
                if row.at > prior.at then recent, older = row, prior end
                local extras = {}
                for k, value in pairs(older) do
                    if k ~= "name" and k ~= "instance" and k ~= "at" then extras[k] = value end
                end
                if not addMissing(recent, extras, 0) then return end
                byName[row.name:lower()] = recent
            end
        end
        local merged = {}
        for _, row in pairs(byName) do merged[#merged + 1] = row end
        table.sort(merged, function(a, b) return a.at > b.at or (a.at == b.at and a.name < b.name) end)
        for i = #merged, 201, -1 do merged[i] = nil end
        histories[named] = merged
    end
    histories[numeric] = nil
end

local function storageKey(region, named, numeric, suffix, reconcile)
    local numericKey = numeric and (region .. "\031" .. numeric .. "\031" .. suffix)
    if not named then return numericKey end
    local oldKey = region .. "\031" .. named:lower() .. "\031" .. suffix
    if numericKey then
        local preserved = reconcile(oldKey, numericKey)
        if preserved then return preserved, oldKey end
    end
    return oldKey, oldKey
end

-- Forever returns a surname as UnitName's second value. Chat/roster names
-- are already joined. Other supported name formats use that value as realm.
function D.FullName(raw, second)
    local full = plain(raw, 96)
    if not full or not readable(second) then return nil end
    local name, suffix = full:match("^([^%-]+)%-(.+)$")
    name = name or full
    if forever then
        local c = Constants and Constants.CharacterNameSeparatorConsts
        local sep = c and c.CHARACTERNAME_SURNAME_SEPARATOR or " "
        if sep ~= " " and sep ~= "" then
            local start, stop = name:find(sep, 1, true)
            if start then name = name:sub(1, start - 1) .. " " .. name:sub(stop + 1) end
        end
        if second and second ~= "" and not name:find(" ", 1, true) then
            local surname = plain(second, 64)
            if not surname then return nil end
            name = name .. " " .. surname
        end
        if name:find("[^%a' \128-\255]") or not name:find("[%a\128-\255]") then return nil end
        name = trim(name:gsub(" +", " "))
        if #name == 0 or #name > 96 then return nil end
        return name
    end
    if name:find("[^%a'\128-\255]") or not name:find("[%a\128-\255]") then return nil end
    local realm = suffix or second
    if realm and realm ~= "" then realm = realmName(realm) else realm = localRealm() end
    if not realm or #name + #realm + 1 > 96 then return nil end
    return name .. "-" .. realm
end

function D.Player()
    if UnitName then return D.FullName(UnitName("player")) end
end

function D.SameName(left, right)
    left, right = D.FullName(left), D.FullName(right)
    if not left or not right then return false end
    return left:lower() == right:lower() or (strcmputf8i and strcmputf8i(left, right) == 0) or false
end

-- Personal encounter history follows the character across guild changes.
function D.CharacterKey()
    D.StorageWritable()
    local name, region = D.Player(), regionNumber()
    if not name then return nil end
    local named, numeric = realmKeys(region)
    local key = storageKey(region, named, numeric, name:lower(), reconcileCharacter)
    return key
end

local function guildKeys()
    D.StorageWritable()
    local loading = "Waiting for your guild information to load."
    if not GetGuildInfo then return nil, nil, loading end
    if IsInGuild then
        local inGuild = IsInGuild()
        if not readable(inGuild) or inGuild == nil then return nil, nil, loading end
        if not inGuild then return nil, nil, "Join an in-game guild to create or join a guild channel." end
    end
    local guild, _, _, guildRealm = GetGuildInfo("player")
    guild = plain(guild, 128)
    if not guild then return nil, nil, loading end
    local englishFaction = UnitFactionGroup and UnitFactionGroup("player")
    local faction = plain(englishFaction, 32)
    if not faction then return nil, nil, "Waiting for your faction to load." end
    local region = regionNumber()
    local named, numeric = realmKeys(region, guildRealm)
    if not named and not numeric then return nil, nil, "Waiting for a realm name or realm ID from the game." end
    local suffix = faction:lower() .. "\031" .. guild:lower()
    local key, legacyKey = storageKey(region, named, numeric, suffix, reconcileGuild)
    -- The game supplies the actual guild/roster boundary for transports.
    -- Different guildmates can have different local or connected realms.
    local wireKey = "guild-v2\031" .. region .. "\031" .. suffix
    return key, guild, nil, wireKey, legacyKey
end

function D.GuildKey()
    local key, guild, reason = guildKeys()
    return key, guild, reason
end

function D.GuildWireKey()
    local _, _, _, wireKey, legacyKey = guildKeys()
    return wireKey, legacyKey
end

function D.Init()
    if IWillRememberYouDB == nil then IWillRememberYouDB = { version = 1, guilds = {}, serial = 0 } end
    local saved = IWillRememberYouDB
    initialized, boundRoot, db = true, saved, type(saved) == "table" and saved or nil
    invalidateViews()
    readOnlyReason = nil
    if db and type(db.version) == "number" and db.version > 1 then
        readOnlyReason = "Saved data uses a newer format. Update I Will Remember You to make changes."
    elseif not db or (db.version ~= nil and db.version ~= 1)
        or (db.guilds ~= nil and type(db.guilds) ~= "table")
        or (db.version == nil and not db.guilds and next(db))
        or (db.serial ~= nil and (type(db.serial) ~= "number" or db.serial < 0 or db.serial > 4294967295 or db.serial ~= math.floor(db.serial))) then
        readOnlyReason = unsupported
    else
        db.version = 1
        db.guilds = db.guilds or {}
    end
    boundVersion = db and db.version
    return not readOnlyReason, readOnlyReason
end

function D.StorageWritable()
    if not initialized or boundRoot ~= IWillRememberYouDB or (db and boundVersion ~= db.version) then return D.Init() end
    return not readOnlyReason, readOnlyReason
end

local function guildData()
    D.StorageWritable()
    local key, _, reason = D.GuildKey()
    local guilds = db and db.guilds
    if type(guilds) ~= "table" then return nil, nil, readOnlyReason or unsupported end
    local guild = key and guilds[key]
    if guild ~= nil and (type(guild) ~= "table" or type(guild.channels) ~= "table") then return nil, nil, unsupported end
    return guild, key, reason
end

local function activeCode(guild)
    local code = guild and guild.active
    if type(code) == "string" and #code == 16 and code:match("^[0-9A-F]+$") and type(guild.channels[code]) == "table" then return code end
end

function D.Channel()
    local guild = guildData()
    return activeCode(guild)
end

-- A first setup may discover its channel from the guild's public note.
-- Retained channel maps also record a deliberate Leave, including after a
-- reload, so discovery must not reconnect someone who has already chosen.
function D.CanAutoJoin()
    local writable, reason = D.StorageWritable()
    if not writable then return false, reason end
    local ok, guild, key, unavailable = pcall(guildData)
    if not ok then return false, "Your guild information is unavailable." end
    if not key then return false, unavailable end
    if guild and guild.active ~= nil then return false, "A guild channel is already selected." end
    if guild and next(guild.channels) ~= nil then return false, "Use the guild note button to rejoin a channel you previously left." end
    return true
end

function D.Join(raw)
    local writable, lock = D.StorageWritable()
    if not writable then return nil, lock end
    local guild, key, reason = guildData()
    if not key then return nil, reason end
    local code = trim(raw)
    if code and #code <= 64 then code = code:gsub("[ %-]", ""):upper() end
    if not code or #code ~= 16 or not code:match("^[0-9A-F]+$") then
        return nil, "Enter the 16-character guild code, using 0–9 and A–F."
    end
    if not guild then guild = { channels = {} }; db.guilds[key] = guild end
    if guild.active ~= nil and not activeCode(guild) then return nil, unsupported end
    if guild.channels[code] ~= nil and type(guild.channels[code]) ~= "table" then return nil, unsupported end
    if activeCode(guild) == code then return true end
    guild.channels[code] = guild.channels[code] or {}
    guild.active = code
    invalidateViews()
    if A.ChannelChanged then A.ChannelChanged() end
    return true
end

function D.Leave()
    local writable, lock = D.StorageWritable()
    if not writable then return nil, lock end
    local guild = guildData()
    if not activeCode(guild) then return nil, "You have no active guild channel." end
    guild.active = nil
    invalidateViews()
    if A.ChannelChanged then A.ChannelChanged() end
    return true
end

function D.Records()
    local guild = guildData()
    local code = activeCode(guild)
    return code and guild.channels[code]
end

-- Separate from the baseline record map so released clients can traverse
-- their original event inventory without interpreting future wire data.
function D.Extensions(create)
    local guild = guildData()
    local code = activeCode(guild)
    if not code then return nil end
    if create and readOnlyReason then return nil, readOnlyReason end
    if guild.extensions == nil and create then guild.extensions = {} end
    if type(guild.extensions) ~= "table" then return nil end
    if guild.extensions[code] == nil and create then guild.extensions[code] = {} end
    local ext = guild.extensions[code]
    return type(ext) == "table" and ext or nil
end

-- Feature data lives beside the original ledger, never in its event map.
-- An unknown or malformed branch is left intact rather than overwritten.
function D.Domain(name, create)
    if type(name) ~= "string" or not name:match("^[a-z][a-z0-9_]*$") then return nil end
    local guild = guildData()
    local code = activeCode(guild)
    if not code or (create and not D.StorageWritable()) then return nil end
    if guild.domains == nil and create then guild.domains = {} end
    if type(guild.domains) ~= "table" then return nil end
    if guild.domains[code] == nil and create then guild.domains[code] = {} end
    local scope = guild.domains[code]
    if type(scope) ~= "table" then return nil end
    if scope[name] == nil and create then scope[name] = {} end
    return type(scope[name]) == "table" and scope[name] or nil
end

function D.LocalStore(name, create)
    if type(name) ~= "string" or not name:match("^[a-zA-Z][a-zA-Z0-9_]*$") then return nil end
    if not D.StorageWritable() then return nil end
    local key = D.CharacterKey()
    if not key then return nil end
    if db.features == nil and create then db.features = {} end
    if type(db.features) ~= "table" then return nil end
    if db.features[key] == nil and create then db.features[key] = {} end
    local scope = db.features[key]
    if type(scope) ~= "table" then return nil end
    if scope[name] == nil and create then scope[name] = {} end
    return type(scope[name]) == "table" and scope[name] or nil
end

local function memberName(raw)
    local name, key = D.FullName(raw), D.GuildKey()
    if not name or not key then return nil end
    local player = D.Player()
    if D.SameName(name, player) then return player, true end
    if key ~= rosterGuild or not roster then
        rosterGuild, roster, rosterOnline = key, {}, {}
        local count = GetNumGuildMembers and GetNumGuildMembers()
        if readable(count) and type(count) == "number" and GetGuildRosterInfo then
            for i = 1, count do
                local entry, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
                local full = D.FullName(entry)
                if full then
                    roster[full:lower()] = full
                    if readable(online) and type(online) == "boolean" then rosterOnline[full:lower()] = online end
                end
            end
        end
    end
    local match = roster[name:lower()]
    if match then return match, rosterOnline[match:lower()] end
    if strcmputf8i and name:find("[\128-\255]") then
        for _, full in pairs(roster) do
            if strcmputf8i(name, full) == 0 then return full, rosterOnline[full:lower()] end
        end
    end
end

function D.IsGuildMember(raw)
    return memberName(raw) ~= nil
end

-- Membership remains valid while offline; transport additionally needs the
-- latest roster presence. A missing online field is unknown, not offline.
function D.GuildMemberOnline(raw)
    local name, online = memberName(raw)
    if not name then return false end
    return online
end

function D.RosterChanged()
    rosterGuild, roster, rosterOnline = nil, nil, nil
    if A.Availability then A.Availability.RosterChanged() end
end

-- Follow-up events can arrive before their report. The ID carries a
-- fingerprint; when the original is present we also compare the full authors.
local function fingerprint(author)
    local hash = 5381
    author = author:lower()
    for i = 1, #author do hash = (hash * 33 + author:byte(i)) % 4294967296 end
    return string.format("%08x", hash)
end

local function validID(id, kind, author)
    return type(id) == "string" and #id == 25 and id:sub(1, 1) == kind
        and id:sub(2):match("^[0-9a-f]+$") and id:sub(2, 9) == fingerprint(author)
end

-- R, C and W retain their 1.1.x meaning. A report's polarity is encoded
-- at submission and never depends on a later category addition or sync order.
local reportPolarity = { R = "negative", P = "positive" }
local categoryPolarity = { C = "negative", G = "positive" }
local reportClasses = {
    UNKNOWN = true, DEATHKNIGHT = true, DEMONHUNTER = true, DRUID = true,
    EVOKER = true, HUNTER = true, MAGE = true, MONK = true, PALADIN = true,
    PRIEST = true, ROGUE = true, SHAMAN = true, WARLOCK = true, WARRIOR = true,
}

-- These optional snapshot fields travel through Sync's additive extensions.
-- Missing fields on an older report stay missing; only new reports default
-- to UNKNOWN/000. Roles are Tank, Healer, Damage in that fixed order.
local function validSubjectClass(value)
    if not readable(value) then return false end
    return value == nil or (type(value) == "string" and #value <= 32 and reportClasses[value] == true)
end

local function validSubjectRoles(value)
    if not readable(value) then return false end
    return value == nil or (type(value) == "string" and #value == 3 and value:match("^[01][01][01]$") ~= nil)
end

local function followupMatches(event, original)
    return type(original) == "table" and type(original.at) == "number" and reportPolarity[original.kind] and D.SameName(original.author, event.author)
        and (event.kind == "W" or (event.kind == "S" and event.at >= original.at))
end

-- An uppercase event kind and the common identity fields are the envelope.
-- Only the operations we implement have additional required fields.
function D.ValidRecord(r, mapID)
    if type(r) ~= "table" or (mapID ~= nil and r.id ~= mapID) or type(r.at) ~= "number"
        or r.at < 1 or r.at > 4102444800 or r.at ~= math.floor(r.at) then return false end
    local author = D.FullName(r.author)
    local kind = r.kind
    if not author or author ~= r.author or type(kind) ~= "string" or not kind:match("^[A-Z]$")
        or not validID(r.id, kind, author) then return false end
    if kind == "A" and A.Availability and (r.availabilityVersion == 1 or r.availabilityVersion == nil) then
        return A.Availability.ValidFields(r)
    end
    if kind == "W" or kind == "S" then
        if not validID(r.target, "R", author) and not validID(r.target, "P", author) then return false end
        if kind == "S" and (not r.note or plain(r.note, 400, true) ~= r.note) then return false end
    elseif reportPolarity[kind] or categoryPolarity[kind] then
        if not r.category or r.category ~= plain(r.category, 36) then return false end
        if reportPolarity[kind] then
            return r.subject ~= nil and r.member ~= nil and r.note ~= nil and r.subject == D.FullName(r.subject)
                and r.member == D.FullName(r.member) and r.note == plain(r.note, 400, true)
                and validSubjectClass(r.subjectClass) and validSubjectRoles(r.subjectRoles)
        end
    end
    return true
end

-- Accept only plain SavedVariables-compatible values. Copy incoming values
-- so a peer's decoded table cannot mutate the immutable stored event later.
local function copyValue(value, state, depth)
    local t = type(value)
    if t == "boolean" then return value end
    if t == "number" then
        if value == value and value ~= math.huge and value ~= -math.huge then return value end
        return nil
    end
    if t == "string" then
        state.bytes = state.bytes + #value
        if state.bytes <= 65536 then return value end
        return nil
    end
    if t ~= "table" or depth >= 10 or state.seen[value] or getmetatable(value) then return nil end
    local copy = {}
    state.seen[value] = true
    for key, entry in pairs(value) do
        state.count = state.count + 1
        if state.count > 1024 then return nil end
        if type(key) == "string" then
            state.bytes = state.bytes + #key
        elseif type(key) ~= "number" or key < 1 or key > 9007199254740991 or key ~= math.floor(key) then
            return nil
        end
        if state.bytes > 65536 then return nil end
        local v = copyValue(entry, state, depth + 1)
        if v == nil then return nil end
        copy[key] = v
    end
    state.seen[value] = nil
    return copy
end

local function compatibleFields(dst, src)
    local adds = false
    for key, value in pairs(src) do
        local prior = dst[key]
        if prior == nil then
            adds = true
        elseif prior ~= value then
            if type(prior) ~= "table" or type(value) ~= "table" then return false end
            local matches, nestedAdds = compatibleFields(prior, value)
            if not matches then return false end
            adds = adds or nestedAdds
        end
    end
    return true, adds
end

local function copyRecord(record)
    return copyValue(record, { count = 0, bytes = 0, seen = {} }, 0)
end

local function insert(records, record, isLocal)
    if records[record.id] then return nil end
    records[record.id] = record
    invalidateViews(record.kind)
    if A.Changed then A.Changed(isLocal, record) end
    return true, record
end

function D.Merge(record)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    local records = D.Records()
    if not records or not D.ValidRecord(record) then return nil end
    local item = copyRecord(record)
    if not item then return nil end
    if (item.kind == "W" or item.kind == "S") and records[item.target] and not followupMatches(item, records[item.target]) then return nil end
    local existing = records[item.id]
    if existing == nil then return insert(records, item, false) end
    if not D.ValidRecord(existing, item.id) then return nil end
    local compatible, adds = compatibleFields(existing, item)
    if not compatible or not adds then return nil end
    local enriched = copyRecord(existing)
    if not enriched then return nil end
    addMissing(enriched, item, 0)
    -- Individually bounded fragments must also fit when combined. Build the
    -- candidate separately, so rejection leaves the original event untouched.
    if not copyRecord(enriched) then return nil end
    records[item.id] = enriched
    invalidateViews(enriched.kind)
    if A.Changed then A.Changed(false, enriched) end
    return true, enriched
end

local function emptySummary()
    return { openNegative = 0, positive = 0, reconciled = 0, rows = {} }
end

local function subjectSummary(v, name, create)
    local key = name:lower()
    local summary = v.bySubject[key]
    -- Lua's lower() handles ASCII. WoW supplies a case-insensitive UTF-8
    -- comparison for full character names with differently capitalized accents.
    local unicode = strcmputf8i and name:find("[\128-\255]")
    if not summary and unicode then
        for _, canonical in ipairs(v.unicodeNames) do
            if strcmputf8i(name, canonical) == 0 then summary = v.bySubject[canonical:lower()]; break end
        end
    end
    if not summary and create then
        summary = emptySummary()
        if unicode then v.unicodeNames[#v.unicodeNames + 1] = name end
    end
    if summary and create then v.bySubject[key] = summary end
    return summary
end

local function collectCategories(v)
    local seen = {}
    for _, polarity in ipairs(polarities) do
        local labels, custom = {}, {}
        local keys = v.byCategory[polarity]
        for i, label in ipairs(defaults[polarity]) do labels[i], keys[label:lower()] = label, label end
        for key, label in pairs(keys) do
            if not defaultKeys[polarity][key] then custom[#custom + 1] = label end
        end
        table.sort(custom, function(a, b) return a:lower() < b:lower() end)
        for _, label in ipairs(custom) do labels[#labels + 1] = label end
        v.categories[polarity] = labels
        for _, label in ipairs(labels) do
            local key = label:lower()
            if not seen[key] then
                v.allCategories[#v.allCategories + 1] = label
                seen[key] = true
            end
        end
    end
end

local function currentView()
    local records = D.Records()
    if view and records == indexed then return view end
    local v = {
        rows = {}, bySubject = {}, unicodeNames = {}, withdrawn = {}, resolutions = {},
        byCategory = { negative = {}, positive = {} }, categories = {}, allCategories = {},
    }
    local known = {}
    for id, item in pairs(records or {}) do
        if type(item) == "table" and (reportPolarity[item.kind] or categoryPolarity[item.kind] or item.kind == "W" or item.kind == "S")
            and D.ValidRecord(item, id) then known[id] = item end
    end
    for _, item in pairs(known) do
        local categorySide = categoryPolarity[item.kind]
        if item.kind == "W" or item.kind == "S" then
            local original = known[item.target]
            if followupMatches(item, original) then
                if item.kind == "W" then
                    v.withdrawn[item.target] = true
                else
                    local list = v.resolutions[item.target] or {}
                    list[#list + 1] = item
                    v.resolutions[item.target] = list
                end
            end
        elseif categorySide then
            local key = item.category:lower()
            local keys = v.byCategory[categorySide]
            if not keys[key] or item.category < keys[key] then keys[key] = item.category end
        end
    end
    collectCategories(v)
    for _, item in pairs(known) do
        local polarity = reportPolarity[item.kind]
        if polarity and not v.withdrawn[item.id] then
            local resolutions = v.resolutions[item.id]
            -- Concurrent reconciliations from two installations of the same
            -- reporting character retain both notes. The first closure is primary.
            if resolutions and #resolutions > 1 then
                table.sort(resolutions, function(a, b) return a.at < b.at or (a.at == b.at and a.id < b.id) end)
            end
            local row = {
                kind = item.kind, id = item.id, author = item.author, at = item.at, subject = item.subject,
                member = item.member, category = item.category, note = item.note, polarity = polarity,
                subjectClass = item.subjectClass, subjectRoles = item.subjectRoles,
                resolution = resolutions and resolutions[1], resolutions = resolutions,
                status = resolutions and "reconciled" or (polarity == "positive" and "positive" or "open"),
            }
            v.rows[#v.rows + 1] = row
        end
    end
    table.sort(v.rows, function(a, b) return a.at > b.at or (a.at == b.at and a.id > b.id) end)
    for _, row in ipairs(v.rows) do
        local s = subjectSummary(v, row.subject, true)
        s.rows[#s.rows + 1] = row
        local count = row.status == "open" and "openNegative" or row.status
        s[count] = s[count] + 1
    end
    indexed, view = records, v
    return view
end

function D.Reports() return currentView().rows end
function D.Categories(polarity)
    local v = currentView()
    if not polarity then return v.allCategories end
    return v.categories[polarity] or {}
end
function D.IsCustomCategory(label, polarity)
    local key = type(label) == "string" and label:lower()
    if not key then return false end
    if not polarity then return D.IsCustomCategory(label, "negative") or D.IsCustomCategory(label, "positive") end
    return defaults[polarity] ~= nil and not defaultKeys[polarity][key] and currentView().byCategory[polarity][key] ~= nil
end
local noReports = emptySummary()
function D.PlayerSummary(name)
    local full = D.FullName(name)
    return full and subjectSummary(currentView(), full, false) or noReports
end

local function localRecord(kind, originalAuthor)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    local records = D.Records()
    if not records then return nil, "Join a guild channel first." end
    -- Follow-ups reuse the spelling stored in the original once the caller
    -- has verified it belongs to the current character (also for UTF-8 names).
    local author = originalAuthor or D.Player()
    if not author then return nil, "Your character name is unavailable." end
    local at = GetServerTime and GetServerTime() or time()
    -- Two 16-bit draws avoid the differing 32-bit math.random limits in WoW clients.
    local id
    repeat
        db.serial = ((tonumber(db.serial) or 0) + 1) % 4294967296
        local randomPart = string.format("%04x%04x", math.random(0, 65535), math.random(0, 65535))
        id = kind .. fingerprint(author) .. randomPart .. string.format("%08x", db.serial)
    until not records[id]
    return { id = id, author = author, at = at, kind = kind }, records
end

-- Availability uses the same ID generator, author attribution and change
-- notification as the ledger. The profile cannot supply its own author.
function D.CommitAvailability(slots, primary, secondary, classToken, revision)
    local item, records = localRecord("A")
    if not item then return nil, records end
    item.availabilityVersion, item.revision = 1, revision
    item.slots, item.primary, item.secondary, item.classToken = slots, primary, secondary, classToken
    if not A.Availability or not A.Availability.ValidFields(item) then return nil, "Invalid availability profile." end
    return insert(records, item, true)
end

function D.AddCategory(raw, polarity)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    local label = plain(raw, 36)
    if not label then return nil, "Use 1–36 bytes of text without formatting codes for the category." end
    polarity = polarity or "negative"
    if not defaults[polarity] then return nil, "Choose a positive or negative category." end
    if currentView().byCategory[polarity][label:lower()] then return nil, "That category already exists for this type of report." end
    local item, records = localRecord(polarity == "positive" and "G" or "C")
    if not item then return nil, records end
    item.category = label
    return insert(records, item, true)
end

function D.AddReport(subject, member, category, note, polarity, subjectClass, subjectRoles)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    if not D.Channel() then return nil, "Join a guild channel first." end
    if not validSubjectClass(subjectClass) then return nil, "Choose a valid reported character class." end
    if not validSubjectRoles(subjectRoles) then return nil, "Choose valid reported character roles." end
    local key = type(category) == "string" and category:lower()
    local cats = currentView().byCategory
    if not polarity and key and cats.negative[key] and cats.positive[key] then
        return nil, "Select positive or negative for this category."
    end
    polarity = polarity or (key and cats.positive[key] and "positive" or "negative")
    local label = key and cats[polarity] and cats[polarity][key]
    if not label then return nil, "Select a category for this type of report." end
    local item, records = localRecord(polarity == "positive" and "P" or "R")
    if not item then return nil, records end
    item.subject = D.FullName(subject)
    if not item.subject then return nil, "Enter the reported character's full name." end
    if D.SameName(item.subject, item.author) then return nil, "You cannot report your own character." end
    item.member = memberName(member)
    if not item.member then
        return nil, "Enter a member of your current guild. If they are missing, refresh the guild roster."
    end
    item.category = label
    item.note = plain(note, 400, true)
    if not item.note then return nil, "Enter a note of 1–400 bytes without formatting codes." end
    item.subjectClass, item.subjectRoles = subjectClass or "UNKNOWN", subjectRoles or "000"
    return insert(records, item, true)
end

function D.Reconcile(id, note)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    local records = D.Records()
    local original = records and records[id]
    if not D.ValidRecord(original, id) or not reportPolarity[original.kind] then return nil, "Select a report in this channel." end
    if not D.SameName(original.author, D.Player()) then return nil, "Only the reporting character can reconcile this report." end
    local v = currentView()
    if v.withdrawn[id] then return nil, "This report was withdrawn." end
    if v.resolutions[id] then return nil, "This report is already reconciled." end
    note = plain(note, 400, true)
    if not note then return nil, "Enter a resolution note of 1-400 bytes without formatting codes." end
    local item, current = localRecord("S", original.author)
    if not item then return nil, current end
    item.at, item.target, item.note = math.max(item.at, original.at), id, note
    return insert(current, item, true)
end

function D.Withdraw(id)
    local writable, reason = D.StorageWritable()
    if not writable then return nil, reason end
    local records = D.Records()
    local original = records and records[id]
    if not D.ValidRecord(original, id) or not reportPolarity[original.kind] then return nil, "Select a report in this channel." end
    if not D.SameName(original.author, D.Player()) then return nil, "Only the reporting character can withdraw this report." end
    if currentView().withdrawn[id] then return nil, "This report is already withdrawn." end
    local item, current = localRecord("W", original.author)
    if not item then return nil, current end
    item.target = id
    return insert(current, item, true)
end
