local _, A = ...
local D, R, L = A.Data, A.Runs, {}
A.Loot = L
local pending, lines, lineOrder, recentSources, recentReceipts = {}, {}, {}, {}, {}
local clock = function() return GetServerTime and GetServerTime() or time() end
local function read(v) if not (issecretvalue and issecretvalue(v)) then return v end end
local function integer(v,minimum,maximum)
    return type(v)=="number" and v==v and v>=minimum and v<=maximum and v==math.floor(v)
end
local EPOCH, ID = 4102444800, 2147483647
local function changed() if A.Changed then A.Changed(false) end end
local function itemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) end
local slots = {
    {"INVTYPE_HEAD", "Head"}, {"INVTYPE_NECK", "Neck"}, {"INVTYPE_SHOULDER", "Shoulder"},
    {"INVTYPE_BODY", "Shirt"}, {"INVTYPE_CHEST", "Chest"}, {"INVTYPE_ROBE", "Robe"},
    {"INVTYPE_WAIST", "Waist"}, {"INVTYPE_LEGS", "Legs"}, {"INVTYPE_FEET", "Feet"},
    {"INVTYPE_WRIST", "Wrist"}, {"INVTYPE_HAND", "Hands"}, {"INVTYPE_FINGER", "Finger"},
    {"INVTYPE_TRINKET", "Trinket"}, {"INVTYPE_CLOAK", "Back"}, {"INVTYPE_WEAPON", "One-hand"},
    {"INVTYPE_2HWEAPON", "Two-hand"}, {"INVTYPE_WEAPONMAINHAND", "Main hand"}, {"INVTYPE_WEAPONOFFHAND", "Off hand"},
    {"INVTYPE_HOLDABLE", "Held in off hand"}, {"INVTYPE_SHIELD", "Shield"}, {"INVTYPE_RANGED", "Ranged"},
    {"INVTYPE_RANGEDRIGHT", "Ranged (right)"}, {"INVTYPE_THROWN", "Thrown"}, {"INVTYPE_RELIC", "Relic"},
    {"INVTYPE_TABARD", "Tabard"}, {"INVTYPE_BAG", "Bag"}, {"INVTYPE_QUIVER", "Quiver"}, {"INVTYPE_AMMO", "Ammo"},
    {"INVTYPE_PROFESSIONTOOL", "Profession tool"}, {"INVTYPE_PROFESSIONGEAR", "Profession equipment"},
}
local slotNames = {}
for _, slot in ipairs(slots) do slotNames[slot[1]] = slot[2] end
local function slotLabel(value)
    if value == "" then return "Not equipment" end
    if not slotNames[value] then return "Unknown" end
    local localized = read(_G[value])
    return type(localized) == "string" and #localized > 0 and #localized <= 128 and localized or slotNames[value]
end
function L.SlotChoices()
    local choices = {{value="ALL",label="All slots"}, {value="EQUIPMENT",label="All equipment"},
        {value="NONE",label="Not equipment"}, {value="UNKNOWN",label="Unknown"}}
    for _, slot in ipairs(slots) do choices[#choices + 1] = {value=slot[1],label=slotLabel(slot[1])} end
    return choices
end
local function itemString(link)
    if type(link) ~= "string" or #link > 1024 then return end
    return link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)$")
end
local function itemIdentity(link)
    local payload = itemString(link)
    if not payload then return end
    -- The client may expand omitted zero/default fields. Ignore only empty
    -- versus zero padding; every nonzero suffix, bonus and level stays in its
    -- original position, so distinct item variants cannot collapse together.
    local fields = {}
    for field in (payload:sub(6) .. ":"):gmatch("(.-):") do fields[#fields + 1] = field == "" and "0" or field end
    while #fields > 1 and fields[#fields] == "0" do table.remove(fields) end
    return table.concat(fields, ":")
end
local function texture(value)
    value = read(value)
    if integer(value, 1, ID) or (type(value) == "string" and #value > 0 and #value <= 512 and not value:find("[%c|]")) then return value end
end
-- These are view caches, keyed by the complete observed link rather than a
-- base item ID. They never add fields to saved receipts or shared samples.
local viewOwner, requestOwner, observedLinks, linksByID, viewCache, requested = nil, nil, {}, {}, {}, {}
local function resetView()
    viewOwner, observedLinks, linksByID, viewCache = nil, {}, {}, {}
end
local function viewScope()
    local owner = D.CharacterKey and D.CharacterKey() or (D.Player and D.Player())
    if owner ~= viewOwner then
        viewOwner, observedLinks, linksByID, viewCache = owner, {}, {}, {}
    end
    if owner ~= requestOwner then requestOwner, requested = owner, {} end
end
local function observe(receipt)
    if type(receipt) ~= "table" then return end
    local link, id = read(receipt.link), read(receipt.itemID)
    if not integer(id, 1, ID) or itemID(link) ~= id or not itemString(link) then return end
    observedLinks[link] = id
    linksByID[id] = linksByID[id] or {}
    linksByID[id][link] = true
    return link, id
end
local function detailInfo(link)
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    if type(get) ~= "function" then return end
    local ok, name, canonical, quality, level, required, _, _, _, equipLoc, icon = pcall(get, link)
    name, canonical = read(name), read(canonical)
    -- A cached base item or another suffix/bonus variant is not evidence for
    -- this receipt. The display name/color may differ; the item payload may not.
    if not ok or type(name) ~= "string" or name == "" or itemIdentity(canonical) ~= itemIdentity(link) then return end
    quality, level, required, equipLoc = read(quality), read(level), read(required), read(equipLoc)
    local detailed = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    if type(detailed) == "function" then
        local got, actual = pcall(detailed, link)
        level = got and read(actual) or nil
    end
    return {quality=integer(quality,0,8) and quality or nil, icon=texture(icon),
        itemLevel=integer(level,0,100000) and level or nil, requiredLevel=integer(required,0,10000) and required or nil,
        equipLoc=(equipLoc == "" or (type(equipLoc) == "string" and slotNames[equipLoc])) and equipLoc or nil}
end
local function enrich(link)
    local metadata = detailInfo(link)
    local cache, updated = viewCache[link] or {}, false
    if metadata then
        for key, value in pairs(metadata) do
            if cache[key] ~= value then cache[key], updated = value, true end
        end
    end
    viewCache[link] = cache
    return cache, updated
end
local function requestDetails(id)
    local request = C_Item and C_Item.RequestLoadItemDataByID
    if type(request) ~= "function" then return end
    local previous, now = requested[id], clock()
    if previous and (previous.attempts >= 3 or now - previous.at < 30) then return end
    requested[id] = {at=now, attempts=previous and previous.attempts + 1 or 1}
    pcall(request, id)
end
function L.ItemMetadata(receipt)
    viewScope()
    local fallback = type(receipt) == "table" and read(receipt.quality)
    local result = {quality=integer(fallback,0,8) and fallback or nil, slotLabel="Unknown"}
    local link = type(receipt) == "table" and read(receipt.link)
    if type(link) ~= "string" then return result end
    if not observedLinks[link] then
        -- Public callers cannot use this helper to import an item catalog.
        -- Register only links that actually occur in personal run receipts.
        for _, run in ipairs(R.List()) do
            for _, actual in ipairs(run.loot or {}) do
                if actual.link == link then observe(actual) end
            end
        end
    end
    local id = observedLinks[link]
    if not id then return result end
    local metadata = enrich(link)
    for key, value in pairs(metadata) do result[key] = value end
    result.slotLabel = slotLabel(result.equipLoc)
    if not metadata.icon or metadata.itemLevel == nil or metadata.requiredLevel == nil or metadata.equipLoc == nil then requestDetails(id) end
    return result
end
local function refreshItemDetails(id)
    viewScope()
    if not integer(id,1,ID) or not linksByID[id] then return end
    -- A partial response can redraw an open view. Keep that redraw from
    -- immediately issuing a retry; the next eligible read must wait again.
    if requested[id] then requested[id].at = clock() end
    local updated = false
    for link in pairs(linksByID[id]) do
        local _, enriched = enrich(link)
        updated = updated or enriched
    end
    if updated then changed() end
end
local function matchesSlot(metadata, slot)
    if not slot or slot == "ALL" then return true end
    if slot == "UNKNOWN" then return metadata.equipLoc == nil end
    if slot == "NONE" then return metadata.equipLoc == "" end
    if slot == "EQUIPMENT" then return metadata.equipLoc ~= nil and metadata.equipLoc ~= "" end
    return slotNames[slot] ~= nil and metadata.equipLoc == slot
end
local function validItem(key,value,localValue)
    if type(value)~="table" or type(key)~="string" or not integer(value.id,1,ID) or tostring(value.id)~=key
        or type(value.name)~="string" or #value.name==0 or #value.name>256 or type(value.link)~="string" or #value.link>1024
        or itemID(value.link)~=value.id or not integer(value.quality,2,8) then return false end
    if not localValue then
        for k in pairs(value) do if k~="id" and k~="name" and k~="link" and k~="quality" then return false end end
    end
    return true
end
local function store(create)
    if not D.StorageWritable() then return end
    local s = D.LocalStore and D.LocalStore("loot", create)
    if not s or (s.items ~= nil and type(s.items) ~= "table") then return end
    if create and not s.items then s.items = {} end
    return s
end
local function info(link)
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    if type(get) ~= "function" or type(link) ~= "string" or #link > 1024 then return end
    local ok, name, _, quality, _, _, _, _, _, _, texture = pcall(get, link)
    name, quality = read(name), read(quality)
    local id=itemID(link)
    if ok and type(name) == "string" and #name>0 and #name<=256 and integer(quality,0,8) and integer(id,1,ID) then
        texture=read(texture)
        return {id=id, name=name, link=link, quality=quality,
            icon=(type(texture)=="string" or type(texture)=="number") and texture or nil}
    end
end
local function discover(metadata)
    if not metadata or not metadata.id or metadata.quality < 2 then return end
    local s = store(true)
    if not s then return end
    local key=tostring(metadata.id)
    if s.items[key]~=nil and not validItem(key,s.items[key],true) then return end
    s.items[key] = metadata
    return metadata
end
local function validTrial(key, value)
    if type(key)~="string" or type(value) ~= "table" or type(value.run) ~= "string" or #value.run ~= 24 or not value.run:match("^[0-9a-f]+$")
        or key:sub(1,24) ~= value.run or (value.kind ~= "run" and value.kind ~= "encounter" and value.kind ~= "npc")
        or type(value.instance) ~= "string" or #value.instance > 200 or type(value.source) ~= "string" or #value.source > 80
        or type(value.label) ~= "string" or #value.label > 200 or not integer(value.map,1,ID)
        or not integer(value.difficulty,0,ID) or not integer(value.at,1,EPOCH) or type(value.items) ~= "table"
        or type(value.gaps) ~= "boolean" or type(value.complete) ~= "boolean" or not integer(value.revision,1,EPOCH) then return false end
    if value.kind=="run" then
        if value.source~="run" or key~=value.run..":run" then return false end
    else
        local sourceNumber=value.source:match("^"..value.kind..":(%d+)$")
        if not sourceNumber or not integer(tonumber(sourceNumber),1,ID) or tostring(tonumber(sourceNumber))~=sourceNumber
            or #key~=49 or key:sub(25,25)~=":" or not key:sub(26):match("^[0-9a-f]+$") then return false end
    end
    local count = 0
    for id, present in pairs(value.items) do
        count = count + 1
        if type(id) ~= "string" or not integer(tonumber(id),1,ID) or tostring(tonumber(id))~=id or present ~= true or count > 2000 then return false end
    end
    local allowed = {run=true,kind=true,instance=true,source=true,label=true,map=true,difficulty=true,at=true,items=true,gaps=true,complete=true,revision=true}
    for k in pairs(value) do if not allowed[k] then return false end end
    return true
end
local function mergeTrial(old, new)
    if not old then return new end
    if old.run ~= new.run or old.kind ~= new.kind or old.map ~= new.map or old.difficulty ~= new.difficulty or old.source ~= new.source then return end
    local merged = {}
    for k,v in pairs(old) do merged[k] = v end
    merged.items = {}
    for k in pairs(old.items) do merged.items[k] = true end
    for k in pairs(new.items) do merged.items[k] = true end
    merged.gaps = old.gaps or new.gaps
    if new.revision>old.revision then merged.complete=new.complete; merged.revision=new.revision
    elseif new.revision==old.revision then merged.complete=old.complete and new.complete end
    merged.at = math.min(old.at, new.at)
    return merged
end
if A.Shared and A.Shared.Register then
    A.Shared.Register("loot_items", {Validate=validItem, Merge=function(old,new) return old or new end, Changed=changed})
    A.Shared.Register("loot_trials", {Validate=validTrial, Merge=mergeTrial, Changed=changed})
end
local function runItemSet(r)
    local items = {}
    for _, receipt in ipairs(r.loot or {}) do if receipt.quality and receipt.quality >= 2 then items[tostring(receipt.itemID)] = true end end
    for _, source in pairs(r.sources) do for id in pairs(source.items or {}) do items[id] = true end end
    return items
end
function L.Publish(r)
    local S = A.Shared
    if not S or not r or R.Find(r.id)~=r or r.inside or not r.endedAt or not r.sharedID or r.identityConflict or not D.Channel()
        or r.scope ~= tostring(D.GuildKey() or "") .. "/" .. tostring(D.Channel() or "") then return end
    local localStore = store(false)
    r.statsRevision=math.max(clock(),(r.statsRevision or 0)+1)
    local function publishSample(key, kind, source, label, items, gaps)
        local trial = {run=r.sharedID, kind=kind, instance=r.instance, source=source, label=label, map=r.mapID,
            difficulty=r.difficultyID, at=r.startedAt, items=items, gaps=gaps == true,
            complete=(r.autoComplete or r.manualComplete)==true, revision=r.statsRevision}
        if not validTrial(key, trial) then r.sharingGap = true return end
        local ok=S.Put("loot_trials", key, trial)
        if ok then r.published=true end
        for id in pairs(items) do
            local m = localStore and localStore.items and localStore.items[id]
            if validItem(id,m,true) then S.Put("loot_items", id, {id=m.id,name=m.name,link=m.link,quality=m.quality}) end
        end
    end
    publishSample(r.sharedID .. ":run", "run", "run", r.instance, runItemSet(r), r.gaps or r.lootGap)
    for _, source in pairs(r.sources) do
        if source.killed then
            publishSample(r.sharedID .. ":" .. S.Hash(source.key), source.kind, source.sourceID, source.name,
                source.items or {}, r.gaps or r.lootGap)
        end
    end
end
local dirty = {}
function L.RunChanged(r) if r then dirty[r.id] = r end end
local function findSource(r, id, recipient)
    local matches, selected = 0
    for _, evidence in ipairs(recentSources) do
        if evidence.run == r.id and evidence.item == id and clock() - evidence.at <= 15
            and evidence.recipient and D.SameName(recipient, evidence.recipient) then
            if selected ~= evidence.source then matches = matches + 1; selected = evidence.source end
        end
    end
    if matches == 1 then return selected end
end
local function commit(entry, metadata)
    local r = R.Find(entry.run)
    if not r or not D.StorageWritable() then return end
    if metadata.quality < 2 then return end
    discover(metadata)
    if entry.kind == "source" then
        local source = r.sources[entry.source]
        if source then source.items[tostring(metadata.id)] = true end
    else
        r.loot = r.loot or {}
        r.lootSerial = (r.lootSerial or 0) + 1
        local receipt = {id=r.lootSerial, at=entry.at, itemID=metadata.id, link=metadata.link, name=metadata.name,
            quality=metadata.quality, recipient=entry.recipient, quantity=entry.quantity,
            source=entry.source or findSource(r, metadata.id, entry.recipient)}
        r.loot[#r.loot + 1] = receipt
        recentReceipts[#recentReceipts + 1] = {run=r.id, receipt=receipt}
        if receipt.source and r.sources[receipt.source] then r.sources[receipt.source].items[tostring(metadata.id)] = true end
    end
    dirty[r.id] = r; changed()
end
local function queue(entry)
    entry.itemID = itemID(entry.link)
    if not entry.itemID then return end
    local metadata = info(entry.link)
    if metadata then commit(entry, metadata) return end
    entry.expires = clock() + 30
    pending[#pending + 1] = entry
    if #pending > 500 then
        local lost = table.remove(pending, 1)
        local r = R.Find(lost.run); if r then r.lootGap = true; dirty[r.id]=r end
    end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, entry.itemID) end
end
function L.ResolvePending(id)
    if not D.StorageWritable() then return end
    for i = #pending, 1, -1 do
        local entry = pending[i]
        if not id or entry.itemID == id then
            local metadata = info(entry.link)
            if metadata then commit(entry, metadata); table.remove(pending, i)
            elseif clock() > entry.expires then
                local r = R.Find(entry.run)
                if r then
                    r.unresolvedLoot = r.unresolvedLoot or {}
                    r.unresolvedLoot[#r.unresolvedLoot + 1] = entry
                    r.lootGap = true; dirty[r.id] = r
                end
                table.remove(pending, i)
            end
        end
    end
end
function L.SavePending()
    if not D.StorageWritable() then return end
    for i=#pending,1,-1 do
        local entry=pending[i]
        local r=R.Find(entry.run)
        if r then
            r.unresolvedLoot=r.unresolvedLoot or {}
            r.unresolvedLoot[#r.unresolvedLoot+1]=entry
            r.lootGap=true
        end
        table.remove(pending,i)
    end
end
function L.RetryRun(r)
    if not r or not D.StorageWritable() then return end
    for i = #(r.unresolvedLoot or {}), 1, -1 do
        local entry = r.unresolvedLoot[i]
        local metadata = info(entry.link)
        if metadata then commit(entry, metadata); table.remove(r.unresolvedLoot, i) end
    end
end
local function rememberLine(id)
    id = read(id)
    if not integer(id,1,EPOCH) then return false end
    if lines[id] then return true end
    lines[id] = true; lineOrder[#lineOrder + 1] = id
    if #lineOrder > 2000 then lines[table.remove(lineOrder, 1)] = nil end
    return false
end
-- Match only the client's actual receipt templates, including positional
-- placeholders used by non-English clients. Roll announcements are separate.
local function matchTemplate(template, message)
    if type(template) ~= "string" then return end
    local p, positions, index, cursor = {"^"}, {}, 1, 1
    while cursor <= #template do
        local character = template:sub(cursor,cursor)
        if character == "%" then
            local pos, kind = template:sub(cursor):match("^%%(%d+)%$([sd])")
            local size
            if pos then size = #pos + 3 else kind = template:sub(cursor):match("^%%([sd])"); size = 2 end
            if kind then
                positions[#positions + 1] = tonumber(pos) or index; index = index + 1
                p[#p + 1] = kind == "d" and "(%d+)" or "(.-)"; cursor = cursor + size
            elseif template:sub(cursor + 1,cursor + 1) == "%" then p[#p + 1] = "%%"; cursor = cursor + 2
            else p[#p + 1] = "%%"; cursor = cursor + 1 end
        else
            p[#p + 1] = character:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"); cursor = cursor + 1
        end
    end
    p[#p + 1] = "$"
    local values = {message:match(table.concat(p))}
    if #values == 0 then return end
    local result = {}
    for i, value in ipairs(values) do result[positions[i]] = value end
    return result
end
function L.ParseReceipt(message)
    message = read(message)
    if type(message) ~= "string" then return end
    local templates = {{"LOOT_ITEM_SELF_MULTIPLE",true,true},{"LOOT_ITEM_SELF",true,false},
        {"LOOT_ITEM_MULTIPLE",false,true},{"LOOT_ITEM",false,false}}
    for _, entry in ipairs(templates) do
        local values = matchTemplate(_G[entry[1]], message)
        if values then
            local recipient = entry[2] and D.Player() or values[1]
            local link = values[entry[2] and 1 or 2]
            local quantity = entry[3] and tonumber(values[entry[2] and 2 or 3]) or 1
            if recipient and itemID(link) and quantity and quantity >= 1 and quantity <= 100000 then
                return recipient, link, math.floor(quantity)
            end
            return
        end
    end
end
function L.Receive(message, lineID)
    if not D.StorageWritable() then return end
    local r = R.Current()
    if not r or not r.inside then return end
    local recipient, link, quantity = L.ParseReceipt(message)
    if not recipient then return end
    local present, canonical = R.HasMember(r, recipient)
    if not present or rememberLine(lineID) then return end
    queue({kind="receipt", run=r.id, at=clock(), recipient=canonical, link=link, quantity=quantity})
end
function L.SourceSighting(r, source, link, recipient)
    if not r or not source or not itemID(link) then return end
    local id, at = itemID(link), clock()
    recentSources[#recentSources + 1] = {run=r.id, source=source.key, item=id, recipient=recipient, at=at}
    queue({kind="source",run=r.id,source=source.key,link=link,at=at})
    for _, entry in ipairs(recentReceipts) do
        local receipt = entry.receipt
        if entry.run == r.id and receipt.itemID == id and math.abs(at - receipt.at) <= 15
            and (not recipient or D.SameName(recipient, receipt.recipient)) then
            receipt.source = findSource(r, id, receipt.recipient)
        end
    end
end
function L.ReadWindow()
    local r = R.Current()
    if not r or not r.inside or not GetNumLootItems or not GetLootSlotLink or not GetLootSourceInfo then return end
    local ok, total = pcall(GetNumLootItems)
    total = read(total)
    if not ok or type(total) ~= "number" or total > 200 then return end
    for slot = 1, total do
        local got, link = pcall(GetLootSlotLink, slot)
        link = read(link)
        if got and type(link) == "string" then
            local sources = {pcall(GetLootSourceInfo, slot)}
            if sources[1] then
                for i = 2, #sources, 2 do
                    local npc, guid = R.ParseCreature(sources[i])
                    if npc then
                        -- A loot window does not prove a kill (pickpocketing,
                        -- skinning and incomplete group windows also exist).
                        local source = R.Source(r, "npc:" .. guid, "npc:" .. npc, "Creature " .. npc, "npc", false)
                        L.SourceSighting(r, source, link)
                    else r.lootGap = true end
                end
            else r.lootGap = true end
        end
    end
end
function L.EncounterLoot(encounter, link, recipient)
    local r = R.Current()
    encounter, link, recipient = read(encounter), read(link), read(recipient)
    if not r or not r.inside or type(encounter) ~= "number" or type(link) ~= "string" then return end
    local source = r.sources["enc:" .. encounter]
    if not source then source=R.Source(r,"enc:"..encounter,"encounter:"..encounter,"Encounter "..encounter,"encounter",false) end
    L.SourceSighting(r, source, link, type(recipient) == "string" and recipient or nil)
end
function L.Receipts(query, runID, minimumQuality, since, slot)
    viewScope()
    local result = {}
    query = tostring(query or ""):lower()
    for _, r in ipairs(R.List()) do
        if not runID or r.id == runID then
            L.RetryRun(r)
            for _, receipt in ipairs(r.loot or {}) do
                if receipt.quality >= (minimumQuality or 2) and (not since or receipt.at >= since)
                    and (query == "" or receipt.name:lower():find(query,1,true) or receipt.recipient:lower():find(query,1,true)
                    or r.instance:lower():find(query,1,true) or tostring(receipt.itemID) == query
                    or (date and date("%Y-%m-%d %d %b %Y",receipt.at):lower():find(query,1,true))) then
                    observe(receipt)
                    local metadata = L.ItemMetadata(receipt)
                    if matchesSlot(metadata, slot) then result[#result + 1] = {run=r,receipt=receipt,metadata=metadata} end
                end
            end
        end
    end
    table.sort(result,function(a,b) return a.receipt.at > b.receipt.at or (a.receipt.at == b.receipt.at and a.receipt.id > b.receipt.id) end)
    return result
end
local function trials(shared)
    if shared then
        local supported={}
        for key,trial in pairs(A.Shared and A.Shared.Get("loot_trials") or {}) do
            if validTrial(key,trial) then supported[key]=trial end
        end
        return supported
    end
    local out = {}
    for _, r in ipairs(R.List()) do
        if r.endedAt and not r.inside then
        out[#out + 1] = {run=r.id, kind="run", instance=r.instance, source="run", label=r.instance, map=r.mapID,
            difficulty=r.difficultyID, at=r.startedAt, items=runItemSet(r), gaps=r.gaps or r.lootGap,complete=(r.autoComplete or r.manualComplete)==true}
        for _, source in pairs(r.sources) do if source.killed then
            out[#out + 1] = {run=r.id,kind=source.kind,instance=r.instance,source=source.sourceID,label=source.name,
                map=r.mapID,difficulty=r.difficultyID,at=source.at,items=source.items,gaps=r.gaps or r.lootGap,complete=(r.autoComplete or r.manualComplete)==true}
        end end
        end
    end
    return out
end
function L.Items(query, shared, mode, options)
    local s = store(false)
    local metadata = shared and A.Shared and A.Shared.Get("loot_items") or (s and s.items or {})
    local samples, groups = trials(shared), {}
    options=options or {}
    query = tostring(query or ""):lower()
    mode = mode or "run"
    for _,trial in pairs(samples) do
        if ((mode=="run" and trial.kind=="run") or (mode=="source" and trial.kind~="run"))
            and (not options.since or trial.at>=options.since)
            and (not options.outcome or options.outcome=="All runs" or (options.outcome=="Completed" and trial.complete)
                or (options.outcome=="Unconfirmed" and not trial.complete)) then
            local key=trial.map..":"..trial.difficulty..":"..trial.source
            local group=groups[key]
            if not group then group={source=trial.label,kind=trial.kind,instance=trial.instance,mapID=trial.map,
                difficultyID=trial.difficulty,total=0,gaps=0,items={}}; groups[key]=group end
            group.total=group.total+1
            if trial.gaps then group.gaps=group.gaps+1 end
            for id in pairs(trial.items or {}) do group.items[id]=(group.items[id] or 0)+1 end
        end
    end
    local out = {}
    for _,group in pairs(groups) do
        for id,seen in pairs(group.items) do
            local m=metadata[id]
            if validItem(id,m,not shared) and m.quality>=(options.minimumQuality or 2) and (query=="" or m.name:lower():find(query,1,true)
                or group.source:lower():find(query,1,true) or group.instance:lower():find(query,1,true) or tostring(m.id)==query) then
                out[#out+1]={item=m,source=group.source,kind=group.kind,instance=group.instance,mapID=group.mapID,
                    difficultyID=group.difficultyID,total=group.total,seen=seen,gaps=group.gaps,percent=100*seen/group.total}
            end
        end
    end
    table.sort(out,function(a,b) return a.item.name < b.item.name or (a.item.name == b.item.name and a.source < b.source) end)
    return out
end
function L.DeleteRun(id)
    for i=#pending,1,-1 do if pending[i].run == id then table.remove(pending,i) end end
    dirty[id] = nil
    -- Deleted history must no longer authorize cache queries or late refreshes.
    -- Remaining receipts can register themselves when the view next opens.
    resetView()
end
function L.ScopeChanged()
    recentSources, recentReceipts = {}, {}
    resetView()
end
function L.Flush()
    L.ResolvePending()
    for id, r in pairs(dirty) do L.Publish(r); dirty[id] = nil end
    local at = clock()
    for i=#recentSources,1,-1 do if at-recentSources[i].at > 15 then table.remove(recentSources,i) end end
    for i=#recentReceipts,1,-1 do if at-recentReceipts[i].receipt.at > 15 then table.remove(recentReceipts,i) end end
end
function L.Event(event,...)
    if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
        local id = read((...))
        if integer(id,1,ID) then L.ResolvePending(id); refreshItemDetails(id) end
        return
    end
    if not D.StorageWritable() then return end
    if event == "CHAT_MSG_LOOT" then L.Receive(select(1,...),select(11,...))
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then L.ReadWindow()
    elseif event == "ENCOUNTER_LOOT_RECEIVED" then L.EncounterLoot(select(1,...),select(3,...),select(5,...))
    elseif event == "PLAYER_LOGOUT" then L.SavePending() end
end
local frame, elapsed = CreateFrame("Frame"), 0
for _, event in ipairs({"CHAT_MSG_LOOT","LOOT_READY","LOOT_OPENED","ENCOUNTER_LOOT_RECEIVED","GET_ITEM_INFO_RECEIVED","ITEM_DATA_LOAD_RESULT","PLAYER_LOGOUT"}) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent",function(_,event,...) L.Event(event,...) end)
frame:SetScript("OnUpdate",function(_,dt) elapsed=elapsed+dt; if elapsed>=5 then elapsed=0; L.Flush() end end)
