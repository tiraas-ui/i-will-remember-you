-- Lua 5.1: lua tests/profession_item_events.lua [addon-directory]
-- Asynchronous item-cache event feedback against real profession scanning.
local base=((arg or {})[1] or ".").."/"
local checks,secret=0,{}
local function check(value,message) assert(value,message);checks=checks+1 end
local function fixture()
    local w={clock=0,scans=0,queries=0,reads={},cache={},events={},frames={},ready=true,open=true,updates=0}
    local env=setmetatable({
        GetBuildInfo=function() return "1.60","00000","",16001 end,
        GetLocale=function() return "enUS" end,
        GetCurrentRegion=function() return 3 end,
        GetRealmName=function() return "Evergreen" end,
        GetNormalizedRealmName=function() return "Evergreen" end,
        UnitName=function() return "Amber Dawn" end,
        UnitFactionGroup=function() return "Alliance" end,
        IsInGuild=function() return true end,
        GetGuildInfo=function() return "Example Guild","Member",1,"Evergreen" end,
        GetNumGuildMembers=function() return 1 end,
        GetGuildRosterInfo=function() return "Amber Dawn","Member",1,60,"Priest","","","",true,0,"PRIEST" end,
        GetServerTime=function() return 1796500000+math.floor(w.clock) end,
        time=function() return 1796500000+math.floor(w.clock) end,
        GetTime=function() return w.clock end,
        GetProfessions=function() return 1 end,
        GetProfessionInfo=function() return "Alchemy",1,300,300,0,0,171 end,
        issecretvalue=function(v) return v==secret end,
        CreateFrame=function()
            local f={events={},scripts={}}
            function f:RegisterEvent(event) self.events[event]=true end
            function f:SetScript(event,fn) self.scripts[event]=fn end
            w.frames[#w.frames+1]=f;return f
        end,
        GetItemInfo=function(id)
            w.queries=w.queries+1;w.reads[id]=(w.reads[id] or 0)+1
            if w.cache[id] then return w.cache[id] end
            w.events[#w.events+1]={id,w.reportSuccess==true}
        end,
    },{__index=_G})
    env._G=env
    env.C_TradeSkillUI={
        IsTradeSkillReady=function() return w.open end,
        IsTradeSkillLinked=function() return false end,
        IsTradeSkillGuild=function() return false end,
        GetBaseProfessionInfo=function() return {professionID=171} end,
        GetAllRecipeIDs=function() w.scans=w.scans+1;return {101,102,103,104,105} end,
        GetRecipeInfo=function(id) return {name="Example Recipe "..id,learned=true} end,
        GetRecipeSchematic=function(id)
            return {quantityMin=1,quantityMax=1,outputItemID=id+1000,reagentSlotSchematics={
                {quantityRequired=1,reagents={{itemID=2001}}},
            }}
        end,
        GetRecipeCooldown=function() return nil end,
    }
    local ns={Sync={WorldReady=function() return w.ready end},
        Changed=function() w.updates=w.updates+1 end,
        UI={Refresh=function() w.updates=w.updates+1 end}}
    for _,file in ipairs({"Data.lua","Availability.lua","Shared.lua","RecipeMasks.lua","RecipeCooldowns.lua","Professions.lua"}) do
        setfenv(assert(loadfile(base..file)),env)("IWillRememberYou",ns)
    end
    ns.Data.Init();assert(ns.Data.Join("0102030405060708"))
    w.env,w.ns,w.p,w.shared=env,ns,ns.Professions,ns.Shared
    function w:Event(event,...)
        for _,f in ipairs(self.frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f,event,...) end end
    end
    function w:Step()
        self.clock=self.clock+.05
        for _,f in ipairs(self.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f,.05) end end
        local batch=self.events;self.events={}
        for _,event in ipairs(batch) do self:Event("GET_ITEM_INFO_RECEIVED",event[1],event[2]) end
    end
    function w:Seconds(seconds) for _=1,math.ceil(seconds/.05) do self:Step() end end
    function w:Recipe(id)
        local books=self.ns.Data.LocalStore("localProfessions",false)
        return books and books.books[171] and books.books[171].catalogRecipes and books.books[171].catalogRecipes[id]
    end
    w:Event("TRADE_SKILL_SHOW")
    return w
end

local w=fixture()
w:Seconds(10)
check(w.scans>0 and w.scans<=3,"Normal initial retry budget completes a bounded number of scans")
check(w.queries==6,"Five missing outputs and one shared reagent are requested only once per open session")
check(w:Recipe(101).outputName=="Item 1101","Unavailable output keeps an explicit placeholder")
local scans,queries=w.scans,w.queries
w:Seconds(20)
check(w.scans==scans and w.queries==queries,"Failed item events cannot restart scans indefinitely")
for _=1,30 do
    w:Event("GET_ITEM_INFO_RECEIVED",9999,false)
    w:Event("GET_ITEM_INFO_RECEIVED",9999,true)
    w:Event("GET_ITEM_INFO_RECEIVED",1101,false)
end
w:Seconds(5)
check(w.scans==scans and w.queries==queries,"Unrelated cache events and relevant failures do not schedule rescans")
w:Event("GET_ITEM_INFO_RECEIVED",secret,true)
w:Event("GET_ITEM_INFO_RECEIVED",1101,secret)
w:Seconds(1)
check(w.scans==scans and w.queries==queries,"Restricted item identities and statuses are ignored")

-- A failure is not permanent: another cache request can eventually succeed.
w.cache[1101]="Example Potion"
w:Event("GET_ITEM_INFO_RECEIVED",1101,true)
w:Seconds(3)
check(w:Recipe(101).outputName=="Example Potion","Genuinely late successful item data replaces its earlier placeholder")
check(w.scans==scans+1,"One relevant successful item event schedules one repair scan")
check(w.reads[1101]==2,"Late success performs only the required cache retry")
local repaired=w.scans
for _=1,20 do w:Event("GET_ITEM_INFO_RECEIVED",1101,true) end
w:Seconds(3)
check(w.scans==repaired and w.reads[1101]==2,"Repeated success notifications after repair are ignored")
w.cache[2001]="Example Reagent"
w:Event("GET_ITEM_INFO_RECEIVED",2001,true)
w:Seconds(3)
for id=101,105 do
    check(w:Recipe(id).reagents[1].options[1].name=="Example Reagent","One late shared-reagent result repairs every relevant recipe")
end

-- Some clients can report success before the name is available. Even these
-- notifications must not cause repeated native item queries without a bound.
local early=fixture();early.reportSuccess=true;early:Seconds(15)
check(early.queries==18,"Premature successful notifications have a bounded two-retry allowance per missing item")
local before=early.queries;scans=early.scans
early:Seconds(15)
check(early.queries==before and early.scans==scans,"Premature successes also settle instead of creating a request loop")

-- Opening the profession again permits a fresh attempt; closing it clears
-- delayed scanning and does not reactivate from a later cache notification.
local sessions=fixture();sessions:Seconds(10)
before=sessions.queries
sessions:Event("TRADE_SKILL_CLOSE");sessions.open=false
sessions:Event("GET_ITEM_INFO_RECEIVED",1102,true);sessions:Seconds(5)
check(sessions.queries==before,"Closed profession ignores cache notifications from the old open session")
sessions.open=true;sessions:Event("TRADE_SKILL_SHOW");sessions:Seconds(10)
check(sessions.queries==before+6,"A new explicit open session retries previously unavailable item data once")
local closed=fixture();closed:Event("TRADE_SKILL_CLOSE");closed.open=false;closed:Seconds(5)
check(closed.scans==0 and closed.queries==0,"Closing before the delay cancels pending initial scans")

-- Zoning suspends the worker without losing its queued scan/publication.
local zoning=fixture();zoning.ready=false;zoning:Seconds(5)
check(zoning.scans==0 and zoning.queries==0,"WorldReady=false prevents scanning while the client is loading")
zoning.ready=true;zoning:Seconds(.4);check(zoning.scans>0,"Deferred work starts after the world is ready")
zoning.ready=false;before=zoning.queries;scans=zoning.scans
local updates=zoning.updates;zoning:Seconds(5)
check(zoning.queries==before and zoning.scans==scans and zoning.updates==updates,
    "An in-flight scan/publication pauses through zoning without continued worker activity")
zoning.ready=true;zoning:Seconds(10)
check(zoning:Recipe(105)~=nil,"Suspended scan resumes and completes instead of being lost")
check(next(zoning.shared.Get("professions"))~=nil,"Queued publication resumes when the world becomes ready")

print("profession item events: "..checks.." checks passed")
