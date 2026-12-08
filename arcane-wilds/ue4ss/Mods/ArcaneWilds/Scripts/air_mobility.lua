-- ArcaneWilds - Air Mobility Module (Multi-Jump & Forward Air Surge)
-- Provides configurable mid-air multi-jump (ACharacter.JumpMaxCount) and
-- a zero-height-loss forward air surge hotkey (default: B) using LaunchCharacter
-- + temporary GravityScale suspension so the player surges forward cleanly without
-- getting trapped in animation-only montages.

local DirectionResolver = require("direction_resolver")
local ProgressionScaling = require("progression_scaling")
local StaminaCost = require("stamina_cost")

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

local KEY_ALIASES = {
    GP_A  = "Gamepad_FaceButton_Bottom",
    GP_B  = "Gamepad_FaceButton_Right",
    GP_X  = "Gamepad_FaceButton_Left",
    GP_Y  = "Gamepad_FaceButton_Top",
    GP_LB = "Gamepad_LeftShoulder",
    GP_RB = "Gamepad_RightShoulder",
    GP_LT = "Gamepad_LeftTrigger",
    GP_RT = "Gamepad_RightTrigger",
}

local function NormalizeSingleKey(token)
    local trimmed = tostring(token or ""):gsub("^%s*(.-)%s*$", "%1")
    if trimmed == "" then return nil end
    local upper = trimmed:upper()
    if KEY_ALIASES[upper] then
        return KEY_ALIASES[upper]
    end
    return trimmed
end

local DEFAULT_DODGE_FALLBACK = "LeftControl,GP_B"

-- Dynamically resolve the player's currently bound Dodge/Evade keys via EnhancedInputLocalPlayerSubsystem.
-- Caches the result for 5s so rebinding Dodge in-game is picked up without per-frame FindAllOf scans.
function AirMobility.ResolveDodgeKeys(state, now)
    if state and state._CachedDodgeKeys and (now - (state._CachedDodgeKeysAt or -999)) < 5.0 then
        return state._CachedDodgeKeys
    end

    local resolved = {}
    local seen = {}
    pcall(function()
        if type(FindFirstOf) ~= "function" or type(FindAllOf) ~= "function" then return end
        local sub = FindFirstOf("EnhancedInputLocalPlayerSubsystem")
        if not IsValidUObject(sub) or not HasUFunc(sub, "QueryKeysMappedToAction") then return end

        local actions = FindAllOf("InputAction")
        if type(actions) ~= "table" then return end

        local evadeAction = nil
        for _, ia in ipairs(actions) do
            if IsValidUObject(ia) then
                local okName, fullName = pcall(function() return ia:GetFullName() end)
                local lower = okName and tostring(fullName or ""):lower() or ""
                if lower:find("ia_player_evade", 1, true)
                    or lower:find("ia_player_dodge", 1, true)
                    or lower:find("ia_evade", 1, true)
                    or lower:find("ia_dodge", 1, true) then
                    evadeAction = ia
                    break
                end
            end
        end

        if not evadeAction then return end
        local keys = sub:QueryKeysMappedToAction(evadeAction)
        if not keys then return end
        local function addKeyStruct(k)
            if not k then return end
            local kn = nil
            pcall(function()
                local raw = k.KeyName
                if type(raw) == "table" and raw.ToString then raw = raw:ToString() end
                kn = tostring(raw or "")
            end)
            if kn and kn ~= "" and kn ~= "None" and not seen[kn] then
                seen[kn] = true
                table.insert(resolved, kn)
            end
        end
        if type(keys) == "table" and type(keys.ForEach) == "function" then
            keys:ForEach(function(_, elem)
                local k = nil
                pcall(function() k = elem:get() end)
                addKeyStruct(k or elem)
            end)
        elseif type(keys) == "table" then
            for _, elem in ipairs(keys) do
                addKeyStruct(elem)
            end
        end
    end)

    local resultSpec = #resolved > 0 and table.concat(resolved, ",") or DEFAULT_DODGE_FALLBACK
    if state then
        state._CachedDodgeKeys = resultSpec
        state._CachedDodgeKeysAt = now
    end
    return resultSpec
end

-- Check if any key in a comma-separated key spec (e.g. "AUTO", "LeftControl,GP_B") is currently held.
function AirMobility.IsKeyDown(pc, keySpec)
    if not IsValidUObject(pc) or not keySpec or keySpec == "" then
        return false
    end
    for token in tostring(keySpec):gmatch("[^,]+") do
        local keyName = NormalizeSingleKey(token)
        if keyName then
            local ok, down = pcall(function()
                return pc:IsInputKeyDown({ KeyName = FName(keyName) })
            end)
            if ok and down == true then
                return true
            end
        end
    end
    return false
end

-- Returns true if the pawn is currently airborne (Falling or Flying).
function AirMobility.IsAirborne(pawn)
    if not IsValidUObject(pawn) then return false end
    local airborne = false
    pcall(function()
        local mc = pawn.CharacterMovement
        if not IsValidUObject(mc) then return end
        local hasFallingFn = HasUFunc(mc, "IsFalling")
        if hasFallingFn and mc:IsFalling() == true then
            airborne = true
            return
        end
        if HasUFunc(mc, "IsFlying") and mc:IsFlying() == true then
            airborne = true
            return
        end
        if mc.MovementMode ~= nil then
            local mode = tonumber(mc.MovementMode)
            airborne = (mode == 5) or ((not hasFallingFn) and mode == 3)
        end
    end)
    return airborne
end

-- Resolve horizontal unit forward vector (dirX, dirY) from the player character's
-- actual facing direction (GetActorForwardVector -> GetActorRotation), falling back
-- to controller/camera yaw only if actor orientation is unavailable.
-- Always flattened to XY so surging never pitches into the ground.
function AirMobility.ResolveForwardVector(pc, pawn)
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
    local yawDeg = nil
    if IsValidUObject(pawn) and HasUFunc(pawn, "K2_GetActorRotation") then
        pcall(function()
            local rot = pawn:K2_GetActorRotation()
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
    if yawDeg == nil and IsValidUObject(pc) and HasUFunc(pc, "GetControlRotation") then
        pcall(function()
            local rot = pc:GetControlRotation()
            if rot and rot.Yaw ~= nil then
                yawDeg = tonumber(rot.Yaw)
            end
        end)
    end
    if yawDeg ~= nil then
        local rad = math.rad(yawDeg)
        return math.cos(rad), math.sin(rad)
    end
    return 1.0, 0.0
end

local function ReadHorizontalSpeed(pawn)
    if not IsValidUObject(pawn) then return 0.0 end
    local spd = 0.0
    pcall(function()
        local mc = pawn.CharacterMovement
        local v = IsValidUObject(mc) and mc.Velocity or nil
        if v and v.X ~= nil and v.Y ~= nil then
            local vx = tonumber(v.X) or 0.0
            local vy = tonumber(v.Y) or 0.0
            spd = math.sqrt(vx * vx + vy * vy)
        end
    end)
    return spd
end

local FALL_RESET_FUNCS = { "ResetFallDamageStartPosition", "ResetFallHeight", "ResetFallDistance", "ResetFall", "ResetFallDamage" }
local FALL_Z_PROPS = { "FallStartZ", "StartFallZ", "FallingStartZ", "LastGroundedZ", "HighestZ", "MaxFallZ", "PeakZ" }

-- Reset the pawn's tracked fall-start height to its current Z so fall damage is measured
-- only from the last mid-air jump or air surge, not from the original cliff/peak.
function AirMobility.ResetFallHeight(pawn)
    if not IsValidUObject(pawn) then return false end
    local curZ = nil
    pcall(function()
        if HasUFunc(pawn, "K2_GetActorLocation") then
            local loc = pawn:K2_GetActorLocation()
            if loc and loc.Z ~= nil then curZ = tonumber(loc.Z) end
        end
    end)

    local didReset = false
    local function tryResetObj(obj)
        if not IsValidUObject(obj) then return end
        for _, fnName in ipairs(FALL_RESET_FUNCS) do
            if HasUFunc(obj, fnName) then
                local ok = pcall(function() obj[fnName](obj) end)
                if ok then didReset = true end
            end
        end
        if curZ ~= nil then
            for _, prop in ipairs(FALL_Z_PROPS) do
                pcall(function()
                    if obj[prop] ~= nil then
                        obj[prop] = curZ
                        didReset = true
                    end
                end)
            end
        end
    end

    local mc = nil
    pcall(function() mc = pawn.CharacterMovement end)
    tryResetObj(mc)

    local fallComp = nil
    pcall(function() fallComp = pawn.FallDamageComponent end)
    if not IsValidUObject(fallComp) then pcall(function() fallComp = pawn.BP_Components_FallDamage end) end
    if not IsValidUObject(fallComp) and HasUFunc(pawn, "GetFallDamageComponent") then
        pcall(function() fallComp = pawn:GetFallDamageComponent() end)
    end
    tryResetObj(fallComp)
    tryResetObj(pawn)
    return didReset
end

local MOVE_FALLING = 3
local MOVE_FLYING  = 5

local function SetMovementVelocity(mc, vel)
    if not IsValidUObject(mc) or not vel then return end
    local okMut = pcall(function()
        local v = mc.Velocity
        if v ~= nil and (type(v) == "userdata" or type(v) == "table") then
            v.X = vel.X
            v.Y = vel.Y
            v.Z = vel.Z
        else
            mc.Velocity = vel
        end
    end)
    if not okMut then
        pcall(function() mc.Velocity = vel end)
    end
end

local DEFAULT_GLIDE_ANIM = "AM_PlayerM_AirDash"

local function FindGlideMontage(animName)
    local name = tostring(animName or DEFAULT_GLIDE_ANIM):gsub("^%s*(.-)%s*$", "%1")
    if name == "" then name = DEFAULT_GLIDE_ANIM end
    local obj = nil
    pcall(function() obj = StaticFindObject(name) end)
    if IsValidUObject(obj) then return obj end
    if not name:find("/", 1, true) then
        local candidates = {
            "/Game/Art/Animation/PlayerM/AirDash/" .. name .. "." .. name,
            "/Game/Art/Animation/PlayerM/Spells/" .. name .. "." .. name,
        }
        for _, path in ipairs(candidates) do
            pcall(function() obj = StaticFindObject(path) end)
            if IsValidUObject(obj) then return obj end
        end
        pcall(function()
            local all = FindAllOf("AnimMontage")
            if type(all) == "table" then
                local low = name:lower()
                for _, m in ipairs(all) do
                    if IsValidUObject(m) then
                        local fn = tostring(m:GetFullName() or ""):lower()
                        if fn:find(low, 1, true) then
                            obj = m
                            break
                        end
                    end
                end
            end
        end)
    end
    return IsValidUObject(obj) and obj or nil
end

local function ApplyWindstepGlideRig(state, pawn, glideAnimName)
    if not state or not IsValidUObject(pawn) then return false end
    local mont = state._WindstepGlideMontage
    if not IsValidUObject(mont) then
        mont = FindGlideMontage(glideAnimName)
    end
    if not IsValidUObject(mont) then return false end
    local played = false
    pcall(function()
        local mesh = pawn.Mesh
        if not IsValidUObject(mesh) or not HasUFunc(mesh, "GetAnimInstance") then return end
        local ai = mesh:GetAnimInstance()
        if not IsValidUObject(ai) or not HasUFunc(ai, "Montage_Play") then return end
        local alreadyPlaying = false
        if HasUFunc(ai, "Montage_IsPlaying") then
            alreadyPlaying = (ai:Montage_IsPlaying(mont) == true)
        end
        if not alreadyPlaying then
            ai:Montage_Play(mont, 1.0, 1, 0.0, false)
        end
        state._WindstepGlideMontage = mont
        state._WindstepGlideAnimInst = ai
        played = true
    end)
    return played
end

local function StopWindstepGlideRig(state, pawn)
    if not state then return false end
    local stopped = false
    local mont = state._WindstepGlideMontage
    local ai = state._WindstepGlideAnimInst
    if not IsValidUObject(ai) and IsValidUObject(pawn) then
        pcall(function()
            local mesh = pawn.Mesh
            if IsValidUObject(mesh) and HasUFunc(mesh, "GetAnimInstance") then
                ai = mesh:GetAnimInstance()
            end
        end)
    end
    if IsValidUObject(ai) and IsValidUObject(mont) and HasUFunc(ai, "Montage_Stop") then
        pcall(function()
            ai:Montage_Stop(0.15, mont)
            stopped = true
        end)
    end
    if IsValidUObject(pawn) and IsValidUObject(mont) and HasUFunc(pawn, "StopAnimMontage") then
        pcall(function()
            pawn:StopAnimMontage(mont)
            stopped = true
        end)
    end
    state._WindstepGlideMontage = nil
    state._WindstepGlideAnimInst = nil
    return stopped
end

local function RestoreGravity(state, pawn)
    if not state or not state._AirSurgeGravityActive then return false end
    local targetPawn = IsValidUObject(pawn) and pawn or state._AirSurgePawn
    StopWindstepGlideRig(state, targetPawn)
    local restored = false
    if IsValidUObject(targetPawn) then
        pcall(function()
            local mc = targetPawn.CharacterMovement
            if IsValidUObject(mc) then
                if state._OrigGravityScale ~= nil then
                    mc.GravityScale = state._OrigGravityScale
                    restored = true
                end
                if state._OrigMaxFlySpeed ~= nil then
                    mc.MaxFlySpeed = state._OrigMaxFlySpeed
                end
                if state._OrigMaxWalkSpeed ~= nil then
                    mc.MaxWalkSpeed = state._OrigMaxWalkSpeed
                end
                if state._OrigMoveSpeedMult ~= nil then
                    mc.MovementSpeedMultiplier = state._OrigMoveSpeedMult
                end
                if state._OrigMaxAcceleration ~= nil then
                    mc.MaxAcceleration = state._OrigMaxAcceleration
                end
                if state._OrigBrakingFlying ~= nil then
                    mc.BrakingDecelerationFlying = state._OrigBrakingFlying
                end
                if state._AirSurgeSetFlying and HasUFunc(mc, "SetMovementMode") then
                    mc:SetMovementMode(MOVE_FALLING, 0)
                    restored = true
                end
            end
        end)
    end
    state._AirSurgeGravityActive = false
    state._AirSurgeSetFlying = false
    state._AirSurgeLockedZ = nil
    state._AirSurgeActiveUntil = 0
    state._OrigGravityScale = nil
    state._OrigMaxFlySpeed = nil
    state._OrigMaxWalkSpeed = nil
    state._OrigMoveSpeedMult = nil
    state._OrigMaxAcceleration = nil
    state._OrigBrakingFlying = nil
    state._AirSurgePawn = nil
    state._AirSurgeVel = nil
    state._AirSurgeTargetGrav = nil
    return restored
end

local function GetCachedAgilityLevel(state, now, pc, pawn)
    if state and now and state._CachedAgilityLevel ~= nil and (now - (state._CachedAgilityAt or -999)) < 2.0 then
        return state._CachedAgilityLevel
    end
    local agiLevel = ProgressionScaling.GetPlayerSkillLevel(pc, pawn, "Agility")
    local effectiveAgi = math.max(0, math.floor(tonumber(agiLevel) or 1))
    if state and now then
        state._CachedAgilityLevel = effectiveAgi
        state._CachedAgilityAt = now
    end
    return effectiveAgi
end

-- Compute desired ACharacter.JumpMaxCount (optionally scaled by Agility level).
-- Returns desiredJumpCount and resolved Agility level (or nil).
function AirMobility.ComputeMaxAirJumps(config, pc, pawn, state, now)
    if not config then return 1, nil end
    if config.AirJumpScaleWithAgility == true then
        local effectiveAgi = GetCachedAgilityLevel(state, now, pc, pawn)
        local base = math.max(1, math.floor(tonumber(config.AirJumpBaseCount) or 2))
        local step = math.max(1, math.floor(tonumber(config.AirJumpAgilityLevelsPerJump) or 20))
        local count = base + math.floor(effectiveAgi / step)
        return math.floor(Clamp(count, 1, 99)), effectiveAgi
    end
    return math.floor(Clamp(tonumber(config.AirJumpMaxCount) or 5, 1, 99)), nil
end

-- Apply or restore ACharacter.JumpMaxCount for multi-jump support.
-- Snapshots the pawn's original JumpMaxCount once so toggling off restores it cleanly.
function AirMobility.ApplyMultiJump(config, state, pawn, pc, now)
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
        local desired = AirMobility.ComputeMaxAirJumps(config, pc, pawn, state, now)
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

-- Compute how many air dodges/surges the player gets before landing.
-- Returns maxCharges (0 = unlimited) and the resolved Agility level (or nil).
function AirMobility.ComputeMaxAirSurges(config, pc, pawn)
    if not config then return 0, nil end
    local cap = math.max(0, math.floor(tonumber(config.AirSurgeMaxCharges) or 0))
    if config.AirSurgeScaleWithAgility == true then
        local agiLevel = ProgressionScaling.GetPlayerSkillLevel(pc, pawn, "Agility")
        local effectiveAgi = math.max(0, math.floor(tonumber(agiLevel) or 1))
        local base = math.max(0, math.floor(tonumber(config.AirSurgeBaseCharges) or 1))
        local step = math.max(1, math.floor(tonumber(config.AirSurgeAgilityLevelsPerCharge) or 20))
        local charges = base + math.floor(effectiveAgi / step)
        if cap > 0 and charges > cap then
            charges = cap
        end
        return charges, effectiveAgi
    end
    return cap, nil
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

    local maxCharges, agiLevel = AirMobility.ComputeMaxAirSurges(config, pc, pawn)
    local used = state._AirSurgesUsed or 0
    if maxCharges > 0 and used >= maxCharges then
        return false
    end

    local speed = Clamp(tonumber(config.AirSurgeSpeed) or 1400.0, 200.0, 5000.0)
    local effSpeed = math.min(6000.0, math.max(speed, ReadHorizontalSpeed(pawn)))
    local liftZ = Clamp(tonumber(config.AirSurgeUpwardBoost) or 0.0, -500.0, 1500.0)
    local duration = Clamp(tonumber(config.AirSurgeDuration) or 0.25, 0.0, 2.0)

    local dirX, dirY = AirMobility.ResolveForwardVector(pc, pawn)
    local vel = { X = dirX * effSpeed, Y = dirY * effSpeed, Z = liftZ }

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

    AirMobility.ResetFallHeight(pawn)
    state._LastAirSurgeTime = now
    state._AirSurgesUsed = used + 1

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
                state._AirSurgeVel = vel
                state._AirSurgeTargetGrav = 0.0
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

-- Rotate a horizontal unit vector (fx, fy) by cardinal direction relative to facing.
local function RotateHorizontalByCard(fx, fy, dirName)
    local d = tostring(dirName or "forward"):lower()
    if d == "back" or d == "backward" then
        return -fx, -fy
    elseif d == "right" then
        -- Unreal left-handed Z-up: +90 deg yaw rotates +X to +Y (right)
        return -fy, fx
    elseif d == "left" then
        return fy, -fx
    end
    return fx, fy
end

local function NormalizeAngleDeg(deg)
    local a = tonumber(deg) or 0.0
    a = a % 360.0
    if a > 180.0 then a = a - 360.0 end
    return a
end

local function ResolveCameraAimAngles(pc, pawn, fallbackFx, fallbackFy)
    local pitchDeg, yawDeg = nil, nil
    if IsValidUObject(pc) and HasUFunc(pc, "GetControlRotation") then
        pcall(function()
            local rot = pc:GetControlRotation()
            if rot then
                if rot.Pitch ~= nil then pitchDeg = NormalizeAngleDeg(rot.Pitch) end
                if rot.Yaw ~= nil then yawDeg = tonumber(rot.Yaw) end
            end
        end)
    end
    if yawDeg == nil then
        local fx, fy = fallbackFx or 1.0, fallbackFy or 0.0
        yawDeg = math.deg(math.atan(fy, fx))
    end
    return pitchDeg or 0.0, yawDeg
end

-- Execute a timeline "surge" cue inside any custom spell (e.g. AirSurgeDirectional).
-- Supports directional input ("input"), camera 3D aim ("camera"), or fixed cardinal ("forward"|"back"|"left"|"right"),
-- LaunchCharacter impulse, and optional temporary GravityScale suspension.
function AirMobility.ExecuteSurgeCue(now, params, state, pc, pawn, debugLogFn)
    if not state or not IsValidUObject(pawn) then return false end
    params = params or {}

    if params.airOnly == true and not AirMobility.IsAirborne(pawn) then
        return false
    end

    local duration = Clamp(tonumber(params.dur) or tonumber(params.duration) or 0.25, 0.0, 5.0)
    local dist = tonumber(params.distance)
    local rawSpeed = params.speed ~= nil and tonumber(params.speed) or 1400.0
    if dist and dist > 0 and duration > 0.01 then
        rawSpeed = dist / duration
    end
    local speed = Clamp(rawSpeed or 0.0, 0.0, 6000.0)
    local preserveMom = (params.preserveMomentum == true)
        or (params.preserveMomentum == nil and speed > 200.0)
    local effSpeed = preserveMom
        and math.min(6000.0, math.max(speed, ReadHorizontalSpeed(pawn)))
        or speed
    local liftZ = Clamp(tonumber(params.liftZ) or 0.0, -1500.0, 2000.0)
    local gravScale = params.gravityScale ~= nil and Clamp(tonumber(params.gravityScale) or 0.0, 0.0, 5.0) or 0.0
    local isBurst = (params.mode == "burst" or params.mode == "instant" or params.instant == true)

    local fx, fy = AirMobility.ResolveForwardVector(pc, pawn)
    local dirSpec = tostring(params.direction or "input"):lower()
    local resolvedCard = dirSpec
    local dirX, dirY = 0.0, 0.0
    local vel = nil

    if dirSpec == "xyz" and type(params.velocity) == "table" then
        -- Player-relative velocity: x = Forward/Back, y = Right/Left, z = Up/Down (cm/s)
        local fwd   = tonumber(params.velocity.x) or tonumber(params.velocity.X) or 0.0
        local right = tonumber(params.velocity.y) or tonumber(params.velocity.Y) or 0.0
        local up    = tonumber(params.velocity.z) or tonumber(params.velocity.Z) or liftZ
        local rx, ry = -fy, fx
        local vx = fx * fwd + rx * right
        local vy = fy * fwd + ry * right
        vel = { X = vx, Y = vy, Z = up }
        local hSpd = math.sqrt(vx * vx + vy * vy)
        if hSpd > 1e-4 then
            dirX, dirY = vx / hSpd, vy / hSpd
        end
        effSpeed = hSpd
    elseif dirSpec == "camera" or dirSpec == "aim" then
        local pitchDeg, yawDeg = ResolveCameraAimAngles(pc, pawn, fx, fy)
        local minPitch = Clamp(params.minPitch ~= nil and tonumber(params.minPitch) or -45.0, -89.0, 89.0)
        local maxPitch = Clamp(params.maxPitch ~= nil and tonumber(params.maxPitch) or 45.0, -89.0, 89.0)
        if minPitch > maxPitch then minPitch, maxPitch = maxPitch, minPitch end
        local clampedPitch = Clamp(pitchDeg, minPitch, maxPitch)
        local pRad = math.rad(clampedPitch)
        local yRad = math.rad(yawDeg)
        local cosP = math.cos(pRad)
        local sinP = math.sin(pRad)
        dirX = math.cos(yRad)
        dirY = math.sin(yRad)
        vel = {
            X = cosP * dirX * effSpeed,
            Y = cosP * dirY * effSpeed,
            Z = sinP * effSpeed + liftZ,
        }
    elseif dirSpec == "none" or dirSpec == "hover" then
        effSpeed = 0.0
        vel = { X = 0.0, Y = 0.0, Z = liftZ }
    else
        if dirSpec == "input" or dirSpec == "directional" then
            resolvedCard = DirectionResolver.ResolvePlayerDirection(pawn, pc, "forward")
        end
        dirX, dirY = RotateHorizontalByCard(fx, fy, resolvedCard)
        vel = { X = dirX * effSpeed, Y = dirY * effSpeed, Z = liftZ }
    end

    local launched = false
    if (not isBurst) and gravScale <= 0.01 and duration > 0 then
        -- Use MOVE_Flying + direct mc.Velocity (NOT LaunchCharacter, which forces MOVE_Falling in UE C++!)
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) then
                if not state._AirSurgeGravityActive or state._AirSurgePawn ~= pawn then
                    state._OrigGravityScale = tonumber(mc.GravityScale) or 1.0
                    state._OrigMaxFlySpeed = tonumber(mc.MaxFlySpeed) or 600.0
                    state._OrigMaxWalkSpeed = tonumber(mc.MaxWalkSpeed) or 600.0
                    state._OrigMoveSpeedMult = tonumber(mc.MovementSpeedMultiplier) or 1.0
                    state._OrigMaxAcceleration = tonumber(mc.MaxAcceleration) or 2048.0
                    state._OrigBrakingFlying = tonumber(mc.BrakingDecelerationFlying) or 0.0
                    state._AirSurgePawn = pawn
                end
                local baseSpd = math.max(100.0, state._OrigMaxWalkSpeed or 600.0)
                mc.GravityScale = gravScale
                if effSpeed > 1e-4 then
                    mc.MaxFlySpeed = effSpeed
                    mc.MaxWalkSpeed = effSpeed
                    mc.MovementSpeedMultiplier = math.max(1.0, effSpeed / baseSpd)
                    mc.MaxAcceleration = math.max(8000.0, effSpeed * 4.0)
                    mc.BrakingDecelerationFlying = 0.0
                else
                    mc.BrakingDecelerationFlying = 2048.0
                end
                if HasUFunc(mc, "SetMovementMode") then
                    if tonumber(mc.MovementMode) ~= MOVE_FLYING then
                        mc:SetMovementMode(MOVE_FLYING, 0)
                    end
                    state._AirSurgeSetFlying = true
                end
                SetMovementVelocity(mc, vel)
                if math.abs(vel.Z) < 1e-3 and HasUFunc(pawn, "K2_GetActorLocation") then
                    if state._AirSurgeLockedZ == nil or not state._AirSurgeGravityActive then
                        pcall(function()
                            local loc = pawn:K2_GetActorLocation()
                            if loc and loc.Z ~= nil then
                                state._AirSurgeLockedZ = tonumber(loc.Z)
                            end
                        end)
                    end
                else
                    state._AirSurgeLockedZ = nil
                end
                state._AirSurgeGravityActive = true
                state._AirSurgeActiveUntil = now + duration
                state._AirSurgeDuration = duration
                state._AirSurgeVel = vel
                state._AirSurgeTargetGrav = gravScale
                local loopIv = tonumber(params.loopInterval)
                state._HoldLoopIntervalExplicit = (params.loopInterval ~= nil)
                state._HoldLoopInterval = (loopIv and loopIv > 0) and Clamp(loopIv, 0.08, 5.0) or 0.0
                if params.useWindstepGlide == true or (params.glideAnim and params.glideAnim ~= "") then
                    ApplyWindstepGlideRig(state, pawn, params.glideAnim)
                end
                launched = true
            end
        end)
    end
    if not launched and HasUFunc(pawn, "LaunchCharacter") then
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

    AirMobility.ResetFallHeight(pawn)

    if duration > 0 and not state._AirSurgeSetFlying and not isBurst then
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) then
                if not state._AirSurgeGravityActive or state._AirSurgePawn ~= pawn then
                    state._OrigGravityScale = tonumber(mc.GravityScale) or 1.0
                    state._AirSurgePawn = pawn
                end
                mc.GravityScale = gravScale
                state._AirSurgeGravityActive = true
                state._AirSurgeActiveUntil = now + duration
                state._AirSurgeVel = vel
                state._AirSurgeTargetGrav = gravScale
            end
        end)
    end

    if debugLogFn then
        debugLogFn(string.format(
            "SurgeCue executed: card=%s dir=(%.2f, %.2f) speed=%.0f liftZ=%.0f grav=%.2f dur=%.2fs",
            tostring(resolvedCard), dirX, dirY, speed, liftZ, gravScale, duration
        ))
    end
    return true
end

-- Maintain or finish an active air surge's sustained velocity & zero-gravity window.
-- Re-enforces GravityScale and LaunchCharacter each tick so root-motion montages or
-- vanilla air-braking cannot prematurely drop the player or cancel the surge.
function AirMobility.UpdateActiveSurge(now, state, pawn)
    if not state or not state._AirSurgeGravityActive then return false end
    if (state._AirSurgePawn ~= nil and pawn ~= state._AirSurgePawn) or ((not state._HoldSurgeActive) and now >= (state._AirSurgeActiveUntil or 0)) then
        return RestoreGravity(state, pawn)
    end
    if IsValidUObject(pawn) then
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) and state._AirSurgeTargetGrav ~= nil then
                mc.GravityScale = state._AirSurgeTargetGrav
                if state._AirSurgeSetFlying then
                    if HasUFunc(mc, "SetMovementMode") and tonumber(mc.MovementMode) ~= MOVE_FLYING then
                        mc:SetMovementMode(MOVE_FLYING, 0)
                    end
                    if state._AirSurgeVel then
                        local vx = tonumber(state._AirSurgeVel.X) or 0.0
                        local vy = tonumber(state._AirSurgeVel.Y) or 0.0
                        local spd = math.sqrt(vx * vx + vy * vy)
                        if spd > 1e-4 then
                            local baseSpd = math.max(100.0, state._OrigMaxWalkSpeed or 600.0)
                            mc.MaxFlySpeed = spd
                            mc.MaxWalkSpeed = spd
                            mc.MovementSpeedMultiplier = math.max(1.0, spd / baseSpd)
                            mc.MaxAcceleration = math.max(8000.0, spd * 4.0)
                            mc.BrakingDecelerationFlying = 0.0
                        end
                        SetMovementVelocity(mc, state._AirSurgeVel)
                    end
                    if state._WindstepGlideMontage ~= nil then
                        ApplyWindstepGlideRig(state, pawn, nil)
                    end
                elseif state._AirSurgeVel and HasUFunc(pawn, "LaunchCharacter") then
                    pawn:LaunchCharacter(state._AirSurgeVel, true, true)
                end
            end
        end)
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
    state._AirSurgeKeyPressedAt = nil
    state._AirSurgesUsed = 0
    state._HoldSurgeActive = false
    state._LastHoldSurgeTick = nil
    state._LastHoldSpellCastTime = nil
    state._SuppressCrouchUntil = 0
end

local function SuppressCrouch(pawn)
    if not IsValidUObject(pawn) then return end
    pcall(function()
        local mc = pawn.CharacterMovement
        if IsValidUObject(mc) and mc.bWantsToCrouch ~= nil then
            mc.bWantsToCrouch = false
        end
    end)
    if HasUFunc(pawn, "UnCrouch") then
        pcall(function() pawn:UnCrouch(false) end)
    end
end

-- Smoothly steer the character's facing yaw toward active WASD / controller stick input
-- at turnRateDegPerSec, returning the updated horizontal unit vector (dirX, dirY).
function AirMobility.SteerTowardsInput(pawn, pc, curDirX, curDirY, dt, turnRateDegPerSec)
    local inX, inY = DirectionResolver.GetPlayerMovementInput(pawn, pc)
    if not inX or not inY or (inX * inX + inY * inY) <= 1e-4 then
        return curDirX, curDirY
    end
    local curYaw = math.deg(math.atan(curDirY, curDirX))
    local targetYaw = math.deg(math.atan(inY, inX))
    local diff = ((targetYaw - curYaw + 180.0) % 360.0) - 180.0
    local maxStep = math.max(1.0, tonumber(turnRateDegPerSec) or 180.0) * Clamp(dt or 0.025, 0.0, 0.2)
    local step = Clamp(diff, -maxStep, maxStep)
    local newYaw = curYaw + step

    if IsValidUObject(pawn) and HasUFunc(pawn, "K2_SetActorRotation") then
        pcall(function()
            pawn:K2_SetActorRotation({ Pitch = 0.0, Yaw = newYaw, Roll = 0.0 }, false)
        end)
    end
    local rad = math.rad(newYaw)
    return math.cos(rad), math.sin(rad)
end

-- Continuous hold-to-surge while airborne: sustains forward momentum + zero gravity,
-- drains stamina per second, and optionally loops AirSurgeHoldSpell (VFX/SFX/anim)
-- every AirSurgeHoldLoopIntervalSec until the player releases, lands, or runs out of stamina.
-- Calls stopAnimFn() on exit so looping air-dash montages (e.g. AM_PlayerM_AirDash) never trap the player,
-- and suppresses crouch so holding B on Xbox controllers never lands the player in crouch mode.
function AirMobility.TickHoldSurge(now, config, state, pc, pawn, keyDown, airborne, triggerSpellFn, stopAnimFn)
    local function stopHold()
        if state._HoldSurgeActive then
            state._HoldSurgeActive = false
            state._LastHoldSurgeTick = nil
            state._LastHoldSpellCastTime = nil
            state._SuppressCrouchUntil = now + 0.30
            RestoreGravity(state, pawn)
            SuppressCrouch(pawn)
            if type(stopAnimFn) == "function" then
                pcall(stopAnimFn)
            end
        elseif (state._SuppressCrouchUntil or 0) > now then
            SuppressCrouch(pawn)
        end
    end

    local holdThreshold = Clamp((tonumber(config and config.AirSurgeHoldThresholdMs) or 150.0) / 1000.0, 0.05, 1.0)
    local heldLongEnough = (state._AirSurgeKeyPressedAt == nil) or ((now - state._AirSurgeKeyPressedAt) >= holdThreshold)
    local wantsHold = config and (config.EnableHoldAirSurge == true) and keyDown and airborne and heldLongEnough
    if not wantsHold then
        stopHold()
        return false
    end

    state._AirSurgePendingTap = false
    state._AirSurgeHoldTriggered = true
    SuppressCrouch(pawn)

    local holdSpell = tostring(config.AirSurgeHoldSpell or config.AirSurgeSpell or ""):gsub("^%s*(.-)%s*$", "%1")
    local hasHoldSpell = holdSpell ~= "" and type(triggerSpellFn) == "function"

    -- Only drain fallback config stamina when no Hold Spell is configured (when a Hold Spell is set,
    -- stamina is 100% controlled by the spell's own stamina cue in Spell Studio).
    if not hasHoldSpell then
        local staminaPerSec = math.max(0.0, tonumber(config.AirSurgeHoldStaminaPerSec) or 0.0)
        local minStamina = math.max(0.0, tonumber(config.AirSurgeHoldMinStamina) or 5.0)
        if staminaPerSec > 0 then
            local comp = StaminaCost.GetStaminaComponent(pawn)
            if comp then
                local cur = StaminaCost.GetCurrent(comp)
                if cur ~= nil and cur <= minStamina then
                    stopHold()
                    return false
                end
                local dt = state._LastHoldSurgeTick and Clamp(now - state._LastHoldSurgeTick, 0.0, 0.2) or 0.025
                if dt > 0 then
                    StaminaCost.Consume(pawn, dt * staminaPerSec)
                end
            end
        end
    end

    -- Cast AirSurgeHold ONCE on hold start; if the spell's surge cue sets loopInterval > 0
    -- (or the spell defines holdInterval > 0), re-trigger non-instant cues and repeat costs
    -- every interval while keeping MOVE_Flying uninterrupted. If a repeat cast fails (e.g. out
    -- of runes or stamina), stop the hold cleanly.
    local holdDt = state._LastHoldSurgeTick and Clamp(now - state._LastHoldSurgeTick, 0.0, 0.2) or 0.025
    if hasHoldSpell then
        local regEntry = state.SpellRegistry and state.SpellRegistry[holdSpell:lower()]
        local allowContinuous = true
        if regEntry and regEntry.customDef and regEntry.customDef.continuous ~= true then
            allowContinuous = false
        end
        local loopIv = allowContinuous and (tonumber(state._HoldLoopInterval) or 0.0) or 0.0
        if allowContinuous and loopIv <= 0 and regEntry then
            local spellHoldIv = regEntry.customDef and tonumber(regEntry.customDef.holdInterval)
            if spellHoldIv and spellHoldIv > 0 then
                loopIv = Clamp(spellHoldIv, 0.08, 10.0)
            end
        end
        local isRepeat = state._HoldSurgeActive == true
        local shouldCast = (not isRepeat)
            or (loopIv > 0 and (now - (state._LastHoldSpellCastTime or -999)) >= loopIv)
        if shouldCast then
            state._IsHoldRepeatCast = isRepeat
            local okCall, castOk = pcall(triggerSpellFn, holdSpell)
            state._IsHoldRepeatCast = false
            if okCall and castOk == true then
                state._LastHoldSpellCastTime = now
            elseif isRepeat then
                stopHold()
                return false
            end
        end
        if state._AirSurgeVel then
            local vx = tonumber(state._AirSurgeVel.X) or 0.0
            local vy = tonumber(state._AirSurgeVel.Y) or 0.0
            local spd = math.sqrt(vx * vx + vy * vy)
            state._AirSurgeActiveUntil = math.max(state._AirSurgeActiveUntil or 0, now + 0.1)
            if spd > 1e-4 then
                local dirX, dirY = AirMobility.SteerTowardsInput(pawn, pc, vx / spd, vy / spd, holdDt, 180.0)
                state._AirSurgeVel = { X = dirX * spd, Y = dirY * spd, Z = tonumber(state._AirSurgeVel.Z) or 0.0 }
                if state._AirSurgeSetFlying then
                    pcall(function()
                        local mc = pawn.CharacterMovement
                        if IsValidUObject(mc) then mc.Velocity = state._AirSurgeVel end
                    end)
                elseif HasUFunc(pawn, "LaunchCharacter") then
                    pcall(function() pawn:LaunchCharacter(state._AirSurgeVel, true, true) end)
                end
            elseif state._AirSurgeSetFlying then
                pcall(function()
                    local mc = pawn.CharacterMovement
                    if IsValidUObject(mc) then SetMovementVelocity(mc, state._AirSurgeVel) end
                end)
            end
        end
    else
        local holdSpeed = Clamp(tonumber(config.AirSurgeHoldSpeed) or tonumber(config.AirSurgeSpeed) or 1400.0, 200.0, 6000.0)
        local effSpeed = math.min(6000.0, math.max(holdSpeed, ReadHorizontalSpeed(pawn)))
        local liftZ = Clamp(tonumber(config.AirSurgeUpwardBoost) or 0.0, -500.0, 1500.0)
        local rawDirX, rawDirY = AirMobility.ResolveForwardVector(pc, pawn)
        local dirX, dirY = AirMobility.SteerTowardsInput(pawn, pc, rawDirX, rawDirY, holdDt, 180.0)
        local vel = { X = dirX * effSpeed, Y = dirY * effSpeed, Z = liftZ }

        if HasUFunc(pawn, "LaunchCharacter") then
            pcall(function() pawn:LaunchCharacter(vel, true, true) end)
        end
        pcall(function()
            local mc = pawn.CharacterMovement
            if IsValidUObject(mc) then
                if not state._AirSurgeGravityActive or state._AirSurgePawn ~= pawn then
                    state._OrigGravityScale = tonumber(mc.GravityScale) or 1.0
                    state._AirSurgePawn = pawn
                end
                mc.GravityScale = 0.0
                state._AirSurgeGravityActive = true
                state._AirSurgeActiveUntil = now + 0.1
                state._AirSurgeVel = vel
                state._AirSurgeTargetGrav = 0.0
            end
        end)
    end

    state._HoldSurgeActive = true
    state._LastHoldSurgeTick = now
    return true
end

-- Verbose-only diagnostic probe. Samples the REAL engine values (what the game actually has, not what we
-- asked for) while an air surge / hold is active, so we can see who overwrites gravity, speed or montage.
-- Gated on config.DebugMode: when verbose logging is off nothing is read and nothing is logged.
local PROBE_INTERVAL_SEC = 0.5
local PROBE_GRACE_SEC = 1.0

local function ProbeNum(fn)
    local ok, v = pcall(fn)
    if ok and v ~= nil then
        local n = tonumber(v)
        if n ~= nil then return n end
    end
    return nil
end

function AirMobility.ReadProbe(state, pawn)
    local snap = {}
    local mc = nil
    pcall(function() mc = pawn.CharacterMovement end)
    if IsValidUObject(mc) then
        snap.mode = ProbeNum(function() return mc.MovementMode end)
        snap.gravity = ProbeNum(function() return mc.GravityScale end)
        snap.maxWalk = ProbeNum(function() return mc.MaxWalkSpeed end)
        snap.maxFly = ProbeNum(function() return mc.MaxFlySpeed end)
        snap.speedMult = ProbeNum(function() return mc.MovementSpeedMultiplier end)
        snap.maxAccel = ProbeNum(function() return mc.MaxAcceleration end)
        snap.velX = ProbeNum(function() return mc.Velocity.X end)
        snap.velY = ProbeNum(function() return mc.Velocity.Y end)
        snap.velZ = ProbeNum(function() return mc.Velocity.Z end)
    end
    snap.actorZ = ProbeNum(function() return pawn:K2_GetActorLocation().Z end)
    snap.jumps = ProbeNum(function() return pawn.JumpCurrentCount end)
    snap.falling = nil
    pcall(function()
        if mc and HasUFunc(mc, "IsFalling") then snap.falling = (mc:IsFalling() == true) end
    end)

    -- Current montage on the player's anim instance (nil = nothing playing, i.e. our montage was overridden/ended)
    snap.montage = nil
    pcall(function()
        local mesh = pawn.Mesh
        if IsValidUObject(mesh) and HasUFunc(mesh, "GetAnimInstance") then
            local ai = mesh:GetAnimInstance()
            if IsValidUObject(ai) and HasUFunc(ai, "GetCurrentActiveMontage") then
                local m = ai:GetCurrentActiveMontage()
                if IsValidUObject(m) then
                    snap.montage = m:GetFullName()
                end
            end
        end
    end)

    local stam = StaminaCost.GetStaminaComponent(pawn)
    snap.stamina = stam and StaminaCost.GetCurrent(stam) or nil

    -- What we asked for, to compare against what the engine reports
    if state then
        snap.wantGrav = state._AirSurgeTargetGrav
        if state._AirSurgeVel then
            local vx = tonumber(state._AirSurgeVel.X) or 0.0
            local vy = tonumber(state._AirSurgeVel.Y) or 0.0
            snap.wantSpeed = math.sqrt(vx * vx + vy * vy)
        end
        snap.flags = string.format("grav=%s hold=%s flying=%s lockZ=%s",
            tostring(state._AirSurgeGravityActive == true), tostring(state._HoldSurgeActive == true),
            tostring(state._AirSurgeSetFlying == true), tostring(state._AirSurgeLockedZ ~= nil))
    end
    return snap
end

function AirMobility.FormatProbe(snap)
    local function f(v, fmt)
        if v == nil then return "nil" end
        return string.format(fmt or "%.1f", v)
    end
    local horiz = nil
    if snap.velX ~= nil and snap.velY ~= nil then
        horiz = math.sqrt(snap.velX * snap.velX + snap.velY * snap.velY)
    end
    return string.format(
        "[AirProbe] mode=%s falling=%s grav=%s(want %s) horizSpd=%s(want %s) velZ=%s Z=%s maxWalk=%s maxFly=%s speedMult=%s maxAccel=%s jumps=%s stamina=%s montage=%s | %s",
        f(snap.mode, "%d"), tostring(snap.falling), f(snap.gravity, "%.2f"), f(snap.wantGrav, "%.2f"),
        f(horiz), f(snap.wantSpeed), f(snap.velZ), f(snap.actorZ), f(snap.maxWalk), f(snap.maxFly),
        f(snap.speedMult, "%.2f"), f(snap.maxAccel), f(snap.jumps, "%d"), f(snap.stamina),
        tostring(snap.montage), tostring(snap.flags or "-"))
end

-- Returns true if a probe line was logged.
function AirMobility.TickProbe(now, config, state, pawn, debugLogFn)
    if not config or config.DebugMode ~= true then return false end
    if type(debugLogFn) ~= "function" or not state or not IsValidUObject(pawn) then return false end

    local active = state._AirSurgeGravityActive == true or state._HoldSurgeActive == true
    if active then
        state._ProbeUntil = now + PROBE_GRACE_SEC
    elseif (state._ProbeUntil or 0) < now then
        return false
    end
    if (now - (state._LastProbeAt or -999)) < PROBE_INTERVAL_SEC then return false end
    state._LastProbeAt = now

    local ok, snap = pcall(AirMobility.ReadProbe, state, pawn)
    if not ok or type(snap) ~= "table" then return false end
    debugLogFn(AirMobility.FormatProbe(snap))
    return true
end

-- Per-tick entry point called from main.lua's 40Hz GameThread loop.
-- Optional triggerSpellFn(spellName) allows air dodge & hold-surge to cast a customizable Spell Studio spell.
-- Optional stopAnimFn() cleanly stops any looping air-dash montage when hold-surge ends.
function AirMobility.Tick(now, config, state, pc, pawn, debugLogFn, triggerSpellFn, stopAnimFn)
    if not config or not state or not IsValidUObject(pawn) then return false end

    AirMobility.ApplyMultiJump(config, state, pawn, pc, now)
    AirMobility.UpdateActiveSurge(now, state, pawn)

    local airborne = AirMobility.IsAirborne(pawn)
    if not airborne then
        state._AirSurgesUsed = 0
        state._AirDodgePressesInAir = 0
        state._AirSurgePendingTap = false
        state._AirSurgeHoldTriggered = false
        state._LastJumpCurrentCount = 0
    else
        local curJumps = 0
        pcall(function() curJumps = tonumber(pawn.JumpCurrentCount) or 0 end)
        if curJumps > (state._LastJumpCurrentCount or 0) then
            state._LastJumpCurrentCount = curJumps
            AirMobility.ResetFallHeight(pawn)
        end
    end

    AirMobility.TickProbe(now, config, state, pawn, debugLogFn)

    if config.EnableAirSurge == false then
        state._AirSurgeKeyHeld = false
        return false
    end

    -- Avoid polling EnhancedInputLocalPlayerSubsystem on the ground when AirSurgeAirOnly is true
    -- (also prevents touching EnhancedInput during initial world-load frames).
    if config.AirSurgeAirOnly ~= false and not airborne then
        state._AirSurgeKeyHeld = false
        state._AirSurgeKeyPressedAt = nil
        AirMobility.TickHoldSurge(now, config, state, pc, pawn, false, false, triggerSpellFn, stopAnimFn)
        return false
    end

    local rawKeySpec = tostring(config.AirSurgeKey or "AUTO"):gsub("^%s*(.-)%s*$", "%1")
    local keySpec = (rawKeySpec == "" or rawKeySpec:upper() == "AUTO")
        and AirMobility.ResolveDodgeKeys(state, now)
        or rawKeySpec
    local keyDown = AirMobility.IsKeyDown(pc, keySpec)
    local fired = false

    local function fireTapAirSurge()
        if not (config.AirSurgeAirOnly == false or airborne) then return false end
        if airborne and config.AirSurgeSkipFirstAirPress ~= false then
            local presses = state._AirDodgePressesInAir or 0
            state._AirDodgePressesInAir = presses + 1
            if presses == 0 then
                -- Let the game's built-in first air dodge run cleanly without stacking Air Surge on top
                return false
            end
        end
        local spellName = tostring(config.AirSurgeSpell or ""):gsub("^%s*(.-)%s*$", "%1")
        if spellName ~= "" and type(triggerSpellFn) == "function" then
            local cooldown = Clamp(tonumber(config.AirSurgeCooldown) or 0.35, 0.05, 10.0)
            local lastTime = state._LastAirSurgeTime or -999
            local maxCharges = AirMobility.ComputeMaxAirSurges(config, pc, pawn)
            local used = state._AirSurgesUsed or 0
            if (now - lastTime) >= cooldown and (maxCharges == 0 or used < maxCharges) then
                local okSpell = triggerSpellFn(spellName) == true
                if okSpell then
                    state._LastAirSurgeTime = now
                    state._LastHoldSpellCastTime = now
                    state._AirSurgesUsed = used + 1
                    return true
                end
            end
            return false
        end
        return AirMobility.TriggerAirSurge(now, config, state, pc, pawn, debugLogFn)
    end

    local deferTapForHold = (config.EnableHoldAirSurge == true) and airborne
    if keyDown and not state._AirSurgeKeyHeld then
        state._AirSurgeKeyHeld = true
        state._AirSurgeKeyPressedAt = now
        state._AirSurgeHoldTriggered = false
        if deferTapForHold then
            -- Defer tap Air Surge until release (<150ms) so holding B only fires Hover/Hold
            state._AirSurgePendingTap = true
        else
            state._AirSurgePendingTap = false
            fired = fireTapAirSurge()
        end
    elseif not keyDown and state._AirSurgeKeyHeld then
        local wasPendingTap = state._AirSurgePendingTap == true and not state._AirSurgeHoldTriggered
        state._AirSurgeKeyHeld = false
        state._AirSurgeKeyPressedAt = nil
        state._AirSurgePendingTap = false
        state._AirSurgeHoldTriggered = false
        if wasPendingTap then
            fired = fireTapAirSurge()
        end
    end

    if AirMobility.TickHoldSurge(now, config, state, pc, pawn, keyDown, airborne, triggerSpellFn, stopAnimFn) then
        fired = true
    end
    return fired
end

return AirMobility
