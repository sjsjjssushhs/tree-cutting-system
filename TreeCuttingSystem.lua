local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local CONFIG = {
    TreeCount = 6,
    TreeRadius = 12,
    TreeHealth = 5,
    ChopRange = 7,
    ChopCooldown = 0.4,
    RespawnDelay = 20,
    LogCount = 3,
}

if _G.TreeCuttingSystem and _G.TreeCuttingSystem.Cleanup then
    _G.TreeCuttingSystem.Cleanup()
end

local cleanedUp = false
local mouseHeld = false
local holdActive = false
local connections = {}
local tools = {}
local trees = {}
local cooldowns = {}

local folder = Instance.new("Folder")
folder.Name = "TreeCuttingSystem"
folder.Parent = workspace

local treeFolder = Instance.new("Folder")
treeFolder.Name = "Trees"
treeFolder.Parent = folder

local logFolder = Instance.new("Folder")
logFolder.Name = "Logs"
logFolder.Parent = folder

local function track(connection)
    table.insert(connections, connection)
    return connection
end

local function ensureStats(player)
    local leaderstats = player:FindFirstChild("leaderstats")
    if not leaderstats then
        leaderstats = Instance.new("Folder")
        leaderstats.Name = "leaderstats"
        leaderstats.Parent = player
    end

    local wood = leaderstats:FindFirstChild("Wood")
    if not wood then
        wood = Instance.new("IntValue")
        wood.Name = "Wood"
        wood.Value = 0
        wood.Parent = leaderstats
    end
end

local function createProgressBar(tree)
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "ChopProgress"
    billboard.Adornee = tree.Trunk
    billboard.Size = UDim2.fromOffset(120, 24)
    billboard.StudsOffset = Vector3.new(0, 9, 0)
    billboard.AlwaysOnTop = true
    billboard.Enabled = false

    local background = Instance.new("Frame")
    background.Size = UDim2.fromScale(1, 1)
    background.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
    background.BorderSizePixel = 0
    background.Parent = billboard

    local bar = Instance.new("Frame")
    bar.Name = "Bar"
    bar.Size = UDim2.fromScale(0, 1)
    bar.BackgroundColor3 = Color3.fromRGB(120, 200, 90)
    bar.BorderSizePixel = 0
    bar.Parent = background

    billboard.Parent = tree.Model
    return { Gui = billboard, Bar = bar }
end

local function createTree(position)
    local model = Instance.new("Model")
    model.Name = "Tree"

    local root = Instance.new("Part")
    root.Name = "Root"
    root.Size = Vector3.new(0.2, 0.2, 0.2)
    root.Transparency = 1
    root.Anchored = true
    root.CanCollide = false
    root.CanTouch = false
    root.CanQuery = false
    root.Parent = model

    local trunk = Instance.new("Part")
    trunk.Name = "Trunk"
    trunk.Size = Vector3.new(2, 8, 2)
    trunk.Color = Color3.fromRGB(110, 72, 40)
    trunk.Material = Enum.Material.Wood
    trunk.Anchored = true
    trunk.CFrame = CFrame.new(0, 4, 0)
    trunk.Parent = model

    local leaves = Instance.new("Part")
    leaves.Name = "Leaves"
    leaves.Size = Vector3.new(6, 4, 6)
    leaves.Color = Color3.fromRGB(55, 130, 65)
    leaves.Material = Enum.Material.Grass
    leaves.Anchored = true
    leaves.CanCollide = false
    leaves.CFrame = CFrame.new(0, 9, 0)
    leaves.Parent = model

    model.PrimaryPart = root
    model.Parent = treeFolder
    model:PivotTo(CFrame.new(position))

    local tree = {
        Model = model,
        Trunk = trunk,
        Leaves = leaves,
        Position = position,
        Health = CONFIG.TreeHealth,
        Active = true,
    }
    tree.Progress = createProgressBar(tree)
    table.insert(trees, tree)
    return tree
end

local function createStump(position)
    local stump = Instance.new("Part")
    stump.Name = "Stump"
    stump.Size = Vector3.new(2, 1, 2)
    stump.Position = position + Vector3.new(0, 0.5, 0)
    stump.Color = Color3.fromRGB(90, 58, 32)
    stump.Material = Enum.Material.Wood
    stump.Anchored = true
    stump.Parent = treeFolder
    return stump
end

local function spawnLog(position)
    local log = Instance.new("Part")
    log.Name = "Log"
    log.Size = Vector3.new(1, 1, 3)
    log.Position = position + Vector3.new(math.random(-3, 3), 1, math.random(-3, 3))
    log.Color = Color3.fromRGB(140, 95, 50)
    log.Material = Enum.Material.Wood
    log.CustomPhysicalProperties = PhysicalProperties.new(2, 0.2, 0.2)
    log.Parent = logFolder
    log.AssemblyLinearVelocity = Vector3.new(math.random(-2, 2), 4, math.random(-2, 2))

    track(log.Touched:Connect(function(hit)
        if not log.Parent or log:GetAttribute("Collected") then
            return
        end

        local player = Players:GetPlayerFromCharacter(hit.Parent)
        if not player then
            return
        end

        log:SetAttribute("Collected", true)
        ensureStats(player)
        local wood = player.leaderstats:FindFirstChild("Wood")
        if wood then
            wood.Value += 1
        end
        log:Destroy()
    end))
end

local function findNearestTree(position)
    local nearest = nil
    local nearestDistance = CONFIG.ChopRange

    for _, tree in ipairs(trees) do
        if tree.Active and tree.Trunk.Parent then
            local distance = (tree.Trunk.Position - position).Magnitude
            if distance <= nearestDistance then
                nearest = tree
                nearestDistance = distance
            end
        end
    end

    return nearest
end

local function flashTree(tree)
    local originalColor = tree.Trunk.Color
    tree.Trunk.Color = Color3.fromRGB(190, 140, 80)
    task.delay(0.08, function()
        if not cleanedUp and tree.Trunk.Parent then
            tree.Trunk.Color = originalColor
        end
    end)
end

local function updateProgress(tree)
    tree.Progress.Gui.Enabled = true
    local tween = TweenService:Create(tree.Progress.Bar, TweenInfo.new(0.15), {
        Size = UDim2.fromScale(tree.Health / CONFIG.TreeHealth, 1),
    })
    tween:Play()
end

local function fallTree(tree)
    tree.Active = false
    tree.Progress.Gui.Enabled = false

    for index, value in ipairs(trees) do
        if value == tree then
            table.remove(trees, index)
            break
        end
    end

    local base = CFrame.new(tree.Position)
    local fallRotation = CFrame.Angles(math.rad(80), 0, 0)

    for _, part in ipairs({ tree.Trunk, tree.Leaves }) do
        local relative = base:ToObjectSpace(part.CFrame)
        local target = base * fallRotation * relative
        local tween = TweenService:Create(part, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
            CFrame = target,
        })
        tween:Play()
    end

    task.delay(0.75, function()
        if cleanedUp or not tree.Model.Parent then
            return
        end

        local position = tree.Position
        tree.Model:Destroy()
        local stump = createStump(position)

        for _ = 1, CONFIG.LogCount do
            spawnLog(position)
        end

        task.delay(CONFIG.RespawnDelay, function()
            if cleanedUp then
                return
            end
            if stump.Parent then
                stump:Destroy()
            end
            createTree(position)
        end)
    end)
end

local function chop(player, tool)
    if cleanedUp or not tool or tool.Parent ~= player.Character then
        return
    end

    local now = tick()
    if (cooldowns[player] or 0) > now then
        return
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return
    end

    cooldowns[player] = now + CONFIG.ChopCooldown
    local tree = findNearestTree(root.Position)
    if not tree then
        return
    end

    tree.Health -= 1
    flashTree(tree)
    updateProgress(tree)

    if tree.Health <= 0 then
        fallTree(tree)
    end
end

local function createAxe(player)
    local tool = Instance.new("Tool")
    tool.Name = "Woodcutter Axe"
    tool.ToolTip = "Hold left mouse button near a tree to chop"
    tool.RequiresHandle = true

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(0.35, 0.35, 2.5)
    handle.Color = Color3.fromRGB(110, 72, 40)
    handle.Material = Enum.Material.Wood
    handle.CanCollide = false
    handle.CanTouch = false
    handle.CanQuery = false
    handle.Parent = tool

    local blade = Instance.new("Part")
    blade.Name = "Blade"
    blade.Size = Vector3.new(0.25, 1.2, 1.1)
    blade.Color = Color3.fromRGB(180, 190, 200)
    blade.Material = Enum.Material.Metal
    blade.CanCollide = false
    blade.CanTouch = false
    blade.CanQuery = false
    blade.CFrame = CFrame.new(0, 0, -1.2)
    blade.Parent = tool

    local weld = Instance.new("WeldConstraint")
    weld.Part0 = handle
    weld.Part1 = blade
    weld.Parent = handle

    track(tool.Activated:Connect(function()
        chop(player, tool)
    end))

    table.insert(tools, tool)
    return tool
end

local function giveAxe(player)
    ensureStats(player)
    local backpack = player:FindFirstChild("Backpack")
    if not backpack or backpack:FindFirstChild("Woodcutter Axe") then
        return
    end

    local tool = createAxe(player)
    tool.Parent = backpack
end

local function setupPlayer(player)
    ensureStats(player)

    track(player.CharacterAdded:Connect(function()
        task.delay(0.5, function()
            if not cleanedUp then
                giveAxe(player)
            end
        end)
    end))

    task.delay(0.5, function()
        if not cleanedUp then
            giveAxe(player)
        end
    end)
end

track(UserInputService.InputBegan:Connect(function(input, processed)
    if processed or input.UserInputType ~= Enum.UserInputType.MouseButton1 or holdActive then
        return
    end

    local player = Players.LocalPlayer
    if not player then
        return
    end

    local tool = player.Character and player.Character:FindFirstChild("Woodcutter Axe")
    if not tool then
        return
    end

    mouseHeld = true
    holdActive = true

    task.spawn(function()
        while mouseHeld and not cleanedUp and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) do
            local character = player.Character
            local equippedTool = character and character:FindFirstChild("Woodcutter Axe")
            if equippedTool then
                chop(player, equippedTool)
            end
            task.wait(CONFIG.ChopCooldown)
        end
        holdActive = false
    end)
end))

track(UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        mouseHeld = false
    end
end))

for _, player in ipairs(Players:GetPlayers()) do
    setupPlayer(player)
end

track(Players.PlayerAdded:Connect(setupPlayer))

for index = 1, CONFIG.TreeCount do
    local angle = math.rad((index - 1) * (360 / CONFIG.TreeCount))
    local position = Vector3.new(
        math.cos(angle) * CONFIG.TreeRadius,
        0,
        math.sin(angle) * CONFIG.TreeRadius
    )
    createTree(position)
end

_G.TreeCuttingSystem = {
    Cleanup = function()
        if cleanedUp then
            return
        end

        cleanedUp = true
        mouseHeld = false

        for _, connection in ipairs(connections) do
            connection:Disconnect()
        end

        for _, tool in ipairs(tools) do
            if tool.Parent then
                tool:Destroy()
            end
        end

        folder:Destroy()
        cooldowns = {}
        trees = {}
        _G.TreeCuttingSystem = nil
    end,
}
