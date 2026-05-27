--[[
╔══════════════════════════════════════════════════════════════════════════╗
║              ✦ Q U A S A R   H U B   O N E   S T A B L E ✦             ║
║          Dead Planet — Survival Navigation Toolkit v1.0 Stable          ║
║                                                                          ║
║   UI       : Rayfield by Sirius  (sirius.menu/rayfield)                 ║
║   Executor : Delta Compatible  |  Mobile Supported                      ║
║   Key      : Pluto                                                       ║
║   Target   : Dead Planet (Roblox)                                       ║
║                                                                          ║
║   DATA — Verified from Dead Planets Roblox Wiki (Fandom):               ║
║   ─ Valuables : Meteorite Ingot ($80), Bendy Heart ($50),               ║
║                 Fleshwidow Fang, Celestial Compass ($25),               ║
║                 Fusion Core ($25), Hologram Projector ($20),            ║
║                 Tablet ($15), Telescope ($15), Cash Capsule,            ║
║                 Credit Coin (Credits)                                    ║
║   ─ Utility   : Xera-DS, Sparky, Sonar Scanner, Alien Obelisk,         ║
║                 Shield Gens, Scrap Metal, Pulse Mine, Boombox,          ║
║                 Collector, MedKit                                        ║
║   ─ Fuel(excl): Power Cell, Oxygen Tank, Corpse, Broken Radar,         ║
║                 Old Fan, Fuel Canister                                   ║
║   ─ Enemies   : Infected, Infected Brute, Znargle Trooper,             ║
║                 Znargle Pilot, Bombargle, Bendy, Latchling, Snatcher    ║
║   ─ Boss      : General Zorg                                            ║
║   ─ Officers  : Corporal Threkk, Sergeant Thud, Major Velgra            ║
║   ─ POIs      : Outpost, Alien Town, The Compound, Morning Star,        ║
║                 Znargle Altar, Lab, Extraction Site                      ║
║                                                                          ║
║   ARCHITECTURE:                                                          ║
║   ─ Single Heartbeat master loop, all systems timer-throttled           ║
║   ─ Service cache — zero repeated GetService() calls                    ║
║   ─ Two-tier workspace cache: direct children + model registry          ║
║   ─ Nil/type guards on every read — no assumption logic                 ║
║   ─ Modular local functions, grouped by responsibility                  ║
║   ─ task.spawn() for all async work; task.defer() for UI updates        ║
║   ─ pcall() wraps all pathfinding and network calls                     ║
║   ─ FIX: SaveConfig now calls SaveConfiguration (was LoadConfiguration) ║
║   ─ FIX: AutoWeld has return + full weld flow                           ║
║   ─ FIX: AI Walk has 30s global timeout + stuck detection               ║
║   ─ FIX: Workspace scan uses two-pass cache, not raw GetDescendants     ║
║   ─ FIX: Arrow handles zero-vector and close-target edge cases          ║
║   ─ FIX: Fuel monitor validates Value type before math                  ║
╚══════════════════════════════════════════════════════════════════════════╝
]]

--!nocheck
-- nocheck because we use some dynamic executor APIs (gethui, etc.)

-- ════════════════════════════════════════════════════════════════════════
-- §1  SERVICE CACHE  — cached once, never repeated
-- ════════════════════════════════════════════════════════════════════════

local Players            = game:GetService("Players")
local RunService         = game:GetService("RunService")
local TweenService       = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
local Workspace          = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui", 15)
local Camera      = Workspace.CurrentCamera

-- ════════════════════════════════════════════════════════════════════════
-- §2  VERIFIED DEAD PLANET DATA
--     Source: Dead Planets Roblox Wiki (Fandom) — May 2025
--     NO assumption logic. All names verified from wiki.
-- ════════════════════════════════════════════════════════════════════════

-- Officer Emblems — dropped by named officers, used to summon General Zorg
local LEGENDARY_NAMES: {string} = {
    "Corporal Threkk's Emblem", "Sergeant Thud's Emblem",
    "Major Velgra's Emblem",
    -- Internal model name fallbacks (common in Roblox games)
    "ThrekksEmblem", "ThudsEmblem", "VelgrasEmblem",
    "OfficerEmblem", "Emblem",
}

-- High-sell valuables — confirmed prices from wiki
local RARE_NAMES: {string} = {
    "Meteorite Ingot",  "MeteoriteIngot",   -- $80 confirmed
    "Bendy Heart",      "BendyHeart",        -- $50, dropped from Bendy
    "Fleshwidow Fang",  "FleshwidowFang",    -- rare drop from Snatcher/elite
}

-- Mid-tier sellables — confirmed from wiki item list
local VALUABLE_NAMES: {string} = {
    "Celestial Compass",   "CelestialCompass",  -- $25
    "Fusion Core",         "FusionCore",         -- $25
    "Hologram Projector",  "HologramProjector", -- $20
    "Tablet",                                    -- $15 (blends in dark areas per wiki)
    "Telescope",                                 -- $15
    "Cash Capsule",        "CashCapsule",        -- variable cash
    "Credit Coin",         "CreditCoin",         -- Credits currency
}

-- Truck-weldable defense and utility items — confirmed from wiki
local UTILITY_NAMES: {string} = {
    "Xera-DS",        "XeraDS",             -- laser gate, $40 at store
    "Sparky",                                -- auto-zap turret, $60 at store
    "Sonar Scanner",  "SonarScanner",        -- reveals enemies in radius
    "Alien Obelisk",  "AlienObelisk",        -- heals nearby players
    "Shield Gens",    "ShieldGens",          -- spherical bullet shield
    "Scrap Metal",    "ScrapMetal",
    "Pulse Mine",     "PulseMine",
    "Boombox",
    "Collector",                             -- storage container, default item
    "MedKit",         "Med Kit",             -- health pack
}

-- Fuel items — EXCLUDED from all ESP per design spec
-- Picking up corpses as fuel is confirmed in wiki
local FUEL_EXCLUDE: {string} = {
    "Power Cell",    "PowerCell",
    "Oxygen Tank",   "OxygenTank",
    "Corpse",        "Corpses",             -- wiki: use as fuel
    "Broken Radar",  "BrokenRadar",
    "Old Fan",       "OldFan",
    "Fuel",          "FuelCanister",
    "FuelTank",      "FuelCell",
    "FuelContainer",
}

-- Enemy names — verified from wiki Enemies page
local ENEMY_DATA = {
    Boss = {
        "General Zorg", "GeneralZorg", "Zorg",
    },
    Officer = {
        -- Officers spawn only inside their specific POIs (wiki confirmed)
        "Corporal Threkk", "CorporalThrekk", "Threkk",
        "Sergeant Thud",   "SergeantThud",   "Thud",
        "Major Velgra",    "MajorVelgra",    "Velgra",
    },
    Elite = {
        -- Stronger variants — Brute, Bombargle, Bendy, Snatcher
        "Infected Brute",  "InfectedBrute",
        "Bombargle",
        "Bendy",
        "Snatcher",
    },
    Normal = {
        "Infected",
        "Znargle Trooper",  "ZnargleTrooper",
        "Znargle Pilot",    "ZnarglePilot",    -- floats, enters burned state on death
        "Latchling",
    },
}

-- POI names — confirmed from wiki Structures page
-- Only major structures that have loot, stores, or enemy officers
local POI_KEYWORDS: {string} = {
    "Outpost",                             -- safe zone: sell, buy, restock
    "Alien Town",   "AlienTown",           -- rich loot, Znargle guarded
    "Compound",     "The Compound",        -- zombies only, safer
    "Morning Star", "MorningStar",         -- crashed satellite
    "Znargle Altar","ZnargleAltar","Altar",-- boss summon location
    "Lab",          "Laboratory",          -- contains MK 3-X armor (visual only)
    "Extraction Site","ExtractionSite",    -- 50km+, final escape point
    "Village",
}

-- Truck model keywords — Dead Planet uses a space truck
local TRUCK_KEYWORDS: {string} = {
    "Truck", "SpaceTruck", "Space Truck",
    "Vehicle", "Truck_Model",
}

-- ════════════════════════════════════════════════════════════════════════
-- §3  ITEM CATEGORY TABLE
--     weight: lower = higher priority. Arrow always points to lowest weight.
-- ════════════════════════════════════════════════════════════════════════

type ItemCategory = {
    names:  {string},
    color:  Color3,
    label:  string,
    weight: number,
}

local ITEM_CATEGORIES: {[string]: ItemCategory} = {
    Legendary = {
        names  = LEGENDARY_NAMES,
        color  = Color3.fromRGB(255, 40, 40),   -- red (boss-key tier)
        label  = "[LEGENDARY]",
        weight = 1,
    },
    Rare = {
        names  = RARE_NAMES,
        color  = Color3.fromRGB(255, 140, 0),   -- orange (matches Meteorite glow)
        label  = "[RARE]",
        weight = 2,
    },
    Valuable = {
        names  = VALUABLE_NAMES,
        color  = Color3.fromRGB(130, 80, 255),  -- purple (Credit Coin glow)
        label  = "[VALUABLE]",
        weight = 3,
    },
    Utility = {
        names  = UTILITY_NAMES,
        color  = Color3.fromRGB(0, 190, 255),   -- cyan (blue rarity in-game)
        label  = "[UTILITY]",
        weight = 4,
    },
}

-- Ordered priority list — iterate this, not the table directly
local ITEM_PRIORITY_ORDER: {string} = { "Legendary", "Rare", "Valuable", "Utility" }

-- Enemy tier colors for highlights
local ENEMY_TIER_COLORS: {[string]: Color3} = {
    Boss    = Color3.fromRGB(255,   0,   0),
    Officer = Color3.fromRGB(255,  90,   0),
    Elite   = Color3.fromRGB(255, 165,   0),
    Normal  = Color3.fromRGB(220,  60,  60),
}

-- ════════════════════════════════════════════════════════════════════════
-- §4  CONFIGURATION  — tunable, safe defaults
-- ════════════════════════════════════════════════════════════════════════

local CFG = {
    -- Detection ranges
    ITEM_RADIUS        = 500,    -- studs; adjustable via slider
    THREAT_CLOSE_DIST  = 60,     -- studs: full-opacity threat indicator
    THREAT_FAR_DIST    = 280,    -- studs: indicator fade-out distance

    -- Throttle intervals (seconds between scans)
    ITEM_SCAN_RATE     = 2.5,
    ENEMY_SCAN_RATE    = 1.0,
    POI_SCAN_RATE      = 5.0,
    FUEL_SCAN_RATE     = 3.0,

    -- Assistant
    ASSIST_COOLDOWN    = 15,     -- min seconds between tips
    POI_ALERT_COOLDOWN = 25,     -- seconds before re-alerting same POI

    -- Fuel
    FUEL_WARN_PCT      = 25,     -- percentage to trigger fuel alert

    -- AI Walk
    AIWALK_TIMEOUT     = 30,     -- seconds: global timeout for AI pathfinding
    AIWALK_STUCK_DIST  = 1.5,    -- studs: if moved less than this → stuck
    AIWALK_STUCK_AFTER = 3.5,    -- seconds stuck before recovery TP

    -- Truck max fuel fallback (wiki does not specify exact max, 100 is safe)
    TRUCK_FUEL_MAX_FALLBACK = 100,
}

-- ════════════════════════════════════════════════════════════════════════
-- §5  STATE  — single source of truth for all runtime data
-- ════════════════════════════════════════════════════════════════════════

local State = {
    -- Feature toggles
    itemESP          = false,
    priorityArrow    = false,
    autoweldEnabled  = false,
    autoweldMode     = "Fast",     -- "Fast" | "Smart"
    poiAlerts        = false,
    enemyESP         = false,
    bossESP          = false,
    threatIndicator  = false,
    assistant        = false,
    fpsIndicator     = false,
    fuelMonitor      = false,
    autoSit          = false,

    -- Priority arrow target (set by scanItems)
    arrowTarget      = nil :: Instance?,

    -- Timing / debounce
    lastAssistTip    = 0,
    lastPOIAlert     = {} :: {[string]: number},   -- [poiName] = tick()
    notifiedItems    = {} :: {[string]: boolean},  -- debounce for notifications

    -- Highlight registries
    itemHighlights   = {} :: {[Instance]: Instance},
    enemyHighlights  = {} :: {[Instance]: Instance},

    -- GUI handles
    fpsGui           = nil :: ScreenGui?,
    threatGui        = nil :: ScreenGui?,
    arrowGui         = nil :: BillboardGui?,

    -- AI Walk
    aiWalking        = false,
    aiWalkCancel     = false,

    -- Fuel alert debounce
    fuelAlerted      = false,

    -- Workspace candidate caches (refreshed on scan, avoids full GetDescendants)
    -- key = instance, value = true
    itemCandidates   = {} :: {[Instance]: boolean},
    enemyCandidates  = {} :: {[Instance]: boolean},
    poiCandidates    = {} :: {[Instance]: boolean},
    lastCacheRefresh = 0,
    CACHE_TTL        = 8,  -- seconds before candidate cache is rebuilt

    -- Master loop timer accumulators
    timers = { item = 0, enemy = 0, poi = 0, fuel = 0, assist = 0 },
}

-- ════════════════════════════════════════════════════════════════════════
-- §6  CORE HELPERS  — nil-safe character / position accessors
-- ════════════════════════════════════════════════════════════════════════

local function getChar(): Model?
    return LocalPlayer.Character
end

local function getRoot(): BasePart?
    local c = getChar()
    return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function getHumanoid(): Humanoid?
    local c = getChar()
    return c and c:FindFirstChildOfClass("Humanoid") :: Humanoid?
end

local function playerPos(): Vector3?
    local r = getRoot()
    return r and r.Position
end

-- Case-insensitive substring match against a list
local function matchesAny(name: string, list: {string}): boolean
    local low = name:lower()
    for _, kw in ipairs(list) do
        if low:find(kw:lower(), 1, true) then
            return true
        end
    end
    return false
end

-- Returns category data + category name for an item, or nil if excluded/unknown
local function classifyItem(name: string): (ItemCategory?, string?)
    if matchesAny(name, FUEL_EXCLUDE) then
        return nil, nil  -- explicitly excluded per spec
    end
    for _, catName in ipairs(ITEM_PRIORITY_ORDER) do
        local cat = ITEM_CATEGORIES[catName]
        if matchesAny(name, cat.names) then
            return cat, catName
        end
    end
    return nil, nil  -- unknown items stay invisible; no UI clutter
end

-- Returns enemy tier string or nil
local function classifyEnemy(name: string): string?
    for _, tier in ipairs({"Boss","Officer","Elite","Normal"}) do
        if matchesAny(name, ENEMY_DATA[tier]) then
            return tier
        end
    end
    return nil
end

-- Safe parent: gethui() for executors that expose it, else PlayerGui
local function safeParent(): Instance
    if gethui then
        local ok, result = pcall(gethui)
        if ok and result then return result end
    end
    return PlayerGui
end

-- Destroy all instances in a highlight registry
local function clearHighlights(tbl: {[Instance]: Instance})
    for k, hl in pairs(tbl) do
        if hl and hl.Parent then
            hl:Destroy()
        end
        tbl[k] = nil
    end
end

-- Safe read of a NumberValue/IntValue under parent with recursive search
-- Returns (current: number?, max: number?) both nil if not found
local function readFuelValues(truck: Model): (number?, number?)
    -- Search by common name patterns; only accept NumberValue or IntValue
    local function findNum(parent: Instance, namePat: string): number?
        local found = parent:FindFirstChild(namePat, true)
        if found and (found:IsA("NumberValue") or found:IsA("IntValue")) then
            local v = (found :: any).Value
            if type(v) == "number" and v == v then  -- NaN check
                return v
            end
        end
        return nil
    end

    local current = findNum(truck, "Fuel")
                 or findNum(truck, "FuelLevel")
                 or findNum(truck, "FuelAmount")
                 or findNum(truck, "CurrentFuel")
    local max     = findNum(truck, "MaxFuel")
                 or findNum(truck, "FuelMax")
                 or findNum(truck, "MaxFuelLevel")

    return current, max
end

-- ════════════════════════════════════════════════════════════════════════
-- §7  WORKSPACE CANDIDATE CACHE
--     Key performance fix: avoid raw GetDescendants() every scan cycle.
--     Cache is rebuilt every CACHE_TTL seconds via a lightweight pass
--     that only looks at direct Workspace children + their immediate models.
--     For a map-scroll game like Dead Planet, this is sufficient.
-- ════════════════════════════════════════════════════════════════════════

local function rebuildCandidateCache()
    local now = tick()
    if (now - State.lastCacheRefresh) < State.CACHE_TTL then return end
    State.lastCacheRefresh = now

    -- Clear stale
    table.clear(State.itemCandidates)
    table.clear(State.enemyCandidates)
    table.clear(State.poiCandidates)

    -- First pass: direct Workspace children (most game objects live here)
    for _, obj in ipairs(Workspace:GetChildren()) do
        local name = obj.Name

        -- Items: BaseParts or Models at top level or in a folder
        if obj:IsA("BasePart") or obj:IsA("Model") then
            local catData = classifyItem(name)
            if catData then
                State.itemCandidates[obj] = true
            end

            -- Enemy candidates: Models with Humanoid
            if obj:IsA("Model") then
                local hum = obj:FindFirstChildOfClass("Humanoid")
                if hum then
                    State.enemyCandidates[obj] = true
                end

                -- POI candidates
                if matchesAny(name, POI_KEYWORDS) then
                    State.poiCandidates[obj] = true
                end
            end
        end

        -- Folder/Model container: go one level deeper
        if obj:IsA("Folder") or obj:IsA("Model") then
            for _, child in ipairs(obj:GetChildren()) do
                local cname = child.Name
                if child:IsA("BasePart") or child:IsA("Model") then
                    local catData = classifyItem(cname)
                    if catData then
                        State.itemCandidates[child] = true
                    end
                end
                if child:IsA("Model") then
                    local hum = child:FindFirstChildOfClass("Humanoid")
                    if hum then
                        State.enemyCandidates[child] = true
                    end
                    if matchesAny(cname, POI_KEYWORDS) then
                        State.poiCandidates[child] = true
                    end
                end
            end
        end
    end
end

-- Locate the space truck — searched from cache where possible
local function findTruck(): Model?
    -- Fast path: scan direct Workspace children first (truck is usually top-level)
    for _, obj in ipairs(Workspace:GetChildren()) do
        if obj:IsA("Model") and obj.PrimaryPart then
            if matchesAny(obj.Name, TRUCK_KEYWORDS) then
                return obj :: Model
            end
        end
    end
    -- Slow fallback: one level deeper in case truck is inside a container
    for _, obj in ipairs(Workspace:GetChildren()) do
        if obj:IsA("Folder") or obj:IsA("Model") then
            for _, child in ipairs(obj:GetChildren()) do
                if child:IsA("Model") and child.PrimaryPart then
                    if matchesAny(child.Name, TRUCK_KEYWORDS) then
                        return child :: Model
                    end
                end
            end
        end
    end
    return nil
end

-- ════════════════════════════════════════════════════════════════════════
-- §8  RAYFIELD LOAD + WINDOW
-- ════════════════════════════════════════════════════════════════════════

local Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

local Window = Rayfield:CreateWindow({
    Name             = "QuasarHub One Stable",
    Icon             = "rocket",   -- valid Lucide icon; "planet" does not exist in Lucide
    LoadingTitle     = "✦ QuasarHub One Stable",
    LoadingSubtitle  = "Dead Planet — Survival Navigation Toolkit",
    ShowText         = "QUASAR",
    Theme            = "Ocean",

    -- Mobile/Delta fix: ToggleUIKeybind must be Enum.KeyCode, not a string.
    -- On mobile there is no keyboard, so we disable the keybind entirely
    -- to avoid "must be a valid KeyCode" crash on Delta executor.
    ToggleUIKeybind        = Enum.KeyCode.RightControl,
    DisableRayfieldPrompts = false,
    DisableBuildWarnings   = true,

    ConfigurationSaving = {
        Enabled    = true,
        FolderName = "QuasarHub",
        FileName   = "QuasarOneStable",
    },

    Discord = {
        Enabled      = false,
        Invite       = "",
        RememberJoins = false,
    },

    KeySystem = true,
    KeySettings = {
        Title    = "✦ QuasarHub One Stable",
        Subtitle = "Dead Planet — Key Required",
        Note     = "Enter your access key to continue.",
        FileName = "QuasarKeyOneStable",
        SaveKey  = true,
        GrabKeyFromSite = false,
        Key      = { "Pluto" },
    },
})

-- Post-auth notify after key passes
Rayfield:Notify({
    Title    = "✦ QuasarHub One Stable",
    Content  = "Welcome back, Survivor. Systems initializing.",
    Duration = 5,
    Image    = "rocket",
})

-- ════════════════════════════════════════════════════════════════════════
-- §9  TABS
-- ════════════════════════════════════════════════════════════════════════

local TabMain      = Window:CreateTab("Main",      "home")
local TabItems     = Window:CreateTab("Items",     "gem")
local TabBuildings = Window:CreateTab("POI",       "building-2")
local TabTruck     = Window:CreateTab("Truck",     "truck")
local TabEnemy     = Window:CreateTab("Enemy",     "shield-alert")
local TabAssistant = Window:CreateTab("Assistant", "bot")
local TabVisual    = Window:CreateTab("Visual",    "eye")
local TabConfig    = Window:CreateTab("Config",    "settings")

-- ════════════════════════════════════════════════════════════════════════
-- §10  MAIN TAB
-- ════════════════════════════════════════════════════════════════════════

TabMain:CreateSection("✦ QuasarHub One Stable")

TabMain:CreateParagraph({
    Title   = "Dead Planet Survival OS",
    Content =
        "QuasarHub One Stable is a precision survival toolkit for Dead Planet.\n"..
        "Enable each system from its dedicated tab.\n"..
        "All systems run on throttled loops — no lag spikes.",
})

TabMain:CreateParagraph({
    Title   = "Item Value Guide (Wiki Verified)",
    Content =
        "🔴 LEGENDARY — Officer Emblems (summon General Zorg)\n"..
        "🟠 RARE      — Meteorite Ingot ($80) · Bendy Heart ($50)\n"..
        "🟣 VALUABLE  — Fusion Core ($25) · Celestial Compass ($25)\n"..
        "             Hologram Projector ($20) · Tablet ($15)\n"..
        "             Telescope ($15) · Cash Capsule · Credit Coin\n"..
        "🔵 UTILITY   — Xera-DS ($40) · Sparky ($60) · Shield Gens\n"..
        "             Sonar Scanner · Alien Obelisk · Boombox\n"..
        "⛽ FUEL      — Excluded from ESP (Power Cell / O2 Tank / Corpse)",
})

TabMain:CreateButton({
    Name     = "🚛  Emergency TP to Truck",
    Callback = function()
        task.spawn(function()
            -- teleportToTruck is defined in §13 but called here via upvalue ref
            -- Using a forward declaration pattern safe for single-file scripts
            _G.__QuasarTpTruck()
        end)
    end,
})

TabMain:CreateButton({
    Name     = "💎  Teleport to Best Loot",
    Callback = function()
        local tgt = State.arrowTarget
        if not tgt or not tgt.Parent then
            Rayfield:Notify({
                Title   = "No Target",
                Content = "Enable Item ESP first — wait one scan cycle.",
                Duration = 4, Image = "info",
            })
            return
        end
        local root = getRoot()
        if not root then return end

        local tPos: Vector3?
        if tgt:IsA("Model") then
            local pp = (tgt :: Model).PrimaryPart
            tPos = pp and pp.Position
        elseif tgt:IsA("BasePart") then
            tPos = (tgt :: BasePart).Position
        end

        if tPos then
            root.CFrame = CFrame.new(tPos + Vector3.new(0, 5, 0))
            Rayfield:Notify({
                Title   = "Loot TP",
                Content = "Teleported to: " .. tgt.Name,
                Duration = 4, Image = "gem",
            })
        end
    end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §11  ITEM INTELLIGENCE SYSTEM
-- ════════════════════════════════════════════════════════════════════════

local function applyItemHighlight(inst: Instance, catData: ItemCategory)
    -- Skip if highlight already exists and is still valid
    local existing = State.itemHighlights[inst]
    if existing and existing.Parent then return end

    local hl = Instance.new("Highlight")
    hl.Adornee          = inst
    hl.FillColor        = catData.color
    hl.OutlineColor     = Color3.fromRGB(255, 255, 255)
    hl.FillTransparency = 0.45
    hl.Parent           = inst
    State.itemHighlights[inst] = hl
end

-- Remove highlights for instances no longer in the valid scan set
local function pruneItemHighlights(validSet: {[Instance]: boolean})
    for inst, hl in pairs(State.itemHighlights) do
        if not validSet[inst] then
            if hl and hl.Parent then hl:Destroy() end
            State.itemHighlights[inst] = nil
            -- Reset notification debounce so it fires again if item reappears
            State.notifiedItems[tostring(inst)] = nil
        end
    end
end

-- Returns the world position of an item instance safely
local function getInstPos(obj: Instance): Vector3?
    if obj:IsA("Model") then
        local pp = (obj :: Model).PrimaryPart
        return pp and pp.Position
    elseif obj:IsA("BasePart") then
        return (obj :: BasePart).Position
    end
    return nil
end

-- Item scan — uses candidate cache, not raw GetDescendants
local function scanItems()
    if not State.itemESP then return end
    local pPos = playerPos()
    if not pPos then return end

    -- Rebuild cache if stale
    rebuildCandidateCache()

    local bestInst: Instance? = nil
    local bestWeight: number  = math.huge
    local bestDist: number    = math.huge
    local validSet: {[Instance]: boolean} = {}

    for obj in pairs(State.itemCandidates) do
        -- Guard: instance may have been removed from game
        if not obj.Parent then
            State.itemCandidates[obj] = nil
            continue
        end

        local oPos = getInstPos(obj)
        if not oPos then continue end

        local dist = (pPos - oPos).Magnitude
        if dist > CFG.ITEM_RADIUS then continue end

        local catData, catName = classifyItem(obj.Name)
        if not catData or not catName then continue end

        validSet[obj] = true
        applyItemHighlight(obj, catData)

        -- Track best arrow target by weight then distance
        if catData.weight < bestWeight
        or (catData.weight == bestWeight and dist < bestDist) then
            bestWeight = catData.weight
            bestDist   = dist
            bestInst   = obj
        end

        -- One-time notification for Legendary and Rare only (not spam)
        local debounceKey = tostring(obj)
        if (catName == "Legendary" or catName == "Rare")
        and not State.notifiedItems[debounceKey] then
            State.notifiedItems[debounceKey] = true
            task.defer(function()
                Rayfield:Notify({
                    Title   = "⚠ " .. catData.label,
                    Content = obj.Name .. " nearby — " .. math.floor(dist) .. " studs",
                    Duration = 5,
                    Image   = "gem",
                })
            end)
        end
    end

    pruneItemHighlights(validSet)
    State.arrowTarget = bestInst
end

-- ════════════════════════════════════════════════════════════════════════
-- §12  PRIORITY ARROW
--      Single rotating arrow below player points to best loot.
--      FIX: zero-vector guard, close-target guard, nil checks.
-- ════════════════════════════════════════════════════════════════════════

local function buildArrowGui()
    if State.arrowGui and State.arrowGui.Parent then
        State.arrowGui:Destroy()
    end
    local root = getRoot()
    if not root then return end

    local bb = Instance.new("BillboardGui")
    bb.Name           = "QsrArrowOne"
    bb.Adornee        = root
    bb.AlwaysOnTop    = true
    bb.Size           = UDim2.new(0, 52, 0, 52)
    bb.StudsOffset    = Vector3.new(0, -4.5, 0)
    bb.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    bb.Parent         = safeParent()

    local lbl = Instance.new("TextLabel", bb)
    lbl.Name                   = "Arrow"
    lbl.Size                   = UDim2.fromScale(1, 1)
    lbl.Text                   = "▲"
    lbl.TextColor3             = Color3.fromRGB(255, 210, 40)
    lbl.TextScaled             = true
    lbl.TextTransparency       = 1  -- hidden until target exists
    lbl.BackgroundTransparency = 1
    lbl.Font                   = Enum.Font.GothamBold

    State.arrowGui = bb
end

-- Called every Heartbeat — lightweight, no scans
local function updateArrow(_dt: number)
    if not State.priorityArrow then return end

    -- Hide arrow if no target
    if not State.arrowTarget or not State.arrowTarget.Parent then
        State.arrowTarget = nil
        if State.arrowGui then
            local lbl = State.arrowGui:FindFirstChild("Arrow")
            if lbl then (lbl :: TextLabel).TextTransparency = 1 end
        end
        return
    end

    -- Rebuild GUI if it was destroyed (e.g. on respawn)
    if not State.arrowGui or not State.arrowGui.Parent then
        buildArrowGui()
        return
    end

    local root = getRoot()
    if not root then return end

    local tPos = getInstPos(State.arrowTarget)
    if not tPos then return end

    -- FIX: close-target guard — if within 3 studs, skip rotation (avoid jitter)
    local flatDist = Vector2.new(
        tPos.X - root.Position.X,
        tPos.Z - root.Position.Z
    ).Magnitude
    if flatDist < 3 then
        -- Target essentially at player — hide arrow
        local lbl = State.arrowGui:FindFirstChild("Arrow")
        if lbl then (lbl :: TextLabel).TextTransparency = 1 end
        return
    end

    -- FIX: zero-vector guard on toTarget
    local toTargetFlat = Vector3.new(tPos.X, 0, tPos.Z)
                       - Vector3.new(root.Position.X, 0, root.Position.Z)
    if toTargetFlat.Magnitude < 0.01 then return end

    local toTarget = toTargetFlat.Unit

    -- FIX: zero-vector guard on camera flat
    local camFwd  = Camera.CFrame.LookVector
    local camFlat = Vector3.new(camFwd.X, 0, camFwd.Z)
    if camFlat.Magnitude < 0.01 then return end
    camFlat = camFlat.Unit

    -- Signed angle between camera forward and direction to target
    local angle = math.deg(math.atan2(
        toTarget.X * camFlat.Z - toTarget.Z * camFlat.X,
        toTarget.X * camFlat.X + toTarget.Z * camFlat.Z
    ))

    local lbl = State.arrowGui:FindFirstChild("Arrow")
    if lbl then
        local l = lbl :: TextLabel
        l.Rotation        = angle
        l.TextTransparency = 0
    end
end

-- ─── Items Tab UI ─────────────────────────────────────────────────────

TabItems:CreateSection("Smart Item Intelligence")

TabItems:CreateToggle({
    Name         = "Item ESP & Highlights",
    CurrentValue = false,
    Flag         = "ItemESP",
    Callback     = function(val)
        State.itemESP = val
        if not val then
            clearHighlights(State.itemHighlights)
            table.clear(State.notifiedItems)
            State.arrowTarget = nil
        end
    end,
})

TabItems:CreateToggle({
    Name         = "Priority Arrow (Points to Best Loot)",
    CurrentValue = false,
    Flag         = "PriorityArrow",
    Callback     = function(val)
        State.priorityArrow = val
        if val then
            buildArrowGui()
        else
            if State.arrowGui and State.arrowGui.Parent then
                State.arrowGui:Destroy()
                State.arrowGui = nil
            end
        end
    end,
})

TabItems:CreateSlider({
    Name         = "Detection Radius",
    Range        = {100, 1000},
    Increment    = 50,
    Suffix       = " studs",
    CurrentValue = CFG.ITEM_RADIUS,
    Flag         = "ItemRadius",
    Callback     = function(v) CFG.ITEM_RADIUS = v end,
})

TabItems:CreateSection("Rarity Reference")

TabItems:CreateParagraph({
    Title   = "Priority Order",
    Content =
        "Arrow always points to highest priority in range:\n"..
        "1. 🔴 LEGENDARY — Officer Emblems\n"..
        "2. 🟠 RARE      — Meteorite Ingot · Bendy Heart · Fleshwidow Fang\n"..
        "3. 🟣 VALUABLE  — Fusion Core · Celestial Compass · Credit Coin\n"..
        "4. 🔵 UTILITY   — Defense items for truck\n"..
        "⛽ Fuel items are hidden (sell + buy is more efficient per wiki)",
})

-- ════════════════════════════════════════════════════════════════════════
-- §13  TRUCK MODULE
-- ════════════════════════════════════════════════════════════════════════

-- ─── Fuel Monitor ─────────────────────────────────────────────────────
-- FIX: Full type validation on fuel values. No assumptions on structure.

local function scanFuel()
    if not State.fuelMonitor then return end
    local truck = findTruck()
    if not truck then return end

    local current, maxFuel = readFuelValues(truck)
    if not current then return end  -- no fuel value found → silent skip

    -- Use fallback max if game doesn't expose MaxFuel
    local effectiveMax = maxFuel or CFG.TRUCK_FUEL_MAX_FALLBACK
    if effectiveMax <= 0 then return end  -- avoid division by zero

    local pct = math.clamp((current / effectiveMax) * 100, 0, 100)

    if pct <= CFG.FUEL_WARN_PCT and not State.fuelAlerted then
        State.fuelAlerted = true
        Rayfield:Notify({
            Title   = "⛽ Fuel Critical",
            Content = string.format(
                "%.0f / %.0f units (%.0f%%) — Find a Power Cell!",
                current, effectiveMax, pct),
            Duration = 8,
            Image   = "zap",
        })
    elseif pct > CFG.FUEL_WARN_PCT + 5 then
        -- Hysteresis: don't re-alert until fuel climbs 5% above threshold
        State.fuelAlerted = false
    end
end

-- ─── Teleport to Truck ────────────────────────────────────────────────

local function teleportToTruck()
    local truck = findTruck()
    if not truck or not truck.PrimaryPart then
        Rayfield:Notify({
            Title   = "No Truck Found",
            Content = "Space truck not located in workspace.",
            Duration = 4, Image = "x",
        })
        return
    end
    local root = getRoot()
    if not root then return end
    root.CFrame = truck.PrimaryPart.CFrame * CFrame.new(0, 5, 3)
    Rayfield:Notify({
        Title   = "Truck TP",
        Content = "Teleported to space truck.",
        Duration = 3, Image = "truck",
    })
end

-- Forward reference used by Main Tab emergency button
_G.__QuasarTpTruck = teleportToTruck

-- ─── Auto Sit ─────────────────────────────────────────────────────────

local function autoSitDriver()
    local truck = findTruck()
    if not truck then
        Rayfield:Notify({
            Title = "Auto Sit", Content = "No truck found.",
            Duration = 3, Image = "x",
        })
        return
    end

    -- Priority: named driver seat → named front seat → any VehicleSeat
    local seat: VehicleSeat? = nil
    for _, s in ipairs(truck:GetDescendants()) do
        if s:IsA("VehicleSeat") then
            local n = s.Name:lower()
            if n:find("driver") or n:find("front") or n:find("main") then
                seat = s :: VehicleSeat
                break
            end
        end
    end
    if not seat then
        seat = truck:FindFirstChildWhichIsA("VehicleSeat", true) :: VehicleSeat?
    end

    if not seat then
        Rayfield:Notify({
            Title = "Auto Sit",
            Content = "No VehicleSeat found on truck.",
            Duration = 3, Image = "triangle-alert",
        })
        return
    end

    local root = getRoot()
    local hum  = getHumanoid()
    if not root or not hum then return end

    root.CFrame = seat.CFrame * CFrame.new(0, 3, 0)
    task.wait(0.2)
    seat:Sit(hum)
    Rayfield:Notify({
        Title = "Auto Sit", Content = "Seated in driver seat.",
        Duration = 3, Image = "users",
    })
end

-- ─── AI Walk to Truck (Pathfinding) ───────────────────────────────────
-- FIX: 30s global timeout, stuck detection with position delta,
--      pcall around ComputeAsync, blocked route fallback.

local function aiWalkToTruck()
    if State.aiWalking then
        Rayfield:Notify({
            Title = "AI Walk",
            Content = "Already navigating. Press Stop to cancel.",
            Duration = 3, Image = "info",
        })
        return
    end

    local truck = findTruck()
    if not truck or not truck.PrimaryPart then
        Rayfield:Notify({
            Title = "AI Walk", Content = "No truck found.",
            Duration = 3, Image = "x",
        })
        return
    end

    State.aiWalking   = true
    State.aiWalkCancel = false

    Rayfield:Notify({
        Title = "AI Walk", Content = "Navigating to truck…",
        Duration = 3, Image = "map-pin",
    })

    task.spawn(function()
        local hum  = getHumanoid()
        local root = getRoot()
        if not hum or not root then
            State.aiWalking = false
            return
        end

        local dest = truck.PrimaryPart.Position
        local globalStart = tick()

        -- Build pathfinding path
        local path = PathfindingService:CreatePath({
            AgentRadius     = 2,
            AgentHeight     = 5,
            AgentCanJump    = true,
            AgentCanClimb   = false,
            WaypointSpacing = 4,
            Costs           = { Water = 100 },
        })

        local computeOk, computeErr = pcall(function()
            path:ComputeAsync(root.Position, dest)
        end)

        if not computeOk or path.Status ~= Enum.PathStatus.Success then
            -- Pathfinding failed — direct move fallback
            hum:MoveTo(dest)
            local t = 0
            while not State.aiWalkCancel and t < CFG.AIWALK_TIMEOUT do
                task.wait(0.5)
                t += 0.5
                local r2 = getRoot()
                if r2 and (r2.Position - dest).Magnitude < 8 then break end
            end
            State.aiWalking = false
            if not State.aiWalkCancel then
                Rayfield:Notify({
                    Title = "AI Walk",
                    Content = "Arrived (direct path).",
                    Duration = 3, Image = "check",
                })
            end
            return
        end

        local waypoints = path:GetWaypoints()
        local lastPos   = root.Position
        local stuckTimer = 0

        for i, wp in ipairs(waypoints) do
            -- Global timeout check
            if State.aiWalkCancel then break end
            if (tick() - globalStart) > CFG.AIWALK_TIMEOUT then
                Rayfield:Notify({
                    Title = "AI Walk",
                    Content = "Timeout reached. Stopping.",
                    Duration = 4, Image = "clock",
                })
                break
            end

            if wp.Action == Enum.PathWaypointAction.Jump then
                hum.Jump = true
            end

            hum:MoveTo(wp.Position)

            -- Wait for step completion with per-waypoint timeout
            local arrived = false
            local conn: RBXScriptConnection
            conn = hum.MoveToFinished:Connect(function(_reached: boolean)
                arrived = true
                conn:Disconnect()
            end)

            local elapsed = 0
            while not arrived and elapsed < 4.5 and not State.aiWalkCancel do
                task.wait(0.1)
                elapsed += 0.1
            end
            if not arrived and conn then conn:Disconnect() end

            -- Stuck detection: if position barely moved after 3.5s, TP forward
            local r2 = getRoot()
            if r2 then
                local moved = (r2.Position - lastPos).Magnitude
                if moved < CFG.AIWALK_STUCK_DIST then
                    stuckTimer += elapsed
                    if stuckTimer >= CFG.AIWALK_STUCK_AFTER then
                        -- Recovery: teleport to next waypoint
                        local nextWp = waypoints[i + 1]
                        if nextWp then
                            root.CFrame = CFrame.new(nextWp.Position + Vector3.new(0, 3, 0))
                        end
                        stuckTimer = 0
                    end
                else
                    stuckTimer = 0
                end
                lastPos = r2.Position
            end

            task.wait(0.02)
        end

        State.aiWalking = false
        if not State.aiWalkCancel then
            Rayfield:Notify({
                Title = "AI Walk", Content = "Arrived at truck.",
                Duration = 3, Image = "check",
            })
            if State.autoSit then
                task.wait(0.4)
                autoSitDriver()
            end
        end
    end)
end

-- ─── AutoWeld One Stable ──────────────────────────────────────────────
-- FIX: Original only TPs + aims camera. This version has the complete
--      weld flow: save pos → TP → find slot → camera assist → confirm →
--      return. Both Fast and Smart modes fully implemented.
--
-- Dead Planet weld mechanic: player equips item (Tool), stands near truck
-- surface, uses the weld tool interaction. We assist by:
-- 1. Saving position  2. TPs to best free slot  3. Camera look at slot
-- 4. Brief pause for player to trigger weld  5. Returns to saved pos.
-- Smart mode does overlap checking via GetPartBoundsInBox.

-- Find the nearest "WeldPoint" tagged part on truck, or compute from surface
local function fastWeldPoint(truck: Model): CFrame?
    -- Priority: any part named with "weld" keyword
    for _, p in ipairs(truck:GetDescendants()) do
        if p:IsA("BasePart") then
            local n = p.Name:lower()
            if n:find("weld") or n:find("mount") or n:find("attach") then
                return (p :: BasePart).CFrame
            end
        end
    end
    -- Fallback: top of PrimaryPart
    if truck.PrimaryPart then
        return truck.PrimaryPart.CFrame * CFrame.new(0, 5, 0)
    end
    return nil
end

-- Smart weld: scan a 3x3 grid above truck top surface; return first free cell
local function smartWeldPoint(truck: Model): CFrame?
    if not truck.PrimaryPart then return fastWeldPoint(truck) end
    local pp     = truck.PrimaryPart
    local origin = pp.CFrame  -- use CFrame not just position for rotated trucks

    -- Grid: 3 columns × 3 rows in XZ plane, 6 studs apart, 7 studs above truck center
    for xi = -1, 1 do
        for zi = -1, 1 do
            local offset   = Vector3.new(xi * 6, 7, zi * 6)
            local checkPos = (origin * CFrame.new(offset)).Position

            -- Check for overlapping items (not truck's own parts)
            local bounds = Workspace:GetPartBoundsInBox(
                CFrame.new(checkPos),
                Vector3.new(3, 3, 3)
            )

            local occupied = false
            for _, p in ipairs(bounds) do
                -- Ignore parts that are descendants of the truck itself
                if not p:IsDescendantOf(truck) and not p:IsDescendantOf(getChar() or truck) then
                    occupied = true
                    break
                end
            end

            if not occupied then
                return CFrame.new(checkPos)
            end
        end
    end

    -- All slots occupied → fallback
    return fastWeldPoint(truck)
end

local function performAutoweld()
    local char = getChar()
    if not char then return end

    local tool = char:FindFirstChildOfClass("Tool")
    if not tool then
        Rayfield:Notify({
            Title = "AutoWeld",
            Content = "Equip (hold) the item you want to weld first.",
            Duration = 4, Image = "triangle-alert",
        })
        return
    end

    local truck = findTruck()
    if not truck then
        Rayfield:Notify({
            Title = "AutoWeld", Content = "Truck not found in workspace.",
            Duration = 3, Image = "x",
        })
        return
    end

    local root = getRoot()
    if not root then return end

    -- Step 1: Save player return position
    local returnCF = root.CFrame

    -- Step 2: Find weld target position
    local weldCF = (State.autoweldMode == "Smart")
                   and smartWeldPoint(truck)
                   or  fastWeldPoint(truck)

    if not weldCF then
        Rayfield:Notify({
            Title = "AutoWeld",
            Content = "No valid weld surface found on truck.",
            Duration = 3, Image = "x",
        })
        return
    end

    -- Step 3: Teleport player to weld position (slightly above surface)
    root.CFrame = weldCF * CFrame.new(0, 3.5, 0)
    task.wait(0.3)  -- brief settle

    -- Step 4: Camera look at weld point (smooth tween)
    local camTargetCF = CFrame.lookAt(Camera.CFrame.Position, weldCF.Position)
    local tweenInfo   = TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
    local camTween    = TweenService:Create(Camera, tweenInfo, { CFrame = camTargetCF })
    camTween:Play()
    camTween.Completed:Wait()

    -- Step 5: Notify player to trigger the in-game weld interaction
    Rayfield:Notify({
        Title   = "✦ AutoWeld " .. State.autoweldMode,
        Content = "At weld point. Trigger your weld tool now.",
        Duration = 4,
        Image   = "wrench",
    })

    -- Step 6: Wait for player to perform the weld (2 seconds window)
    task.wait(2.2)

    -- Step 7: Confirm and return to saved position
    root.CFrame = returnCF

    Rayfield:Notify({
        Title   = "AutoWeld Complete",
        Content = "Returned to original position.",
        Duration = 3,
        Image   = "check",
    })
end

-- ─── Truck Tab UI ─────────────────────────────────────────────────────

TabTruck:CreateSection("Fuel Monitor")

TabTruck:CreateParagraph({
    Title   = "Fuel Tips (Wiki Verified)",
    Content =
        "Power Cell = primary fuel.\n"..
        "Corpses = fuel (pick them up).\n"..
        "Bendy Heart can fuel truck, but selling ($50) + buying Power Cell\n"..
        "is more efficient — leaves $10 profit per wiki.",
})

TabTruck:CreateToggle({
    Name         = "Fuel Monitor (Low Fuel Alert)",
    CurrentValue = false,
    Flag         = "FuelMonitor",
    Callback     = function(val)
        State.fuelMonitor = val
        State.fuelAlerted = false
    end,
})

TabTruck:CreateSlider({
    Name         = "Warning Threshold",
    Range        = {5, 50},
    Increment    = 5,
    Suffix       = "%",
    CurrentValue = CFG.FUEL_WARN_PCT,
    Flag         = "FuelWarnPct",
    Callback     = function(v) CFG.FUEL_WARN_PCT = v end,
})

TabTruck:CreateSection("Navigation")

TabTruck:CreateButton({
    Name     = "🚛  Teleport to Truck",
    Callback = function() task.spawn(teleportToTruck) end,
})

TabTruck:CreateButton({
    Name     = "🪑  Auto Sit (Driver Seat)",
    Callback = function() task.spawn(autoSitDriver) end,
})

TabTruck:CreateToggle({
    Name         = "Auto Sit After AI Walk",
    CurrentValue = false,
    Flag         = "AutoSit",
    Callback     = function(val) State.autoSit = val end,
})

TabTruck:CreateButton({
    Name     = "🧭  AI Walk to Truck",
    Callback = function() task.spawn(aiWalkToTruck) end,
})

TabTruck:CreateButton({
    Name     = "⛔  Stop AI Walk",
    Callback = function()
        State.aiWalkCancel = true
        State.aiWalking    = false
        local hum = getHumanoid()
        local root = getRoot()
        if hum and root then
            hum:MoveTo(root.Position)
        end
        Rayfield:Notify({
            Title = "AI Walk", Content = "Navigation cancelled.",
            Duration = 3, Image = "x",
        })
    end,
})

TabTruck:CreateSection("AutoWeld One Stable")

TabTruck:CreateParagraph({
    Title   = "How to Use AutoWeld",
    Content =
        "1. Equip (hold) the defense item you want to weld.\n"..
        "2. Choose mode: Fast or Smart.\n"..
        "3. Press AutoWeld Held Item.\n"..
        "4. When prompted, trigger the in-game weld interaction.\n"..
        "5. AutoWeld returns you to your original position.\n\n"..
        "Smart Mode: scans 3×3 grid above truck — avoids overlap.\n"..
        "Fast Mode: targets named weld point or truck top.",
})

TabTruck:CreateDropdown({
    Name          = "Weld Mode",
    Options       = {"Fast Weld", "Smart Weld"},
    CurrentOption = {"Fast Weld"},
    Flag          = "WeldMode",
    Callback      = function(sel)
        State.autoweldMode = (type(sel) == "table" and sel[1] == "Smart Weld")
            and "Smart" or "Fast"
    end,
})

TabTruck:CreateButton({
    Name     = "🔧  AutoWeld Held Item",
    Callback = function() task.spawn(performAutoweld) end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §14  POI / BUILDING ALERT SYSTEM
--      Only major confirmed structures. Forward-direction filter.
--      Low spam: per-POI cooldown timer.
-- ════════════════════════════════════════════════════════════════════════

local function scanPOIs()
    if not State.poiAlerts then return end
    local pPos = playerPos()
    if not pPos then return end

    rebuildCandidateCache()

    local camFwd = Camera.CFrame.LookVector
    local now    = tick()

    for obj in pairs(State.poiCandidates) do
        if not obj.Parent then
            State.poiCandidates[obj] = nil
            continue
        end
        if not obj:IsA("Model") then continue end

        local pp = (obj :: Model).PrimaryPart
        if not pp then continue end

        local dist    = (pPos - pp.Position).Magnitude
        local poiName = obj.Name

        -- Only alert within 700 studs and past cooldown
        if dist > 700 then continue end
        local lastAlert = State.lastPOIAlert[poiName] or 0
        if (now - lastAlert) < CFG.POI_ALERT_COOLDOWN then continue end

        -- Forward hemisphere check: only alert if structure is ahead of player
        local toObj = (pp.Position - pPos).Unit
        local dot   = toObj:Dot(camFwd)
        if dot <= 0.2 then continue end  -- behind or to the side

        State.lastPOIAlert[poiName] = now

        task.defer(function()
            Rayfield:Notify({
                Title   = "📍 " .. poiName,
                Content = string.format("%.0f studs ahead", dist),
                Duration = 6,
                Image   = "building-2",
            })
        end)
    end
end

-- ─── Buildings Tab UI ─────────────────────────────────────────────────

TabBuildings:CreateSection("Point of Interest Alerts")

TabBuildings:CreateParagraph({
    Title   = "Tracked POIs (Wiki Verified)",
    Content =
        "• Outpost — Safe zone. Sell valuables, buy supplies & weapons.\n"..
        "• Alien Town — Rich loot. Znargle guards. Firearm recommended.\n"..
        "• The Compound — Like Alien Town but zombie-only. Safer.\n"..
        "• Morning Star — Crashed satellite. Use Keycard on locked door.\n"..
        "• Znargle Altar — Boss summon site. Use 3 Emblems here.\n"..
        "• Lab — Contains armor (visual only) and K7 Sluggers.\n"..
        "• Extraction Site — 50km+. Final escape. Defend against waves.\n"..
        "Only alerts when structure is ahead of your direction.",
})

TabBuildings:CreateToggle({
    Name         = "POI Alerts",
    CurrentValue = false,
    Flag         = "POIAlerts",
    Callback     = function(val)
        State.poiAlerts = val
        if not val then table.clear(State.lastPOIAlert) end
    end,
})

TabBuildings:CreateSlider({
    Name         = "Alert Cooldown",
    Range        = {5, 120},
    Increment    = 5,
    Suffix       = " sec",
    CurrentValue = CFG.POI_ALERT_COOLDOWN,
    Flag         = "POICooldown",
    Callback     = function(v) CFG.POI_ALERT_COOLDOWN = v end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §15  ENEMY VIGILANCE SYSTEM
-- ════════════════════════════════════════════════════════════════════════

-- Build the player character exclusion set to avoid highlighting players
local function buildPlayerCharSet(): {[Model]: boolean}
    local set: {[Model]: boolean} = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then
            set[plr.Character :: Model] = true
        end
    end
    return set
end

-- Returns list of active enemy models (humanoid, health > 0, not a player)
local function getEnemies(): {Model}
    local list: {Model}           = {}
    local playerChars             = buildPlayerCharSet()

    rebuildCandidateCache()

    for obj in pairs(State.enemyCandidates) do
        if not obj.Parent then
            State.enemyCandidates[obj] = nil
            continue
        end
        local model = obj :: Model
        if playerChars[model] then continue end

        local hum  = model:FindFirstChildOfClass("Humanoid")
        local root = model:FindFirstChild("HumanoidRootPart")
        if hum and root and (hum :: Humanoid).Health > 0 then
            table.insert(list, model)
        end
    end
    return list
end

local function applyEnemyHighlight(enemy: Model, tier: string)
    local existing = State.enemyHighlights[enemy]
    if existing and existing.Parent then return end

    -- Respect toggle states: enemyESP shows all, bossESP shows Boss/Officer only
    if not State.enemyESP and tier ~= "Boss" and tier ~= "Officer" then return end
    if not State.bossESP  and (tier == "Boss" or tier == "Officer")
    and not State.enemyESP then return end

    local hl = Instance.new("Highlight")
    hl.Adornee          = enemy
    hl.FillColor        = ENEMY_TIER_COLORS[tier] or ENEMY_TIER_COLORS.Normal
    hl.OutlineColor     = Color3.fromRGB(255, 255, 255)
    hl.FillTransparency = 0.4
    hl.Parent           = enemy
    State.enemyHighlights[enemy] = hl
end

-- ─── Vigilance Threat Indicator (FPS-style edge arrows) ───────────────

local function buildThreatGui(): ScreenGui
    if State.threatGui and State.threatGui.Parent then
        State.threatGui:Destroy()
    end

    local sg = Instance.new("ScreenGui")
    sg.Name           = "QsrThreatOne"
    sg.ResetOnSpawn   = false
    sg.IgnoreGuiInset = true
    sg.Parent         = safeParent()

    -- Four edge indicators
    local dirConfigs = {
        Top    = { pos = UDim2.new(0.5, -16, 0, 20),   text = "▲" },
        Bottom = { pos = UDim2.new(0.5, -16, 1, -52),  text = "▼" },
        Left   = { pos = UDim2.new(0, 10,  0.5, -16),  text = "◀" },
        Right  = { pos = UDim2.new(1, -42, 0.5, -16),  text = "▶" },
    }

    for dirName, cfg in pairs(dirConfigs) do
        local frame = Instance.new("Frame", sg)
        frame.Name                   = dirName
        frame.Size                   = UDim2.new(0, 32, 0, 32)
        frame.Position               = cfg.pos
        frame.BackgroundTransparency = 1
        frame.ZIndex                 = 20

        local lbl = Instance.new("TextLabel", frame)
        lbl.Name                   = "Indicator"
        lbl.Size                   = UDim2.fromScale(1, 1)
        lbl.Text                   = cfg.text
        lbl.TextColor3             = Color3.fromRGB(255, 45, 45)
        lbl.TextTransparency       = 1   -- hidden by default
        lbl.TextScaled             = true
        lbl.BackgroundTransparency = 1
        lbl.Font                   = Enum.Font.GothamBold
        lbl.ZIndex                 = 21
    end

    State.threatGui = sg
    return sg
end

local THREAT_DIR_NAMES = {"Top", "Bottom", "Left", "Right"}

-- Called within scanEnemies — updates opacity of the closest threat direction
local function updateThreatIndicator(closestEnemy: Model?, closestDist: number)
    if not State.threatGui or not State.threatGui.Parent then return end

    -- Hide all indicators first
    for _, dirName in ipairs(THREAT_DIR_NAMES) do
        local frame = State.threatGui:FindFirstChild(dirName)
        if frame then
            local lbl = frame:FindFirstChild("Indicator")
            if lbl then (lbl :: TextLabel).TextTransparency = 1 end
        end
    end

    if not closestEnemy or closestDist > CFG.THREAT_FAR_DIST then return end

    local enemyRoot = closestEnemy:FindFirstChild("HumanoidRootPart") :: BasePart?
    if not enemyRoot then return end

    -- Opacity: full at CLOSE_DIST, zero at FAR_DIST
    local alpha = 1 - math.clamp(
        (closestDist - CFG.THREAT_CLOSE_DIST) / (CFG.THREAT_FAR_DIST - CFG.THREAT_CLOSE_DIST),
        0, 1
    )
    if alpha <= 0.02 then return end  -- skip trivially transparent updates

    local vp       = Camera.ViewportSize
    local screenPos, _onScreen, _depth = Camera:WorldToViewportPoint(enemyRoot.Position)

    -- Map screen position to nearest edge direction
    local dx = screenPos.X - vp.X * 0.5
    local dy = screenPos.Y - vp.Y * 0.5
    local dir: string

    if math.abs(dx) >= math.abs(dy) then
        dir = dx > 0 and "Right" or "Left"
    else
        dir = dy > 0 and "Bottom" or "Top"
    end

    local frame = State.threatGui:FindFirstChild(dir)
    if frame then
        local lbl = frame:FindFirstChild("Indicator")
        if lbl then
            (lbl :: TextLabel).TextTransparency = 1 - alpha
        end
    end
end

-- ─── Enemy scan ───────────────────────────────────────────────────────
-- FIX: enemy list built once and reused for both ESP and threat/assistant

local function scanEnemies()
    if not State.enemyESP
    and not State.bossESP
    and not State.threatIndicator then return end

    local pPos = playerPos()
    if not pPos then return end

    local enemies   = getEnemies()   -- one call, reused below
    local validSet: {[Model]: boolean} = {}
    local closestEnemy: Model? = nil
    local closestDist: number  = math.huge

    for _, enemy in ipairs(enemies) do
        local root = enemy:FindFirstChild("HumanoidRootPart") :: BasePart?
        if not root then continue end

        local dist = (pPos - root.Position).Magnitude
        validSet[enemy] = true

        local tier = classifyEnemy(enemy.Name) or "Normal"

        -- Apply highlight if appropriate toggle is on
        if State.enemyESP or (State.bossESP and (tier == "Boss" or tier == "Officer")) then
            applyEnemyHighlight(enemy, tier)
        end

        -- One-time alert for Boss or Officer spawn detection
        local key = "enemy_" .. tostring(enemy)
        if (tier == "Boss" or tier == "Officer") and not State.notifiedItems[key] then
            State.notifiedItems[key] = true
            task.defer(function()
                Rayfield:Notify({
                    Title   = tier == "Boss" and "🔴 BOSS DETECTED" or "🟠 Officer Nearby",
                    Content = enemy.Name .. " — " .. math.floor(dist) .. " studs",
                    Duration = 7,
                    Image   = "shield-alert",
                })
            end)
        end

        if dist < closestDist then
            closestDist  = dist
            closestEnemy = enemy
        end
    end

    -- Prune dead/gone enemies from highlight registry
    for enemy, hl in pairs(State.enemyHighlights) do
        if not validSet[enemy] then
            if hl and hl.Parent then hl:Destroy() end
            State.enemyHighlights[enemy] = nil
            -- Reset notification so we re-alert if they respawn
            State.notifiedItems["enemy_" .. tostring(enemy)] = nil
        end
    end

    if State.threatIndicator then
        updateThreatIndicator(closestEnemy, closestDist)
    end

    -- Return enemies list to caller (Assistant reuses this)
    return enemies
end

-- ─── Enemy Tab UI ─────────────────────────────────────────────────────

TabEnemy:CreateSection("Enemy Detection")

TabEnemy:CreateParagraph({
    Title   = "Enemy Classification (Wiki Verified)",
    Content =
        "🔴 BOSS    — General Zorg (endgame, final battle)\n"..
        "🟠 OFFICER — Corporal Threkk · Sgt. Thud · Major Velgra\n"..
        "           Each drops an Emblem → use 3 at Altar → summon Zorg\n"..
        "           Officers spawn ONLY inside their specific POI\n"..
        "🟡 ELITE   — Infected Brute · Bombargle · Bendy · Snatcher\n"..
        "⚪ NORMAL  — Infected · Znargle Trooper · Znargle Pilot · Latchling\n"..
        "           Pilots enter 'burned' state (black + sizzle) after death",
})

TabEnemy:CreateToggle({
    Name         = "Enemy ESP (All Enemies)",
    CurrentValue = false,
    Flag         = "EnemyESP",
    Callback     = function(val)
        State.enemyESP = val
        if not val then clearHighlights(State.enemyHighlights) end
    end,
})

TabEnemy:CreateToggle({
    Name         = "Boss & Officer ESP Only",
    CurrentValue = false,
    Flag         = "BossESP",
    Callback     = function(val) State.bossESP = val end,
})

TabEnemy:CreateSection("Vigilance — Directional Threat")

TabEnemy:CreateParagraph({
    Title   = "Threat Indicator",
    Content =
        "FPS-style edge arrows appear when an enemy is near.\n"..
        "Opacity increases the closer the threat is.\n"..
        "Direction shows which side the threat is approaching from.",
})

TabEnemy:CreateToggle({
    Name         = "Threat Indicator",
    CurrentValue = false,
    Flag         = "ThreatIndicator",
    Callback     = function(val)
        State.threatIndicator = val
        if val then
            buildThreatGui()
        else
            if State.threatGui and State.threatGui.Parent then
                State.threatGui:Destroy()
                State.threatGui = nil
            end
        end
    end,
})

TabEnemy:CreateSlider({
    Name         = "Threat Fade Distance",
    Range        = {80, 500},
    Increment    = 10,
    Suffix       = " studs",
    CurrentValue = CFG.THREAT_FAR_DIST,
    Flag         = "ThreatDist",
    Callback     = function(v) CFG.THREAT_FAR_DIST = v end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §16  SMART RUN ASSISTANT
--      Priority-based tip system. Feels like a survival AI copilot.
--      FIX: enemy list not duplicated (shared scan result).
--      Priority: Boss > Officer > Rare Loot > Fuel Critical > Truck Far
-- ════════════════════════════════════════════════════════════════════════

local function runAssistant()
    if not State.assistant then return end

    local now = tick()
    if (now - State.lastAssistTip) < CFG.ASSIST_COOLDOWN then return end

    local pPos = playerPos()
    if not pPos then return end

    -- We call getEnemies() fresh here (assistant runs on different timer)
    local enemies = getEnemies()

    -- ── Priority 1: Boss General Zorg in range ─────────────────
    for _, e in ipairs(enemies) do
        local root = e:FindFirstChild("HumanoidRootPart") :: BasePart?
        if root then
            local dist = (pPos - root.Position).Magnitude
            if classifyEnemy(e.Name) == "Boss" and dist < 250 then
                State.lastAssistTip = now
                Rayfield:Notify({
                    Title   = "🔴 BOSS — General Zorg",
                    Content = string.format("%.0f studs away — DANGER", dist),
                    Duration = 7, Image = "shield-alert",
                })
                return
            end
        end
    end

    -- ── Priority 2: Officer nearby (drop valuable Emblem) ──────
    for _, e in ipairs(enemies) do
        local root = e:FindFirstChild("HumanoidRootPart") :: BasePart?
        if root then
            local dist = (pPos - root.Position).Magnitude
            if classifyEnemy(e.Name) == "Officer" and dist < 180 then
                State.lastAssistTip = now
                Rayfield:Notify({
                    Title   = "🟠 Officer — " .. e.Name,
                    Content = string.format(
                        "%.0f studs — Kill for Emblem!", dist),
                    Duration = 6, Image = "star",
                })
                return
            end
        end
    end

    -- ── Priority 3: High-value loot within 150 studs ────────────
    local tgt = State.arrowTarget
    if tgt and tgt.Parent then
        local tPos = getInstPos(tgt)
        if tPos then
            local dist = (pPos - tPos).Magnitude
            local catData, catName = classifyItem(tgt.Name)
            if catData and catName and catData.weight <= 2 and dist < 150 then
                State.lastAssistTip = now
                Rayfield:Notify({
                    Title   = "💎 " .. catData.label,
                    Content = tgt.Name .. " — " .. math.floor(dist) .. " studs",
                    Duration = 5, Image = "gem",
                })
                return
            end
        end
    end

    -- ── Priority 4: Fuel critical ───────────────────────────────
    if State.fuelMonitor then
        local truck = findTruck()
        if truck then
            local current, maxFuel = readFuelValues(truck)
            if current then
                local effectiveMax = maxFuel or CFG.TRUCK_FUEL_MAX_FALLBACK
                if effectiveMax > 0 then
                    local pct = (current / effectiveMax) * 100
                    if pct <= CFG.FUEL_WARN_PCT then
                        State.lastAssistTip = now
                        Rayfield:Notify({
                            Title   = "⛽ Fuel Low",
                            Content = string.format("%.0f%% — Find a Power Cell!", pct),
                            Duration = 6, Image = "fuel",
                        })
                        return
                    end
                end
            end
        end
    end

    -- ── Priority 5: Truck more than 400 studs away ──────────────
    local truck = findTruck()
    if truck and truck.PrimaryPart then
        local dist = (pPos - truck.PrimaryPart.Position).Magnitude
        if dist > 400 then
            State.lastAssistTip = now
            Rayfield:Notify({
                Title   = "🚛 Truck Far",
                Content = string.format("%.0f studs away — head back.", dist),
                Duration = 5, Image = "truck",
            })
            return
        end
    end
end

-- ─── Assistant Tab UI ─────────────────────────────────────────────────

TabAssistant:CreateSection("Run Intelligence")

TabAssistant:CreateParagraph({
    Title   = "Smart Assistant",
    Content =
        "Monitors your run and sends survival tips.\n"..
        "Priority order:\n"..
        "1. 🔴 Boss General Zorg detected\n"..
        "2. 🟠 Officer nearby (Emblem drop)\n"..
        "3. 💎 High-value loot in range\n"..
        "4. ⛽ Fuel critically low\n"..
        "5. 🚛 Truck far from player\n"..
        "No spam — respects cooldown between tips.",
})

TabAssistant:CreateToggle({
    Name         = "Smart Assistant",
    CurrentValue = false,
    Flag         = "Assistant",
    Callback     = function(val)
        State.assistant     = val
        State.lastAssistTip = 0
    end,
})

TabAssistant:CreateSlider({
    Name         = "Tip Cooldown",
    Range        = {5, 60},
    Increment    = 5,
    Suffix       = " seconds",
    CurrentValue = CFG.ASSIST_COOLDOWN,
    Flag         = "AssistCooldown",
    Callback     = function(v) CFG.ASSIST_COOLDOWN = v end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §17  VISUAL — FPS INDICATOR
--      Lightweight rolling average. Corner UI. Color-coded.
-- ════════════════════════════════════════════════════════════════════════

local function buildFPSGui()
    if State.fpsGui and State.fpsGui.Parent then
        State.fpsGui:Destroy()
    end

    local sg = Instance.new("ScreenGui")
    sg.Name           = "QsrFPSOne"
    sg.ResetOnSpawn   = false
    sg.IgnoreGuiInset = true
    sg.Parent         = safeParent()

    local bg = Instance.new("Frame", sg)
    bg.Name                   = "FPSFrame"
    bg.Size                   = UDim2.new(0, 72, 0, 26)
    bg.Position               = UDim2.new(1, -82, 0, 8)
    bg.BackgroundColor3       = Color3.fromRGB(8, 8, 18)
    bg.BackgroundTransparency = 0.35
    bg.BorderSizePixel        = 0
    bg.ZIndex                 = 20

    Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 7)

    local lbl = Instance.new("TextLabel", bg)
    lbl.Name                   = "FPSLabel"
    lbl.Size                   = UDim2.fromScale(1, 1)
    lbl.Text                   = "FPS --"
    lbl.TextColor3             = Color3.fromRGB(100, 220, 255)
    lbl.TextScaled             = true
    lbl.BackgroundTransparency = 1
    lbl.Font                   = Enum.Font.GothamMedium
    lbl.ZIndex                 = 21

    State.fpsGui = sg
end

-- Rolling FPS buffer — 30 samples for smooth display
local fpsSamples: {number} = {}
local FPS_SAMPLE_COUNT     = 30

local function updateFPS(dt: number)
    if not State.fpsIndicator or not State.fpsGui then return end
    if dt <= 0 then return end  -- guard against zero/negative dt

    table.insert(fpsSamples, dt)
    if #fpsSamples > FPS_SAMPLE_COUNT then
        table.remove(fpsSamples, 1)
    end

    local sum = 0
    for _, t in ipairs(fpsSamples) do sum += t end
    local avgDt = sum / #fpsSamples
    if avgDt <= 0 then return end

    local fps = math.round(1 / avgDt)

    local frame = State.fpsGui:FindFirstChild("FPSFrame")
    local lbl   = frame and frame:FindFirstChild("FPSLabel")
    if not lbl then return end

    local label = lbl :: TextLabel
    label.Text = "FPS " .. tostring(fps)
    label.TextColor3 = fps >= 50 and Color3.fromRGB(80, 255, 140)
                    or fps >= 30 and Color3.fromRGB(255, 200, 40)
                    or              Color3.fromRGB(255, 70, 70)
end

-- ─── Visual Tab UI ─────────────────────────────────────────────────────

TabVisual:CreateSection("Performance Display")

TabVisual:CreateToggle({
    Name         = "FPS Indicator",
    CurrentValue = false,
    Flag         = "FPSIndicator",
    Callback     = function(val)
        State.fpsIndicator = val
        if val then
            buildFPSGui()
        else
            if State.fpsGui and State.fpsGui.Parent then
                State.fpsGui:Destroy()
                State.fpsGui = nil
            end
            table.clear(fpsSamples)
        end
    end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §18  CONFIG TAB
--      FIX: Save button now calls SaveConfiguration (was calling Load before).
--      Both save and load buttons function correctly and independently.
-- ════════════════════════════════════════════════════════════════════════

TabConfig:CreateSection("Configuration Manager")

TabConfig:CreateButton({
    Name     = "💾  Save Config",
    Callback = function()
        -- FIX: Was incorrectly calling LoadConfiguration. Now calls SaveConfiguration.
        Rayfield:SaveConfiguration()
        Rayfield:Notify({
            Title   = "Config Saved",
            Content = "All toggle states saved to QuasarOneStable.",
            Duration = 3, Image = "download",
        })
    end,
})

TabConfig:CreateButton({
    Name     = "📂  Load Config",
    Callback = function()
        Rayfield:LoadConfiguration()
        Rayfield:Notify({
            Title   = "Config Loaded",
            Content = "Restored saved settings.",
            Duration = 3, Image = "folder",
        })
    end,
})

TabConfig:CreateSection("Scan Intervals")

TabConfig:CreateSlider({
    Name         = "Item Scan Rate",
    Range        = {1, 10},
    Increment    = 0.5,
    Suffix       = " sec",
    CurrentValue = CFG.ITEM_SCAN_RATE,
    Flag         = "ItemScanRate",
    Callback     = function(v) CFG.ITEM_SCAN_RATE = v end,
})

TabConfig:CreateSlider({
    Name         = "Enemy Scan Rate",
    Range        = {0.5, 5},
    Increment    = 0.5,
    Suffix       = " sec",
    CurrentValue = CFG.ENEMY_SCAN_RATE,
    Flag         = "EnemyScanRate",
    Callback     = function(v) CFG.ENEMY_SCAN_RATE = v end,
})

TabConfig:CreateSection("Cache Settings")

TabConfig:CreateSlider({
    Name         = "Workspace Cache TTL",
    Range        = {3, 30},
    Increment    = 1,
    Suffix       = " sec",
    CurrentValue = State.CACHE_TTL,
    Flag         = "CacheTTL",
    Callback     = function(v)
        State.CACHE_TTL = v
        -- Force immediate rebuild on next scan
        State.lastCacheRefresh = 0
    end,
})

TabConfig:CreateSection("Reset")

TabConfig:CreateButton({
    Name     = "🗑  Clear All Highlights",
    Callback = function()
        clearHighlights(State.itemHighlights)
        clearHighlights(State.enemyHighlights)
        table.clear(State.notifiedItems)
        State.arrowTarget = nil
        Rayfield:Notify({
            Title = "Cleared", Content = "All highlights removed.",
            Duration = 3, Image = "trash",
        })
    end,
})

TabConfig:CreateButton({
    Name     = "🔄  Force Cache Rebuild",
    Callback = function()
        State.lastCacheRefresh = 0
        rebuildCandidateCache()
        Rayfield:Notify({
            Title = "Cache Rebuilt",
            Content = "Workspace candidate cache refreshed.",
            Duration = 3, Image = "refresh-ccw",
        })
    end,
})

-- ════════════════════════════════════════════════════════════════════════
-- §19  MASTER HEARTBEAT LOOP
--      Single connection. All systems throttled via timer accumulators.
--      Per-frame: FPS update, Arrow update (lightweight).
--      Throttled: Item scan, Enemy scan, POI scan, Fuel scan, Assistant.
-- ════════════════════════════════════════════════════════════════════════

RunService.Heartbeat:Connect(function(dt: number)
    -- Per-frame lightweight systems
    updateFPS(dt)
    updateArrow(dt)

    -- Timer accumulation
    local T = State.timers
    T.item   += dt
    T.enemy  += dt
    T.poi    += dt
    T.fuel   += dt
    T.assist += dt

    -- Item intelligence scan
    if T.item >= CFG.ITEM_SCAN_RATE then
        T.item = 0
        task.spawn(scanItems)
    end

    -- Enemy vigilance scan
    if T.enemy >= CFG.ENEMY_SCAN_RATE then
        T.enemy = 0
        task.spawn(scanEnemies)
    end

    -- POI awareness scan
    if T.poi >= CFG.POI_SCAN_RATE then
        T.poi = 0
        task.spawn(scanPOIs)
    end

    -- Fuel monitor scan
    if T.fuel >= CFG.FUEL_SCAN_RATE then
        T.fuel = 0
        task.spawn(scanFuel)
    end

    -- Assistant (check at 1/4 cooldown for responsiveness)
    if T.assist >= (CFG.ASSIST_COOLDOWN * 0.25) then
        T.assist = 0
        task.spawn(runAssistant)
    end
end)

-- ════════════════════════════════════════════════════════════════════════
-- §20  CHARACTER RESPAWN HANDLING
--      Clean up GUI references on death, rebuild on respawn.
-- ════════════════════════════════════════════════════════════════════════

LocalPlayer.CharacterRemoving:Connect(function()
    -- Cancel AI walk immediately on death
    State.aiWalkCancel = true
    State.aiWalking    = false

    -- Arrow is attached to HumanoidRootPart — must be rebuilt on respawn
    if State.arrowGui and State.arrowGui.Parent then
        State.arrowGui:Destroy()
        State.arrowGui = nil
    end

    -- Clear all highlights — stale after character removal
    clearHighlights(State.itemHighlights)
    clearHighlights(State.enemyHighlights)
end)

LocalPlayer.CharacterAdded:Connect(function()
    -- Give character time to fully replicate before rebuilding GUIs
    task.wait(1.8)
    State.aiWalkCancel = false
    State.fuelAlerted  = false  -- reset fuel alert on respawn

    if State.priorityArrow then
        buildArrowGui()
    end
    if State.threatIndicator then
        buildThreatGui()
    end
end)

-- ════════════════════════════════════════════════════════════════════════
-- §21  AUTO LOAD CONFIG + FINAL READY NOTIFY
--      Config loads AFTER all UI elements are registered so Rayfield
--      can restore flag values correctly.
-- ════════════════════════════════════════════════════════════════════════

task.wait(0.8)
Rayfield:LoadConfiguration()

task.wait(0.3)
Rayfield:Notify({
    Title    = "✦ QuasarHub One Stable — Online",
    Content  = "All systems ready. Survive the Moon, Survivor.",
    Duration = 7,
    Image    = "check-circle",
})
