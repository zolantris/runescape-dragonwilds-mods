# Agility Adds Stamina (`AgilityAddsStamina` v1.0.1)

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

* **UE4SS** *(Required)* — Tested on UE4SS `3.0.1-gf6d5f942`.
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
