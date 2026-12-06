local _, A = ...
local D, R = A.Data, {}
A.Runs = R

local active, owner, lastTick, scope
local parties, suppressUntilOutside = {}, false
local RESUME = 3600
local function read(v) if not (issecretvalue and issecretvalue(v)) then return v end end
local function integer(v, minimum, maximum)
    return type(v)=="number" and v==v and v>=minimum and v<=maximum and v==math.floor(v)
end
local EPOCH, ID = 4102444800, 2147483647
local function now() return (GetServerTime and GetServerTime()) or time() end
local function changed() if A.Changed then A.Changed(false) end end
local function store(create)
    if not D.StorageWritable() then return end
    local s = D.LocalStore and D.LocalStore("runs", create)
    if not s then return end
    if s.version ~= nil and s.version ~= 1 then return end
    if s.records ~= nil and type(s.records) ~= "table" then return end
    if s.serial ~= nil and not integer(s.serial,0,ID-1) then return end
    if create and s.records == nil then s.version, s.records, s.serial = 1, {}, 0 end
    return s
end
local function valid(r)
    if not (type(r) == "table" and type(r.id) == "string" and #r.id<=80 and type(r.instance) == "string" and #r.instance<=200
        and integer(r.startedAt,1,EPOCH) and type(r.members) == "table"
        and type(r.encounters) == "table" and type(r.sources) == "table"
        and integer(r.mapID,1,ID) and integer(r.difficultyID,0,ID)) then return false end
    for _,key in ipairs({"lastSeenAt","leftAt","endedAt","coordinatedAt"}) do
        if r[key]~=nil and not integer(r[key],1,EPOCH) then return false end
    end
    if r.seconds~=nil and not integer(r.seconds,0,EPOCH) then return false end
    if r.lootSerial~=nil and not integer(r.lootSerial,0,ID) then return false end
    if r.statsRevision~=nil and not integer(r.statsRevision,1,EPOCH) then return false end
    if r.sharedID~=nil and (type(r.sharedID)~="string" or #r.sharedID~=24 or not r.sharedID:match("^[0-9a-f]+$")) then return false end
    if r.partyGUID~=nil and (type(r.partyGUID)~="string" or #r.partyGUID>200) then return false end
    for _,key in ipairs({"inside","manualComplete","autoComplete","reset","gaps","lootGap","identityConflict","published"}) do
        if r[key]~=nil and type(r[key])~="boolean" then return false end
    end
    for _, m in pairs(r.members) do
        if type(m)~="table" or type(m.name)~="string" or #m.name>200
            or (m.level~=nil and not integer(m.level,1,999)) then return false end
    end
    for _, e in pairs(r.encounters) do
        if type(e)~="table" or not integer(e.id,1,ID) or type(e.name)~="string" or #e.name>200
            or not integer(e.at,1,EPOCH) then return false end
    end
    for _, s in pairs(r.sources) do
        if type(s)~="table" or type(s.key)~="string" or #s.key>200 or type(s.sourceID)~="string" or #s.sourceID>80
            or type(s.name)~="string" or #s.name>200 or type(s.items)~="table" or not integer(s.at,1,EPOCH)
            or (s.kind~="npc" and s.kind~="encounter") or type(s.killed)~="boolean" then return false end
        for key,value in pairs(s.items) do
            if type(key)~="string" or not integer(tonumber(key),1,ID) or tostring(tonumber(key))~=key or value~=true then return false end
        end
    end
    if r.loot~=nil then
        if type(r.loot)~="table" then return false end
        for _, l in pairs(r.loot) do
            if type(l)~="table" or not integer(l.id,1,ID) or not integer(l.at,1,EPOCH) or type(l.name)~="string" or #l.name>256
                or type(l.recipient)~="string" or #l.recipient>200 or type(l.link)~="string" or #l.link>1024
                or not integer(l.itemID,1,ID) or not integer(l.quality,2,8) or not integer(l.quantity,1,100000) then return false end
        end
    end
    if r.unresolvedLoot~=nil then
        if type(r.unresolvedLoot)~="table" then return false end
        for _,entry in pairs(r.unresolvedLoot) do
            if type(entry)~="table" or entry.run~=r.id or type(entry.link)~="string" or #entry.link>1024
                or not integer(entry.itemID,1,ID) or tonumber(entry.link:match("item:(%d+)"))~=entry.itemID
                or not integer(entry.at,1,EPOCH) or (entry.kind~="source" and entry.kind~="receipt") then return false end
            if entry.kind=="receipt" then
                if type(entry.recipient)~="string" or #entry.recipient>200 or not integer(entry.quantity,1,100000) then return false end
            elseif type(entry.source)~="string" or #entry.source>200 then return false end
        end
    end
    return true
end
local function category()
    if IsInGroup and read(IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2)) then return LE_PARTY_CATEGORY_INSTANCE or 2 end
    return LE_PARTY_CATEGORY_HOME or 1
end
local function identity()
    if not IsInInstance or not GetInstanceInfo then return end
    local inside, kind = IsInInstance()
    inside, kind = read(inside), read(kind)
    if not inside or (kind ~= "party" and kind ~= "raid") then return end
    local name, _, difficulty, _, _, _, _, map = GetInstanceInfo()
    name, difficulty, map = read(name), read(difficulty), read(map)
    if type(name) ~= "string" or #name>200 or not integer(map,1,ID) or not integer(difficulty,0,ID) then return end
    return name, map, difficulty, kind, parties[category()]
end
local function scopeKey()
    return tostring(D.GuildKey() or "") .. "/" .. tostring(D.Channel() or "")
end
local function pause(r, at)
    if not r or not r.inside then return end
    if lastTick then r.seconds = (r.seconds or 0) + math.max(0, math.min(20, at - lastTick)) end
    r.inside, r.leftAt, lastTick = false, at, nil
end
local function finish(r, at)
    pause(r, at)
    if r then r.endedAt = at end
end
local function notifyLoot(r) if A.Loot and A.Loot.RunChanged then A.Loot.RunChanged(r) end end
local function updateCompletion(r)
    if not r.required and A.EncounterCatalog and A.EncounterCatalog.Required then
        r.required = A.EncounterCatalog.Required(r.mapID,r.difficultyID)
    end
    if type(r.required)=="table" and next(r.required) then
        for id in pairs(r.required) do if not r.encounters[tostring(id)] then return end end
        r.autoComplete=true
    end
end
function R.Current() return active and valid(active) and active or nil end
function R.List(query)
    local s, out = store(false), {}
    query = tostring(query or ""):lower()
    for _, r in pairs(s and s.records or {}) do
        if valid(r) then
            local match = query == "" or r.instance:lower():find(query, 1, true)
                or (date and date("%Y-%m-%d %d %b %Y", r.startedAt):lower():find(query, 1, true))
            if not match then for _, m in pairs(r.members) do
                if type(m) == "table" and type(m.name) == "string" and m.name:lower():find(query, 1, true) then match = true break end
            end end
            if match then out[#out + 1] = r end
        end
    end
    table.sort(out, function(a,b) return a.startedAt > b.startedAt or (a.startedAt == b.startedAt and a.id > b.id) end)
    return out
end
function R.Find(id)
    local s = store(false)
    local r = s and s.records and s.records[id]
    return valid(r) and r or nil
end
function R.Status(r)
    if r.manualComplete then return "Completed (manual)" end
    if r.autoComplete then return "Completed (observed)" end
    return r.inside and "In progress" or "Completion unconfirmed"
end
function R.SetManual(id, value)
    if not D.StorageWritable() then return false end
    local r = R.Find(id)
    if not r then return false end
    r.manualComplete = value == true or nil
    if value and not r.inside then finish(r,r.leftAt or now()) end
    notifyLoot(r)
    changed()
    return true
end
function R.Delete(id)
    local s = store(false)
    if not s or not s.records or not valid(s.records[id]) then return false end
    if active and active.id == id then active = nil; suppressUntilOutside = true end
    s.records[id] = nil
    if s.active == id then s.active = nil end
    if A.Loot and A.Loot.DeleteRun then A.Loot.DeleteRun(id) end
    changed()
    return true
end
function R.Clear()
    local s = store(false)
    if not s then return false end
    for id, r in pairs(s.records or {}) do if valid(r) then R.Delete(id) end end
    return true
end
local function captureMembers(r, at)
    local me = D.Player()
    local function unitMap(unit)
        if not UnitPosition then return end
        local ok,_,_,_,map=pcall(UnitPosition,unit)
        map=read(map)
        if ok and type(map)=="number" then return map end
    end
    local ourMap=unitMap("player")
    local function add(unit, self)
        if not self then
            if UnitIsConnected and read(UnitIsConnected(unit)) ~= true then return end
            local memberMap=ourMap and unitMap(unit)
            if memberMap then if memberMap~=ourMap then return end
            elseif UnitIsVisible and read(UnitIsVisible(unit)) ~= true then return end
            if UnitIsPlayer and read(UnitIsPlayer(unit)) ~= true then return end
        end
        local first, second = UnitName(unit)
        first, second = read(first), read(second)
        if type(first) ~= "string" or first == UNKNOWN or first == UNKNOWNOBJECT then return end
        local name = D.FullName(first, second)
        if not name then return end
        local k = name:lower()
        local m = r.members[k] or {name = name, firstSeen = at}
        m.lastSeen = at
        local level = UnitLevel and read(UnitLevel(unit))
        if type(level) == "number" and level > 0 and level < 1000 then m.level = math.floor(level) end
        local info = A.ReportIdentity and A.ReportIdentity.FromUnit(unit)
        if info and D.SameName(info.name, name) then
            if info.classToken ~= "UNKNOWN" then m.classToken = info.classToken end
            if info.roles ~= "000" then m.roles = info.roles end
        elseif not A.ReportIdentity and UnitClass then
            local _, token = UnitClass(unit); token = read(token)
            if type(token) == "string" then m.classToken = token end
        end
        r.members[k] = m
    end
    if me then add("player", true) end
    local raid = IsInRaid and read(IsInRaid())
    for i = 1, raid and 40 or 4 do add((raid and "raid" or "party") .. i, false) end
end
function R.HasMember(r, name)
    name = D.FullName(name)
    if not r or not name then return false end
    for _, m in pairs(r.members or {}) do if type(m) == "table" and D.SameName(m.name, name) then return true, m.name end end
    return false
end
local function worldReady()
    return not (A.Sync and A.Sync.WorldReady) or A.Sync:WorldReady()
end
local function coordinate(r)
    if not worldReady() then return end
    local S = A.Shared
    if not S or not S.GroupPeers or not S.SendControl or not r.partyGUID or not D.Channel() then return end
    local peers = S.GroupPeers()
    local me = D.Player()
    if not peers or not peers[1] or not me then return end
    if D.SameName(peers[1], me) then
        if not r.sharedID and not r.identityConflict then r.sharedID = S.Hash({r.id, r.partyGUID, r.mapID, r.difficultyID, scopeKey()}) end
        if r.sharedID then
            S.SendControl("run", {op="offer", id=r.sharedID, party=r.partyGUID, map=r.mapID, difficulty=r.difficultyID, started=r.startedAt})
        end
    else
        S.SendControl("run", {op="hello", party=r.partyGUID, map=r.mapID, difficulty=r.difficultyID})
    end
end
function R.Capture()
    local s = store(true)
    if not s then return end
    local key = D.CharacterKey()
    if key ~= owner then active, owner, lastTick = nil, key, nil end
    local name, map, difficulty, kind, party = identity()
    local at = now()
    if not integer(at,1,EPOCH) then return end
    if active and not valid(active) then active=nil; lastTick=nil end
    if not name then
        suppressUntilOutside = false
        if active then pause(active, at); notifyLoot(active); changed() end
        local previous = s.active and s.records[s.active]
        if valid(previous) and not previous.endedAt and previous.leftAt
            and (previous.autoComplete or previous.manualComplete or at-previous.leftAt>RESUME) then
            finish(previous,previous.leftAt); notifyLoot(previous)
        end
        active = nil
        return
    end
    if suppressUntilOutside then return end
    if not active then
        local previous = s.active and s.records[s.active]
        if valid(previous) and not previous.endedAt and not previous.reset
            and previous.mapID == map and previous.difficultyID == difficulty
            and (not party or not previous.partyGUID or party == previous.partyGUID)
            and (not previous.leftAt or at - previous.leftAt <= RESUME) then
            active = previous
            if not previous.inside then previous.gaps = true end
        else
            if valid(previous) then finish(previous, previous.leftAt or at); notifyLoot(previous) end
            s.serial = (type(s.serial) == "number" and s.serial or 0) + 1
            local id = tostring(at) .. ":" .. s.serial
            active = {id=id, instance=name, mapID=map, difficultyID=difficulty, kind=kind, startedAt=at,
                members={}, encounters={}, sources={}, seconds=0, partyGUID=party, gaps=false, scope=scopeKey()}
            s.records[id], s.active = active, id
            if A.EncounterCatalog and A.EncounterCatalog.Required then active.required = A.EncounterCatalog.Required(map, difficulty) end
        end
        lastTick = at
    elseif active.mapID ~= map or active.difficultyID ~= difficulty or (party and active.partyGUID and party ~= active.partyGUID) then
        finish(active, at); notifyLoot(active); active = nil; s.active = nil
        return R.Capture()
    end
    if lastTick then active.seconds = (active.seconds or 0) + math.max(0, math.min(20, at - lastTick)) end
    lastTick, active.lastSeenAt, active.inside = at, at, true
    active.partyGUID = active.partyGUID or party
    captureMembers(active, at)
    updateCompletion(active)
    if worldReady() and (not active.coordinatedAt or at - active.coordinatedAt >= 30) then
        active.coordinatedAt = at; coordinate(active)
    end
    notifyLoot(active)
    return active
end
function R.NewRun()
    if not D.StorageWritable() then return end
    local s = store(false)
    local previous=active or (s and s.active and s.records[s.active])
    if valid(previous) then finish(previous, now()); notifyLoot(previous) end
    active = nil
    if s then s.active = nil end
    suppressUntilOutside = false
    R.Capture(); changed()
end
function R.Source(r, key, sourceID, name, kind, killed)
    if not r or not D.StorageWritable() then return end
    local source = r.sources[key]
    if not source then
        source = {key=key, sourceID=sourceID, name=name or sourceID, kind=kind, at=now(), killed=killed == true, items={}}
        r.sources[key] = source
    elseif killed then source.killed = true; if name then source.name=name end end
    return source
end
function R.RecordEncounter(id, name, success)
    if read(success) ~= 1 and read(success) ~= true then return end
    id, name = read(id), read(name)
    if not integer(id,1,ID) or type(name) ~= "string" or #name>200 then return end
    local r = R.Capture()
    if not r or r.encounters[tostring(id)] then return end
    r.encounters[tostring(id)] = {id=id, name=name, at=now()}
    R.Source(r, "enc:" .. id, "encounter:" .. id, name, "encounter", true)
    updateCompletion(r)
    notifyLoot(r); changed()
end
function R.ParseCreature(guid)
    guid = read(guid)
    if type(guid) ~= "string" then return end
    local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return end
    id=tonumber(id)
    if integer(id,1,ID) and #guid<=196 then return id, guid end
end
function R.RecordDeath(guid)
    local id, readableGUID = R.ParseCreature(guid)
    local r = R.Current()
    if not id or not r or not r.inside then return end
    local label = "Creature " .. id
    if UnitNameFromGUID then local n = read(UnitNameFromGUID(readableGUID)); if type(n) == "string" then label = n end end
    R.Source(r, "npc:" .. readableGUID, "npc:" .. id, label, "npc", true)
    notifyLoot(r)
end
function R.ScopeChanged()
    scope = scopeKey()
    if active and active.scope ~= scope then active.sharedID = nil; active.identityConflict = true end
end
local function resetMessage(message)
    message = read(message)
    if type(message) ~= "string" or type(INSTANCE_RESET_SUCCESS) ~= "string" then return end
    local p = INSTANCE_RESET_SUCCESS:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)")
    local name = message:match("^" .. p .. "$")
    if not name then return end
    local s = store(false)
    for _, r in pairs(s and s.records or {}) do
        if valid(r) and r.instance == name and not r.inside then r.reset, r.endedAt = true, r.leftAt or now(); notifyLoot(r) end
    end
end
function R.Event(event, a,b,c,d,e)
    if not D.StorageWritable() then return end
    if event == "ENCOUNTER_END" then R.RecordEncounter(a,b,e)
    elseif event == "UNIT_DIED" then R.RecordDeath(a)
    elseif event == "CHAT_MSG_SYSTEM" then resetMessage(a)
    elseif event == "GROUP_FORMED" or event == "GROUP_JOINED" then
        local cat, guid = read(a), read(b)
        if type(cat) == "number" and type(guid) == "string" then parties[cat] = guid end
        R.Capture()
    elseif event == "GROUP_LEFT" then
        local cat, guid = read(a), read(b)
        local s=store(false)
        local previous=active or (s and s.active and s.records[s.active])
        local savedGUID=valid(previous) and previous.partyGUID
        if type(cat) == "number" and (not guid or guid == parties[cat] or (parties[cat]==nil and guid==savedGUID)) then
            parties[cat] = nil
            if valid(previous) and (not guid or previous.partyGUID == guid) then finish(previous, now()); notifyLoot(previous); active = nil end
        end
    elseif event == "PLAYER_LOGOUT" or event == "PLAYER_LEAVING_WORLD" then
        if active then pause(active, now()) end
    else R.Capture() end
end
if A.Shared and A.Shared.OnControl then A.Shared.OnControl("run", function(peer, body)
    local r, S = R.Current(), A.Shared
    if not r or type(body) ~= "table" or not r.partyGUID or body.party ~= r.partyGUID
        or body.map ~= r.mapID or body.difficulty ~= r.difficultyID or r.scope ~= scopeKey() then return end
    local peers = S.GroupPeers()
    if body.op == "hello" then
        -- A hello asks the elected coordinator for its offer. Other members
        -- must not answer with another hello or two followers echo forever.
        if peers[1] and D.SameName(peers[1], D.Player()) then coordinate(r) end
        return
    end
    if body.op ~= "offer" or not peers[1] or not D.SameName(peer, peers[1])
        or type(body.id) ~= "string" or not body.id:match("^%x+$") or #body.id ~= 24
        or not integer(body.started,1,EPOCH) or body.started>now()+10 then return end
    -- IDs are proposals until a closed run is published. A later-discovered
    -- lower-name coordinator supersedes our initial solo proposal safely.
    -- The shared party GUID and exact instance/difficulty identify this live
    -- group; a late join is retained explicitly as a partial observation.
    if r.sharedID and r.sharedID ~= body.id and r.published then r.identityConflict = true; r.sharedID = nil; return end
    if not r.identityConflict then
        if math.abs(body.started-r.startedAt)>60 then r.gaps=true; r.joinedLate=true end
        r.sharedID = body.id; r.coordinator=peer; notifyLoot(r)
    end
end) end
local frame, elapsed = CreateFrame("Frame"), 0
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "ZONE_CHANGED_NEW_AREA",
    "GROUP_ROSTER_UPDATE", "GROUP_FORMED", "GROUP_JOINED", "GROUP_LEFT", "ENCOUNTER_END", "UNIT_DIED", "CHAT_MSG_SYSTEM"}) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...) R.Event(event, ...) end)
frame:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed >= 12 then elapsed = 0; if R.Capture() then changed() end end
end)
