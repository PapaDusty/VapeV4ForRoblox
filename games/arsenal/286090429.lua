-- Outcome, ported to Vape v4 module format.
-- Load through Vape. Requires shared.vape to exist (Vape v4).

local vape = shared.vape

local playersService = game:GetService('Players')
local runService = game:GetService('RunService')
local inputService = game:GetService('UserInputService')
local virtualInput = game:GetService('VirtualInputManager')
local lighting = game:GetService('Lighting')
local starterPlayer = game:GetService('StarterPlayer')

local lplr = playersService.LocalPlayer
local gameCamera = workspace.CurrentCamera

local WHITE = Color3.new(1, 1, 1)
local RED = Color3.fromRGB(235, 20, 20)
local GREEN = Color3.fromRGB(0, 255, 0)
local CYAN = Color3.fromRGB(80, 220, 255)

---------------- HELPERS ----------------
local function make(class, props, parent)
    local object = Instance.new(class)
    for key, value in props do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function label(parent, text, props)
    local object = make('TextLabel', {
        BackgroundTransparency = 1, Text = text, TextColor3 = WHITE, TextSize = 13,
        Font = Enum.Font.Gotham, TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    for key, value in props do
        object[key] = value
    end
    return object
end

local function getChar()
    local char = lplr.Character
    local hum = char and char:FindFirstChildOfClass('Humanoid')
    return char, hum, hum ~= nil and hum.Health > 0
end

for _, v in {'AntiRagdoll', 'TriggerBot', 'SilentAim', 'AutoRejoin', 'Rejoin', 'Disabler', 'Timer', 'ServerHop', 'MouseTP', 'MurderMystery', 'Swim', 'SpinBot', 'Phase', 'PlayerModel', 'Blink', 'GamingChair', 'SafeWalk', 'XRay', 'Parkour'} do
	vape:Remove(v)
end

---------------- SETTINGS ----------------
local settings = {
    aimTargetPlayers = true,
    aimTargetBots = true,
    aimWall = true,
    aimGlass = true,
    aimTeam = true,
    aimPart = 'Head',
    aimMode = 'Always',
    aimShowFov = true,
    aimCrosshair = true,
    aimSticky = true,
    aimHide = false,
    aimFov = 150,
    aimSmooth = 18,
    aimDistance = 500,
    aimGlassMin = 10,
    triggerTeam = true,
    triggerWall = true,
    triggerMode = 'Click',
    triggerRadius = 6,
    triggerDelay = 60,
    triggerDistance = 500,
    espBoxes = true,
    espNames = true,
    espHealth = true,
    espDistance = true,
    espTracers = false,
    espChams = false,
    espSkeleton = false,
    espHeadDot = false,
    espVisColors = false,
    espRainbow = false,
    espBoxStyle = 'Full',
    espTracerFrom = 'Bottom',
    espThickness = 1,
    espRenderDistance = 2000,
    espXrayAmount = 70,
    fullbright = false,
    camFov = 70,
    speedAmount = 32,
    infiniteJump = false,
    clickTp = false,
    tpPlayerName = '',
}

local colors = {
    boxes = WHITE,
    names = WHITE,
    tracers = CYAN,
    chams = RED,
    fov = WHITE,
    crosshair = WHITE,
    skeleton = WHITE,
}

-- runtime state
local picked = {}
local locked = nil
local aimToggled = false
local triggerNext = 0
local triggerHeld = false
local savedSpot = nil
local isBlocked

---------------- OVERLAY ----------------
local playerGui = lplr:WaitForChild('PlayerGui')
local overlay = make('ScreenGui', {
    Name = 'OutcomeOverlay', IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 1,
}, playerGui)

local function circle(size)
    local frame = make('Frame', {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1,
    }, overlay)
    make('UICorner', { CornerRadius = UDim.new(1, 0) }, frame)
    return frame
end
local fovCircle = circle(300)
local fovStroke = make('UIStroke', { Thickness = 1.5 }, fovCircle)
local dot = circle(4)
dot.BackgroundTransparency = 0

---------------- TARGETS ----------------
-- Bots live in workspace.Entities alongside real players, identified by the __Bot suffix.
local function getBots()
    local bots = {}
    local entities = workspace:FindFirstChild('Entities')
    if not entities then return bots end
    for _, model in entities:GetChildren() do
        if model:IsA('Model') and model.Name:sub(-5) == '__Bot' then
            local humanoid = model:FindFirstChildOfClass('Humanoid')
            if humanoid and humanoid.Health > 0 then
                table.insert(bots, model)
            end
        end
    end
    return bots
end

local function getTargets()
    local targets = {}
    if settings.aimTargetPlayers then
        for _, other in playersService:GetPlayers() do
            local sameTeam = settings.aimTeam and lplr.Team ~= nil and other.Team == lplr.Team
            if other ~= lplr and other.Character and not sameTeam then
                table.insert(targets, other.Character)
            end
        end
    end
    if settings.aimTargetBots then
        for _, model in getBots() do
            table.insert(targets, model)
        end
    end
    return targets
end

---------------- VISIBILITY ----------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

isBlocked = function(origin, offset, model)
    local ignore = { lplr.Character }
    for _ = 1, 10 do
        rayParams.FilterDescendantsInstances = ignore
        local hit = workspace:Raycast(origin, offset, rayParams)
        if not hit or hit.Instance:IsDescendantOf(model) then
            return false
        end
        if not (settings.aimGlass and hit.Instance.Transparency >= settings.aimGlassMin / 100 - 0.001) then
            return true
        end
        table.insert(ignore, hit.Instance)
    end
    return true
end

---------------- AIMBOT LOGIC ----------------
local BODY_PARTS = {
    { names = { 'Head' } },
    { names = { 'UpperTorso', 'Torso' } },
    { names = { 'LeftUpperArm', 'Left Arm' } },
    { names = { 'RightUpperArm', 'Right Arm' } },
    { names = { 'LeftUpperLeg', 'Left Leg' } },
    { names = { 'RightUpperLeg', 'Right Leg' } },
}

local function aimPartOf(model)
    local choice = settings.aimPart
    if choice == 'Head' then
        return model:FindFirstChild('Head')
    elseif choice == 'Torso' then
        return model:FindFirstChild('UpperTorso') or model:FindFirstChild('Torso')
    end
    local current = picked[model]
    if current and current.Parent == model then
        return current
    end
    local choices = {}
    for _, body in BODY_PARTS do
        local part = model:FindFirstChild(body.names[1]) or (body.names[2] and model:FindFirstChild(body.names[2]))
        if part then
            table.insert(choices, part)
        end
    end
    if #choices == 0 then return nil end
    picked[model] = choices[math.random(#choices)]
    return picked[model]
end

local function findTarget()
    local center = gameCamera.ViewportSize / 2
    local best, bestDistance = nil, settings.aimFov
    for _, model in getTargets() do
        local humanoid = model:FindFirstChildOfClass('Humanoid')
        local head = aimPartOf(model)
        if not (humanoid and head and humanoid.Health > 0) then continue end
        local screenPos, onScreen = gameCamera:WorldToViewportPoint(head.Position)
        local distance = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
        local offset = head.Position - gameCamera.CFrame.Position
        if not onScreen or distance >= bestDistance or offset.Magnitude > settings.aimDistance then continue end
        if settings.aimWall and isBlocked(gameCamera.CFrame.Position, offset, model) then
            picked[model] = nil
            continue
        end
        best, bestDistance = head, distance
    end
    return best
end

local function stillValid(part)
    if not (part and part:IsDescendantOf(workspace)) then return false end
    local model = part.Parent
    local humanoid = model:FindFirstChildOfClass('Humanoid')
    if not (humanoid and humanoid.Health > 0) or part ~= aimPartOf(model) then return false end
    local origin = gameCamera.CFrame.Position
    local offset = part.Position - origin
    if offset.Magnitude > settings.aimDistance then return false end
    return not (settings.aimWall and isBlocked(origin, offset, model))
end

---------------- TRIGGERBOT LOGIC ----------------
local function triggerTarget()
    local center = gameCamera.ViewportSize / 2
    local best, bestDistance = nil, settings.triggerRadius
    for _, model in getTargets() do
        local humanoid = model:FindFirstChildOfClass('Humanoid')
        local part = model:FindFirstChild('Head')
            or model:FindFirstChild('UpperTorso')
            or model:FindFirstChild('Torso')
        if not (humanoid and part and humanoid.Health > 0) then continue end
        local screenPos, onScreen = gameCamera:WorldToViewportPoint(part.Position)
        local distance = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
        local offset = part.Position - gameCamera.CFrame.Position
        if not onScreen or distance >= bestDistance or offset.Magnitude > settings.triggerDistance then continue end
        if settings.triggerTeam then
            local other = playersService:GetPlayerFromCharacter(model)
            if other and other.Team ~= nil and other.Team == lplr.Team then continue end
        end
        if settings.triggerWall and isBlocked(gameCamera.CFrame.Position, offset, model) then continue end
        best, bestDistance = part, distance
    end
    return best
end

local function triggerFire()
    local character = lplr.Character
    local tool = character and character:FindFirstChildOfClass('Tool')
    if tool then
        tool:Activate()
    else
        local mouse = inputService:GetMouseLocation()
        virtualInput:SendMouseButtonEvent(mouse.X, mouse.Y, 0, true, game, 0)
        task.delay(0.02, function()
            virtualInput:SendMouseButtonEvent(mouse.X, mouse.Y, 0, false, game, 0)
        end)
    end
end

local function triggerRelease()
    if not triggerHeld then return end
    triggerHeld = false
    local mouse = inputService:GetMouseLocation()
    virtualInput:SendMouseButtonEvent(mouse.X, mouse.Y, 0, false, game, 0)
end

local function updateTriggerbot(enabled)
    local character, humanoid, alive = getChar()
    if not (enabled and alive) then
        triggerRelease()
        return
    end
    local target = triggerTarget()
    if not target then
        triggerRelease()
        return
    end
    if settings.triggerMode == 'Hold' then
        if not triggerHeld then
            triggerHeld = true
            local mouse = inputService:GetMouseLocation()
            virtualInput:SendMouseButtonEvent(mouse.X, mouse.Y, 0, true, game, 0)
            local tool = character:FindFirstChildOfClass('Tool')
            if tool then tool:Activate() end
        end
    else
        local now = os.clock()
        if now >= triggerNext then
            triggerNext = now + settings.triggerDelay / 1000
            triggerFire()
        end
    end
end

---------------- ESP LOGIC ----------------
local visuals = {}

local R15_BONES = {
    { 'Head', 'UpperTorso' }, { 'UpperTorso', 'LowerTorso' },
    { 'UpperTorso', 'LeftUpperArm' }, { 'LeftUpperArm', 'LeftLowerArm' }, { 'LeftLowerArm', 'LeftHand' },
    { 'UpperTorso', 'RightUpperArm' }, { 'RightUpperArm', 'RightLowerArm' }, { 'RightLowerArm', 'RightHand' },
    { 'LowerTorso', 'LeftUpperLeg' }, { 'LeftUpperLeg', 'LeftLowerLeg' }, { 'LeftLowerLeg', 'LeftFoot' },
    { 'LowerTorso', 'RightUpperLeg' }, { 'RightUpperLeg', 'RightLowerLeg' }, { 'RightLowerLeg', 'RightFoot' },
}

local function getBones(model)
    local bones = {}
    local torso = model:FindFirstChild('Torso')
    if torso then
        local function at(x, y)
            return torso.CFrame:PointToWorldSpace(Vector3.new(x, y, 0))
        end
        bones = { { at(0, 1.5), at(0, -1) }, { at(0, 0.7), at(-1.5, 0.5) }, { at(0, 0.7), at(1.5, 0.5) } }
        for _, name in { 'Left Arm', 'Right Arm', 'Left Leg', 'Right Leg' } do
            local limb = model:FindFirstChild(name)
            if limb then
                local top = limb.CFrame:PointToWorldSpace(Vector3.new(0, 0.7, 0))
                local bottom = limb.CFrame:PointToWorldSpace(Vector3.new(0, -1, 0))
                table.insert(bones, { top, bottom })
                if string.find(name, 'Leg') then
                    table.insert(bones, { at(0, -1), top })
                end
            end
        end
    else
        for _, pair in R15_BONES do
            local a, b = model:FindFirstChild(pair[1]), model:FindFirstChild(pair[2])
            if a and b then
                table.insert(bones, { a.Position, b.Position })
            end
        end
    end
    return bones
end

local function setLine(line, from, to, color)
    local delta = to - from
    line.Visible = true
    line.Position = UDim2.fromOffset(from.X + delta.X / 2, from.Y + delta.Y / 2)
    line.Size = UDim2.fromOffset(delta.Magnitude, settings.espThickness)
    line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
    line.BackgroundColor3 = color
end

local function newLines(folder, count)
    local lines = {}
    for i = 1, count do
        lines[i] = make('Frame', { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, Visible = false }, folder)
    end
    return lines
end

local function createVisual(model)
    local folder = make('Folder', {}, overlay)
    local box = make('Frame', { BackgroundTransparency = 1 }, folder)
    local healthBack = make('Frame', { BackgroundColor3 = Color3.new(), BorderSizePixel = 0 }, folder)
    local centered = { Size = UDim2.fromOffset(200, 14), TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.3 }
    visuals[model] = {
        folder = folder,
        box = box,
        bones = newLines(folder, 14),
        corners = newLines(folder, 8),
        headDot = make('Frame', { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0 }, folder),
        boxStroke = make('UIStroke', { Thickness = 1 }, box),
        healthBack = healthBack,
        healthFill = make('Frame', { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, healthBack),
        name = label(folder, model.Name, centered),
        distance = label(folder, '', centered),
        tracer = make('Frame', { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0 }, folder),
        highlight = make('Highlight', { DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, FillTransparency = 0.6 }, model),
    }
    return visuals[model]
end

local function removeVisual(model)
    visuals[model].folder:Destroy()
    visuals[model].highlight:Destroy()
    visuals[model] = nil
end

local function updateEsp(enabled)
    if not enabled then
        for model in visuals do
            removeVisual(model)
        end
        return
    end
    local seen = {}
    for _, model in getTargets() do
        local humanoid = model:FindFirstChildOfClass('Humanoid')
        local root = model:FindFirstChild('HumanoidRootPart')
        if not (humanoid and root and humanoid.Health > 0) then continue end
        local studs = (root.Position - gameCamera.CFrame.Position).Magnitude
        if studs > settings.espRenderDistance then continue end

        seen[model] = true
        local v = visuals[model] or createVisual(model)
        v.highlight.Enabled = settings.espChams
        v.highlight.FillColor = colors.chams

        local mid, onScreen = gameCamera:WorldToViewportPoint(root.Position)
        local top = gameCamera:WorldToViewportPoint(root.Position + Vector3.new(0, 2.8, 0))
        local bottom = gameCamera:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
        local height = math.abs(bottom.Y - top.Y)
        local width = height * 0.6
        local left, y = mid.X - width / 2, top.Y

        v.box.Visible = onScreen and settings.espBoxes and settings.espBoxStyle == 'Full'
        v.box.Position = UDim2.fromOffset(left, y)
        v.box.Size = UDim2.fromOffset(width, height)

        local head = model:FindFirstChild('Head')
        local override = nil
        if settings.espRainbow then
            override = Color3.fromHSV(os.clock() * 0.2 % 1, 1, 1)
        elseif settings.espVisColors and head then
            local blocked = isBlocked(gameCamera.CFrame.Position, head.Position - gameCamera.CFrame.Position, model)
            override = blocked and RED or GREEN
        end
        local boxColor = override or colors.boxes
        v.boxStroke.Color = boxColor
        v.boxStroke.Thickness = settings.espThickness
        v.highlight.FillColor = override or colors.chams

        for _, line in v.corners do
            line.Visible = false
        end
        if onScreen and settings.espBoxes and settings.espBoxStyle == 'Corner' then
            local i = 0
            for _, sx in { 0, 1 } do
                for _, sy in { 0, 1 } do
                    local corner = Vector2.new(left + width * sx, y + height * sy)
                    setLine(v.corners[i + 1], corner, corner + Vector2.new(width * (sx == 0 and 0.25 or -0.25), 0), boxColor)
                    setLine(v.corners[i + 2], corner, corner + Vector2.new(0, height * (sy == 0 and 0.2 or -0.2)), boxColor)
                    i += 2
                end
            end
        end

        for _, line in v.bones do
            line.Visible = false
        end
        if settings.espSkeleton then
            for i, bone in getBones(model) do
                local a, aOn = gameCamera:WorldToViewportPoint(bone[1])
                local b, bOn = gameCamera:WorldToViewportPoint(bone[2])
                if aOn and bOn then
                    setLine(v.bones[i], Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), override or colors.skeleton)
                end
            end
        end

        v.headDot.Visible = false
        if settings.espHeadDot and head then
            local point, visible = gameCamera:WorldToViewportPoint(head.Position)
            v.headDot.Visible = visible
            v.headDot.Position = UDim2.fromOffset(point.X, point.Y)
            v.headDot.BackgroundColor3 = override or colors.skeleton
        end

        local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
        v.healthBack.Visible = onScreen and settings.espHealth
        v.healthBack.Position = UDim2.fromOffset(left - 6, y)
        v.healthBack.Size = UDim2.fromOffset(3, height)
        v.healthFill.Size = UDim2.fromScale(1, ratio)
        v.healthFill.BackgroundColor3 = Color3.fromRGB(255, 0, 0):Lerp(GREEN, ratio)

        v.name.Visible = onScreen and settings.espNames
        v.name.Position = UDim2.fromOffset(mid.X - 100, y - 16)
        v.name.TextColor3 = colors.names

        v.distance.Visible = onScreen and settings.espDistance
        v.distance.Position = UDim2.fromOffset(mid.X - 100, y + height + 2)
        v.distance.Text = math.floor(studs) .. ' studs'

        local heights = { Bottom = 1, Center = 0.5, Top = 0 }
        local from = Vector2.new(gameCamera.ViewportSize.X / 2, gameCamera.ViewportSize.Y * heights[settings.espTracerFrom])
        setLine(v.tracer, from, Vector2.new(mid.X, y + height), override or colors.tracers)
        v.tracer.Visible = onScreen and settings.espTracers
    end
    for model in visuals do
        if not seen[model] then
            removeVisual(model)
        end
    end
end

---------------- WORLD LOGIC ----------------
local normalLight = nil
local xrayApplied = 0

local function updateWorld(humanoid, xrayEnabled, worldEnabled)
    local wanted = xrayEnabled and settings.espXrayAmount / 100 or 0
    if wanted ~= xrayApplied then
        xrayApplied = wanted
        for _, part in workspace:GetDescendants() do
            if part:IsA('BasePart') and not part:IsA('Terrain') and part.Size.Y > 4 then
                local ancestor = part:FindFirstAncestorWhichIsA('Model')
                if not (ancestor and ancestor:FindFirstChildOfClass('Humanoid')) then
                    part.LocalTransparencyModifier = wanted
                end
            end
        end
    end

    if worldEnabled and settings.fullbright and not normalLight then
        normalLight = { Ambient = lighting.Ambient, OutdoorAmbient = lighting.OutdoorAmbient, GlobalShadows = lighting.GlobalShadows }
        lighting.Ambient, lighting.OutdoorAmbient, lighting.GlobalShadows = WHITE, WHITE, false
    elseif (not worldEnabled or not settings.fullbright) and normalLight then
        for key, value in normalLight do
            lighting[key] = value
        end
        normalLight = nil
    end

    gameCamera.FieldOfView = worldEnabled and settings.camFov or 70

    if humanoid then
        if humanoid:GetAttribute('SpeedChanged') and not (vape.Modules and vape.Modules.Speed and vape.Modules.Speed.Enabled) then
            humanoid.WalkSpeed = starterPlayer.CharacterWalkSpeed
            humanoid:SetAttribute('SpeedChanged', nil)
        end
    end
end

---------------- TELEPORT LOGIC ----------------
local function behind(model)
    local root = model:FindFirstChild('HumanoidRootPart')
    return root and root.CFrame * CFrame.new(0, 0, 4)
end

local function teleport(cframe)
    local character = lplr.Character
    if character and character:FindFirstChild('HumanoidRootPart') then
        character:PivotTo(cframe)
        character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.zero
    end
end

local function teleportNearest()
    local here = gameCamera.CFrame.Position
    local best, bestDistance = nil, math.huge
    for _, model in getTargets() do
        local goal = behind(model)
        if goal and (goal.Position - here).Magnitude < bestDistance then
            best, bestDistance = goal, (goal.Position - here).Magnitude
        end
    end
    if best then teleport(best) end
end

local function teleportToPlayer(name)
    if type(name) ~= 'string' or name == '' then return end
    local needle = string.lower(name)
    for _, other in playersService:GetPlayers() do
        if other ~= lplr and string.find(string.lower(other.Name), needle, 1, true) then
            local char = other.Character
            local goal = char and behind(char)
            if goal then teleport(goal); return end
        end
    end
end

local function saveSpot()
    savedSpot = lplr.Character and lplr.Character:GetPivot()
end

local function returnSpot()
    if savedSpot then teleport(savedSpot) end
end

local function teleportToRay(ray)
    rayParams.FilterDescendantsInstances = { lplr.Character }
    local hit = workspace:Raycast(ray.Origin, ray.Direction * 1000, rayParams)
    if hit then
        local look = gameCamera.CFrame.LookVector * Vector3.new(1, 0, 1)
        local position = hit.Position + Vector3.new(0, 3.5, 0)
        teleport(CFrame.lookAt(position, position + look))
    end
end

---------------- MODULES ----------------
-- Combat: Aimbot
local Aimbot = vape.Categories.Combat:CreateModule({
    Name = 'Aimbot',
    Function = function() end,
    Tooltip = 'Smoothly aims at valid targets inside the FOV circle.',
})
Aimbot:CreateToggle({ Name = 'Target Players', Default = true, Function = function(v) settings.aimTargetPlayers = v end })
Aimbot:CreateToggle({ Name = 'Target Bots', Default = true, Function = function(v) settings.aimTargetBots = v end })
Aimbot:CreateToggle({ Name = 'Wall check', Default = true, Function = function(v) settings.aimWall = v end })
Aimbot:CreateToggle({ Name = 'Ignore transparent walls', Default = true, Function = function(v) settings.aimGlass = v end })
Aimbot:CreateToggle({ Name = 'Team check', Default = true, Function = function(v) settings.aimTeam = v end })
Aimbot:CreateDropdown({
    Name = 'Target part',
    List = { 'Head', 'Torso', 'Random' },
    Default = 'Head',
    Function = function(v) settings.aimPart = v end,
})
Aimbot:CreateDropdown({
    Name = 'Mode',
    List = { 'Hold RMB', 'Toggle RMB', 'Always' },
    Default = 'Always',
    Function = function(v) settings.aimMode = v end,
})
Aimbot:CreateToggle({ Name = 'Show FOV', Default = true, Function = function(v) settings.aimShowFov = v end })
Aimbot:CreateToggle({ Name = 'Crosshair', Default = true, Function = function(v) settings.aimCrosshair = v end })
Aimbot:CreateToggle({ Name = 'Sticky lock', Default = true, Function = function(v) settings.aimSticky = v end })
Aimbot:CreateToggle({ Name = 'Hide aim visuals', Default = false, Function = function(v) settings.aimHide = v end })
Aimbot:CreateSlider({ Name = 'FOV', Min = 30, Max = 500, Default = 150, Suffix = 'px', Function = function(v) settings.aimFov = v end })
Aimbot:CreateSlider({ Name = 'Snap speed', Min = 2, Max = 40, Default = 18, Function = function(v) settings.aimSmooth = v end })
Aimbot:CreateSlider({ Name = 'Distance', Min = 50, Max = 2000, Default = 500, Suffix = 'studs', Function = function(v) settings.aimDistance = v end })
Aimbot:CreateSlider({ Name = 'Glass min', Min = 1, Max = 100, Default = 10, Suffix = '%', Function = function(v) settings.aimGlassMin = v end })

-- Combat: Triggerbot
local Triggerbot = vape.Categories.Combat:CreateModule({
    Name = 'Triggerbot',
    Function = function() end,
    Tooltip = 'Auto fires when a valid target is inside the radius around the center.',
})
Triggerbot:CreateToggle({ Name = 'Team check', Default = true, Function = function(v) settings.triggerTeam = v end })
Triggerbot:CreateToggle({ Name = 'Wall check', Default = true, Function = function(v) settings.triggerWall = v end })
Triggerbot:CreateDropdown({
    Name = 'Fire mode',
    List = { 'Click', 'Hold' },
    Default = 'Click',
    Function = function(v) settings.triggerMode = v end,
})
Triggerbot:CreateSlider({ Name = 'Radius', Min = 1, Max = 100, Default = 6, Suffix = 'px', Function = function(v) settings.triggerRadius = v end })
Triggerbot:CreateSlider({ Name = 'Delay', Min = 0, Max = 500, Default = 60, Suffix = 'ms', Function = function(v) settings.triggerDelay = v end })
Triggerbot:CreateSlider({ Name = 'Distance', Min = 50, Max = 2000, Default = 500, Suffix = 'studs', Function = function(v) settings.triggerDistance = v end })

-- Visuals: ESP
local ESP = vape.Categories.Visuals:CreateModule({
    Name = 'ESP',
    Function = function() end,
    Tooltip = 'Draws boxes, names, health, tracers, chams, and skeleton on targets.',
})
ESP:CreateToggle({ Name = 'Boxes', Default = true, Function = function(v) settings.espBoxes = v end })
ESP:CreateToggle({ Name = 'Names', Default = true, Function = function(v) settings.espNames = v end })
ESP:CreateToggle({ Name = 'Health bars', Default = true, Function = function(v) settings.espHealth = v end })
ESP:CreateToggle({ Name = 'Distance', Default = true, Function = function(v) settings.espDistance = v end })
ESP:CreateToggle({ Name = 'Tracers', Default = false, Function = function(v) settings.espTracers = v end })
ESP:CreateToggle({ Name = 'Chams', Default = false, Function = function(v) settings.espChams = v end })
ESP:CreateToggle({ Name = 'Skeleton', Default = false, Function = function(v) settings.espSkeleton = v end })
ESP:CreateToggle({ Name = 'Head dot', Default = false, Function = function(v) settings.espHeadDot = v end })
ESP:CreateToggle({ Name = 'Visible/hidden colors', Default = false, Function = function(v) settings.espVisColors = v end })
ESP:CreateToggle({ Name = 'Rainbow', Default = false, Function = function(v) settings.espRainbow = v end })
ESP:CreateDropdown({
    Name = 'Box style',
    List = { 'Full', 'Corner' },
    Default = 'Full',
    Function = function(v) settings.espBoxStyle = v end,
})
ESP:CreateDropdown({
    Name = 'Tracer from',
    List = { 'Bottom', 'Center', 'Top' },
    Default = 'Bottom',
    Function = function(v) settings.espTracerFrom = v end,
})
ESP:CreateSlider({ Name = 'Line thickness', Min = 1, Max = 5, Default = 1, Function = function(v) settings.espThickness = v end })
ESP:CreateSlider({ Name = 'Render distance', Min = 50, Max = 5000, Default = 2000, Suffix = 'studs', Function = function(v) settings.espRenderDistance = v end })
ESP:CreateColorSlider({
    Name = 'Box color', DefaultOpacity = 1,
    Function = function(h, s, v) colors.boxes = Color3.fromHSV(h, s, v) end,
})
ESP:CreateColorSlider({
    Name = 'Name color', DefaultOpacity = 1,
    Function = function(h, s, v) colors.names = Color3.fromHSV(h, s, v) end,
})
ESP:CreateColorSlider({
    Name = 'Tracer color', DefaultOpacity = 1,
    Function = function(h, s, v) colors.tracers = Color3.fromHSV(h, s, v) end,
})
ESP:CreateColorSlider({
    Name = 'Chams color', DefaultOpacity = 1,
    Function = function(h, s, v) colors.chams = Color3.fromHSV(h, s, v) end,
})
ESP:CreateColorSlider({
    Name = 'Skeleton color', DefaultOpacity = 1,
    Function = function(h, s, v) colors.skeleton = Color3.fromHSV(h, s, v) end,
})

-- Visuals: X-Ray (own module so it gets its own bindable toggle)
local XRay = vape.Categories.Visuals:CreateModule({
    Name = 'X-Ray',
    Function = function() end,
    Tooltip = 'Makes tall world parts (walls) see-through.',
})
XRay:CreateSlider({ Name = 'Wall see-through', Min = 10, Max = 100, Default = 70, Suffix = '%', Function = function(v) settings.espXrayAmount = v end })

-- Visuals: World
local World = vape.Categories.Visuals:CreateModule({
    Name = 'World',
    Function = function() end,
    Tooltip = 'Fullbright and camera FOV adjustment.',
})
World:CreateToggle({ Name = 'Fullbright', Default = false, Function = function(v) settings.fullbright = v end })
World:CreateSlider({ Name = 'Camera FOV', Min = 40, Max = 120, Default = 70, Function = function(v) settings.camFov = v end })

-- Movement: Speed
local Speed = vape.Categories.Movement:CreateModule({
    Name = 'Speed',
    Function = function() end,
    Tooltip = 'Custom walk speed and infinite jump.',
})
Speed:CreateSlider({ Name = 'Walk speed', Min = 16, Max = 150, Default = 32, Function = function(v) settings.speedAmount = v end })
Speed:CreateToggle({ Name = 'Infinite jump', Default = false, Function = function(v) settings.infiniteJump = v end })

-- Movement: Teleport (master toggle = click TP)
local Teleport = vape.Categories.Movement:CreateModule({
    Name = 'Teleport',
    Function = function(callback) settings.clickTp = callback end,
    Tooltip = 'Click / tap teleport. Other teleport actions in options.',
})
Teleport:CreateButton({ Name = 'Teleport to nearest target', Function = function() teleportNearest() end })
Teleport:CreateTextBox({
    Name = 'Player name',
    Placeholder = 'Username',
    Function = function(text) settings.tpPlayerName = text end,
})
Teleport:CreateButton({ Name = 'Teleport to player', Function = function() teleportToPlayer(settings.tpPlayerName) end })
Teleport:CreateButton({ Name = 'Save spot', Function = function() saveSpot() end })
Teleport:CreateButton({ Name = 'Return to spot', Function = function() returnSpot() end })

---------------- MAIN LOOP ----------------
local function mainLoop(dt)
    local character, humanoid, alive = getChar()

    -- Aimbot
    local aimTarget = nil
    if Aimbot.Enabled and alive then
        local aiming
        if settings.aimMode == 'Always' then
            aiming = true
        elseif settings.aimMode == 'Toggle RMB' then
            aiming = aimToggled
        else
            aiming = inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
        end
        if aiming and settings.aimSticky and settings.aimMode ~= 'Always' and stillValid(locked) then
            aimTarget = locked
        else
            aimTarget = findTarget()
        end
        locked = aiming and aimTarget or nil
    else
        locked = nil
    end
    for model in picked do
        if not (locked and locked.Parent == model) then
            picked[model] = nil
        end
    end

    -- Triggerbot
    updateTriggerbot(Triggerbot.Enabled)

    -- World
    updateWorld(humanoid, XRay.Enabled, World.Enabled)

    -- Speed
    if humanoid then
        if Speed.Enabled then
            humanoid.WalkSpeed = settings.speedAmount
            humanoid:SetAttribute('SpeedChanged', true)
        end
    end

    -- FOV circle + crosshair
    fovCircle.Visible = Aimbot.Enabled and settings.aimShowFov and not settings.aimHide
    fovCircle.Size = UDim2.fromOffset(settings.aimFov * 2, settings.aimFov * 2)
    fovStroke.Color = aimTarget and RED or colors.fov
    dot.Visible = settings.aimCrosshair and not settings.aimHide
    dot.BackgroundColor3 = colors.crosshair

    -- Camera aim (after camera update because of RenderPriority.Camera + 1)
    if aimTarget and Aimbot.Enabled then
        local aiming
        if settings.aimMode == 'Always' then aiming = true
        elseif settings.aimMode == 'Toggle RMB' then aiming = aimToggled
        else aiming = inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) end
        if aiming then
            local goal = CFrame.lookAt(gameCamera.CFrame.Position, aimTarget.Position)
            gameCamera.CFrame = gameCamera.CFrame:Lerp(goal, 1 - math.exp(-settings.aimSmooth * dt))
        end
    end

    -- ESP
    updateEsp(ESP.Enabled)
end

runService:BindToRenderStep('Outcome', Enum.RenderPriority.Camera.Value + 1, mainLoop)

---------------- EXTRA INPUT ----------------
-- Toggle RMB mode state
inputService.InputBegan:Connect(function(input, processed)
    if input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
        aimToggled = not aimToggled
    end
end)

-- Infinite jump
inputService.JumpRequest:Connect(function()
    local _, humanoid, alive = getChar()
    if Speed.Enabled and settings.infiniteJump and alive and humanoid then
        humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end)

-- Click / tap teleport
inputService.InputBegan:Connect(function(input, processed)
    if settings.clickTp and not processed and input.UserInputType == Enum.UserInputType.MouseButton1 then
        local mouse = inputService:GetMouseLocation()
        teleportToRay(gameCamera:ViewportPointToRay(mouse.X, mouse.Y))
    end
end)
inputService.TouchTapInWorld:Connect(function(position, processed)
    if settings.clickTp and not processed then
        teleportToRay(gameCamera:ScreenPointToRay(position.X, position.Y))
    end
end)

---------------- CLEANUP ----------------
vape:Clean(function()
    runService:UnbindFromRenderStep('Outcome')
    triggerRelease()
    for model in visuals do
        removeVisual(model)
    end
    if normalLight then
        for key, value in normalLight do
            lighting[key] = value
        end
        normalLight = nil
    end
    if overlay then
        overlay:Destroy()
    end
    if xrayApplied ~= 0 then
        for _, part in workspace:GetDescendants() do
            if part:IsA('BasePart') and not part:IsA('Terrain') then
                part.LocalTransparencyModifier = 0
            end
        end
    end
end)

vape:CreateNotification('Outcome', 'Loaded. Bind modules in Vape settings.', 6, 'info')
