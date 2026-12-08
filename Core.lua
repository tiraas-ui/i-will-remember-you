local addonName, A = ...
local D = A.Data
local events = CreateFrame("Frame")
local initialized, currentGuild, currentCode, scopeKnown
local refreshPending = false
local leavingWorld, scopePending, rosterPending, rosterGuild, requestPending, scopeElapsed
local deferScope
local title = "I Will Remember You (Forever)"
local bearTexture = "Interface\\AddOns\\IWillRememberYou\\Media\\CryingBear"
local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local version = metadata and metadata(addonName, "Version")
A.Version = type(version) == "string" and version:match("^%d+%.%d+%.%d+$") or "1.7.0"

local function worldReady()
    return not leavingWorld and (not A.Sync or not A.Sync.WorldReady or A.Sync:WorldReady())
end

function A.GenerateCode()
    local chunks = {}
    for i = 1, 4 do chunks[i] = string.format("%04X", math.random(0, 65535)) end
    return table.concat(chunks)
end

function A.FormatCode(code)
    if not code then return "" end
    return (code:gsub("(%x%x%x%x)(%x%x%x%x)(%x%x%x%x)(%x%x%x%x)", "%1-%2-%3-%4"))
end

local function refresh()
    refreshPending = false
    if not worldReady() then deferScope() return end
    if A.UI then A.UI.Refresh() end
end

-- A batch of received records needs just one redraw.
local function queueRefresh()
    if not worldReady() then deferScope() return end
    if refreshPending then return end
    refreshPending = true
    if C_Timer and C_Timer.After then C_Timer.After(0, refresh) else refresh() end
end

function A.Changed(isLocal, record)
    if isLocal and A.Sync then A.Sync:Changed(record) end
    A.GroupAlerts.Changed()
    queueRefresh()
end

function A.ChannelChanged()
    currentGuild, currentCode = D.GuildKey(), D.Channel()
    scopeKnown = true
    if A.Sync then A.Sync:Reset() end
    for _,module in ipairs({ A.Professions or {}, A.Runs or {}, A.Loot or {}, A.MemberStats or {} }) do
        if module.ScopeChanged then module.ScopeChanged() end
    end
    A.GroupAlerts.ScopeChanged()
    queueRefresh()
end

local function checkGuild()
    if not scopeKnown or D.GuildKey() ~= currentGuild or D.Channel() ~= currentCode then
        A.ChannelChanged()
    end
end

local function requestRoster()
    if type(IsInGuild) ~= "function" then return end
    local ok, member = pcall(IsInGuild)
    if not ok or (issecretvalue and issecretvalue(member)) or not member then return end
    local request = (C_GuildInfo and C_GuildInfo.GuildRoster) or GuildRoster
    if type(request) == "function" then pcall(request) end
end

local function discoverGuildChannel(rosterUpdated)
    local discovery = A.GuildChannelNote
    if not discovery then return end
    if rosterUpdated then discovery.RosterUpdated() end
    discovery.TryJoin()
end

-- Zoning can briefly hide otherwise unchanged guild/player information.
-- Keep the last settled scope and one pending check instead of resetting
-- shared inventories and profession work on both sides of that gap.
local function flushScope()
    if not scopePending or not worldReady() then return end
    local updated = rosterPending and rosterGuild ~= nil and rosterGuild == D.GuildKey()
    local request = requestPending or (rosterPending and not updated)
    scopePending, rosterPending, rosterGuild, requestPending = nil, nil, nil, nil
    events:SetScript("OnUpdate", nil)
    D.RosterChanged()
    checkGuild()
    discoverGuildChannel(updated)
    if request then requestRoster() end
    queueRefresh()
    if A.WhatsNew then A.WhatsNew.TryShow() end
end

local function pollScope(_, elapsed)
    scopeElapsed = (scopeElapsed or 0) + elapsed
    if scopeElapsed < 0.25 then return end
    scopeElapsed = 0
    flushScope()
end

deferScope = function(rosterUpdated, needsRoster)
    scopePending = true
    if rosterUpdated then
        rosterPending, rosterGuild = true, D.GuildKey()
    end
    if needsRoster then requestPending = true end
    if worldReady() then
        flushScope()
    else
        -- Repeated roster notifications share this poll; they do not restart
        -- Sync's settle deadline or create additional timers.
        events:SetScript("OnUpdate", pollScope)
    end
end

-- Restricted unit information is occasionally returned in encounters.
local function unitName(unit)
    if not unit then return end
    local isPlayer = UnitIsPlayer(unit)
    if (issecretvalue and issecretvalue(isPlayer)) or not isPlayer then return end
    local name, surname = UnitName(unit)
    if issecretvalue and (issecretvalue(name) or issecretvalue(surname)) then return end
    if not name then return end
    return D.FullName(name, surname)
end
A.UnitPlayerName = unitName

function A.ReportTarget()
    local selfTarget = UnitIsUnit and UnitIsUnit("target", "player")
    if issecretvalue and issecretvalue(selfTarget) then
        return nil, "Your target's identity is unavailable."
    end
    local name = unitName("target")
    if selfTarget or (name and D.SameName(name, D.Player())) then
        return nil, "You cannot report yourself. Select another player."
    end
    if not name then return nil, "Select another player to report, or use /iwry report to choose a recent teammate." end
    return name
end

local function annotate(tooltip, data)
    if not D.StorageWritable() then return end
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    local unit
    if tooltip.GetUnit then unit = select(2, tooltip:GetUnit()) end
    if issecretvalue and issecretvalue(unit) then return end
    if not unit and UnitTokenFromGUID and not (issecretvalue and issecretvalue(data)) and data then
        local guid = data.guid
        if not (issecretvalue and issecretvalue(guid)) and type(guid) == "string" then unit = UnitTokenFromGUID(guid) end
        if issecretvalue and issecretvalue(unit) then return end
    end
    local name = unitName(unit)
    if not name then return end
    local s = D.PlayerSummary(name)
    local total = s.openNegative + s.positive + s.reconciled
    if total == 0 then return end
    tooltip:AddLine(("Guild ledger  ·  %d %s"):format(total, total == 1 and "report" or "reports"), 0.92, 0.75, 0.45)
    if s.openNegative > 0 then tooltip:AddLine(s.openNegative .. " open negative", 1.00, 0.61, 0.52) end
    if s.positive > 0 then tooltip:AddLine(s.positive .. " positive", 0.53, 0.84, 0.68) end
    if s.reconciled > 0 then tooltip:AddLine(s.reconciled .. " reconciled", 0.72, 0.77, 0.85) end
    return true
end

local function installTooltip()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip, data) annotate(tip, data) end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
            if annotate(tip) then tip:Show() end
        end)
    end
end

local function report(name)
    local writable, reason = D.StorageWritable()
    if not writable then
        A.UI.Open()
        if reason then print("|cffe4be7c" .. title .. "|r   Read-only. " .. reason) end
        return
    end
    if name and name:lower() == "@player" then
        local other, reason = A.ReportTarget()
        if not other then print("|cffe4be7c" .. title .. "|r   " .. reason) return end
        name = other
    elseif not name or name == "" then
        name = A.ReportTarget()
    elseif D.SameName(name, D.Player()) then
        print("|cffe4be7c" .. title .. "|r   You cannot report yourself. Select another player.")
        return
    end
    A.UI.Open(name or "")
end

local function styleLauncher(b, movable, onClick)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(bearTexture)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        icon:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(title, 0.96, 0.80, 0.50)
        GameTooltip:AddLine("Left-click to open the guild ledger.", 0.85, 0.86, 0.91)
        GameTooltip:AddLine(movable and "Right-click to file a report. Drag to move." or "Right-click to file a report.", 0.68, 0.72, 0.81)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        icon:SetVertexColor(0.92, 0.92, 0.92)
        GameTooltip:Hide()
    end)
end

local function installMapLauncher()
    if not WorldMapFrame or IWryWorldMapButton then return end
    local b = CreateFrame("Button", "IWryWorldMapButton", WorldMapFrame)
    b:SetPoint("BOTTOMLEFT", WorldMapFrame, "BOTTOMLEFT", 14, 36)
    b:SetSize(28, 28)
    b:SetFrameLevel(WorldMapFrame:GetFrameLevel() + 40)
    styleLauncher(b, false, function(_, button)
        if HideUIPanel then HideUIPanel(WorldMapFrame) else WorldMapFrame:Hide() end
        if button == "RightButton" then report() else A.UI.Open() end
    end)
end

local function installLauncher()
    if not Minimap then return end
    local b = CreateFrame("Button", "IWryMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameLevel(Minimap:GetFrameLevel() + 4)
    b:RegisterForDrag("LeftButton")
    styleLauncher(b, true, function(_, button)
        if button == "RightButton" then report() else A.UI.Toggle() end
    end)
    local function position(angle)
        b:ClearAllPoints()
        b:SetPoint("CENTER", Minimap, "CENTER",
            math.cos(angle) * (Minimap:GetWidth() / 2 + 3),
            math.sin(angle) * (Minimap:GetHeight() / 2 + 3))
    end
    local settings = type(IWillRememberYouDB) == "table" and IWillRememberYouDB
    local angle = settings and settings.minimapAngle
    position((type(angle) == "number" or type(angle) == "string") and tonumber(angle) or 3.72)
    b:SetScript("OnDragStart", function(self)
        if not D.StorageWritable() then return end
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            if not D.StorageWritable() then self:SetScript("OnUpdate", nil) return end
            local x, y = GetCursorPosition()
            local cx, cy = Minimap:GetCenter()
            if not cx or not cy then return end
            local scale = Minimap:GetEffectiveScale()
            local angle = math.atan2(y / scale - cy, x / scale - cx)
            IWillRememberYouDB.minimapAngle = angle
            position(angle)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
end

SLASH_IWILLREMEMBERYOU1 = "/iwry"
SlashCmdList.IWILLREMEMBERYOU = function(line)
    local command, arg = (line or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = command:lower()
    if command == "" then
        A.UI.Toggle()
    elseif command == "report" then
        report(arg)
    elseif command == "stats" then
        A.UI.ShowPage("stats")
    elseif command == "news" then
        A.UI.ShowPage("news")
    elseif command == "version" then
        local writable, reason = D.StorageWritable()
        print("|cffe4be7c" .. title .. "|r   v" .. A.Version .. "   " .. (writable and A.Sync:Status() or ("Read-only. " .. reason)))
    elseif command == "macro" then
        local _, message = A.Macro.Ensure()
        print("|cffe4be7c" .. title .. "|r   " .. message)
    else
        print("|cffe4be7c" .. title .. "|r   /iwry   ·   /iwry stats   ·   /iwry news   ·   /iwry report [@player or full name]   ·   /iwry macro   ·   /iwry version")
    end
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_GUILD_UPDATE")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_LEVEL_UP")
for _, event in ipairs({ "CLUB_MEMBER_UPDATED", "CLUB_MEMBER_ADDED", "CLUB_MEMBER_REMOVED", "CLUB_MEMBERS_UPDATED" }) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg == addonName then
            local writable, reason = D.Init()
            initialized = true
            if A.WhatsNew then A.WhatsNew.Initialize() end
            if not writable then print("|cffe4be7c" .. title .. "|r   Read-only. " .. reason) end
        elseif initialized and WorldMapFrame then
            installMapLauncher()
            events:UnregisterEvent("ADDON_LOADED")
        end
        return
    end
    if not initialized then return end
    if event == "PLAYER_LEAVING_WORLD" then
        leavingWorld = true
        deferScope(false, true)
    elseif event == "PLAYER_LOGIN" then
        installLauncher()
        installMapLauncher()
        if IWryWorldMapButton then events:UnregisterEvent("ADDON_LOADED") end
        installTooltip()
        deferScope(false, true)
    elseif event == "PLAYER_LEVEL_UP" then
        if A.Availability.PlayerLevelChanged then A.Availability.PlayerLevelChanged(arg) end
        queueRefresh()
    elseif event == "GUILD_ROSTER_UPDATE" or event:match("^CLUB_MEMBER") then
        deferScope(event == "GUILD_ROSTER_UPDATE")
    else
        if event == "PLAYER_GUILD_UPDATE" and arg and arg ~= "player" then return end
        if event == "PLAYER_ENTERING_WORLD" then leavingWorld = false end
        deferScope(false, true)
    end
end)
