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
| **`create-pr.ps1`** | Creates or updates a GitHub PR via `gh` CLI using a local Ollama model (VRAM-aware tier via `ai-ollama-tier.ps1`, default `qwen2.5-coder:14b`) to summarize `origin/<base>...origin/<target>` into `.github/pull_request_template.md`'s **Description** (`✨ User-Facing Changes` + `🛠️ Technical Changes`) and color-coded **Risks** sections. Supports `--squash` (Conventional Commit squash + force-with-lease), parallel per-file map-reduce for large diffs, `.pr-risks/` session risk reports, and `--use-map` for fast re-runs. | `--base`, `--target`, `-u` / `--update`, `--squash`, `--auto-merge`, `--model`, `--title`, `--draft`, `--skip-summary`, `--dry-run`, `-v` / `--verbose`, `--use-map`, `--save-map`, `--map-file` |
| **`ai-commit-msg.ps1`** | Generates concise Conventional Commit messages from staged diffs using `ai-ollama-tier.ps1` (used by `.githooks/prepare-commit-msg` or standalone). Uses per-file map-reduce when staged diffs exceed `24000` chars. | `-CommitMsgFile`, `-CommitSource`, `-Commit` |
| **`ai-ollama-tier.ps1`** | Shared VRAM-aware Ollama GPU/CPU routing helper used by `create-pr.ps1`, `ai-commit-msg.ps1`, and `analyze-crash.ps1`. Accounts for Ollama's own loaded VRAM via `/api/ps`, enforces `num_gpu = 999` + `num_ctx = 8192` on GPU tiers, and provides parallel `Invoke-AiPerFileDiffSummary` map-reduce. | *(Dot-sourced by AI scripts; env: `AI_MAP_CONCURRENCY`, `AI_TIERS_FILE`, `OLLAMA_HOST`)* |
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

# Squash all branch commits into one AI-summarized Conventional Commit, force-push with lease, and create/update PR
.\mod.ps1 pr --squash

# Preview squash commit + PR description + risks with detailed per-file timing/token diagnostics
.\mod.ps1 pr --squash --dry-run --verbose

# Re-test just the top-level squash/PR synthesis in ~3s using the auto-saved .pr-risks/latest-map.txt
.\mod.ps1 pr --squash --dry-run --use-map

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
- **VRAM-aware GPU routing (`qwen2.5-coder:14b`, `num_ctx = 8192`, `num_gpu = 999`)**: `ai-ollama-tier.ps1` inspects free VRAM via `nvidia-smi` and accounts for VRAM already held by Ollama's own warm models via `/api/ps` so consecutive calls stay 100% on GPU without mistaking Ollama for a running game. Keeping `num_ctx = 8192` ensures `qwen2.5-coder:14b` + 4 parallel KV cache slots fit comfortably inside 16 GB VRAM (~12.1 GB) without spilling to CPU; `keep_alive = 0` on the final call frees VRAM immediately afterward.
- **Parallel per-file map-reduce for large diffs**: When a PR or staged diff exceeds `24000` chars across 2+ files, `Invoke-AiPerFileDiffSummary` summarizes each changed file in parallel (auto-scaled concurrency up to `4` on `>= 10 GB` free VRAM, overridable via `$env:AI_MAP_CONCURRENCY`), then passes the combined digest to the top-level squash/PR call so no files are lost to truncation. The map output is automatically cached to gitignored `.pr-risks/latest-map.txt` for instant `--use-map` re-runs.
- **Separate User-Facing & Technical sections**: Both the PR Description (`### ✨ User-Facing Changes` / `### 🛠️ Technical Changes`) and `--squash` commit body consolidate related file changes into punchy, deduplicated bullets so `User-Facing Changes` can be used directly for player/mod release notes.
- **Actionable per-file risk reports (`.pr-risks/`)**: Each per-file worker flags concrete `Medium` or `High` risks with the specific function/line area (filtering out `None`/`Low` noise). When actionable risks are found, a full per-file Markdown table is saved to gitignored `.pr-risks/<timestamp>-<branch>.md` and a warning is printed in the terminal alongside the PR's `## Risks` table (`🔴 High`, `🟡 Medium`, `🟢 Low`).
- **Remote-only diffing & surgical HTML markers**: Non-squash runs diff strictly against `origin/<base>...origin/<target>` (pushing the current branch first). [`.github/pull_request_template.md`](../.github/pull_request_template.md) wraps the AI-managed **Description** and **Risks** blocks in `<!-- AI:DESCRIPTION:START/END -->` and `<!-- AI:RISKS:START/END -->` comments so `-u` / `--update` preserves manual testing notes, checklists, and screenshots.

---

## How Mod Packaging Works
1. Each top-level mod folder keeps its runtime files under `<ModFolder>/ue4ss/Mods/<ModName>/` and keeps its documentation (`README.md`) and metadata (`version.json`) at `<ModFolder>/`.
2. During `build-mod.ps1`, the script stages `ue4ss/`, strips any local `snapshots/` or `*.log` files, copies `<ModFolder>/README.md` into `ue4ss/Mods/<ModName>/README.md`, and compresses the `ue4ss/` folder into `archives/<ModName>-v<Version>.zip`.
3. Because `ue4ss/Mods/<ModName>/` sits at the root of the `.zip`, **Vortex** automatically recognizes it as a **`UE4SS Mod`** on drag-and-drop.
