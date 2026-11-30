-- Unit & regression tests for Casting Lockout Guards (weapon unequip & timeout recovery)

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local CombatEngine = require("combat_engine")
local ConfigManager = require("config_manager")

local function MakeFreshState()
    return {
        ModifierHeld = false,
        HasMagicWeaponEquipped = true,
        _PrevHasMagicWeaponEquipped = true,
        ActiveMacro = nil,
        StageIndex = 1,
        StepInStage = 1,
        PendingAnchorReturn = false,
        StepInFlight = false,
        InFlightSpellObj = nil,
        InFlightStartedTime = 0,
        ModCastInFlightSpellObj = nil,
        ModCastInFlightStartedTime = 0,
        LastForcedMontageObj = nil,
        LastForcedMontageStartedTime = 0,
        ActiveTimelines = {},
        SpellRegistry = {},
        SpellChains = {},
        ParsedMacros = {},
    }
end

local function MakeCastFixtures()
    local cancelCalls = 0
    local removedTags = {}

    local bpLib = Mock.MakeUObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
        RemoveTagFromPlayerCharacter = function(_, _, tag)
            removedTags[#removedTags + 1] = tag
        end,
    })
    Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

    local spellData = Mock.MakeUObject("/Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
    local spellActor = Mock.MakeUObject("/Game/Spells/BP_SpellActor_Fire_01", {
        Data = spellData,
    })

    local combatMagic = Mock.MakeUObject("/Game/Test.CombatMagic", {
        CurrentSpellActor = spellActor,
        CastingTag = "State.Casting",
        Server_CancelSpell = function(self)
            cancelCalls = cancelCalls + 1
            self.CurrentSpellActor = nil
        end,
    })

    local activeMontage = Mock.MakeUObject("/Game/Anims/AM_FireCast")
    local animInst = Mock.MakeUObject("/Game/Test.AnimInst", {
        GetCurrentActiveMontage = function() return activeMontage end,
        Montage_Stop = function() end,
    })
    local mesh = Mock.MakeUObject("/Game/Test.Mesh", {
        GetAnimInstance = function() return animInst end,
    })
    local pawn = Mock.MakeUObject("/Game/Test.PlayerPawn", {
        Mesh = mesh,
    })

    return {
        pawn = pawn,
        combatMagic = combatMagic,
        spellData = spellData,
        spellActor = spellActor,
        activeMontage = activeMontage,
        getCancelCalls = function() return cancelCalls end,
        getRemovedTags = function() return removedTags end,
    }
end

T.Suite("Casting Lockout Guards (Weapon Unequip & Timeout)", function()
    T.Test("IsSpellCastInFlight auto-clears StepInFlight, ModCastInFlightSpellObj, and LastForcedMontageObj after timeout", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local state = MakeFreshState()

        -- 1. StepInFlight blocks before timeout and clears at timeout
        state.StepInFlight = true
        state.InFlightSpellObj = fx.spellData
        state.InFlightStartedTime = 10.0

        local blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 12.0, 4.5)
        T.AssertTrue(blocked)
        T.AssertEq(reason, "step-in-flight")

        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 14.6, 4.5)
        T.AssertFalse(blocked)
        T.AssertNil(reason)
        T.AssertFalse(state.StepInFlight)
        T.AssertNil(state.InFlightSpellObj)

        -- 2. ModCastInFlightSpellObj blocks before timeout and clears at timeout
        state.ModCastInFlightSpellObj = fx.spellData
        state.ModCastInFlightStartedTime = 20.0

        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 22.0, 4.5)
        T.AssertTrue(blocked)
        T.AssertEq(reason, "active-mod-spell")

        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 25.0, 4.5)
        T.AssertFalse(blocked)
        T.AssertNil(reason)
        T.AssertNil(state.ModCastInFlightSpellObj)

        -- 3. LastForcedMontageObj blocks before timeout and clears at timeout
        state.LastForcedMontageObj = fx.activeMontage
        state.LastForcedMontageStartedTime = 30.0

        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 31.5, 4.5)
        T.AssertTrue(blocked)
        T.AssertEq(reason, "active-mod-montage")

        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 35.0, 4.5)
        T.AssertFalse(blocked)
        T.AssertNil(reason)
        T.AssertNil(state.LastForcedMontageObj)
    end)

    T.Test("ShouldBlockForInFlightCast respects config.CastLockoutTimeoutSec", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        cfg.PreventAbilityCanceling = true
        cfg.CastLockoutTimeoutSec = 2.0

        local state = MakeFreshState()
        state.StepInFlight = true
        state.InFlightStartedTime = 100.0

        local blocked = CombatEngine.ShouldBlockForInFlightCast(cfg, state, fx.pawn, fx.combatMagic, nil, 101.0)
        T.AssertTrue(blocked)

        blocked = CombatEngine.ShouldBlockForInFlightCast(cfg, state, fx.pawn, fx.combatMagic, nil, 102.1)
        T.AssertFalse(blocked)
        T.AssertFalse(state.StepInFlight)
    end)

    T.Test("EnforceCastingLockoutGuard clears cast state and CastingTag when magic weapon is unequipped", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        local state = MakeFreshState()
        local logs = {}

        state.HasMagicWeaponEquipped = false
        state._PrevHasMagicWeaponEquipped = true
        state.StepInFlight = true
        state.InFlightStartedTime = 50.0
        state.ModCastInFlightSpellObj = fx.spellData
        state.ModCastInFlightStartedTime = 50.0
        state.ActiveMacro = { stages = {} }
        state.ActiveTimelines = { { finished = false, overlapPolicy = "replace" } }

        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 50.5,
            function(m) logs[#logs + 1] = m end,
            function() end
        )

        T.AssertTrue(triggered)
        T.AssertEq(reason, "weapon-unequipped")
        T.AssertFalse(state.StepInFlight)
        T.AssertNil(state.ModCastInFlightSpellObj)
        T.AssertNil(state.ActiveMacro)
        T.AssertEq(fx.getCancelCalls(), 1)
        T.AssertEq(#fx.getRemovedTags(), 1)
        T.AssertEq(fx.getRemovedTags()[1], "State.Casting")
        T.AssertTrue(#logs >= 1)
        T.AssertContains(logs[1], "weapon-unequipped")
    end)

    T.Test("EnforceCastingLockoutGuard detects unequip transition even mid-macro", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        local state = MakeFreshState()

        -- Tick 1: weapon is equipped while step is in flight -> should not trigger
        state.HasMagicWeaponEquipped = true
        state._PrevHasMagicWeaponEquipped = true
        state.StepInFlight = true
        state.InFlightStartedTime = 10.0

        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 10.1, nil, nil)
        T.AssertFalse(triggered)
        T.AssertNil(reason)

        -- Tick 2: weapon becomes unequipped -> must immediately clear cast state
        state.HasMagicWeaponEquipped = false
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 10.2, nil, nil)

        T.AssertTrue(triggered)
        T.AssertEq(reason, "weapon-unequipped")
        T.AssertFalse(state.HasMagicWeaponEquipped)
        T.AssertFalse(state.StepInFlight)
        T.AssertEq(fx.getCancelCalls(), 1)
    end)

    T.Test("EnforceCastingLockoutGuard clears stuck CurrentSpellActor after timeout even without mod flags", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        cfg.CastLockoutTimeoutSec = 3.0
        local state = MakeFreshState()
        local logs = {}

        -- First observation at t=10.0: should NOT trigger yet
        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 10.0,
            function(m) logs[#logs + 1] = m end, nil)
        T.AssertFalse(triggered)
        T.AssertNil(reason)
        T.AssertEq(fx.getCancelCalls(), 0)

        -- Still within timeout at t=12.5: should NOT trigger
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 12.5,
            function(m) logs[#logs + 1] = m end, nil)
        T.AssertFalse(triggered)
        T.AssertNil(reason)

        -- Past timeout at t=13.2: MUST trigger and cancel stuck actor + clear CastingTag
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 13.2,
            function(m) logs[#logs + 1] = m end, nil)
        T.AssertTrue(triggered)
        T.AssertEq(reason, "cast-timeout")
        T.AssertEq(fx.getCancelCalls(), 1)
        T.AssertEq(#fx.getRemovedTags(), 1)
        T.AssertTrue(#logs >= 1)
        T.AssertContains(logs[1], "cast-timeout")
    end)

    T.Test("regression: EnforceCastingLockoutGuard does NOT spam-cancel non-magic tool/utility actions (e.g. spade) when CurrentSpellActor is active", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        local state = MakeFreshState()

        -- Simulate holding a spade (non-magic tool) while CurrentSpellActor is non-nil
        local spadeItem = Mock.MakeUObject("ItemData /Game/Items/ITEM_Tool_Spade")
        local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Test.EquipComp", {
            HeldRightItemData = spadeItem
        })
        fx.pawn.GetPlayerEquipmentComponent = function() return equipComp end

        state.HasMagicWeaponEquipped = false
        state._PrevHasMagicWeaponEquipped = false

        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 20.0, nil, nil)
        T.AssertFalse(triggered, "must not cancel non-magic tool actions on weapon-unequipped")
        T.AssertNil(reason)
        T.AssertEq(fx.getCancelCalls(), 0)
    end)

    T.Test("regression: ReleaseModifierAndRevert (RMB release) does NOT cancel spade/seeds/non-magic tool actions when no combo is active", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        local state = MakeFreshState()

        -- Simulate holding a spade or seeds (no active combo, no mod cast) while CurrentSpellActor is active
        local spadeItem = Mock.MakeUObject("ItemData /Game/Items/ITEM_Tool_Spade")
        local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Test.EquipComp", {
            HeldRightItemData = spadeItem
        })
        fx.pawn.GetPlayerEquipmentComponent = function() return equipComp end
        state.HasMagicWeaponEquipped = false
        state.ActiveMacro = nil
        state.PendingAnchorReturn = false
        state.StepInFlight = false
        state.ModCastInFlightSpellObj = nil

        CombatEngine.ReleaseModifierAndRevert(cfg, state, fx.pawn, fx.combatMagic, function() end, function() end)

        T.AssertEq(fx.getCancelCalls(), 0)
        T.AssertEq(#fx.getRemovedTags(), 0)
    end)

    T.Test("regression: switching Wand -> Staff clears cast state and CastingTag, and post-unequip sweep clears late CastingTag without cancelling shovel", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local cfg = ConfigManager.CreateDefaultConfig()
        local state = MakeFreshState()

        -- 1. Equip Wand first
        state.HasMagicWeaponEquipped = true
        state._PrevHasMagicWeaponEquipped = true
        state.LastKnownWeaponName = "ITEM_Wand_Air"
        state._PrevWeaponName = "ITEM_Wand_Air"
        state.StepInFlight = true
        state.InFlightStartedTime = 10.0

        -- Swap to Staff -> must trigger weapon-swapped and clear cast state + CastingTag
        state.LastKnownWeaponName = "ITEM_Staff_Air"
        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 10.2, nil, nil)
        T.AssertTrue(triggered)
        T.AssertEq(reason, "weapon-swapped")
        T.AssertFalse(state.StepInFlight)
        T.AssertEq(fx.getCancelCalls(), 1)
        T.AssertEq(#fx.getRemovedTags(), 1)

        -- 2. Swap from Staff -> Shovel (unequip magic weapon)
        fx.combatMagic.CurrentSpellActor = fx.spellActor
        state.HasMagicWeaponEquipped = false
        state.LastKnownWeaponName = "ITEM_Tool_Spade"
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 11.0, nil, nil)
        T.AssertTrue(triggered)
        T.AssertEq(reason, "weapon-unequipped")
        T.AssertEq(fx.getCancelCalls(), 2)
        T.AssertEq(#fx.getRemovedTags(), 2)

        -- 3. At t=11.30 (after 0.25s): post-unequip sweep removes late CastingTag WITHOUT calling Server_CancelSpell
        fx.combatMagic.CurrentSpellActor = fx.spellActor
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard(
            cfg, state, fx.pawn, fx.combatMagic, 11.30, nil, nil)
        T.AssertFalse(triggered)
        T.AssertEq(fx.getCancelCalls(), 2, "post-unequip sweep must NOT call Server_CancelSpell on shovel")
        T.AssertEq(#fx.getRemovedTags(), 3, "post-unequip sweep must remove late-replicated CastingTag")
    end)

    T.Test("IsSpellCastInFlight immediately releases lock when equipped item differs from CastStartedWeaponName", function()
        Mock.Reset()
        local fx = MakeCastFixtures()
        local state = MakeFreshState()

        state.StepInFlight = true
        state.InFlightSpellObj = fx.spellData
        state.InFlightStartedTime = 50.0
        state.ModCastInFlightSpellObj = fx.spellData
        state.ModCastInFlightStartedTime = 50.0
        state.CastStartedWeaponName = "ITEM_Wand_Air"
        state.LastKnownWeaponName = "ITEM_Wand_Air"

        -- Still holding the same Wand -> locked as expected
        local blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 50.2, 4.5)
        T.AssertTrue(blocked)
        T.AssertEq(reason, "step-in-flight")

        -- Switched to Seeds / different item -> must immediately release lock
        state.LastKnownWeaponName = "ITEM_Seeds_Wheat"
        blocked, reason = CombatEngine.IsSpellCastInFlight(state, fx.pawn, fx.combatMagic, 50.3, 4.5)
        T.AssertFalse(blocked)
        T.AssertNil(reason)
        T.AssertFalse(state.StepInFlight)
        T.AssertNil(state.ModCastInFlightSpellObj)
        T.AssertNil(state.CastStartedWeaponName)
    end)
end)
