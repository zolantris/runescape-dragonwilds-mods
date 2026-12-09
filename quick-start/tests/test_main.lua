local T = require("test_harness")
local Mock = require("ue4ss_mock")
local QuickStart = require("main")

local function ResetAll()
    Mock.Reset()
    QuickStart.ResetState()
    QuickStart.Config = QuickStart.ParseConfigContent("")
end

T.Test("ParseBool handles truthy, falsy, and invalid values", function()
    ResetAll()
    T.AssertTrue(QuickStart.ParseBool("1", false))
    T.AssertTrue(QuickStart.ParseBool("true", false))
    T.AssertTrue(QuickStart.ParseBool("YES", false))
    T.AssertTrue(QuickStart.ParseBool(" on ", false))
    T.AssertFalse(QuickStart.ParseBool("0", true))
    T.AssertFalse(QuickStart.ParseBool("false", true))
    T.AssertFalse(QuickStart.ParseBool("no", true))
    T.AssertFalse(QuickStart.ParseBool("off", true))
    T.AssertTrue(QuickStart.ParseBool("invalid", true))
    T.AssertFalse(QuickStart.ParseBool(nil, false))
end)

T.Test("ParseInt clamps bounds and falls back on non-numeric", function()
    ResetAll()
    T.AssertEq(QuickStart.ParseInt("5", 0, 0, 10), 5)
    T.AssertEq(QuickStart.ParseInt("-3", 0, 0, 10), 0)
    T.AssertEq(QuickStart.ParseInt("99", 0, 0, 10), 10)
    T.AssertEq(QuickStart.ParseInt("abc", 7, 0, 10), 7)
end)

T.Test("ParseConfigContent parses all config keys and ignores comments", function()
    ResetAll()
    local cfg = QuickStart.ParseConfigContent([[
        # Comment line
        ; Semicolon comment
        Enabled=1
        SkipAnimatedSplashes=0
        SkipTrailer=false
        SkipStartSplash=1
        AutoStartFirstLaunch=1
        AutoStartCharacterIndex=2
        AutoStartCharacterName=HeroOne
        AutoStartWorldIndex=3
        AutoStartWorldName=Ashenfall
        AutoStartDelayMs=750
        DebugLogging=1
    ]])
    T.AssertTrue(cfg.Enabled)
    T.AssertFalse(cfg.SkipAnimatedSplashes)
    T.AssertFalse(cfg.SkipTrailer)
    T.AssertTrue(cfg.SkipStartSplash)
    T.AssertTrue(cfg.AutoStartFirstLaunch)
    T.AssertEq(cfg.AutoStartCharacterIndex, 2)
    T.AssertEq(cfg.AutoStartCharacterName, "HeroOne")
    T.AssertEq(cfg.AutoStartWorldIndex, 3)
    T.AssertEq(cfg.AutoStartWorldName, "Ashenfall")
    T.AssertEq(cfg.AutoStartDelayMs, 750)
    T.AssertTrue(cfg.DebugLogging)
end)

T.Test("LoadConfig loads real config.txt and falls back when missing", function()
    ResetAll()
    local cfg = QuickStart.LoadConfig()
    T.AssertTrue(cfg.Enabled)
    T.AssertTrue(cfg.SkipAnimatedSplashes)
    T.AssertFalse(cfg.AutoStartFirstLaunch)

    local fallbackCfg = QuickStart.LoadConfig("nonexistent_skip_intro_config_12345.txt")
    T.AssertTrue(fallbackCfg.Enabled)
end)

T.Test("IsValidUObject and GetWidgetKey handle nil, invalid, and valid widgets", function()
    ResetAll()
    T.AssertFalse(QuickStart.IsValidUObject(nil))
    T.AssertFalse(QuickStart.IsValidUObject({ IsValid = function() return false end }))
    T.AssertTrue(QuickStart.IsValidUObject({ IsValid = function() return true end }))
    T.AssertTrue(QuickStart.IsValidUObject({}))

    T.AssertNil(QuickStart.GetWidgetKey(nil))
    T.AssertEq(QuickStart.GetWidgetKey({ GetAddress = function() return "0x1234" end }), "0x1234")
    T.AssertEq(QuickStart.GetWidgetKey({ GetFullName = function() return "Widget_A" end }), "Widget_A")
    T.AssertNotNil(QuickStart.GetWidgetKey({}))
end)

T.Test("TrySkipAnimatedSplash sets DisplayDuration to 0, calls Skip once, and deduplicates", function()
    ResetAll()
    QuickStart.Config.DebugLogging = true
    local skipCalls = 0
    local widget = {
        DisplayDuration = 5.0,
        GetAddress = function() return "0xAA01" end,
        IsValid = function() return true end,
        Skip = function() skipCalls = skipCalls + 1 end,
    }

    T.AssertTrue(QuickStart.TrySkipAnimatedSplash(widget))
    T.AssertEq(widget.DisplayDuration, 0.0)
    T.AssertEq(skipCalls, 1)
    T.AssertTrue(QuickStart.IsProcessed(widget, "animated_splash"))

    -- Hidden widget is not re-skipped
    local hiddenWidget = {
        GetAddress = function() return "0xAA03" end,
        IsVisible = function() return false end,
        Skip = function() skipCalls = skipCalls + 1 end,
    }
    T.AssertFalse(QuickStart.TrySkipAnimatedSplash(hiddenWidget))
    T.AssertEq(skipCalls, 1)

    -- Retry cap stops after maxSkipAttempts
    QuickStart.State.maxSkipAttempts = 2
    T.AssertTrue(QuickStart.TrySkipAnimatedSplash(widget))
    T.AssertEq(skipCalls, 2)
    T.AssertFalse(QuickStart.TrySkipAnimatedSplash(widget))
    T.AssertEq(skipCalls, 2)
    QuickStart.State.maxSkipAttempts = 8

    -- Regression: callable non-function UFunction wrapper (UE4SS userdata/metatable)
    local ufuncCalls = 0
    local ufuncWrapper = setmetatable({}, {
        __call = function(_, selfObj)
            ufuncCalls = ufuncCalls + 1
            return selfObj
        end,
    })
    local ueWidget = {
        GetAddress = function() return "0xAA04" end,
        Skip = ufuncWrapper,
    }
    T.AssertTrue(QuickStart.TrySkipAnimatedSplash(ueWidget))
    T.AssertEq(ufuncCalls, 1)

    -- Disabled toggle skips action
    QuickStart.Config.SkipAnimatedSplashes = false
    T.AssertFalse(QuickStart.TrySkipAnimatedSplash({ GetAddress = function() return "0xAA02" end, Skip = function() skipCalls = skipCalls + 1 end }))
    T.AssertEq(skipCalls, 2)
end)

T.Test("TrySkipTrailer and TrySkipStartSplash invoke OnSkip and GoToMainMenu safely", function()
    ResetAll()
    local trailerCalls = 0
    local trailer = {
        GetAddress = function() return "0xBB01" end,
        OnSkip = function() trailerCalls = trailerCalls + 1 end,
    }
    T.AssertTrue(QuickStart.TrySkipTrailer(trailer))
    T.AssertEq(trailerCalls, 1)
    QuickStart.State.maxSkipAttempts = 1
    T.AssertFalse(QuickStart.TrySkipTrailer(trailer))
    QuickStart.State.maxSkipAttempts = 8

    local startCalls = 0
    local startSplash = {
        GetAddress = function() return "0xCC01" end,
        GoToMainMenu = function() startCalls = startCalls + 1 end,
    }
    T.AssertTrue(QuickStart.TrySkipStartSplash(startSplash))
    T.AssertEq(startCalls, 1)
    QuickStart.State.maxSkipAttempts = 1
    T.AssertFalse(QuickStart.TrySkipStartSplash(startSplash))
    QuickStart.State.maxSkipAttempts = 8

    -- Error paths are caught safely without throwing
    local badTrailer = {
        GetAddress = function() return "0xBB02" end,
        OnSkip = function() error("boom") end,
    }
    T.AssertFalse(QuickStart.TrySkipTrailer(badTrailer))
end)

T.Test("ResolveCharacterIndex and ResolveWorldSelection match by name or fallback index", function()
    ResetAll()
    local chars = {
        { DisplaySlotName = "Knight" },
        { DisplaySlotName = "Archmage" },
    }
    T.AssertEq(QuickStart.ResolveCharacterIndex(chars, "mage", 0), 1)
    T.AssertEq(QuickStart.ResolveCharacterIndex(chars, "missing", 0), 0)
    T.AssertEq(QuickStart.ResolveCharacterIndex(chars, "", 5), 1)
    T.AssertNil(QuickStart.ResolveCharacterIndex({}, "", 0))

    local w1 = { WorldName = "StarterRealm", IsValid = function() return true end }
    local w2 = { WorldName = "DragonPeak", IsValid = function() return true end }
    local worlds = { w1, w2 }
    local chosen, idx = QuickStart.ResolveWorldSelection(worlds, "dragon", 0)
    T.AssertEq(chosen, w2)
    T.AssertEq(idx, 1)

    local chosen2, idx2 = QuickStart.ResolveWorldSelection(worlds, "", 0)
    T.AssertEq(chosen2, w1)
    T.AssertEq(idx2, 0)
end)

T.Test("AutoStartFirstLaunch advances Landing -> CharacterSelect -> WorldsScreen once", function()
    ResetAll()
    QuickStart.Config.AutoStartFirstLaunch = true
    QuickStart.Config.AutoStartDelayMs = 0
    QuickStart.Config.AutoStartCharacterName = "Archmage"
    QuickStart.Config.AutoStartWorldName = "DragonPeak"

    local landingAdvanced = 0
    local landing = {
        GetAddress = function() return "0xD1" end,
        GoToCharacterIfReady = function() landingAdvanced = landingAdvanced + 1 end,
    }
    T.AssertTrue(QuickStart.TryAutoStartLanding(landing))
    T.AssertEq(landingAdvanced, 1)
    T.AssertEq(QuickStart.State.autoStartState, "landing")

    local clickedRow = nil
    local confirmClicks = 0
    local charSelect = {
        GetAddress = function() return "0xD2" end,
        Character = {
            SavedCharacters = {
                { DisplaySlotName = "Knight" },
                { DisplaySlotName = "Archmage" },
            },
            CharacterSelectorWidget = {
                OnRowClicked = function(_, idx) clickedRow = idx end,
            },
        },
        Button_Confirm = {
            HandleButtonClicked = function() confirmClicks = confirmClicks + 1 end,
        },
    }
    T.AssertTrue(QuickStart.TryAutoStartCharacterSelect(charSelect))
    T.AssertEq(clickedRow, 1)
    T.AssertEq(confirmClicks, 1)
    T.AssertEq(QuickStart.State.autoStartState, "char_select")

    local selectedWorld = nil
    local startPressed = 0
    local w1 = { WorldName = "StarterRealm", IsValid = function() return true end }
    local w2 = { WorldName = "DragonPeak", IsValid = function() return true end }
    local worldsScreen = {
        GetAddress = function() return "0xD3" end,
        SavedGamesData = { w1, w2 },
        OnWorldListItemSelectionChanged = function(_, data) selectedWorld = data end,
        StartGamePressed = function() startPressed = startPressed + 1 end,
    }
    T.AssertTrue(QuickStart.TryAutoStartWorldsScreen(worldsScreen))
    T.AssertEq(selectedWorld, w2)
    T.AssertEq(startPressed, 1)
    T.AssertEq(QuickStart.State.autoStartState, "done")

    -- Returning to landing screen after first launch must NOT re-trigger auto-start
    local landing2 = {
        GetAddress = function() return "0xD4" end,
        GoToCharacterIfReady = function() landingAdvanced = landingAdvanced + 1 end,
    }
    T.AssertFalse(QuickStart.TryAutoStartLanding(landing2))
    T.AssertEq(landingAdvanced, 1)
end)

T.Test("ScanMenuWidgets skips active menu widgets and stops when in gameplay", function()
    ResetAll()
    QuickStart.Config.AutoStartFirstLaunch = true
    QuickStart.Config.AutoStartDelayMs = 0

    local skipCalls = 0
    local splash = {
        GetAddress = function() return "0xE1" end,
        Skip = function() skipCalls = skipCalls + 1 end,
    }
    Mock.RegisterClassInstance("MainMenuAnimatedSplashScreen", splash)

    T.AssertTrue(QuickStart.ScanMenuWidgets())
    T.AssertEq(skipCalls, 1)

    -- Once player pawn exists, CheckInGameplay marks inGameplay and autoStartState done
    Mock.RegisterClassInstance("DominionPlayerCharacter", { IsValid = function() return true end })
    T.AssertTrue(QuickStart.CheckInGameplay())
    T.AssertTrue(QuickStart.State.inGameplay)
    T.AssertEq(QuickStart.State.autoStartState, "done")
    T.AssertFalse(QuickStart.ScanMenuWidgets())
end)

T.Test("Edge cases: TriggerButtonClick fallbacks, TArray GetArrayNum, FString ToString, AllSessionsData, and error guards", function()
    ResetAll()
    -- TriggerButtonClick fallbacks
    T.AssertFalse(QuickStart.TriggerButtonClick(nil))
    local nativeClicked = 0
    T.AssertTrue(QuickStart.TriggerButtonClick({ NativeOnClicked = function() nativeClicked = nativeClicked + 1 end }))
    T.AssertEq(nativeClicked, 1)
    local pressed = 0
    T.AssertTrue(QuickStart.TriggerButtonClick({ Press = function() pressed = pressed + 1 end }))
    T.AssertEq(pressed, 1)
    T.AssertFalse(QuickStart.TriggerButtonClick({}))

    -- GetArrayLength with GetArrayNum & nil
    T.AssertEq(QuickStart.GetArrayLength(nil), 0)
    T.AssertEq(QuickStart.GetArrayLength({ GetArrayNum = function() return 3 end }), 3)

    -- ReadStringField with ToString & nil
    T.AssertNil(QuickStart.ReadStringField(nil, { "Name" }))
    T.AssertEq(QuickStart.ReadStringField({ Name = { ToString = function() return "FStrHero" end } }, { "Name" }), "FStrHero")

    -- SafeRunInGameThread & SafeDelay guards
    T.AssertFalse(QuickStart.SafeRunInGameThread("not_a_fn"))
    T.AssertFalse(QuickStart.SafeDelay(10, "not_a_fn"))
    T.AssertTrue(QuickStart.SafeRunInGameThread(function() error("caught_gt_err") end))
    local delayedRan = false
    T.AssertTrue(QuickStart.SafeDelay(100, function() delayedRan = true end))
    T.AssertTrue(delayedRan)

    -- Invalid UObject guards on all Try* helpers
    T.AssertFalse(QuickStart.TrySkipAnimatedSplash(nil))
    T.AssertFalse(QuickStart.TrySkipTrailer(nil))
    T.AssertFalse(QuickStart.TrySkipStartSplash(nil))
    QuickStart.Config.AutoStartFirstLaunch = true
    T.AssertFalse(QuickStart.TryAutoStartLanding(nil))
    T.AssertFalse(QuickStart.TryAutoStartCharacterSelect(nil))
    T.AssertFalse(QuickStart.TryAutoStartCharacterSelect({ Character = nil }))
    T.AssertFalse(QuickStart.TryAutoStartCharacterSelect({ Character = { SavedCharacters = {} } }))
    T.AssertFalse(QuickStart.TryAutoStartWorldsScreen(nil))
    T.AssertFalse(QuickStart.TryAutoStartWorldsScreen({ SavedGamesData = {}, AllSessionsData = {} }))

    -- Fallback UpdatesSavesAndGoToCharacter on Landing & AllSessionsData on Worlds
    QuickStart.Config.AutoStartDelayMs = 0
    local fallbackLanding = 0
    T.AssertTrue(QuickStart.TryAutoStartLanding({
        GetAddress = function() return "0xF1" end,
        UpdatesSavesAndGoToCharacter = function() fallbackLanding = fallbackLanding + 1 end,
    }))
    T.AssertEq(fallbackLanding, 1)

    local startedFallbackWorld = 0
    local w = { WorldName = "FallbackWorld", IsValid = function() return true end }
    T.AssertTrue(QuickStart.TryAutoStartWorldsScreen({
        GetAddress = function() return "0xF2" end,
        SavedGamesData = {},
        AllSessionsData = { w },
        StartGamePressed = function() startedFallbackWorld = startedFallbackWorld + 1 end,
    }))
    T.AssertEq(startedFallbackWorld, 1)
    T.AssertEq(QuickStart.State.autoStartState, "done")

    -- Error paths in TrySkipAnimatedSplash and TrySkipStartSplash
    T.AssertFalse(QuickStart.TrySkipAnimatedSplash({
        GetAddress = function() return "0xF3" end,
        Skip = function() error("splash_err") end,
    }))
    T.AssertFalse(QuickStart.TrySkipStartSplash({
        GetAddress = function() return "0xF4" end,
        GoToMainMenu = function() error("start_err") end,
    }))
end)

T.Test("Init registers hooks, starts poller, and respects Enabled=0", function()
    ResetAll()
    T.AssertTrue(QuickStart.Init())
    T.AssertTrue(QuickStart.State.initialized)
    T.AssertTrue(QuickStart.State.hooksRegistered)
    -- Duplicate RegisterHooks is a no-op
    T.AssertFalse(QuickStart.RegisterHooks())

    -- Test disabled config path
    ResetAll()
    local tmpPath = _G.MOD_ROOT .. "/_test_disabled_config.txt"
    local ok, err = pcall(function()
        local f = io.open(tmpPath, "w")
        f:write("Enabled=0\n")
        f:close()
        T.AssertFalse(QuickStart.Init(tmpPath))
    end)
    os.remove(tmpPath)
    if not ok then
        error(err)
    end
end)

T.Test("ResolveConfigPath fallback, MarkProcessed/IsProcessed nil, and StartMenuPoller lifecycle", function()
    ResetAll()
    local savedRoot = _G.MOD_ROOT
    _G.MOD_ROOT = nil
    local okPath, resolved = pcall(QuickStart.ResolveConfigPath)
    _G.MOD_ROOT = savedRoot
    T.AssertTrue(okPath)
    T.AssertContains(resolved, "config.txt")

    T.AssertFalse(QuickStart.MarkProcessed(nil, "x"))
    T.AssertFalse(QuickStart.IsProcessed(nil, "x"))
    local defCfg = QuickStart.ParseConfigContent(nil)
    T.AssertTrue(defCfg.Enabled)

    -- Exercise StartMenuPoller callback: normal tick, idle limit, and inGameplay stop
    local capturedCb = nil
    local origLoopAsync = _G.LoopAsync
    _G.LoopAsync = function(_, cb)
        capturedCb = cb
    end
    local okPoll, errPoll = pcall(function()
        QuickStart.State.maxIdlePolls = 1
        QuickStart.Config.DebugLogging = true
        T.AssertTrue(QuickStart.StartMenuPoller())
        T.AssertNotNil(capturedCb)
        T.AssertFalse(capturedCb()) -- poll 1 runs
        T.AssertTrue(capturedCb())  -- poll 2 exceeds maxIdlePolls -> returns true to stop
        QuickStart.State.inGameplay = true
        T.AssertTrue(capturedCb())  -- inGameplay -> returns true to stop
    end)
    _G.LoopAsync = origLoopAsync
    if not okPoll then
        error(errPoll)
    end

    -- Exercise NotifyOnNewObject callback and error guard
    ResetAll()
    local callbacks = {}
    local origNotify = _G.NotifyOnNewObject
    _G.NotifyOnNewObject = function(path, cb)
        callbacks[path] = cb
    end
    local okHook, errHook = pcall(function()
        T.AssertTrue(QuickStart.RegisterHooks())
        local skipped = 0
        callbacks["/Script/Dominion.MainMenuAnimatedSplashScreen"]({
            GetAddress = function() return "0xH1" end,
            Skip = function() skipped = skipped + 1 end,
        })
        T.AssertEq(skipped, 1)
    end)
    _G.NotifyOnNewObject = origNotify
    if not okHook then
        error(errHook)
    end
end)

T.Test("TrySkipBinkStartupVideo stops startup logo/trailer BinkMediaPlayer and ignores skill videos", function()
    ResetAll()
    T.AssertTrue(QuickStart.IsStartupVideoUrl("Movies/BNK_DW_JagexLogo_1920x1080_20cbr.bk2"))
    T.AssertTrue(QuickStart.IsStartupVideoUrl("Movies/Video_Trailer.bk2"))
    T.AssertFalse(QuickStart.IsStartupVideoUrl("Movies/Video_Magic_FireMagic.bk2"))
    T.AssertFalse(QuickStart.IsStartupVideoUrl(""))

    local stopped = 0
    local logoPlayer = {
        GetAddress = function() return "0xB1" end,
        URL = "Movies/BNK_DW_JagexLogo_1920x1080_20cbr.bk2",
        IsPlaying = function() return true end,
        Stop = function() stopped = stopped + 1 end,
    }
    T.AssertTrue(QuickStart.TrySkipBinkStartupVideo(logoPlayer))
    T.AssertEq(stopped, 1)

    -- Idle (not playing) BinkMediaPlayer must not be touched
    local idlePlayer = {
        GetAddress = function() return "0xB3" end,
        URL = "Movies/Video_Trailer.bk2",
        IsPlaying = function() return false end,
        Stop = function() stopped = stopped + 1 end,
    }
    T.AssertFalse(QuickStart.TrySkipBinkStartupVideo(idlePlayer))
    T.AssertEq(stopped, 1)

    -- Non-startup video (e.g. spell tutorial) must not be stopped
    local spellPlayer = {
        GetAddress = function() return "0xB2" end,
        URL = "Movies/Video_Magic_FireMagic.bk2",
        Stop = function() stopped = stopped + 1 end,
    }
    T.AssertFalse(QuickStart.TrySkipBinkStartupVideo(spellPlayer))
    T.AssertEq(stopped, 1)

    -- DomVideoPlayerWidget stops startup video safely via StopVideo()
    local domStopped = 0
    local domWidget = {
        GetAddress = function() return "0xB4" end,
        VideoToPlay = { URL = "Movies/BNK_DW_JagexLogo_1920x1080_20cbr.bk2" },
        StopVideo = function() domStopped = domStopped + 1 end,
    }
    T.AssertTrue(QuickStart.TrySkipDomVideoPlayerWidget(domWidget))
    T.AssertEq(domStopped, 1)
    T.AssertFalse(QuickStart.TrySkipDomVideoPlayerWidget({
        GetAddress = function() return "0xB5" end,
        VideoToPlay = { URL = "Movies/Video_Magic_FireMagic.bk2" },
        StopVideo = function() domStopped = domStopped + 1 end,
    }))
    T.AssertEq(domStopped, 1)
end)
