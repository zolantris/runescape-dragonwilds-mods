-- ArcaneWilds - Unit & Integration Tests for main.lua Coordinator
-- Exercises initialization, LoopAsync scheduler/watchdog, NotifyOnNewObject,
-- RefreshSpells, RefreshVfxCatalog, RunDebugInspection, hotkey binding/listener,
-- LaunchWebEditor, QuickCast hotkeys, TickAnchorReturn, TickActiveMacro,
-- TickAutoAttack, and RunMainGameThreadTick lifecycle transitions.

local T = require("test_harness")
local Mock = require("ue4ss_mock")

local MAIN_PATH = (_G.MOD_ROOT or "arcane-wilds/ue4ss/Mods/ArcaneWilds") .. "/Scripts/main.lua"

local function FindUpvalue(fn, name)
    if type(fn) ~= "function" then return nil, nil end
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if not n then return nil, nil end
        if n == name then return v, i end
        i = i + 1
    end
end

-- Loads main.lua inside a controlled harness with disk-writing functions stubbed
-- so no repo files are modified, and returns a cleanup function + captured handles.
local function LoadMainHarness()
    Mock.Reset()

    local savedGlobals = {
        LoopAsync = _G.LoopAsync,
        NotifyOnNewObject = _G.NotifyOnNewObject,
        RegisterKeyBind = _G.RegisterKeyBind,
        ExecuteInGameThread = _G.ExecuteInGameThread,
        ExecuteWithDelay = _G.ExecuteWithDelay,
        ExecuteAsync = _G.ExecuteAsync,
        Key = _G.Key,
        os_clock = os.clock,
        os_execute = os.execute,
    }

    local ConfigManager = require("config_manager")
    local SpellScanner = require("spell_scanner")
    local CustomSpells = require("custom_spells")
    local TimelineRunner = require("timeline_runner")
    local EquipmentRunes = require("equipment_runes")
    local CombatEngine = require("combat_engine")
    local ProgressionScaling = require("progression_scaling")
    local InputBlocker = require("input_blocker")
    local AssetCatalog = require("asset_catalog")

    local savedFuncs = {
        SaveConfigFile = ConfigManager.SaveConfigFile,
        LoadConfigFile = ConfigManager.LoadConfigFile,
        LoadComboRulesFile = ConfigManager.LoadComboRulesFile,
        LogParsedMacrosSpellMapping = ConfigManager.LogParsedMacrosSpellMapping,
        RebuildMergedRegistry = ConfigManager.RebuildMergedRegistry,
        ScanAndPatchSpells = SpellScanner.ScanAndPatchSpells,
        DumpSpellModules = SpellScanner.DumpSpellModules,
        ExportLoadedVfxFile = TimelineRunner.ExportLoadedVfxFile,
        LoadVfxCatalogFile = TimelineRunner.LoadVfxCatalogFile,
        InspectPlayerAnimSlotsAndMontages = TimelineRunner.InspectPlayerAnimSlotsAndMontages,
        IsSpellTimelineBusy = TimelineRunner.IsSpellTimelineBusy,
        TimelineTick = TimelineRunner.Tick,
        ExportCatalogFile = AssetCatalog.ExportCatalogFile,
        DiscoverRuneItemAssets = EquipmentRunes.DiscoverRuneItemAssets,
        InstallEquipmentSwapHooks = EquipmentRunes.InstallEquipmentSwapHooks,
        EnsureEquipmentDelegates = EquipmentRunes.EnsureEquipmentDelegates,
        DetectEquippedCategory = EquipmentRunes.DetectEquippedCategory,
        ClearAllCrowdControl = CustomSpells.ClearAllCrowdControl,
        TickCrowdControl = CustomSpells.TickCrowdControl,
        TickProjectileImpactAoE = CustomSpells.TickProjectileImpactAoE,
        StopForcedMontage = CustomSpells.StopForcedMontage,
        ClearCache = CustomSpells.ClearCache,
        IsPlayerDead = CombatEngine.IsPlayerDead,
        RecoverFromDeathOrRespawn = CombatEngine.RecoverFromDeathOrRespawn,
        IsModifierDown = CombatEngine.IsModifierDown,
        IsPrimaryAttackDown = CombatEngine.IsPrimaryAttackDown,
        ShouldBlockForInFlightCast = CombatEngine.ShouldBlockForInFlightCast,
        EngageModifierAndRollMacro = CombatEngine.EngageModifierAndRollMacro,
        ReleaseModifierAndRevert = CombatEngine.ReleaseModifierAndRevert,
        TriggerSpellEntryForPlayer = CombatEngine.TriggerSpellEntryForPlayer,
        ApplyStageSpeedAndPriming = CombatEngine.ApplyStageSpeedAndPriming,
        ApplyMontageRateToInstance = CombatEngine.ApplyMontageRateToInstance,
        GetActiveMontageObj = CombatEngine.GetActiveMontageObj,
        AdvanceLockedMacro = CombatEngine.AdvanceLockedMacro,
        RollAndEngageMacroForAnchor = CombatEngine.RollAndEngageMacroForAnchor,
        ResolveClosestElementSpellAndCategory = CombatEngine.ResolveClosestElementSpellAndCategory,
        CheckMacroUnlocked = ProgressionScaling.CheckMacroUnlocked,
        CheckSpellUnlocked = ProgressionScaling.CheckSpellUnlocked,
        NotifySpellLocked = ProgressionScaling.NotifySpellLocked,
        LogDebugSummary = ProgressionScaling.LogDebugSummary,
        InputBlockerClear = InputBlocker.Clear,
        InputBlockerSync = InputBlocker.Sync,
        InputBlockerGetDebugStatus = InputBlocker.GetDebugStatus,
    }

    local env = {
        now = 10.0,
        loopCb = nil,
        notifyCb = nil,
        keyBinds = {},
        executedCmds = {},
        calls = {},
    }

    local function record(name, ...)
        env.calls[name] = (env.calls[name] or 0) + 1
    end

    os.clock = function() return env.now end
    os.execute = function(cmd)
        table.insert(env.executedCmds, cmd)
        return true
    end
    _G.Key = {
        F9 = 120,
        F10 = 121,
        BackSlash = 220,
        OEM_5 = 220,
        A = 65,
    }
    _G.LoopAsync = function(ms, fn)
        env.loopInterval = ms
        env.loopCb = fn
    end
    _G.NotifyOnNewObject = function(path, fn)
        env.notifyPath = path
        env.notifyCb = fn
    end
    _G.RegisterKeyBind = function(keyEnum, mods, fn)
        table.insert(env.keyBinds, { keyEnum = keyEnum, mods = mods, fn = fn })
    end
    _G.ExecuteInGameThread = function(fn)
        if type(fn) == "function" then fn() end
    end
    _G.ExecuteWithDelay = function(_, fn)
        if type(fn) == "function" then fn() end
    end
    _G.ExecuteAsync = function(fn)
        record("ExecuteAsync")
        if type(fn) == "function" then fn() end
    end

    -- Safe no-op / controllable stubs for disk & engine side-effects
    ConfigManager.SaveConfigFile = function() record("SaveConfigFile") end
    ConfigManager.LoadConfigFile = function() record("LoadConfigFile") end
    ConfigManager.LoadComboRulesFile = function() record("LoadComboRulesFile") end
    ConfigManager.LogParsedMacrosSpellMapping = function() record("LogParsedMacrosSpellMapping") end
    ConfigManager.RebuildMergedRegistry = function(st)
        record("RebuildMergedRegistry")
        st.SpellRegistry = st.SpellRegistry or {}
        for k, v in pairs(st.BaseSpellRegistry or {}) do
            st.SpellRegistry[k] = v
        end
    end
    SpellScanner.ScanAndPatchSpells = function()
        record("ScanAndPatchSpells")
        return env.scanChains or {}, env.scanOrdered or {}, env.scanRegistry or {}, {}, env.scanSummary or "0 spells"
    end
    SpellScanner.DumpSpellModules = function() record("DumpSpellModules") end
    TimelineRunner.ExportLoadedVfxFile = function(_, _, existing)
        record("ExportLoadedVfxFile")
        return existing or {}
    end
    TimelineRunner.LoadVfxCatalogFile = function() record("LoadVfxCatalogFile") end
    TimelineRunner.InspectPlayerAnimSlotsAndMontages = function() record("InspectPlayerAnimSlotsAndMontages") end
    TimelineRunner.IsSpellTimelineBusy = function() return env.timelineBusy == true end
    TimelineRunner.Tick = function() record("TimelineTick") end
    AssetCatalog.ExportCatalogFile = function() record("ExportCatalogFile") end
    EquipmentRunes.DiscoverRuneItemAssets = function() record("DiscoverRuneItemAssets") end
    EquipmentRunes.InstallEquipmentSwapHooks = function(st)
        record("InstallEquipmentSwapHooks")
        st._InstalledEquipmentHooks = true
    end
    EquipmentRunes.EnsureEquipmentDelegates = function() record("EnsureEquipmentDelegates") end
    EquipmentRunes.DetectEquippedCategory = function()
        record("DetectEquippedCategory")
        return env.equippedAnchor
    end
    CustomSpells.ClearAllCrowdControl = function() record("ClearAllCrowdControl") end
    CustomSpells.TickCrowdControl = function() record("TickCrowdControl") end
    CustomSpells.TickProjectileImpactAoE = function() record("TickProjectileImpactAoE") end
    CustomSpells.StopForcedMontage = function(st)
        record("StopForcedMontage")
        st.LastForcedMontageObj = nil
    end
    CustomSpells.ClearCache = function() record("ClearCache") end
    CombatEngine.IsPlayerDead = function() return env.playerDead == true end
    CombatEngine.RecoverFromDeathOrRespawn = function(_, _, _, _, _, _, reason)
        record("RecoverFromDeathOrRespawn")
        env.lastRecoverReason = reason
    end
    CombatEngine.IsModifierDown = function() return env.modifierDown == true end
    CombatEngine.IsPrimaryAttackDown = function() return env.attackDown == true end
    CombatEngine.ShouldBlockForInFlightCast = function()
        return env.blockInFlight == true, env.blockReason or "in-flight"
    end
    CombatEngine.EngageModifierAndRollMacro = function(_, st)
        record("EngageModifierAndRollMacro")
        if env.rolledMacro then
            st.ActiveMacro = env.rolledMacro
            st.StageIndex = 1
            st.StepInStage = 1
        end
    end
    CombatEngine.ReleaseModifierAndRevert = function(_, st)
        record("ReleaseModifierAndRevert")
        st.ActiveMacro = nil
    end
    CombatEngine.TriggerSpellEntryForPlayer = function(_, _, _, entry)
        record("TriggerSpellEntryForPlayer")
        env.lastTriggeredEntry = entry
        return env.triggerReturn ~= false
    end
    CombatEngine.ApplyStageSpeedAndPriming = function() record("ApplyStageSpeedAndPriming") end
    CombatEngine.ApplyMontageRateToInstance = function(_, _, _, rate)
        record("ApplyMontageRateToInstance")
        env.lastMontageRate = rate
    end
    CombatEngine.GetActiveMontageObj = function() return env.activeMontageObj end
    CombatEngine.AdvanceLockedMacro = function() record("AdvanceLockedMacro") end
    CombatEngine.RollAndEngageMacroForAnchor = function() record("RollAndEngageMacroForAnchor") end
    CombatEngine.ResolveClosestElementSpellAndCategory = function()
        return env.equippedAnchor, env.mappedSpell
    end
    ProgressionScaling.CheckMacroUnlocked = function()
        return env.macroUnlocked ~= false, { reason = "locked" }
    end
    ProgressionScaling.CheckSpellUnlocked = function()
        return env.spellUnlocked ~= false, { reason = "locked" }
    end
    ProgressionScaling.NotifySpellLocked = function() record("NotifySpellLocked") end
    ProgressionScaling.LogDebugSummary = function() record("LogDebugSummary") end
    InputBlocker.Clear = function() record("InputBlockerClear") end
    InputBlocker.Sync = function()
        record("InputBlockerSync")
        return true
    end
    InputBlocker.GetDebugStatus = function() return "mock-ok" end

    dofile(MAIN_PATH)

    -- Extract internal State, Config, RunMainGameThreadTick from loopCb
    local guarded = FindUpvalue(env.loopCb, "RunMainGameThreadTickGuarded")
    local tickFn = FindUpvalue(guarded, "RunMainGameThreadTick")
    env.State = FindUpvalue(tickFn, "State")
    env.Config = FindUpvalue(tickFn, "Config")
    env.Paths = FindUpvalue(tickFn, "Paths")
    env.RunMainGameThreadTickGuarded = guarded

    local function cleanup()
        _G.LoopAsync = savedGlobals.LoopAsync
        _G.NotifyOnNewObject = savedGlobals.NotifyOnNewObject
        _G.RegisterKeyBind = savedGlobals.RegisterKeyBind
        _G.ExecuteInGameThread = savedGlobals.ExecuteInGameThread
        _G.ExecuteWithDelay = savedGlobals.ExecuteWithDelay
        _G.ExecuteAsync = savedGlobals.ExecuteAsync
        _G.Key = savedGlobals.Key
        os.clock = savedGlobals.os_clock
        os.execute = savedGlobals.os_execute

        ConfigManager.SaveConfigFile = savedFuncs.SaveConfigFile
        ConfigManager.LoadConfigFile = savedFuncs.LoadConfigFile
        ConfigManager.LoadComboRulesFile = savedFuncs.LoadComboRulesFile
        ConfigManager.LogParsedMacrosSpellMapping = savedFuncs.LogParsedMacrosSpellMapping
        ConfigManager.RebuildMergedRegistry = savedFuncs.RebuildMergedRegistry
        SpellScanner.ScanAndPatchSpells = savedFuncs.ScanAndPatchSpells
        SpellScanner.DumpSpellModules = savedFuncs.DumpSpellModules
        TimelineRunner.ExportLoadedVfxFile = savedFuncs.ExportLoadedVfxFile
        TimelineRunner.LoadVfxCatalogFile = savedFuncs.LoadVfxCatalogFile
        TimelineRunner.InspectPlayerAnimSlotsAndMontages = savedFuncs.InspectPlayerAnimSlotsAndMontages
        TimelineRunner.IsSpellTimelineBusy = savedFuncs.IsSpellTimelineBusy
        TimelineRunner.Tick = savedFuncs.TimelineTick
        AssetCatalog.ExportCatalogFile = savedFuncs.ExportCatalogFile
        EquipmentRunes.DiscoverRuneItemAssets = savedFuncs.DiscoverRuneItemAssets
        EquipmentRunes.InstallEquipmentSwapHooks = savedFuncs.InstallEquipmentSwapHooks
        EquipmentRunes.EnsureEquipmentDelegates = savedFuncs.EnsureEquipmentDelegates
        EquipmentRunes.DetectEquippedCategory = savedFuncs.DetectEquippedCategory
        CustomSpells.ClearAllCrowdControl = savedFuncs.ClearAllCrowdControl
        CustomSpells.TickCrowdControl = savedFuncs.TickCrowdControl
        CustomSpells.TickProjectileImpactAoE = savedFuncs.TickProjectileImpactAoE
        CustomSpells.StopForcedMontage = savedFuncs.StopForcedMontage
        CustomSpells.ClearCache = savedFuncs.ClearCache
        CombatEngine.IsPlayerDead = savedFuncs.IsPlayerDead
        CombatEngine.RecoverFromDeathOrRespawn = savedFuncs.RecoverFromDeathOrRespawn
        CombatEngine.IsModifierDown = savedFuncs.IsModifierDown
        CombatEngine.IsPrimaryAttackDown = savedFuncs.IsPrimaryAttackDown
        CombatEngine.ShouldBlockForInFlightCast = savedFuncs.ShouldBlockForInFlightCast
        CombatEngine.EngageModifierAndRollMacro = savedFuncs.EngageModifierAndRollMacro
        CombatEngine.ReleaseModifierAndRevert = savedFuncs.ReleaseModifierAndRevert
        CombatEngine.TriggerSpellEntryForPlayer = savedFuncs.TriggerSpellEntryForPlayer
        CombatEngine.ApplyStageSpeedAndPriming = savedFuncs.ApplyStageSpeedAndPriming
        CombatEngine.ApplyMontageRateToInstance = savedFuncs.ApplyMontageRateToInstance
        CombatEngine.GetActiveMontageObj = savedFuncs.GetActiveMontageObj
        CombatEngine.AdvanceLockedMacro = savedFuncs.AdvanceLockedMacro
        CombatEngine.RollAndEngageMacroForAnchor = savedFuncs.RollAndEngageMacroForAnchor
        CombatEngine.ResolveClosestElementSpellAndCategory = savedFuncs.ResolveClosestElementSpellAndCategory
        ProgressionScaling.CheckMacroUnlocked = savedFuncs.CheckMacroUnlocked
        ProgressionScaling.CheckSpellUnlocked = savedFuncs.CheckSpellUnlocked
        ProgressionScaling.NotifySpellLocked = savedFuncs.NotifySpellLocked
        ProgressionScaling.LogDebugSummary = savedFuncs.LogDebugSummary
        InputBlocker.Clear = savedFuncs.InputBlockerClear
        InputBlocker.Sync = savedFuncs.InputBlockerSync
        InputBlocker.GetDebugStatus = savedFuncs.InputBlockerGetDebugStatus
        Mock.Reset()
    end

    return env, cleanup
end

local function WithMainHarness(fn)
    local env, cleanup = LoadMainHarness()
    local ok, err = pcall(fn, env)
    cleanup()
    if not ok then error(err, 0) end
end

local function MakePlayerWorld(keysDown)
    keysDown = keysDown or {}
    local combatMagic = Mock.MakeUObject("PlayerCombatMagicComponent /Game/Test.CombatMagic", {
        CurrentSpellActor = nil,
        LastChainedSpell = nil,
    })
    local actionPerformer = Mock.MakeUObject("PlayerActionPerformerComponent /Game/Test.ActionPerformer")
    local inputBuffer = Mock.MakeUObject("InputBuffer /Game/Test.InputBuffer")
    local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.Pawn_1", {
        PlayerCombatMagicComponent = combatMagic,
        PlayerActionPerformerComponent = actionPerformer,
        InputBuffer = inputBuffer,
    })
    local pc = Mock.MakeUObject("DominionPlayerController /Game/Test.PC_1", {
        Pawn = pawn,
    })
    function pc:IsInputKeyDown(keyStruct)
        local name = keyStruct and keyStruct.KeyName and keyStruct.KeyName:ToString() or ""
        return keysDown[name] == true
    end
    Mock.RegisterClassInstance("DominionPlayerController", pc)
    return pc, pawn, combatMagic, keysDown
end

T.Suite("Main Entrypoint & Scheduler", function()
    T.Test("initializes hooks, LoopAsync, NotifyOnNewObject, and keybinds", function()
        WithMainHarness(function(env)
            T.AssertEq(env.loopInterval, 25)
            T.AssertNotNil(env.loopCb)
            T.AssertEq(env.notifyPath, "/Script/Dominion.DominionSpellData")
            T.AssertNotNil(env.notifyCb)
            T.AssertTrue(#env.keyBinds >= 1, "expected at least one keybind registered")
            T.AssertNotNil(env.State)
            T.AssertNotNil(env.Config)
        end)
    end)

    T.Test("LoopAsync handles re-entrancy guard, watchdog recovery, ExecuteInGameThread error, and nil fallback", function()
        WithMainHarness(function(env)
            -- Re-entrancy guard (< 0.50s)
            env.State._TickInFlight = true
            env.State._TickInFlightAt = env.now - 0.10
            local before = env.calls.LoadConfigFile or 0
            T.AssertFalse(env.loopCb())
            T.AssertEq(env.calls.LoadConfigFile or 0, before)

            -- Watchdog recovery (>= 5.0s)
            env.State._TickInFlight = true
            env.State._TickInFlightAt = env.now - 5.10
            env.now = env.now + 1.0
            T.AssertFalse(env.loopCb())
            T.AssertFalse(env.State._TickInFlight)

            -- ExecuteInGameThread throws error -> resets _TickInFlight
            local origExec = _G.ExecuteInGameThread
            _G.ExecuteInGameThread = function() error("simulated thread drop") end
            T.AssertFalse(env.loopCb())
            T.AssertFalse(env.State._TickInFlight)

            -- ExecuteInGameThread == nil -> runs RunMainGameThreadTickGuarded directly
            _G.ExecuteInGameThread = nil
            T.AssertFalse(env.loopCb())
            T.AssertFalse(env.State._TickInFlight)
            _G.ExecuteInGameThread = origExec

            -- Error inside RunMainGameThreadTick is caught by RunMainGameThreadTickGuarded
            local ConfigManager = require("config_manager")
            local origLoad = ConfigManager.LoadConfigFile
            ConfigManager.LoadConfigFile = function() error("boom inside tick") end
            env.now = env.now + 1.0
            T.AssertFalse(env.loopCb())
            T.AssertFalse(env.State._TickInFlight)
            ConfigManager.LoadConfigFile = origLoad
        end)
    end)

    T.Test("NotifyOnNewObject skips boot before entering world, then triggers RefreshSpells and debounces in-world", function()
        WithMainHarness(function(env)
            local airObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            env.scanRegistry = {
                air_01 = { shortName = "Air_01", spellObj = airObj },
            }
            env.scanSummary = "1 spell"
            env.State.LastValidComboRulesRaw = "{}"
            env.Config.DebugMode = true

            -- Regression: before entering a world (_LastPawnIdentity == nil), NotifyOnNewObject
            -- must NOT trigger RefreshSpells during game boot / AsyncLoading2.
            env.State._LastPawnIdentity = nil
            env.State._PendingSpellScan = false
            local before = env.calls.ScanAndPatchSpells or 0
            env.notifyCb()
            T.AssertEq(env.calls.ScanAndPatchSpells or 0, before)
            T.AssertFalse(env.State._PendingSpellScan == true)

            -- Once in-world, re-entrant guard when _PendingSpellScan is true
            env.State._LastPawnIdentity = "DominionPlayerCharacter_0"
            env.State._PendingSpellScan = true
            env.notifyCb()
            T.AssertEq(env.calls.ScanAndPatchSpells or 0, before)

            -- Normal in-world notify triggers RefreshSpells + SaveConfigFile + LoadComboRulesFile + ExportCatalogFile
            env.State._PendingSpellScan = false
            env.notifyCb()
            T.AssertEq(env.calls.ScanAndPatchSpells, before + 1)
            T.AssertTrue((env.calls.SaveConfigFile or 0) >= 1)
            T.AssertTrue((env.calls.LoadComboRulesFile or 0) >= 1)
            T.AssertTrue((env.calls.LogParsedMacrosSpellMapping or 0) >= 1)
            T.AssertTrue((env.calls.ExportCatalogFile or 0) >= 1)
            T.AssertTrue(env.State._ExportedVfxOnce)
        end)
    end)
end)

T.Suite("Main Tick Lifecycle & Hotkeys", function()
    T.Test("handles disabled mod, missing PC, missing pawn, pawn change, death, and respawn", function()
        WithMainHarness(function(env)
            -- Disabled mod
            env.Config.Enabled = false
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue((env.calls.InputBlockerClear or 0) >= 1)
            T.AssertTrue((env.calls.ClearAllCrowdControl or 0) >= 1)

            -- Enabled, no PC
            env.Config.Enabled = true
            env.now = env.now + 1.0
            env.loopCb()

            -- PC without pawn
            local pcNoPawn = Mock.MakeUObject("DominionPlayerController /Game/Test.PC_NoPawn", { Pawn = nil })
            Mock.RegisterClassInstance("DominionPlayerController", pcNoPawn)
            env.now = env.now + 1.0
            env.loopCb()

            -- PC with pawn
            Mock.Reset()
            local pc, pawn = MakePlayerWorld()
            env.State._InstalledEquipmentHooks = false
            env.now = env.now + 4.0
            env.loopCb()
            T.AssertTrue(env.State._InstalledEquipmentHooks)
            T.AssertTrue((env.calls.ScanAndPatchSpells or 0) >= 1)

            -- Pawn identity change
            local pawn2 = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.Pawn_2", {
                PlayerCombatMagicComponent = pawn.PlayerCombatMagicComponent,
                PlayerActionPerformerComponent = pawn.PlayerActionPerformerComponent,
            })
            pc.Pawn = pawn2
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertEq(env.lastRecoverReason, "pawn-changed")

            -- Player death (first tick + subsequent dead tick)
            env.playerDead = true
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertEq(env.lastRecoverReason, "player-died")
            T.AssertTrue(env.State._WasPlayerDead)

            env.now = env.now + 0.1
            env.loopCb()
            T.AssertTrue(env.State._WasPlayerDead)

            -- Player respawn
            env.playerDead = false
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertEq(env.lastRecoverReason, "player-respawned")
            T.AssertFalse(env.State._WasPlayerDead)
        end)
    end)

    T.Test("DebugHotkey listener captures key, RunDebugInspection dumps state, and LaunchWebEditor executes", function()
        WithMainHarness(function(env)
            local _, _, _, keysDown = MakePlayerWorld()

            -- Disable debug commands -> clears bound key
            env.Config.AllowDebugCommands = false
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertNil(env.State.BoundDebugKey)

            -- Empty debug hotkey -> clears bound key
            env.Config.AllowDebugCommands = true
            env.Config.DebugHotkey = "   "
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertNil(env.State.BoundDebugKey)

            -- LISTEN mode -> starts listener, waits 0.25s, captures F10
            env.Config.DebugHotkey = "LISTEN"
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue(env.State.ListeningForDebugHotkey)

            -- Before 0.25s: should not capture yet
            keysDown["F10"] = true
            env.now = env.now + 0.10
            env.loopCb()
            T.AssertTrue(env.State.ListeningForDebugHotkey)

            -- After 0.25s: captures F10
            env.now = env.now + 0.30
            env.loopCb()
            T.AssertFalse(env.State.ListeningForDebugHotkey)
            T.AssertEq(env.Config.DebugHotkey, "F10")

            -- Next config poll binds F10 and registers keybind
            env.now = env.now + 2.0
            env.loopCb()
            T.AssertEq(env.State.BoundDebugKey, "F10")

            -- Populate air chain for RunDebugInspection
            local air0 = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            local air3 = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_04")
            env.scanChains = { air = { steps = { [0] = air0, [3] = air3 } } }

            -- Invoke the latest registered keybind (DebugHotkey)
            local debugBind = env.keyBinds[#env.keyBinds]
            debugBind.fn()
            T.AssertTrue((env.calls.DumpSpellModules or 0) >= 2)
            T.AssertTrue((env.calls.InspectPlayerAnimSlotsAndMontages or 0) >= 1)

            -- Trigger LaunchWebEditorNow via config poll (with ExecuteAsync)
            env.Config.LaunchWebEditorNow = true
            env.now = env.now + 5.0
            env.loopCb()
            T.AssertFalse(env.Config.LaunchWebEditorNow)
            T.AssertEq(#env.executedCmds, 1)
            T.AssertContains(env.executedCmds[1], "-WatchPid")
            T.AssertContains(env.executedCmds[1], "RSDragonwilds*")

            -- Debounce within 3s: invoking editor keybind does not re-execute
            env.Config.WebEditorHotkey = "a"
            env.now = env.now + 1.6
            env.loopCb()
            local editorBind = env.keyBinds[#env.keyBinds]
            editorBind.fn()
            T.AssertEq(#env.executedCmds, 1)

            -- After 3s without ExecuteAsync -> falls back to direct doExec()
            _G.ExecuteAsync = nil
            env.now = env.now + 4.0
            editorBind.fn()
            T.AssertEq(#env.executedCmds, 2)
        end)
    end)
end)

T.Suite("Main QuickCast Hotkeys", function()
    T.Test("handles disabled QuickCast, fallback config bindings, modifiers, single spells, and combos", function()
        WithMainHarness(function(env)
            local _, _, _, keysDown = MakePlayerWorld()
            local fireObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Fire_01")
            env.State.SpellRegistry = {
                fire_01 = { shortName = "Fire_01", spellObj = fireObj },
            }
            env.State.BaseSpellRegistry = env.State.SpellRegistry
            env.State.DiscoveredLookup = { fire_01 = { cat = "fire", step = 0 } }

            -- Disabled QuickCast
            env.Config.EnableQuickCastHotkeys = false
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertTrue((env.calls.InputBlockerClear or 0) >= 1)

            -- Fallback bindings from Config.QuickCastHotkey1/Spell1 + modifier checks
            env.Config.EnableQuickCastHotkeys = true
            env.Config.QuickCastRequireModifier = false
            env.Config.QuickCastHotkey1 = "1"
            env.Config.QuickCastSpell1 = "Fire_01"
            env.State.QuickCastBindings = {}

            -- Press "One" -> triggers Fire_01
            keysDown["One"] = true
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertEq(env.lastTriggeredEntry and env.lastTriggeredEntry.shortName, "Fire_01")
            keysDown["One"] = false
            env.now = env.now + 0.5
            env.loopCb()

            -- Explicit QuickCastBindings covering SHIFT, ALT, CTRL, custom key, controller override, locked, blocked, missing, empty
            env.Config.QuickCastRequireModifier = true
            env.State.QuickCastBindings = {
                { modifier = "SHIFT", keysRaw = "2", target = "MissingSpell", isCombo = false },
                { modifier = "ALT", keysRaw = "3", target = "Fire_01", isCombo = false },
                { modifier = "CTRL", keysRaw = "4", target = "Fire_01", isCombo = false },
                { modifier = "TAB", keysRaw = "GP_X", controllerModifier = "NONE", target = "Fire_01", isCombo = false },
                { modifier = "NONE", keysRaw = "", target = "", isCombo = false },
            }

            -- SHIFT + Two -> missing spell
            keysDown["LeftShift"] = true
            keysDown["Two"] = true
            env.now = env.now + 1.0
            env.loopCb()
            keysDown["LeftShift"] = false
            keysDown["Two"] = false
            env.now = env.now + 0.5
            env.loopCb()

            -- ALT + Three -> blocked by in-flight
            env.blockInFlight = true
            keysDown["LeftAlt"] = true
            keysDown["Three"] = true
            env.now = env.now + 1.0
            env.loopCb()
            keysDown["LeftAlt"] = false
            keysDown["Three"] = false
            env.blockInFlight = false
            env.now = env.now + 0.5
            env.loopCb()

            -- CTRL + Four -> spell locked
            env.spellUnlocked = false
            keysDown["LeftControl"] = true
            keysDown["Four"] = true
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue((env.calls.NotifySpellLocked or 0) >= 1)
            keysDown["LeftControl"] = false
            keysDown["Four"] = false
            env.spellUnlocked = true
            env.now = env.now + 0.5
            env.loopCb()

            -- Gamepad_FaceButton_Left with controllerModifier = NONE -> triggers Fire_01
            keysDown["Gamepad_FaceButton_Left"] = true
            env.now = env.now + 1.0
            env.loopCb()
            keysDown["Gamepad_FaceButton_Left"] = false
            env.now = env.now + 0.5
            env.loopCb()

            -- Combo QuickCast: parse failure, blocked, locked, and unlocked
            env.State.QuickCastBindings = {
                { modifier = "NONE", keysRaw = "5", target = "!!!invalid!!!", isCombo = true },
                { modifier = "NONE", keysRaw = "6", target = "Fire_01@1.0", isCombo = true },
            }
            keysDown["Five"] = true
            env.now = env.now + 1.0
            env.loopCb()
            keysDown["Five"] = false
            env.now = env.now + 0.5
            env.loopCb()

            -- Combo blocked
            env.blockInFlight = true
            keysDown["Six"] = true
            env.now = env.now + 1.0
            env.loopCb()
            keysDown["Six"] = false
            env.blockInFlight = false
            env.now = env.now + 0.5
            env.loopCb()

            -- Combo locked
            env.macroUnlocked = false
            keysDown["Six"] = true
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue((env.calls.NotifySpellLocked or 0) >= 2)
            keysDown["Six"] = false
            env.macroUnlocked = true
            env.now = env.now + 0.5
            env.loopCb()

            -- Combo unlocked -> sets ActiveMacro and triggers step 1
            keysDown["Six"] = true
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertNotNil(env.State.ActiveMacro)
            T.AssertTrue(env.State.StepInFlight)
            T.AssertTrue((env.calls.ApplyStageSpeedAndPriming or 0) >= 1)
        end)
    end)
end)

T.Suite("Main Combat Ticks (Modifier, AnchorReturn, ActiveMacro, AutoAttack)", function()
    T.Test("modifier press with TriggerComboOnModifierHold and modifier release cleanup", function()
        WithMainHarness(function(env)
            MakePlayerWorld()
            local airObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            env.State.SpellRegistry = {
                air_01 = { shortName = "Air_01", spellObj = airObj },
            }
            env.rolledMacro = {
                stages = {
                    { category = "air", steps = { { assetName = "Air_01" } } },
                },
            }
            env.Config.TriggerComboOnModifierHold = true

            -- Press modifier -> rolls macro and triggers step 1
            env.State.LastScanTime = env.now
            env.modifierDown = true
            env.now = env.now + 0.5
            env.loopCb()
            T.AssertTrue(env.State.ModifierHeld)
            T.AssertTrue(env.State.StepInFlight)
            T.AssertTrue((env.calls.EngageModifierAndRollMacro or 0) >= 1)

            -- Release modifier -> reverts and stops forced montage
            env.modifierDown = false
            env.State.LastForcedMontageObj = Mock.MakeUObject("AnimMontage /Game/Test.Montage")
            env.now = env.now + 0.5
            env.loopCb()
            T.AssertFalse(env.State.ModifierHeld)
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.calls.ReleaseModifierAndRevert or 0) >= 1)
            T.AssertTrue((env.calls.StopForcedMontage or 0) >= 1)

            -- While modifier not held and LastForcedMontageObj set -> stops forced montage
            env.State.LastForcedMontageObj = Mock.MakeUObject("AnimMontage /Game/Test.Montage2")
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertNil(env.State.LastForcedMontageObj)
        end)
    end)

    T.Test("TickAnchorReturn casts return spell, finishes on timeout/clear, and handles missing starter", function()
        WithMainHarness(function(env)
            local _, _, combatMagic = MakePlayerWorld()
            local airObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            env.State.SpellChains = { air = { stepNames = { [0] = "Air_01" } } }
            env.State.SpellRegistry = { air_01 = { shortName = "Air_01", spellObj = airObj } }

            -- Not holding modifier -> clears PendingAnchorReturn
            env.State.LastScanTime = env.now
            env.State.PendingAnchorReturn = true
            env.modifierDown = false
            env.now = env.now + 0.5
            env.loopCb()
            T.AssertFalse(env.State.PendingAnchorReturn)

            -- Holding modifier + attack with valid starter -> casts return-to-anchor spell
            env.equippedAnchor = "air"
            env.State.PendingAnchorReturn = true
            env.State.ModifierHeld = true
            env.modifierDown = true
            env.attackDown = true
            env.State.LastTriggeredSpellTime = 0
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue(env.State.StepInFlight)

            -- After 0.40s with curActor == nil -> returnCastDone -> clears PendingAnchorReturn & re-rolls
            env.now = env.now + 0.40
            env.loopCb()
            T.AssertFalse(env.State.PendingAnchorReturn)
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.calls.RollAndEngageMacroForAnchor or 0) >= 1)

            -- Missing starter entry -> clears PendingAnchorReturn and re-rolls immediately
            env.State.SpellRegistry = {}
            env.State.PendingAnchorReturn = true
            env.State.StepInFlight = false
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertFalse(env.State.PendingAnchorReturn)
            T.AssertTrue((env.calls.RollAndEngageMacroForAnchor or 0) >= 2)
        end)
    end)

    T.Test("TickActiveMacro handles montage padding, fast rate, special/suppress/normal completion, and LastChainedSpell", function()
        WithMainHarness(function(env)
            local _, _, combatMagic = MakePlayerWorld()
            local spellObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            local montageObj = Mock.MakeUObject("AnimMontage /Game/Anim/Air_01")
            local spellActor = Mock.MakeUObject("DominionSpellActor /Game/Actor/Air_01", { Data = spellObj })

            local entry = {
                shortName = "Air_01",
                spellObj = spellObj,
                montageObj = montageObj,
                montageName = "Air_01_Montage",
                isSpecialSpell = false,
                suppressBaseSpell = false,
            }
            env.State.SpellRegistry = { air_01 = entry }
            env.State.ActiveMacro = {
                stages = { { category = "air", steps = { { assetName = "Air_01" } } } },
            }
            env.State.StageIndex = 1
            env.State.StepInStage = 1
            env.State.ModifierHeld = true
            env.modifierDown = true
            env.State.ActiveStageTargetSpeed = 2.0
            env.State.ActiveTimelines = { { id = 1 } }

            -- Repeat montage padding triggers AnimPadUntil
            env.State.LastScanTime = env.now
            env.activeMontageObj = montageObj
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue((env.State.AnimPadUntil or 0) > env.now)
            T.AssertTrue((env.calls.TimelineTick or 0) >= 1)

            -- After pad expires, curActor active -> applies montage rate and sets StepInFlight
            env.activeMontageObj = nil
            combatMagic.CurrentSpellActor = spellActor
            env.now = env.State.AnimPadUntil + 0.1
            env.loopCb()
            T.AssertTrue(env.State.StepInFlight)
            T.AssertEq(env.lastMontageRate, 2.0)

            -- Special spell rate cap
            entry.isSpecialSpell = true
            env.Config.MaxSpecialCastRate = 1.5
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertEq(env.lastMontageRate, 1.5)

            -- Special spell completes after 1.15s -> sets SpecialPostPauseUntil & advances
            env.now = env.now + 1.2
            env.loopCb()
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.State.SpecialPostPauseUntil or 0) > env.now)
            T.AssertTrue((env.calls.AdvanceLockedMacro or 0) >= 1)

            -- Suppress-base-spell with timeline
            combatMagic.CurrentSpellActor = nil
            entry.isSpecialSpell = false
            entry.suppressBaseSpell = true
            entry.montageObj = nil
            entry.hasTimeline = true
            entry.timeline = { estimatedDuration = 1.0 }
            env.State.SpecialPostPauseUntil = 0
            env.State.AnimPadUntil = 0
            env.State.StepInFlight = true
            env.State.InFlightStartedTime = env.now
            env.timelineBusy = false
            env.now = env.now + 0.2
            env.loopCb()
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.calls.AdvanceLockedMacro or 0) >= 2)

            -- Suppress-base-spell without timeline
            entry.hasTimeline = false
            env.State.StepInFlight = true
            env.State.InFlightStartedTime = env.now
            env.now = env.now + 0.70
            env.loopCb()
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.calls.AdvanceLockedMacro or 0) >= 3)

            -- Mismatched LastChainedSpell must NOT skip the current expected step
            entry.suppressBaseSpell = false
            combatMagic.CurrentSpellActor = nil
            combatMagic.LastChainedSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_02")
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertEq(env.calls.AdvanceLockedMacro or 0, 3)

            -- Matching LastChainedSpell advances when not StepInFlight and not curActor
            combatMagic.LastChainedSpell = spellObj
            env.now = env.now + 0.1
            env.loopCb()
            T.AssertTrue((env.calls.AdvanceLockedMacro or 0) >= 4)
        end)
    end)

    T.Test("TickAutoAttack triggers active macro step and hold-attack without modifier", function()
        WithMainHarness(function(env)
            MakePlayerWorld()
            local airObj = Mock.MakeUObject("DominionSpellData /Game/Spells/Air_01")
            env.State.SpellRegistry = { air_01 = { shortName = "Air_01", spellObj = airObj } }
            env.State.SpellChains = { air = { stepNames = { [0] = "Air_01" } } }
            env.rolledMacro = {
                stages = { { category = "air", steps = { { assetName = "Air_01" } } } },
            }

            -- Modifier held + attack down with no ActiveMacro -> rolls macro & triggers step
            env.State.LastScanTime = env.now
            env.State.ModifierHeld = true
            env.modifierDown = true
            env.attackDown = true
            env.State.LastAutoAttackTime = 0
            env.State.LastTriggeredSpellTime = 0
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertNotNil(env.State.ActiveMacro)
            T.AssertTrue(env.State.StepInFlight)

            -- Hold-attack without modifier (AutoAttackAllCombos = true)
            env.State.ModifierHeld = false
            env.modifierDown = false
            env.State.ActiveMacro = nil
            env.State.StepInFlight = false
            env.Config.EnableAutoAttackHold = true
            env.Config.AutoAttackAllCombos = true
            env.equippedAnchor = "air"
            env.mappedSpell = "Air_01"
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertTrue(env.State.StepInFlight)
            T.AssertEq(env.lastTriggeredEntry and env.lastTriggeredEntry.shortName, "Air_01")
        end)
    end)

    T.Test("regression: in-flight wand step does not self-pad, applies speed without curActor, and advances past recovery tail", function()
        WithMainHarness(function(env)
            local _, _, combatMagic = MakePlayerWorld()
            local wand1 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_Wand_01")
            local mont1 = Mock.MakeUObject("AnimMontage /Game/Anim/Fire_Wand_01")
            local entry1 = {
                shortName = "DA_Spell_Primary_Fire_Wand_01",
                spellObj = wand1,
                montageObj = mont1,
                montageName = "Fire_Wand_01",
                isSpecialSpell = false,
                suppressBaseSpell = false,
            }
            env.State.SpellRegistry = { da_spell_primary_fire_wand_01 = entry1 }
            env.State.ActiveMacro = {
                stages = {
                    {
                        category = "fire_wand",
                        steps = {
                            { assetName = "DA_Spell_Primary_Fire_Wand_01" },
                            { assetName = "DA_Spell_Primary_Fire_Wand_02" },
                        },
                    },
                },
            }
            env.State.StageIndex = 1
            env.State.StepInStage = 1
            env.State.ModifierHeld = true
            env.modifierDown = true
            env.State.ActiveStageTargetSpeed = 2.8
            env.State.StepInFlight = true
            env.State.InFlightSpellObj = wand1
            env.State.InFlightStartedTime = env.now
            env.State.AnimPadUntil = 0
            env.State._AppliedPadForCurrentStep = false
            env.State.LastScanTime = env.now

            -- Montage is active for the in-flight step, CurrentSpellActor already cleared
            combatMagic.CurrentSpellActor = nil
            env.activeMontageObj = mont1
            env.now = env.now + 0.05
            env.loopCb()

            -- Must NOT self-pad while StepInFlight is true, and MUST apply 2.8x play rate even with curActor == nil
            T.AssertEq(env.State.AnimPadUntil, 0)
            T.AssertNear(env.lastMontageRate, 2.8, 0.001)
            T.AssertTrue(env.State.StepInFlight)

            -- Once recoveryCancelElapsed (0.28 / 2.8 = 0.10s) elapses with curActor == nil, advance even if montage recovery tail is still playing
            env.now = env.now + 0.06
            env.loopCb()
            T.AssertFalse(env.State.StepInFlight)
            T.AssertTrue((env.calls.AdvanceLockedMacro or 0) >= 1)
        end)
    end)

    T.Test("regression: holding modifier primes macro immediately when TriggerComboOnModifierHold=false and clears lingering CastingTag on step transition", function()
        WithMainHarness(function(env)
            local _, _, combatMagic = MakePlayerWorld()
            local fire1 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01")
            local fire2 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_02")
            local clearedTag = false
            local tagsComp = Mock.MakeUObject("GameplayTagsComponent /Game/Tags", {
                GetTagCount = function() return clearedTag and 0 or 1 end,
                ClearLocalTag = function() clearedTag = true end,
            })
            combatMagic.CastingTag = { TagName = "Casting" }
            combatMagic.GameplayTagsComponent = tagsComp
            combatMagic.CurrentSpellActor = nil

            env.State.SpellRegistry = {
                da_spell_primary_fire_01 = { shortName = "DA_Spell_Primary_Fire_01", spellObj = fire1, categoryTag = "Fire" },
                da_spell_primary_fire_02 = { shortName = "DA_Spell_Primary_Fire_02", spellObj = fire2, prevSpellObj = fire1, categoryTag = "Fire" },
            }
            env.rolledMacro = {
                stages = {
                    { category = "fire", steps = { { assetName = "DA_Spell_Primary_Fire_02" } } },
                },
            }
            env.Config.TriggerComboOnModifierHold = false
            env.State.LastScanTime = env.now

            -- Holding modifier (Block) immediately rolls/primes macro without auto-firing until LMB is pressed
            env.modifierDown = true
            env.attackDown = false
            env.now = env.now + 0.5
            env.loopCb()
            T.AssertTrue(env.State.ModifierHeld)
            T.AssertTrue((env.calls.EngageModifierAndRollMacro or 0) >= 1)
            T.AssertNotNil(env.State.ActiveMacro)
            T.AssertFalse(env.State.StepInFlight)

            -- Pressing LMB while holding modifier clears lingering CastingTag (tag-only) and fires Fire_02 cleanly
            env.attackDown = true
            env.now = env.now + 0.5
            env.loopCb()
            T.AssertTrue(clearedTag)
            T.AssertTrue(env.State.StepInFlight)
            T.AssertEq(env.State.InFlightSpellObj, fire2)
        end)
    end)

    T.Test("QuickCast continuous hold repeats on holdInterval and cancels timelines on key release", function()
        WithMainHarness(function(env)
            local pc = MakePlayerWorld()
            local beamObj = Mock.MakeUObject("DominionSpellData /Game/Spells/ArcaneBeam")
            local beamEntry = {
                shortName = "ArcaneBeam",
                spellObj = beamObj,
                customDef = { continuous = true, holdInterval = 0.25 },
            }
            local normalEntry = {
                shortName = "NormalBolt",
                spellObj = beamObj,
                customDef = { holdInterval = 0.25 }, -- continuous not enabled -> must NOT auto-hold
            }
            env.State.SpellRegistry = { arcanebeam = beamEntry, normalbolt = normalEntry }
            env.State.QuickCastBindings = {
                { keysRaw = "One", modifier = "NONE", target = "ArcaneBeam" },
                { keysRaw = "Two", modifier = "NONE", target = "NormalBolt" },
            }
            env.Config.EnableQuickCastHotkeys = true
            env.Config.QuickCastRequireModifier = false
            env.State.LastScanTime = env.now
            env.State._LastQuickCastTime = 0

            local heldKeys = { One = true }
            pc.IsInputKeyDown = function(_, keyStruct)
                local kn = keyStruct and keyStruct.KeyName
                if type(kn) == "table" and kn.ToString then kn = kn:ToString() end
                return heldKeys[tostring(kn)] == true
            end

            -- 1. Press key -> initial cast + ActiveQuickCastHold started
            env.now = env.now + 1.0
            env.loopCb()
            local initialCount = env.calls.TriggerSpellEntryForPlayer or 0
            T.AssertEq(initialCount, 1, "initial QuickCast fires once")
            T.AssertNotNil(env.State.ActiveQuickCastHold, "ActiveQuickCastHold started for holdInterval spell")

            -- 2. Hold key past holdInterval -> repeats continuously
            env.now = env.now + 0.30
            env.loopCb()
            T.AssertEq(env.calls.TriggerSpellEntryForPlayer or 0, 2, "QuickCast hold repeats after holdInterval")
            T.AssertFalse(env.State._IsHoldRepeatCast == true, "_IsHoldRepeatCast cleared after repeat")

            -- 3. Release key -> stops hold and cancels timelines/animations
            local cancelReasons = {}
            local origCancel = package.loaded["timeline_runner"].CancelTimelines
            package.loaded["timeline_runner"].CancelTimelines = function(st, sp, reason, ...)
                table.insert(cancelReasons, reason)
                if origCancel then return origCancel(st, sp, reason, ...) end
            end
            heldKeys.One = false
            env.now = env.now + 0.10
            env.loopCb()
            package.loaded["timeline_runner"].CancelTimelines = origCancel
            T.AssertNil(env.State.ActiveQuickCastHold, "ActiveQuickCastHold cleared on key release")
            T.AssertEq(cancelReasons[1], "hold-released", "CancelTimelines called with hold-released on release")

            -- 4. Spell without continuous=true must NOT start ActiveQuickCastHold or repeat when held
            heldKeys.Two = true
            env.now = env.now + 1.0
            env.loopCb()
            local countAfterNormal = env.calls.TriggerSpellEntryForPlayer or 0
            T.AssertEq(countAfterNormal, 3, "NormalBolt fires once on press")
            T.AssertNil(env.State.ActiveQuickCastHold, "NormalBolt without continuous=true does not start hold")
            env.now = env.now + 0.50
            env.loopCb()
            T.AssertEq(env.calls.TriggerSpellEntryForPlayer or 0, 3, "NormalBolt does not repeat when held")
        end)
    end)

    T.Test("QuickCast Tap-vs-Hold split (holdTarget + holdThresholdMs) fires tap on early release and holdTarget on hold", function()
        WithMainHarness(function(env)
            local pc = MakePlayerWorld()
            local tapObj = Mock.MakeUObject("DominionSpellData /Game/Spells/QuickSlash")
            local holdObj = Mock.MakeUObject("DominionSpellData /Game/Spells/ChannelBeam")
            local tapEntry = { shortName = "QuickSlash", spellObj = tapObj, customDef = {} }
            local holdEntry = { shortName = "ChannelBeam", spellObj = holdObj, customDef = { continuous = true, holdInterval = 0.20 } }
            env.State.SpellRegistry = { quickslash = tapEntry, channelbeam = holdEntry }
            env.State.QuickCastBindings = {
                { keysRaw = "Three", modifier = "NONE", target = "QuickSlash", holdTarget = "ChannelBeam", holdThresholdMs = 200 },
            }
            env.Config.EnableQuickCastHotkeys = true
            env.Config.QuickCastRequireModifier = false
            env.State.LastScanTime = env.now
            env.State._LastQuickCastTime = 0

            local firedNames = {}
            local origTrigger = package.loaded["combat_engine"].TriggerSpellEntryForPlayer
            package.loaded["combat_engine"].TriggerSpellEntryForPlayer = function(cfg, st, p, entry, ...)
                table.insert(firedNames, entry and entry.shortName or "?")
                return origTrigger(cfg, st, p, entry, ...)
            end

            local heldKeys = { Three = true }
            pc.IsInputKeyDown = function(_, keyStruct)
                local kn = keyStruct and keyStruct.KeyName
                if type(kn) == "table" and kn.ToString then kn = kn:ToString() end
                return heldKeys[tostring(kn)] == true
            end

            -- 1. Press at t+1.0 -> deferred (neither fires yet)
            env.now = env.now + 1.0
            env.loopCb()
            T.AssertEq(#firedNames, 0, "press defers when holdTarget is set")

            -- 2. Release at +100ms (< 200ms threshold) -> immediately fires QuickSlash (tap)
            heldKeys.Three = false
            env.now = env.now + 0.10
            env.loopCb()
            T.AssertEq(#firedNames, 1, "early release fires tap spell immediately")
            T.AssertEq(firedNames[1], "QuickSlash")

            -- 3. Press at +0.50s and hold >= 200ms -> fires ChannelBeam (holdTarget), NOT QuickSlash
            heldKeys.Three = true
            env.now = env.now + 0.50
            env.loopCb()
            T.AssertEq(#firedNames, 1, "second press defers")
            env.now = env.now + 0.22
            env.loopCb()
            T.AssertEq(#firedNames, 2, "holding past 200ms fires holdTarget")
            T.AssertEq(firedNames[2], "ChannelBeam")
            T.AssertNotNil(env.State.ActiveQuickCastHold, "continuous holdTarget starts ActiveQuickCastHold")

            -- 4. Release after hold -> stops hold, does NOT fire QuickSlash
            heldKeys.Three = false
            env.now = env.now + 0.10
            env.loopCb()
            T.AssertEq(#firedNames, 2, "release after hold does not fire tap spell")
            T.AssertNil(env.State.ActiveQuickCastHold, "hold cleared on release")

            package.loaded["combat_engine"].TriggerSpellEntryForPlayer = origTrigger
        end)
    end)

    T.Test("Luminance regression: TickActiveMacro and TickAutoAttack respect CurrentAbilityActor so combos advance Fire_01 -> Fire_02 without skipping", function()
        WithMainHarness(function(env)
            local pc, _, cm = MakePlayerWorld()
            local fire1Obj = Mock.MakeUObject("ModularAbilityData /Game/Spells/DA_Spell_Primary_Fire_01", { GetAddress = function() return 0x1001 end })
            local fire2Obj = Mock.MakeUObject("ModularAbilityData /Game/Spells/DA_Spell_Primary_Fire_02", { GetAddress = function() return 0x1002 end })
            local fire1Entry = { shortName = "DA_Spell_Primary_Fire_01", spellObj = fire1Obj }
            local fire2Entry = { shortName = "DA_Spell_Primary_Fire_02", spellObj = fire2Obj }

            env.State.SpellRegistry = {
                da_spell_primary_fire_01 = fire1Entry,
                da_spell_primary_fire_02 = fire2Entry,
            }
            env.State.ActiveMacro = {
                raw = "Fire@bolt_1:2 -> Fire@bolt_2:2",
                stages = {
                    { elementLower = "fire", speed = 2.0, steps = { { assetName = "DA_Spell_Primary_Fire_01" } } },
                    { elementLower = "fire", speed = 2.0, steps = { { assetName = "DA_Spell_Primary_Fire_02" } } },
                },
            }
            env.State.StageIndex = 1
            env.State.StepInStage = 1
            env.State.ActiveStageTargetSpeed = 2.0
            env.State.ModifierHeld = true
            env.State.PrimaryAttackHeld = true
            env.State.LastScanTime = env.now
            env.State.LastAutoAttackTime = 0
            env.State.LastTriggeredSpellTime = 0
            env.Config.TriggerComboOnModifierHold = true
            env.Config.AutoAttackIntervalMs = 50
            env.modifierDown = true
            env.attackDown = true

            local firedNames = {}
            local origTrigger = package.loaded["combat_engine"].TriggerSpellEntryForPlayer
            package.loaded["combat_engine"].TriggerSpellEntryForPlayer = function(cfg, st, p, entry, ...)
                table.insert(firedNames, entry and entry.shortName or "?")
                -- Simulate Luminance setting CurrentAbilityActor (CurrentSpellActor remains nil)
                -- and returning a distinct UE4SS userdata wrapper for actor.Data with the same address
                cm.CurrentSpellActor = nil
                local dataWrapper = entry and entry.spellObj and Mock.MakeUObject(entry.spellObj:GetFullName()) or nil
                if dataWrapper and entry and entry.spellObj and entry.spellObj.GetAddress then
                    local addr = entry.spellObj:GetAddress()
                    dataWrapper.GetAddress = function() return addr end
                end
                cm.CurrentAbilityActor = Mock.MakeUObject("ModularAbilityActor /Game/Active/Actor_" .. tostring(#firedNames), {
                    Data = dataWrapper,
                })
                return origTrigger(cfg, st, p, entry, ...)
            end

            local origAdvance = package.loaded["combat_engine"].AdvanceLockedMacro
            package.loaded["combat_engine"].AdvanceLockedMacro = function(cfg, st, p, c, dbg)
                if st.StageIndex < #st.ActiveMacro.stages then
                    st.StageIndex = st.StageIndex + 1
                    st.StepInStage = 1
                else
                    st.StageIndex = 1
                    st.StepInStage = 1
                end
                if origAdvance then return origAdvance(cfg, st, p, c, dbg) end
            end

            -- 1. First tick fires Fire_01 and spawns CurrentAbilityActor
            env.now = env.now + 0.50
            env.loopCb()
            T.AssertEq(#firedNames, 1, "Fire_01 triggered on stage 1")
            T.AssertEq(firedNames[1], "DA_Spell_Primary_Fire_01")
            T.AssertTrue(env.State.StepInFlight, "StepInFlight set while Fire_01 is active")

            -- 2. Advance 0.25s (past 0.14s recoveryCancelElapsed) while CurrentAbilityActor is STILL active
            env.now = env.now + 0.25
            env.loopCb()
            T.AssertEq(env.State.StageIndex, 1, "must NOT advance to stage 2 while CurrentAbilityActor is active")
            T.AssertEq(#firedNames, 1, "must NOT trigger Fire_02 while CurrentAbilityActor is active")

            -- 3. Clear CurrentAbilityActor (Fire_01 cast finishes) -> advances to stage 2 and triggers Fire_02
            -- Simulate UE5 rejecting the first Fire_02 trigger (CurrentAbilityActor remains nil)
            local rejectNext = true
            local origWrappedTrigger = package.loaded["combat_engine"].TriggerSpellEntryForPlayer
            package.loaded["combat_engine"].TriggerSpellEntryForPlayer = function(cfg, st, p, entry, ...)
                if rejectNext then
                    rejectNext = false
                    table.insert(firedNames, entry and entry.shortName or "?")
                    cm.CurrentAbilityActor = nil
                    return true
                end
                return origWrappedTrigger(cfg, st, p, entry, ...)
            end

            cm.CurrentAbilityActor = nil
            env.now = env.now + 0.20
            env.loopCb()
            T.AssertEq(env.State.StageIndex, 2, "advanced to stage 2 once CurrentAbilityActor cleared")
            T.AssertEq(#firedNames, 2, "Fire_02 triggered cleanly after Fire_01 finished")
            T.AssertEq(firedNames[2], "DA_Spell_Primary_Fire_02")

            -- 4. Since Fire_02 actor never spawned (rejected), after 0.10s it retries stage 2 instead of skipping back to stage 1
            env.now = env.now + 0.10
            env.loopCb()
            T.AssertEq(env.State.StageIndex, 2, "must stay on stage 2 when Fire_02 trigger was rejected")
            T.AssertFalse(env.State.StepInFlight, "StepInFlight reset for retry")

            env.now = env.now + 0.08
            env.loopCb()
            T.AssertEq(env.State.StageIndex, 2, "retried Fire_02 on stage 2")
            T.AssertEq(#firedNames, 3, "Fire_02 retried and spawned")
            T.AssertEq(firedNames[3], "DA_Spell_Primary_Fire_02")

            package.loaded["combat_engine"].TriggerSpellEntryForPlayer = origTrigger
            package.loaded["combat_engine"].AdvanceLockedMacro = origAdvance
        end)
    end)
end)
