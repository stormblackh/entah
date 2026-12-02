--[[
================================================================
  SHINDO LIFE HUB - DELTA EDITION - v1.2
================================================================
  FITUR:
   [Utama]   Auto Attack (spam Z/X/C/V/F), Auto Farm v2 (terbang
             fisik BodyVelocity, kunci target sampai mati, spam
             kunai/skill), Auto Quest (CLIENTTALK missiongivers),
             Auto Scroll (ClickDetector/invoke/prompt), Auto Target,
             Unlimited Stamina/Chakra
   [Boss]    Auto Boss (deteksi Tailed/Fate Spirit + HP besar,
             serang sampai mati), Auto Misi Boss, Teleport ke Boss
   [Gerak]   WalkSpeed, JumpPower, Infinite Jump, Fly, Noclip
   [Teleport] Lokasi map (scan otomatis), Teleport pemain,
             Simpan lokasi sendiri
   [Visual]  ESP Pemain, ESP Musuh, FPS Boost, Hapus Tekstur
   [Spin]    Auto Spin bloodline/element (klik tombol otomatis)
   [Lainnya] Anti AFK, Server Hop, Rejoin, Reset Karakter

  CATATAN:
   - Dirancang untuk DELTA EXECUTOR. API yang dipakai
     (HttpGet, VirtualInputManager, fireproximityprompt,
     fireclickdetector, getconnections, getgenv) didukung Delta.
   - Berdasarkan riset script Shindo Life: misi desa ada di
     folder workspace.missiongivers (RemoteEvent CLIENTTALK),
     scroll diambil via ClickDetector/RemoteEvent invoke, dan
     gerak farm yang benar = BodyVelocity + BodyGyro (fisik
     mulus), bukan CFrame loncat-loncat.
   - Auto Spin: BUKA dulu menu spin di game, baru nyalakan.
   - Gunakan dengan risiko sendiri (bisa kena ban, pakai alt).
================================================================
]]

-- // Anti double-execute
if getgenv and getgenv().SHINDO_HUB_LOADED then
    return
end
if getgenv then
    getgenv().SHINDO_HUB_LOADED = true
end

-- ================= SERVICES =================
local Players           = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VIM              = game:GetService("VirtualInputManager")
local VirtualUser      = game:GetService("VirtualUser")
local TeleportService  = game:GetService("TeleportService")
local HttpService      = game:GetService("HttpService")
local Lighting         = game:GetService("Lighting")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlaceId = game.PlaceId

-- Forward declaration
local StartFly, StopFly

-- Cek kompatibilitas executor
if getconnections == nil then
    warn("[ShindoHub] Executor tidak mendukung getconnections (Auto Spin tidak akan jalan).")
end
if fireproximityprompt == nil then
    warn("[ShindoHub] Executor tidak mendukung fireproximityprompt (auto misi terbatas).")
end

-- ================= STATE =================
local Flags = {
    AutoAttack  = false,
    SkillZ = true,  SkillX = true,  SkillC = true,
    SkillV = true,  SkillF = false,
    AttackDelay = 0.4,
    AutoTarget  = false,
    AutoFarm    = false,
    FarmRange   = 300,
    FarmMode    = "melayang",
    HoverHeight = 8,
    HoverDist   = 15,
    FarmAttack  = true,
    ToolSpam    = true,
    AutoScroll  = false,
    AutoQuest   = false,
    AutoBoss    = false,
    BossMission = false,
    BossMinHP   = 5000,
    FarmSpeed   = 80,
    InfStats    = false,
    WalkSpeed   = 16,
    JumpPower   = 50,
    LockMove    = false,
    InfJump     = false,
    Fly         = false,
    FlySpeed    = 75,
    Noclip      = false,
    ESPPlayers  = false,
    ESPEnemies  = false,
    FPSBoost    = false,
    NoTexture   = false,
    AutoSpin    = false,
    SpinPattern = "spin",
    SpinDelay   = 1.5,
    AutoConfirm = false,
    AntiAFK     = true,
}

if PlaceId ~= 4616652841 then
    warn("[ShindoHub] Game ini sepertinya bukan Shindo Life (PlaceId: " .. tostring(PlaceId) .. "). Fitur umum tetap jalan.")
end

-- ================= KARAKTER =================
local Char, Humanoid, Root

local function RefreshChar()
    Char = LocalPlayer.Character
    Humanoid = Char and Char:FindFirstChildOfClass("Humanoid") or nil
    Root = Char and (Char:FindFirstChild("HumanoidRootPart") or Char.PrimaryPart) or nil
end

local function ApplyMovement()
    RefreshChar()
    if Humanoid then
        pcall(function()
            Humanoid.WalkSpeed = Flags.WalkSpeed
            Humanoid.UseJumpPower = true
            Humanoid.JumpPower = Flags.JumpPower
        end)
    end
end

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.5)
    RefreshChar()
    ApplyMovement()
    if Flags.Fly then
        StopFly()
        task.wait(0.2)
        StartFly()
    end
end)
RefreshChar()

-- ================= UTIL MODEL =================
-- Nama yang mengandung kata ini DIANGGAP BUKAN musuh
local ENEMY_EXCLUDE = {
    "mission", "quest", "npc", "shop", "trainer",
    "dummy", "training", "zone", "spawner", "effect",
    "rank", "wood", "log", "target",
}
-- Kata kunci untuk mencari NPC pemberi misi (fallback)
local MISSION_KEYWORDS = { "mission", "quest", "task" }
-- Nama boss per riset wiki Shindo Life (Tailed/Fate Spirit,
-- Jayramaki, Headless Korashi, Sand Crawler, dll)
local BOSS_KEYWORDS = {
    "tailed spirit", "fate spirit", "jayramaki", "korashi",
    "sand crawler", "apol spirit", "eagle companion", "santa platinum",
}
-- Penyaring untuk deteksi boss (tanpa kata npc/maki supaya
-- boss seperti Jayramaki tetap kebaca)
local BOSS_EXCLUDE = {
    "mission", "quest", "shop", "trainer", "dummy",
    "training", "zone", "spawner", "effect", "rank",
    "wood", "log", "target",
}

local function IsCharacterOfPlayer(model)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character == model then
            return true
        end
    end
    return false
end

local function GetRootOf(model)
    if not model then return nil end
    return model:FindFirstChild("HumanoidRootPart")
        or model:FindFirstChild("Torso")
        or model.PrimaryPart
        or model:FindFirstChildWhichIsA("BasePart")
end

-- Teleport bertahap (hop kecil-kecil) ke posisi tujuan: lebih aman
-- dari cek teleport game dibanding loncat sekaligus ribuan studs.
local function HopTeleport(goalCF, maxStep)
    RefreshChar()
    if not Root then return end
    maxStep = maxStep or 120
    local pos = goalCF.Position
    local look = goalCF.LookVector
    for _ = 1, 40 do
        if not Root or not Root.Parent then break end
        local cur = Root.Position
        local d = pos - cur
        if d.Magnitude <= maxStep then
            Root.CFrame = CFrame.lookAt(pos, pos + look)
            break
        end
        Root.CFrame = CFrame.lookAt(cur + d.Unit * maxStep, pos)
        task.wait(0.05)
    end
end

local function IsEnemy(model)
    if not model:IsA("Model") then return false end
    if model == Char then return false end
    if IsCharacterOfPlayer(model) then return false end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    local lname = string.lower(model.Name)
    for _, word in ipairs(ENEMY_EXCLUDE) do
        if string.find(lname, word, 1, true) then
            return false
        end
    end
    return true
end

-- Musuh terdekat (cache 0.25 detik supaya hemat)
local lastEnemyScan = 0
local cachedEnemy = nil

local function FindNearestEnemy(maxDist)
    if not Root then return nil end
    local now = tick()
    if (now - lastEnemyScan) < 0.25 and cachedEnemy and cachedEnemy.Parent then
        return cachedEnemy
    end
    lastEnemyScan = now
    cachedEnemy = nil

    local bestDist = maxDist or math.huge
    local bestModel = nil

    local function scan(container, depth)
        if depth > 3 then return end
        for _, obj in ipairs(container:GetChildren()) do
            if obj:IsA("Model") then
                if IsEnemy(obj) then
                    local hrp = GetRootOf(obj)
                    if hrp then
                        local d = (hrp.Position - Root.Position).magnitude
                        if d < bestDist then
                            bestDist = d
                            bestModel = obj
                        end
                    end
                end
                scan(obj, depth + 1)
            elseif obj:IsA("Folder") then
                scan(obj, depth + 1)
            end
        end
    end
    scan(Workspace, 0)

    cachedEnemy = bestModel
    return bestModel
end

-- NPC pemberi misi. Di Shindo Life semua pemberi misi desa ada di
-- folder workspace.missiongivers (punya Head.givemission atau
-- RemoteEvent CLIENTTALK). Kalau foldernya tidak ada (map/event
-- lain), fallback cari lewat kata kunci nama.
local function IsMissionGiver(model)
    if not model:IsA("Model") then return false end
    local head = model:FindFirstChild("Head")
    if head and head:FindFirstChild("givemission") then
        return true
    end
    if model:FindFirstChild("CLIENTTALK", true) then
        return true
    end
    local lname = string.lower(model.Name)
    for _, kw in ipairs(MISSION_KEYWORDS) do
        if string.find(lname, kw, 1, true) then
            return true
        end
    end
    return false
end

local function FindMissionNPC()
    if not Root then return nil, nil end
    local bestDist, bestModel, bestRoot = math.huge, nil, nil

    local function consider(model)
        local r = GetRootOf(model)
        if r then
            local d = (r.Position - Root.Position).magnitude
            if d < bestDist then
                bestDist, bestModel, bestRoot = d, model, r
            end
        end
    end

    -- Cara utama: folder resmi missiongivers Shindo Life
    local mg = Workspace:FindFirstChild("missiongivers")
    if mg then
        for _, model in ipairs(mg:GetChildren()) do
            if model:IsA("Model") and IsMissionGiver(model) then
                consider(model)
            end
        end
        if bestModel then
            return bestModel, bestRoot
        end
    end

    -- Fallback: scan kata kunci (map/event lain)
    local function scan(container, depth)
        if depth > 3 then return end
        for _, obj in ipairs(container:GetChildren()) do
            if obj:IsA("Model") then
                if IsMissionGiver(obj) then
                    consider(obj)
                end
                scan(obj, depth + 1)
            elseif obj:IsA("Folder") then
                scan(obj, depth + 1)
            end
        end
    end
    scan(Workspace, 0)
    return bestModel, bestRoot
end

-- Cek apakah misi sedang aktif (GUI "mission" di PlayerGui).
-- Dipakai biar misi tidak di-accept berkali-kali.
local function QuestActive()
    local found = false
    local function scan(gui, depth)
        if found or not gui or depth > 2 then return end
        for _, obj in ipairs(gui:GetChildren()) do
            local n = string.lower(obj.Name)
            if obj:IsA("ScreenGui") then
                if obj.Visible and string.find(n, "mission", 1, true) then
                    found = true
                    return
                end
                scan(obj, depth + 1)
            elseif obj:IsA("GuiObject") then
                if obj.Visible and string.find(n, "mission", 1, true) then
                    found = true
                    return
                end
                scan(obj, depth + 1)
            end
        end
    end
    pcall(function()
        scan(LocalPlayer:FindFirstChildOfClass("PlayerGui"), 0)
    end)
    return found
end

-- Terima misi lewat RemoteEvent CLIENTTALK (metode asli Shindo
-- Life: FireServer() lalu FireServer("accept")). Dirotasi 3 pola
-- biar aman kalau server minta format lain:
-- 1 = () + ("accept")   2 = (player)   3 = ProximityPrompt.
local questFirePattern = 0
local lastQuestFire = 0
local function AcceptQuestFrom(npc)
    if not npc or not npc.Parent then return end
    if tick() - lastQuestFire < 1.0 then return end
    lastQuestFire = tick()
    questFirePattern = (questFirePattern % 3) + 1
    if questFirePattern == 1 then
        pcall(function()
            local ct = npc:FindFirstChild("CLIENTTALK", true)
            if ct and ct:IsA("RemoteEvent") then
                ct:FireServer()
                ct:FireServer("accept")
            end
        end)
    elseif questFirePattern == 2 then
        pcall(function()
            local ct = npc:FindFirstChild("CLIENTTALK", true)
            if ct and ct:IsA("RemoteEvent") then
                ct:FireServer(LocalPlayer)
            end
        end)
    else
        pcall(function()
            if fireproximityprompt == nil then return end
            for _, pp in ipairs(npc:GetDescendants()) do
                if pp:IsA("ProximityPrompt") then
                    fireproximityprompt(pp)
                end
            end
        end)
    end
end

-- ================= DETEKSI BOSS =================
-- Boss Shindo Life (riset wiki): Tailed/Fate Spirit per desa,
-- Jayramaki, Headless Korashi, Sand Crawler, dll, plus deteksi
-- cadangan lewat MaxHealth besar (bisa diatur di tab Boss).
local function IsBoss(model)
    if not model or not model:IsA("Model") then return false end
    if model == Char or IsCharacterOfPlayer(model) then return false end
    local lname = string.lower(model.Name)
    for _, word in ipairs(BOSS_EXCLUDE) do
        if string.find(lname, word, 1, true) then
            return false
        end
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    if hum.MaxHealth >= Flags.BossMinHP then return true end
    for _, kw in ipairs(BOSS_KEYWORDS) do
        if string.find(lname, kw, 1, true) then
            return true
        end
    end
    return false
end

local BossTarget = nil

local function FindNearestBoss(maxDist)
    if not Root then return nil end
    local bestDist = maxDist or math.huge
    local bestModel = nil
    local function scan(container, depth)
        if depth > 4 then return end
        for _, obj in ipairs(container:GetChildren()) do
            if obj:IsA("Model") then
                if IsBoss(obj) then
                    local r = GetRootOf(obj)
                    if r then
                        local d = (r.Position - Root.Position).magnitude
                        if d < bestDist then
                            bestDist = d
                            bestModel = obj
                        end
                    end
                end
                scan(obj, depth + 1)
            elseif obj:IsA("Folder") then
                scan(obj, depth + 1)
            end
        end
    end
    pcall(function() scan(Workspace, 0) end)
    return bestModel
end

-- ================= AUTO ATTACK =================
local SKILL_KEYS = { "Z", "X", "C", "V", "F" }

-- Kirim satu tombol skill (tekan + lepas). Enum.KeyCode dipakai
-- supaya kompatibel semua executor.
local function SendSkillKey(key)
    local kc = Enum.KeyCode[key] or key
    pcall(function()
        VIM:SendKeyEvent(true, kc, false, game)
    end)
    task.wait(0.05)
    pcall(function()
        VIM:SendKeyEvent(false, kc, false, game)
    end)
end

task.spawn(function()
    while true do
        if Flags.AutoAttack then
            pcall(function()
                for _, key in ipairs(SKILL_KEYS) do
                    if Flags["Skill" .. key] then
                        SendSkillKey(key)
                        task.wait(0.06)
                    end
                end
            end)
            task.wait(Flags.AttackDelay)
        else
            task.wait(0.25)
        end
    end
end)

-- ================= AUTO TARGET =================
RunService.Heartbeat:Connect(function()
    if Flags.AutoTarget
        and not ((Flags.AutoFarm or Flags.AutoBoss)
            and Flags.FarmMode ~= "teleport")
        and Root and Root.Parent then
        pcall(function()
            local enemy = FindNearestEnemy(600)
            if enemy then
                local hrp = GetRootOf(enemy)
                if hrp then
                    Root.CFrame = CFrame.new(
                        Root.Position,
                        Vector3.new(hrp.Position.X, Root.Position.Y, hrp.Position.Z)
                    )
                end
            end
        end)
    end
end)

-- ================= AUTO FARM v2 =================
-- Target DIKUNCI sampai mati, baru cari musuh berikutnya.
-- Mode "melayang": melayang mulus di dekat musuh sambil spam
-- skill + kunai (ngambang, lempar terus-terusan cepat sampai mati).
-- Mode "teleport": perilaku lama (loncat ke musuh, patah-patah).
local FarmTarget = nil

local function TargetAlive()
    if not FarmTarget or not FarmTarget.Parent then
        return false
    end
    local hum = FarmTarget:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then
        return false
    end
    return true
end

-- Spam skill (dipakai Auto Attack & Auto Farm)
local function DoSkillSpam()
    for _, key in ipairs(SKILL_KEYS) do
        if Flags["Skill" .. key] then
            SendSkillKey(key)
            task.wait(0.05)
        end
    end
end

-- Pakai senjata lempar (kunai/shuriken/bom) kalau ada,
-- kalau nggak ada pukul biasa. Dipanggil cepat terus-menerus.
local function SpamThrowTool()
    pcall(function()
        local tool = Char and Char:FindFirstChildOfClass("Tool") or nil
        local function isThrowable(t)
            local n = string.lower(t.Name)
            return string.find(n, "kunai", 1, true)
                or string.find(n, "shuriken", 1, true)
                or string.find(n, "senbon", 1, true)
                or string.find(n, "bomb", 1, true)
        end
        if not (tool and isThrowable(tool)) then
            local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
            if bp then
                for _, t in ipairs(bp:GetChildren()) do
                    if t:IsA("Tool") and isThrowable(t) then
                        if Humanoid then
                            Humanoid:EquipTool(t)
                        end
                        tool = t
                        break
                    end
                end
            end
        end
        if tool and tool:IsA("Tool") then
            tool:Activate()
        else
            pcall(function() VirtualUser:Button1Down() end)
            pcall(function() VirtualUser:Button1Up() end)
        end
    end)
end

-- Fisik terbang farm: BodyVelocity (mendorong badan ke titik
-- tumpu) + BodyGyro (hadapin musuh) + PlatformStand. Ini metode
-- farm script Shindo Life pada umumnya: gerak fisik mulus,
-- bukan CFrame loncat-loncat, jadi nggak kelihatan "jalan dikit-dikit".
local hoverVel = nil
local hoverGyro = nil

local function StartHover()
    RefreshChar()
    if not Root then return end
    if hoverVel and hoverVel.Parent == Root
        and hoverGyro and hoverGyro.Parent == Root then
        if Humanoid then
            pcall(function() Humanoid.PlatformStand = true end)
        end
        return
    end
    if hoverVel then
        pcall(function() hoverVel:Destroy() end)
        hoverVel = nil
    end
    if hoverGyro then
        pcall(function() hoverGyro:Destroy() end)
        hoverGyro = nil
    end
    hoverVel = Instance.new("BodyVelocity")
    hoverVel.MaxForce = Vector3.new(9e9, 9e9, 9e9)
    hoverVel.P = 1e4
    hoverVel.Velocity = Vector3.new(0, 0, 0)
    hoverVel.Parent = Root
    hoverGyro = Instance.new("BodyGyro")
    hoverGyro.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
    hoverGyro.P = 9e4
    hoverGyro.D = 500
    hoverGyro.Parent = Root
    if Humanoid then
        pcall(function() Humanoid.PlatformStand = true end)
    end
end

local function StopHover()
    if hoverVel then
        pcall(function() hoverVel:Destroy() end)
        hoverVel = nil
    end
    if hoverGyro then
        pcall(function() hoverGyro:Destroy() end)
        hoverGyro = nil
    end
    if Humanoid then
        pcall(function() Humanoid.PlatformStand = false end)
    end
end

-- Gerakan terbang tiap frame (mode melayang & jarak):
-- titik tumpu dihitung di dekat musuh, BodyVelocity mendorong
-- badan ke situ (makin jauh makin cepat, dibatasi FarmSpeed),
-- BodyGyro hadapin musuh biar kunai/skill kena.
RunService.Heartbeat:Connect(function()
    if not (Flags.AutoFarm or Flags.AutoBoss) then return end
    if Flags.FarmMode == "teleport" or Flags.Fly then return end
    pcall(function()
        RefreshChar()
        if not Root then return end
        if not TargetAlive() then
            -- Musuh mati / belum ada: diam ngambang dulu
            if hoverVel and hoverVel.Parent == Root then
                hoverVel.Velocity = Vector3.new(0, 0, 0)
            end
            return
        end
        if not hoverVel or not hoverGyro then return end
        local hrp = GetRootOf(FarmTarget)
        if not hrp then return end
        local tPos = hrp.Position
        local dir = Vector3.new(Root.Position.X - tPos.X, 0,
            Root.Position.Z - tPos.Z)
        if dir.Magnitude < 0.5 then
            dir = Vector3.new(0, 0, 1)
        end
        local stand
        if Flags.FarmMode == "melayang" then
            -- Ngambang di atas musuh, agak menjauh dikit
            local off = dir.Unit * (Flags.HoverHeight * 0.7)
            stand = Vector3.new(tPos.X + off.X,
                tPos.Y + Flags.HoverHeight, tPos.Z + off.Z)
        else
            -- Melayang menghadap musuh pada jarak tertentu (enak buat kunai)
            local off = dir.Unit * Flags.HoverDist
            stand = Vector3.new(tPos.X + off.X, tPos.Y + 4,
                tPos.Z + off.Z)
        end
        local move = stand - Root.Position
        if move.Magnitude > 0.75 then
            local speed = math.min(move.Magnitude * 3, Flags.FarmSpeed)
            hoverVel.Velocity = move.Unit * speed
        else
            hoverVel.Velocity = Vector3.new(0, 0, 0)
        end
        if (tPos - Root.Position).Magnitude > 1 then
            hoverGyro.CFrame = CFrame.lookAt(Root.Position, tPos)
        end
    end)
end)

-- Otak farm: kunci target, serang sampai mati; kalau sepi dan
-- Auto Quest nyala, misi desa otomatis diterima (CLIENTTALK).
task.spawn(function()
    while true do
        task.wait(0.35)
        if Flags.AutoFarm then
            pcall(function()
                RefreshChar()
                if not Root then return end
                -- Manual Fly / mode teleport: fisika hover dimatikan
                if Flags.Fly or Flags.FarmMode == "teleport" then
                    StopHover()
                end
                if not TargetAlive() then
                    if Flags.AutoBoss and BossTarget
                        and BossTarget.Parent and IsBoss(BossTarget) then
                        -- Boss prioritas lebih tinggi dari musuh biasa
                        FarmTarget = BossTarget
                    else
                        FarmTarget = FindNearestEnemy(Flags.FarmRange)
                    end
                end
                if FarmTarget then
                    if Flags.FarmMode ~= "teleport" and not Flags.Fly then
                        StartHover()
                        -- Kalau musuhnya jauh banget, hop mendekat dulu
                        local hrp = GetRootOf(FarmTarget)
                        if hrp and (Root.Position - hrp.Position).Magnitude > 250 then
                            HopTeleport(CFrame.lookAt(
                                hrp.Position + Vector3.new(0, Flags.HoverHeight + 4, 0),
                                hrp.Position), 150)
                        end
                    end
                    if Flags.FarmMode == "teleport" then
                        local hrp = GetRootOf(FarmTarget)
                        if hrp then
                            Root.CFrame = CFrame.lookAt(
                                hrp.Position + Vector3.new(0, 5, 0),
                                hrp.Position)
                        end
                    end
                    if Flags.FarmAttack then
                        DoSkillSpam()
                    end
                else
                    -- Nggak ada musuh: terima misi supaya musuh misi spawn
                    if Flags.AutoQuest and not QuestActive() then
                        local npc, npcRoot = FindMissionNPC()
                        if npc and npcRoot then
                            if (Root.Position - npcRoot.Position).Magnitude > 12 then
                                HopTeleport(CFrame.lookAt(
                                    npcRoot.Position + Vector3.new(0, 3, 6),
                                    npcRoot.Position), 100)
                            end
                            AcceptQuestFrom(npc)
                        end
                    end
                end
            end)
        else
            FarmTarget = nil
            StopHover()
        end
    end
end)

-- Lemparan cepat terus-menerus (kunai/pukulan) selagi farm/boss nyala
task.spawn(function()
    while true do
        task.wait(0.15)
        if (Flags.AutoFarm or Flags.AutoBoss) and Flags.FarmAttack
            and Flags.ToolSpam and TargetAlive() then
            SpamThrowTool()
        end
    end
end)

-- ================= AUTO SCROLL =================
-- Scroll Shindo Life: objek bernama *scroll*/*paper*. Cara ambil
-- (riset script Shindo Life): mendekat lalu ClickDetector atau
-- RemoteEvent "invoke"; cadangan ProximityPrompt / sentuh langsung.
local function FindScrolls()
    local found = {}
    local function scan(container, depth)
        if depth > 4 then return end
        for _, obj in ipairs(container:GetChildren()) do
            local lname = string.lower(obj.Name)
            if string.find(lname, "scroll", 1, true)
                or string.find(lname, "paper", 1, true) then
                if obj:IsA("BasePart") then
                    table.insert(found, obj)
                elseif obj:IsA("Model") or obj:IsA("Folder") then
                    local r = GetRootOf(obj)
                        or obj:FindFirstChildWhichIsA("BasePart", true)
                    if r then
                        table.insert(found, obj)
                    end
                end
            elseif obj:IsA("Model") or obj:IsA("Folder") then
                scan(obj, depth + 1)
            end
        end
    end
    pcall(function() scan(Workspace, 0) end)
    return found
end

-- Coba semua cara ambil scroll sekaligus
local function GrabScroll(obj)
    pcall(function()
        if fireclickdetector == nil then return end
        for _, cd in ipairs(obj:GetDescendants()) do
            if cd:IsA("ClickDetector") then
                fireclickdetector(cd)
            end
        end
    end)
    pcall(function()
        local inv = obj:FindFirstChild("invoke", true)
        if inv then
            if inv:IsA("RemoteEvent") then
                inv:FireServer(LocalPlayer)
            elseif inv:IsA("ClickDetector") and fireclickdetector then
                fireclickdetector(inv)
            end
        end
    end)
    pcall(function()
        if fireproximityprompt == nil then return end
        for _, pp in ipairs(obj:GetDescendants()) do
            if pp:IsA("ProximityPrompt") then
                fireproximityprompt(pp)
            end
        end
    end)
end

task.spawn(function()
    while true do
        task.wait(1.5)
        if Flags.AutoScroll then
            pcall(function()
                RefreshChar()
                if not Root then return end
                local scrolls = FindScrolls()
                if #scrolls > 0 then
                    local obj = scrolls[1]
                    local part
                    if obj:IsA("BasePart") then
                        part = obj
                    else
                        part = GetRootOf(obj)
                            or obj:FindFirstChildWhichIsA("BasePart", true)
                    end
                    if part then
                        -- Pindah bertahap ke scroll lalu ambil berkali-kali
                        HopTeleport(part.CFrame + Vector3.new(0, 4, 0), 150)
                        for _ = 1, 4 do
                            RefreshChar()
                            if not Root then break end
                            Root.CFrame = part.CFrame
                            GrabScroll(obj)
                            task.wait(0.15)
                        end
                    end
                end
            end)
        end
    end
end)

-- ================= AUTO BOSS =================
-- Boss jadi prioritas: dicari terus, dikunci sampai mati.
-- Kalau jaraknya jauh banget, pindah bertahap (hop) mendekat dulu.
task.spawn(function()
    while true do
        task.wait(0.5)
        if Flags.AutoBoss then
            pcall(function()
                RefreshChar()
                if not Root then return end
                if not (BossTarget and BossTarget.Parent
                    and IsBoss(BossTarget)) then
                    BossTarget = FindNearestBoss(5000)
                end
                if BossTarget then
                    FarmTarget = BossTarget
                    if not Flags.Fly and Flags.FarmMode ~= "teleport" then
                        StartHover()
                        local hrp = GetRootOf(BossTarget)
                        if hrp then
                            local tPos = hrp.Position
                            local dir = Vector3.new(
                                Root.Position.X - tPos.X, 0,
                                Root.Position.Z - tPos.Z)
                            if dir.Magnitude < 0.5 then
                                dir = Vector3.new(0, 0, 1)
                            end
                            local off = dir.Unit * Flags.HoverDist
                            local stand = Vector3.new(tPos.X + off.X,
                                tPos.Y + 4, tPos.Z + off.Z)
                            if (Root.Position - stand).Magnitude > 80 then
                                HopTeleport(CFrame.lookAt(stand, tPos), 150)
                            end
                        end
                    end
                    if Flags.FarmAttack then
                        DoSkillSpam()
                    end
                    if Flags.ToolSpam then
                        SpamThrowTool()
                    end
                else
                    if not Flags.AutoFarm then
                        FarmTarget = nil
                    end
                end
            end)
        else
            BossTarget = nil
            if not Flags.AutoFarm then
                if FarmTarget and IsBoss(FarmTarget) then
                    FarmTarget = nil
                end
                StopHover()
            end
        end
    end
end)

-- Auto misi boss: coba terima misi dari bossdropmission /
-- sengokubossfight (RemoteEvent CLIENTTALK) secara berkala.
task.spawn(function()
    while true do
        task.wait(8)
        if Flags.AutoBoss and Flags.BossMission then
            pcall(function()
                for _, folderName in ipairs({ "bossdropmission",
                    "sengokubossfight" }) do
                    local f = Workspace:FindFirstChild(folderName)
                    if f then
                        local missions = f:FindFirstChild("missions") or f
                        for _, m in ipairs(missions:GetChildren()) do
                            AcceptQuestFrom(m)
                            task.wait(0.3)
                        end
                    end
                end
            end)
        end
    end
end)

-- ================= UNLIMITED STATS =================
task.spawn(function()
    while true do
        task.wait(0.25)
        if Flags.InfStats then
            pcall(function()
                local containers = {}
                if Char then table.insert(containers, Char) end
                local ls = LocalPlayer:FindFirstChild("leaderstats")
                if ls then table.insert(containers, ls) end
                for _, cont in ipairs(containers) do
                    for _, v in ipairs(cont:GetChildren()) do
                        if v:IsA("NumberValue") or v:IsA("IntValue") then
                            local n = string.lower(v.Name)
                            if string.find(n, "stamina", 1, true)
                                or string.find(n, "chakra", 1, true)
                                or string.find(n, "energy", 1, true) then
                                v.Value = 999999
                            end
                        end
                    end
                end
            end)
        end
    end
end)

-- ================= LOCK MOVEMENT =================
task.spawn(function()
    while true do
        task.wait(1)
        if Flags.LockMove then
            ApplyMovement()
        end
    end
end)

-- ================= INFINITE JUMP + FLY (MOBILE) =================
local mobileJumpUntil = 0

UserInputService.JumpRequest:Connect(function()
    if Flags.InfJump then
        RefreshChar()
        if Humanoid then
            pcall(function()
                Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
            end)
        end
    end
    if Flags.Fly then
        mobileJumpUntil = tick() + 0.25
    end
end)

-- ================= NOCLIP =================
RunService.Stepped:Connect(function()
    if Flags.Noclip and Char then
        for _, part in ipairs(Char:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then
                part.CanCollide = false
            end
        end
    end
end)

-- ================= FLY =================
local flyVelocity, flyGyro, flyConn = nil, nil, nil

StopFly = function()
    if flyConn then
        flyConn:Disconnect()
        flyConn = nil
    end
    if flyVelocity then
        flyVelocity:Destroy()
        flyVelocity = nil
    end
    if flyGyro then
        flyGyro:Destroy()
        flyGyro = nil
    end
end

StartFly = function()
    RefreshChar()
    if not Root then
        return
    end
    StopFly()

    flyVelocity = Instance.new("BodyVelocity")
    flyVelocity.MaxForce = Vector3.new(1e9, 1e9, 1e9)
    flyVelocity.Velocity = Vector3.new(0, 0, 0)
    flyVelocity.Parent = Root

    flyGyro = Instance.new("BodyGyro")
    flyGyro.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
    flyGyro.P = 9000
    flyGyro.D = 500
    flyGyro.Parent = Root

    flyConn = RunService.RenderStepped:Connect(function()
        if not Root or not Root.Parent then
            return
        end
        -- Arah gerak: WASD di PC, joystick di HP (lewat MoveDirection)
        local dir = Vector3.new(0, 0, 0)
        if Humanoid then
            dir = Humanoid.MoveDirection
        end
        local up = 0
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) or tick() < mobileJumpUntil then
            up = 1
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
            or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
            up = -1
        end
        flyVelocity.Velocity = dir * Flags.FlySpeed + Vector3.new(0, up * Flags.FlySpeed, 0)
        local cam = Workspace.CurrentCamera
        if cam then
            flyGyro.CFrame = cam.CFrame
        end
    end)
end

-- ================= ESP =================
local playerESP = {}

local function RemovePlayerESP()
    for plr, h in pairs(playerESP) do
        if h then
            pcall(function() h:Destroy() end)
        end
    end
    playerESP = {}
end

local function AddPlayerESP(plr)
    if plr == LocalPlayer or playerESP[plr] then return end
    local char = plr.Character
    if not char then return end
    local h = Instance.new("Highlight")
    h.Name = "ShindoHubESP"
    h.FillColor = Color3.fromRGB(255, 70, 70)
    h.FillTransparency = 0.6
    h.OutlineColor = Color3.fromRGB(255, 255, 255)
    h.Adornee = char
    h.Parent = char
    playerESP[plr] = h
end

Players.PlayerRemoving:Connect(function(plr)
    playerESP[plr] = nil
end)

task.spawn(function()
    while true do
        task.wait(1.5)
        if Flags.ESPPlayers then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    local h = playerESP[plr]
                    if not h or not h.Parent then
                        AddPlayerESP(plr)
                    end
                end
            end
        else
            if next(playerESP) then
                RemovePlayerESP()
            end
        end
    end
end)

local enemyESP = {}

local function RemoveEnemyESP()
    for _, h in ipairs(enemyESP) do
        if h then
            pcall(function() h:Destroy() end)
        end
    end
    enemyESP = {}
end

task.spawn(function()
    while true do
        task.wait(2)
        if Flags.ESPEnemies then
            RemoveEnemyESP()
            local count = 0
            local function scan(container, depth)
                if depth > 3 or count >= 40 then return end
                for _, obj in ipairs(container:GetChildren()) do
                    if count >= 40 then return end
                    if IsEnemy(obj) then
                        local h = Instance.new("Highlight")
                        h.Name = "ShindoHubESP"
                        h.FillColor = Color3.fromRGB(90, 255, 120)
                        h.FillTransparency = 0.65
                        h.OutlineColor = Color3.fromRGB(0, 255, 0)
                        h.Adornee = obj
                        h.Parent = obj
                        table.insert(enemyESP, h)
                        count = count + 1
                    elseif obj:IsA("Model") or obj:IsA("Folder") then
                        scan(obj, depth + 1)
                    end
                end
            end
            scan(Workspace, 0)
        else
            if #enemyESP > 0 then
                RemoveEnemyESP()
            end
        end
    end
end)

-- ================= FPS BOOST & TEKSTUR =================
local fpsDisabledParticles = {}
local fpsShadowsWasOn = nil

local function ApplyFPSBoost(state)
    if state then
        pcall(function()
            settings().Rendering.QualityLevel = 1
            if Lighting.GlobalShadows then
                fpsShadowsWasOn = true
                Lighting.GlobalShadows = false
            end
        end)
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Smoke")
                or obj:IsA("Fire") or obj:IsA("Sparkles") then
                if obj.Enabled then
                    obj.Enabled = false
                    table.insert(fpsDisabledParticles, obj)
                end
            end
        end
    else
        pcall(function()
            settings().Rendering.QualityLevel = 15
            if fpsShadowsWasOn then
                Lighting.GlobalShadows = true
                fpsShadowsWasOn = nil
            end
        end)
        for _, obj in ipairs(fpsDisabledParticles) do
            pcall(function() obj.Enabled = true end)
        end
        fpsDisabledParticles = {}
    end
end

local textureBackup = {}

local function ApplyNoTexture(state)
    if state then
        textureBackup = {}
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("Decal") or obj:IsA("Texture") then
                if obj.Transparency < 1 then
                    table.insert(textureBackup, { obj = obj, t = obj.Transparency })
                    obj.Transparency = 1
                end
            end
        end
    else
        for _, rec in ipairs(textureBackup) do
            pcall(function() rec.obj.Transparency = rec.t end)
        end
        textureBackup = {}
    end
end

-- ================= SERVER HOP =================
local function ServerHop()
    local ok, err = pcall(function()
        local url = "https://games.roblox.com/v1/games/" .. tostring(PlaceId)
            .. "/servers/Public?sortOrder=2&limit=100"
        local body = game:HttpGet(url)
        local data = HttpService:JSONDecode(body)
        local candidates = {}
        for _, s in ipairs(data.data) do
            if type(s.id) == "string" and s.id ~= game.JobId
                and (s.playing or 0) < (s.maxPlayers or 30) then
                table.insert(candidates, s.id)
            end
        end
        if #candidates == 0 then
            error("Tidak ada server lain yang tersedia")
        end
        TeleportService:TeleportToPlaceInstance(
            PlaceId, candidates[math.random(1, #candidates)], LocalPlayer)
    end)
    if not ok then
        warn("[ShindoHub] Server hop gagal: " .. tostring(err))
    end
end

-- ================= AUTO SPIN (GUI CLICKER GENERIC) =================
local function FireGuiButton(btn)
    local signals = { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }
    for _, sig in ipairs(signals) do
        pcall(function()
            local conns = getconnections(btn[sig])
            for _, conn in ipairs(conns) do
                conn:Fire()
            end
        end)
    end
end

local function FindGuiButtons(pattern)
    local result = {}
    if pattern == nil or pattern == "" then
        return result
    end
    local lower = string.lower(tostring(pattern))
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then
        return result
    end
    for _, obj in ipairs(pg:GetDescendants()) do
        if (obj:IsA("TextButton") or obj:IsA("ImageButton")) and obj.Visible then
            local text = ""
            if obj:IsA("TextButton") and obj.Text then
                text = tostring(obj.Text)
            end
            local hay = string.lower(obj.Name .. " " .. text)
            if string.find(hay, lower, 1, true) then
                table.insert(result, obj)
            end
        end
    end
    return result
end

task.spawn(function()
    while true do
        task.wait(Flags.SpinDelay)
        if Flags.AutoSpin or Flags.AutoConfirm then
            pcall(function()
                if Flags.AutoSpin then
                    local btns = FindGuiButtons(Flags.SpinPattern)
                    for _, b in ipairs(btns) do
                        FireGuiButton(b)
                    end
                end
                if Flags.AutoConfirm then
                    local words = { "confirm", "yes", "okay", "ok" }
                    for _, w in ipairs(words) do
                        local btns = FindGuiButtons(w)
                        for _, b in ipairs(btns) do
                            FireGuiButton(b)
                        end
                    end
                end
            end)
        end
    end
end)

-- ================= ANTI AFK =================
LocalPlayer.Idled:Connect(function()
    if Flags.AntiAFK then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton1(Vector2.new())
        end)
    end
end)

-- ================= TELEPORT HELPERS =================
local function GetLocationList()
    local list = {}
    local seen = {}
    for _, obj in ipairs(Workspace:GetChildren()) do
        if obj:IsA("Model") then
            local n = 0
            for _ in ipairs(obj:GetChildren()) do
                n = n + 1
            end
            if n >= 8 and not seen[obj.Name] then
                seen[obj.Name] = true
                table.insert(list, obj.Name)
            end
        end
    end
    table.sort(list)
    return list
end

local function TeleportToLocation(name)
    RefreshChar()
    if not Root then return false end
    for _, obj in ipairs(Workspace:GetChildren()) do
        if obj:IsA("Model") and obj.Name == name then
            local target = GetRootOf(obj)
            if not target then
                target = obj:FindFirstChildWhichIsA("BasePart", true)
            end
            if target then
                Root.CFrame = target.CFrame + Vector3.new(0, 8, 0)
                return true
            end
        end
    end
    return false
end

local function GetPlayerNames()
    local list = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            table.insert(list, plr.Name)
        end
    end
    return list
end

local savedLocations = {}

-- ================= UI (ORION LIBRARY) =================
-- Sumber library, urut dari yang paling stabil:
-- 1. Repo sendiri (file orion.lua)  2-3. Mirror cadangan.
-- Repo asli shlexware/Orion sudah dihapus GitHub, makanya
-- library disalin ke repo sendiri supaya tidak mati lagi.
local ORION_URLS = {
    "https://raw.githubusercontent.com/stormblackh/entah/main/orion.lua",
    "https://raw.githubusercontent.com/EzWinsV4/Flameware/main/Library/Orion.lua",
    "https://raw.githubusercontent.com/Undebolted/FTAP/main/OrionLib.lua",
}

local OrionLib = nil
local lastErr = "tidak diketahui"
for _, url in ipairs(ORION_URLS) do
    local ok, result = pcall(function()
        return loadstring(game:HttpGet(url))()
    end)
    if ok and type(result) == "table" and result.MakeWindow ~= nil then
        OrionLib = result
        break
    end
    lastErr = tostring(result)
end

if not OrionLib then
    -- Tampilkan notifikasi bawaan Roblox supaya tetap kelihatan
    -- walau UI gagal dimuat
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Shindo Hub",
            Text = "Gagal load UI library: " .. lastErr,
            Duration = 8,
        })
    end)
    error("[ShindoHub] Semua sumber UI library gagal dimuat (" .. lastErr
        .. "). Cek koneksi internet atau update Delta.")
end

local Window = OrionLib:MakeWindow({
    Name = "SHINDO LIFE HUB - DELTA",
    HidePremium = true,
    SaveConfig = false,
    ConfigFolder = "ShindoHub",
    IntroText = "SHINDO LIFE HUB",
    IntroSubtitle = "DELTA EDITION",
})

-- Helper: info text. Bentuk AddParagraph beda-beda antar versi
-- Orion (versi terbaru: dua string, versi lama: satu table),
-- jadi dicoba semuanya supaya aman.
local function AddInfo(tab, title, content)
    local ok = pcall(function()
        tab:AddParagraph(title, content)
    end)
    if not ok then
        ok = pcall(function()
            tab:AddParagraph({ Title = title, Content = content })
        end)
    end
    if not ok then
        pcall(function()
            tab:AddLabel(title .. ": " .. content)
        end)
    end
end

-- Helper: refresh dropdown dengan aman
local function RefreshDropdown(dd, list)
    if dd ~= nil then
        pcall(function()
            dd:Refresh(list)
        end)
    end
end

-- ---------- TAB: UTAMA ----------
local TabMain = Window:MakeTab({ Name = "Utama", PremiumOnly = false })

AddInfo(TabMain, "Cara Pakai",
    "Auto Farm v2: terbang fisik (BodyVelocity) mulus ke dekat musuh, KUNCI "
    .. "target, spam skill + kunai/pukulan terus-menerus sampai mati, lalu "
    .. "pindah musuh berikutnya. Kalau musuh sepi + Auto Quest nyala, misi desa "
    .. "otomatis diterima (metode CLIENTTALK missiongivers Shindo Life). "
    .. "Auto Scroll: terbang ke scroll lalu ambil (ClickDetector/invoke). "
    .. "Kalau badan nyangkut tembok/pohon, nyalakan Noclip di tab Gerak.")

TabMain:AddSection({ Name = "Tempur" })

TabMain:AddToggle({
    Name = "Auto Attack (spam skill)",
    Default = false,
    Callback = function(v) Flags.AutoAttack = v end,
})

for _, key in ipairs(SKILL_KEYS) do
    TabMain:AddToggle({
        Name = "Gunakan Skill " .. key,
        Default = Flags["Skill" .. key],
        Callback = function(v) Flags["Skill" .. key] = v end,
    })
end

TabMain:AddSlider({
    Name = "Jeda Skill (x0.1 detik)",
    Min = 1, Max = 30, Default = 4,
    Callback = function(v) Flags.AttackDelay = v / 10 end,
})

TabMain:AddToggle({
    Name = "Auto Target (hadap musuh terdekat)",
    Default = false,
    Callback = function(v) Flags.AutoTarget = v end,
})

TabMain:AddSection({ Name = "Farming" })

TabMain:AddToggle({
    Name = "Auto Farm v2 (melayang + serang sampai mati)",
    Default = false,
    Callback = function(v) Flags.AutoFarm = v end,
})

TabMain:AddDropdown({
    Name = "Mode Farm",
    Default = "Melayang (atas musuh)",
    Options = {
        "Melayang (atas musuh)",
        "Jarak (hadap musuh, enak buat kunai)",
        "Teleport (lama)",
    },
    Callback = function(v)
        if v == "Jarak (hadap musuh, enak buat kunai)" then
            Flags.FarmMode = "jarak"
        elseif v == "Teleport (lama)" then
            Flags.FarmMode = "teleport"
        else
            Flags.FarmMode = "melayang"
        end
    end,
})

TabMain:AddSlider({
    Name = "Ketinggian Melayang (studs)",
    Min = 3, Max = 40, Default = 8,
    Callback = function(v) Flags.HoverHeight = v end,
})

TabMain:AddSlider({
    Name = "Jarak Hadap Musuh (studs)",
    Min = 5, Max = 80, Default = 15,
    Callback = function(v) Flags.HoverDist = v end,
})

TabMain:AddToggle({
    Name = "Auto Attack saat Farm (spam skill)",
    Default = true,
    Callback = function(v) Flags.FarmAttack = v end,
})

TabMain:AddToggle({
    Name = "Spam Kunai / Pukulan (cepat terus)",
    Default = true,
    Callback = function(v) Flags.ToolSpam = v end,
})

TabMain:AddSlider({
    Name = "Jarak Cari Musuh (studs)",
    Min = 50, Max = 2000, Default = 300,
    Callback = function(v) Flags.FarmRange = v end,
})

TabMain:AddSlider({
    Name = "Kecepatan Terbang Farm (studs/detik)",
    Min = 10, Max = 300, Default = 80,
    Callback = function(v) Flags.FarmSpeed = v end,
})

TabMain:AddToggle({
    Name = "Auto Quest (terima misi desa otomatis kalau sepi)",
    Default = false,
    Callback = function(v) Flags.AutoQuest = v end,
})

TabMain:AddSection({ Name = "Scroll" })

TabMain:AddToggle({
    Name = "Auto Scroll (terbang & ambil scroll otomatis)",
    Default = false,
    Callback = function(v) Flags.AutoScroll = v end,
})

TabMain:AddSection({ Name = "Stat" })

TabMain:AddToggle({
    Name = "Unlimited Stamina/Chakra (client)",
    Default = false,
    Callback = function(v) Flags.InfStats = v end,
})

-- ---------- TAB: BOSS ----------
local TabBoss = Window:MakeTab({ Name = "Boss", PremiumOnly = false })

AddInfo(TabBoss, "Boss per Desa (riset wiki)",
    "Ember: Kor Gen2, Ember Fate - Obelisk: Sun Gen2, Ku Gen2, Obelisk Fate "
    .. "- Nimbus: Mao Gen2, Gai Gen2, Eagle Companion, Santa Platinum Winter, "
    .. "Nimbus Fate - Haze: Isu Gen2, Sei Gen2, Haze Fate - Jejunes: Sand "
    .. "Crawler, Chu Gen1, Apol Spirit, Jayramaki, Headless Korashi. "
    .. "Sub-map: Tempest (Lv300), Shindai Valley (Lv800), Ryuji Cave, "
    .. "Mount Maki, Vinland, Espada, Forest of Embers (Lv300).")

TabBoss:AddToggle({
    Name = "Auto Boss (cari & serang boss sampai mati)",
    Default = false,
    Callback = function(v) Flags.AutoBoss = v end,
})

TabBoss:AddSlider({
    Name = "Min HP Boss (x1000)",
    Min = 1, Max = 100, Default = 5,
    Callback = function(v) Flags.BossMinHP = v * 1000 end,
})

TabBoss:AddToggle({
    Name = "Auto Misi Boss (bossdropmission/sengoku)",
    Default = false,
    Callback = function(v) Flags.BossMission = v end,
})

TabBoss:AddButton({
    Name = "Teleport ke Boss Terdekat",
    Callback = function()
        RefreshChar()
        if not Root then return end
        local boss = FindNearestBoss(5000)
        local r = boss and GetRootOf(boss) or nil
        if r then
            HopTeleport(CFrame.lookAt(
                r.Position + Vector3.new(0, 20, 25), r.Position), 150)
        else
            pcall(function()
                game:GetService("StarterGui"):SetCore("SendNotification", {
                    Title = "Shindo Hub",
                    Text = "Boss nggak ketemu di map ini",
                    Duration = 4,
                })
            end)
        end
    end,
})

-- ---------- TAB: GERAK ----------
local TabMove = Window:MakeTab({ Name = "Gerak", PremiumOnly = false })

TabMove:AddSection({ Name = "Kecepatan" })

TabMove:AddSlider({
    Name = "WalkSpeed",
    Min = 16, Max = 500, Default = 16,
    Callback = function(v)
        Flags.WalkSpeed = v
        ApplyMovement()
    end,
})

TabMove:AddSlider({
    Name = "JumpPower",
    Min = 20, Max = 500, Default = 50,
    Callback = function(v)
        Flags.JumpPower = v
        ApplyMovement()
    end,
})

TabMove:AddToggle({
    Name = "Kunci Speed/Jump (anti reset game)",
    Default = false,
    Callback = function(v) Flags.LockMove = v end,
})

TabMove:AddSection({ Name = "Terbang & Lainnya" })

TabMove:AddToggle({
    Name = "Infinite Jump",
    Default = false,
    Callback = function(v) Flags.InfJump = v end,
})

TabMove:AddToggle({
    Name = "Fly (joystick/WASD + Space naik, Shift turun)",
    Default = false,
    Callback = function(v)
        Flags.Fly = v
        if v then StartFly() else StopFly() end
    end,
})

TabMove:AddSlider({
    Name = "Fly Speed",
    Min = 10, Max = 300, Default = 75,
    Callback = function(v) Flags.FlySpeed = v end,
})

-- Keybind fly (nama method beda-beda antar versi Orion, dicoba dua-duanya)
local bindArgs = {
    Name = "Fly Toggle Keybind (H)",
    Default = Enum.KeyCode.H,
    Hold = false,
    Callback = function()
        Flags.Fly = not Flags.Fly
        if Flags.Fly then StartFly() else StopFly() end
    end,
}
local okBind = pcall(function() TabMove:AddKeybind(bindArgs) end)
if not okBind then
    pcall(function() TabMove:AddBind(bindArgs) end)
end

TabMove:AddToggle({
    Name = "Noclip (tembus tembok)",
    Default = false,
    Callback = function(v) Flags.Noclip = v end,
})

-- ---------- TAB: TELEPORT ----------
local TabTP = Window:MakeTab({ Name = "Teleport", PremiumOnly = false })

TabTP:AddSection({ Name = "Lokasi Map" })

local selectedLocation = nil
local ddLocations = TabTP:AddDropdown({
    Name = "Lokasi Map (scan otomatis)",
    Default = GetLocationList()[1] or "",
    Options = GetLocationList(),
    Callback = function(v) selectedLocation = v end,
})

TabTP:AddButton({
    Name = "Refresh Lokasi",
    Callback = function()
        selectedLocation = nil
        RefreshDropdown(ddLocations, GetLocationList())
    end,
})

TabTP:AddButton({
    Name = "Teleport ke Lokasi",
    Callback = function()
        if selectedLocation then
            TeleportToLocation(selectedLocation)
        end
    end,
})

TabTP:AddSection({ Name = "Teleport Pemain" })

local selectedPlayer = nil
local ddPlayers = TabTP:AddDropdown({
    Name = "Pilih Pemain",
    Default = GetPlayerNames()[1] or "",
    Options = GetPlayerNames(),
    Callback = function(v) selectedPlayer = v end,
})

TabTP:AddButton({
    Name = "Refresh Daftar Pemain",
    Callback = function()
        selectedPlayer = nil
        RefreshDropdown(ddPlayers, GetPlayerNames())
    end,
})

TabTP:AddButton({
    Name = "Teleport ke Pemain",
    Callback = function()
        RefreshChar()
        if not Root then return end
        pcall(function()
            local plr = Players:FindFirstChild(tostring(selectedPlayer))
            if plr and plr.Character then
                local t = GetRootOf(plr.Character)
                if t then
                    Root.CFrame = t.CFrame + Vector3.new(0, 3, 0)
                end
            end
        end)
    end,
})

TabTP:AddSection({ Name = "Lokasi Tersimpan" })

local savedNameInput = ""
local selectedSaved = nil

TabTP:AddTextbox({
    Name = "Nama Lokasi Baru",
    Default = "",
    TextDisappear = false,
    Callback = function(t) savedNameInput = tostring(t) end,
})

local ddSaved
local function RefreshSavedDropdown()
    local names = {}
    for name in pairs(savedLocations) do
        table.insert(names, name)
    end
    table.sort(names)
    if #names == 0 then
        names = { "(kosong)" }
    end
    RefreshDropdown(ddSaved, names)
end

ddSaved = TabTP:AddDropdown({
    Name = "Lokasi Tersimpan",
    Default = "(kosong)",
    Options = { "(kosong)" },
    Callback = function(v) selectedSaved = v end,
})

TabTP:AddButton({
    Name = "Simpan Posisi Saat Ini",
    Callback = function()
        RefreshChar()
        if Root and savedNameInput ~= "" then
            savedLocations[savedNameInput] = Root.CFrame
            RefreshSavedDropdown()
        end
    end,
})

TabTP:AddButton({
    Name = "Teleport ke Lokasi Tersimpan",
    Callback = function()
        RefreshChar()
        if Root and selectedSaved and savedLocations[selectedSaved] then
            Root.CFrame = savedLocations[selectedSaved]
        end
    end,
})

TabTP:AddButton({
    Name = "Hapus Lokasi Terpilih",
    Callback = function()
        if selectedSaved then
            savedLocations[selectedSaved] = nil
            selectedSaved = nil
            RefreshSavedDropdown()
        end
    end,
})

-- ---------- TAB: VISUAL ----------
local TabVis = Window:MakeTab({ Name = "Visual", PremiumOnly = false })

TabVis:AddToggle({
    Name = "ESP Pemain",
    Default = false,
    Callback = function(v)
        Flags.ESPPlayers = v
        if not v then RemovePlayerESP() end
    end,
})

TabVis:AddToggle({
    Name = "ESP Musuh/NPC",
    Default = false,
    Callback = function(v)
        Flags.ESPEnemies = v
        if not v then RemoveEnemyESP() end
    end,
})

TabVis:AddSection({ Name = "Performa" })

TabVis:AddToggle({
    Name = "FPS Boost (matikan partikel & shadow)",
    Default = false,
    Callback = function(v)
        Flags.FPSBoost = v
        ApplyFPSBoost(v)
    end,
})

TabVis:AddToggle({
    Name = "Hapus Tekstur Map (map jadi polos)",
    Default = false,
    Callback = function(v)
        Flags.NoTexture = v
        ApplyNoTexture(v)
    end,
})

-- ---------- TAB: SPIN ----------
local TabSpin = Window:MakeTab({ Name = "Spin", PremiumOnly = false })

AddInfo(TabSpin, "Cara Pakai Auto Spin",
    "1. Buka menu Spin yang diinginkan di game (Bloodline/Element/Sub). "
    .. "2. Isi kata kunci sesuai teks tombol (default: spin). "
    .. "3. Nyalakan Auto Spin. Auto Confirm akan klik tombol confirm/yes/ok otomatis.")

TabSpin:AddTextbox({
    Name = "Kata Kunci Tombol",
    Default = "spin",
    TextDisappear = false,
    Callback = function(t) Flags.SpinPattern = tostring(t) end,
})

TabSpin:AddSlider({
    Name = "Jeda Spin (x0.1 detik)",
    Min = 5, Max = 100, Default = 15,
    Callback = function(v) Flags.SpinDelay = v / 10 end,
})

TabSpin:AddToggle({
    Name = "Auto Spin",
    Default = false,
    Callback = function(v) Flags.AutoSpin = v end,
})

TabSpin:AddToggle({
    Name = "Auto Confirm (yes/confirm/ok)",
    Default = false,
    Callback = function(v) Flags.AutoConfirm = v end,
})

-- ---------- TAB: LAINNYA ----------
local TabMisc = Window:MakeTab({ Name = "Lainnya", PremiumOnly = false })

TabMisc:AddToggle({
    Name = "Anti AFK",
    Default = true,
    Callback = function(v) Flags.AntiAFK = v end,
})

TabMisc:AddSection({ Name = "Server" })

TabMisc:AddButton({
    Name = "Server Hop (pindah server)",
    Callback = ServerHop,
})

TabMisc:AddButton({
    Name = "Rejoin (masuk ulang server)",
    Callback = function()
        pcall(function()
            TeleportService:Teleport(PlaceId, LocalPlayer)
        end)
    end,
})

TabMisc:AddSection({ Name = "Karakter" })

TabMisc:AddButton({
    Name = "Reset Karakter",
    Callback = function()
        RefreshChar()
        if Humanoid then
            pcall(function() Humanoid.Health = 0 end)
        end
    end,
})

TabMisc:AddSection({ Name = "Script" })

TabMisc:AddButton({
    Name = "Hancurkan Script & UI",
    Callback = function()
        Flags.AutoAttack = false
        Flags.AutoFarm = false
        Flags.AutoScroll = false
        Flags.AutoQuest = false
        Flags.AutoBoss = false
        Flags.BossMission = false
        Flags.AutoTarget = false
        Flags.InfStats = false
        Flags.InfJump = false
        Flags.Noclip = false
        Flags.Fly = false
        Flags.ESPPlayers = false
        Flags.ESPEnemies = false
        Flags.AutoSpin = false
        Flags.AutoConfirm = false
        Flags.LockMove = false
        FarmTarget = nil
        BossTarget = nil
        StopHover()
        StopFly()
        RemovePlayerESP()
        RemoveEnemyESP()
        ApplyFPSBoost(false)
        ApplyNoTexture(false)
        if getgenv then
            getgenv().SHINDO_HUB_LOADED = nil
        end
        OrionLib:Destroy()
    end,
})

AddInfo(TabMisc, "Info",
    "Shindo Life Hub v1.2 - DELTA Edition. Fitur farm/misi/boss dibuat dari "
    .. "riset struktur game (missiongivers, CLIENTTALK, scroll ClickDetector, "
    .. "boss wiki per desa) + fallback generic supaya tahan update game. "
    .. "Gunakan dengan bijak, risiko ban ditanggung sendiri.")

-- ================= INIT =================
OrionLib:Init()

pcall(function()
    OrionLib:MakeNotification({
        Name = "Shindo Life Hub",
        Content = "Berhasil dimuat! Buka tab Utama untuk mulai.",
        Image = "rbxassetid://4483345998",
        Time = 4,
    })
end)

print("[ShindoHub] Loaded sukses. PlaceId: " .. tostring(PlaceId))
