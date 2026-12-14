
--//============================================================
--// OXIREUN - FOOD HEROES
--// AUTO COLLECT + ITEM EXCHANGE + CONTINUOUS NOCLIP
--//============================================================

--==============================================================
-- SERVICES
--==============================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local Props = workspace:WaitForChild("Props")

if not LocalPlayer or not Props then
    return
end

--==============================================================
-- SETTINGS
--==============================================================

local FLIGHT_SPEED = 65

local HEARTBEAT_STEP = 0.08
local COLLECT_SCAN_INTERVAL = 0.65
local EXCHANGE_SCAN_INTERVAL = 0.5

local BACKPACK_DEFAULT_CAPACITY = 5
local EXCHANGE_BATCH_SIZE = 5

local EXCHANGE_PICKUP_TIMEOUT = 6
local EXCHANGE_SALE_TIMEOUT = 8
local EXCHANGE_PROMPT_TIMEOUT = 15
local EXCHANGE_MAX_SALE_ATTEMPTS = 3
local EXCHANGE_RETRY_DELAY = 1.25
local EXCHANGE_APPROACH_RETRY = 0.4

local DEPOSIT_RETRY_INTERVAL = 3
local DEPOSIT_CONFIRM_TIMEOUT = 4

local CASHOUT_HEIGHT = 2.5
local COLLECT_CONFIRM_TIMEOUT = 5

local CAMERA_BIND = "OxireunExchangeHeadCamera"

--==============================================================
-- PACKET CONFIG
--==============================================================

local ShelfCarryRequest
local ShelfClickDistance = 15
local PacketLoaded = false

local PacketSuccess, PacketResult = pcall(function()
    local Modules = ReplicatedStorage:WaitForChild("Modules", 10)
    if not Modules then
        return false
    end

    local PacketScript = Modules:WaitForChild("Packet", 10)
    if not PacketScript then
        return false
    end

    local PacketModule = require(PacketScript)

    ShelfCarryRequest = PacketModule(
        "ShelfCarryRequest",
        PacketModule.Any
    )

    local DepositConfigModule =
        Modules:FindFirstChild("DepositConfig")

    if DepositConfigModule then
        local DepositConfig = require(DepositConfigModule)
        ShelfClickDistance =
            tonumber(DepositConfig.ShelfClickDistance) or 15
    end

    return ShelfCarryRequest ~= nil
end)

PacketLoaded = PacketSuccess and PacketResult == true

--==============================================================
-- UI
--==============================================================

local LibraryURL =
    "https://raw.githubusercontent.com/oxireun/UiLibrary/refs/heads/main/2049.lua"

local Loaded, Library = pcall(function()
    return loadstring(game:HttpGet(LibraryURL))()
end)

if not Loaded or not Library then
    return
end

local Window = Library:NewWindow("Food Heroes")

Window:SetFooter(
    "Discord: discord.gg/qgV6v9WcE9",
    128337196312757,
    1
)

local Main = Window:NewSection("Main")
local Credits = Window:NewSection("Credits")

local function CopyToClipboard(Text)
    local Clipboard = setclipboard or toclipboard

    if type(Clipboard) == "function" then
        pcall(function()
            Clipboard(Text)
        end)
    end
end

Credits:CreateButton("Copy YouTube", function()
    CopyToClipboard("https://youtube.com/@oxireunn")
end)

Credits:CreateButton("Copy Discord", function()
    CopyToClipboard("https://discord.gg/qgV6v9WcE9")
end)

Credits:CreateButton("Copy UI Library", function()
    CopyToClipboard(LibraryURL)
end)

--==============================================================
-- MAIN STATES
--==============================================================

local AutoCollect = false
local ExchangeItem = false

local Categories = {
    Protein = true,
    Carbs = true,
    FruitVeg = true
}

local CurrentCharacter
local CurrentRoot

local CurrentTarget
local BodyVelocity
local BodyGyro

local RunnerConnection
local RunnerAccumulator = 0

local CollectScanTimer = COLLECT_SCAN_INTERVAL
local CollectTargetStarted
local CollectInitialCount

local IgnoredTargets = {}

local DepositBusy = false
local LastDepositAttempt = 0

--==============================================================
-- NOCLIP STATES
--==============================================================

local CollisionStates = {}

local NoclipCharacter
local NoclipAddedConnection
local NoclipSteppedConnection

--==============================================================
-- EXCHANGE STATES
--==============================================================

local ExchangeStage = "Idle"
local ExchangeNextScan = 0

local ExchangeTargetVisual
local ExchangeTargetHitBox
local ExchangeTargetValidationPart
local ExchangeTargetShelf
local ExchangeTargetKey
local ExchangeTargetCategory

local ExchangeApproachPosition

local ExchangeBeforeAmount = 0
local ExchangeBeforeHeld = 0
local ExchangeBeforeSale = 0

local ExchangeStageStarted = 0
local ExchangePromptWaitStarted
local ExchangeNextPromptAttempt = 0

local ExchangePromptBusy = false
local ExchangeSaleAttempts = 0

local ExchangeIgnored = {}

local ExchangeHeldCategories = {}

local ExchangeReservedByCategory = {
    Protein = 0,
    Carbs = 0,
    FruitVeg = 0
}

--==============================================================
-- CAMERA STATES
--==============================================================

local ExchangeCameraState
local ExchangeCameraTarget
local ExchangeCameraBound = false

--==============================================================
-- AREA CACHE
--==============================================================

local CachedArea
local AreaCacheTime = 0

local AREA_CACHE_INTERVAL = 1.5

--==============================================================
-- MODEL INDEX
--==============================================================

local ModelIndex = {}

for _, Object in ipairs(Props:GetDescendants()) do
    if Object:IsA("Model") then
        ModelIndex[Object] = true
    end
end

Props.DescendantAdded:Connect(function(Object)
    if Object:IsA("Model") then
        ModelIndex[Object] = true
    end
end)

Props.DescendantRemoving:Connect(function(Object)
    if Object:IsA("Model") then
        ModelIndex[Object] = nil
    end
end)

--==============================================================
-- GENERAL HELPERS
--==============================================================

local function ParseNumber(Text)
    if type(Text) ~= "string" then
        return nil
    end

    Text = Text:gsub("%s+", "")
    Text = Text:gsub("[^%d%.,%-]", "")

    if Text == "" then
        return nil
    end

    local LastComma = Text:match(".*(),")
    local LastDot = Text:match(".*()%.")

    if LastComma and LastDot then
        if LastComma > LastDot then
            Text = Text:gsub("%.", "")
            Text = Text:gsub(",", ".")
        else
            Text = Text:gsub(",", "")
        end

    elseif LastComma then
        local DecimalPart = Text:match(",(%d+)$")

        if DecimalPart and #DecimalPart ~= 3 then
            Text = Text:gsub(",", ".")
        else
            Text = Text:gsub(",", "")
        end
    end

    return tonumber(Text)
end

local function GetTextLabel(Container, Name)
    if not Container then
        return nil
    end

    if Container:IsA("TextLabel") then
        return Container
    end

    local Object = Container:FindFirstChild(Name, true)

    if not Object then
        return nil
    end

    if Object:IsA("TextLabel") then
        return Object
    end

    for _, Child in ipairs(Object:GetDescendants()) do
        if Child:IsA("TextLabel") then
            return Child
        end
    end

    return nil
end

local function GetMyArea()
    local PlayerAreas = workspace:FindFirstChild("PlayerAreas")

    if not PlayerAreas then
        CachedArea = nil
        return nil
    end

    local Now = os.clock()

    if CachedArea
        and CachedArea.Parent
        and CachedArea:IsDescendantOf(PlayerAreas)
        and tonumber(CachedArea:GetAttribute("Owner")) == LocalPlayer.UserId
        and Now - AreaCacheTime < AREA_CACHE_INTERVAL
    then
        return CachedArea
    end

    AreaCacheTime = Now
    CachedArea = nil

    for _, Area in ipairs(PlayerAreas:GetChildren()) do
        if tonumber(Area:GetAttribute("Owner")) == LocalPlayer.UserId then
            CachedArea = Area
            return Area
        end
    end

    return nil
end

local function GetCharacter()
    return LocalPlayer.Character
end

local function GetRoot(Character)
    if not Character then
        return nil
    end

    return Character:FindFirstChild("HumanoidRootPart")
end

local function GetInstancePosition(Object)
    if not Object then
        return nil
    end

    if Object:IsA("BasePart") then
        return Object.Position
    end

    if Object:IsA("Model") then
        local Success, Pivot = pcall(function()
            return Object:GetPivot()
        end)

        if Success then
            return Pivot.Position
        end
    end

    local Part = Object:FindFirstChildWhichIsA("BasePart", true)

    return Part and Part.Position or nil
end

--==============================================================
-- BACKPACK
--==============================================================

local function GetBackpackFill()
    local Character = GetCharacter()

    if not Character then
        return nil
    end

    local EquippedBackpack =
        Character:FindFirstChild("EquippedBackpack")

    if not EquippedBackpack then
        return nil
    end

    return EquippedBackpack:FindFirstChild("BackpackFill")
end

local function GetBackpackCount()
    local Fill = GetBackpackFill()

    if not Fill then
        return 0, BACKPACK_DEFAULT_CAPACITY
    end

    local Count = 0

    for _, Slot in ipairs(Fill:GetChildren()) do
        if Slot:IsA("Model")
            and Slot:GetAttribute("BackpackItemKey") ~= nil
        then
            Count += 1
        end
    end

    local Capacity =
        tonumber(Fill:GetAttribute("Capacity"))
        or BACKPACK_DEFAULT_CAPACITY

    return Count, Capacity
end

local function GetHeldShelfCount()
    local Value = LocalPlayer:GetAttribute("HeldShelfCount")

    if typeof(Value) == "number" then
        return math.max(0, math.floor(Value))
    end

    return 0
end

--==============================================================
-- CATEGORY
--==============================================================

local function NormalizeCategory(Value)
    if type(Value) ~= "string" then
        return nil
    end

    local Compact = Value:upper():gsub("[%s_%-]", "")

    if Compact == "PROTEIN"
        or Compact == "PROTEINS"
        or Compact == "MEAT"
    then
        return "Protein"
    end

    if Compact == "CARBS"
        or Compact == "CARB"
        or Compact == "CARBOHYDRATES"
    then
        return "Carbs"
    end

    if Compact == "FRUITVEG"
        or Compact == "FRUIT"
        or Compact == "VEGETABLE"
        or Compact == "VEGETABLES"
    then
        return "FruitVeg"
    end

    return nil
end

local function GetCategoryFromName(Name)
    if type(Name) ~= "string" then
        return nil
    end

    local Upper = Name:upper()

    if Upper:match("^FV_%d+") or Upper:match("_FV_%d+") then
        return "FruitVeg"
    end

    if Upper:match("^P_%d+") or Upper:match("_P_%d+") then
        return "Protein"
    end

    if Upper:match("^L_%d+") or Upper:match("_L_%d+") then
        return "Carbs"
    end

    return NormalizeCategory(Upper)
end

local function GetCategory(Object)
    local Current = Object

    while Current and Current ~= Props do
        local Category =
            NormalizeCategory(Current:GetAttribute("MapName"))
            or NormalizeCategory(Current:GetAttribute("Category"))
            or GetCategoryFromName(Current.Name)

        if Category then
            return Category
        end

        Current = Current.Parent
    end

    return nil
end

--==============================================================
-- COLLECT ITEM HELPERS
--==============================================================

local function GetModelPrice(Model)
    local RetailPrice = Model:FindFirstChild("RetailPrice", true)

    if not RetailPrice then
        return nil
    end

    local Label = GetTextLabel(RetailPrice, "TextLabel")

    return Label and ParseNumber(Label.Text) or nil
end

local function GetModelPosition(Model)
    local Body = Model:FindFirstChild("Body", true)

    if Body and Body:IsA("BasePart") then
        return Body.Position
    end

    if Model.PrimaryPart then
        return Model.PrimaryPart.Position
    end

    local Part = Model:FindFirstChildWhichIsA("BasePart", true)

    if Part then
        return Part.Position
    end

    local Success, Pivot = pcall(function()
        return Model:GetPivot()
    end)

    return Success and Pivot.Position or nil
end

local function GetHighestPriceModel()
    local BestModel
    local BestPrice = -math.huge

    local Now = os.clock()

    for Model in pairs(ModelIndex) do
        if not Model.Parent or not Model:IsDescendantOf(Props) then
            ModelIndex[Model] = nil
        else
            local Category = GetCategory(Model)

            if Category and Categories[Category] then
                local IgnoreUntil = IgnoredTargets[Model]

                if not IgnoreUntil or Now >= IgnoreUntil then
                    local Price = GetModelPrice(Model)

                    if Price and Price > BestPrice then
                        BestModel = Model
                        BestPrice = Price
                    end
                end
            end
        end
    end

    return BestModel, BestPrice
end

--==============================================================
-- CASHOUT HELPERS
--==============================================================

local function GetCashoutObjects()
    local Area = GetMyArea()

    if not Area then
        return nil, nil, nil
    end

    local Cashout = Area:FindFirstChild("Cashout")

    if not Cashout then
        return nil, nil, nil
    end

    local Zone = Cashout:FindFirstChild("CashoutZone")

    if not Zone then
        return nil, nil, nil
    end

    local Billboard = Zone:FindFirstChild("BillboardGui")
    local Prompt = Zone:FindFirstChild("StockPrompt", true)

    if Prompt and not Prompt:IsA("ProximityPrompt") then
        Prompt = nil
    end

    return Zone, Billboard, Prompt
end

local function ReadCashoutCapacity(Category)
    local Zone, Billboard = GetCashoutObjects()

    if not Zone or not Billboard then
        return nil, nil
    end

    local LabelName

    if Category == "Protein" then
        LabelName = "ProteinLabel"
    elseif Category == "FruitVeg" then
        LabelName = "FruitVegLabel"
    elseif Category == "Carbs" then
        LabelName = "CarbsLabel"
    else
        return nil, nil
    end

    local Label = Billboard:FindFirstChild(LabelName)

    if not Label or not Label:IsA("TextLabel") then
        return nil, nil
    end

    local Used, Maximum =
        Label.Text:match("(%d+)%s*/%s*(%d+)")

    return tonumber(Used), tonumber(Maximum)
end

local function HasCategoryCapacity(Category)
    local Used, Maximum = ReadCashoutCapacity(Category)

    if Used == nil or Maximum == nil then
        return false
    end

    local Reserved =
        ExchangeReservedByCategory[Category] or 0

    return Used + Reserved < Maximum
end

--==============================================================
-- SHELF HELPERS
--==============================================================

local function GetShelfPrice(ShelfItem)
    local RetailPrice = ShelfItem:FindFirstChild("RetailPrice")

    if not RetailPrice then
        return nil
    end

    local Label = GetTextLabel(RetailPrice, "TextLabel")

    return Label and ParseNumber(Label.Text) or nil
end

local function GetShelfAmount(Visual, ShelfItem)
    local AttributeAmount =
        tonumber(Visual:GetAttribute("ShelfAmount"))

    if AttributeAmount ~= nil then
        return math.max(0, AttributeAmount)
    end

    local Label = GetTextLabel(ShelfItem, "Amount")

    if Label then
        return math.max(0, ParseNumber(Label.Text) or 0)
    end

    return 0
end

--==============================================================
-- EXCHANGE TARGET SELECTION
--==============================================================

local function GetNextExchangeItem()
    local Area = GetMyArea()

    if not Area then
        return nil
    end

    local Shelves = Area:FindFirstChild("Shelves")

    if not Shelves then
        return nil
    end

    local BestCandidate
    local BestPrice = -math.huge

    local CategoryOrder = {
        "Protein",
        "Carbs",
        "FruitVeg"
    }

    local Now = os.clock()

    for _, CategoryName in ipairs(CategoryOrder) do
        local Category = Shelves:FindFirstChild(CategoryName)

        if Category and HasCategoryCapacity(CategoryName) then
            for _, ShelfItem in ipairs(Category:GetChildren()) do
                local Visual = ShelfItem:FindFirstChild("ItemVisual")

                if Visual
                    and Visual:GetAttribute("ShelfItemVisual") == true
                then
                    local Amount =
                        GetShelfAmount(Visual, ShelfItem)

                    local ItemKey =
                        Visual:GetAttribute("ShelfItemKey")

                    local HitBox =
                        Visual:FindFirstChild("HitBox", true)

                    local ValidationPart

                    if Visual:IsA("Model") then
                        ValidationPart =
                            Visual.PrimaryPart
                            or Visual:FindFirstChildWhichIsA(
                                "BasePart",
                                true
                            )
                    else
                        ValidationPart =
                            Visual:FindFirstChildWhichIsA(
                                "BasePart",
                                true
                            )
                    end

                    local Price = GetShelfPrice(ShelfItem)

                    local IgnoreUntil = ExchangeIgnored[Visual]
                    local Ignored =
                        IgnoreUntil and Now < IgnoreUntil

                    if Amount > 0
                        and type(ItemKey) == "string"
                        and ItemKey ~= ""
                        and HitBox
                        and HitBox:IsA("BasePart")
                        and HitBox.CanQuery
                        and ValidationPart
                        and ValidationPart:IsA("BasePart")
                        and Price
                        and Price > 0
                        and not Ignored
                    then
                        if Price > BestPrice
                            or (
                                Price == BestPrice
                                and BestCandidate
                                and Amount > BestCandidate.Amount
                            )
                        then
                            BestPrice = Price

                            BestCandidate = {
                                Visual = Visual,
                                ShelfItem = ShelfItem,
                                HitBox = HitBox,
                                ValidationPart = ValidationPart,
                                ItemKey = ItemKey,
                                Category = CategoryName,
                                Amount = Amount,
                                Price = Price
                            }
                        end
                    end
                end
            end
        end
    end

    return BestCandidate
end

--==============================================================
-- RAYCAST HELPERS
--==============================================================

local function FindShelfVisualFromHit(Object)
    local Current = Object

    while Current and Current ~= workspace do
        if Current:GetAttribute("ShelfItemVisual") == true then
            return Current
        end

        Current = Current.Parent
    end

    return nil
end

local function RaySeesTarget(
    Origin,
    TargetVisual,
    HitBox,
    Character,
    Params
)
    if not Origin or not HitBox or not HitBox.Parent then
        return false
    end

    local Direction = HitBox.Position - Origin

    if Direction.Magnitude < 0.1 then
        return false
    end

    Params.FilterDescendantsInstances = { Character }

    local Result = workspace:Raycast(
        Origin,
        Direction + Direction.Unit * 0.15,
        Params
    )

    if not Result then
        return false
    end

    return FindShelfVisualFromHit(Result.Instance) == TargetVisual
end

--==============================================================
-- SHELF APPROACH POSITION
--==============================================================

local function GetShelfApproachPosition(
    RootPart,
    TargetVisual,
    HitBox,
    ValidationPart
)
    local Character = LocalPlayer.Character
    local Head = Character and Character:FindFirstChild("Head")

    if not Character or not Head then
        return nil
    end

    local HeadHeight =
        Head.Position.Y - RootPart.Position.Y

    local Radii = {
        4.5,
        6,
        7.5,
        9
    }

    local Params = RaycastParams.new()
    Params.FilterType = Enum.RaycastFilterType.Exclude
    Params.IgnoreWater = true
    Params.FilterDescendantsInstances = { Character }

    local BestPosition
    local BestCost = math.huge

    for _, Radius in ipairs(Radii) do
        for Index = 0, 11 do
            local Angle = math.rad(Index * 30)

            local Candidate = Vector3.new(
                HitBox.Position.X + math.cos(Angle) * Radius,
                HitBox.Position.Y + 0.25 - HeadHeight,
                HitBox.Position.Z + math.sin(Angle) * Radius
            )

            local Distance =
                (Candidate - ValidationPart.Position).Magnitude

            if Distance <= ShelfClickDistance + 2 then
                local PredictedHead =
                    Candidate + Vector3.new(0, HeadHeight, 0)

                if RaySeesTarget(
                    PredictedHead,
                    TargetVisual,
                    HitBox,
                    Character,
                    Params
                ) then
                    local Cost =
                        (Candidate - RootPart.Position).Magnitude

                    if Cost < BestCost then
                        BestCost = Cost
                        BestPosition = Candidate
                    end
                end
            end
        end
    end

    return BestPosition
end

--==============================================================
-- CAMERA
--==============================================================

local function RestoreExchangeCamera()
    if ExchangeCameraBound then
        pcall(function()
            RunService:UnbindFromRenderStep(CAMERA_BIND)
        end)

        ExchangeCameraBound = false
    end

    ExchangeCameraTarget = nil

    local Camera = workspace.CurrentCamera
    local Saved = ExchangeCameraState

    ExchangeCameraState = nil

    if Camera and Saved then
        pcall(function()
            Camera.CameraType = Saved.CameraType

            if Saved.CameraSubject
                and Saved.CameraSubject.Parent
            then
                Camera.CameraSubject = Saved.CameraSubject
            end

            Camera.FieldOfView = Saved.FieldOfView
        end)
    end
end

local function SetExchangeCameraTarget(TargetPart)
    if not TargetPart or not TargetPart.Parent then
        return
    end

    local Camera = workspace.CurrentCamera

    if not Camera then
        return
    end

    if not ExchangeCameraState then
        ExchangeCameraState = {
            CameraType = Camera.CameraType,
            CameraSubject = Camera.CameraSubject,
            FieldOfView = Camera.FieldOfView
        }
    end

    ExchangeCameraTarget = TargetPart
    Camera.CameraType = Enum.CameraType.Scriptable

    if ExchangeCameraBound then
        return
    end

    pcall(function()
        RunService:UnbindFromRenderStep(CAMERA_BIND)
    end)

    RunService:BindToRenderStep(
        CAMERA_BIND,
        Enum.RenderPriority.Camera.Value + 1,
        function()
            if not ExchangeItem then
                return
            end

            local CurrentTarget = ExchangeCameraTarget

            if not CurrentTarget or not CurrentTarget.Parent then
                return
            end

            local CurrentCamera = workspace.CurrentCamera
            local Character = LocalPlayer.Character
            local Head = Character and Character:FindFirstChild("Head")

            if not CurrentCamera or not Head then
                return
            end

            local Origin =
                Head.Position + Head.CFrame.LookVector * 0.12

            CurrentCamera.CameraType = Enum.CameraType.Scriptable

            CurrentCamera.CFrame = CFrame.lookAt(
                Origin,
                CurrentTarget.Position
            )

            CurrentCamera.Focus = CFrame.new(
                CurrentTarget.Position
            )
        end
    )

    ExchangeCameraBound = true
end

--==============================================================
-- NOCLIP
--==============================================================

local function DisableCollisionPart(Part)
    if not Part:IsA("BasePart") then
        return
    end

    if CollisionStates[Part] == nil then
        CollisionStates[Part] = Part.CanCollide
    end

    if Part.CanCollide then
        Part.CanCollide = false
    end
end

local function RestoreNoclip()
    if NoclipAddedConnection then
        NoclipAddedConnection:Disconnect()
        NoclipAddedConnection = nil
    end

    if NoclipSteppedConnection then
        NoclipSteppedConnection:Disconnect()
        NoclipSteppedConnection = nil
    end

    for Part, OriginalValue in pairs(CollisionStates) do
        if Part and Part.Parent then
            pcall(function()
                Part.CanCollide = OriginalValue
            end)
        end
    end

    table.clear(CollisionStates)

    NoclipCharacter = nil
end

local function ApplyNoclip(Character)
    if not Character then
        return
    end

    if NoclipCharacter == Character
        and NoclipAddedConnection
        and NoclipSteppedConnection
    then
        return
    end

    RestoreNoclip()

    NoclipCharacter = Character

    -- Initial character parts.
    for _, Part in ipairs(Character:GetDescendants()) do
        DisableCollisionPart(Part)
    end

    -- Newly added character parts.
    NoclipAddedConnection =
        Character.DescendantAdded:Connect(function(Object)
            DisableCollisionPart(Object)
        end)

    -- Continuous noclip enforcement.
    -- Re-disables collision if the game turns it back on.
    NoclipSteppedConnection =
        RunService.Stepped:Connect(function()
            if NoclipCharacter ~= Character then
                return
            end

            if not Character.Parent then
                return
            end

            for Part in pairs(CollisionStates) do
                if not Part or not Part.Parent then
                    CollisionStates[Part] = nil
                elseif Part.CanCollide then
                    Part.CanCollide = false
                end
            end
        end)
end

--==============================================================
-- FLIGHT
--==============================================================

local function DestroyFlight()
    if BodyVelocity then
        BodyVelocity:Destroy()
        BodyVelocity = nil
    end

    if BodyGyro then
        BodyGyro:Destroy()
        BodyGyro = nil
    end

    CurrentRoot = nil
end

local function CreateFlight(RootPart)
    DestroyFlight()

    CurrentRoot = RootPart

    BodyVelocity = Instance.new("BodyVelocity")
    BodyVelocity.Name = "OxireunAutoCollectVelocity"
    BodyVelocity.MaxForce = Vector3.new(
        1000000,
        1000000,
        1000000
    )
    BodyVelocity.P = 25000
    BodyVelocity.Velocity = Vector3.zero
    BodyVelocity.Parent = RootPart

    BodyGyro = Instance.new("BodyGyro")
    BodyGyro.Name = "OxireunAutoCollectGyro"
    BodyGyro.MaxTorque = Vector3.new(
        1000000,
        1000000,
        1000000
    )
    BodyGyro.P = 50000
    BodyGyro.D = 1000
    BodyGyro.CFrame = RootPart.CFrame
    BodyGyro.Parent = RootPart
end

local function StopFlightMovement()
    if BodyVelocity then
        BodyVelocity.Velocity = Vector3.zero
    end
end

local function FlyTo(RootPart, Position, StopDistance)
    StopDistance = StopDistance or 1.5

    if not BodyVelocity or not BodyGyro then
        return false
    end

    local Direction = Position - RootPart.Position
    local Distance = Direction.Magnitude

    if Distance > StopDistance then
        BodyVelocity.Velocity =
            Direction.Unit * math.min(
                FLIGHT_SPEED,
                Distance * 6
            )

        BodyGyro.CFrame = CFrame.lookAt(
            RootPart.Position,
            Position
        )

        return false
    end

    BodyVelocity.Velocity = Vector3.zero

    return true
end

--==============================================================
-- PROXIMITY PROMPTS
--==============================================================

local function GetPromptPosition(Prompt)
    if not Prompt or not Prompt.Parent then
        return nil
    end

    local Parent = Prompt.Parent

    if Parent:IsA("Attachment") then
        return Parent.WorldPosition
    end

    if Parent:IsA("BasePart") then
        return Parent.Position
    end

    local Part =
        Prompt:FindFirstAncestorWhichIsA("BasePart")

    return Part and Part.Position or nil
end

local function ActivatePrompt(Prompt)
    if not Prompt
        or not Prompt.Parent
        or not Prompt.Enabled
    then
        return false
    end

    if type(fireproximityprompt) == "function" then
        local Success = pcall(function()
            fireproximityprompt(Prompt)
        end)

        if Success then
            return true
        end
    end

    local Began = pcall(function()
        Prompt:InputHoldBegin()
    end)

    if not Began then
        return false
    end

    task.wait(
        math.max(Prompt.HoldDuration, 0.5) + 0.2
    )

    pcall(function()
        Prompt:InputHoldEnd()
    end)

    return true
end

--==============================================================
-- EXCHANGE RESET
--==============================================================

local function ResetExchangeTarget()
    ExchangeTargetVisual = nil
    ExchangeTargetHitBox = nil
    ExchangeTargetValidationPart = nil
    ExchangeTargetShelf = nil
    ExchangeTargetKey = nil
    ExchangeTargetCategory = nil

    ExchangeApproachPosition = nil

    ExchangeBeforeAmount = 0
    ExchangeBeforeHeld = 0

    RestoreExchangeCamera()
end

local function ResetExchangeReservations()
    table.clear(ExchangeHeldCategories)

    ExchangeReservedByCategory = {
        Protein = 0,
        Carbs = 0,
        FruitVeg = 0
    }
end

--==============================================================
-- EXCHANGE REMOTE
--==============================================================

local function RequestTakeOne(ItemKey)
    if not ShelfCarryRequest then
        return false
    end

    return pcall(function()
        ShelfCarryRequest:Fire({
            Action = "TakeOne",
            ItemKey = ItemKey
        })
    end)
end

--==============================================================
-- CASHOUT PROMPT
--==============================================================

local function GetCashoutPrompt()
    local Area = GetMyArea()

    if not Area then
        return nil, nil
    end

    local Cashout = Area:FindFirstChild("Cashout")
    local Zone =
        Cashout and Cashout:FindFirstChild("CashoutZone")

    if not Zone then
        return nil, nil
    end

    local Prompt = Zone:FindFirstChild("StockPrompt", true)

    if Prompt and Prompt:IsA("ProximityPrompt") then
        return Zone, Prompt
    end

    return Zone, nil
end

--==============================================================
-- SALE RESERVATIONS
--==============================================================

local function RemoveSoldReservations(SoldCount)
    for _ = 1, SoldCount do
        if #ExchangeHeldCategories == 0 then
            break
        end

        local Category = table.remove(
            ExchangeHeldCategories,
            1
        )

        if Category then
            ExchangeReservedByCategory[Category] =
                math.max(
                    0,
                    (ExchangeReservedByCategory[Category] or 0) - 1
                )
        end
    end
end

--==============================================================
-- START SALE
--==============================================================

local function StartExchangeSale(Prompt)
    if ExchangePromptBusy then
        return
    end

    if not Prompt
        or not Prompt.Parent
        or not Prompt.Enabled
    then
        return
    end

    local HeldCount = GetHeldShelfCount()

    if HeldCount <= 0 then
        ExchangeStage = "FindItem"
        return
    end

    ExchangePromptBusy = true

    ExchangeBeforeSale = HeldCount
    ExchangeSaleAttempts += 1

    ExchangeStage = "WaitSale"
    ExchangeStageStarted = os.clock()

    task.spawn(function()
        local Success, Activated = pcall(
            ActivatePrompt,
            Prompt
        )

        if not Success or not Activated then
            ExchangeNextPromptAttempt =
                os.clock() + EXCHANGE_RETRY_DELAY
        end

        ExchangePromptBusy = false
    end)
end

--==============================================================
-- EXCHANGE STATE MACHINE
--==============================================================

local function RunExchangeStep(RootPart)
    if not PacketLoaded or not ShelfCarryRequest then
        StopFlightMovement()

        ExchangeStage = "Idle"
        ExchangeNextScan = os.clock() + 3

        return
    end

    if not GetMyArea() then
        StopFlightMovement()
        return
    end

    local HeldCount = GetHeldShelfCount()
    local Now = os.clock()

    -- FIND ITEM
    if ExchangeStage == "FindItem" then
        if HeldCount >= EXCHANGE_BATCH_SIZE then
            ExchangeStage = "Cashout"
            ExchangeStageStarted = Now
            ExchangePromptWaitStarted = nil
            return
        end

        local Data = GetNextExchangeItem()

        if not Data then
            if HeldCount > 0 then
                ExchangeStage = "Cashout"
                ExchangeStageStarted = Now
                ExchangePromptWaitStarted = nil
            else
                ExchangeStage = "Idle"
                ExchangeNextScan =
                    Now + EXCHANGE_SCAN_INTERVAL

                StopFlightMovement()
                ResetExchangeTarget()
            end

            return
        end

        local ApproachPosition = GetShelfApproachPosition(
            RootPart,
            Data.Visual,
            Data.HitBox,
            Data.ValidationPart
        )

        if not ApproachPosition then
            ExchangeIgnored[Data.Visual] = Now + 3

            ExchangeStage = "Idle"
            ExchangeNextScan =
                Now + EXCHANGE_APPROACH_RETRY

            StopFlightMovement()
            return
        end

        ExchangeTargetVisual = Data.Visual
        ExchangeTargetHitBox = Data.HitBox
        ExchangeTargetValidationPart = Data.ValidationPart
        ExchangeTargetShelf = Data.ShelfItem
        ExchangeTargetKey = Data.ItemKey
        ExchangeTargetCategory = Data.Category

        ExchangeBeforeAmount = Data.Amount
        ExchangeBeforeHeld = HeldCount

        ExchangeApproachPosition = ApproachPosition

        ExchangeStage = "ToShelf"
        ExchangeStageStarted = Now

        return
    end

    -- APPROACH SHELF
    if ExchangeStage == "ToShelf" then
        if not ExchangeTargetVisual
            or not ExchangeTargetVisual.Parent
            or not ExchangeTargetHitBox
            or not ExchangeTargetHitBox.Parent
            or not ExchangeTargetValidationPart
            or not ExchangeTargetValidationPart.Parent
            or not ExchangeTargetShelf
            or not ExchangeTargetShelf.Parent
        then
            ResetExchangeTarget()
            ExchangeStage = "FindItem"
            return
        end

        local CurrentAmount = GetShelfAmount(
            ExchangeTargetVisual,
            ExchangeTargetShelf
        )

        if CurrentAmount <= 0
            or not HasCategoryCapacity(ExchangeTargetCategory)
        then
            ResetExchangeTarget()
            ExchangeStage = "FindItem"
            return
        end

        if not ExchangeApproachPosition then
            ExchangeApproachPosition =
                GetShelfApproachPosition(
                    RootPart,
                    ExchangeTargetVisual,
                    ExchangeTargetHitBox,
                    ExchangeTargetValidationPart
                )

            if not ExchangeApproachPosition then
                ExchangeIgnored[ExchangeTargetVisual] = Now + 3

                ResetExchangeTarget()

                ExchangeStage = "Idle"
                ExchangeNextScan =
                    Now + EXCHANGE_APPROACH_RETRY

                StopFlightMovement()
                return
            end
        end

        local Arrived = FlyTo(
            RootPart,
            ExchangeApproachPosition,
            1.0
        )

        if Arrived then
            SetExchangeCameraTarget(ExchangeTargetHitBox)

            local Character = LocalPlayer.Character
            local Head =
                Character and Character:FindFirstChild("Head")

            if not Head then
                StopFlightMovement()
                return
            end

            local Distance =
                (RootPart.Position
                - ExchangeTargetValidationPart.Position).Magnitude

            if Distance > ShelfClickDistance + 2 then
                ExchangeApproachPosition =
                    GetShelfApproachPosition(
                        RootPart,
                        ExchangeTargetVisual,
                        ExchangeTargetHitBox,
                        ExchangeTargetValidationPart
                    )

                return
            end

            local Params = RaycastParams.new()
            Params.FilterType = Enum.RaycastFilterType.Exclude
            Params.IgnoreWater = true

            local Visible = RaySeesTarget(
                Head.Position,
                ExchangeTargetVisual,
                ExchangeTargetHitBox,
                Character,
                Params
            )

            if not Visible then
                ExchangeApproachPosition =
                    GetShelfApproachPosition(
                        RootPart,
                        ExchangeTargetVisual,
                        ExchangeTargetHitBox,
                        ExchangeTargetValidationPart
                    )

                if not ExchangeApproachPosition then
                    ExchangeIgnored[ExchangeTargetVisual] =
                        Now + 3

                    ResetExchangeTarget()

                    ExchangeStage = "Idle"
                    ExchangeNextScan =
                        Now + EXCHANGE_APPROACH_RETRY
                end

                return
            end

            ExchangeBeforeHeld = GetHeldShelfCount()
            ExchangeBeforeAmount = CurrentAmount

            local Success = RequestTakeOne(ExchangeTargetKey)

            if Success then
                ExchangeStage = "WaitTake"
                ExchangeStageStarted = Now
            else
                ExchangeIgnored[ExchangeTargetVisual] =
                    Now + 5

                ResetExchangeTarget()
                ExchangeStage = "FindItem"
            end
        end

        return
    end

    -- CONFIRM PICKUP
    if ExchangeStage == "WaitTake" then
        local CurrentHeld = GetHeldShelfCount()

        if CurrentHeld > ExchangeBeforeHeld then
            local Category = ExchangeTargetCategory

            if Category then
                table.insert(
                    ExchangeHeldCategories,
                    Category
                )

                ExchangeReservedByCategory[Category] =
                    (ExchangeReservedByCategory[Category] or 0) + 1
            end

            ResetExchangeTarget()

            if CurrentHeld >= EXCHANGE_BATCH_SIZE then
                ExchangeStage = "Cashout"
                ExchangeStageStarted = Now
                ExchangePromptWaitStarted = nil
            else
                ExchangeStage = "FindItem"
            end

            return
        end

        if Now - ExchangeStageStarted >= EXCHANGE_PICKUP_TIMEOUT then
            if ExchangeTargetVisual then
                ExchangeIgnored[ExchangeTargetVisual] =
                    Now + 5
            end

            ResetExchangeTarget()

            ExchangeStage = "FindItem"
            ExchangeNextScan = Now + 0.2
        end

        StopFlightMovement()
        return
    end

    -- CASHOUT
    if ExchangeStage == "Cashout" then
        if HeldCount <= 0 then
            ResetExchangeReservations()
            ResetExchangeTarget()

            ExchangeStage = "Idle"
            ExchangeNextScan =
                Now + EXCHANGE_SCAN_INTERVAL

            StopFlightMovement()
            return
        end

        RestoreExchangeCamera()

        local Zone, Prompt = GetCashoutPrompt()

        if not Zone or not Prompt then
            StopFlightMovement()
            return
        end

        local PromptPosition = GetPromptPosition(Prompt)

        if not PromptPosition then
            StopFlightMovement()
            return
        end

        local Arrived = FlyTo(
            RootPart,
            PromptPosition + Vector3.new(0, CASHOUT_HEIGHT - 1, 0),
            1.5
        )

        if not Arrived then
            return
        end

        local Distance =
            (RootPart.Position - PromptPosition).Magnitude

        if Distance > Prompt.MaxActivationDistance then
            return
        end

        if Prompt.Enabled then
            ExchangePromptWaitStarted = nil

            if not ExchangePromptBusy
                and Now >= ExchangeNextPromptAttempt
            then
                StartExchangeSale(Prompt)
            end
        else
            if not ExchangePromptWaitStarted then
                ExchangePromptWaitStarted = Now
            end

            if Now - ExchangePromptWaitStarted
                >= EXCHANGE_PROMPT_TIMEOUT
            then
                ExchangeStage = "Idle"
                ExchangeNextScan = Now + 3

                StopFlightMovement()
            end
        end

        return
    end

    -- CONFIRM SALE
    if ExchangeStage == "WaitSale" then
        local CurrentHeld = GetHeldShelfCount()

        if CurrentHeld < ExchangeBeforeSale then
            local SoldCount =
                ExchangeBeforeSale - CurrentHeld

            RemoveSoldReservations(SoldCount)

            ExchangePromptBusy = false
            ExchangePromptWaitStarted = nil
            ExchangeSaleAttempts = 0

            if CurrentHeld <= 0 then
                ResetExchangeReservations()

                ExchangeStage = "Idle"
                ExchangeNextScan =
                    Now + EXCHANGE_SCAN_INTERVAL
            else
                ExchangeStage = "Cashout"
                ExchangeStageStarted = Now
            end

            return
        end

        if Now - ExchangeStageStarted >= EXCHANGE_SALE_TIMEOUT then
            ExchangePromptBusy = false

            if ExchangeSaleAttempts < EXCHANGE_MAX_SALE_ATTEMPTS then
                ExchangeStage = "Cashout"
                ExchangeStageStarted = Now
                ExchangePromptWaitStarted = nil

                ExchangeNextPromptAttempt =
                    Now + EXCHANGE_RETRY_DELAY
            else
                ExchangeStage = "Idle"
                ExchangeNextScan = Now + 8

                ExchangeSaleAttempts = 0
                ExchangePromptWaitStarted = nil
            end
        end

        StopFlightMovement()
        return
    end
end

--==============================================================
-- BACKPACK DEPOSIT
--==============================================================

local function StartDeposit(Prompt)
    if DepositBusy then
        return
    end

    if os.clock() - LastDepositAttempt < DEPOSIT_RETRY_INTERVAL then
        return
    end

    if not Prompt or not Prompt.Parent or not Prompt.Enabled then
        return
    end

    DepositBusy = true
    LastDepositAttempt = os.clock()

    task.spawn(function()
        local BeforeCount = GetBackpackCount()

        ActivatePrompt(Prompt)

        local Started = os.clock()
        local Confirmed = false

        while os.clock() - Started < 2 do
            task.wait(0.15)

            if GetBackpackCount() < BeforeCount then
                Confirmed = true
                break
            end
        end

        if not Confirmed
            and Prompt.Parent
            and Prompt.Enabled
        then
            ActivatePrompt(Prompt)
        end

        Started = os.clock()

        while not Confirmed
            and os.clock() - Started < DEPOSIT_CONFIRM_TIMEOUT
        do
            task.wait(0.15)

            if GetBackpackCount() < BeforeCount then
                Confirmed = true
                break
            end
        end

        if Confirmed then
            LastDepositAttempt = 0
        end

        DepositBusy = false
    end)
end

--==============================================================
-- AUTO COLLECT
--==============================================================

local function RunAutoCollect(RootPart, DeltaTime)
    local Count, Capacity = GetBackpackCount()

    -- FULL BACKPACK
    if Count >= Capacity then
        CurrentTarget = nil
        CollectTargetStarted = nil
        CollectInitialCount = nil

        local Area = GetMyArea()

        local Folder =
            Area and Area:FindFirstChild("DepositToShelves", true)

        local Prompt =
            Folder and Folder:FindFirstChild("DepositPrompt", true)

        if not Prompt or not Prompt:IsA("ProximityPrompt") then
            StopFlightMovement()
            return
        end

        local Position = GetPromptPosition(Prompt)

        if not Position then
            StopFlightMovement()
            return
        end

        local Arrived = FlyTo(
            RootPart,
            Position + Vector3.new(0, 2.5, 0),
            1.5
        )

        if Arrived
            and Prompt.Enabled
            and not DepositBusy
        then
            local Distance =
                (RootPart.Position - Position).Magnitude

            if Distance <= Prompt.MaxActivationDistance then
                StartDeposit(Prompt)
            end
        end

        return
    end

    -- PERIODIC TARGET SCAN
    CollectScanTimer += DeltaTime

    if CollectScanTimer >= COLLECT_SCAN_INTERVAL then
        CollectScanTimer = 0

        if not CurrentTarget
            or not CurrentTarget:IsDescendantOf(Props)
        then
            CurrentTarget = GetHighestPriceModel()

            CollectTargetStarted = nil
            CollectInitialCount = nil
        end
    end

    -- TARGET VALIDATION
    if not CurrentTarget
        or not CurrentTarget:IsDescendantOf(Props)
    then
        CurrentTarget = nil
        StopFlightMovement()
        return
    end

    local Category = GetCategory(CurrentTarget)

    if not Category then
        CurrentTarget = nil
        StopFlightMovement()
        return
    end

    local Position = GetModelPosition(CurrentTarget)

    if not Position then
        CurrentTarget = nil
        StopFlightMovement()
        return
    end

    -- MOVE TO ITEM
    local Arrived = FlyTo(
        RootPart,
        Position + Vector3.new(0, 2, 0),
        1.2
    )

    if Arrived then
        if not CollectTargetStarted then
            CollectTargetStarted = os.clock()
            CollectInitialCount = GetBackpackCount()
        end

        local NewCount = GetBackpackCount()

        local Exists =
            CurrentTarget
            and CurrentTarget:IsDescendantOf(Props)

        if NewCount > (CollectInitialCount or NewCount)
            or not Exists
        then
            CurrentTarget = nil
            CollectTargetStarted = nil
            CollectInitialCount = nil

            CollectScanTimer = COLLECT_SCAN_INTERVAL

        elseif os.clock() - CollectTargetStarted
            >= COLLECT_CONFIRM_TIMEOUT
        then
            IgnoredTargets[CurrentTarget] =
                os.clock() + 3

            CurrentTarget = nil
            CollectTargetStarted = nil
            CollectInitialCount = nil

            CollectScanTimer = COLLECT_SCAN_INTERVAL
        end
    else
        CollectTargetStarted = nil
        CollectInitialCount = nil
    end
end

--==============================================================
-- RUNNER CLEANUP
--==============================================================

local function StopRunner()
    if RunnerConnection then
        RunnerConnection:Disconnect()
        RunnerConnection = nil
    end

    RunnerAccumulator = 0

    DestroyFlight()
    RestoreNoclip()
    RestoreExchangeCamera()

    CurrentCharacter = nil
    CurrentRoot = nil

    CurrentTarget = nil
    CollectTargetStarted = nil
    CollectInitialCount = nil

    CollectScanTimer = 0
end

--==============================================================
-- FIXED-STEP RUNNER
--==============================================================

local function SyncRunner()
    if not AutoCollect and not ExchangeItem then
        StopRunner()
        return
    end

    if RunnerConnection then
        return
    end

    RunnerAccumulator = 0

    RunnerConnection = RunService.Heartbeat:Connect(
        function(DeltaTime)
            local Character = LocalPlayer.Character

            if not Character then
                return
            end

            -- CHARACTER CHANGE
            if CurrentCharacter ~= Character then
                DestroyFlight()
                RestoreNoclip()
                RestoreExchangeCamera()

                CurrentCharacter = Character
                CurrentRoot = nil

                CurrentTarget = nil
                CollectTargetStarted = nil
                CollectInitialCount = nil

                CollectScanTimer = COLLECT_SCAN_INTERVAL

                ResetExchangeTarget()

                if ExchangeItem then
                    ExchangeStage = "FindItem"
                    ExchangeNextScan = 0
                end
            end

            local RootPart = GetRoot(Character)

            if not RootPart then
                return
            end

            if not AutoCollect and not ExchangeItem then
                return
            end

            -- ENABLE CONTINUOUS NOCLIP
            ApplyNoclip(Character)

            -- FLIGHT INITIALIZATION
            if not BodyVelocity
                or not BodyGyro
                or CurrentRoot ~= RootPart
                or BodyVelocity.Parent ~= RootPart
                or BodyGyro.Parent ~= RootPart
            then
                CreateFlight(RootPart)
            end

            -- FIXED UPDATE RATE
            RunnerAccumulator += DeltaTime

            if RunnerAccumulator < HEARTBEAT_STEP then
                return
            end

            local StepDelta = RunnerAccumulator

            -- No catch-up loops.
            RunnerAccumulator = 0

            -- MAIN PROCESSING
            local Success = pcall(function()
                if ExchangeItem then
                    if ExchangeStage == "Idle" then
                        if os.clock() >= ExchangeNextScan then
                            ExchangeStage = "FindItem"
                        else
                            StopFlightMovement()
                            return
                        end
                    end

                    RunExchangeStep(RootPart)
                    return
                end

                RestoreExchangeCamera()

                if AutoCollect then
                    RunAutoCollect(RootPart, StepDelta)
                else
                    StopFlightMovement()
                end
            end)

            -- ERROR RECOVERY
            if not Success then
                StopFlightMovement()

                if ExchangeItem then
                    ResetExchangeTarget()

                    ExchangeStage = "Idle"
                    ExchangeNextScan = os.clock() + 2
                    ExchangePromptBusy = false
                end
            end
        end
    )
end

--==============================================================
-- UI TOGGLES
--==============================================================

Main:CreateToggle("Auto Collect", false, function(Value)
    AutoCollect = Value

    CurrentTarget = nil
    CollectTargetStarted = nil
    CollectInitialCount = nil

    CollectScanTimer = COLLECT_SCAN_INTERVAL

    SyncRunner()
end)

Main:CreateToggle("Exchange Item", false, function(Value)
    ExchangeItem = Value

    ExchangeStage = Value and "FindItem" or "Idle"

    ExchangeNextScan = 0

    ExchangePromptBusy = false
    ExchangeSaleAttempts = 0

    ExchangePromptWaitStarted = nil
    ExchangeNextPromptAttempt = 0

    table.clear(ExchangeIgnored)

    ResetExchangeTarget()
    ResetExchangeReservations()

    if not Value then
        StopFlightMovement()
    end

    SyncRunner()
end)
