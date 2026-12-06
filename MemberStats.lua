local _, A = ...
local D, S, M = A.Data, A.Shared, {}
A.MemberStats = M

-- Definitions keep the window independent of the first statistic's collector.
M.Definitions = {
    { id = "summons", label = "Summons", givenLabel = "Has summoned", receivedLabel = "Been summoned" },
}
local LIMIT, DOMAIN = 2147483647, "summonstats"
local pending, hooked, lastScope
local function readable(v) return not (issecretvalue and issecretvalue(v)) end
local function clock() return GetTime and GetTime() or 0 end
local function timestamp() return (GetServerTime and GetServerTime()) or time() end
local function integer(n, low, high)
    return readable(n) and type(n) == "number" and n >= low and n <= high and n == math.floor(n)
end
local function originOK(value)
    return readable(value) and type(value) == "string" and #value == 24 and value:match("^[0-9a-f]+$") ~= nil
end
local function scope()
    return (D.GuildKey() or "") .. "/" .. (D.Channel() or "")
end
function M.Key(origin, caster, recipient)
    return S.Hash({ origin, caster:lower(), recipient:lower() })
end
function M.ValidRecord(key, value)
    if type(value) ~= "table" or value.version ~= 1 or not originOK(value.origin) then return false end
    local caster, recipient = D.FullName(value.caster), D.FullName(value.recipient)
    if not caster or not recipient or caster ~= value.caster or recipient ~= value.recipient
        or D.SameName(caster, recipient) or not integer(value.count, 1, LIMIT)
        or not integer(value.startedAt, 1, 4294967295) or not integer(value.updatedAt, value.startedAt, 4294967295) then return false end
    local allowed = {version=true, origin=true, caster=true, recipient=true, count=true, startedAt=true, updatedAt=true}
    for field in pairs(value) do if not allowed[field] then return false end end
    return key == M.Key(value.origin, caster, recipient)
end
S.Register(DOMAIN, {
    Validate = M.ValidRecord,
    Merge = function(old, incoming)
        -- A recipient installation owns a grow-only counter for each warlock.
        -- Receiving the same snapshot again never adds another summon.
        if old.origin ~= incoming.origin or not D.SameName(old.caster, incoming.caster)
            or not D.SameName(old.recipient, incoming.recipient) then return nil end
        old.count = math.max(old.count, incoming.count)
        old.startedAt = math.min(old.startedAt, incoming.startedAt)
        old.updatedAt = math.max(old.updatedAt, incoming.updatedAt)
        -- Case-only differences must converge to the same serialized record.
        old.caster = old.caster < incoming.caster and old.caster or incoming.caster
        old.recipient = old.recipient < incoming.recipient and old.recipient or incoming.recipient
        return old
    end,
})

local function sourceID()
    local store = D.LocalStore("memberStats", true)
    if not store then return nil end
    if next(store) == nil then
        local random = {}
        for i = 1, 8 do random[i] = math.random(0, 65535) end
        store.version, store.origin = 1, S.Hash({D.CharacterKey(), timestamp(), clock(), random})
    end
    if store.version == 1 and originOK(store.origin) then return store.origin end
end
local function currentMember(raw)
    if not D.GuildKey() or not D.Channel() then return nil end
    local name = D.FullName(raw)
    if not name then return nil end
    for _, row in ipairs(A.Availability.Roster()) do
        if D.SameName(name, row.name) then return row end
    end
end
function M.ScopeChanged()
    pending, lastScope = nil, scope()
end
local function checkScope()
    if lastScope ~= scope() then M.ScopeChanged() end
end
local function api(name)
    local fn = C_SummonInfo and C_SummonInfo[name] or _G[name]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn)
    if ok and readable(value) then return value end
end
function M.CaptureOffer()
    checkScope()
    if not D.StorageWritable() or not D.Channel() then pending = nil return end
    local reasonAPI = C_SummonInfo and C_SummonInfo.GetSummonReason or _G.GetSummonReason
    if type(reasonAPI) == "function" then
        local spellReason = Enum and Enum.SummonReason and Enum.SummonReason.Spell or LE_SUMMON_REASON_SPELL or 0
        if api("GetSummonReason") ~= spellReason then pending = nil return end
    end
    local caster, recipient = currentMember(api("GetSummonConfirmSummoner")), currentMember(D.Player())
    local left = api("GetSummonConfirmTimeLeft")
    if not caster or caster.classToken ~= "WARLOCK" or not recipient or D.SameName(caster.name, recipient.name)
        or type(left) ~= "number" or left ~= left or left <= 0 or left > 600 then pending = nil return end
    local expires = clock() + left
    -- CONFIRM_SUMMON and IncomingSummon Pending can describe the same offer.
    -- Keep its consumed flag even if either notification is delivered again.
    if pending and pending.scope == lastScope and D.SameName(pending.caster, caster.name)
        and D.SameName(pending.recipient, recipient.name) and math.abs(pending.expires - expires) <= 1 then return end
    pending = { caster = caster.name, recipient = recipient.name, expires = expires, scope = lastScope }
end
function M.AcceptOffer()
    checkScope()
    local offer = pending
    if not offer or offer.consumed or clock() >= offer.expires or not D.StorageWritable() then return end
    -- Consume before saving: the posthook and Accepted status can both fire.
    offer.consumed = true
    local caster, recipient = currentMember(offer.caster), currentMember(D.Player())
    if not caster or caster.classToken ~= "WARLOCK" or not recipient or not D.SameName(recipient.name, offer.recipient) then return end
    local origin = sourceID()
    if not origin then return end
    local key = M.Key(origin, caster.name, recipient.name)
    local old = S.Get(DOMAIN)[key]
    if old ~= nil and not M.ValidRecord(key, old) then return end
    if old and old.count >= LIMIT then return end
    local at = timestamp()
    if not integer(at, 1, 4294967295) then return end
    S.Put(DOMAIN, key, {
        version = 1, origin = origin, caster = caster.name, recipient = recipient.name,
        count = (old and old.count or 0) + 1,
        startedAt = old and math.min(old.startedAt, at) or at,
        updatedAt = old and math.max(old.updatedAt, at) or at,
    })
end

function M.Rows()
    if not D.GuildKey() then return {}, "Join a guild to see its members." end
    if not D.Channel() then return {}, "Join your guild channel to record and share stats." end
    local rows, byName = {}, {}
    for _, member in ipairs(A.Availability.Roster()) do
        local row = {name=member.name, classToken=member.classToken, online=member.online, summoned=0, beenSummoned=0}
        rows[#rows + 1], byName[row.name:lower()] = row, row
    end
    for key, record in pairs(S.Get(DOMAIN)) do
        if M.ValidRecord(key, record) then
            local caster, recipient = byName[record.caster:lower()], byName[record.recipient:lower()]
            if caster then caster.summoned = caster.summoned + record.count end
            if recipient then recipient.beenSummoned = recipient.beenSummoned + record.count end
        end
    end
    return rows, #rows == 0 and "Waiting for the guild roster." or nil
end
function M.Status()
    local writable, reason = D.StorageWritable()
    if not writable then return "Read-only. " .. (reason or "Saved data is unavailable.") end
    local source = D.LocalStore("memberStats", false)
    if source and next(source) ~= nil and (source.version ~= 1 or not originOK(source.origin)) then
        return "Recording paused: saved stats use an unsupported format."
    end
    return "Accepted summons from guild warlocks, recorded by recipients running this version in your guild channel. Starts after installation; zero means none recorded. Acceptance does not confirm arrival."
end

local function installHook()
    if hooked or type(hooksecurefunc) ~= "function" then return end
    local ok
    if C_SummonInfo and type(C_SummonInfo.ConfirmSummon) == "function" then
        ok = pcall(hooksecurefunc, C_SummonInfo, "ConfirmSummon", M.AcceptOffer)
    elseif type(ConfirmSummon) == "function" then
        ok = pcall(hooksecurefunc, "ConfirmSummon", M.AcceptOffer)
    end
    hooked = ok or nil
end
local function isSelf(unit)
    if not readable(unit) or type(unit) ~= "string" then return false end
    if unit == "player" then return true end
    if not UnitIsUnit then return false end
    local ok, same = pcall(UnitIsUnit, unit, "player")
    return ok and readable(same) and same == true
end
local frame = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "CONFIRM_SUMMON", "CANCEL_SUMMON", "INCOMING_SUMMON_CHANGED"}) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, unit)
    checkScope()
    if event == "PLAYER_LOGIN" then
        installHook()
    elseif event == "PLAYER_ENTERING_WORLD" then
        installHook()
        if not pending or clock() >= pending.expires then M.CaptureOffer() end
    elseif event == "CONFIRM_SUMMON" then
        M.CaptureOffer()
    elseif event == "CANCEL_SUMMON" then
        pending = nil
    elseif event == "INCOMING_SUMMON_CHANGED" and isSelf(unit) and C_IncomingSummon
        and type(C_IncomingSummon.IncomingSummonStatus) == "function" then
        local ok, status = pcall(C_IncomingSummon.IncomingSummonStatus, unit)
        if not ok or not readable(status) then return end
        local values = Enum and Enum.SummonStatus or {}
        if status == (values.Pending or 1) then M.CaptureOffer()
        elseif status == (values.Accepted or 2) then M.AcceptOffer()
        elseif status == (values.Declined or 3) or status == (values.None or 0) then pending = nil end
    end
end)
