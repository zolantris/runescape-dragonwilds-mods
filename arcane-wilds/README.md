# Arcane Wilds (`ArcaneWilds` v1.4.2)

**Arcane Wilds** rips off the training wheels for *RuneScape: Dragonwilds*. Cast combat and **near-instant utility spells** on the move, unlock **Agility-scaled multi-jumps and air dashes**, bind **KB/M and controller Quick-Cast hotkeys** for both combat and utility magic, weave high-speed cross-element combos, and build your own custom spells in a live visual editor—all with **zero vanilla asset overrides**.

* **Discord:** [Join our Discord](https://discord.gg/QwktYjdbtx)
* **Support:** [Support on Ko-fi](https://ko-fi.com/zolantris)

---

## Core Features

### Move-While-Casting & Near-Instant Utility Magic
* **Freecast Combat Magic**: Removes movement locks and root-motion anchoring across Air, Fire, Water, Earth, and third-party modded combat spells (*HydraAncientMagicks*, *Conjurer*, *Ancient Staff*, etc.).
* **Fast Utility Spells (`0.1x–10.0x`)**: Move freely while casting utility magic (`USD_*`) and speed up casting globally in **Mod Menu** (`Esc > MODS > Arcane Wilds`) or **per-spell** in Arcane Wilds Studio—saving huge amounts of time across singleplayer and multiplayer.
  * *Hotbar Note*: Utility spells triggered via Quick-Cast or custom spell timelines must be placed somewhere on your hotbar or spell radial.
* **4th Air Finisher Freedom & Aim Fix**: Unlocks movement on the 4th Air combo hit and fixes vertical camera aim so sloped and elevated shots connect cleanly.

### Air Mobility (Agility-Scaled Multi-Jump & Air Surge)
* **Agility-Scaled Multi-Jump**: Jump multiple times in mid-air, starting from your base jump count and unlocking additional jumps as your **Agility** level increases.
* **Air Surge & Hold-to-Dash**: Perform forward mid-air dashes (`AirSurge`) with upward lift, or hold to sustain a high-speed air surge powered by stamina—with charges scaling automatically with your **Agility** level.
* **Fully Configurable**: Tune base/max jump counts, Agility levels per jump/charge, dash speed, upward boost, cooldown, and stamina drain live in Mod Menu or `config.txt`.

### Quick-Cast Hotkeys (Combat & Utility Spells)
* **Instant Casting for Combat & Utility Magic**: Cast any custom spell, native combat spell, inline combo chain, or utility spell (`USD_*`) with keyboard/mouse or controller—even without a magic weapon equipped.
* **Conflict-Free Input Suppression**: Holding your Quick-Cast modifier (`Block`, `Run`, `Secondary`, `Shift`, `Alt`, `Ctrl`, or `None`) suppresses overlapping vanilla hotbar and controller face-button actions until released.
* **Ability-Cancel Protection**: Prevents accidental Quick-Cast or combo presses from interrupting an in-flight spell, montage, or custom spell timeline (`PreventAbilityCanceling=true`).
* **11 Built-In Default Bindings** *(toggle or customize in Arcane Wilds Studio)*:
  * `Block + 1` / `GP_X` -> **Fire Blast** *(auto-upgrades to **Flames of Zamorak** at Magic 20+)*
  * `Block + 2` / `GP_Y` -> **Air Blast** *(auto-upgrades to **Storm of Armadyl** at Magic 77+)*
  * `Block + 3` / `GP_B` -> **Surge Directional** *(directional dodge)*
  * `Block + 4` / `GP_A` -> **Windstep** *(utility spell — requires Windstep on hotbar/radial)*
  * `Block + 5–8` / `D-Pad` -> **Personal Chest**, **Axtral Projection**, **Splinter**, **Rocksplosion**
  * `Secondary + 1–3` / `GP_X, Y, B` -> **Fire Blast**, **Elemental Cataclysm**, **Saradomin Strike**

### Stance-Gated Weighted Combos & Auto-Attack
* **Block / Modifier Combos**: Hold Block (`RMB` / `LT` / `LB`, rebindable) to weave weighted single-element, cross-element, Ancient Magicks, Conjurer, or custom-spell chains with per-stage speed multipliers—returning cleanly to your anchor rune when finished.
* **Hold-to-Auto-Attack**: Hold `LMB` or `RT` to chain casts continuously while idle—both inside Block combos and on standard attacks.
* **Rune-Accurate & Notify-Safe**: Deducts matching runes across equipped loadout and inventory on swapped/custom casts, boosts Wand spells on Staves (`1.35x`), and clamps multi-stage finishers so damage/projectile notifies never skip.

---

## Custom Spell Framework (`custom_spells.json`)

Create your own spells with chained animations, Niagara VFX, SFX, projectiles, directional routing, crowd control (**Stun**, **Root**, **Slow**, **Pushback/Pull**, **Knockup**), stamina costs, skill-level gating, and dynamic Staff/Wand/Magic damage scaling.

### Built-In Custom Spells
| Spell ID | Display Name | Req. Level | Rune Cost | Summary |
| :--- | :--- | :---: | :---: | :--- |
| `FlamesOfZamorak` | Flames of Zamorak | Magic 20 | 2× Fire | Powered by `DA_ZamorakStaff_Special` with speed scaling and finisher clamp. |
| `SaradominStrike` | Saradomin Strike | Magic 30 | 2× Air | Line-of-sight `chainstrike` lightning barrage scaling strike count with Magic level, prioritizing nearby enemies with stun and staff/Magic scaling. |
| `StormOfArmadyl` | Storm of Armadyl | Magic 77 | 2× Air | Fires an Air Bolt with impact tracking, erupting a windstorm AoE on impact with pushback, knockup, stun, and staff/Magic scaling. |
| `SurgeDirectional` | Surge Directional | — | — | Directional surge dodge selecting Forward, Back, Right, or Left animations from live movement input. |
| `DemoDoubleFireImpactEffect` | Demo Double Fire Impact Effect | — | 1× Fire | Two-stage Fire projectile with multi-ID impact triggers, AoE damage, knockback, and stun. |

---

## Controls Quick Reference

| Action | Keyboard / Mouse | Controller |
| :--- | :--- | :--- |
| **Engage Combo Macro** | Hold `RMB` (Block) + `LMB` | Hold `LT` or `LB` + `RT` |
| **Hold-to-Auto-Attack** | Hold `LMB` | Hold `RT` |
| **Quick-Cast Combat (#1–#4)** | Hold `RMB` + `1` / `2` / `3` / `4` | Hold `LT` or `LB` + `X` / `Y` / `B` / `A` |
| **Quick-Cast Utility (#5–#8)** | Hold `RMB` + `5` / `6` / `7` / `8` | Hold `LT` or `LB` + `D-Pad` |
| **Secondary Quick-Cast** | Hold `MMB` + `1` / `2` / `3` | Hold `RB` / `RT` + `X` / `Y` / `B` |
| **Multi-Jump & Air Surge** | Jump in mid-air / Air Surge key (`AUTO`) | Jump in mid-air / Air Surge |
| **Open Arcane Wilds Studio** | `SHIFT + F9` *(or Mod Menu toggle)* | *(Keyboard / Mod Menu)* |
| **Debug Dump & Live Reload** | `SHIFT + \` *(when `AllowDebugCommands=true`)* | *(Keyboard only)* |

---

## Arcane Wilds Studio (Visual Config Editor)

Build and edit **Spell Combos**, **Custom Spells**, **Quick-Cast Hotkeys**, and **Utility Spell Speeds** visually without hand-editing JSON.

* **In-Game Hotkey (Live Hot-Reload):** Press **`SHIFT + F9`** in-game (or toggle **Open Spell & Combo Studio Now** in Mod Menu, or double-click `Launch-ArcaneWilds-Editor.bat`) to edit and hot-reload changes immediately.
* **Web Studio (No Install):** [https://zolantris.github.io/runescape-dragonwilds-mods/](https://zolantris.github.io/runescape-dragonwilds-mods/) — export `user_*.json` files into `%LOCALAPPDATA%\RSDragonwilds\Saved\Config\ArcaneWilds\`. Also publishes [`llms.txt`](https://zolantris.github.io/runescape-dragonwilds-mods/llms.txt) and JSON schemas for AI-assisted spell creation.

> **Full 5-tab walkthrough & screenshots:** See [`docs/studio-guide.md`](./docs/studio-guide.md).

### Custom Spells Tab
![Arcane Wilds Studio — Custom Spells](https://raw.githubusercontent.com/zolantris/runescape-dragonwilds-mods/main/arcane-wilds/docs/studio-spells.png)

### Quick-Cast Hotkeys Tab
![Arcane Wilds Studio — Quick-Cast Hotkeys](https://raw.githubusercontent.com/zolantris/runescape-dragonwilds-mods/main/arcane-wilds/docs/studio-quick-cast.png)

---

## Configuration, Mod Menu & Under the Hood

Edit settings live in-game via **Mod Menu** (`Esc > MODS > Arcane Wilds`) or directly in `ue4ss/Mods/ArcaneWilds/`—saving any file hot-reloads automatically (invalid JSON safely keeps your previous valid config active).

| File | Purpose |
| :--- | :--- |
| `config.txt` | Core toggles, Air Mobility (multi-jump & air surge), Quick-Cast, Freecast & utility speed multiplier, speed clamps, auto-targeting, Staff/Wand scaling, and progression gating. |
| `modmenu.json` | Mod Menu UI schema under `Esc > MODS > Arcane Wilds`. |
| `combo_rules.json` | Active weighted combo chains (templates in `combo_rules_examples.json`). |
| `custom_spells.json` | Custom spell definitions, requirements, scaling, and cue timelines. |
| `quick_cast.json` | Unlimited Quick-Cast combat, utility, and inline combo hotkey bindings. |
| `user_utility_speeds.json` | Saved in `%LOCALAPPDATA%\RSDragonwilds\Saved\Config\ArcaneWilds\` via Studio for global + per-spell utility casting speed overrides (`0.1x–10.0x`). |
| `spell_names.txt` | Friendly name-to-asset aliases (including Ancient Magicks & Conjurer). |
| `detected_spells.txt` / `detected_vfx.txt` | Auto-exported catalogs of loaded spells, montages, and Niagara VFX paths. |

* **Companion Damage Bridge (`ArcaneWildsDamageBridge_P.pak`)**: Optional tiny cooked Blueprint Function Library bundled in releases (`Content/Paks/~mods/`) that routes custom spell hits through native damage prediction for authentic damage floaties and hit reactions (falls back to direct Lua calls if omitted).
* **Patch-Safe & Stable**: Zero vanilla asset overrides; serialized Game-Thread tick with watchdog recovery, casting lockout guards, and automatic cleanup on death/respawn/pawn change.

---

## Requirements & Compatibility

* **UE4SS** *(Required)* — Tested on UE4SS `3.0.1-gf6d5f942`.
* **Mod Menu** *(Optional)* — Supported via `modmenu.json` for live in-game configuration (`Esc > MODS > Arcane Wilds`).
* **Game Version** — Tested on *RuneScape: Dragonwilds* `V4.0.0 STEAM 935 1 2026-11-23T02-55Z`.

---

## Installation & Multiplayer

### Vortex (Recommended)
1. Download `ArcaneWilds-vX.Y.Z.zip` from Releases and drag it into Vortex.
2. Enable and deploy (Vortex installs `RSDragonwilds/Binaries/Win64/ue4ss/Mods/ArcaneWilds/` and `RSDragonwilds/Content/Paks/~mods/ArcaneWildsDamageBridge_P.pak`).

### Manual Installation
1. Copy `ue4ss/Mods/ArcaneWilds/` into `<GameDir>/RSDragonwilds/Binaries/Win64/`.
2. *(Optional, recommended for custom spell damage/floaties)* Copy `ArcaneWildsDamageBridge_P.pak` into `<GameDir>/RSDragonwilds/Content/Paks/~mods/`.
3. Verify `enabled.txt` exists inside `ue4ss/Mods/ArcaneWilds/`.

### Multiplayer
* Works client-side for Freecast and standard chaining.
* Recommend **Host + Clients** both install Arcane Wilds (including `ArcaneWildsDamageBridge_P.pak`) when using high animation speed multipliers or custom timeline spells/VFX/SFX.

---

## Development, Building & Testing

From the monorepo root:

```powershell
# Validate JSON configs/schemas and run the offline Lua 5.4 test suite
.\mod.ps1 test arcane-wilds

# Build Vortex-ready archive (UE4SS Lua + ArcaneWildsDamageBridge_P.pak)
.\mod.ps1 build arcane-wilds

# Build without UE pak (Lua-only archive)
.\mod.ps1 build arcane-wilds -SkipPak

# Cleanly wipe and deploy ArcaneWilds to your game directory
.\mod.ps1 build-deploy arcane-wilds
```

See [`scripts/README.md`](../scripts/README.md) and [`unreal-engine/README.md`](../unreal-engine/README.md) for packaging and Damage Bridge details.

## Changelog

<!-- CHANGELOG:START -->
### v1.4.2 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.4.2/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.4.1](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.4.1)_

- **2026-12-09** - chore(arcane-wilds): bump arcane wilds version to 1.4.2 ([499aa47](https://github.com/zolantris/runescape-dragonwilds-mods/commit/499aa475ff5af15ddfad02a7f35e1494009d3114))
- **2026-12-09** - feat: add global cooldown and effect duration support for utility spells ([84dc735](https://github.com/zolantris/runescape-dragonwilds-mods/commit/84dc73544b9e757e0d02b7cbe1aa853e90b0b3e7))
- **2026-12-09** - refactor(arcane-wilds): update test workflow and fix test cases ([c4ed3f1](https://github.com/zolantris/runescape-dragonwilds-mods/commit/c4ed3f15c084da3d04885c9ba25cf59dcf6601cc))

### v1.4.1 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.4.1/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.4.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.4.0)_

- **2026-12-08** - chore(arcane-wilds): update version to 1.4.1 ([06d5148](https://github.com/zolantris/runescape-dragonwilds-mods/commit/06d5148bfb560f32a3e1faa955235c72672e52cf))
- **2026-12-08** - refactor(arcane-wilds): update rune cost and effects for AirSurge ([23978b4](https://github.com/zolantris/runescape-dragonwilds-mods/commit/23978b4b8778644841e90bd28cad24880d080b2a))

### v1.4.0 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.4.0/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.3.1](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.3.1)_

- **2026-12-08** - feat: Luminance support and ensure stability of mod (#29) ([5598b09](https://github.com/zolantris/runescape-dragonwilds-mods/commit/5598b0959a7aa7fca29f28b3a6c77ee2398e4da1))
- **2026-12-08** - fix(arcane-wilds): fix utility magic speedup not applying ([6500964](https://github.com/zolantris/runescape-dragonwilds-mods/commit/65009643d89e2b7cd670ac7e094a9b3c4f503725))
- **2026-12-08** - refactor(arcane-wilds): convert arcane-wilds to typescript and update workflows ([68d8249](https://github.com/zolantris/runescape-dragonwilds-mods/commit/68d8249ca2c5a20ef0cfd1e9a4460e271a0b4a00))
- **2026-12-08** - feat(arcane-wilds): add comprehensive testing, coverage, and performance improvements for Arcane Wilds ([63fcd8b](https://github.com/zolantris/runescape-dragonwilds-mods/commit/63fcd8beae43cfa260f949babd39d24221cef35d))
- **2026-12-04** - chore(scripts): update release script and mod version ([26ef830](https://github.com/zolantris/runescape-dragonwilds-mods/commit/26ef830026e51a1afe5452ab4bfafda10c6455ce))

### v1.3.1 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.3.1/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.3.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.3.0)_

- **2026-12-04** - feat(arcane-wilds): add multiple runes for runecost to spells ([82c74a6](https://github.com/zolantris/runescape-dragonwilds-mods/commit/82c74a667ba1de64ea3c2d8e1f54e3c14776c89d))
- **2026-12-04** - fix(arcane-wilds): update arcane-wilds quick-cast defaults ([62c95b4](https://github.com/zolantris/runescape-dragonwilds-mods/commit/62c95b48aa77924f6792d217623e74b8c8ae6320))
- **2026-12-04** - fix: update release format and documentation ([de83d3f](https://github.com/zolantris/runescape-dragonwilds-mods/commit/de83d3f2d52931dbd1b316be5ab23b7347f64d23))

### v1.3.0 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.3.0/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.2.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.2.0)_

- **2026-12-04** - feat(arcane-wilds): add view json button and enhance combo stage management ([bb4c6f6](https://github.com/zolantris/runescape-dragonwilds-mods/commit/bb4c6f63051455cc241750b2070be125eea026a4))
- **2026-12-01** - feat(arcane-wilds): add air mobility with multi-jump and forward air surge ([83efb31](https://github.com/zolantris/runescape-dragonwilds-mods/commit/83efb3128b94f06de99137857ad84cb2adb56f33))
- **2026-12-01** - feat(arcane-wilds): refine quick-cast bindings, combo rules, and casting logic ([4b6cc5d](https://github.com/zolantris/runescape-dragonwilds-mods/commit/4b6cc5d5673d77229981778c795daa9b5d09571a))
- **2026-12-01** - refactor(arcane-wilds): refactor quick-cast defaults and add upgrade system tests ([5ad8e84](https://github.com/zolantris/runescape-dragonwilds-mods/commit/5ad8e84271df4d92125956745d58472d33820891))
- **2026-12-01** - docs(arcane-wilds): document v1.3.0 features, utility speed scaling, and bump version ([d714095](https://github.com/zolantris/runescape-dragonwilds-mods/commit/d714095068cd447d8d76d7de9378e395f999e689))
- **2026-12-01** - feat(arcane-wilds): add Utility Spells tab, cue impact panel, and game-PID server watcher to Studio ([945567d](https://github.com/zolantris/runescape-dragonwilds-mods/commit/945567d7058a29c75cd226b30874aac469edcd07))
- **2026-12-01** - fix(arcane-wilds): harden input blocker, casting lockout guard, and quick-cast modifiers ([00e82f6](https://github.com/zolantris/runescape-dragonwilds-mods/commit/00e82f686ac48f0e73e0e5bdd2a9f2db8d3bdb24))
- **2026-12-01** - feat(arcane-wilds): add utility spell speed scaling, wand balancing, and loadout+inventory rune split ([1a1f4d8](https://github.com/zolantris/runescape-dragonwilds-mods/commit/1a1f4d841919d53c3c331fd30cd3744536af0db4))
- **2026-12-01** - feat(arcane-wilds): add directional routing, custom_spell/stamina cues, and multi-ID impact timelines ([8089663](https://github.com/zolantris/runescape-dragonwilds-mods/commit/8089663b23605dee2ba2a3c99f873a5d09fb3319))
- **2026-11-28** - chore(arcane-wilds): update arcane-wilds version to 1.2.0 ([75708bb](https://github.com/zolantris/runescape-dragonwilds-mods/commit/75708bb82f36c9b1bbeafd468467890fc35fcd0a))

### v1.1.0 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.1.0/arcane-wilds/README.md))
_Changes since [ArcaneWilds-v1.0.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/ArcaneWilds-v1.0.0)_

- **2026-11-28** - Chore/builtin spells working for quickcast (#11) ([853a9be](https://github.com/zolantris/runescape-dragonwilds-mods/commit/853a9bea07de0599f4b1d9c188eabbc3bea45b86))
- **2026-11-27** - Fix/ensure abilities work and studio works (#10) ([a65eef3](https://github.com/zolantris/runescape-dragonwilds-mods/commit/a65eef358a066253704a3737ccc0080c209d573a))
- **2026-11-27** - add workflow to create release (#7) ([997830e](https://github.com/zolantris/runescape-dragonwilds-mods/commit/997830ea255d1923aec605b4121697ab7ef49490))
- **2026-11-27** - use game local folder over top level arcanewilds folder if it exists (#8) ([9ed1efb](https://github.com/zolantris/runescape-dragonwilds-mods/commit/9ed1efb2ea58a2e00357d83f4a757378f6fdfc35))
- **2026-11-27** - Chore/bbcode formatter and readme updates (#6) ([b22dba2](https://github.com/zolantris/runescape-dragonwilds-mods/commit/b22dba24ce62fff4820893ae6284adb196855cf5))
- **2026-11-27** - skip if lua or json was not modified for lua and json tests (#5) ([95c5469](https://github.com/zolantris/runescape-dragonwilds-mods/commit/95c5469fca7251130e73fda94e1cccaa9fe66961))
- **2026-11-27** - use latest github actions and fix deploy (#4) ([24db8e3](https://github.com/zolantris/runescape-dragonwilds-mods/commit/24db8e350e1e2855d0db407c5a62e96c1d652b95))
- **2026-11-27** - Feat/arcane wilds gui (#3) ([4f26f92](https://github.com/zolantris/runescape-dragonwilds-mods/commit/4f26f925b03681a0693aa1f165a1c5af7a282471))

### v1.0.0 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/ArcaneWilds-v1.0.0/arcane-wilds/README.md))

- **2026-11-26** - - set arcane-wilds to 1.0.0 - set fire combos on ([60f8ab7](https://github.com/zolantris/runescape-dragonwilds-mods/commit/60f8ab7af6288ca8433d3800c209d573a))
- **2026-11-26** - Feat/arcane wilds mod (#2) ([81141a8](https://github.com/zolantris/runescape-dragonwilds-mods/commit/81141a88c65a41f36e66791ca9fb1e5c30069699))
- **2026-11-22** - Fix missing commits issue with stale tag ([122495f](https://github.com/zolantris/runescape-dragonwilds-mods/commit/122495fbe7cc96152d1b7b8b7021c8fd063b6eee))
- **2026-11-22** - Fix changelog linking ([39366ca](https://github.com/zolantris/runescape-dragonwilds-mods/commit/39366cae242e63c55f17e1a5a194e15bdc702e03))
- **2026-11-22** - autocommit release readme updates before pushing tag ([7733b20](https://github.com/zolantris/runescape-dragonwilds-mods/commit/7733b20bf5083a9e8a0d174afb3af1f0ff387718))
- **2026-11-22** - bump to 1.3.6 to test diff again ([9a6f2c8](https://github.com/zolantris/runescape-dragonwilds-mods/commit/9a6f2c8b466785b44fd2e3d1cc637c12ed98d603))
- **2026-11-22** - bump to 1.3.5 to test diff ([c272bc9](https://github.com/zolantris/runescape-dragonwilds-mods/commit/c272bc95b53e9946a1041cdd043eca5cde3efc29))
- **2026-11-22** - get publish release script to work and show diff ([57b6884](https://github.com/zolantris/runescape-dragonwilds-mods/commit/57b6884859107241bc15e5fd28685e5300f947f4))
- **2026-11-22** - Fix release scripts and update readme ([927ad9d](https://github.com/zolantris/runescape-dragonwilds-mods/commit/927ad9da46c48f830c966e3f32b852b933e2975f))
- **2026-11-22** - reorganize repo ([150120c](https://github.com/zolantris/runescape-dragonwilds-mods/commit/150120cad88104ab9cc93e3671de690898012a0c))
- **2026-11-22** - 1.2.9 working with both pause menu and inventory alignment and does not interfere with other panels ([76fab60](https://github.com/zolantris/runescape-dragonwilds-mods/commit/76fab605670f4b24d88be91b1935571c0560eb21))
- **2026-11-22** - Initial commit ([0739035](https://github.com/zolantris/runescape-dragonwilds-mods/commit/0739035e6728071f701375b584fe1cfc1f7b3517))
- **2026-11-26** - Feat/arcane wilds mod (#2) ([81141a8](https://github.com/zolantris/runescape-dragonwilds-mods/commit/81141a88c65a41f36e66791ca9fb1e5c30069699))
- **2026-11-22** - Fix missing commits issue with stale tag ([122495f](https://github.com/zolantris/runescape-dragonwilds-mods/commit/122495fbe7cc96152d1b7b8b7021c8fd063b6eee))
- **2026-11-22** - Fix changelog linking ([39366ca](https://github.com/zolantris/runescape-dragonwilds-mods/commit/39366cae242e63c55f17e1a5a194e15bdc702e03))
- **2026-11-22** - autocommit release readme updates before pushing tag ([7733b20](https://github.com/zolantris/runescape-dragonwilds-mods/commit/7733b20bf5083a9e8a0d174afb3af1f0ff387718))
- **2026-11-22** - bump to 1.3.6 to test diff again ([9a6f2c8](https://github.com/zolantris/runescape-dragonwilds-mods/commit/9a6f2c8b466785b44fd2e3d1cc637c12ed98d603))
- **2026-11-22** - bump to 1.3.5 to test diff ([c272bc9](https://github.com/zolantris/runescape-dragonwilds-mods/commit/c272bc95b53e9946a1041cdd043eca5cde3efc29))
- **2026-11-22** - get publish release script to work and show diff ([57b6884](https://github.com/zolantris/runescape-dragonwilds-mods/commit/57b6884859107241bc15e5fd28685e5300f947f4))
- **2026-11-22** - Fix release scripts and update readme ([927ad9d](https://github.com/zolantris/runescape-dragonwilds-mods/commit/927ad9da46c48f830c966e3f32b852b933e2975f))
- **2026-11-22** - reorganize repo ([150120c](https://github.com/zolantris/runescape-dragonwilds-mods/commit/150120cad88104ab9cc93e3671de690898012a0c))
- **2026-11-22** - 1.2.9 working with both pause menu and inventory alignment and does not interfere with other panels ([76fab60](https://github.com/zolantris/runescape-dragonwilds-mods/commit/76fab605670f4b24d88be91b1935571c0560eb21))
- **2026-11-22** - Initial commit ([0739035](https://github.com/zolantris/runescape-dragonwilds-mods/commit/0739035e6728071f701375b584fe1cfc1f7b3517))
<!-- CHANGELOG:END -->
