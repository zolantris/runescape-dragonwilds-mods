# Monorepo Build & Release Scripts

> Part of the **[RuneScape: Dragonwilds Mods Monorepo](../README.md)** ([`zolantris/runescape-dragonwilds-mods`](https://github.com/zolantris/runescape-dragonwilds-mods)).

This directory contains PowerShell automation scripts for packaging UE4SS mods into Vortex-ready `.zip` archives, syncing versions and changelogs, backing up saves, and publishing tagged releases to GitHub.

---

## Unified CLI (`.\mod.ps1`)

Run everything from the repo root through the unified **[`mod.ps1`](../mod.ps1)** CLI, which delegates to the scripts in this directory:

```powershell
# Build archive ONLY (does not touch game folder)
.\mod.ps1 build arcane-wilds

# Cleanly deploy latest built archive ONLY (wipes old mod files first)
.\mod.ps1 deploy arcane-wilds

# Build archive AND cleanly wipe + deploy to C:\steam\steamapps\common\RSDragonwilds
.\mod.ps1 build-deploy arcane-wilds
.\mod.ps1 build-deploy arcane-wilds -Bump patch
.\mod.ps1 build-deploy arcane-wilds -SkipPak

# Wipe ONLY ArcaneWilds (ue4ss\Mods\ArcaneWilds + ArcaneWildsDamageBridge_P.pak)
.\mod.ps1 wipe arcane-wilds
.\mod.ps1 wipe arcane-wilds -WhatIf   # Preview without deleting

# List all mods, versions, pak names, and deploy status
.\mod.ps1 list

# Preview or publish a GitHub Release
.\mod.ps1 release arcane-wilds --dry-run
.\mod.ps1 release arcane-wilds

# Preview or publish a Nexus Mods release (requires <mod>/nexus.json and $env:NEXUSMODS_API_KEY)
.\mod.ps1 nexus arcane-wilds --dry-run
.\mod.ps1 nexus arcane-wilds

# Create or update a GitHub PR with local Ollama AI summary & risk table
.\mod.ps1 pr
.\mod.ps1 pr -u
.\mod.ps1 pr --base develop --target feature/my-branch --dry-run

# Back up saves / show all commands
.\mod.ps1 backup
.\mod.ps1 help
```

> **Game Folder**: Defaults to `$env:RSDW_GAME_DIR` if set, otherwise `C:\steam\steamapps\common\RSDragonwilds`. Pass `-GameDir "<path>"` to override on `deploy`, `build-deploy`, `wipe`, or `list`.

---

## Available Scripts

| Script | Purpose | Key Parameters |
| :--- | :--- | :--- |
| **`..\mod.ps1`** | Unified root CLI that delegates `build`, `deploy`, `build-deploy` (`bd`), `wipe`, `release`, `nexus`, `changelog`, `test`, `editor`, `pr`, `backup`, `list`, and `help` to the scripts below (accepts either folder name like `arcane-wilds` or mod name like `ArcaneWilds`). | `<command> [mod] [options]` |
| **`build-mod.ps1`** | Builds the `.zip` archive **only** (never touches your game folder or mutates `README.md`). Reads `<ModFolder>/version.json`, optionally bumps the semantic version, syncs version numbers into staged `modmenu.json` and `Scripts/main.lua`, builds & cooks any UE Blueprint `.pak` declared in `<ModFolder>/pak.json`, strips debug snapshots/logs, and outputs `archives/<ModName>-v<Version>.zip`. | `-ModFolder` *(required)*, `-Version`, `-Channel`, `-Bump` (`patch` \| `minor` \| `major`), `-EngineDir`, `-SkipPak`, `-ForceRebuildPak` |
| **`deploy-mod.ps1`** | Cleanly deploys a built mod `.zip` archive into your game directory (supports both Combo UE4SS + `.pak` and UE4SS-only archives). Always wipes **only that mod's** UE4SS folder and `.pak` files first so no stale files persist across deploys. Pass `-Wipe` to remove the mod without redeploying. | `-ModFolder` *(required)*, `-GameDir`, `-ArchivePath`, `-Version`, `-Channel`, `-Wipe`, `-WhatIf` |
| **`sync-ue-damage-stubs.ps1`** | Extracts only the minimal `/Script/Dominion` damage & floaties UHT headers from gitignored `UHTHeaderDump/` into `unreal-engine/RSDragonwilds/Source/Dominion/` (invoked automatically by `build-mod.ps1` when needed). | `-HeaderDumpDir`, `-TargetModuleDir` |
| **`update-changelog.ps1`** | Updates the `# Title` version header and injects folder-scoped Git commits into the `<!-- CHANGELOG:START -->` ... `<!-- CHANGELOG:END -->` block of `<ModFolder>/README.md`. | `-ModFolder` *(required)*, `-Version`, `-MaxCommits` *(default: `50`)* |
| **`publish-release.ps1`** | Updates `<ModFolder>/README.md` changelog via `update-changelog.ps1`, builds the release archive, commits & pushes updated release metadata (`README.md` / `version.json`), creates an annotated Git tag (`<ModName>-v<Version>`), pushes the tag, and publishes a GitHub Release with the `.zip` asset and extracted changelog notes via `gh`. Bails out if the tag/release already exists unless `--force-update` is passed. | `-ModFolder` *(required)*, `-Version`, `-Channel`, `--force-update` (`-ForceUpdate`), `--dry-run` (`-DryRun`), `-SkipBuild` |
| **`publish-nexus.ps1`** | Reads `<ModFolder>/nexus.json` and `<ModFolder>/version.json`, optionally builds the archive, extracts the version's changelog from `<ModFolder>/README.md`, and uploads a new file version to Nexus Mods via the v3 Upload API using `$env:NEXUSMODS_API_KEY`. | `-ModFolder` *(required)*, `-Version`, `-Channel`, `-Category`, `-ArchivePath`, `-NotesFile`, `-ApiKey`, `--dry-run` (`-DryRun`), `-SkipBuild`, `-NoArchiveOld`, `-NoUpdateModVersion` |
| **`create-pr.ps1`** | Creates or updates a GitHub PR via `gh` CLI using a local Ollama model (default: `qwen3-coder:30b`) to summarize `origin/<base>...origin/<target>` into `.github/pull_request_template.md`'s **Description** and color-coded **Risks** sections. Pushes the current branch first when summarizing it; `-u`/`--update` surgically updates only Description and Risks; `--skip-summary` skips Ollama and just pushes + creates the PR from the template. | `--base`, `--target`, `-u` / `--update`, `--model`, `--title`, `--draft`, `--skip-summary`, `--dry-run` |
| **`auto-backup-saves.ps1`** | Local utility script for backing up *RuneScape: Dragonwilds* character and world save files. | *(Run directly via PowerShell)* |

---

## Common Workflows

### 1. Build, Deploy, or Build & Deploy
Each command has a single clear responsibility:
```powershell
# Build archive ONLY (does not touch game folder)
.\mod.ps1 build arcane-wilds

# Deploy latest built archive ONLY (wipes old mod files first)
.\mod.ps1 deploy arcane-wilds

# Build archive AND cleanly wipe + deploy to game folder
.\mod.ps1 build-deploy arcane-wilds
.\mod.ps1 build-deploy arcane-wilds -GameDir "D:\SteamLibrary\steamapps\common\RSDragonwilds"
```

### 2. Wipe Only This Mod
Wipes only the target mod's `ue4ss\Mods\<ModName>` folder and `.pak` files without touching UE4SS, other mods, or base game files:
```powershell
.\mod.ps1 wipe arcane-wilds
.\mod.ps1 wipe arcane-wilds -WhatIf
```

### 3. Bump Version & Build (or Build & Deploy)
Increments the `patch` (`1.3.4` -> `1.3.5`), `minor`, or `major` version in `version.json` and packages the archive (without modifying `README.md`):
```powershell
.\mod.ps1 build ultra-wide-menu-alignment -Bump patch
.\mod.ps1 build-deploy ultra-wide-menu-alignment -Bump patch
```

### 4. Preview a GitHub Release (`--dry-run`)
Validates `version.json`, checks remote tag conflicts, and prints the exact tag name, asset path, and release notes without modifying Git or GitHub:
```powershell
.\mod.ps1 release ultra-wide-menu-alignment --dry-run
```

### 5. Publish a Tagged GitHub Release
Requires the [GitHub CLI (`gh`)](https://cli.github.com/) (`winget install --id GitHub.cli` and `gh auth login`):
```powershell
# Create a new release (aborts if tag already exists)
.\mod.ps1 release ultra-wide-menu-alignment

# Overwrite an existing tag and re-upload the release archive
.\mod.ps1 release ultra-wide-menu-alignment --force-update
```

### 6. Create or Update a GitHub PR with Local AI (`.\mod.ps1 pr`)
Requires [GitHub CLI (`gh`)](https://cli.github.com/) (`gh auth login`) and [Ollama](https://ollama.com/) running locally:
```powershell
# Create a PR for the current branch against main (pushes current branch & auto-summarizes)
.\mod.ps1 pr

# Push and create a PR using the template without running Ollama
.\mod.ps1 pr --skip-summary

# Update ONLY Description and Risks on the existing PR for the current branch
.\mod.ps1 pr -u

# Preview summary for another branch targeting a non-main base without touching GitHub
.\mod.ps1 pr --base develop --target feature/my-branch --dry-run

# Override the local Ollama model (or set $env:PR_AI_MODEL)
.\mod.ps1 pr --model qwen3:14b
```

#### Design Choices & Reasoning
- **Default model (`qwen2.5-coder:14b`)**: Chosen over general-purpose models (like `llama3.1:8b`) because it is code-specialized for reading diffs and catching real regressions/breaking changes, while its 30B-A3B Mixture-of-Experts architecture activates only ~3B parameters per token so PR summaries stay fast on consumer GPUs (e.g., 16 GB VRAM). For tighter VRAM or massive diffs, `qwen3:14b` fits fully inside 16 GB VRAM with 128K+ context headroom and can be selected via `--model` or `$env:PR_AI_MODEL`.
- **No automatic model downloads**: If the configured model isn't installed locally, the script recommends running `ollama pull <model>` (or choosing another installed/newer model) instead of pulling automatically. This prevents the script from silently downloading an outdated model years from now as newer models supersede it.
- **Remote-only diffing (`origin/<base>...origin/<target>`)**: The script always fetches `origin/<base>` and `origin/<target>` before running (and pushes the current branch first when operating on it). Diffing strictly against `origin` guarantees the PR summary matches what GitHub actually sees and never accidentally summarizes uncommitted local work.
- **Surgical updates via HTML markers**: [`.github/pull_request_template.md`](../.github/pull_request_template.md) wraps the AI-managed **Description** and **Risks** blocks in `<!-- AI:DESCRIPTION:START/END -->` and `<!-- AI:RISKS:START/END -->` comments (with a `## Description` / `## Risks` heading fallback for older PRs). Running `-u` / `--update` replaces only those two blocks so manual testing notes, checklists, and screenshots are preserved.
- **Conservative, color-coded risk table**: The prompt explicitly discourages padding or inventing risks. When real risks exist, they are formatted deterministically as a table (`Risk Description | Risk Type | Risk Level`) with `🔴 High`, `🟡 Medium`, and `🟢 Low` badges; when none exist, it outputs `No risks identified.`.

---

## How Mod Packaging Works
1. Each top-level mod folder keeps its runtime files under `<ModFolder>/ue4ss/Mods/<ModName>/` and keeps its documentation (`README.md`) and metadata (`version.json`) at `<ModFolder>/`.
2. During `build-mod.ps1`, the script stages `ue4ss/`, strips any local `snapshots/` or `*.log` files, copies `<ModFolder>/README.md` into `ue4ss/Mods/<ModName>/README.md`, and compresses the `ue4ss/` folder into `archives/<ModName>-v<Version>.zip`.
3. Because `ue4ss/Mods/<ModName>/` sits at the root of the `.zip`, **Vortex** automatically recognizes it as a **`UE4SS Mod`** on drag-and-drop.
