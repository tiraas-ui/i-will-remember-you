local _, A = ...
local UI = A.UI
local window, search, summary, coverage, empty, range, previous, nextPage
local memberHeading, givenHeading, receivedHeading
local rows, filtered = {}, {}
local offset, query, sortKey, descending = 0, "", "summoned", true
local WIDTH, HEIGHT, PAGE_SIZE = 760, 650, 11

local function plain(value)
    return (tostring(value or ""):gsub("|", "||"))
end

local function definition()
    local definitions = A.MemberStats and A.MemberStats.Definitions
    return definitions and definitions[1] or {
        label = "Summons", givenLabel = "Has summoned", receivedLabel = "Been summoned",
    }
end

local function setEnabled(button, enabled)
    if enabled then button:Enable() else button:Disable() end
end

local function fitScreen()
    if window and UIParent:GetWidth() > 0 and UIParent:GetHeight() > 0 then
        window:SetScale(math.min(1, (UIParent:GetWidth() - 12) / WIDTH, (UIParent:GetHeight() - 12) / HEIGHT))
    end
end

local function draw()
    local maximum = math.max(0, math.floor((#filtered - 1) / PAGE_SIZE) * PAGE_SIZE)
    offset = math.max(0, math.min(offset, maximum))
    local totalGiven, totalReceived = 0, 0
    for _, member in ipairs(filtered) do
        totalGiven = totalGiven + member.summoned
        totalReceived = totalReceived + member.beenSummoned
    end
    summary:SetText(("%d members  ·  %d given  ·  %d received"):format(#filtered, totalGiven, totalReceived))
    for i, row in ipairs(rows) do
        local member = filtered[offset + i]
        row.member = member
        if member then
            row.name:SetText(plain(member.name))
            local r, g, b = .95, .94, .91
            if A.Availability and A.Availability.ClassColor then
                r, g, b = A.Availability.ClassColor(member.classToken)
            end
            row.name:SetTextColor(r, g, b)
            row.given:SetText(tostring(member.summoned))
            row.received:SetText(tostring(member.beenSummoned))
            row:Show()
        else
            row:Hide()
        end
    end
    setEnabled(previous, offset > 0)
    setEnabled(nextPage, offset + PAGE_SIZE < #filtered)
    if #filtered == 0 then
        range:SetText("0 members")
        empty:Show()
    else
        range:SetText(("%d–%d of %d"):format(offset + 1, math.min(offset + PAGE_SIZE, #filtered), #filtered))
        empty:Hide()
    end
    local def = definition()
    local function heading(label, key)
        return label .. (sortKey == key and (descending and " v" or " ^") or "")
    end
    memberHeading:SetText(heading("Guild member", "name"))
    givenHeading:SetText(heading(def.givenLabel, "summoned"))
    receivedHeading:SetText(heading(def.receivedLabel, "beenSummoned"))
end

function UI.RefreshGuildyStats()
    if not window or not window:IsShown() then return end
    local source, reason = {}, nil
    if A.MemberStats and A.MemberStats.Rows then source, reason = A.MemberStats.Rows() end
    filtered = {}
    for _, member in ipairs(source or {}) do
        if query == "" or member.name:lower():find(query, 1, true) then
            filtered[#filtered + 1] = member
        end
    end
    table.sort(filtered, function(a, b)
        local av, bv = a[sortKey], b[sortKey]
        if sortKey == "name" then av, bv = av:lower(), bv:lower() end
        if av ~= bv then
            if descending then return av > bv end
            return av < bv
        end
        return a.name:lower() < b.name:lower()
    end)
    if reason then
        empty:SetText(plain(reason))
    elseif query ~= "" then
        empty:SetText("No guild members match your search.")
    else
        empty:SetText("No guild members loaded yet. The list will update when your roster is available.")
    end
    local status = A.MemberStats and A.MemberStats.Status and A.MemberStats.Status()
    coverage:SetText(plain(status or "Summon history begins when tracking is enabled."))
    draw()
end

local function selectSort(key)
    if sortKey == key then descending = not descending else sortKey, descending = key, key ~= "name" end
    offset = 0
    UI.RefreshGuildyStats()
end

local function turnPage(direction)
    offset = offset + direction * PAGE_SIZE
    draw()
end

local function build()
    if window then return end
    window = CreateFrame("Frame", "IWillRememberYouGuildyStatsWindow", UIParent)
    window:Hide()
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    table.insert(UISpecialFrames, "IWillRememberYouGuildyStatsWindow")
    -- Keep the background below fontstrings parented directly to the window.
    local background = UI.Panel(window, 0, 0, WIDTH, HEIGHT, "bg")
    background:SetFrameLevel(window:GetFrameLevel())

    local band = UI.Panel(window, 1, 1, WIDTH - 2, 93, "panel")
    band:EnableMouse(true)
    band:RegisterForDrag("LeftButton")
    band:SetScript("OnDragStart", function() window:StartMoving() end)
    band:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)
    UI.Text(band, "Guildy Stats", 26, "ink", 23, 18, 590, 34)
    UI.Text(band, "Guild contributions  ·  " .. plain(definition().label), 12, "gold", 24, 58, 650, 20)
    UI.Button(band, "X", WIDTH - 47, 14, 29, 26, function() window:Hide() end)

    UI.Text(window, "Search", 12, "dim", 23, 112, 60, 24)
    search = UI.Input(window, 81, 103, 389, 30, 128)
    UI.Button(window, "Clear", 480, 103, 66, 30, function() search:SetText("") search:ClearFocus() end)
    UI.Text(window, "All guild members", 11, "muted", 559, 111, 178, 20):SetJustifyH("RIGHT")
    summary = UI.Text(window, "", 11, "dim", 24, 140, 710, 18)

    local list = UI.Panel(window, 22, 164, 716, 372, "well")
    memberHeading = UI.Button(list, "Guild member", 2, 2, 344, 32, function() selectSort("name") end)
    givenHeading = UI.Button(list, definition().givenLabel, 348, 2, 180, 32, function() selectSort("summoned") end)
    receivedHeading = UI.Button(list, definition().receivedLabel, 530, 2, 184, 32, function() selectSort("beenSummoned") end)
    memberHeading:GetFontString():SetJustifyH("LEFT")
    for i = 1, PAGE_SIZE do
        local row = UI.Panel(list, 2, 38 + (i - 1) * 30, 712, 30, i % 2 == 0 and "well" or "panel")
        row.name = UI.Text(row, "", 12, "ink", 12, 0, 321, 30)
        row.given = UI.Text(row, "", 12, "gold", 346, 0, 180, 30)
        row.received = UI.Text(row, "", 12, "dim", 528, 0, 182, 30)
        row.name:SetJustifyV("MIDDLE")
        row.given:SetJustifyV("MIDDLE")
        row.received:SetJustifyV("MIDDLE")
        row.given:SetJustifyH("CENTER")
        row.received:SetJustifyH("CENTER")
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            if not self.member or not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(plain(self.member.name), .95, .94, .91)
            GameTooltip:AddLine(definition().givenLabel .. ": " .. self.member.summoned, .89, .74, .49)
            GameTooltip:AddLine(definition().receivedLabel .. ": " .. self.member.beenSummoned, .79, .82, .84)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta) if delta ~= 0 then turnPage(delta > 0 and -1 or 1) end end)
        rows[i] = row
    end
    empty = UI.Text(list, "", 13, "muted", 38, 139, 640, 80)
    empty:SetJustifyH("CENTER")
    empty:SetJustifyV("MIDDLE")
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) if delta ~= 0 then turnPage(delta > 0 and -1 or 1) end end)

    previous = UI.Button(window, "Previous", 22, 547, 90, 28, function() turnPage(-1) end)
    nextPage = UI.Button(window, "Next", 648, 547, 90, 28, function() turnPage(1) end)
    range = UI.Text(window, "", 11, "dim", 125, 547, 510, 28)
    range:SetJustifyH("CENTER")
    range:SetJustifyV("MIDDLE")
    coverage = UI.Text(window, "", 11, "muted", 24, 593, 712, 42)

    search:SetScript("OnTextChanged", function(self)
        query = (self:GetText() or ""):lower():match("^%s*(.-)%s*$")
        offset = 0
        UI.RefreshGuildyStats()
    end)
    window:SetScript("OnShow", function() fitScreen() UI.RefreshGuildyStats() end)
    window:SetScript("OnHide", function() search:ClearFocus() if GameTooltip then GameTooltip:Hide() end end)
    window:RegisterEvent("DISPLAY_SIZE_CHANGED")
    window:RegisterEvent("UI_SCALE_CHANGED")
    window:SetScript("OnEvent", fitScreen)
    fitScreen()
end

function UI.OpenGuildyStats()
    build()
    window:Show()
    UI.RefreshGuildyStats()
end

function UI.ToggleGuildyStats()
    if window and window:IsShown() then window:Hide() else UI.OpenGuildyStats() end
end
