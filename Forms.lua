local _, A = ...
local UI, D = A.UI, A.Data
local R, G = {}, {}
local selectedCategory, pendingSubject
local reportType, categoryType = "negative", "negative"
local reportTypes = {
    { key = "negative", label = "Negative" },
    { key = "positive", label = "Positive" },
}
local lastGuild, lastChannel, knownContext
local switching, confirmingLeave
local unavailableMessage
local NOTE_BYTES = 400
local subjectClass, subjectRoles = "UNKNOWN", "000"
local classManual, rolesManual, identityGeneration = false, false, 0

local function subpage(parent, x, y, width, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, height)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    return f
end

local function visible(obj, show)
    if show then obj:Show() else obj:Hide() end
end

local function feedback(label, text, failed)
    if text == "" then
        local writable, reason = D.StorageWritable()
        if not writable then text, failed = reason, true end
    end
    label:SetText(text or "")
    label:SetTextColor(UI.Color(failed and "error" or "dim"))
end

local function allowWrite(label)
    local writable, reason = D.StorageWritable()
    if not writable then feedback(label, reason, true) end
    return writable
end

local function selectText(box)
    box:SetFocus()
    box:HighlightText()
end

local function hintWhenEmpty(box, text, width)
    local hint = UI.Text(box:GetParent(), text, 13, "muted", 9, 8, width)
    local function update()
        visible(hint, box:GetText() == "" and not box:HasFocus())
    end
    box:HookScript("OnTextChanged", update)
    box:HookScript("OnEditFocusGained", function() hint:Hide() end)
    box:HookScript("OnEditFocusLost", update)
    update()
end

local function drawIdentity(source)
    if not R.class then return end
    R.class:SetValue(A.ReportIdentity.ClassLabel(subjectClass))
    for i, box in ipairs(R.roles) do box:SetChecked(subjectRoles:sub(i, i) == "1") end
    R.identityHint:SetText(source or "Choose a class and roles, or look up the character's class.")
end

local function clearIdentity()
    identityGeneration = identityGeneration + 1
    subjectClass, subjectRoles, classManual, rolesManual = "UNKNOWN", "000", false, false
    drawIdentity()
end

local function fillIdentity()
    local info = A.ReportIdentity.Resolve(R.subject:GetText())
    if not classManual and info.classToken and info.classToken ~= "UNKNOWN" then subjectClass = info.classToken end
    if not rolesManual and info.roles and info.roles ~= "000" then subjectRoles = info.roles end
    drawIdentity(info.source ~= "Unknown" and ("Filled from " .. info.source) or nil)
end

local function setSubject(name)
    R.subject:SetText(name)
    fillIdentity()
end

local function lookUpClass()
    local generation, name = identityGeneration, R.subject:GetText()
    R.identityHint:SetText("Looking up the character's class...")
    local ok, status = A.ReportIdentity.RequestWho(name, function(_, info, result)
        if generation ~= identityGeneration or R.subject:GetText() ~= name then return end
        if info and not classManual then subjectClass = info.classToken or "UNKNOWN" end
        drawIdentity(info and (classManual and "Lookup complete; your class selection was kept." or "Class from /who. Choose roles yourself.")
            or "No exact /who result. Choose the class manually.")
    end)
    if not ok then
        local messages = {
            invalid = "Enter a full character name before looking up their class.",
            unavailable = "/who is unavailable here. Choose the class manually.",
            busy = "A /who lookup is already pending. Try again shortly.",
            cooldown = "Please wait before another /who lookup.",
            failed = "/who could not be sent. Choose the class manually.",
        }
        R.identityHint:SetText(messages[status] or "Class lookup unavailable. Choose it manually.")
    end
end

local function resetReport()
    if R.picker then R.picker:Hide() end
    R.subject:SetText("")
    clearIdentity()
    R.member:SetText(D.Player() or "")
    R.note:SetText("")
    reportType = "negative"
    R.type:SetValue(reportType)
    selectedCategory = nil
    R.category:SetValue("Select a category")
    feedback(R.status, "")
end

local function useTarget()
    local name, reason = A.ReportTarget()
    if not name then
        feedback(R.status, reason or "Select another player, or choose Recent teammates.", true)
        return
    end
    setSubject(name)
    R.subject:ClearFocus()
    feedback(R.status, "")
end

local function saveReport()
    if not allowWrite(R.status) then return end
    if not D.Channel() then
        UI.ShowPage("guild")
        return
    end
    if not selectedCategory then
        feedback(R.status, "Choose a category for this report.", true)
        return
    end
    fillIdentity()
    local ok, err = D.AddReport(R.subject:GetText(), R.member:GetText(), selectedCategory, R.note:GetText(), reportType, subjectClass, subjectRoles)
    if not ok then
        feedback(R.status, err, true)
        return
    end
    R.note:ClearFocus()
    resetReport()
    UI.ShowPage("ledger")
    UI.SetStatus("Report saved to the guild ledger.")
end

local function openTeammates(page)
    if not R.picker then
        local panel = UI.Panel(page, 0, 0, 646, 458, "panel")
        R.picker = panel
        panel:SetFrameLevel(page:GetFrameLevel() + 24)
        panel:EnableMouse(true)
        panel:EnableMouseWheel(true)
        UI.Text(panel, "Recent teammates", 20, "ink", 18, 14, 390)
        UI.Text(panel, "Search by character or instance", 13, "dim", 18, 54, 483)
        local search = UI.Input(panel, 18, 75, 610, 34, 96)
        local rows, matches, history = {}, {}, {}
        local active, offset = 1, 0
        local count = UI.Text(panel, "", 12, "muted", 180, 410, 286)
        count:SetJustifyH("CENTER")
        local empty = UI.Text(panel, "", 14, "dim", 58, 201, 530, 70)
        empty:SetJustifyH("CENTER")
        local prev, nextPage
        local function close()
            search:ClearFocus()
            panel:Hide()
        end
        local function selectRow(r)
            if not r then return end
            setSubject(r.name)
            feedback(R.status, "")
            close()
        end
        local function draw()
            for i, row in ipairs(rows) do
                local r = matches[offset + i]
                row.teammate = r
                if r then
                    row:SetText((r.name:gsub("|", "||")))
                    row:GetFontString():SetTextColor(UI.Color(active == offset + i and "pale" or "ink"))
                    row.marker:SetAlpha(active == offset + i and 1 or 0)
                    row.place:SetText(((r.instance or "Instance"):gsub("|", "||")))
                    row.when:SetText(r.at and date("%d %b %Y", r.at) or "")
                    row:Show()
                else row:Hide() end
            end
            local total = #matches
            if offset > 0 then prev:Enable() else prev:Disable() end
            if offset + #rows < total then nextPage:Enable() else nextPage:Disable() end
            if total == 0 then
                empty:SetText(#history == 0 and "Group with players in a dungeon or raid to see them here." or "No teammates match your search.")
                empty:Show()
                count:SetText("")
            else
                empty:Hide()
                count:SetText((offset + 1) .. " - " .. math.min(offset + #rows, total) .. " of " .. total)
            end
        end
        local function move(delta)
            if #matches == 0 then return end
            active = math.max(1, math.min(#matches, active + delta))
            offset = math.floor((active - 1) / #rows) * #rows
            draw()
        end
        local function filter()
            local needle = search:GetText():lower():match("^%s*(.-)%s*$")
            matches, active, offset = {}, 1, 0
            for _, r in ipairs(history) do
                if r.name:lower():find(needle, 1, true) or (r.instance or ""):lower():find(needle, 1, true) then
                    matches[#matches+1] = r
                end
            end
            draw()
        end
        UI.Button(panel, "Back to report", 471, 10, 157, 31, close)
        for i = 1, 5 do
            local row = UI.Button(panel, "", 18, 121 + (i - 1) * 52, 610, 49, function(self)
                selectRow(self.teammate)
            end)
            local label = row:GetFontString()
            label:ClearAllPoints()
            label:SetPoint("TOPLEFT", row, "TOPLEFT", 13, -6)
            label:SetSize(435, 20)
            label:SetJustifyH("LEFT")
            row.place = UI.Text(row, "", 12, "muted", 13, 26, 492)
            row.when = UI.Text(row, "", 11, "muted", 474, 10, 122)
            row.when:SetJustifyH("RIGHT")
            row.marker = row:CreateTexture(nil, "ARTWORK")
            row.marker:SetTexture("Interface\\Buttons\\WHITE8X8")
            row.marker:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
            row.marker:SetSize(3, 47)
            row.marker:SetVertexColor(UI.Color("gold"))
            rows[i] = row
        end
        prev = UI.Button(panel, "Previous", 18, 398, 134, 32, function() move(-#rows) end)
        nextPage = UI.Button(panel, "Next", 494, 398, 134, 32, function() move(#rows) end)
        panel:SetScript("OnMouseWheel", function(_, delta) move(delta > 0 and -#rows or #rows) end)
        search:HookScript("OnTextChanged", filter)
        search:SetScript("OnEnterPressed", function() selectRow(matches[active]) end)
        search:SetScript("OnEscapePressed", close)
        search:SetScript("OnArrowPressed", function(_, key)
            if key == "UP" then move(-1) elseif key == "DOWN" then move(1) end
        end)
        panel:SetScript("OnHide", function() search:ClearFocus() end)
        panel.open = function()
            history = {}
            local me = D.Player()
            for _, entry in ipairs(A.History.List()) do
                if entry.name and not D.SameName(entry.name, me) then history[#history+1] = entry end
            end
            panel:Show()
            search:SetText("")
            filter()
            search:SetFocus()
        end
    end
    R.picker.open()
end

local function buildReport(page)
    UI.Text(page, "Reported player", 14, "ink", 18, 14, 420)
    R.subject = UI.Input(page, 18, 38, 338, 34, 96)
    hintWhenEmpty(R.subject, "Full character name", 315)
    UI.Button(page, "Use target", 366, 38, 98, 34, useTarget)
    UI.Button(page, "Recent teammates", 474, 38, 154, 34, function() openTeammates(page) end)

    UI.Text(page, "Class", 12, "dim", 18, 84, 294)
    UI.Text(page, "Roles (none = Unknown)", 12, "dim", 334, 84, 294)
    R.class = UI.Pick(page, 18, 104, 200, 30, A.ReportIdentity.Classes, function(item)
        subjectClass, classManual = item.token, true
        drawIdentity("Your class selection will be saved with this report.")
    end, function(item) return item.label end)
    UI.Button(page, "Look up", 226, 104, 92, 30, lookUpClass)
    R.roles = {}
    local roleLabels, roleX, roleWidths = {"Tank", "Healer", "Damage"}, {334, 427, 527}, {88, 94, 101}
    for i, label in ipairs(roleLabels) do
        R.roles[i] = UI.Checkbox(page, label, roleX[i], 104, roleWidths[i], 30, function()
            local bits = {}
            for n, box in ipairs(R.roles) do bits[n] = box:GetChecked() and "1" or "0" end
            subjectRoles, rolesManual = table.concat(bits), true
            drawIdentity("Selected roles: " .. A.ReportIdentity.RolesLabel(subjectRoles))
        end)
    end
    R.identityHint = UI.Text(page, "", 11, "muted", 18, 138, 610, 16)
    R.subject:HookScript("OnTextChanged", clearIdentity)
    R.subject:HookScript("OnEditFocusLost", fillIdentity)
    page:HookScript("OnHide", function() identityGeneration = identityGeneration + 1 end)

    UI.Text(page, "Affected guild member", 14, "ink", 18, 158, 294)
    R.member = UI.Input(page, 18, 177, 294, 32, 96)
    UI.Text(page, "Reporting party", 14, "ink", 334, 158, 292)
    local reporterBox = UI.Panel(page, 334, 177, 294, 32, "panel")
    R.reporter = UI.Text(reporterBox, "", 14, "dim", 10, 6, 273, 21)

    UI.Text(page, "Report type", 14, "ink", 18, 223, 294)
    R.type = UI.Switch(page, 18, 244, 294, 32, reportTypes, function(key)
        if reportType == key then return end
        reportType, selectedCategory = key, nil
        R.category:SetValue("Select a category")
        feedback(R.status, "")
    end)
    UI.Text(page, "Category", 14, "ink", 334, 223, 140)
    UI.Button(page, "Manage categories", 480, 215, 148, 26, function()
        categoryType = reportType
        UI.ShowPage("guild")
    end)
    R.category = UI.Pick(page, 334, 244, 294, 32, function()
        return D.Categories(reportType)
    end, function(label)
        selectedCategory = label
        R.category:SetValue(label)
        feedback(R.status, "")
    end)
    UI.Text(page, "Report note", 14, "ink", 18, 294, 346)
    R.count = UI.Text(page, "0 / 400 bytes", 12, "muted", 425, 296, 201)
    R.count:SetJustifyH("RIGHT")
    R.note = UI.Input(page, 18, 315, 610, 77, NOTE_BYTES, true)
    if R.note.SetMaxBytes then R.note:SetMaxBytes(NOTE_BYTES) end
    R.note:HookScript("OnTextChanged", function(self)
        R.count:SetText(("%d / %d bytes"):format(#self:GetText(), NOTE_BYTES))
    end)

    R.status = UI.Text(page, "", 13, "dim", 18, 401, 425, 44)
    R.status:SetJustifyV("TOP")
    R.submit = UI.Button(page, "Save report", 462, 402, 166, 36, saveReport, "primary")
    R.subject:SetScript("OnTabPressed", function() selectText(R.member) end)
    R.member:SetScript("OnTabPressed", function() R.note:SetFocus() end)
    resetReport()
end

local function refreshGuild()
    local guild, name, reason = D.GuildKey()
    local code = D.Channel()
    local writable, storageReason = D.StorageWritable()
    if not writable then switching, confirmingLeave = false, false end
    visible(G.active, code and not switching)
    visible(G.setup, not code or switching)
    visible(G.cancelSwitch, code and switching)
    visible(G.newChannel, not code)
    visible(G.custom, code)
    visible(G.categoryPreview, not code)
    G.guildName:SetText(name or "No guild")
    G.inviteLabel:SetText(switching and "Switch guild channel" or "Join your guild channel")
    G.join:SetText(switching and "Switch channel" or "Join channel")
    G.join:SetEnabled(writable and guild ~= nil)
    G.useNote:SetEnabled(writable and guild ~= nil)
    G.create:SetEnabled(writable and guild ~= nil)
    G.switch:SetEnabled(writable)
    G.leave:SetEnabled(writable)
    G.add:SetEnabled(writable)
    if G.invite.SetEnabled then G.invite:SetEnabled(writable) end
    if G.categoryName.SetEnabled then G.categoryName:SetEnabled(writable) end
    if guild and unavailableMessage and G.status:GetText() == unavailableMessage then
        feedback(G.status, "")
    end
    unavailableMessage = reason

    if code then
        local display = A.FormatCode(code)
        if G.code:GetText() ~= display then G.code:SetText(display) end
        G.leave:SetText(confirmingLeave and "Confirm leave" or "Leave channel")
        G.type:SetValue(categoryType)
        local categories = D.Categories(categoryType)
        G.browse:SetValue(("View categories (%d)"):format(#categories))
    end
    if not writable then
        feedback(G.status, storageReason, true)
    elseif not guild then
        feedback(G.status, reason or "Waiting for your guild information.", false)
    end
end

local function finishJoin(code, created)
    if not allowWrite(G.status) then return end
    if created then code = A.GenerateCode() end
    local ok, err = D.Join(code)
    if not ok then
        feedback(G.status, err, true)
        return
    end
    switching, confirmingLeave = false, false
    G.invite:SetText("")
    G.invite:ClearFocus()
    refreshGuild()
    if created then
        selectText(G.code)
        feedback(G.status, "Channel created. Copy the selected code for your guild.", false)
    else
        feedback(G.status, "Channel joined. Reports sync when another member is online.", false)
    end
end

local function addCategory()
    if not allowWrite(G.status) then return end
    local ok, err = D.AddCategory(G.categoryName:GetText(), categoryType)
    if not ok then
        feedback(G.status, err, true)
        return
    end
    G.categoryName:SetText("")
    G.categoryName:ClearFocus()
    refreshGuild()
    feedback(G.status, "Category added to " .. categoryType .. " reports.", false)
end

local function buildGuild(page)
    G.status = UI.Text(page, "", 13, "dim", 18, 409, 607, 38)
    G.status:SetJustifyV("TOP")

    G.setup = subpage(page, 18, 15, 610, 205)
    G.inviteLabel = UI.Text(G.setup, "Join your guild channel", 19, "ink", 0, 0, 425)
    UI.Text(G.setup, "Paste an invite code, or select Use guild note.", 13, "dim", 0, 34, 596)
    G.invite = UI.Input(G.setup, 0, 63, 433, 35, 80)
    hintWhenEmpty(G.invite, "XXXX-XXXX-XXXX-XXXX", 400)
    G.join = UI.Button(G.setup, "Join channel", 444, 63, 166, 35, function()
        finishJoin(G.invite:GetText(), false)
    end, "primary")
    G.invite:SetScript("OnEnterPressed", function() finishJoin(G.invite:GetText(), false) end)
    G.useNote = UI.Button(G.setup, "Use guild note", 0, 103, 154, 26, function()
        if not allowWrite(G.status) then return end
        local code, reason = A.GuildChannelNote.Find()
        if not code then
            feedback(G.status, reason or "No valid code was found in a public note for a character surnamed Member.", true)
            return
        end
        G.invite:SetText(A.FormatCode(code))
        feedback(G.status, "Code loaded from a public guild note. Select " .. (switching and "Switch channel." or "Join channel."), false)
    end)
    G.newChannel = UI.Panel(G.setup, 0, 139, 610, 61)
    UI.Text(G.newChannel, "Start a new channel", 15, "ink", 14, 8, 350)
    UI.Text(G.newChannel, "Generate a new invite for your guild.", 12, "dim", 14, 34, 360)
    G.create = UI.Button(G.newChannel, "Create channel", 444, 13, 151, 35, function()
        finishJoin(nil, true)
    end)
    G.cancelSwitch = UI.Button(G.setup, "Cancel switch", 0, 139, 145, 32, function()
        switching = false
        G.invite:SetText("")
        feedback(G.status, "")
        refreshGuild()
    end)

    G.active = subpage(page, 18, 15, 610, 205)
    UI.Text(G.active, "Guild invite code", 19, "ink", 0, 0, 330)
    G.guildName = UI.Text(G.active, "", 13, "gold", 338, 4, 272)
    G.guildName:SetJustifyH("RIGHT")
    UI.Text(G.active, "Share this code with guildmates in Discord or another private message.", 13, "dim", 0, 34, 610)
    G.code = UI.Input(G.active, 0, 63, 433, 35, 80)
    G.code:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(A.FormatCode(D.Channel()))
            self:HighlightText()
        end
    end)
    UI.Button(G.active, "Select code", 444, 63, 166, 35, function()
        selectText(G.code)
        feedback(G.status, "Press Ctrl+C or Cmd+C to copy the selected invite code.", false)
    end, "primary")
    G.code:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    G.switch = UI.Button(G.active, "Switch channel", 0, 120, 147, 31, function()
        if not allowWrite(G.status) then return end
        switching, confirmingLeave = true, false
        feedback(G.status, "")
        refreshGuild()
        G.invite:SetFocus()
    end)
    G.leave = UI.Button(G.active, "Leave channel", 157, 120, 145, 31, function()
        if not allowWrite(G.status) then return end
        if not confirmingLeave then
            confirmingLeave = true
            refreshGuild()
            feedback(G.status, "Click Confirm leave to disconnect. Rejoin with this code to reopen the ledger.", false)
            return
        end
        local ok, err = D.Leave()
        confirmingLeave = false
        refreshGuild()
        feedback(G.status, ok and "You left the channel." or err, not ok)
    end)

    G.custom = UI.Panel(page, 18, 213, 610, 169)
    UI.Text(G.custom, "Guild categories", 18, "ink", 14, 12, 360)
    UI.Text(G.custom, "Category type", 12, "dim", 14, 41, 277)
    UI.Text(G.custom, "Existing categories", 12, "dim", 306, 41, 289)
    G.type = UI.Switch(G.custom, 14, 60, 277, 32, reportTypes, function(key)
        categoryType = key
        refreshGuild()
        feedback(G.status, "")
    end)
    G.browse = UI.Pick(G.custom, 306, 60, 289, 32, function()
        return D.Categories(categoryType)
    end, function(label)
        G.browse:SetValue(label)
    end)
    UI.Text(G.custom, "New category", 12, "dim", 14, 102, 395)
    G.categoryName = UI.Input(G.custom, 14, 121, 396, 33, 36)
    hintWhenEmpty(G.categoryName, "New category name", 369)
    if G.categoryName.SetMaxBytes then G.categoryName:SetMaxBytes(36) end
    G.add = UI.Button(G.custom, "Add category", 420, 121, 174, 33, addCategory)
    G.categoryName:SetScript("OnEnterPressed", addCategory)
    G.categoryPreview = UI.Panel(page, 18, 235, 610, 155)
    UI.Text(G.categoryPreview, "Report categories", 17, "ink", 14, 12, 562)
    UI.Text(G.categoryPreview, "Negative", 13, "error", 14, 48, 84)
    G.previewNegative = UI.Text(G.categoryPreview, "", 13, "dim", 111, 48, 485, 44)
    UI.Text(G.categoryPreview, "Positive", 13, "green", 14, 99, 84)
    G.previewPositive = UI.Text(G.categoryPreview, "", 13, "dim", 111, 99, 485, 44)
end

function UI.BuildForms(reportPage, guildPage)
    buildReport(reportPage)
    buildGuild(guildPage)
    UI.RefreshForms("guild", true)
    if pendingSubject then
        setSubject(pendingSubject)
        pendingSubject = nil
    end
end

function UI.SetReportSubject(name)
    if name == nil then return end
    if R.subject then setSubject(name) else pendingSubject = name end
end

function UI.RefreshForms(page, entering)
    if not G.active then return end
    if R.picker and (page ~= "report" or entering) then R.picker:Hide() end
    local guild, code = D.GuildKey(), D.Channel()
    if knownContext and ((lastGuild and lastGuild ~= guild) or (lastChannel and lastChannel ~= code)) then
        resetReport()
        switching, confirmingLeave = false, false
        G.invite:SetText("")
        G.categoryName:SetText("")
        categoryType = "negative"
        G.code:SetText("")
        feedback(G.status, "")
    end
    lastGuild, lastChannel, knownContext = guild, code, true
    if page == "report" then
        local writable, reason = D.StorageWritable()
        R.reporter:SetText(D.Player() or "")
        R.submit:SetText(code and "Save report" or "Set up channel")
        R.submit:SetEnabled(writable)
        if not writable then
            feedback(R.status, reason, true)
        elseif entering or R.status:GetText() == "" then
            feedback(R.status, code and "The note will be visible to this guild channel." or
                "Join your guild channel before saving this report.", false)
        end
    elseif page == "guild" then
        if entering then
            switching, confirmingLeave = false, false
            feedback(G.status, "")
        end
        if not code then
            G.previewNegative:SetText(table.concat(D.Categories("negative"), "  /  "))
            G.previewPositive:SetText(table.concat(D.Categories("positive"), "  /  "))
        end
        refreshGuild()
    end
end
