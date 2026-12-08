local _, A = ...
local D = A.Data
local UI = {}
A.UI = UI

local floor, min, max = math.floor, math.min, math.max
local media = "Interface\\AddOns\\IWillRememberYou\\Media\\"
local palette = {
    bg = {0.071, 0.090, 0.134}, rail = {0.048, 0.066, 0.100},
    panel = {0.095, 0.118, 0.165}, well = {0.055, 0.073, 0.108},
    lifted = {0.134, 0.162, 0.212}, line = {0.199, 0.232, 0.285},
    gold = {0.886, 0.737, 0.487}, brass = {0.478, 0.386, 0.246},
    pale = {1.00, 0.861, 0.612}, ink = {0.950, 0.943, 0.907},
    dim = {0.794, 0.815, 0.841}, muted = {0.644, 0.689, 0.745},
    green = {0.491, 0.788, 0.703}, error = {0.985, 0.619, 0.580},
    dark = {0.081, 0.086, 0.102}, selected = {0.175, 0.177, 0.180},
}
local function rgb(key)
    local c = palette[key] or palette.ink
    return c[1], c[2], c[3]
end
local function paint(t, key, a)
    local r, g, b = rgb(key)
    t:SetVertexColor(r, g, b, a or 1)
end
local function plain(s)
    return (tostring(s or ""):gsub("|", "||"))
end
local function rect(p, x, y, w, h, color, layer, alpha)
    local t = p:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetPoint("TOPLEFT", p, "TOPLEFT", x, -y)
    t:SetSize(w, h)
    paint(t, color, alpha)
    return t
end
local function place(f, p, x, y, w, h)
    f:SetPoint("TOPLEFT", p, "TOPLEFT", x, -y)
    f:SetSize(w, h)
    return f
end
local function fill(p, key)
    local t = p:CreateTexture(nil, "BACKGROUND")
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetAllPoints()
    paint(t, key)
    return t
end
local function outline(p, w, h, key)
    rect(p, 0, 0, w, 1, key)
    rect(p, 0, h - 1, w, 1, key)
    rect(p, 0, 1, 1, h - 2, key)
    rect(p, w - 1, 1, 1, h - 2, key)
end
function UI.Text(p, text, size, color, x, y, width, height)
    local f = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, "")
    f:SetTextColor(rgb(color))
    f:SetShadowOffset(0, 0)
    f:SetJustifyH("LEFT")
    f:SetJustifyV("TOP")
    f:SetPoint("TOPLEFT", p, "TOPLEFT", x, -y)
    f:SetSize(width, height or (size + 5))
    if f.SetWordWrap then f:SetWordWrap(height ~= nil) end
    f:SetText(text)
    return f
end
function UI.Panel(p, x, y, w, h, color)
    local f = place(CreateFrame("Frame", nil, p), p, x, y, w, h)
    fill(f, color or "panel")
    outline(f, w, h, "line")
    return f
end
function UI.Button(p, text, x, y, w, h, onClick, style)
    local b = place(CreateFrame("Button", nil, p), p, x, y, w, h)
    local prime = style == "primary"
    local bg = fill(b, prime and "gold" or "lifted")
    outline(b, w, h, prime and "gold" or "line")
    local label = UI.Text(b, text, 12, prime and "dark" or "ink", 6, 0, w - 12, h)
    label:SetJustifyH("CENTER")
    label:SetJustifyV("MIDDLE")
    b:SetFontString(label)
    b:SetText(text)
    b:SetScript("OnEnter", function() paint(bg, prime and "pale" or "line") end)
    b:SetScript("OnLeave", function() paint(bg, prime and "gold" or "lifted") end)
    b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    b:SetScript("OnDisable", function(self) self:SetAlpha(0.48) end)
    b:SetScript("OnClick", onClick)
    return b
end
function UI.Checkbox(p, text, x, y, w, h, onClick)
    local b = place(CreateFrame("CheckButton", nil, p), p, x, y, w, h)
    local box = UI.Panel(b, 0, math.floor((h - 18) / 2), 18, 18, "well")
    local checked = b:CreateTexture(nil, "OVERLAY")
    checked:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    checked:SetPoint("CENTER", box, "CENTER", 0, 0)
    checked:SetSize(24, 24)
    b:SetCheckedTexture(checked)
    local label = UI.Text(b, text, 12, "ink", 24, 0, w - 24, h)
    label:SetJustifyV("MIDDLE")
    b:SetFontString(label)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end
function UI.Switch(p, x, y, w, h, items, onSelect)
    local group = place(CreateFrame("Frame", nil, p), p, x, y, w, h)
    local buttons = {}
    local cell = w / #items
    function group:SetValue(value)
        for _, b in ipairs(buttons) do
            local selected = value == b.key
            local accent = b.key == "positive" and "green" or (b.key == "negative" and "error" or "gold")
            paint(b.bg, selected and "lifted" or "well")
            paint(b.line, selected and accent or "line")
            b:GetFontString():SetTextColor(rgb(selected and accent or "dim"))
        end
    end
    for i, item in ipairs(items) do
        local b = place(CreateFrame("Button", nil, group), group, (i - 1) * cell, 0, cell, h)
        b.key = item.key
        b.bg = fill(b, "well")
        outline(b, cell, h, "line")
        b.line = rect(b, 1, h - 3, cell - 2, 2, "line")
        local label = UI.Text(b, item.label, 12, "dim", 2, 0, cell - 4, h)
        label:SetJustifyV("MIDDLE")
        label:SetJustifyH("CENTER")
        b:SetFontString(label)
        b:SetText(item.label)
        b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        b:GetHighlightTexture():SetVertexColor(1, 0.90, 0.77, 0.08)
        b:SetScript("OnClick", function(self)
            group:SetValue(self.key)
            onSelect(self.key)
        end)
        buttons[i] = b
    end
    return group
end
function UI.Input(p, x, y, w, h, limit, multiline)
    local box = UI.Panel(p, x, y, w, h, "well")
    local focus = rect(box, 1, h - 2, w - 2, 1, "gold")
    focus:Hide()
    local edit
    if multiline then
        local scroll = place(CreateFrame("ScrollFrame", nil, box), box, 8, 6, w - 16, h - 12)
        edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetSize(w - 16, h - 12)
        scroll:SetScrollChild(edit)
        edit:SetScript("OnCursorChanged", function(_, _, cursorY, _, lineHeight)
            local yPos = -cursorY
            local top = scroll:GetVerticalScroll()
            if yPos < top then scroll:SetVerticalScroll(max(0, yPos))
            elseif yPos + lineHeight > top + scroll:GetHeight() then
                scroll:SetVerticalScroll(max(0, yPos + lineHeight - scroll:GetHeight()))
            end
        end)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            self:SetVerticalScroll(max(0, min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - delta * 24)))
        end)
        box:EnableMouse(true)
        box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    else
        edit = place(CreateFrame("EditBox", nil, box), box, 8, 0, w - 16, h)
        edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    end
    edit:SetAutoFocus(false)
    edit:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 13, "")
    edit:SetTextColor(rgb("ink"))
    edit:SetMaxLetters(limit or 128)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", function() focus:Show() end)
    edit:SetScript("OnEditFocusLost", function() focus:Hide() end)
    edit:SetScript("OnHide", function(self) self:ClearFocus() end)
    return edit
end

-- A bounded popup keeps long guild category lists usable at either screen edge.
local win, picker
local function closePicker()
    if picker then picker:Hide() end
end
local function drawChoices()
    local items, idx = picker.items, picker.offset
    for i, row in ipairs(picker.rows) do
        local value = items[idx + i]
        row.value, row.index = value, idx + i
        if value then
            local name = picker.display and picker.display(value, row.index) or value
            row:SetText(plain(name))
            row:Show()
        else row:Hide() end
    end
    if idx > 0 then picker.prev:Enable() else picker.prev:Disable() end
    if idx + 6 < #items then picker.next:Enable() else picker.next:Disable() end
    picker.range:SetText(#items == 0 and "0" or ((idx + 1) .. " - " .. min(idx + 6, #items) .. " / " .. #items))
end
local function moveChoices(n)
    picker.offset = max(0, min(max(0, #picker.items - 6), picker.offset + n))
    drawChoices()
end
local function openChoices(anchor, items, callback, display)
    if picker and picker:IsShown() and picker.anchor == anchor then closePicker() return end
    if not picker then
        -- Keep the menu above every page. Only its position follows the opener.
        picker = CreateFrame("Frame", nil, win)
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:SetFrameLevel(20)
        picker:SetClampedToScreen(true)
        picker:EnableMouse(true)
        picker:EnableMouseWheel(true)
        picker:SetSize(250, 208)
        picker:Hide()
        fill(picker, "rail")
        outline(picker, 250, 208, "brass")
        picker.rows = {}
        for i = 1, 6 do
            local row = UI.Button(picker, "", 5, 5 + (i - 1) * 28, 240, 27, function(self)
                local choose, value, index = picker.select, self.value, self.index
                if not choose or value == nil then return end
                closePicker()
                choose(value, index)
            end)
            row:RegisterForClicks("LeftButtonUp")
            row:GetFontString():SetJustifyH("LEFT")
            picker.rows[i] = row
        end
        picker.prev = UI.Button(picker, "<", 5, 177, 34, 25, function() moveChoices(-6) end)
        picker.next = UI.Button(picker, ">", 211, 177, 34, 25, function() moveChoices(6) end)
        picker.prev:RegisterForClicks("LeftButtonUp")
        picker.next:RegisterForClicks("LeftButtonUp")
        picker.range = UI.Text(picker, "", 11, "muted", 45, 184, 160)
        picker.range:SetJustifyH("CENTER")
        picker:SetScript("OnMouseWheel", function(_, delta) moveChoices(-delta) end)
        picker:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
        picker:SetScript("OnHide", function(self)
            self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
            self.anchor, self.items, self.select, self.display = nil, nil, nil, nil
        end)
        picker:SetScript("OnEvent", function(self)
            if not self:IsMouseOver() and not self.anchor:IsMouseOver() then self:Hide() end
        end)
    end
    picker:ClearAllPoints()
    if (anchor:GetBottom() or 0) > 211 then picker:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    else picker:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2) end
    picker.anchor, picker.items, picker.select, picker.display, picker.offset = anchor, items, callback, display, 0
    drawChoices()
    picker:Show()
end
local function closeOwnedPicker(owner)
    if picker and picker.anchor == owner then closePicker() end
end
function UI.Pick(p, x, y, w, h, getItems, onSelect, display)
    local b = UI.Button(p, "", x, y, w, h, function(self) openChoices(self, getItems(), onSelect, display) end)
    b:RegisterForClicks("LeftButtonUp")
    b:HookScript("OnHide", closeOwnedPicker)
    b:HookScript("OnDisable", closeOwnedPicker)
    local label = b:GetFontString()
    label:ClearAllPoints()
    label:SetPoint("LEFT", b, "LEFT", 10, 0)
    label:SetWidth(w - 34)
    label:SetJustifyH("LEFT")
    local arrow = UI.Text(b, "v", 10, "gold", w - 22, 0, 14, h)
    arrow:SetJustifyV("MIDDLE")
    function b:SetValue(value) self:SetText(plain(value)) end
    return b
end

UI.Color = rgb
local page, pages, tabs = nil, {}, {}
local headerTitle, headerSub, railGuild, footer, footDot
local statusMessage, statusUntil
local displayedGuild, displayedGuildReason
local search, searchLabel, searchHint, allPlayers, typePick, categoryPick, listTitle, listRange, empty, prev, nextPage
local reviewNames, typeFilter, teammatesOnly, teammatePick
local rows, filtered, offset, catFilter, selectedID = {}, {}, 0, nil, nil
local details, emptyDetails, revoke, reconcile, jumpNote, noteScroll, noteBody, noteText
local detailTitle, detailCategory, detailMember, detailAuthor, detailDate, detailStatus
local reconTitle, reconDate, reconNote, reconTop
local editor, editorField, editorError, editingID, drafts = nil, nil, nil, nil, {}
local lastScope, confirming, detailID
local allFilter = "All categories"

local function prettyDate(at, full)
    if not at then return "" end
    return date(full and "%d %b %Y, %H:%M" or "%d %b", at)
end
local function compactName(name)
    return (name or ""):match("^[^-]+") or name or ""
end
local function tip(button, ...)
    local lines = {...}
    button:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        for i, msg in ipairs(lines) do GameTooltip:AddLine(msg, i == 1 and 1 or 0.8, i == 1 and 0.85 or 0.8, i == 1 and 0.60 or 0.8, true) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end
local function refreshStatus()
    if not win then return end
    local guildKey, guildName, reason = D.GuildKey()
    local code = D.Channel()
    railGuild:SetText(plain(guildName or "Unavailable"))
    if page == "guild" and (displayedGuild ~= guildKey or displayedGuildReason ~= reason) then
        displayedGuild, displayedGuildReason = guildKey, reason
        UI.RefreshForms(page, false)
    end
    local writable, storageReason = D.StorageWritable()
    if not writable then
        paint(footDot, "gold")
        footer:SetTextColor(rgb("gold"))
        footer:SetText("Read-only. " .. plain(storageReason))
        return
    end
    footer:SetTextColor(rgb("muted"))
    paint(footDot, code and "green" or "muted")
    local now = GetTime()
    local state
    if statusMessage and now < statusUntil then state = plain(statusMessage)
    elseif not guildKey then state = reason or "Guild channel unavailable"
    elseif not code then state = "No guild channel joined"
    else state = A.Sync and A.Sync.Status and A.Sync:Status() or "Guild channel joined" end
    footer:SetText(state)
end
function UI.SetStatus(message)
    statusMessage, statusUntil = message, GetTime() + 6
    refreshStatus()
end

local function polarityLabel(report)
    return report.polarity == "positive" and "Positive" or "Negative"
end
local function identityLabel(report)
    return A.ReportIdentity.ClassLabel(report.subjectClass) .. " · " .. A.ReportIdentity.RolesLabel(report.subjectRoles)
end
local function statusLabel(report)
    if report.resolution then return polarityLabel(report) .. " · Reconciled" end
    return report.polarity == "positive" and "Positive" or "Negative · Open"
end
local function closeEditor()
    if editor then editorField:ClearFocus() editor:Hide() end
    editingID = nil
end
local function anchorNote(widget, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", noteBody, "TOPLEFT", 0, -y)
end

local function renderDetail(r)
    if not r then
        detailID = nil
        closeEditor()
        details:Hide()
        emptyDetails:Show()
        return
    end
    emptyDetails:Hide()
    details:Show()
    local writable = D.StorageWritable()
    if editingID and (r.id ~= editingID or r.resolution or not writable) then closeEditor() end
    detailTitle:SetText(plain(r.subject))
    details.identity:SetText(plain(identityLabel(r)))
    detailStatus:SetText(statusLabel(r))
    detailStatus:SetTextColor(rgb(r.resolution and "dim" or r.polarity == "positive" and "green" or "error"))
    detailCategory:SetText(plain(r.category))
    detailMember:SetText(plain(r.member))
    detailAuthor:SetText(plain(r.author))
    detailDate:SetText(prettyDate(r.at, true))
    local oldScroll = detailID == r.id and noteScroll:GetVerticalScroll() or 0
    detailID = r.id
    noteText:SetText(plain(r.note))
    local contentHeight = (noteText:GetStringHeight() or 0) + 2
    local resolution = r.resolution
    if resolution then
        reconTop = contentHeight + 13
        anchorNote(reconTitle, reconTop)
        anchorNote(reconDate, reconTop + 20)
        anchorNote(reconNote, reconTop + 39)
        reconDate:SetText(prettyDate(resolution.at, true))
        local body = {plain(resolution.note)}
        for _, other in ipairs(r.resolutions or {}) do
            if other.id ~= resolution.id then
                body[#body + 1] = prettyDate(other.at, true) .. "\n" .. plain(other.note)
            end
        end
        reconNote:SetText(table.concat(body, "\n\n"))
        reconTitle:Show()
        reconDate:Show()
        reconNote:Show()
        contentHeight = reconTop + 41 + (reconNote:GetStringHeight() or 0)
    else
        reconTop = nil
        reconTitle:Hide()
        reconDate:Hide()
        reconNote:Hide()
    end
    local total = max(noteScroll:GetHeight(), contentHeight)
    noteBody:SetHeight(total)
    if noteScroll.UpdateScrollChildRect then noteScroll:UpdateScrollChildRect() end
    noteScroll:SetVerticalScroll(min(oldScroll, max(0, total - noteScroll:GetHeight())))
    if total > noteScroll:GetHeight() + 2 then details.noteArrows:Show() else details.noteArrows:Hide() end
    local own = writable and D.SameName(r.author, D.Player())
    if own then
        revoke:SetText(confirming == r.id and "Confirm withdrawal" or "Withdraw report")
        revoke:Show()
    else revoke:Hide() end
    if own and not resolution then reconcile:Show() else reconcile:Hide() end
    if resolution then jumpNote:Show() else jumpNote:Hide() end
end
local function drawRows()
    offset = max(0, min(offset, max(0, floor((#filtered - 1) / 6) * 6)))
    local selection
    for i, button in ipairs(rows) do
        local r = filtered[offset + i]
        button.record = r
        if r then
            button:Show()
            local active = selectedID == r.id
            if active then selection = r end
            paint(button.bg, active and "selected" or (i % 2 == 0 and "well" or "panel"))
            button.bar:SetAlpha(active and 1 or 0)
            button.name:SetText(plain(compactName(r.subject)))
            button.identity:SetText(plain(identityLabel(r)))
            button.kind:SetText(plain(r.category))
            button.day:SetText(prettyDate(r.at))
            button.state:SetText(statusLabel(r))
            button.state:SetTextColor(rgb(r.resolution and "dim" or r.polarity == "positive" and "green" or "error"))
        else button:Hide() end
    end
    if #filtered > 0 and not selection then
        selectedID, confirming = filtered[offset + 1].id, nil
        return drawRows()
    end
    if selection then empty:Hide() else
        local joined = D.Channel()
        if teammatesOnly then empty:SetText("No matching reports about your\nrecorded teammates.")
        elseif reviewNames or catFilter or typeFilter or search:GetText() ~= "" then empty:SetText("No matching reports.")
        elseif not D.StorageWritable() then empty:SetText("No readable reports for this guild channel.")
        elseif not joined then empty:SetText("Join a guild channel to see reports.")
        else empty:SetText("No reports yet.") end
        empty:Show()
    end
    renderDetail(selection)
    listTitle:SetText("Reports  |cffa8afba" .. #filtered .. "|r")
    listRange:SetText(#filtered > 0 and ((offset + 1) .. " - " .. min(offset + 6, #filtered) .. " of " .. #filtered) or "0 reports")
    if offset > 0 then prev:Enable() else prev:Disable() end
    if offset + 6 < #filtered then nextPage:Enable() else nextPage:Disable() end
end
local function updateList()
    if not search then return end
    local term = (search:GetText() or ""):lower():match("^%s*(.-)%s*$")
    local reviewed
    if reviewNames then
        reviewed = {}
        for _, name in ipairs(reviewNames) do
            for _, row in ipairs(D.PlayerSummary(name).rows) do reviewed[row.id] = true end
        end
        if #reviewNames == 1 then term = "" end
    end
    local teammates = teammatesOnly and A.History.Teammates()
    filtered = {}
    for _, r in ipairs(D.Reports()) do
        local match = (not reviewed or reviewed[r.id]) and (not catFilter or r.category:lower() == catFilter:lower())
        if match and teammatesOnly then match = A.History.HasTeamedWith(r.subject, teammates) end
        if match and typeFilter then
            if typeFilter == "Reconciled" then match = r.resolution ~= nil
            else match = polarityLabel(r) == typeFilter end
        end
        if match and term ~= "" then
            match = false
            for _, v in ipairs({r.subject, r.member, r.author, r.category, r.note,
                    statusLabel(r), identityLabel(r), r.resolution and r.resolution.note or ""}) do
                if v:lower():find(term, 1, true) then match = true break end
            end
        end
        if match then filtered[#filtered + 1] = r end
    end
    drawRows()
end
local function refreshSearch()
    local team = reviewNames and #reviewNames > 1
    searchHint:SetText(team and "Search this party's reports" or "Search names, class, roles or notes")
    if search:GetText() == "" then searchHint:Show() else searchHint:Hide() end
    if reviewNames then
        searchLabel:SetText(team and ("Party review (" .. #reviewNames .. " players)") or "Reported player")
        allPlayers:Show()
    else
        searchLabel:SetText("Find a report")
        allPlayers:Hide()
    end
    offset, selectedID, confirming = 0, nil, nil
    if listTitle then updateList() end
end
local function setSearchText(value)
    if search:GetText() == value then refreshSearch()
    else search:SetText(value) end
end
local function paginate(delta)
    if delta < 0 and offset == 0 or delta > 0 and offset + 6 >= #filtered then return end
    offset = max(0, offset + delta * 6)
    selectedID, confirming = nil, nil
    drawRows()
end
local function buildLedger(p)
    searchLabel = UI.Text(p, "Find a report", 11, "muted", 0, 0, 204)
    search = UI.Input(p, 0, 17, 248, 33, 100)
    searchHint = UI.Text(search:GetParent(), "Search characters or notes", 12, "muted", 9, 9, 224)
    allPlayers = UI.Button(p, "All players", 160, 0, 88, 16, function()
        reviewNames = nil
        catFilter, typeFilter, teammatesOnly = nil, nil, nil
        teammatePick:SetValue("All players")
        typePick:SetValue("All reports")
        categoryPick:SetValue(allFilter)
        setSearchText("")
    end)
    allPlayers:Hide()
    search:SetScript("OnTextChanged", function(self)
        if reviewNames and #reviewNames == 1 and self:GetText() ~= reviewNames[1] then reviewNames = nil end
        refreshSearch()
    end)
    UI.Text(p, "Report type", 11, "muted", 258, 0, 159)
    typePick = UI.Pick(p, 258, 17, 156, 33, function()
        return {"All reports", "Positive", "Negative", "Reconciled"}
    end, function(value, index)
        typeFilter = index ~= 1 and value or nil
        typePick:SetValue(value)
        offset, selectedID, confirming = 0, nil, nil
        updateList()
    end)
    typePick:SetValue("All reports")
    UI.Text(p, "Category", 11, "muted", 424, 0, 222)
    local function filterLabel(c, index)
        return (index > 1 and c == allFilter) and (c .. " (guild)") or c
    end
    categoryPick = UI.Pick(p, 424, 17, 222, 33, function()
        local items = {allFilter}
        for _, c in ipairs(D.Categories()) do items[#items + 1] = c end
        return items
    end, function(c, index)
        catFilter = index ~= 1 and c or nil
        categoryPick:SetValue(filterLabel(c, index))
        offset, selectedID, confirming = 0, nil, nil
        updateList()
    end, filterLabel)
    categoryPick:SetValue(allFilter)
    local list = UI.Panel(p, 0, 64, 296, 394)
    listTitle = UI.Text(list, "Reports", 15, "ink", 13, 12, 120)
    teammatePick = UI.Pick(list, 141, 7, 144, 25, function()
        return {"All players", "Teamed with"}
    end, function(value, index)
        teammatesOnly = index == 2
        teammatePick:SetValue(value)
        offset, selectedID, confirming = 0, nil, nil
        updateList()
    end)
    teammatePick:SetValue("All players")
    rect(list, 1, 38, 294, 1, "line")
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) paginate(delta > 0 and -1 or 1) end)
    for i = 1, 6 do
        local b = place(CreateFrame("Button", nil, list), list, 1, 39 + (i - 1) * 51, 294, 51)
        b.bg = fill(b, "panel")
        b.bar = rect(b, 0, 0, 3, 50, "gold")
        rect(b, 0, 50, 294, 1, "line", "ARTWORK", 0.66)
        b.name = UI.Text(b, "", 13, "ink", 12, 4, 202)
        b.identity = UI.Text(b, "", 10, "muted", 12, 21, 270)
        b.kind = UI.Text(b, "", 10, "dim", 12, 36, 153)
        b.state = UI.Text(b, "", 10, "dim", 164, 36, 118)
        b.state:SetJustifyH("RIGHT")
        b.day = UI.Text(b, "", 10, "muted", 211, 10, 70)
        b.day:SetJustifyH("RIGHT")
        b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        local hilite = b:GetHighlightTexture()
        hilite:SetVertexColor(0.94, 0.84, 0.65, 0.07)
        b:SetScript("OnClick", function(self)
            closePicker()
            if self.record then selectedID, confirming = self.record.id, nil drawRows() end
        end)
        rows[i] = b
    end
    empty = UI.Text(list, "", 13, "muted", 16, 138, 264, 64)
    empty:SetJustifyH("CENTER")
    rect(list, 1, 347, 294, 1, "line")
    prev = UI.Button(list, "<", 13, 357, 35, 26, function() paginate(-1) end)
    nextPage = UI.Button(list, ">", 248, 357, 35, 26, function() paginate(1) end)
    listRange = UI.Text(list, "", 11, "muted", 50, 365, 196)
    listRange:SetJustifyH("CENTER")

    local aside = UI.Panel(p, 308, 64, 338, 394)
    details = place(CreateFrame("Frame", nil, aside), aside, 1, 1, 336, 392)
    UI.Text(details, "REPORTED PLAYER", 10, "gold", 15, 15, 143)
    detailStatus = UI.Text(details, "", 11, "dim", 151, 14, 169)
    detailStatus:SetJustifyH("RIGHT")
    detailTitle = UI.Text(details, "", 19, "ink", 15, 33, 304, 42)
    details.identity = UI.Text(details, "", 11, "dim", 15, 76, 301)
    detailCategory = UI.Text(details, "", 12, "gold", 15, 95, 301)
    rect(details, 15, 115, 305, 1, "line")
    UI.Text(details, "Affected member", 11, "muted", 15, 130, 100)
    UI.Text(details, "Reported by", 11, "muted", 15, 156, 100)
    UI.Text(details, "Recorded", 11, "muted", 15, 182, 100)
    detailMember = UI.Text(details, "", 12, "ink", 124, 128, 196, 26)
    detailAuthor = UI.Text(details, "", 12, "ink", 124, 154, 196, 26)
    detailDate = UI.Text(details, "", 12, "dim", 124, 180, 196)
    rect(details, 15, 206, 305, 1, "line")
    UI.Text(details, "Report note", 13, "gold", 15, 222, 212)
    noteScroll = place(CreateFrame("ScrollFrame", nil, details), details, 15, 245, 302, 97)
    noteBody = CreateFrame("Frame", nil, noteScroll)
    noteBody:SetSize(300, 112)
    noteScroll:SetScrollChild(noteBody)
    noteText = UI.Text(noteBody, "", 13, "ink", 0, 0, 299, 110)
    noteText:SetHeight(0)
    if noteText.SetNonSpaceWrap then noteText:SetNonSpaceWrap(true) end
    reconTitle = UI.Text(noteBody, "Reconciliation note", 13, "gold", 0, 0, 299)
    reconDate = UI.Text(noteBody, "", 11, "muted", 0, 0, 299)
    reconNote = UI.Text(noteBody, "", 13, "ink", 0, 0, 299, 100)
    reconNote:SetHeight(0)
    if reconNote.SetNonSpaceWrap then reconNote:SetNonSpaceWrap(true) end
    local function scrollNote(delta)
        noteScroll:SetVerticalScroll(max(0, min(noteScroll:GetVerticalScrollRange(), noteScroll:GetVerticalScroll() + delta)))
    end
    noteScroll:EnableMouseWheel(true)
    noteScroll:SetScript("OnMouseWheel", function(_, delta) scrollNote(-delta * 32) end)
    details.noteArrows = place(CreateFrame("Frame", nil, details), details, 265, 215, 55, 24)
    UI.Button(details.noteArrows, "^", 0, 0, 25, 23, function() scrollNote(-80) end)
    UI.Button(details.noteArrows, "v", 30, 0, 25, 23, function() scrollNote(80) end)
    revoke = UI.Button(details, "Withdraw report", 172, 350, 148, 28, function()
        if not selectedID then return end
        if confirming ~= selectedID then
            confirming = selectedID
            revoke:SetText("Confirm withdrawal")
            UI.SetStatus("Withdrawal removes this report from the shared ledger.")
            return
        end
        local ok, err = D.Withdraw(selectedID)
        confirming = nil
        if ok then UI.SetStatus("Report withdrawn.") else UI.SetStatus(err or "Unable to withdraw report.") end
        updateList()
    end)
    reconcile = UI.Button(details, "Reconcile report", 15, 350, 148, 28, function()
        if not selectedID then return end
        editingID, confirming = selectedID, nil
        revoke:SetText("Withdraw report")
        editorError:SetText("")
        editor:Show()
        editorField:SetText(drafts[editingID] or "")
        editorField:SetFocus()
    end)
    jumpNote = UI.Button(details, "Read reconciliation", 15, 350, 148, 28, function()
        if reconTop then noteScroll:SetVerticalScroll(min(reconTop, noteScroll:GetVerticalScrollRange())) end
    end)
    editor = UI.Panel(details, 0, 0, 336, 392, "panel")
    editor:SetFrameLevel(details:GetFrameLevel() + 15)
    editor:EnableMouse(true)
    UI.Text(editor, "Reconcile report", 20, "ink", 15, 15, 305)
    UI.Text(editor, "The original report stays in the ledger with your reconciliation note.", 13, "dim", 15, 52, 302, 51)
    UI.Text(editor, "Reconciliation note", 14, "gold", 15, 110, 305)
    editorField = UI.Input(editor, 15, 137, 305, 137, 400, true)
    if editorField.SetMaxBytes then editorField:SetMaxBytes(400) end
    editorField:HookScript("OnTextChanged", function(self)
        if editingID then drafts[editingID] = self:GetText() end
    end)
    editorField:SetScript("OnEscapePressed", closeEditor)
    editorError = UI.Text(editor, "", 12, "error", 15, 289, 305, 48)
    UI.Button(editor, "Cancel", 15, 348, 91, 30, closeEditor)
    UI.Button(editor, "Save reconciliation", 117, 348, 203, 30, function()
        local id, note = editingID, editorField:GetText()
        if not id then return end
        if not note:find("%S") then
            editorError:SetText("Enter a reconciliation note.")
            editorField:SetFocus()
            return
        end
        local ok, err = D.Reconcile(id, note)
        if not ok then editorError:SetText(plain(err or "Unable to reconcile report.")) return end
        drafts[id] = nil
        closeEditor()
        updateList()
        if reconTop then noteScroll:SetVerticalScroll(min(reconTop, noteScroll:GetVerticalScrollRange())) end
        UI.SetStatus("Reconciliation saved to the guild ledger.")
    end, "primary")
    editor:Hide()
    emptyDetails = place(CreateFrame("Frame", nil, aside), aside, 1, 1, 336, 392)
    local seal = emptyDetails:CreateTexture(nil, "ARTWORK")
    seal:SetTexture(media .. "Seal")
    seal:SetSize(75, 75)
    seal:SetPoint("TOP", emptyDetails, "TOP", 0, -99)
    seal:SetAlpha(0.77)
    local title = UI.Text(emptyDetails, "Report details", 17, "ink", 15, 191, 306)
    title:SetJustifyH("CENTER")
    local desc = UI.Text(emptyDetails, "Select a report to read the note and see who filed it.", 12, "muted", 46, 222, 244, 44)
    desc:SetJustifyH("CENTER")
end

local nav = {
    {id="ledger", label="Guild ledger", title="Guild ledger", caption="Browse your guild's player reports."},
    {id="report", label="New report", title="New report", caption="Record an encounter for your guild."},
    {id="raid", label="Raid availability", title="Raid availability", caption="Your guild's weekly schedule, in realm time."},
    {id="history", label="Group history", title="Group history", caption="Your runs, loot, and guild discoveries."},
    {id="professions", label="Guild professions", title="Guild professions", caption="Find recipes and the guildmates who know them."},
    {id="stats", label="Guildy Stats", title="Guildy Stats", caption="Summons given and received."},
    {id="guild", label="Guild channel", title="Guild channel", caption="Manage your invite and categories."},
    {id="news", label="What's new", title="What's new", caption="The latest changes to your guild ledger."},
}
-- Tiny line icons remain legible at the game's lowest UI scales.
local function navGlyph(parent, id)
    local function line(x,y,w,h) return rect(parent, x, y, w, h, "gold") end
    if id == "ledger" then
        line(0,2,2,14) line(14,2,2,14) line(1,2,14,1)
        line(1,15,14,1) line(5,2,1,14) line(8,6,4,1) line(8,9,4,1)
    elseif id == "report" then
        line(1,2,9,1) line(1,2,1,14) line(2,15,12,1) line(13,11,1,5)
        for i=0,7 do line(6+i,10-i,3,2) end
        line(5,12,2,1)
    elseif id == "raid" then
        line(1,3,15,1) line(1,4,1,12) line(15,4,1,12) line(1,15,15,1)
        line(1,7,15,1) line(5,1,2,4) line(11,1,2,4) line(5,10,2,2) line(10,10,2,2)
    elseif id == "stats" then
        line(1,10,3,6) line(7,6,3,10) line(13,1,3,15)
    elseif id == "news" then
        line(1,1,14,1) line(1,1,1,15) line(14,1,1,15) line(1,15,14,1)
        line(4,4,8,2) line(4,8,8,1) line(4,11,6,1)
    else
        line(6,1,5,4) line(8,5,1,5) line(2,9,13,1)
        line(2,10,1,3) line(14,10,1,3) line(0,13,5,3) line(12,13,5,3)
    end
end
local function makeNav(rail, item, y)
    local b = place(CreateFrame("Button", nil, rail), rail, 7, y, 151, 39)
    b.bg = fill(b, "rail")
    b.bar = rect(b, 0, 4, 2, 31, "gold")
    local glyph = place(CreateFrame("Frame", nil, b), b, 12, 10, 18, 18)
    navGlyph(glyph, item.id)
    b.label = UI.Text(b, item.label, 13, "dim", 40, 0, 108, 39)
    b.label:SetJustifyV("MIDDLE")
    b:SetScript("OnEnter", function(self) if page ~= item.id then paint(self.bg,"panel") end end)
    b:SetScript("OnLeave", function(self) if page ~= item.id then paint(self.bg,"rail") end end)
    b:SetScript("OnClick", function() UI.ShowPage(item.id) end)
    tabs[item.id] = b
end
local function sizeToScreen()
    if win and UIParent:GetWidth() > 0 and UIParent:GetHeight() > 0 then
        win:SetScale(min(1, (UIParent:GetWidth() - 12) / 860, (UIParent:GetHeight() - 12) / 606))
    end
end
local function build()
    if win then return end
    win = CreateFrame("Frame", "IWillRememberYouWindow", UIParent)
    win:Hide()
    win:SetSize(860, 606)
    win:SetPoint("CENTER")
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    fill(win, "bg")
    outline(win, 860, 606, "brass")
    table.insert(UISpecialFrames, "IWillRememberYouWindow")
    local rail = place(CreateFrame("Frame", nil, win), win, 1, 1, 165, 604)
    fill(rail, "rail")
    rect(rail, 164, 0, 1, 604, "line")
    local seal = rail:CreateTexture(nil, "ARTWORK")
    seal:SetTexture(media .. "Seal")
    seal:SetPoint("TOPLEFT", rail, "TOPLEFT", 13, -20)
    seal:SetSize(51, 51)
    UI.Text(rail, "I Will", 17, "ink", 16, 82, 143)
    UI.Text(rail, "Remember You", 17, "gold", 16, 105, 145)
    UI.Text(rail, "(Forever)", 12, "dim", 16, 130, 143)
    local version = UI.Text(rail, "v" .. plain(A.Version), 11, "muted", 80, 131, 68)
    version:SetJustifyH("RIGHT")
    rect(rail, 16, 151, 132, 1, "line")
    for i, item in ipairs(nav) do makeNav(rail, item, 170 + (i - 1) * 44) end
    rect(rail, 16, 537, 132, 1, "line")
    UI.Text(rail, "YOUR GUILD", 10, "gold", 16, 550, 132)
    railGuild = UI.Text(rail, "", 12, "dim", 16, 569, 133, 31)

    local band = place(CreateFrame("Frame", nil, win), win, 166, 1, 693, 95)
    fill(band, "panel")
    local illustration = band:CreateTexture(nil, "ARTWORK")
    illustration:SetAllPoints()
    illustration:SetTexture(media .. "Header")
    rect(band, 0, 94, 693, 1, "brass")
    band:EnableMouse(true)
    band:RegisterForDrag("LeftButton")
    band:SetScript("OnDragStart", function() win:StartMoving() end)
    band:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)
    headerTitle = UI.Text(band, "", 27, "ink", 24, 21, 278)
    headerSub = UI.Text(band, "", 12, "dim", 25, 60, 277)
    local close = UI.Button(band, "X", 650, 11, 29, 26, function() win:Hide() end)
    tip(close, "Close", "You can also press Escape.")
    for _, item in ipairs(nav) do
        local p = place(CreateFrame("Frame", nil, win), win, 190, 108, 646, 458)
        p:Hide()
        pages[item.id] = p
    end
    buildLedger(pages.ledger)
    UI.BuildForms(pages.report, pages.guild)
    local bottom = place(CreateFrame("Frame", nil, win), win, 166, 578, 693, 27)
    fill(bottom, "rail")
    rect(bottom, 0, 0, 693, 1, "line")
    footDot = rect(bottom, 24, 12, 5, 5, "muted")
    footer = UI.Text(bottom, "", 11, "muted", 36, 7, 634)
    local elapsed = 0
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then elapsed = 0 refreshStatus() end
    end)
    win:SetScript("OnHide", function()
        closePicker() closeEditor() confirming = nil
        if A.WhatsNew then A.WhatsNew.WindowHidden() end
    end)
    win:SetScript("OnShow", sizeToScreen)
    win:RegisterEvent("DISPLAY_SIZE_CHANGED")
    win:RegisterEvent("UI_SCALE_CHANGED")
    win:SetScript("OnEvent", sizeToScreen)
    sizeToScreen()
end
function UI.Refresh()
    if not win or not win:IsShown() then return end
    local scope = (D.GuildKey() or "") .. "/" .. (D.Channel() or "")
    if scope ~= lastScope then
        lastScope = scope
        selectedID, confirming, catFilter, offset = nil, nil, nil, 0
        reviewNames, typeFilter, teammatesOnly, drafts = nil, nil, nil, {}
        closeEditor()
        closePicker()
        typePick:SetValue("All reports")
        teammatePick:SetValue("All players")
        categoryPick:SetValue(allFilter)
        setSearchText("")
        statusMessage = nil
    end
    if page == "ledger" then updateList() end
    if page == "raid" then UI.RefreshRaid(pages.raid) end
    if page == "history" and UI.RefreshHistory then UI.RefreshHistory(pages.history) end
    if page == "professions" and UI.RefreshProfessions then UI.RefreshProfessions(pages.professions) end
    if page == "stats" and UI.RefreshGuildyStats then UI.RefreshGuildyStats(pages.stats) end
    if page == "news" and UI.RefreshWhatsNew then UI.RefreshWhatsNew(pages.news) end
    if UI.RefreshForms then UI.RefreshForms(page, false) end
    refreshStatus()
end
function UI.IsOpen()
    return win ~= nil and win:IsShown()
end
function UI.IsPageShown(key)
    return UI.IsOpen() and page == key and pages[key] ~= nil and pages[key]:IsVisible()
end
function UI.ShowPage(key)
    build()
    if not pages[key] then return end
    closeEditor()
    closePicker()
    confirming, page = nil, key
    for _, item in ipairs(nav) do
        local active = item.id == key
        local tab = tabs[item.id]
        if active then
            pages[item.id]:Show()
            headerTitle:SetText(item.title)
            headerSub:SetText(item.caption)
            tab.bar:Show()
        else
            pages[item.id]:Hide()
            tab.bar:Hide()
        end
        paint(tab.bg, active and "selected" or "rail")
        tab.label:SetTextColor(rgb(active and "pale" or "dim"))
    end
    win:Show()
    UI.Refresh()
    if UI.RefreshForms then UI.RefreshForms(key, true) end
end
local function reviewPlayers(names)
    UI.ShowPage("ledger")
    catFilter, typeFilter, teammatesOnly, reviewNames = nil, nil, nil, names
    typePick:SetValue("All reports")
    teammatePick:SetValue("All players")
    categoryPick:SetValue(allFilter)
    setSearchText(#names == 1 and names[1] or "")
end
function UI.OpenPlayer(name)
    local player = D.FullName(name)
    if player then reviewPlayers({player}) end
end
function UI.OpenPartyReports(names)
    local players = {}
    for _, candidate in ipairs(names or {}) do
        local name = D.FullName(candidate)
        if name then
            local unique = true
            for _, other in ipairs(players) do
                if D.SameName(name, other) then unique = false break end
            end
            if unique then players[#players + 1] = name end
        end
    end
    if #players == 1 then UI.OpenPlayer(players[1])
    elseif #players > 1 then reviewPlayers(players) end
end
function UI.Open(subject)
    build()
    if subject ~= nil then
        UI.ShowPage("report")
        UI.SetReportSubject(subject)
    else
        UI.ShowPage((D.Channel() or not D.StorageWritable()) and "ledger" or "guild")
    end
end
function UI.Toggle()
    if win and win:IsShown() then win:Hide() else UI.Open() end
end
