-- AgilityAddsStamina - UE4SS Entry Point
-- Grants configurable runtime-only Max Stamina bonus based on Agility skill level.

local thisSource = debug.getinfo(1, "S").source:match("^@?(.*)$")
local scriptsDir = thisSource:match("^(.*)[\\/][^\\/]+$") or "."
local modRoot = scriptsDir:match("^(.*)[\\/][^\\/]+$") or "."
package.path = scriptsDir .. "/?.lua;" .. package.path

local ConfigLoader = require("config_loader")
local StaminaScaler = require("stamina_scaler")

local LOG_PREFIX = "[AgilityAddsStamina] "
local CONFIG_PATH = modRoot .. "/config.json"

local cfg, loadErr, warnings = ConfigLoader.Load(CONFIG_PATH)
local state = StaminaScaler.NewState()

local function readFileText(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local content = f:read("*a")
    f:close()
    return content
end

local lastConfigRaw = readFileText(CONFIG_PATH)

local function logInfo(msg)
    print(LOG_PREFIX .. tostring(msg) .. "\n")
end

local function logDebug(msg)
    if cfg and cfg.debug then
        print(LOG_PREFIX .. "[DEBUG] " .. tostring(msg) .. "\n")
    end
end

if loadErr then
    logInfo("Warning: " .. tostring(loadErr) .. " (using defaults)")
end
for _, w in ipairs(warnings or {}) do
    logInfo("Config warning: " .. tostring(w))
end

logInfo(string.format(
    "Loaded (enabled=%s, stamina_per_level=%.2f, start_level=%d, max_bonus=%s)",
    tostring(cfg.enabled),
    cfg.stamina_per_level,
    cfg.start_level,
    tostring(cfg.max_bonus)
))

local function refreshPlayer(reason)
    local character = FindFirstOf("DominionPlayerCharacter")
    if not character or not character:IsValid() then
        logDebug("refreshPlayer(" .. tostring(reason) .. "): no valid DominionPlayerCharacter")
        return
    end

    local skillComp = FindFirstOf("SkillComponent")
    if not skillComp or not skillComp:IsValid() then
        logDebug("refreshPlayer(" .. tostring(reason) .. "): no valid SkillComponent")
        return
    end

    local ok, info = StaminaScaler.ApplyToCharacter(character, skillComp, cfg, state, logInfo)
    if not ok then
        logDebug("refreshPlayer(" .. tostring(reason) .. ") skipped: " .. tostring(info and info.error))
    end
end

local function scheduleRefresh(reason, delayMs)
    if type(ExecuteWithDelay) == "function" then
        ExecuteWithDelay(delayMs or 500, function()
            if type(ExecuteInGameThread) == "function" then
                ExecuteInGameThread(function()
                    refreshPlayer(reason)
                end)
            else
                refreshPlayer(reason)
            end
        end)
    else
        refreshPlayer(reason)
    end
end

local function safeRegisterHook(funcPath, callback)
    if type(RegisterHook) ~= "function" then
        return
    end
    local ok, err = pcall(RegisterHook, funcPath, callback)
    if not ok then
        logDebug("Hook not registered (" .. funcPath .. "): " .. tostring(err))
    else
        logDebug("Hook registered: " .. funcPath)
    end
end

-- Re-apply when player spawns/possesses character
safeRegisterHook("/Script/Engine.PlayerController:ClientRestart", function()
    scheduleRefresh("ClientRestart", 1000)
end)

-- Re-apply immediately when Agility levels up
safeRegisterHook("/Script/Dominion.SkillComponent:BP_OnSkillLevelIncreased", function(_, skillDataParam)
    local skillData = skillDataParam and skillDataParam:get() or nil
    if not skillData or StaminaScaler.IsAgilitySkillData(skillData) then
        scheduleRefresh("BP_OnSkillLevelIncreased", 100)
    end
end)

safeRegisterHook("/Script/Dominion.DominionPlayerCharacter:BP_OnSkillLevelUp", function(_, skillDataParam)
    local skillData = skillDataParam and skillDataParam:get() or nil
    if not skillData or StaminaScaler.IsAgilitySkillData(skillData) then
        scheduleRefresh("BP_OnSkillLevelUp", 100)
    end
end)

-- Re-apply after player death/revive
safeRegisterHook("/Script/Dominion.DominionAttributesComponent:OnOwnerRevived", function()
    scheduleRefresh("OnOwnerRevived", 250)
end)

-- Initial delayed pass (supports hot-reload while already in-game)
scheduleRefresh("Startup", 1500)

local function reloadConfigAndRefresh(reason)
    local raw = readFileText(CONFIG_PATH)
    if raw ~= nil and raw ~= lastConfigRaw then
        lastConfigRaw = raw
        local newCfg, err, newWarnings = ConfigLoader.Load(CONFIG_PATH)
        if err then
            logInfo("Config reload failed (keeping previous config): " .. tostring(err))
            return
        end
        cfg = newCfg
        for _, w in ipairs(newWarnings or {}) do
            logInfo("Config warning: " .. tostring(w))
        end
        logInfo(string.format(
            "Config reloaded (%s): enabled=%s, stamina_per_level=%.2f, start_level=%d, max_bonus=%s",
            tostring(reason),
            tostring(cfg.enabled),
            cfg.stamina_per_level,
            cfg.start_level,
            tostring(cfg.max_bonus)
        ))
        refreshPlayer(reason)
    end
end

-- Event-driven ModMenu reload (zero background polling):
-- ModMenu flushes config.json when the Pause Menu / ModMenu closes.
safeRegisterHook("/Script/Dominion.PauseMenuScreen:Resume", function()
    if type(ExecuteWithDelay) == "function" then
        ExecuteWithDelay(150, function()
            if type(ExecuteInGameThread) == "function" then
                ExecuteInGameThread(function() reloadConfigAndRefresh("PauseMenuResume") end)
            else
                reloadConfigAndRefresh("PauseMenuResume")
            end
        end)
    else
        reloadConfigAndRefresh("PauseMenuResume")
    end
end)

safeRegisterHook("/Script/Engine.PlayerController:SetPause", function(_, bPauseParam)
    local isPaused = bPauseParam and bPauseParam:get()
    if isPaused == false then
        if type(ExecuteWithDelay) == "function" then
            ExecuteWithDelay(150, function()
                if type(ExecuteInGameThread) == "function" then
                    ExecuteInGameThread(function() reloadConfigAndRefresh("Unpause") end)
                else
                    reloadConfigAndRefresh("Unpause")
                end
            end)
        else
            reloadConfigAndRefresh("Unpause")
        end
    end
end)
