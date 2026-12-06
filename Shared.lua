local _, A = ...
local D, S = A.Data, {}
A.Shared = S
local specs, catalogs, controls = {}, {}, {}
local recordCache = {}
local generations, builders, buildQueue = {}, {}, {}
local buildCursor = 1
local remote, outbox, partial, delivered = {}, {}, {}, {}
local pull, lastScope, serial, announceAt = nil, nil, 0, 0
local MAX_BYTES, MAX_NODES, CHUNK = 65536, 12000, 150
local MAX_CONTROL_BYTES, MAX_DELIVERED = 8192, 256
local ESCAPED_BYTE = "[%%%z\1-\31\127-\255]"
local function now() return GetTime and GetTime() or 0 end
local function safe(v) return not (issecretvalue and issecretvalue(v)) end
local function keyOK(k) return type(k) == "string" and #k > 0 and #k <= 120 and k:match("^[A-Za-z0-9_.:%-]+$") end
local function domainOK(k) return type(k) == "string" and #k <= 20 and k:match("^[a-z][a-z0-9_]*$") end
local function scope()
    return (D.GuildKey() or "") .. "/" .. (D.Channel() or "")
end
local function resetScope()
    if lastScope ~= scope() then S.Reset() end
end

-- Length-delimited, deterministic plain data; never evaluate received Lua.
function S.Encode(value)
    local out, seen, size, nodes = {}, {}, 0, 0
    local function emit(s)
        size = size + #s
        if size > MAX_BYTES then error("Shared object is too large.") end
        out[#out + 1] = s
    end
    local function encode(v, depth)
        nodes = nodes + 1
        if depth > 12 or nodes > MAX_NODES or not safe(v) then error("Invalid shared value.") end
        local t = type(v)
        if t == "string" then
            -- Keep ordinary recipe text readable on the ASCII transport. Bound
            -- raw input before scanning, then bound escapes before expansion.
            if #v + 2 > MAX_BYTES - size then error("Shared object is too large.") end
            local _, escaped = v:gsub(ESCAPED_BYTE, "")
            local length = #v + escaped * 2
            if length + #tostring(length) + 2 > MAX_BYTES - size then error("Shared object is too large.") end
            emit("u" .. length .. ":")
            emit((v:gsub(ESCAPED_BYTE, function(c) return string.format("%%%02x", string.byte(c)) end)))
        elseif t == "number" then
            if v ~= v or v == math.huge or v == -math.huge then error("Invalid number.") end
            emit("n" .. string.format("%.17g", v) .. ";")
        elseif t == "boolean" then emit(v and "t" or "f")
        elseif t == "table" then
            if seen[v] then error("Cyclic shared value.") end
            seen[v] = true
            local keys = {}
            for k in pairs(v) do
                if not safe(k) or (type(k) ~= "string" and type(k) ~= "number") then error("Invalid shared key.") end
                if type(k) == "number" and (k ~= k or k == math.huge or k == -math.huge) then error("Invalid shared key.") end
                if type(k) == "string" and #k > MAX_BYTES then error("Invalid shared key.") end
                keys[#keys + 1] = k
                if #keys * 2 + nodes > MAX_NODES then error("Too many values.") end
            end
            table.sort(keys, function(a,b) if type(a) ~= type(b) then return type(a) < type(b) end return a < b end)
            emit("m" .. #keys .. ":")
            for _, k in ipairs(keys) do encode(k, depth + 1) encode(v[k], depth + 1) end
            seen[v] = nil
        else error("Invalid shared type.") end
    end
    local ok, reason = pcall(encode, value, 0)
    if not ok then return nil, reason end
    return table.concat(out)
end
function S.Decode(encoded)
    if not safe(encoded) or type(encoded) ~= "string" or #encoded > MAX_BYTES then return nil end
    local pos, nodes = 1, 0
    local function count()
        local a,b,n = encoded:find("^(%d+):", pos)
        if not a or #n > 6 then error("Invalid length.") end
        pos = b + 1
        return tonumber(n)
    end
    local function decode(depth)
        nodes = nodes + 1
        if nodes > MAX_NODES or depth > 12 then error("Invalid nesting.") end
        local tag = encoded:sub(pos,pos)
        pos = pos + 1
        if tag == "t" then return true elseif tag == "f" then return false
        elseif tag == "u" then
            local n = count()
            if n > #encoded - pos + 1 then error("Truncated string.") end
            local escaped = encoded:sub(pos, pos + n - 1)
            if escaped:find("[^ -~]") then error("Invalid text.") end
            local cursor = 1
            while true do
                local mark = escaped:find("%", cursor, true)
                if not mark then break end
                if not escaped:sub(mark + 1, mark + 2):match("^[0-9a-f][0-9a-f]$") then error("Invalid escape.") end
                cursor = mark + 3
            end
            pos = pos + n
            return (escaped:gsub("%%(%x%x)", function(h) return string.char(tonumber(h,16)) end))
        elseif tag == "s" then
            -- Preserve decoding of the initial hexadecimal format.
            local n = count()
            if n * 2 > #encoded - pos + 1 then error("Truncated string.") end
            local hex = encoded:sub(pos, pos + n * 2 - 1)
            if hex:find("[^0-9a-f]") then error("Invalid text.") end
            pos = pos + n * 2
            return (hex:gsub("..", function(h) return string.char(tonumber(h,16)) end))
        elseif tag == "n" then
            local ending = encoded:find(";",pos,true)
            if not ending or ending - pos > 32 then error("Invalid number.") end
            local n = tonumber(encoded:sub(pos,ending-1))
            if not n or n ~= n or n == math.huge or n == -math.huge then error("Invalid number.") end
            pos = ending + 1
            return n
        elseif tag == "m" then
            local n, result = count(), {}
            if n > MAX_NODES then error("Too many values.") end
            for _ = 1,n do
                local k = decode(depth+1)
                if (type(k) ~= "string" and type(k) ~= "number") or result[k] ~= nil then error("Invalid key.") end
                result[k] = decode(depth+1)
            end
            return result
        end
        error("Unknown type.")
    end
    local ok, result = pcall(decode, 0)
    if ok and pos == #encoded + 1 then return result end
end
local function digest(text)
    if A.Sync and A.Sync.Digest then
        local hash=A.Sync.Digest(text)
        if hash then return hash end
    end
    -- Deterministic fallback for isolated feature tests. The live transport
    -- always loads Sync's SHA-256 before any feature is initialized.
    local a,b,c = 5381, 7919, 104729
    for i=1,#text do local v=text:byte(i) a=(a*33+v)%4294967296 b=(b*131+v)%4294967296 c=(c*65599+v)%4294967296 end
    return string.format("%08x%08x%08x",a,b,c)
end
function S.Hash(value)
    local encoded = S.Encode(value)
    return encoded and digest(encoded)
end
function S.Register(name, spec)
    assert(domainOK(name) and type(spec) == "table" and type(spec.Validate) == "function", "Invalid shared domain")
    specs[name], catalogs[name], recordCache[name] = spec, nil, nil
    generations[name], builders[name] = (generations[name] or 0) + 1, nil
end
function S.Get(name) return (specs[name] and D.Domain(name,false)) or {} end
local function valid(name,key,value)
    local spec = specs[name]
    if not spec or not keyOK(key) then return false end
    local ok,result = pcall(spec.Validate,key,value)
    return ok and result == true
end
function S.Put(name,key,value)
    resetScope()
    if not D.StorageWritable() then return nil,"Storage is read-only." end
    if not specs[name] or not keyOK(key) then return nil,"Invalid shared record." end
    -- Validators only inspect values that already fit the generic codec bounds.
    local encoded, reason = S.Encode(value)
    if not encoded then return nil,reason end
    if not valid(name,key,value) then return nil,"Invalid shared record." end
    local store = D.Domain(name,true)
    if not store then return nil,"Join a guild channel to share data." end
    -- Do not let an incoming object mutate a caller-owned or saved table.
    value = S.Decode(encoded)
    local old = store[key]
    local cache = recordCache[name] or {}
    local known = old ~= nil and cache[key] and cache[key].value == old and cache[key]
    local before = known and known.data or (old ~= nil and S.Encode(old) or nil)
    if old ~= nil and (not before or (not known and not valid(name,key,old))) then return nil,"An unsupported record is preserved." end
    local spec = specs[name]
    if old ~= nil and spec.Merge then
        local ok, merged = pcall(spec.Merge,S.Decode(before),value,key)
        if not ok or not merged or not valid(name,key,merged) then return nil,"Record was not accepted." end
        value = merged
    end
    encoded, reason = S.Encode(value)
    if not encoded then return nil,reason end
    if before == encoded then
        if not known then cache[key] = {value=old, data=encoded, hash=digest(encoded)} end
        recordCache[name] = cache
        return true
    end
    local saved = S.Decode(encoded)
    store[key] = saved
    generations[name] = (generations[name] or 0) + 1
    cache[key] = {value=saved, data=encoded, hash=digest(encoded)}
    recordCache[name] = cache
    announceAt = 0
    if spec.Changed then pcall(spec.Changed,key,store[key]) end
    if A.Changed then A.Changed(false) end
    return true
end
local function queueBuild(name)
    if builders[name] or not specs[name] then return end
    local store, keys, values = S.Get(name), {}, {}
    -- Capture immutable references, not encoded records. Writes during this
    -- build belong to the next generation and cannot restart its progress.
    for key,value in pairs(store) do
        if keyOK(key) then keys[#keys+1], values[key] = key, value end
    end
    table.sort(keys)
    local job = {name=name, generation=generations[name] or 0, store=store,
        sourceKeys=keys, values=values, position=1, keys={}, map={}, tokens={}}
    builders[name] = job
    buildQueue[#buildQueue+1] = job
end
local function inventory(name)
    local ready = catalogs[name]
    if not ready or ready.generation ~= (generations[name] or 0) then queueBuild(name) end
    return ready
end
local function finishBuild(job, hash)
    if builders[job.name] ~= job then return end
    catalogs[job.name] = {keys=job.keys, map=job.map, hash=hash, generation=job.generation}
    builders[job.name], announceAt = nil, 0
    if job.generation ~= (generations[job.name] or 0) then queueBuild(job.name) end
end
local function buildStep(job)
    if job.position <= #job.sourceKeys then
        local key = job.sourceKeys[job.position]
        job.position = job.position + 1
        local value, cached = job.values[key], recordCache[job.name] or {}
        -- Put replaces saved tables. An exact reference is the only reusable
        -- verification; never let an older generation replace a newer entry.
        local entry = cached[key]
        if not entry or entry.value ~= value then
            local encoded = S.Encode(value)
            entry = encoded and valid(job.name,key,value)
                and {value=value, data=encoded, hash=digest(encoded)} or nil
        end
        if entry then
            job.keys[#job.keys+1], job.map[key] = key, entry
            job.tokens[#job.tokens+1] = key..":"..entry.hash
            if job.store[key] == value then cached[key] = entry end
        elseif job.store[key] == value then
            cached[key] = nil
        end
        recordCache[job.name] = cached
        return
    end
    if not job.digest then
        local text = table.concat(job.tokens,"\n")
        if A.Sync and A.Sync.BeginDigest then
            job.digest = A.Sync.BeginDigest(text)
            if not job.digest then
                -- Missing crypto disables the live transport. Do not publish
                -- an incompatible fallback catalog or retain a stalled job.
                builders[job.name] = nil
                return
            end
        else
            -- Standalone feature fixtures have no production Sync module.
            -- The shipped transport always supplies the incremental SHA job.
            finishBuild(job,digest(text))
            return
        end
    end
    local done, hash = job.digest:Step(4)
    if done then finishBuild(job,hash) end
end
function S.StepInventory()
    if A.Sync and A.Sync.WorldReady and not A.Sync:WorldReady() then return next(builders) ~= nil end
    if not D.StorageWritable() or not D.Channel() then return next(builders) ~= nil end
    resetScope()
    local profile = type(debugprofilestop)=="function" and debugprofilestop or nil
    local started = profile and profile()
    local steps, maximum = 0, profile and 8 or 1
    while #buildQueue>0 and steps<maximum do
        if buildCursor>#buildQueue then buildCursor=1 end
        local job = buildQueue[buildCursor]
        if builders[job.name]~=job then
            table.remove(buildQueue,buildCursor)
        else
            buildStep(job)
            steps=steps+1
            if builders[job.name]==job then buildCursor=buildCursor+1
            else table.remove(buildQueue,buildCursor) end
            if profile and profile()-started>=3 then break end
        end
    end
    return next(builders) ~= nil
end
function S.Reset()
    catalogs,recordCache,remote,outbox,partial,delivered = {},{},{},{},{},{}
    builders,buildQueue,buildCursor = {},{},1
    pull,lastScope,announceAt = nil,scope(),0
end
local function enqueue(peer,body)
    if type(body) ~= "string" or #body > 210 or #outbox >= 240 then return false end
    for _,entry in ipairs(outbox) do if entry.peer.name==peer.name and entry.body==body then return true end end
    outbox[#outbox+1] = {peer=peer,body=body}
    return true
end
local function groupNames()
    local result = {}
    local me = D.Player()
    if me then result[me:lower()] = me end
    if not UnitName then return result end
    local raid = IsInRaid and IsInRaid()
    if not safe(raid) then return result end
    for i=1,(raid and 40 or 4) do
        local first,last = UnitName((raid and "raid" or "party")..i)
        if safe(first) and safe(last) then
            local name = D.FullName(first,last)
            if name then result[name:lower()] = name end
        end
    end
    return result
end
function S.GroupPeers()
    local names, result = groupNames(), {}
    local me = D.Player()
    if me then result[#result+1]=me end
    for _,peer in ipairs(A.Sync and A.Sync.FeaturePeers and A.Sync:FeaturePeers() or {}) do
        if names[peer.name:lower()] and (not me or not D.SameName(peer.name,me)) then result[#result+1]=names[peer.name:lower()] end
    end
    table.sort(result,function(a,b) return a:lower()<b:lower() end)
    return result
end
function S.OnControl(kind,fn)
    assert(domainOK(kind) and type(fn)=="function")
    controls[kind]=fn
end
function S.SendControl(kind,body)
    resetScope()
    if not controls[kind] or not D.StorageWritable() or not D.Channel() then return false end
    local encoded=S.Encode(body)
    if not encoded or #encoded>MAX_CONTROL_BYTES then return false end
    serial=serial+1
    local id=digest((D.Player() or "")..":"..now()..":"..serial):sub(1,12)
    local names=groupNames()
    local count=math.max(1,math.ceil(#encoded/CHUNK))
    local recipients = {}
    for _,peer in ipairs(A.Sync and A.Sync.FeaturePeers and A.Sync:FeaturePeers() or {}) do
        if names[peer.name:lower()] then recipients[#recipients+1] = peer end
    end
    -- Queue all parts for all recipients, or none. A successful return must not
    -- leave the last recipients waiting on pieces that were silently discarded.
    if #outbox + #recipients * count > 240 then return false end
    for _,peer in ipairs(recipients) do
        for part=1,count do enqueue(peer,"C/"..kind.."/"..id.."/"..part.."/"..count.."/"..encoded:sub((part-1)*CHUNK+1,part*CHUNK)) end
    end
    return true
end
local function request(body)
    pull.request, pull.deadline = body, now()+12
    enqueue(pull.peer,body)
end
local function nextKey()
    pull.data,pull.offset,pull.total,pull.hash = nil,nil,nil,nil
    pull.tries=0
    request("L/"..pull.domain.."/"..(pull.cursor or "-"))
end
function S.Receive(peer,body)
    resetScope()
    if not D.StorageWritable() or not D.Channel() or not safe(body) or type(body)~="string" or #body>210 then return end
    local op,tail=body:match("^([HLIQDC])/(.*)$")
    if op=="H" then
        local name,hash=tail:match("^([a-z0-9_]+)/([0-9a-f]+)$")
        if not specs[name] or #hash~=24 then return end
        remote[peer.name]=remote[peer.name] or {}
        remote[peer.name][name]={hash=hash,peer=peer}
    elseif op=="L" then
        local name,cursor=tail:match("^([a-z0-9_]+)/([^/]+)$")
        if not specs[name] or (cursor~="-" and not keyOK(cursor)) then return end
        local book=inventory(name)
        if not book then return end
        for _,key in ipairs(book.keys) do
            if cursor=="-" or key>cursor then enqueue(peer,"I/"..name.."/"..key.."/"..book.map[key].hash) return end
        end
        enqueue(peer,"I/"..name.."/-/")
    elseif op=="I" then
        local name,key,hash=tail:match("^([a-z0-9_]+)/([^/]+)/([0-9a-f]*)$")
        if not pull or pull.peer.name~=peer.name or pull.domain~=name or pull.data then return end
        if key=="-" then
            local r=remote[peer.name] and remote[peer.name][name]
            if r then r.done=pull.target r.retry=now()+60 end
            pull=nil
        elseif keyOK(key) and #hash==24 and (not pull.cursor or key>pull.cursor) then
            local book=inventory(name)
            if not book then return end
            pull.cursor=key
            local mine=book.map[key]
            if mine and mine.hash==hash then nextKey() else
                pull.hash,pull.offset,pull.data,pull.tries=hash,0,"",0
                request("Q/"..name.."/"..key.."/"..hash.."/0")
            end
        end
    elseif op=="Q" then
        local name,key,hash,offset=tail:match("^([a-z0-9_]+)/([^/]+)/([0-9a-f]+)/(%d+)$")
        if not specs[name] or not keyOK(key) or #offset>6 then return end
        offset=tonumber(offset)
        local book=inventory(name)
        local entry=book and book.map[key]
        if entry and entry.hash==hash and offset>=0 and offset<#entry.data then
            enqueue(peer,"D/"..hash.."/"..offset.."/"..#entry.data.."/"..entry.data:sub(offset+1,offset+CHUNK))
        end
    elseif op=="D" then
        local hash,offset,total,data=tail:match("^([0-9a-f]+)/(%d+)/(%d+)/(.*)$")
        if not pull or not hash or pull.peer.name~=peer.name or pull.hash~=hash or not pull.data or #offset>6 or #total>6 then return end
        offset,total=tonumber(offset),tonumber(total)
        if total<1 or total>MAX_BYTES or offset~=pull.offset or #data<1 or #data>CHUNK or offset+#data>total
            or (pull.total and pull.total~=total) then return end
        pull.total,pull.data,pull.offset,pull.tries=total,pull.data..data,offset+#data,0
        if pull.offset==total then
            if digest(pull.data)==hash then
                local value=S.Decode(pull.data)
                if value then S.Put(pull.domain,pull.cursor,value) end
            end
            nextKey()
        else request("Q/"..pull.domain.."/"..pull.cursor.."/"..hash.."/"..pull.offset) end
    elseif op=="C" then
        local kind,id,index,total,data=tail:match("^([a-z0-9_]+)/([0-9a-f]+)/(%d+)/(%d+)/(.*)$")
        if not kind or not controls[kind] or #id~=12 or not groupNames()[peer.name:lower()]
            or #index>2 or #total>2 or #data<1 or #data>CHUNK then return end
        index,total=tonumber(index),tonumber(total)
        if total<1 or total>55 or index<1 or index>total or (index<total and #data~=CHUNK)
            or (index==total and (total-1)*CHUNK+#data>MAX_CONTROL_BYTES) then return end
        local key=peer.name..":"..id
        if delivered[key] then return end
        local stage=partial[key]
        if not stage then
            local remembered = 0
            for _ in pairs(delivered) do remembered = remembered + 1 end
            local n=0 for _ in pairs(partial) do n=n+1 end
            if n>=8 or remembered+n>=MAX_DELIVERED then return end
            stage={kind=kind,total=total,parts={},count=0,at=now()}
            partial[key]=stage
        end
        if stage.kind~=kind or stage.total~=total then return end
        if not stage.parts[index] then stage.parts[index]=data stage.count=stage.count+1 end
        if stage.count==total then
            local value=S.Decode(table.concat(stage.parts))
            partial[key],delivered[key]=nil,now()
            if value ~= nil then pcall(controls[kind],peer.name,value) end
        end
    end
end
-- Called by Sync only after its ledger queue is empty: one shared budget.
function S.Tick()
    resetScope()
    if not D.StorageWritable() or not D.Channel() then return end
    local clock=now()
    for key,entry in pairs(partial) do if clock-entry.at>30 then partial[key]=nil end end
    for key,at in pairs(delivered) do if clock-at>60 then delivered[key]=nil end end
    local peers=A.Sync and A.Sync.FeaturePeers and A.Sync:FeaturePeers() or {}
    local live={} for _,peer in ipairs(peers) do live[peer.name]=peer end
    if pull and not live[pull.peer.name] then pull=nil end
    for name in pairs(remote) do if not live[name] then remote[name]=nil end end
    if pull and clock>=pull.deadline then
        if pull.tries>=3 then
            local r=remote[pull.peer.name] and remote[pull.peer.name][pull.domain]
            if r then r.retry=clock+30 end
            pull=nil
        else pull.tries=pull.tries+1 request(pull.request) end
    end
    if clock>=announceAt then
        for _,peer in ipairs(peers) do
            for name in pairs(specs) do
                local book=inventory(name)
                if book then enqueue(peer,"H/"..name.."/"..book.hash) end
            end
        end
        announceAt=clock+30
    end
    if not pull then
        for _,domains in pairs(remote) do
            for name,r in pairs(domains) do
                local book=inventory(name)
                if book and (not r.retry or clock>=r.retry) and r.hash~=book.hash and (r.done~=r.hash or clock>=(r.retry or 0)) then
                    pull={peer=r.peer,domain=name,target=r.hash}
                    nextKey()
                    break
                end
            end
            if pull then break end
        end
    end
    while #outbox>0 do
        local entry=table.remove(outbox,1)
        if live[entry.peer.name] then
            if not A.Sync:SendFeature(live[entry.peer.name],entry.body) then table.insert(outbox,1,entry) end
            return
        end
    end
end

if type(CreateFrame)=="function" then
    local worker=CreateFrame("Frame")
    worker:SetScript("OnUpdate",function()
        if next(builders) then S.StepInventory() end
    end)
else
    -- Pure Lua fixtures advance the same bounded worker through their ticks.
    local tick=S.Tick
    function S.Tick() S.StepInventory() return tick() end
end
