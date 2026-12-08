-- Tests for combo_rules.json, combo_rules_examples.json, rule_parser.lua, and combat_engine.lua macro selection

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local RuleParser = require("rule_parser")
local ConfigManager = require("config_manager")
local CombatEngine = require("combat_engine")
local CustomSpells = require("custom_spells")
local function ReadFile(path)
    local f, err = io.open(path, "r")
    T.AssertNotNil(f, "failed to open " .. tostring(path) .. ": " .. tostring(err))
    local raw = f:read("*a")
    f:close()
    return raw
end

local function LoadDefaultNameMaps()
    local raw = ReadFile(MOD_ROOT .. "/spell_names.txt")
    return RuleParser.ParseSpellNameMap(raw)
end

T.Suite("combo_rules + rule_parser + combat_engine", function()
    T.Test("parses shipped combo_rules.json and skips enabled=false rules", function()
        local Json = require("json")
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = ReadFile(MOD_ROOT .. "/combo_rules.json")
        local doc, jErr = Json.Decode(raw)
        T.AssertNil(jErr)
        T.AssertNotNil(doc and doc.rules)

        local expectedEnabled = 0
        local disabledCount = 0
        for _, r in ipairs(doc.rules) do
            if r.enabled == false then
                disabledCount = disabledCount + 1
            else
                expectedEnabled = expectedEnabled + 1
            end
        end

        local macros, err = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        T.AssertNil(err)
        T.AssertEq(#macros, expectedEnabled, "parsed macro count must match enabled rules in combo_rules.json")
        T.AssertTrue(disabledCount > 0, "shipped combo_rules.json should include enabled=false rules to verify filtering")

        for _, m in ipairs(macros) do
            T.AssertTrue((m.weight or 0) > 0, "enabled macro must have positive weight")
            T.AssertTrue(m.stages and #m.stages > 0, "enabled macro must have at least one stage")
            for _, st in ipairs(m.stages) do
                T.AssertTrue(st.steps and #st.steps > 0, "each stage must have at least one step")
            end
        end

        -- Also verify multi-stage category-omitted custom spell syntax via deterministic fixture
        local fixture = [[{
            "rules": [
                { "name": "Disabled Rule", "enabled": false, "weight": 5, "stages": [{ "category": "Fire", "spells": ["bolt_1"], "speed": 2.0 }] },
                {
                    "name": "Air Bolt -> Saradomin Godsword",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Air", "spells": ["bolt_1"], "speed": 1.5 },
                        { "spell": "SaradominGodsword", "speed": 1.0 }
                    ]
                }
            ]
        }]]
        local fMacros, fErr = RuleParser.ParseWeightedMacros(fixture, byCat, globalMap, {})
        T.AssertNil(fErr)
        T.AssertEq(#fMacros, 1)
        local m = fMacros[1]
        T.AssertEq(m.name, "Air Bolt -> Saradomin Godsword")
        T.AssertEq(m.weight, 5)
        T.AssertEq(#m.stages, 2)
        T.AssertEq(m.stages[1].elementLower, "air")
        T.AssertNear(m.stages[1].speed, 1.5)
        T.AssertEq(#m.stages[1].steps, 1)
        T.AssertEq(m.stages[1].steps[1].assetName, "DA_Spell_Primary_Air_01")
        T.AssertEq(m.stages[2].elementLower, "saradomingodsword")
        T.AssertNear(m.stages[2].speed, 1.0)
        T.AssertEq(m.stages[2].steps[1].assetName, "SaradominGodsword")
    end)

    T.Test("parses all 25 example rules in combo_rules_examples.json with zero errors", function()
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = ReadFile(MOD_ROOT .. "/combo_rules_examples.json")
        local macros, err = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        T.AssertNil(err)
        T.AssertEq(#macros, 25)

        -- Verify default QuickCast slots #1-#4
        local defCfg = ConfigManager.CreateDefaultConfig()
        T.AssertEq(defCfg.QuickCastSpell1, "FireBlast")
        T.AssertEq(defCfg.QuickCastSpell2, "AirBlast")
        T.AssertEq(defCfg.QuickCastSpell3, "SurgeDirectional")
        T.AssertEq(defCfg.QuickCastSpell4, "USD_Windstep")

        -- Check 3-element chain (Fire -> Water -> Air)
        local threeStage = nil
        for _, m in ipairs(macros) do
            if m.name == "3-Element Chain (Fire -> Water -> Air)" then
                threeStage = m
                break
            end
        end
        T.AssertNotNil(threeStage)
        T.AssertEq(threeStage.weight, 3)
        T.AssertEq(#threeStage.stages, 3)
        T.AssertEq(threeStage.stages[1].steps[2].assetName, "DA_Spell_Primary_Fire_02")
        T.AssertEq(threeStage.stages[2].steps[1].assetName, "DA_Spell_Primary_Water_03")
        T.AssertEq(threeStage.stages[3].steps[2].assetName, "DA_Spell_Primary_Air_04")
    end)

    T.Test("supports compact chain shorthand inside JSON rules", function()
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = [[{
            "rules": [
                {
                    "name": "Compact Fire Air",
                    "weight": 7,
                    "chain": "Fire@bolt_1,bolt_2:2.2 -> Air@gust,vortex:2.1"
                }
            ]
        }]]
        local macros, err = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        T.AssertNil(err)
        T.AssertEq(#macros, 1)
        T.AssertEq(macros[1].weight, 7)
        T.AssertEq(#macros[1].stages, 2)
        T.AssertNear(macros[1].stages[1].speed, 2.2)
        T.AssertNear(macros[1].stages[2].speed, 2.1)
    end)

    T.Test("regression: legacy single-stage DSL parses :speed :weight in consistent order", function()
        local byCat, globalMap = LoadDefaultNameMaps()
        local macros, err = RuleParser.ParseWeightedMacros("Air@bolt_1,bolt_2,gust_3,vortex_4:2.2 :5;", byCat, globalMap, {})
        T.AssertNil(err)
        T.AssertEq(#macros, 1)
        T.AssertNear(macros[1].stages[1].speed, 2.2, 1e-4, "single-stage token 2 must be speed")
        T.AssertNear(macros[1].weight, 5.0, 1e-4, "single-stage token 3 must be weight")
        T.AssertEq(#macros[1].stages[1].steps, 4)
        T.AssertEq(macros[1].stages[1].steps[4].assetName, "DA_Spell_Primary_Air_04")
    end)

    T.Test("CombatEngine.PickWeightedMacroForElement isolates elements and falls back from wand to base", function()
        Mock.Reset()
        local byCat, globalMap = LoadDefaultNameMaps()
        local airObj = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01")
        local fireObj = Mock.MakeUObject("DominionSpellData /Game/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")

        local jsonRules = [[{
            "rules": [
                { "name": "Air Only", "weight": 5, "stages": [{ "category": "Air", "spells": ["bolt"], "speed": 2.0 }] },
                { "name": "Fire Only", "weight": 5, "stages": [{ "category": "Fire", "spells": ["bolt_1"], "speed": 2.0 }] }
            ]
        }]]
        local macros = RuleParser.ParseWeightedMacros(jsonRules, byCat, globalMap, {})
        local state = {
            ParsedMacros = macros,
            SpellRegistry = {
                ["da_spell_primary_air_01"] = { spellObj = airObj, shortName = "DA_Spell_Primary_Air_01", categoryTag = "Air" },
                ["da_spell_primary_fire_01"] = { spellObj = fireObj, shortName = "DA_Spell_Primary_Fire_01", categoryTag = "Fire" }
            },
            SpellChains = {}
        }

        local pickedAir = CombatEngine.PickWeightedMacroForElement(state, "Air", "DA_Spell_Primary_Air_01")
        T.AssertNotNil(pickedAir)
        T.AssertEq(pickedAir.name, "Air Only")

        local pickedWandFallback = CombatEngine.PickWeightedMacroForElement(state, "Air_Wand", nil)
        T.AssertNotNil(pickedWandFallback)
        T.AssertEq(pickedWandFallback.name, "Air Only")

        -- Water has no matching rule -> must NEVER cross-pick Air or Fire!
        local pickedWater = CombatEngine.PickWeightedMacroForElement(state, "Water", nil)
        T.AssertNil(pickedWater)
    end)

    T.Test("regression: CombatEngine.PickWeightedMacroForElement matches same-element wand rule when holding a staff", function()
        Mock.Reset()
        local byCat, globalMap = LoadDefaultNameMaps()
        local jsonRules = [[{
            "rules": [
                { "name": "Fire Wand Chain", "weight": 5, "stages": [{ "category": "Fire_Wand", "spells": ["bolt_1", "bolt_2", "burst", "explosion"], "speed": 2.5 }] }
            ]
        }]]
        local macros = RuleParser.ParseWeightedMacros(jsonRules, byCat, globalMap, {})
        local state = { ParsedMacros = macros, SpellRegistry = {}, SpellChains = {} }

        local pickedForStaff = CombatEngine.PickWeightedMacroForElement(state, "Fire", nil)
        T.AssertNotNil(pickedForStaff)
        T.AssertEq(pickedForStaff.name, "Fire Wand Chain")

        local pickedForWaterStaff = CombatEngine.PickWeightedMacroForElement(state, "Water", nil)
        T.AssertNil(pickedForWaterStaff)
    end)

    T.Test("regression: wand spells cast with a staff receive automatic speed boost", function()
        Mock.Reset()
        local wandEntry = { shortName = "DA_Spell_Primary_Fire_Wand_01", categoryTag = "Fire_Wand" }
        local staffEntry = { shortName = "DA_Spell_Primary_Fire_01", categoryTag = "Fire" }
        local staffState = {
            HasMagicWeaponEquipped = true,
            LastKnownWeaponName = "DA_Item_Staff_Fire",
            LastKnownWeaponSuffix = "Staff",
            LastKnownEquippedElement = "fire",
        }
        local wandState = {
            HasMagicWeaponEquipped = true,
            LastKnownWeaponName = "DA_Item_Wand_Fire",
            LastKnownWeaponSuffix = "Wand",
            LastKnownEquippedElement = "fire_wand",
        }

        -- Wand spell on a staff at 1.0x is boosted to at least 1.5x; at 2.0x is boosted to 2.7x
        T.AssertNear(CombatEngine.ComputeEffectiveStepSpeed(staffState, { speed = 1.0 }, wandEntry), 1.50, 0.001)
        T.AssertNear(CombatEngine.ComputeEffectiveStepSpeed(staffState, { speed = 2.0 }, wandEntry), 2.70, 0.001)
        -- Staff spell on a staff and wand spell on a wand keep their configured speed
        T.AssertNear(CombatEngine.ComputeEffectiveStepSpeed(staffState, { speed = 1.0 }, staffEntry), 1.0, 0.001)
    end)

    T.Test("regression: staff/wand speed multiplier fields are no longer supported and never change cast speed", function()
        local defs = CustomSpells.ParseDefinitions([[{"schemaVersion":1,"spells":{"OldMult":{"enabled":true,"category":"Fire","speed":1.5,"staffSpeedMultiplier":0.5,"wandSpeedMultiplier":3.0}}}]])
        T.AssertNil(defs["oldmult"].staffSpeedMultiplier)
        T.AssertNil(defs["oldmult"].wandSpeedMultiplier)
        T.AssertNil(CombatEngine.GetWeaponSpeedMultiplier)
        T.AssertNil(CombatEngine.ResolveCastRate)

        local wandState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Wand", LastKnownEquippedElement = "fire_wand" }
        local staffState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Staff", LastKnownEquippedElement = "fire" }
        local entry = { shortName = "OldMult", categoryTag = "Fire", customOverrideSpeed = 1.5,
            staffSpeedMultiplier = 0.5, wandSpeedMultiplier = 3.0 }
        T.AssertNear(CombatEngine.ComputeEffectiveStepSpeed(wandState, { speed = 1.0 }, entry), 1.5, 0.001)
        T.AssertNear(CombatEngine.ComputeEffectiveStepSpeed(staffState, { speed = 1.0 }, entry), 1.5, 0.001)
    end)

    T.Test("shipped schema and editor no longer expose staff/wand speed multipliers", function()
        local function read(path)
            local f = io.open(path, "rb"); T.AssertNotNil(f, path); local r = f:read("*a"); f:close(); return r
        end
        local schema = read(MOD_ROOT .. "/schemas/custom_spells.schema.json")
        T.AssertFalse(schema:find("staffSpeedMultiplier", 1, true) ~= nil)
        T.AssertFalse(schema:find("wandSpeedMultiplier", 1, true) ~= nil)
        local ed = read(MOD_ROOT .. "/editor/src/spells_tab.ts")
        T.AssertFalse(ed:find("Staff Speed Mult", 1, true) ~= nil)
        T.AssertFalse(ed:find("Wand Speed Mult", 1, true) ~= nil)
    end)

    T.Test("ConfigManager.ResolveStepEntry resolves custom spell stages without category duplication", function()
        local sgsEntry = {
            shortName = "SaradominGodsword",
            fullName = "CustomSuppressBase/SaradominGodsword",
            suppressBaseSpell = true
        }
        local state = {
            SpellRegistry = { ["saradomingodsword"] = sgsEntry },
            SpellChains = {}
        }
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = [[{
            "rules": [
                {
                    "name": "Air Bolt -> Saradomin Godsword",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Air", "spells": ["bolt_1"], "speed": 1.5 },
                        { "spell": "SaradominGodsword", "speed": 1.0 }
                    ]
                }
            ]
        }]]
        local macros = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        local stage2 = macros[1].stages[2]
        local resolved = ConfigManager.ResolveStepEntry(state, stage2, stage2.steps[1])
        T.AssertEq(resolved, sgsEntry)
    end)

    T.Test("returns error on malformed combo_rules.json", function()
        local macros, err = RuleParser.ParseWeightedMacros('{ "rules": [ { "weight": 5 } ] }', {}, {}, {})
        T.AssertNil(macros)
        T.AssertNotNil(err)
        T.AssertContains(err, "missing 'stages' array or 'chain' string")
    end)

    T.Test("Earth, Air, Water aliases match attack slots, no wand aliases, and no duplicate aliases", function()
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = [[{
            "rules": [
                {
                    "name": "Earth Chain",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Earth", "spells": ["bolt_1", "bolt_2", "tunnel_3", "blast_4"], "speed": 2.0 }
                    ]
                }
            ]
        }]]
        local macros, err = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        T.AssertNil(err)
        T.AssertEq(#macros, 1)
        T.AssertEq(macros[1].stages[1].steps[1].assetName, "DA_Spell_Primary_Earth_01")
        T.AssertEq(macros[1].stages[1].steps[2].assetName, "DA_Spell_Primary_Earth_02")
        T.AssertEq(macros[1].stages[1].steps[3].assetName, "DA_Spell_Primary_Earth_03")
        T.AssertEq(macros[1].stages[1].steps[4].assetName, "DA_Spell_Primary_Earth_04_NEW")
        T.AssertEq(byCat["earth"]["blast_4"], "DA_Spell_Primary_Earth_04_NEW")
        T.AssertEq(byCat["air"]["gust_3"], "DA_Spell_Primary_Air_03")
        T.AssertEq(byCat["air"]["vortex_4"], "DA_Spell_Primary_Air_04")
        T.AssertEq(byCat["water"]["waterfall_3"], "DA_Spell_Primary_Water_03")
        T.AssertEq(byCat["water"]["tsunami_4"], "DA_Spell_Primary_Water_04")
        T.AssertEq(byCat["fire"]["burst_3"], "DA_Spell_Primary_Fire_03")
        T.AssertEq(byCat["fire"]["meteor_4"], "DA_Spell_Primary_Fire_04")
        T.AssertEq(byCat["water"]["secondary"], "DA_Spell_Secondary_Water_HOLD")
        T.AssertEq(byCat["fire"]["secondary"], "DA_Spell_Secondary_Fire_HOLD")
        T.AssertEq(byCat["air"]["secondary"], "DA_Spell_Secondary_Air_HOLD")
        T.AssertEq(byCat["earth"]["secondary"], "DA_Spell_Secondary_Earth_HOLD")

        -- Wands should not have aliases in spell_names.txt
        T.AssertNil(byCat["water_wand"])
        T.AssertNil(byCat["fire_wand"])
        T.AssertNil(byCat["air_wand"])
        T.AssertNil(byCat["earth_wand"])

        -- Ensure every asset in spell_names.txt has at most one alias (no duplicate synonyms)
        local seenAssets = {}
        for cat, entries in pairs(byCat) do
            for alias, asset in pairs(entries) do
                local key = asset:lower()
                T.AssertNil(seenAssets[key], string.format(
                    "duplicate alias for asset '%s': '%s.%s' conflicts with '%s'",
                    asset, cat, alias, tostring(seenAssets[key])))
                seenAssets[key] = cat .. "." .. alias
            end
        end
    end)

    T.Test("PickWeightedMacroForElement returns lockedInfo when element-matching rule is level-locked", function()
        Mock.Reset()
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = [[{
            "rules": [
                {
                    "name": "EarthChain",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Earth", "spells": ["bolt", "LockedEntangle"], "speed": 2.0 }
                    ]
                }
            ]
        }]]
        local macros = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        local lockedEntry = {
            shortName = "LockedEntangle",
            suppressBaseSpell = true,
            isCustomSpell = true,
            requiredMagicLevel = 60,
            requiredSkill = "Magic",
            unlockedByDefault = false,
        }
        local boltEntry = {
            shortName = "DA_Spell_Primary_Earth_01",
            spellObj = Mock.MakeUObject("DA_Spell_Primary_Earth_01"),
            categoryTag = "Earth",
        }
        local state = {
            ParsedMacros = macros,
            SpellRegistry = {
                ["da_spell_primary_earth_01"] = boltEntry,
                ["lockedentangle"] = lockedEntry,
            },
            SpellChains = {},
        }
        local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_1")
        local cfgEnforced = { EnforceSpellLevelRequirements = true }
        local picked, lockedInfo = CombatEngine.PickWeightedMacroForElement(
            state, "earth_wand", "DA_Spell_Primary_Earth_Wand_01", cfgEnforced, pawn)
        T.AssertNil(picked, "locked earth macro should not be picked when EnforceSpellLevelRequirements=true")
        T.AssertNotNil(lockedInfo, "lockedInfo must be returned so caller can log why the rule was skipped")
        T.AssertContains(lockedInfo.reason, "60")

        local cfgBypass = { EnforceSpellLevelRequirements = false }
        local pickedBypass, lockedInfoBypass = CombatEngine.PickWeightedMacroForElement(
            state, "earth_wand", "DA_Spell_Primary_Earth_Wand_01", cfgBypass, pawn)
        T.AssertNotNil(pickedBypass, "earth_wand should fall back to Earth macro when level check is disabled")
        T.AssertEq(pickedBypass.name, "EarthChain")
        T.AssertNil(lockedInfoBypass)
    end)

    T.Test("ReleaseModifierAndRevert clears stuck CastingTag and CurrentSpellActor to prevent Block lockout", function()
        Mock.Reset()
        local removedTag = nil
        local clearedLocalTag = nil
        local cancelledSpell = false

        local bpLib = Mock.MakeUObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
            RemoveTagFromPlayerCharacter = function(_, _, tag)
                removedTag = tag
            end,
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local tagsComp = Mock.MakeUObject("GameplayTagsComponent_1", {
            ClearLocalTag = function(_, tag)
                clearedLocalTag = tag
            end,
        })
        local spellActor = Mock.MakeUObject("BP_SpellActor_Earth_1")
        local castingTag = { TagName = "Status.Casting" }
        local combatMagic = Mock.MakeUObject("CombatMagicComponent_1", {
            CurrentSpellActor = spellActor,
            CastingTag = castingTag,
            GameplayTagsComponent = tagsComp,
            LastChainedSpell = spellActor,
            Server_CancelSpell = function()
                cancelledSpell = true
            end,
        })
        local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_1")
        local state = {
            ActiveMacro = { stages = {} },
            StageIndex = 1,
            StepInStage = 1,
            ModifierHeld = false,
            SpellRegistry = {},
            SpellChains = {},
        }
        local cfg = ConfigManager.CreateDefaultConfig()
        local logs = {}
        CombatEngine.ReleaseModifierAndRevert(
            cfg, state, pawn, combatMagic,
            function(msg) table.insert(logs, msg) end,
            function() end
        )

        T.AssertTrue(cancelledSpell, "Server_CancelSpell must be called on stale CurrentSpellActor")
        T.AssertEq(removedTag, castingTag, "CastingTag must be removed from player character")
        T.AssertEq(clearedLocalTag, castingTag, "Local CastingTag must be cleared on GameplayTagsComponent")
        T.AssertNil(state.ActiveMacro)
    end)

    T.Test("ReleaseModifierAndRevert preserves active non-cancelable QuickCast timelines like ElementalCataclysm", function()
        Mock.Reset()
        local removedTag = nil
        local cancelledSpell = false

        local bpLib = Mock.MakeUObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
            RemoveTagFromPlayerCharacter = function(_, _, tag)
                removedTag = tag
            end,
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local spellActor = Mock.MakeUObject("BP_SpellActor_Air_1")
        local castingTag = { TagName = "Status.Casting" }
        local combatMagic = Mock.MakeUObject("CombatMagicComponent_1", {
            CurrentSpellActor = spellActor,
            CastingTag = castingTag,
            Server_CancelSpell = function()
                cancelledSpell = true
            end,
        })
        local pawn = Mock.MakeUObject("BP_PlayerCharacter_C_1")
        local activeTimeline = {
            instanceId = 1,
            spellName = "ElementalCataclysm",
            spellKey = "elementalcataclysm",
            cancelOnRelease = false,
            finished = false,
            timeline = { cues = {} },
            cueStates = {},
        }
        local state = {
            ActiveMacro = nil,
            ModifierHeld = false,
            ActiveTimelines = { activeTimeline },
            SpellRegistry = {},
            SpellChains = {},
        }
        local cfg = ConfigManager.CreateDefaultConfig()
        local debugLogs = {}
        CombatEngine.ReleaseModifierAndRevert(
            cfg, state, pawn, combatMagic,
            function() end,
            function(msg) table.insert(debugLogs, msg) end
        )

        T.AssertFalse(cancelledSpell, "Server_CancelSpell must NOT cancel an active non-cancelable QuickCast timeline")
        T.AssertNil(removedTag, "CastingTag must NOT be stripped while a non-cancelable QuickCast timeline is active")
        T.AssertEq(#state.ActiveTimelines, 1, "Non-cancelable timeline must remain active")
        T.AssertFalse(state.ActiveTimelines[1].finished, "Non-cancelable timeline must not be marked finished")
    end)

    T.Test("PreventAbilityCanceling defaults true and guards in-flight spells, montages, and non-parallel timelines", function()
        Mock.Reset()
        local cfg = ConfigManager.CreateDefaultConfig()
        T.AssertTrue(cfg.PreventAbilityCanceling, "PreventAbilityCanceling must default to true")

        local idlePawn = Mock.MakeUObject("BP_PlayerCharacter_C_1")
        local idleMagic = Mock.MakeUObject("CombatMagicComponent_1")
        local idleState = { StepInFlight = false, ActiveTimelines = {} }

        local blockedIdle, reasonIdle = CombatEngine.ShouldBlockForInFlightCast(cfg, idleState, idlePawn, idleMagic, nil)
        T.AssertFalse(blockedIdle)
        T.AssertNil(reasonIdle)

        -- 1. StepInFlight blocks
        local blockedStep, reasonStep = CombatEngine.ShouldBlockForInFlightCast(
            cfg, { StepInFlight = true }, idlePawn, idleMagic, nil)
        T.AssertTrue(blockedStep)
        T.AssertEq(reasonStep, "step-in-flight")

        -- 2. Vanilla basic attack (CurrentSpellActor / montage NOT started by mod) must NOT block
        local vanillaSpellData = Mock.MakeUObject("DA_Spell_Primary_Earth_Wand_01")
        local vanillaSpellActor = Mock.MakeUObject("BP_SpellActor_Vanilla_1", { Data = vanillaSpellData })
        local vanillaMagic = Mock.MakeUObject("CombatMagicComponent_2", {
            CurrentSpellActor = vanillaSpellActor,
        })
        local vanillaMontage = Mock.MakeUObject("AM_Vanilla_Wand_01")
        local vanillaAnimInst = Mock.MakeUObject("AnimInstance_Vanilla", {
            GetCurrentActiveMontage = function() return vanillaMontage end,
        })
        local vanillaMesh = Mock.MakeUObject("SkeletalMeshComponent_Vanilla", {
            GetAnimInstance = function() return vanillaAnimInst end,
        })
        local vanillaPawn = Mock.MakeUObject("BP_PlayerCharacter_Vanilla", { Mesh = vanillaMesh })
        local blockedVanilla, reasonVanilla = CombatEngine.ShouldBlockForInFlightCast(
            cfg, idleState, vanillaPawn, vanillaMagic, nil)
        T.AssertFalse(blockedVanilla, "vanilla basic attack must NOT block combos or Quick-Cast")
        T.AssertNil(reasonVanilla)

        -- 3. Mod-initiated spell actor blocks when Data matches ModCastInFlightSpellObj
        local modSpellData = Mock.MakeUObject("DA_Spell_Primary_Fire_03")
        local modSpellActor = Mock.MakeUObject("BP_SpellActor_Mod_1", { Data = modSpellData })
        local modMagic = Mock.MakeUObject("CombatMagicComponent_3", {
            CurrentSpellActor = modSpellActor,
        })
        local blockedActor, reasonActor = CombatEngine.ShouldBlockForInFlightCast(
            cfg, { ModCastInFlightSpellObj = modSpellData }, idlePawn, modMagic, nil)
        T.AssertTrue(blockedActor)
        T.AssertEq(reasonActor, "active-mod-spell")

        -- 4. Mod-forced montage blocks when active montage matches LastForcedMontageObj
        local modMontage = Mock.MakeUObject("AM_Mod_Custom_Cast")
        local modAnimInst = Mock.MakeUObject("AnimInstance_Mod", {
            GetCurrentActiveMontage = function() return modMontage end,
        })
        local modMesh = Mock.MakeUObject("SkeletalMeshComponent_Mod", {
            GetAnimInstance = function() return modAnimInst end,
        })
        local modPawn = Mock.MakeUObject("BP_PlayerCharacter_Mod", { Mesh = modMesh })
        local blockedMontage, reasonMontage = CombatEngine.ShouldBlockForInFlightCast(
            cfg, { LastForcedMontageObj = modMontage }, modPawn, idleMagic, nil)
        T.AssertTrue(blockedMontage)
        T.AssertEq(reasonMontage, "active-mod-montage")

        -- 5. Active non-parallel timeline blocks; parallel/finished timelines do not
        local blockedTl, reasonTl = CombatEngine.ShouldBlockForInFlightCast(
            cfg, { ActiveTimelines = { { finished = false, overlapPolicy = "replace" } } }, idlePawn, idleMagic, nil)
        T.AssertTrue(blockedTl)
        T.AssertEq(reasonTl, "active-timeline")

        local blockedParallel = CombatEngine.ShouldBlockForInFlightCast(
            cfg, { ActiveTimelines = { { finished = false, overlapPolicy = "parallel" }, { finished = true, overlapPolicy = "replace" } } },
            idlePawn, idleMagic, nil)
        T.AssertFalse(blockedParallel)

        -- 6. Parallel-policy entry bypasses block even during an active mod cast
        local parallelEntry = {
            isCustomSpell = true,
            hasTimeline = true,
            timeline = { overlapPolicy = "parallel" },
        }
        T.AssertFalse(CombatEngine.ShouldBlockForInFlightCast(cfg, { StepInFlight = true }, modPawn, modMagic, parallelEntry))

        -- 7. Feature flag off disables the guard completely
        local cfgOff = { PreventAbilityCanceling = false }
        T.AssertFalse(CombatEngine.ShouldBlockForInFlightCast(cfgOff, { StepInFlight = true }, modPawn, modMagic, nil))
    end)

    T.Test("PickWeightedMacroForElement respects weights across all rules of the same element regardless of opener spell", function()
        Mock.Reset()
        local byCat, globalMap = LoadDefaultNameMaps()
        local raw = [[{
            "rules": [
                {
                    "name": "Air Opener -> Air Blast",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Air", "spells": ["bolt", "gust"], "speed": 2.2 }
                    ]
                },
                {
                    "name": "All 4 Elemental Finishers",
                    "enabled": true,
                    "weight": 5,
                    "stages": [
                        { "category": "Air", "spells": ["slam"], "speed": 1.5 },
                        { "category": "Water", "spells": ["tsunami"], "speed": 1.5 }
                    ]
                }
            ]
        }]]
        local macros, err = RuleParser.ParseWeightedMacros(raw, byCat, globalMap, {})
        T.AssertNil(err)
        local air01 = { shortName = "DA_Spell_Primary_Air_01", spellObj = Mock.MakeUObject("DA_Spell_Primary_Air_01"), categoryTag = "Air" }
        local air04 = { shortName = "DA_Spell_Primary_Air_04", spellObj = Mock.MakeUObject("DA_Spell_Primary_Air_04"), categoryTag = "Air" }
        local state = {
            ParsedMacros = macros,
            SpellRegistry = {
                ["da_spell_primary_air_01"] = air01,
                ["da_spell_primary_air_04"] = air04,
            },
            SpellChains = {},
        }
        local origRandom = math.random
        local ok, testErr = pcall(function()
            -- Roll 0.1 -> should pick rule #1 (weight 5 / 10)
            math.random = function() return 0.1 end
            local m1 = CombatEngine.PickWeightedMacroForElement(state, "air", "DA_Spell_Primary_Air_01")
            T.AssertNotNil(m1)
            T.AssertEq(m1.name, "Air Opener -> Air Blast")

            -- Roll 0.9 -> MUST pick rule #2 (must NOT be starved by rule #1 starting with Air_01!)
            math.random = function() return 0.9 end
            local m2 = CombatEngine.PickWeightedMacroForElement(state, "air", "DA_Spell_Primary_Air_01")
            T.AssertNotNil(m2)
            T.AssertEq(m2.name, "All 4 Elemental Finishers")
        end)
        math.random = origRandom
        if not ok then error(testErr) end
    end)

    T.Test("RuleParser speed multipliers, varied speed, and spell name map edge cases", function()
        T.AssertNear(RuleParser.ParseSpeedMultiplier("150%"), 1.5, 1e-6)
        T.AssertNear(RuleParser.ParseSpeedMultiplier("200"), 2.0, 1e-6)
        T.AssertNear(RuleParser.ParseSpeedMultiplier("0.5"), 1.0, 1e-6)
        T.AssertNear(RuleParser.ComputeVariedSpeed(1.0, 20), 1.0, 1e-6)
        T.AssertNear(RuleParser.ComputeVariedSpeed(1.5, 0), 1.5, 1e-6)
        local varied = RuleParser.ComputeVariedSpeed(1.5, 50)
        T.AssertTrue(varied >= 1.0 and varied <= 2.0)

        local byCatEmpty, globalEmpty = RuleParser.ParseSpellNameMap("")
        T.AssertEq(next(byCatEmpty), nil)
        T.AssertEq(next(globalEmpty), nil)

        local byCat, globalMap = RuleParser.ParseSpellNameMap("*.wave = DA_Wave # comment\nbolt = DA_Bolt\nAir.surge = DA_Surge\n")
        T.AssertEq(globalMap["wave"], "DA_Wave")
        T.AssertEq(globalMap["bolt"], "DA_Bolt")
        T.AssertEq(byCat["air"]["surge"], "DA_Surge")

        local discovered = { ["da_discovered_01"] = "DA_Discovered_01" }
        local macros = RuleParser.ParseWeightedMacros(
            '{"rules":[{"name":"Mix","weight":1,"stages":[{"category":"Air","spells":["wave","da_discovered_01",""]}]}]}',
            byCat, globalMap, discovered
        )
        T.AssertEq(#macros, 1)
        T.AssertEq(macros[1].stages[1].steps[1].assetName, "DA_Wave")
        T.AssertEq(macros[1].stages[1].steps[2].assetName, "DA_Discovered_01")
    end)
end)
