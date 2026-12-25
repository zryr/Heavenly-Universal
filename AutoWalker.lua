-- Heavenly Universal | Auto Walker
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
    if item.steps then return item.steps[item.reverse and 1 or #item.steps].pos end
    if not item.part then return item.pos end
    if item.part:IsDescendantOf(workspace) then
        return item.part.CFrame:PointToWorldSpace(item.offset)
    end
end

-- Touch-friendly compact panel. The status and Stop stay visible when folded.
local rgb, dim = Color3.fromRGB, UDim2.new
local ink,white,sky,muted=rgb(17,24,36),rgb(238,247,255),rgb(135,206,235),rgb(35,48,66)
local accent,subtle,selectedBg=sky,rgb(176,197,220),rgb(35,72,104)
-- Cosmetic tweens never touch the avatar. Roblox replaces an in-progress
-- interpolation when the same property is animated again.
local function animate(obj,props,duration)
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
local panel = round(make("Frame",gui,{BackgroundColor3=ink,Position=UDim2.fromOffset(12,16),
    Size=UDim2.fromOffset(324,420),Active=true,ClipsDescendants=true}))
outline(panel,.62)
local tint=make("Frame",panel,{BackgroundColor3=rgb(255,255,255),BorderSizePixel=0,
    Size=dim(1,0,1,0),BackgroundTransparency=.14})
round(tint)
make("UIGradient",tint,{Rotation=66,Color=ColorSequence.new(rgb(24,57,87),rgb(10,19,34))})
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
    b.Activated:Connect(fn)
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
local subtitle=label(panel,"A U T O   W A L K E R",46,28,-150,15)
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
    subtitle.Text=human and ("HUMAN  ·  Drift "..activity.drift.."   Hop "..activity.hop) or "A U T O   W A L K E R"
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
    local w = math.min(area.Y<440 and 334 or 365,math.max(258,area.X-8))
    local height = folded and 91 or math.min(530,math.max(265,area.Y-16))
    local pos=UDim2.fromOffset(math.clamp(x or panel.Position.X.Offset,0,math.max(0,area.X-w)),
        math.clamp(y or panel.Position.Y.Offset,0,math.max(0,area.Y-height)))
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
local tabs={}
for i,page in ipairs({body,prefs,recovery}) do
    local tab=button(controls,({"Routes","Movement","Respawn"})[i],(i-1)/3,44,1/3,function()
        for _,v in ipairs(tabs) do
            local on=v.page==page
            v.page.Visible=on
            animate(v.button,{BackgroundTransparency=on and 0 or .66,
                TextColor3=on and sky or subtle,BackgroundColor3=on and selectedBg or muted})
            if on then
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
local function sitAt(run,seat)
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
local function onFloor(run)
    for _=1,34 do
        if not valid(run) or not stand(run) then return false end
        if grounded(run.h) or intended(run) then return true end
        if not waitFor(run,.06) then return false end
    end
    return false
end
local function motion(h)
    local g=math.max(1,workspace.Gravity)
    local v=h.UseJumpPower and h.JumpPower or math.sqrt(2*g*math.max(h.JumpHeight,0))
    return v,g,math.min(14,v*v/(2*g))
end
local function needsJump(a,b)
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
local function openFloor(a,b,width,headroom)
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

local function variation(run,a,b)
    if not human or run.via or run.retrying or os.clock()<(run.nextVariation or 0) then return end
    local d=flat(b-a)
    local length=d.Magnitude
    if length<8 then return end
    local v,g,rise=motion(run.h)
    local hop=length>2*v/g*run.h.WalkSpeed+4 and v>0 and math.random(100)<=options.hop
    local drift=math.random(100)<=options.drift
    if not hop and not drift then return end
    if not openFloor(a,b,drift and 2 or 1.2,hop and rise+5.5 or 5) then return end
    run.nextVariation=os.clock()+2.5
    return {start=a,axis=d.Unit,length=length,hop=hop,
        side=Vector3.new(-d.Z,0,d.X).Unit*(drift and (math.random(2)==1 and -.85 or .85) or 0)}
end

local function safeFinish(root,pos)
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

local function launchTolerance(run)
    return math.clamp(run.h.WalkSpeed*(run.frameTime or 1/45)*.55,.16,.44)
end
local function steer(run,pos,jump,check,precise,climb,style,takeoff,turn,runup)
    if not valid(run) then return false,"Cancelled" end
    local root,h=run.root,run.h
    local startTime,progress,best=os.clock(),os.clock(),math.huge
    local airborne,attempts,issued=false,0,0
    if jump and not onFloor(run) then return false,"Need solid ground" end
    while valid(run) do
        if intended(run) then return true end
        if seated(h) then
            if not stand(run) then return false,"Seated" end
            return false,"Replanning after seat"
        end
        if check and check() then return false,"Path changed" end
        local now=os.clock()
        local delta=flat(pos-root.Position)
        local distance=delta.Magnitude
        local floor=grounded(h)
        -- Launch on the nearest frame instead of reversing after crossing the lip.
        local tolerance=takeoff and launchTolerance(run)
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
            if style.hop and options.hop>0 and along>=1 and floor then
                style.hop=false
                local v,g=motion(h)
                if distance>2*v/g*h.WalkSpeed+1.4 then style.hopIssued=now launch(h) end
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
                if attempts>=3 then return false,"Jump unavailable" end
                attempts,issued=attempts+1,now
                h:Move(direction,false)
                launch(h)
                say("Jump  ·  "..run.label)
            end
        elseif jump and airborne and floor and precise and (distance>2 or math.abs(feet(root).Y-pos.Y)>1.75) then
            if not safeFinish(root,pos) then return false,"Missed landing" end
            jump=false
            progress=now
        end
        if distance<best-.15 then best,progress=distance,now end
        if not jump and not climb and parkour and floor and now-progress>.5 and distance>.9 then
            jump=true
        end
        if now-progress>2.25 or now-startTime>14 then return false,"No progress" end
        Run.Heartbeat:Wait()
    end
    return false,"Cancelled"
end

-- Map the walkable islands in a corridor, then spend search effort on the
-- gaps between them. A large flat start should count as one island.
local function islandRoute(run,origin,goal,edge,reach)
    local span=flat(goal-origin)
    local length=span.Magnitude
    if length<4 or length>155 or math.abs(goal.Y-origin.Y)>18 then return end
    local forward=span.Unit
    local side=Vector3.new(-forward.Z,0,forward.X)
    local fine=run.retrying and length<=105
    local cols=math.ceil(length/(fine and 1.08 or 1.5))
    local pitch=length/cols
    local width=math.ceil(math.clamp(length*.48,16,fine and 30 or 25)/pitch)
    local stride=2*width+3
    local top=math.max(origin.Y,goal.Y)+10
    local depth=top-math.min(origin.Y,goal.Y)+10
    local cells,grid,groups={},{},{}
    local budget=0
    local function alive(cost)
        budget=budget+cost
        if budget>=156 then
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
    if not first or not finish or (first.p-origin).Magnitude>1 or (finish.p-goal).Magnitude>1 then return end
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
    if first.group==finish.group or #groups>120 or #rim>1200 then return end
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
        local n=math.ceil((b-a).Magnitude/.7)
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
    for _=1,math.min(#groups,30) do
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
        if src.prev and src.gap and src.gap<reach*1.25 and math.abs(src.at.Y-goal.Y)<3
            and flat(src.at-goal).Magnitude+4<length
            and (not frontier or flat(src.at-goal).Magnitude<flat(frontier.at-goal).Magnitude) then
            frontier=src
        end
    end
end

-- Bounded best-first search. Sample standing surfaces around each launch point,
-- then reject gaps outside the current avatar's ballistic range or headroom.
local function parkourPath(run,origin,goal)
    local h=run.h
    local v,g,rise=motion(h)
    local speed=h.WalkSpeed
    if speed<=0 or v<1 then return end
    local reach=math.clamp(2*v/g*speed*.92,2,15)
    local function edge(a,b,running,knownGap)
        local dy=b.Y-a.Y
        local d=flat(b-a).Magnitude
        if dy>rise or dy< -12 or d<.5 then return end
        local t=(v+math.sqrt(math.max(0,v*v-2*g*dy)))/g
        if d>speed*t*(running and .994 or .95) then return end
        local leap=knownGap or needsJump(a,b)
        local function clear(p,q)
            return not cast(p+up*.65,q-p) and not cast(p+up*4.4,q-p)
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
    if sequence then return sequence end
    local platforms=islandRoute(run,origin,goal,edge,reach)
    if not valid(run) or not parkour then return end
    if platforms then return platforms end
    -- A whole-route search can reject a good first jump because a later
    -- platform is missing. Probe from foot level rather than from overhead.
    -- Each ray measures a continuous runway, empty interval and landing.
    local function nextLanding()
        local delta=flat(goal-origin)
        local length=delta.Magnitude
        if run.item.steps or length<4 or length>155 or math.abs(goal.Y-origin.Y)>18 then return end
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
    if hop then return hop end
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
local function traverse(run,target,goal)
    say("Finding platforms  ·  "..run.label)
    run.probeIssue=nil
    run.islandCount=nil
    run.closestGap=nil
    run.parkourIssue=nil
    run.prefix=nil
    local steps=parkourPath(run,feet(run.root),goal) or run.prefix
    run.prefix=nil
    if not steps or not valid(run) then
        local distance=flat(goal-feet(run.root)).Magnitude
        if distance>155 then
            run.parkourIssue="Approach blocked · "..math.ceil(distance).." studs left"
        elseif run.probeIssue then
            run.parkourIssue=run.probeIssue
        elseif run.islandCount then
            local v,g=motion(run.h)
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
    for i,step in ipairs(steps) do
        if steps.gap then
            run.label=string.format("Gap %.2f studs",steps.gap)
        end
        say((step.jump and "Jump" or step.takeoff and "Approach" or "Walk").."  ·  "..i.."/"..#steps)
        local ok,why=steer(run,step.p,step.jump,changed,true,false,nil,step.takeoff,
            not step.jump and steps[i+1] and steps[i+1].takeoff,step.runup)
        if not ok then
            run.parkourIssue=(why or "Blocked").." at "..i.."/"..#steps
            return false
        end
        if i==#steps or step.jump then brake() end
    end
    return not changed() and (feet(run.root)-goal).Magnitude<1.8
end

-- Last resort for an open route, with a swept clearance check on each leg.
local function glide(run,target,goal)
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
    if not waitFor(run,.08) or not onFloor(run) or (feet(root)-goal).Magnitude>2 then return false,"Landing changed" end
    return true
end

local humanStatus="One chance per walk · choose another saved point"
local humanInfo
local function reportHuman(text)
    humanStatus=text
    if humanInfo and not disposed then humanInfo.Text="Detour  ·  "..text end
end
local function tryDetour(run,goal)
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
local function approaches(run,origin,goal)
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
                and openFloor(p-axis*6,p+axis*6,5,5) then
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
local function walkApproach(run,target)
    for _=1,32 do
        if not valid(run) or not parkour or not grounded(run.h) then return false end
        local a=feet(run.root)
        local delta=target.pos-a
        if delta.Magnitude<=1.6 then return true end
        local b=a+delta.Unit*math.min(22,delta.Magnitude)
        if not openFloor(a,b,.95,4.8) then return false end
        say("Approach  ·  "..math.ceil(delta.Magnitude).." studs")
        if not steer(run,b,false,nil,false,false,variation(run,a,b)) then return false end
    end
    return false
end
local function navigate(run,target,precise,canDetour)
    local reason = "Unreachable"
    run.seat=target.seat
    for attempt=1,(target.approach and 1 or 3) do
        if not valid(run) then return false,"Cancelled" end
        if not onFloor(run) then return false,"Need ground or seat release" end
        if intended(run) then return true end
        if target==run.via and (not human or chance==0 or not target.enabled or not table.find(list,target)) then
            return false,"Detour cancelled"
        end
        local goal = resolve(target)
        if not goal then return false,"Target unavailable" end
        local here = feet(run.root)
        local lip=target.takeoff and launchTolerance(run)
        if (goal-here).Magnitude <= (lip or precise and .42 or 1.6) then return true end
        if precise and (goal-here).Magnitude<=2.5 and math.abs(here.Y-goal.Y)<.55
            and not needsJump(here,goal) then
            local reached=steer(run,goal,false,nil,true,false,nil,target.takeoff)
            if reached then return true end
            if not valid(run) then return false,"Cancelled" end
        end
        -- Recorded flat legs don't need a new yielding path request for every sample.
        if attempt==1 and run.item.steps and not target.seat and not run.via
            and openFloor(here,goal,.65,5) then
            local style=run.styleAllowed and variation(run,here,goal)
            local ok,msg=steer(run,goal,false,nil,precise,false,style,target.takeoff)
            if ok or not valid(run) then return ok,msg end
        end
        brake()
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
                if last>n and openFloor(anchor,pts[last].Position,.75,5) then n=last end
                local node = pts[n]
                local climb = node.Label=="Climb"
                local gap=parkour and not climb and grounded(run.h) and needsJump(feet(run.root),node.Position)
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
                    and variation(run,anchor,node.Position)
                reached,reason = steer(run,node.Position,jump,changed,precise and n==#pts,climb,style)
                if intended(run) then break end
                if not reached then break end
                if canDetour and n>=math.ceil(#pts/2) and n<#pts and not jump and not climb
                    and pts[n+1].Action==Enum.PathWaypointAction.Walk
                    and tryDetour(run,resolve(run.item) or goal) then break end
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
        return walkApproach(run,target),"Approach blocked"
    end
    brake()
    if not onFloor(run) then return false,"No stable launch point" end
    local goal=resolve(target)
    if not goal then return false,"Target unavailable" end
    if parkour then
        local launchAt=feet(run.root)
        if not run.item.steps and flat(goal-launchAt).Magnitude>74 then
            local label=run.label
            say("Finding a route to the edge")
            for _,p in ipairs(approaches(run,launchAt,goal)) do
                if not valid(run) or not parkour then return false,"Cancelled" end
                run.label="Approach"
                local reached=navigate(run,{pos=p,approach=true},false,false)
                run.label=label
                run.seat=target.seat
                if not valid(run) then return false,"Cancelled" end
                brake()
                if not onFloor(run) then return false,"Waiting for ground" end
                if reached or flat(goal-feet(run.root)).Magnitude<74 then break end
            end
            if not valid(run) or not parkour then return false,"Cancelled" end
            goal=resolve(target)
            if not goal then return false,"Target unavailable" end
            launchAt=feet(run.root)
        end
        local label=run.label
        for _=1,(run.item.steps and 2 or 10) do
            local arrived=traverse(run,target,goal)
            run.label=label
            if arrived then return true end
            if not valid(run) or not parkour then break end
            brake()
            if not onFloor(run) or not valid(run) then break end
            local at=feet(run.root)
            if (at-launchAt).Magnitude<1.5 then break end
            local updated=resolve(target)
            if not updated then return false,"Target unavailable" end
            if not run.item.steps and flat(updated-at).Magnitude>=flat(goal-launchAt).Magnitude-.5 then break end
            goal,launchAt=updated,at
        end
    end
    if not valid(run) then return false,"Cancelled" end
    brake()
    if not tweenOn then
        if parkour then reason=run.parkourIssue or reason end
        return false,reason.." · Tween off"
    end
    if not onFloor(run) then return false,"No stable launch point" end
    goal=resolve(target)
    if not goal then return false,"Target unavailable" end
    return glide(run,target,goal)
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
                back.wait,back.seat=src.wait,src.seat
                back.takeoff=src.jump
            else
                table.insert(route,{pos=src.pos,wait=src.wait,seat=src.seat,takeoff=src.jump})
            end
        else
            table.insert(route,{pos=src.pos,wait=src.wait,seat=src.seat,takeoff=src.jump})
        end
    end
    return route
end
-- A side trip may fail without aborting the route. It never starts another detour or tween.
local function walkLeg(run,target,precise,eligible)
    local label=run.label
    while valid(run) do
        if run.via then
            local via=run.via
            local visited=false
            if human and chance>0 and via.enabled and table.find(list,via) then
                run.label="Via "..via.name
                visited=navigate(run,via,false,false)
            end
            if not valid(run) then return false,"Cancelled" end
            if human then reportHuman((visited and "Visited " or "Skipped ")..via.name.." · returning to route") end
            run.via=nil
            run.label=label
        end
        local ok,msg=navigate(run,target,precise,eligible)
        if msg~="Detour" then return ok,msg end
    end
    return false,"Cancelled"
end
local function travel(run)
    local item=run.item
    run.label=item.name
    if human and not run.tried then reportHuman("Looking for a safe midpoint") end
    if not item.steps then
        local ok,msg=walkLeg(run,item,false,not item.seat)
        if ok then sitAt(run,item.seat) end
        return ok,msg
    end
    local steps=playback(item)
    while run.index<=#steps and valid(run) do
        local step=steps[run.index]
        run.label=(item.reverse and "Reverse · " or "")..item.name.."  "..run.index.."/"..#steps
        say(run.label)
        local ok,msg
        run.styleAllowed=false
        if step.jump then
            local at=feet(run.root)
            if run.retrying and (at-step.pos).Magnitude<(at-step.from).Magnitude and safeFinish(run.root,step.pos) then
                ok,msg=steer(run,step.pos,false,nil,true)
            elseif (run.replanIndex==run.index and parkour) or ((run.retries or 0)>=2 and run.retries%2==0) then
                -- Re-scan from the actual landing instead of using a stale recorded launch forever.
                ok,msg=navigate(run,step,true,false)
            else
                ok,msg=navigate(run,{pos=step.from,takeoff=true},true,false)
                if ok then ok,msg=steer(run,step.pos,true,nil,true) end
            end
        else
            local following=steps[run.index+1]
            local safe=not step.takeoff and not step.seat and not (following and following.jump)
            local middle=run.index>=math.max(2,math.ceil(#steps/2))
            local exact=step.takeoff or (following and following.jump) or run.index==#steps
            run.styleAllowed=safe and not step.wait and (run.index==1 or not steps[run.index-1].jump)
            ok,msg=walkLeg(run,step,exact,middle and safe)
            if ok and safe and middle and following and tryDetour(run,steps[#steps].pos) then
                ok,msg=walkLeg(run,step,true,false)
            end
        end
        if not ok then return false,msg end
        if not valid(run) then return false,"Cancelled" end
        if step.wait or step.seat or run.index==#steps then brake() end
        if run.replanIndex==run.index then run.replanIndex=nil end
        run.retrying=false
        run.retries=0
        sitAt(run,step.seat)
        if step.wait then
            local untilTime=os.clock()+step.wait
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
local function saveProgress(run)
    return {item=run.item,index=run.index,tried=run.tried,via=run.via,replanIndex=run.replanIndex}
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
        -- A new avatar starts from spawn, not a recorded midair takeoff.
        -- Re-scan the interrupted jump on replay instead of repeating a bad takeoff.
        spawnState.queue(run.item,"restart",{index=1,replanIndex=run.index})
    end
end
start = function(item,resume)
    if recording then say("Save the recording first") return end
    cancelRun()
    paused,picking=nil,false
    if not item or not item.enabled or not table.find(list,item) then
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
    local run={item=item,char=player.Character,h=h,root=root,index=resume and resume.index or 1,
        tried=resume and resume.tried,via=resume and resume.via,replanIndex=resume and resume.replanIndex}
    if not resume or resume.replanIndex then activity.drift,activity.hop=0,0 end
    activity.show()
    current,last,selected=run,item,item
    say("Planning  ·  "..item.name)
    redraw()
    task.spawn(function()
        local success,ok,reason
        while valid(run) do
            success,ok,reason=pcall(travel,run)
            if not success or ok or not valid(run) or not options.autoRetry then break end
            run.retries=(run.retries or 0)+1
            if run.retries>3 and not options.keepTrying then break end
            brake()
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
local manualKeys={[Enum.KeyCode.W]=true,[Enum.KeyCode.A]=true,[Enum.KeyCode.S]=true,
    [Enum.KeyCode.D]=true,[Enum.KeyCode.Up]=true,[Enum.KeyCode.Down]=true}
local finger
local function override()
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
    if point then mark(point) elseif marker then marker:Destroy() marker=nil end
end

local pauseButton=button(controls,"Pause",0,0,.33,function()
    if current and current.item~=selected and selected and selected.enabled then start(selected)
    elseif current then pause()
    elseif paused then start(paused.item,paused) end
end)
activity.nextButton=button(controls,"Next",.33,0,.33,function()
    local nextMode=mode=="Random" and mode or "In order"
    start(choose(list,nextMode,selected,current and current.item or selected,math.random))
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
        item.name=selected.name.." copy"
        add(item)
    end
end)
local confirm
local remove=button(body,"Delete",.7,135,.3,function()
    if not selected then return end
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
    local switchRoute=current and selected and selected.enabled and current.item~=selected
    local busy=current or paused or pending or recording or picking
    local action=(recording or picking) and "Cancel" or busy and "Stop" or "Start"
    if play.Text~=action then
        play.Text=action
        animate(play,{BackgroundColor3=busy and rgb(255,182,166) or accent,TextColor3=ink},.18)
    end
    local canPause=current~=nil or paused~=nil
    pauseButton.Visible=canPause
    pauseButton.Text=switchRoute and "Switch" or paused and (paused.failed and "Retry" or "Resume") or "Pause"
    active(pauseButton,paused~=nil or switchRoute)
    activity.nextButton.Text=canPause and "Next" or "Next route"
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
    local bottom=y+#list*43+4
    quickRow.Position=UDim2.fromOffset(2,bottom)
    bottom=bottom+48
    reverseRow.Visible=selected~=nil and selected.steps~=nil
    if reverseRow.Visible then reverseRow.Position=UDim2.fromOffset(2,bottom) bottom=bottom+48 end
    rows.Position=UDim2.fromOffset(0,y)
    entry.Text=selected and selected.name or ""
    for n,item in ipairs(list) do
        local row=button(rows,"   "..n.."    "..item.name..(item.reverse and "   REV" or "")..(item.steps and "  ·  "..#item.steps.." steps" or item.seat and "  ·  Seat" or ""),0,(n-1)*43,.78,function()
            if paused and paused.item~=item then paused=nil end
            selected=item
            confirm=nil
            redraw()
        end)
        row.TextXAlignment=Enum.TextXAlignment.Left
        row.BackgroundColor3=selected==item and selectedBg or muted
        if selected==item then
            round(make("Frame",row,{BackgroundColor3=sky,BorderSizePixel=0,
                Size=UDim2.fromOffset(3,20),Position=UDim2.fromOffset(1,9)}))
        end
        local toggle=button(rows,item.enabled and "On" or "Off",.78,(n-1)*43,.22,function()
            item.enabled=not item.enabled
            if not item.enabled and ((current and current.item==item) or (paused and paused.item==item) or (pending and pending.item==item)) then
                stop("Route disabled")
            end
            redraw()
        end)
        toggle.BackgroundColor3=item.enabled and selectedBg or muted
        toggle.TextColor3=item.enabled and sky or subtle
    end
    rows.Size=dim(1,-3,0,#list*43)
    body.CanvasSize=UDim2.fromOffset(0,bottom+(empty.Visible and 60 or 4))
    refresh()
end

local function resetCharacter(char)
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
    local item=auto and choose(list,mode,selected,last,math.random)
    if item then spawnState.queue(item,"idle") else say("Ready") end
end
function spawnState.advance(ticket)
    local item=ticket.item
    if not item.enabled or not table.find(list,item) then stop("Route unavailable") return end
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
    if preview>=.2 then preview=0 castChar=nil updateMarker() end
end)
cleanup=function()
    if disposed then return end
    disposed=true
    cancelRun()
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
end)
redraw()
