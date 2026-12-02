-- Tests for stamina cost cues (stamina_cost.lua, timeline parser, timeline runner)

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local StaminaCost = require("stamina_cost")
local CustomSpells = require("custom_spells")
local TimelineParser = require("timeline_parser")
local TimelineRunner = require("timeline_runner")
local SpellScanner = require("spell_scanner")

local function MakePawn(compProps)
    local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn")
    if compProps then
        pawn.StaminaComponent = Mock.MakeUObject("StaminaComponent /Game/Test.StaminaComponent", compProps)
    end
    return pawn
end

T.Suite("Stamina cost cues", function()
    T.Test("NormalizeCost rejects zero, negative, NaN and non-numbers", function()
        T.AssertNil(StaminaCost.NormalizeCost(nil))
        T.AssertNil(StaminaCost.NormalizeCost(0))
        T.AssertNil(StaminaCost.NormalizeCost(-5))
        T.AssertNil(StaminaCost.NormalizeCost("abc"))
        T.AssertNil(StaminaCost.NormalizeCost(0 / 0))
        T.AssertNear(StaminaCost.NormalizeCost("12.5"), 12.5, 1e-6)
    end)

    T.Test("Consume prefers the game's real UStaminaComponent::DecreaseStamina and GetStamina", function()
        Mock.Reset()
        local stamina = 80
        local pawn = MakePawn({
            DecreaseStamina = function(_, amount) stamina = stamina - amount end,
            GetStamina = function() return stamina end,
            ConsumeStamina = function() error("must not be used when DecreaseStamina exists") end,
        })
        local ok, how = StaminaCost.Consume(pawn, 25, nil)
        T.AssertTrue(ok)
        T.AssertEq(how, "DecreaseStamina")
        T.AssertNear(StaminaCost.GetCurrent(pawn.StaminaComponent), 55, 1e-6)
    end)

    T.Test("Consume uses a ConsumeStamina-style function and reports the method", function()
        Mock.Reset()
        local spent = 0
        local pawn = MakePawn({ ConsumeStamina = function(_, amount) spent = spent + amount; return true end })
        local ok, how = StaminaCost.Consume(pawn, 15, nil)
        T.AssertTrue(ok)
        T.AssertEq(how, "ConsumeStamina")
        T.AssertNear(spent, 15, 1e-6)
    end)

    T.Test("Consume falls back to a negative delta function, then to the CurrentStamina property", function()
        Mock.Reset()
        local delta = nil
        local pawnDelta = MakePawn({ ModifyStamina = function(_, d) delta = d; return true end })
        local ok, how = StaminaCost.Consume(pawnDelta, 8, nil)
        T.AssertTrue(ok)
        T.AssertEq(how, "ModifyStamina")
        T.AssertNear(delta, -8, 1e-6)

        local pawnProp = MakePawn({ CurrentStamina = 30 })
        local ok2, how2 = StaminaCost.Consume(pawnProp, 12, nil)
        T.AssertTrue(ok2)
        T.AssertEq(how2, "property:CurrentStamina")
        T.AssertNear(pawnProp.StaminaComponent.CurrentStamina, 18, 1e-6)

        -- clamps at zero rather than going negative
        local pawnLow = MakePawn({ CurrentStamina = 5 })
        StaminaCost.Consume(pawnLow, 50, nil)
        T.AssertNear(pawnLow.StaminaComponent.CurrentStamina, 0, 1e-6)
        T.AssertNear(StaminaCost.GetCurrent(pawnLow.StaminaComponent), 0, 1e-6)
    end)

    T.Test("Consume fails cleanly for missing component, invalid cost, and unsupported component", function()
        Mock.Reset()
        local logs = {}
        local log = function(m) table.insert(logs, m) end
        local ok1, why1 = StaminaCost.Consume(MakePawn(nil), 10, log)
        T.AssertFalse(ok1)
        T.AssertEq(why1, "no-component")
        local ok2, why2 = StaminaCost.Consume(MakePawn({}), 0, log)
        T.AssertFalse(ok2)
        T.AssertEq(why2, "no-cost")
        local ok3, why3 = StaminaCost.Consume(MakePawn({ Unrelated = 1 }), 10, log)
        T.AssertFalse(ok3)
        T.AssertEq(why3, "unsupported")
        T.AssertTrue(#logs >= 2)
        local ok4 = StaminaCost.Consume(nil, 10, log)
        T.AssertFalse(ok4)
    end)

    T.Test("parser reads stamina cue (JSON cost / staminaCost on any cue) and round-trips it", function()
        local defs, err = CustomSpells.ParseDefinitions([[{
            "schemaVersion": 1,
            "spells": {
                "TiringSpell": {
                    "enabled": true,
                    "category": "Fire",
                    "cues": [
                        { "type": "stamina", "at": "@0.00", "cost": 12 },
                        { "type": "spell", "id": "a", "at": "@0.10", "asset": "DA_Spell_Primary_Fire_01", "staminaCost": 5 },
                        { "type": "sfx", "at": "@0.20", "asset": "S_Kept", "staminaCost": -3 }
                    ]
                }
            }
        }]])
        T.AssertNil(err)
        local tl = TimelineParser.BuildTimeline(defs["tiringspell"])
        T.AssertNotNil(tl)
        T.AssertEq(tl.cues[1].type, "stamina")
        T.AssertNear(tl.cues[1].params.staminaCost, 12, 1e-6)
        T.AssertNear(tl.cues[2].params.staminaCost, 5, 1e-6)
        T.AssertNear(tl.cues[3].params.staminaCost, 0, 1e-6, "negative stamina clamps to 0")
        T.AssertContains(TimelineParser.SerializeCue(tl.cues[1]), "stamina=12")
        T.AssertContains(TimelineParser.SerializeCue(tl.cues[1]), "Stamina")
        T.AssertFalse(TimelineParser.SerializeCue(tl.cues[3]):find("stamina=", 1, true) ~= nil)
    end)

    T.Test("legacy text format accepts Stamina cue lines with cost", function()
        local defs, err = CustomSpells.ParseDefinitions([[
[TextTire]
Category = Fire
Stamina = @0.00 | stamina=9
]])
        T.AssertNil(err)
        local tl = TimelineParser.BuildTimeline(defs["texttire"])
        T.AssertNotNil(tl)
        T.AssertEq(tl.cues[1].type, "stamina")
        T.AssertNear(tl.cues[1].params.staminaCost, 9, 1e-6)
    end)

    T.Test("timeline runner drains stamina for stamina cues and cue staminaCost at fire time", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()
        CustomSpells.ClearCache()
        local drained = {}
        local pawn = MakePawn({ ConsumeStamina = function(_, a) table.insert(drained, a); return true end })
        local defs = CustomSpells.ParseDefinitions([[{
            "schemaVersion": 1,
            "spells": {
                "StaminaSpell": {
                    "enabled": true,
                    "category": "Fire",
                    "cues": [
                        { "type": "stamina", "at": "@0.00", "cost": 20 },
                        { "type": "sfx", "at": "@0.00", "asset": "S_Missing_Test_SFX", "staminaCost": 7 }
                    ]
                }
            }
        }]])
        local tl = TimelineParser.BuildTimeline(defs["staminaspell"])
        local entry = { shortName = "StaminaSpell", isCustomSpell = true, hasTimeline = true, timeline = tl,
            suppressBaseSpell = true }
        local state = { SpellRegistry = {}, ActiveTimelines = {} }
        local inst = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, entry, 1.0, CustomSpells,
            SpellScanner.SafeGetName, nil)
        T.AssertNotNil(inst)
        T.AssertEq(#drained, 2)
        T.AssertNear(drained[1], 20, 1e-6)
        T.AssertNear(drained[2], 7, 1e-6)
    end)

    T.Test("shipped custom_spells schema allows the stamina cue type and staminaCost", function()
        local f = io.open(MOD_ROOT .. "/schemas/custom_spells.schema.json", "rb")
        T.AssertNotNil(f)
        local raw = f:read("*a")
        f:close()
        T.AssertContains(raw, '"stamina"')
        T.AssertContains(raw, '"staminaCost"')
    end)
end)
