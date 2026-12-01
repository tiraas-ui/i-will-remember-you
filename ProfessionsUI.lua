local _, A = ...
local UI, D, P = A.UI, A.Data, A.Professions
local root, search, profession, online, modeButton, status, range, blank, previous, following, detailTitle, detailBody, scroll
local recipeModePick, memberPick, cooldownPick, cooldownHint
local rows, matches, mode, onlyOnline, selectedProfession, pageIndex, selectedKey = {}, {}, "recipes", false, 0, 1
local recipeMode, selectedMember, onlyReady = "known", nil, false
local scope
local PAGE_SIZE = 6
local function plain(v) return tostring(v or ""):gsub("|", "||") end
local function place(f,p,x,y,w,h) f:SetPoint("TOPLEFT",p,"TOPLEFT",x,-y); f:SetSize(w,h); return f end
local function when(at)
    return at and date and date("%d %b %Y",at) or "Unknown"
end
local function snapshotTime(at)
    if not at then return "No cooldown snapshot shared." end
    local current=(GetServerTime and GetServerTime()) or time()
    local age=math.max(0,current-at)
    local elapsed=age<60 and "less than a minute ago" or age<3600 and (math.floor(age/60).."m ago")
        or age<86400 and (math.floor(age/3600).."h ago") or (math.floor(age/86400).."d ago")
    return "Snapshot "..(date and date("%d %b %Y %H:%M",at) or tostring(at)).." · "..elapsed
end
local function tooltip(self)
    if not self.item then return end
    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
    if self.item.outputID then GameTooltip:SetHyperlink("item:"..self.item.outputID)
    else GameTooltip:SetHyperlink("spell:"..self.item.id) end
    GameTooltip:Show()
end
local function detail(row)
    scroll:SetVerticalScroll(0)
    detailTitle.item = row and row.recipe
    if not row then
        detailTitle:SetText(mode == "recipes" and "Recipe details" or "Member professions")
        detailBody:SetText(mode == "recipes" and "Select a recipe to see its crafters and required materials."
            or "Select a guild member to see their shared professions.")
    elseif mode == "recipes" then
        local r, lines = row.recipe, {}
        detailTitle:SetText(plain(r.name))
        lines[#lines+1] = "|cffe2bc7c" .. plain(row.profession) .. "|r"
        if row.missingFor then lines[#lines+1]="Missing for "..plain(row.missingFor).." at their last scan." end
        if r.outputName then
            local quantity = r.quantityMin == r.quantityMax and tostring(r.quantityMin) or (r.quantityMin.."–"..r.quantityMax)
            lines[#lines+1] = "Produces " .. quantity .. " × " .. plain(r.outputName)
        end
        lines[#lines+1] = "\n|cffe2bc7cRequired materials|r"
        if #r.reagents == 0 then lines[#lines+1] = "No required materials listed." end
        for _, reagent in ipairs(r.reagents) do
            local options = {}
            for _, option in ipairs(reagent.options) do options[#options+1] = plain(option.name) end
            lines[#lines+1] = reagent.quantity .. " × " .. table.concat(options," or ")
        end
        lines[#lines+1] = "\n|cffe2bc7cGuild crafters ("..#row.crafters..")|r"
        if #row.crafters==0 then lines[#lines+1]="No shared crafter recorded for this recipe." end
        for _, crafter in ipairs(row.crafters) do
            lines[#lines+1] = plain(crafter.name) .. (crafter.online and "  |cff7dc9b3Online|r" or "  Offline")
            lines[#lines+1] = "Skill " .. crafter.rank .. "/" .. crafter.maxRank .. " · Scanned " .. when(crafter.at)
            local cooldown=crafter.cooldown or {state="unknown"}
            lines[#lines+1] = cooldown.state=="ready" and "|cff7dc9b3Off cooldown at snapshot|r"
                or cooldown.state=="cooldown" and "|cffe2bc7cOn cooldown at snapshot|r" or "Cooldown unknown"
            lines[#lines+1] = snapshotTime(cooldown.at)
        end
        lines[#lines+1] = "\nCooldowns are snapshots, not live timers. Open your profession to refresh your snapshot."
        lines[#lines+1] = "\nSkill 300 does not imply a recipe is learned. Materials on hand are not shared."
        detailBody:SetText(table.concat(lines,"\n"))
    else
        local lines = { row.online and "|cff7dc9b3Online|r" or "Offline" }
        detailTitle:SetText(plain(row.name))
        if #row.books == 0 then lines[#lines+1] = "\nNot shared yet.\nThis member needs the addon and your guild channel to share their professions." end
        for _, view in ipairs(row.books) do
            local b = view.manifest
            lines[#lines+1] = "\n|cffe2bc7c" .. plain(b.name) .. "|r  " .. b.rank .. "/" .. b.maxRank
            if b.rank<300 then lines[#lines+1]="Below skill 300; recipes are not shared."
            elseif b.scanned then
                local missing=0
                for _,state in pairs(view.states or {}) do if state==false then missing=missing+1 end end
                lines[#lines+1] = b.recipeCount .. " known · " .. missing .. " missing · " .. when(b.at)
                if b.version==1 then lines[#lines+1]="Older book; unlisted recipes remain unknown." end
            elseif P.IsGathering(b.professionID) then lines[#lines+1] = "Gathering skill; no recipe book scanned."
            else lines[#lines+1] = "Recipes not scanned yet." end
        end
        detailBody:SetText(table.concat(lines,"\n"))
    end
    local height = math.max(270, (detailBody.GetStringHeight and detailBody:GetStringHeight() or 270) + 10)
    detailBody:SetHeight(height)
    scroll:GetScrollChild():SetHeight(height)
    if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
end
local function draw()
    local pages = math.max(1,math.ceil(#matches/PAGE_SIZE))
    pageIndex = math.max(1,math.min(pageIndex,pages))
    local chosen
    for _, value in ipairs(matches) do if (value.key or value.name) == selectedKey then chosen=value break end end
    if not chosen then selectedKey=nil end
    for i, button in ipairs(rows) do
        local row = matches[(pageIndex-1)*PAGE_SIZE+i]
        button.value, button.item = row, row and row.recipe
        if row then
            button:Show()
            button:SetText(plain(row.recipe and row.recipe.name or row.name))
            button:GetFontString():SetTextColor(UI.Color((row.key or row.name)==selectedKey and "pale" or "ink"))
            if mode == "recipes" then
                local ready=0
                for _,crafter in ipairs(row.crafters) do if crafter.cooldown and crafter.cooldown.state=="ready" then ready=ready+1 end end
                button.sub:SetText(plain(row.profession).." · "..#row.crafters.." crafters · "..ready.." ready")
            else
                button.sub:SetText((row.online and "Online" or "Offline") .. " · " .. (#row.books==0 and "Not shared yet" or (#row.books.." professions")))
            end
        else button:Hide() end
    end
    if #matches == 0 then
        blank:SetText(not D.Channel() and "Join your guild channel to browse professions."
            or (mode=="recipes" and (onlyReady and "No crafters were off cooldown\nat their last snapshot."
                or ("No matching "..recipeMode.." recipes.\nOpen a profession at skill 300+ to scan it.")) or "No matching guild members."))
        blank:Show()
        range:SetText("0 results")
    else
        blank:Hide()
        range:SetText(((pageIndex-1)*PAGE_SIZE+1).."–"..math.min(pageIndex*PAGE_SIZE,#matches).." of "..#matches)
    end
    if pageIndex>1 then previous:Enable() else previous:Disable() end
    if pageIndex<pages then following:Enable() else following:Disable() end
    detail(chosen)
end
local function filter()
    if mode == "recipes" then matches = P.Search(search:GetText(),selectedProfession,onlyOnline,recipeMode,selectedMember,onlyReady)
    else
        matches = {}
        local term = search:GetText():lower():match("^%s*(.-)%s*$")
        for _, member in ipairs(P.Members()) do
            local text, professionMatch = member.name, selectedProfession==0
            for _, view in ipairs(member.books) do
                text=text.." "..view.manifest.name
                if view.manifest.professionID==selectedProfession then professionMatch=true end
            end
            if (not onlyOnline or member.online) and professionMatch and (term=="" or text:lower():find(term,1,true)) then matches[#matches+1]=member end
        end
    end
    if recipeModePick then
        if mode=="recipes" then recipeModePick:Show();memberPick:Show();cooldownPick:Show();cooldownHint:Show()
        else recipeModePick:Hide();memberPick:Hide();cooldownPick:Hide();cooldownHint:Hide() end
    end
    if status then
        local text=P.Status()
        if mode=="recipes" and recipeMode=="missing" and D.Channel() and not text:find("…",1,true) then
            local coverage=P.Coverage(selectedMember or D.Player(),selectedProfession)
            if coverage.scanned==0 then
                text=coverage.below>0 and "Below skill 300; missing recipes are unknown." or "Not scanned at skill 300. Missing recipes are unknown."
            else text=coverage.known.." known · "..coverage.missing.." missing · "..coverage.unknown.." unknown.\nNew catalog entries stay unknown until scanned." end
        end
        status:SetText(text)
    end
    draw()
end
local function build(page)
    root = place(CreateFrame("Frame",nil,page),page,0,0,646,458)
    UI.Text(root,"Find a recipe, crafter or material",11,"muted",0,0,345)
    search = UI.Input(root,0,18,350,31,120)
    UI.Text(root,"Profession",11,"muted",362,0,284)
    profession = UI.Pick(root,362,18,284,31,P.Choices,function(value)
        selectedProfession,pageIndex,selectedKey=value.id,1,nil
        profession:SetValue(value.name)
        filter()
    end,function(value) return value.name end)
    profession:SetValue("All professions")
    modeButton = UI.Button(root,"View guild members",0,59,150,28,function()
        mode=mode=="recipes" and "members" or "recipes"
        modeButton:SetText(mode=="recipes" and "View guild members" or "View recipes")
        pageIndex,selectedKey=1,nil
        filter()
    end)
    recipeModePick=UI.Pick(root,158,59,144,28,function() return {"Known recipes","Missing recipes"} end,function(value)
        recipeMode=value=="Missing recipes" and "missing" or "known"
        recipeModePick:SetValue(value)
        if recipeMode=="missing" and not selectedMember then selectedMember=D.Player();memberPick:SetValue(selectedMember or "Your character") end
        pageIndex,selectedKey=1,nil
        filter()
    end)
    recipeModePick:SetValue("Known recipes")
    memberPick=UI.Pick(root,310,59,166,28,function()
        local choices={}
        if recipeMode=="known" then choices[1]={label="All guild members"} end
        for _,member in ipairs(P.Members()) do choices[#choices+1]={name=member.name,label=member.name} end
        return choices
    end,function(value)
        selectedMember=value.name
        memberPick:SetValue(value.label)
        pageIndex,selectedKey=1,nil
        filter()
    end,function(value) return value.label end)
    memberPick:SetValue("All guild members")
    online = UI.Button(root,"All members",484,59,162,28,function()
        onlyOnline=not onlyOnline
        online:SetText(onlyOnline and "Online only" or "All members")
        pageIndex=1
        filter()
    end)
    cooldownPick=UI.Button(root,"All cooldowns",0,95,190,26,function()
        onlyReady=not onlyReady
        cooldownPick:SetText(onlyReady and "Ready at snapshot" or "All cooldowns")
        pageIndex,selectedKey=1,nil
        filter()
    end)
    cooldownHint=UI.Text(root,"Cooldowns reflect each crafter's last scan.",10,"muted",202,102,444)
    local list=UI.Panel(root,0,130,310,274,"panel")
    local panel=UI.Panel(root,322,130,324,274,"panel")
    for i=1,PAGE_SIZE do
        local button=UI.Button(list,"",5,5+(i-1)*42,300,39,function(self)
            if self.value then selectedKey=self.value.key or self.value.name; draw() end
        end)
        local text=button:GetFontString()
        text:ClearAllPoints(); text:SetPoint("TOPLEFT",button,"TOPLEFT",8,-3); text:SetSize(284,17); text:SetJustifyH("LEFT")
        button.sub=UI.Text(button,"",10,"muted",8,21,284)
        button:HookScript("OnEnter",tooltip)
        button:HookScript("OnLeave",function() GameTooltip:Hide() end)
        rows[i]=button
    end
    blank=UI.Text(list,"",13,"dim",18,100,274,100)
    blank:SetJustifyH("CENTER")
    detailTitle=UI.Button(panel,"Recipe details",9,7,306,34,function() end)
    detailTitle:GetFontString():SetJustifyH("LEFT")
    detailTitle:HookScript("OnEnter",tooltip)
    detailTitle:HookScript("OnLeave",function() GameTooltip:Hide() end)
    scroll=place(CreateFrame("ScrollFrame",nil,panel),panel,12,49,300,213)
    local body=CreateFrame("Frame",nil,scroll)
    body:SetSize(294,270); scroll:SetScrollChild(body)
    detailBody=UI.Text(body,"",11,"dim",0,0,291,270)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(self,delta)
        self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(),self:GetVerticalScroll()-delta*32)))
    end)
    previous=UI.Button(root,"<",0,411,31,27,function() pageIndex=pageIndex-1; draw() end)
    following=UI.Button(root,">",279,411,31,27,function() pageIndex=pageIndex+1; draw() end)
    range=UI.Text(root,"",11,"muted",40,418,230)
    range:SetJustifyH("CENTER")
    status=UI.Text(root,"",10,"muted",322,414,324,42)
    search:SetScript("OnTextChanged",function() pageIndex,selectedKey=1,nil; filter() end)
    page:RegisterEvent("GUILD_ROSTER_UPDATE")
    page:SetScript("OnEvent",function(self) if self:IsVisible() then filter() end end)
end
function UI.RefreshProfessions(page)
    if not root then build(page) end
    local current=(D.GuildKey() or "").."\031"..(D.Channel() or "").."\031"..(D.Player() or "")
    if current~=scope then
        scope,pageIndex,selectedKey,selectedProfession=current,1,nil,0
        recipeMode,selectedMember,onlyReady="known",nil,false
        cooldownPick:SetText("All cooldowns")
        recipeModePick:SetValue("Known recipes")
        memberPick:SetValue("All guild members")
        profession:SetValue("All professions")
        search:SetText("")
    end
    status:SetText(P.Status())
    filter()
end
