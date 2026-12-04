---
trigger: glob
globs:
  - "arcane-wilds/ue4ss/Mods/ArcaneWilds/editor/**"
  - "arcane-wilds/ue4ss/Mods/ArcaneWilds/schemas/**"
description: Mandatory tab parity and config lifecycle checklist for Arcane Wilds Web Editor tabs and user-configurable JSON files.
---

# Web Editor Tab Parity & Config Standard

Every configurable feature tab in the Arcane Wilds Web Editor (`editor/`) MUST follow the same end-to-end design pattern as `custom_spells`, `combo_rules`, `quick_cast`, and `utility_spells`. Do not ship a tab with only partial persistence or missing import/export controls.

## Mandatory Checklist for Every Configurable Tab

1. **Domain-Scoped Naming (Not Initial-Feature Naming)**
   - Name config files, schemas, and API routes by domain (`utility_spells.json`, `user_utility_spells.json`, `/api/user/utility-spells`), not by a single initial setting (avoid `utility_speeds.json`), so future settings fit cleanly without breaking schemas.

2. **Shipped Defaults + User Override Layer**
   - Ship a default JSON file at `arcane-wilds/ue4ss/Mods/ArcaneWilds/<domain>.json` with `$schema`, `schemaVersion: 1`, and `format: "arcane-wilds.user_<domain>"`.
   - Store user edits in `user/user_<domain>.json` via `editor/server.ps1` (`GET`, `PUT`/`POST`, `DELETE`) with fallback to the shipped default JSON when the user file is absent.
   - Load in Lua (`config_manager.lua`) with precedence: `user/user_<domain>.json` → shipped `<domain>.json` → safe in-code fallback.

3. **Draft-07 JSON Schema & Bundle Schema**
   - Add `schemas/user_<domain>.schema.json` (Draft-07).
   - Register the domain property in `schemas/export_bundle.schema.json`.
   - Confirm `.\mod.ps1 test arcane-wilds` validates all JSON and schema files.

4. **Schema Migrator & Import/Export Parity**
   - Register `CURRENT_VERSIONS`, `FORMAT_IDS`, and `detectKind` in `editor/js/schema_migrator.js`.
   - Show a summary count in `editor/js/io_modal.js` for both standalone and combined bundle imports.
   - Handle both standalone `user_<domain>` and combined `bundle` in `app.js` (`onImport` merge/replace + `exportAndReveal`).

5. **Toolbar Button Parity (`editor/index.html`)**
   - Full-config Bundle import/export lives once in the top header bar (`btn-header-import-bundle` / `btn-header-export-bundle`) — do NOT duplicate `Bundle` buttons per tab.
   - Every configurable tab's `.toolbar-actions` MUST include:
     - **Reset** (`btn-reset-*`)
     - **Import JSON** (`btn-import-*` → `ioModal.open("user_<domain>")`)
     - **`{ } View JSON`** (`btn-view-json-*` → `openJsonViewer("user_<domain>")` so users can always inspect, copy-paste, or download the raw JSON)
     - **Export & Reveal** (`btn-export-*` → `exportAndReveal("user_<domain>")`)
     - **Save** (`btn-save-*` → persists to `user/user_<domain>.json` for live in-game hot-reload)
