-- Lua 5.1: lua tests/guild_channel_note.lua
local root = (arg[0]:gsub("\\", "/")):match("^(.*)tests/guild_channel_note.lua$") or ""
local checks = 0
local CODE, OTHER = "AABBCCDDEEFF0011", "1122334455667788"
local hidden = {}
local function check(value, label) assert(value, label); checks = checks + 1 end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}; for key, entry in pairs(value) do result[key] = copy(entry) end; return result
end
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not same(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end
local function fixture(saved)
    local h = { guild = "Example Guild", member = true, rows = {}, reads = 0 }
    local e = setmetatable({}, { __index = _G }); e._G = e
    e.IWillRememberYouDB = saved
    e.GetBuildInfo = function() return "", "", "", 16001 end
    e.GetCurrentRegion = function() return 3 end
    e.GetRealmName = function() return "Evergreen" end
    e.GetNormalizedRealmName = e.GetRealmName
    e.UnitName = function() return "Fixture", "Player" end
    e.UnitFactionGroup = function() return "Alliance" end
    e.IsInGuild = function() return h.member end
    e.GetGuildInfo = function() return h.guild, "Member", 1, "Evergreen" end
    e.GetNumGuildMembers = function(includeOffline) h.includeOffline = includeOffline; return #h.rows end
    e.GetGuildRosterInfo = function(index)
        h.reads = h.reads + 1
        local r = h.rows[index]
        if h.onRead then h.onRead(index) end
        if r then return r.name, "Member", 1, 60, "Priest", "Test Zone", r.note, r.officer, r.online end
    end
    e.SetGuildRosterShowOffline = function() error("must not change the user's filter") end
    e.issecretvalue = function(value) return value == hidden end
    local A = {}
    for _, file in ipairs({ "Data", "GuildChannelNote" }) do
        setfenv(assert(loadfile(root .. file .. ".lua")), e)("IWillRememberYou", A)
    end
    A.Data.Init()
    h.A, h.env = A, e
    return h
end

local h = fixture(); local D, N = h.A.Data, h.A.GuildChannelNote
check(D.CanAutoJoin() and not D.Channel(), "fresh guild can discover first channel")
h.rows = { { name = "Ada Member", note = " aabb-ccdd eeff-0011 ", officer = OTHER, online = false } }
local code, message = N.Find()
check(code == CODE and h.includeOffline == true, "offline-inclusive lookup reads formatted public note")
check(not message:find(CODE, 1, true), "feedback does not echo private invite code")
check(not D.Channel(), "finding a note does not join")
check(N.TryJoin() and D.Channel() == CODE, "first setup joins discovered channel")
check(not D.CanAutoJoin() and not N.TryJoin(), "active channel cannot be auto-replaced")
h.rows[1].note = OTHER
check(not N.TryJoin() and D.Channel() == CODE, "later note edit does not switch channels")
check(D.Leave() and not D.CanAutoJoin() and not N.TryJoin(), "leaving retains channel history and blocks auto-rejoin")
local reloaded = fixture(copy(h.env.IWillRememberYouDB))
reloaded.rows = h.rows
check(not reloaded.A.Data.CanAutoJoin() and not reloaded.A.GuildChannelNote.TryJoin(), "intentional leave survives reload without new saved fields")
check(reloaded.A.GuildChannelNote.Find() == OTHER, "explicit discovery remains available after leave")
check(reloaded.A.Data.Join(reloaded.A.GuildChannelNote.Find()) and reloaded.A.Data.Channel() == OTHER, "manual rejoin remains possible")

h = fixture(); D, N = h.A.Data, h.A.GuildChannelNote
for _, invalid in ipairs({ "", "Channel: " .. CODE, CODE .. "x", CODE:sub(1, 15), CODE .. "A", "AABB\tCCDDEEFF0011", "AABB\nCCDDEEFF0011", "|cff000000" .. CODE, "https://example.invalid/" .. CODE }) do
    h.rows = { { name = "Ada Member", note = invalid, officer = CODE } }
    check(not N.Find() and not N.TryJoin(), "only whole public-note codes accepted: " .. #invalid .. " bytes")
end
h.rows = { { name = "Ada Member", officer = CODE } }
check(not N.Find(), "officer-only note is never accepted")
h.rows = { { name = "Ada Remember", note = CODE }, { name = "Zed Memberton", note = CODE }, { name = "Member", note = CODE }, { name = "Member Else", note = CODE } }
check(not N.Find(), "surname must be exactly Member, not prefix, substring, or first name")
h.rows = { { name = "  Ada   mEmBeR-OtherRealm  ", note = CODE } }
check(N.Find() == CODE, "canonical surname handles case, spaces, and realm suffix")
h.env.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = ":" } }
h.rows = { { name = "Ada:Member", note = CODE } }
check(N.Find() == CODE, "client surname separator is normalized")
h.env.Constants = nil
h.rows = { { name = "Ada Member", note = CODE }, { name = "Zed Member", note = "aabb-ccdd-eeff-0011" } }
check(N.Find() == CODE, "multiple agreeing Member notes accepted")
h.rows[2].note = OTHER
code, message = N.Find()
check(not code and message:find("conflicting", 1, true), "conflicting valid codes are ambiguous")
check(not N.TryJoin() and not D.Channel(), "ambiguous note cannot autojoin")
h.rows = { { name = "Ada Member", note = "invalid" }, { name = "Zed Member", note = CODE }, { name = "Quiet Member", note = hidden } }
check(N.Find() == CODE, "invalid and restricted notes do not hide another valid candidate")
h.rows = { { name = hidden, note = OTHER }, { name = "Zed Member", note = CODE } }
check(not N.Find(), "restricted roster identity cannot be ruled out as a conflicting candidate")
h.rows = { { name = "Ada Member", note = CODE }, {} }
check(not N.Find(), "partial roster is deferred even after seeing a candidate")
h.rows = {}
check(not N.Find(), "empty unloaded roster is deferred")
h.rows = { { name = "Ada Member", note = CODE } }
h.env.GetNumGuildMembers = function(arg) if arg ~= nil then error("no arguments supported") end; return #h.rows end
check(N.Find() == CODE, "count API falls back when legacy argument is rejected")
h.env.GetNumGuildMembers = function() return hidden end
check(not N.Find(), "restricted count is deferred")
h.env.GetNumGuildMembers = function() return 1 end
h.env.GetGuildRosterInfo = function() error("restricted") end
check(not N.Find(), "restricted roster API is guarded")
h.env.GetGuildRosterInfo = nil
check(not N.Find(), "unavailable roster API is guarded")

h = fixture(); D, N = h.A.Data, h.A.GuildChannelNote
h.rows = { { name = "Ada Member", note = CODE } }
check(N.Find() == CODE, "initial loaded roster can be used")
h.guild = "Another Example Guild"
check(not N.Find() and not N.TryJoin(), "changed guild cannot use previous guild cached roster")
h.rows = { { name = "Zed Member", note = OTHER } }
check(not N.Find(), "new rows remain gated until roster update event")
N.RosterUpdated()
check(N.Find() == OTHER and N.TryJoin() and D.Channel() == OTHER, "fresh roster enables discovery in any new guild")
h.member = false
check(not N.Find(), "not-in-guild state is rejected")
h.member = true
check(not N.Find(), "rejoining a guild waits for a fresh roster")
N.RosterUpdated()
check(N.Find() == OTHER, "fresh roster restores discovery after rejoin")

h = fixture(); D, N = h.A.Data, h.A.GuildChannelNote
h.rows = { { name = "Ada Member", note = CODE } }
h.onRead = function() h.guild = "Changed During Read" end
check(not N.Find(), "scope changing during scan invalidates the result")
h.onRead = nil; N.RosterUpdated()
local calls = 0
h.A.ChannelChanged = function() calls = calls + 1; check(not N.TryJoin(), "recursive channel-change callback is guarded") end
check(N.TryJoin() and calls == 1 and D.Channel() == CODE, "join emits one channel-change callback")

h = fixture(); D, N = h.A.Data, h.A.GuildChannelNote
h.rows = { { name = "Ada Member", note = CODE } }
local allowed, checksBeforeWrite = D.CanAutoJoin, 0
D.CanAutoJoin = function()
    checksBeforeWrite = checksBeforeWrite + 1
    if checksBeforeWrite == 2 then D.Join(OTHER) end
    return allowed()
end
check(not N.TryJoin() and D.Channel() == OTHER, "manual channel selected during discovery is preserved")

h = fixture({ version = 99, guilds = {} }); D, N = h.A.Data, h.A.GuildChannelNote
h.rows = { { name = "Ada Member", note = CODE } }
local before = copy(h.env.IWillRememberYouDB)
check(not D.CanAutoJoin() and not N.TryJoin() and same(before, h.env.IWillRememberYouDB), "future storage stays read-only and unchanged")
h = fixture(); D, N = h.A.Data, h.A.GuildChannelNote
local key = D.GuildKey()
h.env.IWillRememberYouDB.guilds[key] = { channels = "invalid" }
check(not D.CanAutoJoin(), "malformed existing channel data is not overwritten")
h.env.IWillRememberYouDB.guilds[key] = { channels = {}, active = "broken" }
check(not D.CanAutoJoin(), "invalid active choice is not silently repaired")
h.env.IWillRememberYouDB.guilds[key] = { channels = { old = false } }
check(not D.CanAutoJoin(), "even malformed prior history blocks automatic setup")
h.env.GetGuildInfo = function() error("restricted") end
check(not D.CanAutoJoin() and not N.Find() and not N.TryJoin(), "restricted guild scope is guarded by discovery and first-setup checks")
print("guild channel note: " .. checks .. " checks passed")
