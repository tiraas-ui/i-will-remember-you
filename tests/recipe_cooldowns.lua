-- Lua 5.1: lua tests/recipe_cooldowns.lua [addon-directory] [released-addon-directory]
-- Real profession scanning, masks, validation and Shared serialization. No game/network.
local base=((arg or {})[1] or ".").."/"
local released=(arg or {})[2]
local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local function copy(value)
    if type(value)~="table" then return value end
    local result={};for key,v in pairs(value) do result[key]=copy(v) end;return result
end
local function fixture(name,old)
    local w={name=name or "Alice Ember",at=1795950000,rank=300,open=171,roster={"Alice Ember","Bob Hey"},
        cooldowns={[301]={},[302]={120,false,0,1},[303]={45,false,1,2},[304]="error"},calls=0}
    local env=setmetatable({GetBuildInfo=function() return "1.60.1","00000","",16001 end,
        GetLocale=function() return "enUS" end,GetCurrentRegion=function() return 3 end,
        GetRealmName=function() return "Evergreen" end,GetNormalizedRealmName=function() return "Evergreen" end,
        GetRealmID=function() return 12 end,UnitGUID=function() return "Player-12-00000001" end,
        UnitName=function() return w.name end,UnitFactionGroup=function() return "Alliance" end,
        IsInGuild=function() return true end,GetGuildInfo=function() return "Example Guild","Member",1,"Evergreen" end,
        GetNumGuildMembers=function() return #w.roster end,GetGuildRosterInfo=function(i) return w.roster[i] end,
        GetServerTime=function() return w.at end,time=function() return w.at end,
        GetProfessions=function() return 1 end,GetProfessionInfo=function() return "Alchemy",1,w.rank,300,0,0,171 end,
        CreateFrame=function() return {RegisterEvent=function() end,SetScript=function() end} end,
    },{__index=_G})
    env._G=env
    env.C_TradeSkillUI={IsTradeSkillReady=function() return true end,IsTradeSkillLinked=function() return w.linked or false end,
        IsTradeSkillGuild=function() return false end,GetBaseProfessionInfo=function() return {professionID=w.open} end,
        GetAllRecipeIDs=function() return {301,302,303,304,305} end,
        GetRecipeInfo=function(id) return {name="Recipe "..id,learned=id~=305} end,
        GetRecipeSchematic=function() return {quantityMin=1,quantityMax=1,reagentSlotSchematics={}} end,
        GetRecipeCooldown=function(id)
            w.calls=w.calls+1
            local values=w.cooldowns[id]
            if values=="error" then error("Cooldown unavailable") end
            if type(values)=="table" then return unpack(values,1,4) end
        end}
    local ns={Availability={Invalidate=function() end,Roster=function()
        return {{name="Alice Ember",online=w.name=="Alice Ember"},{name="Bob Hey",online=w.name=="Bob Hey"}}
    end}}
    local function load(file,location) setfenv(assert(loadfile((location or base)..file)),env)("IWillRememberYou",ns) end
    load("Data.lua");ns.Data.Init()
    load("Shared.lua");load("RecipeMasks.lua")
    if not old then load("RecipeCooldowns.lua") end
    load("Professions.lua",old and (old.."/") or nil)
    assert(ns.Data.Join("0102030405060708"))
    w.env,w.ns,w.p,w.c,w.s,w.m=env,ns,ns.Professions,ns.RecipeCooldowns,ns.Shared,ns.RecipeMasks
    function w:scan()
        if not self.p.ScanOpen() then return false end
        local complete
        for _=1,100 do if self.p.StepScan(20) then complete=true;break end end
        for _=1,100 do if self.p.StepPublish(20) then break end end
        return complete
    end
    function w:book(author)
        for key,b in pairs(self.s.Get("professions")) do
            if b.kind=="book" and b.author==(author or self.name) then return b,key end
        end
    end
    return w
end
local function transfer(from,to)
    for _,domain in ipairs({"recipes","professions"}) do
        for key,value in pairs(from.s.Get(domain)) do assert(to.s.Put(domain,key,value)) end
    end
end
local a=fixture()
check(a:scan(),"Complete own profession scan succeeds")
local b,key=a:book()
check(b.version==2 and b.cooldowns and b.cooldowns.version==1,"Snapshot extends existing version-two book")
check(a.p.ValidBook(key,b),"Published snapshot validates")
check(b.cooldowns.at==a.at and b.at==a.at,"Snapshot keeps observation time")
check(a.calls==4,"Only learned recipes are queried")
local all=a.p.Search("",171,false,"known")
local byID={};for _,row in ipairs(all) do byID[row.recipe.id]=row.crafters[1].cooldown end
check(byID[301].state=="ready","Successful nil cooldown means ready")
check(byID[302].state=="cooldown","Positive cooldown with no charges stays unavailable")
check(byID[303].state=="ready","Available charge is ready despite recovery timer")
check(byID[304].state=="unknown","Throwing API is unknown")
check(#a.p.Search("",171,false,"known",nil,true)==2,"Ready filter excludes cooldown and unknown recipes")
check(#a.p.Search("Recipe 302",171,false,"known",nil,true)==0,"Ready filter composes with recipe search")
check(#a.p.Search("Recipe 305",171,false,"missing",a.name,true)==0,"Missing recipe with no ready crafter is excluded")
local stableRevision=b.revision
check(a:scan() and a:book().revision==stableRevision,"Same timestamp and values do not churn manifest revisions")
a.at=a.at+86400
local frozen=a.p.Search("Recipe 302")[1].crafters[1].cooldown
check(frozen.state=="cooldown" and frozen.at==b.cooldowns.at,"Elapsed time never turns snapshot ready or refreshes timestamp")
check(a.calls==8,"Search and elapsed time do not poll cooldown APIs")
check(a:scan() and a:book().revision>stableRevision,"New scan refreshes snapshot timestamp even if readiness unchanged")
check(a:book().cooldowns.at==a.at,"Refreshed snapshot has new observation time")

local bob=fixture("Bob Hey")
check(bob:scan(),"Other crafter scans")
bob.cooldowns[301]={90,false,0,1};bob.at=bob.at+5;check(bob:scan(),"Other crafter updates cooldown")
transfer(a,bob)
local found=bob.p.Search("Recipe 301",171,false,"known",nil,true)
check(#found==1 and #found[1].crafters==1 and found[1].crafters[1].name==a.name,"Ready filter applies per crafter")
check(#bob.p.Search("Recipe 301",171,true,"known",nil,true)==0,"Online filter remains independent from cooldown state")
check(#bob.p.Search("Recipe 301",171,false,"known",bob.name,true)==0,"Selected crafter cannot borrow another member's ready snapshot")
check(bob:book(a.name).cooldowns.at==a:book().cooldowns.at,"Relaying preserves original observation time")
local original=a:book()
local invalid=copy(original);invalid.cooldowns.mask.catalogHash=string.rep("a",24)
check(not a.p.ValidBook(key,invalid),"Mismatched cooldown catalog hash is rejected")
invalid=copy(original);invalid.cooldowns.at=invalid.at+1
check(not a.p.ValidBook(key,invalid),"Snapshot after book timestamp is rejected")
invalid=copy(original);invalid.cooldowns.version=2
check(not a.p.ValidBook(key,invalid),"Unknown snapshot version is rejected")
invalid=copy(original);invalid.cooldowns.extra={}
check(not a.p.ValidBook(key,invalid),"Unexpected snapshot fields are rejected")
invalid=copy(original);invalid.cooldowns.mask.observed=nil;invalid.cooldowns.mask.missing=string.char(0)
check(not a.p.ValidBook(key,invalid),"Unlearned recipe cannot acquire known cooldown state")
invalid=copy(original);invalid.cooldowns.mask.missing=string.char(255)
check(not a.p.ValidBook(key,invalid),"Invalid mask padding is rejected")
invalid=copy(original);invalid.cooldowns.at=0/0
check(not a.p.ValidBook(key,invalid),"Nonfinite snapshot time is rejected")
invalid=copy(original);invalid.scanned=false;invalid.mask=nil;invalid.catalogRef=nil;invalid.recipeCount=0
check(not a.p.ValidBook(key,invalid),"Unscanned book cannot contain cooldown snapshot")
local oldBook=copy(original);oldBook.cooldowns=nil
check(a.p.ValidBook(key,oldBook),"Old books without extension remain valid")

local noAPI=fixture()
noAPI.env.C_TradeSkillUI.GetRecipeCooldown=nil
check(noAPI:scan(),"Missing cooldown API does not prevent recipe scanning")
check(noAPI:book().cooldowns==nil and #noAPI.p.Search("",171,false,"known",nil,true)==0,"Missing API never becomes ready")
check(noAPI.p.Search("Recipe 301")[1].crafters[1].cooldown.state=="unknown","Old or missing snapshots display unknown")
local captured=a.c.Begin()
a.cooldowns[301]={0,false,0,0}
check(a.c.Capture(captured,301,true)==true,"Explicit zero cooldown is ready")
a.cooldowns[301]={-1,false,0,0}
check(a.c.Capture(captured,301,true)==nil,"Negative cooldown is unknown")
a.cooldowns[301]={false,false,0,0}
check(a.c.Capture(captured,301,true)==nil,"Boolean cooldown is unknown")
a.cooldowns[301]={0/0,false,0,0}
check(a.c.Capture(captured,301,true)==nil,"NaN cooldown is unknown")
a.cooldowns[301]={60,false,3,2}
check(a.c.Capture(captured,301,true)==nil,"Invalid charge counts are unknown")
local secret={};a.env.issecretvalue=function(value) return value==secret end
a.cooldowns[301]={secret,false,0,1}
check(a.c.Capture(captured,301,true)==nil,"Secret cooldown values are unknown")

local legacy=fixture()
legacy.env.C_TradeSkillUI.GetRecipeCooldown=nil
legacy.env.GetNumTradeSkills=function() return 3 end
legacy.env.GetTradeSkillRecipeLink=function(index) return ({"header","|Henchant:302|h[Recipe]|h","|Hspell:301|h[Recipe]|h"})[index] end
local legacySeen={}
legacy.env.GetTradeSkillCooldown=function(index) legacySeen[#legacySeen+1]=index;return index==2 and 60 or nil end
check(legacy:scan(),"Legacy cooldown fallback scans")
check(legacy.p.Search("Recipe 301")[1].crafters[1].cooldown.state=="ready","Successful legacy nil means ready")
check(legacy.p.Search("Recipe 302")[1].crafters[1].cooldown.state=="cooldown","Legacy positive cooldown is unavailable")
check(legacy.p.Search("Recipe 303")[1].crafters[1].cooldown.state=="unknown","Unmapped legacy recipe stays unknown")
check(legacySeen[1]==3 and legacySeen[2]==2 and #legacySeen==2,"Legacy lookup uses exact mapped index, never recipe ID")
legacy.env.GetTradeSkillCooldown=function() error("Unavailable") end
check(legacy:scan() and #legacy.p.Search("",171,false,"known",nil,true)==0,"Failed legacy calls stay unknown")
local low=fixture();low.rank=299
check(not low:scan(),"Skill below 300 does not publish recipe cooldowns")
local linked=fixture();linked.linked=true
check(not linked:scan() and linked.calls==0,"Linked profession never samples another character's cooldown")

local ids,known,states={},{},{}
for id=1,16384 do ids[id]=id;known[id]=true;states[id]=id%2==0 end
local catalog=assert(a.m.Extend(nil,171,ids))
local mask=assert(a.m.Build(catalog,known))
local large={version=1,at=a.at,mask=assert(a.m.Build(catalog,states))}
check(a.c.Validate(large,mask),"Maximum 16384-recipe snapshot validates")
local encoded=assert(a.s.Encode({mask=mask,cooldowns=large}))
check(#encoded<65536 and a.s.Decode(encoded).cooldowns.at==a.at,"Maximum mask extension fits actual Shared encoding bound")
local grown=assert(a.m.Extend(nil,171,{301,302}))
local unknownTail=assert(a.m.Extend(grown,171,{303}))
local newSnapshot={version=1,at=a.at,mask=assert(a.m.Build(unknownTail,{[301]=true,[302]=false}))}
check(a.c.Decode(newSnapshot,unknownTail)[303]==nil,"New unobserved catalog positions remain unknown")

if released then
    local relay=fixture("Bob Hey",released)
    transfer(a,relay)
    check(relay:book(a.name).cooldowns.at==a:book().cooldowns.at,"Released profession reader preserves additive snapshot")
    local receiver=fixture("Bob Hey")
    transfer(relay,receiver)
    check(receiver.p.Search("Recipe 302")[1].crafters[1].cooldown.state=="cooldown","Released relay round trip preserves cooldown state")
end
print(checks.." recipe cooldown checks passed")
