local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")

local PREFIX = "[Lanternwood Installer]"
local ROOT_NAME = "LanternwoodSurvival"

local SERVER_SOURCE = [=[
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

if not RunService:IsServer() then
    return
end

local replicatedRoot = ReplicatedStorage:WaitForChild("LanternwoodSurvival")
local remotes = replicatedRoot:WaitForChild("Remotes")
local hungerRemote = remotes:WaitForChild("HungerRemote")
local treeRemote = remotes:WaitForChild("TreeRemote")
local craftRemote = remotes:WaitForChild("CraftRemote")
local inventoryRemote = remotes:WaitForChild("InventoryRemote")

local CHOP_SOUND_ID = "rbxassetid://1911987235"
local HUNGER_MAX = 100
local HUNGER_DRAIN_PER_SECOND = 0.25
local STARVATION_DAMAGE_PER_SECOND = 2
local TREE_MAX_HEALTH = 100
local TREE_DAMAGE = 25
local MAX_CHOP_DISTANCE = 14
local CHOP_COOLDOWN = 0.35

local foodValues = {
    Berry = 20,
    Bread = 30,
    ["Cooked Meat"] = 40,
}

local recipes = {
    {
        Name = "Campfire",
        Description = "A warm light source for your camp.",
        Cost = { Wood = 8 },
        Result = { Item = "Campfire", Count = 1 },
    },
    {
        Name = "Wooden Planks",
        Description = "Two processed wooden planks.",
        Cost = { Wood = 4 },
        Result = { Item = "Planks", Count = 2 },
    },
    {
        Name = "Basic Wooden Tools",
        Description = "A simple wooden tool.",
        Cost = { Wood = 6 },
        Result = { Item = "WoodenTools", Count = 1 },
    },
}

local recipeByName = {}
for _, recipe in ipairs(recipes) do
    recipeByName[recipe.Name] = recipe
end

local playerData = {}

local function getPlayerData(player)
    local data = playerData[player]
    if not data then
        data = {
            Hunger = HUNGER_MAX,
            Inventory = {
                Wood = 0,
                Planks = 0,
                Campfire = 0,
                WoodenTools = 0,
            },
            LastChop = 0,
            LastCraft = 0,
            LastEat = 0,
            HungerSend = 0,
        }
        playerData[player] = data
    end
    return data
end

local function sendInventory(player)
    inventoryRemote:FireClient(player, getPlayerData(player).Inventory)
end

local function sendCraftData(player)
    craftRemote:FireClient(player, "Data", {
        Recipes = recipes,
        Inventory = getPlayerData(player).Inventory,
    })
end

local function giveTool(player, toolName, isCampfire)
    local backpack = player:FindFirstChildOfClass("Backpack")
    if not backpack then
        return
    end

    local tool = Instance.new("Tool")
    tool.Name = toolName
    tool.RequiresHandle = true
    tool.ToolTip = toolName

    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = isCampfire and Vector3.new(2, 1, 2) or Vector3.new(1, 1, 5)
    handle.Color = isCampfire and Color3.fromRGB(105, 72, 43) or Color3.fromRGB(135, 98, 58)
    handle.Material = Enum.Material.Wood
    handle.CanCollide = false
    handle.Parent = tool

    if isCampfire then
        local light = Instance.new("PointLight")
        light.Color = Color3.fromRGB(255, 164, 72)
        light.Brightness = 2
        light.Range = 14
        light.Parent = handle
    end

    tool.Parent = backpack
end

local function canAfford(inventory, cost)
    for item, count in pairs(cost) do
        if (inventory[item] or 0) < count then
            return false
        end
    end
    return true
end

local function payCost(inventory, cost)
    for item, count in pairs(cost) do
        inventory[item] = (inventory[item] or 0) - count
    end
end

local function addInventory(player, item, count)
    local data = getPlayerData(player)
    data.Inventory[item] = (data.Inventory[item] or 0) + count
    sendInventory(player)
    sendCraftData(player)
end

local function setupPlayer(player)
    getPlayerData(player)

    player.CharacterAdded:Connect(function()
        local data = getPlayerData(player)
        data.Hunger = HUNGER_MAX
        hungerRemote:FireClient(player, HUNGER_MAX)
        sendInventory(player)
        sendCraftData(player)
    end)

    sendInventory(player)
    sendCraftData(player)
end

for _, player in ipairs(Players:GetPlayers()) do
    setupPlayer(player)
end

Players.PlayerAdded:Connect(setupPlayer)
Players.PlayerRemoving:Connect(function(player)
    playerData[player] = nil
end)

local lastTime = os.clock()
RunService.Heartbeat:Connect(function()
    local now = os.clock()
    local delta = math.min(now - lastTime, 0.5)
    lastTime = now

    for player, data in pairs(playerData) do
        if player.Parent == Players then
            if data.Hunger > 0 then
                data.Hunger = math.max(0, data.Hunger - HUNGER_DRAIN_PER_SECOND * delta)
            end

            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            if data.Hunger <= 0 and humanoid and humanoid.Health > 0 then
                humanoid.Health = math.max(0, humanoid.Health - STARVATION_DAMAGE_PER_SECOND * delta)
            end

            data.HungerSend = data.HungerSend + delta
            if data.HungerSend >= 0.25 then
                data.HungerSend = 0
                hungerRemote:FireClient(player, data.Hunger)
            end
        end
    end
end)

local function eatFood(player, tool)
    if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
        return
    end

    local character = player.Character
    if not character or tool.Parent ~= character then
        return
    end

    local data = getPlayerData(player)
    local now = os.clock()
    if now - data.LastEat < 0.5 then
        return
    end

    local restore = tool:GetAttribute("LanternwoodFood")
    if type(restore) ~= "number" then
        restore = foodValues[tool.Name]
    end
    if type(restore) ~= "number" then
        return
    end

    if data.Hunger >= HUNGER_MAX then
        craftRemote:FireClient(player, "Notice", "Hunger is full.")
        return
    end

    data.LastEat = now
    data.Hunger = math.min(HUNGER_MAX, data.Hunger + restore)
    hungerRemote:FireClient(player, data.Hunger)
    craftRemote:FireClient(player, "Notice", "Ate " .. tool.Name .. ". Hunger restored.")

    local count = tool:GetAttribute("LanternwoodFoodCount")
    if type(count) == "number" and count > 1 then
        tool:SetAttribute("LanternwoodFoodCount", count - 1)
    else
        tool:Destroy()
    end
end

hungerRemote.OnServerEvent:Connect(function(player, action, tool)
    if action == "RequestHunger" then
        hungerRemote:FireClient(player, getPlayerData(player).Hunger)
    elseif action == "Eat" then
        eatFood(player, tool)
    end
end)

craftRemote.OnServerEvent:Connect(function(player, action, recipeName)
    if action == "GetData" then
        sendInventory(player)
        sendCraftData(player)
        return
    end

    if action ~= "Craft" then
        return
    end

    local data = getPlayerData(player)
    local now = os.clock()
    if now - data.LastCraft < 0.25 then
        return
    end
    data.LastCraft = now

    local recipe = recipeByName[recipeName]
    if not recipe then
        return
    end

    if not canAfford(data.Inventory, recipe.Cost) then
        craftRemote:FireClient(player, "Error", "You need more materials.")
        return
    end

    payCost(data.Inventory, recipe.Cost)
    local result = recipe.Result
    data.Inventory[result.Item] = (data.Inventory[result.Item] or 0) + result.Count

    if result.Item == "Campfire" then
        giveTool(player, "Campfire", true)
    elseif result.Item == "WoodenTools" then
        giveTool(player, "Wooden Tool", false)
    end

    sendInventory(player)
    sendCraftData(player)
    craftRemote:FireClient(player, "Crafted", recipe.Name)
end)

local function ensureTree(tree)
    if typeof(tree) ~= "Instance" or not tree:IsA("Model") or tree.Name ~= "Small Tree" then
        return
    end

    if not tree.PrimaryPart then
        local part = tree:FindFirstChildWhichIsA("BasePart", true)
        if part then
            tree.PrimaryPart = part
        end
    end

    if tree:GetAttribute("LanternwoodMaxHealth") == nil then
        tree:SetAttribute("LanternwoodMaxHealth", TREE_MAX_HEALTH)
    end
    if tree:GetAttribute("LanternwoodHealth") == nil then
        tree:SetAttribute("LanternwoodHealth", tree:GetAttribute("LanternwoodMaxHealth"))
    end
end

for _, descendant in ipairs(workspace:GetDescendants()) do
    ensureTree(descendant)
end
workspace.DescendantAdded:Connect(ensureTree)

local function playChopEffect(position)
    local effect = Instance.new("Part")
    effect.Name = "LanternwoodHitEffect"
    effect.Size = Vector3.new(0.25, 0.25, 0.25)
    effect.Color = Color3.fromRGB(238, 150, 62)
    effect.Material = Enum.Material.Neon
    effect.Transparency = 1
    effect.Anchored = true
    effect.CanCollide = false
    effect.CanTouch = false
    effect.CanQuery = false
    effect.CFrame = CFrame.new(position)
    effect.Parent = workspace

    local sound = Instance.new("Sound")
    sound.Name = "ChopSound"
    sound.SoundId = CHOP_SOUND_ID
    sound.Volume = 0.8
    sound.Parent = effect
    sound:Play()

    for index = 1, 6 do
        local spark = Instance.new("Part")
        spark.Name = "HitSpark"
        spark.Size = Vector3.new(0.16, 0.16, 0.16)
        spark.Color = index % 2 == 0 and Color3.fromRGB(238, 150, 62) or Color3.fromRGB(117, 82, 48)
        spark.Material = Enum.Material.Neon
        spark.Anchored = true
        spark.CanCollide = false
        spark.CanTouch = false
        spark.CanQuery = false
        spark.Parent = effect

        local direction = Vector3.new(
            math.random(-100, 100) / 100,
            math.random(20, 100) / 100,
            math.random(-100, 100) / 100
        ).Unit
        spark.CFrame = CFrame.new(position)
        local destination = spark.CFrame + CFrame.new(direction * 2)
        local tween = TweenService:Create(
            spark,
            TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { Transparency = 1, CFrame = destination }
        )
        tween:Play()
    end

    Debris:AddItem(effect, 2)
end

local function groundPosition(tree, offset)
    local origin = tree:GetPivot().Position + offset + Vector3.new(0, 10, 0)
    local parameters = RaycastParams.new()
    parameters.FilterType = Enum.RaycastFilterType.Exclude
    parameters.FilterDescendantsInstances = { tree }
    local hit = workspace:Raycast(origin, Vector3.new(0, -40, 0), parameters)
    if hit then
        return hit.Position + Vector3.new(0, 0.8, 0)
    end
    return tree:GetPivot().Position + offset
end

local function spawnWoodLogs(tree)
    for index = 1, 3 do
        local angle = math.rad(120 * index)
        local offset = Vector3.new(math.cos(angle) * 3, 0, math.sin(angle) * 3)
        local position = groundPosition(tree, offset)

        local log = Instance.new("Part")
        log.Name = "Wood Log"
        log.Shape = Enum.PartType.Cylinder
        log.Size = Vector3.new(1.2, 3, 1.2)
        log.Color = Color3.fromRGB(112, 76, 43)
        log.Material = Enum.Material.Wood
        log.Anchored = true
        log.CFrame = CFrame.new(position) * CFrame.Angles(0, angle, math.pi / 2)
        log.Parent = workspace

        local prompt = Instance.new("ProximityPrompt")
        prompt.Action = "Collect"
        prompt.ObjectText = "Wood Log"
        prompt.Keybind = Enum.KeyCode.E
        prompt.MaxActivationDistance = 7
        prompt.RequiresLineOfSight = false
        prompt.Parent = log

        prompt.Triggered:Connect(function(player)
            if log:GetAttribute("LanternwoodCollected") then
                return
            end
            if player.Parent ~= Players then
                return
            end

            log:SetAttribute("LanternwoodCollected", true)
            addInventory(player, "Wood", 1)
            craftRemote:FireClient(player, "Notice", "Collected 1 Wood")
            log:Destroy()
        end)
    end
end

local function fellTree(tree)
    spawnWoodLogs(tree)
    local origin = tree:GetPivot()
    local steps = 30

    for step = 1, steps do
        if not tree.Parent then
            return
        end
        local amount = step / steps
        tree:PivotTo(origin * CFrame.Angles(0, 0, math.rad(85 * amount)))
        task.wait(1 / 30)
    end

    tree:Destroy()
end

local function hasEquippedAxe(player)
    local character = player.Character
    if not character then
        return false
    end

    for _, tool in ipairs(character:GetChildren()) do
        if tool:IsA("Tool") and string.find(string.lower(tool.Name), "axe") then
            return true
        end
    end
    return false
end

treeRemote.OnServerEvent:Connect(function(player, tree, hitPosition)
    if typeof(tree) ~= "Instance" then
        return
    end
    if not tree:IsA("Model") or tree.Name ~= "Small Tree" or not tree:IsDescendantOf(workspace) then
        return
    end
    if not hasEquippedAxe(player) then
        return
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return
    end

    local treePosition = tree:GetPivot().Position
    if (root.Position - treePosition).Magnitude > MAX_CHOP_DISTANCE then
        return
    end

    local data = getPlayerData(player)
    local now = os.clock()
    if now - data.LastChop < CHOP_COOLDOWN then
        return
    end

    ensureTree(tree)
    if tree:GetAttribute("LanternwoodDepleted") then
        return
    end

    data.LastChop = now
    local health = math.max(0, (tree:GetAttribute("LanternwoodHealth") or TREE_MAX_HEALTH) - TREE_DAMAGE)
    tree:SetAttribute("LanternwoodHealth", health)

    local effectPosition = treePosition
    if typeof(hitPosition) == "Vector3" and (hitPosition - treePosition).Magnitude <= 20 then
        effectPosition = hitPosition
    end
    playChopEffect(effectPosition)

    if health <= 0 then
        tree:SetAttribute("LanternwoodDepleted", true)
        treeRemote:FireClient(player, "TreeFelled", "Small Tree felled. Collect the wood logs.")
        task.spawn(fellTree, tree)
    else
        local percent = math.ceil(health / TREE_MAX_HEALTH * 100)
        treeRemote:FireClient(player, "ChopFeedback", string.format("Small Tree: %d%%", percent))
    end
end)

print("[Lanternwood] Server systems started")
]=]

local CLIENT_SOURCE = [=[
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
if playerGui:FindFirstChild("LanternwoodUI") then
    return
end

local replicatedRoot = ReplicatedStorage:WaitForChild("LanternwoodSurvival")
local remotes = replicatedRoot:WaitForChild("Remotes")
local hungerRemote = remotes:WaitForChild("HungerRemote")
local treeRemote = remotes:WaitForChild("TreeRemote")
local craftRemote = remotes:WaitForChild("CraftRemote")
local inventoryRemote = remotes:WaitForChild("InventoryRemote")

local BACKGROUND = Color3.fromRGB(18, 26, 20)
local PANEL = Color3.fromRGB(28, 38, 29)
local BORDER = Color3.fromRGB(74, 86, 60)
local ORANGE = Color3.fromRGB(238, 150, 62)
local TEXT = Color3.fromRGB(232, 225, 205)
local MUTED = Color3.fromRGB(164, 171, 151)
local GREEN = Color3.fromRGB(133, 157, 96)
local RED = Color3.fromRGB(190, 90, 65)

local function create(className, properties, parent)
    local object = Instance.new(className)
    for key, value in pairs(properties) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function textProperties(text, size, color)
    return {
        Text = text,
        Font = Enum.Font.Gotham,
        TextSize = size,
        TextColor3 = color,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }
end

local screenGui = create("ScreenGui", {
    Name = "LanternwoodUI",
    ResetOnSpawn = false,
}, playerGui)

local hud = create("Frame", {
    Position = UDim2.fromOffset(20, 20),
    Size = UDim2.fromOffset(280, 92),
    BackgroundColor3 = PANEL,
    BorderSizePixel = 0,
}, screenGui)
create("UICorner", { CornerRadius = UDim.new(0, 8) }, hud)
create("UIStroke", { Color = BORDER, Thickness = 1 }, hud)

local properties = textProperties("LANTERNWOOD", 18, ORANGE)
properties.Font = Enum.Font.Series
create("TextLabel", {
    Position = UDim2.fromOffset(12, 6),
    Size = UDim2.fromOffset(250, 22),
    Text = properties.Text,
    Font = properties.Font,
    TextSize = properties.TextSize,
    TextColor3 = properties.TextColor3,
    BackgroundTransparency = 1,
    TextXAlignment = properties.TextXAlignment,
    TextYAlignment = properties.TextYAlignment,
}, hud)

properties = textProperties("HUNGER", 13, MUTED)
create("TextLabel", {
    Position = UDim2.fromOffset(12, 32),
    Size = UDim2.fromOffset(120, 20),
    Text = properties.Text,
    Font = properties.Font,
    TextSize = properties.TextSize,
    TextColor3 = properties.TextColor3,
    BackgroundTransparency = 1,
    TextXAlignment = properties.TextXAlignment,
    TextYAlignment = properties.TextYAlignment,
}, hud)

local hungerValueLabel = create("TextLabel", {
    Position = UDim2.fromOffset(148, 32),
    Size = UDim2.fromOffset(120, 20),
    Text = "100",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = TEXT,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Right,
    TextYAlignment = Enum.TextYAlignment.Center,
}, hud)

local hungerBar = create("Frame", {
    Position = UDim2.fromOffset(12, 62),
    Size = UDim2.fromOffset(256, 14),
    BackgroundColor3 = BACKGROUND,
    BorderSizePixel = 0,
}, hud)
create("UICorner", { CornerRadius = UDim.new(0, 4) }, hungerBar)

local hungerFill = create("Frame", {
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundColor3 = ORANGE,
    BorderSizePixel = 0,
}, hungerBar)
create("UICorner", { CornerRadius = UDim.new(0, 4) }, hungerFill)

local inventoryLabel = create("TextLabel", {
    Position = UDim2.fromOffset(20, 120),
    Size = UDim2.fromOffset(360, 24),
    Text = "WOOD 0    PLANKS 0    CAMPFIRE 0    TOOLS 0",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = MUTED,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
}, screenGui)

local craftHint = create("TextLabel", {
    Position = UDim2.new(0, 20, 1, -36),
    Size = UDim2.fromOffset(280, 24),
    Text = "C  CRAFTING",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = ORANGE,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
}, screenGui)

local feedback = create("TextLabel", {
    Position = UDim2.new(0.5, -220, 1, -112),
    Size = UDim2.fromOffset(440, 38),
    Text = "",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = TEXT,
    BackgroundColor3 = PANEL,
    BorderSizePixel = 0,
    Visible = false,
}, screenGui)
create("UICorner", { CornerRadius = UDim.new(0, 6) }, feedback)
create("UIStroke", { Color = BORDER, Thickness = 1 }, feedback)

local feedbackVersion = 0
local feedbackTween
local function showFeedback(message, duration)
    feedbackVersion = feedbackVersion + 1
    local version = feedbackVersion
    if feedbackTween then
        feedbackTween:Cancel()
    end
    feedback.Text = message
    feedback.Visible = true
    feedback.BackgroundTransparency = 0
    feedback.TextTransparency = 0

    task.delay(duration or 2, function()
        if version ~= feedbackVersion then
            return
        end
        feedbackTween = TweenService:Create(feedback, TweenInfo.new(0.25), {
            BackgroundTransparency = 1,
            TextTransparency = 1,
        })
        feedbackTween:Play()
        task.delay(0.25, function()
            if version == feedbackVersion then
                feedback.Visible = false
            end
        end)
    end)
end

local hungerTween
local function setHunger(value)
    value = math.clamp(tonumber(value) or 0, 0, 100)
    hungerValueLabel.Text = tostring(math.ceil(value))
    hungerFill.BackgroundColor3 = value <= 25 and RED or ORANGE

    if hungerTween then
        hungerTween:Cancel()
    end
    hungerTween = TweenService:Create(
        hungerFill,
        TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Size = UDim2.new(value / 100, 0, 1, 0) }
    )
    hungerTween:Play()
end

local craftFrame = create("Frame", {
    Position = UDim2.new(0.5, -260, 0.5, -210),
    Size = UDim2.fromOffset(520, 420),
    BackgroundColor3 = PANEL,
    BorderSizePixel = 0,
    Visible = false,
}, screenGui)
create("UICorner", { CornerRadius = UDim.new(0, 10) }, craftFrame)
create("UIStroke", { Color = ORANGE, Thickness = 1 }, craftFrame)

local craftTitle = create("TextLabel", {
    Position = UDim2.fromOffset(18, 12),
    Size = UDim2.fromOffset(300, 30),
    Text = "CRAFTING",
    Font = Enum.Font.Series,
    TextSize = 24,
    TextColor3 = ORANGE,
    BackgroundTransparency = 1,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
}, craftFrame)

local closeButton = create("TextButton", {
    Position = UDim2.new(1, -48, 0, 12),
    Size = UDim2.fromOffset(32, 32),
    Text = "X",
    Font = Enum.Font.GothamBold,
    TextSize = 16,
    TextColor3 = TEXT,
    BackgroundColor3 = BACKGROUND,
    BorderSizePixel = 0,
}, craftFrame)
create("UICorner", { CornerRadius = UDim.new(0, 5) }, closeButton)

local craftRows = create("Frame", {
    Position = UDim2.fromOffset(16, 58),
    Size = UDim2.fromOffset(488, 344),
    BackgroundTransparency = 1,
}, craftFrame)
create("UIListLayout", {
    VerticalAlignment = Enum.VerticalAlignment.Top,
    SortOrder = Enum.SortOrder.LayoutOrder,
    Padding = UDim.new(0, 10),
}, craftRows)

local latestCraftData
local latestInventory = {
    Wood = 0,
    Planks = 0,
    Campfire = 0,
    WoodenTools = 0,
}

local function updateInventoryLabel()
    inventoryLabel.Text = string.format(
        "WOOD %d    PLANKS %d    CAMPFIRE %d    TOOLS %d",
        latestInventory.Wood or 0,
        latestInventory.Planks or 0,
        latestInventory.Campfire or 0,
        latestInventory.WoodenTools or 0
    )
end

local function rebuildRecipes(data)
    latestCraftData = data
    if not data or type(data.Recipes) ~= "table" then
        return
    end

    for _, child in ipairs(craftRows:GetChildren()) do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end

    local inventory = data.Inventory or latestInventory
    for index, recipe in ipairs(data.Recipes) do
        local affordable = true
        local costParts = {}
        local items = {}
        for item in pairs(recipe.Cost) do
            table.insert(items, item)
        end
        table.sort(items)

        for _, item in ipairs(items) do
            local needed = recipe.Cost[item]
            local have = inventory[item] or 0
            if have < needed then
                affordable = false
            end
            table.insert(costParts, string.format("%s %d/%d", item, have, needed))
        end

        local row = create("Frame", {
            LayoutOrder = index,
            Size = UDim2.new(1, -4, 0, 88),
            BackgroundColor3 = BACKGROUND,
            BorderSizePixel = 0,
        }, craftRows)
        create("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
        create("UIStroke", { Color = BORDER, Thickness = 1 }, row)

        create("TextLabel", {
            Position = UDim2.fromOffset(12, 8),
            Size = UDim2.fromOffset(320, 22),
            Text = recipe.Name,
            Font = Enum.Font.GothamBold,
            TextSize = 16,
            TextColor3 = TEXT,
            BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, row)

        create("TextLabel", {
            Position = UDim2.fromOffset(12, 32),
            Size = UDim2.fromOffset(320, 18),
            Text = recipe.Description,
            Font = Enum.Font.Gotham,
            TextSize = 12,
            TextColor3 = MUTED,
            BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, row)

        create("TextLabel", {
            Position = UDim2.fromOffset(12, 56),
            Size = UDim2.fromOffset(330, 20),
            Text = table.concat(costParts, "    "),
            Font = Enum.Font.GothamBold,
            TextSize = 13,
            TextColor3 = affordable and GREEN or RED,
            BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, row)

        local craftButton = create("TextButton", {
            Position = UDim2.new(1, -132, 0.5, -18),
            Size = UDim2.fromOffset(120, 36),
            Text = "CRAFT",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextColor3 = affordable and BACKGROUND or MUTED,
            BackgroundColor3 = affordable and ORANGE or Color3.fromRGB(60, 65, 55),
            BorderSizePixel = 0,
            Active = affordable,
            AutoButtonColor = affordable,
        }, row)
        create("UICorner", { CornerRadius = UDim.new(0, 5) }, craftButton)
        craftButton.MouseButton1Click:Connect(function()
            craftRemote:FireServer("Craft", recipe.Name)
        end)
    end
end

local function toggleCraft(forceVisible)
    local visible = forceVisible
    if visible == nil then
        visible = not craftFrame.Visible
    end
    craftFrame.Visible = visible
    if visible then
        craftRemote:FireServer("GetData")
        if latestCraftData then
            rebuildRecipes(latestCraftData)
        end
    end
end

closeButton.MouseButton1Click:Connect(function()
    toggleCraft(false)
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then
        return
    end
    if input.KeyCode == Enum.KeyCode.C then
        toggleCraft()
    elseif input.KeyCode == Enum.KeyCode.Escape and craftFrame.Visible then
        toggleCraft(false)
    end
end)

hungerRemote.OnClientEvent:Connect(setHunger)
inventoryRemote.OnClientEvent:Connect(function(inventory)
    if type(inventory) ~= "table" then
        return
    end
    latestInventory = inventory
    updateInventoryLabel()
    if latestCraftData then
        latestCraftData.Inventory = inventory
        if craftFrame.Visible then
            rebuildRecipes(latestCraftData)
        end
    end
end)

craftRemote.OnClientEvent:Connect(function(action, payload)
    if action == "Data" and type(payload) == "table" then
        latestInventory = payload.Inventory or latestInventory
        updateInventoryLabel()
        if craftFrame.Visible then
            rebuildRecipes(payload)
        else
            latestCraftData = payload
        end
    elseif action == "Crafted" then
        showFeedback("Crafted " .. tostring(payload))
    elseif action == "Error" or action == "Notice" or action == "TreeFelled" then
        showFeedback(tostring(payload))
    end
end)

treeRemote.OnClientEvent:Connect(function(action, message)
    if action == "ChopFeedback" or action == "TreeFelled" then
        showFeedback(tostring(message))
    end
end)

local connectedTools = {}

local function findTree(instance)
    local current = instance
    while current and current ~= workspace do
        if current:IsA("Model") and current.Name == "Small Tree" then
            return current
        end
        current = current.Parent
    end
    return nil
end

local function tryChop()
    local character = player.Character
    local camera = workspace.CurrentCamera
    local mouse = player:GetMouse()
    if not character or not camera or not mouse.Hit then
        return
    end

    local origin = camera.CFrame.Position
    local target = mouse.Hit.Position
    local difference = target - origin
    if difference.Magnitude < 0.01 then
        return
    end

    local parameters = RaycastParams.new()
    parameters.FilterType = Enum.RaycastFilterType.Exclude
    parameters.FilterDescendantsInstances = { character }
    local result = workspace:Raycast(origin, difference.Unit * 150, parameters)
    local hitInstance = result and result.Instance or mouse.Hit.Instance
    local hitPosition = result and result.Position or mouse.Hit.Position
    local tree = findTree(hitInstance)

    if tree then
        treeRemote:FireServer(tree, hitPosition)
    end
end

local function connectTool(tool)
    if not tool:IsA("Tool") then
        return
    end
    if connectedTools[tool] then
        return
    end
    connectedTools[tool] = true

    local isAxe = string.find(string.lower(tool.Name), "axe") ~= nil
    tool.Activated:Connect(function()
        if isAxe then
            tryChop()
        else
            hungerRemote:FireServer("Eat", tool)
        end
    end)
end

local function scanTools(parent)
    if not parent then
        return
    end
    for _, child in ipairs(parent:GetChildren()) do
        if child:IsA("Tool") then
            connectTool(child)
        end
    end
end

local backpack = player:FindFirstChildOfClass("Backpack")
scanTools(backpack)
scanTools(player.Character)

if backpack then
    backpack.ChildAdded:Connect(function(child)
        if child:IsA("Tool") then
            connectTool(child)
        end
    end)
end

player.CharacterAdded:Connect(function(character)
    scanTools(character)
    character.ChildAdded:Connect(function(child)
        if child:IsA("Tool") then
            connectTool(child)
        end
    end)
end)

updateInventoryLabel()
task.delay(0.5, function()
    hungerRemote:FireServer("RequestHunger")
    craftRemote:FireServer("GetData")
end)

print("[Lanternwood] Client UI started")
]=]

local function log(message)
    print(PREFIX .. " " .. message)
end

local function warnUser(message)
    warn(PREFIX .. " " .. message)
end

local function ensureFolder(parent, name)
    local folder = parent:FindFirstChild(name)
    if folder then
        assert(folder:IsA("Folder"), name .. " already exists and is not a Folder")
        return folder
    end

    folder = Instance.new("Folder")
    folder.Name = name
    folder.Parent = parent
    log("Created " .. folder:GetFullName())
    return folder
end

local function ensureRemote(parent, name)
    local remote = parent:FindFirstChild(name)
    if remote then
        assert(remote:IsA("RemoteEvent"), name .. " already exists and is not a RemoteEvent")
        return remote
    end

    remote = Instance.new("RemoteEvent")
    remote.Name = name
    remote.Parent = parent
    log("Created " .. remote:GetFullName())
    return remote
end

local function ensureScript(parent, name, className, source)
    local existing = parent:FindFirstChild(name)
    if existing then
        assert(existing:IsA(className), name .. " already exists and is not a " .. className)
        local ok, err = pcall(function()
            if existing.Source ~= source then
                existing.Source = source
            end
        end)
        if not ok then
            warnUser("Could not update " .. name .. ": " .. tostring(err))
            warnUser("Run this installer from the Command Bar so script sources can be written.")
        else
            log("Verified " .. existing:GetFullName())
        end
        return existing
    end

    local newScript = Instance.new(className)
    newScript.Name = name
    local ok, err = pcall(function()
        newScript.Source = source
    end)
    if not ok then
        newScript:Destroy()
        error("Could not write script source. Paste and run this installer from Studio's Command Bar: " .. tostring(err))
    end
    newScript.Parent = parent
    log("Created " .. newScript:GetFullName())
    return newScript
end

local function findAxe(parent)
    if not parent then
        return nil
    end
    for _, descendant in ipairs(parent:GetDescendants()) do
        if descendant:IsA("Tool") and string.find(string.lower(descendant.Name), "axe") then
            return descendant
        end
    end
    return nil
end

local starterPack = game:FindFirstChild("StarterPack")
local axe = findAxe(starterPack)
if axe then
    log("Found existing axe: " .. axe:GetFullName())
else
    warnUser("No tool with 'axe' in its name was found in StarterPack. Chopping requires an equipped tool with that name.")
end

if workspace:FindFirstChild("Small Tree", true) then
    log("Found existing Small Tree models.")
else
    warnUser("No Small Tree models were found yet. Trees named exactly 'Small Tree' are initialized automatically when added.")
end

local replicatedRoot = ensureFolder(ReplicatedStorage, ROOT_NAME)
local remotes = ensureFolder(replicatedRoot, "Remotes")
ensureRemote(remotes, "HungerRemote")
ensureRemote(remotes, "TreeRemote")
ensureRemote(remotes, "CraftRemote")
ensureRemote(remotes, "InventoryRemote")

local serverRoot = ensureFolder(ServerScriptService, ROOT_NAME)
local serverFolder = ensureFolder(serverRoot, "Server")
local clientRoot = ensureFolder(StarterPlayer.StarterPlayerScripts, ROOT_NAME)

ensureScript(serverFolder, "LanternwoodServer", "Script", SERVER_SOURCE)
ensureScript(clientRoot, "LanternwoodClient", "LocalScript", CLIENT_SOURCE)

log("Installation complete or already up to date.")
log("Playtest: watch hunger, press C to craft, activate an Axe near a Small Tree, and collect Wood Log prompts with E.")
log("Food: activate Berry, Bread, or Cooked Meat tools. Other foods can use a numeric LanternwoodFood attribute.")
log("Chop sound: rbxassetid://1911987235")
