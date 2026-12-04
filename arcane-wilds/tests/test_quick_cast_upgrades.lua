-- ArcaneWilds - Quick-Cast Upgrade / Progression Fallback Tests
local T = require("test_harness")
local Mock = require("ue4ss_mock")
local ConfigManager = require("config_manager")
local ProgressionScaling = require("progression_scaling")
local RuleParser = require("rule_parser")

local function WithUserdataMocks(fn)
    local origType = _G.type
    _G.type = function(v)
        local t = origType(v)
        if t == "table" and rawget(v, "__isMockUObject") then
            return "userdata"
        end
        return t
    end
    local ok, err = pcall(fn)
    _G.type = origType
    if not ok then error(err, 0) end
end

local function MakeUObj(fullName, props)
    local o = Mock.MakeUObject(fullName, props)
    o.__isMockUObject = true
    return o
end

local function MakePlayerWithMagicLevel(magicLevel)
    local skillData = MakeUObj("SkillData /Game/Skills/DA_Skill_Magic.DA_Skill_Magic", {
        SkillType = 8,
        GetSkillType = function() return 8 end,
    })
    local skillComp = MakeUObj("SkillComponent /Game/Player/SkillComp.SkillComp", {
        GetSkillLevel = function(_, sd)
            if sd == skillData then return magicLevel end
            return 1
        end,
        Skills = {
            ForEach = function(_, cb)
                cb(1, { get = function() return { SkillData = skillData } end })
            end,
        },
    })
    local pc = MakeUObj("DominionPlayerController /Game/Player/PC.PC", {
        GetPlayerSkillComponent = function() return skillComp end,
        SkillComponent = skillComp,
    })
    local pawn = MakeUObj("Pawn /Game/Player/Pawn.Pawn", {
        Controller = pc,
    })
    return pc, pawn
end

T.Suite("Quick-Cast Upgrades & Progression Fallbacks", function()
    T.Test("shipped quick_cast.json configures WaterfallTsunami, StormOfArmadyl (77), and expanded utility defaults", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        local tmpDir = (os.getenv("TEMP") or os.getenv("TMP") or "/tmp")
        local tmpCfg = tmpDir .. "/aw_qc_upgrade_test_" .. tostring(math.random(100000, 999999)) .. ".txt"
        local ok, err = pcall(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            local state = { SpellRegistry = {}, QuickCastBindings = {} }
            local paths = {
                CONFIG_PATH = tmpCfg,
                QUICK_CAST_JSON_PATH = _G.MOD_ROOT .. "/quick_cast.json",
            }
            ConfigManager.LoadQuickCastFile(paths, cfg, state, nil, true)

            T.AssertEq(#state.QuickCastBindings, 20, "shipped quick_cast.json should have 20 default bindings")

            local waterfallBinding, stormBinding, homeTpBinding, mendingBinding = nil, nil, nil, nil
            for _, b in ipairs(state.QuickCastBindings) do
                T.AssertTrue(b.target ~= "WaterTestCombo", "WaterTestCombo must not remain in defaults")
                T.AssertTrue(b.target ~= "AirDash", "AirDash must not be in defaults")
                if b.id == "default.waterfall_tsunami" then waterfallBinding = b end
                if b.id == "default.storm_of_armadyl" then stormBinding = b end
                if b.id == "default.r3_home_teleport" then homeTpBinding = b end
                if b.id == "default.ctrl_magical_mending" then mendingBinding = b end
            end

            T.AssertNotNil(waterfallBinding, "default.waterfall_tsunami binding should exist")
            T.AssertEq(waterfallBinding.target, "WaterfallTsunami")
            T.AssertEq(waterfallBinding.modifier, "BLOCK")

            T.AssertNotNil(stormBinding, "default.storm_of_armadyl binding should exist")
            T.AssertEq(stormBinding.target, "AirBlast")
            T.AssertNotNil(stormBinding.upgrades, "upgrades array should be parsed")
            T.AssertEq(#stormBinding.upgrades, 1)
            T.AssertEq(stormBinding.upgrades[1].target, "StormOfArmadyl")
            T.AssertEq(stormBinding.upgrades[1].requiredMagicLevel, 77)
            T.AssertEq(stormBinding.upgrades[1].skill, "magic")
            T.AssertFalse(stormBinding.upgrades[1].isCombo)

            T.AssertNotNil(homeTpBinding, "default.r3_home_teleport binding should exist")
            T.AssertEq(homeTpBinding.target, "USD_HomeTeleport")
            T.AssertEq(homeTpBinding.modifier, "NONE")
            T.AssertEq(homeTpBinding.controllerModifier, "GP_R3")

            T.AssertNotNil(mendingBinding, "default.ctrl_magical_mending binding should exist")
            T.AssertEq(mendingBinding.target, "USD_MagicalMending")
            T.AssertEq(mendingBinding.modifier, "CTRL")
            T.AssertEq(mendingBinding.controllerModifier, "GP_R3")
        end)
        pcall(os.remove, tmpCfg)
        if not ok then error(err, 0) end
    end)

    T.Test("NotifyQuickCastUnavailable formats readable names, dispatches HUD toast, and respects cooldown + toggle", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        T.AssertEq(ProgressionScaling.FormatTargetDisplayName("USD_HomeTeleport"), "Home Teleport")
        T.AssertEq(ProgressionScaling.FormatTargetDisplayName("USD_AccessPersonalChest"), "Access Personal Chest")
        T.AssertEq(ProgressionScaling.FormatTargetDisplayName("WaterfallTsunami"), "Waterfall Tsunami")
        T.AssertEq(ProgressionScaling.FormatTargetDisplayName("DA_Spell_Primary_Fire_03"), "Fire 03")
        T.AssertEq(ProgressionScaling.FormatTargetDisplayName(""), "Spell")

        WithUserdataMocks(function()
            local dispatchedTexts = {}
            local notifSub = MakeUObj("NotificationsSubsystem /Game/NotifSub", {
                DispatchBasicTutorialNotification = function(_, ftext)
                    local s = (type(ftext) == "table" and ftext._text) or tostring(ftext)
                    table.insert(dispatchedTexts, s)
                end,
            })
            Mock.RegisterClassInstance("NotificationsSubsystem", notifSub)

            local logs = {}
            local cfg = { NotifyOnLockedSpellCast = true, LockedSpellNotifyStyle = "tutorial", LockedSpellNotifyCooldownSec = 10.0 }
            local ok1, msg1 = ProgressionScaling.NotifyQuickCastUnavailable(cfg, nil, nil, "USD_HomeTeleport", function(s) table.insert(logs, s) end)
            T.AssertTrue(ok1, "first unavailable notification should dispatch")
            T.AssertEq(msg1, "Home Teleport is not on the spell wheel or unavailable at current level")
            T.AssertEq(#dispatchedTexts, 1)
            T.AssertContains(dispatchedTexts[1], "Home Teleport is not on the spell wheel or unavailable at current level")
            T.AssertContains(logs[1], "QUICK-CAST UNAVAILABLE:")

            -- Cooldown suppresses immediate duplicate for same target
            local ok2 = ProgressionScaling.NotifyQuickCastUnavailable(cfg, nil, nil, "USD_HomeTeleport")
            T.AssertFalse(ok2, "second immediate notification for same target should be throttled")
            T.AssertEq(#dispatchedTexts, 1)

            -- forceNotify bypasses cooldown
            local ok3 = ProgressionScaling.NotifyQuickCastUnavailable(cfg, nil, nil, "USD_HomeTeleport", nil, true)
            T.AssertTrue(ok3, "forceNotify should bypass cooldown")
            T.AssertEq(#dispatchedTexts, 2)

            -- Disabled config suppresses notification completely
            local ok4 = ProgressionScaling.NotifyQuickCastUnavailable({ NotifyOnLockedSpellCast = false }, nil, nil, "USD_Vengeance", nil, true)
            T.AssertFalse(ok4, "NotifyOnLockedSpellCast=false should suppress unavailable notification")
            T.AssertEq(#dispatchedTexts, 2)
        end)
    end)

    T.Test("ResolveQuickCastTarget casts DA_Spell_Secondary_Air_HOLD below Magic 77 and upgrades to StormOfArmadyl at 77+", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            cfg.EnforceSpellLevelRequirements = true

            local binding = {
                target = "DA_Spell_Secondary_Air_HOLD",
                isCombo = false,
                upgrades = {
                    { target = "StormOfArmadyl", requiredMagicLevel = 77, skill = "magic", isCombo = false },
                },
            }

            local pcLow, pawnLow = MakePlayerWithMagicLevel(76)
            local targetLow, isComboLow, upgradedFromLow = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pcLow, pawnLow, {}, binding)
            T.AssertEq(targetLow, "DA_Spell_Secondary_Air_HOLD")
            T.AssertFalse(isComboLow)
            T.AssertNil(upgradedFromLow)

            ProgressionScaling.ClearCache()
            local pc77, pawn77 = MakePlayerWithMagicLevel(77)
            local target77, isCombo77, upgradedFrom77, tier77 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc77, pawn77, {}, binding)
            T.AssertEq(target77, "StormOfArmadyl")
            T.AssertFalse(isCombo77)
            T.AssertEq(upgradedFrom77, "DA_Spell_Secondary_Air_HOLD")
            T.AssertNotNil(tier77)
            T.AssertEq(tier77.requiredMagicLevel, 77)
        end)
    end)

    T.Test("ResolveQuickCastTarget selects highest unlocked tier across multi-tier upgrades", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            cfg.EnforceSpellLevelRequirements = true

            local binding = {
                target = "DA_Spell_Primary_Air_01",
                upgrades = {
                    { target = "StormOfArmadyl", requiredMagicLevel = 77 },
                    { target = "DA_Spell_Secondary_Air_HOLD", requiredMagicLevel = 30 },
                },
            }

            local pc10, pawn10 = MakePlayerWithMagicLevel(10)
            local t10 = ProgressionScaling.ResolveQuickCastTarget(cfg, pc10, pawn10, {}, binding)
            T.AssertEq(t10, "DA_Spell_Primary_Air_01")

            ProgressionScaling.ClearCache()
            local pc45, pawn45 = MakePlayerWithMagicLevel(45)
            local t45 = ProgressionScaling.ResolveQuickCastTarget(cfg, pc45, pawn45, {}, binding)
            T.AssertEq(t45, "DA_Spell_Secondary_Air_HOLD")

            ProgressionScaling.ClearCache()
            local pc90, pawn90 = MakePlayerWithMagicLevel(90)
            local t90 = ProgressionScaling.ResolveQuickCastTarget(cfg, pc90, pawn90, {}, binding)
            T.AssertEq(t90, "StormOfArmadyl")
        end)
    end)

    T.Test("ResolveQuickCastTarget uses spell's own requiredMagicLevel when tier omits requiredMagicLevel", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            cfg.EnforceSpellLevelRequirements = true

            local state = {
                SpellRegistry = {
                    stormofarmadyl = {
                        shortName = "StormOfArmadyl",
                        isCustomSpell = true,
                        suppressBaseSpell = true,
                        requiredMagicLevel = 77,
                        customDef = { name = "StormOfArmadyl", requiredMagicLevel = 77 },
                    },
                },
            }
            local binding = {
                target = "DA_Spell_Secondary_Air_HOLD",
                upgrades = {
                    { target = "StormOfArmadyl" },
                },
            }

            local pc50, pawn50 = MakePlayerWithMagicLevel(50)
            local t50 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc50, pawn50, state, binding, ConfigManager.ResolveQuickCastEntry)
            T.AssertEq(t50, "DA_Spell_Secondary_Air_HOLD")

            ProgressionScaling.ClearCache()
            local pc80, pawn80 = MakePlayerWithMagicLevel(80)
            local t80 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc80, pawn80, state, binding, ConfigManager.ResolveQuickCastEntry)
            T.AssertEq(t80, "StormOfArmadyl")
        end)
    end)

    T.Test("ResolveQuickCastTarget upgrades immediately when EnforceSpellLevelRequirements is false", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            cfg.EnforceSpellLevelRequirements = false

            local state = {
                SpellRegistry = {
                    stormofarmadyl = { shortName = "StormOfArmadyl", requiredMagicLevel = 77 },
                },
            }
            local binding = {
                target = "DA_Spell_Secondary_Air_HOLD",
                upgrades = {
                    { target = "StormOfArmadyl" },
                },
            }

            local pc1, pawn1 = MakePlayerWithMagicLevel(1)
            local t1 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc1, pawn1, state, binding, ConfigManager.ResolveQuickCastEntry)
            T.AssertEq(t1, "StormOfArmadyl")
        end)
    end)

    T.Test("ResolveQuickCastTarget supports combo upgrades and bindings without upgrades", function()
        Mock.Reset()
        ProgressionScaling.ClearCache()

        WithUserdataMocks(function()
            local cfg = ConfigManager.CreateDefaultConfig()
            cfg.EnforceSpellLevelRequirements = true

            -- Binding without upgrades returns base target unchanged
            local plain = { target = "FlamesOfZamorak", isCombo = false }
            local tPlain, cPlain, fromPlain = ProgressionScaling.ResolveQuickCastTarget(cfg, nil, nil, {}, plain)
            T.AssertEq(tPlain, "FlamesOfZamorak")
            T.AssertFalse(cPlain)
            T.AssertNil(fromPlain)

            -- Combo upgrade tier checks CheckMacroUnlocked
            local state = {
                SpellRegistry = {
                    stormofarmadyl = { shortName = "StormOfArmadyl", isCustomSpell = true, requiredMagicLevel = 77 },
                },
                NameMapByCat = {},
                GlobalNameMap = {},
                DiscoveredLookup = { stormofarmadyl = "StormOfArmadyl" },
            }
            local comboBinding = {
                target = "DA_Spell_Secondary_Air_HOLD",
                upgrades = {
                    { target = "StormOfArmadyl -> StormOfArmadyl" },
                },
            }
            local parseFn = function(ruleText)
                local rs = ruleText:match(";$") and ruleText or (ruleText .. ";")
                return RuleParser.ParseWeightedMacros(rs, state.NameMapByCat, state.GlobalNameMap, state.DiscoveredLookup)
            end
            local resolveStepFn = function(st, _, desc)
                local key = (desc.assetName or desc.token or ""):lower()
                return st.SpellRegistry[key]
            end

            local pc40, pawn40 = MakePlayerWithMagicLevel(40)
            local t40, c40 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc40, pawn40, state, comboBinding, ConfigManager.ResolveQuickCastEntry, parseFn, resolveStepFn)
            T.AssertEq(t40, "DA_Spell_Secondary_Air_HOLD")
            T.AssertFalse(c40)

            ProgressionScaling.ClearCache()
            local pc85, pawn85 = MakePlayerWithMagicLevel(85)
            local t85, c85 = ProgressionScaling.ResolveQuickCastTarget(
                cfg, pc85, pawn85, state, comboBinding, ConfigManager.ResolveQuickCastEntry, parseFn, resolveStepFn)
            T.AssertEq(t85, "StormOfArmadyl -> StormOfArmadyl")
            T.AssertTrue(c85)
        end)
    end)
end)
