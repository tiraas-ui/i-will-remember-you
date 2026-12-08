-- Full TOC integration with native-frame doubles; no live game or network needed.
-- lua tests/addon_smoke.lua [addon-directory]
local base = ((arg or {})[1] or ".") .. "/"
local checks = 0
local function check(v, message) assert(v,message); checks=checks+1 end
local function copy(v) if type(v)~="table" then return v end local t={} for k,x in pairs(v) do t[k]=copy(x) end return t end
local function world(saved,options)
    local w={clock=0,at=1795950000,guild="Test Guild",name="Alice Ember",frames={},timers={},roster={"Alice Ember","Bob Hey"},publicNotes={},officerNotes={},online={},units={},inside=false}
    for key,value in pairs(options or {}) do w[key]=copy(value) end
    local env=setmetatable({}, {__index=_G})
    local methods={}
    local function frame(kind,name,parent)
        local f=setmetatable({kind=kind,name=name,parent=parent,shown=true,width=100,height=100,text="",scripts={},events={},children={},enabled=true,checked=false,scroll=0}, {__index=function(_,k)
            if methods[k] then return methods[k] end
            if k:match("^Set") or k:match("^Clear") or k:match("^Enable") or k:match("^RegisterFor") or k:match("^Stop") or k:match("^Start") then return function() end end
            if k:match("^[A-Z]") then error("Unimplemented native frame method: "..k) end
        end})
        if parent then parent.children[#parent.children+1]=f end
        w.frames[#w.frames+1]=f
        if name then env[name]=f end
        return f
    end
    function methods:GetName() return self.name end
    function methods:GetParent() return self.parent end
    function methods:SetParent(p) self.parent=p end
    function methods:SetPoint(point,p,relative,x,y) self.x,self.y=x or 0,y or 0 end
    function methods:SetSize(a,b) self.width,self.height=a,b end
    function methods:SetWidth(v) self.width=v end
    function methods:SetHeight(v) self.height=v end
    function methods:GetWidth() return self.width end
    function methods:GetHeight() return self.height end
    function methods:GetSize() return self.width,self.height end
    function methods:GetCenter() return 500,500 end
    function methods:GetTop() return 700 end
    function methods:GetBottom() return 100 end
    function methods:GetLeft() return 100 end
    function methods:GetRight() return 960 end
    function methods:GetEffectiveScale() return 1 end
    function methods:GetFrameLevel() return self.level or 1 end
    function methods:SetFrameLevel(v) self.level=v end
    function methods:SetAllPoints(other) other=other or self.parent; if other then self.width,self.height=other.width,other.height end end
    function methods:SetScript(event,fn) self.scripts[event]=fn end
    function methods:GetScript(event) return self.scripts[event] end
    function methods:HookScript(event,fn) local old=self.scripts[event];self.scripts[event]=function(...) if old then old(...) end fn(...) end end
    function methods:RegisterEvent(event) self.events[event]=true end
    function methods:UnregisterEvent(event) self.events[event]=nil end
    function methods:IsEventRegistered(event) return self.events[event] end
    function methods:Show() local old=self.shown;self.shown=true;if not old and self.scripts.OnShow then self.scripts.OnShow(self) end end
    function methods:Hide() local old=self.shown;self.shown=false;if old and self.scripts.OnHide then self.scripts.OnHide(self) end end
    function methods:IsShown() return self.shown end
    function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function methods:SetText(v) self.text=tostring(v or "");if self.font then self.font:SetText(v) end;if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self,false) end end
    function methods:GetText() return self.text end
    function methods:GetStringHeight() return math.max(16,math.ceil(#self.text/math.max(1,(self.width or 300)/6))*14) end
    function methods:GetStringWidth() return #self.text*6 end
    function methods:SetFormattedText(fmt,...) self:SetText(string.format(fmt,...)) end
    function methods:SetFontString(f) self.font=f end
    function methods:GetFontString() return self.font end
    function methods:SetFont(path,size) self.fontSize=size end
    function methods:GetFont() return "font",self.fontSize or 12,"" end
    function methods:SetTexture(value) self.texture=value end
    function methods:GetTexture() return self.texture end
    function methods:SetTextColor(r,g,b,a) self.textColor={r,g,b,a or 1} end
    function methods:GetTextColor() return unpack(self.textColor or {1,1,1,1}) end
    function methods:SetVertexColor(r,g,b,a) self.vertexColor={r,g,b,a or 1} end
    function methods:GetVertexColor() return unpack(self.vertexColor or {1,1,1,1}) end
    function methods:SetFocus() self.focus=true;if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end end
    function methods:ClearFocus() if self.focus then self.focus=false;if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end end end
    function methods:HasFocus() return self.focus end
    function methods:HighlightText() end
    function methods:Enable() self.enabled=true;if self.scripts.OnEnable then self.scripts.OnEnable(self) end end
    function methods:Disable() self.enabled=false;if self.scripts.OnDisable then self.scripts.OnDisable(self) end end
    function methods:IsEnabled() return self.enabled end
    function methods:SetEnabled(value) if value then self:Enable() else self:Disable() end end
    function methods:SetChecked(value) self.checked=not not value end
    function methods:GetChecked() return self.checked end
    function methods:Click(button)
        if not self.enabled then return end
        if self.kind=="CheckButton" then self.checked=not self.checked end
        if self.scripts.OnClick then self.scripts.OnClick(self,button or "LeftButton") end
    end
    function methods:CreateTexture(name) return frame("Texture",name,self) end
    function methods:CreateFontString(name) return frame("FontString",name,self) end
    function methods:SetHighlightTexture() self.highlight=frame("Texture",nil,self) end
    function methods:GetHighlightTexture() return self.highlight end
    function methods:SetScrollChild(v) self.scrollChild=v end
    function methods:GetScrollChild() return self.scrollChild end
    function methods:SetVerticalScroll(v) self.scroll=v end
    function methods:GetVerticalScroll() return self.scroll end
    function methods:GetVerticalScrollRange() return math.max(0,(self.scrollChild and self.scrollChild.height or 0)-self.height) end
    function methods:UpdateScrollChildRect() end
    function methods:IsForbidden() return false end
    function methods:AddLine(text) self.lines=self.lines or {};self.lines[#self.lines+1]=text end
    function methods:SetOwner(owner) self.owner=owner;self.lines={} end
    function methods:AddDoubleLine() end
    function methods:NumLines() return 0 end
    function methods:SetAttribute(k,v) self.attributes=self.attributes or {};self.attributes[k]=v end
    function methods:GetAttribute(k) return self.attributes and self.attributes[k] end
    env.CreateFrame=frame
    env.UIParent=frame("Frame","UIParent");env.UIParent:SetSize(1920,1080)
    env.Minimap=frame("Frame","Minimap",env.UIParent)
    env.WorldMapFrame=frame("Frame","WorldMapFrame",env.UIParent)
    env.GameTooltip=frame("GameTooltip","GameTooltip",env.UIParent)
    env.IWillRememberYouDB=copy(saved)
    env.SlashCmdList={};env.UISpecialFrames={}
    env.GetBuildInfo=function() return "1.60.1","00000","",16001 end
    env.GetLocale=function() return "enUS" end
    env.GetCurrentRegion=function() return 3 end
    env.GetRealmName=function() return "Evergreen" end
    env.GetNormalizedRealmName=env.GetRealmName
    env.GetRealmID=function() return 12 end
    env.UnitGUID=function(unit) if unit=="player" then return "Player-12-00000001" end end
    env.UnitName=function(unit) if unit=="player" then return w.name end;return w.units[unit] and w.units[unit].name end
    env.UnitClass=function(unit) local u=w.units[unit];return u and u.className or "Priest",u and u.classToken or "PRIEST" end
    env.UnitGroupRolesAssigned=function(unit) return w.units[unit] and w.units[unit].role or "NONE" end
    env.UnitLevel=function() return 60 end
    env.UnitFactionGroup=function() return "Alliance" end
    env.UnitIsPlayer=function(unit) return unit=="player" or w.units[unit]~=nil end
    env.UnitIsUnit=function(a,b) return a==b end
    env.UnitIsConnected=function(unit) return unit=="player" or w.units[unit]~=nil end
    env.UnitIsVisible=env.UnitIsConnected
    env.IsInGuild=function() return w.guild~=nil end
    env.GetGuildInfo=function() return w.guild,"Member",1,"Evergreen" end
    env.GetNumGuildMembers=function() return #w.roster end
    env.GetGuildRosterInfo=function(i) return w.roster[i],"Member",1,60,"Priest","",w.publicNotes[i] or "",w.officerNotes[i] or "",w.online[i]==true or i==1,0,"PRIEST" end
    env.C_GuildInfo={GuildRoster=function() w.rosterRequests=(w.rosterRequests or 0)+1 end}
    env.IsInGroup=function() return w.inside end
    env.IsInRaid=function() return false end
    env.IsInInstance=function() return w.inside,w.inside and "party" or "none" end
    env.GetInstanceInfo=function() return w.inside and "Test Dungeon" or "Evergreen",w.inside and "party" or "none",1,"Normal",5,false,false,w.inside and 36 or 0 end
    env.GetServerTime=function() return w.at+math.floor(w.clock) end
    env.time=env.GetServerTime;env.date=os.date;env.GetTime=function() return w.clock end
    env.InCombatLockdown=function() return w.combat==true end
    env.C_AddOns={GetAddOnMetadata=function(_,key) return key=="Version" and (w.addonVersion or "1.7.0") or nil end}
    env.C_Timer={After=function(seconds,fn) w.timers[#w.timers+1]={at=w.clock+seconds,fn=fn} end}
    env.GetNumGroupMembers=function() return w.inside and 1 or 0 end
    env.GetNumSubgroupMembers=function() return 0 end
    env.GetMoney=function() return 0 end
    env.print=function() end
    env._G=env
    local ns={}
    local toc=assert(io.open(base.."IWillRememberYou.toc","r"))
    for line in toc:lines() do
        line=line:gsub("\r","")
        w.tocVersion=line:match("^## Version: (.+)$") or w.tocVersion
        if line:match("%.lua$") then
            local chunk,err=loadfile(base..line)
            assert(chunk,"TOC load failed for "..line..": "..tostring(err))
            setfenv(chunk,env)("IWillRememberYou",ns)
        end
    end
    toc:close()
    function w:Event(event,...)
        for i=1,#self.frames do local f=self.frames[i];if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f,event,...) end end
    end
    function w:Tick(seconds)
        for step=1,math.ceil(seconds*10) do
            self.clock=self.clock+.1
            local pending=self.timers;self.timers={}
            for _,timer in ipairs(pending) do if timer.at<=self.clock then timer.fn() else self.timers[#self.timers+1]=timer end end
            for i=1,#self.frames do local f=self.frames[i];if f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f,.1) end end
        end
    end
    function w:Click(text)
        for _,f in ipairs(self.frames) do if (f.kind=="Button" or f.kind=="CheckButton") and f.text==text and f:IsVisible() and f.enabled and f.scripts.OnClick then f:Click("LeftButton");return true end end
    end
    function w:Text(text)
        for _,f in ipairs(self.frames) do if f:IsVisible() and f.text:find(text,1,true) then return f end end
    end
    w.ns,w.env=ns,env
    w:Event("ADDON_LOADED","IWillRememberYou")
    w:Event("PLAYER_LOGIN")
    if w.startupPage then ns.UI.ShowPage(w.startupPage) end
    w:Event("PLAYER_ENTERING_WORLD")
    w:Tick(w.startupSeconds or 2.1) -- Initial world entry must finish the transport's settle window.
    return w
end
local pages={"ledger","report","raid","history","professions","stats","guild","news"}
local function visit(w)
    for _,page in ipairs(pages) do w.ns.UI.ShowPage(page);w.ns.UI.Refresh();w:Tick(.2);check(w.env.IWillRememberYouWindow:IsShown(),page.." page must open") end
end
local w=world()
check(w.tocVersion=="1.7.0" and w.ns.Version=="1.7.0" and w.ns.Shared and w.ns.Professions and w.ns.Loot and w.ns.MemberStats and w.ns.WhatsNew,"Full TOC modules and version must load")
visit(w)
check(w.ns.Data.Join("0102030405060708"),"Joining channel must succeed")
w:Tick(1)
visit(w)
check(w.ns.Data.AddReport("Example Player",w.name,"Helpful teammate","Test note","positive"),"Seed report")
check(w.ns.Availability.Publish(string.rep("1",21),"Healer","Damage"),"Seed availability")
w:Tick(.2)
visit(w)
w.ns.UI.ShowPage("raid")
check(w:Click("Guild overview") or w:Click("Overview"),"Guild overview tab must be clickable")
w.ns.UI.Refresh()
w.ns.UI.ShowPage("professions")
check(w:Click("View guild members"),"Profession member directory must be clickable")
check(w:Text("Not shared yet"),"Missing profession contributions need an explicit status")
check(w:Click("View recipes"),"Profession recipe search must be reachable")
check(w:Click("All members") and w:Click("Online only"),"Online profession filter must toggle")

-- Exercise the real Shared codec/validation, scanner, and lazy UI together.
w.env.GetProfessions=function() return 1 end
w.env.GetProfessionInfo=function() return "Alchemy",1,300,300,0,0,171 end
w.env.GetItemInfo=function(id) return id==2001 and "Healing Potion" or "Silverleaf" end
w.env.C_TradeSkillUI={IsTradeSkillReady=function() return true end,IsTradeSkillLinked=function() return false end,
    IsTradeSkillGuild=function() return false end,GetBaseProfessionInfo=function() return {professionID=171} end,
    GetAllRecipeIDs=function() return {101,102} end,GetRecipeInfo=function(id) return {name=id==101 and "Minor Healing Potion" or "Unlearned Elixir",learned=id==101} end,
    GetRecipeItemLink=function(id) return "item:"..(id==101 and 2001 or 2002) end,
    GetRecipeSchematic=function() return {quantityMin=1,quantityMax=1,reagentSlotSchematics={{quantityRequired=1,reagents={{itemID=3001}}}}} end}
w:Event("TRADE_SKILL_SHOW");w:Tick(1)
check(#w.ns.Professions.Search("Silverleaf")==1,"Real Shared codec must accept and assemble recipe catalog/pages/manifests")
w.ns.UI.ShowPage("professions")
check(w:Text("Minor Healing Potion"),"Shared recipe must render in real UI")
check(w:Click("Minor Healing Potion"),"Recipe details must open")
check(w:Text("Required materials"),"Recipe details must render materials and crafters")
check(w:Click("Known recipes") and w:Click("Missing recipes"),"Missing-recipe mask filter must open")
check(w:Text("Unlearned Elixir"),"An actual unlearned API recipe must render as missing")
check(not w:Text("Minor Healing Potion"),"Known recipes must be excluded from missing filter")
check(w:Click("Alice Ember") and w:Click("Bob Hey"),"Missing-recipe search must support selecting another guild member")
check(w:Text("Missing recipes are unknown.") and not w:Text("Unlearned Elixir"),"An unshared member must display unknown coverage rather than every recipe missing")
check(w:Click("Bob Hey") and w:Click("Alice Ember"),"Member filter can return to the current character")
check(w:Click("Missing recipes") and w:Click("Known recipes"),"Known filter can be restored")
check(w.ns.RecipeCooldowns and #w.ns.Professions.Search("Silverleaf",nil,false,"known",nil,true)==0,"Missing cooldown API stays unknown and is excluded by ready filter")
check(w:Click("Minor Healing Potion") and w:Text("Cooldown unknown"),"Recipe details label absent cooldown evidence as unknown")
local cooldownSeconds,cooldownCharges=nil,nil
w.env.C_TradeSkillUI.GetRecipeCooldown=function() return cooldownSeconds,false,cooldownCharges,cooldownCharges and 2 or nil end
w:Event("TRADE_SKILL_SHOW");w:Tick(1)
check(#w.ns.Professions.Search("Silverleaf",nil,false,"known",nil,true)==1,"Real scan and Shared manifest record a recipe with no active cooldown as ready")
check(w:Click("Minor Healing Potion") and w:Text("Off cooldown at snapshot") and w:Text("Snapshot "),"Ready recipe displays status and snapshot time")
check(w:Click("All cooldowns") and w:Text("Ready at snapshot") and w:Text("Minor Healing Potion"),"Ready snapshot filter retains an observed ready crafter")
cooldownSeconds=120
w:Event("TRADE_SKILL_SHOW");w:Tick(1)
check(#w.ns.Professions.Search("Silverleaf",nil,false,"known",nil,true)==0,"On-cooldown scan removes the crafter from ready results")
check(w:Text("No crafters were off cooldown"),"Ready filter explains an empty result")
check(w:Click("Ready at snapshot") and w:Click("Minor Healing Potion") and w:Text("On cooldown at snapshot"),"All cooldowns restores the on-cooldown recipe with truthful status")
local cooldownAt=w.ns.Professions.Search("Silverleaf")[1].crafters[1].cooldown.at
w.clock=w.clock+180;w.ns.UI.Refresh()
local unchangedCooldown=w.ns.Professions.Search("Silverleaf")[1].crafters[1].cooldown
check(unchangedCooldown.state=="cooldown" and unchangedCooldown.at==cooldownAt,"Elapsed time cannot promote a snapshot to ready or refresh its timestamp")
cooldownSeconds,cooldownCharges=60,1
w:Event("TRADE_SKILL_SHOW");w:Tick(1)
check(#w.ns.Professions.Search("Silverleaf",nil,false,"known",nil,true)==1,"A usable charge is ready while another charge recovers")
w.env.C_TradeSkillUI.GetRecipeCooldown=function() error("Sample unavailable API") end
w:Event("TRADE_SKILL_SHOW");w:Tick(1)
check(w.ns.Professions.Search("Silverleaf")[1].crafters[1].cooldown.state=="unknown","Cooldown API errors produce unknown instead of stale readiness")
w.env.C_TradeSkillUI.GetRecipeCooldown=nil
local maskProfile
for _,value in pairs(w.ns.Shared.Get("professions")) do if value.kind=="book" and value.professionID==171 then maskProfile=value end end
check(maskProfile and maskProfile.version==2 and maskProfile.mask.count==2 and maskProfile.mask.missing:byte(1)==2,
    "Actual Shared storage must preserve packed binary known/missing bits")
w.env.C_TradeSkillUI.GetAllRecipeIDs=function() return {50,101,102} end
w:Event("NEW_RECIPE_LEARNED",50);w:Tick(1)
check(w.ns.Professions.Catalogs(171)[1].catalog.ids[3]==50 and w.ns.Professions.Coverage(w.name,171).missing==2,
    "Real Shared catalog pages must preserve permanent positions when a lower recipe ID is appended")
w.env.GetItemInfo=function(value)
    local id=tonumber(value) or (type(value)=="string" and tonumber(value:match("item:(%d+)")))
    return id==2001 and "Healing Potion" or "Silverleaf","|cff1eff00|Hitem:"..tostring(id or 2001).."|h[Healing Potion]|h|r",2,60,1,"Consumable","Potion",20,"",1,0
end
w.env.LOOT_ITEM_SELF="You receive loot: %s."
w.env.LOOT_ITEM="%s receives loot: %s."
w.inside=true
w:Event("GROUP_JOINED",1,"Party-test-001")
w:Event("ZONE_CHANGED_NEW_AREA");w:Tick(.5)
local run=w.ns.Runs.Current()
check(run and run.instance=="Test Dungeon","Entering a dungeon must create a personal run")
run.sharedID=w.ns.Shared.Hash({party="Party-test-001",run=1}) -- Agreed identity supplied by the transport fixture.
w.ns.Runs.RecordEncounter(999,"Example Boss",1)
local source=w.ns.Runs.Source(run,"npc:Creature-0-12-36-1-999-001","npc:999","Example Boss","npc",true)
w.ns.Loot.SourceSighting(run,source,"|cff1eff00|Hitem:2001|h[Healing Potion]|h|r",w.name)
w.ns.Loot.Receive("You receive loot: |cff1eff00|Hitem:2001|h[Healing Potion]|h|r.",1001)
check(w.ns.Runs.SetManual(run.id,true),"Manual completion state can be set")
w.inside=false
w:Event("GROUP_LEFT",1,"Party-test-001")
w:Event("ZONE_CHANGED_NEW_AREA")
w.ns.Loot.Flush();w:Tick(.5)
check(#w.ns.Runs.List("Test Dungeon")==1,"Seeded run is searchable")
check(#w.ns.Loot.Items("Healing Potion",false,"run")>=1,"Seeded observed item is searchable")
check(#w.ns.Loot.Items("Healing Potion",true,"run")>=1,"Real Shared codec must accept completed guild loot observations")
w.ns.UI.ShowPage("history")
check(w:Text("Test Dungeon"),"Seeded run renders in history")
check(w:Click("Loot history"),"Loot history subview opens")
check(w:Text("Healing Potion"),"Seeded loot receipt renders")
check(w:Click("Item statistics"),"Item statistics subview opens")
check(w:Text("Healing Potion"),"Seeded item frequency renders")
check(w:Click("Runs"),"Run list can be restored")
w.inside=false;w:Event("ZONE_CHANGED_NEW_AREA");w:Tick(.2)
check(w.ns.Data.Leave(),"Leaving channel succeeds")
w:Tick(.5);visit(w)
check(#w.ns.Professions.Search("")==0,"Leaving channel hides shared profession results")
check(w.ns.Data.Join("FFEEDDCCBBAA9988"),"A replacement channel opens")
w:Tick(1);visit(w)
w.guild=nil;w:Event("PLAYER_GUILD_UPDATE","player");w:Tick(.5);visit(w)
check(not w.ns.Data.Channel(),"Leaving the in-game guild clears current channel access")

local saved=copy(w.env.IWillRememberYouDB)
saved.version=2
local locked=world(saved)
visit(locked)
check(not locked.ns.Data.StorageWritable(),"Future saved schema remains read-only")
check(not locked.ns.Data.Join("0102030405060708"),"Read-only storage rejects channel mutation")
check(not locked.ns.Professions.ScanOpen(),"Read-only storage rejects profession scan mutation")

-- Drive the ledger through native controls, using real history/run validation
-- and real report storage rather than a stubbed teammate or report lookup.
local ledger=world()
local LD,LH,LUI=ledger.ns.Data,ledger.ns.History,ledger.ns.UI
check(LD.Join("1122334455667788"),"Teammate ledger fixture joins a channel")
check(LD.AddReport("Bob Hey",ledger.name,"Helpful teammate","copper rescue","positive"),"Seed recent teammate report")
check(LD.AddReport("Carol Tide",ledger.name,"Griefing","copper disruption","negative"),"Seed older run teammate report")
check(LD.AddReport("Bob Hey",ledger.name,"Loot dispute","silver dispute","negative"),"Seed second report about a teammate")
check(LD.AddReport("Eve Vale","Bob Hey","Helpful teammate","copper member match only","positive"),"Seed unrelated subject with teammate as affected member")
ledger.name="Bob Hey"
check(LD.AddReport("Faye Moon","Alice Ember","Helpful teammate","copper author match only","positive"),"Seed unrelated subject with teammate as author")
check(LD.AddReport("Alice Ember","Alice Ember","Helpful teammate","copper self report","positive"),"Seed another guild member's report about the current character")
ledger.name="Alice Ember"
LUI.ShowPage("ledger")
local function ledgerRows()
    local out={}
    for _,f in ipairs(ledger.frames) do if f.record and f.scripts.OnClick and f:IsVisible() then out[#out+1]=f.record end end
    return out
end
local function subjectCount(name)
    local count=0
    for _,r in ipairs(ledgerRows()) do if LD.SameName(r.subject,name) then count=count+1 end end
    return count
end
local function ledgerSearch(text)
    for _,f in ipairs(ledger.frames) do if f.kind=="EditBox" and f:IsVisible() then f:SetText(text);return true end end
end
local function teammateFilter()
    return ledger:Click("All players") and ledger:Click("Teamed with")
end
check(#ledgerRows()==6,"Ledger defaults to all players before any teammate filter is chosen")
check(teammateFilter(),"Teammate filter is selectable from the report header")
check(#ledgerRows()==0 and ledger:Text("recorded teammates."),"No personal history produces an explicit empty teammate result")
check(ledger:Click("Teamed with") and ledger:Click("All players") and #ledgerRows()==6,"All players restores reports with no teammate history")

ledger.env.IWillRememberYouDB.localHistory=ledger.env.IWillRememberYouDB.localHistory or {}
ledger.env.IWillRememberYouDB.localHistory[LD.CharacterKey()]={
    {name="Bob Hey",instance="Recent Dungeon",at=ledger.at-60},
    {name="Alice Ember",instance="Recent Dungeon",at=ledger.at-60},
}
local runStore=LD.LocalStore("runs",true)
runStore.version,runStore.serial,runStore.records=1,1,{
    old={id="old",instance="Older Dungeon",mapID=36,difficultyID=1,startedAt=ledger.at-86400,
        endedAt=ledger.at-86000,members={carol={name="Carol Tide",level=60},self={name="Alice Ember",level=60}},encounters={},sources={}},
    invalid={id="invalid",instance="Malformed Dungeon",startedAt=ledger.at-100,members={stranger={name="Eve Vale"}}},
}
local teammates=LH.Teammates()
check(teammates["bob hey"]=="Bob Hey" and teammates["carol tide"]=="Carol Tide","Recent history and validated older runs both contribute canonical teammate names")
check(not teammates["alice ember"] and not teammates["eve vale"],"Self and members of malformed run records do not become teammates")
check(LH.HasTeamedWith("carol tide-Evergreen",teammates) and not LH.HasTeamedWith("Nobody Unknown",teammates),"Teammate lookup uses canonical name matching and rejects unknown names")
ledger.name="Faye Moon"
check(not next(LH.Teammates()) and not LH.HasTeamedWith("Bob Hey"),"A different character cannot inherit the first character's recent or older teammates")
ledger.name="Alice Ember"
check(teammateFilter() and #ledgerRows()==3,"Teamed with shows reports from both recent history and older run membership")
check(subjectCount("Bob Hey")==2 and subjectCount("Carol Tide")==1,"Teammate filtering keeps every report about matching subjects")
check(subjectCount("Eve Vale")==0 and subjectCount("Faye Moon")==0 and subjectCount("Alice Ember")==0,"A matching author or affected member cannot include unrelated subjects or self")
check(ledgerSearch("copper") and #ledgerRows()==2,"Text search composes with the teammate filter")
check(ledger:Click("All reports") and ledger:Click("Negative") and #ledgerRows()==1 and subjectCount("Carol Tide")==1,"Report type composes with teammate and text filters")
check(ledger:Click("All categories") and ledger:Click("Griefing") and #ledgerRows()==1,"Category composes with teammate, text, and type filters")
check(ledgerSearch("silver") and #ledgerRows()==0,"Combined filters exclude a teammate report with a nonmatching category")
check(ledgerSearch("") and #ledgerRows()==1 and subjectCount("Carol Tide")==1,"Clearing search retains teammate, type, and category filters")
check(ledger:Click("Negative") and ledger:Click("All reports") and #ledgerRows()==1,"Clearing type retains the category and teammate filters")
check(ledger:Click("Griefing") and ledger:Click("All categories") and #ledgerRows()==3,"Clearing category restores all matching teammate reports")

LUI.OpenPlayer("Eve Vale")
check(#ledgerRows()==1 and subjectCount("Eve Vale")==1 and not ledger:Text("Teamed with"),"Opening a player review resets teammate filtering so an unrelated player's report remains visible")
check(ledger:Click("All players") and #ledgerRows()==6,"Leaving player review restores the default all-player ledger")
check(teammateFilter(),"Teammate filtering can be reselected before party review")
LUI.OpenPartyReports({"Eve Vale","Faye Moon"})
check(#ledgerRows()==2 and subjectCount("Eve Vale")==1 and subjectCount("Faye Moon")==1 and not ledger:Text("Teamed with"),"Opening party review resets teammate filtering for every requested player")
check(ledger:Click("All players") and teammateFilter() and #ledgerRows()==3,"Teammate filtering can be restored after party review")
check(LD.Join("8877665544332211"),"Channel change fixture switches to a new ledger")
LUI.Refresh()
check(LD.AddReport("Eve Vale",ledger.name,"Helpful teammate","new channel report","positive"),"Seed unrelated subject in replacement channel")
LUI.Refresh()
check(#ledgerRows()==1 and subjectCount("Eve Vale")==1 and not ledger:Text("Teamed with"),"Changing guild channel resets teammate filtering to all players")

-- Drive the actual class dropdown, native role checkbuttons, WHO callback,
-- and report saving. A mock that simply calls OnClick cannot model the
-- CheckButton's native checked-state toggle, so use its Click method above.
local meta=world()
local MD,MUI=meta.ns.Data,meta.ns.UI
check(meta.ns.ReportIdentity and MD.Join("ABCDEF0123456789"),"Report identity module loads in full TOC")
local function visibleControl(kind,text)
    for _,f in ipairs(meta.frames) do if f.kind==kind and f.text==text and f:IsVisible() then return f end end
end
local function formEdit(x,y)
    for _,f in ipairs(meta.frames) do
        if f.kind=="EditBox" and f:IsVisible() then
            local ancestor=f.parent
            for _=1,3 do
                if not ancestor then break end
                if ancestor.x==x and ancestor.y==-y then return f end
                ancestor=ancestor.parent
            end
        end
    end
end
local function roleChecked(label)
    local box=visibleControl("CheckButton",label)
    check(box~=nil,"Native role checkbox exists: "..label)
    return box:GetChecked()
end
local function reportRow(name)
    for _,r in ipairs(MD.Reports()) do if r.subject==name then return r end end
end
meta.units.target={name="Known Character",className="Priest",classToken="PRIEST",role="HEALER"}
MUI.ShowPage("report")
check(meta:Click("Use target"),"Use target is available in report form")
check(formEdit(18,38):GetText()=="Known Character" and visibleControl("Button","Priest"),"Target selection fills the exact player's class")
check(not roleChecked("Tank") and roleChecked("Healer") and not roleChecked("Damage"),"Assigned target role prefills only the evidenced role")
check(meta:Click("Priest") and meta:Click("Druid"),"Native class dropdown accepts a manual class")
check(meta:Click("Tank") and meta:Click("Damage"),"Native role checkbuttons support multiple roles")
local subject=formEdit(18,38)
subject:SetFocus();subject:ClearFocus()
check(visibleControl("Button","Druid") and roleChecked("Tank") and roleChecked("Healer") and roleChecked("Damage"),"Focus-loss prefill preserves per-field manual choices")
check(meta:Click("Select a category") and meta:Click("Harassment"),"Report category can still be selected after new controls")
formEdit(18,315):SetText("Native controls saved this metadata.")
check(meta:Click("Save report"),"Updated report form can submit")
local stored=reportRow("Known Character")
check(stored and stored.subjectClass=="DRUID" and stored.subjectRoles=="111","Save preserves manually selected class and all three roles")
check(meta:Text("Druid · Tank, Healer, Damage"),"Ledger renders metadata from the saved report")

MUI.ShowPage("report");MUI.SetReportSubject("Known Character")
check(visibleControl("Button","Priest") and roleChecked("Healer"),"New draft begins with fresh observed metadata")
check(meta:Click("Priest") and meta:Click("Unknown") and meta:Click("Healer"),"User can explicitly select unknown class and clear every role")
subject=formEdit(18,38);subject:SetFocus();subject:ClearFocus()
check(visibleControl("Button","Unknown") and not roleChecked("Tank") and not roleChecked("Healer") and not roleChecked("Damage"),"Explicit Unknown and no roles remain manual choices during prefill")
check(meta:Click("Unknown") and meta:Click("Druid") and meta:Click("Tank"),"Manual override fixture is set")
subject=formEdit(18,38);subject:SetText("Unseen Character");subject:SetFocus();subject:ClearFocus()
check(visibleControl("Button","Unknown") and not roleChecked("Tank") and not roleChecked("Healer") and not roleChecked("Damage"),"Changing subject clears class and role overrides")

local whoResults,whoQueries={},{}
meta.env.C_FriendList={
    GetNumWhoResults=function() return #whoResults end,
    GetWhoInfo=function(i) return whoResults[i] end,
    SendWho=function(query) whoQueries[#whoQueries+1]=query;return true end,
}
check(meta:Click("Look up") and #whoQueries==1,"Explicit class lookup sends one WHO query")
check(meta:Click("Unknown") and meta:Click("Druid"),"Manual class can be chosen while lookup is pending")
whoResults={{fullName="Unseen Character",classStr="Mage",filename="MAGE"}}
meta:Event("WHO_LIST_UPDATE")
check(visibleControl("Button","Druid") and meta:Text("your class selection was kept"),"Late WHO result cannot overwrite a manual class")
check(not roleChecked("Tank") and not roleChecked("Healer") and not roleChecked("Damage"),"WHO class lookup never invents roles")

meta:Tick(31);whoResults={}
subject:SetText("Pending Character")
check(meta:Click("Look up") and #whoQueries==2,"Another explicit lookup is allowed after throttling")
subject:SetText("Different Character")
whoResults={{fullName="Pending Character",classStr="Mage",filename="MAGE"}}
meta:Event("WHO_LIST_UPDATE")
check(visibleControl("Button","Unknown"),"Late lookup for a former subject cannot contaminate the current draft")
whoResults={{fullName="Cached Character",classStr="Mage",filename="MAGE"}}
subject:SetText("Cached Character")
check(meta:Click("Look up") and visibleControl("Button","Mage") and #whoQueries==2,"Synchronous exact WHO cache lookup fills class without sending again")
whoResults={} -- A later unrelated user WHO search can replace the cache.
check(meta:Click("Select a category") and meta:Click("Harassment"),"Second report can select a category")
formEdit(18,315):SetText("WHO supplied class; roles remain unknown.")
check(meta:Click("Save report"),"WHO-filled draft can save")
stored=reportRow("Cached Character")
check(stored and stored.subjectClass=="MAGE" and stored.subjectRoles=="000","WHO class persists after cache replacement and unknown roles remain explicit")

-- Import an actual legacy-shaped report without adding metadata on read.
local old=copy(stored)
old.id="R"..old.id:sub(2,9).."00000000".."ffffffff"
old.subject,old.subjectClass,old.subjectRoles="Legacy Character",nil,nil
check(MD.Merge(old),"Legacy-shaped report can be imported into new UI")
MUI.Refresh()
check(meta:Text("Unknown · Unknown"),"Legacy report displays unknown class and roles")
check(MD.Records()[old.id].subjectClass==nil and MD.Records()[old.id].subjectRoles==nil,"Displaying legacy metadata does not rewrite storage")
local function metaSearch(text)
    for _,f in ipairs(meta.frames) do if f.kind=="EditBox" and f:IsVisible() then f:SetText(text);return end end
end
local function metaRows()
    local result={}
    for _,f in ipairs(meta.frames) do if f.record and f.scripts.OnClick and f:IsVisible() then result[#result+1]=f.record end end
    return result
end
metaSearch("Druid")
check(#metaRows()==1 and metaRows()[1].subject=="Known Character","Class search finds the stored class")
metaSearch("Healer")
check(#metaRows()==1 and metaRows()[1].subject=="Known Character","Role search finds a selected role")
metaSearch("Unknown")
check(#metaRows()==2,"Unknown metadata remains searchable for legacy and explicit-unknown reports")
metaSearch("")

-- Guild note discovery uses an exact Member surname's public note, including an
-- offline member. Automatic discovery must never undo a user's channel choice.
local noteCode,officerCode,manualCode="AABBCCDDEEFF0011","1122334455667788","8899AABBCCDDEEFF"
local noteRoster={roster={"Alice Ember","Ada Member"},publicNotes={[2]="AABB-CCDD-EEFF-0011"},officerNotes={[2]=officerCode},online={[2]=false}}
local discovery=world(nil,noteRoster)
check(discovery.ns.GuildChannelNote~=nil,"Guild note helper loads from the full TOC")
check(discovery.ns.Data.Channel()==noteCode,"Initial setup automatically joins an offline Member surname's public note")
check(discovery.ns.Data.Channel()~=officerCode,"Officer note cannot supply the channel code")
discovery.publicNotes[2]=manualCode
discovery:Event("GUILD_ROSTER_UPDATE");discovery:Event("PLAYER_ENTERING_WORLD");discovery:Tick(.2)
check(discovery.ns.Data.Channel()==noteCode,"Later public note changes cannot silently replace an active channel")

local officerOnly=world(nil,{roster={"Alice Ember","Ada Member"},officerNotes={[2]=officerCode}})
check(not officerOnly.ns.Data.Channel(),"Officer-only note is ignored during first setup")
local wrongName=world(nil,{roster={"Alice Ember","Ada Memberton"},publicNotes={[2]=noteCode}})
check(not wrongName.ns.Data.Channel(),"A Memberton surname cannot supply the channel")
wrongName.roster[2]="AdaMember";wrongName:Event("GUILD_ROSTER_UPDATE");wrongName:Tick(.2)
check(not wrongName.ns.Data.Channel(),"A name without the separate Member surname cannot supply the channel")
wrongName.roster[2]="Ada Member";wrongName:Event("GUILD_ROSTER_UPDATE");wrongName:Tick(.2)
check(wrongName.ns.Data.Channel()==noteCode,"Any exact Member surname can join once it appears in the roster")
local malformed=world(nil,{roster={"Alice Ember","Ada Member"},publicNotes={[2]="Channel: "..noteCode}})
check(not malformed.ns.Data.Channel(),"A note containing extra text is not treated as a complete invite code")
local agreeing=world(nil,{roster={"Alice Ember","Ada Member","Zed Member","Other Member"},publicNotes={[2]="AABB-CCDD-EEFF-0011",[3]="aabbccddeeff0011",[4]="ordinary public note"}})
check(agreeing.ns.Data.Channel()==noteCode,"Agreeing normalized codes are accepted while invalid Member notes are ignored")
local ambiguous=world(nil,{roster={"Alice Ember","Ada Member","Zed Member"},publicNotes={[2]=noteCode,[3]=officerCode}})
check(not ambiguous.ns.Data.Channel(),"Distinct valid codes across Member notes prevent automatic joining")

local delayed=world(nil,{roster={}})
check(not delayed.ns.Data.Channel(),"An unloaded guild roster cannot join a channel")
delayed.roster,delayed.publicNotes={"Alice Ember","Ada Member"},{[2]=noteCode}
delayed:Event("GUILD_ROSTER_UPDATE");delayed:Tick(.2)
check(delayed.ns.Data.Channel()==noteCode,"Delayed roster availability triggers first-setup discovery")

local manual=world()
check(manual.ns.Data.Join(manualCode),"Manual channel fixture joins before discovering a note")
local manualSaved=copy(manual.env.IWillRememberYouDB)
manual=world(manualSaved,noteRoster)
check(manual.ns.Data.Channel()==manualCode,"A saved manually selected channel is not replaced at login")
manual.ns.UI.ShowPage("guild")
check(manual:Click("Switch channel") and manual:Click("Use guild note"),"Switch setup exposes the explicit guild-note action")
check(manual.ns.Data.Channel()==manualCode and manual:Text("AABB-CCDD-EEFF-0011"),"Explicit note lookup fills the invite without switching immediately")
check(manual:Click("Switch channel") and manual.ns.Data.Channel()==noteCode,"User can confirm switching to the discovered code")
check(manual.ns.Data.Leave(),"Explicit leave succeeds after note discovery")
manual.ns.Data.Init();manual:Event("PLAYER_ENTERING_WORLD");manual:Event("GUILD_ROSTER_UPDATE");manual:Tick(.2)
check(not manual.ns.Data.Channel(),"Explicit leave survives Data.Init and later roster events")
local leftSaved=copy(manual.env.IWillRememberYouDB)
local left=world(leftSaved,noteRoster)
check(not left.ns.Data.Channel(),"Explicit leave survives an addon reload with a valid public note")
left.ns.UI.ShowPage("guild")
check(left:Click("Use guild note") and not left.ns.Data.Channel(),"Setup lookup after leave fills an invite without automatically rejoining")
check(left:Click("Join channel") and left.ns.Data.Channel()==noteCode,"User can explicitly rejoin the discovered channel after leaving")

left.publicNotes[2]="invalid invite"
left.ns.UI.ShowPage("guild")
check(left:Click("Switch channel"),"Manual invalid-note test opens channel switching")
local manualInvite
for _,f in ipairs(left.frames) do if f.kind=="EditBox" and f:IsVisible() then manualInvite=f;break end end
check(manualInvite~=nil,"Switching exposes the editable invite field")
manualInvite:SetText("8899-AABB-CCDD-EEFF")
local beforeInvalid=copy(left.env.IWillRememberYouDB)
check(left:Click("Use guild note"),"Invalid note can be checked explicitly")
local function sameTables(a,b)
    if type(a)~="table" or type(b)~="table" then return a==b end
    for key,value in pairs(a) do if not sameTables(value,b[key]) then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
check(left.ns.Data.Channel()==noteCode and sameTables(left.env.IWillRememberYouDB,beforeInvalid),"Invalid manual note leaves the existing channel and saved data unchanged")
check(manualInvite:GetText()=="8899-AABB-CCDD-EEFF","Invalid note lookup preserves the user's typed invite")
left.roster[3],left.publicNotes[2],left.publicNotes[3]="Zed Member",noteCode,officerCode
check(left:Click("Use guild note"),"Ambiguous Member notes can be checked explicitly")
check(left.ns.Data.Channel()==noteCode and manualInvite:GetText()=="8899-AABB-CCDD-EEFF" and sameTables(left.env.IWillRememberYouDB,beforeInvalid),"Ambiguous lookup preserves typed invite, active channel, and saved data")

local changedGuild=world(nil,noteRoster)
changedGuild.guild="Another Example Guild"
changedGuild:Event("PLAYER_GUILD_UPDATE","player");changedGuild:Event("PLAYER_ENTERING_WORLD");changedGuild:Tick(.2)
check(not changedGuild.ns.Data.Channel(),"Guild change cannot autojoin from the previous guild's cached roster")
changedGuild.publicNotes[2]=manualCode
changedGuild:Event("GUILD_ROSTER_UPDATE");changedGuild:Tick(.2)
check(not changedGuild.ns.Data.Channel(),"Fresh roster discovery waits for world entry to settle")
changedGuild:Tick(2)
check(changedGuild.ns.Data.Channel()==manualCode,"Fresh roster event enables discovery for the settled new guild")

local futureNoteSave={version=99,guilds={}}
local readonlyNotes=world(futureNoteSave,noteRoster)
check(not readonlyNotes.ns.Data.StorageWritable() and not readonlyNotes.ns.Data.Channel(),"Readonly future storage cannot autojoin from a note")
readonlyNotes.ns.UI.ShowPage("guild")
check(not readonlyNotes:Click("Use guild note"),"Guild-note button is disabled in readonly mode")
check(sameTables(readonlyNotes.env.IWillRememberYouDB,futureNoteSave),"Readonly note discovery leaves future saved data untouched")

-- Item presentation enriches observed receipts without rewriting their history.
local lootUI=world()
local LD2,LR,LL,LU=lootUI.ns.Data,lootUI.ns.Runs,lootUI.ns.Loot,lootUI.ns.UI
check(LD2.Join("1020304050607080"),"Loot presentation fixture joins a channel")
local sampleItems={
    [4101]={name="Green Hood",quality=2,itemLevel=50,requiredLevel=40,equipLoc="INVTYPE_HEAD",icon=11101},
    [4102]={name="Blue Hood",quality=3,itemLevel=62,requiredLevel=55,equipLoc="INVTYPE_HEAD",icon=11102},
    [4103]={name="Purple Staff",quality=4,itemLevel=70,requiredLevel=60,equipLoc="INVTYPE_2HWEAPON",icon=11103},
    [4104]={name="Uncached Boots",quality=3,itemLevel=47,requiredLevel=35,equipLoc="INVTYPE_FEET",icon=11104},
    [4105]={name="Supply Potion",quality=2,itemLevel=20,requiredLevel=0,equipLoc="",icon=11105},
    [4106]={name="Ancient Blue Hood",quality=3,itemLevel=58,requiredLevel=48,equipLoc="INVTYPE_HEAD",icon=11106},
}
local qualityHex={[2]="1eff00",[3]="0070dd",[4]="a335ee"}
local links,cache={},{}
for id,item in pairs(sampleItems) do
    links[id]="|cff"..qualityHex[item.quality].."|Hitem:"..id.."|h["..item.name.."]|h|r"
    cache[id]=item
end
lootUI.env.GetItemInfo=function(value)
    local id=tonumber(value) or (type(value)=="string" and tonumber(value:match("item:(%d+)")))
    local item=cache[id]
    if item then return item.name,links[id],item.quality,item.itemLevel,item.requiredLevel,"Armor","Cloth",1,item.equipLoc,item.icon,0 end
end
lootUI.env.GetItemQualityColor=function(quality)
    local colors={[2]={.12,1,0},[3]={0,.44,.87},[4]={.64,.21,.93}}
    return unpack(colors[quality] or {1,1,1})
end
local requestedItems={}
lootUI.env.C_Item={RequestLoadItemDataByID=function(id) requestedItems[id]=true end}
lootUI.env.LOOT_ITEM_SELF="You receive loot: %s."
lootUI.env.LOOT_ITEM="%s receives loot: %s."
lootUI.inside=true
lootUI:Event("GROUP_JOINED",1,"Party-loot-presentation")
lootUI:Event("ZONE_CHANGED_NEW_AREA");lootUI:Tick(.3)
local lootRun=LR.Current()
check(lootRun~=nil,"Loot UI fixture records a real run")
lootRun.sharedID=lootUI.ns.Shared.Hash({party="Party-loot-presentation",run=1})
for _,id in ipairs({4105,4104,4103,4102,4101}) do
    LL.Receive("You receive loot: "..links[id]..".",id)
end
check(#lootRun.loot==5,"Five observed loot messages create five receipts")
check(LR.SetManual(lootRun.id,true),"Loot fixture run can be marked complete")
lootUI.inside=false;lootUI:Event("GROUP_LEFT",1,"Party-loot-presentation");lootUI:Event("ZONE_CHANGED_NEW_AREA");LL.Flush();lootUI:Tick(.3)
local olderRun=copy(lootRun)
olderRun.id,olderRun.instance="older-loot-fixture","Older Dungeon"
olderRun.startedAt,olderRun.endedAt=lootUI.at-10*86400,lootUI.at-10*86400+1800
olderRun.inside,olderRun.sharedID,olderRun.sources,olderRun.lootSerial=false,nil,{},1
olderRun.loot={{id=1,at=olderRun.startedAt+900,itemID=4106,name=sampleItems[4106].name,link=links[4106],quality=3,recipient=lootUI.name,quantity=1}}
LD2.LocalStore("runs",true).records[olderRun.id]=olderRun
check(#LR.List("Older Dungeon")==1,"Historical loot fixture remains a valid stored run")
cache[4104]=nil
local historicalBefore=copy(lootRun.loot)
LU.ShowPage("history");check(lootUI:Click("Loot history"),"Updated loot history opens")
local function itemRows()
    local result={}
    for _,f in ipairs(lootUI.frames) do if f.entry and f.title and f.meta and f:IsVisible() then result[#result+1]=f end end
    return result
end
local function itemRow(id)
    for _,f in ipairs(itemRows()) do if f.entry.receipt and f.entry.receipt.itemID==id then return f end end
end
local function historySearch(text)
    for _,f in ipairs(lootUI.frames) do if f.kind=="EditBox" and f:IsVisible() then f:SetText(text);return end end
end
local function colorIs(font,r,g,b)
    local x,y,z=font:GetTextColor()
    return math.abs(x-r)<.0001 and math.abs(y-g)<.0001 and math.abs(z-b)<.0001
end
check(#itemRows()==4,"Loot presentation uses four readable item rows per page")
local green,blue,purple,uncached=itemRow(4101),itemRow(4102),itemRow(4103),itemRow(4104)
check(green and blue and purple and uncached,"First page contains the expected current-run receipts")
check(colorIs(green.title,.12,1,0) and colorIs(blue.title,0,.44,.87) and colorIs(purple.title,.64,.21,.93),"Green, blue, and epic loot retain distinct rarity colors")
check(green.icon:IsShown() and green.icon:GetTexture()==11101 and blue.icon:GetTexture()==11102,"Rows display each item's own icon")
check(green.meta:GetText():find("Item level 50",1,true) and green.meta:GetText():find("Required level 40",1,true),"Item level and required level are separately labelled")
green:Click()
check(colorIs(green.title,.12,1,0) and green.selection:IsShown(),"Selection uses its separate marker without replacing the rarity color")
check(uncached.icon:IsShown() and uncached.icon:GetTexture()=="Interface\\Icons\\INV_Misc_QuestionMark" and uncached.meta:GetText():find("Unknown",1,true),"Uncached receipt displays a placeholder icon and explicit unknown metadata")
check(requestedItems[4104],"Uncached observed receipt requests item data when the client API is available")

check(lootUI:Click("All slots") and lootUI:Click("Head"),"Equipment slot dropdown can select Head")
historySearch("Blue")
check(#itemRows()==2,"Slot and text search compose across recent and older runs")
check(lootUI:Click("Green and higher") and lootUI:Click("Blue and higher") and #itemRows()==2,"Rarity composes with slot and search")
check(lootUI:Click("Blue and higher") and lootUI:Click("Epic and higher") and #itemRows()==0,"Stricter rarity excludes non-epic matches")
check(lootUI:Click("Epic and higher") and lootUI:Click("Blue and higher"),"Rarity filter can be restored")
check(lootUI:Click("All dates") and lootUI:Click("Last 7 days") and #itemRows()==1,"Date filter composes with slot, rarity, and search")
check(lootUI:Click("Last 7 days") and lootUI:Click("All dates") and #itemRows()==2,"Older matching receipts return when date restriction is removed")
check(lootUI:Click("Runs"),"Runs can be selected with item filters set")
local runRow
for _,f in ipairs(itemRows()) do if f.entry.id==lootRun.id then runRow=f end end
check(runRow~=nil,"Current run remains available in Runs view")
runRow:Click()
check(lootUI:Click("Run loot") and #itemRows()==1 and itemRows()[1].entry.run.id==lootRun.id,"Per-run filter composes with remembered slot and rarity")
check(lootUI:Click("All loot") and #itemRows()==2,"All loot clears only the run restriction")
check(lootUI:Click("Blue and higher") and lootUI:Click("Green and higher"),"Green rarity is restored for remaining filters")
check(lootUI:Click("Head") and lootUI:Click("Not equipment") and #itemRows()==1 and itemRows()[1].entry.receipt.itemID==4105,"Not equipment includes known non-equipment without treating it as unknown")
check(itemRows()[1].meta:GetText():find("No level requirement",1,true),"Required level zero is displayed as no level requirement")
check(lootUI:Click("Not equipment") and lootUI:Click("Unknown") and #itemRows()==1 and itemRows()[1].entry.receipt.itemID==4104,"Unknown slot includes only unresolved equipment metadata")
cache[4104]=sampleItems[4104]
lootUI:Event("GET_ITEM_INFO_RECEIVED",4104,true);lootUI:Tick(.2)
check(#itemRows()==0,"Asynchronous item data refresh immediately removes a resolved item from Unknown slot")
check(lootUI:Click("Unknown") and lootUI:Click("All slots"),"All slots can be restored after asynchronous filtering")
historySearch("Uncached Boots")
local resolved=itemRow(4104)
check(resolved and resolved.icon:GetTexture()==11104 and resolved.meta:GetText():find("Item level 47",1,true) and resolved.meta:GetText():find("Required level 35",1,true),"Old receipt refreshes icon and separate level fields once the exact item is cached")
check(sameTables(lootRun.loot,historicalBefore),"Presentation and async enrichment do not rewrite recorded receipts")
historySearch("")
check(lootUI:Click("Item statistics"),"Item statistics opens after enriched loot rows")
check(#itemRows()>0,"Statistics row clearing is exercised on actual visible item results")
local neutralR,neutralG,neutralB=lootUI.ns.UI.Color("ink")
for _,f in ipairs(itemRows()) do
    check(not f.icon:IsShown() and f.icon:GetTexture()==nil and not f.meta:IsShown() and f.meta:GetText()=="","Reused statistics rows clear loot-only icon and level text")
    check(colorIs(f.title,neutralR,neutralG,neutralB),"Statistics rows reset rarity color to the ordinary title color")
end
check(lootUI:Click("Runs"),"Runs opens after item statistics")
check(#itemRows()==2,"Run row clearing is exercised on both recorded runs")
for _,f in ipairs(itemRows()) do
    check(not f.icon:IsShown() and f.icon:GetTexture()==nil and not f.meta:IsShown() and f.meta:GetText()=="","Reused run rows clear loot-only icon and level text")
    check(colorIs(f.title,neutralR,neutralG,neutralB),"Run rows cannot inherit the last loot rarity color")
end
-- Stats shares the existing window and the ordinary sidebar/page lifecycle.
do
    local stats = world()
    stats.env.SlashCmdList.IWILLREMEMBERYOU("stats")
    local window = stats.env.IWillRememberYouWindow
    check(window and window:IsShown() and not stats.env.IWillRememberYouGuildyStatsWindow, "Stats slash command opens the main window without creating another window")
    local statsTab
    for _,f in ipairs(stats.frames) do
        if f.label and f.label:GetText()=="Guildy Stats" then statsTab=f end
    end
    check(statsTab and statsTab.bar:IsShown(), "Stats uses the normal selected sidebar tab")
    check(stats:Text("Join your guild channel"), "Stats explains setup before a channel is joined")
    check(stats.ns.Data.Join("0102030405060708"), "Stats fixture joins channel")
    stats:Tick(.2)
    check(stats:Text("Alice Ember") and stats:Text("Bob Hey"), "Stats includes loaded offline and zero-count guild members")
    check(stats:Text("Acceptance does not confirm arrival"), "Stats explains the counting rule")
    local members = {}
    for i=1,15 do members[i]={name=string.format("Member %02d",i),classToken="WARLOCK",summoned=i-1,beenSummoned=15-i} end
    stats.ns.MemberStats.Rows = function() return members end
    stats.ns.UI.Refresh()
    local function visibleRows()
        local result={}
        for _,f in ipairs(stats.frames) do if f.member and f:IsVisible() then result[#result+1]=f end end
        return result
    end
    check(#visibleRows()==8 and visibleRows()[1].member.name=="Member 15", "Default count sort and first page fit the main content panel")
    check(stats:Click("Next") and #visibleRows()==7 and stats:Text("9–15 of 15"), "Stats page controls retain the final members")
    check(stats:Click("Previous") and #visibleRows()==8, "Stats previous page")
    check(stats:Click("Guild member") and visibleRows()[1].member.name=="Member 01", "Stats name sort")
    check(stats:Click("Been summoned") and visibleRows()[1].member.beenSummoned==14, "Stats received sort")
    local search
    for _,f in ipairs(stats.frames) do if f.kind=="EditBox" and f:IsVisible() then search=f end end
    search:SetText("member 01")
    check(#visibleRows()==1 and visibleRows()[1].member.summoned==0, "Stats search keeps zero counts")
    search:SetText("no match")
    check(#visibleRows()==0 and stats:Text("No guild members match"), "Stats search empty state")
    check(stats:Click("Clear") and #visibleRows()==8, "Stats clear search")
    stats.env.SlashCmdList.IWILLREMEMBERYOU("stats")
    check(window:IsShown() and statsTab.bar:IsShown(), "Stats slash command selects the section without toggling the main window closed")
    search:SetFocus()
    stats.ns.UI.ShowPage("ledger")
    check(window:IsShown() and #visibleRows()==0 and not statsTab.bar:IsShown(), "Switching sections hides stats and clears its sidebar selection")
    check(not search:HasFocus(), "Leaving Stats releases its search focus")
    members = {{name="Refreshed Member",classToken="MAGE",summoned=0,beenSummoned=5}}
    stats.ns.Changed(false)
    stats:Tick(.2)
    check(#visibleRows()==0, "A shared update cannot reveal the stats panel over another section")
    statsTab:Click()
    check(window:IsShown() and statsTab.bar:IsShown() and #visibleRows()==1 and visibleRows()[1].member.name=="Refreshed Member", "Sidebar selects Stats and refreshes records received while hidden")
    members[1].beenSummoned=6
    stats.ns.Changed(false); stats:Tick(.2)
    check(visibleRows()[1].member.beenSummoned==6, "Selected Stats refreshes after shared changes")
    check(stats:Click("X") and not window:IsShown() and #visibleRows()==0, "Main close button hides Stats with the rest of the window")
    stats.env.SlashCmdList.IWILLREMEMBERYOU("stats")
    check(window:IsShown() and #visibleRows()==1 and statsTab.bar:IsShown(), "Stats command reopens the same main window and selected section")
end
-- Use engine-style world events and frame ticks: transient zoning identity
-- must not discard the warm transport/shared inventories or restart collectors.
do
    local zone=world()
    check(zone.ns.Data.Join("0102030405060708"),"Zone fixture joins a channel")
    zone:Tick(.3)
    local calls={}
    local function count(module,key,label)
        local fn=module[key]
        module[key]=function(...) calls[label]=(calls[label] or 0)+1;return fn(...) end
    end
    count(zone.ns.Sync,"Reset","sync")
    count(zone.ns.Shared,"Reset","shared")
    count(zone.ns.Professions,"ScopeChanged","professions")
    count(zone.ns.Runs,"ScopeChanged","runs")
    count(zone.ns.GuildChannelNote,"TryJoin","discovery")
    count(zone.ns.UI,"Refresh","refresh")
    local core
    for _,f in ipairs(zone.frames) do if f.events.PLAYER_LEVEL_UP then core=f end end
    check(core~=nil and zone.ns.Sync:WorldReady(),"Zone fixture starts settled")
    local guildInfo=zone.env.GetGuildInfo
    zone.env.GetGuildInfo=function(...) if not zone.guildMissing then return guildInfo(...) end end
    zone.env.C_GuildInfo.GuildRoster=function()
        calls.roster=(calls.roster or 0)+1
        zone.env.C_Timer.After(0,function() zone:Event("GUILD_ROSTER_UPDATE") end)
    end
    local function noResets(message)
        check((calls.sync or 0)==0 and (calls.shared or 0)==0
            and (calls.professions or 0)==0 and (calls.runs or 0)==0,message)
    end

    -- A refresh queued immediately before the loading screen must wait too.
    zone.ns.Changed(false)
    zone:Event("PLAYER_LEAVING_WORLD")
    zone.guildMissing=true
    zone:Tick(.3)
    check(not zone.ns.Sync:WorldReady(),"Leaving the world pauses transport immediately")
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    for _=1,100 do
        zone:Event("GUILD_ROSTER_UPDATE")
        zone:Event("PLAYER_GUILD_UPDATE","player")
    end
    zone:Tick(3)
    check(not zone.ns.Sync:WorldReady(),"Missing guild identity stays paused after two seconds")
    noResets("Loading-screen roster storms preserve transport and collector scopes")
    check((calls.discovery or 0)==0 and (calls.refresh or 0)==0 and (calls.roster or 0)==0,
        "Discovery, refresh and roster requests wait for settled identity")
    check(core:GetScript("OnUpdate")~=nil and #zone.timers==0,"Loading uses one pending frame poll, not repeated timers")
    zone.guildMissing=false
    zone:Tick(.6) -- Recovery must not require another guild event.
    check(zone.ns.Sync:WorldReady(),"Restored guild identity resumes without another event")
    noResets("Returning to the same guild/channel keeps warm inventories")
    check(calls.roster==1 and (calls.discovery or 0)>0,"Deferred work requests one fresh roster and discovers after recovery")
    check(core:GetScript("OnUpdate")==nil and #zone.timers==0,"Settled scope work stops its poll and drains timers")

    calls={}
    local name=zone.name
    zone:Event("PLAYER_LEAVING_WORLD")
    zone.name=nil
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    zone:Tick(3)
    check(not zone.ns.Sync:WorldReady(),"Missing player identity pauses a stable guild")
    noResets("Missing player information does not reset the guild scope")
    zone.name=name
    zone:Tick(.6)
    noResets("Restoring the same player preserves the shared inventory")

    calls={}
    zone:Event("PLAYER_LEAVING_WORLD")
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    zone:Tick(1.5)
    for _=1,50 do zone:Event("GUILD_ROSTER_UPDATE") end
    zone:Tick(.8)
    check(zone.ns.Sync:WorldReady() and core:GetScript("OnUpdate")==nil,
        "Roster events during settling do not extend the two-second deadline")
    noResets("An ordinary hearth or zone transition causes no scope reset")

    calls={}
    zone:Event("PLAYER_LEAVING_WORLD")
    zone.guild="Replacement Guild"
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    zone:Tick(1.5)
    noResets("A genuine guild change waits for world entry to settle")
    zone:Tick(.8)
    check(calls.sync==1 and calls.shared==1 and calls.professions==1 and calls.runs==1,
        "A settled genuine guild change resets each scope once")

    -- Explicit user changes remain authoritative even while automatic
    -- discovery is deferred, and are not replayed when the world resumes.
    zone:Event("PLAYER_LEAVING_WORLD")
    check(zone.ns.Data.Join("1111222233334444"),"Explicit Join remains available while zoning")
    check(calls.sync==2 and calls.shared==2,"Explicit Join resets its selected channel immediately")
    check(zone.ns.Data.Leave(),"Explicit Leave remains available while zoning")
    check(calls.sync==3 and calls.shared==3,"Explicit Leave resets its selected channel immediately")
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    zone:Tick(2.5)
    check(calls.sync==3 and calls.shared==3,"Resuming cannot duplicate explicit channel changes")

    zone:Event("PLAYER_LEAVING_WORLD")
    zone.guild=nil
    zone:Event("PLAYER_ENTERING_WORLD",false,false)
    zone:Tick(2.5)
    check(zone.ns.Sync:WorldReady() and core:GetScript("OnUpdate")==nil,
        "A confirmed guild departure settles without an endless pending poll")
    check(calls.sync==4 and calls.shared==4,"Confirmed guild departure clears the old scope once")
end
-- Distribution uses the whole roster, not the current eight-row schedule page.
do
    local raid=world(nil,{roster={"Alice Ember","Bob Hey","Carol Tide","Dara Stone","Eli Dawn",
        "Faye Moon","Gale Wind","Hana Vale","Iris Lake","Juno Reed"}})
    local D,V,UI=raid.ns.Data,raid.ns.Availability,raid.ns.UI
    check(D.Join("0102030405060708"),"Distribution fixture joins a channel")
    check(V.Publish(string.rep("1",21),"Healer","Damage"),"Publish a full week")
    raid.name="Bob Hey"
    check(V.Publish("1"..string.rep("0",19).."1","Tank","Healer"),"Publish first and last periods")
    raid.name="Carol Tide"
    check(V.Publish(string.rep("0",21),"Damage"),"Publish an unavailable week")
    raid.name="Alice Ember";D.RosterChanged();raid:Tick(.3)
    UI.ShowPage("raid")
    check(raid:Click("Availability") and raid:Text("Availability overview"),"Availability overview opens inside raid page")
    local function cells()
        local out={}
        for _,f in ipairs(raid.frames) do if f.availabilitySlot and f:IsVisible() then out[f.availabilitySlot]=f end end
        return out
    end
    local grid=cells()
    check(#grid==21,"Overview renders all 21 weekly periods")
    check(grid[1].result.available==2 and grid[21].result.available==2 and grid[2].result.available==1,
        "Overview respects first/last period boundaries and mixed schedules")
    check(grid[1].published==3 and grid[1].result.unavailable==1 and grid[1].result.unpublished==7,
        "Overview separates empty published schedules from unpublished characters")
    check(grid[1].result.primary.Tank==1 and grid[1].result.primary.Healer==1 and grid[1].result.primary.Damage==0,
        "Available role counts ignore secondary roles")
    check(grid[1].peak:IsShown() and grid[21].peak:IsShown() and not grid[2].peak:IsShown(),"All tied busiest slots are marked")
    check(grid[1].bar:IsShown() and grid[1].bar:GetWidth()>grid[2].bar:GetWidth(),"Bar length tracks availability distribution")
    grid[1].scripts.OnEnter(grid[1])
    check(#raid.env.GameTooltip.lines>=5,"Availability tooltip explains the period and breakdown")
    local count=#raid.frames
    for _=1,20 do UI.Refresh() end
    check(#raid.frames==count,"Distribution refresh reuses existing frames")
    check(raid:Click("Schedule"),"Schedule remains reachable")
    local search
    for _,f in ipairs(raid.frames) do if f.kind=="EditBox" and f:IsVisible() then search=f;break end end
    check(search~=nil,"Schedule search remains available")
    search:SetText("no matching member")
    check(raid:Text("No members match your search."),"Search fixture hides the schedule rows")
    check(raid:Click("Availability") and cells()[1].result.unpublished==7 and cells()[1].published==3,
        "Schedule filtering does not change overview denominators")
    check(raid:Click("Guild overview") and raid:Text("Guild composition"),"Guild composition remains available")
    check(raid:Click("Schedule") and raid:Click("My availability") and raid:Text("Save availability"),"Availability editor remains reachable")
    check(raid:Click("Back to roster") and raid:Click("Availability"),"Returning from editor preserves navigation")
    raid.name="Bob Hey";check(V.Publish(string.rep("0",21),"Tank","Healer"),"Update another schedule")
    raid.name="Alice Ember";D.RosterChanged();raid:Tick(.3)
    check(cells()[1].result.available==1 and cells()[1].result.unavailable==2,"Overview refreshes when schedules change")
    check(V.Publish(string.rep("0",21),"Healer","Damage"),"Clear the final available schedule")
    raid:Tick(.3)
    check(cells()[1].count:GetText()=="0" and cells()[1].percent:GetText()=="0%"
        and not cells()[1].peak:IsShown() and raid:Text("No available periods in the published schedules."),
        "All-empty published schedules show zero availability instead of unknown schedules")
    check(D.Join("1111222233334444"),"Change guild channel for distribution")
    raid:Tick(.3)
    check(#cells()==0 and raid:Click("Availability"),"Scope change resets overview navigation")
    check(cells()[1].published==0 and cells()[1].result.available==0 and cells()[1].result.unpublished==10,
        "New channel cannot retain availability from the old channel")
    check(not cells()[1].bar:IsShown() and not cells()[1].peak:IsShown(),"No schedules have no filled bars or best period")
end

-- Release notes display once per account/version, after safe world entry.
do
    local fresh=world()
    check(fresh.ns.UI.IsPageShown("news") and fresh.env.IWillRememberYouDB.lastSeenVersion=="1.7.0",
        "New version opens notes once and records the displayed version")
    check(fresh:Text("Raid availability overview") and fresh:Text("1.7.0"),"Current release notes describe the shipped feature")
    fresh.env.IWillRememberYouWindow:Hide();fresh:Tick(.5)
    check(not fresh.ns.UI.IsOpen(),"Closing release notes does not reopen them")
    local stored=copy(fresh.env.IWillRememberYouDB)
    local again=world(stored)
    check(not again.ns.UI.IsOpen(),"Same-version reload does not show notes again")
    local alt=world(stored,{name="Another Character"})
    check(not alt.ns.UI.IsOpen(),"Seen version applies across characters")
    again.env.SlashCmdList.IWILLREMEMBERYOU("news")
    check(again.ns.UI.IsPageShown("news"),"Slash command reopens notes manually")
    stored.lastSeenVersion="1.6.3"
    local updated=world(stored)
    check(updated.ns.UI.IsPageShown("news") and updated.env.IWillRememberYouDB.lastSeenVersion=="1.7.0",
        "Updating from an earlier version displays new notes")
    stored.lastSeenVersion="1.10.0"
    local downgrade=world(stored)
    check(not downgrade.ns.UI.IsOpen() and downgrade.env.IWillRememberYouDB.lastSeenVersion=="1.10.0",
        "Downgrades do not overwrite the newer seen version or show old notes")
    local early=world(nil,{startupSeconds=.1})
    check(not early.ns.UI.IsOpen() and not early.env.IWillRememberYouDB.lastSeenVersion,"Notes wait while world entry settles")
    early:Tick(2.2)
    check(early.ns.UI.IsPageShown("news"),"Notes open after world entry settles")
    local fighting=world(nil,{combat=true})
    check(not fighting.ns.UI.IsOpen() and not fighting.env.IWillRememberYouDB.lastSeenVersion,"Combat defers automatic notes")
    fighting.combat=false;fighting:Event("PLAYER_REGEN_ENABLED");fighting:Tick(.2)
    check(fighting.ns.UI.IsPageShown("news"),"Combat end permits pending notes")
    local busy=world(nil,{startupPage="report"})
    check(busy.ns.UI.IsPageShown("report") and not busy.env.IWillRememberYouDB.lastSeenVersion,"Automatic notes cannot replace an active report page")
    busy.env.IWillRememberYouWindow:Hide();busy:Tick(.3)
    check(busy.ns.UI.IsPageShown("news"),"Closing an active window gives pending notes an opportunity")
    local loading=world(nil,{startupPage="report"})
    loading.env.IWillRememberYouWindow:Hide();loading:Event("PLAYER_LEAVING_WORLD");loading:Tick(.3)
    check(not loading.ns.UI.IsOpen() and not loading.env.IWillRememberYouDB.lastSeenVersion,
        "Zoning cancels the opportunity from a queued window-close retry")
    loading:Event("PLAYER_ENTERING_WORLD");loading:Tick(2.3)
    check(loading.ns.UI.IsPageShown("news") and loading.env.IWillRememberYouDB.lastSeenVersion=="1.7.0",
        "Pending notes display once after the interrupted world transition settles")
    local future=world({version=2,guilds={},serial=0,lastSeenVersion="1.6.3"})
    check(not future.ns.UI.IsOpen() and future.env.IWillRememberYouDB.lastSeenVersion=="1.6.3","Read-only saved data suppresses automatic notes")
    future.ns.UI.ShowPage("news")
    check(future.ns.UI.IsPageShown("news") and future.env.IWillRememberYouDB.lastSeenVersion=="1.6.3","Manual notes work without mutating a future schema")
    fresh:Event("PLAYER_LEAVING_WORLD");fresh:Event("PLAYER_ENTERING_WORLD");fresh:Tick(3)
    check(not fresh.ns.UI.IsOpen() and #fresh.timers==0,"Later zoning does not reopen notes or retain retry timers")
end
print(checks.." complete addon smoke checks passed")
