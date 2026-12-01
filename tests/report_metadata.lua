-- Lua 5.1: lua tests/report_metadata.lua [addon-directory] [released-addon-directory]
-- Run from the addon repository by default. An optional released directory
-- exercises its actual Data/Availability/Sync code as an older relay.
local base, released = ((arg or {})[1] or ".") .. "/", (arg or {})[2]
local checks = 0
local function check(value, message) assert(value, message); checks = checks + 1 end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, entry in pairs(value) do result[key] = copy(entry) end
    return result
end
local function equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end
local function row(data, id)
    for _, value in ipairs(data.Reports()) do if value.id == id then return value end end
end

-- Portable bit operations for the real Sync SHA/HMAC implementation.
local MOD, floor = 4294967296, math.floor
local and4, or4, xor4 = {}, {}, {}
for a = 0, 15 do
    and4[a], or4[a], xor4[a] = {}, {}, {}
    for b = 0, 15 do
        local aa, bb, p, av, ov, xv = a, b, 1, 0, 0, 0
        for _ = 1, 4 do
            local x, y = aa % 2, bb % 2
            if x == 1 and y == 1 then av = av + p end
            if x == 1 or y == 1 then ov = ov + p end
            if x ~= y then xv = xv + p end
            aa, bb, p = floor(aa / 2), floor(bb / 2), p * 2
        end
        and4[a][b], or4[a][b], xor4[a][b] = av, ov, xv
    end
end
local function bitOp(a, b, lookup)
    a, b = a % MOD, b % MOD
    local result, p = 0, 1
    for _ = 1, 8 do
        result = result + lookup[a % 16][b % 16] * p
        a, b, p = floor(a / 16), floor(b / 16), p * 16
    end
    return result
end
local bits = {
    band = function(a, b) return bitOp(a, b, and4) end,
    bor = function(a, b) return bitOp(a, b, or4) end,
    bxor = function(a, b) return bitOp(a, b, xor4) end,
    bnot = function(a) return MOD - 1 - a % MOD end,
    rshift = function(a, n) return floor((a % MOD) / 2 ^ n) end,
    lshift = function(a, n) return (a % 2 ^ (32 - n)) * 2 ^ n end,
}
local CODE = "0102030405060708"
local secret = {}
local function network()
    local net = { clock = 0, clients = {}, pending = {}, sent = {}, badLengths = 0 }
    function net:add(name, path, version, saved)
        local c = { name = name, online = true, frames = {} }
        self.clients[#self.clients + 1] = c
        local index, randomState = #self.clients, 12345 + #self.clients * 97
        local maths = {}; for key, value in pairs(math) do maths[key] = value end
        maths.random = function(a, b)
            randomState = (randomState * 48271) % 2147483647
            local value = randomState / 2147483647
            if not a then return value end
            if not b then return 1 + floor(value * a) end
            return a + floor(value * (b - a + 1))
        end
        local env = setmetatable({
            bit = bits, math = maths, IWillRememberYouDB = copy(saved),
            issecretvalue = function(value) return value == secret end,
            GetBuildInfo = function() return "1.16", "00000", "", 16001 end,
            GetCurrentRegion = function() return 3 end,
            GetRealmName = function() return "Evergreen" end,
            GetNormalizedRealmName = function() return "Evergreen" end,
            GetRealmID = function() return 12 end,
            UnitGUID = function() return ("Player-12-%08x"):format(index) end,
            UnitName = function(unit) if unit == "player" then return name end end,
            UnitClass = function() return "Priest", "PRIEST" end,
            UnitLevel = function() return 60 end,
            UnitFactionGroup = function() return "Alliance" end,
            IsInGuild = function() return true end,
            GetGuildInfo = function() return "Example Guild", "Member", 1, "Evergreen" end,
            GetNumGuildMembers = function() return #net.clients end,
            GetGuildRosterInfo = function(i)
                local member = net.clients[i]
                if member then return member.name, "Member", 1, 60, "Priest", "", "", "", member.online, 0, "PRIEST" end
            end,
            GetTime = function() return net.clock end,
            time = function() return 1795950000 + floor(net.clock) end,
            GetServerTime = function() return 1795950000 + floor(net.clock) end,
            CreateFrame = function()
                local frame = { events = {}, scripts = {} }
                function frame:RegisterEvent(event) self.events[event] = true end
                function frame:SetScript(event, fn) self.scripts[event] = fn end
                c.frames[#c.frames + 1] = frame
                return frame
            end,
        }, { __index = _G })
        env._G = env
        env.C_ChatInfo = {
            RegisterAddonMessagePrefix = function() return true end,
            IsAddonMessagePrefixRegistered = function() return true end,
            SendAddonMessage = function(prefix, message, distribution, target)
                if #message > 240 then net.badLengths = net.badLengths + 1 end
                local packet = { from = c, prefix = prefix, message = message, distribution = distribution, target = target }
                net.sent[#net.sent + 1], net.pending[#net.pending + 1] = packet, packet
                return 0
            end,
        }
        local ns = { Version = version or "1.5.0" }
        function ns.Changed(isLocal, record) if isLocal and ns.Sync then ns.Sync:Changed(record) end end
        function ns.ChannelChanged() if ns.Sync then ns.Sync:Reset() end end
        for _, file in ipairs({ "Data.lua", "Availability.lua", "Sync.lua" }) do
            setfenv(assert(loadfile((path or base) .. file)), env)("IWillRememberYou", ns)
        end
        ns.Data.Init()
        if ns.Data.StorageWritable() then assert(ns.Data.Join(CODE)) end
        c.env, c.ns, c.data, c.sync = env, ns, ns.Data, ns.Sync
        for _, client in ipairs(net.clients) do if client.data then client.data.RosterChanged() end end
        return c
    end
    function net:step()
        self.clock = self.clock + 0.25
        for _, c in ipairs(self.clients) do
            if c.online then
                for _, frame in ipairs(c.frames) do if frame.scripts.OnUpdate then frame.scripts.OnUpdate(frame, 0.25) end end
            end
        end
        local packets = self.pending; self.pending = {}
        for _, packet in ipairs(packets) do
            if not self.drop or not self.drop(packet) then
                for _, to in ipairs(self.clients) do
                    if to ~= packet.from and to.online and (packet.distribution == "GUILD" or packet.target == to.name) then
                        for _, frame in ipairs(to.frames) do
                            if frame.events.CHAT_MSG_ADDON and frame.scripts.OnEvent then
                                frame.scripts.OnEvent(frame, "CHAT_MSG_ADDON", packet.prefix, packet.message, packet.distribution, packet.from.name)
                            end
                        end
                    end
                end
            end
        end
    end
    function net:untilTrue(test)
        for _ = 1, 2400 do if test() then return true end; self:step() end
        return test()
    end
    return net
end
local function report(c, class, roles, polarity)
    polarity = polarity or "negative"
    local ok, record = c.data.AddReport("Reported Character", c.name,
        polarity == "positive" and "Helpful teammate" or "Harassment", "Sample report note.", polarity, class, roles)
    assert(ok, record)
    return record
end

local fixture = network():add("Reporter One")
local d = fixture.data
local default = report(fixture)
check(default.subjectClass == "UNKNOWN" and default.subjectRoles == "000", "New report defaults missing")
check(row(d, default.id).subjectClass == "UNKNOWN" and row(d, default.id).subjectRoles == "000", "Default metadata absent from rows")
local classes = { "UNKNOWN", "DEATHKNIGHT", "DEMONHUNTER", "DRUID", "EVOKER", "HUNTER", "MAGE", "MONK", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }
for _, class in ipairs(classes) do
    for mask = 0, 7 do
        local roles = (floor(mask / 4) % 2) .. (floor(mask / 2) % 2) .. (mask % 2)
        local r = report(fixture, class, roles, mask % 2 == 0 and "positive" or "negative")
        check(d.ValidRecord(r), "Valid class/role combination rejected")
        check(row(d, r.id).subjectClass == class and row(d, r.id).subjectRoles == roles, "Class/role snapshot changed in row")
    end
end
check(report(fixture, "MAGE").subjectRoles == "000", "Omitted roles must default independently")
check(report(fixture, nil, "101").subjectClass == "UNKNOWN", "Omitted class must default independently")

local invalid = {
    subjectClass = { "", "mage", "Mage", "DEATH KNIGHT", "BARD", "MAGE\0", " MAGE", true, 1, {}, secret, string.rep("M", 100000) },
    subjectRoles = { "", "0", "01", "0000", "102", "Tank", "1 0", "010\n", "000\0", false, 111, {}, secret, string.rep("0", 100000) },
}
for field, values in pairs(invalid) do
    for _, value in ipairs(values) do
        local before, serial = #d.Reports(), fixture.env.IWillRememberYouDB.serial
        local class, roles = "MAGE", "001"
        if field == "subjectClass" then class = value else roles = value end
        local ok, err = d.AddReport("Reported Character", fixture.name, "Harassment", "Sample note.", "negative", class, roles)
        check(not ok and type(err) == "string", "Invalid local " .. field .. " accepted")
        check(#d.Reports() == before and fixture.env.IWillRememberYouDB.serial == serial, "Rejected metadata changed storage")
        local bad = copy(default); bad[field] = value
        check(not d.ValidRecord(bad) and not d.Merge(bad), "Invalid incoming " .. field .. " accepted")
    end
end

local legacy = copy(default); legacy.subjectClass, legacy.subjectRoles = nil, nil
local reader = network():add("Reader One")
check(reader.data.Merge(legacy), "Legacy report rejected")
check(row(reader.data, legacy.id).subjectClass == nil and row(reader.data, legacy.id).subjectRoles == nil, "Legacy row gained invented metadata")
check(equal(reader.data.Records()[legacy.id], legacy), "Legacy record rewritten on read")
local legacySaved = copy(reader.env.IWillRememberYouDB)
local legacyLoaded = network():add("Reader One", nil, nil, legacySaved)
check(equal(legacyLoaded.env.IWillRememberYouDB, legacySaved), "Loading a legacy save rewrote its records")
check(row(legacyLoaded.data, legacy.id).subjectClass == nil and row(legacyLoaded.data, legacy.id).subjectRoles == nil, "Loading a legacy save invented metadata")
local oldTable = reader.data.Records()[legacy.id]
local enriched = copy(legacy); enriched.subjectClass, enriched.future = "DRUID", { version = 7, labels = { "unchanged" } }
check(reader.data.Merge(enriched), "Additive metadata enrichment rejected")
check(oldTable.subjectClass == nil and oldTable.future == nil, "Merge mutated original table")
enriched.subjectClass, enriched.future.labels[1] = "MAGE", "mutated input"
check(reader.data.Records()[legacy.id].subjectClass == "DRUID" and reader.data.Records()[legacy.id].future.labels[1] == "unchanged", "Merge retained mutable caller data")
local roleAdded = copy(legacy); roleAdded.subjectRoles = "110"
check(reader.data.Merge(roleAdded), "Independent role enrichment rejected")
check(row(reader.data, legacy.id).subjectClass == "DRUID" and row(reader.data, legacy.id).subjectRoles == "110", "Enrichment lost another field")
local immutable = copy(reader.data.Records()[legacy.id])
for _, change in ipairs({ { "subjectClass", "PRIEST" }, { "subjectRoles", "001" } }) do
    local conflict = copy(immutable); conflict[change[1]] = change[2]; conflict.anotherFutureField = true
    check(not reader.data.Merge(conflict), "Metadata rewrite accepted")
    check(equal(reader.data.Records()[legacy.id], immutable), "Conflict partially changed event")
end
local defaultConflict = copy(default); defaultConflict.subjectClass = "DRUID"
check(not d.Merge(defaultConflict) and d.Records()[default.id].subjectClass == "UNKNOWN", "Committed UNKNOWN is not immutable")
check(not reader.data.Merge(legacy) and equal(reader.data.Records()[legacy.id], immutable), "Legacy relay erased metadata")
local opaque = copy(legacy); opaque.kind, opaque.id = "X", "X" .. legacy.id:sub(2)
opaque.subjectClass, opaque.subjectRoles = { future = true }, "future version"
check(reader.data.Merge(opaque) and not row(reader.data, opaque.id), "Unrelated forward event interpreted as current report metadata")

local saved = copy(reader.env.IWillRememberYouDB)
local reloaded = network():add("Reader One", nil, nil, saved)
check(equal(reloaded.env.IWillRememberYouDB, saved), "Reload modified saved metadata or forward fields")
check(row(reloaded.data, legacy.id).subjectClass == "DRUID" and row(reloaded.data, legacy.id).subjectRoles == "110", "Reload lost metadata")
saved.version = 99
local locked = network():add("Reader One", nil, nil, saved)
check(not locked.data.StorageWritable(), "Future storage was writable")
check(not locked.data.AddReport("Reported Character", locked.name, "Harassment", "Sample note.", "negative", "MAGE", "001"), "Future storage accepted metadata write")
check(equal(locked.env.IWillRememberYouDB, saved), "Future storage changed")

-- Use actual H3/E3 packets: the legacy prefix remains readable before its
-- optional metadata extension arrives, then the extension enriches it.
local modern = network()
local a, b = modern:add("Member One"), modern:add("Member Two")
local sent = report(a, "PALADIN", "111", "positive")
modern.drop = function(packet) return packet.message:sub(1, 3) == "E3/" end
check(modern:untilTrue(function() return b.data.Records()[sent.id] ~= nil end), "Base report transfer failed")
check(row(b.data, sent.id).subjectClass == nil and row(b.data, sent.id).subjectRoles == nil, "Legacy base encoding was changed")
modern.drop = nil
check(modern:untilTrue(function() local r = row(b.data, sent.id); return r and r.subjectClass == "PALADIN" and r.subjectRoles == "111" end), "Modern metadata extension transfer failed")
check(#b.data.Reports() == 1 and modern.badLengths == 0, "Extension duplicated report or exceeded packet budget")
a.online = false
local c = modern:add("Member Three")
check(modern:untilTrue(function() local r = row(c.data, sent.id); return r and r.subjectClass == "PALADIN" and r.subjectRoles == "111" end), "Modern offline-author relay lost metadata")

if released then
    local relayed = network()
    local source = relayed:add("Member One")
    local older = relayed:add("Member Two", released .. "/", "1.4.0")
    local original = report(source, "SHAMAN", "011")
    check(relayed:untilTrue(function() local r = older.data.Records()[original.id]; return r and r.subjectClass == "SHAMAN" and r.subjectRoles == "011" end), "Released older client lost optional metadata")
    check(row(older.data, original.id).subjectClass == nil, "Released fixture unexpectedly understands new fields")
    source.online = false
    local destination = relayed:add("Member Three")
    check(relayed:untilTrue(function() local r = row(destination.data, original.id); return r and r.subjectClass == "SHAMAN" and r.subjectRoles == "011" end), "Released older client did not relay metadata")
    local oldWritten = report(older)
    check(oldWritten.subjectClass == nil and oldWritten.subjectRoles == nil, "Released fixture did not create a legacy record")
    check(relayed:untilTrue(function() return row(destination.data, oldWritten.id) ~= nil end), "Old-written report failed to sync")
    check(row(destination.data, oldWritten.id).subjectClass == nil and row(destination.data, oldWritten.id).subjectRoles == nil, "Old-written record gained guessed metadata")
    check(relayed.badLengths == 0, "Released relay exceeded packet budget")
    print("Actual released-client relay passed: " .. released)
else
    print("Released-client relay skipped; pass a released addon directory to exercise its actual code.")
end
print(("%d report metadata checks passed"):format(checks))
