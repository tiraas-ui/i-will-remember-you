local _, A = ...
local UI, V = A.UI, A.Availability

local levelLabels = { "1–9", "10–19", "20–29", "30–39", "40–49", "50–59", "60+", "Unknown" }
local roleLabels = { "Tank", "Healer", "Damage", "Unpublished" }
local roleColors = {
    Tank = { .50, .69, .84 }, Healer = { .43, .76, .64 },
    Damage = { .85, .60, .45 }, Unpublished = { .45, .49, .56 },
}
local function plain(value)
    return (tostring(value or ""):gsub("|", "||"))
end
local function texture(parent, x, y, width, height, color)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    t:SetSize(width, height)
    t:SetVertexColor(unpack(color))
    return t
end
local function chartRow(parent, y, labelWidth, barWidth)
    local row = CreateFrame("Frame", nil, parent)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -y)
    row:SetSize(290, 17)
    row.label = UI.Text(row, "", 10, "dim", 0, 1, labelWidth, 16)
    texture(row, labelWidth + 5, 4, barWidth, 9, { .08, .10, .14 })
    row.bar = texture(row, labelWidth + 5, 4, 1, 9, { .80, .65, .42 })
    row.count = UI.Text(row, "", 10, "ink", labelWidth + barWidth + 13, 1, 35, 16)
    row.count:SetJustifyH("RIGHT")
    row.barWidth = barWidth
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.fullLabel, .97, .92, .80)
        local percent = self.total > 0 and self.value * 100 / self.total or 0
        GameTooltip:AddLine(("%d of %d loaded characters (%.1f%%)"):format(self.value, self.total, percent), .83, .85, .90)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end
local function setRow(row, label, count, total, color)
    row.fullLabel, row.value, row.total = plain(label), count, total
    row.label:SetText(row.fullLabel)
    row.count:SetText(tostring(count))
    row.bar:SetVertexColor(unpack(color))
    if count > 0 and total > 0 then
        row.bar:SetWidth(math.max(1, row.barWidth * count / total))
        row.bar:Show()
    else row.bar:Hide() end
    row:Show()
end

function UI.BuildGuildOverview(page)
    local view = CreateFrame("Frame", nil, page)
    view:SetAllPoints(page)
    UI.Text(view, "Guild composition", 19, "ink", 0, 0, 646)
    local summary = UI.Text(view, "", 11, "dim", 0, 28, 646, 26)
    local classPanel = UI.Panel(view, 0, 62, 314, 355, "panel")
    UI.Text(classPanel, "Classes", 13, "gold", 12, 11, 290)
    local classRows = {}
    for i = 1, 14 do classRows[i] = chartRow(classPanel, 37 + (i - 1) * 21, 103, 134) end
    local classEmpty = UI.Text(classPanel, "No guild characters loaded.", 12, "muted", 12, 47, 290, 44)

    local levelPanel = UI.Panel(view, 328, 62, 318, 190, "panel")
    UI.Text(levelPanel, "Levels", 13, "gold", 12, 11, 294)
    local levelRows = {}
    for i = 1, 8 do levelRows[i] = chartRow(levelPanel, 36 + (i - 1) * 18, 76, 165) end

    local roles = UI.Panel(view, 328, 262, 318, 155, "panel")
    UI.Text(roles, "Primary roles", 13, "gold", 12, 10, 294)
    local roleRows = {}
    for i = 1, 4 do roleRows[i] = chartRow(roles, 34 + (i - 1) * 18, 76, 165) end
    local secondary = UI.Text(roles, "", 10, "muted", 12, 111, 294, 36)
    UI.Text(view, "All loaded guild characters, including offline members.\nRoles come from schedules shared in this channel.", 10, "muted", 0, 427, 330, 30)

    function view:Refresh(roster, reason)
        local stats = V.Stats(roster)
        summary:SetText(reason or (("%d loaded characters  ·  %d published schedules  ·  %d known levels"):format(stats.total, stats.published, stats.knownLevels)))
        local items = {}
        for token, count in pairs(stats.classes) do
            items[#items + 1] = { token = token, count = count, label = V.ClassName(token) }
        end
        table.sort(items, function(a, b)
            if a.token == "UNKNOWN" or b.token == "UNKNOWN" then return b.token == "UNKNOWN" and a.token ~= "UNKNOWN" end
            if a.count ~= b.count then return a.count > b.count end
            return a.label < b.label
        end)
        -- Preserve totals even if a future client introduces more class types.
        if #items > #classRows then
            local extra = 0
            for i = #classRows, #items do extra = extra + items[i].count end
            items[#classRows] = { token = "UNKNOWN", count = extra, label = "Other classes" }
            for i = #items, #classRows + 1, -1 do items[i] = nil end
        end
        for i, row in ipairs(classRows) do
            local item = items[i]
            if item then setRow(row, item.label, item.count, stats.total, { V.ClassColor(item.token) })
            else row:Hide() end
        end
        if stats.total == 0 then classEmpty:Show() else classEmpty:Hide() end
        for i, row in ipairs(levelRows) do
            setRow(row, levelLabels[i], i == 8 and stats.unknownLevels or stats.levels[i], stats.total,
                i == 8 and roleColors.Unpublished or { .79, .65, .43 })
        end
        for i, row in ipairs(roleRows) do
            local label = roleLabels[i]
            setRow(row, label, stats.primary[label], stats.total, roleColors[label])
        end
        secondary:SetText(("Optional secondary roles (counted separately)\nTank %d  ·  Healer %d  ·  Damage %d"):format(stats.secondary.Tank, stats.secondary.Healer, stats.secondary.Damage))
    end
    view:Hide()
    return view
end
