-- ArcaneWilds - Stamina cost helper for spell cues.
-- Drains stamina through the game's real UStaminaComponent API (UHTHeaderDump:
-- StaminaComponent.h -> DecreaseStamina(float), GetStamina()). The extra candidates below are
-- only defensive fallbacks should the API differ between game versions.

local StaminaCost = {}

local CONSUME_FUNCS = {
    "DecreaseStamina", "ConsumeStamina", "UseStamina", "SpendStamina", "RemoveStamina", "DrainStamina", "ReduceStamina",
}
local DELTA_FUNCS = { "ModifyStamina", "ChangeStamina", "AddStamina", "AdjustStamina" }
local CURRENT_GETTERS = { "GetStamina", "GetCurrentStamina" }
local CURRENT_PROPS = { "CurrentStamina", "Stamina" }

local function IsValid(obj)
    if not obj then return false end
    local ok, v = pcall(function() return obj:IsValid() end)
    return ok and v == true
end

local function HasFunc(obj, name)
    local ok, fn = pcall(function() return obj[name] end)
    if not ok or fn == nil then return false end
    local t = type(fn)
    return t == "function" or t == "userdata"
end

function StaminaCost.GetStaminaComponent(pawn)
    if not IsValid(pawn) then return nil end
    local comp = nil
    pcall(function()
        if HasFunc(pawn, "GetStaminaComponent") then comp = pawn:GetStaminaComponent() end
    end)
    if not IsValid(comp) then
        pcall(function() comp = pawn.StaminaComponent end)
    end
    if IsValid(comp) then return comp end
    return nil
end

function StaminaCost.GetCurrent(comp)
    if not IsValid(comp) then return nil end
    for _, name in ipairs(CURRENT_GETTERS) do
        if HasFunc(comp, name) then
            local ok, v = pcall(function() return comp[name](comp) end)
            if ok and tonumber(v) then return tonumber(v) end
        end
    end
    for _, name in ipairs(CURRENT_PROPS) do
        local ok, v = pcall(function() return comp[name] end)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return nil
end

-- Normalizes a raw cost into a non-negative number (nil when not a usable cost).
function StaminaCost.NormalizeCost(raw)
    local n = tonumber(raw)
    if not n or n ~= n or n <= 0 then return nil end
    return n
end

-- Drains `amount` stamina from the pawn. Returns (ok, methodUsed). Never errors.
function StaminaCost.Consume(pawn, amount, logFn)
    local cost = StaminaCost.NormalizeCost(amount)
    if not cost then return false, "no-cost" end
    local comp = StaminaCost.GetStaminaComponent(pawn)
    if not comp then
        if logFn then logFn("Stamina cue skipped: no StaminaComponent on player") end
        return false, "no-component"
    end

    local function note(method)
        if logFn and StaminaCost._lastMethod ~= method then
            StaminaCost._lastMethod = method
            logFn(string.format("Stamina drained via %s (cost=%s)", method, tostring(cost)))
        end
    end

    for _, name in ipairs(CONSUME_FUNCS) do
        if HasFunc(comp, name) then
            local ok, res = pcall(function() return comp[name](comp, cost) end)
            if ok and res ~= false then note(name); return true, name end
        end
    end
    for _, name in ipairs(DELTA_FUNCS) do
        if HasFunc(comp, name) then
            local ok, res = pcall(function() return comp[name](comp, -cost) end)
            if ok and res ~= false then note(name); return true, name end
        end
    end
    for _, name in ipairs(CURRENT_PROPS) do
        local okR, cur = pcall(function() return comp[name] end)
        if okR and tonumber(cur) then
            local okW = pcall(function() comp[name] = math.max(0.0, tonumber(cur) - cost) end)
            if okW then note("property:" .. name); return true, "property:" .. name end
        end
    end
    if logFn then logFn("Stamina cue failed: no usable consume function on StaminaComponent") end
    return false, "unsupported"
end

-- Scale a stamina cost down by the player's skill level and max refund percentage (at level 99),
-- rounding to the nearest integer (0 skips deduction).
-- Formula: floor(baseCost * (1 - (skillLevel / 99) * (maxRefundPct / 100)) + 0.5)
function StaminaCost.ApplySkillRefund(baseCost, pawn, entry, cueParams)
    local cost = StaminaCost.NormalizeCost(baseCost)
    if not cost then return 0, nil, nil, nil end
    if cueParams and cueParams.scaleCost == false then
        return math.max(0, math.floor(cost + 0.5)), nil, nil, nil
    end

    local def = entry and entry.customDef
    local skillName = (cueParams and cueParams.costScalingSkill) or (def and def.costScalingSkill)
    local maxRefundPct = (cueParams and cueParams.costMaxRefundPct)
    if maxRefundPct == nil and def then
        maxRefundPct = def.costMaxRefundPct
    end

    if type(skillName) ~= "string" then return math.max(0, math.floor(cost + 0.5)), nil, nil, nil end
    skillName = skillName:gsub("^%s*(.-)%s*$", "%1")
    if skillName == "" or skillName:lower() == "none" then
        return math.max(0, math.floor(cost + 0.5)), nil, nil, nil
    end

    local pct = tonumber(maxRefundPct)
    if not pct or pct <= 0 then
        return math.max(0, math.floor(cost + 0.5)), nil, nil, nil
    end
    pct = math.max(0.0, math.min(100.0, pct))

    if not IsValid(pawn) then
        return math.max(0, math.floor(cost + 0.5)), skillName, nil, pct
    end

    local okPS, ProgressionScaling = pcall(require, "progression_scaling")
    if not okPS or not ProgressionScaling or type(ProgressionScaling.GetPlayerSkillLevel) ~= "function" then
        return math.max(0, math.floor(cost + 0.5)), skillName, nil, pct
    end

    local okLvl, rawLvl = pcall(ProgressionScaling.GetPlayerSkillLevel, nil, pawn, skillName)
    local skillLevel = okLvl and tonumber(rawLvl) or nil
    if not skillLevel or skillLevel <= 0 then
        return math.max(0, math.floor(cost + 0.5)), skillName, nil, pct
    end
    skillLevel = math.max(1.0, math.min(99.0, skillLevel))

    local refundFraction = (skillLevel / 99.0) * (pct / 100.0)
    local scaled = math.max(0, math.floor(cost * (1.0 - refundFraction) + 0.5))
    return scaled, skillName, skillLevel, pct
end

-- Resolve the stamina cost required to cast a spell entry.
-- Sums explicit spell/cue stamina costs (e.g. `stamina` cues or `staminaCost` fields)
-- and falls back to native `spellObj.StaminaCost` / `BaseStaminaCost` when present.
-- When `pawn` is provided, applies any configured skill-based cost refund.
function StaminaCost.ResolveSpellStaminaCost(entry, pawn)
    if not entry then return 0 end

    local total = 0
    local def = entry.customDef
    local topCost = StaminaCost.NormalizeCost(entry.staminaCost or (def and def.staminaCost))
    if topCost then
        total = total + StaminaCost.ApplySkillRefund(topCost, pawn, entry, nil)
    end

    if entry.timeline and type(entry.timeline.cues) == "table" then
        for _, cue in ipairs(entry.timeline.cues) do
            if cue and cue.enabled ~= false and type(cue.params) == "table" then
                local c = StaminaCost.NormalizeCost(cue.params.staminaCost)
                if c then
                    total = total + StaminaCost.ApplySkillRefund(c, pawn, entry, cue.params)
                end
            end
        end
    elseif def and type(def.jsonCues) == "table" then
        for _, cue in ipairs(def.jsonCues) do
            if type(cue) == "table" and cue.enabled ~= false then
                local raw = cue.staminaCost
                if raw == nil and tostring(cue.type or ""):lower() == "stamina" then
                    raw = cue.cost
                end
                local c = StaminaCost.NormalizeCost(raw)
                if c then
                    total = total + StaminaCost.ApplySkillRefund(c, pawn, entry, cue)
                end
            end
        end
    end

    if total <= 0 and IsValid(entry.spellObj) then
        for _, prop in ipairs({ "StaminaCost", "BaseStaminaCost" }) do
            local ok, v = pcall(function() return entry.spellObj[prop] end)
            if ok then
                local c = StaminaCost.NormalizeCost(v)
                if c then
                    total = StaminaCost.ApplySkillRefund(c, pawn, entry, nil)
                    break
                end
            end
        end
    end

    return total
end

-- Check whether the player has sufficient stamina to cast `entry`.
-- Returns: (ok, staminaInfoOrNil)
function StaminaCost.HasSufficientStaminaForSpellEntry(pawn, entry, debugLogFn)
    if not IsValid(pawn) or not entry then
        return true, nil
    end
    local comp = StaminaCost.GetStaminaComponent(pawn)
    if not comp then
        return true, nil
    end
    local cur = StaminaCost.GetCurrent(comp)
    if cur == nil then
        return true, nil
    end

    local required = StaminaCost.ResolveSpellStaminaCost(entry, pawn)
    if (required > 0 and cur < required) or (required <= 0 and cur <= 0) then
        if debugLogFn then
            debugLogFn(string.format("Insufficient stamina for [%s]: need %.1f, have %.1f",
                tostring(entry.shortName or "Spell"), required, cur))
        end
        return false, {
            spellName = tostring(entry.shortName or "Spell"),
            required = required,
            current = cur
        }
    end

    return true, nil
end

return StaminaCost
