-- Lua 5.1: lua tests/report_identity.lua (also accepts an absolute script path).
local root = (arg[0]:gsub("\\", "/")):match("^(.*)tests/report_identity.lua$") or ""
local checks = 0
local function check(value, label) assert(value, label); checks = checks + 1 end
local function fixture(forever)
    local h = { at = 100, units = {}, history = {}, runs = {}, profiles = {}, frames = {}, results = {}, sent = {}, saved = {} }
    local e = setmetatable({}, { __index = _G }); e._G = e
    e.UNKNOWN, e.UNKNOWNOBJECT = "Unknown", "Unknown"
    e.GetBuildInfo = function() return "", "", "", forever and 16001 or 11507 end
    e.GetNormalizedRealmName = function() return "RealmOne" end
    e.GetTime = function() return h.at end
    e.GetServerTime = function() return 1800000000 + h.at end
    e.time = e.GetServerTime
    e.UnitName = function(unit) local u = h.units[unit]; if u then return u.name, u.second end end
    e.UnitClass = function(unit) local u = h.units[unit]; if u then return u.localized, u.class end end
    e.UnitGroupRolesAssigned = function(unit) local u = h.units[unit]; return u and u.role or "NONE" end
    e.UnitIsPlayer = function(unit) return h.units[unit] ~= nil and h.units[unit].player ~= false end
    e.UnitIsVisible, e.UnitIsConnected = e.UnitIsPlayer, e.UnitIsPlayer
    e.UnitIsUnit = function(left, right) return h.units[left] and h.units[left] == h.units[right] or false end
    e.UnitLevel = function() return 42 end
    e.IsInRaid = function() return false end
    e.IsInInstance = function() return h.inside, "party" end
    e.GetInstanceInfo = function() return "Test Dungeon", "party", 1, nil, nil, nil, nil, 36 end
    e.CreateFrame = function()
        local f = { events = {}, scripts = {} }
        function f:RegisterEvent(event) self.events[event] = true end
        function f:SetScript(event, fn) self.scripts[event] = fn end
        h.frames[#h.frames + 1] = f
        return f
    end
    local A = {}
    local function load(name) setfenv(assert(loadfile(root .. name .. ".lua")), e)("IWillRememberYou", A) end
    load("Data")
    local D = A.Data
    D.StorageWritable = function() return true end
    D.CharacterKey = function() return "fixture-character" end
    D.Channel = function() return nil end
    D.LocalStore = function(key, create)
        if create and not h.saved[key] then h.saved[key] = {} end
        return h.saved[key]
    end
    e.IWillRememberYouDB = {}
    A.History = { List = function() return h.history end }
    A.Runs = { List = function() return h.runs end }
    A.Availability = { Get = function(name) return h.profiles[name:lower()] end }
    load("ReportIdentity")
    h.A, h.env, h.load = A, e, load
    function h.event(event)
        for _, f in ipairs(h.frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event) end end
    end
    function h.tick(seconds)
        h.at = h.at + seconds
        for _, f in ipairs(h.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end end
    end
    function h.who(modern)
        local count = function() return #h.results end
        local info = function(index)
            local r = h.results[index]
            if modern then return r end
            if r then return r.fullName, "", 42, "Human", r.classStr, "Test Zone", r.filename end
        end
        local send = function(query) h.sent[#h.sent + 1] = query end
        if modern then e.C_FriendList = { GetNumWhoResults = count, GetWhoInfo = info, SendWho = send }
        else e.GetNumWhoResults, e.GetWhoInfo, e.SendWho = count, info, send end
    end
    return h
end

local h = fixture(); local I = h.A.ReportIdentity
check(I.ClassLabel(nil) == "Unknown" and I.ClassLabel("FAKE") == "Unknown", "unknown class fallback")
check(I.ClassLabel("mage") == "Mage" and I.ClassLabel("Death Knight") == "Death Knight", "canonical class labels")
check(I.Classes()[1].token == "UNKNOWN" and #I.Classes() == 14, "class dropdown includes Unknown and canonical classes")
check(I.RolesLabel("101") == "Tank, Damage" and I.RolesLabel("000") == "Unknown", "multiple role display")
check(I.RolesLabel("1000") == "Unknown" and I.RolesLabel(nil) == "Unknown", "bad masks are unknown")
h.units.target = { name = "Alicia", class = "PALADIN", role = "NONE" }
h.units.party1 = { name = "Alice", second = "RealmTwo", class = "DRUID", role = "TANK" }
check(I.Resolve("Alice").classToken == "UNKNOWN", "partial names and foreign realms do not match")
local r = I.Resolve("alice-RealmTwo")
check(r.classToken == "DRUID" and r.roles == "100", "exact group identity and assigned role")
r = I.Resolve("Alicia")
check(r.classToken == "PALADIN" and r.roles == "000", "class never implies role")
h.units.target = { name = "Creature", class = "MAGE", player = false }
check(I.Resolve("Creature").classToken == "UNKNOWN", "non-player target ignored")
h.units.target = { name = "Alice", class = "MAGE", role = "DAMAGER" }
h.history = { { name = "Alice-RealmOne", classToken = "PRIEST", roles = "010", at = 50 } }
r = I.Resolve("Alice")
check(r.classToken == "MAGE" and r.roles == "001", "current observed data takes priority over history")
h.units = {}
h.history = { { name = "Alice-RealmOne", at = 70 } }
h.runs = { { startedAt = 50, members = { { name = "Alice-RealmOne", classToken = "PRIEST", roles = "010", lastSeen = 60 } } } }
r = I.Resolve("Alice")
check(r.classToken == "PRIEST" and r.roles == "010", "old rows without metadata do not hide known previous run metadata")
check(h.history[1].classToken == nil and h.history[1].roles == nil, "lookup does not retrofill prior records")
h.profiles["alice-realmone"] = { classToken = "PRIEST", primary = "Healer", secondary = "Damage" }
r = I.Resolve("Alice")
check(r.classToken == "PRIEST" and r.roles == "011", "actual teammate can use published roles")
h.profiles["stranger-realmone"] = { classToken = "WARRIOR", primary = "Tank" }
check(I.Resolve("Stranger").roles == "000", "unobserved guild member is not team evidence")
h.units.party1 = { name = "Stranger", class = "WARRIOR", role = "NONE" }
check(I.Resolve("Stranger").roles == "100", "current teammate can use published roles")
h.env.UnitClass = function() error("restricted") end
check(I.FromUnit("party1").classToken == "UNKNOWN", "restricted unit API is guarded")
h.env.issecretvalue = function(value) return value == "hidden" end
h.units.party1.second = "hidden"
check(I.FromUnit("party1") == nil, "hidden realm cannot become a local-realm match")

local f = fixture(true); local F = f.A.ReportIdentity
f.units.party1 = { name = "Alice", second = "Ember", class = "MAGE", role = "DAMAGER" }
check(F.Resolve("Alice Ember").classToken == "MAGE", "Forever surname from UnitName is joined")
check(F.Resolve("Alice").classToken == "UNKNOWN", "Forever first name alone does not match surname")
f.units.player = { name = "Fixture", second = "Player", class = "PRIEST" }
f.inside = true
f.load("History")
check(f.A.History.Capture(), "new teammate capture succeeds")
local team = f.A.History.List()[1]
check(team.name == "Alice Ember" and team.classToken == "MAGE" and team.roles == "001", "teammate history persists observed class and role")
f.units.party1.role = "NONE"
f.A.History.Capture()
check(team.roles == "001", "temporarily unavailable role does not erase earlier observation")
f.load("Runs")
local run = f.A.Runs.Capture()
check(run.members['alice ember'].classToken == "MAGE", "run capture persists class")
f.units.party1.role = "HEALER"
f.A.Runs.Capture()
check(run.members['alice ember'].roles == "010", "run capture persists newly observed role")

local function noCallback() error("unexpected callback") end
h = fixture(); I = h.A.ReportIdentity
local ok, status = I.RequestWho("Alice", noCallback)
check(not ok and status == "unavailable", "missing WHO APIs fail safely")
h.who(true)
h.env.C_FriendList.SetWhoToUi = function() error("WHO routing must not change") end
h.results = { { fullName = "Alice-RealmTwo", filename = "MAGE", classStr = "Mage" },
    { fullName = "Alicia-RealmOne", filename = "PRIEST", classStr = "Priest" } }
check(I.Resolve("Alice").classToken == "UNKNOWN", "cached WHO requires exact full identity")
h.results[#h.results + 1] = { fullName = "Alice-RealmOne", filename = "MAGE" }
local calls = {}
local function callback(name, info, outcome) calls[#calls + 1] = { name = name, info = info, status = outcome } end
ok, status = I.RequestWho("Alice", callback)
check(ok and status == "cached" and #h.sent == 0 and #calls == 1, "cached WHO completes immediately without sending")
check(calls[1].info.classToken == "MAGE" and calls[1].info.roles == "000", "WHO supplies class only")
h.results = {}
ok, status = I.RequestWho("Alice", callback)
check(ok and status == "pending" and h.sent[1] == 'n-"Alice"', "explicit request sends a quoted name query")
ok, status = I.RequestWho("Bob", noCallback)
check(not ok and status == "busy" and #h.sent == 1, "pending WHO request is not replaced")
h.results = { { fullName = "Alice-RealmTwo", filename = "DRUID" } }
h.event("WHO_LIST_UPDATE")
check(#calls == 1, "unrelated WHO event cannot finish another identity")
h.results = { { fullName = "Alice-RealmOne", filename = "MAGE" } }
h.event("WHO_LIST_UPDATE")
check(#calls == 2 and calls[2].name == "Alice-RealmOne" and calls[2].status == "found", "callback keeps original identity for stale-form guard")
h.event("WHO_LIST_UPDATE")
check(#calls == 2, "duplicate results do not repeat callback")
h.results = {}
ok, status = I.RequestWho("Bob", noCallback)
check(not ok and status == "cooldown", "WHO queries throttled for 30 seconds")
h.tick(30)
ok, status = I.RequestWho("Bob", callback)
check(ok and status == "pending", "WHO request permitted after cooldown")
h.tick(8)
check(#calls == 3 and calls[3].name == "Bob-RealmOne" and calls[3].info == nil and calls[3].status == "timeout", "WHO timeout returns original identity with no invented result")
h.results = { { fullName = "Bob-RealmOne", filename = "WARRIOR" } }
h.event("WHO_LIST_UPDATE")
check(#calls == 3, "late result after timeout does not call stale request")
h.results = {}; h.tick(22)
ok, status = I.RequestWho("Charlie", callback)
h.results = { { fullName = "Charlie-RealmOne", classStr = "Hunter" } }
h.tick(0.2)
check(calls[4].info.classToken == "HUNTER", "poll finds results when client sends no WHO event")
h.results = {}; h.tick(30)
h.env.C_FriendList.SendWho = function() error("restricted") end
ok, status = I.RequestWho("Dora", noCallback)
check(not ok and status == "failed" and not h.frames[1].scripts.OnUpdate, "restricted send fails without leaving pending callback")

h = fixture(true); I = h.A.ReportIdentity; h.who(false)
h.results = { { fullName = "Alice Ember", classStr = "Mage", filename = "MAGE" } }
check(I.Resolve("Alice Ember").classToken == "MAGE", "legacy WHO tuple supported")
h.results = {}
ok, status = I.RequestWho("Alice Ember", callback)
check(ok and status == "pending" and h.sent[1] == 'n-"Alice Ember"', "Forever surname preserved in WHO filter")
ok, status = I.RequestWho('Alice" g-"Guild', noCallback)
check(not ok and status == "invalid", "WHO filter injection rejected by real name validator")
print("report identity: " .. checks .. " checks passed")
