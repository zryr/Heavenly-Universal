-- From the repository root, run lua5.4 tests/AutoWalker.spec.lua
-- Pure Lua mocks. No Roblox client, network requests or third-party dependencies.
-- The first suite checks control flow. The second integrates simplified gravity
-- and horizontal acceleration on five static courses at six frame rates.
-- Island trials also model lateral steering and staggered platform edges.
-- All suites use a point avatar and synthetic ground. Test actual contact physics,
-- moving platforms, input handling and rendering separately in Roblox Studio.
local file=assert(io.open("AutoWalker.lua","r"))
local walker=file:read("*a")
file:close()
local simulation=[====[
ColorSequence={new=function(a,b) return {} end}
local now, tasks=0,{}
local os={clock=function() return now end}
local function signal()
 local ev={callbacks={}}
 function ev:Connect(fn)
   local token={fn=fn}
   function token:Disconnect() self.fn=nil end
   table.insert(self.callbacks,token)
   return token
 end
 function ev:Fire(...) for _,v in ipairs(self.callbacks) do if v.fn then v.fn(...) end end end
 function ev:Wait() coroutine.yield() end
 return ev
end
task={wait=coroutine.yield,spawn=function(fn) table.insert(tasks,coroutine.create(fn)) end}
task.delay=function(t,fn) task.spawn(function() local endat=now+t repeat coroutine.yield() until now>=endat fn() end) end
local table=setmetatable({},{__index=table})
local math=setmetatable({},{__index=math})
table.find=function(t,v) for i,u in ipairs(t) do if u==v then return i end end end
table.clone=function(t) local u={} for k,v in pairs(t) do u[k]=v end return u end
math.clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
warn=print
local vec={}
Vector3={new=function(x,y,z) return setmetatable({X=x,Y=y,Z=z},vec) end}
Vector3.zero=Vector3.new(0,0,0)
function vec.__add(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
function vec.__sub(a,b) return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
function vec.__mul(a,n) return Vector3.new(a.X*n,a.Y*n,a.Z*n) end
function vec:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
function vec.__index(a,k)
 if k=='Magnitude' then return math.sqrt(a:Dot(a)) end
 if k=='Unit' then return a*(1/a.Magnitude) end
 return vec[k]
end
local function dim2(x,y,w,h) return {X={Offset=y},Y={Offset=h}} end
UDim2={new=dim2,fromOffset=function(x,y) return dim2(0,x,0,y) end}
UDim={new=dim2}
Color3={fromRGB=function(r,g,b) return r end}
Enum=setmetatable({RenderPriority={Input={Value=100}}},{__index=function(t,k) return setmetatable({},{__index=function(_,v) return v end}) end})
RaycastParams={new=function() return {} end}
local function obj()
 local o={AbsoluteSize={X=640,Y=480},InputBegan=signal(),InputEnded=signal(),InputChanged=signal(),Destroying=signal(),FocusLost=signal(),Activated=signal(),Event=signal()}
 function o:FindFirstChild() end
 function o:GetPropertyChangedSignal() return signal() end
 function o:ClearAllChildren() end
 function o:Destroy() self.Destroying:Fire() end
 return o
end
Instance={new=obj}
local char={Parent={}}
local root={Position=Vector3.new(0,3,0),Parent=char}
local hum={Parent=char,Health=100,FloorMaterial='Grass',dir=Vector3.zero}
function hum:Move(v) self.dir=v end
function char:FindFirstChildOfClass() return hum end
function char:FindFirstChild() return root end
local pl={Character=char,CharacterAdded=signal(),CharacterRemoving=signal(),WaitForChild=obj}
local rs={Heartbeat=signal(),BindToRenderStep=function(self,id,prio,fn) self.render=fn end,UnbindFromRenderStep=function(self) self.render=nil end}
local input=obj()
input.TouchTapInWorld=signal()
input.GetFocusedTextBox=function() return nil end
local pf={computes=0}
function pf:CreatePath()
 local p={Blocked=signal(),Destroy=function() end}
 function p:ComputeAsync(a,b)
   pf.computes=pf.computes+1
   pf.current=self
   coroutine.yield()
   self.Status=(pf.fail or (pf.shore and b.X>0)) and "Fail" or "Success"
   local start=Vector3.new(a.X,0,a.Z)
   local count=math.max(1,math.ceil((start-b).Magnitude/4))
   self.pts={}
   for k=0,count do table.insert(self.pts,{Position=start+(b-start)*(k/count),Action='Walk'}) end
   if pf.height then
      for _,node in ipairs(self.pts) do
         local p=node.Position
         node.Position=Vector3.new(p.X,pf.height(p.X,p.Z) or p.Y,p.Z)
      end
   end
   if pf.jump and self.pts[2] then self.pts[2].Action="Jump" end
 end
 function p:GetWaypoints() return self.pts end
 return p
end
local services={Players={LocalPlayer=pl,GetPlayers=function() return {pl} end},RunService=rs,UserInputService=input,PathfindingService=pf}
game={GetService=function(_,name) return services[name] end}
local function ground(x,z) return 0 end
workspace={Gravity=196.2}
function workspace:Raycast(p,d)
 if d.Y>=0 then return nil end
 local a=p+d
 local y=ground(a.X,a.Z)
 if y and y>=a.Y and y<=p.Y then return {Position=Vector3.new(a.X,y,a.Z),Normal=Vector3.new(0,1,0)} end
end
function workspace:Blockcast(p,size,d) return self.blocked or self.ceiling and math.abs(d.X)>1 and p.Y<self.ceiling end
function hum:GetState() return self.Sit and "Seated" or "Running" end
function hum:ChangeState(s)
 if s=="Jumping" then
    self.attempts=(self.attempts or 0)+1
    if self.reject and self.reject>0 then self.reject=self.reject-1 self.Jump=false
    else self.SeatPart=nil self.Jump=true end
 end
end
hum.WalkSpeed=16 hum.UseJumpPower=true hum.JumpPower=50
local tweenCount=0
CFrame={new=function(p) return p end}
TweenInfo={new=function(t) return t end}
services.TweenService={Create=function(self,r,t,props)
 if not props.CFrame then
    return {Play=function() for key,value in pairs(props) do r[key]=value end end}
 end
 tweenCount=tweenCount+1
 local tw={PlaybackState="Idle"}
 function tw:Play()
    self.PlaybackState="Playing"
    local st,ts=r.Position,now
    task.spawn(function()
      while self.PlaybackState=="Playing" do
       local f=math.min(1,(now-ts)/t)
       r.Position=st+(props.CFrame-st)*f
       if f==1 then self.PlaybackState="Completed" return end
       coroutine.yield()
      end
    end)
 end
 function tw:Cancel() self.PlaybackState="Cancelled" end
 function tw:Destroy() end
 return tw
end}
local jumps,air=0,0
local function tick(n)
 for i=1,n do
   now=now+.05
   for k=#tasks,1,-1 do
     local ok,msg=coroutine.resume(tasks[k])
     assert(ok,msg)
     if coroutine.status(tasks[k])=='dead' then table.remove(tasks,k) end
   end
   root.CFrame=root.Position
   if rs.render then rs.render(.05) end
   if hum.Jump then air=10 jumps=jumps+1 hum.Jump=false end
   hum.FloorMaterial=air>0 and 'Air' or 'Grass'
   air=math.max(0,air-1)
   root.Position=root.Position+hum.dir*.8
   if air==0 and hum.FloorMaterial=="Air" then
      local y=ground(root.Position.X,root.Position.Z)
      if y then root.Position=Vector3.new(root.Position.X,y+3,root.Position.Z) else root.Position=Vector3.new(root.Position.X,-50,root.Position.Z) end
   end
   root.CFrame=root.Position
   rs.Heartbeat:Fire(.05)
 end
end

]====]
local function execute(name,suite,fixture)
    local env=setmetatable({}, {__index=_G})
    local chunk=assert(load(simulation.."\n"..(fixture or "").."\n"..walker.."\n"..suite,name,"t",env))
    chunk()
end
execute("AutoWalker checks",[====[
local function runTests()
options.autoRetry=false options.hop=0 options.drift=0 -- isolate manual retry and pure detour behavior
local function point(x,z) return {pos=Vector3.new(x,0,z or 0),enabled=true,name=tostring(x)} end
local a,b,c=point(60),point(42,10),point(22)
add(a) add(b) add(c)
local function check(cond,msg) assert(cond,msg.." / "..status.Text) print("OK",msg) end
check(choose({},'Random',a,nil,math.random)==nil,'empty')
check(choose(list,'In order',a,c,math.random)==a,'wrap')
c.enabled=false
check(choose(list,'Random',b,b,math.random)==a,'random skip')
check(choose(list,'Single',c,nil,math.random)==nil,'disabled')
check(not detour(list,a,Vector3.new(30,0,0),a.pos,0,resolve,math.random),'0 percent')
start(a) tick(120)
check(not current and status.Text:match("Arrived") and pf.computes==1,'normal path')
root.Position=Vector3.new(0,3,0)
human,chance=true,100
start(a) tick(38)
check(current and current.via==b,'midway diversion')
tick(100)
check(not current and status.Text:match('Arrived') and pf.computes==4,'return once')
human=false
start(b) tick(5) pause() local x=root.Position tick(20)
check(paused and root.Position.X==x.X,'pause')
start(b,paused) tick(80)
check(status.Text:match('Arrived'),'resume')
start(a) tick(1) stop('abort') tick(10)
check(not current and status.Text=='abort','cancel pending path')
start(a) tick(4) pf.current.Blocked:Fire(20) tick(80)
check(status.Text:match('Arrived'),'replan on block')
start(b) tick(5) input.InputBegan:Fire({KeyCode='W'},false) tick(40)
check(paused and paused.item==b and status.Text:match('Paused') and not current,'manual override preserves progress')
local countBefore=pf.computes
ground=function() end -- No observed landing for either planner.
parkour=false tweenOn=false pf.fail=true start(c.enabled and c or b) tick(65)
check(paused and pf.computes==countBefore+2,'bounded retries')
ground=function() return 0 end
pf.fail=false parkour=true tweenOn=true
stop("reset")
auto=true delay=2
spawnState.arm(selected) resetCharacter(char) spawned(char) tick(12) stop('cancel') tick(60)
check(not pending and not current and status.Text=='cancel','cancel countdown')
spawnState.arm(selected) resetCharacter(char) spawned(char) tick(60)
check(pf.computes==countBefore+3,'one respawn')
stop("done")
local course={name="Jump",steps={{pos=feet(root)},{jump=true,from=feet(root),pos=feet(root)+Vector3.new(6,0,0)}},enabled=true}
add(course) start(course) tick(70)
check(jumps==1 and status.Text:match('Arrived'),'recorded leap')
for i=1,20 do start(a) tick(1) stop('ok') end
tick(20) check(#tasks==0,'20 cancellations')
root.Position=Vector3.new(0,3,0)
human,chance=true,100
start(a) tick(38) b.enabled=false tick(140)
check(status.Text:match("Arrived") and (feet(root)-a.pos).Magnitude<3,"disable mid-detour")
b.enabled=true
local far=point(250)
check(not detour({a,far},a,Vector3.new(31,0,0),a.pos,100,resolve,math.random),"reject far detour")
local rec={steps={{pos=feet(root)}},root=root,last=feet(root),began=now}
recording=rec
hum.dir=Vector3.new(1,0,0) tick(20) hum.dir=Vector3.zero tick(14)
hum.dir=Vector3.new(0,0,1) tick(12) hum.dir=Vector3.zero finishRecord()
local found=false for _,s in ipairs(selected.steps) do if s.wait and s.wait>.4 then found=true end end check(#selected.steps>=3 and found,"record turn and wait")
start(selected) tick(150) check(status.Text:match("Arrived"),"replay saved walk")
start(a) tick(3) pl.CharacterRemoving:Fire(char) tick(6)
check(not current and pending and pending.item==a,"death retains active route")
pl.CharacterAdded:Fire(char)
local function reset()
    stop("reset")
    hum.Sit=false hum.SeatPart=nil hum.attempts=0 hum.reject=0 hum.FloorMaterial='Grass'
    root.Position=Vector3.new(0,3,0)
    root.CFrame=root.Position
    ground=function() return 0 end
    workspace.blocked=false workspace.ceiling=nil
    air=0 pf.fail=false pf.jump=false parkour=true tweenOn=true autoStand=true
    human=false
    tick(3)
end
reset()
hum.reject=1 pf.jump=true
ground=function(x) if x<=1.5 or x>=3.25 then return 0 end end
start(a) tick(250)
check(hum.attempts>=2 and status.Text:match("Arrived"),"retry rejected jump")
reset()
start(a) tick(10) hum.Sit=true hum.SeatPart={} tick(140)
check(not seated(hum) and hum.attempts>=1 and status.Text:match("Arrived"),"unexpected seat during travel")
reset()
hum.SeatPart={} hum.Sit=true
start(a) tick(150)
check(status.Text:match("Arrived") and not hum.Sit,"start seated")
reset()
local chair={IsDescendantOf=function() return true end,Position=Vector3.new(10,0,0),Sit=function(self,h) h.Sit=true h.SeatPart=self end}
local seatItem={steps={{pos=chair.Position,seat=chair,wait=2},{pos=Vector3.new(20,0,0)}}}
add(seatItem) start(seatItem) tick(22)
check(hum.SeatPart==chair and hum.attempts==0,"recorded seat retained")
tick(100) check(status.Text:match("Arrived") and hum.attempts==1,"exit planned seat")
reset()
pf.fail=true
ground=function(x,z) if x<3 or x>7 then return 0 end end
local gap=point(13)
add(gap) start(gap) tick(150)
check(hum.attempts>0 and status.Text:match("Arrived") and tweenCount==0,"parkour gap without navmesh")
reset()
pf.fail=true
ground=function(x,z) if x<3 then return 0 elseif x>=5 and x<9 then return 3 elseif x>=11 then return 6 end end
local ledge={pos=Vector3.new(12,6,0)}
add(ledge) start(ledge) tick(180)
check(hum.attempts>=2 and status.Text:match("Arrived") and tweenCount==0,"multi platform ledge ascent")
reset()
pf.fail=true
local tower={pos=Vector3.new(30,40,0)}
ground=function(x,z) return x>27 and 40 or 0 end
workspace.ceiling=42
add(tower) start(tower) tick(180)
check(tweenCount==3 and status.Text:match("Arrived"),"tall target up over and down")
reset()
pf.fail=true ground=function(x,z) return x>27 and 40 or 0 end workspace.blocked=true
start(tower) tick(100)
check(paused and status.Text:match("obstructed") and tweenCount==3,"solid obstructions prevent tween")
reset()
pf.fail=true ground=function(x,z) return x>27 and 40 or 0 end start(tower) tick(45)
check(current and current.tween,"tween underway")
local savedPosition=root.Position stop("Stop") tick(100)
check(root.Position.Y==savedPosition.Y,"cancel tween")
reset()
pf.fail=true tweenOn=false start(tower) tick(100)
check(paused and status.Text:match("Tween off"),"disable fallback")
reset()
pf.fail=true start(tower) tick(105)
check(paused and status.Text:match("No safe landing"),"reject missing floor")
reset()
local chairRoute={pos=chair.Position,seat=chair}
add(chairRoute) start(chairRoute) tick(55)
check(hum.SeatPart==chair and hum.attempts==0,"intentional seat target")
reset()
pf.fail=true
local prevTweens=tweenCount
ground=function(x,z)
    if x<3 and math.abs(z)<2 then return 0 end
    if x>3.5 and x<8 and z>2 and z<6 then return 3 end
    if x>9 and math.abs(z)<2 then return 6 end
end
local turn={pos=Vector3.new(11,6,0)}
add(turn) start(turn) tick(160)
check(status.Text:match("Arrived") and tweenCount==prevTweens and hum.attempts>=2,"angled stepping stone")
reset()
pf.fail=true start(tower) tick(15) stop("Search stopped") tick(100)
check(status.Text=="Search stopped" and not current and prevTweens==tweenCount,"stop during platform search")
reset()
local pickedPart={Size=Vector3.new(6,10,6),Position=Vector3.new(10,5,0),
    CFrame={RightVector=Vector3.new(1,0,0),UpVector=up,LookVector=Vector3.new(0,0,1),
    PointToObjectSpace=function(self,p) return p end,PointToWorldSpace=function(self,p) return p end},
    IsDescendantOf=function() return true end,FindFirstAncestorOfClass=function() return nil end,
    IsA=function(self,k) return k=="BasePart" end}
local origCast=workspace.Raycast
workspace.CurrentCamera={ViewportPointToRay=function() return {Origin=Vector3.new(0,3,0),Direction=Vector3.new(1,0,0)} end}
function workspace:Raycast(p,d)
    if d.X>0 then return {Position=Vector3.new(7,3,0),Normal=Vector3.new(-1,0,0),Instance=pickedPart} end
    return {Position=Vector3.new(10,10,0),Normal=up,Instance=pickedPart}
end
picking=true topPick=true pick({X=4,Y=4})
check(selected.pos.Y==10,"select top from side tap")
workspace.Raycast=origCast
reset()
pf.fail=true tweenOn=false
ground=function(x,z)
    if math.abs(z)>.98 then return nil end
    if x<=2.7 or x>=8.75 then return 0 end
end
local lip=point(15)
add(lip) start(lip) tick(150)
check(status.Text:match("Arrived") and hum.attempts>0,"long gap at lip")
reset()
pf.fail=true tweenOn=false
ground=function(x,z)
    if math.abs(z)>.92 then return nil end
    if x<=2 or (x>=6.15 and x<=7.1) or x>=12.2 then return 0 end
end
local narrow=point(16)
add(narrow) start(narrow) tick(150)
check(status.Text:match("Arrived") and hum.attempts>=2,"narrow middle stone without tween")
reset()
local original={
 {pos=Vector3.new(0,0,0),wait=.3},
 {pos=Vector3.new(4,0,0),takeoff=true},
 {pos=Vector3.new(10,0,0),jump=true,from=Vector3.new(4,0,0),wait=.22},
 {pos=Vector3.new(15,0,0)}}
local journey={name="Tour",steps=original}
add(journey)
check(reverseRow.Visible and not journey.reverse,"reverse option for recordings")
reverseRow.Activated:Fire()
local backwards=playback(journey)
check(journey.reverse and resolve(journey).X==0 and backwards[1].pos.X==15 and backwards[3].from.X==10 and backwards[3].pos.X==4,"reverse jumps and endpoint")
check(backwards[2].wait==.22 and backwards[4].wait==.3 and backwards[2].takeoff,"reverse preserves pauses")
root.Position=Vector3.new(15,3,0)
start(journey) tick(180)
check(status.Text:match("Arrived") and hum.attempts==1 and root.Position.X<1.65,"end to end reverse play")
reverseRow.Activated:Fire()
check(playback(journey)==original and original[3].from.X==4 and resolve(journey).X==15,"restores forward data")
local pair=playback({reverse=true,steps={{pos=Vector3.new(0,0,0)},{pos=Vector3.new(5,0,0),jump=true,from=Vector3.new(0,0,0)},{pos=Vector3.new(10,0,0),jump=true,from=Vector3.new(5,0,0)}}})
check(pair[2].jump and pair[2].takeoff and pair[3].from.X==5,"back-to-back reverse jumps")
reset()
add(point(5))
check(not reverseRow.Visible,"no reverse on plain destination")
quickRow.Activated:Fire()
check(not tweenOn,"quick switch disables tween")
tweenButton.Activated:Fire()
check(tweenOn,"movement switch re-enables tween")
pf.fail=true ground=function(x,z) return x>27 and 40 or 0 end
start(tower) tick(52)
check(current and current.tween,"tween began before disable")
local yy=root.Position.Y
quickRow.Activated:Fire()
tick(100)
check(not tweenOn and not current and paused and root.Position.Y==yy,"switch cancels active tween")
reset()
local oldView=gui.AbsoluteSize
for _,size in ipairs({{320,568},{800,323},{1024,768},{375,720}}) do
 gui.AbsoluteSize={X=size[1],Y=size[2]}
 resize()
 check(panel.Size.X.Offset+panel.Position.X.Offset<=size[1] and panel.Size.Y.Offset+panel.Position.Y.Offset<=size[2],"panel bounds "..size[1].."x"..size[2])
end
gui.AbsoluteSize=oldView
reset()
list={}
local recRoute={name="Trail",steps={{pos=Vector3.new(0,0,0)},{pos=Vector3.new(16,0,0)},{pos=Vector3.new(32,0,0)}}}
local alt=point(16,6)
local other=point(17,7)
add(recRoute) add(alt) add(other)
other.enabled=false
human=true chance=100
local function follow(testTarget)
    start(testTarget)
    local visits,maxZ,prior=0,0,nil
    for _=1,230 do
        tick(1)
        maxZ=math.max(maxZ,root.Position.Z)
        local via=current and current.via
        if via and via~=prior then visits=visits+1 assert(via==alt) end
        prior=via
        if not current then break end
    end
    assert(status.Text:match("Arrived"),status.Text)
    return visits,maxZ
end
local visits,z=follow(recRoute)
check(visits==1 and z>4 and root.Position.X>31 and humanStatus:match("Visited"),"human recording detour then return")
recRoute.reverse=true
visits,z=follow(recRoute)
check(visits==1 and z>4 and root.Position.X<1,"human reverse playback")
recRoute.reverse=false
chance=0
visits,z=follow(recRoute)
check(visits==0 and z<.5 and humanStatus:match("Stayed"),"zero chance across all steps")
chance=100
alt.enabled=false
recRoute.reverse=true
visits,z=follow(recRoute)
check(visits==0 and humanStatus:match("No nearby"),"ignore disabled points")
alt.enabled=true
recRoute.reverse=false
start(recRoute)
for i=1,120 do tick(1) if current and current.via then break end end
pause()
check(paused and paused.via==alt and paused.tried,"saved detour during pause")
start(recRoute,paused) tick(180)
check(status.Text:match("Arrived") and humanStatus:match("Visited"),"resume side trip once")
recRoute.reverse=true
start(recRoute)
for i=1,120 do tick(1) if current and current.via then break end end
human=false tick(180)
check(status.Text:match("Arrived") and root.Position.X<1,"disable human mode mid-route")
reset()
human=true chance=100
local simple=point(12)
add(simple)
alt.pos=Vector3.new(6,0,6)
visits,z=follow(simple)
check(visits==1 and z>4,"short ordinary route detour")
reset()
human=true chance=100
ground=function(x,z) if math.abs(z)<.55 then return 0 end end
visits,z=follow(simple)
check(visits==0 and z==0 and humanStatus:match("No safe"),"no detour on beam")
reset()
human=true chance=100
local shortLeap={steps={{pos=Vector3.new(0,0,0),takeoff=true},{jump=true,from=Vector3.new(0,0,0),pos=Vector3.new(7,0,0)}}}
add(shortLeap)
visits,z=follow(shortLeap)
check(visits==0 and z==0 and hum.attempts==1,"no detour at recorded takeoff")
cleanup() check(not rs.render,'cleanup')
end runTests()
]====])
execute("Parkour courses",[====[
local function courseTest()
 local dt,vx,vy,midair
 local function update()
   now=now+dt
   for k=#tasks,1,-1 do
     local ok,msg=coroutine.resume(tasks[k])
     assert(ok,msg)
     if coroutine.status(tasks[k])=='dead' then table.remove(tasks,k) end
   end
   root.CFrame=root.Position
   if rs.render then rs.render(dt) end
   if hum.Jump and not midair then vy=50 midair=true jumps=jumps+1 end
   hum.Jump=false
   local accel=midair and 115 or 170
   vx=vx+math.clamp(hum.dir.X*16-vx,-accel*dt,accel*dt)
   local newX=root.Position.X+vx*dt
   local newY=root.Position.Y-3+vy*dt-98.1*dt*dt
   vy=vy-dt*196.2
   local gy=ground(newX,0)
   if gy and gy<=root.Position.Y-3+.05 and newY<=gy and vy<=0 then
      newY=gy vy=0 midair=false
   else midair=true end
   hum.FloorMaterial=midair and 'Air' or 'Grass'
   root.Position=Vector3.new(newX,newY+3,0)
   root.CFrame=root.Position
   rs.Heartbeat:Fire(dt)
 end
 local total,hits=0,0
 for _,fps in ipairs({20,30,45,60,90,120}) do
  for idx,geometry in ipairs({
   function(x) if x<=2.7 or x>=8.75 then return 0 end end,
   function(x) if x<=2 or (x>=6.15 and x<=7.1) or x>=12.2 then return 0 end end,
   function(x) if x<=4 then return 0 elseif x>=7 and x<=10 then return 3 elseif x>=13 then return 6 end end,
   function(x) if x<=4 or x>=7 then return 0 end end,
   function(x) if x<=4 or x>=10.4 then return 0 end end
  }) do
    stop("test") tick(2)
    dt=1/fps vx=0 vy=0 midair=false
    root.Position=Vector3.new(0,3,0)
    hum.FloorMaterial="Grass" hum.Sit=false hum.SeatPart=nil
    ground=geometry
    tweenOn=false pf.fail=true jumps=0
    local item={name="test",pos=Vector3.new(16,geometry(16),0)}
    add(item) start(item)
    for t=1,fps*8 do
       update()
       if not current or root.Position.Y< -8 then break end
    end
    total=total+1
    if status.Text:match("Arrived") and jumps>0 and math.abs(root.Position.X-16)<2 then hits=hits+1
    else print("MISS",fps,idx,jumps,root.Position.X,root.Position.Y,status.Text) end
  end
 end
 print('COURSE RESULTS',hits,total)
 assert(hits==total, 'parkour simulation failed')
 -- Compare a selected platform with the same gap as a recording. The
 -- recorded lift is too early, or contact was sampled just off the lip.
 local count=0
 for _,fps in ipairs({20,30,45,60,90,120}) do
    for _,sampled in ipairs({{1,12},{4.35,10.25}}) do
       stop("recorded gap") tick(2)
       list={} dt=1/fps vx=0 vy=0 midair=false
       root.Position=up*3 hum.FloorMaterial="Grass"
       ground=function(x,z) if x<=4 or x>=10.4 then return 0 end end
       options.autoRetry=false tweenOn=false pf.fail=true jumps=0
       local a,b=Vector3.new(sampled[1],0,0),Vector3.new(sampled[2],0,0)
       local item={name="Recorded gap",steps={{pos=Vector3.zero},{pos=a,takeoff=true},
           {pos=b,jump=true,from=a,wait=.15},{pos=Vector3.new(16,0,0)}}}
       add(item) start(item)
       for _=1,fps*10 do
           update()
           if not current or root.Position.Y< -8 then break end
       end
       assert(status.Text:match("Arrived") and jumps==1 and math.abs(root.Position.X-16)<1.6
           and item.steps[3].pos==b and item.steps[3].from==a and tweenCount==0,
           string.format("Recorded gap miss at %d Hz from %.2f to %.2f, x=%.2f jumps=%d %s",fps,a.X,b.X,root.Position.X,jumps,status.Text))
       count=count+1
    end
 end
 print("RECORDED GAP RESULTS",count)
 local rec={steps={{pos=Vector3.zero}},root=root,last=Vector3.new(3.6,0,0),began=now}
 root.Position=Vector3.new(4.35,3.2,0)
 root.AssemblyLinearVelocity=Vector3.new(16,45,0)
 hum.FloorMaterial="Grass"
 sample(rec)
 assert(rec.jumped and rec.last.X==3.6,"late FloorMaterial moved the saved takeoff into the gap")
 root.AssemblyLinearVelocity=Vector3.zero
 root.Position=Vector3.new(11,3,0)
 sample(rec)
 assert(#rec.steps==3 and rec.steps[3].jump and rec.steps[3].from.X==3.6 and rec.steps[3].pos.X==11,
     "recorded launch did not use last grounded contact")
end
courseTest()
]====])

-- Wide runway, staggered pads, then a deep finish island. Dimensions are fixtures.
-- Use both horizontal axes, gravity and limited acceleration. The long tests
-- add a partial path to the shore and a raised spawn above the approach.
execute("Island crossings",[====[
local function islands()
local ray=workspace.Raycast
local function trial(fps,layout,backward,offset,approach)
    stop("reset")
    list={}
    tick(3)
    local dt=1/fps
    local phys=layout.physics or {power=50,gravity=196.2,speed=16,air=115,ground=170}
    workspace.Gravity=phys.gravity
    hum.WalkSpeed,hum.JumpPower,hum.UseJumpPower=phys.speed,phys.power,not phys.height
    hum.JumpHeight=phys.power^2/(2*phys.gravity)
    root.AssemblyLinearVelocity=nil
    local dy,velocity,airborne=0,Vector3.zero,false
    local from,to=Vector3.new(-16,0,-3+offset),Vector3.new(49,0,-offset)
    if layout.padStart then from=Vector3.new(5,0,-4) end
    if approach then from=Vector3.new(-152,approach=="raised" and 6 or 0,offset*2) end
    if backward then from,to=to,from end
    local function surface(x,z)
        if approach=="raised" and x<=-132 then return 6 end
        if x<=0 and math.abs(z)<=30 then return 0 end
        if x>=34 and math.abs(z)<=30 then return 0 end
        for _,pad in ipairs(layout) do
            if math.abs(x-pad[1])<=pad[3] and math.abs(z-pad[2])<=pad[3] then return pad[4] end
        end
    end
    -- A solid billboard across the direct line on the approach or exit.
    local function wall(x,z) return layout.wall and math.abs(x+7)<.85 and math.abs(z)<11 end
    workspace.Raycast=function(self,p,d)
        -- Distant pads outside the loaded region have no collision yet.
        if layout.stream and p.X>root.Position.X+layout.stream and (p.X<34 or layout.hideEnd) then return nil end
        if layout.wall then
            local n=math.max(1,math.ceil(flat(d).Magnitude/.5))
            for i=0,n do
                local q=p+d*(i/n)
                if wall(q.X,q.Z) and q.Y>=0 and q.Y<=12 then
                    return {Position=q,Normal=Vector3.new(1,0,0)}
                end
            end
        end
        return ray(self,p,d)
    end
    ground=surface
    root.Position=from+up*3
    hum.FloorMaterial="Grass"
    pf.height=approach=="raised" and surface or nil
    pf.shore=approach=="partial" or approach=="raised"
    pf.fail=not pf.shore
    tweenOn=false jumps=0
    local item={name="Crossing",pos=to}
    add(item) start(item)
    for t=1,(approach and 26 or 15)*fps do
        if layout.physics then
            dt=(1+(t%3-1)*.12)/fps
            root.AssemblyLinearVelocity=velocity+up*dy
        end
        now=now+dt
        for k=#tasks,1,-1 do
            local ok,msg=coroutine.resume(tasks[k])
            assert(ok,msg)
            if coroutine.status(tasks[k])=='dead' then table.remove(tasks,k) end
        end
        if rs.render then rs.render(dt) end
        if hum.Jump and not airborne then dy=phys.power airborne=true jumps=jumps+1 end
        hum.Jump=false
        local dv=hum.dir*hum.WalkSpeed-velocity
        local limit=(airborne and phys.air or phys.ground)*dt
        velocity=velocity+(dv.Magnitude>limit and dv.Unit*limit or dv)
        local p=root.Position+velocity*dt
        local y=p.Y-3+dy*dt-phys.gravity*.5*dt*dt
        dy=dy-phys.gravity*dt
        if wall(p.X,p.Z) then return false end
        local floor=surface(p.X,p.Z)
        if floor and floor<=root.Position.Y-3+.05 and y<=floor and dy<=0 then
            y=floor dy=0 airborne=false
        else airborne=true end
        hum.FloorMaterial=airborne and not (phys.lag and dy>phys.power-phys.gravity*dt*1.2) and 'Air' or 'Grass'
        root.Position=Vector3.new(p.X,y+3,p.Z)
        rs.Heartbeat:Fire(dt)
        if not current or y< -6 then break end
    end
    return status.Text:match("Arrived") and jumps>=4 and (root.Position-up*3-to).Magnitude<2 and tweenCount==0
end
local layouts={
    {{7,7,2.6,0},{16,11,2.4,0},{26,6,2.7,0}},
    {{7,-8,2.8,1},{17,-12,2.8,2},{27,-6,2.8,1}},
    {{7,4,2.5,0},{17,-1,2.6,0},{27,4,2.6,0}},
    {{7,11,2.7,0},{17,14,2.6,0},{27,11,2.7,0}},
    -- Four useful pads, a separate sign and two isolated obstacles.
    {{5,6,2,0},{13,0,2,0},{21,6,2,0},{29,0,2,0},
        {9,-13,1.5,4},{23,15,1.5,6},{30,-14,1.2,3}},
    -- Diagonal corner jumps, wider gaps and a blocked straight approach.
    {{5,6,2,0},{13,-3,2,0},{21,6,2,0},{29,-3,2,0}},
    {{7,6,2,0},{18,6,2,0},{28,3,2,0}},
    {wall=true,{5,6,2,0},{13,0,2,0},{21,6,2,0},{29,0,2,0}},
    -- Four staggered pads with three separate high surfaces nearby.
    {{5,6,2,0},{13,-3,2,0},{21,6,2,0},{29,-3,2,0},
        {9,-13,1.5,4},{23,15,1.5,6},{30,-14,1.2,3}}
}
-- Test incremental planning with a visible target and incomplete middle.
local streamed=0
for _,fps in ipairs({20,30,45,60,90,120}) do
    for _,offset in ipairs({0,-5,5}) do
        local map={stream=24,{5,3,2,0},{13,-3,2,0},{21,3,2,0},{29,-3,2,0}}
        if trial(fps,map,false,offset) then streamed=streamed+1
        else print("STREAM MISS",fps,offset,jumps,status.Text,root.Position.X,root.Position.Z) end
    end
end
print("STREAM RESULTS",streamed,18)
assert(streamed==18,"visible pad wasn't used")
-- Four offset pads with a long diagonal between the middle two.
-- The near-side start is also tested independently of spawn navigation.
local diagonal=0
for _,x in ipairs({21,21.35,21.5}) do
    local map={{5,-4,2,0},{11,3,2,0},{x,-5,2,0},{28,2,2,0}}
    for _,fps in ipairs({20,30,45,60,90,120}) do
        for _,offset in ipairs({0,7,-7}) do
            map.padStart=false
            if trial(fps,map,false,offset) then diagonal=diagonal+1
            else print("DIAG MISS",x,fps,offset,jumps,status.Text,root.Position.X,root.Position.Z) end
            map.padStart=true
            if trial(fps,map,false,offset) then diagonal=diagonal+1
            else print("PAD MISS",x,fps,offset,jumps,status.Text,root.Position.X,root.Position.Z) end
        end
    end
end
print("CORNER RESULTS",diagonal,108)
assert(diagonal==108,"diagonal middle gap failed")
local passed,total=0,0
for i,map in ipairs(layouts) do
    for _,fps in ipairs({20,30,45,60,90,120}) do
        for _,offset in ipairs({0,7,-7}) do
            for _,back in ipairs({false,true}) do
                total=total+1
                if trial(fps,map,back,offset) then passed=passed+1
                else print("MISS",i,fps,back,offset,jumps,status.Text,root.Position.X,root.Position.Z) end
            end
        end
    end
end
print("ISLAND RESULTS",passed,total)
assert(passed==total,"staggered island test failed")
-- Start on the spawn side, well beyond the local island scan. No recording.
-- Simulate both a path to the shore only and an entirely missing navmesh.
local long=0
for _,kind in ipairs({"partial","none","raised"}) do
    for _,fps in ipairs({20,30,45,60,90,120}) do
        for _,offset in ipairs({0,-7,7}) do
            if trial(fps,layouts[5],false,offset,kind) then long=long+1
            else print("LONG MISS",kind,fps,offset,status.Text,root.Position.X,root.Position.Z) end
        end
    end
end
print("SPAWN TO ISLAND",long,54)
assert(long==54,"long approach failed")
-- Change impulse, gravity, ground and air acceleration and frame cadence.
-- Deliberately stream out the finish too, and simulate an actual avatar
-- velocity signal. Include a descending final transition and a turn.
local stress=0
for _,fps in ipairs({20,30,45,60,90,120}) do
    for _,variant in ipairs({
        {speed=15,gravity=175,power=48,air=83,ground=120,height=true},
        {speed=17,gravity=205,power=52,air=104,ground=135},
        {speed=16,gravity=196.2,power=50,air=99,ground=147,stream=24,hideEnd=true},
        {speed=16,gravity=196.2,power=50,air=112,ground=155,lag=true}
    }) do
        for _,offset in ipairs({-5,4}) do
            local map={{5,-3,2.35,0},{13,2,2.35,1},{21,-3,2.35,2},{29,2,2.35,1}}
            map.physics=variant
            map.stream,map.hideEnd=variant.stream,variant.hideEnd
            if trial(fps,map,false,offset) then stress=stress+1
            else print("DYNAMIC MISS",fps,variant.speed,variant.stream,variant.lag,offset,jumps,status.Text,root.Position.X,root.Position.Z) end
        end
    end
end
print("DYNAMIC RESULTS",stress,48)
assert(stress==48,"variable-physics crossings failed")

end islands()
]====])
execute("Continuous walking and recovery",[====[
local function suite()
 local function check(ok,label) assert(ok,label.." / "..status.Text) print("OK",label) end
 local function reset()
    stop("reset") tick(4)
    air=0 hum.Jump=false hum.Sit=false hum.SeatPart=nil hum.FloorMaterial="Grass"
    root.Position=up*3 root.CFrame=root.Position
    hum.dir=Vector3.zero jumps=0
    ground=function(x,z) return 0 end
    pf.fail=false auto=false tweenOn=false parkour=true human=false
    options.autoRetry=true options.keepTrying=true
 end
 local function path(n)
    local r={steps={}}
    for i=0,n do table.insert(r.steps,{pos=Vector3.new(i*12,0,0)}) end
    add(r)
    return r
 end
 check(options.autoRetry and options.keepTrying and options.hop==10 and options.drift==30,"recovery and variation defaults")
 local rec=path(6)
 local point={pos=Vector3.new(72,0,0)}
 add(point)
 for _,item in ipairs({rec,point}) do
    reset()
    local before=pf.computes
    start(item)
    local stops=0
    for _=1,200 do
        tick(1)
        if root.Position.X>2 and root.Position.X<69 and hum.dir.Magnitude<.05 then stops=stops+1 end
        if not current then break end
    end
    check(status.Text:match("Arrived") and stops==0,"no intermediate stops on "..item.name)
    if item.steps then check(pf.computes==before,"flat samples bypass path computation") end
 end
 for _,item in ipairs({rec,point}) do
    reset()
    human=true chance=0 options.drift=100 options.hop=100
    start(item)
    local drift=0
    for _=1,200 do
        tick(1)
        drift=math.max(drift,math.abs(root.Position.Z))
        if not current then break end
    end
    check(activity.drift>0 and activity.hop==jumps and subtitle.Text:match("HUMAN"),"confirmed variation counters on "..item.name)
    check(jumps>0 and drift>.3 and drift<1.2 and status.Text:match("Arrived"),"open-ground variations on "..item.name)
 end
 reset()
 human=true
 ground=function(x,z) if math.abs(z)<.6 then return 0 end end
 start(point) tick(220)
 check(jumps==0 and root.Position.Z==0 and status.Text:match("Arrived"),"skip both variations on narrow paths")
 check(activity.drift==0 and activity.hop==0,"no variation counted on a beam")
 reset()
 local first={steps={{pos=Vector3.new(132,0,0)},{pos=Vector3.new(136,0,0)}}}
 add(first)
 humanRow.Activated:Fire()
 start(first)
 tick(50)
 check(current and current.index==1 and activity.hop>0 and activity.drift>0,"variations during first recorded approach")
 humanRow.Activated:Fire()
 check(not human and not subtitle.Text:match("HUMAN"),"live header follows toggle")
 stop("Edit test")
 check(not entry.Visible and manage.Visible and rows.Position.Y.Offset<100,"show routes before editing")
 manage.Activated:Fire()
 check(entry.Visible and rows.Position.Y.Offset>165,"route tools expand")
 manage.Activated:Fire()
 check(not entry.Visible,"route tools collapse")
 fold.Activated:Fire()
 check(panel.Size.Y.Offset==91 and not controls.Visible,"compact status view")
 fold.Activated:Fire()
 check(panel.Size.Y.Offset>91 and controls.Visible,"restore panel")
 reset()
 human=true
 local orig=workspace.Raycast
 function workspace:Raycast(p,d)
    if d.Y>5.5 then return {Position=p+up*5.5,Normal=up*(-1)} end
    return orig(self,p,d)
 end
 start(point) tick(220)
 check(jumps==0 and status.Text:match("Arrived"),"low headroom blocks extra jumps")
 workspace.Raycast=orig
 reset()
 local hit={steps={{pos=Vector3.zero},{pos=Vector3.new(6,0,0),from=Vector3.zero,jump=true}}}
 add(hit)
 start(hit) tick(7)
 air=0 hum.FloorMaterial="Grass" root.Position=Vector3.new(3,3,0)
 tick(24)
 check(status.Text:match("Arrived") and jumps==1,"short landing on continuous floor walks remaining distance")
 reset()
 ground=function(x,z) if x<1 or x>4 then return 0 end end
 start(hit) tick(7)
 air=0 hum.FloorMaterial="Grass" root.Position=up*3
 tick(3)
 check(current and current.retrying and current.index==2,"real miss queues same recorded jump")
 tick(80)
 check(status.Text:match("Arrived") and jumps==2,"missed jump retries from takeoff")
 reset()
 ground=function(x) if x<2 then return 0 end end
 parkour=false pf.fail=true start(point) tick(15)
 check(current and current.retrying,"no path queues retry")
 ground=function() return 0 end
 pf.fail=false tick(160)
 check(status.Text:match("Arrived"),"temporary planner failure recovers")
 reset()
 ground=function(x) if x<2 then return 0 end end
 parkour=false pf.fail=true start(point) tick(20)
 stop("cancel retry") tick(150)
 check(not current and not paused and status.Text=="cancel retry","Stop cancels delayed retry")
 reset()
 ground=function(x) if x<2 then return 0 end end
 parkour=false pf.fail=true options.keepTrying=false start(point) tick(240)
 check(paused and not current,"bounded mode pauses after three retries")
 reset()
 ground=function(x) if x<2 then return 0 end end
 parkour=false pf.fail=true start(point) tick(4000)
 check(current and current.retries>=23 and current.retries<=31 and #tasks==1,"persistent backoff has one worker with bounded 8s delay")
 reset()
 mode="Single" auto=true selected=point
 delay=2 options.delayMax=5
 local unique={}
 for i=1,100 do
    local sampled=respawnDelay()
    assert(sampled>=2 and sampled<=5)
    unique[sampled]=true
 end
 check(unique[2] and unique[5],"delay range includes both limits")
 spawnState.arm(point) resetCharacter(char) spawned(char)
 local ticket=pending
 tick(15)
 check(pending==ticket and ticket.delay>=2 and ticket.delay<=5,"one delay sampled for this spawn")
 tick(205)
 check(status.Text:match("Arrived"),"random delay starts route")
 delay=0 options.delayMax=0
 check(respawnDelay()==0,"equal endpoints give a fixed delay")
 cleanup()
end
suite()
]====])
execute("Heavenly Macro lifecycle",[====[
local function suite()
    local function check(test,label)
        assert(test,label.." / "..status.Text)
        print("OK",label)
    end
    local a={name="First",pos=Vector3.new(15,0,0)}
    local b={name="Next",pos=Vector3.new(50,0,0)}
    add(a) add(b)
    local s=V.settings
    local function steer() input.InputBegan:Fire({KeyCode="W"},false) end
    local function reset()
        stop("Clear") hum.Health=100 root.Position=up*3 hum.dir=Vector3.zero
        hum.FloorMaterial="Grass" air=0 hum.Sit=false
        auto=false mode="Single" human=false
        a.rules,b.rules=nil,nil
        s.manual="Pause" s.switchRoutes=false s.deathBoost="Off"
        options.delayEnabled=true delay=2 options.delayMax=2
        tick(3)
    end
    check(s.manual=="Pause" and not s.switchRoutes and s.stuckFirst=="Off","safe recovery defaults")
    start(b) tick(8) steer() tick(3)
    check(paused and paused.item==b and play.Text=="Stop" and pauseButton.Text=="Resume","manual steering pauses by default")
    pauseButton.Activated:Fire() tick(3)
    V.setRule(b,"manual","Ignore")
    steer() tick(3)
    check(current and current.owner==b,"per-point ignore keeps walking")
    V.setRule(b,"manual","Stop")
    steer() tick(3)
    check(not (current or pending or paused or V.armed) and play.Text=="Start","per-point Stop ends the macro")
    reset()
    auto=true mode="In order" start(a) tick(45)
    check(not current and V.armed and V.armed.item==a and subtitle.Text:match("RESPAWN") and play.Text=="Stop","arrival keeps respawn visible")
    fold.Activated:Fire()
    pl.CharacterAdded:Fire(char) tick(5)
    check(V.armed and not pending and play.Text=="Stop","duplicate spawn cannot trigger armed playback")
    hum.Health=0 tick(1)
    pl.CharacterRemoving:Fire(char)
    check(pending and pending.item==b and #spawnState.deaths==1,"armed death picks next exactly once")
    hum.Health=100 root.Position=up*3 pl.CharacterAdded:Fire(char) tick(15)
    steer() tick(70)
    check(not current and not pending and paused and paused.waitLeft<2 and paused.waitLeft>1,"pause freezes respawn countdown")
    pauseButton.Activated:Fire() tick(12)
    check(pending and not current,"resume honors remaining wait")
    tick(20)
    check(current and current.owner==b,"resumed countdown launches selected route")
    tick(100)
    check(V.armed and play.Text=="Stop","folded header remains armed after next arrival")
    play.Activated:Fire() pl.CharacterRemoving:Fire(char) pl.CharacterAdded:Fire(char) tick(80)
    check(auto and not (V.armed or pending or current) and play.Text=="Start","Stop disarms future idle spawns without editing preferences")
    fold.Activated:Fire()
    reset()
    auto=true mode="Single"
    V.setRule(a,"recovery","Next route")
    start(a) tick(40)
    hum.Health=0 tick(2)
    check(pending and pending.item==b,"armed death honors point recovery over Single")
    reset()
    auto=true mode="Single"
    V.setRule(a,"recovery","Random route")
    start(a) tick(40)
    pl.CharacterRemoving:Fire(char) pl.CharacterAdded:Fire(char)
    check(pending and pending.item==b,"armed death honors random recovery over Single")
    reset()
    s.switchRoutes=true s.switchTime="5s-8s"
    V.setRule(a,"switchTime","2s") V.setRule(b,"switchRoutes",false)
    start(a) tick(10)
    check(current and not current.switchAt,"timer excludes travel time")
    tick(20)
    check(V.armed and V.armed.switchAt>now and V.armed.switchAt-now<=2 and subtitle.Text:match("NEXT"),"point interval overrides global range")
    local left=V.armed.switchAt-now
    pauseButton.Activated:Fire() tick(80)
    check(paused and not current and not V.armed,"paused timer never dispatches")
    pauseButton.Activated:Fire()
    check(math.abs(V.armed.switchAt-now-left)<.01,"timer resumes with remaining duration")
    tick(45)
    check(current and current.owner==b,"arrival timer advances Single in order")
    tick(100)
    check(not current and not V.armed and play.Text=="Start","per-point switch off ends macro")
    reset()
    human=true s.idle=true s.idleTime="3s" s.switchRoutes=true s.switchTime="1s"
    start(a) tick(30)
    check(current and current.phase=="Idle" and current.switchAt,"Human idle keeps arrival timer")
    tick(25)
    check(current and current.owner==b,"timer interrupts cancellable idle")
    s.idle=false
    reset()
    delay=10 options.delayMax=10 s.deathCount=2 s.deathBoost="Percent" s.deathPercent=60
    s.deathWindow=5
    V.setRule(a,"recovery","Next route")
    start(a) tick(2)
    hum.Health=0 tick(3)
    check(pending and pending.delay==10 and pending.item==b,"first death uses normal delay and per-point policy")
    hum.Health=100 tick(3) hum.Health=0 tick(3)
    pl.CharacterRemoving:Fire(char)
    check(#spawnState.deaths==2 and pending.delay==4,"death during countdown applies percentage once")
    hum.Health=100 pl.CharacterAdded:Fire(char) tick(2)
    s.deathBoost="Seconds" s.deathCut=8 hum.Health=0 tick(2)
    check(pending.delay==2,"fixed reduction works")
    hum.Health=100 tick(3) s.deathBoost="Immediate" hum.Health=0 tick(2)
    check(pending.delay==0,"immediate restart still waits for a live character")
    hum.Health=100 tick(3)
    check(current and current.owner==b,"accelerated restart reuses queued route")
    tick(105)
    spawnState.death()
    check(spawnState.delay({baseDelay=10})==10,"old deaths expire outside the configured window")
    reset()
    local previous=V.execute
    V.execute=function(run) if run.item==a then return false,"Blocked" end return true end
    local actions={}
    function guiParent:FindFirstChild(name)
        if name=="HeavenlyMacroRecovery" then return {
            IsA=function(_,k) return k=="BindableFunction" end,
            Invoke=function(_,action,id,count)
                if id==a.id and count==1 then actions[#actions+1]=action end
                return false
            end,
        } end
    end
    s.stuckAfter=1 s.stuckFirst="Reset" s.stuckSecond="Void" s.stuckThird="Next route"
    start(a) tick(15)
    check(table.concat(actions,",")=="Reset,Void" and selected==b and status.Text:match("Arrived"),"ordered fallback skips unavailable actions")
    guiParent.FindFirstChild=function() end
    start(a) tick(5)
    check(hum.Health==0 and pending and pending.item==a and #spawnState.deaths==1,"explicit reset enters normal recovery once")
    reset()
    local function opponent(x,team,health)
        local c={Parent=workspace}
        local h={Health=health}
        local r={Parent=c,Position=Vector3.new(x,3,0)}
        function c:FindFirstChild() return r end
        function c:FindFirstChildOfClass() return h end
        return {Character=c,Team=team}
    end
    pl.Team="Blue"
    local roster={pl,opponent(8,"Blue",100),opponent(6,"Red",0),opponent(40,"Red",100),opponent(18,"Red",100)}
    function services.Players:GetPlayers() return roster end
    s.stuckFirst,s.stuckSecond,s.stuckThird="Enemy","Next route","Off"
    s.stuckTravel="Walk"
    start(a) tick(30)
    check(current and current.recovering and math.abs(root.Position.X-15.5)<.6,"recovery walks to nearest living opponent and excludes teammates")
    tick(40)
    check(not current and selected==b,"failed recovery trip advances to next priority")
    reset()
    local before=tweenCount
    s.stuckTravel="Tween" tweenOn=false
    start(a) tick(10)
    check(selected==b and tweenCount==before,"recovery Tween respects disabled fallback")
    reset()
    tweenOn=true start(a) tick(6)
    check(current and current.tween and tweenCount==before+1,"opt-in recovery tween starts")
    play.Activated:Fire()
    local x=root.Position.X
    tick(60)
    check(not current and root.Position.X==x and not pending and not V.armed,"Stop cancels trip and prevents fallback")
    reset()
    s.stuckTravel="Teleport" workspace.blocked=true
    start(a) tick(10)
    check(selected==b and root.Position.X==0,"blocked recovery teleport falls through")
    reset()
    workspace.blocked=false
    local sent
    local previousCFrame=root.CFrame
    -- Simulate BasePart.CFrame updating Position on the same frame.
    root.CFrame=nil
    setmetatable(root,{
        __index=function(_,k) if k=="CFrame" then return previousCFrame end end,
        __newindex=function(t,k,v)
            if k=="CFrame" then
                if v.X~=t.Position.X then sent=v.X t.Position=v end
                previousCFrame=v
            else rawset(t,k,v) end
        end,
    })
    start(a) tick(6)
    check(sent==15.5 and current and current.recovering,"explicit recovery teleport checks and uses a grounded approach")
    setmetatable(root,nil)
    reset()
    roster={pl,opponent(121,"Red",100)}
    start(a) tick(10)
    check(selected==b and root.Position.X==0,"distant recovery target rejected")
    reset()
    s.stuckTravel="Walk" s.stuckFirst="Void"
    ground=function(x) if x<11 then return 0 end end
    start(a) tick(10)
    check(selected==b and root.Position.X==0,"untagged missing floor never counts as a void target")
    reset()
    local marker={Position=Vector3.new(9,1,0),CFrame={LookVector=Vector3.new(1,0,0)}}
    function marker:IsA(k) return k=="BasePart" end
    function marker:IsDescendantOf(o) return o==workspace end
    services.CollectionService={
        GetTagged=function(_,tag) if tag=="HeavenlyVoid" then return {marker} end return {} end,
        HasTag=function(_,part,tag) return part==marker and tag=="HeavenlyVoid" end,
    }
    start(a) tick(25)
    check(current and current.recovering and root.Position.X>11,"tagged void recovery follows marker orientation off the lip")
    hum.Health=0 tick(5)
    check(pending and pending.item==a and #spawnState.deaths==1,"death during recovery cancels later priorities")
    reset()
    V.execute=previous
    cleanup()
end
suite()
]====])
execute("Respawn and delay controls",[====[
local function suite()
    local function check(test,label)
        assert(test,label.." / "..status.Text)
        print("OK",label)
    end
    local a={name="Crossing",pos=Vector3.new(48,0,0)}
    local b={name="Alternate",pos=Vector3.new(0,0,28)}
    add(a) add(b)
    selected=a
    check(play.Text=="Start" and not pauseButton.Visible,"one idle Start control")
    play.Activated:Fire() tick(3)
    check(play.Text=="Stop" and pauseButton.Visible,"same control stops running route")
    pauseButton.Activated:Fire()
    check(paused and pauseButton.Text=="Resume" and play.Text=="Stop","pause keeps Stop available")
    pauseButton.Activated:Fire()
    fold.Activated:Fire()
    check(current and play.Parent==top and play.Text=="Stop","Stop remains in folded header")
    play.Activated:Fire() tick(5)
    check(not current and not paused and play.Text=="Start","folded Stop resets action")
    fold.Activated:Fire()
    root.Position=up*3 pf.computes=0
    V.open("Respawn")
    check(recovery.Visible and not prefs.Visible and not body.Visible,"dedicated respawn settings")
    local function inputDelay(text)
        delayUI.field.Text=text
        delayUI.field.FocusLost:Fire()
    end
    inputDelay(" 20S - 2m ")
    check(delay==20 and options.delayMax==120 and delayUI.field.Text=="20s-2m","mixed time units")
    inputDelay("3m–1H")
    check(delay==180 and options.delayMax==3600,"minutes to hours with a long dash")
    for _,bad in ipairs({"-5","3m-2s","1s-","3---4","1.5h","5s5m","20days","h","","999999999999h"}) do
        inputDelay(bad)
        assert(delay==180 and options.delayMax==3600 and delayUI.field.Text=="3m-1h")
    end
    check(delayUI.help.Text:match("shorter"),"invalid intervals preserve previous setting")
    inputDelay("2")
    check(delay==2 and respawnDelay()==2,"bare seconds and fixed delay")
    delayUI.row.Activated:Fire()
    check(respawnDelay()==0 and delayUI.field.Text=="2","checkbox bypasses delay and keeps value")
    delayUI.row.Activated:Fire()
    pl.Character=nil
    play.Activated:Fire()
    tick(650)
    check(pending and not current and play.Text=="Stop" and pf.computes==0,"Start waits beyond 25 seconds")
    pl.Character=char
    root.Parent=nil
    pl.CharacterAdded:Fire(char)
    tick(8)
    check(pending and pending.item==a and not current,"wait for root after CharacterAdded")
    root.Parent=char
    hum.Health=0
    tick(4)
    check(pending and not current,"dead humanoid is not ready")
    hum.Health=100
    air=5
    tick(3)
    check(pending and not current,"wait for landing")
    tick(8)
    check(current and current.item==a and pf.computes==1,"manual Start begins immediately when ready")
    hum.Health=0
    tick(2)
    local ticket=pending
    check(ticket and ticket.delay==2 and ticket.item==a and not current,"active death retains route without idle autoplay")
    pl.CharacterRemoving:Fire(char)
    pl.Character=nil
    tick(620)
    check(pending==ticket and not ticket.readyAt,"load time does not use the delay")
    pl.Character=char
    hum.Health=100
    hum.dir=Vector3.zero
    root.Position=Vector3.new(0,3,0)
    pl.CharacterAdded:Fire(char)
    tick(18)
    pl.CharacterAdded:Fire(char)
    tick(18)
    check(pending==ticket and pf.computes==1,"duplicate character event preserves countdown")
    hum.Health=0 tick(5)
    hum.Health=100 tick(28)
    check(pending==ticket and not current,"second death restarts countdown")
    tick(25)
    check(current and current.item==a and pf.computes==2,"one worker restarts the same route")
    tick(80)
    check(status.Text:match("Arrived") and not pending,"restart reaches destination")
    auto=true
    pl.Character=nil
    start(b)
    tick(4)
    play.Activated:Fire()
    pl.Character=char
    pl.CharacterAdded:Fire(char) tick(80)
    check(not current and not pending and pf.computes==2,"Stop overrides idle autoplay during spawn")
    auto=false
    pl.Character=nil
    start(a)
    start(b)
    check(pending.item==b,"new Start supersedes pending route")
    b.enabled=false
    tick(2)
    check(not pending and not current,"disabled pending route cancelled")
    pl.Character=char
    pl.CharacterAdded:Fire(char)
    b.enabled=true
    delayUI.row.Activated:Fire()
    start(b) tick(1)
    pl.CharacterRemoving:Fire(char)
    tick(4)
    check(pending and pending.delay==0 and not current,"ignore old live rig during removal")
    pl.CharacterAdded:Fire(char)
    tick(3)
    check(current and current.item==b,"unchecked delay restarts immediately")
    stop("Stopped")
    root.Position=Vector3.new(0,3,0)
    local rec={steps={{pos=Vector3.new(6,0,0)},{pos=Vector3.new(35,0,0)}}}
    add(rec) start(rec) tick(17)
    check(current and current.index==2,"recording reached second step")
    hum.Health=0 tick(4)
    root.Position=Vector3.new(0,3,0)
    hum.Health=100 tick(2)
    check(current and current.item==rec and current.index==1,"recording restarts from its first ground point")
    stop("Stopped")
    root.Position=up*3
    ground=function(x,z) if x<1 or x>4 then return 0 end end
    local crossing={steps={{pos=Vector3.zero},{pos=Vector3.new(6,0,0),from=Vector3.zero,jump=true}}}
    pf.fail=true tweenOn=false
    local before=pf.computes
    add(crossing) start(crossing) tick(5)
    check(current and current.index==2 and air>0,"recorded jump in progress")
    hum.Health=0 tick(3)
    hum.dir=Vector3.zero root.Position=up*3 hum.Health=100 air=0
    tick(120)
    check(pf.computes>before and tweenCount==0 and status.Text:match("Arrived"),
        "rescan interrupted jump after death with tween off")
    pl.Character=nil
    start(a) cleanup() tick(3)
    check(not pending and not current and #tasks==0,"cleanup cancels pending work")
end
suite()
]====])

-- Extra mock boundaries for V2. JSON tokens round-trip deep copies and
-- deliberately reject Instances, Vector3 userdata stand-ins and cycles.
-- This tests the data model, not Roblox's JSON syntax or filesystem.
local storeFixture=[====[
local documents,files={},{}
local function deep(x,seen)
    if type(x)~="table" then
        assert(type(x)=="number" or type(x)=="boolean" or type(x)=="string","non-data value")
        return x
    end
    assert(not getmetatable(x) and not seen[x],"not serializable")
    seen[x]=true
    local t={}
    for k,v in pairs(x) do t[k]=deep(v,seen) end
    seen[x]=nil
    return t
end
local json={}
function json:JSONEncode(x)
    documents[#documents+1]=deep(x,{})
    return "document"..#documents
end
function json:JSONDecode(t)
    return deep(assert(documents[tonumber(t:match("^document(%d+)$"))],"Invalid JSON"),{})
end
services.HttpService=json
game.GameId,game.PlaceId,pl.UserId=111,222,33
Vector2={new=function(x,y) return {X=x,Y=y} end}
local failWrite=false
function isfile(path) return files[path]~=nil end
function readfile(path) return assert(files[path]) end
function writefile(path,data) files[path]=failWrite and not path:find("bak") and "truncated" or data end
]====]
local function extra(name,tests)
    execute(name,tests,storeFixture)
end

extra("V2 storage and calibration",[====[
local function suite()
    local function check(ok,label) assert(ok,label.." / "..status.Text) print("OK",label) end
    local a={name="Home",pos=Vector3.zero,face=Vector3.new(0,0,1),color="92DDFF"}
    add(a)
    local b={name="Leap",steps={{pos=Vector3.zero,takeoff=true},{pos=Vector3.new(6,0,0),jump=true,from=Vector3.zero}}}
    add(b)
    local run={root=root,h=hum,frameTime=1/60,char=char}
    local p=b.steps[2].pos
    local key=V.signature(run,a.pos,p)
    V.beginJump(run,p)
    run.flight.obs.jumped=true
    V.sampleJump(run,Vector3.new(4,2,0))
    V.endJump(run,"other surface",Vector3.new(2,0,0))
    local e=V.learned[key]
    check(e and e.attempts==1 and e.successes==0 and e.last.closest<3 and e.last.error==-4,"record closest point independently of failed landing")
    local strategy=V.strategy(run,a.pos,p)
    check(strategy.advance>0 and strategy.runway>2 and strategy.aim>0,"undershoot changes next strategy")
    run.strategy=strategy
    V.beginJump(run,p)
    V.endJump(run,"other surface",Vector3.new(8,0,0))
    strategy=V.strategy(run,a.pos,p)
    check(strategy.advance<0 and strategy.aim<0 and e.last.bias=="long","overshoot reverses adjustment")
    run.strategy=strategy
    V.beginJump(run,p)
    run.flight.obs.jumped=true
    V.endJump(run,"landed",p)
    check(V.strategy(run,a.pos,p).advance==strategy.advance and e.successes==1,"prefer verified approach")
    check(V.strategy(run,a.pos,p+Vector3.new(.6,0,0)).advance==strategy.advance,"fine grid still finds a nearby calibrated jump")
    hum.WalkSpeed=23
    check(V.strategy(run,a.pos,p).advance==0,"changed speed invalidates calibration")
    hum.WalkSpeed=16
    ground=function(x) if x<.3 or x>4 then return 0 end end
    check(V.signature(run,a.pos,p)~=key,"changed lip invalidates calibration")
    ground=function() return 0 end
    V.profileAction("Save as","Default")
    local first=V.active
    V.profileAction("Autoload")
    check(V.db.auto==first and V.storage=="On device","set per-place autoload")
    V.profileAction("Duplicate","Testing")
    local second=V.profile
    check(second~=first and #V.db.profiles==2,"duplicate uses an independent ID")
    V.profileAction("Load")
    check(not current and not pending and list[2].steps[2].from.X==0 and V.learned[key].successes==1,"load contact history without moving")
    list[1].name="Changed"
    V.profileAction("Update")
    V.profile=first V.profileAction("Load")
    check(list[1].name=="Home" and list[1].face.Z==1 and list[1].color=="92DDFF","updating another profile preserves original")
    check(not pcall(V.profileAction,"Save as","default"),"prevent case-insensitive overwrite")
    local data=V.snapshot()
    data.settings="bad"
    check(not pcall(V.validate,data),"reject malformed settings")
    data=V.snapshot()
    data.routes[1].pos={1,2}
    check(not pcall(V.validate,data),"reject malformed point")
    data=V.snapshot()
    data.scope="111-333"
    check(not pcall(V.validate,data),"reject another place")
    check(not pcall(V.restore,"bad json") and list[1].name=="Home","bad JSON leaves live state intact")
    local legacy=V.validate({version=1,scope="111-222",points={{name="Old",pos={2,3,4}}}})
    check(legacy.routes[1].enabled and legacy.routes[1].pos.Y==3,"legacy triple migration")
    V.profileAction("Import","Imported",V.export())
    V.profileAction("Rename","Alias")
    check(V.db.profiles[3].name=="Alias","export import rename")
    V.profileAction("Delete")
    check(#V.db.profiles==2 and V.db.auto==first,"delete unrelated profile")
    failWrite=true
    check(not pcall(V.profileAction,"Create","New") and #V.db.profiles==2,"failed verification is never acknowledged")
    failWrite=false
    check(files["Heavenly-111-222-33.json"]=="truncated","storage is scoped by game place and user")
    -- Simulate a torn primary with a verified previous generation.
    files["Heavenly-111-222-33.bak.json"]=json:JSONEncode(V.db)
    V.boot()
    check(V.storage=="Recovered backup" and V.active==first and not current,"recover backup and autoload safely")
    V.profileAction("Disable autoload")
    check(not V.db.auto,"disable autoload")
    V.profile=first
    V.profileAction("Delete")
    check(not V.db.auto and not V.active,"delete active leaves workspace intact")
    for i=1,80 do V.beginJump(run,Vector3.new(i,0,i)) V.endJump(run,"rejected",Vector3.zero) end
    local count=0 for _ in pairs(V.learned) do count=count+1 end
    check(count==64,"bounded learning history")
    cleanup()
end
suite()
]====])

extra("V2 recovery, playback and routines",[====[
local function suite()
    local function check(ok,label) assert(ok,label.." / "..status.Text) print("OK",label) end
    local function point(x,z,name)
        local a={pos=Vector3.new(x,0,z or 0),name=name}
        add(a) return a
    end
    local function reset()
        stop("reset") tick(4) root.Position=up*3 air=0 hum.Jump=false hum.Sit=false hum.Health=100
        hum.FloorMaterial="Grass" hum.dir=Vector3.zero jumps=0 tweenOn=false parkour=true pf.fail=false
        options.autoRetry=false options.delayEnabled=false
        ground=function() return 0 end
    end
    reset()
    pf.fail=true
    ground=function(x,z) if x<=1 or x>=19 or (z>=9 and z<=11.1) then return 0 end end
    local bridge=point(23)
    start(bridge)
    local maxZ,bad=0,false
    for _=1,260 do
        tick(1) maxZ=math.max(maxZ,root.Position.Z)
        if not ground(root.Position.X,root.Position.Z) then bad=true end
        if not current then break end
    end
    check(not bad and maxZ>=9 and jumps==0 and status.Text:match("Arrived"),"side bridge crosses on foot with navmesh offline")
    reset()
    local r={name="Disconnected",steps={{pos=Vector3.new(-20,0,0)},{pos=Vector3.new(3,0,0)},{pos=Vector3.new(16,0,0)}}}
    add(r)
    pf.fail=true
    ground=function(x) if x>=-4 then return 0 end end
    start(r) tick(500)
    check(status.Text:match("Arrived") and root.Position.X>15 and tweenCount==0,"smart entry recovers unreachable first point")
    root.Position=up*3 V.settings.entry="Beginning"
    start(r) tick(450)
    check(paused and paused.index==1,"strict entry never silently skips start")
    reset()
    V.settings.entry="Nearest"
    root.Position=Vector3.new(3,3,0) r.reverse=true
    start(r) tick(3)
    check(current and current.index>1 and root.Position.X<=3,"nearest entry respects reverse playback order")
    reset()
    V.settings.entry="Smart"
    local a,b=point(12),point(22)
    local g={id=V.uid(),name="Pair",items={a.id,b.id},shuffle=false}
    V.groups={g}
    local routine={id=V.uid(),kind="routine",name="Circuit",count=1,loop=false,enabled=true,steps={
        {kind="group",ref=g.id,enabled=true,delay="0s",failure="Retry"},
        {kind="wait",enabled=true,delay="3s",failure="Retry"},
        {kind="route",ref=a.id,enabled=true,delay="0s",failure="Stop"}}}
    V.routines={routine}
    mode="Random"
    local q=V.expand(routine)
    check(q[1].ref==a.id and q[2].ref==b.id and #q==4,"ordered group ignores outer random mode")
    r.enabled=false bridge.enabled=false
    local first=V.chooseNext("Random",nil)
    r.enabled=true bridge.enabled=true
    check(first==a and V.chooseNext("Random",first)==b,"group batch remains ordered between random draws")
    check(V.used(a.id)==g.name and V.used(g.id)==routine.name,"detect dependencies before deletion")
    local invalid=V.snapshot()
    invalid.groups={{id=g.id,name="Loop",shuffle=false,items={g.id}}}
    check(not pcall(V.validate,invalid),"reject recursive group")
    V.restore(V.export())
    routine=V.routines[1]
    start(routine) tick(52)
    check(current and current.cursor==3 and current.remaining>0 and root.Position.X>20,"routine runs two routes then waits")
    pause() tick(5)
    check(paused.item==routine and paused.remaining and paused.cursor==3,"pause preserves routine cursor and wait")
    start(paused.item,paused) tick(2)
    activity.nextButton.Activated:Fire() tick(60)
    check(status.Text:match("Arrived") and root.Position.X<14,"skip wait and finish next route")
    reset()
    V.settings.recovery="Continue routine"
    start(routine) tick(24)
    local prior=current.cursor
    hum.Health=0 tick(1)
    check(pending and pending.resume.cursor==prior,"retain interrupted routine step")
    hum.Health=100 tick(170)
    check(status.Text:match("Arrived"),"routine finishes after respawn")
    reset()
    V.settings.recovery="Resume checkpoint"
    start(list[2]) tick(8)
    local checkpoint=current.index
    hum.Health=0 tick(1)
    check(pending and pending.resume.nearest and pending.resume.index==checkpoint,"preserve recording checkpoint on death")
    hum.Health=100 tick(100)
    check(status.Text:match("Arrived"),"resume from reachable checkpoint after death")
    reset()
    local leap={name="Gap",steps={{pos=Vector3.zero},{pos=Vector3.new(6,0,0),jump=true,from=Vector3.zero}}}
    add(leap) start(leap) tick(4)
    hum.Health=0 tick(1)
    check(V.lastKey and V.learned[V.lastKey].last.died and pending,"death in flight is never counted as success")
    local trace=json:JSONDecode(V.trace())
    check(#trace.attempts>=1 and #trace.attempts<=16 and trace.attempts[#trace.attempts].jump.died,"export measured flight trace")
    for i=1,40 do V.log({issue=tostring(i)}) end
    check(#V.history==16 and V.history[1].issue=="25","diagnostic history is bounded")
    reset()
    local friendRoot={Position=Vector3.new(23,3,0),Parent=char}
    local friendChar={FindFirstChild=function() return friendRoot end,FindFirstChildOfClass=function() return {Health=100} end}
    local friend={Name="Friend",DisplayName="Test",Character=friendChar,UserId=998}
    services.Players.GetPlayers=function() return {pl,friend} end
    local f={kind="follow",enabled=true,user=998,name="Test",continuous=true}
    start(f) tick(55)
    local x=root.Position.X
    check(current and x>14 and x<19,"follow stands off from the target")
    local computes=pf.computes
    tick(35)
    check(pf.computes==computes,"follow deadband prevents repeated path requests")
    friend.Character=nil tick(14)
    friendRoot.Position=Vector3.new(40,3,0)
    friend.Character=friendChar tick(70)
    check(current and root.Position.X>30,"follow reacquires a moving respawned friend")
    services.Players.GetPlayers=function() return {pl} end
    tick(20)
    check(not current and status.Text:match("Player left"),"leaving ends follow")
    reset()
    human=true V.settings.idle=true V.settings.idleTime="1s" V.settings.idleChance=100 V.settings.idleJump=0
    V.settings.idleDistance=1
    local home=point(0)
    start(home) tick(100)
    check(current and current.phase=="Idle" and flat(root.Position).Magnitude<1.4,"safe post-arrival idle stays near the point")
    stop("Stop idle") tick(30)
    check(not current and #tasks==0,"idle cancels cleanly")
    human=false
    -- Backoff, death recovery and explicit Stop cannot start a root tween.
    reset()
    local before=tweenCount
    ground=function(x) if x<2 then return 0 end end
    local unreachable=point(30)
    parkour=false tweenOn=false pf.fail=true options.autoRetry=true
    start(unreachable) tick(16)
    hum.Health=0 tick(2) hum.Health=100 tick(50)
    stop("Stop") tick(20)
    check(tweenCount==before and not pending and not current,"disabled tween stays off through respawn and backoff")
    reset()
    local frame={LookVector=Vector3.new(1,0,0)}
    CFrame.lookAt=function(p,target) return {eye=p,at=target} end
    local cam={CFrame=frame,CameraType="Custom",CameraSubject=hum}
    workspace.CurrentCamera=cam V.settings.reduced=true
    local loc=root.Position
    V.previewPoint(home)
    check(cam.CameraType=="Scriptable" and root.Position==loc,"camera preview never moves character")
    tick(160)
    check(cam.CameraType=="Custom" and cam.CFrame==frame and not V.camera,"preview automatically restores camera")
    V.previewPoint(home) V.restoreCamera()
    check(cam.CameraType=="Custom" and cam.CameraSubject==hum,"cancel restores camera subject")
    V.settings.markers="Enabled" V.settings.lines=true V.settings.numbers=true
    selected=leap V.targets()
    check(#V.source>=3 and V.source[#V.source].link,"numbered checkpoint and route overlay")
    V.settings.markers="Off" V.targets()
    check(#V.source==0,"disable waypoint overlay")
    V.settings.markers="Selected"
    for _,p in ipairs({"Menu","Appearance","Map","Diagnostics","Follow","Routines","Groups","Editor","Profiles","Recovery","Variation"}) do
        V.open(p) tick(6) check(V.extra.Visible and V.extra.CanvasSize.Y.Offset>20,"render "..p)
    end
    for _,size in ipairs({{320,560},{280,310},{568,290},{932,430},{384,830}}) do
        gui.AbsoluteSize={X=size[1],Y=size[2]}
        V.settings.scale=135 resize(999,999)
        check(panel.Position.X.Offset+panel.Size.X.Offset*V.scale.Scale<=size[1]+.01 and
            panel.Position.Y.Offset+panel.Size.Y.Offset*V.scale.Scale<=size[2]+.01,"scaled bounds "..size[1].."x"..size[2])
    end
    for i=1,25 do start(routine) tick(1) stop("cancel") end
    tick(30)
    check(not current and not pending and #tasks==0,"rapid routine cancellation drains workers")
    cleanup()
end
suite()
]====])

extra("Heavenly Macro editor and rules",[====[
local function suite()
    local function check(ok,label)
        assert(ok,label.." / "..status.Text)
        print("OK",label)
    end
    -- Capture the controls rendered by the real row and rules factories.
    local makeObject,items=Instance.new,{}
    Instance.new=function(class)
        local o=makeObject(class)
        items[#items+1]=o
        return o
    end
    for _,panel in ipairs({rows,V.extra}) do
        function panel:ClearAllChildren()
            for _,o in ipairs(items) do if o.Parent==self then o.Parent=nil end end
        end
    end
    local function find(key,parent)
        for i=#items,1,-1 do
            local o=items[i]
            if o.Parent==(parent or V.extra) and (o.Text==key or o.Name==key or o.PlaceholderText==key) then return o end
        end
        error("Missing "..key.." on "..V.page.." / "..status.Text)
    end
    local function press(key,parent) find(key,parent).Activated:Fire() end
    local function set(key,value)
        local box=find(key)
        box.Text=value
        box.FocusLost:Fire()
    end
    V.open("Routes")
    check(header.Text=="Heavenly Macro","branded idle header")
    gui.AbsoluteSize={X=568,Y=290}
    resize()
    check(V.short and body.Position.Y.Offset==141 and activity.menu.Position.Y.Offset<8,"landscape toolbar shares one line")
    gui.AbsoluteSize={X=320,Y=640}
    resize()
    check(not V.short and body.Position.Y.Offset==189 and activity.menu.Position.Y.Offset==50,"portrait toolbar restores actions")
    local a,b,c={name="A",pos=Vector3.zero},{name="B",pos=up},{name="C",pos=up*2}
    add(a) add(b) add(c)
    manage.Activated:Fire()
    local function move(key,mouse,cancel)
        local i={UserInputType=mouse and "MouseButton1" or "Touch",Position=Vector3.new(20,50,0)}
        find(key,rows).InputBegan:Fire(i)
        i.Position=Vector3.new(20,145,0)
        input.InputChanged:Fire(mouse and {UserInputType="MouseMovement",Position=i.Position} or i)
        if cancel then i.UserInputState="Cancel" end
        input.InputEnded:Fire(i)
    end
    move("Route 1")
    check(list[1]==a,"dragging scroll content cannot reorder")
    move("Move 1",false,true)
    check(list[1]==a and body.ScrollingEnabled,"cancelling handle restores scroll")
    do
        local prev=Vector2
        Vector2={new=function(x,y) return {X=x,Y=y} end}
        body.AbsolutePosition=Vector2.new(0,110)
        body.AbsoluteSize=Vector2.new(310,200)
        local i={UserInputType="Touch",Position=Vector3.new(20,250,0)}
        find("Move 1",rows).InputBegan:Fire(i)
        i.Position=Vector3.new(20,292,0)
        input.InputChanged:Fire(i)
        rs.Heartbeat:Fire(.05)
        check(body.CanvasPosition.Y>0,"drag near the screen edge scrolls the route list")
        fold.Activated:Fire() input.InputEnded:Fire(i) fold.Activated:Fire()
        check(list[1]==a and body.ScrollingEnabled,"folding cancels a pending reorder")
        body.CanvasPosition,Vector2=nil,prev
    end
    move("Move 1")
    check(list[3]==a and selected==a and body.ScrollingEnabled,"touch handles move a route on release")
    move("Move 1",true)
    check(list[3]==b and selected==b and list[1]==c,"mouse handles use scaled drag distance")
    V.query="c" redraw()
    move("Move 1")
    check(list[1]==c and status.Text:find("Clear Find"),"filtered drag leaves hidden rows intact")
    V.query="" redraw()
    V.selectMany.Activated:Fire()
    press("Route 3",rows) press("Route 1",rows)
    check(V.chosen[1]==b and V.chosen[2]==c and selected==b,"selection order separate from active route")
    V.selection.rules.Activated:Fire()
    workspace.CurrentCamera={CFrame={LookVector=up}}
    press("captureCamera")
    check(b.rules.captureCamera and c.rules.captureCamera and not a.rules and b.view==up and not V.settings.captureCamera,
        "bulk camera on overrides false global and captures the view")
    press("captureCamera")
    check(b.rules.captureCamera==false and not c.view,"explicit false override clears the camera")
    set("radius","0")
    set("radius","99")
    check(b.rules.radius==0 and c.rules.radius==0,"invalid override preserves explicit zero")
    press("Idle") press("idleForward") set("idleTime","3s-7s") set("idleDistance","2")
    check(c.rules.idleForward and b.rules.idleTime=="3s-7s" and b.rules.idleDistance==2,"idle rule editor")
    press("Interact") press("interactEnd") set("interactCount","3") set("interactCount","1.5")
    set("interactHold","-0.5")
    check(b.rules.interactEnd and b.rules.interactCount==3 and b.rules.interactHold==nil,"prompt overrides validate hold and repeat counts")
    press("Playback") press("manual") press("switchRoutes") set("switchTime","5s-2m") set("switchTime","0s")
    check(c.rules.switchTime=="5s-2m" and c.rules.switchRoutes and b.rules.manual=="Stop","playback override controls")
    press("Back to routes")
    V.selection.group.Activated:Fire()
    find("Group name").Text="In order"
    press("Create group")
    check(V.page=="Groups" and #V.groups==1 and V.groups[1].items[1]==b.id and V.groups[1].items[2]==c.id,
        "quick grouping from Routes preserves tap order and stable IDs")
    V.open("Menu") press("Global rules")
    press("captureCamera") set("radius","5")
    check(V.settings.captureCamera and V.rule(b,"captureCamera")==false and V.rule(a,"radius")==5 and V.rule(c,"radius")==0,
        "global changes affect only inherited values")
    press("Back to routes")
    V.details.Activated:Fire() press("Point rules") press("Inherit captureCamera")
    check(b.rules.captureCamera==nil and V.rule(b,"captureCamera") and not V.rule(c,"captureCamera"),
        "return one rule to inheritance without changing the rest of a selection")
    V.open("Routes") V.details.Activated:Fire()
    root.Position=Vector3.new(16,3,0)
    local key=b.id
    press("Update here")
    check(b.pos.X==16 and b.id==key and V.used(key) and b.rules.switchRoutes,"Update here preserves references and rules")
    press("Pick again")
    check(picking and picking.replace==b,"Pick again targets this route")
    play.Activated:Fire()
    check(not picking and b.pos.X==16,"cancelled pick leaves position intact")
    V.details.Activated:Fire() press("Pick again")
    local originalRay=workspace.Raycast
    workspace.CurrentCamera.ViewportPointToRay=function() return {Origin=up,Direction=up*(-1)} end
    workspace.Raycast=function()
        local part={FindFirstAncestorOfClass=function() end,IsA=function() return false end}
        return {Instance=part,Normal=up,Position=Vector3.new(14,0,0)}
    end
    input.TouchTapInWorld:Fire({X=15,Y=15},false)
    workspace.Raycast=originalRay
    check(not picking and #list==3 and b.id==key and b.pos.X==14 and V.used(key),
        "repicking updates the referenced route without appending")
    V.details.Activated:Fire() press("Record over")
    check(recording and recording.replace==b and not b.steps,"recording leaves the old point intact until saved")
    root.Position=Vector3.new(20,3,0) tick(1)
    play.Activated:Fire()
    check(not recording and b.pos.X==14,"cancelled recording leaves original point intact")
    V.details.Activated:Fire() press("Record over")
    root.Position=Vector3.new(27,3,0) tick(1)
    record.Activated:Fire()
    check(not recording and #b.steps==2 and b.id==key and b.pos==nil and #list==3 and V.used(key),
        "Save walk atomically replaces destination under the same ID")
    local original=b.steps
    V.details.Activated:Fire() press("Re-record")
    root.Position=Vector3.new(35,3,0) tick(1)
    finishRecord()
    check(b.steps==original and not recording,"interruption keeps an existing walk")
    V.details.Activated:Fire() press("Re-record")
    root.Position=Vector3.new(43,3,0) tick(1)
    record.Activated:Fire()
    check(b.steps~=original and b.steps[2].pos.X==43 and b.id==key and b.rules.manual=="Stop",
        "re-record updates walk in place")
    V.selectMany.Activated:Fire() V.selection.all.Activated:Fire()
    V.selection.delete.Activated:Fire() V.selection.delete.Activated:Fire()
    check(#list==3 and V.chosen and status.Text:find("In order"),"bulk deletion checks all dependencies first")
    V.selection.clear.Activated:Fire()
    press("Route 2",rows)
    V.selection.delete.Activated:Fire()
    check(#list==3 and V.checkedDelete,"bulk deletion requires confirmation")
    press("Route 2",rows) press("Route 2",rows)
    V.selection.delete.Activated:Fire()
    check(#list==3,"selection changes invalidate pending confirmation")
    V.selection.delete.Activated:Fire()
    check(#list==2 and not table.find(list,a) and not V.chosen,"confirmed bulk deletion removes only selected routes")
    selected=b
    manage.Activated:Fire()
    duplicate.Activated:Fire()
    check(selected~=b and selected.rules~=b.rules and selected.steps~=b.steps,"copied route gets independent rules and checkpoints")
    V.open("Rules") press("Clear all overrides") press("Clear all overrides")
    check(not selected.rules and b.rules.manual=="Stop","clear overrides affects only the copy")
    local data=V.export()
    V.open("Routes") V.selectMany.Activated:Fire() V.selection.all.Activated:Fire()
    V.restore(data)
    check(not V.chosen and not editOpen and V.lookup(list,key).rules.switchTime=="5s-2m",
        "restoring profile clears editor state and keeps point rules")
    V.open("Routes")
    start(V.lookup(list,key))
    pauseButton.Activated:Fire()
    local checkpoint=paused
    check(checkpoint and checkpoint.item.id==key,"pause captures recording checkpoint")
    activity.save.Activated:Fire()
    check(paused==checkpoint and pauseButton.Text=="Resume" and selected~=checkpoint.item,
        "saving a point while paused preserves resume state")
    manage.Activated:Fire()
    duplicate.Activated:Fire()
    check(paused==checkpoint and pauseButton.Text=="Resume" and #list==5,
        "copying a route while paused preserves resume state")
    pauseButton.Activated:Fire()
    check(current and current.item==checkpoint.item,"resume still targets the paused recording")
    stop("done")
    cleanup()
end
suite()
]====])

extra("Mobile controls, profile actions and onboarding",[====[
local function suite()
    local function check(ok,label)
        assert(ok,label.." / "..status.Text)
        print("OK",label)
    end
    -- Record controls as the shipped page factory builds them. Reuse its real
    -- Activated handlers rather than duplicating the profile/navigation code.
    local makeObject,items=Instance.new,{}
    Instance.new=function(class)
        local o=makeObject(class)
        o.kind=class
        items[#items+1]=o
        return o
    end
    V.extra.ClearAllChildren=function() items={} end
    local function find(key)
        for _,o in ipairs(items) do
            if o.Parent==V.extra and (o.Text==key or o.Name==key or o.PlaceholderText==key) then return o end
        end
        error("Missing "..key.." on "..V.page.." / "..status.Text)
    end
    local function press(key) find(key).Activated:Fire() end
    check(V.page=="Guide" and not V.db.guided and not current,"first run is a passive tour")
    V.open("Guide")
    press("Next tip") press("Next tip") press("Open Routes")
    check(V.page=="Routes" and body.Visible and V.db.guided and not current and #list==0,"complete guide without starting or creating routes")
    activity.menu.Activated:Fire() press("Help & quick tour") press("Replay quick tour")
    press("Skip tour")
    check(V.page=="Routes" and not current and not pending,"replay and skip guide")
    activity.save.Activated:Fire()
    check(selected and header.Text==selected.name and activity.peek.Visible,"save here updates fixed destination and Preview")
    for i,name in ipairs({"Routes","Follow","Motion","Profiles"}) do
        tabs[i].button.Activated:Fire()
        for j,t in ipairs(tabs) do assert(t.line.Visible==(j==i)) end
        check(V.page==name and play.Text=="Start" and not current,"open "..name.." without starting")
    end
    tabs[3].button.Activated:Fire()
    humanRow.Activated:Fire() activity.pc.Activated:Fire()
    check(human and V.settings.style=="PC" and prefs.Visible,"Human Mode style selection")
    activity.advanced.Activated:Fire()
    check(V.page=="Variation" and V.extra.Visible,"advanced movement reachable")
    activity.map.Activated:Fire() press("Show live path") press("Distance bands")
    check(V.settings.livePath and not V.settings.pathBand and not current,"live path settings without navigation")
    tabs[4].button.Activated:Fire()
    find("Name for a new profile").Text="Road"
    press("Save as")
    check(V.active and V.active==V.profile and not V.unsaved() and status.Text:find("On device"),"Save as via Profiles")
    local first=V.active
    press("Autoload")
    check(V.db.auto==first,"autoload targets selected profile")
    tabs[3].button.Activated:Fire() activity.mobile.Activated:Fire()
    tabs[4].button.Activated:Fire()
    check(V.unsaved() and find("Unsaved changes   •   On device"),"manual edits visible")
    failWrite=true
    press("Update") press("Update")
    check(V.unsaved() and status.Text:find("verify"),"failed Update shows error and keeps edits")
    failWrite=false
    press("Update") press("Update")
    check(not V.unsaved() and V.active==first,"confirm Update persists workspace")
    press("Export / Import") press("Export")
    local raw=find("Profile JSON").Text
    find("New profile name for import").Text="Imported"
    press("Import")
    check(#raw>0 and V.profile~=first and V.active==first and #V.db.profiles==2,"Import stages a new profile without loading")
    local imported=V.profile
    press("Load") press("Load")
    check(V.active==imported and V.settings.style=="Mobile" and V.settings.livePath and not V.settings.pathBand and not current,"Load updates runtime controls without travel")
    press("Autoload") press("Delete") press("Delete")
    check(not V.active and not V.db.auto and #V.db.profiles==1,"deleting loaded profile clears autoload")
    local friend={Name="Alex",DisplayName="Test player",UserId=789}
    services.Players.GetPlayers=function() return {pl,friend} end
    tabs[2].button.Activated:Fire() press("Choose a player") press("Friends only")
    press("            Test player   @Alex") press("Continuous") press("Random range")
    check(V.settings.user==789 and V.settings.varied and V.continuous and not current,"player, mode and spacing select without starting")
    play.Activated:Fire()
    check(current and current.owner.kind=="follow" and current.owner.continuous and play.Text=="Stop","header Start follows selected player")
    fold.Activated:Fire()
    check(not V.extra.Visible and not controls.Visible and play.Text=="Stop","fold hides scroll target while keeping Stop")
    play.Activated:Fire() fold.Activated:Fire()
    press("Once") press("Fixed distance")
    play.Activated:Fire()
    check(current and current.owner.kind=="follow" and not current.owner.continuous and not V.settings.varied,"Once with fixed distance")
    play.Activated:Fire() tick(3)
    tabs[1].button.Activated:Fire()
    for _,size in ipairs({{320,568},{568,290},{768,1024},{1366,768}}) do
        gui.AbsoluteSize={X=size[1],Y=size[2]}
        V.settings.scale=100 resize()
        local touch={UserInputType="Touch",Position=Vector3.new(9,10,0)}
        grip.InputBegan:Fire(touch)
        touch.Position=Vector3.new(9999,9999,0)
        input.InputChanged:Fire(touch)
        input.InputEnded:Fire(touch)
        check(not drag and play.Size.Y.Offset*V.scale.Scale>=40 and
            panel.Position.X.Offset+panel.Size.X.Offset*V.scale.Scale<=size[1]+.01 and
            panel.Position.Y.Offset+panel.Size.Y.Offset*V.scale.Scale<=size[2]+.01 and
            panel.Size.Y.Offset-196>=76,"drag bounds and action height "..size[1].."x"..size[2])
    end
    V.settings.livePath=false
    add({pos=Vector3.new(40,0,0)})
    play.Activated:Fire() tick(2)
    input.GetFocusedTextBox=function() return V.search end
    input.InputBegan:Fire({KeyCode="W"},false)
    check(current,"typing W in search keeps route active")
    input.GetFocusedTextBox=function() return nil end
    local function swipe(parent)
        guiParent.GetGuiObjectsAtPosition=function()
            return {{IsDescendantOf=function(_,v) return v==parent end}}
        end
        local touch={UserInputType="Touch",Position=Vector3.new(30,650,0)}
        input.InputBegan:Fire(touch,true)
        touch.Position=Vector3.new(85,650,0)
        input.InputChanged:Fire(touch)
        input.InputEnded:Fire(touch)
    end
    swipe(panel)
    check(current,"panel scroll leaves navigation alone")
    swipe(V.overlay)
    check(not current and paused and status.Text:match("Paused"),"non-interactive overlay never blocks thumbstick override")
    play.Activated:Fire()
    local previous=V.execute
    local attempts=0
    V.execute=function()
        attempts=attempts+1
        if attempts==1 then return false,"No safe crossing" end
        return true
    end
    options.autoRetry=true
    play.Activated:Fire() tick(2)
    check(current and pauseButton.Text=="Retry now" and play.Text=="Stop","retry countdown offers immediate action")
    pauseButton.Activated:Fire() tick(6)
    check(not current and attempts==2 and status.Text:match("Arrived"),"retry now bypasses countdown once")
    V.execute=previous
    cleanup()
end
suite()
]====])

execute("Connected two-bridge routes",[====[
local function bridges()
    options.autoRetry=false
    human,tweenOn,parkour,pf.fail=false,false,true,true
    local ray,create=workspace.Raycast,pf.CreatePath
    local function trial(length,mirror,reverse,width,angle,fault)
        stop("Clear") tick(3) list={}
        local c,s=math.cos(angle),math.sin(angle)
        local function localPoint(x,z) return x*c+z*s,mirror*(z*c-x*s) end
        local function world(x,z) return Vector3.new(x*c-mirror*z*s,0,x*s+mirror*z*c) end
        local origin,goal=world(0,0),world(length,0)
        if reverse then origin,goal=goal,origin end
        local removed=fault=="Removed"
        local function region(x,z)
            if x>=-17 and x<=16 and z>=-18 and z<=12 then return "A" end
            if math.abs(x+9.17)<=width*.5 and z>=12 and z<=63 then return "B" end
            if x>=-24 and x<=18 and z>=63 and z<=90 then return "C" end
            if not removed and x>=18 and x<=length-18 and math.abs(z-76.93)<=width*.5 then return "D" end
            if x>=length-18 and x<=length+18 and z>=-18 and z<=94 then return "E" end
        end
        local calls=0
        workspace.Raycast=function(self,p,d)
            calls=calls+1
            local x,z=localPoint(p.X,p.Z)
            if fault=="Ceiling" and x>66 and x<76 and z>=70 and z<=85 and p.Y<=4 and p.Y+d.Y>=4 then
                return {Position=p+up*(4-p.Y),Normal=up*(-1)}
            end
            return ray(self,p,d)
        end
        ground=function(x,z) if region(localPoint(x,z)) then return 0 end end
        pf.CreatePath=fault=="No service" and function() error("No path service") end or create
        jumps,air=0,0
        parkour=fault~="Walk only"
        pf.fail=fault~="Stale mesh"
        root.AssemblyLinearVelocity=Vector3.zero
        root.Position=origin+up*3
        local item={name="Two bridges",pos=goal}
        add(item)
        if fault=="Stale mesh" then
            V.settings.livePath=true
            V.previewPath()
            tick(80)
            local preview=V.idlePlan
            assert(preview and preview.done and preview.plan and preview.plan.bridge and
                (root.Position-origin-up*3).Magnitude<.01,"preview trusted stale navmesh")
            V.settings.livePath=false
            V.clearPath()
        end
        if fault=="Planner" then
            local result,done
            task.spawn(function()
                result=V.walkNetwork({root=root,h=hum},origin,goal,function() return true end)
                done=true
            end)
            for _=1,65 do tick(1) if done then break end end
            assert(done and result and result.bridge and calls<20400,"bounded planner failed")
            local prior=origin
            for _,step in ipairs(result) do
                assert(not step.jump and V.walkStrip(prior,step.p,.68),"incomplete bridge plan")
                prior=step.p
            end
            assert((prior-goal).Magnitude<.01 and flat(root.Position-origin).Magnitude==0,"planner moved avatar")
            return
        end
        start(item)
        if fault=="Cancel" then
            tick(14)
            assert(current and current.phase=="Checking connected floor","planner must yield")
            stop("Cancel bridge")
            local alt={name="Short",pos=world(4,0)}
            add(alt) start(alt) tick(70)
            assert(not current and status.Text:match("Arrived") and (feet(root)-alt.pos).Magnitude<1.6,"stale planner resumed")
            return
        end
        local firstMove,history,maxDist=0,"",0
        local velocity=Vector3.zero
        for i=1,900 do
            local old=root.Position
            tick(1)
            -- Point avatar at 20 Hz with 120 studs/s² acceleration and inertia.
            local delta=hum.dir*16-velocity
            velocity=velocity+(delta.Magnitude>6 and delta.Unit*6 or delta)
            root.Position=old+velocity*.05
            root.AssemblyLinearVelocity=velocity
            local p=root.Position
            local x,z=localPoint(p.X,p.Z)
            local part=assert(region(x,z),string.format("Walked into void at %.2f %.2f",x,z))
            if part~=history:sub(-1) then history=history..part end
            if fault=="Removed live" and part=="C" then removed=true end
            if firstMove==0 and (p-up*3-origin).Magnitude>.1 then firstMove=i end
            maxDist=math.max(maxDist,flat(p-goal).Magnitude)
            if not current then break end
        end
        if removed or width<1 or fault=="Ceiling" then
            if fault=="Removed live" then assert(history=="ABC","failed before removal") end
            assert(not history:find("D") and not status.Text:match("Arrived"),status.Text)
        else
            assert(history==(reverse and "EDCBA" or "ABCDE") and status.Text:match("Arrived"),
                string.format("%s %s dist=%d width=%.1f mirror=%d angle=%.2f fault=%s",history,status.Text,length,width,mirror,angle,tostring(fault)))
            if not reverse then assert(maxDist>length+4,"no initial detour") end
        end
        assert(jumps==0 and tweenCount==0 and not current,"unnecessary jump, tween or unbounded search")
        return calls,firstMove
    end
    local worst,delay,total=0,0,0
    for _,length in ipairs({144,190}) do
        for _,mirror in ipairs({-1,1}) do
            for _,reverse in ipairs({false,true}) do
                for _,width in ipairs({2.4,6}) do
                    for _,angle in ipairs({0,.37}) do
                        local n,t=trial(length,mirror,reverse,width,angle)
                        worst,delay,total=math.max(worst,n),math.max(delay,t),total+1
                    end
                end
            end
        end
    end
    print("BRIDGE RESULTS",total,"max rays",worst,"latest moving frame",delay)
    trial(144,1,false,.7,0,"Thin")
    trial(191,1,false,4,0,"Removed")
    trial(189,-1,false,4,0,"Ceiling")
    trial(190,1,false,4,0,"No service")
    trial(190,1,false,4,0,"Walk only")
    trial(190,1,false,4,0,"Stale mesh")
    trial(190,1,false,4,0,"Removed live")
    trial(190,1,false,2.1,.37,"Planner")
    trial(190,1,false,4,0,"Cancel")
    -- A false jump label at the mouth of a level bridge, and tiny plank
    -- seams directly under both mesh waypoints and floor probes.
    workspace.Raycast=ray
    for _,missingMesh in ipairs({false,true}) do
        stop("Seam test") tick(3) list={}
        ground=function(x,z)
            if x<3 or x>37 then return 0 end
            if math.abs(z)<=1.2 and math.abs((x+2)%4-2)>.055 then return 0 end
        end
        pf.fail,pf.jump=missingMesh,true
        root.Position=up*3
        jumps,air=0,0
        local target={name="Plank bridge",pos=Vector3.new(40,0,0)}
        add(target)
        V.settings.livePath=true
        V.previewPath() tick(80)
        local preview=V.idlePlan
        assert(preview and preview.done and preview.plan and #preview.plan>0,"no deck preview")
        for _,p in ipairs(preview.plan) do assert(not p.jump and not p.takeoff,"false jump in deck preview") end
        start(target)
        for frame=1,200 do
            if missingMesh and math.abs(root.Position.X-4)<.1 then hum.FloorMaterial="Air" end
            tick(1)
        end
        assert(status.Text:match("Arrived") and jumps==0 and tweenCount==0 and root.Position.X>38,
            "level deck became a jump or retry: "..status.Text)
        V.settings.livePath=false V.clearPath()
    end
    ground=function(x) if x<1.5 or x>2.5 then return 0 end end
    assert(not V.walkStrip(Vector3.zero,Vector3.new(4,0,0),.52),"missing plank was treated as a seam")
    -- Simulate a physical obstruction missed by both mesh and rays. With
    -- automatic retries disabled the same run must take a different line.
    stop("Blocked stride") tick(3) list={}
    root.Position=up*3
    pf.fail,pf.jump=false,false
    ground=function() return 0 end
    local goal={pos=Vector3.new(26,0,0)}
    add(goal) start(goal)
    local hit,detoured=false,false
    for frame=1,180 do
        local prev=root.Position
        tick(1)
        local p=root.Position
        if p.X>=4.7 and p.X<6.7 and math.abs(p.Z)<.6 then root.Position=prev hit=true end
        if math.abs(p.Z)>.65 then detoured=true end
        if not current then break end
    end
    assert(hit and detoured and status.Text:match("Arrived") and jumps==0 and tweenCount==0,
        "stalled walk did not change line: "..status.Text)
    print("OK","bridge planner, missing or stale navmesh, live removal, overhead block, cancellation and walk-only")
    cleanup()
end
bridges()
]====])
execute("Follow traces",[====[
local function followTraces()
    local friendRoot={Position=Vector3.zero,Parent=char}
    local friendHum={Health=100}
    local friendChar={FindFirstChild=function() return friendRoot end,FindFirstChildOfClass=function() return friendHum end}
    local friend={Name="Moving",DisplayName="Target",Character=friendChar,UserId=998}
    services.Players.GetPlayers=function() return {pl,friend} end
    local function reset(continuous)
        stop("reset") tick(3)
        root.Position=up*3
        options.autoRetry=false
        start({kind="follow",enabled=true,user=998,name="Trace",continuous=continuous})
    end
    local function trace(name,path)
        reset(true)
        local began,stopped=false,false
        local stops,closest,before,settled=0,math.huge,pf.computes,0
        for i=1,260 do
            friendRoot.Position=path((i-1)*.05)+up*3
            tick(1)
            local d=flat(friendRoot.Position-root.Position).Magnitude
            local still=hum.dir.Magnitude<.05
            if began and still and not stopped and d>10 then stops=stops+1 end
            if not still then began=true end
            if i>215 and not still then settled=settled+1 end
            stopped=still
            closest=math.min(d,closest)
        end
        print(string.format("Follow %s: %d closing stops, %d path requests, %.2f studs inside desired, %d moving frames after settling",
            name,stops,pf.computes-before,math.max(0,7-closest),settled))
        assert(current,"Follow ended early")
        assert(stops==0 and pf.computes==before and settled==0 and closest>6.5,name.." tracking regressed")
        assert(math.abs(flat(friendRoot.Position-root.Position).Magnitude-7)<3.85,name.." missed its band")
    end
    trace("stationary",function() return Vector3.new(32,0,0) end)
    trace("running",function(t) return Vector3.new(30+12*math.min(t,6),0,0) end)
    trace("turn",function(t) return Vector3.new(30+12*math.min(t,2),0,12*math.clamp(t-2,0,3)) end)
    trace("stop-go",function(t) return Vector3.new(24+12*(math.min(t,1.5)+math.clamp(t-3,0,2)),0,0) end)
    trace("boundary",function(t) return Vector3.new(t<3 and 24 or 26.8+.25*math.sin(12*t),0,0) end)
    reset(false)
    for i=1,150 do
        friendRoot.Position=Vector3.new(22+i*.45,3,0)
        tick(1)
        if not current then break end
    end
    assert(not current and status.Text:match("Arrived") and (friendRoot.Position-root.Position).Magnitude<=10,
        "Once must catch a moving target")
    local finished=root.Position
    friendRoot.Position=Vector3.new(110,3,30)
    tick(20)
    assert(not current and (root.Position-finished).Magnitude==0,"Once resumed on its own")
    friendRoot.Position=Vector3.new(1,3,0)
    reset(false) tick(25)
    assert(not current and root.Position.X < -4,"Once did not step back from a close start")

    local rolls,random=0,math.random
    math.random=function(a,b)
        if a then return random(a,b) end
        rolls=rolls+1
        return rolls%2==1 and .25 or .75
    end
    V.settings.varied=true V.settings.nearMin=4 V.settings.nearMax=12
    friendRoot.Position=Vector3.new(36,3,0)
    reset(false) tick(7)
    assert(current and current.followRadius==6,"Once range")
    pause() tick(3)
    start(paused.item,paused) tick(6)
    assert(current and current.followRadius==6 and rolls==1,"Pause changed the sample")
    friendHum.Health=0 tick(15)
    assert(current and current.phase=="Waiting for player" and hum.dir.Magnitude==0,"Wait through death")
    friendHum.Health=100 tick(75)
    assert(not current and status.Text:match("Arrived") and rolls==1,"Once changed its sample")
    reset(true) tick(80)
    assert(current and current.followRadius==10 and rolls==2,"Continuous per-start sample")
    friendRoot.Position=Vector3.new(63,3,-4) tick(70)
    assert(current and current.followRadius==10 and rolls==2 and root.Position.X>50,"Resume without resampling")
    options.delayEnabled=false
    hum.Health=0 tick(2) hum.Health=100 tick(8)
    assert(current and current.followRadius==10 and rolls==2,"Local respawn changed the sample")
    input.InputBegan:Fire({KeyCode="W"},false) tick(6)
    assert(not current and not pending and paused and status.Text:match("Paused"),"Manual control pauses Follow")
    math.random=random V.settings.varied=false

    local routine={id=V.uid(),enabled=true,name="Follow then wait",kind="routine",count=1,steps={
        {kind="follow",user=998,enabled=true,continuous=true,delay="0s"},
        {kind="wait",enabled=true,delay="1s"}}}
    V.routines={routine}
    start(routine) tick(5)
    assert(current and current.followCenter,"Follow missing from routine")
    activity.nextButton.Activated:Fire() tick(6)
    assert(current and current.cursor==2 and not current.followCenter and hum.dir.Magnitude==0,"Skip leaked steering")
    tick(25)
    assert(not current and status.Text:match("Arrived"),"Routine failed to finish")

    -- No navmesh. A wall, void or elevated floor separates players even
    -- though their horizontal distance exactly equals the preferred radius.
    local ray=workspace.Raycast
    pf.fail=true parkour=false tweenOn=true
    for _,barrier in ipairs({"wall","drop","floor"}) do
        function workspace:Raycast(p,d)
            if barrier=="wall" and (p.X-3)*(p.X+d.X-3)<=0 and d.X~=0 then
                return {Position=p+d*((3-p.X)/d.X),Normal=Vector3.new(-1,0,0)}
            end
            return ray(self,p,d)
        end
        ground=function(x)
            if barrier=="drop" and x>=1.5 and x<=5.5 then return nil end
            if barrier=="floor" and x>3 then return 12 end
            return 0
        end
        friendRoot.Position=Vector3.new(7,barrier=="floor" and 15 or 3,0)
        reset(false)
        for i=1,270 do
            tick(1)
            assert(root.Position.X<1.5 and not status.Text:match("Arrived"),barrier.." was treated as reachable")
            if not current then break end
        end
        stop("Block test") tick(5)
    end
    workspace.Raycast=ray
    ground=function() return 0 end
    pf.fail=false
    -- Radial backup would step over this drop. Pick supported side footing.
    ground=function(x) if x> -1.3 then return 0 end end
    friendRoot.Position=Vector3.new(1,3,0)
    reset(false) tick(115)
    assert(not current and status.Text:match("Arrived") and root.Position.X> -1.3 and
        (friendRoot.Position-root.Position).Magnitude>4,"Missing safe alternate footing")
    assert(tweenCount==0 and jumps==0,"Follow used a tween or an unnecessary jump")
    stop("Trace complete")
end
followTraces()
]====])
execute("Human steering measurements",[====[
local function humanTraces()
    local point={pos=Vector3.new(180,0,0)}
    add(point)
    local function trial(style,fps,hazard)
        local dt=1/fps
        stop("reset") tick(4)
        root.Position=up*3
        hum.dir=Vector3.zero
        human=style~="Off"
        V.settings.style=style
        chance=0
        options.drift=100
        options.hop=0
        local seed=179
        math.random=function(a,b)
            seed=seed*16807%2147483647
            local n=seed/2147483647
            if not a then return n end
            if not b then b,a=a,1 end
            return a+math.floor(n*(1+b-a))
        end
        ground=function(x,z)
            if not hazard or x<60 or x>124 or math.abs(z)<=1.05 then return 0 end
        end
        start(point)
        local peak,turns,last,hazardPeak,sharp=0,0,0,0,0
        local prev=0
        for i=1,16*fps do
            now=now+dt
            for k=#tasks,1,-1 do
                local ok,msg=coroutine.resume(tasks[k])
                assert(ok,msg)
                if coroutine.status(tasks[k])=="dead" then table.remove(tasks,k) end
            end
            rs.render(dt)
            root.Position=root.Position+hum.dir*(16*dt)
            rs.Heartbeat:Fire(dt)
            local x,z=root.Position.X,math.abs(root.Position.Z)
            peak=math.max(peak,z)
            if hazard and x>=60 and x<=124 then hazardPeak=math.max(hazardPeak,z) end
            assert(ground(x,root.Position.Z),"Human Mode left the supported strip")
            if math.abs(hum.dir.Z)>.075 then
                if hum.dir.Z*last<0 then turns=turns+1 end
                last=hum.dir.Z
            end
            sharp=math.max(sharp,math.abs(hum.dir.Z-prev))
            prev=hum.dir.Z
            if not current then break end
        end
        assert(status.Text:match("Arrived") and not current and root.Position.X>178,"Human trial: "..status.Text)
        print(string.format("Human %s %d Hz%s: %.2f peak, %d changes, %.2f max change/frame, %.2f narrow peak",
            style,fps,hazard and " beam" or "",peak,turns,sharp,hazardPeak))
        return peak,turns,hazardPeak,sharp
    end
    for _,fps in ipairs({20,60,120}) do
        local off=trial("Off",fps)
        local mobile,smooth,_,soft=trial("Mobile",fps)
        local pc,snappy,_,hard=trial("PC",fps)
        assert(off==0 and mobile>2.4 and mobile<3.2 and pc>1.6 and pc<2.2,"Style amplitude")
        assert(smooth>=5 and snappy>=smooth+5 and snappy<24 and soft<.2 and hard>soft,"Style timing")
    end
    for _,style in ipairs({"Mobile","PC"}) do
        local peak,_,beam=trial(style,30,true)
        assert(peak>1.5 and beam<.2 and jumps==0,"Steering did not recede near a beam")
    end
end
humanTraces()
]====])

extra("Nearby players and weighted route picks",[====[
local function nearbyTest()
    local function spot(x)
        local r={pos=Vector3.new(x,0,0)}
        add(r)
        return r
    end
    local a,b,c=spot(30),spot(60),spot(90)
    local function visitor(x,y,dead)
        local r={Position=Vector3.new(x,y or 3,0),Parent=char}
        return {root=r,Character={FindFirstChild=function() return r end,
            FindFirstChildOfClass=function() return {Health=dead and 0 or 100} end}}
    end
    local other=visitor(55)
    local visitors={pl,other,visitor(88),visitor(92),visitor(31,3,true),visitor(30,11),{Name="Unspawned"}}
    Players.GetPlayers=function() return visitors end
    local s=V.settings
    s.peopleRadius=5
    assert(V.nearCount(a)==0 and V.nearCount(b)==1 and V.nearCount(c)==2,"radius, self, dead, floors")
    s.peopleRule,s.peopleMin="Exactly",1
    assert(V.chooseNext("In order",a)==b and V.chooseNext("Random")==b)
    start(c) tick(2) assert(not current and root.Position.X==0)
    s.peopleRule,s.peopleMax="At most",1
    assert(V.chooseNext("In order",b)==a and V.chooseNext("Single")==nil)
    s.peopleRule="At least"
    assert(V.chooseNext("In order",c)==b)
    s.peopleRule="Range"
    assert(V.chooseNext("Random")==b)
    V.groups={{id=V.uid(),name="Pairs",items={c.id,b.id,a.id},shuffle=false}}
    assert(V.chooseNext("Random")==b,"group includes excluded stop")
    s.peopleRule="Any"
    local options={{a.id},{c.id}}
    for _,bias in ipairs({"More","Fewer"}) do
        s.peopleBias=bias
        local count=0
        for i=1,100 do
            if V.drawSpot(options,V.population(),function() return (i-.5)/100 end)==1 then count=count+1 end
        end
        assert(count==(bias=="More" and 20 or 80),"4x roulette changed")
    end
    s.peopleRule,s.peopleLabels="Exactly",true
    V.open("Nearby players") tick(5)
    V.profileAction("Save as","Counts")
    s.peopleRule="Any"
    V.profileAction("Load")
    assert(V.settings.peopleRule=="Exactly" and V.settings.peopleRadius==5 and V.settings.peopleBias=="Fewer")
    start(list[2]) tick(8) assert(current)
    other.root.Position=Vector3.new(30,3,0)
    tick(7)
    assert(not current and hum.dir.Magnitude==0 and root.Position.X<25,"new limit did not stop walker")
    print("OK","crowd limits, group ordering, 4x weights, profile and changes during travel")
    cleanup()
end
nearbyTest()
]====])

extra("RNG RollAttacks shutdown recovery",[====[
local function reconnectTest()
    local notifications=signal()
    local code,calls,fetches=288,{},0
    local service={TeleportInitFailed=signal()}
    services.TeleportService=service
    services.GuiService={GetErrorCode=function() return {Value=code} end,ErrorMessageChanged=notifications}
    function service:Teleport(place,who)
        assert(place==game.PlaceId and who==player)
        table.insert(calls,"match")
    end
    function service:TeleportToPlaceInstance(place,id,who)
        assert(place==game.PlaceId and who==player)
        table.insert(calls,id)
    end
    local other="00000000-0000-0000-0000-000000000002"
    game.JobId="00000000-0000-0000-0000-000000000001"
    function game:HttpGet(url)
        fetches=fetches+1
        assert(url:find("119338513416973/servers/Public"))
        return json:JSONEncode({data={{id=game.JobId,playing=1,maxPlayers=10},
            {id="00000000-0000-0000-0000-000000000003",playing=10,maxPlayers=10},
            {id=other,playing=2,maxPlayers=10}}})
    end
    V.initReconnect()
    assert(not V.rng and #notifications.callbacks==0)
    game.GameId,game.PlaceId=10768634654,119338513416973
    services.GuiService=nil V.initReconnect()
    assert(V.rng and not V.shutdownSignal)
    services.GuiService={GetErrorCode=function() return {Value=code} end,ErrorMessageChanged=notifications}
    V.initReconnect()
    V.open("Server shutdown")
    notifications:Fire() tick(70)
    assert(not V.rejoining and #calls==0)
    V.settings.shutdown="Server hop"
    for _,n in ipairs({267,277,278,285,287}) do code=n notifications:Fire() end
    assert(not V.rejoining)
    code=288
    notifications:Fire() notifications:Fire()
    assert(V.rejoining and play.Text=="Stop")
    play.Activated:Fire() tick(80)
    assert(#calls==0 and fetches==0,"Stop did not cancel countdown")
    notifications:Fire() notifications:Fire() tick(75)
    assert(#calls==1 and calls[1]==other and fetches==1,"hop duplicated or wrong server")
    service.TeleportInitFailed:Fire(player,"Full","Busy",game.PlaceId)
    tick(80)
    assert(#calls==2 and calls[2]=="match")
    stop("cancel")
    V.settings.shutdown="Rejoin" code=274 notifications:Fire() tick(80)
    assert(#calls==3 and calls[3]=="match" and fetches==1)
    service.TeleportInitFailed:Fire(player,nil,nil,game.PlaceId)
    cleanup() tick(160)
    assert(#calls==3,"shutdown retry after cleanup")
    print("OK","RNG only, off by default, ignores kicks, cancellable hop, rejoin, failure and cleanup")
end
reconnectTest()
]====])

execute("Live plan rendering and movement parity",[====[
local function previewTest()
    local function has(text)
        for _,t in ipairs(V.source or {}) do if t.label and t.label:find(text) then return true end end
    end
    local cam={WorldToScreenPoint=function(_,p) return Vector3.new(60+p.X*3,150+p.Z,1),true end}
    workspace.CurrentCamera=cam
    V.settings.markers="Off"
    local item={pos=Vector3.new(100,0,0)}
    add(item)
    human=true chance=0 options.hop=0 options.drift=100
    local function trial(show)
        local samples,seed,draws={},179,0
        root.Position=up*3
        V.settings.livePath=show
        math.random=function(a,b)
            seed=seed*16807%2147483647 draws=draws+1
            local n=seed/2147483647
            if not a then return n end
            if not b then b,a=a,1 end
            return a+math.floor(n*(1+b-a))
        end
        if show then
            V.previewPath() tick(12)
            assert(V.idlePlan and V.idlePlan.done and #V.idlePlan.plan>1 and has("Goal"))
            assert(not current and not V.camera and not next(V.learned) and draws==0 and root.Position.X==0)
        end
        start(item)
        local drift=false
        for i=1,220 do
            tick(1)
            samples[i]=root.Position
            if has("Drift") then drift=true end
            assert(#V.pool<=96)
            if not current then break end
        end
        assert(status.Text:match("Arrived") and (not show or drift))
        tick(8)
        assert(not V.idlePlan and #V.source==0,"stale after arrival")
        return samples,draws
    end
    local off,offDraws=trial(false)
    local on,onDraws=trial(true)
    assert(#off==#on and offDraws==onDraws)
    for i,p in ipairs(off) do assert((on[i]-p).Magnitude<.00001,"overlay changed motion") end
    local leap={steps={{pos=Vector3.new(100,0,0),takeoff=true},{pos=Vector3.new(106,0,0),jump=true,from=Vector3.new(100,0,0)}}}
    add(leap) tick(14)
    assert(has("Lift") and has("Land"),"missing recording")
    V.settings.pathJumps=false tick(5) assert(not has("Lift") and not has("Land"))
    V.settings.livePath=false tick(7)
    assert(not V.idlePlan and #V.source==0)
    for _,p in ipairs(V.pool) do assert(not p.tag.Visible and not p.line.Visible) end
    V.settings.livePath=true pf.fail=true selected=item root.Position=up*3
    ground=function(x) if x<=120 or x>=185 then return 0 end end
    local partial={pos=Vector3.new(190,0,0)}
    add(partial)
    V.previewPath() tick(120)
    assert(V.idlePlan and V.idlePlan.done and V.idlePlan.partial and has("Partial"),"missing partial approach")
    for _,t in ipairs(V.source) do assert(t.p.X<=120 or not t.link,"false line across unknown gap") end
    ground=function() return 0 end
    selected=item
    local targetRoot={Position=Vector3.new(30,3,0),Parent=char}
    local friend={Name="Test",UserId=99,Character={FindFirstChild=function() return targetRoot end,
        FindFirstChildOfClass=function() return {Health=100} end}}
    Players.GetPlayers=function() return {pl,friend} end
    start({name="Trace",kind="follow",user=99,enabled=true,continuous=true})
    tick(12)
    assert(has("7.0 ± 3.0") and #V.source>=45 and #V.source<=96,"missing follow bands")
    V.settings.nearby=1 targetRoot.Position=Vector3.new(40,3,0)
    tick(6)
    assert(has("7.0 ± 1.0") and current.followCenter.X==40,"band not updated")
    V.settings.pathBand=false tick(6)
    assert(#V.source<10,"bands still visible")
    stop("Reset") tick(3) root.Position=up*3
    V.previewPath() tick(1) stop("cancel") tick(12)
    assert(not V.idlePlan and #tasks==0 and #V.source==0)
    V.previewPath() tick(2) pl.CharacterRemoving:Fire(char) tick(8)
    assert(not V.idlePlan and #tasks==0)
    cleanup()
    assert(not V.source and #V.pool==0)
    print("OK","live path preview, drift, frame parity, jump layers and cancellation")
end
previewTest()
]====])

extra("Macro route rules and directional markers",[====[
local function macroRules()
    local v=Vector3.new
    local s=V.settings
    local a={name="First",pos=v(7,0,0),face=v(0,0,-1)}
    local b={name="Walk",steps={{pos=v(0,0,0)},{pos=v(30,0,0)}},face=v(1,0,0)}
    add(a) add(b)
    local cam={CFrame={LookVector=v(0,0,1)}}
    workspace.CurrentCamera=cam
    CFrame.lookAt=function(p,q) return {Position=p,LookVector=(q-p).Unit} end
    V.setRule(b,"captureCamera",true)
    assert(b.view.Z==1 and not a.view and not s.captureCamera)
    s.idle=true s.radius=4
    V.setRule(a,"idle",false)
    V.setRule(a,"radius",0)
    assert(not V.rule(a,"idle") and V.rule(a,"radius")==0)
    assert(V.rule(b,"idle") and V.rule(b,"radius")==4)
    local raw=V.export()
    V.restore(raw)
    a,b=list[1],list[2]
    s=V.settings
    assert(b.face.X==1 and b.view.Z==1 and V.rule(b,"captureCamera"))
    assert(not V.rule(a,"idle") and V.rule(a,"radius")==0)
    V.setRule(a,"idle",nil) V.setRule(a,"radius",nil)
    assert(not a.rules and V.rule(a,"idle") and V.rule(a,"radius")==4)
    for key,value in pairs({manual="Freeze",switchTime="0s",interactCount=1.5,interactHold=-.5,unknown=true}) do
        local d=V.snapshot() d.routes[1].rules={[key]=value}
        assert(not pcall(V.validate,d),"invalid rule accepted "..key)
    end
    selected=a
    updateMarker()
    assert(#V.decor==11 and V.decor[1].Name=="Head" and V.decor[9].CFrame.Position.Z<0)
    for _,p in ipairs(V.decor) do assert(not p.CanCollide and not p.CanQuery and not p.CanTouch) end
    root.Position=v(90,3,0) updateMarker()
    assert(#V.decor==1 and V.decor[1].Name=="Destination")
    s.reduced=true V.previewPoint(a) updateMarker()
    assert(#V.decor==11,"far preview did not show avatar")
    V.restoreCamera()
    s.markers="Off" updateMarker()
    assert(#V.decor==0)
    -- Forward idle must not choose a different direction to get around a ledge.
    root.Position=v(0,3,0)
    local run={item=a,owner=a,root=root,h=hum,char=char}
    current=run
    s.idleForward=true s.idleJump=0 s.idleDistance=2
    root.CFrame={LookVector=v(1,0,0)}
    ground=function(x) if x<=2.1 then return 0 end end
    V.idleMove(run,Vector3.zero)
    assert(hum.dir.Magnitude==0 and direction.Magnitude==0,"no braking room")
    ground=function() return 0 end
    task.spawn(function() root.CFrame={LookVector=v(1,0,0)} V.idleMove(run,Vector3.zero) brake() end)
    local peak=0
    for i=1,20 do tick(1) peak=math.max(peak,root.Position.X) assert(root.Position.Z==0) end
    assert(peak>=1.5 and root.Position.X<.5,"forward idle step and return")
    cleanup()
    print("OK","point inheritance, saved recordings, camera, invalid overrides, block direction, idle edge")
end
macroRules()
]====])

extra("Macro route crowd switching and shuffle",[====[
local function macroCrowds()
    local v=Vector3.new
    local a={name="Around",steps={{pos=v(0,0,0)},{pos=v(40,0,0)},{pos=v(40,0,40)}}}
    local b={name="Quiet",pos=v(0,0,60)}
    add(a) add(b)
    local function visitor(x,z,t)
        local body={Position=v(x,3,z),Parent=char}
        return {root=body,Team=t,Character={FindFirstChild=function() return body end,
            FindFirstChildOfClass=function() return {Health=100} end}}
    end
    local team={}
    pl.Team=team
    local corner,mid,friend=visitor(39,1),visitor(17,0),visitor(41,3,team)
    Players.GetPlayers=function() return {pl,corner,mid,friend} end
    local s=V.settings
    s.peopleRadius=4
    assert(V.nearCount(a)==0)
    s.peopleScope="Whole route"
    assert(V.nearCount(a)==3 and V.nearCount(b)==0,"double counted corner or missed an interior segment")
    s.peopleFilter="Opponents"
    assert(V.nearCount(a)==2)
    s.crowdBand,s.crowdHighlight=true,true
    CFrame.fromMatrix=function(p,x,y) return {Position=p,x=x,y=y} end
    selected=a updateMarker()
    assert(#V.outlines==2 and #V.decor==6 and V.decor[3].Size.X==40)
    s.crowdBand,s.crowdHighlight=false,false
    updateMarker()
    assert(#V.outlines==0 and #V.decor==1)
    s.strictPick=true
    s.peopleBias="Fewer" assert(V.chooseNext("Random",b)==b)
    s.peopleBias="More" assert(V.chooseNext("Random",a)==a)
    s.crowdSwitch=true s.crowdThreshold=1 s.crowdCooldown=2
    start(b) tick(6)
    assert(current and current.item==a,"switch toward crowd")
    s.peopleBias="Fewer" tick(16)
    assert(current and current.item==a,"did not respect cooldown")
    tick(36)
    assert(current and current.item==b,"switch away from crowd")
    stop("off")
    s.peopleBias="None" s.fairShuffle=true V.visits={}
    for i=1,24 do V.onVisit(a) end
    assert(#V.visits==12)
    local draws=0
    for i=1,100 do
        if V.drawSpot({{a.id},{b.id}},nil,function() return (i-.5)/100 end)==1 then draws=draws+1 end
    end
    assert(draws>0 and draws<10,"recent arrivals should be less likely, not excluded")
    V.open("Nearby players") tick(6)
    cleanup()
    print("OK","route capsules, distinct opponents, strict picks, switches, cooldown, recency weights")
end
macroCrowds()
]====])

extra("Macro prompt holds and session controls",[====[
local function macroSessions()
    local v=Vector3.new
    local a={name="Chest",pos=v(24,0,0)}
    add(a)
    local prompts={PromptShown=signal(),PromptHidden=signal()}
    services.ProximityPromptService=prompts
    V.watchPrompts()
    local function door(x,duration)
        local p={Enabled=true,MaxActivationDistance=6,HoldDuration=duration,count=0,ends=0,
            Parent={IsA=function(_,name) return name=="BasePart" end,Position=v(x,3,0)}}
        function p:InputHoldBegin() self.count=self.count+1 self.at=now end
        function p:InputHoldEnd() self.ends=self.ends+1 self.elapsed=now-self.at end
        prompts.PromptShown:Fire(p)
        return p
    end
    local path,chest=door(8,.2),door(24,.25)
    local s=V.settings
    s.interactPath=true
    V.setRule(a,"interactEnd",true) V.setRule(a,"interactCount",3) V.setRule(a,"interactHold",0)
    V.open("Interactions") start(a) tick(100)
    assert(not current and not V.holdToken and path.count==1 and path.ends==1)
    assert(chest.count==3 and chest.ends==3 and chest.elapsed>=.249,"arrival repeats or game minimum")
    V.setRule(a,"interactHold",2)
    start(a) tick(4)
    assert(V.holdToken) stop("cancel") tick(50)
    assert(chest.count==4 and chest.ends==4 and not V.holdToken,"late prompt after Stop")
    prompts.PromptHidden:Fire(chest)
    V.setRule(a,"interactEnd",false)
    local calls={}
    local tp={TeleportInitFailed=signal()}
    services.TeleportService=tp
    function tp:Teleport(place,who) table.insert(calls,place) end
    Players.PlayerAdded=signal()
    V.initReconnect()
    s.sessionMode="Rejoin" s.sessionTime="10s"
    V.open("Sessions") start(a) tick(12)
    assert(V.armed and V.sessionAt and not V.rejoining)
    pause() tick(230) assert(not V.rejoining and #calls==0,"paused timer fired")
    pauseButton.Activated:Fire() tick(205)
    assert(V.rejoining and V.rejoining.source=="Timer")
    stop("cancel") tick(75)
    assert(#calls==0 and not V.sessionAt,"cancelled timer dispatched")
    s.sessionMode="Off" s.staffHop=true s.staffIds="456, 123"
    start(a) tick(12)
    Players.PlayerAdded:Fire({UserId=12}) assert(not V.rejoining)
    Players.PlayerAdded:Fire({UserId=123}) assert(V.rejoining and V.rejoining.mode=="Server hop")
    tick(75) assert(#calls==1,"server list unavailable should fall back to matchmaking")
    stop("done")
    Players.PlayerAdded:Fire({UserId=456}) assert(not V.rejoining)
    cleanup()
    print("OK","visible prompts, hold minimum, Stop, timer pause, join filter, matchmaking fallback")
end
macroSessions()
]====])
