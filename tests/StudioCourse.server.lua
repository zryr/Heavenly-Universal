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
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
params.FilterDescendantsInstances = {folder}

local function observe(character)
    local root = character:WaitForChild("HumanoidRootPart", 10)
    local hum = character:WaitForChild("Humanoid", 10)
    if not root or not hum or not character.Parent then return end
    local function reset()
        local pos = Vector3.new(-12, 104, 0)
        character:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(1, 0, 0)))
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
local function watch(p)
    p.CharacterAdded:Connect(observe)
    if p.Character then task.spawn(observe, p.Character) end
end
Players.PlayerAdded:Connect(watch)
for _, p in ipairs(Players:GetPlayers()) do watch(p) end
