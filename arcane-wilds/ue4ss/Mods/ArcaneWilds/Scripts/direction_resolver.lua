-- Arcane Wilds - Controller / Movement Direction Resolver
-- Pure-Lua + UE4SS-safe directional resolution for directional animations and directional spells.

local DirectionResolver = {}

DirectionResolver.DIRECTIONS = { "forward", "back", "right", "left" }

local DIR_ALIASES = {
    forward = "forward",
    fwd = "forward",
    f = "forward",
    front = "forward",
    back = "back",
    backward = "back",
    backwards = "back",
    bck = "back",
    b = "back",
    right = "right",
    rt = "right",
    r = "right",
    left = "left",
    lf = "left",
    l = "left",
}

local function Trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function IsValidUObject(obj)
    if obj == nil then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

function DirectionResolver.NormalizeDirectionName(name)
    if type(name) ~= "string" then return nil end
    local key = Trim(name):lower()
    return DIR_ALIASES[key]
end

-- Normalize a directional map table ({ forward, back, right, left, default }).
-- Returns nil if the table has no non-empty directional entries.
function DirectionResolver.NormalizeDirectionalMap(rawMap)
    if type(rawMap) ~= "table" then return nil end
    local out = {}
    local count = 0
    for k, v in pairs(rawMap) do
        if type(k) == "string" and v ~= nil then
            local valStr = Trim(tostring(v))
            if valStr ~= "" then
                local kl = Trim(k):lower()
                if kl == "default" or kl == "fallback" then
                    local normDef = DirectionResolver.NormalizeDirectionName(valStr)
                    out.default = normDef or valStr
                else
                    local normDir = DirectionResolver.NormalizeDirectionName(kl)
                    if normDir then
                        out[normDir] = valStr
                        count = count + 1
                    end
                end
            end
        end
    end
    if count == 0 and not out.default then
        return nil
    end
    if not out.default then
        out.default = "back"
    end
    return out
end

-- Resolve cardinal direction from local-space (forward, right) axes.
-- Tie-breaking rules:
--   - Neutral / deadzone (including W+S equal or A+D equal -> 0,0): returns defaultDir (defaults to "back")
--   - Forward+Right equal or Forward+Left equal (|forward| >= |right| - eps, forward > 0): "forward"
--   - Back+Right equal or Back+Left equal (|forward| >= |right| - eps, forward < 0): "back"
--   - Otherwise closest cardinal direction wins.
function DirectionResolver.ResolveFromLocalAxes(forward, right, defaultDir, opts)
    local deadzone = (type(opts) == "table" and tonumber(opts.deadzone)) or 0.05
    local eps = (type(opts) == "table" and tonumber(opts.tieEpsilon)) or 1e-4
    local fallback = DirectionResolver.NormalizeDirectionName(defaultDir) or "back"

    local f = tonumber(forward) or 0.0
    local r = tonumber(right) or 0.0
    local absF = math.abs(f)
    local absR = math.abs(r)

    if absF < deadzone and absR < deadzone then
        return fallback, true
    end

    if absF >= (absR - eps) then
        if f > 0 then
            return "forward", false
        end
        return "back", false
    end

    if r > 0 then
        return "right", false
    end
    return "left", false
end

local function ExtractVecXY(vec)
    if type(vec) ~= "table" and type(vec) ~= "userdata" then
        return 0.0, 0.0
    end
    local x, y = 0.0, 0.0
    pcall(function()
        x = tonumber(vec.X or vec.x) or 0.0
        y = tonumber(vec.Y or vec.y) or 0.0
    end)
    return x, y
end

-- Read world-space movement input vector (X, Y) from pawn / CharacterMovement.
function DirectionResolver.GetPlayerMovementInput(pawn, pc)
    if not IsValidUObject(pawn) then
        return 0.0, 0.0
    end

    -- 1. Pending movement input (most immediate frame input from keyboard/gamepad)
    local ix, iy = 0.0, 0.0
    pcall(function()
        if pawn.GetPendingMovementInputVector then
            local v = pawn:GetPendingMovementInputVector()
            ix, iy = ExtractVecXY(v)
        end
    end)
    if math.abs(ix) > 1e-4 or math.abs(iy) > 1e-4 then
        return ix, iy
    end

    -- 2. Last movement input vector
    pcall(function()
        if pawn.GetLastMovementInputVector then
            local v = pawn:GetLastMovementInputVector()
            ix, iy = ExtractVecXY(v)
        end
    end)
    if math.abs(ix) > 1e-4 or math.abs(iy) > 1e-4 then
        return ix, iy
    end

    -- 3. CharacterMovement current acceleration (reflects active WASD/stick input)
    pcall(function()
        local mc = pawn.CharacterMovement
        if IsValidUObject(mc) then
            local v = nil
            if mc.GetCurrentAcceleration then
                v = mc:GetCurrentAcceleration()
            elseif mc.Acceleration ~= nil then
                v = mc.Acceleration
            end
            if v ~= nil then
                ix, iy = ExtractVecXY(v)
            end
        end
    end)
    return ix, iy
end

-- Get reference yaw (degrees) from the pawn's actual facing orientation
-- (GetActorForwardVector -> K2_GetActorRotation -> GetActorRotation),
-- falling back to PlayerController control rotation only if actor orientation is unavailable.
function DirectionResolver.GetReferenceYaw(pawn, pc)
    local yaw = nil
    if IsValidUObject(pawn) then
        pcall(function()
            if pawn.GetActorForwardVector then
                local fwd = pawn:GetActorForwardVector()
                local fx, fy = ExtractVecXY(fwd)
                if math.abs(fx) > 1e-4 or math.abs(fy) > 1e-4 then
                    yaw = math.deg(math.atan(fy, fx))
                end
            end
        end)
    end
    if yaw == nil and IsValidUObject(pawn) then
        pcall(function()
            if pawn.K2_GetActorRotation then
                local rot = pawn:K2_GetActorRotation()
                if rot ~= nil then
                    yaw = tonumber(rot.Yaw or rot.yaw)
                end
            end
        end)
    end
    if yaw == nil and IsValidUObject(pawn) then
        pcall(function()
            if pawn.GetActorRotation then
                local rot = pawn:GetActorRotation()
                if rot ~= nil then
                    yaw = tonumber(rot.Yaw or rot.yaw)
                end
            end
        end)
    end
    if yaw == nil and IsValidUObject(pc) then
        pcall(function()
            if pc.GetControlRotation then
                local cr = pc:GetControlRotation()
                if cr ~= nil then
                    yaw = tonumber(cr.Yaw or cr.yaw)
                end
            end
        end)
    end
    if yaw == nil and IsValidUObject(pawn) then
        pcall(function()
            if pawn.GetController then
                local ctrl = pawn:GetController()
                if IsValidUObject(ctrl) and ctrl.GetControlRotation then
                    local cr = ctrl:GetControlRotation()
                    if cr ~= nil then
                        yaw = tonumber(cr.Yaw or cr.yaw)
                    end
                end
            end
        end)
    end
    return yaw or 0.0
end

-- Project world-space movement input onto the player's local forward/right axes and resolve cardinal direction.
function DirectionResolver.ResolvePlayerDirection(pawn, pc, defaultDir, opts)
    local ix, iy = DirectionResolver.GetPlayerMovementInput(pawn, pc)
    local mag = math.sqrt(ix * ix + iy * iy)
    local deadzone = (type(opts) == "table" and tonumber(opts.deadzone)) or 0.05
    if mag < deadzone then
        local fallback = DirectionResolver.NormalizeDirectionName(defaultDir) or "back"
        return fallback, true
    end

    -- Normalize to unit vector so acceleration magnitudes (e.g. 2048 cm/s^2) and stick magnitudes behave identically
    local nx, ny = ix / mag, iy / mag
    local yawDeg = DirectionResolver.GetReferenceYaw(pawn, pc)
    local yawRad = math.rad(yawDeg)
    local fwdX = math.cos(yawRad)
    local fwdY = math.sin(yawRad)
    -- UE left-handed Z-up: +X forward, +Y right -> rotating +90 deg around Z gives (-sin, cos)
    local rightX = -math.sin(yawRad)
    local rightY = math.cos(yawRad)

    local localForward = nx * fwdX + ny * fwdY
    local localRight = nx * rightX + ny * rightY

    return DirectionResolver.ResolveFromLocalAxes(localForward, localRight, defaultDir, opts)
end

-- Pick a configured value (montage asset name or spell name) from a directional map based on player input.
-- Returns: selectedValue, resolvedDirection, usedFallback
function DirectionResolver.PickDirectionalValue(dirMap, pawn, pc, opts)
    if type(dirMap) ~= "table" then
        return nil, nil, false
    end

    local defaultField = dirMap.default
    local defaultDirName = DirectionResolver.NormalizeDirectionName(defaultField) or "back"
    local resolvedDir, isDefault = DirectionResolver.ResolvePlayerDirection(pawn, pc, defaultDirName, opts)

    local val = dirMap[resolvedDir]
    if val ~= nil and val ~= "" then
        return val, resolvedDir, isDefault
    end

    -- Fallback 1: configured default direction's entry
    if dirMap[defaultDirName] ~= nil and dirMap[defaultDirName] ~= "" then
        return dirMap[defaultDirName], defaultDirName, true
    end

    -- Fallback 2: if default was a direct asset/spell name (not a direction keyword)
    if type(defaultField) == "string" and defaultField ~= "" and not DirectionResolver.NormalizeDirectionName(defaultField) then
        return defaultField, "default", true
    end

    -- Fallback 3: any available direction in deterministic priority order (back -> forward -> right -> left)
    local order = { "back", "forward", "right", "left" }
    for _, d in ipairs(order) do
        if dirMap[d] ~= nil and dirMap[d] ~= "" then
            return dirMap[d], d, true
        end
    end

    return nil, resolvedDir, true
end

return DirectionResolver
