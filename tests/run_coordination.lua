-- Lua 5.1: lua tests/run_coordination.lua [addon-directory]
-- Real signed guild transport for run coordination; no game or network.
local base=((arg or {})[1] or ".").."/"
local checks=0
local function check(value,message) assert(value,message);checks=checks+1 end
local MOD,floor=4294967296,math.floor
local and4,or4,xor4={},{},{}
for a=0,15 do
    and4[a],or4[a],xor4[a]={},{},{}
    for b=0,15 do
        local aa,bb,p,av,ov,xv=a,b,1,0,0,0
        for _=1,4 do
            local x,y=aa%2,bb%2
            if x==1 and y==1 then av=av+p end
            if x==1 or y==1 then ov=ov+p end
            if x~=y then xv=xv+p end
            aa,bb,p=floor(aa/2),floor(bb/2),p*2
        end
        and4[a][b],or4[a][b],xor4[a][b]=av,ov,xv
    end
end
local function bitOp(a,b,lookup)
    a,b=a%MOD,b%MOD
    local result,p=0,1
    for _=1,8 do result=result+lookup[a%16][b%16]*p;a,b,p=floor(a/16),floor(b/16),p*16 end
    return result
end
local bits={
    band=function(a,b) return bitOp(a,b,and4) end,
    bor=function(a,b) return bitOp(a,b,or4) end,
    bxor=function(a,b) return bitOp(a,b,xor4) end,
    bnot=function(a) return MOD-1-a%MOD end,
    rshift=function(a,n) return floor((a%MOD)/2^n) end,
    lshift=function(a,n) return (a%2^(32-n))*2^n end,
}
local CODE="0102030405060708"
local secret={}
local function network()
    local net={clock=0,clients={},sent={},pending={}}
    function net:rosterChanged()
        for _,c in ipairs(self.clients) do c.data.RosterChanged() end
    end
    function net:add(name)
        local c={name=name,guild="Example Guild",connected=true,rosterOnline=true,
            frames={},failTargets={},controls={},hiddenMembers={}}
        self.clients[#self.clients+1]=c
        local index,state=#self.clients,12345+#self.clients*97
        local maths={};for key,value in pairs(math) do maths[key]=value end
        maths.random=function(a,b)
            state=(state*48271)%2147483647
            local value=state/2147483647
            if a==nil then return value elseif b==nil then return 1+floor(value*a) end
            return a+floor(value*(b-a+1))
        end
        local function roster()
            local result={}
            for _,other in ipairs(net.clients) do
                if other.guild==c.guild and not c.hiddenMembers[other.name] then result[#result+1]=other end
            end
            return result
        end
        local env=setmetatable({
            bit=bits,math=maths,issecretvalue=function(v) return v==secret end,
            GetBuildInfo=function() return "1.60","00000","",16001 end,
            GetCurrentRegion=function() return 3 end,
            GetRealmName=function() return "Evergreen" end,
            GetNormalizedRealmName=function() return "Evergreen" end,
            GetRealmID=function() return 12 end,
            UnitGUID=function() return ("Player-12-%08x"):format(index) end,
            UnitName=function(unit)
                if unit=="player" then return c.name end
                local n=type(unit)=="string" and tonumber(unit:match("^party(%d+)$"))
                if n then
                    for _,other in ipairs(net.clients) do
                        if other~=c and other.guild==c.guild then n=n-1;if n==0 then return other.name end end
                    end
                end
            end,
            UnitClass=function() return "Priest","PRIEST" end,
            UnitLevel=function() return 60 end,
            UnitFactionGroup=function() return "Alliance" end,
            IsInGuild=function() return c.guild~=nil end,
            IsInRaid=function() return false end,
            GetGuildInfo=function() return c.guild,"Member",1,"Evergreen" end,
            GetNumGuildMembers=function() return #roster() end,
            GetGuildRosterInfo=function(i)
                local member=roster()[i]
                if member then return member.name,"Member",1,60,"Priest","","","",member.rosterOnline,0,"PRIEST" end
            end,
            GetTime=function() return net.clock end,
            time=function() return 1796500000+floor(net.clock) end,
            GetServerTime=function() return 1796500000+floor(net.clock) end,
            CreateFrame=function()
                local frame={events={},scripts={}}
                function frame:RegisterEvent(event) self.events[event]=true end
                function frame:SetScript(event,fn) self.scripts[event]=fn end
                c.frames[#c.frames+1]=frame
                return frame
            end,
            Enum={SendAddonMessageResult={Success=0,AddonMessageThrottle=3,TargetOffline=12}},
        },{__index=_G})
        env._G=env
        env.C_ChatInfo={
            RegisterAddonMessagePrefix=function() return true end,
            IsAddonMessagePrefixRegistered=function() return true end,
            SendAddonMessage=function(prefix,message,distribution,target)
                local result=distribution=="WHISPER" and c.failTargets[target] or 0
                local packet={from=c,prefix=prefix,message=message,distribution=distribution,target=target,
                    guild=c.guild,result=result,at=net.clock}
                net.sent[#net.sent+1]=packet
                if result==0 then net.pending[#net.pending+1]=packet end
                return result
            end,
        }
        local ns={Version="1.6.0"}
        function ns.Changed(isLocal,record) if isLocal and ns.Sync then ns.Sync:Changed(record) end end
        function ns.ChannelChanged() if ns.Sync then ns.Sync:Reset() end end
        for _,file in ipairs({"Data.lua","Availability.lua","Shared.lua","Sync.lua"}) do
            setfenv(assert(loadfile(base..file)),env)("IWillRememberYou",ns)
        end
        ns.Shared.Register("fixture",{Validate=function(_,v) return type(v)=="table" and type(v.text)=="string" end})
        ns.Shared.OnControl("probe",function(sender,value) c.controls[#c.controls+1]={sender=sender,value=value} end)
        ns.Data.Init();assert(ns.Data.Join(CODE))
        c.env,c.ns,c.data,c.sync,c.shared=env,ns,ns.Data,ns.Sync,ns.Shared
        self:rosterChanged()
        return c
    end
    function net:inject(to,sender,message,distribution)
        for _,f in ipairs(to.frames) do
            if f.events.CHAT_MSG_ADDON and f.scripts.OnEvent then
                f.scripts.OnEvent(f,"CHAT_MSG_ADDON","IWRY3",message,distribution or "WHISPER",sender)
            end
        end
    end
    function net:step()
        self.clock=self.clock+.25
        for _,c in ipairs(self.clients) do
            if c.connected then
                for _,f in ipairs(c.frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f,.25) end end
            end
        end
        local packets=self.pending;self.pending={}
        for _,packet in ipairs(packets) do
            if not self.drop or not self.drop(packet) then
                for _,to in ipairs(self.clients) do
                    if to~=packet.from and to.connected and
                        ((packet.distribution=="GUILD" and to.guild==packet.guild) or
                         (packet.distribution=="WHISPER" and to.name==packet.target)) then
                        self:inject(to,packet.from.name,packet.message,packet.distribution)
                    end
                end
            end
        end
    end
    function net:steps(count) for _=1,count do self:step() end end
    function net:untilTrue(test,count)
        for _=1,count or 600 do if test() then return true end;self:step() end
        return test()
    end
    return net
end
local function peer(c,name)
    for _,p in ipairs(c.sync:FeaturePeers()) do if p.name==name then return p end end
end
local function attempts(net,from,target,start)
    local result=0
    for i=start or 1,#net.sent do
        local p=net.sent[i]
        if p.from==from and p.distribution=="WHISPER" and p.target==target then result=result+1 end
    end
    return result
end
local function probe(c,p,id)
    return c.sync:SendFeature(p,"C/probe/"..("%012x"):format(id).."/1/1/t")
end
local function report(c,note)
    local ok,r=c.data.AddReport("Example Adventurer",c.name,"Helpful teammate",note or "A shared test report.","positive")
    assert(ok,r);return r
end
local function connectedPeers(net,a,b,c)
    return net:untilTrue(function() return peer(a,b.name) and peer(b,a.name) and
        (not c or (peer(a,c.name) and peer(c,a.name))) end)
end

local net=network()
local a,b,c,d=net:add("Amber Dawn"),net:add("Birch Vale"),net:add("Cedar Wind"),net:add("Dawn Reed")
check(net:untilTrue(function()
    return #a.sync:FeaturePeers()==3 and #b.sync:FeaturePeers()==3 and #c.sync:FeaturePeers()==3 and #d.sync:FeaturePeers()==3
end),"Four grouped guild clients authenticate their actual H3/E3 sessions")
local allow=false
for _,client in ipairs({a,b,c,d}) do
    client.env.IsInInstance=function() return true,"party" end
    client.env.GetInstanceInfo=function() return "Example Dungeon","party",1,"Normal",5,false,false,36 end
    client.env.IsInGroup=function() return true end
    client.emitted={hello=0,offer=0};client.received={hello=0,offer=0}
    local sendControl=client.shared.SendControl
    client.shared.SendControl=function(kind,body)
        if kind=="run" then
            if not allow then return false end
            client.emitted[body.op]=(client.emitted[body.op] or 0)+1
        end
        return sendControl(kind,body)
    end
    local register=client.shared.OnControl
    client.shared.OnControl=function(kind,fn)
        register(kind,function(sender,body)
            if kind=="run" then client.received[body.op]=(client.received[body.op] or 0)+1 end
            return fn(sender,body)
        end)
    end
    setfenv(assert(loadfile(base.."Runs.lua")),client.env)("IWillRememberYou",client.ns)
    client.ns.Runs.Event("GROUP_JOINED",2,"Party-Example")
    check(client.ns.Runs.Current().partyGUID=="Party-Example","Current run captures shared party identity")
    -- Isolate requests from periodic sampling so every following packet is a
    -- consequence of the one explicit hello, not a 30-second heartbeat.
    client.frames[#client.frames].scripts.OnUpdate=nil
end
allow=true
local function hello(client,changes)
    local body={op="hello",party="Party-Example",map=36,difficulty=1}
    for key,value in pairs(changes or {}) do body[key]=value end
    return client.shared.SendControl("run",body)
end
local function emitted(kind)
    local n=0;for _,client in ipairs({a,b,c,d}) do n=n+client.emitted[kind] end;return n
end
check(hello(b),"One follower's run hello is queued to its grouped peers")
check(net:untilTrue(function() return b.ns.Runs.Current().sharedID==a.ns.Runs.Current().sharedID and
    c.ns.Runs.Current().sharedID==a.ns.Runs.Current().sharedID and d.ns.Runs.Current().sharedID==a.ns.Runs.Current().sharedID end,120),
    "Coordinator's reply supplies the same run identity to every follower")
net:steps(80)
check(emitted("hello")==1,"Followers never rebroadcast another follower's hello")
check(a.emitted.offer==1 and b.emitted.offer==0 and c.emitted.offer==0 and d.emitted.offer==0,
    "Only the elected coordinator answers the request")
check(b.ns.Runs.Current().coordinator==a.name and c.ns.Runs.Current().coordinator==a.name,
    "Followers recognize the elected coordinator's offer")
local function runPackets()
    local n=0;for _,packet in ipairs(net.sent) do if packet.message:find("/C/run/",1,true) then n=n+1 end end;return n
end
local sent=runPackets();net:steps(40)
check(runPackets()==sent,"Single-hello exchange becomes quiescent rather than generating run traffic forever")

local syncFrame
for _,frame in ipairs(a.frames) do if frame.events.CHAT_MSG_ADDON then syncFrame=frame;break end end
assert(syncFrame)
local before=a.emitted.offer
syncFrame.scripts.OnEvent(syncFrame,"PLAYER_LEAVING_WORLD")
a.ns.Runs.NewRun()
check(a.ns.Runs.Current()~=nil and a.ns.Runs.Current().partyGUID=="Party-Example",
    "Zoning preserves local run identity and membership collection")
check(a.emitted.offer==before and a.ns.Runs.Current().coordinatedAt==nil,
    "Loading does not elect a coordinator, send controls or consume the coordination retry window")
syncFrame.scripts.OnEvent(syncFrame,"PLAYER_ENTERING_WORLD")
net:steps(4);a.ns.Runs.Capture()
check(a.emitted.offer==before,"Run coordination waits through the post-load settling interval")
net:steps(5);a.ns.Runs.Capture()
check(a.emitted.offer==before+1,"Local run coordinates after loading without waiting a full heartbeat period")
net:steps(24)

local offers=a.emitted.offer
for _,changes in ipairs({{party="Party-Other"},{map=99},{difficulty=2}}) do
    check(hello(b,changes),"Boundary-test hello is sent through authenticated transport")
    net:steps(24)
    check(a.emitted.offer==offers,"A different party, map or difficulty cannot trigger a run offer")
end
local prior=a.ns.Runs.Current().sharedID
check(c.shared.SendControl("run",{op="offer",party="Party-Example",map=36,difficulty=1,
    id=string.rep("f",24),started=c.env.GetServerTime()}),"Follower's unauthorized run offer is delivered")
net:steps(24)
check(a.ns.Runs.Current().sharedID==prior and b.ns.Runs.Current().sharedID==prior,
    "A noncoordinator cannot replace the agreed run identity")

-- A request queued in the old guild scope cannot receive a reply after the
-- local run switches channels, even though the group still exists.
check(hello(b),"Queue hello before coordinator changes channel")
assert(a.data.Join("AABBCCDDEEFF0011"));a.ns.Runs.ScopeChanged()
net:steps(24)
check(a.emitted.offer==offers,"Guild channel scope change prevents old-session run replies")
assert(a.data.Join(CODE));a.ns.Runs.ScopeChanged()
a.ns.Runs.NewRun()
check(connectedPeers(net,a,b,c),"Coordinator reauthenticates after returning to original channel")
net:steps(40)
offers=a.emitted.offer
check(hello(b),"Queue hello immediately before sender leaves guild")
b.guild="Other Example Guild";net:rosterChanged()
net:steps(32)
check(a.emitted.offer==offers,"Removed guild member cannot trigger coordinator replies")
check(not a.data.IsGuildMember(b.name),"Membership exclusion is exercised on the real roster")

print("run coordination: "..checks.." checks passed")

