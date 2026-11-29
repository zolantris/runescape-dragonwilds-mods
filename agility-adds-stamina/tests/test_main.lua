-- Tests for AgilityAddsStamina Scripts/main.lua

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local StaminaScaler = require("stamina_scaler")

local function makeTArray(items)
    return {
        ForEach = function(_, cb)
            for i = 1, #items do
                local elem = { get = function() return items[i] end }
                if cb(i, elem) == true then break end
            end
        end,
    }
end

local function makeMainFixture(agilityLevel)
    local maxStaminaAttr = Mock.MakeUObject(
        "MaxStaminaAttribute /Game/Player.Attributes.MaxStaminaAttribute_0",
        { BaseValue = 100.0 }
    )
    local attrValues = { 100.0 }
    local attrComp = Mock.MakeUObject(
        "DominionAttributesComponent /Game/Player.Attributes",
        {
            FloatAttributes = makeTArray({ maxStaminaAttr }),
            AttributeValues = attrValues,
            OnAttributeChanged = function() end,
        }
    )
    local staminaComp = Mock.MakeUObject(
        "StaminaComponent /Game/Player.StaminaComponent",
        {
            GetMaxStamina = function() return attrValues[1] end,
            MaxStaminaChanged = function() end,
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
    local agilitySkillData = Mock.MakeUObject(
        "SkillData /Game/Skills/DA_Skill_Agility.DA_Skill_Agility",
        {
            SkillType = StaminaScaler.ESKILL_AGILITY,
            GetSkillType = function() return StaminaScaler.ESKILL_AGILITY end,
        }
    )
    local skillComp = Mock.MakeUObject(
        "SkillComponent /Game/PlayerController.SkillComponent",
        {
            Skills = makeTArray({ { SkillData = agilitySkillData, CurrentXP = 1000 } }),
            GetSkillLevel = function(_, sd)
                if sd == agilitySkillData then return agilityLevel end
                return 1
            end,
        }
    )
    return {
        character = character,
        skillComp = skillComp,
        maxStaminaAttr = maxStaminaAttr,
        agilitySkillData = agilitySkillData,
    }
end

T.Suite("AgilityAddsStamina main.lua", function()
    T.Test("loads main.lua, registers hooks, and executes all lifecycle callbacks", function()
        Mock.Reset()
        local hooks = {}
        local origRegisterHook = _G.RegisterHook
        local origExecuteWithDelay = _G.ExecuteWithDelay
        local origExecuteInGameThread = _G.ExecuteInGameThread

        _G.RegisterHook = function(path, cb)
            hooks[path] = cb
        end
        _G.ExecuteWithDelay = function(_, cb) cb() end
        _G.ExecuteInGameThread = function(cb) cb() end

        local ok, err = pcall(function()
            package.loaded["main"] = nil
            require("main")

            -- Verify hooks were registered
            T.AssertNotNil(hooks["/Script/Engine.PlayerController:ClientRestart"])
            T.AssertNotNil(hooks["/Script/Dominion.SkillComponent:BP_OnSkillLevelIncreased"])
            T.AssertNotNil(hooks["/Script/Dominion.DominionPlayerCharacter:BP_OnSkillLevelUp"])
            T.AssertNotNil(hooks["/Script/Dominion.DominionAttributesComponent:OnOwnerRevived"])
            T.AssertNotNil(hooks["/Script/Dominion.PauseMenuScreen:Resume"])
            T.AssertNotNil(hooks["/Script/Engine.PlayerController:SetPause"])

            -- Trigger hooks when no player/skillComp exists (covers early-return debug paths)
            hooks["/Script/Engine.PlayerController:ClientRestart"]()

            -- Register character without skillComp
            local fx = makeMainFixture(11)
            Mock.RegisterClassInstance("DominionPlayerCharacter", fx.character)
            hooks["/Script/Dominion.DominionAttributesComponent:OnOwnerRevived"]()

            -- Register skillComp as well and trigger level-up hooks
            Mock.RegisterClassInstance("SkillComponent", fx.skillComp)
            hooks["/Script/Dominion.SkillComponent:BP_OnSkillLevelIncreased"](nil, { get = function() return fx.agilitySkillData end })
            hooks["/Script/Dominion.DominionPlayerCharacter:BP_OnSkillLevelUp"](nil, { get = function() return fx.agilitySkillData end })
            T.AssertTrue(fx.maxStaminaAttr.BaseValue > 100.0)

            -- Trigger PauseMenuResume and SetPause(false) / SetPause(true)
            hooks["/Script/Dominion.PauseMenuScreen:Resume"]()
            hooks["/Script/Engine.PlayerController:SetPause"](nil, { get = function() return true end })
            hooks["/Script/Engine.PlayerController:SetPause"](nil, { get = function() return false end })

            -- Exercise fallback paths when ExecuteInGameThread / ExecuteWithDelay are nil
            _G.ExecuteInGameThread = nil
            hooks["/Script/Engine.PlayerController:ClientRestart"]()
            hooks["/Script/Dominion.PauseMenuScreen:Resume"]()
            hooks["/Script/Engine.PlayerController:SetPause"](nil, { get = function() return false end })

            _G.ExecuteWithDelay = nil
            hooks["/Script/Engine.PlayerController:ClientRestart"]()
            hooks["/Script/Dominion.PauseMenuScreen:Resume"]()
            hooks["/Script/Engine.PlayerController:SetPause"](nil, { get = function() return false end })
        end)

        _G.RegisterHook = origRegisterHook
        _G.ExecuteWithDelay = origExecuteWithDelay
        _G.ExecuteInGameThread = origExecuteInGameThread
        package.loaded["main"] = nil

        if not ok then error(err) end
    end)

    T.Test("handles RegisterHook errors and missing RegisterHook gracefully", function()
        Mock.Reset()
        local origRegisterHook = _G.RegisterHook
        local origExecuteWithDelay = _G.ExecuteWithDelay
        local origExecuteInGameThread = _G.ExecuteInGameThread

        _G.ExecuteWithDelay = function(_, cb) cb() end
        _G.ExecuteInGameThread = function(cb) cb() end

        local ok, err = pcall(function()
            _G.RegisterHook = function() error("simulated hook error") end
            package.loaded["main"] = nil
            require("main")

            _G.RegisterHook = nil
            package.loaded["main"] = nil
            require("main")
        end)

        _G.RegisterHook = origRegisterHook
        _G.ExecuteWithDelay = origExecuteWithDelay
        _G.ExecuteInGameThread = origExecuteInGameThread
        package.loaded["main"] = nil

        if not ok then error(err) end
    end)

    T.Test("reloads config on PauseMenuResume and handles warnings/errors/debug", function()
        Mock.Reset()
        local hooks = {}
        local origRegisterHook = _G.RegisterHook
        local origExecuteWithDelay = _G.ExecuteWithDelay
        local origExecuteInGameThread = _G.ExecuteInGameThread
        local origIoOpen = io.open

        _G.RegisterHook = function(path, cb) hooks[path] = cb end
        _G.ExecuteWithDelay = function(_, cb) cb() end
        _G.ExecuteInGameThread = function(cb) cb() end

        local fakeConfigText = nil
        io.open = function(path, mode)
            if type(path) == "string" and path:match("config%.json$") and mode == "r" then
                if fakeConfigText == nil then return nil end
                local content = fakeConfigText
                return {
                    read = function() return content end,
                    close = function() end,
                }
            end
            return origIoOpen(path, mode)
        end

        local ok, err = pcall(function()
            -- 1. Load with missing config (triggers loadErr + readFileText nil)
            fakeConfigText = nil
            package.loaded["main"] = nil
            require("main")

            -- 2. Reload with malformed JSON (triggers err branch in reloadConfigAndRefresh)
            fakeConfigText = "{ bad json"
            hooks["/Script/Dominion.PauseMenuScreen:Resume"]()

            -- 3. Reload with valid config with debug=true and a warning (negative stamina_per_level)
            fakeConfigText = '{"enabled": true, "stamina_per_level": -1, "start_level": 1, "debug": true}'
            hooks["/Script/Dominion.PauseMenuScreen:Resume"]()

            -- 4. Load with warnings at startup + debug=true
            package.loaded["main"] = nil
            require("main")

            -- Trigger refreshPlayer with invalid character (covers logDebug when debug=true)
            hooks["/Script/Engine.PlayerController:ClientRestart"]()
        end)

        io.open = origIoOpen
        _G.RegisterHook = origRegisterHook
        _G.ExecuteWithDelay = origExecuteWithDelay
        _G.ExecuteInGameThread = origExecuteInGameThread
        package.loaded["main"] = nil

        if not ok then error(err) end
    end)
end)
