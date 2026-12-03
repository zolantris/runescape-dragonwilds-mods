# Mod Spell Damage Scaling — Architecture & Specification

## Goals & Requirements

1. **Consistent Scaling Across All Mod Casts**: Spells triggered by ArcaneWilds — including **hold-to-auto-attack**, **combo chains**, **quick-cast**, and **custom spell timelines** — must scale with the player's equipped staff/wand, gear power level (when weaponless), Magic skill level, and combat/elemental attributes.
2. **Weapon-Agnostic Casting**: Players must be able to cast any spell (e.g. via Quick-Cast or Combos) without requiring a specific weapon equipped, falling back to Equipment Power Level scaling when unarmed.
3. **Zero Double-Scaling on Vanilla Attacks**: Vanilla game attacks (LMB basic attacks, secondary attacks, and special attacks) already run Dragonwilds's native scaling pipeline. ArcaneWilds must **never** leave `USpellModule_Damage.DamageAmount` mutated when a vanilla attack fires.
4. **No UObject Cloning Crashes**: Never shallow-clone `UDominionSpellData` via `StaticConstructObject`.

---

## Engine Constraints (Verified via `Dominion.hpp` & In-Game Testing)

| Finding | Impact |
| :--- | :--- |
| `TriggerModularAbilityForPlayer(pawn, spellData)` bypasses Dragonwilds's weapon-attack scaling pipeline. | Without scaling `USpellModule_Damage.DamageAmount`, mod-triggered casts hit for raw unscaled base damage (as if attacking with no gear). |
| `USpellModule_Damage.DamageAmount` is read **lazily at hit time** (via `UDominionSpellModule_Runtime::StaticData`), not copied at cast/spawn time. | Synchronous apply → trigger → immediate restore does **not** work; projectiles and delayed AoEs read the restored baseline on impact. |
| `USpellModule_DamageRuntime` executes damage in pure C++ and exposes **no** hookable `ApplyDamage` `UFunction` (only `OnRep_DamageInfo`). | Lua `RegisterHook` cannot intercept damage calculation directly on `USpellModule_DamageRuntime`. |
| Shallow-cloning `UDominionSpellData` with `StaticConstructObject(..., Template)` leaves invalid internal C++ subobject pointers. | Causes `0xC0000005` (`0xFFFFFFFFFFFFFFFF`) access violations, animation lockouts, and rejected casts. **Do not clone `UDominionSpellData`.** |
| `/Script/Dominion.DamageModifierWeaponTypeStaff` is an **additive modifier** around `0.0` (e.g. `0.25` = `+25%` → `1.25x`), whereas `*MultiplierAttribute` classes are multiplicative around `1.0`. | Passing `staffAttr` into `NormalizeMultiplier` turned `+0.25` into a `0.25x` penalty (-75% damage). It must use `NormalizeAdditiveModifier` (`1.0 + n`). |

---

## Architecture

ArcaneWilds isolates mod-triggered spell scaling from vanilla game attacks using a **3-layer guard** with zero UObject cloning:

```text
ArcaneWilds Cast Path                        Vanilla Game Cast Path (Basic / Secondary / Special)
─────────────────────                        ──────────────────────────────────────────────────
1. ComputeDamageMultiplier()                 1. Player clicks LMB / Secondary / Special
2. ApplySpellDamageMultiplier(spObj, mult)   2. UPlayerMagicComponent::Multicast_SendPayloadForSpellCasting fires
   (snapshots original DamageAmount once)    3. Hook sees State._InModSpellTrigger == false
3. State._InModSpellTrigger = true           4. Immediately calls SpellScanner.RestoreAllSpellDamage()
4. TriggerModularAbilityForPlayer(pawn, sp)  5. Vanilla cast resolves with untouched baseline DamageAmount
   └─ Hook sees _InModSpellTrigger == true
      → keeps scaled DamageAmount
5. State._InModSpellTrigger = false
6. RecordModSpellActor(state, combatMagic)
```

### Layer 1 — Mod Cast Bracket (`_InModSpellTrigger`)
* Every mod trigger site (`CombatEngine.TriggerSpellEntryForPlayer`, `TimelineRunner` `spell` cues, and `TimelineRunner` `custom_spell` base triggers) brackets `TriggerModularAbilityForPlayer` with `state._InModSpellTrigger = true` / `false` (guaranteed to reset even on error via `pcall`).
* `SpellScanner.ApplySpellDamageMultiplier` snapshots each `USpellModule_Damage`'s original `DamageAmount` once in `_DamageSnapshots` and computes `origAmt * mult` so repeated casts never compound.

### Layer 2 — Vanilla Cast Hook (`Multicast_SendPayloadForSpellCasting`)
* `CombatEngine.InstallVanillaCastDamageGuardHook(state, debugLogFn)` registers a UE4SS hook on:
  `/Script/Dominion.PlayerMagicComponent:Multicast_SendPayloadForSpellCasting`
* Because **all** vanilla magic attacks (basic, secondary, and special) route through `UPlayerMagicComponent`, any invocation where `state._InModSpellTrigger` is `false` immediately calls `SpellScanner.RestoreAllSpellDamage()`, restoring every modified `USpellModule_Damage.DamageAmount` back to its snapshotted vanilla baseline before vanilla damage resolves.

### Layer 3 — Belt-and-Suspenders Tick Guard (`TickSpellDamageRestoreGuard`)
* After each mod cast, `CombatEngine.RecordModSpellActor(state, combatMagic, now)` records `combatMagic.CurrentSpellActor` (by `GetAddress()`) in `state._ModSpellActors` (pruned after 30s) and stamps `state._LastModScaledCastTime`.
* Every tick in `main.lua`, `CombatEngine.TickSpellDamageRestoreGuard` checks:
  1. **Non-mod actor check**: If `combatMagic.CurrentSpellActor` is valid and **not** in `state._ModSpellActors`, immediately calls `SpellScanner.RestoreAllSpellDamage()` (`"vanilla-actor"`).
  2. **Idle grace window**: Once no macro, step, timeline, or `CurrentSpellActor` is active and **2.5s** have elapsed since `_LastModScaledCastTime` (allowing in-flight projectiles/AoEs to land), calls `SpellScanner.RestoreAllSpellDamage()` (`"idle-grace"`).

### Internal Lua Damage (`hit` Cues & Impact AoE)
* Custom spell `hit` cues (`timeline_runner.lua`) and `impactDamageMin/Max` (`custom_spells.lua`) apply damage directly via `GameplayStatics:ApplyDamage` and never touch `USpellModule_Damage`. They always scale directly with `ProgressionScaling.ComputeDamageMultiplier`.

---

## Key Files

* `Scripts/progression_scaling.lua` — `ComputeDamageMultiplier`, `NormalizeMultiplier`, `NormalizeAdditiveModifier` (`DamageModifierWeaponTypeStaff`).
* `Scripts/spell_scanner.lua` — `ApplySpellDamageMultiplier`, `RestoreAllSpellDamage`, `HasModifiedSpellDamage` (baseline snapshotting).
* `Scripts/combat_engine.lua` — `InstallVanillaCastDamageGuardHook`, `RecordModSpellActor`, `IsModSpellActor`, `TickSpellDamageRestoreGuard`, `TriggerSpellEntryForPlayer`.
* `Scripts/timeline_runner.lua` — Mod trigger brackets on `spell` and `custom_spell` cues.
* `Scripts/main.lua` — Hook installation and per-tick `TickSpellDamageRestoreGuard` execution.

---

## Invariants & Regression Tests

All invariants are verified offline under Lua 5.4 in `tests/test_combat_and_progression_coverage.lua`:

1. `ApplySpellDamageMultiplier` snapshots original `DamageAmount` once and never compounds across repeated casts.
2. `DamageModifierWeaponTypeStaff` is treated as additive (`+0.25 -> 1.25x`, `0.0 -> 1.0x`, `-0.10 -> 0.90x`, out-of-range -> `1.0x`).
3. `Multicast_SendPayloadForSpellCasting` does **not** restore during `_InModSpellTrigger == true`, and **immediately** restores to baseline when `_InModSpellTrigger == false`.
4. `TickSpellDamageRestoreGuard` immediately restores on any non-mod `CurrentSpellActor` (`"vanilla-actor"`) and after 2.5s idle (`"idle-grace"`), while preserving scaling during active mod casts and projectile flight.
