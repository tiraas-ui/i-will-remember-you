local _, A = ...
local Catalog = {}
A.EncounterCatalog = Catalog

-- Small explicit clear checklists, independently resolved against this
-- client's journal. These are encounter requirements, not loot tables.
-- English names are a verification guard, not a localized identity guess:
-- unsupported layouts/locales stay unconfirmed instead of completing early.
local singleEncounterMaps = {[249]=true}
local checklists = {
    [389] = { required={"Oggleflint","Taragaman the Hungerer","Jergosh the Invoker","Bazzalan"}, optional={} },
    [36] = { required={"Rhahk'Zor","Sneed","Gilnid","Mr. Smite","Captain Greenskin","Cookie","Edwin VanCleef"},
        optional={"Miner Johnson"} },
    [34] = { required={"Targorr the Dread","Kam Deepfury","Hamhock","Dextren Ward","Bazil Thredd"},
        optional={"Bruegal Ironknuckle"} },
}
local function normalized(name) return (name:gsub("’","'"):lower():gsub("^%s+",""):gsub("%s+$","")) end
local function readable(v) if not (issecretvalue and issecretvalue(v)) then return v end end
local journalCache={}
local function journalForMap(map)
    if journalCache[map] then return journalCache[map] end
    local lookup = C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap or EJ_GetInstanceForMap
    if lookup then
        local ok,id=pcall(lookup,map)
        id=readable(id)
        if ok and type(id)=="number" then journalCache[map]=id return id end
    end
    if not EJ_GetInstanceByIndex then return end
    local previousTier=EJ_GetCurrentTier and readable(EJ_GetCurrentTier())
    local tiers=EJ_GetNumTiers and readable(EJ_GetNumTiers())
    local canSelect=type(previousTier)=="number" and type(tiers)=="number" and tiers>=1 and tiers<=30 and EJ_SelectTier
    local match,conflict
    for tier=1,canSelect and tiers or 1 do
        if canSelect then pcall(EJ_SelectTier,tier) end
        for index=1,128 do
            local ok,id=pcall(EJ_GetInstanceByIndex,index,singleEncounterMaps[map]==true)
            id=readable(id)
            if not ok or type(id)~="number" then break end
            local row={pcall(EJ_GetEncounterInfoByIndex,1,id)}
            if row[1] and readable(row[7])==id and readable(row[9])==map then
                if match and match~=id then conflict=true else match=id end
            end
        end
    end
    if canSelect then pcall(EJ_SelectTier,previousTier) end
    if not conflict then journalCache[map]=match return match end
end
function Catalog.Required(map, difficulty)
    local checklist=checklists[map]
    if (not singleEncounterMaps[map] and not checklist) or not EJ_GetEncounterInfoByIndex then return end
    if checklist and difficulty~=0 and difficulty~=1 then return end
    local locale=GetLocale and readable(GetLocale())
    if checklist and locale and locale~="enUS" and locale~="enGB" then return end
    if EncounterJournal and EncounterJournal.IsShown and EncounterJournal:IsShown() then return end
    local journal=journalForMap(map)
    if type(journal)~="number" then return end
    local previousDifficulty = EJ_GetDifficulty and readable(EJ_GetDifficulty())
    if previousDifficulty and EJ_SetDifficulty then pcall(EJ_SetDifficulty,difficulty) end
    local required, optional, found, result, ended = {}, {}, {}, {}, false
    for _,name in ipairs(checklist and checklist.required or {}) do required[normalized(name)]=true end
    for _,name in ipairs(checklist and checklist.optional or {}) do optional[normalized(name)]=true end
    local good, count=true,0
    for index=1,100 do
        local row={pcall(EJ_GetEncounterInfoByIndex,index,journal)}
        if not row[1] then good=false break end
        local name,owner,encounter,instance=readable(row[2]),readable(row[7]),readable(row[8]),readable(row[9])
        if not name then ended=true break end
        if type(name)~="string" or owner~=journal or type(encounter)~="number" or encounter<=0
            or encounter~=math.floor(encounter) or instance~=map then good=false break end
        count=count+1
        if singleEncounterMaps[map] then result[tostring(encounter)]=name
        else
            local key=normalized(name)
            if required[key] and not found[key] then found[key]=true result[tostring(encounter)]=name
            elseif not optional[key] then good=false break end
        end
    end
    if previousDifficulty and EJ_SetDifficulty then pcall(EJ_SetDifficulty,previousDifficulty) end
    if not good or not ended or count==0 or (singleEncounterMaps[map] and count~=1) then return end
    for name in pairs(required) do if not found[name] then return end end
    return result
end
