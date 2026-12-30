-- ZombieSync MP settings.
--   server    the host's sandbox options, page ZombieSync MP (SandboxVars.ZombieSyncMP): Enabled, Mode,
--             SendIntervalMs, PlayerSendIntervalMs, SendBudgetKBps, StallBufferMs, SyncPlayers, FollowAttacks, FixEating, and the
--             re-sync values (when a copy that is not where it should be is put there): SnapDistance, ResyncDistance,
--             StuckDistance, ResyncDelayMs, StillRadius, UndoJumpTiles, JumpErrorTiles, SendGapMs, FloorFixMs. The same
--             for everyone; the host (or an admin in a running game, Admin > Sandbox options) changes them, the server
--             sends them to every client, and this file applies them within 2 s (B42 has no Lua event for a sandbox
--             change, so it looks every 2 s).
--   personal  Options > Mods > ZombieSync MP: only this player's diagnostics (stats lines in console.txt).
-- Outside a server (main menu, single player), or on a server without the ZombieSync MP page (an older version of
-- the mod there), the global values come from Zomboid/ZombieSyncMP.properties or the built-in defaults.
-- Values go to the Java side (ZombieSync_set) and apply at once. After the first apply only values that changed are
-- sent again, so a change of one setting touches nothing else. Keys saved by older versions of the personal page
-- (enabled, mode, use, sendIntervalMs, ... in Zomboid/Lua/ModOptions.ini) are not read by anything any more.
if not PZAPI or not PZAPI.ModOptions then return end

local MODES = { "balanced", "smooth", "realtime", "steady" }
local ORDER = { "enabled", "mode", "sendBoost", "sendIntervalMs", "playerSendIntervalMs", "sendBudgetKBps", "maxDelayMs",
    "syncPlayers", "followAttacks", "fixEating", "logStats", "statsIntervalSec",
    "snapDistance", "blockedDistance", "stuckDistance", "blockedMs", "stillRadius", "undoJumpTiles", "jumpErrorTiles",
    "sendGapMs", "floorFixMs" }

-- re-sync values: Java key, sandbox option, min, max, default (the Java side clamps again)
local RESYNC = {
    { "snapDistance",    "SnapDistance",    1.0,  20.0,  4.0  },
    { "blockedDistance", "ResyncDistance",  0.1,  5.0,   0.5  },
    { "stuckDistance",   "StuckDistance",   0.05, 5.0,   0.35 },
    { "blockedMs",       "ResyncDelayMs",   100,  5000,  600  },
    { "stillRadius",     "StillRadius",     0.05, 1.0,   0.2  },
    { "undoJumpTiles",   "UndoJumpTiles",   0.1,  5.0,   0.5  },
    { "jumpErrorTiles",  "JumpErrorTiles",  0.1,  5.0,   1.0  },
    { "sendGapMs",       "SendGapMs",       50,   1000,  150  },
    { "floorFixMs",      "FloorFixMs",      0,    10000, 1000 },
}

-- which of the re-sync values are whole numbers on the sandbox page (sent without decimals)
local RESYNC_INT = { blockedMs = true, sendGapMs = true, floorFixMs = true }

local function javaLoaded()
    return type(ZombieSync_get) == "function" and type(ZombieSync_set) == "function"
end

local function javaGet(key)
    if not javaLoaded() then return nil end
    local ok, value = pcall(ZombieSync_get, key)
    if ok and value ~= nil then return tostring(value) end
    return nil
end

local function javaSet(key, value)
    if javaGet(key) == value then return true end
    local ok, accepted = pcall(ZombieSync_set, key, value)
    return ok and accepted == true
end

local function intString(v)
    return string.format("%d", math.floor((tonumber(v) or 0) + 0.5))
end

local function clamp(v, lo, hi, default)
    v = tonumber(v) or default
    return math.max(lo, math.min(hi, v))
end

local function startupNumber(key, default)
    return tonumber(javaGet("startup." .. key)) or default
end

local options = PZAPI.ModOptions:create("ZombieSyncMP", "ZombieSync MP")
options:addDescription(javaLoaded() and "UI_ZS_Info" or "UI_ZS_NotLoaded")
-- defaults: the file's values (Zomboid/ZombieSyncMP.properties), until the player saves this page
local logStats = options:addTickBox("logStats", "UI_ZS_LogStats", javaGet("startup.logStats") ~= "false", "UI_ZS_LogStats_tt")
local statsInterval = options:addSlider("statsIntervalSec", "UI_ZS_StatsInterval", 5, 600, 5,
    clamp(startupNumber("statsIntervalSec", 30), 5, 600, 30))

local function bool(v, default)
    if v == true or v == "true" then return true end
    if v == false or v == "false" then return false end
    return default
end

-- the host's values on a server; nil in single player / main menu or if the server has no ZombieSync MP page
local function serverValues()
    if not isClient() then return nil end
    local sv = SandboxVars and SandboxVars.ZombieSyncMP
    if type(sv) ~= "table" then return nil end
    local sendIntervalMs = clamp(sv.SendIntervalMs, 20, 200, 50)
    local v = {
        enabled = bool(sv.Enabled, true),
        mode = MODES[tonumber(sv.Mode)] or "balanced",
        -- 200 ms is vanilla's own rate: no boost needed
        sendBoost = sendIntervalMs < 200,
        sendIntervalMs = sendIntervalMs,
        playerSendIntervalMs = clamp(sv.PlayerSendIntervalMs, 20, 200, 100),
        sendBudgetKBps = clamp(sv.SendBudgetKBps, 8, 4096, 256),
        stallBufferMs = clamp(sv.StallBufferMs, 300, 4000, 1500),
        syncPlayers = bool(sv.SyncPlayers, true),
        followAttacks = bool(sv.FollowAttacks, true),
        fixEating = bool(sv.FixEating, true),
    }
    for _, r in ipairs(RESYNC) do
        v[r[1]] = clamp(sv[r[2]], r[3], r[4], r[5])
    end
    return v
end

local function globalValues()
    local srv = serverValues()
    if srv then return srv, "server" end
    local v = {
        enabled = javaGet("startup.enabled") ~= "false",
        mode = javaGet("startup.mode") or "balanced",
        sendBoost = javaGet("startup.sendBoost") ~= "false",
        sendIntervalMs = startupNumber("sendIntervalMs", 50),
        playerSendIntervalMs = startupNumber("playerSendIntervalMs", 100),
        sendBudgetKBps = startupNumber("sendBudgetKBps", 256),
        stallBufferMs = startupNumber("maxDelayMs", 1500),
        syncPlayers = javaGet("startup.syncPlayers") ~= "false",
        followAttacks = javaGet("startup.followAttacks") ~= "false",
        fixEating = javaGet("startup.fixEating") ~= "false",
    }
    for _, r in ipairs(RESYNC) do
        v[r[1]] = startupNumber(r[1], r[5])
    end
    return v, "local"
end

local sent = {}  -- key -> value last sent to the Java side
local lastLine

local function numberString(key, v)
    v = tonumber(v) or 0
    if RESYNC_INT[key] then return intString(v) end
    -- Java's String.valueOf(double) form ("4.0", "0.35"), so an unchanged value compares equal and is not re-sent
    local s = string.format("%.3f", v):gsub("0+$", "")
    if s:sub(-1) == "." then s = s .. "0" end
    return s
end

local function applySettings(all)
    if not javaLoaded() then return end
    local g, source = globalValues()
    local v = {
        enabled = tostring(g.enabled),
        mode = g.mode,
        sendBoost = tostring(g.sendBoost),
        sendIntervalMs = intString(g.sendIntervalMs),
        playerSendIntervalMs = intString(g.playerSendIntervalMs),
        sendBudgetKBps = intString(g.sendBudgetKBps),
        maxDelayMs = intString(g.stallBufferMs),
        syncPlayers = tostring(g.syncPlayers),
        followAttacks = tostring(g.followAttacks),
        fixEating = tostring(g.fixEating),
        logStats = tostring(logStats:getValue()),
        statsIntervalSec = intString(statsInterval:getValue()),
    }
    for _, r in ipairs(RESYNC) do
        v[r[1]] = numberString(r[1], g[r[1]])
    end
    for _, k in ipairs(ORDER) do
        if all or sent[k] ~= v[k] then
            javaSet(k, v[k])
            sent[k] = v[k]
        end
    end
    local line = "[ZombieSync] settings (" .. source .. "): enabled=" .. v.enabled .. " mode=" .. v.mode
        .. " sendIntervalMs=" .. v.sendIntervalMs .. " playerSendIntervalMs=" .. v.playerSendIntervalMs
        .. " sendBudgetKBps=" .. v.sendBudgetKBps
        .. " stallBufferMs=" .. v.maxDelayMs .. " syncPlayers=" .. v.syncPlayers .. " followAttacks=" .. v.followAttacks
        .. " fixEating=" .. v.fixEating .. " | personal: logStats=" .. v.logStats .. " statsIntervalSec=" .. v.statsIntervalSec
        .. " | resync: snapDistance=" .. v.snapDistance .. " blockedDistance=" .. v.blockedDistance
        .. " stuckDistance=" .. v.stuckDistance .. " blockedMs=" .. v.blockedMs .. " stillRadius=" .. v.stillRadius
        .. " undoJumpTiles=" .. v.undoJumpTiles .. " jumpErrorTiles=" .. v.jumpErrorTiles
        .. " sendGapMs=" .. v.sendGapMs .. " floorFixMs=" .. v.floorFixMs
    if line ~= lastLine then
        lastLine = line
        print(line)
    end
end

options.apply = function() applySettings(false) end
Events.OnMainMenuEnter.Add(function() applySettings(true) end)
Events.OnGameStart.Add(function() applySettings(true) end)

-- no event fires when an admin changes sandbox options in a running game: look every 2 s
local nextCheck = 0
Events.OnTick.Add(function()
    local now = getTimestampMs()
    if now < nextCheck then return end
    nextCheck = now + 2000
    applySettings(false)
end)
