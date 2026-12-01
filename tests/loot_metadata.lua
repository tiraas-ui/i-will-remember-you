-- Lua 5.1: lua tests/loot_metadata.lua [addon-directory]
-- Isolated client/run doubles exercise the real Loot module. Full TOC UI
-- integration and observed-message recording are covered by addon_smoke.lua.
local base=((arg or {})[1] or ".").."/"
local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local function copy(value)
    if type(value)~="table" then return value end
    local result={} for k,v in pairs(value) do result[k]=copy(v) end return result
end
local function equal(a,b)
    if type(a)~="table" or type(b)~="table" then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function link(payload,name) return "|cff0070dd|Hitem:"..payload.."|h["..(name or "Sample Item").."]|h|r" end
local secret={}
local function fixture()
    local h={now=1800000000,writable=true,character="Example Character",runs={},saved={},remote={},specs={},frames={},requests={},queries={},changed=0,cache={}}
    local e=setmetatable({}, {__index=_G});e._G=e
    e.issecretvalue=function(value) return value==secret end
    e.GetServerTime=function() return h.now end;e.time=e.GetServerTime;e.GetTime=e.GetServerTime;e.date=os.date
    e.CreateFrame=function()
        local f={events={},scripts={}}
        function f:RegisterEvent(event) self.events[event]=true end
        function f:SetScript(event,fn) self.scripts[event]=fn end
        h.frames[#h.frames+1]=f;return f
    end
    e.C_Item={
        GetItemInfo=function(observed)
            h.queries[#h.queries+1]=observed
            local item=h.cache[observed]
            if type(item)=="function" then return item(observed) end
            if item then return item.name or "Sample Item",item.canonical or observed,item.quality or 3,item.itemLevel,item.requiredLevel,"Armor","Cloth",1,item.equipLoc,item.icon end
        end,
        RequestLoadItemDataByID=function(id)
            h.requests[#h.requests+1]={id=id,at=h.now}
            if h.requestFails then error("Sample request failure") end
        end,
    }
    local D={}
    function D.StorageWritable() return h.writable end
    function D.Player() return h.character end
    function D.CharacterKey() return h.character end
    function D.FullName(name) return type(name)=="string" and name or nil end
    function D.SameName(a,b) return a==b end
    function D.Channel() return "0102030405060708" end
    function D.GuildKey() return "Example Guild" end
    function D.LocalStore(kind,create) if create then h.saved[kind]=h.saved[kind] or {} end;return h.saved[kind] end
    local R={}
    function R.List() local out={} for _,r in pairs(h.runs) do out[#out+1]=r end;return out end
    function R.Find(id) return h.runs[id] end
    function R.Current() return nil end
    local S={}
    function S.Register(name,spec) h.specs[name]=spec end
    function S.Get(name) return h.remote[name] or {} end
    function S.Put(name,key,value) h.remote[name]=h.remote[name] or {};h.remote[name][key]=copy(value);return true end
    local ns={Data=D,Runs=R,Shared=S,Changed=function() h.changed=h.changed+1 end}
    setfenv(assert(loadfile(base.."Loot.lua")),e)("IWillRememberYou",ns)
    h.env,h.ns,h.loot=e,ns,ns.Loot
    function h:add(payload,options)
        options=options or {}
        local runID=options.run or "recent"
        local run=self.runs[runID]
        if not run then
            run={id=runID,instance=options.instance or "Sample Dungeon",startedAt=self.now-200,endedAt=self.now-10,inside=false,
                mapID=36,difficultyID=1,members={},encounters={},sources={},loot={}}
            self.runs[runID]=run
        end
        local receipt={id=#run.loot+1,itemID=tonumber(payload:match("^(%d+)")),link=link(payload,options.name),name=options.name or "Sample Item",
            quality=options.quality or 3,at=options.at or self.now-20,recipient=options.recipient or "Example Character",quantity=1}
        run.loot[#run.loot+1]=receipt
        return receipt,run
    end
    function h:event(event,id,success)
        for _,f in ipairs(self.frames) do if f.events[event] then f.scripts.OnEvent(f,event,id,success) end end
    end
    function h:tick(seconds)
        self.now=self.now+seconds
        for _,f in ipairs(self.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f,seconds) end end
    end
    function h:delete(id) self.runs[id]=nil;self.loot.DeleteRun(id) end
    return h
end
local function complete(level,required,slot,icon)
    return {itemLevel=level,requiredLevel=required,equipLoc=slot,icon=icon or 12345}
end

local h=fixture()
local a=h:add("100:0:0:0:0:0:11:0:50",{name="First Variant"})
local b=h:add("100:0:0:0:0:0:12:0:50",{name="Second Variant"})
h.cache[a.link]=complete(55,40,"INVTYPE_HEAD",11001)
h.cache[a.link].canonical=link("100::::::11::50:0:0","Localized First Variant")
h.cache[b.link]=complete(63,50,"INVTYPE_FEET",11002)
local before=copy(h.runs)
local ma,mb=h.loot.ItemMetadata(a),h.loot.ItemMetadata(b)
check(ma.itemLevel==55 and ma.requiredLevel==40 and ma.icon==11001 and ma.equipLoc=="INVTYPE_HEAD","Equivalent empty/zero padding must preserve the exact first variant")
check(mb.itemLevel==63 and mb.requiredLevel==50 and mb.icon==11002 and mb.equipLoc=="INVTYPE_FEET","Same base ID variants must retain distinct metadata")
check(h.queries[1]==a.link and h.queries[2]==b.link,"Metadata queries must use complete observed links")
check(equal(h.runs,before),"Metadata reads must not alter saved receipts")
local padded=h:add("101")
h.cache[padded.link]=complete(22,0,"",11003);h.cache[padded.link].canonical=link("101:0::0:0")
local mp=h.loot.ItemMetadata(padded)
check(mp.itemLevel==22 and mp.requiredLevel==0 and mp.equipLoc=="" and mp.slotLabel=="Not equipment","Trailing default padding and required level zero must remain valid")

for _,canonical in ipairs({"100","100:0:0:0:0:0:12:0:50","100:0:0:0:0:11:0:0:50","100:0:0:0:0:0:11:0:51","999:0:0:0:0:0:11:0:50"}) do
    local bad=fixture();local receipt=bad:add("100:0:0:0:0:0:11:0:50")
    bad.cache[receipt.link]=complete(99,60,"INVTYPE_HEAD");bad.cache[receipt.link].canonical=link(canonical)
    local value=bad.loot.ItemMetadata(receipt)
    check(value.itemLevel==nil and value.requiredLevel==nil and value.equipLoc==nil,"A base/mismatched/repositioned variant cannot supply metadata: "..canonical)
end
local detailed=fixture();local dr=detailed:add("200")
detailed.cache[dr.link]=complete(40,30,"INVTYPE_CHEST")
local detailedQueries={}
detailed.env.C_Item.GetDetailedItemLevelInfo=function(observed) detailedQueries[#detailedQueries+1]=observed;return 72 end
check(detailed.loot.ItemMetadata(dr).itemLevel==72 and detailedQueries[1]==dr.link,"Detailed item level must use the exact link and override sparse item level")
for _,value in ipairs({false,secret,-1,100001,math.huge}) do
    local f=fixture();local r=f:add("201");f.cache[r.link]=complete(40,30,"INVTYPE_HEAD")
    f.env.C_Item.GetDetailedItemLevelInfo=function() if value==false then return nil end;return value end
    check(f.loot.ItemMetadata(r).itemLevel==nil,"Unavailable/invalid detailed level must not fall back to a potentially wrong sparse level")
end
local detailedError=fixture();local er=detailedError:add("202");detailedError.cache[er.link]=complete(40,30,"INVTYPE_HEAD")
detailedError.env.C_Item.GetDetailedItemLevelInfo=function() error("Sample unavailable detailed data") end
check(detailedError.loot.ItemMetadata(er).itemLevel==nil,"Detailed API failure remains unknown")

local foreign={itemID=100,link=link("100:0:0:0:0:0:99"),quality=3}
local queries,requests=#h.queries,#h.requests
check(h.loot.ItemMetadata(foreign).itemLevel==nil and #h.queries==queries and #h.requests==requests,"An unobserved variant cannot query or load the item catalog")
local unknown=h:add("203")
local um=h.loot.ItemMetadata(unknown)
check(um.quality==3 and um.icon==nil and um.itemLevel==nil and um.requiredLevel==nil and um.equipLoc==nil and um.slotLabel=="Unknown","Uncached observation keeps its known receipt rarity and explicit unknown details")

local filters=fixture()
local green=filters:add("301",{name="Green Hood",quality=2})
local blue=filters:add("302",{name="Blue Hood",quality=3,recipient="Other Member"})
local old=filters:add("303",{name="Old Blue Hood",quality=3,run="old",at=filters.now-10*86400,instance="Older Dungeon"})
local potion=filters:add("304",{name="Potion",quality=2})
local missing=filters:add("305",{name="Uncached Boots",quality=4})
filters.cache[green.link]=complete(30,20,"INVTYPE_HEAD")
filters.cache[blue.link]=complete(50,40,"INVTYPE_HEAD")
filters.cache[old.link]=complete(45,35,"INVTYPE_HEAD")
filters.cache[potion.link]=complete(15,0,"")
check(#filters.loot.Receipts("",nil,2,nil,"ALL")==5,"All slots retain every eligible observed receipt")
check(#filters.loot.Receipts("",nil,2,nil,"EQUIPMENT")==3,"Known equipment excludes non-equipment and unknown slots")
check(#filters.loot.Receipts("",nil,2,nil,"NONE")==1,"Known non-equipment is its own filter")
check(#filters.loot.Receipts("",nil,2,nil,"UNKNOWN")==1,"Unknown slot is distinct from non-equipment")
check(#filters.loot.Receipts("Blue",nil,3,nil,"INVTYPE_HEAD")==2,"Query, rarity and exact slot compose")
check(#filters.loot.Receipts("Blue","recent",3,nil,"INVTYPE_HEAD")==1,"Run filter composes with query, rarity and slot")
check(#filters.loot.Receipts("Blue",nil,3,filters.now-7*86400,"INVTYPE_HEAD")==1,"Date filter composes with query, rarity and slot")
check(#filters.loot.Receipts("Blue","recent",4,filters.now-7*86400,"INVTYPE_HEAD")==0,"Every supplied filter applies simultaneously")
check(#filters.loot.Receipts("Other Member",nil,2,nil,"INVTYPE_HEAD")==1,"Recipient search still composes with slot")
check(#filters.loot.Receipts("Older Dungeon",nil,2,nil,"INVTYPE_HEAD")==1,"Run-name search still composes with slot")
check(#filters.loot.Receipts("",nil,2,nil,"INVALID_SLOT")==0,"An invalid slot filter does not match arbitrary items")
local choices={};for _,v in ipairs(filters.loot.SlotChoices()) do choices[v.value]=v.label end
check(choices.ALL and choices.EQUIPMENT and choices.NONE and choices.UNKNOWN and choices.INVTYPE_HEAD,"Slot choices expose all supported filter categories")
local snapshots=copy(filters.runs)
filters.cache[missing.link]=complete(67,55,"INVTYPE_FEET",44444)
local changed=filters.changed
filters:event("GET_ITEM_INFO_RECEIVED",305,true)
check(filters.changed==changed+1 and #filters.loot.Receipts("",nil,2,nil,"UNKNOWN")==0,"Item-cache completion refreshes old receipts and active slot results")
check(filters.loot.ItemMetadata(missing).icon==44444,"Asynchronous metadata supplies its cached icon")
changed=filters.changed;filters:event("ITEM_DATA_LOAD_RESULT",999999,true)
check(filters.changed==changed,"Unobserved item events do not refresh the UI")
filters.cache[missing.link].icon=55555;filters:event("ITEM_DATA_LOAD_RESULT",305,true)
check(filters.changed==changed+1 and filters.loot.ItemMetadata(missing).icon==55555,"Both supported item-cache events refresh observed metadata")
check(equal(filters.runs,snapshots),"Async enrichment and filtering preserve all saved receipt fields")

local retries=fixture();local retry=retries:add("401");retries:add("402",{run="unrelated"})
retries.loot.ItemMetadata(retry)
check(#retries.requests==1 and retries.requests[1].id==401,"First explicit view read requests uncached observed data")
for _=1,20 do retries.loot.ItemMetadata(retry) end
check(#retries.requests==1,"Repeated reads are throttled")
retries.now=retries.now+29;retries.loot.ItemMetadata(retry)
check(#retries.requests==1,"Retry cannot occur before thirty seconds")
retries.now=retries.now+1;retries.loot.ItemMetadata(retry)
check(#retries.requests==2,"Explicit read at thirty seconds permits a retry")
retries:tick(60);retries:event("GET_ITEM_INFO_RECEIVED",401,false)
check(#retries.requests==2,"Time and item-cache events cannot issue automatic metadata retries")
retries.loot.ItemMetadata(retry)
check(#retries.requests==2,"An event-triggered immediate redraw cannot retry a partial or failed response")
retries.now=retries.now+30;retries.loot.ItemMetadata(retry)
check(#retries.requests==3,"A later explicit view read may make the third attempt")
retries.now=retries.now+1000;retries.loot.ItemMetadata(retry)
check(#retries.requests==3,"At most three requests are made for an ID in the session")
retries:delete("unrelated");retries.loot.ItemMetadata(retry)
check(#retries.requests==3,"Deleting unrelated history cannot reset the per-ID retry budget")
retries.loot.ScopeChanged();retries.loot.ItemMetadata(retry)
check(#retries.requests==3,"Changing channel scope cannot reset a character's retry budget")
local failing=fixture();local failReceipt=failing:add("403");failing.requestFails=true
for _=1,6 do failing.loot.ItemMetadata(failReceipt);failing.now=failing.now+30 end
check(#failing.requests==3,"Request API exceptions also consume bounded attempts")

local deleted=fixture();local removed=deleted:add("501",{run="remove"});local kept=deleted:add("502",{run="keep"})
deleted.cache[removed.link]=complete(50,40,"INVTYPE_HEAD");deleted.cache[kept.link]=complete(60,50,"INVTYPE_FEET")
deleted.loot.Receipts();deleted:delete("remove")
queries,requests=#deleted.queries,#deleted.requests
check(deleted.loot.ItemMetadata(removed).itemLevel==nil and #deleted.queries==queries and #deleted.requests==requests,"Deleted-only receipts no longer authorize metadata queries")
changed=deleted.changed;deleted:event("GET_ITEM_INFO_RECEIVED",501,true)
check(deleted.changed==changed and #deleted.queries==queries,"Late cache events for deleted-only receipts are ignored")
check(deleted.loot.ItemMetadata(kept).itemLevel==60,"Surviving receipts can register again after deletion cleanup")

local locked=fixture();local lr=locked:add("601");locked.writable=false
locked.cache[lr.link]=complete(88,0,"INVTYPE_TRINKET",60001)
locked.saved={future={version=99,opaque={true,"unchanged"}}}
local lockedRuns,lockedSave=copy(locked.runs),copy(locked.saved)
check(locked.loot.Receipts()[1].metadata.itemLevel==88,"Readable history can be enriched when saved data is readonly")
locked.cache[lr.link].icon=60002;locked:event("ITEM_DATA_LOAD_RESULT",601,true)
check(locked.loot.ItemMetadata(lr).icon==60002,"Readonly history can receive presentation-only cache updates")
check(equal(locked.runs,lockedRuns) and equal(locked.saved,lockedSave),"Readonly enrichment and item events cannot alter saved data")

for _,field in ipairs({"itemLevel","requiredLevel","equipLoc","icon","quality"}) do
    local f=fixture();local r=f:add("701");local values=complete(50,40,"INVTYPE_HEAD")
    values[field]=secret;f.cache[r.link]=values
    local ok,value=pcall(f.loot.ItemMetadata,r)
    check(ok and (field=="quality" and value.quality==r.quality or field~="quality" and value[field]==nil),"Secret "..field.." must remain unknown without crashing")
end
for _,value in ipairs({-1,math.huge,0/0,100001}) do
    local f=fixture();local r=f:add("702");f.cache[r.link]=complete(value,40,"INVTYPE_HEAD")
    check(f.loot.ItemMetadata(r).itemLevel==nil,"Invalid item-level bounds remain unknown")
end
local legacyAPI=fixture();local legacyReceipt=legacyAPI:add("801")
legacyAPI.cache[legacyReceipt.link]=complete(42,0,"INVTYPE_BAG",80101)
legacyAPI.env.GetItemInfo=legacyAPI.env.C_Item.GetItemInfo;legacyAPI.env.C_Item=nil
check(legacyAPI.loot.ItemMetadata(legacyReceipt).itemLevel==42,"Global legacy GetItemInfo remains supported")
local unavailable=fixture();local noAPI=unavailable:add("802");unavailable.env.C_Item=nil
check(unavailable.loot.ItemMetadata(noAPI).itemLevel==nil and #unavailable.requests==0,"Unavailable item APIs leave metadata unknown")
local sharedSpec=h.specs.loot_items
local shared={id=100,name="Sample Item",link=a.link,quality=3}
check(sharedSpec.Validate("100",shared),"Existing shared item schema remains readable")
shared.itemLevel=55
check(not sharedSpec.Validate("100",shared),"Presentation fields do not silently expand the shared item schema")
print(("%d loot metadata checks passed"):format(checks))
