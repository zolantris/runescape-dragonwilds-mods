-- AgilityAddsStamina - Configuration Loader & Validator
local json = require("json")

local ConfigLoader = {}

function ConfigLoader.Defaults()
    return {
        enabled = true,
        stamina_per_level = 2.0,
        start_level = 1,
        max_bonus = nil,
        debug = false,
    }
end

function ConfigLoader.Validate(raw)
    local cfg = ConfigLoader.Defaults()
    local warnings = {}

    if type(raw) ~= "table" then
        warnings[#warnings + 1] = "Config root is not a JSON object; using defaults."
        return cfg, warnings
    end

    if raw.enabled ~= nil then
        if type(raw.enabled) == "boolean" then
            cfg.enabled = raw.enabled
        else
            warnings[#warnings + 1] = "Invalid 'enabled' (expected boolean); using default true."
        end
    end

    if raw.stamina_per_level ~= nil then
        if type(raw.stamina_per_level) == "number" and raw.stamina_per_level == raw.stamina_per_level then
            if raw.stamina_per_level < 0 then
                warnings[#warnings + 1] = "Negative 'stamina_per_level' clamped to 0."
                cfg.stamina_per_level = 0
            else
                cfg.stamina_per_level = raw.stamina_per_level
            end
        else
            warnings[#warnings + 1] = "Invalid 'stamina_per_level' (expected number); using default 2.0."
        end
    end

    if raw.start_level ~= nil then
        if type(raw.start_level) == "number" and raw.start_level == raw.start_level then
            local floored = math.floor(raw.start_level)
            if floored < 0 then
                warnings[#warnings + 1] = "Negative 'start_level' clamped to 0."
                cfg.start_level = 0
            else
                cfg.start_level = floored
            end
        else
            warnings[#warnings + 1] = "Invalid 'start_level' (expected integer); using default 1."
        end
    end

    if raw.max_bonus ~= nil then
        if type(raw.max_bonus) == "number" and raw.max_bonus == raw.max_bonus then
            if raw.max_bonus < 0 then
                warnings[#warnings + 1] = "Negative 'max_bonus' clamped to 0."
                cfg.max_bonus = 0
            else
                cfg.max_bonus = raw.max_bonus
            end
        else
            warnings[#warnings + 1] = "Invalid 'max_bonus' (expected number or null); ignoring cap."
            cfg.max_bonus = nil
        end
    end

    if raw.debug ~= nil then
        if type(raw.debug) == "boolean" then
            cfg.debug = raw.debug
        else
            warnings[#warnings + 1] = "Invalid 'debug' (expected boolean); using default false."
        end
    end

    return cfg, warnings
end

function ConfigLoader.Load(path)
    if type(path) ~= "string" or path == "" then
        return ConfigLoader.Defaults(), "Empty config path", {}
    end

    local f, openErr = io.open(path, "r")
    if not f then
        return ConfigLoader.Defaults(), "Could not open config file: " .. tostring(openErr), {}
    end

    local content = f:read("*a")
    f:close()

    if not content or content == "" then
        return ConfigLoader.Defaults(), "Config file is empty", {}
    end

    local parsed, decodeErr = json.Decode(content)
    if decodeErr ~= nil then
        return ConfigLoader.Defaults(), "Failed to parse JSON: " .. tostring(decodeErr), {}
    end

    local cfg, warnings = ConfigLoader.Validate(parsed)
    return cfg, nil, warnings
end

return ConfigLoader
