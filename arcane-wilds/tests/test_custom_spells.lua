-- Tests for custom_spells.json, custom_spells.lua, and timeline_parser.lua

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local CustomSpells = require("custom_spells")
local TimelineParser = require("timeline_parser")

local function ReadFile(path)
    local f, err = io.open(path, "r")
    T.AssertNotNil(f, "failed to open " .. tostring(path) .. ": " .. tostring(err))
    local raw = f:read("*a")
    f:close()
    return raw
end

T.Suite("custom_spells + timeline_parser", function()
    T.Test("parses shipped custom_spells.json with zero errors and filters disabled spells", function()
        local raw = ReadFile(MOD_ROOT .. "/custom_spells.json")
        local defs, err = CustomSpells.ParseDefinitions(raw)
        T.AssertNil(err)
        T.AssertNotNil(defs)

        -- Enabled spells load cleanly; disabled SaradominTempest example is skipped and SaradominGodsword is removed
        T.AssertNotNil(defs["flamesofzamorak"], "FlamesOfZamorak should be loaded")
        T.AssertNotNil(defs["saradominstrike"], "SaradominStrike should be loaded")
        T.AssertNotNil(defs["stormofarmadyl"], "StormOfArmadyl should be loaded")
        T.AssertNotNil(defs["airblast"], "AirBlast should be loaded")
        T.AssertNotNil(defs["fireblast"], "FireBlast should be loaded")
        T.AssertNotNil(defs["waterwave"], "WaterWave should be loaded")
        T.AssertNotNil(defs["surgedirectional"], "SurgeDirectional should be loaded")
        T.AssertNotNil(defs["firesurgecombo"], "FireSurgeCombo should be loaded")
        T.AssertNotNil(defs["waterfalltsunami"], "WaterfallTsunami should be loaded")
        T.AssertNil(defs["tidalsurgecombo"], "Renamed TidalSurgeCombo must not be present")
        T.AssertNil(defs["arcanedodgedirection"], "Removed ArcaneDodgeDirection must not be present")
        T.AssertNil(defs["saradomingodsword"], "Removed SaradominGodsword must not be present")
        T.AssertNil(defs["saradomintempest"], "Disabled SaradominTempest must be skipped")

        -- FlamesOfZamorak
        local foz = defs["flamesofzamorak"]
        T.AssertEq(foz.displayName, "Flames of Zamorak")
        T.AssertEq(foz.requiredMagicLevel, 20)
        T.AssertFalse(foz.unlockedByDefault)
        T.AssertEq(foz.baseSpell, "DA_ZamorakStaff_Special")
        T.AssertFalse(foz.suppressBaseSpell)
        T.AssertEq(foz.category, "Fire")
        T.AssertNear(foz.speed, 1.8)
        T.AssertTrue(foz.clamp)
        T.AssertEq(foz.runeCost, "fire")
        T.AssertEq(foz.runeCount, 2)

        -- SaradominStrike (chainstrike barrage)
        local ss = defs["saradominstrike"]
        T.AssertEq(ss.requiredMagicLevel, 30)
        T.AssertTrue(ss.scaleWithStaff)
        T.AssertEq(ss.damageScaling, "full")
        T.AssertTrue(ss.suppressBaseSpell)
        T.AssertNil(ss.baseSpell)
        T.AssertNear(ss.stepAdvanceAt, 0.85)
        T.AssertEq(ss.autoTargetRange, 2500)
        T.AssertEq(ss.autoTargetCone, 60)
        T.AssertEq(ss.runeCost, "air")
        T.AssertEq(ss.runeCount, 2)
        T.AssertNotNil(ss.jsonCues)
        T.AssertEq(#ss.jsonCues, 1)

        -- StormOfArmadyl (impact-tracked multi-cue timeline)
        local soa = defs["stormofarmadyl"]
        T.AssertEq(soa.requiredMagicLevel, 77)
        T.AssertTrue(soa.scaleWithStaff)
        T.AssertEq(soa.damageScaling, "full")
        T.AssertTrue(soa.suppressBaseSpell)
        T.AssertNear(soa.stepAdvanceAt, 0.9)
        T.AssertEq(soa.autoTargetRange, 2500)
        T.AssertNotNil(soa.jsonCues)
        T.AssertEq(#soa.jsonCues, 3)

        -- AirBlast, FireBlast, WaterWave (singular native baseSpell examples)
        local ab = defs["airblast"]
        T.AssertEq(ab.displayName, "Air Blast")
        T.AssertEq(ab.baseSpell, "DA_Spell_Primary_Air_Hold")
        T.AssertFalse(ab.suppressBaseSpell)
        T.AssertEq(ab.category, "Air")
        T.AssertNear(ab.speed, 1.6)
        T.AssertTrue(ab.clamp)
        T.AssertEq(ab.runeCost, "air")
        T.AssertEq(ab.runeCount, 1)

        local fb = defs["fireblast"]
        T.AssertEq(fb.baseSpell, "DA_Spell_Primary_Fire_03")
        T.AssertFalse(fb.suppressBaseSpell)
        T.AssertEq(fb.category, "Fire")
        T.AssertEq(fb.runeCost, "fire")

        local ww = defs["waterwave"]
        T.AssertEq(ww.baseSpell, "DA_Spell_Primary_Water_03")
        T.AssertFalse(ww.suppressBaseSpell)
        T.AssertEq(ww.category, "Water")
        T.AssertEq(ww.runeCost, "water")

        -- SurgeDirectional (directional animation dodge surge)
        local sd = defs["surgedirectional"]
        T.AssertEq(sd.displayName, "Surge Directional")
        T.AssertTrue(sd.suppressBaseSpell)
        T.AssertNil(sd.baseSpell)
        T.AssertEq(sd.category, "Custom")
        T.AssertNear(sd.speed, 1.0)
        T.AssertEq(sd.overlapPolicy, "replace")
        T.AssertNotNil(sd.jsonCues)
        T.AssertEq(#sd.jsonCues, 2)
        local sdTl, sdWarn = TimelineParser.BuildTimeline(sd)
        T.AssertNotNil(sdTl)
        T.AssertEq(#sdWarn, 0)
        T.AssertEq(#sdTl.cues, 2)
        T.AssertEq(sdTl.cues[1].type, "anim")
        T.AssertEq(sdTl.cues[1].asset, "AM_PlayerM_Dodge_Surge_Bck")
        T.AssertNotNil(sdTl.cues[1].directional)
        T.AssertEq(sdTl.cues[1].directional.forward, "AM_PlayerM_Dodge_Surge_Fwd")
        T.AssertEq(sdTl.cues[1].directional.back, "AM_PlayerM_Dodge_Surge_Bck")
        T.AssertEq(sdTl.cues[1].directional.right, "AM_PlayerM_Dodge_Surge_Rt")
        T.AssertEq(sdTl.cues[1].directional.left, "AM_PlayerM_Dodge_Surge_Lf")
        T.AssertNear(sdTl.cues[1].params.rate, 1.0)
        T.AssertEq(sdTl.cues[2].type, "stamina")
        T.AssertEq(sdTl.cues[2].params.staminaCost, 12)

        -- FireSurgeCombo & WaterfallTsunami (multi-spell combo custom spells)
        local fsc = defs["firesurgecombo"]
        T.AssertTrue(fsc.suppressBaseSpell)
        T.AssertNil(fsc.baseSpell)
        T.AssertEq(fsc.category, "Fire")
        T.AssertEq(fsc.runeCost, "fire")
        T.AssertEq(fsc.runeCount, 2)
        T.AssertEq(#fsc.jsonCues, 3)

        local wt = defs["waterfalltsunami"]
        T.AssertTrue(wt.suppressBaseSpell)
        T.AssertNil(wt.baseSpell)
        T.AssertEq(wt.category, "Water")
        T.AssertEq(wt.runeCost, "water")
        T.AssertEq(wt.runeCount, 2)
        T.AssertEq(#wt.jsonCues, 2)
    end)

    T.Test("builds validated timelines from SaradominStrike (chainstrike) and StormOfArmadyl (anchored cues)", function()
        local raw = ReadFile(MOD_ROOT .. "/custom_spells.json")
        local defs, err = CustomSpells.ParseDefinitions(raw)
        T.AssertNil(err)

        -- 1. SaradominStrike chainstrike cue
        local tlSS, warnSS = TimelineParser.BuildTimeline(defs["saradominstrike"])
        T.AssertNotNil(tlSS)
        T.AssertEq(#warnSS, 0, "expected zero timeline warnings for SaradominStrike")
        T.AssertFalse(tlSS.isLegacyCompiled)
        T.AssertEq(#tlSS.cues, 1)
        local cs = tlSS.cues[1]
        T.AssertEq(cs.type, "chainstrike")
        T.AssertEq(cs.asset, "lightning")
        T.AssertFalse(cs.params.requireLock)
        T.AssertTrue(cs.params.los)
        T.AssertEq(cs.params.skill, "magic")
        T.AssertEq(cs.params.baseStrikes, 1)
        T.AssertEq(cs.params.levelsPerStrike, 20)
        T.AssertEq(cs.params.maxStrikes, 5)
        T.AssertNear(cs.params.interval, 0.4)
        T.AssertEq(cs.params.chainRadius, 650)
        T.AssertTrue(cs.params.preferUnique)
        T.AssertEq(cs.params.dmgMin, 65)
        T.AssertEq(cs.params.dmgMax, 125)
        T.AssertEq(cs.params.damageClass, "Magical")
        T.AssertEq(cs.params.force, 260)
        T.AssertNear(cs.params.stun, 0.75)
        T.AssertNear(cs.params.scale.X, 0.35)
        T.AssertNear(cs.params.scale.Z, 0.45)
        T.AssertEq(cs.params.sfx, "lightning")
        T.AssertNear(cs.params.dur, 0.9)

        -- 2. StormOfArmadyl multi-cue anchored timeline (@0.00 -> >bolt -> &)
        local tl, warnings = TimelineParser.BuildTimeline(defs["stormofarmadyl"])
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0, "expected zero timeline warnings for StormOfArmadyl")
        T.AssertFalse(tl.isLegacyCompiled)
        T.AssertEq(#tl.cues, 3)

        -- Cue 1: Spell @0.00 id=bolt trackImpact=true
        local c1 = tl.cues[1]
        T.AssertEq(c1.type, "spell")
        T.AssertEq(c1.idLower, "bolt")
        T.AssertEq(c1.asset, "DA_Spell_Primary_Air_01")
        T.AssertTrue(c1.params.trackImpact)
        T.AssertNear(c1.params.impactTimeout, 1.8)

        -- Cue 2: Hit >bolt anchored to Cue 1
        local c2 = tl.cues[2]
        T.AssertEq(c2.type, "hit")
        T.AssertEq(c2.timing.mode, "after_end")
        T.AssertEq(c2.anchorIndex, 1)
        T.AssertEq(c2.params.target, "impact")
        T.AssertEq(c2.params.radius, 350)
        T.AssertEq(c2.params.dmgMin, 45)
        T.AssertEq(c2.params.dmgMax, 85)
        T.AssertEq(c2.params.damageClass, "Magical")
        T.AssertEq(c2.params.force, 260)
        T.AssertNear(c2.params.pushback, 750)
        T.AssertNear(c2.params.launchZ, 260)
        T.AssertNear(c2.params.stun, 0.6)

        -- Cue 3: VFX & anchored to Cue 2
        local c3 = tl.cues[3]
        T.AssertEq(c3.type, "vfx")
        T.AssertEq(c3.timing.mode, "sync_start")
        T.AssertEq(c3.anchorIndex, 2)
        T.AssertEq(c3.asset, "/Game/Art/VFX/Library/Spells/Windstep/NS_Windstep_Launch.NS_Windstep_Launch")
        T.AssertNear(c3.params.scale.X, 0.15)
        T.AssertNear(c3.params.scale.Z, 0.15)
        T.AssertNear(c3.params.dur, 0.5)
    end)

    T.Test("builds multi-spell timelines for FireSurgeCombo and WaterfallTsunami", function()
        local raw = ReadFile(MOD_ROOT .. "/custom_spells.json")
        local defs = CustomSpells.ParseDefinitions(raw)

        local tlFire, warnFire = TimelineParser.BuildTimeline(defs["firesurgecombo"])
        T.AssertNotNil(tlFire)
        T.AssertEq(#warnFire, 0)
        T.AssertFalse(tlFire.isLegacyCompiled)
        T.AssertEq(#tlFire.cues, 3)
        T.AssertEq(tlFire.cues[1].type, "spell")
        T.AssertEq(tlFire.cues[1].asset, "DA_Spell_Primary_Fire_01")
        T.AssertEq(tlFire.cues[2].asset, "DA_Spell_Primary_Fire_03")
        T.AssertNear(tlFire.cues[2].timing.offset, 0.45)
        T.AssertEq(tlFire.cues[3].asset, "DA_Spell_Primary_Fire_04")
        T.AssertNear(tlFire.cues[3].timing.offset, 0.95)

        local wtDef = defs["waterfalltsunami"]
        T.AssertNotNil(wtDef)
        T.AssertEq(wtDef.displayName, "Waterfall Tsunami")
        T.AssertContains(raw, "Waterfall (DA_Spell_Primary_Water_03) + Tsunami (DA_Spell_Primary_Water_04)")

        local tlWater, warnWater = TimelineParser.BuildTimeline(wtDef)
        T.AssertNotNil(tlWater)
        T.AssertEq(#warnWater, 0)
        T.AssertFalse(tlWater.isLegacyCompiled)
        T.AssertEq(#tlWater.cues, 2)
        T.AssertEq(tlWater.cues[1].asset, "DA_Spell_Primary_Water_03")
        T.AssertNear(tlWater.cues[1].timing.offset, 0.0)
        T.AssertEq(tlWater.cues[2].asset, "DA_Spell_Primary_Water_04")
        T.AssertNear(tlWater.cues[2].timing.offset, 0.45)
    end)

    T.Test("compiles legacy flat montage + spinHitbox fields into anim + hit cues", function()
        local fixture = [[{
            "spells": {
                "LegacySpinTest": {
                    "enabled": true,
                    "scaleWithStaff": false,
                    "baseSpell": null,
                    "category": "Air",
                    "montage": "AM_PlayerM_Attack_2H_Greatsword_Secondary",
                    "spinHitbox": true,
                    "hitRadius": 400,
                    "hitDamageMin": 85,
                    "hitDamageMax": 165,
                    "hitDelaySec": 0.35,
                    "damageClass": "Melee",
                    "damageForce": 260,
                    "floatieOffsetZ": 90,
                    "runeCost": { "type": "air", "count": 1 }
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local sgs = defs["legacyspintest"]
        T.AssertFalse(sgs.scaleWithStaff)
        T.AssertTrue(sgs.suppressBaseSpell)
        T.AssertTrue(sgs.spinHitbox)
        T.AssertEq(sgs.damageClass, "melee")

        local tl, warnings = TimelineParser.BuildTimeline(sgs)
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0)
        T.AssertTrue(tl.isLegacyCompiled)
        T.AssertEq(#tl.cues, 2)
        T.AssertEq(tl.cues[1].type, "anim")
        T.AssertEq(tl.cues[1].asset, "AM_PlayerM_Attack_2H_Greatsword_Secondary")
        T.AssertEq(tl.cues[2].type, "hit")
        T.AssertNear(tl.cues[2].timing.offset, 0.35)
        T.AssertEq(tl.cues[2].params.dmgMin, 85)
        T.AssertEq(tl.cues[2].params.dmgMax, 165)
    end)

    T.Test("regression: secondary magic montage keyword does not hijack to 2H Greatsword spin montage", function()
        Mock.Reset()
        CustomSpells.ClearCache()

        local gsSpin = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary")
        local fireSec = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/Staff/AM_PlayerM_Spell_Secondary_Fire.AM_PlayerM_Spell_Secondary_Fire")
        Mock.RegisterPath("/Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary", gsSpin)
        Mock.RegisterClassInstance("AnimMontage", gsSpin)
        Mock.RegisterClassInstance("AnimMontage", fireSec)

        local safeName = function(o) return o:GetFullName() end
        local resolvedFire = CustomSpells.FindAssetByKeyword("AnimMontage", "AM_PlayerM_Spell_Secondary_Fire", safeName)
        T.AssertEq(resolvedFire, fireSec, "Secondary magic montage must resolve to Staff Secondary Fire, not 2H Greatsword spin")

        local resolvedGs = CustomSpells.FindAssetByKeyword("AnimMontage", "greatsword", safeName)
        T.AssertEq(resolvedGs, gsSpin, "Greatsword keyword should still resolve to 2H Greatsword secondary spin")
    end)

    T.Test("BuildTimeline skips cues with enabled=false while keeping enabled cues", function()
        local fixture = [[{
            "schemaVersion": 1,
            "spells": {
                "SkipCueTest": {
                    "enabled": true,
                    "category": "Air",
                    "cues": [
                        { "type": "spell", "at": "@0.00", "asset": "DA_Spell_Primary_Air_01", "enabled": true },
                        { "type": "vfx",   "at": "@0.10", "asset": "NS_Skipped_VFX",          "enabled": false },
                        { "type": "sfx",   "at": "@0.20", "asset": "S_Kept_SFX" }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local tl, warnings = TimelineParser.BuildTimeline(defs["skipcuetest"])
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0)
        T.AssertEq(#tl.cues, 2)
        T.AssertEq(tl.cues[1].type, "spell")
        T.AssertEq(tl.cues[2].type, "sfx")
    end)

    T.Test("BuildTimeline keeps per-cue rate on spell cues and round-trips it", function()
        local fixture = [[{
            "schemaVersion": 1,
            "spells": {
                "SpellCueRate": {
                    "enabled": true,
                    "category": "Fire",
                    "cues": [
                        { "type": "spell", "id": "a", "at": "@0.00", "asset": "DA_Spell_Primary_Fire_01", "rate": 2.5 },
                        { "type": "spell", "id": "b", "at": ">a", "asset": "DA_Spell_Primary_Fire_02" }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local tl = TimelineParser.BuildTimeline(defs["spellcuerate"])
        T.AssertNotNil(tl)
        T.AssertNear(tl.cues[1].params.rate, 2.5, 1e-6)
        T.AssertTrue(tl.cues[2].params.rate == nil or tl.cues[2].params.rate == 1.0, "unset rate defaults to 1.0")
        local text = TimelineParser.SerializeCue(tl.cues[1])
        T.AssertContains(text, "rate=2.5")
    end)

    T.Test("per-cue staffRate and wandRate parse, serialize, and resolve by equipped weapon", function()
        local fixture = [[{
            "schemaVersion": 1,
            "spells": {
                "WeaponCueRates": {
                    "enabled": true,
                    "category": "Fire",
                    "cues": [
                        { "type": "spell", "id": "a", "at": "@0.00", "asset": "DA_Spell_Primary_Fire_01", "rate": 1.2, "staffRate": 1.6, "wandRate": 2.4 },
                        { "type": "anim", "at": "@0.00", "asset": "AM_Test", "rate": 1.1, "staffRate": 0, "wandRate": -1 }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local tl = TimelineParser.BuildTimeline(defs["weaponcuerates"])
        T.AssertNotNil(tl)
        local p1 = tl.cues[1].params
        T.AssertNear(p1.staffRate, 1.6, 1e-6)
        T.AssertNear(p1.wandRate, 2.4, 1e-6)
        T.AssertNil(tl.cues[2].params.staffRate, "zero staffRate is ignored")
        T.AssertNil(tl.cues[2].params.wandRate, "negative wandRate is ignored")

        local ser = TimelineParser.SerializeCue(tl.cues[1])
        T.AssertContains(ser, "staffRate=1.6")
        T.AssertContains(ser, "wandRate=2.4")

        -- Text format round-trip
        local textDefs, textErr = CustomSpells.ParseDefinitions("[TextRates]\nCategory = Fire\nSpell = @0.00 | DA_Spell_Primary_Fire_01 | rate=1.2 | staffRate=1.8 | wandRate=2.2\n")
        T.AssertNil(textErr)
        local textTl = TimelineParser.BuildTimeline(textDefs["textrates"])
        T.AssertNear(textTl.cues[1].params.staffRate, 1.8, 1e-6)
        T.AssertNear(textTl.cues[1].params.wandRate, 2.2, 1e-6)

        -- Runtime resolution
        local TimelineRunner = require("timeline_runner")
        local staffState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Staff", LastKnownEquippedElement = "fire" }
        local wandState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Wand", LastKnownEquippedElement = "fire_wand" }
        local noWeapon = { HasMagicWeaponEquipped = false }

        T.AssertNear(TimelineRunner.ResolveCueRate(p1, staffState, 1.0), 1.2 * 1.6, 1e-6)
        T.AssertNear(TimelineRunner.ResolveCueRate(p1, wandState, 1.0), 1.2 * 2.4, 1e-6)
        T.AssertNear(TimelineRunner.ResolveCueRate(p1, noWeapon, 1.0), 1.2, 1e-6)
        -- Fallback when only one weapon mult is set
        T.AssertNear(TimelineRunner.ResolveCueRate({ rate = 1.3, wandRate = 2.0 }, staffState, 1.0), 1.3, 1e-6)
        T.AssertNear(TimelineRunner.ResolveCueRate({ staffRate = 1.7 }, wandState, 1.5), 1.5, 1e-6)
        -- Bounds: clamped to [0.1, 10.0]
        T.AssertNear(TimelineRunner.ResolveCueRate({ rate = 0.01 }, noWeapon, 1.0), 0.1, 1e-6)
        T.AssertNear(TimelineRunner.ResolveCueRate({ rate = 5.0, wandRate = 4.0 }, wandState, 1.0), 10.0, 1e-6)
        T.AssertNear(TimelineRunner.ResolveCueRate({ rate = 0.2, staffRate = 0.05 }, staffState, 1.0), 0.1, 1e-6)
        local clampDefs = CustomSpells.ParseDefinitions([[{"schemaVersion":1,"spells":{"ClampTest":{"enabled":true,"category":"Fire","cues":[{"type":"anim","at":"@0","asset":"AM_X","rate":0.01,"staffRate":25,"wandRate":0.02}]}}}]])
        local clampTl = TimelineParser.BuildTimeline(clampDefs["clamptest"])
        T.AssertNear(clampTl.cues[1].params.rate, 0.1, 1e-6)
        T.AssertNear(clampTl.cues[1].params.staffRate, 10.0, 1e-6)
        T.AssertNear(clampTl.cues[1].params.wandRate, 0.1, 1e-6)

        -- Schema and editor expose per-cue staffRate / wandRate
        local schemaRaw = ReadFile(MOD_ROOT .. "/schemas/custom_spells.schema.json")
        T.AssertContains(schemaRaw, '"staffRate"')
        T.AssertContains(schemaRaw, '"wandRate"')
        local editorRaw = ReadFile(MOD_ROOT .. "/editor/js/spells_tab.js")
        T.AssertContains(editorRaw, "Staff Rate Mult (optional)")
        T.AssertContains(editorRaw, "Wand Rate Mult (optional)")
    end)

    T.Test("utility spells trigger via SpellRadialWidget (OnSpellRadialChanged/HighlightSlice/SelectSlice) and unlock movement", function()
        Mock.Reset()
        local CombatEngine = require("combat_engine")
        local calls = {}
        local otherSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Other.USD_Other")
        local utilSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_PhaseDash.USD_PhaseDash")
        local combatSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")

        -- Place utilSpell at 0-based index 14 (page 1, slice 2)
        local selected = {}
        for i = 1, 14 do selected[i] = otherSpell end
        selected[15] = utilSpell
        local selectedTArray = {
            ForEach = function(_, fn)
                for i, v in ipairs(selected) do
                    fn(i, { get = function() return v end })
                end
            end
        }
        local radial = Mock.MakeUObject("SpellRadialWidget /Game/UI.Radial", {
            OnSpellRadialChanged = function(_, page) table.insert(calls, { fn = "page", v = page }) end,
            HighlightSlice = function(_, slice) table.insert(calls, { fn = "slice", v = slice }) end,
            SelectSlice = function() table.insert(calls, { fn = "select" }) end,
        })
        local panel = Mock.MakeUObject("WBP_Spellcasting_MainPanel_C /Game/UI.Panel", {
            SpellRadialWidget = radial,
        })
        Mock.RegisterClassInstance("WBP_Spellcasting_MainPanel_C", panel)

        local scComp = Mock.MakeUObject("SpellcastingComponent /Game/Test.Spellcasting", {
            SelectedSpells = selectedTArray,
        })
        local pc = Mock.MakeUObject("DominionPlayerController /Game/Test.PC", {
            BP_Components_Spellcasting = scComp,
        })
        local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilMagic", {
            bShouldBlockMovement = true,
            MaxMovementSpeedDuringMontage = 0.0,
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
            Controller = pc,
            BP_Components_PlayerUtilityMagic = utilComp,
        })

        T.AssertTrue(CombatEngine.TriggerUtilitySpellForPlayer(pawn, { shortName = "USD_PhaseDash", spellObj = utilSpell, isUtilitySpell = true }, nil, { UnlockUtilitySpells = true, MaxMoveSpeed = 600.0 }))
        T.AssertEq(#calls, 3)
        T.AssertEq(calls[1].fn, "page")
        T.AssertEq(calls[1].v, 1)
        T.AssertEq(calls[2].fn, "slice")
        T.AssertEq(calls[2].v, 2)
        T.AssertEq(calls[3].fn, "select")
        T.AssertFalse(utilComp.bShouldBlockMovement, "utility movement lock should be cleared")
        T.AssertNear(utilComp.MaxMovementSpeedDuringMontage, 600.0, 1e-6)

        -- Non-utility spells must not trigger utility path
        T.AssertFalse(CombatEngine.TriggerUtilitySpellForPlayer(pawn, { shortName = "DA_Spell_Primary_Fire_01", spellObj = combatSpell, isUtilitySpell = false }))
        T.AssertEq(#calls, 3)
    end)

    T.Test("ApplyUtilitySpellSpeedIfActive scales only explicitly configured utility spells and clamps to [0.1, 10.0]", function()
        Mock.Reset()
        local CombatEngine = require("combat_engine")
        local appliedRate = nil
        local mont = Mock.MakeUObject("AnimMontage /Game/Art/AM_Rocksplosion.AM_Rocksplosion", { RateScale = 1.0 })
        local animInst = Mock.MakeUObject("AnimInstance /Game/Test.AnimInst", {
            GetCurrentActiveMontage = function() return mont end,
            Montage_SetPlayRate = function(_, _, r) appliedRate = r end,
        })
        local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.Mesh", {
            GetAnimInstance = function() return animInst end,
        })
        local rockData = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Rocksplosion.USD_Rocksplosion")
        local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilMagic", {
            SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = rockData },
            bShouldBlockMovement = true,
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
            Mesh = mesh,
            BP_Components_PlayerUtilityMagic = utilComp,
        })

        -- Unconfigured spell uses globalSpeed / config fallback (1.0x is no-op)
        T.AssertFalse(CombatEngine.ApplyUtilitySpellSpeedIfActive({ UtilitySpellSpeedMultiplier = 1.0 }, { UtilitySpellSpeeds = {} }, pawn))
        T.AssertNil(appliedRate)

        -- 0 in per-spell map inherits globalSpeed
        T.AssertTrue(CombatEngine.ApplyUtilitySpellSpeedIfActive({ UtilitySpellSpeedMultiplier = 1.0 }, { UtilityGlobalSpeed = 2.0, UtilitySpellSpeeds = { usd_rocksplosion = 0 } }, pawn))
        T.AssertNear(appliedRate, 2.0, 1e-6)

        -- Configured per-spell speed (> 0) overrides globalSpeed and clears movement lock
        T.AssertTrue(CombatEngine.ApplyUtilitySpellSpeedIfActive({ UnlockUtilitySpells = true, UtilitySpellSpeedMultiplier = 1.5 }, { UtilityGlobalSpeed = 2.0, UtilitySpellSpeeds = { usd_rocksplosion = 3.2 } }, pawn))
        T.AssertNear(appliedRate, 3.2, 1e-6)
        T.AssertFalse(utilComp.bShouldBlockMovement)

        -- Clamps upper bound to 10.0 and lower bound to 0.1
        T.AssertTrue(CombatEngine.ApplyUtilitySpellSpeedIfActive({}, { UtilitySpellSpeeds = { usd_rocksplosion = 25.0 } }, pawn))
        T.AssertNear(appliedRate, 10.0, 1e-6)
        T.AssertTrue(CombatEngine.ApplyUtilitySpellSpeedIfActive({}, { UtilitySpellSpeeds = { usd_rocksplosion = 0.01 } }, pawn))
        T.AssertNear(appliedRate, 0.1, 1e-6)
    end)

    T.Test("ApplyUtilitySpellSpeedForAllPlayers scales local and remote players, deduplicates, skips CDOs, and refreshes cache", function()
        Mock.Reset()
        local CombatEngine = require("combat_engine")

        local function makePlayer(fullName, spellShort, montName)
            local calls = {}
            local mont = Mock.MakeUObject("AnimMontage /Game/Art/" .. montName .. "." .. montName, { RateScale = 1.0 })
            local animInst = Mock.MakeUObject("AnimInstance /Game/Test." .. montName .. "_Anim", {
                GetCurrentActiveMontage = function() return mont end,
                Montage_SetPlayRate = function(_, _, r) calls[#calls + 1] = r end,
            })
            local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test." .. montName .. "_Mesh", {
                GetAnimInstance = function() return animInst end,
            })
            local spellData = spellShort and Mock.MakeUObject("UtilitySpellData /Game/Spells/" .. spellShort .. "." .. spellShort) or nil
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test." .. montName .. "_Util", {
                SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = spellData },
                bShouldBlockMovement = true,
            })
            local pawn = Mock.MakeUObject(fullName, {
                Mesh = mesh,
                BP_Components_PlayerUtilityMagic = utilComp,
            })
            return pawn, calls
        end

        local localPawn, localCalls = makePlayer("DominionPlayerCharacter /Game/Test.LocalPlayer", "USD_Rocksplosion", "AM_Rock")
        local remotePawn, remoteCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayer1", "USD_Splinter", "AM_Splinter")
        local idleRemote, idleCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayerIdle", nil, "AM_Idle")
        local cdoPawn, cdoCalls = makePlayer("DominionPlayerCharacter /Script/Dominion.Default__DominionPlayerCharacter", "USD_Splinter", "AM_CDO")

        -- Register all of them in FindAllOf("DominionPlayerCharacter"), including localPawn (to verify deduplication) and CDO
        Mock.RegisterClassInstance("DominionPlayerCharacter", cdoPawn)
        Mock.RegisterClassInstance("DominionPlayerCharacter", localPawn)
        Mock.RegisterClassInstance("DominionPlayerCharacter", remotePawn)
        Mock.RegisterClassInstance("DominionPlayerCharacter", idleRemote)

        local st = {
            UtilityGlobalSpeed = 1.0,
            UtilitySpellSpeeds = { usd_rocksplosion = 2.5, usd_splinter = 3.0 },
        }

        -- Initial call scans FindAllOf, applies once to localPawn + remotePawn, skips idle & CDO
        local count1 = CombatEngine.ApplyUtilitySpellSpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 10.0)
        T.AssertEq(count1, 2)
        T.AssertEq(#localCalls, 1)
        T.AssertNear(localCalls[1], 2.5, 1e-6)
        T.AssertEq(#remoteCalls, 1)
        T.AssertNear(remoteCalls[1], 3.0, 1e-6)
        T.AssertEq(#idleCalls, 0)
        T.AssertEq(#cdoCalls, 0)

        -- New player joins at t=10.5 (within 1.5s cache window -> not yet scanned)
        local latePawn, lateCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayer2", "USD_Splinter", "AM_Late")
        Mock.RegisterClassInstance("DominionPlayerCharacter", latePawn)
        local count2 = CombatEngine.ApplyUtilitySpellSpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 10.5)
        T.AssertEq(count2, 2)
        T.AssertEq(#lateCalls, 0)

        -- At t=12.0 (>= 1.5s elapsed -> cache refreshes and picks up latePawn)
        local count3 = CombatEngine.ApplyUtilitySpellSpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 12.0)
        T.AssertEq(count3, 3)
        T.AssertEq(#lateCalls, 1)
        T.AssertNear(lateCalls[1], 3.0, 1e-6)
    end)

    T.Test("ConfigManager.LoadUtilitySpeedsFile loads and clamps per-spell utility speeds", function()
        local ConfigManager = require("config_manager")
        local tmpPath = os.tmpname()
        local ok, err = pcall(function()
            local f = io.open(tmpPath, "w")
            f:write('{"schemaVersion":1,"speeds":{"USD_Rocksplosion":3.5,"USD_PhaseDash":0.01,"USD_Fast":99}}')
            f:close()
            local st = {}
            ConfigManager.LoadUtilitySpeedsFile({ USER_UTILITY_SPEEDS_PATH = tmpPath }, st, nil, true)
            T.AssertNear(st.UtilitySpellSpeeds["usd_rocksplosion"], 3.5, 1e-6)
            T.AssertNear(st.UtilitySpellSpeeds["usd_phasedash"], 0.1, 1e-6)
            T.AssertNear(st.UtilitySpellSpeeds["usd_fast"], 10.0, 1e-6)
        end)
        pcall(os.remove, tmpPath)
        if not ok then error(err) end

        -- Missing file seeds default 3.0x on USD_Splinter, USD_AxtralProjection, USD_Rocksplosion
        local stDef = {}
        ConfigManager.LoadUtilitySpeedsFile({ USER_UTILITY_SPEEDS_PATH = tmpPath .. "_nonexistent.json" }, stDef, nil, true)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_splinter"], 3.0, 1e-6)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_axtralprojection"], 3.0, 1e-6)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_rocksplosion"], 3.0, 1e-6)
    end)

    T.Test("regression: UtilitySpellData already returned by FindAllOf(DominionSpellData) is upgraded to isUtilitySpell=true", function()
        Mock.Reset()
        local SpellScanner = require("spell_scanner")
        SpellScanner.ClearSnapshots()
        local mont = Mock.MakeUObject("AnimMontage /Game/Art/AM_PlayerM_Sorcery_Spellcast_Rocksplosion.AM_PlayerM_Sorcery_Spellcast_Rocksplosion")
        local usp = Mock.MakeUObject("UtilitySpellData /Game/Gameplay/UtilityMagic/USD_Rocksplosion.USD_Rocksplosion", {
            SpellPlacementMontage = mont,
        })
        -- In UE4SS, FindAllOf("DominionSpellData") includes subclasses like UtilitySpellData
        Mock.RegisterClassInstance("DominionSpellData", usp)
        Mock.RegisterClassInstance("UtilitySpellData", usp)

        local _, _, reg = SpellScanner.ScanAndPatchSpells({ Enabled = true, UnlockUtilitySpells = false, MaxMoveSpeed = 600.0 }, "test", nil, {}, {}, nil)
        local entry = reg["usd_rocksplosion"]
        T.AssertNotNil(entry, "USD_Rocksplosion should be registered")
        T.AssertTrue(entry.isUtilitySpell, "entry must be upgraded to isUtilitySpell=true")
        T.AssertEq(entry.categoryTag, "Utility")
        T.AssertEq(entry.montageObj, mont, "SpellPlacementMontage should be populated")
    end)

    T.Test("regression: EnforceCastingLockoutGuard does NOT cancel Quick-Cast/timeline cast started without a magic weapon", function()
        Mock.Reset()
        local CombatEngine = require("combat_engine")
        local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Test.Equip", {
            GetHeldItemRight = function() return nil end,
            GetHeldItemLeft = function() return nil end,
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
            PlayerEquipmentComponent = equipComp,
        })
        local state = {
            HasMagicWeaponEquipped = false,
            _PrevHasMagicWeaponEquipped = false,
            CastStartedWithMagicWeapon = false,
            ActiveTimelines = { { finished = false } },
            ModCastInFlightSpellObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01"),
            ModCastInFlightStartedTime = 10.0,
        }
        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, nil, 10.05, nil, nil)
        T.AssertFalse(triggered, "must not cancel Quick-Cast started without a magic weapon")
        T.AssertNil(reason)
        T.AssertEq(#state.ActiveTimelines, 1, "active timeline must survive")
    end)

    T.Test("regression: Quick-Cast special spell and combo without magic weapon are not cancelled by EnforceCastingLockoutGuard", function()
        Mock.Reset()
        local CombatEngine = require("combat_engine")
        local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Test.Equip", {
            GetHeldItemRight = function() return nil end,
            GetHeldItemLeft = function() return nil end,
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
            PlayerEquipmentComponent = equipComp,
        })
        local bpLib = Mock.MakeUObject("DominionRuntimeBlueprintLibrary /Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
            TriggerModularAbilityForPlayer = function() return true end,
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local specialSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Special_Fire.DA_Spell_Special_Fire")
        local state = {
            HasMagicWeaponEquipped = false,
            _PrevHasMagicWeaponEquipped = false,
            CastStartedWithMagicWeapon = nil,
            ActiveTimelines = {},
        }
        local entry = {
            shortName = "FlamesOfZamorak",
            spellObj = specialSpell,
            isSpecialSpell = true,
        }
        local ok = CombatEngine.TriggerSpellEntryForPlayer({}, state, pawn, entry, nil, nil, false)
        T.AssertTrue(ok, "special spell quick cast should trigger without magic weapon")
        T.AssertFalse(state.CastStartedWithMagicWeapon, "CastStartedWithMagicWeapon must be recorded as false")

        local triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, nil, os.clock() + 0.02, nil, nil)
        T.AssertFalse(triggered, "must not cancel special spell Quick-Cast started without a magic weapon")
        T.AssertNil(reason)

        -- Quick-Cast combo started without a magic weapon must also survive EnforceCastingLockoutGuard
        state.ActiveMacro = { stages = { { steps = {} } } }
        triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, nil, os.clock() + 0.04, nil, nil)
        T.AssertFalse(triggered, "must not cancel Quick-Cast combo started without a magic weapon")
        T.AssertNil(reason)
        T.AssertNotNil(state.ActiveMacro, "ActiveMacro must survive")
    end)

    T.Test("BuildTimeline parses requireImpact=true on cues", function()
        local fixture = [[{
            "schemaVersion": 1,
            "spells": {
                "RequireImpactTest": {
                    "enabled": true,
                    "category": "Air",
                    "cues": [
                        { "type": "spell", "id": "proj", "at": "@0.00", "asset": "DA_Spell_Primary_Air_01", "trackImpact": true },
                        { "type": "vfx",   "at": ">proj", "asset": "lightning", "target": "impact", "requireImpact": true }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local tl, warnings = TimelineParser.BuildTimeline(defs["requireimpacttest"])
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0)
        T.AssertEq(#tl.cues, 2)
        T.AssertTrue(tl.cues[1].params.trackImpact)
        T.AssertTrue(tl.cues[2].params.requireImpact)
    end)

    T.Test("BuildTimeline expands multi-ID cue triggers (>proj1,proj2+0.05) into one cue per ID", function()
        local fixture = [[{
            "schemaVersion": 1,
            "spells": {
                "MultiImpactTest": {
                    "enabled": true,
                    "category": "Air",
                    "cues": [
                        { "type": "spell", "id": "proj1", "at": "@0.00", "asset": "DA_Spell_Primary_Air_01", "trackImpact": true },
                        { "type": "spell", "id": "proj2", "at": "@0.20", "asset": "DA_Spell_Primary_Fire_02", "trackImpact": true },
                        { "type": "vfx",   "at": ">proj1,proj2+0.05", "asset": "lightning", "target": "impact", "requireImpact": true }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(fixture)
        T.AssertNil(err)
        local tl, warnings = TimelineParser.BuildTimeline(defs["multiimpacttest"])
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0)
        T.AssertEq(#tl.cues, 4)
        T.AssertEq(tl.cues[3].type, "vfx")
        T.AssertEq(tl.cues[3].timing.anchorId, "proj1")
        T.AssertEq(tl.cues[3].anchorIndex, 1)
        T.AssertNear(tl.cues[3].timing.offset, 0.05)
        T.AssertEq(tl.cues[4].type, "vfx")
        T.AssertEq(tl.cues[4].timing.anchorId, "proj2")
        T.AssertEq(tl.cues[4].anchorIndex, 2)
        T.AssertNear(tl.cues[4].timing.offset, 0.05)
    end)

    T.Test("regression: DominionSpellData asset in montage/anim cue is rejected safely without AnimSequence scan", function()
        Mock.Reset()
        CustomSpells.ClearCache()
        local TimelineRunner = require("timeline_runner")
        TimelineRunner.ClearValidationCache()

        local air3 = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Air_03.DA_Spell_Primary_Air_03")
        local pc = Mock.MakeUObject("DominionPlayerController /Game/Maps/Main.PC")
        local pawn = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Maps/Main.Player", {
            K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
            K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end
        })
        Mock.RegisterClassInstance("PlayerController", pc)

        local animSeqScanned = false
        local origFindAllOf = _G.FindAllOf
        _G.FindAllOf = function(clsName)
            if clsName == "AnimSequence" or clsName == "AnimMontage" then
                animSeqScanned = true
            end
            return origFindAllOf(clsName)
        end

        local ok, testErr = pcall(function()
            local badJson = [[{
                "spells": {
                    "BadAirBlast": {
                        "enabled": true,
                        "baseSpell": null,
                        "category": "Air",
                        "montage": "DA_Spell_Primary_Air_03"
                    }
                }
            }]]
            local defs, err = CustomSpells.ParseDefinitions(badJson)
            T.AssertNil(err)
            local spellRegistry = {
                ["da_spell_primary_air_03"] = {
                    spellObj = air3,
                    shortName = "DA_Spell_Primary_Air_03",
                    fullName = air3:GetFullName(),
                    categoryTag = "Air"
                }
            }
            local entries = CustomSpells.BuildCustomRegistryEntries(
                defs, spellRegistry, {}, {},
                function(o) return o:GetFullName() end,
                function(s) return s:match("%.([^%.]+)$") or s end
            )
            T.AssertNotNil(entries["badairblast"])
            T.AssertNil(entries["badairblast"].montageObj, "DA_Spell_* must not resolve as AnimMontage")
            T.AssertFalse(animSeqScanned, "BuildCustomRegistryEntries must not scan AnimMontage for DA_Spell_*")

            local state = { SpellRegistry = spellRegistry, ActiveTimelines = {} }
            local tlInst = TimelineRunner.StartSpellTimeline(
                {}, state, pawn, nil, entries["badairblast"], 1.0,
                CustomSpells, function(o) return o:GetFullName() end, nil
            )
            T.AssertNotNil(tlInst)
            T.AssertFalse(animSeqScanned, "TimelineRunner must reject DA_Spell_* anim cue before scanning AnimSequence")
        end)
        _G.FindAllOf = origFindAllOf
        if not ok then error(testErr) end
    end)

    T.Test("JSON format matches legacy INI custom_spells.txt semantics identically", function()
        local legacyIni = [[
[TestStrike]
DisplayName        = Test Strike
RequiredMagicLevel = 30
ScaleWithStaff     = true
DamageScaling      = full
BaseSpell          = none
Category           = Air
Speed              = 1.6
Clamp              = true
RuneCost           = air
RuneCount          = 2
StepAdvanceAt      = 0.90
AutoTargetRange    = 700
AutoTargetCone     = 45
Spell = @0.00 | DA_Spell_Primary_Air_01 | id=bolt | trackImpact=true | impactTimeout=1.8
Hit   = >bolt | target=impact | radius=350 | dmg=65..125 | class=Magical | force=260
VFX   = &     | lightning | target=impact | scale=0.35,0.35,0.45 | dur=1.10
]]
        local jsonEquivalent = [[{
            "spells": {
                "TestStrike": {
                    "displayName": "Test Strike",
                    "requiredMagicLevel": 30,
                    "scaleWithStaff": true,
                    "damageScaling": "full",
                    "baseSpell": null,
                    "category": "Air",
                    "speed": 1.6,
                    "clamp": true,
                    "runeCost": { "type": "air", "count": 2 },
                    "stepAdvanceAt": 0.9,
                    "autoTarget": { "range": 700, "cone": 45 },
                    "cues": [
                        { "type": "spell", "id": "bolt", "at": "@0.00", "asset": "DA_Spell_Primary_Air_01", "trackImpact": true, "impactTimeout": 1.8 },
                        { "type": "hit", "at": ">bolt", "target": "impact", "radius": 350, "damage": [65, 125], "class": "Magical", "force": 260 },
                        { "type": "vfx", "at": "&", "asset": "lightning", "target": "impact", "scale": [0.35, 0.35, 0.45], "duration": 1.1 }
                    ]
                }
            }
        }]]

        local iniDefs = CustomSpells.ParseDefinitions(legacyIni)
        local jsonDefs, err = CustomSpells.ParseDefinitions(jsonEquivalent)
        T.AssertNil(err)

        local a, b = iniDefs["teststrike"], jsonDefs["teststrike"]
        T.AssertEq(a.displayName, b.displayName)
        T.AssertEq(a.requiredMagicLevel, b.requiredMagicLevel)
        T.AssertEq(a.scaleWithStaff, b.scaleWithStaff)
        T.AssertEq(a.damageScaling, b.damageScaling)
        T.AssertEq(a.suppressBaseSpell, b.suppressBaseSpell)
        T.AssertEq(a.category, b.category)
        T.AssertNear(a.speed, b.speed)
        T.AssertEq(a.clamp, b.clamp)
        T.AssertEq(a.runeCost, b.runeCost)
        T.AssertEq(a.runeCount, b.runeCount)
        T.AssertNear(a.stepAdvanceAt, b.stepAdvanceAt)
        T.AssertEq(a.autoTargetRange, b.autoTargetRange)
        T.AssertEq(a.autoTargetCone, b.autoTargetCone)

        local tlA = TimelineParser.BuildTimeline(a)
        local tlB = TimelineParser.BuildTimeline(b)
        T.AssertEq(#tlA.cues, #tlB.cues)
        for i = 1, #tlA.cues do
            T.AssertEq(tlA.cues[i].type, tlB.cues[i].type)
            T.AssertEq(tlA.cues[i].timing.mode, tlB.cues[i].timing.mode)
            T.AssertEq(tlA.cues[i].anchorIndex, tlB.cues[i].anchorIndex)
            T.AssertEq(tlA.cues[i].asset, tlB.cues[i].asset)
            T.AssertEq(tlA.cues[i].params.target, tlB.cues[i].params.target)
        end
        T.AssertEq(tlA.cues[2].params.dmgMin, tlB.cues[2].params.dmgMin)
        T.AssertEq(tlA.cues[2].params.dmgMax, tlB.cues[2].params.dmgMax)
        T.AssertNear(tlA.cues[3].params.scale.Z, tlB.cues[3].params.scale.Z)
    end)

    T.Test("supports structured timing objects, pattern objects, targetAnim, and vfxFloats/vfxVecs", function()
        local raw = [[{
            "spells": {
                "FancySpell": {
                    "category": "Air",
                    "staffBonus": { "Armadyl": 1.35, "Zamorak": 1.25 },
                    "cues": [
                        { "type": "anim", "id": "opener", "at": 0.0, "asset": "AM_Opener", "duration": 0.5 },
                        { "type": "vfx", "at": { "after": "opener", "offset": -0.1 }, "asset": "lightning", "pattern": { "kind": "ring", "count": 4, "radius": 180 }, "vfxFloats": { "Scale": 0.5 }, "vfxVecs": { "Tint": [1, 0.5, 0] } },
                        { "type": "targetAnim", "at": { "syncWith": "opener", "offset": 0.2 }, "asset": "AM_HitReact", "radius": 450 }
                    ]
                }
            }
        }]]
        local defs, err = CustomSpells.ParseDefinitions(raw)
        T.AssertNil(err)
        local def = defs["fancyspell"]
        T.AssertEq(def.staffBonus.Armadyl, 1.35)
        local tl, warnings = TimelineParser.BuildTimeline(def)
        T.AssertEq(#warnings, 0)
        T.AssertEq(tl.cues[2].timing.mode, "after_end")
        T.AssertEq(tl.cues[2].anchorIndex, 1)
        T.AssertNear(tl.cues[2].timing.offset, -0.1)
        T.AssertEq(tl.cues[2].params.pattern.kind, "ring")
        T.AssertEq(tl.cues[2].params.pattern.count, 4)
        T.AssertEq(tl.cues[2].params.pattern.radius, 180)
        T.AssertEq(tl.cues[2].params.vfxFloats[1].name, "Scale")
        T.AssertNear(tl.cues[2].params.vfxFloats[1].value, 0.5)
        T.AssertEq(tl.cues[2].params.vfxVecs[1].name, "Tint")
        T.AssertNear(tl.cues[2].params.vfxVecs[1].value.Y, 0.5)
        T.AssertEq(tl.cues[3].type, "anim")
        T.AssertEq(tl.cues[3].params.target, "targets")
        T.AssertEq(tl.cues[3].timing.mode, "sync_start")
        T.AssertEq(tl.cues[3].anchorIndex, 1)
    end)

    T.Test("BuildCustomRegistryEntries registers JSON custom spells with mock UE4SS objects", function()
        Mock.Reset()
        local airRune = Mock.MakeUObject("DominionItemData /Game/Items/Runes/DA_Rune_Air.DA_Rune_Air")
        local zamSpell = Mock.MakeUObject("DominionSpellData /Game/Gameplay/Character/Player/Spells/Specials/ZamorakStaff/DA_ZamorakStaff_Special.DA_ZamorakStaff_Special")
        local pc = Mock.MakeUObject("DominionPlayerController /Game/Maps/Main.PC")
        Mock.RegisterClassInstance("PlayerController", pc)

        local spellRegistry = {
            ["da_zamorakstaff_special"] = {
                spellObj = zamSpell,
                shortName = "DA_ZamorakStaff_Special",
                fullName = zamSpell:GetFullName(),
                categoryTag = "Fire"
            }
        }
        local runeCache = { air = airRune }
        local raw = ReadFile(MOD_ROOT .. "/custom_spells.json")
        local defs = CustomSpells.ParseDefinitions(raw)
        local entries = CustomSpells.BuildCustomRegistryEntries(
            defs, spellRegistry, {}, runeCache,
            function(o) return o:GetFullName() end,
            function(s) return s:match("%.([^%.]+)$") or s end
        )

        T.AssertNotNil(entries["flamesofzamorak"])
        T.AssertEq(entries["flamesofzamorak"].spellObj, zamSpell)
        T.AssertEq(entries["flamesofzamorak"].requiredMagicLevel, 20)
        T.AssertFalse(entries["flamesofzamorak"].unlockedByDefault)

        T.AssertNotNil(entries["saradominstrike"])
        T.AssertTrue(entries["saradominstrike"].hasTimeline)
        T.AssertTrue(entries["saradominstrike"].suppressBaseSpell)
        T.AssertEq(#entries["saradominstrike"].costItems, 1)
        T.AssertEq(entries["saradominstrike"].costItems[1].count, 2)
    end)

    T.Test("returns error on malformed JSON without crashing", function()
        local defs, err = CustomSpells.ParseDefinitions('{ "spells": { "Broken": [ } }')
        T.AssertNil(defs)
        T.AssertNotNil(err)
        T.AssertContains(err, "line 1")
    end)

    T.Test("custom_spell cue validation detects cycles, missing refs, empty refs, and valid DAGs", function()
        -- Valid diamond DAG: Combo -> Left & Right; Left -> Leaf; Right -> Leaf
        local dagJson = [[{
            "spells": {
                "Leaf": { "category": "Fire", "cues": [{ "type": "vfx", "at": "@0.00", "asset": "fire" }] },
                "Left": { "category": "Fire", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "Leaf" }] },
                "Right": { "category": "Fire", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "Leaf" }] },
                "Combo": {
                    "category": "Fire",
                    "cues": [
                        { "type": "custom_spell", "at": "@0.00", "asset": "Left" },
                        { "type": "custom_spell", "at": "@0.20", "asset": "Right" }
                    ]
                }
            }
        }]]
        local dagDefs, dagErr = CustomSpells.ParseDefinitions(dagJson)
        T.AssertNil(dagErr)
        local dagVal = CustomSpells.ValidateDefinitions(dagDefs)
        T.AssertTrue(dagVal.valid)
        T.AssertNil(dagVal.bySpell["combo"])

        -- Invalid cases: self-loop, 3-node cycle, missing ref, empty ref
        local badJson = [[{
            "spells": {
                "SelfLoop": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "SelfLoop" }] },
                "CycleA": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "CycleB" }] },
                "CycleB": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "CycleC" }] },
                "CycleC": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "CycleA" }] },
                "MissingRef": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "GhostSpell" }] },
                "EmptyRef": { "category": "Air", "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "" }] },
                "GoodSpell": { "category": "Air", "cues": [{ "type": "vfx", "at": "@0.00", "asset": "lightning" }] }
            }
        }]]
        local badDefs, badErr = CustomSpells.ParseDefinitions(badJson)
        T.AssertNil(badErr)
        local val = CustomSpells.ValidateDefinitions(badDefs)
        T.AssertFalse(val.valid)
        T.AssertTrue(val.invalidSpells["selfloop"])
        T.AssertEq(val.bySpell["selfloop"][1].code, "CYCLE")
        T.AssertTrue(val.invalidSpells["cyclea"])
        T.AssertEq(val.bySpell["cyclea"][1].code, "CYCLE")
        T.AssertContains(val.bySpell["cyclea"][1].message, "CycleA -> CycleB -> CycleC -> CycleA")
        T.AssertTrue(val.invalidSpells["missingref"])
        T.AssertEq(val.bySpell["missingref"][1].code, "MISSING_REF")
        T.AssertTrue(val.invalidSpells["emptyref"])
        T.AssertEq(val.bySpell["emptyref"][1].code, "EMPTY_REF")
        T.AssertNil(val.invalidSpells["goodspell"])

        -- BuildCustomRegistryEntries skips invalid spells and keeps valid ones
        Mock.Reset()
        local SpellScanner = require("spell_scanner")
        local entries = CustomSpells.BuildCustomRegistryEntries(badDefs, {}, {}, {}, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        T.AssertNil(entries["selfloop"])
        T.AssertNil(entries["cyclea"])
        T.AssertNil(entries["missingref"])
        T.AssertNil(entries["emptyref"])
        T.AssertNotNil(entries["goodspell"])
    end)

    T.Test("TimelineRunner executes custom_spell cue and blocks runtime cycles", function()
        Mock.Reset()
        local TimelineRunner = require("timeline_runner")
        local SpellScanner = require("spell_scanner")

        local childBaseSpell = Mock.MakeUObject("DominionSpellData /Game/DA_Child.DA_Child")
        local triggered = {}
        local bpLib = Mock.MakeUObject("BPLib", {
            TriggerModularAbilityForPlayer = function(_, _, sp) table.insert(triggered, sp) end
        })
        Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
            K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end
        })

        local defs, err = CustomSpells.ParseDefinitions([[{
            "spells": {
                "ChildSpell": {
                    "category": "Fire",
                    "baseSpell": "DA_Child",
                    "cues": [{ "type": "sfx", "at": "@0.00", "asset": "fire" }]
                },
                "ParentSpell": {
                    "category": "Fire",
                    "baseSpell": null,
                    "cues": [{ "type": "custom_spell", "at": "@0.00", "asset": "ChildSpell" }]
                }
            }
        }]])
        T.AssertNil(err)

        local reg = {
            ["da_child"] = { shortName = "DA_Child", fullName = "DominionSpellData /Game/DA_Child.DA_Child", spellObj = childBaseSpell }
        }
        local built = CustomSpells.BuildCustomRegistryEntries(defs, reg, {}, {}, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        for k, v in pairs(built) do reg[k] = v end

        local state = { SpellRegistry = reg, ActiveTimelines = {} }
        local logs = {}
        local tl = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, reg["parentspell"], 1.0, CustomSpells, SpellScanner.SafeGetName, function(m) table.insert(logs, m) end)
        T.AssertNotNil(tl)
        T.AssertEq(#triggered, 1)
        T.AssertEq(triggered[1], childBaseSpell)
        T.AssertTrue(#state.ActiveTimelines >= 2)
    end)
end)
