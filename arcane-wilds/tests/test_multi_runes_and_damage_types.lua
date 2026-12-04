local T = require("test_harness")
local Mock = require("ue4ss_mock")
local CustomSpells = require("custom_spells")
local TimelineParser = require("timeline_parser")
local EquipmentRunes = require("equipment_runes")
local ProgressionScaling = require("progression_scaling")
local CombatEngine = require("combat_engine")
local SpellScanner = require("spell_scanner")
local StaminaCost = require("stamina_cost")
local RuleParser = require("rule_parser")

local function MakeTArray(items)
    return {
        ForEach = function(_, cb)
            for i, item in ipairs(items) do
                cb(i, { get = function() return item end })
            end
        end
    }
end

local function MakeUObj(fullName, props)
    local o = Mock.MakeUObject(fullName, props)
    o.__isMockUObj = true
    return o
end

local function WithUserdataMocks(fn)
    local origType = _G.type
    _G.type = function(v)
        if origType(v) == "table" and v.__isMockUObj then
            return "userdata"
        end
        return origType(v)
    end
    local ok, err = pcall(fn)
    _G.type = origType
    if not ok then error(err, 0) end
end

local function WriteTempFile(prefix, content)
    local tmpDir = os.getenv("TEMP") or os.getenv("TMP") or "."
    local path = string.format("%s/%s_%d_%d.json", tmpDir, prefix, os.time(), math.random(100000, 999999))
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
    return path
end

local function MakeRuneAndPawnFixture(inventoryCounts)
    local airRune = MakeUObj("MagicAmmoData /Game/Items/Item_Rune_Air.Item_Rune_Air")
    local fireRune = MakeUObj("MagicAmmoData /Game/Items/Item_Rune_Fire.Item_Rune_Fire")
    local earthRune = MakeUObj("MagicAmmoData /Game/Items/Item_Rune_Earth.Item_Rune_Earth")

    local counts = {}
    counts[airRune] = inventoryCounts.air or 0
    counts[fireRune] = inventoryCounts.fire or 0
    counts[earthRune] = inventoryCounts.earth or 0

    local removed = {}
    local inv = MakeUObj("InventoryComponent /Game/Inv.Inv", {
        GetNumItemsByData = function(_, itemData)
            return counts[itemData] or 0
        end,
        RemoveItemByData = function(_, itemData, qty)
            local cur = counts[itemData] or 0
            local take = math.min(cur, qty)
            counts[itemData] = cur - take
            table.insert(removed, { itemData = itemData, count = take })
            return true
        end
    })

    local notifications = {}
    local notifSub = MakeUObj("NotificationsSubsystem /Game/Notif.Notif", {
        DispatchBasicTutorialNotification = function(_, ftextVal)
            local s = (type(ftextVal) == "table" and ftextVal._text) or tostring(ftextVal)
            table.insert(notifications, s)
        end
    })
    Mock.RegisterClassInstance("NotificationsSubsystem", notifSub)

    local pc = MakeUObj("DominionPlayerController /Game/PC.PC", {
        GetInventory = function() return inv end
    })
    local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
        Controller = pc,
        InventoryComponent = inv
    })

    local state = {
        RuneItemDataCache = {
            air = airRune,
            fire = fireRune,
            earth = earthRune
        },
        SpellRegistry = {},
        SpellChains = {}
    }

    return {
        airRune = airRune,
        fireRune = fireRune,
        earthRune = earthRune,
        counts = counts,
        removed = removed,
        notifications = notifications,
        pc = pc,
        pawn = pawn,
        state = state
    }
end

T.Suite("Multi-Rune Costs, Cast Gating & HUD Notifications", function()
    T.Test("parses multi-rune runeCost array, string shorthand, and validates invalid counts", function()
        Mock.Reset()
        local jsonStr = [[
{
  "schemaVersion": 1,
  "spells": {
    "TempestNova": {
      "enabled": true,
      "displayName": "Tempest Nova",
      "baseSpell": null,
      "category": "Air",
      "runeCost": [
        { "type": "Air", "count": 5 },
        { "type": "Fire", "count": 2 },
        "earth"
      ]
    },
    "BadRuneSpell": {
      "enabled": true,
      "baseSpell": null,
      "runeCost": [
        { "type": "air", "count": 0 }
      ]
    }
  }
}
]]
        local defs, parseErr = CustomSpells.ParseDefinitions(jsonStr)
        T.AssertNil(parseErr, "should parse valid JSON cleanly")
        T.AssertNotNil(defs["tempestnova"], "TempestNova should be parsed")
        local rc = defs["tempestnova"].runeCosts
        T.AssertEq(#rc, 3, "should parse all 3 rune costs")
        T.AssertEq(rc[1].type, "air")
        T.AssertEq(rc[1].count, 5)
        T.AssertEq(rc[2].type, "fire")
        T.AssertEq(rc[2].count, 2)
        T.AssertEq(rc[3].type, "earth")
        T.AssertEq(rc[3].count, 1)
        -- Backwards-compatible primary rune fields
        T.AssertEq(defs["tempestnova"].runeCost, "air")
        T.AssertEq(defs["tempestnova"].runeCount, 5)

        local valRes = CustomSpells.ValidateDefinitions(defs)
        T.AssertFalse(valRes.valid, "invalid rune count should fail validation")
        local foundBadCount = false
        for _, ve in ipairs((valRes.bySpell and valRes.bySpell["badrunespell"]) or {}) do
            if ve.code == "INVALID_RANGE" then
                foundBadCount = true
            end
        end
        T.AssertTrue(foundBadCount, "count < 1 in runeCost array must produce INVALID_RANGE")
    end)

    T.Test("HasSufficientRunesForSpellEntry blocks cast when any required rune is missing and lists all required runes", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()
        WithUserdataMocks(function()
            local fx = MakeRuneAndPawnFixture({ air = 5, fire = 1, earth = 0 })
            local entry = {
                shortName = "TempestNova",
                customDef = {
                    displayName = "Tempest Nova",
                    runeCosts = {
                        { type = "air", count = 5 },
                        { type = "fire", count = 2 },
                        { type = "earth", count = 1 }
                    }
                },
                runeCosts = {
                    { type = "air", count = 5 },
                    { type = "fire", count = 2 },
                    { type = "earth", count = 1 }
                }
            }
            local cfg = { ConsumeRunesOnSwappedCasts = true, LockedSpellNotifyStyle = "tutorial" }

            local okRunes, info = EquipmentRunes.HasSufficientRunesForSpellEntry(cfg, fx.state, fx.pawn, entry)
            T.AssertFalse(okRunes, "must block when fire/earth runes are insufficient")
            T.AssertNotNil(info, "must return runeInfo breakdown")
            T.AssertEq(#info.required, 3, "must list all 3 required runes")
            T.AssertEq(#info.missing, 2, "must identify the 2 missing runes")
            T.AssertContains(info.requiredText, "5x Air Rune")
            T.AssertContains(info.requiredText, "2x Fire Rune")
            T.AssertContains(info.requiredText, "1x Earth Rune")

            -- Dispatch HUD notification and verify message lists required runes
            local notified, msg = ProgressionScaling.NotifyInsufficientRunes(cfg, fx.pc, fx.pawn, entry, info, nil, true)
            T.AssertTrue(notified, "HUD notification should dispatch")
            T.AssertContains(msg, "Tempest Nova requires: 5x Air Rune, 2x Fire Rune, 1x Earth Rune")
            T.AssertEq(#fx.notifications, 1, "should dispatch 1 HUD notification")
            T.AssertContains(fx.notifications[1], "5x Air Rune, 2x Fire Rune, 1x Earth Rune")

            -- Cooldown suppresses duplicate spam immediately after
            local notifiedAgain = ProgressionScaling.NotifyInsufficientRunes(cfg, fx.pc, fx.pawn, entry, info, nil, false)
            T.AssertFalse(notifiedAgain, "cooldown should suppress immediate duplicate notification")
        end)
    end)

    T.Test("HasSufficientRunesForSpellEntry blocks when an explicit rune type is unknown/unresolved", function()
        Mock.Reset()
        local fx = MakeRuneAndPawnFixture({ air = 10 })
        local entry = {
            shortName = "ArmadylSpell",
            runeCosts = {
                { type = "air", count = 2 },
                { type = "armadyl", count = 1 }
            }
        }
        local cfg = { ConsumeRunesOnSwappedCasts = true }
        local okRunes, info = EquipmentRunes.HasSufficientRunesForSpellEntry(cfg, fx.state, fx.pawn, entry)
        T.AssertFalse(okRunes, "unresolved explicit rune must block cast instead of being free")
        T.AssertContains(info.requiredText, "2x Air Rune")
        T.AssertContains(info.requiredText, "1x Armadyl Rune")
    end)

    T.Test("ConsumeRunesForSpellEntry deducts all required runes when sufficient", function()
        Mock.Reset()
        local fx = MakeRuneAndPawnFixture({ air = 10, fire = 4, earth = 2 })
        local entry = {
            shortName = "TempestNova",
            runeCosts = {
                { type = "air", count = 5 },
                { type = "fire", count = 2 },
                { type = "earth", count = 1 }
            }
        }
        local cfg = { ConsumeRunesOnSwappedCasts = true }

        local okRunes = EquipmentRunes.HasSufficientRunesForSpellEntry(cfg, fx.state, fx.pawn, entry)
        T.AssertTrue(okRunes, "should allow cast when all runes are sufficient")

        EquipmentRunes.ConsumeRunesForSpellEntry(cfg, fx.state, fx.pawn, entry)
        T.AssertEq(fx.counts[fx.airRune], 5, "should deduct 5 air runes")
        T.AssertEq(fx.counts[fx.fireRune], 2, "should deduct 2 fire runes")
        T.AssertEq(fx.counts[fx.earthRune], 1, "should deduct 1 earth rune")
    end)

    T.Test("CombatEngine.TriggerSpellEntryForPlayer blocks cast and notifies HUD when runes are missing", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()
        SpellScanner.ClearSnapshots()
        WithUserdataMocks(function()
            local fx = MakeRuneAndPawnFixture({ air = 1, fire = 0 })
            local spellObj = MakeUObj("DominionSpellData /Game/Spells/DA_Tempest.DA_Tempest")
            local entry = {
                shortName = "TempestNovaBlocked",
                spellObj = spellObj,
                suppressBaseSpell = true,
                isCustomSpell = true,
                customDef = {
                    displayName = "Tempest Nova",
                    runeCosts = {
                        { type = "air", count = 5 },
                        { type = "fire", count = 2 }
                    }
                },
                runeCosts = {
                    { type = "air", count = 5 },
                    { type = "fire", count = 2 }
                }
            }
            local cfg = {
                ConsumeRunesOnSwappedCasts = true,
                EnforceSpellLevelRequirements = false,
                NotifyOnLockedSpellCast = true,
                LockedSpellNotifyStyle = "tutorial"
            }
            local triggered = CombatEngine.TriggerSpellEntryForPlayer(cfg, fx.state, fx.pawn, entry, nil, nil, true)
            T.AssertFalse(triggered, "cast must be blocked when runes are missing")
            T.AssertEq(#fx.notifications, 1, "must notify HUD about missing runes")
            T.AssertContains(fx.notifications[1], "Tempest Nova requires: 5x Air Rune, 2x Fire Rune")
        end)
    end)
end)

T.Suite("Elemental Damage Types on Hit Cues & Progression Scaling", function()
    T.Test("TimelineParser parses damageType and element on JSON and text DSL hit cues", function()
        Mock.Reset()
        local defs, parseErr = CustomSpells.ParseDefinitions([[
{
  "schemaVersion": 1,
  "spells": {
    "ElementalTest": {
      "enabled": true,
      "baseSpell": null,
      "cues": [
        { "type": "hit", "at": "@0.00", "target": "impact", "radius": 350, "damage": [25, 35], "class": "Magical", "damageType": "Wind" },
        { "type": "hit", "at": "@0.20", "target": "impact", "radius": 350, "damage": [20, 30], "class": "Fire" },
        { "type": "hit", "at": "@0.40", "target": "impact", "radius": 350, "damage": [15, 25], "element": "Earth" }
      ]
    }
  }
}
]])
        T.AssertNil(parseErr)
        local tl = TimelineParser.BuildTimeline(defs["elementaltest"])
        T.AssertNotNil(tl)
        T.AssertEq(#tl.cues, 3)
        T.AssertEq(tl.cues[1].params.damageClass, "Magical")
        T.AssertEq(tl.cues[1].params.damageType, "Wind")
        T.AssertEq(tl.cues[2].params.damageClass, "Fire")
        T.AssertEq(tl.cues[3].params.damageType, "Earth")

        local cueDsl = TimelineParser.ParseCueLine("Hit", "@0.00 | target=impact | dmg=25..35 | class=Magical | damageType=Air")
        T.AssertNotNil(cueDsl)
        T.AssertEq(cueDsl.params.damageClass, "Magical")
        T.AssertEq(cueDsl.params.damageType, "Air")
    end)

    T.Test("ResolveDamageClassByte and ResolveDamageType handle Wind/Air/Fire/Earth/Water/Ice", function()
        Mock.Reset()
        local windEntry = { shortName = "Storm", customDef = { damageClass = "magical", damageType = "wind" } }
        T.AssertEq(CustomSpells.ResolveDamageClassByte(windEntry), 2)
        local keyW, tagW = CustomSpells.ResolveDamageType(windEntry)
        T.AssertEq(keyW, "air")
        T.AssertEq(tagW, "Damage.Type.Air")

        local fireShorthand = { shortName = "Blaze", customDef = { damageClass = "fire" } }
        T.AssertEq(CustomSpells.ResolveDamageClassByte(fireShorthand), 2, "elemental class shorthand must map to Magical (2)")
        local keyF, tagF = CustomSpells.ResolveDamageType(fireShorthand)
        T.AssertEq(keyF, "fire")
        T.AssertEq(tagF, "Damage.Type.Fire")

        local earthEntry = { shortName = "Quake", customDef = { damageType = "earth" } }
        local keyE, tagE = CustomSpells.ResolveDamageType(earthEntry)
        T.AssertEq(keyE, "earth")
        T.AssertEq(tagE, "Damage.Type.Earth")

        local iceEntry = { shortName = "Frost", customDef = { damageType = "ice" } }
        local keyI, tagI = CustomSpells.ResolveDamageType(iceEntry)
        T.AssertEq(keyI, "water")
        T.AssertEq(tagI, "Damage.Type.Water")
    end)

    T.Test("ProgressionScaling.ComputeDamageMultiplier uses hit cue damageType over spell category", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()
        WithUserdataMocks(function()
            local fireAttrCls = MakeUObj("Class /Script/Dominion.DamageTypeOutgoingFireMultiplierAttribute")
            local airAttrCls = MakeUObj("Class /Script/Dominion.DamageTypeOutgoingAirMultiplierAttribute")
            Mock.RegisterPath("/Script/Dominion.DamageTypeOutgoingFireMultiplierAttribute", fireAttrCls)
            Mock.RegisterPath("/Script/Dominion.DamageTypeOutgoingAirMultiplierAttribute", airAttrCls)

            local fireAttrObj = MakeUObj("DamageTypeOutgoingFireMultiplierAttribute /Game/AttrFire.AttrFire", {
                IsA = function(_, c) return c == fireAttrCls end
            })
            local airAttrObj = MakeUObj("DamageTypeOutgoingAirMultiplierAttribute /Game/AttrAir.AttrAir", {
                IsA = function(_, c) return c == airAttrCls end
            })
            local attrComp = MakeUObj("DominionAttributesComponent /Game/Attr.Attr", {
                FloatAttributes = MakeTArray({ fireAttrObj, airAttrObj }),
                AttributeValues = { [1] = 2.0, [2] = 1.25 }
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                GetPlayerAttributesComponent = function() return attrComp end
            })

            local entry = {
                shortName = "StormOfArmadyl",
                categoryTag = "Air",
                customDef = { category = "Air", damageScaling = "magic" }
            }

            local multFire, brkFire = ProgressionScaling.ComputeDamageMultiplier({}, nil, pawn, entry, { damageType = "Fire" })
            T.AssertEq(brkFire.category, "fire", "hit cue damageType=Fire must override spell category Air")
            T.AssertNear(multFire, 2.0, 0.01, "must apply Fire outgoing multiplier (2.0x)")

            local multWind, brkWind = ProgressionScaling.ComputeDamageMultiplier({}, nil, pawn, entry, { damageType = "Wind" })
            T.AssertEq(brkWind.category, "wind", "hit cue damageType=Wind must resolve to Air outgoing multiplier")
            T.AssertNear(multWind, 1.25, 0.01, "must apply Air outgoing multiplier (1.25x)")
        end)
    end)
end)

T.Suite("Stamina Pre-Cast Gating & HUD Notifications", function()
    T.Test("ResolveSpellStaminaCost sums timeline/json stamina cues and falls back to native spellObj.StaminaCost", function()
        Mock.Reset()
        local entryTimeline = {
            shortName = "StormOfArmadyl",
            timeline = {
                cues = {
                    { type = "stamina", enabled = true, params = { staminaCost = 12 } },
                    { type = "hit", enabled = true, params = { staminaCost = 5 } },
                    { type = "stamina", enabled = false, params = { staminaCost = 99 } }
                }
            }
        }
        T.AssertNear(StaminaCost.ResolveSpellStaminaCost(entryTimeline), 17, 0.001)

        local nativeSpell = MakeUObj("DominionSpellData /Game/Spells/DA_Native.DA_Native", { StaminaCost = 20 })
        local entryNative = { shortName = "DA_Native", spellObj = nativeSpell }
        T.AssertNear(StaminaCost.ResolveSpellStaminaCost(entryNative), 20, 0.001)
    end)

    T.Test("CombatEngine.TriggerSpellEntryForPlayer blocks cast and notifies HUD when stamina is insufficient", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()
        SpellScanner.ClearSnapshots()
        WithUserdataMocks(function()
            local notifications = {}
            local notifSub = MakeUObj("NotificationsSubsystem /Game/Notif.Notif", {
                DispatchBasicTutorialNotification = function(_, ftextVal)
                    local s = (type(ftextVal) == "table" and ftextVal._text) or tostring(ftextVal)
                    table.insert(notifications, s)
                end
            })
            Mock.RegisterClassInstance("NotificationsSubsystem", notifSub)

            local curStam = 5.0
            local stamComp = MakeUObj("StaminaComponent /Game/Stam.Stam", {
                GetStamina = function() return curStam end
            })
            local pawn = MakeUObj("DominionPlayerCharacter /Game/Pawn.Pawn", {
                GetStaminaComponent = function() return stamComp end
            })
            local entry = {
                shortName = "StormStaminaBlocked",
                suppressBaseSpell = true,
                isCustomSpell = true,
                customDef = {
                    displayName = "Storm of Armadyl",
                    jsonCues = {
                        { type = "stamina", cost = 12 }
                    }
                }
            }
            local cfg = {
                ConsumeRunesOnSwappedCasts = false,
                EnforceSpellLevelRequirements = false,
                NotifyOnLockedSpellCast = true,
                LockedSpellNotifyStyle = "tutorial"
            }
            local state = { SpellRegistry = {}, SpellChains = {} }

            local triggered = CombatEngine.TriggerSpellEntryForPlayer(cfg, state, pawn, entry, nil, nil, true)
            T.AssertFalse(triggered, "cast must be blocked when stamina < required")
            T.AssertEq(#notifications, 1, "must notify HUD about insufficient stamina")
            T.AssertContains(notifications[1], "Not enough Stamina for Storm of Armadyl (Requires: 12, Current: 5)")

            -- Exhausted player (0 stamina) is also blocked on spells with 0 explicit stamina cost
            curStam = 0.0
            local zeroCostEntry = {
                shortName = "ZeroCostExhausted",
                suppressBaseSpell = true,
                isCustomSpell = true,
                customDef = { displayName = "Air Bolt" }
            }
            local okStam, sInfo = StaminaCost.HasSufficientStaminaForSpellEntry(pawn, zeroCostEntry)
            T.AssertFalse(okStam, "0 stamina must block cast")
            T.AssertEq(sInfo.current, 0.0)
        end)
    end)
end)

T.Suite("Combo Stage Enable/Disable", function()
    T.Test("RuleParser skips stages with enabled=false and omits rules with no enabled stages", function()
        Mock.Reset()
        local raw = [[
{
  "schemaVersion": 1,
  "rules": [
    {
      "name": "PartialDisabled",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Air", "spells": ["bolt_1"], "speed": 2.0, "enabled": true },
        { "category": "Fire", "spells": ["burst"], "speed": 2.0, "enabled": false },
        { "category": "Water", "spells": ["wave"], "speed": 1.8 }
      ]
    },
    {
      "name": "AllStagesDisabled",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Earth", "spells": ["strike"], "speed": 1.5, "enabled": false }
      ]
    }
  ]
}
]]
        local macros, err = RuleParser.ParseWeightedMacros(raw, {}, {}, {})
        T.AssertNil(err)
        T.AssertEq(#macros, 1, "rule with all stages disabled must be omitted")
        T.AssertEq(macros[1].name, "PartialDisabled")
        T.AssertEq(#macros[1].stages, 2, "disabled middle stage must be skipped")
        T.AssertEq(macros[1].stages[1].elementLower, "air")
        T.AssertEq(macros[1].stages[2].elementLower, "water")
    end)
end)

T.Suite("CombatEngine CastingTag Fallback Queries", function()
    T.Test("HasStuckCastingTag queries HasTag and HasMatchingGameplayTag fallbacks when GetTagCount is absent", function()
        Mock.Reset()
        local castingTag = { TagName = "Status.Casting" }

        -- 1. tagsComp with HasTag only
        local tagsHasTag = Mock.MakeUObject("DominionGameplayTagsComponent /Game/Tags1.Tags1", {
            HasTag = function(_, tag) return tag == castingTag end,
        })
        local combatMagic1 = Mock.MakeUObject("CombatMagicComponent /Game/CM1.CM1", {
            CastingTag = castingTag,
            GameplayTagsComponent = tagsHasTag,
        })
        local has1, can1 = CombatEngine.HasStuckCastingTag(combatMagic1)
        T.AssertTrue(has1)
        T.AssertTrue(can1)

        -- 2. tagsComp with HasMatchingGameplayTag only
        local tagsMatching = Mock.MakeUObject("DominionGameplayTagsComponent /Game/Tags2.Tags2", {
            HasMatchingGameplayTag = function(_, tag) return tag == castingTag end,
        })
        local combatMagic2 = Mock.MakeUObject("CombatMagicComponent /Game/CM2.CM2", {
            CastingTag = castingTag,
            GameplayTagsComponent = tagsMatching,
        })
        local has2, can2 = CombatEngine.HasStuckCastingTag(combatMagic2)
        T.AssertTrue(has2)
        T.AssertTrue(can2)
    end)
end)
