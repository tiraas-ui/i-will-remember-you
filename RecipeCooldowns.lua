local _, A = ...
local M, C = A.RecipeMasks, {}
A.RecipeCooldowns = C

local function readable(value) return not (issecretvalue and issecretvalue(value)) end
local function integer(value, lo, hi)
    return readable(value) and type(value)=="number" and value>=lo and value<=hi and value==math.floor(value)
end
local function call(fn, ...)
    if type(fn)~="function" then return false end
    return pcall(fn,...)
end
local function bit(bytes, position)
    return math.floor(bytes:byte(math.floor((position-1)/8)+1)/2^((position-1)%8))%2==1
end

-- Same catalog positions as the learned-recipe mask. Here true means off
-- cooldown when sampled, false means on cooldown, and unobserved means unknown.
-- This is a snapshot: no expiry times or timer-based promotion to ready.
function C.Validate(snapshot, learned)
    if not readable(snapshot) or type(snapshot)~="table" or getmetatable(snapshot)~=nil then return false end
    for key in pairs(snapshot) do
        if not readable(key) or (key~="version" and key~="at" and key~="mask") then return false end
    end
    if not readable(snapshot.version) or snapshot.version~=1 or not integer(snapshot.at,1,4102444800)
        or not M.ValidateMask(snapshot.mask) or not M.ValidateMask(learned)
        or snapshot.mask.catalogHash~=learned.catalogHash or snapshot.mask.count~=learned.count then return false end
    for position=1,learned.count do
        if not snapshot.mask.observed or bit(snapshot.mask.observed,position) then
            if bit(learned.missing,position) or (learned.observed and not bit(learned.observed,position)) then return false end
        end
    end
    return true
end

function C.Begin()
    return {at=(GetServerTime and GetServerTime()) or time(),states={}}
end
local function legacyIndices()
    local ok,count=call(GetNumTradeSkills)
    if not ok or not integer(count,0,M.MAX_RECIPES) or type(GetTradeSkillRecipeLink)~="function" then return {} end
    local indices={}
    for index=1,count do
        local good,link=call(GetTradeSkillRecipeLink,index)
        if good and readable(link) and type(link)=="string" and #link<=1024 then
            local id=tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
            if integer(id,1,2147483647) then indices[id]=index end
        end
    end
    return indices
end
local function observed(ok, seconds, charges, maximum)
    if not ok or not readable(seconds) or not readable(charges) or not readable(maximum) then return end
    if seconds~=nil and (type(seconds)~="number" or seconds<0 or seconds>315360000 or seconds~=seconds) then return end
    if charges~=nil and not integer(charges,0,100000) then return end
    if maximum~=nil and (not integer(maximum,0,100000) or (charges and charges>maximum)) then return end
    if charges and charges>0 then return true end
    return seconds==nil or seconds==0
end
function C.Capture(snapshot, recipeID, learned)
    if not snapshot or learned~=true or not integer(recipeID,1,2147483647) then return end
    local fn=C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
    local state
    if type(fn)=="function" then
        -- Blizzard's IsRecipeOnCooldown treats nil as ready and remaining
        -- charges as usable even while another charge is recovering.
        local ok,seconds,_,charges,maximum=call(fn,recipeID)
        state=observed(ok,seconds,charges,maximum)
    elseif type(GetTradeSkillCooldown)=="function" then
        -- The legacy API takes a visible trade-skill index, not a recipe ID.
        -- Exact recipe links avoid guessing by localized name or list position.
        if not snapshot.legacyIndices then snapshot.legacyIndices=legacyIndices() end
        local index=snapshot.legacyIndices[recipeID]
        if index then
            local ok,seconds=call(GetTradeSkillCooldown,index)
            state=observed(ok,seconds)
        end
    end
    snapshot.states[recipeID]=state
    return state
end
function C.Build(catalog, snapshot)
    if not snapshot or not integer(snapshot.at,1,4102444800) or not next(snapshot.states) then return end
    local mask=M.Build(catalog,snapshot.states)
    if mask then return {version=1,at=snapshot.at,mask=mask} end
end
function C.Decode(snapshot, catalog)
    if not snapshot then return {} end
    return M.Decode(snapshot.mask,catalog)
end
function C.State(view, recipeID)
    local snapshot=view and view.manifest and view.manifest.cooldowns
    local value=view and view.cooldownStates and view.cooldownStates[recipeID]
    return {state=value==true and "ready" or value==false and "cooldown" or "unknown",at=snapshot and snapshot.at}
end
