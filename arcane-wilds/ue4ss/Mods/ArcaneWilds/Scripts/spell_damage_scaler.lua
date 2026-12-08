-- ArcaneWilds - Per-Actor Spell Damage Scaler (Zero Shared Asset Mutation, Multiplayer-Safe)
-- Scales ONLY the private per-cast USpellModule_Damage subobjects spawned on mod-triggered
-- ADominionSpellActor instances (DominionSpellActor_xxx.SpellModule_Damage_xxx), leaving shared
-- static UDominionSpellData assets (DA_Spell_*:SpellModule_Damage_0) 100% untouched.

local SpellScanner = require("spell_scanner")

local SpellDamageScaler = {}

SpellDamageScaler.PENDING_CAST_TTL_SEC = 0.75
SpellDamageScaler.PENDING_MOD_TTL_SEC = 1.00
SpellDamageScaler.SCALED_CACHE_TTL_SEC = 30.0

local function IsValidUObj(obj)
    if not obj then return false end
    local t = type(obj)
    if t ~= "userdata" and t ~= "table" then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

local function SafeName(obj)
    if not IsValidUObj(obj) then return "" end
    local ok, n = pcall(function() return obj:GetFullName() end)
    return (ok and n and tostring(n)) or ""
end

local function SafeShort(obj)
    if not IsValidUObj(obj) then return "None" end
    return SpellScanner.ExtractShortObjectName(SafeName(obj))
end

local function ObjKey(obj)
    if not obj then return nil end
    local ok, addr = pcall(function() return obj.GetAddress and obj:GetAddress() or nil end)
    if ok and addr ~= nil and addr ~= 0 then
        return tostring(addr)
    end
    return tostring(obj)
end

local function GetActorOwnerKey(actor)
    if not IsValidUObj(actor) then return nil end
    local owner = nil
    pcall(function()
        if IsValidUObj(actor.Owner) then
            owner = actor.Owner
        elseif IsValidUObj(actor.Instigator) then
            owner = actor.Instigator
        end
    end)
    if IsValidUObj(owner) then
        return ObjKey(owner)
    end
    return nil
end

local function GetModuleOuterActor(modObj)
    if not IsValidUObj(modObj) then return nil end
    local cur = modObj
    for _ = 1, 4 do
        local outer = nil
        pcall(function()
            if cur.GetOuter then
                outer = cur:GetOuter()
            end
        end)
        if not IsValidUObj(outer) then return nil end
        local outerName = SafeName(outer)
        if outerName:find("Default__", 1, true)
            or outerName:find("DominionSpellData", 1, true)
            or outerName:find("ModularAbilityData", 1, true) then
            return nil
        end
        if outerName:find("DominionSpellActor", 1, true)
            or outerName:find("ModularAbilityActor", 1, true) then
            return outer
        end
        cur = outer
    end
    return nil
end

function SpellDamageScaler.ClearState(state)
    if not state then return end
    state._PendingModDamageCasts = {}
    state._PendingRuntimeDamageModules = {}
    state._ScaledActorDamageModules = {}
end

local function PruneOldEntries(state, now)
    local t = tonumber(now) or os.clock()
    if type(state._PendingModDamageCasts) == "table" then
        local kept = {}
        for _, entry in ipairs(state._PendingModDamageCasts) do
            if entry and (t - (entry.queuedAt or 0)) <= SpellDamageScaler.PENDING_CAST_TTL_SEC then
                kept[#kept + 1] = entry
            end
        end
        state._PendingModDamageCasts = kept
    end
    if type(state._ScaledActorDamageModules) == "table" then
        local cutoff = t - SpellDamageScaler.SCALED_CACHE_TTL_SEC
        for k, ts in pairs(state._ScaledActorDamageModules) do
            if type(ts) == "number" and ts < cutoff then
                state._ScaledActorDamageModules[k] = nil
            end
        end
    end
end

-- Record a mod-triggered cast so its spawned ADominionSpellActor's private USpellModule_Damage
-- subobjects will be scaled by `mult` without ever touching the shared static SpellData asset.
function SpellDamageScaler.QueueModCast(state, pawn, spellObj, mult, breakdown, now, debugLogFn)
    if not state then return false end
    local m = tonumber(mult) or 1.0
    if m ~= m or m <= 0 then m = 1.0 end
    if math.abs(m - 1.0) <= 1e-4 then
        return false
    end

    local t = tonumber(now) or os.clock()
    PruneOldEntries(state, t)

    local pawnKey = IsValidUObj(pawn) and ObjKey(pawn) or nil
    local spellName = IsValidUObj(spellObj) and SafeShort(spellObj) or "Spell"

    state._PendingModDamageCasts = state._PendingModDamageCasts or {}
    state._PendingModDamageCasts[#state._PendingModDamageCasts + 1] = {
        pawnKey = pawnKey,
        spellName = spellName,
        spellKey = IsValidUObj(spellObj) and ObjKey(spellObj) or nil,
        mult = m,
        breakdown = breakdown,
        queuedAt = t,
        claimedActorKey = nil
    }

    if debugLogFn then
        debugLogFn(string.format("Queued per-actor damage scale [%s]: mult=%.2fx (pawn=%s)",
            tostring(spellName), m, tostring(pawnKey or "any")))
    end
    return true
end

local function FindMatchingPendingCast(state, actor, now)
    if not state or type(state._PendingModDamageCasts) ~= "table" or #state._PendingModDamageCasts == 0 then
        return nil
    end
    local t = tonumber(now) or os.clock()
    local actorKey = ObjKey(actor)
    local ownerKey = GetActorOwnerKey(actor)
    local actorSpellKey = nil
    pcall(function()
        if IsValidUObj(actor.Data) then
            actorSpellKey = ObjKey(actor.Data)
        end
    end)

    -- Pass 1: Already claimed by this exact ADominionSpellActor (supports multi-module AOE spells!)
    for _, entry in ipairs(state._PendingModDamageCasts) do
        if entry and entry.claimedActorKey == actorKey then
            return entry
        end
    end

    -- Pass 2: Unclaimed pending cast matching BOTH owner pawn and exact spell
    for _, entry in ipairs(state._PendingModDamageCasts) do
        if entry and entry.claimedActorKey == nil and (t - (entry.queuedAt or 0)) <= SpellDamageScaler.PENDING_CAST_TTL_SEC then
            local ownerMatches = (ownerKey == nil) or (entry.pawnKey == nil) or (ownerKey == entry.pawnKey)
            local spellMatches = (actorSpellKey == nil) or (entry.spellKey == nil) or (actorSpellKey == entry.spellKey)
            if ownerMatches and spellMatches then
                entry.claimedActorKey = actorKey
                return entry
            end
        end
    end

    -- Pass 3: Fallback for SpellModule_Chaining (e.g. hold-to-auto-attack triggers Fire_01,
    -- engine chains to Fire_02 within 0.35s for the SAME player pawn) — keeps multiplayer isolation intact!
    for _, entry in ipairs(state._PendingModDamageCasts) do
        if entry and entry.claimedActorKey == nil and (t - (entry.queuedAt or 0)) <= 0.35 then
            local ownerMatches = (ownerKey == nil) or (entry.pawnKey == nil) or (ownerKey == entry.pawnKey)
            if ownerMatches then
                entry.claimedActorKey = actorKey
                return entry
            end
        end
    end
    return nil
end

local function TryScaleRuntimeDamageModule(state, modObj, actor, pendingCast, now, debugLogFn)
    if not IsValidUObj(modObj) or not IsValidUObj(actor) or not pendingCast then
        return "drop"
    end

    local modKey = ObjKey(modObj)
    state._ScaledActorDamageModules = state._ScaledActorDamageModules or {}
    if modKey and state._ScaledActorDamageModules[modKey] ~= nil then
        return "done"
    end

    -- Multiplayer isolation guard: if actor.Owner/Instigator is populated and belongs to a different player, never scale!
    local ownerKey = GetActorOwnerKey(actor)
    if ownerKey ~= nil and pendingCast.pawnKey ~= nil and ownerKey ~= pendingCast.pawnKey then
        return "drop"
    end

    local okRead, curAmt = pcall(function() return modObj.DamageAmount end)
    if not okRead or type(curAmt) ~= "number" or curAmt <= 0.0 then
        -- DuplicateObject may not have copied DamageAmount from the template yet; retry on next Game Thread tick
        return "defer"
    end

    local targetAmt = curAmt * pendingCast.mult
    local okWrite = pcall(function() modObj.DamageAmount = targetAmt end)
    if not okWrite then
        return "drop"
    end

    if modKey then
        state._ScaledActorDamageModules[modKey] = tonumber(now) or os.clock()
    end

    if debugLogFn then
        local spellName = pendingCast.spellName
        pcall(function()
            if IsValidUObj(actor.Data) then spellName = SafeShort(actor.Data) end
        end)
        local brk = pendingCast.breakdown
        local brkStr = ""
        if type(brk) == "table" then
            brkStr = string.format(
                " | staff=%.2fx tier=%.2fx weapon=%.2fx wand=%s",
                tonumber(brk.staffMult) or 1.0,
                tonumber(brk.tierMult) or 1.0,
                tonumber(brk.weaponMult) or 1.0,
                tostring(brk.isWand == true)
            )
        end
        debugLogFn(string.format(
            "ActorSpellDamage [%s] %s on %s: orig=%.2f -> scaled=%.2f (mult=%.2fx)%s",
            tostring(spellName), SafeShort(modObj), SafeShort(actor),
            curAmt, targetAmt, pendingCast.mult, brkStr
        ))
    end
    return "done"
end

function SpellDamageScaler.OnNewSpellDamageModule(state, modObj, now, debugLogFn)
    if not state or not IsValidUObj(modObj) then return false end
    local modFull = SafeName(modObj)
    if modFull == "" or modFull:find("Default__", 1, true) or modFull:find("SpellModule_DamageTrigger", 1, true) then
        return false
    end

    local actor = GetModuleOuterActor(modObj)
    if not actor then
        -- Static asset (Outer = DominionSpellData) or unrelated object: NEVER mutate!
        return false
    end

    local t = tonumber(now) or os.clock()
    local pendingCast = FindMatchingPendingCast(state, actor, t)
    if not pendingCast then
        return false
    end

    local status = TryScaleRuntimeDamageModule(state, modObj, actor, pendingCast, t, debugLogFn)
    if status == "done" then
        return true
    elseif status == "defer" then
        state._PendingRuntimeDamageModules = state._PendingRuntimeDamageModules or {}
        state._PendingRuntimeDamageModules[#state._PendingRuntimeDamageModules + 1] = {
            modObj = modObj,
            actor = actor,
            pendingCast = pendingCast,
            queuedAt = t
        }
        if type(ExecuteInGameThread) == "function" then
            pcall(function()
                ExecuteInGameThread(function()
                    pcall(SpellDamageScaler.ProcessPending, state, os.clock(), debugLogFn)
                end)
            end)
        end
        return true
    end
    return false
end

function SpellDamageScaler.ProcessPending(state, now, debugLogFn)
    if not state or type(state._PendingRuntimeDamageModules) ~= "table" or #state._PendingRuntimeDamageModules == 0 then
        return 0
    end
    local t = tonumber(now) or os.clock()
    local scaledCount = 0
    local remaining = {}

    for _, item in ipairs(state._PendingRuntimeDamageModules) do
        if item and (t - (item.queuedAt or 0)) <= SpellDamageScaler.PENDING_MOD_TTL_SEC then
            local status = TryScaleRuntimeDamageModule(state, item.modObj, item.actor, item.pendingCast, t, debugLogFn)
            if status == "done" then
                scaledCount = scaledCount + 1
            elseif status == "defer" then
                remaining[#remaining + 1] = item
            end
        end
    end

    state._PendingRuntimeDamageModules = remaining
    return scaledCount
end

local DAMAGE_MODULE_CLASS_PATHS = {
    "/Script/Dominion.AbilityModule_Damage",
    "/Script/Dominion.AbilityModule_DamageByEquipment",
    "/Script/Dominion.SpellModule_Damage",
    "/Script/Dominion.SpellModule_DamageByEquipment",
    "/Script/Dominion.SpellModule_WandDamage"
}

function SpellDamageScaler.InstallHooks(state, debugLogFn)
    if not state or state._SpellDamageScalerHookInstalled then return false end
    if type(NotifyOnNewObject) ~= "function" then return false end

    local registeredAny = false
    for _, clsPath in ipairs(DAMAGE_MODULE_CLASS_PATHS) do
        local ok = pcall(function()
            NotifyOnNewObject(clsPath, function(modObj)
                if type(ExecuteInGameThread) == "function" then
                    pcall(ExecuteInGameThread, function()
                        pcall(SpellDamageScaler.OnNewSpellDamageModule, state, modObj, os.clock(), debugLogFn)
                    end)
                else
                    pcall(SpellDamageScaler.OnNewSpellDamageModule, state, modObj, os.clock(), debugLogFn)
                end
            end)
        end)
        if ok then
            registeredAny = true
        end
    end
    if registeredAny then
        state._SpellDamageScalerHookInstalled = true
        if debugLogFn then
            debugLogFn("Installed per-actor USpellModule_Damage (+DamageByEquipment/+WandDamage) scaler hooks (zero shared asset mutation)")
        end
        return true
    end
    return false
end

return SpellDamageScaler
