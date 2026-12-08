local _, A = ...
local D, UI, N = A.Data, A.UI, {}
A.WhatsNew = N

local events = CreateFrame("Frame")
local pending, retryQueued, initialized = false, false, false
local enteredWorld = false

local function versionParts(value)
    if type(value) ~= "string" then return end
    local major, minor, patch = value:match("^(%d+)%.(%d+)%.(%d+)$")
    if major then return tonumber(major), tonumber(minor), tonumber(patch) end
end

-- Keep the highest viewed version, including after an intentional downgrade.
local function alreadySeen(seen, current)
    local a, b, c = versionParts(seen)
    local x, y, z = versionParts(current)
    if not a or not x then return false end
    if a ~= x then return a > x end
    if b ~= y then return b > y end
    return c >= z
end

local function stop()
    pending = false
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    events:UnregisterEvent("PLAYER_ENTERING_WORLD")
    events:UnregisterEvent("PLAYER_LEAVING_WORLD")
    events:SetScript("OnUpdate", nil)
end

function N.Initialize()
    if initialized then return end
    initialized = true
    if not D.StorageWritable() or type(IWillRememberYouDB) ~= "table" then return end
    if alreadySeen(IWillRememberYouDB.lastSeenVersion, A.Version) then return end
    pending = true
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_LEAVING_WORLD")
end

function N.MarkViewed()
    -- Refreshes of hidden pages and read-only databases never acknowledge news.
    if not UI.IsPageShown("news") then return end
    if D.StorageWritable() and type(IWillRememberYouDB) == "table" then
        if not alreadySeen(IWillRememberYouDB.lastSeenVersion, A.Version) then
            IWillRememberYouDB.lastSeenVersion = A.Version
        end
    end
    stop()
end

function N.TryShow()
    if not pending or not enteredWorld then return end
    if not D.StorageWritable() then stop() return end
    if A.Sync and A.Sync.WorldReady and not A.Sync:WorldReady() then return end
    local combat = InCombatLockdown and InCombatLockdown()
    if (issecretvalue and issecretvalue(combat)) or combat or UI.IsOpen() then return end
    UI.ShowPage("news")
end

function N.WindowHidden()
    if not pending or retryQueued then return end
    retryQueued = true
    local function retry()
        retryQueued = false
        events:SetScript("OnUpdate", nil)
        N.TryShow()
    end
    -- Let the window finish closing before opening another page. This is a
    -- single callback, never a ticker or a retry loop during zone transitions.
    if C_Timer and C_Timer.After then C_Timer.After(0, retry)
    else events:SetScript("OnUpdate", retry) end
end

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then enteredWorld = true
    elseif event == "PLAYER_LEAVING_WORLD" then enteredWorld = false
    elseif event == "PLAYER_REGEN_ENABLED" then N.TryShow() end
end)

function UI.RefreshWhatsNew(page)
    if not page.built then
        page.built = true
        UI.Text(page, "I Will Remember You  " .. A.Version, 22, "gold", 0, 0, 646, 30)
        UI.Text(page, "Better raid planning, with a clear view of when your guild can play.",
            13, "dim", 0, 39, 646, 40)

        local availability = UI.Panel(page, 0, 91, 646, 158, "panel")
        UI.Text(availability, "Raid availability overview", 17, "ink", 18, 16, 610, 25)
        UI.Text(availability,
            "Compare all 21 weekly periods at a glance. See how many guild members are available, " ..
            "their primary raid roles, and which periods have the strongest turnout.\n\n" ..
            "Unpublished schedules stay separate from unavailable members. All times use realm time.",
            13, "dim", 18, 51, 610, 89)

        local updates = UI.Panel(page, 0, 263, 646, 116, "panel")
        UI.Text(updates, "Catch up after an update", 17, "ink", 18, 16, 610, 25)
        UI.Text(updates,
            "This page opens once per addon version, when the world is ready and you are out of combat. " ..
            "You can return any time from What's new or /iwry news.",
            13, "dim", 18, 51, 610, 49)

        UI.Text(page, "Compatible with WoW Forever 1.60.1 (build 71309).", 11, "muted", 0, 399, 646, 19)
        UI.Button(page, "Open raid availability", 0, 428, 205, 30, function() UI.ShowPage("raid") end, "primary")
        page:SetScript("OnShow", N.MarkViewed)
    end
    N.MarkViewed()
end
