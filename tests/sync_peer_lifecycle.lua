-- Lua 5.1: lua tests/sync_peer_lifecycle.lua [addon-directory]
-- Exercise real signed presence, ledger pulls, feature queues and peer retirement.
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
local a,b,c=net:add("Amber Dawn"),net:add("Birch Vale"),net:add("Cedar Wind")
check(connectedPeers(net,a,b,c),"Fixture establishes real signed H3/E3 peers")
check(a.data.GuildMemberOnline(b.name)==true,"Online guild peer has explicit true presence")
local historical=report(a)
check(net:untilTrue(function() return b.data.Records()[historical.id] and c.data.Records()[historical.id] end),
    "Fixture baseline ledger sync succeeds before lifecycle changes")
local stale=assert(peer(a,b.name))
check(probe(a,stale,1) and probe(a,stale,2) and probe(a,stale,3),"Queue multiple features before peer leaves")
b.connected,b.rosterOnline=false,false;net:rosterChanged()
check(a.data.IsGuildMember(b.name) and a.data.GuildMemberOnline(b.name)==false,
    "Offline guild member retains historical membership while presence becomes false")
check(not peer(a,b.name),"Offline peer is removed from active feature recipients immediately")
check(not probe(a,stale,4),"Caller cannot queue a new whisper using an offline peer reference")
local start=#net.sent+1
local healthyBefore=#c.controls
check(probe(a,assert(peer(a,c.name)),5),"An unrelated online peer remains eligible")
check(net:untilTrue(function() return #c.controls>healthyBefore end,80),"Online peer traffic continues while offline queue is discarded")
net:steps(160)
check(attempts(net,a,b.name,start)==0,"No outgoing whisper attempts target explicitly offline member")
check(a.data.Records()[historical.id]~=nil,"Retiring offline peer does not delete historical ledger data")
check(a.sync:Status()~="Game declined a sync message","Roster-driven retirement is not a global transport failure")

b.rosterOnline=nil;net:rosterChanged()
check(a.data.GuildMemberOnline(b.name)==nil and a.data.IsGuildMember(b.name),
    "Unknown online flag remains unknown and does not erase guild membership")
b.rosterOnline=secret;net:rosterChanged()
check(a.data.GuildMemberOnline(b.name)==nil,"Restricted online flag is never treated as true or false")
b.connected,b.rosterOnline=true,true;net:rosterChanged();b.sync:Reset()
check(connectedPeers(net,a,b,c),"Fresh signed presence reconnects the formerly offline peer")
local reconnected=assert(peer(a,b.name))
check(reconnected~=stale and not probe(a,stale,6),"Retired peer objects cannot be reused after reconnect")
check(#b.controls==0,"Previously queued offline probes are not replayed into the new session")
check(probe(a,reconnected,7),"A new-session message can be queued")
check(net:untilTrue(function() return #b.controls==1 end,80),"Reconnected peer receives newly queued traffic")

-- Removing and renaming roster identities must invalidate their exact addresses.
stale=assert(peer(a,b.name));check(probe(a,stale,8),"Queue before guild departure")
b.guild="Other Example Guild";net:rosterChanged();start=#net.sent+1
check(not a.data.IsGuildMember(b.name) and not peer(a,b.name),"Former guildmate is excluded from current peers")
net:steps(30)
check(attempts(net,a,b.name,start)==0,"Queued messages to a removed guildmate are discarded")
b.guild="Example Guild";net:rosterChanged();b.sync:Reset()
check(connectedPeers(net,a,b,c),"Returning member can establish another fresh session")
local oldName=b.name
stale=assert(peer(a,oldName));check(probe(a,stale,9),"Queue before roster rename")
b.name="Birch Meadow";net:rosterChanged();b.sync:Reset();start=#net.sent+1
check(not a.data.IsGuildMember(oldName) and a.data.IsGuildMember(b.name),"Renamed roster identity replaces previous member name")
check(connectedPeers(net,a,b,c),"Renamed member's signed presence establishes its new address")
net:steps(30)
check(attempts(net,a,oldName,start)==0,"No outgoing whispers use the retired name after rename")

-- A TargetOffline return is authoritative even while the roster is stale.
local failNet=network()
local first,failed,healthy=failNet:add("Maple Brook"),failNet:add("Pine Ridge"),failNet:add("Willow Star")
check(connectedPeers(failNet,first,failed,healthy),"Failure fixture authenticates all peers")
failNet:steps(30)
local failedPeer=assert(peer(first,failed.name))
local missing=report(failed,"Record starts a pull which must not survive target retirement.")
failNet.drop=function(packet)
    return packet.from==failed and packet.target==first.name and packet.message:match("^[IDid]/")~=nil
end
check(failNet:untilTrue(function() return first.sync:Status()=="Syncing with "..failed.name end,120),
    "Fixture starts a real outstanding ledger pull before transport failure")
check(not first.data.Records()[missing.id],"Dropped response leaves pull unfinished")
check(probe(first,failedPeer,10) and probe(first,failedPeer,11) and probe(first,failedPeer,12),
    "Multiple queued messages target the about-to-fail peer")
failed.connected=false -- Intentionally retain rosterOnline=true to model stale roster.
first.failTargets[failed.name]=12
start=#failNet.sent+1
check(failNet:untilTrue(function() return attempts(failNet,first,failed.name,start)>0 end,120),
    "Native transport returns TargetOffline to a real queued whisper")
check(attempts(failNet,first,failed.name,start)==1,"The first TargetOffline is observed once")
check(not peer(first,failed.name) and not probe(first,failedPeer,13),
    "TargetOffline retires the peer despite its stale online roster flag")
check(first.data.IsGuildMember(failed.name) and first.data.GuildMemberOnline(failed.name)==true,
    "Transport retirement does not falsify the guild membership or cached roster")
check(first.sync:Status()~="Syncing with "..failed.name,"Retirement clears outstanding pull status")
check(first.sync:Status()~="Game declined a sync message","TargetOffline does not globally block healthy peer traffic")
healthyBefore=#healthy.controls
check(probe(first,assert(peer(first,healthy.name)),14),"Healthy peer stays queueable after another target fails")
check(failNet:untilTrue(function() return #healthy.controls>healthyBefore end,20),
    "Healthy peer receives traffic promptly without a global failure backoff")
failNet:steps(180)
check(attempts(failNet,first,failed.name,start)==1,"Retired target has no queued retries or timed pull retries")
check(not first.data.Records()[missing.id],"Retirement does not fabricate completion of an unfinished pull")
failed.connected=true;first.failTargets[failed.name]=nil;failNet.drop=nil
failed.sync:Reset();failNet:rosterChanged()
check(connectedPeers(failNet,first,failed,healthy),"Fresh signed H3/E3 reconnects transport-retired peer")
check(failNet:untilTrue(function() return first.data.Records()[missing.id]~=nil end,240),
    "A fresh session resumes legitimate ledger synchronization")
check(#failed.controls==0,"Discarded pre-failure queue is not replayed after transport reconnect")
check(probe(first,assert(peer(first,failed.name)),15),"Fresh messages are allowed after successful reconnect")
check(failNet:untilTrue(function() return #failed.controls==1 end,80),"Reconnected target receives only the newly requested probe")

print("sync peer lifecycle: "..checks.." checks passed")
