# Agility Adds Stamina (`AgilityAddsStamina` v1.0.3)

A lightweight **UE4SS** Lua mod for *RuneScape: Dragonwilds* that grants bonus **Max Stamina** as your **Agility** level increases.

* **Discord:** [Join our Discord](https://discord.gg/QwktYjdbtx)
* **Support:** [Support on Ko-fi](https://ko-fi.com/zolantris)

---

## Features

- **Configurable scaling**: Grants extra max stamina per Agility level (default: `+2` max stamina per level above level 1; fractional values round up to whole stamina points).
- **Non-persistent / Save-safe**: Only adjusts the transient runtime `UMaxStaminaAttribute` in memory. Character JSON save files are never modified; removing the mod immediately reverts max stamina to vanilla on next load.
- **Automatic & live updates**: Re-applies on character load, revive, immediately whenever you level up Agility, and live when closing the Pause Menu / Mod Menu after changing settings.

---

## Requirements & Compatibility

* **UE4SS** *(Required)* — Tested on UE4SS `3.0.1-gf6d5f942` and `4.0.0`.
* **Mod Menu** *(Optional)* — Supported via `modmenu.json` for live in-game configuration (`Esc > MODS > Agility Adds Stamina`).
* **Game Version** — Tested on *RuneScape: Dragonwilds* `V4.0.0 STEAM 935 1 2026-11-23T02-55Z`.

---

## Installation

### Vortex (Recommended)
1. Download `AgilityAddsStamina-vX.Y.Z.zip` from Releases and drag it into Vortex.
2. Enable and deploy (Vortex installs `RSDragonwilds/Binaries/Win64/ue4ss/Mods/AgilityAddsStamina/`).

### Manual Installation
1. Copy `ue4ss/Mods/AgilityAddsStamina/` into `<GameDir>/RSDragonwilds/Binaries/Win64/`.
2. Verify `enabled.txt` exists inside `ue4ss/Mods/AgilityAddsStamina/`.

---

## Configuration

Edit settings live in-game via **Mod Menu** (`Esc > MODS > Agility Adds Stamina`) or manually in `ue4ss/Mods/AgilityAddsStamina/config.json`:

```json
{
  "$schema": "./schemas/config.schema.json",
  "enabled": true,
  "stamina_per_level": 2.0,
  "start_level": 1,
  "max_bonus": null,
  "debug": false
}
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `enabled` | boolean | `true` | Toggle the mod on/off. |
| `stamina_per_level` | number | `2.0` | Bonus max stamina added per Agility level above `start_level` (total bonus rounds up to whole numbers). |
| `start_level` | integer | `1` | Baseline level with `0` bonus (set `0` to include level 1). |
| `max_bonus` | number \| `null` | `null` | Optional cap on total bonus stamina (`null` = uncapped). |
| `debug` | boolean | `false` | Log detailed diagnostic info to `UE4SS.log`. |

---

## Development, Building & Testing

From the monorepo root:

```powershell
# Run JSON validation + offline Lua 5.4 unit tests + line coverage
.\mod.ps1 test agility-adds-stamina

# Build Vortex-ready archive
.\mod.ps1 build agility-adds-stamina

# Build and deploy directly to your local game folder
.\mod.ps1 build-deploy agility-adds-stamina
```

## Changelog

<!-- CHANGELOG:START -->
### v1.0.3 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/AgilityAddsStamina-v1.0.3/agility-adds-stamina/README.md))
_Changes since [AgilityAddsStamina-v1.0.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/AgilityAddsStamina-v1.0.0)_

- **2026-12-09** - chore(agility-adds-stamina): bump version to 1.0.3 ([bdf157c](https://github.com/zolantris/runescape-dragonwilds-mods/commit/bdf157c1dab77203cc40476eaebb06595f8b71f0))
- **2026-12-09** - feat: add global cooldown and effect duration support for utility spells ([84dc735](https://github.com/zolantris/runescape-dragonwilds-mods/commit/84dc73544b9e757e0d02b7cbe1aa853e90b0b3e7))
- **2026-12-08** - feat(arcane-wilds): add comprehensive testing, coverage, and performance improvements for Arcane Wilds ([63fcd8b](https://github.com/zolantris/runescape-dragonwilds-mods/commit/63fcd8beae43cfa260f949babd39d24221cef35d))
- **2026-12-04** - fix: update release format and documentation ([de83d3f](https://github.com/zolantris/runescape-dragonwilds-mods/commit/de83d3f2d52931dbd1b316be5ab23b7347f64d23))
- **2026-11-28** - docs: update mod readme requirements and apply to agility-adds-stamina ([2d3df00](https://github.com/zolantris/runescape-dragonwilds-mods/commit/2d3df004237e082cca4734f206e498f068b33f1d))

### v1.0.1 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/AgilityAddsStamina-v1.0.1/agility-adds-stamina/README.md))
_Changes since [AgilityAddsStamina-v1.0.0](https://github.com/zolantris/runescape-dragonwilds-mods/releases/tag/AgilityAddsStamina-v1.0.0)_

- **2026-12-08** - feat(arcane-wilds): add comprehensive testing, coverage, and performance improvements for Arcane Wilds ([63fcd8b](https://github.com/zolantris/runescape-dragonwilds-mods/commit/63fcd8beae43cfa260f949babd39d24221cef35d))
- **2026-12-04** - fix: update release format and documentation ([de83d3f](https://github.com/zolantris/runescape-dragonwilds-mods/commit/de83d3f2d52931dbd1b316be5ab23b7347f64d23))
- **2026-11-28** - docs: update mod readme requirements and apply to agility-adds-stamina ([2d3df00](https://github.com/zolantris/runescape-dragonwilds-mods/commit/2d3df004237e082cca4734f206e498f068b33f1d))
<!-- CHANGELOG:END -->
