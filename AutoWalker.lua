-- Heavenly Universal V2 | Auto Walker
-- Standalone LocalScript in StarterPlayer > StarterPlayerScripts.
-- Session routes survive character respawns. Walk, jump and climb before using optional tween travel.

local function choose(list, mode, selected, last, random)
    if mode == "Single" then
        if selected and selected.enabled and table.find(list, selected) then return selected end
        return nil
    end
    local enabled = {}
    for _, item in ipairs(list) do
        if item.enabled then table.insert(enabled, item) end
    end
    if #enabled == 0 then return nil end
    local index = table.find(enabled, last)
    if mode == "In order" then
        if not index then return enabled[table.find(enabled, selected) or 1] end
        return enabled[index % #enabled + 1]
    end
    if index and #enabled > 1 then table.remove(enabled, index) end
    return enabled[random(1, #enabled)]
end

local function detour(list, main, here, goal, chance, resolve, random)
    if chance <= 0 or random(1, 100) > chance then return nil end
    local options = {}
    for _, item in ipairs(list) do
        if item.enabled and item ~= main and not item.steps and not item.seat then
            local point = resolve(item)
            if point then
                local a, b = (point-here).Magnitude, (point-goal).Magnitude
                if a >= 5 and b >= 5 and a+b <= (goal-here).Magnitude*1.6+10 then
                    table.insert(options, item)
                end
            end
        end
    end
    if #options > 0 then return options[random(1, #options)] end
end

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Run = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local PF = game:GetService("PathfindingService")
local player = assert(Players.LocalPlayer, "Auto Walker requires a client")
local guiParent = player:WaitForChild("PlayerGui")
local id = "HeavenlyAutoWalker"
local binding = id .. tostring({})
local old = guiParent:FindFirstChild(id)
if old then
    local close = old:FindFirstChild("Shutdown")
    if close then close:Fire() end
    old:Destroy()
end
local function make(class, parent, props)
    local obj = Instance.new(class)
    for k,v in pairs(props or {}) do obj[k] = v end
    obj.Parent = parent
    return obj
end
local gui = make("ScreenGui",guiParent,{Name=id,ResetOnSpawn=false,DisplayOrder=25})
local shutdown = make("BindableEvent",gui,{Name="Shutdown"})
local connections, disposed = {}, false
local function listen(event, fn)
    table.insert(connections,event:Connect(fn))
end
local list, selected, last = {}, nil, nil
local mode, auto, delay = "Single", false, 2
local options={delayEnabled=true,delayMax=2,autoRetry=true,keepTrying=true,drift=30,hop=10}
local spawnState={}
function spawnState.parse(text)
    local function seconds(value)
        local n,unit=value:match("^%s*(%d+)%s*([smh]?)%s*$")
        if not n then return end
        local amount=tonumber(n)*(({s=1,m=60,h=3600})[unit] or 1)
        if amount<=2147483647 then return amount end
    end
    local clean=text:lower():gsub("–","-"):gsub("—","-")
    local left,right=clean:match("^([^-]+)%-([^-]+)$")
    local a,b=seconds(left or clean),seconds(right or clean)
    if a and b and a<=b then return a,b end
end
function spawnState.format(t)
    local h,m,s=math.floor(t/3600),math.floor(t/60)%60,t%60
    return (h>0 and h.."h " or "")..(m>0 and m.."m " or "")..((s>0 or t==0) and s.."s" or "")
end
local function respawnDelay()
    if not options.delayEnabled then return 0 end
    if delay>=options.delayMax then return delay end
    return math.random(delay,options.delayMax)
end
local human, chance = false, 15
local parkour,autoStand,tweenOn,tweenSpeed,topPick=true,true,true,22,false
local current, pending, paused, recording, picking, marker
local redraw, refresh, start, stop, finishRecord, updateMarker
local direction = Vector3.zero
local function rig()
    local char = player.Character
    if not char or not char.Parent or char==spawnState.removing then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Parent==char and root.Parent==char and hum.Health > 0 then return hum,root end
end
local function grounded(h)
    return h.FloorMaterial ~= Enum.Material.Air
end
local function flat(v) return Vector3.new(v.X,0,v.Z) end
local castParams,castChar=RaycastParams.new(),nil
castParams.RespectCanCollide=true
local function cast(origin,delta)
    if castChar~=player.Character then
        castChar=player.Character
        -- Players passing over the pads are not new platforms or ceilings.
        local exclude={}
        for _,other in ipairs(Players:GetPlayers()) do
            if other.Character then table.insert(exclude,other.Character) end
        end
        castParams.FilterDescendantsInstances=exclude
    end
    return workspace:Raycast(origin,delta,castParams)
end
local function feet(root)
    local hit = cast(root.Position,Vector3.new(0,-12,0))
    return hit and hit.Position or root.Position-Vector3.new(0,3,0)
end
local function resolve(item)
    if not item then return end
    if item.kind then return end
    if item.steps then return item.steps[item.reverse and 1 or #item.steps].pos end
    if not item.part then return item.pos end
    if item.part:IsDescendantOf(workspace) then
        return item.part.CFrame:PointToWorldSpace(item.offset)
    end
end

-- Components share a single lifetime and one movement owner. Keep transient
-- references (characters, camera, paths and tasks) out of persistent state.
local V={
    groups={}, routines={}, learned={}, clock=0, serial=0, page="Menu", query="",
    settings={
        entry="Smart", recovery="Restart route", intensity=100, radius=0, facing="Saved",
        captureCamera=false, idle=false, idleTime="8s-22s", idleDistance=1, idleChance=35,
        idleJump=12, scale=100, opacity=96, reduced=false, preview=false, duration=.6,
        markers="Selected", names=true, numbers=false, arrows=true, distances=true,
        lines=false, range=400, alpha=85, debug=false, follow=7, nearby=3,
        varied=false, nearMin=5, nearMax=10, friends=true, user=0,
    },
}
function V.uid()
    V.serial=V.serial+1
    return "h"..V.serial
end
function V.vec(v)
    return v and {v.X,v.Y,v.Z}
end
function V.from(t)
    return t and Vector3.new(t[1],t[2],t[3])
end
function V.lookup(items,key)
    for _,v in ipairs(items) do if v.id==key then return v end end
end
function V.time(value)
    local a,b=spawnState.parse(value)
    if a then return a==b and a or math.random(a,b) end
end
function V.contains(item)
    if not item or not item.enabled then return false end
    if item.kind=="follow" then return item.user and item.user>0 end
    if item.kind=="routine" then return table.find(V.routines,item) end
    return table.find(list,item)
end
function V.capture(item)
    local _,r=rig()
    local camera=workspace.CurrentCamera
    item.face=r and r.CFrame and r.CFrame.LookVector
    item.view=V.settings.captureCamera and camera and camera.CFrame.LookVector or nil
end

-- Touch-friendly compact panel. The status and Stop stay visible when folded.
local rgb, dim = Color3.fromRGB, UDim2.new
local ink,white,sky,muted=rgb(9,18,34),rgb(240,249,255),rgb(135,219,255),rgb(27,45,66)
local accent,subtle,selectedBg=sky,rgb(176,197,220),rgb(35,72,104)
-- Cosmetic tweens never touch the avatar. Roblox replaces an in-progress
-- interpolation when the same property is animated again.
local function animate(obj,props,duration)
    if V.settings.reduced then
        for key,value in pairs(props) do obj[key]=value end
        return
    end
    TweenService:Create(obj,TweenInfo.new(duration or .16,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),props):Play()
end
local function outline(o,opacity)
    return make("UIStroke",o,{Color=rgb(137,200,251),Transparency=opacity or .86,
        ApplyStrokeMode=Enum.ApplyStrokeMode.Border})
end
local function round(obj)
    make("UICorner",obj,{CornerRadius=UDim.new(0,8)})
    return obj
end
V.overlay=make("Frame",gui,{Size=dim(1,0,1,0),BackgroundTransparency=1})
local panel = round(make("Frame",gui,{BackgroundColor3=ink,Position=UDim2.fromOffset(12,16),
    Size=UDim2.fromOffset(324,420),Active=true,ClipsDescendants=true}))
outline(panel,.57)
V.scale=make("UIScale",panel,{Scale=1})
local tint=make("Frame",panel,{BackgroundColor3=rgb(255,255,255),BorderSizePixel=0,
    Size=dim(1,0,1,0),BackgroundTransparency=.14})
round(tint)
make("UIGradient",tint,{Rotation=66,Color=ColorSequence.new(rgb(21,58,91),rgb(9,18,36))})
local function label(parent, text, x,y,w,h)
    return make("TextLabel",parent,{Text=text,BackgroundTransparency=1,TextColor3=white,
        TextSize=14,Font=Enum.Font.GothamMedium,TextXAlignment=Enum.TextXAlignment.Left,
        Position=UDim2.fromOffset(x,y),Size=dim(1,w,0,h),TextTruncate=Enum.TextTruncate.AtEnd})
end
local function button(parent,title,x,y,width,fn)
    local b = round(make("TextButton",parent,{Position=dim(x,2,0,y),Size=dim(width,-4,0,38),
        Text=title,TextColor3=white,BackgroundColor3=muted,Font=Enum.Font.GothamMedium,
        TextSize=13,TextTruncate=Enum.TextTruncate.AtEnd}))
    outline(b)
    b.Activated:Connect(function()
        if b.Parent and not V.settings.reduced then
            local alpha=b.BackgroundTransparency or 0
            b.BackgroundTransparency=math.min(1,alpha+.18)
            animate(b,{BackgroundTransparency=alpha},.12)
        end
        fn()
    end)
    return b
end
local function active(b,on)
    b.BackgroundColor3=on and accent or muted
    b.TextColor3=on and ink or subtle
end
-- The full row is a touch target. Its switch shows state by position and color.
local function switch(parent,title,subtitle,y,fn)
    local row=button(parent,"",0,y,1,fn)
    row.Size=dim(1,-6,0,subtitle and 56 or 42)
    local name=label(row,title,12,subtitle and 3 or 0,-77,subtitle and 26 or 42)
    name.Font=Enum.Font.GothamBold
    name.TextSize=13
    if subtitle then
        local desc=label(row,subtitle,12,26,-72,24)
        desc.TextSize=11
        desc.TextColor3=subtle
    end
    local track=round(make("Frame",row,{BorderSizePixel=0,Size=UDim2.fromOffset(37,20),
        Position=dim(1,-50,.5,-10)}))
    outline(track,.73)
    local knob=round(make("Frame",track,{Size=UDim2.fromOffset(14,14),
        BorderSizePixel=0,BackgroundColor3=white}))
    local previous
    return function(on)
        on=not not on
        if previous==on then return end
        local function update(o,values)
            if previous==nil then
                for k,v in pairs(values) do o[k]=v end
            else animate(o,values) end
        end
        update(track,{BackgroundColor3=on and accent or ink})
        update(knob,{BackgroundColor3=on and ink or white,Position=UDim2.fromOffset(on and 20 or 3,3)})
        update(row,{BackgroundColor3=on and rgb(30,60,86) or muted})
        previous=on
    end,row
end
local emblem=make("Frame",panel,{Position=UDim2.fromOffset(17,17),Size=UDim2.fromOffset(17,17),
    BackgroundColor3=accent,Rotation=45,BorderSizePixel=0})
make("UICorner",emblem,{CornerRadius=UDim.new(0,4)})
make("Frame",emblem,{BackgroundColor3=white,Size=UDim2.fromOffset(5,5),Position=UDim2.fromOffset(6,6),BorderSizePixel=0})
local header=label(panel,"Heavenly",45,4,-160,27)
header.TextSize=18
header.Font=Enum.Font.GothamBold
local subtitle=label(panel,"AUTO WALKER   /   V2",46,28,-150,15)
subtitle.TextSize=9
subtitle.TextColor3=sky
header.Active = true
local activity={drift=0,hop=0}
activity.strip=round(make("Frame",panel,{BackgroundColor3=rgb(10,25,43),BorderSizePixel=0,
    Size=dim(1,-20,0,37),Position=UDim2.fromOffset(10,47),BackgroundTransparency=.2}))
activity.lamp=round(make("Frame",activity.strip,{BackgroundColor3=sky,BorderSizePixel=0,
    Size=UDim2.fromOffset(7,7),Position=UDim2.fromOffset(9,14)}))
local status=label(activity.strip,"Ready to walk",23,0,-29,34)
status.TextColor3=subtle
status.TextWrapped = true
status.TextSize = 12
local rail=round(make("Frame",panel,{BackgroundColor3=muted,Position=UDim2.fromOffset(10,82),Size=dim(1,-20,0,3)}))
local fill=round(make("Frame",rail,{BackgroundColor3=sky,Size=dim(0,0,1,0)}))
function activity.show()
    if disposed then return end
    subtitle.Text=human and ("HUMAN  ·  Drift "..activity.drift.."   Hop "..activity.hop) or "AUTO WALKER   /   V2"
    subtitle.TextColor3=human and rgb(139,235,216) or sky
end
function activity.count(kind)
    activity[kind]=activity[kind]+1
    activity.show()
end
local function say(s)
    if disposed then return end
    if status.Text==s then return end
    status.Text=s
    local waiting=pending or s:find("Retry") or s:find("Waiting")
    local color=waiting and rgb(255,213,142) or s:match("^Arrived") and rgb(135,232,205) or sky
    if activity.color~=color then
        activity.color=color
        animate(activity.lamp,{BackgroundColor3=color})
        animate(emblem,{BackgroundColor3=color,Rotation=waiting and 90 or 45},.22)
    end
    fill.BackgroundColor3=color
    status.TextColor3=waiting and color or white
    local done,total=s:match("(%d+)/(%d+)$")
    local ratio=done and tonumber(total)>0 and tonumber(done)/tonumber(total)
    local fraction=ratio or (s:match("^Arrived") and 1 or 0)
    if activity.progress~=fraction then
        activity.progress=fraction
        animate(fill,{Size=dim(fraction,0,1,0)},.18)
    end
end
local folded, drag
local function resize(x,y,smooth)
    local area = gui.AbsoluteSize
    local scale=math.max(.1,math.min(V.settings.scale*.01,(area.X-6)/300,(area.Y-6)/275))
    V.scale.Scale=scale
    local w=math.min(area.Y<440 and 350 or 382,math.max(258,(area.X-8)/scale))
    local height=folded and 91 or math.min(555,math.max(265,(area.Y-16)/scale))
    local pos=UDim2.fromOffset(math.clamp(x or panel.Position.X.Offset,0,math.max(0,area.X-w*scale)),
        math.clamp(y or panel.Position.Y.Offset,0,math.max(0,area.Y-height*scale)))
    if smooth then animate(panel,{Position=pos,Size=UDim2.fromOffset(w,height)},.2)
    else panel.Position=pos panel.Size=UDim2.fromOffset(w,height) end
end
local body = make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=UDim2.fromOffset(7,181),Size=dim(1,-14,1,-188),ScrollBarThickness=3,
    ScrollBarImageColor3=sky,CanvasSize=UDim2.fromOffset(0,0),ScrollingDirection=Enum.ScrollingDirection.Y})
local controls=make("Frame",panel,{BackgroundTransparency=1,Position=UDim2.fromOffset(7,93),Size=dim(1,-14,0,84)})
local prefs=make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=body.Position,Size=body.Size,ScrollBarThickness=3,ScrollBarImageColor3=sky,
    CanvasSize=UDim2.fromOffset(0,554),ScrollingDirection=Enum.ScrollingDirection.Y,Visible=false})
local recovery=make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=body.Position,Size=body.Size,ScrollBarThickness=3,ScrollBarImageColor3=sky,
    CanvasSize=UDim2.fromOffset(0,421),ScrollingDirection=Enum.ScrollingDirection.Y,Visible=false})
V.extra=make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=body.Position,Size=body.Size,ScrollBarThickness=3,ScrollBarImageColor3=sky,
    CanvasSize=UDim2.fromOffset(0,0),ScrollingDirection=Enum.ScrollingDirection.Y,Visible=false})
local tabs={}
for i,page in ipairs({body,prefs,recovery,V.extra}) do
    local tab=button(controls,({"Routes","Motion","Respawn","Menu"})[i],(i-1)/4,44,.25,function()
        if i==4 then V.open("Menu") end
        for _,v in ipairs(tabs) do
            local on=v.page==page
            v.page.Visible=on
            animate(v.button,{BackgroundTransparency=on and 0 or .66,
                TextColor3=on and sky or subtle,BackgroundColor3=on and selectedBg or muted})
            if on then
                v.page.Position=UDim2.fromOffset(15,181)
                animate(v.page,{Position=UDim2.fromOffset(7,181)},.16)
                v.line.Size=dim(.1,0,0,2)
                animate(v.line,{Size=dim(.5,0,0,2)},.2)
            end
            v.line.Visible=on
        end
    end)
    local line=round(make("Frame",tab,{BackgroundColor3=sky,BorderSizePixel=0,
        Position=dim(.25,0,1,-3),Size=dim(.5,0,0,2),Visible=i==1}))
    tabs[i]={page=page,button=tab,line=line}
    tab.BackgroundTransparency=i==1 and 0 or .66
    tab.TextColor3=i==1 and sky or subtle
    tab.BackgroundColor3=i==1 and selectedBg or muted
end
local top = make("Frame",panel,{Position=dim(1,-132,0,5),Size=dim(0,126,0,40),BackgroundTransparency=1})
header.Size=dim(1,-179,0,27)
subtitle.Size=dim(1,-179,0,15)
local fold
fold = button(top,"–",0,0,.34,function()
    folded = not folded
    controls.Visible = not folded
    fold.Text = folded and "+" or "–"
    resize(nil,nil,true)
end)
-- One persistent hit target, even while folded, paused or waiting for spawn.
local play=button(top,"Start",.34,0,.66,function()
    if pending or current or paused or picking or recording then stop("Stopped")
    else start(selected) end
end)
play.Font=Enum.Font.GothamBold
play.AutoButtonColor=false
active(play,true)
activity.flash=round(make("Frame",play,{Size=UDim2.fromOffset(4,14),Position=UDim2.fromOffset(7,12),
    BackgroundColor3=ink,BorderSizePixel=0,BackgroundTransparency=1}))
play.Activated:Connect(function()
    activity.flash.BackgroundTransparency=.24
    animate(activity.flash,{BackgroundTransparency=1},.36)
end)
listen(gui:GetPropertyChangedSignal("AbsoluteSize"),function() resize() end)
resize()
header.InputBegan:Connect(function(i)
    if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
        drag={input=i,at=i.Position,x=panel.Position.X.Offset,y=panel.Position.Y.Offset}
    end
end)
listen(Input.InputChanged,function(i)
    if drag and (drag.input==i or (drag.input.UserInputType==Enum.UserInputType.MouseButton1
        and i.UserInputType==Enum.UserInputType.MouseMovement)) then
        local d = i.Position-drag.at
        resize(drag.x+d.X,drag.y+d.Y)
    end
end)
listen(Input.InputEnded,function(i) if drag and i==drag.input then drag=nil end end)

local function brake()
    direction = Vector3.zero
    local hum = rig()
    if hum then hum:Move(direction,false) end
end
local function cancelRun()
    if V.restoreCamera then V.restoreCamera() end
    if current then
        if current.block then current.block:Disconnect() end
        if current.tween then current.tween:Cancel() end
        current = nil
        brake()
    end
    pending = nil
end
stop = function(message)
    if (pending or current) and not rig() then spawnState.skip=true end
    cancelRun()
    paused,recording,picking = nil,nil,false
    say(message)
    refresh()
end
local function valid(run)
    return current==run and not disposed and player.Character==run.char and run.char.Parent and run.root.Parent==run.char
        and run.h.Parent==run.char and run.h.Health>0
end
local function waitFor(run,seconds)
    local untilTime = os.clock()+seconds
    repeat
        if not valid(run) then return false end
        Run.Heartbeat:Wait()
    until os.clock()>=untilTime
    return valid(run)
end
local up = Vector3.new(0,1,0)
local function seated(h)
    return h.Sit or h.SeatPart~=nil or h:GetState()==Enum.HumanoidStateType.Seated
end
local function intended(run)
    return run.seat and run.h.SeatPart==run.seat
end
function V.sitAt(run,seat)
    if seat and valid(run) and seat:IsDescendantOf(workspace) and not seated(run.h)
        and not seat.Occupant and (run.root.Position-seat.Position).Magnitude<5 then
        seat:Sit(run.h)
    end
end
local function launch(h)
    h.Jump=true
    h:ChangeState(Enum.HumanoidStateType.Jumping)
end
local function stand(run)
    if not valid(run) then return false end
    if not seated(run.h) or intended(run) then return true end
    if not autoStand then return false end
    brake()
    say("Standing up  ·  "..run.label)
    for _=1,3 do
        if not valid(run) then return false end
        run.h.Sit=false
        launch(run.h)
        if not waitFor(run,.18) then return false end
        if not seated(run.h) then return true end
    end
    return false
end
function V.onFloor(run)
    for _=1,34 do
        if not valid(run) or not stand(run) then return false end
        if grounded(run.h) or intended(run) then return true end
        if not waitFor(run,.06) then return false end
    end
    return false
end
function V.motion(h)
    local g=math.max(1,workspace.Gravity)
    local v=h.UseJumpPower and h.JumpPower or math.sqrt(2*g*math.max(h.JumpHeight,0))
    return v,g,math.min(14,v*v/(2*g))
end
function V.needsJump(a,b)
    if b.Y-a.Y>1.45 then return true end
    local d=b-a
    local n=math.min(26,math.ceil(flat(d).Magnitude/.65))
    for i=1,n-1 do
        local probe=a+d*(i/n)
        local floor=cast(probe+up*1.8,up*(-3.3))
        if not floor or floor.Normal.Y<.55 or floor.Position.Y>probe.Y+1.35 then return true end
    end
    return false
end
-- Only round corners or vary a stride when the entire strip has support.
function V.openFloor(a,b,width,headroom)
    local d=flat(b-a)
    local length=d.Magnitude
    if length<.15 or length>30 or math.abs(b.Y-a.Y)>.65 then return false end
    local side=Vector3.new(-d.Z,0,d.X).Unit
    local count=math.ceil(length/.8)
    for lane=-1,1 do
        local line=a+side*(width*lane)
        if cast(line+up*1.2,b-a) or cast(line+up*4.2,b-a) then return false end
        for i=0,count do
            local p=line+(b-a)*(i/count)
            local f=cast(p+up*.7,up*(-1.4))
            if not f or f.Normal.Y<.84 or (headroom and cast(p+up*.25,up*headroom)) then return false end
        end
    end
    return true
end

function V.variation(run,a,b)
    if not human or run.via or run.retrying or os.clock()<(run.nextVariation or 0) then return end
    local d=flat(b-a)
    local length=d.Magnitude
    if length<8 then return end
    local v,g,rise=V.motion(run.h)
    local hop=length>2*v/g*run.h.WalkSpeed+3 and v>0 and math.random(100)<=options.hop
    local drift=math.random(100)<=options.drift
    if not hop and not drift then return end
    if not V.openFloor(a,b,drift and math.max(2,1+V.settings.intensity*.009) or 1.2,hop and rise+5.5 or 5) then return end
    run.nextVariation=os.clock()+2.5
    return {start=a,axis=d.Unit,length=length,hop=hop,
        side=Vector3.new(-d.Z,0,d.X).Unit*(drift and (math.random(2)==1 and -.85 or .85)*V.settings.intensity/100 or 0)}
end

function V.safeFinish(root,pos)
    -- A valid touchdown may be several studs from the recording's center.
    -- Only walk the remainder if both points share a continuous floor.
    local a=feet(root)
    local d=pos-a
    if d.Magnitude>8 or math.abs(d.Y)>1.2 or cast(a+up*1.2,d) then return false end
    local n=math.max(1,math.ceil(d.Magnitude/.32))
    for i=1,n do
        local f=cast(a+d*(i/n)+up*.8,up*(-1.6))
        if not f or f.Normal.Y<.64 then return false end
    end
    return true
end

-- Store one measured outcome and a proven strategy per directed transition.
-- Quantized contact neighborhoods prevent a changed lip or avatar from
-- silently borrowing a calibration for a different jump.
-- Keep a short in-memory flight log even after cancellation or death.
-- Export is explicit and excludes player, friend and profile identifiers.
V.history={}
function V.log(event)
    if #V.history==16 then table.remove(V.history,1) end
    table.insert(V.history,event)
end
function V.trace()
    local r=current or {}
    local _,root=rig()
    return game:GetService("HttpService"):JSONEncode({
        schema=1,position=root and V.vec(root.Position),goal=V.vec(resolve(r.item or selected)),
        phase=r.phase,checkpoint=r.index,platforms=r.islandCount,estimatedReach=r.reach,
        gap=r.closestGap,decision=r.adjustment,failure=r.failure or r.parkourIssue or r.probeIssue,
        attempts=V.history,tween=tweenOn,parkour=parkour,
    })
end

function V.signature(run,a,b)
    local h=run.h
    local impulse,g=V.motion(h)
    local size=run.root.Size or Vector3.new(2,2,1)
    local function q(x,k) return math.floor(x/k+.5) end
    local function patch(p)
        local bits=0
        for _,d in ipairs({Vector3.new(1,0,0),Vector3.new(0,0,1)}) do
            for _,n in ipairs({-1.5,-.45,.45,1.5}) do
                local f=cast(p+d*n+up*.65,up*(-1.3))
                bits=bits*2+(f and f.Normal.Y>.6 and 1 or 0)
            end
        end
        return table.concat({q(p.X,1),q(p.Y,.5),q(p.Z,1),bits},",")
    end
    return table.concat({patch(a),patch(b),q(h.WalkSpeed,1),q(impulse,2),q(g,5),
        q(size.X,.4),q(size.Y,.4),q(h.HipHeight or 0,.4)},":")
end
function V.strategy(run,a,b)
    local key=V.signature(run,a,b)
    local e=V.learned[key]
    -- A finer retry grid may shift the nominal contacts slightly. Reuse
    -- a nearby sample only if probing its old neighborhood still matches.
    if not e then
        local candidate,best=nil,1.6
        for k,row in pairs(V.learned) do
            if row.origin and row.goal then
                local delta=(a-V.from(row.origin)).Magnitude+(b-V.from(row.goal)).Magnitude
                if delta<best then best,candidate=delta,k end
            end
        end
        if candidate then
            local row=V.learned[candidate]
            if V.signature(run,V.from(row.origin),V.from(row.goal))==candidate then e=row end
        end
    end
    local s={key=key,origin=V.vec(a),goal=V.vec(b),aim=0,advance=0,runway=0,side=0,reason="Measured plan"}
    if e then
        local prev=e.last
        if prev.result=="landed" and e.best then
            s.aim,s.advance,s.runway,s.side=e.best.aim,e.best.advance,e.best.runway,e.best.side
            s.reason="Proven approach"
        else
            local n=e.attempts%3
            local short=prev.error<0
            s.advance=short and (.1+n*.08) or -.18-n*.1
            s.aim=short and (.38+n*.25) or -.22-n*.1
            s.runway=short and (2.4+n*.6) or 1.6+n*.3
            -- Estimate the extra grounded distance needed to reach speed.
            if short and prev.forwardSpeed and prev.acceleration then
                local deficit=math.max(0,prev.speed^2-math.max(0,prev.forwardSpeed)^2)
                s.runway=math.min(4.8,s.runway+deficit/(2*prev.acceleration))
            end
            s.side=math.clamp(-prev.lateral*.6,-.48,.48)
            if n==2 then s.side=s.side+.12 end
            s.reason=short and "Longer run • later lift" or "Earlier lift • brake sooner"
        end
    end
    return s
end
function V.beginJump(run,target)
    local r,h=run.root,run.h
    local at=feet(r)
    local strategy=run.strategy or V.strategy(run,at,target)
    local v,g=V.motion(h)
    local vel=r.AssemblyLinearVelocity
    run.lastOutcome=nil
    local delta=flat(target-at)
    local axis=delta.Magnitude>.001 and delta.Unit or Vector3.new(1,0,0)
    run.flight={started=os.clock(),key=strategy.key,strategy=strategy,target=target,axis=axis,lift=r.Position.Y-at.Y,
        obs={takeoff=V.vec(at),target=V.vec(target),velocity=V.vec(vel),speed=h.WalkSpeed,
        impulse=v,gravity=g,dt=run.frameTime or 0,jumped=false,closest=(target-at).Magnitude,
        closestAt=V.vec(at),distance=delta.Magnitude,height=target.Y-at.Y,hip=h.HipHeight or 0,
        dimensions=V.vec(r.Size),powerMode=h.UseJumpPower,forwardSpeed=vel and vel:Dot(axis),
        acceleration=run.accel}}
    run.phase="Launch"
    run.strategy=nil
end
function V.sampleJump(run,at)
    local f=run.flight
    local o=f.obs
    local vel=run.root.AssemblyLinearVelocity
    if vel and vel.Y>0 then o.verticalSpeed=math.max(o.verticalSpeed or 0,vel.Y) end
    local d=(f.target-at).Magnitude
    if d<o.closest then o.closest,o.closestAt=d,V.vec(at) end
    local delta=at-V.from(o.takeoff)
    o.horizontal,o.vertical=flat(delta).Magnitude,delta.Y
    o.error=(at-f.target):Dot(f.axis)
    o.lateral=(at-f.target):Dot(Vector3.new(-f.axis.Z,0,f.axis.X))
    if f.previous and f.previous.Y>=f.target.Y and at.Y<f.target.Y and o.rose and not o.crossing then
        local t=(f.previous.Y-f.target.Y)/(f.previous.Y-at.Y)
        local p=f.previous+(at-f.previous)*t
        o.crossing=V.vec(p)
        o.planeError=(p-f.target):Dot(f.axis)
    end
    f.previous=at
    if delta.Y>.3 or (run.root.AssemblyLinearVelocity and run.root.AssemblyLinearVelocity.Y>4) then o.rose=true end
end
function V.endJump(run,result,landing)
    local f=run.flight
    if not f then return end
    local o=f.obs
    V.sampleJump(run,landing or run.root.Position-up*f.lift)
    run.flight=nil
    o.landing=V.vec(landing)
    o.airtime=os.clock()-f.started
    o.result=result
    o.died=result=="death"
    o.fell=result=="fell" or (o.died and o.vertical< -2)
    o.other=result=="other surface"
    if not landing and o.planeError then o.error=o.planeError end
    o.bias=o.error<-.4 and "short" or o.error>.4 and "long" or "aligned"
    run.lastOutcome=o
    V.log({jump=o,approach=f.strategy.reason})
    local e=V.learned[f.key] or {attempts=0,successes=0}
    V.clock=V.clock+1
    e.origin,e.goal=f.strategy.origin,f.strategy.goal
    e.attempts,e.touch,e.last=e.attempts+1,V.clock,o
    if result=="landed" then
        e.successes=e.successes+1
        e.best={takeoff=o.takeoff,landing=o.landing,velocity=o.velocity,aim=f.strategy.aim,advance=f.strategy.advance,runway=f.strategy.runway,side=f.strategy.side}
    end
    V.learned[f.key]=e
    V.lastKey=f.key
    local count,oldest=0,nil
    for k,entry in pairs(V.learned) do
        count=count+1
        if not oldest or entry.touch<V.learned[oldest].touch then oldest=k end
    end
    if count>64 then V.learned[oldest]=nil end
    V.dirty=V.dirty or os.clock()
end
-- Aim changes must stay on the original contact surface. The physics
-- envelope still applies after adapting a failed approach.
function V.adjust(run,a,b,recorded)
    local s=V.strategy(run,a,b)
    local span=flat(b-a)
    run.strategy=s
    if span.Magnitude<.35 then return a,b end
    local d=span.Unit
    local side=Vector3.new(-d.Z,0,d.X)
    local function supported(p,change)
        if change.Magnitude<.001 then return p end
        local hit=cast(p+change+up*.42,up*(-.84))
        if hit and hit.Normal.Y>.72 and not cast(hit.Position+up*.1,up*4.7)
            and not V.needsJump(p,hit.Position) then return hit.Position end
        return p
    end
    local lip=supported(a,d*s.advance)
    local land=supported(b,d*s.aim+side*s.side)
    local v,g=V.motion(run.h)
    local reach=run.h.WalkSpeed*(v+math.sqrt(math.max(0,v*v-2*g*(b.Y-a.Y))))/g
    if flat(land-lip).Magnitude>math.max(reach,span.Magnitude) then land=b end
    if flat(b-lip).Magnitude>math.max(reach,span.Magnitude) then lip=a end
    if not recorded and span.Magnitude>reach*.72 then
        -- A coarse pair can point at the BACK of a pad. Use the spare
        -- runway instead of jumping early while facing across the gap.
        for _=1,5 do
            if not V.openFloor(lip,lip+d*1.1,.28,4.6) then break end
            lip=lip+d*.55
        end
    end
    local back
    -- Only apply a learned adjustment that still has headroom along
    -- the changed trajectory. Revert to the planner on an obstruction.
    if (lip-a).Magnitude>.01 or (land-b).Magnitude>.01 then
        local t=(v+math.sqrt(math.max(0,v*v-2*g*(land.Y-lip.Y))))/g
        local prev=lip
        for i=1,8 do
            local f=i/8
            local pt=lip+(land-lip)*f+up*(.5*g*t*t*f*(1-f))
            if cast(prev+up*.65,pt-prev) or cast(prev+up*4.4,pt-prev) then
                lip,land=a,b
                s.reason="Original arc • obstacle"
                break
            end
            prev=pt
        end
    end
    if s.runway>0 then
        local q=supported(lip,d*(-s.runway))
        if (q-lip).Magnitude>1 and V.openFloor(q,lip,.32,4.6) then back=q end
    end
    run.adjustment=s.reason
    run.contact={lip,land}
    return lip,land,back
end

function V.launchTolerance(run)
    return math.clamp(run.h.WalkSpeed*(run.frameTime or 1/45)*.55,.16,.44)
end
function V.steer(run,pos,jump,check,precise,climb,style,takeoff,turn,runup)
    if not valid(run) then return false,"Cancelled" end
    if not jump and not run.plan then run.phase=climb and "Climbing" or "Walking" end
    local root,h=run.root,run.h
    local startTime,progress,best=os.clock(),os.clock(),math.huge
    local airborne,attempts,issued=false,0,0
    if jump and not V.onFloor(run) then return false,"Need solid ground" end
    while valid(run) do
        if intended(run) then return true end
        if seated(h) then
            if run.flight then V.endJump(run,"interrupted") end
            if not stand(run) then return false,"Seated" end
            return false,"Replanning after seat"
        end
        if (run.followChanged and run.followChanged()) or (check and check()) then
            if run.flight then V.endJump(run,"interrupted") end
            return false,"Path changed"
        end
        local now=os.clock()
        local delta=flat(pos-root.Position)
        local distance=delta.Magnitude
        local floor=grounded(h)
        if floor and not jump and root.AssemblyLinearVelocity then
            local speed=flat(root.AssemblyLinearVelocity).Magnitude
            if run.measuredAt and now>run.measuredAt and now-run.measuredAt<.12 and direction.Magnitude>.75 then
                local observed=(speed-run.measuredSpeed)/(now-run.measuredAt)
                if observed>=20 and observed<=350 then
                    run.accel=run.accel and run.accel*.7+observed*.3 or observed
                end
            end
            run.measuredAt,run.measuredSpeed=now,speed
        end
        if run.flight then
            local f=run.flight
            if not floor then
                airborne=true
                f.obs.jumped=true
                V.sampleJump(run,root.Position-up*f.lift)
                run.phase="Airborne"
                if root.Position.Y-f.lift<math.min(pos.Y,f.obs.takeoff[2])-5 then
                    V.endJump(run,"fell")
                    return false,"Fell below landing"
                end
            elseif airborne then
                local at=feet(root)
                local reached=V.safeFinish(root,pos)
                V.endJump(run,reached and "landed" or "other surface",at)
                run.phase="Touchdown"
                if not reached and precise then return false,"Missed landing" end
            end
        end
        -- Launch on the nearest frame instead of reversing after crossing the lip.
        local tolerance=takeoff and V.launchTolerance(run)
            or precise and .42 or 1.3
        if runup then tolerance=math.min(.18,tolerance) end
        local height=pos.Y-root.Position.Y
        if style and human and not jump then
            local moved=flat(root.Position-style.start)
            local along=moved:Dot(style.axis)
            if not style.driftSeen and style.side.Magnitude>0 and moved:Dot(style.side.Unit)>.25 then
                style.driftSeen=true
                activity.count("drift")
            end
            if style.hopIssued and not floor and now-style.hopIssued<.45 then
                style.hopIssued=nil
                activity.count("hop")
            end
            local f=math.clamp((along+2)/style.length,0,1)
            local arc=math.sin(f*math.pi)^2
            if distance>2 and options.drift>0 then
                local goal=style.start+style.axis*(f*style.length)+style.side*arc
                delta=flat(goal-root.Position)
            end
            if style.hop and options.hop>0 and along>=1 and floor and direction:Dot(style.axis)>.6
                and (not root.AssemblyLinearVelocity or root.AssemblyLinearVelocity:Dot(style.axis)>h.WalkSpeed*.45) then
                style.hop=false
                local v,g=V.motion(h)
                if distance>2*v/g*h.WalkSpeed+1.4 then style.hopIssued=now h:Move(direction,false) launch(h) end
            end
        end
        if climb and height>-.8 then
            local ascent=delta+up*math.max(1,height+2.5)
            direction=ascent.Unit
            distance=ascent.Magnitude
        else
            -- Brake over the last fraction of a stud to avoid oscillation at low FPS.
            local limit=math.max(.5,h.WalkSpeed*(run.frameTime or 1/45))
            local throttle=math.min(1,distance/limit)
            if runup and distance>tolerance and distance<limit*1.5 then
                -- Reserve a fraction of a stud for the final grounded frame.
                throttle=math.clamp((distance-.07)/math.max(.04,h.WalkSpeed*(run.frameTime or 1/60)),0,1)
            end
            if turn then
                -- Bleed sideways momentum before turning on a small platform.
                throttle=math.min(throttle,math.sqrt(2*105*distance)/math.max(1,h.WalkSpeed))
            end
            if jump and airborne and not floor then
                -- Taper steering before touchdown so momentum does not carry us over a thin pad.
                local cap=math.sqrt(2*90*math.max(0,distance-.05))
                throttle=math.min(throttle,cap/math.max(1,h.WalkSpeed))
            end
            direction=distance>.12 and delta.Unit*throttle or Vector3.zero
        end
        if jump and attempts>0 and not floor then airborne=true end
        if floor and distance<=tolerance and (not jump or airborne)
            and math.abs(feet(root).Y-pos.Y)<(precise and 1.5 or 2.25) then return true end
        if climb and h:GetState()==Enum.HumanoidStateType.Climbing and height<-.8 and distance<2 then return true end
        if jump and not airborne then
            if floor and (attempts==0 or now-issued>.3) then
                if run.flight then V.endJump(run,"rejected",feet(root)) end
                if attempts>=3 then return false,"Jump unavailable" end
                attempts,issued=attempts+1,now
                h:Move(direction,false)
                V.beginJump(run,pos)
                launch(h)
                say("Jump  ·  "..run.label)
            end
        elseif jump and airborne and floor and precise and (distance>2 or math.abs(feet(root).Y-pos.Y)>1.75) then
            if not V.safeFinish(root,pos) then return false,"Missed landing" end
            jump=false
            progress=now
        end
        if distance<best-.15 then best,progress=distance,now end
        if not jump and not climb and parkour and floor and now-progress>.5 and distance>.9 then
            jump=true
        end
        if now-progress>2.25 or now-startTime>14 then
            if run.flight then V.endJump(run,airborne and "interrupted" or "rejected") end
            return false,"No progress"
        end
        Run.Heartbeat:Wait()
    end
    return false,"Cancelled"
end

-- Map the walkable islands in a corridor, then spend search effort on the
-- gaps between them. A large flat start should count as one island.
function V.islandRoute(run,origin,goal,edge,reach)
    local span=flat(goal-origin)
    local length=span.Magnitude
    if length<4 or length>155 or math.abs(goal.Y-origin.Y)>30 then return end
    local forward=span.Unit
    local side=Vector3.new(-forward.Z,0,forward.X)
    local fine=run.retrying and length<=105
    local cols=math.ceil(length/(fine and (length<50 and .78 or 1.08) or 1.5))
    local pitch=length/cols
    local width=math.ceil(math.clamp(length*.48,16,fine and 30 or 25)/pitch)
    local stride=2*width+3
    local top=math.max(origin.Y,goal.Y)+10
    local depth=top-math.min(origin.Y,goal.Y)+10
    local cells,grid,groups={},{},{}
    local budget=0
    local function alive(cost)
        budget=budget+cost
        if budget>=226 then
            budget=0
            Run.Heartbeat:Wait()
        end
        return valid(run) and parkour
    end
    local function support(p)
        local hit=cast(p+up*.85,up*(-1.7))
        return hit and hit.Normal.Y>.67 and hit.Position
    end
    say("Scanning for platforms")
    for i=-2,cols+2 do
        for j=-width,width do
            if not alive(1) then return end
            local q=origin+forward*(pitch*i)+side*(pitch*j)
            local hit=cast(Vector3.new(q.X,top,q.Z),up*(-depth))
            if j==0 and (i==0 or i==cols) then
                local at=i==0 and origin or goal
                hit=cast(at+up*.8,up*(-1.6)) or hit
            end
            if hit and hit.Normal.Y>.67 then
                local id=i*stride+j
                local node={p=hit.Position,id=id}
                grid[id]=node
                table.insert(cells,node)
            end
        end
    end
    local first,finish=grid[0],grid[cols*stride]
    if not first or (first.p-origin).Magnitude>1 then return end
    -- A saved destination can be outside the streaming radius. Give it
    -- no incoming edges until observed, but still search the local map.
    if not finish or (finish.p-goal).Magnitude>1 then finish={group={}} end
    local dirs={1,-1,stride,-stride}
    local rim={}
    for _,seed in ipairs(cells) do
        if not seed.group then
            local group={}
            table.insert(groups,group)
            local queue={seed}
            seed.group=group
            local head=1
            while head<=#queue do
                local cell=queue[head]
                head=head+1
                for _,offset in ipairs(dirs) do
                    local neighbor=grid[cell.id+offset]
                    if not neighbor or math.abs(neighbor.p.Y-cell.p.Y)>1.1 then
                        if not cell.boundary then
                            cell.boundary=true
                            table.insert(rim,cell)
                        end
                    elseif not neighbor.group then
                        neighbor.group=group
                        table.insert(queue,neighbor)
                    end
                end
            end
        end
    end
    if #groups>180 or #rim>1800 then return end
    run.islandCount=#groups
    -- Sample back toward the edge, leaving room on the actual floor for feet.
    local function inward(p,dir,margin)
        local last=0
        for n=1,12 do
            if not support(p+dir*(n*.22)) then break end
            last=n*.22
        end
        return support(p+dir*(last-margin)) or p
    end
    local function walkable(a,b)
        if math.abs(a.Y-b.Y)>1.2 or cast(a+up*1.6,b-a) or cast(a+up*4.3,b-a) then return false end
        local n=math.ceil((b-a).Magnitude/.5)
        for k=1,n-1 do
            if not support(a+(b-a)*(k/n)) then return false end
        end
        return true
    end
    local function room(p,dir)
        local cross=Vector3.new(-dir.Z,0,dir.X)*(fine and .38 or .52)
        return support(p+cross) and support(p-cross) and not cast(p+up*.1,up*4.6)
    end
    -- When a sign or a cutout blocks the straight run, find a walk on the
    -- sampled component, then remove every bend with clear ground between it.
    local function approach(plan,group,a,b,launchPoint)
        if (a-b).Magnitude<=.15 then return true end
        if not walkable(a,b) then
            local function closest(p)
                local best,dist=nil,math.huge
                for _,node in ipairs(cells) do
                    if node.group==group then
                        local d=(node.p-p).Magnitude
                        if d<dist and d<3 and walkable(p,node.p) then best,dist=node,d end
                    end
                end
                return best
            end
            local head,tail=closest(a),closest(b)
            if not head or not tail then return false end
            local prev,queue={[head]=head},{head}
            local n=1
            while not prev[tail] and n<=#queue do
                if not alive(12) then return false end
                local at=queue[n]
                n=n+1
                for _,offset in ipairs(dirs) do
                    local q=grid[at.id+offset]
                    if q and q.group==group and not prev[q] and walkable(at.p,q.p) then
                        prev[q]=at
                        table.insert(queue,q)
                    end
                end
            end
            if not prev[tail] then return false end
            local path={b}
            while true do
                table.insert(path,tail.p)
                if tail==head then break end
                tail=prev[tail]
            end
            local i=#path
            while i>0 do
                local nextIndex=i
                for k=i-1,1,-1 do
                    if not alive(6) then return false end
                    if not walkable(a,path[k]) then break end
                    nextIndex=k
                end
                if nextIndex>1 then table.insert(plan,{p=path[nextIndex]}) end
                a=path[nextIndex]
                i=nextIndex-1
            end
        end
        table.insert(plan,{p=b,takeoff=launchPoint})
        return true
    end
    if first.group==finish.group then
        local plan={}
        if approach(plan,first.group,origin,goal,false) and #plan>0 then
            plan.bridge=true
            return plan
        end
        return
    end
    -- Coarse grid pairs miss diagonal corners. Refine along the world axes
    -- and the gap direction, retaining ground on all sides of each contact.
    local function refine(p,target,margin,precise)
        local x,z=Vector3.new(1,0,0),Vector3.new(0,0,1)
        local function inside(q)
            local v=support(q)
            if v and support(v+x*margin) and support(v-x*margin)
                and support(v+z*margin) and support(v-z*margin) then return v end
        end
        local axis=flat(target-p).Unit
        local at=inside(p) or inside(p-axis*(margin+.12))
        if not at then return end
        for _,step in ipairs(precise and {1,.5,.25,.125,.0625,.03125,.015625} or {1,.5,.25,.125,.0625}) do
            for _,dir in ipairs({x,z,axis}) do
                local d=flat(target-at):Dot(dir)
                if math.abs(d)>step*.5 then
                    at=inside(at+dir*(d>0 and step or -step)) or at
                end
            end
        end
        return at
    end
    local start=first.group
    start.cost=0
    start.at=origin
    local limit=reach+3.8
    local frontier
    for _=1,math.min(#groups+1,31) do
        local src
        for _,g in ipairs(groups) do
            if g.cost and not g.done and (not src or g.cost<src.cost) then src=g end
        end
        -- Keep a verified prefix if the far end of the crossing is still
        -- unresolved. Only use it after the other full-route searches fail.
        local partial=not src
        if partial then
            if not frontier or run.item.steps then return end
            src=frontier
        end
        if partial or src==finish.group then
            local chain={}
            while src.prev do table.insert(chain,1,src) src=src.prev end
            local plan={}
            for _,g in ipairs(chain) do
                local p=g.prev.at
                local dir=flat(g.at-g.lip).Unit
                if g.running then
                    local back=support(g.lip-dir*2.6)
                    if not back or not approach(plan,g.prev,p,back,false) then return end
                    p=back
                elseif flat(g.at-g.lip).Magnitude>reach*.76 then
                    -- Turn before the edge so that forward speed carries across.
                    for _,d in ipairs({2.6,2,1.4}) do
                        local back=support(g.lip-dir*d)
                        if back and room(back,dir) and walkable(back,g.lip)
                            and ((g.lip-p).Magnitude<1.5 or flat(g.lip-p).Unit:Dot(dir)<.94) then
                            if not approach(plan,g.prev,p,back,false) then return end
                            p=back
                            break
                        end
                    end
                end
                if not approach(plan,g.prev,p,g.lip,true) then return end
                if g.running then plan[#plan].runup=true end
                table.insert(plan,{p=g.at,jump=true})
            end
            if partial then
                run.prefix=plan
                return
            end
            if not approach(plan,finish.group,finish.group.at,goal,false) then return end
            return plan
        end
        src.done=true
        local pairsByGroup={}
        for _,a in ipairs(rim) do
            if a.group==src then
                if not alive(#rim/36) then return end
                for _,b in ipairs(rim) do
                    local dest=b.group
                    if not dest.done and math.abs(a.p.X-b.p.X)<limit and math.abs(a.p.Z-b.p.Z)<limit then
                        local d=(b.p-a.p).Magnitude
                        if d<=limit then
                            local pool=pairsByGroup[dest] or {}
                            pairsByGroup[dest]=pool
                            local score=d+.12*(src.at-a.p).Magnitude+.05*(b.p-goal).Magnitude
                            table.insert(pool,{a=a.p,b=b.p,score=score})
                        end
                    end
                end
            end
        end
        for dest,pool in pairs(pairsByGroup) do
            table.sort(pool,function(a,b) return a.score<b.score end)
            local accepted=0
            local function consider(lip,land,narrow,running)
                if not lip or not land then return end
                local gap=flat(land-lip).Magnitude
                local cost=src.cost+(lip-src.at).Magnitude+gap*1.5+4
                if gap<=1 or (dest.cost and cost>=dest.cost) then return end
                local dir=flat(land-lip).Unit
                if narrow then
                    if cast(lip+up*.1,up*4.6) or cast(land+up*.1,up*4.6) then return end
                elseif not room(lip,dir) or not room(land,dir) then return end
                if edge(lip,land,running)=="jump" then
                    if running then
                        -- Reach is measured to supported contact. Aim farther onto
                        -- the pad so steering does not brake over empty space.
                        local back=support(lip-dir*2.6)
                        local inside=support(land+dir*1.45)
                        if not back or not inside or not walkable(back,lip)
                            or not walkable(land,inside) or cast(inside+up*.1,up*4.6) then return end
                        land=inside
                    end
                    dest.running=running
                    dest.prev,dest.at,dest.lip,dest.cost=src,land,lip,cost
                    accepted=accepted+1
                end
            end
            for i=1,math.min(fine and 28 or 14,#pool) do
                if not alive(52) then return end
                local pair=pool[i]
                local delta=flat(pair.b-pair.a)
                if delta.Magnitude>.5 then
                    local dir=delta.Unit
                    consider(inward(pair.a,dir,pair.b.Y-pair.a.Y>1.3 and 1.15 or (fine and .32 or .55)),
                        inward(pair.b,dir*(-1),fine and .59 or .96))
                    if accepted>=2 then break end
                end
            end
            if accepted==0 and not dest.cost then
                for i=1,math.min(5,#pool) do
                    if not alive(142) then return end
                    local a,b=pool[i].a,pool[i].b
                    if flat(b-a).Magnitude>1 then
                        local lip=refine(a,b,b.Y-a.Y>1.3 and .85 or .26)
                        local land=lip and refine(b,lip,.34)
                        consider(lip,land,true)
                        if accepted>0 then break end
                    end
                end
            end
            -- Only use a running corner jump if ordinary insets leave no link.
            if not dest.cost then
                for i=1,math.min(4,#pool) do
                    if not alive(180) then return end
                    local a,b=pool[i].a,pool[i].b
                    if flat(b-a).Magnitude>1 and math.abs(a.Y-b.Y)<1.25 then
                        local lip=refine(a,b,.12,true)
                        local land=lip and refine(b,lip,.12,true)
                        if land then
                            local gap=flat(land-lip).Magnitude
                            if flat(land-goal).Magnitude<flat(lip-goal).Magnitude then
                                if not src.gap or gap<src.gap then src.gap=gap end
                            end
                            consider(lip,land,true,true)
                            if accepted>0 then break end
                        end
                    end
                end
            end
        end
        if src==start then run.closestGap=src.gap end
        if src.prev and math.abs(src.at.Y-goal.Y)<20
            and flat(src.at-goal).Magnitude+1<length
            and (not frontier or flat(src.at-goal).Magnitude<flat(frontier.at-goal).Magnitude) then
            frontier=src
        end
    end
end

-- Bounded best-first search. Sample standing surfaces around each launch point,
-- then reject gaps outside the current avatar's ballistic range or headroom.
function V.parkourPath(run,origin,goal)
    local h=run.h
    local v,g,rise=V.motion(h)
    local speed=h.WalkSpeed
    run.reach=2*v/g*speed
    run.phase="Survey"
    local bodyHeight=math.clamp(run.root.Position.Y-origin.Y+(run.root.Size and run.root.Size.Y*.7 or 1.4),3.2,7)
    if speed<=0 or v<1 then return end
    local reach=math.clamp(2*v/g*speed*.92,2,15)
    local function edge(a,b,running,knownGap)
        local dy=b.Y-a.Y
        local d=flat(b-a).Magnitude
        if dy>rise or dy< -12 or d<.5 then return end
        local t=(v+math.sqrt(math.max(0,v*v-2*g*dy)))/g
        if d>speed*t*(running and .994 or .95) then return end
        local leap=knownGap or V.needsJump(a,b)
        local function clear(p,q)
            return not cast(p+up*.65,q-p) and not cast(p+up*bodyHeight,q-p)
        end
        if not leap and clear(a,b) then return "walk" end
        local prev=a
        for j=1,6 do
            local f=j/6
            local pt=a+(b-a)*f+up*(.5*g*t*t*f*(1-f))
            if not clear(prev,pt) then return end
            prev=pt
        end
        return "jump"
    end
    -- Measure lips instead of assuming a platform lies on a fixed radial sample.
    -- Keep a running approach, aim inside the landing, and leave space to jump again.
    local function straight()
        local length=flat(goal-origin).Magnitude
        if length<2 or length>112 then return end
        local segments={{first=origin,last=origin}}
        local activeStrip=segments[1]
        local n=math.ceil(length/.32)
        local y=origin.Y
        local broken=false
        for i=1,n do
            local p=origin+(goal-origin)*(i/n)
            local hit=cast(Vector3.new(p.X,y+rise+.35,p.Z),up*(-rise-2.15))
            local ground=hit and hit.Normal.Y>=.68 and hit.Position
            if not ground or (ground.Y<y-1.25) then
                activeStrip=nil
                broken=true
            else
                if not activeStrip or ground.Y-y>1.25 then
                    activeStrip={first=ground,last=ground}
                    table.insert(segments,activeStrip)
                    broken=true
                end
                activeStrip.last=ground
                y=ground.Y
            end
        end
        if not broken or not activeStrip or (activeStrip.last-goal).Magnitude>.65 then return end
        local route={}
        local dir=flat(goal-origin).Unit
        local at=origin
        local function walk(p,launchPoint)
            if (at-p).Magnitude>.22 then
                if cast(at+up*1.3,p-at) or cast(at+up*4.4,p-at) then return false end
                table.insert(route,{p=p,takeoff=launchPoint})
                at=p
            end
            return true
        end
        for i=2,#segments do
            local prev,s=segments[i-1],segments[i]
            local width=flat(s.last-s.first).Magnitude
            if width<.28 and i<#segments then return end
            local runway=flat(prev.last-at).Magnitude
            local inset=s.first.Y-prev.last.Y>1.25 and 1.3 or .48
            local lip=prev.last-dir*math.min(inset,runway)
            local land=s.first+dir*math.min(.86,width*.5)
            if (lip-at):Dot(dir)>.1 and not walk(lip,true) then return end
            if edge(at,land)~="jump" then return end
            table.insert(route,{p=land,jump=true})
            at=land
        end
        if not walk(goal) then return end
        return route
    end
    local sequence=straight()

    local platforms=V.islandRoute(run,origin,goal,edge,reach)
    if not valid(run) or not parkour then return end
    if platforms and platforms.bridge then return platforms end
    if sequence then return sequence end
    if platforms then return platforms end

    -- A whole-route search can reject a good first jump because a later
    -- platform is missing. Probe from foot level rather than from overhead.
    -- Each ray measures a continuous runway, empty interval and landing.
    local function nextLanding()
        local delta=flat(goal-origin)
        local length=delta.Magnitude
        if run.item.steps or length<4 or length>155 or math.abs(goal.Y-origin.Y)>30 then return end
        local forward=delta.Unit
        local side=Vector3.new(-forward.Z,0,forward.X)
        local chosen,score,nearest,reason
        local function floor(p)
            local hit=cast(p+up*2.25,up*(-4.5))
            if hit and hit.Normal.Y>.72 then return hit.Position end
        end
        local function safe(a,b)
            if math.abs(a.Y-b.Y)>.75 or cast(a+up*1.4,b-a) or cast(a+up*4.2,b-a) then return false end
            local n=math.ceil((a-b).Magnitude/.38)
            for i=1,n-1 do
                local p=a+(b-a)*(i/n)
                local q=floor(p)
                if not q or math.abs(q.Y-p.Y)>.75 then return false end
            end
            return true
        end
        local function boundary(inside,outside)
            for _=1,6 do
                local middle=(inside+outside)*.5
                local hit=floor(middle)
                if hit and math.abs(hit.Y-inside.Y)<.65 then inside=hit else outside=middle end
            end
            return inside
        end
        local function consider(dir,last,empty,prev,first)
            local a=boundary(last,empty)
            local b=boundary(first,prev)
            local gap=flat(b-a).Magnitude
            local dy=b.Y-a.Y
            local disc=v*v-2*g*dy
            local range=disc>=0 and speed*(v+math.sqrt(disc))/g or 0
            local function reject(why)
                if not nearest or gap<nearest then
                    nearest=gap
                    reason=why
                end
            end
            if gap<.18 or flat(b-goal).Magnitude>length-1 then return end
            if gap+.2>range*.994 then
                reject(string.format("Gap %.2f > usable %.2f",gap,math.max(0,range*.994-.2)))
                return
            end
            local running=gap+1.25>range*.91
            local lip=floor(a-dir*(running and .1 or .48))
            local touch=floor(b+dir*(running and .1 or .55))
            local land=floor(b+dir*1.55)
            local cross=Vector3.new(-dir.Z,0,dir.X)*.5
            if not lip or not touch or not land or not floor(land+cross) or not floor(land-cross)
                or not safe(touch,land) or cast(land+up*.12,up*4.55) then
                reject("Landing too narrow") return
            end
            if edge(lip,touch,true,true)~="jump" then reject("Jump arc blocked") return end
            local plan={}
            local at=origin
            if running then
                local back=floor(lip-dir*2.6)
                if not back or not safe(origin,back) or not safe(back,lip) then
                    reject("Run-up blocked") return
                end
                if (origin-back).Magnitude>.2 then table.insert(plan,{p=back}) end
                at=back
            end
            if not safe(at,lip) then reject("Launch blocked") return end
            if (at-lip).Magnitude>.12 then table.insert(plan,{p=lip,takeoff=true,runup=running}) end
            table.insert(plan,{p=land,jump=true})
            local cost=flat(land-goal).Magnitude+gap*.6+(running and 2 or 0)
            if not score or cost<score then
                chosen,score=plan,cost
                plan.gap=gap
            end
        end
        say("Measuring the next jump")
        for i=0,40 do
            if i%3==0 then Run.Heartbeat:Wait() end
            if not valid(run) or not parkour then return end
            local angle=math.rad(math.ceil(i/2)*4)*(i%2==0 and 1 or -1)
            local dir=forward*math.cos(angle)+side*math.sin(angle)
            local last,empty,prev=origin,nil,nil
            for k=1,math.min(80,math.ceil((length+3)/.45)) do
                local p=origin+dir*(k*.45)
                local hit=floor(p)
                if hit and empty then
                    consider(dir,last,empty,prev,hit)
                    break
                elseif hit then
                    if math.abs(hit.Y-last.Y)>.75 then break end
                    last=hit
                else
                    empty=empty or p
                    prev=p
                    if (prev-empty).Magnitude>reach+3 then break end
                end
            end
        end
        run.probeIssue=reason or "No forward landing in scan"
        return chosen
    end
    local hop=nextLanding()
    if not valid(run) or not parkour then return end
    if hop or run.prefix then return hop or run.prefix end
    local function key(p)
        return math.floor(p.X/1.1+.5).."/"..math.floor(p.Y+.5).."/"..math.floor(p.Z/1.1+.5)
    end
    local distances={reach,reach*.86,reach*.69,reach*.5,reach*.29}
    local queue={{p=origin,score=0,cost=0}}
    local seen={[key(origin)]=true}
    for iteration=1,48 do
        if #queue==0 or not valid(run) or not parkour then return end
        if iteration%2==0 then
            Run.Heartbeat:Wait()
            if not valid(run) then return end
        end
        local best=1
        for i=2,#queue do if queue[i].score<queue[best].score then best=i end end
        local node=table.remove(queue,best)
        local a=node.p
        local last=edge(a,goal)
        if last or (goal-a).Magnitude<.85 then
            local steps={}
            if last then table.insert(steps,{p=goal,jump=last=="jump"}) end
            while node.prev do table.insert(steps,1,node) node=node.prev end
            return steps
        end
        local towards=flat(goal-a)
        local forward=towards.Magnitude>.1 and towards.Unit or Vector3.new(1,0,0)
        local side=Vector3.new(-forward.Z,0,forward.X)
        for k=0,11 do
            local angle=k*math.pi/6
            local dir=forward*math.cos(angle)+side*math.sin(angle)
            for _,distance in ipairs(distances) do
                local hit=cast(a+dir*distance+up*(rise+.5),up*(-rise-10))
                if hit and hit.Normal.Y>=.68 then
                    local p=hit.Position
                    local id=key(p)
                    if not seen[id] and not cast(p+up*.1,up*4.8) then
                        local how=edge(a,p)
                        if how then
                            seen[id]=true
                            local cost=node.cost+(p-a).Magnitude+(how=="jump" and .65 or 0)
                            table.insert(queue,{p=p,prev=node,jump=how=="jump",cost=cost,
                                score=cost+1.32*(p-goal).Magnitude})
                        end
                    end
                end
            end
        end
    end
end
function V.traverse(run,target,goal)
    say("Finding platforms  ·  "..run.label)
    run.probeIssue=nil
    run.islandCount=nil
    run.closestGap=nil
    run.parkourIssue=nil
    run.prefix=nil
    run.strategy,run.plan,run.contact=nil,nil,nil
    local steps=V.parkourPath(run,feet(run.root),goal) or run.prefix
    run.prefix=nil
    if not steps or not valid(run) then
        local distance=flat(goal-feet(run.root)).Magnitude
        if distance>155 then
            run.parkourIssue="Approach blocked · "..math.ceil(distance).." studs left"
        elseif run.probeIssue then
            run.parkourIssue=run.probeIssue
        elseif run.islandCount then
            local v,g=V.motion(run.h)
            if run.closestGap then
                run.parkourIssue=string.format("Gap %.1f · reach ~%.1f",run.closestGap,2*v/g*run.h.WalkSpeed)
            else
                run.parkourIssue=string.format("%d surfaces · jump ~%.1f studs",run.islandCount,2*v/g*run.h.WalkSpeed)
            end
        elseif not run.item.steps and valid(run) then
            run.parkourIssue=string.format("No route · %.0f studs · height %+.0f",distance,goal.Y-feet(run.root).Y)
        end
        return false
    end
    local function changed()
        local now=resolve(target)
        return not now or (now-goal).Magnitude>2 or not parkour
    end
    run.plan=steps
    run.phase=steps.bridge and "Cross bridge" or "Traverse"
    for i,step in ipairs(steps) do
        if not valid(run) or changed() then return false end
        run.planIndex=i
        local nextStep=steps[i+1]
        if step.takeoff and nextStep and nextStep.jump then
            local lip,land,back=V.adjust(run,step.p,nextStep.p)
            step.p,nextStep.p=lip,land
            if back and V.safeFinish(run.root,back) then
                if not V.steer(run,back,false,changed,true,false,nil,false,true) then return false end
                step.runup=true
            end
        elseif step.jump and not run.strategy then
            local _,land=V.adjust(run,feet(run.root),step.p)
            step.p=land
        end
        if steps.gap then
            run.closestGap=steps.gap
            run.label=string.format("Gap %.2f studs",steps.gap)
        end
        say((step.jump and "Jump" or step.takeoff and "Approach" or "Walk").."  ·  "..i.."/"..#steps)
        local ok,why=V.steer(run,step.p,step.jump,changed,true,false,nil,step.takeoff,
            not step.jump and steps[i+1] and steps[i+1].takeoff,step.runup)
        if not ok then
            run.parkourIssue=(why or "Blocked").." at "..i.."/"..#steps
            return false
        end
        if i==#steps or step.jump then brake() end
        if step.jump and not run.item.steps and i<#steps and not V.safeFinish(run.root,step.p) then return false end
    end
    return not changed() and (feet(run.root)-goal).Magnitude<1.8
end

-- Last resort for an open route, with a swept clearance check on each leg.
function V.glide(run,target,goal)
    run.phase="Tween"
    local root=run.root
    local floor=cast(goal+up*1.2,up*(-2.6))
    if not floor or floor.Normal.Y<.6 then return false,"No safe landing" end
    goal=floor.Position
    local lift=math.clamp(root.Position.Y-feet(root).Y,1,7)
    local finish=goal+up*(lift+.12)
    local startPos=root.Position
    local params=RaycastParams.new()
    params.FilterDescendantsInstances={run.char}
    params.RespectCanCollide=true
    local function clear(a,b)
        if (b-a).Magnitude<.05 then return true end
        if (b-a).Magnitude>900 then return false end
        local center=a+up*(2.65-lift)
        return not workspace:Blockcast(CFrame.new(center),Vector3.new(2,4.8,2),b-a,params)
    end
    local route
    if clear(startPos,finish) then route={finish} else
        for _,extra in ipairs({2,7,16,32}) do
            local peak=math.max(startPos.Y,finish.Y)+extra
            local a=startPos+up*(peak-startPos.Y)
            local b=finish+up*(peak-finish.Y)
            if clear(startPos,a) and clear(a,b) and clear(b,finish) then route={a,b,finish} break end
        end
    end
    if not route then return false,"Tween route obstructed" end
    brake()
    for i,p in ipairs(route) do
        if not valid(run) or not tweenOn then return false,"Tween stopped" end
        local delta=p-root.Position
        if delta.Magnitude>.05 then
            local duration=math.max(.12,delta.Magnitude/tweenSpeed)
            local tw=TweenService:Create(root,TweenInfo.new(duration,Enum.EasingStyle.Linear),{CFrame=root.CFrame+delta})
            run.tween=tw
            say("Tween  ·  "..run.label.."  "..i.."/"..#route)
            local untilTime=os.clock()+duration+1
            tw:Play()
            local success=false
            while valid(run) and tweenOn and os.clock()<untilTime do
                local updated=resolve(target)
                if seated(run.h) or not updated or (goal-updated).Magnitude>2 then break end
                if tw.PlaybackState==Enum.PlaybackState.Completed then success=true break end
                if tw.PlaybackState==Enum.PlaybackState.Cancelled or not clear(root.Position,p) then break end
                root.AssemblyLinearVelocity=Vector3.zero
                Run.Heartbeat:Wait()
            end
            if not success then tw:Cancel() end
            run.tween=nil
            tw:Destroy()
            if not success or not valid(run) or (root.Position-p).Magnitude>1.5 then
                return false,"Tween interrupted"
            end
            root.AssemblyLinearVelocity=Vector3.zero
        end
    end
    if not waitFor(run,.08) or not V.onFloor(run) or (feet(root)-goal).Magnitude>2 then return false,"Landing changed" end
    return true
end

local humanStatus="One chance per walk · choose another saved point"
local humanInfo
local function reportHuman(text)
    humanStatus=text
    if humanInfo and not disposed then humanInfo.Text="Detour  ·  "..text end
end
function V.tryDetour(run,goal)
    if not human or run.tried or not valid(run) or seated(run.h) or not grounded(run.h) then return false end
    local at=feet(run.root)
    -- Require room to stop and change direction. Skip beams and platform lips.
    for _,offset in ipairs({Vector3.new(1,0,0),Vector3.new(-1,0,0),Vector3.new(0,0,1),Vector3.new(0,0,-1)}) do
        local hit=cast(at+offset+up,up*(-2))
        if not hit or hit.Normal.Y<.65 then return false end
    end
    run.tried=true
    if chance==0 or math.random(1,100)>chance then
        reportHuman("Stayed on route · "..chance.."% detour chance")
        return false
    end
    run.via=detour(list,run.item,at,goal,100,resolve,math.random)
    reportHuman(run.via and "Detour to "..run.via.name or "No nearby enabled point · staying on route")
    return run.via~=nil
end
-- A disconnected destination can still have a long, navigable approach.
-- Look back from the goal across the gap for a broad patch of mainland.
-- The local platform planner should spend its budget on the crossing.
function V.approaches(run,origin,goal)
    local span=flat(origin-goal)
    local length=span.Magnitude
    local points={}
    local axis=span.Unit
    local side=Vector3.new(-axis.Z,0,axis.X)
    local top=math.max(goal.Y,origin.Y)+12
    local depth=top-math.min(goal.Y,origin.Y)+24
    local function floor(p)
        local hit=cast(Vector3.new(p.X,top,p.Z),up*(-depth))
        if hit and hit.Normal.Y>.78 and math.abs(hit.Position.Y-goal.Y)<=16 then return hit.Position end
    end
    local offset=run.retries and run.retries%3 or 0
    for i=0,2 do
        local lateral=({0,12,-12})[1+(i+offset)%3]
        local broken=false
        for d=4,math.min(120,length-14),4 do
            if not valid(run) or not parkour then return {} end
            local p=floor(goal+axis*d+side*lateral)
            if not p then broken=true end
            if p and d>=32 and (broken or d>=72) and floor(p+side*6) and floor(p-side*6)
                and floor(p-axis*6) and floor(p+axis*6)
                and V.openFloor(p-axis*6,p+axis*6,5,5) then
                table.insert(points,p)
                break
            end
            if d%32==0 then Run.Heartbeat:Wait() end
        end
    end
    return points
end

-- If the navmesh is missing altogether, advance only across verified open
-- floor. Keep the movement command active between adjacent strips.
function V.walkApproach(run,target)
    for _=1,32 do
        if not valid(run) or not parkour or not grounded(run.h) then return false end
        local a=feet(run.root)
        local delta=target.pos-a
        if delta.Magnitude<=1.6 then return true end
        local b=a+delta.Unit*math.min(22,delta.Magnitude)
        if not V.openFloor(a,b,.95,4.8) then return false end
        say("Approach  ·  "..math.ceil(delta.Magnitude).." studs")
        if not V.steer(run,b,false,nil,false,false,V.variation(run,a,b)) then return false end
    end
    return false
end
function V.navigate(run,target,precise,canDetour)
    local reason = "Unreachable"
    run.seat=target.seat
    for attempt=1,(target.approach and 1 or 3) do
        if not valid(run) then return false,"Cancelled" end
        if run.followChanged and run.followChanged() then return false,"Target moved" end
        if not V.onFloor(run) then return false,"Need ground or seat release" end
        if intended(run) then return true end
        if target==run.via and (not human or chance==0 or not target.enabled or not table.find(list,target)) then
            return false,"Detour cancelled"
        end
        local goal = resolve(target)
        if not goal then return false,"Target unavailable" end
        local here = feet(run.root)
        local lip=target.takeoff and V.launchTolerance(run)
        if (goal-here).Magnitude <= (lip or precise and .42 or 1.6) then return true end
        if precise and (goal-here).Magnitude<=2.5 and math.abs(here.Y-goal.Y)<.55
            and not V.needsJump(here,goal) then
            local reached=V.steer(run,goal,false,nil,true,false,nil,target.takeoff)
            if reached then return true end
            if not valid(run) then return false,"Cancelled" end
        end
        -- Recorded flat legs don't need a new yielding path request for every sample.
        if attempt==1 and run.item.steps and not target.seat and not run.via
            and V.openFloor(here,goal,.65,5) then
            local style=run.styleAllowed and V.variation(run,here,goal)
            local ok,msg=V.steer(run,goal,false,nil,precise,false,style,target.takeoff)
            if ok or not valid(run) then return ok,msg end
        end
        brake()
        run.phase="Pathfinding"
        local path = PF:CreatePath({AgentCanJump=true,AgentCanClimb=true,WaypointSpacing=4})
        local ok = pcall(function() path:ComputeAsync(run.root.Position,goal) end)
        if not valid(run) then path:Destroy() return false,"Cancelled" end
        if ok and path.Status == Enum.PathStatus.Success then
            local pts = path:GetWaypoints()
            local index, blocked = 2,false
            run.block = path.Blocked:Connect(function(n) if n>=index then blocked=true end end)
            local function changed()
                local loc = resolve(target)
                return blocked or not loc or (loc-goal).Magnitude>3
                    or (target==run.via and (not human or chance==0 or not target.enabled or not table.find(list,target)))
            end
            run.plan,run.contact=nil,nil
            local reached = false
            local n=2
            while n<=#pts do
                index=n
                -- Compress clear stretches, but keep the midpoint for a possible side trip.
                local last=n
                local mid=math.max(2,math.ceil(#pts/2))
                local limit=human and canDetour and not run.tried and n<=mid and mid or #pts
                while last<math.min(n+5,limit) and pts[last].Action==Enum.PathWaypointAction.Walk
                    and pts[last+1].Action==Enum.PathWaypointAction.Walk
                    and pts[last].Label~="Climb" and pts[last+1].Label~="Climb" do
                    last=last+1
                end
                local anchor=feet(run.root)
                if last>n and V.openFloor(anchor,pts[last].Position,.75,5) then n=last end
                local node = pts[n]
                local climb = node.Label=="Climb"
                local gap=parkour and not climb and grounded(run.h) and V.needsJump(feet(run.root),node.Position)
                local jump=not climb and (node.Action==Enum.PathWaypointAction.Jump or gap)
                local unsupported=parkour and not climb and not cast(node.Position+up*1.5,up*(-3))
                if unsupported or (gap and flat(node.Position-run.root.Position).Magnitude>5) then
                    reason="Aligning takeoff"
                    reached=false
                    break
                end
                run.progress = n.."/"..#pts
                say(run.label.."  ·  "..run.progress)
                local style=not jump and not climb and not target.seat
                    and (not run.item.steps or run.styleAllowed)
                    and (n==#pts or pts[n+1].Action==Enum.PathWaypointAction.Walk)
                    and V.variation(run,anchor,node.Position)
                reached,reason = V.steer(run,node.Position,jump,changed,precise and n==#pts,climb,style)
                if intended(run) then break end
                if not reached then break end
                if canDetour and n>=math.ceil(#pts/2) and n<#pts and not jump and not climb
                    and pts[n+1].Action==Enum.PathWaypointAction.Walk
                    and V.tryDetour(run,resolve(run.item) or goal) then break end
                n=n+1
            end
            run.block:Disconnect()
            run.block=nil
            path:Destroy()
            if not valid(run) then return false,"Cancelled" end
            brake()
            if intended(run) then return true end
            if run.via and canDetour then return true,"Detour" end
            local dest = resolve(target)
            if reached and dest and (feet(run.root)-dest).Magnitude <= (precise and 1.6 or 2.8) then return true end
            if reason=="Aligning takeoff" or reason=="Missed landing" then break end
            reason = reason or "Endpoint out of reach"
        else
            path:Destroy()
            reason="No connected path"
            if ok and attempt>=2 then break end
        end
        if not target.approach and attempt<3 and not waitFor(run,.25*attempt) then return false,"Cancelled" end
    end
    if not valid(run) or target==run.via then return false,reason end
    if target.approach then
        if not parkour then return false,"Parkour disabled" end
        return V.walkApproach(run,target),"Approach blocked"
    end
    brake()
    if not V.onFloor(run) then return false,"No stable launch point" end
    local goal=resolve(target)
    if not goal then return false,"Target unavailable" end
    if parkour then
        local launchAt=feet(run.root)
        if not run.item.steps and flat(goal-launchAt).Magnitude>74 then
            local label=run.label
            say("Finding a route to the edge")
            for _,p in ipairs(V.approaches(run,launchAt,goal)) do
                if not valid(run) or not parkour then return false,"Cancelled" end
                run.label="Approach"
                local reached=V.navigate(run,{pos=p,approach=true},false,false)
                run.label=label
                run.seat=target.seat
                if not valid(run) then return false,"Cancelled" end
                brake()
                if not V.onFloor(run) then return false,"Waiting for ground" end
                if reached or flat(goal-feet(run.root)).Magnitude<74 then break end
            end
            if not valid(run) or not parkour then return false,"Cancelled" end
            goal=resolve(target)
            if not goal then return false,"Target unavailable" end
            launchAt=feet(run.root)
        end
        local label=run.label
        local visits={}
        for _=1,(run.item.steps and 2 or 14) do
            local key=string.format("%.0f/%.0f/%.0f",launchAt.X*.5,launchAt.Y,launchAt.Z*.5)
            if visits[key] then run.parkourIssue="Repeated landing" break end
            visits[key]=true
            local arrived=V.traverse(run,target,goal)
            run.label=label
            if arrived then return true end
            if not valid(run) or not parkour then break end
            brake()
            if not V.onFloor(run) or not valid(run) then break end
            local at=feet(run.root)
            if (at-launchAt).Magnitude<1.5 then break end
            local updated=resolve(target)
            if not updated then return false,"Target unavailable" end
            if flat(updated-at).Magnitude>flat(goal-launchAt).Magnitude+12 then break end
            goal,launchAt=updated,at
        end
    end
    if not valid(run) then return false,"Cancelled" end
    brake()
    if not tweenOn or run.noTween then
        if parkour then reason=run.parkourIssue or reason end
        return false,reason.." · Tween off"
    end
    if not V.onFloor(run) then return false,"No stable launch point" end
    goal=resolve(target)
    if not goal then return false,"Target unavailable" end
    return V.glide(run,target,goal)
end

-- A jump belongs to the incoming edge, while waits and seats belong to the point.
-- Leave the recording intact so switching direction twice is lossless.
local function playback(item)
    if not item.reverse or not item.steps then return item.steps end
    local route={}
    for i=#item.steps,1,-1 do
        local src,nextPoint=item.steps[i],item.steps[i+1]
        if nextPoint and nextPoint.jump then
            local back={pos=nextPoint.from,jump=true,from=nextPoint.pos}
            table.insert(route,back)
            if (back.pos-src.pos).Magnitude<=.1 then
                back.wait,back.seat,back.interval,back.seated=src.wait,src.seat,src.interval,src.seated
                back.takeoff=src.jump
            else
                table.insert(route,{pos=src.pos,wait=src.wait,interval=src.interval,seated=src.seated,seat=src.seat,takeoff=src.jump})
            end
        else
            table.insert(route,{pos=src.pos,wait=src.wait,interval=src.interval,seated=src.seated,seat=src.seat,takeoff=src.jump})
        end
    end
    return route
end
-- A side trip may fail without aborting the route. It never starts another detour or tween.
function V.walkLeg(run,target,precise,eligible)
    local label=run.label
    while valid(run) do
        if run.via then
            local via=run.via
            local visited=false
            if human and chance>0 and via.enabled and table.find(list,via) then
                run.label="Via "..via.name
                visited=V.navigate(run,via,false,false)
            end
            if not valid(run) then return false,"Cancelled" end
            if human then reportHuman((visited and "Visited " or "Skipped ")..via.name.." · returning to route") end
            run.via=nil
            run.label=label
        end
        local ok,msg=V.navigate(run,target,precise,eligible)
        if msg~="Detour" then return ok,msg end
    end
    return false,"Cancelled"
end
-- Rank in playback order, so reverse recordings use the correct incoming
-- jump. Never join an airborne segment or treat a proximity score as a path.
function V.join(run,steps,first,exclude)
    local here=feet(run.root)
    local candidates={}
    for i=first,#steps do
        local n=steps[i]
        if i~=exclude and (not n.jump or V.safeFinish(run.root,n.pos)) then
            local d=(n.pos-here).Magnitude
            local score=d+(V.settings.entry=="Smart" and (i-first)*1.5 or 0)
            if i==#steps and i>first+1 then score=score+1 end
            table.insert(candidates,{i=i,score=score})
        end
    end
    table.sort(candidates,function(a,b)
        if a.score==b.score then return a.i<b.i end
        return a.score<b.score
    end)
    local tries=0
    for _,c in ipairs(candidates) do
        if not valid(run) then return false end
        local n=steps[c.i]
        local f=cast(n.pos+up*1.15,up*(-2.15))
        if f and f.Normal.Y>.65 and not cast(f.Position+up*.2,up*4.4) then
            run.label="Joining "..c.i.."/"..#steps
            say(run.label)
            run.noTween=true
            local ok=V.navigate(run,n,true,false)
            run.noTween=nil
            if ok then
                run.index,run.joined=c.i,c.i
                return true
            end
            tries=tries+1
            if tries>=8 then break end
        end
    end
    return false
end
function V.face(run,dir)
    if not dir or flat(dir).Magnitude<.05 or not valid(run) or not CFrame.lookAt then return end
    local p=run.root.Position
    run.root.CFrame=CFrame.lookAt(p,p+flat(dir).Unit)
end
function V.offset(p,radius)
    for _=1,6 do
        local angle=math.random()*math.pi*2
        local q=p+Vector3.new(math.cos(angle),0,math.sin(angle))*(radius*math.sqrt(math.random()))
        if V.openFloor(p,q,1,5) then return q end
    end
end
function V.arrive(run,item)
    if not valid(run) or item.seat or not grounded(run.h) then return end
    local s=V.settings
    local p=resolve(item)
    brake()
    local look=item.face
    if s.facing=="Current" then look=nil
    elseif s.facing=="Target" then look=p and p-feet(run.root)
    elseif s.facing=="Nearby" then
        local a=math.random()*math.pi*2
        look=Vector3.new(math.sin(a),0,math.cos(a))
    end
    V.face(run,look)
    -- Idle is a cancellable final state. Never hold up another routine step.
    if not human or not s.idle or run.owner.kind then return end
    local home=feet(run.root)
    while valid(run) and human and s.idle do
        run.phase="Idle"
        say("At "..item.name.." • idle")
        local untilTime=os.clock()+math.max(.6,V.time(s.idleTime))
        repeat
            if not waitFor(run,.2) or not human or not s.idle then return end
            if not stand(run) then return end
        until os.clock()>=untilTime
        if not grounded(run.h) or (feet(run.root)-home).Magnitude>1.4 then return end
        if math.random(100)<=s.idleChance then
            local q=V.offset(home,s.idleDistance)
            if q and (q-home).Magnitude>=.5 and V.openFloor(q,home,1,5) then
                if math.random(4)==1 then
                    V.face(run,q-home)
                    reportHuman("Looked around")
                else
                    local v,g,rise=V.motion(run.h)
                    local leap=math.random(100)<=s.idleJump
                    local ahead=home+(q-home).Unit*(run.h.WalkSpeed*2*v/g+3)
                    if leap and V.openFloor(home,ahead,1.4,5.5+rise) then
                        q=ahead
                    else leap=false end
                    if leap then
                        local step=home+(q-home).Unit
                        if not V.steer(run,step,false,nil,true) then return end
                    end
                    if not V.steer(run,q,leap,nil,true) or not V.openFloor(feet(run.root),home,1,5) then return end
                    if not V.steer(run,home,false,nil,true) then return end
                    brake()
                    reportHuman(leap and "Forward hop and return" or "Stepped away and back")
                    V.face(run,look)
                end
            end
        end
    end
end

function V.travel(run)
    local item=run.item
    run.label=item.name
    if human and not run.tried then reportHuman("Looking for a safe midpoint") end
    if not item.steps then
        V.rebind(item)
        local target=item
        if human and V.settings.radius>0 and not item.seat and resolve(item) then
            local p=V.offset(resolve(item),V.settings.radius)
            if p then target={pos=p} end
        end
        local ok,msg=V.walkLeg(run,target,target~=item,not item.seat)
        if ok then V.sitAt(run,item.seat) V.arrive(run,item) end
        return ok,msg
    end
    local steps=playback(item)
    if not run.entryChecked and (run.nearest or (run.index==1 and V.settings.entry=="Nearest")) then
        run.entryChecked=true
        V.join(run,steps,run.index)
    end
    while run.index<=#steps and valid(run) do
        local step=V.rebind(steps[run.index])
        run.label=(item.reverse and "Reverse · " or "")..item.name.."  "..run.index.."/"..#steps
        say(run.label)
        local ok,msg
        run.styleAllowed=false
        if run.joined==run.index then
            ok=true
            run.joined=nil
        elseif step.jump then
            local at=feet(run.root)
            if run.retrying and (at-step.pos).Magnitude<(at-step.from).Magnitude and V.safeFinish(run.root,step.pos) then
                ok,msg=V.steer(run,step.pos,false,nil,true)
            elseif (run.replanIndex==run.index and parkour) or ((run.retries or 0)>=2 and run.retries%2==0) then
                -- Re-scan from the actual landing instead of using a stale recorded launch forever.
                ok,msg=V.navigate(run,step,true,false)
            else
                local lip,land,back=V.adjust(run,step.from,step.pos,true)
                local strategy=run.strategy
                run.strategy=nil
                if back and V.safeFinish(run.root,back) then V.steer(run,back,false,nil,true,false,nil,false,true) end
                ok,msg=V.navigate(run,{pos=lip,takeoff=true},true,false)
                if ok then
                    run.strategy=strategy
                    ok,msg=V.steer(run,land,true,nil,true)
                end
            end
        else
            local following=steps[run.index+1]
            local safe=not step.takeoff and not step.seat and not (following and following.jump)
            local middle=run.index>=math.max(2,math.ceil(#steps/2))
            local exact=step.takeoff or (following and following.jump) or run.index==#steps
            local smart=run.index==1 and V.settings.entry=="Smart" and not step.seat
            run.styleAllowed=safe and not step.wait and (run.index==1 or not steps[run.index-1].jump)
            if smart then run.noTween=true end
            ok,msg=V.walkLeg(run,step,exact,middle and safe)
            run.noTween=nil
            if not ok and smart and valid(run) then
                if V.join(run,steps,2,1) then
                    step=steps[run.index]
                    ok,run.joined,safe=true,nil,false
                elseif tweenOn then ok,msg=V.walkLeg(run,step,true,false) end
            end
            if ok and safe and middle and following and V.tryDetour(run,steps[#steps].pos) then
                ok,msg=V.walkLeg(run,step,true,false)
            end
        end
        if not ok then return false,msg end
        if not valid(run) then return false,"Cancelled" end
        if step.wait or step.seat or run.index==#steps then brake() end
        if run.replanIndex==run.index then run.replanIndex=nil end
        run.retrying=false
        run.retries=0
        V.sitAt(run,step.seat)
        if step.wait or step.interval then
            brake()
            local untilTime=os.clock()+(step.interval and V.time(step.interval) or step.wait)
            repeat
                if not waitFor(run,.08) then return false,"Cancelled" end
                if seated(run.h) and not intended(run) and not stand(run) then return false,"Seated" end
            until os.clock()>=untilTime
        end
        if step.seat and run.index<#steps and intended(run) then
            run.seat=nil
            run.h.Sit=false
            launch(run.h)
            if not waitFor(run,.2) then return false,"Cancelled" end
        end
        run.index=run.index+1
    end
    return true
end
-- References are resolved at the beginning of a pass. Groups can only
-- contain route IDs. Their order is independent of normal route selection.
function V.used(key)
    for _,g in ipairs(V.groups) do if table.find(g.items,key) then return g.name end end
    for _,r in ipairs(V.routines) do
        for _,s in ipairs(r.steps) do if s.ref==key then return r.name end end
    end
end
function V.expand(r)
    local queue={}
    for _,s in ipairs(r.steps) do
        if s.enabled then
            if s.kind=="group" then
                local g=assert(V.lookup(V.groups,s.ref),"Missing group")
                local ids=table.clone(g.items)
                if g.shuffle then
                    for i=#ids,2,-1 do
                        local j=math.random(i)
                        ids[i],ids[j]=ids[j],ids[i]
                    end
                end
                for _,key in ipairs(ids) do
                    local n=table.clone(s)
                    n.kind,n.ref="route",key
                    table.insert(queue,n)
                end
            else table.insert(queue,table.clone(s)) end
        end
    end
    return queue
end
function V.findPlayer(user)
    for _,p in ipairs(Players:GetPlayers()) do
        if p~=player and p.UserId==user then return p end
    end
end
function V.follow(run,s)
    local cfg=V.settings
    local desired=cfg.follow
    if cfg.varied then desired=cfg.nearMin+math.random()*(cfg.nearMax-cfg.nearMin) end
    local lastTarget
    local errors=0
    while valid(run) do
        local p=V.findPlayer(s.user)
        if not p then return false,"Player left",true end
        local ch=p.Character
        local r=ch and ch:FindFirstChild("HumanoidRootPart")
        local h=ch and ch:FindFirstChildOfClass("Humanoid")
        if not r or not h or h.Health<=0 then
            brake()
            say("Waiting for "..p.Name)
            lastTarget=nil
        else
            local at=feet(run.root)
            local delta=flat(at-r.Position)
            local d=delta.Magnitude
            local near=math.abs(d-desired)<=cfg.nearby and math.abs(run.root.Position.Y-r.Position.Y)<5
            if near then
                brake()
                say("Near "..p.Name.." • "..math.floor(d).." studs")
                if not s.continuous then return true end
                errors=0
                lastTarget=nil
            elseif not lastTarget or (r.Position-lastTarget).Magnitude>1.5 or os.clock()-run.repath>1.6 then
                run.phase="Follow"
                lastTarget,run.repath=r.Position,os.clock()
                local dir=d>.1 and delta.Unit or Vector3.new(1,0,0)
                local side=Vector3.new(-dir.Z,0,dir.X)
                local ok=false
                for _,angle in ipairs({0,.7,-.7,1.5,-1.5,math.pi}) do
                    local offset=(dir*math.cos(angle)+side*math.sin(angle))*desired
                    local hit=cast(lastTarget+offset+up*1.5,up*(-10))
                    if hit and hit.Normal.Y>.68 and not cast(hit.Position+up*.15,up*4.6) then
                        run.label="Following "..p.Name
                        run.followChanged=function()
                            return not r.Parent or p.Character~=ch or (r.Position-lastTarget).Magnitude>math.max(4,cfg.nearby*2)
                        end
                        run.noTween=true
                        ok=V.navigate(run,{pos=hit.Position},true,false)
                        local moved=run.followChanged()
                        run.noTween,run.followChanged=nil,nil
                        if ok or moved then ok=true break end
                    end
                    if not valid(run) then return false,"Cancelled" end
                end
                if not valid(run) then return false,"Cancelled" end
                brake()
                errors=ok and 0 or errors+1
                if errors>=2 then return false,"No nearby footing" end
            end
        end
        if not waitFor(run,.35) then return false,"Cancelled" end
    end
    return false,"Cancelled"
end
function V.hold(run,step)
    run.remaining=run.remaining or V.time(step.delay)
    local untilTime=os.clock()+run.remaining
    brake()
    while valid(run) and os.clock()<untilTime do
        run.remaining=untilTime-os.clock()
        say("Wait "..math.ceil(run.remaining).."s • "..run.cursor.."/"..#run.queue)
        if not waitFor(run,.1) then return false end
    end
    run.remaining=nil
    return valid(run)
end
function V.execute(run)
    local r=run.owner
    if r.kind=="follow" then return V.follow(run,r) end
    if r.kind~="routine" then return V.travel(run) end
    while valid(run) do
        run.queue=run.queue or V.expand(r)
        if #run.queue==0 then return false,"No enabled steps",true end
        if run.cursor>#run.queue then
            if not r.loop and run.pass>=r.count then return true end
            run.pass,run.cursor,run.queue=run.pass+1,1,V.expand(r)
        end
        local s=run.queue[run.cursor]
        run.progress=run.cursor.."/"..#run.queue
        run.phase="Routine "..run.pass
        say(r.name.." • "..run.progress)
        local ok,msg,terminal=true
        if not run.completed then
            if s.kind=="route" then
                local item=V.lookup(list,s.ref)
                if not item or not item.enabled then ok,msg,terminal=false,"Route disabled",true
                else
                    run.item=table.clone(item)
                    if s.reverse~=nil then run.item.reverse=s.reverse end
                    ok,msg=V.travel(run)
                end
            elseif s.kind=="follow" then
                run.item={name="Follow"}
                ok,msg,terminal=V.follow(run,s)
            end
        end
        if not valid(run) then return false,"Cancelled" end
        if not ok and s.failure~="Skip" then return false,msg,terminal or s.failure=="Stop" end
        run.completed=true
        if ok and not V.hold(run,s) then return false,"Cancelled" end
        run.cursor,run.index,run.retries=run.cursor+1,1,0
        run.completed,run.tried,run.retrying,run.joined,run.via,run.replanIndex=nil,nil,nil,nil,nil,nil
        run.item=r
        -- A looping routine of zero-length steps must still yield.
        if not waitFor(run,.08) then return false,"Cancelled" end
    end
    return false,"Cancelled"
end

-- Draw a group as a single choice in Random playback. Keep its remaining
-- enabled members in order until the next draw, even across an idle spawn.
function V.chooseNext(order,previous)
    if order~="Random" or #V.groups==0 then
        V.batch=nil
        return choose(list,order,selected,previous,math.random)
    end
    local function pull()
        while V.batch and #V.batch>0 do
            local r=V.lookup(list,table.remove(V.batch,1))
            if r and r.enabled then return r end
        end
    end
    local item=pull()
    if item then return item end
    local seen,choices,prior={},{},nil
    for _,g in ipairs(V.groups) do
        local batch={}
        for _,key in ipairs(g.items) do
            local r=V.lookup(list,key)
            if not seen[key] and r and r.enabled then
                batch[#batch+1]=key
                seen[key]=true
                if r==previous then prior=batch end
            end
        end
        if g.shuffle then
            for i=#batch,2,-1 do
                local j=math.random(i)
                batch[i],batch[j]=batch[j],batch[i]
            end
        end
        if #batch>0 then choices[#choices+1]=batch end
    end
    for _,r in ipairs(list) do
        if r.enabled and not seen[r.id] then
            local batch={r.id}
            choices[#choices+1]=batch
            if r==previous then prior=batch end
        end
    end
    if #choices==0 then return end
    if #choices>1 and prior then table.remove(choices,table.find(choices,prior)) end
    V.batch=choices[math.random(#choices)]
    return pull()
end

local function saveProgress(run)
    return {item=run.owner,index=run.index,tried=run.tried,via=run.via,replanIndex=run.replanIndex,
        queue=run.queue,cursor=run.cursor,pass=run.pass,remaining=run.remaining,completed=run.completed}
end
local function pause()
    if not current then return end
    paused=saveProgress(current)
    cancelRun()
    say("Paused  ·  "..paused.item.name)
    refresh()
end
-- Only Heartbeat advances the waiting ticket. Character events can arrive in
-- either order relative to health changes and an outstanding path request.
function spawnState.queue(item,kind,resume)
    cancelRun()
    paused,picking=nil,false
    spawnState.skip=nil
    pending={item=item,kind=kind,resume=resume,delay=kind=="start" and 0 or respawnDelay()}
    say("Waiting for character  ·  "..item.name)
    refresh()
end
function spawnState.interrupt(run)
    if current==run and not disposed then
        if run.flight then
            V.endJump(run,run.h.Health<=0 and "death" or "interrupted")
        elseif run.lastOutcome and run.lastOutcome.fell and run.h.Health<=0 then
            run.lastOutcome.died=true
            V.dirty=V.dirty or os.clock()
        end
        -- A new avatar starts from spawn, not a recorded midair takeoff.
        -- Re-scan the interrupted jump on replay instead of repeating a bad takeoff.
        local policy=V.settings.recovery
        local item=run.owner
        local resume={index=1,replanIndex=run.index,queue=run.queue,cursor=run.cursor,pass=run.pass}
        if policy=="Resume checkpoint" or policy=="Continue routine" then
            resume=saveProgress(run)
            resume.nearest=true
            resume.via=nil
        elseif policy=="Restart routine" then resume=nil
        elseif policy=="Next route" and item.kind=="routine" then resume.cursor=run.cursor+1
        elseif policy=="Next route" or policy=="Random route" then
            item=V.chooseNext(policy=="Next route" and "In order" or "Random",run.item) or item
            resume=nil
        end
        spawnState.queue(item,"restart",resume)
    end
end
start = function(item,resume)
    if recording then say("Save the recording first") return end
    cancelRun()
    paused,picking=nil,false
    if not V.contains(item) then
        say("Select an enabled route")
        refresh()
        return
    end
    local h,root=rig()
    if not h or not (grounded(h) or seated(h)) then
        spawnState.queue(item,"start",resume)
        return
    end
    spawnState.skip=nil
    local run={owner=item,item=item,pass=resume and resume.pass or 1,cursor=resume and resume.cursor or 1,
        queue=resume and resume.queue,nearest=resume and resume.nearest,remaining=resume and resume.remaining,
        completed=resume and resume.completed,char=player.Character,h=h,root=root,index=resume and resume.index or 1,
        tried=resume and resume.tried,via=resume and resume.via,replanIndex=resume and resume.replanIndex}
    if not resume or resume.replanIndex then activity.drift,activity.hop=0,0 end
    activity.show()
    current=run
    if not item.kind then last,selected=item,item end
    say("Planning  ·  "..item.name)
    redraw()
    task.spawn(function()
        local success,ok,reason,terminal
        while valid(run) do
            success,ok,reason,terminal=pcall(V.execute,run)
            run.failure=not ok and reason or nil
            if run.failure and current==run then
                V.log({issue=run.failure,position=V.vec(run.root.Position),surfaces=run.islandCount,
                    closestGap=run.closestGap,reach=run.reach,phase=run.phase,retries=run.retries or 0})
            end
            if not success or ok or not valid(run) or not options.autoRetry or terminal then break end
            run.retries=(run.retries or 0)+1
            if run.retries>3 and not options.keepTrying then break end
            brake()
            run.phase="Retry"
            local seconds=({1,2,4,10,20,40})[run.retries] or 60
            local untilTime=os.clock()+seconds
            run.retrying=true
            while valid(run) and options.autoRetry and (run.retries<=3 or options.keepTrying) and os.clock()<untilTime do
                say((reason or "Blocked").." · Retry "..run.retries.." in "..math.ceil(untilTime-os.clock()).."s")
                if not waitFor(run,.1) then break end
            end
            if not options.autoRetry or (run.retries>3 and not options.keepTrying) then break end
        end
        if current~=run then return end
        if not valid(run) then spawnState.interrupt(run) return end
        cancelRun()
        if not success then warn("Heavenly Walker",ok) reason="Planner error" end
        if success and ok then
            if human and not run.tried then reportHuman("No safe midpoint · stayed on route") end
            say("Arrived  ·  "..item.name)
        else
            paused=saveProgress(run)
            paused.failed=true
            say((reason or "Blocked").."  ·  Retry or Next")
        end
        refresh()
    end)
end

-- Save ground contacts rather than replaying timestamps at a fixed speed.
local function add(item)
    if #list>=60 then say("60 routes saved. Remove one first.") return end
    item.name=item.name or ((item.steps and "Walk " or "Point ")..(#list+1))
    item.enabled=true
    item.id=V.uid()
    if not item.steps and not item.face then V.capture(item) end
    V.node=nil
    table.insert(list,item)
    selected=item
    paused=nil
    picking=false
    say("Saved  ·  "..item.name)
    redraw()
end
finishRecord = function()
    local rec=recording
    if not rec then return end
    recording=nil
    if (rec.steps[#rec.steps].pos-rec.last).Magnitude>.4 then
        table.insert(rec.steps,{pos=rec.last})
    end
    if #rec.steps>1 then add({steps=rec.steps}) else say("Walk farther before saving") end
    refresh()
end
local function sample(rec)
    local h,r=rig()
    if not h or r~=rec.root then finishRecord() return end
    local now=os.clock()
    if h.SeatPart then
        if rec.seat~=h.SeatPart then
            rec.seat,rec.since=h.SeatPart,now
            rec.last=feet(r)
            table.insert(rec.steps,{pos=rec.last,seat=rec.seat,wait=.1})
        end
        rec.steps[#rec.steps].wait=math.min(30,now-rec.since)
        if now-rec.began>=600 or #rec.steps>=500 then finishRecord() end
        return
    elseif rec.seat then
        rec.seat,rec.still,rec.jumped,rec.air=nil,nil,false,false
        rec.exiting=true
    end
    if rec.exiting then
        if not grounded(h) then return end
        rec.exiting=nil
    end
    if not grounded(h) then
        rec.air=true
        if h:GetState()==Enum.HumanoidStateType.Jumping or r.AssemblyLinearVelocity.Y>4 then rec.jumped=true end
        return
    end
    local pos=feet(r)
    local prev=rec.steps[#rec.steps]
    if rec.air then
        if rec.jumped then
            if (prev.pos-rec.last).Magnitude>.45 then
                table.insert(rec.steps,{pos=rec.last,takeoff=true})
            end
            table.insert(rec.steps,{pos=pos,jump=true,from=rec.last})
        else
            table.insert(rec.steps,{pos=pos})
        end
        rec.air,rec.jumped,rec.heading,rec.still=false,false,nil,nil
    elseif (pos-rec.last).Magnitude<.06 then
        rec.still=rec.still or now
    else
        local move=flat(pos-rec.last)
        if rec.still and now-rec.still>.35 then
            if (prev.pos-rec.last).Magnitude>.4 then
                prev={pos=rec.last}
                table.insert(rec.steps,prev)
            end
            prev.wait=math.min(now-rec.still,30)
        elseif rec.heading and move.Magnitude>.08 and move.Unit:Dot(rec.heading)<.88
            and (prev.pos-rec.last).Magnitude>1 then
            table.insert(rec.steps,{pos=rec.last})
        elseif (pos-prev.pos).Magnitude>=12 then
            table.insert(rec.steps,{pos=pos})
        end
        if move.Magnitude>.08 then rec.heading=move.Unit end
        rec.still=nil
    end
    rec.last=pos
    say("Recording  ·  "..#rec.steps.." points  ·  Save when done")
    if #rec.steps>=500 or now-rec.began>=600 then finishRecord() end
end

local function pick(pos)
    if not picking then return end
    local cam=workspace.CurrentCamera
    if not cam then return end
    local ray=cam:ViewportPointToRay(pos.X,pos.Y)
    local hit=cast(ray.Origin,ray.Direction*1500)
    if not hit then say("Tap a walkable surface") return end
    local model=hit.Instance:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then
        say("Choose ground or a platform") return
    end
    local goal=hit.Position
    if topPick and hit.Instance:IsA("BasePart") and not hit.Instance:IsA("Terrain") then
        local part=hit.Instance
        local axis=part.CFrame
        local distance=.5*(math.abs(axis.RightVector.Y)*part.Size.X
            +math.abs(axis.UpVector.Y)*part.Size.Y+math.abs(axis.LookVector.Y)*part.Size.Z)+.5
        local topHit=cast(part.Position+up*distance,up*(-distance*2))
        if not topHit or topHit.Instance~=part or topHit.Normal.Y<.65 then
            say("Top obstructed · pick a surface instead") return
        end
        goal=topHit.Position
    elseif hit.Normal.Y<.65 then
        local beside=cast(goal+hit.Normal*2.6+Vector3.new(0,2,0),Vector3.new(0,-60,0))
        if not beside or beside.Normal.Y<.65 then say("No standing room here") return end
        goal=beside.Position
    end
    local item={pos=goal}
    if hit.Instance:IsA("Seat") or hit.Instance:IsA("VehicleSeat") then item.seat=hit.Instance end
    if hit.Instance:IsA("BasePart") and not hit.Instance:IsA("Terrain") then
        item.part=hit.Instance
        item.offset=item.part.CFrame:PointToObjectSpace(goal)
    end
    add(item)
end
listen(Input.TouchTapInWorld,function(pos,used) if not used then pick(pos) end end)
do
local manualKeys={[Enum.KeyCode.W]=true,[Enum.KeyCode.A]=true,[Enum.KeyCode.S]=true,
    [Enum.KeyCode.D]=true,[Enum.KeyCode.Up]=true,[Enum.KeyCode.Down]=true}
local finger
local function override()
    V.restoreCamera()
    if current or pending then stop("Manual control") end
end
listen(Input.InputBegan,function(i,used)
    if i.UserInputType==Enum.UserInputType.Touch then
        local size=gui.AbsoluteSize
        if i.Position.X<size.X*.45 and i.Position.Y>size.Y*.48 and not drag then
            local inside=false
            for _,o in ipairs(guiParent:GetGuiObjectsAtPosition(i.Position.X,i.Position.Y)) do
                if o:IsDescendantOf(gui) then inside=true break end
            end
            if not inside then finger={input=i,pos=i.Position} end
        end
    end
    if used or Input:GetFocusedTextBox() then return end
    if manualKeys[i.KeyCode] then override() end
    if i.UserInputType==Enum.UserInputType.MouseButton1 then pick(Input:GetMouseLocation()) end
end)
listen(Input.InputChanged,function(i)
    if finger and finger.input==i and (i.Position-finger.pos).Magnitude>12 then override() end
    if i.KeyCode==Enum.KeyCode.Thumbstick1 and i.Position.Magnitude>.2 then override() end
end)
listen(Input.InputEnded,function(i) if finger and finger.input==i then finger=nil end end)
end
local function mark(pos)
    if not marker then
        marker=make("Part",workspace,{Name="WalkerDestination",Shape=Enum.PartType.Ball,
            Size=Vector3.new(1,1,1),CanCollide=false,CanTouch=false,CanQuery=false,
            Anchored=true,Material=Enum.Material.Neon,Color=sky,CastShadow=false})
    end
    marker.Position=pos+Vector3.new(0,.6,0)
end
updateMarker=function()
    local point=resolve(current and (current.via or current.item) or pending and pending.item or selected)
    local s=V.settings
    if point and s.markers~="Off" and (s.markers~="Enabled" or current or pending or selected and selected.enabled) then
        mark(point)
        marker.Color=V.color(selected and selected.color)
        local _,r=rig()
        marker.Transparency=r and (point-r.Position).Magnitude>s.range and 1 or 1-s.alpha*.01
    elseif marker then marker:Destroy() marker=nil end
end

local pauseButton=button(controls,"Pause",0,0,.33,function()
    if current then pause()
    elseif paused then start(paused.item,paused) end
end)
activity.nextButton=button(controls,"Next",.33,0,.33,function()
    local progress=current and saveProgress(current) or paused or (pending and pending.resume)
    if progress and progress.item and progress.item.kind=="routine" then
        progress.cursor=(progress.cursor or 1)+1
        progress.index,progress.remaining,progress.completed,progress.via=1,nil,nil,nil
        start(progress.item,progress)
        return
    end
    local nextMode=mode=="Random" and mode or "In order"
    start(V.chooseNext(nextMode,current and current.item or selected))
end)
local record=button(controls,"Record",.66,0,.34,function()
    if recording then finishRecord() return end
    local h,r=rig()
    if #list>=60 then say("Remove a route first") return end
    if not h or not grounded(h) then say("Stand on solid ground") return end
    stop("Recording")
    local pos=feet(r)
    recording={steps={{pos=pos}},root=r,last=pos,began=os.clock()}
    refresh()
end)
button(body,"Save here",0,0,.33,function()
    local h,r=rig()
    if not h or (not grounded(h) and not h.SeatPart) or recording then say("Stop recording and stand on ground") return end
    add({pos=feet(r),seat=h.SeatPart})
end)
local picker=button(body,"Pick target",.33,0,.34,function()
    if recording then return end
    picking=not picking
    say(picking and "Tap the ground or a platform" or "Selection cancelled")
    refresh()
end)
local pickMode=button(body,"",.67,0,.33,function()
    topPick=not topPick
    say(topPick and "Target the top center of a part" or "Target the tapped surface")
    refresh()
end)
local function heading(text,y,page)
    local title=label(page or prefs,text,6,y,-10,28)
    title.TextColor3=sky
    title.Font=Enum.Font.GothamBold
    title.TextSize=11
end
heading("TRAVEL",0)
heading("ROUTE VARIATION",277)
heading("AFTER RESPAWN",0,recovery)
heading("MISSED JUMPS & BLOCKED ROUTES",256,recovery)
local function toggleTween()
    tweenOn=not tweenOn
    if not tweenOn and current and current.tween then pause() end
    refresh()
end
local showTween,tweenButton=switch(prefs,"Tween fallback","Only after normal travel fails",28,toggleTween)
local showPark=switch(prefs,"Parkour","Find launch and landing points",142,function()
    parkour=not parkour
    refresh()
end)
local showStand=switch(prefs,"Auto stand","Leave unplanned seats",205,function()
    autoStand=not autoStand
    refresh()
end)
local showRetry=switch(recovery,"Auto retry","Try again after 1, 2 and 4 seconds",286,function()
    options.autoRetry=not options.autoRetry
    refresh()
end)
local showKeep=switch(recovery,"Keep trying","Back off to one retry per minute",350,function()
    options.keepTrying=not options.keepTrying
    refresh()
end)
local modeButton=button(recovery,"",0,208,1,function()
    mode=({Single="In order",["In order"]="Random",Random="Single"})[mode]
    last=nil
    V.batch=nil
    refresh()
end)
local showRespawn=switch(recovery,"Start when idle","Also run after an idle respawn",146,function()
    auto=not auto
    if not auto and pending and pending.kind=="idle" then pending=nil say("Start cancelled") end
    refresh()
end)
local function stepper(y,title,adjust)
    local titleLabel=label(prefs,title,6,y,-106,38)
    button(prefs,"−",.66,y,.17,function() adjust(-1) refresh() end)
    button(prefs,"+",.83,y,.17,function() adjust(1) refresh() end)
    return titleLabel
end
local speedLabel=stepper(94,"Tween speed",function(d) tweenSpeed=math.clamp(tweenSpeed+2*d,6,60) end)
local delayUI={hint="Ranges accepted · s, m, h · 20s-2m"}
delayUI.info=label(recovery,"Active routes restart automatically.",7,24,-14,23)
delayUI.info.TextColor3=subtle
delayUI.info.TextSize=12
delayUI.card=round(make("Frame",recovery,{Position=UDim2.fromOffset(2,51),Size=dim(1,-6,0,85),
    BackgroundColor3=muted,BorderSizePixel=0}))
outline(delayUI.card)
delayUI.row=button(delayUI.card,"",0,3,1,function()
    options.delayEnabled=not options.delayEnabled
    if pending and pending.kind~="start" then pending.delay=respawnDelay() end
    refresh()
end)
delayUI.row.Size=dim(1,-127,0,44)
delayUI.box=round(make("TextLabel",delayUI.row,{Size=UDim2.fromOffset(23,23),Position=UDim2.fromOffset(10,14),
    Font=Enum.Font.GothamBold,TextSize=17,TextColor3=ink,Text=""}))
outline(delayUI.box,.4)
delayUI.title=label(delayUI.row,"Delay",41,6,-42,39)
delayUI.title.TextSize=13
delayUI.title.Font=Enum.Font.GothamBold
delayUI.field=round(make("TextBox",delayUI.card,{Position=dim(1,-120,0,7),Size=UDim2.fromOffset(111,38),
    Text="2s",PlaceholderText="20s-2m",TextColor3=white,Font=Enum.Font.GothamMedium,TextSize=14,
    BackgroundColor3=ink,ClearTextOnFocus=false,ClipsDescendants=true}))
outline(delayUI.field,.58)
delayUI.help=label(delayUI.card,delayUI.hint,11,46,-16,33)
delayUI.help.TextWrapped=true
delayUI.help.TextSize=11
delayUI.help.TextColor3=subtle
delayUI.value="2s"
listen(delayUI.field.FocusLost,function()
    local a,b=spawnState.parse(delayUI.field.Text)
    if a then
        delay,options.delayMax=a,b
        delayUI.value=delayUI.field.Text:lower():gsub("%s",""):gsub("–","-"):gsub("—","-")
        delayUI.help.Text=delayUI.hint
        delayUI.help.TextColor3=subtle
        if pending and pending.kind~="start" then pending.delay=respawnDelay() end
    else
        delayUI.help.Text="Use 20s or 20s-2m · shorter time first"
        delayUI.help.TextColor3=rgb(255,194,157)
    end
    delayUI.field.Text=delayUI.value
end)
local showHuman,humanRow=switch(prefs,"Human Mode","Drift and hop on open ground",306,function()
    human=not human
    reportHuman(human and "One chance per walk · add nearby points" or "Movement variation off")
    refresh()
end)
local chanceLabel=stepper(367,"Chance",function(d) chance=math.clamp(chance+d*5,0,100) end)
local driftLabel=stepper(412,"Drift",function(d) options.drift=math.clamp(options.drift+5*d,0,100) end)
local hopLabel=stepper(457,"Hops",function(d) options.hop=math.clamp(options.hop+5*d,0,100) end)
humanInfo=label(prefs,humanStatus,9,497,-18,46)
humanInfo.TextWrapped=true
humanInfo.TextColor3=subtle
humanInfo.TextSize=12
local entry=round(make("TextBox",body,{Position=UDim2.fromOffset(2,91),Size=dim(.65,-4,0,38),
    ClearTextOnFocus=false,Text="",PlaceholderText="Route name",TextColor3=white,
    Font=Enum.Font.Gotham,TextSize=14,BackgroundColor3=muted,ClipsDescendants=true}))
local rename=button(body,"Rename",.65,91,.35,function()
    local s=entry.Text:match("^%s*(.-)%s*$")
    if selected and #s>0 and #s<=64 then selected.name=s redraw() else say("Select a route and enter a short name") end
end)
local function shift(by)
    local i=table.find(list,selected)
    if i and list[i+by] then list[i],list[i+by]=list[i+by],list[i] redraw() end
end
local earlier=button(body,"Up",0,135,.2,function() shift(-1) end)
local later=button(body,"Down",.2,135,.25,function() shift(1) end)
local duplicate=button(body,"Copy",.45,135,.25,function()
    if selected then
        local item=table.clone(selected)
        local prefix=selected.name:sub(1,58)
        while #prefix>0 and not utf8.len(prefix) do prefix=prefix:sub(1,-2) end
        item.name=prefix.." copy"
        if item.steps then
            item.steps={}
            for i,n in ipairs(selected.steps) do item.steps[i]=table.clone(n) end
        end
        add(item)
    end
end)
local confirm
local remove=button(body,"Delete",.7,135,.3,function()
    if not selected then return end
    if V.used(selected.id) then say("Used in "..V.used(selected.id).." • remove there first") return end
    if confirm~=selected then
        confirm=selected
        refresh()
        task.delay(3,function() if not disposed then confirm=nil refresh() end end)
        return
    end
    if (current and current.item==selected) or (paused and paused.item==selected) or (pending and pending.item==selected) then stop("Removed route") end
    local i=table.find(list,selected)
    table.remove(list,i)
    if selected==last then last=nil end
    selected=list[i] or list[#list]
    confirm=nil
    redraw()
end)
local quickTween,quickRow=switch(body,"Tween fallback",nil,0,toggleTween)
local showReverse,reverseRow=switch(body,"Reverse playback",nil,0,function()
    if not selected or not selected.steps then return end
    if (current and current.item==selected) or (paused and paused.item==selected) or (pending and pending.item==selected) then
        stop("Direction changed")
    end
    selected.reverse=not selected.reverse
    say(selected.reverse and "Reverse · last point to first" or "Forward · first point to last")
    redraw()
end)
local empty=label(body,"Save your position, pick a target or record a walk.",8,146,-20,56)
empty.TextColor3=subtle
empty.TextWrapped=true
local editOpen=false
local manage=button(body,"Edit",.74,47,.26,function()
    editOpen=not editOpen
    confirm=nil
    redraw()
end)
local count=label(body,"Saved routes",6,49,-104,34)
count.Font=Enum.Font.GothamBold
count.TextSize=12
count.TextColor3=sky
local rows=make("Frame",body,{BackgroundTransparency=1,Position=UDim2.fromOffset(0,165),Size=dim(1,-3,0,0)})
refresh=function()
    showPark(parkour)
    showStand(autoStand)
    showTween(tweenOn)
    quickTween(tweenOn)
    showReverse(selected and selected.reverse)
    showRespawn(auto)
    showHuman(human)
    activity.show()
    pickMode.Text=topPick and "Top of part" or "Surface"
    speedLabel.Text="Speed   "..tweenSpeed.." studs/s"
    speedLabel.TextColor3=tweenOn and white or subtle
    active(pickMode,topPick)
    local busy=current or paused or pending or recording or picking
    local action=(recording or picking) and "Cancel" or busy and "Stop" or "Start"
    if play.Text~=action then
        play.Text=action
        animate(play,{BackgroundColor3=busy and rgb(255,182,166) or accent,TextColor3=ink},.18)
    end
    local canPause=current~=nil or paused~=nil
    pauseButton.Visible=canPause
    pauseButton.Text=paused and (paused.failed and "Retry" or "Resume") or "Pause"
    active(pauseButton,paused~=nil)
    activity.nextButton.Text=current and current.owner.kind=="routine" and "Skip" or canPause and "Next" or "Next route"
    activity.nextButton.Position=dim(canPause and .33 or 0,2,0,0)
    activity.nextButton.Size=dim(canPause and .33 or .5,-4,0,38)
    record.Position=dim(canPause and .66 or .5,2,0,0)
    record.Size=dim(canPause and .34 or .5,-4,0,38)
    record.Text=recording and "Save walk" or canPause and "Record" or "Record walk"
    active(record,recording~=nil)
    picker.Text=picking and "Cancel pick" or "Pick target"
    active(picker,picking)
    modeButton.Text="Playback   ·   "..mode
    showRetry(options.autoRetry)
    showKeep(options.keepTrying)
    delayUI.box.Text=options.delayEnabled and "✓" or ""
    delayUI.box.BackgroundColor3=options.delayEnabled and sky or ink
    delayUI.field.TextColor3=options.delayEnabled and white or subtle
    delayUI.row.BackgroundColor3=options.delayEnabled and selectedBg or muted
    driftLabel.Text="Side drift   "..options.drift.."%"
    hopLabel.Text="Extra jumps   "..options.hop.."%"
    chanceLabel.Text="Detour chance  "..chance.."%"
    chanceLabel.TextColor3=human and white or subtle
    remove.Text=confirm and confirm==selected and "Sure?" or "Delete"
    count.Text="Saved routes  ·  "..#list.." / 60"
    updateMarker()
end
redraw=function()
    rows:ClearAllChildren()
    local editor=selected~=nil and editOpen
    manage.Visible=selected~=nil
    manage.Text=editor and "Done" or "Edit"
    active(manage,editor)
    for _,o in ipairs({entry,rename,earlier,later,duplicate,remove}) do o.Visible=editor end
    empty.Visible=selected==nil
    local y=editor and 181 or 92
    local visible={}
    for i,item in ipairs(list) do
        if item.name:lower():find(V.query,1,true) then table.insert(visible,i) end
    end
    if V.details then V.details.Visible=selected~=nil end
    if V.search then V.search.PlaceholderText="Find  •  "..#visible.." / "..#list end
    empty.Visible=#visible==0
    empty.Text=#list==0 and "Save here, pick a target or record a walk." or "No matching routes"
    local bottom=y+#visible*43+4
    quickRow.Position=UDim2.fromOffset(2,bottom)
    bottom=bottom+48
    reverseRow.Visible=selected~=nil and selected.steps~=nil
    if reverseRow.Visible then reverseRow.Position=UDim2.fromOffset(2,bottom) bottom=bottom+48 end
    rows.Position=UDim2.fromOffset(0,y)
    entry.Text=selected and selected.name or ""
    for n,index in ipairs(visible) do
        local item=list[index]
        local row=button(rows,"   "..index.."    "..item.name..(item.reverse and "   REV" or "")..(item.steps and "  ·  "..#item.steps.." steps" or item.seat and "  ·  Seat" or ""),0,(n-1)*43,.78,function()
            if paused and paused.failed and not paused.item.kind and paused.item~=item then paused=nil end
            selected=item
            V.node=nil
            if V.settings.preview then V.previewPoint(item) else V.restoreCamera() end
            confirm=nil
            redraw()
        end)
        row.TextXAlignment=Enum.TextXAlignment.Left
        row.BackgroundColor3=selected==item and selectedBg or muted
        if item.color then row.TextColor3=V.color(item.color) end
        if selected==item then
            row.BackgroundTransparency=.5
            animate(row,{BackgroundTransparency=0})
            round(make("Frame",row,{BackgroundColor3=V.color(item.color),BorderSizePixel=0,
                Size=UDim2.fromOffset(3,20),Position=UDim2.fromOffset(1,9)}))
        end
        local toggle=button(rows,item.enabled and "On" or "Off",.78,(n-1)*43,.22,function()
            item.enabled=not item.enabled
            if not item.enabled and ((current and (current.item==item or current.item.id==item.id)) or (paused and paused.item==item) or (pending and pending.item==item)) then
                stop("Route disabled")
            end
            redraw()
        end)
        toggle.BackgroundColor3=item.enabled and selectedBg or muted
        toggle.TextColor3=item.enabled and sky or subtle
    end
    rows.Size=dim(1,-3,0,#visible*43)
    body.CanvasSize=UDim2.fromOffset(0,bottom+(empty.Visible and 60 or 4))
    refresh()
end

-- Versioned data boundary. JSON contains only values and stable references.
-- Client file access is optional. Studio users can copy the export text.
function V.initProfiles()
    local http=game:GetService("HttpService")
    local scope=tostring(game.GameId or 0).."-"..tostring(game.PlaceId or 0)
    local path="Heavenly-"..scope.."-"..tostring(player.UserId or 0)
    local settings=table.clone(V.settings)
    local defaults=table.clone(options)
    local enums={
        entry={"Smart","Beginning","Nearest"}, recovery={"Restart route","Resume checkpoint","Next route","Random route","Restart routine","Continue routine"},
        facing={"Saved","Current","Target","Nearby"}, markers={"Selected","Enabled","All","Off"},
    }
    V.enums=enums
    local limits={intensity={0,150},radius={0,12},idleDistance={.5,3},idleChance={0,100},idleJump={0,100},
        scale={70,135},opacity={35,100},duration={.1,3},range={10,5000},alpha={5,100},
        follow={2,60},nearby={1,20},nearMin={2,60},nearMax={2,60},user={0,9e15},delayMax={0,2147483647}}
    local function number(n,a,b)
        assert(type(n)=="number" and n>=a and n<=b,"Number out of range")
        return n
    end
    local function integer(n,a,b)
        assert(number(n,a,b)%1==0,"Expected whole number")
        return n
    end
    local function text(t,len)
        assert(type(t)=="string" and #t>0 and #t<=(len or 64) and not t:find("%c"),"Invalid name")
        return t
    end
    local function flag(v)
        assert(type(v)=="boolean","Invalid switch")
        return v
    end
    local function array(t,max)
        assert(type(t)=="table" and #t<=max,"Invalid list size")
        local n=0
        for k in pairs(t) do integer(k,1,#t) n=n+1 end
        assert(n==#t,"Sparse list")
        return t
    end
    local function vec(t)
        assert(#array(t,3)==3,"Invalid position")
        for _,n in ipairs(t) do number(n,-1e7,1e7) end
        return V.from(t)
    end
    local function time(t)
        assert(spawnState.parse(text(t,32)),"Invalid interval")
        return t
    end
    local function checked(t,base)
        assert(type(t)=="table","Invalid settings")
        local result=table.clone(base)
        for k,d in pairs(base) do
            local v=t[k]
            if v~=nil then
                if type(d)=="boolean" then flag(v)
                elseif enums[k] then assert(table.find(enums[k],v),"Unknown option")
                elseif k=="idleTime" then time(v)
                else local bounds=limits[k] or {0,100} number(v,bounds[1],bounds[2]) end
                result[k]=v
            end
        end
        return result
    end
    local function encodeNode(n)
        return {pos=V.vec(resolve(n) or n.pos),face=V.vec(n.face),view=V.vec(n.view),
            from=V.vec(n.from),jump=n.jump,takeoff=n.takeoff,wait=n.wait,interval=n.interval,
            seated=n.seat~=nil or n.seated or false}
    end
    local function node(n)
        local result={pos=vec(n.pos)}
        for _,k in ipairs({"face","view","from"}) do if n[k] then result[k]=vec(n[k]) end end
        for _,k in ipairs({"jump","takeoff","seated"}) do if n[k]~=nil then result[k]=flag(n[k]) end end
        if n.jump then assert(result.from,"Missing takeoff") end
        if n.wait then result.wait=number(n.wait,0,2147483647) end
        if n.interval then result.interval=time(n.interval) end
        return result
    end
    function V.rebind(n)
        if n.seated and not n.seat then
            local hit=cast(n.pos+up*3,up*(-6))
            local part=hit and hit.Instance
            if part and (part:IsA("Seat") or part:IsA("VehicleSeat")) then n.seat=part end
        end
        return n
    end
    function V.snapshot()
        local rows={}
        for _,r in ipairs(list) do
            local row=r.steps and {steps={}} or encodeNode(r)
            for i,n in ipairs(r.steps or {}) do row.steps[i]=encodeNode(n) end
            row.id,row.name,row.enabled,row.reverse,row.color=r.id,r.name,r.enabled,r.reverse,r.color
            rows[#rows+1]=row
        end
        return {version=2,scope=scope,routes=rows,groups=V.groups,routines=V.routines,serial=V.serial,
            selected=selected and selected.id,mode=mode,auto=auto,delay=delayUI.value,
            options=options,settings=V.settings,human=human,chance=chance,parkour=parkour,
            autoStand=autoStand,tween=tweenOn,speed=tweenSpeed,topPick=topPick,learned=V.learned}
    end
    function V.validate(d)
        assert(d.scope==scope,"Different game or place")
        if d.version==1 then
            -- Legacy route-only JSON with coordinate triples.
            d.version=2
            d.routes=d.routes or d.points
            for i,r in ipairs(array(d.routes,60)) do
                r.id=r.id or ("h"..i)
                if r.enabled==nil then r.enabled=true end
            end
        end
        assert(d.version==2,"Unsupported profile version")
        local x={routes={},groups={},routines={},clock=0,serial=integer(d.serial or 0,0,1e12)}
        local ids={}
        local function identify(t,kind)
            local key=text(t.id)
            assert(not ids[key],"Duplicate identifier")
            ids[key]=kind
            x.serial=math.max(x.serial,integer(tonumber(key:match("^h(%d+)$") or "0"),0,1e12))
            text(t.name)
        end
        for _,r in ipairs(array(d.routes,60)) do
            identify(r,"route")
            local item=r.steps and {steps={}} or node(r)
            if r.steps then
                assert(#array(r.steps,504)>=2 and not r.steps[1].jump,"Invalid recording")
                for i,n in ipairs(r.steps) do item.steps[i]=node(n) end
            end
            item.id,item.name,item.enabled=r.id,r.name,flag(r.enabled)
            if r.reverse~=nil then item.reverse=flag(r.reverse) end
            if r.color then assert(text(r.color,6):match("^%x%x%x%x%x%x$"),"Expected hex color") item.color=r.color end
            table.insert(x.routes,item)
        end
        for _,g in ipairs(array(d.groups or {},40)) do
            identify(g,"group")
            flag(g.shuffle)
            for _,key in ipairs(array(g.items,60)) do assert(ids[key]=="route","Dangling group member") end
            table.insert(x.groups,g)
        end
        for _,r in ipairs(array(d.routines or {},40)) do
            identify(r,"routine")
            assert(r.kind=="routine" and r.enabled==true,"Invalid routine")
            integer(r.count,1,999)
            flag(r.loop)
            for _,s in ipairs(array(r.steps,120)) do
                assert(s.kind=="wait" or s.kind=="follow" or
                    ((s.kind=="route" or s.kind=="group") and ids[s.ref]==s.kind),"Invalid dependency")
                if s.kind=="follow" then integer(s.user,1,9e15) end
                flag(s.enabled)
                if s.reverse~=nil then flag(s.reverse) end
                if s.continuous~=nil then flag(s.continuous) end
                time(s.delay)
                assert(table.find({"Retry","Skip","Stop"},s.failure),"Invalid recovery rule")
            end
            table.insert(x.routines,r)
        end
        x.learned=d.learned or {}
        local count=0
        for key,e in pairs(x.learned) do
            text(key,160)
            count=count+1
            assert(count<=64,"Learning limit exceeded")
            integer(e.attempts,1,1e12)
            integer(e.successes,0,e.attempts)
            x.clock=math.max(x.clock,integer(e.touch,1,1e12))
            local o=e.last
            if e.origin then vec(e.origin) vec(e.goal) end
            if o.velocity then vec(o.velocity) end
            if o.forwardSpeed then number(o.forwardSpeed,-1e6,1e6) end
            if o.acceleration then number(o.acceleration,1,1000) end
            if o.crossing then vec(o.crossing) end
            text(o.result,24)
            for _,k in ipairs({"takeoff","target","closestAt"}) do vec(o[k]) end
            if o.landing then vec(o.landing) end
            for _,k in ipairs({"error","lateral","closest","horizontal","vertical","distance","height","speed","gravity","impulse"}) do number(o[k],-1e8,1e8) end
            if e.best then
                for _,k in ipairs({"advance","side","aim"}) do number(e.best[k],-1,1) end
                number(e.best.runway,0,5)
            end
        end
        x.settings=checked(d.settings or {},settings)
        assert(x.settings.nearMin<=x.settings.nearMax,"Invalid follow range")
        x.options=checked(d.options or {},defaults)
        x.delay=time(d.delay or "2s")
        x.mode=d.mode or "Single"
        assert(table.find({"Single","Random","In order"},x.mode),"Invalid playback")
        x.speed=number(d.speed or 22,6,60)
        x.chance=number(d.chance or 0,0,100)
        for _,k in ipairs({"auto","human","parkour","autoStand","tween","topPick"}) do
            if d[k]~=nil then x[k]=flag(d[k]) else x[k]=k=="parkour" or k=="autoStand" end
        end
        x.selected=V.lookup(x.routes,d.selected) or x.routes[1]
        return x
    end
    local function decode(raw)
        assert(type(raw)=="string" and #raw<=4000000,"Invalid or oversized JSON")
        return http:JSONDecode(raw)
    end
    function V.export()
        local raw=http:JSONEncode(V.snapshot())
        V.validate(decode(raw))
        return raw
    end
    function V.restore(raw)
        local x=V.validate(decode(raw))
        stop("Loading")
        list,selected,last=x.routes,x.selected,nil
        V.serial,V.clock,V.learned=x.serial,x.clock,x.learned
        V.groups,V.routines,V.settings=x.groups,x.routines,x.settings
        V.batch,V.inspect,V.history=nil,nil,{}
        V.lastKey,V.routine,V.group,V.node,V.dirty,V.seq,V.multi,V.traceText=nil,nil,nil,nil,nil,nil,{},nil
        V.query=""
        mode,auto,options,human,chance=x.mode,x.auto,x.options,x.human,x.chance
        parkour,autoStand,tweenOn,tweenSpeed,topPick=x.parkour,x.autoStand,x.tween,x.speed,x.topPick
        delayUI.field.Text,delayUI.value=x.delay,x.delay
        delay,options.delayMax=spawnState.parse(x.delay)
        if V.search then V.search.Text="" end
        if V.applyStyle then V.applyStyle() end
        if not rig() then spawnState.skip=true end
        redraw()
    end
    local db={version=2,scope=scope,profiles={},serial=0}
    V.db=db
    V.storage="Session only • use Export"
    local persistent=type(readfile)=="function" and type(writefile)=="function" and type(isfile)=="function"
    local function verify(raw)
        local t=decode(raw)
        assert(t.scope==scope and t.version==2,"Wrong catalog")
        integer(t.serial,0,1e12)
        local seen={}
        for _,p in ipairs(array(t.profiles,20)) do
            text(p.id) text(p.name,40)
            assert(not seen[p.id] and not seen[p.name:lower().."/"],"Duplicate profile")
            seen[p.id],seen[p.name:lower().."/"]=true,true
            V.validate(decode(p.data))
        end
        assert(not t.auto or V.lookup(t.profiles,t.auto),"Missing autoload")
        if t.loose then V.validate({version=2,scope=scope,routes={},learned=t.loose}) end
        return t
    end
    local file=path..".json"
    local backup=path..".bak.json"
    local baseline
    function V.boot()
        if not persistent then return end
        local found=false
        for _,name in ipairs({file,backup}) do
            local ok,exists=pcall(isfile,name)
            if not ok or exists then
                found=true
                local good,result,raw=pcall(function()
                    local bytes=readfile(name)
                    return verify(bytes),bytes
                end)
                if good then
                    db,V.db,baseline=result,result,raw
                    V.storage=name==file and "On device" or "Recovered backup"
                    local p=V.lookup(db.profiles,db.auto)
                    if p then
                        V.restore(p.data)
                        V.active,V.profile=p.id,p.id
                        say("Loaded "..p.name.." • tap Start")
                    elseif db.loose then
                        V.learned=db.loose
                        for _,e in pairs(V.learned) do V.clock=math.max(V.clock,e.touch) end
                    end
                    return
                end
            end
        end
        if found then
            persistent=false
            V.storage="Unreadable files • session only"
            say(V.storage)
        else V.storage="On device" end
    end
    -- Verify both the JSON and a byte-for-byte reread. Never overwrite
    -- the previous good backup with a damaged primary file.
    local function transaction(change)
        assert(not V.writing,"Save in progress")
        V.writing=true
        local ok,result=pcall(function()
            local nextDB=decode(http:JSONEncode(db))
            change(nextDB)
            local bytes=http:JSONEncode(nextDB)
            verify(bytes)
            if persistent then
                if baseline then
                    writefile(backup,baseline)
                    assert(readfile(backup)==baseline,"Backup failed")
                end
                if not baseline then
                    writefile(backup,bytes)
                    assert(readfile(backup)==bytes,"Initial backup failed")
                end
                writefile(file,bytes)
                assert(readfile(file)==bytes,"Write did not verify")
                baseline=bytes
                V.storage="On device"
            end
            db,V.db=nextDB,nextDB
        end)
        V.writing=false
        if not ok then error(result,0) end
    end
    function V.flush()
        if not V.dirty or V.writing then return end
        if not V.active and not persistent then V.dirty=nil return end
        local touch=V.clock
        transaction(function(t)
            local p=V.lookup(t.profiles,V.active)
            if p then
                local data=decode(p.data)
                data.learned=V.learned
                p.data=http:JSONEncode(data)
            else t.loose=V.learned end
        end)
        V.dirty=touch~=V.clock and os.clock() or nil
    end
    function V.profileAction(action,name,raw)
        V.flush()
        local key=V.profile
        local chosen=V.lookup(db.profiles,key)
        if action=="Load" then
            assert(chosen,"Select a profile")
            V.restore(chosen.data)
            V.active=key
            say("Loaded "..chosen.name.." • tap Start")
            return
        end
        if action=="Import" then V.validate(decode(raw)) end
        name=(name or ""):match("^%s*(.-)%s*$")
        transaction(function(t)
            local p=V.lookup(t.profiles,key)
            if action=="Create" or action=="Duplicate" or action=="Save as" or action=="Import" then
                text(name,40)
                t.serial=t.serial+1
                key="p"..t.serial
                local bytes
                if action=="Duplicate" then bytes=assert(p,"Select a profile").data
                elseif action=="Import" then bytes=raw
                elseif action=="Create" then bytes=http:JSONEncode({scope=scope,version=2,routes={}})
                else bytes=V.export() end
                table.insert(t.profiles,{id=key,name=name,data=bytes})
            elseif action=="Disable autoload" then t.auto=nil
            else
                assert(p,"Select a profile")
                if action=="Update" then p.data=V.export()
                elseif action=="Rename" then p.name=text(name,40)
                elseif action=="Autoload" then t.auto=p.id
                elseif action=="Delete" then
                    table.remove(t.profiles,table.find(t.profiles,p))
                    if key==t.auto then t.auto=nil end
                    key=nil
                else error("Unknown action") end
            end
        end)
        if action=="Update" or action=="Save as" then V.active=key end
        if not V.lookup(db.profiles,V.active) then V.active=nil end
        V.profile=key
        say(action.." • "..V.storage)
    end
end
V.initProfiles()

-- Camera ownership is temporary and separate from movement ownership.
function V.restoreCamera()
    local d=V.camera
    if not d then return end
    V.camera=nil
    if d.tween then d.tween:Cancel() d.tween:Destroy() end
    local c=d.camera
    pcall(function()
        c.CFrame=d.frame
        if d.subject and d.subject.Parent then c.CameraSubject=d.subject end
        c.CameraType=d.kind
    end)
    V.returnButton.Visible=false
end
function V.previewPoint(item,at)
    V.restoreCamera()
    local c=workspace.CurrentCamera
    local pos=at or resolve(item)
    if not pos or not c or not c.CFrame or not CFrame.lookAt then say("Camera unavailable") return end
    local dir=item.view or item.face or c.CFrame.LookVector
    local focus=pos+up*1.2
    local delta=dir*(-13)+up*6
    local wall=cast(focus,delta)
    local eye=wall and wall.Position-delta.Unit*.6 or focus+delta
    local d={camera=c,kind=c.CameraType,subject=c.CameraSubject,frame=c.CFrame,
        at=pos,deadline=os.clock()+6+V.settings.duration}
    V.camera=d
    V.returnButton.Visible=true
    c.CameraType=Enum.CameraType.Scriptable
    local goal=CFrame.lookAt(eye,focus)
    if V.settings.reduced then c.CFrame=goal
    else
        d.tween=TweenService:Create(c,TweenInfo.new(V.settings.duration,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),{CFrame=goal})
        d.tween:Play()
    end
end
function V.color(hex)
    if not hex then return sky end
    return rgb(tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16))
end
-- Refresh targets at 5 Hz. Reproject into a small reusable pool as the
-- camera moves. No physics parts are created for checkpoint trails.
function V.targets()
    local s=V.settings
    local source={}
    local _,root=rig()
    local function push(p,text,color,link)
        if p and #source<96 then
            local d=root and (root.Position-p).Magnitude or 0
            source[#source+1]={p=p,label=text..(s.distances and "  "..math.floor(d).." st" or ""),
                color=color,link=link,show=d<=s.range}
        end
    end
    if V.camera then push(V.camera.at,"Preview",sky) source[1].show=true end
    if s.debug and current then
        local run=current
        local path=run.plan or {}
        for i=run.planIndex or 1,math.min(#path,(run.planIndex or 1)+10) do
            local n=path[i]
            push(n.p,n.jump and "Land" or n.takeoff and "Lift" or "Walk",
                n.jump and rgb(116,244,199) or rgb(255,209,118),i~=(run.planIndex or 1))
        end
        if #path==0 and run.contact then
            push(run.contact[1],"Lift",rgb(255,209,118))
            push(run.contact[2],"Land",rgb(116,244,199),true)
        end
    end
    if s.markers~="Off" then
        local linked=false
        for _,item in ipairs(list) do
            if s.markers=="All" or s.markers=="Enabled" and item.enabled or s.markers=="Selected" and item==selected then
                push(resolve(item),s.names and item.name or "",V.color(item.color),linked and s.lines)
                linked=true
            end
        end
        if s.numbers and selected and selected.steps then
            local first=math.max(1,(current and current.index or V.node or 1)-5)
            local path=playback(selected)
            for i=first,math.min(first+29,#path) do
                push(path[i].pos,tostring(i),V.color(selected.color),s.lines and i~=first)
            end
        end
    end
    V.source=source
end
function V.project(dt)
    V.drawClock=(V.drawClock or 0)+dt
    if V.drawClock<.04 then return end
    V.drawClock=0
    local c=workspace.CurrentCamera
    if not c or not c.WorldToScreenPoint or not V.source then return end
    local s=V.settings
    local w,h=gui.AbsoluteSize.X,gui.AbsoluteSize.Y
    if w<150 or h<80 then return end
    local prev
    local used={}
    for i=1,math.max(#V.pool,#V.source) do
        local t=V.source[i]
        if not V.pool[i] then
            local tag=label(V.overlay,"",0,0,0,22)
            tag.Size=UDim2.fromOffset(140,22)
            tag.TextXAlignment=Enum.TextXAlignment.Center
            tag.TextStrokeTransparency=.35
            tag.TextSize=12
            local line=make("Frame",V.overlay,{BorderSizePixel=0,Visible=false})
            V.pool[i]={tag=tag,line=line}
        end
        local tag,line=V.pool[i].tag,V.pool[i].line
        tag.Visible,line.Visible=false,false
        local screen,on
        if t and t.show then
            screen,on=c:WorldToScreenPoint(t.p+up*.8)
            local x,y=screen.X,screen.Y
            local prefix="◆ "
            if not on and s.arrows then
                local dx,dy=x-w*.5,y-h*.5
                if screen.Z<=0 then dx,dy=-dx,-dy end
                local k=math.max(math.abs(dx)/(w*.5-72),math.abs(dy)/(h*.5-18),.001)
                x,y=w*.5+dx/k,h*.5+dy/k
                prefix=math.abs(dx)>math.abs(dy) and (dx>0 and "→ " or "← ") or (dy>0 and "↓ " or "↑ ")
            end
            if on or s.arrows then
                tag.Text=prefix..t.label
                tag.TextColor3=t.color
                tag.TextTransparency=1-s.alpha*.01
                tag.TextStrokeTransparency=1-s.alpha*.007
                tag.Position=UDim2.fromOffset(math.clamp(x-70,0,w-140),math.clamp(y-11,0,h-22))
                -- Limit overlapping edge labels on small screens.
                local slot=math.floor((x+44)/88).."/"..math.floor((y+11)/22)
                tag.Visible=not used[slot]
                used[slot]=true
            end
            if on and t.link and prev then
                local dx,dy=x-prev.X,y-prev.Y
                local length=math.sqrt(dx*dx+dy*dy)
                line.Size=UDim2.fromOffset(length,2)
                line.Position=UDim2.fromOffset((x+prev.X-length)*.5,(y+prev.Y)*.5)
                line.Rotation=math.deg(math.atan2(dy,dx))
                line.BackgroundColor3=t.color
                line.BackgroundTransparency=1-s.alpha*.006
                line.Visible=true
            end
        end
        prev=on and screen
    end
end
function V.tick()
    if V.camera and (V.camera.camera~=workspace.CurrentCamera or os.clock()>=V.camera.deadline or not rig()) then V.restoreCamera() end
    V.targets()
    if V.live and V.extra.Visible and not folded then V.live() end
end
function V.clear()
    V.restoreCamera()
    V.pool,V.source={},nil
end
function V.applyStyle()
    panel.BackgroundTransparency=1-V.settings.opacity*.01
    tint.BackgroundTransparency=1-V.settings.opacity*.0088
    resize()
end

-- The workspace pages are built on demand. The header and movement controls
-- remain fixed while the page scrolls independently, including in landscape.
function V.initUI()
    V.pool,V.multi={},{}
    V.returnButton=button(gui,"Return to character",0,5,1,V.restoreCamera)
    V.returnButton.Size=UDim2.fromOffset(172,38)
    V.returnButton.Position=dim(.5,-86,1,-46)
    V.returnButton.Visible=false
    V.returnButton.ZIndex=12
    V.search=round(make("TextBox",body,{Position=dim(0,2,0,47),Size=dim(.47,-4,0,38),
        PlaceholderText="Find a route",Text="",ClearTextOnFocus=false,TextColor3=white,Font=Enum.Font.Gotham,
        TextSize=13,BackgroundColor3=ink,ClipsDescendants=true}))
    outline(V.search,.72)
    listen(V.search:GetPropertyChangedSignal("Text"),function()
        V.query=V.search.Text:lower()
        body.CanvasPosition=Vector2.new(0,0)
        redraw()
    end)
    count.Visible=false
    V.details=button(body,"Details",.47,47,.27,function() V.open("Editor") end)
    V.details.TextColor3=sky
    V.hint=button(prefs,"Advanced movement   ›",0,550,1,function() V.open("Variation") end)
    prefs.CanvasSize=UDim2.fromOffset(0,598)
    V.policy=button(recovery,"Recovery policy   ›",0,417,1,function() V.open("Recovery") end)
    recovery.CanvasSize=UDim2.fromOffset(0,464)
    local page=V.extra
    local y=0
    local function invoke(fn)
        local ok,err=pcall(fn)
        if not ok then say(tostring(err):match("[^:]+$") or "Could not finish") end
    end
    local function row(...)
        local cells={...}
        local n=#cells
        for i,v in ipairs(cells) do
            local b=button(page,v[1],(i-1)/n,y,1/n,function() invoke(v[2]) end)
            if v[3] then active(b,true) end
            if v[4] then b.TextColor3=rgb(255,179,170) end
        end
        y=y+44
    end
    local function title(text)
        heading(text:upper(),y,page)
        y=y+29
    end
    local function note(text,h)
        local l=label(page,text,7,y,-14,h or 34)
        l.TextColor3=subtle
        l.TextSize=12
        l.TextWrapped=true
        l.TextTruncate=Enum.TextTruncate.None
        y=y+(h or 34)+4
        return l
    end
    local function field(placeholder,value,onChange,large)
        local height=large and 85 or 38
        local t=round(make("TextBox",page,{Position=UDim2.fromOffset(3,y),Size=dim(1,-8,0,height),
            Text=tostring(value or ""),TextColor3=white,PlaceholderText=placeholder,TextSize=13,Font=Enum.Font.Gotham,
            BackgroundColor3=ink,ClearTextOnFocus=false,ClipsDescendants=true,MultiLine=large or false,
            TextWrapped=large or false}))
        outline(t,.66)
        if onChange then t.FocusLost:Connect(function() invoke(function() onChange(t.Text) end) end) end
        y=y+height+7
        return t
    end
    local function toggle(text,obj,k,fn)
        local show
        show=switch(page,text,nil,y,function()
            invoke(function()
                obj[k]=not obj[k]
                show(obj[k])
                if fn then fn() end
            end)
        end)
        show(obj[k])
        y=y+48
    end
    local function cycle(titleText,obj,k,choices,fn)
        local b
        b=button(page,"",0,y,1,function()
            local i=table.find(choices,obj[k]) or 0
            obj[k]=choices[i%#choices+1]
            b.Text=titleText.."   ·   "..obj[k].."   ›"
            if fn then fn() end
        end)
        b.Text=titleText.."   ·   "..obj[k].."   ›"
        b.TextColor3=sky
        y=y+44
    end
    local function step(text,t,k,lo,hi,inc,after)
        local l=label(page,"",7,y,-122,38)
        l.TextSize=13
        local function adjust(d)
            t[k]=math.clamp(math.floor((t[k]+d*inc)*100+.5)/100,lo,hi)
            l.Text=text.."   "..t[k]
            if after and d~=0 then after() end
        end
        adjust(0)
        button(page,"−",.66,y,.17,function() adjust(-1) end)
        button(page,"+",.83,y,.17,function() adjust(1) end)
        y=y+44
    end
    local function again() V.paint(true) end
    local function confirmAction(key,fn)
        return function()
            if V.confirm==key and V.untilTime>os.clock() then
                V.confirm=nil
                fn()
            else
                V.confirm,V.untilTime=key,os.clock()+4
                say("Tap again to confirm • "..key)
            end
        end
    end
    local function checkInterval(t)
        assert(#t<=32 and spawnState.parse(t),"Use 5s or 20s-2m • smaller first")
        return t
    end
    local function match(name)
        return name:lower():find((V.filter or ""):lower(),1,true)
    end
    local function search()
        field("Search • press Enter to filter",V.filter,function(t)
            if t~=(V.filter or "") then V.filter=t V.paint() end
        end)
    end
    local function showPage(p) return function() V.open(p) end end
    local function showTab(i)
        for k,v in ipairs(tabs) do
            v.page.Visible=k==i
            v.line.Visible=k==i
            v.button.BackgroundTransparency=k==i and 0 or .66
            v.button.BackgroundColor3=k==i and selectedBg or muted
            v.button.TextColor3=k==i and sky or subtle
        end
    end
    function V.open(p)
        if V.page~=p then V.multi={} end
        V.page=p
        V.filter=nil
        V.confirm=nil
        showTab(4)
        V.paint()
    end
    local function home()
        local activeProfile=V.lookup(V.db.profiles,V.active)
        title("Library   •   "..#list.." saved")
        row({"Edit selected",showPage("Editor")},{"Map & camera",showPage("Map")})
        row({"Profiles",showPage("Profiles"),true},{"Groups",showPage("Groups")})
        title("Automation")
        row({"Routines",showPage("Routines"),true},{"Follow",showPage("Follow")})
        row({"Human Mode",showPage("Variation")},{"Recovery",showPage("Recovery")})
        title("Workspace")
        row({"Appearance",showPage("Appearance")},{"Diagnostics",showPage("Diagnostics")})
        note((activeProfile and activeProfile.name or "Unsaved workspace").."  •  "..V.storage)
    end
    local function profiles()
        local p=V.lookup(V.db.profiles,V.profile)
        local a=V.lookup(V.db.profiles,V.active)
        title("Active   •   "..(a and a.name or "Unsaved"))
        note(V.storage.."\nLoad restores settings. Tap Start to move.",42)
        for _,v in ipairs(V.db.profiles) do
            row({(v.id==V.db.auto and "★   " or "")..v.name,function()
                V.profile=v.id V.profileName=v.name again()
            end,p==v})
        end
        local box=field("New profile name",V.profileName or (p and p.name))
        local function action(name)
            return function()
                V.profileAction(name,box.Text,V.raw)
                V.profileName=nil
                if name=="Import" then V.raw=nil end
                again()
            end
        end
        row({"Create blank",action("Create")},{"Save as",action("Save as"),true})
        if p then
            title("Selected   •   "..p.name)
            row({"Load",confirmAction("Load "..p.name,action("Load")),true},
                {"Update",confirmAction("Update "..p.name,action("Update"))})
            row({"Rename",action("Rename")},{"Duplicate",action("Duplicate")},{"Delete",confirmAction("Delete "..p.name,action("Delete")),false,true})
            row({"Autoload",action("Autoload"),p.id==V.db.auto},{"Disable autoload",action("Disable autoload")})
        end
        title("Transfer this workspace")
        note("Copy the export or paste JSON and enter a new name above.",38)
        local raw=field("Profile JSON",V.raw,nil,true)
        row({"Export",function() V.raw=V.export() raw.Text=V.raw say("Select and copy the JSON") end},
            {"Import",function() V.raw=raw.Text action("Import")() end})
    end
    local function editor()
        local item=selected
        if not item then note("Select a point or recording on Routes.") return end
        title(item.name)
        local path=item.steps
        local i=math.clamp(V.node or 1,1,path and #path or 1)
        local n=path and path[i] or item
        local function edit()
            assert(not (current or pending or paused or recording),"Stop before editing")
            assert(selected==item,"Selection changed")
        end
        if path then
            row({"‹ Prev",function() V.node=math.max(1,i-1) again() end},
                {i.." / "..#path,function() V.node=1 again() end},
                {"Next ›",function() V.node=math.min(#path,i+1) again() end})
            field("Jump to checkpoint",i,function(t)
                local k=tonumber(t)
                assert(k and path[k],"Invalid checkpoint")
                if k~=i then V.node=k again() end
            end)
        end
        local p=resolve(n) or n.pos
        local function put(q)
            edit()
            n.pos,n.part,n.offset,n.seat,n.seated=q,nil,nil,nil,nil
            if path and path[i+1] and path[i+1].jump then path[i+1].from=q end
            if not path then V.capture(item) end
            redraw() again()
        end
        title("Position   •   X, Y, Z")
        local coords=field("X, Y, Z",string.format("%.3f, %.3f, %.3f",p.X,p.Y,p.Z))
        row({"Apply XYZ",function()
            local values={}
            for part in coords.Text:gmatch("[^,%s]+") do
                local num=tonumber(part)
                assert(num and math.abs(num)<=1e7,"Invalid coordinate")
                table.insert(values,num)
            end
            assert(#values==3,"Enter exactly three coordinates")
            put(V.from(values))
        end,true},{"Use here",function()
            local h,r=rig()
            assert(h and grounded(h),"Stand on solid ground")
            put(feet(r))
        end},{"Preview",function() V.previewPoint(item,p) end})
        if path then
            title("Incoming movement")
            if i>1 then
                row({n.jump and "Jump from previous" or "Walk from previous",function()
                    edit()
                    n.jump=not n.jump
                    n.from=n.jump and path[i-1].pos or nil
                    path[i-1].takeoff=n.jump
                    again()
                end,n.jump})
            end
            note("Wait after landing • 5s, 20s-2m or 0s")
            field("Wait",n.interval or (n.wait and math.ceil(n.wait).."s") or "0s",function(t)
                edit()
                local val=checkInterval(t)
                n.wait=nil
                n.interval=val~="0s" and val or nil
            end)
            local function change(a,b,insert)
                edit()
                assert(#path-(b-a+1)>=2 or insert,"Keep at least two checkpoints")
                if insert then
                    assert(#path<500,"Recording full")
                    local h,r=rig()
                    assert(h and grounded(h),"Stand on solid ground")
                    table.insert(path,i+1,{pos=feet(r)})
                    V.node=i+1
                else
                    for k=b,a,-1 do table.remove(path,k) end
                    V.node=math.min(a,#path)
                end
                path[1].jump,path[1].from=nil,nil
                for k,v in ipairs(path) do
                    v.takeoff=path[k+1] and path[k+1].jump or nil
                    if v.jump and (k==a or insert and k==i+2) then v.from=path[k-1].pos end
                end
                redraw() again()
            end
            row({"Insert here after",function() change(i+1,i,true) end},
                {"Delete point",confirmAction("Delete checkpoint",function() change(i,i) end),false,true})
            row({"Trim before",confirmAction("Trim start",function() change(1,i-1) V.node=1 again() end)},
                {"Trim after",confirmAction("Trim end",function() change(i+1,#path) end)})
            cycle("Playback entry",V.settings,"entry",V.enums.entry)
        else
            toggle("Capture camera when saving",V.settings,"captureCamera")
            row({"Save facing now",function() edit() V.capture(item) say("Facing saved") end},
                {"Clear facing",function() edit() item.face,item.view=nil,nil say("Facing removed") end})
            cycle("Arrival direction",V.settings,"facing",V.enums.facing)
        end
        title("Marker color   •   hex")
        local hex=field("86DAFF",item.color or "86DAFF")
        row({"Apply color",function()
            local value=hex.Text:gsub("^#","")
            assert(value:match("^%x%x%x%x%x%x$"),"Use six hex digits")
            item.color=value redraw() say("Color changed")
        end},{"Return",function() showTab(1) end})
    end
    local function sequences(isGroup)
        local items=isGroup and V.groups or V.routines
        local k=isGroup and "group" or "routine"
        local activeItem=V.lookup(items,V[k])
        local function editable()
            assert(not (current or pending or paused or recording),"Stop before editing")
            V.batch=nil
        end
        search()
        for _,x in ipairs(items) do
            if match(x.name) then
                row({x.name,function()
                    V[k],V.seq,V.multi,V.filter=x.id,nil,{},nil
                    V.paint()
                end,x==activeItem})
            end
        end
        local name=field("Name for new "..k,activeItem and activeItem.name)
        local function clean()
            local t=name.Text:match("^%s*(.-)%s*$")
            assert(#t>0 and #t<=64 and not t:find("%c"),"Enter 1 to 64 characters")
            return t
        end
        row({"New",function()
            editable()
            assert(#items<40,"Limit reached")
            local x={id=V.uid(),name=clean()}
            if isGroup then x.shuffle=false x.items={}
            else x.kind,x.enabled,x.steps,x.count,x.loop="routine",true,{},1,false end
            items[#items+1]=x
            V[k],V.seq,V.multi,V.filter=x.id,nil,{},nil
            V.paint()
        end,true},{"Rename",function()
            editable()
            assert(activeItem,"Select a "..k)
            activeItem.name=clean() again()
        end},{"Delete",confirmAction("Delete "..k,function()
            editable()
            assert(activeItem,"Select a "..k)
            assert(not V.used(activeItem.id),"Remove from routines first")
            table.remove(items,table.find(items,activeItem))
            V[k],V.seq,V.multi=nil,nil,{}
            V.paint()
        end),false,true})
        if not activeItem then return end
        local seq=activeItem.items or activeItem.steps
        local function append(s)
            editable()
            assert(#seq<(isGroup and 60 or 120),"Sequence full")
            if isGroup then
                assert(not table.find(seq,s.ref),"Already in group")
                seq[#seq+1]=s.ref
            else
                s.enabled,s.failure,s.delay=true,"Retry",s.delay or "0s"
                seq[#seq+1]=s
            end
            V.seq=#seq
        end
        if isGroup then
            toggle("Shuffle inside group",activeItem,"shuffle")
            note("Add this group in Routines. Its own order wins.")
        else
            row({"Start routine",function() start(activeItem) end,true},{"Groups",showPage("Groups")})
            step("Repeats",activeItem,"count",1,999,1)
            toggle("Loop continuously",activeItem,"loop")
            local l=note("Start to see the active step.")
            V.live=function()
                if current and current.owner==activeItem then
                    l.Text="Pass "..current.pass.."  •  "..current.cursor.." / "..#(current.queue or {}).."  •  "..(current.item.name or "")
                elseif paused and paused.item==activeItem then l.Text="Paused at step "..paused.cursor
                else l.Text="Start to see the active step." end
            end
        end
        title("Sequence   •   "..#seq)
        for i,s in ipairs(seq) do
            local route=V.lookup(list,isGroup and s or s.ref)
            local g=not isGroup and V.lookup(V.groups,s.ref)
            local desc=route and route.name or g and ("Group • "..g.name) or
                (s.kind=="wait" and "Wait "..s.delay or "Follow "..tostring(s.user))
            if not isGroup then
                if s.reverse then desc=desc.."  REV" end
                if not s.enabled then desc="Off • "..desc end
            end
            row({i.."   "..desc,function() V.seq=i again() end,V.seq==i})
            if V.seq==i then
                local function move(d)
                    editable()
                    if seq[i+d] then seq[i],seq[i+d]=seq[i+d],seq[i] V.seq=i+d again() end
                end
                row({"Up",function() move(-1) end},{"Down",function() move(1) end},
                    {"Remove",confirmAction("Remove step",function()
                        editable() table.remove(seq,i) V.seq=nil again()
                    end),false,true})
                if not isGroup then
                    row({s.enabled and "Enabled" or "Disabled",function() editable() s.enabled=not s.enabled again() end,s.enabled},
                        {"Duplicate",function()
                            editable()
                            assert(#seq<120,"Sequence full")
                            table.insert(seq,i+1,table.clone(s)) V.seq=i+1 again()
                        end})
                    if route and route.steps then
                        if s.reverse==nil then s.reverse=route.reverse or false end
                        toggle("Play in reverse",s,"reverse")
                    end
                    if s.kind=="follow" then toggle("Follow until skipped",s,"continuous") end
                    cycle("On failure",s,"failure",{"Retry","Skip","Stop"})
                    note("Wait • 5s or 5s-15s")
                    field("Delay",s.delay,function(t) editable() s.delay=checkInterval(t) end)
                end
            end
        end
        if not isGroup then
            row({"Add wait",function() append({kind="wait",delay="5s-15s"}) again() end},
                {"Add follow",function()
                    assert(V.settings.user>0,"Pick someone in Follow first")
                    append({kind="follow",user=V.settings.user}) again()
                end})
            for _,g in ipairs(V.groups) do
                if match(g.name) then row({"+ Group   •   "..g.name,function() append({kind="group",ref=g.id}) again() end}) end
            end
        end
        title("Select routes   •   tap in desired order")
        for _,item in ipairs(list) do
            if match(item.name) then
                local j=table.find(V.multi,item.id)
                row({(j and j.."   " or "+   ")..item.name,function()
                    if j then table.remove(V.multi,j) else V.multi[#V.multi+1]=item.id end
                    again()
                end,j~=nil})
            end
        end
        row({"Add selected  •  "..#V.multi,function()
            assert(#seq+#V.multi<=(isGroup and 60 or 120),"Too many steps")
            for _,key in ipairs(V.multi) do
                if V.lookup(list,key) and not (isGroup and table.find(seq,key)) then append({kind="route",ref=key}) end
            end
            V.multi={} again()
        end,true},{"Clear",function() V.multi={} again() end})
    end
    local function follow()
        local s=V.settings
        local target=V.findPlayer(s.user)
        local function go(continuous)
            return function()
                assert(target and V.findPlayer(s.user)==target,"Choose a player here")
                start({kind="follow",name="Follow "..target.Name,user=s.user,enabled=true,continuous=continuous})
            end
        end
        title(target and ("@"..target.Name) or "Select a player below")
        row({"Follow once",go(false),true},{"Continuous",go(true)})
        note("Use Stop in the header to end following.")
        step("Distance",s,"follow",2,60,1)
        step("Nearby tolerance",s,"nearby",1,20,1)
        toggle("Random distance per start",s,"varied")
        step("Minimum",s,"nearMin",2,60,1,function() s.nearMax=math.max(s.nearMin,s.nearMax) again() end)
        step("Maximum",s,"nearMax",2,60,1,function() s.nearMin=math.min(s.nearMin,s.nearMax) again() end)
        title("This server")
        toggle("Friends only",s,"friends",again)
        search()
        row({"Refresh players",again})
        local generation=V.generation
        local count=0
        for _,p in ipairs(Players:GetPlayers()) do
            if p~=player and match(p.Name.." "..p.DisplayName) then
                local ok,isFriend=pcall(function() return not s.friends or player:IsFriendsWith(p.UserId) end)
                if disposed or generation~=V.generation then return end
                if ok and isFriend then
                    count=count+1
                    local uid=p.UserId
                    local b=button(page,"            "..p.DisplayName.."   @"..p.Name,0,y,1,function() s.user=uid again() end)
                    b.TextXAlignment=Enum.TextXAlignment.Left
                    active(b,s.user==uid)
                    make("ImageLabel",b,{Image="rbxthumb://type=AvatarHeadShot&id="..uid.."&w=48&h=48",
                        BackgroundTransparency=1,Size=UDim2.fromOffset(34,34),Position=UDim2.fromOffset(3,2)})
                    y=y+44
                end
            end
        end
        if count==0 then note("No matches. Try clearing the search or friend filter.") end
    end
    local function diagnostics()
        local s=V.settings
        toggle("Show planned steps on map",s,"debug")
        local l=note("",194)
        l.TextSize=13
        l.TextYAlignment=Enum.TextYAlignment.Top
        V.live=function()
            local r=current or {}
            local a=V.lookup(V.db.profiles,V.active)
            local e=V.learned[V.inspect or V.lastKey]
            local o=e and e.last
            l.Text=table.concat({
                "Profile   "..(a and a.name or "Workspace"),
                "Goal   "..(r.label or status.Text),
                "Phase   "..(r.phase or "Ready").."   •   Step "..(r.index or "–"),
                "Surfaces   "..(r.islandCount or "–").."   •   Retry "..(r.retries or 0),
                string.format("Gap   %.2f   •   Reach   %.2f",r.closestGap or (o and o.distance) or 0,r.reach or 0),
                r.failure or r.parkourIssue or r.probeIssue or "No failure",
                r.adjustment or "Default approach",
                o and string.format("%s   •   %.2f closest   •   %d / %d landed",o.result,o.closest,e.successes,e.attempts) or "No observed jumps",
                o and string.format("Travel   %.1f horizontal   %+.1f vertical",o.horizontal,o.vertical) or "",
                "Drifts "..activity.drift.."   •   Hops "..activity.hop.."   •   "..humanStatus,
            },"\n")
        end
        row({"Latest",function() V.inspect=nil again() end},
            {"Reset learning",confirmAction("Reset learning",function()
                V.learned,V.lastKey,V.inspect,V.dirty={},nil,nil,os.clock()
                V.history,V.traceText={},nil
                V.flush() again()
            end),false,true})
        row({"Show trace JSON",function()
            V.traceText=V.trace() again()
        end},{"Clear trace",function() V.traceText=nil V.history={} again() end})
        if V.traceText then field("Trace",V.traceText,nil,true) end
        title("Recent transitions")
        local logs={}
        for key,e in pairs(V.learned) do logs[#logs+1]={key=key,e=e} end
        table.sort(logs,function(a,b) return a.e.touch>b.e.touch end)
        for _,v in ipairs(logs) do
            local o=v.e.last
            row({string.format("%.1f → %.1f  •  %s  •  %d tries",o.takeoff[1],o.target[1],o.result,v.e.attempts),
                function() V.inspect=v.key again() end,V.inspect==v.key})
            if V.inspect==v.key then
                local function pos(t) return t and string.format("%.2f  %.2f  %.2f",t[1],t[2],t[3]) or "No contact" end
                note("Lift  "..pos(o.takeoff).."\nAim  "..pos(o.target).."\nLand  "..pos(o.landing).."\nClosest  "..pos(o.closestAt),78)
            end
        end
    end
    function V.paint(keep)
        V.generation=(V.generation or 0)+1
        local generation=V.generation
        V.live=nil
        page:ClearAllChildren()
        if not keep and Vector2 then page.CanvasPosition=Vector2.new(0,0) end
        y=2
        local p,s=V.page,V.settings
        if p~="Menu" then
            local back=button(page,"‹  Menu",0,y,.3,showPage("Menu"))
            back.TextColor3=sky
            local name=label(page,p,112,y,-115,38)
            name.Font=Enum.Font.GothamBold name.TextSize=17
            y=y+46
        end
        if p=="Menu" then home()
        elseif p=="Profiles" then profiles()
        elseif p=="Editor" then editor()
        elseif p=="Follow" then follow()
        elseif p=="Routines" or p=="Groups" then sequences(p=="Groups")
        elseif p=="Diagnostics" then diagnostics()
        elseif p=="Appearance" then
            step("UI scale %",s,"scale",70,135,5,V.applyStyle)
            step("Opacity %",s,"opacity",35,100,5,V.applyStyle)
            toggle("Reduced motion",s,"reduced")
            row({"Reset layout",function() s.scale,s.opacity=100,96 V.applyStyle() resize(12,16,true) again() end})
        elseif p=="Map" then
            cycle("Show",s,"markers",V.enums.markers)
            toggle("Names",s,"names")
            toggle("Distances",s,"distances")
            toggle("Direction arrows",s,"arrows")
            toggle("Connecting lines",s,"lines")
            toggle("Checkpoint numbers",s,"numbers")
            step("Marker opacity %",s,"alpha",5,100,5)
            step("Range",s,"range",10,5000,50)
            title("Camera")
            toggle("Preview selection",s,"preview")
            toggle("Save camera direction",s,"captureCamera")
            step("Duration • seconds",s,"duration",.1,3,.1)
            row({"Preview",function() assert(selected,"Choose a route") V.previewPoint(selected) end},{"Return",V.restoreCamera})
        elseif p=="Variation" then
            row({human and "Human Mode   •   On" or "Human Mode   •   Off",function() human=not human refresh() again() end,human})
            step("Drift strength %",s,"intensity",0,150,10)
            step("Arrival radius",s,"radius",0,12,.5)
            cycle("Facing",s,"facing",V.enums.facing)
            title("After arrival")
            toggle("Idle until stopped",s,"idle")
            note("Point runs only • intervals accept 8s-1m")
            field("8s-22s",s.idleTime,function(t) s.idleTime=checkInterval(t) end)
            step("Step length",s,"idleDistance",.5,3,.25)
            step("Chance %",s,"idleChance",0,100,5)
            step("Forward hop %",s,"idleJump",0,100,5)
            local l=note("",44)
            V.live=function() l.Text=humanStatus end
        elseif p=="Recovery" then
            cycle("After death",s,"recovery",V.enums.recovery)
            cycle("Recording entry",s,"entry",V.enums.entry)
            note("Smart tries the start first, then a reachable checkpoint. Nearest checks nearby contacts first.",64)
            row({"Edit spawn delay",function() showTab(3) end})
        end
        if generation~=V.generation then return end
        page.CanvasSize=UDim2.fromOffset(0,y+14)
        if V.live then V.live() end
        if not keep then
            page.Position=UDim2.fromOffset(19,181)
            animate(page,{Position=body.Position},.19)
        end
    end
    V.applyStyle()
end
V.initUI()

local function resetCharacter(char)
    V.restoreCamera()
    if char and char~=player.Character and player.Character and (not current or current.char~=char) then return end
    spawnState.removing=char or player.Character
    if current then spawnState.interrupt(current) end
    if recording then finishRecord() end
    picking=false
    if pending then
        pending.readyAt=nil
        say("Waiting for character  ·  "..pending.item.name)
    elseif not paused then
        say("Waiting for character")
    end
    refresh()
end
local function spawned(char)
    if char~=player.Character then return end
    spawnState.removing=nil
    if current and current.char~=char then spawnState.interrupt(current) end
    local skip=spawnState.skip
    spawnState.skip=nil
    if pending or current or paused or recording or skip then return end
    local item=auto and V.chooseNext(mode,last)
    if item then spawnState.queue(item,"idle") else say("Ready") end
end
function spawnState.advance(ticket)
    local item=ticket.item
    if not V.contains(item) then stop("Route unavailable") return end
    local h,root=rig()
    if not h or not (grounded(h) or seated(h)) then
        ticket.readyAt=nil
        say("Waiting for character  ·  "..item.name)
        return
    end
    if not ticket.readyAt or ticket.root~=root then
        ticket.root=root
        ticket.readyAt=os.clock()
    end
    local left=math.ceil(ticket.readyAt+ticket.delay-os.clock())
    if left>0 then
        say("Starting in "..spawnState.format(left).." · "..item.name)
        return
    end
    pending=nil
    start(item,ticket.resume)
end
listen(player.CharacterRemoving,resetCharacter)
listen(player.CharacterAdded,spawned)
local elapsed,preview=0,0
local cleanup
listen(Run.Heartbeat,function(dt)
    if gui.Parent~=guiParent then cleanup() return end
    elapsed,preview=elapsed+dt,preview+dt
    if elapsed>=.05 then
        elapsed=0
        if recording then sample(recording) end
        if current and not valid(current) then spawnState.interrupt(current) end
        if pending then spawnState.advance(pending) end
    end
    if preview>=.2 then
        preview=0 castChar=nil updateMarker()
        if V.tick then V.tick() end
        if V.dirty and os.clock()-V.dirty>5 and not V.writing then
            if not pcall(V.flush) then V.dirty=os.clock()+25 say("Learning unsaved • check Profiles") end
        end
    end
end)
cleanup=function()
    if disposed then return end
    disposed=true
    cancelRun()
    if V.clear then V.clear() end
    pcall(V.flush)
    Run:UnbindFromRenderStep(binding)
    for _,c in ipairs(connections) do c:Disconnect() end
    if marker then marker:Destroy() end
end
listen(shutdown.Event,cleanup)
listen(gui.Destroying,cleanup)
Run:BindToRenderStep(binding,Enum.RenderPriority.Input.Value+1,function(dt)
    if current and valid(current) and gui.Parent==guiParent then
        current.frameTime=math.clamp(dt or 1/60,1/144,1/12)
        current.h:Move(direction,false)
    end
    V.project(dt or 1/60)
end)
redraw()
V.boot()
if not V.settings.reduced then
    local size=panel.Size
    panel.Size=UDim2.fromOffset(size.X.Offset,91)
    animate(panel,{Size=size},.23)
end
