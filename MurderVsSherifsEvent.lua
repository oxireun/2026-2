local Players = game:GetService("Players")

local Player = Players.LocalPlayer
local Folder = workspace:WaitForChild("HuntGiftsClient")

local Character = Player.Character or Player.CharacterAdded:Wait()
local Root = Character:WaitForChild("HumanoidRootPart")

local ESPEnabled = false
local ESPToken = 0

local ESPFolder
local Markers = {}

local function GetModelPart(Model)
    if not Model or not Model.Parent then
        return nil
    end

    if Model.PrimaryPart then
        return Model.PrimaryPart
    end

    for _, Object in ipairs(Model:GetDescendants()) do
        if Object:IsA("BasePart") then
            return Object
        end
    end

    return nil
end

local function EnsureESPFolder()
    local PlayerGui = Player:FindFirstChildOfClass("PlayerGui")

    if not PlayerGui then
        return nil
    end

    if not ESPFolder or ESPFolder.Parent ~= PlayerGui then
        if ESPFolder and ESPFolder.Parent then
            ESPFolder:Destroy()
        end

        ESPFolder = Instance.new("Folder")
        ESPFolder.Name = "OxireunGiftESP"
        ESPFolder.Parent = PlayerGui

        table.clear(Markers)
    end

    return ESPFolder
end

local function RemoveMarker(Model)
    local Marker = Markers[Model]

    if Marker then
        if Marker.Gui then
            Marker.Gui:Destroy()
        end

        Markers[Model] = nil
    end
end

local function CreateESP(Model, Part)
    local ParentFolder = EnsureESPFolder()

    if not ParentFolder then
        return
    end

    local Billboard = Instance.new("BillboardGui")
    Billboard.Name = "GiftDistanceESP"
    Billboard.Adornee = Part
    Billboard.Size = UDim2.fromOffset(100, 23)
    Billboard.StudsOffset = Vector3.new(0, 3, 0)
    Billboard.AlwaysOnTop = true
    Billboard.Parent = ParentFolder

    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.fromScale(1, 1)
    Label.BackgroundTransparency = 1
    Label.TextColor3 = Color3.fromRGB(255, 255, 255)
    Label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    Label.TextStrokeTransparency = 0
    Label.Font = Enum.Font.GothamBold
    Label.TextScaled = true
    Label.Text = "0 studs"
    Label.Parent = Billboard

    Markers[Model] = {
        Gui = Billboard,
        Label = Label,
        Part = Part
    }
end

local function RemoveESP()
    if ESPFolder and ESPFolder.Parent then
        ESPFolder:Destroy()
    end

    ESPFolder = nil
    table.clear(Markers)
end

local function StartESP()
    ESPToken = ESPToken + 1

    local Token = ESPToken

    EnsureESPFolder()

    task.spawn(function()
        while ESPEnabled and Token == ESPToken do
            local ParentFolder = EnsureESPFolder()

            if ParentFolder and Root and Root.Parent then
                for _, Model in ipairs(Folder:GetChildren()) do
                    if Model:IsA("Model") then
                        local Part = GetModelPart(Model)

                        if Part then
                            local Marker = Markers[Model]

                            if not Marker
                                or not Marker.Gui
                                or Marker.Gui.Parent ~= ParentFolder
                                or Marker.Part ~= Part then

                                RemoveMarker(Model)
                                CreateESP(Model, Part)

                                Marker = Markers[Model]
                            end

                            if Marker then
                                local Distance = (
                                    Root.Position - Part.Position
                                ).Magnitude

                                Marker.Label.Text = string.format(
                                    "%d studs",
                                    math.floor(Distance + 0.5)
                                )
                            end
                        else
                            RemoveMarker(Model)
                        end
                    end
                end

                for Model in pairs(Markers) do
                    if not Model.Parent or Model.Parent ~= Folder then
                        RemoveMarker(Model)
                    end
                end
            end

            task.wait(0.2)
        end
    end)
end

Player.CharacterAdded:Connect(function(NewCharacter)
    Character = NewCharacter
    Root = NewCharacter:WaitForChild("HumanoidRootPart")

    if ESPEnabled then
        ESPToken = ESPToken + 1
        RemoveESP()
        StartESP()
    end
end)

local Library = loadstring(game:HttpGet(
    "https://raw.githubusercontent.com/oxireun/UiLibrary/refs/heads/main/2049.lua"
))()

local Window = Library:NewWindow(
    "Murrer vs sheriffs event", "grey"
)

Window:SetFooter(
    "discord.gg/qgV6v9WcE9",
    128337196312757,
    1
)

local MainSection = Window:NewSection("Main")
local CreditsSection = Window:NewSection("Credits")

MainSection:CreateToggle("ESP", false, function(State)
    ESPEnabled = State

    if State then
        StartESP()
    else
        ESPToken = ESPToken + 1
        RemoveESP()
    end
end)

CreditsSection:CreateButton("Copy YouTube", function()
    if setclipboard then
        pcall(
            setclipboard,
            "https://youtube.com/@woxireun?si=HB04vNX5tQ87aycv"
        )
    end

    Library:SendNotification(
        "Copied!",
        "YouTube link copied to clipboard!",
        2,
        108320733835485,
        1,
        "red"
    )
end)

CreditsSection:CreateButton("Copy Discord", function()
    if setclipboard then
        pcall(
            setclipboard,
            "https://discord.gg/qgV6v9WcE9"
        )
    end

    Library:SendNotification(
        "Copied!",
        "Discord invite copied to clipboard!",
        2,
        119731774091515,
        1,
        "blue"
    )
end)
