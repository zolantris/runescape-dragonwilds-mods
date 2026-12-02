-- Unit & regression tests for air_mobility.lua (Multi-Jump & Forward Air Surge)

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local AirMobility = require("air_mobility")
local ConfigManager = require("config_manager")

local function MakePawnAndPC(opts)
    opts = opts or {}
    local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove", {
        GravityScale = opts.gravityScale or 1.5,
    })
    local launchCalls = {}
    local impulseCalls = {}
    if opts.useImpulseFallback then
        mc.AddImpulse = function(_, vel, velChange)
            table.insert(impulseCalls, { vel = vel, velChange = velChange })
        end
    end

    local pawnFields = {
        JumpMaxCount = opts.jumpMaxCount or 2,
        CharacterMovement = mc,
    }
    if not opts.useImpulseFallback and not opts.noLaunchOrImpulse then
        pawnFields.LaunchCharacter = function(_, vel, xyO, zO)
            table.insert(launchCalls, { vel = vel, xyO = xyO, zO = zO })
        end
    end
    if opts.actorYaw ~= nil then
        pawnFields.GetActorRotation = function() return { Pitch = -45, Yaw = opts.actorYaw, Roll = 0 } end
    end
    if opts.actorForward ~= nil then
        pawnFields.GetActorForwardVector = function() return opts.actorForward end
    end

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Test.Player", pawnFields)

    local keysDown = opts.keysDown or {}
    local pcFields = {
        IsInputKeyDown = function(_, keyStruct)
            local name = keyStruct and keyStruct.KeyName
            if type(name) == "table" and name.ToString then name = name:ToString() end
            return keysDown[tostring(name or "")] == true
        end,
    }
    if opts.controlYaw ~= nil then
        pcFields.GetControlRotation = function() return { Pitch = -60, Yaw = opts.controlYaw, Roll = 0 } end
    end
    local pc = Mock.MakeUObject("DominionPlayerController /Game/Test.PC", pcFields)

    return pawn, pc, mc, launchCalls, impulseCalls, keysDown
end

T.Suite("AirMobility - Multi-Jump", function()
    T.Test("ApplyMultiJump raises JumpMaxCount and restores original value when disabled", function()
        Mock.Reset()
        local pawn = MakePawnAndPC({ jumpMaxCount = 2 })
        local state = {}
        local cfg = { EnableMultiJump = true, AirJumpMaxCount = 7 }

        T.AssertTrue(AirMobility.ApplyMultiJump(cfg, state, pawn))
        T.AssertEq(pawn.JumpMaxCount, 7)
        T.AssertEq(state._OrigJumpMaxCount, 2)

        -- Toggle off: must restore original native JumpMaxCount (2)
        cfg.EnableMultiJump = false
        T.AssertTrue(AirMobility.ApplyMultiJump(cfg, state, pawn))
        T.AssertEq(pawn.JumpMaxCount, 2)
        T.AssertNil(state._OrigJumpMaxCount)
    end)

    T.Test("ApplyMultiJump clamps AirJumpMaxCount to [1, 99]", function()
        Mock.Reset()
        local pawn = MakePawnAndPC({ jumpMaxCount = 1 })
        local state = {}

        AirMobility.ApplyMultiJump({ EnableMultiJump = true, AirJumpMaxCount = 500 }, state, pawn)
        T.AssertEq(pawn.JumpMaxCount, 99)

        AirMobility.ApplyMultiJump({ EnableMultiJump = true, AirJumpMaxCount = 0 }, state, pawn)
        T.AssertEq(pawn.JumpMaxCount, 1)
    end)

    T.Test("ApplyMultiJump snapshots new pawn on respawn", function()
        Mock.Reset()
        local pawn1 = MakePawnAndPC({ jumpMaxCount = 1 })
        local pawn2 = MakePawnAndPC({ jumpMaxCount = 2 })
        local state = {}
        local cfg = { EnableMultiJump = true, AirJumpMaxCount = 6 }

        AirMobility.ApplyMultiJump(cfg, state, pawn1)
        T.AssertEq(state._OrigJumpMaxCount, 1)
        T.AssertEq(pawn1.JumpMaxCount, 6)

        AirMobility.ApplyMultiJump(cfg, state, pawn2)
        T.AssertEq(state._OrigJumpMaxCount, 2)
        T.AssertEq(pawn2.JumpMaxCount, 6)
    end)
end)

T.Suite("AirMobility - Forward Direction & Air Surge", function()
    T.Test("ResolveForwardVector prefers control yaw, then actor yaw, then forward vector, then (1,0)", function()
        Mock.Reset()
        local pawn1, pc1 = MakePawnAndPC({ controlYaw = 90, actorYaw = 0 })
        local dx, dy = AirMobility.ResolveForwardVector(pc1, pawn1)
        T.AssertNear(dx, 0.0, 1e-5)
        T.AssertNear(dy, 1.0, 1e-5)

        local pawn2, pc2 = MakePawnAndPC({ actorYaw = 180 })
        dx, dy = AirMobility.ResolveForwardVector(pc2, pawn2)
        T.AssertNear(dx, -1.0, 1e-5)
        T.AssertNear(dy, 0.0, 1e-5)

        local pawn3, pc3 = MakePawnAndPC({ actorForward = { X = 3, Y = 4, Z = -10 } })
        dx, dy = AirMobility.ResolveForwardVector(pc3, pawn3)
        T.AssertNear(dx, 0.6, 1e-5)
        T.AssertNear(dy, 0.8, 1e-5)

        local pawn4, pc4 = MakePawnAndPC({})
        dx, dy = AirMobility.ResolveForwardVector(pc4, pawn4)
        T.AssertNear(dx, 1.0, 1e-5)
        T.AssertNear(dy, 0.0, 1e-5)
    end)

    T.Test("TriggerAirSurge launches horizontally without losing height and restores GravityScale after duration", function()
        Mock.Reset()
        local pawn, pc, mc, launches = MakePawnAndPC({ controlYaw = 0, gravityScale = 1.75 })
        local state = {}
        local cfg = {
            EnableAirSurge = true,
            AirSurgeSpeed = 1600.0,
            AirSurgeDuration = 0.25,
            AirSurgeCooldown = 0.35,
            AirSurgeUpwardBoost = 0.0,
        }
        local logs = {}

        local fired = AirMobility.TriggerAirSurge(10.0, cfg, state, pc, pawn, function(m) table.insert(logs, m) end)
        T.AssertTrue(fired)
        T.AssertEq(#launches, 1)
        T.AssertNear(launches[1].vel.X, 1600.0, 1e-3)
        T.AssertNear(launches[1].vel.Y, 0.0, 1e-3)
        T.AssertNear(launches[1].vel.Z, 0.0, 1e-3)
        T.AssertTrue(launches[1].xyO)
        T.AssertTrue(launches[1].zO)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        T.AssertTrue(#logs == 1)

        -- Cooldown blocks immediate re-trigger
        T.AssertFalse(AirMobility.TriggerAirSurge(10.1, cfg, state, pc, pawn))

        -- Mid-surge: gravity stays 0
        T.AssertFalse(AirMobility.UpdateActiveSurge(10.15, state, pawn))
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)

        -- After duration: gravity restores to 1.75
        T.AssertTrue(AirMobility.UpdateActiveSurge(10.26, state, pawn))
        T.AssertNear(mc.GravityScale, 1.75, 1e-6)
    end)

    T.Test("TriggerAirSurge falls back to CharacterMovement:AddImpulse when LaunchCharacter is absent", function()
        Mock.Reset()
        local pawn, pc, _, _, impulses = MakePawnAndPC({ controlYaw = 0, useImpulseFallback = true })
        local state = {}
        local cfg = { EnableAirSurge = true, AirSurgeSpeed = 1200.0, AirSurgeDuration = 0.0, AirSurgeCooldown = 0.2 }

        T.AssertTrue(AirMobility.TriggerAirSurge(5.0, cfg, state, pc, pawn))
        T.AssertEq(#impulses, 1)
        T.AssertNear(impulses[1].vel.X, 1200.0, 1e-3)
        T.AssertTrue(impulses[1].velChange)
    end)

    T.Test("Tick triggers AirSurge on rising edge of B key only and Reset restores both GravityScale and JumpMaxCount", function()
        Mock.Reset()
        local pawn, pc, mc, launches, _, keysDown = MakePawnAndPC({
            controlYaw = 0,
            jumpMaxCount = 1,
            gravityScale = 1.25,
            keysDown = { B = true },
        })
        local state = {}
        local cfg = {
            EnableMultiJump = true,
            AirJumpMaxCount = 5,
            EnableAirSurge = true,
            AirSurgeKey = "B",
            AirSurgeSpeed = 1400.0,
            AirSurgeDuration = 0.25,
            AirSurgeCooldown = 0.35,
            AirSurgeUpwardBoost = 0.0,
        }

        -- First tick with B held -> fires once
        T.AssertTrue(AirMobility.Tick(1.0, cfg, state, pc, pawn))
        T.AssertEq(#launches, 1)
        T.AssertEq(pawn.JumpMaxCount, 5)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)

        -- Second tick with B still held after cooldown -> does NOT re-fire
        T.AssertFalse(AirMobility.Tick(2.0, cfg, state, pc, pawn))
        T.AssertEq(#launches, 1)
        T.AssertNear(mc.GravityScale, 1.25, 1e-6)

        -- Release B, then press again -> fires a second time
        keysDown.B = false
        T.AssertFalse(AirMobility.Tick(2.1, cfg, state, pc, pawn))
        keysDown.B = true
        T.AssertTrue(AirMobility.Tick(2.2, cfg, state, pc, pawn))
        T.AssertEq(#launches, 2)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)

        -- Reset restores both GravityScale and JumpMaxCount
        AirMobility.Reset(state, pawn)
        T.AssertNear(mc.GravityScale, 1.25, 1e-6)
        T.AssertEq(pawn.JumpMaxCount, 1)
        T.AssertFalse(state._AirSurgeKeyHeld)
    end)

    T.Test("ConfigManager defaults include air mobility keys", function()
        local cfg = ConfigManager.CreateDefaultConfig()
        T.AssertTrue(cfg.EnableMultiJump)
        T.AssertEq(cfg.AirJumpMaxCount, 5)
        T.AssertTrue(cfg.EnableAirSurge)
        T.AssertEq(cfg.AirSurgeKey, "B")
        T.AssertNear(cfg.AirSurgeSpeed, 1400.0, 1e-6)
        T.AssertNear(cfg.AirSurgeDuration, 0.25, 1e-6)
        T.AssertNear(cfg.AirSurgeCooldown, 0.35, 1e-6)
        T.AssertNear(cfg.AirSurgeUpwardBoost, 0.0, 1e-6)
    end)
end)
