-- ArcaneWilds - Comprehensive Coverage Tests for:
--   1. spell_scanner.lua
--   2. equipment_runes.lua
--   3. progression_scaling.lua
--   4. combat_engine.lua

local T = require("test_harness")
local Mock = require("ue4ss_mock")

local SpellScanner = require("spell_scanner")
local EquipmentRunes = require("equipment_runes")
local ProgressionScaling = require("progression_scaling")
local CombatEngine = require("combat_engine")
local ConfigManager = require("config_manager")

-- Helper: create a mock UObject that can also masquerade as "userdata" inside WithUserdataMocks
local function MakeUObj(fullName, props)
    local obj = Mock.MakeUObject(fullName, props)
    obj._isMockUObj = true
    return obj
end

-- Helper: wrap a Lua array as a UE4SS TArray-like object with :ForEach(fn(luaIdx, wrapper))
local function MakeTArray(items, isUserdata)
    local arr = {}
    for i, v in ipairs(items) do
        arr[i] = v
    end
    if isUserdata then
        arr._isMockUObj = true
    end
    function arr:ForEach(cb)
        for i, v in ipairs(items) do
            cb(i, { get = function() return v end })
        end
    end
    return arr
end

-- Helper: temporarily make type(obj) == "userdata" for objects marked _isMockUObj = true
-- so IsValidUObj() checks in equipment_runes.lua and progression_scaling.lua can be exercised offline.
local realType = _G.type
local function WithUserdataMocks(fn)
    _G.type = function(v)
        if realType(v) == "table" and v._isMockUObj then
            return "userdata"
        end
        return realType(v)
    end
    local ok, err = pcall(fn)
    _G.type = realType
    if not ok then
        error(err, 0)
    end
end

-- Helper: create a minimal valid state table for combat/equipment tests
local function MakeState()
    return {
        Enabled = true,
        SpellChains = {},
        SpellRegistry = {},
        DiscoveredLookup = {},
        ParsedMacros = {},
        RuneItemDataCache = {},
        ActiveTimelines = {},
        ActiveMacro = nil,
        StageIndex = 1,
        StepInStage = 1,
        PendingAnchorReturn = false,
        StepInFlight = false,
        InFlightSpellObj = nil,
        ModCastInFlightSpellObj = nil,
        ActiveStageTargetSpeed = 1.0,
        ActiveStageIsAirSmash = false,
        ModifierHeld = false,
        PrimaryAttackHeld = false,
        HasMagicWeaponEquipped = false,
        LastKnownWeaponName = nil,
        LastKnownWeaponSuffix = "",
        LastKnownEquippedElement = nil,
        AnchorElement = nil,
        LastKnownRuneName = nil,
        LastObservedChainedSpell = nil,
        LastCastSpellData = nil,
    }
end

-- ============================================================================
-- SUITE 1: spell_scanner.lua
-- ============================================================================
T.Suite("spell_scanner coverage", function()
    T.Test("SafeGetName handles nil, invalid, GetFullName, and GetFName fallback", function()
        Mock.Reset()
        T.AssertEq(SpellScanner.SafeGetName(nil), "")
        local invalid = Mock.MakeUObject("Invalid", { _valid = false })
        T.AssertEq(SpellScanner.SafeGetName(invalid), "")

        local withFull = Mock.MakeUObject("DominionSpellData /Game/Spells/Combat/Fire/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
        T.AssertContains(SpellScanner.SafeGetName(withFull), "DA_Spell_Primary_Fire_01")

        local fnameOnly = Mock.MakeUObject("", {
            GetFName = function()
                return { ToString = function() return "FallbackFName" end }
            end
        })
        T.AssertEq(SpellScanner.SafeGetName(fnameOnly), "FallbackFName")

        local noNames = Mock.MakeUObject("")
        T.AssertEq(SpellScanner.SafeGetName(noNames), "")
    end)

    T.Test("ExtractShortObjectName and ClassifySpellAsset cover all categories and exclusions", function()
        T.AssertEq(SpellScanner.ExtractShortObjectName(nil), "")
        T.AssertEq(SpellScanner.ExtractShortObjectName(""), "")
        T.AssertEq(SpellScanner.ExtractShortObjectName("Class /Game/Path/Asset.Sub:Leaf"), "Leaf")

        -- Excluded non-combat paths
        local c1 = SpellScanner.ClassifySpellAsset("/Game/Spells/Fishing/DA_Fish_01.DA_Fish_01", "DA_Fish_01")
        T.AssertNil(c1)
        T.AssertNil(SpellScanner.ClassifySpellAsset("/Game/Spells/Farming/DA_Farm_01.DA_Farm_01", "DA_Farm_01"))
        T.AssertNil(SpellScanner.ClassifySpellAsset("", ""))
        T.AssertNil(SpellScanner.ClassifySpellAsset("/Game/Random/OtherAsset", "OtherAsset"))

        -- Weapon and weapon-special paths are now classified instead of excluded
        local wCat, wIdx, wMod = SpellScanner.ClassifySpellAsset("/Game/Spells/Weapons/DA_Wep_01.DA_Wep_01", "DA_Wep_01")
        T.AssertEq(wCat, "Weapon_Wep")
        T.AssertEq(wIdx, 0)
        T.AssertFalse(wMod)

        local wsCat, wsIdx, wsMod = SpellScanner.ClassifySpellAsset("/Game/Spells/Weapons/DA_Bow_Special.DA_Bow_Special", "DA_Bow_Special")
        T.AssertEq(wsCat, "Special_Bow")
        T.AssertEq(wsIdx, 0)
        T.AssertTrue(wsMod)

        -- Base elements, Hold, Wand
        local cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Spells/Combat/Fire/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02", "DA_Spell_Primary_Fire_02")
        T.AssertEq(cat, "Fire")
        T.AssertEq(idx, 1)
        T.AssertFalse(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Spells/Combat/Water/DA_Spell_Secondary_Water_Hold.DA_Spell_Secondary_Water_Hold", "DA_Spell_Secondary_Water_Hold")
        T.AssertEq(cat, "Water_Hold")
        T.AssertEq(idx, 0)
        T.AssertFalse(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Spells/Combat/Earth/DA_Spell_Primary_Earth_Wand_03.DA_Spell_Primary_Earth_Wand_03", "DA_Spell_Primary_Earth_Wand_03")
        T.AssertEq(cat, "Earth_Wand")
        T.AssertEq(idx, 2)
        T.AssertFalse(modded)

        -- Modded Conjurer, HAM_, AncientStaff, Special
        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Mods/Conjurer/DA_ConjurerVoid_02.DA_ConjurerVoid_02", "DA_ConjurerVoid_02")
        T.AssertEq(cat, "ConjurerVoid")
        T.AssertEq(idx, 1)
        T.AssertTrue(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Mods/Ancient/HAM_IceBarrage_01_NEW.HAM_IceBarrage_01_NEW", "HAM_IceBarrage_01_NEW")
        T.AssertEq(cat, "IceBarrage_01")
        T.AssertEq(idx, 0)
        T.AssertTrue(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Mods/Ancient/DA_AncientStaff_Blood_02.DA_AncientStaff_Blood_02", "DA_AncientStaff_Blood_02")
        T.AssertEq(cat, "AncientStaff_Blood")
        T.AssertEq(idx, 1)
        T.AssertTrue(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Mods/Ancient/AncientStaff.AncientStaff", "AncientStaff")
        T.AssertEq(cat, "AncientStaff")
        T.AssertTrue(modded)

        cat, idx, modded = SpellScanner.ClassifySpellAsset("/Game/Spells/Specials/DA_DragonFire_Special.DA_DragonFire_Special", "DA_DragonFire_Special")
        T.AssertEq(cat, "Special_DragonFire")
        T.AssertEq(idx, 0)
        T.AssertTrue(modded)

        -- Modded path that doesn't match any pattern returns nil
        T.AssertNil(SpellScanner.ClassifySpellAsset("/Game/Mods/Misc/DA_Unrelated.DA_Unrelated", "DA_Unrelated"))
    end)

    T.Test("ClassifyEquippedName covers all element and modded tags", function()
        T.AssertNil(SpellScanner.ClassifyEquippedName(nil))
        T.AssertNil(SpellScanner.ClassifyEquippedName(""))
        T.AssertEq(SpellScanner.ClassifyEquippedName("ConjurerStormRune"), "ConjurerStormRune")
        T.AssertEq(SpellScanner.ClassifyEquippedName("HAM_BloodBarrage_01"), "BloodBarrage")
        T.AssertEq(SpellScanner.ClassifyEquippedName("AncientStaff_Tier4"), "AncientStaff")
        T.AssertEq(SpellScanner.ClassifyEquippedName("ITEM_Flame_Rune"), "Fire")
        T.AssertEq(SpellScanner.ClassifyEquippedName("ITEM_Ice_Rune"), "Water")
        T.AssertEq(SpellScanner.ClassifyEquippedName("ITEM_Wind_Rune"), "Air")
        T.AssertEq(SpellScanner.ClassifyEquippedName("ITEM_Earth_Rune"), "Earth")
        T.AssertNil(SpellScanner.ClassifyEquippedName("ITEM_Iron_Sword"))
    end)

    T.Test("ScanAndPatchSpells marks Secondary HOLD and CostSpecialCharge spells as isSpecialSpell", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()

        local function makeForEachArray(items)
            return {
                ForEach = function(_, cb)
                    for i, v in ipairs(items) do
                        cb(i, { get = function() return v end })
                    end
                end
            }
        end

        local specialCostMod = Mock.MakeUObject("SpellModule_CostSpecialCharge /Game/Spells/Combat/Fire/DA_Spell_Secondary_Fire_HOLD.DA_Spell_Secondary_Fire_HOLD:SpellModule_CostSpecialCharge_0", {})
        local chargeUpMod = Mock.MakeUObject("SpellModule_ChargeUpTracker /Game/Spells/Combat/Fire/DA_Spell_Secondary_Fire_HOLD.DA_Spell_Secondary_Fire_HOLD:SpellModule_ChargeUpTracker_0", {
            MaxChargeUpTime = 2.0
        })
        local fireHold = Mock.MakeUObject("DominionSpellData /Game/Gameplay/Character/Player/Spells/Combat/Fire/DA_Spell_Secondary_Fire_HOLD.DA_Spell_Secondary_Fire_HOLD", {
            Modules = { Modules = makeForEachArray({ { Module = specialCostMod }, { Module = chargeUpMod } }) }
        })
        local genericSpecialCost = Mock.MakeUObject("SpellModule_CostSpecialCharge /Game/Spells/AI/DA_AI_BossSpecial.DA_AI_BossSpecial:SpellModule_CostSpecialCharge_0", {})
        local aiSpecial = Mock.MakeUObject("DominionSpellData /Game/Spells/AI/DA_AI_BossSpecial.DA_AI_BossSpecial", {
            Modules = { Modules = makeForEachArray({ { Module = genericSpecialCost } }) }
        })
        local firePrimary = Mock.MakeUObject("DominionSpellData /Game/Gameplay/Character/Player/Spells/Combat/Fire/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {
            Modules = { Modules = makeForEachArray({}) }
        })

        Mock.RegisterClassInstance("DominionSpellData", fireHold)
        Mock.RegisterClassInstance("DominionSpellData", aiSpecial)
        Mock.RegisterClassInstance("DominionSpellData", firePrimary)

        local cfg = { Enabled = true, UnlockFire = true, UnlockModdedCombat = true, MaxMoveSpeed = 600.0 }
        local _, _, registry = SpellScanner.ScanAndPatchSpells(cfg, "1.2.0", nil, {}, {}, function() end)

        local holdEntry = registry["da_spell_secondary_fire_hold"]
        T.AssertNotNil(holdEntry)
        T.AssertEq(holdEntry.categoryTag, "Fire_Hold")
        T.AssertTrue(holdEntry.isSpecialSpell)
        T.AssertNear(chargeUpMod.MaxChargeUpTime, 0.01)

        -- Toggle off InstantSecondarySpecials -> restores original MaxChargeUpTime snapshot
        cfg.InstantSecondarySpecials = false
        SpellScanner.ScanAndPatchSpells(cfg, "1.2.0", nil, {}, {}, function() end)
        T.AssertNear(chargeUpMod.MaxChargeUpTime, 2.0)

        local aiEntry = registry["da_ai_bossspecial"]
        T.AssertNotNil(aiEntry)
        T.AssertTrue(aiEntry.isSpecialSpell)

        local primaryEntry = registry["da_spell_primary_fire_01"]
        T.AssertNotNil(primaryEntry)
        T.AssertFalse(primaryEntry.isSpecialSpell)
    end)

    T.Test("DumpSpellModules logs nil, invalid, empty, and full module details", function()
        Mock.Reset()
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end

        SpellScanner.DumpSpellModules(nil, "NilSpell", logFn)
        T.AssertContains(logs[#logs], "<nil>")

        local inv = Mock.MakeUObject("Inv", { _valid = false })
        SpellScanner.DumpSpellModules(inv, "InvSpell", logFn)
        T.AssertContains(logs[#logs], "<invalid>")

        local noMods = Mock.MakeUObject("DominionSpellData /Game/DA_NoMods.DA_NoMods", {})
        SpellScanner.DumpSpellModules(noMods, "NoMods", logFn)
        T.AssertContains(logs[#logs], "no Modules array")

        local pmMod = Mock.MakeUObject("SpellModule_PlayMontage /Game/PM.PM", {
            ModuleName = FName("PlayAnim"),
            Triggers = { bHasStateTrigger = true, StateTrigger = 0 },
            bShouldBlockMovement = true,
            MaxMovementSpeedDuringMontage = 300,
            bShouldRotateToCameraForward = true,
            bShouldEnableStrafing = true,
        })
        local tfMod = Mock.MakeUObject("SpellModule_Transform /Game/TF.TF", {
            ModuleName = "TransformMod",
            PositionOffset = { X = 10, Y = 20, Z = 30 },
            PositionRelativeSpace = 0,
            RotationRelativeSpace = 2,
            CameraTraceDistance = 5000,
        })
        local mvMod = Mock.MakeUObject("SpellModule_Movement /Game/MV.MV", {
            ModuleName = 123,
            Speed = 1200,
            PitchRelativeSpace = 2,
            YawRelativeSpace = 2,
            CameraTraceDistance = 5000,
            bShouldUseSpellTargetDirection = true,
        })
        local fullSpell = Mock.MakeUObject("DominionSpellData /Game/DA_Full.DA_Full", {
            Modules = { Modules = MakeTArray({ { Module = pmMod }, { Module = tfMod }, { Module = mvMod } }) }
        })
        SpellScanner.DumpSpellModules(fullSpell, "Full", logFn)
        local joined = table.concat(logs, "\n")
        T.AssertContains(joined, "blockMove=true")
        T.AssertContains(joined, "pos=(10,20,30)")
        T.AssertContains(joined, "spd=1200")
    end)

    T.Test("ScanAndPatchSpells discovers vanilla, modded, special, unclassified, utility, cost items, and writes detected file", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()

        -- Disabled config returns early
        local c0, o0, r0, d0, s0 = SpellScanner.ScanAndPatchSpells({ Enabled = false }, "1.0", nil, nil, nil, nil)
        T.AssertEq(s0, "Disabled")
        T.AssertEq(#o0, 0)

        -- Build rich spell fixtures
        local fireMontage = Mock.MakeUObject("AnimMontage /Game/AM_Fire_01.AM_Fire_01", {
            bEnableRootMotionTranslation = true,
            bEnableRootMotionRotation = true,
        })
        local altMontage = Mock.MakeUObject("AnimMontage /Game/AM_Fire_Alt.AM_Fire_Alt", {
            bEnableRootMotionTranslation = true,
            bEnableRootMotionRotation = true,
        })
        local heldMontage = Mock.MakeUObject("AnimMontage /Game/AM_Fire_Held.AM_Fire_Held", {
            bEnableRootMotionTranslation = true,
            bEnableRootMotionRotation = true,
        })
        local fireRuneItem = Mock.MakeUObject("MagicAmmoData /Game/Items/ITEM_Rune_Fire.ITEM_Rune_Fire")
        local singleRuneItem = Mock.MakeUObject("MagicAmmoData /Game/Items/ITEM_Rune_Chaos.ITEM_Rune_Chaos")

        local pmFire = Mock.MakeUObject("SpellModule_PlayMontage /Game/PM_Fire1.PM_Fire1", {
            bShouldBlockMovement = true,
            bBlockMovement = true,
            MaxMovementSpeedDuringMontage = 200,
            MaxMovementSpeed = 200,
            Montage = fireMontage,
            AlternativeMontage = altMontage,
            HeldEquipmentCategoryToMontage = MakeTArray({ heldMontage }),
        })
        local costMod = Mock.MakeUObject("SpellModule_CostItems /Game/Cost_Fire1.Cost_Fire1", {
            Items = MakeTArray({ { ItemData = fireRuneItem, Quantity = 2 } }, true),
            ItemData = singleRuneItem,
            Count = 3,
        })
        local staminaMod = Mock.MakeUObject("SpellModule_CostStamina /Game/Stam_Fire1.Stam_Fire1", {})
        local fire1 = Mock.MakeUObject("DominionSpellData /Game/Spells/Combat/Fire/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {
            Modules = { Modules = MakeTArray({ { Module = pmFire }, { Module = costMod }, { Module = staminaMod } }) }
        })
        local fire1New = Mock.MakeUObject("DominionSpellData /Game/Spells/Combat/Fire/DA_Spell_Primary_Fire_01_NEW.DA_Spell_Primary_Fire_01_NEW", {
            Modules = { Modules = MakeTArray({}) }
        })
        local fire2 = Mock.MakeUObject("DominionSpellData /Game/Spells/Combat/Fire/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02", {
            Modules = { Modules = MakeTArray({}) }
        })
        local hamSpell = Mock.MakeUObject("DominionSpellData /Game/Mods/Ancient/HAM_BloodBarrage_01.HAM_BloodBarrage_01", {
            Modules = { Modules = MakeTArray({}) }
        })
        local specialSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/Specials/DA_Meteor_Special.DA_Meteor_Special", {
            Modules = { Modules = MakeTArray({}) }
        })
        local unclassSpell = Mock.MakeUObject("DominionSpellData /Game/Abilities/DA_Teleport_Home.DA_Teleport_Home", {
            Modules = { Modules = MakeTArray({ { Module = pmFire } }) }
        })
        local utilSpell = Mock.MakeUObject("UtilitySpellData /Game/Utility/DA_Util_Heal.DA_Util_Heal", {
            Modules = { Modules = MakeTArray({ { Module = pmFire } }) }
        })

        Mock.RegisterClassInstance("DominionSpellData", fire1)
        Mock.RegisterClassInstance("DominionSpellData", fire1New)
        Mock.RegisterClassInstance("DominionSpellData", fire2)
        Mock.RegisterClassInstance("DominionSpellData", hamSpell)
        Mock.RegisterClassInstance("DominionSpellData", specialSpell)
        Mock.RegisterClassInstance("DominionSpellData", unclassSpell)
        Mock.RegisterClassInstance("UtilitySpellData", utilSpell)

        local tmpDir = os.getenv("TEMP") or os.getenv("TMP") or "."
        local tmpFile = tmpDir .. "/arcane_wilds_test_detected_" .. tostring(math.random(100000, 999999)) .. ".txt"

        local okRun, errRun = pcall(function()
            WithUserdataMocks(function()
                local cfg = {
                    Enabled = true,
                    UnlockFire = true,
                    UnlockWater = true,
                    UnlockAir = true,
                    UnlockEarth = true,
                    UnlockModdedCombat = true,
                    UnlockUtilitySpells = true,
                    MaxMoveSpeed = 650,
                }
                local nameMapByCat = { fire = { bolt_1 = "DA_Spell_Primary_Fire_01" } }
                local globalNameMap = { firebolt = "DA_Spell_Primary_Fire_01" }

                local chains, ordered, reg, lookup, summary = SpellScanner.ScanAndPatchSpells(
                    cfg, "2.0", tmpFile, nameMapByCat, globalNameMap, function() end)

                T.AssertNotNil(chains["fire"])
                T.AssertEq(chains["fire"].stepNames[0], "DA_Spell_Primary_Fire_01")
                T.AssertEq(reg["da_spell_primary_fire_02"].prevSpellObj, fire1)
                T.AssertEq(#reg["da_spell_primary_fire_01"].costItems, 2)
                T.AssertEq(reg["da_spell_primary_fire_01"].costItems[1].count, 2)
                T.AssertEq(reg["da_spell_primary_fire_01"].costItems[2].count, 3)
                T.AssertEq(lookup["bloodbarrage_01"], "HAM_BloodBarrage_01")
                T.AssertNotNil(reg["da_teleport_home"])
                T.AssertTrue(reg["da_util_heal"].isUtilitySpell)
                T.AssertContains(summary, "Fire")
                T.AssertContains(summary, "+Wands/Hold")
                T.AssertContains(summary, "mods(")

                -- Verify detected file was written
                local f = io.open(tmpFile, "r")
                T.AssertNotNil(f)
                local content = f:read("*a")
                f:close()
                T.AssertContains(content, "DA_Spell_Primary_Fire_01")
                T.AssertContains(content, "fire.bolt_1")
            end)
        end)
        pcall(os.remove, tmpFile)
        if not okRun then error(errRun, 0) end
    end)

    T.Test("PatchAir4thVerticalAim covers WriteVec3 nil-prop fallback and ignore/aimStraight distances", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()

        local refMv = Mock.MakeUObject("SpellModule_Movement /Game/RefMv.RefMv", {
            PitchRelativeSpace = 2,
            YawRelativeSpace = 2,
            CameraTraceDistance = 6000,
            CameraTraceIgnoreDistance = 120,
            DistanceToAimStraightForTarget = 250,
        })
        local refSpell = Mock.MakeUObject("DominionSpellData /Game/Air1.Air1", {
            Modules = { Modules = MakeTArray({ { Module = refMv } }) }
        })
        local refChain = { steps = { [0] = refSpell } }

        local tf4 = Mock.MakeUObject("SpellModule_Transform /Game/Tf4.Tf4", {
            PositionOffset = { X = 0, Y = 0, Z = 10 },
            PositionRelativeSpace = 0,
            RotationRelativeSpace = 0,
            CameraTraceDistance = 0,
        })
        local mv4 = Mock.MakeUObject("SpellModule_Movement /Game/Mv4.Mv4", {
            PitchRelativeSpace = 0,
            YawRelativeSpace = 0,
            CameraTraceDistance = 0,
            CameraTraceIgnoreDistance = 0,
            DistanceToAimStraightForTarget = 0,
        })
        local air4 = Mock.MakeUObject("DominionSpellData /Game/Air4.Air4", {
            Modules = { Modules = MakeTArray({ { Module = tf4 }, { Module = mv4 } }) }
        })

        local patched = SpellScanner.PatchAir4thVerticalAim(air4, refChain, true, function() end)
        T.AssertTrue(patched)
        T.AssertEq(mv4.CameraTraceIgnoreDistance, 120)
        T.AssertEq(mv4.DistanceToAimStraightForTarget, 250)
        T.AssertEq(tf4.PositionOffset.Z, 50.0)

        -- Restore
        SpellScanner.PatchAir4thVerticalAim(air4, refChain, false, function() end)
        T.AssertEq(mv4.CameraTraceIgnoreDistance, 0)
        T.AssertEq(tf4.PositionOffset.Z, 10)

        -- Invalid/nil spell returns false
        T.AssertFalse(SpellScanner.PatchAir4thVerticalAim(nil, refChain, true))
    end)
end)

-- ============================================================================
-- SUITE 2: equipment_runes.lua
-- ============================================================================
T.Suite("equipment_runes coverage", function()
    T.Test("DiscoverRuneItemAssets caches all 12 rune types from MagicAmmoData and ItemData", function()
        Mock.Reset()
        local state = MakeState()
        local ammoNames = { "Fire", "Water", "Air", "Earth", "Blood", "Ice" }
        for _, n in ipairs(ammoNames) do
            Mock.RegisterClassInstance("MagicAmmoData", Mock.MakeUObject("MagicAmmoData /Game/ITEM_Rune_" .. n .. ".ITEM_Rune_" .. n))
        end
        local itemNames = { "Smoke", "Shadow", "Death", "Chaos", "Nature", "Law" }
        for _, n in ipairs(itemNames) do
            Mock.RegisterClassInstance("ItemData", Mock.MakeUObject("ItemData /Game/ITEM_Rune_" .. n .. ".ITEM_Rune_" .. n))
        end

        EquipmentRunes.DiscoverRuneItemAssets(state)
        for _, k in ipairs({ "fire", "water", "air", "earth", "blood", "ice", "smoke", "shadow", "death", "chaos", "nature", "law" }) do
            T.AssertNotNil(state.RuneItemDataCache[k], "expected cached rune for " .. k)
        end
    end)

    T.Test("GetActiveAncientMagicksToggle checks subsystem and combatMagic fallback", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local hamSpell = MakeUObj("DominionSpellData /Game/HAM_IceBarrage_01.HAM_IceBarrage_01")
            local subsys = MakeUObj("CombatSpellDataSubsystem /Game/Sub.Sub", {
                ActiveBarrageSpell = hamSpell
            })
            Mock.RegisterClassInstance("CombatSpellDataSubsystem", subsys)
            T.AssertEq(EquipmentRunes.GetActiveAncientMagicksToggle(nil, nil), "HAM_IceBarrage_01")

            -- Fallback to pawn.AbilitySystemComponent + combatMagic.CurrentSpellActor.Data
            Mock.Reset()
            local asc = MakeUObj("AbilitySystemComponent /Game/ASC.ASC")
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", { AbilitySystemComponent = asc })
            local curActor = MakeUObj("SpellActor /Game/SA.SA", { Data = hamSpell })
            local cm = MakeUObj("CombatMagic /Game/CM.CM", { CurrentSpellActor = curActor })
            T.AssertEq(EquipmentRunes.GetActiveAncientMagicksToggle(pawn, cm), "HAM_IceBarrage_01")
        end)
    end)

    T.Test("GetEquippedMagicWeaponInfo inspects right/left hands, actors, categories, and loadout fallback", function()
        Mock.Reset()
        WithUserdataMocks(function()
            -- Invalid pawn
            local infoNil = EquipmentRunes.GetEquippedMagicWeaponInfo(nil, nil)
            T.AssertFalse(infoNil.hasMagicWeapon)
            T.AssertFalse(infoNil.checked)

            -- Right hand staff via GetHeldEquipmentDataRight (AmmoType = 5)
            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff_Oak.ITEM_Staff_Oak", {
                AmmoType = 5,
                Category = { TagName = FName("Item.Weapon.Staff") }
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end,
                GetRightHandEquipmentCategory = function() return { TagName = "Weapon.Staff" } end,
            })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", {
                GetPlayerEquipmentComponent = function() return eqComp end
            })
            local info = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn, nil)
            T.AssertTrue(info.hasMagicWeapon)
            T.AssertEq(info.hand, "Right")
            T.AssertEq(info.weaponSuffix, "")

            -- Left hand wand via HeldEquipmentActorLeft fallback, plus right-hand HeldEquipmentActorRight
            local wandData = MakeUObj("HeldEquipmentData /Game/ITEM_Wand_Mystic.ITEM_Wand_Mystic", {
                MagicAttackCollection = MakeUObj("MagicAttackCollection /Game/MAC.MAC")
            })
            local leftActor = MakeUObj("HeldActor /Game/LeftActor.LeftActor", {
                HeldEquipmentData = wandData
            })
            local rightActor = MakeUObj("HeldActor /Game/RightActor.RightActor", {
                GetHeldEquipmentData = function() return MakeUObj("HeldEquipmentData /Game/ITEM_Club.ITEM_Club", { AmmoType = 2 }) end
            })
            local eqComp2 = MakeUObj("PlayerEquipmentComponent /Game/Eq2.Eq2", {
                HeldEquipmentActorRight = rightActor,
                HeldEquipmentActorLeft = leftActor,
                GetLeftHandEquipmentCategory = function() return { TagName = "None" } end,
            })
            local pawn2 = MakeUObj("Pawn /Game/Pawn2.Pawn2", { PlayerEquipmentComponent = eqComp2 })
            local info2 = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn2, nil)
            T.AssertTrue(info2.hasMagicWeapon)
            T.AssertEq(info2.hand, "Left")
            T.AssertEq(info2.weaponSuffix, "_Wand")

            -- Left hand via GetHeldEquipmentDataLeft directly
            local eqCompLeft = MakeUObj("PlayerEquipmentComponent /Game/EqL.EqL", {
                GetHeldEquipmentDataLeft = function() return wandData end
            })
            local pawnLeft = MakeUObj("Pawn /Game/PawnL.PawnL", { PlayerEquipmentComponent = eqCompLeft })
            local infoLeft = EquipmentRunes.GetEquippedMagicWeaponInfo(pawnLeft, nil)
            T.AssertTrue(infoLeft.hasMagicWeapon)
            T.AssertEq(infoLeft.hand, "Left")

            -- Fallback via LoadoutComponent (BP_GetItemData) with modded staff name
            local modStaffData = MakeUObj("ItemData /Game/ITEM_Grimoire_Arcane.ITEM_Grimoire_Arcane", { AmmoType = 0 })
            local heldItem = MakeUObj("Item /Game/HeldItem.HeldItem", {
                BP_GetItemData = function() return modStaffData end
            })
            local loadout = MakeUObj("LoadoutComponent /Game/Loadout.Loadout", {
                GetEquipmentFromSlot = function(_, slot)
                    if slot == 7 then return heldItem end
                    return nil
                end
            })
            local pawn3 = MakeUObj("Pawn /Game/Pawn3.Pawn3", {})
            local info3 = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn3, loadout)
            T.AssertTrue(info3.hasMagicWeapon)
            T.AssertEq(info3.weaponName, "ITEM_Grimoire_Arcane")

            -- Non-magic weapon (sword)
            local swordData = MakeUObj("HeldEquipmentData /Game/ITEM_Iron_Sword.ITEM_Iron_Sword", { AmmoType = 2 })
            local eqSword = MakeUObj("PlayerEquipmentComponent /Game/EqSword.EqSword", {
                GetHeldEquipmentDataRight = function() return swordData end
            })
            local pawn4 = MakeUObj("Pawn /Game/Pawn4.Pawn4", { PlayerEquipmentComponent = eqSword })
            local info4 = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn4, nil)
            T.AssertFalse(info4.hasMagicWeapon)
            T.AssertTrue(info4.checked)
            T.AssertEq(info4.weaponName, "ITEM_Iron_Sword")
        end)
    end)

    T.Test("GetEquippedMagicRuneInfo resolves via slot, index, ItemSlots:ForEach, VFX enum, and modded names", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local state = MakeState()
            -- Invalid loadout
            local e0 = EquipmentRunes.GetEquippedMagicRuneInfo(nil, nil, state)
            T.AssertNil(e0)

            -- Direct GetEquipmentFromSlot(6) with GetAmmoFVXElementValue() = 2 (Fire)
            local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", {
                GetAmmoFVXElementValue = function() return 2 end
            })
            local fireItem = MakeUObj("Item /Game/AmmoItem.AmmoItem", {
                GetStackSize = function() return 50 end,
                BP_GetMagicAmmoData = function() return fireData end
            })
            local loadout1 = MakeUObj("LoadoutComponent /Game/L1.L1", {
                GetEquipmentFromSlot = function(_, slot) return slot == 6 and fireItem or nil end
            })
            local elem, data, count, shortName = EquipmentRunes.GetEquippedMagicRuneInfo(nil, loadout1, state)
            T.AssertEq(elem, "Fire")
            T.AssertEq(data, fireData)
            T.AssertEq(count, 50)
            T.AssertEq(shortName, "ITEM_Rune_Fire")
            T.AssertEq(state.RuneItemDataCache["fire"], fireData)

            -- Fallback: GetSlotIndexForSlot + GetItemFromSlot with stackCount <= 0
            local emptyItem = MakeUObj("Item /Game/Empty.Empty", { Count = 0 })
            local loadout2 = MakeUObj("LoadoutComponent /Game/L2.L2", {
                GetSlotIndexForSlot = function() return 3 end,
                GetItemFromSlot = function(_, idx) return idx == 3 and emptyItem or nil end
            })
            T.AssertNil(EquipmentRunes.GetEquippedMagicRuneInfo(nil, loadout2, state))

            -- Fallback: ItemSlots:ForEach with Conjurer modded rune
            local conjData = MakeUObj("ItemData /Game/ITEM_ConjurerStorm_Rune.ITEM_ConjurerStorm_Rune", {})
            local conjItem = MakeUObj("Item /Game/ConjItem.ConjItem", {
                Count = 10,
                ItemData = conjData
            })
            local loadout3 = MakeUObj("LoadoutComponent /Game/L3.L3", {
                GetSlotIndexForSlot = function() return 1 end,
                ItemSlots = MakeTArray({ MakeUObj("Other /Game/O.O"), conjItem })
            })
            local e3, _, c3 = EquipmentRunes.GetEquippedMagicRuneInfo(nil, loadout3, state)
            T.AssertEq(e3, "ConjurerStorm")
            T.AssertEq(c3, 10)

            -- Fallback: ClassifyEquippedName by asset name when no VFX enum and no item data
            local plainItem = MakeUObj("Item /Game/ITEM_Rune_Earth.ITEM_Rune_Earth", { Count = 5 })
            local loadout4 = MakeUObj("LoadoutComponent /Game/L4.L4", {
                GetEquipmentFromSlot = function(_, s) return s == 6 and plainItem or nil end
            })
            local e4 = EquipmentRunes.GetEquippedMagicRuneInfo(nil, loadout4, state)
            T.AssertEq(e4, "Earth")
        end)
    end)

    T.Test("DetectEquippedCategory handles staff+rune, wand suffix, non-magic clear, mid-macro swap, and empty ammo clear", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local state = MakeState()
            local logs = {}
            local logFn = function(m) table.insert(logs, m) end

            T.AssertNil(EquipmentRunes.DetectEquippedCategory(nil, nil, state, logFn))

            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff.ITEM_Staff", { AmmoType = 5 })
            local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", { AmmoVfxElementValue = 2 })
            local waterData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Water.ITEM_Rune_Water", { AmmoVfxElementValue = 3 })
            local curAmmo = MakeUObj("Item /Game/FireAmmo.FireAmmo", { Count = 20, BP_GetMagicAmmoData = function() return fireData end })

            local loadout = MakeUObj("LoadoutComponent /Game/Loadout.Loadout", {
                GetEquipmentFromSlot = function(_, slot) return slot == 6 and curAmmo or nil end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                GetLoadout = function() return loadout end
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", {
                Controller = pc,
                PlayerEquipmentComponent = eqComp
            })
            local cm = MakeUObj("CombatMagic /Game/CM.CM", {
                LastChainedSpell = MakeUObj("Spell /Game/HAM_Old.HAM_Old")
            })

            -- Syncs Fire
            local cat = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertEq(cat, "Fire")
            T.AssertEq(state.AnchorElement, "Fire")
            T.AssertNil(cm.LastChainedSpell)

            -- Mid-macro rune swap clears ActiveMacro
            state.ActiveMacro = { raw = "Fire@1" }
            curAmmo = MakeUObj("Item /Game/WaterAmmo.WaterAmmo", { Count = 15, BP_GetMagicAmmoData = function() return waterData end })
            local cat2 = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertEq(cat2, "Water")
            T.AssertNil(state.ActiveMacro)

            -- Empty ammo slot clears stale element
            curAmmo = nil
            local cat3 = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertNil(cat3)
            T.AssertNil(state.LastKnownEquippedElement)

            -- Non-magic weapon clears stale element
            state.LastKnownEquippedElement = "Water"
            local swordData = MakeUObj("HeldEquipmentData /Game/ITEM_Sword.ITEM_Sword", { AmmoType = 2 })
            eqComp.GetHeldEquipmentDataRight = function() return swordData end
            local cat4 = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertNil(cat4)
            T.AssertNil(state.LastKnownEquippedElement)

            -- Active Ancient Magicks toggle without explicit rune, and with explicit rune clearing stale LastChainedSpell
            eqComp.GetHeldEquipmentDataRight = function() return staffData end
            local hamSpell = MakeUObj("DominionSpellData /Game/HAM_IceBarrage_01.HAM_IceBarrage_01")
            Mock.RegisterClassInstance("CombatSpellDataSubsystem", MakeUObj("Sub", { ActiveBarrageSpell = hamSpell }))
            curAmmo = nil
            local catHam = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertEq(catHam, "HAM_IceBarrage_01")

            curAmmo = MakeUObj("Item /Game/FireAmmo.FireAmmo", { Count = 20, BP_GetMagicAmmoData = function() return fireData end })
            cm.LastChainedSpell = hamSpell
            local catSwap = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, logFn)
            T.AssertEq(catSwap, "Fire")
            T.AssertNil(cm.LastChainedSpell)

            -- Fallback when no loadout is available returns LastKnownEquippedElement
            Mock.Reset()
            local pawnNoLoadout = MakeUObj("Pawn /Game/PNL.PNL", {})
            state.LastKnownEquippedElement = "Earth"
            T.AssertEq(EquipmentRunes.DetectEquippedCategory(pawnNoLoadout, nil, state, logFn), "Earth")

            -- ResolveLoadoutComponent fallback via FindFirstOf("LoadoutComponent")
            pawnNoLoadout.PlayerEquipmentComponent = eqComp
            Mock.RegisterClassInstance("LoadoutComponent", loadout)
            T.AssertEq(EquipmentRunes.DetectEquippedCategory(pawnNoLoadout, nil, state, logFn), "Fire")
        end)
    end)

    T.Test("ConsumeItemsFromInventory and ConsumeRunesForSpellEntry cover inventory, bpLib, costItems, and cache", function()
        Mock.Reset()
        local rune = Mock.MakeUObject("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire")
        T.AssertFalse(EquipmentRunes.ConsumeItemsFromInventory(nil, rune, 1))

        -- Via pawn.InventoryComponent:RemoveItem
        local removedQty = 0
        local inv = Mock.MakeUObject("Inv /Game/Inv.Inv", {
            RemoveItem = function(_, _, q) removedQty = q; return true end
        })
        local pawn = Mock.MakeUObject("Pawn /Game/Pawn.Pawn", { InventoryComponent = inv })
        T.AssertTrue(EquipmentRunes.ConsumeItemsFromInventory(pawn, rune, 3))
        T.AssertEq(removedQty, 3)

        -- Via Default__DominionRuntimeBlueprintLibrary:RemoveItemFromPlayer and ConsumeItemForPlayer
        local bpRemoved = 0
        local bpLib = Mock.MakeUObject("BPLib", {
            RemoveItemFromPlayer = function(_, _, _, q) bpRemoved = q; return true end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)
        local pawnNoInv = Mock.MakeUObject("Pawn /Game/Pawn2.Pawn2", {})
        T.AssertTrue(EquipmentRunes.ConsumeItemsFromInventory(pawnNoInv, rune, 2))
        T.AssertEq(bpRemoved, 2)

        local bpConsumed = 0
        local bpLib2 = Mock.MakeUObject("BPLib2", {
            ConsumeItemForPlayer = function(_, _, _, q) bpConsumed = q; return true end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib2)
        T.AssertTrue(EquipmentRunes.ConsumeItemsFromInventory(pawnNoInv, rune, 4))
        T.AssertEq(bpConsumed, 4)

        -- Via pc.InventoryComponent and pawn.PlayerEquipmentComponent
        local pcInv = Mock.MakeUObject("PCInv", { ConsumeItem = function() return true end })
        local pcWithInv = Mock.MakeUObject("PC", { InventoryComponent = pcInv })
        local pawnPC = Mock.MakeUObject("PawnPC", { Controller = pcWithInv })
        T.AssertTrue(EquipmentRunes.ConsumeItemsFromInventory(pawnPC, rune, 1))

        local eqInv = Mock.MakeUObject("EqInv", { Server_RemoveItem = function() return true end })
        local pawnEq = Mock.MakeUObject("PawnEq", { PlayerEquipmentComponent = eqInv })
        T.AssertTrue(EquipmentRunes.ConsumeItemsFromInventory(pawnEq, rune, 1))

        -- ConsumeRunesForSpellEntry: disabled, costItems, and cache discovery
        local state = MakeState()
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end
        T.AssertTrue(EquipmentRunes.ConsumeRunesForSpellEntry({ ConsumeRunesOnSwappedCasts = false }, state, pawn, { shortName = "S" }, logFn))

        local entryWithCost = {
            shortName = "FireBlast",
            costItems = { { itemData = rune, itemName = "ITEM_Rune_Fire", count = 2 } }
        }
        T.AssertTrue(EquipmentRunes.ConsumeRunesForSpellEntry({ ConsumeRunesOnSwappedCasts = true }, state, pawn, entryWithCost, logFn))
        T.AssertContains(logs[#logs], "ITEM_Rune_Fire x2 -> true")

        Mock.RegisterClassInstance("MagicAmmoData", rune)
        local entryByCat = { shortName = "FireBolt", categoryTag = "Fire_Wand" }
        T.AssertTrue(EquipmentRunes.ConsumeRunesForSpellEntry({ ConsumeRunesOnSwappedCasts = true }, state, pawn, entryByCat, logFn))
        T.AssertContains(logs[#logs], "Rune/Cost consume [FireBolt]: ITEM_Rune_Fire x1 -> true")
    end)

    T.Test("Native RemoveItemByData, GetNumItemsByData, loadout+inventory split, lazy runeCost, and pre-cast guard", function()
        Mock.Reset()
        local fireRune = Mock.MakeUObject("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire")
        Mock.RegisterClassInstance("MagicAmmoData", fireRune)

        -- Player has 1 Fire Rune in Loadout (MagicAmmo1) and 2 in main Inventory
        local loadoutCount = 1
        local invCount = 2
        local loadoutRemoved = 0
        local invRemoved = 0

        local loadout = Mock.MakeUObject("LoadoutComponent /Game/Loadout.Loadout", {
            GetNumItemsByData = function(_, item)
                return (item == fireRune) and loadoutCount or 0
            end,
            RemoveItemByData = function(_, item, qty)
                if item == fireRune and loadoutCount >= qty then
                    loadoutCount = loadoutCount - qty
                    loadoutRemoved = loadoutRemoved + qty
                    return true
                end
                return false
            end
        })
        local mainInv = Mock.MakeUObject("InventoryComponent /Game/Inv.Inv", {
            GetNumItemsByData = function(_, item)
                return (item == fireRune) and invCount or 0
            end,
            RemoveItemByData = function(_, item, qty)
                if item == fireRune and invCount >= qty then
                    invCount = invCount - qty
                    invRemoved = invRemoved + qty
                    return true
                end
                return false
            end
        })
        local pc = Mock.MakeUObject("DominionPlayerController /Game/PC.PC", {
            GetLoadout = function() return loadout end,
            GetInventory = function() return mainInv end
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            Controller = pc
        })

        -- Total count across loadout + inventory = 3
        T.AssertEq(EquipmentRunes.GetItemCountFromInventory(pawn, fireRune), 3)

        -- Custom spell entry with lazy runeCost/runeCount (costItems empty at build time)
        local state = MakeState()
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end
        local cfg = { ConsumeRunesOnSwappedCasts = true }

        local entryNeed4 = { shortName = "BigFire", runeCost = "fire", runeCount = 4 }
        T.AssertFalse(EquipmentRunes.HasSufficientRunesForSpellEntry(cfg, state, pawn, entryNeed4, logFn))
        T.AssertContains(logs[#logs], "Insufficient runes for [BigFire]: need ITEM_Rune_Fire x4, have 3")

        local entryNeed3 = { shortName = "FireTri", runeCost = "fire", runeCount = 3 }
        T.AssertTrue(EquipmentRunes.HasSufficientRunesForSpellEntry(cfg, state, pawn, entryNeed3, logFn))
        T.AssertTrue(EquipmentRunes.ConsumeRunesForSpellEntry(cfg, state, pawn, entryNeed3, logFn))
        T.AssertEq(loadoutRemoved, 1)
        T.AssertEq(invRemoved, 2)
        T.AssertEq(EquipmentRunes.GetItemCountFromInventory(pawn, fireRune), 0)

        -- Now 0 runes remain: TriggerSpellEntry must block the cast before firing
        local fired = false
        local bpLib = Mock.MakeUObject("BPLib", {
            TriggerModularAbilityForPlayer = function() fired = true end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)
        local spellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Fire.DA_Fire")
        local castEntry = {
            shortName = "FireTri",
            spellObj = spellObj,
            runeCost = "fire",
            runeCount = 1
        }
        local okCast = CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, castEntry, logFn, nil)
        T.AssertFalse(okCast)
        T.AssertFalse(fired)
    end)

    T.Test("EnsureEquipmentDelegates and InstallEquipmentSwapHooks register and invoke swap callbacks", function()
        Mock.Reset()
        local state = MakeState()
        EquipmentRunes.EnsureEquipmentDelegates(nil, nil, state, nil)

        local registered = {}
        local origRegisterHook = _G.RegisterHook
        local ok, err = pcall(function()
            _G.RegisterHook = function(path, cb)
                registered[path] = cb
            end
            local logs = {}
            EquipmentRunes.InstallEquipmentSwapHooks(state, nil, function(m) table.insert(logs, m) end, function(m) table.insert(logs, m) end)
            T.AssertTrue(state._InstalledEquipmentHooks)
            T.AssertNotNil(registered["/Script/Dominion.DominionPlayerCharacter:OnMagicAmmoItemChanged"])

            -- Calling again is a no-op
            EquipmentRunes.InstallEquipmentSwapHooks(state, nil, nil, nil)

            WithUserdataMocks(function()
                local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff.ITEM_Staff", { AmmoType = 5 })
                local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", { AmmoVfxElementValue = 2 })
                local fireAmmo = MakeUObj("Item /Game/Ammo.Ammo", { Count = 5, BP_GetMagicAmmoData = function() return fireData end })
                local loadout = MakeUObj("LoadoutComponent /Game/L.L", {
                    GetEquipmentFromSlot = function(_, s) return s == 6 and fireAmmo or nil end
                })
                local pc = MakeUObj("DominionPlayerController /Game/PC.PC", { LoadoutComponent = loadout })
                local cm = MakeUObj("CombatMagic /Game/CM.CM", {})
                local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                    GetHeldEquipmentDataRight = function() return staffData end
                })
                local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", {
                    Controller = pc,
                    PlayerCombatMagicComponent = cm,
                    PlayerEquipmentComponent = eqComp,
                })
                eqComp.GetOwner = function() return pawn end

                -- Fire callback with wrapped pawn
                state.ActiveMacro = { raw = "Old" }
                local wrapper = { _isMockUObj = true, get = function() return pawn end }
                registered["/Script/Dominion.DominionPlayerCharacter:OnMagicAmmoItemChanged"](wrapper)
                T.AssertEq(state.LastKnownEquippedElement, "Fire")
                T.AssertNil(state.ActiveMacro)

                -- Fire callback with component (GetOwner fallback)
                registered["/Script/Dominion.PlayerEquipmentComponent:OnRep_HeldEquipmentActorRight"](eqComp)

                -- Disabled state short-circuits
                state.Enabled = false
                registered["/Script/Dominion.DominionPlayerCharacter:OnHeldRightItemChanged"](pawn)
            end)
        end)
        _G.RegisterHook = origRegisterHook
        if not ok then error(err, 0) end
    end)

    T.Test("Regression: TriggerSpellEntryForPlayer attaches SpellCastingEquipment so weapon/magic/perk scaling applies", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff_Master.ITEM_Staff_Master", { AmmoType = 5 })
            local staffEquip = MakeUObj("Equipment /Game/EQ_Staff_Master.EQ_Staff_Master", { ItemData = staffData })
            local wandData = MakeUObj("HeldEquipmentData /Game/ITEM_Wand_Ancestral.ITEM_Wand_Ancestral", { AmmoType = 5 })
            local wandEquip = MakeUObj("Equipment /Game/EQ_Wand_Ancestral.EQ_Wand_Ancestral", { ItemData = wandData })
            local shieldEquip = MakeUObj("Equipment /Game/EQ_Shield.EQ_Shield", {})

            local rightSlot, leftSlot = staffEquip, nil
            local loadout = MakeUObj("LoadoutComponent /Game/L.L", {
                GetEquipmentFromSlot = function(_, slot)
                    if slot == 7 then return rightSlot end
                    if slot == 8 then return leftSlot end
                    return nil
                end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                GetLoadout = function() return loadout end
            })
            local spellActor = MakeUObj("DominionSpellActor /Game/SpellActor.SpellActor", {
                SpellCastingEquipment = nil
            })
            local combatMagic = MakeUObj("PlayerCombatMagicComponent /Game/CM.CM", {
                CurrentSpellActor = nil
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                Controller = pc,
                PlayerCombatMagicComponent = combatMagic
            })

            -- Prefers right-hand staff
            T.AssertEq(EquipmentRunes.GetEquippedMagicWeaponObject(pawn, loadout), staffEquip)

            -- Prefers left-hand wand when right hand is non-magic
            rightSlot, leftSlot = shieldEquip, wandEquip
            T.AssertEq(EquipmentRunes.GetEquippedMagicWeaponObject(pawn, loadout), wandEquip)

            -- Falls back to right hand if neither matches magic keywords
            rightSlot, leftSlot = shieldEquip, nil
            T.AssertEq(EquipmentRunes.GetEquippedMagicWeaponObject(pawn, loadout), shieldEquip)

            -- Restore right-hand staff and verify TriggerSpellEntryForPlayer attaches SpellCastingEquipment
            rightSlot, leftSlot = staffEquip, nil
            local bpLib = MakeUObj("DominionRuntimeBlueprintLibrary /Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
                TriggerModularAbilityForPlayer = function()
                    combatMagic.CurrentSpellActor = spellActor
                end
            })
            Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

            local spellObj = MakeUObj("DominionSpellData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {})
            local state = MakeState()
            local logs = {}
            local okCast = CombatEngine.TriggerSpellEntryForPlayer(
                { ConsumeRunesOnSwappedCasts = false },
                state,
                pawn,
                { shortName = "DA_Spell_Primary_Fire_01", spellObj = spellObj },
                function(m) table.insert(logs, m) end,
                combatMagic
            )
            T.AssertTrue(okCast)
            -- AttachSpellCastingEquipment attaches staff when called directly, then preserves already-set equipment
            local okAttach = CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic, function(m) table.insert(logs, m) end)
            T.AssertTrue(okAttach)
            T.AssertEq(spellActor.SpellCastingEquipment, staffEquip)

            local okAgain, reason = CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic)
            T.AssertFalse(okAgain)
            T.AssertEq(reason, "already-set")

            -- Edge cases: invalid args / no spell actor
            local okNil, rNil = CombatEngine.AttachSpellCastingEquipment(nil, combatMagic)
            T.AssertFalse(okNil)
            T.AssertEq(rNil, "invalid-args")

            combatMagic.CurrentSpellActor = nil
            local okNoActor, rNoActor = CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic)
            T.AssertFalse(okNoActor)
            T.AssertEq(rNoActor, "no-spell-actor")
        end)
    end)
end)

-- ============================================================================
-- SUITE 3: progression_scaling.lua
-- ============================================================================
T.Suite("progression_scaling coverage", function()
    T.Test("ComputePowerLevelMultiplier and unarmed quick-cast scaling via GetCurrentEquipmentPowerLevel", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        -- Exact Power 1..9 table values + interpolation + extrapolation
        T.AssertNil(ProgressionScaling.ComputePowerLevelMultiplier(0))
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(2), 1.9, 0.001)
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(4), 4.1, 0.001)
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(4.5), 4.75, 0.001)
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(7), 8.3, 0.001)
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(9), 11.3, 0.001)
        T.AssertNear(ProgressionScaling.ComputePowerLevelMultiplier(10), 12.8, 0.001)

        WithUserdataMocks(function()
            local bpLib = MakeUObj("DominionRuntimeBlueprintLibrary /Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
                GetCurrentEquipmentPowerLevel = function() return 6.0 end
            })
            Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {})
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", { Controller = pc })

            T.AssertNear(ProgressionScaling.GetPlayerEquipmentPowerLevel(pc, pawn), 6.0, 0.001)

            -- Unarmed quick-cast with Power 6 gear uses 6.8x instead of 0.50x unarmed fallback
            local mult, brk = ProgressionScaling.ComputeDamageMultiplier({ MaxScaledDamageMultiplier = 15.0 }, pc, pawn, { shortName = "FireBlast" }, nil)
            T.AssertEq(brk.tierSource, "equipmentPowerLevel")
            T.AssertEq(brk.tier, 6)
            T.AssertNear(brk.equipmentPowerLevel, 6.0, 0.001)
            T.AssertNear(brk.tierMult, 6.8, 0.001)
            T.AssertNear(mult, 6.8, 0.001)
        end)
    end)

    T.Test("FormatSpellDisplayName, GetSpellRequirement, CheckSpellUnlocked, and CheckMacroUnlocked", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        T.AssertEq(ProgressionScaling.FormatSpellDisplayName(nil), "Spell")
        T.AssertEq(ProgressionScaling.FormatSpellDisplayName({ customDef = { displayName = "Custom Name" } }), "Custom Name")
        T.AssertEq(ProgressionScaling.FormatSpellDisplayName({ shortName = "StormOfArmadyl" }), "Storm Of Armadyl")

        -- GetSpellRequirement
        local reqLv, reqSk, unl = ProgressionScaling.GetSpellRequirement({}, nil)
        T.AssertEq(reqLv, 0); T.AssertEq(reqSk, "Magic"); T.AssertTrue(unl)

        reqLv, reqSk, unl = ProgressionScaling.GetSpellRequirement(
            { DefaultCustomSpellRequiredMagicLevel = 25 },
            { isCustomSpell = true, shortName = "ArcaneBolt" }
        )
        T.AssertEq(reqLv, 25); T.AssertFalse(unl)

        reqLv, reqSk, unl = ProgressionScaling.GetSpellRequirement({}, { unlockedByDefault = false, shortName = "Secret" })
        T.AssertEq(reqLv, 0); T.AssertFalse(unl)

        -- CheckSpellUnlocked with EnforceSpellLevelRequirements=false
        local okDis = ProgressionScaling.CheckSpellUnlocked({ EnforceSpellLevelRequirements = false }, nil, nil, { requiredMagicLevel = 99 })
        T.AssertTrue(okDis)

        -- Locked with reqLevel=0 and unlockedByDefault=false
        local okSec, infoSec = ProgressionScaling.CheckSpellUnlocked({}, nil, nil, { unlockedByDefault = false, shortName = "SecretSpell" })
        T.AssertFalse(okSec)
        T.AssertContains(infoSec.reason, "currently locked")

        WithUserdataMocks(function()
            local magicData = MakeUObj("SkillData /Game/Skills/DA_Skill_Magic.DA_Skill_Magic", {
                GetSkillType = function() return 8 end
            })
            local skillComp = MakeUObj("SkillComponent /Game/SC.SC", {
                Skills = MakeTArray({ { SkillData = magicData, CurrentXP = 5000 } }),
                GetSkillLevel = function() return 40 end,
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                GetPlayerSkillComponent = function() return skillComp end
            })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", { Controller = pc })

            -- Unlocked (40 >= 30)
            local okU, infoU = ProgressionScaling.CheckSpellUnlocked({}, pc, pawn, { shortName = "FireWave", requiredMagicLevel = 30 })
            T.AssertTrue(okU)
            T.AssertEq(infoU.currentLevel, 40)

            -- Locked (40 < 60)
            local okL, infoL = ProgressionScaling.CheckSpellUnlocked({}, pc, pawn, { shortName = "FireSurge", requiredMagicLevel = 60 })
            T.AssertFalse(okL)
            T.AssertContains(infoL.reason, "requires Magic Level 60 (Current: 40)")

            -- CheckMacroUnlocked
            local macro = { stages = { { steps = { { token = "a" }, { token = "b" } } } } }
            local okM, lockM = ProgressionScaling.CheckMacroUnlocked({}, pc, pawn, {}, macro, function(_, _, d)
                if d.token == "b" then return { shortName = "FireSurge", requiredMagicLevel = 60 } end
                return { shortName = "FireBolt", requiredMagicLevel = 10 }
            end)
            T.AssertFalse(okM)
            T.AssertEq(lockM.requiredLevel, 60)

            local okM2 = ProgressionScaling.CheckMacroUnlocked({ EnforceSpellLevelRequirements = false }, pc, pawn, {}, macro, function() return nil end)
            T.AssertTrue(okM2)
        end)
    end)

    T.Test("GetPlayerSkillLevel resolves SkillData via heldData, FindAllOf, and CurrentXP fallback", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local magicData = MakeUObj("SkillData /Game/DA_Skill_Magic.DA_Skill_Magic", { SkillType = 8 })
            local heldData = MakeUObj("HeldEquipmentData /Game/Staff.Staff", { AssociatedSkill = magicData })
            local skillComp = MakeUObj("SkillComponent /Game/SC.SC", {
                Skills = MakeTArray({ { SkillData = magicData, CurrentXP = 12345 } }),
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", { SkillComponent = skillComp })
            local sub = MakeUObj("SkillSubsystem /Game/Sub.Sub", {
                GetLevelFromXp = function(_, xp) return xp >= 10000 and 55 or 1 end
            })
            Mock.RegisterClassInstance("SkillSubsystem", sub)

            local lv, _, sd, disp = ProgressionScaling.GetPlayerSkillLevel(pc, nil, 8, heldData)
            T.AssertEq(lv, 55)
            T.AssertEq(sd, magicData)
            T.AssertEq(disp, "Magic")

            -- Tier 3: FindAllOf("SkillData") skipping Default__
            ProgressionScaling.ClearCache()
            local cdo = MakeUObj("SkillData /Script/Dominion.Default__SkillData", { SkillType = 11 })
            local rcData = MakeUObj("SkillData /Game/DA_Skill_Runecrafting.DA_Skill_Runecrafting", { SkillType = 11 })
            Mock.RegisterClassInstance("SkillData", cdo)
            Mock.RegisterClassInstance("SkillData", rcData)
            skillComp.GetSkillLevel = function(_, d) return d == rcData and 72 or 1 end
            local lv2, _, sd2, disp2 = ProgressionScaling.GetPlayerSkillLevel(pc, nil, "Runecrafting", nil)
            T.AssertEq(lv2, 72)
            T.AssertEq(sd2, rcData)
            T.AssertEq(disp2, "Runecrafting")
        end)
    end)

    T.Test("NotifySpellLocked covers cooldown throttling, DispatchTextNotification, DispatchBasicTutorialNotification, and Client_DisplayTextNotification", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        T.AssertFalse(ProgressionScaling.NotifySpellLocked({}, nil, nil, nil))
        T.AssertFalse(ProgressionScaling.NotifySpellLocked({ NotifyOnLockedSpellCast = false }, nil, nil, { spellName = "X" }))

        WithUserdataMocks(function()
            local textCalls, tutCalls, clientCalls = 0, 0, 0
            local notifSub = MakeUObj("NotificationsSubsystem /Game/NS.NS", {
                DispatchTextNotification = function() textCalls = textCalls + 1 end,
                DispatchBasicTutorialNotification = function() tutCalls = tutCalls + 1 end,
            })
            Mock.RegisterClassInstance("NotificationsSubsystem", notifSub)
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                SpawnedInASafePlaceNotification = { TagName = FName("UI.Notification.Text") },
                Client_DisplayTextNotification = function() clientCalls = clientCalls + 1 end,
            })

            local lockInfo = { spellName = "StormOfArmadyl", displayName = "Storm Of Armadyl", requiredSkill = "Magic", requiredLevel = 77, currentLevel = 50 }
            local logs = {}
            local dispatched = ProgressionScaling.NotifySpellLocked({}, pc, nil, lockInfo, function(m) table.insert(logs, m) end, true)
            T.AssertTrue(dispatched)
            T.AssertEq(textCalls, 1)
            T.AssertContains(logs[1], "LOCKED SPELL")

            -- Cooldown throttle blocks immediate second call
            T.AssertFalse(ProgressionScaling.NotifySpellLocked({ LockedSpellNotifyCooldownSec = 60 }, pc, nil, lockInfo))

            -- Tutorial style
            T.AssertTrue(ProgressionScaling.NotifySpellLocked({ LockedSpellNotifyStyle = "tutorial" }, pc, nil, lockInfo, nil, true))
            T.AssertEq(tutCalls, 1)

            -- Fallback to Client_DisplayTextNotification when NotificationsSubsystem has no methods
            ProgressionScaling.ClearCache()
            Mock.Reset()
            local notifSettings = MakeUObj("NotificationSettings /Script/Dominion.Default__NotificationSettings", {
                FoodConsumptionNotificationTag = { TagName = "UI.Notification.Food" }
            })
            Mock.RegisterPath("/Script/Dominion.Default__NotificationSettings", notifSettings)
            pc.SpawnedInASafePlaceNotification = nil
            T.AssertTrue(ProgressionScaling.NotifySpellLocked({}, pc, nil, lockInfo, nil, true))
            T.AssertEq(clientCalls, 1)
        end)
    end)

    T.Test("ComputeDamageMultiplier, ScaleDamageRange, and LogDebugSummary cover staff, magic, attributes, and caps", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        -- ScaleDamageRange
        local lo, hi = ProgressionScaling.ScaleDamageRange(10, 20, 1.5)
        T.AssertEq(lo, 15)
        T.AssertEq(hi, 30)

        -- Disabled or invalid pawn
        local m0 = ProgressionScaling.ComputeDamageMultiplier({ EnableStaffDamageScaling = false }, nil, nil, nil, nil)
        T.AssertNear(m0, 1.0)

        WithUserdataMocks(function()
            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Armadyl_Staff.ITEM_Armadyl_Staff", {
                AmmoType = 5,
                GetTier = function() return 4 end,
                GetBasePowerLevel = function() return 40 end,
                DamageMultiplier = 1.2,
                AdditionalDamageMultiplier = 0.1,
                bIsMasterworkItem = true,
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local magicData = MakeUObj("SkillData /Game/DA_Skill_Magic.DA_Skill_Magic", { SkillType = 8 })
            local skillComp = MakeUObj("SkillComponent /Game/SC.SC", {
                Skills = MakeTArray({ { SkillData = magicData, CurrentXP = 1000 } }),
                GetSkillLevel = function() return 60 end,
                CalculateDamageModifier = function() return 0.25 end, -- additive delta -> 1.25
            })

            local magicAttrCls = MakeUObj("Class /Script/Dominion.DamageMultiplierMagicAttribute")
            local airAttrCls = MakeUObj("Class /Script/Dominion.DamageTypeOutgoingAirMultiplierAttribute")
            Mock.RegisterPath("/Script/Dominion.DamageMultiplierMagicAttribute", magicAttrCls)
            Mock.RegisterPath("/Script/Dominion.DamageTypeOutgoingAirMultiplierAttribute", airAttrCls)

            local magicAttrObj = MakeUObj("DamageMultiplierMagicAttribute /Game/Attr1.Attr1", {
                IsA = function(_, c) return c == magicAttrCls end
            })
            local airAttrObj = MakeUObj("DamageTypeOutgoingAirMultiplierAttribute /Game/Attr2.Attr2", {})
            local attrComp = MakeUObj("DominionAttributesComponent /Game/AC.AC", {
                FloatAttributes = MakeTArray({ magicAttrObj }),
                AttributeValues = { [1] = 1.2 },
                SharedFloatAttributes = MakeTArray({ airAttrObj }),
                SharedAttributeValues = { [1] = 1.1 },
            })

            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                GetPlayerSkillComponent = function() return skillComp end
            })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", {
                Controller = pc,
                PlayerEquipmentComponent = eqComp,
                GetPlayerAttributesComponent = function() return attrComp end,
            })
            local bpLib = MakeUObj("BPLib", {
                GetCurrentEquipmentPowerLevel = function() return 45.0 end
            })
            Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

            -- Full scaling with table staffBonus
            local entry = {
                shortName = "StormOfArmadyl",
                isCustomSpell = true,
                categoryTag = "Air",
                customDef = {
                    damageScaling = "full",
                    staffBonus = { Armadyl = 1.25 },
                    requiredMagicLevel = 50,
                }
            }
            local mult, brk = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, entry, nil)
            T.AssertEq(brk.mode, "full")
            T.AssertNear(brk.staffBonus, 1.25)
            T.AssertNear(brk.skillMult, 1.25)
            T.AssertNear(brk.attrMult, 1.32, 1e-3)
            T.AssertTrue(mult > 2.0)

            -- Legacy string staffBonus & mode="none"
            local mNone = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, entry, { dmgScale = "flat" })
            T.AssertNear(mNone, 1.0)
            entry.customDef.staffBonus = "Armadyl:1.35, Zamorak:1.10"
            local _, brkStr = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, entry, { dmgScale = "staff" })
            T.AssertNear(brkStr.staffBonus, 1.35)

            -- Tier 2 attribute fallback via AttributeFunctionLibrary:BP_TryGetFloatAttributeValue
            local attrLib = MakeUObj("AttrLib", {
                BP_TryGetFloatAttributeValue = function(_, _, _, _, outVal, outFound)
                    outFound.OutbFound = true
                    outVal.OutAttributeValue = 1.5
                end
            })
            Mock.RegisterPath("/Script/Dominion.Default__AttributeFunctionLibrary", attrLib)
            local emptyAttrComp = MakeUObj("DominionAttributesComponent /Game/AC2.AC2", {})
            pawn.GetPlayerAttributesComponent = function() return emptyAttrComp end
            local _, brkT2 = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, entry, { dmgScale = "magic" })
            T.AssertTrue(brkT2.attrMult > 1.0)

            -- LogDebugSummary
            local logs = {}
            local state = { SpellRegistry = { stormofarmadyl = entry } }
            ProgressionScaling.LogDebugSummary({}, state, pc, pawn, function(m) table.insert(logs, m) end)
            local joined = table.concat(logs, "\n")
            T.AssertContains(joined, "Progression & Staff Scaling Status")
            T.AssertContains(joined, "StormOfArmadyl")
        end)
    end)
end)

-- ============================================================================
-- SUITE 4: combat_engine.lua
-- ============================================================================
T.Suite("combat_engine coverage", function()
    T.Test("IsPlayerDead, ClearStuckCastingLockout, and IsNotifyClampedEntry cover fallback paths", function()
        Mock.Reset()
        local hComp = Mock.MakeUObject("HealthComp", {
            GetLocalHealth = function() return 0.0 end
        })
        local pawn = Mock.MakeUObject("Pawn", { HealthComponent = hComp })
        T.AssertTrue(CombatEngine.IsPlayerDead(pawn))

        -- ClearStuckCastingLockout with RemoveLocalTag fallback
        local removedTag = false
        local tagsComp = Mock.MakeUObject("TagsComp", {
            RemoveLocalTag = function() removedTag = true end
        })
        local cm = Mock.MakeUObject("CM", {
            CastingTag = { TagName = FName("State.Casting") },
            GameplayTagsComponent = tagsComp,
        })
        T.AssertTrue(CombatEngine.ClearStuckCastingLockout(cm, pawn, function() end, "test"))
        T.AssertTrue(removedTag)
        T.AssertFalse(CombatEngine.ClearStuckCastingLockout(nil, pawn))

        -- IsNotifyClampedEntry
        T.AssertFalse(CombatEngine.IsNotifyClampedEntry(nil))
        T.AssertTrue(CombatEngine.IsNotifyClampedEntry({ shortName = "DA_Meteor_Strike" }))
        T.AssertTrue(CombatEngine.IsNotifyClampedEntry({ montageName = "AM_Air_Slam" }))
        T.AssertFalse(CombatEngine.IsNotifyClampedEntry({ shortName = "DA_Fire_01", montageName = "AM_Fire_01" }))
    end)

    T.Test("IsSpellCastInFlight and ShouldBlockForInFlightCast cover all blocking reasons", function()
        Mock.Reset()
        local state = MakeState()
        local spellObj = Mock.MakeUObject("Spell /Game/S1.S1")
        local montageObj = Mock.MakeUObject("Montage /Game/M1.M1")
        local animInst = Mock.MakeUObject("AnimInst", {
            GetCurrentActiveMontage = function() return montageObj end
        })
        local mesh = Mock.MakeUObject("Mesh", { GetAnimInstance = function() return animInst end })
        local pawn = Mock.MakeUObject("Pawn", { Mesh = mesh })
        local cm = Mock.MakeUObject("CM", {
            CurrentSpellActor = Mock.MakeUObject("Actor", { Data = spellObj })
        })

        -- StepInFlight
        state.StepInFlight = true
        local blk, why = CombatEngine.IsSpellCastInFlight(state, pawn, cm)
        T.AssertTrue(blk); T.AssertEq(why, "step-in-flight")
        state.StepInFlight = false

        -- ActiveTimelines (replace blocks, parallel does not)
        state.ActiveTimelines = { { finished = false, overlapPolicy = "replace" } }
        blk, why = CombatEngine.IsSpellCastInFlight(state, pawn, cm)
        T.AssertTrue(blk); T.AssertEq(why, "active-timeline")
        state.ActiveTimelines = { { finished = false, overlapPolicy = "parallel" } }

        -- ModCastInFlightSpellObj matching vs stale
        state.ModCastInFlightSpellObj = spellObj
        blk, why = CombatEngine.IsSpellCastInFlight(state, pawn, cm)
        T.AssertTrue(blk); T.AssertEq(why, "active-mod-spell")

        state.ModCastInFlightSpellObj = Mock.MakeUObject("OtherSpell")
        blk, why = CombatEngine.IsSpellCastInFlight(state, pawn, cm)
        T.AssertFalse(blk)
        T.AssertNil(state.ModCastInFlightSpellObj)

        -- LastForcedMontageObj matching active montage
        state.LastForcedMontageObj = montageObj
        blk, why = CombatEngine.IsSpellCastInFlight(state, pawn, cm)
        T.AssertTrue(blk); T.AssertEq(why, "active-mod-montage")

        -- ShouldBlockForInFlightCast bypasses when PreventAbilityCanceling=false or parallel entry
        T.AssertFalse(CombatEngine.ShouldBlockForInFlightCast({ PreventAbilityCanceling = false }, state, pawn, cm, nil))
        T.AssertFalse(CombatEngine.ShouldBlockForInFlightCast({}, state, pawn, cm, {
            isCustomSpell = true, hasTimeline = true, timeline = { overlapPolicy = "parallel" }
        }))
        T.AssertTrue(CombatEngine.ShouldBlockForInFlightCast({}, state, pawn, cm, { shortName = "Normal" }))
    end)

    T.Test("IsModifierDown and IsPrimaryAttackDown test all supported modifier keys", function()
        Mock.Reset()
        T.AssertTrue(CombatEngine.IsModifierDown({ RequireModifierKey = false }, nil))
        T.AssertFalse(CombatEngine.IsModifierDown({ RequireModifierKey = true }, nil))
        T.AssertFalse(CombatEngine.IsPrimaryAttackDown(nil))

        local pressed = {}
        local pc = Mock.MakeUObject("PC", {
            IsInputKeyDown = function(_, keyStruct)
                return pressed[keyStruct.KeyName:ToString()] == true
            end
        })

        local cases = {
            { mk = "RMB", key = "RightMouseButton" },
            { mk = "SHIFT", key = "LeftShift" },
            { mk = "ALT", key = "RightAlt" },
            { mk = "CTRL", key = "LeftControl" },
            { mk = "MOUSE4", key = "ThumbMouseButton" },
            { mk = "MOUSE5", key = "ThumbMouseButton2" },
            { mk = "MMB", key = "MiddleMouseButton" },
            { mk = "Q", key = "Q" },
        }
        for _, c in ipairs(cases) do
            pressed = { [c.key] = true }
            T.AssertTrue(CombatEngine.IsModifierDown({ RequireModifierKey = true, ModifierKey = c.mk }, pc), "expected " .. c.mk)
        end

        pressed = { LeftMouseButton = true }
        T.AssertTrue(CombatEngine.IsPrimaryAttackDown(pc))
    end)

    T.Test("InjectSpecialEnergy and TriggerSpellEntryForPlayer cover special energy, normal/special/custom triggers, and cooldowns", function()
        Mock.Reset()
        local state = MakeState()
        local triggeredCount = 0
        local bpLib = Mock.MakeUObject("BPLib", {
            TriggerModularAbilityForPlayer = function() triggeredCount = triggeredCount + 1 end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local cm = Mock.MakeUObject("CM", { CurrentSpecialCharge = 10.0, MaxSpecialCharge = 100.0 })
        local pawn = Mock.MakeUObject("Pawn", {})
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end

        -- InjectSpecialBarOnSpecials = false
        T.AssertFalse(CombatEngine.InjectSpecialEnergy({ InjectSpecialBarOnSpecials = false }, pawn, cm, logFn))
        -- InjectSpecialEnergy boosts 10 -> 100
        T.AssertTrue(CombatEngine.InjectSpecialEnergy({}, pawn, cm, logFn))
        T.AssertNear(cm.CurrentSpecialCharge, 100.0)

        -- Special spell blocked when RequireSpecialEnergyForSpecials=true and charge < cost
        cm.CurrentSpecialCharge = 5.0
        local specSpell = Mock.MakeUObject("Spell /Game/DA_Spec.DA_Spec")
        local specEntry = { shortName = "DA_Spec", spellObj = specSpell, isSpecialSpell = true }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(
            { InjectSpecialBarOnSpecials = false, RequireSpecialEnergyForSpecials = true, MinSpecialEnergyCost = 25 },
            state, pawn, specEntry, logFn, cm))

        -- Special spell succeeds with injection
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, specEntry, logFn, cm))
        T.AssertEq(triggeredCount, 1)

        -- Immediate re-trigger blocked by cooldown gap
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, specEntry, logFn, cm))

        -- Normal spell with targetSpd ~= 1.0
        local normSpell = Mock.MakeUObject("Spell /Game/DA_Fire_01.DA_Fire_01")
        local normMontage = Mock.MakeUObject("Montage /Game/AM_Fire_01.AM_Fire_01", { RateScale = 2.0 })
        local normEntry = { shortName = "DA_Fire_01", spellObj = normSpell, montageObj = normMontage, customOverrideSpeed = 1.5 }
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, normEntry, logFn, cm))
        T.AssertEq(triggeredCount, 2)
        T.AssertNear(normMontage.RateScale, 1.0)

        -- suppressBaseSpell without timeline succeeds
        local supEntry = { shortName = "CustomSilent", suppressBaseSpell = true }
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, supEntry, logFn, cm))
    end)

    T.Test("ResolveClosestElementSpellAndCategory, SetAllComboMontageRates, ApplyStageSpeedAndPriming, and AdvanceLockedMacro", function()
        Mock.Reset()
        local state = MakeState()
        local m1 = Mock.MakeUObject("Montage /Game/AM_Fire_1.AM_Fire_1", { RateScale = 1.0 })
        local m2 = Mock.MakeUObject("Montage /Game/AM_Air_4.AM_Air_4", { RateScale = 1.0 })
        local sp1 = Mock.MakeUObject("Spell /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
        local sp2 = Mock.MakeUObject("Spell /Game/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02")

        state.SpellRegistry["da_spell_primary_fire_01"] = {
            shortName = "DA_Spell_Primary_Fire_01", spellObj = sp1, montageObj = m1, categoryTag = "Fire"
        }
        state.SpellRegistry["da_spell_primary_fire_02"] = {
            shortName = "DA_Spell_Primary_Fire_02", spellObj = sp2, prevSpellObj = sp1, montageObj = m1, categoryTag = "Fire"
        }
        state.DiscoveredLookup["da_spell_primary_fire_01"] = "DA_Spell_Primary_Fire_01"
        state.DiscoveredLookup["da_spell_primary_fire_02"] = "DA_Spell_Primary_Fire_02"
        state.SpellRegistry["da_spell_primary_air_04"] = {
            shortName = "DA_Spell_Primary_Air_04", montageObj = m2, isSmash = true, categoryTag = "Air"
        }
        state.SpellChains["fire"] = { stepNames = { [0] = "DA_Spell_Primary_Fire_01", [1] = "DA_Spell_Primary_Fire_02" }, montages = { [0] = m1 } }
        state.SpellChains["custommod"] = { stepNames = { [0] = "DA_Mod_01" } }

        -- ResolveClosestElementSpellAndCategory
        local c0, s0 = CombatEngine.ResolveClosestElementSpellAndCategory(state, nil)
        T.AssertNil(c0); T.AssertNil(s0)
        local c1, s1 = CombatEngine.ResolveClosestElementSpellAndCategory(state, "wind", "_Wand")
        T.AssertEq(c1, "air") -- falls back to base because air_wand chain is absent
        T.AssertEq(s1, "DA_Spell_Primary_Air_Wand_01")
        local c2, s2 = CombatEngine.ResolveClosestElementSpellAndCategory(state, "custommod")
        T.AssertEq(c2, "custommod"); T.AssertEq(s2, "DA_Mod_01")

        -- SetAllComboMontageRates
        CombatEngine.SetAllComboMontageRates({ EnableFinisherSpeedClamp = true, MaxFinisherSpeedClamp = 2.0 }, state, 3.0)
        T.AssertNear(m1.RateScale, 3.0)
        T.AssertNear(m2.RateScale, 2.0)
        CombatEngine.SetAllComboMontageRates({}, state, 1.0)
        T.AssertNear(m1.RateScale, 1.0)
        T.AssertNear(m2.RateScale, 1.0)

        -- ApplyStageSpeedAndPriming + AdvanceLockedMacro through 2 stages to completion
        local cm = Mock.MakeUObject("CM", {})
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end
        local cfg = { DebugMode = true, BonusSpeedVariancePct = 0 }
        state.LastKnownEquippedElement = "Fire"
        local RuleParser = require("rule_parser")
        local parsed = RuleParser.ParseWeightedMacros("Fire@DA_Spell_Primary_Fire_01,DA_Spell_Primary_Fire_02:1.5 -> Fire@DA_Spell_Primary_Fire_01:1.2 :1;", {}, {}, state.DiscoveredLookup)
        state.ActiveMacro = parsed[1]
        state.StageIndex = 1
        state.StepInStage = 1

        -- Step 1 -> Step 2 (primes LastChainedSpell = sp1)
        CombatEngine.AdvanceLockedMacro(cfg, state, nil, cm, logFn)
        T.AssertEq(state.StepInStage, 2)
        T.AssertEq(cm.LastChainedSpell, sp1)

        -- Stage 1 -> Stage 2
        CombatEngine.AdvanceLockedMacro(cfg, state, nil, cm, logFn)
        T.AssertEq(state.StageIndex, 2)
        T.AssertEq(state.StepInStage, 1)

        -- Finish macro
        CombatEngine.AdvanceLockedMacro(cfg, state, nil, cm, logFn)
        T.AssertNil(state.ActiveMacro)
        T.AssertFalse(state.PendingAnchorReturn)
        T.AssertContains(logs[#logs], "Macro finished")
    end)

    T.Test("regression: AdvanceLockedMacro loops directly into next macro without PendingAnchorReturn Fire_01 injection", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local state = MakeState()
            local sp1 = MakeUObj("Spell /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
            local sp2 = MakeUObj("Spell /Game/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02")
            state.SpellRegistry["da_spell_primary_fire_01"] = {
                shortName = "DA_Spell_Primary_Fire_01", spellObj = sp1, categoryTag = "Fire",
            }
            state.SpellRegistry["da_spell_primary_fire_02"] = {
                shortName = "DA_Spell_Primary_Fire_02", spellObj = sp2, prevSpellObj = sp1, categoryTag = "Fire",
            }
            state.DiscoveredLookup["da_spell_primary_fire_02"] = "DA_Spell_Primary_Fire_02"
            state.SpellChains["fire"] = {
                stepNames = { [0] = "DA_Spell_Primary_Fire_01", [1] = "DA_Spell_Primary_Fire_02" },
                montages = {},
            }
            state.HasMagicWeaponEquipped = true
            state.LastKnownEquippedElement = "Fire"
            state.LastKnownWeaponName = "FireStaff"
            state.ModifierHeld = true
            state.PrimaryAttackHeld = true

            local RuleParser = require("rule_parser")
            local parsed = RuleParser.ParseWeightedMacros("Fire@DA_Spell_Primary_Fire_02:2.2 :5;", {}, {}, state.DiscoveredLookup)
            state.ParsedMacros = parsed
            state.ActiveMacro = parsed[1]
            state.StageIndex = 1
            state.StepInStage = 1

            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff.ITEM_Staff", { AmmoType = 5 })
            local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", { AmmoVfxElementValue = 2 })
            local fireAmmo = MakeUObj("Item /Game/Ammo.Ammo", { Count = 10, BP_GetMagicAmmoData = function() return fireData end })
            local loadout = MakeUObj("LoadoutComponent /Game/L.L", {
                GetEquipmentFromSlot = function(_, s) return s == 6 and fireAmmo or nil end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", { LoadoutComponent = loadout })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", { Controller = pc, PlayerEquipmentComponent = eqComp })

            local cm = MakeUObj("CM", {})
            local logs = {}
            local logFn = function(m) table.insert(logs, m) end
            local cfg = { DebugMode = true, BonusSpeedVariancePct = 0, TriggerComboOnModifierHold = false }

            -- Finish 1-stage [bolt_2] macro while still holding modifier + attack
            CombatEngine.AdvanceLockedMacro(cfg, state, pawn, cm, logFn)
            T.AssertFalse(state.PendingAnchorReturn)
            T.AssertNotNil(state.ActiveMacro)
            T.AssertEq(state.StageIndex, 1)
            T.AssertEq(state.StepInStage, 1)
            T.AssertEq(cm.LastChainedSpell, sp1)
        end)
    end)

    T.Test("EngageModifierAndRollMacro, RollAndEngageMacroForAnchor, and ReleaseModifierAndRevert full lifecycle", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local state = MakeState()
            local sp1 = MakeUObj("Spell /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
            local m1 = MakeUObj("Montage /Game/AM_Fire_1.AM_Fire_1", { RateScale = 1.0 })
            state.SpellRegistry["da_spell_primary_fire_01"] = {
                shortName = "DA_Spell_Primary_Fire_01", spellObj = sp1, montageObj = m1, categoryTag = "Fire"
            }
            state.SpellChains["fire"] = { stepNames = { [0] = "DA_Spell_Primary_Fire_01" }, montages = { [0] = m1 } }
            state.ParsedMacros = {
                {
                    raw = "Fire@1:1.5",
                    weight = 5,
                    stages = { { elementLower = "fire", speed = 1.5, steps = { { token = "DA_Spell_Primary_Fire_01" } } } }
                }
            }

            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff.ITEM_Staff", { AmmoType = 5 })
            local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", { AmmoVfxElementValue = 2 })
            local fireAmmo = MakeUObj("Item /Game/Ammo.Ammo", { Count = 10, BP_GetMagicAmmoData = function() return fireData end })
            local loadout = MakeUObj("LoadoutComponent /Game/L.L", {
                GetEquipmentFromSlot = function(_, s) return s == 6 and fireAmmo or nil end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", { LoadoutComponent = loadout })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local cm = MakeUObj("CombatMagic /Game/CM.CM", { LastChainedSpell = MakeUObj("Spell /Game/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01") })
            local pawn = MakeUObj("Pawn /Game/Pawn.Pawn", { Controller = pc, PlayerEquipmentComponent = eqComp })

            local logs, debugLogs = {}, {}
            local logFn = function(m) table.insert(logs, m) end
            local debugLogFn = function(m) table.insert(debugLogs, m) end

            CombatEngine.EngageModifierAndRollMacro({}, state, pawn, cm, logFn, debugLogFn)
            T.AssertNotNil(state.ActiveMacro)
            T.AssertContains(logs[#logs], "Locked macro")

            -- ReleaseModifierAndRevert
            CombatEngine.ReleaseModifierAndRevert({}, state, pawn, cm, logFn, debugLogFn)
            T.AssertNil(state.ActiveMacro)
            T.AssertContains(logs[#logs], "Modifier RELEASED")

            -- Release again when no combo active
            CombatEngine.ReleaseModifierAndRevert({}, state, pawn, cm, logFn, debugLogFn)
            T.AssertContains(debugLogs[#debugLogs], "no combo active")

            -- Engage without rune equipped
            loadout.GetEquipmentFromSlot = function() return nil end
            CombatEngine.EngageModifierAndRollMacro({}, state, pawn, cm, logFn, debugLogFn)
            T.AssertNil(state.ActiveMacro)
            T.AssertContains(debugLogs[#debugLogs], "no elemental runes equipped")

            -- Engage without magic weapon equipped
            local swordData = MakeUObj("HeldEquipmentData /Game/ITEM_Sword.ITEM_Sword", { AmmoType = 2 })
            eqComp.GetHeldEquipmentDataRight = function() return swordData end
            CombatEngine.EngageModifierAndRollMacro({}, state, pawn, cm, logFn, debugLogFn)
            T.AssertContains(debugLogs[#debugLogs], "without staff/wand equipped")

            -- RollAndEngageMacroForAnchor without magic weapon
            CombatEngine.RollAndEngageMacroForAnchor({}, state, pawn, cm, nil, logFn, debugLogFn)
            T.AssertContains(debugLogs[#debugLogs], "no staff/wand equipped")
        end)
    end)

    T.Test("PickWeightedMacroForElement, RecoverFromDeathOrRespawn, ResetAllState, and TriggerSpellEntryForPlayer edge cases", function()
        Mock.Reset()
        local state = MakeState()
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end

        -- RecoverFromDeathOrRespawn with logFn and ResetAllState with debugLogFn
        local pawn = Mock.MakeUObject("Pawn", {})
        local cm = Mock.MakeUObject("CM", {})
        CombatEngine.RecoverFromDeathOrRespawn({}, state, cm, pawn, logFn, logFn, "respawn-test")
        T.AssertContains(logs[#logs], "Recovered combat/casting state")

        -- PickWeightedMacroForElement: empty, wildcard stage falling back to token, Priority 3 by starting spell, totalWeight <= 0
        T.AssertNil(CombatEngine.PickWeightedMacroForElement(state, "fire"))
        local sp1 = Mock.MakeUObject("Spell /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
        state.SpellRegistry["da_spell_primary_fire_01"] = { shortName = "DA_Spell_Primary_Fire_01", spellObj = sp1, categoryTag = "Fire" }
        state.DiscoveredLookup["da_spell_primary_fire_01"] = "DA_Spell_Primary_Fire_01"
        local RuleParser = require("rule_parser")
        local parsedW = RuleParser.ParseWeightedMacros("*@DA_Spell_Primary_Fire_01:1.0 :1;", {}, {}, state.DiscoveredLookup)
        local mWild = parsedW[1]
        mWild.weight = 0
        state.ParsedMacros = { mWild }
        local picked = CombatEngine.PickWeightedMacroForElement(state, "fire", "DA_Spell_Primary_Fire_01")
        T.AssertNotNil(picked)

        -- FindSpecialEnergyTarget via PlayerActionPerformerComponent & AbilitySystemComponent & no target
        local pap = Mock.MakeUObject("PAP", { SpecialEnergy = 100.0, MaxSpecialEnergy = 100.0 })
        local pawnPap = Mock.MakeUObject("PawnPap", { PlayerActionPerformerComponent = pap })
        T.AssertTrue(CombatEngine.InjectSpecialEnergy({}, pawnPap, nil, logFn)) -- already at max (desiredVal <= curVal)
        local asc = Mock.MakeUObject("ASC", { Adrenaline = 20.0, MaxAdrenaline = 100.0 })
        local pawnAsc = Mock.MakeUObject("PawnAsc", { AbilitySystemComponent = asc })
        T.AssertTrue(CombatEngine.InjectSpecialEnergy({}, pawnAsc, nil, logFn))
        T.AssertNear(asc.Adrenaline, 100.0)
        T.AssertFalse(CombatEngine.InjectSpecialEnergy({}, Mock.MakeUObject("EmptyPawn", {}), nil, logFn))

        -- TriggerSpellEntryForPlayer edge cases: nil pawn, dead pawn, missing spellObj, locked spell with notifyIfLocked
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, nil, nil, logFn))
        local deadPawn = Mock.MakeUObject("DeadPawn", { HealthComponent = Mock.MakeUObject("HC", { IsDead = function() return true end }) })
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, deadPawn, { shortName = "S" }, logFn))
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, { shortName = "S", spellObj = nil }, logFn))

        local lockedEntry = { shortName = "LockedSpell", spellObj = sp1, requiredMagicLevel = 99 }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, lockedEntry, logFn, cm, true))
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, lockedEntry, logFn, cm, false))

        -- ReleaseModifierAndRevert with nil pawn falling back to combatMagic:GetOwner() and FindFirstOf("DominionPlayerController")
        local cmWithOwner = Mock.MakeUObject("CM2", { GetOwner = function() return pawn end })
        CombatEngine.ReleaseModifierAndRevert({}, state, nil, cmWithOwner, logFn, logFn)
        local pcWithPawn = Mock.MakeUObject("DominionPlayerController", { Pawn = pawn })
        Mock.RegisterClassInstance("DominionPlayerController", pcWithPawn)
        CombatEngine.ReleaseModifierAndRevert({}, state, nil, nil, logFn, logFn)

        -- AdvanceLockedMacro with invalid StageIndex restores anchor
        state.ActiveMacro = { raw = "Bad", stages = { { steps = {} } } }
        state.StageIndex = 99
        CombatEngine.AdvanceLockedMacro({}, state, pawn, cm, logFn)
        T.AssertNil(state.ActiveMacro)
    end)

    T.Test("WandDamageMultiplier defaults to 1.0 parity with Staff, Splitbark uses exact 5.4x, and supports per-spell overrides", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local function makeWeaponPawn(weaponPath, tier, dmgMult, powerLevel)
                local heldData = MakeUObj(weaponPath, {
                    AmmoType = 5,
                    Tier = tier,
                    PowerLevel = powerLevel or 0,
                    DamageMultiplier = dmgMult or 1.0,
                    AdditionalDamageMultiplier = 0.0
                })
                local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                    GetHeldEquipmentDataRight = function() return heldData end
                })
                return MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                    GetPlayerEquipmentComponent = function() return eqComp end
                })
            end

            local staffPawn = makeWeaponPawn("HeldEquipmentData /Game/ITEM_Staff_T3.ITEM_Staff_T3", 3)
            local wandPawn  = makeWeaponPawn("HeldEquipmentData /Game/ITEM_Wand_T3.ITEM_Wand_T3", 3)

            local entryDefault = { customDef = { damageScaling = "staff", staffBaselineTier = 1, staffTierStep = 0.30 } }
            local staffMult, staffBd = ProgressionScaling.ComputeDamageMultiplier({}, nil, staffPawn, entryDefault)
            local wandMult, wandBd   = ProgressionScaling.ComputeDamageMultiplier({}, nil, wandPawn, entryDefault)

            -- Staff and Wand default to equal 1.0 base parity (no artificial wand delta)
            T.AssertNear(staffMult, 1.60, 0.001)
            T.AssertNear(wandMult, 1.60, 0.001)
            T.AssertFalse(staffBd.isWand)
            T.AssertTrue(wandBd.isWand)
            T.AssertNear(wandBd.weaponTypeMult, 1.0, 0.001)

            -- Regression: native Splitbark staff (Tier=0, PowerLevel=5, DamageMultiplier=5.4) yields exact 5.4x (no 0.875 dilution)
            local splitbarkPawn = makeWeaponPawn("HeldEquipmentData /Game/ITEM_Staff_Splitbark.ITEM_Staff_Splitbark", 0, 5.4, 5)
            local splitbarkMult, splitbarkBd = ProgressionScaling.ComputeDamageMultiplier({}, nil, splitbarkPawn, { customDef = { damageScaling = "staff" } })
            T.AssertNear(splitbarkMult, 5.4, 0.001)
            T.AssertNear(splitbarkBd.tierMult, 1.0, 0.001)
            T.AssertNear(splitbarkBd.weaponMult, 5.4, 0.001)

            -- Regression: Tier 9 weapon (11.3x) is not clipped by the old 10.0x cap
            local t9Pawn = makeWeaponPawn("HeldEquipmentData /Game/ITEM_Staff_T9.ITEM_Staff_T9", 0, 11.3, 9)
            local t9Mult = ProgressionScaling.ComputeDamageMultiplier({}, nil, t9Pawn, { customDef = { damageScaling = "staff" } })
            T.AssertNear(t9Mult, 11.3, 0.001)

            -- Global config.WandDamageMultiplier override still works if configured
            local wandCustomGlobal = ProgressionScaling.ComputeDamageMultiplier({ WandDamageMultiplier = 0.60 }, nil, wandPawn, entryDefault)
            T.AssertNear(wandCustomGlobal, 1.60 * 0.60, 0.001)

            -- Per-spell staffDamageMultiplier & wandDamageMultiplier overrides
            local entryOverride = {
                customDef = {
                    damageScaling = "staff",
                    staffBaselineTier = 1,
                    staffTierStep = 0.30,
                    staffDamageMultiplier = 1.25,
                    wandDamageMultiplier = 0.50
                }
            }
            T.AssertNear(ProgressionScaling.ComputeDamageMultiplier({}, nil, staffPawn, entryOverride), 1.60 * 1.25, 0.001)
            T.AssertNear(ProgressionScaling.ComputeDamageMultiplier({}, nil, wandPawn, entryOverride), 1.60 * 0.50, 0.001)

            -- Regression: omitted scaleWithStaff / damageScaling defaults to "full" weapon scaling
            local multDefault, brkDefault = ProgressionScaling.ComputeDamageMultiplier(
                { EnableStaffDamageScaling = true, StaffBaselineTier = 1, StaffTierStep = 0.30 },
                nil, staffPawn, { customDef = {} }, nil)
            T.AssertEq(brkDefault.mode, "full")
            T.AssertTrue(multDefault > 1.0)

            -- Explicit opt-out still stays flat 1.0x
            local multOptOut, brkOptOut = ProgressionScaling.ComputeDamageMultiplier(
                { EnableStaffDamageScaling = true },
                nil, staffPawn, { customDef = { scaleWithStaff = false } }, nil)
            T.AssertEq(brkOptOut.mode, "none")
            T.AssertNear(multOptOut, 1.0, 0.001)
        end)
    end)

    T.Test("SpellScanner.ApplySpellDamageMultiplier snapshots original DamageAmount, never compounds, and logs orig vs scaled", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()

        local dmgMod = Mock.MakeUObject("SpellModule_Damage /Game/DA_Water_01.DA_Water_01:SpellModule_Damage_0", {
            DamageAmount = 10.0
        })
        local trigMod = Mock.MakeUObject("SpellModule_DamageTrigger /Game/DA_Water_01.DA_Water_01:SpellModule_DamageTrigger_0", {
            DamageAmount = 99.0
        })
        local spellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Water_01.DA_Water_01", {
            Modules = {
                Modules = {
                    ForEach = function(_, cb)
                        cb(1, { get = function() return { Module = dmgMod } end })
                        cb(2, { get = function() return { Module = trigMod } end })
                    end
                }
            }
        })

        local logs = {}
        local logFn = function(m) table.insert(logs, m) end
        local brk = { staffMult = 1.6, skillMult = 1.25, attrMult = 1.0, mode = "full" }

        -- First cast at 2.0x -> 10.0 -> 20.0 (DamageTrigger untouched)
        local n1, res1 = SpellScanner.ApplySpellDamageMultiplier(spellObj, 2.0, logFn, brk)
        T.AssertEq(n1, 1)
        T.AssertNear(dmgMod.DamageAmount, 20.0, 0.001)
        T.AssertNear(trigMod.DamageAmount, 99.0, 0.001)
        T.AssertEq(#res1, 1)
        T.AssertNear(res1[1].orig, 10.0, 0.001)
        T.AssertNear(res1[1].scaled, 20.0, 0.001)
        T.AssertContains(logs[#logs], "orig=10.00 -> scaled=20.00 (mult=2.00x)")

        -- Repeated cast at 2.0x must NOT compound to 40.0; stays 20.0
        local n2 = SpellScanner.ApplySpellDamageMultiplier(spellObj, 2.0, logFn, brk)
        T.AssertEq(n2, 1)
        T.AssertNear(dmgMod.DamageAmount, 20.0, 0.001)
        T.AssertTrue(SpellScanner.HasModifiedSpellDamage())

        -- RestoreAllSpellDamage restores exact original 10.0 so vanilla basic attacks never double-multiply
        local restored = SpellScanner.RestoreAllSpellDamage()
        T.AssertEq(restored, 1)
        T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)
        T.AssertFalse(SpellScanner.HasModifiedSpellDamage())

        -- Restoring at 1.0x returns exact original 10.0
        local n3 = SpellScanner.ApplySpellDamageMultiplier(spellObj, 1.0, logFn, brk)
        T.AssertEq(n3, 1)
        T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)
        T.AssertFalse(SpellScanner.HasModifiedSpellDamage())
    end)

    T.Test("CombatEngine vanilla-cast hook and TickSpellDamageRestoreGuard isolate mod scaling from vanilla casts", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local modActor = MakeUObj("DominionSpellActor /Game/ModActor.ModActor", {
                GetAddress = function() return 0x1111 end
            })
            local vanillaActor = MakeUObj("DominionSpellActor /Game/VanillaActor.VanillaActor", {
                GetAddress = function() return 0x2222 end
            })
            local combatMagic = MakeUObj("PlayerMagicComponent /Game/CM.CM", {
                CurrentSpellActor = nil,
                GetAddress = function() return 0xAAAA end
            })
            local remoteCombatMagic = MakeUObj("PlayerMagicComponent /Game/RemoteCM.RemoteCM", {
                CurrentSpellActor = nil,
                GetAddress = function() return 0xBBBB end
            })
            local dmgMod = Mock.MakeUObject("SpellModule_Damage /Game/DA_Spell_Primary_Water_01.DA_Spell_Primary_Water_01:SpellModule_Damage_0", {
                DamageAmount = 10.0
            })
            local spellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Water_01.DA_Spell_Primary_Water_01", {
                Modules = {
                    Modules = {
                        ForEach = function(_, cb)
                            cb(1, { get = function() return { Module = dmgMod } end })
                        end
                    }
                }
            })

            local hookCb = nil
            local origRegisterHook = _G.RegisterHook
            _G.RegisterHook = function(path, cb)
                if path == "/Script/Dominion.PlayerModularAbilityComponent:Multicast_SendPayloadForAbility"
                    or path == "/Script/Dominion.PlayerMagicComponent:Multicast_SendPayloadForSpellCasting" then
                    hookCb = cb
                end
            end

            local okTest, errTest = pcall(function()
                local bpLib = Mock.MakeUObject("BPLib", {
                    TriggerModularAbilityForPlayer = function()
                        combatMagic.CurrentSpellActor = modActor
                    end
                })
                Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

                local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff_T3.ITEM_Staff_T3", {
                    AmmoType = 5,
                    Tier = 3,
                    DamageMultiplier = 1.0,
                    AdditionalDamageMultiplier = 0.0
                })
                local equipComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                    GetHeldEquipmentDataRight = function() return staffData end
                })
                local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                    GetPlayerEquipmentComponent = function() return equipComp end
                })

                local state = MakeState()
                state._LocalCombatMagic = combatMagic
                T.AssertTrue(CombatEngine.InstallVanillaCastDamageGuardHook(state, nil))
                T.AssertNotNil(hookCb)

                local cfg = {
                    EnableStaffDamageScaling = true,
                    StaffBaselineTier = 1,
                    StaffTierStep = 0.30,
                    ConsumeRunesOnSwappedCasts = false
                }
                local entry = {
                    shortName = "DA_Spell_Primary_Water_01",
                    categoryTag = "Water",
                    spellObj = spellObj
                }

                -- 1. Mod cast queues per-actor scaling (1.6x) WITHOUT mutating the shared static dmgMod (stays 10.0!)
                local ok = CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, entry, nil, combatMagic)
                T.AssertTrue(ok)
                T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)
                T.AssertNotNil(state._PendingModDamageCasts)
                T.AssertEq(#state._PendingModDamageCasts, 1)
                T.AssertNear(state._PendingModDamageCasts[1].mult, 1.6, 0.001)
                T.AssertTrue(CombatEngine.IsModSpellActor(state, modActor))

                -- Verify legacy restore guard still protects if SpellScanner.ApplySpellDamageMultiplier is ever used
                SpellScanner.ApplySpellDamageMultiplier(spellObj, 1.6, nil, nil)
                hookCb(combatMagic) -- async NetMulticast for our own mod cast
                T.AssertNear(dmgMod.DamageAmount, 16.0, 0.001)

                -- 1b. Remote player's Multicast_SendPayloadForSpellCasting is ignored (never interferes with local player)
                hookCb(remoteCombatMagic)
                T.AssertNear(dmgMod.DamageAmount, 16.0, 0.001)

                -- 2. Tick guard keeps 16.0 while modActor is active
                local r1 = CombatEngine.TickSpellDamageRestoreGuard(state, combatMagic, (state._LastModScaledCastTime or 0) + 0.5, false, nil)
                T.AssertFalse(r1)
                T.AssertNear(dmgMod.DamageAmount, 16.0, 0.001)

                -- 3. Local vanilla cast fires Multicast_SendPayloadForSpellCasting outside mod trigger -> instant restore to 10.0
                hookCb(combatMagic)
                T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)
                T.AssertFalse(SpellScanner.HasModifiedSpellDamage())

                -- 4. Re-scale and verify non-mod CurrentSpellActor past 150ms window triggers tick guard restore ("vanilla-actor")
                SpellScanner.ApplySpellDamageMultiplier(spellObj, 1.6, nil, nil)
                combatMagic.CurrentSpellActor = vanillaActor
                local r2, reason2 = CombatEngine.TickSpellDamageRestoreGuard(state, combatMagic, (state._PendingModMulticastAt or 0) + 0.5, false, nil)
                T.AssertTrue(r2)
                T.AssertEq(reason2, "vanilla-actor")
                T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)

                -- 5. Re-scale and verify idle grace window (2.5s) restores when idle
                SpellScanner.ApplySpellDamageMultiplier(spellObj, 1.6, nil, nil)
                combatMagic.CurrentSpellActor = nil
                state.ActiveMacro = nil
                state.StepInFlight = false
                state.ModCastInFlightSpellObj = nil
                local t0 = state._LastModScaledCastTime or 0
                T.AssertFalse(CombatEngine.TickSpellDamageRestoreGuard(state, combatMagic, t0 + 1.0, false, nil))
                local r3, reason3 = CombatEngine.TickSpellDamageRestoreGuard(state, combatMagic, t0 + 3.0, false, nil)
                T.AssertTrue(r3)
                T.AssertEq(reason3, "idle-grace")
                T.AssertNear(dmgMod.DamageAmount, 10.0, 0.001)
            end)
            _G.RegisterHook = origRegisterHook
            if not okTest then error(errTest) end
        end)
    end)

    T.Test("regression: IsModifierKeyPhysicallyDown ignores Gamepad_LeftShoulder (LB secondary attack)", function()
        Mock.Reset()
        local pressed = {}
        local pc = Mock.MakeUObject("DominionPlayerController /Game/PC.PC", {
            IsInputKeyDown = function(_, keyStruct)
                local name = keyStruct and keyStruct.KeyName
                if type(name) == "table" and name.ToString then name = name:ToString() end
                return pressed[tostring(name)] == true
            end
        })
        local cfg = { ModifierKey = "RMB" }

        -- LB alone must NOT trigger Block/RMB modifier
        pressed["Gamepad_LeftShoulder"] = true
        T.AssertFalse(CombatEngine.IsModifierKeyPhysicallyDown(cfg, pc))

        -- LT (Block) and RMB must trigger Block/RMB modifier
        pressed["Gamepad_LeftShoulder"] = false
        pressed["Gamepad_LeftTrigger"] = true
        T.AssertTrue(CombatEngine.IsModifierKeyPhysicallyDown(cfg, pc))

        pressed["Gamepad_LeftTrigger"] = false
        pressed["RightMouseButton"] = true
        T.AssertTrue(CombatEngine.IsModifierKeyPhysicallyDown(cfg, pc))
    end)

    T.Test("regression: ClearStuckCastingLockout drains reference-counted CastingTag and EnforceCastingLockoutGuard clears lingering melee lockout", function()
        Mock.Reset()
        local tagCount = 4
        local cancelCalls = 0
        local bpRemoveCalls = 0
        local tagsComp = Mock.MakeUObject("GameplayTagsComponent /Game/Tags.Tags", {
            GetTagCount = function(_, tag) return tagCount end,
            ClearLocalTag = function(_, tag)
                if tagCount > 0 then tagCount = tagCount - 1 end
            end
        })
        local bpLib = Mock.MakeUObject("BPLib", {
            RemoveTagFromPlayerCharacter = function(_, pawn, tag)
                bpRemoveCalls = bpRemoveCalls + 1
            end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local combatMagic = Mock.MakeUObject("CombatMagicComponent /Game/CM.CM", {
            CastingTag = { TagName = "Status.Casting" },
            GameplayTagsComponent = tagsComp,
            CurrentSpellActor = nil,
            Server_CancelSpell = function() cancelCalls = cancelCalls + 1 end
        })
        local swordData = Mock.MakeUObject("HeldEquipmentData /Game/ITEM_Sword_Iron.ITEM_Sword_Iron", {
            AmmoType = 0
        })
        local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Eq.Eq", {
            GetHeldEquipmentDataRight = function() return swordData end
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            GetPlayerEquipmentComponent = function() return equipComp end
        })

        local hasTag, canQuery = CombatEngine.HasStuckCastingTag(combatMagic)
        T.AssertTrue(canQuery)
        T.AssertTrue(hasTag)

        -- Holding melee weapon with no active spell actor or mod cast state: guard must drain all 4 stacks without calling Server_CancelSpell
        local state = MakeState()
        state.HasMagicWeaponEquipped = false
        state._PrevHasMagicWeaponEquipped = false
        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, combatMagic, 10.0, nil, nil)
        T.AssertTrue(triggered)
        T.AssertEq(reason, "stuck-casting-tag-non-magic")
        T.AssertEq(tagCount, 0)
        T.AssertEq(cancelCalls, 0)
        T.AssertTrue(bpRemoveCalls >= 4)

        local stillHasTag, _ = CombatEngine.HasStuckCastingTag(combatMagic)
        T.AssertFalse(stillHasTag)
    end)

    T.Test("regression: DiscoverRuneItemAssets never overwrites real runes with ITEM_WateringCan_Rune or ITEM_Ammo_Arrows_rune_Fire", function()
        Mock.Reset()
        local realFire = Mock.MakeUObject("MagicAmmoData /Game/Items/ITEM_Rune_Fire.ITEM_Rune_Fire")
        local realWater = Mock.MakeUObject("MagicAmmoData /Game/Items/ITEM_Rune_Water.ITEM_Rune_Water")
        local fireArrow = Mock.MakeUObject("ItemData /Game/Items/ITEM_Ammo_Arrows_rune_Fire.ITEM_Ammo_Arrows_rune_Fire")
        local wateringCan = Mock.MakeUObject("ItemData /Game/Items/ITEM_WateringCan_Rune.ITEM_WateringCan_Rune")
        Mock.RegisterClassInstance("MagicAmmoData", realFire)
        Mock.RegisterClassInstance("MagicAmmoData", realWater)
        Mock.RegisterClassInstance("ItemData", fireArrow)
        Mock.RegisterClassInstance("ItemData", wateringCan)

        local state = MakeState()
        EquipmentRunes.DiscoverRuneItemAssets(state)
        T.AssertEq(state.RuneItemDataCache["fire"], realFire)
        T.AssertEq(state.RuneItemDataCache["water"], realWater)
    end)

    T.Test("regression: DamageModifierWeaponTypeStaff is treated as additive modifier (0.25 -> 1.25x, not 0.25x)", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local staffAttrClass = MakeUObj("Class /Script/Dominion.DamageModifierWeaponTypeStaff")
            local magicAttrClass = MakeUObj("Class /Script/Dominion.DamageMultiplierMagicAttribute")
            local allCombatClass = MakeUObj("Class /Script/Dominion.DamageMultiplierAllCombatStylesAttribute")
            local waterAttrClass = MakeUObj("Class /Script/Dominion.DamageTypeOutgoingWaterMultiplierAttribute")
            Mock.RegisterPath("/Script/Dominion.DamageModifierWeaponTypeStaff", staffAttrClass)
            Mock.RegisterPath("/Script/Dominion.DamageMultiplierMagicAttribute", magicAttrClass)
            Mock.RegisterPath("/Script/Dominion.DamageMultiplierAllCombatStylesAttribute", allCombatClass)
            Mock.RegisterPath("/Script/Dominion.DamageTypeOutgoingWaterMultiplierAttribute", waterAttrClass)

            local attrValues = { [1] = 0.25, [2] = 1.0, [3] = 1.0, [4] = 1.0 }
            local staffAttrObj = MakeUObj("DamageModifierWeaponTypeStaff /Game/AttrStaff.AttrStaff", {
                IsA = function(_, c) return c == staffAttrClass end
            })
            local magicAttrObj = MakeUObj("DamageMultiplierMagicAttribute /Game/AttrMagic.AttrMagic", {
                IsA = function(_, c) return c == magicAttrClass end
            })
            local allCombatObj = MakeUObj("DamageMultiplierAllCombatStylesAttribute /Game/AttrAll.AttrAll", {
                IsA = function(_, c) return c == allCombatClass end
            })
            local waterAttrObj = MakeUObj("DamageTypeOutgoingWaterMultiplierAttribute /Game/AttrWater.AttrWater", {
                IsA = function(_, c) return c == waterAttrClass end
            })
            local attrComp = MakeUObj("DominionAttributesComponent /Game/Attr.Attr", {
                FloatAttributes = MakeTArray({ staffAttrObj, magicAttrObj, allCombatObj, waterAttrObj }),
                AttributeValues = attrValues
            })
            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff_Water.ITEM_Staff_Water", {
                AmmoType = 5,
                Tier = 1,
                DamageMultiplier = 1.0
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                GetPlayerEquipmentComponent = function() return eqComp end,
                GetPlayerAttributesComponent = function() return attrComp end
            })
            local entry = { categoryTag = "Water" }
            local cfg = { EnableStaffDamageScaling = true, StaffBaselineTier = 1, StaffTierStep = 0.30 }

            -- +0.25 additive staff modifier -> 1.25x (previously treated as 0.25x, slashing damage by 75%)
            local mult, brk = ProgressionScaling.ComputeDamageMultiplier(cfg, nil, pawn, entry, nil)
            T.AssertNear(brk.staffAttr, 0.25, 1e-4)
            T.AssertNear(brk.attrMult, 1.25, 1e-4)
            T.AssertNear(mult, 1.25, 1e-4)

            -- 0.0 baseline -> 1.0x
            attrValues[1] = 0.0
            local multZero, brkZero = ProgressionScaling.ComputeDamageMultiplier(cfg, nil, pawn, entry, nil)
            T.AssertNear(brkZero.attrMult, 1.0, 1e-4)
            T.AssertNear(multZero, 1.0, 1e-4)

            -- -0.10 debuff -> 0.90x
            attrValues[1] = -0.10
            local multDebuff, brkDebuff = ProgressionScaling.ComputeDamageMultiplier(cfg, nil, pawn, entry, nil)
            T.AssertNear(brkDebuff.attrMult, 0.90, 1e-4)
            T.AssertNear(multDebuff, 0.90, 1e-4)

            -- Out-of-range corrupt read (-2.0) -> safe fallback 1.0x
            attrValues[1] = -2.0
            local multBad, brkBad = ProgressionScaling.ComputeDamageMultiplier(cfg, nil, pawn, entry, nil)
            T.AssertNear(brkBad.attrMult, 1.0, 1e-4)
            T.AssertNear(multBad, 1.0, 1e-4)
        end)
    end)

    T.Test("CombatEngine TriggerSpellEntryForPlayer covers custom timeline, direct montage, impactAoE, utility, and no-op fallback", function()
        Mock.Reset()
        local state = MakeState()
        local logs = {}
        local debugLog = function(m) logs[#logs + 1] = m end
        local cfg = { ConsumeRunesOnSwappedCasts = false }

        local animInst = Mock.MakeUObject("AnimInst", {
            Montage_Play = function() return 1.0 end,
            Montage_IsPlaying = function() return true end,
        })
        local mesh = Mock.MakeUObject("Mesh", { GetAnimInstance = function() return animInst end })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            Mesh = mesh,
            GetMesh = function() return mesh end,
            PlayAnimMontage = function() return 1.0 end,
        })
        local cm = Mock.MakeUObject("PlayerCombatMagicComponent /Game/CM.CM", {})
        local montageObj = Mock.MakeUObject("AnimMontage /Game/AM_Custom.AM_Custom", {})
        Mock.RegisterPath("/Game/AM_Custom.AM_Custom", montageObj)

        -- 1. Custom spell with timeline + suppressBaseSpell + impactAoEName
        local tlEntry = {
            shortName = "CustomTimelineSpell",
            isCustomSpell = true,
            hasTimeline = true,
            suppressBaseSpell = true,
            impactAoEName = "DA_Spell_AoE_Fire",
            timeline = { cues = { { t = 0.0, kind = "vfx", asset = "NS_Test" } } },
        }
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, tlEntry, debugLog, cm))

        -- 2. Custom spell with timeline that fails to start (missing timeline) -> returns false
        local badTlEntry = {
            shortName = "EmptyTimelineSpell",
            isCustomSpell = true,
            hasTimeline = true,
            suppressBaseSpell = true,
            timeline = nil,
        }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, badTlEntry, debugLog, cm))

        -- 3. Custom spell with direct montageObj + impactAoEName (no timeline, no bpLib)
        state.ActiveTimelines = {}
        local montageEntry = {
            shortName = "DirectMontageSpell",
            isCustomSpell = true,
            hasTimeline = false,
            suppressBaseSpell = true,
            montageObj = montageObj,
            montageName = "AM_Custom",
            customDef = { montage = "/Game/AM_Custom.AM_Custom" },
            impactAoEName = "DA_Spell_AoE_Fire",
        }
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, montageEntry, debugLog, cm))
        T.AssertTrue(#logs >= 1)

        -- 4. Nothing triggered (no spellObj, no suppressBaseSpell, no montageObj) -> returns false
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, { shortName = "Empty" }, debugLog, cm))

        -- 5. Special attack path with custom timeline + impactAoEName + isSpecialSpell cooldown
        local specialSpell = Mock.MakeUObject("DominionSpellData /Game/DA_Spec.DA_Spec", {})
        cm.CurrentSpecialCharge = 100.0
        cm.MaxSpecialCharge = 100.0
        cm.SpecialAttackSpell = specialSpell
        cm.TryTriggerSpecialAttack = function() return true end
        local bpLib = Mock.MakeUObject("BPLib", { TriggerModularAbilityForPlayer = function() end })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)
        local specialTlEntry = {
            shortName = "SpecialTimeline",
            spellObj = specialSpell,
            isSpecial = true,
            isSpecialSpell = true,
            isCustomSpell = true,
            hasTimeline = true,
            impactAoEName = "DA_Spell_AoE_Fire",
            timeline = { cues = { { t = 0.0, kind = "vfx", asset = "NS_Test" } } },
        }
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer(
            { ConsumeRunesOnSwappedCasts = false, UseSpecialAttackPath = true },
            state, pawn, specialTlEntry, debugLog, cm))

        -- 6. Directional spell routing: cycle guard, empty target, missing target, and valid target with debugLog
        state._DirectionalRouteDepth = 4
        local dirEntry = { shortName = "DirSpell", suppressBaseSpell = true, directionalSpells = { default = "DirectMontageSpell" } }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, dirEntry, debugLog, cm))
        state._DirectionalRouteDepth = 0

        local emptyDirEntry = { shortName = "EmptyDirSpell", suppressBaseSpell = true, directionalSpells = { default = "" } }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, emptyDirEntry, debugLog, cm))

        local missingDirEntry = { shortName = "MissingDirSpell", suppressBaseSpell = true, directionalSpells = { default = "NoSuchSpell" } }
        T.AssertFalse(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, missingDirEntry, debugLog, cm))

        state.SpellRegistry["directmontagespell"] = montageEntry
        state._LastTriggeredSpellPtr = nil
        T.AssertTrue(CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, dirEntry, debugLog, cm))
    end)

    T.Test("CombatEngine InstallVanillaCastDamageGuard and TickSpellDamageRestoreGuard cover debug logs and failure fallback", function()
        Mock.Reset()
        local origReg = _G.RegisterHook
        local logs = {}
        local debugLog = function(m) logs[#logs + 1] = m end

        -- 1. RegisterHook throws -> returns false and logs unavailable
        _G.RegisterHook = function() error("no hook") end
        local stFail = MakeState()
        T.AssertFalse(CombatEngine.InstallVanillaCastDamageGuardHook(stFail, debugLog))
        T.AssertContains(logs[#logs], "unavailable")

        -- 2. RegisterHook succeeds -> logs installed
        local capturedCb = nil
        _G.RegisterHook = function(_, cb) capturedCb = cb end
        local stOk = MakeState()
        T.AssertTrue(CombatEngine.InstallVanillaCastDamageGuardHook(stOk, debugLog))
        T.AssertContains(logs[#logs], "Installed vanilla cast damage guard hook")
        _G.RegisterHook = origReg

        -- 3. TickSpellDamageRestoreGuard within 150ms of BeginModSpellTrigger records actor; after 150ms restores
        local spellObj = Mock.MakeUObject("DominionSpellData /Game/DA_Fire.DA_Fire", {})
        local dmgMod = Mock.MakeUObject("SpellModule_Damage /Game/DA_Fire:Mod", {
            DamageAmount = 10.0,
            GetOuter = function() return spellObj end,
        })
        spellObj.Modules = { Modules = MakeTArray({ { Module = dmgMod } }) }
        SpellScanner.ClearSnapshots()
        SpellScanner.ApplySpellDamageMultiplier(spellObj, 2.0)

        local actor1 = Mock.MakeUObject("DominionSpellActor /Game/A1.A1", { GetAddress = function() return 901 end })
        local cm = Mock.MakeUObject("CM", { CurrentSpellActor = actor1 })
        CombatEngine.BeginModSpellTrigger(stOk, 50.0)
        local restored1 = CombatEngine.TickSpellDamageRestoreGuard(stOk, cm, 50.05, true, debugLog)
        T.AssertFalse(restored1)
        T.AssertTrue(CombatEngine.IsModSpellActor(stOk, actor1))

        local actor2 = Mock.MakeUObject("DominionSpellActor /Game/A2.A2", { GetAddress = function() return 902 end })
        cm.CurrentSpellActor = actor2
        local restored2, reason2 = CombatEngine.TickSpellDamageRestoreGuard(stOk, cm, 51.0, false, debugLog)
        T.AssertTrue(restored2)
        T.AssertEq(reason2, "vanilla-actor")
        T.AssertContains(logs[#logs], "Non-mod CurrentSpellActor detected")

        -- 4. Captured vanilla cast multicast hook restores modified spell damage with debugLog
        SpellScanner.ApplySpellDamageMultiplier(spellObj, 2.0)
        stOk._PendingModMulticastCount = 0
        capturedCb(cm)
        T.AssertContains(logs[#logs], "Vanilla cast detected")
        SpellScanner.ClearSnapshots()
    end)

    T.Test("CombatEngine EngageModifierAndRollMacro covers DetectActiveStartingSpell, SpellBelongsToCategory, locked and missing rules", function()
        Mock.Reset()
        WithUserdataMocks(function()
            local state = MakeState()
            local logs = {}
            local logFn = function(m) logs[#logs + 1] = m end
            local staffData = MakeUObj("HeldEquipmentData /Game/ITEM_Staff.ITEM_Staff", { AmmoType = 5 })
            local fireData = MakeUObj("MagicAmmoData /Game/ITEM_Rune_Fire.ITEM_Rune_Fire", { AmmoVfxElementValue = 2 })
            local fireAmmo = MakeUObj("Item /Game/FireAmmo.FireAmmo", { Count = 20, BP_GetMagicAmmoData = function() return fireData end })
            local loadout = MakeUObj("LoadoutComponent /Game/L.L", {
                GetEquipmentFromSlot = function(_, slot) return slot == 6 and fireAmmo or nil end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
                GetLoadout = function() return loadout end
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq.Eq", {
                GetHeldEquipmentDataRight = function() return staffData end
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                Controller = pc,
                PlayerEquipmentComponent = eqComp,
            })

            -- 1. CurrentSpellActor.Data is Water while equipped rune is Fire -> SpellBelongsToCategory returns false, clears LastChainedSpell
            local waterSpell = MakeUObj("DominionSpellData /Game/DA_Spell_Primary_Water_01.DA_Spell_Primary_Water_01", {})
            local cm = MakeUObj("PlayerCombatMagicComponent /Game/CM.CM", {
                CurrentSpellActor = MakeUObj("DominionSpellActor /Game/Actor.Actor", { Data = waterSpell }),
                LastChainedSpell = waterSpell,
            })
            state.SpellRegistry["da_spell_primary_water_01"] = { shortName = "DA_Spell_Primary_Water_01", categoryTag = "Water" }
            state.ParsedMacros = {} -- no matching rule -> hits "No matching rule" log branch
            CombatEngine.EngageModifierAndRollMacro({}, state, pawn, cm, logFn, logFn)
            T.AssertNil(cm.LastChainedSpell)
            T.AssertContains(logs[#logs], "No matching rule")

            -- 2. LastChainedSpell fallback (no CurrentSpellActor) with matching Fire spell + locked macro rule
            local fireSpell = MakeUObj("DominionSpellData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {})
            cm.CurrentSpellActor = nil
            cm.LastChainedSpell = fireSpell
            state.SpellRegistry["lockedfire"] = { shortName = "LockedFire", unlockedByDefault = false }
            state.ParsedMacros = {
                {
                    raw = "LockedFire@1",
                    weight = 1,
                    stages = {
                        {
                            elementLower = "fire",
                            steps = { { token = "LockedFire" } },
                        }
                    }
                }
            }
            CombatEngine.EngageModifierAndRollMacro({ EnforceSpellLevelRequirements = true }, state, pawn, cm, logFn, logFn)
            T.AssertContains(logs[#logs], "LockedFire@1")

            -- 3. EnforceCastingLockoutGuard refreshes live weapon info when equipInfo.checked is true
            CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, cm, 100.0, logFn, logFn)
            T.AssertTrue(state.HasMagicWeaponEquipped)
            T.AssertEq(state.LastKnownWeaponName, "ITEM_Staff")

            -- Non-magic weapon clears HasMagicWeaponEquipped
            local swordData = MakeUObj("HeldEquipmentData /Game/ITEM_Sword.ITEM_Sword", { AmmoType = 2 })
            eqComp.GetHeldEquipmentDataRight = function() return swordData end
            CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, cm, 101.0, logFn, logFn)
            T.AssertFalse(state.HasMagicWeaponEquipped)
        end)
    end)

    T.Test("regression: unarmed or non-magic weapon falls back to worn armor power level and ignores non-magic DamageMultiplier", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local headData = MakeUObj("WearableEquipmentData /Game/ITEM_Helm_T5.ITEM_Helm_T5", { PowerLevel = 5 })
            local bodyData = MakeUObj("WearableEquipmentData /Game/ITEM_Body_T5.ITEM_Body_T5", { PowerLevel = 5 })
            local legsData = MakeUObj("WearableEquipmentData /Game/ITEM_Legs_T5.ITEM_Legs_T5", { PowerLevel = 5 })
            local headItem = MakeUObj("WearableEquipment /Game/HeadItem", { ItemData = headData })
            local bodyItem = MakeUObj("WearableEquipment /Game/BodyItem", { ItemData = bodyData })
            local legsItem = MakeUObj("WearableEquipment /Game/LegsItem", { ItemData = legsData })

            local slots = { [0] = headItem, [1] = bodyItem, [2] = legsItem }
            local loadout = MakeUObj("LoadoutComponent /Game/Loadout", {
                GetEquipmentFromSlot = function(_, s) return slots[s] end,
                GetPowerLevel = function() return 2 end
            })
            local pc = MakeUObj("DominionPlayerController /Game/PC", {
                GetLoadout = function() return loadout end
            })

            -- Case 1: Holding a non-magic tool/unarmed item with DamageMultiplier = 0.25 -> MUST use Tier 5 armor (5.4x), NOT 0.25x!
            local toolData = MakeUObj("HeldEquipmentData /Game/ITEM_Torch.ITEM_Torch", {
                AmmoType = 0,
                DamageMultiplier = 0.25,
                PowerLevel = 1
            })
            local eqComp = MakeUObj("PlayerEquipmentComponent /Game/Eq", {
                GetHeldEquipmentDataRight = function() return toolData end
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn", {
                Controller = pc,
                GetPlayerEquipmentComponent = function() return eqComp end
            })

            local multTool, brkTool = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, { shortName = "WaterBlast" }, { dmgScale = "staff" })
            T.AssertNear(multTool, 5.4, 0.001)
            T.AssertNear(brkTool.weaponMult, 1.0, 0.001)
            T.AssertEq(brkTool.tierSource, "equipmentPowerLevel")

            -- Case 2: Holding a Tier 5 Sword (DamageMultiplier = 5.4, non-magic) -> MUST NOT double-multiply (5.4 * 5.4); uses armor 5.4x!
            local swordData = MakeUObj("HeldEquipmentData /Game/ITEM_Sword_T5.ITEM_Sword_T5", {
                AmmoType = 2,
                DamageMultiplier = 5.4,
                PowerLevel = 5
            })
            eqComp.GetHeldEquipmentDataRight = function() return swordData end
            local multSword, brkSword = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, { shortName = "WaterBlast" }, { dmgScale = "staff" })
            T.AssertNear(multSword, 5.4, 0.001)
            T.AssertNear(brkSword.weaponMult, 1.0, 0.001)

            -- Case 3: Empty Loadout slots, falls back to PlayerEquipmentComponent.Current*Wearable (PowerLevel = 4 -> 4.1x)
            slots = {}
            loadout.GetPowerLevel = function() return 0 end
            eqComp.GetHeldEquipmentDataRight = function() return nil end
            eqComp.CurrentHeadWearable = MakeUObj("WearableEquipmentData /Game/Helm_T4", { PowerLevel = 4 })
            eqComp.CurrentBodyWearable = MakeUObj("WearableEquipmentData /Game/Body_T4", { PowerLevel = 4 })
            local multWearable, brkWearable = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, { shortName = "WaterBlast" }, { dmgScale = "staff" })
            T.AssertNear(multWearable, 4.1, 0.001)
            T.AssertEq(brkWearable.tierSource, "equipmentPowerLevel")

            -- Case 4: Truly naked & unarmed (no armor, no weapon) -> NoStaffDamageMultiplier (0.50x)
            eqComp.CurrentHeadWearable = nil
            eqComp.CurrentBodyWearable = nil
            local multNaked, brkNaked = ProgressionScaling.ComputeDamageMultiplier({}, pc, pawn, { shortName = "WaterBlast" }, { dmgScale = "staff" })
            T.AssertNear(multNaked, 0.50, 0.001)
            T.AssertEq(brkNaked.tierSource, "unarmedFallback")
        end)
    end)

    T.Test("GetLastChainedAbility and SetLastChainedAbility support both Luminance LastChainedAbility and legacy LastChainedSpell", function()
        Mock.Reset()
        local fire1 = Mock.MakeUObject("ModularAbilityData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")
        local fire2 = Mock.MakeUObject("ModularAbilityData /Game/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02")

        -- Nil / invalid component safety
        T.AssertNil(CombatEngine.GetLastChainedAbility(nil))
        CombatEngine.SetLastChainedAbility(nil, fire1)

        -- Luminance UPlayerModularAbilityComponent (LastChainedAbility)
        local lumComp = Mock.MakeUObject("PlayerModularAbilityComponent", { LastChainedAbility = fire2 })
        T.AssertEq(CombatEngine.GetLastChainedAbility(lumComp), fire2)
        CombatEngine.SetLastChainedAbility(lumComp, nil)
        T.AssertNil(lumComp.LastChainedAbility)
        T.AssertNil(CombatEngine.GetLastChainedAbility(lumComp))
        CombatEngine.SetLastChainedAbility(lumComp, fire1)
        T.AssertEq(lumComp.LastChainedAbility, fire1)

        -- Pre-Luminance UPlayerMagicComponent (LastChainedSpell)
        local legacyComp = Mock.MakeUObject("PlayerMagicComponent", { LastChainedSpell = fire2 })
        T.AssertEq(CombatEngine.GetLastChainedAbility(legacyComp), fire2)
        CombatEngine.SetLastChainedAbility(legacyComp, nil)
        T.AssertNil(legacyComp.LastChainedSpell)
        T.AssertNil(CombatEngine.GetLastChainedAbility(legacyComp))
    end)
end)
