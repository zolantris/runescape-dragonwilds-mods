-- ArcaneWilds - Combo Execution, Montage Pacing & Input Helpers
-- Handles weighted macro selection, notify-safe speed clamps, spell triggering, and anchor return state.

local RuleParser = require("rule_parser")
local SpellScanner = require("spell_scanner")
local CustomSpells = require("custom_spells")
local TimelineRunner = require("timeline_runner")
local ConfigManager = require("config_manager")
local EquipmentRunes = require("equipment_runes")
local ProgressionScaling = require("progression_scaling")
local DirectionResolver = require("direction_resolver")

local CombatEngine = {}

CombatEngine.DEFAULT_CAST_LOCKOUT_TIMEOUT_SEC = 4.5

-- Detect whether the player pawn is dead / incapacitated (UHealthComponent::IsDead or HP <= 0).
-- Never call TriggerModularAbilityForPlayer on a dead pawn or CastingTag can get stuck across respawn!
function CombatEngine.IsPlayerDead(pawn)
    if not pawn then return true end
    local okValid, valid = pcall(function() return pawn:IsValid() end)
    if not okValid or not valid then return true end

    local dead = false
    pcall(function()
        local hComp = pawn.HealthComponent
        if hComp and hComp:IsValid() then
            if hComp.IsDead then
                local okD, isD = pcall(function() return hComp:IsDead() end)
                if okD and isD == true then
                    dead = true
                    return
                end
            end
            local hp = nil
            if hComp.GetAuthoritativeHealth then
                local okH, v = pcall(function() return tonumber(hComp:GetAuthoritativeHealth()) end)
                if okH and v ~= nil then hp = v end
            end
            if hp == nil and hComp.GetLocalHealth then
                local okH, v = pcall(function() return tonumber(hComp:GetLocalHealth()) end)
                if okH and v ~= nil then hp = v end
            end
            if hp ~= nil and hp <= 0.01 then
                dead = true
            end
        end
    end)
    return dead
end

-- Returns (hasTag, canQuery) for combatMagic.CastingTag on GameplayTagsComponent.
-- canQuery is true when the component exposes a tag-presence or tag-count query method.
function CombatEngine.HasStuckCastingTag(combatMagic)
    if not combatMagic or not combatMagic:IsValid() then
        return false, false
    end
    local hasTag, canQuery = false, false
    pcall(function()
        local castingTag = combatMagic.CastingTag
        local tagsComp = combatMagic.GameplayTagsComponent
        if castingTag == nil or not tagsComp or not tagsComp:IsValid() then
            return
        end
        if tagsComp.GetTagCount then
            local ok, cnt = pcall(function() return tonumber(tagsComp:GetTagCount(castingTag)) end)
            if ok and cnt ~= nil then
                canQuery = true
                hasTag = cnt > 0
                return
            end
        end
        if tagsComp.HasTag then
            local ok, present = pcall(function() return tagsComp:HasTag(castingTag) end)
            if ok and type(present) == "boolean" then
                canQuery = true
                hasTag = present
                return
            end
        end
        if tagsComp.HasMatchingGameplayTag then
            local ok, present = pcall(function() return tagsComp:HasMatchingGameplayTag(castingTag) end)
            if ok and type(present) == "boolean" then
                canQuery = true
                hasTag = present
                return
            end
        end
    end)
    return hasTag, canQuery
end

-- Clear any stuck Dragonwilds spell-casting lockouts (CurrentSpellActor / CastingTag)
-- so PlayerActionPerformer::ActionBlockingQueries never permanently locks out Block, Attack, or tools (e.g. shovel).
-- When tagOnly is true, only removes CastingTag without calling Server_CancelSpell (safe while using non-magic tools).
function CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, reason, tagOnly)
    if not pawn or not pawn:IsValid() or not combatMagic or not combatMagic:IsValid() then
        return false
    end
    local clearedAny = false
    if not tagOnly then
        pcall(function()
            local curActor = combatMagic.CurrentSpellActor
            if curActor and curActor:IsValid() and combatMagic.Server_CancelSpell then
                combatMagic:Server_CancelSpell()
                clearedAny = true
            end
        end)
    end
    pcall(function()
        local castingTag = combatMagic.CastingTag
        if castingTag ~= nil then
            local bpLib = StaticFindObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary")
            local tagsComp = combatMagic.GameplayTagsComponent
            local maxPasses = 16
            for pass = 1, maxPasses do
                local stillPresent, canQuery = CombatEngine.HasStuckCastingTag(combatMagic)
                if pass > 1 and (not canQuery or not stillPresent) then
                    break
                end
                local removedThisPass = false
                if bpLib and bpLib:IsValid() and bpLib.RemoveTagFromPlayerCharacter then
                    pcall(function()
                        bpLib:RemoveTagFromPlayerCharacter(pawn, castingTag)
                        clearedAny = true
                        removedThisPass = true
                    end)
                end
                if tagsComp and tagsComp:IsValid() then
                    if tagsComp.ClearLocalTag then
                        pcall(function()
                            tagsComp:ClearLocalTag(castingTag)
                            clearedAny = true
                            removedThisPass = true
                        end)
                    elseif tagsComp.RemoveLocalTag then
                        pcall(function()
                            tagsComp:RemoveLocalTag(castingTag)
                            clearedAny = true
                            removedThisPass = true
                        end)
                    end
                end
                if not canQuery or not removedThisPass then
                    break
                end
            end
        end
    end)
    if clearedAny and debugLogFn and reason then
        debugLogFn("Cleared spell casting lockout (" .. tostring(reason) .. ")")
    end
    return clearedAny
end

function CombatEngine.RecoverFromDeathOrRespawn(config, state, combatMagic, pawn, logFn, debugLogFn, reason)
    CombatEngine.ResetAllState(config, state, combatMagic, pawn, debugLogFn, reason or "death-recovery")
    if state then
        state.ModifierHeld = false
        state.PrimaryAttackHeld = false
    end

    CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, reason or "death-recovery")
    if logFn and reason then
        logFn("Recovered combat/casting state (" .. tostring(reason) .. ")")
    end
end

local function GetMacroStartCategory(macro)
    if not macro or not macro.stages or not macro.stages[1] then return nil end
    local st1 = macro.stages[1]
    if st1.elementLower and st1.elementLower ~= "" and st1.elementLower ~= "*" then
        return st1.elementLower
    end
    local firstStep = st1.steps and st1.steps[1]
    if firstStep and firstStep.token and firstStep.token ~= "" and tonumber(firstStep.token) == nil then
        return firstStep.token:lower()
    end
    return nil
end

local function GetMacroStartSpellToken(macro)
    if not macro or not macro.stages or not macro.stages[1] then return nil end
    local firstStep = macro.stages[1].steps and macro.stages[1].steps[1]
    if firstStep and firstStep.token and firstStep.token ~= "" and tonumber(firstStep.token) == nil then
        return firstStep.token:lower()
    end
    return nil
end

local function DetectActiveStartingSpell(pawn, combatMagic, state)
    local spellName = nil
    if combatMagic and combatMagic:IsValid() then
        pcall(function()
            if combatMagic.CurrentSpellActor and combatMagic.CurrentSpellActor:IsValid() then
                local d = combatMagic.CurrentSpellActor.Data
                if d and d:IsValid() then
                    spellName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(d))
                end
            end
        end)
        if not spellName then
            pcall(function()
                if combatMagic.LastChainedSpell and combatMagic.LastChainedSpell:IsValid() then
                    spellName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(combatMagic.LastChainedSpell))
                end
            end)
        end
    end
    -- Keep canonical asset shortName (e.g. "DA_Spell_Primary_Earth_01") so element identity is never lost
    return spellName
end

function CombatEngine.PickWeightedMacroForElement(state, anchorCategory, activeStartingSpell, config, pawn)
    if #state.ParsedMacros == 0 then return nil end

    local firstLockedInfo = nil
    local function IsMacroAllowed(m)
        if not config or not pawn then return true end
        local ok, lockInfo = ProgressionScaling.CheckMacroUnlocked(config, nil, pawn, state, m, ConfigManager.ResolveStepEntry)
        if ok ~= true and not firstLockedInfo and lockInfo then
            firstLockedInfo = lockInfo
        end
        return ok == true
    end

    local anchorLower = (anchorCategory and anchorCategory ~= "") and anchorCategory:lower() or nil
    local anchorBase = anchorLower and anchorLower:gsub("_wand$", ""):gsub("_hold$", "") or nil
    local startSpellLower = (activeStartingSpell and activeStartingSpell ~= "") and activeStartingSpell:lower() or nil

    -- Derive element/category from activeStartingSpell if anchorCategory is missing or stale
    local derivedFromSpell = nil
    if startSpellLower and state.SpellRegistry and state.SpellRegistry[startSpellLower] then
        local regEntry = state.SpellRegistry[startSpellLower]
        if regEntry.categoryTag and regEntry.categoryTag ~= "" then
            derivedFromSpell = regEntry.categoryTag:lower()
        end
    end

    -- Equipped/anchor element is authoritative; fall back to spell's category if no anchor is set.
    local requiredCat = anchorLower or derivedFromSpell or startSpellLower
    if not requiredCat then return nil end

    local requiredBase = requiredCat:gsub("_wand$", ""):gsub("_hold$", "")
    local candidates = {}

    -- Priority 1: Exact element/category match on Stage 1 (e.g. "air" matches ALL "air@..." rules
    -- regardless of which opener spell they start with, so weights are respected across all rules!).
    for _, m in ipairs(state.ParsedMacros) do
        local mCat = GetMacroStartCategory(m)
        if mCat and mCat == requiredCat and IsMacroAllowed(m) then
            table.insert(candidates, m)
        end
    end

    -- Priority 2: Same base element match (e.g. "air_wand" <-> "air"), NEVER crossing into another element
    if #candidates == 0 then
        for _, m in ipairs(state.ParsedMacros) do
            local mCat = GetMacroStartCategory(m)
            local mBase = mCat and mCat:gsub("_wand$", ""):gsub("_hold$", "") or nil
            if mBase and mBase == requiredBase and IsMacroAllowed(m) then
                table.insert(candidates, m)
            end
        end
    end

    -- Priority 3: Fallback match by exact starting spell asset if no category rule matched
    if #candidates == 0 and startSpellLower then
        for _, m in ipairs(state.ParsedMacros) do
            local st1 = m.stages and m.stages[1]
            local firstStep = st1 and st1.steps and st1.steps[1]
            local resolvedFirst = firstStep and ConfigManager.ResolveStepEntry(state, st1, firstStep)
            local resolvedShort = resolvedFirst and resolvedFirst.shortName and resolvedFirst.shortName:lower() or nil
            if resolvedShort and resolvedShort == startSpellLower and IsMacroAllowed(m) then
                table.insert(candidates, m)
            end
        end
    end

    if #candidates == 0 then return nil, firstLockedInfo end

    local totalWeight = 0.0
    for _, m in ipairs(candidates) do
        totalWeight = totalWeight + (m.weight or 1.0)
    end
    if totalWeight <= 0.0 then return candidates[1] end

    local roll = math.random() * totalWeight
    local acc = 0.0
    for _, m in ipairs(candidates) do
        acc = acc + (m.weight or 1.0)
        if roll <= acc then return m end
    end
    return candidates[#candidates]
end

function CombatEngine.SetAllComboMontageRates(config, state, targetRate)
    local clampMax = math.max(1.0, tonumber(config.MaxFinisherSpeedClamp) or 5.0)
    for _, entry in pairs(state.SpellRegistry) do
        local montage = entry.montageObj
        if montage and montage:IsValid() then
            -- Keep shared UAnimMontage.RateScale at 1.0 when restoring, or cap safely if priming
            if targetRate == 1.0 then
                pcall(function() montage.RateScale = 1.0 end)
            elseif (entry.isClamped or entry.isSmash) and (config.EnableFinisherSpeedClamp ~= false) then
                pcall(function() montage.RateScale = math.min(targetRate, clampMax) end)
            else
                pcall(function() montage.RateScale = targetRate end)
            end
        end
    end
end

function CombatEngine.IsNotifyClampedEntry(entry)
    if not entry then return false end
    local sName = (entry.shortName or ""):lower()
    local mName = (entry.montageName or ""):lower()
    return entry.isClamped
        or entry.isSmash
        or sName:find("slam") ~= nil
        or sName:find("smash") ~= nil
        or sName:find("meteor") ~= nil
        or mName:find("meteor") ~= nil
        or mName:find("slam") ~= nil
end


function CombatEngine.GetActiveMontageObj(pawn)
    local activeMontage = nil
    if pawn and pawn:IsValid() then
        pcall(function()
            local mesh = pawn.Mesh
            if mesh and mesh:IsValid() then
                local animInst = mesh:GetAnimInstance()
                if animInst and animInst:IsValid() then
                    local m = animInst:GetCurrentActiveMontage()
                    if m and m:IsValid() then
                        activeMontage = m
                    end
                end
            end
        end)
    end
    return activeMontage
end

function CombatEngine.IsSpellCastInFlight(state, pawn, combatMagic, now, timeoutSec)
    local curTime = tonumber(now) or os.clock()
    local maxSec = math.max(0.5, tonumber(timeoutSec) or CombatEngine.DEFAULT_CAST_LOCKOUT_TIMEOUT_SEC)

    -- Never keep an in-flight cast lock if the player has switched away from the original item
    -- that started the cast (e.g. Wand -> Staff, or Staff -> Shovel / Seeds).
    if state and state.CastStartedWeaponName ~= nil then
        local curWeaponName = state.LastKnownWeaponName
        if pawn and pawn:IsValid() then
            local equipInfo = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn)
            if equipInfo and equipInfo.checked then
                curWeaponName = equipInfo.hasMagicWeapon and equipInfo.weaponName or nil
            end
        end
        if curWeaponName ~= state.CastStartedWeaponName then
            state.StepInFlight = false
            state.InFlightSpellObj = nil
            state.InFlightStartedTime = 0
            state.ModCastInFlightSpellObj = nil
            state.ModCastInFlightStartedTime = 0
            state.LastForcedMontageObj = nil
            state.LastForcedMontageStartedTime = 0
            state.CastStartedWeaponName = nil
            return false, nil
        end
    end

    if state and state.StepInFlight == true then
        local started = tonumber(state.InFlightStartedTime) or 0
        if started > 0 and (curTime - started) >= maxSec then
            state.StepInFlight = false
            state.InFlightSpellObj = nil
            state.InFlightStartedTime = 0
        else
            return true, "step-in-flight"
        end
    end
    if state and type(state.ActiveTimelines) == "table" then
        for _, tl in ipairs(state.ActiveTimelines) do
            if type(tl) == "table" and tl.finished ~= true then
                local policy = tostring(tl.overlapPolicy or (tl.timeline and tl.timeline.overlapPolicy) or "replace"):lower()
                if policy ~= "parallel" then
                    return true, "active-timeline"
                end
            end
        end
    end
    -- Only treat CurrentSpellActor as blocking if it matches a spell triggered by ArcaneWilds
    -- (never let vanilla basic wand/staff attacks outside the mod block combos or Quick-Cast).
    if state and state.ModCastInFlightSpellObj and combatMagic and combatMagic:IsValid() then
        local modStarted = tonumber(state.ModCastInFlightStartedTime) or 0
        if modStarted > 0 and (curTime - modStarted) >= maxSec then
            state.ModCastInFlightSpellObj = nil
            state.ModCastInFlightStartedTime = 0
        else
            local matchesModSpell = false
            pcall(function()
                local curActor = combatMagic.CurrentSpellActor
                if curActor and curActor:IsValid() and curActor.Data and curActor.Data:IsValid() then
                    if curActor.Data == state.ModCastInFlightSpellObj then
                        matchesModSpell = true
                    end
                end
            end)
            if matchesModSpell then
                return true, "active-mod-spell"
            else
                state.ModCastInFlightSpellObj = nil
                state.ModCastInFlightStartedTime = 0
            end
        end
    end
    -- Only treat an active montage as blocking if it is a mod-forced montage.
    if state and state.LastForcedMontageObj then
        local montStarted = tonumber(state.LastForcedMontageStartedTime) or 0
        if montStarted > 0 and (curTime - montStarted) >= maxSec then
            state.LastForcedMontageObj = nil
            state.LastForcedMontageStartedTime = 0
        else
            local activeMontage = CombatEngine.GetActiveMontageObj(pawn)
            if activeMontage and activeMontage == state.LastForcedMontageObj then
                return true, "active-mod-montage"
            end
        end
    end
    return false, nil
end

function CombatEngine.ShouldBlockForInFlightCast(config, state, pawn, combatMagic, entry, now)
    if config and config.PreventAbilityCanceling == false then
        return false, nil
    end
    local isParallelTimeline = entry and entry.isCustomSpell and entry.hasTimeline and entry.timeline
        and ((entry.timeline.overlapPolicy or "replace"):lower() == "parallel")
    if isParallelTimeline then
        return false, nil
    end
    local timeoutSec = config and tonumber(config.CastLockoutTimeoutSec) or CombatEngine.DEFAULT_CAST_LOCKOUT_TIMEOUT_SEC
    return CombatEngine.IsSpellCastInFlight(state, pawn, combatMagic, now, timeoutSec)
end

-- Periodic safety guard: ensures casting can never remain permanently locked out if the player
-- unequips their magic weapon or if an in-flight cast/actor exceeds the safety timeout.
function CombatEngine.EnforceCastingLockoutGuard(config, state, pawn, combatMagic, now, logFn, debugLogFn)
    if not state then return false, nil end
    local curTime = tonumber(now) or os.clock()
    local timeoutSec = math.max(0.5, tonumber(config and config.CastLockoutTimeoutSec) or CombatEngine.DEFAULT_CAST_LOCKOUT_TIMEOUT_SEC)

    -- Refresh live magic-weapon equipped status when equipment component is inspectable
    local equipChecked = false
    local curWeaponName = state.LastKnownWeaponName
    if pawn and pawn:IsValid() then
        local equipInfo = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn)
        if equipInfo and equipInfo.checked then
            equipChecked = true
            state.HasMagicWeaponEquipped = (equipInfo.hasMagicWeapon == true)
            if equipInfo.weaponName ~= nil then
                curWeaponName = equipInfo.weaponName
                state.LastKnownWeaponName = equipInfo.weaponName
            elseif not equipInfo.hasMagicWeapon then
                curWeaponName = nil
            end
        end
    end

    local curActor = nil
    if combatMagic and combatMagic:IsValid() then
        pcall(function()
            local actor = combatMagic.CurrentSpellActor
            if actor and actor:IsValid() then curActor = actor end
        end)
    end

    local hasUnfinishedTimeline = false
    if type(state.ActiveTimelines) == "table" then
        for _, tl in ipairs(state.ActiveTimelines) do
            if type(tl) == "table" and tl.finished ~= true then
                hasUnfinishedTimeline = true
                break
            end
        end
    end

    local hasModCastState = (state.StepInFlight == true)
        or (state.ModCastInFlightSpellObj ~= nil)
        or (state.ActiveMacro ~= nil)
        or (state.PendingAnchorReturn == true)
        or (state.LastForcedMontageObj ~= nil)
        or hasUnfinishedTimeline

    -- 1. Weapon-unequipped / weapon-swapped guard: clear any lingering cast state or game CastingTag lockout
    local hasMagicWeapon = (state.HasMagicWeaponEquipped == true)
    local justUnequipped = (state._PrevHasMagicWeaponEquipped == true) and (not hasMagicWeapon)
    local prevWeaponName = state._PrevWeaponName
    local weaponSwapped = hasMagicWeapon and (state._PrevHasMagicWeaponEquipped == true)
        and (prevWeaponName ~= nil) and (curWeaponName ~= nil) and (prevWeaponName ~= curWeaponName)
    state._PrevHasMagicWeaponEquipped = hasMagicWeapon
    state._PrevWeaponName = hasMagicWeapon and curWeaponName or nil

    if weaponSwapped then
        CombatEngine.ResetAllState(config, state, combatMagic, pawn, debugLogFn, "weapon-swapped")
        CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, "weapon-swapped")
        state._ObservedSpellActor = nil
        state._ObservedSpellActorSince = 0
        if logFn then
            logFn(string.format("Casting lockout guard triggered (weapon-swapped: %s -> %s) -> cleared cast state",
                tostring(prevWeaponName), tostring(curWeaponName)))
        end
        return true, "weapon-swapped"
    end

    local hasWeaponBoundCastState = ((state.ActiveMacro ~= nil) and state.CastStartedWithMagicWeapon ~= false)
        or (state.PendingAnchorReturn == true)
        or (hasModCastState and state.CastStartedWithMagicWeapon ~= false)

    if not hasMagicWeapon and (justUnequipped or (equipChecked and hasWeaponBoundCastState)) then
        CombatEngine.ResetAllState(config, state, combatMagic, pawn, debugLogFn, "weapon-unequipped")
        CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, "weapon-unequipped")
        state._ObservedSpellActor = nil
        state._ObservedSpellActorSince = 0
        -- Schedule one follow-up CastingTag-only sweep after 0.25s so late-replicated CastingTag
        -- cannot lock out non-magic tools (e.g. shovel) without cancelling tool actions.
        state._PendingPostUnequipTagSweepAt = curTime + 0.25
        if logFn then
            logFn("Casting lockout guard triggered (weapon-unequipped) -> cleared cast state")
        end
        return true, "weapon-unequipped"
    end

    if not hasMagicWeapon and state._PendingPostUnequipTagSweepAt and curTime >= state._PendingPostUnequipTagSweepAt then
        state._PendingPostUnequipTagSweepAt = nil
        CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, "post-unequip-tag-sweep", true)
    elseif hasMagicWeapon then
        state._PendingPostUnequipTagSweepAt = nil
    end

    -- Ongoing safety sweep: if holding a non-magic weapon (e.g. melee) with no active spell actor
    -- or mod cast state, drain any lingering CastingTag so primary/secondary melee attacks never lock out.
    if not hasMagicWeapon and not hasModCastState and curActor == nil then
        local hasStuckTag, canQuery = CombatEngine.HasStuckCastingTag(combatMagic)
        if canQuery and hasStuckTag then
            CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, "stuck-casting-tag-non-magic", true)
            if logFn then
                logFn("Casting lockout guard triggered (stuck-casting-tag-non-magic) -> cleared lingering CastingTag")
            end
            return true, "stuck-casting-tag-non-magic"
        end
    end

    -- 2. Timeout guard: clear any stuck in-flight mod state or stuck CurrentSpellActor
    local stepTimedOut = (state.StepInFlight == true)
        and ((tonumber(state.InFlightStartedTime) or 0) > 0)
        and ((curTime - tonumber(state.InFlightStartedTime)) >= timeoutSec)
    local modSpellTimedOut = (state.ModCastInFlightSpellObj ~= nil)
        and ((tonumber(state.ModCastInFlightStartedTime) or 0) > 0)
        and ((curTime - tonumber(state.ModCastInFlightStartedTime)) >= timeoutSec)
    local montageTimedOut = (state.LastForcedMontageObj ~= nil)
        and ((tonumber(state.LastForcedMontageStartedTime) or 0) > 0)
        and ((curTime - tonumber(state.LastForcedMontageStartedTime)) >= timeoutSec)

    local actorTimedOut = false
    if curActor ~= nil and (hasMagicWeapon or hasModCastState) then
        if state._ObservedSpellActor == curActor then
            local since = tonumber(state._ObservedSpellActorSince) or curTime
            if (curTime - since) >= timeoutSec then
                actorTimedOut = true
            end
        else
            state._ObservedSpellActor = curActor
            state._ObservedSpellActorSince = curTime
        end
    else
        state._ObservedSpellActor = nil
        state._ObservedSpellActorSince = 0
    end

    if stepTimedOut or modSpellTimedOut or montageTimedOut or actorTimedOut then
        CombatEngine.ResetAllState(config, state, combatMagic, pawn, debugLogFn, "cast-timeout")
        CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, debugLogFn, "cast-timeout")
        state._ObservedSpellActor = nil
        state._ObservedSpellActorSince = 0
        if logFn then
            logFn(string.format("Casting lockout guard triggered (cast-timeout %.1fs) -> cleared stuck cast state", timeoutSec))
        end
        return true, "cast-timeout"
    end

    return false, nil
end

function CombatEngine.ApplyMontageRateToInstance(config, pawn, montageObj, targetRate, isAirSmash)
    local effectiveRate = math.max(0.25, tonumber(targetRate) or 1.0)
    if isAirSmash and config and (config.EnableFinisherSpeedClamp ~= false) then
        local clampMax = math.max(1.0, tonumber(config.MaxFinisherSpeedClamp) or 5.0)
        effectiveRate = math.min(effectiveRate, clampMax)
    end
    -- NEVER apply effectiveRate to BOTH Montage.RateScale and Montage_SetPlayRate!
    -- UE5 multiplies them (RateScale * PlayRate = effectiveRate^2), which at 2.2x+ runs at 4.8x-7.5x
    -- and skips AnimNotify damage/projectile triggers on vanilla Air/Fire/Water/Earth spells.
    -- Always drive live playback speed via Montage_SetPlayRate while keeping RateScale = 1.0.
    local appliedToInstance = false
    if pawn and pawn:IsValid() then
        pcall(function()
            local mesh = pawn.Mesh
            if mesh and mesh:IsValid() then
                local animInst = mesh:GetAnimInstance()
                if animInst and animInst:IsValid() then
                    local activeMontage = animInst:GetCurrentActiveMontage()
                    if activeMontage and activeMontage:IsValid() then
                        pcall(function()
                            if tonumber(activeMontage.RateScale) ~= 1.0 then
                                activeMontage.RateScale = 1.0
                            end
                        end)
                        pcall(function()
                            animInst:Montage_SetPlayRate(activeMontage, effectiveRate)
                            appliedToInstance = true
                        end)
                    end
                end
            end
        end)
    end
    if montageObj and montageObj:IsValid() then
        pcall(function()
            -- Keep asset RateScale normalized at 1.0 so instance PlayRate is exact and never squared.
            if tonumber(montageObj.RateScale) ~= 1.0 then
                montageObj.RateScale = 1.0
            end
        end)
    end
    return appliedToInstance
end

CombatEngine.WAND_ON_STAFF_SPEED_MULT = 1.35
CombatEngine.WAND_ON_STAFF_MIN_SPEED = 1.50

function CombatEngine.IsWandSpellEntry(entry)
    if not entry then return false end
    local cat = (entry.categoryTag or ""):lower()
    local short = (entry.shortName or ""):lower()
    return cat:find("_wand$", 1) ~= nil or short:find("_wand", 1, true) ~= nil
end

function CombatEngine.IsHoldingStaff(state)
    if not state or state.HasMagicWeaponEquipped ~= true then return false end
    local suffix = (state.LastKnownWeaponSuffix or ""):lower()
    local name = (state.LastKnownWeaponName or ""):lower()
    local equipped = (state.LastKnownEquippedElement or ""):lower()
    if suffix:find("wand", 1, true) or name:find("wand", 1, true) or equipped:find("_wand$", 1) then
        return false
    end
    return true
end

function CombatEngine.ComputeEffectiveStepSpeed(state, stage, entry)
    local baseSpeed = tonumber(entry and entry.customOverrideSpeed) or tonumber(stage and stage.speed) or 1.0
    if CombatEngine.IsWandSpellEntry(entry) and CombatEngine.IsHoldingStaff(state) then
        local boosted = baseSpeed * CombatEngine.WAND_ON_STAFF_SPEED_MULT
        if baseSpeed >= 1.0 then
            boosted = math.max(boosted, CombatEngine.WAND_ON_STAFF_MIN_SPEED)
        end
        return boosted
    end
    return baseSpeed
end

function CombatEngine.ApplyStageSpeedAndPriming(config, state, combatMagic, stage, stepInStage, pawn, debugLogFn)
    if not stage then return end
    local stepDesc = stage.steps[stepInStage] or stage.steps[1]
    local entry = ConfigManager.ResolveStepEntry(state, stage, stepDesc)
    local effectiveBaseSpeed = CombatEngine.ComputeEffectiveStepSpeed(state, stage, entry)
    local variedSpeed = RuleParser.ComputeVariedSpeed(effectiveBaseSpeed, config.BonusSpeedVariancePct)
    local isAirSmash = CombatEngine.IsNotifyClampedEntry(entry)

    state.ActiveStageTargetSpeed = variedSpeed
    state.ActiveStageIsAirSmash = isAirSmash
    state.StepInFlight = false
    state.InFlightSpellObj = nil

    if config.DebugMode then
        debugLogFn(string.format("Stage %d/%d Step %d/%d (speed=%.2fx, base=%.2fx) => %s",
            state.StageIndex, state.ActiveMacro and #state.ActiveMacro.stages or 0,
            stepInStage, #stage.steps, variedSpeed, tonumber(effectiveBaseSpeed) or 1.0,
            ConfigManager.DescribeStepDescriptor(state, stage, stepDesc)))
    end

    if entry and entry.montageObj and entry.montageObj:IsValid() then
        CombatEngine.ApplyMontageRateToInstance(config, pawn, entry.montageObj, variedSpeed, isAirSmash)
    end
    local targetChain = (entry and entry.isSpecialSpell) and nil or state.SpellChains[stage.elementLower]
    if targetChain then
        for idx, montage in pairs(targetChain.montages) do
            if montage and montage:IsValid() then
                local chainAirSmash = (idx == 3 and stage.elementLower:find("^air") ~= nil)
                CombatEngine.ApplyMontageRateToInstance(config, nil, montage, variedSpeed, chainAirSmash)
            end
        end
    end

    if combatMagic and combatMagic:IsValid() then
        -- Only prime LastChainedSpell when the step matches the player's currently equipped element;
        -- never leave a cross-element spell (e.g. Air) in LastChainedSpell where normal LMB attacks can inherit it!
        local equippedLower = (state.LastKnownEquippedElement or ""):lower():gsub("_wand$", ""):gsub("_hold$", "")
        local entryCatLower = (entry and entry.categoryTag or ""):lower():gsub("_wand$", ""):gsub("_hold$", "")
        if entry and entry.prevSpellObj and entry.prevSpellObj:IsValid() and equippedLower ~= "" and entryCatLower == equippedLower then
            pcall(function() combatMagic.LastChainedSpell = entry.prevSpellObj end)
            state.LastObservedChainedSpell = entry.prevSpellObj
        else
            pcall(function() combatMagic.LastChainedSpell = nil end)
            state.LastObservedChainedSpell = nil
        end
    end
end

function CombatEngine.ResetAllState(config, state, combatMagic, pawn, debugLogFn, reason)
    if not state then return end
    state.ActiveMacro = nil
    state.StageIndex = 1
    state.StepInStage = 1
    state.PendingAnchorReturn = false
    state.StepInFlight = false
    state.InFlightSpellObj = nil
    state.ModCastInFlightSpellObj = nil
    state.ModCastInFlightStartedTime = 0
    state.LastForcedMontageStartedTime = 0
    state.CastStartedWeaponName = nil
    state.InFlightStartedTime = 0
    state.ActiveStageTargetSpeed = 1.0
    state.ActiveStageIsAirSmash = false
    state.SpecialPostPauseUntil = 0
    state.AnimPadUntil = 0
    state._AppliedPadForCurrentStep = false
    state._LastTriggeredSpellPtr = nil
    state._LastTriggeredSpellPtrTime = 0
    state.LastObservedChainedSpell = nil
    state.LastCastSpellData = nil

    if combatMagic and combatMagic:IsValid() then
        pcall(function() combatMagic.LastChainedSpell = nil end)
    end
    CustomSpells.StopForcedMontage(state, pawn)
    TimelineRunner.CancelTimelines(state, pawn, reason or "reset", true)
    if not (state.ModifierHeld) and config then
        CombatEngine.SetAllComboMontageRates(config, state, 1.0)
    end
    if debugLogFn and reason then
        debugLogFn("Reset state (" .. tostring(reason) .. ")")
    end
end

function CombatEngine.RestoreAnchorElementAndReset(config, state, combatMagic, debugLogFn, pawn)
    local anchor = state.AnchorElement or state.LastKnownEquippedElement
    state.ActiveMacro = nil
    state.StageIndex = 1
    state.StepInStage = 1
    state.PendingAnchorReturn = false
    state.StepInFlight = false
    state.InFlightSpellObj = nil
    state.ModCastInFlightSpellObj = nil
    state.ModCastInFlightStartedTime = 0
    state.LastForcedMontageStartedTime = 0
    state.CastStartedWeaponName = nil
    state.ActiveStageTargetSpeed = 1.0
    state.ActiveStageIsAirSmash = false
    state.LastObservedChainedSpell = nil
    state.LastCastSpellData = nil

    if combatMagic and combatMagic:IsValid() then
        pcall(function() combatMagic.LastChainedSpell = nil end)
    end
    CustomSpells.StopForcedMontage(state, pawn)
    TimelineRunner.CancelTimelines(state, pawn, "restore-anchor", true)
    if not state.ModifierHeld then
        CombatEngine.SetAllComboMontageRates(config, state, 1.0)
    end
    debugLogFn("Restored anchor category: " .. tostring(anchor or "None"))
end


local SPECIAL_ENERGY_PROPS = {
    "CurrentSpecialCharge", "SpecialCharge", "SpecialEnergy", "CurrentSpecialEnergy",
    "SpecialAttackCharge", "SpecialPoints", "CurrentSpecialPoints", "Adrenaline", "CurrentAdrenaline"
}
local MAX_SPECIAL_ENERGY_PROPS = {
    "MaxSpecialCharge", "MaxSpecialEnergy", "MaxSpecialPoints", "MaxAdrenaline"
}

local function FindSpecialEnergyTarget(pawn, combatMagic)
    local containers = {}
    if combatMagic and combatMagic:IsValid() then
        table.insert(containers, combatMagic)
    end
    if pawn and pawn:IsValid() then
        pcall(function()
            if pawn.PlayerActionPerformerComponent and pawn.PlayerActionPerformerComponent:IsValid() then
                table.insert(containers, pawn.PlayerActionPerformerComponent)
            end
        end)
        pcall(function()
            if pawn.AbilitySystemComponent and pawn.AbilitySystemComponent:IsValid() then
                table.insert(containers, pawn.AbilitySystemComponent)
            end
        end)
        table.insert(containers, pawn)
    end

    for _, obj in ipairs(containers) do
        for _, prop in ipairs(SPECIAL_ENERGY_PROPS) do
            local ok, val = pcall(function() return obj[prop] end)
            if ok and type(val) == "number" then
                local maxVal = 100.0
                for _, mProp in ipairs(MAX_SPECIAL_ENERGY_PROPS) do
                    local okM, mVal = pcall(function() return obj[mProp] end)
                    if okM and type(mVal) == "number" and mVal > 0 then
                        maxVal = mVal
                        break
                    end
                end
                return obj, prop, val, maxVal
            end
        end
    end
    return nil, nil, nil, 100.0
end

function CombatEngine.InjectSpecialEnergy(config, pawn, combatMagic, debugLogFn)
    if config and config.InjectSpecialBarOnSpecials == false then
        return false
    end
    local targetObj, propName, curVal, maxVal = FindSpecialEnergyTarget(pawn, combatMagic)
    if not targetObj or not propName then
        return false
    end
    local floorNeeded = tonumber(config and config.MinSpecialEnergyCost) or 25.0
    local injectAmt = tonumber(config and config.SpecialBarInjectAmount) or 100.0
    local desiredVal = math.min(maxVal, math.max(curVal + injectAmt, floorNeeded + injectAmt))
    if desiredVal > curVal then
        local ok = pcall(function() targetObj[propName] = desiredVal end)
        if ok and debugLogFn then
            debugLogFn(string.format("Injected special bar [%s.%s]: %.1f -> %.1f (max=%.1f)",
                SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(targetObj)), propName, curVal, desiredVal, maxVal))
        end
        return ok
    end
    return true
end

local function CanTriggerSpecialWithGuards(config, pawn, combatMagic, entry, debugLogFn)
    if config and config.InjectSpecialBarOnSpecials ~= false then
        CombatEngine.InjectSpecialEnergy(config, pawn, combatMagic, debugLogFn)
    end
    if config and config.RequireSpecialEnergyForSpecials == true then
        local _, propName, curVal = FindSpecialEnergyTarget(pawn, combatMagic)
        local reqCost = tonumber(config.MinSpecialEnergyCost) or 25.0
        if curVal ~= nil and curVal < reqCost then
            if debugLogFn then
                debugLogFn(string.format("Blocked special [%s]: %s (%.1f) < required (%.1f)",
                    tostring(entry and entry.shortName), tostring(propName or "SpecialEnergy"), curVal, reqCost))
            end
            return false
        end
    end
    return true
end

function CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic, debugLogFn)
    if not pawn or not pawn:IsValid() or not combatMagic or not combatMagic:IsValid() then
        return false, "invalid-args"
    end
    local actor = nil
    pcall(function() actor = combatMagic.CurrentSpellActor end)
    if not actor or not actor:IsValid() then
        return false, "no-spell-actor"
    end
    local existing = nil
    pcall(function() existing = actor.SpellCastingEquipment end)
    if existing and existing:IsValid() then
        return false, "already-set"
    end
    local equipObj = EquipmentRunes.GetEquippedMagicWeaponObject(pawn)
    if not equipObj or not equipObj:IsValid() then
        return false, "no-equipment"
    end
    local ok = pcall(function()
        actor.SpellCastingEquipment = equipObj
    end)
    if ok then
        if debugLogFn then
            debugLogFn("Attached SpellCastingEquipment to CurrentSpellActor: " .. SpellScanner.SafeGetName(equipObj))
        end
        return true, equipObj
    end
    return false, "assign-failed"
end

local function TryTriggerSpecialAbility(pawn, spellObj, debugLogFn)
    if not pawn or not pawn:IsValid() or not spellObj or not spellObj:IsValid() then
        return false
    end
    local triggered = false
    pcall(function()
        local bpLib = StaticFindObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary")
        if bpLib and bpLib:IsValid() and bpLib.TriggerModularAbilityForPlayer then
            local ok = pcall(function() bpLib:TriggerModularAbilityForPlayer(pawn, spellObj) end)
            if ok then
                triggered = true
                if debugLogFn then debugLogFn("Triggered special via TriggerModularAbilityForPlayer") end
            end
        end
    end)
    return triggered
end

local function SpellActorKey(actor)
    if not actor then return nil end
    local okA, addr = pcall(function() return actor.GetAddress and actor:GetAddress() or nil end)
    if okA and addr ~= nil and addr ~= 0 then
        return tostring(addr)
    end
    return tostring(actor)
end

function CombatEngine.RecordModSpellActor(state, combatMagic, now)
    if not state then return end
    state._LastModScaledCastTime = tonumber(now) or os.clock()
    if not combatMagic or not combatMagic:IsValid() then return end
    local actor = nil
    pcall(function() actor = combatMagic.CurrentSpellActor end)
    if not actor or not actor:IsValid() then return end
    local key = SpellActorKey(actor)
    if not key then return end
    state._ModSpellActors = state._ModSpellActors or {}
    state._ModSpellActors[key] = state._LastModScaledCastTime
    -- Keep table tiny by pruning entries older than 30s
    local cutoff = state._LastModScaledCastTime - 30.0
    for k, ts in pairs(state._ModSpellActors) do
        if ts < cutoff then state._ModSpellActors[k] = nil end
    end
end

function CombatEngine.IsModSpellActor(state, actor)
    if not state or not state._ModSpellActors or not actor then return false end
    local key = SpellActorKey(actor)
    return key ~= nil and state._ModSpellActors[key] ~= nil
end

function CombatEngine.BeginModSpellTrigger(state, now)
    if not state then return end
    local t = tonumber(now) or os.clock()
    if (t - (state._PendingModMulticastAt or 0)) > 0.25 then
        state._PendingModMulticastCount = 0
    end
    state._PendingModMulticastCount = (state._PendingModMulticastCount or 0) + 1
    state._PendingModMulticastAt = t
end

-- Hook UPlayerMagicComponent::Multicast_SendPayloadForSpellCasting so ANY vanilla cast
-- (basic, secondary, or special) immediately restores USpellModule_Damage.DamageAmount
-- back to vanilla baseline before vanilla scaling can double-multiply on top of ArcaneWilds.
-- Note: Multicast_SendPayloadForSpellCasting is a NetMulticast RPC delivered ~4-10ms AFTER
-- TriggerModularAbilityForPlayer returns, so we match it against _PendingModMulticastCount.
function CombatEngine.InstallVanillaCastDamageGuardHook(state, debugLogFn)
    if not state or state._VanillaCastDamageHookInstalled then return false end
    if type(RegisterHook) ~= "function" then return false end
    local fnPath = "/Script/Dominion.PlayerMagicComponent:Multicast_SendPayloadForSpellCasting"
    local okReg, errReg = pcall(function()
        RegisterHook(fnPath, function(selfObj)
            -- In multiplayer co-op, Multicast_SendPayloadForSpellCasting fires for EVERY player's
            -- UPlayerMagicComponent. Ignore remote players so they never interfere with the local player.
            local localCM = state._LocalCombatMagic
            if localCM and selfObj then
                local okMatch, isLocal = pcall(function()
                    local a = selfObj.get and selfObj:get() or selfObj
                    return SpellActorKey(a) == SpellActorKey(localCM)
                end)
                if okMatch and not isLocal then
                    return
                end
            end
            local now = os.clock()
            local pending = tonumber(state._PendingModMulticastCount) or 0
            local lastAt = tonumber(state._PendingModMulticastAt) or 0
            if pending > 0 and (now - lastAt) <= 0.25 then
                state._PendingModMulticastCount = pending - 1
                return
            end
            state._PendingModMulticastCount = 0
            if SpellScanner.HasModifiedSpellDamage and SpellScanner.HasModifiedSpellDamage() then
                local restored = SpellScanner.RestoreAllSpellDamage()
                if debugLogFn and restored > 0 then
                    debugLogFn(string.format("Vanilla cast detected -> restored %d scaled spell damage module(s)", restored))
                end
            end
        end)
    end)
    if okReg then
        state._VanillaCastDamageHookInstalled = true
        if debugLogFn then
            debugLogFn("Installed vanilla cast damage guard hook on " .. fnPath)
        end
        return true
    end
    if debugLogFn then
        debugLogFn("Vanilla cast damage guard hook unavailable (" .. tostring(errReg) .. "); relying on tick actor guard")
    end
    return false
end

-- Belt-and-suspenders tick guard: restores USpellModule_Damage.DamageAmount immediately if
-- a non-mod CurrentSpellActor appears, or after a 2.5s projectile-flight grace window when idle.
function CombatEngine.TickSpellDamageRestoreGuard(state, combatMagic, now, timelineBusy, debugLogFn)
    if not (SpellScanner.HasModifiedSpellDamage and SpellScanner.HasModifiedSpellDamage()) then
        return false, nil
    end
    local curActor = nil
    if combatMagic and combatMagic:IsValid() then
        pcall(function()
            local sa = combatMagic.CurrentSpellActor
            if sa and sa:IsValid() then curActor = sa end
        end)
    end
    if curActor and not CombatEngine.IsModSpellActor(state, curActor) then
        -- TriggerModularAbilityForPlayer spawns CurrentSpellActor ~16ms asynchronously;
        -- if this actor appeared within 150ms of our own BeginModSpellTrigger, register it as a mod actor.
        local nowNum = tonumber(now) or os.clock()
        local lastTrigAt = (state and tonumber(state._PendingModMulticastAt)) or 0
        if (nowNum - lastTrigAt) <= 0.15 then
            CombatEngine.RecordModSpellActor(state, combatMagic, nowNum)
        else
            local restored = SpellScanner.RestoreAllSpellDamage()
            if debugLogFn and restored > 0 then
                debugLogFn(string.format("Non-mod CurrentSpellActor detected -> restored %d scaled spell damage module(s)", restored))
            end
            return true, "vanilla-actor"
        end
    end
    local modCastBusy = (state and state.ActiveMacro ~= nil)
        or (state and state.StepInFlight == true)
        or (state and state.ModCastInFlightSpellObj ~= nil)
        or (timelineBusy == true)
        or (curActor ~= nil)
    if not modCastBusy then
        local lastScaledAt = (state and tonumber(state._LastModScaledCastTime)) or 0
        if (tonumber(now) or os.clock()) - lastScaledAt >= 2.5 then
            SpellScanner.RestoreAllSpellDamage()
            return true, "idle-grace"
        end
    end
    return false, nil
end

function CombatEngine.TriggerUtilitySpellForPlayer(pawn, entry, debugLogFn, config)
    if not pawn or not pawn:IsValid() or not entry or not entry.isUtilitySpell then
        return false
    end
    if not entry.spellObj or not entry.spellObj:IsValid() then
        return false
    end
    -- Unlock movement on PlayerUtilityMagicComponent when enabled
    local utilComp = nil
    pcall(function() utilComp = pawn.BP_Components_PlayerUtilityMagic end)
    if not utilComp or not utilComp:IsValid() then
        pcall(function()
            if pawn.GetPlayerUtilityMagicComponent then
                utilComp = pawn:GetPlayerUtilityMagicComponent()
            end
        end)
    end
    if not utilComp or not utilComp:IsValid() then
        pcall(function() utilComp = pawn.PlayerUtilityMagicComponent end)
    end
    if utilComp and utilComp:IsValid() and (not config or config.UnlockUtilitySpells ~= false) then
        pcall(function() utilComp.bShouldBlockMovement = false end)
        pcall(function() utilComp.MaxMovementSpeedDuringMontage = (config and tonumber(config.MaxMoveSpeed)) or 600.0 end)
    end

    -- Resolve local PlayerController & SpellcastingComponent
    local pc = nil
    pcall(function()
        if pawn.Controller and pawn.Controller:IsValid() then pc = pawn.Controller end
    end)
    if not pc then
        pcall(function()
            local found = FindFirstOf("DominionPlayerController")
            if found and found:IsValid() then pc = found end
        end)
    end
    local scComp = nil
    if pc and pc:IsValid() then
        pcall(function() scComp = pc.BP_Components_Spellcasting end)
        if not scComp or not scComp:IsValid() then
            pcall(function()
                if pc.GetSpellcastingComponent then scComp = pc:GetSpellcastingComponent() end
            end)
        end
        if not scComp or not scComp:IsValid() then
            pcall(function() scComp = pc.SpellcastingComponent end)
        end
    end

    -- Primary path: select the spell's slice on WBP_Spellcasting_MainPanel_C.SpellRadialWidget
    -- (identical to picking it from the Q wheel: handles instant casts, placement UI, runes, cooldowns, networking).
    if scComp and scComp:IsValid() and scComp.SelectedSpells then
        local targetFull = SpellScanner.SafeGetName(entry.spellObj)
        local slotIdx = nil
        pcall(function()
            scComp.SelectedSpells:ForEach(function(i, elem)
                if slotIdx ~= nil then return end
                local s = nil
                pcall(function() s = elem:get() end)
                if s and s:IsValid() then
                    if s == entry.spellObj or (targetFull ~= "" and SpellScanner.SafeGetName(s) == targetFull) then
                        slotIdx = i - 1
                    end
                end
            end)
        end)

        if slotIdx ~= nil then
            local radial = nil
            pcall(function()
                local panel = FindFirstOf("WBP_Spellcasting_MainPanel_C")
                if panel and panel:IsValid() then radial = panel.SpellRadialWidget end
            end)
            if radial and radial:IsValid() and radial.OnSpellRadialChanged and radial.HighlightSlice and radial.SelectSlice then
                local page = math.floor(slotIdx / 12)
                local slice = slotIdx % 12
                local ok = pcall(function()
                    radial:OnSpellRadialChanged(page)
                    radial:HighlightSlice(slice)
                    radial:SelectSlice()
                end)
                if ok then
                    if debugLogFn then
                        debugLogFn(string.format("Triggered utility spell [%s] via SpellRadialWidget (page=%d, slice=%d)",
                            tostring(entry.shortName), page, slice))
                    end
                    return true
                end
            end
        elseif debugLogFn then
            debugLogFn("Utility spell [" .. tostring(entry.shortName) .. "] is not in SpellcastingComponent.SelectedSpells (not unlocked/slotted on wheel)")
        end
    end
    return false
end

-- Utility spell animation speedup: while a utility spell is actively casting on
-- PlayerUtilityMagicComponent, scale its active montage play rate [0.1, 10.0].
-- Priority: per-spell override (> 0) > user_utility_speeds.json globalSpeed > config.UtilitySpellSpeedMultiplier.
function CombatEngine.ApplyUtilitySpellSpeedIfActive(config, state, pawn)
    if not config or not pawn or not pawn:IsValid() then return false end

    local utilComp = nil
    pcall(function() utilComp = pawn.BP_Components_PlayerUtilityMagic end)
    if not utilComp or not utilComp:IsValid() then
        pcall(function()
            if pawn.GetPlayerUtilityMagicComponent then utilComp = pawn:GetPlayerUtilityMagicComponent() end
        end)
    end
    if not utilComp or not utilComp:IsValid() then
        pcall(function() utilComp = pawn.PlayerUtilityMagicComponent end)
    end
    if not utilComp or not utilComp:IsValid() then return false end

    local isUtilityActive = false
    local activeSpellShort = nil
    pcall(function()
        local prep = utilComp.SpellBeingPreparedOrCast
        local data = prep and prep.SpellBeingPreparedOrCastData
        if data and data:IsValid() then
            isUtilityActive = true
            activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(data)):lower()
        end
    end)
    if not isUtilityActive then
        pcall(function()
            local curActor = utilComp.CurrentSpellActor
            if curActor and curActor:IsValid() then isUtilityActive = true end
        end)
    end
    if not isUtilityActive then return false end

    local rawMult = nil
    if activeSpellShort and activeSpellShort ~= "" and state and type(state.UtilitySpellSpeeds) == "table" then
        local perSpell = tonumber(state.UtilitySpellSpeeds[activeSpellShort])
        if perSpell and perSpell > 0 then rawMult = perSpell end
    end
    if not rawMult and state and tonumber(state.UtilityGlobalSpeed) and tonumber(state.UtilityGlobalSpeed) > 0 then
        rawMult = tonumber(state.UtilityGlobalSpeed)
    end
    if not rawMult then
        rawMult = tonumber(config.UtilitySpellSpeedMultiplier)
    end
    if not rawMult or math.abs(rawMult - 1.0) < 0.001 then return false end
    local mult = math.max(0.1, math.min(10.0, rawMult))

    if config.UnlockUtilitySpells ~= false then
        pcall(function() utilComp.bShouldBlockMovement = false end)
        pcall(function() utilComp.MaxMovementSpeedDuringMontage = tonumber(config.MaxMoveSpeed) or 600.0 end)
    end

    local applied = false
    pcall(function()
        local mesh = pawn.Mesh
        if mesh and mesh:IsValid() and mesh.GetAnimInstance then
            local animInst = mesh:GetAnimInstance()
            if animInst and animInst:IsValid() and animInst.GetCurrentActiveMontage and animInst.Montage_SetPlayRate then
                local activeMont = animInst:GetCurrentActiveMontage()
                if activeMont and activeMont:IsValid() then
                    pcall(function()
                        if tonumber(activeMont.RateScale) ~= 1.0 then activeMont.RateScale = 1.0 end
                    end)
                    animInst:Montage_SetPlayRate(activeMont, mult)
                    applied = true
                end
            end
        end
    end)
    return applied
end

local function IsDefaultPlayerCDO(obj)
    local ok, fullName = pcall(function() return obj:GetFullName() end)
    if not ok or not fullName then return false end
    return tostring(fullName):find("Default__", 1, true) ~= nil
end

local function GetPawnIdentity(obj)
    local okAddr, addr = pcall(function() return obj:GetAddress() end)
    if okAddr and addr ~= nil then return addr end
    local okName, name = pcall(function() return obj:GetFullName() end)
    if okName and name ~= nil then return tostring(name) end
    return tostring(obj)
end

-- Apply utility spell animation speedup across all active DominionPlayerCharacter pawns
-- (local player + remote players / server-side player pawns on listen servers), using the
-- replicated PlayerUtilityMagicComponent.SpellBeingPreparedOrCast state.
function CombatEngine.ApplyUtilitySpellSpeedForAllPlayers(config, state, localPawn, now)
    if not config then return 0 end

    local appliedCount = 0
    local seen = {}

    local function tryApply(p)
        if not p then return end
        local okV, valid = pcall(function() return p:IsValid() end)
        if not okV or not valid then return end
        if IsDefaultPlayerCDO(p) then return end
        local id = GetPawnIdentity(p)
        if seen[id] then return end
        seen[id] = true
        if CombatEngine.ApplyUtilitySpellSpeedIfActive(config, state, p) then
            appliedCount = appliedCount + 1
        end
    end

    tryApply(localPawn)

    local pawns = nil
    local needScan = (state == nil)
        or (type(state._CachedPlayerPawns) ~= "table")
        or (now == nil)
        or ((now - (state._LastPlayerPawnScanTime or -999)) >= 1.5)

    if needScan then
        pawns = {}
        if type(FindAllOf) == "function" then
            local ok, all = pcall(FindAllOf, "DominionPlayerCharacter")
            if ok and type(all) == "table" then
                for _, p in ipairs(all) do
                    local okV, valid = pcall(function() return p and p:IsValid() end)
                    if okV and valid and not IsDefaultPlayerCDO(p) then
                        pawns[#pawns + 1] = p
                    end
                end
            end
        end
        if state then
            state._CachedPlayerPawns = pawns
            state._LastPlayerPawnScanTime = now or 0
        end
    else
        pawns = state._CachedPlayerPawns
    end

    for _, p in ipairs(pawns) do
        tryApply(p)
    end

    return appliedCount
end

-- Kept as alias for backwards compatibility
CombatEngine.PrepareUtilitySpellForPlayer = CombatEngine.TriggerUtilitySpellForPlayer

function CombatEngine.TriggerSpellEntryForPlayer(config, state, pawn, entry, debugLogFn, combatMagic, notifyIfLocked)
    if not pawn or not pawn:IsValid() or not entry then
        return false
    end
    if CombatEngine.IsPlayerDead(pawn) then
        if debugLogFn then
            debugLogFn("Blocked spell trigger [" .. tostring(entry.shortName) .. "]: player is dead")
        end
        return false
    end
    if not entry.suppressBaseSpell and (not entry.spellObj or not entry.spellObj:IsValid()) then
        return false
    end
    local isUnlocked, lockInfo = ProgressionScaling.CheckSpellUnlocked(config, nil, pawn, entry)
    if not isUnlocked then
        if notifyIfLocked then
            ProgressionScaling.NotifySpellLocked(config, nil, pawn, lockInfo, debugLogFn)
        elseif debugLogFn and lockInfo then
            debugLogFn("Blocked locked spell: " .. tostring(lockInfo.reason))
        end
        return false
    end

    -- Directional spell routing: select and delegate to the spell mapped to the player's controller direction
    if type(entry.directionalSpells) == "table" and state and state.SpellRegistry then
        local depth = tonumber(state._DirectionalRouteDepth) or 0
        if depth >= 4 then
            if debugLogFn then
                debugLogFn("Blocked directional spell cycle for [" .. tostring(entry.shortName) .. "]")
            end
            return false
        end
        local pc = nil
        pcall(function() pc = FindFirstOf("PlayerController") end)
        local targetName, dirName = DirectionResolver.PickDirectionalValue(entry.directionalSpells, pawn, pc)
        if not targetName or targetName == "" then
            return false
        end
        local targetEntry = state.SpellRegistry[tostring(targetName):lower()]
        if not targetEntry or targetEntry == entry then
            if debugLogFn then
                debugLogFn("Directional spell [" .. tostring(entry.shortName) .. "] (" .. tostring(dirName) .. ") -> '" .. tostring(targetName) .. "' not found in SpellRegistry")
            end
            return false
        end
        if debugLogFn then
            debugLogFn(string.format("Directional spell [%s] (%s) -> [%s]",
                tostring(entry.shortName), tostring(dirName), tostring(targetEntry.shortName)))
        end
        state._DirectionalRouteDepth = depth + 1
        local okRoute, res = pcall(CombatEngine.TriggerSpellEntryForPlayer,
            config, state, pawn, targetEntry, debugLogFn, combatMagic, notifyIfLocked)
        state._DirectionalRouteDepth = depth
        return okRoute and res == true
    end
    local now = os.clock()
    local spKey = tostring(entry.shortName or entry.spellObj)
    local isParallelTimeline = entry.isCustomSpell and entry.hasTimeline and entry.timeline
        and ((entry.timeline.overlapPolicy or "replace"):lower() == "parallel")
    local effectiveSpeed = math.max(1.0, tonumber(entry.customOverrideSpeed) or tonumber(state.ActiveStageTargetSpeed) or 1.0)
    local minGap = entry.isSpecialSpell
        and (tonumber(config and config.SpecialCastCooldownSec) or 1.50)
        or (isParallelTimeline and 0.12 or math.max(0.05, 0.35 / effectiveSpeed))
    if state._LastTriggeredSpellPtr == spKey and (now - (state._LastTriggeredSpellPtrTime or 0)) < minGap then
        return false
    end

    if not EquipmentRunes.HasSufficientRunesForSpellEntry(config, state, pawn, entry, debugLogFn) then
        return false
    end

    if entry.isSpecialSpell then
        if not CanTriggerSpecialWithGuards(config, pawn, combatMagic, entry, debugLogFn) then
            return false
        end
        state._LastTriggeredSpellPtr = spKey
        state._LastTriggeredSpellPtrTime = now
        state._LastSpecialCastTime = now
    else
        state._LastTriggeredSpellPtr = spKey
        state._LastTriggeredSpellPtrTime = now
    end

    if entry.isSpecialSpell then
        if not (entry.isSmash and config and config.KeepGroundSmashAnchored == true) then
            SpellScanner.UnlockSpellMovement(entry.spellObj, config and config.MaxMoveSpeed or 600.0)
        end
        -- Native USpellModule_DamageRuntime already applies Magic skill + elemental/attribute multipliers,
        -- so scale native SpellData only by "staff" (weapon/gear power) to avoid double-counting skill & attr.
        if not (state and state._WeaponProxyProbeActive) then
            local dmgMult, dmgBrk = ProgressionScaling.ComputeDamageMultiplier(config, nil, pawn, entry, { dmgScale = "staff" })
            SpellScanner.ApplySpellDamageMultiplier(entry.spellObj, dmgMult, debugLogFn, dmgBrk)
        end
        CombatEngine.BeginModSpellTrigger(state, now)
        local okSpec = TryTriggerSpecialAbility(pawn, entry.spellObj, debugLogFn)
        if okSpec then
            CombatEngine.RecordModSpellActor(state, combatMagic, now)
            if not (state and state._WeaponProxyProbeActive) then
                CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic, debugLogFn)
            end
            state.ModCastInFlightSpellObj = entry.spellObj
            state.ModCastInFlightStartedTime = now
            state.CastStartedWeaponName = state.LastKnownWeaponName
            state.CastStartedWithMagicWeapon = (state.HasMagicWeaponEquipped == true)
            EquipmentRunes.ConsumeRunesForSpellEntry(config, state, pawn, entry, debugLogFn)
            if entry.isCustomSpell and entry.hasTimeline then
                local rate = tonumber(entry.customOverrideSpeed) or tonumber(state.ActiveStageTargetSpeed) or 1.0
                TimelineRunner.StartSpellTimeline(
                    config, state, pawn, combatMagic, entry, rate,
                    CustomSpells, SpellScanner.SafeGetName, debugLogFn)
            end
            if (entry.impactAoEName and entry.impactAoEName ~= "") or (entry.impactLightningName and entry.impactLightningName ~= "") or entry.impactDamageMin then
                CustomSpells.ArmProjectileImpactAoE(state, pawn, entry, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
            elseif not (entry.isCustomSpell and entry.hasTimeline) then
                CustomSpells.TriggerCustomPresentation(pawn, entry, SpellScanner.SafeGetName, config)
            end
            return true
        end
    end

    local bpLib = StaticFindObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary")
    local anyTriggered = false
    if not entry.suppressBaseSpell and bpLib and bpLib:IsValid() and entry.spellObj and entry.spellObj:IsValid() then
        if not (entry.isSmash and config and config.KeepGroundSmashAnchored == true) then
            SpellScanner.UnlockSpellMovement(entry.spellObj, config and config.MaxMoveSpeed or 600.0)
        end
        local function fireAbility()
            pcall(function()
                if pawn and pawn:IsValid() and entry.spellObj and entry.spellObj:IsValid() then
                    if entry.isUtilitySpell and CombatEngine.TriggerUtilitySpellForPlayer(pawn, entry, debugLogFn, config) then
                        return
                    end
                    if bpLib and bpLib:IsValid() then
                        if not entry.isUtilitySpell and not (state and state._WeaponProxyProbeActive) then
                            local dmgMult, dmgBrk = ProgressionScaling.ComputeDamageMultiplier(config, nil, pawn, entry, { dmgScale = "staff" })
                            SpellScanner.ApplySpellDamageMultiplier(entry.spellObj, dmgMult, debugLogFn, dmgBrk)
                        end
                        CombatEngine.BeginModSpellTrigger(state, now)
                        bpLib:TriggerModularAbilityForPlayer(pawn, entry.spellObj)
                    end
                end
            end)
        end
        -- Already running on the serialized Game Thread via main.lua
        fireAbility()
        if not entry.isUtilitySpell then
            CombatEngine.RecordModSpellActor(state, combatMagic, now)
        end
        if not (state and state._WeaponProxyProbeActive) then
            CombatEngine.AttachSpellCastingEquipment(pawn, combatMagic, debugLogFn)
        end
        state.ModCastInFlightSpellObj = entry.spellObj
        state.ModCastInFlightStartedTime = now
        state.CastStartedWeaponName = state.LastKnownWeaponName
        state.CastStartedWithMagicWeapon = (state.HasMagicWeaponEquipped == true)
        -- Apply stage play rate immediately on frame 0 via Montage_SetPlayRate (without squaring RateScale)
        local baseTargetSpd = tonumber(entry.customOverrideSpeed) or tonumber(state.ActiveStageTargetSpeed) or 1.0
        local targetSpd = CombatEngine.ComputeEffectiveStepSpeed(state, { speed = baseTargetSpd }, entry)
        if targetSpd ~= 1.0 then
            CombatEngine.ApplyMontageRateToInstance(config, pawn, entry.montageObj, targetSpd, CombatEngine.IsNotifyClampedEntry(entry))
        end
        anyTriggered = true
    elseif entry.suppressBaseSpell and not (entry.isCustomSpell and entry.hasTimeline) then
        state.CastStartedWithMagicWeapon = (state.HasMagicWeaponEquipped == true)
        anyTriggered = true
    end

    if entry.isCustomSpell and entry.hasTimeline then
        local rate = tonumber(entry.customOverrideSpeed) or tonumber(state.ActiveStageTargetSpeed) or 1.0
        state.CastStartedWithMagicWeapon = (state.HasMagicWeaponEquipped == true)
        local tlInst = TimelineRunner.StartSpellTimeline(
            config, state, pawn, combatMagic, entry, rate,
            CustomSpells, SpellScanner.SafeGetName, debugLogFn)
        if tlInst then
            anyTriggered = true
        end
        if anyTriggered then
            EquipmentRunes.ConsumeRunesForSpellEntry(config, state, pawn, entry, debugLogFn)
            if (entry.impactAoEName and entry.impactAoEName ~= "") or (entry.impactLightningName and entry.impactLightningName ~= "") or entry.impactDamageMin then
                CustomSpells.ArmProjectileImpactAoE(state, pawn, entry, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
            end
            return true
        end
        return false
    end

    if entry.isCustomSpell and entry.montageObj then
        local rate = tonumber(entry.customOverrideSpeed) or tonumber(state.ActiveStageTargetSpeed) or 1.0
        if CustomSpells.PlayEntryMontageOnPawn(pawn, entry, rate, state) then
            state.LastForcedMontageStartedTime = now
            state.CastStartedWithMagicWeapon = (state.HasMagicWeaponEquipped == true)
            anyTriggered = true
            if debugLogFn then
                debugLogFn("Played custom montage directly on pawn: " .. tostring(entry.montageName))
            end
        end
    end

    if anyTriggered then
        EquipmentRunes.ConsumeRunesForSpellEntry(config, state, pawn, entry, debugLogFn)
        if (entry.impactAoEName and entry.impactAoEName ~= "") or (entry.impactLightningName and entry.impactLightningName ~= "") or entry.impactDamageMin then
            CustomSpells.ArmProjectileImpactAoE(state, pawn, entry, SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        else
            CustomSpells.TriggerCustomPresentation(pawn, entry, SpellScanner.SafeGetName, config)
        end
        return true
    end
    return false
end

function CombatEngine.IsModifierKeyPhysicallyDown(config, pc)
    if not pc or not pc:IsValid() then return false end
    local mk = (config and config.ModifierKey or "RMB"):upper()
    local down = false
    pcall(function()
        if mk == "RMB" or mk == "BLOCK" or mk == "RIGHTMOUSE" then
            down = pc:IsInputKeyDown({ KeyName = FName("RightMouseButton") })
                or pc:IsInputKeyDown({ KeyName = FName("Gamepad_LeftTrigger") })
        elseif mk == "SHIFT" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftShift") }) or pc:IsInputKeyDown({ KeyName = FName("RightShift") })
        elseif mk == "ALT" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftAlt") }) or pc:IsInputKeyDown({ KeyName = FName("RightAlt") })
        elseif mk == "CTRL" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftControl") }) or pc:IsInputKeyDown({ KeyName = FName("RightControl") })
        elseif mk == "MOUSE4" then
            down = pc:IsInputKeyDown({ KeyName = FName("ThumbMouseButton") })
        elseif mk == "MOUSE5" then
            down = pc:IsInputKeyDown({ KeyName = FName("ThumbMouseButton2") })
        elseif mk == "MMB" then
            down = pc:IsInputKeyDown({ KeyName = FName("MiddleMouseButton") })
        else
            down = pc:IsInputKeyDown({ KeyName = FName(mk) })
        end
    end)
    return down
end

function CombatEngine.IsModifierDown(config, pc)
    if not config.RequireModifierKey then return true end
    return CombatEngine.IsModifierKeyPhysicallyDown(config, pc)
end

function CombatEngine.IsPrimaryAttackDown(pc)
    if not pc or not pc:IsValid() then return false end
    local down = false
    pcall(function()
        down = pc:IsInputKeyDown({ KeyName = FName("LeftMouseButton") })
            or pc:IsInputKeyDown({ KeyName = FName("Gamepad_RightTrigger") })
    end)
    return down
end

local function SpellBelongsToCategory(state, spellShortName, anchorCategory)
    if not spellShortName or spellShortName == "" or not anchorCategory or anchorCategory == "" then
        return false
    end
    local anchorBase = anchorCategory:lower():gsub("_wand$", ""):gsub("_hold$", "")
    local regEntry = state.SpellRegistry and state.SpellRegistry[spellShortName:lower()]
    if regEntry and regEntry.categoryTag then
        local catBase = regEntry.categoryTag:lower():gsub("_wand$", ""):gsub("_hold$", "")
        if catBase == anchorBase then return true end
    end
    local sLower = spellShortName:lower()
    if anchorBase == "fire" and (sLower:find("fire") or sLower:find("flame")) then return true end
    if anchorBase == "water" and (sLower:find("water") or sLower:find("ice")) then return true end
    if anchorBase == "air" and (sLower:find("air") or sLower:find("wind")) then return true end
    if anchorBase == "earth" and sLower:find("earth") then return true end
    return false
end


local ELEMENT_WEAPON_DEFAULTS = {
    fire = {
        staff = { cat = "fire",      spell = "DA_Spell_Primary_Fire_01" },
        wand  = { cat = "fire_wand", spell = "DA_Spell_Primary_Fire_Wand_01" }
    },
    earth = {
        staff = { cat = "earth",      spell = "DA_Spell_Primary_Earth_01" },
        wand  = { cat = "earth_wand", spell = "DA_Spell_Primary_Earth_Wand_01" }
    },
    air = {
        staff = { cat = "air",      spell = "DA_Spell_Primary_Air_01" },
        wand  = { cat = "air_wand", spell = "DA_Spell_Primary_Air_Wand_01" }
    },
    wind = {
        staff = { cat = "air",      spell = "DA_Spell_Primary_Air_01" },
        wand  = { cat = "air_wand", spell = "DA_Spell_Primary_Air_Wand_01" }
    },
    water = {
        staff = { cat = "water",      spell = "DA_Spell_Primary_Water_01" },
        wand  = { cat = "water_wand", spell = "DA_Spell_Primary_Water_Wand_01" }
    }
}

function CombatEngine.ResolveClosestElementSpellAndCategory(state, anchorCategory, weaponSuffix)
    if not anchorCategory or anchorCategory == "" then return nil, nil end
    local lower = anchorCategory:lower()
    local isWand = lower:find("_wand$") ~= nil or tostring(weaponSuffix or ""):lower():find("wand") ~= nil
    local baseElem = lower:gsub("_wand$", ""):gsub("_hold$", "")
    if baseElem == "wind" then baseElem = "air" end

    local mapEntry = ELEMENT_WEAPON_DEFAULTS[baseElem]
    if mapEntry then
        local mode = isWand and mapEntry.wand or mapEntry.staff
        if mode then
            local targetCat = mode.cat
            if isWand and state and state.SpellChains and not state.SpellChains[targetCat] then
                targetCat = baseElem
            end
            local spellName = mode.spell
            if state and state.SpellRegistry and not state.SpellRegistry[spellName:lower()] then
                local chain = state.SpellChains and state.SpellChains[targetCat]
                if chain and chain.stepNames and chain.stepNames[0] then
                    spellName = chain.stepNames[0]
                end
            end
            return targetCat, spellName
        end
    end

    local chain = state and state.SpellChains and state.SpellChains[lower]
    if chain and chain.stepNames and chain.stepNames[0] then
        return lower, chain.stepNames[0]
    end
    return lower, nil
end

function CombatEngine.RollAndEngageMacroForAnchor(config, state, pawn, combatMagic, anchor, logFn, debugLogFn, startingSpell)
    local freshAnchor = EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, state, debugLogFn)
    if not freshAnchor then
        state.ActiveMacro = nil
        state.StageIndex = 1
        state.StepInStage = 1
        state.PendingAnchorReturn = false
        state.LastCastSpellData = nil
        if debugLogFn then
            if not state.HasMagicWeaponEquipped then
                debugLogFn("Combo skipped: no staff/wand equipped (holding: " .. tostring(state.LastKnownWeaponName or "None") .. ")")
            else
                debugLogFn("Combo skipped: staff/wand equipped (" .. tostring(state.LastKnownWeaponName or "Staff") .. ") but no elemental runes equipped in MagicAmmo1")
            end
        end
        return
    end

    local mappedCat, mappedSpell = CombatEngine.ResolveClosestElementSpellAndCategory(
        state, freshAnchor, state.LastKnownWeaponSuffix)
    if mappedCat then
        freshAnchor = mappedCat
    end

    -- Prefer the equipped rune/weapon's starter spell directly so combos engage cleanly from idle
    -- without requiring a spell to already be mid-cast. If a same-element spell is explicitly active, allow it too.
    local detectedSpell = startingSpell or DetectActiveStartingSpell(pawn, combatMagic, state)
    local startKey = mappedSpell
    if detectedSpell and SpellBelongsToCategory(state, detectedSpell, freshAnchor) then
        startKey = detectedSpell
    end

    local macro, lockedInfo = CombatEngine.PickWeightedMacroForElement(state, freshAnchor, startKey, config, pawn)
    state.ActiveMacro = macro
    state.StageIndex = 1
    state.StepInStage = 1
    state.PendingAnchorReturn = false
    state.LastCastSpellData = nil

    if macro then
        logFn(string.format("Start [%s] (Anchor [%s], Weapon [%s], Rune [%s]) -> Locked macro (%d stages): %s",
            tostring(startKey or freshAnchor or "None"), tostring(freshAnchor or "None"),
            tostring(state.LastKnownWeaponName or "Staff"), tostring(state.LastKnownRuneName or freshAnchor or "None"),
            #macro.stages, macro.raw))
        CombatEngine.ApplyStageSpeedAndPriming(config, state, combatMagic, macro.stages[1], 1, pawn, debugLogFn)
        local st1 = macro.stages[1]
        if st1 and st1.elementLower then
            local ch = state.SpellChains and state.SpellChains[st1.elementLower]
            if ch and ch.montages then
                local spd = tonumber(st1.speed) or 1.0
                for _, mObj in pairs(ch.montages) do
                    if mObj and mObj:IsValid() then
                        CombatEngine.ApplyMontageRateToInstance(config, pawn, mObj, spd, false)
                    end
                end
            end
        end
    elseif lockedInfo then
        logFn(string.format("Start [%s] (Anchor [%s], Rune [%s]) -> Matching rule skipped because spell is locked: %s",
            tostring(startKey or freshAnchor or "None"), tostring(freshAnchor or "None"),
            tostring(state.LastKnownRuneName or "None"),
            tostring(lockedInfo.reason or lockedInfo.spellName or "level requirement not met")))
    else
        logFn(string.format("Start [%s] (Anchor [%s], Rune [%s]) -> No matching rule for equipped element in combo_rules.json",
            tostring(startKey or freshAnchor or "None"), tostring(freshAnchor or "None"),
            tostring(state.LastKnownRuneName or "None")))
    end
end

function CombatEngine.EngageModifierAndRollMacro(config, state, pawn, combatMagic, logFn, debugLogFn)
    local anchor = EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, state, debugLogFn)
    state.AnchorElement = anchor
    if not anchor then
        state.ActiveMacro = nil
        state.StageIndex = 1
        state.StepInStage = 1
        state.PendingAnchorReturn = false
        state.LastCastSpellData = nil
        if debugLogFn then
            if not state.HasMagicWeaponEquipped then
                debugLogFn("Modifier held without staff/wand equipped (holding: " .. tostring(state.LastKnownWeaponName or "None") .. ") -> Ignoring magic combo")
            else
                debugLogFn("Modifier held with staff/wand (" .. tostring(state.LastKnownWeaponName or "Staff") .. ") but no elemental runes equipped -> Ignoring magic combo")
            end
        end
        return
    end

    local startSpell = DetectActiveStartingSpell(pawn, combatMagic, state)
    if startSpell and not SpellBelongsToCategory(state, startSpell, anchor) then
        startSpell = nil
        if combatMagic and combatMagic:IsValid() then
            pcall(function() combatMagic.LastChainedSpell = nil end)
        end
    end
    CombatEngine.RollAndEngageMacroForAnchor(config, state, pawn, combatMagic, anchor, logFn, debugLogFn, startSpell)
end

function CombatEngine.ReleaseModifierAndRevert(config, state, pawn, combatMagic, logFn, debugLogFn)
    local hadActiveCombo = (state.ActiveMacro ~= nil) or (state.PendingAnchorReturn == true) or (state.StepInFlight == true)
    local relPawn = pawn
    pcall(function()
        if not relPawn or not relPawn:IsValid() then
            if combatMagic and combatMagic:IsValid() then relPawn = combatMagic:GetOwner() end
        end
        if not relPawn or not relPawn:IsValid() then
            local pc = FindFirstOf("DominionPlayerController") or FindFirstOf("PlayerController")
            if pc and pc:IsValid() then relPawn = pc.Pawn end
        end
    end)
    if hadActiveCombo then
        CustomSpells.StopForcedMontage(state, relPawn)
        TimelineRunner.CancelTimelines(state, relPawn, "modifier-released", true)
        CombatEngine.RestoreAnchorElementAndReset(config, state, combatMagic, debugLogFn, relPawn)
        CombatEngine.SetAllComboMontageRates(config, state, 1.0)
        state.PendingAnchorReturn = false
        if combatMagic and combatMagic:IsValid() then
            pcall(function() combatMagic.LastChainedSpell = nil end)
        end
    end
    local hasSurvivingTimeline = false
    if state.ActiveTimelines then
        for _, tlInst in ipairs(state.ActiveTimelines) do
            if tlInst and not tlInst.finished then
                hasSurvivingTimeline = true
                break
            end
        end
    end
    local hadModCast = hadActiveCombo or (state.ModCastInFlightSpellObj ~= nil)
    if hadModCast and not hasSurvivingTimeline then
        CombatEngine.ClearStuckCastingLockout(combatMagic, relPawn, debugLogFn, "modifier-released")
    elseif hadModCast and debugLogFn then
        debugLogFn("Modifier RELEASED -> preserving active non-cancelable timeline (skipped Server_CancelSpell)")
    end
    local currentEquipped = EquipmentRunes.DetectEquippedCategory(relPawn, combatMagic, state, debugLogFn)
    state.AnchorElement = currentEquipped
    if hadActiveCombo then
        logFn("Modifier RELEASED -> Cleanly reset combo & restored equipped element [" .. tostring(currentEquipped or "None") .. "]")
    elseif debugLogFn then
        debugLogFn("Modifier RELEASED (no combo active)")
    end
end

function CombatEngine.AdvanceLockedMacro(config, state, pawn, combatMagic, debugLogFn)
    local macro = state.ActiveMacro
    if not macro or not macro.stages or #macro.stages == 0 then return end

    local curStage = macro.stages[state.StageIndex]
    if not curStage then
        CombatEngine.RestoreAnchorElementAndReset(config, state, combatMagic, debugLogFn, pawn)
        return
    end

    if state.StepInStage < #curStage.steps then
        state.StepInStage = state.StepInStage + 1
        CombatEngine.ApplyStageSpeedAndPriming(config, state, combatMagic, curStage, state.StepInStage, pawn, debugLogFn)
    elseif state.StageIndex < #macro.stages then
        state.StageIndex = state.StageIndex + 1
        state.StepInStage = 1
        CombatEngine.ApplyStageSpeedAndPriming(config, state, combatMagic, macro.stages[state.StageIndex], 1, pawn, debugLogFn)
    else
        local lockedAnchor = EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, state, debugLogFn)
        local shouldContinue = state.ModifierHeld and lockedAnchor ~= nil
            and ((config.TriggerComboOnModifierHold == true) or (state.PrimaryAttackHeld == true))
        state.AnchorElement = lockedAnchor
        state.ActiveMacro = nil
        state.StageIndex = 1
        state.StepInStage = 1
        state.PendingAnchorReturn = shouldContinue and true or false
        state.StepInFlight = false
        state.InFlightSpellObj = nil
        state.LastObservedChainedSpell = nil
        state.LastCastSpellData = nil

        if combatMagic and combatMagic:IsValid() then
            pcall(function() combatMagic.LastChainedSpell = nil end)
        end

        CombatEngine.SetAllComboMontageRates(config, state, 1.0)
        debugLogFn("Macro finished -> Reset cleanly to [" .. tostring(lockedAnchor or "None") .. "]")
    end
end

return CombatEngine
