-- ArcaneWilds - Configuration, Hot-Reload File I/O & Registry Manager
-- Handles config.txt, spell_names.txt, custom_spells.txt, combo_rules.txt, and merged spell registry.

local RuleParser = require("rule_parser")
local SpellScanner = require("spell_scanner")
local CustomSpells = require("custom_spells")
local Json = require("json")
local SchemaMigrator = require("schema_migrator")

local ConfigManager = {}

local function DefaultDirExists(path)
    if not path or path == "" then return false end
    local ok, _, code = os.rename(path, path)
    if ok then return true end
    -- EACCES (13) on rename-in-place also implies the path exists
    if code == 13 then return true end
    return false
end

-- Resolve persistent user profile directory outside the mod install folder so updates
-- never overwrite or wipe player customizations.
-- Prefers %LOCALAPPDATA%\RSDragonwilds\Saved\Config\ArcaneWilds when the game's
-- Saved\Config directory exists, falling back to %LOCALAPPDATA%\ArcaneWilds otherwise.
function ConfigManager.ResolveUserDir(overrideDir, dirExistsFn)
    local sep = package.config:sub(1, 1)
    local base = overrideDir
    if not base or base == "" then
        base = os.getenv("ARCANE_WILDS_USER_DIR")
    end
    if base and base ~= "" then
        return (base:gsub("[\\/]+$", "")) .. sep
    end
    local localAppData = os.getenv("LOCALAPPDATA") or os.getenv("APPDATA")
    if localAppData and localAppData ~= "" then
        local cleanBase = localAppData:gsub("[\\/]+$", "")
        local gameConfigDir = cleanBase .. sep .. "RSDragonwilds" .. sep .. "Saved" .. sep .. "Config"
        local checkExists = type(dirExistsFn) == "function" and dirExistsFn or DefaultDirExists
        if checkExists(gameConfigDir) then
            return gameConfigDir .. sep .. "ArcaneWilds" .. sep
        end
        return cleanBase .. sep .. "ArcaneWilds" .. sep
    end
    return nil
end

function ConfigManager.BuildUserPaths(userDir)
    if not userDir or userDir == "" then return {} end
    local sep = package.config:sub(1, 1)
    local norm = (userDir:gsub("[\\/]+$", "")) .. sep
    return {
        USER_DIR                 = norm,
        USER_SPELLS_PATH         = norm .. "user_spells.json",
        USER_COMBOS_PATH         = norm .. "user_combos.json",
        USER_QUICK_CAST_PATH     = norm .. "user_quick_cast.json",
        USER_UTILITY_SPELLS_PATH = norm .. "user_utility_spells.json",
        USER_UTILITY_SPEEDS_PATH = norm .. "user_utility_speeds.json",
        USER_CONFIG_PATH         = norm .. "user_config.txt",
    }
end

local DEFAULT_SPELL_NAMES_CONTENT = table.concat({
    "# ArcaneWilds Direct Spell Name -> Asset Map (Hot-Reloaded Automatically on Save!)",
    "# Format: Category.name = DA_Spell_AssetName (one canonical alias per spell)",
    "AncientMagicks.ice_barrage    = HAM_IceBarrage",
    "AncientMagicks.blood_barrage  = HAM_BloodBarrage",
    "AncientMagicks.smoke_barrage  = HAM_SmokeBarrage",
    "AncientMagicks.shadow_barrage = HAM_ShadowBarrage",
    "Water.bolt_1      = DA_Spell_Primary_Water_01",
    "Water.bolt_2      = DA_Spell_Primary_Water_02",
    "Water.waterfall_3 = DA_Spell_Primary_Water_03",
    "Water.tsunami_4   = DA_Spell_Primary_Water_04",
    "Water.secondary   = DA_Spell_Secondary_Water_HOLD",
    "Fire.bolt_1    = DA_Spell_Primary_Fire_01",
    "Fire.bolt_2    = DA_Spell_Primary_Fire_02",
    "Fire.burst_3   = DA_Spell_Primary_Fire_03",
    "Fire.meteor_4  = DA_Spell_Primary_Fire_04",
    "Fire.secondary = DA_Spell_Secondary_Fire_HOLD",
    "Air.bolt_1    = DA_Spell_Primary_Air_01",
    "Air.bolt_2    = DA_Spell_Primary_Air_02",
    "Air.gust_3    = DA_Spell_Primary_Air_03",
    "Air.vortex_4  = DA_Spell_Primary_Air_04",
    "Air.secondary = DA_Spell_Secondary_Air_HOLD",
    "Earth.bolt_1    = DA_Spell_Primary_Earth_01",
    "Earth.bolt_2    = DA_Spell_Primary_Earth_02",
    "Earth.tunnel_3  = DA_Spell_Primary_Earth_03",
    "Earth.blast_4   = DA_Spell_Primary_Earth_04_NEW",
    "Earth.secondary = DA_Spell_Secondary_Earth_HOLD"
}, "\n") .. "\n"

local DEFAULT_COMBO_RULES_JSON_CONTENT = [[{
  "$schema": "./schemas/combo_rules.schema.json",
  "schemaVersion": 1,
  "rules": [
    {
      "name": "Air Full Chain",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Air", "spells": ["bolt_1", "bolt_2", "gust_3", "vortex_4"], "speed": 2.2 }
      ]
    },
    {
      "name": "Water Full Chain",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Water", "spells": ["bolt_1", "bolt_2", "waterfall_3", "tsunami_4"], "speed": 2.2 }
      ]
    },
    {
      "name": "Air Opener -> Air Blast",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Air", "spells": ["bolt_1", "bolt_2"], "speed": 2.0 },
        { "spell": "AirBlast", "speed": 1.6 }
      ]
    },
    {
      "name": "Fire Opener -> Air Finisher",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Fire", "spells": ["bolt_1", "bolt_2"], "speed": 2.2 },
        { "category": "Air", "spells": ["gust_3", "vortex_4"], "speed": 2.2 }
      ]
    },
    {
      "name": "Earth Opener -> Flames of Zamorak",
      "enabled": true,
      "weight": 5,
      "stages": [
        { "category": "Earth", "spells": ["bolt_1", "bolt_2", "tunnel_3"], "speed": 2.0 },
        { "spell": "FlamesOfZamorak", "speed": 2.0 }
      ]
    }
  ]
}
]]

local DEFAULT_CUSTOM_SPELLS_JSON_CONTENT = [[{
  "$schema": "./schemas/custom_spells.schema.json",
  "schemaVersion": 1,
  "spells": {}
}
]]

local DEFAULT_QUICK_CAST_JSON_CONTENT = table.concat({
    '{',
    '  "$schema": "./schemas/user_quick_cast.schema.json",',
    '  "schemaVersion": 1,',
    '  "bindings": [',
    '    { "id": "default.waterfall_tsunami", "enabled": true, "modifier": "BLOCK", "keys": ["1", "GP_X"], "target": "WaterfallTsunami" },',
    '    { "id": "default.storm_of_armadyl", "enabled": true, "modifier": "BLOCK", "keys": ["2", "GP_Y"], "target": "AirBlast", "upgrades": [{ "target": "StormOfArmadyl", "requiredMagicLevel": 77 }] },',
    '    { "id": "default.surge_directional", "enabled": true, "modifier": "BLOCK", "keys": ["3", "GP_B"], "target": "SurgeDirectional" },',
    '    { "id": "default.windstep", "enabled": true, "modifier": "BLOCK", "keys": ["4", "GP_A"], "target": "USD_Windstep" },',
    '    { "id": "default.personal_chest", "enabled": true, "modifier": "BLOCK", "keys": ["5", "GP_UP"], "target": "USD_AccessPersonalChest" },',
    '    { "id": "default.axtral_projection", "enabled": true, "modifier": "BLOCK", "keys": ["6", "GP_RIGHT"], "target": "USD_AxtralProjection" },',
    '    { "id": "default.splinter", "enabled": true, "modifier": "BLOCK", "keys": ["7", "GP_DOWN"], "target": "USD_Splinter" },',
    '    { "id": "default.rocksplosion", "enabled": true, "modifier": "BLOCK", "keys": ["8", "GP_LEFT"], "target": "USD_Rocksplosion" },',
    '    { "id": "default.fireexplosion", "enabled": true, "modifier": "SECONDARY", "keys": ["1", "GP_X"], "target": "explosion" },',
    '    { "id": "default.secondary_air_hold_knockdown", "enabled": true, "modifier": "SECONDARY", "keys": ["2", "GP_Y"], "target": "DA_Spell_Secondary_Air_HOLD" },',
    '    { "id": "default.special_saradomin_strike", "enabled": true, "modifier": "SECONDARY", "keys": ["3", "GP_B"], "target": "SaradominStrike" },',
    '    { "id": "default.special_elemental_cataclysm", "enabled": true, "modifier": "SECONDARY", "keys": ["4", "GP_A"], "target": "ElementalCataclysm" },',
    '    { "id": "default.run_vengeance", "enabled": true, "modifier": "RUN", "keys": ["5", "GP_DOWN"], "target": "USD_Vengeance" },',
    '    { "id": "default.shift_enchant_weapon_fire", "enabled": true, "modifier": "SHIFT", "keys": ["1", "GP_X"], "target": "USD_EnchantWeapon_Fire" },',
    '    { "id": "default.r3_home_teleport", "enabled": true, "modifier": "NONE", "controllerModifier": "GP_R3", "keys": ["GP_Y"], "target": "USD_HomeTeleport" },',
    '    { "id": "default.ctrl_magical_mending", "enabled": true, "modifier": "CTRL", "controllerModifier": "GP_R3", "keys": ["1", "GP_X"], "target": "USD_MagicalMending" },',
    '    { "id": "default.run_rocksplosion", "enabled": true, "modifier": "RUN", "keys": ["4", "GP_A"], "target": "USD_Rocksplosion" },',
    '    { "id": "default.run_axtral_projection", "enabled": true, "modifier": "RUN", "keys": ["1", "GP_X"], "target": "USD_AxtralProjection" },',
    '    { "id": "default.run_splinter", "enabled": true, "modifier": "RUN", "keys": ["2", "GP_Y"], "target": "USD_Splinter" }',
    '  ]',
    '}'
}, "\n") .. "\n"

local DEFAULT_QUICK_CAST_CONTENT = table.concat({
    "# ArcaneWilds Quick-Cast Hotkeys (Hot-Reloaded Automatically on Save!)",
    "# Syntax: [Modifier +] Key1, Key2 = SpellName (or Category@spell:speed -> ...)",
    "# Modifiers: Block (RMB / LT / RB), Run (Shift / L3), Secondary (MMB / RB / RT), Shift, Alt, Ctrl, None",
    "# Controller Aliases: GP_X, GP_Y, GP_B, GP_A, GP_LB, GP_RB, GP_LT, GP_RT, GP_L3, GP_R3, GP_UP/DOWN/LEFT/RIGHT",
    "Block + 1, GP_X = FireBlast",
    "Block + 2, GP_Y = AirBlast",
    "Block + 3, GP_B = SurgeDirectional",
    "Block + 4, GP_A = USD_Windstep"
}, "\n") .. "\n"

local ORDERED_CONFIG_KEYS = {
    "Enabled", "DebugMode", "AllowDebugCommands", "DebugHotkey",
    "EnableWebEditorHotkey", "WebEditorHotkey", "LaunchWebEditorNow",
    "RequireModifierKey", "ModifierKey", "ConsumeRunesOnSwappedCasts", "PreventAbilityCanceling",
    "EnableQuickCastHotkeys", "QuickCastRequireModifier", "QuickCastSuppressGameActions",
    "ActiveQuickCastCount",
    "QuickCastHotkey1", "QuickCastSpell1",
    "QuickCastHotkey2", "QuickCastSpell2",
    "QuickCastHotkey3", "QuickCastSpell3",
    "QuickCastHotkey4", "QuickCastSpell4",
    "TriggerComboOnModifierHold", "EnableAutoAttackHold", "AutoAttackAllCombos", "AutoAttackIntervalMs",
    "DefaultComboCutoff", "BonusSpeedVariancePct",
    "UnlockAir", "UnlockFire", "UnlockWater", "UnlockEarth",
    "UnlockModdedCombat", "UnlockUtilitySpells", "PreventUtilitySpellSlowdown", "KeepGroundSmashAnchored", "EnableFinisherSpeedClamp", "FixAir4thVerticalAim", "MaxFinisherSpeedClamp", "InjectSpecialBarOnSpecials", "SpecialBarInjectAmount", "RequireSpecialEnergyForSpecials", "MinSpecialEnergyCost", "AllowFastSpecialCast", "MaxSpecialCastRate", "PostSpecialPauseSec", "AnimRepeatPadSec",
    "AutoTargetMaxDistance", "AutoTargetConeDeg", "RequireLockOnForChainSpells",
    "EnableStaffDamageScaling", "StaffBaselineTier", "StaffTierStep", "StaffMasterworkBonus", "NoStaffDamageMultiplier", "WandDamageMultiplier",
    "EnforceSpellLevelRequirements", "DefaultCustomSpellRequiredMagicLevel", "NotifyOnLockedSpellCast", "LockedSpellNotifyStyle", "LockedSpellNotifyCooldownSec",
    "EnableMultiJump", "AirJumpScaleWithAgility", "AirJumpBaseCount", "AirJumpAgilityLevelsPerJump", "AirJumpMaxCount", "EnableAirSurge", "AirSurgeSpell", "AirSurgeAirOnly", "AirSurgeScaleWithAgility", "AirSurgeBaseCharges", "AirSurgeAgilityLevelsPerCharge", "AirSurgeMaxCharges", "EnableHoldAirSurge", "AirSurgeHoldSpell", "AirSurgeKey", "AirSurgeCooldown",
    "MaxMoveSpeed", "ActiveComboRulesCount", "DetectedSpellsSummary"
}

function ConfigManager.Trim(s)
    if not s then return "" end
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

function ConfigManager.ParseBool(v, defaultVal)
    if v == nil then return defaultVal end
    local l = ConfigManager.Trim(tostring(v)):lower()
    if l == "true" or l == "1" or l == "yes" or l == "on" then return true end
    if l == "false" or l == "0" or l == "no" or l == "off" then return false end
    return defaultVal
end

function ConfigManager.CreateDefaultConfig()
    return {
        Enabled = true,
        DebugMode = true,
        AllowDebugCommands = false,
        DebugHotkey = "",
        EnableWebEditorHotkey = true,
        WebEditorHotkey = "F9",
        LaunchWebEditorNow = false,
        RequireModifierKey = true,
        ModifierKey = "RMB",
        ConsumeRunesOnSwappedCasts = true,
        PreventAbilityCanceling = true,
        EnableQuickCastHotkeys = true,
        QuickCastRequireModifier = true,
        QuickCastSuppressGameActions = true,
        ActiveQuickCastCount = "Loading quick_cast.json...",
        QuickCastHotkey1 = "1,GP_X",
        QuickCastSpell1 = "FireBlast",
        QuickCastHotkey2 = "2,GP_Y",
        QuickCastSpell2 = "AirBlast",
        QuickCastHotkey3 = "3,GP_B",
        QuickCastSpell3 = "SurgeDirectional",
        QuickCastHotkey4 = "4,GP_A",
        QuickCastSpell4 = "USD_Windstep",
        TriggerComboOnModifierHold = false,
        EnableAutoAttackHold = true,
        AutoAttackAllCombos = true,
        AutoAttackIntervalMs = 65,
        DefaultComboCutoff = 2,
        BonusSpeedVariancePct = 25,
        UnlockAir = true,
        UnlockFire = true,
        UnlockWater = true,
        UnlockEarth = true,
        UnlockModdedCombat = true,
        UnlockUtilitySpells = true,
        PreventUtilitySpellSlowdown = true,
        KeepGroundSmashAnchored = false,
        EnableFinisherSpeedClamp = true,
        FixAir4thVerticalAim = true,
        MaxFinisherSpeedClamp = 5.0,
        InjectSpecialBarOnSpecials = true,
        SpecialBarInjectAmount = 100.0,
        RequireSpecialEnergyForSpecials = false,
        MinSpecialEnergyCost = 25.0,
        AllowFastSpecialCast = true,
        MaxSpecialCastRate = 1.8,
        PostSpecialPauseSec = 0.65,
        AnimRepeatPadSec = 0.45,
        SfxAutoPitchVariance = 0.08,
        AutoTargetMaxDistance = 2500.0,
        AutoTargetConeDeg = 45.0,
        RequireLockOnForChainSpells = true,
        EnableStaffDamageScaling = true,
        StaffBaselineTier = 1,
        StaffTierStep = 0.30,
        StaffMasterworkBonus = 0.15,
        NoStaffDamageMultiplier = 0.50,
        WandDamageMultiplier = 1.0,
        EnforceSpellLevelRequirements = true,
        DefaultCustomSpellRequiredMagicLevel = 0,
        NotifyOnLockedSpellCast = true,
        LockedSpellNotifyStyle = "auto",
        LockedSpellNotifyCooldownSec = 1.5,
        EnableMultiJump = true,
        AirJumpScaleWithAgility = true,
        AirJumpBaseCount = 2,
        AirJumpAgilityLevelsPerJump = 20,
        AirJumpMaxCount = 5,
        EnableAirSurge = true,
        AirSurgeSpell = "AirSurgeDirectional",
        AirSurgeAirOnly = true,
        AirSurgeScaleWithAgility = true,
        AirSurgeBaseCharges = 1,
        AirSurgeAgilityLevelsPerCharge = 20,
        AirSurgeMaxCharges = 0,
        EnableHoldAirSurge = true,
        AirSurgeHoldSpell = "AirSurgeHold",
        AirSurgeHoldThresholdMs = 150,
        AirSurgeSkipFirstAirPress = true,
        AirSurgeKey = "AUTO",
        AirSurgeCooldown = 0.35,
        MaxMoveSpeed = 600.0,
        ActiveComboRulesCount = "Loading combo_rules.json...",
        DetectedSpellsSummary = "Auto-detecting on world load..."
    }
end

local function WriteConfigToPath(path, config)
    if not path or path == "" then return false end
    local f = io.open(path, "w")
    if not f then return false end
    for _, k in ipairs(ORDERED_CONFIG_KEYS) do
        f:write(k .. "=" .. tostring(config[k]) .. "\n")
    end
    f:close()
    return true
end

function ConfigManager.SaveConfigFile(paths, config)
    if paths.CONFIG_PATH then
        WriteConfigToPath(paths.CONFIG_PATH, config)
    end
    if paths.USER_CONFIG_PATH then
        WriteConfigToPath(paths.USER_CONFIG_PATH, config)
    end
end

function ConfigManager.ResolveStepEntry(state, stage, stepDescriptor)
    if not stepDescriptor then return nil end

    if stepDescriptor.assetName and stepDescriptor.assetName ~= "" then
        local kLower = stepDescriptor.assetName:lower()
        local exact = state.SpellRegistry[kLower]
        if exact and ((exact.spellObj and exact.spellObj:IsValid()) or exact.suppressBaseSpell) then
            return exact
        end
        if state.CustomSpellDefs and state.CustomSpellDefs[kLower] then
            local rebuilt = CustomSpells.BuildCustomRegistryEntries(
                { [kLower] = state.CustomSpellDefs[kLower] },
                state.SpellRegistry, state.SpellChains, state.RuneItemDataCache,
                SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
            if rebuilt[kLower] then
                state.SpellRegistry[kLower] = rebuilt[kLower]
                return rebuilt[kLower]
            end
        end
    end

    local catLower = stage and stage.elementLower or nil
    if catLower and catLower ~= "*" then
        if state.SpellRegistry[catLower] and state.SpellRegistry[catLower].spellObj and state.SpellRegistry[catLower].spellObj:IsValid() then
            return state.SpellRegistry[catLower]
        end
        local chain = state.SpellChains[catLower]
        if chain then
            local idx = stepDescriptor.fallbackIndex or 0
            local sName = chain.stepNames and chain.stepNames[idx]
            if sName and state.SpellRegistry[sName:lower()] then
                return state.SpellRegistry[sName:lower()]
            end
        end
    end

    return nil
end

local function IsEntryUsable(entry)
    if not entry then return false end
    if entry.suppressBaseSpell then return true end
    return entry.spellObj ~= nil and entry.spellObj:IsValid()
end

function ConfigManager.ResolveQuickCastEntry(state, spellName)
    if type(state) ~= "table" then return nil end
    local clean = ConfigManager.Trim(tostring(spellName or ""))
    if clean == "" then return nil end
    local low = clean:lower()
    local reg = state.SpellRegistry or {}

    local function lookupAsset(assetName)
        if type(assetName) ~= "string" or assetName == "" then return nil end
        local e = reg[assetName:lower()]
        if IsEntryUsable(e) then return e end
        return nil
    end

    -- 1. Direct exact match in SpellRegistry (custom spells, DA_Spell_*, UtilitySpellData, etc.)
    local direct = lookupAsset(low)
    if direct then return direct end

    -- 2. Global friendly alias (*.name in spell_names.txt)
    if state.GlobalNameMap and state.GlobalNameMap[low] then
        local mapped = lookupAsset(state.GlobalNameMap[low])
        if mapped then return mapped end
    end

    -- 3. Category-qualified friendly alias (e.g. "Air.vortex", "Water.wave", "AncientMagicks.ice_barrage")
    local catPart, aliasPart = low:match("^([^%.]+)%.(.+)$")
    if catPart and aliasPart and state.NameMapByCat and state.NameMapByCat[catPart] then
        local mapped = lookupAsset(state.NameMapByCat[catPart][aliasPart])
        if mapped then return mapped end
    end

    -- 4. DiscoveredLookup (montage names, stripped modded names like "icebarrage")
    if state.DiscoveredLookup and state.DiscoveredLookup[low] then
        local mapped = lookupAsset(state.DiscoveredLookup[low])
        if mapped then return mapped end
    end

    -- 5. Unqualified friendly alias across NameMapByCat (e.g. "vortex", "wave", "burst", "tsunami")
    -- Prefer base categories over *_wand variants when an alias exists in multiple categories.
    if state.NameMapByCat then
        local cats = {}
        for catKey in pairs(state.NameMapByCat) do
            table.insert(cats, catKey)
        end
        table.sort(cats, function(a, b)
            local aWand = a:find("_wand", 1, true) ~= nil
            local bWand = b:find("_wand", 1, true) ~= nil
            if aWand ~= bWand then return not aWand end
            return a < b
        end)
        for _, catKey in ipairs(cats) do
            local catMap = state.NameMapByCat[catKey]
            if type(catMap) == "table" and catMap[low] then
                local mapped = lookupAsset(catMap[low])
                if mapped then return mapped end
            end
        end
    end

    -- 6. Lazy-rebuild custom spell if not yet registered
    if state.CustomSpellDefs and state.CustomSpellDefs[low] then
        local rebuilt = CustomSpells.BuildCustomRegistryEntries(
            { [low] = state.CustomSpellDefs[low] },
            reg, state.SpellChains, state.RuneItemDataCache,
            SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
        if rebuilt[low] then
            reg[low] = rebuilt[low]
            return rebuilt[low]
        end
    end

    -- 7. Fallback to chain name (e.g. "Air", "Fire") -> first step in chain
    if state.SpellChains and state.SpellChains[low] then
        local chain = state.SpellChains[low]
        if chain.stepNames then
            for idx = 0, 3 do
                local sName = chain.stepNames[idx]
                if sName then
                    local mapped = lookupAsset(sName)
                    if mapped then return mapped end
                end
            end
        end
    end

    return nil
end

function ConfigManager.DescribeStepDescriptor(state, stage, stepDescriptor)
    if not stepDescriptor then return "<nil>" end
    local tok = tostring(stepDescriptor.token or "?")
    local targetAsset = stepDescriptor.assetName
    local entry = ConfigManager.ResolveStepEntry(state, stage, stepDescriptor)

    if not entry then
        if targetAsset then
            return string.format("'%s' -> '%s' [NOT FOUND IN LOADED SPELLS]", tok, tostring(targetAsset))
        end
        return string.format("'%s' [UNRESOLVED]", tok)
    end

    local mSuffix = (entry.montageName and entry.montageName ~= "") and (" | Montage=" .. entry.montageName) or ""
    if tok:lower() == entry.shortName:lower() then
        return string.format("%s (%s)%s", entry.shortName, entry.fullName, mSuffix)
    end
    return string.format("'%s' -> %s (%s)%s", tok, entry.shortName, entry.fullName, mSuffix)
end

function ConfigManager.LogParsedMacrosSpellMapping(config, state, logFn, headerLabel)
    if not config.DebugMode and not config.AllowDebugCommands then
        return
    end
    logFn("=== " .. tostring(headerLabel or "Combo Rules -> Direct Spell Asset Mapping") .. " ===")
    if #state.ParsedMacros == 0 then
        logFn("  (No active macros parsed from combo_rules.txt)")
        return
    end
    for rIdx, m in ipairs(state.ParsedMacros) do
        logFn(string.format("  Rule #%d [weight=%s, stages=%d]: %s", rIdx, tostring(m.weight), #m.stages, m.raw))
        for sIdx, st in ipairs(m.stages) do
            local resolvedParts = {}
            for _, desc in ipairs(st.steps) do
                table.insert(resolvedParts, ConfigManager.DescribeStepDescriptor(state, st, desc))
            end
            logFn(string.format("    Stage %d [%s @ %.2fx]: %s",
                sIdx, tostring(st.element), tonumber(st.speed) or 1.0, table.concat(resolvedParts, " ; ")))
        end
    end
end

function ConfigManager.LoadSpellNamesFile(paths, state)
    local f = io.open(paths.SPELL_NAMES_PATH, "r")
    if not f then
        local wf = io.open(paths.SPELL_NAMES_PATH, "w")
        if wf then
            wf:write(DEFAULT_SPELL_NAMES_CONTENT)
            wf:close()
        end
        f = io.open(paths.SPELL_NAMES_PATH, "r")
        if not f then return false end
    end
    local raw = f:read("*a") or ""
    f:close()
    if state.LastSpellNamesRaw ~= raw then
        state.LastSpellNamesRaw = raw
        state.NameMapByCat, state.GlobalNameMap = RuleParser.ParseSpellNameMap(raw)
        return true
    end
    return false
end

local function ReadExistingFile(path)
    if not path or path == "" then return nil end
    local f = io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a") or ""
    f:close()
    return content
end

function ConfigManager.LoadCustomSpellsFile(paths, state, logFn)
    local jsonPath = paths.CUSTOM_SPELLS_JSON_PATH
    local txtPath  = paths.CUSTOM_SPELLS_PATH

    local activePath = nil
    local raw = nil
    local isJson = false

    if jsonPath then
        raw = ReadExistingFile(jsonPath)
        if raw ~= nil then
            activePath = jsonPath
            isJson = true
        end
    end
    if raw == nil and txtPath then
        raw = ReadExistingFile(txtPath)
        if raw ~= nil then
            activePath = txtPath
            isJson = false
        end
    end
    if raw == nil then
        local createPath = jsonPath or txtPath
        if createPath then
            local wf = io.open(createPath, "w")
            if wf then
                if jsonPath then
                    wf:write(DEFAULT_CUSTOM_SPELLS_JSON_CONTENT)
                else
                    wf:write("# Arcane Wilds Custom Spells\n")
                end
                wf:close()
            end
            raw = ReadExistingFile(createPath) or ""
            activePath = createPath
            isJson = (jsonPath ~= nil)
        else
            return false
        end
    end

    local userRaw = ReadExistingFile(paths.USER_SPELLS_PATH)
    local sourceLabel = isJson and "custom_spells.json" or "custom_spells.txt"
    local rawKey = sourceLabel .. "\0" .. raw .. "\0USER:" .. tostring(userRaw or "")
    if state.LastCustomSpellsRaw ~= rawKey then
        local isInitial = (state.LastCustomSpellsRaw == nil)
        state.LastCustomSpellsRaw = rawKey
        local defaultDefs, parseErr = CustomSpells.ParseDefinitions(raw, { includeDisabled = true })
        if parseErr or not defaultDefs then
            state.LastCustomSpellsError = tostring(parseErr or "unknown parse error")
            if logFn then
                logFn(string.format("[ERROR] Failed to parse %s (%s) - keeping previous valid custom spells!",
                    sourceLabel, state.LastCustomSpellsError))
            end
            return false
        end

        local mergedDefs = {}
        local disabledDefaults = {}
        local enabledDefaults = {}

        if userRaw and ConfigManager.Trim(userRaw) ~= "" then
            local userDoc, uDecErr = Json.Decode(userRaw)
            if uDecErr or type(userDoc) ~= "table" then
                state.LastCustomSpellsError = "user_spells.json: " .. tostring(uDecErr or "invalid JSON")
                if logFn then
                    logFn(string.format("[ERROR] Failed to parse user_spells.json (%s) - keeping previous valid custom spells!",
                        state.LastCustomSpellsError))
                end
                return false
            end
            local migratedUser, uMigErr = SchemaMigrator.Migrate("user_spells", userDoc)
            if uMigErr or type(migratedUser) ~= "table" then
                state.LastCustomSpellsError = "user_spells.json: " .. tostring(uMigErr or "migration error")
                if logFn then
                    logFn(string.format("[ERROR] Failed to migrate user_spells.json (%s) - keeping previous valid custom spells!",
                        state.LastCustomSpellsError))
                end
                return false
            end

            if type(migratedUser.disabledDefaults) == "table" then
                for _, idStr in ipairs(migratedUser.disabledDefaults) do
                    local idClean = ConfigManager.Trim(tostring(idStr or "")):lower()
                    if idClean ~= "" then
                        disabledDefaults[idClean] = true
                    end
                end
            end
            if type(migratedUser.enabledDefaults) == "table" then
                for _, idStr in ipairs(migratedUser.enabledDefaults) do
                    local idClean = ConfigManager.Trim(tostring(idStr or "")):lower()
                    if idClean ~= "" then
                        enabledDefaults[idClean] = true
                    end
                end
            end

            for kLower, dDef in pairs(defaultDefs) do
                local isActive
                if disabledDefaults[kLower] then
                    isActive = false
                elseif enabledDefaults[kLower] then
                    isActive = true
                else
                    isActive = (dDef.defaultEnabled ~= false)
                end
                if isActive then
                    dDef.isModDefault = true
                    mergedDefs[kLower] = dDef
                end
            end

            if type(migratedUser.spells) == "table" then
                local wrappedJson, encErr = Json.Encode({
                    schemaVersion = SchemaMigrator.GetCurrentVersion("custom_spells"),
                    spells = migratedUser.spells,
                })
                if not encErr and wrappedJson then
                    local userDefs, uParseErr = CustomSpells.ParseJsonDefinitions(wrappedJson)
                    if uParseErr or not userDefs then
                        state.LastCustomSpellsError = "user_spells.json: " .. tostring(uParseErr or "invalid spells")
                        if logFn then
                            logFn(string.format("[ERROR] Failed to parse spells in user_spells.json (%s) - keeping previous valid custom spells!",
                                state.LastCustomSpellsError))
                        end
                        return false
                    end
                    for kLower, uDef in pairs(userDefs) do
                        if defaultDefs[kLower] ~= nil then
                            -- Built-in default spells are immutable and cannot be overwritten in place
                            if logFn then
                                logFn(string.format(
                                    "[WARN] User spell '%s' matches a built-in mod default spell ID and was skipped (use 'Clone to My Spells' under a new ID instead).",
                                    tostring(uDef.name or kLower)
                                ))
                            end
                        else
                            uDef.isUserSpell = true
                            mergedDefs[kLower] = uDef
                        end
                    end
                end
            end
        else
            for kLower, dDef in pairs(defaultDefs) do
                if dDef.defaultEnabled ~= false then
                    dDef.isModDefault = true
                    mergedDefs[kLower] = dDef
                end
            end
        end

        state.LastCustomSpellsError = nil
        state.CustomSpellDefs = mergedDefs
        if not isInitial and logFn then
            logFn("Hot-reloaded " .. sourceLabel .. (userRaw and " + user_spells.json" or ""))
        end
        return true
    end
    return false
end

function ConfigManager.RebuildMergedRegistry(state)
    local merged = {}
    for k, v in pairs(state.BaseSpellRegistry) do
        merged[k] = v
    end
    local lookup = {}
    for k, entry in pairs(merged) do
        lookup[k] = entry.shortName
        if entry.montageName and entry.montageName ~= "" then
            lookup[entry.montageName:lower()] = entry.shortName
        end
    end
    local customEntries = CustomSpells.BuildCustomRegistryEntries(
        state.CustomSpellDefs, merged, state.SpellChains, state.RuneItemDataCache,
        SpellScanner.SafeGetName, SpellScanner.ExtractShortObjectName)
    for k, cEntry in pairs(customEntries) do
        merged[k] = cEntry
        lookup[k] = cEntry.shortName
    end
    state.SpellRegistry = merged
    state.DiscoveredLookup = lookup
end

local function NormalizeLegacyComboRulesText(rawText)
    local lines = {}
    for line in tostring(rawText or ""):gmatch("[^\r\n]+") do
        local clean = ConfigManager.Trim(line)
        if clean ~= "" and not clean:match("^#") and not clean:match("^;") then
            local hashPos = clean:find("#", 1, true)
            if hashPos then
                clean = ConfigManager.Trim(clean:sub(1, hashPos - 1))
            end
            if clean ~= "" then
                if not clean:match(";$") and (clean:find("@", 1, true) or clean:find("->", 1, true)) then
                    clean = clean .. ";"
                end
                table.insert(lines, clean)
            end
        end
    end
    return table.concat(lines, " ")
end

function ConfigManager.LoadComboRulesFile(paths, config, state, logFn, forceRebuild, legacyRuleFallback)
    local namesChanged = ConfigManager.LoadSpellNamesFile(paths, state)
    local customChanged = ConfigManager.LoadCustomSpellsFile(paths, state, logFn)
    if customChanged then
        CustomSpells.ClearCache()
        pcall(function() require("timeline_runner").ClearValidationCache() end)
        if next(state.BaseSpellRegistry) ~= nil then
            ConfigManager.RebuildMergedRegistry(state)
        end
    end

    local jsonPath = paths.COMBO_RULES_JSON_PATH
    local txtPath  = paths.COMBO_RULES_PATH

    local raw = nil
    local isJson = false
    if jsonPath then
        raw = ReadExistingFile(jsonPath)
        if raw ~= nil then
            isJson = true
        end
    end
    if raw == nil and txtPath then
        raw = ReadExistingFile(txtPath)
        if raw ~= nil then
            isJson = false
        end
    end
    if raw == nil then
        local createPath = jsonPath or txtPath
        if not createPath then return end
        local wf = io.open(createPath, "w")
        if wf then
            if jsonPath and (not legacyRuleFallback or ConfigManager.Trim(legacyRuleFallback) == "") then
                wf:write(DEFAULT_COMBO_RULES_JSON_CONTENT)
                isJson = true
            elseif legacyRuleFallback and ConfigManager.Trim(legacyRuleFallback) ~= "" then
                wf:write("# Migrated from config.txt WeightedComboRules\n")
                wf:write(ConfigManager.Trim(legacyRuleFallback) .. "\n")
                isJson = false
            else
                wf:write(DEFAULT_COMBO_RULES_JSON_CONTENT)
                isJson = true
            end
            wf:close()
        end
        raw = ReadExistingFile(createPath)
        if raw == nil then return end
    end

    local userCombosRaw = ReadExistingFile(paths.USER_COMBOS_PATH)
    local sourceLabel = isJson and "combo_rules.json" or "combo_rules.txt"
    local parseInput = isJson and raw or NormalizeLegacyComboRulesText(raw)
    local rawKey = sourceLabel .. "\0" .. parseInput .. "\0USER:" .. tostring(userCombosRaw or "")

    if forceRebuild or namesChanged or customChanged or state.LastComboRulesRaw ~= rawKey then
        local isInitial = (state.LastComboRulesRaw == nil)
        state.LastComboRulesRaw = rawKey
        local defaultMacros, parseErr = RuleParser.ParseWeightedMacros(
            parseInput, state.NameMapByCat, state.GlobalNameMap, state.DiscoveredLookup, { includeDisabled = true })

        if parseErr or not defaultMacros then
            state.LastComboRulesError = tostring(parseErr or "unknown parse error")
            local errStatus = string.format("ERROR in %s (%s)", sourceLabel, state.LastComboRulesError)
            config.ActiveComboRulesCount = errStatus
            if errStatus ~= state.LastRulesStatusWritten then
                state.LastRulesStatusWritten = errStatus
                ConfigManager.SaveConfigFile(paths, config)
            end
            if logFn then
                logFn(string.format("[ERROR] Failed to parse %s (%s) - keeping previous %d active macro(s)!",
                    sourceLabel, state.LastComboRulesError, #(state.ParsedMacros or {})))
            end
            return
        end

        local parsedMacros = {}
        local userActive = false
        if userCombosRaw and ConfigManager.Trim(userCombosRaw) ~= "" then
            local uDoc, uDecErr = Json.Decode(userCombosRaw)
            if uDecErr or type(uDoc) ~= "table" then
                state.LastComboRulesError = "user_combos.json: " .. tostring(uDecErr or "invalid JSON")
                if logFn then
                    logFn(string.format("[ERROR] Failed to parse user_combos.json (%s) - keeping previous %d active macro(s)!",
                        state.LastComboRulesError, #(state.ParsedMacros or {})))
                end
                return
            end
            local migratedUser, uMigErr = SchemaMigrator.Migrate("user_combos", uDoc)
            if uMigErr or type(migratedUser) ~= "table" then
                state.LastComboRulesError = "user_combos.json: " .. tostring(uMigErr or "migration error")
                if logFn then
                    logFn(string.format("[ERROR] Failed to migrate user_combos.json (%s) - keeping previous %d active macro(s)!",
                        state.LastComboRulesError, #(state.ParsedMacros or {})))
                end
                return
            end

            userActive = true
            local disableAll = (migratedUser.disableAllDefaults == true)
            local disabledSet = {}
            local enabledSet = {}
            if type(migratedUser.disabledDefaultIds) == "table" then
                for _, did in ipairs(migratedUser.disabledDefaultIds) do
                    local cleanId = ConfigManager.Trim(tostring(did or "")):lower()
                    if cleanId ~= "" then disabledSet[cleanId] = true end
                end
            end
            if type(migratedUser.enabledDefaultIds) == "table" then
                for _, eid in ipairs(migratedUser.enabledDefaultIds) do
                    local cleanId = ConfigManager.Trim(tostring(eid or "")):lower()
                    if cleanId ~= "" then enabledSet[cleanId] = true end
                end
            end

            if not disableAll then
                for _, m in ipairs(defaultMacros) do
                    local idKey = m.id and m.id:lower() or nil
                    local nameKey = m.name and m.name:lower() or nil
                    local isDisabled = (idKey and disabledSet[idKey]) or (nameKey and disabledSet[nameKey])
                    local isEnabled = (idKey and enabledSet[idKey]) or (nameKey and enabledSet[nameKey])
                    local active
                    if isDisabled then
                        active = false
                    elseif isEnabled then
                        active = true
                    else
                        active = (m.defaultEnabled ~= false)
                    end
                    if active then
                        table.insert(parsedMacros, m)
                    end
                end
            end

            if type(migratedUser.rules) == "table" and #migratedUser.rules > 0 then
                local wrappedRulesJson, encErr = Json.Encode({
                    schemaVersion = SchemaMigrator.GetCurrentVersion("combo_rules"),
                    rules = migratedUser.rules,
                })
                if not encErr and wrappedRulesJson then
                    local userMacros, uRuleErr = RuleParser.ParseJsonMacros(
                        wrappedRulesJson, state.NameMapByCat, state.GlobalNameMap, state.DiscoveredLookup)
                    if uRuleErr or not userMacros then
                        state.LastComboRulesError = "user_combos.json: " .. tostring(uRuleErr or "invalid rules")
                        if logFn then
                            logFn(string.format("[ERROR] Failed to parse rules in user_combos.json (%s) - keeping previous %d active macro(s)!",
                                state.LastComboRulesError, #(state.ParsedMacros or {})))
                        end
                        return
                    end
                    for _, um in ipairs(userMacros) do
                        um.isUserCombo = true
                        table.insert(parsedMacros, um)
                    end
                end
            end
        else
            for _, m in ipairs(defaultMacros) do
                if m.defaultEnabled ~= false then
                    table.insert(parsedMacros, m)
                end
            end
        end

        state.LastComboRulesError = nil
        state.LastValidComboRulesRaw = parseInput
        state.ParsedMacros = parsedMacros

        local activeSource = userActive and (sourceLabel .. " + user_combos.json") or sourceLabel
        local statusStr = string.format("%d macro(s) active from %s", #state.ParsedMacros, activeSource)
        config.ActiveComboRulesCount = statusStr
        if statusStr ~= state.LastRulesStatusWritten then
            state.LastRulesStatusWritten = statusStr
            ConfigManager.SaveConfigFile(paths, config)
        end

        if logFn then
            if isInitial then
                logFn("Loaded " .. tostring(#state.ParsedMacros) .. " macro(s) from " .. activeSource)
            else
                logFn("Hot-reloaded " .. activeSource .. " / spell_names.txt -> " .. tostring(#state.ParsedMacros) .. " macro(s) active!")
                for idx, m in ipairs(state.ParsedMacros) do
                    logFn(string.format("  Rule #%d [weight=%s, stages=%d]: %s", idx, tostring(m.weight), #m.stages, m.raw))
                end
                ConfigManager.LogParsedMacrosSpellMapping(config, state, logFn, "Hot-Reloaded Combo Rules -> Direct Spell Asset Mapping")
            end
        end
    end
end

local function ParseQuickCastBindings(rawText, defaultRequireMod)
    local bindings = {}
    if not rawText or rawText == "" then return bindings end
    for line in rawText:gmatch("[^\r\n]+") do
        local clean = ConfigManager.Trim(line)
        if clean ~= "" and not clean:match("^#") and not clean:match("^;") then
            local hashPos = clean:find("#", 1, true)
            if hashPos then
                clean = ConfigManager.Trim(clean:sub(1, hashPos - 1))
            end
            if clean ~= "" then
                local lhs, rhs = clean:match("^([^=]+)=(.+)$")
                if lhs and rhs then
                    lhs = ConfigManager.Trim(lhs)
                    rhs = ConfigManager.Trim(rhs)
                    if lhs ~= "" and rhs ~= "" then
                        local modifier = nil
                        local keysPart = lhs
                        local plusMod, rest = lhs:match("^([%w_]+)%s*%+%s*(.+)$")
                        if plusMod and rest then
                            modifier = ConfigManager.Trim(plusMod):upper()
                            keysPart = ConfigManager.Trim(rest)
                        else
                            modifier = defaultRequireMod and "BLOCK" or "NONE"
                        end
                        if modifier == "RMB" or modifier == "MODIFIER" or modifier == "MOD" then
                            modifier = "BLOCK"
                        elseif modifier == "OFF" or modifier == "FALSE" or modifier == "" then
                            modifier = "NONE"
                        end
                        local rawKeys = {}
                        for tok in keysPart:gmatch("[^,|;]+") do
                            local tk = ConfigManager.Trim(tok)
                            if tk ~= "" then table.insert(rawKeys, tk) end
                        end
                        if #rawKeys > 0 then
                            table.insert(bindings, {
                                modifier = modifier,
                                keysRaw = keysPart,
                                rawKeys = rawKeys,
                                target = rhs,
                                isCombo = (rhs:find("@", 1, true) ~= nil) or (rhs:find("->", 1, true) ~= nil),
                                raw = clean
                            })
                        end
                    end
                end
            end
        end
    end
    return bindings
end

local function SerializeQuickCastFromConfig(config)
    local prefix = (config.QuickCastRequireModifier ~= false) and "Block + " or ""
    local lines = {
        "# ArcaneWilds Quick-Cast Hotkeys (Hot-Reloaded Automatically on Save!)",
        "# Syntax: [Modifier +] Key1, Key2 = SpellName (or Category@spell:speed -> ...)",
        "# Modifiers: Block (RMB / LT / RB), Run (Shift / L3), Secondary (MMB / RB / RT), Shift, Alt, Ctrl, None",
        "# Controller Aliases: GP_X, GP_Y, GP_B, GP_A, GP_LB, GP_RB, GP_LT, GP_RT, GP_L3, GP_R3, GP_UP/DOWN/LEFT/RIGHT"
    }
    for i = 1, 4 do
        local k = ConfigManager.Trim(config["QuickCastHotkey" .. i] or "")
        local sp = ConfigManager.Trim(config["QuickCastSpell" .. i] or "")
        if k ~= "" and sp ~= "" then
            table.insert(lines, prefix .. k .. " = " .. sp)
        end
    end
    return table.concat(lines, "\n") .. "\n"
end

local function ParseUserQuickCastJson(rawJson, defaultRequireMod)
    local doc, decErr = Json.Decode(rawJson)
    if decErr or type(doc) ~= "table" then
        return nil, nil, tostring(decErr or "invalid JSON")
    end
    local migrated, migErr = SchemaMigrator.Migrate("user_quick_cast", doc)
    if migErr or type(migrated) ~= "table" then
        return nil, nil, tostring(migErr or "migration error")
    end
    local overrideDefaults
    if migrated.overrideDefaults ~= nil then
        overrideDefaults = (migrated.overrideDefaults == true)
    elseif migrated.disabledDefaults ~= nil or migrated.disableAllDefaults ~= nil then
        overrideDefaults = false
    else
        overrideDefaults = true
    end
    local disableAllDefaults = (migrated.disableAllDefaults == true)
    local disabledDefaults = {}
    if type(migrated.disabledDefaults) == "table" then
        for _, id in ipairs(migrated.disabledDefaults) do
            local cid = ConfigManager.Trim(tostring(id or ""))
            if cid ~= "" then table.insert(disabledDefaults, cid) end
        end
    end
    local bindings = {}
    if type(migrated.bindings) == "table" then
        for idx, item in ipairs(migrated.bindings) do
            if type(item) == "table" and item.enabled ~= false then
                local target = ConfigManager.Trim(tostring(item.target or ""))
                local rawKeys = {}
                if type(item.keys) == "table" then
                    for _, k in ipairs(item.keys) do
                        local ck = ConfigManager.Trim(tostring(k or ""))
                        if ck ~= "" then table.insert(rawKeys, ck) end
                    end
                end
                if target ~= "" and #rawKeys > 0 then
                    local mod = item.modifier ~= nil and ConfigManager.Trim(tostring(item.modifier)):upper()
                        or (defaultRequireMod and "BLOCK" or "NONE")
                    if mod == "RMB" or mod == "MODIFIER" or mod == "MOD" then mod = "BLOCK"
                    elseif mod == "OFF" or mod == "FALSE" or mod == "" then mod = "NONE" end
                    local ctrlMod = nil
                    if item.controllerModifier ~= nil then
                        local cm = ConfigManager.Trim(tostring(item.controllerModifier)):upper()
                        if cm == "RMB" or cm == "MODIFIER" or cm == "MOD" then cm = "BLOCK"
                        elseif cm == "OFF" or cm == "FALSE" then cm = "NONE" end
                        if cm ~= "" then ctrlMod = cm end
                    end
                    local itemId = item.id ~= nil and ConfigManager.Trim(tostring(item.id)) or nil
                    if itemId == "" then itemId = nil end
                    local upgrades = nil
                    if type(item.upgrades) == "table" and #item.upgrades > 0 then
                        local parsedUpgrades = {}
                        for _, u in ipairs(item.upgrades) do
                            if type(u) == "table" then
                                local uTarget = ConfigManager.Trim(tostring(u.target or ""))
                                if uTarget ~= "" then
                                    local uReq = tonumber(u.requiredMagicLevel)
                                    if uReq and uReq > 0 then
                                        uReq = math.floor(uReq)
                                    else
                                        uReq = nil
                                    end
                                    local uSkill = u.skill ~= nil and ConfigManager.Trim(tostring(u.skill)) or nil
                                    if uSkill == "" then uSkill = nil end
                                    table.insert(parsedUpgrades, {
                                        target = uTarget,
                                        isCombo = (uTarget:find("@", 1, true) ~= nil) or (uTarget:find("->", 1, true) ~= nil),
                                        requiredMagicLevel = uReq,
                                        skill = uSkill or "magic",
                                    })
                                end
                            end
                        end
                        if #parsedUpgrades > 0 then
                            upgrades = parsedUpgrades
                        end
                    end
                    local keysRaw = table.concat(rawKeys, ", ")
                    local holdTarget = ConfigManager.Trim(tostring(item.holdTarget or ""))
                    if holdTarget == "" then holdTarget = nil end
                    local holdThresholdMs = tonumber(item.holdThresholdMs)
                    if holdThresholdMs then holdThresholdMs = math.max(50, math.min(1000, math.floor(holdThresholdMs))) end
                    table.insert(bindings, {
                        id = itemId,
                        defaultIndex = idx,
                        modifier = mod,
                        controllerModifier = ctrlMod,
                        keysRaw = keysRaw,
                        rawKeys = rawKeys,
                        target = target,
                        holdTarget = holdTarget,
                        holdThresholdMs = holdThresholdMs,
                        upgrades = upgrades,
                        isCombo = (target:find("@", 1, true) ~= nil) or (target:find("->", 1, true) ~= nil),
                        raw = mod .. (ctrlMod and ("/" .. ctrlMod) or "") .. " + " .. keysRaw .. " = " .. target,
                    })
                end
            end
        end
    end
    return bindings, {
        overrideDefaults = overrideDefaults,
        disableAllDefaults = disableAllDefaults,
        disabledDefaults = disabledDefaults,
    }, nil
end

local function NormalizeConflictMod(m)
    local up = ConfigManager.Trim(tostring(m or "NONE")):upper()
    if up == "" or up == "OFF" or up == "FALSE" then return "NONE" end
    if up == "RMB" or up == "MODIFIER" or up == "MOD" then return "BLOCK" end
    return up
end

local function IsGamepadKeyToken(k)
    local up = ConfigManager.Trim(tostring(k or "")):upper()
    return up:sub(1, 3) == "GP_" or up:sub(1, 8) == "GAMEPAD_"
end

function ConfigManager.DetectQuickCastConflicts(bindings)
    local byChord = {}
    local order = {}
    if type(bindings) ~= "table" then return {} end

    for idx, b in ipairs(bindings) do
        if type(b) == "table" and b.enabled ~= false then
            local baseMod = NormalizeConflictMod(b.modifier)
            local ctrlMod = (b.controllerModifier and b.controllerModifier ~= "")
                and NormalizeConflictMod(b.controllerModifier)
                or baseMod
            local keys = b.rawKeys
            if type(keys) ~= "table" and type(b.keys) == "table" then
                keys = b.keys
            end
            if type(keys) == "table" then
                local seenInBinding = {}
                for _, rawK in ipairs(keys) do
                    local nk = ConfigManager.Trim(tostring(rawK or "")):upper()
                    if nk ~= "" then
                        local effMod = IsGamepadKeyToken(nk) and ctrlMod or baseMod
                        local chord = effMod .. " + " .. nk
                        if not seenInBinding[chord] then
                            seenInBinding[chord] = true
                            if not byChord[chord] then
                                byChord[chord] = { chord = chord, modifier = effMod, key = nk, bindings = {} }
                                table.insert(order, chord)
                            end
                            table.insert(byChord[chord].bindings, {
                                index = idx,
                                id = b.id,
                                source = b.source or "user",
                                target = b.target or "",
                            })
                        end
                    end
                end
            end
        end
    end

    table.sort(order)
    local conflicts = {}
    for _, chord in ipairs(order) do
        local entry = byChord[chord]
        if #entry.bindings > 1 then
            table.insert(conflicts, entry)
        end
    end
    return conflicts
end

local function SerializeQuickCastJsonFromConfig(config)
    local mod = (config.QuickCastRequireModifier ~= false) and "BLOCK" or "NONE"
    local bindings = {}
    for i = 1, 4 do
        local k = ConfigManager.Trim(config["QuickCastHotkey" .. i] or "")
        local sp = ConfigManager.Trim(config["QuickCastSpell" .. i] or "")
        if k ~= "" and sp ~= "" then
            local keys = {}
            for tok in k:gmatch("[^,|;]+") do
                local tk = ConfigManager.Trim(tok)
                if tk ~= "" then table.insert(keys, tk) end
            end
            if #keys > 0 then
                table.insert(bindings, {
                    enabled = true,
                    modifier = mod,
                    keys = keys,
                    target = sp,
                })
            end
        end
    end
    local doc = {
        ["$schema"] = "./schemas/user_quick_cast.schema.json",
        schemaVersion = 1,
        bindings = bindings,
    }
    local encoded = Json.Encode(doc, { pretty = true, indent = 2 })
    return (encoded or DEFAULT_QUICK_CAST_JSON_CONTENT) .. "\n"
end

local DEFAULT_UTILITY_SPELL_SPEEDS = {
    usd_splinter = 3.0,
    usd_axtralprojection = 3.0,
    usd_rocksplosion = 3.0,
}

function ConfigManager.LoadUtilitySpeedsFile(paths, state, logFn, forceReload)
    if not paths or (not paths.USER_UTILITY_SPELLS_PATH and not paths.USER_UTILITY_SPEEDS_PATH and not paths.UTILITY_SPELLS_PATH) or not state then return end
    local raw = paths.USER_UTILITY_SPELLS_PATH and ReadExistingFile(paths.USER_UTILITY_SPELLS_PATH) or nil
    local sourceLabel = "user_utility_spells.json"
    if (not raw or ConfigManager.Trim(raw) == "") and paths.USER_UTILITY_SPEEDS_PATH then
        raw = ReadExistingFile(paths.USER_UTILITY_SPEEDS_PATH)
        sourceLabel = "user_utility_speeds.json"
    end
    if (not raw or ConfigManager.Trim(raw) == "") and paths.UTILITY_SPELLS_PATH then
        raw = ReadExistingFile(paths.UTILITY_SPELLS_PATH)
        sourceLabel = "utility_spells.json"
    end
    local key = (raw or "__MISSING__") .. "::" .. sourceLabel
    if not forceReload and state.LastUtilitySpeedsRaw == key then return end
    state.LastUtilitySpeedsRaw = key
    if not raw or ConfigManager.Trim(raw) == "" then
        local defaults = {}
        for k, v in pairs(DEFAULT_UTILITY_SPELL_SPEEDS) do defaults[k] = v end
        state.UtilityGlobalSpeed = nil
        state.UtilitySpellSpeeds = defaults
        state.UtilityEffectSpeeds = {}
        state.UtilityOverrideGlobalCooldown = false
        state.UtilityGlobalCooldown = nil
        state.UtilityCooldowns = {}
        state.UtilityEffectDurations = {}
        return
    end
    local doc, err = Json.Decode(raw)
    if type(doc) ~= "table" then
        if logFn then logFn("[ERROR] Failed to parse " .. sourceLabel .. " (" .. tostring(err) .. ")") end
        return
    end
    local g = tonumber(doc.globalSpeed)
    if g and g > 0 then
        state.UtilityGlobalSpeed = math.max(0.1, math.min(10.0, g))
    else
        state.UtilityGlobalSpeed = nil
    end
    local map = {}
    local count = 0
    if type(doc.speeds) == "table" then
        for k, v in pairs(doc.speeds) do
            local n = tonumber(v)
            if type(k) == "string" and k ~= "" and n and n > 0 then
                map[k:lower()] = math.max(0.1, math.min(10.0, n))
                count = count + 1
            end
        end
    end
    local effectMap = {}
    local effectCount = 0
    if type(doc.effectSpeeds) == "table" then
        for k, v in pairs(doc.effectSpeeds) do
            local n = tonumber(v)
            if type(k) == "string" and k ~= "" and n and n > 0 then
                effectMap[k:lower()] = math.max(0.1, math.min(10.0, n))
                effectCount = effectCount + 1
            end
        end
    end
    state.UtilityOverrideGlobalCooldown = (doc.overrideGlobalCooldown == true)
    local gc = tonumber(doc.globalCooldown)
    if gc and gc >= 0 then
        state.UtilityGlobalCooldown = math.max(0.0, math.min(3600.0, gc))
    else
        state.UtilityGlobalCooldown = nil
    end
    local cooldownMap = {}
    local cooldownCount = 0
    if type(doc.cooldowns) == "table" then
        for k, v in pairs(doc.cooldowns) do
            local n = tonumber(v)
            if type(k) == "string" and k ~= "" and n and n >= 0 then
                cooldownMap[k:lower()] = math.max(0.0, math.min(3600.0, n))
                cooldownCount = cooldownCount + 1
            end
        end
    end
    local durationMap = {}
    local durationCount = 0
    if type(doc.effectDurations) == "table" then
        for k, v in pairs(doc.effectDurations) do
            local n = tonumber(v)
            if type(k) == "string" and k ~= "" and n and n > 0 then
                durationMap[k:lower()] = math.max(0.1, math.min(36000.0, n))
                durationCount = durationCount + 1
            end
        end
    end
    state.UtilitySpellSpeeds = map
    state.UtilityEffectSpeeds = effectMap
    state.UtilityCooldowns = cooldownMap
    state.UtilityEffectDurations = durationMap
    if logFn then
        logFn(string.format(
            "Loaded %s (global=%.2fx, %d anim, %d effect, globalCD=%s, %d cd, %d duration)",
            sourceLabel,
            tonumber(state.UtilityGlobalSpeed) or 1.0,
            count,
            effectCount,
            state.UtilityOverrideGlobalCooldown and string.format("%.1fs", state.UtilityGlobalCooldown or 0) or "off",
            cooldownCount,
            durationCount
        ))
    end
end

function ConfigManager.LoadQuickCastFile(paths, config, state, logFn, forceReload, modMenuSlotsChanged)
    if not paths.QUICK_CAST_JSON_PATH and not paths.QUICK_CAST_PATH and not paths.USER_QUICK_CAST_PATH then return end

    local hasJson = paths.QUICK_CAST_JSON_PATH and (ReadExistingFile(paths.QUICK_CAST_JSON_PATH) ~= nil)
    local hasTxt = paths.QUICK_CAST_PATH and (ReadExistingFile(paths.QUICK_CAST_PATH) ~= nil)
    local useJson = false
    local basePath = nil
    local baseLabel = "quick_cast.json"

    if paths.QUICK_CAST_JSON_PATH and (hasJson or not hasTxt) then
        useJson = true
        basePath = paths.QUICK_CAST_JSON_PATH
        baseLabel = "quick_cast.json"
    elseif paths.QUICK_CAST_PATH then
        useJson = false
        basePath = paths.QUICK_CAST_PATH
        baseLabel = "quick_cast.txt"
    end

    if modMenuSlotsChanged and basePath then
        local newRaw = useJson and SerializeQuickCastJsonFromConfig(config) or SerializeQuickCastFromConfig(config)
        local wf = io.open(basePath, "w")
        if wf then
            wf:write(newRaw)
            wf:close()
        end
    end

    local raw = ""
    if basePath then
        local f = io.open(basePath, "r")
        if not f then
            local wf = io.open(basePath, "w")
            if wf then
                wf:write(useJson and DEFAULT_QUICK_CAST_JSON_CONTENT or DEFAULT_QUICK_CAST_CONTENT)
                wf:close()
            end
            f = io.open(basePath, "r")
        end
        if f then
            raw = f:read("*a") or ""
            f:close()
        end
    end

    local userQcRaw = ReadExistingFile(paths.USER_QUICK_CAST_PATH)
    local combinedKey = baseLabel .. "\0" .. raw .. "\0USER_QC:" .. tostring(userQcRaw or "")

    if forceReload or state.LastQuickCastRaw ~= combinedKey then
        local isInitial = (state.LastQuickCastRaw == nil)
        state.LastQuickCastRaw = combinedKey

        local defaultBindings = nil
        if useJson then
            local jBindings, _, jErr = ParseUserQuickCastJson(raw, config.QuickCastRequireModifier ~= false)
            if jErr then
                if logFn then
                    logFn("[ERROR] Failed to parse " .. baseLabel .. " (" .. tostring(jErr) .. ") - keeping previous quick-cast bindings")
                end
                defaultBindings = state.QuickCastBindings or {}
            else
                defaultBindings = jBindings
            end
        else
            defaultBindings = ParseQuickCastBindings(raw, config.QuickCastRequireModifier ~= false)
        end
        for idx, db in ipairs(defaultBindings) do
            db.source = "default"
            if not db.id then db.id = "default." .. tostring(db.defaultIndex or idx) end
        end

        local activeBindings = nil
        local sourceLabel = baseLabel
        if userQcRaw and ConfigManager.Trim(userQcRaw) ~= "" then
            local uBindings, uOpts, uErr = ParseUserQuickCastJson(userQcRaw, config.QuickCastRequireModifier ~= false)
            if uErr then
                if logFn then
                    logFn("[ERROR] Failed to parse user_quick_cast.json (" .. tostring(uErr) .. ") - falling back to " .. baseLabel)
                end
            elseif uOpts and uOpts.overrideDefaults then
                for _, ub in ipairs(uBindings) do ub.source = "user" end
                activeBindings = uBindings
                sourceLabel = "user_quick_cast.json"
            else
                local disabledSet = {}
                if uOpts and type(uOpts.disabledDefaults) == "table" then
                    for _, did in ipairs(uOpts.disabledDefaults) do
                        disabledSet[tostring(did):lower()] = true
                    end
                end
                local merged = {}
                if not (uOpts and uOpts.disableAllDefaults) then
                    for _, db in ipairs(defaultBindings) do
                        local keyId = tostring(db.id or ""):lower()
                        if not disabledSet[keyId] then
                            table.insert(merged, db)
                        end
                    end
                end
                for _, ub in ipairs(uBindings) do
                    ub.source = "user"
                    table.insert(merged, ub)
                end
                activeBindings = merged
                sourceLabel = baseLabel .. " + user_quick_cast.json"
            end
        end

        if activeBindings == nil then
            activeBindings = defaultBindings
        end
        state.QuickCastBindings = activeBindings
        state.QuickCastConflicts = ConfigManager.DetectQuickCastConflicts(activeBindings)
        if #state.QuickCastConflicts > 0 and logFn then
            for _, c in ipairs(state.QuickCastConflicts) do
                local targets = {}
                for _, b in ipairs(c.bindings) do
                    table.insert(targets, tostring(b.target) .. " (" .. tostring(b.source) .. ")")
                end
                logFn(string.format("[WARN] Quick-Cast conflict on [%s]: %s", c.chord, table.concat(targets, " vs ")))
            end
        end

        -- Sync first 4 entries back into config.txt so Mod Menu reflects quick-cast edits
        local changedCfg = false
        for i = 1, 4 do
            local b = state.QuickCastBindings[i]
            local newK = b and b.keysRaw or ""
            local newS = b and b.target or ""
            if config["QuickCastHotkey" .. i] ~= newK then
                config["QuickCastHotkey" .. i] = newK
                changedCfg = true
            end
            if config["QuickCastSpell" .. i] ~= newS then
                config["QuickCastSpell" .. i] = newS
                changedCfg = true
            end
        end

        local statusStr = string.format("%d binding(s) active from %s", #state.QuickCastBindings, sourceLabel)
        config.ActiveQuickCastCount = statusStr
        if changedCfg or statusStr ~= state.LastQuickCastStatusWritten then
            state.LastQuickCastStatusWritten = statusStr
            ConfigManager.SaveConfigFile(paths, config)
        end

        -- Snapshot synced Mod Menu slot signature so we detect future Mod Menu edits
        state._LastModMenuQuickCastSig = table.concat({
            tostring(config.QuickCastHotkey1 or ""), tostring(config.QuickCastSpell1 or ""),
            tostring(config.QuickCastHotkey2 or ""), tostring(config.QuickCastSpell2 or ""),
            tostring(config.QuickCastHotkey3 or ""), tostring(config.QuickCastSpell3 or ""),
            tostring(config.QuickCastHotkey4 or ""), tostring(config.QuickCastSpell4 or "")
        }, "|")

        if logFn then
            if isInitial then
                logFn("Loaded " .. tostring(#state.QuickCastBindings) .. " quick-cast binding(s) from " .. sourceLabel)
            else
                logFn("Hot-reloaded " .. sourceLabel .. " -> " .. tostring(#state.QuickCastBindings) .. " binding(s) active!")
                for idx, b in ipairs(state.QuickCastBindings) do
                    logFn(string.format("  QuickCast #%d [%s + %s] => %s", idx, tostring(b.modifier), tostring(b.keysRaw), tostring(b.target)))
                end
            end
        end
    end
end

local function ReadFileRaw(path)
    if not path or path == "" then return nil end
    local f = io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function ApplyKvTextToConfig(content, config)
    local legacyWeightedRules = nil
    if type(content) ~= "string" then return nil end
    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local clean = ConfigManager.Trim(line)
        if clean ~= "" and not clean:match("^#") and not clean:match("^;") then
            local k, v = clean:match("^([^=]+)=(.*)$")
            if k and v then
                k = ConfigManager.Trim(k)
                v = ConfigManager.Trim(v)
                if k == "Enabled" then config.Enabled = ConfigManager.ParseBool(v, true)
                elseif k == "DebugMode" then config.DebugMode = ConfigManager.ParseBool(v, false)
                elseif k == "AllowDebugCommands" then config.AllowDebugCommands = ConfigManager.ParseBool(v, false)
                elseif k == "DebugHotkey" then config.DebugHotkey = v
                elseif k == "EnableWebEditorHotkey" then config.EnableWebEditorHotkey = ConfigManager.ParseBool(v, true)
                elseif k == "WebEditorHotkey" then config.WebEditorHotkey = (v ~= "" and v:upper() or "F9")
                elseif k == "LaunchWebEditorNow" then config.LaunchWebEditorNow = ConfigManager.ParseBool(v, false)
                elseif k == "RequireModifierKey" then config.RequireModifierKey = ConfigManager.ParseBool(v, true)
                elseif k == "ModifierKey" then config.ModifierKey = (v ~= "" and v:upper() or "SHIFT")
                elseif k == "ConsumeRunesOnSwappedCasts" then config.ConsumeRunesOnSwappedCasts = ConfigManager.ParseBool(v, true)
                elseif k == "EnableQuickCastHotkeys" then config.EnableQuickCastHotkeys = ConfigManager.ParseBool(v, true)
                elseif k == "QuickCastRequireModifier" then config.QuickCastRequireModifier = ConfigManager.ParseBool(v, true)
                elseif k == "QuickCastSuppressGameActions" then config.QuickCastSuppressGameActions = ConfigManager.ParseBool(v, true)
                elseif k == "ActiveQuickCastCount" then config.ActiveQuickCastCount = v
                elseif k == "QuickCastHotkey1" then config.QuickCastHotkey1 = v
                elseif k == "QuickCastSpell1" then config.QuickCastSpell1 = v
                elseif k == "QuickCastHotkey2" then config.QuickCastHotkey2 = v
                elseif k == "QuickCastSpell2" then config.QuickCastSpell2 = v
                elseif k == "QuickCastHotkey3" then config.QuickCastHotkey3 = v
                elseif k == "QuickCastSpell3" then config.QuickCastSpell3 = v
                elseif k == "QuickCastHotkey4" then config.QuickCastHotkey4 = v
                elseif k == "QuickCastSpell4" then config.QuickCastSpell4 = v
                elseif k == "TriggerComboOnModifierHold" then config.TriggerComboOnModifierHold = ConfigManager.ParseBool(v, false)
                elseif k == "EnableAutoAttackHold" then config.EnableAutoAttackHold = ConfigManager.ParseBool(v, true)
                elseif k == "AutoAttackAllCombos" then config.AutoAttackAllCombos = ConfigManager.ParseBool(v, true)
                elseif k == "AutoAttackIntervalMs" then config.AutoAttackIntervalMs = tonumber(v) or 65
                elseif k == "DefaultComboCutoff" then config.DefaultComboCutoff = math.max(1, math.min(4, math.floor(tonumber(v) or 2)))
                elseif k == "WeightedComboRules" then legacyWeightedRules = v
                elseif k == "BonusSpeedVariancePct" then config.BonusSpeedVariancePct = tonumber(v) or 25
                elseif k == "UnlockAir" then config.UnlockAir = ConfigManager.ParseBool(v, true)
                elseif k == "UnlockFire" then config.UnlockFire = ConfigManager.ParseBool(v, true)
                elseif k == "UnlockWater" then config.UnlockWater = ConfigManager.ParseBool(v, true)
                elseif k == "UnlockEarth" then config.UnlockEarth = ConfigManager.ParseBool(v, true)
                elseif k == "UnlockModdedCombat" then config.UnlockModdedCombat = ConfigManager.ParseBool(v, true)
                elseif k == "UnlockUtilitySpells" then config.UnlockUtilitySpells = ConfigManager.ParseBool(v, true)
                elseif k == "PreventUtilitySpellSlowdown" then config.PreventUtilitySpellSlowdown = ConfigManager.ParseBool(v, true)
                elseif k == "KeepGroundSmashAnchored" then config.KeepGroundSmashAnchored = ConfigManager.ParseBool(v, false)
                elseif k == "EnableFinisherSpeedClamp" then config.EnableFinisherSpeedClamp = ConfigManager.ParseBool(v, true)
                elseif k == "FixAir4thVerticalAim" then config.FixAir4thVerticalAim = ConfigManager.ParseBool(v, true)
                elseif k == "MaxFinisherSpeedClamp" then config.MaxFinisherSpeedClamp = math.max(1.0, tonumber(v) or 5.0)
                elseif k == "InjectSpecialBarOnSpecials" then config.InjectSpecialBarOnSpecials = ConfigManager.ParseBool(v, true)
                elseif k == "SpecialBarInjectAmount" then config.SpecialBarInjectAmount = tonumber(v) or 100.0
                elseif k == "RequireSpecialEnergyForSpecials" then config.RequireSpecialEnergyForSpecials = ConfigManager.ParseBool(v, false)
                elseif k == "MinSpecialEnergyCost" then config.MinSpecialEnergyCost = tonumber(v) or 25.0
                elseif k == "AllowFastSpecialCast" then config.AllowFastSpecialCast = ConfigManager.ParseBool(v, true)
                elseif k == "MaxSpecialCastRate" then config.MaxSpecialCastRate = math.max(1.0, tonumber(v) or 1.8)
                elseif k == "PostSpecialPauseSec" then config.PostSpecialPauseSec = math.max(0.0, tonumber(v) or 0.65)
                elseif k == "AnimRepeatPadSec" then config.AnimRepeatPadSec = math.max(0.0, tonumber(v) or 0.45)
                elseif k == "AutoTargetMaxDistance" then config.AutoTargetMaxDistance = math.max(100.0, tonumber(v) or 2500.0)
                elseif k == "AutoTargetConeDeg" then config.AutoTargetConeDeg = math.max(5.0, math.min(360.0, tonumber(v) or 45.0))
                elseif k == "RequireLockOnForChainSpells" then config.RequireLockOnForChainSpells = ConfigManager.ParseBool(v, true)
                elseif k == "PreventAbilityCanceling" then config.PreventAbilityCanceling = ConfigManager.ParseBool(v, true)
                elseif k == "EnableStaffDamageScaling" then config.EnableStaffDamageScaling = ConfigManager.ParseBool(v, true)
                elseif k == "StaffBaselineTier" then config.StaffBaselineTier = math.max(1, math.floor(tonumber(v) or 1))
                elseif k == "StaffTierStep" then config.StaffTierStep = math.max(0.0, tonumber(v) or 0.30)
                elseif k == "StaffMasterworkBonus" then config.StaffMasterworkBonus = math.max(0.0, tonumber(v) or 0.15)
                elseif k == "NoStaffDamageMultiplier" then config.NoStaffDamageMultiplier = math.max(0.1, tonumber(v) or 0.50)
                elseif k == "WandDamageMultiplier" then config.WandDamageMultiplier = math.max(0.1, tonumber(v) or 0.75)
                elseif k == "EnforceSpellLevelRequirements" then config.EnforceSpellLevelRequirements = ConfigManager.ParseBool(v, true)
                elseif k == "DefaultCustomSpellRequiredMagicLevel" then config.DefaultCustomSpellRequiredMagicLevel = math.max(0, math.floor(tonumber(v) or 0))
                elseif k == "NotifyOnLockedSpellCast" then config.NotifyOnLockedSpellCast = ConfigManager.ParseBool(v, true)
                elseif k == "LockedSpellNotifyStyle" then config.LockedSpellNotifyStyle = (v ~= "" and v:lower() or "auto")
                elseif k == "LockedSpellNotifyCooldownSec" then config.LockedSpellNotifyCooldownSec = math.max(0.25, tonumber(v) or 1.5)
                elseif k == "EnableMultiJump" then config.EnableMultiJump = ConfigManager.ParseBool(v, true)
                elseif k == "AirJumpScaleWithAgility" then config.AirJumpScaleWithAgility = ConfigManager.ParseBool(v, true)
                elseif k == "AirJumpBaseCount" then config.AirJumpBaseCount = math.max(1, math.min(20, math.floor(tonumber(v) or 2)))
                elseif k == "AirJumpAgilityLevelsPerJump" then config.AirJumpAgilityLevelsPerJump = math.max(1, math.min(99, math.floor(tonumber(v) or 20)))
                elseif k == "AirJumpMaxCount" then config.AirJumpMaxCount = math.max(1, math.min(99, math.floor(tonumber(v) or 5)))
                elseif k == "EnableAirSurge" then config.EnableAirSurge = ConfigManager.ParseBool(v, true)
                elseif k == "AirSurgeSpell" then config.AirSurgeSpell = v
                elseif k == "AirSurgeAirOnly" then config.AirSurgeAirOnly = ConfigManager.ParseBool(v, true)
                elseif k == "AirSurgeScaleWithAgility" then config.AirSurgeScaleWithAgility = ConfigManager.ParseBool(v, true)
                elseif k == "AirSurgeBaseCharges" then config.AirSurgeBaseCharges = math.max(0, math.min(20, math.floor(tonumber(v) or 1)))
                elseif k == "AirSurgeAgilityLevelsPerCharge" then config.AirSurgeAgilityLevelsPerCharge = math.max(1, math.min(99, math.floor(tonumber(v) or 20)))
                elseif k == "AirSurgeMaxCharges" then config.AirSurgeMaxCharges = math.max(0, math.min(50, math.floor(tonumber(v) or 0)))
                elseif k == "EnableHoldAirSurge" then config.EnableHoldAirSurge = ConfigManager.ParseBool(v, true)
                elseif k == "AirSurgeHoldSpell" then config.AirSurgeHoldSpell = v
                elseif k == "AirSurgeHoldThresholdMs" then config.AirSurgeHoldThresholdMs = math.max(50, math.min(1000, math.floor(tonumber(v) or 150)))
                elseif k == "AirSurgeSkipFirstAirPress" then config.AirSurgeSkipFirstAirPress = ConfigManager.ParseBool(v, true)
                elseif k == "AirSurgeKey" then config.AirSurgeKey = (v ~= "" and v or "AUTO")
                elseif k == "AirSurgeCooldown" then config.AirSurgeCooldown = math.max(0.05, math.min(10.0, tonumber(v) or 0.35))
                elseif k == "MaxMoveSpeed" then config.MaxMoveSpeed = tonumber(v) or 600.0
                elseif k == "ActiveComboRulesCount" then config.ActiveComboRulesCount = v
                elseif k == "DetectedSpellsSummary" then config.DetectedSpellsSummary = v
                end
            end
        end
    end
    return legacyWeightedRules
end

local function ParseKvMap(content)
    local map = {}
    if type(content) ~= "string" then return map end
    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local stripped = line:gsub("^%s+", ""):gsub("%s+$", "")
        if stripped ~= "" and not stripped:match("^#") and not stripped:match("^;") then
            local k, v = stripped:match("^([^=]+)=(.*)$")
            if k then
                map[k:gsub("^%s+", ""):gsub("%s+$", "")] = v:gsub("^%s+", ""):gsub("%s+$", "")
            end
        end
    end
    return map
end

local function BuildChangedKvText(prevText, nextText)
    local prevMap = ParseKvMap(prevText)
    local nextMap = ParseKvMap(nextText)
    local lines = {}
    for k, v in pairs(nextMap) do
        if prevMap[k] ~= v then
            table.insert(lines, k .. "=" .. v)
        end
    end
    if #lines == 0 then return nil end
    return table.concat(lines, "\n")
end

function ConfigManager.LoadConfigFile(paths, config, state, logFn, forceRebuildMacros)
    local modText = ReadFileRaw(paths.CONFIG_PATH)
    local userText = paths.USER_CONFIG_PATH and ReadFileRaw(paths.USER_CONFIG_PATH) or nil

    if not modText and not userText then
        ConfigManager.SaveConfigFile(paths, config)
        ConfigManager.LoadComboRulesFile(paths, config, state, logFn, true, nil)
        return
    end

    local prevDebug = config.AllowDebugCommands
    local legacyWeightedRules = nil

    local isInitial = (state._LastModConfigText == nil and state._LastUserConfigText == nil)
    if isInitial or forceRebuildMacros then
        if modText then
            legacyWeightedRules = ApplyKvTextToConfig(modText, config) or legacyWeightedRules
        end
        if userText then
            legacyWeightedRules = ApplyKvTextToConfig(userText, config) or legacyWeightedRules
            -- Re-sync persistent user_config.txt back to mod config.txt so Mod Menu reflects
            -- preserved user settings even right after a mod rebuild/redeploy/update.
            if paths.CONFIG_PATH and modText ~= userText then
                WriteConfigToPath(paths.CONFIG_PATH, config)
                modText = ReadFileRaw(paths.CONFIG_PATH)
            end
        end
        state._LastModConfigText = modText
        state._LastUserConfigText = userText
    elseif userText ~= nil and userText ~= state._LastUserConfigText then
        -- Persistent user_config.txt was updated (e.g. by Arcane Wilds Studio) -> authoritative!
        legacyWeightedRules = ApplyKvTextToConfig(userText, config)
        if paths.CONFIG_PATH then
            WriteConfigToPath(paths.CONFIG_PATH, config)
            modText = ReadFileRaw(paths.CONFIG_PATH)
        end
        state._LastUserConfigText = userText
        state._LastModConfigText = modText
        if logFn then logFn("Hot-reloaded user_config.txt (Arcane Wilds Studio)") end
    elseif modText ~= nil and modText ~= state._LastModConfigText then
        -- Mod folder config.txt was updated (e.g. by in-game Mod Menu):
        -- Apply ONLY the keys that actually changed vs _LastModConfigText so a stale
        -- Mod Menu cache can never clobber untouched settings saved in user_config.txt.
        local diffText = state._LastModConfigText and BuildChangedKvText(state._LastModConfigText, modText) or modText
        if diffText then
            legacyWeightedRules = ApplyKvTextToConfig(diffText, config)
            if paths.USER_CONFIG_PATH then
                WriteConfigToPath(paths.USER_CONFIG_PATH, config)
                userText = ReadFileRaw(paths.USER_CONFIG_PATH)
            end
            if paths.CONFIG_PATH then
                WriteConfigToPath(paths.CONFIG_PATH, config)
                modText = ReadFileRaw(paths.CONFIG_PATH)
            end
        end
        state._LastModConfigText = modText
        state._LastUserConfigText = userText
    end

    if prevDebug ~= config.AllowDebugCommands then
        if config.AllowDebugCommands then
            logFn("Debug mode ENABLED (hotkey: SHIFT + " .. tostring(config.DebugHotkey) .. ")")
        else
            logFn("Debug mode DISABLED")
        end
    end

    local curModMenuQuickCastSig = table.concat({
        tostring(config.QuickCastHotkey1 or ""), tostring(config.QuickCastSpell1 or ""),
        tostring(config.QuickCastHotkey2 or ""), tostring(config.QuickCastSpell2 or ""),
        tostring(config.QuickCastHotkey3 or ""), tostring(config.QuickCastSpell3 or ""),
        tostring(config.QuickCastHotkey4 or ""), tostring(config.QuickCastSpell4 or "")
    }, "|")
    local modMenuQuickCastChanged = (state._LastModMenuQuickCastSig ~= nil) and (state._LastModMenuQuickCastSig ~= curModMenuQuickCastSig)

    ConfigManager.LoadComboRulesFile(paths, config, state, logFn, forceRebuildMacros, legacyWeightedRules)
    ConfigManager.LoadQuickCastFile(paths, config, state, logFn, forceRebuildMacros, modMenuQuickCastChanged)
    local prevUtilRaw = state.LastUtilitySpeedsRaw
    ConfigManager.LoadUtilitySpeedsFile(paths, state, logFn, forceRebuildMacros)
    if state.BaseSpellRegistry and (forceRebuildMacros or state.LastUtilitySpeedsRaw ~= prevUtilRaw) then
        local okUS, us = pcall(require, "utility_spells")
        if okUS and type(us) == "table" and type(us.SyncUtilitySpellOverrides) == "function" then
            pcall(us.SyncUtilitySpellOverrides, state, state.BaseSpellRegistry, logFn)
        end
    end

    -- Refresh cached config snapshots after any internal SaveConfigFile calls above
    state._LastModConfigText = ReadFileRaw(paths.CONFIG_PATH)
    state._LastUserConfigText = paths.USER_CONFIG_PATH and ReadFileRaw(paths.USER_CONFIG_PATH) or nil
end

return ConfigManager
