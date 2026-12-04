-- ArcaneWilds - Runtime EnhancedInput Quick-Cast Key Blocker
-- Dynamically constructs a high-priority UInputMappingContext + UInputAction via StaticConstructObject
-- (no IoStore pak / LoadAsset dependency) to suppress game hotbar, inventory, abilities menu, and
-- controller face-button actions while holding Block (or any configured Quick-Cast modifier).

local InputBlocker = {}

InputBlocker.PRIMARY_ACTION_PATH = "/Game/Gameplay/Inputs/Actions/Basic/IA_PrimaryAction.IA_PrimaryAction"
InputBlocker.DEFAULT_PRIMARY_KEYS = {
    "LeftMouseButton",
    "Gamepad_RightTrigger"
}
InputBlocker.SECONDARY_ACTION_PATH = "/Game/Gameplay/Inputs/Actions/Basic/IA_SpecialAction.IA_SpecialAction"
InputBlocker.DEFAULT_SECONDARY_KEYS = {
    "MiddleMouseButton",
    "Gamepad_RightShoulder"
}
InputBlocker.DEFAULT_IGNORED_WEAPON_PATTERNS = {
    "ITEM_ConjurerGrimoireWeapon_*"
}

local BLOCKER_PRIORITY = 100000

local ADD_CONTEXT_OPTS = {
    bIgnoreAllPressedKeysUntilRelease = false,
    bForceImmediately = true,
    bNotifyUserSettings = false
}

local REMOVE_CONTEXT_OPTS = {
    bIgnoreAllPressedKeysUntilRelease = false,
    bForceImmediately = true,
    bNotifyUserSettings = false
}

local function IsValidUObject(obj)
    if obj == nil then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

local function IsDefaultCDO(obj)
    if not IsValidUObject(obj) then return true end
    local ok, fullName = pcall(function() return obj:GetFullName() end)
    if not ok or not fullName then return false end
    return tostring(fullName):find("Default__", 1, true) ~= nil
end

local function GetObjectIdentity(obj)
    if not IsValidUObject(obj) then return nil end
    local okAddr, addr = pcall(function() return obj:GetAddress() end)
    if okAddr and addr ~= nil then return addr end
    local okName, name = pcall(function() return obj:GetFullName() end)
    if okName and name ~= nil then return tostring(name) end
    return tostring(obj)
end

local function FindLiveInstance(className)
    if type(FindAllOf) == "function" then
        local ok, all = pcall(FindAllOf, className)
        if ok and all then
            for _, inst in ipairs(all) do
                if IsValidUObject(inst) and not IsDefaultCDO(inst) then
                    return inst
                end
            end
        end
    end
    if type(FindFirstOf) == "function" then
        local ok, first = pcall(FindFirstOf, className)
        if ok and IsValidUObject(first) and not IsDefaultCDO(first) then
            return first
        end
    end
    return nil
end

local function ValidateMapKeySignature()
    if type(StaticFindObject) ~= "function" then return true end
    local ok, fn = pcall(StaticFindObject, "/Script/EnhancedInput.InputMappingContext:MapKey")
    if not ok or not IsValidUObject(fn) then
        -- Allow direct attempt if reflection path is unavailable in mock/runtime
        return true
    end
    if type(fn.ForEachProperty) ~= "function" then
        return true
    end
    local names = {}
    local okIter = pcall(function()
        fn:ForEachProperty(function(p)
            local okN, n = pcall(function() return p:GetFName():ToString() end)
            if okN and n then
                names[#names + 1] = tostring(n)
            end
        end)
    end)
    if not okIter or #names < 2 then
        return true
    end
    return (names[1] == "Action" and names[2] == "ToKey")
end

local function ProtectFromGC(obj)
    if not IsValidUObject(obj) then return end
    local rooted = false
    if type(obj.AddToRoot) == "function" then
        rooted = pcall(function() obj:AddToRoot() end)
    end
    if not rooted and type(obj.SetFlags) == "function" and type(EObjectFlags) == "table" and EObjectFlags.RF_Standalone then
        pcall(function() obj:SetFlags(EObjectFlags.RF_Standalone) end)
    end
end

local function ConfigureBlockerObjects(imc, ia)
    ProtectFromGC(imc)
    ProtectFromGC(ia)
    pcall(function() ia.bConsumeInput = true end)
    pcall(function() ia.bConsumesActionAndAxisMappings = true end)
    pcall(function() ia.bReserveAllMappings = false end)
    pcall(function() ia.ValueType = 0 end)                 -- EInputActionValueType::Boolean
    pcall(function() imc.InputModeFilterOptions = 2 end)   -- EMappingContextInputModeFilterOptions::DoNotFilter
    pcall(function() imc.RegistrationTrackingMode = 0 end) -- EMappingContextRegistrationTrackingMode::Untracked
end

local function EnsureBlockerObjects(state, logFn, debugLogFn)
    if IsValidUObject(state._QuickCastIMC) and IsValidUObject(state._QuickCastIA) then
        return state._QuickCastIMC, state._QuickCastIA
    end

    -- Clear stale cached state when rebuilding (e.g. after world / level transition)
    state._QuickCastIMC = nil
    state._QuickCastIA = nil
    state._QuickCastBlockerSig = nil
    state._QuickCastInputBlocked = false
    state._QuickCastLastInputModeId = nil

    if state._QuickCastBlockerBroken then
        return nil, nil
    end

    -- Primary path: construct UInputMappingContext + UInputAction natively on GameInstance via StaticConstructObject
    if type(StaticConstructObject) == "function" and type(StaticFindObject) == "function" then
        if not ValidateMapKeySignature() then
            state._QuickCastBlockerBroken = "MapKey signature mismatch"
            if logFn then
                logFn("[WARN] Quick-Cast input blocker disabled: EnhancedInput MapKey signature mismatch")
            end
            return nil, nil
        end

        local imcClass, iaClass = nil, nil
        pcall(function()
            imcClass = StaticFindObject("/Script/EnhancedInput.InputMappingContext")
            iaClass  = StaticFindObject("/Script/EnhancedInput.InputAction")
        end)
        local outer = FindLiveInstance("GameInstance")
        if IsValidUObject(imcClass) and IsValidUObject(iaClass) and IsValidUObject(outer) then
            local imc, ia       = nil, nil
            local okImc, errImc = pcall(function() imc = StaticConstructObject(imcClass, outer) end)
            local okIa, errIa   = pcall(function() ia = StaticConstructObject(iaClass, outer) end)
            if okImc and okIa and IsValidUObject(imc) and IsValidUObject(ia) then
                ConfigureBlockerObjects(imc, ia)
                state._QuickCastIMC = imc
                state._QuickCastIA = ia
                state._QuickCastBlockerSource = "StaticConstructObject"
                if debugLogFn then
                    debugLogFn("Constructed EnhancedInput Quick-Cast blocker IMC & IA dynamically on GameInstance")
                end
                return imc, ia
            elseif not state._LoggedQuickCastBuildError then
                state._LoggedQuickCastBuildError = true
                if logFn then
                    logFn(string.format("[WARN] Quick-Cast blocker StaticConstructObject failed (imc=%s, ia=%s)",
                        tostring(errImc or okImc), tostring(errIa or okIa)))
                end
            end
        end
    end

    -- Secondary fallback: already-loaded pak assets if present
    local imc, ia = nil, nil
    if type(StaticFindObject) == "function" then
        pcall(function()
            imc = StaticFindObject("/Game/Mods/ArcaneWilds/IMC_ArcaneWildsQuickCastBlock.IMC_ArcaneWildsQuickCastBlock")
            ia  = StaticFindObject("/Game/Mods/ArcaneWilds/IA_ArcaneWildsKeyBlocker.IA_ArcaneWildsKeyBlocker")
        end)
    end
    if IsValidUObject(imc) and IsValidUObject(ia) then
        ConfigureBlockerObjects(imc, ia)
        state._QuickCastIMC = imc
        state._QuickCastIA = ia
        state._QuickCastBlockerSource = "PakAsset"
        if debugLogFn then
            debugLogFn("Loaded EnhancedInput Quick-Cast blocker IMC & IA from existing assets")
        end
        return imc, ia
    end

    return nil, nil
end

local function FindLiveEnhancedInputSubsystem(state)
    if state and IsValidUObject(state._QuickCastSub) and not IsDefaultCDO(state._QuickCastSub) then
        return state._QuickCastSub
    end
    local sub = FindLiveInstance("EnhancedInputLocalPlayerSubsystem")
    if IsValidUObject(sub) then
        if state then state._QuickCastSub = sub end
        return sub
    end
    if state then state._QuickCastSub = nil end
    return nil
end

local function ExtractKeyNameString(keyObj)
    if keyObj == nil then return "" end
    if type(keyObj) == "string" then
        return (keyObj:gsub("^%s*(.-)%s*$", "%1"))
    end
    local nameStr = ""
    pcall(function()
        local kn = keyObj.KeyName
        if kn ~= nil then
            if type(kn) == "string" then
                nameStr = kn
            elseif type(kn.ToString) == "function" then
                nameStr = kn:ToString()
            else
                nameStr = tostring(kn)
            end
        elseif type(keyObj.ToString) == "function" then
            nameStr = keyObj:ToString()
        end
    end)
    nameStr = tostring(nameStr or ""):gsub("^%s*(.-)%s*$", "%1")
    if nameStr == "None" then return "" end
    return nameStr
end

local function CopyKeyList(keys)
    local out = {}
    if type(keys) == "table" then
        for _, k in ipairs(keys) do
            if type(k) == "string" and k ~= "" then
                out[#out + 1] = k
            end
        end
    end
    return out
end

function InputBlocker.ResolveActionKeys(state, actionPath, fallbackKeys)
    local resolved = {}
    local seen = {}
    local function addKey(rawKey)
        local k = ExtractKeyNameString(rawKey)
        if k ~= "" and not seen[k] then
            seen[k] = true
            resolved[#resolved + 1] = k
        end
    end

    if type(actionPath) == "string" and actionPath ~= "" and type(StaticFindObject) == "function" then
        local ia = nil
        if state and type(state._ResolvedInputActions) == "table" then
            local cached = state._ResolvedInputActions[actionPath]
            if IsValidUObject(cached) then
                ia = cached
            end
        end
        if not ia then
            pcall(function() ia = StaticFindObject(actionPath) end)
            if IsValidUObject(ia) and state then
                state._ResolvedInputActions = state._ResolvedInputActions or {}
                state._ResolvedInputActions[actionPath] = ia
            end
        end

        local sub = FindLiveEnhancedInputSubsystem(state)
        if IsValidUObject(ia) and IsValidUObject(sub) then
            local okQuery, keysArr = pcall(function()
                return sub:QueryKeysMappedToAction(ia)
            end)
            if okQuery and keysArr ~= nil then
                if type(keysArr.ForEach) == "function" then
                    pcall(function()
                        keysArr:ForEach(function(_, elemWrapper)
                            local elem = elemWrapper
                            pcall(function()
                                if type(elemWrapper.get) == "function" then
                                    elem = elemWrapper:get()
                                end
                            end)
                            addKey(elem)
                        end)
                    end)
                elseif type(keysArr) == "table" then
                    for _, elem in ipairs(keysArr) do
                        addKey(elem)
                    end
                end
            end
        end
    end

    if #resolved > 0 then
        return resolved
    end
    return CopyKeyList(fallbackKeys)
end

function InputBlocker.GetPrimaryActionKeys(state)
    return InputBlocker.ResolveActionKeys(state, InputBlocker.PRIMARY_ACTION_PATH, InputBlocker.DEFAULT_PRIMARY_KEYS)
end

function InputBlocker.GetSecondaryActionKeys(state)
    local raw = InputBlocker.ResolveActionKeys(state, InputBlocker.SECONDARY_ACTION_PATH, InputBlocker
        .DEFAULT_SECONDARY_KEYS)
    local primaryKeys = {}
    for _, pk in ipairs(InputBlocker.GetPrimaryActionKeys(state)) do
        primaryKeys[pk] = true
    end
    local filtered = {}
    for _, k in ipairs(raw) do
        -- Never treat whichever keys are currently bound to Primary Attack as a SECONDARY quick-cast modifier
        if not primaryKeys[k] then
            filtered[#filtered + 1] = k
        end
    end
    if #filtered > 0 then
        return filtered
    end
    return CopyKeyList(InputBlocker.DEFAULT_SECONDARY_KEYS)
end

-- Shared actions: one name usable in quick-cast key lists / modifiers that expands to keyboard + controller keys.
-- Keys can vary based on the active RSDragonwilds controller control schema (queried via EnhancedInput where available).
InputBlocker.DEFAULT_BLOCK_KEYS = { "RightMouseButton", "Gamepad_LeftTrigger" }
InputBlocker.DEFAULT_RUN_KEYS = { "LeftShift", "RightShift", "Gamepad_LeftThumbstick" }

function InputBlocker.GetBlockActionKeys(state)
    return CopyKeyList(InputBlocker.DEFAULT_BLOCK_KEYS)
end

local SHARED_ACTION_ALIASES = {
    BLOCK = "BLOCK",
    SECONDARY = "SECONDARY",
    SECONDARYACTION = "SECONDARY",
    SECONDARY_ACTION = "SECONDARY",
    SPECIAL = "SECONDARY",
    SPECIALACTION = "SECONDARY",
    SPECIAL_ACTION = "SECONDARY",
    RUN = "RUN",
    SPRINT = "RUN",
}

-- Returns the canonical shared action name for a token (or nil if not a shared action).
function InputBlocker.GetSharedActionName(token)
    return SHARED_ACTION_ALIASES[tostring(token or ""):gsub("^%s*(.-)%s*$", "%1"):upper()]
end

-- Returns the resolved key list for a shared action token, or nil if the token is not a shared action.
function InputBlocker.ResolveSharedAction(state, token)
    local name = InputBlocker.GetSharedActionName(token)
    if name == "BLOCK" then
        return InputBlocker.GetBlockActionKeys(state)
    elseif name == "SECONDARY" then
        return InputBlocker.GetSecondaryActionKeys(state)
    elseif name == "RUN" then
        return CopyKeyList(InputBlocker.DEFAULT_RUN_KEYS)
    end
    return nil
end

local function AddModifierExclusionKeys(config, modName, normalizeKeyFn, excluded, state)
    local m = tostring(modName or "NONE"):upper()
    if m == "BLOCK" or m == "RMB" or m == "MODIFIER" then
        local mk = tostring(config and config.ModifierKey or "RMB"):upper()
        if mk == "RMB" or mk == "BLOCK" or mk == "RIGHTMOUSE" then
            for _, bk in ipairs(InputBlocker.GetBlockActionKeys(state)) do
                excluded[bk] = true
            end
        elseif mk == "SHIFT" then
            excluded["LeftShift"] = true
            excluded["RightShift"] = true
        elseif mk == "ALT" then
            excluded["LeftAlt"] = true
            excluded["RightAlt"] = true
        elseif mk == "CTRL" or mk == "CONTROL" then
            excluded["LeftControl"] = true
            excluded["RightControl"] = true
        elseif mk == "MOUSE4" then
            excluded["ThumbMouseButton"] = true
        elseif mk == "MOUSE5" then
            excluded["ThumbMouseButton2"] = true
        elseif mk == "MMB" or mk == "MB3" then
            excluded["MiddleMouseButton"] = true
        elseif InputBlocker.GetSharedActionName(mk) then
            for _, sk in ipairs(InputBlocker.ResolveSharedAction(state, mk)) do
                excluded[sk] = true
            end
        else
            local normMk = normalizeKeyFn and normalizeKeyFn(mk) or mk
            if normMk ~= "" then excluded[normMk] = true end
        end
    elseif InputBlocker.GetSharedActionName(m) then
        for _, sk in ipairs(InputBlocker.ResolveSharedAction(state, m)) do
            excluded[sk] = true
        end
    elseif m == "SHIFT" then
        excluded["LeftShift"] = true
        excluded["RightShift"] = true
    elseif m == "ALT" then
        excluded["LeftAlt"] = true
        excluded["RightAlt"] = true
    elseif m == "CTRL" or m == "CONTROL" then
        excluded["LeftControl"] = true
        excluded["RightControl"] = true
    elseif m ~= "NONE" and m ~= "" then
        local norm = normalizeKeyFn and normalizeKeyFn(m) or m
        if norm ~= "" then excluded[norm] = true end
    end
end

local function MatchesWeaponPattern(weaponNameLower, rawPattern)
    if type(rawPattern) ~= "string" then return false end
    local pat = rawPattern:gsub("^%s*(.-)%s*$", "%1"):lower()
    if pat == "" then return false end
    local luaPat = "^" .. pat:gsub("([%(%)%.%%%+%-%?%[%]%^%$])", "%%%1"):gsub("%*", ".*") .. "$"
    return weaponNameLower:match(luaPat) ~= nil
end

function InputBlocker.IsWeaponIgnored(config, state)
    local w = state and state.LastKnownWeaponName
    if type(w) ~= "string" or w == "" then return false end
    local lower = w:lower()

    for _, pat in ipairs(InputBlocker.DEFAULT_IGNORED_WEAPON_PATTERNS) do
        if MatchesWeaponPattern(lower, pat) then
            return true
        end
    end

    local custom = config and config.QuickCastIgnoredWeaponPatterns
    if type(custom) == "table" then
        for _, pat in ipairs(custom) do
            if MatchesWeaponPattern(lower, pat) then
                return true
            end
        end
    elseif type(custom) == "string" and custom ~= "" then
        for tok in custom:gmatch("[^,|;]+") do
            if MatchesWeaponPattern(lower, tok) then
                return true
            end
        end
    end

    return false
end

function InputBlocker.CollectActiveSuppressedKeys(config, pc, bindings, parseKeyListFn, isModifierSatisfiedFn,
                                                  normalizeKeyFn, state)
    if not config or config.Enabled == false or config.EnableQuickCastHotkeys == false or config.QuickCastSuppressGameActions == false then
        return {}
    end
    if not pc or not IsValidUObject(pc) or not bindings or #bindings == 0 then
        return {}
    end
    if InputBlocker.IsWeaponIgnored(config, state) then
        return {}
    end

    local activeKeys = {}
    local seen = {}
    local excludedModKeys = {}

    -- First collect all active modifier keys so we never suppress the modifier key itself
    for _, binding in ipairs(bindings) do
        local modsToCheck = { tostring(binding.modifier or "NONE"):upper() }
        if binding.controllerModifier and binding.controllerModifier ~= "" then
            table.insert(modsToCheck, tostring(binding.controllerModifier):upper())
        end
        for _, m in ipairs(modsToCheck) do
            local effMod = m
            if config.QuickCastRequireModifier == false and (effMod == "BLOCK" or effMod == "RMB" or effMod == "MODIFIER") then
                effMod = "NONE"
            end
            if effMod ~= "NONE" and effMod ~= "" and isModifierSatisfiedFn(pc, effMod) then
                AddModifierExclusionKeys(config, effMod, normalizeKeyFn, excludedModKeys, state)
            end
        end
    end

    -- Primary and Secondary attack keys (including dynamically resolved keys for the active controller control schema)
    -- must never be intercepted unless the user is actively holding Block.
    local primaryOrSecondaryAttackKeys = {
        LeftMouseButton = true,
        Gamepad_RightTrigger = true,
        MiddleMouseButton = true,
        Gamepad_RightShoulder = true,
        Gamepad_LeftShoulder = true,
    }
    for _, pk in ipairs(InputBlocker.GetPrimaryActionKeys(state)) do
        primaryOrSecondaryAttackKeys[pk] = true
    end
    for _, sk in ipairs(InputBlocker.GetSecondaryActionKeys(state)) do
        primaryOrSecondaryAttackKeys[sk] = true
    end
    local isBlocking = isModifierSatisfiedFn(pc, "BLOCK") == true
    local hasMagicWeapon = not (state and state.HasMagicWeaponEquipped == false)

    for _, binding in ipairs(bindings) do
        local targetStr = tostring(binding.target or ""):gsub("^%s*(.-)%s*$", "%1")
        if targetStr ~= "" then
            local baseMod = tostring(binding.modifier or "NONE"):upper()
            local ctrlMod = (binding.controllerModifier and binding.controllerModifier ~= "")
                and tostring(binding.controllerModifier):upper() or nil
            for _, k in ipairs(parseKeyListFn(binding.keysRaw)) do
                if k ~= "" and not excludedModKeys[k] and not seen[k] then
                    local effMod = (ctrlMod and k:sub(1, 8) == "Gamepad_") and ctrlMod or baseMod
                    if config.QuickCastRequireModifier == false and (effMod == "BLOCK" or effMod == "RMB" or effMod == "MODIFIER") then
                        effMod = "NONE"
                    end
                    local isSecondaryMod = (InputBlocker.GetSharedActionName(effMod) == "SECONDARY")
                    -- Never intercept primary/secondary attack keys unless actively holding Block,
                    -- and never activate SECONDARY-modifier suppression when not holding a magic weapon (e.g. melee weapons).
                    if primaryOrSecondaryAttackKeys[k] and not isBlocking then
                        -- allow normal primary/secondary attack through
                    elseif isSecondaryMod and not hasMagicWeapon then
                        -- allow normal melee secondary/special attacks without rebuilding EnhancedInput contexts
                    elseif effMod ~= "NONE" and effMod ~= "" and isModifierSatisfiedFn(pc, effMod) then
                        seen[k] = true
                        table.insert(activeKeys, k)
                    end
                end
            end
        end
    end

    return activeKeys
end

local function MapKeyIntoContext(imc, ia, keyName)
    local ok, err = pcall(function()
        imc:MapKey(ia, { KeyName = FName(keyName) })
    end)
    if ok then
        return true, nil
    end

    -- Fallback to cooked Blueprint helper if present
    local bridgeCDO = nil
    if type(StaticFindObject) == "function" then
        pcall(function()
            bridgeCDO = StaticFindObject("/Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C")
        end)
    end
    if IsValidUObject(bridgeCDO) then
        local okB, errB = pcall(function()
            bridgeCDO:MapKeySafe(imc, ia, { KeyName = FName(keyName) })
        end)
        if okB then
            return true, nil
        end
        return false, errB or err
    end
    return false, err
end

local function SyncContextKeyMappings(state, imc, ia, keys, logFn, debugLogFn)
    local sig = table.concat(keys, ",")
    if state._QuickCastBlockerSig == sig then
        return true, false
    end

    local okUnmap, errUnmap = pcall(function()
        imc:UnmapAll()
    end)
    if not okUnmap then
        if not state._LoggedQuickCastMapError and logFn then
            state._LoggedQuickCastMapError = true
            logFn("[WARN] Quick-Cast blocker UnmapAll failed: " .. tostring(errUnmap))
        end
        return false, false
    end

    local mappedCount = 0
    local firstErr = nil
    for _, k in ipairs(keys) do
        local okMap, errMap = MapKeyIntoContext(imc, ia, k)
        if okMap then
            mappedCount = mappedCount + 1
        elseif not firstErr then
            firstErr = tostring(k) .. ": " .. tostring(errMap)
        end
    end

    if mappedCount == 0 and #keys > 0 then
        if not state._LoggedQuickCastMapError and logFn then
            state._LoggedQuickCastMapError = true
            logFn("[WARN] Quick-Cast blocker failed to map any keys (" .. tostring(firstErr) .. ")")
        end
        return false, false
    end

    state._QuickCastBlockerSig = sig
    state._LoggedQuickCastMapError = false
    if debugLogFn then
        debugLogFn(string.format("Synced Quick-Cast blocker keys (%d): %s", mappedCount, sig))
    end
    return true, true
end

local function CallAddMappingContext(sub, imc)
    local ok, err = pcall(function()
        sub:AddMappingContext(imc, BLOCKER_PRIORITY, ADD_CONTEXT_OPTS)
    end)
    if ok then return true, nil end
    local okFallback, errFallback = pcall(function()
        sub:AddMappingContext(imc, BLOCKER_PRIORITY, {})
    end)
    if okFallback then return true, nil end
    return false, tostring(err) .. " | fallback: " .. tostring(errFallback)
end

local function CallRemoveMappingContext(sub, imc)
    local ok, err = pcall(function()
        sub:RemoveMappingContext(imc, REMOVE_CONTEXT_OPTS)
    end)
    if ok then return true, nil end
    local okFallback, errFallback = pcall(function()
        sub:RemoveMappingContext(imc, {})
    end)
    if okFallback then return true, nil end
    return false, tostring(err) .. " | fallback: " .. tostring(errFallback)
end

local function IsBlockerStillRegisteredOnSubsystem(sub, imc)
    if not IsValidUObject(sub) or not IsValidUObject(imc) then
        return false
    end
    local ok, hasCtx = pcall(function()
        local outPrio = {}
        return sub:HasMappingContext(imc, outPrio)
    end)
    if ok and type(hasCtx) == "boolean" then
        return hasCtx
    end
    -- If HasMappingContext is unavailable or signature differs, assume registered and rely on input-mode tracking
    return true
end

local function GetCurrentInputModeIdentity(pc)
    if not IsValidUObject(pc) then return nil end
    local mode = nil
    pcall(function() mode = pc.CurrentInputMode end)
    return GetObjectIdentity(mode)
end

function InputBlocker.Clear(state, logFn, debugLogFn)
    if not state then return end
    local wasBlocked = (state._QuickCastInputBlocked == true)
    state._QuickCastInputBlocked = false
    state._QuickCastLastInputModeId = nil

    if not wasBlocked then return end

    local imc = state._QuickCastIMC
    local sub = FindLiveEnhancedInputSubsystem(state)
    if IsValidUObject(sub) and IsValidUObject(imc) then
        local ok, err = CallRemoveMappingContext(sub, imc)
        if ok then
            if debugLogFn then
                debugLogFn("Quick-Cast input blocker OFF (game hotbar & menu shortcuts restored)")
            end
        else
            state._QuickCastSub = nil
            if logFn then
                logFn("[WARN] Quick-Cast blocker RemoveMappingContext failed: " .. tostring(err))
            end
        end
    end
end

function InputBlocker.Sync(config, state, pc, bindings, parseKeyListFn, isModifierSatisfiedFn, normalizeKeyFn, logFn,
                           debugLogFn)
    local keys = InputBlocker.CollectActiveSuppressedKeys(
        config, pc, bindings, parseKeyListFn, isModifierSatisfiedFn, normalizeKeyFn, state)

    if #keys == 0 then
        InputBlocker.Clear(state, logFn, debugLogFn)
        return false
    end

    local imc, ia = EnsureBlockerObjects(state, logFn, debugLogFn)
    if not imc or not ia then
        state._QuickCastInputBlocked = false
        return false
    end

    local sub = FindLiveEnhancedInputSubsystem(state)
    if not sub then
        state._QuickCastInputBlocked = false
        return false
    end

    local mappedOk, keysChanged = SyncContextKeyMappings(state, imc, ia, keys, logFn, debugLogFn)
    if not mappedOk then
        InputBlocker.Clear(state, logFn, debugLogFn)
        return false
    end

    local curInputModeId = GetCurrentInputModeIdentity(pc)
    local modeChanged = (state._QuickCastInputBlocked == true)
        and (curInputModeId ~= nil)
        and (state._QuickCastLastInputModeId ~= curInputModeId)
    local droppedByGame = (state._QuickCastInputBlocked == true)
        and (not IsBlockerStillRegisteredOnSubsystem(sub, imc))

    local needsApply = (state._QuickCastInputBlocked ~= true) or keysChanged or modeChanged or droppedByGame
    if not needsApply then
        return true
    end

    local okAdd, errAdd = CallAddMappingContext(sub, imc)
    if okAdd then
        local wasOff = (state._QuickCastInputBlocked ~= true)
        state._QuickCastInputBlocked = true
        state._QuickCastLastInputModeId = curInputModeId
        state._LoggedQuickCastApplyError = false
        if debugLogFn then
            if wasOff then
                debugLogFn(string.format("Quick-Cast input blocker ON (Priority %d | Keys: %s)",
                    BLOCKER_PRIORITY, tostring(state._QuickCastBlockerSig or "")))
            elseif droppedByGame or modeChanged then
                debugLogFn(string.format(
                    "Quick-Cast input blocker RE-APPLIED after input mode/mapping change (Keys: %s)",
                    tostring(state._QuickCastBlockerSig or "")))
            end
        end
        return true
    else
        state._QuickCastInputBlocked = false
        state._QuickCastSub = nil
        if not state._LoggedQuickCastApplyError and logFn then
            state._LoggedQuickCastApplyError = true
            logFn("[WARN] Quick-Cast blocker AddMappingContext failed: " .. tostring(errAdd))
        end
        return false
    end
end

function InputBlocker.GetDebugStatus(state)
    return string.format("BlockerActive=%s | Source=%s | SubValid=%s | Keys=[%s] | Broken=%s",
        tostring(state and state._QuickCastInputBlocked == true),
        tostring(state and state._QuickCastBlockerSource or "None"),
        tostring(state and IsValidUObject(state._QuickCastSub) or false),
        tostring(state and state._QuickCastBlockerSig or ""),
        tostring(state and state._QuickCastBlockerBroken or "false"))
end

return InputBlocker
