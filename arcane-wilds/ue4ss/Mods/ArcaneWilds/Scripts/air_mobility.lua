-- ArcaneWilds - Air Mobility Module (Multi-Jump & Forward Air Surge)
-- Provides configurable mid-air multi-jump (ACharacter.JumpMaxCount) and
-- a zero-height-loss forward air surge hotkey (default: B) using LaunchCharacter
-- + temporary GravityScale suspension so the player surges forward cleanly without
-- getting trapped in animation-only montages.

local AirMobility = {}

local function IsValidUObject(obj)
    if obj == nil then return false end
    local ok, res = pcall(function() return obj:IsValid() end)
    return ok and res == true
end

local function HasUFunc(obj, fnName)
    if not IsValidUObject(obj) then return false end
    local ok, fn = pcall(function() return obj[fnName] end)
    return ok and fn ~= nil
end

local function Clamp(val, lo, hi)
    if val < lo then return lo end
    if val > hi then return hi end
    return val
end

-- Check if a key name (e.g. "B", "SpaceBar", "Gamepad_FaceButton_Right") is currently held.
function AirMobility.IsKeyDown(pc, keyName)
    if not IsValidUObject(pc) or not keyName or keyName == "" then
        return false
    end
    local trimmed = tostring(keyName):gsub("^%s*(.-)%s*$", "%1")
    if trimmed == "" then return false end
    local ok, down = pcall(function()
        return pc:IsInputKeyDown({ KeyName = FName(trimmed) })
    end)
    return ok and down == true
end

-- Resolve horizontal unit forward vector (dirX, dirY) from camera/controller yaw,
-- falling back to pawn actor rotation or actor forward vector.
-- Always flattened to XY so surging never pitches into the ground.
function AirMobility.ResolveForwardVector(pc, pawn)
    local yawDeg = nil
    if IsValidUObject(pc) and HasUFunc(pc, "GetControlRotation") then
        pcall(function()
            local rot = pc:GetControlRotation()
            if rot and rot.Yaw ~= nil then
                yawDeg = tonumber(rot.Yaw)
            end
        end)
    end
    if yawDeg == nil and IsValidUObject(pawn) and HasUFunc(pawn, "GetActorRotation") then
        pcall(function()
            local rot = pawn:GetActorRotation()
            if rot and rot.Yaw ~= nil then
                yawDeg = tonumber(rot.Yaw)
            end
        end)
    end
    if yawDeg ~= nil then
        local rad = math.rad(yawDeg)
        return math.cos(rad), math.sin(rad)
    end
    if IsValidUObject(pawn) and HasUFunc(pawn, "GetActorForwardVector") then
        local fx, fy = nil, nil
        pcall(function()
            local fwd = pawn:GetActorForwardVector()
            if fwd and fwd.X ~= nil and fwd.Y ~= nil then
                fx = tonumber(fwd.X)
                fy = tonumber(fwd.Y)
            end
        end)
        if fx and fy then
            local len = math.sqrt(fx * fx + fy * fy)
            if len > 1e-4 then
                return fx / len, fy / len
            end
        end
    end
    return 1.0, 0.0
end

local function RestoreGravity(state, pawn)
    if not state or not state._AirSurgeGravityActive then return false end
    local targetPawn = IsValidUObject(pawn) and pawn or state._AirSurgePawn
    local restored = false
    if IsValidUObject(targetPawn) then
        pcall(function()
            local mc = targetPawn.CharacterMovement
            if IsValidUObject(mc) and state._OrigGravityScale ~= nil then
                mc.GravityScale = state._OrigGravityScale
                restored = true
            end
        end)
    end
    state._AirSurgeGravityActive = false
    state._AirSurgeActiveUntil = 0
    state._OrigGravityScale = nil
    state._AirSurgePawn = nil
    return restored
end

-- Apply or restore ACharacter.JumpMaxCount for multi-jump support.
-- Snapshots the pawn's original JumpMaxCount once so toggling off restores it cleanly.
function AirMobility.ApplyMultiJump(config, state, pawn)
    if not state or not IsValidUObject(pawn) then return false end

    local enabled = config and (config.EnableMultiJump == true)
    if enabled then
        if state._JumpMaxCountPawn ~= pawn then
            -- New pawn (e.g. respawn/world load): snapshot its native JumpMaxCount
            local orig = 1
            pcall(function()
                if pawn.JumpMaxCount ~= nil then
                    orig = tonumber(pawn.JumpMaxCount) or 1
                end
            end)
            state._JumpMaxCountPawn = pawn
            state._OrigJumpMaxCount = orig
        end
        local desired = math.floor(Clamp(tonumber(config.AirJumpMaxCount) or 5, 1, 99))
        local ok = pcall(function()
            if pawn.JumpMaxCount ~= desired then
                pawn.JumpMaxCount = desired
            end
        end)
        return ok
    else
        if state._JumpMaxCountPawn == pawn and state._OrigJumpMaxCount ~= nil then
            local orig = state._OrigJumpMaxCount
            pcall(function()
                pawn.JumpMaxCount = orig
            end)
            state._JumpMaxCountPawn = nil
            state._OrigJumpMaxCount = nil
            return true
        end
    end
    return false
end

-- Execute a forward horizontal air surge without losing height.
-- Uses ACharacter::LaunchCharacter with XYOverride=true, ZOverride=true to cancel
-- downward velocity, and temporarily suspends GravityScale for AirSurgeDuration.
function AirMobility.TriggerAirSurge(now, config, state, pc, pawn, debugLogFn)
    if not config or config.EnableAirSurge == false then return false end
    if not state or not IsValidUObject(pawn) then return false end

    local cooldown = Clamp(tonumber(config.AirSurgeCooldown) or 0.35, 0.05, 10.0)
    local lastTime = state._LastAirSurgeTime or -999
    if (now - lastTime) < cooldown then
        return false
    end

    local speed = Clamp(tonumber(config.AirSurgeSpeed) or 1400.0, 200.0, 5000.0)
    local liftZ = Clamp(tonumber(config.AirSurgeUpwardBoost) or 0.0, -500.0, 1500.0)
    local duration = Clamp(tonumber(config.AirSurgeDuration) or 0.25, 0.0, 2.0)

    local dirX, dirY = AirMobility.ResolveForwardVector(pc, pawn)
    local vel = { X = dirX * speed, Y = dirY * speed, Z = liftZ }

    local launched = false
    if HasUFunc(pawn, "LaunchCharacter") then
        launched = pcall(function()
            pawn:LaunchCharacter(vel, true, true)
        end)
    end
    if not launched then
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) and HasUFunc(mc, "AddImpulse") then
                mc:AddImpulse(vel, true)
                launched = true
            end
        end)
    end
    if not launched then
        return false
    end

    state._LastAirSurgeTime = now

    if duration > 0 then
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) then
                if not state._AirSurgeGravityActive or state._AirSurgePawn ~= pawn then
                    state._OrigGravityScale = tonumber(mc.GravityScale) or 1.0
                    state._AirSurgePawn = pawn
                end
                mc.GravityScale = 0.0
                state._AirSurgeGravityActive = true
                state._AirSurgeActiveUntil = now + duration
            end
        end)
    end

    if debugLogFn then
        debugLogFn(string.format(
            "AirSurge triggered: dir=(%.2f, %.2f) speed=%.0f liftZ=%.0f dur=%.2fs",
            dirX, dirY, speed, liftZ, duration
        ))
    end
    return true
end

-- Maintain or finish an active air surge's zero-gravity window.
function AirMobility.UpdateActiveSurge(now, state, pawn)
    if not state or not state._AirSurgeGravityActive then return false end
    if (state._AirSurgePawn ~= nil and pawn ~= state._AirSurgePawn) or now >= (state._AirSurgeActiveUntil or 0) then
        return RestoreGravity(state, pawn)
    end
    return false
end

-- Cleanly restore any modified pawn movement properties (e.g. on death or mod disable).
function AirMobility.Reset(state, pawn)
    if not state then return end
    RestoreGravity(state, pawn)
    if state._JumpMaxCountPawn ~= nil and state._OrigJumpMaxCount ~= nil then
        local targetPawn = IsValidUObject(pawn) and pawn or state._JumpMaxCountPawn
        if IsValidUObject(targetPawn) then
            pcall(function()
                targetPawn.JumpMaxCount = state._OrigJumpMaxCount
            end)
        end
        state._JumpMaxCountPawn = nil
        state._OrigJumpMaxCount = nil
    end
    state._AirSurgeKeyHeld = false
end

-- Per-tick entry point called from main.lua's 40Hz GameThread loop.
function AirMobility.Tick(now, config, state, pc, pawn, debugLogFn)
    if not config or not state or not IsValidUObject(pawn) then return false end

    AirMobility.ApplyMultiJump(config, state, pawn)
    AirMobility.UpdateActiveSurge(now, state, pawn)

    if config.EnableAirSurge == false then
        state._AirSurgeKeyHeld = false
        return false
    end

    local keyName = tostring(config.AirSurgeKey or "B")
    local keyDown = AirMobility.IsKeyDown(pc, keyName)
    local fired = false
    if keyDown and not state._AirSurgeKeyHeld then
        state._AirSurgeKeyHeld = true
        fired = AirMobility.TriggerAirSurge(now, config, state, pc, pawn, debugLogFn)
    elseif not keyDown and state._AirSurgeKeyHeld then
        state._AirSurgeKeyHeld = false
    end
    return fired
end

return AirMobility
