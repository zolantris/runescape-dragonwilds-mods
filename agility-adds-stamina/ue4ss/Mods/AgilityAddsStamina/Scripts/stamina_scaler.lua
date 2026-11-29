-- AgilityAddsStamina - Runtime Max Stamina Scaler (Non-Persistent)
-- Adjusts transient UMaxStaminaAttribute.BaseValue in memory based on Agility level.
-- Does not modify character save JSON, skill XP, or perks.

local StaminaScaler = {}

-- From UHTHeaderDump/Dominion/Public/ESkill.h:
-- Invalid = 0, Agility = 1, Artisan = 2, ...
StaminaScaler.ESKILL_AGILITY = 1

function StaminaScaler.NewState()
    return {
        snapshots = {}, -- [attrKey] = { attr = UObject, attrComp = UObject, originalBase = number, lastBonus = number }
    }
end

function StaminaScaler.ResetState(state)
    if type(state) == "table" then
        state.snapshots = {}
    end
end

local function isValidObj(obj)
    if obj == nil then
        return false
    end
    if type(obj) == "table" or type(obj) == "userdata" then
        local ok, valid = pcall(function()
            if type(obj.IsValid) == "function" then
                return obj:IsValid()
            end
            return true
        end)
        return ok and valid == true
    end
    return false
end

local function getObjectKey(obj)
    if not isValidObj(obj) then
        return nil
    end
    local ok, name = pcall(function()
        if type(obj.GetFullName) == "function" then
            return obj:GetFullName()
        end
        return nil
    end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return tostring(obj)
end

local function forEachArray(arr, fn)
    if arr == nil then
        return
    end
    local hasForEach = false
    pcall(function()
        hasForEach = (type(arr.ForEach) == "function")
    end)
    if hasForEach then
        pcall(function()
            arr:ForEach(function(index, elem)
                local val = elem
                if type(elem) == "userdata" or (type(elem) == "table" and type(elem.get) == "function") then
                    local gOk, gVal = pcall(function() return elem:get() end)
                    if gOk and gVal ~= nil then
                        val = gVal
                    end
                end
                return fn(index, val)
            end)
        end)
        return
    end

    if type(arr) == "table" then
        for i = 1, #arr do
            local stop = fn(i, arr[i])
            if stop == true then
                return
            end
        end
    end
end

function StaminaScaler.CalculateBonus(agilityLevel, cfg)
    if type(cfg) ~= "table" or not cfg.enabled then
        return 0
    end
    if type(agilityLevel) ~= "number" or agilityLevel ~= agilityLevel then
        return 0
    end

    local startLevel = type(cfg.start_level) == "number" and cfg.start_level or 1
    local perLevel = type(cfg.stamina_per_level) == "number" and cfg.stamina_per_level or 0
    if perLevel <= 0 then
        return 0
    end

    local effectiveLevels = agilityLevel - startLevel
    if effectiveLevels <= 0 then
        return 0
    end

    local bonus = math.ceil(effectiveLevels * perLevel)
    if type(cfg.max_bonus) == "number" and bonus > cfg.max_bonus then
        bonus = cfg.max_bonus
    end

    return bonus
end

function StaminaScaler.IsAgilitySkillData(skillData)
    if not isValidObj(skillData) then
        return false
    end

    local ok, skillType = pcall(function()
        if type(skillData.GetSkillType) == "function" then
            return skillData:GetSkillType()
        end
        return skillData.SkillType
    end)
    if ok and skillType == StaminaScaler.ESKILL_AGILITY then
        return true
    end

    local nameOk, fullName = pcall(function()
        if type(skillData.GetFullName) == "function" then
            return skillData:GetFullName()
        end
        return ""
    end)
    if nameOk and type(fullName) == "string" and fullName:lower():find("agility", 1, true) then
        return true
    end

    return false
end

function StaminaScaler.GetAgilityLevel(skillComp)
    if not isValidObj(skillComp) then
        return nil, "Invalid SkillComponent"
    end

    local agilitySkillData = nil
    local okSkills, skills = pcall(function() return skillComp.Skills end)
    if okSkills and skills ~= nil then
        forEachArray(skills, function(_, entry)
            if entry ~= nil then
                local sdOk, sd = pcall(function() return entry.SkillData end)
                if sdOk and StaminaScaler.IsAgilitySkillData(sd) then
                    agilitySkillData = sd
                    return true
                end
            end
        end)
    end

    if not agilitySkillData then
        return nil, "Agility SkillData not found in SkillComponent.Skills"
    end

    local lvlOk, level = pcall(function()
        return skillComp:GetSkillLevel(agilitySkillData)
    end)
    if not lvlOk or type(level) ~= "number" then
        return nil, "GetSkillLevel failed for Agility"
    end

    return level, nil
end

function StaminaScaler.FindMaxStaminaAttribute(attrComp)
    if not isValidObj(attrComp) then
        return nil, "Invalid AttributesComponent", nil
    end

    local found = nil
    local foundIndex = nil
    local okArr, floatAttrs = pcall(function() return attrComp.FloatAttributes end)
    if okArr and floatAttrs ~= nil then
        forEachArray(floatAttrs, function(index, attr)
            if isValidObj(attr) then
                local nameOk, fullName = pcall(function()
                    if type(attr.GetFullName) == "function" then
                        return attr:GetFullName()
                    end
                    return ""
                end)
                if nameOk and type(fullName) == "string" and fullName:find("MaxStaminaAttribute", 1, true) then
                    found = attr
                    foundIndex = index
                    return true
                end
            end
        end)
    end

    if not found then
        return nil, "MaxStaminaAttribute not found in FloatAttributes", nil
    end
    return found, nil, foundIndex
end

local function updateAttributeValueSlot(attrComp, attrIndex, bonusDelta)
    if not attrIndex or bonusDelta == 0 then
        return
    end
    pcall(function()
        local values = attrComp.AttributeValues
        if values ~= nil and type(values[attrIndex]) == "number" then
            values[attrIndex] = values[attrIndex] + bonusDelta
        end
    end)
end

local function notifyAttributeChanged(attrComp, attr, character, targetBase)
    pcall(function()
        if type(attrComp.OnAttributeChanged) == "function" then
            attrComp:OnAttributeChanged(attr)
        end
    end)
    if isValidObj(character) then
        pcall(function()
            local staminaComp = nil
            if type(character.GetStaminaComponent) == "function" then
                staminaComp = character:GetStaminaComponent()
            else
                staminaComp = character.StaminaComponent
            end
            if isValidObj(staminaComp) and type(staminaComp.MaxStaminaChanged) == "function" then
                local newMax = targetBase
                if type(staminaComp.GetMaxStamina) == "function" then
                    local okMax, curMax = pcall(function() return staminaComp:GetMaxStamina() end)
                    if okMax and type(curMax) == "number" and curMax > targetBase then
                        newMax = curMax
                    end
                end
                staminaComp:MaxStaminaChanged(newMax)
            end
        end)
    end
end

function StaminaScaler.ApplyToCharacter(character, skillComp, cfg, state, logFn)
    local log = type(logFn) == "function" and logFn or function() end
    if type(state) ~= "table" then
        state = StaminaScaler.NewState()
    end
    if not isValidObj(character) then
        return false, { error = "Invalid player character" }
    end

    local attrCompOk, attrComp = pcall(function()
        if type(character.GetPlayerAttributesComponent) == "function" then
            return character:GetPlayerAttributesComponent()
        end
        return character.AttributesComponent
    end)
    if not attrCompOk or not isValidObj(attrComp) then
        return false, { error = "AttributesComponent not found on character" }
    end

    local maxStaminaAttr, attrErr, attrIndex = StaminaScaler.FindMaxStaminaAttribute(attrComp)
    if not maxStaminaAttr then
        return false, { error = attrErr }
    end

    local attrKey = getObjectKey(maxStaminaAttr)
    local snap = state.snapshots[attrKey]
    if not snap then
        local baseOk, baseVal = pcall(function() return maxStaminaAttr.BaseValue end)
        if not baseOk or type(baseVal) ~= "number" then
            return false, { error = "Could not read MaxStaminaAttribute.BaseValue" }
        end
        snap = {
            attr = maxStaminaAttr,
            attrComp = attrComp,
            character = character,
            attrIndex = attrIndex,
            originalBase = baseVal,
            lastBonus = 0,
        }
        state.snapshots[attrKey] = snap
    else
        snap.attr = maxStaminaAttr
        snap.attrComp = attrComp
        snap.character = character
        snap.attrIndex = attrIndex
    end

    local agilityLevel = nil
    local bonus = 0
    if cfg and cfg.enabled then
        local lvl, lvlErr = StaminaScaler.GetAgilityLevel(skillComp)
        if lvl == nil then
            return false, { error = lvlErr }
        end
        agilityLevel = lvl
        bonus = StaminaScaler.CalculateBonus(agilityLevel, cfg)
    end

    local targetBase = snap.originalBase + bonus
    local curOk, currentBase = pcall(function() return maxStaminaAttr.BaseValue end)
    local changed = (not curOk) or (math.abs(currentBase - targetBase) > 1e-4)

    if changed then
        local bonusDelta = bonus - (snap.lastBonus or 0)
        local setOk, setErr = pcall(function()
            maxStaminaAttr.BaseValue = targetBase
        end)
        if not setOk then
            return false, { error = "Failed to set BaseValue: " .. tostring(setErr) }
        end
        updateAttributeValueSlot(attrComp, attrIndex, bonusDelta)
        notifyAttributeChanged(attrComp, maxStaminaAttr, character, targetBase)
        snap.lastBonus = bonus

        local reportedMax = nil
        pcall(function()
            local sc = type(character.GetStaminaComponent) == "function" and character:GetStaminaComponent() or character.StaminaComponent
            if isValidObj(sc) and type(sc.GetMaxStamina) == "function" then
                reportedMax = sc:GetMaxStamina()
            end
        end)
        log(string.format(
            "Applied Agility Adds Stamina: level=%s, base=%.1f -> %.1f (+%.1f), GetMaxStamina=%s",
            tostring(agilityLevel), snap.originalBase, targetBase, bonus, tostring(reportedMax)
        ))
    end

    return true, {
        agilityLevel = agilityLevel,
        originalBase = snap.originalBase,
        bonus = bonus,
        newBase = targetBase,
        changed = changed,
    }
end

function StaminaScaler.RestoreAll(state, logFn)
    local log = type(logFn) == "function" and logFn or function() end
    if type(state) ~= "table" or type(state.snapshots) ~= "table" then
        return 0
    end

    local restored = 0
    for key, snap in pairs(state.snapshots) do
        if snap and isValidObj(snap.attr) then
            local setOk = pcall(function()
                snap.attr.BaseValue = snap.originalBase
            end)
            if setOk then
                if isValidObj(snap.attrComp) then
                    updateAttributeValueSlot(snap.attrComp, snap.attrIndex, -(snap.lastBonus or 0))
                    notifyAttributeChanged(snap.attrComp, snap.attr, snap.character, snap.originalBase)
                end
                restored = restored + 1
                log(string.format("Restored MaxStamina BaseValue to %.1f (%s)", snap.originalBase, tostring(key)))
            end
        end
    end

    state.snapshots = {}
    return restored
end

return StaminaScaler
