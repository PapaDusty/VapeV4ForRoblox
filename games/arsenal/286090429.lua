-- Outcome, ported to Vape v4 module format.
-- Load through Vape. Requires shared.vape to exist (Vape v4).

local vape = shared.vape

local playersService = game:GetService('Players')
local runService = game:GetService('RunService')
local inputService = game:GetService('UserInputService')
local virtualInput = game:GetService('VirtualInputManager')

local lplr = playersService.LocalPlayer
local gameCamera = workspace.CurrentCamera

local WHITE = Color3.new(1, 1, 1)
local RED = Color3.fromRGB(235, 20, 20)

-- Hardcoded transparency threshold for "Ignore transparent walls" (was Glass min slider, default 10%).
local GLASS_THRESHOLD = 0.1

---------------- HELPERS ----------------
local function make(class, props, parent)
    local object = Instance.new(class)
    for key, value in props do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function getChar()
    local char = lplr.Character
    local hum = char and char:FindFirstChildOfClass('Humanoid')
    return char, hum, hum ~= nil and hum.Health > 0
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
    triggerTeam = true,
    triggerWall = true,
    triggerMode = 'Click',
    triggerRadius = 6,
    triggerDelay = 60,
    triggerDistance = 500,
}

local colors = {
    fov = WHITE,
    crosshair = WHITE,
}

-- runtime state
local picked = {}
local locked = nil
local aimToggled = false
local triggerNext = 0
local triggerHeld = false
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
        if not (settings.aimGlass and hit.Instance.Transparency >= GLASS_THRESHOLD) then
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

---------------- MODULES ----------------
-- Combat: Aimbot (all QOL in one module)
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

---------------- MAIN LOOP ----------------
local function mainLoop(dt)
    local _, _, alive = getChar()

    -- Aimbot
    local aimTarget = nil
    local aiming = false
    if Aimbot.Enabled and alive then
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

    -- FOV circle + crosshair
    fovCircle.Visible = Aimbot.Enabled and settings.aimShowFov and not settings.aimHide
    fovCircle.Size = UDim2.fromOffset(settings.aimFov * 2, settings.aimFov * 2)
    fovStroke.Color = aimTarget and RED or colors.fov
    dot.Visible = settings.aimCrosshair and not settings.aimHide
    dot.BackgroundColor3 = colors.crosshair

    -- Camera aim (RenderPriority.Camera + 1 so it lands after the game's camera update)
    if aimTarget and aiming and Aimbot.Enabled then
        local goal = CFrame.lookAt(gameCamera.CFrame.Position, aimTarget.Position)
        gameCamera.CFrame = gameCamera.CFrame:Lerp(goal, 1 - math.exp(-settings.aimSmooth * dt))
    end
end

runService:BindToRenderStep('Outcome', Enum.RenderPriority.Camera.Value + 1, mainLoop)

---------------- EXTRA INPUT ----------------
-- Toggle RMB mode state
inputService.InputBegan:Connect(function(input, processed)
    if input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
        aimToggled = not aimToggled
    end
end)

---------------- CLEANUP ----------------
vape:Clean(function()
    runService:UnbindFromRenderStep('Outcome')
    triggerRelease()
    if overlay then
        overlay:Destroy()
    end
end)

vape:CreateNotification('Outcome', 'Loaded. Bind Aimbot / Triggerbot in Vape settings.', 6, 'info')
