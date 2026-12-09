-- ArcaneWilds
-- Thin Entrypoint & Main Loop Coordinator
-- Modules:
--   config_manager.lua  -> config.txt, spell_names.txt, custom_spells.txt, combo_rules.txt hot-reload & registry
--   spell_scanner.lua   -> DominionSpellData discovery, movement unlock, detected_spells.txt export
--   custom_spells.lua   -> Custom spell definitions (FlamesOfZamorak, StormOfArmadyl, etc.) & VFX/SFX hooks
--   equipment_runes.lua -> Equipped rune/staff/Ancient Magicks detection & inventory rune deduction
--   combat_engine.lua   -> Weighted macro state machine, montage pacing clamps & auto-attack triggering

local MOD_VERSION = "1.4.2"
local MOD_DIR = debug.getinfo(1, "S").source:match("^@?(.*[\\/])Scripts[\\/]") or "ue4ss\\Mods\\ArcaneWilds\\"
local SCRIPTS_DIR = MOD_DIR .. "Scripts\\"

if not package.path:find(SCRIPTS_DIR, 1, true) then
    package.path = SCRIPTS_DIR .. "?.lua;" .. package.path
end

local Paths                = {
    CONFIG_PATH             = MOD_DIR .. "config.txt",
    COMBO_RULES_JSON_PATH   = MOD_DIR .. "combo_rules.json",
    COMBO_RULES_PATH        = MOD_DIR .. "combo_rules.txt",
    SPELL_NAMES_PATH        = MOD_DIR .. "spell_names.txt",
    CUSTOM_SPELLS_JSON_PATH = MOD_DIR .. "custom_spells.json",
    CUSTOM_SPELLS_PATH      = MOD_DIR .. "custom_spells.txt",
    QUICK_CAST_JSON_PATH    = MOD_DIR .. "quick_cast.json",
    QUICK_CAST_PATH         = MOD_DIR .. "quick_cast.txt",
    UTILITY_SPELLS_PATH     = MOD_DIR .. "utility_spells.json",
    DETECTED_PATH           = MOD_DIR .. "detected_spells.txt",
    DETECTED_VFX_PATH       = MOD_DIR .. "detected_vfx.txt",
    DETECTED_CATALOG_PATH   = MOD_DIR .. "detected_catalog.json",
    VFX_NAMES_PATH          = MOD_DIR .. "vfx_names.txt",
    SFX_NAMES_PATH          = MOD_DIR .. "sfx_names.txt"
}

local SpellScanner         = require("spell_scanner")
local CustomSpells         = require("custom_spells")
local UtilitySpells        = require("utility_spells")
local TimelineRunner       = require("timeline_runner")
local ConfigManager        = require("config_manager")
local EquipmentRunes       = require("equipment_runes")
local CombatEngine         = require("combat_engine")
local ProgressionScaling   = require("progression_scaling")
local InputBlocker         = require("input_blocker")
local AssetCatalog         = require("asset_catalog")
local AirMobility          = require("air_mobility")
local SpellDamageScaler    = require("spell_damage_scaler")
local StaminaCost          = require("stamina_cost")

local UserPaths            = ConfigManager.BuildUserPaths(ConfigManager.ResolveUserDir())
Paths.USER_DIR             = UserPaths.USER_DIR
Paths.USER_SPELLS_PATH     = UserPaths.USER_SPELLS_PATH
Paths.USER_COMBOS_PATH     = UserPaths.USER_COMBOS_PATH
Paths.USER_QUICK_CAST_PATH     = UserPaths.USER_QUICK_CAST_PATH
Paths.USER_UTILITY_SPELLS_PATH = UserPaths.USER_UTILITY_SPELLS_PATH
Paths.USER_UTILITY_SPEEDS_PATH = UserPaths.USER_UTILITY_SPEEDS_PATH
Paths.USER_CONFIG_PATH         = UserPaths.USER_CONFIG_PATH

local Config               = ConfigManager.CreateDefaultConfig()

local State                = {
    ModifierHeld = false,
    AnchorElement = nil,
    LastKnownEquippedElement = nil,
    LastKnownWeaponSuffix = "",
    HasMagicWeaponEquipped = false,
    LastKnownWeaponName = nil,
    LastKnownRuneName = nil,
    ActiveMacro = nil,
    StageIndex = 1,
    StepInStage = 1,
    LastObservedChainedSpell = nil,
    LastCastSpellData = nil,
    StepInFlight = false,
    InFlightSpellObj = nil,
    InFlightStartedTime = 0,
    ActiveStageTargetSpeed = 1.0,
    ActiveStageIsAirSmash = false,
    PendingAnchorReturn = false,
    LastAutoAttackTime = 0,
    LastTriggeredSpellTime = 0,
    LastConfigPollTime = 0,
    LastScanTime = 0,
    LastSpellNamesRaw = nil,
    LastCustomSpellsRaw = nil,
    LastComboRulesRaw = nil,
    LastQuickCastRaw = nil,
    LastRulesStatusWritten = "",
    LastQuickCastStatusWritten = "",
    LastDetectedSummaryWritten = "",
    BoundDebugKey = nil,
    BoundEditorKey = nil,
    LastEditorLaunchTime = 0,
    SpellChains = {},
    AllChainsList = {},
    SpellRegistry = {},
    BaseSpellRegistry = {},
    CustomSpellDefs = {},
    DiscoveredLookup = {},
    RuneItemDataCache = {},
    NameMapByCat = {},
    GlobalNameMap = {},
    ParsedMacros = {},
    QuickCastBindings = {},
    ActiveTimelines = {},
    VfxPathLookup = {},
    LastVfxScanTime = 0
}

local function Log(msg)
    print("[ArcaneWilds] " .. tostring(msg) .. "\n")
end

local function DebugLog(msg)
    if Config.DebugMode then
        print("[ArcaneWilds][DEBUG] " .. tostring(msg) .. "\n")
    end
end

local function RefreshVfxCatalog(forceLog)
    local lookup = TimelineRunner.ExportLoadedVfxFile(
        Paths.DETECTED_VFX_PATH,
        forceLog and Log or DebugLog,
        State.VfxPathLookup)
    -- Overlay optional user-defined friendly aliases from vfx_names.txt on top
    TimelineRunner.LoadVfxCatalogFile(Paths.VFX_NAMES_PATH, lookup)
    State.VfxPathLookup = lookup

    -- Export unified detected_catalog.json (Spells, VFX, SFX, Montages) for the Web GUI
    AssetCatalog.ExportCatalogFile(Paths.DETECTED_CATALOG_PATH, {
        modVersion = MOD_VERSION,
        baseSpellRegistry = State.BaseSpellRegistry,
        orderedChains = State.AllChainsList,
        nameMapByCat = State.NameMapByCat,
        globalNameMap = State.GlobalNameMap,
        vfxPathLookup = State.VfxPathLookup,
        vfxNamesPath = Paths.VFX_NAMES_PATH,
        sfxNamesPath = Paths.SFX_NAMES_PATH,
    }, forceLog and Log or DebugLog)
end

local function RefreshSpells()
    local chains, ordered, registry, _, summary = SpellScanner.ScanAndPatchSpells(
        Config, MOD_VERSION, Paths.DETECTED_PATH, State.NameMapByCat, State.GlobalNameMap, Log)
    State.SpellChains = chains
    State.AllChainsList = ordered
    State.BaseSpellRegistry = registry
    CustomSpells.ClearCache()
    ConfigManager.RebuildMergedRegistry(State)
    EquipmentRunes.DiscoverRuneItemAssets(State)
    UtilitySpells.SyncUtilitySpellOverrides(State, State.BaseSpellRegistry, DebugLog)

    local spellsChanged = (summary ~= State.LastDetectedSummaryWritten)
    if spellsChanged then
        State.LastDetectedSummaryWritten = summary
        Config.DetectedSpellsSummary = summary
        ConfigManager.SaveConfigFile(Paths, Config)
    end

    -- Re-resolve both default combo_rules.json and persistent user_combos.json against
    -- the newly discovered spell lookup only when the discovered spell set changed.
    if spellsChanged and State.LastValidComboRulesRaw then
        ConfigManager.LoadComboRulesFile(Paths, Config, State, nil, true, nil)
    end
    if Config.DebugMode and not State._LoggedInitialSpellMap and next(State.SpellRegistry) ~= nil then
        State._LoggedInitialSpellMap = true
        ConfigManager.LogParsedMacrosSpellMapping(Config, State, Log, "Initial Spell Scan -> Direct Spell Asset Mapping")
    end

    -- Export detected_catalog.json once on initial world load (when spells are populated)
    -- instead of every 12 seconds on the Game Thread, preventing 6s+ stalls.
    if State._ExportedVfxOnce ~= true and next(State.BaseSpellRegistry) ~= nil then
        State.LastVfxScanTime = os.clock()
        State._ExportedVfxOnce = true
        RefreshVfxCatalog(true)
    end
end

local function GetPlayerPawnAndComponents()
    local pc = State._CachedPlayerController
    local pcValid = false
    if pc ~= nil then
        local okV, v = pcall(function() return pc:IsValid() end)
        pcValid = (okV and v == true)
    end
    if not pcValid then
        local now = os.clock()
        if (now - (State._LastPcLookupTime or 0)) < 0.50 then
            State._CachedPlayerController = nil
            return nil, nil, nil, nil
        end
        State._LastPcLookupTime = now
        pc = FindFirstOf("DominionPlayerController") or FindFirstOf("PlayerController")
        if not pc or not pc:IsValid() then
            State._CachedPlayerController = nil
            return nil, nil, nil, nil
        end
    end
    local pawn = nil
    pcall(function() pawn = pc.Pawn end)
    if not pawn or not pawn:IsValid() then
        State._CachedPlayerController = nil
        return pc, nil, nil, nil
    end
    State._CachedPlayerController = pc

    local combatMagic = nil
    local actionPerformer = nil
    pcall(function() combatMagic = pawn.PlayerCombatMagicComponent end)
    pcall(function() actionPerformer = pawn.PlayerActionPerformerComponent end)
    return pc, pawn, combatMagic, actionPerformer
end

local function RunDebugInspection()
    if not Config.AllowDebugCommands then return end
    ConfigManager.LoadConfigFile(Paths, Config, State, Log, true)
    RefreshSpells()
    Log(
        "=== DEBUG DUMP (combo_rules.json, custom_spells.json & spell_names.txt reloaded; detected_spells.txt updated) ===")
    local pc, pawn, combatMagic, actionPerformer = GetPlayerPawnAndComponents()
    if pawn and pawn:IsValid() then
        EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, State, DebugLog)
    end
    Log("HasMagicWeapon=" .. tostring(State.HasMagicWeaponEquipped)
        .. " (" .. tostring(State.LastKnownWeaponName or "None") .. ")"
        .. " | EquippedRune=" .. tostring(State.LastKnownRuneName or "None")
        .. " | AnchorCategory=" .. tostring(State.AnchorElement)
        .. " | LastKnownEquipped=" .. tostring(State.LastKnownEquippedElement)
        .. " | LoadedRules=" .. tostring(#State.ParsedMacros))
    ProgressionScaling.LogDebugSummary(Config, State, pc, pawn, Log)
    Log("QuickCastInputBlocker: " .. InputBlocker.GetDebugStatus(State))
    ConfigManager.LogParsedMacrosSpellMapping(Config, State, Log,
        "SHIFT+DebugHotkey: Combo Rules -> Direct Spell Asset Mapping")
    if pawn and pawn:IsValid() then
        local okBuf, inputBuf = pcall(function() return pawn.InputBuffer end)
        local targets = { combatMagic, actionPerformer, okBuf and inputBuf or nil }
        for _, obj in ipairs(targets) do
            if obj and obj:IsValid() then
                Log("Component: " .. SpellScanner.SafeGetName(obj))
            end
        end
        TimelineRunner.InspectPlayerAnimSlotsAndMontages(pawn, Log)
        local airChain = State.SpellChains and State.SpellChains["air"]
        if airChain and airChain.steps then
            if airChain.steps[0] then SpellScanner.DumpSpellModules(airChain.steps[0], "Air_01 (Reference)", Log) end
            if airChain.steps[3] then SpellScanner.DumpSpellModules(airChain.steps[3], "Air_04 (4th Finisher)", Log) end
        end
        RefreshVfxCatalog(true)
    end
end

local CANDIDATE_KEY_NAMES = {
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "BackSlash", "Slash", "Semicolon", "Apostrophe", "LeftBracket", "RightBracket",
    "Period", "Comma", "Minus", "Equals", "Grave", "Insert", "Delete", "Home", "End", "PageUp", "PageDown",
    "NumPadZero", "NumPadOne", "NumPadTwo", "NumPadThree", "NumPadFour",
    "NumPadFive", "NumPadSix", "NumPadSeven", "NumPadEight", "NumPadNine",
    "ThumbMouseButton", "ThumbMouseButton2"
}

local FRIENDLY_KEY_ALIASES = {
    ["\\"] = "BackSlash",
    ["BACKSLASH"] = "BackSlash",
    ["OEM_5"] = "BackSlash",
    ["/"] = "Slash",
    ["FORWARDSLASH"] = "Slash",
    ["`"] = "Grave",
    ["TILDE"] = "Grave",
    ["MOUSE4"] = "ThumbMouseButton",
    ["MB4"] = "ThumbMouseButton",
    ["MOUSE5"] = "ThumbMouseButton2",
    ["MB5"] = "ThumbMouseButton2",
    ["MMB"] = "MiddleMouseButton",
    ["MB3"] = "MiddleMouseButton",
    ["LMB"] = "LeftMouseButton",
    ["RMB"] = "RightMouseButton",
    ["MWHEELUP"] = "MouseScrollUp",
    ["MOUSEWHEELUP"] = "MouseScrollUp",
    ["MWHEELDOWN"] = "MouseScrollDown",
    ["MOUSEWHEELDOWN"] = "MouseScrollDown",
    ["TAB"] = "Tab",
    ["SPACE"] = "SpaceBar",
    ["SPACEBAR"] = "SpaceBar",
    ["ENTER"] = "Enter",
    ["CAPSLOCK"] = "CapsLock",
    ["0"] = "Zero",
    ["1"] = "One",
    ["2"] = "Two",
    ["3"] = "Three",
    ["4"] = "Four",
    ["5"] = "Five",
    ["6"] = "Six",
    ["7"] = "Seven",
    ["8"] = "Eight",
    ["9"] = "Nine",
    ["NUM0"] = "NumPadZero",
    ["NUM1"] = "NumPadOne",
    ["NUM2"] = "NumPadTwo",
    ["NUM3"] = "NumPadThree",
    ["NUM4"] = "NumPadFour",
    ["NUM5"] = "NumPadFive",
    ["NUM6"] = "NumPadSix",
    ["NUM7"] = "NumPadSeven",
    ["NUM8"] = "NumPadEight",
    ["NUM9"] = "NumPadNine",
    ["GP_X"] = "Gamepad_FaceButton_Left",
    ["GAMEPAD_X"] = "Gamepad_FaceButton_Left",
    ["CONTROLLER_X"] = "Gamepad_FaceButton_Left",
    ["GP_Y"] = "Gamepad_FaceButton_Top",
    ["GAMEPAD_Y"] = "Gamepad_FaceButton_Top",
    ["CONTROLLER_Y"] = "Gamepad_FaceButton_Top",
    ["GP_B"] = "Gamepad_FaceButton_Right",
    ["GAMEPAD_B"] = "Gamepad_FaceButton_Right",
    ["CONTROLLER_B"] = "Gamepad_FaceButton_Right",
    ["GP_A"] = "Gamepad_FaceButton_Bottom",
    ["GAMEPAD_A"] = "Gamepad_FaceButton_Bottom",
    ["CONTROLLER_A"] = "Gamepad_FaceButton_Bottom",
    ["GP_LB"] = "Gamepad_LeftShoulder",
    ["GP_RB"] = "Gamepad_RightShoulder",
    ["GP_LT"] = "Gamepad_LeftTrigger",
    ["GP_RT"] = "Gamepad_RightTrigger",
    ["GP_L3"] = "Gamepad_LeftThumbstick",
    ["GP_LS"] = "Gamepad_LeftThumbstick",
    ["GP_LSB"] = "Gamepad_LeftThumbstick",
    ["GP_THUMBSTICK_DOWN"] = "Gamepad_LeftThumbstick",
    ["THUMBSTICK_DOWN"] = "Gamepad_LeftThumbstick",
    ["LEFT_THUMBSTICK"] = "Gamepad_LeftThumbstick",
    ["GP_R3"] = "Gamepad_RightThumbstick",
    ["GP_RS"] = "Gamepad_RightThumbstick",
    ["GP_RSB"] = "Gamepad_RightThumbstick",
    ["RIGHT_THUMBSTICK"] = "Gamepad_RightThumbstick",
    ["SHIFT"] = "LeftShift",
    ["GP_UP"] = "Gamepad_DPad_Up",
    ["DPAD_UP"] = "Gamepad_DPad_Up",
    ["GP_DOWN"] = "Gamepad_DPad_Down",
    ["DPAD_DOWN"] = "Gamepad_DPad_Down",
    ["GP_LEFT"] = "Gamepad_DPad_Left",
    ["DPAD_LEFT"] = "Gamepad_DPad_Left",
    ["GP_RIGHT"] = "Gamepad_DPad_Right",
    ["DPAD_RIGHT"] = "Gamepad_DPad_Right"
}

local function NormalizeKeyName(raw)
    local trimmed = tostring(raw or ""):gsub("^%s*(.-)%s*$", "%1")
    if trimmed == "" then return "" end
    local up = trimmed:upper()
    if FRIENDLY_KEY_ALIASES[up] then
        return FRIENDLY_KEY_ALIASES[up]
    end
    if #trimmed == 1 and trimmed:match("%a") then
        return up
    end
    return trimmed
end

local function ParseKeyList(rawStr)
    local keys = {}
    local seen = {}
    local s = tostring(rawStr or "")
    for token in s:gmatch("[^,|;]+") do
        local trimmed = token:gsub("^%s*(.-)%s*$", "%1")
        local sharedKeys = InputBlocker.ResolveSharedAction(State, trimmed)
        if sharedKeys then
            for _, sk in ipairs(sharedKeys) do
                if sk ~= "" and not seen[sk] then
                    seen[sk] = true
                    table.insert(keys, sk)
                end
            end
        else
            local k = NormalizeKeyName(trimmed)
            if k ~= "" and not seen[k] then
                seen[k] = true
                table.insert(keys, k)
            end
        end
    end
    return keys
end

local function GetQuickCastBindingsList()
    if State.QuickCastBindings and #State.QuickCastBindings > 0 then
        return State.QuickCastBindings
    end
    local fallback = {}
    local defaultMod = (Config.QuickCastRequireModifier ~= false) and "BLOCK" or "NONE"
    for i = 1, 4 do
        local kStr = tostring(Config["QuickCastHotkey" .. i] or ""):gsub("^%s*(.-)%s*$", "%1")
        local spStr = tostring(Config["QuickCastSpell" .. i] or ""):gsub("^%s*(.-)%s*$", "%1")
        if kStr ~= "" and spStr ~= "" then
            table.insert(fallback, {
                modifier = defaultMod,
                keysRaw = kStr,
                target = spStr,
                isCombo = (spStr:find("@", 1, true) ~= nil) or (spStr:find("->", 1, true) ~= nil)
            })
        end
    end
    return fallback
end

local function IsQuickCastModifierSatisfied(pc, modName)
    local m = tostring(modName or "NONE"):upper()
    if m == "NONE" or m == "" then return true end
    if m == "BLOCK" or m == "RMB" or m == "MODIFIER" then
        return State.ModifierHeld == true
    end
    local down = false
    pcall(function()
        if m == "SHIFT" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftShift") }) or
                pc:IsInputKeyDown({ KeyName = FName("RightShift") })
        elseif m == "ALT" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftAlt") }) or
                pc:IsInputKeyDown({ KeyName = FName("RightAlt") })
        elseif m == "CTRL" or m == "CONTROL" then
            down = pc:IsInputKeyDown({ KeyName = FName("LeftControl") }) or
                pc:IsInputKeyDown({ KeyName = FName("RightControl") })
        elseif InputBlocker.GetSharedActionName(m) then
            for _, sk in ipairs(InputBlocker.ResolveSharedAction(State, m)) do
                if pc:IsInputKeyDown({ KeyName = FName(sk) }) then
                    down = true
                    break
                end
            end
        else
            local norm = NormalizeKeyName(m)
            if norm ~= "" then
                down = pc:IsInputKeyDown({ KeyName = FName(norm) })
            end
        end
    end)
    return down
end

local function IsQuickCastModifierSatisfiedForSuppression(pc, modName)
    local m = tostring(modName or "NONE"):upper()
    if m == "NONE" or m == "" then return false end
    if m == "BLOCK" or m == "RMB" or m == "MODIFIER" then
        -- Always require the block/modifier key to be physically held before suppressing game actions
        -- (even if RequireModifierKey=false for combos), so normal attacks / RB / MMB are never blocked while idle.
        return CombatEngine.IsModifierKeyPhysicallyDown(Config, pc)
    end
    return IsQuickCastModifierSatisfied(pc, modName)
end

local function SyncQuickCastInputSuppression(pc)
    if not pc or not pc:IsValid() then
        InputBlocker.Clear(State, Log, DebugLog)
        return false
    end
    return InputBlocker.Sync(
        Config,
        State,
        pc,
        GetQuickCastBindingsList(),
        ParseKeyList,
        IsQuickCastModifierSatisfiedForSuppression,
        NormalizeKeyName,
        Log,
        DebugLog
    )
end

local function ResolveQuickCastEntry(spellName)
    return ConfigManager.ResolveQuickCastEntry(State, spellName)
end

local function GetHoldSpellConfig(entry)
    if not entry or not entry.customDef then return false, nil end
    if entry.customDef.continuous ~= true then return false, nil end
    local holdIv = tonumber(entry.customDef.holdInterval)
    if holdIv == nil then holdIv = 0.35 end
    if holdIv <= 0 then holdIv = nil end
    return true, holdIv
end

local function StopQuickCastHold(pawn, reason)
    if not State.ActiveQuickCastHold then return end
    State.ActiveQuickCastHold = nil
    TimelineRunner.CancelTimelines(State, nil, reason or "hold-released", false)
    TimelineRunner.StopHoldAnimations(State, pawn)
    CustomSpells.StopForcedMontage(State, pawn)
end

local function PollQuickCastHotkeys(now, pc, pawn, combatMagic)
    if Config.EnableQuickCastHotkeys == false then
        StopQuickCastHold(pawn, "quickcast-disabled")
        InputBlocker.Clear(State, Log, DebugLog)
        return false
    end
    if not pc or not pc:IsValid() or not pawn or not pawn:IsValid() then return false end

    local bindings = GetQuickCastBindingsList()
    SyncQuickCastInputSuppression(pc)

    State._QuickCastPrevDown = State._QuickCastPrevDown or {}
    State._QuickCastPendingTap = State._QuickCastPendingTap or {}
    local firedAny = false

    for idx, binding in ipairs(bindings) do
        local keyList = ParseKeyList(binding.keysRaw)
        local targetStr = tostring(binding.target or ""):gsub("^%s*(.-)%s*$", "%1")
        if #keyList > 0 and targetStr ~= "" then
            local anyDown = false
            local triggeredKey = nil
            for _, keyName in ipairs(keyList) do
                local isDown = false
                pcall(function()
                    isDown = pc:IsInputKeyDown({ KeyName = FName(keyName) })
                end)
                if isDown then
                    anyDown = true
                    triggeredKey = keyName
                    break
                end
            end
            local wasDown = State._QuickCastPrevDown[idx] == true
            State._QuickCastPrevDown[idx] = anyDown

            local effMod = binding.modifier
            if triggeredKey and triggeredKey:sub(1, 8) == "Gamepad_" and binding.controllerModifier and binding.controllerModifier ~= "" then
                effMod = binding.controllerModifier
            end
            if Config.QuickCastRequireModifier == false and (effMod == "BLOCK" or effMod == "RMB" or effMod == "MODIFIER") then
                effMod = "NONE"
            end
            local modOk = IsQuickCastModifierSatisfied(pc, effMod)

            -- Scalable Tap-vs-Hold split: when a binding defines `holdTarget`, pressing defers
            -- the tap spell; releasing before `holdThresholdMs` (default 150ms) immediately fires
            -- `target`, while holding >= `holdThresholdMs` fires `holdTarget` instead.
            local holdTargetStr = binding.holdTarget and tostring(binding.holdTarget):gsub("^%s*(.-)%s*$", "%1") or ""
            local hasHoldSplit = holdTargetStr ~= ""
            local shouldFireNow = false
            local splitOverrideTarget = nil
            local pending = State._QuickCastPendingTap[idx]

            if hasHoldSplit then
                if anyDown and not wasDown and modOk and not firedAny then
                    local thrSec = math.max(0.05, math.min(1.0, (tonumber(binding.holdThresholdMs) or 150.0) / 1000.0))
                    State._QuickCastPendingTap[idx] = {
                        pressedAt = now,
                        thresholdSec = thrSec,
                        tapTarget = targetStr,
                        holdTarget = holdTargetStr,
                        effMod = effMod,
                        triggeredKey = triggeredKey,
                    }
                elseif anyDown and wasDown and pending and (now - pending.pressedAt) >= pending.thresholdSec and not firedAny then
                    State._QuickCastPendingTap[idx] = nil
                    shouldFireNow = true
                    splitOverrideTarget = pending.holdTarget
                    effMod = pending.effMod or effMod
                    triggeredKey = pending.triggeredKey or triggeredKey
                elseif not anyDown and wasDown and pending and not firedAny then
                    State._QuickCastPendingTap[idx] = nil
                    shouldFireNow = true
                    splitOverrideTarget = pending.tapTarget
                    effMod = pending.effMod or effMod
                    triggeredKey = pending.triggeredKey or triggeredKey
                end
            else
                State._QuickCastPendingTap[idx] = nil
                shouldFireNow = anyDown and not wasDown and modOk and not firedAny
            end

            if shouldFireNow then
                if (now - (State._LastQuickCastTime or 0)) >= 0.35 then
                    local prefix = (effMod and effMod ~= "NONE") and (effMod .. "+") or ""
                    local RuleParser = require("rule_parser")
                    local effectiveTarget, effectiveIsCombo
                    if splitOverrideTarget then
                        effectiveTarget = splitOverrideTarget
                        effectiveIsCombo = (splitOverrideTarget:find("@", 1, true) ~= nil) or (splitOverrideTarget:find("->", 1, true) ~= nil)
                    else
                        effectiveTarget, effectiveIsCombo = ProgressionScaling.ResolveQuickCastTarget(
                            Config, pc, pawn, State, binding,
                            ConfigManager.ResolveQuickCastEntry,
                            function(ruleText)
                                local rs = ruleText:match(";$") and ruleText or (ruleText .. ";")
                                return RuleParser.ParseWeightedMacros(rs, State.NameMapByCat, State.GlobalNameMap,
                                    State.DiscoveredLookup)
                            end,
                            ConfigManager.ResolveStepEntry)
                    end
                    targetStr = effectiveTarget ~= "" and effectiveTarget or targetStr
                    if effectiveIsCombo then
                        local ruleStr = targetStr:match(";$") and targetStr or (targetStr .. ";")
                        local parsed = RuleParser.ParseWeightedMacros(ruleStr, State.NameMapByCat, State.GlobalNameMap,
                            State.DiscoveredLookup)
                        if parsed and parsed[1] then
                            local st1 = parsed[1].stages[1]
                            local sd1 = st1 and st1.steps[1]
                            local ent1 = sd1 and ConfigManager.ResolveStepEntry(State, st1, sd1)
                            local blockedByInFlight, blockReason = CombatEngine.ShouldBlockForInFlightCast(
                                Config, State, pawn, combatMagic, ent1)
                            if blockedByInFlight then
                                DebugLog(string.format("QuickCast #%d [%s%s] skipped (%s, PreventAbilityCanceling=true)",
                                    idx, prefix, tostring(triggeredKey), tostring(blockReason)))
                            else
                                local macroUnlocked, lockInfo = ProgressionScaling.CheckMacroUnlocked(
                                    Config, pc, pawn, State, parsed[1], ConfigManager.ResolveStepEntry)
                                if not macroUnlocked then
                                    State._LastQuickCastTime = now
                                    ProgressionScaling.NotifySpellLocked(Config, pc, pawn, lockInfo, Log)
                                    firedAny = true
                                elseif not ent1 then
                                    State._LastQuickCastTime = now
                                    Log(string.format("QuickCast #%d [%s%s]: combo '%s' first spell not found in loaded/custom spells",
                                        idx, prefix, tostring(triggeredKey), targetStr))
                                    ProgressionScaling.NotifyQuickCastUnavailable(Config, pc, pawn, targetStr, Log)
                                    firedAny = true
                                else
                                    local hasRunes, runeInfo = EquipmentRunes.HasSufficientRunesForSpellEntry(
                                        Config, State, pawn, ent1, DebugLog)
                                    local hasStamina, staminaInfo = true, nil
                                    if hasRunes then
                                        hasStamina, staminaInfo = StaminaCost.HasSufficientStaminaForSpellEntry(
                                            pawn, ent1, DebugLog)
                                    end
                                    if not hasRunes then
                                        State._LastQuickCastTime = now
                                        ProgressionScaling.NotifyInsufficientRunes(Config, pc, pawn, ent1, runeInfo, Log)
                                        firedAny = true
                                    elseif not hasStamina then
                                        State._LastQuickCastTime = now
                                        ProgressionScaling.NotifyInsufficientStamina(Config, pc, pawn, ent1, staminaInfo, Log)
                                        firedAny = true
                                    else
                                        State._LastQuickCastTime = now
                                        State.ActiveMacro = parsed[1]
                                        State.CastStartedWithMagicWeapon = (State.HasMagicWeaponEquipped == true)
                                        State.StageIndex = 1
                                        State.StepInStage = 1
                                        State.StepInFlight = false
                                        State.InFlightSpellObj = nil
                                        State._LastTriggeredSpellPtr = nil
                                        Log(string.format("QuickCast #%d [%s%s] -> Combo: %s", idx, prefix,
                                            tostring(triggeredKey), targetStr))
                                        CombatEngine.ApplyStageSpeedAndPriming(Config, State, combatMagic, st1, 1, pawn,
                                            DebugLog)
                                        State.LastAutoAttackTime = now
                                        State.LastTriggeredSpellTime = now
                                        State.StepInFlight = true
                                        State.InFlightSpellObj = ent1.spellObj
                                        State.InFlightStartedTime = now
                                        CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, ent1, DebugLog,
                                            combatMagic, true)
                                        firedAny = true
                                    end
                                end
                            end
                        else
                            State._LastQuickCastTime = now
                            Log(string.format("QuickCast #%d [%s%s]: combo '%s' failed to parse", idx, prefix,
                                tostring(triggeredKey), targetStr))
                            ProgressionScaling.NotifyQuickCastUnavailable(Config, pc, pawn, targetStr, Log)
                            firedAny = true
                        end
                    else
                        local entry = ResolveQuickCastEntry(targetStr)
                        if entry then
                            local blockedByInFlight, blockReason = CombatEngine.ShouldBlockForInFlightCast(
                                Config, State, pawn, combatMagic, entry)
                            if blockedByInFlight then
                                DebugLog(string.format(
                                    "QuickCast #%d [%s%s] -> %s skipped (%s, PreventAbilityCanceling=true)",
                                    idx, prefix, tostring(triggeredKey), tostring(entry.shortName or targetStr),
                                    tostring(blockReason)))
                            else
                                local spellUnlocked, lockInfo = ProgressionScaling.CheckSpellUnlocked(Config, pc, pawn,
                                    entry)
                                if not spellUnlocked then
                                    State._LastQuickCastTime = now
                                    ProgressionScaling.NotifySpellLocked(Config, pc, pawn, lockInfo, Log)
                                    firedAny = true
                                else
                                    local hasRunes, runeInfo = EquipmentRunes.HasSufficientRunesForSpellEntry(
                                        Config, State, pawn, entry, DebugLog)
                                    local hasStamina, staminaInfo = true, nil
                                    if hasRunes then
                                        hasStamina, staminaInfo = StaminaCost.HasSufficientStaminaForSpellEntry(
                                            pawn, entry, DebugLog)
                                    end
                                    if not hasRunes then
                                        State._LastQuickCastTime = now
                                        ProgressionScaling.NotifyInsufficientRunes(Config, pc, pawn, entry, runeInfo, Log)
                                        firedAny = true
                                    elseif not hasStamina then
                                        State._LastQuickCastTime = now
                                        ProgressionScaling.NotifyInsufficientStamina(Config, pc, pawn, entry, staminaInfo, Log)
                                        firedAny = true
                                    else
                                        State._LastQuickCastTime = now
                                        State.LastAutoAttackTime = now
                                        State.LastTriggeredSpellTime = now
                                        State._LastTriggeredSpellPtr = nil
                                        State.ActiveMacro = nil
                                        State.PendingAnchorReturn = false
                                        State.StepInFlight = false
                                        State.InFlightSpellObj = nil
                                        Log(string.format("QuickCast #%d [%s%s] -> %s", idx, prefix, tostring(triggeredKey),
                                            tostring(entry.shortName or targetStr)))
                                        CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, entry, DebugLog,
                                            combatMagic, true)
                                        local isHold, holdIv = GetHoldSpellConfig(entry)
                                        if isHold then
                                            State.ActiveQuickCastHold = {
                                                bindingIdx = idx,
                                                entry = entry,
                                                holdInterval = holdIv,
                                                lastRepeatTime = now,
                                                targetStr = targetStr,
                                            }
                                        elseif State.ActiveQuickCastHold then
                                            StopQuickCastHold(pawn, "quickcast-replaced")
                                        end
                                        firedAny = true
                                    end
                                end
                            end
                        else
                            State._LastQuickCastTime = now
                            Log(string.format("QuickCast #%d [%s%s]: spell '%s' not found in loaded/custom spells", idx,
                                prefix, tostring(triggeredKey), targetStr))
                            ProgressionScaling.NotifyQuickCastUnavailable(Config, pc, pawn, targetStr, Log)
                            firedAny = true
                        end
                    end
                end
            elseif State.ActiveQuickCastHold and State.ActiveQuickCastHold.bindingIdx == idx then
                local hold = State.ActiveQuickCastHold
                if not anyDown then
                    StopQuickCastHold(pawn, "hold-released")
                elseif hold.holdInterval and hold.holdInterval > 0 and (now - (hold.lastRepeatTime or 0)) >= hold.holdInterval then
                    local holdEntry = hold.entry
                    local hasRunes, runeInfo = EquipmentRunes.HasSufficientRunesForSpellEntry(
                        Config, State, pawn, holdEntry, DebugLog)
                    local hasStamina, staminaInfo = true, nil
                    if hasRunes then
                        hasStamina, staminaInfo = StaminaCost.HasSufficientStaminaForSpellEntry(
                            pawn, holdEntry, DebugLog)
                    end
                    if not hasRunes then
                        ProgressionScaling.NotifyInsufficientRunes(Config, pc, pawn, holdEntry, runeInfo, Log)
                        StopQuickCastHold(pawn, "hold-insufficient-runes")
                    elseif not hasStamina then
                        ProgressionScaling.NotifyInsufficientStamina(Config, pc, pawn, holdEntry, staminaInfo, Log)
                        StopQuickCastHold(pawn, "hold-insufficient-stamina")
                    else
                        hold.lastRepeatTime = now
                        State._LastQuickCastTime = now
                        State.LastTriggeredSpellTime = now
                        State._IsHoldRepeatCast = true
                        pcall(CombatEngine.TriggerSpellEntryForPlayer, Config, State, pawn, holdEntry, DebugLog,
                            combatMagic, true)
                        State._IsHoldRepeatCast = false
                        firedAny = true
                    end
                end
            end
        else
            State._QuickCastPrevDown[idx] = false
        end
    end

    if State.ActiveQuickCastHold and State.ActiveQuickCastHold.bindingIdx > #bindings then
        StopQuickCastHold(pawn, "binding-removed")
    end

    return firedAny
end

local function PollHotkeyListener(pc)
    if not State.ListeningForDebugHotkey then return end
    if not pc or not pc:IsValid() then return end
    if (os.clock() - (State.ListenerStartedAt or 0)) < 0.25 then return end

    for _, kName in ipairs(CANDIDATE_KEY_NAMES) do
        local pressed = false
        pcall(function()
            pressed = pc:IsInputKeyDown({ KeyName = FName(kName) })
        end)
        if pressed then
            State.ListeningForDebugHotkey = false
            Config.DebugHotkey = kName
            State.BoundDebugKey = nil
            ConfigManager.SaveConfigFile(Paths, Config)
            Log("Captured new DebugHotkey via input listener: [" ..
                kName .. "] (saved to config.txt; press SHIFT + " .. kName .. " for debug dump)")
            return
        end
    end
end

local function StartHotkeyListener()
    if State.ListeningForDebugHotkey then return end
    State.ListeningForDebugHotkey = true
    State.ListenerStartedAt = os.clock()
    Log(
        "Hotkey listener ACTIVE: press any bindable key (e.g. F9, F10, BackSlash, Insert, NumPadOne) to bind DebugHotkey...")
end

local function BindDebugHotkey()
    if not Config.AllowDebugCommands then
        State.ListeningForDebugHotkey = false
        State.BoundDebugKey = nil
        return
    end
    local rawTrim = tostring(Config.DebugHotkey or ""):gsub("^%s*(.-)%s*$", "%1")
    if rawTrim == "" then
        State.ListeningForDebugHotkey = false
        State.BoundDebugKey = nil
        return
    end
    local upper = rawTrim:upper()
    if upper == "LISTEN" or upper == "BIND" or upper == "CAPTURE" or upper == "?" then
        StartHotkeyListener()
        return
    end
    State.ListeningForDebugHotkey = false

    local normalized = NormalizeKeyName(rawTrim)
    if State.BoundDebugKey == normalized then return end
    State.BoundDebugKey = normalized
    State.RegisteredDebugKeys = State.RegisteredDebugKeys or {}

    if not State.RegisteredDebugKeys[normalized] then
        State.RegisteredDebugKeys[normalized] = true
        local boundKey = normalized
        local keyEnum = Key[normalized] or Key[upper] or Key.BackSlash or Key.OEM_5
        pcall(function()
            RegisterKeyBind(keyEnum, { ModifierKey.SHIFT }, function()
                pcall(function()
                    if State.BoundDebugKey ~= boundKey then return end
                    if Config.AllowDebugCommands then
                        ExecuteInGameThread(function() pcall(RunDebugInspection) end)
                    end
                end)
            end)
        end)
    end
    Log("Debug dump hotkey bound to: SHIFT + " ..
        tostring(normalized) .. " (set DebugHotkey=LISTEN in config.txt to rebind interactively)")
end

local function LaunchWebEditor()
    local now = os.clock()
    if (now - (State.LastEditorLaunchTime or 0)) < 3.0 then
        return
    end
    State.LastEditorLaunchTime = now
    local serverPs1 = MOD_DIR .. "editor\\server.ps1"
    local cleanModDir = MOD_DIR:gsub("[\\/]+$", "")
    -- Detach a completely hidden PowerShell process via Start-Process so os.execute() returns
    -- immediately without inheriting stdout/stderr handles or leaving a console window open.
    -- Pass the running game PID via -WatchPid so server.ps1 automatically exits when the game
    -- closes or crashes (preventing Steam from thinking the game is still running).
    local psSafeScript = serverPs1:gsub("'", "''")
    local psSafeModDir = cleanModDir:gsub("'", "''")
    local cmd = string.format(
        'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$g = Get-Process -Name \'RSDragonwilds*\' -ErrorAction SilentlyContinue | Select-Object -First 1; $a = @(\'-NoProfile\', \'-ExecutionPolicy\', \'Bypass\', \'-WindowStyle\', \'Hidden\', \'-File\', \'%s\', \'-ModDir\', \'%s\'); if ($g) { $a += @(\'-WatchPid\', [string]$g.Id) }; Start-Process -WindowStyle Hidden -FilePath \'powershell.exe\' -ArgumentList $a"',
        psSafeScript, psSafeModDir
    )
    Log("Launching Arcane Wilds Spell & Combo Studio (Web GUI)...")
    local function doExec()
        pcall(function()
            os.execute(cmd)
        end)
    end
    if type(ExecuteAsync) == "function" then
        ExecuteAsync(doExec)
    else
        doExec()
    end
end

local function BindWebEditorHotkey()
    local rawTrim = tostring(Config.WebEditorHotkey or "F9"):gsub("^%s*(.-)%s*$", "%1")
    local normalized = NormalizeKeyName(rawTrim)
    if State.BoundEditorKey == normalized then return end
    State.BoundEditorKey = normalized
    State.RegisteredEditorKeys = State.RegisteredEditorKeys or {}

    if not State.RegisteredEditorKeys[normalized] then
        State.RegisteredEditorKeys[normalized] = true
        local boundKey = normalized
        local keyEnum = Key[normalized] or Key[rawTrim:upper()] or Key.F9
        pcall(function()
            RegisterKeyBind(keyEnum, { ModifierKey.SHIFT }, function()
                pcall(function()
                    if State.BoundEditorKey ~= boundKey then return end
                    if Config.EnableWebEditorHotkey ~= false then
                        ExecuteInGameThread(function() pcall(LaunchWebEditor) end)
                    end
                end)
            end)
        end)
    end
    Log("Web Editor hotkey bound to: SHIFT + " .. tostring(normalized))
end

local function UObjectKey(obj)
    if obj == nil then return nil end
    local okAddr, addr = pcall(function() return obj.GetAddress and obj:GetAddress() or nil end)
    if okAddr and addr ~= nil and addr ~= 0 then
        return "addr:" .. tostring(addr)
    end
    local okName, name = pcall(function() return obj.GetFullName and obj:GetFullName() or nil end)
    if okName and type(name) == "string" and name ~= "" then
        return "name:" .. name
    end
    return tostring(obj)
end

local function SameUObject(a, b)
    if a == nil or b == nil then return a == b end
    if a == b then return true end
    local ka = UObjectKey(a)
    local kb = UObjectKey(b)
    return ka ~= nil and ka == kb
end

local function TickAnchorReturn(now, pc, pawn, combatMagic)
    local anchor = EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, State, DebugLog)
    local wantsComboContinue = State.ModifierHeld and
        ((Config.TriggerComboOnModifierHold == true) or CombatEngine.IsPrimaryAttackDown(pc))
    if not anchor or not wantsComboContinue then
        State.PendingAnchorReturn = false
        if not State.ActiveMacro then
            State.StepInFlight = false
            State.InFlightSpellObj = nil
        end
        return
    end
    local anchorChain = State.SpellChains[anchor:lower()]
    local starterName = anchorChain and anchorChain.stepNames and anchorChain.stepNames[0]
    local starterEntry = starterName and State.SpellRegistry[starterName:lower()]

    local curActor = nil
    pcall(function()
        local actor = combatMagic.CurrentAbilityActor or combatMagic.CurrentSpellActor
        if actor and actor:IsValid() then curActor = actor end
    end)

    if not State.StepInFlight then
        if not curActor and (now - (State.LastTriggeredSpellTime or 0)) >= 0.16 then
            local targetEntry = (starterEntry and starterEntry.spellObj and starterEntry.spellObj:IsValid())
                and starterEntry
                or (anchor and State.SpellRegistry[anchor:lower()])
            if targetEntry and targetEntry.spellObj and targetEntry.spellObj:IsValid() then
                if CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, targetEntry, DebugLog, combatMagic) then
                    State.LastTriggeredSpellTime = now
                    State.LastAutoAttackTime = now
                    State.StepInFlight = true
                    State.InFlightSpellObj = targetEntry.spellObj
                    State.InFlightStartedTime = now
                    DebugLog("Casting return-to-anchor spell [" .. tostring(anchor) .. "] before any re-roll")
                end
            else
                State.PendingAnchorReturn = false
                if wantsComboContinue then
                    CombatEngine.RollAndEngageMacroForAnchor(Config, State, pawn, combatMagic, anchor, Log, DebugLog)
                end
            end
        end
    else
        local retElapsed = now - (State.InFlightStartedTime or now)
        local returnCastDone = (curActor == nil) and (retElapsed >= 0.35)
        local returnTimeout = retElapsed >= 3.0
        if returnCastDone or returnTimeout then
            State.StepInFlight = false
            State.InFlightSpellObj = nil
            State.PendingAnchorReturn = false
            CombatEngine.SetLastChainedAbility(combatMagic, nil)
            if wantsComboContinue then
                DebugLog("Anchor return cast finished -> Re-rolling combo strictly from [" .. tostring(anchor) .. "]")
                CombatEngine.RollAndEngageMacroForAnchor(Config, State, pawn, combatMagic, anchor, Log, DebugLog)
            else
                DebugLog("Anchor return cast finished (Attack/Modifier released) -> Staying cleanly on [" ..
                    tostring(anchor) .. "]")
            end
        end
    end
end

local function TickActiveMacro(now, pawn, combatMagic)
    local curActor, curActorData = nil, nil
    pcall(function()
        local actor = combatMagic.CurrentAbilityActor or combatMagic.CurrentSpellActor
        if actor and actor:IsValid() then
            curActor = actor
            if actor.Data and actor.Data:IsValid() then curActorData = actor.Data end
        end
    end)

    local curStage = State.ActiveMacro.stages[State.StageIndex]
    if not curStage then return end

    local expectedDesc = curStage.steps[State.StepInStage] or curStage.steps[1]
    local expectedEntry = ConfigManager.ResolveStepEntry(State, curStage, expectedDesc)

    local curMont = CombatEngine.GetActiveMontageObj(pawn)
    if curMont then
        State.LastActiveMontageObj = curMont
        if not State.LastActiveMontageSeenAt then
            State.LastActiveMontageSeenAt = now
        end
    else
        State.LastActiveMontageSeenAt = nil
    end

    -- If this step's montage is already running from a previous combo (or just finished within AnimRepeatPadSec),
    -- pad the wait time before applying fast rate / triggering so the first hit stays fast and repeat hits pad cleanly.
    -- Never pad while the current step is already in flight or while the player is actively holding primary attack
    -- (padding during hold-attack lets vanilla LMB hijack the cast with Fire_01 / starter spell).
    -- Skip repeat padding for explicit parallel-overlap custom timelines (e.g. rapid-fire StormOfArmadyl).
    local isParallelCustom = expectedEntry and expectedEntry.isCustomSpell and expectedEntry.hasTimeline
        and expectedEntry.timeline and ((expectedEntry.timeline.overlapPolicy or "replace"):lower() == "parallel")
    local padWindow = math.max(0.0, tonumber(Config.AnimRepeatPadSec) or 0.45)
    if not State.StepInFlight and not State.PrimaryAttackHeld and expectedEntry and expectedEntry.montageObj and padWindow > 0 and not isParallelCustom then
        local sameMontRunning = (curMont and SameUObject(curMont, expectedEntry.montageObj))
        local recentSameMont = SameUObject(State.LastActiveMontageObj, expectedEntry.montageObj)
            and ((now - (State.LastActiveMontageSeenAt or now)) < padWindow)
        if (sameMontRunning or recentSameMont) and not State._AppliedPadForCurrentStep then
            State._AppliedPadForCurrentStep = true
            State.AnimPadUntil = math.max(State.AnimPadUntil or 0, now + padWindow)
            DebugLog(string.format("Padding repeat animation [%s] for %.2fs (preventing overlap from previous combo)",
                tostring(expectedEntry.montageName or "Montage"), padWindow))
        end
    end

    if (State.AnimPadUntil or 0) > now then
        return
    end

    local stageSpeed = tonumber(State.ActiveStageTargetSpeed) or 1.0
    if (curActor or (State.StepInFlight and curMont)) and stageSpeed ~= 1.0 then
        if expectedEntry and expectedEntry.isSpecialSpell then
            if Config.AllowFastSpecialCast ~= false and stageSpeed > 1.0 then
                local capRate = math.max(1.0, tonumber(Config.MaxSpecialCastRate) or 1.8)
                local fastSpecRate = math.min(stageSpeed, capRate)
                CombatEngine.ApplyMontageRateToInstance(
                    Config, pawn, expectedEntry.montageObj, fastSpecRate, false)
            end
        else
            CombatEngine.ApplyMontageRateToInstance(
                Config, pawn, expectedEntry and expectedEntry.montageObj,
                stageSpeed, State.ActiveStageIsAirSmash)
        end
    end

    if curActor and not SameUObject(curActor, State._LastCompletedSpellActor)
        and curActorData and expectedEntry and expectedEntry.spellObj and SameUObject(curActorData, expectedEntry.spellObj) then
        State.StepActorSeen = true
        State._StepRetryCount = 0
        if not State.StepInFlight or not SameUObject(State.InFlightSpellObj, curActorData) then
            State.StepInFlight = true
            State.InFlightSpellObj = curActorData
            State.InFlightStartedTime = now
            State.LastCastSpellData = curActorData
        end
    end

    if State.StepInFlight then
        local elapsed = now - (State.InFlightStartedTime or now)
        local isSpecialInFlight = expectedEntry and expectedEntry.isSpecialSpell
        local isSuppressStep = expectedEntry and expectedEntry.suppressBaseSpell
        -- Special spells spawn persistent actors; advance after initial windup.
        -- Timeline-backed suppress-base-spell steps advance on StepAdvanceAt or when the timeline completes.
        local stillPlayingMontage = (CombatEngine.GetActiveMontageObj(pawn) ~= nil)
        local specialCastReady = isSpecialInFlight and (elapsed >= 1.10 or (elapsed >= 0.85 and not stillPlayingMontage))
        local suppressStepReady = false
        local stepSafetyCap = 4.5
        if isSuppressStep then
            if expectedEntry and expectedEntry.hasTimeline then
                local estDur = expectedEntry.timeline and expectedEntry.timeline.estimatedDuration or 1.0
                stepSafetyCap = math.max(4.5, estDur + 2.5)
                suppressStepReady = (elapsed >= 0.12) and
                    (not TimelineRunner.IsSpellTimelineBusy(State, expectedEntry, now))
            else
                suppressStepReady = (elapsed >= 0.65)
            end
        end
        local speedScale = math.max(1.0, stageSpeed)
        local minStepElapsed = math.max(0.05, 0.20 / speedScale)
        local recoveryCancelElapsed = math.max(0.08, 0.28 / speedScale)
        if not isSuppressStep and not isSpecialInFlight and curActor == nil and State.StepActorSeen == false and elapsed >= 0.08 then
            local retries = (State._StepRetryCount or 0) + 1
            if retries <= 6 then
                State._StepRetryCount = retries
                State.StepInFlight = false
                State.InFlightSpellObj = nil
                return
            end
        end
        local normalStepReady = (curActor == nil and ((not stillPlayingMontage and elapsed >= minStepElapsed) or (elapsed >= recoveryCancelElapsed)))
            or (elapsed >= minStepElapsed and curActorData ~= nil and not SameUObject(curActorData, State.InFlightSpellObj))
        local castCompleted = suppressStepReady or (not isSuppressStep and (normalStepReady or specialCastReady))
        local safetyTimeout = elapsed >= stepSafetyCap
        if castCompleted or safetyTimeout then
            if isSpecialInFlight then
                local pauseSec = math.max(0.0, tonumber(Config.PostSpecialPauseSec) or 0.65)
                if pauseSec > 0 then
                    State.SpecialPostPauseUntil = now + pauseSec
                    DebugLog(string.format("Pausing %.2fs after special sequence before next step/cycle", pauseSec))
                end
            end
            State._LastCompletedSpellActor = curActor
            State.StepInFlight = false
            State.StepActorSeen = false
            State._StepRetryCount = 0
            State.InFlightSpellObj = nil
            State._AppliedPadForCurrentStep = false
            CombatEngine.AdvanceLockedMacro(Config, State, pawn, combatMagic, DebugLog)
        end
    else
        local curChained = CombatEngine.GetLastChainedAbility(combatMagic)
        if curChained and curChained:IsValid() and not SameUObject(curChained, State.LastObservedChainedSpell) then
            State.LastObservedChainedSpell = curChained
            local matchesExpected = expectedEntry and expectedEntry.spellObj and SameUObject(curChained, expectedEntry.spellObj)
            if not curActor and matchesExpected then
                State._AppliedPadForCurrentStep = false
                CombatEngine.AdvanceLockedMacro(Config, State, pawn, combatMagic, DebugLog)
            end
        end
    end
end

local function TickAutoAttack(now, pc, pawn, combatMagic)
    local atkDown = CombatEngine.IsPrimaryAttackDown(pc)
    State.PrimaryAttackHeld = atkDown
    local modAutoTrigger = (Config.TriggerComboOnModifierHold == true) and State.ModifierHeld and
        (State.ActiveMacro ~= nil)
    local modAtkTrigger = State.ModifierHeld and atkDown
    local holdAtkTrigger = Config.EnableAutoAttackHold and atkDown and (State.ModifierHeld or Config.AutoAttackAllCombos)
    if not modAutoTrigger and not modAtkTrigger and not holdAtkTrigger then
        return
    end

    -- When holding Block/Modifier and pressing normal Attack, roll & lock the matching combo
    -- immediately from equipped staff/wand + equipped runes (no prior cast needed).
    if State.ModifierHeld and not State.ActiveMacro and not State.PendingAnchorReturn and atkDown then
        if (now - (State._LastIdleComboReRollTime or 0)) >= 0.20 then
            State._LastIdleComboReRollTime = now
            CombatEngine.EngageModifierAndRollMacro(Config, State, pawn, combatMagic, Log, DebugLog)
        end
    end

    local intervalSec = math.max(0.05, (tonumber(Config.AutoAttackIntervalMs) or 65) / 1000.0)
    if (State.SpecialPostPauseUntil or 0) > now or (State.AnimPadUntil or 0) > now then
        return
    end
    if State.StepInFlight or (now - State.LastAutoAttackTime) < intervalSec then
        return
    end

    local isBusy = false
    if combatMagic and combatMagic:IsValid() then
        pcall(function()
            local actor = combatMagic.CurrentAbilityActor or combatMagic.CurrentSpellActor
            if actor and actor:IsValid() then
                isBusy = true
            end
        end)
    end

    if State.ModifierHeld and State.ActiveMacro and (atkDown or Config.TriggerComboOnModifierHold == true) then
        local st = State.ActiveMacro.stages[State.StageIndex]
        local sd = st and (st.steps[State.StepInStage] or st.steps[1])
        local entry = sd and ConfigManager.ResolveStepEntry(State, st, sd)
        if not entry then return end
        local isParallelTimeline = entry.isCustomSpell and entry.hasTimeline and entry.timeline
            and ((entry.timeline.overlapPolicy or "replace"):lower() == "parallel")
        local stageSpeed = math.max(1.0, tonumber(State.ActiveStageTargetSpeed) or 1.0)
        local minTriggerGap = entry.isSpecialSpell and 0.45
            or (isParallelTimeline and 0.12 or math.max(0.05, 0.25 / stageSpeed))
        if (isBusy and not isParallelTimeline)
            or CombatEngine.ShouldBlockForInFlightCast(Config, State, pawn, combatMagic, entry)
            or (now - (State.LastTriggeredSpellTime or 0)) < minTriggerGap then
            return
        end
        if not isBusy then
            local hasTag, canQuery = CombatEngine.HasStuckCastingTag(combatMagic)
            if canQuery and hasTag then
                CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, DebugLog, "combo-step-transition", true)
            end
        end
        if CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, entry, DebugLog, combatMagic) then
            State.LastAutoAttackTime = now
            State.LastTriggeredSpellTime = now
            State.StepInFlight = true
            State.StepActorSeen = false
            State.InFlightSpellObj = entry.spellObj
            State.InFlightStartedTime = now
        end
    elseif holdAtkTrigger and not State.ModifierHeld then
        if isBusy or (now - (State.LastTriggeredSpellTime or 0)) < 0.35 then
            return
        end
        local anchor = EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, State, DebugLog)
        if not anchor then return end
        local anchorKey = anchor:lower()
        local _, mappedSpell = CombatEngine.ResolveClosestElementSpellAndCategory(State, anchor,
            State.LastKnownWeaponSuffix)
        local chain = State.SpellChains and State.SpellChains[anchorKey]
        local stepList = {}
        if chain and chain.stepNames then
            for idx = 0, 3 do
                local sName = chain.stepNames[idx]
                if sName and sName ~= "" then
                    stepList[#stepList + 1] = sName
                end
            end
        end
        local chosenName = nil
        if #stepList > 0 then
            if State._HoldAttackChainAnchor ~= anchorKey or (now - (State._HoldAttackLastTime or 0)) > 2.0 then
                State._HoldAttackChainAnchor = anchorKey
                State._HoldAttackChainStep = 1
            end
            local stepIdx = State._HoldAttackChainStep or 1
            if stepIdx < 1 or stepIdx > #stepList then stepIdx = 1 end
            chosenName = stepList[stepIdx]
        else
            chosenName = mappedSpell
        end
        local chosenEntry = chosenName and State.SpellRegistry[chosenName:lower()]
        if chosenEntry and chosenEntry.spellObj and chosenEntry.spellObj:IsValid() then
            if CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, chosenEntry, DebugLog, combatMagic) then
                State.PendingAnchorReturn = false
                State.LastAutoAttackTime = now
                State.LastTriggeredSpellTime = now
                State._HoldAttackLastTime = now
                if #stepList > 0 then
                    State._HoldAttackChainStep = ((State._HoldAttackChainStep or 1) % #stepList) + 1
                end
                State.StepInFlight = true
                State.InFlightSpellObj = chosenEntry.spellObj
                State.InFlightStartedTime = now
            end
        end
    end
end

-- All UObject access, input polling, spell triggers, montage playback, and timeline ticks run
-- inside a SINGLE serialized Game-Thread tick to prevent UE4SS Lua/UObject concurrency crashes (0xC0000005).
local function RunMainGameThreadTick()
    local now = os.clock()
    if (now - State.LastConfigPollTime) >= 1.5 then
        State.LastConfigPollTime = now
        ConfigManager.LoadConfigFile(Paths, Config, State, Log, false)
        State.Enabled = Config.Enabled
        BindDebugHotkey()
        BindWebEditorHotkey()
        if Config.LaunchWebEditorNow == true then
            Config.LaunchWebEditorNow = false
            ConfigManager.SaveConfigFile(Paths, Config)
            LaunchWebEditor()
        end
    end
    State.Enabled = Config.Enabled

    if not Config.Enabled then
        InputBlocker.Clear(State, Log, DebugLog)
        CustomSpells.ClearAllCrowdControl(DebugLog)
        return
    end

    local pc, pawn, combatMagic = GetPlayerPawnAndComponents()
    if not pc then
        InputBlocker.Clear(State, Log, DebugLog)
        if State._LastPawnIdentity ~= nil or State.StepInFlight or State.ActiveMacro or State.ModCastInFlightSpellObj or State.ModifierHeld then
            CombatEngine.ResetAllState(Config, State, nil, nil, DebugLog, "world-unload")
            State.ModifierHeld = false
            State.PrimaryAttackHeld = false
            State._LastPawnIdentity = nil
            State._WasPlayerDead = false
            State._PrevHasMagicWeaponEquipped = false
            State._ObservedSpellActor = nil
            State._ObservedSpellActorSince = 0
        end
        return
    end
    local isPaused = false
    pcall(function()
        if pc.IsPaused then
            isPaused = (pc:IsPaused() == true)
        end
    end)
    if isPaused then
        InputBlocker.Clear(State, Log, DebugLog)
        return
    end
    PollHotkeyListener(pc)
    if not pawn then
        InputBlocker.Clear(State, Log, DebugLog)
        if State._LastPawnIdentity ~= nil or State.StepInFlight or State.ActiveMacro or State.ModCastInFlightSpellObj or State.ModifierHeld then
            CombatEngine.ResetAllState(Config, State, nil, nil, DebugLog, "pawn-unloaded")
            State.ModifierHeld = false
            State.PrimaryAttackHeld = false
            State._LastPawnIdentity = nil
            State._WasPlayerDead = false
            State._PrevHasMagicWeaponEquipped = false
            State._ObservedSpellActor = nil
            State._ObservedSpellActorSince = 0
        end
        return
    end

    local curPawnId = SpellScanner.SafeGetName(pawn)
    if State._LastPawnIdentity and curPawnId ~= "" and State._LastPawnIdentity ~= curPawnId then
        State._LastPawnIdentity = curPawnId
        State._WasPlayerDead = false
        InputBlocker.Clear(State, Log, DebugLog)
        CombatEngine.RecoverFromDeathOrRespawn(Config, State, combatMagic, pawn, Log, DebugLog, "pawn-changed")
    elseif curPawnId ~= "" and not State._LastPawnIdentity then
        State._LastPawnIdentity = curPawnId
        CombatEngine.ClearStuckCastingLockout(combatMagic, pawn, DebugLog, "world-join")
    end

    -- Detect player death / respawn immediately so ArcaneWilds NEVER triggers abilities or holds
    -- EnhancedInput blocker contexts while the player is dead (prevents stuck CastingTag / Block lockout!).
    local isDead = CombatEngine.IsPlayerDead(pawn)
    if isDead then
        if not State._WasPlayerDead then
            State._WasPlayerDead = true
            InputBlocker.Clear(State, Log, DebugLog)
            AirMobility.Reset(State, pawn)
            CombatEngine.RecoverFromDeathOrRespawn(Config, State, combatMagic, pawn, Log, DebugLog, "player-died")
        else
            InputBlocker.Clear(State, Log, DebugLog)
        end
        return
    elseif State._WasPlayerDead then
        State._WasPlayerDead = false
        InputBlocker.Clear(State, Log, DebugLog)
        CombatEngine.RecoverFromDeathOrRespawn(Config, State, combatMagic, pawn, Log, DebugLog, "player-respawned")
        EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, State, DebugLog)
    end
    if not State._InstalledEquipmentHooks then
        EquipmentRunes.InstallEquipmentSwapHooks(State, combatMagic, Log, DebugLog)
    end
    EquipmentRunes.EnsureEquipmentDelegates(pawn, combatMagic, State, DebugLog)

    local spellScanInterval = (State.BaseSpellRegistry and next(State.BaseSpellRegistry) ~= nil) and 15.0 or 3.0
    if (now - State.LastScanTime) >= spellScanInterval then
        State.LastScanTime = now
        RefreshSpells()
    end

    if not State.ActiveMacro and not State.PendingAnchorReturn then
        EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, State, DebugLog)
    end

    -- Safety guard: auto-recover if the player unequips their magic weapon or if a cast times out
    CombatEngine.EnforceCastingLockoutGuard(Config, State, pawn, combatMagic, now, Log, DebugLog)
    UtilitySpells.ApplySpeedForAllPlayers(Config, State, pawn, now, DebugLog)
    if State._LastAirMobilityPawn ~= pawn then
        State._LastAirMobilityPawn = pawn
        State._AirMobilityWarmupUntil = now + 2.0
    end
    if now >= (State._AirMobilityWarmupUntil or 0) then
        AirMobility.Tick(now, Config, State, pc, pawn, DebugLog, function(spellName)
            local entry = State.SpellRegistry and State.SpellRegistry[tostring(spellName):lower()]
            if not entry then return false end
            return CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, entry, DebugLog, combatMagic) == true
        end, function()
            TimelineRunner.CancelTimelines(State, nil, "hold-released", false)
            TimelineRunner.StopHoldAnimations(State, pawn)
            CustomSpells.StopForcedMontage(State, pawn)
        end)
        TimelineRunner.TickHoldAnimations(State, pawn)
    end

    local modDown = CombatEngine.IsModifierDown(Config, pc)
    State.PrimaryAttackHeld = CombatEngine.IsPrimaryAttackDown(pc)
    if modDown and not State.ModifierHeld then
        State.ModifierHeld = true
        State._AppliedPadForCurrentStep = false
        SyncQuickCastInputSuppression(pc)
        if not CombatEngine.ShouldBlockForInFlightCast(Config, State, pawn, combatMagic, nil) then
            CombatEngine.EngageModifierAndRollMacro(Config, State, pawn, combatMagic, Log, DebugLog)
            if Config.TriggerComboOnModifierHold == true and State.ActiveMacro and pawn and pawn:IsValid() then
                local st1 = State.ActiveMacro.stages[1]
                local sd1 = st1 and (st1.steps[1])
                local ent1 = sd1 and ConfigManager.ResolveStepEntry(State, st1, sd1)
                if ent1 and ((ent1.spellObj and ent1.spellObj:IsValid()) or ent1.suppressBaseSpell) then
                    if CombatEngine.TriggerSpellEntryForPlayer(Config, State, pawn, ent1, DebugLog, combatMagic) then
                        State.LastAutoAttackTime = now
                        State.LastTriggeredSpellTime = now
                        State.StepInFlight = true
                        State.InFlightSpellObj = ent1.spellObj
                        State.InFlightStartedTime = now
                    end
                end
            end
        end
    elseif not modDown and State.ModifierHeld then
        State.ModifierHeld = false
        SyncQuickCastInputSuppression(pc)
        State.StepInFlight = false
        State.InFlightSpellObj = nil
        State.SpecialPostPauseUntil = 0
        State.AnimPadUntil = 0
        State.LastTriggeredSpellTime = 0
        if not TimelineRunner.IsSpellTimelineBusy(State, nil, now) then
            CustomSpells.StopForcedMontage(State, pawn)
        end
        CombatEngine.ReleaseModifierAndRevert(Config, State, pawn, combatMagic, Log, DebugLog)
    end

    if not State.ModifierHeld then
        State.StepInFlight = false
        State.InFlightSpellObj = nil
        State.SpecialPostPauseUntil = 0
        State.AnimPadUntil = 0
        if State.LastForcedMontageObj ~= nil and not State._HoldSurgeActive and not TimelineRunner.IsSpellTimelineBusy(State, nil, now) then
            CustomSpells.StopForcedMontage(State, pawn)
        end
    end

    local quickCastFired = PollQuickCastHotkeys(now, pc, pawn, combatMagic)

    if State.ActiveTimelines and #State.ActiveTimelines > 0 then
        TimelineRunner.Tick(now, Config, State, pawn, combatMagic, CustomSpells, SpellScanner.SafeGetName, DebugLog)
    end
    CustomSpells.TickCrowdControl(now, DebugLog)

    local inPostSpecialPause = (State.SpecialPostPauseUntil or 0) > now
    if not quickCastFired and State.PendingAnchorReturn and not State.ActiveMacro and not inPostSpecialPause and combatMagic and combatMagic:IsValid() then
        TickAnchorReturn(now, pc, pawn, combatMagic)
    end

    if not quickCastFired and State.ModifierHeld and State.ActiveMacro and combatMagic and combatMagic:IsValid() then
        TickActiveMacro(now, pawn, combatMagic)
    end

    CustomSpells.TickProjectileImpactAoE(State, pawn, combatMagic, Config)
    if not quickCastFired then
        TickAutoAttack(now, pc, pawn, combatMagic)
    end

    if combatMagic and combatMagic:IsValid() then
        State._LocalCombatMagic = combatMagic
        if not State._SpellDamageScalerHookInstalled then
            SpellDamageScaler.InstallHooks(State, DebugLog)
            UtilitySpells.InstallHooks(State, DebugLog)
        end
        if not State._VanillaCastDamageHookInstalled then
            CombatEngine.InstallVanillaCastDamageGuardHook(State, DebugLog)
        end
    end
    SpellDamageScaler.ProcessPending(State, now, DebugLog)
    CombatEngine.TickSpellDamageRestoreGuard(State, combatMagic, now, TimelineRunner.IsSpellTimelineBusy(State, nil, now),
        DebugLog)
end

-- Persistent module-level GameThread callback (never creates per-tick closures that UE4SS Lua registry can GC!)
local function RunMainGameThreadTickGuarded()
    local ok, err = pcall(RunMainGameThreadTick)
    State._TickInFlight = false
    if not ok then
        Log("[ERROR] Main tick error: " .. tostring(err))
    end
end

local function OnDeferredSpellRefreshGameThread()
    if not State._LastPawnIdentity then return end
    pcall(RefreshSpells)
end

local function OnDeferredSpellRefreshDelay()
    State._PendingSpellScan = false
    if not State._LastPawnIdentity then return end
    if type(ExecuteInGameThread) == "function" then
        pcall(function() ExecuteInGameThread(OnDeferredSpellRefreshGameThread) end)
    else
        OnDeferredSpellRefreshGameThread()
    end
end

local function OnSpellDataCreated()
    pcall(function()
        -- Never trigger a full GUObjectArray spell scan during game boot / main menu
        -- (before a player pawn exists); RunMainGameThreadTick runs RefreshSpells
        -- automatically as soon as the player enters a world.
        if not State._LastPawnIdentity then return end
        if State._PendingSpellScan then return end
        State._PendingSpellScan = true
        ExecuteWithDelay(400, OnDeferredSpellRefreshDelay)
    end)
end

pcall(NotifyOnNewObject, "/Script/Dominion.ModularAbilityData", OnSpellDataCreated)
pcall(NotifyOnNewObject, "/Script/Dominion.DominionSpellData", OnSpellDataCreated)

ConfigManager.LoadConfigFile(Paths, Config, State, Log, true)
TimelineRunner.LoadVfxCatalogFile(Paths.DETECTED_VFX_PATH, State.VfxPathLookup)
TimelineRunner.LoadVfxCatalogFile(Paths.VFX_NAMES_PATH, State.VfxPathLookup)
EquipmentRunes.InstallEquipmentSwapHooks(State, nil, Log, DebugLog)
BindDebugHotkey()
BindWebEditorHotkey()

-- Single 25ms (~40Hz) scheduler with re-entrancy lock + 5.0s watchdog so slow world-join
-- scans (e.g. BuildCatalog taking 0.5-1.5s) never double-queue ExecuteInGameThread.
LoopAsync(25, function()
    local now = os.clock()
    if State._TickInFlight then
        if (now - (State._TickInFlightAt or 0)) < 5.0 then
            return false
        end
        -- Watchdog recovery: previous ExecuteInGameThread callback was dropped by UE4SS
        State._TickInFlight = false
    end
    State._TickInFlight = true
    State._TickInFlightAt = now
    if type(ExecuteInGameThread) == "function" then
        local ok = pcall(function() ExecuteInGameThread(RunMainGameThreadTickGuarded) end)
        if not ok then State._TickInFlight = false end
    else
        RunMainGameThreadTickGuarded()
    end
    return false
end)

Log("v" .. MOD_VERSION .. " initialized cleanly (modular architecture).")
