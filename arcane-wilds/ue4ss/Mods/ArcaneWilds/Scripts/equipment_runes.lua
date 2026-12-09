-- ArcaneWilds - Equipment, Ancient Magicks State & Rune Consumption
-- Detects equipped weapon/runes/Ancient Magicks toggles and deducts runes on swapped casts.

local SpellScanner = require("spell_scanner")

local EquipmentRunes = {}

-- ELoadoutSlot (UHTHeaderDump/Dominion/Public/ELoadoutSlot.h)
local LOADOUT_SLOT_MAGIC_AMMO_1 = 6
local LOADOUT_SLOT_HELD_RIGHT   = 7
local LOADOUT_SLOT_HELD_LEFT    = 8

-- EHeldEquipmentAmmoType (UHTHeaderDump/Dominion/Public/EHeldEquipmentAmmoType.h)
local AMMO_TYPE_RUNES = 5

-- EMagicAmmoVfxElement (UHTHeaderDump/Dominion/Public/EMagicAmmoVfxElement.h)
local MAGIC_AMMO_VFX_TO_ELEM = {
    [1] = "Air",
    [2] = "Fire",
    [3] = "Water",
    [4] = "Earth"
}

local NON_RUNE_ITEM_PATTERNS = {
    "arrow", "wateringcan", "watering_can", "staff", "wand", "sword", "axe",
    "pickaxe", "bow", "shield", "armor", "armour", "helm", "robe", "boots",
    "gloves", "potion", "recipe", "blueprint", "grimoire"
}

local function IsNonRuneItemName(shortLower)
    for _, pat in ipairs(NON_RUNE_ITEM_PATTERNS) do
        if shortLower:find(pat, 1, true) then
            return true
        end
    end
    return false
end

local function ScoreRuneCandidate(shortLower, elemKey, isMagicAmmoPool)
    if IsNonRuneItemName(shortLower) then
        return 0
    end
    local score = isMagicAmmoPool and 100 or 10
    if shortLower == ("item_rune_" .. elemKey) or shortLower == ("rune_" .. elemKey) then
        score = score + 50
    elseif shortLower:find("item_rune_", 1, true) then
        score = score + 30
    end
    return score
end

function EquipmentRunes.DiscoverRuneItemAssets(state)
    local pools = {}
    local magicAmmos = nil
    pcall(function() magicAmmos = FindAllOf("MagicAmmoData") end)
    if magicAmmos and #magicAmmos > 0 then
        table.insert(pools, { list = magicAmmos, isMagicAmmo = true })
    end
    local items = nil
    pcall(function() items = FindAllOf("ItemData") end)
    if items and #items > 0 then
        table.insert(pools, { list = items, isMagicAmmo = false })
    end
    local bestScores = {}
    local function consider(elemKey, item, shortLower, isMagicAmmo)
        local score = ScoreRuneCandidate(shortLower, elemKey, isMagicAmmo)
        if score <= 0 then return end
        if score > (bestScores[elemKey] or 0) then
            bestScores[elemKey] = score
            state.RuneItemDataCache[elemKey] = item
        end
    end
    for _, pool in ipairs(pools) do
        for _, item in ipairs(pool.list) do
            if item and item:IsValid() then
                local full = SpellScanner.SafeGetName(item):lower()
                local short = SpellScanner.ExtractShortObjectName(full):lower()
                if full:find("rune") or short:find("rune") then
                    if short:find("fire") then consider("fire", item, short, pool.isMagicAmmo)
                    elseif short:find("water") then consider("water", item, short, pool.isMagicAmmo)
                    elseif short:find("air") or short:find("wind") then consider("air", item, short, pool.isMagicAmmo)
                    elseif short:find("earth") then consider("earth", item, short, pool.isMagicAmmo)
                    elseif short:find("blood") then consider("blood", item, short, pool.isMagicAmmo)
                    elseif short:find("ice") or short:find("frost") then consider("ice", item, short, pool.isMagicAmmo)
                    elseif short:find("smoke") then consider("smoke", item, short, pool.isMagicAmmo)
                    elseif short:find("shadow") then consider("shadow", item, short, pool.isMagicAmmo)
                    elseif short:find("death") then consider("death", item, short, pool.isMagicAmmo)
                    elseif short:find("chaos") then consider("chaos", item, short, pool.isMagicAmmo)
                    elseif short:find("nature") then consider("nature", item, short, pool.isMagicAmmo)
                    elseif short:find("law") then consider("law", item, short, pool.isMagicAmmo)
                    end
                end
            end
        end
    end
end

function EquipmentRunes.GetActiveAncientMagicksToggle(pawn, combatMagic)
    local activeHam = nil
    pcall(function()
        local subsys = FindFirstOf("CombatSpellDataSubsystem")
        if subsys and subsys:IsValid() then
            local toggleProps = { "ActiveBarrageSpell", "SelectedBarrage", "CurrentAncientSpell", "ActiveSpell", "ToggledSpell" }
            for _, prop in ipairs(toggleProps) do
                local val = nil
                pcall(function() val = subsys[prop] end)
                if val and type(val) == "userdata" and val:IsValid() then
                    local sName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(val))
                    if sName:lower():find("^ham_") then
                        activeHam = sName
                        break
                    end
                end
            end
        end
    end)

    if not activeHam and pawn and pawn:IsValid() then
        pcall(function()
            local asc = pawn.AbilitySystemComponent
            if asc and asc:IsValid() then
                local curActor = combatMagic and combatMagic:IsValid()
                    and (combatMagic.CurrentAbilityActor or combatMagic.CurrentSpellActor)
                if curActor and curActor:IsValid() then
                    local d = curActor.Data
                    if d and d:IsValid() then
                        local sName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(d))
                        if sName:lower():find("^ham_") then
                            activeHam = sName
                        end
                    end
                end
            end
        end)
    end

    return activeHam
end


local function IsValidUObj(obj)
    if not obj or type(obj) ~= "userdata" then return false end
    local ok, valid = pcall(function() return obj:IsValid() end)
    return ok and valid == true
end

local function ResolveLoadoutComponent(pawn)
    local pc = nil
    if IsValidUObj(pawn) then
        pcall(function()
            if IsValidUObj(pawn.Controller) then pc = pawn.Controller end
        end)
    end
    if not IsValidUObj(pc) then
        pcall(function() pc = FindFirstOf("DominionPlayerController") end)
    end
    if IsValidUObj(pc) then
        local loadout = nil
        pcall(function()
            if pc.GetLoadout then loadout = pc:GetLoadout() end
        end)
        if IsValidUObj(loadout) then return loadout end
        pcall(function() loadout = pc.LoadoutComponent end)
        if IsValidUObj(loadout) then return loadout end
    end
    local fallback = nil
    pcall(function() fallback = FindFirstOf("LoadoutComponent") end)
    if IsValidUObj(fallback) then return fallback end
    return nil
end

local function HasCallableMethod(obj, methodName)
    if not IsValidUObj(obj) or not methodName then return false end
    local ok, fn = pcall(function() return obj[methodName] end)
    if not ok or fn == nil then return false end
    local t = type(fn)
    if t == "function" then return true end
    if t == "userdata" then
        local okV, valid = pcall(function() return fn:IsValid() end)
        return okV and valid == true
    end
    return false
end

local function ExtractItemDataFromItem(itemObj)
    if not IsValidUObj(itemObj) then return nil end
    local dataObj = nil
    pcall(function()
        if HasCallableMethod(itemObj, "BP_GetMagicAmmoData") then
            local d = itemObj:BP_GetMagicAmmoData()
            if IsValidUObj(d) then dataObj = d end
        end
    end)
    if IsValidUObj(dataObj) then return dataObj end
    pcall(function()
        if HasCallableMethod(itemObj, "BP_GetItemData") then
            local d = itemObj:BP_GetItemData()
            if IsValidUObj(d) then dataObj = d end
        end
    end)
    if IsValidUObj(dataObj) then return dataObj end
    pcall(function()
        if IsValidUObj(itemObj.ItemData) then dataObj = itemObj.ItemData end
    end)
    if IsValidUObj(dataObj) then return dataObj end
    return nil
end

local function ReadGameplayTagString(tag)
    if not tag then return "" end
    local out = ""
    pcall(function()
        if tag.TagName then
            if type(tag.TagName) == "userdata" and tag.TagName.ToString then
                out = tag.TagName:ToString() or ""
            else
                out = tostring(tag.TagName or "")
            end
        end
    end)
    if out == "None" then return "" end
    return out
end

local function InspectHeldWeaponData(heldData, handCategoryTagStr)
    if not IsValidUObj(heldData) then
        return false, false, nil
    end

    local fullName = SpellScanner.SafeGetName(heldData)
    local shortName = SpellScanner.ExtractShortObjectName(fullName)
    local lowerName = fullName:lower()

    local catTagStr = tostring(handCategoryTagStr or "")
    pcall(function()
        local itemCat = ReadGameplayTagString(heldData.Category)
        if itemCat ~= "" then
            catTagStr = catTagStr .. " " .. itemCat
        end
    end)
    local catTagLower = catTagStr:lower()

    local ammoType = nil
    pcall(function() ammoType = tonumber(heldData.AmmoType) end)

    local hasMagicAttackCollection = false
    pcall(function()
        local mac = heldData.MagicAttackCollection
        if IsValidUObj(mac) then
            hasMagicAttackCollection = true
        end
    end)

    local isMagicWeapon = false
    if ammoType == AMMO_TYPE_RUNES or hasMagicAttackCollection then
        isMagicWeapon = true
    elseif ammoType ~= 2 and ammoType ~= 3 and ammoType ~= 4 then
        -- Fallback for modded staves/wands without standard AmmoType
        if lowerName:find("staff") or lowerName:find("wand")
            or lowerName:find("sceptre") or lowerName:find("scepter")
            or lowerName:find("grimoire") or lowerName:find("ancientstaff")
            or lowerName:find("conjurer")
            or catTagLower:find("staff") or catTagLower:find("wand") or catTagLower:find("magic") then
            isMagicWeapon = true
        end
    end

    local isWand = (lowerName:find("wand") ~= nil) or (catTagLower:find("wand") ~= nil)
    return isMagicWeapon, isWand, shortName
end

function EquipmentRunes.GetEquippedMagicWeaponObject(pawn, loadout)
    if not IsValidUObj(pawn) then return nil end
    local lo = IsValidUObj(loadout) and loadout or ResolveLoadoutComponent(pawn)
    if not IsValidUObj(lo) or not lo.GetEquipmentFromSlot then return nil end

    local rightEq, leftEq = nil, nil
    pcall(function()
        local eq = lo:GetEquipmentFromSlot(LOADOUT_SLOT_HELD_RIGHT)
        if IsValidUObj(eq) then rightEq = eq end
    end)
    pcall(function()
        local eq = lo:GetEquipmentFromSlot(LOADOUT_SLOT_HELD_LEFT)
        if IsValidUObj(eq) then leftEq = eq end
    end)

    -- Prefer whichever held slot is a magic weapon (staff/wand); fall back to right hand
    if rightEq then
        local rName = SpellScanner.SafeGetName(rightEq):lower()
        local rData = nil
        pcall(function() rData = rightEq.ItemData end)
        local rDataName = IsValidUObj(rData) and SpellScanner.SafeGetName(rData):lower() or ""
        if rName:find("staff") or rName:find("wand") or rDataName:find("staff") or rDataName:find("wand") then
            return rightEq
        end
    end
    if leftEq then
        local lName = SpellScanner.SafeGetName(leftEq):lower()
        local lData = nil
        pcall(function() lData = leftEq.ItemData end)
        local lDataName = IsValidUObj(lData) and SpellScanner.SafeGetName(lData):lower() or ""
        if lName:find("staff") or lName:find("wand") or lDataName:find("staff") or lDataName:find("wand") then
            return leftEq
        end
    end
    return rightEq or leftEq
end

function EquipmentRunes.GetEquippedMagicWeaponInfo(pawn, loadout)
    local info = {
        hasMagicWeapon = false,
        weaponSuffix = "",
        weaponName = nil,
        heldData = nil,
        hand = nil,
        checked = false
    }
    if not IsValidUObj(pawn) then return info end

    local equipComp = nil
    pcall(function()
        if pawn.GetPlayerEquipmentComponent then
            equipComp = pawn:GetPlayerEquipmentComponent()
        end
    end)
    if not IsValidUObj(equipComp) then
        pcall(function() equipComp = pawn.PlayerEquipmentComponent end)
    end

    local rData, lData = nil, nil
    local rTagStr, lTagStr = "", ""

    if IsValidUObj(equipComp) then
        info.checked = true
        pcall(function()
            if equipComp.GetHeldEquipmentDataRight then
                local d = equipComp:GetHeldEquipmentDataRight()
                if IsValidUObj(d) then rData = d end
            end
        end)
        if not IsValidUObj(rData) then
            pcall(function()
                local actor = equipComp.HeldEquipmentActorRight
                if IsValidUObj(actor) then
                    local d = (actor.GetHeldEquipmentData and actor:GetHeldEquipmentData()) or actor.HeldEquipmentData
                    if IsValidUObj(d) then rData = d end
                end
            end)
        end
        pcall(function()
            if equipComp.GetRightHandEquipmentCategory then
                rTagStr = ReadGameplayTagString(equipComp:GetRightHandEquipmentCategory())
            end
        end)

        pcall(function()
            if equipComp.GetHeldEquipmentDataLeft then
                local d = equipComp:GetHeldEquipmentDataLeft()
                if IsValidUObj(d) then lData = d end
            end
        end)
        if not IsValidUObj(lData) then
            pcall(function()
                local actor = equipComp.HeldEquipmentActorLeft
                if IsValidUObj(actor) then
                    local d = (actor.GetHeldEquipmentData and actor:GetHeldEquipmentData()) or actor.HeldEquipmentData
                    if IsValidUObj(d) then lData = d end
                end
            end)
        end
        pcall(function()
            if equipComp.GetLeftHandEquipmentCategory then
                lTagStr = ReadGameplayTagString(equipComp:GetLeftHandEquipmentCategory())
            end
        end)
    end

    if IsValidUObj(loadout) then
        info.checked = true
        if not IsValidUObj(rData) then
            pcall(function()
                local eq = loadout:GetEquipmentFromSlot(LOADOUT_SLOT_HELD_RIGHT)
                local d = ExtractItemDataFromItem(eq)
                if IsValidUObj(d) then rData = d end
            end)
        end
        if not IsValidUObj(lData) then
            pcall(function()
                local eq = loadout:GetEquipmentFromSlot(LOADOUT_SLOT_HELD_LEFT)
                local d = ExtractItemDataFromItem(eq)
                if IsValidUObj(d) then lData = d end
            end)
        end
    end

    local rIsMagic, rIsWand, rName = InspectHeldWeaponData(rData, rTagStr)
    if rIsMagic then
        info.hasMagicWeapon = true
        info.weaponSuffix = rIsWand and "_Wand" or ""
        info.weaponName = rName
        info.heldData = rData
        info.hand = "Right"
        return info
    end

    local lIsMagic, lIsWand, lName = InspectHeldWeaponData(lData, lTagStr)
    if lIsMagic then
        info.hasMagicWeapon = true
        info.weaponSuffix = lIsWand and "_Wand" or ""
        info.weaponName = lName
        info.heldData = lData
        info.hand = "Left"
        return info
    end

    info.weaponName = rName or lName
    info.heldData = rData or lData
    return info
end

function EquipmentRunes.GetEquippedMagicRuneInfo(pawn, loadout, state)
    if not IsValidUObj(loadout) then
        return nil, nil, 0, nil
    end

    local ammoItem = nil
    pcall(function()
        if loadout.GetEquipmentFromSlot then
            local eq = loadout:GetEquipmentFromSlot(LOADOUT_SLOT_MAGIC_AMMO_1)
            if IsValidUObj(eq) then ammoItem = eq end
        end
    end)

    if not IsValidUObj(ammoItem) then
        pcall(function()
            if loadout.GetSlotIndexForSlot and loadout.GetItemFromSlot then
                local slotIdx = tonumber(loadout:GetSlotIndexForSlot(LOADOUT_SLOT_MAGIC_AMMO_1))
                if slotIdx and slotIdx >= 0 then
                    local it = loadout:GetItemFromSlot(slotIdx)
                    if IsValidUObj(it) then ammoItem = it end
                end
            end
        end)
    end

    if not IsValidUObj(ammoItem) then
        pcall(function()
            if loadout.GetSlotIndexForSlot and loadout.ItemSlots and loadout.ItemSlots.ForEach then
                local slotIdx = tonumber(loadout:GetSlotIndexForSlot(LOADOUT_SLOT_MAGIC_AMMO_1))
                if slotIdx and slotIdx >= 0 then
                    loadout.ItemSlots:ForEach(function(luaIdx, elemWrapper)
                        if IsValidUObj(ammoItem) then return end
                        if (luaIdx - 1) == slotIdx then
                            local it = nil
                            pcall(function() it = elemWrapper:get() end)
                            if IsValidUObj(it) then ammoItem = it end
                        end
                    end)
                end
            end
        end)
    end

    if not IsValidUObj(ammoItem) then
        return nil, nil, 0, nil
    end

    local stackCount = nil
    pcall(function()
        if ammoItem.GetStackSize then
            stackCount = tonumber(ammoItem:GetStackSize())
        end
    end)
    if stackCount == nil then
        pcall(function() stackCount = tonumber(ammoItem.Count) end)
    end
    if stackCount ~= nil and stackCount <= 0 then
        return nil, nil, 0, nil
    end

    local ammoData = ExtractItemDataFromItem(ammoItem)
    local fullStr = SpellScanner.SafeGetName(ammoItem)
    if IsValidUObj(ammoData) then
        fullStr = fullStr .. " " .. SpellScanner.SafeGetName(ammoData)
    end
    local lowerStr = fullStr:lower()
    local shortName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(ammoData or ammoItem))

    local elem = nil
    -- Check specific modded rune/ammo tags first (e.g. Conjurer / Ancient Magicks)
    if lowerStr:find("conjurer") or lowerStr:find("ham_") or lowerStr:find("ancientstaff") then
        elem = SpellScanner.ClassifyEquippedName(fullStr)
    end

    -- Authoritative C++ enum on UMagicAmmoData (EMagicAmmoVfxElement: 1=Air, 2=Fire, 3=Water, 4=Earth)
    if not elem and IsValidUObj(ammoData) then
        local vfxEnum = nil
        pcall(function()
            if ammoData.GetAmmoFVXElementValue then
                vfxEnum = tonumber(ammoData:GetAmmoFVXElementValue())
            end
        end)
        if vfxEnum == nil or vfxEnum == 0 then
            pcall(function() vfxEnum = tonumber(ammoData.AmmoVfxElementValue) end)
        end
        if vfxEnum and MAGIC_AMMO_VFX_TO_ELEM[vfxEnum] then
            elem = MAGIC_AMMO_VFX_TO_ELEM[vfxEnum]
        end
    end

    -- Fallback: classify by rune asset name (e.g. ITEM_Rune_Fire -> Fire)
    if not elem then
        elem = SpellScanner.ClassifyEquippedName(fullStr)
    end

    if elem and state and state.RuneItemDataCache and IsValidUObj(ammoData) then
        state.RuneItemDataCache[elem:lower()] = ammoData
    end

    return elem, ammoData, stackCount or 1, shortName
end

function EquipmentRunes.DetectEquippedCategory(pawn, combatMagic, state, debugLogFn)
    if not IsValidUObj(pawn) then
        return nil
    end

    local loadout = ResolveLoadoutComponent(pawn)
    local weaponInfo = EquipmentRunes.GetEquippedMagicWeaponInfo(pawn, loadout)
    state.HasMagicWeaponEquipped = weaponInfo.hasMagicWeapon
    state.LastKnownWeaponName = weaponInfo.weaponName
    state.LastKnownWeaponSuffix = weaponInfo.weaponSuffix or ""

    -- Must have a magic weapon (staff / wand) equipped to enable magic combos.
    if weaponInfo.checked and not weaponInfo.hasMagicWeapon then
        if state.LastKnownEquippedElement ~= nil or state.AnchorElement ~= nil then
            if debugLogFn then
                debugLogFn("No staff/wand equipped (holding: " .. tostring(weaponInfo.weaponName or "None") .. ") -> Cleared equipped magic element")
            end
            state.LastKnownEquippedElement = nil
            state.AnchorElement = nil
            state.LastKnownRuneName = nil
            if not state.ActiveMacro then
                state.PendingAnchorReturn = false
                state.LastObservedChainedSpell = nil
            end
        end
        return nil
    end

    -- Detect the player's actually equipped elemental rune from LoadoutComponent (ELoadoutSlot::MagicAmmo1).
    local detectedElem, _, _, runeShortName = nil, nil, 0, nil
    if IsValidUObj(loadout) then
        detectedElem, _, _, runeShortName = EquipmentRunes.GetEquippedMagicRuneInfo(pawn, loadout, state)
    end
    state.LastKnownRuneName = runeShortName
    local hasExplicitRuneEquipped = (detectedElem ~= nil)

    local activeHam = EquipmentRunes.GetActiveAncientMagicksToggle(pawn, combatMagic)
    if activeHam and not hasExplicitRuneEquipped then
        detectedElem = activeHam
    elseif activeHam and hasExplicitRuneEquipped then
        if IsValidUObj(combatMagic) and not state.ActiveMacro then
            pcall(function()
                local chained = IsValidUObj(combatMagic.LastChainedAbility) and combatMagic.LastChainedAbility or combatMagic.LastChainedSpell
                if IsValidUObj(chained) then
                    local chainedName = SpellScanner.SafeGetName(chained):lower()
                    if chainedName:find("ham_") or chainedName:find("ancientstaff") then
                        pcall(function() combatMagic.LastChainedAbility = nil end)
                        pcall(function() combatMagic.LastChainedSpell = nil end)
                        if debugLogFn then
                            debugLogFn("Cleared stale Ancient Magicks LastChainedAbility after rune swap to " .. tostring(detectedElem))
                        end
                    end
                end
            end)
        end
    end

    if detectedElem then
        local isBaseFour = (detectedElem == "Fire" or detectedElem == "Water" or detectedElem == "Air" or detectedElem == "Earth")
        local fullCat = isBaseFour and (detectedElem .. (weaponInfo.weaponSuffix or "")) or detectedElem

        local changedFromLast = (state.LastKnownEquippedElement ~= nil and state.LastKnownEquippedElement ~= fullCat)
        if not state.ActiveMacro then
            if state.LastKnownEquippedElement ~= fullCat or state.AnchorElement ~= fullCat then
                if debugLogFn then
                    debugLogFn(string.format("Equipped element synced: %s -> %s (Weapon=%s, Rune=%s)",
                        tostring(state.LastKnownEquippedElement), tostring(fullCat),
                        tostring(weaponInfo.weaponName or "Unknown"), tostring(runeShortName or activeHam or "None")))
                end
                state.AnchorElement = fullCat
                state.PendingAnchorReturn = false
                state.LastObservedChainedSpell = nil
                if IsValidUObj(combatMagic) then
                    pcall(function() combatMagic.LastChainedAbility = nil end)
                    pcall(function() combatMagic.LastChainedSpell = nil end)
                end
            end
        elseif changedFromLast then
            if debugLogFn then
                debugLogFn("Rune/weapon swapped mid-state -> Clearing stale macro & syncing to [" .. tostring(fullCat) .. "]")
            end
            state.ActiveMacro = nil
            state.StageIndex = 1
            state.StepInStage = 1
            state.PendingAnchorReturn = false
            state.StepInFlight = false
            state.InFlightSpellObj = nil
            state.LastObservedChainedSpell = nil
            state.AnchorElement = fullCat
            if IsValidUObj(combatMagic) then
                pcall(function() combatMagic.LastChainedAbility = nil end)
                pcall(function() combatMagic.LastChainedSpell = nil end)
            end
        end

        state.LastKnownEquippedElement = fullCat
        return fullCat
    end

    -- If loadout was valid and MagicAmmo1 has no elemental rune equipped (and no Ancient Magicks toggle),
    -- do NOT fall back to stale LastKnownEquippedElement or active/previous spell actors.
    if IsValidUObj(loadout) then
        if state.LastKnownEquippedElement ~= nil or state.AnchorElement ~= nil then
            if debugLogFn then
                debugLogFn("No elemental runes equipped in MagicAmmo1 -> Cleared equipped magic element")
            end
            state.LastKnownEquippedElement = nil
            state.AnchorElement = nil
            state.PendingAnchorReturn = false
            state.LastObservedChainedSpell = nil
        end
        return nil
    end

    return state.LastKnownEquippedElement
end

local function CollectPlayerInventories(pawn)
    local invTargets = {}
    local seen = {}
    local function addInv(inv)
        if not inv then return end
        local okV, valid = pcall(function() return inv:IsValid() end)
        if not okV or not valid then return end
        local key = tostring(inv)
        if not seen[key] then
            seen[key] = true
            table.insert(invTargets, inv)
        end
    end

    local pc = nil
    pcall(function()
        if pawn.Controller and pawn.Controller:IsValid() then
            pc = pawn.Controller
        end
    end)
    if not pc then
        pcall(function()
            local found = FindFirstOf("DominionPlayerController")
            if found and found:IsValid() then pc = found end
        end)
    end

    if pc then
        -- Prefer equipped loadout (MagicAmmo1) first, then main/personal inventory
        pcall(function() if pc.GetLoadout then addInv(pc:GetLoadout()) end end)
        pcall(function() addInv(pc.LoadoutComponent) end)
        pcall(function() if pc.GetInventory then addInv(pc:GetInventory()) end end)
        pcall(function() addInv(pc.InventoryComponent) end)
        pcall(function() if pc.GetPersonalInventory then addInv(pc:GetPersonalInventory()) end end)
        pcall(function() addInv(pc.PersonalInventoryComponent) end)
    end

    pcall(function() addInv(pawn.InventoryComponent) end)
    pcall(function() addInv(pawn.PlayerEquipmentComponent) end)

    return invTargets
end

function EquipmentRunes.GetItemCountFromInventory(pawn, itemData)
    if not pawn or not pawn:IsValid() or not itemData or not itemData:IsValid() then
        return nil
    end
    local invTargets = CollectPlayerInventories(pawn)
    local total = 0
    local checkedAny = false
    for _, inv in ipairs(invTargets) do
        if inv.GetNumItemsByData then
            local ok, num = pcall(function() return inv:GetNumItemsByData(itemData) end)
            if ok and type(num) == "number" then
                checkedAny = true
                if num > 0 then
                    total = total + num
                end
            end
        end
    end
    if not checkedAny then return nil end
    return total
end

function EquipmentRunes.ConsumeItemsFromInventory(pawn, itemData, count)
    if not pawn or not pawn:IsValid() or not itemData or not itemData:IsValid() then
        return false
    end
    local qty = math.max(1, math.floor(count or 1))
    local invTargets = CollectPlayerInventories(pawn)

    -- Primary path: native UInventoryComponent::RemoveItemByData(const UItemData*, int32)
    local remaining = qty
    local anyNativeRemoved = false
    for _, inv in ipairs(invTargets) do
        if remaining <= 0 then break end
        if inv.RemoveItemByData then
            local toTake = remaining
            if inv.GetNumItemsByData then
                local okNum, avail = pcall(function() return inv:GetNumItemsByData(itemData) end)
                if okNum and type(avail) == "number" then
                    if avail <= 0 then
                        toTake = 0
                    else
                        toTake = math.min(remaining, avail)
                    end
                end
            end
            if toTake > 0 then
                local ok, res = pcall(function() return inv:RemoveItemByData(itemData, toTake) end)
                if ok and (res == true or res == nil) then
                    anyNativeRemoved = true
                    remaining = remaining - toTake
                end
            end
        end
    end
    if anyNativeRemoved and remaining <= 0 then
        return true
    end

    -- Legacy fallback for mocks or older components without RemoveItemByData
    local consumed = false
    for _, inv in ipairs(invTargets) do
        local methodNames = { "RemoveItem", "ConsumeItem", "RemoveItemsByData", "Server_RemoveItem" }
        for _, mName in ipairs(methodNames) do
            if not consumed and inv[mName] then
                local ok, res = pcall(function()
                    return inv[mName](inv, itemData, remaining)
                end)
                if ok and (res == nil or res == true) then
                    consumed = true
                    break
                end
            end
        end
        if consumed then break end
    end

    if not consumed then
        pcall(function()
            local bpLib = StaticFindObject("/Script/Dominion.Default__DominionRuntimeBlueprintLibrary")
            if bpLib and bpLib:IsValid() then
                if bpLib.RemoveItemFromPlayer then
                    local ok, res = pcall(function() return bpLib:RemoveItemFromPlayer(pawn, itemData, remaining) end)
                    if ok and (res == nil or res == true) then consumed = true end
                elseif bpLib.ConsumeItemForPlayer then
                    local ok, res = pcall(function() return bpLib:ConsumeItemForPlayer(pawn, itemData, remaining) end)
                    if ok and (res == nil or res == true) then consumed = true end
                end
            end
        end)
    end

    return consumed or anyNativeRemoved
end

function EquipmentRunes.FormatRuneDisplayName(runeTypeOrItemName)
    local s = tostring(runeTypeOrItemName or "")
    s = s:gsub("^%s*(.-)%s*$", "%1")
    if s == "" then return "Rune" end
    -- Strip common item prefixes like Item_Rune_Air or Rune_Fire
    local stripped = s:gsub("^[Ii]tem_[Rr]une_", ""):gsub("^[Rr]une_", "")
    stripped = stripped:gsub("_+", " ")
    stripped = stripped:gsub("^%s*(.-)%s*$", "%1")
    if stripped == "" then return "Rune" end
    local titled = stripped:gsub("(%a)([%w']*)", function(first, rest)
        return first:upper() .. rest:lower()
    end)
    if not titled:lower():find("rune", 1, true) then
        titled = titled .. " Rune"
    end
    return titled
end

-- Scale a rune cost down by the player's skill level (e.g. Magic) and max refund percentage (at level 99),
-- rounding to the nearest integer (0 skips rune deduction).
-- Formula: floor(baseCount * (1 - (skillLevel / 99) * (maxRefundPct / 100)) + 0.5)
function EquipmentRunes.ApplyRuneSkillRefund(baseCount, pawn, entry)
    local count = tonumber(baseCount)
    if not count or count ~= count or count <= 0 then
        return 0, nil, nil, nil
    end
    local roundedBase = math.max(0, math.floor(count + 0.5))

    local def = entry and entry.customDef
    local skillName = (entry and entry.runeCostScalingSkill) or (def and def.runeCostScalingSkill)
    local maxRefundPct = (entry and entry.runeCostMaxRefundPct)
    if maxRefundPct == nil and def then
        maxRefundPct = def.runeCostMaxRefundPct
    end

    if type(skillName) ~= "string" then return roundedBase, nil, nil, nil end
    skillName = skillName:gsub("^%s*(.-)%s*$", "%1")
    if skillName == "" or skillName:lower() == "none" then
        return roundedBase, nil, nil, nil
    end

    local pct = tonumber(maxRefundPct)
    if not pct or pct <= 0 then
        return roundedBase, nil, nil, nil
    end
    pct = math.max(0.0, math.min(100.0, pct))

    if not pawn or not pcall(function() return pawn:IsValid() end) then
        return roundedBase, skillName, nil, pct
    end
    local okValid, isValid = pcall(function() return pawn:IsValid() end)
    if not okValid or not isValid then
        return roundedBase, skillName, nil, pct
    end

    local okPS, ProgressionScaling = pcall(require, "progression_scaling")
    if not okPS or not ProgressionScaling or type(ProgressionScaling.GetPlayerSkillLevel) ~= "function" then
        return roundedBase, skillName, nil, pct
    end

    local okLvl, rawLvl = pcall(ProgressionScaling.GetPlayerSkillLevel, nil, pawn, skillName)
    local skillLevel = okLvl and tonumber(rawLvl) or nil
    if not skillLevel or skillLevel <= 0 then
        return roundedBase, skillName, nil, pct
    end
    skillLevel = math.max(1.0, math.min(99.0, skillLevel))

    local refundFraction = (skillLevel / 99.0) * (pct / 100.0)
    local scaled = math.max(0, math.floor(count * (1.0 - refundFraction) + 0.5))
    return scaled, skillName, skillLevel, pct
end

local function ApplyScalingToRuneCostList(costs, pawn, entry)
    if not pawn or type(costs) ~= "table" or #costs == 0 then
        return costs
    end
    local out = {}
    for _, c in ipairs(costs) do
        local scaled = EquipmentRunes.ApplyRuneSkillRefund(c.count, pawn, entry)
        if scaled > 0 then
            c.count = scaled
            table.insert(out, c)
        end
    end
    return out
end

function EquipmentRunes.ResolveSpellRuneCosts(state, entry, pawn)
    if not entry then return {} end

    -- Priority 1: Explicit multi-rune list on custom spell (entry.runeCosts or entry.customDef.runeCosts)
    local explicitList = entry.runeCosts or (entry.customDef and entry.customDef.runeCosts)
    if type(explicitList) == "table" and #explicitList > 0 then
        local resolved = {}
        local triedDiscover = false
        for _, rc in ipairs(explicitList) do
            if type(rc) == "table" and rc.type and tostring(rc.type) ~= "" then
                local key = tostring(rc.type):lower()
                local cnt = math.max(0, math.floor((tonumber(rc.count) or 1) + 0.5))
                if cnt > 0 then
                    local runeItem = state and state.RuneItemDataCache and state.RuneItemDataCache[key] or nil
                    if (not runeItem or not runeItem:IsValid()) and state and not triedDiscover then
                        triedDiscover = true
                        EquipmentRunes.DiscoverRuneItemAssets(state)
                        runeItem = state.RuneItemDataCache and state.RuneItemDataCache[key] or nil
                    end
                    local validItem = (runeItem and runeItem:IsValid()) and runeItem or nil
                    table.insert(resolved, {
                        itemData = validItem,
                        itemName = validItem and SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(validItem)) or key,
                        runeType = key,
                        displayName = EquipmentRunes.FormatRuneDisplayName(validItem and SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(validItem)) or key),
                        count = cnt
                    })
                end
            end
        end
        if #resolved > 0 then return ApplyScalingToRuneCostList(resolved, pawn, entry) end
    end

    -- Priority 2: Pre-resolved costItems from native spells or registered custom spells
    if entry.costItems and #entry.costItems > 0 then
        local validCosts = {}
        for _, cost in ipairs(entry.costItems) do
            if cost.itemData and cost.itemData:IsValid() then
                local cnt = math.max(0, math.floor((tonumber(cost.count) or 1) + 0.5))
                if cnt > 0 then
                    local iName = cost.itemName or SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(cost.itemData))
                    table.insert(validCosts, {
                        itemData = cost.itemData,
                        itemName = iName,
                        runeType = cost.runeType,
                        displayName = EquipmentRunes.FormatRuneDisplayName(cost.runeType or iName),
                        count = cnt
                    })
                end
            end
        end
        if #validCosts > 0 then return ApplyScalingToRuneCostList(validCosts, pawn, entry) end
    end

    -- Priority 3: Lazy lookup for single custom spell explicit runeCost / runeCount
    if entry.runeCost and entry.runeCost ~= "" then
        local cnt = math.max(0, math.floor((tonumber(entry.runeCount) or 1) + 0.5))
        if cnt <= 0 then return {} end
        local key = tostring(entry.runeCost):lower()
        local runeItem = state and state.RuneItemDataCache and state.RuneItemDataCache[key] or nil
        if (not runeItem or not runeItem:IsValid()) and state then
            EquipmentRunes.DiscoverRuneItemAssets(state)
            runeItem = state.RuneItemDataCache and state.RuneItemDataCache[key] or nil
        end
        local validItem = (runeItem and runeItem:IsValid()) and runeItem or nil
        return ApplyScalingToRuneCostList({
            {
                itemData = validItem,
                itemName = validItem and SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(validItem)) or key,
                runeType = key,
                displayName = EquipmentRunes.FormatRuneDisplayName(validItem and SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(validItem)) or key),
                count = cnt
            }
        }, pawn, entry)
    end

    local catLower = (entry.categoryTag or ""):lower():gsub("_wand$", ""):gsub("_hold$", "")
    local runeItem = state and state.RuneItemDataCache and state.RuneItemDataCache[catLower] or nil
    if (not runeItem or not runeItem:IsValid()) and state then
        EquipmentRunes.DiscoverRuneItemAssets(state)
        runeItem = state.RuneItemDataCache and state.RuneItemDataCache[catLower] or nil
    end

    if runeItem and runeItem:IsValid() then
        local iName = SpellScanner.ExtractShortObjectName(SpellScanner.SafeGetName(runeItem))
        return ApplyScalingToRuneCostList({
            {
                itemData = runeItem,
                itemName = iName,
                runeType = catLower,
                displayName = EquipmentRunes.FormatRuneDisplayName(catLower ~= "" and catLower or iName),
                count = 1
            }
        }, pawn, entry)
    end

    return {}
end

function EquipmentRunes.HasSufficientRunesForSpellEntry(config, state, pawn, entry, debugLogFn)
    if not config or not config.ConsumeRunesOnSwappedCasts or not pawn or not pawn:IsValid() or not entry then
        return true, nil
    end

    local costs = EquipmentRunes.ResolveSpellRuneCosts(state, entry, pawn)
    if #costs == 0 then
        return true, nil
    end

    local requiredList = {}
    local missingList = {}
    local sufficient = true

    for _, cost in ipairs(costs) do
        local avail = nil
        if cost.itemData and cost.itemData:IsValid() then
            avail = EquipmentRunes.GetItemCountFromInventory(pawn, cost.itemData)
        else
            -- Explicit rune type could not be matched to any loaded rune asset -> player has 0
            avail = 0
        end

        local itemEntry = {
            itemData = cost.itemData,
            itemName = cost.itemName,
            runeType = cost.runeType,
            displayName = cost.displayName or EquipmentRunes.FormatRuneDisplayName(cost.runeType or cost.itemName),
            count = cost.count,
            available = avail or 0
        }
        table.insert(requiredList, itemEntry)

        if avail ~= nil and avail < cost.count then
            sufficient = false
            table.insert(missingList, itemEntry)
        end
    end

    if not sufficient then
        local reqParts = {}
        for _, r in ipairs(requiredList) do
            table.insert(reqParts, string.format("%dx %s", r.count, r.displayName))
        end
        local reqText = table.concat(reqParts, ", ")
        if debugLogFn then
            local firstMissing = missingList[1]
            if firstMissing then
                debugLogFn(string.format("Insufficient runes for [%s]: need %s x%d, have %d (requires: %s)",
                    tostring(entry.shortName), tostring(firstMissing.itemName), firstMissing.count, firstMissing.available, reqText))
            else
                debugLogFn(string.format("Insufficient runes for [%s]: requires %s",
                    tostring(entry.shortName), reqText))
            end
        end
        return false, {
            spellName = tostring(entry.shortName or "Spell"),
            required = requiredList,
            missing = missingList,
            requiredText = reqText
        }
    end

    return true, nil
end

function EquipmentRunes.ConsumeRunesForSpellEntry(config, state, pawn, entry, debugLogFn)
    if not config.ConsumeRunesOnSwappedCasts or not pawn or not pawn:IsValid() or not entry then
        return true
    end

    local costs = EquipmentRunes.ResolveSpellRuneCosts(state, entry, pawn)
    for _, cost in ipairs(costs) do
        if (cost.count or 0) > 0 and cost.itemData and cost.itemData:IsValid() then
            local ok = EquipmentRunes.ConsumeItemsFromInventory(pawn, cost.itemData, cost.count)
            if debugLogFn then
                debugLogFn(string.format("Rune/Cost consume [%s]: %s x%d -> %s",
                    tostring(entry.shortName), tostring(cost.itemName), cost.count, tostring(ok)))
            end
        end
    end
    return true
end


local function HandleEquipmentOrRuneChange(pawn, combatMagic, state, debugLogFn, label)
    if state and state.Enabled == false then return end
    if not IsValidUObj(pawn) or not state then return end

    local cm = combatMagic
    if not IsValidUObj(cm) then
        pcall(function() cm = pawn.PlayerCombatMagicComponent end)
    end

    local prevElem = state.LastKnownEquippedElement
    local prevMagic = state.HasMagicWeaponEquipped
    local newElem = EquipmentRunes.DetectEquippedCategory(pawn, cm, state, debugLogFn or function() end)
    local changed = (prevElem ~= newElem) or (prevMagic ~= state.HasMagicWeaponEquipped)

    -- Only interrupt an active combo if the equipped weapon/element actually changed (not when rune count merely decrements on cast).
    if changed then
        state.ActiveMacro = nil
        state.StageIndex = 1
        state.StepInStage = 1
        state.PendingAnchorReturn = false
        state.StepInFlight = false
        state.InFlightSpellObj = nil
        state.SpecialPostPauseUntil = 0
        state.AnimPadUntil = 0
        state._LastTriggeredSpellPtr = nil
        state.LastObservedChainedSpell = nil
        pcall(function()
            local cs = require("custom_spells")
            if cs and cs.StopForcedMontage then cs.StopForcedMontage(state, pawn) end
        end)
        if IsValidUObj(cm) then
            pcall(function() cm.LastChainedAbility = nil end)
            pcall(function() cm.LastChainedSpell = nil end)
        end
        if debugLogFn and label then
            debugLogFn("Hook fired [" .. label .. "] -> Synced equipped element [" .. tostring(prevElem) .. " -> " .. tostring(newElem) .. "]")
        end
    end
end

local function OnEquipmentChangedCallback(selfParam, state, combatMagic, debugLogFn, label)
    if state and state.Enabled == false then return end
    local selfObj = selfParam
    pcall(function()
        if selfParam and type(selfParam) == "userdata" and selfParam.get then
            local unwrapped = selfParam:get()
            if unwrapped ~= nil then selfObj = unwrapped end
        end
    end)
    if not IsValidUObj(selfObj) then return end

    local pawn = nil
    pcall(function()
        local cmCheck = selfObj.PlayerCombatMagicComponent
        if IsValidUObj(cmCheck) then pawn = selfObj end
    end)
    if not IsValidUObj(pawn) then
        pcall(function()
            if selfObj.GetOwner then
                local owner = selfObj:GetOwner()
                if IsValidUObj(owner) then pawn = owner end
            end
        end)
    end
    if not IsValidUObj(pawn) then
        pcall(function()
            local p = selfObj.Pawn
            if IsValidUObj(p) then pawn = p end
        end)
    end
    if IsValidUObj(pawn) then
        HandleEquipmentOrRuneChange(pawn, combatMagic, state, debugLogFn, label)
    end
end

function EquipmentRunes.EnsureEquipmentDelegates(pawn, combatMagic, state, debugLogFn)
    -- Intentionally no-op: binding raw Lua closures via MulticastDelegate:Add() in UE4SS causes
    -- "[Lua::Registry::get_function_ref] Ref was not function" and map-load instability.
    -- Equipment & rune swaps are already tracked safely via RegisterHook in InstallEquipmentSwapHooks.
    return
end

local function _UnusedEnsureEquipmentDelegatesLegacy(pawn, combatMagic, state, debugLogFn)
    if not IsValidUObj(pawn) or not state then return end

    pcall(function()
        local eqComp = nil
        if pawn.GetPlayerEquipmentComponent then
            eqComp = pawn:GetPlayerEquipmentComponent()
        end
        if not IsValidUObj(eqComp) then eqComp = pawn.PlayerEquipmentComponent end
        if IsValidUObj(eqComp) and state._BoundEquipCompPtr ~= tostring(eqComp) then
            state._BoundEquipCompPtr = tostring(eqComp)
            if eqComp.BP_OnHeldEquipmentChanged and eqComp.BP_OnHeldEquipmentChanged.Add then
                eqComp.BP_OnHeldEquipmentChanged:Add(function()
                    local ownerPawn = nil
                    pcall(function() ownerPawn = eqComp:GetOwner() end)
                    HandleEquipmentOrRuneChange(ownerPawn or pawn, combatMagic, state, debugLogFn, "BP_OnHeldEquipmentChanged")
                end)
            end
        end
    end)

    pcall(function()
        local loadout = ResolveLoadoutComponent(pawn)
        if IsValidUObj(loadout) and state._BoundLoadoutCompPtr ~= tostring(loadout) then
            state._BoundLoadoutCompPtr = tostring(loadout)
            if loadout.OnMagicAmmo1Changed and loadout.OnMagicAmmo1Changed.Add then
                loadout.OnMagicAmmo1Changed:Add(function()
                    HandleEquipmentOrRuneChange(pawn, combatMagic, state, debugLogFn, "OnMagicAmmo1Changed")
                end)
            end
            if loadout.OnHeldRightItemChanged and loadout.OnHeldRightItemChanged.Add then
                loadout.OnHeldRightItemChanged:Add(function()
                    HandleEquipmentOrRuneChange(pawn, combatMagic, state, debugLogFn, "OnHeldRightItemChanged")
                end)
            end
            if loadout.OnHeldLeftItemChanged and loadout.OnHeldLeftItemChanged.Add then
                loadout.OnHeldLeftItemChanged:Add(function()
                    HandleEquipmentOrRuneChange(pawn, combatMagic, state, debugLogFn, "OnHeldLeftItemChanged")
                end)
            end
        end
    end)
end

function EquipmentRunes.InstallEquipmentSwapHooks(state, combatMagic, logFn, debugLogFn)
    if state._InstalledEquipmentHooks then return end
    state._InstalledEquipmentHooks = true

    -- Hook real change events only (never pure getters like GetHeldEquipmentDataRight!)
    local hookTargets = {
        "/Script/Dominion.DominionPlayerCharacter:OnMagicAmmoItemChanged",
        "/Script/Dominion.DominionPlayerCharacter:OnHeldRightItemChanged",
        "/Script/Dominion.DominionPlayerCharacter:OnHeldLeftItemChanged",
        "/Script/Dominion.PlayerEquipmentComponent:OnRep_HeldEquipmentActorRight",
        "/Script/Dominion.PlayerEquipmentComponent:OnRep_HeldEquipmentActorLeft"
    }

    for _, fnPath in ipairs(hookTargets) do
        local okReg, errReg = pcall(function()
            RegisterHook(fnPath, function(selfObj)
                pcall(OnEquipmentChangedCallback, selfObj, state, combatMagic, debugLogFn, fnPath)
            end)
        end)
        if logFn then
            logFn("RegisterHook [" .. fnPath .. "] -> " .. tostring(okReg) .. (errReg and (" (" .. tostring(errReg) .. ")") or ""))
        end
    end
end

return EquipmentRunes
