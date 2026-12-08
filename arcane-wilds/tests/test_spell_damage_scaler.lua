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

    T.Test("scales hold-to-auto-attack cast even when SpellModule_Chaining advances to next step (Fire_01 -> Fire_02)", function()
        Mock.Reset()
        local state = {}
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 1 end })
        local fire01 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", { GetAddress = function() return 51 end })
        local fire02 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_02.DA_Spell_Primary_Fire_02", { GetAddress = function() return 52 end })

        -- Mod queued Fire_01, but engine SpellModule_Chaining spawned Fire_02 for the same player pawn
        SpellDamageScaler.QueueModCast(state, pawnA, fire01, 6.75, nil, 50.0)
        local chainedActor = MakeActor(600, pawnA, fire02)
        local dmgMod = MakeDamageModule(40, chainedActor, 7.0)

        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, dmgMod, 50.02))
        T.AssertNear(dmgMod.DamageAmount, 47.25, 0.01)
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
        T.AssertEq(#registeredPaths, 5)
        T.AssertNotNil(registeredCbs["/Script/Dominion.AbilityModule_Damage"])
        T.AssertNotNil(registeredCbs["/Script/Dominion.AbilityModule_DamageByEquipment"])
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

    T.Test("handles Instigator owner fallback, nested outer actors, cache pruning, and debug breakdown logging", function()
        Mock.Reset()
        local state = {}
        local pawnA = Mock.MakeUObject("BP_PlayerCharacter_C /Game/World.PlayerA", { GetAddress = function() return 101 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01", { GetAddress = function() return 201 end })

        -- Actor with Instigator instead of Owner
        local actor = Mock.MakeUObject("DominionSpellActor /Game/World.DominionSpellActor_700", {
            Instigator = pawnA,
            Data = spellData,
            GetAddress = function() return 700 end,
        })
        -- Nested outer: dmgMod -> subOuter -> actor
        local subOuter = Mock.MakeUObject("SpellModuleContainer /Game/World.DominionSpellActor_700.Container", {
            GetOuter = function() return actor end,
        })
        local dmgMod = Mock.MakeUObject("SpellModule_Damage /Game/World.DominionSpellActor_700.SpellModule_Damage_71", {
            DamageAmount = 10.0,
            GetOuter = function() return subOuter end,
            GetAddress = function() return 71 end,
        })

        -- Non-actor outer chain returns false cleanly
        local orphanOuter = Mock.MakeUObject("SomeOtherObj /Game/World.Other", {})
        local orphanMod = Mock.MakeUObject("SpellModule_Damage /Game/World.Other.SpellModule_Damage_99", {
            DamageAmount = 10.0,
            GetOuter = function() return orphanOuter end,
            GetAddress = function() return 99 end,
        })

        local logs = {}
        local debugLog = function(msg) logs[#logs + 1] = msg end
        local breakdown = { staffMult = 1.5, tierMult = 1.2, weaponMult = 1.0, isWand = false }

        -- Pre-populate an expired cache entry to exercise PruneOldEntries
        state._ScaledActorDamageModules = { ["stale_key"] = 1.0 }
        T.AssertTrue(SpellDamageScaler.QueueModCast(state, pawnA, spellData, 2.0, breakdown, 100.0, debugLog))
        T.AssertNil(state._ScaledActorDamageModules["stale_key"])

        -- Orphan module is ignored
        T.AssertFalse(SpellDamageScaler.OnNewSpellDamageModule(state, orphanMod, 100.01, debugLog))
        T.AssertNear(orphanMod.DamageAmount, 10.0, 0.001)

        -- Nested module on Instigator-owned actor scales and logs breakdown
        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, dmgMod, 100.02, debugLog))
        T.AssertNear(dmgMod.DamageAmount, 20.0, 0.001)
        T.AssertTrue(#logs >= 1)
        T.AssertContains(logs[#logs], "staff=1.50x")
    end)

    T.Test("prunes expired pending casts, handles ObjKey fallback, deep outer chain, deferred retry, read-only drop, and InstallHooks failure", function()
        Mock.Reset()
        local state = {}
        local pawnA = Mock.MakeUObject("DominionPlayerCharacter_A", {}) -- no GetAddress -> tostring fallback
        local pawnB = Mock.MakeUObject("DominionPlayerCharacter_B", { GetAddress = function() return 200 end })
        local spellData = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01", {})

        -- 1. Queue two casts: one expired, one still valid, then queue a third to exercise PruneOldEntries
        T.AssertTrue(SpellDamageScaler.QueueModCast(state, pawnA, spellData, 1.5, nil, 10.0))
        T.AssertTrue(SpellDamageScaler.QueueModCast(state, pawnA, spellData, 2.0, nil, 15.0))
        T.AssertTrue(SpellDamageScaler.QueueModCast(state, pawnA, spellData, 2.5, nil, 15.2))
        T.AssertEq(#state._PendingModDamageCasts, 2)

        -- 2. Outer chain > 4 levels deep without DominionSpellActor returns false
        local o4 = Mock.MakeUObject("DeepOuter4", {})
        local o3 = Mock.MakeUObject("DeepOuter3", { GetOuter = function() return o4 end })
        local o2 = Mock.MakeUObject("DeepOuter2", { GetOuter = function() return o3 end })
        local o1 = Mock.MakeUObject("DeepOuter1", { GetOuter = function() return o2 end })
        local deepMod = Mock.MakeUObject("SpellModule_Damage /Game/Maps/Level.DeepOuter1:SpellModule_Damage_1", {
            DamageAmount = 10.0,
            GetOuter = function() return o1 end,
        })
        T.AssertFalse(SpellDamageScaler.OnNewSpellDamageModule(state, deepMod, 15.25))

        -- 3. Deferred module that stays at DamageAmount=0 remains queued in ProcessPending
        local actorA = Mock.MakeUObject("DominionSpellActor /Game/Maps/Level.DominionSpellActor_A", {
            Owner = pawnA,
            Data = spellData,
            GetAddress = function() return 300 end,
        })
        local deferMod = Mock.MakeUObject("SpellModule_Damage /Game/Maps/Level.DominionSpellActor_A:SpellModule_Damage_0", {
            DamageAmount = 0.0,
            GetOuter = function() return actorA end,
            GetAddress = function() return 301 end,
        })
        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, deferMod, 15.26))
        T.AssertEq(SpellDamageScaler.ProcessPending(state, 15.30), 0)
        T.AssertEq(#state._PendingRuntimeDamageModules, 1)

        -- 4. If actor.Owner switches to another player before ProcessPending, TryScaleRuntimeDamageModule drops it
        actorA.Owner = pawnB
        deferMod.DamageAmount = 10.0
        T.AssertEq(SpellDamageScaler.ProcessPending(state, 15.35), 0)
        T.AssertNear(deferMod.DamageAmount, 10.0, 0.001)
        T.AssertEq(#state._PendingRuntimeDamageModules, 0)

        -- 5. Invalidated module in pending queue is dropped cleanly
        local invalidMod = Mock.MakeUObject("SpellModule_Damage /Game/Maps/Level.DominionSpellActor_A:SpellModule_Damage_2", {
            DamageAmount = 0.0,
            GetOuter = function() return actorA end,
        })
        actorA.Owner = pawnA
        T.AssertTrue(SpellDamageScaler.OnNewSpellDamageModule(state, invalidMod, 15.36))
        invalidMod._valid = false
        T.AssertEq(SpellDamageScaler.ProcessPending(state, 15.40), 0)
        T.AssertEq(#state._PendingRuntimeDamageModules, 0)

        -- 6. Read-only DamageAmount write failure returns "drop" -> OnNewSpellDamageModule returns false
        local roMod = Mock.MakeUObject("SpellModule_Damage /Game/Maps/Level.DominionSpellActor_A:SpellModule_Damage_RO", {
            GetOuter = function() return actorA end,
            GetAddress = function() return 305 end,
        })
        setmetatable(roMod, {
            __index = function(_, k) if k == "DamageAmount" then return 12.0 end end,
            __newindex = function() error("read-only property") end,
        })
        T.AssertFalse(SpellDamageScaler.OnNewSpellDamageModule(state, roMod, 15.41))

        -- 7. InstallHooks returns false when NotifyOnNewObject always throws
        local origNotify = _G.NotifyOnNewObject
        _G.NotifyOnNewObject = function() error("hook registration failed") end
        local hookState = {}
        local ok = SpellDamageScaler.InstallHooks(hookState)
        _G.NotifyOnNewObject = origNotify
        T.AssertFalse(ok)
    end)
end)
