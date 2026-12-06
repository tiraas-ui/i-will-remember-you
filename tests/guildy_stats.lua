-- Lua 5.1: lua tests/guildy_stats.lua [addon-directory]
-- Real saved-data, roster, shared codec/merge and event tracking; no game/network.
local base = ((arg or {})[1] or ".") .. "/"
local checks, hidden = 0, {}
local CODE, OTHER = "0102030405060708", "AABBCCDDEEFF0011"
local function check(value, message) assert(value, message); checks = checks + 1 end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}; for key, item in pairs(value) do result[key] = copy(item) end; return result
end
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not same(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end
local function fixture(saved, options)
    local w = {name="Alice Ember", guild="Example Guild", clock=100, at=1796500000,
        status=0, frames={}, member=true, hooks=0,
        roster={
            {name="Alice Ember", class="PRIEST", online=true},
            {name="Bram Cinder", class="WARLOCK", online=true},
            {name="Cora Ash", class="WARLOCK", online=true},
            {name="Della Frost", class="MAGE", online=true},
            {name="Evan Moss", class="DRUID", online=false},
        }}
    for key, value in pairs(options or {}) do w[key] = copy(value) end
    local env = setmetatable({}, {__index=_G}); env._G = env
    env.IWillRememberYouDB = copy(saved)
    env.GetBuildInfo = function() return "1.60.1", "00000", "", 16001 end
    env.GetCurrentRegion = function() return 3 end
    env.GetRealmName = function() return "Evergreen" end
    env.GetNormalizedRealmName = env.GetRealmName
    env.GetRealmID = function() return 12 end
    env.UnitGUID = function(unit) return unit == "player" and "Player-12-00000001" or nil end
    env.UnitName = function(unit) if unit == "player" then return w.name end end
    env.UnitClass = function(unit)
        if unit == "player" then
            for _, row in ipairs(w.roster) do if row.name == w.name then return row.class, row.class end end
        end
    end
    env.UnitLevel = function() return 60 end
    env.UnitFactionGroup = function() return "Alliance" end
    env.UnitIsUnit = function(a,b) return a == b end
    env.IsInGuild = function() return w.member end
    env.GetGuildInfo = function() return w.guild, "Member", 1, "Evergreen" end
    env.GetNumGuildMembers = function() return #w.roster end
    env.GetGuildRosterInfo = function(i)
        local r = w.roster[i]
        if r then return r.name, "Member", 1, 60, r.class, "", "", "", r.online, 0, r.class end
    end
    env.SetGuildRosterShowOffline = function() error("Stats must not change the social frame filter") end
    env.GetTime = function() return w.clock end
    env.GetServerTime = function() return w.at + math.floor(w.clock) end
    env.time = env.GetServerTime
    env.issecretvalue = function(value) return value == hidden end
    env.Enum = {SummonStatus={None=0, Pending=1, Accepted=2, Declined=3},
        SummonReason={Spell=0, Scenario=1}}
    env.CreateFrame = function()
        local frame = {events={}, scripts={}}
        function frame:RegisterEvent(event) self.events[event]=true end
        function frame:UnregisterEvent(event) self.events[event]=nil end
        function frame:SetScript(event, fn) self.scripts[event]=fn end
        w.frames[#w.frames+1]=frame
        return frame
    end
    env.hooksecurefunc = function(object, name, fn)
        if type(object) == "string" then object, name, fn = env, object, name end
        local old = assert(object[name], "Cannot hook missing function")
        object[name] = function(...)
            local result = {old(...)}
            fn(...)
            return unpack(result)
        end
        w.hooks = w.hooks + 1
    end
    env.C_SummonInfo = {
        GetSummonConfirmSummoner=function() return w.offer and w.offer.caster end,
        GetSummonConfirmTimeLeft=function() return w.offer and math.max(0,w.offer.expires-w.clock) or 0 end,
        GetSummonReason=function() return w.offer and w.offer.reason or 0 end,
        ConfirmSummon=function()
            -- The caller must cache metadata before the protected function runs.
            w.offer=nil; w.status=2; w.confirmCalls=(w.confirmCalls or 0)+1
        end,
        CancelSummon=function() w.offer=nil; w.status=3 end,
    }
    env.C_IncomingSummon = {IncomingSummonStatus=function(unit) return unit == "player" and w.status or 0 end}
    if options and options.noHook then env.hooksecurefunc=nil end
    env.C_Timer = {After=function(_, fn) fn() end}
    env.print = function() end
    local ns = {}
    ns.Changed = function() w.changes=(w.changes or 0)+1 end
    ns.ChannelChanged = function()
        if ns.Shared then ns.Shared.Reset() end
        if ns.MemberStats then ns.MemberStats.ScopeChanged() end
    end
    for _, file in ipairs({"Data.lua", "Availability.lua", "Shared.lua", "MemberStats.lua"}) do
        setfenv(assert(loadfile(base .. file)), env)("IWillRememberYou", ns)
    end
    ns.Data.Init()
    if not options or options.join ~= false then ns.Data.Join(CODE) end
    w.env, w.ns, w.stats, w.shared, w.data = env, ns, ns.MemberStats, ns.Shared, ns.Data
    function w:Event(event, ...)
        for _, f in ipairs(self.frames) do
            if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f,event,...) end
        end
    end
    function w:Offer(caster, seconds)
        self.clock=self.clock+5; self.status=1
        self.offer={caster=caster or "Bram Cinder", expires=self.clock+(seconds or 120), reason=0}
        self:Event("CONFIRM_SUMMON")
    end
    function w:Accept()
        self.env.C_SummonInfo.ConfirmSummon()
        self:Event("INCOMING_SUMMON_CHANGED", "player")
    end
    function w:Row(name)
        for _, row in ipairs(self.stats.Rows()) do if row.name == name then return row end end
    end
    function w:Total()
        local count=0
        for _, row in ipairs(self.stats.Rows()) do count=count+row.beenSummoned end
        return count
    end
    function w:FirstRecord()
        for key, value in pairs(self.shared.Get("summonstats")) do return value,key end
    end
    w:Event("PLAYER_LOGIN")
    w:Event("PLAYER_ENTERING_WORLD")
    return w
end
local function transfer(from,to)
    for key,value in pairs(from.shared.Get("summonstats")) do
        check(to.shared.Put("summonstats",key,value), "Shared record transfers through real validator/merge")
    end
end

local w = fixture()
check(#w.stats.Rows()==5, "All loaded current guild members have rows before any summons")
check(w:Row("Evan Moss").summoned==0 and w:Row("Evan Moss").beenSummoned==0, "Offline member remains visible with zero counts")
check(w:Total()==0 and w:Row("Bram Cinder").summoned==0, "Fresh guild has zero summon totals")
check(type(w.stats.Status())=="string" and #w.stats.Status()>0, "Window can explain recording coverage")
w:Offer()
check(w:Total()==0, "A pending offer alone is not a summon credit")
w:Event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Test", 698)
w:Event("COMBAT_LOG_EVENT_UNFILTERED")
check(w:Total()==0, "Ritual casts and arbitrary combat log activity cannot inflate accepted counts")
w:Accept()
check(w:Row("Bram Cinder").summoned==1 and w:Row("Alice Ember").beenSummoned==1, "Accepted summon credits caster and recipient exactly once")
check(w:Row("Bram Cinder").beenSummoned==0 and w:Row("Alice Ember").summoned==0, "Given and received stats are not swapped")
check(w:Total()==1, "Secure posthook still attributes offer after native metadata was cleared")
w:Event("INCOMING_SUMMON_CHANGED", "player"); w.env.C_SummonInfo.ConfirmSummon()
check(w:Total()==1, "Repeated acceptance notifications and callbacks are idempotent")
w:Offer(); w:Event("CONFIRM_SUMMON"); w:Accept()
check(w:Total()==2 and w:Row("Bram Cinder").summoned==2, "A separate offer counts once even when announced twice")
w:Offer("Cora Ash"); w:Accept()
check(w:Row("Cora Ash").summoned==1 and w:Row("Alice Ember").beenSummoned==3, "Two different guild warlocks get separate credit")

local saved=copy(w.env.IWillRememberYouDB)
local reloaded=fixture(saved)
check(reloaded:Total()==3 and reloaded:Row("Bram Cinder").summoned==2, "Counters persist through full module reload")
reloaded:Offer(); reloaded:Accept()
check(reloaded:Total()==4 and reloaded:Row("Bram Cinder").summoned==3, "Reload keeps the same cumulative source counter")
local receiver=fixture(nil,{name="Evan Moss"})
transfer(reloaded, receiver); transfer(reloaded, receiver)
check(receiver:Row("Alice Ember").beenSummoned==4 and receiver:Row("Bram Cinder").summoned==3, "Repeated shared delivery does not add peer totals twice")
transfer(w, receiver)
check(receiver:Total()==4, "A delayed lower counter cannot roll back shared totals")
receiver:Offer(); receiver:Accept()
check(receiver:Row("Bram Cinder").summoned==4 and receiver:Row("Evan Moss").beenSummoned==1, "A second recipient independently credits the same caster")
transfer(receiver,reloaded)
check(reloaded:Row("Bram Cinder").summoned==4 and reloaded:Total()==5, "Independent recipient counters aggregate correctly")

local otherInstall=fixture()
otherInstall:Offer(); otherInstall:Accept()
local original=otherInstall:FirstRecord()
local oldRecords=reloaded.shared.Get("summonstats")
local foundOrigin=false
for _,entry in pairs(oldRecords) do if entry.origin==original.origin then foundOrigin=true end end
check(not foundOrigin, "Independent installations receive independent counter origins")
transfer(otherInstall,reloaded)
check(reloaded:Total()==6, "Different installation observations aggregate instead of replacing old history")

local caseA,caseB=fixture(),fixture()
local canonical,variant=copy(original),copy(original)
variant.caster=variant.caster:lower(); variant.recipient=variant.recipient:lower()
variant.count=3; variant.startedAt=variant.startedAt-10; variant.updatedAt=variant.updatedAt+10
local caseKey=caseA.stats.Key(canonical.origin,canonical.caster,canonical.recipient)
check(caseA.shared.Put("summonstats",caseKey,canonical) and caseB.shared.Put("summonstats",caseKey,variant),
    "Valid case variants can arrive in opposite orders on two peers")
transfer(caseA,caseB); transfer(caseB,caseA)
local mergedA,mergedB=caseA.shared.Get("summonstats")[caseKey],caseB.shared.Get("summonstats")[caseKey]
check(same(mergedA,mergedB) and caseA.shared.Hash(mergedA)==caseB.shared.Hash(mergedB),
    "Case-only identities converge to identical records and hashes after reciprocal merges")
check(mergedA.count==3 and mergedA.startedAt==variant.startedAt and mergedA.updatedAt==variant.updatedAt,
    "Converged record preserves maximum count and full observation interval")
check(caseA:Row("Bram Cinder").summoned==3 and caseB:Row("Alice Ember").beenSummoned==3,
    "Case-variant shared snapshots still credit canonical roster members")

w=fixture()
w:Offer(); w.status=2; w.offer=nil; w:Event("INCOMING_SUMMON_CHANGED","player")
check(w:Total()==1, "Accepted status alone can confirm a cached local offer")
w:Event("INCOMING_SUMMON_CHANGED","player")
check(w:Total()==1, "Repeated accepted status cannot duplicate the cached offer")
w:Event("PLAYER_LOGIN"); w:Event("PLAYER_ENTERING_WORLD")
check(w.hooks==1, "Login and zone events do not install multiple secure acceptance hooks")
w:Offer(); w.status=2; w:Event("INCOMING_SUMMON_CHANGED","party2")
check(w:Total()==1, "Remote unit statuses cannot borrow the local player's offer")
w.status=3; w:Event("INCOMING_SUMMON_CHANGED","player"); w.env.C_SummonInfo.ConfirmSummon()
check(w:Total()==1, "Declined offers cannot be credited by a later callback")
w:Offer(nil,1); w.clock=w.clock+2; w:Accept()
check(w:Total()==1, "Expired offer cannot be credited")
w:Offer(); w:Event("CANCEL_SUMMON"); w.env.C_SummonInfo.ConfirmSummon()
check(w:Total()==1, "Cancelled offer cannot be credited by a stale callback")
w:Offer("Della Frost"); w:Accept()
check(w:Total()==1, "Non-warlock source is not treated as a guild warlock")
w:Offer("Outsider Ember"); w:Accept()
check(w:Total()==1, "Nonmember source is excluded")
w:Offer("Alice Ember"); w:Accept()
check(w:Total()==1, "Self-summon cannot create credits")
w:Offer("bram cinder"); w:Accept()
check(w:Total()==2 and w:Row("Bram Cinder").summoned==2, "Case variants resolve to current roster identity")
w:Offer(); w:Offer("Cora Ash"); w:Accept()
check(w:Row("Cora Ash").summoned==1 and w:Row("Bram Cinder").summoned==2, "Replacement offer credits its actual caster")
w=fixture(nil,{noHook=true}); w:Offer(); w:Accept()
check(w.hooks==0 and w:Total()==1, "Accepted status records when secure posthook is unavailable")
w=fixture(); w:Offer(); w:Event("PLAYER_ENTERING_WORLD"); w:Accept()
check(w:Total()==1, "Zoning between offer and acceptance preserves the valid cached request")

w=fixture()
w:Offer(); w.data.Join(OTHER); w:Accept()
check(w:Total()==0, "Pending receipt cannot cross a guild channel change")
w.data.Join(CODE); check(w:Total()==0, "Changing back does not resurrect discarded pending receipt")
w:Offer(); w:Accept(); check(w:Total()==1, "Original channel still accepts new observations")
w.data.Join(OTHER); check(w:Total()==0, "Counters remain isolated by invite channel")
w:Offer(); w:Accept(); check(w:Total()==1, "Second channel gets its own counter")
w.data.Join(CODE); check(w:Total()==1, "Returning to original channel restores only its history")
w:Offer(); w.guild="Another Example Guild"; w.data.RosterChanged(); w.stats.ScopeChanged(); w.data.Join(CODE); w:Accept()
check(w:Total()==0, "Pending receipt and history cannot cross guild boundaries")
w:Offer(); w:Accept(); check(w:Total()==1, "New guild can record its own accepted summons")
w.member=false; w.data.RosterChanged(); w.stats.ScopeChanged()
check(#w.stats.Rows()==0, "Guildless character is not shown a previous guild's roster")
w:Offer(); w:Accept(); check(w:Total()==0, "Guildless acceptance cannot create guild totals")

w=fixture(nil,{join=false}); w:Offer(); w:Accept()
check(w:Total()==0, "A member without a joined guild channel cannot write shared counters")
w=fixture(); w:Offer(); w.roster[2].class="MAGE"; w.data.RosterChanged(); w:Accept()
check(w:Total()==0, "Caster eligibility is checked again at acceptance")
w=fixture(); w:Offer(); table.remove(w.roster,2); w.data.RosterChanged(); w:Accept()
check(w:Total()==0, "Caster leaving the guild before acceptance is not credited")
w=fixture(); w.env.C_SummonInfo.GetSummonConfirmSummoner=function() return hidden end
w:Offer(); w:Accept(); check(w:Total()==0, "Restricted summoner identity is ignored")
w=fixture(); w.env.C_SummonInfo.GetSummonConfirmTimeLeft=function() return hidden end
w:Offer(); w:Accept(); check(w:Total()==0, "Restricted expiry cannot create an unbounded pending offer")
w=fixture(); w.env.C_SummonInfo.GetSummonConfirmSummoner=function() error("unavailable") end
local guarded=pcall(function() w:Offer(); w:Accept() end)
check(guarded and w:Total()==0, "Throwing summon API fails closed without breaking event dispatch")
w=fixture(); w.env.C_SummonInfo.GetSummonConfirmSummoner=nil
w:Offer(); w:Accept(); check(w:Total()==0, "Missing summoner API is safely ignored")
w=fixture(); w.env.C_SummonInfo.GetSummonConfirmTimeLeft=function() return 0/0 end
w:Offer(); w:Accept(); check(w:Total()==0, "NaN expiry cannot create a pending offer that never expires")
for _,reason in ipairs({1,99,hidden}) do
    w=fixture(); w.env.C_SummonInfo.GetSummonReason=function() return reason end
    w:Offer(); w:Accept()
    check(w:Total()==0, "Scenario, unknown, and restricted summon reasons are excluded")
end
w=fixture(); w.env.C_SummonInfo.GetSummonReason=function() return nil end
w:Offer(); w:Accept(); check(w:Total()==0, "Present reason API with unavailable result fails closed")
w=fixture(); w.env.C_SummonInfo.GetSummonReason=function() error("reason unavailable") end
w:Offer(); w:Accept(); check(w:Total()==0, "Throwing reason API fails closed")
w=fixture(); w.env.C_SummonInfo.GetSummonReason=nil
w:Offer(); w:Accept(); check(w:Total()==1, "Clients without optional reason API can still record attributed accepted summons")
w=fixture(); w:Offer(); w.env.C_IncomingSummon.IncomingSummonStatus=function() return hidden end
w:Event("INCOMING_SUMMON_CHANGED","player")
check(w:Total()==0, "Restricted summon status is not treated as acceptance")

w=fixture(); w:Offer(); w:Accept()
local valid,key=w:FirstRecord()
check(w.stats.ValidRecord(key,valid), "Locally recorded snapshot passes the shared validator")
for _,count in ipairs({-1,0,1.5,math.huge,2147483648}) do
    local bad=copy(valid); bad.count=count
    check(not w.shared.Put("summonstats",key,bad), "Invalid shared counter is rejected: "..tostring(count))
end
local bad=copy(valid); bad.version=99
check(not w.shared.Put("summonstats",key,bad), "Future record version is not interpreted as current stats")
bad=copy(valid); bad.recipient="|cffff0000Injected"
check(not w.shared.Put("summonstats",key,bad), "Markup cannot enter member names through sync")
bad=copy(valid); bad.origin="changed"
check(not w.shared.Put("summonstats",key,bad), "Invalid origin and mismatched key cannot replace valid record")
bad=copy(valid); bad.caster="Della Frost"
check(not w.shared.Put("summonstats",key,bad), "A mismatched caster cannot replace another pair's record")
local before=copy(w.shared.Get("summonstats"))
bad=copy(valid); bad.count=0/0
check(not w.shared.Put("summonstats",key,bad) and same(before,w.shared.Get("summonstats")), "NaN input leaves prior counters untouched")
local future=copy(valid); future.version=99
w.data.Domain("summonstats",true)[key]=future
before=copy(w.env.IWillRememberYouDB)
w:Offer(); w:Accept()
check(same(before,w.env.IWillRememberYouDB), "Unsupported saved shared record is preserved instead of overwritten")
check(w:Total()==0, "Unsupported saved record is not counted as a valid observation")

w=fixture(); local localStats=w.data.LocalStore("memberStats",true); localStats.version=99
before=copy(w.env.IWillRememberYouDB)
w:Offer(); w:Accept()
check(same(before,w.env.IWillRememberYouDB), "Unknown local feature storage version is preserved without generating a new origin")
w=fixture({version=99,guilds={}})
before=copy(w.env.IWillRememberYouDB)
w:Offer(); w:Accept()
check(same(before,w.env.IWillRememberYouDB), "Future root schema stays read-only through observed accepts")
w=fixture(); w.data.Domain("summonstats",true)
local guild=w.env.IWillRememberYouDB.guilds[w.data.GuildKey()]
guild.domains[CODE].summonstats="unsupported"
before=copy(w.env.IWillRememberYouDB)
w:Offer(); w:Accept()
check(guild.domains[CODE].summonstats=="unsupported" and w:Total()==0,
    "Malformed domain is preserved without replacing it with an empty stats table")

print("guildy stats: "..checks.." checks passed")
