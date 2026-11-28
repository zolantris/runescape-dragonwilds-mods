# Agility Stamina

A lightweight UE4SS Lua mod for *RuneScape: Dragonwilds* that grants bonus **Max Stamina** as your **Agility** level increases.

## Features

- **Configurable scaling**: Grants extra max stamina per Agility level (default: `+2` max stamina per level above level 1).
- **Non-persistent / Save-safe**: Only adjusts the transient runtime `UMaxStaminaAttribute.BaseValue` in memory. Character JSON save files are never modified; removing the mod immediately reverts max stamina to vanilla on next load.
- **Automatic updates**: Re-applies on character load, revive, and immediately whenever you level up Agility.

## Configuration

Edit `ue4ss/Mods/AgilityStamina/config.json`:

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
| `stamina_per_level` | number | `2.0` | Bonus max stamina added per Agility level above `start_level`. |
| `start_level` | integer | `1` | Baseline level with `0` bonus (set `0` to include level 1). |
| `max_bonus` | number \| `null` | `null` | Optional cap on total bonus stamina (`null` = uncapped). |
| `debug` | boolean | `false` | Log detailed diagnostic info to `UE4SS.log`. |

## Testing

```powershell
.\mod.ps1 test agility-stamina
```
