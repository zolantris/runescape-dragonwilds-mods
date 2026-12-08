# Repository Engineering & Code Instructions

This monorepo contains modular **UE4SS** Lua mods for *RuneScape: Dragonwilds* (such as `arcane-wilds/` and `ultra-wide-menu-alignment/`), managed via the root `.\mod.ps1` CLI.

## Mandatory Lua Testing Requirements

1. **Tests Required for All New Features & Fixes**
   - Every new Lua feature, behavior change, config option, schema field, or bug fix **must** include offline Lua unit or regression tests under `<mod>/tests/` and be registered in `<mod>/tests/run_tests.lua`.
   - Every bug fix **must** include a regression test that reproduces the original failure mode and verifies the fix prevents recurrence.
   - Structure new Lua logic into testable, modular functions so core rules, parsers, state transitions, and UE4SS patching logic can be exercised offline under standalone Lua 5.4 without launching the game.

2. **All Tests Must Pass Before Finishing**
   - Before finishing any code or config change, run the mod test suite and confirm **zero failures**:
     ```powershell
     .\mod.ps1 test arcane-wilds
     ```
   - When modifying JSON configs (`custom_spells.json`, `combo_rules.json`, `combo_rules_examples.json`) or schemas under `schemas/`, update the corresponding Draft-07 JSON Schema and verify validation passes.
   - Never delete, skip, or weaken existing assertions just to make a test pass.

3. **Test Quality Standards**
   - **Behavior over implementation**: Test observable outputs, state transitions, and side effects rather than private implementation trivia.
   - **Cover edge cases and error paths**: Include invalid input, malformed JSON, `false` vs `nil` handling, boundary/clamp limits, toggle reversibility (enable + restore), and fallback behavior—not only the happy path.
   - **Meaningful assertions**: Assert specific values and post-conditions using `test_harness.lua` helpers (`AssertEq`, `AssertNear`, `AssertTrue`, `AssertFalse`, `AssertNil`, `AssertNotNil`, `AssertContains`). Avoid shallow "did not error" tests.
   - **Isolation & determinism**: Reset mock state (`Mock.Reset()`) and module caches (e.g. `SpellScanner.ClearSnapshots()`) at the start of each test, always clean up temporary files inside a `pcall`-guarded block, and avoid execution-order dependencies or real-time sleeps.
   - **Faithful mocks**: Use `ue4ss_mock.lua` to stub UE4SS/UE5 objects cleanly; never mock the module under test.

4. **Lua Code Coverage**
   - Line coverage is collected automatically on every test run via `arcane-wilds/tests/coverage.lua` (zero-dependency Lua 5.4 `debug.sethook` coverage).
   - **Coverage Targets**: Strive for **95%+** line coverage across all Lua modules, with a **hard minimum limit of 90%** total line coverage (`-MinCoverage 90`).
   - For any Lua file you add or modify, run with missed-line details and inspect coverage on your changed code:
     ```powershell
     .\mod.ps1 test arcane-wilds -CoverageDetails -MinCoverage 90
     ```
   - Ensure new features and modified branches are covered by tests and do not regress coverage on touched modules.
   - Standard LCOV output is supported via `-LcovPath <path>` (e.g. `arcane-wilds/tests/coverage.lcov`, gitignored) and floor enforcement via `-MinCoverage <percent>`.

## Mandatory JS / Editor Testing & Coverage Requirements

1. **Tests Required for All JS / Editor Changes**
   - Every new feature, rendering change, state transition, or bug fix in the Spell Studio web editor (`arcane-wilds/ue4ss/Mods/ArcaneWilds/editor/js/`) **must** include Vitest rendering/unit tests under `arcane-wilds/tests/editor/*.test.js` (running in `happy-dom`).
   - Before finishing any JS or editor change, run the Vitest suite with coverage and confirm **zero failures**:
     ```powershell
     npm run test:coverage
     ```

2. **Coverage Targets (All Test Types: Lua & JS)**
   - **Hard minimum of 90% coverage (global and per-file)** across all test types (Lua `--min-coverage 90 --min-file-coverage 90`, and JS `perFile: true` with `lines`, `functions`, `statements`, and `branches` at `90` in `vitest.config.js`).
   - **Target 95%+ coverage**: Always aim for **95%+** coverage on every new and modified file so the suite stays comfortably above the 90% floor rather than hovering at the limit.

## Crash Prevention & Defensive UE4SS Lua Rules

Mods must **never** risk crashing the game. Treat every UE4SS `UObject`, hook parameter, nested property, and external/config value as potentially `nil`, undefined, or stale/GC'd:

1. **Never Access Undefined, `nil`, or Invalid Values Blindly**
   - Always check `val ~= nil` (and `IsValidUObject(obj)` for any UE4SS `UObject`) before indexing properties, chaining lookups (`a.b.c`), or calling methods (`obj:Fn()`).
   - Wrap UE4SS `UProperty` reads/writes, `UFunction` calls, and `FindFirstOf`/`FindAllOf`/`StaticFindObject` lookups in `pcall`.
   - **Warn if expected, then bail out safely**: When a value is expected to be present (e.g., player pawn, controller, component, spell/data asset, hook context, or required config field) and is `nil`, undefined, or invalid, log a clear warning (rate-limited if inside a tick/loop) and return early—never attempt to dereference it or pass it onward.

2. **Re-Validate Cached & Deferred `UObject`s Before Native Calls**
   - Any `UObject` stored across ticks or passed into `ExecuteInGameThread` / `ExecuteWithDelay` can be garbage-collected before use.
   - Always re-verify `IsValidUObject(obj)` immediately before passing any `UObject` as an argument to native UE5 `UFunction`s (e.g., `ApplyRadialDamage`, `ApplyGameplayEffect`, `SetAttacksDisabled`, `SetMovementDisabled`), because `pcall` cannot catch a native C++ access violation caused by a dangling `UObject*`.

3. **Thread Safety & Hook/Callback Guards**
   - **Never** read/write `UObject` properties or call `UFunction`s synchronously inside `NotifyOnNewObject`, `RegisterKeyBind`, `LoopAsync`, or `ExecuteWithDelay`—defer all UE5 object work to `ExecuteInGameThread`.
   - Wrap the body of every `RegisterHook`, `NotifyOnNewObject`, and `ExecuteInGameThread` callback in `pcall` so unhandled Lua errors never escape into UE4SS C++ hooks.
   - Avoid mutating shared UE5 assets (`UAnimMontage.RateScale`, root-motion flags, `UNiagaraSystem` / `UNiagaraEffectType` scalability structs) while they may be actively evaluated on parallel Anim/Niagara threads.

## Performance & Stutter Prevention Rules

UE4SS Lua runs directly on the Unreal **Game Thread** whenever inside `ExecuteInGameThread` or hooks. Every millisecond spent in Lua stalls frame rendering and causes visible hitching/stuttering:

1. **Never Call `FindAllOf` or `FindFirstOf` in High-Frequency Ticks or Per-Strike Loops**
   - `FindAllOf` scans the entire `GUObjectArray` and is one of the primary causes of Game Thread hitches.
   - Cache stable singletons (such as `DominionPlayerController`, `PlayerController`, `UWorld`, and resolved `UDataAsset`/`UNiagaraSystem` objects) and re-validate with `IsValidUObject(obj)` instead of calling `FindFirstOf` every tick.
   - For multi-hit/barrage abilities (e.g., `chainstrike`), cache discovered nearby actors (`FindAllOf("DominionAICharacter")`) with a short TTL (e.g., `0.5s`) and refresh live positions on the cached valid actors rather than rescanning `GUObjectArray` on every strike.
   - Throttle periodic world/player scans (`FindAllOf("DominionPlayerCharacter")`, `SpellScanner.ScanAndPatchSpells`) to long intervals (`5s–15s+`) once initial world discovery succeeds.

2. **Avoid Synchronous Disk I/O & Redundant Re-Parsing on the Game Thread**
   - Never read/parse config or JSON files every frame or sub-second (`< 1.5s`) on the Game Thread.
   - Skip rebuilding registries or re-parsing JSON/combo rules when the underlying file contents or discovered spell summary have not changed.

3. **Cap Concurrent Spawned VFX & Avoid Redundant Asset Mutations**
   - When spawning Niagara systems repeatedly (barrages, rapid casts), cap concurrent active VFX components (e.g., deactivate/destroy the oldest beyond 4) so uncapped particle emitters do not stack and tank GPU/CPU frame times.
   - Apply one-time asset-level setup once per asset/barrage rather than on every spawned instance.

4. **Never Latch Temporary Movement/Speed States as Permanent Baselines**
   - When guarding `CharacterMovement.MaxWalkSpeed` or `MovementSpeedMultiplier` against cast slowdowns, always track the **lowest** normal walking speed (never overwriting the baseline with higher sprint or buff speeds, and capping `MovementSpeedMultiplier` baseline at `1.0`) so ending a cast never locks the player into an unrealistically fast walk/run animation.

## Repository Conventions

- Use `.\mod.ps1` for testing, building, deploying, and releasing mods (`.\mod.ps1 help` for all commands).
- **Web GUI / Spell Studio Sync**: Whenever you add, rename, or modify any JSON schema field (`schemas/*.schema.json`), spell property, cue property, combo rule field, or quick-cast option in `arcane-wilds`, you **must** also update the Spell Studio web GUI (`arcane-wilds/ue4ss/Mods/ArcaneWilds/editor/`) in the same change so the editor stays in sync with the schema and runtime.
- Keep mods strictly offline-testable under Lua 5.4 with zero external LuaRocks dependencies so both Windows (`winget install DEVCOM.Lua`) and GitHub Actions CI run identically.
- **Standard Mod README Structure**: Every mod's `<mod>/README.md` must follow the same structure as `arcane-wilds/README.md`:
  1. An H1 heading in the format `# <Display Name> (\`<ModName>\` vX.Y.Z)` so `build-mod.ps1`, `update-changelog.ps1`, and `export-nexus-description.ps1` can automatically sync the version.
  2. A short summary paragraph.
  3. The community & support links immediately below the intro paragraph:
     ```markdown
     * **Discord:** [Join our Discord](https://discord.gg/QwktYjdbtx)
     * **Support:** [Support on Ko-fi](https://ko-fi.com/zolantris)
     ```
  4. A `---` divider before the main sections (used by `export-nexus-description.ps1` to place the Nexus Mods GitHub repo banner).
  5. Feature overview & configuration details (config files, Mod Menu support, hot-reload/hotkeys if applicable).
  6. `## Requirements & Compatibility` listing required/optional dependencies for the mod to work (e.g., **UE4SS** required + tested version, **Mod Menu** optional if `modmenu.json` is present, tested **Game Version**, and any companion `.pak` or third-party mod requirements).
  7. `## Installation` (with **Vortex (Recommended)** and **Manual Installation** steps, plus **Multiplayer** notes if applicable).
  8. `## Development, Building & Testing` with `.\mod.ps1` commands (`test`, `build`, `build-deploy`).
  9. `## Changelog` containing `<!-- CHANGELOG:START -->` and `<!-- CHANGELOG:END -->` markers for `update-changelog.ps1`.
- Consult `.agents/rules/lua-testing.md` for detailed Lua test harness, mock, schema, and coverage conventions.
- Consult `.agents/rules/debugging.md` when inspecting crashes, runtime errors, or `UE4SS.log`.
