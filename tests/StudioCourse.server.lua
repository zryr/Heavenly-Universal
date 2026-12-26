-- Optional test fixture. Use as a Script in ServerScriptService in a
-- BLANK Studio place alongside the AutoWalker LocalScript. Never ships
-- with the single-file client. Positions are fixtures, not map measurements.
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then return end
local Players = game:GetService("Players")
local folder = Instance.new("Folder")
folder.Name = "Heavenly test course"
folder.Parent = workspace

local blue = Color3.fromRGB(91, 189, 255)
local mint = Color3.fromRGB(122, 237, 175)
local function pad(name, x, height, z, width, depth, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Anchored = true
    part.Size = Vector3.new(width, 1, depth)
    part.CFrame = CFrame.new(x, height + 99.5, z)
    part.Color = color or blue
    part.Parent = folder
    return part
end
local start = pad("Start", -12, 0, 0, 24, 32)
pad("A", 5, 0, -3, 4.7, 4.7)
pad("B", 13, 1, 2, 4.7, 4.7)
pad("C", 21, 2, -3, 4.7, 4.7)
pad("D", 29, 1, 2, 4.7, 4.7)
pad("Goal", 44, 0, 0, 20, 24, mint)
-- The separate bridge goes around a 25-stud gap on the OTHER axis.
pad("Side bridge", -21, 0, 28.5, 2.4, 25, Color3.fromRGB(255, 215, 126))
pad("Bridge goal", -12, 0, 47, 24, 12, mint)
-- Optional Script attribute Course = "Bridges" or "Follow" before Play.
-- Keep the original parkour course and its spawn unchanged by default.
local course = script:GetAttribute("Course")
local spawnPoint = Vector3.new(-12,104,0)
local facing = Vector3.new(1,0,0)
if course == "Bridges" then
    local amber = Color3.fromRGB(255, 215, 126)
    local width = script:GetAttribute("Wide") and 6 or 2.4
    local a = pad("Bridge start", 300, 0, 0, 32, 24)
    pad("First bridge", 290.83, 0, 37.5, width, 51, amber)
    pad("Turn", 297, 0, 76.5, 42, 27)
    if not script:GetAttribute("RemoveSecond") then
        pad("Second bridge", 395, 0, 76.93, 154, width, amber)
    end
    pad("Far shore", 490, 0, 56, 36, 76)
    local b = pad("Bridge finish", 490, 0, 0, 36, 36, mint)
    local reverse = script:GetAttribute("Reverse")
    start = reverse and b or a
    spawnPoint = Vector3.new(reverse and 490 or 300,104,0)
    if reverse then facing = -facing end
elseif course == "Follow" then
    start = pad("Follow test floor", 340, 0, 244, 160, 92)
    spawnPoint = Vector3.new(278,104,226)
end

-- Two-client test only. The second avatar is a scripted target, independent
-- of that client's movement controller. It pauses, runs and turns every lap.
local function movingTarget(character, root, hum)
    local points = {
        Vector3.new(300,103,226), Vector3.new(390,103,226),
        Vector3.new(390,103,262), Vector3.new(300,103,262),
    }
    local wasAnchored = root.Anchored
    root.Anchored = true
    local index, delay, at = 1, 5, points[1]
    local connection
    connection = RunService.Heartbeat:Connect(function(dt)
        if not character.Parent or not root.Parent or hum.Health<=0 then
            connection:Disconnect()
            if root.Parent then root.Anchored = wasAnchored end
            return
        end
        local nextIndex = index % #points + 1
        local delta = points[nextIndex] - at
        if delay>0 then
            delay = delay - dt
        elseif delta.Magnitude<=10*dt then
            at, index = points[nextIndex], nextIndex
            delay = index==1 and 5 or index==3 and 3 or 0
            print("[Heavenly Studio] target corner", index, "pause", delay)
        else
            at = at + delta.Unit*(10*dt)
        end
        root.CFrame = CFrame.lookAt(at, at+delta.Unit)
    end)
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
params.FilterDescendantsInstances = {folder}

local function observe(character, target)
    local root = character:WaitForChild("HumanoidRootPart", 10)
    local hum = character:WaitForChild("Humanoid", 10)
    if not root or not hum or not character.Parent then return end
    if target then
        print("[Heavenly Studio] Follow target", character.Name)
        movingTarget(character, root, hum)
        return
    end
    local function reset()
        character:PivotTo(CFrame.lookAt(spawnPoint, spawnPoint + facing))
        root.AssemblyLinearVelocity = Vector3.zero
    end
    reset()
    local previous, last, airborne, t = nil, nil, false, 0
    local track
    track = RunService.Heartbeat:Connect(function(dt)
        if not character.Parent or not root.Parent or hum.Health <= 0 then
            track:Disconnect()
            return
        end
        t = t + dt
        local p = root.Position
        if p.Y < 84 then
            print("[Heavenly Studio] MISS after", last and last.Name, p, "• reset to Start")
            previous, last, airborne = nil, nil, false
            reset()
            return
        end
        local hit = workspace:Raycast(p, Vector3.new(0,-8,0), params)
        if hum.FloorMaterial == Enum.Material.Air or not hit then
            if not airborne and last then
                print("[Heavenly Studio] left", last.Name, "at", p, "velocity", root.AssemblyLinearVelocity)
            end
            airborne = true
            return
        end
        if hit.Instance ~= previous or airborne then
            if hit.Instance == start then t = 0 end
            print("[Heavenly Studio] contact", hit.Instance.Name, hit.Position, "seconds", t)
            previous, last, airborne = hit.Instance, hit.Instance, false
        end
    end)
end
local watched, count = {}, 0
local function watch(p)
    if watched[p] then return end
    watched[p], count = true, count+1
    local target = course=="Follow" and count==2
    p.CharacterAdded:Connect(function(character) observe(character, target) end)
    if p.Character then task.spawn(observe, p.Character, target) end
end
Players.PlayerRemoving:Connect(function(p) watched[p]=nil end)
Players.PlayerAdded:Connect(watch)
for _, p in ipairs(Players:GetPlayers()) do watch(p) end
