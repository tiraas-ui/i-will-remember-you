local _, A = ...
local UI, V = A.UI, A.Availability

local days = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local periods = { "Morning", "Afternoon", "Evening" }
local times = { "06:00–12:00", "12:00–18:00", "18:00–06:00" }

local function texture(parent, x, y, width, height, color)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    t:SetSize(width, height)
    t:SetVertexColor(UI.Color(color))
    return t
end

local function periodName(index)
    return days[math.floor((index - 1) / 3) + 1] .. " " .. periods[(index - 1) % 3 + 1]:lower()
end

local function showPeriod(self)
    local slot = self.result
    if not slot then return end
    local period = (self.availabilitySlot - 1) % 3 + 1
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(periodName(self.availabilitySlot), .97, .92, .80)
    GameTooltip:AddLine(times[period] .. " realm time", .81, .83, .87)
    if period == 3 then GameTooltip:AddLine("Ends the following morning.", .64, .69, .75) end
    GameTooltip:AddLine(("Available: %d of %d published schedules (%.1f%%)"):format(
        slot.available, self.published, self.published > 0 and slot.available * 100 / self.published or 0), .83, .85, .90)
    GameTooltip:AddLine(("Primary roles: %d Tank · %d Healer · %d Damage"):format(
        slot.primary.Tank, slot.primary.Healer, slot.primary.Damage), .83, .85, .90)
    GameTooltip:AddLine("Unavailable: " .. slot.unavailable, .83, .85, .90)
    GameTooltip:AddLine("Unpublished: " .. slot.unpublished .. " (availability unknown)", .64, .69, .75)
    GameTooltip:AddLine("Secondary roles are not counted twice.", .64, .69, .75)
    GameTooltip:Show()
end

function UI.BuildAvailabilityOverview(page)
    local view = CreateFrame("Frame", nil, page)
    view:SetAllPoints(page)
    UI.Text(view, "Availability overview", 19, "ink", 0, 0, 646)
    local summary = UI.Text(view, "", 11, "dim", 0, 29, 646, 24)
    UI.Text(view, "Available characters · percentage of published schedules · realm time", 11, "muted", 0, 57, 646)

    local grid = UI.Panel(view, 0, 80, 646, 269, "panel")
    UI.Text(grid, "Weekly period", 11, "gold", 10, 11, 100)
    local cells = {}
    for day = 1, 7 do
        local heading = UI.Text(grid, days[day]:sub(1, 3), 12, "gold", 112 + (day - 1) * 75, 11, 72)
        heading:SetJustifyH("CENTER")
    end
    for period = 1, 3 do
        local y = 35 + (period - 1) * 76
        UI.Text(grid, periods[period], 12, "ink", 10, y + 14, 100)
        UI.Text(grid, times[period], 10, "muted", 10, y + 34, 100)
        for day = 1, 7 do
            local index = (day - 1) * 3 + period
            local cell = UI.Panel(grid, 112 + (day - 1) * 75, y, 72, 68, "well")
            cell.availabilitySlot = index
            cell.peak = texture(cell, 1, 1, 70, 2, "gold")
            cell.count = UI.Text(cell, "—", 20, "ink", 2, 8, 68, 24)
            cell.count:SetJustifyH("CENTER")
            cell.percent = UI.Text(cell, "—", 10, "muted", 2, 33, 68)
            cell.percent:SetJustifyH("CENTER")
            texture(cell, 10, 54, 52, 6, "line")
            cell.bar = texture(cell, 10, 54, 1, 6, "green")
            cell:EnableMouse(true)
            cell:SetScript("OnEnter", showPeriod)
            cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
            cells[index] = cell
        end
    end
    local peakPanel = UI.Panel(view, 0, 360, 646, 57, "panel")
    local peak = UI.Text(peakPanel, "", 12, "gold", 12, 10, 622, 39)
    UI.Text(view, "Full loaded roster, including offline characters.\nHover a period for roles and unpublished counts.", 10, "muted", 0, 427, 330, 30)

    function view:Refresh(roster, reason)
        local distribution = V.Distribution(roster)
        summary:SetText(reason or (("%d published schedules · %d unpublished · %d loaded characters"):format(
            distribution.published, distribution.unpublished, distribution.total)))
        for index, cell in ipairs(cells) do
            local slot = distribution.slots[index]
            cell.result, cell.published = slot, distribution.published
            local fraction = distribution.published > 0 and slot.available / distribution.published or 0
            cell.count:SetText(distribution.published > 0 and tostring(slot.available) or "—")
            cell.percent:SetText(distribution.published > 0 and ("%.0f%%"):format(fraction * 100) or "No schedules")
            if slot.available > 0 then
                cell.bar:SetWidth(math.max(1, 52 * fraction))
                cell.bar:Show()
            else cell.bar:Hide() end
            if distribution.peak > 0 and slot.available == distribution.peak then cell.peak:Show()
            else cell.peak:Hide() end
        end
        if reason then peak:SetText(reason)
        elseif distribution.total == 0 then peak:SetText("No guild characters loaded yet.")
        elseif distribution.published == 0 then peak:SetText("No published schedules yet. Share availability to find a raid time.")
        elseif distribution.peak == 0 then peak:SetText("No available periods in the published schedules.")
        else
            local count = #distribution.bestSlots
            if count == 1 then
                peak:SetText(("Busiest: %s — %d available\n%.0f%% of %d published schedules"):format(
                    periodName(distribution.bestSlots[1]), distribution.peak,
                    distribution.peak * 100 / distribution.published, distribution.published))
            elseif count == 21 then
                peak:SetText(("All 21 periods tie — %d available in each\nGold marks the busiest periods. Hover for primary roles."):format(distribution.peak))
            else
                peak:SetText(("%d periods tie for busiest — %d available in each\nGold marks the busiest periods. Hover for primary roles."):format(count, distribution.peak))
            end
        end
    end
    view:Hide()
    return view
end
