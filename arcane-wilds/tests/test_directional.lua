-- Tests for DirectionResolver, directional anim cues (SurgeDirectional), and directionalSpells routing.

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local DirectionResolver = require("direction_resolver")
local CustomSpells = require("custom_spells")
local TimelineParser = require("timeline_parser")
local TimelineRunner = require("timeline_runner")
local CombatEngine = require("combat_engine")
local SpellScanner = require("spell_scanner")

local function ReadFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

local function MakePawnWithInput(inputVec, yawDeg, useMode)
    local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn")
    pawn.K2_GetActorRotation = function()
        return { Pitch = 0, Yaw = yawDeg or 0, Roll = 0 }
    end
    if useMode == "last" then
        pawn.GetLastMovementInputVector = function() return inputVec end
    elseif useMode == "accel_fn" then
        local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove")
        mc.GetCurrentAcceleration = function() return inputVec end
        pawn.CharacterMovement = mc
    elseif useMode == "accel_prop" then
        local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove")
        mc.Acceleration = inputVec
        pawn.CharacterMovement = mc
    else
        pawn.GetPendingMovementInputVector = function() return inputVec end
    end
    return pawn
end

local function MakePCWithYaw(yawDeg)
    local pc = Mock.MakeUObject("PlayerController /Game/Test.PlayerController")
    pc.GetControlRotation = function()
        return { Pitch = 0, Yaw = yawDeg or 0, Roll = 0 }
    end
    Mock.RegisterClassInstance("PlayerController", pc)
    return pc
end

T.Suite("DirectionResolver & Directional Spells", function()

    T.Test("ResolveFromLocalAxes handles all 4 cardinals, diagonals, and exact tie-breaking rules", function()
        -- Pure cardinals
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(1, 0), "forward")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(-1, 0), "back")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0, 1), "right")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0, -1), "left")

        -- Neutral / no input -> default ("back")
        local d0, isDef0 = DirectionResolver.ResolveFromLocalAxes(0, 0)
        T.AssertEq(d0, "back")
        T.AssertTrue(isDef0)

        -- Forward+Back equal (cancels to 0, 0) -> back
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0, 0, "back"), "back")
        -- Left+Right equal (cancels to 0, 0) -> back
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0, 0, "back"), "back")

        -- Forward+Right equal -> forward
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0.7071, 0.7071), "forward")
        -- Forward+Left equal -> forward
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0.7071, -0.7071), "forward")
        -- Back+Right equal -> back
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(-0.7071, 0.7071), "back")
        -- Back+Left equal -> back
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(-0.7071, -0.7071), "back")

        -- Off-center diagonals: closest direction wins
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0.3, 0.9), "right")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(-0.3, -0.9), "left")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0.9, 0.3), "forward")
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(-0.9, -0.3), "back")

        -- Custom default when neutral
        T.AssertEq(DirectionResolver.ResolveFromLocalAxes(0, 0, "forward"), "forward")
    end)

    T.Test("ResolvePlayerDirection projects world input into pawn facing space and reads all input sources", function()
        Mock.Reset()
        -- Pawn facing +90 deg (East, +Y is forward, -X is right), camera facing 0 deg
        local pc = MakePCWithYaw(0)
        local pawnFwd = MakePawnWithInput({ X = 0, Y = 1, Z = 0 }, 90, "pending")
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnFwd, pc), "forward")

        local pawnBack = MakePawnWithInput({ X = 0, Y = -1, Z = 0 }, 90, "last")
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnBack, pc), "back")

        local pawnRight = MakePawnWithInput({ X = -2048, Y = 0, Z = 0 }, 90, "accel_fn")
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnRight, pc), "right")

        local pawnLeft = MakePawnWithInput({ X = 2048, Y = 0, Z = 0 }, 90, "accel_prop")
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnLeft, pc), "left")

        -- Neutral input -> default
        local pawnIdle = MakePawnWithInput({ X = 0, Y = 0, Z = 0 }, 90, "pending")
        local dirIdle, isDef = DirectionResolver.ResolvePlayerDirection(pawnIdle, pc, "back")
        T.AssertEq(dirIdle, "back")
        T.AssertTrue(isDef)

        -- Pawn rotation works when PC is nil
        local pawnActorRot = MakePawnWithInput({ X = -1, Y = 0, Z = 0 }, 180, "pending")
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnActorRot, nil), "forward")

        -- Fallback to PC control rotation when pawn has no actor orientation methods
        local pc90 = MakePCWithYaw(90)
        local pawnNoRot = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawnNoRot")
        pawnNoRot.GetPendingMovementInputVector = function() return { X = 0, Y = 1, Z = 0 } end
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnNoRot, pc90), "forward")
    end)

    T.Test("Regression: directional dodge/surge follows pawn facing instead of camera yaw", function()
        Mock.Reset()
        local AirMobility = require("air_mobility")
        -- Camera facing +X (yaw 0)
        local pc = MakePCWithYaw(0)

        -- Case 1: Player facing toward camera (yaw 180, -X) and pressing S / stick down (-X).
        -- Relative to player orientation this is "forward", so surge must launch in -X (not flip to +X).
        local pawnFacingCamera = MakePawnWithInput({ X = -1, Y = 0, Z = 0 }, 180, "pending")
        pawnFacingCamera.GetActorForwardVector = function() return { X = -1, Y = 0, Z = 0 } end
        local mc1 = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove1")
        mc1.MovementMode = 3
        mc1.Velocity = { X = 0, Y = 0, Z = 0 }
        mc1.SetMovementMode = function(self, mode) self.MovementMode = mode end
        pawnFacingCamera.CharacterMovement = mc1

        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnFacingCamera, pc, "forward"), "forward")
        local state1 = {}
        local ok1 = AirMobility.ExecuteSurgeCue(1.0, { direction = "input", speed = 1200, dur = 0.25 }, state1, pc, pawnFacingCamera)
        T.AssertTrue(ok1)
        T.AssertNear(mc1.Velocity.X, -1200, 1.0)
        T.AssertNear(mc1.Velocity.Y, 0, 1.0)

        -- Case 2: Player facing right (yaw 90, +Y) and pressing W / stick up (+X).
        -- Relative to player orientation (+Y), +X is 90 deg counter-clockwise -> "left",
        -- and rotating (+Y) by "left" launches in +X (the direction the stick is held).
        local pawnFacingRight = MakePawnWithInput({ X = 1, Y = 0, Z = 0 }, 90, "pending")
        pawnFacingRight.GetActorForwardVector = function() return { X = 0, Y = 1, Z = 0 } end
        local mc2 = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove2")
        mc2.MovementMode = 3
        mc2.Velocity = { X = 0, Y = 0, Z = 0 }
        mc2.SetMovementMode = function(self, mode) self.MovementMode = mode end
        pawnFacingRight.CharacterMovement = mc2

        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnFacingRight, pc, "forward"), "left")
        local state2 = {}
        local ok2 = AirMobility.ExecuteSurgeCue(2.0, { direction = "input", speed = 1200, dur = 0.25 }, state2, pc, pawnFacingRight)
        T.AssertTrue(ok2)
        T.AssertNear(mc2.Velocity.X, 1200, 1.0)
        T.AssertNear(mc2.Velocity.Y, 0, 1.0)
    end)

    T.Test("NormalizeDirectionalMap and PickDirectionalValue handle aliases and fallbacks", function()
        Mock.Reset()
        local map = DirectionResolver.NormalizeDirectionalMap({
            fwd = "AM_Fwd",
            bck = "AM_Bck",
            default = "bck",
        })
        T.AssertNotNil(map)
        T.AssertEq(map.forward, "AM_Fwd")
        T.AssertEq(map.back, "AM_Bck")
        T.AssertEq(map.default, "back")

        -- Pressing right when only forward/back exist falls back to default (back)
        local pc = MakePCWithYaw(0)
        local pawnRight = MakePawnWithInput({ X = 0, Y = 1, Z = 0 }, 0, "pending")
        local val, dir, usedFallback = DirectionResolver.PickDirectionalValue(map, pawnRight, pc)
        T.AssertEq(val, "AM_Bck")
        T.AssertEq(dir, "back")
        T.AssertTrue(usedFallback)

        -- Direct fallback value (non-direction string)
        local directMap = DirectionResolver.NormalizeDirectionalMap({
            forward = "AM_Fwd",
            default = "AM_DirectFallback",
        })
        local val2, dir2 = DirectionResolver.PickDirectionalValue(directMap, pawnRight, pc)
        T.AssertEq(val2, "AM_DirectFallback")
        T.AssertEq(dir2, "default")

        -- Empty / invalid map returns nil
        T.AssertNil(DirectionResolver.NormalizeDirectionalMap({}))
        T.AssertNil(DirectionResolver.NormalizeDirectionalMap("bad"))
        T.AssertNil(DirectionResolver.PickDirectionalValue(nil, pawnRight, pc))
    end)

    T.Test("Shipped SurgeDirectional in custom_spells.json parses and plays correct montage per direction", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()
        CustomSpells.ClearCache()

        local jsonText = ReadFile("arcane-wilds/ue4ss/Mods/ArcaneWilds/custom_spells.json")
        T.AssertNotNil(jsonText, "custom_spells.json must exist")
        local defs, err = CustomSpells.ParseJsonDefinitions(jsonText)
        T.AssertNil(err)
        local surge = defs["surgedirectional"]
        T.AssertNotNil(surge, "SurgeDirectional must be defined in custom_spells.json")
        T.AssertEq(surge.displayName, "Surge Directional")

        local tl, warnings = TimelineParser.BuildTimeline(surge)
        T.AssertNotNil(tl)
        T.AssertEq(#tl.cues, 3)
        T.AssertEq(tl.cues[1].type, "anim")
        T.AssertNotNil(tl.cues[1].directional)
        T.AssertEq(tl.cues[1].directional.forward, "AM_PlayerM_Dodge_Surge_Fwd")
        T.AssertEq(tl.cues[1].directional.back, "AM_PlayerM_Dodge_Surge_Bck")
        T.AssertEq(tl.cues[1].directional.right, "AM_PlayerM_Dodge_Surge_Rt")
        T.AssertEq(tl.cues[1].directional.left, "AM_PlayerM_Dodge_Surge_Lf")
        T.AssertEq(tl.cues[1].directional.default, "back")

        -- Register AnimMontage UE class and mock AnimMontage assets
        local montClass = Mock.MakeUObject("Class /Script/Engine.AnimMontage")
        Mock.RegisterPath("/Script/Engine.AnimMontage", montClass)
        local playedMontages = {}
        local animInst = Mock.MakeUObject("AnimInstance /Game/Test.AnimInstance")
        animInst.Montage_Play = function(_, montObj)
            table.insert(playedMontages, montObj:GetFullName())
            return 0.6
        end
        local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.Mesh")
        mesh.GetAnimInstance = function() return animInst end

        local montNames = {
            "AM_PlayerM_Dodge_Surge_Fwd",
            "AM_PlayerM_Dodge_Surge_Bck",
            "AM_PlayerM_Dodge_Surge_Rt",
            "AM_PlayerM_Dodge_Surge_Lf",
        }
        for _, mName in ipairs(montNames) do
            local mObj = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/Dodge/" .. mName .. "." .. mName, {
                SequenceLength = 0.6,
                IsA = function(_, cls)
                    return cls == montClass
                end,
            })
            Mock.RegisterClassInstance("AnimMontage", mObj)
        end

        local pc = MakePCWithYaw(0)
        local cases = {
            { vec = { X = 1, Y = 0, Z = 0 },  expected = "AM_PlayerM_Dodge_Surge_Fwd" },
            { vec = { X = -1, Y = 0, Z = 0 }, expected = "AM_PlayerM_Dodge_Surge_Bck" },
            { vec = { X = 0, Y = 1, Z = 0 },  expected = "AM_PlayerM_Dodge_Surge_Rt" },
            { vec = { X = 0, Y = -1, Z = 0 }, expected = "AM_PlayerM_Dodge_Surge_Lf" },
            { vec = { X = 0, Y = 0, Z = 0 },  expected = "AM_PlayerM_Dodge_Surge_Bck" },
            { vec = { X = 1, Y = 1, Z = 0 },  expected = "AM_PlayerM_Dodge_Surge_Fwd" },
            { vec = { X = -1, Y = -1, Z = 0 }, expected = "AM_PlayerM_Dodge_Surge_Bck" },
        }

        local entry = {
            shortName = "SurgeDirectional",
            isCustomSpell = true,
            hasTimeline = true,
            timeline = tl,
            suppressBaseSpell = true,
        }

        for i, c in ipairs(cases) do
            playedMontages = {}
            local pawn = MakePawnWithInput(c.vec, 0, "pending")
            pawn.Mesh = mesh
            local state = { SpellRegistry = {} }
            TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, CustomSpells, SpellScanner.SafeGetName, nil)
            T.AssertEq(#playedMontages, 1, "Case " .. i .. " should play 1 montage")
            T.AssertContains(playedMontages[1], c.expected, "Case " .. i .. " should play " .. c.expected)
        end
    end)

    T.Test("directionalSpells routes CombatEngine.TriggerSpellEntryForPlayer to mapped spell and guards cycles", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()
        CustomSpells.ClearCache()

        local triggered = {}
        local bpLib = Mock.MakeUObject("DominionRuntimeBlueprintLibrary /Script/Dominion.Default__DominionRuntimeBlueprintLibrary")
        bpLib.TriggerModularAbilityForPlayer = function(_, _, spellObj)
            table.insert(triggered, spellObj:GetFullName())
        end
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local spellFwdObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Fwd.DA_Spell_Fwd")
        local spellBckObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Bck.DA_Spell_Bck")
        local spellRegistry = {
            spellfwd = { shortName = "SpellFwd", spellObj = spellFwdObj },
            spellbck = { shortName = "SpellBck", spellObj = spellBckObj },
        }

        local rawJson = [[{
            "schemaVersion": 1,
            "spells": {
                "SituationalSurge": {
                    "enabled": true,
                    "displayName": "Situational Surge",
                    "directionalSpells": {
                        "forward": "SpellFwd",
                        "back": "SpellBck",
                        "default": "back"
                    }
                },
                "CycleSpell": {
                    "enabled": true,
                    "directionalSpells": {
                        "forward": "CycleSpell",
                        "back": "CycleSpell"
                    }
                }
            }
        }]]
        local defs, err = CustomSpells.ParseJsonDefinitions(rawJson)
        T.AssertNil(err)
        local built = CustomSpells.BuildCustomRegistryEntries(defs, spellRegistry, {}, {}, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        T.AssertNotNil(built["situationalsurge"])
        T.AssertNotNil(built["cyclespell"])
        spellRegistry["situationalsurge"] = built["situationalsurge"]
        spellRegistry["cyclespell"] = built["cyclespell"]

        local pc = MakePCWithYaw(0)
        local state = { SpellRegistry = spellRegistry }

        -- Forward input -> SpellFwd
        local pawnFwd = MakePawnWithInput({ X = 1, Y = 0, Z = 0 }, 0, "pending")
        local okFwd = CombatEngine.TriggerSpellEntryForPlayer({}, state, pawnFwd, spellRegistry["situationalsurge"], nil, nil, false)
        T.AssertTrue(okFwd)
        T.AssertEq(#triggered, 1)
        T.AssertContains(triggered[1], "DA_Spell_Fwd")

        -- Neutral input -> default (back) -> SpellBck
        triggered = {}
        state._LastTriggeredSpellPtr = nil
        local pawnIdle = MakePawnWithInput({ X = 0, Y = 0, Z = 0 }, 0, "pending")
        local okIdle = CombatEngine.TriggerSpellEntryForPlayer({}, state, pawnIdle, spellRegistry["situationalsurge"], nil, nil, false)
        T.AssertTrue(okIdle)
        T.AssertEq(#triggered, 1)
        T.AssertContains(triggered[1], "DA_Spell_Bck")

        -- Self-cycle returns false safely without infinite recursion
        local okCycle = CombatEngine.TriggerSpellEntryForPlayer({}, state, pawnFwd, spellRegistry["cyclespell"], nil, nil, false)
        T.AssertFalse(okCycle)
    end)

    T.Test("ResolvePlayerDirection falls back to GetActorRotation and pawn:GetController():GetControlRotation for basis yaw", function()
        Mock.Reset()
        -- 1. Fallback to pawn:GetActorRotation() (yaw=90 -> +Y is forward)
        local pawnRot = Mock.MakeUObject("DominionPlayerCharacter /Game/PawnRot.PawnRot", {
            GetActorRotation = function() return { Pitch = 0, Yaw = 90, Roll = 0 } end,
            GetPendingMovementInputVector = function() return { X = 0, Y = 1, Z = 0 } end,
        })
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnRot, nil), "forward")

        -- 2. Fallback to pawn:GetController():GetControlRotation() (yaw=90 -> +Y is forward)
        local ctrl = Mock.MakeUObject("PlayerController /Game/Ctrl.Ctrl", {
            GetControlRotation = function() return { Pitch = 0, Yaw = 90, Roll = 0 } end,
        })
        local pawnCtrl = Mock.MakeUObject("DominionPlayerCharacter /Game/PawnCtrl.PawnCtrl", {
            GetController = function() return ctrl end,
            GetPendingMovementInputVector = function() return { X = 0, Y = 1, Z = 0 } end,
        })
        T.AssertEq(DirectionResolver.ResolvePlayerDirection(pawnCtrl, nil), "forward")
    end)
end)
