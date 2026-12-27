-- Heavenly Macro | Heavenly Universal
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
local player = assert(Players.LocalPlayer, "Heavenly Macro requires a client")
local guiParent = player:WaitForChild("PlayerGui")
-- Keep the legacy ID so a reload also shuts down an older client.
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
local gui = make("ScreenGui",guiParent,{Name=id,ResetOnSpawn=false,DisplayOrder=25,
    ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets,SafeAreaCompatibility=Enum.SafeAreaCompatibility.None})
local shutdown = make("BindableEvent",gui,{Name="Shutdown"})
local connections, disposed = {}, false
local function listen(event, fn)
    table.insert(connections,event:Connect(fn))
end
local list, selected, last = {}, nil, nil
local mode, auto, delay = "Single", false, 2
local options={delayEnabled=true,delayMax=2,autoRetry=true,keepTrying=true,drift=30,hop=10}
local spawnState={deaths={}}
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
local current, pending, paused, recording, picking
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
        peopleBias="None",peopleRule="Any",peopleRadius=25,peopleMin=0,peopleMax=3,peopleBoost=4,peopleLabels=false,
        idleForward=false, avatarMarkers=true,
        manual="Pause", switchRoutes=false, switchTime="1m-3m",
        deathBoost="Off", deathCount=3, deathWindow=60, deathCut=5, deathPercent=50,
        stuckAfter=3, stuckFirst="Off", stuckSecond="Off", stuckThird="Off", stuckTravel="Walk",
        peopleScope="Point", peopleFilter="All", strictPick=false, fairShuffle=false,
        crowdSwitch=false, crowdThreshold=3, crowdCooldown=8, crowdBand=false, crowdHighlight=false,
        interactPath=false, interactEnd=false, interactCount=1, interactHold=-1,
        shutdown="Off", sessionMode="Off", sessionTime="20m-40m", staffHop=false, staffIds="", autoStart=false,
        style="Mobile", livePath=false, pathSteering=true, pathJumps=true, pathBand=true,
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
V.studio=Run.IsStudio and Run:IsStudio()
function V.contains(item)
    if not item or not item.enabled then return false end
    if item.kind=="follow" then return item.user and (item.user>0 or V.studio and item.user<0) end
    if item.kind=="routine" then return table.find(V.routines,item) end
    return table.find(list,item)
end
-- Store sparse exceptions. False and zero are valid overrides.
V.ruleKeys={}
for _,key in ipairs({"captureCamera","facing","entry","radius","idle","idleTime","idleDistance",
    "idleChance","idleJump","idleForward","interactPath","interactEnd","interactCount","interactHold",
    "manual","switchRoutes","switchTime","recovery"}) do V.ruleKeys[key]=true end
function V.rule(item,key)
    if item and item.rules and item.rules[key]~=nil then return item.rules[key] end
    return V.settings[key]
end
function V.setRule(item,key,value)
    assert(V.ruleKeys[key],"Unknown rule")
    if value~=nil then
        item.rules=item.rules or {}
        item.rules[key]=value
    elseif item.rules then
        item.rules[key]=nil
        if not next(item.rules) then item.rules=nil end
    end
    if key=="captureCamera" then
        local camera=workspace.CurrentCamera
        if not V.rule(item,key) then item.view=nil
        elseif camera and camera.CFrame then item.view=camera.CFrame.LookVector end
    end
end
function V.capture(item)
    local _,r=rig()
    local camera=workspace.CurrentCamera
    item.face=r and r.CFrame and r.CFrame.LookVector
    item.view=V.rule(item,"captureCamera") and camera and camera.CFrame and camera.CFrame.LookVector or nil
end

-- Touch-friendly compact panel. The status and Stop stay visible when folded.
local rgb, dim = Color3.fromRGB, UDim2.new
local ink,white,sky,muted=rgb(28,29,36),rgb(246,247,253),rgb(135,206,235),rgb(40,42,52)
local accent,subtle,selectedBg=sky,rgb(193,197,212),rgb(43,64,81)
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
    return make("UIStroke",o,{Color=sky,Transparency=opacity or .86,
        ApplyStrokeMode=Enum.ApplyStrokeMode.Border})
end
local function round(obj)
    make("UICorner",obj,{CornerRadius=UDim.new(0,8)})
    return obj
end
V.overlay=make("Frame",gui,{Size=dim(1,0,1,0),BackgroundTransparency=1,Active=false})
local panel = round(make("Frame",gui,{BackgroundColor3=ink,Position=UDim2.fromOffset(12,16),
    Size=UDim2.fromOffset(324,420),BorderSizePixel=0,Active=true,ClipsDescendants=true}))
outline(panel,.57)
V.scale=make("UIScale",panel,{Scale=1})
local tint=make("Frame",panel,{BackgroundColor3=rgb(255,255,255),BorderSizePixel=0,
    Size=dim(1,0,1,0),BackgroundTransparency=.14})
round(tint)
make("UIGradient",tint,{Rotation=90,Color=ColorSequence.new(rgb(31,37,48),ink)})
local function label(parent, text, x,y,w,h)
    return make("TextLabel",parent,{Text=text,BackgroundTransparency=1,TextColor3=white,
        TextSize=14,Font=Enum.Font.GothamMedium,TextXAlignment=Enum.TextXAlignment.Left,
        Position=UDim2.fromOffset(x,y),Size=dim(1,w,0,h),TextTruncate=Enum.TextTruncate.AtEnd})
end
local function button(parent,title,x,y,width,fn)
    local b = round(make("TextButton",parent,{AutoButtonColor=false,Position=dim(x,2,0,y),Size=dim(width,-4,0,42),BorderSizePixel=0,
        Text=title,TextColor3=white,BackgroundColor3=muted,Font=Enum.Font.GothamMedium,
        TextSize=13,TextTruncate=Enum.TextTruncate.AtEnd}))
    outline(b)
    b.Activated:Connect(function()
        if disposed or not b.Parent then return end
        if not V.settings.reduced then
            b.BackgroundTransparency=.18
            animate(b,{BackgroundTransparency=0},.12)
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
    row.Name=title
    row.Size=dim(1,-6,0,subtitle and 56 or 42)
    local name=label(row,title,12,subtitle and 3 or 0,-77,subtitle and 26 or 42)
    name.Font=Enum.Font.GothamBold
    name.TextSize=13
    if subtitle then
        local desc=label(row,subtitle,12,24,-72,28)
        desc.TextWrapped=true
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
        update(row,{BackgroundColor3=on and selectedBg or muted})
        previous=on
    end,row
end
local emblem=make("Frame",panel,{Position=UDim2.fromOffset(17,17),Size=UDim2.fromOffset(17,17),
    BackgroundColor3=accent,Rotation=45,BorderSizePixel=0})
make("UICorner",emblem,{CornerRadius=UDim.new(0,4)})
make("Frame",emblem,{BackgroundColor3=white,Size=UDim2.fromOffset(5,5),Position=UDim2.fromOffset(6,6),BorderSizePixel=0})
local header=label(panel,"Heavenly Macro",43,3,-160,26)
header.TextSize=16
header.Font=Enum.Font.GothamBold
local subtitle=label(panel,"ROUTES   /   READY",44,27,-150,15)
subtitle.TextSize=10
subtitle.TextColor3=sky
header.Active = true
local activity={drift=0,hop=0}
activity.strip=round(make("Frame",panel,{BackgroundColor3=rgb(20,22,29),BorderSizePixel=0,
    Size=dim(1,-20,0,37),Position=UDim2.fromOffset(10,47),BackgroundTransparency=.2}))
activity.lamp=round(make("Frame",activity.strip,{BackgroundColor3=sky,BorderSizePixel=0,
    Size=UDim2.fromOffset(7,7),Position=UDim2.fromOffset(9,14)}))
local status=label(activity.strip,"Save here or pick a destination",23,0,-29,34)
status.TextColor3=subtle
status.TextWrapped = true
status.TextSize = 12
local rail=round(make("Frame",panel,{BackgroundColor3=muted,Position=UDim2.fromOffset(10,82),Size=dim(1,-20,0,3)}))
local fill=round(make("Frame",rail,{BackgroundColor3=sky,Size=dim(0,0,1,0)}))
function activity.show()
    if disposed then return end
    local item=current and (current.via or current.item) or pending and pending.item or paused and paused.item or V.armed and V.armed.item
    local follow=not item and (V.page=="Follow" or V.page=="Players")
    local target=follow and V.findPlayer(V.settings.user)
    if not item and not follow then item=selected end
    header.Text=recording and "Recording" or picking and "Pick a target" or
        (follow and (target and "@"..target.Name or "Pick a player")) or item and item.name or "Heavenly Macro"
    local modeLabel=follow and (V.continuous and "CONTINUOUS" or "FOLLOW ONCE") or
        item and (item.kind=="follow" and (item.continuous and "CONTINUOUS" or "FOLLOW ONCE") or
        item.kind=="routine" and "ROUTINE" or item.steps and (item.reverse and "REVERSE" or "PLAYBACK") or "WALK TO")
    local nextAt=current and current.switchAt or V.armed and V.armed.switchAt
    if V.armed or nextAt then
        local nextLabel=nextAt and ("NEXT "..spawnState.format(math.max(0,math.ceil(nextAt-os.clock()))))
        subtitle.Text="ARMED  ·  "..(nextLabel or (auto and "RESPAWN" or V.settings.crowdSwitch and "CROWD" or "SESSION"))
    elseif paused then
        subtitle.Text=paused.failed and "BLOCKED  ·  RETRY" or "PAUSED  ·  RESUME"
    elseif human and not follow and (not item or item.kind~="follow") then
        subtitle.Text="HUMAN   ·   "..activity.drift.." drift   "..activity.hop.." hop"
    else
        subtitle.Text=modeLabel or "ROUTES   /   READY"
    end
    subtitle.TextColor3=human and rgb(139,235,216) or sky
end
function activity.count(kind)
    activity[kind]=activity[kind]+1
    activity.show()
end
local function say(s)
    if disposed then return end
    if status.Text==s then return end
    activity.show()
    if activity.playback then activity.playback() end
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
    local area=gui.AbsoluteSize
    -- Keep enough logical width for four labelled tabs and a separate Stop.
    local scale=math.max(.1,math.min(V.settings.scale*.01,(area.X-8)/310,(area.Y-8)/280))
    V.scale.Scale=scale
    local short=area.Y/scale<445 and (area.X-8)/scale>=530
    local w=math.max(310,math.min(short and 582 or 416,(area.X-8)/scale))
    local inset=area.Y>=410 and math.min(116,area.Y*.21) or 12
    local height=folded and 91 or math.min(684,math.max(272,(area.Y-inset-8)/scale))
    V.viewTop=short and 141 or 189
    if V.fitControls then V.fitControls(short) end
    -- Centre on phones by default. Leave room for both thumb controls.
    local right=math.max(0,area.X-w*scale)
    local preferred=area.X>=960 and right-16 or right*.5
    local pos=UDim2.fromOffset(math.clamp(x or (V.moved and panel.Position.X.Offset) or preferred,0,right),
        math.clamp(y or (V.moved and panel.Position.Y.Offset) or 6,0,math.max(0,area.Y-height*scale)))
    if smooth then animate(panel,{Position=pos,Size=UDim2.fromOffset(w,height)},.18)
    else panel.Position=pos panel.Size=UDim2.fromOffset(w,height) end
end
local body = make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=UDim2.fromOffset(7,189),Size=dim(1,-14,1,-196),ScrollBarThickness=3,
    ScrollBarImageColor3=sky,CanvasSize=UDim2.fromOffset(0,0),ScrollingDirection=Enum.ScrollingDirection.Y})
local controls=make("Frame",panel,{BackgroundTransparency=1,Position=UDim2.fromOffset(7,91),Size=dim(1,-14,0,92)})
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
do
    -- Local line art. Labels carry every action, including when off-device
    -- icon packs and network images are unavailable.
    local paths={
        Routes={{3,3,13,3},{13,3,13,8},{13,8,3,8},{3,8,3,13},{3,13,13,13},{10,10,13,13},{10,16,13,13}},
        Follow={{1,14,4,10},{4,10,9,10},{9,10,12,14},{3,5,6,2},{6,2,9,5},{9,5,6,8},{6,8,3,5},{11,6,15,6},{13,4,13,8}},
        Motion={{1,8,4,8},{4,8,6,2},{6,2,10,14},{10,14,12,8},{12,8,15,8}},
        Profiles={{1,13,1,3},{1,3,6,3},{6,3,8,5},{8,5,15,5},{15,5,15,13},{15,13,1,13},{1,7,15,7}},
        Rules={{1,4,15,4},{1,12,15,12},{5,1,5,7},{11,9,11,15}},
        Map={{1,4,6,2},{6,2,10,4},{10,4,15,2},{15,2,15,12},{15,12,10,14},{10,14,6,12},{6,12,1,14},{1,14,1,4},{6,2,6,12},{10,4,10,14}},
        Cycle={{2,7,5,3},{5,3,12,3},{12,3,15,7},{15,7,15,3},{15,7,11,7},{14,10,11,14},{11,14,4,14},{4,14,1,10},{1,10,1,14},{1,10,5,10}},
        Clock={{4,1,12,1},{4,15,12,15},{5,1,5,5},{11,1,11,5},{5,11,5,15},{11,11,11,15},{5,5,11,11},{5,11,11,5}},
        Help={{3,5,6,2},{6,2,10,2},{10,2,13,5},{13,5,8,9},{8,9,8,10},{8,13,8,14}},
        Touch={{2,2,7,15},{2,2,15,7},{15,7,10,9},{7,15,9,10},{9,9,14,14}},
    }
    function V.icon(parent,key,position)
        local icon=make("Frame",parent,{BackgroundTransparency=1,Position=position,Size=UDim2.fromOffset(16,16)})
        local strokes={}
        for _,p in ipairs(paths[key]) do
            local dx,dy=p[3]-p[1],p[4]-p[2]
            local length=math.sqrt(dx*dx+dy*dy)+1
            strokes[#strokes+1]=round(make("Frame",icon,{BorderSizePixel=0,BackgroundColor3=sky,
                Position=UDim2.fromOffset((p[1]+p[3]-length)*.5,(p[2]+p[4]-2)*.5),
                Size=UDim2.fromOffset(length,2),Rotation=math.deg((math.atan2 or math.atan)(dy,dx))}))
        end
        return strokes
    end
    for i,name in ipairs({"Routes","Follow","Motion","Profiles"}) do
        local tab=button(controls,"",(i-1)/4,0,.25,function() V.open(name) end)
        tab.Name=name
        tab.Size=dim(.25,-4,0,46)
        local caption=label(tab,name,0,19,0,23)
        caption.TextSize=12
        caption.TextXAlignment=Enum.TextXAlignment.Center
        local strokes=V.icon(tab,name,dim(.5,-8,0,4))
        local line=round(make("Frame",tab,{BackgroundColor3=sky,BorderSizePixel=0,
            Position=dim(.27,0,1,-3),Size=dim(.46,0,0,2)}))
        tabs[i]={name=name,button=tab,line=line,caption=caption,strokes=strokes}
    end
end
local top = make("Frame",panel,{Position=dim(1,-137,0,3),Size=dim(0,130,0,42),BackgroundTransparency=1})
header.Size=dim(1,-183,0,26)
subtitle.Size=dim(1,-183,0,15)
local fold
fold = button(top,"–",0,0,.36,function()
    if V.endReorder then V.endReorder(false) end
    folded = not folded
    controls.Visible = not folded
    V.showPage()
    fold.Text = folded and "+" or "–"
    resize(nil,nil,true)
end)
-- One persistent hit target, even while folded, paused or waiting for spawn.
local play=button(top,"Start",.36,0,.64,function()
    if V.rejoining or pending or current or paused or V.armed or picking or recording then stop("Stopped")
    elseif V.page=="Follow" or V.page=="Players" then
        local target=V.findPlayer(V.settings.user)
        if not target then say("Select a player on Follow") return end
        start({kind="follow",name="@"..target.Name,user=target.UserId,enabled=true,continuous=V.continuous or false})
    elseif selected and selected.enabled then start(selected)
    else V.open("Routes") say(selected and "Turn on the selected route first" or "Save a point or pick a target first") end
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
local grip=make("Frame",panel,{Size=dim(1,-140,0,46),Position=UDim2.fromOffset(0,0),
    BackgroundTransparency=1,Active=true})
grip.InputBegan:Connect(function(i)
    if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
        drag={input=i,at=i.Position,x=panel.Position.X.Offset,y=panel.Position.Y.Offset}
    end
end)
listen(Input.InputChanged,function(i)
    if drag and (drag.input==i or (drag.input.UserInputType==Enum.UserInputType.MouseButton1
        and i.UserInputType==Enum.UserInputType.MouseMovement)) then
        local d = i.Position-drag.at
        V.moved=true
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
    if V.releasePrompt then V.releasePrompt() end
    V.rejoining=nil
    V.armed=nil
    if V.clearPath then V.clearPath() end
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
    spawnState.deaths={}
    if V.endSessionTimers then V.endSessionTimers() end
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
-- A ray can pass exactly between two planks. Require level, unobstructed
-- support on *both* sides of the miss, less than one third of a stud apart.
-- This must not bridge a missing plank, a lip or a change in elevation.
function V.seam(p,axis,ray)
    if axis.Magnitude<.01 then return false end
    local offset=axis.Unit*.16
    local a=ray(p-offset+up*.32,up*(-.64))
    if not a or a.Normal.Y<.85 then return false end
    local b=ray(p+offset+up*.32,up*(-.64))
    return b and b.Normal.Y>=.85 and math.abs(a.Position.Y-b.Position.Y)<.15
        and not ray(a.Position+up*.18,up*4.7) and not ray(b.Position+up*.18,up*4.7)
end
function V.needsJump(a,b)
    if b.Y-a.Y>1.45 then return true end
    local d=b-a
    local n=math.min(26,math.ceil(flat(d).Magnitude/.65))
    for i=1,n-1 do
        local probe=a+d*(i/n)
        local floor=cast(probe+up*1.8,up*(-3.3))
        if floor then
            if floor.Normal.Y<.55 or floor.Position.Y>probe.Y+1.35 then return true end
        elseif not V.seam(probe,flat(d),cast) then return true end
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

-- Keep a distance-based steering profile across collinear path nodes. Roll
-- at irregular distances rather than per frame or per pathfinder waypoint.
-- Reset the axis before a turn, seat, jump, recorded contact or recovery.
function V.variation(run,a,b,nextPoint)
    local old=run.stride
    run.stride=nil
    if not human or run.via or run.retrying or run.followRadius then return end
    local pc=V.settings.style=="PC"
    local continued=old and old.carry and old.pc==pc and (a-old.goal).Magnitude<5
    local start=continued and old.goal or a
    local delta=flat(b-start)
    local length=delta.Magnitude
    if length<1.5 or length>30 or math.abs(a.Y-b.Y)>.6 then return end
    local axis=delta.Unit
    if continued and old.axis:Dot(axis)<.99 then return end
    local tail=nextPoint and flat(nextPoint-b)
    local carry=tail and tail.Magnitude>1.5 and axis:Dot(tail.Unit)>.995
        and math.abs(nextPoint.Y-b.Y)<.6
    local v,g,rise=V.motion(run.h)
    local hop=length>2*v/g*run.h.WalkSpeed+3 and v>0 and options.hop>0 and math.random(100)<=options.hop
    if not hop and (options.drift==0 or V.settings.intensity==0) then return end
    if not V.openFloor(a,b,1.12,5) then return end
    -- Extra hops require a wider envelope and verified overhead clearance.
    if hop and not V.openFloor(a,b,2.1,rise+5.5) then hop=false end
    local base=continued and old.base+old.length or 0
    local style={start=start,axis=axis,right=Vector3.new(-axis.Z,0,axis.X),goal=b,
        base=base,length=length,finish=length+(carry and math.min(9,tail.Magnitude) or 0),
        pc=pc,carry=carry,arc=continued and old.arc,
        hopping=hop,hop=hop and os.clock()>=(run.nextHop or 0)}
    run.stride=style
    return style
end

function V.lateral(style,x)
    local arc=style.arc
    while not arc or x>=arc.finish do
        local start=arc and arc.finish or 0
        if math.random(100)>options.drift then
            arc={finish=start+4+math.random()*5}
        else
            local pc=style.pc
            local enter=pc and 3+math.random()*2 or 9+math.random()*5
            local hold=pc and 1+math.random()*3 or 4+math.random()*7
            local leave=pc and 3+math.random()*2 or 9+math.random()*5
            local shift=pc and 1.2+math.random()*.8 or 2.1+math.random()*.8
            arc={start=start,enter=enter,release=start+enter+hold,leave=leave,
                side=math.random(2)==1 and -1 or 1,shift=shift,
                finish=start+enter+hold+leave+3+math.random()*7}
        end
        style.arc=arc
    end
    if not arc.side then return 0 end
    local blend=math.clamp(math.min((x-arc.start)/arc.enter,1-(x-arc.release)/arc.leave),0,1)
    if not style.pc then blend=blend*blend*(3-2*blend) end
    local amount=arc.shift*V.settings.intensity/100
    return arc.side*blend*math.min(amount,style.hopping and 1 or 3.4)
end

function V.humanSteer(run,style,distance,now,floor)
    local h,root=run.h,run.root
    local moved=flat(root.Position-style.start)
    local along=moved:Dot(style.axis)
    local lateral=moved:Dot(style.right)
    local arc=style.arc
    if arc and arc.side and not arc.seen and lateral*arc.side>.25 then
        arc.seen=true
        activity.count("drift")
    end
    if style.hopIssued and not floor and now-style.hopIssued<.45 then
        style.hopIssued=nil
        activity.count("hop")
    end
    if style.hop and options.hop>0 and along>=1 and floor and direction:Dot(style.axis)>.6
        and (not root.AssemblyLinearVelocity or root.AssemblyLinearVelocity:Dot(style.axis)>h.WalkSpeed*.45) then
        style.hop=false
        local v,g=V.motion(h)
        if distance>2*v/g*h.WalkSpeed+1.4 then
            style.hopIssued,run.nextHop=now,now+2.5
            h:Move(direction,false)
            launch(h)
        end
    end
    if options.drift==0 or V.settings.intensity==0 then return end
    local from=style.start+moved
    local passing=style.carry and style.length-along<=1.15
    -- Reuse only the previously checked chord for a few frames. If the
    -- character has been pushed sideways invalidate it immediately.
    if style.checked and now<style.expires then
        local diff=style.checked-from
        if diff.Magnitude>.6 and diff:Dot(style.command)>diff.Magnitude-.02 then
            return style.checked,passing
        end
    end
    local lead=math.max(style.pc and 1.45 or 2.7,h.WalkSpeed*(run.frameTime or 1/45)*1.7)
    local seek=math.min(style.finish,along+lead)
    local taper=math.clamp((style.finish-seek)/(style.pc and 4 or 7),0,1)
    local offset=style.blocked and 0 or V.lateral(style,style.base+seek)*taper
    if seek-along<.25 or (math.abs(offset)<.01 and math.abs(lateral)<.025) then return end
    local candidate=style.start+style.axis*seek+style.right*offset
    local recover=style.start+style.axis*math.min(style.finish,seek+6)
    -- Check the commanded chord AND the return to the center line. A wide
    -- open first waypoint is no guarantee that the shoulder continues.
    if not V.openFloor(from,candidate,1.12,5)
        or ((recover-candidate).Magnitude>.15 and not V.openFloor(candidate,recover,1.12,5)) then
        style.blocked=true
        candidate=style.start+style.axis*math.min(style.length,along+4)
        if not V.openFloor(from,candidate,.8,5) then
            if math.abs(lateral)<.1 then return end
            return false
        end
    end
    style.checked,style.command=candidate,(candidate-from).Unit
    style.expires=now+math.min(.07,lead*.5/math.max(h.WalkSpeed,1))
    return candidate,passing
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
        gap=r.closestGap,decision=r.strategyNote,failure=r.failure or r.parkourIssue or r.probeIssue,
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
    run.strategyNote=s.reason
    run.contact={lip,land}
    return lip,land,back
end

function V.launchTolerance(run)
    return math.clamp(run.h.WalkSpeed*(run.frameTime or 1/45)*.55,.16,.44)
end
function V.steer(run,pos,jump,check,precise,climb,style,takeoff,turn,runup)
    if not style or jump or climb or takeoff or turn or runup then run.stride,style=nil,nil end
    local ok,reason=V.drive(run,pos,jump,check,precise,climb,style,takeoff,turn,runup)
    run.adjustment,run.steerTarget=nil,nil
    if jump then run.contact=nil end
    return ok,reason
end
function V.drive(run,pos,jump,check,precise,climb,style,takeoff,turn,runup)
    if not valid(run) then return false,"Cancelled" end
    if not jump and not run.plan then run.phase=climb and "Climbing" or "Walking" end
    local root,h=run.root,run.h
    local startTime,progress,best=os.clock(),os.clock(),math.huge
    local airborne,attempts,issued=false,0,0
    if jump and not V.onFloor(run) then return false,"Need solid ground" end
    while valid(run) do
        if V.holdToken and not run.flight then
            local began=os.clock()
            brake()
            repeat Run.Heartbeat:Wait() until not V.holdToken or not valid(run)
            if not valid(run) then return false,"Cancelled" end
            startTime,progress=startTime+os.clock()-began,os.clock()
        end
        if intended(run) then return true end
        if seated(h) then
            if run.flight then V.endJump(run,"interrupted") end
            if not stand(run) then return false,"Seated" end
            return false,"Replanning after seat"
        end
        if (run.followChanged and grounded(h) and run.followChanged()) or (check and check()) then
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
        if run.plan and run.plan.bridge and precise then tolerance=math.min(.16,tolerance) end
        local height=pos.Y-root.Position.Y
        run.steerTarget,run.adjustment=pos,nil
        if run.followRadius and floor and not jump and not climb and distance>.15 then
            local ahead=delta.Unit*math.min(distance,math.max(1.6,h.WalkSpeed*.2))
            local at=feet(root)
            if cast(at+up*1.15,ahead) or cast(at+up*4,ahead) then return false,"Path blocked" end
        end
        if style and human and not jump then
            local goal,passing=V.humanSteer(run,style,distance,now,floor)
            if goal==false then return false,"Shoulder blocked" end
            if goal then
                run.adjustment,run.steerTarget=goal,goal
                delta=flat(goal-root.Position)
                if passing and not precise then tolerance=math.max(tolerance,3.9) end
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
                local speed=math.sqrt(2*105*distance)
                if run.plan and run.plan.bridge then
                    -- Leave a frame of braking room before a tight bend.
                    local lag=90*(run.frameTime or 1/45)
                    speed=math.sqrt(lag*lag+180*distance)-lag
                end
                throttle=math.min(throttle,speed/math.max(1,h.WalkSpeed))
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
        if not jump and not climb and floor and now-progress>.65 and distance>.9 and not run.followRadius then
            -- Being stuck (for example against a bridge rail) is not evidence
            -- that a jump would be safe. Let navigation inspect the floor again.
            if distance>3.5 and h.WalkSpeed>0 then
                run.blockedWalk={p=feet(root)+flat(pos-root.Position).Unit*2,expires=now+6}
            end
            return false,"Walk blocked"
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
function V.planning(run)
    if run.previewAlive then return run.previewAlive() end
    return valid(run)
end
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
        return V.planning(run) and parkour and not (run.followChanged and run.followChanged())
    end
    local function support(p)
        local hit=cast(p+up*.85,up*(-1.7))
        return hit and hit.Normal.Y>.67 and hit.Position
    end
    if not run.previewAlive then say("Scanning for platforms") end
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
            if not frontier or (run.item.steps and not run.crossing) then return end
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
    if not V.planning(run) or not parkour or (run.followChanged and run.followChanged()) then return end
    if platforms and platforms.bridge then return platforms end
    if sequence then return sequence end
    if platforms then return platforms end

    -- A whole-route search can reject a good first jump because a later
    -- platform is missing. Probe from foot level rather than from overhead.
    -- Each ray measures a continuous runway, empty interval and landing.
    local function nextLanding()
        local delta=flat(goal-origin)
        local length=delta.Magnitude
        if (run.item.steps and not run.crossing) or length<4 or length>155 or math.abs(goal.Y-origin.Y)>30 then return end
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
        if not run.previewAlive then say("Measuring the next jump") end
        for i=0,40 do
            if i%3==0 then Run.Heartbeat:Wait() end
            if not V.planning(run) or not parkour or (run.followChanged and run.followChanged()) then return end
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
    if not V.planning(run) or not parkour or (run.followChanged and run.followChanged()) then return end
    if hop or run.prefix then return hop or run.prefix end
    local function key(p)
        return math.floor(p.X/1.1+.5).."/"..math.floor(p.Y+.5).."/"..math.floor(p.Z/1.1+.5)
    end
    local distances={reach,reach*.86,reach*.69,reach*.5,reach*.29}
    local queue={{p=origin,score=0,cost=0}}
    local seen={[key(origin)]=true}
    for iteration=1,48 do
        if #queue==0 or not V.planning(run) or not parkour then return end
        if iteration%2==0 then
            Run.Heartbeat:Wait()
            if not V.planning(run) then return end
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
    if steps and steps.bridge then
        -- Coarse island connectivity alone does not certify the bridge width.
        local at=feet(run.root)
        for _,step in ipairs(steps) do
            if not V.walkStrip(at,step.p,.55) then steps=nil break end
            at=step.p
        end
    end
    if not steps or not valid(run) or (run.followChanged and run.followChanged()) then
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
    run.plan,run.contact,run.adjustment={},nil,nil
    for i,p in ipairs(route) do run.plan[i]={p=p-up*lift} end
    brake()
    for i,p in ipairs(route) do
        run.planIndex,run.steerTarget=i,run.plan[i].p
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
                if run.followChanged and run.followChanged() then break end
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

local humanStatus="A detour needs another enabled point"
local function reportHuman(text)
    humanStatus=text
end
-- Sample once per choice, using only other living characters replicated here.
-- Cache only for labels. Travel and random draws always take a fresh sample.
function V.population()
    local positions={characters={}}
    for _,p in ipairs(Players:GetPlayers()) do
        local teammate=player.Team and player.Team==p.Team and not player.Neutral and not p.Neutral
        if p~=player and not (teammate and V.settings.peopleFilter=="Opponents") then
            local char=p.Character
            local root=char and char:FindFirstChild("HumanoidRootPart")
            local h=char and char:FindFirstChildOfClass("Humanoid")
            if root and root.Parent and h and h.Health>0 then
                local height=h.HipHeight or 0
                local lift=height>0 and root.Size and height+root.Size.Y*.5 or 3
                positions[#positions+1]=root.Position-up*lift
                positions.characters[#positions]=char
            end
        end
    end
    return positions
end
-- Share one snapshot across the map, routing guard and status panel for a
-- single 5 Hz update. Interactive picks and new walks still sample afresh.
function V.displayPopulation()
    if not V.sampling then return V.population() end
    if not V.people then V.people=V.population() end
    return V.people
end
-- The comparison must use the same geometry for idle and unplanned routes.
-- Recordings use their saved polyline, individual points the direct approach.
function V.corridor(item,pos)
    if V.settings.peopleScope=="Point" then return {pos} end
    if not item.steps then
        local _,r=rig()
        return r and {feet(r),pos} or {pos}
    end
    local path={}
    for _,n in ipairs(item.steps) do
        if n.jump and n.from then path[#path+1]=n.from end
        path[#path+1]=n.pos
    end
    return path
end
function V.inRange(v,path,r)
    local a=path[1]
    if (v-a).Magnitude<=r then return true end
    -- Long recordings may have hundreds of contacts. Reject runs of
    -- sixteen segments at a time when the player is outside their bounds.
    if #path>32 and not path.bounds then
        path.bounds={}
        for first=2,#path,16 do
            local p=path[first-1]
            local x1,x2,z1,z2=p.X,p.X,p.Z,p.Z
            for j=first,math.min(first+15,#path) do
                p=path[j]
                x1,x2=math.min(x1,p.X),math.max(x2,p.X)
                z1,z2=math.min(z1,p.Z),math.max(z2,p.Z)
            end
            path.bounds[first]={x1,x2,z1,z2}
        end
    end
    local i=2
    while i<=#path do
        local box=path.bounds and path.bounds[i]
        if box and (v.X<box[1]-r or v.X>box[2]+r or v.Z<box[3]-r or v.Z>box[4]+r) then
            i=i+16
            a=path[i-1]
        else
            local b=path[i]
            -- Cheap rejection for long recordings before projecting onto a segment.
            if v.X>=math.min(a.X,b.X)-r and v.X<=math.max(a.X,b.X)+r
                and v.Z>=math.min(a.Z,b.Z)-r and v.Z<=math.max(a.Z,b.Z)+r then
                local d=b-a
                local t=math.clamp((v-a):Dot(d)/math.max(d:Dot(d),1e-9),0,1)
                if (v-(a+d*t)).Magnitude<=r then return true end
            end
            a,i=b,i+1
        end
    end
    return false
end
function V.nearCount(item,positions)
    local pos=resolve(item)
    if not pos then return nil end
    if positions and positions[item] then return positions[item] end
    local path=V.corridor(item,pos)
    local n=0
    for _,v in ipairs(positions or V.population()) do
        if V.inRange(v,path,V.settings.peopleRadius) then n=n+1 end
    end
    if positions then positions[item]=n end
    return n
end
function V.allows(item,positions)
    local s=V.settings
    local filter=s.peopleRule
    if filter=="Any" or item.kind then return true end
    local n=V.nearCount(item,positions)
    if not n then return false end
    if filter=="At most" then return n<=s.peopleMax end
    if filter=="At least" then return n>=s.peopleMin end
    if filter=="Exactly" then return n==s.peopleMin end
    return n>=s.peopleMin and n<=s.peopleMax
end
V.visits={}
function V.onVisit(item)
    if not item.id then return end
    table.insert(V.visits,item.id)
    if #V.visits>12 then table.remove(V.visits,1) end
end
function V.drawSpot(choices,positions,random)
    local s=V.settings
    if #choices==1 or (not s.fairShuffle and (s.peopleBias=="None" or s.peopleBoost==1 and not s.strictPick)) then
        return random(#choices)
    end
    local low,high,counts=math.huge,0,{}
    for i,batch in ipairs(choices) do
        local n=s.peopleBias~="None" and V.nearCount(V.lookup(list,batch[1]),positions) or 0
        low,high,counts[i]=math.min(low,n),math.max(high,n),n
    end
    local total=0
    for i,n in ipairs(counts) do
        local score=low==high and 1 or (s.peopleBias=="More" and n-low or high-n)/(high-low)
        local weight=1+score*(s.peopleBoost-1)
        if s.strictPick and score<1 then weight=0 end
        if s.fairShuffle then
            local cost=0
            for j,id in ipairs(V.visits) do
                if table.find(choices[i],id) then cost=cost+(12-#V.visits+j)/12 end
            end
            weight=weight/(1+cost*2)
        end
        total=total+weight
        counts[i]=total
    end
    local ticket=random()*total
    for i,weight in ipairs(counts) do if ticket<weight then return i end end
    return #choices
end
function V.crowdSwitch(item)
    local s,now=V.settings,os.clock()
    if not s.crowdSwitch or not item or item.kind then return end
    local positions=V.displayPopulation()
    local allowed=V.allows(item,positions)
    if allowed and now<(V.crowdCheck or 0) then return end
    V.crowdCheck=now+.6
    local best=V.nearCount(item,positions)
    local more=s.peopleBias=="More"
    if not best or allowed and (now<(V.crowdNext or 0) or
        (more and best>=s.crowdThreshold or not more and best<=s.crowdThreshold)) then return end
    local choice
    for _,r in ipairs(list) do
        if r~=item and r.enabled and V.allows(r,positions) then
            local n=V.nearCount(r,positions)
            if n and (not choice and not allowed or more and n>best or not more and n<best) then
                choice,best=r,n
            end
        end
    end
    if choice then
        V.batch,V.crowdNext=nil,now+s.crowdCooldown
        return choice
    end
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
    local positions=V.settings.peopleRule~="Any" and V.population()
    run.via=detour(list,run.item,at,goal,100,function(item)
        if V.allows(item,positions) then return resolve(item) end
    end,math.random)
    reportHuman(run.via and "Detour to "..run.via.name or "No nearby enabled point · staying on route")
    return run.via~=nil
end
-- A coarse route is a hypothesis only. Require a swept strip on solid ground
-- before removing a bend, and check it again as the character approaches it.
function V.walkStrip(a,b,width,ray)
    ray=ray or cast
    local span=flat(b-a)
    local size=span.Magnitude
    if math.abs(a.Y-b.Y)>size*.55+.25 then return false end
    local side=size>.01 and Vector3.new(-span.Z,0,span.X).Unit or Vector3.new(1,0,0)
    local count=math.max(1,math.ceil(size/.55))
    for _,lane in ipairs({0,-1,1}) do
        local p=a+side*(width*lane)
        if size>.05 and (ray(p+up*.95,b-a) or ray(p+up*4.3,b-a)) then return false end
        for i=0,count do
            local q=p+(b-a)*(i/count)
            local hit=ray(q+up*.68,up*(-1.36))
            if hit then
                if hit.Normal.Y<.76 or ray(hit.Position+up*.18,up*4.7) then return false end
            elseif not V.seam(q,span,ray) or ray(q+up*.18,up*4.7) then return false end
        end
    end
    return true
end

-- Bidirectional best-first search for connected floor. Unlike the local jump
-- scan it can leave the start/goal corridor, even going behind either endpoint.
-- Keep the coarse search cheap and validate the chosen path at foot scale.
function V.walkNetwork(run,origin,goal,alive)
    alive=alive or function() return valid(run) end
    if math.abs(goal.Y-origin.Y)>math.max(16,flat(goal-origin).Magnitude*.55) then return end
    local spent,frame=0,0
    local cancelled=false
    -- A controller can stall where the navmesh and rays still report free
    -- space. Temporarily route around the failed stride in this run only.
    local avoid=run.blockedWalk
    if avoid and (avoid.expires<=os.clock() or (goal-avoid.p).Magnitude<1.4
        or (origin-avoid.p).Magnitude<1.4) then avoid=nil end
    local function ray(p,d)
        if cancelled then return end
        spent,frame=spent+1,frame+1
        if frame>=340 then
            frame=0
            Run.Heartbeat:Wait()
            if spent>=20400 or not alive() then cancelled=true return end
        end
        return cast(p,d)
    end
    local function floor(q)
        if avoid and (q-avoid.p).Magnitude<1.4 then return end
        local f=ray(q+up*1.18,up*(-2.36))
        if f and f.Normal.Y>=.76 then return f.Position end
    end
    if not alive() or not floor(origin) or not floor(goal) then return end
    local function straight(a,b)
        if avoid then
            local d=b-a
            local t=math.clamp((avoid.p-a):Dot(d)/math.max(.001,d:Dot(d)),0,1)
            if (a+d*t-avoid.p).Magnitude<1.4 then return false end
        end
        return V.walkStrip(a,b,.68,ray) and not cancelled
    end
    local function append(plan,a,b)
        local n=math.max(1,math.ceil((b-a).Magnitude/23))
        for i=1,n do table.insert(plan,{p=a+(b-a)*(i/n)}) end
    end
    if straight(origin,goal) then
        local plan={bridge=true,direct=true}
        append(plan,origin,goal)
        return plan
    end
    local function push(heap,node)
        local i=#heap+1
        while i>1 do
            local k=math.floor(i/2)
            if heap[k].score<=node.score then break end
            heap[i],i=heap[k],k
        end
        heap[i]=node
    end
    local function pop(heap)
        local best,last=heap[1],table.remove(heap)
        if #heap>0 then
            local i=1
            while 2*i<=#heap do
                local k=i*2
                if k<#heap and heap[k+1].score<heap[k].score then k=k+1 end
                if last.score<=heap[k].score then break end
                heap[i],i=heap[k],k
            end
            heap[i]=last
        end
        return best
    end
    -- A grid sample near a lip may be supported only on one side. Move
    -- candidate bends toward the middle of the floor, never off its edge.
    local dirs={Vector3.new(1,0,0),Vector3.new(-1,0,0),Vector3.new(0,0,1),Vector3.new(0,0,-1)}
    local function center(p)
        local bias=Vector3.zero
        for _,d in ipairs(dirs) do
            if not floor(p+d*1.15) then bias=bias-d end
        end
        if bias.Magnitude>0 then
            local inward=bias.Unit
            local lo,hi=0,1.2
            for _=1,4 do
                local mid=(lo+hi)/2
                if floor(p-inward*mid) then lo=mid else hi=mid end
            end
            return floor(p+inward*math.max(0,1.05-lo)) or p
        end
        return p
    end
    local function simplify(left,right)
        local path={}
        while left do table.insert(path,left) left=left.prev end
        for i=1,math.floor(#path/2) do
            local j=#path-i+1
            path[i],path[j]=path[j],path[i]
        end
        while right do table.insert(path,right) right=right.prev end
        local points={origin}
        for i=2,#path-1 do points[i]=center(path[i].p) end
        points[#path]=goal
        local plan={bridge=true}
        local i=1
        while i<#path and not cancelled do
            local a=points[i]
            local j=math.min(i+12,#path)
            local far=j
            while j>i and not straight(a,points[j]) do
                far=j
                j=math.floor((i+j)/2)
            end
            if j>i then
                if j<far then
                    for k=far-1,j+1,-1 do
                        if straight(a,points[k]) then j=k break end
                    end
                end
                append(plan,a,points[j])
            else
                -- A coarse diagonal can clip the inside corner where a thin
                -- deck joins a broad platform. Align on the deck before turning.
                for k=math.min(#path,i+3),i+1,-1 do
                    local b=points[k]
                    local function bend(q)
                        local at=floor(q)
                        if at and straight(a,at) and straight(at,b) then
                            append(plan,a,at)
                            append(plan,at,b)
                            j=k
                            return true
                        end
                    end
                    local d=b-a
                    if bend(a+Vector3.new(d.X,0,0)) or bend(a+Vector3.new(0,0,d.Z)) then break end
                    local from=points[math.max(1,i-3)]
                    local to=points[math.min(#path,k+3)]
                    if (b-to).Magnitude>1 and bend(b+(b-to).Unit*(d.Magnitude+.5)) then break end
                    if (a-from).Magnitude>1 and bend(a+(a-from).Unit*(d.Magnitude+.5)) then break end
                end
                if j==i then return nil,path[i+1] end
            end
            i=j
        end
        if not cancelled then return plan end
    end
    -- Vary the grid on retries so a rail or seam which coincided with every
    -- sample of a narrow deck does not keep defeating the same search.
    local pitch=({2,1.45,1.75})[1+(run.retries or 0)%3]
    local gx=math.floor((goal.X-origin.X)/pitch+.5)
    local gz=math.floor((goal.Z-origin.Z)/pitch+.5)
    local function id(x,z) return x*65536+z end
    local offsets={{1,0},{0,1},{-1,0},{0,-1},{1,1},{1,-1},{-1,1},{-1,-1}}
    local excluded={}
    local function search()
        local a={x=0,z=0,p=origin,side=1,cost=0}
        local b={x=gx,z=gz,p=goal,side=2,cost=0}
        local queues={{a},{b}}
        local visited={[0]=a,[id(gx,gz)]=b}
        for i=1,5200 do
            local side=1+i%2
            local heap=queues[side]
            if #heap==0 or cancelled then return end
            local node=pop(heap)
            local dest=side==1 and goal or origin
            for _,d in ipairs(offsets) do
                local x,z=node.x+d[1],node.z+d[2]
                local k=id(x,z)
                local known=visited[k]
                if known then
                    if known.side~=side and math.abs(known.p.Y-node.p.Y)<=1.18 then
                        if side==1 then return simplify(node,known) end
                        return simplify(known,node)
                    end
                elseif known==nil and not excluded[k] then
                    local q=Vector3.new(origin.X+pitch*x,node.p.Y,origin.Z+pitch*z)
                    local p=floor(q)
                    if p and not ray(p+up*.18,up*4.7) then
                        local cost=node.cost+(p-node.p).Magnitude
                        local nextNode={p=p,x=x,z=z,side=side,prev=node,cost=cost,score=cost+1.2*(dest-p).Magnitude}
                        visited[k]=nextNode
                        push(heap,nextNode)
                    else
                        visited[k]=false
                    end
                end
            end
        end
    end
    -- A missed rail or gap can invalidate a coarse connection. Remove that
    -- bend and give another connection a chance within the same ray budget.
    for _=1,3 do
        local plan,bad=search()
        if cancelled or not alive() then return end
        if plan or not bad or not bad.prev then return plan end
        excluded[id(bad.x,bad.z)]=true
    end
end

function V.crossNetwork(run,target,goal)
    local function alive()
        if not valid(run) or (run.followChanged and run.followChanged()) then return false end
        local dest=resolve(target)
        return dest and (dest-goal).Magnitude<2
    end
    run.phase="Checking connected floor"
    run.plan,run.planIndex=nil,nil
    local plan=V.walkNetwork(run,feet(run.root),goal,alive)
    if not plan or not alive() then return false end
    run.plan,run.phase=plan,"Following floor"
    for i,step in ipairs(plan) do
        run.planIndex=i
        local p=feet(run.root)
        local nextStep=plan[i+1]
        local straight=nextStep and (step.p-p).Magnitude>.1 and (nextStep.p-step.p).Magnitude>.1
            and (step.p-p).Unit:Dot((nextStep.p-step.p).Unit)>.9985
        local style=plan.direct and (not run.item.steps or run.styleAllowed)
            and V.variation(run,p,step.p,nextStep and goal)
        local nextCheck,lost=0,nil
        local function changed()
            if not alive() then return true end
            if not grounded(run.h) then
                if style and style.hopping then return false end
                -- FloorMaterial can flicker at a seam. A brief grace period
                -- still requires the live strip check on *every* such frame.
                lost=lost or os.clock()
                if os.clock()-lost>.12 then return true end
                nextCheck=0
            else lost=nil end
            if os.clock()<nextCheck then return false end
            nextCheck=os.clock()+.10
            local p=feet(run.root)
            local d=step.p-p
            local look=math.max(3,run.h.WalkSpeed*.3)
            return not V.walkStrip(p,d.Magnitude>look and p+d.Unit*look or step.p,.48)
        end
        say("Walking  ·  "..i.."/"..#plan.."  ·  "..run.label)
        if not V.walkStrip(p,step.p,.52) or not V.steer(run,step.p,false,changed,not straight,false,style,
            false,not plan.direct and not straight) then
            run.plan,run.planIndex=nil,nil
            if valid(run) then brake() end
            return false,"Floor changed"
        end
    end
    run.plan,run.planIndex=nil,nil
    return alive() and (feet(run.root)-goal).Magnitude<1.6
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
            if not V.planning(run) or not parkour or (run.followChanged and run.followChanged()) then return {} end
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
        if not V.steer(run,b,false,nil,false,false,V.variation(run,a,b,target.pos)) then return false end
    end
    return false
end
function V.waypointFloor(a,b)
    local hit=cast(b+up*1.5,up*(-3))
    return hit and hit.Normal.Y>.55 or not hit and V.seam(b,flat(b-a),cast)
end
function V.navigate(run,target,precise,canDetour)
    local reason = "Unreachable"
    run.seat=target.seat
    local retry=run.retrying and not target.approach and not target.takeoff and not target.seat and target~=run.via
    local checkedFrom
    for attempt=1,((target.approach or retry) and 1 or 3) do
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
        if retry then
            -- Re-scan from the actual footing before repeating a failed mesh
            -- request. Retain the mesh for climbs and other useful detours.
            checkedFrom=feet(run.root)
            run.strategyNote="Retry • alternate floor scan"
            local reached,why=V.crossNetwork(run,target,goal)
            if reached then return true end
            if not valid(run) or (run.followChanged and run.followChanged()) then return false,"Path changed" end
            if why then return false,why end
            local dest=resolve(target)
            if not dest or (dest-goal).Magnitude>=2 then return false,"Target moved" end
        end
        run.phase="Pathfinding"
        run.plan,run.planIndex=nil,nil
        local path
        local ok = pcall(function()
            path=PF:CreatePath({AgentCanJump=parkour,AgentCanClimb=true,WaypointSpacing=4})
            path:ComputeAsync(run.root.Position,goal)
        end)
        if not valid(run) or (run.followChanged and run.followChanged()) then
            if path then path:Destroy() end
            return false,"Path changed"
        end
        if ok and path.Status == Enum.PathStatus.Success then
            local pts = path:GetWaypoints()
            local index, blocked = 2,false
            run.block = path.Blocked:Connect(function(n) if n>=index then blocked=true end end)
            local function changed()
                local loc = resolve(target)
                return blocked or not loc or (loc-goal).Magnitude>3
                    or (target==run.via and (not human or chance==0 or not target.enabled or not table.find(list,target)))
            end
            run.plan,run.planIndex,run.contact={},2,nil
            -- A mesh jump is a suggestion. A later sweep certifies each
            -- walking segment, or hands the crossing to the platform planner.
            for j,pt in ipairs(pts) do run.plan[j]={p=pt.Position} end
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
                local gap=not climb and grounded(run.h) and V.needsJump(anchor,node.Position)
                local marked=not climb and node.Action==Enum.PathWaypointAction.Jump
                local unsupported=not climb and not V.waypointFloor(anchor,node.Position)
                local jump=gap and target.approach and parkour and flat(node.Position-anchor).Magnitude<=5
                -- Brake one waypoint before a stale navmesh walks off a lip.
                local after=pts[n+1]
                if not climb and not jump and after and after.Action==Enum.PathWaypointAction.Walk
                    and after.Label~="Climb" and math.abs(after.Position.Y-node.Position.Y)<1.2
                    and not V.waypointFloor(node.Position,after.Position) then
                    unsupported=true
                end
                -- Check for connected floor *before* taking even a short
                -- mesh jump. Let the measured planner choose the actual lip.
                if unsupported or (gap and not jump) or (marked and not V.walkStrip(anchor,node.Position,.52)) then
                    reason="Aligning takeoff"
                    reached=false
                    break
                end
                run.planIndex=n
                run.plan[n].jump=jump
                run.progress = n.."/"..#pts
                say(run.label.."  ·  "..run.progress)
                local style=not jump and not climb and not target.seat
                    and (not run.item.steps or run.styleAllowed)
                    and (n==#pts or pts[n+1].Action==Enum.PathWaypointAction.Walk)
                    and V.variation(run,anchor,node.Position,pts[n+1] and goal)
                reached,reason = V.steer(run,node.Position,jump,changed,precise and n==#pts,climb,style)
                if intended(run) then break end
                if not reached then break end
                if canDetour and n>=math.ceil(#pts/2) and n<#pts and not jump and not climb
                    and pts[n+1].Action==Enum.PathWaypointAction.Walk
                    and V.tryDetour(run,resolve(run.item) or goal) then break end
                n=n+1
            end
            run.plan,run.planIndex=nil,nil
            run.block:Disconnect()
            run.block=nil
            path:Destroy()
            if not valid(run) then return false,"Cancelled" end
            brake()
            if intended(run) then return true end
            if run.via and canDetour then return true,"Detour" end
            local dest = resolve(target)
            if reached and dest and (feet(run.root)-dest).Magnitude <= (precise and 1.6 or 2.8) then return true end
            if reason=="Aligning takeoff" or reason=="Missed landing" or reason=="Walk blocked" then break end
            reason = reason or "Endpoint out of reach"
        else
            if path then path:Destroy() end
            reason="No connected path"
            if attempt>=2 then break end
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
    if not target.takeoff and not target.seat and (not checkedFrom or (feet(run.root)-checkedFrom).Magnitude>1) then
        local reached,why=V.crossNetwork(run,target,goal)
        if reached then return true end
        if not valid(run) or (run.followChanged and run.followChanged()) then return false,"Path changed" end
        if why then return false,why end
        if not resolve(target) or (resolve(target)-goal).Magnitude>=2 then return false,"Target moved" end
    end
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
        for _=1,(run.item.steps and not run.crossing and 2 or 14) do
            local key=string.format("%.0f/%.0f/%.0f",launchAt.X*.5,launchAt.Y,launchAt.Z*.5)
            if visits[key] then run.parkourIssue="Repeated landing" break end
            visits[key]=true
            local arrived=V.traverse(run,target,goal)
            run.plan,run.planIndex=nil,nil
            run.label=label
            if run.followChanged and run.followChanged() then return false,"Target moved" end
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
            if human and chance>0 and via.enabled and table.find(list,via) and V.allows(via) then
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
            local score=d+(V.rule(run.item,"entry")=="Smart" and (i-first)*1.5 or 0)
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
-- Use the game's visible prompts and normal input lifecycle. A prompt remains
-- owned by one run, including when Stop interrupts the hold.
V.shownPrompts={}
function V.releasePrompt(token)
    local hold=V.holdToken
    if not hold or token and hold~=token then return end
    V.holdToken=nil
    pcall(function() hold.prompt:InputHoldEnd() end)
end
function V.watchPrompts()
    local service=game:GetService("ProximityPromptService")
    if not service or not service.PromptShown then return end
    V.promptsAvailable=true
    listen(service.PromptShown,function(p) V.shownPrompts[p]=true end)
    listen(service.PromptHidden,function(p)
        V.shownPrompts[p]=nil
        if V.holdToken and V.holdToken.prompt==p then V.releasePrompt() end
    end)
end
function V.nearestPrompt(run,seen)
    local best,distance
    local arrival=seen and V.rule(run.item,"interactEnd") and resolve(run.item)
    for p in pairs(V.shownPrompts) do
        local obj=p.Parent
        if obj and p.Enabled and (not seen or not seen[p]) then
            local pos
            if obj:IsA("Attachment") then pos=obj.WorldPosition
            elseif obj:IsA("BasePart") then pos=obj.Position
            elseif obj:IsA("Model") then pos=obj:GetPivot().Position end
            if pos and (not arrival or flat(pos-arrival).Magnitude>3 or math.abs(pos.Y-arrival.Y)>6) then
                local d=(pos-run.root.Position).Magnitude
                if d<=p.MaxActivationDistance and (not best or d<distance) then best,distance=p,d end
            end
        end
    end
    return best
end
function V.usePrompt(run,p)
    if V.holdToken or not valid(run) or not V.shownPrompts[p] then return false end
    local token={prompt=p}
    V.holdToken=token
    local duration=math.max(p.HoldDuration,V.rule(run.item,"interactHold"))
    local ok=pcall(function() p:InputHoldBegin() end)
    if ok then
        local untilTime=os.clock()+duration
        while valid(run) and V.holdToken==token and os.clock()<untilTime do
            if not p.Parent or not p.Enabled then break end
            Run.Heartbeat:Wait()
        end
    end
    V.releasePrompt(token)
    return ok and valid(run)
end
function V.pathPrompt(run)
    if not valid(run) or run.arriving or run.recovering or run.flight or run.tween or not grounded(run.h)
        or V.holdToken or not V.rule(run.item,"interactPath") then return end
    local pos=resolve(run.item)
    if pos and V.rule(run.item,"interactEnd") and (pos-feet(run.root)).Magnitude<3 then return end
    run.usedPrompts=run.usedPrompts or {}
    local p=V.nearestPrompt(run,run.usedPrompts)
    if p then
        run.usedPrompts[p]=true
        task.spawn(function()
            if valid(run) and not run.arriving and not run.flight and not run.tween and not run.recovering then
                brake()
                V.usePrompt(run,p)
            end
        end)
    end
end
function V.endPrompts(run,item)
    if not V.rule(item,"interactEnd") or not V.promptsAvailable then return end
    run.phase="Interacting"
    local count=V.rule(item,"interactCount")
    for i=1,count do
        local p,deadline=nil,os.clock()+.65
        repeat
            if not valid(run) then return end
            if not V.holdToken then p=V.nearestPrompt(run) end
            if not p then Run.Heartbeat:Wait() end
        until p or os.clock()>=deadline
        if not p then return end
        say("Interacting  ·  "..i.."/"..count)
        if not V.usePrompt(run,p) then return end
        if i<count and not waitFor(run,.3) then return end
    end
end

-- Check the return trip and braking room beyond both ends. Recheck
-- during a ground step as a platform can move after the first probe.
function V.idleSafe(a,b,h,leap)
    local d=flat(b-a)
    if d.Magnitude<.15 then return false end
    local margin=math.max(1.25,h.WalkSpeed*.14)
    return V.openFloor(a-d.Unit*margin,b+d.Unit*margin,1.35,leap or 5)
end
function V.idleMove(run,home,look)
    local r=run.root
    local forward=V.rule(run.item,"idleForward")
    local distance=V.rule(run.item,"idleDistance")
    local dir=forward and r.CFrame and r.CFrame.LookVector
    local q
    if forward then
        if not dir or flat(dir).Magnitude<.05 then return end
        q=home+flat(dir).Unit*distance
    else
        q=V.offset(home,distance)
    end
    if not q or (q-home).Magnitude<.49 or not V.idleSafe(home,q,run.h) then return end
    if not forward and math.random(4)==1 then
        V.face(run,q-home)
        reportHuman("Looked around")
        return
    end
    local leap=math.random(100)<=V.rule(run.item,"idleJump")
    if leap then
        local v,g,rise=V.motion(run.h)
        local ahead=home+(q-home).Unit*(run.h.WalkSpeed*2*v/g+3)
        if V.idleSafe(home,ahead,run.h,5.5+rise) then q=ahead else leap=false end
    end
    local function edge()
        return not grounded(run.h) or not V.idleSafe(home,q,run.h)
    end
    if leap and not V.steer(run,home+(q-home).Unit,false,edge,true) then return end
    local check
    if not leap then check=edge end
    if not V.steer(run,q,leap,check,true) or edge() then return end
    if not V.steer(run,home,false,edge,true) then return end
    reportHuman(leap and "Forward hop and return" or "Stepped away and back")
    V.face(run,forward and dir or look)
end
function V.pointFacing(item,index)
    local path=item.steps
    if not path then return item.face end
    local delta=item.reverse and -1 or 1
    local i=index or (item.reverse and 1 or #path)
    if path[i+delta] then return path[i+delta].pos-path[i].pos end
    if item.face and not item.reverse then return item.face end
    return path[i].pos-path[i-delta].pos
end
function V.arrive(run,item)
    if not valid(run) then return end
    run.arriving=true
    brake()
    V.onVisit(item)
    local p=resolve(item)
    local look=V.pointFacing(item)
    local facing=V.rule(item,"facing")
    if facing=="Current" then look=nil
    elseif facing=="Target" then look=p and p-feet(run.root)
    elseif facing=="Nearby" then
        local a=math.random()*math.pi*2
        look=Vector3.new(math.sin(a),0,math.cos(a))
    end
    if not seated(run.h) and grounded(run.h) then V.face(run,look) end
    V.endPrompts(run,item)
    if not valid(run) then return end
    if V.atDestination then V.atDestination(run,item) end
    run.arriving,run.usedPrompts=nil,nil
    -- Idle never delays the next routine step.
    if item.seat or seated(run.h) or run.owner.kind or not grounded(run.h) then return end
    local home=feet(run.root)
    while valid(run) and human and V.rule(item,"idle") do
        run.phase="Idle"
        say("At "..item.name.." • idle")
        local untilTime=os.clock()+math.max(.6,V.time(V.rule(item,"idleTime")))
        repeat
            if not waitFor(run,.2) or not human or not V.rule(item,"idle") then return end
            if not stand(run) then return end
        until os.clock()>=untilTime
        if not grounded(run.h) or (feet(run.root)-home).Magnitude>1.4 then return end
        if math.random(100)<=V.rule(item,"idleChance") then
            V.idleMove(run,home,look)
            if not valid(run) then return end
            brake()
        end
    end
end

-- A frame recorded at the edge may be too early for the current avatar,
-- or just outside the pad when the floor signal lagged. Keep deliberate
-- short jumps (including jumps on flat ground). Measure difficult gaps
-- from the current footing just like a picked platform, without changing
-- saved points, waits, seats or the reverse playback order.
function V.recordedJump(run,step)
    local at=feet(run.root)
    local from,goal=step.from,step.pos
    if run.retrying and (at-goal).Magnitude<(at-from).Magnitude and V.safeFinish(run.root,goal) then
        return V.steer(run,goal,false,nil,true)
    end
    local span=flat(goal-from)
    local function contact(p)
        local f=cast(p+up*.8,up*(-1.6))
        if f and f.Normal.Y>.7 and not cast(f.Position+up*.15,up*4.5) then return f.Position end
    end
    local landing=contact(goal)
    if not landing and span.Magnitude>.1 then
        local d=span.Unit
        local side=Vector3.new(-d.Z,0,d.X)
        for _,distance in ipairs({.3,.65,1}) do
            landing=contact(goal+d*distance) or contact(goal+side*distance) or contact(goal-side*distance)
            if landing then break end
        end
    end
    if not landing then return false,"Recorded landing unavailable" end
    local v,g=V.motion(run.h)
    local disc=v*v-2*g*(landing.Y-from.Y)
    local range=disc>=0 and run.h.WalkSpeed*(v+math.sqrt(disc))/g or 0
    local uncertain=not contact(from) or (landing-goal).Magnitude>.1
        or (span.Magnitude>range*.78 and V.needsJump(from,landing))
        or run.retrying or run.replanIndex==run.index
    if parkour and uncertain then
        run.crossing=true
        run.strategyNote="Measuring recorded crossing"
        local ok,msg=V.navigate(run,{pos=landing},true,false)
        run.crossing=nil
        return ok,msg
    end
    local lip,land,back=V.adjust(run,from,landing,true)
    local strategy=run.strategy
    run.strategy=nil
    if back and V.safeFinish(run.root,back) then V.steer(run,back,false,nil,true,false,nil,false,true) end
    local ok,msg=V.navigate(run,{pos=lip,takeoff=true},true,false)
    if not ok then return false,msg end
    run.strategy=strategy
    return V.steer(run,land,true,nil,true)
end

function V.travel(run)
    local item=run.item
    if not V.allows(item) then return false,"Nearby player limit" end
    run.recorded,run.destination,run.contact,run.steerTarget,run.adjustment=nil,nil,nil,nil,nil
    run.label=item.name
    if human and not run.tried then reportHuman("Looking for a safe midpoint") end
    if not item.steps then
        V.rebind(item)
        local target=item
        local radius=V.rule(item,"radius")
        if human and radius>0 and not item.seat and resolve(item) then
            local p=V.offset(resolve(item),radius)
            if p then target={pos=p} end
        end
        run.destination=target
        local ok,msg=V.walkLeg(run,target,target~=item,not item.seat)
        if ok then V.sitAt(run,item.seat) V.arrive(run,item) end
        return ok,msg
    end
    local steps=playback(item)
    run.recorded=steps
    local entry=V.rule(item,"entry")
    if not run.entryChecked and (run.nearest or (run.index==1 and entry=="Nearest")) then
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
            ok,msg=V.recordedJump(run,step)
        elseif step.takeoff and not (step.wait or step.interval or step.seat)
            and steps[run.index+1] and steps[run.index+1].jump
            and (steps[run.index+1].from-step.pos).Magnitude<.1
            and (V.safeFinish(run.root,step.pos) or not V.waypointFloor(feet(run.root),step.pos)) then
            -- The next edge already owns the approach. Don't brake twice
            -- on the lip, or try to reach a stale contact over empty space.
            ok=true
        else
            local following=steps[run.index+1]
            local safe=not step.takeoff and not step.seat and not (following and following.jump)
            local middle=run.index>=math.max(2,math.ceil(#steps/2))
            local exact=step.takeoff or (following and following.jump) or run.index==#steps
            local smart=run.index==1 and entry=="Smart" and not step.seat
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
    if not valid(run) then return false,"Cancelled" end
    V.arrive(run,item)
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
-- Proximity alone is ambiguous across railings, pits and stacked floors.
-- Split long radii into checked strips and cache only small changes to the
-- same chord. A fresh check is always required to complete Follow Once.
function V.followStrip(a,b,old,now)
    if old and now<old.expires and (a-old.a).Magnitude<.24 and (b-old.b).Magnitude<.24 then
        return old.clear,old
    end
    local d=b-a
    local length=flat(d).Magnitude
    local clear=math.abs(d.Y)<1.4 and length<=85
    if clear and length<.15 then
        clear=math.abs(d.Y)<.55 and not cast(a+up*.25,up*4.8)
    elseif clear then
        local n=math.ceil(length/24)
        for i=1,n do
            if not V.openFloor(a+d*((i-1)/n),a+d*(i/n),1.05,4.8) then clear=false break end
        end
    end
    return clear,{a=a,b=b,expires=now+.15,clear=clear}
end

-- Plan only when the next few strides cannot safely track the target.
-- Approach the same side first. A point must connect to the other player,
-- not merely be on the correct circle on our side of a wall.
function V.followAround(run,p,ch,r,h,center,outside,desired)
    local from=feet(run.root)
    local side=Vector3.new(-outside.Z,0,outside.X)
    local angle=run.followAngle or 0
    local limit=math.clamp((from-center).Magnitude*.32,6,20)
    local lastCheck,left=0,false
    run.followChanged=function()
        if left or not r.Parent or p.Character~=ch or h.Health<=0 then return true end
        if os.clock()>=lastCheck then
            lastCheck=os.clock()+.12
            if V.findPlayer(p.UserId)~=p then left=true return true end
            run.followCenter=feet(r)
        end
        return flat(r.Position-center).Magnitude>limit or math.abs(run.followCenter.Y-center.Y)>3
    end
    local ok,tries=false,0
    for _,turn in ipairs({0,.78,-.78,1.57,-1.57,math.pi}) do
        local a=angle+turn
        local axis=outside*math.cos(a)+side*math.sin(a)
        local inset=math.min(desired*.45,V.settings.nearby*.65)
        for _,radius in ipairs({desired,desired-inset}) do
            local q=center+axis*radius
            local hit=cast(q+up*1.2,up*(-2.4))
            if hit and hit.Normal.Y>.75 and V.followStrip(hit.Position,center,nil,os.clock()) then
                run.followAngle=a
                tries=tries+1
                ok=V.navigate(run,{pos=hit.Position},true,false)
                break
            end
        end
        if ok or tries>=3 or not valid(run) or run.followChanged() then break end
    end
    local moved=valid(run) and run.followChanged()
    run.followChanged,run.plan,run.planIndex=nil,nil,nil
    return ok or moved
end

function V.trackPlayer(run,s,desired)
    local friend=V.findPlayer(s.user)
    local held,settling,closing,waiting=false,nil,false,false
    local previous,lastTime,lastChar,corridor,sweep
    local nextCheck,rate,inRange=0,0,nil
    local outside=Vector3.new(1,0,0)
    local lastMove,anchor=os.clock(),run.root.Position
    while valid(run) do
        local now=os.clock()
        if now>=nextCheck then
            nextCheck=now+.15
            friend=V.findPlayer(s.user)
        end
        if not friend then return false,"Player left",true end
        local ch=friend.Character
        local r=ch and ch:FindFirstChild("HumanoidRootPart")
        local h=ch and ch:FindFirstChildOfClass("Humanoid")
        local floor=r and r.Parent and h and h.Health>0 and cast(r.Position,up*(-12))
        if not floor or floor.Normal.Y<.62 or (r.Position-floor.Position).Y>7 then
            if not waiting then
                brake()
                run.phase="Waiting for player"
                say("Waiting for "..friend.Name)
            end
            waiting,held,closing,settling=true,false,false,nil
            run.followCenter,run.steerTarget,previous,corridor=nil,nil,nil,nil
            rate=0
            if not waitFor(run,.12) then return false,"Cancelled" end
        elseif seated(run.h) or not grounded(run.h) then
            brake()
            if not V.onFloor(run) then return false,"Need ground or seat release" end
        else
            local at,center=feet(run.root),floor.Position
            local to=flat(center-at)
            local d=to.Magnitude
            if d>.1 then outside=to.Unit*(-1) end
            local error=d-desired
            local tolerance=V.settings.nearby
            local resume=tolerance+math.max(.65,tolerance*.28)
            local dt=now-(lastTime or now)
            if lastChar~=ch or dt>.3 or waiting then
                held,closing,settling,previous,corridor=false,false,nil,nil,nil
                rate,run.followAngle,inRange,sweep=0,nil,nil,nil
                lastMove,anchor=now,run.root.Position
            end
            -- A filtered radial speed matches a running player without
            -- steering around the circle in response to sideways motion.
            if previous and dt>.001 then
                local observed=math.clamp((previous-center):Dot(outside)/dt,-24,24)
                rate=rate+(observed-rate)*(1-math.exp(-12*dt))
            end
            waiting,previous,lastTime,lastChar=false,center,now,ch
            run.followCenter,run.followTolerance=center,tolerance
            local connected=false
            if math.abs(error)<=resume+1 then
                connected,corridor=V.followStrip(at,center,corridor,now)
            end
            local inBand=connected and math.abs(error)<=tolerance
            -- Finish a moving Once target only after sustained, reachable
            -- proximity. Do not repeatedly brake while it is pulling away.
            inRange=inBand and (inRange or now) or nil
            if not s.continuous and inRange and now-inRange>=.2 and V.followStrip(at,center,nil,now) then
                return true
            end
            local resting=inBand and (not closing or math.abs(error)<math.min(.42,tolerance*.4))
            local hold=(held or (settling and s.continuous)) and connected and math.abs(error)<=resume
            if hold or (resting and math.abs(rate)<1.5) then
                if not held and not settling then
                    brake()
                    run.phase="Near player"
                    run.steerTarget=nil
                    say("Near "..friend.Name.." • "..math.floor(d+.5).." studs")
                end
                settling=settling or now
                if s.continuous and now-settling>=.18 then held=true end
                closing=false
                lastMove,anchor=now,run.root.Position
            else
                if not closing then
                    run.label="Following "..friend.Name
                    say(run.label.." • "..string.format("%.1f",desired).." studs")
                end
                held,settling,closing=false,nil,true
                run.phase="Follow"
                local speed=math.max(1,run.h.WalkSpeed)
                local velocity=math.clamp((error*6+rate*.56)/speed,-1,1)
                local aim=outside*(-velocity)
                local blend=1-math.exp(-16*math.clamp(dt,.01,.12))
                if direction.Magnitude>.05 and aim:Dot(direction)>0 then
                    aim=direction+(aim-direction)*blend
                end
                -- Check the actual smoothed heading, including braking room.
                local horizon=math.max(2,speed*.32)
                local endpoint=at+aim*horizon
                local moved=flat(run.root.Position-anchor).Magnitude
                if moved>.4 or aim.Magnitude<.15 then
                    lastMove,anchor=now,run.root.Position
                end
                local safe=now-lastMove<.7 and (connected or math.abs(error)>resume+1 and error>0)
                if error<0 and not connected and d<=desired then
                    connected,corridor=V.followStrip(at,center,corridor,now)
                    safe=connected and now-lastMove<.7
                end
                if safe then safe,sweep=V.followStrip(at,endpoint,sweep,now) end
                if safe then
                    direction=aim
                    run.steerTarget=endpoint
                    run.followAngle=nil
                else
                    brake()
                    run.steerTarget=nil
                    local ok=V.followAround(run,friend,ch,r,h,center,outside,desired)
                    if not valid(run) then return false,"Cancelled" end
                    if not ok then return false,"No nearby footing" end
                    previous,corridor,rate,inRange,sweep=nil,nil,0,nil,nil
                    lastMove,anchor=os.clock(),run.root.Position
                    closing=false
                end
            end
            Run.Heartbeat:Wait()
        end
    end
    return false,"Cancelled"
end

function V.follow(run,s)
    if not run.followSample or run.followSample.step~=s then
        local cfg=V.settings
        local radius=cfg.varied and cfg.nearMin+math.random()*(cfg.nearMax-cfg.nearMin) or cfg.follow
        run.followSample={step=s,radius=radius}
    end
    run.followRadius=run.followSample.radius
    run.seat,run.noTween=nil,true
    local ok,message,terminal=V.trackPlayer(run,s,run.followRadius)
    if valid(run) and direction.Magnitude>0 then brake() end
    run.followCenter,run.followRadius,run.followTolerance,run.steerTarget=nil,nil,nil,nil
    run.noTween,run.followChanged,run.followAngle=nil,nil,nil
    if ok or terminal then run.followSample=nil end
    return ok,message,terminal
end
function V.hold(run,step)
    run.recorded,run.destination,run.contact,run.steerTarget,run.adjustment,run.plan=nil,nil,nil,nil,nil,nil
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
    local s=V.settings
    local positions=(s.peopleRule~="Any" or order=="Random" and s.peopleBias~="None") and V.population()
    local function eligible(r)
        return r and r.enabled and resolve(r) and V.allows(r,positions)
    end
    if order~="Random" or (#V.groups==0 and s.peopleBias=="None" and not s.fairShuffle) then
        V.batch=nil
        if order=="In order" then
            local index=table.find(list,previous) or ((table.find(list,selected) or 1)-1)
            for i=1,#list do
                local item=list[(index+i-1)%#list+1]
                if eligible(item) then return item end
            end
            return
        end
        local matches={}
        for _,r in ipairs(list) do if eligible(r) then matches[#matches+1]=r end end
        return choose(matches,order,selected,previous,math.random)
    end
    local function pull()
        while V.batch and #V.batch>0 do
            local r=V.lookup(list,table.remove(V.batch,1))
            if eligible(r) then return r end
        end
    end
    local item=pull()
    if item then return item end
    local seen,choices,prior={},{},nil
    for _,g in ipairs(V.groups) do
        local batch={}
        for _,key in ipairs(g.items) do
            local r=V.lookup(list,key)
            if not seen[key] and eligible(r) then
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
        if eligible(r) and not seen[r.id] then
            local batch={r.id}
            choices[#choices+1]=batch
            if r==previous then prior=batch end
        end
    end
    if #choices==0 then return end
    if #choices>1 and prior then
        local drop=true
        if s.strictPick and s.peopleBias~="None" then
            local n=V.nearCount(V.lookup(list,prior[1]),positions) or 0
            drop=false
            for _,batch in ipairs(choices) do
                local other=V.nearCount(V.lookup(list,batch[1]),positions) or 0
                if batch~=prior and (s.peopleBias=="More" and other>=n or s.peopleBias=="Fewer" and other<=n) then
                    drop=true break
                end
            end
        end
        if drop then table.remove(choices,table.find(choices,prior)) end
    end
    V.batch=choices[V.drawSpot(choices,positions,math.random)]
    return pull()
end

-- Arrival can leave a live macro with no movement worker.
-- A saved preference alone never starts idle playback.
function spawnState.schedule(state,item)
    if not V.rule(item,"switchRoutes") then state.switchAt=nil
    elseif not state.switchAt then
        state.switchAt=os.clock()+(state.switchLeft or math.max(1,V.time(V.rule(item,"switchTime"))))
        state.switchLeft=nil
    end
end
function V.atDestination(run,item)
    if run.owner.kind or run~=current then return end
    run.arrived=true
    spawnState.schedule(run,item)
end
function spawnState.keep(item)
    return not item.kind and (auto or V.rule(item,"switchRoutes") or V.settings.crowdSwitch or V.keepSessionArmed())
end
function spawnState.arm(item,run)
    if not V.contains(item) or not spawnState.keep(item) then return end
    if run then spawnState.schedule(run,item) end
    V.armed={item=item,char=player.Character,arrived=run~=nil,switchAt=run and run.switchAt}
end
function spawnState.nextRoute(item)
    local route=V.chooseNext(mode=="Random" and "Random" or "In order",item)
    if route and route~=item then return route end
end
function spawnState.monitor()
    local state=current or V.armed
    if not state or state.item.kind or state.recovering or state.arriving or current and current.owner.kind then return end
    local item=state.item
    if not V.contains(item) then stop("Route unavailable") return end
    if V.armed and not spawnState.keep(item) then
        V.armed=nil
        say("Arrived  ·  "..item.name)
        refresh()
        return
    end
    if state.arrived then
        spawnState.schedule(state,item)
        activity.show()
    end
    -- Do not interrupt takeoff, landing or a tween to change routes.
    local h=rig()
    if not h or not (grounded(h) or seated(h)) or state.flight or state.tween then return end
    if state.switchAt and os.clock()>=state.switchAt then
        local nextItem=spawnState.nextRoute(item)
        if nextItem then start(nextItem) return end
        state.switchAt=nil
        spawnState.schedule(state,item)
        say("No other eligible route • checking again")
    end
    if V.settings.crowdSwitch then
        local alternative=V.crowdSwitch(item)
        if alternative and alternative~=item then start(alternative) end
    end
end

local function saveProgress(run)
    return {item=run.owner,index=run.index,followSample=run.followSample,tried=run.tried,via=run.via,replanIndex=run.replanIndex,
        queue=run.queue,cursor=run.cursor,pass=run.pass,remaining=run.remaining,completed=run.completed,
        retrying=run.retrying,retries=run.retries}
end
local function pause()
    if current then
        paused=saveProgress(current)
        paused.switchLeft=current.switchAt and math.max(0,current.switchAt-os.clock())
    elseif pending then
        paused=pending.resume or {}
        paused.item=pending.item
        paused.waitKind=pending.kind
        paused.waitLeft=math.max(0,pending.delay-((pending.readyAt and os.clock()-pending.readyAt) or 0))
    elseif V.armed then
        paused={item=V.armed.item,armed=V.armed,switchLeft=V.armed.switchAt and math.max(0,V.armed.switchAt-os.clock())}
    else return end
    cancelRun()
    say("Paused  ·  "..paused.item.name)
    refresh()
end
-- Record one event per interrupted life, including a new death while
-- waiting for the previous countdown. Loading time never counts as a death.
function spawnState.death()
    local times=spawnState.deaths
    times[#times+1]=os.clock()
    if #times>20 then table.remove(times,1) end
end
function spawnState.delay(ticket)
    if ticket.kind=="start" then return 0 end
    local s=V.settings
    local time=ticket.baseDelay
    local deaths=spawnState.deaths
    local first=deaths[#deaths-s.deathCount+1]
    if first and os.clock()-first<=s.deathWindow then
        if s.deathBoost=="Immediate" then return 0 end
        if s.deathBoost=="Seconds" then return math.max(0,time-s.deathCut) end
        if s.deathBoost=="Percent" then return time*(100-s.deathPercent)/100 end
    end
    return time
end
function spawnState.redrawDelay()
    if pending and pending.kind~="start" then
        pending.baseDelay=respawnDelay()
        pending.delay=spawnState.delay(pending)
    end
end
-- Only Heartbeat advances the waiting ticket. Character events can arrive in
-- either order relative to health changes and an outstanding path request.
function spawnState.queue(item,kind,resume)
    cancelRun()
    paused,picking=nil,false
    pending={item=item,kind=kind,resume=resume,baseDelay=kind=="start" and 0 or respawnDelay()}
    pending.delay=spawnState.delay(pending)
    say("Waiting for character  ·  "..item.name)
    refresh()
end
function spawnState.interrupt(run)
    if current==run and not disposed then
        spawnState.death()
        if run.flight then
            V.endJump(run,run.h.Health<=0 and "death" or "interrupted")
        elseif run.lastOutcome and run.lastOutcome.fell and run.h.Health<=0 then
            run.lastOutcome.died=true
            V.dirty=V.dirty or os.clock()
        end
        -- A new avatar starts from spawn, not a recorded midair takeoff.
        -- Re-scan the interrupted jump on replay instead of repeating a bad takeoff.
        local policy=V.rule(run.item,"recovery")
        local item=run.owner
        local resume={index=1,followSample=run.followSample,replanIndex=run.index,queue=run.queue,cursor=run.cursor,pass=run.pass}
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
function spawnState.loseCharacter()
    if current then
        spawnState.interrupt(current)
    elseif V.armed then
        local owner=V.armed.item
        spawnState.death()
        local policy=V.rule(owner,"recovery")
        local item=owner
        if policy=="Next route" or policy=="Random route" then
            item=V.chooseNext(policy=="Random route" and "Random" or "In order",owner) or owner
        elseif auto and mode~="Single" then item=V.chooseNext(mode,owner) or owner
        elseif V.rule(owner,"switchRoutes") and not auto then item=spawnState.nextRoute(owner) or owner end
        spawnState.queue(item,"idle")
    elseif pending and pending.living then
        pending.readyAt,pending.living=nil,nil
        spawnState.death()
        pending.delay=spawnState.delay(pending)
    end
end
-- A streamed-out floor is not evidence of a void. The experience tags
-- a marker on safe footing and orients its front toward the drop.
function spawnState.recoveryTarget(run,action)
    local origin=feet(run.root)
    local best,limit=nil,120
    local function consider(point,distance,changed,out)
        if distance>limit then return end
        local hit=cast(point+up,up*(-5))
        if not hit or hit.Normal.Y<.75 or cast(hit.Position+up*.2,up*4.8) then return end
        local goal=hit.Position
        if (goal-origin).Magnitude>120 then return end
        if out and (cast(goal+out*3+up,up*(-25)) or cast(goal+up*2,out*3)) then return end
        best,limit={pos=goal,changed=changed,out=out},distance
    end
    if action=="Void" then
        local tags=game:GetService("CollectionService")
        if not tags then return end
        for _,part in ipairs(tags:GetTagged("HeavenlyVoid")) do
            if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
                local at,out=part.Position,flat(part.CFrame.LookVector)
                if out.Magnitude>=.9 then
                    consider(at,(at-origin).Magnitude,function()
                        return not part:IsDescendantOf(workspace) or not tags:HasTag(part,"HeavenlyVoid")
                            or (part.Position-at).Magnitude>.5 or flat(part.CFrame.LookVector):Dot(out.Unit)<.9
                    end,out.Unit)
                end
            end
        end
    elseif action=="Enemy" then
        local function teammate(p)
            return player.Team and p.Team==player.Team and not player.Neutral and not p.Neutral
        end
        for _,p in ipairs(Players:GetPlayers()) do
            local char=p~=player and not teammate(p) and p.Character
            local h=char and char:FindFirstChildOfClass("Humanoid")
            local root=char and char:FindFirstChild("HumanoidRootPart")
            if h and h.Health>0 and root and root.Parent then
                local at=root.Position
                local toward=flat(origin-at)
                -- Approach from our side without overlapping the other avatar.
                local point=at+(toward.Magnitude>2.5 and toward.Unit*2.5 or toward)
                consider(point,(at-run.root.Position).Magnitude,function()
                    return p.Character~=char or teammate(p) or not root.Parent or h.Health<=0 or (root.Position-at).Magnitude>4
                end)
            end
        end
    end
    return best
end
function spawnState.approach(run,target,method)
    local goal=target.pos
    if method=="Walk" then return V.navigate(run,target,true,false) end
    if method=="Tween" then
        if not tweenOn then return false end
        return V.glide(run,target,goal)
    end
    if method~="Teleport" or not valid(run) or run.followChanged() then return false end
    local delta=goal-feet(run.root)
    if delta.Magnitude<.2 then return true end
    if delta.Magnitude>120 then return false end
    local center=feet(run.root)+up*2.65
    if workspace:Blockcast(CFrame.new(center),Vector3.new(2,4.8,2),delta,castParams) then return false end
    run.root.CFrame=run.root.CFrame+delta
    run.root.AssemblyLinearVelocity=Vector3.zero
    return waitFor(run,.15) and grounded(run.h) and (feet(run.root)-goal).Magnitude<1.5
end
function spawnState.recoveryTrip(run,action)
    if not grounded(run.h) or seated(run.h) then return false end
    local target=spawnState.recoveryTarget(run,action)
    if not target then return false end
    local method=V.settings.stuckTravel
    local untilTime=os.clock()+16
    local oldLabel,oldNoTween=run.label,run.noTween
    run.recovering,run.label,run.noTween=true,action.." • "..method,true
    run.followChanged=function()
        return os.clock()>untilTime or method~=V.settings.stuckTravel or not options.autoRetry or target.changed()
    end
    local ok,arrived=pcall(spawnState.approach,run,target,method)
    local reached=ok and arrived and valid(run) and not run.followChanged()
    run.followChanged,run.noTween,run.label=nil,oldNoTween,oldLabel
    run.plan,run.steerTarget=nil,nil
    if valid(run) then brake() end
    if reached and target.out then
        local out=target.out
        local deadline=os.clock()+.6
        while valid(run) and grounded(run.h) and os.clock()<deadline and options.autoRetry
            and not target.changed() and (feet(run.root)-target.pos).Magnitude<3.5 do
            if cast(target.pos+out*3+up,up*(-25)) or cast(feet(run.root)+up*2,out*1.2) then break end
            direction=out
            Run.Heartbeat:Wait()
        end
        if valid(run) then brake() end
    end
    -- Reaching an enemy or a marker does not prove a reset took place.
    if reached and valid(run) then waitFor(run,1.5) end
    run.recovering=nil
    return not valid(run)
end
-- Experiences may implement their own recovery choices with a local
-- BindableFunction in PlayerGui. An unavailable choice falls through.
function spawnState.request(run,action)
    local callback=guiParent:FindFirstChild("HeavenlyMacroRecovery")
    if not callback then
        if action=="Reset" then
            pcall(function() run.h.Health=0 end)
            return run.h.Health<=0
        end
        return spawnState.recoveryTrip(run,action)
    end
    if not callback:IsA("BindableFunction") then return false end
    local done,accepted=false,false
    local worker=task.spawn(function()
        if not valid(run) then return end
        local ok,result=pcall(function() return callback:Invoke(action,run.item.id,run.retries) end)
        accepted,done=ok and result==true,true
    end)
    local deadline=os.clock()+1.5
    while not done and valid(run) and os.clock()<deadline do Run.Heartbeat:Wait() end
    if not done and worker and task.cancel then pcall(task.cancel,worker) end
    return accepted
end
function spawnState.recover(run)
    local s=V.settings
    if run.retries%s.stuckAfter~=0 then return end
    local attempted={}
    for _,action in ipairs({s.stuckFirst,s.stuckSecond,s.stuckThird}) do
        if not valid(run) or not options.autoRetry then return end
        if action~="Off" and not attempted[action] then
            attempted[action]=true
            if action=="Retry" then return .15 end
            run.phase="Recovery"
            say("Stuck  ·  "..action)
            if action=="Next route" then
                -- An immediate failure on both routes must still yield.
                if not waitFor(run,.15) or not options.autoRetry then return end
                if run.owner.kind=="routine" then
                    start(run.owner,{queue=run.queue,cursor=run.cursor+1,pass=run.pass})
                    return
                end
                local nextItem=spawnState.nextRoute(run.owner)
                if nextItem then start(nextItem) return end
            elseif spawnState.request(run,action) then
                if valid(run) then waitFor(run,1.5) end
                if action~="Reset" or not valid(run) then return .15 end
            end
        end
    end
end
start = function(item,resume)
    if recording then say("Save the recording first") return end
    cancelRun()
    paused,picking=nil,false
    if not V.contains(item) or not V.allows(item) then
        say(V.settings.peopleRule~="Any" and "No match • check Nearby players" or "Select an enabled route")
        refresh()
        return
    end
    local h,root=rig()
    if not h or not (grounded(h) or seated(h)) then
        spawnState.queue(item,"start",resume)
        return
    end
    local run={owner=item,item=item,followSample=resume and resume.followSample,pass=resume and resume.pass or 1,cursor=resume and resume.cursor or 1,
        queue=resume and resume.queue,nearest=resume and resume.nearest,remaining=resume and resume.remaining,
        completed=resume and resume.completed,char=player.Character,h=h,root=root,index=resume and resume.index or 1,
        tried=resume and resume.tried,via=resume and resume.via,replanIndex=resume and resume.replanIndex,
        retrying=resume and resume.retrying,retries=resume and resume.retries,switchLeft=resume and resume.switchLeft}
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
            run.plan,run.steerTarget,run.adjustment,run.contact=nil,nil,nil,nil
            local seconds=spawnState.recover(run) or ({.4,.8,1.6,3,5})[run.retries] or 8
            if not valid(run) or not options.autoRetry then break end
            run.phase="Retry"
            local untilTime=os.clock()+seconds
            run.retrying=true
            while valid(run) and options.autoRetry and (run.retries<=3 or options.keepTrying) and os.clock()<untilTime do
                if run.retryNow then run.retryNow=nil break end
                say((reason or "Blocked").." · Retry "..run.retries.." in "..math.ceil(untilTime-os.clock()).."s")
                if not waitFor(run,.1) then break end
            end
            if not valid(run) or not options.autoRetry or (run.retries>3 and not options.keepTrying) then break end
            run.phase="Planning"
            say("Planning  ·  "..item.name)
        end
        if current~=run then return end
        if not valid(run) then spawnState.interrupt(run) return end
        cancelRun()
        if not success then warn("Heavenly Macro",ok) reason="Planner error" end
        if success and ok then
            if human and not run.tried then reportHuman("No safe midpoint · stayed on route") end
            spawnState.arm(item,run)
            say("Arrived  ·  "..item.name)
        else
            paused=saveProgress(run)
            paused.failed=true
            say((reason or "Blocked").."  ·  Retry or Stop")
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
    if not item.face and not item.view then V.capture(item) end
    V.node=nil
    table.insert(list,item)
    selected=item
    -- Saving or copying while paused must not throw away the resume ticket.
    picking=false
    say((paused and "Paused  ·  " or "").."Saved  ·  "..item.name)
    redraw()
end
-- Commit a replacement only once the new target or recording is valid.
-- Existing group/routine references, color and per-route rules keep their IDs.
function V.replaceRoute(item,data)
    if not table.find(list,item) then say("Original route unavailable") return end
    if current or paused or pending or V.armed or V.rejoining then say("Stop before replacing a route") return end
    V.restoreCamera()
    V.batch,V.node,picking=nil,nil,false
    item.steps,item.pos,item.part,item.offset=data.steps,data.pos,data.part,data.offset
    item.seated,item.seat=nil,data.seat
    if not data.steps then item.reverse=nil end
    V.capture(item)
    selected=item
    V.previewPath()
    say("Updated  ·  "..item.name)
    redraw()
end
finishRecord = function(save)
    local rec=recording
    if not rec then return end
    recording=nil
    if (rec.steps[#rec.steps].pos-rec.last).Magnitude>.4 then
        table.insert(rec.steps,{pos=rec.last})
    end
    if rec.replace and not save then say("Interrupted • original walk kept")
    elseif #rec.steps<2 then say("Walk farther before saving")
    elseif rec.replace then V.replaceRoute(rec.replace,{steps=rec.steps})
    else add({steps=rec.steps}) end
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
    -- FloorMaterial can trail Jumping by a frame. Keep the last confirmed
    -- grounded sample as the lip rather than projecting the moving root down.
    local rising=h:GetState()==Enum.HumanoidStateType.Jumping
        or (r.AssemblyLinearVelocity and r.AssemblyLinearVelocity.Y>4)
    if not grounded(h) or rising then
        rec.air=true
        if rising then rec.jumped=true end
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
    if type(picking)=="table" then V.replaceRoute(picking.replace,item) else add(item) end
end
listen(Input.TouchTapInWorld,function(pos,used) if not used then pick(pos) end end)
do
local manualKeys={[Enum.KeyCode.W]=true,[Enum.KeyCode.A]=true,[Enum.KeyCode.S]=true,
    [Enum.KeyCode.D]=true,[Enum.KeyCode.Up]=true,[Enum.KeyCode.Down]=true}
local finger
local function override()
    V.restoreCamera()
    local state=current or pending or V.armed
    if not state then return end
    local policy=V.rule(state.item,"manual")
    if policy=="Stop" then stop("Manual control")
    elseif policy~="Ignore" then pause() end
end
listen(Input.InputBegan,function(i,used)
    if i.UserInputType==Enum.UserInputType.Touch then
        local size=gui.AbsoluteSize
        if i.Position.X<size.X*.45 and i.Position.Y>size.Y*.48 and not drag then
            local inside=false
            for _,o in ipairs(guiParent:GetGuiObjectsAtPosition(i.Position.X,i.Position.Y)) do
                -- The projected route fills the screen but never consumes movement.
                if o==panel or o:IsDescendantOf(panel) or o==V.returnButton then inside=true break end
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
-- Local, non-queryable world decorations never enter the walking or picking
-- raycasts. Reuse the active marker and a bounded window of route geometry.
V.decor,V.outlines={},{}
function V.decoration(name,size,frame,color,opacity,shape)
    V.usedParts=V.usedParts+1
    local part=V.decor[V.usedParts]
    if not part then
        part=make("Part",workspace,{CanCollide=false,CanTouch=false,CanQuery=false,Anchored=true,
            CastShadow=false,Material=Enum.Material.Neon,Transparency=1})
        V.decor[V.usedParts]=part
    end
    part.Name=name
    part.Shape=shape or Enum.PartType.Block
    part.Size,part.CFrame,part.Color,part.Transparency=size,frame,color,1-opacity
end
function V.trimDecor()
    for i=#V.decor,V.usedParts+1,-1 do V.decor[i]:Destroy() V.decor[i]=nil end
    for i=#V.outlines,V.usedOutlines+1,-1 do V.outlines[i]:Destroy() V.outlines[i]=nil end
end
function V.blockAvatar(pos,look,tint,opacity)
    local f=flat(look).Unit
    local right=Vector3.new(-f.Z,0,f.X)
    local function block(name,x,y,z,w,h,d,color,alpha)
        local p=pos+right*x+up*y+f*z
        V.decoration(name,Vector3.new(w,h,d),CFrame.lookAt(p,p+f),color or tint,opacity*alpha)
    end
    block("Head",0,4.55,0,1.35,1.1,1.1,white,.56)
    block("Torso",0,3,0,2,2,1,nil,.55)
    for _,sign in ipairs({-1,1}) do
        block("Arm",1.52*sign,3,0,.94,2,1,nil,.38)
        block("Leg",.51*sign,1,0,.96,2,1,nil,.46)
        block("Eye",.23*sign,4.63,.56,.13,.2,.06,ink,.94)
    end
    block("Facing",0,.1,1.72,.18,.12,2.1,white,.96)
    for _,sign in ipairs({-1,1}) do
        local p=pos+up*.1+f*2.43+right*(.32*sign)
        V.decoration("Arrow",Vector3.new(.2,.13,1),CFrame.lookAt(p,p+f-right*sign),white,opacity)
    end
end
function V.crowdVisual(item,pos)
    local s=V.settings
    local path=V.corridor(item,pos)
    local radius=s.peopleRadius
    if s.crowdHighlight then
        local positions=V.displayPopulation()
        for i,v in ipairs(positions) do
            if V.inRange(v,path,radius) then
                local k=V.usedOutlines+1
                V.usedOutlines=k
                local highlight=V.outlines[k] or make("Highlight",workspace,{Name="Nearby player",
                    FillColor=rgb(255,176,98),FillTransparency=.8,OutlineColor=rgb(255,218,143),
                    DepthMode=Enum.HighlightDepthMode.Occluded})
                highlight.Adornee=positions.characters[i]
                V.outlines[k]=highlight
                if k==16 then break end
            end
        end
    end
    if not s.crowdBand or not CFrame.fromMatrix then return end
    local color=rgb(116,233,201)
    local size=Vector3.new(2,2,2)*radius
    local first=1
    if #path>33 then
        local _,r=rig()
        local closest=math.huge
        for i,p in ipairs(path) do
            local d=r and (p-r.Position).Magnitude or 0
            if d<closest then first,closest=math.clamp(i-16,1,#path-32),d end
        end
    end
    local last=math.min(#path,first+32)
    for i=first,last do
        local a=path[i]
        -- Spheres close the tube at endpoints and corners.
        if i==first or i==last or (a-path[i-1]).Magnitude>radius*.45 then
            V.decoration("Range",size,CFrame.new(a),color,.105,Enum.PartType.Ball)
        end
        if i<last then
            local d=path[i+1]-a
            if d.Magnitude>.05 and d.Magnitude<=2048 then
                local x=d.Unit
                local y=math.abs(x.Y)<.99 and up or Vector3.new(1,0,0)
                y=(y-x*x:Dot(y)).Unit
                V.decoration("Route range",Vector3.new(d.Magnitude,size.Y,size.Z),
                    CFrame.fromMatrix(a+d*.5,x,y),color,.085,Enum.PartType.Cylinder)
            end
        end
    end
end
updateMarker=function()
    V.usedParts,V.usedOutlines=0,0
    local item=V.camera and V.camera.item or current and (current.via or current.item)
        or pending and pending.item or V.armed and V.armed.item or selected
    local point=V.camera and V.camera.at or resolve(item)
    local s=V.settings
    if point then
        local _,r=rig()
        local d=r and (point-r.Position).Magnitude or 0
        local visible=V.camera or d<=s.range
        if visible and s.markers~="Off" and (s.markers~="Enabled" or item.enabled) then
            local color,alpha=V.color(item.color),s.alpha*.01
            local look=V.pointFacing(item,V.camera and V.camera.index)
            if s.avatarMarkers and CFrame.lookAt and look and flat(look).Magnitude>.05 and (d<=40 or V.camera or current) then
                V.blockAvatar(point,look,color,alpha)
            else
                V.decoration("Destination",Vector3.new(1,1,1),CFrame.new(point+up*.6),color,alpha,Enum.PartType.Ball)
            end
        end
        if s.crowdBand or s.crowdHighlight then V.crowdVisual(item,resolve(item) or point) end
    end
    V.trimDecor()
end

local pauseButton=button(controls,"Pause",0,50,.33,function()
    if current and current.phase=="Retry" then current.retryNow=true
    elseif current or pending or V.armed then pause()
    elseif paused and paused.armed then
        V.armed=paused.armed
        V.armed.switchAt=paused.switchLeft and os.clock()+paused.switchLeft
        paused=nil
        say("Resumed  ·  "..V.armed.item.name)
        refresh()
    elseif paused and paused.waitKind then
        local progress=paused
        local kind,left=progress.waitKind,progress.waitLeft
        progress.waitKind,progress.waitLeft=nil,nil
        spawnState.queue(progress.item,kind,progress)
        pending.delay=left
    elseif paused then start(paused.item,paused) end
end)
activity.nextButton=button(controls,"Next",.33,50,.33,function()
    local progress=current and saveProgress(current) or paused or (pending and pending.resume)
    if pending and pending.item.kind=="routine" then
        progress=progress or {cursor=1}
        progress.item=pending.item
    end
    if progress and progress.item and progress.item.kind=="routine" then
        progress.cursor=(progress.cursor or 1)+1
        progress.index,progress.remaining,progress.completed,progress.via=1,nil,nil,nil
        start(progress.item,progress)
        return
    end
    local nextMode=mode=="Random" and mode or "In order"
    start(V.chooseNext(nextMode,current and current.item or pending and pending.item or paused and paused.item or V.armed and V.armed.item or selected))
end)
function V.beginRecording(replace)
    local h,r=rig()
    if not replace and #list>=60 then say("Remove a route first") return end
    if current or pending or paused or V.armed or recording or picking or V.rejoining then say("Stop before recording") return end
    if not h or not grounded(h) then say("Stand on solid ground") return end
    stop("Recording")
    local pos=feet(r)
    recording={steps={{pos=pos}},root=r,last=pos,began=os.clock(),replace=replace}
    V.resetEditor()
    V.open("Routes")
    if replace then say("Replacing "..replace.name.." • Save walk to apply") end
    refresh()
end
local record=button(controls,"Record",0,50,.33,function()
    if recording then finishRecord(true) else V.beginRecording() end
end)
activity.menu=button(controls,"Menu",.66,50,.34,function() V.open("Menu") end)
activity.peek=button(controls,"Preview",.33,50,.33,function()
    if not selected then say("Select a point or recording first") return end
    if V.camera then V.restoreCamera() else V.previewPoint(selected) end
end)
activity.map=button(controls,"Live path",.33,50,.33,function() V.open("Map") end)
activity.help=button(controls,"Help",0,50,.33,function() V.open("Help") end)
-- A single control strip leaves another row of routes visible on short screens.
function V.fitControls(short)
    if short==V.short then return end
    V.short=short
    local tabsWidth=short and .48 or 1
    for i,t in ipairs(tabs) do
        t.button.Position=dim((i-1)*tabsWidth/4,2,0,0)
        t.button.Size=dim(tabsWidth/4,-4,0,46)
    end
    local x,width=short and tabsWidth or 0,short and (1-tabsWidth) or 1
    for i,col in ipairs({{pauseButton,record,activity.help},{activity.peek,activity.map,activity.nextButton},{activity.menu}}) do
        for _,b in ipairs(col) do
            b.Position=dim(x+(i-1)*width/3,2,0,short and 2 or 50)
            b.Size=dim(width/3,-4,0,42)
        end
    end
    controls.Size=dim(1,-14,0,short and 46 or 92)
    for _,frame in ipairs({body,prefs,recovery,V.extra}) do
        frame.Position=UDim2.fromOffset(7,V.viewTop)
        frame.Size=dim(1,-14,1,-V.viewTop-7)
    end
end
activity.playback=function()
    local owner=current and current.owner or paused and paused.item or pending and pending.item or V.armed and V.armed.item
    local retry=current and current.phase=="Retry" or paused and paused.failed
    pauseButton.Visible=current~=nil or paused~=nil or pending~=nil or V.armed~=nil
    pauseButton.Text=retry and "Retry now" or paused and "Resume" or "Pause"
    active(pauseButton,retry or paused~=nil)
    local routine=owner and owner.kind=="routine"
    activity.nextButton.Text=routine and "Skip" or "Next"
    activity.nextButton.Visible=routine or (owner~=nil and #list>1 and owner.kind~="follow")
    record.Visible=not owner and not picking and (recording~=nil or V.page=="Routes")
    record.Text=recording and "Save walk" or "Record walk"
    active(record,recording~=nil)
    activity.help.Visible=not (record.Visible or pauseButton.Visible)
    activity.peek.Visible=not (activity.nextButton.Visible or owner or recording or picking) and V.page=="Routes" and selected~=nil
    activity.map.Visible=not (activity.nextButton.Visible or activity.peek.Visible)
    active(activity.menu,V.page=="Menu")
end
activity.save=button(body,"Save here",0,0,.33,function()
    local h,r=rig()
    if picking then say("Finish picking first") return end
    if not h or (not grounded(h) and not h.SeatPart) or recording then say("Stop recording and stand on ground") return end
    add({pos=feet(r),seat=h.SeatPart})
end)
local picker=button(body,"Pick target",.33,0,.34,function()
    if recording then say("Save or cancel recording first") return end
    if current or pending or paused or V.armed then say("Stop before picking a target") return end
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
heading("WALKING STYLE",0)
heading("TRAVEL",263)
heading("AFTER RESPAWN",0,recovery)
heading("MISSED JUMPS & BLOCKED ROUTES",256,recovery)
local function toggleTween()
    tweenOn=not tweenOn
    if not tweenOn and current and current.tween then pause() end
    refresh()
end
local showTween,tweenButton=switch(prefs,"Tween fallback","Glide only if walking fails",413,toggleTween)
local showPark=switch(prefs,"Parkour","Jump between safe platforms",291,function()
    parkour=not parkour
    refresh()
end)
local showStand=switch(prefs,"Auto stand","Leave unplanned seats",352,function()
    autoStand=not autoStand
    refresh()
end)
local showRetry=switch(recovery,"Auto retry","Rescan after 0.4, 0.8 and 1.6 seconds",286,function()
    options.autoRetry=not options.autoRetry
    refresh()
end)
local showKeep=switch(recovery,"Keep trying","Continue rescanning every 3–8 seconds",350,function()
    options.keepTrying=not options.keepTrying
    refresh()
end)
local modeButton=button(recovery,"",0,208,1,function()
    mode=({Single="In order",["In order"]="Random",Random="Single"})[mode]
    last=nil
    V.batch=nil
    refresh()
end)
local showRespawn=switch(recovery,"Resume after arrival","Stay armed for respawns until Stop",146,function()
    auto=not auto
    if not auto and pending and pending.kind=="idle" and not spawnState.keep(pending.item) then
        pending=nil
        say("Start cancelled")
    end
    if not auto and V.armed and not spawnState.keep(V.armed.item) then
        V.armed=nil
        say("Respawn off")
    elseif auto and not (current or paused or pending or recording or picking or V.armed or V.rejoining) then
        spawnState.arm(selected)
        say(V.armed and "Armed for next respawn" or "Select a route and tap Start")
    end
    refresh()
end)
local function stepper(y,title,adjust)
    local titleLabel=label(prefs,title,6,y,-112,42)
    titleLabel.TextSize=13
    local minus=button(prefs,"−",.66,y,.17,function() adjust(-1) refresh() end)
    local plus=button(prefs,"+",.83,y,.17,function() adjust(1) refresh() end)
    return titleLabel,function(on)
        titleLabel.Visible,minus.Visible,plus.Visible=on,on,on
    end
end
local speedLabel,speedVisible=stepper(475,"Tween speed",function(d) tweenSpeed=math.clamp(tweenSpeed+2*d,6,60) end)
local delayUI={hint="Ranges accepted · s, m, h · 20s-2m"}
delayUI.info=label(recovery,"Active routes restart automatically.",7,24,-14,23)
delayUI.info.TextColor3=subtle
delayUI.info.TextSize=12
delayUI.card=round(make("Frame",recovery,{Position=UDim2.fromOffset(2,51),Size=dim(1,-6,0,85),
    BackgroundColor3=muted,BorderSizePixel=0}))
outline(delayUI.card)
delayUI.row=button(delayUI.card,"",0,3,1,function()
    options.delayEnabled=not options.delayEnabled
    spawnState.redrawDelay()
    refresh()
end)
delayUI.row.Size=dim(1,-127,0,44)
delayUI.box=round(make("TextLabel",delayUI.row,{Size=UDim2.fromOffset(23,23),Position=UDim2.fromOffset(10,14),
    Font=Enum.Font.GothamBold,TextSize=17,TextColor3=ink,Text=""}))
outline(delayUI.box,.4)
delayUI.title=label(delayUI.row,"Delay",41,6,-42,39)
delayUI.title.TextSize=13
delayUI.title.Font=Enum.Font.GothamBold
delayUI.field=round(make("TextBox",delayUI.card,{Position=dim(1,-120,0,7),Size=UDim2.fromOffset(111,42),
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
        spawnState.redrawDelay()
    else
        delayUI.help.Text="Use 20s or 20s-2m · shorter time first"
        delayUI.help.TextColor3=rgb(255,194,157)
    end
    delayUI.field.Text=delayUI.value
end)
local showHuman,humanRow=switch(prefs,"Human Mode","Vary steering on safe, open paths",28,function()
    human=not human
    reportHuman(human and "Steering adapts to available space" or "Movement variation off")
    refresh()
end)
activity.mobile=button(prefs,"Mobile / Smooth",0,90,.5,function() V.settings.style="Mobile" refresh() end)
activity.pc=button(prefs,"PC / Snappy",.5,90,.5,function() V.settings.style="PC" refresh() end)
activity.strength=stepper(137,"Strength",function(d)
    V.settings.intensity=math.clamp(V.settings.intensity+d*10,0,150)
end)
activity.styleHint=label(prefs,"",8,181,-16,35)
activity.styleHint.TextWrapped=true
activity.styleHint.TextColor3=subtle
activity.styleHint.TextSize=12
activity.advanced=button(prefs,"Advanced movement",0,218,1,function() V.open("Variation") end)
activity.advanced.TextColor3=sky
local entry=round(make("TextBox",body,{Position=UDim2.fromOffset(2,91),Size=dim(.65,-4,0,42),
    ClearTextOnFocus=false,Text="",PlaceholderText="Route name",TextColor3=white,
    Font=Enum.Font.Gotham,TextSize=14,BackgroundColor3=muted,ClipsDescendants=true}))
local rename=button(body,"Rename",.65,91,.35,function()
    local s=entry.Text:match("^%s*(.-)%s*$")
    if selected and #s>0 and #s<=64 and not s:find("%c") then selected.name=s redraw() else say("Select a route and enter a short name") end
end)
local function shift(by)
    local i=table.find(list,selected)
    if i and list[i+by] then list[i],list[i+by]=list[i+by],list[i] V.batch=nil redraw() end
end
local earlier=button(body,"Up",0,135,.2,function() shift(-1) end)
local later=button(body,"Down",.2,135,.25,function() shift(1) end)
local duplicate=button(body,"Copy",.45,135,.25,function()
    if recording or picking then say("Finish recording or picking first") return end
    if selected then
        local item=table.clone(selected)
        if item.rules then item.rules=table.clone(item.rules) end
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
    if recording or picking then say("Finish recording or picking first") return end
    if V.used(selected.id) then say("Used in "..V.used(selected.id).." • remove there first") return end
    if confirm~=selected then
        confirm=selected
        refresh()
        task.delay(3,function() if not disposed then confirm=nil refresh() end end)
        return
    end
    if (current and current.item==selected) or (paused and paused.item==selected) or (pending and pending.item==selected) or (V.armed and V.armed.item==selected) then stop("Removed route") end
    local i=table.find(list,selected)
    table.remove(list,i)
    V.batch=nil
    if selected==last then last=nil end
    selected=list[i] or list[#list]
    confirm=nil
    redraw()
end)
local quickTween,quickRow=switch(body,"Tween fallback","Glide if normal travel fails",0,toggleTween)
activity.nextRoute=button(body,"Start next",0,0,.5,function()
    start(V.chooseNext(mode=="Random" and mode or "In order",selected))
end)
activity.tools=button(body,"Map & path",.5,0,.5,function() V.open("Map") end)
local showReverse,reverseRow=switch(body,"Reverse playback",nil,0,function()
    if not selected or not selected.steps then return end
    if (current and current.item==selected) or (paused and paused.item==selected) or (pending and pending.item==selected) or (V.armed and V.armed.item==selected) then
        stop("Direction changed")
    end
    selected.reverse=not selected.reverse
    say(selected.reverse and "Reverse · last point to first" or "Forward · first point to last")
    redraw()
end)
local empty=label(body,"",8,47,-18,61)
empty.TextColor3=subtle
empty.TextWrapped=true
local editOpen=false
local manage=button(body,"Edit",.58,47,.20,function()
    editOpen=not editOpen
    confirm=nil
    redraw()
end)
local rows=make("Frame",body,{BackgroundTransparency=1,Position=UDim2.fromOffset(0,165),Size=dim(1,-3,0,0)})
-- Selection order is also the order for a new group. Keep route references
-- here, independent of the group editor and its separate selection.
function V.resetEditor()
    V.endReorder(false)
    V.chosen,V.checkedDelete,V.ruleSection,editOpen,confirm=nil,nil,nil,false,nil
end
function V.editable()
    return not (current or pending or paused or recording or picking or V.armed or V.rejoining)
end
function V.markRoute(item)
    local i=table.find(V.chosen,item)
    if i then table.remove(V.chosen,i) else table.insert(V.chosen,item) end
    V.checkedDelete=nil
    redraw()
end
V.selectMany=button(body,"Select",.78,47,.22,function()
    if not V.editable() then say("Stop before selecting multiple routes") return end
    V.resetEditor()
    V.chosen={}
    say("Tap routes in order to select them")
    redraw()
end)
do
    local function needSelection()
        if not V.editable() then say("Stop before editing") return false end
        if not V.chosen or #V.chosen==0 then say("Tap routes to select them first") return false end
        return true
    end
    local function deleteSelected()
        if not needSelection() then return end
        -- Verify every dependency before deleting anything.
        for _,item in ipairs(V.chosen) do
            local used=V.used(item.id)
            if used then say(item.name.." is used in "..used) return end
            if not table.find(list,item) then say("Selection changed") return end
        end
        if not V.checkedDelete or os.clock()>V.checkedDelete then
            V.checkedDelete=os.clock()+4
            local expires=V.checkedDelete
            say("Tap again to delete "..#V.chosen.." routes")
            task.delay(4,function()
                if not disposed and V.checkedDelete==expires then V.checkedDelete=nil redraw() end
            end)
            redraw()
            return
        end
        local count=#V.chosen
        for _,item in ipairs(V.chosen) do
            table.remove(list,table.find(list,item))
            if item==last then last=nil end
        end
        if not table.find(list,selected) then selected=list[1] end
        V.batch,V.node=nil,nil
        V.restoreCamera()
        V.clearPath()
        V.resetEditor()
        say("Deleted "..count.." routes")
        redraw()
    end
    V.selection={
        all=button(body,"All shown",0,0,1/3,function()
            V.checkedDelete=nil
            for _,item in ipairs(list) do
                if item.name:lower():find(V.query,1,true) and not table.find(V.chosen,item) then table.insert(V.chosen,item) end
            end
            redraw()
        end),
        clear=button(body,"Clear",1/3,0,1/3,function() V.chosen,V.checkedDelete={},nil redraw() end),
        done=button(body,"Done",2/3,0,1/3,function() V.resetEditor() redraw() say("Selection closed") end),
        group=button(body,"Group",0,93,1/3,function() if needSelection() then V.open("Make group") end end),
        rules=button(body,"Rules",1/3,93,1/3,function() if needSelection() then V.open("Rules") end end),
        delete=button(body,"Delete",2/3,93,1/3,deleteSelected),
        count=label(body,"",0,47,-10,42),
    }
    active(V.selection.done,true)
    V.selection.delete.TextColor3=rgb(255,179,170)
    V.selection.count.TextXAlignment=Enum.TextXAlignment.Right
    V.selection.count.TextColor3=sky
end
V.routeRules=button(body,"Point rules",0,181,.5,function() V.open("Rules") end)
V.routeRules.TextColor3=sky
V.dragTip=label(body,"Drag ≡ to reorder",0,181,-9,42)
V.dragTip.TextXAlignment=Enum.TextXAlignment.Right
V.dragTip.TextSize=12
V.dragTip.TextColor3=subtle

-- Only a handle can take ownership. Scrolling elsewhere never changes order.
-- Commit once, on release, and discard the drag if the list or page changes.
do
    local grab
    local function canvasY() return body.CanvasPosition and body.CanvasPosition.Y or 0 end
    function V.endReorder(commit)
        local d=grab
        if not d then return end
        grab=nil
        body.ScrollingEnabled=true
        d.line:Destroy()
        if commit and d.from~=d.to and list[d.from]==d.item and V.editable() then
            table.insert(list,d.to,table.remove(list,d.from))
            selected,V.batch,V.node=d.item,nil,nil
            say("Moved "..d.item.name.." to "..d.to)
            redraw()
        end
    end
    local function update()
        local d=grab
        local delta=(d.y-d.start)/V.scale.Scale+canvasY()-d.scroll
        d.to=math.clamp(d.from+math.floor(delta/47+.5),1,#list)
        d.line.Visible=d.to~=d.from
        d.line.Position=UDim2.fromOffset(1,(d.to-(d.to<d.from and 1 or 0))*47-4)
    end
    function V.dragHandle(item,index,y)
        local handle=button(rows,"≡",0,y,.16,function() end)
        handle.TextSize=23
        handle.Name="Move "..index
        handle.TextColor3=V.query=="" and sky or subtle
        handle.InputBegan:Connect(function(i)
            local mouse=i.UserInputType==Enum.UserInputType.MouseButton1
            if grab or not (mouse or i.UserInputType==Enum.UserInputType.Touch) then return end
            if V.query~="" then say("Clear Find to drag routes") return end
            if not V.editable() then say("Stop before reordering") return end
            body.ScrollingEnabled=false
            grab={input=i,mouse=mouse,item=item,from=index,to=index,start=i.Position.Y,y=i.Position.Y,scroll=canvasY(),
                line=make("Frame",rows,{Size=dim(1,-2,0,3),BackgroundColor3=sky,BorderSizePixel=0,Visible=false,ZIndex=5})}
        end)
    end
    listen(Input.InputChanged,function(i)
        if not grab or not (grab.input==i or grab.mouse and i.UserInputType==Enum.UserInputType.MouseMovement) then return end
        grab.y=i.Position.Y
        update()
    end)
    listen(Input.InputEnded,function(i)
        if grab and (grab.input==i or grab.mouse and i.UserInputType==Enum.UserInputType.MouseButton1) then
            V.endReorder(i.UserInputState~=Enum.UserInputState.Cancel)
        end
    end)
    if Input.WindowFocusReleased then listen(Input.WindowFocusReleased,function() V.endReorder(false) end) end
    listen(Run.Heartbeat,function(dt)
        if not grab or not Vector2 or math.abs(grab.y-grab.start)<6 then return end
        local y=grab.y-body.AbsolutePosition.Y
        local h=body.AbsoluteSize.Y
        local dir=y<24 and -1 or y>h-24 and 1 or 0
        if dir~=0 then
            local limit=math.max(0,body.CanvasSize.Y.Offset-h/V.scale.Scale)
            body.CanvasPosition=Vector2.new(0,math.clamp(canvasY()+dir*math.min(dt,.08)*270,0,limit))
            update()
        end
    end)
end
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
    speedVisible(tweenOn)
    prefs.CanvasSize=UDim2.fromOffset(0,tweenOn and 525 or 478)
    active(activity.mobile,V.settings.style~="PC")
    active(activity.pc,V.settings.style=="PC")
    activity.strength.Text="Strength   "..V.settings.intensity.."%"
    activity.styleHint.Text=not human and "Choose a style, then turn on Human Mode to use it." or
        (V.settings.style=="PC" and "Short corrections. Strength sets how far you drift."
        or "Gentle turns. Strength sets how far you drift.")
    active(pickMode,topPick)
    local busy=V.rejoining or current or paused or pending or V.armed or recording or picking
    local action=(recording or picking) and "Cancel" or busy and "Stop" or "Start"
    if play.Text~=action then
        play.Text=action
        animate(play,{BackgroundColor3=busy and rgb(255,182,166) or accent,TextColor3=ink},.18)
    end
    activity.playback()
    picker.Text=picking and "Cancel pick" or "Pick target"
    active(picker,picking)
    activity.nextRoute.Visible=#list>1 and not busy and not V.chosen
    activity.nextRoute.Position=UDim2.fromOffset(2,activity.toolsY or 0)
    activity.nextRoute.Text=mode=="Random" and "Start random" or "Start next"
    local split=activity.nextRoute.Visible and .5 or 0
    activity.tools.Position=dim(split,2,0,activity.toolsY or 0)
    activity.tools.Size=dim(1-split,-4,0,42)
    modeButton.Text="Playback   ·   "..mode
    showRetry(options.autoRetry)
    showKeep(options.keepTrying)
    delayUI.box.Text=options.delayEnabled and "✓" or ""
    delayUI.box.BackgroundColor3=options.delayEnabled and sky or ink
    delayUI.field.TextColor3=options.delayEnabled and white or subtle
    delayUI.row.BackgroundColor3=options.delayEnabled and selectedBg or muted
    remove.Text=confirm and confirm==selected and "Sure?" or "Delete"
    updateMarker()
end
redraw=function()
    V.endReorder(false)
    rows:ClearAllChildren()
    local editor=selected~=nil and editOpen
    local selecting=V.chosen~=nil
    manage.Visible=selected~=nil and not selecting
    V.selectMany.Visible=manage.Visible
    for _,o in pairs(V.selection) do o.Visible=selecting end
    for _,o in ipairs({activity.save,picker,pickMode,quickRow,activity.tools}) do o.Visible=not selecting end
    if selecting then
        V.selection.delete.Text=V.checkedDelete and "Sure?" or "Delete"
        V.selection.count.Text=#V.chosen.." selected"
    end
    manage.Text=editor and "Done" or "Edit"
    active(manage,editor)
    for _,o in ipairs({entry,rename,earlier,later,duplicate,remove,V.routeRules,V.dragTip}) do o.Visible=editor end
    empty.Visible=selected==nil
    local y=editor and 228 or selecting and 140 or 93
    local visible={}
    for i,item in ipairs(list) do
        if item.name:lower():find(V.query,1,true) then table.insert(visible,i) end
    end
    if V.details then V.details.Visible=selected~=nil and not selecting end
    if V.search then
        V.search.Visible=#list>0
        V.search.Size=dim(selecting and .56 or .35,-4,0,42)
        V.search.PlaceholderText="Find  •  "..#visible.." / "..#list
    end
    empty.Visible=#visible==0
    empty.Text=#list==0 and "Save where you stand, pick a target or record a walk. Select a route and tap Start. Tap Stop at any time."
        or "No matching routes. Clear Find to see all routes."
    empty.Position=UDim2.fromOffset(8,#list==0 and 46 or y)
    local bottom=empty.Visible and (#list==0 and 114 or y+65) or y+#visible*47+3
    reverseRow.Visible=not selecting and selected~=nil and selected.steps~=nil
    if reverseRow.Visible then reverseRow.Position=UDim2.fromOffset(2,bottom) bottom=bottom+48 end
    activity.toolsY=bottom
    bottom=bottom+47
    quickRow.Position=UDim2.fromOffset(2,bottom)
    bottom=selecting and activity.toolsY or bottom+62
    rows.Position=UDim2.fromOffset(0,y)
    if Input:GetFocusedTextBox()~=entry then entry.Text=selected and selected.name or "" end
    for n,index in ipairs(visible) do
        local item=list[index]
        local j=selecting and table.find(V.chosen,item)
        local on=j or not selecting and selected==item
        local left=editor and .16 or 0
        if editor then V.dragHandle(item,index,(n-1)*47) end
        local caption="   "..index.."    "..item.name..(item.reverse and "   REV" or "")..
            (item.steps and "  ·  "..#item.steps.." steps" or item.seat and "  ·  Seat" or "")
        local row=button(rows,caption,left,(n-1)*47,.78-left,function()
            if selecting then V.markRoute(item) return end
            if paused and paused.failed and not paused.item.kind and paused.item~=item then paused=nil end
            selected=item
            if V.editable() then
                say(not item.enabled and "Turn this route on to start" or
                    item.steps and "Start replays this walk. Tap Stop to end." or "Start walks here. Tap Stop to end.")
            end
            V.node=nil
            if V.settings.preview then V.previewPoint(item) else V.restoreCamera() end
            confirm=nil
            redraw()
        end)
        row.Name="Route "..index
        row.TextXAlignment=Enum.TextXAlignment.Left
        row.BackgroundColor3=on and selectedBg or muted
        if item.color then row.TextColor3=V.color(item.color) end
        if on then
            row.BackgroundTransparency=.5
            animate(row,{BackgroundTransparency=0})
            round(make("Frame",row,{BackgroundColor3=V.color(item.color),BorderSizePixel=0,
                Size=UDim2.fromOffset(3,20),Position=UDim2.fromOffset(1,9)}))
        end
        local right=selecting and (j and "✓ "..j or "+") or (item.enabled and "On" or "Off")
        local toggle=button(rows,right,.78,(n-1)*47,.22,function()
            if selecting then V.markRoute(item) return end
            item.enabled=not item.enabled
            if not item.enabled and ((current and (current.item==item or current.item.id==item.id)) or (paused and paused.item==item) or (pending and pending.item==item) or (V.armed and V.armed.item==item)) then
                stop("Route disabled")
            end
            redraw()
        end)
        local lit=j or not selecting and item.enabled
        toggle.BackgroundColor3=lit and selectedBg or muted
        toggle.TextColor3=lit and sky or subtle
    end
    rows.Size=dim(1,-3,0,#visible*47)
    body.CanvasSize=UDim2.fromOffset(0,bottom+4)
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
    local stuck={"Off","Retry","Next route","Reset","Void","Enemy"}
    local enums={
        stuckFirst=stuck,stuckSecond=stuck,stuckThird=stuck,stuckTravel={"Walk","Tween","Teleport"},
        manual={"Pause","Stop","Ignore"},
        deathBoost={"Off","Immediate","Seconds","Percent"},
        peopleScope={"Point","Whole route"},peopleFilter={"All","Opponents"},
        sessionMode={"Off","Rejoin","Server hop"},
        style={"Mobile","PC"},
        peopleBias={"None","Fewer","More"},peopleRule={"Any","At most","At least","Exactly","Range"},
        shutdown={"Off","Rejoin","Server hop"},
        entry={"Smart","Beginning","Nearest"}, recovery={"Restart route","Resume checkpoint","Next route","Random route","Restart routine","Continue routine"},
        facing={"Saved","Current","Target","Nearby"}, markers={"Selected","Enabled","All","Off"},
    }
    V.enums=enums
    local limits={peopleRadius={1,250},peopleMin={0,200},peopleMax={0,200},peopleBoost={1,10},intensity={0,150},radius={0,12},idleDistance={.5,3},idleChance={0,100},idleJump={0,100},
        scale={70,135},opacity={35,100},duration={.1,3},range={10,5000},alpha={5,100},
        deathCount={2,20},deathWindow={5,600},deathCut={1,120},deathPercent={1,100},stuckAfter={1,20},
        crowdThreshold={0,200},crowdCooldown={1,120},interactCount={1,20},interactHold={-1,30},
        follow={2,60},nearby={1,20},nearMin={2,60},nearMax={2,60},user={V.studio and -9e15 or 0,9e15},delayMax={0,2147483647}}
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
    local integers={deathCount=true,deathWindow=true,deathCut=true,deathPercent=true,stuckAfter=true,
        crowdThreshold=true,crowdCooldown=true,interactCount=true}
    local function checked(t,base)
        assert(type(t)=="table","Invalid settings")
        local result=table.clone(base)
        for k,d in pairs(base) do
            local v=t[k]
            if v~=nil then
                if type(d)=="boolean" then flag(v)
                elseif enums[k] then assert(table.find(enums[k],v),"Unknown option")
                elseif k=="idleTime" then time(v)
                elseif k=="sessionTime" or k=="switchTime" then
                    assert(spawnState.parse(time(v))>=(k=="sessionTime" and 10 or 1),"Interval too short")
                elseif k=="staffIds" then
                    assert(type(v)=="string" and #v<=512 and not v:find("[^%d, ]"),"Enter numeric IDs separated by commas")
                elseif integers[k] then integer(v,limits[k][1],limits[k][2])
                elseif k=="interactHold" then assert(v==-1 or number(v,0,30),"Invalid hold")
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
            local row=r.steps and {steps={},face=V.vec(r.face),view=V.vec(r.view)} or encodeNode(r)
            if r.rules then row.rules=table.clone(r.rules) end
            for i,n in ipairs(r.steps or {}) do row.steps[i]=encodeNode(n) end
            row.id,row.name,row.enabled,row.reverse,row.color=r.id,r.name,r.enabled,r.reverse,r.color
            rows[#rows+1]=row
        end
        return {version=2,scope=scope,routes=rows,groups=V.groups,routines=V.routines,serial=V.serial,
            selected=selected and selected.id,mode=mode,auto=auto,delay=delayUI.value,continuous=V.continuous or false,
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
                if r.face then item.face=vec(r.face) end
                if r.view then item.view=vec(r.view) end
            end
            if r.rules~=nil then
                assert(type(r.rules)=="table","Invalid route rules")
                local rules=checked(r.rules,settings)
                for key in pairs(r.rules) do
                    assert(V.ruleKeys[key],"Unknown point rule")
                    item.rules=item.rules or {}
                    item.rules[key]=rules[key]
                end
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
                if s.kind=="follow" then
                    assert(integer(s.user,V.studio and -9e15 or 1,9e15)~=0,"Invalid player")
                end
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
        integer(x.settings.user,V.studio and -9e15 or 0,9e15)
        assert(x.settings.nearMin<=x.settings.nearMax,"Invalid follow range")
        for _,key in ipairs({"peopleRadius","peopleMin","peopleMax","peopleBoost"}) do
            integer(x.settings[key],limits[key][1],limits[key][2])
        end
        assert(x.settings.peopleMin<=x.settings.peopleMax,"Invalid player limits")
        x.options=checked(d.options or {},defaults)
        x.delay=time(d.delay or "2s")
        x.mode=d.mode or "Single"
        assert(table.find({"Single","Random","In order"},x.mode),"Invalid playback")
        x.speed=number(d.speed or 22,6,60)
        x.chance=number(d.chance or 0,0,100)
        for _,k in ipairs({"auto","human","parkour","autoStand","tween","topPick","continuous"}) do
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
        if V.resetEditor then V.resetEditor() end
        V.visits,V.crowdNext,V.crowdCheck={},nil,nil
        V.serial,V.clock,V.learned=x.serial,x.clock,x.learned
        V.groups,V.routines,V.settings=x.groups,x.routines,x.settings
        V.continuous=x.continuous
        V.batch,V.inspect,V.history=nil,nil,{}
        V.lastKey,V.routine,V.group,V.node,V.dirty,V.seq,V.multi,V.traceText=nil,nil,nil,nil,nil,nil,{},nil
        V.query=""
        mode,auto,options,human,chance=x.mode,x.auto,x.options,x.human,x.chance
        parkour,autoStand,tweenOn,tweenSpeed,topPick=x.parkour,x.autoStand,x.tween,x.speed,x.topPick
        delayUI.field.Text,delayUI.value=x.delay,x.delay
        delay,options.delayMax=spawnState.parse(x.delay)
        if V.search then V.search.Text="" end
        if V.applyStyle then V.applyStyle() end
        redraw()
    end
    -- Compare values, not JSON key order. Learning has its own write queue.
    local function copy(x)
        if type(x)~="table" then return x end
        local t={}
        for k,v in pairs(x) do t[k]=copy(v) end
        return t
    end
    local function same(a,b)
        if a==b then return true end
        if type(a)~="table" or type(b)~="table" then return false end
        for k,v in pairs(a) do if not same(v,b[k]) then return false end end
        for k in pairs(b) do if a[k]==nil then return false end end
        return true
    end
    local function edits()
        local t=V.snapshot()
        t.learned=nil
        return t
    end
    local saved=copy(edits())
    function V.unsaved()
        return not same(saved,edits())
    end
    local owner=tostring(player.UserId or 0)
    local db={version=2,scope=scope,owner=owner,profiles={},serial=0}
    V.db=db
    V.storage="Session only • use Export"
    local persistent=type(readfile)=="function" and type(writefile)=="function" and type(isfile)=="function"
    local function verify(raw)
        local t=decode(raw)
        assert(t.scope==scope and t.version==2,"Wrong catalog")
        assert(t.owner==nil or t.owner==owner,"Different player")
        if t.guided~=nil then flag(t.guided) end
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
    local baseline,backed
    -- A normal LocalScript has no files. Roblox can carry local settings
    -- between servers in the same experience. Send only the saved autoload
    -- profile and consume it once. Never transmit code or start a manual Load.
    local travelKey=path.."-transfer"
    function V.carryProfile(service)
        if persistent or V.studio then return end
        local p=V.lookup(db.profiles,db.auto)
        if not p then return end
        local ok=pcall(function()
            local bytes=http:JSONEncode({version=2,scope=scope,owner=owner,profiles={p},
                serial=db.serial,auto=p.id,guided=db.guided})
            service:SetTeleportSetting(travelKey,bytes)
        end)
        if ok then V.transferService=service end
        return ok
    end
    function V.clearTransfer()
        local service=V.transferService
        V.transferService=nil
        if service then pcall(function() service:SetTeleportSetting(travelKey,"") end) end
    end
    local function applyCatalog(result)
        db,V.db=result,result
        local p=V.lookup(db.profiles,db.auto)
        if p then
            V.restore(p.data)
            V.active,V.profile=p.id,p.id
            saved=copy(edits())
            say("Loaded "..p.name.." • tap Start")
        elseif db.loose then
            V.learned=db.loose
            for _,e in pairs(V.learned) do V.clock=math.max(V.clock,e.touch) end
        end
    end
    function V.boot()
        if not persistent then
            if not V.studio then
                local ok,result=pcall(function()
                    local service=game:GetService("TeleportService")
                    local raw=service:GetTeleportSetting(travelKey)
                    if raw and raw~="" then
                        service:SetTeleportSetting(travelKey,"")
                        local transfer=verify(raw)
                        assert(transfer.owner==owner and transfer.auto and #transfer.profiles==1)
                        return transfer
                    end
                end)
                if ok and result then applyCatalog(result) end
            end
            return
        end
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
                    baseline,backed=raw,name==backup
                    V.storage=name==file and "On device" or "Recovered backup"
                    applyCatalog(result)
                    return
                end
            end
        end
        if found then
            persistent=false
            V.storage="Unreadable files • session only"
            say(V.storage)
        else V.storage="File access • unverified" end
    end
    -- Verify both the JSON and a byte-for-byte reread. Never overwrite
    -- the previous good backup with a damaged primary file.
    local function transaction(change)
        assert(not V.writing,"Save in progress")
        V.writing=true
        local writingFile=false
        local ok,result=pcall(function()
            local nextDB=decode(http:JSONEncode(db))
            nextDB.owner=owner
            change(nextDB)
            local bytes=http:JSONEncode(nextDB)
            verify(bytes)
            if persistent then
                writingFile=true
                -- Protect the last committed generation even when two
                -- consecutive writes fail, or we booted from backup.
                if not backed then
                    local previous=baseline or http:JSONEncode(db)
                    writefile(backup,previous)
                    assert(readfile(backup)==previous,"Backup failed")
                    backed=true
                end
                writefile(file,bytes)
                assert(readfile(file)==bytes,"Write did not verify")
                baseline,backed=bytes,false
                V.storage="On device"
            end
            db,V.db=nextDB,nextDB
        end)
        V.writing=false
        if not ok then
            if writingFile then V.storage="Write failed • use Export" end
            error(result,0)
        end
    end
    function V.dismissGuide()
        if V.db.guided then return end
        if not persistent then V.db.guided=true return end
        local ok=pcall(transaction,function(t) t.guided=true end)
        if not ok then
            V.db.guided=true
            say("Guide dismissed for session • write failed")
        end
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
        assert(not V.writing,"Save in progress")
        V.flush()
        local key=V.profile
        local chosen=V.lookup(db.profiles,key)
        if action=="Load" then
            assert(chosen,"Select a profile")
            V.restore(chosen.data)
            V.active=key
            saved=copy(edits())
            say("Loaded "..chosen.name.." • tap Start")
            return
        end
        if action=="Import" then V.validate(decode(raw)) end
        name=(name or ""):match("^%s*(.-)%s*$")
        local snapshot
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
                else snapshot=copy(edits()) bytes=V.export() end
                table.insert(t.profiles,{id=key,name=name,data=bytes})
            elseif action=="Disable autoload" then t.auto=nil
            else
                assert(p,"Select a profile")
                if action=="Update" then snapshot=copy(edits()) p.data=V.export()
                elseif action=="Rename" then p.name=text(name,40)
                elseif action=="Autoload" then t.auto=p.id
                elseif action=="Delete" then
                    table.remove(t.profiles,table.find(t.profiles,p))
                    if key==t.auto then t.auto=nil end
                    key=nil
                else error("Unknown action") end
            end
        end)
        if action=="Update" or action=="Save as" then
            V.active=key
            saved=snapshot
        end
        if V.active and not V.lookup(db.profiles,V.active) then V.active,saved=nil,nil end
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
function V.previewPoint(item,at,index)
    V.restoreCamera()
    local c=workspace.CurrentCamera
    local pos=at or resolve(item)
    if not pos or not c or not c.CFrame or not CFrame.lookAt then say("Camera unavailable") return end
    local dir=item.view or V.pointFacing(item,index) or c.CFrame.LookVector
    if dir.Magnitude<.05 then dir=c.CFrame.LookVector end
    dir=dir.Unit
    local focus=pos+up*1.2
    local delta=dir*(-13)+up*6
    local wall=cast(focus,delta)
    local eye=wall and wall.Position-delta.Unit*.6 or focus+delta
    local d={camera=c,item=item,index=index,kind=c.CameraType,subject=c.CameraSubject,frame=c.CFrame,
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
-- Preview owns only scratch data. Its liveness predicate cannot grant a
-- movement lease. No detour, random arrival, learning or camera calls here.
function V.clearPath()
    V.idlePlan=nil
    V.shownFor=V.settings.livePath and selected or nil
    V.shownReverse=selected and selected.reverse
    V.source=nil
    for _,pair in ipairs(V.pool or {}) do pair.tag.Visible,pair.line.Visible=false,false end
end
function V.previewPath()
    V.clearPath()
    local item=selected
    local h,root=rig()
    if not item or not h or current or paused or pending or recording or not V.settings.livePath then return end
    local origin=feet(root)
    local info={item=item,root=root,h=h,origin=origin,reverse=item.reverse,entry=V.rule(item,"entry"),
        endpoint=resolve(item),canJump=parkour}
    local function alive()
        return V.idlePlan==info and not (disposed or current or pending or paused or recording)
            and V.settings.livePath and selected==item and item.reverse==info.reverse
            and rig()==h and flat(root.Position-origin).Magnitude<3 and math.abs(root.Position.Y-origin.Y)<8
    end
    V.idlePlan=info
    info.previewAlive=alive
    local function compute()
        if not alive() then return end
        local steps=playback(item)
        local first=1
        if steps and info.entry=="Nearest" then
            local best=math.huge
            for i,n in ipairs(steps) do
                local score=(origin-n.pos).Magnitude+(i==#steps and i>2 and 1 or 0)
                if score<best and (not n.jump or V.safeFinish(root,n.pos)) then first,best=i,score end
            end
        end
        local goal=steps and steps[first].pos or resolve(item)
        if not goal then return end
        local plan
        if (origin-goal).Magnitude<.42 then plan={}
        elseif steps and V.openFloor(origin,goal,.65,5) then plan={{p=goal}}
        else
            local path
            local ok,points=pcall(function()
                path=PF:CreatePath({AgentCanJump=parkour,AgentCanClimb=true,WaypointSpacing=4})
                path:ComputeAsync(root.Position,goal)
                if path.Status==Enum.PathStatus.Success then return path:GetWaypoints() end
            end)
            if path then path:Destroy() end
            if not alive() then return end
            if ok and points and #points>1 then
                plan={}
                for i=2,#points do
                    local p=points[i]
                    local from=i==2 and origin or points[i-1].Position
                    if p.Label~="Climb" and (not V.waypointFloor(from,p.Position)
                        or V.needsJump(from,p.Position)
                        or p.Action==Enum.PathWaypointAction.Jump and not V.walkStrip(from,p.Position,.52)) then
                        plan=nil
                        break
                    end
                    if i%32==0 then
                        Run.Heartbeat:Wait()
                        if not alive() then return end
                    end
                    plan[#plan+1]={p=p.Position}
                end
            end
            if not plan then plan=V.walkNetwork(info,origin,goal,alive) end
            -- A long approach can be known even if the jump beyond it isn't.
            if not plan and not steps and parkour and flat(goal-origin).Magnitude>74 and alive() then
                for _,point in ipairs(V.approaches(info,origin,goal)) do
                    local at=origin
                    local prefix={}
                    for _=1,32 do
                        if not alive() then return end
                        local delta=point-at
                        if delta.Magnitude<=1.6 then break end
                        local nextPos=at+delta.Unit*math.min(22,delta.Magnitude)
                        if not V.openFloor(at,nextPos,.95,4.8) then break end
                        prefix[#prefix+1]={p=nextPos}
                        at=nextPos
                        Run.Heartbeat:Wait()
                    end
                    if #prefix>0 then plan=prefix break end
                end
            end
            if not plan and parkour and alive() then
                plan=V.parkourPath(info,origin,goal) or info.prefix
            end
        end
        if not alive() then return end
        info.plan=plan
        info.partial=plan and #plan>0 and (plan[#plan].p-goal).Magnitude>1.6
        if steps and plan and (#plan==0 or (plan[#plan].p-goal).Magnitude<1.6) then
            info.recorded,info.index=steps,first+1
        end
    end
    task.spawn(function()
        local ok,msg=pcall(compute)
        if alive() then
            info.done=true
            if not ok then warn("Heavenly path preview",msg) end
            V.targets()
        end
    end)
end

-- A missing segment is unknown. Do not connect a partial path to the goal.
function V.drawPath(run,root,push)
    local s=V.settings
    local route,aim,lift,land=rgb(134,235,217),rgb(238,173,255),rgb(255,204,112),rgb(137,245,157)
    local center=run.followCenter or resolve(run.item)
    local goal=resolve(run.destination) or center
    local origin=run.origin or feet(root)
    if run.via then push(resolve(run.via),"Via",lift) end
    if s.pathSteering and run.steerTarget then
        push(origin,nil,aim)
        push(run.steerTarget,run.adjustment and "Drift" or "Steer",aim,true)
    end
    local radius=run.followRadius or (human and not run.recorded and not run.item.steps and not run.item.seat and V.rule(run.item,"radius") or 0)
    local tolerance=run.followTolerance or 0
    if goal then
        local title=run.followCenter and string.format("%.1f ± %.1f",radius,tolerance)
            or run.previewAlive and (not run.done and "Planning" or not run.plan and "No preview" or run.partial and "Partial")
            or "Goal"
        if s.peopleLabels and not run.followCenter then
            local n=V.nearCount(run.item,V.displayPopulation())
            if n then title=title.." • "..n.." nearby" end
        end
        push(goal,title,route)
    end
    if s.pathBand and center and radius>0 then
        local function ring(r,color)
            if r<=0 then return end
            for j=0,14 do
                local t=j*math.pi/7
                push(center+Vector3.new(math.sin(t)*r,0,math.cos(t)*r),nil,color,j>0)
            end
        end
        ring(radius,route)
        if tolerance>0 then ring(radius-tolerance,sky) ring(radius+tolerance,sky) end
    end
    if s.pathJumps and run.contact then
        push(run.contact[1],"Lift",lift)
        push(run.contact[2],"Land",land,true)
    end
    local path=run.plan or {}
    local remaining=32
    local function node(p,jump,takeoff,link)
        local text=s.pathJumps and (jump and "Land" or takeoff and "Lift") or s.debug and "Walk" or nil
        push(p,text,text=="Land" and land or text=="Lift" and lift or route,link)
        remaining=remaining-1
    end
    push(origin,nil,route)
    for i=run.planIndex or 1,#path do
        if remaining<=0 then return end
        local n=path[i]
        node(n.p,n.jump,n.takeoff,true)
    end
    local steps=run.recorded
    if steps and not run.via then
        local first=run.index or 1
        if not run.origin and #path>0 then
            if not steps[first] or (steps[first].pos-path[#path].p).Magnitude>1.6 then return end
            first=first+1
        end
        for i=first,math.min(#steps,first+remaining-1) do
            local n=steps[i]
            if n.jump and n.from then node(n.from,false,true,i~=first) end
            node(n.pos,n.jump,n.takeoff,n.jump or i~=first or run.origin~=nil or #path>0)
            if remaining<=0 then break end
        end
    end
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
            source[#source+1]={p=p,label=text and text..(s.distances and "  "..math.floor(d).." st" or ""),
                color=color,link=link,show=d<=s.range}
        end
    end
    if V.camera then push(V.camera.at,"Preview",sky) source[1].show=true end
    if s.livePath and root and (current or V.idlePlan) then
        V.drawPath(current or V.idlePlan,root,push)
    elseif s.debug and current then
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
        local positions=s.peopleLabels and V.displayPopulation()
        local linked=false
        for _,item in ipairs(list) do
            if s.markers=="All" or s.markers=="Enabled" and item.enabled or s.markers=="Selected" and item==selected then
                local count=positions and V.nearCount(item,positions)
                local caption=(s.names and item.name or "")..(count and " • "..count.." nearby" or "")
                push(resolve(item),caption,V.color(item.color),linked and s.lines)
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
            if t.label and not on and s.arrows then
                local dx,dy=x-w*.5,y-h*.5
                if screen.Z<=0 then dx,dy=-dx,-dy end
                local k=math.max(math.abs(dx)/(w*.5-72),math.abs(dy)/(h*.5-18),.001)
                x,y=w*.5+dx/k,h*.5+dy/k
                prefix=math.abs(dx)>math.abs(dy) and (dx>0 and "→ " or "← ") or (dy>0 and "↓ " or "↑ ")
            end
            if t.label and (on or s.arrows) then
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
                line.Rotation=math.deg((math.atan2 or math.atan)(dy,dx))
                line.BackgroundColor3=t.color
                line.BackgroundTransparency=1-s.alpha*.006
                line.Visible=true
            end
        end
        prev=on and screen
    end
end
function V.tick()
    if current and current.item.id and not current.item.kind and not current.arrived
        and not current.completed and next(V.shownPrompts) then V.pathPrompt(current) end
    V.sessionTick()
    local s=V.settings
    if current and s.peopleRule~="Any" and not current.flight and not current.tween and not current.recovering
        and grounded(current.h) and current.item.id and not current.completed and current.phase~="Retry"
        and (not V.allows(current.item,V.displayPopulation()) or current.via and not V.allows(current.via,V.displayPopulation())) then
        stop("Stopped • nearby player limit changed")
    end
    if not V.settings.livePath then
        if V.shownFor or V.idlePlan then V.clearPath() end
    elseif not current and not pending and not paused and not recording then
        local old=V.idlePlan
        local pos=old and resolve(old.item)
        if selected~=V.shownFor or selected and selected.reverse~=V.shownReverse
            or old and (old.entry~=V.rule(selected,"entry") or old.canJump~=parkour
            or pos and old.endpoint and (pos-old.endpoint).Magnitude>2 and old.done) then
            V.previewPath()
        elseif old and (not pos or not old.previewAlive()) then V.clearPath() end
    end
    if V.camera and (V.camera.camera~=workspace.CurrentCamera or os.clock()>=V.camera.deadline or not rig()) then V.restoreCamera() end
    V.targets()
    if V.live and V.extra.Visible and not folded then V.live() end
end
function V.clear()
    V.usedParts,V.usedOutlines=0,0
    V.trimDecor()
    V.clearPath()
    V.restoreCamera()
    V.pool,V.source={},nil
end
function V.applyStyle()
    panel.BackgroundTransparency=1-V.settings.opacity*.01
    tint.BackgroundTransparency=1-V.settings.opacity*.0088
    resize()
end

-- Timed moves and configured staff joins are active only during playback.
-- Shutdown notifications are still restricted to RNG RollAttacks.
function V.keepSessionArmed()
    return V.requestReconnect and (V.settings.sessionMode~="Off" or V.settings.staffHop)
end
function V.endSessionTimers()
    V.sessionAt,V.sessionRemaining,V.sessionKey=nil,nil,nil
end
function V.sessionTick()
    local s=V.settings
    if not V.requestReconnect or s.sessionMode=="Off" then V.endSessionTimers() return end
    if paused then
        if V.sessionAt then V.sessionRemaining=math.max(0,V.sessionAt-os.clock()) V.sessionAt=nil end
        return
    end
    if not current and not V.armed and not pending then V.endSessionTimers() return end
    local key=s.sessionMode.."/"..s.sessionTime
    if key~=V.sessionKey then V.endSessionTimers() V.sessionKey=key end
    if not V.sessionAt then
        V.sessionAt=os.clock()+(V.sessionRemaining or V.time(s.sessionTime))
        V.sessionRemaining=nil
    end
    if os.clock()>=V.sessionAt then V.requestReconnect(s.sessionMode,"Timer") end
end
function V.staffJoined(p)
    if not V.settings.staffHop or not V.requestReconnect or p==player or disposed
        or not (current or V.armed or pending) then return end
    local matches=p.GetAttribute and p:GetAttribute("Staff")==true
    for token in V.settings.staffIds:gmatch("%d+") do
        if tonumber(token)==p.UserId then matches=true break end
    end
    if matches then V.requestReconnect("Server hop","Staff joined") end
end
function V.initReconnect()
    V.rng=game.GameId==10768634654
    if V.studio then return end
    local place=game.PlaceId
    local service=game:GetService("TeleportService")
    if not service then return end
    local function active(t)
        return not disposed and V.rejoining==t and gui.Parent==guiParent and (
            t.source=="Timer" and V.settings.sessionMode==t.mode
            or t.source=="Staff joined" and V.settings.staffHop
            or t.source=="Server closing" and V.settings.shutdown==t.mode)
    end
    local function otherServer()
        local url="https://games.roblox.com/v1/games/"..place.."/servers/Public?sortOrder=Asc&excludeFullGames=true&limit=10"
        local data=game:GetService("HttpService"):JSONDecode(game:HttpGet(url))
        for _,entry in ipairs(data.data) do
            if type(entry.id)=="string" and entry.id:match("^[%x%-]+$") and #entry.id==36
                and entry.id~=game.JobId and entry.playing<entry.maxPlayers then return entry.id end
        end
    end
    local attempt
    local function failed(t)
        if not active(t) or not t.inFlight then return end
        V.clearTransfer()
        t.inFlight=false
        if t.tries>=3 then
            V.rejoining=nil
            say("Rejoin failed • open the experience again")
            refresh()
        else
            say("Rejoin failed • retry in "..(t.tries*3).."s")
            task.delay(t.tries*3,function() attempt(t) end)
        end
    end
    attempt=function(t)
        if not active(t) or t.inFlight then return end
        t.tries=t.tries+1
        local id=t.tries==1 and t.server
        t.inFlight=true
        say(id and "Joining a different server" or "Rejoining this place")
        if V.carryProfile(service)==false then say("Joining • profile transfer unavailable") end
        local ok=pcall(function()
            if id then service:TeleportToPlaceInstance(place,id,player)
            else service:Teleport(place,player) end
        end)
        if not ok then failed(t) end
    end
    if service.TeleportInitFailed then
        listen(service.TeleportInitFailed,function(who,_,_,dest)
            if who==player and dest==place and V.rejoining then failed(V.rejoining) end
        end)
    end
    function V.requestReconnect(mode,source)
        if disposed or V.rejoining or mode=="Off" then return end
        local t={mode=mode,source=source,tries=0}
        stop(source.." • "..mode.." in 3s")
        V.rejoining=t
        refresh()
        if mode=="Server hop" then
            task.spawn(function()
                if not active(t) then return end
                local found,id=pcall(otherServer)
                if found and active(t) then t.server=id end
            end)
        end
        task.delay(3,function() attempt(t) end)
    end
    if Players.PlayerAdded then
        listen(Players.PlayerAdded,function(p)
            V.staffJoined(p)
            -- Attributes set by a server join handler may replicate a little later.
            if V.settings.staffHop and not V.rejoining and (current or V.armed or pending) then
                task.delay(2,function() if p.Parent==Players then V.staffJoined(p) end end)
            end
        end)
    end
    if not V.rng then return end
    local function getCode() return game:GetService("GuiService"):GetErrorCode().Value end
    local lastCode
    local function notice(message)
        local mode=V.settings.shutdown
        if disposed or V.rejoining or mode=="Off" then return end
        local ok,code=pcall(getCode)
        if not ok or not code or code<=1 then
            code=tonumber(tostring(message):lower():match("error code:%s*(%d+)"))
        end
        -- ServerShutdown and DisconnectDevMaintenance. Ignore ordinary
        -- kicks, idle disconnects, network errors and manual exits.
        if code~=288 and code~=274 then return end
        lastCode=code
        V.requestReconnect(mode,"Server closing")
    end
    local eventAvailable=pcall(function()
        listen(game:GetService("GuiService").ErrorMessageChanged,notice)
    end)
    -- The legacy event isn't available everywhere. Use the numeric state
    -- only on clients that already expose it, and only on a transition.
    local readable,initial=pcall(getCode)
    V.shutdownSignal=eventAvailable or readable
    if readable then
        lastCode=initial
        local nextPoll=0
        listen(Run.Heartbeat,function()
            if disposed or V.settings.shutdown=="Off" or os.clock()<nextPoll then return end
            nextPoll=os.clock()+.75
            local ok,code=pcall(getCode)
            if ok and code~=lastCode then
                lastCode=code
                if code==288 or code==274 then notice() end
            end
        end)
    end
end

-- The header and movement controls stay fixed while the page scrolls.
function V.initUI()
    V.pool,V.multi={},{}
    V.returnButton=button(gui,"Return to character",0,5,1,V.restoreCamera)
    V.returnButton.Size=UDim2.fromOffset(172,42)
    V.returnButton.Position=dim(.5,-86,1,-46)
    V.returnButton.Visible=false
    V.returnButton.ZIndex=12
    V.search=round(make("TextBox",body,{Position=dim(0,2,0,47),Size=dim(.47,-4,0,42),
        PlaceholderText="Find a route",Text="",ClearTextOnFocus=false,TextColor3=white,Font=Enum.Font.Gotham,
        TextSize=13,BackgroundColor3=ink,ClipsDescendants=true}))
    outline(V.search,.72)
    listen(V.search:GetPropertyChangedSignal("Text"),function()
        V.query=V.search.Text:lower()
        if Vector2 then body.CanvasPosition=Vector2.new(0,0) end
        redraw()
    end)
    V.details=button(body,"Details",.35,47,.23,function() V.open("Editor") end)
    V.details.TextColor3=sky
    V.policy=button(recovery,"Recovery policy",0,417,1,function() V.open("Recovery") end)
    recovery.CanvasSize=UDim2.fromOffset(0,467)
    local page=V.extra
    local y=0
    local function invoke(fn)
        local ok,err=pcall(fn)
        if not ok then say(tostring(err):match("[^:]+$") or "Could not finish") end
    end
    local icons={
        ["Global rules"]="Rules",["Point rules"]="Rules",["Nearby players"]="Follow",["Map & path"]="Map",
        Recordings="Routes",Groups="Profiles",Routines="Routes",Recovery="Cycle",Respawn="Clock",
        Sessions="Cycle",Interactions="Touch",Appearance="Rules",Diagnostics="Motion",["Help & quick tour"]="Help",
    }
    local function row(...)
        local cells={...}
        local n=#cells
        for i,v in ipairs(cells) do
            local b=button(page,v[1],(i-1)/n,y,1/n,function() invoke(v[2]) end)
            if V.page=="Menu" then
                local key=icons[v[1]] or "Cycle"
                b.Name=v[1]
                b.Text=""
                V.icon(b,key,dim(0,10,.5,-8))
                local caption=label(b,v[1],34,0,-38,42)
                caption.TextSize=13
            end
            if v[3] then active(b,true) end
            if v[4] then b.TextColor3=rgb(255,179,170) end
        end
        y=y+48
    end
    local function title(text)
        heading(text:upper(),y,page)
        y=y+29
    end
    local function note(text,h)
        h=math.max(h or 34,math.ceil(#text/37)*17)
        local l=label(page,text,7,y,-14,h)
        l.TextColor3=subtle
        l.TextSize=12
        l.TextWrapped=true
        l.TextTruncate=Enum.TextTruncate.None
        y=y+(h or 34)+4
        return l
    end
    local function field(placeholder,value,onChange,large)
        local height=large and 94 or 42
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
        y=y+48
    end
    local function step(text,t,k,lo,hi,inc,after)
        local l=label(page,"",7,y,-112,42)
        l.TextSize=13
        local function adjust(d)
            t[k]=math.clamp(math.floor((t[k]+d*inc)*100+.5)/100,lo,hi)
            l.Text=text.."   "..t[k]
            if after and d~=0 then after() end
        end
        adjust(0)
        button(page,"−",.66,y,.17,function() adjust(-1) end)
        button(page,"+",.83,y,.17,function() adjust(1) end)
        y=y+48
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
    local function profileInfo()
        local a=V.lookup(V.db.profiles,V.active)
        title("Active   •   "..(a and a.name or "Workspace"))
        note((V.unsaved() and "Unsaved changes" or a and "Saved" or "No profile loaded").."   •   "..V.storage)
    end
    local function routes() V.open("Routes") end
    function V.showPage()
        local p=V.page
        local shown=p=="Routes" and body or p=="Motion" and prefs or p=="Respawn" and recovery or page
        for _,v in ipairs({body,prefs,recovery,page}) do v.Visible=not folded and v==shown end
        local category=({Players="Follow",Editor="Routes",Rules="Routes",["Make group"]="Routes",Variation="Motion",Transfer="Profiles"})[p] or p
        for _,v in ipairs(tabs) do
            local on=v.name==category
            local color=on and sky or subtle
            v.line.Visible=on
            v.caption.TextColor3=color
            for _,stroke in ipairs(v.strokes) do stroke.BackgroundColor3=color end
            animate(v.button,{BackgroundColor3=on and selectedBg or muted,BackgroundTransparency=on and 0 or .4},.12)
        end
        activity.show()
        activity.playback()
        return shown
    end
    function V.open(p)
        V.endReorder(false)
        if V.page~=p then V.multi={} V.checkedDelete=nil V.ruleSection=nil end
        if V.chosen and p~="Rules" and p~="Routes" and p~="Make group" then V.resetEditor() end
        V.page=p
        V.filter=nil
        V.confirm=nil
        V.generation=(V.generation or 0)+1
        V.live=nil
        local target=V.showPage()
        if target==page then V.paint() return end
        if Vector2 then target.CanvasPosition=Vector2.new(0,0) end
        target.Position=UDim2.fromOffset(13,V.viewTop)
        animate(target,{Position=UDim2.fromOffset(7,V.viewTop)},.15)
        if target==body then redraw() end
    end
    local function home()
        title("Heavenly Macro   /   Routes")
        if selected then row({"Global rules",showPage("Global rules")},{"Point rules",showPage("Rules")})
        else row({"Global rules",showPage("Global rules")}) end
        row({"Nearby players",showPage("Nearby players")},{"Interactions",showPage("Interactions")})
        row({"Sessions",showPage("Sessions")})
        row({"Map & path",showPage("Map")},{"Recordings",routes})
        row({"Groups",showPage("Groups")},{"Routines",showPage("Routines")})
        title("Playback & settings")
        if V.rng then row({"RNG RollAttacks • server shutdown",showPage("Server shutdown")}) end
        row({"Recovery",showPage("Recovery")},{"Respawn",showPage("Respawn")})
        row({"Appearance",showPage("Appearance")},{"Diagnostics",showPage("Diagnostics")})
        row({"Help & quick tour",showPage("Help")})
        note("Profiles   •   "..V.storage)
    end
    local function people()
        local s=V.settings
        local summary=note("",58)
        local function changed() V.batch,V.crowdNext,V.crowdCheck=nil,nil,nil again() end
        cycle("Area",s,"peopleScope",V.enums.peopleScope,changed)
        cycle("Count",s,"peopleFilter",V.enums.peopleFilter,changed)
        note(s.peopleScope=="Point" and "Count each living player once near the destination." or
            "Count along recorded segments, or the direct line from you to a single point. A detour around an obstacle may differ.")
        if s.peopleFilter=="Opponents" then note("Excludes non-neutral teammates. Games without teams count everyone else.") end
        title("Nearby radius • 1 to 250 studs")
        field("Radius in studs",s.peopleRadius,function(text)
            local n=tonumber(text)
            assert(n and n%1==0 and n>=1 and n<=250,"Enter a radius from 1 to 250")
            if n~=s.peopleRadius then s.peopleRadius=n changed() end
        end)
        toggle("Show radius on route",s,"crowdBand")
        toggle("Highlight nearby players",s,"crowdHighlight")
        note("Shows the active or selected route. Only players loaded on this client count.")
        cycle("Allow",s,"peopleRule",V.enums.peopleRule,changed)
        if s.peopleRule=="At least" or s.peopleRule=="Exactly" or s.peopleRule=="Range" then
            step(s.peopleRule=="Exactly" and "Players" or "Minimum",s,"peopleMin",0,200,1,function()
                if s.peopleMin>s.peopleMax then s.peopleMax=s.peopleMin changed() end
            end)
        end
        if s.peopleRule=="At most" or s.peopleRule=="Range" then
            step("Maximum",s,"peopleMax",0,200,1,function()
                if s.peopleMax<s.peopleMin then s.peopleMin=s.peopleMax changed() end
            end)
        end
        note("Limits apply to Start, Next, detours and routine destinations. If the limit is broken and no alternative qualifies, movement stops on stable ground.")
        title("Random playback")
        cycle("Prefer",s,"peopleBias",V.enums.peopleBias,changed)
        if s.peopleBias~="None" then
            toggle("Only pick the best count",s,"strictPick",changed)
            if not s.strictPick then
                step("Boost ×",s,"peopleBoost",1,10,1)
                note("At 4×, the best match gets four times the weight of the least preferred spot. Groups use their first eligible point.")
            end
        end
        toggle("Fair shuffle",s,"fairShuffle",changed)
        note("Reduce the odds for recent visits. More frequent stops get less weight.")
        title("While moving or armed")
        toggle("Switch when count changes",s,"crowdSwitch",changed)
        if s.crowdSwitch then
            step(s.peopleBias=="More" and "Switch below" or "Switch above",s,"crowdThreshold",0,200,1)
            step("Cooldown • s",s,"crowdCooldown",1,120,1)
            note("Switch to a better enabled route on solid ground. Prefer More seeks crowds. Other modes seek fewer players. Routines keep their order.")
        end
        toggle("Show counts on map",s,"peopleLabels")
        row({"Pick matching spot",function()
            assert(not (current or V.armed or pending or paused or picking or recording),"Stop first")
            V.batch=nil
            local item=V.chooseNext("Random")
            assert(item and resolve(item),"No enabled spots match")
            selected=item
            V.open("Routes")
            say(item.name.." • "..V.nearCount(item).." nearby • tap Start")
        end,true})
        note("Pick selects a route without walking. Use Start random on Routes for a new weighted choice. In order keeps your ordering.")
        V.live=function()
            local positions=V.displayPopulation()
            local n=selected and V.nearCount(selected,positions)
            local count=0
            for _,item in ipairs(list) do
                if item.enabled and V.allows(item,positions) then count=count+1 end
            end
            summary.Text=(n and (selected.name.." • "..n.." nearby") or "Select a spot on Routes")..
                "\n"..count.." eligible • within "..s.peopleRadius.." studs"
        end
    end
    local function interactions()
        local s=V.settings
        title("Visible proximity prompts")
        toggle("Interact on the way",s,"interactPath")
        toggle("Interact on arrival",s,"interactEnd")
        step("Arrival attempts",s,"interactCount",1,20,1)
        note("Try the nearest available prompt. Each door or chest is tried once along the way. Arrival attempts are separate and stop if no prompt remains.")
        title("Hold time • seconds")
        row({"Default",function() s.interactHold=-1 again() end,s.interactHold==-1},
            {"Instant",function() s.interactHold=0 again() end,s.interactHold==0})
        field("Seconds",s.interactHold==-1 and "Default" or s.interactHold,function(t)
            if t=="Default" then s.interactHold=-1 return end
            local n=tonumber(t)
            assert(n and n>=0 and n<=30,"Enter 0 to 30 seconds")
            s.interactHold=n again()
        end)
        note("Instant works when the game allows a tap. A required hold always takes priority. Stop releases the prompt.")
        if not V.promptsAvailable then note("This client has no prompt service.") end
    end
    local function sessions()
        local s=V.settings
        title("On profile autoload")
        toggle("Start playback automatically",s,"autoStart")
        note("Save this setting, then set that profile to Autoload. The next time Heavenly Macro runs here, it starts the saved route or a Random pick. Manual Load stays idle.")
        row({"Manage profiles",showPage("Profiles")})
        title("During active playback")
        if not V.requestReconnect then
            note("Server travel is unavailable here. Test it in a published place outside Studio.")
        end
        local function changed()
            if V.rejoining and V.rejoining.source~="Server closing" then V.rejoining=nil refresh() end
            V.endSessionTimers()
            again()
        end
        cycle("On timer",s,"sessionMode",V.enums.sessionMode,changed)
        if s.sessionMode~="Off" then
            field("20m or 20m-40m",s.sessionTime,function(t)
                assert(spawnState.parse(checkInterval(t))>=10,"Choose at least 10 seconds")
                if t~=s.sessionTime then s.sessionTime=t changed() end
            end)
            local counter=note("",40)
            V.live=function()
                counter.Text=V.sessionAt and ("Time left   •   "..spawnState.format(math.max(0,math.ceil(V.sessionAt-os.clock()))))
                    or "Timer runs during playback."
            end
        end
        toggle("Hop on staff join",s,"staffHop",changed)
        if s.staffHop then
            field("User IDs, separated by commas",s.staffIds,function(t)
                assert(#t<=512 and not t:find("[^%d, ]"),"Enter numeric IDs separated by commas")
                s.staffIds=t
            end)
            note("Watch new arrivals matching these user IDs or a Staff attribute set to true by the experience.")
        end
        note("Stop cancels the three-second countdown. Server hop falls back to matchmaking if no public slot is found. The script must be available on the new server.")
        note("Without file storage, the macro asks Roblox to carry the saved Autoload profile during this transfer. Export your other profiles before leaving.")
    end
    local function guide()
        local step=V.guideStep or 1
        local cards={
            {"Choose a destination","On Routes, tap Save here to mark where you stand. Walk away and tap its name, or use Pick target to choose a new spot."},
            {"Preview and walk","Tap Preview to see the destination. Start walks to the selected point. It becomes Stop in the same spot, even when folded."},
            {"Keep your routes","Open Profiles, enter a new name and tap Save as. Use Update for later changes. In Session only mode, copy an export before leaving."},
        }
        local function done()
            V.guideStep=nil
            V.dismissGuide()
            routes()
        end
        title("Quick tour   •   "..step.." / "..#cards)
        row({"Skip tour",done},{step==#cards and "Open Routes" or "Next tip",function()
            if step==#cards then done() else V.guideStep=step+1 V.paint() end
        end,true})
        title(cards[step][1])
        note(cards[step][2],76)
        if step>1 then row({"Previous tip",function() V.guideStep=step-1 V.paint() end}) end
    end
    local function profiles()
        local p=V.lookup(V.db.profiles,V.profile)
        profileInfo()
        local box=field("Name for a new profile",V.profileName or (p and p.name))
        local function action(name)
            return function()
                V.profileAction(name,box.Text,V.raw)
                V.profileName=nil
                again()
            end
        end
        row({"Save as",action("Save as"),true},{"Export / Import",showPage("Transfer")})
        note("Save as copies your routes and settings. Choose a saved profile to load or update it.")
        title("Saved profiles   •   "..#V.db.profiles)
        for _,v in ipairs(V.db.profiles) do
            row({(v.id==V.db.auto and "Auto   •   " or "")..v.name,function()
                V.profile=v.id V.profileName=v.name again()
            end,p==v})
            if p==v then
                row({"Load",confirmAction("Load "..p.name,action("Load")),true},
                    {"Update",confirmAction("Update "..p.name,action("Update"))})
                note("Load replaces this workspace. Update replaces the saved copy. Neither starts a walk.")
                local toggleName=p.id==V.db.auto and "Disable autoload" or "Autoload"
                row({toggleName,action(toggleName),p.id==V.db.auto},{"Delete",confirmAction("Delete "..p.name,action("Delete")),false,true})
                note("Autoload on launch   •   "..(V.validate(game:GetService("HttpService"):JSONDecode(p.data)).settings.autoStart and "Starts playback" or "Loads only"))
                row({"Autostart & sessions",showPage("Sessions")})
                row({"Rename",action("Rename")},{"Duplicate",action("Duplicate")})
            end
        end
        note("Enter a different name above to create an empty profile, rename or duplicate a selected one.")
        row({"Create blank",action("Create")})
    end
    local function transfer()
        note("Export this workspace to copy it. To import, paste JSON, give it a new name and tap Import. Load it from Profiles.")
        local name=field("New profile name for import")
        local raw=field("Profile JSON",V.raw,nil,true)
        row({"Export",function()
            V.raw=V.export()
            raw.Text=V.raw
            if raw.Text~=V.raw then say("Export too large for this text box") return end
            say("Select and copy the JSON")
        end,true},{"Import",function()
            V.profileAction("Import",name.Text,raw.Text)
            V.raw,V.profileName=nil,nil
            V.open("Profiles")
        end})
    end
    local function makeGroup()
        local chosen=V.chosen
        if not chosen or #chosen==0 then note("Select routes first.") return end
        title("Selection   •   "..#chosen.." in tap order")
        local name=field("Group name","Group "..(#V.groups+1))
        local function save(group)
            assert(V.editable(),"Stop before editing")
            local keys=group and table.clone(group.items) or {}
            for _,item in ipairs(chosen) do
                assert(table.find(list,item),"Selection changed")
                if not table.find(keys,item.id) then keys[#keys+1]=item.id end
            end
            assert(#keys<=60,"Group full")
            if not group then
                assert(#V.groups<40,"Group limit reached")
                local text=name.Text:match("^%s*(.-)%s*$")
                assert(#text>0 and #text<=64 and not text:find("%c"),"Enter 1 to 64 characters")
                group={id=V.uid(),name=text,shuffle=false}
                table.insert(V.groups,group)
            end
            group.items=keys
            V.group,V.batch,V.seq=group.id,nil,nil
            V.resetEditor()
            V.open("Groups")
            say("Saved "..group.name.." • "..#keys.." routes")
        end
        row({"Create group",function() save() end,true})
        if #V.groups>0 then
            title("Or add to a group")
            for _,g in ipairs(V.groups) do row({"+  "..g.name,function() save(g) end}) end
        end
        title("Selected routes")
        for i,item in ipairs(chosen) do note(i.."    "..item.name) end
    end
    local function rules(global)
        local items=V.chosen or {selected}
        if not global and #items==0 then note("Select a route first.") return end
        local section=V.ruleSection or "Arrival"
        local function tab(name)
            return {name,function() V.ruleSection=name V.paint() end,section==name}
        end
        title(global and "Defaults for all routes" or #items==1 and items[1].name or #items.." selected routes")
        row(tab("Arrival"),tab("Idle"),tab("Interact"),tab("Playback"))
        if not global then note("Edit a value to override it. Tap Use global to follow the default.") end
        local function display(v)
            if type(v)=="boolean" then return v and "On" or "Off" end
            return tostring(v)
        end
        local function checkTargets()
            if global then return end
            assert(V.editable(),"Stop before editing point rules")
            for _,item in ipairs(items) do assert(table.find(list,item),"Selection changed") end
        end
        local function control(key,text,lo,hi)
            local default=V.settings[key]
            local choices=V.enums[key] or type(default)=="boolean" and {false,true}
            local value,mixed
            if global then value=default
            else
                for i,item in ipairs(items) do
                    local v=item.rules and item.rules[key]
                    if i==1 then value=v elseif v~=value then mixed=true end
                end
            end
            local function apply(v)
                checkTargets()
                if global then V.settings[key]=v
                else for _,item in ipairs(items) do V.setRule(item,key,v) end end
                value,mixed=v,false
                say(text.." • "..(v==nil and "Use global" or display(v)))
            end
            local function shown()
                if mixed then return "Mixed" end
                if value==nil then return "Global • "..display(default) end
                return display(value)
            end
            title(text)
            local width=global and 1 or .62
            local editor,reset
            local function render()
                if choices then
                    editor.TextWrapped=true
                    editor.TextTruncate=Enum.TextTruncate.None
                    editor.Text=shown().."   ›"
                    editor.TextColor3=(global or value~=nil and not mixed) and sky or subtle
                else
                    editor.PlaceholderText=shown()
                    editor.Text=(mixed or value==nil) and "" or display(value)
                end
                if reset then active(reset,not mixed and value==nil) end
            end
            if choices then
                editor=button(page,"",0,y,width,function()
                    invoke(function()
                        local currentValue=value
                        if mixed or value==nil then currentValue=default end
                        local i=table.find(choices,currentValue) or 0
                        apply(choices[i%#choices+1])
                        render()
                    end)
                end)
            else
                editor=round(make("TextBox",page,{Position=UDim2.fromOffset(2,y),Size=dim(width,-4,0,42),
                    TextColor3=white,PlaceholderColor3=subtle,TextSize=13,Font=Enum.Font.Gotham,
                    BackgroundColor3=ink,ClearTextOnFocus=false,ClipsDescendants=true}))
                outline(editor,.66)
                editor.FocusLost:Connect(function()
                    if not editor.Parent then return end
                    invoke(function()
                        local t=editor.Text:match("^%s*(.-)%s*$")
                        if t=="" then return end
                        if lo then
                            local n=tonumber(t)
                            assert(n and (n>=lo and n<=hi or key=="interactHold" and n==-1),"Enter "..lo.." to "..hi)
                            assert(key~="interactCount" or n%1==0,"Enter a whole count")
                            apply(n)
                        else
                            local interval=checkInterval(t)
                            assert(key~="switchTime" or spawnState.parse(interval)>=1,"Use at least 1s")
                            apply(interval)
                        end
                    end)
                    render()
                end)
            end
            editor.Name=key
            if not global then
                reset=button(page,"Use global",width,y,1-width,function()
                    invoke(function() if mixed or value~=nil then apply(nil) render() end end)
                end)
                reset.Name="Inherit "..key
            end
            render()
            y=y+46
        end
        if section=="Arrival" then
            control("captureCamera","Save camera direction")
            if not global then note("Turning this on saves the current view. Turning it off clears the saved view.") end
            control("facing","Facing on arrival")
            control("radius","Human Mode radius • 0 to 12 studs",0,12)
        elseif section=="Idle" then
            note("Turn on Human Mode under Motion. Idle movement skips unsafe ground and routine steps.")
            control("idle","Move after arrival")
            control("idleForward","Move in facing direction")
            control("idleTime","Wait • e.g. 8s or 5s-1m")
            control("idleDistance","Step length • 0.5 to 3 studs",.5,3)
            control("idleChance","Move chance %",0,100)
            control("idleJump","Hop chance %",0,100)
        elseif section=="Interact" then
            control("interactPath","Interact along the route")
            control("interactEnd","Interact on arrival")
            control("interactCount","Arrival repeats • 1 to 20",1,20)
            control("interactHold","Hold seconds • 0 to 30 or -1",0,30)
            note("Use -1 for the prompt duration. Shorter holds still respect the required time.")
            if global then row({"Interactions",showPage("Interactions")}) end
        else
            control("manual","Manual movement")
            control("entry","Recording entry")
            control("recovery","After death")
            control("switchRoutes","Switch routes on a timer")
            control("switchTime","Interval • e.g. 1m-3m")
            if global then row({"Recovery",showPage("Recovery")}) end
        end
        if not global then
            row({"Clear all overrides",confirmAction("Clear all point rules",function()
                checkTargets()
                for _,item in ipairs(items) do
                    for key in pairs(V.ruleKeys) do
                        if item.rules and item.rules[key]~=nil then V.setRule(item,key,nil) end
                    end
                end
                say("Using global rules")
                again()
            end),false,true})
        end
        row({"Back to routes",routes})
    end
    local function editor()
        local item=selected
        if not item then note("Select a point or recording on Routes.") return end
        title(item.name)
        local path=item.steps
        local i=math.clamp(V.node or 1,1,path and #path or 1)
        local n=path and path[i] or item
        local function edit()
            assert(V.editable(),"Stop before editing")
            assert(selected==item,"Selection changed")
        end
        row({"Point rules",showPage("Rules"),true},{path and "Re-record" or "Record over",function()
            edit()
            V.beginRecording(item)
        end})
        if not path then
            row({"Update here",function()
                edit()
                local h,r=rig()
                assert(h and (grounded(h) or h.SeatPart),"Stand on solid ground")
                V.replaceRoute(item,{pos=feet(r),seat=h.SeatPart})
                again()
            end},{"Pick again",function()
                edit()
                V.restoreCamera()
                picking={replace=item}
                V.open("Routes")
                say("Pick a new target for "..item.name)
            end})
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
            V.previewPath()
            redraw() again()
        end
        title("Position   •   X, Y, Z")
        local coords=field("X, Y, Z",string.format("%.3f, %.3f, %.3f",p.X,p.Y,p.Z))
        local applyXYZ={"Apply XYZ",function()
            local values={}
            for part in coords.Text:gmatch("[^,%s]+") do
                local num=tonumber(part)
                assert(num and math.abs(num)<=1e7,"Invalid coordinate")
                table.insert(values,num)
            end
            assert(#values==3,"Enter exactly three coordinates")
            put(V.from(values))
        end,true}
        local preview={"Preview",function() V.previewPoint(item,p,path and i) end}
        if path then
            row(applyXYZ,{"Use here",function()
                local h,r=rig()
                assert(h and grounded(h),"Stand on solid ground")
                put(feet(r))
            end},preview)
        else row(applyXYZ,preview) end
        if path then
            title("Incoming movement")
            if i>1 then
                row({n.jump and "Jump from previous" or "Walk from previous",function()
                    edit()
                    n.jump=not n.jump
                    n.from=n.jump and path[i-1].pos or nil
                    path[i-1].takeoff=n.jump
                    V.previewPath()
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
                V.previewPath()
                redraw() again()
            end
            row({"Insert here after",function() change(i+1,i,true) end},
                {"Delete point",confirmAction("Delete checkpoint",function() change(i,i) end),false,true})
            row({"Trim before",confirmAction("Trim start",function() change(1,i-1) V.node=1 again() end)},
                {"Trim after",confirmAction("Trim end",function() change(i+1,#path) end)})
        end
        row({"Save facing now",function() edit() V.capture(item) say("Facing saved") end},
            {"Clear facing",function() edit() item.face,item.view=nil,nil say("Facing removed") end})
        title("Marker color   •   hex")
        local hex=field("87CEEB",item.color or "87CEEB")
        row({"Apply color",function()
            local value=hex.Text:gsub("^#","")
            assert(value:match("^%x%x%x%x%x%x$"),"Use six hex digits")
            item.color=value redraw() say("Color changed")
        end},{"Return",routes})
    end
    local function sequences(isGroup)
        local items=isGroup and V.groups or V.routines
        local k=isGroup and "group" or "routine"
        local activeItem=V.lookup(items,V[k])
        local function editable()
            assert(V.editable(),"Stop before editing")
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
                    assert(V.settings.user~=0,"Pick someone in Follow first")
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
        row({target and ("Change   •   @"..target.Name) or "Choose a player",showPage("Players"),not target})
        row({"Once",function() V.continuous=false activity.show() again() end,not V.continuous},
            {"Continuous",function() V.continuous=true activity.show() again() end,V.continuous})
        note(V.continuous and "Tap Start to follow. Wait nearby and resume when they move away. Stop ends follow."
            or "Tap Start to catch up. Once finishes when you settle near the player.")
        title("Spacing   •   studs")
        row({"Fixed distance",function() s.varied=false again() end,not s.varied},
            {"Random range",function() s.varied=true again() end,s.varied})
        if s.varied then
            step("Minimum",s,"nearMin",2,60,1,function() s.nearMax=math.max(s.nearMin,s.nearMax) again() end)
            step("Maximum",s,"nearMax",2,60,1,function() s.nearMin=math.min(s.nearMin,s.nearMax) again() end)
            note("Both modes pick one distance each time you start. The value stays fixed while following.")
        else
            step("Distance",s,"follow",2,60,1)
            note("How far to stay from the player. Start a new follow to use a different distance.")
        end
        step("Tolerance",s,"nearby",1,20,1)
        note("How much closer or farther is acceptable. A wider band allows more room before moving again.")
    end
    local friendCache={}
    local function players()
        local s=V.settings
        toggle("Friends only",s,"friends",again)
        search()
        row({"Refresh players",function() friendCache={} again() end})
        local generation=V.generation
        local count=0
        for _,p in ipairs(Players:GetPlayers()) do
            if p~=player and match(p.Name.." "..p.DisplayName) then
                local uid=p.UserId
                if s.friends and friendCache[uid]==nil then
                    local ok,isFriend=pcall(function() return player:IsFriendsWith(uid) end)
                    if disposed or generation~=V.generation then return end
                    if ok then friendCache[uid]=isFriend end
                end
                if not s.friends or friendCache[uid] then
                    count=count+1
                    local b=button(page,"            "..p.DisplayName.."   @"..p.Name,0,y,1,function()
                        s.user=uid
                        V.open("Follow")
                    end)
                    b.TextXAlignment=Enum.TextXAlignment.Left
                    active(b,s.user==uid)
                    if uid>0 then
                        make("ImageLabel",b,{Image="rbxthumb://type=AvatarHeadShot&id="..uid.."&w=48&h=48",
                            BackgroundTransparency=1,Size=UDim2.fromOffset(34,34),Position=UDim2.fromOffset(4,4)})
                    end
                    y=y+48
                end
            end
        end
        if count==0 then note("No matches. Clear the search or turn off Friends only to see everyone here.") end
    end
    local function pathControls()
        local s=V.settings
        toggle("Show live path",s,"livePath",function()
            if s.livePath then V.previewPath()
            else s.debug=false V.clearPath() end
            V.targets()
            again()
        end)
        note("Preview the known path before Start and see changes as you walk. A partial line ends at the last planned step.")
        if s.livePath then
            if not (current or pending or paused) then
                row({"Refresh preview",function()
                    assert(selected,"Select a route first")
                    V.previewPath()
                end})
            end
            toggle("Steering & drift",s,"pathSteering")
            toggle("Takeoffs & landings",s,"pathJumps")
            toggle("Distance bands",s,"pathBand")
        end
    end
    local function diagnostics()
        local s=V.settings
        pathControls()
        if s.livePath or s.debug then toggle("Detailed step labels",s,"debug") end
        local l=note("",278)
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
                r.strategyNote or "Default approach",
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
        local parent={Editor="Routes",Rules="Routes",["Make group"]="Routes",Players="Follow",Transfer="Profiles",Variation="Motion",Guide="Help"}
        if p~="Menu" and p~="Guide" and p~="Profiles" and p~="Follow" then
            local dest=parent[p] or "Menu"
            local back=button(page,"‹ "..dest,0,y,.34,showPage(dest))
            back.TextColor3=sky
            local name=label(page,p,0,y,0,42)
            name.Position=dim(.34,9,0,y)
            name.Size=dim(.66,-12,0,42)
            name.Font=Enum.Font.GothamBold name.TextSize=16
            y=y+49
        end
        if p=="Menu" then home()
        elseif p=="Nearby players" then people()
        elseif p=="Interactions" then interactions()
        elseif p=="Sessions" then sessions()
        elseif p=="Server shutdown" and V.rng then
            title("RNG RollAttacks")
            if V.shutdownSignal then
                cycle("On shutdown",s,"shutdown",V.enums.shutdown,function()
                    V.rejoining=nil refresh() again()
                end)
                note("Rejoin asks Roblox for a new match. Server hop first looks for a different public server with a free slot. If needed, it falls back to Rejoin.")
                note("Only for shutdown or developer maintenance. Tap Stop during the three-second countdown to cancel. Roblox may disconnect before recovery runs.")
            else
                note("This client does not expose server shutdown notices. Rejoin manually if Roblox disconnects.")
            end
            note("Save your profile before leaving. Heavenly Macro must run again on the new server. Sessions controls autostart on profile autoload.")
        elseif p=="Guide" then guide()
        elseif p=="Help" then
            row({"Replay quick tour",function() V.guideStep=1 V.open("Guide") end,true})
            title("Walk or record")
            note("On Routes, Save here marks your feet. Pick target waits for a tap on the map. Surface uses the tap. Top of part aims for the center.")
            note("Tap Record walk, move by hand, then tap Save walk. Details lets you edit checkpoints. Start plays the selected route.")
            title("Manage routes")
            note("Use Edit to drag the ≡ handles. Use Select for groups, bulk rules or deletion. Details lets you update a point or re-record a walk.")
            note("Global rules apply to all routes. A point rule stays in effect until you choose Use global.")
            row({"Global rules",showPage("Global rules")},{"Groups",showPage("Groups")})
            title("Stay in control")
            note("Recovery sets what manual movement does. Drag the title, or tap minus to fold. Stop stays in the header while following, waiting or retrying.")
            note("Map & path shows the route. Preview moves the camera temporarily. Tap Return to character to leave preview.")
            row({"Map & path",showPage("Map")},{"Recovery",showPage("Recovery")})
        elseif p=="Profiles" then profiles()
        elseif p=="Transfer" then transfer()
        elseif p=="Editor" then editor()
        elseif p=="Make group" then makeGroup()
        elseif p=="Rules" or p=="Global rules" then rules(p=="Global rules")
        elseif p=="Follow" then follow()
        elseif p=="Players" then players()
        elseif p=="Routines" or p=="Groups" then sequences(p=="Groups")
        elseif p=="Diagnostics" then diagnostics()
        elseif p=="Appearance" then
            step("UI scale %",s,"scale",70,135,5,V.applyStyle)
            step("Opacity %",s,"opacity",35,100,5,V.applyStyle)
            toggle("Reduced motion",s,"reduced")
            row({"Reset layout",function() s.scale,s.opacity=100,96 V.moved=nil V.applyStyle() again() end})
        elseif p=="Map" then
            pathControls()
            title("Saved points")
            cycle("Show",s,"markers",V.enums.markers)
            toggle("Block avatar at target",s,"avatarMarkers")
            note("Show its saved facing up close, while travelling or during Preview. Distant points stay small.")
            toggle("Names",s,"names")
            toggle("Distances",s,"distances")
            toggle("Direction arrows",s,"arrows")
            toggle("Connecting lines",s,"lines")
            toggle("Checkpoint numbers",s,"numbers")
            step("Marker opacity %",s,"alpha",5,100,5)
            step("Range",s,"range",10,5000,50)
            title("Camera")
            toggle("Move camera on selection",s,"preview")
            toggle("Save camera direction",s,"captureCamera")
            step("Duration • seconds",s,"duration",.1,3,.1)
            row({"Preview",function() assert(selected,"Choose a route") V.previewPoint(selected) end},{"Return",V.restoreCamera})
        elseif p=="Variation" then
            row({human and "Human Mode   •   On" or "Human Mode   •   Off",function() human=not human refresh() again() end,human})
            title("On open ground")
            step("Drift chance %",options,"drift",0,100,5)
            note("How often to shift sideways. Motion sets the size and style of each shift.")
            step("Extra hops %",options,"hop",0,100,5)
            note("Chance of a hop on a safe stretch. Parkour jumps are separate.")
            local tuning={chance=chance}
            step("Detours %",tuning,"chance",0,100,5,function() chance=tuning.chance end)
            note("Chance to visit another nearby enabled point on the way to your destination.")
            local l=note("",50)
            V.live=function() l.Text=humanStatus end
            title("After arrival")
            step("Arrival radius",s,"radius",0,12,.5)
            note("Allow a safe offset in studs around a point. Set zero to aim directly at it.")
            cycle("Facing",s,"facing",V.enums.facing)
            toggle("Idle until stopped",s,"idle",again)
            if s.idle then
                note("For individual points. Enter the wait between small moves, such as 8s-1m.")
                field("8s-22s",s.idleTime,function(t) s.idleTime=checkInterval(t) end)
                toggle("Move in facing direction",s,"idleForward")
                step("Step length",s,"idleDistance",.5,3,.25)
                step("Move chance %",s,"idleChance",0,100,5)
                step("Forward hop %",s,"idleJump",0,100,5)
            end
        elseif p=="Recovery" then
            title("Manual movement")
            cycle("When you steer",s,"manual",V.enums.manual,again)
            note(s.manual=="Ignore" and "The macro keeps steering while you move." or s.manual=="Stop" and
                "Steering ends the macro, including armed respawns." or "Steering pauses the macro. Tap Resume to continue.")
            title("After arrival")
            toggle("Switch routes on a timer",s,"switchRoutes",again)
            if s.switchRoutes then
                note("Wait here, then go to the next enabled route. Random playback shuffles. Single follows list order.")
                field("Time at destination • 10s or 1m-3m",s.switchTime,function(t)
                    assert(spawnState.parse(checkInterval(t))>=1,"Use at least 1 second")
                    s.switchTime=t
                end)
            end
            title("Playback and respawn")
            cycle("After death",s,"recovery",V.enums.recovery)
            cycle("Recording entry",s,"entry",V.enums.entry)
            note("Smart tries the start first, then a reachable checkpoint. Nearest checks nearby contacts first.",64)
            row({"Respawn delay & retry",showPage("Respawn")})
            title("Repeated deaths")
            cycle("Shorten wait",s,"deathBoost",V.enums.deathBoost,again)
            if s.deathBoost~="Off" then
                note("Applies when this many deaths occur within the window. Stop clears the count.")
                step("Deaths",s,"deathCount",2,20,1)
                step("Window • seconds",s,"deathWindow",5,600,5)
                if s.deathBoost=="Seconds" then step("Subtract • seconds",s,"deathCut",1,120,1)
                elseif s.deathBoost=="Percent" then step("Subtract %",s,"deathPercent",1,100,5) end
            end
            title("When stuck")
            note("With Auto retry on, try these actions in order. Unavailable choices fall through. Retry requests an immediate rescan.")
            step("Every N failures",s,"stuckAfter",1,20,1)
            cycle("First",s,"stuckFirst",V.enums.stuckFirst,again)
            cycle("Second",s,"stuckSecond",V.enums.stuckSecond,again)
            cycle("Third",s,"stuckThird",V.enums.stuckThird,again)
            note("Reset can kill your character. A game can handle Reset, Void or Enemy with its own recovery callback.")
            if s.stuckFirst=="Void" or s.stuckFirst=="Enemy" or s.stuckSecond=="Void" or s.stuckSecond=="Enemy"
                or s.stuckThird=="Void" or s.stuckThird=="Enemy" then
                cycle("Recovery travel",s,"stuckTravel",V.enums.stuckTravel)
                note("Within 120 studs, Void walks off a tagged HeavenlyVoid edge. Enemy approaches a living opponent. Tween needs Tween fallback. Teleport checks the corridor before moving.")
            end
            if not options.keepTrying and s.stuckAfter>3 then note("Turn on Keep trying for more than three retries.") end
        end
        if generation~=V.generation then return end
        page.CanvasSize=UDim2.fromOffset(0,y+14)
        if V.live then V.live() end
        if not keep then
            page.Position=UDim2.fromOffset(13,V.viewTop)
            animate(page,{Position=UDim2.fromOffset(7,V.viewTop)},.15)
        end
    end
    V.applyStyle()
end
V.initUI()

local function resetCharacter(char)
    V.clearPath()
    V.restoreCamera()
    if char and char~=player.Character and player.Character and (not current or current.char~=char) then return end
    spawnState.removing=char or player.Character
    spawnState.loseCharacter()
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
    if current and current.char~=char or V.armed and V.armed.char~=char
        or pending and pending.living and pending.living~=char then spawnState.loseCharacter() end
    if not (pending or current or V.armed or paused or recording or V.rejoining) then say("Ready") end
end
function spawnState.advance(ticket)
    local item=ticket.item
    if not V.contains(item) then stop("Route unavailable") return end
    local h,root=rig()
    if h then ticket.living=player.Character
    elseif ticket.living then spawnState.loseCharacter() end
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
        local boosted=ticket.delay<ticket.baseDelay and "Fast restart in " or "Starting in "
        say(boosted..spawnState.format(left).." · "..item.name)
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
        if V.armed and not rig() then spawnState.loseCharacter() end
        if pending then spawnState.advance(pending) end
    end
    if preview>=.2 then
        V.sampling,V.people=true,nil
        preview=0 castChar=nil updateMarker()
        if current or V.armed then spawnState.monitor() end
        if V.tick then V.tick() end
        V.sampling,V.people=nil,nil
        if V.dirty and os.clock()-V.dirty>5 and not V.writing then
            if not pcall(V.flush) then V.dirty=os.clock()+25 say("Learning unsaved • check Profiles") end
        end
    end
end)
cleanup=function()
    if disposed then return end
    disposed=true
    if V.endSessionTimers then V.endSessionTimers() end
    cancelRun()
    V.endReorder(false)
    if V.clear then V.clear() end
    pcall(V.flush)
    Run:UnbindFromRenderStep(binding)
    for _,c in ipairs(connections) do c:Disconnect() end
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
V.initReconnect()
V.watchPrompts()
V.open(V.db.guided and "Routes" or "Guide")
if V.settings.autoStart and V.active and V.active==V.db.auto then
    local route=mode=="Random" and V.chooseNext("Random") or selected
    if route then start(route) else say("Autostart • choose an enabled route") end
end
if not V.settings.reduced then
    local size=panel.Size
    panel.Size=UDim2.fromOffset(size.X.Offset,91)
    animate(panel,{Size=size},.23)
end
