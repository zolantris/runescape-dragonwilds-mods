// Arcane Wilds - Quick-Cast Hotkey Tab (Saved to %LOCALAPPDATA%\RSDragonwilds\Saved\Config\ArcaneWilds\user_quick_cast.json)

import { createCombobox } from "./combobox.js";

const MODIFIERS = [
  { value: "BLOCK", label: "BLOCK (RMB / LT / LB)" },
  { value: "RUN", label: "RUN (Shift / L3)" },
  { value: "SECONDARY", label: "SECONDARY (MMB / RB)" },
  { value: "SHIFT", label: "SHIFT" },
  { value: "ALT", label: "ALT" },
  { value: "CTRL", label: "CTRL" },
  { value: "NONE", label: "NONE" },
];

const CTRL_MODIFIERS = [
  { value: "", label: "Controller: Same" },
  { value: "BLOCK", label: "Controller: BLOCK (LT / LB)" },
  { value: "RUN", label: "Controller: RUN (L3)" },
  { value: "SECONDARY", label: "Controller: SECONDARY (RB / RT)" },
  { value: "GP_L3", label: "Controller: GP_L3 (Left Stick)" },
  { value: "GP_R3", label: "Controller: GP_R3 (Right Stick)" },
  { value: "GP_LT", label: "Controller: GP_LT" },
  { value: "GP_LB", label: "Controller: GP_LB" },
  { value: "GP_RB", label: "Controller: GP_RB" },
  { value: "GP_RT", label: "Controller: GP_RT" },
  { value: "NONE", label: "Controller: NONE" },
];

const QUICK_KEY_GROUPS = [
  {
    label: "Shared Actions (PC + Controller)",
    items: [
      { value: "BLOCK", label: "BLOCK (RMB / LT / LB)" },
      { value: "RUN", label: "RUN (Shift / L3)" },
      { value: "SECONDARY", label: "SECONDARY (MMB / RB/RT)" },
    ],
  },
  {
    label: "Controller Sticks & Triggers",
    items: [
      { value: "GP_L3", label: "GP_L3 (Left Stick Down)" },
      { value: "GP_R3", label: "GP_R3 (Right Stick Down)" },
      { value: "GP_LB", label: "GP_LB (Left Bumper)" },
      { value: "GP_RB", label: "GP_RB (Right Bumper)" },
      { value: "GP_LT", label: "GP_LT (Left Trigger)" },
      { value: "GP_RT", label: "GP_RT (Right Trigger)" },
    ],
  },
  {
    label: "Controller Face & D-Pad",
    items: [
      { value: "GP_X", label: "GP_X" },
      { value: "GP_Y", label: "GP_Y" },
      { value: "GP_B", label: "GP_B" },
      { value: "GP_A", label: "GP_A" },
      { value: "GP_UP", label: "GP_UP (D-Pad Up)" },
      { value: "GP_RIGHT", label: "GP_RIGHT (D-Pad Right)" },
      { value: "GP_DOWN", label: "GP_DOWN (D-Pad Down)" },
      { value: "GP_LEFT", label: "GP_LEFT (D-Pad Left)" },
    ],
  },
];

export function normalizeMod(m) {
  const up = String(m || "NONE").trim().toUpperCase();
  if (!up || up === "OFF" || up === "FALSE") return "NONE";
  if (up === "RMB" || up === "MODIFIER" || up === "MOD") return "BLOCK";
  if (up === "SPECIAL" || up === "SPECIALACTION" || up === "SPECIAL_ACTION") return "SECONDARY";
  return up;
}

export function isGamepadKey(k) {
  const up = String(k || "").trim().toUpperCase();
  return up.startsWith("GP_") || up.startsWith("GAMEPAD_");
}

export function getDefaultId(b, idx) {
  return String((b && b.id) || `default.${idx + 1}`);
}

export function parseKeysArray(keys) {
  if (Array.isArray(keys)) {
    return keys.map((k) => String(k || "").trim()).filter(Boolean);
  }
  return String(keys || "")
    .split(/[,|;]/)
    .map((k) => k.trim())
    .filter(Boolean);
}

/**
 * Computes active hotkey chord conflicts across all enabled bindings (custom + active defaults).
 * Returns { conflicts: [{ chord, items }], byRowKey: Map<string, string[]> }.
 */
export function detectQuickCastConflicts(qc) {
  const byChord = new Map();
  const disabledSet = new Set((qc.disabledDefaults || []).map((x) => String(x).toLowerCase()));

  const record = (rowKey, source, binding) => {
    const keys = parseKeysArray(binding.keys);
    if (!keys.length) return;
    const baseMod = normalizeMod(binding.modifier || "BLOCK");
    const ctrlMod = binding.controllerModifier ? normalizeMod(binding.controllerModifier) : baseMod;
    const seenInRow = new Set();
    for (const rawK of keys) {
      const nk = rawK.toUpperCase();
      const effMod = isGamepadKey(nk) ? ctrlMod : baseMod;
      const chord = `${effMod} + ${nk}`;
      if (seenInRow.has(chord)) continue;
      seenInRow.add(chord);
      if (!byChord.has(chord)) byChord.set(chord, []);
      byChord.get(chord).push({
        rowKey,
        source,
        target: String(binding.target || "(unnamed)").trim() || "(unnamed)",
      });
    }
  };

  if (!qc.overrideDefaults && !qc.disableAllDefaults) {
    (qc.defaultBindings || []).forEach((b, idx) => {
      if (!b || b.enabled === false) return;
      const id = getDefaultId(b, idx);
      if (disabledSet.has(id.toLowerCase())) return;
      record(`default:${id}`, "Default", b);
    });
  }

  (qc.bindings || []).forEach((b, idx) => {
    if (!b || b.enabled === false) return;
    record(`user:${idx}`, "Custom", b);
  });

  const conflicts = [];
  const byRowKey = new Map();
  const sortedChords = Array.from(byChord.keys()).sort();
  for (const chord of sortedChords) {
    const items = byChord.get(chord);
    if (items.length > 1) {
      conflicts.push({ chord, items });
      for (const it of items) {
        if (!byRowKey.has(it.rowKey)) byRowKey.set(it.rowKey, []);
        byRowKey.get(it.rowKey).push(chord);
      }
    }
  }
  return { conflicts, byRowKey };
}

export class QuickCastTab {
  containerEl: any;
  modeBadgeEl: any;
  catalogStore: any;
  getState: any;
  onDirty: any;
  _conflictBannerEl: any;
  _rowElements: any;

  constructor({ containerEl, modeBadgeEl, catalogStore, getState, onDirty }) {
    this.containerEl = containerEl;
    this.modeBadgeEl = modeBadgeEl;
    this.catalogStore = catalogStore;
    this.getState = getState;
    this.onDirty = onDirty;
    this._rowElements = new Map();
    this._conflictBannerEl = null;
  }

  addBinding() {
    const qc = this.getState();
    if (!Array.isArray(qc.bindings)) qc.bindings = [];
    qc.bindings.push({
      enabled: true,
      modifier: "BLOCK",
      keys: [String(qc.bindings.length + 9)],
      target: "",
    });
    this.onDirty();
    this.render();
  }

  _updateConflictVisuals() {
    const qc = this.getState();
    const { conflicts, byRowKey } = detectQuickCastConflicts(qc);

    if (this._conflictBannerEl) {
      if (!conflicts.length) {
        this._conflictBannerEl.classList.add("hidden");
        this._conflictBannerEl.innerHTML = "";
      } else {
        this._conflictBannerEl.classList.remove("hidden");
        const lines = conflicts.map((c) => {
          const who = c.items.map((it) => `<strong>${this._esc(it.target)}</strong> <em>(${it.source})</em>`).join(" vs ");
          return `<li><code>${this._esc(c.chord)}</code> → ${who}</li>`;
        });
        this._conflictBannerEl.innerHTML = `
          <div class="qc-conflict-title">⚠ ${conflicts.length} Conflicting Quick-Cast Hotkey${conflicts.length === 1 ? "" : "s"} Detected</div>
          <p class="qc-conflict-desc">Multiple enabled bindings share the same key chord. Disable a mod default or change a key/modifier to resolve:</p>
          <ul class="qc-conflict-list">${lines.join("")}</ul>
        `;
      }
    }

    for (const [rowKey, { row, badge }] of this._rowElements.entries()) {
      const rowConflicts = byRowKey.get(rowKey) || [];
      if (rowConflicts.length) {
        row.classList.add("qc-row-conflict");
        badge.classList.remove("hidden");
        badge.textContent = `⚠ Conflict: ${rowConflicts.join(", ")}`;
      } else {
        row.classList.remove("qc-row-conflict");
        badge.classList.add("hidden");
        badge.textContent = "";
      }
    }

    this._updateModeBadge(conflicts.length);
  }

  _updateModeBadge(conflictCount) {
    const qc = this.getState();
    const customCount = (qc.bindings || []).length;
    const disabledCount = (qc.disabledDefaults || []).length;

    if (conflictCount > 0) {
      this.modeBadgeEl.textContent = `⚠ ${conflictCount} Hotkey Conflict${conflictCount === 1 ? "" : "s"}`;
      this.modeBadgeEl.className = "status-pill status-error";
      return;
    }

    if (qc.overrideDefaults) {
      this.modeBadgeEl.textContent = `Legacy Replace Mode (${customCount} Custom)`;
      this.modeBadgeEl.className = "status-pill status-standalone";
    } else if (customCount > 0 || qc.disableAllDefaults || disabledCount > 0) {
      this.modeBadgeEl.textContent = `Layered: Mod Defaults + ${customCount} Custom`;
      this.modeBadgeEl.className = "status-pill status-connected";
    } else {
      this.modeBadgeEl.textContent = "Using Mod Defaults (Add Custom or Toggle Any Default)";
      this.modeBadgeEl.className = "status-pill status-schema";
    }
  }

  _esc(s) {
    return String(s ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  render() {
    const qc = this.getState();
    if (!Array.isArray(qc.bindings)) qc.bindings = [];
    if (!Array.isArray(qc.disabledDefaults)) qc.disabledDefaults = [];
    const defaults = qc.defaultBindings || [];
    const disabledSet = new Set(qc.disabledDefaults.map((x) => String(x).toLowerCase()));

    this._rowElements.clear();
    this.containerEl.innerHTML = "";

    // Conflict warning banner (populated by _updateConflictVisuals)
    const conflictBanner = document.createElement("div");
    conflictBanner.className = "qc-conflict-banner hidden";
    this._conflictBannerEl = conflictBanner;
    this.containerEl.appendChild(conflictBanner);

    // Hint bar
    const hint = document.createElement("div");
    hint.className = "qc-hint";
    hint.innerHTML =
      `<strong>Layered Quick-Cast:</strong> Custom bindings persist alongside mod defaults—toggle individual mod defaults off below or click <strong>Clone</strong> to customize one. <strong>Shared Actions:</strong> <code>BLOCK</code> (RMB / LT / LB), <code>RUN</code> (Shift / L3), <code>SECONDARY</code> (MMB / RB / RT) work across PC &amp; Controller when Controller Modifier is <em>Same</em>.`;
    this.containerEl.appendChild(hint);

    // Legacy overrideDefaults banner
    if (qc.overrideDefaults) {
      const legacyBar = document.createElement("div");
      legacyBar.className = "qc-legacy-banner";
      legacyBar.innerHTML = `<span><strong>Legacy Replace Mode:</strong> This config currently hides mod defaults (<code>overrideDefaults: true</code>).</span>`;
      const switchBtn = document.createElement("button");
      switchBtn.type = "button";
      switchBtn.className = "btn btn-sm btn-secondary";
      switchBtn.textContent = "Show Mod Defaults Alongside Custom";
      switchBtn.addEventListener("click", () => {
        qc.overrideDefaults = false;
        this.onDirty();
        this.render();
      });
      legacyBar.appendChild(switchBtn);
      this.containerEl.appendChild(legacyBar);
    }

    // ── SECTION 1: CUSTOM USER BINDINGS ────────────────────────────────────────
    const customSecHeader = document.createElement("div");
    customSecHeader.className = "qc-section-header";
    customSecHeader.innerHTML = `<h3>Your Custom Quick-Cast Bindings <span class="count-pill">${qc.bindings.length}</span></h3>`;
    this.containerEl.appendChild(customSecHeader);

    if (!qc.bindings.length) {
      const emptyCustom = document.createElement("div");
      emptyCustom.className = "qc-empty-inline";
      emptyCustom.innerHTML = `No custom quick-cast bindings yet. Click <strong>+ Add Binding</strong> above or <strong>Clone</strong> any mod default below.`;
      this.containerEl.appendChild(emptyCustom);
    } else {
      const header = document.createElement("div");
      header.className = "qc-row qc-row-header";
      header.innerHTML =
        `<span>On</span><span>Modifier (PC / Shared)</span><span>Controller Override</span><span>Keys (PC / Controller / Shared)</span><span>Target Spell / Combo</span><span></span>`;
      this.containerEl.appendChild(header);

      qc.bindings.forEach((b, idx) => {
        const rowKey = `user:${idx}`;
        const row = document.createElement("div");
        row.className = "qc-row";
        if (b.enabled === false) row.style.opacity = "0.6";

        const chk = document.createElement("input");
        chk.type = "checkbox";
        chk.checked = b.enabled !== false;
        chk.title = "Enable / Disable custom binding";
        chk.addEventListener("change", () => {
          qc.bindings[idx].enabled = chk.checked;
          this.onDirty();
          this.render();
        });

        const modSel = document.createElement("select");
        modSel.className = "select";
        modSel.title = "PC or Shared modifier (e.g. BLOCK, RUN, SECONDARY)";
        const curMod = b.modifier === "SPECIAL" ? "SECONDARY" : (b.modifier || "BLOCK");
        let modFound = false;
        MODIFIERS.forEach((m) => {
          const opt = document.createElement("option");
          opt.value = m.value;
          opt.textContent = m.label;
          if (m.value === curMod) {
            opt.selected = true;
            modFound = true;
          }
          modSel.appendChild(opt);
        });
        if (!modFound && curMod) {
          const customOpt = document.createElement("option");
          customOpt.value = curMod;
          customOpt.textContent = curMod;
          customOpt.selected = true;
          modSel.appendChild(customOpt);
        }
        modSel.addEventListener("change", () => {
          qc.bindings[idx].modifier = modSel.value;
          this.onDirty();
          this._updateConflictVisuals();
        });

        const ctrlModSel = document.createElement("select");
        ctrlModSel.className = "select";
        ctrlModSel.title = "Optional controller-only modifier override (leave as Same to share BLOCK / RUN / SECONDARY)";
        const curCtrlMod = b.controllerModifier === "SPECIAL" ? "SECONDARY" : (b.controllerModifier || "");
        let ctrlModFound = false;
        CTRL_MODIFIERS.forEach((cm) => {
          const opt = document.createElement("option");
          opt.value = cm.value;
          opt.textContent = cm.label;
          if (cm.value === curCtrlMod) {
            opt.selected = true;
            ctrlModFound = true;
          }
          ctrlModSel.appendChild(opt);
        });
        if (!ctrlModFound && curCtrlMod) {
          const customOpt = document.createElement("option");
          customOpt.value = curCtrlMod;
          customOpt.textContent = `Controller: ${curCtrlMod}`;
          customOpt.selected = true;
          ctrlModSel.appendChild(customOpt);
        }
        ctrlModSel.addEventListener("change", () => {
          if (ctrlModSel.value) {
            qc.bindings[idx].controllerModifier = ctrlModSel.value;
          } else {
            delete qc.bindings[idx].controllerModifier;
          }
          this.onDirty();
          this._updateConflictVisuals();
        });

        const keysWrap = document.createElement("div");
        keysWrap.className = "qc-keys-wrap";

        const keysInp = document.createElement("input");
        keysInp.type = "text";
        keysInp.className = "input";
        keysInp.placeholder = "e.g. 1, GP_X, GP_L3, RUN";
        keysInp.value = Array.isArray(b.keys) ? b.keys.join(", ") : String(b.keys || "");
        keysInp.addEventListener("input", () => {
          qc.bindings[idx].keys = parseKeysArray(keysInp.value);
          this.onDirty();
          this._updateConflictVisuals();
        });

        const keyPicker = document.createElement("select");
        keyPicker.className = "select qc-key-picker";
        keyPicker.title = "Insert a controller button or shared action into Keys";
        const placeholderOpt = document.createElement("option");
        placeholderOpt.value = "";
        placeholderOpt.textContent = "+ Key";
        keyPicker.appendChild(placeholderOpt);
        QUICK_KEY_GROUPS.forEach((grp) => {
          const og = document.createElement("optgroup");
          og.label = grp.label;
          grp.items.forEach((it) => {
            const opt = document.createElement("option");
            opt.value = it.value;
            opt.textContent = it.label;
            og.appendChild(opt);
          });
          keyPicker.appendChild(og);
        });
        keyPicker.addEventListener("change", () => {
          const picked = keyPicker.value;
          keyPicker.value = "";
          if (!picked) return;
          const existing = parseKeysArray(qc.bindings[idx].keys);
          if (!existing.some((k) => k.toUpperCase() === picked.toUpperCase())) {
            existing.push(picked);
            qc.bindings[idx].keys = existing;
            keysInp.value = existing.join(", ");
            this.onDirty();
            this._updateConflictVisuals();
          }
        });

        keysWrap.append(keysInp, keyPicker);

        const targetWrap = document.createElement("div");
        targetWrap.className = "qc-target-wrap";

        const targetCombo = createCombobox({
          value: b.target || "",
          placeholder: "Select spell or type combo chain…",
          getOptions: () => this.catalogStore.getComboSpellOptions(""),
          onChange: (val) => {
            qc.bindings[idx].target = val;
            this.onDirty();
            this._updateConflictVisuals();
          },
        });

        const conflictBadge = document.createElement("div");
        conflictBadge.className = "qc-conflict-pill hidden";

        const upgradesWrap = document.createElement("div");
        upgradesWrap.className = "qc-upgrades-wrap";
        upgradesWrap.style.marginTop = "4px";
        upgradesWrap.style.display = "flex";
        upgradesWrap.style.flexDirection = "column";
        upgradesWrap.style.gap = "4px";

        const upgrades = Array.isArray(b.upgrades) ? b.upgrades : [];
        upgrades.forEach((u, uIdx) => {
          const uRow = document.createElement("div");
          uRow.style.display = "flex";
          uRow.style.alignItems = "center";
          uRow.style.gap = "4px";

          const arrow = document.createElement("span");
          arrow.textContent = "↳ Lv";
          arrow.style.fontSize = "11px";
          arrow.style.opacity = "0.8";

          const lvlInp = document.createElement("input");
          lvlInp.type = "number";
          lvlInp.min = "1";
          lvlInp.className = "input";
          lvlInp.style.width = "58px";
          lvlInp.placeholder = "Auto";
          lvlInp.title = "Required Magic level (leave blank to use spell's own requiredMagicLevel)";
          lvlInp.value = u.requiredMagicLevel != null ? String(u.requiredMagicLevel) : "";
          lvlInp.addEventListener("input", () => {
            const n = parseInt(lvlInp.value, 10);
            if (!Number.isNaN(n) && n > 0) {
              qc.bindings[idx].upgrades[uIdx].requiredMagicLevel = n;
            } else {
              delete qc.bindings[idx].upgrades[uIdx].requiredMagicLevel;
            }
            this.onDirty();
          });

          const uTargetCombo = createCombobox({
            value: u.target || "",
            placeholder: "Upgraded spell or combo…",
            getOptions: () => this.catalogStore.getComboSpellOptions(""),
            onChange: (val) => {
              qc.bindings[idx].upgrades[uIdx].target = val;
              this.onDirty();
            },
          });

          const rmUpgradeBtn = document.createElement("button");
          rmUpgradeBtn.type = "button";
          rmUpgradeBtn.className = "btn btn-danger btn-sm";
          rmUpgradeBtn.textContent = "×";
          rmUpgradeBtn.title = "Remove upgrade tier";
          rmUpgradeBtn.addEventListener("click", () => {
            qc.bindings[idx].upgrades.splice(uIdx, 1);
            if (qc.bindings[idx].upgrades.length === 0) {
              delete qc.bindings[idx].upgrades;
            }
            this.onDirty();
            this.render();
          });

          uRow.append(arrow, lvlInp, uTargetCombo, rmUpgradeBtn);
          upgradesWrap.appendChild(uRow);
        });

        const addUpgradeBtn = document.createElement("button");
        addUpgradeBtn.type = "button";
        addUpgradeBtn.className = "btn btn-secondary btn-sm";
        addUpgradeBtn.style.alignSelf = "flex-start";
        addUpgradeBtn.style.fontSize = "11px";
        addUpgradeBtn.textContent = "+ Upgrade Tier";
        addUpgradeBtn.title = "Add a higher-level spell that replaces the base target once unlocked";
        addUpgradeBtn.addEventListener("click", () => {
          if (!Array.isArray(qc.bindings[idx].upgrades)) qc.bindings[idx].upgrades = [];
          qc.bindings[idx].upgrades.push({ target: "", requiredMagicLevel: 50 });
          this.onDirty();
          this.render();
        });
        upgradesWrap.appendChild(addUpgradeBtn);

        const holdSplitWrap = document.createElement("div");
        holdSplitWrap.className = "qc-hold-split-wrap";
        holdSplitWrap.style.marginTop = "4px";
        holdSplitWrap.style.display = "flex";
        holdSplitWrap.style.alignItems = "center";
        holdSplitWrap.style.gap = "6px";
        holdSplitWrap.style.flexWrap = "wrap";

        const holdLabel = document.createElement("span");
        holdLabel.style.fontSize = "11px";
        holdLabel.style.opacity = "0.75";
        holdLabel.textContent = "Hold:";
        holdLabel.title = "Optional Hold/Channel spell: tap (< threshold) fires the main spell on release; hold (>= threshold) fires this spell instead.";

        const holdThrInput = document.createElement("input");
        holdThrInput.type = "number";
        holdThrInput.min = "50";
        holdThrInput.max = "1000";
        holdThrInput.step = "10";
        holdThrInput.value = String(b.holdThresholdMs ?? 150);
        holdThrInput.title = "Hold threshold in milliseconds (default 150ms)";
        holdThrInput.style.width = "64px";
        holdThrInput.style.display = b.holdTarget ? "" : "none";
        holdThrInput.addEventListener("input", () => {
          const n = parseInt(holdThrInput.value, 10);
          if (!Number.isNaN(n) && n >= 50) {
            qc.bindings[idx].holdThresholdMs = Math.max(50, Math.min(1000, n));
          } else {
            delete qc.bindings[idx].holdThresholdMs;
          }
          this.onDirty();
        });

        const holdMsUnit = document.createElement("span");
        holdMsUnit.style.fontSize = "11px";
        holdMsUnit.style.opacity = "0.7";
        holdMsUnit.textContent = "ms";
        holdMsUnit.style.display = b.holdTarget ? "" : "none";

        const holdCombo = createCombobox({
          value: b.holdTarget || "",
          placeholder: "Optional Hold / Channel spell…",
          getOptions: () => this.catalogStore.getComboSpellOptions(""),
          onChange: (val) => {
            const trimmed = (val || "").trim();
            if (trimmed) {
              qc.bindings[idx].holdTarget = trimmed;
              if (qc.bindings[idx].holdThresholdMs == null) {
                qc.bindings[idx].holdThresholdMs = 150;
                holdThrInput.value = "150";
              }
              holdThrInput.style.display = "";
              holdMsUnit.style.display = "";
            } else {
              delete qc.bindings[idx].holdTarget;
              delete qc.bindings[idx].holdThresholdMs;
              holdThrInput.style.display = "none";
              holdMsUnit.style.display = "none";
            }
            this.onDirty();
          },
        });
        holdCombo.style.flex = "1";
        holdCombo.style.minWidth = "140px";
        holdSplitWrap.append(holdLabel, holdCombo, holdThrInput, holdMsUnit);

        targetWrap.append(targetCombo, holdSplitWrap, upgradesWrap, conflictBadge);

        const actionsCol = document.createElement("div");
        actionsCol.className = "qc-row-actions";

        const upBtn = document.createElement("button");
        upBtn.type = "button";
        upBtn.className = "btn btn-ghost btn-sm";
        upBtn.textContent = "↑";
        upBtn.title = "Move binding up";
        upBtn.disabled = idx === 0;
        upBtn.addEventListener("click", () => {
          if (idx === 0) return;
          [qc.bindings[idx - 1], qc.bindings[idx]] = [qc.bindings[idx], qc.bindings[idx - 1]];
          this.onDirty();
          this.render();
        });

        const downBtn = document.createElement("button");
        downBtn.type = "button";
        downBtn.className = "btn btn-ghost btn-sm";
        downBtn.textContent = "↓";
        downBtn.title = "Move binding down";
        downBtn.disabled = idx >= qc.bindings.length - 1;
        downBtn.addEventListener("click", () => {
          if (idx >= qc.bindings.length - 1) return;
          [qc.bindings[idx + 1], qc.bindings[idx]] = [qc.bindings[idx], qc.bindings[idx + 1]];
          this.onDirty();
          this.render();
        });

        const dupBtn = document.createElement("button");
        dupBtn.type = "button";
        dupBtn.className = "btn btn-ghost btn-sm";
        dupBtn.textContent = "Duplicate";
        dupBtn.title = "Duplicate this binding right below so you can tweak keys or target";
        dupBtn.addEventListener("click", () => {
          const copy = structuredClone(b);
          delete copy.id;
          qc.bindings.splice(idx + 1, 0, copy);
          this.onDirty();
          this.render();
        });

        const delBtn = document.createElement("button");
        delBtn.type = "button";
        delBtn.className = "btn btn-danger btn-sm";
        delBtn.textContent = "Delete";
        delBtn.addEventListener("click", () => {
          qc.bindings.splice(idx, 1);
          this.onDirty();
          this.render();
        });

        actionsCol.append(upBtn, downBtn, dupBtn, delBtn);

        row.append(chk, modSel, ctrlModSel, keysWrap, targetWrap, actionsCol);
        this._rowElements.set(rowKey, { row, badge: conflictBadge });
        this.containerEl.appendChild(row);
      });
    }

    // ── SECTION 2: MOD DEFAULT BINDINGS ────────────────────────────────────────
    if (!qc.overrideDefaults && defaults.length > 0) {
      const defSecHeader = document.createElement("div");
      defSecHeader.className = "qc-section-header qc-section-header-defaults";
      defSecHeader.innerHTML = `<h3>Mod Default Quick-Cast Bindings <span class="count-pill">${defaults.length}</span></h3>`;

      const disableAllLbl = document.createElement("label");
      disableAllLbl.className = "toggle-label";
      const disableAllChk = document.createElement("input");
      disableAllChk.type = "checkbox";
      disableAllChk.checked = qc.disableAllDefaults === true;
      disableAllChk.addEventListener("change", () => {
        qc.disableAllDefaults = disableAllChk.checked;
        this.onDirty();
        this.render();
      });
      disableAllLbl.append(disableAllChk, document.createTextNode(" Disable all mod defaults"));
      defSecHeader.appendChild(disableAllLbl);
      this.containerEl.appendChild(defSecHeader);

      const defHeader = document.createElement("div");
      defHeader.className = "qc-row qc-row-header";
      defHeader.innerHTML =
        `<span>On</span><span>Modifier</span><span>Controller Override</span><span>Keys</span><span>Target Spell / Combo</span><span></span>`;
      this.containerEl.appendChild(defHeader);

      defaults.forEach((b, idx) => {
        const defId = getDefaultId(b, idx);
        const rowKey = `default:${defId}`;
        const isDisabled = qc.disableAllDefaults === true || disabledSet.has(defId.toLowerCase()) || b.enabled === false;

        const row = document.createElement("div");
        row.className = "qc-row qc-row-default";
        if (isDisabled) row.style.opacity = "0.52";

        const chk = document.createElement("input");
        chk.type = "checkbox";
        chk.checked = !isDisabled;
        chk.disabled = qc.disableAllDefaults === true;
        chk.title = isDisabled ? "Enable this mod default binding" : "Disable this mod default binding";
        chk.addEventListener("change", () => {
          const lower = defId.toLowerCase();
          qc.disabledDefaults = (qc.disabledDefaults || []).filter((x) => String(x).toLowerCase() !== lower);
          if (!chk.checked) {
            qc.disabledDefaults.push(defId);
          }
          this.onDirty();
          this.render();
        });

        const modCell = document.createElement("span");
        modCell.className = "qc-readonly-pill";
        modCell.textContent = b.modifier || "BLOCK";

        const ctrlCell = document.createElement("span");
        ctrlCell.className = "qc-readonly-pill qc-readonly-muted";
        ctrlCell.textContent = b.controllerModifier ? `Controller: ${b.controllerModifier}` : "Controller: Same";

        const keysCell = document.createElement("span");
        keysCell.className = "qc-readonly-pill qc-readonly-mono";
        keysCell.textContent = parseKeysArray(b.keys).join(", ");

        const targetWrap = document.createElement("div");
        targetWrap.className = "qc-target-wrap";

        const targetCell = document.createElement("span");
        targetCell.className = "qc-default-target";
        if (Array.isArray(b.upgrades) && b.upgrades.length > 0) {
          const sortedUps = [...b.upgrades].sort((a, c) => (Number(a.requiredMagicLevel) || 0) - (Number(c.requiredMagicLevel) || 0));
          const firstLvl = Number(sortedUps[0]?.requiredMagicLevel) || 0;
          const baseRange = firstLvl > 1 ? ` <span class="qc-lvl-tag">Below Lv ${firstLvl}</span>` : "";
          const upHtml = sortedUps
            .map((u) => {
              const skillName = u.skill ? `${String(u.skill).charAt(0).toUpperCase()}${String(u.skill).slice(1)}` : "Magic";
              const lvlTag = u.requiredMagicLevel ? ` <span class="qc-upgrade-pill">${this._esc(skillName)} ${u.requiredMagicLevel}+</span>` : "";
              return `<span class="qc-upgrade-arrow">→</span> <strong>${this._esc(u.target || "")}</strong>${lvlTag}`;
            })
            .join(" ");
          targetCell.innerHTML = `<strong>${this._esc(b.target || "")}</strong>${baseRange} ${upHtml} <span class="badge-default">Mod Default</span>`;
        } else {
          targetCell.innerHTML = `<strong>${this._esc(b.target || "")}</strong> <span class="badge-default">Mod Default</span>`;
        }

        const conflictBadge = document.createElement("div");
        conflictBadge.className = "qc-conflict-pill hidden";
        targetWrap.append(targetCell, conflictBadge);

        const cloneBtn = document.createElement("button");
        cloneBtn.type = "button";
        cloneBtn.className = "btn btn-secondary btn-sm";
        cloneBtn.title = "Copy into Custom Bindings and disable this default so you can edit it cleanly";
        cloneBtn.textContent = "Clone";
        cloneBtn.addEventListener("click", () => {
          const copy = structuredClone(b);
          delete copy.id;
          copy.enabled = true;
          qc.bindings.push(copy);
          const lower = defId.toLowerCase();
          if (!qc.disabledDefaults.some((x) => String(x).toLowerCase() === lower)) {
            qc.disabledDefaults.push(defId);
          }
          this.onDirty();
          this.render();
        });

        row.append(chk, modCell, ctrlCell, keysCell, targetWrap, cloneBtn);
        this._rowElements.set(rowKey, { row, badge: conflictBadge });
        this.containerEl.appendChild(row);
      });
    }

    this._updateConflictVisuals();
  }
}
