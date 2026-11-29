# Agility Adds Stamina

A lightweight **UE4SS** Lua mod for *RuneScape: Dragonwilds* that grants bonus **Max Stamina** as your **Agility** level increases.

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

## Changelog

<!-- CHANGELOG:START -->
### v1.0.0

- **2026-11-28** - commit pak files and add logic to prevent rebuilding if unnecessary and prevent releases without a rebuild if there was a delta change in the code and no pak file committed (#16) ([c23df85](https://github.com/zolantris/runescape-dragonwilds-mods/commit/c23df8501620c0c67f7291c63d36b3d27a9e0d70))
- **2026-11-28** - Add agility adds stamina to top level readme links ([bf62583](https://github.com/zolantris/runescape-dragonwilds-mods/commit/bf625835db27101ecd12c6408f9312633892e9a8))
- **2026-11-28** - rename agility-stamina to agility-adds-stamina and all references (#15) ([406cc09](https://github.com/zolantris/runescape-dragonwilds-mods/commit/406cc09d62f9855ad25a9ff45c547a3fb3ba6c9d))
- **2026-11-28** - Mod Qol Improvements (#14) ([5ce55e0](https://github.com/zolantris/runescape-dragonwilds-mods/commit/5ce55e0462a2008034370c74d0aab611032fef08))
- **2026-11-28** - Agility Stamina Mod (#13) ([10d77bd](https://github.com/zolantris/runescape-dragonwilds-mods/commit/10d77bde1330386e4101356c3550c9a0691c85e8))
- **2026-11-28** - add production and development config variants so some keys do not get enabled in archive builds (#9) ([991a8e4](https://github.com/zolantris/runescape-dragonwilds-mods/commit/991a8e4e9eba9c79d82d0d4fd7e2b6e912f9043c))
- **2026-11-28** - Chore/combos fixes and name consolidation (#12) ([68670f7](https://github.com/zolantris/runescape-dragonwilds-mods/commit/68670f77017c4cbff41a4063391760fb080b1e93))
- **2026-11-28** - Support updating changelog for a mod too ([aecd928](https://github.com/zolantris/runescape-dragonwilds-mods/commit/aecd92865deec7de09a6fbfb0d0ee4dd1296dbe7))
- **2026-11-28** - fix description and nexus file upload ([07b1d04](https://github.com/zolantris/runescape-dragonwilds-mods/commit/07b1d04a8720b4daabd394de68fb929581bd6ce0))
- **2026-11-28** - Fix content disposition ([bc70495](https://github.com/zolantris/runescape-dragonwilds-mods/commit/bc7049512029869bb342bf1e5e162d65dc609c88))
- **2026-11-28** - fix nexus release ([5587677](https://github.com/zolantris/runescape-dragonwilds-mods/commit/55876774475727001f138520e561d793f232befe))
- **2026-11-28** - Chore/builtin spells working for quickcast (#11) ([853a9be](https://github.com/zolantris/runescape-dragonwilds-mods/commit/853a9bea07de0599f4b1d9c188eabbc3bea45b86))
- **2026-11-27** - Fix/ensure abilities work and studio works (#10) ([a65eef3](https://github.com/zolantris/runescape-dragonwilds-mods/commit/a65eef358a066253704a3737ccc0080c209d573a))
- **2026-11-27** - add workflow to create release (#7) ([997830e](https://github.com/zolantris/runescape-dragonwilds-mods/commit/997830ea255d1923aec605b4121697ab7ef49490))
- **2026-11-27** - use game local folder over top level arcanewilds folder if it exists (#8) ([9ed1efb](https://github.com/zolantris/runescape-dragonwilds-mods/commit/9ed1efb2ea58a2e00357d83f4a757378f6fdfc35))
- **2026-11-27** - Chore/bbcode formatter and readme updates (#6) ([b22dba2](https://github.com/zolantris/runescape-dragonwilds-mods/commit/b22dba24ce62fff4820893ae6284adb196855cf5))
- **2026-11-27** - skip if lua or json was not modified for lua and json tests (#5) ([95c5469](https://github.com/zolantris/runescape-dragonwilds-mods/commit/95c5469fca7251130e73fda94e1cccaa9fe66961))
- **2026-11-27** - use latest github actions and fix deploy (#4) ([24db8e3](https://github.com/zolantris/runescape-dragonwilds-mods/commit/24db8e350e1e2855d0db407c5a62e96c1d652b95))
- **2026-11-27** - Feat/arcane wilds gui (#3) ([4f26f92](https://github.com/zolantris/runescape-dragonwilds-mods/commit/4f26f925b03681a0693aa1f165a1c5af7a282471))
- **2026-11-26** - - set arcane-wilds to 1.0.0 - set fire combos on ([60f8ab7](https://github.com/zolantris/runescape-dragonwilds-mods/commit/60f8ab7af6288ca8433d3800c321599c885e324b))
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
