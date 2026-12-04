-- ArcaneWilds - Phase 0 Diagnostic Probe for Mod-Owned Weapon Damage Proxy
-- Safely constructs a transient UHeldEquipmentData + UHeldEquipmentItem on the Game Thread,
-- observes ADominionSpellActor.SpellCastingEquipment on vanilla vs mod casts, and tests
-- whether attaching our mod-owned proxy drives native USpellModule_DamageRuntime scaling.

local SpellScanner = require("spell_scanner")
local EquipmentRunes = require("equipment_runes")

local WeaponProxyProbe = {}

WeaponProxyProbe.DEFAULT_TEST_MULTIPLIER = 25.0

local function IsValidUObj(obj)
    if not obj then return false end
    local t = type(obj)
    if t ~= "userdata" and t ~= "table" then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

local function SafeName(obj)
    if not IsValidUObj(obj) then return "None" end
    local ok, n = pcall(function() return obj:GetFullName() end)
    return (ok and n and tostring(n)) or "Unknown"
end

local function SafeShort(obj)
    if not IsValidUObj(obj) then return "None" end
    return SpellScanner.ExtractShortObjectName(SafeName(obj))
end

local function ActorKey(obj)
    if not obj then return nil end
    local ok, addr = pcall(function() return obj.GetAddress and obj:GetAddress() or nil end)
    if ok and addr ~= nil and addr ~= 0 then
        return tostring(addr)
    end
    return tostring(obj)
end

local function FindLiveGameInstance()
    if type(FindAllOf) == "function" then
        local ok, list = pcall(FindAllOf, "GameInstance")
        if ok and type(list) == "table" then
            for _, inst in ipairs(list) do
                if IsValidUObj(inst) and not SafeName(inst):find("Default__", 1, true) then
                    return inst
                end
            end
        end
    end
    if type(FindFirstOf) == "function" then
        local ok, inst = pcall(FindFirstOf, "GameInstance")
        if ok and IsValidUObj(inst) and not SafeName(inst):find("Default__", 1, true) then
            return inst
        end
    end
    return nil
end

local function ResolveLoadout(pc, pawn)
    local ctrl = IsValidUObj(pc) and pc or nil
    if not ctrl and IsValidUObj(pawn) then
        pcall(function()
            if IsValidUObj(pawn.Controller) then ctrl = pawn.Controller end
        end)
    end
    if not ctrl and type(FindFirstOf) == "function" then
        pcall(function() ctrl = FindFirstOf("DominionPlayerController") end)
    end
    if IsValidUObj(ctrl) then
        local lo = nil
        pcall(function() if ctrl.GetLoadout then lo = ctrl:GetLoadout() end end)
        if IsValidUObj(lo) then return lo, ctrl end
        pcall(function() lo = ctrl.LoadoutComponent end)
        if IsValidUObj(lo) then return lo, ctrl end
    end
    return nil, ctrl
end

local function LogProbe(logFn, msg)
    if logFn then
        logFn("[WeaponProxyProbe] " .. tostring(msg))
    end
end

function WeaponProxyProbe.EnsureProxy(state, pc, pawn, testMult, logFn)
    if not state then return nil end
    local mult = tonumber(testMult) or WeaponProxyProbe.DEFAULT_TEST_MULTIPLIER
    local existing = state._WeaponProxyProbe
    if existing and IsValidUObj(existing.itemObj) and IsValidUObj(existing.dataObj) then
        pcall(function() existing.dataObj.DamageMultiplier = mult end)
        pcall(function() existing.dataObj.AdditionalDamageMultiplier = 0.0 end)
        existing.testMult = mult
        return existing
    end

    if type(StaticConstructObject) ~= "function" or type(StaticFindObject) ~= "function" then
        LogProbe(logFn, "ERROR: StaticConstructObject or StaticFindObject unavailable")
        return nil
    end

    local dataCls, itemCls = nil, nil
    pcall(function()
        dataCls = StaticFindObject("/Script/Dominion.HeldEquipmentData")
        itemCls = StaticFindObject("/Script/Dominion.HeldEquipmentItem")
    end)
    if not IsValidUObj(dataCls) or not IsValidUObj(itemCls) then
        LogProbe(logFn, string.format("ERROR: Failed to resolve classes (HeldEquipmentData=%s, HeldEquipmentItem=%s)",
            tostring(IsValidUObj(dataCls)), tostring(IsValidUObj(itemCls))))
        return nil
    end

    local loadout, ctrl = ResolveLoadout(pc, pawn)
    local outer = FindLiveGameInstance() or loadout or ctrl
    if not IsValidUObj(outer) then
        LogProbe(logFn, "ERROR: No valid Outer (GameInstance/LoadoutComponent/PlayerController) found")
        return nil
    end

    local dataObj, itemObj = nil, nil
    local okData, errData = pcall(function() dataObj = StaticConstructObject(dataCls, outer) end)
    local okItem, errItem = pcall(function() itemObj = StaticConstructObject(itemCls, outer) end)
    if not okData or not IsValidUObj(dataObj) or not okItem or not IsValidUObj(itemObj) then
        LogProbe(logFn, string.format("ERROR: StaticConstructObject failed (data=%s/%s, item=%s/%s)",
            tostring(okData), tostring(errData), tostring(okItem), tostring(errItem)))
        return nil
    end

    -- Copy reference metadata from currently equipped staff (if any) so Category/AssociatedSkill/RowHandle match native staves
    local refData = nil
    if IsValidUObj(pawn) then
        local wInfo = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn, loadout)
        if wInfo and IsValidUObj(wInfo.heldData) then
            refData = wInfo.heldData
        end
    end

    pcall(function() dataObj.PowerLevel = 5 end)
    pcall(function() dataObj.Tier = 0 end)
    pcall(function() dataObj.DamageMultiplier = mult end)
    pcall(function() dataObj.AdditionalDamageMultiplier = 0.0 end)
    pcall(function() dataObj.bIsAWeapon = true end)
    pcall(function() dataObj.bLosesDurabilityOnAttack = false end)
    pcall(function() dataObj.bLosesDurabilityOnDamageReceived = false end)
    pcall(function() dataObj.bDestroyWhenBroken = false end)
    pcall(function() dataObj.bDropOnDeath = false end)
    pcall(function() dataObj.AmmoType = 5 end) -- EHeldEquipmentAmmoType::Runes
    if IsValidUObj(refData) then
        pcall(function() dataObj.AssociatedSkill = refData.AssociatedSkill end)
        pcall(function() dataObj.Category = refData.Category end)
        pcall(function() dataObj.BaseHeldEquipmentPowerLevelRowHandle = refData.BaseHeldEquipmentPowerLevelRowHandle end)
        pcall(function() dataObj.PowerLevel = refData.PowerLevel end)
    else
        pcall(function()
            local magicSkill = StaticFindObject("/Game/Gameplay/Character/Player/Skills/SKILL_Magic.SKILL_Magic")
            if IsValidUObj(magicSkill) then dataObj.AssociatedSkill = magicSkill end
        end)
    end

    local setOk = pcall(function()
        if itemObj.SetItemData then
            itemObj:SetItemData(dataObj)
        else
            itemObj.ItemData = dataObj
        end
    end)
    if not setOk then
        pcall(function() itemObj.ItemData = dataObj end)
    end
    pcall(function() itemObj.Count = 1 end)
    pcall(function() itemObj.Durability = 1000 end)

    local readBackData, readBackMult, readBackPower = "nil", "nil", "nil"
    pcall(function()
        local d = (itemObj.GetHeldEquipmentData and itemObj:GetHeldEquipmentData())
            or (itemObj.BP_GetItemData and itemObj:BP_GetItemData())
            or itemObj.ItemData
        if IsValidUObj(d) then
            readBackData = SafeShort(d)
            readBackMult = tostring(d.DamageMultiplier)
        end
    end)
    pcall(function()
        if itemObj.GetPowerLevel then
            readBackPower = tostring(itemObj:GetPowerLevel())
        end
    end)

    local proxy = {
        itemObj = itemObj,
        dataObj = dataObj,
        outerName = SafeShort(outer),
        refDataName = IsValidUObj(refData) and SafeShort(refData) or "None",
        testMult = mult
    }
    state._WeaponProxyProbe = proxy

    LogProbe(logFn, string.format(
        "CONSTRUCTED proxy OK! outer=%s ref=%s item=%s data=%s readBackData=%s dmgMult=%s powerLv=%s",
        proxy.outerName, proxy.refDataName, SafeShort(itemObj), SafeShort(dataObj),
        readBackData, readBackMult, readBackPower))
    return proxy
end

function WeaponProxyProbe.Toggle(state, pc, pawn, logFn, testMult)
    if not state then return false end
    if state._WeaponProxyProbeActive then
        state._WeaponProxyProbeActive = false
        LogProbe(logFn, "PROBE DISABLED (restored normal ArcaneWilds damage scaling)")
        return false
    end

    state._WeaponProxyProbeActive = true
    state._ProbeSeenActors = {}
    WeaponProxyProbe.InstallSpawnHook(state, logFn)
    if SpellScanner.RestoreAllSpellDamage then
        local restored = SpellScanner.RestoreAllSpellDamage()
        if restored > 0 then
            LogProbe(logFn, string.format("Restored %d previously scaled USpellModule_Damage asset(s) to vanilla baseline", restored))
        end
    end

    local proxy = WeaponProxyProbe.EnsureProxy(state, pc, pawn, testMult or WeaponProxyProbe.DEFAULT_TEST_MULTIPLIER, logFn)
    if proxy then
        LogProbe(logFn, string.format(
            "PROBE ENABLED (testMult=%.1fx, USpellModule_Damage mutation BYPASSED). Cast 1 vanilla LMB + 1 ArcaneWilds combo/quick-cast and compare damage numbers!",
            tonumber(proxy.testMult) or WeaponProxyProbe.DEFAULT_TEST_MULTIPLIER))
    else
        LogProbe(logFn, "PROBE ENABLED in observe-only mode (proxy construction failed; see error above)")
    end
    return true
end

function WeaponProxyProbe.InspectAndMaybeAttachActor(state, actor, sourceLabel, isModCast, logFn)
    if not state or not state._WeaponProxyProbeActive then return false end
    if not IsValidUObj(actor) then return false end

    local key = ActorKey(actor)
    if not key then return false end
    state._ProbeSeenActors = state._ProbeSeenActors or {}
    local seen = state._ProbeSeenActors[key]
    if seen and seen.attached then
        return false
    end

    local spellDataName = "None"
    local initEquipName = "None"
    local initEquipDataName = "None"
    local initDmgMult = "nil"
    local initEquipObj = nil

    pcall(function()
        if IsValidUObj(actor.Data) then spellDataName = SafeShort(actor.Data) end
    end)
    pcall(function()
        initEquipObj = actor.SpellCastingEquipment
        if IsValidUObj(initEquipObj) then
            initEquipName = SafeShort(initEquipObj)
            local d = (initEquipObj.GetHeldEquipmentData and initEquipObj:GetHeldEquipmentData())
                or (initEquipObj.BP_GetItemData and initEquipObj:BP_GetItemData())
                or initEquipObj.ItemData
            if IsValidUObj(d) then
                initEquipDataName = SafeShort(d)
                initDmgMult = tostring(d.DamageMultiplier)
            end
        end
    end)

    if not seen then
        seen = { logged = true, attached = false }
        state._ProbeSeenActors[key] = seen
        LogProbe(logFn, string.format(
            "[%s] [%s] actor=%s spell=%s initialEquip=%s equipData=%s equipDmgMult=%s",
            tostring(sourceLabel or "tick"),
            isModCast and "MOD" or "VANILLA",
            SafeShort(actor), spellDataName, initEquipName, initEquipDataName, initDmgMult))
    end

    if isModCast then
        local proxy = state._WeaponProxyProbe
        if proxy and IsValidUObj(proxy.itemObj) and IsValidUObj(proxy.dataObj) then
            local okAssign, errAssign = pcall(function()
                actor.SpellCastingEquipment = proxy.itemObj
            end)
            local verifiedName = "None"
            local verifiedMult = "nil"
            pcall(function()
                local cur = actor.SpellCastingEquipment
                if IsValidUObj(cur) then
                    verifiedName = SafeShort(cur)
                    local d = (cur.GetHeldEquipmentData and cur:GetHeldEquipmentData())
                        or (cur.BP_GetItemData and cur:BP_GetItemData())
                        or cur.ItemData
                    if IsValidUObj(d) then
                        verifiedMult = tostring(d.DamageMultiplier)
                    end
                end
            end)
            seen.attached = okAssign == true
            LogProbe(logFn, string.format(
                "[%s] ATTACHED proxy to MOD actor=%s (ok=%s err=%s) -> verifiedEquip=%s verifiedDmgMult=%s",
                tostring(sourceLabel or "tick"), SafeShort(actor),
                tostring(okAssign), tostring(okAssign and "" or errAssign),
                verifiedName, verifiedMult))
            return okAssign == true
        end
    end
    return false
end

local function IsLikelyModCast(state, actor, now)
    if not state then return false end
    local t = tonumber(now) or os.clock()
    local lastTrig = tonumber(state._PendingModMulticastAt) or 0
    if lastTrig > 0 and (t - lastTrig) <= 0.35 then
        return true
    end
    if state._ModSpellActors and actor then
        local k = ActorKey(actor)
        if k and state._ModSpellActors[k] ~= nil then
            return true
        end
    end
    return false
end

function WeaponProxyProbe.Tick(state, pc, pawn, combatMagic, now, logFn)
    if not state or not state._WeaponProxyProbeActive then return false end
    if not IsValidUObj(combatMagic) then return false end
    local actor = nil
    pcall(function()
        local a = combatMagic.CurrentSpellActor
        if IsValidUObj(a) then actor = a end
    end)
    if not actor then return false end
    local isMod = IsLikelyModCast(state, actor, now)
    return WeaponProxyProbe.InspectAndMaybeAttachActor(state, actor, "tick", isMod, logFn)
end

function WeaponProxyProbe.InstallSpawnHook(state, logFn)
    if not state or state._WeaponProxySpawnHookInstalled then return false end
    if type(NotifyOnNewObject) ~= "function" then return false end
    local ok = pcall(function()
        NotifyOnNewObject("/Script/Dominion.DominionSpellActor", function(newActor)
            if not state._WeaponProxyProbeActive then return end
            local isMod = IsLikelyModCast(state, newActor, os.clock())
            WeaponProxyProbe.InspectAndMaybeAttachActor(state, newActor, "new-object", isMod, logFn)
        end)
    end)
    if ok then
        state._WeaponProxySpawnHookInstalled = true
    end
    return ok
end

return WeaponProxyProbe
