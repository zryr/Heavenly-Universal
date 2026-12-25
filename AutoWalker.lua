-- Heavenly Universal | Auto Walker
-- Standalone LocalScript in StarterPlayer > StarterPlayerScripts.
-- Session routes survive character respawns. All travel uses normal walking and jumping.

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
        if item.enabled and item ~= main and not item.steps then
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
local human, chance = false, 15
local current, pending, paused, recording, picking, marker
local redraw, refresh, start, stop, finishRecord, updateMarker
local direction = Vector3.zero
local function rig()
    local char = player.Character
    if not char or not char.Parent then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Health > 0 then return hum,root end
end
local function grounded(h)
    return h.FloorMaterial ~= Enum.Material.Air
end
local function flat(v) return Vector3.new(v.X,0,v.Z) end
local function cast(origin, delta)
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = {player.Character}
    params.RespectCanCollide = true
    return workspace:Raycast(origin,delta,params)
end
local function feet(root)
    local hit = cast(root.Position,Vector3.new(0,-12,0))
    return hit and hit.Position or root.Position-Vector3.new(0,3,0)
end
local function resolve(item)
    if not item then return end
    if item.steps then return item.steps[#item.steps].pos end
    if not item.part then return item.pos end
    if item.part:IsDescendantOf(workspace) then
        return item.part.CFrame:PointToWorldSpace(item.offset)
    end
end

-- Touch-friendly compact panel. The status and Stop stay visible when folded.
local rgb, dim = Color3.fromRGB, UDim2.new
local ink, white, blue, muted = rgb(28,29,36),rgb(239,244,250),rgb(135,206,235),rgb(47,51,65)
local function round(obj)
    make("UICorner",obj,{CornerRadius=UDim.new(0,8)})
    return obj
end
local panel = round(make("Frame",gui,{BackgroundColor3=ink,Position=UDim2.fromOffset(12,16),
    Size=UDim2.fromOffset(324,420),Active=true,ClipsDescendants=true}))
make("UIStroke",panel,{Color=blue,Transparency=.55})
local function label(parent, text, x,y,w,h)
    return make("TextLabel",parent,{Text=text,BackgroundTransparency=1,TextColor3=white,
        TextSize=14,Font=Enum.Font.GothamMedium,TextXAlignment=Enum.TextXAlignment.Left,
        Position=UDim2.fromOffset(x,y),Size=dim(1,w,0,h),TextTruncate=Enum.TextTruncate.AtEnd})
end
local function button(parent,title,x,y,width,fn)
    local b = round(make("TextButton",parent,{Position=dim(x,2,0,y),Size=dim(width,-4,0,38),
        Text=title,TextColor3=white,BackgroundColor3=muted,Font=Enum.Font.GothamMedium,
        TextSize=13,TextTruncate=Enum.TextTruncate.AtEnd}))
    b.Activated:Connect(fn)
    return b
end
local function active(b,on)
    b.BackgroundColor3 = on and blue or muted
    b.TextColor3 = on and ink or white
end
local header = label(panel,"Heavenly  /  Walker",12,4,-144,40)
header.TextColor3 = blue
header.Active = true
local status = label(panel,"Save a point or record a walk.",12,45,-24,36)
status.TextWrapped = true
status.TextSize = 13
local function say(s) if not disposed then status.Text = s end end
local folded, drag
local function resize(x,y)
    local area = gui.AbsoluteSize
    local w = math.min(338,math.max(240,area.X-8))
    local height = folded and 88 or math.min(492,math.max(180,area.Y-16))
    panel.Size = UDim2.fromOffset(w,height)
    panel.Position = UDim2.fromOffset(math.clamp(x or panel.Position.X.Offset,0,math.max(0,area.X-w)),
        math.clamp(y or panel.Position.Y.Offset,0,math.max(0,area.Y-height)))
end
local body = make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=UDim2.fromOffset(6,86),Size=dim(1,-12,1,-92),ScrollBarThickness=3,
    ScrollBarImageColor3=blue,CanvasSize=UDim2.fromOffset(0,0),ScrollingDirection=Enum.ScrollingDirection.Y})
local top = make("Frame",panel,{Position=dim(.61,0,0,5),Size=dim(.38,0,0,40),BackgroundTransparency=1})
local fold
fold = button(top,"–",0,0,.4,function()
    folded = not folded
    body.Visible = not folded
    fold.Text = folded and "+" or "–"
    resize()
end)
local halt = button(top,"Stop",.4,0,.6,function() stop("Stopped") end)
halt.BackgroundColor3 = rgb(150,56,73)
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
        current = nil
        brake()
    end
    pending = nil
end
stop = function(message)
    cancelRun()
    paused,recording,picking = nil,nil,false
    say(message)
    refresh()
end
local function valid(run)
    return current==run and not disposed and player.Character==run.char and run.root.Parent==run.char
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
local function onFloor(run)
    for _=1,30 do
        if not valid(run) then return false end
        if grounded(run.h) then return true end
        if not waitFor(run,.07) then return false end
    end
    return false
end

-- A waypoint may be a normal navmesh point or a recorded landing.
local function steer(run,pos,jump,check,precise)
    local root,h = run.root,run.h
    local startTime, progress, best = os.clock(),os.clock(),math.huge
    local airborne = false
    if jump then
        if not onFloor(run) then return false,"Need solid ground" end
        h.Jump = true
    end
    while valid(run) do
        local now = os.clock()
        local delta = flat(pos-root.Position)
        local dist = delta.Magnitude
        local floor = grounded(h)
        if not floor then airborne = true end
        if check and check() then return false,"Path changed" end
        local tolerance = precise and 1.1 or 1.85
        if dist <= tolerance and floor and (not jump or airborne) and math.abs(feet(root).Y-pos.Y)<2.8 then
            return true
        end
        if jump and airborne and floor and precise then return false,"Missed landing" end
        if jump and not airborne and now-startTime>.65 then return false,"Jump unavailable" end
        if dist<best-.18 then best,progress = dist,now end
        if now-progress>2 or now-startTime>12 then return false,"No progress" end
        direction = dist>.15 and delta.Unit or Vector3.zero
        Run.Heartbeat:Wait()
    end
    return false,"Cancelled"
end

local function navigate(run,target,precise,canDetour)
    local reason = "Unreachable"
    for attempt=1,3 do
        if not valid(run) then return false,"Cancelled" end
        brake()
        if not onFloor(run) then return false,"Waiting for ground" end
        if target==run.via and (not human or not target.enabled or not table.find(list,target)) then
            return false,"Detour cancelled"
        end
        local goal = resolve(target)
        if not goal then return false,"Target unavailable" end
        local here = feet(run.root)
        if (goal-here).Magnitude <= (precise and 1 or 1.8) then return true end
        local path = PF:CreatePath({AgentCanJump=true,WaypointSpacing=4})
        local ok = pcall(function() path:ComputeAsync(run.root.Position,goal) end)
        if not valid(run) then path:Destroy() return false,"Cancelled" end
        if ok and path.Status == Enum.PathStatus.Success then
            local pts = path:GetWaypoints()
            local index, blocked = 2,false
            run.block = path.Blocked:Connect(function(n) if n>=index then blocked=true end end)
            local function changed()
                local loc = resolve(target)
                return blocked or not loc or (loc-goal).Magnitude>3
                    or (target==run.via and (not human or not target.enabled or not table.find(list,target)))
            end
            local reached = false
            for n=2,#pts do
                index = n
                local node = pts[n]
                local jump = node.Action==Enum.PathWaypointAction.Jump
                run.progress = n.."/"..#pts
                say(run.label.."  ·  "..run.progress)
                reached,reason = steer(run,node.Position,jump,changed,precise and n==#pts)
                if not reached then break end
                if canDetour and human and not run.tried and #pts>=5 and n>=math.ceil(#pts/2)
                    and n<#pts and not jump and pts[n+1].Action==Enum.PathWaypointAction.Walk then
                    run.tried=true
                    run.via=detour(list,run.item,feet(run.root),goal,chance,resolve,math.random)
                    if run.via then break end
                end
            end
            run.block:Disconnect()
            run.block=nil
            path:Destroy()
            if not valid(run) then return false,"Cancelled" end
            brake()
            if run.via and canDetour then return true,"Detour" end
            local dest = resolve(target)
            if reached and dest and (feet(run.root)-dest).Magnitude <= (precise and 1.6 or 2.8) then return true end
            reason = reason or "Endpoint out of reach"
        else
            path:Destroy()
            reason="No walkable path"
        end
        if attempt<3 and not waitFor(run,.25*attempt) then return false,"Cancelled" end
    end
    return false,reason
end

local function travel(run)
    local item = run.item
    run.label=item.name
    if not item.steps then
        if run.via and human and run.via.enabled and table.find(list,run.via) then
            run.label="Via "..run.via.name
            navigate(run,run.via,false,false)
            if not valid(run) then return false,"Cancelled" end
        end
        run.via=nil
        run.label=item.name
        local ok,msg=navigate(run,item,false,true)
        if msg=="Detour" then return travel(run) end
        return ok,msg
    end
    while run.index<=#item.steps and valid(run) do
        local step = item.steps[run.index]
        run.label=item.name.."  "..run.index.."/"..#item.steps
        say(run.label)
        local ok,msg
        if step.jump then
            ok,msg=navigate(run,{pos=step.from},true,false)
            if ok then
                ok,msg=steer(run,step.pos,true,nil,true)
                if valid(run) then brake() end
            end
        else
            ok,msg=navigate(run,step,step.takeoff==true,false)
        end
        if not ok then return false,msg end
        if not valid(run) then return false,"Cancelled" end
        brake()
        if step.wait and not waitFor(run,step.wait) then return false,"Cancelled" end
        run.index=run.index+1
    end
    return true
end
local function saveProgress(run)
    return {item=run.item,index=run.index,tried=run.tried,via=run.via}
end
local function pause()
    if not current then return end
    paused=saveProgress(current)
    cancelRun()
    say("Paused  ·  "..paused.item.name)
    refresh()
end
start = function(item,resume)
    if recording then say("Save the recording first") return end
    cancelRun()
    pending,paused,picking=nil,nil,false
    local h,root=rig()
    if not h or not item or not item.enabled or not table.find(list,item) then
        say(not h and "Character unavailable" or "Select an enabled route")
        refresh()
        return
    end
    local run={item=item,char=player.Character,h=h,root=root,index=resume and resume.index or 1,
        tried=resume and resume.tried,via=resume and resume.via}
    current,last,selected=run,item,item
    say("Planning  ·  "..item.name)
    redraw()
    task.spawn(function()
        local success,ok,reason=pcall(travel,run)
        if current~=run then return end
        cancelRun()
        if not success then warn("Heavenly Walker",ok) reason="Planner error" end
        if success and ok then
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
    if hit.Normal.Y<.65 then
        local beside=cast(goal+hit.Normal*2.6+Vector3.new(0,2,0),Vector3.new(0,-60,0))
        if not beside or beside.Normal.Y<.65 then say("No standing room here") return end
        goal=beside.Position
    end
    local item={pos=goal}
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
            Anchored=true,Material=Enum.Material.Neon,Color=blue,CastShadow=false})
    end
    marker.Position=pos+Vector3.new(0,.6,0)
end
updateMarker=function()
    local point=resolve(current and (current.via or current.item) or selected)
    if point then mark(point) elseif marker then marker:Destroy() marker=nil end
end

local play=button(body,"Start",0,0,.33,function()
    if current then pause()
    elseif paused then start(paused.item,paused)
    else start(selected) end
end)
active(play,true)
button(body,"Next",.33,0,.33,function()
    local nextMode=mode=="Random" and mode or "In order"
    start(choose(list,nextMode,selected,current and current.item or selected,math.random))
end)
local record=button(body,"Record",.66,0,.34,function()
    if recording then finishRecord() return end
    local h,r=rig()
    if #list>=60 then say("Remove a route first") return end
    if not h or not grounded(h) then say("Stand on solid ground") return end
    stop("Recording")
    local pos=feet(r)
    recording={steps={{pos=pos}},root=r,last=pos,began=os.clock()}
    refresh()
end)
button(body,"Save here",0,44,.5,function()
    local h,r=rig()
    if not h or not grounded(h) or recording then say("Stop recording and stand on ground") return end
    add({pos=feet(r)})
end)
local picker=button(body,"Pick target",.5,44,.5,function()
    if recording then return end
    picking=not picking
    say(picking and "Tap the ground or a platform" or "Selection cancelled")
    refresh()
end)
local modeButton=button(body,"",0,90,.5,function()
    mode=({Single="In order",["In order"]="Random",Random="Single"})[mode]
    last=nil
    refresh()
end)
local respawn=button(body,"",.5,90,.5,function()
    auto=not auto
    if not auto and pending then pending=nil say("Start cancelled") end
    refresh()
end)
local function stepper(y,title,adjust)
    local titleLabel=label(body,title,6,y,-114,38)
    button(body,"−",.66,y,.17,function() adjust(-1) refresh() end)
    button(body,"+",.83,y,.17,function() adjust(1) refresh() end)
    return titleLabel
end
local delayLabel=stepper(134,"Delay",function(d) delay=math.clamp(delay+d,0,30) end)
local humanButton=button(body,"",0,178,1,function()
    human=not human
    refresh()
end)
local chanceLabel=stepper(222,"Chance",function(d) chance=math.clamp(chance+d*5,0,100) end)
local entry=round(make("TextBox",body,{Position=UDim2.fromOffset(2,269),Size=dim(.65,-4,0,38),
    ClearTextOnFocus=false,Text="",PlaceholderText="Route name",TextColor3=white,
    Font=Enum.Font.Gotham,TextSize=14,BackgroundColor3=muted,ClipsDescendants=true}))
button(body,"Rename",.65,269,.35,function()
    local s=entry.Text:match("^%s*(.-)%s*$")
    if selected and #s>0 and #s<=64 then selected.name=s redraw() else say("Select a route and enter a short name") end
end)
local function shift(by)
    local i=table.find(list,selected)
    if i and list[i+by] then list[i],list[i+by]=list[i+by],list[i] redraw() end
end
button(body,"Up",0,313,.2,function() shift(-1) end)
button(body,"Down",.2,313,.25,function() shift(1) end)
button(body,"Copy",.45,313,.25,function()
    if selected then
        local item=table.clone(selected)
        item.name=selected.name.." copy"
        add(item)
    end
end)
local confirm
local remove=button(body,"Delete",.7,313,.3,function()
    if not selected then return end
    if confirm~=selected then
        confirm=selected
        refresh()
        task.delay(3,function() if not disposed then confirm=nil refresh() end end)
        return
    end
    if (current and current.item==selected) or (paused and paused.item==selected) then stop("Removed route") end
    local i=table.find(list,selected)
    table.remove(list,i)
    if selected==last then last=nil end
    selected=list[i] or list[#list]
    confirm=nil
    redraw()
end)
local count=label(body,"Saved routes",6,354,-12,30)
count.TextColor3=blue
local rows=make("Frame",body,{BackgroundTransparency=1,Position=UDim2.fromOffset(0,386),Size=dim(1,-3,0,0)})
refresh=function()
    play.Text=current and "Pause" or paused and (paused.failed and "Retry" or "Resume") or "Start"
    record.Text=recording and "Save walk" or "Record"
    active(record,recording~=nil)
    picker.Text=picking and "Cancel pick" or "Pick target"
    active(picker,picking)
    modeButton.Text="Mode · "..mode
    respawn.Text=auto and "Respawn · On" or "Respawn · Off"
    active(respawn,auto)
    delayLabel.Text="Respawn delay  "..delay.."s"
    humanButton.Text=human and "Human Mode · On" or "Human Mode · Off"
    active(humanButton,human)
    chanceLabel.Text="Detour chance  "..chance.."%"
    remove.Text=confirm and confirm==selected and "Sure?" or "Delete"
    count.Text="Saved routes  ·  "..#list.." / 60"
    updateMarker()
end
redraw=function()
    rows:ClearAllChildren()
    entry.Text=selected and selected.name or ""
    for n,item in ipairs(list) do
        local row=button(rows,n..". "..item.name..(item.steps and "  ["..#item.steps.."]" or ""),0,(n-1)*43,.78,function()
            if paused and paused.item~=item then paused=nil end
            selected=item
            confirm=nil
            redraw()
        end)
        active(row,selected==item)
        local toggle=button(rows,item.enabled and "On" or "Off",.78,(n-1)*43,.22,function()
            item.enabled=not item.enabled
            if not item.enabled and ((current and current.item==item) or (paused and paused.item==item)) then
                stop("Route disabled")
            end
            redraw()
        end)
        active(toggle,item.enabled)
    end
    rows.Size=dim(1,-3,0,#list*43)
    body.CanvasSize=UDim2.fromOffset(0,396+#list*43)
    refresh()
end

local function resetCharacter()
    cancelRun()
    paused,picking=nil,false
    if recording then finishRecord() end
    say("Waiting for character")
    refresh()
end
local function spawned(char)
    resetCharacter()
    if not auto then say("Ready") return end
    local ticket={}
    pending=ticket
    task.spawn(function()
        local readyAt
        local timeout=os.clock()+25
        while pending==ticket and player.Character==char and not disposed do
            local h=rig()
            if h and grounded(h) then
                readyAt=readyAt or os.clock()
                local left=math.ceil(readyAt+delay-os.clock())
                if left<=0 then
                    pending=nil
                    start(choose(list,mode,selected,last,math.random))
                    return
                end
                say("Starting in "..left.."s  ·  Stop to cancel")
            else
                readyAt=nil
                if os.clock()>timeout then pending=nil say("Spawn timed out") return end
            end
            task.wait(.1)
        end
    end)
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
        if current and not valid(current) then stop("Waiting for respawn") end
    end
    if preview>=.2 then preview=0 updateMarker() end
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
Run:BindToRenderStep(binding,Enum.RenderPriority.Input.Value+1,function()
    if current and valid(current) and gui.Parent==guiParent then current.h:Move(direction,false) end
end)
redraw()
