local T = require("test_harness")
local Mock = require("ue4ss_mock")
local WeaponProxyProbe = require("weapon_proxy_probe")
local SpellScanner = require("spell_scanner")

local function SetupClassesAndGameInstance()
    local dataCls = Mock.MakeUObject("Class /Script/Dominion.HeldEquipmentData")
    local itemCls = Mock.MakeUObject("Class /Script/Dominion.HeldEquipmentItem")
    local gi = Mock.MakeUObject("DominionGameInstance /Engine/Transient.GameInstance_0")
    local skillMagic = Mock.MakeUObject("SkillData /Game/Gameplay/Character/Player/Skills/SKILL_Magic.SKILL_Magic")

    Mock.RegisterPath("/Script/Dominion.HeldEquipmentData", dataCls)
    Mock.RegisterPath("/Script/Dominion.HeldEquipmentItem", itemCls)
    Mock.RegisterPath("/Game/Gameplay/Character/Player/Skills/SKILL_Magic.SKILL_Magic", skillMagic)
    Mock.RegisterClassInstance("GameInstance", gi)

    _G.StaticConstructObject = function(cls, outer)
        if cls == dataCls then
            return Mock.MakeUObject("HeldEquipmentData /Engine/Transient.ProxyData_1", {
                PowerLevel = 0,
                Tier = 0,
                DamageMultiplier = 1.0,
                AdditionalDamageMultiplier = 0.0,
                bLosesDurabilityOnAttack = true,
                bLosesDurabilityOnDamageReceived = true,
                bDestroyWhenBroken = true,
                bDropOnDeath = true,
                bIsAWeapon = false
            })
        elseif cls == itemCls then
            local obj = Mock.MakeUObject("HeldEquipmentItem /Engine/Transient.ProxyItem_1", {
                ItemData = nil,
                Count = 0,
                Durability = 0
            })
            obj.SetItemData = function(self, d) self.ItemData = d end
            obj.GetHeldEquipmentData = function(self) return self.ItemData end
            obj.GetPowerLevel = function(self) return self.ItemData and self.ItemData.PowerLevel or 0 end
            return obj
        end
        return nil
    end

    return dataCls, itemCls, gi, skillMagic
end

T.Suite("WeaponProxyProbe - Phase 0 Diagnostic Probe", function()
    T.Test("Toggle constructs proxy with safe durability flags and restores scaled spell damage", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()
        SetupClassesAndGameInstance()

        local dmgMod = Mock.MakeUObject("SpellModule_Damage /Game/Spells/DA_Spell_Primary_Fire_01.SpellModule_Damage_0", {
            DamageAmount = 6.0
        })
        local modList = { { Module = dmgMod } }
        local modulesArr = {
            ForEach = function(_, cb)
                for idx, entry in ipairs(modList) do
                    cb(idx, { get = function() return entry end })
                end
            end
        }
        local spellObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {
            Modules = { Modules = modulesArr }
        })
        SpellScanner.ApplySpellDamageMultiplier(spellObj, 5.4)
        T.AssertNear(dmgMod.DamageAmount, 32.4, 0.01)

        local state = {}
        local logs = {}
        local logFn = function(m) logs[#logs + 1] = m end

        local enabled = WeaponProxyProbe.Toggle(state, nil, nil, logFn, 25.0)
        T.AssertTrue(enabled)
        T.AssertTrue(state._WeaponProxyProbeActive)
        T.AssertNear(dmgMod.DamageAmount, 6.0, 0.01)
        T.AssertNotNil(state._WeaponProxyProbe)
        T.AssertNear(state._WeaponProxyProbe.dataObj.DamageMultiplier, 25.0, 0.001)
        T.AssertFalse(state._WeaponProxyProbe.dataObj.bLosesDurabilityOnAttack)
        T.AssertFalse(state._WeaponProxyProbe.dataObj.bDestroyWhenBroken)
        T.AssertEq(state._WeaponProxyProbe.itemObj.ItemData, state._WeaponProxyProbe.dataObj)

        -- Re-calling EnsureProxy reuses the same objects and updates multiplier
        local reused = WeaponProxyProbe.EnsureProxy(state, nil, nil, 12.5, logFn)
        T.AssertEq(reused.itemObj, state._WeaponProxyProbe.itemObj)
        T.AssertNear(reused.dataObj.DamageMultiplier, 12.5, 0.001)

        -- Toggle off cleanly
        local stillEnabled = WeaponProxyProbe.Toggle(state, nil, nil, logFn)
        T.AssertFalse(stillEnabled)
        T.AssertFalse(state._WeaponProxyProbeActive)
    end)

    T.Test("Tick attaches proxy ONLY to MOD actors and leaves VANILLA actors untouched", function()
        Mock.Reset()
        SetupClassesAndGameInstance()

        local state = {}
        local logs = {}
        local logFn = function(m) logs[#logs + 1] = m end
        WeaponProxyProbe.Toggle(state, nil, nil, logFn, 25.0)

        local vanillaEquipData = Mock.MakeUObject("HeldEquipmentData /Game/ITEM_Staff_Splitbark.ITEM_Staff_Splitbark", {
            DamageMultiplier = 5.4
        })
        local vanillaEquip = Mock.MakeUObject("HeldEquipmentItem /Game/HeldEquipmentItem_1", {
            ItemData = vanillaEquipData,
            GetHeldEquipmentData = function(self) return self.ItemData end
        })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")

        -- Vanilla actor (no recent mod trigger)
        local vanillaActor = Mock.MakeUObject("DominionSpellActor /Game/DominionSpellActor_100", {
            Data = spellData,
            SpellCastingEquipment = vanillaEquip,
            GetAddress = function() return 100 end
        })
        local combatMagic = Mock.MakeUObject("PlayerCombatMagicComponent /Game/CM", {
            CurrentSpellActor = vanillaActor
        })

        local attachedVanilla = WeaponProxyProbe.Tick(state, nil, nil, combatMagic, 100.0, logFn)
        T.AssertFalse(attachedVanilla)
        T.AssertEq(vanillaActor.SpellCastingEquipment, vanillaEquip)

        -- Mod actor (within 0.35s of _PendingModMulticastAt)
        local modActor = Mock.MakeUObject("DominionSpellActor /Game/DominionSpellActor_200", {
            Data = spellData,
            SpellCastingEquipment = nil,
            GetAddress = function() return 200 end
        })
        combatMagic.CurrentSpellActor = modActor
        state._PendingModMulticastAt = 100.1

        local attachedMod = WeaponProxyProbe.Tick(state, nil, nil, combatMagic, 100.2, logFn)
        T.AssertTrue(attachedMod)
        T.AssertEq(modActor.SpellCastingEquipment, state._WeaponProxyProbe.itemObj)

        -- Second tick on same actor is a no-op (deduplicated)
        local attachedAgain = WeaponProxyProbe.Tick(state, nil, nil, combatMagic, 100.25, logFn)
        T.AssertFalse(attachedAgain)
    end)

    T.Test("InstallSpawnHook catches newly constructed MOD DominionSpellActor immediately", function()
        Mock.Reset()
        SetupClassesAndGameInstance()

        local capturedCb = nil
        _G.NotifyOnNewObject = function(clsPath, cb)
            if clsPath == "/Script/Dominion.DominionSpellActor" then
                capturedCb = cb
            end
        end

        local state = {}
        local logs = {}
        local logFn = function(m) logs[#logs + 1] = m end
        T.AssertTrue(WeaponProxyProbe.InstallSpawnHook(state, logFn))
        T.AssertNotNil(capturedCb)

        WeaponProxyProbe.Toggle(state, nil, nil, logFn, 25.0)
        state._PendingModMulticastAt = os.clock()

        local spawnedActor = Mock.MakeUObject("DominionSpellActor /Game/DominionSpellActor_300", {
            SpellCastingEquipment = nil,
            GetAddress = function() return 300 end
        })
        capturedCb(spawnedActor)
        T.AssertEq(spawnedActor.SpellCastingEquipment, state._WeaponProxyProbe.itemObj)
    end)

    T.Test("Gracefully handles missing StaticConstructObject without crashing", function()
        Mock.Reset()
        _G.StaticConstructObject = nil
        local state = {}
        local logs = {}
        local enabled = WeaponProxyProbe.Toggle(state, nil, nil, function(m) logs[#logs + 1] = m end)
        T.AssertTrue(enabled)
        T.AssertNil(state._WeaponProxyProbe)
        T.AssertContains(table.concat(logs, "\n"), "StaticConstructObject")
    end)
end)
