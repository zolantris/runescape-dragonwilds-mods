local T = require("test_harness")
local Mock = require("ue4ss_mock")
local AirMobility = require("air_mobility")
local TimelineParser = require("timeline_parser")
local TimelineRunner = require("timeline_runner")
local CustomSpells = require("custom_spells")

local function MakeHoverPawnAndPC(opts)
    opts = opts or {}
    local launches = {}
    local moveModes = {}
    local movementInputs = {}
    local montPlayCalls = {}
    local montStopCalls = {}
    local playingMontages = {}

    local animInst = Mock.MakeUObject("AnimInstance /Game/Test.PlayerAnimInstance", {
        RootMotionMode = 1,
        Montage_Play = function(_, mont, rate, retType, startTime, stopAll)
            table.insert(montPlayCalls, { mont = mont, rate = rate, startTime = startTime, stopAll = stopAll })
            playingMontages[mont] = true
            return 0.6
        end,
        Montage_IsPlaying = function(_, mont)
            return playingMontages[mont] == true
        end,
        Montage_Stop = function(_, blendOut, mont)
            table.insert(montStopCalls, { blendOut = blendOut, mont = mont })
            playingMontages[mont] = false
        end,
    })

    local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.PlayerMesh", {
        GetAnimInstance = function() return animInst end,
    })

    local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove", {
        GravityScale = opts.gravityScale or 1.5,
        MovementMode = opts.isFalling == false and 1 or 3,
        MaxFlySpeed = 600.0,
        MaxWalkSpeed = 600.0,
        MovementSpeedMultiplier = 1.0,
        MaxAcceleration = 2048.0,
        BrakingDecelerationFlying = 0.0,
        Velocity = { X = opts.velX or 800.0, Y = opts.velY or 0.0, Z = opts.velZ or 0.0 },
        IsFalling = function() return opts.isFalling ~= false end,
        SetMovementMode = function(self, mode)
            self.MovementMode = mode
            table.insert(moveModes, mode)
        end,
    })

    local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Test.Player", {
        CharacterMovement = mc,
        Mesh = mesh,
        GetActorForwardVector = function() return { X = 1.0, Y = 0.0, Z = 0.0 } end,
        K2_GetActorLocation = function() return { X = 0.0, Y = 0.0, Z = 500.0 } end,
        LaunchCharacter = function(_, vel, xy, z)
            table.insert(launches, { vel = vel, xy = xy, z = z })
        end,
        AddMovementInput = function(_, dir, scale)
            table.insert(movementInputs, { dir = dir, scale = scale })
        end,
    })

    local pc = Mock.MakeUObject("PlayerController /Game/Test.PC", {
        GetControlRotation = function() return { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 } end,
    })

    return {
        pawn = pawn,
        pc = pc,
        mc = mc,
        mesh = mesh,
        animInst = animInst,
        launches = launches,
        moveModes = moveModes,
        movementInputs = movementInputs,
        montPlayCalls = montPlayCalls,
        montStopCalls = montStopCalls,
        playingMontages = playingMontages,
    }
end

T.Suite("Hold Spells - Hover, XYZ Surge, Repeat Cost, Loop Anims & Windstep Glide", function()
    T.Test("TimelineParser parses new hold, hover, XYZ velocity, instant, glide, and infinite loop fields", function()
        Mock.Reset()
        local spellObj = {
            cues = {
                {
                    type = "surge",
                    at = "@0.00",
                    direction = "hover",
                    speed = 0,
                    liftZ = 0,
                    duration = 2.0,
                    gravityScale = 0,
                    mode = "continuous",
                    preserveMomentum = false,
                    useWindstepGlide = true,
                    glideAnim = "AM_PlayerM_AirDash",
                    airOnly = true,
                },
                {
                    type = "surge",
                    at = "@0.00",
                    direction = "xyz",
                    velocity = { x = 100, y = -200, z = 300 },
                    mode = "burst",
                    instant = true,
                },
                {
                    type = "anim",
                    at = "@0.00",
                    asset = "AM_PlayerM_AirDash",
                    loop = true,
                    loopUntilRelease = true,
                    stopOnRelease = true,
                },
                {
                    type = "anim",
                    at = "@0.10",
                    asset = "AM_PlayerM_AirDash",
                    loop = 0,
                },
            },
        }
        local parsed1, err1 = TimelineParser.ParseJsonCue(spellObj.cues[1])
        local parsed2, err2 = TimelineParser.ParseJsonCue(spellObj.cues[2])
        local parsed3, err3 = TimelineParser.ParseJsonCue(spellObj.cues[3])
        local parsed4, err4 = TimelineParser.ParseJsonCue(spellObj.cues[4])
        T.AssertNil(err1)
        T.AssertNil(err2)
        T.AssertNil(err3)
        T.AssertNil(err4)

        local c1 = parsed1.params
        T.AssertEq(c1.direction, "hover")
        T.AssertNear(c1.speed, 0.0, 1e-6)
        T.AssertEq(c1.mode, "continuous")
        T.AssertFalse(c1.preserveMomentum)
        T.AssertTrue(c1.useWindstepGlide)
        T.AssertEq(c1.glideAnim, "AM_PlayerM_AirDash")

        local c2 = parsed2.params
        T.AssertEq(c2.direction, "xyz")
        T.AssertNear(c2.velocity.X, 100.0, 1e-6)
        T.AssertNear(c2.velocity.Y, -200.0, 1e-6)
        T.AssertNear(c2.velocity.Z, 300.0, 1e-6)
        T.AssertEq(c2.mode, "burst")
        T.AssertTrue(c2.instant)

        local c3 = parsed3.params
        T.AssertTrue(c3.loopInfinite)
        T.AssertTrue(c3.loopUntilRelease)
        T.AssertTrue(c3.stopOnRelease)

        local c4 = parsed4.params
        T.AssertTrue(c4.loopInfinite)
    end)

    T.Test("Hover surge (speed=0 or direction=hover) stops forward drift instead of preserving 800 cm/s momentum", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 800.0, velY = 0.0, velZ = -50.0 })
        local state = {}

        local ok = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "hover",
            speed = 0,
            liftZ = 0,
            duration = 2.0,
            gravityScale = 0.0,
            airOnly = true,
        }, state, env.pc, env.pawn)

        T.AssertTrue(ok)
        T.AssertNear(env.mc.Velocity.X, 0.0, 1e-3)
        T.AssertNear(env.mc.Velocity.Y, 0.0, 1e-3)
        T.AssertNear(env.mc.Velocity.Z, 0.0, 1e-3)
        T.AssertNear(env.mc.GravityScale, 0.0, 1e-6)
        T.AssertEq(#env.movementInputs, 0)

        -- UpdateActiveSurge must keep horizontal velocity at 0 and not add forward movement input
        AirMobility.UpdateActiveSurge(1.5, state, env.pawn)
        T.AssertNear(env.mc.Velocity.X, 0.0, 1e-3)
        T.AssertEq(#env.movementInputs, 0)

        -- User's JSON example: speed=100, distance=300, duration=2 -> computed speed=150 (NOT hijacked by 800 cm/s!)
        local env2 = MakeHoverPawnAndPC({ velX = 800.0, velY = 0.0, velZ = 0.0 })
        local state2 = {}
        local ok2 = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "forward",
            speed = 100,
            distance = 300,
            liftZ = 0,
            duration = 2.0,
            gravityScale = 0.0,
            airOnly = true,
        }, state2, env2.pc, env2.pawn)
        T.AssertTrue(ok2)
        T.AssertNear(env2.mc.Velocity.X, 150.0, 1e-3)
    end)

    T.Test("Explicit XYZ velocity and burst/instant mode apply one-shot impulse without locking MOVE_Flying", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local state = {}

        local ok = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "xyz",
            velocity = { x = 120, y = -240, z = 360 },
            mode = "burst",
            duration = 0.5,
            gravityScale = 0.0,
        }, state, env.pc, env.pawn)

        T.AssertTrue(ok)
        T.AssertEq(#env.launches, 1)
        T.AssertNear(env.launches[1].vel.X, 120.0, 1e-3)
        T.AssertNear(env.launches[1].vel.Y, -240.0, 1e-3)
        T.AssertNear(env.launches[1].vel.Z, 360.0, 1e-3)
        T.AssertFalse(state._AirSurgeSetFlying == true)
        T.AssertFalse(state._AirSurgeGravityActive == true)
    end)

    T.Test("Windstep glide rigging plays glide montage while hovering/flying and stops on release", function()
        Mock.Reset()
        local glideMont = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/AirDash/AM_PlayerM_AirDash.AM_PlayerM_AirDash", {})
        Mock.RegisterPath("/Game/Art/Animation/PlayerM/AirDash/AM_PlayerM_AirDash.AM_PlayerM_AirDash", glideMont)

        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local state = {}

        local ok = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "hover",
            speed = 0,
            duration = 2.0,
            gravityScale = 0.0,
            useWindstepGlide = true,
        }, state, env.pc, env.pawn)
        T.AssertTrue(ok)
        T.AssertEq(#env.montPlayCalls, 1)
        T.AssertEq(env.montPlayCalls[1].mont, glideMont)

        -- Simulate montage finishing mid-hover: UpdateActiveSurge replays it seamlessly
        env.playingMontages[glideMont] = false
        AirMobility.UpdateActiveSurge(1.5, state, env.pawn)
        T.AssertEq(#env.montPlayCalls, 2)

        -- When surge ends, RestoreGravity stops the glide montage
        AirMobility.UpdateActiveSurge(3.5, state, env.pawn)
        T.AssertEq(#env.montStopCalls, 1)
        T.AssertEq(env.montStopCalls[1].mont, glideMont)
        T.AssertNil(state._WindstepGlideMontage)
    end)

    T.Test("TickHoldSurge recasts on holdInterval with repeat cost, sets _IsHoldRepeatCast, and stops when repeat cost fails", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local config = {
            EnableHoldAirSurge = true,
            AirSurgeHoldSpell = "HoverSpell",
        }
        local state = {
            _AirSurgeKeyPressedAt = 0.0,
            SpellRegistry = {
                hoverspell = {
                    customDef = { continuous = true, holdInterval = 0.5 },
                },
            },
        }
        local casts = {}
        local stoppedAnim = 0
        local runesLeft = 2

        local function triggerSpell(name)
            table.insert(casts, { name = name, isRepeat = state._IsHoldRepeatCast == true })
            if runesLeft <= 0 then
                return false
            end
            runesLeft = runesLeft - 1
            return true
        end
        local function stopAnim()
            stoppedAnim = stoppedAnim + 1
        end

        -- Initial hold cast at t=1.0 (isRepeat = false, runesLeft: 2 -> 1)
        T.AssertTrue(AirMobility.TickHoldSurge(1.0, config, state, env.pc, env.pawn, true, true, triggerSpell, stopAnim))
        T.AssertEq(#casts, 1)
        T.AssertFalse(casts[1].isRepeat)

        -- Before holdInterval (t=1.2): no recast
        T.AssertTrue(AirMobility.TickHoldSurge(1.2, config, state, env.pc, env.pawn, true, true, triggerSpell, stopAnim))
        T.AssertEq(#casts, 1)

        -- At holdInterval (t=1.5): repeat cast succeeds (isRepeat = true, runesLeft: 1 -> 0)
        T.AssertTrue(AirMobility.TickHoldSurge(1.5, config, state, env.pc, env.pawn, true, true, triggerSpell, stopAnim))
        T.AssertEq(#casts, 2)
        T.AssertTrue(casts[2].isRepeat)
        T.AssertFalse(state._IsHoldRepeatCast == true)

        -- At next holdInterval (t=2.0): repeat cast fails (out of runes) -> stops hold and calls stopAnim!
        T.AssertFalse(AirMobility.TickHoldSurge(2.0, config, state, env.pc, env.pawn, true, true, triggerSpell, stopAnim))
        T.AssertEq(#casts, 3)
        T.AssertFalse(state._HoldSurgeActive)
        T.AssertEq(stoppedAnim, 1)
    end)

    T.Test("TimelineRunner.TickHoldAnimations loops infinite montages and StopHoldAnimations + StopForcedMontage stop them", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC()
        local mont = Mock.MakeUObject("AnimMontage /Game/Test.AM_LoopSpell", {})
        env.playingMontages[mont] = false

        local state = {
            LastForcedMontageObj = mont,
            _ActiveHoldAnims = {
                {
                    animInst = env.animInst,
                    montage = mont,
                    blendOut = 0.2,
                    mesh = env.mesh,
                    playRate = 1.2,
                    startTime = 0.0,
                    stopAll = false,
                    loopInfinite = true,
                    isDynamic = false,
                },
            },
        }

        -- First tick: montage is not playing -> replays it
        T.AssertEq(TimelineRunner.TickHoldAnimations(state, env.pawn), 1)
        T.AssertEq(#env.montPlayCalls, 1)
        T.AssertNear(env.montPlayCalls[1].rate, 1.2, 1e-6)

        -- Second tick while still playing: does not replay
        T.AssertEq(TimelineRunner.TickHoldAnimations(state, env.pawn), 0)
        T.AssertEq(#env.montPlayCalls, 1)

        -- Release hold: StopHoldAnimations stops the montage and clears list
        T.AssertEq(TimelineRunner.StopHoldAnimations(state, env.pawn), 1)
        T.AssertEq(#env.montStopCalls, 1)
        T.AssertNear(env.montStopCalls[1].blendOut, 0.2, 1e-6)
        T.AssertEq(#state._ActiveHoldAnims, 0)

        -- StopForcedMontage also calls Montage_Stop on LastForcedMontageObj
        CustomSpells.StopForcedMontage(state, env.pawn)
        T.AssertEq(#env.montStopCalls, 2)
        T.AssertNil(state.LastForcedMontageObj)
    end)

    T.Test("TickHoldSurge uses spell holdInterval for AirSurgeDirectional when surge.loopInterval is omitted", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local config = {
            EnableHoldAirSurge = true,
            AirSurgeHoldSpell = "MyAirSurgeDirectional",
        }
        local state = {
            _AirSurgeKeyPressedAt = 0.0,
            SpellRegistry = {
                myairsurgedirectional = {
                    customDef = { continuous = true, holdInterval = 0.25 },
                },
            },
        }
        local casts = 0
        local function triggerSpell()
            casts = casts + 1
            return true
        end

        T.AssertTrue(AirMobility.TickHoldSurge(1.0, config, state, env.pc, env.pawn, true, true, triggerSpell))
        T.AssertEq(casts, 1)
        -- Before 0.25s: no repeat
        T.AssertTrue(AirMobility.TickHoldSurge(1.15, config, state, env.pc, env.pawn, true, true, triggerSpell))
        T.AssertEq(casts, 1)
        -- At 0.25s: repeats using spell holdInterval
        T.AssertTrue(AirMobility.TickHoldSurge(1.26, config, state, env.pc, env.pawn, true, true, triggerSpell))
        T.AssertEq(casts, 2)
    end)

    T.Test("ConfigManager hot-reload applies Studio user_config.txt and prevents stale Mod Menu config.txt from clobbering untouched keys", function()
        Mock.Reset()
        local ConfigManager = require("config_manager")
        local tmpBase = (os.getenv("TEMP") or os.getenv("TMP") or ".") .. "\\aw_cfg_prec_" .. tostring(math.random(100000, 999999))
        local modCfgPath = tmpBase .. "_config.txt"
        local userCfgPath = tmpBase .. "_user_config.txt"

        local function writeText(p, txt)
            local f = assert(io.open(p, "w"))
            f:write(txt)
            f:close()
        end

        local ok, err = pcall(function()
            local paths = {
                CONFIG_PATH = modCfgPath,
                USER_CONFIG_PATH = userCfgPath,
                COMBO_RULES_PATH = tmpBase .. "_combo_rules.json",
                CUSTOM_SPELLS_PATH = tmpBase .. "_custom_spells.json",
                SPELL_NAMES_PATH = tmpBase .. "_spell_names.txt",
                QUICK_CAST_PATH = tmpBase .. "_quick_cast.json",
                UTILITY_SPEEDS_PATH = tmpBase .. "_utility_speeds.json",
            }
            local config = ConfigManager.CreateDefaultConfig()
            local state = {
                SpellRegistry = {},
                BaseSpellRegistry = {},
                CustomSpells = {},
                ComboMacros = {},
                DetectedSpells = {},
            }

            -- Initial load with both files
            writeText(modCfgPath, "AirSurgeHoldSpell=AirSurgeHold\nEnableMultiJump=true\n")
            writeText(userCfgPath, "AirSurgeHoldSpell=AirSurgeHold\nEnableMultiJump=true\n")
            ConfigManager.LoadConfigFile(paths, config, state, function() end, true)
            T.AssertEq(config.AirSurgeHoldSpell, "AirSurgeHold")
            T.AssertTrue(config.EnableMultiJump)

            -- Studio saves user_config.txt changing AirSurgeHoldSpell -> MyHoverSpell
            writeText(userCfgPath, "AirSurgeHoldSpell=MyHoverSpell\nEnableMultiJump=true\n")
            ConfigManager.LoadConfigFile(paths, config, state, function() end, false)
            T.AssertEq(config.AirSurgeHoldSpell, "MyHoverSpell")

            -- Now Mod Menu saves config.txt changing EnableMultiJump=false (while still having MyHoverSpell from sync)
            -- Only EnableMultiJump changed; AirSurgeHoldSpell stays MyHoverSpell
            writeText(modCfgPath, "AirSurgeHoldSpell=MyHoverSpell\nEnableMultiJump=false\n")
            ConfigManager.LoadConfigFile(paths, config, state, function() end, false)
            T.AssertEq(config.AirSurgeHoldSpell, "MyHoverSpell")
            T.AssertFalse(config.EnableMultiJump)
        end)

        pcall(os.remove, modCfgPath)
        pcall(os.remove, userCfgPath)
        if not ok then error(err) end
    end)

    T.Test("TimelineRunner.TickHoldAnimations enforces maxLoops guard and auto-stops when hold ends", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC()
        local mont = Mock.MakeUObject("AnimMontage /Game/Test.AM_GuardedLoop", {})
        env.playingMontages[mont] = false

        local state = {
            _HoldSurgeActive = true,
            _ActiveHoldAnims = {
                {
                    animInst = env.animInst,
                    montage = mont,
                    blendOut = 0.15,
                    mesh = env.mesh,
                    playRate = 1.0,
                    startTime = 0.0,
                    stopAll = false,
                    loopInfinite = true,
                    maxLoops = 2,
                    loopsDone = 1,
                    isDynamic = false,
                },
            },
        }

        -- Replay #2 allowed (loopsDone: 1 -> 2)
        T.AssertEq(TimelineRunner.TickHoldAnimations(state, env.pawn), 1)
        T.AssertEq(#env.montPlayCalls, 1)

        -- Next tick: loopsDone == maxLoops (2) -> stops montage and removes from active list
        env.playingMontages[mont] = false
        T.AssertEq(TimelineRunner.TickHoldAnimations(state, env.pawn), 0)
        T.AssertEq(#env.montStopCalls, 1)
        T.AssertEq(#state._ActiveHoldAnims, 0)

        -- Auto-stop when _HoldSurgeActive becomes false
        state._HoldSurgeActive = false
        state._ActiveHoldAnims = {
            {
                animInst = env.animInst,
                montage = mont,
                blendOut = 0.15,
                mesh = env.mesh,
                loopInfinite = true,
                maxLoops = 60,
                loopsDone = 1,
                isDynamic = false,
            },
        }
        T.AssertEq(TimelineRunner.TickHoldAnimations(state, env.pawn), 0)
        T.AssertEq(#env.montStopCalls, 2)
        T.AssertEq(#state._ActiveHoldAnims, 0)
    end)

    T.Test("regression: direction=forward ignores stale zero velocity table and StopAnimMontage is called on hold release", function()
        Mock.Reset()
        local stopAnimMontageCalls = {}
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        env.pawn.StopAnimMontage = function(_, mont)
            table.insert(stopAnimMontageCalls, mont)
        end

        local glideMont = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/AirDash/AM_PlayerM_AirDash.AM_PlayerM_AirDash", {})
        Mock.RegisterPath("/Game/Art/Animation/PlayerM/AirDash/AM_PlayerM_AirDash.AM_PlayerM_AirDash", glideMont)

        local state = {}
        local ok = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "forward",
            speed = 800,
            distance = 650,
            duration = 5.0,
            gravityScale = 0.0,
            useWindstepGlide = true,
            velocity = { x = 0, y = 0, z = 0 },
        }, state, env.pc, env.pawn)
        T.AssertTrue(ok)
        -- distance 650 / duration 5 = 130 cm/s forward (NOT 0 from stale velocity table!)
        T.AssertNear(env.mc.Velocity.X, 130.0, 1e-3)

        -- Ending surge calls both Montage_Stop and pawn:StopAnimMontage
        AirMobility.UpdateActiveSurge(7.0, state, env.pawn)
        T.AssertEq(#env.montStopCalls, 1)
        T.AssertEq(#stopAnimMontageCalls, 1)
        T.AssertEq(stopAnimMontageCalls[1], glideMont)
    end)

    T.Test("XYZ surge velocity is player-relative (Forward, Right/Left, Up/Down) based on facing", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        -- Player facing +Y (90 deg yaw): Forward=(0,1), Right=(-1,0)
        env.pawn.GetActorForwardVector = function() return { X = 0.0, Y = 1.0, Z = 0.0 } end
        local state = {}

        local ok = AirMobility.ExecuteSurgeCue(1.0, {
            direction = "xyz",
            velocity = { x = 200, y = 100, z = 50 }, -- 200 forward (+Y), 100 right (-X), 50 up (+Z)
            mode = "burst",
        }, state, env.pc, env.pawn)

        T.AssertTrue(ok)
        T.AssertEq(#env.launches, 1)
        T.AssertNear(env.launches[1].vel.X, -100.0, 1e-3)
        T.AssertNear(env.launches[1].vel.Y, 200.0, 1e-3)
        T.AssertNear(env.launches[1].vel.Z, 50.0, 1e-3)
    end)

    T.Test("regression: UpdateActiveSurge does not spam SetMovementMode or AddMovementInput while already MOVE_Flying", function()
        Mock.Reset()
        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local state = {}

        T.AssertTrue(AirMobility.ExecuteSurgeCue(1.0, {
            direction = "forward",
            speed = 800,
            duration = 2.0,
            gravityScale = 0.0,
        }, state, env.pc, env.pawn))
        T.AssertEq(#env.moveModes, 1)
        T.AssertEq(#env.movementInputs, 0)

        -- Multiple ticks while already MOVE_Flying must NOT re-call SetMovementMode or AddMovementInput
        AirMobility.UpdateActiveSurge(1.1, state, env.pawn)
        AirMobility.UpdateActiveSurge(1.2, state, env.pawn)
        AirMobility.UpdateActiveSurge(1.3, state, env.pawn)
        T.AssertEq(#env.moveModes, 1)
        T.AssertEq(#env.movementInputs, 0)
    end)

    T.Test("regression: CustomSpells.ParseJsonDefinitions preserves holdInterval on parsed spell definitions", function()
        Mock.Reset()
        local rawJson = [[{
            "spells": {
                "MyHoldGlide": {
                    "enabled": true,
                    "displayName": "My Hold Glide",
                    "holdInterval": 1.0,
                    "cues": [
                        { "type": "vfx", "at": "@0.00", "asset": "NS_Windstep_Launch", "target": "player", "duration": 0.8 }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseJsonDefinitions(rawJson)
        T.AssertNil(err)
        T.AssertNotNil(defs)
        T.AssertNotNil(defs.myholdglide)
        T.AssertNear(defs.myholdglide.holdInterval, 1.0, 1e-6)
    end)

    T.Test("FindGlideMontage FindAllOf fallback, StopWindstepGlideRig mesh fallback, and hover TickHoldSurge", function()
        Mock.Reset()
        local glideMont = Mock.MakeUObject("AnimMontage /Game/Custom/AM_CustomGlide.AM_CustomGlide", {})
        Mock.RegisterClassInstance("AnimMontage", glideMont)

        local env = MakeHoverPawnAndPC({ velX = 0.0, velY = 0.0, velZ = 0.0 })
        local state = {}

        -- FindGlideMontage resolves via FindAllOf("AnimMontage") when StaticFindObject misses
        T.AssertTrue(AirMobility.ExecuteSurgeCue(1.0, {
            direction = "hover",
            speed = 0,
            duration = 2.0,
            gravityScale = 0.0,
            glideAnim = "AM_CustomGlide",
        }, state, env.pc, env.pawn))
        T.AssertEq(state._WindstepGlideMontage, glideMont)

        -- TickHoldSurge while hovering (spd == 0, _AirSurgeSetFlying == true) keeps velocity zeroed
        local cfg = { EnableHoldAirSurge = true, AirSurgeHoldSpell = "HoverSpell" }
        state._AirSurgeKeyPressedAt = 0.0
        state._HoldSurgeActive = true
        state._LastHoldSpellCastTime = 1.0
        T.AssertTrue(AirMobility.TickHoldSurge(1.1, cfg, state, env.pc, env.pawn, true, true, function() return true end))
        T.AssertNear(env.mc.Velocity.X, 0.0, 1e-3)

        -- Clear cached animInst to exercise StopWindstepGlideRig mesh:GetAnimInstance() fallback on release
        state._WindstepGlideAnimInst = nil
        T.AssertFalse(AirMobility.TickHoldSurge(1.2, cfg, state, env.pc, env.pawn, false, true, function() return true end))
        T.AssertEq(#env.montStopCalls, 1)
    end)

    T.Test("disableRootMotion parses cleanly and StopHoldAnimations restores AnimInstance.RootMotionMode", function()
        Mock.Reset()
        local parsed, err = TimelineParser.ParseJsonCue({
            type = "anim",
            at = "@0.00",
            asset = "AM_PlayerM_AirDash",
            disableRootMotion = true,
        })
        T.AssertNil(err)
        T.AssertTrue(parsed.params.disableRootMotion)

        local env = MakeHoverPawnAndPC()
        env.animInst.RootMotionMode = 0
        local state = {
            _SavedRootMotionMode = 2,
            _ActiveHoldAnims = {},
        }
        TimelineRunner.StopHoldAnimations(state, env.pawn)
        T.AssertEq(env.animInst.RootMotionMode, 2)
        T.AssertNil(state._SavedRootMotionMode)
    end)
end)
