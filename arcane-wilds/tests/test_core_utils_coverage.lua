-- ArcaneWilds - Comprehensive Coverage Tests for Core Utility Modules
-- Covers: json.lua, schema_migrator.lua, asset_catalog.lua, config_manager.lua, input_blocker.lua

local T = require("test_harness")
local Mock = require("ue4ss_mock")
local Json = require("json")
local SchemaMigrator = require("schema_migrator")
local AssetCatalog = require("asset_catalog")
local ConfigManager = require("config_manager")
local InputBlocker = require("input_blocker")
local SpellScanner = require("spell_scanner")

local function MakeTempDir(prefix)
    local dir = (os.getenv("TEMP") or "/tmp"):gsub("\\", "/") .. "/" .. prefix .. "_" .. tostring(os.time()) .. "_" .. tostring(math.random(100000, 999999))
    if package.config:sub(1, 1) == "\\" then
        os.execute('mkdir "' .. dir:gsub("/", "\\") .. '" >nul 2>nul')
    else
        os.execute('mkdir -p "' .. dir .. '" >/dev/null 2>&1')
    end
    return dir
end

local function CleanupTempDir(dir)
    if not dir or dir == "" then return end
    if package.config:sub(1, 1) == "\\" then
        os.execute('rmdir /s /q "' .. dir:gsub("/", "\\") .. '" >nul 2>nul')
    else
        os.execute('rm -rf "' .. dir .. '" >/dev/null 2>&1')
    end
end

local function WriteFile(path, content)
    local f = assert(io.open(path, "w"))
    f:write(content)
    f:close()
end

--------------------------------------------------------------------------------
-- 1. json.lua edge cases & error paths
--------------------------------------------------------------------------------
T.Suite("json.lua (coverage edge cases)", function()
    T.Test("handles comment EOF, unterminated block comment, lone slash, and empty/non-string inputs", function()
        -- Line comment at EOF without trailing newline
        local v, err = Json.Decode('{"a": 1} // eof comment')
        T.AssertNil(err)
        T.AssertEq(v.a, 1)

        -- Unterminated block comment
        local v2, err2 = Json.Decode('/* unterminated')
        T.AssertNil(v2)
        T.AssertContains(err2, "unterminated block comment")

        -- Lone slash (not // or /*)
        local v3, err3 = Json.Decode('/abc')
        T.AssertNil(v3)
        T.AssertContains(err3, "unexpected character '/'")

        -- Non-string input
        local v4, err4 = Json.Decode(12345)
        T.AssertNil(v4)
        T.AssertContains(err4, "expected string input")

        -- Empty / whitespace-only input
        local v5, err5 = Json.Decode("   \t\r\n  ")
        T.AssertNil(v5)
        T.AssertContains(err5, "empty JSON input")
    end)

    T.Test("rejects invalid string escapes, control chars, malformed numbers, and deep nesting", function()
        local _, e1 = Json.Decode('"\\')
        T.AssertContains(e1, "unterminated escape")

        local _, e2 = Json.Decode('"\\u12"')
        T.AssertContains(e2, "invalid unicode escape")

        local _, e3 = Json.Decode('"\\q"')
        T.AssertContains(e3, "invalid escape character")

        local _, e4 = Json.Decode('"\n"')
        T.AssertContains(e4, "unescaped control character")

        local _, e5 = Json.Decode('-')
        T.AssertContains(e5, "invalid number")

        local _, e6 = Json.Decode('01')
        T.AssertContains(e6, "leading zeros")

        local _, e7 = Json.Decode('1.')
        T.AssertContains(e7, "malformed number")

        local _, e8 = Json.Decode('1e+')
        T.AssertContains(e8, "malformed number")

        -- Missing ':' and missing ',' in object
        local _, e9 = Json.Decode('{"a" 1}')
        T.AssertContains(e9, "expected ':'")

        local _, e10 = Json.Decode('{"a": 1 "b": 2}')
        T.AssertContains(e10, "expected ',' or '}'")

        -- Exceed max nesting depth (> 64) for arrays and objects
        local deepArr = string.rep("[", 66) .. string.rep("]", 66)
        local _, e11 = Json.Decode(deepArr)
        T.AssertContains(e11, "maximum nesting depth")

        local deepObj = string.rep('{"a":', 66) .. '1' .. string.rep("}", 66)
        local _, e12 = Json.Decode(deepObj)
        T.AssertContains(e12, "maximum nesting depth")
    end)

    T.Test("LooksLikeJson recognizes arrays starting with true, false, null", function()
        T.AssertTrue(Json.LooksLikeJson("[true]"))
        T.AssertTrue(Json.LooksLikeJson("[false, true]"))
        T.AssertTrue(Json.LooksLikeJson("[null]"))
        T.AssertFalse(Json.LooksLikeJson("[trueSection]"))
        T.AssertFalse(Json.LooksLikeJson("[falseSection]"))
    end)
end)

--------------------------------------------------------------------------------
-- 2. schema_migrator.lua edge cases & error paths
--------------------------------------------------------------------------------
T.Suite("schema_migrator.lua (coverage edge cases)", function()
    T.Test("v0 custom_spells without spells table initializes empty spells map", function()
        local out, err, notes = SchemaMigrator.Migrate("custom_spells", {})
        T.AssertNil(err)
        T.AssertEq(out.schemaVersion, 1)
        T.AssertEq(type(out.spells), "table")
        T.AssertTrue(#notes >= 1)
    end)

    T.Test("handles missing registry, missing step, throwing step, non-table return, and default note", function()
        -- Missing registry for synthetic kind
        local r1, e1 = SchemaMigrator.Migrate("synthetic_no_reg", { schemaVersion = 0 }, {
            targetVersion = 1,
            registry = false,
        })
        T.AssertNil(r1)
        T.AssertContains(e1, "no migration registry")

        -- Missing step in registry
        local r2, e2 = SchemaMigrator.Migrate("custom_spells", { schemaVersion = 1 }, {
            targetVersion = 2,
            registry = {},
        })
        T.AssertNil(r2)
        T.AssertContains(e2, "missing migration step")

        -- Step throws error
        local r3, e3 = SchemaMigrator.Migrate("custom_spells", { schemaVersion = 1 }, {
            targetVersion = 2,
            registry = {
                [1] = function() error("synthetic boom") end,
            },
        })
        T.AssertNil(r3)
        T.AssertContains(e3, "migration failed")
        T.AssertContains(e3, "synthetic boom")

        -- Step returns non-table
        local r4, e4 = SchemaMigrator.Migrate("custom_spells", { schemaVersion = 1 }, {
            targetVersion = 2,
            registry = {
                [1] = function() return "not a table" end,
            },
        })
        T.AssertNil(r4)
        T.AssertContains(e4, "did not return a table")

        -- Step returns table with no note -> generates default note
        local r5, e5, notes5 = SchemaMigrator.Migrate("custom_spells", { schemaVersion = 1 }, {
            targetVersion = 2,
            registry = {
                [1] = function(doc) return { spells = doc.spells or {} } end,
            },
        })
        T.AssertNil(e5)
        T.AssertEq(r5.schemaVersion, 2)
        T.AssertEq(#notes5, 1)
        T.AssertContains(notes5[1], "Migrated custom_spells v1 -> v2")
    end)
end)

--------------------------------------------------------------------------------
-- 3. asset_catalog.lua edge cases & sorting/merging paths
--------------------------------------------------------------------------------
T.Suite("asset_catalog.lua (coverage edge cases)", function()
    T.Test("merges duplicate spells, existing montages, vfx aliases, globalNameMap, and logs export", function()
        Mock.Reset()
        local tmpDir = MakeTempDir("aw_catalog_cov")
        local ok, err = pcall(function()
            -- Alias file with duplicate alias for same target (covers lines 71-73)
            local vfxNamesPath = tmpDir .. "/vfx_names.txt"
            WriteFile(vfxNamesPath, table.concat({
                "# VFX aliases",
                "FireBurst = /Game/VFX/NS_FireBurst.NS_FireBurst",
                "fireburst = /Game/VFX/NS_FireBurst.NS_FireBurst # duplicate case-insensitive",
                "FlameWave = /Game/VFX/NS_FireBurst.NS_FireBurst",
            }, "\n") .. "\n")

            local outPath = tmpDir .. "/detected_catalog.json"

            -- Missing alias file returns empty maps cleanly (line 54)
            local byT, dMap = AssetCatalog.LoadAliasFile(tmpDir .. "/nonexistent.txt")
            T.AssertEq(next(byT), nil)
            T.AssertEq(next(dMap), nil)

            -- Seed existing catalog with partial spell + montages + vfx without shortName
            local existingCatalog = {
                schemaVersion = 1,
                categories = { "Fire", "Air" },
                spells = {
                    { shortName = "DA_Spell_Fire_01", fullName = "", category = "", stepIndex = 1, aliases = { "fire1" } },
                    { shortName = "DA_Spell_Air_01", fullName = "/Game/Spells/DA_Spell_Air_01", category = "Air", stepIndex = 1 },
                    { shortName = "DA_Spell_Air_02", fullName = "/Game/Spells/DA_Spell_Air_02", category = "Air", stepIndex = 2 },
                },
                vfx = {
                    { path = "/Game/VFX/NS_FireBurst.NS_FireBurst", shortName = "" },
                    { path = "/Game/VFX/NS_DupA.NS_Same", shortName = "NS_Same" },
                    { path = "/Game/VFX/NS_DupB.NS_Same", shortName = "NS_Same" },
                },
                montages = {
                    { shortName = "AM_Cast_A", path = "/Game/Anim/AM_Cast_A.AM_Cast_A" },
                    { shortName = "AM_Cast_B", path = "/Game/Anim/AM_Cast_B.AM_Cast_B" },
                    { shortName = "AM_Cast_A", path = "/Game/Anim/Alt/AM_Cast_A.AM_Cast_A" },
                },
            }

            local logs = {}
            local catalog, expErr = AssetCatalog.ExportCatalogFile(outPath, {
                existingCatalog = existingCatalog,
                vfxNamesPath = vfxNamesPath,
                globalNameMap = {
                    firebolt = "DA_Spell_Fire_01",
                },
                baseSpellRegistry = {
                    ["da_spell_fire_01"] = {
                        shortName = "DA_Spell_Fire_01",
                        fullName = "/Game/Spells/DA_Spell_Fire_01.DA_Spell_Fire_01",
                        categoryTag = "Fire",
                        stepIndex = 1,
                        montageName = "AM_Fire_01",
                        isModded = true,
                        isSpecialSpell = true,
                    },
                },
            }, function(msg)
                logs[#logs + 1] = msg
            end)

            T.AssertNil(expErr)
            T.AssertNotNil(catalog)
            T.AssertTrue(#logs == 1)
            T.AssertContains(logs[1], "Exported detected_catalog.json")

            -- Verify duplicate spell fields were enriched (lines 168-172)
            local fireSpell = nil
            for _, sp in ipairs(catalog.spells) do
                if sp.shortName == "DA_Spell_Fire_01" then
                    fireSpell = sp
                    break
                end
            end
            T.AssertNotNil(fireSpell)
            T.AssertEq(fireSpell.category, "Fire")
            T.AssertEq(fireSpell.montage, "AM_Fire_01")
            T.AssertTrue(fireSpell.isModded)
            T.AssertTrue(fireSpell.isSpecial)

            -- Verify VFX aliases merged from vfx_names.txt (lines 317-328)
            local fireVfx = nil
            for _, v in ipairs(catalog.vfx) do
                if v.shortName == "NS_FireBurst" then
                    fireVfx = v
                    break
                end
            end
            T.AssertNotNil(fireVfx)
            T.AssertTrue(#fireVfx.aliases >= 2)
        end)
        CleanupTempDir(tmpDir)
        if not ok then error(err) end
    end)

    T.Test("ExportCatalogFile returns error when output path cannot be opened", function()
        Mock.Reset()
        local badPath = "Z:/nonexistent_dir_xyz_99999/sub/detected_catalog.json"
        local cat, err = AssetCatalog.ExportCatalogFile(badPath, {})
        T.AssertNil(cat)
        T.AssertNotNil(err)
    end)
end)

--------------------------------------------------------------------------------
-- 4. config_manager.lua edge cases & error paths
--------------------------------------------------------------------------------
T.Suite("config_manager.lua (coverage edge cases)", function()
    T.Test("RebuildMergedRegistry merges BaseSpellRegistry and CustomSpellDefs into SpellRegistry & DiscoveredLookup", function()
        Mock.Reset()
        SpellScanner.ClearSnapshots()

        local baseSpellObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01")
        local state = {
            BaseSpellRegistry = {
                ["da_spell_primary_air_01"] = {
                    shortName = "DA_Spell_Primary_Air_01",
                    fullName = "/Game/Spells/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01",
                    spellObj = baseSpellObj,
                    montageName = "AM_Air_01",
                },
            },
            CustomSpellDefs = {
                ["mycustomair"] = {
                    name = "MyCustomAir",
                    baseSpell = "DA_Spell_Primary_Air_01",
                    enabled = true,
                },
            },
            SpellChains = {},
            RuneItemDataCache = {},
            SpellRegistry = {},
            DiscoveredLookup = {},
        }

        ConfigManager.RebuildMergedRegistry(state)
        T.AssertNotNil(state.SpellRegistry["da_spell_primary_air_01"])
        T.AssertNotNil(state.SpellRegistry["mycustomair"])
        T.AssertEq(state.DiscoveredLookup["am_air_01"], "DA_Spell_Primary_Air_01")
        T.AssertEq(state.DiscoveredLookup["mycustomair"], "MyCustomAir")
    end)

    T.Test("LoadCustomSpellsFile handles enabledDefaults, malformed user_spells.json, and invalid user spells", function()
        Mock.Reset()
        local tmpDir = MakeTempDir("aw_cfg_custom_cov")
        local ok, err = pcall(function()
            local paths = {
                CUSTOM_SPELLS_JSON_PATH = tmpDir .. "/custom_spells.json",
                CUSTOM_SPELLS_PATH = tmpDir .. "/custom_spells.txt",
                USER_SPELLS_PATH = tmpDir .. "/user_spells.json",
            }
            WriteFile(paths.CUSTOM_SPELLS_JSON_PATH, Json.Encode({
                schemaVersion = 1,
                spells = {
                    DisabledByDefault = {
                        enabled = false,
                        baseSpell = "DA_Spell_Primary_Air_01",
                    },
                },
            }))

            -- 1. Enable a disabled-by-default spell via enabledDefaults
            WriteFile(paths.USER_SPELLS_PATH, Json.Encode({
                schemaVersion = 1,
                enabledDefaults = { "DisabledByDefault" },
                spells = {},
            }))

            local state = {}
            local logs = {}
            local logFn = function(m) logs[#logs + 1] = m end
            local changed = ConfigManager.LoadCustomSpellsFile(paths, state, logFn)
            T.AssertTrue(changed)
            T.AssertNotNil(state.CustomSpellDefs["disabledbydefault"])

            -- 2. Malformed user_spells.json -> preserves previous valid spells
            WriteFile(paths.USER_SPELLS_PATH, "{ broken json")
            local changed2 = ConfigManager.LoadCustomSpellsFile(paths, state, logFn)
            T.AssertFalse(changed2)
            T.AssertContains(state.LastCustomSpellsError, "user_spells.json")
            T.AssertNotNil(state.CustomSpellDefs["disabledbydefault"])

            -- 3. Invalid spells payload inside user_spells.json (e.g. non-table spell)
            WriteFile(paths.USER_SPELLS_PATH, Json.Encode({
                schemaVersion = 1,
                spells = "not_a_table",
            }))
            local changed3 = ConfigManager.LoadCustomSpellsFile(paths, state, logFn)
            -- Migrator normalizes non-table spells to {}, so test invalid JSON inside custom_spells.json
            T.AssertTrue(changed3)
        end)
        CleanupTempDir(tmpDir)
        if not ok then error(err) end
    end)

    T.Test("LoadComboRulesFile handles malformed/future user_combos.json, legacy fallback, and DebugMode logging", function()
        Mock.Reset()
        local tmpDir = MakeTempDir("aw_cfg_combo_cov")
        local ok, err = pcall(function()
            local paths = {
                CONFIG_PATH = tmpDir .. "/config.txt",
                SPELL_NAMES_PATH = tmpDir .. "/spell_names.txt",
                CUSTOM_SPELLS_JSON_PATH = tmpDir .. "/custom_spells.json",
                COMBO_RULES_JSON_PATH = tmpDir .. "/combo_rules.json",
                COMBO_RULES_PATH = tmpDir .. "/combo_rules.txt",
                USER_COMBOS_PATH = tmpDir .. "/user_combos.json",
            }
            WriteFile(paths.CUSTOM_SPELLS_JSON_PATH, '{"schemaVersion":1,"spells":{}}')

            local spellObj = Mock.MakeUObject("DominionSpellData /Game/Spells/DA_Spell_Primary_Air_01.DA_Spell_Primary_Air_01")
            local config = { DebugMode = true }
            local state = {
                BaseSpellRegistry = {},
                SpellRegistry = {
                    ["da_spell_primary_air_01"] = {
                        shortName = "DA_Spell_Primary_Air_01",
                        fullName = "/Game/Spells/DA_Spell_Primary_Air_01",
                        montageName = "AM_Air_01",
                        spellObj = spellObj,
                    },
                },
                DiscoveredLookup = { ["da_spell_primary_air_01"] = "DA_Spell_Primary_Air_01" },
                ParsedMacros = {},
            }
            local logs = {}
            local logFn = function(m) logs[#logs + 1] = m end

            -- 1. No combo_rules file -> creates file using legacyRuleFallback
            ConfigManager.LoadComboRulesFile(paths, config, state, logFn, false, "Air@1:1.0 # inline comment")
            T.AssertTrue(#state.ParsedMacros >= 1)

            -- 2. LogParsedMacrosSpellMapping with DebugMode=false returns early
            local beforeCount = #logs
            ConfigManager.LogParsedMacrosSpellMapping({ DebugMode = false, AllowDebugCommands = false }, state, logFn)
            T.AssertEq(#logs, beforeCount)

            -- 3. LogParsedMacrosSpellMapping with empty ParsedMacros
            ConfigManager.LogParsedMacrosSpellMapping(config, { ParsedMacros = {} }, logFn, "EmptyTest")
            T.AssertTrue(#logs > beforeCount)

            -- 4. DescribeStepDescriptor for unresolved and matched tokens
            local descUnres = ConfigManager.DescribeStepDescriptor(state, { element = "air" }, { token = "unknown_tok" })
            T.AssertContains(descUnres, "UNRESOLVED")
            local descExact = ConfigManager.DescribeStepDescriptor(state, { element = "air" }, {
                token = "DA_Spell_Primary_Air_01",
                assetName = "DA_Spell_Primary_Air_01",
            })
            T.AssertContains(descExact, "AM_Air_01")
            local descAlias = ConfigManager.DescribeStepDescriptor(state, { element = "air" }, {
                token = "air1",
                assetName = "DA_Spell_Primary_Air_01",
            })
            T.AssertContains(descAlias, "'air1' -> DA_Spell_Primary_Air_01")

            -- 5. Malformed user_combos.json -> preserves previous macros
            WriteFile(paths.USER_COMBOS_PATH, "{ bad json")
            ConfigManager.LoadComboRulesFile(paths, config, state, logFn, false)
            T.AssertContains(state.LastComboRulesError, "user_combos.json")

            -- 6. Future schemaVersion in user_combos.json -> preserves previous macros
            WriteFile(paths.USER_COMBOS_PATH, '{"schemaVersion": 999, "rules": []}')
            ConfigManager.LoadComboRulesFile(paths, config, state, logFn, false)
            T.AssertContains(state.LastComboRulesError, "user_combos.json")
        end)
        CleanupTempDir(tmpDir)
        if not ok then error(err) end
    end)

    T.Test("LoadQuickCastFile creates default quick_cast.txt from config and parses modifier variants", function()
        Mock.Reset()
        local tmpDir = MakeTempDir("aw_cfg_qc_cov")
        local ok, err = pcall(function()
            local paths = {
                CONFIG_PATH = tmpDir .. "/config.txt",
                QUICK_CAST_PATH = tmpDir .. "/quick_cast.txt",
                USER_QUICK_CAST_PATH = tmpDir .. "/user_quick_cast.json",
            }
            local config = {
                QuickCastRequireModifier = true,
                QuickCastHotkey1 = "1",
                QuickCastSpell1 = "Air.1",
                QuickCastHotkey2 = "2",
                QuickCastSpell2 = "Fire.1",
            }
            local state = {}
            local logs = {}
            local logFn = function(m) logs[#logs + 1] = m end

            -- Creates quick_cast.txt from config when missing
            ConfigManager.LoadQuickCastFile(paths, config, state, logFn)
            T.AssertTrue(#state.QuickCastBindings >= 2)

            -- Parse inline comments, RMB+, OFF+, and bare key lines
            WriteFile(paths.QUICK_CAST_PATH, table.concat({
                "RMB + Q = Air.1 # inline comment",
                "OFF + E = Fire.1",
                "R = Earth.1",
            }, "\n") .. "\n")
            ConfigManager.LoadQuickCastFile(paths, config, state, logFn)
            T.AssertEq(#state.QuickCastBindings, 3)
            T.AssertEq(state.QuickCastBindings[1].modifier, "BLOCK")
            T.AssertEq(state.QuickCastBindings[2].modifier, "NONE")
            T.AssertEq(state.QuickCastBindings[3].modifier, "BLOCK")

            -- Future schemaVersion in user_quick_cast.json falls back cleanly
            WriteFile(paths.USER_QUICK_CAST_PATH, '{"schemaVersion": 999, "bindings": []}')
            ConfigManager.LoadQuickCastFile(paths, config, state, logFn)
            T.AssertEq(#state.QuickCastBindings, 3)
        end)
        CleanupTempDir(tmpDir)
        if not ok then error(err) end
    end)
end)

--------------------------------------------------------------------------------
-- 5. input_blocker.lua comprehensive coverage
--------------------------------------------------------------------------------
T.Suite("input_blocker.lua (coverage edge cases)", function()
    local function MakeKeyFns()
        local function parseKeyList(raw)
            local out = {}
            for tok in tostring(raw or ""):gmatch("[^,|;]+") do
                local t = tok:gsub("^%s*(.-)%s*$", "%1")
                if t ~= "" then out[#out + 1] = t end
            end
            return out
        end
        local function normalizeKey(k) return tostring(k or "") end
        return parseKeyList, normalizeKey
    end

    local function SetupBlockerMocks(opts)
        opts = opts or {}
        Mock.Reset()
        local imcClass = Mock.MakeUObject("Class /Script/EnhancedInput.InputMappingContext")
        local iaClass = Mock.MakeUObject("Class /Script/EnhancedInput.InputAction")
        Mock.RegisterPath("/Script/EnhancedInput.InputMappingContext", imcClass)
        Mock.RegisterPath("/Script/EnhancedInput.InputAction", iaClass)

        if opts.mapKeyFn then
            Mock.RegisterPath("/Script/EnhancedInput.InputMappingContext:MapKey", opts.mapKeyFn)
        end

        if opts.withGameInstance ~= false then
            local gi = Mock.MakeUObject("DominionGameInstance /Game/Persistent.GameInstance_0")
            Mock.RegisterClassInstance("GameInstance", gi)
        end

        local sub = nil
        if opts.withSubsystem ~= false then
            sub = Mock.MakeUObject("EnhancedInputLocalPlayerSubsystem /Game/Persistent.EnhancedInputLocalPlayerSubsystem_0")
            sub._contexts = {}
            function sub:AddMappingContext(imc, prio, addOpts)
                if opts.failAdd then error("AddMappingContext boom") end
                self._contexts[imc] = prio
            end
            function sub:RemoveMappingContext(imc, remOpts)
                if opts.failRemove then error("RemoveMappingContext boom") end
                self._contexts[imc] = nil
            end
            function sub:HasMappingContext(imc, outPrio)
                if opts.failHas then error("HasMappingContext boom") end
                return self._contexts[imc] ~= nil
            end
            Mock.RegisterClassInstance("EnhancedInputLocalPlayerSubsystem", sub)
        end

        local pc = Mock.MakeUObject("PlayerController /Game/Persistent.PlayerController_0")
        pc.CurrentInputMode = opts.inputMode or Mock.MakeUObject("InputMode /Game/InputMode_0")
        return pc, sub, imcClass, iaClass
    end

    T.Test("GetDebugStatus formats active, source, sub, keys, and broken fields", function()
        Mock.Reset()
        local statusEmpty = InputBlocker.GetDebugStatus({})
        T.AssertContains(statusEmpty, "BlockerActive=false")
        T.AssertContains(statusEmpty, "Source=None")
        T.AssertContains(statusEmpty, "Broken=false")

        local sub = Mock.MakeUObject("EnhancedInputLocalPlayerSubsystem /Game/Sub_0")
        local statusActive = InputBlocker.GetDebugStatus({
            _QuickCastInputBlocked = true,
            _QuickCastBlockerSource = "StaticConstructObject",
            _QuickCastSub = sub,
            _QuickCastBlockerSig = "Q,I",
            _QuickCastBlockerBroken = false,
        })
        T.AssertContains(statusActive, "BlockerActive=true")
        T.AssertContains(statusActive, "Source=StaticConstructObject")
        T.AssertContains(statusActive, "SubValid=true")
        T.AssertContains(statusActive, "Keys=[Q,I]")
    end)

    T.Test("CollectActiveSuppressedKeys handles invalid pc, RequireModifier=false, and all modifier exclusions", function()
        Mock.Reset()
        local parseKeyList, normalizeKey = MakeKeyFns()
        local pc = Mock.MakeUObject("PlayerController /Game/PC_0")

        -- Invalid pc / empty bindings
        T.AssertEq(#InputBlocker.CollectActiveSuppressedKeys({ Enabled = true }, nil, {}, parseKeyList, function() return true end, normalizeKey), 0)

        -- QuickCastRequireModifier = false disables BLOCK modifier bindings
        local keysNoMod = InputBlocker.CollectActiveSuppressedKeys(
            { Enabled = true, QuickCastRequireModifier = false },
            pc,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList,
            function() return true end,
            normalizeKey
        )
        T.AssertEq(#keysNoMod, 0)

        -- Test all config.ModifierKey branches (SHIFT, ALT, CTRL, MOUSE4, MOUSE5, MMB, custom F)
        local modCases = {
            { mk = "SHIFT", excluded = "LeftShift" },
            { mk = "ALT", excluded = "LeftAlt" },
            { mk = "CTRL", excluded = "LeftControl" },
            { mk = "MOUSE4", excluded = "ThumbMouseButton" },
            { mk = "MOUSE5", excluded = "ThumbMouseButton2" },
            { mk = "MMB", excluded = "MiddleMouseButton" },
            { mk = "F", excluded = "F" },
        }
        for _, mc in ipairs(modCases) do
            local keys = InputBlocker.CollectActiveSuppressedKeys(
                { Enabled = true, ModifierKey = mc.mk },
                pc,
                { { modifier = "BLOCK", keysRaw = mc.excluded .. ", Q", target = "Air.1" } },
                parseKeyList,
                function() return true end,
                normalizeKey
            )
            T.AssertEq(#keys, 1, "ModifierKey=" .. mc.mk .. " should exclude " .. mc.excluded)
            T.AssertEq(keys[1], "Q")
        end

        -- Test direct binding modifiers ALT, CTRL, and custom key
        local keysDirect = InputBlocker.CollectActiveSuppressedKeys(
            { Enabled = true },
            pc,
            {
                { modifier = "ALT", keysRaw = "LeftAlt, I", target = "Air.1" },
                { modifier = "CTRL", keysRaw = "LeftControl, K", target = "Fire.1" },
                { modifier = "G", keysRaw = "G, T", target = "Earth.1" },
            },
            parseKeyList,
            function() return true end,
            normalizeKey
        )
        T.AssertEq(#keysDirect, 3)
    end)

    T.Test("ValidateMapKeySignature detects mismatch and disables blocker cleanly", function()
        local badMapKey = Mock.MakeUObject("Function /Script/EnhancedInput.InputMappingContext:MapKey")
        function badMapKey:ForEachProperty(cb)
            cb({ GetFName = function() return { ToString = function() return "WrongParam1" end } end })
            cb({ GetFName = function() return { ToString = function() return "WrongParam2" end } end })
        end
        local pc = SetupBlockerMocks({ mapKeyFn = badMapKey })
        local parseKeyList, normalizeKey = MakeKeyFns()
        local state = {}
        local logs = {}

        local ok1 = InputBlocker.Sync(
            { Enabled = true }, state, pc,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey,
            function(m) logs[#logs + 1] = m end
        )
        T.AssertFalse(ok1)
        T.AssertEq(state._QuickCastBlockerBroken, "MapKey signature mismatch")
        T.AssertTrue(#logs >= 1)

        -- Second call hits early _QuickCastBlockerBroken return
        local ok2 = InputBlocker.Sync(
            { Enabled = true }, state, pc,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey
        )
        T.AssertFalse(ok2)
    end)

    T.Test("falls back to PakAsset when StaticConstructObject fails, and logs debug messages", function()
        local pc = SetupBlockerMocks()
        local parseKeyList, normalizeKey = MakeKeyFns()

        -- Force StaticConstructObject to fail
        local origSCO = _G.StaticConstructObject
        _G.StaticConstructObject = function() error("SCO unavailable") end

        -- Register PakAsset fallback objects
        local pakImc = Mock.MakeUObject("InputMappingContext /Game/Mods/ArcaneWilds/IMC_ArcaneWildsQuickCastBlock.IMC_ArcaneWildsQuickCastBlock")
        function pakImc:UnmapAll() self._keys = {} end
        function pakImc:MapKey(ia, keyStruct) self._keys = self._keys or {}; self._keys[#self._keys + 1] = keyStruct.KeyName end
        local pakIa = Mock.MakeUObject("InputAction /Game/Mods/ArcaneWilds/IA_ArcaneWildsKeyBlocker.IA_ArcaneWildsKeyBlocker")
        Mock.RegisterPath("/Game/Mods/ArcaneWilds/IMC_ArcaneWildsQuickCastBlock.IMC_ArcaneWildsQuickCastBlock", pakImc)
        Mock.RegisterPath("/Game/Mods/ArcaneWilds/IA_ArcaneWildsKeyBlocker.IA_ArcaneWildsKeyBlocker", pakIa)

        local ok, err = pcall(function()
            local state = {}
            local logs, debugLogs = {}, {}
            local res = InputBlocker.Sync(
                { Enabled = true }, state, pc,
                { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
                parseKeyList, function() return true end, normalizeKey,
                function(m) logs[#logs + 1] = m end,
                function(m) debugLogs[#debugLogs + 1] = m end
            )
            T.AssertTrue(res)
            T.AssertEq(state._QuickCastBlockerSource, "PakAsset")
            T.AssertTrue(#logs >= 1)
            T.AssertTrue(#debugLogs >= 2)

            -- Trigger input mode change -> re-applied debug log
            pc.CurrentInputMode = Mock.MakeUObject("InputMode /Game/InputMode_1")
            local res2 = InputBlocker.Sync(
                { Enabled = true }, state, pc,
                { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
                parseKeyList, function() return true end, normalizeKey,
                function(m) logs[#logs + 1] = m end,
                function(m) debugLogs[#debugLogs + 1] = m end
            )
            T.AssertTrue(res2)

            -- Clear with debugLogFn
            InputBlocker.Clear(state, function(m) logs[#logs + 1] = m end, function(m) debugLogs[#debugLogs + 1] = m end)
            T.AssertFalse(state._QuickCastInputBlocked)
        end)
        _G.StaticConstructObject = origSCO
        if not ok then error(err) end
    end)

    T.Test("handles missing subsystem, UnmapAll error, MapKey fallback to bridgeCDO, and Add/Remove errors", function()
        local parseKeyList, normalizeKey = MakeKeyFns()

        -- 1. Missing subsystem returns false
        local pcNoSub = SetupBlockerMocks({ withSubsystem = false })
        local stNoSub = {}
        local rNoSub = InputBlocker.Sync(
            { Enabled = true }, stNoSub, pcNoSub,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey
        )
        T.AssertFalse(rNoSub)

        -- 2. MapKey throws -> falls back to bridgeCDO:MapKeySafe (success), then AddMappingContext fails
        local pcFailAdd = SetupBlockerMocks({ failAdd = true, failRemove = true, failHas = true })
        local bridgeCDO = Mock.MakeUObject("BFL /Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C")
        local bridgeCalled = 0
        function bridgeCDO:MapKeySafe(imc, ia, keyStruct)
            bridgeCalled = bridgeCalled + 1
        end
        Mock.RegisterPath("/Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C", bridgeCDO)

        local stBridge = {}
        local imcFailMap = Mock.MakeUObject("InputMappingContext /Game/IMC_FailMap")
        function imcFailMap:UnmapAll() end
        function imcFailMap:MapKey() error("MapKey native fail") end
        local iaOk = Mock.MakeUObject("InputAction /Game/IA_Ok")
        stBridge._QuickCastIMC = imcFailMap
        stBridge._QuickCastIA = iaOk

        local logs = {}
        local rFailAdd = InputBlocker.Sync(
            { Enabled = true }, stBridge, pcFailAdd,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey,
            function(m) logs[#logs + 1] = m end
        )
        T.AssertFalse(rFailAdd)
        T.AssertEq(bridgeCalled, 1)
        T.AssertTrue(#logs >= 1)

        -- Force RemoveMappingContext failure log via Clear
        stBridge._QuickCastInputBlocked = true
        InputBlocker.Clear(stBridge, function(m) logs[#logs + 1] = m end)
        T.AssertFalse(stBridge._QuickCastInputBlocked)

        -- 3. UnmapAll throws -> logs warning and returns false
        local pcUnmap = SetupBlockerMocks()
        local stUnmap = {}
        local imcBadUnmap = Mock.MakeUObject("InputMappingContext /Game/IMC_BadUnmap")
        function imcBadUnmap:UnmapAll() error("UnmapAll boom") end
        stUnmap._QuickCastIMC = imcBadUnmap
        stUnmap._QuickCastIA = Mock.MakeUObject("InputAction /Game/IA_Ok2")
        local unmapLogs = {}
        local rUnmap = InputBlocker.Sync(
            { Enabled = true }, stUnmap, pcUnmap,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey,
            function(m) unmapLogs[#unmapLogs + 1] = m end
        )
        T.AssertFalse(rUnmap)
        T.AssertTrue(#unmapLogs >= 1)

        -- 4. MapKey fails AND bridgeCDO fails -> mappedCount == 0 -> logs warning and returns false
        local pcMapFail = SetupBlockerMocks()
        local badBridge = Mock.MakeUObject("BFL /Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C")
        function badBridge:MapKeySafe() error("bridge boom") end
        Mock.RegisterPath("/Game/Mods/ArcaneWilds/BFL_ArcaneWildsDamage.Default__BFL_ArcaneWildsDamage_C", badBridge)

        local stMapFail = {}
        local imcBadMap = Mock.MakeUObject("InputMappingContext /Game/IMC_BadMap")
        function imcBadMap:UnmapAll() end
        function imcBadMap:MapKey() error("map boom") end
        stMapFail._QuickCastIMC = imcBadMap
        stMapFail._QuickCastIA = Mock.MakeUObject("InputAction /Game/IA_Ok3")
        local mapFailLogs = {}
        local rMapFail = InputBlocker.Sync(
            { Enabled = true }, stMapFail, pcMapFail,
            { { modifier = "BLOCK", keysRaw = "Q", target = "Air.1" } },
            parseKeyList, function() return true end, normalizeKey,
            function(m) mapFailLogs[#mapFailLogs + 1] = m end
        )
        T.AssertFalse(rMapFail)
        T.AssertTrue(#mapFailLogs >= 1)
    end)
end)
