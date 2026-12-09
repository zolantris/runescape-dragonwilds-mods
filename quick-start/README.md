# Quick Start (`QuickStart` v1.0.1)

A pure **UE4SS Lua** mod for *RuneScape: Dragonwilds* that skips startup splash screens, the intro trailer, and the "Press Start" screen—without modifying any cooked `.pak`/`.ucas`/`.utoc` game assets (so gameplay systems like magic attacks stay 100% intact). Optionally auto-selects your character and launches a saved world once on first launch.

* **Discord:** [Join our Discord](https://discord.gg/QwktYjdbtx)
* **Support:** [Support on Ko-fi](https://ko-fi.com/zolantris)

---

## Features

* **Pure UE4SS Lua (Zero Cooked Asset Overrides)**: Hooks Dominion's native main menu widgets (`UMainMenuAnimatedSplashScreen`, `UMainMenuTrailerScreen`, `UMainMenuSplashScreen`) instead of replacing `.pak` files, avoiding version-mismatch bugs that break spells or combat.
* **Granular Skip Toggles**: Independently enable/disable skipping animated logo/copyright/autosave-warning splashes, the intro trailer video, and the Press Start screen.
* **Optional First-Launch Auto-Start**: Set `AutoStartFirstLaunch=1` in `config.txt` (or via Mod Menu) to automatically advance from the Landing screen, pick a character by name or slot index, and start a saved world on first launch. Returning to the main menu later will not re-trigger auto-start.
* **Zero Gameplay Overhead**: Automatically stops polling once you enter the game world.

## Configuration (`config.txt`)

Located at `ue4ss/Mods/QuickStart/config.txt` (also configurable via **Mod Menu** using `modmenu.json`):

```ini
Enabled=1
SkipAnimatedSplashes=1
SkipTrailer=1
SkipStartSplash=1
AutoStartFirstLaunch=0
AutoStartCharacterIndex=0
AutoStartCharacterName=
AutoStartWorldIndex=0
AutoStartWorldName=
AutoStartDelayMs=500
DebugLogging=0
```

## Requirements & Compatibility

* **UE4SS**: Required (tested with UE4SS v3.0.1+)
* **Mod Menu**: Optional (`modmenu.json` included)
* **Game Version**: *RuneScape: Dragonwilds* (Steam)
* **Conflicts**: Remove any old `.pak`/`.ucas`/`.utoc` No-Intro mods (such as `No-Intro_P.pak`) before using this mod.

## Installation

### Vortex (Recommended)
1. Download the release `.zip` and install it via Vortex.
2. Deploy mods and launch the game.

### Manual Installation
1. Copy the `ue4ss/Mods/QuickStart` folder into `<GameDir>\RSDragonwilds\Binaries\Win64\ue4ss\Mods\`.
2. Ensure `enabled.txt` is present inside `Mods\QuickStart\`.

## Development, Building & Testing

```powershell
# Run offline Lua unit tests with coverage
.\mod.ps1 test quick-start -CoverageDetails -MinCoverage 90

# Build release zip
.\mod.ps1 build quick-start

# Build and deploy locally
.\mod.ps1 build-deploy quick-start
```

## Changelog

<!-- CHANGELOG:START -->
### v1.0.1 ([Docs](https://github.com/zolantris/runescape-dragonwilds-mods/blob/QuickStart-v1.0.1/quick-start/README.md))

- **2026-12-09** - chore(quick-start): bump quickstart mod to version 1.0.1 ([db3fd7b](https://github.com/zolantris/runescape-dragonwilds-mods/commit/db3fd7b0316949c3ce3dffd6caf29b7cf6ef0206))
- **2026-12-09** - refactor(arcane-wilds): update test workflow and fix test cases ([c4ed3f1](https://github.com/zolantris/runescape-dragonwilds-mods/commit/c4ed3f15c084da3d04885c9ba25cf59dcf6601cc))
- **2026-12-09** - feat(quick-start): add quick start mod with tests and documentation ([b087571](https://github.com/zolantris/runescape-dragonwilds-mods/commit/b087571598c23b0582c050758c7f54155339ce58))

### v1.0.0
* Initial release: pure UE4SS Lua intro/splash/trailer skipper with optional first-launch character & world auto-start.
<!-- CHANGELOG:END -->
