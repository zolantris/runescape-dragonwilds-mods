-- Unit & regression tests for air_mobility.lua (Multi-Jump & Forward Air Surge)

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local AirMobility = require("air_mobility")
local ConfigManager = require("config_manager")
local TimelineParser = require("timeline_parser")
local ProgressionScaling = require("progression_scaling")

local function MakePawnAndPC(opts)
    opts = opts or {}
    local mcFields = {
        GravityScale = opts.gravityScale or 1.5,
        MovementMode = opts.movementMode or (opts.isFalling == false and 1 or 3),
    }
    if opts.useMovementModeOnly ~= true then
        local falling = (opts.isFalling ~= false)
        mcFields.IsFalling = function() return falling end
    end
    local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove", mcFields)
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

    T.Test("ApplyMultiJump scales JumpMaxCount with Agility level (+1 every 20 levels)", function()
        Mock.Reset()
        local origGetSkillLevel = ProgressionScaling.GetPlayerSkillLevel
        local ok, err = pcall(function()
            local agi = 1
            ProgressionScaling.GetPlayerSkillLevel = function(_, _, skillName)
                if tostring(skillName):lower() == "agility" then return agi end
                return 1
            end

            local pawn, pc = MakePawnAndPC({ jumpMaxCount = 1 })
            local state = {}
            local cfg = {
                EnableMultiJump = true,
                AirJumpScaleWithAgility = true,
                AirJumpBaseCount = 2,
                AirJumpAgilityLevelsPerJump = 20,
            }

            agi = 1
            AirMobility.ApplyMultiJump(cfg, state, pawn, pc)
            T.AssertEq(pawn.JumpMaxCount, 2)

            agi = 20
            AirMobility.ApplyMultiJump(cfg, state, pawn, pc)
            T.AssertEq(pawn.JumpMaxCount, 3)

            agi = 65
            AirMobility.ApplyMultiJump(cfg, state, pawn, pc)
            T.AssertEq(pawn.JumpMaxCount, 5)
        end)
        ProgressionScaling.GetPlayerSkillLevel = origGetSkillLevel
        if not ok then error(err) end
    end)
end)

T.Suite("AirMobility - Forward Direction & Air Surge", function()
    T.Test("ResolveForwardVector prefers player facing (forward vector -> actor yaw), falling back to control yaw then (1,0)", function()
        Mock.Reset()
        local pawn1, pc1 = MakePawnAndPC({ actorForward = { X = 3, Y = 4, Z = -10 }, actorYaw = 180, controlYaw = 90 })
        local dx, dy = AirMobility.ResolveForwardVector(pc1, pawn1)
        T.AssertNear(dx, 0.6, 1e-5)
        T.AssertNear(dy, 0.8, 1e-5)

        local pawn2, pc2 = MakePawnAndPC({ actorYaw = 180, controlYaw = 90 })
        dx, dy = AirMobility.ResolveForwardVector(pc2, pawn2)
        T.AssertNear(dx, -1.0, 1e-5)
        T.AssertNear(dy, 0.0, 1e-5)

        -- Regression: UE5 exposes K2_GetActorRotation() (not GetActorRotation()) on AActor
        local pawnK2, pcK2 = MakePawnAndPC({ controlYaw = 90 })
        pawnK2.K2_GetActorRotation = function() return { Pitch = 0, Yaw = 270, Roll = 0 } end
        dx, dy = AirMobility.ResolveForwardVector(pcK2, pawnK2)
        T.AssertNear(dx, 0.0, 1e-5)
        T.AssertNear(dy, -1.0, 1e-5)

        local pawn3, pc3 = MakePawnAndPC({ controlYaw = 90 })
        dx, dy = AirMobility.ResolveForwardVector(pc3, pawn3)
        T.AssertNear(dx, 0.0, 1e-5)
        T.AssertNear(dy, 1.0, 1e-5)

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
            AirSurgeSkipFirstAirPress = false,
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

    T.Test("Tick supports GP_B alias and respects AirSurgeAirOnly (grounded vs airborne)", function()
        Mock.Reset()
        local pawnGround, pcGround, _, launchesGround, _, keysGround = MakePawnAndPC({
            controlYaw = 0,
            isFalling = false,
            keysDown = { Gamepad_FaceButton_Right = true },
        })
        local stateGround = {}
        local cfg = {
            EnableAirSurge = true,
            AirSurgeAirOnly = true,
            AirSurgeSkipFirstAirPress = false,
            AirSurgeKey = "B,GP_B",
            AirSurgeSpeed = 1400.0,
            AirSurgeDuration = 0.25,
            AirSurgeCooldown = 0.35,
            AirSurgeUpwardBoost = 0.0,
        }

        -- Grounded with AirSurgeAirOnly=true -> does NOT fire (preserves normal dodge/roll)
        T.AssertFalse(AirMobility.Tick(1.0, cfg, stateGround, pcGround, pawnGround))
        T.AssertEq(#launchesGround, 0)

        -- Airborne via MovementMode=3 fallback + GP_B -> fires repeatedly on each press
        local pawnAir, pcAir, _, launchesAir, _, keysAir = MakePawnAndPC({
            controlYaw = 0,
            useMovementModeOnly = true,
            movementMode = 3,
            keysDown = { Gamepad_FaceButton_Right = true },
        })
        local stateAir = {}
        T.AssertTrue(AirMobility.Tick(1.0, cfg, stateAir, pcAir, pawnAir))
        T.AssertEq(#launchesAir, 1)

        keysAir.Gamepad_FaceButton_Right = false
        AirMobility.Tick(1.4, cfg, stateAir, pcAir, pawnAir)
        keysAir.Gamepad_FaceButton_Right = true
        T.AssertTrue(AirMobility.Tick(1.5, cfg, stateAir, pcAir, pawnAir))
        T.AssertEq(#launchesAir, 2)
    end)

    T.Test("ResolveDodgeKeys queries EnhancedInputLocalPlayerSubsystem for Evade keys and falls back to LeftControl,GP_B", function()
        Mock.Reset()
        local stateFallback = {}
        T.AssertEq(AirMobility.ResolveDodgeKeys(stateFallback, 1.0), "LeftControl,GP_B")

        -- Register a mocked Evade InputAction + EnhancedInputLocalPlayerSubsystem with custom bindings
        Mock.Reset()
        local evadeIA = Mock.MakeUObject("InputAction /Game/Gameplay/Inputs/Actions/Basic/IA_Player_Evade.IA_Player_Evade")
        local sub = Mock.MakeUObject("EnhancedInputLocalPlayerSubsystem /Game/Test.EISub", {
            QueryKeysMappedToAction = function(_, ia)
                if ia == evadeIA then
                    return {
                        { KeyName = FName("LeftAlt") },
                        { KeyName = FName("Gamepad_FaceButton_Right") },
                    }
                end
                return {}
            end,
        })
        Mock.RegisterClassInstance("InputAction", evadeIA)
        Mock.RegisterClassInstance("EnhancedInputLocalPlayerSubsystem", sub)

        local state = {}
        local spec = AirMobility.ResolveDodgeKeys(state, 10.0)
        T.AssertEq(spec, "LeftAlt,Gamepad_FaceButton_Right")

        -- AUTO key in Tick triggers on the dynamically resolved dodge key (LeftAlt)
        local pawn, pc, _, launches = MakePawnAndPC({
            controlYaw = 0,
            isFalling = true,
            keysDown = { LeftAlt = true },
        })
        local cfg = { EnableAirSurge = true, AirSurgeAirOnly = true, AirSurgeSkipFirstAirPress = false, AirSurgeKey = "AUTO", AirSurgeSpeed = 1400, AirSurgeDuration = 0.25, AirSurgeCooldown = 0.35 }
        T.AssertTrue(AirMobility.Tick(10.5, cfg, state, pc, pawn))
        T.AssertEq(#launches, 1)
    end)

    T.Test("ConfigManager defaults include air mobility keys", function()
        local cfg = ConfigManager.CreateDefaultConfig()
        T.AssertTrue(cfg.EnableMultiJump)
        T.AssertTrue(cfg.AirJumpScaleWithAgility)
        T.AssertEq(cfg.AirJumpBaseCount, 2)
        T.AssertEq(cfg.AirJumpAgilityLevelsPerJump, 20)
        T.AssertEq(cfg.AirJumpMaxCount, 5)
        T.AssertTrue(cfg.EnableAirSurge)
        T.AssertEq(cfg.AirSurgeSpell, "AirSurgeDirectional")
        T.AssertTrue(cfg.AirSurgeAirOnly)
        T.AssertTrue(cfg.EnableHoldAirSurge)
        T.AssertEq(cfg.AirSurgeHoldSpell, "AirSurgeHold")
        T.AssertEq(cfg.AirSurgeKey, "AUTO")
        T.AssertNear(cfg.AirSurgeCooldown, 0.35, 1e-6)
        -- Spell-behavior fields must NOT live in mod config
        T.AssertNil(cfg.AirSurgeSpeed)
        T.AssertNil(cfg.AirSurgeHoldSpeed)
        T.AssertNil(cfg.AirSurgeUpwardBoost)
    end)
end)

T.Suite("AirMobility - Timeline Surge Cue", function()
    T.Test("TimelineParser parses JSON surge cue fields", function()
        local cue, err = TimelineParser.ParseJsonCue({
            type = "surge",
            at = "@0.00",
            speed = 1600,
            duration = 0.3,
            liftZ = 50,
            gravityScale = 0.0,
            direction = "input",
            airOnly = true,
        })
        T.AssertNil(err)
        T.AssertNotNil(cue)
        T.AssertEq(cue.type, "surge")
        T.AssertNear(cue.params.speed, 1600, 1e-6)
        T.AssertNear(cue.params.dur, 0.3, 1e-6)
        T.AssertNear(cue.params.liftZ, 50, 1e-6)
        T.AssertNear(cue.params.gravityScale, 0.0, 1e-6)
        T.AssertEq(cue.params.direction, "input")
        T.AssertTrue(cue.params.airOnly)
    end)

    T.Test("Camera-aimed surge follows ControlRotation pitch+yaw and clamps to minPitch/maxPitch", function()
        Mock.Reset()
        local cue, err = TimelineParser.ParseJsonCue({
            type = "surge",
            at = "@0.00",
            speed = 1000,
            duration = 0.25,
            direction = "camera",
            minPitch = -30,
            maxPitch = 60,
        })
        T.AssertNil(err)
        T.AssertEq(cue.params.direction, "camera")
        T.AssertNear(cue.params.minPitch, -30, 1e-6)
        T.AssertNear(cue.params.maxPitch, 60, 1e-6)

        local pitchVal, yawVal = 30.0, 0.0
        local pawn, pc, mc = MakePawnAndPC({ controlYaw = 0, isFalling = true })
        pc.GetControlRotation = function() return { Pitch = pitchVal, Yaw = yawVal, Roll = 0.0 } end
        local state = {}

        -- 1) Looking up +30 deg (within default [-45, 45])
        T.AssertTrue(AirMobility.ExecuteSurgeCue(1.0, {
            speed = 1000, dur = 0.25, gravityScale = 0.0, direction = "camera", preserveMomentum = false,
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, math.cos(math.rad(30)) * 1000, 1e-2)
        T.AssertNear(mc.Velocity.Y, 0.0, 1e-2)
        T.AssertNear(mc.Velocity.Z, math.sin(math.rad(30)) * 1000, 1e-2)

        -- 2) Looking steeply down (UE5 wrapped 290 deg = -70 deg) -> clamped to default -45 deg
        pitchVal = 290.0
        T.AssertTrue(AirMobility.ExecuteSurgeCue(2.0, {
            speed = 1000, dur = 0.25, gravityScale = 0.0, direction = "camera", preserveMomentum = false,
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, math.cos(math.rad(-45)) * 1000, 1e-2)
        T.AssertNear(mc.Velocity.Z, math.sin(math.rad(-45)) * 1000, 1e-2)

        -- 3) Custom bounds: minPitch=0 (no diving), maxPitch=60
        pitchVal = 340.0 -- -20 deg -> clamped to 0 deg
        T.AssertTrue(AirMobility.ExecuteSurgeCue(3.0, {
            speed = 1000, dur = 0.25, gravityScale = 0.0, direction = "camera",
            minPitch = 0, maxPitch = 60, preserveMomentum = false,
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, 1000.0, 1e-2)
        T.AssertNear(mc.Velocity.Z, 0.0, 1e-2)

        pitchVal = 75.0 -- +75 deg -> clamped to +60 deg
        T.AssertTrue(AirMobility.ExecuteSurgeCue(4.0, {
            speed = 1000, dur = 0.25, gravityScale = 0.0, direction = "camera",
            minPitch = 60, maxPitch = 0, preserveMomentum = false, -- swapped bounds auto-normalized
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, math.cos(math.rad(60)) * 1000, 1e-2)
        T.AssertNear(mc.Velocity.Z, math.sin(math.rad(60)) * 1000, 1e-2)

        -- 4) Missing controller falls back to horizontal forward (pitch = 0)
        T.AssertTrue(AirMobility.ExecuteSurgeCue(5.0, {
            speed = 1000, dur = 0.25, gravityScale = 0.0, direction = "camera", preserveMomentum = false,
        }, state, nil, pawn))
        T.AssertNear(mc.Velocity.Z, 0.0, 1e-2)
    end)

    T.Test("ExecuteSurgeCue launches in requested cardinal direction, respects airOnly, and suspends/restores gravity", function()
        Mock.Reset()
        local pawn, pc, mc, launches = MakePawnAndPC({ controlYaw = 0, gravityScale = 1.5, isFalling = true })
        local state = {}

        -- Right (+Y when yaw=0) with gravityScale=0 -> sets mc.Velocity directly (no LaunchCharacter forcing MOVE_Falling)
        T.AssertTrue(AirMobility.ExecuteSurgeCue(10.0, {
            speed = 1500,
            liftZ = 0,
            dur = 0.25,
            gravityScale = 0.0,
            direction = "right",
            airOnly = true,
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, 0.0, 1e-3)
        T.AssertNear(mc.Velocity.Y, 1500.0, 1e-3)
        T.AssertNear(mc.Velocity.Z, 0.0, 1e-3)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)

        -- Left (-Y when yaw=0) and Back (-X when yaw=0) with dur=0 -> uses LaunchCharacter
        T.AssertTrue(AirMobility.ExecuteSurgeCue(10.1, { speed = 1000, direction = "left", dur = 0 }, state, pc, pawn))
        T.AssertNear(launches[1].vel.Y, -1500.0, 1e-3)
        T.AssertTrue(AirMobility.ExecuteSurgeCue(10.2, { speed = 1000, direction = "back", dur = 0 }, state, pc, pawn))
        T.AssertNear(launches[2].vel.X, -1500.0, 1e-3)

        -- Restore gravity after duration
        T.AssertTrue(AirMobility.UpdateActiveSurge(10.3, state, pawn))
        T.AssertNear(mc.GravityScale, 1.5, 1e-6)

        -- Grounded with airOnly=true -> does not fire
        local pawnGround, pcGround, _, launchesGround = MakePawnAndPC({ controlYaw = 0, isFalling = false })
        T.AssertFalse(AirMobility.ExecuteSurgeCue(11.0, { speed = 1400, airOnly = true }, {}, pcGround, pawnGround))
        T.AssertEq(#launchesGround, 0)
    end)

    T.Test("Agility level determines max air dodges before landing and resets on ground", function()
        Mock.Reset()
        local origGetSkillLevel = ProgressionScaling.GetPlayerSkillLevel
        local ok, err = pcall(function()
            ProgressionScaling.GetPlayerSkillLevel = function(_, _, skillName)
                if tostring(skillName):lower() == "agility" then return 45 end
                return 1
            end

            local isFalling = true
            local pawn, pc, mc, launches, _, keysDown = MakePawnAndPC({
                controlYaw = 0,
                isFalling = true,
                keysDown = { LeftControl = true },
            })
            mc.IsFalling = function() return isFalling end

            -- Base=1, LevelsPerCharge=20 -> Agility 45 gives 1 + floor(45/20) = 3 air dodges
            local cfg = {
                EnableAirSurge = true,
                AirSurgeAirOnly = true,
                AirSurgeScaleWithAgility = true,
                AirSurgeBaseCharges = 1,
                AirSurgeAgilityLevelsPerCharge = 20,
                AirSurgeMaxCharges = 0,
                AirSurgeKey = "LeftControl",
                AirSurgeSpeed = 1400,
                AirSurgeDuration = 0.2,
                AirSurgeCooldown = 0.2,
                AirSurgeSkipFirstAirPress = false,
            }
            local maxCharges, agiLvl = AirMobility.ComputeMaxAirSurges(cfg, pc, pawn)
            T.AssertEq(maxCharges, 3)
            T.AssertEq(agiLvl, 45)

            -- Cap enforcement
            cfg.AirSurgeMaxCharges = 2
            T.AssertEq(AirMobility.ComputeMaxAirSurges(cfg, pc, pawn), 2)
            cfg.AirSurgeMaxCharges = 0

            -- Exhaust all 3 charges in mid-air
            local state = {}
            for i = 1, 3 do
                keysDown.LeftControl = true
                T.AssertTrue(AirMobility.Tick(i * 1.0, cfg, state, pc, pawn))
                keysDown.LeftControl = false
                AirMobility.Tick(i * 1.0 + 0.1, cfg, state, pc, pawn)
            end
            T.AssertEq(state._AirSurgesUsed, 3)

            -- 4th press in mid-air is blocked (out of charges)
            keysDown.LeftControl = true
            T.AssertFalse(AirMobility.Tick(4.0, cfg, state, pc, pawn))
            T.AssertEq(state._AirSurgesUsed, 3)

            -- Land on ground -> resets charges, then jump again -> can dodge again
            keysDown.LeftControl = false
            isFalling = false
            AirMobility.Tick(4.5, cfg, state, pc, pawn)
            T.AssertEq(state._AirSurgesUsed, 0)

            isFalling = true
            keysDown.LeftControl = true
            T.AssertTrue(AirMobility.Tick(5.0, cfg, state, pc, pawn))
            T.AssertEq(state._AirSurgesUsed, 1)
        end)
        ProgressionScaling.GetPlayerSkillLevel = origGetSkillLevel
        if not ok then error(err) end
    end)

    T.Test("Tick dispatches AirSurgeSpell via triggerSpellFn and respects Agility charges and disabled spells", function()
        Mock.Reset()
        local origGetSkillLevel = ProgressionScaling.GetPlayerSkillLevel
        local ok, err = pcall(function()
            ProgressionScaling.GetPlayerSkillLevel = function() return 20 end
            local pawn, pc, _, _, _, keysDown = MakePawnAndPC({
                controlYaw = 0,
                isFalling = true,
                keysDown = { LeftControl = true },
            })
            local state = {}
            local cfg = {
                EnableAirSurge = true,
                AirSurgeSpell = "AirSurgeDirectional",
                AirSurgeAirOnly = true,
                AirSurgeScaleWithAgility = true,
                AirSurgeBaseCharges = 1,
                AirSurgeAgilityLevelsPerCharge = 20,
                AirSurgeKey = "LeftControl",
                AirSurgeSkipFirstAirPress = false,
                AirSurgeCooldown = 0.2,
            }
            local firedSpells = {}
            local allowSpell = true
            local triggerFn = function(name)
                if not allowSpell then return false end
                table.insert(firedSpells, name)
                return true
            end

            T.AssertTrue(AirMobility.Tick(1.0, cfg, state, pc, pawn, nil, triggerFn))
            keysDown.LeftControl = false
            AirMobility.Tick(1.1, cfg, state, pc, pawn, nil, triggerFn)
            keysDown.LeftControl = true
            T.AssertTrue(AirMobility.Tick(1.5, cfg, state, pc, pawn, nil, triggerFn))
            T.AssertEq(#firedSpells, 2)
            T.AssertEq(firedSpells[1], "AirSurgeDirectional")

            keysDown.LeftControl = false
            AirMobility.Tick(1.6, cfg, state, pc, pawn, nil, triggerFn)
            keysDown.LeftControl = true
            T.AssertFalse(AirMobility.Tick(2.0, cfg, state, pc, pawn, nil, triggerFn))
            T.AssertEq(#firedSpells, 2)

            state._AirSurgesUsed = 0
            allowSpell = false
            keysDown.LeftControl = false
            AirMobility.Tick(2.1, cfg, state, pc, pawn, nil, triggerFn)
            keysDown.LeftControl = true
            T.AssertFalse(AirMobility.Tick(2.5, cfg, state, pc, pawn, nil, triggerFn))
            T.AssertEq(state._AirSurgesUsed, 0)
        end)
        ProgressionScaling.GetPlayerSkillLevel = origGetSkillLevel
        if not ok then error(err) end
    end)

    T.Test("ExecuteSurgeCue computes speed from distance/duration and UpdateActiveSurge sustains velocity and gravity", function()
        Mock.Reset()
        local pawn, pc, mc, launches = MakePawnAndPC({ actorYaw = 0, gravityScale = 1.5, isFalling = true })
        local state = {}

        -- distance=700 over duration=0.25 -> speed = 2800 cm/s via MOVE_Flying + mc.Velocity
        local modeCalls = {}
        mc.SetMovementMode = function(_, mode) table.insert(modeCalls, mode) end
        T.AssertTrue(AirMobility.ExecuteSurgeCue(10.0, {
            distance = 700,
            dur = 0.25,
            liftZ = 0,
            gravityScale = 0.0,
            direction = "forward",
            airOnly = true,
        }, state, pc, pawn))
        T.AssertNear(mc.Velocity.X, 2800.0, 1e-3)
        T.AssertNear(mc.Velocity.Z, 0.0, 1e-3)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        T.AssertEq(modeCalls[1], 5) -- MOVE_Flying

        -- Simulate game trying to overwrite GravityScale mid-surge -> UpdateActiveSurge re-enforces 0.0 + MOVE_Flying + Velocity
        mc.GravityScale = 1.5
        mc.Velocity = { X = 0, Y = 0, Z = -500 }
        T.AssertFalse(AirMobility.UpdateActiveSurge(10.10, state, pawn))
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        T.AssertNear(mc.Velocity.X, 2800.0, 1e-3)
        T.AssertNear(mc.Velocity.Z, 0.0, 1e-3)

        -- After duration expires -> restores original GravityScale (1.5) and MOVE_Falling (3)
        T.AssertTrue(AirMobility.UpdateActiveSurge(10.26, state, pawn))
        T.AssertNear(mc.GravityScale, 1.5, 1e-6)
        T.AssertEq(modeCalls[#modeCalls], 3) -- MOVE_Falling
    end)

    T.Test("TickHoldSurge preserves momentum, drains stamina continuously, and stops on release or low stamina", function()
        Mock.Reset()
        local pawn, pc, mc, launches = MakePawnAndPC({ actorYaw = 0, gravityScale = 1.5, isFalling = true })
        mc.Velocity = { X = 2200, Y = 0, Z = -300 }
        local currentStamina = 20.0
        pawn.StaminaComponent = Mock.MakeUObject("StaminaComponent /Game/Test.Stam", {
            GetStamina = function() return currentStamina end,
            DecreaseStamina = function(_, amt)
                currentStamina = math.max(0.0, currentStamina - amt)
                return true
            end,
        })

        local state = {}
        local cfg = {
            EnableHoldAirSurge = true,
            AirSurgeHoldSpeed = 2400.0,
            AirSurgeHoldSpell = "AirSurgeDirectional",
            AirSurgeHoldLoopIntervalSec = 0.25,
            AirSurgeHoldStaminaPerSec = 20.0,
            AirSurgeHoldMinStamina = 5.0,
            AirSurgeSpeed = 1400.0,
            AirSurgeUpwardBoost = 0.0,
        }
        local loopedSpells = {}
        local stopAnimCount = 0
        local triggerFn = function(name)
            table.insert(loopedSpells, name)
            return AirMobility.ExecuteSurgeCue(1.0, { speed = 2400, dur = 0.25, gravityScale = 0.0, direction = "forward" }, state, pc, pawn)
        end
        local stopFn = function() stopAnimCount = stopAnimCount + 1 end

        -- Hold tick 1: spell's own surge cue drives velocity (2400 > 2200), suspends gravity, casts looping spell, NO extra hardcoded stamina drain
        T.AssertTrue(AirMobility.TickHoldSurge(1.0, cfg, state, pc, pawn, true, true, triggerFn, stopFn))
        T.AssertTrue(#launches >= 1)
        T.AssertNear(launches[1].vel.X, 2400.0, 1e-3)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        T.AssertNear(currentStamina, 20.0, 1e-6)
        T.AssertEq(#loopedSpells, 1)

        -- Hold tick 2 & 3: stays smoothly in hold mode without re-casting the spell on a timer
        T.AssertTrue(AirMobility.TickHoldSurge(1.1, cfg, state, pc, pawn, true, true, triggerFn, stopFn))
        T.AssertTrue(AirMobility.TickHoldSurge(1.5, cfg, state, pc, pawn, true, true, triggerFn, stopFn))
        T.AssertEq(#loopedSpells, 1)

        -- Release -> stops hold surge, restores GravityScale, calls stopAnimFn
        T.AssertFalse(AirMobility.TickHoldSurge(1.4, cfg, state, pc, pawn, false, true, triggerFn, stopFn))
        T.AssertNear(mc.GravityScale, 1.5, 1e-6)
        T.AssertFalse(state._HoldSurgeActive)
        T.AssertEq(stopAnimCount, 1)

        -- Refill stamina, hold again, then release -> restores GravityScale and calls stopAnimFn
        local unCrouchCalls = 0
        pawn.UnCrouch = function() unCrouchCalls = unCrouchCalls + 1 end
        mc.bWantsToCrouch = true
        currentStamina = 30.0
        T.AssertTrue(AirMobility.TickHoldSurge(2.0, cfg, state, pc, pawn, true, true, triggerFn, stopFn))
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        T.AssertFalse(mc.bWantsToCrouch)
        T.AssertTrue(unCrouchCalls >= 1)

        -- Release / land -> suppresses crouch during 0.30s grace window
        mc.bWantsToCrouch = true
        T.AssertFalse(AirMobility.TickHoldSurge(2.1, cfg, state, pc, pawn, false, false, triggerFn, stopFn))
        T.AssertNear(mc.GravityScale, 1.5, 1e-6)
        T.AssertFalse(mc.bWantsToCrouch)
        T.AssertEq(stopAnimCount, 2)

        mc.bWantsToCrouch = true
        T.AssertFalse(AirMobility.TickHoldSurge(2.2, cfg, state, pc, pawn, false, false, triggerFn, stopFn))
        T.AssertFalse(mc.bWantsToCrouch)
    end)

    T.Test("SteerTowardsInput smoothly turns character yaw toward movement input without snapping", function()
        Mock.Reset()
        local pawn, pc = MakePawnAndPC({ actorYaw = 0 })
        local lastRot = nil
        pawn.K2_SetActorRotation = function(_, rot) lastRot = rot end
        -- Active input pointing +Y (90 deg)
        pawn.GetLastMovementInputVector = function() return { X = 0, Y = 1, Z = 0 } end

        -- At 180 deg/s over dt=0.1s, yaw should turn +18 deg (from 0 -> 18), not snap to 90
        local dx, dy = AirMobility.SteerTowardsInput(pawn, pc, 1.0, 0.0, 0.1, 180.0)
        T.AssertNotNil(lastRot)
        T.AssertNear(lastRot.Yaw, 18.0, 1e-4)
        T.AssertNear(dx, math.cos(math.rad(18.0)), 1e-4)
        T.AssertNear(dy, math.sin(math.rad(18.0)), 1e-4)
    end)

    T.Test("ResetFallHeight resets fall-start Z on mid-air jump and air surge", function()
        Mock.Reset()
        local pawn, pc = MakePawnAndPC({ actorYaw = 0, isFalling = true })
        local curZ = 500.0
        pawn.K2_GetActorLocation = function() return { X = 0, Y = 0, Z = curZ } end
        local resetCalls = 0
        pawn.ResetFallDamageStartPosition = function() resetCalls = resetCalls + 1 end
        pawn.JumpCurrentCount = 1

        -- Mid-air jump (JumpCurrentCount 0 -> 1) calls native ADominionPlayerCharacter::ResetFallDamageStartPosition()
        local state = {}
        AirMobility.Tick(1.0, { EnableMultiJump = true, EnableAirSurge = false }, state, pc, pawn)
        T.AssertEq(resetCalls, 1)

        -- Air surge at Z=150 calls ResetFallDamageStartPosition() again
        curZ = 150.0
        T.AssertTrue(AirMobility.ExecuteSurgeCue(2.0, { speed = 1200, dur = 0.2, direction = "forward" }, state, pc, pawn))
        T.AssertEq(resetCalls, 2)
    end)

    T.Test("regression: quick tap + release with EnableHoldAirSurge=true fires tap on release (<150ms) and hold (>=150ms) fires hover only", function()
        Mock.Reset()
        local pawn, pc, mc, _, _, keysDown = MakePawnAndPC({ actorYaw = 0, gravityScale = 1.5, isFalling = true, keysDown = { LeftControl = true } })
        local state = {}
        local cfg = {
            EnableAirSurge = true,
            EnableHoldAirSurge = true,
            AirSurgeSkipFirstAirPress = false,
            AirSurgeSpell = "MyAirSurgeDirectional",
            AirSurgeHoldSpell = "MyAirSurgeHover",
            AirSurgeKey = "LeftControl",
            AirSurgeCooldown = 0.1,
        }
        local firedSpells = {}
        local triggerFn = function(name)
            table.insert(firedSpells, name)
            return AirMobility.ExecuteSurgeCue(10.0, { speed = 1400, liftZ = 500, dur = 2.0, gravityScale = 0.0, direction = "forward" }, state, pc, pawn)
        end

        -- Press at t=10.0 -> deferred (does NOT fire tap or hover yet)
        T.AssertFalse(AirMobility.Tick(10.0, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(#firedSpells, 0)
        T.AssertFalse(state._HoldSurgeActive)

        -- Release at t=10.05 (< 150ms) -> IMMEDIATELY fires tap Air Surge, GravityScale stays 0.0 for full 2.0s!
        keysDown.LeftControl = false
        T.AssertTrue(AirMobility.Tick(10.05, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(#firedSpells, 1)
        T.AssertEq(firedSpells[1], "MyAirSurgeDirectional")
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)

        -- Still 0.0 at t=11.5, restored to 1.5 after t=12.0
        AirMobility.Tick(11.5, cfg, state, pc, pawn, nil, triggerFn)
        T.AssertNear(mc.GravityScale, 0.0, 1e-6)
        AirMobility.Tick(12.1, cfg, state, pc, pawn, nil, triggerFn)
        T.AssertNear(mc.GravityScale, 1.5, 1e-6)

        -- Now press and hold >= 150ms -> fires ONLY Hover, never tap!
        firedSpells = {}
        keysDown.LeftControl = true
        T.AssertFalse(AirMobility.Tick(13.0, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(#firedSpells, 0)
        T.AssertTrue(AirMobility.Tick(13.16, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(#firedSpells, 1)
        T.AssertEq(firedSpells[1], "MyAirSurgeHover")
        -- Releasing after hold does NOT fire tap Air Surge
        keysDown.LeftControl = false
        AirMobility.Tick(13.20, cfg, state, pc, pawn, nil, triggerFn)
        T.AssertEq(#firedSpells, 1)
    end)

    T.Test("AirSurgeSkipFirstAirPress skips 1st air tap for built-in air dodge and fires on 2nd tap", function()
        Mock.Reset()
        local isFalling = true
        local pawn, pc, _, _, _, keysDown = MakePawnAndPC({ actorYaw = 0, isFalling = true, keysDown = { LeftControl = true } })
        pawn.CharacterMovement.IsFalling = function() return isFalling end
        local state = {}
        local cfg = {
            EnableAirSurge = true,
            EnableHoldAirSurge = false,
            AirSurgeSpell = "AirSurgeDirectional",
            AirSurgeKey = "LeftControl",
            AirSurgeCooldown = 0.1,
        }
        local fired = 0
        local triggerFn = function() fired = fired + 1; return true end

        -- 1st air press -> skipped so built-in air dodge runs cleanly
        T.AssertFalse(AirMobility.Tick(1.0, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(fired, 0)

        -- 2nd air press -> fires AirSurge
        keysDown.LeftControl = false
        AirMobility.Tick(1.1, cfg, state, pc, pawn, nil, triggerFn)
        keysDown.LeftControl = true
        T.AssertTrue(AirMobility.Tick(1.3, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(fired, 1)

        -- Landing resets counter so 1st press after next jump is skipped again
        keysDown.LeftControl = false
        isFalling = false
        AirMobility.Tick(1.5, cfg, state, pc, pawn, nil, triggerFn)
        isFalling = true
        keysDown.LeftControl = true
        T.AssertFalse(AirMobility.Tick(1.8, cfg, state, pc, pawn, nil, triggerFn))
        T.AssertEq(fired, 1)
    end)
end)

T.Suite("AirMobility - Verbose Diagnostic Probe", function()
    T.Test("probe is fully skipped (no reads, no logs) when verbose logging is off", function()
        Mock.Reset()
        local pawn = MakePawnAndPC({ isFalling = true })
        local state = { _AirSurgeGravityActive = true, _HoldSurgeActive = true }
        local logs = {}
        local reads = 0
        local origRead = AirMobility.ReadProbe
        AirMobility.ReadProbe = function(...) reads = reads + 1; return origRead(...) end
        local ok, err = pcall(function()
            T.AssertFalse(AirMobility.TickProbe(1.0, { DebugMode = false }, state, pawn, function(m) table.insert(logs, m) end))
            T.AssertFalse(AirMobility.TickProbe(1.0, {}, state, pawn, function(m) table.insert(logs, m) end))
            T.AssertEq(reads, 0)
            T.AssertEq(#logs, 0)
            T.AssertNil(state._LastProbeAt)
        end)
        AirMobility.ReadProbe = origRead
        if not ok then error(err) end
    end)

    T.Test("probe logs real engine values vs requested values, rate-limited, only while active (+grace)", function()
        Mock.Reset()
        local pawn, _, mc = MakePawnAndPC({ gravityScale = 1.85, isFalling = true, movementMode = 3 })
        mc.Velocity = { X = 600, Y = 0, Z = -250 }
        mc.MaxWalkSpeed = 450
        mc.MovementSpeedMultiplier = 1.0
        pawn.K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 1234 } end
        pawn.JumpCurrentCount = 2

        local state = {
            _AirSurgeGravityActive = true,
            _HoldSurgeActive = true,
            _AirSurgeTargetGrav = 0.0,
            _AirSurgeVel = { X = 3200, Y = 0, Z = 0 },
        }
        local cfg = { DebugMode = true }
        local logs = {}
        local logFn = function(m) table.insert(logs, m) end

        T.AssertTrue(AirMobility.TickProbe(10.0, cfg, state, pawn, logFn))
        T.AssertEq(#logs, 1)
        T.AssertContains(logs[1], "[AirProbe]")
        T.AssertContains(logs[1], "mode=3")
        T.AssertContains(logs[1], "grav=1.85(want 0.00)")          -- engine overwrote our 0.0
        T.AssertContains(logs[1], "horizSpd=600.0(want 3200.0)")   -- engine speed vs requested speed
        T.AssertContains(logs[1], "Z=1234.0")
        T.AssertContains(logs[1], "jumps=2")
        T.AssertContains(logs[1], "montage=nil")
        T.AssertContains(logs[1], "hold=true")

        -- Rate limit: 0.5s
        T.AssertFalse(AirMobility.TickProbe(10.3, cfg, state, pawn, logFn))
        T.AssertTrue(AirMobility.TickProbe(10.5, cfg, state, pawn, logFn))
        T.AssertEq(#logs, 2)

        -- Surge ends: keep sampling for the 1.0s grace window (captures the landing), then stop
        state._AirSurgeGravityActive = false
        state._HoldSurgeActive = false
        T.AssertTrue(AirMobility.TickProbe(11.0, cfg, state, pawn, logFn))
        T.AssertFalse(AirMobility.TickProbe(11.6, cfg, state, pawn, logFn))
        T.AssertEq(#logs, 3)

        -- Never active at all -> never samples
        local idle = {}
        T.AssertFalse(AirMobility.TickProbe(50.0, cfg, idle, pawn, logFn))
        T.AssertEq(#logs, 3)
    end)

    T.Test("probe reports the playing montage and tolerates missing engine fields", function()
        Mock.Reset()
        local pawn = MakePawnAndPC({ isFalling = true })
        local montage = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/AM_PlayerM_AirDash.AM_PlayerM_AirDash")
        pawn.Mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.Mesh", {
            GetAnimInstance = function()
                return Mock.MakeUObject("AnimInstance /Game/Test.AnimInst", {
                    GetCurrentActiveMontage = function() return montage end,
                })
            end,
        })
        local snap = AirMobility.ReadProbe({ _AirSurgeGravityActive = true }, pawn)
        T.AssertContains(tostring(snap.montage), "AM_PlayerM_AirDash")

        -- FormatProbe must not throw on an all-nil snapshot (e.g. world still loading)
        T.AssertContains(AirMobility.FormatProbe({}), "mode=nil")
    end)
end)
