-- ============================================================================
-- ArcaneWilds - utility_spells.lua
-- Utility spell triggering (radial wheel dispatch), movement unlock, and
-- animation + spawned spell actor speedup (ADominionSpellActor, AUtilitySpell,
-- and SpellModule_SpawnActor actors).
-- ============================================================================

local SpellScanner = require("spell_scanner")

local UtilitySpells = {}

UtilitySpells.PENDING_SPAWN_TTL_SEC = 5.0
UtilitySpells.ARRAY_SCAN_INTERVAL_SEC = 0.15

local _UtilCompMovementSnapshots = {}
local _PawnMoveBaseline = {}
local _PawnWasUtilityActive = {}
local _UtilitySpellCDOSnapshots = {}
local _UtilitySpellCooldownSnapshots = {}
local _UtilitySpellDataDurationSnapshots = {}
local _UtilitySpellCDOEffectDurationSnapshots = {}

local COOLDOWN_PROPS = { "CooldownDuration", "Cooldown", "CooldownTime", "CooldownSeconds" }
local DURATION_PROPS = { "EffectDuration", "Duration" }

function UtilitySpells.ClearSnapshots()
    _UtilCompMovementSnapshots = {}
    _PawnMoveBaseline = {}
    _PawnWasUtilityActive = {}
    _UtilitySpellCDOSnapshots = {}
    _UtilitySpellCooldownSnapshots = {}
    _UtilitySpellDataDurationSnapshots = {}
    _UtilitySpellCDOEffectDurationSnapshots = {}
end

local function ReadNumericProperty(obj, propNames)
    if not obj then return nil, nil end
    local okV, valid = pcall(function() return obj:IsValid() end)
    if not okV or not valid then return nil, nil end
    for _, prop in ipairs(propNames) do
        local ok, raw = pcall(function() return obj[prop] end)
        if ok and raw ~= nil then
            local num = tonumber(raw)
            if num ~= nil then
                return prop, num
            end
        end
    end
    return nil, nil
end

local function ResolveEffectiveCooldown(spellShortLower, state)
    if type(state) ~= "table" then return nil end
    if spellShortLower and spellShortLower ~= "" and type(state.UtilityCooldowns) == "table" then
        local perSpell = tonumber(state.UtilityCooldowns[spellShortLower])
        if perSpell and perSpell >= 0 then
            return math.max(0.0, math.min(3600.0, perSpell))
        end
    end
    if state.UtilityOverrideGlobalCooldown == true then
        local gc = tonumber(state.UtilityGlobalCooldown)
        if gc and gc >= 0 then
            return math.max(0.0, math.min(3600.0, gc))
        end
        return 0.0
    end
    return nil
end

local function ResolveEffectiveEffectDuration(spellShortLower, state)
    if type(state) ~= "table" then return nil end
    if spellShortLower and spellShortLower ~= "" and type(state.UtilityEffectDurations) == "table" then
        local perSpell = tonumber(state.UtilityEffectDurations[spellShortLower])
        if perSpell and perSpell > 0 then
            return math.max(0.1, math.min(36000.0, perSpell))
        end
    end
    return nil
end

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
    local okValidFn, validFn = pcall(function() return arr.IsValid end)
    if okValidFn and type(validFn) == "function" then
        local okV, valid = pcall(function() return arr:IsValid() end)
        if not okV or not valid then return end
    end
    local okNumFn, numFn = pcall(function() return arr.GetArrayNum end)
    if okNumFn and type(numFn) == "function" then
        local okN, count = pcall(function() return tonumber(arr:GetArrayNum()) end)
        if okN and count ~= nil and count <= 0 then return end
    end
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

local function IsDisallowedTimeDilationTarget(actor, actorId, pawnId)
    if pawnId ~= nil and actorId == pawnId then
        return true
    end
    local ok, fullName = pcall(function() return actor:GetFullName() end)
    if ok and fullName then
        local lower = tostring(fullName):lower()
        if lower:find("playercharacter", 1, true)
            or lower:find("playercontroller", 1, true)
            or lower:find("playerstate", 1, true)
            or lower:find("character", 1, true)
            or lower:find("pawn", 1, true)
            or lower:find("controller", 1, true)
            or lower:find("gamemode", 1, true)
            or lower:find("gamestate", 1, true)
        then
            return true
        end
    end
    return false
end

local function ApplyEffectDurationToActor(actor, targetDuration, pawnId)
    if not actor or not targetDuration or targetDuration <= 0 then return false end
    local okV, valid = pcall(function() return actor:IsValid() end)
    if not okV or not valid then return false end
    local id = GetObjectIdentity(actor)
    if IsDisallowedTimeDilationTarget(actor, id, pawnId) then return false end
    local okR, cur = pcall(function() return actor.EffectDuration end)
    if okR and cur ~= nil then
        local curNum = tonumber(cur)
        if curNum == nil or math.abs(curNum - targetDuration) > 1e-4 then
            local okW = pcall(function() actor.EffectDuration = targetDuration end)
            if okW then return true end
        end
    end
    return false
end

-- Apply CustomTimeDilation and idempotent StartingDuration/EndingDuration scaling to a
-- spawned utility spell actor (ADominionSpellActor, AUtilitySpell, or spawned effect actor
-- such as Rocksplosion's growing rock or Superheat/Overdrive's station actor).
-- EffectDuration is intentionally untouched so buff durations are never shortened.
-- Never touches player pawns, characters, or controllers (e.g. if a runtime module's
-- Actor field references the caster).
local function ApplySpeedToUtilityActor(actor, mult, state, seenActors, pawnId)
    if not actor then return false end
    local okV, valid = pcall(function() return actor:IsValid() end)
    if not okV or not valid then return false end

    local id = GetObjectIdentity(actor)
    if seenActors[id] then return false end
    seenActors[id] = true

    if IsDisallowedTimeDilationTarget(actor, id, pawnId) then
        return false
    end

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

local function ApplyUtilitySpellActorSpeedups(utilComp, curActor, mult, state, pawn)
    local applied = false
    local seenActors = {}
    local pawnId = pawn and GetObjectIdentity(pawn) or nil

    if curActor then
        if ApplySpeedToUtilityActor(curActor, mult, state, seenActors, pawnId) then
            applied = true
        end
    end

    if type(state) == "table" and state._ActivePlacementActor then
        local placed = state._ActivePlacementActor
        local okV, valid = pcall(function() return placed:IsValid() end)
        if okV and valid then
            if ApplySpeedToUtilityActor(placed, mult, state, seenActors, pawnId) then
                applied = true
            end
        else
            state._ActivePlacementActor = nil
        end
    end

    -- Throttle TArray:ForEach scans on runtime modules and OurSpellActors to avoid
    -- per-frame UE4SS UObject wrapper churn (lua_setiuservalue / TArray:ForEach AV).
    local nowT = os.clock()
    local allowArrayScan = true
    if type(state) == "table" then
        local lastScan = state._LastUtilityArrayScanTime
        if lastScan and (nowT - lastScan) < UtilitySpells.ARRAY_SCAN_INTERVAL_SEC then
            allowArrayScan = false
        else
            state._LastUtilityArrayScanTime = nowT
        end
    end
    if not allowArrayScan then
        return applied
    end

    if curActor then
        pcall(function()
            local inst = curActor.AbilityInstance or curActor.SpellInstance
            local graph = inst and inst.Graph
            if not graph then return end
            local function scanModules(modArr)
                ForEachUArray(modArr, function(mod)
                    pcall(function()
                        local spawned = mod.Actor
                        if spawned and ApplySpeedToUtilityActor(spawned, mult, state, seenActors, pawnId) then
                            applied = true
                        end
                    end)
                    pcall(function()
                        local utilSpell = mod.UtilitySpell
                        if utilSpell and ApplySpeedToUtilityActor(utilSpell, mult, state, seenActors, pawnId) then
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
                    if ApplySpeedToUtilityActor(spellActor, mult, state, seenActors, pawnId) then
                        applied = true
                    end
                end
            end
        end)
    end)

    return applied
end

-- Extract normalized lookup keywords from a UtilitySpellData short name
-- (e.g. "usd_farming_rapidgrowth" -> {"farming_rapidgrowth", "rapidgrowth"}).
local function ExtractUtilitySpellKeywords(spellShort)
    if type(spellShort) ~= "string" or spellShort == "" then return {} end
    local stripped = spellShort:lower():gsub("^usd_", "")
    local keys = {}
    if stripped ~= "" then keys[#keys + 1] = stripped end
    local lastSeg = stripped:match("_([^_]+)$")
    if lastSeg and lastSeg ~= "" and lastSeg ~= stripped then
        keys[#keys + 1] = lastSeg
    end
    return keys
end

-- Resolve a UClass's Class Default Object (CDO) safely on the Game Thread.
-- UE4SS Lua does not expose UClass:GetCDO() on all builds, so fall back to
-- StaticFindObject("<PackagePath>.Default__<ClassName>") derived from cls:GetFullName().
local function ResolveCDOFromClass(cls)
    if not cls then return nil end
    local okV, valid = pcall(function() return cls:IsValid() end)
    if not okV or not valid then return nil end
    local cdo = nil
    pcall(function()
        if type(cls.GetCDO) == "function" then
            cdo = cls:GetCDO()
        elseif cls.DefaultObject ~= nil then
            cdo = cls.DefaultObject
        end
    end)
    if cdo then
        local okC, validC = pcall(function() return cdo:IsValid() end)
        if okC and validC then return cdo end
    end
    if type(StaticFindObject) == "function" then
        local fullName = SpellScanner.SafeGetName(cls)
        if fullName ~= "" then
            local objPath = fullName:match("^%S+%s+(.+)$") or fullName
            local pkgPath, clsName = objPath:match("^(.+)%.([^%.]+)$")
            if pkgPath and clsName and clsName ~= "" then
                local cdoPath = pkgPath .. ".Default__" .. clsName
                local okF, found = pcall(StaticFindObject, cdoPath)
                if okF and found then
                    local okC, validC = pcall(function() return found:IsValid() end)
                    if okC and validC then return found end
                end
            end
        end
    end
    return nil
end

-- Locate and cache the Default__BP_Magic_*_C CDO for an active utility spell on the Game Thread.
-- Scaling StartingDuration/EndingDuration on the CDO before SpawnActor runs ensures
-- StaticConstructObject copies the scaled durations before AUtilitySpell::BeginPlay schedules
-- its timer—without ever needing a synchronous NotifyOnNewObject hook.
local function FindUtilitySpellCDO(activeSpellShort, activeSpellObj, state, debugLogFn)
    if type(activeSpellShort) ~= "string" or activeSpellShort == "" then return nil end
    if type(state) == "table" and type(state._UtilitySpellCDOCache) == "table" then
        local cached = state._UtilitySpellCDOCache[activeSpellShort]
        if cached then
            local okV, valid = pcall(function() return cached:IsValid() end)
            if okV and valid then return cached end
            state._UtilitySpellCDOCache[activeSpellShort] = nil
        end
    end

    -- 1) Fast direct lookup from UtilitySpellData's class reference property (if present)
    if activeSpellObj then
        local classProps = { "UtilitySpellClass", "SpellClass", "SpellActorClass", "ActorClass" }
        for _, prop in ipairs(classProps) do
            local cls = nil
            pcall(function() cls = activeSpellObj[prop] end)
            local cdo = ResolveCDOFromClass(cls)
            if cdo then
                if type(state) == "table" then
                    state._UtilitySpellCDOCache = state._UtilitySpellCDOCache or {}
                    state._UtilitySpellCDOCache[activeSpellShort] = cdo
                end
                return cdo
            end
        end
    end

    local keywords = ExtractUtilitySpellKeywords(activeSpellShort)
    if #keywords == 0 then return nil end

    -- 2) Fallback: scan FindAllOf("UtilitySpell") (throttled) and collect CDOs directly
    -- or via obj:GetClass():GetCDO() if UE4SS only returned live instances.
    local nowT = os.clock()
    local cdos = type(state) == "table" and state._AllUtilitySpellCDOs or nil
    local needScan = (type(cdos) ~= "table")
        or (type(state) ~= "table")
        or ((nowT - (state._LastUtilityCDOScanTime or -999)) >= 5.0)

    if needScan and type(FindAllOf) == "function" then
        cdos = {}
        local seenCDO = {}
        local function addCDO(cdo)
            if not cdo then return end
            local cid = GetObjectIdentity(cdo)
            if not seenCDO[cid] then
                seenCDO[cid] = true
                cdos[#cdos + 1] = cdo
            end
        end

        local ok, all = pcall(FindAllOf, "UtilitySpell")
        if ok and type(all) == "table" then
            for _, obj in ipairs(all) do
                local okV, valid = pcall(function() return obj and obj:IsValid() end)
                if okV and valid then
                    if IsDefaultPlayerCDO(obj) then
                        addCDO(obj)
                    else
                        local okCls, cls = pcall(function()
                            return type(obj.GetClass) == "function" and obj:GetClass() or nil
                        end)
                        if okCls and cls then
                            addCDO(ResolveCDOFromClass(cls))
                        end
                    end
                end
            end
        end

        -- Also scan loaded BlueprintGeneratedClass objects for BP_Magic_*_C classes so CDOs
        -- are found even before the first instance spawns (FindAllOf("UtilitySpell") can skip CDOs).
        local okBp, allBp = pcall(FindAllOf, "BlueprintGeneratedClass")
        if okBp and type(allBp) == "table" then
            for _, cls in ipairs(allBp) do
                local okV, valid = pcall(function() return cls and cls:IsValid() end)
                if okV and valid then
                    local lowerCls = SpellScanner.SafeGetName(cls):lower()
                    if lowerCls:find("bp_magic_", 1, true) ~= nil then
                        addCDO(ResolveCDOFromClass(cls))
                    end
                end
            end
        end

        if type(state) == "table" then
            state._AllUtilitySpellCDOs = cdos
            state._LastUtilityCDOScanTime = nowT
        end
    end

    if type(cdos) ~= "table" then return nil end
    for _, kw in ipairs(keywords) do
        for _, cdo in ipairs(cdos) do
            local okV, valid = pcall(function() return cdo and cdo:IsValid() end)
            if okV and valid then
                local lowerName = SpellScanner.SafeGetName(cdo):lower()
                if lowerName:find(kw, 1, true) ~= nil then
                    if type(state) == "table" then
                        state._UtilitySpellCDOCache = state._UtilitySpellCDOCache or {}
                        state._UtilitySpellCDOCache[activeSpellShort] = cdo
                    end
                    return cdo
                end
            end
        end
    end
    return nil
end

local function RestoreUtilitySpellCDOs(state)
    if type(state) ~= "table" or type(state._ScaledUtilityCDOs) ~= "table" then return end
    for id, entry in pairs(state._ScaledUtilityCDOs) do
        local cdo = entry.obj
        local snap = entry.snap
        if cdo and snap then
            local okV, valid = pcall(function() return cdo:IsValid() end)
            if okV and valid then
                if snap.origStart and snap.origStart > 0 then
                    pcall(function() cdo.StartingDuration = snap.origStart end)
                end
                if snap.origEnd and snap.origEnd > 0 then
                    pcall(function() cdo.EndingDuration = snap.origEnd end)
                end
            end
        end
        state._ScaledUtilityCDOs[id] = nil
    end
end

local function SyncUtilitySpellCDOSpeed(activeSpellShort, activeSpellObj, mult, state, debugLogFn)
    local cdo = FindUtilitySpellCDO(activeSpellShort, activeSpellObj, state, debugLogFn)
    if not cdo then return false end

    local id = GetObjectIdentity(cdo)
    local snap = _UtilitySpellCDOSnapshots[id]
    if not snap then
        local okS, rawStart = pcall(function() return cdo.StartingDuration end)
        local okE, rawEnd = pcall(function() return cdo.EndingDuration end)
        local startNum = okS and tonumber(rawStart) or nil
        local endNum = okE and tonumber(rawEnd) or nil
        if startNum == nil and endNum == nil then return false end
        snap = {
            origStart = startNum,
            origEnd = endNum,
        }
        _UtilitySpellCDOSnapshots[id] = snap
    end

    local changed = false
    if snap.origStart and snap.origStart > 0 then
        local targetStart = snap.origStart / mult
        local okCur, curStart = pcall(function() return tonumber(cdo.StartingDuration) end)
        if not okCur or not curStart or math.abs(curStart - targetStart) > 1e-4 then
            pcall(function()
                cdo.StartingDuration = targetStart
                changed = true
            end)
        end
    end
    if snap.origEnd and snap.origEnd > 0 then
        local targetEnd = snap.origEnd / mult
        local okCur, curEnd = pcall(function() return tonumber(cdo.EndingDuration) end)
        if not okCur or not curEnd or math.abs(curEnd - targetEnd) > 1e-4 then
            pcall(function()
                cdo.EndingDuration = targetEnd
                changed = true
            end)
        end
    end

    if type(state) == "table" then
        state._ScaledUtilityCDOs = state._ScaledUtilityCDOs or {}
        state._ScaledUtilityCDOs[id] = { obj = cdo, snap = snap }
    end

    if changed and debugLogFn then
        debugLogFn(string.format(
            "Scaled AUtilitySpell CDO [%s] on Game Thread (x%.2f, StartingDuration %.3fs -> %.3fs)",
            SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(cdo)),
            mult,
            snap.origStart or -1,
            snap.origStart and (snap.origStart / mult) or -1
        ))
    end
    return true
end

local function SyncUtilitySpellCDOEffectDuration(activeSpellShort, activeSpellObj, targetDuration, state, debugLogFn)
    local cdo = FindUtilitySpellCDO(activeSpellShort, activeSpellObj, state, debugLogFn)
    if not cdo then return false end
    local id = GetObjectIdentity(cdo)
    local snap = _UtilitySpellCDOEffectDurationSnapshots[id]
    if not snap then
        local okD, rawDur = pcall(function() return cdo.EffectDuration end)
        local durNum = okD and tonumber(rawDur) or nil
        if durNum == nil then return false end
        snap = { obj = cdo, orig = durNum }
        _UtilitySpellCDOEffectDurationSnapshots[id] = snap
    end
    local desired = targetDuration or snap.orig
    if desired == nil then return false end
    local okCur, curDur = pcall(function() return tonumber(cdo.EffectDuration) end)
    if not okCur or not curDur or math.abs(curDur - desired) > 1e-4 then
        local okW = pcall(function() cdo.EffectDuration = desired end)
        if okW and debugLogFn then
            debugLogFn(string.format(
                "Updated AUtilitySpell CDO [%s] EffectDuration (%.2fs -> %.2fs)",
                SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(cdo)),
                snap.orig or -1,
                desired
            ))
        end
        return okW
    end
    return false
end

function UtilitySpells.GetBaseCooldown(spellObj)
    if not spellObj then return nil end
    local okV, valid = pcall(function() return spellObj:IsValid() end)
    if not okV or not valid then return nil end
    local id = GetObjectIdentity(spellObj)
    local snap = _UtilitySpellCooldownSnapshots[id]
    if snap and snap.orig ~= nil then return snap.orig end
    local _, val = ReadNumericProperty(spellObj, COOLDOWN_PROPS)
    if val ~= nil and val >= 0 then return val end
    return nil
end

function UtilitySpells.GetBaseEffectDuration(spellShort, spellObj, state)
    if spellObj then
        local okV, valid = pcall(function() return spellObj:IsValid() end)
        if okV and valid then
            local id = GetObjectIdentity(spellObj)
            local snap = _UtilitySpellDataDurationSnapshots[id]
            if snap and snap.orig ~= nil and snap.orig > 0 then return snap.orig end
            local _, val = ReadNumericProperty(spellObj, DURATION_PROPS)
            if val ~= nil and val > 0 then return val end
        end
    end
    if type(spellShort) == "string" and spellShort ~= "" and type(state) == "table" then
        local cdo = FindUtilitySpellCDO(spellShort:lower(), spellObj, state)
        if cdo then
            local cid = GetObjectIdentity(cdo)
            local csnap = _UtilitySpellCDOEffectDurationSnapshots[cid]
            if csnap and csnap.orig ~= nil and csnap.orig > 0 then return csnap.orig end
            local okD, rawDur = pcall(function() return cdo.EffectDuration end)
            local durNum = okD and tonumber(rawDur) or nil
            if durNum ~= nil and durNum > 0 then return durNum end
        end
    end
    return nil
end

-- Patch or restore UUtilitySpellData cooldowns and UUtilitySpellData / AUtilitySpell CDO
-- EffectDuration values according to utility_spells.json overrides.
function UtilitySpells.SyncUtilitySpellOverrides(state, baseSpellRegistry, debugLogFn)
    local stats = { cooldownPatched = 0, durationPatched = 0 }
    if type(state) ~= "table" or type(baseSpellRegistry) ~= "table" then return stats end

    local hasAnyDurationOverride = type(state.UtilityEffectDurations) == "table"
        and next(state.UtilityEffectDurations) ~= nil
    local hasAnyDurationSnap = next(_UtilitySpellCDOEffectDurationSnapshots) ~= nil
        or next(_UtilitySpellDataDurationSnapshots) ~= nil

    for _, entry in pairs(baseSpellRegistry) do
        if type(entry) == "table" and entry.isUtilitySpell and entry.spellObj then
            local spellObj = entry.spellObj
            local okV, valid = pcall(function() return spellObj:IsValid() end)
            if okV and valid then
                local shortLower = tostring(entry.shortName or ""):lower()
                local id = GetObjectIdentity(spellObj)

                -- 1. Cooldown override / restore
                local targetCd = ResolveEffectiveCooldown(shortLower, state)
                local cdSnap = _UtilitySpellCooldownSnapshots[id]
                if targetCd ~= nil then
                    if not cdSnap then
                        local prop, orig = ReadNumericProperty(spellObj, COOLDOWN_PROPS)
                        if prop then
                            cdSnap = { prop = prop, orig = orig }
                            _UtilitySpellCooldownSnapshots[id] = cdSnap
                        end
                    end
                    if cdSnap then
                        local okCur, cur = pcall(function() return tonumber(spellObj[cdSnap.prop]) end)
                        if not okCur or not cur or math.abs(cur - targetCd) > 1e-4 then
                            pcall(function() spellObj[cdSnap.prop] = targetCd end)
                        end
                        stats.cooldownPatched = stats.cooldownPatched + 1
                    end
                elseif cdSnap then
                    local okCur, cur = pcall(function() return tonumber(spellObj[cdSnap.prop]) end)
                    if not okCur or not cur or math.abs(cur - cdSnap.orig) > 1e-4 then
                        pcall(function() spellObj[cdSnap.prop] = cdSnap.orig end)
                    end
                end

                -- 2. EffectDuration override / restore
                if hasAnyDurationOverride or hasAnyDurationSnap then
                    local targetDur = ResolveEffectiveEffectDuration(shortLower, state)
                    local dataSnap = _UtilitySpellDataDurationSnapshots[id]
                    if targetDur ~= nil then
                        if not dataSnap then
                            local prop, orig = ReadNumericProperty(spellObj, DURATION_PROPS)
                            if prop then
                                dataSnap = { prop = prop, orig = orig }
                                _UtilitySpellDataDurationSnapshots[id] = dataSnap
                            end
                        end
                        if dataSnap then
                            local okCur, cur = pcall(function() return tonumber(spellObj[dataSnap.prop]) end)
                            if not okCur or not cur or math.abs(cur - targetDur) > 1e-4 then
                                pcall(function() spellObj[dataSnap.prop] = targetDur end)
                            end
                        end
                        if SyncUtilitySpellCDOEffectDuration(shortLower, spellObj, targetDur, state, debugLogFn) or dataSnap then
                            stats.durationPatched = stats.durationPatched + 1
                        end
                    else
                        if dataSnap then
                            local okCur, cur = pcall(function() return tonumber(spellObj[dataSnap.prop]) end)
                            if not okCur or not cur or math.abs(cur - dataSnap.orig) > 1e-4 then
                                pcall(function() spellObj[dataSnap.prop] = dataSnap.orig end)
                            end
                        end
                        if hasAnyDurationSnap then
                            SyncUtilitySpellCDOEffectDuration(shortLower, spellObj, nil, state, debugLogFn)
                        end
                    end
                end
            end
        end
    end
    return stats
end

local function SyncUtilityMovementUnlock(utilComp, config)
    if not utilComp then return end
    local id = GetObjectIdentity(utilComp)
    local snap = _UtilCompMovementSnapshots[id]
    if not snap then
        snap = {}
        pcall(function() snap.bShouldBlockMovement = utilComp.bShouldBlockMovement end)
        pcall(function() snap.MaxMovementSpeedDuringMontage = utilComp.MaxMovementSpeedDuringMontage end)
        _UtilCompMovementSnapshots[id] = snap
    end
    if not config or config.UnlockUtilitySpells ~= false then
        pcall(function() utilComp.bShouldBlockMovement = false end)
        pcall(function() utilComp.MaxMovementSpeedDuringMontage = (config and tonumber(config.MaxMoveSpeed)) or 600.0 end)
    else
        if snap.bShouldBlockMovement ~= nil then
            pcall(function() utilComp.bShouldBlockMovement = snap.bShouldBlockMovement end)
        end
        if snap.MaxMovementSpeedDuringMontage ~= nil then
            pcall(function() utilComp.MaxMovementSpeedDuringMontage = snap.MaxMovementSpeedDuringMontage end)
        end
    end
end

local function PreventUtilityMovementSlow(pawn, isUtilityActive, config, state)
    if not pawn then return end
    if state and state._AirSurgeGravityActive then return end

    local mc = nil
    pcall(function() mc = pawn.CharacterMovement end)
    if not mc then return end
    local okMc, validMc = pcall(function() return mc:IsValid() end)
    if not okMc or not validMc then return end

    local pawnId = GetObjectIdentity(pawn)
    local curWalk, curMult = nil, nil
    pcall(function() curWalk = tonumber(mc.MaxWalkSpeed) end)
    pcall(function() curMult = tonumber(mc.MovementSpeedMultiplier) end)

    local preventSlow = (not config or config.PreventUtilitySpellSlowdown ~= false)
    local base = _PawnMoveBaseline[pawnId]

    if not isUtilityActive then
        if _PawnWasUtilityActive[pawnId] then
            _PawnWasUtilityActive[pawnId] = nil
            if preventSlow and base then
                if base.maxWalkSpeed and curWalk and curWalk < base.maxWalkSpeed - 1.0 then
                    pcall(function() mc.MaxWalkSpeed = base.maxWalkSpeed end)
                end
                if base.moveSpeedMult and curMult and curMult < base.moveSpeedMult - 0.01 then
                    pcall(function() mc.MovementSpeedMultiplier = base.moveSpeedMult end)
                end
            end
            return
        end
        -- Record normal (un-slowed, un-sprinted) walking speed while idle.
        -- Always track the lowest normal walk speed (>= 300) so sprinting or
        -- temporary speed buffs (e.g. Windstep) are never latched as the baseline.
        if not base then
            base = {}
            _PawnMoveBaseline[pawnId] = base
        end
        if curWalk and curWalk >= 300.0 then
            if not base.maxWalkSpeed or curWalk < base.maxWalkSpeed then
                base.maxWalkSpeed = curWalk
            end
        end
        if curMult and curMult >= 0.99 then
            base.moveSpeedMult = math.min(curMult, 1.0)
        end
        return
    end

    -- Utility spell is active: mark and prevent any slowdown below baseline
    _PawnWasUtilityActive[pawnId] = true
    if not preventSlow then return end

    local targetWalk = (base and base.maxWalkSpeed) or (config and tonumber(config.MaxMoveSpeed)) or 600.0
    local targetMult = math.min((base and base.moveSpeedMult) or 1.0, 1.0)
    if curWalk and curWalk < targetWalk - 1.0 then
        pcall(function() mc.MaxWalkSpeed = targetWalk end)
    end
    if curMult and curMult < targetMult - 0.01 then
        pcall(function() mc.MovementSpeedMultiplier = targetMult end)
    end
end

function UtilitySpells.TriggerForPlayer(pawn, entry, debugLogFn, config)
    if not pawn or not pawn:IsValid() or not entry or not entry.isUtilitySpell then
        return false
    end
    if not entry.spellObj or not entry.spellObj:IsValid() then
        return false
    end
    -- Unlock movement on PlayerUtilityMagicComponent when enabled (or restore when disabled)
    local utilComp = ResolveUtilityMagicComponent(pawn)
    SyncUtilityMovementUnlock(utilComp, config)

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
-- Priority: per-spell override (> 0) > utility_spells.json globalSpeed (default 1.0).
function UtilitySpells.ApplySpeedIfActive(config, state, pawn, debugLogFn)
    if not config or not pawn or not pawn:IsValid() then return false end

    local utilComp = ResolveUtilityMagicComponent(pawn)
    if not utilComp then return false end

    local isUtilityActive = false
    local activeSrc = "none"
    local activeSpellShort = nil
    local activeSpellObj = nil
    local curActor = nil
    pcall(function()
        local prep = utilComp.SpellBeingPreparedOrCast
        local data = prep and prep.SpellBeingPreparedOrCastData
        if data and data:IsValid() then
            isUtilityActive = true
            activeSrc = "prep"
            activeSpellObj = data
            activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(data)):lower()
        end
    end)
    pcall(function()
        local ca = utilComp.CurrentAbilityActor or utilComp.CurrentSpellActor
        if ca and ca:IsValid() then
            curActor = ca
            isUtilityActive = true
            if activeSrc == "none" then activeSrc = "curActor" end
            if (not activeSpellShort or activeSpellShort == "") then
                local caData = ca.Data
                if caData and caData:IsValid() then
                    activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(caData)):lower()
                end
            end
        end
    end)
    -- Placement utility spells (e.g. USD_SpeedupStation) clear SpellBeingPreparedOrCast as soon
    -- as placement is confirmed while the cast montage is still playing and the spawned AUtilitySpell
    -- in OurSpellActors reports IsBeingCast() == true.
    -- Never iterate OurSpellActors when idle (no recent utility spell activity): calling UE4SS
    -- TArray:ForEach every frame on OurSpellActors causes UObject wrapper churn and can crash in
    -- lua_setiuservalue when stale/GC'd actors are present.
    if not isUtilityActive then
        local function checkPlacementActor(spellActor)
            if not spellActor then return false end
            local okV, valid = pcall(function() return spellActor:IsValid() end)
            if not okV or not valid then return false end
            local dispelled = false
            pcall(function()
                if spellActor.IsDispelled and spellActor:IsDispelled() then dispelled = true end
            end)
            if dispelled then return false end
            local casting = false
            pcall(function()
                if spellActor.IsBeingCast then casting = spellActor:IsBeingCast() == true end
            end)
            if not casting then return false end
            isUtilityActive = true
            activeSrc = "ourActors"
            if type(state) == "table" then
                state._ActivePlacementActor = spellActor
            end
            if (not activeSpellShort or activeSpellShort == "") then
                pcall(function()
                    local sd = spellActor.Data or spellActor.SpellData
                    if sd and sd:IsValid() then
                        activeSpellShort = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(sd)):lower()
                    end
                end)
                if (not activeSpellShort or activeSpellShort == "") and type(state) == "table" and type(state._ActiveUtilitySpeed) == "table" then
                    local age = os.clock() - (state._ActiveUtilitySpeed.updatedAt or 0)
                    if age >= 0 and age <= UtilitySpells.PENDING_SPAWN_TTL_SEC then
                        activeSpellShort = state._ActiveUtilitySpeed.spellShort
                    end
                end
            end
            return true
        end

        local cachedPlaced = type(state) == "table" and state._ActivePlacementActor or nil
        if cachedPlaced and checkPlacementActor(cachedPlaced) then
            -- Still casting the cached placement actor; no TArray:ForEach needed.
        else
            if type(state) == "table" then state._ActivePlacementActor = nil end
            local nowT = os.clock()
            local recentlyActive = false
            if type(state) == "table" then
                if type(state._ActiveUtilitySpeed) == "table" then
                    local age = nowT - (state._ActiveUtilitySpeed.updatedAt or 0)
                    if age >= 0 and age <= UtilitySpells.PENDING_SPAWN_TTL_SEC then
                        recentlyActive = true
                    end
                end
                if not recentlyActive and state._LastUtilityActiveTime then
                    local age = nowT - state._LastUtilityActiveTime
                    if age >= 0 and age <= UtilitySpells.PENDING_SPAWN_TTL_SEC then
                        recentlyActive = true
                    end
                end
            end
            local allowFallbackScan = recentlyActive
            if allowFallbackScan and type(state) == "table" then
                local lastFb = state._LastOurActorsFallbackScanTime
                if lastFb and (nowT - lastFb) < UtilitySpells.ARRAY_SCAN_INTERVAL_SEC then
                    allowFallbackScan = false
                else
                    state._LastOurActorsFallbackScanTime = nowT
                end
            end
            if allowFallbackScan then
                pcall(function()
                    local ourActors = utilComp.OurSpellActors
                    if not ourActors then return end
                    ForEachUArray(ourActors, function(spellActor)
                        if isUtilityActive then return end
                        checkPlacementActor(spellActor)
                    end)
                end)
            end
        end
    end
    PreventUtilityMovementSlow(pawn, isUtilityActive, config, state)
    if not isUtilityActive then
        RestoreUtilitySpellCDOs(state)
        if debugLogFn and config.DebugMode and type(state) == "table" and state._LastUtilityActiveTime then
            local nowT = os.clock()
            if (nowT - state._LastUtilityActiveTime) <= 1.5 and (nowT - (state._LastUtilityDebugLogTime or 0)) >= 0.25 then
                local montName, walkSpd, moveMult, moveMode, moveIgn = "nil", "?", "?", "?", "?"
                pcall(function()
                    local m = pawn.Mesh and pawn.Mesh:IsValid() and pawn.Mesh.GetAnimInstance and pawn.Mesh:GetAnimInstance()
                    local am = m and m:IsValid() and m.GetCurrentActiveMontage and m:GetCurrentActiveMontage()
                    if am and am:IsValid() then montName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(am)) end
                end)
                pcall(function()
                    local mc = pawn.CharacterMovement
                    if mc and mc:IsValid() then
                        walkSpd = tostring(mc.MaxWalkSpeed)
                        moveMult = tostring(mc.MovementSpeedMultiplier)
                        moveMode = tostring(mc.MovementMode)
                    end
                end)
                pcall(function()
                    local pc = pawn.Controller
                    if pc and pc:IsValid() and pc.IsMoveInputIgnored then moveIgn = tostring(pc:IsMoveInputIgnored()) end
                end)
                if montName ~= "nil" or moveIgn == "true" then
                    state._LastUtilityDebugLogTime = nowT
                    debugLogFn(string.format("UtilityProbe [post-cast]: active=false mont=%s walk=%s mult=%s mode=%s moveIgnored=%s",
                        montName, walkSpd, moveMult, moveMode, moveIgn))
                end
            end
        end
        return false
    end
    if type(state) == "table" then state._LastUtilityActiveTime = os.clock() end

    -- Sync PlayerUtilityMagicComponent movement unlock while a utility spell is active,
    -- BEFORE the 1.0x speed early return so Q-wheel casts unlock even at default 1.0x speed.
    SyncUtilityMovementUnlock(utilComp, config)

    local rawMult = nil
    if activeSpellShort and activeSpellShort ~= "" and state and type(state.UtilitySpellSpeeds) == "table" then
        local perSpell = tonumber(state.UtilitySpellSpeeds[activeSpellShort])
        if perSpell and perSpell > 0 then rawMult = perSpell end
    end
    if not rawMult and state and tonumber(state.UtilityGlobalSpeed) and tonumber(state.UtilityGlobalSpeed) > 0 then
        rawMult = tonumber(state.UtilityGlobalSpeed)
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

    local targetEffectDuration = ResolveEffectiveEffectDuration(activeSpellShort, state)
    local hasAnimSpeed = math.abs(animMult - 1.0) >= 0.001
    local hasEffectSpeed = math.abs(effectMult - 1.0) >= 0.001
    if not hasAnimSpeed and not hasEffectSpeed and not targetEffectDuration then
        if type(state) == "table" then state._ActiveUtilitySpeed = nil end
        RestoreUtilitySpellCDOs(state)
        return false
    end

    -- Pre-scale the matching AUtilitySpell CDO on the Game Thread so StaticConstructObject
    -- copies the scaled StartingDuration/EndingDuration BEFORE BeginPlay schedules its timer,
    -- avoiding any synchronous NotifyOnNewObject hook.
    if hasEffectSpeed then
        SyncUtilitySpellCDOSpeed(activeSpellShort, activeSpellObj, effectMult, state, debugLogFn)
    else
        RestoreUtilitySpellCDOs(state)
    end
    if targetEffectDuration then
        SyncUtilitySpellCDOEffectDuration(activeSpellShort, activeSpellObj, targetEffectDuration, state, debugLogFn)
    end

    -- Record active effect speed / duration so NotifyOnNewObject("/Script/Dominion.UtilitySpell") can
    -- apply StartingDuration/EndingDuration/EffectDuration BEFORE AUtilitySpell::BeginPlay schedules its timer.
    if type(state) == "table" then
        if hasEffectSpeed or targetEffectDuration then
            state._ActiveUtilitySpeed = {
                mult = hasEffectSpeed and effectMult or 1.0,
                effectDuration = targetEffectDuration,
                spellShort = activeSpellShort,
                updatedAt = os.clock(),
            }
        else
            state._ActiveUtilitySpeed = nil
        end
    end

    local applied = false
    local dbgMontName, dbgRateBefore, dbgRateAfter = "nil", "?", "?"
    if hasAnimSpeed then
        pcall(function()
            local mesh = pawn.Mesh
            if mesh and mesh:IsValid() and mesh.GetAnimInstance then
                local animInst = mesh:GetAnimInstance()
                if animInst and animInst:IsValid() and animInst.GetCurrentActiveMontage and animInst.Montage_SetPlayRate then
                    local activeMont = animInst:GetCurrentActiveMontage()
                    if activeMont and activeMont:IsValid() then
                        dbgMontName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(activeMont))
                        pcall(function()
                            if animInst.Montage_GetPlayRate then dbgRateBefore = string.format("%.2f", tonumber(animInst:Montage_GetPlayRate(activeMont)) or 0) end
                        end)
                        pcall(function()
                            if tonumber(activeMont.RateScale) ~= 1.0 then activeMont.RateScale = 1.0 end
                        end)
                        animInst:Montage_SetPlayRate(activeMont, animMult)
                        pcall(function()
                            if animInst.Montage_GetPlayRate then dbgRateAfter = string.format("%.2f", tonumber(animInst:Montage_GetPlayRate(activeMont)) or 0) end
                        end)
                        applied = true
                    end
                end
            end
        end)
    end

    if hasEffectSpeed and ApplyUtilitySpellActorSpeedups(utilComp, curActor, effectMult, state, pawn) then
        applied = true
    end
    if targetEffectDuration and curActor then
        local pawnId = pawn and GetObjectIdentity(pawn) or nil
        if ApplyEffectDurationToActor(curActor, targetEffectDuration, pawnId) then
            applied = true
        end
    end

    if debugLogFn and config.DebugMode then
        if activeSpellObj and activeSpellShort and type(state) == "table" and SpellScanner.DumpSpellModules then
            state._DumpedUtilityModules = state._DumpedUtilityModules or {}
            if not state._DumpedUtilityModules[activeSpellShort] then
                state._DumpedUtilityModules[activeSpellShort] = true
                pcall(SpellScanner.DumpSpellModules, activeSpellObj, "Utility:" .. activeSpellShort, debugLogFn)
            end
        end
        local nowT = os.clock()
        if type(state) ~= "table" or (nowT - (state._LastUtilityDebugLogTime or 0)) >= 0.25 then
            if type(state) == "table" then state._LastUtilityDebugLogTime = nowT end
            local uBlock, uMax, walkSpd, moveMult, moveMode, moveIgn, hasRM, montRM, moveDis = "?", "?", "?", "?", "?", "?", "?", "?", "?"
            pcall(function() uBlock = tostring(utilComp.bShouldBlockMovement) end)
            pcall(function() uMax = tostring(utilComp.MaxMovementSpeedDuringMontage) end)
            pcall(function()
                local mc = pawn.CharacterMovement
                if mc and mc:IsValid() then
                    walkSpd = tostring(mc.MaxWalkSpeed)
                    moveMult = tostring(mc.MovementSpeedMultiplier)
                    moveMode = tostring(mc.MovementMode)
                    if mc.HasAnimRootMotion then hasRM = tostring(mc:HasAnimRootMotion()) end
                end
            end)
            pcall(function()
                local m = pawn.Mesh and pawn.Mesh:IsValid() and pawn.Mesh.GetAnimInstance and pawn.Mesh:GetAnimInstance()
                local am = m and m:IsValid() and m.GetCurrentActiveMontage and m:GetCurrentActiveMontage()
                if am and am:IsValid() then montRM = tostring(am.bEnableRootMotionTranslation) end
            end)
            pcall(function()
                if pawn.IsMovementDisabled then moveDis = tostring(pawn:IsMovementDisabled()) end
            end)
            pcall(function()
                local pc = pawn.Controller
                if pc and pc:IsValid() and pc.IsMoveInputIgnored then moveIgn = tostring(pc:IsMoveInputIgnored()) end
            end)
            debugLogFn(string.format(
                "UtilityProbe [%s]: spell=%s anim=%.2fx eff=%.2fx mont=%s rate=%s->%s utilBlock=%s utilMax=%s walk=%s mult=%s mode=%s moveIgnored=%s hasRM=%s montRM=%s moveDis=%s",
                activeSrc, tostring(activeSpellShort), animMult, effectMult, dbgMontName, dbgRateBefore, dbgRateAfter,
                uBlock, uMax, walkSpd, moveMult, moveMode, moveIgn, hasRM, montRM, moveDis))
        end
    end

    return applied
end

-- Apply utility spell animation & actor speedup across all active DominionPlayerCharacter pawns
-- (local player + remote players / server-side player pawns on listen servers), using the
-- replicated PlayerUtilityMagicComponent.SpellBeingPreparedOrCast state.
function UtilitySpells.ApplySpeedForAllPlayers(config, state, localPawn, now, debugLogFn)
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
        if UtilitySpells.ApplySpeedIfActive(config, state, p, p == localPawn and debugLogFn or nil) then
            appliedCount = appliedCount + 1
        end
    end

    tryApply(localPawn)

    local pawns = nil
    local needScan = (state == nil)
        or (type(state._CachedPlayerPawns) ~= "table")
        or (now == nil)
        or ((now - (state._LastPlayerPawnScanTime or -999)) >= 5.0)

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

    -- Fast-path pure-Lua guard before touching the UObject: skips CDOs/async loads
    -- and any spawns outside an active utility spell cast window.
    local active = state._ActiveUtilitySpeed
    if type(active) ~= "table" then return false end
    local mult = tonumber(active.mult) or 1.0
    local targetDur = tonumber(active.effectDuration)
    local hasSpeed = math.abs(mult - 1.0) >= 0.001
    local hasDur = targetDur ~= nil and targetDur > 0
    if not hasSpeed and not hasDur then return false end

    local t = tonumber(now) or os.clock()
    if (t - (active.updatedAt or 0)) > UtilitySpells.PENDING_SPAWN_TTL_SEC then
        return false
    end

    local okV, valid = pcall(function() return obj:IsValid() end)
    if not okV or not valid then return false end
    if IsDefaultPlayerCDO(obj) then return false end

    local applied = false
    local okBefore, beforeStart = pcall(function() return tonumber(obj.StartingDuration) end)
    if hasSpeed and ApplySpeedToUtilityActor(obj, mult, state, {}) then
        applied = true
    end
    if hasDur and ApplyEffectDurationToActor(obj, targetDur) then
        applied = true
    end
    if applied and debugLogFn then
        local okAfter, afterStart = pcall(function() return tonumber(obj.StartingDuration) end)
        debugLogFn(string.format(
            "Updated new AUtilitySpell [%s] before BeginPlay (x%.2f, StartingDuration %.3fs -> %.3fs, EffectDuration=%s)",
            SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(obj)),
            mult,
            (okBefore and beforeStart) or -1,
            (okAfter and afterStart) or -1,
            hasDur and string.format("%.2fs", targetDur) or "default"
        ))
    end
    return applied
end

function UtilitySpells.InstallHooks(state, debugLogFn)
    if not state or state._UtilitySpellHookInstalled then return false end
    if type(NotifyOnNewObject) ~= "function" then return false end
    -- AUtilitySpell is an AActor spawned on the Game Thread; scaling synchronously here
    -- runs BEFORE AActor::FinishSpawning / AUtilitySpell::BeginPlay schedules its StartingDuration timer.
    -- OnNewUtilitySpell checks state._ActiveUtilitySpeed in pure Lua first so idle/async/CDO
    -- spawns bail out without touching the UObject.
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
