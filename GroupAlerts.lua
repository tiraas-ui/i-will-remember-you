local _, A = ...
local D, Alerts = A.Data, {}
A.GroupAlerts = Alerts

local HOME = LE_PARTY_CATEGORY_HOME or 1
local INSTANCE = LE_PARTY_CATEGORY_INSTANCE or 2
local worker = CreateFrame("Frame")
local popup, visibleTeam, visibleScope, visibleNames
local due, worldReady, settleAt, soloSince, sawGroupThisWorld
local lastCategory, ownerKey
local checkedGUIDs, oldGUIDs
-- Collect real party events even when the character identity is still loading.
local pending = {}
local departed = {}
local scan

local function read(value)
    if not (issecretvalue and issecretvalue(value)) then return value end
end

local function count(fn)
    if not fn then return end
    local n = read(fn())
    if type(n) == "number" and n >= 0 then return n end
end

local function groupSize()
    local legacyRaid = count(GetNumRaidMembers)
    local raid = IsInRaid and read(IsInRaid())
    raid = raid or (legacyRaid and legacyRaid > 0) or false
    local total = count(GetNumGroupMembers)
    if raid then total = total or legacyRaid
    elseif total == nil then
        local party = count(GetNumSubgroupMembers) or count(GetNumPartyMembers)
        if party then total = party > 0 and party + 1 or 0 end
    end
    local grouped = IsInGroup and read(IsInGroup())
    if raid or (total and total > 1) then grouped = true
    elseif grouped == nil and total ~= nil then grouped = total > 0 end
    return grouped, raid
end

local function knownName(first, second)
    first = read(first)
    if not first or (issecretvalue and issecretvalue(second)) then return end
    if (not second or second == "") and (first == UNKNOWNOBJECT or first == UNKNOWN) then return end
    return D.FullName(first, second)
end

local function memberAt(raid, i)
    local unit = (raid and "raid" or "party") .. i
    local player = UnitIsPlayer and read(UnitIsPlayer(unit))
    if player then
        local name = knownName(UnitName(unit))
        if name then return name end
    elseif UnitExists and read(UnitExists(unit)) and player == false then
        return
    end
    if raid and GetRaidRosterInfo then return knownName((GetRaidRosterInfo(i))) end
end

local function character(records)
    if ownerKey then return ownerKey end
    local guid = UnitGUID and read(UnitGUID("player"))
    local alias = D.CharacterKey()
    if type(guid) == "string" and guid ~= "" then
        -- Retain an existing name-keyed branch from a client with no UnitGUID.
        ownerKey = (alias and records and records[alias] and not records[guid]) and alias or guid
    elseif alias and (not UnitGUID or not records or not next(records) or records[alias] ~= nil) then
        ownerKey = alias
    end
    return ownerKey
end

local function scopeNow()
    if not D.StorageWritable() then return end
    local code = D.Channel()
    local guild = code and (D.GuildWireKey() or D.GuildKey())
    return guild and (guild .. "\030" .. code) or nil
end

local function state(create)
    if not D.StorageWritable() then return end
    local db = IWillRememberYouDB
    if db.groupAlerts ~= nil and type(db.groupAlerts) ~= "table" then return end
    local key = character(db.groupAlerts)
    if not key then return nil, true end
    if db.groupAlerts == nil and create then db.groupAlerts = {} end
    if type(db.groupAlerts) ~= "table" then return end
    local e = db.groupAlerts[key]
    if e == nil and create then
        e = {scope = "", seen = {}}
        db.groupAlerts[key] = e
    end
    if type(e) ~= "table" or type(e.scope) ~= "string" or type(e.seen) ~= "table" then return end
    for name, guid in pairs(e.seen) do
        if type(name) ~= "string" or (guid ~= true and type(guid) ~= "string") then return end
    end
    if e.partySessions ~= nil and type(e.partySessions) ~= "table" then return end
    if e.adoptPartyWarning ~= nil and type(e.adoptPartyWarning) ~= "boolean" then return end
    if e.warnedPartyGUIDs ~= nil and type(e.warnedPartyGUIDs) ~= "table" then return end
    for _, cat in ipairs({HOME, INSTANCE}) do
        local t = e.partySessions and e.partySessions[cat]
        if t ~= nil and (type(t) ~= "table" or type(t.shown) ~= "boolean"
            or (t.guid ~= nil and type(t.guid) ~= "string")) then return end
    end
    local ids = e.warnedPartyGUIDs
    if ids ~= checkedGUIDs then
        -- Current entries use GUID -> true. Accept older dense lists without
        -- rewriting them, even when both representations share one table.
        local legacy, count = {}, 0
        for k, v in pairs(ids or {}) do
            if type(k) == "number" and k >= 1 and k <= #ids and k == math.floor(k) and type(v) == "string" then
                legacy[v], count = true, count + 1
            elseif type(k) ~= "string" or v ~= true then return end
        end
        if ids and count ~= #ids then return end
        checkedGUIDs, oldGUIDs = ids, legacy
    end
    -- Earlier releases recorded individual people, with no party identity.
    -- Adopt that evidence once, in the first current team we can identify.
    if not e.partySessions then
        e.partySessions = {}
        if next(e.seen) then e.adoptPartyWarning = true end
    end
    return e
end

local function warnedBefore(e, guid)
    return guid ~= nil and ((e.warnedPartyGUIDs and e.warnedPartyGUIDs[guid] == true)
        or (oldGUIDs and oldGUIDs[guid] == true)) or false
end

local function remember(e, team)
    if not team.guid or warnedBefore(e, team.guid) then return end
    e.warnedPartyGUIDs = e.warnedPartyGUIDs or {}
    e.warnedPartyGUIDs[team.guid] = true
end

local function party(e, cat, guid)
    local t = e.partySessions[cat]
    if not t or (guid and t.guid and guid ~= t.guid) then
        t = {guid = guid, shown = e.adoptPartyWarning == true or warnedBefore(e, guid)}
        e.partySessions[cat], e.adoptPartyWarning = t, nil
    elseif guid and not t.guid then
        t.guid = guid
        t.shown = t.shown or warnedBefore(e, guid)
    end
    if t.shown then remember(e, t) end
    return t
end

-- Unit tokens use the instance group when it exists, and home otherwise.
-- Older clients can still identify the category from lifecycle events.
local function rosterCategory(e)
    local get = C_PartyInfo and C_PartyInfo.GetActiveCategories
    local categories = get and read(get())
    if type(categories) == "table" then
        local home = false
        for _, value in ipairs(categories) do
            local cat = read(value)
            if cat == INSTANCE then return INSTANCE end
            if cat == HOME then home = true end
        end
        if home then return HOME end
    end
    if IsInGroup and (LE_PARTY_CATEGORY_INSTANCE or C_PartyInfo) then
        if read(IsInGroup(INSTANCE)) then return INSTANCE end
        if read(IsInGroup(HOME)) then return HOME end
    end
    return e.partySessions[INSTANCE] and INSTANCE or HOME
end

local function hide()
    visibleTeam, visibleScope, visibleNames = nil, nil, nil
    if popup then popup:Hide() end
end

-- GROUP_FORMED/JOINED/LEFT carry (category, partyGUID) on Forever. A stale
-- leave for the previous GUID must not terminate a replacement team.
local function lifecycle(e, event, cat, guid)
    cat = cat or lastCategory or HOME
    local t = e.partySessions[cat]
    if event == "GROUP_LEFT" then
        if guid and t and t.guid and t.guid ~= guid then return end
        if t and t.shown and not t.guid and guid then
            t.guid = guid
            remember(e, t)
        end
        if t and t == visibleTeam then hide() end
        e.partySessions[cat], e.adoptPartyWarning = nil, nil
        departed[cat] = guid or (t and t.guid) or true
    else
        departed[cat] = nil
        local replacement = party(e, cat, guid)
        if t and t ~= replacement and t == visibleTeam then hide() end
    end
end

local function act(review)
    local team, scope = visibleTeam, visibleScope
    scan()
    if not team or visibleTeam ~= team or visibleScope ~= scope then return end
    local names = visibleNames
    hide()
    if review then
        if #names > 1 then A.UI.OpenPartyReports(names) else A.UI.OpenPlayer(names[1]) end
    end
end

local function show(team, scope, names, reports)
    if not popup then
        local ui = A.UI
        popup = CreateFrame("Frame", "IWryGroupAlert", UIParent)
        popup:Hide()
        popup:SetSize(306, 124)
        popup:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -28, -190)
        popup:SetFrameStrata("DIALOG")
        popup:SetClampedToScreen(true)
        local panel = ui.Panel(popup, 0, 0, 306, 124, "panel")
        local strip = panel:CreateTexture(nil, "ARTWORK")
        strip:SetTexture("Interface\\Buttons\\WHITE8X8")
        strip:SetVertexColor(0.96, 0.52, 0.46)
        strip:SetSize(3, 122)
        strip:SetPoint("LEFT", panel, "LEFT", 1, 0)
        ui.Text(panel, "Guild ledger warning", 12, "gold", 15, 10, 276)
        popup.subject = ui.Text(panel, "", 15, "ink", 15, 29, 276, 34)
        popup.detail = ui.Text(panel, "", 11, "dim", 15, 66, 276, 17)
        ui.Button(panel, "Review", 15, 89, 110, 25, function() act(true) end, "primary")
        ui.Button(panel, "Dismiss", 133, 89, 93, 25, function() act(false) end)
    end
    visibleTeam, visibleScope, visibleNames = team, scope, names
    local title = names[1]
    if #names == 2 then title = title .. " and " .. names[2]
    elseif #names > 2 then title = title .. " and " .. (#names - 1) .. " other teammates" end
    popup.subject:SetText(title)
    local text = reports == 1 and "1 open negative report" or (reports .. " open negative reports")
    if #names > 1 then text = text .. " across " .. #names .. " teammates" end
    popup.detail:SetText(text)
    if not popup:IsShown() then popup:Show() end
end

scan = function()
    if not worldReady then hide() return end
    local grouped, raid = groupSize()
    local scope = scopeNow()
    local e, waitingForCharacter = state(grouped and scope or #pending > 0)
    if not e then hide() return waitingForCharacter and 1 or nil end
    for _, ev in ipairs(pending) do lifecycle(e, ev[1], ev[2], ev[3]) end
    pending = {}
    if not grouped then
        hide()
        if grouped == false then
            for cat, ended in pairs(departed) do if ended == true then departed[cat] = nil end end
            -- A temporarily empty roster is common on reload and while
            -- zoning. Wait for an actual grouped observation in this world
            -- before treating a later solo poll as a legacy party boundary.
            if not sawGroupThisWorld then return end
            soloSince = soloSince or GetTime()
            if GetTime() >= settleAt and GetTime() - soloSince >= 1 then
                for _, cat in ipairs({HOME, INSTANCE}) do
                    local t = e.partySessions[cat]
                    if t and not t.guid then e.partySessions[cat] = nil end
                end
                e.adoptPartyWarning, lastCategory, sawGroupThisWorld = nil, nil, false
                return
            end
            return 1
        end
        return
    end
    soloSince, sawGroupThisWorld = nil, true
    local cat = rosterCategory(e)
    lastCategory = cat
    -- On a leave event the old roster can remain visible until the next
    -- roster update. Do not assign those players to a phantom new team.
    if departed[cat] then hide() return end
    local t = party(e, cat)
    if visibleTeam and (visibleTeam ~= t or visibleScope ~= scope) then hide() end
    if not scope or (t.shown and not visibleTeam) then return end
    local me = D.Player()
    if not me then hide() return 5 end
    local names, found, reports = {}, {}, 0
    for i = 1, raid and 40 or 4 do
        local name = memberAt(raid, i)
        if name and not D.SameName(name, me) then
            local key = name:lower()
            if not found[key] then
                found[key] = true
                local n = D.PlayerSummary(name).openNegative
                if n > 0 then
                    names[#names + 1] = name
                    reports = reports + n
                end
            end
        end
    end
    if #names == 0 then hide() return 5 end
    table.sort(names)
    if not t.shown then
        t.shown = true
        remember(e, t)
        -- Retain a readable projection for older releases without sharing
        -- any team identifiers, warning state or names over the guild wire.
        e.scope, e.seen = scope, {}
        for _, name in ipairs(names) do e.seen[name:lower()] = true end
    end
    show(t, scope, names, reports)
    return 5
end

local function stop()
    hide()
    due, pending = nil, {}
    worker:SetScript("OnUpdate", nil)
end

local function update(self, elapsed)
    due = due - elapsed
    if due > 0 then return end
    if not D.StorageWritable() then stop() return end
    due = scan()
    if not due then self:SetScript("OnUpdate", nil) end
end

function Alerts.Changed()
    if not D.StorageWritable() then stop() return end
    due = 0.05
    worker:SetScript("OnUpdate", update)
end

function Alerts.ScopeChanged()
    if visibleTeam and scopeNow() ~= visibleScope then hide() end
    Alerts.Changed()
end

for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "GROUP_ROSTER_UPDATE",
    "GROUP_FORMED", "GROUP_JOINED", "GROUP_LEFT", "UNIT_NAME_UPDATE", "PLAYER_REGEN_ENABLED"}) do
    worker:RegisterEvent(event)
end

worker:SetScript("OnEvent", function(_, event, arg, partyGUID)
    if not D.StorageWritable() then stop() return end
    if event == "UNIT_NAME_UPDATE" then
        local unit = read(arg)
        if type(unit) ~= "string" or not (unit == "player" or unit:match("^party%d+$") or unit:match("^raid%d+$")) then return end
    elseif event == "PLAYER_LEAVING_WORLD" then
        worldReady = false
        hide()
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        worldReady, settleAt, soloSince, sawGroupThisWorld = true, GetTime() + 2, nil, false
    elseif event == "GROUP_LEFT" or event == "GROUP_FORMED" or event == "GROUP_JOINED" then
        local cat, guid = read(arg), read(partyGUID)
        if cat ~= HOME and cat ~= INSTANCE then cat = nil end
        if type(guid) ~= "string" or guid == "" then guid = nil end
        local e = state(true)
        if e then
            for _, ev in ipairs(pending) do lifecycle(e, ev[1], ev[2], ev[3]) end
            pending = {}
            lifecycle(e, event, cat, guid)
        else
            if #pending == 16 then table.remove(pending, 1) end
            pending[#pending + 1] = {event, cat, guid}
        end
    end
    Alerts.Changed()
end)

