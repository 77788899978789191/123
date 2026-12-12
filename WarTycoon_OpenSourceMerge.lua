

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local VirtualInput = game:GetService("VirtualInputManager")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local LP = Players.LocalPlayer
local ScriptAlive = true
local Connections = {}

local function trackConnection(conn)
    if conn then Connections[#Connections + 1] = conn end
    return conn
end

local function onHeartbeat(fn)
    return trackConnection(RunService.Heartbeat:Connect(fn))
end

local function onRender(fn)
    return trackConnection(RunService.RenderStepped:Connect(fn))
end

local function onStepped(fn)
    return trackConnection(RunService.Stepped:Connect(fn))
end

local function connect(signal, fn)
    return trackConnection(signal:Connect(fn))
end

-- =====================================================================
-- [2026-12 兼容核心]
-- 游戏更新后：队伍判定改为 SquadIndex / MG_Team 属性；
-- 弹道改为 ACS_Client.ACS_Framework.Shoot -> CreateBullet；
-- 载具使用 CollectionService 的 HeatseekSeat 标签 + Params.VehicleHealth。
-- =====================================================================
local CollectionService = game:GetService("CollectionService")

local function isInstance(v)
    if typeof then return typeof(v) == "Instance" end
    return type(v) == "userdata"
end

local function sameTeam(p)
    if not p or p == LP then return false end
    local a, b = LP:GetAttribute("SquadIndex"), p:GetAttribute("SquadIndex")
    if a ~= nil and b ~= nil and a == b then return true end
    local ta, tb = LP:GetAttribute("MG_Team"), p:GetAttribute("MG_Team")
    if ta ~= nil and tb ~= nil and ta == tb then return true end
    if LP.Team ~= nil and p.Team == LP.Team then return true end
    return false
end

local npcCache = {}

local function getShellsFolder()
    return workspace:FindFirstChild("CosmeticShellsFolder")
end

local function getSeatOccupantPlayer(seat)
    if seat and seat.Occupant then
        return Players:GetPlayerFromCharacter(seat.Occupant.Parent)
    end
    return nil
end

-- [2026 载具识别] HeatseekSeat 标签 + Params.VehicleHealth
local function getMyVehicle()
    local c = LP.Character
    local h = c and c:FindFirstChild("Humanoid")
    local seat = h and h.SeatPart
    return seat and seat:FindFirstAncestorOfClass("Model") or nil
end

local function getVehicleRecords()
    local out = {}
    local seen = {}
    for _, seat in ipairs(CollectionService:GetTagged("HeatseekSeat")) do
        local model = seat:FindFirstAncestorOfClass("Model")
        if model and not seen[model] then
            local params = model:FindFirstChild("Params")
            local hp = params and params:FindFirstChild("VehicleHealth")
            if not hp or (hp:IsA("ValueBase") and hp.Value > 0) then
                seen[model] = true
                out[#out + 1] = {
                    model = model, seat = seat, health = hp,
                    root = model.PrimaryPart or seat,
                    player = getSeatOccupantPlayer(seat),
                }
            end
        end
    end
    if #out == 0 then
        -- 旧版兼容：Game Systems 载具目录
        local gs = workspace:FindFirstChild("Game Systems")
        if gs then
            for _, name in ipairs({
                "Gunship Workspace", "Plane Workspace", "Tank Workspace", "Boat Workspace",
                "Drone Workspace", "Helicopter Workspace", "RC Workspace", "Vehicle Workspace",
                "Hovercraft Workspace", "Submarine Workspace",
            }) do
                local folder = gs:FindFirstChild(name)
                if folder then
                    for _, model in ipairs(folder:GetChildren()) do
                        if model:IsA("Model") then
                            local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
                            if part then
                                out[#out + 1] = {model = model, root = part}
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

if getgenv then
    local okGen, gen = pcall(getgenv)
    if okGen and type(gen) == "table" and type(gen.WT_Merge_Unload) == "function" then
        pcall(gen.WT_Merge_Unload)
    end
end

local setFreecam, setSpectate, setAntiRagdoll, teleportCoords, teleportMouse, respawnCharacter

local function loadRayfield()
    local urls = {
        "https://sirius.menu/rayfield",
        "https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/main/source.lua",
    }
    for _, url in ipairs(urls) do
        local ok, res = pcall(function()
            return loadstring(game:HttpGet(url))()
        end)
        if ok and type(res) == "table" then return res end
    end
    return nil
end

local Rayfield = loadRayfield()
if not Rayfield then
    error("[WT Merge] Rayfield UI 加载失败，请检查执行器是否允许 HttpGet。")
end

local S = {
    
    walkEnabled = false, walkValue = 16,   
    jumpEnabled = false, jumpValue = 50,   
    
    fly = false, flySpeed = 70,            
    noclip = false,                      
    
    aimbot = false, aimFov = 150, aimTeamCheck = true, aimWhitelist = {},
    aimPart = "Head", aimSmooth = 0, aimWall = false, aimPrediction = 0, aimMaxDist = 1200,
    aimNpc = true,                                       
    silent = false, silentFov = 300, silentWall = true,   
    silentTeam = false, silentPart = "Head", silentChance = 100, silentPrediction = 0,
    hitboxOn = false, hitboxSize = 2,                    
    headHitbox = false, headSize = 1.2, headTeamCheck = true,  
    noRecoil = false,                                    
    noSpread = false, noSway = false, noDrop = false,
    aura = false, auraRadius = 30, auraRate = 0.2, auraTeamCheck = true, auraWeaponOnly = false,  
    rpgAuto = false, rpgRate = 2, rpgVehicles = true,
    rpgFov = 300, rpgMaxDist = 5000, rpgTeamCheck = false, rpgVisible = true,
    rpgPrediction = true, rpgInstant = true, rpgAutoFire = true, rocketAim = false,
    instantBullets = false,
    triggerBot = false, triggerFov = 100, triggerRate = 0.15,
    rapidFire = false, rapidRate = 8,
    
    esp = false, espColor = Color3.fromRGB(255, 60, 60), espTeamCheck = true,
    espDraw = false, espBox = true, espName = true, espDist = true, espHealth = true, espTracer = false, espMaxDist = 1200,
    espVehicles = false, espCrates = false,              
    skeletonEsp = false, hitLogs = false,
    fovCircle = false, crosshair = false, watermark = false,
    hudFps = false, hudPing = false, hudSpeed = false, hudCoords = false, hudPlayers = false,
    fullbright = false, camFovOn = false, camFov = 70,
    
    autoFarm = false, farmFilter = "全部",               
    autoCollect = false,                                 
    autoBuild = false, buildDelay = 5,                   
    autoBuy = false,                                     
    autoPick = false, armorTier = "Level 4 Armor",       
    autoCapture = false,                                 
    autoRebirth = false,                                 
    autoHeal = false, healThreshold = 50,
    autoRepair = false, autoGradient = false,  
    autoCrate = false, autoDaily = false,                
    lowGraphic = false,                                  
    
    infJump = false, antiFling = false, freeze = false, antiAfk = false,
    infStamina = false, noOxygen = false, noFall = false, sprintGun = false,
    freecam = false, spectate = false, autoFollow = false, antiRagdoll = false,
    antiVoid = false, clickTp = false,
    autoQuest = false, autoSpin = false, autoUpgrade = false, autoSell = false,
    joinNotify = false, keepGunWater = false,
    gravityOn = false, gravityScale = 1, timeOn = false, clockTime = 14,
    waypoint = nil,
    
    skipFriends = false,
    silentExtend = false, autoFlares = false,
    weaponEsp = false, espBoxFill = false, espHealthText = false,
    chamsFill = 0.5, chamsOutline = 0, tracerOrigin = "顶部",
    autoDrones = false, autoOpenDoors = false, offScreenArrow = false,
    bhop = false,
    vehSpeed = false, vehSpeedValue = 150, vehFly = false,
    antiAim = false, autoEquip = false, espHasGun = false, npcEsp = false,
    uiScale = 1,
}

local LANG = "zh"
local I18N = {
    en = {
        ["瞄准 NPC（士兵/敌人）"] = "Aim NPCs (soldiers)",
        ["通用工具"] = "Universal Tools",
        ["防坠落虚空"] = "Anti-Void",
        ["Ctrl + 点击传送"] = "Ctrl + Click Teleport",
        ["RPG Silent Aim（静默锁定）"] = "RPG Silent Aim",
        ["RPG 自动开火"] = "RPG Auto Fire",
        ["RPG 最大距离"] = "RPG Max Distance",
        ["RPG 弹道预判"] = "RPG Prediction",
        ["RPG 秒杀命中（即时爆炸）"] = "RPG Instant Explosion",
        ["RPG 仅可见目标"] = "RPG Visible Only",
        ["RPG 队伍检查"] = "RPG Team Check",
        ["Mig-23 火箭静默（S-8）"] = "Mig-23 Rocket Silent (S-8)",
        ["RPG 参数基准（2026 ACS）"] = "RPG Reference (2026 ACS)",
        ["Instant Bullets（即时命中）"] = "Instant Bullets",
        ["重新注入瞄准核心（Silent/RPG）"] = "Re-inject Aim Core",
        ["No Recoil（无后坐/无扩散/无晃动/无下坠）"] = "No Recoil / Spread / Sway / Drop",
        ["歌单导入"] = "Playlist Import",
        ["支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"] = "Supports NetEase playlist/song links, QQ/Kugou/Soda song pages, or \"Title - Artist\" lists separated by commas or new lines.",
        ["歌单链接或歌名列表"] = "Playlist link or song list",
        ["导入并匹配"] = "Import & Match",
        ["从剪贴板导入"] = "Import from Clipboard",
        ["剪贴板为空"] = "Clipboard is empty",
        ["匹配完成"] = "Match complete",
        ["未匹配到公开音频"] = "No public audio matched",
        ["音乐库"] = "Music Library",
        ["全部曲目"] = "All Tracks",
        ["搜索歌曲"] = "Search Song",
        ["输入歌名或歌手"] = "Enter song or artist",
        ["搜索并播放"] = "Search & Play",
        ["已找到"] = "Found",
        ["未找到公开音频"] = "No public audio found",
        ["已切换音乐库"] = "Library switched",
        ["音乐"] = "Music",
        ["播放器"] = "Player",
        ["正在播放"] = "Now Playing",
        ["未播放"] = "Nothing playing",
        ["播放 / 暂停"] = "Play / Pause",
        ["上一首"] = "Previous",
        ["下一首"] = "Next",
        ["停止"] = "Stop",
        ["音量"] = "Volume",
        ["单曲循环"] = "Loop One",
        ["随机播放"] = "Shuffle",
        ["自定义"] = "Custom",
        ["自定义音频 ID"] = "Custom Audio ID",
        ["播放该 ID"] = "Play this ID",
        ["请输入音频 ID"] = "Enter an audio ID",
        ["在线歌单"] = "Online Playlist",
        ["在线歌单地址"] = "Playlist URL",
        ["未配置歌单地址"] = "Not configured",
        ["更新在线歌单"] = "Update Online Playlist",
        ["恢复内置歌单"] = "Restore Built-in",
        ["已恢复内置歌单"] = "Built-in playlist restored",
        ["未配置在线歌单"] = "No online playlist configured",
        ["下载失败"] = "Download failed",
        ["歌单格式错误"] = "Invalid playlist format",
        ["歌单为空"] = "Playlist is empty",
        ["已更新曲目"] = "Tracks updated",
        ["战斗"] = "Combat",
        ["视觉"] = "Visuals",
        ["移动"] = "Movement",
        ["HUD 与视角"] = "HUD & Camera",
        ["主流战斗（5 项必须功能）"] = "Core Combat (5 Essentials)",
        ["RPG 与射击强化"] = "RPG & Shooting",
        ["Gun Mods（Austin/nobulem 主流项）"] = "Gun Mods",
        ["2026 主流新增（Blackhawk / gamemodx）"] = "2026 Additions 1",
        ["Silent Aim 进阶 [S12]"] = "Silent Aim Advanced",
        ["Aimbot 进阶"] = "Aimbot Advanced",
        ["扳机 / 连发 / 换弹"] = "Trigger / Rapid / Reload",
        ["Hitbox 进阶"] = "Hitbox Advanced",
        ["Kill Aura 进阶"] = "Kill Aura Advanced",
        ["人物透视"] = "Player ESP",
        ["Drawing ESP（方框/名字/距离/血条/射线）"] = "Drawing ESP",
        ["2026 主流新增（gamemodx / rbxscripts）"] = "2026 Additions 2",
        ["高级视觉"] = "Advanced Visuals",
        ["世界透视"] = "World ESP",
        ["屏幕"] = "Screen",
        ["光照 / 相机"] = "Lighting / Camera",
        ["HUD（默认关闭）"] = "HUD (Off By Default)",
        ["视角"] = "Camera",
        ["坐标与传送"] = "Coords & Teleport",
        ["资源与产业"] = "Resources & Tycoon",
        ["2026 主流新增（Blackhawk / MLoader）"] = "2026 Additions 3",
        ["农场进阶 [S10]+[S11]"] = "Farm Advanced",
        ["角色"] = "Character",
        ["位移"] = "Movement",
        ["2026 主流新增（Kazz / DevDesert / BSMT）"] = "2026 Additions 4",
        ["移动进阶 [S9]"] = "Movement Advanced",
        ["传送扩展"] = "Teleport Extended",
        ["性能与辅助"] = "Performance & Utility",
        ["娱乐 / 世界"] = "Fun / World",
        ["热键"] = "Hotkeys",
        ["危险区"] = "Danger Zone",
        ["农场"] = "Farm",
        ["其他"] = "Misc",
        ["Silent Aim 墙体检测"] = "Silent Aim Wall Check",
        ["重新注入 Silent Aim"] = "Re-inject Silent Aim",
        ["Aimbot 队伍检查"] = "Aimbot Team Check",
        ["Kill Aura 半径"] = "Kill Aura Radius",
        ["Kill Aura 间隔"] = "Kill Aura Interval",
        ["RPG 射速"] = "RPG Fire Rate",
        ["RPG 优先打载具"] = "RPG Vehicles First",
        ["Hitbox 放大"] = "Hitbox Expander",
        ["Hitbox 大小"] = "Hitbox Size",
        ["Multi Target 数量"] = "Multi Target Count",
        ["Silent Aim 队伍检查"] = "Silent Aim Team Check",
        ["Silent Aim 命中部位"] = "Silent Aim Hit Part",
        ["Silent Aim 命中率"] = "Silent Aim Hit Chance",
        ["Silent Aim 预判"] = "Silent Aim Prediction",
        ["Aimbot 平滑度"] = "Aimbot Smoothness",
        ["Aimbot 命中部位"] = "Aimbot Hit Part",
        ["Aimbot 墙体检测"] = "Aimbot Wall Check",
        ["Aimbot 预判"] = "Aimbot Prediction",
        ["Aimbot 最大距离"] = "Aimbot Max Distance",
        ["Trigger 间隔"] = "Trigger Interval",
        ["连发速度"] = "Rapid Fire Speed",
        ["Head Hitbox 大小"] = "Head Hitbox Size",
        ["Head Hitbox 队伍检查"] = "Head Hitbox Team Check",
        ["Kill Aura 队伍检查"] = "Kill Aura Team Check",
        ["Kill Aura 仅持枪时"] = "Kill Aura Only With Gun",
        ["ESP 颜色"] = "ESP Color",
        ["ESP 队伍检查"] = "ESP Team Check",
        ["ESP 方框"] = "ESP Box",
        ["ESP 名字"] = "ESP Name",
        ["ESP 距离"] = "ESP Distance",
        ["ESP 血条"] = "ESP Health Bar",
        ["ESP 射线"] = "ESP Tracer",
        ["ESP 最大距离"] = "ESP Max Distance",
        ["ESP 方框填充"] = "ESP Box Fill",
        ["血量文本"] = "Health Text",
        ["Chams 填充透明度"] = "Chams Fill Transparency",
        ["Chams 描边透明度"] = "Chams Outline Transparency",
        ["Tracer 起点"] = "Tracer Origin",
        ["ESP 仅显示持枪玩家"] = "ESP Armed Only",
        ["载具 ESP"] = "Vehicle ESP",
        ["箱子 ESP"] = "Crate ESP",
        ["FOV 圈"] = "FOV Circle",
        ["准星"] = "Crosshair",
        ["水印（FPS/人数）"] = "Watermark (FPS/Players)",
        ["修改相机 FOV"] = "Camera FOV",
        ["相机 FOV 数值"] = "Camera FOV Value",
        ["FPS 显示"] = "Show FPS",
        ["Ping 显示"] = "Show Ping",
        ["速度表 HUD"] = "Speed HUD",
        ["坐标 HUD"] = "Coords HUD",
        ["玩家数 HUD"] = "Player Count HUD",
        ["Freecam 自由视角"] = "Freecam",
        ["观战目标玩家"] = "Spectate Player",
        ["自动跟随目标"] = "Auto Follow Target",
        ["目标坐标（X,Y,Z）"] = "Target Coords (X,Y,Z)",
        ["传送到坐标"] = "Teleport To Coords",
        ["传送到鼠标位置"] = "Teleport To Mouse",
        ["立即重生"] = "Respawn Now",
        ["重置农场记录"] = "Reset Farm Records",
        ["Auto Build 等待"] = "Auto Build Delay",
        ["护甲档位"] = "Armor Tier",
        ["一键补给并返回"] = "Resupply & Return",
        ["Auto Farm 资源过滤"] = "Auto Farm Filter",
        ["Auto Heal 触发血线"] = "Auto Heal Threshold",
        ["WalkSpeed 数值"] = "WalkSpeed Value",
        ["JumpHeight 数值"] = "JumpHeight Value",
        ["Fly 速度"] = "Fly Speed",
        ["目标玩家名"] = "Target Player Name",
        ["传送到目标身后"] = "Teleport Behind Player",
        ["瞬移回基地"] = "Teleport To Base",
        ["载具速度"] = "Vehicle Speed Value",
        ["传送到占领点"] = "Teleport To Capture Point",
        ["传送到随机箱子"] = "Teleport To Random Crate",
        ["保存当前位置为路径点"] = "Save Waypoint",
        ["传回已保存路径点"] = "Load Waypoint",
        ["加入自瞄白名单"] = "Add Aim Whitelist",
        ["移出自瞄白名单"] = "Remove Aim Whitelist",
        ["低画质模式（不可逆）"] = "Low Graphics (Permanent)",
        ["清理脚本缓存"] = "Clear Script Cache",
        ["治疗最近盟友（按 E）"] = "Heal Nearest Ally (E)",
        ["维修基地（按 R）"] = "Repair Base (R)",
        ["运行环境自检"] = "Environment Diagnostics",
        ["重进当前服务器"] = "Rejoin Server",
        ["服务器跳转（找有空位的服）"] = "Server Hop",
        ["玩家加入/离开通知"] = "Join/Leave Notify",
        ["重力控制"] = "Gravity Control",
        ["重力倍数"] = "Gravity Multiplier",
        ["时间控制"] = "Time Control",
        ["播放舞蹈动作"] = "Play Dance Emote",
        ["卸载脚本并还原状态"] = "Unload & Restore",
        ["正在装配 13 个开源模块"] = "Loading 13 open-source modules",
        ["界面语言"] = "Language",
        ["界面字号"] = "UI Font Scale",
        ["语言 / Language"] = "Language",
        ["快捷键（不占用聊天输入）"] = "Hotkeys (ignored while typing)",
        ["Infinite Jump（无限跳）"] = "Infinite Jump",
        ["Multi Target（多目标依次开火）"] = "Multi Target",
        ["No Sway（无晃动）"] = "No Sway",
        ["Auto Collect（自动收钱）"] = "Auto Collect",
        ["Vehicle Speed（载具加速）"] = "Vehicle Speed",
        ["Auto Repair（基地墙低血自动修）"] = "Auto Repair",
        ["Fast Bullets（高速弹）"] = "Fast Bullets",
        ["Always Chambered（始终上膛）"] = "Always Chambered",
        ["Extended Silent Aim（忽略 FOV 全屏命中）"] = "Extended Silent Aim",
        ["Auto Farm（油桶/补给箱）"] = "Auto Farm",
        ["Rage Mode（无视 FOV 与墙体）"] = "Rage Mode",
        ["No Spread（无扩散）"] = "No Spread",
        ["Skeleton ESP（骨骼透视）"] = "Skeleton ESP",
        ["Auto Upgrade（自动点升级）"] = "Auto Upgrade",
        ["No Recoil（无后坐/无扩散）"] = "No Recoil",
        ["Vehicle Fly（载具飞行）"] = "Vehicle Fly",
        ["Auto Daily（自动领每日）"] = "Auto Daily",
        ["Kill Aura（近身自动开火）"] = "Kill Aura",
        ["Auto Open Doors（自动开门）"] = "Auto Open Doors",
        ["Vehicle Aim（载具武器自动瞄准）"] = "Vehicle Aim",
        ["Aimbot（镜头自瞄）"] = "Aimbot",
        ["Wallbang（穿墙开火）"] = "Wallbang",
        ["Auto Armor（自动回基地穿甲）"] = "Auto Armor",
        ["Auto Quest（自动领任务/奖励）"] = "Auto Quest",
        ["Anti-Ragdoll（防倒地）"] = "Anti-Ragdoll",
        ["No Oxygen Drain（水下氧气不减）"] = "No Oxygen Drain",
        ["Bhop（自动连跳）"] = "Bhop",
        ["No Fall Damage（落地回血）"] = "No Fall Damage",
        ["Auto Farm Drones（自动打无人机）"] = "Auto Farm Drones",
        ["Anti-AFK（防挂机踢出）"] = "Anti-AFK",
        ["God Mode（客户端无敌回血）"] = "God Mode",
        ["Anti-Fling（防甩飞）"] = "Anti-Fling",
        ["RPG Spam（全体连发）"] = "RPG Spam",
        ["Auto Reload（低弹量自动换弹）"] = "Auto Reload",
        ["Hit Logs（伤害日志）"] = "Hit Logs",
        ["AutoEquip（空手自动持枪）"] = "AutoEquip",
        ["Lock-On（毒刺/标枪锁定）"] = "Lock-On",
        ["Trigger Bot（准星内自动开火）"] = "Trigger Bot",
        ["Noclip（穿墙）"] = "Noclip",
        ["Off Screen Arrow（屏幕外箭头）"] = "Off Screen Arrow",
        ["Auto Heal（低血自动治疗）"] = "Auto Heal",
        ["Shoot While Sprinting（冲刺保持持枪）"] = "Shoot While Sprinting",
        ["Weapon ESP（武器高亮）"] = "Weapon ESP",
        ["Auto Spin（自动转盘）"] = "Auto Spin",
        ["Rapid Fire（全武器连发）"] = "Rapid Fire",
        ["Head Hitbox（头部放大）"] = "Head Hitbox",
        ["Infinite Ammo（无限弹药）"] = "Infinite Ammo",
        ["Auto Pick（自动穿甲/拾取武器）"] = "Auto Pick",
        ["Auto Buy（自动购买按钮）"] = "Auto Buy",
        ["Auto Steal Crate（偷箱并卖箱）"] = "Auto Steal Crate",
        ["Fullbright（全亮/去雾）"] = "Fullbright",
        ["Infinite Stamina（无限体力）"] = "Infinite Stamina",
        ["Full Auto（全自动开火）"] = "Full Auto",
        ["Freeze（冻结自身）"] = "Freeze",
        ["Delete Doors and Gates（删除门/闸门）"] = "Delete Doors and Gates",
        ["No Bullet Drop（无弹道下坠）"] = "No Bullet Drop",
        ["ESP（人物高亮）"] = "ESP",
        ["Fly（WASD 飞行）"] = "Fly",
        ["Infinite Range（无限射程）"] = "Infinite Range",
        ["Silent Aim（静默瞄准）"] = "Silent Aim",
        ["Auto Gradient（按价格买梯度）"] = "Auto Gradient",
        ["Auto Build（自动建造）"] = "Auto Build",
        ["Auto Sell（自动卖物品）"] = "Auto Sell",
        ["Anti-Aim（随机朝向）"] = "Anti-Aim",
        ["RPG Auto（自动切 RPG 连发）"] = "RPG Auto",
        ["Keep Gun In Water（水中保持持枪）"] = "Keep Gun In Water",
        ["Kill All（对全部敌人依次开火）"] = "Kill All",
        ["Auto Flares（自动热诱弹）"] = "Auto Flares",
        ["Auto Claim Session（自动领赛季奖励）"] = "Auto Claim Session",
        ["NPC ESP（NPC 高亮）"] = "NPC ESP",
        ["Auto Rebirth（现金达标自动重生）"] = "Auto Rebirth",
        ["Auto Capture（自动占点）"] = "Auto Capture",
        ["Skip Friends（自瞄跳过好友）"] = "Skip Friends",
        ["Aimbot FOV"] = "Aimbot FOV",
        ["ClockTime"] = "ClockTime",
        ["Drawing ESP"] = "Drawing ESP",
        ["JumpHeight"] = "Jump Height",
        ["Silent Aim FOV"] = "Silent Aim FOV",
        ["Trigger FOV"] = "Trigger FOV",
        ["WalkSpeed"] = "Walk Speed",
        ["War Tycoon | OpenSource Merge v2.8"] = "War Tycoon | OpenSource Merge v2.8",
        ["RPG 参数基准（来自 ota-ux）"] = "RPG parameter baseline (from ota-ux)",
        ["伤害 120 / 爆炸半径 12 / 初速 200 / 重力 -20 / 载具伤害 300-500。本脚本只做切枪+瞄准+连发，不改弹道模块。"] = "Damage 120 / blast radius 12 / muzzle velocity 200 / gravity -20 / vehicle damage 300-500. This script only switches weapons, aims and rapid-fires; it does not modify ballistics.",
        ["观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"] = "Spectate / Auto Follow use “Target Player Name” on the Move tab; enter the full username before enabling.",
        ["RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim"] = "RightShift = Aimbot | X = ESP | F = Fly | G = God Mode | V = Silent Aim",
        ["顶部"] = "Top",
        ["底部"] = "Bottom",
        ["轻型护甲"] = "Light Armor",
        ["中型护甲"] = "Medium Armor",
        ["重型护甲"] = "Heavy Armor",
        ["特种护甲"] = "Special Armor",
        ["全部"] = "All",
        ["油桶"] = "Oil Drum",
        ["补给箱"] = "Supply Crate",
        ["Roblox 官方"] = "Roblox Official",
    },
    tw = {
        ["歌单导入"] = "歌單匯入",
        ["支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"] = "支援網易雲歌單/歌曲連結、QQ/酷狗/汽水單曲頁，或直接貼上「歌名 - 歌手」，逗號或換行分隔。",
        ["歌单链接或歌名列表"] = "歌單連結或歌名列表",
        ["导入并匹配"] = "匯入並匹配",
        ["从剪贴板导入"] = "從剪貼簿匯入",
        ["剪贴板为空"] = "剪貼簿為空",
        ["匹配完成"] = "匹配完成",
        ["未匹配到公开音频"] = "未匹配到公開音訊",
        ["音乐库"] = "音樂庫",
        ["全部曲目"] = "全部曲目",
        ["搜索歌曲"] = "搜尋歌曲",
        ["输入歌名或歌手"] = "輸入歌名或歌手",
        ["搜索并播放"] = "搜尋並播放",
        ["已找到"] = "已找到",
        ["未找到公开音频"] = "找不到公開音訊",
        ["已切换音乐库"] = "已切換音樂庫",
        ["2026 主流新增（Blackhawk / MLoader）"] = "2026 主流新增（Blackhawk / MLoader）",
        ["2026 主流新增（Blackhawk / gamemodx）"] = "2026 主流新增（Blackhawk / gamemodx）",
        ["2026 主流新增（Kazz / DevDesert / BSMT）"] = "2026 主流新增（Kazz / DevDesert / BSMT）",
        ["2026 主流新增（gamemodx / rbxscripts）"] = "2026 主流新增（gamemodx / rbxscripts）",
        ["Aimbot 命中部位"] = "Aimbot 命中部位",
        ["Aimbot 平滑度"] = "Aimbot 平滑度",
        ["Anti-Ragdoll（防倒地）"] = "Anti-Ragdoll（防倒地）",
        ["Auto Build 等待"] = "Auto Build 等待",
        ["Chams 填充透明度"] = "Chams 填充透明度",
        ["ESP 名字"] = "ESP 名字",
        ["ESP 方框"] = "ESP 方框",
        ["ESP 方框填充"] = "ESP 方框填充",
        ["ESP（人物高亮）"] = "ESP（人物高亮）",
        ["Extended Silent Aim（忽略 FOV 全屏命中）"] = "Extended Silent Aim（忽略 FOV 全屏命中）",
        ["FOV 圈"] = "FOV 圈",
        ["Fly 速度"] = "Fly 速度",
        ["Head Hitbox 大小"] = "Head Hitbox 大小",
        ["Hitbox 大小"] = "Hitbox 大小",
        ["Hitbox 放大"] = "Hitbox 放大",
        ["NPC ESP（NPC 高亮）"] = "NPC ESP（NPC 高亮）",
        ["No Fall Damage（落地回血）"] = "No Fall Damage（落地回血）",
        ["RPG 射速"] = "RPG 射速",
        ["Silent Aim 命中率"] = "Silent Aim 命中率",
        ["Silent Aim 命中部位"] = "Silent Aim 命中部位",
        ["Weapon ESP（武器高亮）"] = "Weapon ESP（武器高亮）",
        ["位移"] = "位移",
        ["其他"] = "其他",
        ["瞬移回基地"] = "瞬移回基地",
        ["立即重生"] = "立即重生",
        ["箱子 ESP"] = "箱子 ESP",
        ["角色"] = "角色",
        ["速度表 HUD"] = "速度表 HUD",
        ["重力控制"] = "重力控制",
        ["重新注入 Silent Aim"] = "重新注入 Silent Aim",
        ["音乐"] = "音樂",
        ["播放器"] = "播放器",
        ["正在播放"] = "正在播放",
        ["未播放"] = "未播放",
        ["播放 / 暂停"] = "播放 / 暫停",
        ["上一首"] = "上一首",
        ["下一首"] = "下一首",
        ["停止"] = "停止",
        ["音量"] = "音量",
        ["单曲循环"] = "單曲循環",
        ["随机播放"] = "隨機播放",
        ["自定义"] = "自訂",
        ["自定义音频 ID"] = "自訂音訊 ID",
        ["播放该 ID"] = "播放該 ID",
        ["请输入音频 ID"] = "請輸入音訊 ID",
        ["在线歌单"] = "線上歌單",
        ["在线歌单地址"] = "線上歌單網址",
        ["未配置歌单地址"] = "未設定歌單網址",
        ["更新在线歌单"] = "更新線上歌單",
        ["恢复内置歌单"] = "恢復內建歌單",
        ["已恢复内置歌单"] = "已恢復內建歌單",
        ["未配置在线歌单"] = "未設定線上歌單",
        ["下载失败"] = "下載失敗",
        ["歌单格式错误"] = "歌單格式錯誤",
        ["歌单为空"] = "歌單為空",
        ["已更新曲目"] = "已更新曲目",
        ["战斗"] = "戰鬥",
        ["视觉"] = "視覺",
        ["移动"] = "移動",
        ["HUD 与视角"] = "HUD 與視角",
        ["主流战斗（5 项必须功能）"] = "主流戰鬥（5 項必須功能）",
        ["RPG 与射击强化"] = "RPG 與射擊強化",
        ["Gun Mods（Austin/nobulem 主流项）"] = "Gun Mods（Austin/nobulem 主流項）",
        ["Silent Aim 进阶 [S12]"] = "Silent Aim 進階 [S12]",
        ["Aimbot 进阶"] = "Aimbot 進階",
        ["扳机 / 连发 / 换弹"] = "扳機 / 連發 / 換彈",
        ["Hitbox 进阶"] = "Hitbox 進階",
        ["Kill Aura 进阶"] = "Kill Aura 進階",
        ["人物透视"] = "人物透視",
        ["Drawing ESP（方框/名字/距离/血条/射线）"] = "Drawing ESP（方框/名字/距離/血條/射線）",
        ["高级视觉"] = "高階視覺",
        ["世界透视"] = "世界透視",
        ["屏幕"] = "螢幕",
        ["光照 / 相机"] = "光照 / 相機",
        ["HUD（默认关闭）"] = "HUD（預設關閉）",
        ["视角"] = "視角",
        ["坐标与传送"] = "座標與傳送",
        ["资源与产业"] = "資源與產業",
        ["农场进阶 [S10]+[S11]"] = "農場進階 [S10]+[S11]",
        ["移动进阶 [S9]"] = "移動進階 [S9]",
        ["传送扩展"] = "傳送擴充套件",
        ["性能与辅助"] = "效能與輔助",
        ["娱乐 / 世界"] = "娛樂 / 世界",
        ["热键"] = "熱鍵",
        ["危险区"] = "危險區",
        ["农场"] = "農場",
        ["Silent Aim 墙体检测"] = "Silent Aim 牆體檢測",
        ["Aimbot 队伍检查"] = "Aimbot 隊伍檢查",
        ["Kill Aura 半径"] = "Kill Aura 半徑",
        ["Kill Aura 间隔"] = "Kill Aura 間隔",
        ["RPG 优先打载具"] = "RPG 優先打載具",
        ["Multi Target 数量"] = "Multi Target 數量",
        ["Silent Aim 队伍检查"] = "Silent Aim 隊伍檢查",
        ["Silent Aim 预判"] = "Silent Aim 預判",
        ["Aimbot 墙体检测"] = "Aimbot 牆體檢測",
        ["Aimbot 预判"] = "Aimbot 預判",
        ["Aimbot 最大距离"] = "Aimbot 最大距離",
        ["Trigger 间隔"] = "Trigger 間隔",
        ["连发速度"] = "連發速度",
        ["Head Hitbox 队伍检查"] = "Head Hitbox 隊伍檢查",
        ["Kill Aura 队伍检查"] = "Kill Aura 隊伍檢查",
        ["Kill Aura 仅持枪时"] = "Kill Aura 僅持槍時",
        ["ESP 颜色"] = "ESP 顏色",
        ["ESP 队伍检查"] = "ESP 隊伍檢查",
        ["ESP 距离"] = "ESP 距離",
        ["ESP 血条"] = "ESP 血條",
        ["ESP 射线"] = "ESP 射線",
        ["ESP 最大距离"] = "ESP 最大距離",
        ["血量文本"] = "血量文字",
        ["Chams 描边透明度"] = "Chams 描邊透明度",
        ["Tracer 起点"] = "Tracer 起點",
        ["ESP 仅显示持枪玩家"] = "ESP 僅顯示持槍玩家",
        ["载具 ESP"] = "載具 ESP",
        ["准星"] = "準星",
        ["水印（FPS/人数）"] = "水印（FPS/人數）",
        ["修改相机 FOV"] = "修改相機 FOV",
        ["相机 FOV 数值"] = "相機 FOV 數值",
        ["FPS 显示"] = "FPS 顯示",
        ["Ping 显示"] = "Ping 顯示",
        ["坐标 HUD"] = "座標 HUD",
        ["玩家数 HUD"] = "玩家數 HUD",
        ["Freecam 自由视角"] = "Freecam 自由視角",
        ["观战目标玩家"] = "觀戰目標玩家",
        ["自动跟随目标"] = "自動跟隨目標",
        ["目标坐标（X,Y,Z）"] = "目標座標（X,Y,Z）",
        ["传送到坐标"] = "傳送到座標",
        ["传送到鼠标位置"] = "傳送到滑鼠位置",
        ["重置农场记录"] = "重置農場記錄",
        ["护甲档位"] = "護甲檔位",
        ["一键补给并返回"] = "一鍵補給並返回",
        ["Auto Farm 资源过滤"] = "Auto Farm 資源過濾",
        ["Auto Heal 触发血线"] = "Auto Heal 觸發血線",
        ["WalkSpeed 数值"] = "WalkSpeed 數值",
        ["JumpHeight 数值"] = "JumpHeight 數值",
        ["目标玩家名"] = "目標玩家名",
        ["传送到目标身后"] = "傳送到目標身後",
        ["载具速度"] = "載具速度",
        ["传送到占领点"] = "傳送到佔領點",
        ["传送到随机箱子"] = "傳送到隨機箱子",
        ["保存当前位置为路径点"] = "儲存當前位置為路徑點",
        ["传回已保存路径点"] = "傳回已儲存路徑點",
        ["加入自瞄白名单"] = "加入自瞄白名單",
        ["移出自瞄白名单"] = "移出自瞄白名單",
        ["低画质模式（不可逆）"] = "低畫質模式（不可逆）",
        ["清理脚本缓存"] = "清理指令碼快取",
        ["治疗最近盟友（按 E）"] = "治療最近盟友（按 E）",
        ["维修基地（按 R）"] = "維修基地（按 R）",
        ["运行环境自检"] = "執行環境自檢",
        ["重进当前服务器"] = "重進當前伺服器",
        ["服务器跳转（找有空位的服）"] = "伺服器跳轉（找有空位的服）",
        ["玩家加入/离开通知"] = "玩家加入/離開通知",
        ["重力倍数"] = "重力倍數",
        ["时间控制"] = "時間控制",
        ["播放舞蹈动作"] = "播放舞蹈動作",
        ["卸载脚本并还原状态"] = "解除安裝指令碼並還原狀態",
        ["正在装配 13 个开源模块"] = "正在裝配 13 個開源模組",
        ["界面语言"] = "介面語言",
        ["界面字号"] = "介面字號",
        ["语言 / Language"] = "語言 / Language",
        ["快捷键（不占用聊天输入）"] = "快捷鍵（不佔用聊天輸入）",
        ["Infinite Jump（无限跳）"] = "Infinite Jump（無限跳）",
        ["Multi Target（多目标依次开火）"] = "Multi Target（多目標依次開火）",
        ["No Sway（无晃动）"] = "No Sway（無晃動）",
        ["Auto Collect（自动收钱）"] = "Auto Collect（自動收錢）",
        ["Vehicle Speed（载具加速）"] = "Vehicle Speed（載具加速）",
        ["Auto Repair（基地墙低血自动修）"] = "Auto Repair（基地牆低血自動修）",
        ["Fast Bullets（高速弹）"] = "Fast Bullets（高速彈）",
        ["Always Chambered（始终上膛）"] = "Always Chambered（始終上膛）",
        ["Auto Farm（油桶/补给箱）"] = "Auto Farm（油桶/補給箱）",
        ["Rage Mode（无视 FOV 与墙体）"] = "Rage Mode（無視 FOV 與牆體）",
        ["No Spread（无扩散）"] = "No Spread（無擴散）",
        ["Skeleton ESP（骨骼透视）"] = "Skeleton ESP（骨骼透視）",
        ["Auto Upgrade（自动点升级）"] = "Auto Upgrade（自動點升級）",
        ["No Recoil（无后坐/无扩散）"] = "No Recoil（無後坐/無擴散）",
        ["Vehicle Fly（载具飞行）"] = "Vehicle Fly（載具飛行）",
        ["Auto Daily（自动领每日）"] = "Auto Daily（自動領每日）",
        ["Kill Aura（近身自动开火）"] = "Kill Aura（近身自動開火）",
        ["Auto Open Doors（自动开门）"] = "Auto Open Doors（自動開門）",
        ["Vehicle Aim（载具武器自动瞄准）"] = "Vehicle Aim（載具武器自動瞄準）",
        ["Aimbot（镜头自瞄）"] = "Aimbot（鏡頭自瞄）",
        ["Wallbang（穿墙开火）"] = "Wallbang（穿牆開火）",
        ["Auto Armor（自动回基地穿甲）"] = "Auto Armor（自動回基地穿甲）",
        ["Auto Quest（自动领任务/奖励）"] = "Auto Quest（自動領任務/獎勵）",
        ["No Oxygen Drain（水下氧气不减）"] = "No Oxygen Drain（水下氧氣不減）",
        ["Bhop（自动连跳）"] = "Bhop（自動連跳）",
        ["Auto Farm Drones（自动打无人机）"] = "Auto Farm Drones（自動打無人機）",
        ["Anti-AFK（防挂机踢出）"] = "Anti-AFK（防掛機踢出）",
        ["God Mode（客户端无敌回血）"] = "God Mode（客戶端無敵回血）",
        ["Anti-Fling（防甩飞）"] = "Anti-Fling（防甩飛）",
        ["RPG Spam（全体连发）"] = "RPG Spam（全體連發）",
        ["Auto Reload（低弹量自动换弹）"] = "Auto Reload（低彈量自動換彈）",
        ["Hit Logs（伤害日志）"] = "Hit Logs（傷害日誌）",
        ["AutoEquip（空手自动持枪）"] = "AutoEquip（空手自動持槍）",
        ["Lock-On（毒刺/标枪锁定）"] = "Lock-On（毒刺/標槍鎖定）",
        ["Trigger Bot（准星内自动开火）"] = "Trigger Bot（準星內自動開火）",
        ["Noclip（穿墙）"] = "Noclip（穿牆）",
        ["Off Screen Arrow（屏幕外箭头）"] = "Off Screen Arrow（螢幕外箭頭）",
        ["Auto Heal（低血自动治疗）"] = "Auto Heal（低血自動治療）",
        ["Shoot While Sprinting（冲刺保持持枪）"] = "Shoot While Sprinting（衝刺保持持槍）",
        ["Auto Spin（自动转盘）"] = "Auto Spin（自動轉盤）",
        ["Rapid Fire（全武器连发）"] = "Rapid Fire（全武器連發）",
        ["Head Hitbox（头部放大）"] = "Head Hitbox（頭部放大）",
        ["Infinite Ammo（无限弹药）"] = "Infinite Ammo（無限彈藥）",
        ["Auto Pick（自动穿甲/拾取武器）"] = "Auto Pick（自動穿甲/拾取武器）",
        ["Auto Buy（自动购买按钮）"] = "Auto Buy（自動購買按鈕）",
        ["Auto Steal Crate（偷箱并卖箱）"] = "Auto Steal Crate（偷箱並賣箱）",
        ["Fullbright（全亮/去雾）"] = "Fullbright（全亮/去霧）",
        ["Infinite Stamina（无限体力）"] = "Infinite Stamina（無限體力）",
        ["Full Auto（全自动开火）"] = "Full Auto（全自動開火）",
        ["Freeze（冻结自身）"] = "Freeze（凍結自身）",
        ["Delete Doors and Gates（删除门/闸门）"] = "Delete Doors and Gates（刪除門/閘門）",
        ["No Bullet Drop（无弹道下坠）"] = "No Bullet Drop（無彈道下墜）",
        ["Fly（WASD 飞行）"] = "Fly（WASD 飛行）",
        ["Infinite Range（无限射程）"] = "Infinite Range（無限射程）",
        ["Silent Aim（静默瞄准）"] = "Silent Aim（靜默瞄準）",
        ["Auto Gradient（按价格买梯度）"] = "Auto Gradient（按價格買梯度）",
        ["Auto Build（自动建造）"] = "Auto Build（自動建造）",
        ["Auto Sell（自动卖物品）"] = "Auto Sell（自動賣物品）",
        ["Anti-Aim（随机朝向）"] = "Anti-Aim（隨機朝向）",
        ["RPG Auto（自动切 RPG 连发）"] = "RPG Auto（自動切 RPG 連發）",
        ["Keep Gun In Water（水中保持持枪）"] = "Keep Gun In Water（水中保持持槍）",
        ["Kill All（对全部敌人依次开火）"] = "Kill All（對全部敵人依次開火）",
        ["Auto Flares（自动热诱弹）"] = "Auto Flares（自動熱誘彈）",
        ["Auto Claim Session（自动领赛季奖励）"] = "Auto Claim Session（自動領賽季獎勵）",
        ["Auto Rebirth（现金达标自动重生）"] = "Auto Rebirth（現金達標自動重生）",
        ["Auto Capture（自动占点）"] = "Auto Capture（自動佔點）",
        ["Skip Friends（自瞄跳过好友）"] = "Skip Friends（自瞄跳過好友）",
        ["Aimbot FOV"] = "自瞄視野",
        ["ClockTime"] = "時鐘時間",
        ["Drawing ESP"] = "繪圖 ESP",
        ["JumpHeight"] = "跳躍高度",
        ["Silent Aim FOV"] = "靜默瞄準視野",
        ["Trigger FOV"] = "扳機視野",
        ["WalkSpeed"] = "行走速度",
        ["War Tycoon | OpenSource Merge v2.8"] = "War Tycoon | OpenSource Merge v2.8",
        ["RPG 参数基准（来自 ota-ux）"] = "RPG 參數基準（來自 ota-ux）",
        ["伤害 120 / 爆炸半径 12 / 初速 200 / 重力 -20 / 载具伤害 300-500。本脚本只做切枪+瞄准+连发，不改弹道模块。"] = "傷害 120 / 爆炸半徑 12 / 初速 200 / 重力 -20 / 載具傷害 300-500。本腳本只做切槍+瞄準+連發，不改彈道模組。",
        ["观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"] = "觀戰 / 自動跟隨使用「移動」頁的「目標玩家名」，先輸入完整使用者名稱再開啟。",
        ["RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim"] = "RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim",
        ["顶部"] = "頂部",
        ["底部"] = "底部",
        ["轻型护甲"] = "輕型護甲",
        ["中型护甲"] = "中型護甲",
        ["重型护甲"] = "重型護甲",
        ["特种护甲"] = "特種護甲",
        ["全部"] = "全部",
        ["油桶"] = "油桶",
        ["补给箱"] = "補給箱",
        ["Roblox 官方"] = "Roblox 官方",
    },
    ja = {
        ["歌单导入"] = "プレイリスト読み込み",
        ["支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"] = "NetEaseのプレイリスト/曲リンク、QQ/酷狗/汽水の曲ページ、「曲名 - アーティスト」のカンマ・改行区切りに対応。",
        ["歌单链接或歌名列表"] = "プレイリストURLまたは曲名リスト",
        ["导入并匹配"] = "読み込んで照合",
        ["从剪贴板导入"] = "クリップボードから読み込む",
        ["剪贴板为空"] = "クリップボードが空です",
        ["匹配完成"] = "照合完了",
        ["未匹配到公开音频"] = "公開音声が見つかりません",
        ["音乐库"] = "音楽ライブラリ",
        ["全部曲目"] = "すべての曲",
        ["搜索歌曲"] = "曲を検索",
        ["输入歌名或歌手"] = "曲名またはアーティスト",
        ["搜索并播放"] = "検索して再生",
        ["已找到"] = "見つかりました",
        ["未找到公开音频"] = "公開音声が見つかりません",
        ["已切换音乐库"] = "ライブラリを切り替えました",
        ["音乐"] = "音楽",
        ["播放器"] = "プレイヤー",
        ["正在播放"] = "再生中",
        ["未播放"] = "未再生",
        ["播放 / 暂停"] = "再生 / 一時停止",
        ["上一首"] = "前へ",
        ["下一首"] = "次へ",
        ["停止"] = "停止",
        ["音量"] = "音量",
        ["单曲循环"] = "1曲リピート",
        ["随机播放"] = "シャッフル",
        ["自定义"] = "カスタム",
        ["自定义音频 ID"] = "カスタム音声ID",
        ["播放该 ID"] = "このIDを再生",
        ["请输入音频 ID"] = "音声IDを入力",
        ["在线歌单"] = "オンライン歌単",
        ["在线歌单地址"] = "歌単URL",
        ["未配置歌单地址"] = "歌単URL未設定",
        ["更新在线歌单"] = "オンライン歌単を更新",
        ["恢复内置歌单"] = "内蔵歌単に戻す",
        ["已恢复内置歌单"] = "内蔵歌単に戻しました",
        ["未配置在线歌单"] = "オンライン歌単未設定",
        ["下载失败"] = "ダウンロード失敗",
        ["歌单格式错误"] = "歌単形式エラー",
        ["歌单为空"] = "歌単が空です",
        ["已更新曲目"] = "曲を更新しました",
        ["战斗"] = "戦闘",
        ["视觉"] = "ビジュアル",
        ["移动"] = "移動",
        ["HUD 与视角"] = "HUDと視点",
        ["主流战斗（5 项必须功能）"] = "主流戦闘（必須5機能）",
        ["RPG 与射击强化"] = "RPGと射撃強化",
        ["Gun Mods（Austin/nobulem 主流项）"] = "ガンモッド（Austin/nobulem 定番）",
        ["2026 主流新增（Blackhawk / gamemodx）"] = "2026 新定番（Blackhawk / gamemodx）",
        ["Silent Aim 进阶 [S12]"] = "Silent Aim 上級 [S12]",
        ["Aimbot 进阶"] = "Aimbot 上級",
        ["扳机 / 连发 / 换弹"] = "トリガー / 連射 / リロード",
        ["Hitbox 进阶"] = "Hitbox 上級",
        ["Kill Aura 进阶"] = "Kill Aura 上級",
        ["人物透视"] = "プレイヤーESP",
        ["Drawing ESP（方框/名字/距离/血条/射线）"] = "Drawing ESP（ボックス/名前/距離/HPバー/トレーサー）",
        ["2026 主流新增（gamemodx / rbxscripts）"] = "2026 新定番（gamemodx / rbxscripts）",
        ["高级视觉"] = "高度なビジュアル",
        ["世界透视"] = "ワールドESP",
        ["屏幕"] = "画面",
        ["光照 / 相机"] = "ライティング / カメラ",
        ["HUD（默认关闭）"] = "HUD（初期オフ）",
        ["视角"] = "視点",
        ["坐标与传送"] = "座標とテレポート",
        ["资源与产业"] = "資源と産業",
        ["2026 主流新增（Blackhawk / MLoader）"] = "2026 新定番（Blackhawk / MLoader）",
        ["农场进阶 [S10]+[S11]"] = "農場上級 [S10]+[S11]",
        ["角色"] = "キャラクター",
        ["位移"] = "移動",
        ["2026 主流新增（Kazz / DevDesert / BSMT）"] = "2026 新定番（Kazz / DevDesert / BSMT）",
        ["移动进阶 [S9]"] = "移動上級 [S9]",
        ["传送扩展"] = "テレポート拡張",
        ["性能与辅助"] = "パフォーマンス / 補助",
        ["娱乐 / 世界"] = "お楽しみ / ワールド",
        ["热键"] = "ホットキー",
        ["危险区"] = "危険エリア",
        ["农场"] = "農場",
        ["其他"] = "その他",
        ["Silent Aim 墙体检测"] = "Silent Aim 壁判定",
        ["重新注入 Silent Aim"] = "Silent Aim 再適用",
        ["Aimbot 队伍检查"] = "Aimbot チーム判定",
        ["Kill Aura 半径"] = "Kill Aura 半径",
        ["Kill Aura 间隔"] = "Kill Aura 間隔",
        ["RPG 射速"] = "RPG 連射速度",
        ["RPG 优先打载具"] = "RPG は乗り物優先",
        ["Hitbox 放大"] = "Hitbox 拡大",
        ["Hitbox 大小"] = "Hitbox サイズ",
        ["Multi Target 数量"] = "Multi Target 人数",
        ["Silent Aim 队伍检查"] = "Silent Aim チーム判定",
        ["Silent Aim 命中部位"] = "Silent Aim 命中部位",
        ["Silent Aim 命中率"] = "Silent Aim 命中率",
        ["Silent Aim 预判"] = "Silent Aim 予測",
        ["Aimbot 平滑度"] = "Aimbot スムーズ",
        ["Aimbot 命中部位"] = "Aimbot 命中部位",
        ["Aimbot 墙体检测"] = "Aimbot 壁判定",
        ["Aimbot 预判"] = "Aimbot 予測",
        ["Aimbot 最大距离"] = "Aimbot 最大距離",
        ["Trigger 间隔"] = "Trigger 間隔",
        ["连发速度"] = "連射速度",
        ["Head Hitbox 大小"] = "Head Hitbox サイズ",
        ["Head Hitbox 队伍检查"] = "Head Hitbox チーム判定",
        ["Kill Aura 队伍检查"] = "Kill Aura チーム判定",
        ["Kill Aura 仅持枪时"] = "Kill Aura 武器所持時のみ",
        ["ESP 颜色"] = "ESP カラー",
        ["ESP 队伍检查"] = "ESP チーム判定",
        ["ESP 方框"] = "ESP ボックス",
        ["ESP 名字"] = "ESP 名前",
        ["ESP 距离"] = "ESP 距離",
        ["ESP 血条"] = "ESP HPバー",
        ["ESP 射线"] = "ESP トレーサー",
        ["ESP 最大距离"] = "ESP 最大距離",
        ["ESP 方框填充"] = "ESP ボックス塗り",
        ["血量文本"] = "HPテキスト",
        ["Chams 填充透明度"] = "Chams 塗り透明度",
        ["Chams 描边透明度"] = "Chams 輪郭透明度",
        ["Tracer 起点"] = "Tracer 起点",
        ["ESP 仅显示持枪玩家"] = "ESP 武器所持のみ表示",
        ["载具 ESP"] = "乗り物ESP",
        ["箱子 ESP"] = "箱ESP",
        ["FOV 圈"] = "FOV サークル",
        ["准星"] = "クロスヘア",
        ["水印（FPS/人数）"] = "ウォーターマーク（FPS/人数）",
        ["修改相机 FOV"] = "カメラFOV変更",
        ["相机 FOV 数值"] = "カメラFOV値",
        ["FPS 显示"] = "FPS表示",
        ["Ping 显示"] = "Ping表示",
        ["速度表 HUD"] = "速度HUD",
        ["坐标 HUD"] = "座標HUD",
        ["玩家数 HUD"] = "プレイヤー数HUD",
        ["Freecam 自由视角"] = "Freecam 自由視点",
        ["观战目标玩家"] = "観戦対象プレイヤー",
        ["自动跟随目标"] = "自動追従",
        ["目标坐标（X,Y,Z）"] = "目標座標（X,Y,Z）",
        ["传送到坐标"] = "座標へテレポート",
        ["传送到鼠标位置"] = "マウス位置へテレポート",
        ["立即重生"] = "即リスポーン",
        ["重置农场记录"] = "農場記録リセット",
        ["Auto Build 等待"] = "Auto Build 待機",
        ["护甲档位"] = "アーマー段階",
        ["一键补给并返回"] = "補給して帰還",
        ["Auto Farm 资源过滤"] = "Auto Farm 資源フィルター",
        ["Auto Heal 触发血线"] = "Auto Heal 発動HP",
        ["WalkSpeed 数值"] = "WalkSpeed 値",
        ["JumpHeight 数值"] = "JumpHeight 値",
        ["Fly 速度"] = "Fly 速度",
        ["目标玩家名"] = "対象プレイヤー名",
        ["传送到目标身后"] = "対象の背後へテレポート",
        ["瞬移回基地"] = "拠点へ戻る",
        ["载具速度"] = "乗り物速度",
        ["传送到占领点"] = "占拠地点へテレポート",
        ["传送到随机箱子"] = "ランダム箱へテレポート",
        ["保存当前位置为路径点"] = "現在地をウェイポイント保存",
        ["传回已保存路径点"] = "保存地点へ戻る",
        ["加入自瞄白名单"] = "エイムホワイトリスト追加",
        ["移出自瞄白名单"] = "エイムホワイトリスト削除",
        ["低画质模式（不可逆）"] = "低画質モード（不可逆）",
        ["清理脚本缓存"] = "スクリプトキャッシュ削除",
        ["治疗最近盟友（按 E）"] = "最寄り味方を治療（E）",
        ["维修基地（按 R）"] = "拠点修理（R）",
        ["运行环境自检"] = "環境セルフチェック",
        ["重进当前服务器"] = "現在のサーバーへ再入",
        ["服务器跳转（找有空位的服）"] = "サーバーホップ（空きあり）",
        ["玩家加入/离开通知"] = "入退室通知",
        ["重力控制"] = "重力制御",
        ["重力倍数"] = "重力倍率",
        ["时间控制"] = "時間制御",
        ["播放舞蹈动作"] = "ダンス再生",
        ["卸载脚本并还原状态"] = "アンロードして状態復元",
        ["正在装配 13 个开源模块"] = "13個のオープンソースを構築中",
        ["界面语言"] = "表示言語",
        ["界面字号"] = "UI文字サイズ",
        ["语言 / Language"] = "言語 / Language",
        ["快捷键（不占用聊天输入）"] = "ホットキー（チャット入力対象外）",
        ["Infinite Jump（无限跳）"] = "Infinite Jump（無限ジャンプ）",
        ["Multi Target（多目标依次开火）"] = "Multi Target（複数順次射撃）",
        ["No Sway（无晃动）"] = "No Sway（揺れなし）",
        ["Auto Collect（自动收钱）"] = "Auto Collect（自動回収）",
        ["Vehicle Speed（载具加速）"] = "Vehicle Speed（乗り物加速）",
        ["Auto Repair（基地墙低血自动修）"] = "Auto Repair（拠点壁自動修理）",
        ["Fast Bullets（高速弹）"] = "Fast Bullets（高速弾）",
        ["Always Chambered（始终上膛）"] = "Always Chambered（常に装填）",
        ["Extended Silent Aim（忽略 FOV 全屏命中）"] = "Extended Silent Aim（FOV無視）",
        ["Auto Farm（油桶/补给箱）"] = "Auto Farm（燃料/補給箱）",
        ["Rage Mode（无视 FOV 与墙体）"] = "Rage Mode（FOV/壁無視）",
        ["No Spread（无扩散）"] = "No Spread（拡散なし）",
        ["Skeleton ESP（骨骼透视）"] = "Skeleton ESP（骨格透視）",
        ["Auto Upgrade（自动点升级）"] = "Auto Upgrade（自動アップグレード）",
        ["No Recoil（无后坐/无扩散）"] = "No Recoil（反動/拡散なし）",
        ["Vehicle Fly（载具飞行）"] = "Vehicle Fly（乗り物飛行）",
        ["Auto Daily（自动领每日）"] = "Auto Daily（毎日報酬自動）",
        ["Kill Aura（近身自动开火）"] = "Kill Aura（近接自動射撃）",
        ["Auto Open Doors（自动开门）"] = "Auto Open Doors（自動ドア）",
        ["Vehicle Aim（载具武器自动瞄准）"] = "Vehicle Aim（乗り物武器自動照準）",
        ["Aimbot（镜头自瞄）"] = "Aimbot（カメラエイム）",
        ["Wallbang（穿墙开火）"] = "Wallbang（壁抜き射撃）",
        ["Auto Armor（自动回基地穿甲）"] = "Auto Armor（自動でアーマー）",
        ["Auto Quest（自动领任务/奖励）"] = "Auto Quest（任務/報酬自動）",
        ["Anti-Ragdoll（防倒地）"] = "Anti-Ragdoll（倒地防止）",
        ["No Oxygen Drain（水下氧气不减）"] = "No Oxygen Drain（酸素減らない）",
        ["Bhop（自动连跳）"] = "Bhop（自動連続ジャンプ）",
        ["No Fall Damage（落地回血）"] = "No Fall Damage（落下回復）",
        ["Auto Farm Drones（自动打无人机）"] = "Auto Farm Drones（ドローン自動）",
        ["Anti-AFK（防挂机踢出）"] = "Anti-AFK（AFKキック防止）",
        ["God Mode（客户端无敌回血）"] = "God Mode（クライアント無敵）",
        ["Anti-Fling（防甩飞）"] = "Anti-Fling（吹き飛ばし防止）",
        ["RPG Spam（全体连发）"] = "RPG Spam（全体連射）",
        ["Auto Reload（低弹量自动换弹）"] = "Auto Reload（残弾少で自動リロード）",
        ["Hit Logs（伤害日志）"] = "Hit Logs（ダメージログ）",
        ["AutoEquip（空手自动持枪）"] = "AutoEquip（素手で自動装備）",
        ["Lock-On（毒刺/标枪锁定）"] = "Lock-On（スティンガー/ジャベリンロック）",
        ["Trigger Bot（准星内自动开火）"] = "Trigger Bot（照準内自動射撃）",
        ["Noclip（穿墙）"] = "Noclip（壁抜け）",
        ["Off Screen Arrow（屏幕外箭头）"] = "Off Screen Arrow（画面外矢印）",
        ["Auto Heal（低血自动治疗）"] = "Auto Heal（低HP自動回復）",
        ["Shoot While Sprinting（冲刺保持持枪）"] = "Shoot While Sprinting（走りながら射撃）",
        ["Weapon ESP（武器高亮）"] = "Weapon ESP（武器ハイライト）",
        ["Auto Spin（自动转盘）"] = "Auto Spin（ルーレット自動）",
        ["Rapid Fire（全武器连发）"] = "Rapid Fire（全武器連射）",
        ["Head Hitbox（头部放大）"] = "Head Hitbox（頭部拡大）",
        ["Infinite Ammo（无限弹药）"] = "Infinite Ammo（無限弾薬）",
        ["Auto Pick（自动穿甲/拾取武器）"] = "Auto Pick（自動装備/拾得）",
        ["Auto Buy（自动购买按钮）"] = "Auto Buy（自動購入）",
        ["Auto Steal Crate（偷箱并卖箱）"] = "Auto Steal Crate（箱を盗んで売却）",
        ["Fullbright（全亮/去雾）"] = "Fullbright（全明るく/霧除去）",
        ["Infinite Stamina（无限体力）"] = "Infinite Stamina（無限スタミナ）",
        ["Full Auto（全自动开火）"] = "Full Auto（全自動射撃）",
        ["Freeze（冻结自身）"] = "Freeze（自身凍結）",
        ["Delete Doors and Gates（删除门/闸门）"] = "Delete Doors and Gates（ドア/ゲート削除）",
        ["No Bullet Drop（无弹道下坠）"] = "No Bullet Drop（弾道落下なし）",
        ["ESP（人物高亮）"] = "ESP（プレイヤーハイライト）",
        ["Fly（WASD 飞行）"] = "Fly（WASD飛行）",
        ["Infinite Range（无限射程）"] = "Infinite Range（無限射程）",
        ["Silent Aim（静默瞄准）"] = "Silent Aim（サイレントエイム）",
        ["Auto Gradient（按价格买梯度）"] = "Auto Gradient（価格で段階購入）",
        ["Auto Build（自动建造）"] = "Auto Build（自動建築）",
        ["Auto Sell（自动卖物品）"] = "Auto Sell（自動売却）",
        ["Anti-Aim（随机朝向）"] = "Anti-Aim（ランダム向き）",
        ["RPG Auto（自动切 RPG 连发）"] = "RPG Auto（RPG自動連射）",
        ["Keep Gun In Water（水中保持持枪）"] = "Keep Gun In Water（水中でも武器維持）",
        ["Kill All（对全部敌人依次开火）"] = "Kill All（全敵に順次射撃）",
        ["Auto Flares（自动热诱弹）"] = "Auto Flares（自動フレア）",
        ["Auto Claim Session（自动领赛季奖励）"] = "Auto Claim Session（シーズン報酬自動）",
        ["NPC ESP（NPC 高亮）"] = "NPC ESP（NPCハイライト）",
        ["Auto Rebirth（现金达标自动重生）"] = "Auto Rebirth（金額達成で自動転生）",
        ["Auto Capture（自动占点）"] = "Auto Capture（自動占拠）",
        ["Skip Friends（自瞄跳过好友）"] = "Skip Friends（フレンドをエイム除外）",
        ["Aimbot FOV"] = "エイムFOV",
        ["ClockTime"] = "時刻",
        ["Drawing ESP"] = "描画ESP",
        ["JumpHeight"] = "ジャンプ力",
        ["Silent Aim FOV"] = "サイレントエイムFOV",
        ["Trigger FOV"] = "トリガーFOV",
        ["WalkSpeed"] = "移動速度",
        ["War Tycoon | OpenSource Merge v2.8"] = "War Tycoon | OpenSource Merge v2.8",
        ["RPG 参数基准（来自 ota-ux）"] = "RPG パラメータ基準（ota-ux 由来）",
        ["伤害 120 / 爆炸半径 12 / 初速 200 / 重力 -20 / 载具伤害 300-500。本脚本只做切枪+瞄准+连发，不改弹道模块。"] = "ダメージ120 / 爆発半径12 / 初速200 / 重力-20 / 車両ダメージ300-500。本スクリプトは武器切替・エイム・連射のみで、弾道モジュールは変更しません。",
        ["观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"] = "スペクテイト / 自動追従は「移動」タブの「対象プレイヤー名」を使用します。先に完全なユーザー名を入力してください。",
        ["RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim"] = "RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim",
        ["顶部"] = "上部",
        ["底部"] = "下部",
        ["轻型护甲"] = "軽量アーマー",
        ["中型护甲"] = "中量アーマー",
        ["重型护甲"] = "重量アーマー",
        ["特种护甲"] = "特殊アーマー",
        ["全部"] = "すべて",
        ["油桶"] = "オイルドラム",
        ["补给箱"] = "補給箱",
        ["Roblox 官方"] = "Roblox 公式",
    },
    ru = {
        ["歌单导入"] = "Импорт плейлиста",
        ["支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"] = "Поддержка ссылок NetEase, страниц QQ/Kugou/Soda и списка «Название - Исполнитель» через запятую или с новой строки.",
        ["歌单链接或歌名列表"] = "Ссылка или список песен",
        ["导入并匹配"] = "Импорт и подбор",
        ["从剪贴板导入"] = "Импорт из буфера",
        ["剪贴板为空"] = "Буфер обмена пуст",
        ["匹配完成"] = "Подбор завершён",
        ["未匹配到公开音频"] = "Публичное аудио не найдено",
        ["音乐库"] = "Музыкальная библиотека",
        ["全部曲目"] = "Все треки",
        ["搜索歌曲"] = "Поиск песни",
        ["输入歌名或歌手"] = "Название или исполнитель",
        ["搜索并播放"] = "Найти и играть",
        ["已找到"] = "Найдено",
        ["未找到公开音频"] = "Публичное аудио не найдено",
        ["已切换音乐库"] = "Библиотека переключена",
        ["音乐"] = "Музыка",
        ["播放器"] = "Плеер",
        ["正在播放"] = "Сейчас играет",
        ["未播放"] = "Ничего не играет",
        ["播放 / 暂停"] = "Играть / Пауза",
        ["上一首"] = "Предыдущий",
        ["下一首"] = "Следующий",
        ["停止"] = "Стоп",
        ["音量"] = "Громкость",
        ["单曲循环"] = "Повтор одной",
        ["随机播放"] = "Перемешать",
        ["自定义"] = "Своё",
        ["自定义音频 ID"] = "Свой ID аудио",
        ["播放该 ID"] = "Играть этот ID",
        ["请输入音频 ID"] = "Введите ID аудио",
        ["在线歌单"] = "Онлайн-плейлист",
        ["在线歌单地址"] = "Ссылка на плейлист",
        ["未配置歌单地址"] = "Ссылка не задана",
        ["更新在线歌单"] = "Обновить плейлист",
        ["恢复内置歌单"] = "Вернуть встроенный",
        ["已恢复内置歌单"] = "Встроенный плейлист восстановлен",
        ["未配置在线歌单"] = "Онлайн-плейлист не задан",
        ["下载失败"] = "Ошибка загрузки",
        ["歌单格式错误"] = "Неверный формат",
        ["歌单为空"] = "Плейлист пуст",
        ["已更新曲目"] = "Треки обновлены",
        ["战斗"] = "Бой",
        ["视觉"] = "Визуал",
        ["移动"] = "Движение",
        ["HUD 与视角"] = "HUD и камера",
        ["主流战斗（5 项必须功能）"] = "Основной бой (5 обязательных)",
        ["RPG 与射击强化"] = "RPG и стрельба",
        ["Gun Mods（Austin/nobulem 主流项）"] = "Моды оружия (Austin/nobulem)",
        ["2026 主流新增（Blackhawk / gamemodx）"] = "Новинки 2026 (Blackhawk / gamemodx)",
        ["Silent Aim 进阶 [S12]"] = "Silent Aim PRO [S12]",
        ["Aimbot 进阶"] = "Aimbot PRO",
        ["扳机 / 连发 / 换弹"] = "Триггер / очередь / перезарядка",
        ["Hitbox 进阶"] = "Hitbox PRO",
        ["Kill Aura 进阶"] = "Kill Aura PRO",
        ["人物透视"] = "ESP игроков",
        ["Drawing ESP（方框/名字/距离/血条/射线）"] = "Drawing ESP (бокс/имя/дистанция/HP/линия)",
        ["2026 主流新增（gamemodx / rbxscripts）"] = "Новинки 2026 (gamemodx / rbxscripts)",
        ["高级视觉"] = "Продвинутая графика",
        ["世界透视"] = "ESP мира",
        ["屏幕"] = "Экран",
        ["光照 / 相机"] = "Освещение / камера",
        ["HUD（默认关闭）"] = "HUD (выкл по умолчанию)",
        ["视角"] = "Камера",
        ["坐标与传送"] = "Координаты и телепорт",
        ["资源与产业"] = "Ресурсы и производство",
        ["2026 主流新增（Blackhawk / MLoader）"] = "Новинки 2026 (Blackhawk / MLoader)",
        ["农场进阶 [S10]+[S11]"] = "Фарм PRO [S10]+[S11]",
        ["角色"] = "Персонаж",
        ["位移"] = "Перемещение",
        ["2026 主流新增（Kazz / DevDesert / BSMT）"] = "Новинки 2026 (Kazz / DevDesert / BSMT)",
        ["移动进阶 [S9]"] = "Движение PRO [S9]",
        ["传送扩展"] = "Телепорт PRO",
        ["性能与辅助"] = "Производительность / помощь",
        ["娱乐 / 世界"] = "Развлечения / мир",
        ["热键"] = "Горячие клавиши",
        ["危险区"] = "Опасная зона",
        ["农场"] = "Фарм",
        ["其他"] = "Прочее",
        ["Silent Aim 墙体检测"] = "Silent Aim: стены",
        ["重新注入 Silent Aim"] = "Перезапуск Silent Aim",
        ["Aimbot 队伍检查"] = "Aimbot: проверка команды",
        ["Kill Aura 半径"] = "Радиус Kill Aura",
        ["Kill Aura 间隔"] = "Интервал Kill Aura",
        ["RPG 射速"] = "Скорость RPG",
        ["RPG 优先打载具"] = "RPG: сначала техника",
        ["Hitbox 放大"] = "Увеличение Hitbox",
        ["Hitbox 大小"] = "Размер Hitbox",
        ["Multi Target 数量"] = "Кол-во целей Multi Target",
        ["Silent Aim 队伍检查"] = "Silent Aim: проверка команды",
        ["Silent Aim 命中部位"] = "Silent Aim: часть тела",
        ["Silent Aim 命中率"] = "Silent Aim: шанс",
        ["Silent Aim 预判"] = "Silent Aim: предсказание",
        ["Aimbot 平滑度"] = "Aimbot: плавность",
        ["Aimbot 命中部位"] = "Aimbot: часть тела",
        ["Aimbot 墙体检测"] = "Aimbot: стены",
        ["Aimbot 预判"] = "Aimbot: предсказание",
        ["Aimbot 最大距离"] = "Aimbot: макс. дистанция",
        ["Trigger 间隔"] = "Интервал триггера",
        ["连发速度"] = "Скорость очереди",
        ["Head Hitbox 大小"] = "Размер Head Hitbox",
        ["Head Hitbox 队伍检查"] = "Head Hitbox: команда",
        ["Kill Aura 队伍检查"] = "Kill Aura: команда",
        ["Kill Aura 仅持枪时"] = "Kill Aura: только с оружием",
        ["ESP 颜色"] = "Цвет ESP",
        ["ESP 队伍检查"] = "ESP: проверка команды",
        ["ESP 方框"] = "ESP: бокс",
        ["ESP 名字"] = "ESP: имя",
        ["ESP 距离"] = "ESP: дистанция",
        ["ESP 血条"] = "ESP: HP",
        ["ESP 射线"] = "ESP: линия",
        ["ESP 最大距离"] = "ESP: макс. дистанция",
        ["ESP 方框填充"] = "ESP: заливка бокса",
        ["血量文本"] = "Текст HP",
        ["Chams 填充透明度"] = "Chams: прозрачность заливки",
        ["Chams 描边透明度"] = "Chams: прозрачность контура",
        ["Tracer 起点"] = "Начало трассера",
        ["ESP 仅显示持枪玩家"] = "ESP: только с оружием",
        ["载具 ESP"] = "ESP техники",
        ["箱子 ESP"] = "ESP ящиков",
        ["FOV 圈"] = "Круг FOV",
        ["准星"] = "Прицел",
        ["水印（FPS/人数）"] = "Водяной знак (FPS/игроки)",
        ["修改相机 FOV"] = "Изменение FOV камеры",
        ["相机 FOV 数值"] = "Значение FOV",
        ["FPS 显示"] = "Показ FPS",
        ["Ping 显示"] = "Показ пинга",
        ["速度表 HUD"] = "HUD скорости",
        ["坐标 HUD"] = "HUD координат",
        ["玩家数 HUD"] = "HUD игроков",
        ["Freecam 自由视角"] = "Freecam",
        ["观战目标玩家"] = "Наблюдение за игроком",
        ["自动跟随目标"] = "Автоследование",
        ["目标坐标（X,Y,Z）"] = "Координаты (X,Y,Z)",
        ["传送到坐标"] = "Телепорт к координатам",
        ["传送到鼠标位置"] = "Телепорт к мыши",
        ["立即重生"] = "Мгновенный респавн",
        ["重置农场记录"] = "Сброс фарм-записей",
        ["Auto Build 等待"] = "Задержка Auto Build",
        ["护甲档位"] = "Уровень брони",
        ["一键补给并返回"] = "Пополнить и вернуться",
        ["Auto Farm 资源过滤"] = "Фильтр ресурсов Auto Farm",
        ["Auto Heal 触发血线"] = "Порог Auto Heal",
        ["WalkSpeed 数值"] = "Значение WalkSpeed",
        ["JumpHeight 数值"] = "Значение JumpHeight",
        ["Fly 速度"] = "Скорость Fly",
        ["目标玩家名"] = "Имя цели",
        ["传送到目标身后"] = "Телепорт за спину",
        ["瞬移回基地"] = "Телепорт на базу",
        ["载具速度"] = "Скорость техники",
        ["传送到占领点"] = "Телепорт к точке",
        ["传送到随机箱子"] = "Телепорт к ящику",
        ["保存当前位置为路径点"] = "Сохранить точку",
        ["传回已保存路径点"] = "Вернуться к точке",
        ["加入自瞄白名单"] = "Добавить в белый список",
        ["移出自瞄白名单"] = "Убрать из белого списка",
        ["低画质模式（不可逆）"] = "Низкое качество (необратимо)",
        ["清理脚本缓存"] = "Очистить кэш скрипта",
        ["治疗最近盟友（按 E）"] = "Лечить союзника (E)",
        ["维修基地（按 R）"] = "Ремонт базы (R)",
        ["运行环境自检"] = "Самопроверка среды",
        ["重进当前服务器"] = "Перезайти на сервер",
        ["服务器跳转（找有空位的服）"] = "Смена сервера (со свободой)",
        ["玩家加入/离开通知"] = "Уведомления о входе/выходе",
        ["重力控制"] = "Управление гравитацией",
        ["重力倍数"] = "Множитель гравитации",
        ["时间控制"] = "Управление временем",
        ["播放舞蹈动作"] = "Танец",
        ["卸载脚本并还原状态"] = "Выгрузить и восстановить",
        ["正在装配 13 个开源模块"] = "Загрузка 13 модулей",
        ["界面语言"] = "Язык интерфейса",
        ["界面字号"] = "Размер шрифта",
        ["语言 / Language"] = "Язык / Language",
        ["快捷键（不占用聊天输入）"] = "Горячие клавиши (не мешают чату)",
        ["Infinite Jump（无限跳）"] = "Infinite Jump",
        ["Multi Target（多目标依次开火）"] = "Multi Target (по очереди)",
        ["No Sway（无晃动）"] = "No Sway",
        ["Auto Collect（自动收钱）"] = "Auto Collect",
        ["Vehicle Speed（载具加速）"] = "Vehicle Speed",
        ["Auto Repair（基地墙低血自动修）"] = "Auto Repair (стены базы)",
        ["Fast Bullets（高速弹）"] = "Fast Bullets",
        ["Always Chambered（始终上膛）"] = "Always Chambered",
        ["Extended Silent Aim（忽略 FOV 全屏命中）"] = "Extended Silent Aim (без FOV)",
        ["Auto Farm（油桶/补给箱）"] = "Auto Farm (канистры/ящики)",
        ["Rage Mode（无视 FOV 与墙体）"] = "Rage Mode (без FOV и стен)",
        ["No Spread（无扩散）"] = "No Spread",
        ["Skeleton ESP（骨骼透视）"] = "Skeleton ESP",
        ["Auto Upgrade（自动点升级）"] = "Auto Upgrade",
        ["No Recoil（无后坐/无扩散）"] = "No Recoil",
        ["Vehicle Fly（载具飞行）"] = "Vehicle Fly",
        ["Auto Daily（自动领每日）"] = "Auto Daily",
        ["Kill Aura（近身自动开火）"] = "Kill Aura",
        ["Auto Open Doors（自动开门）"] = "Auto Open Doors",
        ["Vehicle Aim（载具武器自动瞄准）"] = "Vehicle Aim",
        ["Aimbot（镜头自瞄）"] = "Aimbot",
        ["Wallbang（穿墙开火）"] = "Wallbang",
        ["Auto Armor（自动回基地穿甲）"] = "Auto Armor",
        ["Auto Quest（自动领任务/奖励）"] = "Auto Quest",
        ["Anti-Ragdoll（防倒地）"] = "Anti-Ragdoll",
        ["No Oxygen Drain（水下氧气不减）"] = "No Oxygen Drain",
        ["Bhop（自动连跳）"] = "Bhop",
        ["No Fall Damage（落地回血）"] = "No Fall Damage",
        ["Auto Farm Drones（自动打无人机）"] = "Auto Farm Drones",
        ["Anti-AFK（防挂机踢出）"] = "Anti-AFK",
        ["God Mode（客户端无敌回血）"] = "God Mode",
        ["Anti-Fling（防甩飞）"] = "Anti-Fling",
        ["RPG Spam（全体连发）"] = "RPG Spam",
        ["Auto Reload（低弹量自动换弹）"] = "Auto Reload",
        ["Hit Logs（伤害日志）"] = "Hit Logs",
        ["AutoEquip（空手自动持枪）"] = "AutoEquip",
        ["Lock-On（毒刺/标枪锁定）"] = "Lock-On",
        ["Trigger Bot（准星内自动开火）"] = "Trigger Bot",
        ["Noclip（穿墙）"] = "Noclip",
        ["Off Screen Arrow（屏幕外箭头）"] = "Off Screen Arrow",
        ["Auto Heal（低血自动治疗）"] = "Auto Heal",
        ["Shoot While Sprinting（冲刺保持持枪）"] = "Shoot While Sprinting",
        ["Weapon ESP（武器高亮）"] = "Weapon ESP",
        ["Auto Spin（自动转盘）"] = "Auto Spin",
        ["Rapid Fire（全武器连发）"] = "Rapid Fire",
        ["Head Hitbox（头部放大）"] = "Head Hitbox",
        ["Infinite Ammo（无限弹药）"] = "Infinite Ammo",
        ["Auto Pick（自动穿甲/拾取武器）"] = "Auto Pick",
        ["Auto Buy（自动购买按钮）"] = "Auto Buy",
        ["Auto Steal Crate（偷箱并卖箱）"] = "Auto Steal Crate",
        ["Fullbright（全亮/去雾）"] = "Fullbright",
        ["Infinite Stamina（无限体力）"] = "Infinite Stamina",
        ["Full Auto（全自动开火）"] = "Full Auto",
        ["Freeze（冻结自身）"] = "Freeze",
        ["Delete Doors and Gates（删除门/闸门）"] = "Delete Doors and Gates",
        ["No Bullet Drop（无弹道下坠）"] = "No Bullet Drop",
        ["ESP（人物高亮）"] = "ESP",
        ["Fly（WASD 飞行）"] = "Fly (WASD)",
        ["Infinite Range（无限射程）"] = "Infinite Range",
        ["Silent Aim（静默瞄准）"] = "Silent Aim",
        ["Auto Gradient（按价格买梯度）"] = "Auto Gradient",
        ["Auto Build（自动建造）"] = "Auto Build",
        ["Auto Sell（自动卖物品）"] = "Auto Sell",
        ["Anti-Aim（随机朝向）"] = "Anti-Aim",
        ["RPG Auto（自动切 RPG 连发）"] = "RPG Auto",
        ["Keep Gun In Water（水中保持持枪）"] = "Keep Gun In Water",
        ["Kill All（对全部敌人依次开火）"] = "Kill All",
        ["Auto Flares（自动热诱弹）"] = "Auto Flares",
        ["Auto Claim Session（自动领赛季奖励）"] = "Auto Claim Session",
        ["NPC ESP（NPC 高亮）"] = "NPC ESP",
        ["Auto Rebirth（现金达标自动重生）"] = "Auto Rebirth",
        ["Auto Capture（自动占点）"] = "Auto Capture",
        ["Skip Friends（自瞄跳过好友）"] = "Skip Friends",
        ["Aimbot FOV"] = "FOV аимбота",
        ["ClockTime"] = "Время суток",
        ["Drawing ESP"] = "Отрисовка ESP",
        ["JumpHeight"] = "Высота прыжка",
        ["Silent Aim FOV"] = "FOV тихого прицела",
        ["Trigger FOV"] = "FOV триггера",
        ["WalkSpeed"] = "Скорость ходьбы",
        ["War Tycoon | OpenSource Merge v2.8"] = "War Tycoon | OpenSource Merge v2.8",
        ["RPG 参数基准（来自 ota-ux）"] = "Базовые параметры RPG (из ota-ux)",
        ["伤害 120 / 爆炸半径 12 / 初速 200 / 重力 -20 / 载具伤害 300-500。本脚本只做切枪+瞄准+连发，不改弹道模块。"] = "Урон 120 / радиус взрыва 12 / начальная скорость 200 / гравитация -20 / урон по технике 300-500. Скрипт только переключает оружие, целится и стреляет очередями; баллистику не меняет.",
        ["观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"] = "Наблюдение и автоследование используют «Имя цели» на вкладке «Движение»; сначала введите полное имя пользователя.",
        ["RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim"] = "RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim",
        ["顶部"] = "Сверху",
        ["底部"] = "Снизу",
        ["轻型护甲"] = "Лёгкая броня",
        ["中型护甲"] = "Средняя броня",
        ["重型护甲"] = "Тяжёлая броня",
        ["特种护甲"] = "Особая броня",
        ["全部"] = "Все",
        ["油桶"] = "Бочка с нефтью",
        ["补给箱"] = "Ящик снабжения",
        ["Roblox 官方"] = "Roblox Official",
    },
    es = {
        ["歌单导入"] = "Importar lista",
        ["支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"] = "Compatible con enlaces de NetEase, páginas de QQ/Kugou/Soda o listas «Título - Artista» separadas por comas o líneas.",
        ["歌单链接或歌名列表"] = "Enlace o lista de canciones",
        ["导入并匹配"] = "Importar y buscar",
        ["从剪贴板导入"] = "Importar del portapapeles",
        ["剪贴板为空"] = "El portapapeles está vacío",
        ["匹配完成"] = "Búsqueda completada",
        ["未匹配到公开音频"] = "No se encontró audio público",
        ["音乐库"] = "Biblioteca musical",
        ["全部曲目"] = "Todas las pistas",
        ["搜索歌曲"] = "Buscar canción",
        ["输入歌名或歌手"] = "Nombre o artista",
        ["搜索并播放"] = "Buscar y reproducir",
        ["已找到"] = "Encontrado",
        ["未找到公开音频"] = "No se encontró audio público",
        ["已切换音乐库"] = "Biblioteca cambiada",
        ["音乐"] = "Música",
        ["播放器"] = "Reproductor",
        ["正在播放"] = "Reproduciendo",
        ["未播放"] = "Nada en reproducción",
        ["播放 / 暂停"] = "Reproducir / Pausa",
        ["上一首"] = "Anterior",
        ["下一首"] = "Siguiente",
        ["停止"] = "Detener",
        ["音量"] = "Volumen",
        ["单曲循环"] = "Repetir una",
        ["随机播放"] = "Aleatorio",
        ["自定义"] = "Personalizado",
        ["自定义音频 ID"] = "ID de audio personalizado",
        ["播放该 ID"] = "Reproducir este ID",
        ["请输入音频 ID"] = "Introduce un ID de audio",
        ["在线歌单"] = "Lista en línea",
        ["在线歌单地址"] = "URL de la lista",
        ["未配置歌单地址"] = "URL no configurada",
        ["更新在线歌单"] = "Actualizar lista en línea",
        ["恢复内置歌单"] = "Restaurar integrada",
        ["已恢复内置歌单"] = "Lista integrada restaurada",
        ["未配置在线歌单"] = "Lista en línea no configurada",
        ["下载失败"] = "Error de descarga",
        ["歌单格式错误"] = "Formato de lista inválido",
        ["歌单为空"] = "Lista vacía",
        ["已更新曲目"] = "Pistas actualizadas",
        ["战斗"] = "Combate",
        ["视觉"] = "Visuales",
        ["移动"] = "Movimiento",
        ["HUD 与视角"] = "HUD y cámara",
        ["主流战斗（5 项必须功能）"] = "Combate principal (5 esenciales)",
        ["RPG 与射击强化"] = "RPG y disparo",
        ["Gun Mods（Austin/nobulem 主流项）"] = "Mods de arma (Austin/nobulem)",
        ["2026 主流新增（Blackhawk / gamemodx）"] = "Novedades 2026 (Blackhawk / gamemodx)",
        ["Silent Aim 进阶 [S12]"] = "Silent Aim avanzado [S12]",
        ["Aimbot 进阶"] = "Aimbot avanzado",
        ["扳机 / 连发 / 换弹"] = "Gatillo / ráfaga / recarga",
        ["Hitbox 进阶"] = "Hitbox avanzado",
        ["Kill Aura 进阶"] = "Kill Aura avanzado",
        ["人物透视"] = "ESP de jugadores",
        ["Drawing ESP（方框/名字/距离/血条/射线）"] = "Drawing ESP (caja/nombre/distancia/HP/línea)",
        ["2026 主流新增（gamemodx / rbxscripts）"] = "Novedades 2026 (gamemodx / rbxscripts)",
        ["高级视觉"] = "Visuales avanzados",
        ["世界透视"] = "ESP del mundo",
        ["屏幕"] = "Pantalla",
        ["光照 / 相机"] = "Iluminación / cámara",
        ["HUD（默认关闭）"] = "HUD (apagado por defecto)",
        ["视角"] = "Cámara",
        ["坐标与传送"] = "Coordenadas y teletransporte",
        ["资源与产业"] = "Recursos e industria",
        ["2026 主流新增（Blackhawk / MLoader）"] = "Novedades 2026 (Blackhawk / MLoader)",
        ["农场进阶 [S10]+[S11]"] = "Granja avanzada [S10]+[S11]",
        ["角色"] = "Personaje",
        ["位移"] = "Desplazamiento",
        ["2026 主流新增（Kazz / DevDesert / BSMT）"] = "Novedades 2026 (Kazz / DevDesert / BSMT)",
        ["移动进阶 [S9]"] = "Movimiento avanzado [S9]",
        ["传送扩展"] = "Teletransporte avanzado",
        ["性能与辅助"] = "Rendimiento / ayuda",
        ["娱乐 / 世界"] = "Diversión / mundo",
        ["热键"] = "Teclas rápidas",
        ["危险区"] = "Zona de peligro",
        ["农场"] = "Granja",
        ["其他"] = "Otros",
        ["Silent Aim 墙体检测"] = "Silent Aim: paredes",
        ["重新注入 Silent Aim"] = "Reiniciar Silent Aim",
        ["Aimbot 队伍检查"] = "Aimbot: comprobar equipo",
        ["Kill Aura 半径"] = "Radio de Kill Aura",
        ["Kill Aura 间隔"] = "Intervalo de Kill Aura",
        ["RPG 射速"] = "Cadencia RPG",
        ["RPG 优先打载具"] = "RPG: priorizar vehículos",
        ["Hitbox 放大"] = "Ampliar Hitbox",
        ["Hitbox 大小"] = "Tamaño de Hitbox",
        ["Multi Target 数量"] = "Cantidad de objetivos",
        ["Silent Aim 队伍检查"] = "Silent Aim: comprobar equipo",
        ["Silent Aim 命中部位"] = "Silent Aim: parte del cuerpo",
        ["Silent Aim 命中率"] = "Silent Aim: probabilidad",
        ["Silent Aim 预判"] = "Silent Aim: predicción",
        ["Aimbot 平滑度"] = "Aimbot: suavidad",
        ["Aimbot 命中部位"] = "Aimbot: parte del cuerpo",
        ["Aimbot 墙体检测"] = "Aimbot: paredes",
        ["Aimbot 预判"] = "Aimbot: predicción",
        ["Aimbot 最大距离"] = "Aimbot: distancia máx.",
        ["Trigger 间隔"] = "Intervalo del gatillo",
        ["连发速度"] = "Cadencia de ráfaga",
        ["Head Hitbox 大小"] = "Tamaño de Head Hitbox",
        ["Head Hitbox 队伍检查"] = "Head Hitbox: equipo",
        ["Kill Aura 队伍检查"] = "Kill Aura: equipo",
        ["Kill Aura 仅持枪时"] = "Kill Aura: solo con arma",
        ["ESP 颜色"] = "Color del ESP",
        ["ESP 队伍检查"] = "ESP: comprobar equipo",
        ["ESP 方框"] = "ESP: caja",
        ["ESP 名字"] = "ESP: nombre",
        ["ESP 距离"] = "ESP: distancia",
        ["ESP 血条"] = "ESP: barra de vida",
        ["ESP 射线"] = "ESP: línea",
        ["ESP 最大距离"] = "ESP: distancia máx.",
        ["ESP 方框填充"] = "ESP: relleno de caja",
        ["血量文本"] = "Texto de vida",
        ["Chams 填充透明度"] = "Chams: transparencia de relleno",
        ["Chams 描边透明度"] = "Chams: transparencia de contorno",
        ["Tracer 起点"] = "Origen del trazo",
        ["ESP 仅显示持枪玩家"] = "ESP: solo con arma",
        ["载具 ESP"] = "ESP de vehículos",
        ["箱子 ESP"] = "ESP de cajas",
        ["FOV 圈"] = "Círculo FOV",
        ["准星"] = "Punto de mira",
        ["水印（FPS/人数）"] = "Marca de agua (FPS/jugadores)",
        ["修改相机 FOV"] = "Cambiar FOV de cámara",
        ["相机 FOV 数值"] = "Valor de FOV",
        ["FPS 显示"] = "Mostrar FPS",
        ["Ping 显示"] = "Mostrar ping",
        ["速度表 HUD"] = "HUD de velocidad",
        ["坐标 HUD"] = "HUD de coordenadas",
        ["玩家数 HUD"] = "HUD de jugadores",
        ["Freecam 自由视角"] = "Freecam",
        ["观战目标玩家"] = "Observar jugador",
        ["自动跟随目标"] = "Seguir automáticamente",
        ["目标坐标（X,Y,Z）"] = "Coordenadas (X,Y,Z)",
        ["传送到坐标"] = "Teletransportar a coordenadas",
        ["传送到鼠标位置"] = "Teletransportar al ratón",
        ["立即重生"] = "Reaparecer ahora",
        ["重置农场记录"] = "Reiniciar registros de granja",
        ["Auto Build 等待"] = "Espera de Auto Build",
        ["护甲档位"] = "Nivel de armadura",
        ["一键补给并返回"] = "Reabastecer y volver",
        ["Auto Farm 资源过滤"] = "Filtro de recursos",
        ["Auto Heal 触发血线"] = "Umbral de Auto Heal",
        ["WalkSpeed 数值"] = "Valor de WalkSpeed",
        ["JumpHeight 数值"] = "Valor de JumpHeight",
        ["Fly 速度"] = "Velocidad de Fly",
        ["目标玩家名"] = "Nombre del objetivo",
        ["传送到目标身后"] = "Teletransportar detrás",
        ["瞬移回基地"] = "Volver a la base",
        ["载具速度"] = "Velocidad del vehículo",
        ["传送到占领点"] = "Teletransportar al punto",
        ["传送到随机箱子"] = "Teletransportar a caja",
        ["保存当前位置为路径点"] = "Guardar punto de ruta",
        ["传回已保存路径点"] = "Volver al punto",
        ["加入自瞄白名单"] = "Añadir a lista blanca",
        ["移出自瞄白名单"] = "Quitar de lista blanca",
        ["低画质模式（不可逆）"] = "Modo gráfico bajo (irreversible)",
        ["清理脚本缓存"] = "Limpiar caché del script",
        ["治疗最近盟友（按 E）"] = "Curar aliado (E)",
        ["维修基地（按 R）"] = "Reparar base (R)",
        ["运行环境自检"] = "Autodiagnóstico",
        ["重进当前服务器"] = "Volver al servidor",
        ["服务器跳转（找有空位的服）"] = "Cambiar de servidor",
        ["玩家加入/离开通知"] = "Avisos de entrada/salida",
        ["重力控制"] = "Control de gravedad",
        ["重力倍数"] = "Multiplicador de gravedad",
        ["时间控制"] = "Control del tiempo",
        ["播放舞蹈动作"] = "Bailar",
        ["卸载脚本并还原状态"] = "Descargar y restaurar",
        ["正在装配 13 个开源模块"] = "Cargando 13 módulos",
        ["界面语言"] = "Idioma de la interfaz",
        ["界面字号"] = "Tamaño de letra",
        ["语言 / Language"] = "Idioma / Language",
        ["快捷键（不占用聊天输入）"] = "Teclas rápidas (sin chat)",
        ["Infinite Jump（无限跳）"] = "Infinite Jump",
        ["Multi Target（多目标依次开火）"] = "Multi Target (varios objetivos)",
        ["No Sway（无晃动）"] = "No Sway",
        ["Auto Collect（自动收钱）"] = "Auto Collect",
        ["Vehicle Speed（载具加速）"] = "Vehicle Speed",
        ["Auto Repair（基地墙低血自动修）"] = "Auto Repair (muros de base)",
        ["Fast Bullets（高速弹）"] = "Fast Bullets",
        ["Always Chambered（始终上膛）"] = "Always Chambered",
        ["Extended Silent Aim（忽略 FOV 全屏命中）"] = "Extended Silent Aim (sin FOV)",
        ["Auto Farm（油桶/补给箱）"] = "Auto Farm (bidones/cajas)",
        ["Rage Mode（无视 FOV 与墙体）"] = "Rage Mode (sin FOV ni paredes)",
        ["No Spread（无扩散）"] = "No Spread",
        ["Skeleton ESP（骨骼透视）"] = "Skeleton ESP",
        ["Auto Upgrade（自动点升级）"] = "Auto Upgrade",
        ["No Recoil（无后坐/无扩散）"] = "No Recoil",
        ["Vehicle Fly（载具飞行）"] = "Vehicle Fly",
        ["Auto Daily（自动领每日）"] = "Auto Daily",
        ["Kill Aura（近身自动开火）"] = "Kill Aura",
        ["Auto Open Doors（自动开门）"] = "Auto Open Doors",
        ["Vehicle Aim（载具武器自动瞄准）"] = "Vehicle Aim",
        ["Aimbot（镜头自瞄）"] = "Aimbot",
        ["Wallbang（穿墙开火）"] = "Wallbang",
        ["Auto Armor（自动回基地穿甲）"] = "Auto Armor",
        ["Auto Quest（自动领任务/奖励）"] = "Auto Quest",
        ["Anti-Ragdoll（防倒地）"] = "Anti-Ragdoll",
        ["No Oxygen Drain（水下氧气不减）"] = "No Oxygen Drain",
        ["Bhop（自动连跳）"] = "Bhop",
        ["No Fall Damage（落地回血）"] = "No Fall Damage",
        ["Auto Farm Drones（自动打无人机）"] = "Auto Farm Drones",
        ["Anti-AFK（防挂机踢出）"] = "Anti-AFK",
        ["God Mode（客户端无敌回血）"] = "God Mode",
        ["Anti-Fling（防甩飞）"] = "Anti-Fling",
        ["RPG Spam（全体连发）"] = "RPG Spam",
        ["Auto Reload（低弹量自动换弹）"] = "Auto Reload",
        ["Hit Logs（伤害日志）"] = "Hit Logs",
        ["AutoEquip（空手自动持枪）"] = "AutoEquip",
        ["Lock-On（毒刺/标枪锁定）"] = "Lock-On",
        ["Trigger Bot（准星内自动开火）"] = "Trigger Bot",
        ["Noclip（穿墙）"] = "Noclip",
        ["Off Screen Arrow（屏幕外箭头）"] = "Off Screen Arrow",
        ["Auto Heal（低血自动治疗）"] = "Auto Heal",
        ["Shoot While Sprinting（冲刺保持持枪）"] = "Shoot While Sprinting",
        ["Weapon ESP（武器高亮）"] = "Weapon ESP",
        ["Auto Spin（自动转盘）"] = "Auto Spin",
        ["Rapid Fire（全武器连发）"] = "Rapid Fire",
        ["Head Hitbox（头部放大）"] = "Head Hitbox",
        ["Infinite Ammo（无限弹药）"] = "Infinite Ammo",
        ["Auto Pick（自动穿甲/拾取武器）"] = "Auto Pick",
        ["Auto Buy（自动购买按钮）"] = "Auto Buy",
        ["Auto Steal Crate（偷箱并卖箱）"] = "Auto Steal Crate",
        ["Fullbright（全亮/去雾）"] = "Fullbright",
        ["Infinite Stamina（无限体力）"] = "Infinite Stamina",
        ["Full Auto（全自动开火）"] = "Full Auto",
        ["Freeze（冻结自身）"] = "Freeze",
        ["Delete Doors and Gates（删除门/闸门）"] = "Delete Doors and Gates",
        ["No Bullet Drop（无弹道下坠）"] = "No Bullet Drop",
        ["ESP（人物高亮）"] = "ESP",
        ["Fly（WASD 飞行）"] = "Fly (WASD)",
        ["Infinite Range（无限射程）"] = "Infinite Range",
        ["Silent Aim（静默瞄准）"] = "Silent Aim",
        ["Auto Gradient（按价格买梯度）"] = "Auto Gradient",
        ["Auto Build（自动建造）"] = "Auto Build",
        ["Auto Sell（自动卖物品）"] = "Auto Sell",
        ["Anti-Aim（随机朝向）"] = "Anti-Aim",
        ["RPG Auto（自动切 RPG 连发）"] = "RPG Auto",
        ["Keep Gun In Water（水中保持持枪）"] = "Keep Gun In Water",
        ["Kill All（对全部敌人依次开火）"] = "Kill All",
        ["Auto Flares（自动热诱弹）"] = "Auto Flares",
        ["Auto Claim Session（自动领赛季奖励）"] = "Auto Claim Session",
        ["NPC ESP（NPC 高亮）"] = "NPC ESP",
        ["Auto Rebirth（现金达标自动重生）"] = "Auto Rebirth",
        ["Auto Capture（自动占点）"] = "Auto Capture",
        ["Skip Friends（自瞄跳过好友）"] = "Skip Friends",
        ["Aimbot FOV"] = "FOV del aimbot",
        ["ClockTime"] = "Hora del mundo",
        ["Drawing ESP"] = "ESP de dibujo",
        ["JumpHeight"] = "Altura de salto",
        ["Silent Aim FOV"] = "FOV de puntería silenciosa",
        ["Trigger FOV"] = "FOV del gatillo",
        ["WalkSpeed"] = "Velocidad de caminata",
        ["War Tycoon | OpenSource Merge v2.8"] = "War Tycoon | OpenSource Merge v2.8",
        ["RPG 参数基准（来自 ota-ux）"] = "Parámetros base de RPG (de ota-ux)",
        ["伤害 120 / 爆炸半径 12 / 初速 200 / 重力 -20 / 载具伤害 300-500。本脚本只做切枪+瞄准+连发，不改弹道模块。"] = "Daño 120 / radio de explosión 12 / velocidad inicial 200 / gravedad -20 / daño a vehículos 300-500. El script solo cambia de arma, apunta y dispara en ráfaga; no modifica la balística.",
        ["观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"] = "Espectar y Seguimiento automático usan «Nombre del objetivo» en la pestaña Movimiento; introduce el nombre completo antes de activarlo.",
        ["RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim"] = "RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = God Mode ｜ V = Silent Aim",
        ["顶部"] = "Arriba",
        ["底部"] = "Abajo",
        ["轻型护甲"] = "Armadura ligera",
        ["中型护甲"] = "Armadura media",
        ["重型护甲"] = "Armadura pesada",
        ["特种护甲"] = "Armadura especial",
        ["全部"] = "Todo",
        ["油桶"] = "Bidón de aceite",
        ["补给箱"] = "Caja de suministros",
        ["Roblox 官方"] = "Roblox Official",
    },
}

local function T(s)
    local pack = I18N[LANG]
    if pack then
        local v = pack[s]
        if v then return v end
    end
    return s
end

local function saveLang(code)
    pcall(function()
        if writefile then writefile("WT_Merge_lang.txt", code) end
    end)
end

pcall(function()
    if readfile then
        local saved = readfile("WT_Merge_lang.txt")
        if type(saved) == "string" then
            saved = string.match(saved, "^%s*(.-)%s*$")
        end
        if saved == "en" or saved == "tw" or saved == "zh" or saved == "ja" or saved == "ru" or saved == "es" then LANG = saved end
    end
end)

local function notify(title, content)
    pcall(function()
        Rayfield:Notify({Title = title, Content = content, Duration = 4, Image = 4483362458})
    end)
end

local function getChar()
    local c = LP.Character
    if c and c:FindFirstChild("Humanoid") and c:FindFirstChild("HumanoidRootPart") then
        return c
    end
    return nil
end

local function getHRP()
    local c = getChar()
    if c then return c:FindFirstChild("HumanoidRootPart") end
    return nil
end

local function alive()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    return h and h.Health > 0
end

local friendSet, friendStamp = {}, -999
local function refreshFriendList()
    if os.clock() - friendStamp < 60 then return end
    friendStamp = os.clock()
    pcall(function()
        local pages = Players:GetFriendsAsync(LP.UserId)
        local guard = 0
        while pages and guard < 20 do
            guard = guard + 1
            for _, item in ipairs(pages:GetCurrentPage()) do
                if item and item.Id then friendSet[item.Id] = true end
            end
            if pages.IsFinished then break end
            pages:AdvanceToNextPageAsync()
        end
    end)
end

local function isFriendOf(p)
    if not S.skipFriends or not p or not p.UserId then return false end
    if next(friendSet) == nil then refreshFriendList() end
    return friendSet[p.UserId] == true
end

local function touch(part)
    if not part or not part:IsA("BasePart") then return false end
    local hrp = getHRP()
    if not hrp then return false end

    if firetouchinterest then
        local ok = pcall(function()
            firetouchinterest(hrp, part, 0)
            task.wait(0.05)
            firetouchinterest(hrp, part, 1)
        end)
        if ok then return true end
    end

    
    pcall(function()
        local pp = part:FindFirstChildWhichIsA("ProximityPrompt", true)
        if pp and fireproximityprompt then fireproximityprompt(pp) end
    end)
    pcall(function()
        local cd = part:FindFirstChildWhichIsA("ClickDetector", true)
        if cd and fireclickdetector then fireclickdetector(cd) end
    end)
    return false
end

local function tweenTo(pos, dur)
    local hrp = getHRP()
    if not hrp then return end
    local info = TweenInfo.new(dur or 0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local tw = TweenService:Create(hrp, info, {CFrame = CFrame.new(pos)})
    tw:Play()
    task.wait((dur or 0.6) + 0.15)
end

local function getTycoonRoots()
    local list = {}
    local a = workspace:FindFirstChild("Tycoons")
    if a then table.insert(list, a) end
    local b = workspace:FindFirstChild("Tycoon")
    if b then
        local c = b:FindFirstChild("Tycoons")
        if c then table.insert(list, c) end
    end
    return list
end

local function findMyTycoon()
    for _, root in ipairs(getTycoonRoots()) do
        for _, t in ipairs(root:GetChildren()) do
            local ok, owner = pcall(function() return t.Owner.Value end)
            if ok and owner == LP then return t end
            if t:GetAttribute("Owner") == LP.UserId or t:GetAttribute("Owner") == LP.Name then return t end
            if LP.Team and t.Name == LP.Team.Name then return t end
        end
    end
    -- 新版兜底：在 workspace 第一/第二层找带 Essentials 的 Tycoon
    local function isMine(t)
        return t:IsA("Model") and t:FindFirstChild("Essentials")
            and (t.Name == LP.Name or t.Name == LP.DisplayName
                or t:GetAttribute("Owner") == LP.UserId or t:GetAttribute("Owner") == LP.Name)
    end
    for _, root in ipairs(workspace:GetChildren()) do
        if isMine(root) then return root end
        if root:IsA("Folder") or root:IsA("Model") then
            for _, t in ipairs(root:GetChildren()) do
                if isMine(t) then return t end
            end
        end
    end
    return nil
end

local function findArmor(ess, name)
    if not ess then return nil end
    local a = ess:FindFirstChild(name, true)
    if a and a:IsA("BasePart") then return a end
    for _, d in ipairs(ess:GetDescendants()) do
        if d:IsA("BasePart") then
            local lower = string.lower(d.Name)
            if string.find(lower, "armor") or d.Name:find("护甲") then return d end
        end
    end
    return nil
end

local function getCash()
    local ls = LP:FindFirstChild("leaderstats")
    local cash = ls and (ls:FindFirstChild("Cash") or ls:FindFirstChild("Money"))
    if cash and cash:IsA("ValueBase") then return cash.Value end
    local attr = LP:GetAttribute("Cash") or LP:GetAttribute("Money")
    if type(attr) == "number" then return attr end
    return 0
end

local function readCost(obj)
    if obj and obj:IsA("ValueBase") then
        local ok, v = pcall(function() return tonumber(obj.Value) end)
        if ok then return v or 0 end
    end
    return 0
end

local walkBase, walkBaseHum
local jumpBasePower, jumpBaseHeight, jumpBaseHum

onHeartbeat(function()
    local c = getChar()
    if not c then return end
    local hum = c:FindFirstChild("Humanoid")
    if not hum then return end
    if S.freeze then return end   

    if S.walkEnabled then
        if walkBaseHum ~= hum then
            walkBaseHum = hum
            walkBase = hum.WalkSpeed
        end
        hum.WalkSpeed = math.max(0, S.walkValue)
    elseif walkBaseHum == hum and walkBase ~= nil then
        hum.WalkSpeed = walkBase
        walkBase = nil
        walkBaseHum = nil
    end

    if S.jumpEnabled then
        if jumpBaseHum ~= hum then
            jumpBaseHum = hum
            jumpBasePower = hum.JumpPower
            jumpBaseHeight = hum.JumpHeight
        end
        if hum.UseJumpPower then
            hum.JumpPower = math.max(0, S.jumpValue)
        else
            hum.JumpHeight = math.max(0, S.jumpValue)
        end
    elseif jumpBaseHum == hum and jumpBasePower ~= nil and jumpBaseHeight ~= nil then
        hum.JumpPower = jumpBasePower
        hum.JumpHeight = jumpBaseHeight
        jumpBaseHum = nil
        jumpBasePower = nil
        jumpBaseHeight = nil
    end
end)

local function restoreWalkJump()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if h then
        if walkBaseHum == h and walkBase ~= nil then h.WalkSpeed = walkBase end
        if jumpBaseHum == h and jumpBasePower ~= nil and jumpBaseHeight ~= nil then
            h.JumpPower = jumpBasePower
            h.JumpHeight = jumpBaseHeight
        end
    end
    walkBase, walkBaseHum = nil, nil
    jumpBasePower, jumpBaseHeight, jumpBaseHum = nil, nil, nil
end

local flyBV, flyBG

local function clearFly()
    if flyBV then pcall(function() flyBV:Destroy() end); flyBV = nil end
    if flyBG then pcall(function() flyBG:Destroy() end); flyBG = nil end
end

onHeartbeat(function()
    local c = getChar()
    local hrp = c and c:FindFirstChild("HumanoidRootPart")
    if S.freeze then
        if flyBV or flyBG then
            local hum = c and c:FindFirstChild("Humanoid")
            if hum then hum.PlatformStand = false end
        end
        clearFly()
        return
    end
    if S.fly and hrp then
        local hum = c:FindFirstChild("Humanoid")
        if hum then hum.PlatformStand = true end
        if not flyBV or flyBV.Parent ~= hrp then
            clearFly()
            flyBV = Instance.new("BodyVelocity")
            flyBV.Name = "WT_Merge_Fly"
            flyBV.MaxForce = Vector3.new(1e6, 1e6, 1e6)
            flyBV.Parent = hrp
            flyBG = Instance.new("BodyGyro")
            flyBG.Name = "WT_Merge_FlyGyro"
            flyBG.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
            flyBG.Parent = hrp
        end
        local cam = workspace.CurrentCamera
        local dir = Vector3.zero
        if UIS:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
        if UIS:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
        if UIS:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
        if UIS:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
        if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
        if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
        local speed = math.max(1, S.flySpeed)
        flyBV.Velocity = dir.Magnitude > 0 and dir.Unit * speed or Vector3.zero
        flyBG.CFrame = cam.CFrame
    elseif not S.fly then
        if flyBV or flyBG then
            local hum = c and c:FindFirstChild("Humanoid")
            if hum then hum.PlatformStand = false end
        end
        clearFly()
    end
end)

connect(LP.CharacterAdded, function()
    task.wait(0.5)
    clearFly()
end)

local noclipSaved = {}

onStepped(function()
    local c = getChar()
    if not c then return end
    if S.noclip then
        for part in pairs(noclipSaved) do
            if not part.Parent then noclipSaved[part] = nil end
        end
        for _, part in ipairs(c:GetDescendants()) do
            if part:IsA("BasePart") then
                if noclipSaved[part] == nil then noclipSaved[part] = part.CanCollide end
                part.CanCollide = false
            end
        end
    elseif next(noclipSaved) ~= nil then
        for part, old in pairs(noclipSaved) do
            if part.Parent then pcall(function() part.CanCollide = old end) end
            noclipSaved[part] = nil
        end
    end
end)

local aimRP = RaycastParams.new()
aimRP.FilterType = Enum.RaycastFilterType.Exclude
aimRP.IgnoreWater = true

local function buildAimFilter()
    local filter = {}
    local c = LP.Character
    if c then table.insert(filter, c) end
    local cam = workspace.CurrentCamera
    if cam then table.insert(filter, cam) end
    local myVehicle = getMyVehicle()
    if myVehicle then table.insert(filter, myVehicle) end
    local lps = workspace:FindFirstChild("LocalPartStorage")
    if lps then table.insert(filter, lps) end
    local shells = getShellsFolder()
    if shells then table.insert(filter, shells) end
    return filter
end

local function aimVisible(part, origin, filter)
    if not part then return false end
    aimRP.FilterDescendantsInstances = filter or buildAimFilter()
    local result = workspace:Raycast(origin, part.Position - origin, aimRP)
    if not result then return true end
    return result.Instance:IsDescendantOf(part.Parent)
end

local function getAimPosition(partName, fov, teamCheck, wallCheck, maxDist, prediction)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    if not LP.Character then return nil end
    local mouse = UIS:GetMouseLocation()
    local filter = buildAimFilter()
    local bestPos, bestScore

    local function consider(part, model)
        if not part or not part.Parent then return end
        local spos, onScreen = cam:WorldToViewportPoint(part.Position)
        local dist = (cam.CFrame.Position - part.Position).Magnitude
        if (onScreen or fov >= 1e9) and dist <= maxDist then
            local d = (Vector2.new(spos.X, spos.Y) - mouse).Magnitude
            if d <= fov then
                local blocked = wallCheck and not aimVisible(part, cam.CFrame.Position, filter)
                if not blocked then
                    local pos = part.Position
                    if prediction > 0 and part.AssemblyLinearVelocity then
                        pos = pos + part.AssemblyLinearVelocity * (dist / 500) * prediction
                    end
                    if not bestScore or d < bestScore then
                        bestPos = pos
                        bestScore = d
                    end
                end
            end
        end
    end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character and not p.Character:FindFirstChildOfClass("ForceField") then
            local isSame = (teamCheck and sameTeam(p)) or isFriendOf(p)
            local white = false
            for _, n in ipairs(S.aimWhitelist) do if n == p.Name then white = true break end end
            if not isSame and not white then
                local part = p.Character:FindFirstChild(partName)
                    or p.Character:FindFirstChild("Head")
                    or p.Character:FindFirstChild("HumanoidRootPart")
                local hum = p.Character:FindFirstChild("Humanoid")
                if part and hum and hum.Health > 0 then
                    consider(part, p.Character)
                end
            end
        end
    end

    if S.aimNpc then
        for _, rec in pairs(npcCache) do
            if rec.model.Parent and rec.hum.Health > 0 and not rec.model:FindFirstChildOfClass("ForceField") then
                local part = rec.model:FindFirstChild(partName) or rec.head or rec.root
                consider(part, rec.model)
            end
        end
    end
    return bestPos
end

onRender(function()
    if not S.aimbot then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local pos = getAimPosition(S.aimPart, S.aimFov, S.aimTeamCheck, S.aimWall, S.aimMaxDist, S.aimPrediction)
    if pos then
        local goal = CFrame.new(cam.CFrame.Position, pos)
        if S.aimSmooth > 0 then
            cam.CFrame = cam.CFrame:Lerp(goal, math.clamp(S.aimSmooth, 0, 1))
        else
            cam.CFrame = goal
        end
    end
end)

local espMap = {}
local lastESP = 0

local function applyESP()
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local h = espMap[p]
            if not S.esp then
                if h and h.Parent then h.Enabled = false end
            else
                if not h or not h.Parent then
                    h = Instance.new("Highlight")
                    h.Name = "WT_Merge_ESP"
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.Parent = p.Character
                    espMap[p] = h
                end
                local isSame = S.espTeamCheck and sameTeam(p)
                local hasGun = (not S.espHasGun) or (p.Character:FindFirstChildWhichIsA("Tool") ~= nil)
                h.Enabled = not isSame and hasGun
                h.FillColor = S.espColor
                h.OutlineColor = S.espColor
                h.FillTransparency = S.chamsFill
                h.OutlineTransparency = S.chamsOutline
            end
        end
    end
end

onHeartbeat(function()
    local now = os.clock()
    if now - lastESP < 0.7 then return end
    lastESP = now
    applyESP()
end)

local hitboxSaved = {}
local lastHitbox = 0

onHeartbeat(function()
    local now = os.clock()
    if now - lastHitbox < 0.4 then return end
    lastHitbox = now

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local hrp = p.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                if S.hitboxOn then
                    if not hitboxSaved[p] or hitboxSaved[p].char ~= p.Character then
                        hitboxSaved[p] = {char = p.Character, Size = hrp.Size, Color = hrp.Color, Transparency = hrp.Transparency}
                    end
                    local s = S.hitboxSize
                    hrp.Size = Vector3.new(s, s, s)
                    hrp.Transparency = 0.7
                    hrp.Color = Color3.fromRGB(255, 0, 0)
                elseif hitboxSaved[p] then
                    local o = hitboxSaved[p]
                    if o.char == p.Character then
                        pcall(function()
                            hrp.Size = o.Size
                            hrp.Color = o.Color
                            hrp.Transparency = o.Transparency
                        end)
                    end
                    hitboxSaved[p] = nil
                end
            end
        end
    end
end)

local headBoxSaved = {}
local lastHeadBox = 0

onHeartbeat(function()
    local now = os.clock()
    if now - lastHeadBox < 0.4 then return end
    lastHeadBox = now

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local head = p.Character:FindFirstChild("Head")
            if head then
                local isSame = S.headTeamCheck and sameTeam(p)
                if S.headHitbox and not isSame then
                    if not headBoxSaved[p] or headBoxSaved[p].char ~= p.Character then
                        headBoxSaved[p] = {
                            char = p.Character,
                            Size = head.Size,
                            Color = head.Color,
                            Material = head.Material,
                            Transparency = head.Transparency,
                            CanQuery = head.CanQuery,
                        }
                    end
                    local s = S.headSize
                    head.Size = Vector3.new(s, s, s)
                    head.Transparency = 0.7
                    head.Color = Color3.fromRGB(255, 0, 0)
                    head.Material = Enum.Material.Neon
                    head.CanQuery = true
                elseif headBoxSaved[p] then
                    local o = headBoxSaved[p]
                    if o.char == p.Character then
                        pcall(function()
                            head.Size = o.Size
                            head.Color = o.Color
                            head.Material = o.Material
                            head.Transparency = o.Transparency
                            head.CanQuery = o.CanQuery
                        end)
                    end
                    headBoxSaved[p] = nil
                end
            end
        end
    end
end)

local silent = {installed = false, mode = nil, create = nil, original = nil, character = nil, shots = 0, assisted = 0}

local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude
rp.IgnoreWater = true

local function buildRayFilter()
    local f = {}
    local c = LP.Character
    if c then table.insert(f, c) end
    local cam = workspace.CurrentCamera
    if cam then table.insert(f, cam) end
    local myVehicle = getMyVehicle()
    if myVehicle then table.insert(f, myVehicle) end
    local lps = workspace:FindFirstChild("LocalPartStorage")
    if lps then table.insert(f, lps) end
    local shells = getShellsFolder()
    if shells then table.insert(f, shells) end
    local gs = workspace:FindFirstChild("Game Systems")
    if gs then
        for _, name in ipairs({
            "ACS_WorkSpace", "Boat Workspace", "Tank Workspace", "Vehicle Workspace",
            "Helicopter Workspace", "Hovercraft Workspace", "Plane Workspace",
            "Gunship Workspace", "Submarine Workspace", "FireDamage",
        }) do
            local x = gs:FindFirstChild(name)
            if x then table.insert(f, x) end
        end
    end
    return f
end

local function isVisible(part, origin)
    local c = LP.Character
    if not c or not part then return false, nil end
    rp.FilterDescendantsInstances = buildRayFilter()
    local dir = part.Position - origin
    local result = workspace:Raycast(origin, dir, rp)
    if not result then return true, nil end
    if result.Instance:IsDescendantOf(part.Parent) then return true, result.Instance end
    return false, result.Instance
end

local function getSilentTarget(origin)
    if not (S.silent or S.instantBullets) then return nil end
    if S.silentChance < 100 and math.random(1, 100) > S.silentChance then return nil end
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local center
    if UIS.TouchEnabled and not UIS.KeyboardEnabled and not UIS.MouseEnabled then
        center = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
    else
        center = UIS:GetMouseLocation()
    end
    local allowAll = S.silentExtend
    local best, bestDist = nil, (allowAll and 1e9 or S.silentFov)

    local function consider(part, model)
        if not part or not part.Parent then return end
        local pos, onScreen = cam:WorldToViewportPoint(part.Position)
        if not (onScreen or allowAll) then return end
        local d = (Vector2.new(pos.X, pos.Y) - center).Magnitude
        if d >= bestDist then return end
        local chosen = part
        if S.silentWall then
            local visible, hitPart = isVisible(part, origin)
            if not visible then
                local root = model and (model.PrimaryPart or model:FindFirstChild("HumanoidRootPart"))
                if root then visible, hitPart = isVisible(root, origin) end
            end
            if not visible then return end
            if hitPart then chosen = hitPart end
        end
        best, bestDist = chosen, d
    end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local c = p.Character
            local hum = c:FindFirstChild("Humanoid")
            local isSame = (S.silentTeam and sameTeam(p)) or isFriendOf(p)
            if not c:FindFirstChildOfClass("ForceField") and not isSame and hum and hum.Health > 0 then
                local tPart = c:FindFirstChild(S.silentPart)
                    or c:FindFirstChild("Head")
                    or c.PrimaryPart
                    or c:FindFirstChild("HumanoidRootPart")
                consider(tPart, c)
            end
        end
    end

    if S.aimNpc then
        for _, rec in pairs(npcCache) do
            if rec.model.Parent and rec.hum.Health > 0 and not rec.model:FindFirstChildOfClass("ForceField") then
                consider(rec.model:FindFirstChild(S.silentPart) or rec.head or rec.root, rec.model)
            end
        end
    end
    return best
end

local function getUpvalueList(fn)
    if debug and debug.getupvalues then
        local ok, ups = pcall(debug.getupvalues, fn)
        if ok and type(ups) == "table" then return ups end
    end
    return nil
end

local function firstUpvalue(ups, test)
    if not ups then return nil end
    for _, v in pairs(ups) do
        local ok, res = pcall(test, v)
        if ok and res then return v end
    end
    return nil
end

local function functionName(fn)
    if debug and debug.info then
        local ok, name = pcall(debug.info, fn, "n")
        if ok then return name end
    end
    return nil
end

-- 弹道预判：解 |相对位置 + 速度t - 加速度t²/2| = 弹速*t
local function solveIntercept(origin, position, velocity, speed, acceleration, maxTime)
    if not speed or speed <= 0 then return nil end
    local relative = position - origin
    local t = math.max(0.001, relative.Magnitude / speed)
    for _ = 1, 12 do
        local q = relative + velocity * t - acceleration * (0.5 * t * t)
        local length = q.Magnitude
        if length < 0.001 then return nil end
        local errorDistance = length - speed * t
        if math.abs(errorDistance) < 0.05 then return q.Unit, t end
        local derivative = q:Dot(velocity - acceleration * t) / length - speed
        if math.abs(derivative) < 0.001 then return nil end
        local nextTime = t - errorDistance / derivative
        if nextTime <= 0 or nextTime > maxTime then return nil end
        t = nextTime
    end
    local q = relative + velocity * t - acceleration * (0.5 * t * t)
    if math.abs(q.Magnitude - speed * t) <= 0.25 then return q.Unit, t end
    return nil
end

-- RPG / 载具目标选择：优先 HeatseekSeat 载具，其次玩家 / NPC
local rpgTargetPart
local function getRPGTarget(origin)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local center = cam.ViewportSize / 2
    local maxDist = S.rpgMaxDist or 5000
    local fov = S.rpgFov or 300
    local myVehicle = getMyVehicle()
    local best, bestScore

    local function consider(part, model, player)
        if not part or not part.Parent then return end
        if model == myVehicle then return end
        if S.rpgTeamCheck and player and sameTeam(player) then return end
        local pos, onScreen = cam:WorldToViewportPoint(part.Position)
        if not onScreen then return end
        local pixels = (Vector2.new(pos.X, pos.Y) - center).Magnitude
        if pixels > fov then return end
        local dist = (part.Position - origin).Magnitude
        if dist > maxDist then return end
        if S.rpgVisible and not isVisible(part, origin) then return end
        local score = pixels + dist * 0.01
        if not bestScore or score < bestScore then
            best, bestScore = part, score
        end
    end

    if S.rpgVehicles then
        for _, rec in ipairs(getVehicleRecords()) do
            if rec.model.Parent and rec.root and rec.root.Parent then
                if not rec.health or rec.health.Value > 0 then
                    consider(rec.root, rec.model, rec.player)
                end
            end
        end
    end
    if not best then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and p.Character and not p.Character:FindFirstChildOfClass("ForceField") then
                local hum = p.Character:FindFirstChild("Humanoid")
                local head = p.Character:FindFirstChild("Head") or p.Character:FindFirstChild("HumanoidRootPart")
                if hum and hum.Health > 0 and head then consider(head, p.Character, p) end
            end
        end
        if S.aimNpc then
            for _, rec in pairs(npcCache) do
                if rec.model.Parent and rec.hum.Health > 0 then
                    consider(rec.head or rec.root, rec.model, nil)
                end
            end
        end
    end
    rpgTargetPart = best
    return best
end

-- 新版 ACS：ACS_Client.ACS_Framework -> getsenv(Shoot) -> upvalue[14] = CreateBullet
local function resolveACS()
    local c = LP.Character
    local client = c and c:FindFirstChild("ACS_Client")
    local framework = client and client:FindFirstChild("ACS_Framework")
    if not framework or not getsenv then return nil end
    local ok, env = pcall(getsenv, framework)
    if not ok or type(env) ~= "table" or type(env.Shoot) ~= "function" then return nil end
    local shootUps = getUpvalueList(env.Shoot)
    local create = firstUpvalue(shootUps, function(v)
        return type(v) == "function" and functionName(v) == "CreateBullet"
    end)
    if not create and shootUps then create = shootUps[14] end
    if type(create) ~= "function" then return nil end
    if not getUpvalueList(create) then return nil end
    return {create = create, shoot = env.Shoot, character = c}
end

local function planACSShot(acs, ads)
    if acs.character ~= LP.Character then return nil end
    -- 每次射击重新读取 upvalue，切枪后 config/tool 不会过期
    local ups = getUpvalueList(acs.create)
    if not ups then return nil end
    local config = firstUpvalue(ups, function(v)
        return type(v) == "table" and (v.Type == "Gun" or v.Type == "Launcher")
    end)
    local tool = firstUpvalue(ups, function(v)
        return isInstance(v) and v:IsA("Tool")
    end)
    local serializer = firstUpvalue(ups, function(v)
        return type(v) == "table" and type(v.ToArray) == "function"
    end)
    local events = firstUpvalue(ups, function(v)
        return isInstance(v) and v:FindFirstChild("ServerBullet") ~= nil
    end)
    local shootModule = firstUpvalue(ups, function(v)
        return type(v) == "table" and type(v.fire) == "function"
    end)
    if type(config) ~= "table" or not tool or not tool.Parent or not serializer or not events then
        return nil
    end
    local isLauncher = (config.Type == "Launcher")
    local wantLauncher = isLauncher and S.rpgAuto
    local wantGun = (config.Type == "Gun") and (S.silent or S.instantBullets)
    if not wantLauncher and not wantGun then return nil end
    if wantGun and config.CustomShellType and config.CustomShellType ~= "Bullet" then return nil end
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local origin
    if ads then
        origin = cam.CFrame.Position
    else
        local shootUps = getUpvalueList(acs.shoot)
        local viewmodel = shootUps and shootUps[2]
        local handle = viewmodel and viewmodel:FindFirstChild("Handle")
        local muzzle = handle and handle:FindFirstChild("Muzzle")
        origin = muzzle and muzzle.WorldCFrame.Position or cam.CFrame.Position
    end
    local target
    if wantLauncher then
        target = getRPGTarget(origin)
    else
        target = getSilentTarget(origin)
    end
    if not target then return nil end
    local speed = tonumber(config.MuzzleVelocity) or tonumber(config.ShellSpeed) or 400
    local maxDist = tonumber(config.ShellMaxDist) or 7000
    if wantLauncher and S.rpgMaxDist then maxDist = math.min(maxDist, S.rpgMaxDist) end
    local dist = (target.Position - origin).Magnitude
    if dist < 0.01 or dist > maxDist then return nil end
    local acceleration = Vector3.new(0, -(workspace.Gravity or 196.2) / 2, 0)
    local velocity = Vector3.zero
    if wantLauncher then
        if S.rpgPrediction and target.AssemblyLinearVelocity then
            velocity = target.AssemblyLinearVelocity
        end
    elseif S.silentPrediction > 0 and target.AssemblyLinearVelocity then
        velocity = target.AssemblyLinearVelocity
    end
    local direction = solveIntercept(origin, target.Position, velocity, speed, acceleration,
        math.min(15, maxDist / math.max(speed, 1)))
    if not direction then
        direction = (target.Position - origin).Unit
    end
    local shellType = wantLauncher and (config.CustomShellType or "Explosive") or "Bullet"
    local shellName = config.CustomShellName or shellType
    local data = {
        weaponName = tool.Name,
        bulletID = LP.Name .. tostring(LP.UserId) .. tostring(math.floor(tick() * 1000)) .. tostring(math.random(111, 999)),
        maxPenetrationCount = config.maxPenetrationCount or 3,
        currentPenetrationCount = 0,
        penetrationMultiplier = config.penetrationMultiplier or 0.8,
        shellType = shellType,
        shellName = shellName,
        localShellName = (wantGun and ads) and "Invisible" or shellName,
        shellSpeed = speed,
        shellMaxDist = maxDist,
        filterDescendants = {acs.character},
        origin = origin,
    }
    return {
        origin = origin, direction = direction, data = data, shoot = shootModule,
        serializer = serializer, events = events,
        explosive = wantLauncher, rpg = wantLauncher,
        instant = (wantLauncher and S.rpgInstant) or (wantGun and S.instantBullets),
    }
end

-- 即时命中：复用游戏 BulletHitDetector / ExplosiveHitDetector
local bulletDetector, explosiveDetector
local function getDetector(explosive)
    if explosive and explosiveDetector then return explosiveDetector end
    if not explosive and bulletDetector then return bulletDetector end
    local modules = RS:FindFirstChild("Modules")
    local projectile = modules and modules:FindFirstChild("Projectile")
    if not projectile then return nil end
    local mod = projectile:FindFirstChild(explosive and "ExplosiveHitDetector" or "BulletHitDetector")
    if not mod then return nil end
    local ok, loaded = pcall(require, mod)
    if ok and type(loaded) == "table" then
        if explosive then explosiveDetector = loaded else bulletDetector = loaded end
        return loaded
    end
    return nil
end

local function resolveInstant(shot)
    local detector = getDetector(shot.explosive)
    if not detector or type(detector.onHit) ~= "function" then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    local excluded = {LP.Character}
    local cam = workspace.CurrentCamera
    if cam then table.insert(excluded, cam) end
    local shells = getShellsFolder()
    if shells then table.insert(excluded, shells) end
    local proxy = Instance.new("Part")
    proxy.Name = "WT_Merge_Impact"
    proxy.Anchored = true
    proxy.CanCollide = false
    proxy.Transparency = 1
    proxy.Size = Vector3.new(0.2, 0.2, 0.2)
    proxy.Parent = workspace
    local ok = pcall(function()
        local origin = shot.origin
        local ray = shot.direction.Unit * (shot.data.shellMaxDist or 7000)
        for _ = 1, 32 do
            params.FilterDescendantsInstances = excluded
            local hit = workspace:Raycast(origin, ray, params)
            if not hit then break end
            local part = hit.Instance
            local pierces = false
            if type(detector.canRayPierce) == "function" then
                local before = shot.data.currentPenetrationCount or 0
                local okPierce, result = pcall(detector.canRayPierce, LP, part, shot.data)
                local after = shot.data.currentPenetrationCount or 0
                pierces = okPierce and result or false
                -- canRayPierce 内部已结算穿透伤害时不再重复 onHit
                if after > before then pierces = true end
            end
            if not pierces then
                if shot.explosive then proxy.Position = hit.Position end
                pcall(detector.onHit, LP, part, hit.Position, proxy, shot.data, hit)
                break
            end
            if table.find(excluded, part) then break end
            table.insert(excluded, part)
        end
    end)
    pcall(function() proxy:Destroy() end)
    return ok
end

local function fireACS(acs, shot)
    local ev = shot.events and shot.events:FindFirstChild("ServerBullet")
    if not ev or not shot.serializer or type(shot.serializer.ToArray) ~= "function" then return false end
    if shot.shoot and type(shot.shoot.fire) == "function" then
        pcall(shot.shoot.fire, LP, shot.origin, shot.direction, shot.data)
    end
    local fired = pcall(function()
        ev:FireServer(shot.origin, shot.direction, shot.serializer.ToArray(shot.data))
    end)
    if fired and shot.instant then pcall(resolveInstant, shot) end
    return fired
end

local function installLegacySilent()
    if silent.installed and silent.mode == "FastCast" then return true end
    local bfs = RS:FindFirstChild("BulletFireSystem")
    local fast = bfs and bfs:FindFirstChild("FastCastRedux")
    local active = fast and fast:FindFirstChild("ActiveCast")
    if not active then return false end
    local ok, ac = pcall(require, active)
    if not ok or type(ac) ~= "table" then return false end
    local newFn = rawget(ac, "new")
    if type(newFn) ~= "function" then return false end
    local old
    local okHook = pcall(function()
        old = hookfunction(newFn, newcclosure(function(self, origin, direction, velocity, ...)
            if not S.silent then
                return old(self, origin, direction, velocity, ...)
            end
            local target = getSilentTarget(origin)
            if target then
                silent.shots = (silent.shots or 0) + 1
                local pos = target.Position
                if S.silentPrediction > 0 then
                    local dist = (pos - origin).Magnitude
                    pos = pos + target.AssemblyLinearVelocity * (dist / 500) * S.silentPrediction
                end
                local dir = pos - origin
                silent.assisted = (silent.assisted or 0) + 1
                return old(self, origin, dir, dir.Unit * 9e9, ...)
            end
            return old(self, origin, direction, velocity, ...)
        end))
    end)
    if not okHook then return false end
    silent.original = old
    silent.mode = "FastCast"
    silent.installed = true
    silent.create = newFn
    silent.character = LP.Character
    return true
end

local function installSilent()
    if not hookfunction or not newcclosure then
        notify("Silent Aim", "执行器缺少 hookfunction/newcclosure，无法注入。")
        return false
    end

    local acs = resolveACS()
    if acs then
        if silent.installed and silent.mode == "ACS" and silent.create == acs.create
            and silent.character == LP.Character then
            return true
        end
        if silent.create then pcall(restorefunction, silent.create) end
        local original
        local okHook, err = pcall(function()
            original = hookfunction(acs.create, newcclosure(function(ads)
                if not (S.silent or S.rpgAuto or S.instantBullets) or acs.character ~= LP.Character then
                    return original(ads)
                end
                silent.shots = (silent.shots or 0) + 1
                local ok, shot = pcall(planACSShot, acs, ads)
                if not ok or not shot then return original(ads) end
                if not fireACS(acs, shot) then return original(ads) end
                silent.assisted = (silent.assisted or 0) + 1
                return nil
            end))
        end)
        if okHook then
            silent.installed = true
            silent.mode = "ACS"
            silent.create = acs.create
            silent.original = original
            silent.character = LP.Character
            return true
        end
        notify("Silent Aim", "ACS 注入失败，回退旧版 FastCast：" .. tostring(err))
    end

    if installLegacySilent() then return true end
    notify("Silent Aim", "未找到 ACS_Framework.Shoot 或旧版 ActiveCast，静默瞄准不可用。")
    return false
end

task.spawn(function()
    while ScriptAlive and task.wait(2) do
        if S.silent or S.rpgAuto or S.instantBullets then pcall(installSilent) end
    end
end)

-- [2026 Mig-23] 火箭弹静默：hook PlaneControl.WeaponModule.GetAimPoint
local rocketHook, rocketPlane, rocketModule
local function uninstallRocketAim()
    if rocketHook then pcall(restorefunction, rocketHook) end
    rocketHook, rocketPlane, rocketModule = nil, nil, nil
end

local function installRocketAim()
    local c = LP.Character
    local control = c and c:FindFirstChild("PlaneControl")
    if not control or not hookfunction or not newcclosure then return false end
    if rocketPlane == c and rocketHook then return true end
    local weaponModule = control:FindFirstChild("WeaponModule")
    if not weaponModule then return false end
    local ok, module = pcall(require, weaponModule)
    if not ok or type(module) ~= "table" or type(module.SetPlane) ~= "function" then return false end
    local ups = getUpvalueList(module.SetPlane)
    local aimFn = ups and ups[16]
    if type(aimFn) ~= "function" or functionName(aimFn) ~= "GetAimPoint" then return false end
    uninstallRocketAim()
    local original
    local okHook = pcall(function()
        original = hookfunction(aimFn, newcclosure(function(plane, distance)
            if not S.rocketAim then return original(plane, distance) end
            local cam = workspace.CurrentCamera
            if not cam then return original(plane, distance) end
            local origin = cam.CFrame.Position
            local target = getRPGTarget(origin)
            if not target then return original(plane, distance) end
            local acceleration = Vector3.new(0, -(workspace.Gravity or 196.2) / 2, 0)
            local direction = solveIntercept(origin, target.Position, Vector3.zero, 600, acceleration, 12)
            if not direction then return original(plane, distance) end
            return origin + direction * 1000
        end))
    end)
    if not okHook then return false end
    rocketHook, rocketPlane, rocketModule = aimFn, c, module
    return true
end

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.rocketAim then
            if LP.Character ~= rocketPlane then
                uninstallRocketAim()
                pcall(installRocketAim)
            end
        elseif rocketHook then
            uninstallRocketAim()
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.noRecoil then
            local c = getChar()
            if c then
                local bags = {c}
                local bp = LP:FindFirstChild("Backpack")
                if bp then table.insert(bags, bp) end
                for _, bag in ipairs(bags) do
                    for _, tool in ipairs(bag:GetChildren()) do
                        if tool:IsA("Tool") then
                            local settings = tool:FindFirstChild("ACS_Settings") or tool:FindFirstChild("Settings")
                            if settings then
                                pcall(function()
                                    local s = require(settings)
                                    if type(s) == "table" then
                                        s.Recoil = 0
                                        s.Spread = 0
                                    end
                                end)
                            end
                        end
                    end
                end
            end
        end
    end
end)

local farmVisited = {}

local function findFarmTarget()
    local hrp = getHRP()
    if not hrp then return nil end
    local best, bestD

    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            
            local isBarrel = obj.Name == "MainPart" and obj:FindFirstChild("Drop") and obj:FindFirstChild("Pickup")
            
            local isOil = obj.Name == "OilDrum"
            local isCrate = obj.Name == "SupplyCrate"
            local kind = nil
            if isBarrel or isOil then kind = "油桶" elseif isCrate then kind = "补给箱" end
            if kind and (S.farmFilter == "全部" or S.farmFilter == kind) then
                local visited = false
                for _, pos in ipairs(farmVisited) do
                    if (obj.Position - pos).Magnitude < 10 then visited = true break end
                end
                if not visited then
                    local d = (obj.Position - hrp.Position).Magnitude
                    if not bestD or d < bestD then
                        best = obj
                        bestD = d
                    end
                end
            end
        end
    end
    return best
end

local farmBusy = false

local function farmStep()
    if farmBusy then return end
    farmBusy = true
    local ok, err = pcall(function()
        if not alive() then return end
        local hrp = getHRP()
        if not hrp then return end
        local target = findFarmTarget()
        if not target then return end

        table.insert(farmVisited, target.Position)
        local saved = hrp.CFrame
        tweenTo(target.Position + Vector3.new(0, 2, 0), 0.7)
        local part = target:FindFirstChild("Pickup") or target:FindFirstChild("Drop") or target
        touch(part)
        task.wait(0.25)
        touch(target)
        task.wait(0.25)
        hrp.CFrame = saved
        task.wait(0.3)
    end)
    farmBusy = false
    if not ok then warn("[WT Merge] farmStep: " .. tostring(err)) end
end

task.spawn(function()
    while ScriptAlive and task.wait(0.8) do
        if S.autoFarm then task.spawn(farmStep) end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(0.8) do
        if S.autoCollect then
            local t = findMyTycoon()
            if t then
                local ess = t:FindFirstChild("Essentials")
                local col = nil
                local cp = ess and ess:FindFirstChild("CollectorParts")
                if cp then
                    local exact = cp:FindFirstChild("Collector")
                    if exact and exact:IsA("BasePart") then col = exact end
                end
                if not col and ess then
                    for _, d in ipairs(ess:GetDescendants()) do
                        if d:IsA("BasePart") and d.Name == "Collector" then col = d break end
                    end
                end
                if not col and ess then
                    local folder = ess:FindFirstChild("Collector")
                    if folder then col = folder:FindFirstChild("Handle") or folder:FindFirstChildWhichIsA("BasePart") end
                end
                if col then touch(col) end
            end
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.autoBuild then
            local t = findMyTycoon()
            if t then
                local buttons = t:FindFirstChild("Buttons")
                if buttons then
                    for _, b in ipairs(buttons:GetChildren()) do
                        local head = b:FindFirstChild("Head")
                        if head and head:IsA("BasePart") and head:FindFirstChild("TouchInterest") then
                            touch(head)
                        end
                    end
                end
            end
            task.wait(S.buildDelay)
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(1.2) do
        if S.autoBuy then
            local t = findMyTycoon()
            if t then
                local cash = getCash()
                local containers = {}
                local unpurchased = t:FindFirstChild("UnpurchasedButtons")
                if unpurchased then table.insert(containers, unpurchased) end
                local buttons = t:FindFirstChild("Buttons")
                if buttons then table.insert(containers, buttons) end

                for _, container in ipairs(containers) do
                    local seen = {}
                    for _, b in ipairs(container:GetDescendants()) do
                        if b:IsA("BasePart") and (b.Name == "Button" or b.Name == "Neon") and b.Transparency < 1 then
                            local parent = b.Parent or b
                            if not seen[parent] then
                                seen[parent] = true
                                local lower = string.lower(parent.Name or b.Name)
                                if not (string.find(lower, "rebirth") or string.find(lower, "daily")) then
                                    local costObj = parent:FindFirstChild("Cost")
                                    local cost = readCost(costObj)
                                    if cash >= cost then touch(b) end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end)

local lastArmorPick = 0
task.spawn(function()
    while ScriptAlive and task.wait(3) do
        if S.autoPick then
            local t = findMyTycoon()
            if t then
                local ess = t:FindFirstChild("Essentials")
                if ess then
                    local armor = findArmor(ess, S.armorTier)
                    local hrp = getHRP()
                    if armor and hrp and (armor.Position - hrp.Position).Magnitude > 8 then
                        if os.clock() - lastArmorPick > 15 then
                            lastArmorPick = os.clock()
                            local old = hrp.CFrame
                            hrp.CFrame = armor.CFrame + Vector3.new(0, 3, 0)
                            task.wait(0.4)
                            touch(armor)
                            task.wait(0.3)
                            hrp.CFrame = old
                        end
                    elseif armor then
                        touch(armor)
                    end
                end
                for _, folderName in ipairs({"Weapons", "Essentials"}) do
                    local folder = t:FindFirstChild(folderName)
                    if folder then
                        for _, d in ipairs(folder:GetDescendants()) do
                            if d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then
                                touch(d.Parent)
                            end
                        end
                    end
                end
            end
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(3) do
        if S.autoCapture then
            local pts = workspace:FindFirstChild("CapturablePoints") or workspace:FindFirstChild("CapturePoints")
            if pts then
                for _, p in ipairs(pts:GetChildren()) do
                    local status = p:FindFirstChild("Status")
                    local mine = LP:GetAttribute("MG_Team") or LP:GetAttribute("SquadIndex")
                        or (LP.Team and LP.Team.Name)
                    local targetTeam = p:GetAttribute("MG_Team") or (status and status.Value)
                    if mine ~= nil and tostring(targetTeam) ~= tostring(mine) then
                        local root = p:FindFirstChild("Root") or p:FindFirstChildWhichIsA("BasePart")
                        if root then
                            local hrp = getHRP()
                            if hrp then hrp.CFrame = root.CFrame + Vector3.new(0, 3, 0) end
                            task.wait(5)
                        end
                    end
                end
            end
        end
    end
end)

local lastAura = 0

onHeartbeat(function()
    if not S.aura then return end
    local now = os.clock()
    if now - lastAura < S.auraRate then return end
    lastAura = now

    local c = getChar()
    local hrp = c and c:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local equipped = c:FindFirstChildWhichIsA("Tool")
    if S.auraWeaponOnly and not equipped then return end

    local target, bestD
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local head = p.Character:FindFirstChild("Head")
            local hum = p.Character:FindFirstChild("Humanoid")
            if head and hum and hum.Health > 0 then
                local isSame = S.auraTeamCheck and sameTeam(p)
                if not isSame then
                    local d = (head.Position - hrp.Position).Magnitude
                    if d <= S.auraRadius and (not bestD or d < bestD) then
                        target = head
                        bestD = d
                    end
                end
            end
        end
    end

    if target then
        workspace.CurrentCamera.CFrame = CFrame.new(workspace.CurrentCamera.CFrame.Position, target.Position)
        local tool = equipped
        if not tool then
            local bp = LP:FindFirstChild("Backpack")
            if bp then
                for _, t in ipairs(bp:GetChildren()) do
                    if t:IsA("Tool") then
                        tool = t
                        pcall(function() c.Humanoid:EquipTool(t) end)
                        break
                    end
                end
            end
        end
        if tool then pcall(function() tool:Activate() end) end
    end
end)

local function isRPG(tool)
    local n = string.lower(tool.Name)
    return string.find(n, "rpg") or string.find(n, "rocket") or string.find(n, "launcher")
        or string.find(n, "bazooka") or string.find(n, "stinger") or string.find(n, "javelin")
        or string.find(n, "missile")
end

local function findRPG()
    local c = getChar()
    if not c then return nil end
    local equipped = c:FindFirstChildWhichIsA("Tool")
    if equipped and isRPG(equipped) then return equipped end
    local bp = LP:FindFirstChild("Backpack")
    if bp then
        for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") and isRPG(t) then return t end
        end
    end
    return nil
end

local rpgWarned = false

task.spawn(function()
    while ScriptAlive and task.wait(0.2) do
        if S.rpgAuto then
            local rate = math.max(0.1, 1 / math.max(0.1, S.rpgRate))
            local tool = findRPG()
            if tool then
                local c = getChar()
                if tool.Parent ~= c then
                    pcall(function() c.Humanoid:EquipTool(tool) end)
                    task.wait(0.3)
                end
                local cam = workspace.CurrentCamera
                if cam then
                    local target = getRPGTarget(cam.CFrame.Position)
                    if target and S.rpgAutoFire then
                        -- ACS hook 会接管弹道；未注入时才用镜头瞄准兜底
                        if silent.mode ~= "ACS" then
                            cam.CFrame = CFrame.new(cam.CFrame.Position, target.Position)
                        end
                        pcall(function() tool:Activate() end)
                    end
                end
            elseif not rpgWarned then
                rpgWarned = true
                notify("RPG", "背包里没有 RPG/Rocket/Launcher 类武器，请先购买或拾取。")
            end
            task.wait(rate)
        end
    end
end)

local gunSaved = {}
local function gunKind(n)
    if string.find(n, "spread", 1, true) then return "spread" end
    if string.find(n, "sway", 1, true) then return "sway" end
    if string.find(n, "bulletdrop", 1, true) or string.find(n, "bulletgravity", 1, true) then return "drop" end
    return nil
end

local function applyGunMods()
    for v in pairs(gunSaved) do
        if not v.Parent then gunSaved[v] = nil end
    end
    local c = getChar()
    if not c then return end
    local tools = {}
    local eq = c:FindFirstChildWhichIsA("Tool")
    if eq then table.insert(tools, eq) end
    local bp = LP:FindFirstChild("Backpack")
    if bp then
        for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") then table.insert(tools, t) end
        end
    end
    for _, tool in ipairs(tools) do
        for _, v in ipairs(tool:GetDescendants()) do
            if v:IsA("ValueBase") and type(v.Value) == "number" then
                local kind = gunKind(string.lower(v.Name))
                if kind then
                    local active = (kind == "spread" and S.noSpread)
                        or (kind == "sway" and S.noSway)
                        or (kind == "drop" and S.noDrop)
                    if active then
                        if not gunSaved[v] then gunSaved[v] = {base = v.Value, kind = kind} end
                        v.Value = 0
                    elseif gunSaved[v] then
                        v.Value = gunSaved[v].base
                        gunSaved[v] = nil
                    end
                end
            end
        end
    end
end

task.spawn(function()
    while ScriptAlive and task.wait(0.3) do
        if S.noSpread or S.noSway or S.noDrop or next(gunSaved) then
            applyGunMods()
        end
    end
end)

local function helpAlly()
    local hrp = getHRP()
    if not hrp then return end
    local best, bestD
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then
            local h = p.Character:FindFirstChild("Humanoid")
            local his = p.Character:FindFirstChild("HumanoidRootPart")
            if h and his and h.Health > 0 and h.Health / h.MaxHealth < 0.45 then
                if not sameTeam(p) then
                    local d = (his.Position - hrp.Position).Magnitude
                    if not bestD or d < bestD then best = his; bestD = d end
                end
            end
        end
    end
    if best then
        hrp.CFrame = best.Position + Vector3.new(0, 2, 3)
        task.wait(0.2)
        pcall(function()
            VirtualInput:SendKeyEvent(true, Enum.KeyCode.E, false, game)
            task.wait(0.05)
            VirtualInput:SendKeyEvent(false, Enum.KeyCode.E, false, game)
        end)
    end
end

local function repairBase()
    local base = findMyTycoon() or workspace:FindFirstChild("Base") or workspace:FindFirstChild("PlayerBase")
    if not base then notify("基地维修", "找不到 Base。") return end
    local hrp = getHRP()
    if not hrp then return end
    for _, part in ipairs(base:GetDescendants()) do
        if part:IsA("BasePart") and (part.Name:match("Wall") or part.Name:match("Defense")) then
            hrp.CFrame = part.Position + Vector3.new(0, 2, 3)
            task.wait(0.2)
            pcall(function()
                VirtualInput:SendKeyEvent(true, Enum.KeyCode.R, false, game)
                task.wait(0.05)
                VirtualInput:SendKeyEvent(false, Enum.KeyCode.R, false, game)
            end)
            break
        end
    end
end

local function applyLowGraphic()
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            pcall(function() obj.Material = Enum.Material.SmoothPlastic end)
        end
    end
end

local DrawingAPI = nil
pcall(function() DrawingAPI = Drawing end)

local function uiSize(n)
    return math.max(8, math.floor(n * (S.uiScale or 1) + 0.5))
end

local function newDrawing(class)
    if not DrawingAPI then return nil end
    local ok, obj = pcall(function() return DrawingAPI.new(class) end)
    if ok then return obj end
    return nil
end

local drawESP = {}
local function hideDrawESP(t)
    if not t then return end
    for _, obj in pairs(t) do
        pcall(function() obj.Visible = false end)
    end
end

local function ensureDrawESP(p)
    local t = drawESP[p]
    if t then return t end
    t = {
        box = newDrawing("Square"),
        name = newDrawing("Text"),
        dist = newDrawing("Text"),
        hpBg = newDrawing("Square"),
        hpBar = newDrawing("Square"),
        hpText = newDrawing("Text"),
        armorText = newDrawing("Text"),
        tracer = newDrawing("Line"),
    }
    if not t.box then return nil end
    t.box.Thickness = 1
    t.box.Filled = false
    t.box.Transparency = 1
    t.name.Size = 14
    t.name.Center = false
    t.name.Outline = true
    t.name.Font = 2
    t.dist.Size = 12
    t.dist.Center = false
    t.dist.Outline = true
    t.hpBg.Filled = true
    t.hpBg.Thickness = 0
    t.hpBg.Transparency = 1
    t.hpBar.Filled = true
    t.hpBar.Thickness = 0
    t.hpBar.Transparency = 1
    t.hpText.Size = 11
    t.hpText.Center = true
    t.hpText.Outline = true
    t.armorText.Size = 11
    t.armorText.Center = false
    t.armorText.Outline = true
    t.tracer.Thickness = 1
    t.tracer.Transparency = 1
    drawESP[p] = t
    return t
end

local lastDrawESP = 0
local function updateDrawESP()
    if not DrawingAPI then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local center = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)

    for _, p in ipairs(Players:GetPlayers()) do
        local t = drawESP[p]
        local show = S.espDraw and p ~= LP and p.Character ~= nil
        if show then
            local c = p.Character
            local head = c:FindFirstChild("Head")
            local hrp = c:FindFirstChild("HumanoidRootPart")
            local hum = c:FindFirstChild("Humanoid")
            local isSame = S.espTeamCheck and sameTeam(p)
            local hasGun = (not S.espHasGun) or (c:FindFirstChildWhichIsA("Tool") ~= nil)
            if head and hrp and hum and hum.Health > 0 and not isSame and hasGun then
                local hpos, hon = cam:WorldToViewportPoint(head.Position + Vector3.new(0, 0.8, 0))
                local fpos, fon = cam:WorldToViewportPoint(hrp.Position - Vector3.new(0, 2.8, 0))
                local dist = (cam.CFrame.Position - head.Position).Magnitude
                if hon and fon and dist <= S.espMaxDist then
                    t = ensureDrawESP(p)
                    if t then
                        local h = math.abs(fpos.Y - hpos.Y)
                        local w = math.max(18, h * 0.55)
                        local x = hpos.X - w / 2
                        local y = hpos.Y

                        t.name.Size = uiSize(14)
                        t.dist.Size = uiSize(12)
                        t.hpText.Size = uiSize(11)
                        t.box.Visible = S.espBox
                        t.box.Size = Vector2.new(w, h)
                        t.box.Position = Vector2.new(x, y)
                        t.box.Color = S.espColor
                        t.box.Filled = S.espBoxFill
                        t.box.Transparency = S.espBoxFill and 0.65 or 1

                        t.name.Visible = S.espName
                        t.name.Text = p.Name
                        t.name.Position = Vector2.new(x, y - 17)
                        t.name.Color = S.espColor

                        t.dist.Visible = S.espDist
                        t.dist.Text = tostring(math.floor(dist)) .. " studs"
                        t.dist.Position = Vector2.new(x, y + h + 4)
                        t.dist.Color = S.espColor

                        t.hpBg.Visible = S.espHealth
                        t.hpBg.Size = Vector2.new(w, 4)
                        t.hpBg.Position = Vector2.new(x, y + h + 18)
                        t.hpBg.Color = Color3.fromRGB(20, 20, 20)

                        t.hpBar.Visible = S.espHealth
                        t.hpBar.Size = Vector2.new(w * math.clamp(hum.Health / hum.MaxHealth, 0, 1), 4)
                        t.hpBar.Position = Vector2.new(x, y + h + 18)
                        t.hpBar.Color = Color3.fromRGB(60, 255, 120)

                        t.hpText.Visible = S.espHealthText
                        t.hpText.Text = tostring(math.floor(hum.Health)) .. " / " .. tostring(math.floor(hum.MaxHealth))
                        t.hpText.Position = Vector2.new(x, y + h + 24)
                        t.hpText.Color = Color3.fromRGB(255, 255, 255)

                        local armor = c:GetAttribute("Armor") or c:GetAttribute("Armour")
                        if type(armor) ~= "number" then
                            local av = c:FindFirstChild("Armor") or c:FindFirstChild("Armour")
                            if av and av:IsA("ValueBase") then armor = av.Value end
                        end
                        t.armorText.Visible = type(armor) == "number" and armor > 0
                        if type(armor) == "number" and armor > 0 then
                            t.armorText.Text = "Armor " .. tostring(math.floor(armor))
                            t.armorText.Position = Vector2.new(x, y + h + 38)
                            t.armorText.Color = Color3.fromRGB(120, 200, 255)
                        end

                        t.tracer.Visible = S.espTracer
                        if S.tracerOrigin == "底部" then
                            t.tracer.From = Vector2.new(center.X, cam.ViewportSize.Y)
                        else
                            t.tracer.From = center
                        end
                        t.tracer.To = Vector2.new(hpos.X, hpos.Y)
                        t.tracer.Color = S.espColor
                    end
                else
                    hideDrawESP(t)
                end
            else
                hideDrawESP(t)
            end
        elseif t then
            hideDrawESP(t)
        end
    end
end

onRender(function()
    local now = os.clock()
    if now - lastDrawESP < 0.12 then return end
    lastDrawESP = now
    pcall(updateDrawESP)
end)

local function scanWorkspace(fn)
    local myChar = LP.Character
    for _, a in ipairs(workspace:GetChildren()) do
        if a ~= myChar then
            fn(a)
            for _, b in ipairs(a:GetChildren()) do
                fn(b)
                for _, cc in ipairs(b:GetChildren()) do
                    fn(cc)
                end
            end
        end
    end
end

-- NPC 缓存：新版 War Tycoon 的敌兵是 workspace 内的 Humanoid（非 Player）
task.spawn(function()
    while ScriptAlive and task.wait(2) do
        local fresh = {}
        local function add(hum)
            local model = hum.Parent
            if not model or not model:IsA("Model") or model == LP.Character then return end
            if Players:GetPlayerFromCharacter(model) then return end
            if hum.Health <= 0 then return end
            local head = model:FindFirstChild("Head")
            local root = model:FindFirstChild("HumanoidRootPart")
            if head and root and not root.Anchored
                and not (root.AssemblyRootPart and root.AssemblyRootPart.Anchored) then
                fresh[model] = {model = model, hum = hum, head = head, root = root}
            end
        end
        local okQuery, list = pcall(function() return workspace:QueryDescendants("Humanoid") end)
        if okQuery and type(list) == "table" then
            for _, hum in ipairs(list) do
                if hum:IsA("Humanoid") then add(hum) end
            end
        else
            local visit
            visit = function(obj, depth)
                if depth > 3 then return end
                local hum = obj:FindFirstChildOfClass("Humanoid")
                if hum then add(hum) end
                for _, child in ipairs(obj:GetChildren()) do
                    if child:IsA("Model") or child:IsA("Folder") then visit(child, depth + 1) end
                end
            end
            for _, obj in ipairs(workspace:GetChildren()) do
                if obj:IsA("Model") or obj:IsA("Folder") then visit(obj, 1) end
            end
        end
        npcCache = fresh
    end
end)

-- [2026 Auto Flares] 监听载具 RocketEvent（Locking / IncomingProjectile），
-- 走官方 FlareEvent，遵守 25 秒冷却与机身 Flares 状态。
local flarePlane, flareEvents, flareRemote, flareLast = nil, {}, nil, 0
local function unbindFlares()
    for _, conn in ipairs(flareEvents) do pcall(function() conn:Disconnect() end) end
    flareEvents = {}
    flarePlane, flareRemote = nil, nil
end

local function bindFlares()
    local model = getMyVehicle()
    if model ~= flarePlane then
        unbindFlares()
        flarePlane = model
        if not model then return end
        local net = model:FindFirstChild("Networking")
        local rocket = net and net:FindFirstChild("RocketEvent")
        flareRemote = net and net:FindFirstChild("FlareEvent")
        if rocket and rocket:IsA("RemoteEvent") then
            flareEvents[#flareEvents + 1] = rocket.OnClientEvent:Connect(function(kind)
                if not S.autoFlares then return end
                if kind ~= "IncomingProjectile" and kind ~= "Locking" then return end
                if os.clock() - flareLast < 26 then return end
                if model:GetAttribute("Flares") then return end
                local remote = flareRemote
                if not remote or not remote:IsA("RemoteEvent") then return end
                flareLast = os.clock()
                pcall(function() remote:FireServer() end)
                notify("Auto Flares", "检测到 " .. tostring(kind) .. "，已释放热诱弹。")
            end)
        end
    end
end

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.autoFlares then
            pcall(bindFlares)
        elseif flarePlane then
            unbindFlares()
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(0.7) do
        if S.autoDrones then
            local c = getChar()
            local tool = c and c:FindFirstChildWhichIsA("Tool")
            local hrp = c and c:FindFirstChild("HumanoidRootPart")
            if tool and hrp then
                local fired = false
                scanWorkspace(function(obj)
                    if not fired and obj:IsA("Model") and string.find(string.lower(obj.Name), "drone", 1, true) then
                        local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
                        if part and (part.Position - hrp.Position).Magnitude <= 900 then
                            fired = true
                            pcall(function()
                                workspace.CurrentCamera.CFrame = CFrame.new(workspace.CurrentCamera.CFrame.Position, part.Position)
                                tool:Activate()
                            end)
                        end
                    end
                end)
            end
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(0.8) do
        if S.autoOpenDoors then
            local hrp = getHRP()
            if hrp then
                scanWorkspace(function(obj)
                    local parent = obj.Parent
                    if not parent or not parent:IsA("BasePart") then return end
                    local nm = string.lower(parent.Name)
                    if not (string.find(nm, "door", 1, true) or string.find(nm, "gate", 1, true)
                        or string.find(nm, "shutter", 1, true)) then return end
                    if (parent.Position - hrp.Position).Magnitude > 25 then return end
                    if obj:IsA("ProximityPrompt") then
                        pcall(function() obj:InputHoldBegin() end)
                        task.delay(0.1, function() pcall(function() obj:InputHoldEnd() end) end)
                    elseif obj:IsA("ClickDetector") then
                        pcall(function() fireclickdetector(obj) end)
                    end
                end)
            end
        end
    end
end)

local function deleteDoorsAndGates()
    local targets = {}
    scanWorkspace(function(obj)
        if obj:IsA("Model") or obj:IsA("BasePart") then
            local n = string.lower(obj.Name)
            if string.find(n, "door", 1, true) or string.find(n, "gate", 1, true) then
                table.insert(targets, obj)
            end
        end
    end)
    local removed = 0
    for _, obj in ipairs(targets) do
        local ok = pcall(function() obj:Destroy() end)
        if ok then removed = removed + 1 end
    end
    notify("Delete Doors / Gates", "已移除 " .. tostring(removed) .. " 个门/闸门对象。")
end

local weaponHighlights = {}
task.spawn(function()
    while ScriptAlive and task.wait(0.7) do
        if S.weaponEsp then
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LP and p.Character then
                    for _, tool in ipairs(p.Character:GetChildren()) do
                        if tool:IsA("Tool") then
                            local h = weaponHighlights[tool]
                            if not h or not h.Parent then
                                h = Instance.new("Highlight")
                                h.Name = "WT_Merge_WeaponESP"
                                h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                                h.FillColor = Color3.fromRGB(255, 200, 60)
                                h.OutlineColor = Color3.fromRGB(255, 255, 255)
                                h.FillTransparency = 0.35
                                h.Parent = tool
                                weaponHighlights[tool] = h
                            end
                        end
                    end
                end
            end
        elseif next(weaponHighlights) ~= nil then
            for _, h in pairs(weaponHighlights) do pcall(function() h:Destroy() end) end
            weaponHighlights = {}
        end
    end
end)

local arrowObj = newDrawing("Triangle")
if arrowObj then
    arrowObj.Thickness = 2
    arrowObj.Filled = true
end
local lastArrow = 0
onRender(function()
    if not arrowObj then return end
    local now = os.clock()
    if now - lastArrow < 0.1 then return end
    lastArrow = now
    if not S.offScreenArrow then
        pcall(function() arrowObj.Visible = false end)
        return
    end
    pcall(function()
        local cam = workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize
        local cx, cy = vp.X / 2, vp.Y / 2
        local radius = math.min(vp.X, vp.Y) * 0.42
        local best, bestDist = nil, math.huge
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and p.Character then
                local head = p.Character:FindFirstChild("Head")
                local hum = p.Character:FindFirstChild("Humanoid")
                local isSame = S.espTeamCheck and sameTeam(p)
                if head and hum and hum.Health > 0 and not isSame then
                    local _, on = cam:WorldToViewportPoint(head.Position)
                    local d = (cam.CFrame.Position - head.Position).Magnitude
                    if not on and d < bestDist and d <= 2000 then
                        best, bestDist = head.Position, d
                    end
                end
            end
        end
        if not best then arrowObj.Visible = false; return end
        local rel = cam.CFrame:PointToObjectSpace(best)
        local ang = math.atan2(rel.X, -rel.Z)
        local dx, dy = math.sin(ang), -math.cos(ang)
        local tipX, tipY = cx + dx * radius, cy + dy * radius
        local backX, backY = tipX - dx * 16, tipY - dy * 16
        local px, py = -dy, dx
        arrowObj.PointA = Vector2.new(tipX, tipY)
        arrowObj.PointB = Vector2.new(backX + px * 9, backY + py * 9)
        arrowObj.PointC = Vector2.new(backX - px * 9, backY - py * 9)
        arrowObj.Color = S.espColor
        arrowObj.Visible = true
    end)
end)

local npcHighlights = {}
task.spawn(function()
    while ScriptAlive and task.wait(0.8) do
        if S.npcEsp then
            scanWorkspace(function(obj)
                if obj:IsA("Model") and obj ~= LP.Character then
                    local hum = obj:FindFirstChildOfClass("Humanoid")
                    if hum and not Players:GetPlayerFromCharacter(obj) then
                        local h = npcHighlights[obj]
                        if not h or not h.Parent then
                            h = Instance.new("Highlight")
                            h.Name = "WT_Merge_NPCESP"
                            h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                            h.FillColor = Color3.fromRGB(255, 130, 0)
                            h.OutlineColor = Color3.fromRGB(255, 255, 255)
                            h.FillTransparency = 0.4
                            h.Parent = obj
                            npcHighlights[obj] = h
                        end
                    end
                end
            end)
        elseif next(npcHighlights) ~= nil then
            for _, h in pairs(npcHighlights) do pcall(function() h:Destroy() end) end
            npcHighlights = {}
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(0.12) do
        if S.bhop then
            local c = getChar()
            local h = c and c:FindFirstChild("Humanoid")
            if h then
                local st = h:GetState()
                if st == Enum.HumanoidStateType.Running or st == Enum.HumanoidStateType.Landed then
                    pcall(function() UIS.JumpRequest:Fire() end)
                end
            end
        end
    end
end)

local vehVelocity
local function clearVehicleBoost()
    if vehVelocity then pcall(function() vehVelocity:Destroy() end) end
    vehVelocity = nil
end
task.spawn(function()
    while ScriptAlive and task.wait(0.1) do
        if S.vehSpeed or S.vehFly then
            local c = getChar()
            local h = c and c:FindFirstChild("Humanoid")
            local seat = h and h.SeatPart
            local veh = seat and seat.Parent
            local part = veh and (veh.PrimaryPart or veh:FindFirstChildWhichIsA("BasePart"))
            if part then
                if not vehVelocity or vehVelocity.Parent ~= part then
                    clearVehicleBoost()
                    local bv = Instance.new("BodyVelocity")
                    bv.Name = "WT_Merge_VehBoost"
                    bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
                    bv.Velocity = Vector3.new(0, 0, 0)
                    bv.Parent = part
                    vehVelocity = bv
                end
                local cam = workspace.CurrentCamera
                if not cam then return end
                local look = cam.CFrame.LookVector
                if S.vehFly then
                    vehVelocity.Velocity = look * math.max(S.vehSpeedValue, 60)
                else
                    vehVelocity.Velocity = Vector3.new(look.X, 0, look.Z).Unit * S.vehSpeedValue
                end
            else
                clearVehicleBoost()
            end
        else
            clearVehicleBoost()
        end
    end
end)

local antiAimSaved
task.spawn(function()
    while ScriptAlive and task.wait(0.1) do
        local c = getChar()
        local h = c and c:FindFirstChild("Humanoid")
        local hrp = c and c:FindFirstChild("HumanoidRootPart")
        if S.antiAim and h and hrp then
            if antiAimSaved == nil then antiAimSaved = h.AutoRotate end
            h.AutoRotate = false
            pcall(function()
                local yaw = math.random(0, 359)
                hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, math.rad(yaw), 0)
            end)
        elseif antiAimSaved ~= nil and h then
            h.AutoRotate = antiAimSaved
            antiAimSaved = nil
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(2) do
        if S.autoEquip then
            local c = getChar()
            local h = c and c:FindFirstChild("Humanoid")
            local eq = c and c:FindFirstChildWhichIsA("Tool")
            if h and not eq then
                local bp = LP:FindFirstChild("Backpack")
                local best
                if bp then
                    for _, t in ipairs(bp:GetChildren()) do
                        if t:IsA("Tool") then
                            local n = string.lower(t.Name)
                            if string.find(n, "gun") or string.find(n, "rifle") or string.find(n, "rpg")
                                or string.find(n, "launcher") or string.find(n, "smg") then
                                best = t
                                break
                            end
                        end
                    end
                end
                if best then pcall(function() h:EquipTool(best) end) end
            end
        end
    end
end)

local vehicleHighlights = {}
local crateHighlights = {}
local lastWorldESP = 0

local function updateWorldESP()
    local gs = workspace:FindFirstChild("Game Systems")
    local names = {
        "Gunship Workspace", "Plane Workspace", "Tank Workspace", "Boat Workspace",
        "Drone Workspace", "Helicopter Workspace", "RC Workspace", "Vehicle Workspace",
        "Hovercraft Workspace", "Submarine Workspace",
    }

    local function paintVehicle(model)
        local h = vehicleHighlights[model]
        if S.espVehicles then
            if not h or not h.Parent then
                h = Instance.new("Highlight")
                h.Name = "WT_Merge_VehicleESP"
                h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                h.Parent = model
                vehicleHighlights[model] = h
            end
            h.Enabled = true
            h.FillColor = Color3.fromRGB(60, 160, 255)
            h.OutlineColor = Color3.fromRGB(160, 220, 255)
            h.FillTransparency = 0.55
            h.OutlineTransparency = 0
        elseif h then
            h.Enabled = false
        end
    end

    for _, rec in ipairs(getVehicleRecords()) do
        if rec.model.Parent and not (rec.player and sameTeam(rec.player)) then
            paintVehicle(rec.model)
        end
    end

    if gs then
        for _, name in ipairs(names) do
            local folder = gs:FindFirstChild(name)
            if folder then
                for _, model in ipairs(folder:GetChildren()) do
                    if model:IsA("Model") then
                        paintVehicle(model)
                    end
                end
            end
        end
    end

    local crateFolder = gs and gs:FindFirstChild("Crate Workspace")
    if crateFolder then
        for _, obj in ipairs(crateFolder:GetChildren()) do
            local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart")
            if part then
                local h = crateHighlights[obj]
                if S.espCrates then
                    if not h or not h.Parent then
                        h = Instance.new("Highlight")
                        h.Name = "WT_Merge_CrateESP"
                        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        h.Parent = obj:IsA("Model") and obj or part
                        crateHighlights[obj] = h
                    end
                    h.Enabled = true
                    h.FillColor = Color3.fromRGB(255, 180, 40)
                    h.OutlineColor = Color3.fromRGB(255, 230, 150)
                    h.FillTransparency = 0.4
                elseif h then
                    h.Enabled = false
                end
            end
        end
    end
end

onHeartbeat(function()
    local now = os.clock()
    if now - lastWorldESP < 1 then return end
    lastWorldESP = now
    pcall(updateWorldESP)
end)

-- 载具 ESP：方框 / 名称 / 血量 / 距离 / 屏幕外箭头
local vehicleDraw = {}
local function hideVehicleDraw(t)
    if not t then return end
    for _, obj in pairs(t) do pcall(function() obj.Visible = false end) end
end

local function ensureVehicleDraw(model)
    local t = vehicleDraw[model]
    if t then return t end
    if not DrawingAPI then return nil end
    t = {
        box = newDrawing("Square"),
        name = newDrawing("Text"),
        info = newDrawing("Text"),
        arrow = newDrawing("Triangle"),
    }
    if not t.box then return nil end
    t.box.Thickness = 1
    t.box.Filled = false
    t.box.Transparency = 1
    t.name.Size = 14
    t.name.Center = true
    t.name.Outline = true
    t.name.Font = 2
    t.info.Size = 12
    t.info.Center = true
    t.info.Outline = true
    t.arrow.Filled = true
    t.arrow.Thickness = 1
    vehicleDraw[model] = t
    return t
end

local lastVehicleESP = 0
onRender(function()
    local now = os.clock()
    if now - lastVehicleESP < 0.1 then return end
    lastVehicleESP = now
    local cam = workspace.CurrentCamera
    if not cam or not DrawingAPI then return end
    local vp = cam.ViewportSize
    local center = vp / 2
    local seen = {}
    if S.espVehicles then
        for _, rec in ipairs(getVehicleRecords()) do
            local model, root = rec.model, rec.root
            if model.Parent and root and root.Parent and (not rec.health or rec.health.Value > 0) then
                if not (rec.player and S.espTeamCheck and sameTeam(rec.player)) then
                    local dist = (root.Position - cam.CFrame.Position).Magnitude
                    if dist <= 3000 then
                        local point, onScreen = cam:WorldToViewportPoint(root.Position)
                        local t = ensureVehicleDraw(model)
                        if t then
                            seen[model] = true
                            local color = rec.player and Color3.fromRGB(80, 170, 255)
                                or Color3.fromRGB(255, 170, 70)
                            local x, y, w, h = point.X - 30, point.Y - 20, 60, 40
                            local okBox, bounds, size = pcall(model.GetBoundingBox, model)
                            if okBox and bounds and size then
                                local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
                                local half, valid = size / 2, true
                                for _, sx in ipairs({-1, 1}) do
                                    for _, sy in ipairs({-1, 1}) do
                                        for _, sz in ipairs({-1, 1}) do
                                            local wp = bounds:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
                                            local sp, vis = cam:WorldToViewportPoint(wp)
                                            if not vis then valid = false end
                                            minX, minY = math.min(minX, sp.X), math.min(minY, sp.Y)
                                            maxX, maxY = math.max(maxX, sp.X), math.max(maxY, sp.Y)
                                        end
                                    end
                                end
                                if valid and maxX - minX < vp.X * 3 and maxY - minY < vp.Y * 3 then
                                    x, y = minX, minY
                                    w, h = math.max(8, maxX - minX), math.max(8, maxY - minY)
                                end
                            end
                            if onScreen then
                                t.box.Visible, t.name.Visible, t.info.Visible = true, true, true
                                t.arrow.Visible = false
                                t.box.Position = Vector2.new(x, y)
                                t.box.Size = Vector2.new(w, h)
                                t.box.Color = color
                                t.name.Text = model.Name
                                t.name.Position = Vector2.new(x + w / 2, math.max(2, y - 17))
                                t.name.Color = color
                                if rec.health then
                                    t.info.Text = string.format("%d HP  |  %d studs", math.floor(rec.health.Value), math.floor(dist))
                                else
                                    t.info.Text = string.format("%d studs", math.floor(dist))
                                end
                                t.info.Position = Vector2.new(x + w / 2, y + h + 3)
                                t.info.Color = Color3.fromRGB(225, 232, 241)
                            else
                                t.box.Visible, t.name.Visible, t.info.Visible = false, false, false
                                if S.offScreenArrow then
                                    local rel = cam.CFrame:PointToObjectSpace(root.Position)
                                    local dir = Vector2.new(rel.X, -rel.Y)
                                    if dir.Magnitude < 0.001 then dir = Vector2.new(0, 1) end
                                    dir = dir.Unit
                                    local edge = center + dir * math.min(
                                        (vp.X / 2 - 40) / math.max(math.abs(dir.X), 0.001),
                                        (vp.Y / 2 - 40) / math.max(math.abs(dir.Y), 0.001))
                                    local side = Vector2.new(-dir.Y, dir.X)
                                    t.arrow.PointA = edge + dir * 10
                                    t.arrow.PointB = edge - dir * 7 + side * 6
                                    t.arrow.PointC = edge - dir * 7 - side * 6
                                    t.arrow.Color = color
                                    t.arrow.Visible = true
                                else
                                    t.arrow.Visible = false
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    for model, t in pairs(vehicleDraw) do
        if not seen[model] then
            hideVehicleDraw(t)
            if not model.Parent then
                for _, obj in pairs(t) do pcall(function() obj:Remove() end) end
                vehicleDraw[model] = nil
            end
        end
    end
end)

local fovCircle = newDrawing("Circle")
if fovCircle then
    fovCircle.Thickness = 1
    fovCircle.NumSides = 60
    fovCircle.Filled = false
    fovCircle.Transparency = 1
    fovCircle.Visible = false
    fovCircle.Color = Color3.fromRGB(255, 255, 255)
end

local rpgLockDot = newDrawing("Circle")
if rpgLockDot then
    rpgLockDot.Thickness = 2
    rpgLockDot.NumSides = 20
    rpgLockDot.Filled = false
    rpgLockDot.Radius = 6
    rpgLockDot.Transparency = 1
    rpgLockDot.Visible = false
    rpgLockDot.Color = Color3.fromRGB(255, 190, 80)
end

local chH = newDrawing("Line")
local chV = newDrawing("Line")
local chDot = newDrawing("Circle")
if chH then
    chH.Thickness = 1
    chH.Transparency = 1
    chH.Visible = false
end
if chV then
    chV.Thickness = 1
    chV.Transparency = 1
    chV.Visible = false
end
if chDot then
    chDot.Thickness = 1
    chDot.Filled = true
    chDot.NumSides = 20
    chDot.Transparency = 1
    chDot.Visible = false
end

local wmText = newDrawing("Text")
local fpsValue = 60
if wmText then
    wmText.Size = uiSize(14)
    wmText.Font = 2
    wmText.Outline = true
    wmText.Color = Color3.fromRGB(200, 255, 200)
    wmText.Position = Vector2.new(10, 10)
    wmText.Visible = false
end

local function newHudText(y, color)
    local t = newDrawing("Text")
    if t then
        t.Size = uiSize(13)
        t.Font = 2
        t.Outline = true
        t.Color = color
        t.Position = Vector2.new(10, y)
        t.Visible = false
    end
    return t
end
local hudFps = newHudText(35, Color3.fromRGB(120, 255, 120))
local hudPing = newHudText(55, Color3.fromRGB(120, 200, 255))
local hudSpeed = newHudText(75, Color3.fromRGB(255, 220, 120))
local hudCoords = newHudText(95, Color3.fromRGB(255, 160, 120))
local hudPlayers = newHudText(115, Color3.fromRGB(220, 180, 255))
local hudSpeedValue = 0
local lastHudPos, lastHudTime = nil, os.clock()
local pingText, pingTimer = "--", 0

local skeletonCache = {}
local skeletonSegments = {
    {"Head", "UpperTorso"},
    {"UpperTorso", "LowerTorso"},
    {"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"}, {"LeftLowerArm", "LeftHand"},
    {"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"}, {"RightLowerArm", "RightHand"},
    {"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"}, {"LeftLowerLeg", "LeftFoot"},
    {"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"}, {"RightLowerLeg", "RightFoot"},
}

local function hideSkeleton(t)
    if not t then return end
    for _, line in ipairs(t) do pcall(function() line.Visible = false end) end
end

local function ensureSkeleton(p)
    local t = skeletonCache[p]
    if t then return t end
    if not DrawingAPI then return nil end
    t = {}
    for i = 1, #skeletonSegments do
        local line = newDrawing("Line")
        if not line then return nil end
        line.Thickness = 1
        line.Transparency = 1
        line.Color = Color3.fromRGB(80, 255, 255)
        line.Visible = false
        t[i] = line
    end
    skeletonCache[p] = t
    return t
end

local function cleanupPlayerCaches(p)
    local t = drawESP[p]
    if t then
        for _, obj in pairs(t) do pcall(function() obj:Remove() end) end
        drawESP[p] = nil
    end
    local sk = skeletonCache[p]
    if sk then
        for _, line in ipairs(sk) do pcall(function() line:Remove() end) end
        skeletonCache[p] = nil
    end
    local hl = espMap[p]
    if hl then
        pcall(function() hl:Destroy() end)
        espMap[p] = nil
    end
    hitboxSaved[p] = nil
    headBoxSaved[p] = nil
end

local function updateSkeletonESP()
    if not DrawingAPI then return end
    if not S.skeletonEsp then
        for _, t in pairs(skeletonCache) do hideSkeleton(t) end
        return
    end
    local cam = workspace.CurrentCamera
    local myHrp = getHRP()
    if not cam or not myHrp then return end
    for p, t in pairs(skeletonCache) do
        local char = p.Character
        local hum = char and char:FindFirstChild("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not char or not hum or hum.Health <= 0 or p == LP or not hrp
            or (S.espTeamCheck and sameTeam(p))
            or (hrp.Position - myHrp.Position).Magnitude > S.espMaxDist then
            hideSkeleton(t)
        else
            for i, seg in ipairs(skeletonSegments) do
                local a = char:FindFirstChild(seg[1])
                local b = char:FindFirstChild(seg[2])
                local line = t[i]
                if line and a and b then
                    local ax, ay, az = cam:WorldToViewportPoint(a.Position)
                    local bx, by, bz = cam:WorldToViewportPoint(b.Position)
                    if az > 0 and bz > 0 then
                        line.From = Vector2.new(ax, ay)
                        line.To = Vector2.new(bx, by)
                        line.Visible = true
                    else
                        line.Visible = false
                    end
                elseif line then
                    line.Visible = false
                end
            end
        end
    end
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then ensureSkeleton(p) end
    end
end

local lastSkeletonUpdate = 0
onRender(function()
    local now = os.clock()
    if now - lastSkeletonUpdate < 0.1 then return end
    lastSkeletonUpdate = now
    updateSkeletonESP()
end)

local lastHitHealth = {}
task.spawn(function()
    while ScriptAlive and task.wait(0.25) do
        if S.hitLogs then
            for _, p in ipairs(Players:GetPlayers()) do
                local char = p.Character
                local hum = char and char:FindFirstChild("Humanoid")
                if hum and hum.Health > 0 then
                    local prev = lastHitHealth[p]
                    if prev and hum.Health < prev then
                        notify("伤害日志", string.format("%s 受到 %d 伤害（剩余 %d）", p.Name, math.floor(prev - hum.Health), math.floor(hum.Health)))
                    end
                    lastHitHealth[p] = hum.Health
                else
                    lastHitHealth[p] = nil
                end
            end
        else
            for k in pairs(lastHitHealth) do lastHitHealth[k] = nil end
        end
    end
end)

onRender(function(dt)
    if dt and dt > 0 then fpsValue = fpsValue * 0.92 + (1 / dt) * 0.08 end
    local now = os.clock()
    local hrp = getHRP()
    if hrp then
        if lastHudPos then
            local inst = (hrp.Position - lastHudPos).Magnitude / math.max(0.001, now - lastHudTime)
            hudSpeedValue = hudSpeedValue * 0.8 + inst * 0.2
        end
        lastHudPos = hrp.Position
    else
        lastHudPos = nil
    end
    lastHudTime = now
    pingTimer = pingTimer + (dt or 0)
    if pingTimer >= 1 then
        pingTimer = 0
        pcall(function()
            local s = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValueString()
            if s then pingText = s end
        end)
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local center = Vector2.new(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
    local mouse = UIS:GetMouseLocation()

    if fovCircle then
        fovCircle.Visible = S.fovCircle
        if S.fovCircle then
            fovCircle.Position = mouse
            local holdingRPG = findRPG() ~= nil
            if holdingRPG and S.rpgAuto then
                fovCircle.Radius = S.rpgFov or 300
            else
                fovCircle.Radius = S.aimbot and S.aimFov or S.silentFov
            end
        end
    end

    if rpgLockDot then
        local show = S.rpgAuto and findRPG() and rpgTargetPart and rpgTargetPart.Parent
        if show then
            local sp, onScreen = cam:WorldToViewportPoint(rpgTargetPart.Position)
            rpgLockDot.Visible = onScreen
            if onScreen then rpgLockDot.Position = Vector2.new(sp.X, sp.Y) end
        else
            rpgLockDot.Visible = false
        end
    end

    if chH and chV and chDot then
        chH.Visible = S.crosshair
        chV.Visible = S.crosshair
        chDot.Visible = S.crosshair
        if S.crosshair then
            chH.From = Vector2.new(center.X - 7, center.Y)
            chH.To = Vector2.new(center.X + 7, center.Y)
            chH.Color = Color3.fromRGB(255, 255, 255)
            chV.From = Vector2.new(center.X, center.Y - 7)
            chV.To = Vector2.new(center.X, center.Y + 7)
            chV.Color = Color3.fromRGB(255, 255, 255)
            chDot.Position = center
            chDot.Radius = 2
            chDot.Color = Color3.fromRGB(255, 80, 80)
        end
    end

    if wmText then
        wmText.Visible = S.watermark
        if S.watermark then
            wmText.Text = string.format("WT Merge v2.8 | FPS %d | Players %d", math.floor(fpsValue), #Players:GetPlayers())
        end
    end

    if hudFps then
        hudFps.Visible = S.hudFps
        if S.hudFps then hudFps.Text = string.format("FPS: %d", math.floor(fpsValue)) end
    end
    if hudPing then
        hudPing.Visible = S.hudPing
        if S.hudPing then hudPing.Text = "Ping: " .. pingText end
    end
    if hudSpeed then
        hudSpeed.Visible = S.hudSpeed
        if S.hudSpeed then hudSpeed.Text = string.format("Speed: %d studs/s", math.floor(hudSpeedValue)) end
    end
    if hudCoords then
        hudCoords.Visible = S.hudCoords
        if S.hudCoords and hrp then
            hudCoords.Text = string.format("XYZ: %d, %d, %d", math.floor(hrp.Position.X), math.floor(hrp.Position.Y), math.floor(hrp.Position.Z))
        end
    end
    if hudPlayers then
        hudPlayers.Visible = S.hudPlayers
        if S.hudPlayers then hudPlayers.Text = "Players: " .. #Players:GetPlayers() end
    end
end)

local lightingSaved = nil

local function setFullbright(on)
    if on and not lightingSaved then
        lightingSaved = {
            Brightness = Lighting.Brightness,
            Ambient = Lighting.Ambient,
            OutdoorAmbient = Lighting.OutdoorAmbient,
            FogEnd = Lighting.FogEnd,
            FogStart = Lighting.FogStart,
            GlobalShadows = Lighting.GlobalShadows,
            ClockTime = Lighting.ClockTime,
        }
        Lighting.Brightness = 3
        Lighting.Ambient = Color3.fromRGB(255, 255, 255)
        Lighting.OutdoorAmbient = Color3.fromRGB(255, 255, 255)
        Lighting.FogEnd = 1e6
        Lighting.FogStart = 0
        Lighting.GlobalShadows = false
        Lighting.ClockTime = 14
    elseif not on and lightingSaved then
        pcall(function()
            Lighting.Brightness = lightingSaved.Brightness
            Lighting.Ambient = lightingSaved.Ambient
            Lighting.OutdoorAmbient = lightingSaved.OutdoorAmbient
            Lighting.FogEnd = lightingSaved.FogEnd
            Lighting.FogStart = lightingSaved.FogStart
            Lighting.GlobalShadows = lightingSaved.GlobalShadows
            Lighting.ClockTime = lightingSaved.ClockTime
        end)
        lightingSaved = nil
    end
end

local camFovBase, camFovApplied
local function restoreCamFov()
    local cam = workspace.CurrentCamera
    if cam and camFovApplied and camFovBase then
        pcall(function() cam.FieldOfView = camFovBase end)
    end
    camFovBase = nil
    camFovApplied = false
end

onHeartbeat(function()
    local cam = workspace.CurrentCamera
    if not cam then return end
    if S.camFovOn then
        if not camFovApplied then
            camFovBase = cam.FieldOfView
            camFovApplied = true
        end
        cam.FieldOfView = math.clamp(S.camFov, 20, 120)
    elseif camFovApplied then
        restoreCamFov()
    end
end)

connect(UIS.JumpRequest, function()
    if not S.infJump then return end
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if h and h:GetState() == Enum.HumanoidStateType.Freefall then
        h:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end)

onHeartbeat(function()
    if not S.antiFling then return end
    local hrp = getHRP()
    if not hrp then return end
    if hrp.AssemblyLinearVelocity.Magnitude > 250 then
        hrp.AssemblyLinearVelocity = Vector3.zero
    end
    if hrp.AssemblyAngularVelocity.Magnitude > 20 then
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
end)

local freezeBV = nil
local freezeSaved = nil

onHeartbeat(function()
    local c = getChar()
    local hrp = c and c:FindFirstChild("HumanoidRootPart")
    if S.freeze and hrp then
        if not freezeBV or not freezeBV.Parent then
            if freezeBV then pcall(function() freezeBV:Destroy() end) end
            freezeBV = Instance.new("BodyVelocity")
            freezeBV.MaxForce = Vector3.new(1e6, 1e6, 1e6)
            freezeBV.P = 1e6
            freezeBV.Velocity = Vector3.zero
            freezeBV.Parent = hrp
        end
        local h = c:FindFirstChild("Humanoid")
        if h then
            if not freezeSaved then
                freezeSaved = {WalkSpeed = h.WalkSpeed, JumpPower = h.JumpPower, JumpHeight = h.JumpHeight}
            end
            h.WalkSpeed = 0
            h.JumpPower = 0
            h.JumpHeight = 0
        end
    elseif not S.freeze and freezeBV then
        pcall(function() freezeBV:Destroy() end)
        freezeBV = nil
        local h = c and c:FindFirstChild("Humanoid")
        if h and freezeSaved then
            h.WalkSpeed = freezeSaved.WalkSpeed
            h.JumpPower = freezeSaved.JumpPower
            h.JumpHeight = freezeSaved.JumpHeight
        end
        freezeSaved = nil
    end
end)

local antiAfkConn = nil

local function setAntiAfk(on)
    if on and not antiAfkConn then
        antiAfkConn = connect(LP.Idled, function()
            pcall(function()
                local vu = game:GetService("VirtualUser")
                vu:CaptureController()
                vu:ClickButton2(Vector2.new())
            end)
        end)
    elseif not on and antiAfkConn then
        antiAfkConn:Disconnect()
        antiAfkConn = nil
    end
end

-- [通用工具] 防虚空 + Ctrl + 左键点击传送
task.spawn(function()
    while ScriptAlive and task.wait(0.5) do
        if S.antiVoid then
            local hrp = getHRP()
            if hrp and hrp.Position.Y < -120 then
                local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation")
                if spawn then
                    hrp.CFrame = spawn.CFrame + Vector3.new(0, 6, 0)
                else
                    hrp.CFrame = CFrame.new(0, 80, 0)
                end
                notify("Anti-Void", "检测到坠落虚空，已拉回。")
            end
        end
    end
end)

connect(UIS.InputBegan, function(input, processed)
    if processed or not S.clickTp then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    if not UIS:IsKeyDown(Enum.KeyCode.LeftControl) then return end
    local cam = workspace.CurrentCamera
    local hrp = getHRP()
    if not cam or not hrp then return end
    local m = UIS:GetMouseLocation()
    local ray = cam:ViewportPointToRay(m.X, m.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {LP.Character}
    local hit = workspace:Raycast(ray.Origin, ray.Direction * 5000, params)
    if hit then
        hrp.CFrame = CFrame.new(hit.Position + Vector3.new(0, 3, 0))
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.autoRebirth and getCash() >= 500000 then
            local evt = RS:FindFirstChild("RebirthEVT")
            if evt and evt:IsA("RemoteEvent") then
                pcall(function() evt:FireServer() end)
            end
        end
    end
end)

local healWarned = false

local function findHealTool()
    local c = getChar()
    if not c then return nil end
    local bags = {c}
    local bp = LP:FindFirstChild("Backpack")
    if bp then table.insert(bags, bp) end
    for _, bag in ipairs(bags) do
        for _, tool in ipairs(bag:GetChildren()) do
            if tool:IsA("Tool") then
                local n = string.lower(tool.Name)
                if string.find(n, "medkit") or string.find(n, "health")
                    or string.find(n, "heal") or string.find(n, "bandage") or string.find(n, "firstaid") then
                    return tool
                end
            end
        end
    end
    return nil
end

task.spawn(function()
    while ScriptAlive and task.wait(0.6) do
        if S.autoHeal then
            local c = getChar()
            local h = c and c:FindFirstChild("Humanoid")
            if h and h.Health > 0 and h.Health / h.MaxHealth * 100 < S.healThreshold then
                local tool = findHealTool()
                if tool then
                    if tool.Parent ~= c then
                        pcall(function() h:EquipTool(tool) end)
                        task.wait(0.2)
                    end
                    pcall(function() tool:Activate() end)
                elseif not healWarned then
                    healWarned = true
                    notify("Auto Heal", "背包里没有 Medkit/Health/Heal 类道具。")
                end
            end
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(3) do
        if S.autoRepair then
            local base = findMyTycoon() or workspace:FindFirstChild("Base") or workspace:FindFirstChild("PlayerBase")
            if base then
                for _, part in ipairs(base:GetDescendants()) do
                    if part:IsA("BasePart") and (part.Name:match("Wall") or part.Name:match("Defense")) then
                        local hpObj = part:FindFirstChild("Health") or part:FindFirstChild("HP")
                        local health = hpObj and hpObj:IsA("ValueBase") and hpObj.Value or part.Health
                        local maxObj = part:FindFirstChild("MaxHealth") or part:FindFirstChild("MaxHP")
                        local maxHealth = maxObj and maxObj:IsA("ValueBase") and maxObj.Value or part.MaxHealth
                        if health and maxHealth and health < maxHealth * 0.5 then
                            local hrp = getHRP()
                            if hrp then
                                hrp.CFrame = part.CFrame + Vector3.new(0, 3, 0)
                                task.wait(0.3)
                                pcall(function()
                                    VirtualInput:SendKeyEvent(true, Enum.KeyCode.R, false, game)
                                    task.wait(0.05)
                                    VirtualInput:SendKeyEvent(false, Enum.KeyCode.R, false, game)
                                end)
                                task.wait(0.5)
                            end
                            break
                        end
                    end
                end
            end
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(2) do
        if S.autoGradient then
            local t = findMyTycoon()
            if t then
                local cash = getCash()
                for _, d in ipairs(t:GetDescendants()) do
                    if d:IsA("BasePart") and string.find(string.lower(d.Name), "gradient") then
                        local costObj = d:FindFirstChild("Cost")
                        local cost = readCost(costObj)
                        if cash >= cost then touch(d) end
                    end
                end
            end
        end
    end
end)

local function pressKey(key)
    if type(key) == "string" then key = Enum.KeyCode[key] end
    pcall(function()
        VirtualInput:SendKeyEvent(true, key, false, game)
        task.wait(0.05)
        VirtualInput:SendKeyEvent(false, key, false, game)
    end)
end

local crateBusy = false

local function crateStep()
    if crateBusy then return end
    crateBusy = true
    local ok, err = pcall(function()
        local gs = workspace:FindFirstChild("Game Systems")
        local cw = gs and gs:FindFirstChild("Crate Workspace")
        if not cw then return end

        local crate = nil
        for _, c in ipairs(cw:GetChildren()) do
            if c:IsA("BasePart") and string.find(string.lower(c.Name), "crate") then
                local owner = c:GetAttribute("Owner")
                if not owner or tostring(owner) ~= LP.Name then crate = c break end
            end
        end
        if not crate then return end

        local hrp = getHRP()
        if not hrp then return end
        local old = hrp.CFrame
        hrp.CFrame = crate.CFrame * CFrame.new(3, 1, 0)
        task.wait(0.5)
        pressKey(Enum.KeyCode.E)

        local start = tick()
        while crate.Parent and tick() - start < 6 do
            local owner = crate:GetAttribute("Owner")
            if owner and tostring(owner) == LP.Name then break end
            task.wait(0.2)
        end

        local t = findMyTycoon()
        local ess = t and t:FindFirstChild("Essentials")
        local plane = nil
        if ess then
            for _, d in ipairs(ess:GetDescendants()) do
                if d.Name == "Plane" and d.Parent and d.Parent.Name == "Collector" then plane = d break end
            end
        end

        if plane then
            hrp.CFrame = plane.CFrame + Vector3.new(0, 3, 0)
            task.wait(0.8)
            pressKey(Enum.KeyCode.E)
            task.wait(2)
        else
            hrp.CFrame = old
        end
    end)
    crateBusy = false
    if not ok then warn("[WT Merge] crateStep: " .. tostring(err)) end
end

task.spawn(function()
    while ScriptAlive and task.wait(1) do
        if S.autoCrate then task.spawn(crateStep) end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(3) do
        if S.autoDaily then
            local t = findMyTycoon()
            if t then
                for _, d in ipairs(t:GetDescendants()) do
                    if d:IsA("BasePart") and string.find(string.lower(d.Name), "daily") and d.Transparency < 1 then
                        touch(d)
                    end
                end
            end
        end
    end
end)

local lastTrigger = 0

onRender(function()
    if not S.triggerBot then return end
    if os.clock() - lastTrigger < S.triggerRate then return end
    local pos = getAimPosition(S.aimPart, S.triggerFov, S.aimTeamCheck, false, S.aimMaxDist, S.aimPrediction)
    if pos then
        local c = getChar()
        local tool = c and c:FindFirstChildWhichIsA("Tool")
        if tool then
            lastTrigger = os.clock()
            pcall(function() tool:Activate() end)
        end
    end
end)

task.spawn(function()
    while ScriptAlive and task.wait(0.1) do
        if S.rapidFire then
            local c = getChar()
            local tool = c and c:FindFirstChildWhichIsA("Tool")
            if tool then
                pcall(function() tool:Activate() end)
                task.wait(1 / math.max(1, S.rapidRate))
            end
        end
    end
end)

local selectedTarget = ""

local function findPlayerByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local p = Players:FindFirstChild(name)
    if p then return p end
    for _, pl in ipairs(Players:GetPlayers()) do
        if string.lower(pl.Name) == string.lower(name) then return pl end
    end
    return nil
end

local function teleportBehind(name)
    local p = findPlayerByName(name)
    if not p or not p.Character then notify("传送", "找不到玩家或对方未加载。") return end
    local my = getHRP()
    local his = p.Character:FindFirstChild("HumanoidRootPart")
    if my and his then my.CFrame = his.CFrame * CFrame.new(0, 0, 3) end
end

local function addWhitelist(name)
    if type(name) ~= "string" or name == "" then return end
    for _, n in ipairs(S.aimWhitelist) do if n == name then return end end
    table.insert(S.aimWhitelist, name)
    notify("白名单", "已加入：" .. name)
end

local function removeWhitelist(name)
    if type(name) ~= "string" or name == "" then return end
    for i, n in ipairs(S.aimWhitelist) do
        if n == name then table.remove(S.aimWhitelist, i); notify("白名单", "已移除：" .. name); return end
    end
    notify("白名单", "名单里没有：" .. name)
end

local function teleportBase()
    local t = findMyTycoon()
    if not t then notify("回基地", "还没有找到你的产业。") return end
    local ess = t:FindFirstChild("Essentials")
    local hrp = getHRP()
    if ess and hrp then hrp.CFrame = ess.CFrame + Vector3.new(0, 5, 0) end
end

local function teleportCapture()
    local pts = workspace:FindFirstChild("CapturablePoints") or workspace:FindFirstChild("CapturePoints")
    local hrp = getHRP()
    if not hrp then return end
    if pts then
        for _, p in ipairs(pts:GetChildren()) do
            local root = p:FindFirstChild("Root") or p:FindFirstChildWhichIsA("BasePart")
            if root then hrp.CFrame = root.CFrame + Vector3.new(0, 5, 0); return end
        end
    end
    local cp = workspace:FindFirstChild("CapturePoint")
    if cp and cp:IsA("BasePart") then hrp.CFrame = cp.CFrame + Vector3.new(0, 5, 0) end
end

local function teleportCrate()
    local gs = workspace:FindFirstChild("Game Systems")
    local cw = gs and gs:FindFirstChild("Crate Workspace")
    local hrp = getHRP()
    if not cw or not hrp then notify("传送", "找不到 Crate Workspace。") return end
    local first = cw:GetChildren()[1]
    if first then
        local pivot
        pcall(function() pivot = first:GetPivot() end)
        if not pivot and first:IsA("BasePart") then pivot = first.CFrame end
        if pivot then hrp.CFrame = pivot + Vector3.new(0, 5, 0) end
    end
end

local function saveWaypoint()
    local hrp = getHRP()
    if hrp then S.waypoint = hrp.CFrame; notify("路径点", "已保存当前位置。") end
end

local function loadWaypoint()
    local hrp = getHRP()
    if hrp and S.waypoint then hrp.CFrame = S.waypoint; notify("路径点", "已传送。") end
end

local function supplyAndReturn()
    local t = findMyTycoon()
    if not t then notify("补给", "还没有找到你的产业。") return end
    local ess = t:FindFirstChild("Essentials")
    local hrp = getHRP()
    if not ess or not hrp then return end
    local old = hrp.CFrame
    hrp.CFrame = ess.CFrame + Vector3.new(0, 3, 0)
    task.wait(0.8)
    local armor = findArmor(ess, S.armorTier)
    if armor then touch(armor) end
    task.wait(0.8)
    hrp.CFrame = old
end

local function rejoinServer()
    pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP)
    end)
end

local function serverHop()
    local ok, body = pcall(function()
        return game:HttpGet("https://games.roblox.com/v1/games/" .. tostring(game.PlaceId) .. "/servers/Public?limit=100")
    end)
    if not ok or not body then notify("服务器跳转", "获取服务器列表失败。") return end
    local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
    local list = ok2 and data and data.data
    if list then
        for _, s in ipairs(list) do
            if s.id ~= game.JobId and s.playing < s.maxPlayers then
                pcall(function()
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, s.id, LP)
                end)
                notify("服务器跳转", "正在进入 " .. tostring(s.playing) .. " 人的服务器。")
                return
            end
        end
    end
    notify("服务器跳转", "没有找到可用服务器。")
end

local function cleanupSkeleton()
    for _, t in pairs(skeletonCache) do
        for _, line in ipairs(t) do pcall(function() line:Remove() end) end
    end
    skeletonCache = {}
end

local function cleanupDrawings()
    for _, t in pairs(drawESP) do
        for _, obj in pairs(t) do
            pcall(function() obj:Remove() end)
        end
    end
    drawESP = {}
    cleanupSkeleton()
    for _, h in pairs(vehicleHighlights) do pcall(function() h:Destroy() end) end
    vehicleHighlights = {}
    for _, h in pairs(crateHighlights) do pcall(function() h:Destroy() end) end
    crateHighlights = {}
    for _, h in pairs(npcHighlights) do pcall(function() h:Destroy() end) end
    npcHighlights = {}
    for _, h in pairs(weaponHighlights) do pcall(function() h:Destroy() end) end
    weaponHighlights = {}
    if arrowObj then pcall(function() arrowObj:Remove() end) end
    for _, t in pairs(vehicleDraw) do
        for _, obj in pairs(t) do pcall(function() obj:Remove() end) end
    end
    vehicleDraw = {}
    local leftovers = {fovCircle, chH, chV, chDot, rpgLockDot, wmText, hudFps, hudPing, hudSpeed, hudCoords, hudPlayers}
    for i = 1, #leftovers do
        local obj = leftovers[i]
        if obj then pcall(function() obj:Remove() end) end
    end
end

local function runDiagnostics()
    local lines = {}
    table.insert(lines, "Rayfield: OK")
    table.insert(lines, "Drawing: " .. (DrawingAPI and "OK" or "不可用"))
    local bfs = RS:FindFirstChild("BulletFireSystem")
    local fast = bfs and bfs:FindFirstChild("FastCastRedux")
    local active = fast and fast:FindFirstChild("ActiveCast")
    table.insert(lines, "旧版 ActiveCast: " .. (active and "找到" or "缺失"))
    table.insert(lines, "ACS CreateBullet: " .. (resolveACS() and "已定位" or "缺失"))
    table.insert(lines, "RPG 爆炸检测器: " .. (getDetector(true) and "OK" or "缺失"))
    table.insert(lines, "子弹命中检测器: " .. (getDetector(false) and "OK" or "缺失"))
    table.insert(lines, "Silent 模式: " .. tostring(silent.mode or "未注入"))
    table.insert(lines, "Silent 命中: " .. tostring(silent.assisted or 0) .. "/" .. tostring(silent.shots or 0))
    table.insert(lines, "Mig-23 Hook: " .. (rocketHook and "OK" or "未注入"))
    local npcCount = 0
    for _ in pairs(npcCache) do npcCount = npcCount + 1 end
    table.insert(lines, "NPC: " .. tostring(npcCount))
    table.insert(lines, "载具(HeatseekSeat): " .. tostring(#getVehicleRecords()))
    table.insert(lines, "Tycoon: " .. (findMyTycoon() and "找到" or "未找到"))
    table.insert(lines, "RebirthEVT: " .. (RS:FindFirstChild("RebirthEVT") and "找到" or "缺失"))
    local gs = workspace:FindFirstChild("Game Systems")
    table.insert(lines, "Crate Workspace: " .. (gs and gs:FindFirstChild("Crate Workspace") and "找到" or "缺失"))
    table.insert(lines, "点数: " .. tostring(#Players:GetPlayers()))
    notify("运行环境自检", table.concat(lines, " | "))
end

local hotkeys = {
    {key = Enum.KeyCode.RightShift, flag = "aimbot", label = "Aimbot"},
    {key = Enum.KeyCode.X, flag = "esp", label = "ESP"},
    {key = Enum.KeyCode.F, flag = "fly", label = "Fly"},
    {key = Enum.KeyCode.G, flag = "antiVoid", label = "Anti-Void"},
    {key = Enum.KeyCode.V, flag = "silent", label = "Silent Aim"},
}

connect(UIS.InputBegan, function(input, processed)
    if processed then return end
    for _, hk in ipairs(hotkeys) do
        if input.KeyCode == hk.key then
            S[hk.flag] = not S[hk.flag]
            notify("热键", hk.label .. (S[hk.flag] and " 已开启" or " 已关闭"))
        end
    end
end)

local freecamSaved = nil
function setFreecam(on)
    local cam = workspace.CurrentCamera
    if not cam then return end
    if on then
        if not freecamSaved then
            freecamSaved = {
                CFrame = cam.CFrame,
                CameraType = cam.CameraType,
                CameraSubject = cam.CameraSubject,
            }
        end
        pcall(function()
            cam.CameraType = Enum.CameraType.Scriptable
            cam.CameraSubject = nil
        end)
    else
        if freecamSaved then
            pcall(function()
                cam.CameraType = freecamSaved.CameraType
                cam.CameraSubject = freecamSaved.CameraSubject
                cam.CFrame = freecamSaved.CFrame
            end)
            freecamSaved = nil
        end
    end
end

onRender(function(dt)
    if not S.freecam then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if cam.CameraType ~= Enum.CameraType.Scriptable then
        pcall(function()
            cam.CameraType = Enum.CameraType.Scriptable
            cam.CameraSubject = nil
        end)
    end
    local move = Vector3.new(0, 0, 0)
    local look = cam.CFrame.LookVector
    local right = cam.CFrame.RightVector
    if UIS:IsKeyDown(Enum.KeyCode.W) then move = move + look end
    if UIS:IsKeyDown(Enum.KeyCode.S) then move = move - look end
    if UIS:IsKeyDown(Enum.KeyCode.D) then move = move + right end
    if UIS:IsKeyDown(Enum.KeyCode.A) then move = move - right end
    if UIS:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0, 1, 0) end
    if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then move = move - Vector3.new(0, 1, 0) end
    if move.Magnitude > 0 then
        local speed = UIS:IsKeyDown(Enum.KeyCode.LeftShift) and 80 or 30
        cam.CFrame = cam.CFrame + move.Unit * speed * math.min(dt or 0.016, 0.1)
    end
end)

function setSpectate(on)
    local cam = workspace.CurrentCamera
    if not cam then return false end
    if on then
        if S.freecam then
            notify("观战", "先关闭 Freecam 再观战。")
            S.spectate = false
            return false
        end
        local p = findPlayerByName(selectedTarget)
        if not p or not p.Character or not p.Character:FindFirstChild("Humanoid") then
            notify("观战", "找不到目标玩家，先在移动页输入完整用户名。")
            S.spectate = false
            return false
        end
        cam.CameraSubject = p.Character.Humanoid
        S.spectate = true
        return true
    end
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if h then cam.CameraSubject = h end
    S.spectate = false
    return true
end

task.spawn(function()
    while ScriptAlive and task.wait(0.5) do
        if S.spectate and not S.freecam then
            local cam = workspace.CurrentCamera
            local p = findPlayerByName(selectedTarget)
            if cam and p and p.Character and p.Character:FindFirstChild("Humanoid") then
                cam.CameraSubject = p.Character.Humanoid
            elseif cam then
                local c = getChar()
                local h = c and c:FindFirstChild("Humanoid")
                if h then cam.CameraSubject = h end
                S.spectate = false
                notify("观战", "目标已离开或重生，已恢复自身视角。")
            end
        end
    end
end)

function setAntiRagdoll(on)
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if not h then return end
    pcall(function()
        h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, not on)
        h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, not on)
    end)
end

connect(LP.CharacterAdded, function()
    task.wait(0.5)
    if S.antiRagdoll then setAntiRagdoll(true) end
end)

task.spawn(function()
    local warned = false
    while ScriptAlive and task.wait(0.25) do
        if S.autoFollow then
            local p = findPlayerByName(selectedTarget)
            local my = getHRP()
            local his = p and p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            if my and his then
                my.CFrame = his.CFrame * CFrame.new(0, 0, 6)
                warned = false
            elseif not warned then
                warned = true
                notify("自动跟随", "找不到目标，先在移动页输入完整用户名。")
            end
        end
    end
end)

local function clickGuiButton(btn)
    if not btn then return false end
    local ok = pcall(function()
        local pos = btn.AbsolutePosition + Vector2.new(btn.AbsoluteSize.X / 2, btn.AbsoluteSize.Y / 2)
        VirtualInput:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, true)
        task.wait(0.03)
        VirtualInput:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, true)
    end)
    if ok then return true end
    return pcall(function() btn:Activate() end)
end

local function findGuiButton(keywords, needVisible)
    local pg = LP:FindFirstChild("PlayerGui")
    if not pg then return nil end
    for _, obj in ipairs(pg:GetDescendants()) do
        if obj:IsA("GuiButton") and (not needVisible or obj.Visible) then
            local n = string.lower(obj.Name)
            local label = ""
            if obj:IsA("TextButton") then label = string.lower(tostring(obj.Text or "")) end
            local hay = n .. " " .. label
            if not (string.find(hay, "purchase") or string.find(hay, "robux") or string.find(hay, "buy")) then
                for _, kw in ipairs(keywords) do
                    if string.find(hay, kw, 1, true) then return obj end
                end
            end
        end
    end
    return nil
end

local function autoClickLoop(keywords, interval, flag, label)
    task.spawn(function()
        local warned = false
        while ScriptAlive and task.wait(interval) do
            if S[flag] then
                local btn = findGuiButton(keywords, true)
                if btn then
                    clickGuiButton(btn)
                    warned = false
                elseif not warned then
                    warned = true
                    notify(label, "当前界面没找到对应按钮，可能还没打开面板。")
                end
            end
        end
    end)
end

autoClickLoop({"quest", "claim", "reward", "session"}, 1.2, "autoQuest", "Auto Quest")
autoClickLoop({"spin", "wheel", "lucky"}, 2.0, "autoSpin", "Auto Spin")

autoClickLoop({"sell", "sellall", "sell all"}, 2.0, "autoSell", "Auto Sell")

connect(Players.PlayerAdded, function(p)
    if S.joinNotify then notify("玩家加入", p.Name .. " 加入了服务器。") end
end)
connect(Players.PlayerRemoving, function(p)
    cleanupPlayerCaches(p)
    if S.joinNotify then notify("玩家离开", p.Name .. " 离开了服务器。") end
end)

local lastTool
onHeartbeat(function()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    local equipped = c and c:FindFirstChildWhichIsA("Tool")
    if equipped then
        lastTool = equipped
        return
    end
    if S.keepGunWater and h and lastTool and lastTool.Parent
        and h:GetState() == Enum.HumanoidStateType.Swimming then
        pcall(function() h:EquipTool(lastTool) end)
    end
end)

local staminaSaved, oxygenSaved = {}, {}
local function refillNamedValue(saved, keywords, on)
    local c = getChar()
    if not c then return end
    for inst in pairs(saved) do
        if not inst.Parent then saved[inst] = nil end
    end
    for _, v in ipairs(c:GetDescendants()) do
        if v:IsA("ValueBase") and type(v.Value) == "number" then
            local n = string.lower(v.Name)
            local match = false
            for _, kw in ipairs(keywords) do
                if string.find(n, kw, 1, true) then match = true; break end
            end
            if match then
                if on then
                    if saved[v] == nil then saved[v] = v.Value end
                    pcall(function() v.Value = math.max(v.Value, 100) end)
                elseif saved[v] ~= nil then
                    pcall(function() v.Value = saved[v] end)
                    saved[v] = nil
                end
            end
        end
    end
end

task.spawn(function()
    while ScriptAlive and task.wait(0.5) do
        if S.infStamina or next(staminaSaved) then
            refillNamedValue(staminaSaved, {"stamina", "energy"}, S.infStamina)
        end
        if S.noOxygen or next(oxygenSaved) then
            refillNamedValue(oxygenSaved, {"oxygen", "air"}, S.noOxygen)
        end
    end
end)

local fallHealth
onHeartbeat(function()
    if not S.noFall then
        fallHealth = nil
        return
    end
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if not h then return end
    local state = h:GetState()
    if state == Enum.HumanoidStateType.Freefall then
        if not fallHealth then fallHealth = h.Health end
    elseif fallHealth then
        if h.Health < fallHealth then
            pcall(function() h.Health = fallHealth end)
        end
        fallHealth = nil
    end
end)

local sprintTool
onHeartbeat(function()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    local equipped = c and c:FindFirstChildWhichIsA("Tool")
    if equipped then
        sprintTool = equipped
        return
    end
    if S.sprintGun and h and sprintTool and sprintTool.Parent
        and h:GetState() == Enum.HumanoidStateType.Running then
        pcall(function() h:EquipTool(sprintTool) end)
    end
end)

local gravityBase, gravityApplied
local function applyGravity()
    if S.gravityOn then
        if not gravityApplied then
            gravityBase = workspace.Gravity
            gravityApplied = true
        end
        workspace.Gravity = (gravityBase or workspace.Gravity) * S.gravityScale
    elseif gravityApplied then
        workspace.Gravity = gravityBase
        gravityApplied = false
    end
end

local clockBase, clockApplied
local function applyClock()
    if S.timeOn then
        if not clockApplied then
            clockBase = Lighting.ClockTime
            clockApplied = true
        end
        Lighting.ClockTime = S.clockTime
    elseif clockApplied then
        Lighting.ClockTime = clockBase
        clockApplied = false
    end
end

local function unloadScript()
    ScriptAlive = false
    S.freeze = false
    if freezeBV then pcall(function() freezeBV:Destroy() end) end
    freezeBV = nil
    local uc = getChar()
    local uh = uc and uc:FindFirstChild("Humanoid")
    if uh and freezeSaved then
        pcall(function()
            uh.WalkSpeed = freezeSaved.WalkSpeed
            uh.JumpPower = freezeSaved.JumpPower
            uh.JumpHeight = freezeSaved.JumpHeight
        end)
    end
    freezeSaved = nil
    pcall(clearVehicleBoost)
    pcall(unbindFlares)
    pcall(uninstallRocketAim)
    if silent.create and restorefunction then pcall(restorefunction, silent.create) end
    S.antiAim = false
    if antiAimSaved ~= nil then
        local ac = getChar()
        local ah = ac and ac:FindFirstChild("Humanoid")
        if ah then pcall(function() ah.AutoRotate = antiAimSaved end) end
        antiAimSaved = nil
    end
    pcall(setFreecam, false)
    pcall(setSpectate, false)
    pcall(setAntiRagdoll, false)
    S.gravityOn = false
    pcall(applyGravity)
    S.timeOn = false
    pcall(applyClock)
    S.fullbright = false
    pcall(setFullbright, false)
    S.camFovOn = false
    pcall(restoreCamFov)
    S.noclip = false
    for part, old in pairs(noclipSaved) do
        if part.Parent then pcall(function() part.CanCollide = old end) end
    end
    noclipSaved = {}
    for p, o in pairs(hitboxSaved) do
        if p.Character == o.char then
            local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                pcall(function()
                    hrp.Size = o.Size
                    hrp.Color = o.Color
                    hrp.Transparency = o.Transparency
                end)
            end
        end
    end
    hitboxSaved = {}
    for p, o in pairs(headBoxSaved) do
        if p.Character == o.char then
            local head = p.Character and p.Character:FindFirstChild("Head")
            if head then
                pcall(function()
                    head.Size = o.Size
                    head.Color = o.Color
                    head.Material = o.Material
                    head.Transparency = o.Transparency
                    head.CanQuery = o.CanQuery
                end)
            end
        end
    end
    headBoxSaved = {}
    for v, o in pairs(gunSaved) do pcall(function() v.Value = o.base end) end
    gunSaved = {}
    for v, old in pairs(staminaSaved) do if v.Parent then pcall(function() v.Value = old end) end end
    staminaSaved = {}
    oxygenSaved = {}
    for _, conn in ipairs(Connections) do
        pcall(function() conn:Disconnect() end)
    end
    Connections = {}
    pcall(cleanupDrawings)
    pcall(clearFly)
    pcall(restoreWalkJump)
    pcall(function() Rayfield:Destroy() end)
    pcall(function()
        local ss = game:GetService("SoundService")
        local snd = ss:FindFirstChild("WT_Merge_MusicPlayer")
        if snd then snd:Destroy() end
    end)
end

local function playDance()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if h and h.PlayEmote then
        pcall(function() h:PlayEmote("dance") end)
        notify("娱乐", "已尝试播放舞蹈动作。")
    else
        notify("娱乐", "当前角色不支持 PlayEmote。")
    end
end

task.spawn(function()
    local warned = false
    while ScriptAlive and task.wait(2.0) do
        if S.autoUpgrade then
            local btn = findGuiButton({"upgrade"}, true)
            if btn then
                local costObj = btn.Parent and btn.Parent:FindFirstChild("Cost")
                local cost = readCost(costObj)
                if getCash() >= cost then
                    clickGuiButton(btn)
                    warned = false
                elseif not warned then
                    warned = true
                    notify("Auto Upgrade", "现金不足，等 Cash 够了再点。")
                end
            elseif not warned then
                warned = true
                notify("Auto Upgrade", "当前界面没找到 Upgrade 按钮。")
            end
        end
    end
end)

function teleportCoords(text)
    local x, y, z = string.match(text or "", "([%d%-%.]+)%s*,%s*([%d%-%.]+)%s*,%s*([%d%-%.]+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not x or not y or not z then
        notify("坐标传送", "格式应为 X,Y,Z，例如 120,30,-45。")
        return
    end
    local hrp = getHRP()
    if hrp then
        hrp.CFrame = CFrame.new(x, y, z + 3)
        notify("坐标传送", string.format("已传到 %.1f, %.1f, %.1f", x, y, z))
    end
end

function teleportMouse()
    local cam = workspace.CurrentCamera
    local hrp = getHRP()
    if not cam or not hrp then return end
    local mouse = UIS:GetMouseLocation()
    local ray = cam:ViewportPointToRay(mouse.X, mouse.Y)
    local params = RaycastParams.new()
    pcall(function() params.FilterType = Enum.RaycastFilterType.Exclude end)
    local c = getChar()
    if c then params.FilterDescendantsInstances = {c} end
    local hit = workspace:Raycast(ray.Origin, ray.Direction * 3000, params)
    if hit then
        hrp.CFrame = CFrame.new(hit.Position + Vector3.new(0, 3, 0))
    else
        notify("鼠标传送", "准星没有命中可站立表面。")
    end
end

function respawnCharacter()
    local c = getChar()
    local h = c and c:FindFirstChild("Humanoid")
    if h then
        pcall(function() h.Health = 0 end)
        notify("重生", "已请求重生。")
    end
end

local Window
local rebuildUI
local rebuilding = false


local musicUiRefresh

local Music = (function()
    local SoundService = game:GetService("SoundService")

    local state = {
        playlist = {},
        index = 0,
        volume = 0.5,
        loopOne = false,
        shuffle = false,
        playing = false,
        current = nil,
        failed = 0,
        loadWait = 0,
    }

    local sound = Instance.new("Sound")
    sound.Name = "WT_Merge_MusicPlayer"
    sound.Volume = 0.5
    sound.Parent = SoundService

    local LIB_ORDER = {
        "Roblox 官方",
        "Camellia",
        "Waterflame",
        "Kevin MacLeod",
        "NCS",
        "Undertale",
        "Deltarune",
        "FNF",
        "Terraria",
        "Bee Swarm",
    }

    local libraries = {
        ["Roblox 官方"] = {
            {name = "Phantom At The Opera", id = "1843463175"},
            {name = "Very Very Legendary A", id = "1848183670"},
            {name = "Baby Dwarf", id = "1846707136"},
            {name = "Noisestorm - Crab Rave", id = "5410086218"},
            {name = "Night Vision", id = "1837849285"},
        },
        ["Camellia"] = {
            {name = "Camellia - OOPARTS", id = "6937623547"},
            {name = "Camellia - GHOST", id = "1747451164"},
            {name = "Camellia - GHOST (2020 Halloween+++++++++ VIP)", id = "7414324108"},
            {name = "Camellia - Quaoar", id = "3890747311"},
            {name = "Camellia - crystallized", id = "1861780345"},
            {name = "Camellia - Hello (BPM) 2022", id = "8488253434"},
            {name = "Camellia - ANOMALY", id = "1228696343"},
            {name = "Camellia - Xeroa", id = "1768540477"},
            {name = "Camellia - Flamewall", id = "5788126232"},
            {name = "Camellia - Speedrun", id = "1747430851"},
        },
        ["Waterflame"] = {
            {name = "Water flame - Nightlife", id = "3248394541"},
            {name = "-Cats!- - Water flame", id = "1112358968"},
            {name = "Water flame - Escalate", id = "2954323029"},
            {name = "Water flame - Momentary", id = "4703563060"},
            {name = "Water  Flame  - Swirl", id = "1494625744"},
            {name = "Water flame - Dim", id = "4592034104"},
            {name = "water flame - mainspring", id = "1044406069"},
            {name = "Waterflame - Relentless", id = "953450767"},
            {name = "Water flame - Meltdown", id = "1197735636"},
            {name = "Water flame - Chaotic", id = "1241888953"},
            {name = "Water flame - ThunderZone", id = "5961501635"},
            {name = "Jumper Water Flame", id = "900470512"},
        },
        ["Kevin MacLeod"] = {
            {name = "There It Is - Kevin MacLeod", id = "279498364"},
            {name = "Kevin Macleod~Aces High", id = "335120003"},
            {name = "Kevin Macleod - Movment Proposition", id = "257383979"},
            {name = "Life of Riley - Kevin MacLeod", id = "413177092"},
            {name = "Kevin MacLeod Breaktime ", id = "2919546130"},
            {name = "Kevin MacLeod - Overcast", id = "357684108"},
            {name = "itty_bitty_obnoxious_city", id = "7828491029"},
            {name = "Kevin MacLeod - Cipher [Full]", id = "963703151"},
            {name = "Investigations - Kevin Macleod", id = "4567074797"},
            {name = "Kevin MacLeod - Beach Party (Full)", id = "4895754016"},
            {name = "Kevin MacLeod New Friendly", id = "6978070222"},
        },
        ["NCS"] = {
            {name = "Wicked [NCS Release]", id = "707644140"},
            {name = "Tobu - Life [NCS Release]", id = "288756677"},
            {name = "NIVIRO - The Apocalypse [NCS Release] ", id = "2178379418"},
            {name = "Different Heaven - Safe And Sound [NCS Release]", id = "580426833"},
        },
        ["Undertale"] = {
            {name = "Undertale OST- 001 - Once Upon A Time", id = "326012211"},
            {name = "Undertale - Start Menu", id = "508851549"},
            {name = "Undertale OST- 003 - Your Best Friend", id = "321702143"},
            {name = "Undertale Music | Ruins |", id = "581762999"},
            {name = "Undertale - Uwa!! So Temperate♫", id = "320085894"},
            {name = "Undertale - Anticipation", id = "346466530"},
            {name = "Undertale - Unnecessary Tension", id = "386227924"},
            {name = "Undertale - Enemy Approaching", id = "306176017"},
            {name = "Undertale: \"Ghost Fight\"", id = "305163432"},
            {name = "Undertale OST - Determination", id = "409811424"},
            {name = "Home - Undertale", id = "328964090"},
            {name = "(FULL 2:02) Home (Music Box) - UNDERTALE", id = "511169895"},
            {name = "Undertale - Heartache", id = "397385749"},
        },
        ["Deltarune"] = {
            {name = "Beginning - Deltarune OST", id = "3008205852"},
            {name = "Deltarune: School", id = "2545328493"},
            {name = "Deltarune: Susie", id = "2545331600"},
            {name = "Deltarune: Cliffs", id = "2581167754"},
            {name = "Deltarune: The Chase", id = "2581163639"},
            {name = "Deltarune: The Legend", id = "2581167188"},
            {name = "Deltarune - Lancer ", id = "7541287097"},
            {name = "Rude Buster ", id = "4666570939"},
            {name = "Deltarune: Empty Town", id = "2581162854"},
            {name = "Deltarune: Weird Birds", id = "2545326928"},
            {name = "Deltarune: Field of Hopes and Dreams", id = "2545302036"},
            {name = "Deltarune - Fanfare - Roblox", id = "3479336104"},
            {name = "Deltarune: Lantern", id = "2545318409"},
            {name = "Deltarune: I'm Very Bad", id = "2545332645"},
        },
        ["FNF"] = {
            {name = "Friday Night Funk: Bopeebo", id = "6804523388"},
            {name = "Friday Night Funkin' Bopeebo Instrumental", id = "6110158310"},
            {name = "Termination Inst (VS QT)", id = "7346724556"},
            {name = "Dad Battle - Friday Night Funk (FNF)", id = "5994522622"},
            {name = "Friday Night Funk with an in - Spookez", id = "6065693843"},
            {name = "fnf_south", id = "6806920257"},
            {name = "FNF - Monster", id = "6244115810"},
            {name = "Pico - Friday Night Funk", id = "6074618813"},
            {name = "FNF - Philly", id = "6244068783"},
            {name = "High - Friday Night Funk / FNF", id = "6146514583"},
            {name = "FNF - Satin", id = "6244102908"},
            {name = "FNFMom1", id = "6244107428"},
            {name = "Cocoa - Friday Night Funk / FNF", id = "6146486438"},
        },
        ["Terraria"] = {
            {name = "Terraria - Titlescreen", id = "221041819"},
            {name = "Terraria - Snow", id = "3071770442"},
            {name = "Terraria - Windy", id = "3203684057"},
            {name = "Terraria - Dungeon", id = "144121667"},
            {name = "Terraria - Boss 2", id = "151915559"},
            {name = "Terraria OST - Empress of Light", id = "5048547209"},
            {name = "DM Dokuro - Threats of the Ocean Floor", id = "2666435584"},
            {name = "Terraria Calamity Mod Music- Siren's Call", id = "5494048146"},
            {name = "Forbidden Lullaby", id = "1273909636"},
            {name = "DM Dokuro - Cosmic Disgust", id = "2071274388"},
            {name = "Toxic Wisdom - Terraria Calamity mod", id = "4896291206"},
            {name = "DM Dokuro - Servants of The Scourge", id = "5567829834"},
            {name = "Scourge Of The Universe - Terraria Calamity", id = "919050740"},
            {name = "Universal Collapse - Calamity", id = "2206245579"},
        },
        ["Bee Swarm"] = {
            {name = "Bee Swarm 01", id = "2008512743"},
            {name = "Bee Swarm 02", id = "2041848932"},
            {name = "Bee Swarm 03", id = "2041874438"},
            {name = "Bee Swarm 04", id = "2052242315"},
            {name = "Bee Swarm 05", id = "1479981863"},
            {name = "Bee Swarm 06", id = "1482721762"},
            {name = "Bee Swarm 07", id = "1598349092"},
            {name = "Bee Swarm 08", id = "2062483297"},
        },
    }

    local builtin = {}
    for _, libName in ipairs(LIB_ORDER) do
        for _, track in ipairs(libraries[libName]) do
            builtin[#builtin + 1] = track
        end
    end

    local MUSIC_URL = ""
    local nextTrack, prevTrack, stopTrack

    local function cacheSave()
        pcall(function()
            if writefile then
                writefile("WT_Music_cache.json", HttpService:JSONEncode(state.playlist))
            end
        end)
    end

    local function applyList(list)
        if type(list) ~= "table" or #list == 0 then return false end
        local out = {}
        for _, item in ipairs(list) do
            if type(item) == "table" and item.id then
                out[#out + 1] = {name = tostring(item.name or ("Track " .. (#out + 1))), id = tostring(item.id)}
            elseif type(item) == "string" and item ~= "" then
                out[#out + 1] = {name = "Track " .. (#out + 1), id = item}
            end
        end
        if #out == 0 then return false end
        state.playlist = out
        if state.index > #out then state.index = 1 end
        return true
    end

    local function setVolume(v)
        state.volume = math.max(0, math.min(1, tonumber(v) or 0.5))
        sound.Volume = state.volume
    end

    local function playAt(i)
        local n = #state.playlist
        if n == 0 then return end
        if i == nil then i = state.index end
        if state.shuffle and n > 1 then
            local pick = math.random(1, n)
            if pick == i then pick = (pick % n) + 1 end
            i = pick
        end
        i = math.floor(tonumber(i) or 1)
        if i > n then i = 1 elseif i < 1 then i = n end
        state.index = i
        local track = state.playlist[i]
        state.current = track
        state.failed = 0
        state.loadWait = 0
        pcall(function()
            sound:Stop()
            sound.SoundId = "rbxassetid://" .. tostring(track.id)
            sound.Volume = state.volume
            sound.Looped = state.loopOne
            sound:Play()
        end)
        state.playing = true
        if musicUiRefresh then pcall(musicUiRefresh) end
    end

    nextTrack = function()
        if #state.playlist == 0 then return end
        playAt(state.index + 1)
    end

    prevTrack = function()
        if #state.playlist == 0 then return end
        playAt(state.index - 1)
    end

    stopTrack = function()
        state.playing = false
        pcall(function() sound:Stop() end)
        if musicUiRefresh then pcall(musicUiRefresh) end
    end

    local function toggle()
        if state.playing then
            state.playing = false
            pcall(function() sound:Pause() end)
        else
            if state.current == nil then
                playAt(state.index > 0 and state.index or 1)
                return
            end
            local paused = false
            pcall(function() paused = sound.IsPaused end)
            if paused then
                pcall(function() sound:Resume() end)
            else
                playAt(state.index > 0 and state.index or 1)
                return
            end
            state.playing = true
        end
        if musicUiRefresh then pcall(musicUiRefresh) end
    end

    local function playCustom(id)
        id = tostring(id or ""):gsub("[^%d]", "")
        if id == "" then return false end
        if state.playlist[1] and tostring(state.playlist[1].id) == id then
            playAt(1)
            return true
        end
        table.insert(state.playlist, 1, {name = "Custom " .. id, id = id})
        playAt(1)
        return true
    end

    local function remoteUrl()
        if getgenv then
            local ok, g = pcall(getgenv)
            if ok and type(g) == "table" and type(g.WT_MUSIC_URL) == "string" and g.WT_MUSIC_URL ~= "" then
                return g.WT_MUSIC_URL
            end
        end
        return MUSIC_URL
    end

    local function updateOnline()
        local url = remoteUrl()
        if url == "" then return false, T("未配置在线歌单") end
        local ok, body = pcall(function() return game:HttpGet(url, true) end)
        if not ok or type(body) ~= "string" or #body < 2 then return false, T("下载失败") end
        local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
        if not ok2 then return false, T("歌单格式错误") end
        if applyList(data) then
            cacheSave()
            if musicUiRefresh then pcall(musicUiRefresh) end
            return true, T("已更新曲目") .. " " .. tostring(#state.playlist)
        end
        return false, T("歌单为空")
    end

    local function setLibrary(name)
        local list = libraries[name]
        if name == "全部" then list = builtin end
        if not list or #list == 0 then return false end
        state.playlist = {}
        for _, track in ipairs(list) do
            state.playlist[#state.playlist + 1] = {name = track.name, id = track.id}
        end
        state.index = 0
        state.current = nil
        state.playing = false
        pcall(function() sound:Stop() end)
        if musicUiRefresh then pcall(musicUiRefresh) end
        return true
    end

    local function searchAudio(keyword)
        keyword = tostring(keyword or "")
        if keyword == "" then return {} end
        local results = {}
        pcall(function()
            local AssetService = game:GetService("AssetService")
            if AssetService and AssetService.SearchAudioAsync then
                local params = Instance.new("AudioSearchParams")
                params.SearchKeyword = keyword
                pcall(function() params.MaxPageSize = 20 end)
                local pages = AssetService:SearchAudioAsync(params)
                local page = pages:GetCurrentPage()
                for _, item in ipairs(page) do
                    local id = item.Id or item.AssetId
                    if id then
                        results[#results + 1] = {name = tostring(item.Title or item.Name or ("Audio " .. id)), id = tostring(id)}
                    end
                end
            end
        end)
        if #results == 0 then
            pcall(function()
                local url = "https://apis.roblox.com/toolbox-service/v1/marketplace/3?keyword=" .. HttpService:UrlEncode(keyword) .. "&limit=20"
                local body = game:HttpGet(url, true)
                local data = HttpService:JSONDecode(body)
                local list = data.data or data.results or data.audio or data
                if type(list) == "table" then
                    for _, item in ipairs(list) do
                        if type(item) == "table" then
                            local id = item.assetId or item.id or item.AssetId
                            if id then
                                results[#results + 1] = {name = tostring(item.name or item.Name or ("Audio " .. id)), id = tostring(id)}
                            end
                        end
                    end
                end
            end)
        end
        if #results == 0 then
            local kw = keyword:lower()
            for _, libName in ipairs(LIB_ORDER) do
                for _, track in ipairs(libraries[libName]) do
                    if tostring(track.name):lower():find(kw, 1, true) then
                        results[#results + 1] = track
                    end
                end
            end
        end
        return results
    end

    local function searchAndPlay(keyword)
        local list = searchAudio(keyword)
        if #list == 0 then return 0 end
        state.playlist = {}
        for _, track in ipairs(list) do
            state.playlist[#state.playlist + 1] = {name = track.name, id = track.id}
        end
        state.index = 0
        playAt(1)
        return #list
    end

    local function decodeHtml(text)
        text = tostring(text or "")
        text = text:gsub("&amp;", "&"):gsub("&quot;", '"'):gsub("&#39;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">")
        text = text:gsub("&#(%d+);", function(n) return string.char(tonumber(n) or 63) end)
        return text
    end

    local function cleanTitle(text)
        text = decodeHtml(text)
        text = text:gsub("%s+", " ")
        text = text:gsub("%s*[-_|]%s*网易云音乐.*$", "")
        text = text:gsub("%s*[-_|]%s*QQ音乐.*$", "")
        text = text:gsub("%s*[-_|]%s*酷狗音乐.*$", "")
        text = text:gsub("%s*[-_|]%s*汽水音乐.*$", "")
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
        return text
    end

    local function fetchJson(url)
        local ok, body = pcall(function() return game:HttpGet(url, true) end)
        if not ok or type(body) ~= "string" then return nil end
        local ok2, data = pcall(function() return HttpService:JSONDecode(body) end)
        if ok2 then return data end
        return nil
    end

    local function neteaseTracks(url)
        local listId = url:match("music%.163%.com/?#?/?playlist%?id=(%d+)") or url:match("music%.163%.com/playlist/(%d+)")
        if listId then
            local data = fetchJson("https://music.163.com/api/playlist/detail?id=" .. listId)
            local tracks = data and data.result and data.result.tracks
            local out = {}
            if type(tracks) == "table" then
                for _, tr in ipairs(tracks) do
                    local artist = ""
                    if type(tr.artists) == "table" and tr.artists[1] then
                        artist = tostring(tr.artists[1].name or "")
                    end
                    if tr.name then
                        out[#out + 1] = artist ~= "" and (tostring(tr.name) .. " - " .. artist) or tostring(tr.name)
                    end
                end
            end
            return out
        end
        local songId = url:match("music%.163%.com/?#?/?song%?id=(%d+)") or url:match("music%.163%.com/song/(%d+)")
        if songId then
            local data = fetchJson("https://music.163.com/api/song/detail?ids=[" .. songId .. "]")
            local song = data and data.songs and data.songs[1]
            if song and song.name then
                local artist = ""
                if type(song.artists) == "table" and song.artists[1] then
                    artist = tostring(song.artists[1].name or "")
                end
                return {artist ~= "" and (tostring(song.name) .. " - " .. artist) or tostring(song.name)}
            end
        end
        return nil
    end

    local function pageTitle(url)
        local ok, body = pcall(function() return game:HttpGet(url, true) end)
        if not ok or type(body) ~= "string" then return nil end
        local text = body:match('<meta[^>]+property="og:title"[^>]+content="([^"]+)"')
            or body:match('<meta[^>]+content="([^"]+)"[^>]+property="og:title"')
            or body:match('<meta[^>]+name="title"[^>]+content="([^"]+)"')
            or body:match('<meta[^>]+content="([^"]+)"[^>]+name="title"')
            or body:match("<title[^>]*>([^<]+)</title>")
        if text then
            text = cleanTitle(text)
            if text == "网易云音乐" or text == "QQ音乐" or text == "酷狗音乐" or text == "汽水音乐" then
                return nil
            end
            if #text > 0 then return text end
        end
        return nil
    end

    local function importPlaylist(text)
        text = tostring(text or "")
        local entries = {}
        for line in text:gmatch("[^\r\n]+") do
            line = line:gsub("^%s+", ""):gsub("%s+$", "")
            if line ~= "" then entries[#entries + 1] = line end
        end
        local songs = {}
        for _, entry in ipairs(entries) do
            if entry:match("^https?://") then
                local list = neteaseTracks(entry)
                if list and #list > 0 then
                    for _, name in ipairs(list) do songs[#songs + 1] = name end
                else
                    local title = pageTitle(entry)
                    if title then songs[#songs + 1] = title end
                end
            else
                for name in entry:gmatch("[^,;，；]+") do
                    name = name:gsub("^%s+", ""):gsub("%s+$", "")
                    if name ~= "" then songs[#songs + 1] = name end
                end
            end
            task.wait(0.1)
        end
        if #songs == 0 then return 0, 0 end
        local matched = {}
        local seen = {}
        local limit = math.min(#songs, 30)
        for i = 1, limit do
            local results = searchAudio(songs[i])
            if #results > 0 then
                local pick = results[1]
                if not seen[pick.id] then
                    seen[pick.id] = true
                    matched[#matched + 1] = pick
                end
            end
            task.wait(0.15)
        end
        if #matched == 0 then return 0, #songs end
        state.playlist = {}
        for _, track in ipairs(matched) do
            state.playlist[#state.playlist + 1] = {name = track.name, id = track.id}
        end
        state.index = 0
        playAt(1)
        return #matched, #songs
    end

    do
        local loaded = false
        pcall(function()
            if readfile then
                local raw = readfile("WT_Music_cache.json")
                if type(raw) == "string" and #raw > 2 then
                    local data = HttpService:JSONDecode(raw)
                    loaded = applyList(data)
                end
            end
        end)
        if not loaded then
            for _, item in ipairs(builtin) do
                state.playlist[#state.playlist + 1] = {name = item.name, id = item.id}
            end
        end
    end

    pcall(function()
        connect(sound.Ended, function()
            if state.loopOne then return end
            nextTrack()
        end)
    end)

    task.spawn(function()
        while ScriptAlive do
            task.wait(2)
            if state.playing then
                local loaded = false
                pcall(function() loaded = sound.IsLoaded end)
                if loaded then
                    state.loadWait = 0
                    state.failed = 0
                else
                    state.loadWait = state.loadWait + 2
                    if state.loadWait >= 15 then
                        state.loadWait = 0
                        state.failed = state.failed + 1
                        if state.failed >= math.max(1, #state.playlist) then
                            state.playing = false
                            pcall(function() sound:Stop() end)
                            if musicUiRefresh then pcall(musicUiRefresh) end
                        else
                            nextTrack()
                        end
                    end
                end
            end
        end
    end)

    task.spawn(function()
        task.wait(2)
        if remoteUrl() ~= "" then
            pcall(updateOnline)
        end
    end)

    return {
        state = state,
        sound = sound,
        builtin = builtin,
        playAt = playAt,
        next = nextTrack,
        prev = prevTrack,
        stop = stopTrack,
        toggle = toggle,
        playCustom = playCustom,
        remoteUrl = remoteUrl,
        updateOnline = updateOnline,
        setVolume = setVolume,
        cacheSave = cacheSave,
        libraries = libraries,
        libOrder = LIB_ORDER,
        setLibrary = setLibrary,
        searchAudio = searchAudio,
        searchAndPlay = searchAndPlay,
        importPlaylist = importPlaylist,
        setRefresh = function(fn) musicUiRefresh = fn end,
    }
end)()

local function buildUI()
Window = Rayfield:CreateWindow({
    Name = T("War Tycoon | OpenSource Merge v3.0"),
    LoadingTitle = T("正在装配 2026 兼容核心"),
    LoadingSubtitle = "ACS Silent Aim · RPG Suite · Instant Hit · ESP · Farm · HUD",
    Theme = "Ocean",
    ConfigurationSaving = {
        Enabled = type(writefile) == "function" and type(isfolder) == "function" and type(makefolder) == "function",
        FolderName = "WT_Merge",
        FileName = "Config_v3",
    },
    Discord = {Enabled = false},
    KeySystem = false,
})

local CombatTab = Window:CreateTab(T("战斗"), 4483362458)
CombatTab:CreateSection(T("主流战斗（5 项必须功能）"))

CombatTab:CreateToggle({
    Name = T("Silent Aim（静默瞄准）"),
    CurrentValue = S.silent,
    Flag = "silent",
    Callback = function(v)
        S.silent = v
        if v then
            local ok = installSilent()
            if not ok then S.silent = false end
        end
    end,
})

CombatTab:CreateSlider({
    Name = T("Silent Aim FOV"),
    Range = {50, 800},
    Increment = 10,
    Suffix = " px",
    CurrentValue = S.silentFov or 300,
    Flag = "silentFov",
    Callback = function(v) S.silentFov = v end,
})

CombatTab:CreateToggle({
    Name = T("Silent Aim 墙体检测"),
    CurrentValue = S.silentWall,
    Flag = "silentWall",
    Callback = function(v) S.silentWall = v end,
})

CombatTab:CreateButton({
    Name = T("重新注入瞄准核心（Silent/RPG）"),
    Callback = function()
        local ok = installSilent()
        if ok then notify("Aim Core", "注入完成（" .. tostring(silent.mode or "ACS") .. "）。")
        else notify("Aim Core", "注入失败，看 F9 控制台。") end
    end,
})

CombatTab:CreateToggle({
    Name = T("Aimbot（镜头自瞄）"),
    CurrentValue = S.aimbot,
    Flag = "aimbot",
    Callback = function(v) S.aimbot = v end,
})

CombatTab:CreateSlider({
    Name = T("Aimbot FOV"),
    Range = {50, 800},
    Increment = 10,
    Suffix = " px",
    CurrentValue = S.aimFov or 150,
    Flag = "aimFov",
    Callback = function(v) S.aimFov = v end,
})

CombatTab:CreateToggle({
    Name = T("Aimbot 队伍检查"),
    CurrentValue = S.aimTeamCheck,
    Flag = "aimTeam",
    Callback = function(v) S.aimTeamCheck = v end,
})

CombatTab:CreateToggle({
    Name = T("Kill Aura（近身自动开火）"),
    CurrentValue = S.aura,
    Flag = "aura",
    Callback = function(v) S.aura = v end,
})

CombatTab:CreateSlider({
    Name = T("Kill Aura 半径"),
    Range = {5, 120},
    Increment = 5,
    Suffix = " studs",
    CurrentValue = S.auraRadius or 30,
    Flag = "auraRadius",
    Callback = function(v) S.auraRadius = v end,
})

CombatTab:CreateSlider({
    Name = T("Kill Aura 间隔"),
    Range = {0.05, 1},
    Increment = 0.05,
    Suffix = " s",
    CurrentValue = S.auraRate or 0.2,
    Flag = "auraRate",
    Callback = function(v) S.auraRate = v end,
})

CombatTab:CreateSection(T("RPG 与射击强化"))

CombatTab:CreateToggle({
    Name = T("RPG Silent Aim（静默锁定）"),
    CurrentValue = S.rpgAuto,
    Flag = "rpgAuto",
    Callback = function(v)
        S.rpgAuto = v
        if v then
            local ok = installSilent()
            if not ok then notify("RPG", "ACS 注入失败，将使用镜头瞄准兜底。") end
        end
    end,
})

CombatTab:CreateToggle({
    Name = T("RPG 自动开火"),
    CurrentValue = S.rpgAutoFire,
    Flag = "rpgAutoFire",
    Callback = function(v) S.rpgAutoFire = v end,
})

CombatTab:CreateSlider({
    Name = T("RPG 射速"),
    Range = {0.5, 5},
    Increment = 0.5,
    Suffix = " 发/秒",
    CurrentValue = S.rpgRate or 2,
    Flag = "rpgRate",
    Callback = function(v) S.rpgRate = v end,
})

CombatTab:CreateToggle({
    Name = T("RPG 优先打载具"),
    CurrentValue = S.rpgVehicles,
    Flag = "rpgVehicles",
    Callback = function(v) S.rpgVehicles = v end,
})

CombatTab:CreateSlider({
    Name = T("RPG FOV"),
    Range = {30, 900},
    Increment = 10,
    Suffix = " px",
    CurrentValue = S.rpgFov or 300,
    Flag = "rpgFov",
    Callback = function(v) S.rpgFov = v end,
})

CombatTab:CreateSlider({
    Name = T("RPG 最大距离"),
    Range = {100, 7000},
    Increment = 100,
    Suffix = " studs",
    CurrentValue = S.rpgMaxDist or 5000,
    Flag = "rpgMaxDist",
    Callback = function(v) S.rpgMaxDist = v end,
})

CombatTab:CreateToggle({
    Name = T("RPG 弹道预判"),
    CurrentValue = S.rpgPrediction,
    Flag = "rpgPrediction",
    Callback = function(v) S.rpgPrediction = v end,
})

CombatTab:CreateToggle({
    Name = T("RPG 秒杀命中（即时爆炸）"),
    CurrentValue = S.rpgInstant,
    Flag = "rpgInstant",
    Callback = function(v) S.rpgInstant = v end,
})

CombatTab:CreateToggle({
    Name = T("RPG 仅可见目标"),
    CurrentValue = S.rpgVisible,
    Flag = "rpgVisible",
    Callback = function(v) S.rpgVisible = v end,
})

CombatTab:CreateToggle({
    Name = T("RPG 队伍检查"),
    CurrentValue = S.rpgTeamCheck,
    Flag = "rpgTeamCheck",
    Callback = function(v) S.rpgTeamCheck = v end,
})

CombatTab:CreateToggle({
    Name = T("Mig-23 火箭静默（S-8）"),
    CurrentValue = S.rocketAim,
    Flag = "rocketAim",
    Callback = function(v) S.rocketAim = v end,
})

CombatTab:CreateParagraph({
    Title = T("RPG 参数基准（2026 ACS）"),
    Content = T("直连 ACS_Framework.Shoot -> CreateBullet：静默锁定 + 弹道预判 + 载具 HeatseekSeat 识别；秒杀命中走 ExplosiveHitDetector。"),
})

CombatTab:CreateToggle({
    Name = T("Hitbox 放大"),
    CurrentValue = S.hitboxOn,
    Flag = "hitbox",
    Callback = function(v) S.hitboxOn = v end,
})

CombatTab:CreateSlider({
    Name = T("Hitbox 大小"),
    Range = {2, 20},
    Increment = 1,
    Suffix = " studs",
    CurrentValue = S.hitboxSize or 2,
    Flag = "hitboxSize",
    Callback = function(v) S.hitboxSize = v end,
})

CombatTab:CreateToggle({
    Name = T("No Recoil（无后坐/无扩散/无晃动/无下坠）"),
    CurrentValue = S.noRecoil,
    Flag = "noRecoil",
    Callback = function(v)
        S.noRecoil, S.noSpread, S.noSway, S.noDrop = v, v, v, v
        applyGunMods()
    end,
})

CombatTab:CreateSection(T("命中强化（2026）"))

CombatTab:CreateToggle({
    Name = T("Instant Bullets（即时命中）"),
    CurrentValue = S.instantBullets,
    Flag = "instantBullets",
    Callback = function(v)
        S.instantBullets = v
        if v then installSilent() end
    end,
})

CombatTab:CreateSection(T("2026 主流新增（Blackhawk / gamemodx）"))

CombatTab:CreateToggle({
    Name = T("Skip Friends（自瞄跳过好友）"),
    CurrentValue = S.skipFriends,
    Flag = "skipFriends",
    Callback = function(v)
        S.skipFriends = v
        if v then refreshFriendList() end
    end,
})

CombatTab:CreateToggle({
    Name = T("Extended Silent Aim（忽略 FOV 全屏命中）"),
    CurrentValue = S.silentExtend,
    Flag = "silentExtend",
    Callback = function(v) S.silentExtend = v end,
})

CombatTab:CreateToggle({
    Name = T("Auto Flares（自动热诱弹）"),
    CurrentValue = S.autoFlares,
    Flag = "autoFlares",
    Callback = function(v) S.autoFlares = v end,
})

CombatTab:CreateSection(T("Silent Aim 进阶 [S12]"))

CombatTab:CreateToggle({
    Name = T("瞄准 NPC（士兵/敌人）"),
    CurrentValue = S.aimNpc,
    Flag = "aimNpc",
    Callback = function(v) S.aimNpc = v end,
})

CombatTab:CreateToggle({
    Name = T("Silent Aim 队伍检查"),
    CurrentValue = S.silentTeam,
    Flag = "silentTeam",
    Callback = function(v) S.silentTeam = v end,
})

CombatTab:CreateDropdown({
    Name = T("Silent Aim 命中部位"),
    Options = {"Head", "UpperTorso", "Torso", "HumanoidRootPart"},
    CurrentOption = {S.silentPart or "Head"},
    Flag = "silentPart",
    Callback = function(opt)
        if type(opt) == "table" then S.silentPart = opt[1] or S.silentPart else S.silentPart = opt end
    end,
})

CombatTab:CreateSlider({
    Name = T("Silent Aim 命中率"),
    Range = {1, 100},
    Increment = 1,
    Suffix = "%",
    CurrentValue = S.silentChance or 100,
    Flag = "silentChance",
    Callback = function(v) S.silentChance = v end,
})

CombatTab:CreateSlider({
    Name = T("Silent Aim 预判"),
    Range = {0, 1},
    Increment = 0.05,
    CurrentValue = S.silentPrediction or 0,
    Flag = "silentPrediction",
    Callback = function(v) S.silentPrediction = v end,
})

CombatTab:CreateSection(T("Aimbot 进阶"))

CombatTab:CreateSlider({
    Name = T("Aimbot 平滑度"),
    Range = {0, 1},
    Increment = 0.05,
    CurrentValue = S.aimSmooth or 0,
    Flag = "aimSmooth",
    Callback = function(v) S.aimSmooth = v end,
})

CombatTab:CreateDropdown({
    Name = T("Aimbot 命中部位"),
    Options = {"Head", "UpperTorso", "Torso", "HumanoidRootPart"},
    CurrentOption = {S.aimPart or "Head"},
    Flag = "aimPart",
    Callback = function(opt)
        if type(opt) == "table" then S.aimPart = opt[1] or S.aimPart else S.aimPart = opt end
    end,
})

CombatTab:CreateToggle({
    Name = T("Aimbot 墙体检测"),
    CurrentValue = S.aimWall,
    Flag = "aimWall",
    Callback = function(v) S.aimWall = v end,
})

CombatTab:CreateSlider({
    Name = T("Aimbot 预判"),
    Range = {0, 1},
    Increment = 0.05,
    CurrentValue = S.aimPrediction or 0,
    Flag = "aimPrediction",
    Callback = function(v) S.aimPrediction = v end,
})

CombatTab:CreateSlider({
    Name = T("Aimbot 最大距离"),
    Range = {100, 3000},
    Increment = 100,
    Suffix = " studs",
    CurrentValue = S.aimMaxDist or 1200,
    Flag = "aimMaxDist",
    Callback = function(v) S.aimMaxDist = v end,
})

CombatTab:CreateSection(T("扳机 / 连发 / 换弹"))

CombatTab:CreateToggle({
    Name = T("Trigger Bot（准星内自动开火）"),
    CurrentValue = S.triggerBot,
    Flag = "triggerBot",
    Callback = function(v) S.triggerBot = v end,
})

CombatTab:CreateSlider({
    Name = T("Trigger FOV"),
    Range = {20, 400},
    Increment = 10,
    Suffix = " px",
    CurrentValue = S.triggerFov or 100,
    Flag = "triggerFov",
    Callback = function(v) S.triggerFov = v end,
})

CombatTab:CreateSlider({
    Name = T("Trigger 间隔"),
    Range = {0.02, 0.5},
    Increment = 0.02,
    Suffix = " s",
    CurrentValue = S.triggerRate or 0.15,
    Flag = "triggerRate",
    Callback = function(v) S.triggerRate = v end,
})

CombatTab:CreateToggle({
    Name = T("Rapid Fire（全武器连发）"),
    CurrentValue = S.rapidFire,
    Flag = "rapidFire",
    Callback = function(v) S.rapidFire = v end,
})

CombatTab:CreateSlider({
    Name = T("连发速度"),
    Range = {1, 30},
    Increment = 1,
    Suffix = " 发/秒",
    CurrentValue = S.rapidRate or 8,
    Flag = "rapidRate",
    Callback = function(v) S.rapidRate = v end,
})

CombatTab:CreateSection(T("Hitbox 进阶"))

CombatTab:CreateToggle({
    Name = T("Head Hitbox（头部放大）"),
    CurrentValue = S.headHitbox,
    Flag = "headHitbox",
    Callback = function(v) S.headHitbox = v end,
})

CombatTab:CreateSlider({
    Name = T("Head Hitbox 大小"),
    Range = {1, 10},
    Increment = 0.5,
    CurrentValue = S.headSize or 1.2,
    Flag = "headSize",
    Callback = function(v) S.headSize = v end,
})

CombatTab:CreateToggle({
    Name = T("Head Hitbox 队伍检查"),
    CurrentValue = S.headTeamCheck,
    Flag = "headTeam",
    Callback = function(v) S.headTeamCheck = v end,
})

CombatTab:CreateSection(T("Kill Aura 进阶"))

CombatTab:CreateToggle({
    Name = T("Kill Aura 队伍检查"),
    CurrentValue = S.auraTeamCheck,
    Flag = "auraTeam",
    Callback = function(v) S.auraTeamCheck = v end,
})

CombatTab:CreateToggle({
    Name = T("Kill Aura 仅持枪时"),
    CurrentValue = S.auraWeaponOnly,
    Flag = "auraWeapon",
    Callback = function(v) S.auraWeaponOnly = v end,
})

local VisualTab = Window:CreateTab(T("视觉"), 4483362458)
VisualTab:CreateSection(T("人物透视"))

VisualTab:CreateToggle({
    Name = T("ESP（人物高亮）"),
    CurrentValue = S.esp,
    Flag = "esp",
    Callback = function(v)
        S.esp = v
        if not v then
            for _, h in pairs(espMap) do pcall(function() h.Enabled = false end) end
        end
    end,
})

VisualTab:CreateColorPicker({
    Name = T("ESP 颜色"),
    Color = Color3.fromRGB(255, 60, 60),
    Flag = "espColor",
    Callback = function(c) S.espColor = c end,
})

VisualTab:CreateToggle({
    Name = T("ESP 队伍检查"),
    CurrentValue = S.espTeamCheck,
    Flag = "espTeam",
    Callback = function(v) S.espTeamCheck = v end,
})

VisualTab:CreateSection(T("Drawing ESP（方框/名字/距离/血条/射线）"))

VisualTab:CreateToggle({
    Name = T("Drawing ESP"),
    CurrentValue = S.espDraw,
    Flag = "espDraw",
    Callback = function(v)
        if v and not DrawingAPI then
            notify("ESP", "当前执行器不支持 Drawing API，只能用 Highlight。")
            S.espDraw = false
            return
        end
        S.espDraw = v
    end,
})

VisualTab:CreateToggle({
    Name = T("ESP 方框"),
    CurrentValue = S.espBox,
    Flag = "espBox",
    Callback = function(v) S.espBox = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 名字"),
    CurrentValue = S.espName,
    Flag = "espName",
    Callback = function(v) S.espName = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 距离"),
    CurrentValue = S.espDist,
    Flag = "espDist",
    Callback = function(v) S.espDist = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 血条"),
    CurrentValue = S.espHealth,
    Flag = "espHealth",
    Callback = function(v) S.espHealth = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 射线"),
    CurrentValue = S.espTracer,
    Flag = "espTracer",
    Callback = function(v) S.espTracer = v end,
})

VisualTab:CreateSlider({
    Name = T("ESP 最大距离"),
    Range = {100, 3000},
    Increment = 100,
    Suffix = " studs",
    CurrentValue = S.espMaxDist or 1200,
    Flag = "espMaxDist",
    Callback = function(v) S.espMaxDist = v end,
})

VisualTab:CreateSection(T("2026 主流新增（gamemodx / rbxscripts）"))

VisualTab:CreateToggle({
    Name = T("Weapon ESP（武器高亮）"),
    CurrentValue = S.weaponEsp,
    Flag = "weaponEsp",
    Callback = function(v) S.weaponEsp = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 方框填充"),
    CurrentValue = S.espBoxFill,
    Flag = "espBoxFill",
    Callback = function(v) S.espBoxFill = v end,
})

VisualTab:CreateToggle({
    Name = T("血量文本"),
    CurrentValue = S.espHealthText,
    Flag = "espHealthText",
    Callback = function(v) S.espHealthText = v end,
})

VisualTab:CreateSlider({
    Name = T("Chams 填充透明度"),
    Range = {0, 1},
    Increment = 0.05,
    Suffix = "",
    CurrentValue = S.chamsFill or 0.5,
    Flag = "chamsFill",
    Callback = function(v) S.chamsFill = v end,
})

VisualTab:CreateSlider({
    Name = T("Chams 描边透明度"),
    Range = {0, 1},
    Increment = 0.05,
    Suffix = "",
    CurrentValue = S.chamsOutline or 0,
    Flag = "chamsOutline",
    Callback = function(v) S.chamsOutline = v end,
})

VisualTab:CreateDropdown({
    Name = T("Tracer 起点"),
    Options = {T("顶部"), T("底部")},
    CurrentOption = {T(S.tracerOrigin or "顶部")},
    Flag = "tracerOrigin",
    Callback = function(opt)
        local v = type(opt) == "table" and opt[1] or opt
        S.tracerOrigin = (v == T("底部") and "底部") or "顶部"
    end,
})

VisualTab:CreateToggle({
    Name = T("Off Screen Arrow（屏幕外箭头）"),
    CurrentValue = S.offScreenArrow,
    Flag = "offScreenArrow",
    Callback = function(v) S.offScreenArrow = v end,
})

VisualTab:CreateToggle({
    Name = T("NPC ESP（NPC 高亮）"),
    CurrentValue = S.npcEsp,
    Flag = "npcEsp",
    Callback = function(v) S.npcEsp = v end,
})

VisualTab:CreateToggle({
    Name = T("ESP 仅显示持枪玩家"),
    CurrentValue = S.espHasGun,
    Flag = "espHasGun",
    Callback = function(v) S.espHasGun = v end,
})

VisualTab:CreateSection(T("高级视觉"))

VisualTab:CreateToggle({
    Name = T("Skeleton ESP（骨骼透视）"),
    CurrentValue = S.skeletonEsp,
    Flag = "skeletonEsp",
    Callback = function(v)
        if v and not DrawingAPI then
            notify("Skeleton ESP", "当前执行器没有 Drawing API。")
            S.skeletonEsp = false
            return
        end
        S.skeletonEsp = v
    end,
})

VisualTab:CreateToggle({
    Name = T("Hit Logs（伤害日志）"),
    CurrentValue = S.hitLogs,
    Flag = "hitLogs",
    Callback = function(v) S.hitLogs = v end,
})

VisualTab:CreateSection(T("世界透视"))

VisualTab:CreateToggle({
    Name = T("载具 ESP"),
    CurrentValue = S.espVehicles,
    Flag = "espVehicles",
    Callback = function(v) S.espVehicles = v end,
})

VisualTab:CreateToggle({
    Name = T("箱子 ESP"),
    CurrentValue = S.espCrates,
    Flag = "espCrates",
    Callback = function(v) S.espCrates = v end,
})

VisualTab:CreateSection(T("屏幕"))

VisualTab:CreateToggle({
    Name = T("FOV 圈"),
    CurrentValue = S.fovCircle,
    Flag = "fovCircle",
    Callback = function(v)
        if v and not fovCircle then
            notify("FOV 圈", "当前执行器不支持 Drawing API。")
            S.fovCircle = false
            return
        end
        S.fovCircle = v
    end,
})

VisualTab:CreateToggle({
    Name = T("准星"),
    CurrentValue = S.crosshair,
    Flag = "crosshair",
    Callback = function(v)
        if v and not chH then
            notify("准星", "当前执行器不支持 Drawing API。")
            S.crosshair = false
            return
        end
        S.crosshair = v
    end,
})

VisualTab:CreateToggle({
    Name = T("水印（FPS/人数）"),
    CurrentValue = S.watermark,
    Flag = "watermark",
    Callback = function(v)
        if v and not wmText then
            notify("水印", "当前执行器不支持 Drawing API。")
            S.watermark = false
            return
        end
        S.watermark = v
    end,
})

VisualTab:CreateSection(T("光照 / 相机"))

VisualTab:CreateToggle({
    Name = T("Fullbright（全亮/去雾）"),
    CurrentValue = S.fullbright,
    Flag = "fullbright",
    Callback = function(v)
        S.fullbright = v
        setFullbright(v)
    end,
})

VisualTab:CreateToggle({
    Name = T("修改相机 FOV"),
    CurrentValue = S.camFovOn,
    Flag = "camFovOn",
    Callback = function(v) S.camFovOn = v end,
})

VisualTab:CreateSlider({
    Name = T("相机 FOV 数值"),
    Range = {50, 120},
    Increment = 1,
    Suffix = "°",
    CurrentValue = S.camFov or 70,
    Flag = "camFov",
    Callback = function(v) S.camFov = v end,
})

local HudTab = Window:CreateTab(T("HUD 与视角"), 4483362458)
HudTab:CreateSection(T("HUD（默认关闭）"))

HudTab:CreateToggle({
    Name = T("FPS 显示"),
    CurrentValue = S.hudFps,
    Flag = "hudFps",
    Callback = function(v) S.hudFps = v end,
})

HudTab:CreateToggle({
    Name = T("Ping 显示"),
    CurrentValue = S.hudPing,
    Flag = "hudPing",
    Callback = function(v) S.hudPing = v end,
})

HudTab:CreateToggle({
    Name = T("速度表 HUD"),
    CurrentValue = S.hudSpeed,
    Flag = "hudSpeed",
    Callback = function(v) S.hudSpeed = v end,
})

HudTab:CreateToggle({
    Name = T("坐标 HUD"),
    CurrentValue = S.hudCoords,
    Flag = "hudCoords",
    Callback = function(v) S.hudCoords = v end,
})

HudTab:CreateToggle({
    Name = T("玩家数 HUD"),
    CurrentValue = S.hudPlayers,
    Flag = "hudPlayers",
    Callback = function(v) S.hudPlayers = v end,
})

HudTab:CreateSection(T("视角"))

HudTab:CreateToggle({
    Name = T("Freecam 自由视角"),
    CurrentValue = S.freecam,
    Flag = "freecam",
    Callback = function(v)
        if v and S.spectate then setSpectate(false) end
        S.freecam = v
        setFreecam(v)
    end,
})

HudTab:CreateToggle({
    Name = T("观战目标玩家"),
    CurrentValue = S.spectate,
    Flag = "spectate",
    Callback = function(v)
        if v then
            setSpectate(true)
        else
            setSpectate(false)
        end
    end,
})

HudTab:CreateToggle({
    Name = T("自动跟随目标"),
    CurrentValue = S.autoFollow,
    Flag = "autoFollow",
    Callback = function(v) S.autoFollow = v end,
})

HudTab:CreateToggle({
    Name = T("Anti-Ragdoll（防倒地）"),
    CurrentValue = S.antiRagdoll,
    Flag = "antiRagdoll",
    Callback = function(v)
        S.antiRagdoll = v
        setAntiRagdoll(v)
    end,
})

HudTab:CreateParagraph({
    Title = T("目标玩家名"),
    Content = T("观战 / 自动跟随使用「移动」页的“目标玩家名”，先输入完整用户名再开启。"),
})

HudTab:CreateSection(T("坐标与传送"))

local coordText = "0, 0, 0"
HudTab:CreateInput({
    Name = T("目标坐标（X,Y,Z）"),
    Placeholder = "例如 120,30,-45",
    CurrentValue = "0, 0, 0",
    Flag = "coordInput",
    Callback = function(text) coordText = text end,
})

HudTab:CreateButton({
    Name = T("传送到坐标"),
    Callback = function() teleportCoords(coordText) end,
})

HudTab:CreateButton({
    Name = T("传送到鼠标位置"),
    Callback = function() teleportMouse() end,
})

HudTab:CreateButton({
    Name = T("立即重生"),
    Callback = function() respawnCharacter() end,
})

local FarmTab = Window:CreateTab(T("农场"), 4483362458)
FarmTab:CreateSection(T("资源与产业"))

FarmTab:CreateToggle({
    Name = T("Auto Farm（油桶/补给箱）"),
    CurrentValue = S.autoFarm,
    Flag = "autoFarm",
    Callback = function(v) S.autoFarm = v end,
})

FarmTab:CreateButton({
    Name = T("重置农场记录"),
    Callback = function()
        farmVisited = {}
        notify("Auto Farm", "已清空已访问点位。")
    end,
})

FarmTab:CreateToggle({
    Name = T("Auto Collect（自动收钱）"),
    CurrentValue = S.autoCollect,
    Flag = "autoCollect",
    Callback = function(v) S.autoCollect = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Build（自动建造）"),
    CurrentValue = S.autoBuild,
    Flag = "autoBuild",
    Callback = function(v) S.autoBuild = v end,
})

FarmTab:CreateSlider({
    Name = T("Auto Build 等待"),
    Range = {1, 15},
    Increment = 1,
    Suffix = " s",
    CurrentValue = S.buildDelay or 5,
    Flag = "buildDelay",
    Callback = function(v) S.buildDelay = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Buy（自动购买按钮）"),
    CurrentValue = S.autoBuy,
    Flag = "autoBuy",
    Callback = function(v) S.autoBuy = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Pick（自动穿甲/拾取武器）"),
    CurrentValue = S.autoPick,
    Flag = "autoPick",
    Callback = function(v) S.autoPick = v end,
})

FarmTab:CreateDropdown({
    Name = T("护甲档位"),
    Options = {"Level 1 Armor", "Level 2 Armor", "Level 3 Armor", "Level 4 Armor", T("轻型护甲"), T("中型护甲"), T("重型护甲"), T("特种护甲")},
    CurrentOption = {T(S.armorTier or "Level 4 Armor")},
    Flag = "armor",
    Callback = function(opt)
        local v = type(opt) == "table" and opt[1] or opt
        local raw = {"Level 1 Armor", "Level 2 Armor", "Level 3 Armor", "Level 4 Armor", "轻型护甲", "中型护甲", "重型护甲", "特种护甲"}
        local value = S.armorTier
        for _, item in ipairs(raw) do
            if v == item or v == T(item) then value = item break end
        end
        S.armorTier = value or S.armorTier
    end,
})

FarmTab:CreateToggle({
    Name = T("Auto Capture（自动占点）"),
    CurrentValue = S.autoCapture,
    Flag = "autoCapture",
    Callback = function(v) S.autoCapture = v end,
})

FarmTab:CreateButton({
    Name = T("一键补给并返回"),
    Callback = function() supplyAndReturn() end,
})

FarmTab:CreateSection(T("2026 主流新增（Blackhawk / MLoader）"))

FarmTab:CreateToggle({
    Name = T("Auto Farm Drones（自动打无人机）"),
    CurrentValue = S.autoDrones,
    Flag = "autoDrones",
    Callback = function(v) S.autoDrones = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Open Doors（自动开门）"),
    CurrentValue = S.autoOpenDoors,
    Flag = "autoOpenDoors",
    Callback = function(v) S.autoOpenDoors = v end,
})

FarmTab:CreateButton({
    Name = T("Delete Doors and Gates（删除门/闸门）"),
    Callback = function() deleteDoorsAndGates() end,
})

FarmTab:CreateSection(T("农场进阶 [S10]+[S11]"))

FarmTab:CreateDropdown({
    Name = T("Auto Farm 资源过滤"),
    Options = {T("全部"), T("油桶"), T("补给箱")},
    CurrentOption = {T(S.farmFilter or "全部")},
    Flag = "farmFilter",
    Callback = function(opt)
        local v = type(opt) == "table" and opt[1] or opt
        local value = "全部"
        for _, raw in ipairs({"全部", "油桶", "补给箱"}) do
            if v == raw or v == T(raw) then value = raw break end
        end
        S.farmFilter = value
    end,
})

FarmTab:CreateToggle({
    Name = T("Auto Gradient（按价格买梯度）"),
    CurrentValue = S.autoGradient,
    Flag = "autoGradient",
    Callback = function(v) S.autoGradient = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Rebirth（现金达标自动重生）"),
    CurrentValue = S.autoRebirth,
    Flag = "autoRebirth",
    Callback = function(v) S.autoRebirth = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Heal（低血自动治疗）"),
    CurrentValue = S.autoHeal,
    Flag = "autoHeal",
    Callback = function(v) S.autoHeal = v end,
})

FarmTab:CreateSlider({
    Name = T("Auto Heal 触发血线"),
    Range = {10, 90},
    Increment = 5,
    Suffix = "%",
    CurrentValue = S.healThreshold or 50,
    Flag = "healThreshold",
    Callback = function(v) S.healThreshold = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Repair（基地墙低血自动修）"),
    CurrentValue = S.autoRepair,
    Flag = "autoRepair",
    Callback = function(v) S.autoRepair = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Steal Crate（偷箱并卖箱）"),
    CurrentValue = S.autoCrate,
    Flag = "autoCrate",
    Callback = function(v) S.autoCrate = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Daily（自动领每日）"),
    CurrentValue = S.autoDaily,
    Flag = "autoDaily",
    Callback = function(v) S.autoDaily = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Quest（自动领任务/奖励）"),
    CurrentValue = S.autoQuest,
    Flag = "autoQuest",
    Callback = function(v) S.autoQuest = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Spin（自动转盘）"),
    CurrentValue = S.autoSpin,
    Flag = "autoSpin",
    Callback = function(v) S.autoSpin = v end,
})

FarmTab:CreateToggle({
    Name = T("Auto Upgrade（自动点升级）"),
    CurrentValue = S.autoUpgrade,
    Flag = "autoUpgrade",
    Callback = function(v) S.autoUpgrade = v end,
})

local MoveTab = Window:CreateTab(T("移动"), 4483362458)
MoveTab:CreateSection(T("角色"))

MoveTab:CreateToggle({
    Name = T("WalkSpeed"),
    CurrentValue = S.walkEnabled,
    Flag = "walk",
    Callback = function(v) S.walkEnabled = v end,
})

MoveTab:CreateSlider({
    Name = T("WalkSpeed 数值"),
    Range = {0, 100},
    Increment = 1,
    Suffix = " studs/s",
    CurrentValue = S.walkValue or 16,
    Flag = "walkValue",
    Callback = function(v) S.walkValue = v end,
})

MoveTab:CreateToggle({
    Name = T("JumpHeight"),
    CurrentValue = S.jumpEnabled,
    Flag = "jump",
    Callback = function(v) S.jumpEnabled = v end,
})

MoveTab:CreateSlider({
    Name = T("JumpHeight 数值"),
    Range = {0, 100},
    Increment = 1,
    CurrentValue = S.jumpValue or 50,
    Flag = "jumpValue",
    Callback = function(v) S.jumpValue = v end,
})

MoveTab:CreateSection(T("位移"))

MoveTab:CreateToggle({
    Name = T("Fly（WASD 飞行）"),
    CurrentValue = S.fly,
    Flag = "fly",
    Callback = function(v)
        S.fly = v
        if not v then clearFly() end
    end,
})

MoveTab:CreateSlider({
    Name = T("Fly 速度"),
    Range = {16, 200},
    Increment = 1,
    Suffix = " studs/s",
    CurrentValue = S.flySpeed or 70,
    Flag = "flySpeed",
    Callback = function(v) S.flySpeed = v end,
})

MoveTab:CreateToggle({
    Name = T("Noclip（穿墙）"),
    CurrentValue = S.noclip,
    Flag = "noclip",
    Callback = function(v) S.noclip = v end,
})

MoveTab:CreateInput({
    Name = T("目标玩家名"),
    Placeholder = "输入完整用户名",
    CurrentValue = "",
    Flag = "target",
    Callback = function(text) selectedTarget = text end,
})

MoveTab:CreateButton({
    Name = T("传送到目标身后"),
    Callback = function() teleportBehind(selectedTarget) end,
})

MoveTab:CreateButton({
    Name = T("瞬移回基地"),
    Callback = function() teleportBase() end,
})

MoveTab:CreateSection(T("2026 主流新增（Kazz / DevDesert / BSMT）"))

MoveTab:CreateToggle({
    Name = T("Bhop（自动连跳）"),
    CurrentValue = S.bhop,
    Flag = "bhop",
    Callback = function(v) S.bhop = v end,
})

MoveTab:CreateToggle({
    Name = T("Vehicle Speed（载具加速）"),
    CurrentValue = S.vehSpeed,
    Flag = "vehSpeed",
    Callback = function(v) S.vehSpeed = v end,
})

MoveTab:CreateSlider({
    Name = T("载具速度"),
    Range = {50, 500},
    Increment = 10,
    Suffix = " studs/s",
    CurrentValue = S.vehSpeedValue or 150,
    Flag = "vehSpeedValue",
    Callback = function(v) S.vehSpeedValue = v end,
})

MoveTab:CreateToggle({
    Name = T("Vehicle Fly（载具飞行）"),
    CurrentValue = S.vehFly,
    Flag = "vehFly",
    Callback = function(v) S.vehFly = v end,
})

MoveTab:CreateToggle({
    Name = T("Anti-Aim（随机朝向）"),
    CurrentValue = S.antiAim,
    Flag = "antiAim",
    Callback = function(v) S.antiAim = v end,
})

MoveTab:CreateToggle({
    Name = T("AutoEquip（空手自动持枪）"),
    CurrentValue = S.autoEquip,
    Flag = "autoEquip",
    Callback = function(v) S.autoEquip = v end,
})

MoveTab:CreateSection(T("移动进阶 [S9]"))

MoveTab:CreateToggle({
    Name = T("Infinite Stamina（无限体力）"),
    CurrentValue = S.infStamina,
    Flag = "infStamina",
    Callback = function(v) S.infStamina = v end,
})

MoveTab:CreateToggle({
    Name = T("No Oxygen Drain（水下氧气不减）"),
    CurrentValue = S.noOxygen,
    Flag = "noOxygen",
    Callback = function(v) S.noOxygen = v end,
})

MoveTab:CreateToggle({
    Name = T("No Fall Damage（落地回血）"),
    CurrentValue = S.noFall,
    Flag = "noFall",
    Callback = function(v) S.noFall = v end,
})

MoveTab:CreateToggle({
    Name = T("Shoot While Sprinting（冲刺保持持枪）"),
    CurrentValue = S.sprintGun,
    Flag = "sprintGun",
    Callback = function(v) S.sprintGun = v end,
})

MoveTab:CreateToggle({
    Name = T("Infinite Jump（无限跳）"),
    CurrentValue = S.infJump,
    Flag = "infJump",
    Callback = function(v) S.infJump = v end,
})

MoveTab:CreateToggle({
    Name = T("Anti-Fling（防甩飞）"),
    CurrentValue = S.antiFling,
    Flag = "antiFling",
    Callback = function(v) S.antiFling = v end,
})

MoveTab:CreateToggle({
    Name = T("Freeze（冻结自身）"),
    CurrentValue = S.freeze,
    Flag = "freeze",
    Callback = function(v) S.freeze = v end,
})

MoveTab:CreateSection(T("传送扩展"))

MoveTab:CreateButton({
    Name = T("传送到占领点"),
    Callback = function() teleportCapture() end,
})

MoveTab:CreateButton({
    Name = T("传送到随机箱子"),
    Callback = function() teleportCrate() end,
})

MoveTab:CreateButton({
    Name = T("保存当前位置为路径点"),
    Callback = function() saveWaypoint() end,
})

MoveTab:CreateButton({
    Name = T("传回已保存路径点"),
    Callback = function() loadWaypoint() end,
})

MoveTab:CreateButton({
    Name = T("加入自瞄白名单"),
    Callback = function() addWhitelist(selectedTarget) end,
})

MoveTab:CreateButton({
    Name = T("移出自瞄白名单"),
    Callback = function() removeWhitelist(selectedTarget) end,
})

local MiscTab = Window:CreateTab(T("其他"), 4483362458)
MiscTab:CreateSection(T("语言 / Language"))

MiscTab:CreateDropdown({
    Name = T("界面语言"),
    Options = {"简体中文", "English", "繁體中文", "日本語", "Русский", "Español"},
    CurrentOption = {({zh = "简体中文", en = "English", tw = "繁體中文", ja = "日本語", ru = "Русский", es = "Español"})[LANG] or "简体中文"},
    Flag = "uiLang",
    Callback = function(opt)
        local v = type(opt) == "table" and opt[1] or opt
        local map = {["简体中文"] = "zh", ["English"] = "en", ["繁體中文"] = "tw", ["日本語"] = "ja", ["Русский"] = "ru", ["Español"] = "es"}
        local code = map[v] or "zh"
        if code ~= LANG then
            LANG = code
            saveLang(code)
            if rebuildUI then pcall(rebuildUI) end
        end
    end,
})

MiscTab:CreateSlider({
    Name = T("界面字号"),
    Range = {0.7, 1.8},
    Increment = 0.05,
    Suffix = "x",
    CurrentValue = S.uiScale or 1,
    Flag = "uiScale",
    Callback = function(v)
        S.uiScale = v
        if wmText then wmText.Size = uiSize(14) end
        for _, o in ipairs({hudFps, hudPing, hudSpeed, hudCoords, hudPlayers}) do
            if o then o.Size = uiSize(13) end
        end
    end,
})
MiscTab:CreateSection(T("性能与辅助"))

MiscTab:CreateToggle({
    Name = T("低画质模式（不可逆）"),
    CurrentValue = S.lowGraphic,
    Flag = "lowGraphic",
    Callback = function(v)
        S.lowGraphic = v
        if v then applyLowGraphic() end
    end,
})

MiscTab:CreateButton({
    Name = T("清理脚本缓存"),
    Callback = function()
        local before = collectgarbage("count")
        collectgarbage("collect")
        notify("缓存", string.format("已释放 %.1f KB", before - collectgarbage("count")))
    end,
})

MiscTab:CreateButton({
    Name = T("治疗最近盟友（按 E）"),
    Callback = function() helpAlly() end,
})

MiscTab:CreateButton({
    Name = T("维修基地（按 R）"),
    Callback = function() repairBase() end,
})

MiscTab:CreateButton({
    Name = T("运行环境自检"),
    Callback = function() runDiagnostics() end,
})

MiscTab:CreateToggle({
    Name = T("Anti-AFK（防挂机踢出）"),
    CurrentValue = S.antiAfk,
    Flag = "antiAfk",
    Callback = function(v)
        S.antiAfk = v
        setAntiAfk(v)
    end,
})

MiscTab:CreateButton({
    Name = T("重进当前服务器"),
    Callback = function() rejoinServer() end,
})

MiscTab:CreateButton({
    Name = T("服务器跳转（找有空位的服）"),
    Callback = function() serverHop() end,
})

MiscTab:CreateSection(T("通用工具"))

MiscTab:CreateToggle({
    Name = T("防坠落虚空"),
    CurrentValue = S.antiVoid,
    Flag = "antiVoid",
    Callback = function(v) S.antiVoid = v end,
})

MiscTab:CreateToggle({
    Name = T("Ctrl + 点击传送"),
    CurrentValue = S.clickTp,
    Flag = "clickTp",
    Callback = function(v) S.clickTp = v end,
})

MiscTab:CreateSection(T("娱乐 / 世界"))

MiscTab:CreateToggle({
    Name = T("玩家加入/离开通知"),
    CurrentValue = S.joinNotify,
    Flag = "joinNotify",
    Callback = function(v) S.joinNotify = v end,
})

MiscTab:CreateToggle({
    Name = T("Keep Gun In Water（水中保持持枪）"),
    CurrentValue = S.keepGunWater,
    Flag = "keepGunWater",
    Callback = function(v) S.keepGunWater = v end,
})

MiscTab:CreateToggle({
    Name = T("Auto Sell（自动卖物品）"),
    CurrentValue = S.autoSell,
    Flag = "autoSell",
    Callback = function(v) S.autoSell = v end,
})

MiscTab:CreateToggle({
    Name = T("重力控制"),
    CurrentValue = S.gravityOn,
    Flag = "gravityOn",
    Callback = function(v)
        S.gravityOn = v
        applyGravity()
    end,
})

MiscTab:CreateSlider({
    Name = T("重力倍数"),
    Range = {0.1, 3},
    Increment = 0.1,
    Suffix = " x",
    CurrentValue = S.gravityScale or 1,
    Flag = "gravityScale",
    Callback = function(v)
        S.gravityScale = v
        applyGravity()
    end,
})

MiscTab:CreateToggle({
    Name = T("时间控制"),
    CurrentValue = S.timeOn,
    Flag = "timeOn",
    Callback = function(v)
        S.timeOn = v
        applyClock()
    end,
})

MiscTab:CreateSlider({
    Name = T("ClockTime"),
    Range = {0, 24},
    Increment = 0.5,
    Suffix = " h",
    CurrentValue = S.clockTime or 14,
    Flag = "clockTime",
    Callback = function(v)
        S.clockTime = v
        applyClock()
    end,
})

MiscTab:CreateButton({
    Name = T("播放舞蹈动作"),
    Callback = function() playDance() end,
})

MiscTab:CreateSection(T("热键"))

MiscTab:CreateParagraph({
    Title = T("快捷键（不占用聊天输入）"),
    Content = T("RightShift = Aimbot ｜ X = ESP ｜ F = Fly ｜ G = 防虚空 ｜ V = Silent Aim"),
})

MiscTab:CreateSection(T("危险区"))

MiscTab:CreateButton({
    Name = T("卸载脚本并还原状态"),
    Callback = function()
        S.aimbot = false
        S.silent = false
        S.esp = false
        S.espDraw = false
        S.espVehicles = false
        S.espCrates = false
        S.hitboxOn = false
        S.headHitbox = false
        S.fly = false
        S.noclip = false
        S.autoFarm = false
        S.autoCollect = false
        S.autoBuild = false
        S.autoBuy = false
        S.autoPick = false
        S.autoCapture = false
        S.autoRebirth = false
        S.autoHeal = false
        S.autoRepair = false
        S.autoGradient = false
        S.autoCrate = false
        S.autoDaily = false
        S.aura = false
        S.rpgAuto = false
        S.rpgAutoFire = false
        S.rpgVehicles = false
        S.rpgInstant = false
        S.rocketAim = false
        S.triggerBot = false
        S.rapidFire = false
        S.noRecoil = false
        S.noSpread = false
        S.noSway = false
        S.noDrop = false
        S.instantBullets = false
        for v, o in pairs(gunSaved) do
            pcall(function() v.Value = o.base end)
        end
        gunSaved = {}
        S.infJump = false
        S.antiFling = false
        S.freeze = false
        S.antiAfk = false
        S.infStamina = false
        S.noOxygen = false
        S.noFall = false
        S.sprintGun = false
        S.freecam = false
        S.spectate = false
        S.autoFollow = false
        S.antiRagdoll = false
        S.autoQuest = false
        S.autoSpin = false
        S.autoUpgrade = false
        S.hudFps = false
        S.hudPing = false
        S.hudSpeed = false
        S.hudCoords = false
        S.hudPlayers = false
        S.skeletonEsp = false
        S.hitLogs = false
        S.joinNotify = false
        S.keepGunWater = false
        S.autoSell = false
        S.gravityOn = false
        S.timeOn = false
        S.fullbright = false
        S.camFovOn = false
        S.skipFriends = false
        S.silentExtend = false
        S.autoFlares = false
        S.weaponEsp = false
        S.espBoxFill = false
        S.espHealthText = false
        S.offScreenArrow = false
        S.autoDrones = false
        S.autoOpenDoors = false
        S.antiVoid = false
        S.clickTp = false
        S.bhop = false
        S.vehSpeed = false
        S.vehFly = false
        S.antiAim = false
        S.autoEquip = false
        S.espHasGun = false
        S.npcEsp = false
        clearVehicleBoost()
        for _, h in pairs(npcHighlights) do pcall(function() h:Destroy() end) end
        npcHighlights = {}
        for _, h in pairs(weaponHighlights) do pcall(function() h:Destroy() end) end
        weaponHighlights = {}
        if arrowObj then pcall(function() arrowObj:Remove() end) end
        clearFly()
        setFreecam(false)
        setSpectate(false)
        setAntiRagdoll(false)
        restoreWalkJump()
        restoreCamFov()
        refillNamedValue(staminaSaved, {"stamina", "energy"}, false)
        refillNamedValue(oxygenSaved, {"oxygen", "air"}, false)
        applyGravity()
        applyClock()
        setFullbright(false)
        setAntiAfk(false)
        for _, h in pairs(espMap) do pcall(function() h:Destroy() end) end
        espMap = {}
        for p, o in pairs(hitboxSaved) do
            if p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
                pcall(function()
                    local hrp = p.Character.HumanoidRootPart
                    hrp.Size = o.Size
                    hrp.Color = o.Color
                    hrp.Transparency = o.Transparency
                end)
            end
        end
        hitboxSaved = {}
        for p, o in pairs(headBoxSaved) do
            if p.Character and p.Character:FindFirstChild("Head") then
                pcall(function()
                    local head = p.Character.Head
                    head.Size = o.Size
                    head.Color = o.Color
                    head.Material = o.Material
                    head.Transparency = o.Transparency
                    head.CanQuery = o.CanQuery
                end)
            end
        end
        headBoxSaved = {}
        unloadScript()
    end,
})

local MusicTab = Window:CreateTab(T("音乐"), 4483362458)
MusicTab:CreateSection(T("音乐库"))

MusicTab:CreateDropdown({
    Name = T("音乐库"),
    Options = (function()
        local list = {T("全部曲目")}
        for _, libName in ipairs(Music.libOrder) do
            list[#list + 1] = T(libName)
        end
        return list
    end)(),
    CurrentOption = {T("全部曲目")},
    Callback = function(opt)
        local v = type(opt) == "table" and opt[1] or opt
        local target = (v == T("全部曲目")) and "全部" or v
        for _, libName in ipairs(Music.libOrder) do
            if v == T(libName) or v == libName then target = libName break end
        end
        if Music.setLibrary(target) then
            notify("Music", T("已切换音乐库") .. ": " .. tostring(v))
        end
    end,
})

MusicTab:CreateSection(T("播放器"))

local musicPara = MusicTab:CreateParagraph({
    Title = T("正在播放"),
    Content = T("未播放"),
})

Music.setRefresh(function()
    if musicPara and musicPara.Set then
        local text
        if Music.state.current then
            text = tostring(Music.state.current.name) .. "  |  ID " .. tostring(Music.state.current.id)
        else
            text = T("未播放")
        end
        if Music.state.playing then text = text .. "   >" end
        pcall(function() musicPara:Set({Title = T("正在播放"), Content = text}) end)
    end
end)

MusicTab:CreateButton({Name = T("播放 / 暂停"), Callback = function() Music.toggle() end})
MusicTab:CreateButton({Name = T("上一首"), Callback = function() Music.prev() end})
MusicTab:CreateButton({Name = T("下一首"), Callback = function() Music.next() end})
MusicTab:CreateButton({Name = T("停止"), Callback = function() Music.stop() end})

MusicTab:CreateSlider({
    Name = T("音量"),
    Range = {0, 100},
    Increment = 1,
    Suffix = "%",
    CurrentValue = math.floor(Music.state.volume * 100),
    Callback = function(v) Music.setVolume(v / 100) end,
})

MusicTab:CreateToggle({
    Name = T("单曲循环"),
    CurrentValue = Music.state.loopOne,
    Callback = function(v)
        Music.state.loopOne = v
        pcall(function() Music.sound.Looped = v end)
    end,
})

MusicTab:CreateToggle({
    Name = T("随机播放"),
    CurrentValue = Music.state.shuffle,
    Callback = function(v) Music.state.shuffle = v end,
})

MusicTab:CreateSection(T("自定义"))

local customMusicId = ""
MusicTab:CreateInput({
    Name = T("自定义音频 ID"),
    PlaceholderText = "rbxassetid",
    RemoveTextAfterFocusLost = false,
    Callback = function(text) customMusicId = text end,
})

MusicTab:CreateButton({
    Name = T("播放该 ID"),
    Callback = function()
        if Music.playCustom(customMusicId) then
            notify("Music", T("正在播放"))
        else
            notify("Music", T("请输入音频 ID"))
        end
    end,
})

MusicTab:CreateSection(T("搜索歌曲"))

local searchKeyword = ""
MusicTab:CreateInput({
    Name = T("输入歌名或歌手"),
    PlaceholderText = "Jay Chou / 周杰伦",
    RemoveTextAfterFocusLost = false,
    Callback = function(text) searchKeyword = text end,
})

MusicTab:CreateButton({
    Name = T("搜索并播放"),
    Callback = function()
        local n = Music.searchAndPlay(searchKeyword)
        if n > 0 then
            notify("Music", T("已找到") .. " " .. tostring(n))
        else
            notify("Music", T("未找到公开音频"))
        end
    end,
})

MusicTab:CreateSection(T("歌单导入"))

MusicTab:CreateParagraph({
    Title = T("歌单导入"),
    Content = T("支持网易云歌单/歌曲链接、QQ/酷狗/汽水单曲页，或直接粘贴“歌名 - 歌手”，逗号或换行分隔。"),
})

local importText = ""
MusicTab:CreateInput({
    Name = T("歌单链接或歌名列表"),
    PlaceholderText = "https://music.163.com/playlist?id=...",
    RemoveTextAfterFocusLost = false,
    Callback = function(text) importText = text end,
})

MusicTab:CreateButton({
    Name = T("导入并匹配"),
    Callback = function()
        local text = importText
        task.spawn(function()
            local ok, matched, total = pcall(function() return Music.importPlaylist(text) end)
            if ok and matched and matched > 0 then
                notify("Music", T("匹配完成") .. " " .. tostring(matched) .. "/" .. tostring(total))
            else
                notify("Music", T("未匹配到公开音频"))
            end
        end)
    end,
})

MusicTab:CreateButton({
    Name = T("从剪贴板导入"),
    Callback = function()
        local text = ""
        pcall(function()
            if getclipboard then text = getclipboard() end
        end)
        if text == "" then
            notify("Music", T("剪贴板为空"))
            return
        end
        task.spawn(function()
            local ok, matched, total = pcall(function() return Music.importPlaylist(text) end)
            if ok and matched and matched > 0 then
                notify("Music", T("匹配完成") .. " " .. tostring(matched) .. "/" .. tostring(total))
            else
                notify("Music", T("未匹配到公开音频"))
            end
        end)
    end,
})

MusicTab:CreateSection(T("在线歌单"))

MusicTab:CreateParagraph({
    Title = T("在线歌单地址"),
    Content = Music.remoteUrl() ~= "" and Music.remoteUrl() or T("未配置歌单地址"),
})

MusicTab:CreateButton({
    Name = T("更新在线歌单"),
    Callback = function()
        local ok, msg = Music.updateOnline()
        notify("Music", tostring(msg or ""))
    end,
})

MusicTab:CreateButton({
    Name = T("恢复内置歌单"),
    Callback = function()
        Music.state.playlist = {}
        for _, item in ipairs(Music.builtin) do
            Music.state.playlist[#Music.state.playlist + 1] = {name = item.name, id = item.id}
        end
        Music.state.index = 0
        Music.state.current = nil
        Music.stop()
        Music.cacheSave()
        notify("Music", T("已恢复内置歌单"))
    end,
})

end

rebuildUI = function()
    if rebuilding then return end
    rebuilding = true
    pcall(function() Rayfield:Destroy() end)
    local attempts = 0
    local function attempt()
        if not ScriptAlive then
            rebuilding = false
            return
        end
        attempts = attempts + 1
        local ok, lib = pcall(loadRayfield)
        if ok and type(lib) == "table" then
            Rayfield = lib
            local built = pcall(buildUI)
            if built then
                rebuilding = false
                notify("Language / 语言", "已切换，界面已重建，运行状态保持。 Language switched; state preserved.")
                return
            end
        end
        if attempts < 3 then
            task.delay(1.5, attempt)
        else
            rebuilding = false
            print("[WT Merge] UI rebuild failed after language switch.")
        end
    end
    attempt()
end

buildUI()

if getgenv then
    pcall(function() getgenv().WT_Merge_Unload = unloadScript end)
end

notify("War Tycoon Merge v3.0", "Loaded / 已加载：ACS 静默瞄准、RPG 全家桶、即时命中、NPC/载具识别、通用工具、6 语言、音乐播放器。")
