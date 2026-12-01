local _, A = ...
local UI, D = A.UI, A.Data

local days = {"Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"}
local periods = {
    {name = "Morning", hours = "06:00–12:00"},
    {name = "Afternoon", hours = "12:00–18:00"},
    {name = "Evening", hours = "18:00–06:00"},
}
local emptyWeek = string.rep("0", 21)

function UI.BuildRaidEditor(parent, onClose)
    local V = A.Availability
    local editor = UI.Panel(parent, 0, 0, 646, 458, "bg")
    editor:Hide()
    local cells = {}
    local guild, channel, player
    local baseline, draftSlots, primary, secondary, errorMessage
    local primaryPick, secondaryPick, discard, save

    UI.Text(editor, "My weekly availability", 20, "ink", 16, 13, 460)
    UI.Button(editor, "Back to roster", 478, 10, 150, 31, function()
        editor:Hide()
        onClose()
    end)
    UI.Text(editor, "Realm time. Evening runs into the following morning.", 13, "dim", 17, 49, 609)
    local grid = UI.Panel(editor, 16, 75, 613, 185, "well")
    local character = UI.Text(editor, "", 13, "gold", 17, 277, 609)
    UI.Text(editor, "Primary role", 13, "ink", 17, 305, 294)
    UI.Text(editor, "Secondary role (optional)", 13, "ink", 332, 305, 296)
    local status = UI.Text(editor, "", 13, "dim", 17, 376, 612, 31)

    local function changed()
        return draftSlots ~= (baseline and baseline.slots or emptyWeek)
            or primary ~= (baseline and baseline.primary)
            or secondary ~= (baseline and baseline.secondary)
    end

    local function loadProfile(profile)
        baseline = profile and {
            slots = profile.slots, primary = profile.primary, secondary = profile.secondary,
            id = profile.id,
        }
        draftSlots = profile and profile.slots or emptyWeek
        primary = profile and profile.primary
        secondary = profile and profile.secondary
        errorMessage = nil
    end

    local function writable()
        local allowed, reason = D.StorageWritable()
        if not allowed then return false, reason end
        if not guild or not channel then return false, "Join a guild channel to publish your availability." end
        if not player then return false, "Waiting for your character name." end
        return true
    end

    -- A click delivered just after leaving a guild must never publish the old draft elsewhere.
    local function canEdit()
        if guild ~= D.GuildKey() or channel ~= D.Channel() or player ~= D.Player() then
            editor:Refresh()
            return false
        end
        return writable()
    end

    local function update(forceReload)
        local currentGuild, currentChannel, currentPlayer = D.GuildKey(), D.Channel(), D.Player()
        local scopeChanged = guild ~= currentGuild or channel ~= currentChannel or player ~= currentPlayer
        guild, channel, player = currentGuild, currentChannel, currentPlayer
        local published = guild and channel and player and V.Mine() or nil
        if forceReload or scopeChanged or not draftSlots or not changed() then loadProfile(published) end

        local allowed, reason = writable()
        local dirty = changed()
        local availableCount = 0
        for i, cell in ipairs(cells) do
            local selected = draftSlots:sub(i, i) == "1"
            if selected then availableCount = availableCount + 1 end
            cell:SetText(selected and "Yes" or "No")
            cell:GetFontString():SetTextColor(UI.Color(selected and "green" or "muted"))
            cell.indicator:SetAlpha(selected and 1 or 0)
            cell:SetEnabled(allowed)
        end
        character:SetText(player and ("Roles for " .. player) or "Roles")
        primaryPick:SetValue(primary or "Choose a role")
        secondaryPick:SetValue(secondary or "None")
        primaryPick:SetEnabled(allowed)
        secondaryPick:SetEnabled(allowed and primary ~= nil)
        discard:SetEnabled(dirty)
        save:SetEnabled(allowed and dirty and primary ~= nil)

        local message = errorMessage or reason
        if not message then
            if dirty and published and (not baseline or published.id ~= baseline.id) then
                message = "Your published schedule changed elsewhere. Discard to reload it, or save this draft."
            elseif not primary then
                message = "Unpublished. Choose a primary role to share your availability."
            elseif dirty and availableCount == 0 then
                message = "Saving with no slots selected marks you unavailable all week."
            elseif dirty then
                message = ("Unsaved changes. Available for %d of 21 weekly slots."):format(availableCount)
            elseif availableCount == 0 then
                message = "Published. Unavailable all week."
            else
                message = ("Published. Available for %d of 21 weekly slots."):format(availableCount)
            end
        end
        status:SetText(message)
        status:SetTextColor(UI.Color((errorMessage or not allowed) and "error" or "dim"))
    end

    for p, period in ipairs(periods) do
        local y = 39 + (p - 1) * 47
        UI.Text(grid, period.name, 14, "ink", 12, y, 123)
        UI.Text(grid, period.hours, 12, "muted", 12, y + 18, 123)
    end
    for d, day in ipairs(days) do
        local x = 141 + (d - 1) * 66
        local dayLabel = UI.Text(grid, day:sub(1, 3), 12, "dim", x, 10, 60)
        dayLabel:SetJustifyH("CENTER")
        for p, period in ipairs(periods) do
            local index = (d - 1) * 3 + p
            local cell = UI.Button(grid, "No", x, 36 + (p - 1) * 47, 60, 38, function()
                if not canEdit() then return end
                local nextValue = draftSlots:sub(index, index) == "1" and "0" or "1"
                draftSlots = draftSlots:sub(1, index - 1) .. nextValue .. draftSlots:sub(index + 1)
                errorMessage = nil
                update()
            end)
            cell.slotIndex = index
            local mark = cell:CreateTexture(nil, "ARTWORK")
            mark:SetTexture("Interface\\Buttons\\WHITE8X8")
            mark:SetPoint("BOTTOMLEFT", cell, "BOTTOMLEFT", 1, 1)
            mark:SetSize(58, 2)
            mark:SetVertexColor(UI.Color("green"))
            cell.indicator = mark
            cell:HookScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(day .. " " .. period.name:lower())
                GameTooltip:AddLine(period.hours .. " realm time", 0.8, 0.84, 0.9)
                GameTooltip:Show()
            end)
            cell:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            cells[index] = cell
        end
    end

    primaryPick = UI.Pick(editor, 17, 326, 293, 33, function() return V.Roles end, function(role)
        if not canEdit() then return end
        primary = role
        if secondary == primary then secondary = nil end
        errorMessage = nil
        update()
    end)
    secondaryPick = UI.Pick(editor, 332, 326, 296, 33, function()
        local roles = {"None"}
        for _, role in ipairs(V.Roles) do if role ~= primary then roles[#roles + 1] = role end end
        return roles
    end, function(role)
        if not canEdit() or not primary or role == primary then return end
        secondary = nil
        if role ~= "None" then secondary = role end
        errorMessage = nil
        update()
    end)
    discard = UI.Button(editor, "Discard changes", 17, 410, 154, 32, function() update(true) end)
    save = UI.Button(editor, "Save availability", 463, 410, 165, 32, function()
        if not canEdit() or not primary or not changed() then return end
        local ok, err = V.Publish(draftSlots, primary, secondary)
        if not ok then
            errorMessage = err
            update()
            return
        end
        update(true)
        editor:Hide()
        onClose()
        UI.SetStatus("Raid availability saved.")
    end, "primary")

    function editor:Refresh() update() end
    function editor:Open()
        update()
        self:Show()
    end
    return editor
end
