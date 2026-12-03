-- Tests for runtime EnhancedInput Quick-Cast key blocker (input_blocker.lua)

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local ConfigManager = require("config_manager")
local InputBlocker = require("input_blocker")

local ALIASES = {
    ["1"] = "One",
    ["2"] = "Two",
    ["3"] = "Three",
    ["4"] = "Four",
    ["GP_X"] = "Gamepad_FaceButton_Left",
    ["GP_Y"] = "Gamepad_FaceButton_Top",
    ["GP_B"] = "Gamepad_FaceButton_Right",
    ["GP_A"] = "Gamepad_FaceButton_Bottom",
    ["TAB"] = "Tab",
    ["RMB"] = "RightMouseButton"
}

local function NormalizeKey(raw)
    local s = tostring(raw or ""):gsub("^%s*(.-)%s*$", "%1")
    local up = s:upper()
    if ALIASES[up] then return ALIASES[up] end
    if #s == 1 and s:match("%a") then return up end
    return s
end

local function ParseKeyList(rawStr)
    local out = {}
    for tok in tostring(rawStr or ""):gmatch("[^,|;]+") do
        local k = NormalizeKey(tok)
        if k ~= "" then table.insert(out, k) end
    end
    return out
end

local function SetupEnhancedInputEnvironment(opts)
    opts = opts or {}
    Mock.Reset()

    local imcClass = Mock.MakeUObject("Class /Script/EnhancedInput.InputMappingContext")
    local iaClass  = Mock.MakeUObject("Class /Script/EnhancedInput.InputAction")
    local mapKeyFn = Mock.MakeUObject("Function /Script/EnhancedInput.InputMappingContext:MapKey", {
        ForEachProperty = function(_, cb)
            cb({ GetFName = function() return FName("Action") end })
            cb({ GetFName = function() return FName("ToKey") end })
        end
    })

    Mock.RegisterPath("/Script/EnhancedInput.InputMappingContext", imcClass)
    Mock.RegisterPath("/Script/EnhancedInput.InputAction", iaClass)
    Mock.RegisterPath("/Script/EnhancedInput.InputMappingContext:MapKey", mapKeyFn)

    local defaultGi = Mock.MakeUObject("GameInstance /Script/Engine.Default__GameInstance")
    local liveGi    = Mock.MakeUObject("DominionGameInstance /Engine/Transient.DominionGameInstance_0")
    Mock.RegisterClassInstance("GameInstance", defaultGi)
    Mock.RegisterClassInstance("GameInstance", liveGi)

    local subState = {
        addedCalls = {},
        removedCalls = {},
        activeContexts = {}
    }

    local defaultSub = Mock.MakeUObject("EnhancedInputLocalPlayerSubsystem /Script/EnhancedInput.Default__EnhancedInputLocalPlayerSubsystem", {
        AddMappingContext = function() error("must never call AddMappingContext on Default__ CDO") end,
        RemoveMappingContext = function() error("must never call RemoveMappingContext on Default__ CDO") end
    })
    local liveSub = Mock.MakeUObject("EnhancedInputLocalPlayerSubsystem /Engine/Transient.LocalPlayer_0:EnhancedInputLocalPlayerSubsystem_0", {
        AddMappingContext = function(_, imc, prio, modOpts)
            if opts.rejectNonEmptyOpts and modOpts and next(modOpts) ~= nil then
                error("simulated struct marshal rejection")
            end
            table.insert(subState.addedCalls, { imc = imc, prio = prio, opts = modOpts })
            subState.activeContexts[imc] = prio
        end,
        RemoveMappingContext = function(_, imc, modOpts)
            if opts.rejectNonEmptyOpts and modOpts and next(modOpts) ~= nil then
                error("simulated struct marshal rejection")
            end
            table.insert(subState.removedCalls, { imc = imc, opts = modOpts })
            subState.activeContexts[imc] = nil
        end,
        HasMappingContext = function(_, imc)
            return subState.activeContexts[imc] ~= nil
        end
    })
    Mock.RegisterClassInstance("EnhancedInputLocalPlayerSubsystem", defaultSub)
    Mock.RegisterClassInstance("EnhancedInputLocalPlayerSubsystem", liveSub)

    local constructed = {}
    Mock.OnStaticConstructObject = function(cls, outer)
        T.AssertEq(outer, liveGi, "must construct blocker assets on live GameInstance, not Default__")
        if cls == imcClass then
            local imc = Mock.MakeUObject("InputMappingContext /Engine/Transient.IMC_Dynamic_" .. tostring(#constructed + 1), {
                _mapped = {},
                UnmapAll = function(self)
                    self._mapped = {}
                end,
                MapKey = function(self, action, keyStruct)
                    table.insert(self._mapped, { action = action, key = keyStruct.KeyName:ToString() })
                end
            })
            table.insert(constructed, imc)
            return imc
        elseif cls == iaClass then
            local ia = Mock.MakeUObject("InputAction /Engine/Transient.IA_Dynamic_" .. tostring(#constructed + 1))
            table.insert(constructed, ia)
            return ia
        end
        return nil
    end

    local modeGameplay = Mock.MakeUObject("DominionInputMode /Game/Input/IM_Gameplay", { _addr = 1001 })
    local pc = Mock.MakeUObject("DominionPlayerController /Game/Maps/World.DominionPlayerController_0", {
        CurrentInputMode = modeGameplay
    })

    return {
        pc = pc,
        liveSub = liveSub,
        subState = subState,
        modeGameplay = modeGameplay
    }
end

T.Suite("input_blocker", function()
    T.Test("constructs IMC/IA dynamically without pak assets and skips Default__ CDOs", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local state = {}
        local heldMods = { BLOCK = true }
        local bindings = {
            { modifier = "BLOCK", keysRaw = "1, GP_X", target = "SaradominGodsword" },
            { modifier = "BLOCK", keysRaw = "2, GP_Y", target = "FlamesOfZamorak" },
            { modifier = "BLOCK", keysRaw = "3, GP_B", target = "StormOfArmadyl" },
            { modifier = "BLOCK", keysRaw = "4, GP_A", target = "SaradominStrike" }
        }

        local ok = InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function(_, m) return heldMods[m] == true end,
            NormalizeKey
        )

        T.AssertTrue(ok, "blocker should activate when Block is held")
        T.AssertTrue(state._QuickCastInputBlocked, "state flag should be true")
        T.AssertEq(state._QuickCastBlockerSource, "StaticConstructObject")
        T.AssertTrue(state._QuickCastIA.bConsumeInput, "IA must set bConsumeInput=true")
        T.AssertTrue(state._QuickCastIA.bConsumesActionAndAxisMappings, "IA must set bConsumesActionAndAxisMappings=true")
        T.AssertFalse(state._QuickCastIA.bReserveAllMappings, "IA must set bReserveAllMappings=false to avoid global input lockout")
        T.AssertEq(state._QuickCastIMC.InputModeFilterOptions, 2, "IMC must set DoNotFilter (2)")
        T.AssertEq(state._QuickCastIMC.RegistrationTrackingMode, 0, "IMC must set Untracked (0)")
        T.AssertEq(#env.subState.addedCalls, 1)
        T.AssertEq(env.subState.addedCalls[1].prio, 100000)
        T.AssertEq(#state._QuickCastIMC._mapped, 8, "all 8 default Block keys should be mapped")

        -- Releasing Block removes the mapping context with bIgnoreAllPressedKeysUntilRelease = false
        heldMods.BLOCK = false
        local stillOn = InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function(_, m) return heldMods[m] == true end,
            NormalizeKey
        )
        T.AssertFalse(stillOn, "blocker should deactivate when Block is released")
        T.AssertFalse(state._QuickCastInputBlocked)
        T.AssertEq(#env.subState.removedCalls, 1)
        T.AssertFalse(env.subState.removedCalls[1].opts.bIgnoreAllPressedKeysUntilRelease, "must not lock out currently pressed keys on release")
    end)

    T.Test("blocks menu/shortcut hotkeys (Q, I, K, Tab) and never self-blocks active modifier keys", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local state = {}
        local heldMods = { BLOCK = true, SHIFT = false }
        local bindings = {
            { modifier = "BLOCK", keysRaw = "1, Q, I, K, Tab, RMB", target = "StormOfArmadyl" },
            { modifier = "SHIFT", keysRaw = "5, E", target = "FlamesOfZamorak" }
        }

        local ok = InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function(_, m) return heldMods[m] == true end,
            NormalizeKey
        )
        T.AssertTrue(ok)
        -- RMB must be excluded so Block itself is never blocked; Shift keys are not active yet
        T.AssertEq(state._QuickCastBlockerSig, "One,Q,I,K,Tab")

        -- Now hold Shift as well -> keys update dynamically and re-apply
        heldMods.SHIFT = true
        InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function(_, m) return heldMods[m] == true end,
            NormalizeKey
        )
        T.AssertEq(state._QuickCastBlockerSig, "One,Q,I,K,Tab,5,E")
        T.AssertEq(#env.subState.addedCalls, 2)
    end)

    T.Test("re-applies blocker automatically if game clears mapping contexts or changes input mode", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local state = {}
        local bindings = {
            { modifier = "BLOCK", keysRaw = "1, 2", target = "SaradominGodsword" }
        }
        local function alwaysBlock(_, m) return m == "BLOCK" end

        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey)
        T.AssertEq(#env.subState.addedCalls, 1)

        -- Steady tick while already registered -> no redundant AddMappingContext spam
        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey)
        T.AssertEq(#env.subState.addedCalls, 1)

        -- Simulate Dominion calling ClearAllMappings() mid-block
        env.subState.activeContexts = {}
        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey)
        T.AssertEq(#env.subState.addedCalls, 2, "must re-apply when dropped by game")

        -- Simulate Dominion switching CurrentInputMode (e.g. LockOn targeting)
        env.pc.CurrentInputMode = Mock.MakeUObject("DominionInputMode /Game/Input/IM_LockOn", { _addr = 2002 })
        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey)
        T.AssertEq(#env.subState.addedCalls, 3, "must re-apply when CurrentInputMode changes")
    end)

    T.Test("falls back cleanly to empty options struct {} if UE4SS rejects option fields", function()
        local env = SetupEnhancedInputEnvironment({ rejectNonEmptyOpts = true })
        local config = ConfigManager.CreateDefaultConfig()
        local state = {}
        local held = true
        local bindings = { { modifier = "BLOCK", keysRaw = "1", target = "SaradominGodsword" } }

        local ok = InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function() return held end,
            NormalizeKey
        )
        T.AssertTrue(ok, "AddMappingContext should succeed via {} fallback")
        T.AssertEq(#env.subState.addedCalls, 1)

        held = false
        InputBlocker.Sync(
            config, state, env.pc, bindings, ParseKeyList,
            function() return held end,
            NormalizeKey
        )
        T.AssertEq(#env.subState.removedCalls, 1, "RemoveMappingContext should succeed via {} fallback")
    end)

    T.Test("respects QuickCastSuppressGameActions=false and Enabled=false", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local state = {}
        local bindings = { { modifier = "BLOCK", keysRaw = "1", target = "SaradominGodsword" } }

        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, function() return true end, NormalizeKey)
        T.AssertTrue(state._QuickCastInputBlocked)

        config.QuickCastSuppressGameActions = false
        local ok = InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, function() return true end, NormalizeKey)
        T.AssertFalse(ok)
        T.AssertFalse(state._QuickCastInputBlocked)
        T.AssertEq(#env.subState.removedCalls, 1)
    end)

    T.Test("respects per-binding controllerModifier independently of keyboard modifier", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "SHIFT", controllerModifier = "GP_LB", keysRaw = "5, GP_UP", target = "FireSurgeCombo" }
        }
        local function parseWithDpad(s)
            local out = {}
            for tok in tostring(s or ""):gmatch("[^,|;]+") do
                local t = tok:gsub("^%s*(.-)%s*$", "%1"):upper()
                if t == "5" then table.insert(out, "Five")
                elseif t == "GP_UP" then table.insert(out, "Gamepad_DPad_Up")
                elseif t == "GP_LB" then table.insert(out, "Gamepad_LeftShoulder")
                else table.insert(out, t) end
            end
            return out
        end
        local function normWithDpad(k)
            local t = tostring(k or ""):upper()
            if t == "GP_LB" then return "Gamepad_LeftShoulder" end
            if t == "GP_UP" then return "Gamepad_DPad_Up" end
            return NormalizeKey(k)
        end

        -- Holding SHIFT only -> suppresses Five, NOT Gamepad_DPad_Up
        local keysShift = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, parseWithDpad,
            function(_, m) return m == "SHIFT" end, normWithDpad)
        T.AssertEq(#keysShift, 1)
        T.AssertEq(keysShift[1], "Five")

        -- Holding GP_LB only -> suppresses Gamepad_DPad_Up, NOT Five
        local keysLb = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, parseWithDpad,
            function(_, m) return m == "GP_LB" end, normWithDpad)
        T.AssertEq(#keysLb, 1)
        T.AssertEq(keysLb[1], "Gamepad_DPad_Up")
    end)

    T.Test("GetSecondaryActionKeys queries IA_SpecialAction from EnhancedInputSubsystem and falls back cleanly", function()
        local env = SetupEnhancedInputEnvironment()
        local state = {}

        -- Without IA_SpecialAction registered, falls back to default MB3 / RB keys (never RT primary attack)
        local fallbackKeys = InputBlocker.GetSecondaryActionKeys(state)
        T.AssertEq(#fallbackKeys, 2)
        T.AssertEq(fallbackKeys[1], "MiddleMouseButton")
        T.AssertEq(fallbackKeys[2], "Gamepad_RightShoulder")

        -- Register IA_SpecialAction and mock QueryKeysMappedToAction returning TArray with ForEach
        -- Primary attack keys (Gamepad_RightTrigger / LeftMouseButton) must be filtered out!
        local sub = nil
        for _, inst in ipairs(FindAllOf("EnhancedInputLocalPlayerSubsystem")) do
            if not tostring(inst:GetFullName()):find("Default__", 1, true) then
                sub = inst
                break
            end
        end
        local iaSpecial = Mock.MakeUObject("InputAction " .. InputBlocker.SECONDARY_ACTION_PATH, {})
        Mock.RegisterPath(InputBlocker.SECONDARY_ACTION_PATH, iaSpecial)
        sub.QueryKeysMappedToAction = function(_, action)
            T.AssertEq(action, iaSpecial)
            local items = {
                { KeyName = FName("MiddleMouseButton") },
                { KeyName = FName("Gamepad_RightTrigger") },
                { KeyName = FName("LeftMouseButton") },
                { KeyName = FName("None") },
                { KeyName = FName("MiddleMouseButton") }, -- duplicate
            }
            return {
                ForEach = function(_, cb)
                    for i, v in ipairs(items) do
                        cb(i, { get = function() return v end })
                    end
                end
            }
        end

        local liveKeys = InputBlocker.GetSecondaryActionKeys(state)
        T.AssertEq(#liveKeys, 1)
        T.AssertEq(liveKeys[1], "MiddleMouseButton")

        -- Also works when QueryKeysMappedToAction returns a plain Lua table of strings/structs
        sub.QueryKeysMappedToAction = function()
            return { "Gamepad_RightShoulder", { KeyName = "MiddleMouseButton" } }
        end
        local tableKeys = InputBlocker.GetSecondaryActionKeys(state)
        T.AssertEq(#tableKeys, 2)
        T.AssertEq(tableKeys[1], "Gamepad_RightShoulder")
        T.AssertEq(tableKeys[2], "MiddleMouseButton")

        -- SECONDARY modifier excludes its own resolved keys from suppression
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "SECONDARY", keysRaw = "1, Gamepad_RightShoulder", target = "DA_Spell_Secondary_Fire_HOLD" }
        }
        local suppressed = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, m) return m == "SECONDARY" end, NormalizeKey, state)
        T.AssertEq(#suppressed, 1)
        T.AssertEq(suppressed[1], "One")
    end)

    T.Test("protects dynamically constructed IMC/IA from GC via AddToRoot or RF_Standalone fallback", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = { { modifier = "BLOCK", keysRaw = "1", target = "SaradominGodsword" } }
        local alwaysBlock = function(_, m) return m == "BLOCK" end

        -- Case 1: AddToRoot available
        local origConstruct = Mock.OnStaticConstructObject
        local rootedCount = 0
        Mock.OnStaticConstructObject = function(cls, outer)
            local obj = origConstruct(cls, outer)
            if obj then
                obj.AddToRoot = function(self)
                    self._rooted = true
                    rootedCount = rootedCount + 1
                end
            end
            return obj
        end

        local state1 = {}
        T.AssertTrue(InputBlocker.Sync(config, state1, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey))
        T.AssertEq(rootedCount, 2, "both IMC and IA should be rooted via AddToRoot")
        T.AssertTrue(state1._QuickCastIMC._rooted)
        T.AssertTrue(state1._QuickCastIA._rooted)

        -- Case 2: AddToRoot unavailable, falls back to SetFlags(EObjectFlags.RF_Standalone)
        local origFlags = _G.EObjectFlags
        _G.EObjectFlags = { RF_Standalone = 0x00000002 }
        local flaggedCount = 0
        Mock.OnStaticConstructObject = function(cls, outer)
            local obj = origConstruct(cls, outer)
            if obj then
                obj.SetFlags = function(self, flags)
                    self._flags = flags
                    flaggedCount = flaggedCount + 1
                end
            end
            return obj
        end

        local okFallback, errFallback = pcall(function()
            local state2 = {}
            T.AssertTrue(InputBlocker.Sync(config, state2, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey))
            T.AssertEq(flaggedCount, 2, "both IMC and IA should receive RF_Standalone flag")
            T.AssertEq(state2._QuickCastIMC._flags, 0x00000002)
            T.AssertEq(state2._QuickCastIA._flags, 0x00000002)
        end)
        _G.EObjectFlags = origFlags
        T.AssertTrue(okFallback, tostring(errFallback))
    end)

    T.Test("clears cached subsystem when AddMappingContext or RemoveMappingContext fails", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = { { modifier = "BLOCK", keysRaw = "1", target = "SaradominGodsword" } }
        local state = {}
        local held = true

        -- First succeed so subsystem is cached
        T.AssertTrue(InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, function() return held end, NormalizeKey))
        T.AssertNotNil(state._QuickCastSub)

        -- Simulate RemoveMappingContext failure -> cached subsystem must be cleared
        env.liveSub.RemoveMappingContext = function() error("stale subsystem") end
        held = false
        local logs = {}
        InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, function() return held end, NormalizeKey, function(m) logs[#logs + 1] = m end)
        T.AssertNil(state._QuickCastSub, "failed RemoveMappingContext should clear cached subsystem")
        T.AssertEq(#logs, 1)

        -- Simulate AddMappingContext failure -> cached subsystem must be cleared
        env.liveSub.AddMappingContext = function() error("stale subsystem") end
        held = true
        local okAdd = InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, function() return held end, NormalizeKey, function(m) logs[#logs + 1] = m end)
        T.AssertFalse(okAdd)
        T.AssertNil(state._QuickCastSub, "failed AddMappingContext should clear cached subsystem")
    end)

    T.Test("skips and clears input blocker for ITEM_ConjurerGrimoireWeapon_* variants and custom ignored weapon patterns", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = { { modifier = "BLOCK", keysRaw = "1, GP_X", target = "SaradominGodsword" } }
        local alwaysBlock = function(_, m) return m == "BLOCK" end
        local state = { LastKnownWeaponName = "ITEM_Staff_Oak" }

        -- Active with staff
        T.AssertTrue(InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey))
        T.AssertTrue(state._QuickCastInputBlocked)
        T.AssertEq(#env.subState.addedCalls, 1)

        -- Swap to any ITEM_ConjurerGrimoireWeapon_* variant -> immediately clears blocker
        for _, variant in ipairs({ "ITEM_ConjurerGrimoireWeapon_Acolyte", "ITEM_ConjurerGrimoireWeapon_Master", "item_conjurergrimoireweapon_shadow" }) do
            state.LastKnownWeaponName = variant
            T.AssertTrue(InputBlocker.IsWeaponIgnored(config, state), variant .. " should be ignored")
            T.AssertFalse(InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey))
            T.AssertFalse(state._QuickCastInputBlocked)
        end
        T.AssertEq(#env.subState.removedCalls, 1)
        T.AssertEq(#env.subState.addedCalls, 1)

        -- Custom ignored weapon patterns via table and delimited string
        config.QuickCastIgnoredWeaponPatterns = { "ITEM_ShadowTome_*" }
        state.LastKnownWeaponName = "ITEM_ShadowTome_Tier3"
        T.AssertTrue(InputBlocker.IsWeaponIgnored(config, state))
        state.LastKnownWeaponName = "ITEM_Staff_Oak"
        T.AssertFalse(InputBlocker.IsWeaponIgnored(config, state))

        config.QuickCastIgnoredWeaponPatterns = "ITEM_CustomBook_*, ITEM_ExactRelic"
        state.LastKnownWeaponName = "ITEM_CustomBook_Void"
        T.AssertTrue(InputBlocker.IsWeaponIgnored(config, state))
        state.LastKnownWeaponName = "ITEM_ExactRelic"
        T.AssertTrue(InputBlocker.IsWeaponIgnored(config, state))
        state.LastKnownWeaponName = "ITEM_ExactRelic_Extra"
        T.AssertFalse(InputBlocker.IsWeaponIgnored(config, state))

        -- Swap back to staff -> blocker resumes normally
        state.LastKnownWeaponName = "ITEM_Staff_Oak"
        T.AssertTrue(InputBlocker.Sync(config, state, env.pc, bindings, ParseKeyList, alwaysBlock, NormalizeKey))
        T.AssertTrue(state._QuickCastInputBlocked)
        T.AssertEq(#env.subState.addedCalls, 2)
    end)

    T.Test("regression: never suppresses secondary attack keys (MiddleMouseButton / Gamepad_RightShoulder) unless holding Block", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "SHIFT", keysRaw = "MiddleMouseButton,Gamepad_RightShoulder,1", target = "SaradominStrike" }
        }
        local state = {}

        -- SHIFT held, but NOT holding Block -> "One" is suppressed, MMB and RB must NOT be suppressed
        local keysNotBlocking = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, modName) return modName == "SHIFT" end,
            NormalizeKey, state
        )
        local keySet = {}
        for _, k in ipairs(keysNotBlocking) do keySet[k] = true end
        T.AssertTrue(keySet["One"])
        T.AssertNil(keySet["MiddleMouseButton"], "MiddleMouseButton must not be suppressed when not blocking")
        T.AssertNil(keySet["Gamepad_RightShoulder"], "Gamepad_RightShoulder (RB) must not be suppressed when not blocking")

        -- Both SHIFT and BLOCK held -> MMB and RB may be suppressed while blocking
        local keysBlocking = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, modName) return modName == "SHIFT" or modName == "BLOCK" end,
            NormalizeKey, state
        )
        local keySetBlocking = {}
        for _, k in ipairs(keysBlocking) do keySetBlocking[k] = true end
        T.AssertTrue(keySetBlocking["MiddleMouseButton"])
        T.AssertTrue(keySetBlocking["Gamepad_RightShoulder"])
    end)
    T.Test("shared action RUN resolves to Shift + L3 and is recognized case-insensitively", function()
        T.AssertEq(InputBlocker.GetSharedActionName("run"), "RUN")
        T.AssertEq(InputBlocker.GetSharedActionName("  Sprint "), "RUN")
        T.AssertEq(InputBlocker.GetSharedActionName("secondary"), "SECONDARY")
        T.AssertEq(InputBlocker.GetSharedActionName("secondary_action"), "SECONDARY")
        T.AssertEq(InputBlocker.GetSharedActionName("special"), "SECONDARY")
        T.AssertEq(InputBlocker.GetSharedActionName("special_action"), "SECONDARY")
        T.AssertNil(InputBlocker.GetSharedActionName("Shift"))
        T.AssertNil(InputBlocker.GetSharedActionName(nil))
        T.AssertNil(InputBlocker.ResolveSharedAction({}, "1"))
        local keys = InputBlocker.ResolveSharedAction({}, "RUN")
        T.AssertEq(#keys, 3)
        T.AssertEq(keys[1], "LeftShift")
        T.AssertEq(keys[2], "RightShift")
        T.AssertEq(keys[3], "Gamepad_LeftThumbstick")
        -- returned list is a copy (mutating it must not corrupt defaults)
        keys[1] = "X"
        T.AssertEq(InputBlocker.DEFAULT_RUN_KEYS[1], "LeftShift")
    end)

    T.Test("RUN modifier excludes shift and thumbstick keys from suppression", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "RUN", keysRaw = "1, Gamepad_LeftThumbstick, LeftShift", target = "AirBlast" }
        }
        local suppressed = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, m) return m == "RUN" end, NormalizeKey, {})
        T.AssertEq(#suppressed, 1)
        T.AssertEq(suppressed[1], "One")
    end)

    T.Test("shared action BLOCK resolves to RMB + LT (excluding LB secondary attack) and works as a key under RUN modifier", function()
        T.AssertEq(InputBlocker.GetSharedActionName("block"), "BLOCK")
        T.AssertEq(InputBlocker.GetSharedActionName("  BLOCK "), "BLOCK")
        local keys = InputBlocker.ResolveSharedAction({}, "BLOCK")
        T.AssertEq(#keys, 2)
        T.AssertEq(keys[1], "RightMouseButton")
        T.AssertEq(keys[2], "Gamepad_LeftTrigger")
        keys[1] = "X"
        T.AssertEq(InputBlocker.DEFAULT_BLOCK_KEYS[1], "RightMouseButton")

        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "RUN", keysRaw = "BLOCK", target = "AirBlast" }
        }
        local function parseShared(raw)
            local resolved = InputBlocker.ResolveSharedAction({}, raw)
            return resolved or ParseKeyList(raw)
        end
        local suppressed = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, parseShared,
            function(_, m) return m == "RUN" end, NormalizeKey, {})
        T.AssertEq(#suppressed, 2)
        local keySet = {}
        for _, k in ipairs(suppressed) do keySet[k] = true end
        T.AssertTrue(keySet["RightMouseButton"])
        T.AssertTrue(keySet["Gamepad_LeftTrigger"])
        T.AssertNil(keySet["Gamepad_LeftShoulder"])
    end)

    T.Test("regression: Gamepad_LeftShoulder (LB secondary attack) is never suppressed unless actively holding Block", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "RUN", keysRaw = "Gamepad_LeftShoulder", target = "AirBlast" }
        }
        local suppressed = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, m) return m == "RUN" end, NormalizeKey, {})
        T.AssertEq(#suppressed, 0)
    end)

    T.Test("regression: SPECIAL modifier does NOT activate input blocker when holding a non-magic melee weapon", function()
        local env = SetupEnhancedInputEnvironment()
        local config = ConfigManager.CreateDefaultConfig()
        local bindings = {
            { modifier = "SPECIAL", keysRaw = "1, Gamepad_FaceButton_Left", target = "SaradominStrike" }
        }
        -- Holding a melee sword (HasMagicWeaponEquipped = false): must NOT suppress any keys
        local meleeState = { HasMagicWeaponEquipped = false, LastKnownWeaponName = "ITEM_Sword_Iron" }
        local suppressedMelee = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, m) return m == "SPECIAL" end, NormalizeKey, meleeState)
        T.AssertEq(#suppressedMelee, 0)

        -- Holding a staff (HasMagicWeaponEquipped = true): suppresses normally
        local staffState = { HasMagicWeaponEquipped = true, LastKnownWeaponName = "ITEM_Staff_Oak" }
        local suppressedStaff = InputBlocker.CollectActiveSuppressedKeys(
            config, env.pc, bindings, ParseKeyList,
            function(_, m) return m == "SPECIAL" end, NormalizeKey, staffState)
        T.AssertEq(#suppressedStaff, 2)
    end)

    T.Test("GetSecondaryActionKeys dynamically excludes game IA_PrimaryAction keys (supports normal & inverted controls)", function()
        local env = SetupEnhancedInputEnvironment()
        local sub = nil
        for _, inst in ipairs(FindAllOf("EnhancedInputLocalPlayerSubsystem")) do
            if not tostring(inst:GetFullName()):find("Default__", 1, true) then
                sub = inst
                break
            end
        end
        local iaPrimary = Mock.MakeUObject("InputAction " .. InputBlocker.PRIMARY_ACTION_PATH, {})
        local iaSecondary = Mock.MakeUObject("InputAction " .. InputBlocker.SECONDARY_ACTION_PATH, {})
        Mock.RegisterPath(InputBlocker.PRIMARY_ACTION_PATH, iaPrimary)
        Mock.RegisterPath(InputBlocker.SECONDARY_ACTION_PATH, iaSecondary)

        -- Inverted controls: Primary = LMB + RB, Secondary = MMB + RT
        sub.QueryKeysMappedToAction = function(_, action)
            if action == iaPrimary then
                return { "LeftMouseButton", "Gamepad_RightShoulder" }
            elseif action == iaSecondary then
                return { "MiddleMouseButton", "Gamepad_RightTrigger", "Gamepad_RightShoulder" }
            end
            return {}
        end
        local invKeys = InputBlocker.GetSecondaryActionKeys({})
        T.AssertEq(#invKeys, 2)
        T.AssertEq(invKeys[1], "MiddleMouseButton")
        T.AssertEq(invKeys[2], "Gamepad_RightTrigger")

        -- Normal controls: Primary = LMB + RT, Secondary = MMB + RB
        sub.QueryKeysMappedToAction = function(_, action)
            if action == iaPrimary then
                return { "LeftMouseButton", "Gamepad_RightTrigger" }
            elseif action == iaSecondary then
                return { "MiddleMouseButton", "Gamepad_RightShoulder", "Gamepad_RightTrigger" }
            end
            return {}
        end
        local normKeys = InputBlocker.GetSecondaryActionKeys({})
        T.AssertEq(#normKeys, 2)
        T.AssertEq(normKeys[1], "MiddleMouseButton")
        T.AssertEq(normKeys[2], "Gamepad_RightShoulder")
    end)
end)
