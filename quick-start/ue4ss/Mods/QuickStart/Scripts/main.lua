-- QuickStart - Pure UE4SS Lua Intro Skipper & First-Launch Auto-Start
-- Skips startup splash screens, intro trailer, and Press Start screen without
-- modifying any cooked .pak/.ucas/.utoc assets (so gameplay systems like magic
-- attacks remain completely untouched).

local M = {}

local MOD_TAG = "[QuickStart]"

local DEFAULT_CONFIG = {
    Enabled = true,
    SkipAnimatedSplashes = true,
    SkipTrailer = true,
    SkipStartSplash = true,
    AutoStartFirstLaunch = false,
    AutoStartCharacterIndex = 0,
    AutoStartCharacterName = "",
    AutoStartWorldIndex = 0,
    AutoStartWorldName = "",
    AutoStartDelayMs = 500,
    DebugLogging = false,
}

M.Config = {}
M.State = {
    initialized = false,
    inGameplay = false,
    autoStartState = "idle", -- "idle" | "landing" | "char_select" | "world_select" | "done"
    processedWidgets = {},
    skipAttempts = {},
    maxSkipAttempts = 8,
    pollCount = 0,
    maxIdlePolls = 300, -- 30 seconds at 100ms before stopping
    hooksRegistered = false,
}

local function CopyDefaults()
    local out = {}
    for k, v in pairs(DEFAULT_CONFIG) do
        out[k] = v
    end
    return out
end

function M.Log(msg)
    print(string.format("%s %s\n", MOD_TAG, tostring(msg)))
end

function M.DebugLog(msg)
    if M.Config.DebugLogging then
        print(string.format("%s [DEBUG] %s\n", MOD_TAG, tostring(msg)))
    end
end

function M.Warn(msg)
    print(string.format("%s [WARN] %s\n", MOD_TAG, tostring(msg)))
end

function M.IsValidUObject(obj)
    if obj == nil then
        return false
    end
    local ok, valid = pcall(function()
        return obj:IsValid()
    end)
    if ok and type(valid) == "boolean" then
        return valid
    end
    -- Fallback for plain Lua mock tables that do not define IsValid
    return type(obj) == "table" and obj.IsValid == nil
end

function M.SafeCall(obj, methodName, ...)
    if not M.IsValidUObject(obj) then
        return false, "invalid object"
    end
    local args = { ... }
    local okCall, res = pcall(function()
        return obj[methodName](obj, table.unpack(args))
    end)
    if not okCall then
        return false, res
    end
    return true, res
end

function M.IsWidgetVisible(widget)
    if not M.IsValidUObject(widget) then
        return false
    end
    local ok, vis = M.SafeCall(widget, "IsVisible")
    if ok and type(vis) == "boolean" then
        return vis
    end
    return true
end

function M.CanAttemptSkip(widget, tag)
    local key = M.GetWidgetKey(widget)
    if not key then
        return false
    end
    local fullKey = tostring(tag or "skip") .. ":" .. key
    local count = M.State.skipAttempts[fullKey] or 0
    if count >= M.State.maxSkipAttempts then
        return false
    end
    M.State.skipAttempts[fullKey] = count + 1
    return true, count + 1
end

function M.GetWidgetKey(widget)
    if not M.IsValidUObject(widget) then
        return nil
    end
    local okAddr, addr = M.SafeCall(widget, "GetAddress")
    if okAddr and addr ~= nil then
        local s = tostring(addr)
        if s ~= "" and s ~= "0" then
            return s
        end
    end
    local okName, fullName = M.SafeCall(widget, "GetFullName")
    if okName and fullName ~= nil then
        local s = tostring(fullName)
        if s ~= "" then
            return s
        end
    end
    return tostring(widget)
end

function M.MarkProcessed(widget, tag)
    local key = M.GetWidgetKey(widget)
    if not key then
        return false
    end
    local fullKey = tostring(tag or "skip") .. ":" .. key
    if M.State.processedWidgets[fullKey] then
        return false
    end
    M.State.processedWidgets[fullKey] = true
    return true
end

function M.IsProcessed(widget, tag)
    local key = M.GetWidgetKey(widget)
    if not key then
        return false
    end
    return M.State.processedWidgets[tostring(tag or "skip") .. ":" .. key] == true
end

function M.ParseBool(val, defaultVal)
    if val == nil then
        return defaultVal
    end
    local s = tostring(val):lower():match("^%s*(.-)%s*$")
    if s == "1" or s == "true" or s == "yes" or s == "on" then
        return true
    end
    if s == "0" or s == "false" or s == "no" or s == "off" then
        return false
    end
    return defaultVal
end

function M.ParseInt(val, defaultVal, minVal, maxVal)
    local n = tonumber(val)
    if not n then
        return defaultVal
    end
    n = math.floor(n)
    if minVal ~= nil and n < minVal then
        n = minVal
    end
    if maxVal ~= nil and n > maxVal then
        n = maxVal
    end
    return n
end

function M.ResolveConfigPath()
    if _G.MOD_ROOT and type(_G.MOD_ROOT) == "string" and _G.MOD_ROOT ~= "" then
        return _G.MOD_ROOT .. "/config.txt"
    end
    local info = debug.getinfo(1, "S")
    local src = info and info.source and info.source:match("^@?(.*)$") or ""
    local scriptsDir = src:match("^(.*)[\\/][^\\/]+$")
    if scriptsDir then
        local modDir = scriptsDir:match("^(.*)[\\/][^\\/]+$")
        if modDir then
            return modDir .. "/config.txt"
        end
    end
    return "Mods/QuickStart/config.txt"
end

function M.ParseConfigContent(content)
    local cfg = CopyDefaults()
    if type(content) ~= "string" then
        return cfg
    end
    for line in content:gmatch("[^\r\n]+") do
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and not trimmed:match("^#") and not trimmed:match("^;") then
            local key, val = trimmed:match("^([^=]+)=(.*)$")
            if key and val ~= nil then
                key = key:match("^%s*(.-)%s*$")
                val = val:match("^%s*(.-)%s*$")
                if key == "Enabled" then
                    cfg.Enabled = M.ParseBool(val, cfg.Enabled)
                elseif key == "SkipAnimatedSplashes" then
                    cfg.SkipAnimatedSplashes = M.ParseBool(val, cfg.SkipAnimatedSplashes)
                elseif key == "SkipTrailer" then
                    cfg.SkipTrailer = M.ParseBool(val, cfg.SkipTrailer)
                elseif key == "SkipStartSplash" then
                    cfg.SkipStartSplash = M.ParseBool(val, cfg.SkipStartSplash)
                elseif key == "AutoStartFirstLaunch" then
                    cfg.AutoStartFirstLaunch = M.ParseBool(val, cfg.AutoStartFirstLaunch)
                elseif key == "AutoStartCharacterIndex" then
                    cfg.AutoStartCharacterIndex = M.ParseInt(val, cfg.AutoStartCharacterIndex, 0, 100)
                elseif key == "AutoStartCharacterName" then
                    cfg.AutoStartCharacterName = val
                elseif key == "AutoStartWorldIndex" then
                    cfg.AutoStartWorldIndex = M.ParseInt(val, cfg.AutoStartWorldIndex, 0, 100)
                elseif key == "AutoStartWorldName" then
                    cfg.AutoStartWorldName = val
                elseif key == "AutoStartDelayMs" then
                    cfg.AutoStartDelayMs = M.ParseInt(val, cfg.AutoStartDelayMs, 0, 10000)
                elseif key == "DebugLogging" then
                    cfg.DebugLogging = M.ParseBool(val, cfg.DebugLogging)
                end
            end
        end
    end
    return cfg
end

function M.LoadConfig(configPath)
    local path = configPath or M.ResolveConfigPath()
    local file = io.open(path, "r")
    if not file then
        M.Config = CopyDefaults()
        M.DebugLog("Config file not found at " .. tostring(path) .. "; using defaults.")
        return M.Config
    end
    local content = file:read("*a")
    file:close()
    M.Config = M.ParseConfigContent(content)
    return M.Config
end

function M.SafeRunInGameThread(fn)
    if type(fn) ~= "function" then
        return false
    end
    local runner = function()
        local ok, err = pcall(fn)
        if not ok then
            M.Warn("GameThread callback error: " .. tostring(err))
        end
    end
    if type(ExecuteInGameThread) == "function" then
        ExecuteInGameThread(runner)
    else
        runner()
    end
    return true
end

function M.SafeDelay(delayMs, fn)
    if type(fn) ~= "function" then
        return false
    end
    local ms = M.ParseInt(delayMs, 0, 0, 60000)
    if ms > 0 and type(ExecuteWithDelay) == "function" then
        ExecuteWithDelay(ms, function()
            M.SafeRunInGameThread(fn)
        end)
    else
        M.SafeRunInGameThread(fn)
    end
    return true
end

function M.TrySkipAnimatedSplash(widget)
    if not M.Config.Enabled or not M.Config.SkipAnimatedSplashes then
        return false
    end
    if not M.IsValidUObject(widget) or not M.IsWidgetVisible(widget) then
        return false
    end
    local canAttempt, attemptNum = M.CanAttemptSkip(widget, "animated_splash")
    if not canAttempt then
        return false
    end

    pcall(function()
        widget.DisplayDuration = 0.0
    end)

    local ok, err = M.SafeCall(widget, "Skip")
    if not ok then
        M.Warn("Failed to skip animated splash: " .. tostring(err))
        return false
    end
    M.MarkProcessed(widget, "animated_splash")
    if attemptNum == 1 then
        M.Log("Skipped animated splash: " .. tostring(M.GetWidgetKey(widget)))
    end
    return true
end

function M.TrySkipTrailer(widget)
    if not M.Config.Enabled or not M.Config.SkipTrailer then
        return false
    end
    if not M.IsValidUObject(widget) or not M.IsWidgetVisible(widget) then
        return false
    end
    local canAttempt, attemptNum = M.CanAttemptSkip(widget, "trailer")
    if not canAttempt then
        return false
    end

    local ok, err = M.SafeCall(widget, "OnSkip")
    M.SafeCall(widget, "OnOutAnimationFinished")
    if not ok then
        M.Warn("Failed to skip trailer screen: " .. tostring(err))
        return false
    end
    M.MarkProcessed(widget, "trailer")
    if attemptNum == 1 then
        M.Log("Skipped intro trailer: " .. tostring(M.GetWidgetKey(widget)))
    end
    return true
end

function M.TrySkipDomVideoPlayerWidget(widget)
    if not M.Config.Enabled or not M.Config.SkipTrailer or M.State.inGameplay then
        return false
    end
    if not M.IsValidUObject(widget) or not M.IsWidgetVisible(widget) then
        return false
    end
    local video = nil
    pcall(function()
        video = widget.VideoToPlay
    end)
    if not M.IsValidUObject(video) then
        return false
    end
    local url = M.ReadStringField(video, { "URL" })
    if not M.IsStartupVideoUrl(url) then
        return false
    end
    local canAttempt, attemptNum = M.CanAttemptSkip(widget, "dom_video")
    if not canAttempt then
        return false
    end

    local ok = M.SafeCall(widget, "StopVideo")
    if not ok then
        return false
    end
    M.MarkProcessed(widget, "dom_video")
    if attemptNum == 1 then
        M.Log("Stopped DomVideoPlayerWidget startup video: " .. tostring(url))
    end
    return true
end

local STARTUP_VIDEO_PATTERNS = {
    "jagexlogo",
    "video_trailer",
    "splash",
    "unreal",
}

function M.IsStartupVideoUrl(url)
    if type(url) ~= "string" or url == "" then
        return false
    end
    local lower = url:lower()
    for _, pat in ipairs(STARTUP_VIDEO_PATTERNS) do
        if lower:find(pat, 1, true) then
            return true
        end
    end
    return false
end

function M.TrySkipBinkStartupVideo(player)
    if not M.Config.Enabled or not M.Config.SkipTrailer or M.State.inGameplay then
        return false
    end
    if not M.IsValidUObject(player) then
        return false
    end
    local url = M.ReadStringField(player, { "URL" })
    if not M.IsStartupVideoUrl(url) then
        return false
    end
    -- Only stop if actively playing; never call Close() on shared UBinkMediaPlayer assets
    local okPlaying, isPlaying = M.SafeCall(player, "IsPlaying")
    if okPlaying and isPlaying == false then
        return false
    end
    local canAttempt, attemptNum = M.CanAttemptSkip(player, "bink_video")
    if not canAttempt then
        return false
    end

    local okStop = M.SafeCall(player, "Stop")
    if not okStop then
        return false
    end
    M.MarkProcessed(player, "bink_video")
    if attemptNum == 1 then
        M.Log("Stopped startup video: " .. tostring(url))
    end
    return true
end

function M.TrySkipStartSplash(widget)
    if not M.Config.Enabled or not M.Config.SkipStartSplash then
        return false
    end
    if not M.IsValidUObject(widget) or not M.IsWidgetVisible(widget) then
        return false
    end
    local canAttempt, attemptNum = M.CanAttemptSkip(widget, "start_splash")
    if not canAttempt then
        return false
    end

    local ok, err = M.SafeCall(widget, "GoToMainMenu")
    if not ok then
        M.Warn("Failed to skip start splash: " .. tostring(err))
        return false
    end
    M.MarkProcessed(widget, "start_splash")
    if attemptNum == 1 then
        M.Log("Skipped Press Start splash: " .. tostring(M.GetWidgetKey(widget)))
    end
    if not M.Config.AutoStartFirstLaunch then
        M.State.inGameplay = true -- intro complete; stop background poller
    end
    return true
end

function M.GetArrayLength(arr)
    if arr == nil then
        return 0
    end
    local okNum, num = pcall(function()
        if arr.GetArrayNum ~= nil then
            return arr:GetArrayNum()
        end
        return #arr
    end)
    if okNum and type(num) == "number" then
        return num
    end
    return 0
end

function M.ReadStringField(obj, fieldNames)
    if obj == nil then
        return nil
    end
    for _, field in ipairs(fieldNames) do
        local ok, val = pcall(function()
            local v = obj[field]
            if v ~= nil then
                if type(v) ~= "string" and v.ToString ~= nil then
                    return v:ToString()
                end
                return tostring(v)
            end
            return nil
        end)
        if ok and type(val) == "string" and val ~= "" then
            return val
        end
    end
    return nil
end

function M.ResolveCharacterIndex(savedCharacters, targetName, fallbackIndex)
    local count = M.GetArrayLength(savedCharacters)
    if count <= 0 then
        return nil
    end
    if type(targetName) == "string" and targetName ~= "" then
        local needle = targetName:lower()
        for i = 1, count do
            local entry = savedCharacters[i]
            local name = M.ReadStringField(entry, { "DisplaySlotName", "CharacterName", "Name" })
            if name and name:lower():find(needle, 1, true) then
                return i - 1
            end
        end
    end
    local idx = M.ParseInt(fallbackIndex, 0, 0, count - 1)
    return idx
end

function M.ResolveWorldSelection(savedWorlds, targetName, fallbackIndex)
    local count = M.GetArrayLength(savedWorlds)
    if count <= 0 then
        return nil, nil
    end
    if type(targetName) == "string" and targetName ~= "" then
        local needle = targetName:lower()
        for i = 1, count do
            local entry = savedWorlds[i]
            local name = M.ReadStringField(entry, { "WorldName", "DisplayName", "Name", "SessionName" })
            if name and name:lower():find(needle, 1, true) then
                return entry, i - 1
            end
        end
    end
    local idx = M.ParseInt(fallbackIndex, 0, 0, count - 1)
    return savedWorlds[idx + 1], idx
end

function M.TryAutoStartLanding(widget)
    if not M.Config.Enabled or not M.Config.AutoStartFirstLaunch then
        return false
    end
    if M.State.autoStartState == "done" then
        return false
    end
    if not M.IsValidUObject(widget) then
        return false
    end
    if not M.MarkProcessed(widget, "autostart_landing") then
        return false
    end

    M.State.autoStartState = "landing"
    M.SafeDelay(M.Config.AutoStartDelayMs, function()
        if not M.IsValidUObject(widget) or M.State.autoStartState == "done" then
            return
        end
        local ok, err = M.SafeCall(widget, "GoToCharacterIfReady")
        if not ok then
            ok, err = M.SafeCall(widget, "UpdatesSavesAndGoToCharacter")
        end
        if not ok then
            M.Warn("Auto-start landing failed: " .. tostring(err))
        else
            M.Log("Auto-start advanced from Landing screen.")
        end
    end)
    return true
end

function M.TriggerButtonClick(button)
    if not M.IsValidUObject(button) then
        return false
    end
    if M.SafeCall(button, "HandleButtonClicked") then
        return true
    end
    if M.SafeCall(button, "NativeOnClicked") then
        return true
    end
    if M.SafeCall(button, "Press") then
        return true
    end
    return false
end

function M.TryAutoStartCharacterSelect(widget)
    if not M.Config.Enabled or not M.Config.AutoStartFirstLaunch then
        return false
    end
    if M.State.autoStartState == "done" then
        return false
    end
    if not M.IsValidUObject(widget) then
        return false
    end

    local charScreen = nil
    pcall(function()
        charScreen = widget.Character
    end)
    if not M.IsValidUObject(charScreen) then
        return false
    end

    local savedChars = nil
    pcall(function()
        savedChars = charScreen.SavedCharacters
    end)
    local targetIdx = M.ResolveCharacterIndex(
        savedChars,
        M.Config.AutoStartCharacterName,
        M.Config.AutoStartCharacterIndex
    )
    if targetIdx == nil then
        return false
    end

    if not M.MarkProcessed(widget, "autostart_char") then
        return false
    end

    M.State.autoStartState = "char_select"
    M.SafeDelay(M.Config.AutoStartDelayMs, function()
        if not M.IsValidUObject(widget) or not M.IsValidUObject(charScreen) or M.State.autoStartState == "done" then
            return
        end
        pcall(function()
            local selector = charScreen.CharacterSelectorWidget
            if M.IsValidUObject(selector) then
                M.SafeCall(selector, "OnRowClicked", targetIdx)
            end
        end)
        local confirmed = false
        pcall(function()
            confirmed = M.TriggerButtonClick(widget.Button_Confirm)
        end)
        M.DebugLog("Auto-start selected character index " .. tostring(targetIdx) .. " (confirmed=" .. tostring(confirmed) .. ").")
    end)
    return true
end

function M.TryAutoStartWorldsScreen(widget)
    if not M.Config.Enabled or not M.Config.AutoStartFirstLaunch then
        return false
    end
    if M.State.autoStartState == "done" then
        return false
    end
    if not M.IsValidUObject(widget) then
        return false
    end

    local worlds = nil
    pcall(function()
        worlds = widget.SavedGamesData
        if M.GetArrayLength(worlds) == 0 then
            worlds = widget.AllSessionsData
        end
    end)

    local targetWorld, targetIdx = M.ResolveWorldSelection(
        worlds,
        M.Config.AutoStartWorldName,
        M.Config.AutoStartWorldIndex
    )
    if not M.IsValidUObject(targetWorld) then
        return false
    end

    if not M.MarkProcessed(widget, "autostart_world") then
        return false
    end

    M.State.autoStartState = "world_select"
    M.SafeDelay(M.Config.AutoStartDelayMs, function()
        if not M.IsValidUObject(widget) or not M.IsValidUObject(targetWorld) or M.State.autoStartState == "done" then
            return
        end
        M.SafeCall(widget, "OnWorldListItemSelectionChanged", targetWorld)
        local ok, err = M.SafeCall(widget, "StartGamePressed")
        if not ok then
            M.Warn("Auto-start world launch failed: " .. tostring(err))
            return
        end
        M.State.autoStartState = "done"
        M.Log("Auto-started saved world index " .. tostring(targetIdx) .. " on first launch.")
    end)
    return true
end

function M.CheckInGameplay()
    if type(FindFirstOf) ~= "function" then
        return false
    end
    local ok, pawn = pcall(function()
        return FindFirstOf("DominionPlayerCharacter")
    end)
    if ok and M.IsValidUObject(pawn) then
        M.State.inGameplay = true
        if M.State.autoStartState ~= "done" then
            M.State.autoStartState = "done"
        end
        return true
    end
    return false
end

function M.ScanMenuWidgets()
    if not M.Config.Enabled then
        return false
    end
    if M.CheckInGameplay() then
        return false
    end
    if type(FindAllOf) ~= "function" then
        return false
    end

    local acted = false

    local function scanClass(className, handler)
        local ok, list = pcall(function()
            return FindAllOf(className)
        end)
        if not ok or type(list) ~= "table" then
            return
        end
        for _, obj in ipairs(list) do
            if handler(obj) then
                acted = true
            end
        end
    end

    if M.Config.SkipAnimatedSplashes then
        scanClass("MainMenuAnimatedSplashScreen", M.TrySkipAnimatedSplash)
    end
    if M.Config.SkipTrailer then
        scanClass("MainMenuTrailerScreen", M.TrySkipTrailer)
        scanClass("DomVideoPlayerWidget", M.TrySkipDomVideoPlayerWidget)
    end
    if M.Config.SkipStartSplash then
        scanClass("MainMenuSplashScreen", M.TrySkipStartSplash)
    end
    if M.Config.AutoStartFirstLaunch and M.State.autoStartState ~= "done" then
        scanClass("MainMenuLandingScreen", M.TryAutoStartLanding)
        scanClass("MainMenuCharacterSelect", M.TryAutoStartCharacterSelect)
        scanClass("MainMenuGameWorldsScreen", M.TryAutoStartWorldsScreen)
    end

    return acted
end

function M.RegisterHooks()
    if M.State.hooksRegistered then
        return false
    end
    if type(NotifyOnNewObject) ~= "function" then
        return false
    end

    local function hookClass(fullClassPath, handler)
        local ok, err = pcall(function()
            NotifyOnNewObject(fullClassPath, function(obj)
                M.SafeRunInGameThread(function()
                    handler(obj)
                end)
            end)
        end)
        if not ok then
            M.Warn("NotifyOnNewObject failed for " .. tostring(fullClassPath) .. ": " .. tostring(err))
        end
    end

    hookClass("/Script/Dominion.MainMenuAnimatedSplashScreen", M.TrySkipAnimatedSplash)
    hookClass("/Script/Dominion.MainMenuTrailerScreen", M.TrySkipTrailer)
    hookClass("/Script/Dominion.DomVideoPlayerWidget", M.TrySkipDomVideoPlayerWidget)
    hookClass("/Script/Dominion.MainMenuSplashScreen", M.TrySkipStartSplash)
    hookClass("/Script/Dominion.MainMenuLandingScreen", M.TryAutoStartLanding)
    hookClass("/Script/Dominion.MainMenuCharacterSelect", M.TryAutoStartCharacterSelect)
    hookClass("/Script/Dominion.MainMenuGameWorldsScreen", M.TryAutoStartWorldsScreen)

    M.State.hooksRegistered = true
    return true
end

function M.StartMenuPoller()
    if type(LoopAsync) ~= "function" then
        return false
    end
    LoopAsync(100, function()
        if not M.Config.Enabled or M.State.inGameplay then
            return true -- stop polling once disabled or in gameplay
        end
        M.State.pollCount = M.State.pollCount + 1
        if M.State.pollCount > M.State.maxIdlePolls then
            M.DebugLog("Menu poller reached idle limit; stopping background poll.")
            return true
        end
        M.SafeRunInGameThread(function()
            M.ScanMenuWidgets()
        end)
        return false
    end)
    return true
end

function M.ResetState()
    M.State.initialized = false
    M.State.inGameplay = false
    M.State.autoStartState = "idle"
    M.State.processedWidgets = {}
    M.State.skipAttempts = {}
    M.State.pollCount = 0
    M.State.hooksRegistered = false
end

function M.Init(configPath)
    M.LoadConfig(configPath)
    M.State.initialized = true
    if not M.Config.Enabled then
        M.Log("Disabled via config.txt.")
        return false
    end
    M.RegisterHooks()
    M.SafeRunInGameThread(function()
        M.ScanMenuWidgets()
    end)
    M.StartMenuPoller()
    M.Log("Initialized (SkipAnimatedSplashes=" .. tostring(M.Config.SkipAnimatedSplashes)
        .. ", SkipTrailer=" .. tostring(M.Config.SkipTrailer)
        .. ", SkipStartSplash=" .. tostring(M.Config.SkipStartSplash)
        .. ", AutoStartFirstLaunch=" .. tostring(M.Config.AutoStartFirstLaunch) .. ").")
    return true
end

_G.QuickStart = M

if not _G.QUICK_START_TEST_MODE then
    M.Init()
end

return M
