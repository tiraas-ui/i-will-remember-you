local _, A = ...
local UI, R, L, D = A.UI, A.Runs, A.Loot, A.Data
local root, search, count, detail, empty, prev, nextPage, memberPick, modePick, scopePick, outcomePick, datePick, qualityPick, slotPick
local rows, actions = {}, {}
local tab, pageIndex, selected, filterRun, shared, mode, outcome = "runs", 1, nil, nil, true, "run", "All runs"
local dateRange, minimumQuality, slot, PAGE = "All dates", 2, "ALL", 5
local matches, member, confirming = {}, nil, nil
local refresh
local function plain(s) return tostring(s or ""):gsub("|","||") end
local function when(at) return date and date("%d %b %Y %H:%M",at) or tostring(at) end
local qualityColors={
    [0]={.62,.62,.62},[1]={1,1,1},[2]={.12,1,0},[3]={0,.44,.87},[4]={.64,.21,.93},
    [5]={1,.5,0},[6]={.9,.8,.5},[7]={0,.8,1},[8]={0,.8,1},
}
local function readable(value) return not (issecretvalue and issecretvalue(value)) end
local function colorComponent(value) return readable(value) and type(value)=="number" and value>=0 and value<=1 end
local function qualityColor(quality)
    if not readable(quality) or type(quality)~="number" then return UI.Color("ink") end
    if type(GetItemQualityColor)=="function" then
        local ok,r,g,b=pcall(GetItemQualityColor,quality)
        if ok and colorComponent(r) and colorComponent(g) and colorComponent(b) then return r,g,b end
    end
    local color=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if type(color)=="table" and colorComponent(color.r) and colorComponent(color.g) and colorComponent(color.b) then
        return color.r,color.g,color.b
    end
    color=qualityColors[quality]
    if color then return unpack(color) end
    return UI.Color("ink")
end
local function levelText(metadata)
    local item=metadata.itemLevel~=nil and tostring(metadata.itemLevel) or "Unknown"
    local required=metadata.requiredLevel==0 and "No level requirement"
        or ("Required level "..(metadata.requiredLevel~=nil and tostring(metadata.requiredLevel) or "Unknown"))
    return "Item level "..item.."  ·  "..required.."  ·  "..plain(metadata.slotLabel or "Unknown slot")
end
local function anchorText(text,row,x,y,width,height)
    text:ClearAllPoints();text:SetPoint("TOPLEFT",row,"TOPLEFT",x,-y);text:SetSize(width,height)
end
local function since()
    local days=({["Last 7 days"]=7,["Last 30 days"]=30,["Last 90 days"]=90})[dateRange]
    return days and ((GetServerTime and GetServerTime() or time())-days*86400) or nil
end
local function difficulty(id)
    local name=GetDifficultyInfo and GetDifficultyInfo(id)
    if issecretvalue and issecretvalue(name) then name=nil end
    return type(name)=="string" and name or ("Difficulty "..tostring(id))
end
local function members(r)
    local names={}
    for _, m in pairs(r and r.members or {}) do names[#names+1]=m.name end
    table.sort(names)
    return names
end
local function tooltip(self)
    local entry=self.entry
    if not entry or not GameTooltip then return end
    GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
    if tab=="runs" then
        GameTooltip:AddLine(plain(entry.instance),1,.83,.52)
        GameTooltip:AddLine(when(entry.startedAt).."  ·  "..R.Status(entry),.8,.83,.88)
        for _,name in ipairs(members(entry)) do
            local m=entry.members[name:lower()]
            GameTooltip:AddLine(plain(name)..(m and m.level and ("  ·  Level "..m.level) or ""),.85,.87,.91)
        end
        for _, e in pairs(entry.encounters) do GameTooltip:AddLine("Observed: "..plain(e.name),.45,.8,.65) end
        if not entry.required then GameTooltip:AddLine("Required boss roster unavailable; completion can be marked manually.",.7,.73,.8,true) end
        if not entry.sharedID then GameTooltip:AddLine("Guild statistics excluded: shared run identity not confirmed.",.8,.65,.45,true) end
    elseif tab=="loot" then
        local ok=pcall(GameTooltip.SetHyperlink,GameTooltip,entry.receipt.link)
        if not ok then GameTooltip:AddLine(plain(entry.receipt.name),1,1,1) end
        GameTooltip:AddLine(plain(entry.receipt.recipient).." ×"..entry.receipt.quantity,1,1,1)
        local source=entry.receipt.source and entry.run.sources[entry.receipt.source]
        GameTooltip:AddLine(source and ("Source: "..plain(source.name)) or "Exact loot source unknown",.7,.73,.8)
    else
        local ok=pcall(GameTooltip.SetHyperlink,GameTooltip,entry.item.link)
        if not ok then GameTooltip:AddLine(plain(entry.item.name),1,1,1) end
        GameTooltip:AddLine(plain(entry.source).."  ·  "..plain(entry.instance),.85,.87,.91)
        GameTooltip:AddLine("Seen in "..entry.seen.." of "..entry.total.." recorded "..(mode=="run" and "runs" or "kills"),1,.83,.52)
        GameTooltip:AddLine("Observed frequency. Missing loot messages and partial visibility can lower it; this is not the game's drop probability.",.7,.73,.8,true)
    end
    GameTooltip:Show()
end
local function setTab(value)
    tab,pageIndex,selected,confirming,member=value,1,nil,nil,nil
    if value~="loot" then filterRun=nil end
    if search then search:SetText("") end
    refresh()
end
local function buttonState(button,on) if on then button:Enable() else button:Disable() end end
local function render()
    local perPage=tab=="loot" and 4 or PAGE
    local maximum=math.max(1,math.ceil(#matches/perPage))
    pageIndex=math.max(1,math.min(pageIndex,maximum))
    for i,row in ipairs(rows) do
        local entry=i<=perPage and matches[(pageIndex-1)*perPage+i] or nil
        row.entry=entry
        local height=tab=="loot" and 51 or 41
        row:ClearAllPoints();row:SetPoint("TOPLEFT",row:GetParent(),"TOPLEFT",2,-(2+(i-1)*(height+2)));row:SetSize(642,height)
        row.icon:SetTexture(nil);row.icon:Hide();row.meta:SetText("");row.meta:Hide();row.selection:Hide()
        anchorText(row.title,row,9,4,620,18)
        anchorText(row.sub,row,9,23,620,14)
        row.title:SetTextColor(UI.Color(entry==selected and "gold" or "ink"))
        if entry then
            row:Show()
            if tab=="runs" then
                row.title:SetText(plain(entry.instance).."  ·  "..R.Status(entry))
                row.sub:SetText(when(entry.startedAt).."  ·  "..#members(entry).." players  ·  "..math.floor((entry.seconds or 0)/60).." min")
            elseif tab=="loot" then
                local r=entry.receipt
                local metadata=entry.metadata or {}
                row.icon:SetTexture(metadata.icon or "Interface\\Icons\\INV_Misc_QuestionMark");row.icon:Show()
                anchorText(row.title,row,51,3,579,17)
                anchorText(row.sub,row,51,20,579,13)
                row.title:SetText(plain(r.name).." ×"..r.quantity)
                row.title:SetTextColor(qualityColor(metadata.quality or r.quality))
                row.sub:SetText(plain(r.recipient).."  ·  "..plain(entry.run.instance).."  ·  "..when(r.at))
                row.meta:SetText(levelText(metadata));row.meta:Show()
                if entry==selected then row.selection:Show() end
            else
                row.title:SetText(plain(entry.item.name).."  ·  "..string.format("%.1f%%",entry.percent).."  ("..entry.seen.."/"..entry.total..")")
                row.sub:SetText(plain(entry.source).."  ·  "..plain(difficulty(entry.difficultyID)).."  ·  "..
                    (mode=="run" and "runs" or "kills").."  ·  "..entry.gaps.." with gaps")
            end
        else row:Hide() end
    end
    empty:SetText(tab=="runs" and "No runs match. Enter a dungeon or raid to start recording." or
        (tab=="loot" and "No green-or-better loot receipts match." or "No observed items match this view yet."))
    if #matches==0 then empty:Show() else empty:Hide() end
    count:SetText(#matches==0 and "0 results" or ((pageIndex-1)*perPage+1).."–"..math.min(pageIndex*perPage,#matches).." of "..#matches)
    buttonState(prev,pageIndex>1); buttonState(nextPage,pageIndex<maximum)
    for _,button in pairs(actions) do button:Hide() end
    memberPick:Hide(); modePick:Hide(); scopePick:Hide(); outcomePick:Hide(); qualityPick:Hide(); slotPick:Hide()
    datePick:SetValue(dateRange)
    if tab=="runs" then
        outcomePick:Show()
        local r=selected
        actions.clear:SetText(confirming=="clear" and "Confirm clear history" or "Clear history")
        detail:SetText(r and (plain(r.instance).."  ·  "..R.Status(r).."\n"..
            (r.gaps and "Observation gaps; history resumes across visits. " or "").."Hover the run for players and bosses.") or
            "Personal history stays until you delete it. Old teammate entries cannot reconstruct earlier runs.")
        if not r then actions.new:Show(); actions.clear:Show() end
        if r then
            actions.complete:Show(); actions.delete:Show(); actions.loot:Show(); memberPick:Show()
            actions.complete:SetText(r.manualComplete and "Undo manual" or "Mark completed")
            actions.delete:SetText(confirming==r.id and "Confirm delete" or "Delete run")
            memberPick:SetValue(member or "Choose player")
            if member then actions.report:Show() end
        end
    elseif tab=="loot" then
        qualityPick:Show(); slotPick:Show()
        actions.all:Show()
        detail:SetText("Actual item receipts for you and observed party/raid players. Green and higher; hover for item details.\n"..
            (filterRun and "Showing one run. Use All loot to remove the run filter." or "Recipient names stay in your personal history."))
    else
        modePick:Show(); scopePick:Show(); outcomePick:Show(); qualityPick:Show()
        modePick:SetValue(mode=="run" and "Per recorded run" or "Per recorded source")
        scopePick:SetValue(shared and "Guild observations" or "My observations")
        detail:SetText("Observed frequencies, not official drop probabilities. Each item counts once per recorded kill or run.\n"..
            "Source figures require a known source and recorded kill. Missing observations can lower these figures.")
    end
    for _,button in pairs(actions) do if button:IsShown() then buttonState(button,D.StorageWritable()) end end
end
refresh=function()
    if not root then return end
    local query=search:GetText()
    if tab=="runs" then
        matches={}
        for _,r in ipairs(R.List(query)) do
            local complete=r.autoComplete or r.manualComplete
            if (not since() or r.startedAt>=since()) and
                (outcome=="All runs" or (outcome=="Completed" and complete) or (outcome=="Unconfirmed" and not complete)) then matches[#matches+1]=r end
        end
    elseif tab=="loot" then matches=L.Receipts(query,filterRun,minimumQuality,since(),slot)
    else matches=L.Items(query,shared,mode,{since=since(),minimumQuality=minimumQuality,outcome=outcome}) end
    if selected then
        local found=false
        for _,r in ipairs(matches) do if r==selected then found=true break end end
        if not found then selected,member=nil,nil end
    end
    render()
end
local function build(page)
    root=CreateFrame("Frame",nil,page); root:SetAllPoints(page)
    UI.Button(root,"Runs",0,0,112,30,function() setTab("runs") end)
    UI.Button(root,"Loot history",120,0,126,30,function() setTab("loot") end)
    UI.Button(root,"Item statistics",254,0,142,30,function() setTab("items") end)
    search=UI.Input(root,0,40,392,30,120)
    outcomePick=UI.Pick(root,428,76,218,26,function() return {"All runs","Completed","Unconfirmed"} end,
        function(value) outcome=value; outcomePick:SetValue(value); pageIndex=1; refresh() end)
    outcomePick:SetValue(outcome)
    modePick=UI.Pick(root,404,40,242,30,function() return {"Per recorded run","Per recorded source"} end,
        function(value) mode=value=="Per recorded run" and "run" or "source"; pageIndex=1; refresh() end)
    scopePick=UI.Pick(root,404,0,242,30,function() return {"My observations","Guild observations"} end,
        function(value) shared=value=="Guild observations"; pageIndex=1; refresh() end)
    datePick=UI.Pick(root,0,76,206,26,function() return {"All dates","Last 7 days","Last 30 days","Last 90 days"} end,
        function(value) dateRange=value; pageIndex=1; refresh() end)
    qualityPick=UI.Pick(root,214,76,206,26,function() return {"Green and higher","Blue and higher","Epic and higher"} end,
        function(value) minimumQuality=({["Green and higher"]=2,["Blue and higher"]=3,["Epic and higher"]=4})[value]; qualityPick:SetValue(value); pageIndex=1; refresh() end)
    qualityPick:SetValue("Green and higher")
    slotPick=UI.Pick(root,428,76,218,26,function() return L.SlotChoices() end,function(value)
        slot=value.value;slotPick:SetValue(value.label);pageIndex=1;selected=nil;refresh()
    end,function(value) return value.label end)
    slotPick:SetValue("All slots")
    local panel=UI.Panel(root,0,112,646,218,"panel")
    for i=1,PAGE do
        local row=UI.Button(panel,"",2,2+(i-1)*43,642,41,function(self)
            selected,member,confirming=selected==self.entry and nil or self.entry,nil,nil
            render()
        end)
        row.title=UI.Text(row,"",12,"ink",9,4,620,18)
        row.sub=UI.Text(row,"",10,"muted",9,23,620,14)
        row.meta=UI.Text(row,"",10,"dim",51,35,579,13)
        row.icon=row:CreateTexture(nil,"ARTWORK")
        row.icon:SetPoint("TOPLEFT",row,"TOPLEFT",9,-8);row.icon:SetSize(34,34);row.icon:Hide()
        row.selection=row:CreateTexture(nil,"OVERLAY")
        row.selection:SetPoint("TOPLEFT",row,"TOPLEFT",0,-1);row.selection:SetSize(3,49)
        row.selection:SetColorTexture(UI.Color("gold"));row.selection:Hide()
        row:HookScript("OnEnter",tooltip)
        row:HookScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        rows[i]=row
    end
    empty=UI.Text(panel,"",13,"dim",30,105,586,55); empty:SetJustifyH("CENTER")
    prev=UI.Button(root,"<",0,345,31,25,function() pageIndex=pageIndex-1; render() end)
    nextPage=UI.Button(root,">",615,345,31,25,function() pageIndex=pageIndex+1; render() end)
    count=UI.Text(root,"",11,"muted",40,351,565,18); count:SetJustifyH("CENTER")
    detail=UI.Text(root,"",10,"dim",0,378,646,35)
    actions.complete=UI.Button(root,"Mark completed",0,421,126,29,function()
        if selected then R.SetManual(selected.id,not selected.manualComplete); refresh() end
    end)
    actions.loot=UI.Button(root,"Run loot",134,421,77,29,function()
        if selected then filterRun=selected.id; setTab("loot") end
    end)
    actions.delete=UI.Button(root,"Delete run",219,421,111,29,function()
        if not selected then return end
        if confirming==selected.id then R.Delete(selected.id); selected=nil; confirming=nil; refresh()
        else confirming=selected.id; render() end
    end)
    memberPick=UI.Pick(root,338,421,184,29,function() return members(selected) end,function(value) member=value; render() end)
    actions.report=UI.Button(root,"Report",530,421,116,29,function() if member then UI.Open(member) end end)
    actions.new=UI.Button(root,"Start new run",338,421,142,29,function() R.NewRun(); selected=nil; refresh() end)
    actions.clear=UI.Button(root,"Clear history",488,421,158,29,function()
        if confirming=="clear" then R.Clear(); selected=nil; confirming=nil; actions.clear:SetText("Clear history"); refresh()
        else confirming="clear"; actions.clear:SetText("Confirm clear history") end
    end)
    actions.all=UI.Button(root,"All loot",0,421,112,29,function() filterRun=nil; pageIndex=1; refresh() end)
    search:SetScript("OnTextChanged",function() pageIndex=1; selected=nil; confirming=nil; refresh() end)
    search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel",function(_,delta) pageIndex=pageIndex+(delta>0 and -1 or 1); render() end)
end
function UI.RefreshHistory(page)
    if not root then build(page) end
    refresh()
end
