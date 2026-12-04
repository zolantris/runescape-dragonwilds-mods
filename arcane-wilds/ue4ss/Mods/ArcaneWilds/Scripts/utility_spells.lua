-- ============================================================================
-- ArcaneWilds - utility_spells.lua
-- Utility spell triggering (radial wheel dispatch), movement unlock, and
-- animation + spawned spell actor speedup (ADominionSpellActor, AUtilitySpell,
-- and SpellModule_SpawnActor actors).
-- ============================================================================

local SpellScanner = require("spell_scanner")

local UtilitySpells = {}

UtilitySpells.PENDING_SPAWN_TTL_SEC = 5.0

local function IsDefaultPlayerCDO(obj)
    local ok, fullName = pcall(function() return obj:GetFullName() end)
    if not ok or not fullName then return false end
    return tostring(fullName):find("Default__", 1, true) ~= nil
end

local function GetObjectIdentity(obj)
    local okAddr, addr = pcall(function() return obj:GetAddress() end)
    if okAddr and addr ~= nil then return addr end
    local okName, name = pcall(function() return obj:GetFullName() end)
    if okName and name ~= nil then return tostring(name) end
    return tostring(obj)
end

local function UnwrapUObject(elem)
    if elem == nil then return nil end
    local obj = elem
    for _ = 1, 2 do
        local okGet, getFn = pcall(function() return obj.get end)
        if okGet and type(getFn) == "function" then
            local okVal, val = pcall(function() return obj:get() end)
            if okVal and val ~= nil then
                obj = val
            else
                return nil
            end
        else
            break
        end
    end
    local okV, valid = pcall(function() return obj:IsValid() end)
    if okV and valid then return obj end
    return nil
end

local function ForEachUArray(arr, fn)
    if arr == nil then return end
    local okFE, fe = pcall(function() return arr.ForEach end)
    if okFE and type(fe) == "function" then
        pcall(function()
            arr:ForEach(function(_, elem)
                local obj = UnwrapUObject(elem)
                if obj then fn(obj) end
            end)
        end)
        return
    end
    if type(arr) == "table" then
        for i = 1, #arr do
            local obj = UnwrapUObject(arr[i])
            if obj then fn(obj) end
        end
    end
end

local function ResolveUtilityMagicComponent(pawn)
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
    if utilComp and utilComp:IsValid() then return utilComp end
    return nil
end

local function GetUtilitySpellActorCache(state)
    local cache = nil
    if type(state) == "table" then
        if type(state._ScaledUtilitySpellActors) ~= "table" then
            state._ScaledUtilitySpellActors = {}
            state._ScaledUtilitySpellActorCount = 0
        end
        cache = state._ScaledUtilitySpellActors
        if (state._ScaledUtilitySpellActorCount or 0) > 128 then
            local kept = {}
            local count = 0
            for k, entry in pairs(cache) do
                local okV, valid = pcall(function() return entry.obj and entry.obj:IsValid() end)
                if okV and valid then
                    kept[k] = entry
                    count = count + 1
                end
            end
            state._ScaledUtilitySpellActors = kept
            state._ScaledUtilitySpellActorCount = count
            cache = kept
        end
    else
        cache = {}
    end
    return cache
end

-- Apply CustomTimeDilation and idempotent StartingDuration/EndingDuration scaling to a
-- spawned utility spell actor (ADominionSpellActor, AUtilitySpell, or spawned effect actor
-- such as Rocksplosion's growing rock or Superheat/Overdrive's station actor).
-- EffectDuration is intentionally untouched so buff durations are never shortened.
local function ApplySpeedToUtilityActor(actor, mult, state, seenActors)
    if not actor then return false end
    local okV, valid = pcall(function() return actor:IsValid() end)
    if not okV or not valid then return false end

    local id = GetObjectIdentity(actor)
    if seenActors[id] then return false end
    seenActors[id] = true

    local applied = false
    pcall(function()
        if actor.CustomTimeDilation ~= nil or type(actor) == "userdata" then
            actor.CustomTimeDilation = mult
            applied = true
        end
    end)

    -- AUtilitySpell uses server-time StartingDuration/EndingDuration (not DeltaTime),
    -- so scale them idempotently from their snapshotted original values.
    local okS, rawStart = pcall(function() return actor.StartingDuration end)
    local okE, rawEnd = pcall(function() return actor.EndingDuration end)
    local startNum = okS and tonumber(rawStart) or nil
    local endNum = okE and tonumber(rawEnd) or nil
    if startNum ~= nil or endNum ~= nil then
        local cache = GetUtilitySpellActorCache(state)
        local snap = cache[id]
        if not snap then
            snap = {
                obj = actor,
                origStart = startNum,
                origEnd = endNum,
            }
            cache[id] = snap
            if type(state) == "table" then
                state._ScaledUtilitySpellActorCount = (state._ScaledUtilitySpellActorCount or 0) + 1
            end
        end
        if snap.origStart and snap.origStart > 0 then
            pcall(function()
                actor.StartingDuration = snap.origStart / mult
                applied = true
            end)
        end
        if snap.origEnd and snap.origEnd > 0 then
            pcall(function()
                actor.EndingDuration = snap.origEnd / mult
                applied = true
            end)
        end
    end

    return applied
end

local function ApplyUtilitySpellActorSpeedups(utilComp, curActor, mult, state)
    local applied = false
    local seenActors = {}

    if curActor then
        if ApplySpeedToUtilityActor(curActor, mult, state, seenActors) then
            applied = true
        end
        pcall(function()
            local inst = curActor.SpellInstance
            local graph = inst and inst.Graph
            if not graph then return end
            local function scanModules(modArr)
                ForEachUArray(modArr, function(mod)
                    pcall(function()
                        local spawned = mod.Actor
                        if spawned and ApplySpeedToUtilityActor(spawned, mult, state, seenActors) then
                            applied = true
                        end
                    end)
                    pcall(function()
                        local utilSpell = mod.UtilitySpell
                        if utilSpell and ApplySpeedToUtilityActor(utilSpell, mult, state, seenActors) then
                            applied = true
                        end
                    end)
                end)
            end
            scanModules(graph.ReplicatedRuntimeModules)
            scanModules(graph.NonReplicatedRuntimeModules)
        end)
    end

    pcall(function()
        local ourActors = utilComp.OurSpellActors
        if not ourActors then return end
        ForEachUArray(ourActors, function(spellActor)
            local skip = false
            pcall(function()
                if spellActor.IsDispelled and spellActor:IsDispelled() then
                    skip = true
                end
            end)
            if not skip then
                local isCasting = true
                pcall(function()
                    if spellActor.IsBeingCast then
                        isCasting = spellActor:IsBeingCast() == true
                    end
                end)
                if isCasting then
                    if ApplySpeedToUtilityActor(spellActor, mult, state, seenActors) then
                        applied = true
                    end
                end
            end
        end)
    end)

    return applied
end

function UtilitySpells.TriggerForPlayer(pawn, entry, debugLogFn, config)
    if not pawn or not pawn:IsValid() or not entry or not entry.isUtilitySpell then
        return false
    end
    if not entry.spellObj or not entry.spellObj:IsValid() then
        return false
    end
    -- Unlock movement on PlayerUtilityMagicComponent when enabled
    local utilComp = ResolveUtilityMagicComponent(pawn)
    if utilComp and (not config or config.UnlockUtilitySpells ~= false) then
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

-- Utility spell animation & actor speedup: while a utility spell is actively casting on
-- PlayerUtilityMagicComponent, scale its active montage play rate [0.1, 10.0] AND speed up
-- the spawned spell actor(s) (ADominionSpellActor, AUtilitySpell, and SpellModule_SpawnActor
-- actors) so the actual spell effect/explosion/windup completes faster alongside the montage.
-- Priority: per-spell override (> 0) > user_utility_speeds.json globalSpeed > config.UtilitySpellSpeedMultiplier.
function UtilitySpells.ApplySpeedIfActive(config, state, pawn)
    if not config or not pawn or not pawn:IsValid() then return false end

    local utilComp = ResolveUtilityMagicComponent(pawn)
    if not utilComp then return false end

    local isUtilityActive = false
    local activeSpellShort = nil
    local curActor = nil
    pcall(function()
        local prep = utilComp.SpellBeingPreparedOrCast
        local data = prep and prep.SpellBeingPreparedOrCastData
        if data and data:IsValid() then
            isUtilityActive = true
            activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(data)):lower()
        end
    end)
    pcall(function()
        local ca = utilComp.CurrentSpellActor
        if ca and ca:IsValid() then
            curActor = ca
            isUtilityActive = true
            if (not activeSpellShort or activeSpellShort == "") then
                local caData = ca.Data
                if caData and caData:IsValid() then
                    activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(caData)):lower()
                end
            end
        end
    end)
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
    local animMult = rawMult and math.max(0.1, math.min(10.0, rawMult)) or 1.0

    -- Secondary per-spell override for the spawned AUtilitySpell effect/windup speed.
    -- When unset or 0, inherits animMult. Setting it explicitly (e.g. 1.0 or 1.5 on
    -- USD_Rocksplosion) keeps the rock grow/explode animation visible while casting fast.
    local rawEffectMult = nil
    if activeSpellShort and activeSpellShort ~= "" and state and type(state.UtilityEffectSpeeds) == "table" then
        local perEffect = tonumber(state.UtilityEffectSpeeds[activeSpellShort])
        if perEffect and perEffect > 0 then rawEffectMult = perEffect end
    end
    local effectMult = rawEffectMult and math.max(0.1, math.min(10.0, rawEffectMult)) or animMult

    local hasAnimSpeed = math.abs(animMult - 1.0) >= 0.001
    local hasEffectSpeed = math.abs(effectMult - 1.0) >= 0.001
    if not hasAnimSpeed and not hasEffectSpeed then
        if type(state) == "table" then state._ActiveUtilitySpeed = nil end
        return false
    end

    -- Record active effect speed so NotifyOnNewObject("/Script/Dominion.UtilitySpell") can
    -- scale StartingDuration/EndingDuration BEFORE AUtilitySpell::BeginPlay schedules its timer.
    if type(state) == "table" then
        if hasEffectSpeed then
            state._ActiveUtilitySpeed = {
                mult = effectMult,
                spellShort = activeSpellShort,
                updatedAt = os.clock(),
            }
        else
            state._ActiveUtilitySpeed = nil
        end
    end

    if config.UnlockUtilitySpells ~= false then
        pcall(function() utilComp.bShouldBlockMovement = false end)
        pcall(function() utilComp.MaxMovementSpeedDuringMontage = tonumber(config.MaxMoveSpeed) or 600.0 end)
    end

    local applied = false
    if hasAnimSpeed then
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
                        animInst:Montage_SetPlayRate(activeMont, animMult)
                        applied = true
                    end
                end
            end
        end)
    end

    if hasEffectSpeed and ApplyUtilitySpellActorSpeedups(utilComp, curActor, effectMult, state) then
        applied = true
    end

    return applied
end

-- Apply utility spell animation & actor speedup across all active DominionPlayerCharacter pawns
-- (local player + remote players / server-side player pawns on listen servers), using the
-- replicated PlayerUtilityMagicComponent.SpellBeingPreparedOrCast state.
function UtilitySpells.ApplySpeedForAllPlayers(config, state, localPawn, now)
    if not config then return 0 end

    local appliedCount = 0
    local seen = {}

    local function tryApply(p)
        if not p then return end
        local okV, valid = pcall(function() return p:IsValid() end)
        if not okV or not valid then return end
        if IsDefaultPlayerCDO(p) then return end
        local id = GetObjectIdentity(p)
        if seen[id] then return end
        seen[id] = true
        if UtilitySpells.ApplySpeedIfActive(config, state, p) then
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

-- Called from NotifyOnNewObject("/Script/Dominion.UtilitySpell") BEFORE BeginPlay runs,
-- so AUtilitySpell::BeginPlay schedules its StartingDuration timer using the scaled duration
-- (e.g. BP_Magic_FerociousFurnace_C / BP_Magic_SpeedupStation_C have StartingDuration = 3.702s
-- and bSpellRequiresTicking = false, so post-BeginPlay scaling is too late).
function UtilitySpells.OnNewUtilitySpell(state, obj, debugLogFn, now)
    if not state or not obj then return false end
    local okV, valid = pcall(function() return obj:IsValid() end)
    if not okV or not valid then return false end
    if IsDefaultPlayerCDO(obj) then return false end

    local active = state._ActiveUtilitySpeed
    if type(active) ~= "table" then return false end
    local mult = tonumber(active.mult)
    if not mult or math.abs(mult - 1.0) < 0.001 then return false end

    local t = tonumber(now) or os.clock()
    if (t - (active.updatedAt or 0)) > UtilitySpells.PENDING_SPAWN_TTL_SEC then
        return false
    end

    local okBefore, beforeStart = pcall(function() return tonumber(obj.StartingDuration) end)
    local applied = ApplySpeedToUtilityActor(obj, mult, state, {})
    if applied and debugLogFn then
        local okAfter, afterStart = pcall(function() return tonumber(obj.StartingDuration) end)
        debugLogFn(string.format(
            "Scaled new AUtilitySpell [%s] before BeginPlay (x%.2f, StartingDuration %.3fs -> %.3fs)",
            SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(obj)),
            mult,
            (okBefore and beforeStart) or -1,
            (okAfter and afterStart) or -1
        ))
    end
    return applied
end

function UtilitySpells.InstallHooks(state, debugLogFn)
    if not state or state._UtilitySpellHookInstalled then return false end
    if type(NotifyOnNewObject) ~= "function" then return false end
    local ok = pcall(NotifyOnNewObject, "/Script/Dominion.UtilitySpell", function(obj)
        pcall(UtilitySpells.OnNewUtilitySpell, state, obj, debugLogFn)
    end)
    if ok then
        state._UtilitySpellHookInstalled = true
        if debugLogFn then
            debugLogFn("Installed pre-BeginPlay NotifyOnNewObject hook on /Script/Dominion.UtilitySpell")
        end
        return true
    end
    return false
end

return UtilitySpells
