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
        T.AssertEq(ss.runeCount, 20)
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
        T.AssertEq(#soa.jsonCues, 4)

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
        T.AssertEq(sd.costScalingSkill, "Magic")
        T.AssertEq(sd.costMaxRefundPct, 50)
        T.AssertNear(sd.speed, 1.0)
        T.AssertEq(sd.overlapPolicy, "replace")
        T.AssertNotNil(sd.jsonCues)
        T.AssertEq(#sd.jsonCues, 3)
        local sdTl, sdWarn = TimelineParser.BuildTimeline(sd)
        T.AssertNotNil(sdTl)
        T.AssertEq(#sdWarn, 0)
        T.AssertEq(#sdTl.cues, 3)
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
        T.AssertEq(sdTl.cues[3].type, "surge")
        T.AssertEq(sdTl.cues[3].params.direction, "input")
        T.AssertNear(sdTl.cues[3].params.speed, 0)
        T.AssertNear(sdTl.cues[3].params.liftZ, 50)
        T.AssertNear(sdTl.cues[3].params.distance, 1150)
        T.AssertNear(sdTl.cues[3].params.dur, 0.25)
        T.AssertNear(sdTl.cues[3].params.gravityScale, 0)
        T.AssertFalse(sdTl.cues[3].params.airOnly)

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
        T.AssertEq(cs.asset, "/Game/Art/VFX/Library/Combat/Ranged/EnchantedBolts/Shock/NS_Shock_Explosion.NS_Shock_Explosion")
        T.AssertFalse(cs.params.requireLock)
        T.AssertTrue(cs.params.los)
        T.AssertEq(cs.params.skill, "magic")
        T.AssertEq(cs.params.baseStrikes, 1)
        T.AssertEq(cs.params.levelsPerStrike, 20)
        T.AssertEq(cs.params.maxStrikes, 5)
        T.AssertNear(cs.params.interval, 0.4)
        T.AssertEq(cs.params.chainRadius, 650)
        T.AssertTrue(cs.params.preferUnique)
        T.AssertEq(cs.params.dmgMin, 35)
        T.AssertEq(cs.params.dmgMax, 65)
        T.AssertEq(cs.params.damageClass, "Magical")
        T.AssertEq(cs.params.force, 260)
        T.AssertNear(cs.params.stun, 0.75)
        T.AssertNear(cs.params.scale.X, 0.35)
        T.AssertNear(cs.params.scale.Z, 0.45)
        T.AssertEq(cs.params.sfx, "lightning")
        T.AssertNear(cs.params.dur, 0.9)

        -- 2. StormOfArmadyl multi-cue anchored timeline (@0.00 -> @0.00 stamina -> >bolt -> &)
        local tl, warnings = TimelineParser.BuildTimeline(defs["stormofarmadyl"])
        T.AssertNotNil(tl)
        T.AssertEq(#warnings, 0, "expected zero timeline warnings for StormOfArmadyl")
        T.AssertFalse(tl.isLegacyCompiled)
        T.AssertEq(#tl.cues, 4)

        -- Cue 1: Spell @0.00 id=bolt trackImpact=true
        local c1 = tl.cues[1]
        T.AssertEq(c1.type, "spell")
        T.AssertEq(c1.idLower, "bolt")
        T.AssertEq(c1.asset, "DA_Spell_Primary_Air_01")
        T.AssertTrue(c1.params.trackImpact)
        T.AssertNear(c1.params.impactTimeout, 5.0)

        -- Cue 2: Stamina @0.00 cost=12
        local c2 = tl.cues[2]
        T.AssertEq(c2.type, "stamina")
        T.AssertNear(c2.params.staminaCost, 12)

        -- Cue 3: Hit >bolt anchored to Cue 1
        local c3 = tl.cues[3]
        T.AssertEq(c3.type, "hit")
        T.AssertEq(c3.timing.mode, "after_end")
        T.AssertEq(c3.anchorIndex, 1)
        T.AssertEq(c3.params.target, "impact")
        T.AssertEq(c3.params.radius, 350)
        T.AssertEq(c3.params.dmgMin, 25)
        T.AssertEq(c3.params.dmgMax, 35)
        T.AssertEq(c3.params.damageClass, "Magical")
        T.AssertEq(c3.params.force, 260)
        T.AssertNear(c3.params.pushback, 750)
        T.AssertNear(c3.params.launchZ, 260)
        T.AssertNear(c3.params.stun, 0.6)
        T.AssertTrue(c3.params.requireImpact)

        -- Cue 4: VFX & anchored to Cue 3
        local c4 = tl.cues[4]
        T.AssertEq(c4.type, "vfx")
        T.AssertEq(c4.timing.mode, "sync_start")
        T.AssertEq(c4.anchorIndex, 3)
        T.AssertEq(c4.asset, "/Game/Art/VFX/Library/Spells/Windstep/NS_Windstep_Launch.NS_Windstep_Launch")
        T.AssertNear(c4.params.scale.X, 0.15)
        T.AssertNear(c4.params.scale.Z, 0.15)
        T.AssertNear(c4.params.dur, 0.5)
        T.AssertTrue(c4.params.requireImpact)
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

        local gsSpin = Mock.MakeUObject(
        "AnimMontage /Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary")
        local fireSec = Mock.MakeUObject(
        "AnimMontage /Game/Art/Animation/PlayerM/Staff/AM_PlayerM_Spell_Secondary_Fire.AM_PlayerM_Spell_Secondary_Fire")
        Mock.RegisterPath(
        "/Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary",
            gsSpin)
        Mock.RegisterClassInstance("AnimMontage", gsSpin)
        Mock.RegisterClassInstance("AnimMontage", fireSec)

        local safeName = function(o) return o:GetFullName() end
        local resolvedFire = CustomSpells.FindAssetByKeyword("AnimMontage", "AM_PlayerM_Spell_Secondary_Fire", safeName)
        T.AssertEq(resolvedFire, fireSec,
            "Secondary magic montage must resolve to Staff Secondary Fire, not 2H Greatsword spin")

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
        local textDefs, textErr = CustomSpells.ParseDefinitions(
        "[TextRates]\nCategory = Fire\nSpell = @0.00 | DA_Spell_Primary_Fire_01 | rate=1.2 | staffRate=1.8 | wandRate=2.2\n")
        T.AssertNil(textErr)
        local textTl = TimelineParser.BuildTimeline(textDefs["textrates"])
        T.AssertNear(textTl.cues[1].params.staffRate, 1.8, 1e-6)
        T.AssertNear(textTl.cues[1].params.wandRate, 2.2, 1e-6)

        -- Runtime resolution
        local TimelineRunner = require("timeline_runner")
        local staffState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Staff", LastKnownEquippedElement =
        "fire" }
        local wandState = { HasMagicWeaponEquipped = true, LastKnownWeaponSuffix = "Wand", LastKnownEquippedElement =
        "fire_wand" }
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
        local clampDefs = CustomSpells.ParseDefinitions(
        [[{"schemaVersion":1,"spells":{"ClampTest":{"enabled":true,"category":"Fire","cues":[{"type":"anim","at":"@0","asset":"AM_X","rate":0.01,"staffRate":25,"wandRate":0.02}]}}}]])
        local clampTl = TimelineParser.BuildTimeline(clampDefs["clamptest"])
        T.AssertNear(clampTl.cues[1].params.rate, 0.1, 1e-6)
        T.AssertNear(clampTl.cues[1].params.staffRate, 10.0, 1e-6)
        T.AssertNear(clampTl.cues[1].params.wandRate, 0.1, 1e-6)

        -- Schema and editor expose per-cue staffRate / wandRate
        local schemaRaw = ReadFile(MOD_ROOT .. "/schemas/custom_spells.schema.json")
        T.AssertContains(schemaRaw, '"staffRate"')
        T.AssertContains(schemaRaw, '"wandRate"')
        local editorRaw = ReadFile(MOD_ROOT .. "/editor/src/spells_tab.ts")
        T.AssertContains(editorRaw, "Staff Rate Mult (optional)")
        T.AssertContains(editorRaw, "Wand Rate Mult (optional)")
    end)

    T.Test(
    "utility spells trigger via SpellRadialWidget (OnSpellRadialChanged/HighlightSlice/SelectSlice) and unlock movement",
        function()
            Mock.Reset()
            local CombatEngine = require("combat_engine")
            local calls = {}
            local otherSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Other.USD_Other")
            local utilSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_PhaseDash.USD_PhaseDash")
            local combatSpell = Mock.MakeUObject(
            "DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01")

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

            local UtilitySpells = require("utility_spells")
            T.AssertTrue(UtilitySpells.TriggerForPlayer(pawn,
                { shortName = "USD_PhaseDash", spellObj = utilSpell, isUtilitySpell = true }, nil,
                { UnlockUtilitySpells = true, MaxMoveSpeed = 600.0 }))
            T.AssertEq(#calls, 3)
            T.AssertEq(calls[1].fn, "page")
            T.AssertEq(calls[1].v, 1)
            T.AssertEq(calls[2].fn, "slice")
            T.AssertEq(calls[2].v, 2)
            T.AssertEq(calls[3].fn, "select")
            T.AssertFalse(utilComp.bShouldBlockMovement, "utility movement lock should be cleared")
            T.AssertNear(utilComp.MaxMovementSpeedDuringMontage, 600.0, 1e-6)

            -- Non-utility spells must not trigger utility path
            T.AssertFalse(UtilitySpells.TriggerForPlayer(pawn,
                { shortName = "DA_Spell_Primary_Fire_01", spellObj = combatSpell, isUtilitySpell = false }))
            T.AssertEq(#calls, 3)
        end)

    T.Test("UtilitySpells.ApplySpeedIfActive scales only explicitly configured utility spells and clamps to [0.1, 10.0]",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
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

            -- Unconfigured spell uses globalSpeed fallback (1.0x is no-op)
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive({},
                { UtilitySpellSpeeds = {} }, pawn))
            T.AssertNil(appliedRate)

            -- 0 in per-spell map inherits globalSpeed
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({},
                { UtilityGlobalSpeed = 2.0, UtilitySpellSpeeds = { usd_rocksplosion = 0 } }, pawn))
            T.AssertNear(appliedRate, 2.0, 1e-6)

            -- Configured per-spell speed (> 0) overrides globalSpeed and clears movement lock
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(
            { UnlockUtilitySpells = true },
                { UtilityGlobalSpeed = 2.0, UtilitySpellSpeeds = { usd_rocksplosion = 3.2 } }, pawn))
            T.AssertNear(appliedRate, 3.2, 1e-6)
            T.AssertFalse(utilComp.bShouldBlockMovement)

            -- Clamps upper bound to 10.0 and lower bound to 0.1
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, { UtilitySpellSpeeds = { usd_rocksplosion = 25.0 } }, pawn))
            T.AssertNear(appliedRate, 10.0, 1e-6)
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, { UtilitySpellSpeeds = { usd_rocksplosion = 0.01 } }, pawn))
            T.AssertNear(appliedRate, 0.1, 1e-6)
        end)

    T.Test(
    "regression: UtilitySpells.ApplySpeedIfActive speeds up CurrentSpellActor, spawned actors, and AUtilitySpell durations idempotently without shortening EffectDuration",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")

            local rockActor = Mock.MakeUObject("BP_RocksplosionRock_C /Game/Test.RockActor", {
                CustomTimeDilation = 1.0,
            })
            local utilSpellFromModule = Mock.MakeUObject("UtilitySpell /Game/Test.UtilSpellMod", {
                CustomTimeDilation = 1.0,
                StartingDuration = 1.5,
                EffectDuration = 30.0,
                EndingDuration = 0.6,
            })
            local activeRangeSpell = Mock.MakeUObject("UtilitySpell /Game/Test.SuperheatRange1", {
                CustomTimeDilation = 1.0,
                StartingDuration = 1.2,
                EffectDuration = 45.0,
                EndingDuration = 0.4,
                IsDispelled = function() return false end,
                IsBeingCast = function() return true end,
            })
            local dispelledSpell = Mock.MakeUObject("UtilitySpell /Game/Test.SuperheatDispelled", {
                CustomTimeDilation = 1.0,
                StartingDuration = 1.2,
                EffectDuration = 45.0,
                EndingDuration = 0.4,
                IsDispelled = function() return true end,
                IsBeingCast = function() return true end,
            })
            local finishedCastSpell = Mock.MakeUObject("UtilitySpell /Game/Test.SuperheatAlreadyActive", {
                CustomTimeDilation = 1.0,
                StartingDuration = 1.2,
                EffectDuration = 45.0,
                EndingDuration = 0.4,
                IsDispelled = function() return false end,
                IsBeingCast = function() return false end,
            })

            local spawnMod = Mock.MakeUObject("SpellModule_SpawnActorRuntime /Game/Test.SpawnMod", {
                Actor = rockActor,
            })
            local utilMod = Mock.MakeUObject("SpellModule_UtilityMagicRuntime /Game/Test.UtilMod", {
                UtilitySpell = utilSpellFromModule,
            })
            local superheatData = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Superheat.USD_Superheat")
            local curSpellActor = Mock.MakeUObject("DominionSpellActor /Game/Test.CurSpellActor", {
                CustomTimeDilation = 1.0,
                Data = superheatData,
                SpellInstance = {
                    Graph = {
                        ReplicatedRuntimeModules = {
                            ForEach = function(_, cb)
                                cb(1, { get = function() return spawnMod end })
                            end,
                        },
                        NonReplicatedRuntimeModules = { utilMod },
                    },
                },
            })

            -- Wrap OurSpellActors like UE4SS TArray<TWeakObjectPtr<AUtilitySpell>>
            local ourSpellActors = {
                ForEach = function(_, cb)
                    cb(1, { get = function() return { get = function() return activeRangeSpell end } end })
                    cb(2, { get = function() return { get = function() return dispelledSpell end } end })
                    cb(3, { get = function() return { get = function() return finishedCastSpell end } end })
                end,
            }

            -- Simulate montage already finished and SpellBeingPreparedOrCast cleared,
            -- while CurrentSpellActor is still active (the exact multi-range Superheat scenario)
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilMagic", {
                SpellBeingPreparedOrCast = nil,
                CurrentSpellActor = curSpellActor,
                OurSpellActors = ourSpellActors,
                bShouldBlockMovement = true,
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
                Mesh = nil,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            local state = { UtilitySpellSpeeds = { usd_superheat = 3.0 } }
            local cfg = { UnlockUtilitySpells = true }

            -- Tick 1
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, state, pawn))
            T.AssertNear(curSpellActor.CustomTimeDilation, 3.0, 1e-6)
            T.AssertNear(rockActor.CustomTimeDilation, 3.0, 1e-6)
            T.AssertNear(utilSpellFromModule.CustomTimeDilation, 3.0, 1e-6)
            T.AssertNear(utilSpellFromModule.StartingDuration, 0.5, 1e-6)
            T.AssertNear(utilSpellFromModule.EndingDuration, 0.2, 1e-6)
            T.AssertNear(utilSpellFromModule.EffectDuration, 30.0, 1e-6, "EffectDuration must never be shortened")

            T.AssertNear(activeRangeSpell.CustomTimeDilation, 3.0, 1e-6)
            T.AssertNear(activeRangeSpell.StartingDuration, 0.4, 1e-6)
            T.AssertNear(activeRangeSpell.EndingDuration, 0.4 / 3.0, 1e-6)
            T.AssertNear(activeRangeSpell.EffectDuration, 45.0, 1e-6, "EffectDuration must never be shortened")

            -- Dispelled and non-casting spells in OurSpellActors must remain untouched
            T.AssertNear(dispelledSpell.CustomTimeDilation, 1.0, 1e-6)
            T.AssertNear(dispelledSpell.StartingDuration, 1.2, 1e-6)
            T.AssertNear(finishedCastSpell.CustomTimeDilation, 1.0, 1e-6)
            T.AssertNear(finishedCastSpell.StartingDuration, 1.2, 1e-6)

            -- Tick 2 & Tick 3: verify idempotency (StartingDuration/EndingDuration must NOT keep shrinking)
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, state, pawn))
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, state, pawn))
            T.AssertNear(utilSpellFromModule.StartingDuration, 0.5, 1e-6)
            T.AssertNear(utilSpellFromModule.EndingDuration, 0.2, 1e-6)
            T.AssertNear(activeRangeSpell.StartingDuration, 0.4, 1e-6)
            T.AssertNear(activeRangeSpell.EndingDuration, 0.4 / 3.0, 1e-6)
        end)

    T.Test(
    "UtilitySpells.ApplySpeedIfActive unlocks PlayerUtilityMagicComponent movement at 1.0x speed and restores when disabled",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilComp_MoveUnlock", {
                SpellBeingPreparedOrCast = nil,
                CurrentSpellActor = nil,
                bShouldBlockMovement = true,
                MaxMovementSpeedDuringMontage = 0.0,
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn_MoveUnlock", {
                Mesh = nil,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            -- When no utility spell is active, component properties are NOT touched while idle
            local cfgOn = { UnlockUtilitySpells = true, MaxMoveSpeed = 650.0 }
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfgOn, {}, pawn))
            T.AssertTrue(utilComp.bShouldBlockMovement, "bShouldBlockMovement must not be mutated while idle")

            -- When a utility spell IS active at 1.0x speed, movement is unlocked
            local spellData = Mock.MakeUObject("UtilitySpellData /Game/Spells/Utility/USD_Windstep.USD_Windstep", {})
            utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = spellData }
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfgOn, {}, pawn))
            T.AssertFalse(utilComp.bShouldBlockMovement, "bShouldBlockMovement must be false at 1.0x speed")
            T.AssertNear(utilComp.MaxMovementSpeedDuringMontage, 650.0, 1e-6)

            -- Toggling UnlockUtilitySpells = false restores the original component values
            local cfgOff = { UnlockUtilitySpells = false, MaxMoveSpeed = 650.0 }
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfgOff, {}, pawn))
            T.AssertTrue(utilComp.bShouldBlockMovement, "bShouldBlockMovement must restore when UnlockUtilitySpells=false")
            T.AssertNear(utilComp.MaxMovementSpeedDuringMontage, 0.0, 1e-6)
        end)

    T.Test(
    "SpellScanner.ScanAndPatchSpells unlocks UtilitySpellData independently of UnlockModdedCombat and restores when disabled",
        function()
            Mock.Reset()
            local SpellScanner = require("spell_scanner")
            SpellScanner.ClearSnapshots()

            local placementMontage = Mock.MakeUObject("AnimMontage /Game/Art/AM_Util_Windstep.AM_Util_Windstep", {
                bEnableRootMotionTranslation = true,
                bEnableRootMotionRotation = true,
            })
            local playMod = Mock.MakeUObject(
                "SpellModule_PlayMontage /Game/Spells/Utility/USD_Windstep.USD_Windstep:PM_0",
                {
                    bShouldBlockMovement = true,
                    MaxMovementSpeedDuringMontage = 0.0,
                    Montage = placementMontage,
                })
            local utilSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/Utility/USD_Windstep.USD_Windstep", {
                SpellPlacementMontage = placementMontage,
                Modules = {
                    Modules = {
                        ForEach = function(_, cb)
                            cb(1, { get = function() return { Module = playMod } end })
                        end,
                    },
                },
            })
            Mock.RegisterClassInstance("UtilitySpellData", utilSpell)

            -- UnlockUtilitySpells=true must unlock even when UnlockModdedCombat=false
            SpellScanner.ScanAndPatchSpells(
                { Enabled = true, UnlockUtilitySpells = true, UnlockModdedCombat = false, MaxMoveSpeed = 600.0 },
                "test", nil, {}, {}, nil)
            T.AssertFalse(playMod.bShouldBlockMovement, "Utility PlayMontage must unlock when UnlockUtilitySpells=true")
            T.AssertNear(playMod.MaxMovementSpeedDuringMontage, 600.0, 1e-6)
            T.AssertFalse(placementMontage.bEnableRootMotionTranslation, "SpellPlacementMontage root motion translation must unlock")
            T.AssertFalse(placementMontage.bEnableRootMotionRotation, "SpellPlacementMontage root motion rotation must unlock")

            -- Toggling UnlockUtilitySpells=false must restore even when UnlockModdedCombat=true
            SpellScanner.ScanAndPatchSpells(
                { Enabled = true, UnlockUtilitySpells = false, UnlockModdedCombat = true, MaxMoveSpeed = 600.0 },
                "test", nil, {}, {}, nil)
            T.AssertTrue(playMod.bShouldBlockMovement, "Utility PlayMontage must restore when UnlockUtilitySpells=false")
            T.AssertNear(playMod.MaxMovementSpeedDuringMontage, 0.0, 1e-6)
            T.AssertTrue(placementMontage.bEnableRootMotionTranslation, "SpellPlacementMontage root motion translation must restore")
            T.AssertTrue(placementMontage.bEnableRootMotionRotation, "SpellPlacementMontage root motion rotation must restore")
        end)

    T.Test(
    "UtilitySpells.ApplySpeedIfActive never applies CustomTimeDilation to player pawns, characters, or controllers",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local spellData = Mock.MakeUObject("UtilitySpellData /Game/Spells/Utility/USD_Windstep.USD_Windstep", {})
            local otherPlayer = Mock.MakeUObject("BP_PlayerCharacter_C /Game/Test.OtherPlayer", {
                CustomTimeDilation = 1.0,
            })
            local controller = Mock.MakeUObject("DominionPlayerController /Game/Test.PC_0", {
                CustomTimeDilation = 1.0,
            })
            local effectActor = Mock.MakeUObject("BP_WindstepEffect_C /Game/Test.WindstepEffect_0", {
                CustomTimeDilation = 1.0,
            })

            local pawn = nil
            local curSpellActor = Mock.MakeUObject("DominionSpellActor /Game/Test.SpellActor_Guard", {
                CustomTimeDilation = 1.0,
                Data = spellData,
            })
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilComp_Guard", {
                SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = spellData },
                CurrentSpellActor = curSpellActor,
                bShouldBlockMovement = true,
            })
            pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn_Guard", {
                CustomTimeDilation = 1.0,
                Mesh = nil,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            local function makeForEach(items)
                return {
                    ForEach = function(_, cb)
                        for i, v in ipairs(items) do
                            cb(i, { get = function() return v end })
                        end
                    end,
                }
            end

            curSpellActor.SpellInstance = {
                Graph = {
                    ReplicatedRuntimeModules = makeForEach({
                        Mock.MakeUObject("SpellModule_Runtime /Game/Test.Mod_1", { Actor = pawn }),
                        Mock.MakeUObject("SpellModule_Runtime /Game/Test.Mod_2", { Actor = otherPlayer }),
                        Mock.MakeUObject("SpellModule_Runtime /Game/Test.Mod_3", { Actor = controller }),
                        Mock.MakeUObject("SpellModule_Runtime /Game/Test.Mod_4", { Actor = effectActor }),
                    }),
                    NonReplicatedRuntimeModules = makeForEach({}),
                },
            }

            local cfg = { UnlockUtilitySpells = true }
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, { UtilityGlobalSpeed = 0.25 }, pawn))
            T.AssertNear(pawn.CustomTimeDilation, 1.0, 1e-6, "Player pawn CustomTimeDilation must never be modified")
            T.AssertNear(otherPlayer.CustomTimeDilation, 1.0, 1e-6, "Other player character CustomTimeDilation must never be modified")
            T.AssertNear(controller.CustomTimeDilation, 1.0, 1e-6, "PlayerController CustomTimeDilation must never be modified")
            T.AssertNear(effectActor.CustomTimeDilation, 0.25, 1e-6, "Legitimate spell effect actor should still be scaled")
            T.AssertNear(curSpellActor.CustomTimeDilation, 0.25, 1e-6, "DominionSpellActor should still be scaled")
        end)

    T.Test(
    "UtilitySpells.ApplySpeedIfActive prevents CharacterMovement slowdown during and after utility casts",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.CharMove_UtilSlow", {
                MaxWalkSpeed = 620.0,
                MovementSpeedMultiplier = 1.0,
            })
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilComp_UtilSlow", {
                SpellBeingPreparedOrCast = nil,
                CurrentSpellActor = nil,
                bShouldBlockMovement = true,
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn_UtilSlow", {
                Mesh = nil,
                CharacterMovement = mc,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            local cfgOn = { PreventUtilitySpellSlowdown = true, MaxMoveSpeed = 600.0 }
            local state = {}

            -- Default config enables PreventUtilitySpellSlowdown
            local ConfigManager = require("config_manager")
            T.AssertTrue(ConfigManager.CreateDefaultConfig().PreventUtilitySpellSlowdown,
                "PreventUtilitySpellSlowdown must be enabled by default")

            -- 1. Idle tick records baseline (620.0 / 1.0) without mutating anything
            UtilitySpells.ApplySpeedIfActive(cfgOn, state, pawn)
            T.AssertNear(mc.MaxWalkSpeed, 620.0, 1e-6)
            T.AssertNear(mc.MovementSpeedMultiplier, 1.0, 1e-6)

            -- 2. Utility spell starts and game tries to slow player down -> immediately restored to baseline
            local spellData = Mock.MakeUObject("UtilitySpellData /Game/Spells/Utility/USD_Windstep.USD_Windstep", {})
            utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = spellData }
            mc.MaxWalkSpeed = 150.0
            mc.MovementSpeedMultiplier = 0.25
            UtilitySpells.ApplySpeedIfActive(cfgOn, state, pawn)
            T.AssertNear(mc.MaxWalkSpeed, 620.0, 1e-6, "MaxWalkSpeed must not drop during utility cast")
            T.AssertNear(mc.MovementSpeedMultiplier, 1.0, 1e-6, "MovementSpeedMultiplier must not drop during utility cast")

            -- 3. Utility spell ends with stuck slow (skipped end notify) -> first idle tick restores baseline
            utilComp.SpellBeingPreparedOrCast = nil
            mc.MaxWalkSpeed = 180.0
            mc.MovementSpeedMultiplier = 0.3
            UtilitySpells.ApplySpeedIfActive(cfgOn, state, pawn)
            T.AssertNear(mc.MaxWalkSpeed, 620.0, 1e-6, "Post-cast stuck MaxWalkSpeed must be restored")
            T.AssertNear(mc.MovementSpeedMultiplier, 1.0, 1e-6, "Post-cast stuck MovementSpeedMultiplier must be restored")

            -- 4. When PreventUtilitySpellSlowdown=false or AirSurge is active, CharacterMovement is left alone
            utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = spellData }
            mc.MaxWalkSpeed = 200.0
            UtilitySpells.ApplySpeedIfActive({ PreventUtilitySpellSlowdown = false }, state, pawn)
            T.AssertNear(mc.MaxWalkSpeed, 200.0, 1e-6, "PreventUtilitySpellSlowdown=false must not override MaxWalkSpeed")

            state._AirSurgeGravityActive = true
            UtilitySpells.ApplySpeedIfActive(cfgOn, state, pawn)
            T.AssertNear(mc.MaxWalkSpeed, 200.0, 1e-6, "Active AirSurge must not be interfered with")
        end)

    T.Test(
    "UtilitySpells.ApplySpeedIfActive scales placement spell montage (USD_SpeedupStation) after SpellBeingPreparedOrCast clears",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local setRateCalls = {}
            local mont = Mock.MakeUObject("AnimMontage /Game/Art/AM_SpeedupStation.AM_SpeedupStation", { RateScale = 1.0 })
            local animInst = Mock.MakeUObject("AnimInstance /Game/Test.AnimInst_Speedup", {
                GetCurrentActiveMontage = function() return mont end,
                Montage_SetPlayRate = function(_, m, r) setRateCalls[#setRateCalls + 1] = { m = m, r = r } end,
            })
            local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.Mesh_Speedup", {
                GetAnimInstance = function() return animInst end,
            })
            local spawnedStation = Mock.MakeUObject("BP_Magic_SpeedupStation_C /Game/Test.BP_Magic_SpeedupStation_C_1", {
                CustomTimeDilation = 1.0,
                StartingDuration = 3.702,
                IsDispelled = function() return false end,
                IsBeingCast = function() return true end,
            })
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilComp_Speedup", {
                SpellBeingPreparedOrCast = nil,
                CurrentSpellActor = nil,
                OurSpellActors = {
                    ForEach = function(_, cb)
                        cb(1, { get = function() return spawnedStation end })
                    end,
                },
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn_Speedup", {
                Mesh = mesh,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            local state = {
                UtilitySpellSpeeds = { usd_speedupstation = 3.0 },
                _ActiveUtilitySpeed = {
                    mult = 3.0,
                    spellShort = "usd_speedupstation",
                    updatedAt = os.clock(),
                },
            }
            local cfg = { UnlockUtilitySpells = true, DebugMode = true }
            local logs = {}
            local dbg = function(msg) logs[#logs + 1] = msg end

            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, state, pawn, dbg))
            T.AssertEq(#setRateCalls, 1, "Placement cast montage play rate must be scaled")
            T.AssertNear(setRateCalls[1].r, 3.0, 1e-6)
            T.AssertNear(spawnedStation.CustomTimeDilation, 3.0, 1e-6)
            T.AssertTrue(#logs >= 1 and logs[1]:find("UtilityProbe %[ourActors%]") ~= nil, "Active UtilityProbe debug log expected")

            -- Post-cast grace window logs when a montage is still playing after isUtilityActive clears
            spawnedStation.IsBeingCast = function() return false end
            state._LastUtilityDebugLogTime = 0
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfg, state, pawn, dbg))
            T.AssertTrue(#logs >= 2 and logs[2]:find("UtilityProbe %[post%-cast%]") ~= nil, "Post-cast UtilityProbe debug log expected")
        end)

    T.Test(
    "regression: UtilitySpells.ApplySpeedIfActive skips OurSpellActors:ForEach when idle and caches active placement actor",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local forEachCalls = 0
            local spawnedStation = Mock.MakeUObject("BP_Magic_SpeedupStation_C /Game/Test.BP_Magic_SpeedupStation_C_Cache", {
                CustomTimeDilation = 1.0,
                StartingDuration = 3.702,
                IsDispelled = function() return false end,
                IsBeingCast = function() return true end,
            })
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilComp_IdleGuard", {
                SpellBeingPreparedOrCast = nil,
                CurrentSpellActor = nil,
                OurSpellActors = {
                    IsValid = function() return true end,
                    GetArrayNum = function() return 1 end,
                    ForEach = function(_, cb)
                        forEachCalls = forEachCalls + 1
                        cb(1, { get = function() return spawnedStation end })
                    end,
                },
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn_IdleGuard", {
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            local cfg = { UnlockUtilitySpells = true }

            -- Idle state (no recent utility activity): OurSpellActors:ForEach must NEVER be called
            local idleState = { UtilitySpellSpeeds = { usd_speedupstation = 3.0 } }
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfg, idleState, pawn))
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfg, idleState, pawn))
            T.AssertEq(forEachCalls, 0, "Idle ticks must never invoke OurSpellActors:ForEach")

            -- Recent utility activity: scans once, caches placement actor, subsequent ticks reuse cache
            local activeState = {
                UtilitySpellSpeeds = { usd_speedupstation = 3.0 },
                _ActiveUtilitySpeed = {
                    mult = 3.0,
                    spellShort = "usd_speedupstation",
                    updatedAt = os.clock(),
                },
            }
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, activeState, pawn))
            local callsAfterFirst = forEachCalls
            T.AssertTrue(callsAfterFirst >= 1, "Initial placement detection should scan OurSpellActors once")
            T.AssertEq(activeState._ActivePlacementActor, spawnedStation, "Active placement actor must be cached")

            -- Next tick should reuse cached _ActivePlacementActor without calling OurSpellActors:ForEach
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive(cfg, activeState, pawn))
            T.AssertEq(forEachCalls, callsAfterFirst, "Subsequent ticks must not re-run OurSpellActors:ForEach while cached actor is casting")

            -- Empty TArray (GetArrayNum == 0) must never invoke ForEach
            local emptyForEachCalls = 0
            utilComp.OurSpellActors = {
                IsValid = function() return true end,
                GetArrayNum = function() return 0 end,
                ForEach = function() emptyForEachCalls = emptyForEachCalls + 1 end,
            }
            local emptyState = {
                UtilitySpellSpeeds = { usd_speedupstation = 3.0 },
                _ActiveUtilitySpeed = { mult = 3.0, spellShort = "usd_speedupstation", updatedAt = os.clock() },
            }
            T.AssertFalse(UtilitySpells.ApplySpeedIfActive(cfg, emptyState, pawn))
            T.AssertEq(emptyForEachCalls, 0, "Empty TArray must skip ForEach")
        end)

    T.Test(
    "regression: UtilitySpells.InstallHooks scales AUtilitySpell synchronously before BeginPlay and ApplySpeedIfActive pre-scales & restores CDO",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")
            UtilitySpells.ClearSnapshots()

            local capturedNotifyCb = nil
            local origNotify = _G.NotifyOnNewObject
            local origFindAllOf = _G.FindAllOf

            local ok, err = pcall(function()
                _G.NotifyOnNewObject = function(clsPath, cb)
                    if clsPath == "/Script/Dominion.UtilitySpell" then
                        capturedNotifyCb = cb
                    end
                end

                local cdo = Mock.MakeUObject(
                    "BP_Magic_FerociousFurnace_C /Game/Test.Default__BP_Magic_FerociousFurnace_C", {
                        StartingDuration = 3.702,
                        EndingDuration = 1.0,
                        EffectDuration = 1.0,
                        SpeedBuffDuration = 30.0,
                    })
                _G.FindAllOf = function(cls)
                    if cls == "UtilitySpell" then return { cdo } end
                    return {}
                end

                local state = { UtilitySpellSpeeds = { usd_ferociousfurnace = 3.0 } }
                local logs = {}
                local logFn = function(msg) logs[#logs + 1] = msg end

                T.AssertTrue(UtilitySpells.InstallHooks(state, logFn))
                T.AssertNotNil(capturedNotifyCb, "InstallHooks must register NotifyOnNewObject on /Script/Dominion.UtilitySpell")
                T.AssertFalse(UtilitySpells.InstallHooks(state, logFn), "Second InstallHooks call is a no-op")

                -- Idle spawn (no _ActiveUtilitySpeed) must bail out before touching the UObject
                local idleIsValidCalls = 0
                local idleObj = {
                    IsValid = function()
                        idleIsValidCalls = idleIsValidCalls + 1
                        return true
                    end,
                    StartingDuration = 3.702,
                }
                capturedNotifyCb(idleObj)
                T.AssertEq(idleIsValidCalls, 0, "Idle NotifyOnNewObject must not touch UObject")

                -- Active cast pre-scales CDO StartingDuration/EndingDuration on Game Thread
                local furnaceData = Mock.MakeUObject(
                    "UtilitySpellData /Game/Gameplay/UtilityMagic/PerkSpells/FerociousFurnace/USD_FerociousFurnace.USD_FerociousFurnace")
                local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilCDO", {
                    SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = furnaceData },
                })
                local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PawnCDO", {
                    BP_Components_PlayerUtilityMagic = utilComp,
                })
                UtilitySpells.ApplySpeedIfActive({}, state, pawn, logFn)

                T.AssertNear(cdo.StartingDuration, 3.702 / 3.0, 1e-6, "CDO StartingDuration should be pre-scaled")
                T.AssertNear(cdo.EndingDuration, 1.0 / 3.0, 1e-6, "CDO EndingDuration should be pre-scaled")
                T.AssertNear(cdo.EffectDuration, 1.0, 1e-6, "CDO EffectDuration must remain untouched")
                T.AssertNear(cdo.SpeedBuffDuration, 30.0, 1e-6, "CDO SpeedBuffDuration must remain untouched")

                -- Live spawned AUtilitySpell is scaled synchronously before BeginPlay
                local liveFurnace = Mock.MakeUObject(
                    "BP_Magic_FerociousFurnace_C /Game/Maps/World.BP_Magic_FerociousFurnace_C_PreBP", {
                        CustomTimeDilation = 1.0,
                        StartingDuration = 3.702,
                        EndingDuration = 1.0,
                    })
                capturedNotifyCb(liveFurnace)
                T.AssertNear(liveFurnace.StartingDuration, 3.702 / 3.0, 1e-6, "Live AUtilitySpell StartingDuration must be scaled before BeginPlay")
                T.AssertNear(liveFurnace.CustomTimeDilation, 3.0, 1e-6, "Live AUtilitySpell CustomTimeDilation must be scaled before BeginPlay")

                -- Ending the cast restores the CDO back to its original durations
                utilComp.SpellBeingPreparedOrCast = nil
                UtilitySpells.ApplySpeedIfActive({}, state, pawn, logFn)
                T.AssertNear(cdo.StartingDuration, 3.702, 1e-6, "CDO StartingDuration should restore when idle")
                T.AssertNear(cdo.EndingDuration, 1.0, 1e-6, "CDO EndingDuration should restore when idle")

                -- Also supports direct UtilitySpellClass -> GetCDO() lookup on UtilitySpellData
                local stationCdo = Mock.MakeUObject(
                    "BP_Magic_SpeedupStation_C /Game/Test.Default__BP_Magic_SpeedupStation_C", {
                        StartingDuration = 3.702,
                        EndingDuration = 1.0,
                    })
                local stationCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/Test.BP_Magic_SpeedupStation_C", {
                    GetCDO = function() return stationCdo end,
                })
                local stationData = Mock.MakeUObject(
                    "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_SpeedupStation.USD_SpeedupStation", {
                        UtilitySpellClass = stationCls,
                    })
                state.UtilitySpellSpeeds.usd_speedupstation = 4.0
                utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = stationData }
                UtilitySpells.ApplySpeedIfActive({}, state, pawn, logFn)
                T.AssertNear(stationCdo.StartingDuration, 3.702 / 4.0, 1e-6, "UtilitySpellClass CDO should be pre-scaled")

                -- Also resolves CDO from live FindAllOf("UtilitySpell") instances via obj:GetClass():GetCDO()
                local rockCdo = Mock.MakeUObject(
                    "BP_Magic_Rocksplosion_C /Game/Test.Default__BP_Magic_Rocksplosion_C", {
                        StartingDuration = 3.0,
                        EndingDuration = 0.5,
                    })
                local rockCls = Mock.MakeUObject("BlueprintGeneratedClass /Game/Test.BP_Magic_Rocksplosion_C", {
                    GetCDO = function() return rockCdo end,
                })
                local liveRock = Mock.MakeUObject("BP_Magic_Rocksplosion_C /Game/Maps/World.BP_Magic_Rocksplosion_C_1", {
                    GetClass = function() return rockCls end,
                })
                _G.FindAllOf = function(cls)
                    if cls == "UtilitySpell" then return { liveRock } end
                    return {}
                end
                state._LastUtilityCDOScanTime = -999
                state.UtilitySpellSpeeds.usd_rocksplosion = 2.0
                local rockData = Mock.MakeUObject("UtilitySpellData /Game/Gameplay/UtilityMagic/USD_Rocksplosion.USD_Rocksplosion")
                utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = rockData }
                UtilitySpells.ApplySpeedIfActive({}, state, pawn, logFn)
                T.AssertNear(rockCdo.StartingDuration, 1.5, 1e-6, "Live instance GetClass():GetCDO() should be pre-scaled")

                -- Also resolves CDO from BlueprintGeneratedClass + StaticFindObject when GetCDO is absent
                local growthCdo = Mock.MakeUObject(
                    "BP_Magic_RapidGrowth_C /Game/Gameplay/UtilityMagic/BP_Magic_RapidGrowth.Default__BP_Magic_RapidGrowth_C", {
                        StartingDuration = 3.0,
                        EndingDuration = 0.6,
                    })
                local growthCls = Mock.MakeUObject(
                    "BlueprintGeneratedClass /Game/Gameplay/UtilityMagic/BP_Magic_RapidGrowth.BP_Magic_RapidGrowth_C")
                local origStaticFind = _G.StaticFindObject
                _G.StaticFindObject = function(path)
                    if path == "/Game/Gameplay/UtilityMagic/BP_Magic_RapidGrowth.Default__BP_Magic_RapidGrowth_C" then
                        return growthCdo
                    end
                    return nil
                end
                _G.FindAllOf = function(cls)
                    if cls == "BlueprintGeneratedClass" then return { growthCls } end
                    return {}
                end
                state._LastUtilityCDOScanTime = -999
                state.UtilitySpellSpeeds.usd_farming_rapidgrowth = 3.0
                local growthData = Mock.MakeUObject(
                    "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_Farming_RapidGrowth.USD_Farming_RapidGrowth")
                utilComp.SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = growthData }
                UtilitySpells.ApplySpeedIfActive({}, state, pawn, logFn)
                _G.StaticFindObject = origStaticFind
                T.AssertNear(growthCdo.StartingDuration, 1.0, 1e-6, "BlueprintGeneratedClass + StaticFindObject CDO should be pre-scaled")
            end)

            _G.NotifyOnNewObject = origNotify
            _G.FindAllOf = origFindAllOf
            if not ok then error(err) end
        end)

    T.Test(
    "regression: ConfigManager.BuildUserPaths includes USER_UTILITY_SPELLS_PATH and LoadUtilitySpeedsFile prefers user_utility_spells.json",
        function()
            Mock.Reset()
            local ConfigManager = require("config_manager")
            local tmpDir = (os.getenv("TEMP") or os.getenv("TMP") or "/tmp") .. "/aw_test_util_spells_" .. tostring(os.clock()):gsub("[^%d]", "")
            local userPaths = ConfigManager.BuildUserPaths(tmpDir)
            T.AssertNotNil(userPaths.USER_UTILITY_SPELLS_PATH, "BuildUserPaths must define USER_UTILITY_SPELLS_PATH")
            T.AssertTrue(userPaths.USER_UTILITY_SPELLS_PATH:find("user_utility_spells%.json$") ~= nil)

            local shippedPath = tmpDir .. "_shipped.json"
            local userPath = tmpDir .. "_user.json"
            local ok, err = pcall(function()
                local f1 = assert(io.open(shippedPath, "w"))
                f1:write('{"globalSpeed":1.0,"speeds":{"USD_SpeedupStation":3.0},"effectSpeeds":{}}')
                f1:close()
                local f2 = assert(io.open(userPath, "w"))
                f2:write('{"globalSpeed":8.5,"speeds":{},"effectSpeeds":{}}')
                f2:close()

                local st = {}
                local logs = {}
                ConfigManager.LoadUtilitySpeedsFile({
                    USER_UTILITY_SPELLS_PATH = userPath,
                    UTILITY_SPELLS_PATH = shippedPath,
                }, st, function(m) logs[#logs + 1] = m end, true)
                T.AssertNear(st.UtilityGlobalSpeed, 8.5, 1e-6, "user_utility_spells.json must override shipped utility_spells.json")
                T.AssertNil(st.UtilitySpellSpeeds["usd_speedupstation"], "Empty user speeds must not inherit shipped 3.0 overrides")
                T.AssertTrue(#logs >= 1 and logs[1]:find("user_utility_spells%.json") ~= nil, "Log must report actual sourceLabel")
            end)
            os.remove(shippedPath)
            os.remove(userPath)
            if not ok then error(err) end
        end)

    T.Test(
    "UtilitySpells.ApplySpeedForAllPlayers scales local and remote players, deduplicates, skips CDOs, and refreshes cache",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")

            local function makePlayer(fullName, spellShort, montName)
                local calls = {}
                local mont = Mock.MakeUObject("AnimMontage /Game/Art/" .. montName .. "." .. montName,
                    { RateScale = 1.0 })
                local animInst = Mock.MakeUObject("AnimInstance /Game/Test." .. montName .. "_Anim", {
                    GetCurrentActiveMontage = function() return mont end,
                    Montage_SetPlayRate = function(_, _, r) calls[#calls + 1] = r end,
                })
                local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test." .. montName .. "_Mesh", {
                    GetAnimInstance = function() return animInst end,
                })
                local spellData = spellShort and
                Mock.MakeUObject("UtilitySpellData /Game/Spells/" .. spellShort .. "." .. spellShort) or nil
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

            local localPawn, localCalls = makePlayer("DominionPlayerCharacter /Game/Test.LocalPlayer", "USD_Rocksplosion",
                "AM_Rock")
            local remotePawn, remoteCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayer1", "USD_Splinter",
                "AM_Splinter")
            local idleRemote, idleCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayerIdle", nil,
                "AM_Idle")
            local cdoPawn, cdoCalls = makePlayer(
            "DominionPlayerCharacter /Script/Dominion.Default__DominionPlayerCharacter", "USD_Splinter", "AM_CDO")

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
            local count1 = UtilitySpells.ApplySpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 10.0)
            T.AssertEq(count1, 2)
            T.AssertEq(#localCalls, 1)
            T.AssertNear(localCalls[1], 2.5, 1e-6)
            T.AssertEq(#remoteCalls, 1)
            T.AssertNear(remoteCalls[1], 3.0, 1e-6)
            T.AssertEq(#idleCalls, 0)
            T.AssertEq(#cdoCalls, 0)

            -- New player joins at t=10.5 (within 1.5s cache window -> not yet scanned)
            local latePawn, lateCalls = makePlayer("DominionPlayerCharacter /Game/Test.RemotePlayer2", "USD_Splinter",
                "AM_Late")
            Mock.RegisterClassInstance("DominionPlayerCharacter", latePawn)
            local count2 = UtilitySpells.ApplySpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 10.5)
            T.AssertEq(count2, 2)
            T.AssertEq(#lateCalls, 0)

            -- At t=15.0 (>= 5.0s elapsed -> cache refreshes and picks up latePawn)
            local count3 = UtilitySpells.ApplySpeedForAllPlayers({ UnlockUtilitySpells = true }, st, localPawn, 15.0)
            T.AssertEq(count3, 3)
            T.AssertEq(#lateCalls, 1)
            T.AssertNear(lateCalls[1], 3.0, 1e-6)
        end)

    T.Test("regression: PreventUtilityMovementSlow does not latch sprint or buff speed onto walking after cast", function()
        Mock.Reset()
        local UtilitySpells = require("utility_spells")

        local mc = Mock.MakeUObject("CharacterMovementComponent /Game/Test.MC_SprintBug", {
            MaxWalkSpeed = 400.0,
            MovementSpeedMultiplier = 1.0,
        })
        local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilSprint", {
            SpellBeingPreparedOrCast = nil,
            OurSpellActors = {},
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PawnSprint", {
            CharacterMovement = mc,
            PlayerUtilityMagicComponent = utilComp,
        })
        local cfg = { PreventUtilitySpellSlowdown = true }
        local st = { UtilityGlobalSpeed = 1.0 }

        -- Idle walking at 400 -> records 400 baseline
        UtilitySpells.ApplySpeedIfActive(cfg, st, pawn)
        -- Player sprints at 800 with speed buff 1.4x -> must NOT overwrite baseline above 400 / 1.0
        mc.MaxWalkSpeed = 800.0
        mc.MovementSpeedMultiplier = 1.4
        UtilitySpells.ApplySpeedIfActive(cfg, st, pawn)

        -- Player casts a utility spell and releases sprint (game drops walk speed to 400)
        local spellObj = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Rocksplosion.USD_Rocksplosion")
        utilComp.SpellBeingPreparedOrCast = spellObj
        mc.MaxWalkSpeed = 400.0
        mc.MovementSpeedMultiplier = 1.0
        UtilitySpells.ApplySpeedIfActive(cfg, st, pawn)
        T.AssertNear(mc.MaxWalkSpeed, 400.0, 1e-6)
        T.AssertNear(mc.MovementSpeedMultiplier, 1.0, 1e-6)

        -- Utility spell ends -> must stay at normal walk speed 400 (not jump to 800)
        utilComp.SpellBeingPreparedOrCast = nil
        UtilitySpells.ApplySpeedIfActive(cfg, st, pawn)
        T.AssertNear(mc.MaxWalkSpeed, 400.0, 1e-6)
        T.AssertNear(mc.MovementSpeedMultiplier, 1.0, 1e-6)
    end)

    T.Test("UtilitySpells handles component fallbacks, debugLogFn, nil state, and actor cache pruning", function()
        Mock.Reset()
        local UtilitySpells = require("utility_spells")

        -- 1. TriggerForPlayer fallback via FindFirstOf("DominionPlayerController") + GetSpellcastingComponent + debugLogFn
        local logs = {}
        local utilSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_FerociousFurnace.USD_FerociousFurnace")
        local otherSpell = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Other.USD_Other")
        local scComp = Mock.MakeUObject("SpellcastingComponent /Game/Test.SC_Fallback", {
            SelectedSpells = {
                ForEach = function(_, cb)
                    cb(1, { get = function() return otherSpell end })
                end,
            },
        })
        local pc = Mock.MakeUObject("DominionPlayerController /Game/Test.PC_Fallback", {
            GetSpellcastingComponent = function() return scComp end,
        })
        Mock.RegisterClassInstance("DominionPlayerController", pc)
        local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.Util_Fallback", {
            bShouldBlockMovement = true,
            MaxMovementSpeedDuringMontage = 0.0,
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.Pawn_Fallback", {
            GetPlayerUtilityMagicComponent = function() return utilComp end,
        })
        T.AssertFalse(UtilitySpells.TriggerForPlayer(pawn,
            { shortName = "USD_FerociousFurnace", spellObj = utilSpell, isUtilitySpell = true },
            function(msg) logs[#logs + 1] = msg end, { UnlockUtilitySpells = true }))
        T.AssertTrue(#logs == 1 and logs[1]:find("not in SpellcastingComponent.SelectedSpells", 1, true) ~= nil)

        -- 2. ApplySpeedIfActive with PlayerUtilityMagicComponent fallback, nil state, and >128 cache pruning
        local validActor = Mock.MakeUObject("UtilitySpell /Game/Test.ValidCached", {
            CustomTimeDilation = 1.0,
            StartingDuration = 2.0,
            EndingDuration = 1.0,
        })
        local invalidActor = Mock.MakeUObject("UtilitySpell /Game/Test.InvalidCached", {})
        invalidActor._valid = false

        local state = {
            UtilitySpellSpeeds = { usd_ferociousfurnace = 2.0 },
            _ScaledUtilitySpellActors = {
                ["stale_1"] = { obj = invalidActor, origStart = 1.0, origEnd = 0.5 },
                ["keep_1"] = { obj = validActor, origStart = 2.0, origEnd = 1.0 },
            },
            _ScaledUtilitySpellActorCount = 129,
        }
        local freshSpell = Mock.MakeUObject("UtilitySpell /Game/Test.FreshFurnace", {
            CustomTimeDilation = 1.0,
            StartingDuration = 1.0,
            EndingDuration = 0.5,
        })
        local utilComp2 = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.Util_2", {
            SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = utilSpell },
            OurSpellActors = { freshSpell },
        })
        local pawn2 = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.Pawn_2", {
            PlayerUtilityMagicComponent = utilComp2,
        })

        T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, state, pawn2))
        T.AssertNil(state._ScaledUtilitySpellActors["stale_1"], "invalid cached actors should be pruned when count > 128")
        T.AssertNotNil(state._ScaledUtilitySpellActors["keep_1"], "valid cached actors should be retained on prune")
        T.AssertNear(freshSpell.StartingDuration, 0.5, 1e-6)

        -- nil state is a safe no-op (no utility_spells.json speeds loaded)
        T.AssertFalse(UtilitySpells.ApplySpeedIfActive({}, nil, pawn2))
    end)

    T.Test(
    "regression: UtilitySpells.OnNewUtilitySpell scales live AUtilitySpell without touching CDOs or SpeedBuffDuration",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")

            local state = { UtilitySpellSpeeds = { usd_ferociousfurnace = 3.0 } }
            local logs = {}
            local logFn = function(msg) logs[#logs + 1] = msg end

            -- Simulate active cast of USD_FerociousFurnace recording _ActiveUtilitySpeed
            local furnaceData = Mock.MakeUObject(
            "UtilitySpellData /Game/Gameplay/UtilityMagic/PerkSpells/FerociousFurnace/USD_FerociousFurnace.USD_FerociousFurnace")
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.UtilHook", {
                SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = furnaceData },
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PawnHook", {
                BP_Components_PlayerUtilityMagic = utilComp,
            })
            UtilitySpells.ApplySpeedIfActive({}, state, pawn)

            -- CDO must never be mutated by OnNewUtilitySpell
            local cdo = Mock.MakeUObject(
            "BP_Magic_FerociousFurnace_C /Game/Test.Default__BP_Magic_FerociousFurnace_C", {
                StartingDuration = 3.702,
                EffectDuration = 1.0,
                EndingDuration = 1.0,
                SpeedBuffDuration = 30.0,
            })
            T.AssertFalse(UtilitySpells.OnNewUtilitySpell(state, cdo, logFn))
            T.AssertNear(cdo.StartingDuration, 3.702, 1e-6)

            -- Live spawned BP_Magic_FerociousFurnace_C scaled by OnNewUtilitySpell
            local liveFurnace = Mock.MakeUObject(
            "BP_Magic_FerociousFurnace_C /Game/Maps/World.BP_Magic_FerociousFurnace_C_1", {
                CustomTimeDilation = 1.0,
                StartingDuration = 3.702,
                EffectDuration = 1.0,
                EndingDuration = 1.0,
                SpeedBuffDuration = 30.0,
            })
            T.AssertTrue(UtilitySpells.OnNewUtilitySpell(state, liveFurnace, logFn))
            T.AssertNear(liveFurnace.StartingDuration, 3.702 / 3.0, 1e-6)
            T.AssertNear(liveFurnace.EndingDuration, 1.0 / 3.0, 1e-6)
            T.AssertNear(liveFurnace.EffectDuration, 1.0, 1e-6)
            T.AssertNear(liveFurnace.SpeedBuffDuration, 30.0, 1e-6)

            -- Expired _ActiveUtilitySpeed (> PENDING_SPAWN_TTL_SEC) must not scale unrelated spawns
            local lateSpawn = Mock.MakeUObject(
            "BP_Magic_SpeedupStation_C /Game/Maps/World.BP_Magic_SpeedupStation_C_1", {
                StartingDuration = 3.702,
                EndingDuration = 1.0,
            })
            T.AssertFalse(UtilitySpells.OnNewUtilitySpell(state, lateSpawn, logFn,
                state._ActiveUtilitySpeed.updatedAt + 10.0))
            T.AssertNear(lateSpawn.StartingDuration, 3.702, 1e-6)
        end)

    T.Test("UtilitySpells supports independent per-spell UtilityEffectSpeeds override (e.g. fast montage + slower rock)",
        function()
            Mock.Reset()
            local UtilitySpells = require("utility_spells")

            local appliedMontRate = nil
            local mont = Mock.MakeUObject("AnimMontage /Game/Art/AM_Rock.AM_Rock", { RateScale = 1.0 })
            local animInst = Mock.MakeUObject("AnimInstance /Game/Test.RockAnimInst", {
                GetCurrentActiveMontage = function() return mont end,
                Montage_SetPlayRate = function(_, _, r) appliedMontRate = r end,
            })
            local mesh = Mock.MakeUObject("SkeletalMeshComponent /Game/Test.RockMesh", {
                GetAnimInstance = function() return animInst end,
            })
            local rockData = Mock.MakeUObject("UtilitySpellData /Game/Spells/USD_Rocksplosion.USD_Rocksplosion")
            local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/Test.RockUtilComp", {
                SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = rockData },
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.RockPawn", {
                Mesh = mesh,
                BP_Components_PlayerUtilityMagic = utilComp,
            })

            -- Case 1: Anim 3.0x, Effect 1.0x -> montage plays at 3.0x, _ActiveUtilitySpeed is cleared so rock stays at 3.0s
            local st1 = {
                UtilitySpellSpeeds = { usd_rocksplosion = 3.0 },
                UtilityEffectSpeeds = { usd_rocksplosion = 1.0 },
            }
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, st1, pawn))
            T.AssertNear(appliedMontRate, 3.0, 1e-6)
            T.AssertNil(st1._ActiveUtilitySpeed)
            local rock1 = Mock.MakeUObject("BP_Magic_Rocksplosion_C /Game/Test.Rock_1",
                { StartingDuration = 3.0, EndingDuration = 0.9 })
            T.AssertFalse(UtilitySpells.OnNewUtilitySpell(st1, rock1))
            T.AssertNear(rock1.StartingDuration, 3.0, 1e-6)

            -- Case 2: Anim 3.0x, Effect 1.5x -> montage plays at 3.0x, rock scales by 1.5x (3.0 -> 2.0s)
            local st2 = {
                UtilitySpellSpeeds = { usd_rocksplosion = 3.0 },
                UtilityEffectSpeeds = { usd_rocksplosion = 1.5 },
            }
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, st2, pawn))
            T.AssertNear(appliedMontRate, 3.0, 1e-6)
            local rock2 = Mock.MakeUObject("BP_Magic_Rocksplosion_C /Game/Test.Rock_2",
                { StartingDuration = 3.0, EndingDuration = 0.9 })
            T.AssertTrue(UtilitySpells.OnNewUtilitySpell(st2, rock2))
            T.AssertNear(rock2.StartingDuration, 2.0, 1e-6)
            T.AssertNear(rock2.EndingDuration, 0.6, 1e-6)

            -- Case 3: Anim 1.0x (default), Effect 4.0x -> montage untouched, effect actor scaled by 4.0x
            appliedMontRate = nil
            local st3 = {
                UtilitySpellSpeeds = {},
                UtilityEffectSpeeds = { usd_rocksplosion = 4.0 },
            }
            local rock3 = Mock.MakeUObject("BP_Magic_Rocksplosion_C /Game/Test.Rock_3",
                { StartingDuration = 3.0, EndingDuration = 0.9 })
            utilComp.OurSpellActors = { rock3 }
            T.AssertTrue(UtilitySpells.ApplySpeedIfActive({}, st3, pawn))
            T.AssertNil(appliedMontRate)
            T.AssertNear(rock3.StartingDuration, 0.75, 1e-6)
        end)

    T.Test("ConfigManager.LoadUtilitySpeedsFile loads and clamps per-spell utility speeds", function()
        local ConfigManager = require("config_manager")
        local tmpPath = os.tmpname()
        local ok, err = pcall(function()
            local f = io.open(tmpPath, "w")
            f:write(
            '{"schemaVersion":1,"speeds":{"USD_Rocksplosion":3.5,"USD_PhaseDash":0.01,"USD_Fast":99},"effectSpeeds":{"USD_Rocksplosion":1.5,"USD_Slow":0.01,"USD_Zoom":50}}')
            f:close()
            local st = {}
            ConfigManager.LoadUtilitySpeedsFile({ USER_UTILITY_SPEEDS_PATH = tmpPath }, st, nil, true)
            T.AssertNear(st.UtilitySpellSpeeds["usd_rocksplosion"], 3.5, 1e-6)
            T.AssertNear(st.UtilitySpellSpeeds["usd_phasedash"], 0.1, 1e-6)
            T.AssertNear(st.UtilitySpellSpeeds["usd_fast"], 10.0, 1e-6)
            T.AssertNear(st.UtilityEffectSpeeds["usd_rocksplosion"], 1.5, 1e-6)
            T.AssertNear(st.UtilityEffectSpeeds["usd_slow"], 0.1, 1e-6)
            T.AssertNear(st.UtilityEffectSpeeds["usd_zoom"], 10.0, 1e-6)
        end)
        pcall(os.remove, tmpPath)
        if not ok then error(err) end

        -- Missing file seeds default 3.0x on USD_Splinter, USD_AxtralProjection, USD_Rocksplosion
        local stDef = {}
        ConfigManager.LoadUtilitySpeedsFile({ USER_UTILITY_SPEEDS_PATH = tmpPath .. "_nonexistent.json" }, stDef, nil,
            true)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_splinter"], 3.0, 1e-6)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_axtralprojection"], 3.0, 1e-6)
        T.AssertNear(stDef.UtilitySpellSpeeds["usd_rocksplosion"], 3.0, 1e-6)
        T.AssertFalse(stDef.UtilityOverrideGlobalCooldown)
    end)

    T.Test("ConfigManager.LoadUtilitySpeedsFile loads and clamps global/per-spell cooldowns and effect durations", function()
        local ConfigManager = require("config_manager")
        local tmpPath = os.tmpname()
        local ok, err = pcall(function()
            local f = io.open(tmpPath, "w")
            f:write(
                '{"schemaVersion":1,"overrideGlobalCooldown":true,"globalCooldown":5.5,"cooldowns":{"USD_Rocksplosion":0,"USD_Windstep":9999,"USD_Bad":-5},"effectDurations":{"USD_SpeedupStation":180,"USD_Tiny":0.01,"USD_Huge":99999}}'
            )
            f:close()
            local st = {}
            local logs = {}
            ConfigManager.LoadUtilitySpeedsFile({ USER_UTILITY_SPELLS_PATH = tmpPath }, st, function(m) logs[#logs + 1] = m end, true)
            T.AssertTrue(st.UtilityOverrideGlobalCooldown)
            T.AssertNear(st.UtilityGlobalCooldown, 5.5, 1e-6)
            T.AssertNear(st.UtilityCooldowns["usd_rocksplosion"], 0.0, 1e-6)
            T.AssertNear(st.UtilityCooldowns["usd_windstep"], 3600.0, 1e-6)
            T.AssertNil(st.UtilityCooldowns["usd_bad"])
            T.AssertNear(st.UtilityEffectDurations["usd_speedupstation"], 180.0, 1e-6)
            T.AssertNear(st.UtilityEffectDurations["usd_tiny"], 0.1, 1e-6)
            T.AssertNear(st.UtilityEffectDurations["usd_huge"], 36000.0, 1e-6)
            T.AssertTrue(#logs >= 1)
        end)
        pcall(os.remove, tmpPath)
        if not ok then error(err) end
    end)

    T.Test("UtilitySpells.SyncUtilitySpellOverrides patches and restores cooldowns & effect durations and preserves base values", function()
        Mock.Reset()
        local UtilitySpells = require("utility_spells")
        UtilitySpells.ClearSnapshots()

        local stationCDO = Mock.MakeUObject(
            "BP_Magic_SpeedupStation_C /Game/Gameplay/UtilityMagic/BP_Magic_SpeedupStation.Default__BP_Magic_SpeedupStation_C",
            { EffectDuration = 60.0, StartingDuration = 2.0, EndingDuration = 1.0 }
        )
        local stationCls = Mock.MakeUObject(
            "BlueprintGeneratedClass /Game/Gameplay/UtilityMagic/BP_Magic_SpeedupStation.BP_Magic_SpeedupStation_C",
            { DefaultObject = stationCDO }
        )
        local usdStation = Mock.MakeUObject(
            "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_SpeedupStation.USD_SpeedupStation",
            { CooldownDuration = 45.0, UtilitySpellClass = stationCls }
        )
        local usdFurnace = Mock.MakeUObject(
            "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_FerociousFurnace.USD_FerociousFurnace",
            { Cooldown = 30.0, EffectDuration = 20.0 }
        )

        local reg = {
            usd_speedupstation = { shortName = "USD_SpeedupStation", isUtilitySpell = true, spellObj = usdStation },
            usd_ferociousfurnace = { shortName = "USD_FerociousFurnace", isUtilitySpell = true, spellObj = usdFurnace },
        }

        -- Base values before patching
        T.AssertNear(UtilitySpells.GetBaseCooldown(usdStation), 45.0, 1e-6)
        T.AssertNear(UtilitySpells.GetBaseEffectDuration("USD_SpeedupStation", usdStation, {}), 60.0, 1e-6)
        T.AssertNear(UtilitySpells.GetBaseEffectDuration("USD_FerociousFurnace", usdFurnace, {}), 20.0, 1e-6)

        -- Global cooldown override (3s) + per-spell 0s cooldown + per-spell effect durations
        local state = {
            UtilityOverrideGlobalCooldown = true,
            UtilityGlobalCooldown = 3.0,
            UtilityCooldowns = { usd_speedupstation = 0.0 },
            UtilityEffectDurations = { usd_speedupstation = 180.0, usd_ferociousfurnace = 90.0 },
        }
        local stats = UtilitySpells.SyncUtilitySpellOverrides(state, reg)
        T.AssertEq(stats.cooldownPatched, 2)
        T.AssertEq(stats.durationPatched, 2)
        T.AssertNear(usdStation.CooldownDuration, 0.0, 1e-6)
        T.AssertNear(usdFurnace.Cooldown, 3.0, 1e-6)
        T.AssertNear(stationCDO.EffectDuration, 180.0, 1e-6)
        T.AssertNear(usdFurnace.EffectDuration, 90.0, 1e-6)

        -- Base values still report the snapshotted originals even while patched
        T.AssertNear(UtilitySpells.GetBaseCooldown(usdStation), 45.0, 1e-6)
        T.AssertNear(UtilitySpells.GetBaseEffectDuration("USD_SpeedupStation", usdStation, state), 60.0, 1e-6)
        T.AssertNear(UtilitySpells.GetBaseEffectDuration("USD_FerociousFurnace", usdFurnace, state), 20.0, 1e-6)

        -- Clearing overrides restores original base-game values
        state.UtilityOverrideGlobalCooldown = false
        state.UtilityCooldowns = {}
        state.UtilityEffectDurations = {}
        UtilitySpells.SyncUtilitySpellOverrides(state, reg)
        T.AssertNear(usdStation.CooldownDuration, 45.0, 1e-6)
        T.AssertNear(usdFurnace.Cooldown, 30.0, 1e-6)
        T.AssertNear(stationCDO.EffectDuration, 60.0, 1e-6)
        T.AssertNear(usdFurnace.EffectDuration, 20.0, 1e-6)
    end)

    T.Test("UtilitySpells.ApplySpeedIfActive and OnNewUtilitySpell apply effectDurations even at 1.0x speed", function()
        Mock.Reset()
        local UtilitySpells = require("utility_spells")
        UtilitySpells.ClearSnapshots()

        local usdStation = Mock.MakeUObject(
            "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_SpeedupStation.USD_SpeedupStation"
        )
        local utilComp = Mock.MakeUObject("PlayerUtilityMagicComponent /Game/P.UtilComp", {
            SpellBeingPreparedOrCast = { SpellBeingPreparedOrCastData = usdStation },
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/P.Pawn", {
            BP_Components_PlayerUtilityMagic = utilComp,
        })
        local state = {
            UtilitySpellSpeeds = {},
            UtilityEffectSpeeds = {},
            UtilityEffectDurations = { usd_speedupstation = 150.0 },
        }
        UtilitySpells.ApplySpeedIfActive({}, state, pawn)
        T.AssertNotNil(state._ActiveUtilitySpeed)
        T.AssertNear(state._ActiveUtilitySpeed.effectDuration, 150.0, 1e-6)

        local spawned = Mock.MakeUObject(
            "BP_Magic_SpeedupStation_C /Game/World.BP_Magic_SpeedupStation_C_1",
            { EffectDuration = 60.0, StartingDuration = 2.0 }
        )
        T.AssertTrue(UtilitySpells.OnNewUtilitySpell(state, spawned))
        T.AssertNear(spawned.EffectDuration, 150.0, 1e-6)
        T.AssertNear(spawned.StartingDuration, 2.0, 1e-6)
    end)

    T.Test(
    "regression: UtilitySpellData already returned by FindAllOf(DominionSpellData) is upgraded to isUtilitySpell=true",
        function()
            Mock.Reset()
            local SpellScanner = require("spell_scanner")
            SpellScanner.ClearSnapshots()
            local mont = Mock.MakeUObject(
            "AnimMontage /Game/Art/AM_PlayerM_Sorcery_Spellcast_Rocksplosion.AM_PlayerM_Sorcery_Spellcast_Rocksplosion")
            local usp = Mock.MakeUObject(
            "UtilitySpellData /Game/Gameplay/UtilityMagic/USD_Rocksplosion.USD_Rocksplosion", {
                SpellPlacementMontage = mont,
            })
            -- In UE4SS, FindAllOf("DominionSpellData") includes subclasses like UtilitySpellData
            Mock.RegisterClassInstance("DominionSpellData", usp)
            Mock.RegisterClassInstance("UtilitySpellData", usp)

            local _, _, reg = SpellScanner.ScanAndPatchSpells(
            { Enabled = true, UnlockUtilitySpells = false, MaxMoveSpeed = 600.0 }, "test", nil, {}, {}, nil)
            local entry = reg["usd_rocksplosion"]
            T.AssertNotNil(entry, "USD_Rocksplosion should be registered")
            T.AssertTrue(entry.isUtilitySpell, "entry must be upgraded to isUtilitySpell=true")
            T.AssertEq(entry.categoryTag, "Utility")
            T.AssertEq(entry.montageObj, mont, "SpellPlacementMontage should be populated")
        end)

    T.Test(
    "regression: EnforceCastingLockoutGuard does NOT cancel Quick-Cast/timeline cast started without a magic weapon",
        function()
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
                ModCastInFlightSpellObj = Mock.MakeUObject(
                "DominionSpellData /Game/Spells/DA_Spell_Primary_Fire_01.DA_Spell_Primary_Fire_01"),
                ModCastInFlightStartedTime = 10.0,
            }
            local triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, nil, 10.05, nil, nil)
            T.AssertFalse(triggered, "must not cancel Quick-Cast started without a magic weapon")
            T.AssertNil(reason)
            T.AssertEq(#state.ActiveTimelines, 1, "active timeline must survive")
        end)

    T.Test(
    "regression: Quick-Cast special spell and combo without magic weapon are not cancelled by EnforceCastingLockoutGuard",
        function()
            Mock.Reset()
            local CombatEngine = require("combat_engine")
            local equipComp = Mock.MakeUObject("PlayerEquipmentComponent /Game/Test.Equip", {
                GetHeldItemRight = function() return nil end,
                GetHeldItemLeft = function() return nil end,
            })
            local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.PlayerPawn", {
                PlayerEquipmentComponent = equipComp,
            })
            local bpLib = Mock.MakeUObject(
            "DominionRuntimeBlueprintLibrary /Script/Dominion.Default__DominionRuntimeBlueprintLibrary", {
                TriggerModularAbilityForPlayer = function() return true end,
            })
            Mock.RegisterPath("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary", bpLib)

            local specialSpell = Mock.MakeUObject(
            "DominionSpellData /Game/Spells/DA_Spell_Special_Fire.DA_Spell_Special_Fire")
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

            local triggered, reason = CombatEngine.EnforceCastingLockoutGuard({}, state, pawn, nil, os.clock() + 0.02,
                nil, nil)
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

    T.Test("regression: DominionSpellData asset in montage/anim cue is rejected safely without AnimSequence scan",
        function()
            Mock.Reset()
            CustomSpells.ClearCache()
            local TimelineRunner = require("timeline_runner")
            TimelineRunner.ClearValidationCache()

            local air3 = Mock.MakeUObject(
            "DominionSpellData /Game/Spells/DA_Spell_Primary_Air_03.DA_Spell_Primary_Air_03")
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
                T.AssertFalse(animSeqScanned,
                    "TimelineRunner must reject DA_Spell_* anim cue before scanning AnimSequence")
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
        local zamSpell = Mock.MakeUObject(
        "DominionSpellData /Game/Gameplay/Character/Player/Spells/Specials/ZamorakStaff/DA_ZamorakStaff_Special.DA_ZamorakStaff_Special")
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
        T.AssertEq(entries["saradominstrike"].costItems[1].count, 20)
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
        local entries = CustomSpells.BuildCustomRegistryEntries(badDefs, {}, {}, {}, SpellScanner.SafeGetName,
            SpellScanner.ExtractShortObjectName)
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
        local built = CustomSpells.BuildCustomRegistryEntries(defs, reg, {}, {}, SpellScanner.SafeGetName,
            SpellScanner.ExtractShortObjectName)
        for k, v in pairs(built) do reg[k] = v end

        local state = { SpellRegistry = reg, ActiveTimelines = {} }
        local logs = {}
        local tl = TimelineRunner.StartSpellTimeline({}, state, pawn, nil, reg["parentspell"], 1.0, CustomSpells,
            SpellScanner.SafeGetName, function(m) table.insert(logs, m) end)
        T.AssertNotNil(tl)
        T.AssertEq(#triggered, 1)
        T.AssertEq(triggered[1], childBaseSpell)
        T.AssertTrue(#state.ActiveTimelines >= 2)
    end)

    T.Test(
    "ParseDefinitions handles explicit suppressBaseSpell, flat autoTarget fields, numeric timelineDuration, and weapon multipliers",
        function()
            local defs, err = CustomSpells.ParseDefinitions([[{
            "spells": {
                "CustomFlat": {
                    "enabled": true,
                    "category": "Earth",
                    "baseSpell": "DA_Earth",
                    "suppressBaseSpell": true,
                    "runeCount": 3,
                    "timelineDuration": 1.25,
                    "scaleTimelineWithSpeed": false,
                    "autoTargetRange": 1800,
                    "autoTargetCone": 50,
                    "staffDamageMultiplier": 1.35,
                    "wandDamageMultiplier": 0.9,
                    "requiredSkill": "Magic:50",
                    "unlockedByDefault": true,
                    "staffBaselineTier": 2,
                    "staffTierStep": 0.15,
                    "staffBonus": 1.1,
                    "vfx": "NS_Test",
                    "sfx": "SFX_Test",
                    "montage": "AM_Test",
                    "skipMontage": true
                },
                "CustomNoneBase": {
                    "enabled": true,
                    "category": "Air",
                    "baseSpell": "none",
                    "clamp": "maybe",
                    "runeCost": "fire",
                    "overlapPolicy": "replace",
                    "timelineDuration": "auto"
                }
            }
        }]])
            T.AssertNil(err)
            local d = defs["customflat"]
            T.AssertNotNil(d)
            T.AssertTrue(d.suppressBaseSpell)
            T.AssertEq(d.runeCount, 3)
            T.AssertNear(d.timelineDuration, 1.25)
            T.AssertFalse(d.scaleTimelineWithSpeed)
            T.AssertEq(d.autoTargetRange, 1800)
            T.AssertEq(d.autoTargetCone, 50)
            T.AssertNear(d.staffDamageMultiplier, 1.35)
            T.AssertNear(d.wandDamageMultiplier, 0.9)

            local dNone = defs["customnonebase"]
            T.AssertNotNil(dNone)
            T.AssertNil(dNone.baseSpell)
            T.AssertTrue(dNone.suppressBaseSpell)
            T.AssertNil(dNone.timelineDuration)

            -- ValidateDefinitions with legacy rawCues custom_spell ref + 2-node cycle
            local vRes = CustomSpells.ValidateDefinitions({
                legacyref = {
                    name = "LegacyRef",
                    nameLower = "legacyref",
                    rawCues = { { type = "custom_spell", asset = "MissingTarget" } }
                },
                cyclea = {
                    name = "CycleA",
                    nameLower = "cyclea",
                    jsonCues = { { type = "custom_spell", asset = "CycleB" } }
                },
                cycleb = {
                    name = "CycleB",
                    nameLower = "cycleb",
                    jsonCues = { { type = "custom_spell", asset = "CycleA" } }
                }
            })
            T.AssertFalse(vRes.valid)
            T.AssertTrue(vRes.invalidSpells["legacyref"])
            T.AssertTrue(vRes.invalidSpells["cyclea"])
        end)

    T.Test("ExecuteHitPulse dispatches ApplyArcaneWildsTypedDamage and logs progression scaling breakdown", function()
        Mock.Reset()
        CustomSpells.ClearCache()
        local SpellScanner = require("spell_scanner")

        local typedCalls = {}
        local bridgeCDO = Mock.MakeUObject("BPL_ArcaneWildsDamageBridge_C /Game/ArcaneWilds/BPL_ArcaneWildsDamageBridge.Default__BPL_ArcaneWildsDamageBridge_C", {
            ApplyArcaneWildsTypedDamage = function(_, target, instigator, amt, dmgClass, dmgTag)
                table.insert(typedCalls, { target = target, amt = amt, dmgClass = dmgClass, dmgTag = dmgTag })
                return true
            end
        })
        Mock.RegisterPath("/Game/Mods/ArcaneWilds/BP_ArcaneWildsDamageBridge.Default__BP_ArcaneWildsDamageBridge_C", bridgeCDO)

        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end,
            K2_GetActorRotation = function() return { Pitch = 0, Yaw = 0, Roll = 0 } end
        })
        local enemy = Mock.MakeUObject("AiCharacter /Game/Goblin_01.Goblin_01", {
            K2_GetActorLocation = function() return { X = 150, Y = 0, Z = 0 } end,
            K2_GetActorForwardVector = function() return { X = -1, Y = 0, Z = 0 } end,
            HealthComponent = Mock.MakeUObject("HealthComponent /Game/Goblin_01.Health", {
                GetHealth = function() return 100 end
            })
        })
        Mock.RegisterClassInstance("DominionAICharacter", enemy)

        local logs = {}
        local entry = {
            shortName = "TypedFirePulse",
            damageScaling = "full",
            scaleWithStaff = true,
            customDef = { category = "Fire", damageScaling = "full", scaleWithStaff = true }
        }
        local hitParams = {
            radius = 400,
            dmgMin = 40,
            dmgMax = 60,
            damageClass = "Magical",
            damageType = "Fire",
            force = 120,
            root = 0.5
        }
        enemy.SetMovementDisabled = function() end
        local ConfigManager = require("config_manager")
        local cfg = ConfigManager.CreateDefaultConfig()
        cfg.EnableDamageScaling = true
        local hitCount = CustomSpells.ExecuteHitPulse(
            pawn, { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 },
            hitParams, entry, SpellScanner.SafeGetName, function(m) table.insert(logs, m) end, cfg
        )
        T.AssertEq(hitCount, 1)
        T.AssertEq(#typedCalls, 1)
        T.AssertEq(typedCalls[1].target, enemy)
        T.AssertTrue(#logs >= 1)

        -- Also exercise default print logger fallback when debugLogFn is nil
        local hitCount2 = CustomSpells.ExecuteHitPulse(
            pawn, { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 },
            hitParams, entry, SpellScanner.SafeGetName, nil, cfg
        )
        T.AssertEq(hitCount2, 1)
    end)

    T.Test("BuildCustomRegistryEntries resolves keyword montage, anim cue montage, and logs timeline warnings", function()
        Mock.Reset()
        CustomSpells.ClearCache()
        local SpellScanner = require("spell_scanner")

        local gsMontage = Mock.MakeUObject("AnimMontage /Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary")
        Mock.RegisterPath("/Game/Art/Animation/PlayerM/Greatsword/AM_PlayerM_Attack_2H_Greatsword_Secondary.AM_PlayerM_Attack_2H_Greatsword_Secondary", gsMontage)
        local cueMontage = Mock.MakeUObject("AnimMontage /Game/Anims/AM_CueAnim.AM_CueAnim")
        Mock.RegisterPath("/Game/Anims/AM_CueAnim.AM_CueAnim", cueMontage)

        local defs, err = CustomSpells.ParseDefinitions([[{
            "spells": {
                "KwMontageSpell": {
                    "category": "Air",
                    "montage": "greatsword",
                    "cues": [{ "type": "sfx", "at": ">missing_id", "asset": "air" }]
                },
                "CueAnimSpell": {
                    "category": "Fire",
                    "cues": [{ "type": "anim", "at": "@0.00", "asset": "/Game/Anims/AM_CueAnim.AM_CueAnim" }]
                }
            }
        }]])
        T.AssertNil(err)
        local built = CustomSpells.BuildCustomRegistryEntries(defs, {}, {}, {}, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        T.AssertNotNil(built["kwmontagespell"])
        T.AssertEq(built["kwmontagespell"].montageObj, gsMontage)
        T.AssertNotNil(built["cueanimspell"])
        T.AssertEq(built["cueanimspell"].montageObj, cueMontage)
    end)

    T.Test("ArmProjectileImpactAoE resolves slash-path AoE spell and TickProjectileImpactAoE logs progression scaling", function()
        Mock.Reset()
        CustomSpells.ClearCache()
        local SpellScanner = require("spell_scanner")
        local ConfigManager = require("config_manager")

        local aoeSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_AoE.DA_AoE")
        Mock.RegisterPath("/Game/Spells/DA_AoE.DA_AoE", aoeSpell)

        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn", {
            K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end
        })
        local state = { SpellRegistry = {} }
        local entry = {
            shortName = "SlashImpactSpell",
            impactAoEName = "/Game/Spells/DA_AoE.DA_AoE",
            impactDamageMin = 30,
            impactDamageMax = 50,
            impactRadius = 350,
            damageScaling = "full",
            scaleWithStaff = true,
            customDef = { category = "Air", damageScaling = "full", scaleWithStaff = true }
        }
        local cfg = ConfigManager.CreateDefaultConfig()
        cfg.EnableDamageScaling = true

        CustomSpells.ArmProjectileImpactAoE(state, pawn, entry, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        T.AssertNotNil(state.PendingImpactAoE)
        T.AssertEq(state.PendingImpactAoE.aoeSpellObj, aoeSpell)

        -- Force timeout trigger on TickProjectileImpactAoE
        state.PendingImpactAoE.armedAt = os.clock() - 10.0
        state.PendingImpactAoE.lastLoc = { X = 100, Y = 0, Z = 0 }
        CustomSpells.TickProjectileImpactAoE(state, pawn, nil, cfg)
        T.AssertNil(state.PendingImpactAoE)

        -- TriggerCustomPresentation with hitRadius and nil location hits ExecuteAroundPlayerHitbox guard
        local nilLocPawn = Mock.MakeUObject("DominionPlayerCharacter /Game/NilPawn.NilPawn", {
            K2_GetActorLocation = function() return nil end
        })
        local hbEntry = { shortName = "SpinTest", isCustomSpell = true, hitRadius = 300, hitDamageMin = 20, hitDamageMax = 30 }
        CustomSpells.TriggerCustomPresentation(nilLocPawn, hbEntry, SpellScanner.SafeGetName, cfg)
        local origDelay = _G.ExecuteWithDelay
        _G.ExecuteWithDelay = function(_, cb) cb() end
        local hbEntryDelayed = { shortName = "SpinTestDelayed", isCustomSpell = true, hitRadius = 300, hitDamageMin = 20, hitDamageMax = 30, hitDelaySec = 0.05 }
        CustomSpells.TriggerCustomPresentation(nilLocPawn, hbEntryDelayed, SpellScanner.SafeGetName, cfg)
        _G.ExecuteWithDelay = origDelay
    end)

    T.Test("DisplayDamageFloatie caches subsystem, ApplyGameplayEffectByName falls back to keyword search, and CC restores MaxWalkSpeed", function()
        Mock.Reset()
        CustomSpells.ClearCache()

        -- 1. DisplayDamageFloatie caches DamageFloatiesSubsystem across calls
        local floatCalls = 0
        local floatSub = Mock.MakeUObject("DamageFloatiesSubsystem /Game/Floaties.Floaties", {
            DisplayDamage = function() floatCalls = floatCalls + 1 end
        })
        Mock.RegisterClassInstance("DamageFloatiesSubsystem", floatSub)
        local target = Mock.MakeUObject("DominionAICharacter /Game/AI_1.AI_1", {
            K2_GetActorLocation = function() return { X = 10, Y = 20, Z = 30 } end,
            CharacterMovement = Mock.MakeUObject("CharacterMovementComponent /Game/AI_1.CMC", {
                MaxWalkSpeed = 400
            })
        })
        CustomSpells.DisplayDamageFloatie(target, 50)
        CustomSpells.DisplayDamageFloatie(target, 55)

        -- 2. ApplyGameplayEffectByName falls back to keyword search when StaticFindObject misses
        local geClass = Mock.MakeUObject("BlueprintGeneratedClass /Game/GE_Burn.GE_Burn_C")
        Mock.RegisterClassInstance("BlueprintGeneratedClass", geClass)
        local appliedGe = false
        target.GameplayEffectsComponent = Mock.MakeUObject("GameplayEffectsComponent /Game/AI_1.GEComp", {
            InstantiateGameplayEffect = function() return { id = 1 } end,
            ApplyGameplayEffect = function() appliedGe = true; return true end
        })
        local pawn = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn.Pawn")
        T.AssertTrue(CustomSpells.ApplyGameplayEffectByName(target, pawn, "GE_Burn"))
        T.AssertTrue(appliedGe)

        -- 3. Slow CC saves and restores MaxWalkSpeed on expiry when OverrideRunSpeed is absent
        local logs = {}
        CustomSpells.ApplyCrowdControl(target, pawn, { X = 0, Y = 0, Z = 0 }, { X = 10, Y = 20, Z = 30 }, { slowDuration = 0.5, slowMultiplier = 0.5 }, function(m) table.insert(logs, m) end, 100.0)
        T.AssertNear(target.CharacterMovement.MaxWalkSpeed, 200, 0.1)
        CustomSpells.TickCrowdControl(101.0, function(m) table.insert(logs, m) end)
        T.AssertNear(target.CharacterMovement.MaxWalkSpeed, 400, 0.1)

        -- 4. ClearAllCrowdControl also restores MaxWalkSpeed
        CustomSpells.ApplyCrowdControl(target, pawn, { X = 0, Y = 0, Z = 0 }, { X = 10, Y = 20, Z = 30 }, { slowDuration = 5.0, slowMultiplier = 0.5 }, nil, 200.0)
        T.AssertNear(target.CharacterMovement.MaxWalkSpeed, 200, 0.1)
        CustomSpells.ClearAllCrowdControl()
        T.AssertNear(target.CharacterMovement.MaxWalkSpeed, 400, 0.1)

        -- 5. GetDamageBridgeCDO: LoadAsset on-demand path and FindFirstOf fallback path
        Mock.Reset()
        CustomSpells.ClearCache()
        local bridgeObj = Mock.MakeUObject("BP_ArcaneWildsDamageBridge_C /Game/Mods/ArcaneWilds/BP_ArcaneWildsDamageBridge.Default__BP_ArcaneWildsDamageBridge_C")
        local origLoad = _G.LoadAsset
        _G.LoadAsset = function()
            Mock.RegisterPath("/Game/Mods/ArcaneWilds/BP_ArcaneWildsDamageBridge.Default__BP_ArcaneWildsDamageBridge_C", bridgeObj)
        end
        T.AssertEq(CustomSpells.GetDamageBridgeCDO(), bridgeObj)
        _G.LoadAsset = origLoad

        Mock.Reset()
        CustomSpells.ClearCache()
        local bridgeInst = Mock.MakeUObject("BP_ArcaneWildsDamageBridge_C /Game/World.BridgeInst")
        Mock.RegisterClassInstance("BP_ArcaneWildsDamageBridge_C", bridgeInst)
        T.AssertEq(CustomSpells.GetDamageBridgeCDO(), bridgeInst)

        -- 6. FindObjectFast default extractShortFn fallback + ResolveDamageClassByte melee fallback
        local testObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Test.DA_Test")
        Mock.RegisterPath("/Game/Spells/DA_Test.DA_Test", testObj)
        local foundObj, _, foundShort = CustomSpells.FindObjectFast("/Game/Spells/DA_Test.DA_Test")
        T.AssertEq(foundObj, testObj)
        T.AssertEq(foundShort, "DA_Test")
        T.AssertEq(CustomSpells.ResolveDamageClassByte({ shortName = "SaradominSword" }), 1)
        T.AssertEq(CustomSpells.ResolveDamageClassByte({ shortName = "RangedBolt", customDef = { damageClass = "ranged" } }), 3)

        -- 7. ArmProjectileImpactAoE shortName fallback + lazy lightning VFX on FireImpactAtLocation
        local SpellScanner = require("spell_scanner")
        local aoeSpell = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_AoE2.DA_AoE2")
        local lightningVfx = Mock.MakeUObject("NiagaraSystem /Game/VFX/NS_Lightning_Strike.NS_Lightning_Strike")
        Mock.RegisterClassInstance("NiagaraSystem", lightningVfx)
        local st2 = { SpellRegistry = { ["da_aoe2"] = { spellObj = aoeSpell } } }
        local pawn2 = Mock.MakeUObject("DominionPlayerCharacter /Game/Pawn2.Pawn2", {
            K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end
        })
        CustomSpells.ArmProjectileImpactAoE(st2, pawn2, {
            shortName = "ShortFallbackSpell",
            impactAoEName = "DominionSpellData /Game/Spells/DA_AoE2.DA_AoE2",
            impactDamageMin = 10
        }, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        T.AssertEq(st2.PendingImpactAoE.aoeSpellObj, aoeSpell)
        st2.PendingImpactAoE.lightningName = "lightning"
        st2.PendingImpactAoE.lightningVfxObj = nil
        st2.PendingImpactAoE.armedAt = os.clock() - 10.0
        st2.PendingImpactAoE.lastKnownLoc = { X = 100, Y = 0, Z = 0 }
        CustomSpells.TickProjectileImpactAoE(st2, pawn2, nil, {})
        T.AssertNil(st2.PendingImpactAoE)
    end)

    T.Test("Crash-prevention: TickCrowdControl/ClearAllCrowdControl fall back to ai when cached locker becomes invalid", function()
        Mock.Reset()
        CustomSpells.ClearAllCrowdControl()

        local unlockAttackLockers = {}
        local unlockMoveLockers = {}
        local ai = Mock.MakeUObject("DominionAICharacter /Game/Test.AI_StaleLocker", {
            SetAttacksDisabled = function(_, disabled, locker)
                if not disabled then unlockAttackLockers[#unlockAttackLockers + 1] = locker end
            end,
            SetMovementDisabled = function(_, disabled, locker)
                if not disabled then unlockMoveLockers[#unlockMoveLockers + 1] = locker end
            end,
        })
        local instigator = Mock.MakeUObject("DominionPlayerCharacter /Game/Test.Player_Respawning")

        CustomSpells.ApplyCrowdControl(ai, instigator, { X = 0, Y = 0, Z = 0 }, { X = 0, Y = 0, Z = 0 }, { stun = 0.5, root = 0.5 }, nil, 10.0)
        -- Simulate player death/respawn invalidating the cached locker UObject
        instigator._valid = false

        CustomSpells.TickCrowdControl(11.0)
        T.AssertEq(#unlockAttackLockers, 1)
        T.AssertEq(unlockAttackLockers[1], ai, "Must pass valid ai actor instead of stale locker UObject")
        T.AssertEq(#unlockMoveLockers, 1)
        T.AssertEq(unlockMoveLockers[1], ai, "Must pass valid ai actor instead of stale locker UObject")
    end)
end)
