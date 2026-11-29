local T = require("test_harness")
local Mock = require("ue4ss_mock")
local StaminaScaler = require("stamina_scaler")
local ConfigLoader = require("config_loader")

local function makeTArray(items)
    return {
        ForEach = function(_, cb)
            for i = 1, #items do
                local elem = {
                    get = function() return items[i] end,
                }
                if cb(i, elem) == true then
                    break
                end
            end
        end,
    }
end

local function makeFixture(opts)
    opts = opts or {}
    local agilityLevel = opts.agilityLevel or 1
    local baseStamina = opts.baseStamina or 100.0
    local useTArray = opts.useTArray ~= false

    local notifyCount = 0
    local lastNotifiedAttr = nil

    local healthAttr = Mock.MakeUObject(
        "MaxHealthAttribute /Game/Player.Attributes.MaxHealthAttribute_0",
        { BaseValue = 100.0 }
    )
    local maxStaminaAttr = Mock.MakeUObject(
        "MaxStaminaAttribute /Game/Player.Attributes.MaxStaminaAttribute_0",
        { BaseValue = baseStamina }
    )

    local attrList = { healthAttr, maxStaminaAttr }
    local attrValues = { 100.0, baseStamina }
    local maxStaminaChangedCalls = {}

    local staminaComp = Mock.MakeUObject(
        "StaminaComponent /Game/Player.StaminaComponent",
        {
            GetMaxStamina = function() return attrValues[2] end,
            MaxStaminaChanged = function(_, newVal)
                maxStaminaChangedCalls[#maxStaminaChangedCalls + 1] = newVal
            end,
        }
    )

    local attrComp = Mock.MakeUObject(
        "DominionAttributesComponent /Game/Player.Attributes",
        {
            FloatAttributes = useTArray and makeTArray(attrList) or attrList,
            AttributeValues = attrValues,
            OnAttributeChanged = function(_, attr)
                notifyCount = notifyCount + 1
                lastNotifiedAttr = attr
            end,
        }
    )

    local character = Mock.MakeUObject(
        "DominionPlayerCharacter /Game/Player",
        {
            AttributesComponent = attrComp,
            StaminaComponent = staminaComp,
            GetPlayerAttributesComponent = function() return attrComp end,
            GetStaminaComponent = function() return staminaComp end,
        }
    )

    local miningSkillData = Mock.MakeUObject(
        "SkillData /Game/Skills/DA_Skill_Mining.DA_Skill_Mining",
        {
            SkillType = 9,
            GetSkillType = function() return 9 end,
        }
    )
    local agilitySkillData = Mock.MakeUObject(
        "SkillData /Game/Skills/DA_Skill_Agility.DA_Skill_Agility",
        {
            SkillType = StaminaScaler.ESKILL_AGILITY,
            GetSkillType = function() return StaminaScaler.ESKILL_AGILITY end,
        }
    )

    local skillsList = {
        { SkillData = miningSkillData, CurrentXP = 500 },
        { SkillData = agilitySkillData, CurrentXP = 1000 },
    }
    local skillComp = Mock.MakeUObject(
        "SkillComponent /Game/PlayerController.SkillComponent",
        {
            Skills = useTArray and makeTArray(skillsList) or skillsList,
            GetSkillLevel = function(_, sd)
                if sd == agilitySkillData then
                    return agilityLevel
                end
                return 1
            end,
        }
    )

    return {
        character = character,
        attrComp = attrComp,
        attrValues = attrValues,
        staminaComp = staminaComp,
        maxStaminaAttr = maxStaminaAttr,
        skillComp = skillComp,
        agilitySkillData = agilitySkillData,
        setAgilityLevel = function(lvl) agilityLevel = lvl end,
        getNotifyCount = function() return notifyCount end,
        getLastNotifiedAttr = function() return lastNotifiedAttr end,
        getMaxStaminaChangedCalls = function() return maxStaminaChangedCalls end,
    }
end

T.Suite("StaminaScaler", function()
    T.Test("CalculateBonus computes expected scaling, start_level, cap, and disabled state", function()
        local cfg = ConfigLoader.Defaults() -- enabled=true, per_level=2.0, start_level=1, max_bonus=nil
        T.AssertNear(StaminaScaler.CalculateBonus(1, cfg), 0.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(2, cfg), 2.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(50, cfg), 98.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(99, cfg), 196.0, 1e-6)

        -- start_level = 0 includes level 1
        local cfgStart0 = { enabled = true, stamina_per_level = 2.0, start_level = 0, max_bonus = nil }
        T.AssertNear(StaminaScaler.CalculateBonus(1, cfgStart0), 2.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(10, cfgStart0), 20.0, 1e-6)

        -- fractional stamina_per_level rounds up to whole numbers
        local cfgFrac = { enabled = true, stamina_per_level = 0.5, start_level = 1, max_bonus = nil }
        T.AssertEq(StaminaScaler.CalculateBonus(2, cfgFrac), 1)
        T.AssertEq(StaminaScaler.CalculateBonus(3, cfgFrac), 1)
        T.AssertEq(StaminaScaler.CalculateBonus(4, cfgFrac), 2)

        local cfgFrac2 = { enabled = true, stamina_per_level = 1.5, start_level = 1, max_bonus = nil }
        T.AssertEq(StaminaScaler.CalculateBonus(2, cfgFrac2), 2)
        T.AssertEq(StaminaScaler.CalculateBonus(3, cfgFrac2), 3)

        -- max_bonus cap
        local cfgCapped = { enabled = true, stamina_per_level = 2.0, start_level = 1, max_bonus = 50.0 }
        T.AssertNear(StaminaScaler.CalculateBonus(99, cfgCapped), 50.0, 1e-6)

        -- disabled or invalid inputs
        T.AssertNear(StaminaScaler.CalculateBonus(50, { enabled = false, stamina_per_level = 2.0, start_level = 1 }), 0.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(nil, cfg), 0.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(0 / 0, cfg), 0.0, 1e-6)
        T.AssertNear(StaminaScaler.CalculateBonus(10, { enabled = true, stamina_per_level = 0, start_level = 1 }), 0.0, 1e-6)
    end)

    T.Test("ApplyToCharacter adds bonus, is idempotent, and updates on level-up", function()
        Mock.Reset()
        local fix = makeFixture({ agilityLevel = 11, baseStamina = 100.0 })
        local cfg = ConfigLoader.Defaults()
        local state = StaminaScaler.NewState()

        -- Level 11 -> (11 - 1) * 2 = +20 -> BaseValue = 120
        local ok, info = StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertTrue(ok)
        T.AssertTrue(info.changed)
        T.AssertNear(info.bonus, 20.0, 1e-6)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 120.0, 1e-6)
        T.AssertNear(fix.attrValues[2], 120.0, 1e-6)
        T.AssertEq(fix.getNotifyCount(), 1)
        T.AssertEq(fix.getLastNotifiedAttr(), fix.maxStaminaAttr)
        T.AssertEq(#fix.getMaxStaminaChangedCalls(), 1)
        T.AssertNear(fix.getMaxStaminaChangedCalls()[1], 120.0, 1e-6)

        -- Re-applying at same level does NOT double-add or re-notify
        local ok2, info2 = StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertTrue(ok2)
        T.AssertFalse(info2.changed)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 120.0, 1e-6)
        T.AssertEq(fix.getNotifyCount(), 1)

        -- Level up to 12 -> +22 -> BaseValue = 122
        fix.setAgilityLevel(12)
        local ok3, info3 = StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertTrue(ok3)
        T.AssertTrue(info3.changed)
        T.AssertNear(info3.bonus, 22.0, 1e-6)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 122.0, 1e-6)
        T.AssertEq(fix.getNotifyCount(), 2)
    end)

    T.Test("Disabling config or calling RestoreAll reverts BaseValue to vanilla", function()
        Mock.Reset()
        local fix = makeFixture({ agilityLevel = 21, baseStamina = 100.0, useTArray = false })
        local cfg = ConfigLoader.Defaults()
        local state = StaminaScaler.NewState()

        local ok = StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertTrue(ok)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 140.0, 1e-6)

        -- Disable via config -> reverts to 100.0
        cfg.enabled = false
        local okDis, infoDis = StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertTrue(okDis)
        T.AssertTrue(infoDis.changed)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 100.0, 1e-6)

        -- Re-enable then RestoreAll
        cfg.enabled = true
        StaminaScaler.ApplyToCharacter(fix.character, fix.skillComp, cfg, state)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 140.0, 1e-6)

        local restored = StaminaScaler.RestoreAll(state)
        T.AssertEq(restored, 1)
        T.AssertNear(fix.maxStaminaAttr.BaseValue, 100.0, 1e-6)
    end)

    T.Test("Handles invalid/missing objects gracefully without errors", function()
        Mock.Reset()
        local cfg = ConfigLoader.Defaults()
        local state = StaminaScaler.NewState()

        local ok1, info1 = StaminaScaler.ApplyToCharacter(nil, nil, cfg, state)
        T.AssertFalse(ok1)
        T.AssertContains(info1.error, "Invalid player character")

        local badChar = Mock.MakeUObject("DominionPlayerCharacter /Game/Bad", {})
        local ok2, info2 = StaminaScaler.ApplyToCharacter(badChar, nil, cfg, state)
        T.AssertFalse(ok2)
        T.AssertContains(info2.error, "AttributesComponent")

        local fix = makeFixture({ agilityLevel = 10, baseStamina = 100.0 })
        local ok3, info3 = StaminaScaler.ApplyToCharacter(fix.character, nil, cfg, state)
        T.AssertFalse(ok3)
        T.AssertContains(info3.error, "Invalid SkillComponent")

        -- ResetState and IsAgilitySkillData edge cases
        StaminaScaler.ResetState(state)
        StaminaScaler.ResetState(nil)
        T.AssertFalse(StaminaScaler.IsAgilitySkillData(nil))
        T.AssertFalse(StaminaScaler.IsAgilitySkillData(42))
        T.AssertTrue(StaminaScaler.IsAgilitySkillData({ SkillType = StaminaScaler.ESKILL_AGILITY }))
        T.AssertTrue(StaminaScaler.IsAgilitySkillData(Mock.MakeUObject("SkillData /Game/DA_Agility", { SkillType = 0 })))
        T.AssertFalse(StaminaScaler.IsAgilitySkillData({}))
    end)
end)
