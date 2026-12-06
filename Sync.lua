local _, A = ...
local D, S = A.Data, {}
A.Sync = S

-- GUILD carries signed presence only. Record IDs and contents travel by
-- addressed WHISPER between current guildmates who know the same invite.
-- Earlier releases cannot represent a reconciled negative report. A separate
-- protocol keeps those releases from receiving an incomplete view of it.
local PREFIX, PAGE_SIZE, CHUNK = "IWRY3", 6, 160
local OLD_PREFIX = "IWRY1"
local HELLO_PERIOD, PEER_LIFETIME = 50, 165
local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
local TARGET_OFFLINE = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.TargetOffline or 12
local bits = bit or bit32
local floor, byte, char, format = math.floor, string.byte, string.char, string.format
local MOD = 4294967296
local function secret(value)
    return issecretvalue and issecretvalue(value)
end

-- SHA-256 / HMAC (FIPS 180-4 / RFC 2104). WoW's bit library has shifts
-- across client families, including versions without a rotate primitive.
local K = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
}
local function word(n)
    return char(floor(n/16777216)%256, floor(n/65536)%256, floor(n/256)%256, n%256)
end
local function beginSHA256(s)
    local xor, band, rs, ls = bits.bxor, bits.band, bits.rshift, bits.lshift
    local function rot(x, n) return bits.bor(rs(x,n), ls(x,32-n)) end
    local size = #s
    s = s .. char(128) .. string.rep(char(0),(55-size)%64) .. word(0) .. word(size*8)
    local h = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
    local w, position, result = {}, 1, nil
    return function(blocks)
    if result then return true,result end
    blocks=math.max(1,floor(blocks or 1))
    for p=position,math.min(#s,position+blocks*64-1),64 do
        for i=1,16 do
            local a,b,c,d = byte(s,p+(i-1)*4,p+(i-1)*4+3)
            w[i] = ((a*256+b)*256+c)*256+d
        end
        for i=17,64 do
            local x,y = w[i-15],w[i-2]
            local u = xor(xor(rot(x,7),rot(x,18)),rs(x,3))
            local v = xor(xor(rot(y,17),rot(y,19)),rs(y,10))
            w[i] = (w[i-16]+u+w[i-7]+v)%MOD
        end
        local a,b,c,d,e,f,g,z = unpack(h)
        for i=1,64 do
            local sigma = xor(xor(rot(e,6),rot(e,11)),rot(e,25))
            local choose = xor(band(e,f),band(bits.bnot(e),g))
            local t = (z+sigma+choose+K[i]+w[i])%MOD
            local maj = xor(xor(band(a,b),band(a,c)),band(b,c))
            local v = xor(xor(rot(a,2),rot(a,13)),rot(a,22))
            z,g,f,e,d,c,b,a = g,f,e,(d+t)%MOD,c,b,a,(t+v+maj)%MOD
        end
        local r = {a,b,c,d,e,f,g,z}
        for i=1,8 do h[i] = (h[i]+r[i])%MOD end
        position=p+64
    end
    if position<=#s then return false end
    for i=1,8 do h[i] = word(h[i]) end
    result=table.concat(h)
    s,w=nil,nil
    return true,result
    end
end
local function sha256(s)
    local _,result=beginSHA256(s)(math.huge)
    return result
end
local function hex(s)
    return (s:gsub(".",function(c) return format("%02x",byte(c)) end))
end
function S.Digest(text)
    if not bits then return nil end
    return hex(sha256(text):sub(1,12))
end
-- Large shared inventories use the same wire hash, computed across frames.
function S.BeginDigest(text)
    if not bits or type(text)~="string" then return nil end
    local step=beginSHA256(text)
    return {Step=function(_,blocks)
        local done,result=step(blocks)
        if done then return true,hex(result:sub(1,12)) end
        return false
    end}
end
local function makeSigner(key)
    local inner,outer = {},{}
    for i=1,64 do
        local n = byte(key,i) or 0
        inner[i],outer[i] = char(bits.bxor(n,54)),char(bits.bxor(n,92))
    end
    inner,outer = table.concat(inner),table.concat(outer)
    return function(text) return hex(sha256(outer..sha256(inner..text)):sub(1,12)) end
end

local reportFields = {"id","author","at","subject","member","category","note"}
local categoryFields = {"id","author","at","category"}
local fields = {
    R = reportFields, P = reportFields,
    C = categoryFields, G = categoryFields,
    W = {"id","author","at","target"},
    S = {"id","author","at","target","note"},
}
local MAX_PARTS, MAX_EXTENSIONS = 18, 4096
local MAX_PROFILE_AUTHORS, MAX_REMEMBERED = 4096, 8192
local MAX_WIRE = MAX_PARTS * CHUNK
local baseKeys = {}
for kind, names in pairs(fields) do
    local keys = { kind=true }
    for _, name in ipairs(names) do keys[name]=true end
    baseKeys[kind]=keys
end
local function validID(id)
    return type(id)=="string" and #id==25 and fields[id:sub(1,1)] and id:sub(2):match("^[0-9a-f]+$") ~= nil
end
local function extensionID(id)
    return type(id)=="string" and #id==25 and id:match("^X[0-9a-f]+$")~=nil
end
-- On a fresh install fetch status changes before the corresponding reports.
-- An in-progress pull can also receive a later change on the next pass.
local order = {["-"]=0, W=1, S=2, C=3, G=4, R=5, P=6, X=7}
local function before(a,b)
    local x,y=order[a:sub(1,1)],order[b:sub(1,1)]
    if x==y then return a<b end
    return x<y
end
local function escape(text)
    return (text:gsub("([^a-zA-Z0-9 .,'_-])",function(c) return format("%%%02x",byte(c)) end))
end
local function unescape(text)
    return (text:gsub("%%(%x%x)",function(c) return char(tonumber(c,16)) end))
end
local function encode(record)
    local parts = {record.kind}
    for _,field in ipairs(fields[record.kind]) do
        local value = tostring(record[field])
        parts[#parts+1] = #value..":"..value
    end
    -- ASCII transport also prevents splitting UTF-8 glyphs at packet boundaries.
    return escape(table.concat(parts))
end
local function decode(encoded)
    local wire = unescape(encoded)
    local kind = wire:sub(1,1)
    if not fields[kind] then return end
    local record,pos = {kind=kind},2
    for _,field in ipairs(fields[kind]) do
        local stop = wire:find(":",pos,true)
        if not stop or stop-pos>4 then return end
        local n = wire:sub(pos,stop-1)
        if not n:match("^%d+$") then return end
        n=tonumber(n)
        if stop+n>#wire then return end
        record[field],pos = wire:sub(stop+1,stop+n),stop+n+1
    end
    -- A compatible peer can append length-prefixed optional values. Use the
    -- understood prefix and retain the tail verbatim, indexed by record ID.
    local tailStart=pos
    while pos<=#wire do
        local stop=wire:find(":",pos,true)
        if not stop or stop-pos>4 then return end
        local raw=wire:sub(pos,stop-1)
        if not raw:match("^%d+$") then return end
        pos=stop+1+tonumber(raw)
        if pos>#wire+1 then return end
    end
    record.at = tonumber(record.at)
    local tail
    if tailStart<=#wire then tail="T"..record.id..escape(wire:sub(tailStart)) end
    return record,tail
end

-- E3 snapshots are immutable, addressed by the first 96 bits of SHA-256 of
-- the exact ASCII transfer bytes. "1" identifies the typed table codec.
-- An unknown codec remains opaque and can pass through an older replica.
local function extended(record)
    local known=baseKeys[record.kind]
    if not known then return true end
    for key in pairs(record) do if not known[key] then return true end end
end
local function encodeSnapshot(record)
    local out, seen, size, items = {"1"}, {}, 1, 0
    local function put(s)
        size=size+#s
        if size>MAX_WIRE then return false end
        out[#out+1]=s
        return true
    end
    local function write(value,depth)
        local ty=type(value)
        if ty=="boolean" then return put(value and "y" or "z") end
        if ty=="string" or ty=="number" then
            if ty=="number" and (value~=value or math.abs(value)==math.huge) then return end
            local s=ty=="string" and value or format("%.17g",value)
            if #s>MAX_WIRE then return end
            return put((ty=="string" and "s" or "n")..#s..":"..s)
        end
        if ty~="table" or depth>10 or seen[value] then return end
        seen[value]=true
        local keys={}
        for key in pairs(value) do
            items=items+1
            if items>1024 then return end
            if type(key)~="string" and (type(key)~="number" or key<=0 or key~=floor(key) or key==math.huge) then return end
            keys[#keys+1]=key
        end
        table.sort(keys,function(a,b)
            if type(a)==type(b) then return a<b end
            return type(a)=="number"
        end)
        if not put("t"..#keys..":") then return end
        for _,key in ipairs(keys) do
            if not write(key,depth+1) or not write(value[key],depth+1) then return end
        end
        seen[value]=nil
        return true
    end
    if not write(record,0) then return end
    local payload=escape(table.concat(out))
    if #payload<=MAX_WIRE then return payload end
end
local function decodeSnapshot(payload)
    local wire=unescape(payload)
    if wire:sub(1,1)~="1" then return end
    local pos,items=2,0
    local function read(depth)
        local tag=wire:sub(pos,pos)
        pos=pos+1
        if tag=="y" then return true elseif tag=="z" then return false end
        if tag~="s" and tag~="n" and tag~="t" then return end
        local stop=wire:find(":",pos,true)
        if not stop or stop-pos>4 then return end
        local raw=wire:sub(pos,stop-1)
        if not raw:match("^%d+$") then return end
        local n=tonumber(raw)
        pos=stop+1
        if tag~="t" then
            if pos+n-1>#wire then return end
            local s=wire:sub(pos,pos+n-1)
            pos=pos+n
            if tag=="s" then return s end
            local v=tonumber(s)
            if v and v==v and math.abs(v)~=math.huge then return v end
            return
        end
        items=items+n
        if depth>10 or items>1024 then return end
        local result={}
        for i=1,n do
            local k=read(depth+1)
            if type(k)~="string" and (type(k)~="number" or k<=0 or k~=floor(k)) then return end
            local v=read(depth+1)
            if v==nil or result[k]~=nil then return end
            result[k]=v
        end
        return result
    end
    local record=read(0)
    if pos==#wire+1 and type(record)=="table" then return record end
end
local function versionParts(version)
    if type(version)~="string" or #version>20 then return end
    local a,b,c=version:match("^(%d+)%.(%d+)%.(%d+)$")
    if a and #a<=6 and #b<=6 and #c<=6 then return tonumber(a),tonumber(b),tonumber(c) end
end
local function newer(left,right)
    local a,b,c=versionParts(left)
    local x,y,z=versionParts(right)
    return a and x and (a>x or (a==x and (b>y or (b==y and c>z))))
end

local guild, code, player, nonce, sign
local wireGuild, oldWireGuild
local peers, queue, pull = {},{},nil
local oldPeers={}
local nextHello, lastHello, sendAfter, blockedUntil, scanAfter = 0,-100,0,0,0
local recheckAfter, extensionHelloAt
local catalog, extraCatalog
local worldPaused, worldReadyAt = false, 0
function S:WorldReady()
    if worldPaused or GetTime()<worldReadyAt or not D.Player() then return false end
    local inGuild=IsInGuild and IsInGuild()
    if secret(inGuild) then return false end
    -- During zoning the guild name can disappear even while membership stays
    -- true. Keep the last good scope until the game supplies its identity.
    if inGuild~=false and not D.GuildKey() then return false end
    return true
end
local prefixOK = true
if register then
    local ok,result = pcall(register,PREFIX)
    prefixOK = ok and not secret(result) and result~=false
    if C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered then
        local checked,registered=pcall(C_ChatInfo.IsAddonMessagePrefixRegistered,PREFIX)
        prefixOK=checked and not secret(registered) and registered
    end
    -- Listen only for signed presence so members can see who needs to update.
    -- No requests or responses are ever sent with the earlier prefix.
    pcall(register,OLD_PREFIX)
end

local function indexID(book,id,remove)
    if remove and not book.seen[id] or not remove and book.seen[id] then return end
    local delta=remove and -1 or 1
    book.seen[id]=not remove or nil
    book.digest,book.ordered=nil,nil
    book.n=book.n+delta
    for i=1,3 do
        local start=2+(i-1)*8
        book[i]=(book[i]+delta*tonumber(id:sub(start,start+7),16))%MOD
    end
    book[1]=(book[1]+delta*byte(id,1))%MOD
end
local function snapshotID(payload)
    return "X"..hex(sha256(payload):sub(1,12))
end
local function validSnapshot(id,payload)
    return extensionID(id) and type(payload)=="string" and #payload>0 and #payload<=MAX_WIRE
        and not payload:find("[^ -~]") and snapshotID(payload)==id
end
-- A 1.2.1 replica can still list old schedule snapshots. Remember recently
-- seen hashes apart from the advertised index so changing its digest doesn't
-- cause us to download its history again.
local function remember(id)
    if extraCatalog.skipped[id] then return end
    local pos=extraCatalog.nextSkip
    local old=extraCatalog.skipRing[pos]
    if old then extraCatalog.skipped[old]=nil end
    extraCatalog.skipped[id],extraCatalog.skipRing[pos]=true,id
    extraCatalog.nextSkip=pos%MAX_REMEMBERED+1
end
local function storeSnapshot(id,payload)
    if extraCatalog.seen[id] then return false end
    if extraCatalog.n-extraCatalog.profileCount>=MAX_EXTENSIONS then remember(id) return false end
    local store=D.Extensions(true)
    if not store then return false end
    store[id]=payload
    indexID(extraCatalog,id)
    return true
end
local function sameProfile(record,stored)
    if type(stored)~="table" then return false end
    for k,v in pairs(record) do if stored[k]~=v then return false end end
    -- Missing optional keys have meaning in the profile schema.
    return record.secondary==stored.secondary and record.availabilityVersion==stored.availabilityVersion
end
local function storeProfile(record,id,payload)
    local author=record.author:lower()
    local prior=extraCatalog.profiles[author]
    local store=D.Extensions(true)
    if not store then return end
    if prior and not A.Availability.IsNewer(record,prior.record) then
        if id and id~=prior.hash then
            remember(id)
            store[id]=nil
        end
        return
    end
    if not prior and extraCatalog.profileCount>=MAX_PROFILE_AUTHORS then
        if id then remember(id) end
        return
    end
    payload=payload or encodeSnapshot(record)
    if not payload then return end
    id=id or snapshotID(payload)
    if prior then
        -- Keep a briefly advertised payload available for an in-flight q.
        local pos=extraCatalog.nextRecent
        local old=extraCatalog.recentRing[pos]
        if old then extraCatalog.recent[old]=nil end
        extraCatalog.recent[prior.hash],extraCatalog.recentRing[pos]=store[prior.hash],prior.hash
        extraCatalog.nextRecent=pos%64+1
        remember(prior.hash)
        indexID(extraCatalog,prior.hash,true)
        store[prior.hash]=nil
    else
        extraCatalog.profileCount=extraCatalog.profileCount+1
    end
    extraCatalog.profiles[author]={hash=id,record=record}
    store[id]=payload
    indexID(extraCatalog,id)
end
local function indexRecord(id,record)
    if not D.ValidRecord(record,id) then return end
    if validID(id) then indexID(catalog,id) end
    if A.Availability.IsPlain(record) then
        storeProfile(record)
    elseif extended(record) and extraCatalog.n-extraCatalog.profileCount<MAX_EXTENSIONS then
        local payload=encodeSnapshot(record)
        if payload then storeSnapshot(snapshotID(payload),payload) end
    end
end
local function inventory(extra)
    if not catalog then
        catalog={0,0,0,n=0,seen={}}
        extraCatalog={0,0,0,n=0,seen={},profiles={},profileCount=0,
            skipped={},skipRing={},nextSkip=1,recent={},recentRing={},nextRecent=1}
        local records=D.Records() or {}
        for id,payload in pairs(D.Extensions(false) or {}) do
            if validSnapshot(id,payload) then
                local item=decodeSnapshot(payload)
                if A.Availability.IsPlain(item) and sameProfile(item,records[item.id]) then
                    storeProfile(item,id,payload)
                elseif extraCatalog.n-extraCatalog.profileCount<MAX_EXTENSIONS then
                    indexID(extraCatalog,id)
                end
            end
        end
        for id,record in pairs(records) do indexRecord(id,record) end
    end
    local book=extra and extraCatalog or catalog
    if not book.digest then
        local checksum=format("%x-%08x%08x%08x",book.n,book[1],book[2],book[3])
        local purpose=extra and "extensions" or "inventory"
        book.digest=sign(purpose.."\t"..wireGuild.."\t"..checksum)
    end
    return book.digest,book
end
local function advertiseSoon()
    local now=GetTime()
    nextHello=math.min(nextHello,math.max(now+1+math.random(),lastHello+4))
end
function S:Changed(first, second)
    local record = type(first)=="table" and first or second
    if not D.StorageWritable() then return end
    if catalog and record and record.id then indexRecord(record.id,record) else catalog,extraCatalog=nil,nil end
    advertiseSoon()
end
function S:Reset()
    guild,code,player=D.GuildKey(),D.Channel(),D.Player()
    wireGuild=D.GuildWireKey()
    oldWireGuild=wireGuild and ("IWRY2\031"..wireGuild)
    if wireGuild then wireGuild="IWRY3\031"..wireGuild end
    peers,queue,pull,catalog,extraCatalog={}, {},nil,nil,nil
    oldPeers={}
    sign,nonce,extensionHelloAt=nil,nil,nil
    recheckAfter=GetTime()+8
    nextHello,lastHello,sendAfter,blockedUntil,scanAfter=GetTime()+1,-100,0,0,0
    if D.StorageWritable() and guild and wireGuild and code and player and bits and prefixOK and send then
        sign=makeSigner(code)
        nonce=format("%08x%04x%04x",time()%MOD,math.random(0,65535),math.random(0,65535))
    end
    if A.Shared then A.Shared.Reset() end
end
local function active()
    if not S:WorldReady() then return false end
    if not recheckAfter then return false end
    if not D.StorageWritable() then return false end
    if not sign then
        -- Player or guild info can be temporarily unavailable on a zoning
        -- frame. Recover even when the game's next event has the same guild.
        if not recheckAfter or GetTime()<recheckAfter then return false end
        recheckAfter=GetTime()+8
        if not bits or not prefixOK or not send or not D.Channel() then return false end
        S:Reset()
        return sign~=nil
    end
    if guild~=D.GuildKey() or code~=D.Channel() or player~=D.Player() then S:Reset() end
    return sign~=nil
end
local function transmit(message,distribution,target)
    local ok,result=pcall(send,PREFIX,message,distribution,target)
    if secret(result) then
        blockedUntil,sendAfter=GetTime()+15,GetTime()+2
        return false
    end
    if ok and (result==nil or result==true or result==0) then return true end
    -- An unavailable recipient is not a rate limit or a global failure.
    if ok and result==TARGET_OFFLINE and distribution=="WHISPER" then return false,"offline" end
    local now=GetTime()
    if ok and result==3 then
        sendAfter=now+2
    else
        blockedUntil,sendAfter=now+15,now+2
    end
    return false
end

local function signHello(scope,name,session,digest)
    return sign(table.concat({"presence",scope,name:lower(),session,digest},"\t"))
end
local function signCapabilities(name,session,version,digest)
    return sign(table.concat({"capabilities",wireGuild,name:lower(),session,version,digest},"\t"))
end
local function whisperProof(from,fromNonce,to,toNonce)
    return sign(table.concat({"whisper",wireGuild,from:lower(),fromNonce,to:lower(),toNonce},"\t"))
end
local function available(peer)
    return GetTime()-peer.last<=PEER_LIFETIME and D.IsGuildMember(peer.name)
        and D.GuildMemberOnline(peer.name)~=false
end
local function retire(peer)
    local key=peer.name:lower()
    if peers[key]==peer then peers[key]=nil end
    if pull and pull.peer==peer then pull=nil end
    for i=#queue,1,-1 do
        if queue[i].peer==peer then table.remove(queue,i) end
    end
end
local function whisper(peer,op,body)
    if peers[peer.name:lower()]~=peer or not available(peer) then retire(peer) return false end
    if #queue>=120 then return false end
    local message=op.."/"..peer.outbound.."/"..body
    local pending=0
    for _,entry in ipairs(queue) do
        if entry.peer==peer then
            if entry.message==message then return true end
            pending=pending+1
        end
    end
    if pending<24 and #message<=240 then queue[#queue+1]={peer=peer,message=message} return true end
    return false
end
function S:FeaturePeers()
    local result={}
    for _,peer in pairs(peers) do
        if peer.version and not newer("1.4.0",peer.version) and available(peer) then result[#result+1]=peer end
    end
    table.sort(result,function(a,b) return a.name:lower()<b.name:lower() end)
    return result
end
function S:SendFeature(peer,body)
    if not active() or peers[peer.name:lower()]~=peer or type(body)~="string" or #body>210 then return false end
    return whisper(peer,"Z",body)
end
local function presence(name,sender,message)
    if message:sub(1,3)=="E3/" then
        local session,version,digest,mac=message:match("^E3/(%x+)/([%d%.]+)/(%x+)/(%x+)$")
        local p=peers[name:lower()]
        if not p or session~=p.nonce or not versionParts(version) or #digest~=24 or #mac~=24 then return end
        if signCapabilities(name,session,version,digest)==mac then
            p.version,p.extraDigest=version,digest
        end
        return
    end
    local session,digest,mac=message:match("^H3/(%x+)/(%x+)/(%x+)$")
    if not session or #session~=16 or #mac~=24 or #digest~=24 then return end
    if signHello(wireGuild,name,session,digest)~=mac then return end
    oldPeers[name:lower()]=nil
    local p=peers[name:lower()]
    if not p or session~=p.nonce then
        if p then retire(p) end
        -- WoW may append a realm to a Forever surname in an event. Compare
        -- canonical identity, but keep the exact sender address for replies.
        p={name=name,address=sender,nonce=session,
           outbound=whisperProof(player,nonce,name,session),inbound=whisperProof(name,session,player,nonce)}
        peers[name:lower()]=p
        advertiseSoon()
    end
    p.address,p.digest,p.last=sender,digest,GetTime()
end
local function oldPresence(name,message)
    local version,session,digest,mac=message:match("^(H2?)/(%x+)/(%x+)/(%x+)$")
    if not session or #session~=16 or #mac~=24 or #digest~=24 then return end
    local scope=oldWireGuild
    if version=="H" then scope=select(2,D.GuildWireKey()) end
    if scope and signHello(scope,name,session,digest)==mac then
        oldPeers[name:lower()]={name=name,last=GetTime()}
    end
end

local function sendPage(peer,after,extra)
    local test=extra and extensionID or validID
    if after~="-" and not test(after) then return end
    local _,book=inventory(extra)
    if not book.ordered then
        book.ordered={}
        for id in pairs(book.seen) do book.ordered[#book.ordered+1]=id end
        table.sort(book.ordered,before)
    end
    local ordered=book.ordered
    -- A key cursor survives concurrent inserts. A later inventory pass picks
    -- up any insert that sorted before the cursor of an in-progress snapshot.
    local lo,hi=1,#ordered+1
    while lo<hi do
        local mid=floor((lo+hi)/2)
        if before(after,ordered[mid]) then hi=mid else lo=mid+1 end
    end
    local last=math.min(lo+PAGE_SIZE-1,#ordered)
    local ids={}
    for i=lo,last do ids[#ids+1]=ordered[i] end
    whisper(peer,extra and "i" or "I",after.."/"..(last<#ordered and "1" or "0").."/"..table.concat(ids,","))
end
local function sendRecord(peer,id,extra)
    local data
    if extra then
        if not extensionID(id) then return end
        local store=D.Extensions(false)
        data=(store and store[id]) or (extraCatalog and extraCatalog.recent[id])
        if not validSnapshot(id,data) then return end
    else
        if not validID(id) then return end
        local records=D.Records()
        local record=records and records[id]
        if not D.ValidRecord(record,id) then return end
        data=encode(record)
    end
    local count=math.ceil(#data/CHUNK)
    if count>MAX_PARTS then return end
    for i=1,count do
        whisper(peer,extra and "d" or "D",id.."/"..i.."/"..count.."/"..data:sub((i-1)*CHUNK+1,i*CHUNK))
    end
end

local function request(op,arg)
    if pull.extra then op=op:lower() end
    pull.op,pull.arg,pull.tries,pull.deadline=op,arg,1,GetTime()+10
    pull.parts,pull.total={},nil
    whisper(pull.peer,op,arg)
end
local function advance()
    local records=pull.extra and extraCatalog.seen or (D.Records() or {})
    while pull.pos<=#pull.ids do
        local id=pull.ids[pull.pos]
        pull.pos=pull.pos+1
        local skipped=pull.extra and extraCatalog.skipped[id]
        if (pull.extra or validID(id)) and not records[id] and not skipped then request("Q",id) return end
    end
    if pull.more then
        request("L",pull.ids[#pull.ids])
    else
        if pull.extra then
            pull.peer.extraDone,pull.peer.extraAudited=pull.digest,GetTime()
        else
            pull.peer.done,pull.peer.audited=pull.digest,GetTime()
        end
        pull=nil
    end
end
local function receivePage(peer,body,extra)
    if not pull or pull.peer~=peer or pull.op~=(extra and "l" or "L") then return end
    local cursor,more,list=body:match("^([^/]+)/([01])/(.*)$")
    if cursor~=pull.arg then return end
    local ids,last={},cursor
    for id in list:gmatch("[^,]+") do
        if #id~=25 or not id:match("^[A-Z][0-9a-f]+$") or #ids>=PAGE_SIZE then return end
        if extra and not extensionID(id) then return end
        local comparable=extra or ((last=="-" or validID(last)) and validID(id))
        if last==id or (comparable and not before(last,id)) then return end
        ids[#ids+1],last=id,id
    end
    if table.concat(ids,",")~=list or (more=="1" and #ids~=PAGE_SIZE) then return end
    -- Compatible writers put new kinds in E3. If an unfamiliar base writer
    -- used an unknown ID as a page cursor, continue past it at most once.
    if not extra and more=="1" and not validID(last) then
        pull.unknownCursors=pull.unknownCursors or {}
        pull.unknownPages=(pull.unknownPages or 0)+1
        if pull.unknownCursors[last] or pull.unknownPages>64 then more="0" end
        pull.unknownCursors[last]=true
    end
    pull.ids,pull.pos,pull.more=ids,1,more=="1"
    advance()
end
local function receivePart(peer,body,extra)
    if not pull or pull.peer~=peer or pull.op~=(extra and "q" or "Q") then return end
    local id,i,n,data=body:match("^([^/]+)/(%d%d?)/(%d%d?)/(.+)$")
    if id~=pull.arg then return end
    i,n=tonumber(i),tonumber(n)
    if i<1 or i>n or n>MAX_PARTS or #data>CHUNK or (i<n and #data~=CHUNK) then return end
    if pull.total and n~=pull.total then return end
    pull.parts[i],pull.total=data,n
    for j=1,n do if not pull.parts[j] then return end end
    local payload=table.concat(pull.parts)
    if extra then
        if validSnapshot(id,payload) then
            local record=decodeSnapshot(payload)
            if A.Availability.IsPlain(record) then
                D.Merge(record)
                local stored=(D.Records() or {})[record.id]
                if sameProfile(record,stored) then storeProfile(record,id,payload) else storeSnapshot(id,payload) end
            elseif storeSnapshot(id,payload) and record and extended(record) and D.ValidRecord(record,record.id) then
                local changed,stored=D.Merge(record)
                if changed then S:Changed(stored or record) end
            end
            advertiseSoon()
        end
    else
        local record,tail=decode(payload)
        if record and record.id==id and D.ValidRecord(record,id) then
            if D.Merge(record) then S:Changed(record) end
            if tail and #tail<=MAX_WIRE and storeSnapshot(snapshotID(tail),tail) then advertiseSoon() end
        end
    end
    advance()
end
local function incoming(_,_,prefix,message,distribution,sender)
    if secret(prefix) or secret(distribution) then return end
    if prefix==OLD_PREFIX then
        if distribution~="GUILD" then return end
    elseif prefix~=PREFIX or (distribution~="GUILD" and distribution~="WHISPER") then return end
    if secret(message) or secret(sender) then return end
    if type(message)~="string" or #message>240 or not active() then return end
    local name=D.FullName(sender)
    if not name or name:lower()==player:lower() or not D.IsGuildMember(name) then return end
    if prefix==OLD_PREFIX then oldPresence(name,message) return end
    if distribution=="GUILD" then presence(name,sender,message) return end
    local peer=peers[name:lower()]
    if not peer or GetTime()-peer.last>PEER_LIFETIME then return end
    local op,proof,body=message:match("^([LIQDliqdZ])/(%x+)/(.*)$")
    if proof~=peer.inbound then return end
    if op=="Z" then
        if peer.version and not newer("1.4.0",peer.version) and A.Shared then A.Shared.Receive(peer,body) end
        return
    end
    local extra=op~=op:upper()
    if extra and not peer.extraDigest then return end
    op=op:upper()
    if op=="L" then sendPage(peer,body,extra)
    elseif op=="Q" then sendRecord(peer,body,extra)
    elseif op=="I" then receivePage(peer,body,extra)
    elseif op=="D" then receivePart(peer,body,extra) end
end

local function nextPull(now)
    local selected,selectedExtra
    for key,peer in pairs(peers) do
        if not available(peer) then
            retire(peer)
        elseif not pull and now>=(peer.retry or 0) then
            local digest=inventory()
            local changed=peer.digest~=digest and peer.digest~=peer.done
            -- Periodic full ID reconciliation also repairs a checksum collision.
            if not peer.audited and peer.digest==digest then peer.audited=now end
            local audit=peer.audited and now-peer.audited>=3600
            local extra=false
            if not changed and not audit and peer.extraDigest then
                local extraDigest=inventory(true)
                extra=peer.extraDigest~=extraDigest and peer.extraDigest~=peer.extraDone
                if not peer.extraAudited and extraDigest==peer.extraDigest then peer.extraAudited=now end
                if peer.extraAudited and now-peer.extraAudited>=3600 then extra=true end
            end
            if (changed or audit or extra) and (not selected or (peer.used or -1)<(selected.used or -1)) then
                selected,selectedExtra=peer,extra
            end
        end
    end
    if selected and not pull then
        selected.used=now
        pull={peer=selected,extra=selectedExtra,digest=selectedExtra and selected.extraDigest or selected.digest}
        request("L","-")
    elseif pull and pull.deadline<=now then
        if pull.tries>=3 then
            pull.peer.retry=now+30
            pull=nil
        else
            pull.tries,pull.deadline=pull.tries+1,now+10
            whisper(pull.peer,pull.op,pull.arg)
        end
    end
end
local function tick()
    if not active() then return end
    local now=GetTime()
    if now<sendAfter then return end
    if now>=nextHello then
        local digest=inventory()
        if transmit("H3/"..nonce.."/"..digest.."/"..signHello(wireGuild,player,nonce,digest),"GUILD") then
            lastHello,nextHello=now,now+HELLO_PERIOD+math.random(0,8)
            extensionHelloAt=now+0.5
        else
            nextHello=now+7
        end
        return
    end
    if extensionHelloAt and now>=extensionHelloAt then
        extensionHelloAt=nil
        local version=A.Version
        if versionParts(version) then
            local digest=inventory(true)
            local proof=signCapabilities(player,nonce,version,digest)
            transmit("E3/"..nonce.."/"..version.."/"..digest.."/"..proof,"GUILD")
        end
        return
    end
    if now>=scanAfter then
        nextPull(now)
        scanAfter=now+2
    end
    if #queue==0 and not pull and A.Shared then A.Shared.Tick() end
    local item=queue[1]
    if not item then return end
    local peer=item.peer
    if peers[peer.name:lower()]~=peer or not available(peer) then
        retire(peer)
    else
        local sent,reason=transmit(item.message,"WHISPER",peer.address)
        if sent then
            table.remove(queue,1)
        elseif reason=="offline" then
            -- Require fresh signed presence before trying this character again.
            retire(peer)
        else
            item.failures=(item.failures or 0)+1
            if item.failures>=3 then table.remove(queue,1) end
        end
    end
end
function S:Status()
    local writable,reason=D.StorageWritable()
    if not writable then return reason or "Read-only storage" end
    if not self:WorldReady() then return "Paused while changing zones" end
    if not D.Channel() then return "No channel joined" end
    if not bits or not send or not prefixOK then return "Addon messaging unavailable" end
    if GetTime()<blockedUntil then return "Game declined a sync message" end
    if pull then return "Syncing with "..pull.peer.name end
    local count,oldCount,latest=0,0,nil
    for _,peer in pairs(peers) do
        if available(peer) then
            count=count+1
            if peer.version and newer(peer.version,latest or A.Version) then latest=peer.version end
        end
    end
    if latest then return "Guildmate has IWRY "..latest end
    for key,peer in pairs(oldPeers) do
        if not available(peer) then
            oldPeers[key]=nil
        elseif not peers[key] then
            oldCount=oldCount+1
        end
    end
    if oldCount>0 then
        local update=oldCount==1 and "1 guildmate needs an addon update" or oldCount.." guildmates need an addon update"
        if count>0 then return count..(count==1 and " peer online  /  " or " peers online  /  ")..update end
        return update
    end
    if count==0 then return "Searching for peers" end
    return count==1 and "1 peer online" or count.." peers online"
end

local frame=CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent",function(self,event,...)
    if event=="PLAYER_LEAVING_WORLD" then
        worldPaused=true
    elseif event=="PLAYER_ENTERING_WORLD" then
        worldPaused,worldReadyAt=false,GetTime()+2
    else
        incoming(self,event,...)
    end
end)
local elapsed=0
frame:SetScript("OnUpdate",function(_,delta)
    elapsed=elapsed+delta
    if elapsed>=0.24 then elapsed=0 tick() end
end)
