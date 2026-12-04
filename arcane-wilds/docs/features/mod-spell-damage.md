# Mod Spell Damage Scaling — Architecture & Specification

## Goals & Requirements

1. **Consistent Scaling Across All Mod Casts**: Spells triggered by ArcaneWilds — including **hold-to-auto-attack**, **combo chains**, **quick-cast**, and **custom spell timelines** — must scale with the player's equipped staff/wand, gear power level (when weaponless), Magic skill level, and combat/elemental attributes.
2. **Weapon-Agnostic Casting**: Players must be able to cast any spell (e.g. via Quick-Cast or Combos) without requiring a specific weapon equipped, falling back to Equipment Power Level scaling when unarmed.
3. **Zero Shared Asset Mutation & Multiplayer Safety**: Never mutate shared static `UDominionSpellData` assets (`DA_Spell_*:SpellModule_Damage_0`). Vanilla game attacks (LMB basic attacks, secondary attacks, and special attacks) and remote co-op players must **never** see modified damage values.
4. **Staff & Wand Base Damage Parity**: Staff and Wand auto-casts default to equal base multiplier (`WandDamageMultiplier = 1.0`); cast speed and spell kit differentiate them.
5. **No UObject Cloning Crashes**: Never shallow-clone `UDominionSpellData` via `StaticConstructObject`.

---

## Engine Constraints (Verified via `UHTHeaderDump` & Live View / In-Game Testing)

| Finding | Impact |
| :--- | :--- |
| `TriggerModularAbilityForPlayer(pawn, spellData)` bypasses Dragonwilds's `PA_MagicAttack_Primary_C` / `FPlayerActionInstance` scaling pipeline. | Even when attaching the real equipped `UHeldEquipmentItem` to `ADominionSpellActor.SpellCastingEquipment` at `NewObject` time (verified via live probe), `TriggerModularAbilityForPlayer` still hits for raw unscaled base damage (`~18` vs vanilla LMB `78`). |
| Every spawned `ADominionSpellActor` duplicates its static `USpellModule_Damage` into a **private per-cast subobject** (`DominionSpellActor_xxx.SpellModule_Damage_xxx`). | Scaling **only** the spawned mod `ADominionSpellActor`'s private `USpellModule_Damage` subobject scales combos, quick-casts, and native AOE spells with **zero** mutation of the shared `DA_Spell_*` asset and **zero** vanilla/multiplayer conflict. |
| Native staves/wands (e.g. `ITEM_Staff_Splitbark`) set `Tier = 0`, `PowerLevel = 5`, and bake their full tier multiplier directly into `DamageMultiplier` (`5.4`). | Applying a `basePowerLevel` fallback on top of `DamageMultiplier = 5.4` diluted Splitbark to `4.73x`. `ProgressionScaling` now uses `DamageMultiplier + AdditionalDamageMultiplier` directly when `DamageMultiplier > 1.0`, matching vanilla `5.4x` 1-to-1. |
| `USpellModule_DamageRuntime` executes damage in pure C++ and exposes **no** hookable `ApplyDamage` `UFunction` (only `OnRep_DamageInfo`). | Lua `RegisterHook` cannot intercept damage calculation directly on `USpellModule_DamageRuntime`. |
| Shallow-cloning `UDominionSpellData` with `StaticConstructObject(..., Template)` leaves invalid internal C++ subobject pointers. | Causes `0xC0000005` access violations. **Do not clone `UDominionSpellData`.** |
| `/Script/Dominion.DamageModifierWeaponTypeStaff` is an **additive modifier** around `0.0` (e.g. `0.25` = `+25%` → `1.25x`), whereas `*MultiplierAttribute` classes are multiplicative around `1.0`. | Must use `NormalizeAdditiveModifier` (`1.0 + n`). |

---

## Architecture

ArcaneWilds isolates mod-triggered spell scaling from vanilla attacks and other players using **per-actor `USpellModule_Damage` scaling** (`spell_damage_scaler.lua`):

```text
ArcaneWilds Cast Path                           Vanilla Game Cast Path (Local or Remote Player)
─────────────────────                           ───────────────────────────────────────────────
1. ComputeDamageMultiplier(dmgScale="staff")    1. Player clicks LMB / Secondary / Special
2. SpellDamageScaler.QueueModCast(pawn, sp, m)  2. Engine spawns ADominionSpellActor + private
   (shared DA_Spell_* is NEVER mutated)            USpellModule_Damage subobject
3. TriggerModularAbilityForPlayer(pawn, sp)     3. NotifyOnNewObject checks Outer (ADominionSpellActor)
4. Engine spawns ADominionSpellActor + private     └─ Not matched to a pending mod cast / different Owner
   DominionSpellActor_xxx.SpellModule_Damage       └─ Untouched -> resolves with native vanilla scaling
5. NotifyOnNewObject("/Script/Dominion.SpellModule_Damage")
   └─ Outer == mod ADominionSpellActor (Owner matches pawn)
   └─ Scales ONLY this private subobject's DamageAmount
      (defers to next Game Thread tick if DamageAmount == 0
       while DuplicateObject finishes copying)
```

### Multi-Module & AOE Spells
* When a pending mod cast claims an `ADominionSpellActor` (`claimedActorKey`), **every** `USpellModule_Damage` (and subclass `USpellModule_WandDamage` / `USpellModule_DamageByEquipment`) subobject spawned under that same `ADominionSpellActor` is scaled — covering direct hits and native AOE damage modules alike.
* Pure-Lua custom spell `hit` cues (`timeline_runner.lua`) and `impactDamageMin/Max` (`custom_spells.lua`) apply damage directly and scale with `ProgressionScaling.ComputeDamageMultiplier`.

---

## Key Files

* `Scripts/spell_damage_scaler.lua` — Per-actor `USpellModule_Damage` scaling (`QueueModCast`, `InstallHooks`, `OnNewSpellDamageModule`, `ProcessPending`, `ClearState`).
* `Scripts/progression_scaling.lua` — `ComputeDamageMultiplier` (direct `DamageMultiplier` for native staves/wands, `WandDamageMultiplier = 1.0` parity, `EquipmentPowerLevel` fallback when unarmed, `MaxScaledDamageMultiplier = 15.0`).
* `Scripts/combat_engine.lua` — Queues per-actor scaling before `TriggerModularAbilityForPlayer`.
* `Scripts/timeline_runner.lua` — Queues per-actor scaling on timeline `spell` and `custom_spell` cues.
* `Scripts/main.lua` — Installs `SpellDamageScaler` hooks and runs `ProcessPending` each tick.

---

## Invariants & Regression Tests

Verified offline under Lua 5.4 in `tests/test_spell_damage_scaler.lua` and `tests/test_combat_and_progression_coverage.lua`:

1. Shared static `DA_Spell_*:SpellModule_Damage_0` assets are **never** mutated.
2. Per-actor `DominionSpellActor_xxx.SpellModule_Damage_xxx` subobjects scale cleanly whether `DamageAmount` is populated at `NewObject` time or copied afterward (`ProcessPending` deferred pass).
3. Remote co-op players' vanilla casts spawning in the same time window are **never** scaled (`actor.Owner` mismatch guard).
4. Multi-module AOE spell actors scale every `USpellModule_Damage` subobject while ignoring `USpellModule_DamageTrigger`.
5. Native Tier-0 / PowerLevel-5 staves (`ITEM_Staff_Splitbark`: `DamageMultiplier = 5.4`) produce exact `5.4x` with no `0.875` dilution, and Wands default to `1.0x` parity with Staves.
