-- Lua 5.1: lua tests/shared_inventory_budget.lua [addon-directory]
-- Real Shared/Sync codecs with synthetic saved data: no private saved variables.
local base=((arg or {})[1] or ".").."/"
local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local MOD,floor=4294967296,math.floor
local and4,or4,xor4={},{},{}
for a=0,15 do
    and4[a],or4[a],xor4[a]={},{},{}
    for b=0,15 do
        local aa,bb,p,av,ov,xv=a,b,1,0,0,0
        for _=1,4 do
            local x,y=aa%2,bb%2
            if x==1 and y==1 then av=av+p end
            if x==1 or y==1 then ov=ov+p end
            if x~=y then xv=xv+p end
            aa,bb,p=floor(aa/2),floor(bb/2),p*2
        end
        and4[a][b],or4[a][b],xor4[a][b]=av,ov,xv
    end
end
local function bitOp(a,b,lookup)
    a,b=a%MOD,b%MOD
    local result,p=0,1
    for _=1,8 do result=result+lookup[a%16][b%16]*p;a,b,p=floor(a/16),floor(b/16),p*16 end
    return result
end
local bits=bit or {
    band=function(a,b) return bitOp(a,b,and4) end,
    bor=function(a,b) return bitOp(a,b,or4) end,
    bxor=function(a,b) return bitOp(a,b,xor4) end,
    bnot=function(a) return MOD-1-a%MOD end,
    rshift=function(a,n) return floor((a%MOD)/2^n) end,
    lshift=function(a,n) return (a%2^(32-n))*2^n end,
}
local c={scope="first",stores={},writable=true,ready=true,clock=0,profile=0,validated=0,sent={},frames={}}
local D={
    GuildKey=function() return "Example Guild" end,
    Channel=function() return c.scope end,
    StorageWritable=function() return c.writable end,
    Player=function() return "Observer-Realm" end,
    Domain=function(name,create)
        c.stores[c.scope]=c.stores[c.scope] or {}
        local store=c.stores[c.scope]
        if create then store[name]=store[name] or {} end
        return store[name]
    end,
}
local env=setmetatable({
    bit=bits,GetTime=function() return c.clock end,
    debugprofilestop=function() return c.profile end,
    C_ChatInfo={RegisterAddonMessagePrefix=function() return true end},
    CreateFrame=function()
        local frame={scripts={}}
        function frame:RegisterEvent() end
        function frame:SetScript(event,callback) self.scripts[event]=callback end
        c.frames[#c.frames+1]=frame
        return frame
    end,
},{__index=_G})
env._G=env
local A={Data=D}
for _,file in ipairs({"Shared.lua","Sync.lua"}) do
    setfenv(assert(loadfile(base..file)),env)("IWillRememberYou",A)
end
local S,Sync=A.Shared,A.Sync
local peer={name="Reader-Realm"}
Sync.FeaturePeers=function() return {peer} end
Sync.SendFeature=function(_,_,body) c.sent[#c.sent+1]=body;return true end
Sync.WorldReady=function() return c.ready end

-- Known SHA-256 vectors also check padding across the one-block boundary.
for _,vector in ipairs({
    {"","e3b0c44298fc1c149afbf4c8"},
    {"abc","ba7816bf8f01cfea414140de"},
    {"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq","248d6a61d20638b8e5c02693"},
    {string.rep("inventory token\n",64)},
}) do
    local text,expected=vector[1],vector[2] or Sync.Digest(vector[1])
    local blocks=floor((#text+72)/64)
    for _,limit in ipairs({1,3}) do
        local job,count,done,hash=assert(Sync.BeginDigest(text)),0
        repeat done,hash=job:Step(limit);count=count+1 until done
        check(hash==expected and Sync.Digest(text)==expected,"Incremental digest changed the wire hash")
        check(count==math.ceil(blocks/limit),"Digest step exceeded its requested block count")
        local again,same=job:Step(1)
        check(again and same==hash,"Completed digest was not stable")
    end
end

local beginDigest=Sync.BeginDigest
local hashSteps,maxBlocks=0,0
Sync.BeginDigest=function(text)
    local job=assert(beginDigest(text))
    return {Step=function(_,blocks)
        hashSteps=hashSteps+1;maxBlocks=math.max(maxBlocks,blocks)
        c.profile=c.profile+4
        return job:Step(blocks)
    end}
end
local function validate(_,value)
    c.validated=c.validated+1;c.profile=c.profile+4
    return type(value)=="table" and type(value.revision)=="number" and type(value.text)=="string"
end
S.Register("items",{Validate=validate,Merge=function(old,new)
    return old.revision>new.revision and old or new
end})
local function value(i,revision) return {revision=revision or 1,text="Recipe "..i..string.rep(" material",8)} end
local store=D.Domain("items",true)
for i=1,48 do store[("k%03d"):format(i)]=value(i) end
local function drain()
    local steps=0
    repeat
        steps=steps+1
        local pending=S.StepInventory()
        assert(steps<1000,"Bounded inventory preparation did not finish")
        if not pending then return steps end
    until false
end
local function flush()
    for _=1,12 do S.Tick() end
end
local function contains(text)
    for _,body in ipairs(c.sent) do if body==text then return true end end
    return false
end
local function expectedHash(records)
    local tokens={}
    for key,record in pairs(records) do tokens[#tokens+1]=key..":"..S.Hash(record) end
    table.sort(tokens)
    return Sync.Digest(table.concat(tokens,"\n"))
end
local initialHash=expectedHash(store)
S.Tick()
check(c.validated==0 and #c.sent==0,"Cold tick synchronously prepared or advertised an incomplete inventory")
for _=1,100 do S.Receive(peer,"L/items/-") end
check(c.validated==0 and #c.sent==0,"Repeated peer requests forced synchronous inventory work")
local pending=S.StepInventory()
check(pending and c.validated==1,"One expensive record exceeded the worker time budget")
c.ready=false
for _=1,8 do S.StepInventory() end
check(c.validated==1,"Inventory worker continued during a zone transition")
c.ready,c.writable=true,false
S.StepInventory()
check(c.validated==1,"Inventory worker continued with read-only storage")
c.writable=true
while c.validated<48 do
    local before=c.validated
    S.StepInventory()
    check(c.validated-before<=1,"Worker processed several expensive records in one callback")
end
check(#c.sent==0,"Partial inventory was sent before aggregate hashing finished")
local before=hashSteps
check(S.StepInventory() and hashSteps==before+1,"Aggregate inventory hash was not processed incrementally")
drain();flush()
check(contains("H/items/"..initialHash),"Completed inventory did not advertise the original wire hash")
check(maxBlocks<=4 and hashSteps>1,"Aggregate hash escaped its bounded block budget")

-- An in-progress replacement continues to serve its last complete immutable
-- snapshot, including record chunks, while Put can move to newer generations.
local oldData=S.Encode(store.k001)
local oldHash=S.Hash(store.k001)
check(S.Put("items","k001",value(1,2)),"First replacement failed")
c.sent={};S.Tick();S.StepInventory()
check(S.Put("items","k001",value(1,3)),"Concurrent replacement failed")
S.Receive(peer,"Q/items/k001/"..oldHash.."/0");flush()
check(contains("D/"..oldHash.."/0/"..#oldData.."/"..oldData:sub(1,150)),
    "Dirty inventory mixed newer data into its last completed snapshot")
check(store.k001.revision==3,"A snapshot build rewrote newer saved data")
drain();c.sent={};flush()
local latestHash=expectedHash(store)
check(contains("H/items/"..latestHash),"A write during preparation left the next generation stalled")
c.sent={}
local latestData,latestRecordHash=S.Encode(store.k001),S.Hash(store.k001)
S.Receive(peer,"Q/items/k001/"..latestRecordHash.."/0");flush()
check(contains("D/"..latestRecordHash.."/0/"..#latestData.."/"..latestData:sub(1,150)),
    "Completed replacement did not serve its matching latest record")

-- A real scope change cancels both pending jobs and completed snapshots.
check(S.Put("items","k001",value(1,4)),"Scope fixture replacement failed")
S.Tick();S.StepInventory()
c.scope="second"
local second=D.Domain("items",true)
second.only={revision=1,text="Second channel"}
c.sent={};S.Tick()
check(#c.sent==0,"Old scope inventory leaked before the new scope was ready")
drain();flush()
check(contains("H/items/"..expectedHash(second)),"New scope did not prepare its own inventory")
check(not contains("H/items/"..latestHash),"Old scope catalog survived a scope reset")
c.sent={};S.Receive(peer,"Q/items/k001/"..latestRecordHash.."/0");flush()
check(#c.sent==0,"Old scope record was served in a new channel")

-- Reset requires verification again, and unavailable live crypto fails closed.
S.Reset();c.sent={};c.validated=0
Sync.BeginDigest=function() return nil end
S.Tick();drain();flush()
check(c.validated>0 and #c.sent==0,"Missing live crypto advertised a fallback or reused an old snapshot")
print(("%d shared inventory budget, snapshot and digest checks passed"):format(checks))
