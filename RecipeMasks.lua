local _, A = ...
local M = {}
A.RecipeMasks = M

M.MAX_RECIPES, M.HASH_PAGE_SIZE = 16384, 512
local MAX_ID = 2147483647
local catalogKeys = { version=true, professionID=true, ids=true }
local maskKeys = { version=true, catalogHash=true, count=true, missing=true, observed=true }
local function safe(value)
    return not (issecretvalue and issecretvalue(value))
end
local function plainTable(value)
    return safe(value) and type(value) == "table" and getmetatable(value) == nil
end
local function integer(value, minimum, maximum)
    return safe(value) and type(value) == "number" and value >= minimum and value <= maximum
        and value == math.floor(value)
end
local function fields(value, allowed)
    for key in pairs(value) do
        if not safe(key) or type(key) ~= "string" or not allowed[key] then return false end
    end
    return true
end
local function idArray(ids, unique)
    if not plainTable(ids) then return nil, "Recipe IDs must be a plain array." end
    local count, highest, seen = 0, 0, {}
    for position, id in pairs(ids) do
        count = count + 1
        if count > M.MAX_RECIPES or not integer(position, 1, M.MAX_RECIPES) or not integer(id, 1, MAX_ID) then
            return nil, "Recipe catalog exceeds its bounds or contains an invalid ID."
        end
        if unique and seen[id] then return nil, "Recipe catalog contains duplicate IDs." end
        seen[id], highest = true, math.max(highest, position)
    end
    if highest ~= count then return nil, "Recipe IDs must not contain array holes." end
    return count, seen
end
local function catalogCount(catalog)
    if not plainTable(catalog) or not fields(catalog, catalogKeys) or not safe(catalog.version) or catalog.version ~= 1
        or not integer(catalog.professionID, 1, MAX_ID) then return nil, "Unsupported or invalid recipe catalog." end
    return idArray(catalog.ids, true)
end
function M.ValidateCatalog(catalog)
    local count, reason = catalogCount(catalog)
    return count ~= nil, count == nil and reason or nil
end

-- Existing positions are permanent. Sort only previously unseen IDs from this
-- batch, so an appended lower ID cannot reinterpret an earlier character mask.
function M.Extend(previousCatalog, professionID, ids)
    if not integer(professionID, 1, MAX_ID) then return nil, "Invalid profession ID." end
    if not safe(previousCatalog) then return nil, "Unsupported or invalid recipe catalog." end
    local count, seen = 0, {}
    local ordered = {}
    if previousCatalog ~= nil then
        count, seen = catalogCount(previousCatalog)
        if count == nil then return nil, seen end
        if previousCatalog.professionID ~= professionID then return nil, "Recipe catalog belongs to another profession." end
        for i=1,count do ordered[i] = previousCatalog.ids[i] end
    end
    local incoming, reason = idArray(ids, false)
    if incoming == nil then return nil, reason end
    local additions = {}
    for i=1,incoming do
        local id = ids[i]
        if not seen[id] then
            if count + #additions >= M.MAX_RECIPES then return nil, "Recipe catalog is full." end
            seen[id] = true
            additions[#additions+1] = id
        end
    end
    table.sort(additions)
    for _, id in ipairs(additions) do ordered[#ordered+1] = id end
    return { version=1, professionID=professionID, ids=ordered }
end

-- Version 1 canonical hash contract (independent of wire-page sizes/locales):
-- 1. Split ordered IDs into consecutive pages of at most 512 positions.
-- 2. Hash each plain page-ID array with Shared.Hash.
-- 3. Shared.Hash({version=1, professionID=ID, count=N, pageHashes={...}}).
-- This remains within Shared's object/node bounds even for 16,384 positions.
local function hashCatalog(catalog, count)
    if not A.Shared or type(A.Shared.Hash) ~= "function" then return nil, "Shared hashing is unavailable." end
    local hashes = {}
    for first=1,count,M.HASH_PAGE_SIZE do
        local page = {}
        for i=first,math.min(count,first+M.HASH_PAGE_SIZE-1) do page[#page+1] = catalog.ids[i] end
        local hash = A.Shared.Hash(page)
        if type(hash) ~= "string" or #hash ~= 24 or hash:find("[^0-9a-f]") then return nil, "Recipe page could not be hashed." end
        hashes[#hashes+1] = hash
    end
    local hash = A.Shared.Hash({version=1, professionID=catalog.professionID, count=count, pageHashes=hashes})
    if type(hash) ~= "string" or #hash ~= 24 or hash:find("[^0-9a-f]") then return nil, "Recipe catalog could not be hashed." end
    return hash
end
function M.Hash(catalog)
    local count, reason = catalogCount(catalog)
    if count == nil then return nil, reason end
    return hashCatalog(catalog, count)
end

local function bit(bytes, position)
    local byte = bytes:byte(math.floor((position-1)/8)+1)
    return math.floor(byte / 2^((position-1)%8)) % 2 == 1
end
local function packed(values)
    local result = {}
    for i, value in ipairs(values) do result[i] = string.char(value) end
    return table.concat(result)
end
function M.Build(catalog, statesByRecipeID)
    local count, reason = catalogCount(catalog)
    if count == nil then return nil, reason end
    if not plainTable(statesByRecipeID) then return nil, "Recipe states must be a plain table." end
    local stateCount = 0
    for id, state in pairs(statesByRecipeID) do
        stateCount = stateCount + 1
        if stateCount > M.MAX_RECIPES or not integer(id, 1, MAX_ID) or not safe(state) or type(state) ~= "boolean" then
            return nil, "Recipe states must use valid IDs and boolean observations."
        end
    end
    local hash, why = hashCatalog(catalog, count)
    if not hash then return nil, why end
    local missing, observed, complete = {}, {}, true
    for i=1,math.ceil(count/8) do missing[i], observed[i] = 0, 0 end
    for position=1,count do
        local state = statesByRecipeID[catalog.ids[position]]
        local index, weight = math.floor((position-1)/8)+1, 2^((position-1)%8)
        if state == nil then complete = false
        else
            observed[index] = observed[index] + weight
            if state == false then missing[index] = missing[index] + weight end
        end
    end
    local mask = {version=1, catalogHash=hash, count=count, missing=packed(missing)}
    if not complete then mask.observed = packed(observed) end
    return mask
end

local function validateMask(mask, catalog)
    if not plainTable(mask) or not fields(mask, maskKeys) or not safe(mask.version) or mask.version ~= 1
        or not integer(mask.count, 0, M.MAX_RECIPES) or not safe(mask.catalogHash) or type(mask.catalogHash) ~= "string"
        or #mask.catalogHash ~= 24 or mask.catalogHash:find("[^0-9a-f]") then
        return nil, "Unsupported or invalid recipe mask."
    end
    local bytes = math.ceil(mask.count/8)
    if not safe(mask.missing) or type(mask.missing) ~= "string" or #mask.missing ~= bytes then
        return nil, "Missing-recipe bytes do not match the mask length."
    end
    if not safe(mask.observed) then return nil, "Observed-recipe bytes are unreadable." end
    if mask.observed ~= nil and (type(mask.observed) ~= "string" or #mask.observed ~= bytes) then
        return nil, "Observed-recipe bytes do not match the mask length."
    end
    local used = mask.count % 8
    if used > 0 and (mask.missing:byte(bytes) >= 2^used or (mask.observed and mask.observed:byte(bytes) >= 2^used)) then
        return nil, "Recipe mask has nonzero padding bits."
    end
    if mask.observed then
        for position=1,mask.count do
            if bit(mask.missing,position) and not bit(mask.observed,position) then
                return nil, "An unobserved recipe cannot be marked missing."
            end
        end
    end
    if catalog ~= nil then
        local count, reason = catalogCount(catalog)
        if count == nil then return nil, reason end
        if mask.count > count then return nil, "Recipe mask extends beyond its catalog." end
        local hash, why = hashCatalog(catalog,count)
        if not hash then return nil, why end
        if mask.catalogHash ~= hash then return nil, "Recipe mask references another catalog." end
    end
    return true
end
function M.ValidateMask(mask, catalog)
    local ok, reason = validateMask(mask,catalog)
    return ok == true, reason
end

-- True = learned, false = explicitly missing, absent = unknown. Old masks
-- must use their exact old catalog; newly appended IDs remain absent/unknown.
function M.Decode(mask, catalog)
    if catalog == nil then return nil, "Recipe catalog is required." end
    local ok, reason = validateMask(mask,catalog)
    if not ok then return nil, reason end
    local states = {}
    for position=1,mask.count do
        if not mask.observed or bit(mask.observed,position) then states[catalog.ids[position]] = not bit(mask.missing,position) end
    end
    return states
end
function M.Prepare(mask,catalog)
    local states, reason = M.Decode(mask,catalog)
    if not states then return nil, reason end
    return function(recipeID)
        if not integer(recipeID,1,MAX_ID) then return "unknown" end
        local state = states[recipeID]
        if state == nil then return "unknown" end
        return state and "known" or "missing"
    end
end
function M.State(mask,catalog,recipeID)
    if not integer(recipeID,1,MAX_ID) then return "unknown" end
    local lookup = M.Prepare(mask,catalog)
    return lookup and lookup(recipeID) or "unknown"
end
