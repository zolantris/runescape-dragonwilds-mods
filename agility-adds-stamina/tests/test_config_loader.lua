local T = require("test_harness")
local ConfigLoader = require("config_loader")

local function withTempFile(content, fn)
    local tmpDir = os.getenv("TEMP") or os.getenv("TMP") or "."
    local path = tmpDir .. "/agility_adds_stamina_test_" .. tostring(math.random(100000, 999999)) .. ".json"
    if content ~= nil then
        local f = assert(io.open(path, "w"))
        f:write(content)
        f:close()
    end
    local ok, err = pcall(fn, path)
    os.remove(path)
    if not ok then
        error(err)
    end
end

T.Suite("ConfigLoader", function()
    T.Test("Defaults returns expected baseline values", function()
        local d = ConfigLoader.Defaults()
        T.AssertTrue(d.enabled)
        T.AssertNear(d.stamina_per_level, 2.0, 1e-6)
        T.AssertEq(d.start_level, 1)
        T.AssertNil(d.max_bonus)
        T.AssertFalse(d.debug)
    end)

    T.Test("Validate preserves explicit false and zero values", function()
        local cfg, warnings = ConfigLoader.Validate({
            enabled = false,
            stamina_per_level = 0,
            start_level = 0,
            max_bonus = 0,
            debug = true,
        })
        T.AssertEq(#warnings, 0)
        T.AssertFalse(cfg.enabled)
        T.AssertNear(cfg.stamina_per_level, 0, 1e-6)
        T.AssertEq(cfg.start_level, 0)
        T.AssertNear(cfg.max_bonus, 0, 1e-6)
        T.AssertTrue(cfg.debug)
    end)

    T.Test("Validate clamps negative numbers and floors start_level", function()
        local cfg, warnings = ConfigLoader.Validate({
            stamina_per_level = -5,
            start_level = -2,
            max_bonus = -10,
        })
        T.AssertEq(#warnings, 3)
        T.AssertNear(cfg.stamina_per_level, 0, 1e-6)
        T.AssertEq(cfg.start_level, 0)
        T.AssertNear(cfg.max_bonus, 0, 1e-6)

        local cfg2 = ConfigLoader.Validate({ start_level = 3.9 })
        T.AssertEq(cfg2.start_level, 3)
    end)

    T.Test("Validate handles invalid field types and non-table root", function()
        local cfg, warnings = ConfigLoader.Validate("not-a-table")
        T.AssertEq(#warnings, 1)
        T.AssertTrue(cfg.enabled)

        local cfg2, w2 = ConfigLoader.Validate({
            enabled = "yes",
            stamina_per_level = "two",
            start_level = {},
            max_bonus = "cap",
            debug = 1,
        })
        T.AssertEq(#w2, 5)
        T.AssertTrue(cfg2.enabled)
        T.AssertNear(cfg2.stamina_per_level, 2.0, 1e-6)
        T.AssertEq(cfg2.start_level, 1)
        T.AssertNil(cfg2.max_bonus)
        T.AssertFalse(cfg2.debug)
    end)

    T.Test("Load reads shipped config.json cleanly", function()
        local cfg, err, warnings = ConfigLoader.Load(_G.MOD_ROOT .. "/config.json")
        T.AssertNil(err)
        T.AssertEq(#warnings, 0)
        T.AssertTrue(cfg.enabled)
        T.AssertNear(cfg.stamina_per_level, 2.0, 1e-6)
        T.AssertEq(cfg.start_level, 1)
        T.AssertNil(cfg.max_bonus)
    end)

    T.Test("Load handles empty path, missing file, empty file, and malformed JSON", function()
        local cfg0, err0 = ConfigLoader.Load("")
        T.AssertNotNil(err0)
        T.AssertTrue(cfg0.enabled)

        local cfg1, err1 = ConfigLoader.Load("nonexistent_agility_adds_stamina_config_12345.json")
        T.AssertNotNil(err1)
        T.AssertContains(err1, "Could not open")
        T.AssertTrue(cfg1.enabled)

        withTempFile("", function(path)
            local cfg2, err2 = ConfigLoader.Load(path)
            T.AssertNotNil(err2)
            T.AssertContains(err2, "empty")
            T.AssertTrue(cfg2.enabled)
        end)

        withTempFile("{ invalid json", function(path)
            local cfg3, err3 = ConfigLoader.Load(path)
            T.AssertNotNil(err3)
            T.AssertContains(err3, "Failed to parse JSON")
            T.AssertTrue(cfg3.enabled)
        end)
    end)
end)
