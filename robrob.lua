-- SACRED Roblox loader v1.9.0
-- GET KEY opens the portal with the stable device identifier prefilled.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local LocalPlayer = Players.LocalPlayer
local gui_parent = LocalPlayer:WaitForChild("PlayerGui")

-- FIX #1: Tear down any previous run of this script before starting a new one.
-- Re-executing used to leave the OLD Heartbeat/RenderStepped loops alive (speed,
-- hitbox, triggerbot, aim...) fighting the new instance = stuck/frozen character.
local genv = (type(getgenv) == "function" and getgenv()) or _G
if type(genv.SACRED_CLEANUP) == "function" then
    pcall(genv.SACRED_CLEANUP)
    genv.SACRED_CLEANUP = nil
end

local KEY_API = "https://sacred-roblox.onrender.com/api/keys/verify"
local KEY_PORTAL = "https://sacred-roblox.onrender.com/"
local KEY_STORE = "SACRED_Roblox_Key_v1.txt"
local DEVICE_STORE = "SACRED_Device_v1.txt"
local function getSacredDeviceId()
    local hwidFn = (type(gethwid) == "function" and gethwid) or (type(get_hwid) == "function" and get_hwid)
    if hwidFn then
        local ok, value = pcall(hwidFn)
        if ok and value and tostring(value) ~= "" then return tostring(value):sub(1, 256) end
    end
    if type(isfile) == "function" and type(readfile) == "function" then
        local ok, exists = pcall(isfile, DEVICE_STORE)
        if ok and exists then
            local readOk, value = pcall(readfile, DEVICE_STORE)
            if readOk and type(value) == "string" and #value >= 16 then return value:sub(1, 256) end
        end
    end
    if type(writefile) == "function" then
        local generated = "SACRED:" .. HttpService:GenerateGUID(false) .. ":" .. tostring(LocalPlayer.UserId)
        local wrote = pcall(writefile, DEVICE_STORE, generated)
        if wrote then return generated:sub(1, 256) end
    end
    return "ROBLOX:" .. tostring(LocalPlayer.UserId)
end
local SACRED_DEVICE_ID = getSacredDeviceId()
local SACRED_TELEGRAM = "https://t.me/sacredbs"
local SACRED_YOUTUBE = "https://youtube.com/@sacredbs12?si=XAPw9uf5IQclbYWG"

local function verifySacredKey(key)
    local requestFn = (syn and syn.request) or http_request or request
    if type(requestFn) ~= "function" then return false, "Executor HTTP request is unavailable." end
    local ok, response = pcall(function()
        return requestFn({
            Url = KEY_API, Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ key = key, device = SACRED_DEVICE_ID })
        })
    end)
    if not ok or type(response) ~= "table" then return false, "Could not reach SACRED key server." end
    local status = tonumber(response.StatusCode)
    if status and status >= 500 then return false, "Key server is temporarily unavailable." end
    local decodedOk, data = pcall(function() return HttpService:JSONDecode(response.Body or "{}") end)
    if not decodedOk or type(data) ~= "table" then return false, "Invalid server response." end
    if data.valid == true then return true, data end
    return false, tostring(data.reason or data.error or "Key rejected.")
end

local function fetchSacredKeyStatus(key)
    local requestFn = (syn and syn.request) or http_request or request
    if type(requestFn) ~= "function" then return false, "Executor HTTP request is unavailable." end
    local ok, response = pcall(function()
        return requestFn({
            Url = KEY_API:gsub("/verify$", "/status"), Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ key = key, device = SACRED_DEVICE_ID })
        })
    end)
    if not ok or type(response) ~= "table" then return false, "Could not reach SACRED key server." end
    local decodedOk, data = pcall(function() return HttpService:JSONDecode(response.Body or "{}") end)
    if not decodedOk or type(data) ~= "table" then return false, "Invalid server response." end
    if data.valid == true then return true, data end
    return false, tostring(data.reason or data.error or "Key rejected.")
end

local function recoverSacredKey()
    local requestFn = (syn and syn.request) or http_request or request
    if type(requestFn) ~= "function" then return false, "Executor HTTP request is unavailable." end
    local ok, response = pcall(function()
        return requestFn({
            Url = KEY_API:gsub("/verify$", "/recover"), Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ device = SACRED_DEVICE_ID })
        })
    end)
    if not ok or type(response) ~= "table" then return false, "Could not reach SACRED key server." end
    local decodedOk, data = pcall(function() return HttpService:JSONDecode(response.Body or "{}") end)
    if not decodedOk or type(data) ~= "table" or type(data.key) ~= "string" then
        return false, tostring(type(data) == "table" and (data.error or data.reason) or "No saved key found.")
    end
    local valid, details = verifySacredKey(data.key)
    if not valid then return false, details end
    if type(writefile) == "function" then pcall(writefile, KEY_STORE, data.key) end
    return true, data.key, details
end

local function requestSacredKey()
    local savedKey = nil
    if type(isfile) == "function" and type(readfile) == "function" then
        local ok, exists = pcall(isfile, KEY_STORE)
        if ok and exists then
            local readOk, value = pcall(readfile, KEY_STORE)
            if readOk and type(value) == "string" then savedKey = value end
        end
    end
    if savedKey then
        local valid, details = verifySacredKey(savedKey)
        if valid then genv.SACRED_ACTIVE_KEY = savedKey; genv.SACRED_KEY_DETAILS = details; return true, details end
        if type(deletefile) == "function" then pcall(deletefile, KEY_STORE) end
    end
    local recovered, recoveredKey, recoveredDetails = recoverSacredKey()
    if recovered then
        genv.SACRED_ACTIVE_KEY = recoveredKey
        genv.SACRED_KEY_DETAILS = recoveredDetails
        return true, recoveredDetails
    end

    local keyGui = Instance.new("ScreenGui")
    keyGui.Name = "SACRED_Key_Verification"
    keyGui.ResetOnSpawn = false
    keyGui.DisplayOrder = 999999
    keyGui.Parent = gui_parent

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(310, 252)
    frame.Position = UDim2.new(0.5, -155, 0.5, -126)
    frame.BackgroundColor3 = Color3.fromRGB(15, 9, 25)
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = keyGui
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 14)
    local stroke = Instance.new("UIStroke", frame)
    stroke.Color = Color3.fromRGB(151, 55, 255)
    stroke.Thickness = 1.5

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -24, 0, 34)
    title.Position = UDim2.fromOffset(12, 12)
    title.BackgroundTransparency = 1
    title.Text = "SACRED ROBLOX — KEY CHECK"
    title.TextColor3 = Color3.fromRGB(230, 205, 255)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.Parent = frame

    local input = Instance.new("TextBox")
    input.Size = UDim2.new(1, -28, 0, 40)
    input.Position = UDim2.fromOffset(14, 58)
    input.BackgroundColor3 = Color3.fromRGB(31, 22, 44)
    input.TextColor3 = Color3.new(1, 1, 1)
    input.PlaceholderText = "Enter your SACRED key"
    input.Text = ""
    input.ClearTextOnFocus = false
    input.Font = Enum.Font.Gotham
    input.TextSize = 12
    input.Parent = frame
    Instance.new("UICorner", input).CornerRadius = UDim.new(0, 8)

    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, -28, 0, 24)
    status.Position = UDim2.fromOffset(14, 104)
    status.BackgroundTransparency = 1
    status.Text = "Use GET KEY to open the SACRED key portal."
    status.TextColor3 = Color3.fromRGB(190, 170, 210)
    status.Font = Enum.Font.Gotham
    status.TextSize = 10
    status.Parent = frame

    local submit = Instance.new("TextButton")
    submit.Size = UDim2.new(1, -28, 0, 36)
    submit.Position = UDim2.fromOffset(14, 140)
    submit.BackgroundColor3 = Color3.fromRGB(125, 45, 205)
    submit.Text = "VERIFY KEY"
    submit.TextColor3 = Color3.new(1, 1, 1)
    submit.Font = Enum.Font.GothamBold
    submit.TextSize = 12
    submit.Parent = frame
    Instance.new("UICorner", submit).CornerRadius = UDim.new(0, 8)

    local getKey = Instance.new("TextButton")
    getKey.Size = UDim2.new(1, -28, 0, 38)
    getKey.Position = UDim2.fromOffset(14, 184)
    getKey.BackgroundColor3 = Color3.fromRGB(42, 35, 62)
    getKey.Text = "GET KEY"
    getKey.TextColor3 = Color3.new(1, 1, 1)
    getKey.Font = Enum.Font.GothamBold
    getKey.TextSize = 10
    getKey.Parent = frame
    Instance.new("UICorner", getKey).CornerRadius = UDim.new(0, 8)
    getKey.Activated:Connect(function()
        local portalUrl = KEY_PORTAL .. "#device=" .. HttpService:UrlEncode(SACRED_DEVICE_ID)
        local openFn = (syn and syn.open_url) or openurl or open_url
        local opened = false
        if type(openFn) == "function" then
            local ok = pcall(openFn, portalUrl)
            opened = ok
        end
        if opened then
            status.Text = "Portal opened. Complete the community steps to get your key."
        else
            local clipboard = setclipboard or toclipboard
            if type(clipboard) == "function" then
                local ok = pcall(clipboard, portalUrl)
                status.Text = ok and "Portal link copied. Open it in your browser." or "Could not open the portal."
            else
                status.Text = "Open the SACRED portal in your browser."
            end
        end
        status.TextColor3 = Color3.fromRGB(160, 205, 255)
    end)

    local completed = false
    local accepted = false
    submit.Activated:Connect(function()
        if completed then return end
        submit.Active = false
        submit.Text = "CHECKING..."
        status.Text = "Connecting to SACRED server..."
        local valid, result = verifySacredKey(input.Text)
        if valid then
            accepted = true
            genv.SACRED_ACTIVE_KEY = input.Text
            genv.SACRED_KEY_DETAILS = result
            if type(writefile) == "function" then pcall(writefile, KEY_STORE, input.Text) end
            completed = true
            keyGui:Destroy()
        else
            status.Text = result
            status.TextColor3 = Color3.fromRGB(255, 130, 150)
            submit.Text = "TRY AGAIN"
            submit.Active = true
        end
    end)
    repeat task.wait() until completed
    return accepted
end

local keyAccepted, initialKeyDetails = requestSacredKey()
if not keyAccepted then return end
local activeKey = genv.SACRED_ACTIVE_KEY
local keyDetails = initialKeyDetails or genv.SACRED_KEY_DETAILS or {}

local function selectGameMode()
    local old = gui_parent:FindFirstChild("SACRED_ModeSelector")
    if old then old:Destroy() end

    local gui = Instance.new("ScreenGui")
    gui.Name = "SACRED_ModeSelector"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 1000000
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = gui_parent

    local dim = Instance.new("Frame")
    dim.Name = "Backdrop"
    dim.Size = UDim2.fromScale(1, 1)
    dim.BackgroundColor3 = Color3.fromRGB(4, 3, 10)
    dim.BackgroundTransparency = 1
    dim.BorderSizePixel = 0
    dim.Parent = gui
    TweenService:Create(dim, TweenInfo.new(0.22), {BackgroundTransparency = 0.28}):Play()

    local frame = Instance.new("Frame")
    frame.Name = "SelectorCard"
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Size = UDim2.fromOffset(370, 292)
    frame.Position = UDim2.fromScale(0.5, 0.53)
    frame.BackgroundColor3 = Color3.fromRGB(12, 9, 24)
    frame.BorderSizePixel = 0
    frame.Parent = dim
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 18)

    local frameGradient = Instance.new("UIGradient")
    frameGradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(23, 14, 43)),
        ColorSequenceKeypoint.new(0.55, Color3.fromRGB(11, 9, 23)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(19, 11, 35))
    })
    frameGradient.Rotation = 35
    frameGradient.Parent = frame

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(145, 76, 235)
    stroke.Thickness = 1.4
    stroke.Transparency = 0.12
    stroke.Parent = frame

    local scale = Instance.new("UIScale")
    scale.Scale = 0.94
    scale.Parent = frame
    TweenService:Create(scale, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {Scale = 1}):Play()
    TweenService:Create(frame, TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {Position = UDim2.fromScale(0.5, 0.5)}):Play()

    local topLine = Instance.new("Frame")
    topLine.Size = UDim2.new(1, -42, 0, 2)
    topLine.Position = UDim2.fromOffset(21, 58)
    topLine.BackgroundColor3 = Color3.fromRGB(160, 90, 255)
    topLine.BorderSizePixel = 0
    topLine.Parent = frame
    Instance.new("UICorner", topLine).CornerRadius = UDim.new(1, 0)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -70, 0, 28)
    title.Position = UDim2.fromOffset(22, 17)
    title.BackgroundTransparency = 1
    title.Text = "S A C R E D"
    title.TextColor3 = Color3.fromRGB(246, 235, 255)
    title.Font = Enum.Font.GothamBlack
    title.TextSize = 19
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = frame

    local subtitle = Instance.new("TextLabel")
    subtitle.Size = UDim2.new(1, -44, 0, 18)
    subtitle.Position = UDim2.fromOffset(22, 39)
    subtitle.BackgroundTransparency = 1
    subtitle.Text = "SELECT YOUR GAME PROFILE"
    subtitle.TextColor3 = Color3.fromRGB(166, 145, 190)
    subtitle.Font = Enum.Font.GothamMedium
    subtitle.TextSize = 9
    subtitle.TextXAlignment = Enum.TextXAlignment.Left
    subtitle.Parent = frame

    local close = Instance.new("TextButton")
    close.Name = "Close"
    close.Size = UDim2.fromOffset(26, 26)
    close.Position = UDim2.new(1, -39, 0, 16)
    close.BackgroundColor3 = Color3.fromRGB(35, 23, 53)
    close.BorderSizePixel = 0
    close.Text = "×"
    close.TextColor3 = Color3.fromRGB(220, 205, 235)
    close.Font = Enum.Font.GothamBold
    close.TextSize = 18
    close.Parent = frame
    Instance.new("UICorner", close).CornerRadius = UDim.new(0, 8)

    local selected = nil
    local function makeChoice(y, mode, heading, description, tag, accent)
        local button = Instance.new("TextButton")
        button.Name = mode .. "Choice"
        button.Size = UDim2.new(1, -42, 0, 76)
        button.Position = UDim2.fromOffset(21, y)
        button.BackgroundColor3 = Color3.fromRGB(27, 19, 43)
        button.BorderSizePixel = 0
        button.AutoButtonColor = false
        button.Text = ""
        button.Parent = frame
        Instance.new("UICorner", button).CornerRadius = UDim.new(0, 12)

        local outline = Instance.new("UIStroke")
        outline.Color = accent
        outline.Thickness = 1
        outline.Transparency = 0.48
        outline.Parent = button

        local rail = Instance.new("Frame")
        rail.Size = UDim2.new(0, 3, 1, -22)
        rail.Position = UDim2.fromOffset(11, 11)
        rail.BackgroundColor3 = accent
        rail.BorderSizePixel = 0
        rail.Parent = button
        Instance.new("UICorner", rail).CornerRadius = UDim.new(1, 0)

        local headingLabel = Instance.new("TextLabel")
        headingLabel.Size = UDim2.new(1, -92, 0, 22)
        headingLabel.Position = UDim2.fromOffset(25, 13)
        headingLabel.BackgroundTransparency = 1
        headingLabel.Text = heading
        headingLabel.TextColor3 = Color3.fromRGB(249, 245, 255)
        headingLabel.Font = Enum.Font.GothamBold
        headingLabel.TextSize = 12
        headingLabel.TextXAlignment = Enum.TextXAlignment.Left
        headingLabel.Parent = button

        local descriptionLabel = Instance.new("TextLabel")
        descriptionLabel.Size = UDim2.new(1, -80, 0, 18)
        descriptionLabel.Position = UDim2.fromOffset(25, 38)
        descriptionLabel.BackgroundTransparency = 1
        descriptionLabel.Text = description
        descriptionLabel.TextColor3 = Color3.fromRGB(174, 160, 193)
        descriptionLabel.Font = Enum.Font.Gotham
        descriptionLabel.TextSize = 9
        descriptionLabel.TextXAlignment = Enum.TextXAlignment.Left
        descriptionLabel.Parent = button

        local tagLabel = Instance.new("TextLabel")
        tagLabel.AnchorPoint = Vector2.new(1, 0.5)
        tagLabel.Size = UDim2.fromOffset(62, 20)
        tagLabel.Position = UDim2.new(1, -13, 0.5, 0)
        tagLabel.BackgroundColor3 = accent
        tagLabel.BackgroundTransparency = 0.82
        tagLabel.BorderSizePixel = 0
        tagLabel.Text = tag
        tagLabel.TextColor3 = Color3.fromRGB(230, 215, 255)
        tagLabel.Font = Enum.Font.GothamBold
        tagLabel.TextSize = 8
        tagLabel.Parent = button
        Instance.new("UICorner", tagLabel).CornerRadius = UDim.new(0, 6)

        button.MouseEnter:Connect(function()
            TweenService:Create(button, TweenInfo.new(0.12), {BackgroundColor3 = Color3.fromRGB(39, 26, 59)}):Play()
            TweenService:Create(outline, TweenInfo.new(0.12), {Transparency = 0.05, Thickness = 1.5}):Play()
        end)
        button.MouseLeave:Connect(function()
            TweenService:Create(button, TweenInfo.new(0.12), {BackgroundColor3 = Color3.fromRGB(27, 19, 43)}):Play()
            TweenService:Create(outline, TweenInfo.new(0.12), {Transparency = 0.48, Thickness = 1}):Play()
        end)
        button.Activated:Connect(function()
            if selected then return end
            selected = mode
            button.Text = ""
            TweenService:Create(button, TweenInfo.new(0.1), {BackgroundColor3 = Color3.fromRGB(51, 31, 76)}):Play()
            task.delay(0.12, function()
                if gui.Parent then gui:Destroy() end
            end)
        end)
    end

    makeChoice(78, "ARSENAL", "ARSENAL  /  UNIVERSAL", "General SACRED profile and tools", "UNIVERSAL", Color3.fromRGB(160, 95, 255))
    makeChoice(164, "THROW_EGG", "THROW EGG INTO SPACE", "Egg progression, pets, trails and upgrades", "GAME MODE", Color3.fromRGB(80, 205, 255))

    local footer = Instance.new("TextLabel")
    footer.Size = UDim2.new(1, -42, 0, 16)
    footer.Position = UDim2.new(0, 21, 1, -24)
    footer.BackgroundTransparency = 1
    footer.Text = "SACRED  •  PROFILE SELECTOR"
    footer.TextColor3 = Color3.fromRGB(112, 99, 132)
    footer.Font = Enum.Font.GothamMedium
    footer.TextSize = 8
    footer.Parent = frame

    close.Activated:Connect(function()
        selected = nil
        gui:Destroy()
    end)

    repeat task.wait() until selected ~= nil or not gui.Parent
    return selected
end

local GAME_MODE = selectGameMode()
if not GAME_MODE then return end


local SCRIPT_VERSION = "v.3.6.2"
local CONFIG_FILE = "SACRED_Config_v3_6_2.json"

local c_bg = Color3.fromRGB(10, 7, 22)
local c_tab = Color3.fromRGB(22, 14, 42)
local c_purple = Color3.fromRGB(151, 55, 255)
local c_lblue = Color3.fromRGB(220, 183, 255)
local c_lpurple = Color3.fromRGB(91, 35, 175)
local c_text = Color3.fromRGB(248, 243, 255)
local c_blue = Color3.fromRGB(180, 75, 255)
local c_gold = Color3.fromRGB(255, 205, 255)

local activeTweens = {}
local connections = {}

local function trackConn(conn)
    table.insert(connections, conn)
    return conn
end

-- Speedhack and JumpHack default strictly OFF
local defaultConfig = {
    espEnabled = false,
    espHealthEnabled = true,
    espWeaponEnabled = true,
    teamColorESP = true,
    espMaxDist = 350,

    aimbotEnabled = false,
    aimbotMode = "MobileToggle",
    aimbotPartMode = "Head",
    stickyLockEnabled = true,
    aimbotVisibleOnly = true,
    aimbotSmooth = 50,
    aimbotFOV = 150,

    triggerbotEnabled = false,
    triggerDelayMs = 60,

    noRecoilEnabled = false,
    noSpreadEnabled = false,
    rapidFireEnabled = false,

    hitboxEnabled = false,
    hitboxSize = 2,

    customCrosshair = false,
    hitmarkerEnabled = true,
    killSoundEnabled = true,

    speedEnabled = false,
    walkSpeed = 24,
    jumpEnabled = false,
    jumpPower = 65,
    infJumpEnabled = false,
    antiAfkEnabled = false,
    eggAutoThrow = false,
    eggEquipBest = false,
    eggTrain = false,
    eggUpgradeAll = false
}

local cfg = {}
for k, v in pairs(defaultConfig) do cfg[k] = v end

local function loadConfig()
    if type(isfile) == "function" and type(readfile) == "function" then
        local ok, exists = pcall(isfile, CONFIG_FILE)
        if ok and exists then
            local okRead, raw = pcall(readfile, CONFIG_FILE)
            if okRead and raw then
                local okDec, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
                if okDec and type(decoded) == "table" then
                    for k, v in pairs(decoded) do
                        if defaultConfig[k] ~= nil and type(v) == type(defaultConfig[k]) then
                            cfg[k] = v
                        end
                    end
                end
            end
        end
    end
    -- Always start speedhack and jumphack OFF until user turns them ON
    cfg.speedEnabled = false
    cfg.jumpEnabled = false
end

local function saveConfig()
    if type(writefile) == "function" then
        pcall(function()
            writefile(CONFIG_FILE, HttpService:JSONEncode(cfg))
        end)
    end
end

loadConfig()
if GAME_MODE == "THROW_EGG" then
    for k, v in pairs(defaultConfig) do cfg[k] = v end
end

for _, oldName in ipairs({"XevrynXen_UI", "XevrynXen_Overlay", "SACRED_UI", "SACRED_Overlay"}) do
    local old = gui_parent:FindFirstChild(oldName)
    if old then old:Destroy() end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "SACRED_UI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 1002
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

pcall(function() syn.protect_gui(ScreenGui) end)
pcall(function() protect_gui(ScreenGui) end)
pcall(function() getgenv().protect_gui(ScreenGui) end)

ScreenGui.Parent = gui_parent

local OverlayGui = Instance.new("ScreenGui")
OverlayGui.Name = "SACRED_Overlay"
OverlayGui.ResetOnSpawn = false
OverlayGui.IgnoreGuiInset = true
OverlayGui.DisplayOrder = 1000
OverlayGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

pcall(function() syn.protect_gui(OverlayGui) end)
pcall(function() protect_gui(OverlayGui) end)
pcall(function() getgenv().protect_gui(OverlayGui) end)

OverlayGui.Parent = gui_parent

local function showToast(msg)
    local Toast = Instance.new("Frame")
    Toast.Size = UDim2.new(0, 230, 0, 32)
    Toast.Position = UDim2.new(0.5, -115, 0, -40)
    Toast.BackgroundColor3 = c_bg
    Toast.BackgroundTransparency = 0.15
    Toast.BorderSizePixel = 0
    Toast.ZIndex = 50
    Toast.Parent = ScreenGui
    Instance.new("UICorner", Toast).CornerRadius = UDim.new(0, 8)

    local s = Instance.new("UIStroke", Toast)
    s.Thickness = 1.5
    s.Color = c_lblue

    local t = Instance.new("TextLabel")
    t.Size = UDim2.new(1, -12, 1, 0)
    t.Position = UDim2.new(0, 6, 0, 0)
    t.BackgroundTransparency = 1
    t.Font = Enum.Font.GothamBold
    t.TextSize = 11
    t.TextColor3 = c_text
    t.Text = msg
    t.ZIndex = 51
    t.Parent = Toast

    TweenService:Create(Toast, TweenInfo.new(0.25, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {Position = UDim2.new(0.5, -115, 0, 14)}):Play()
    task.delay(2.6, function()
        if Toast and Toast.Parent then
            local out = TweenService:Create(Toast, TweenInfo.new(0.25), {Position = UDim2.new(0.5, -115, 0, -40)})
            out:Play()
            out.Completed:Wait()
            if Toast then Toast:Destroy() end
        end
    end)
end

local function spinStroke(stroke, speed)
    local g = Instance.new("UIGradient", stroke)
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.00, c_blue),
        ColorSequenceKeypoint.new(0.35, c_blue),
        ColorSequenceKeypoint.new(0.50, c_lpurple),
        ColorSequenceKeypoint.new(0.65, c_purple),
        ColorSequenceKeypoint.new(1.00, c_purple)
    })
    local tw = TweenService:Create(g, TweenInfo.new(speed, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1, false, 0), {Rotation = 360})
    tw:Play()
    table.insert(activeTweens, tw)
end

local function clampToScreen(guiObj, targetX, targetY)
    local cam = Workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
    local sz = guiObj.AbsoluteSize
    local maxX = math.max(0, vp.X - sz.X)
    local maxY = math.max(0, vp.Y - sz.Y)
    return math.clamp(targetX, 0, maxX), math.clamp(targetY, 0, maxY)
end

local activeSlider = nil
local dragStates = {}

local function sameTouch(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local okA, idA = pcall(function() return a.TouchId end)
    local okB, idB = pcall(function() return b.TouchId end)
    return okA and okB and idA ~= nil and idA == idB
end
local activeDragState = nil

local function finishDrag(state)
    if not state or activeDragState ~= state then return end
    local wasTap = not state.moved
    state.active = false
    state.input = nil
    activeDragState = nil
    if wasTap and state.onTap then
        state.onTap()
    end
end

-- Drag only from the assigned handle. Touch tracking is tied to the exact
-- InputObject so joystick / movement touches elsewhere are never captured.
local function setupDraggable(hitTarget, moveTarget, onTapCallback)
    local state = {
        active = false,
        moved = false,
        input = nil,
        startMouse = Vector2.zero,
        startAbsPos = Vector2.zero,
        moveTarget = moveTarget,
        onTap = onTapCallback
    }
    dragStates[hitTarget] = state

    trackConn(hitTarget.InputBegan:Connect(function(input)
        if activeSlider or activeDragState then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        state.active = true
        state.moved = false
        state.input = input
        state.startMouse = Vector2.new(input.Position.X, input.Position.Y)
        state.startAbsPos = moveTarget.AbsolutePosition
        activeDragState = state

    end))
end

trackConn(UserInputService.InputChanged:Connect(function(input)
    local slider = activeSlider
    if slider then
        if slider.inputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement then
            slider.update(input.Position)
            return
        elseif slider.inputType == Enum.UserInputType.Touch and input.UserInputType == Enum.UserInputType.Touch and sameTouch(input, slider.input) then
            slider.update(input.Position)
            return
        end
    end

    local st = activeDragState
    if not st or not st.active then return end
    if st.input and st.input.UserInputType == Enum.UserInputType.Touch then
        if input.UserInputType ~= Enum.UserInputType.Touch or not sameTouch(input, st.input) then return end
    elseif input.UserInputType ~= Enum.UserInputType.MouseMovement then
        return
    end

    local cur = Vector2.new(input.Position.X, input.Position.Y)
    local delta = cur - st.startMouse
    if delta.Magnitude >= 8 then
        st.moved = true
    end
    if st.moved and st.moveTarget and st.moveTarget.Parent then
        local nx, ny = clampToScreen(st.moveTarget, st.startAbsPos.X + delta.X, st.startAbsPos.Y + delta.Y)
        st.moveTarget.Position = UDim2.new(0, nx, 0, ny)
    end
end))

local function finishSlider(expectedInput)
    local slider = activeSlider
    if not slider then return end
    if expectedInput and slider.input ~= expectedInput then return end
    activeSlider = nil
    saveConfig()
end

local function finishTouchInput(input)
    if not input or input.UserInputType ~= Enum.UserInputType.Touch then return end
    local slider = activeSlider
    if slider and slider.inputType == Enum.UserInputType.Touch and sameTouch(input, slider.input) then
        finishSlider(slider.input)
    end
    local st = activeDragState
    if st and st.input and st.input.UserInputType == Enum.UserInputType.Touch and sameTouch(input, st.input) then
        finishDrag(st)
    end
end

trackConn(UserInputService.TouchEnded:Connect(finishTouchInput))

trackConn(UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch then
        finishTouchInput(input)
    elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
        finishSlider(input)
        local st = activeDragState
        if st and st.input and st.input.UserInputType == Enum.UserInputType.MouseButton1 then
            finishDrag(st)
        end
    end
end))

-- FIX #2: Safety net for stuck drag/slider locks. If the engine never delivers the
-- "end" event (touch cancelled, app backgrounded...) activeDragState/activeSlider
-- stayed set forever and every later tap on the icon/aim button was ignored.
do
    local function inputEnded(inp)
        if not inp then return false end
        local ok, state = pcall(function() return inp.UserInputState end)
        return ok and (state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel)
    end
    trackConn(RunService.Heartbeat:Connect(function()
        local st = activeDragState
        if st and inputEnded(st.input) then finishDrag(st) end
        local sl = activeSlider
        if sl and inputEnded(sl.input) then finishSlider(sl.input) end
    end))
end

local LOGO_PATHS = {
    "SacredRoblox.png",
    "assets/SacredRoblox.png",
    "images/SacredRoblox.png"
}

local logoAsset = nil
local logoLoadError = "getcustomasset is unavailable in this Delta build"
local assetLoader = nil

if type(getcustomasset) == "function" then
    assetLoader = getcustomasset
elseif type(getsynasset) == "function" then
    assetLoader = getsynasset
end

if assetLoader then
    for _, candidatePath in ipairs(LOGO_PATHS) do
        local exists = true
        if type(isfile) == "function" then
            local okFile, fileExists = pcall(isfile, candidatePath)
            exists = okFile and fileExists == true
        end
        if exists then
            local okAsset, result = pcall(assetLoader, candidatePath)
            if okAsset and type(result) == "string" and result ~= "" then
                logoAsset = result
                break
            else
                logoLoadError = tostring(result)
            end
        else
            logoLoadError = "File not found in Delta workspace: " .. candidatePath
        end
    end
end

if not logoAsset then
    warn("[SACRED] Logo unavailable. Put SacredRoblox.png in Delta's WORKSPACE root (not /storage/emulated/0/Delta). Details: " .. logoLoadError)
end

local ToggleIcon = Instance.new("ImageButton")
ToggleIcon.Name = "SACREDToggle"
ToggleIcon.Size = UDim2.new(0, 44, 0, 44)
ToggleIcon.Position = UDim2.new(0, 14, 0, 104)
ToggleIcon.BackgroundColor3 = c_bg
ToggleIcon.BackgroundTransparency = 0.08
ToggleIcon.BorderSizePixel = 0
ToggleIcon.Image = logoAsset or ""
ToggleIcon.ImageTransparency = logoAsset and 0 or 1
ToggleIcon.ScaleType = Enum.ScaleType.Fit
ToggleIcon.AutoButtonColor = false
ToggleIcon.Visible = true
ToggleIcon.ZIndex = 20
ToggleIcon.Parent = ScreenGui
Instance.new("UICorner", ToggleIcon).CornerRadius = UDim.new(1, 0)

local IconFallback = Instance.new("TextLabel")
IconFallback.Name = "FallbackLetter"
IconFallback.Size = UDim2.fromScale(1, 1)
IconFallback.BackgroundTransparency = 1
IconFallback.Text = "S"
IconFallback.Font = Enum.Font.GothamBlack
IconFallback.TextSize = 22
IconFallback.TextColor3 = c_lblue
IconFallback.Visible = not logoAsset
IconFallback.ZIndex = 21
IconFallback.Parent = ToggleIcon

local IconStroke = Instance.new("UIStroke", ToggleIcon)
IconStroke.Thickness = 1.6
IconStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
IconStroke.Color = c_purple
IconStroke.Transparency = 0.02
spinStroke(IconStroke, 3)

local mobileAimToggleOn = false
local lockedTargetPlayer = nil

local MobileAimBtn = Instance.new("TextButton")
MobileAimBtn.Name = "MobileAimButton"
MobileAimBtn.Size = UDim2.new(0, 76, 0, 34)
MobileAimBtn.Position = UDim2.new(0.75, 0, 0.56, 0)
MobileAimBtn.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
MobileAimBtn.BackgroundTransparency = 0.2
MobileAimBtn.BorderSizePixel = 0
MobileAimBtn.Font = Enum.Font.GothamBold
MobileAimBtn.TextSize = 11
MobileAimBtn.TextColor3 = c_text
MobileAimBtn.Text = "AIM: OFF"
MobileAimBtn.AutoButtonColor = false
MobileAimBtn.Visible = false
MobileAimBtn.ZIndex = 15
MobileAimBtn.Parent = ScreenGui
Instance.new("UICorner", MobileAimBtn).CornerRadius = UDim.new(0, 8)

local MobileAimStroke = Instance.new("UIStroke", MobileAimBtn)
MobileAimStroke.Thickness = 2
MobileAimStroke.Color = c_lpurple

local function syncMobileAimBtn()
    MobileAimBtn.Visible = GAME_MODE == "ARSENAL" and cfg.aimbotEnabled and (cfg.aimbotMode == "MobileToggle")
    MobileAimBtn.Text = mobileAimToggleOn and "AIM: ON" or "AIM: OFF"
    MobileAimBtn.TextColor3 = mobileAimToggleOn and c_lblue or c_text
    MobileAimStroke.Color = mobileAimToggleOn and c_lblue or c_lpurple
    if not mobileAimToggleOn and cfg.aimbotMode == "MobileToggle" then
        lockedTargetPlayer = nil
    end
end

setupDraggable(MobileAimBtn, MobileAimBtn, function()
    mobileAimToggleOn = not mobileAimToggleOn
    syncMobileAimBtn()
end)

local OPEN_SIZE = UDim2.new(0, 292, 0, 332)
local MIN_SIZE = UDim2.new(0, 292, 0, 40)

local MainFrame = Instance.new("Frame")
MainFrame.Name = "SACREDMain"
MainFrame.Size = OPEN_SIZE
MainFrame.Position = UDim2.new(0.5, -146, 0.5, -166)
MainFrame.BackgroundColor3 = c_bg
MainFrame.BackgroundTransparency = 0.08
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Visible = false
MainFrame.ZIndex = 10
MainFrame.Parent = ScreenGui
Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 13)

local MainStroke = Instance.new("UIStroke", MainFrame)
MainStroke.Thickness = 2
MainStroke.Transparency = 0.05
spinStroke(MainStroke, 4)

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 40)
Header.BackgroundColor3 = c_tab
Header.BackgroundTransparency = 0.04
Header.BorderSizePixel = 0
Header.ZIndex = 11
Header.Parent = MainFrame
local HeaderGradient = Instance.new("UIGradient")
HeaderGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(35, 17, 65)),
    ColorSequenceKeypoint.new(0.55, Color3.fromRGB(22, 12, 42)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(48, 16, 78))
})
HeaderGradient.Rotation = 0
HeaderGradient.Parent = Header

local Title = Instance.new("TextLabel")
Title.Text = (GAME_MODE == "THROW_EGG" and "SACRED  //  THROW EGG INTO SPACE" or "SACRED ROBLOX  //  " .. SCRIPT_VERSION)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 11
Title.Position = UDim2.new(0, 39, 0, 0)
Title.Size = UDim2.new(1, -103, 1, 0)
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.BackgroundTransparency = 1
Title.TextColor3 = c_lblue
Title.ZIndex = 12
Title.Parent = Header

local HeaderLogo = Instance.new("ImageLabel")
HeaderLogo.Name = "SacredHeaderLogo"
HeaderLogo.Size = UDim2.new(0, 24, 0, 24)
HeaderLogo.Position = UDim2.new(0, 8, 0, 8)
HeaderLogo.BackgroundTransparency = 1
HeaderLogo.Image = logoAsset or ""
HeaderLogo.ImageTransparency = logoAsset and 0 or 1
HeaderLogo.ScaleType = Enum.ScaleType.Fit
HeaderLogo.ZIndex = 13
HeaderLogo.Parent = Header

local HeaderFallback = Instance.new("TextLabel")
HeaderFallback.Size = UDim2.fromScale(1, 1)
HeaderFallback.BackgroundTransparency = 1
HeaderFallback.Text = "S"
HeaderFallback.Font = Enum.Font.GothamBlack
HeaderFallback.TextSize = 15
HeaderFallback.TextColor3 = c_lblue
HeaderFallback.Visible = not logoAsset
HeaderFallback.ZIndex = 14
HeaderFallback.Parent = HeaderLogo

local MinBtn = Instance.new("TextButton")
MinBtn.Text = "−"
MinBtn.Font = Enum.Font.GothamBold
MinBtn.TextSize = 16
MinBtn.TextColor3 = c_text
MinBtn.Size = UDim2.new(0, 30, 0, 30)
MinBtn.Position = UDim2.new(1, -64, 0, 6)
MinBtn.BackgroundTransparency = 1
MinBtn.ZIndex = 12
MinBtn.Parent = Header

local CloseBtn = Instance.new("TextButton")
CloseBtn.Text = "✕"
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 13
CloseBtn.TextColor3 = c_text
CloseBtn.Size = UDim2.new(0, 30, 0, 30)
CloseBtn.Position = UDim2.new(1, -32, 0, 6)
CloseBtn.BackgroundTransparency = 1
CloseBtn.ZIndex = 12
CloseBtn.Parent = Header

local TabBar = Instance.new("Frame")
TabBar.Name = "SacredTabs"
TabBar.Size = UDim2.new(1, -14, 0, 29)
TabBar.Position = UDim2.new(0, 7, 0, 44)
TabBar.BackgroundTransparency = 1
TabBar.ZIndex = 12
TabBar.Parent = MainFrame

local TabLayout = Instance.new("UIListLayout")
TabLayout.FillDirection = Enum.FillDirection.Horizontal
TabLayout.SortOrder = Enum.SortOrder.LayoutOrder
TabLayout.Padding = UDim.new(0, 4)
TabLayout.Parent = TabBar

local PageHolder = Instance.new("Frame")
PageHolder.Name = "PageHolder"
PageHolder.Size = UDim2.new(1, -14, 1, -80)
PageHolder.Position = UDim2.new(0, 7, 0, 76)
PageHolder.BackgroundTransparency = 1
PageHolder.ClipsDescendants = true
PageHolder.ZIndex = 11
PageHolder.Parent = MainFrame

local Pages = {}
local TabButtons = {}
local function createPage(name)
    local page = Instance.new("ScrollingFrame")
    page.Name = name .. "Page"
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = c_lblue
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.Visible = false
    page.ZIndex = 11
    page.Parent = PageHolder
    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 5)
    layout.Parent = page
    Pages[name] = page
    return page
end

local VisualPage, AimPage, WeaponPage, PlayerPage, GamePage
local AccountPage = createPage("ACCOUNT")
local tabNames
if GAME_MODE == "THROW_EGG" then
    GamePage = createPage("GAME")
    tabNames = {"GAME", "ACCOUNT"}
else
    VisualPage = createPage("VISUAL")
    AimPage = createPage("AIM")
    WeaponPage = createPage("WEAPON")
    PlayerPage = createPage("PLAYER")
    tabNames = {"VISUAL", "AIM", "WEAPON", "PLAYER", "ACCOUNT"}
end

local function selectTab(name)
    for pageName, page in pairs(Pages) do
        page.Visible = pageName == name
    end
    for tabName, button in pairs(TabButtons) do
        button.BackgroundColor3 = tabName == name and c_purple or Color3.fromRGB(25, 22, 25)
        button.TextColor3 = tabName == name and Color3.fromRGB(255,255,255) or c_text
    end
end

for i, name in ipairs(tabNames) do
    local button = Instance.new("TextButton")
    button.Name = name .. "Tab"
    button.LayoutOrder = i
    button.Size = UDim2.new(1 / #tabNames, -4, 1, 0)
    button.BackgroundColor3 = Color3.fromRGB(25, 22, 25)
    button.BorderSizePixel = 0
    button.Font = Enum.Font.GothamBold
    button.TextSize = 9
    button.Text = name
    button.TextColor3 = c_text
    button.AutoButtonColor = false
    button.ZIndex = 13
    button.Parent = TabBar
    Instance.new("UICorner", button).CornerRadius = UDim.new(0, 8)
    TabButtons[name] = button
    trackConn(button.MouseButton1Click:Connect(function() selectTab(name) end))
end
selectTab(tabNames[1])

setupDraggable(Header, MainFrame, nil)

local isMinimized = false
local function setMinimized(min)
    isMinimized = min
    TweenService:Create(MainFrame, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {Size = min and MIN_SIZE or OPEN_SIZE}):Play()
    MinBtn.Text = min and "+" or "−"
    TabBar.Visible = not min
    PageHolder.Visible = not min
end

trackConn(MinBtn.MouseButton1Click:Connect(function()
    setMinimized(not isMinimized)
end))

setupDraggable(ToggleIcon, ToggleIcon, function()
    local nextVis = not MainFrame.Visible
    MainFrame.Visible = nextVis
    ToggleIcon.Visible = true
    if nextVis then
        if isMinimized then setMinimized(false) end
        local nx, ny = clampToScreen(MainFrame, MainFrame.AbsolutePosition.X, MainFrame.AbsolutePosition.Y)
        MainFrame.Position = UDim2.new(0, nx, 0, ny)
    end
end)

local uiSetters = {}

local function createSectionHeader(parent, text)
    local Lbl = Instance.new("TextLabel")
    Lbl.Size = UDim2.new(1, -6, 0, 18)
    Lbl.BackgroundTransparency = 1
    Lbl.Font = Enum.Font.GothamBold
    Lbl.TextSize = 11
    Lbl.TextXAlignment = Enum.TextXAlignment.Left
    Lbl.TextColor3 = c_lpurple
    Lbl.Text = "  " .. string.upper(text)
    Lbl.ZIndex = 12
    Lbl.Parent = parent
end



local function makeAccountInfoRow(parent, titleText, initialText)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 42)
    row.BackgroundColor3 = c_tab
    row.BackgroundTransparency = 0.08
    row.BorderSizePixel = 0
    row.ZIndex = 12
    row.Parent = parent
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)
    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(10, 3)
    title.Size = UDim2.new(1, -20, 0, 15)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 9
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = c_lblue
    title.Text = titleText
    title.ZIndex = 13
    title.Parent = row
    local value = Instance.new("TextLabel")
    value.Name = "Value"
    value.BackgroundTransparency = 1
    value.Position = UDim2.fromOffset(10, 18)
    value.Size = UDim2.new(1, -20, 0, 19)
    value.Font = Enum.Font.Gotham
    value.TextSize = 11
    value.TextXAlignment = Enum.TextXAlignment.Left
    value.TextColor3 = c_text
    value.Text = initialText
    value.TextTruncate = Enum.TextTruncate.AtEnd
    value.ZIndex = 13
    value.Parent = row
    return value
end

local function formatKeyExpiry(details)
    if details and details.expiresAt == nil then return "Never expires" end
    local seconds = tonumber(details and details.remainingSeconds)
    if seconds == nil then return "Unavailable — refresh status" end
    if seconds <= 0 then return "EXPIRED" end
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    return string.format("%dd %02dh %02dm %02ds remaining", days, hours, minutes, secs)
end

createSectionHeader(AccountPage, "LICENSE / KEY DETAILS")
local keyStatusValue = makeAccountInfoRow(AccountPage, "STATUS", "Checking...")
local keyExpiryValue = makeAccountInfoRow(AccountPage, "TIME LEFT", formatKeyExpiry(keyDetails))
local keyDateValue = makeAccountInfoRow(AccountPage, "EXPIRES AT (UTC)", tostring(keyDetails.expiresAt or "Never"))
local keyLabelValue = makeAccountInfoRow(AccountPage, "LICENSE", tostring(keyDetails.label or "SACRED ROBLOX"))

local keyRefresh = Instance.new("TextButton")
keyRefresh.Size = UDim2.new(1, -6, 0, 34)
keyRefresh.BackgroundColor3 = c_purple
keyRefresh.BorderSizePixel = 0
keyRefresh.Text = "REFRESH KEY STATUS"
keyRefresh.TextColor3 = Color3.new(1, 1, 1)
keyRefresh.Font = Enum.Font.GothamBold
keyRefresh.TextSize = 11
keyRefresh.ZIndex = 12
keyRefresh.Parent = AccountPage
Instance.new("UICorner", keyRefresh).CornerRadius = UDim.new(0, 8)

local function updateAccountDetails(details)
    keyDetails = details or keyDetails or {}
    keyStatusValue.Text = "ACTIVE"
    keyStatusValue.TextColor3 = Color3.fromRGB(120, 235, 160)
    keyExpiryValue.Text = formatKeyExpiry(keyDetails)
    keyDateValue.Text = tostring(keyDetails.expiresAt or "Never")
    keyLabelValue.Text = tostring(keyDetails.label or "SACRED ROBLOX")
end

local function refreshAccountStatus()
    if not activeKey then
        keyStatusValue.Text = "KEY NOT AVAILABLE"
        keyStatusValue.TextColor3 = Color3.fromRGB(255, 130, 150)
        return
    end
    keyRefresh.Active = false
    keyRefresh.Text = "CHECKING..."
    local valid, result = fetchSacredKeyStatus(activeKey)
    if valid then
        updateAccountDetails(result)
    else
        keyStatusValue.Text = tostring(result)
        keyStatusValue.TextColor3 = Color3.fromRGB(255, 130, 150)
        if result == "Key expired" or result == "Key revoked" or result == "Device limit reached" then
            keyExpiryValue.Text = "No longer valid"
        end
    end
    keyRefresh.Text = "REFRESH KEY STATUS"
    keyRefresh.Active = true
end

trackConn(keyRefresh.Activated:Connect(refreshAccountStatus))
updateAccountDetails(keyDetails)
task.spawn(function()
    while ScreenGui.Parent do
        refreshAccountStatus()
        task.wait(60)
    end
end)


local function createToggle(parent, key, name, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(1, -6, 0, 34)
    Frame.BackgroundColor3 = c_tab
    Frame.BackgroundTransparency = 0.08
    Frame.BorderSizePixel = 0
    Frame.ZIndex = 12
    Frame.Parent = parent
    Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 9)

    local Label = Instance.new("TextLabel")
    Label.Text = name
    Label.Font = Enum.Font.Gotham
    Label.TextSize = 12
    Label.TextColor3 = c_text
    Label.Position = UDim2.new(0, 10, 0, 0)
    Label.Size = UDim2.new(0.72, 0, 1, 0)
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.BackgroundTransparency = 1
    Label.ZIndex = 13
    Label.Parent = Frame

    local SwitchBtn = Instance.new("TextButton")
    SwitchBtn.Size = UDim2.new(0, 38, 0, 20)
    SwitchBtn.Position = UDim2.new(1, -46, 0.5, -10)
    SwitchBtn.BackgroundColor3 = cfg[key] and c_purple or Color3.fromRGB(30, 30, 40)
    SwitchBtn.BorderSizePixel = 0
    SwitchBtn.Text = ""
    SwitchBtn.ZIndex = 13
    SwitchBtn.Parent = Frame
    Instance.new("UICorner", SwitchBtn).CornerRadius = UDim.new(1, 0)

    local Circle = Instance.new("Frame")
    Circle.Size = UDim2.new(0, 16, 0, 16)
    Circle.Position = cfg[key] and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
    Circle.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    Circle.BorderSizePixel = 0
    Circle.ZIndex = 14
    Circle.Parent = SwitchBtn
    Instance.new("UICorner", Circle).CornerRadius = UDim.new(1, 0)

    local function applyVisual(state, instant)
        local targetPos = state and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
        local targetColor = state and c_purple or Color3.fromRGB(35, 29, 32)
        if instant then
            Circle.Position = targetPos
            SwitchBtn.BackgroundColor3 = targetColor
        else
            TweenService:Create(Circle, TweenInfo.new(0.15), {Position = targetPos}):Play()
            TweenService:Create(SwitchBtn, TweenInfo.new(0.15), {BackgroundColor3 = targetColor}):Play()
        end
    end

    uiSetters[key] = function(val)
        cfg[key] = val
        applyVisual(val, true)
        if callback then callback(val) end
    end

    trackConn(SwitchBtn.MouseButton1Click:Connect(function()
        cfg[key] = not cfg[key]
        applyVisual(cfg[key], false)
        saveConfig()
        if callback then callback(cfg[key]) end
    end))
end

local function createCycleButton(parent, key, name, options, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(1, -6, 0, 34)
    Frame.BackgroundColor3 = c_tab
    Frame.BackgroundTransparency = 0.08
    Frame.BorderSizePixel = 0
    Frame.ZIndex = 12
    Frame.Parent = parent
    Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 9)

    local Label = Instance.new("TextLabel")
    Label.Text = name
    Label.Font = Enum.Font.Gotham
    Label.TextSize = 12
    Label.TextColor3 = c_text
    Label.Position = UDim2.new(0, 10, 0, 0)
    Label.Size = UDim2.new(0.5, 0, 1, 0)
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.BackgroundTransparency = 1
    Label.ZIndex = 13
    Label.Parent = Frame

    local idx = 1
    for i, opt in ipairs(options) do
        if opt == cfg[key] then idx = i break end
    end

    local Btn = Instance.new("TextButton")
    Btn.Size = UDim2.new(0, 118, 0, 22)
    Btn.Position = UDim2.new(1, -126, 0.5, -11)
    Btn.BackgroundColor3 = Color3.fromRGB(30, 30, 42)
    Btn.BorderSizePixel = 0
    Btn.Font = Enum.Font.GothamBold
    Btn.TextSize = 11
    Btn.TextColor3 = c_lblue
    Btn.Text = tostring(options[idx])
    Btn.ZIndex = 13
    Btn.Parent = Frame
    Instance.new("UICorner", Btn).CornerRadius = UDim.new(0, 6)

    uiSetters[key] = function(val)
        for i, opt in ipairs(options) do
            if opt == val then idx = i break end
        end
        cfg[key] = options[idx]
        Btn.Text = tostring(options[idx])
        if callback then callback(options[idx]) end
    end

    trackConn(Btn.MouseButton1Click:Connect(function()
        idx = (idx % #options) + 1
        cfg[key] = options[idx]
        Btn.Text = tostring(options[idx])
        saveConfig()
        if callback then callback(options[idx]) end
    end))
end

local function createSlider(parent, key, name, min, max, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(1, -6, 0, 36)
    Frame.BackgroundColor3 = c_tab
    Frame.BackgroundTransparency = 0.08
    Frame.BorderSizePixel = 0
    Frame.ZIndex = 12
    Frame.Parent = parent
    Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 9)

    local default = math.clamp(cfg[key], min, max)
    local Label = Instance.new("TextLabel")
    Label.Text = name .. ": " .. tostring(default)
    Label.Font = Enum.Font.Gotham
    Label.TextSize = 12
    Label.TextColor3 = c_text
    Label.Position = UDim2.new(0, 10, 0, 1)
    Label.Size = UDim2.new(1, -20, 0, 16)
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.BackgroundTransparency = 1
    Label.ZIndex = 13
    Label.Parent = Frame

    local slider = Instance.new("Frame")
    slider.Size = UDim2.new(1, -20, 0, 6)
    slider.Position = UDim2.new(0, 10, 0, 23)
    slider.BackgroundColor3 = Color3.fromRGB(30, 30, 40)
    slider.BorderSizePixel = 0
    slider.ZIndex = 13
    slider.Parent = Frame
    Instance.new("UICorner", slider).CornerRadius = UDim.new(1, 0)

    local fill = Instance.new("Frame")
    local pct = (default - min) / (max - min)
    fill.Size = UDim2.new(pct, 0, 1, 0)
    fill.BackgroundColor3 = c_blue
    fill.BorderSizePixel = 0
    fill.ZIndex = 14
    fill.Parent = slider
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

    local function setValue(v)
        v = math.clamp(math.floor(v + 0.5), min, max)
        cfg[key] = v
        local p = (v - min) / (max - min)
        fill.Size = UDim2.new(p, 0, 1, 0)
        Label.Text = name .. ": " .. tostring(v)
        if callback then callback(v) end
    end

    uiSetters[key] = setValue

    local function update(p)
        local absPos = slider.AbsolutePosition.X
        local absSize = slider.AbsoluteSize.X
        if absSize <= 0 then return end
        local newPct = math.clamp((p.X - absPos) / absSize, 0, 1)
        setValue(min + (max - min) * newPct)
    end

    trackConn(slider.InputBegan:Connect(function(input)
        if activeSlider then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        activeSlider = {
            update = update,
            input = input,
            inputType = input.UserInputType
        }
        update(input.Position)
    end))
end

local function createActionButton(parent, name, btnText, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(1, -6, 0, 34)
    Frame.BackgroundColor3 = c_tab
    Frame.BackgroundTransparency = 0.08
    Frame.BorderSizePixel = 0
    Frame.ZIndex = 12
    Frame.Parent = parent
    Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 9)

    local Label = Instance.new("TextLabel")
    Label.Text = name
    Label.Font = Enum.Font.Gotham
    Label.TextSize = 12
    Label.TextColor3 = c_text
    Label.Position = UDim2.new(0, 10, 0, 0)
    Label.Size = UDim2.new(0.55, 0, 1, 0)
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.BackgroundTransparency = 1
    Label.ZIndex = 13
    Label.Parent = Frame

    local Btn = Instance.new("TextButton")
    Btn.Size = UDim2.new(0, 105, 0, 22)
    Btn.Position = UDim2.new(1, -113, 0.5, -11)
    Btn.BackgroundColor3 = Color3.fromRGB(35, 25, 48)
    Btn.BorderSizePixel = 0
    Btn.Font = Enum.Font.GothamBold
    Btn.TextSize = 11
    Btn.TextColor3 = c_lpurple
    Btn.Text = btnText
    Btn.ZIndex = 13
    Btn.Parent = Frame
    Instance.new("UICorner", Btn).CornerRadius = UDim.new(0, 6)

    trackConn(Btn.MouseButton1Click:Connect(function()
        if callback then callback() end
    end))
end

local function isEnemy(player)
    if not player or player == LocalPlayer then return false end
    local char = player.Character
    if not char then return false end

    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end

    local myTeam = LocalPlayer.Team
    local theirTeam = player.Team

    if myTeam == nil or theirTeam == nil then
        return true
    end

    if myTeam == theirTeam then return false end

    if LocalPlayer.TeamColor and player.TeamColor and LocalPlayer.TeamColor == player.TeamColor then
        return false
    end

    return true
end

local function getEnemyColor(player)
    if lockedTargetPlayer == player then
        return c_gold
    end
    if LocalPlayer and LocalPlayer.Team ~= nil and player and player.Team ~= nil and player.TeamColor then
        return player.TeamColor.Color
    end
    return c_lblue
end

local function getEquippedWeaponName(player)
    local char = player.Character
    if char then
        local tool = char:FindFirstChildOfClass("Tool")
        if tool then return tool.Name end
        local equipped = char:FindFirstChild("EquippedTool")
        if equipped and equipped:IsA("ValueBase") and tostring(equipped.Value) ~= "" then
            return tostring(equipped.Value)
        end
    end
    local status = player:FindFirstChild("Status")
    if status then
        local wep = status:FindFirstChild("Weapon")
        if wep and wep:IsA("ValueBase") and tostring(wep.Value) ~= "" then
            return tostring(wep.Value)
        end
    end
    return ""
end

-- True 3D ESP (BoxHandleAdornment + BillboardGui)
local espCache = {}
do
    local leftover = Workspace:FindFirstChild("SACRED_3D_ESP")
    if leftover then pcall(function() leftover:Destroy() end) end
end
local esp3DFolder = Instance.new("Folder")
esp3DFolder.Name = "SACRED_3D_ESP"
esp3DFolder.Parent = Workspace

local function removeESP(player)
    local d = espCache[player]
    if d then
        if d.Box3D then pcall(function() d.Box3D:Destroy() end) end
        if d.Billboard then pcall(function() d.Billboard:Destroy() end) end
        espCache[player] = nil
    end
end

local function createESP(player)
    local box3D = Instance.new("BoxHandleAdornment")
    box3D.Name = "Box3D_" .. player.Name
    box3D.AlwaysOnTop = true
    box3D.ZIndex = 5
    box3D.Size = Vector3.new(4.2, 5.8, 3.0)
    box3D.Color3 = c_lblue
    box3D.Transparency = 0.65
    box3D.Visible = false
    box3D.Parent = esp3DFolder

    local bb = Instance.new("BillboardGui")
    bb.Name = "Tag3D_" .. player.Name
    bb.AlwaysOnTop = true
    bb.Size = UDim2.new(0, 150, 0, 42)
    bb.StudsOffset = Vector3.new(0, 3.8, 0)
    bb.Enabled = false
    bb.Parent = esp3DFolder

    local nameL = Instance.new("TextLabel")
    nameL.Size = UDim2.new(1, 0, 0, 14)
    nameL.Position = UDim2.new(0, 0, 0, 0)
    nameL.BackgroundTransparency = 1
    nameL.Font = Enum.Font.GothamBold
    nameL.TextSize = 11
    nameL.TextColor3 = c_text
    nameL.TextStrokeTransparency = 0
    nameL.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    nameL.Text = player.Name
    nameL.Parent = bb

    local hpBarBg = Instance.new("Frame")
    hpBarBg.Size = UDim2.new(0.76, 0, 0, 5)
    hpBarBg.Position = UDim2.new(0.12, 0, 0, 15)
    hpBarBg.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
    hpBarBg.BackgroundTransparency = 0.2
    hpBarBg.BorderSizePixel = 0
    hpBarBg.Parent = bb

    local hpBarFill = Instance.new("Frame")
    hpBarFill.Size = UDim2.new(1, 0, 1, 0)
    hpBarFill.BackgroundColor3 = Color3.fromRGB(70, 225, 110)
    hpBarFill.BorderSizePixel = 0
    hpBarFill.Parent = hpBarBg

    local infoL = Instance.new("TextLabel")
    infoL.Size = UDim2.new(1, 0, 0, 13)
    infoL.Position = UDim2.new(0, 0, 0, 22)
    infoL.BackgroundTransparency = 1
    infoL.Font = Enum.Font.Gotham
    infoL.TextSize = 10
    infoL.TextColor3 = c_lblue
    infoL.TextStrokeTransparency = 0
    infoL.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    infoL.Text = "100HP | 0m"
    infoL.Parent = bb

    espCache[player] = {
        Box3D = box3D,
        Billboard = bb,
        NameLabel = nameL,
        HpBarBg = hpBarBg,
        HpBarFill = hpBarFill,
        InfoLabel = infoL
    }
end

local function hidePlayerESP(d)
    if not d then return end
    if d.Box3D then
        d.Box3D.Visible = false
        d.Box3D.Adornee = nil
    end
    if d.Billboard then
        d.Billboard.Enabled = false
        d.Billboard.Adornee = nil
    end
end

local espAccum = 0
local function updateESP3D(dt)
    espAccum = espAccum + dt
    if espAccum < 0.03 then return end
    espAccum = 0

    if not cfg.espEnabled then
        if next(espCache) then
            for p in pairs(espCache) do removeESP(p) end
        end
        return
    end

    local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

    for _, p in ipairs(Players:GetPlayers()) do
        if isEnemy(p) then
            local char = p.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local head = char and char:FindFirstChild("Head")

            if hum and root and head then
                if not espCache[p] then
                    createESP(p)
                end
                local d = espCache[p]

                local dist = myRoot and math.floor((myRoot.Position - root.Position).Magnitude) or 0
                if myRoot and dist > cfg.espMaxDist then
                    hidePlayerESP(d)
                else
                    local isLocked = (lockedTargetPlayer == p)
                    local col = (isLocked and c_gold) or (cfg.teamColorESP and getEnemyColor(p) or c_lblue)

                    d.Box3D.Adornee = root
                    d.Box3D.Color3 = col
                    d.Box3D.Transparency = isLocked and 0.45 or 0.68
                    d.Box3D.Visible = true

                    d.Billboard.Adornee = head
                    d.Billboard.Enabled = true

                    d.NameLabel.TextColor3 = isLocked and c_gold or c_text

                    local maxHp = math.max(hum.MaxHealth, 1)
                    local pct = math.clamp(hum.Health / maxHp, 0, 1)
                    local hpNum = math.max(0, math.floor(hum.Health + 0.5))

                    d.HpBarBg.Visible = cfg.espHealthEnabled
                    if cfg.espHealthEnabled then
                        d.HpBarFill.Size = UDim2.new(pct, 0, 1, 0)
                        d.HpBarFill.BackgroundColor3 = Color3.fromRGB(235, 65, 65):Lerp(Color3.fromRGB(70, 225, 110), pct)
                    end

                    local parts = {}
                    if cfg.espHealthEnabled then
                        table.insert(parts, tostring(hpNum) .. "HP")
                    end
                    if myRoot then
                        table.insert(parts, tostring(dist) .. "m")
                    end
                    local wepName = cfg.espWeaponEnabled and getEquippedWeaponName(p) or ""
                    if wepName ~= "" then
                        table.insert(parts, wepName)
                    end

                    d.InfoLabel.Text = table.concat(parts, " | ")
                    d.InfoLabel.TextColor3 = col
                    d.InfoLabel.Visible = (#parts > 0)
                end
            else
                hidePlayerESP(espCache[p])
            end
        elseif espCache[p] then
            removeESP(p)
        end
    end
end

trackConn(RunService.RenderStepped:Connect(updateESP3D))

-- Custom Crosshair + Hitmarker / Kill Sound
local CrosshairHolder = Instance.new("Frame")
CrosshairHolder.Name = "SACREDCrosshair"
CrosshairHolder.Size = UDim2.new(0, 24, 0, 24)
CrosshairHolder.AnchorPoint = Vector2.new(0.5, 0.5)
CrosshairHolder.Position = UDim2.new(0.5, 0, 0.5, 0)
CrosshairHolder.BackgroundTransparency = 1
CrosshairHolder.Visible = false
CrosshairHolder.ZIndex = 8
CrosshairHolder.Parent = OverlayGui

local chDot = Instance.new("Frame", CrosshairHolder)
chDot.Size = UDim2.new(0, 4, 0, 4)
chDot.AnchorPoint = Vector2.new(0.5, 0.5)
chDot.Position = UDim2.new(0.5, 0, 0.5, 0)
chDot.BackgroundColor3 = c_lblue
chDot.BorderSizePixel = 0
Instance.new("UICorner", chDot).CornerRadius = UDim.new(1, 0)

local chH = Instance.new("Frame", CrosshairHolder)
chH.Size = UDim2.new(0, 14, 0, 2)
chH.AnchorPoint = Vector2.new(0.5, 0.5)
chH.Position = UDim2.new(0.5, 0, 0.5, 0)
chH.BackgroundColor3 = c_lblue
chH.BorderSizePixel = 0

local chV = Instance.new("Frame", CrosshairHolder)
chV.Size = UDim2.new(0, 2, 0, 14)
chV.AnchorPoint = Vector2.new(0.5, 0.5)
chV.Position = UDim2.new(0.5, 0, 0.5, 0)
chV.BackgroundColor3 = c_lblue
chV.BorderSizePixel = 0

local HitmarkerFrame = Instance.new("Frame")
HitmarkerFrame.Name = "Hitmarker"
HitmarkerFrame.Size = UDim2.new(0, 22, 0, 22)
HitmarkerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
HitmarkerFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
HitmarkerFrame.BackgroundTransparency = 1
HitmarkerFrame.Visible = false
HitmarkerFrame.ZIndex = 9
HitmarkerFrame.Parent = OverlayGui

local hmLine1 = Instance.new("Frame", HitmarkerFrame)
hmLine1.Size = UDim2.new(0, 18, 0, 2)
hmLine1.AnchorPoint = Vector2.new(0.5, 0.5)
hmLine1.Position = UDim2.new(0.5, 0, 0.5, 0)
hmLine1.Rotation = 45
hmLine1.BorderSizePixel = 0

local hmLine2 = Instance.new("Frame", HitmarkerFrame)
hmLine2.Size = UDim2.new(0, 18, 0, 2)
hmLine2.AnchorPoint = Vector2.new(0.5, 0.5)
hmLine2.Position = UDim2.new(0.5, 0, 0.5, 0)
hmLine2.Rotation = -45
hmLine2.BorderSizePixel = 0

local killSound = Instance.new("Sound")
killSound.Name = "SACREDKillSound"
killSound.SoundId = "rbxassetid://4817809188"
killSound.Volume = 0.7
killSound.Parent = ScreenGui

local function triggerHitVisual(isKill)
    if cfg.hitmarkerEnabled then
        local col = isKill and Color3.fromRGB(255, 65, 65) or Color3.fromRGB(255, 255, 255)
        hmLine1.BackgroundColor3 = col
        hmLine2.BackgroundColor3 = col
        HitmarkerFrame.Visible = true
        task.delay(0.14, function()
            if HitmarkerFrame then HitmarkerFrame.Visible = false end
        end)
    end
    if isKill and cfg.killSoundEnabled then
        pcall(function()
            killSound.TimePosition = 0
            killSound:Play()
        end)
    end
end

local trackedHumanoids = {}
local function hookPlayerHealth(player)
    if player == LocalPlayer then return end
    local function onChar(char)
        local hum = char:WaitForChild("Humanoid", 5)
        if not hum or trackedHumanoids[hum] then return end
        trackedHumanoids[hum] = true
        local lastHp = hum.Health
        trackConn(hum.HealthChanged:Connect(function(newHp)
            if newHp < lastHp and isEnemy(player) then
                local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local theirRoot = char:FindFirstChild("HumanoidRootPart")
                if myRoot and theirRoot and (myRoot.Position - theirRoot.Position).Magnitude <= 500 then
                    triggerHitVisual(newHp <= 0)
                end
            end
            lastHp = newHp
        end))
    end
    if player.Character then task.spawn(onChar, player.Character) end
    trackConn(player.CharacterAdded:Connect(onChar))
end

for _, p in ipairs(Players:GetPlayers()) do hookPlayerHealth(p) end
trackConn(Players.PlayerAdded:Connect(hookPlayerHealth))

-- Aimbot + FOV
local aimbotBind = Enum.UserInputType.MouseButton2
local isBindHeld = false

local fovCircle = Instance.new("Frame")
fovCircle.Name = "FOVCircle"
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.BorderSizePixel = 0
fovCircle.Visible = false
fovCircle.ZIndex = 3
fovCircle.Parent = OverlayGui
Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)

local fovStroke = Instance.new("UIStroke", fovCircle)
fovStroke.Thickness = 1.5
fovStroke.Color = c_lpurple
fovStroke.Transparency = 0.25

local function updateFOVCircle()
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local cx, cy = cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5
    CrosshairHolder.Visible = cfg.customCrosshair
    CrosshairHolder.Position = UDim2.new(0, cx, 0, cy)
    HitmarkerFrame.Position = UDim2.new(0, cx, 0, cy)

    fovCircle.Visible = cfg.aimbotEnabled
    if not cfg.aimbotEnabled then return end
    local diameter = cfg.aimbotFOV * 2
    fovCircle.Size = UDim2.new(0, diameter, 0, diameter)
    fovCircle.Position = UDim2.new(0, cx, 0, cy)
    fovStroke.Color = lockedTargetPlayer and c_gold or c_lpurple
end

local function matchesBind(input)
    if typeof(aimbotBind) == "EnumItem" then
        if aimbotBind.EnumType == Enum.KeyCode then
            return input.KeyCode == aimbotBind
        elseif aimbotBind.EnumType == Enum.UserInputType then
            return input.UserInputType == aimbotBind
        end
    end
    return false
end

trackConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if matchesBind(input) then
        isBindHeld = true
    end
end))

trackConn(UserInputService.InputEnded:Connect(function(input)
    if matchesBind(input) then
        isBindHeld = false
        if cfg.aimbotMode == "HoldBind" then
            lockedTargetPlayer = nil
        end
    end
end))

local function isAimbotActive()
    if not cfg.aimbotEnabled then return false end
    if cfg.aimbotMode == "Always" then
        return true
    elseif cfg.aimbotMode == "MobileToggle" then
        return mobileAimToggleOn
    else
        return isBindHeld
    end
end

local function getAimPart(char)
    if not char then return nil end
    if cfg.aimbotPartMode == "Head" then
        return char:FindFirstChild("Head") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart")
    else
        return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head")
    end
end

local function isPartVisible(cam, targetPart, targetChar)
    if not cfg.aimbotVisibleOnly then return true end
    local origin = cam.CFrame.Position
    local direction = targetPart.Position - origin

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ignoreList = {}
    if LocalPlayer and LocalPlayer.Character then
        table.insert(ignoreList, LocalPlayer.Character)
    end
    if targetChar then
        table.insert(ignoreList, targetChar)
    end
    params.FilterDescendantsInstances = ignoreList

    local result = Workspace:Raycast(origin, direction, params)
    if not result then
        return true
    end
    return result.Instance:IsDescendantOf(targetChar)
end

local function getValidPartForPlayer(cam, player)
    if not isEnemy(player) then return nil end
    local char = player.Character
    local part = getAimPart(char)
    if not part then return nil end
    local sp, on = cam:WorldToViewportPoint(part.Position)
    if not on then return nil end
    local center = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
    local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
    if d <= cfg.aimbotFOV and isPartVisible(cam, part, char) then
        return part, d
    end
    return nil
end

local function getTargetEnemy()
    local cam = Workspace.CurrentCamera
    if not cam then return nil end

    if cfg.stickyLockEnabled and lockedTargetPlayer then
        local stickyPart = getValidPartForPlayer(cam, lockedTargetPlayer)
        if stickyPart then
            return stickyPart
        else
            lockedTargetPlayer = nil
        end
    end

    local closestPart, closestPlayer, shortest = nil, nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        local part, d = getValidPartForPlayer(cam, p)
        if part and d < shortest then
            shortest = d
            closestPart = part
            closestPlayer = p
        end
    end

    lockedTargetPlayer = cfg.stickyLockEnabled and closestPlayer or nil
    return closestPart
end

RunService:BindToRenderStep("SACREDAim", Enum.RenderPriority.Camera.Value + 1, function()
    updateFOVCircle()
    if not isAimbotActive() then
        lockedTargetPlayer = nil
        return
    end
    local target = getTargetEnemy()
    if not target then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local alpha = (1 - (cfg.aimbotSmooth / 100)) * 0.45
    if alpha < 0.02 then alpha = 0.02 end
    cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, target.Position), alpha)
end)

-- Triggerbot
local lastTriggerTime = 0
local isTriggerFiring = false

-- FIX #3: Never fake mouse input on a touch device. VirtualInputManager / mouse1click
-- switches Roblox to Mouse+Keyboard input mode, which hides the thumbstick/jump
-- button (character "won't walk") and produces ghost touches. Use Tool:Activate()
-- first; synthetic mouse is only used on PC.
local function fireOnce()
    local char = LocalPlayer.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
        task.wait(0.03)
        pcall(function() tool:Deactivate() end)
        return
    end

    if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
        return
    end

    if type(mouse1click) == "function" then
        pcall(mouse1click)
        return
    end
    local okVim, vim = pcall(function() return game:GetService("VirtualInputManager") end)
    if okVim and vim then
        local cam = Workspace.CurrentCamera
        local x = cam and (cam.ViewportSize.X * 0.5) or 0
        local y = cam and (cam.ViewportSize.Y * 0.5) or 0
        pcall(function()
            vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
            task.wait(0.02)
            vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
        end)
    end
end

local function checkTriggerbot()
    if not cfg.triggerbotEnabled or isTriggerFiring then return end
    local now = tick()
    if (now - lastTriggerTime) < (cfg.triggerDelayMs / 1000) then return end

    local cam = Workspace.CurrentCamera
    if not cam then return end

    local origin = cam.CFrame.Position
    local direction = cam.CFrame.LookVector * 600

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    if LocalPlayer and LocalPlayer.Character then
        params.FilterDescendantsInstances = {LocalPlayer.Character}
    end

    local result = Workspace:Raycast(origin, direction, params)
    if not result or not result.Instance then return end

    local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
    if not hitModel then return end

    local hitPlayer = Players:GetPlayerFromCharacter(hitModel)
    if hitPlayer and isEnemy(hitPlayer) then
        lastTriggerTime = now
        isTriggerFiring = true
        task.spawn(function()
            fireOnce()
            isTriggerFiring = false
        end)
    end
end

trackConn(RunService.Heartbeat:Connect(checkTriggerbot))

-- Weapon Mods
local origWeaponStats = {}
local function applyWeaponMods()
    local weaponsFolder = ReplicatedStorage:FindFirstChild("Weapons")
    if not weaponsFolder then return end

    for _, wep in ipairs(weaponsFolder:GetChildren()) do
        if not origWeaponStats[wep] then
            origWeaponStats[wep] = {}
        end
        local saved = origWeaponStats[wep]

        for _, valObj in ipairs(wep:GetDescendants()) do
            if valObj:IsA("NumberValue") or valObj:IsA("IntValue") then
                local n = string.lower(valObj.Name)
                if string.find(n, "recoil") or string.find(n, "kick") then
                    if saved[valObj] == nil then saved[valObj] = valObj.Value end
                    valObj.Value = cfg.noRecoilEnabled and 0 or saved[valObj]
                elseif string.find(n, "spread") then
                    if saved[valObj] == nil then saved[valObj] = valObj.Value end
                    valObj.Value = cfg.noSpreadEnabled and 0 or saved[valObj]
                elseif n == "firerate" or n == "firetime" or n == "cooldown" then
                    if saved[valObj] == nil then saved[valObj] = valObj.Value end
                    valObj.Value = cfg.rapidFireEnabled and math.max(0.02, saved[valObj] * 0.35) or saved[valObj]
                end
            elseif valObj:IsA("BoolValue") then
                local n = string.lower(valObj.Name)
                if n == "auto" and cfg.rapidFireEnabled then
                    if saved[valObj] == nil then saved[valObj] = valObj.Value end
                    valObj.Value = true
                elseif n == "auto" and not cfg.rapidFireEnabled and saved[valObj] ~= nil then
                    valObj.Value = saved[valObj]
                end
            end
        end
    end
end

-- Hitbox Expander
local originalSizes = {}
local originalCollide = {}
local hitboxAccum = 0

local function resetHitbox()
    for part, size in pairs(originalSizes) do
        if part and part.Parent then
            pcall(function()
                part.Size = size
                if originalCollide[part] ~= nil then
                    part.CanCollide = originalCollide[part]
                end
            end)
        end
    end
    originalSizes = {}
    originalCollide = {}
end

local function applyHitbox(dt)
    if not cfg.hitboxEnabled then
        if next(originalSizes) then resetHitbox() end
        return
    end
    hitboxAccum = hitboxAccum + dt
    if hitboxAccum < 0.1 then return end
    hitboxAccum = 0

    for _, p in ipairs(Players:GetPlayers()) do
        if isEnemy(p) then
            local char = p.Character
            if char then
                for _, part in ipairs(char:GetChildren()) do
                    if part:IsA("BasePart") and (part.Name == "Torso" or part.Name == "UpperTorso" or part.Name == "LowerTorso" or part.Name == "Head") then
                        if not originalSizes[part] then
                            originalSizes[part] = part.Size
                            originalCollide[part] = part.CanCollide
                        end
                        local orig = originalSizes[part]
                        part.Size = Vector3.new(orig.X * cfg.hitboxSize, orig.Y * cfg.hitboxSize, orig.Z * cfg.hitboxSize)
                        part.CanCollide = false
                    end
                end
            end
        end
    end
end

trackConn(RunService.Heartbeat:Connect(applyHitbox))

-- FIX #4: Enlarged enemy parts were colliding with YOUR character and blocking it
-- ("ayaw lumakad"). The Humanoid keeps flipping CanCollide back to true, so force it
-- off on Stepped, i.e. right BEFORE every physics step.
trackConn(RunService.Stepped:Connect(function()
    for part in pairs(originalSizes) do
        if part.Parent and part.CanCollide then
            part.CanCollide = false
        end
    end
end))

-- Movement & Anti-AFK (Strictly active ONLY when toggled ON)
-- FIX #5: Defaults used to be captured when the character spawned and restored
-- blindly later. If the game had WalkSpeed/JumpPower at 0 (frozen/lobby/round start)
-- at that moment, switching a hack off "restored" 0 and the character could not move.
-- Now: capture right before we first change a value, restore only what we changed.
local wasSpeedActive = false
local wasJumpActive = false
local savedHumanoidDefaults = setmetatable({}, { __mode = "k" })

local function getHumanoid()
    local char = LocalPlayer.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function getDefaults(hum)
    local d = savedHumanoidDefaults[hum]
    if not d then
        d = {}
        savedHumanoidDefaults[hum] = d
    end
    return d
end

local function restoreSpeed(hum)
    if not wasSpeedActive then return end
    wasSpeedActive = false
    local d = savedHumanoidDefaults[hum]
    if d and d.WalkSpeed ~= nil then
        hum.WalkSpeed = d.WalkSpeed
        d.WalkSpeed = nil
    end
end

local function restoreJump(hum)
    if not wasJumpActive then return end
    wasJumpActive = false
    local d = savedHumanoidDefaults[hum]
    if d and d.UseJumpPower ~= nil then
        hum.UseJumpPower = d.UseJumpPower
        if d.UseJumpPower then
            hum.JumpPower = d.JumpPower
        else
            hum.JumpHeight = d.JumpHeight
        end
        d.UseJumpPower = nil
    end
end

local function restoreMovement()
    local hum = getHumanoid()
    if hum then
        restoreSpeed(hum)
        restoreJump(hum)
    end
    wasSpeedActive = false
    wasJumpActive = false
end

local function applyMovement()
    local hum = getHumanoid()
    if not hum or hum.Health <= 0 then return end

    if cfg.speedEnabled then
        if not wasSpeedActive then
            getDefaults(hum).WalkSpeed = hum.WalkSpeed
            wasSpeedActive = true
        end
        if hum.WalkSpeed ~= cfg.walkSpeed then
            hum.WalkSpeed = cfg.walkSpeed
        end
    else
        restoreSpeed(hum)
    end

    if cfg.jumpEnabled then
        if not wasJumpActive then
            local d = getDefaults(hum)
            d.UseJumpPower = hum.UseJumpPower
            d.JumpPower = hum.JumpPower
            d.JumpHeight = hum.JumpHeight
            wasJumpActive = true
        end
        if not hum.UseJumpPower then hum.UseJumpPower = true end
        if hum.JumpPower ~= cfg.jumpPower then
            hum.JumpPower = cfg.jumpPower
        end
    else
        restoreJump(hum)
    end
end

-- New character = new Humanoid: forget "active" state so defaults are re-captured fresh.
trackConn(LocalPlayer.CharacterAdded:Connect(function()
    wasSpeedActive = false
    wasJumpActive = false
end))

trackConn(RunService.Heartbeat:Connect(applyMovement))

trackConn(UserInputService.JumpRequest:Connect(function()
    if not cfg.infJumpEnabled then return end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end))

-- Mobile-safe AFK handling: never synthesize mouse/touch input.
-- No synthetic input is sent while handling idle events.
trackConn(LocalPlayer.Idled:Connect(function()
    if cfg.antiAfkEnabled then
        showToast("Idle detected — no synthetic input sent")
    end
end))

trackConn(Players.PlayerRemoving:Connect(function(p)
    if lockedTargetPlayer == p then lockedTargetPlayer = nil end
    removeESP(p)
end))

-- Build Menu Sections
local eggRunning = {
    throw = false,
    equip = false,
    train = false,
    upgrade = false,
    trail = false,
    bench = false
}

trackConn(ScreenGui.Destroying:Connect(function()
    for key in pairs(eggRunning) do
        eggRunning[key] = false
    end
end))

if GAME_MODE == "THROW_EGG" then
    createSectionHeader(GamePage, "THROW EGG INTO SPACE")

    local function getAct()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        return remotes and remotes:FindFirstChild("Act")
    end

    local function getEggState()
        local scripts = LocalPlayer:FindFirstChild("PlayerScripts")
        local tossClient = scripts and scripts:FindFirstChild("TossClient")
        local stateModule = tossClient and tossClient:FindFirstChild("State")
        if not stateModule then return nil end
        local ok, state = pcall(require, stateModule)
        return ok and state or nil
    end

    local function startManagedLoop(key, interval, callback)
        if eggRunning[key] then return end
        eggRunning[key] = true
        task.spawn(function()
            while eggRunning[key] do
                local ok, err = pcall(callback)
                if not ok then
                    warn("[SACRED Egg] " .. tostring(err))
                end
                task.wait(interval)
            end
        end)
    end

    createToggle(GamePage, "eggAutoThrow", "Auto Throw", function(enabled)
        eggRunning.throw = false
        if not enabled then return end
        startManagedLoop("throw", 1, function()
            local act = getAct()
            local character = LocalPlayer.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if not act or not root then return end
            act:FireServer("start", root.CFrame * CFrame.Angles(math.pi, -1.4288990497589, -math.pi))
            task.wait(0.1)
            if eggRunning.throw then
                act:FireServer("throw", {t = 99, frame = 1, lucky = true})
            end
        end)
    end)

    createToggle(GamePage, "eggEquipBest", "Equip Best", function(enabled)
        eggRunning.equip = false
        if not enabled then return end
        startManagedLoop("equip", 2, function()
            local act = getAct()
            if act then act:FireServer("equipBest") end
        end)
    end)

    createToggle(GamePage, "eggTrain", "x2 Train", function(enabled)
        eggRunning.train = false
        if not enabled then return end
        startManagedLoop("train", 0.2, function()
            local act = getAct()
            local bubble = LocalPlayer:GetAttribute("CurlBubble")
            if act and type(bubble) == "number" and bubble > 0 then
                act:FireServer("curlBoost", bubble)
            end
        end)
    end)

    local function upgradeEggGame(target)
        local act = getAct()
        if not act then return end

        local state = getEggState()
        local data = state and state.data
        if data then
            local shared = ReplicatedStorage:FindFirstChild("Shared")
            local trailsModule = shared and shared:FindFirstChild("Trails")
            if (not target or target == "trail") and trailsModule then
                local ok, trails = pcall(require, trailsModule)
                if ok and trails and type(trails.nextToBuy) == "function" then
                    local nextTrail = trails.nextToBuy(data)
                    if nextTrail then
                        act:FireServer("trail", {id = nextTrail.id})
                    end
                end
            end

            local configModule = shared and shared:FindFirstChild("Config")
            if configModule then
                local ok, config = pcall(require, configModule)
                if ok and config then
                    if not target or target == "bench" then
                        local tier = config.benchTier(data)
                        local nextBench = config.Benches[tier + 1]
                        if nextBench and (data.Cash or 0) >= nextBench.cost then
                            act:FireServer("upgrade", "Bench")
                        end
                    end
                end
            end
        end
    end

    createToggle(GamePage, "eggUpgradeAll", "Upgrade All", function(enabled)
        eggRunning.upgrade = false
        if not enabled then return end
        startManagedLoop("upgrade", 1, upgradeEggGame)
    end)

    createToggle(GamePage, "eggBuyTrails", "Buy Trails", function(enabled)
        eggRunning.trail = false
        if enabled then startManagedLoop("trail", 2, function() upgradeEggGame("trail") end) end
    end)

    createToggle(GamePage, "eggUpgradeBench", "Upgrade Bench", function(enabled)
        eggRunning.bench = false
        if enabled then startManagedLoop("bench", 2, function() upgradeEggGame("bench") end) end
    end)

    createActionButton(GamePage, "Sell All Pets", "SELL ALL", function()
        local act = getAct()
        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local map = Workspace:FindFirstChild("Map")
        local hub = map and map:FindFirstChild("Hub")
        local kiosks = hub and hub:FindFirstChild("Kiosks")
        local sell = kiosks and kiosks:FindFirstChild("Sell")
        local zone = sell and sell:FindFirstChild("Zone")
        if not act or not root or not zone then
            showToast("Sell area or remote unavailable")
            return
        end

        local originalCFrame = root.CFrame
        root.CFrame = zone.CFrame
        task.wait(0.2)
        root.CFrame = originalCFrame

        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local menus = playerGui and playerGui:FindFirstChild("TossMenus")
        local sellMenu = menus and menus:FindFirstChild("Sell Pets")
        local body = sellMenu and sellMenu:FindFirstChild("Body")
        local pets = body and body:FindFirstChild("Pets")
        if not pets then
            showToast("Pet list unavailable")
            return
        end

        local ids = {}
        for _, item in ipairs(pets:GetChildren()) do
            local id = item.Name:match("^Pet(%d+)$")
            if id then table.insert(ids, tonumber(id)) end
        end
        act:FireServer("sellMany", {lines = {}, ids = ids})
        showToast("Sell request sent")
    end)

    createActionButton(GamePage, "Upgrade Bench", "RUN ONCE", function()
        local ok, err = pcall(function() upgradeEggGame("bench") end)
        showToast(ok and "Bench upgrade request sent" or ("Upgrade failed: " .. tostring(err)))
    end)
else

createToggle(VisualPage, "espEnabled", "3D ESP (Box + Health)", nil)
createToggle(VisualPage, "espHealthEnabled", "ESP Health Bar", nil)
createToggle(VisualPage, "espWeaponEnabled", "ESP Enemy Weapon", nil)
createToggle(VisualPage, "teamColorESP", "Team Color ESP", nil)
createSlider(VisualPage, "espMaxDist", "ESP Max Distance (m)", 50, 500, nil)
createToggle(VisualPage, "customCrosshair", "Custom Crosshair", nil)
createToggle(VisualPage, "hitmarkerEnabled", "Visual Hitmarker", nil)
createToggle(VisualPage, "killSoundEnabled", "Hit / Kill Sound", nil)

createSectionHeader(AimPage, "Combat & Aim")
createToggle(AimPage, "aimbotEnabled", "Aimbot + FOV", function(v)
    if not v then
        mobileAimToggleOn = false
        lockedTargetPlayer = nil
    end
    syncMobileAimBtn()
    updateFOVCircle()
end)
createCycleButton(AimPage, "aimbotMode", "Aim Mode", {"MobileToggle", "Always", "HoldBind"}, function()
    lockedTargetPlayer = nil
    syncMobileAimBtn()
end)
createCycleButton(AimPage, "aimbotPartMode", "Aim Part", {"Head", "Torso"}, nil)
createToggle(AimPage, "stickyLockEnabled", "Sticky Target Lock", function(v)
    if not v then lockedTargetPlayer = nil end
end)
createToggle(AimPage, "aimbotVisibleOnly", "Aim Visible Only", nil)
createSlider(AimPage, "aimbotSmooth", "Aim Smooth %", 0, 100, nil)
createSlider(AimPage, "aimbotFOV", "Aim FOV", 20, 400, function()
    updateFOVCircle()
end)
createToggle(AimPage, "triggerbotEnabled", "Triggerbot (Auto-Fire)", nil)
createSlider(AimPage, "triggerDelayMs", "Trigger Delay (ms)", 0, 300, nil)
createToggle(AimPage, "hitboxEnabled", "Hitbox Expander", function(v)
    if not v then resetHitbox() end
end)
createSlider(AimPage, "hitboxSize", "Hitbox Size", 1, 10, nil)

createSectionHeader(WeaponPage, "Weapon Mods")
createToggle(WeaponPage, "noRecoilEnabled", "No Recoil", applyWeaponMods)
createToggle(WeaponPage, "noSpreadEnabled", "No Spread", applyWeaponMods)
createToggle(WeaponPage, "rapidFireEnabled", "Rapid Fire", applyWeaponMods)

createSectionHeader(PlayerPage, "Movement & Utility")
-- Movement is applied/restored every Heartbeat by applyMovement(); the callbacks just
-- trigger it immediately so toggling feels instant.
createToggle(PlayerPage, "speedEnabled", "Speedhack Toggle", function()
    applyMovement()
end)
createSlider(PlayerPage, "walkSpeed", "WalkSpeed", 16, 60, nil)
createToggle(PlayerPage, "jumpEnabled", "Jumphack Toggle", function()
    applyMovement()
end)
createSlider(PlayerPage, "jumpPower", "JumpPower", 50, 150, nil)
createToggle(PlayerPage, "infJumpEnabled", "Infinite Jump", nil)
createToggle(PlayerPage, "antiAfkEnabled", "Anti-AFK", nil)

createActionButton(PlayerPage, "Current Server", "Rejoin", function()
    showToast("Rejoining server...")
    pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
    end)
end)

createActionButton(PlayerPage, "Find New Lobby", "Server Hop", function()
    showToast("Searching new server...")
    task.spawn(function()
        local ok, res = pcall(function()
            return HttpService:JSONDecode(game:HttpGet("https://games.roblox.com/v1/games/" .. tostring(game.PlaceId) .. "/servers/Public?sortOrder=Asc&limit=50"))
        end)
        if ok and res and res.data then
            for _, srv in ipairs(res.data) do
                if srv.id ~= game.JobId and srv.playing < srv.maxPlayers then
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, srv.id, LocalPlayer)
                    return
                end
            end
        end
        TeleportService:Teleport(game.PlaceId, LocalPlayer)
    end)
end)

createActionButton(PlayerPage, "Saved Settings", "Reset Config", function()
    for k, v in pairs(defaultConfig) do
        if uiSetters[k] then
            uiSetters[k](v)
        else
            cfg[k] = v
        end
    end
    lockedTargetPlayer = nil
    mobileAimToggleOn = false
    syncMobileAimBtn()
    resetHitbox()
    restoreMovement()
    applyWeaponMods()
    saveConfig()
    showToast("SACRED config reset")
end)

end

-- FIX #6 ("ghost touch"): make every menu surface sink input. Plain Frames have
-- Active = false, so taps/drags on the menu ALSO went through to the game: they
-- spun the camera, grabbed the thumbstick or fired your weapon.
MainFrame.Active = true
for _, obj in ipairs(MainFrame:GetDescendants()) do
    if obj:IsA("Frame") or obj:IsA("ScrollingFrame") then
        obj.Active = true
    end
end

-- Startup state (speed/jump hacks start OFF, nothing has been changed yet)
applyWeaponMods()
syncMobileAimBtn()
updateFOVCircle()
showToast(GAME_MODE == "THROW_EGG" and "SACRED Egg profile loaded" or ("SACRED " .. SCRIPT_VERSION .. " Loaded"))

local function shutdown()
    eggRunning.throw = false
    eggRunning.equip = false
    eggRunning.train = false
    eggRunning.upgrade = false
    cfg.hitboxEnabled = false
    cfg.speedEnabled = false
    cfg.jumpEnabled = false
    cfg.infJumpEnabled = false
    cfg.noRecoilEnabled = false
    cfg.noSpreadEnabled = false
    cfg.rapidFireEnabled = false
    cfg.triggerbotEnabled = false
    mobileAimToggleOn = false
    lockedTargetPlayer = nil
    activeSlider = nil
    activeDragState = nil
    pcall(syncMobileAimBtn)
    pcall(resetHitbox)
    pcall(restoreMovement)
    pcall(applyWeaponMods)
    for p in pairs(espCache) do removeESP(p) end
    for _, tw in ipairs(activeTweens) do pcall(function() tw:Cancel() end) end
    for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
    pcall(function() RunService:UnbindFromRenderStep("SACREDAim") end)
    pcall(function() esp3DFolder:Destroy() end)
    pcall(function() ScreenGui:Destroy() end)
    pcall(function() OverlayGui:Destroy() end)
    if genv.SACRED_CLEANUP == shutdown then
        genv.SACRED_CLEANUP = nil
    end
end

-- Registered so the NEXT execution can fully stop this instance (see FIX #1).
genv.SACRED_CLEANUP = shutdown

trackConn(CloseBtn.MouseButton1Click:Connect(shutdown))
