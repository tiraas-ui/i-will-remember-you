local _, A = ...
local UI, D, V = A.UI, A.Data, A.Availability

local days = {"Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"}
local periods = {"Morning", "Afternoon", "Evening"}
local times = {"06:00–12:00", "12:00–18:00", "18:00–06:00"}
local styles = {
    available   = { label = "Available",   edge = {0.45, 0.78, 0.68}, fill = {0.34, 0.64, 0.54} },
    unavailable = { label = "Unavailable", edge = {0.49, 0.33, 0.34}, fill = {0.17, 0.13, 0.15} },
    unpublished = { label = "Unpublished", edge = {0.27, 0.31, 0.38}, fill = {0.07, 0.09, 0.13} },
}
local firstDay, dayWidth, rowHeight, pageSize = 249, 56, 36, 8
local board, editor, overview, availabilityOverview, viewSwitch, tableFrame, filter, summary, toggle, blank, range, prev, following
local rows, roster, matches, pageIndex, editing, scope = {}, {}, {}, 1, false, nil
local viewMode = "schedule"
local emptyReason

local function plain(s)
    return (tostring(s or ""):gsub("|", "||"))
end
local function place(frame, parent, x, y, width, height)
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    frame:SetSize(width, height)
    return frame
end
local function rect(parent, x, y, width, height, r, g, b)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    place(t, parent, x, y, width, height)
    t:SetVertexColor(r, g, b)
    return t
end
local function center(parent, text, size, color, x, y, width)
    local f = UI.Text(parent, text, size, color, x, y, width)
    f:SetJustifyH("CENTER")
    return f
end
local function paintCell(cell, state)
    if cell.state == state then return end
    cell.state = state
    local style = styles[state]
    cell.edge:SetVertexColor(unpack(style.edge))
    cell.fill:SetVertexColor(unpack(style.fill))
    -- A filled square, a dash and an empty outline also distinguish states without color.
    if state == "unavailable" then cell.dash:Show() else cell.dash:Hide() end
end
local function cellTooltip(self)
    local member = self:GetParent().member
    if not member then return end
    local day = days[math.floor((self.slot - 1) / 3) + 1]
    local period = (self.slot - 1) % 3 + 1
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(plain(member.name), 0.97, 0.92, 0.80)
    GameTooltip:AddLine(day .. " " .. periods[period]:lower() .. "   " .. times[period] .. " realm time", 0.81, 0.83, 0.87)
    GameTooltip:AddLine(styles[self.state].label, 1, 1, 1)
    GameTooltip:Show()
end
local function hideTip()
    GameTooltip:Hide()
end
local function square(parent, x, y, slot)
    local cell = place(CreateFrame("Frame", nil, parent), parent, x, y, 14, 14)
    cell.edge = rect(cell, 0, 0, 14, 14, 1, 1, 1)
    cell.fill = rect(cell, 1, 1, 12, 12, 1, 1, 1)
    cell.dash = rect(cell, 4, 6, 6, 2, 0.78, 0.62, 0.62)
    if slot then
        cell.slot = slot
        cell:EnableMouse(true)
        cell:SetScript("OnEnter", cellTooltip)
        cell:SetScript("OnLeave", hideTip)
    end
    return cell
end
local function slotX(index)
    return firstDay + math.floor((index - 1) / 3) * dayWidth + 3 + ((index - 1) % 3) * 16
end
local function memberTooltip(self)
    local m = self:GetParent().member
    if not m then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(plain(m.name), V.ClassColor(m.classToken))
    GameTooltip:AddLine("Level " .. (m.level and tostring(m.level) or "unknown") .. "  ·  " .. plain(m.className or V.ClassName(m.classToken)), 0.84, 0.86, 0.90)
    if m.profile then
        GameTooltip:AddLine("Primary role  " .. m.profile.primary, 0.84, 0.86, 0.90)
        GameTooltip:AddLine("Secondary role  " .. (m.profile.secondary or "None"), 0.84, 0.86, 0.90)
    else GameTooltip:AddLine("Availability unpublished", 0.70, 0.73, 0.80) end
    GameTooltip:Show()
end
local function displayRows()
    local pages = math.max(1, math.ceil(#matches / pageSize))
    pageIndex = math.min(math.max(1, pageIndex), pages)
    for i, row in ipairs(rows) do
        local m = matches[(pageIndex - 1) * pageSize + i]
        row.member = m
        if m then
            row:Show()
            row.name:SetText(plain(m.name))
            row.name:SetTextColor(V.ClassColor(m.classToken))
            row.class:SetText("Lv " .. (m.level and tostring(m.level) or "—") .. " · " .. plain(m.className or V.ClassName(m.classToken)))
            local p = m.profile
            row.primary:SetText(p and p.primary or "—")
            row.secondary:SetText(p and p.secondary or "—")
            for index, cell in ipairs(row.cells) do
                local state = not p and "unpublished" or (V.HasSlot(p, index) and "available" or "unavailable")
                paintCell(cell, state)
            end
        else row:Hide() end
    end
    if #matches == 0 then
        range:SetText("0 members")
    else
        range:SetText(((pageIndex - 1) * pageSize + 1) .. "–" .. math.min(pageIndex * pageSize, #matches) .. " of " .. #matches)
    end
    if pageIndex > 1 then prev:Enable() else prev:Disable() end
    if pageIndex < pages then following:Enable() else following:Disable() end
end
local function filterRoster()
    local term = filter:GetText():lower():match("^%s*(.-)%s*$")
    matches = {}
    for _, m in ipairs(roster) do
        local p = m.profile
        if term == "" or m.name:lower():find(term, 1, true)
            or (m.className or ""):lower():find(term, 1, true)
            or (p and (p.primary:lower():find(term, 1, true) or (p.secondary or ""):lower():find(term, 1, true))) then
            matches[#matches + 1] = m
        end
    end
    if #matches > 0 then blank:Hide()
    else
        blank:SetText(emptyReason or (term ~= "" and "No members match your search." or "Waiting for the guild roster."))
        blank:Show()
    end
    displayRows()
end
local function showView()
    if editing then board:Hide() overview:Hide() availabilityOverview:Hide() viewSwitch:Hide() return end
    viewSwitch:Show()
    viewSwitch:SetValue(viewMode)
    if viewMode == "schedule" then board:Show() else board:Hide() end
    if viewMode == "overview" then overview:Show() else overview:Hide() end
    if viewMode == "availability" then availabilityOverview:Show() else availabilityOverview:Hide() end
end
local function refreshBoard()
    local key, _, guildReason = D.GuildKey()
    local channel = D.Channel()
    local current = (key or "") .. "\031" .. (channel or "") .. "\031" .. (D.Player() or "")
    if scope ~= current then
        scope, pageIndex, editing, viewMode = current, 1, false, "schedule"
        editor:Hide()
        editor:Refresh()
        showView()
        if filter:GetText() ~= "" then filter:SetText("") end
    end
    if editing then editor:Refresh() return end
    if not key then emptyReason = guildReason or "Waiting for your guild roster."
    elseif not channel then emptyReason = "Join a guild channel to see raid availability."
    else emptyReason = nil end
    roster = key and channel and V.Roster() or {}
    local published = 0
    for _, member in ipairs(roster) do
        if member.profile then published = published + 1 end
    end
    summary:SetText(published .. " of " .. #roster .. " published")
    toggle:SetText(channel and "My availability" or "Join guild channel")
    if D.StorageWritable() and key then toggle:Enable() else toggle:Disable() end
    filterRoster()
    overview:Refresh(roster, emptyReason)
    availabilityOverview:Refresh(roster, emptyReason)
    showView()
end
local function turn(delta)
    pageIndex = pageIndex + delta
    displayRows()
end
local function build(page)
    board = CreateFrame("Frame", nil, page)
    board:SetAllPoints(page)
    UI.Text(board, "Find a guild member", 11, "muted", 0, 0, 222)
    filter = UI.Input(board, 0, 17, 249, 29, 96)
    local hint = UI.Text(filter:GetParent(), "Name, class or role", 12, "muted", 9, 7, 225)
    summary = UI.Text(board, "", 12, "dim", 262, 25, 191)
    toggle = UI.Button(board, "My availability", 470, 12, 176, 34, function()
        if not D.Channel() then UI.ShowPage("guild") return end
        if not D.StorageWritable() then return end
        editing = true
        showView()
        editor:Open()
    end, "primary")

    tableFrame = UI.Panel(board, 0, 58, 646, 332, "panel")
    UI.Text(tableFrame, "Member", 12, "gold", 9, 15, 117)
    UI.Text(tableFrame, "Primary", 11, "gold", 131, 16, 55)
    UI.Text(tableFrame, "Secondary", 11, "gold", 187, 16, 62)
    for day = 1, 7 do
        center(tableFrame, days[day]:sub(1, 3), 11, "gold", firstDay + (day - 1) * dayWidth, 5, 52)
        for period = 1, 3 do
            local i = (day - 1) * 3 + period
            center(tableFrame, periods[period]:sub(1, 1), 10, "muted", slotX(i), 25, 14)
        end
        rect(tableFrame, firstDay + (day - 1) * dayWidth, 3, 1, 327, UI.Color("line"))
    end
    for i = 1, pageSize do
        local row = place(CreateFrame("Frame", nil, tableFrame), tableFrame, 1, 42 + (i - 1) * rowHeight, 644, rowHeight)
        if i % 2 == 0 then rect(row, 0, 1, 644, rowHeight - 1, UI.Color("well")) end
        rect(row, 0, 0, 644, 1, UI.Color("line"))
        row.name = UI.Text(row, "", 12, "ink", 8, 3, 117)
        row.class = UI.Text(row, "", 10, "muted", 8, 19, 117)
        row.primary = UI.Text(row, "", 11, "ink", 130, 11, 54)
        row.secondary = UI.Text(row, "", 11, "dim", 186, 11, 57)
        local identity = place(CreateFrame("Frame", nil, row), row, 1, 1, 246, 34)
        identity:EnableMouse(true)
        identity:SetScript("OnEnter", memberTooltip)
        identity:SetScript("OnLeave", hideTip)
        row.cells = {}
        for index = 1, 21 do row.cells[index] = square(row, slotX(index) - 1, 11, index) end
        rows[i] = row
    end
    blank = UI.Text(tableFrame, "", 14, "dim", 26, 154, 594, 56)
    blank:SetJustifyH("CENTER")
    tableFrame:EnableMouseWheel(true)
    tableFrame:SetScript("OnMouseWheel", function(_, delta) turn(delta > 0 and -1 or 1) end)
    UI.Text(board, "Realm time", 11, "gold", 0, 404, 70)
    UI.Text(board, "M  06–12     A  12–18     E  18–06", 11, "dim", 75, 404, 262)
    prev = UI.Button(board, "<", 385, 395, 31, 28, function() turn(-1) end)
    following = UI.Button(board, ">", 615, 395, 31, 28, function() turn(1) end)
    range = center(board, "", 11, "muted", 419, 404, 191)
    for _, marker in ipairs({{0, "available"}, {105, "unavailable"}, {222, "unpublished"}}) do
        local x, state = marker[1], marker[2]
        paintCell(square(board, x, 435), state)
        UI.Text(board, styles[state].label, 11, "dim", x + 21, 436, 85)
    end
    overview = UI.BuildGuildOverview(page)
    availabilityOverview = UI.BuildAvailabilityOverview(page)
    viewSwitch = UI.Switch(page, 342, 430, 304, 28, {
        { key = "schedule", label = "Schedule" }, { key = "availability", label = "Availability" },
        { key = "overview", label = "Guild overview" },
    }, function(value)
        viewMode = value
        showView()
    end)
    editor = UI.BuildRaidEditor(page, function()
        editing = false
        editor:Hide()
        showView()
        refreshBoard()
    end)
    filter:SetScript("OnTextChanged", function(self)
        if self:GetText() == "" then hint:Show() else hint:Hide() end
        pageIndex = 1
        filterRoster()
    end)
    page:RegisterEvent("GUILD_ROSTER_UPDATE")
    page:SetScript("OnEvent", function(self)
        if self:IsVisible() then
            self:SetScript("OnUpdate", function(f)
                f:SetScript("OnUpdate", nil)
                if f:IsVisible() then refreshBoard() end
            end)
        end
    end)
end

function UI.RefreshRaid(page)
    if not board then build(page) end
    refreshBoard()
end
