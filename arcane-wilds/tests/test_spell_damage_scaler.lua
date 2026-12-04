local T = require("test_harness")
local Mock = require("ue4ss_mock")
local SpellDamageScaler = require("spell_damage_scaler")

local function MakeActor(id, ownerPawn, spellData)
    return Mock.MakeUObject("DominionSpellActor /Game/Maps/World/L_World.L_World:PersistentLevel.DominionSpellActor_" .. tostring(id), {
        Owner = ownerPawn,
        Instigator = ownerPawn,
        Data = spellData,
        GetAddress = function() return id end
    })
end

local function MakeDamageModule(id, outerObj, initialDamage, classPrefix)
    local cls = classPrefix or "SpellModule_Damage"
    local full = cls .. " " .. (outerObj and outerObj:GetFullName() or "/Game/Spells/DA_Spell_Primary_Fire_01") .. "." .. cls .. "_" .. tostring(id)
    local modObj = Mock.MakeUObject(full, {
        DamageAmount = initialDamage,
        GetAddress = function() return 10000 + id end
    })
    modObj.GetOuter = function() return outerObj end
    return modObj
end

T.Suite("SpellDamageScaler - Per-Actor Damage Scaling & Multiplayer Isolation", function()
    T.Test("scales private per-actor USpellModule_Damage immediately without touching shared static SpellData", function()
        Mock.Reset()
        local state = {}
        local logs = {}
        local logFn = function(m) logs[#logs + 1] = m end

        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { GetAddress = function() return 50 end })
        local staticDmgMod = MakeDamageModule(0, spellData, 6.0)

        local queued = SpellDamageScaler.QueueModCast(state, pawnA, spellData, 5.4, { staffMult = 5.4, tierMult = 1.0, weaponMult = 5.4, isWand = false }, 10.0, logFn)
        T.AssertTrue(queued)

        -- Static asset module (Outer = DominionSpellData) MUST NEVER be touched
        local touchedStatic = SpellDamageScaler.OnNewSpellDamageModule(state, staticDmgMod, 10.01, logFn)
        T.AssertFalse(touchedStatic)
        T.AssertNear(staticDmgMod.DamageAmount, 6.0, 0.001)

        -- Spawned mod actor's private USpellModule_Damage subobject IS scaled to 6.0 * 5.4 = 32.4
        local modActor = MakeActor(200, pawnA, spellData)
        local runtimeDmgMod = MakeDamageModule(1, modActor, 6.0)
        local scaled = SpellDamageScaler.OnNewSpellDamageModule(state, runtimeDmgMod, 10.02, logFn)
        T.AssertTrue(scaled)
        T.AssertNear(runtimeDmgMod.DamageAmount, 32.4, 0.01)
        -- Shared static asset remains untouched at 6.0
        T.AssertNear(staticDmgMod.DamageAmount, 6.0, 0.001)

        -- Calling again on the same runtime module never double-scales
        local scaledAgain = SpellDamageScaler.OnNewSpellDamageModule(state, runtimeDmgMod, 10.03, logFn)
        T.AssertTrue(scaledAgain)
        T.AssertNear(runtimeDmgMod.DamageAmount, 32.4, 0.01)
    end)

    T.Test("defers scaling when DamageAmount is 0 at NewObject time and applies on ProcessPending after DuplicateObject copies 6.0", function()
        Mock.Reset()
        local deferredCallbacks = {}
        _G.ExecuteInGameThread = function(fn)
            deferredCallbacks[#deferredCallbacks + 1] = fn
        end

        local state = {}
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { GetAddress = function() return 50 end })

        SpellDamageScaler.QueueModCast(state, pawnA, spellData, 5.4, nil, 20.0)

        -- At NewObject time, DamageAmount is still 0.0 (not yet copied from template)
        local modActor = MakeActor(201, pawnA, spellData)
        local runtimeDmgMod = MakeDamageModule(2, modActor, 0.0)
        local handled = SpellDamageScaler.OnNewSpellDamageModule(state, runtimeDmgMod, 20.01)
        T.AssertTrue(handled)
        T.AssertNear(runtimeDmgMod.DamageAmount, 0.0, 0.001)
        T.AssertEq(#deferredCallbacks, 1)

        -- DuplicateObject finishes copying DamageAmount = 6.0 before Game Thread callback runs
        runtimeDmgMod.DamageAmount = 6.0
        deferredCallbacks[1]()
        T.AssertNear(runtimeDmgMod.DamageAmount, 32.4, 0.01)

        -- Subsequent ProcessPending is a no-op
        local extra = SpellDamageScaler.ProcessPending(state, 20.05)
        T.AssertEq(extra, 0)
        T.AssertNear(runtimeDmgMod.DamageAmount, 32.4, 0.01)
    end)

    T.Test("multiplayer isolation: remote player vanilla cast spawning simultaneously is NEVER scaled", function()
        Mock.Reset()
        local state = {}
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local pawnB = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerB", { GetAddress = function() return 2 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { GetAddress = function() return 50 end })

        SpellDamageScaler.QueueModCast(state, pawnA, spellData, 5.4, nil, 30.0)

        -- Player B casts a vanilla LMB 10ms later -> MUST NOT steal Player A's pending cast or get scaled
        local playerBActor = MakeActor(300, pawnB, spellData)
        local playerBDmg = MakeDamageModule(10, playerBActor, 6.0)
        local scaledB = SpellDamageScaler.OnNewSpellDamageModule(state, playerBDmg, 30.01)
        T.AssertFalse(scaledB)
        T.AssertNear(playerBDmg.DamageAmount, 6.0, 0.001)

        -- Player A's mod actor arrives 20ms later -> still gets Player A's 5.4x scale!
        local playerAActor = MakeActor(301, pawnA, spellData)
        local playerADmg = MakeDamageModule(11, playerAActor, 6.0)
        local scaledA = SpellDamageScaler.OnNewSpellDamageModule(state, playerADmg, 30.02)
        T.AssertTrue(scaledA)
        T.AssertNear(playerADmg.DamageAmount, 32.4, 0.01)
    end)

    T.Test("scales ALL damage modules on a multi-module AOE spell actor and ignores DamageTrigger", function()
        Mock.Reset()
        local state = {}
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local aoeSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Special_Fire_AOE.DA_Spell_Special_Fire_AOE", { GetAddress = function() return 60 end })

        SpellDamageScaler.QueueModCast(state, pawnA, aoeSpell, 6.0, nil, 40.0)

        local aoeActor = MakeActor(400, pawnA, aoeSpell)
        local directMod = MakeDamageModule(20, aoeActor, 10.0, "SpellModule_Damage")
        local aoeMod = MakeDamageModule(21, aoeActor, 15.0, "SpellModule_Damage")
        local triggerMod = MakeDamageModule(22, aoeActor, 5.0, "SpellModule_DamageTrigger")

        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, directMod, 40.01))
        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, aoeMod, 40.01))
        T.AssertFalse(SpellDamageScaler.OnNewSpellDamageModule(state, triggerMod, 40.01))

        T.AssertNear(directMod.DamageAmount, 60.0, 0.01)
        T.AssertNear(aoeMod.DamageAmount, 90.0, 0.01)
        T.AssertNear(triggerMod.DamageAmount, 5.0, 0.01)
    end)

    T.Test("InstallHooks registers NotifyOnNewObject on all 3 USpellModule_Damage classes and ClearState resets queues", function()
        Mock.Reset()
        local registeredPaths = {}
        local registeredCbs = {}
        _G.NotifyOnNewObject = function(path, cb)
            registeredPaths[#registeredPaths + 1] = path
            registeredCbs[path] = cb
        end

        local state = {}
        T.AssertTrue(SpellDamageScaler.InstallHooks(state))
        T.AssertEq(#registeredPaths, 3)
        T.AssertNotNil(registeredCbs["/Script/Dominion.SpellModule_Damage"])
        T.AssertNotNil(registeredCbs["/Script/Dominion.SpellModule_DamageByEquipment"])
        T.AssertNotNil(registeredCbs["/Script/Dominion.SpellModule_WandDamage"])

        -- Second call is idempotent
        T.AssertFalse(SpellDamageScaler.InstallHooks(state))

        -- ClearState empties pending queues
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { GetAddress = function() return 50 end })
        SpellDamageScaler.QueueModCast(state, pawnA, spellData, 5.4, nil, os.clock())
        SpellDamageScaler.ClearState(state)

        local actor = MakeActor(500, pawnA, spellData)
        local dmgMod = MakeDamageModule(30, actor, 6.0)
        registeredCbs["/Script/Dominion.SpellModule_Damage"](dmgMod)
        T.AssertNear(dmgMod.DamageAmount, 6.0, 0.001)
    end)
end)
