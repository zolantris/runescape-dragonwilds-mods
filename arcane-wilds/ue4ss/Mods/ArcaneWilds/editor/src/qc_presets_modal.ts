// Arcane Wilds - Quick-Cast Hotkey Presets Modal (Built-in + User-Saved Presets, Merge/Replace with Live Preview & Conflict Detection)

import {
  normalizeMod,
  isGamepadKey,
  getDefaultId,
  parseKeysArray,
} from "./quickcast_tab.js";

function escapeHtml(str) {
  return String(str ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function cleanBindingForPreset(b) {
  const out: Record<string, any> = {
    enabled: b.enabled !== false,
    modifier: normalizeMod(b.modifier || "BLOCK"),
    keys: parseKeysArray(b.keys),
    target: String(b.target || "").trim(),
  };
  if (b.controllerModifier && String(b.controllerModifier).trim()) {
    out.controllerModifier = normalizeMod(b.controllerModifier);
  }
  if (Array.isArray(b.upgrades) && b.upgrades.length > 0) {
    const cleanUps = b.upgrades
      .filter((u) => u && String(u.target || "").trim())
      .map((u) => {
        const uObj: Record<string, any> = { target: String(u.target).trim() };
        if (u.requiredMagicLevel != null && Number(u.requiredMagicLevel) > 0) {
          uObj.requiredMagicLevel = Number(u.requiredMagicLevel);
        }
        if (u.skill && String(u.skill).trim()) {
          uObj.skill = String(u.skill).trim();
        }
        return uObj;
      });
    if (cleanUps.length > 0) out.upgrades = cleanUps;
  }
  return out;
}

export function getBuiltInPresets(defaultBindings = []) {
  const modDefaultClean = (defaultBindings || []).map(cleanBindingForPreset);

  return [
    {
      id: "builtin.mod_defaults_full",
      name: "Mod Defaults (Full Set)",
      description: "All built-in Arcane Wilds combat, special, and utility quick-cast bindings as editable custom rows.",
      builtIn: true,
      bindings: modDefaultClean.length
        ? modDefaultClean
        : [
            { enabled: true, modifier: "BLOCK", keys: ["1", "GP_X"], target: "WaterfallTsunami" },
            { enabled: true, modifier: "BLOCK", keys: ["2", "GP_Y"], target: "AirBlast", upgrades: [{ target: "StormOfArmadyl", requiredMagicLevel: 77 }] },
            { enabled: true, modifier: "BLOCK", keys: ["3", "GP_B"], target: "SurgeDirectional" },
            { enabled: true, modifier: "BLOCK", keys: ["4", "GP_A"], target: "USD_Windstep" },
          ],
    },
    {
      id: "builtin.combat_core",
      name: "Combat Core (BLOCK + SECONDARY)",
      description: "Focused combat layout: Waterfall Tsunami, Storm of Armadyl, Surge, Windstep, plus Secondary specials.",
      builtIn: true,
      bindings: [
        { enabled: true, modifier: "BLOCK", keys: ["1", "GP_X"], target: "WaterfallTsunami" },
        { enabled: true, modifier: "BLOCK", keys: ["2", "GP_Y"], target: "AirBlast", upgrades: [{ target: "StormOfArmadyl", requiredMagicLevel: 77 }] },
        { enabled: true, modifier: "BLOCK", keys: ["3", "GP_B"], target: "SurgeDirectional" },
        { enabled: true, modifier: "BLOCK", keys: ["4", "GP_A"], target: "USD_Windstep" },
        { enabled: true, modifier: "SECONDARY", keys: ["1", "GP_X"], target: "explosion" },
        { enabled: true, modifier: "SECONDARY", keys: ["2", "GP_Y"], target: "DA_Spell_Secondary_Air_HOLD" },
        { enabled: true, modifier: "SECONDARY", keys: ["3", "GP_B"], target: "SaradominStrike" },
        { enabled: true, modifier: "SECONDARY", keys: ["4", "GP_A"], target: "ElementalCataclysm" },
      ],
    },
    {
      id: "builtin.utility_pack",
      name: "Utility Spells Pack",
      description: "Quick-cast utility spells across BLOCK 5-8, RUN, SHIFT, CTRL, and GP_R3 (Chest, Axtral, Splinter, Rocksplosion, Vengeance, Enchant, Teleport, Mending).",
      builtIn: true,
      bindings: [
        { enabled: true, modifier: "BLOCK", keys: ["5", "GP_UP"], target: "USD_AccessPersonalChest" },
        { enabled: true, modifier: "BLOCK", keys: ["6", "GP_RIGHT"], target: "USD_AxtralProjection" },
        { enabled: true, modifier: "BLOCK", keys: ["7", "GP_DOWN"], target: "USD_Splinter" },
        { enabled: true, modifier: "BLOCK", keys: ["8", "GP_LEFT"], target: "USD_Rocksplosion" },
        { enabled: true, modifier: "RUN", keys: ["1", "GP_X"], target: "USD_AxtralProjection" },
        { enabled: true, modifier: "RUN", keys: ["2", "GP_Y"], target: "USD_Splinter" },
        { enabled: true, modifier: "RUN", keys: ["4", "GP_A"], target: "USD_Rocksplosion" },
        { enabled: true, modifier: "RUN", keys: ["5", "GP_DOWN"], target: "USD_Vengeance" },
        { enabled: true, modifier: "SHIFT", keys: ["1", "GP_X"], target: "USD_EnchantWeapon_Fire" },
        { enabled: true, modifier: "NONE", controllerModifier: "GP_R3", keys: ["GP_Y"], target: "USD_HomeTeleport" },
        { enabled: true, modifier: "CTRL", controllerModifier: "GP_R3", keys: ["1", "GP_X"], target: "USD_MagicalMending" },
      ],
    },
    {
      id: "builtin.controller_quick_access",
      name: "Controller Quick-Access (RUN + R3)",
      description: "Controller-oriented bindings using RUN (L3) and GP_R3 modifiers for fast thumbstick-triggered utility casts.",
      builtIn: true,
      bindings: [
        { enabled: true, modifier: "RUN", keys: ["GP_X"], target: "USD_AxtralProjection" },
        { enabled: true, modifier: "RUN", keys: ["GP_Y"], target: "USD_Splinter" },
        { enabled: true, modifier: "RUN", keys: ["GP_A"], target: "USD_Rocksplosion" },
        { enabled: true, modifier: "RUN", keys: ["GP_DOWN"], target: "USD_Vengeance" },
        { enabled: true, modifier: "NONE", controllerModifier: "GP_R3", keys: ["GP_X"], target: "USD_MagicalMending" },
        { enabled: true, modifier: "NONE", controllerModifier: "GP_R3", keys: ["GP_Y"], target: "USD_HomeTeleport" },
      ],
    },
  ];
}

function getBindingChords(binding) {
  const keys = parseKeysArray(binding.keys);
  if (!keys.length) return [];
  const baseMod = normalizeMod(binding.modifier || "BLOCK");
  const ctrlMod = binding.controllerModifier ? normalizeMod(binding.controllerModifier) : baseMod;
  const chords = [];
  const seen = new Set();
  for (const rawK of keys) {
    const nk = rawK.toUpperCase();
    const effMod = isGamepadKey(nk) ? ctrlMod : baseMod;
    const chord = `${effMod} + ${nk}`;
    if (!seen.has(chord)) {
      seen.add(chord);
      chords.push(chord);
    }
  }
  return chords;
}

/**
 * Computes a complete preview of applying a preset in "merge" or "replace" mode,
 * including every resulting hotkey chord conflict (against existing custom bindings,
 * active mod defaults, or within the preset itself).
 */
export function previewQuickCastPreset(currentQc, incomingBindings, { mode = "merge", disableAllDefaults = null } = {}) {
  const existingBindings = Array.isArray(currentQc?.bindings) ? currentQc.bindings : [];
  const presetBindings = Array.isArray(incomingBindings) ? incomingBindings : [];
  const effDisableAll = disableAllDefaults !== null ? disableAllDefaults : currentQc?.disableAllDefaults === true;
  const effOverride = currentQc?.overrideDefaults === true;
  const disabledSet = new Set((currentQc?.disabledDefaults || []).map((x) => String(x).toLowerCase()));

  const byChord = new Map();
  const record = (rowKey, source, binding) => {
    if (!binding || binding.enabled === false) return;
    const chords = getBindingChords(binding);
    const target = String(binding.target || "(unnamed)").trim() || "(unnamed)";
    for (const chord of chords) {
      if (!byChord.has(chord)) byChord.set(chord, []);
      byChord.get(chord).push({ rowKey, source, target });
    }
  };

  if (!effOverride && !effDisableAll) {
    (currentQc?.defaultBindings || []).forEach((b, idx) => {
      if (!b || b.enabled === false) return;
      const id = getDefaultId(b, idx);
      if (disabledSet.has(id.toLowerCase())) return;
      record(`default:${id}`, "Mod Default", b);
    });
  }

  if (mode === "merge") {
    existingBindings.forEach((b, idx) => {
      record(`existing:${idx}`, "Existing Custom", b);
    });
  }

  presetBindings.forEach((b, idx) => {
    record(`incoming:${idx}`, "Incoming Preset", b);
  });

  const conflicts = [];
  const byRowKey = new Map();
  let defaultConflictCount = 0;

  for (const chord of Array.from(byChord.keys()).sort()) {
    const items = byChord.get(chord);
    if (items.length > 1) {
      const hasDefault = items.some((it) => it.source === "Mod Default");
      const hasIncoming = items.some((it) => it.source === "Incoming Preset");
      if (hasDefault && hasIncoming) defaultConflictCount++;
      conflicts.push({ chord, items, hasDefault, hasIncoming });
      for (const it of items) {
        if (!byRowKey.has(it.rowKey)) byRowKey.set(it.rowKey, []);
        byRowKey.get(it.rowKey).push(chord);
      }
    }
  }

  const incomingPreview = presetBindings.map((b, idx) => ({
    binding: b,
    chords: getBindingChords(b),
    conflicts: byRowKey.get(`incoming:${idx}`) || [],
  }));

  return {
    mode,
    incomingCount: presetBindings.length,
    existingCount: existingBindings.length,
    replacedCount: mode === "replace" ? existingBindings.length : 0,
    resultingCount: mode === "replace" ? presetBindings.length : existingBindings.length + presetBindings.length,
    conflicts,
    conflictCount: conflicts.length,
    defaultConflictCount,
    incomingPreview,
  };
}

function formatTargetSummary(b) {
  let html = `<strong>${escapeHtml(b.target || "(unnamed)")}</strong>`;
  if (Array.isArray(b.upgrades) && b.upgrades.length > 0) {
    const ups = b.upgrades
      .filter((u) => u && u.target)
      .map((u) => `→ ${escapeHtml(u.target)}${u.requiredMagicLevel ? ` (Lv ${u.requiredMagicLevel}+)` : ""}`)
      .join(" ");
    if (ups) html += ` <span class="qc-preset-upgrade">${ups}</span>`;
  }
  return html;
}

export class QuickCastPresetsModal {
  modalEl: any;
  titleEl: any;
  bodyEl: any;
  footerEl: any;
  getState: any;
  getUserPresets: any;
  onApplyPreset: any;
  onSaveUserPresets: any;
  activeView: string;
  selectedPresetId: any;
  loadMode: string;
  disableDefaultsOnApply: boolean;
  saveName: string;
  saveDescription: string;
  saveIncludeDefaults: boolean;

  constructor({
    modalEl,
    titleEl,
    bodyEl,
    footerEl,
    closeBtn,
    getState,
    getUserPresets,
    onSaveUserPresets,
    onApplyPreset,
  }) {
    this.modalEl = modalEl;
    this.titleEl = titleEl;
    this.bodyEl = bodyEl;
    this.footerEl = footerEl;
    this.getState = getState;
    this.getUserPresets = getUserPresets;
    this.onSaveUserPresets = onSaveUserPresets;
    this.onApplyPreset = onApplyPreset;

    this.activeView = "load"; // "load" | "save"
    this.selectedPresetId = null;
    this.loadMode = "merge"; // "merge" | "replace"
    this.disableDefaultsOnApply = false;
    this.saveName = "";
    this.saveDescription = "";
    this.saveIncludeDefaults = false;

    closeBtn.addEventListener("click", () => this.close());
    modalEl.addEventListener("click", (e) => {
      if (e.target === modalEl) this.close();
    });
  }

  open(initialView = "load") {
    this.activeView = initialView;
    this.loadMode = "merge";
    const qc = this.getState();
    this.disableDefaultsOnApply = qc?.disableAllDefaults === true;
    this.saveName = "";
    this.saveDescription = "";
    this.saveIncludeDefaults = (qc?.bindings?.length || 0) === 0;

    const allPresets = this._getAllPresets();
    if (!this.selectedPresetId || !allPresets.some((p) => p.id === this.selectedPresetId)) {
      this.selectedPresetId = allPresets[0]?.id || null;
    }

    this.render();
    this.modalEl.classList.remove("hidden");
  }

  close() {
    this.modalEl.classList.add("hidden");
  }

  _getAllPresets() {
    const qc = this.getState();
    const userPresets = (this.getUserPresets() || []).map((p) => ({ ...p, builtIn: false }));
    const builtInPresets = getBuiltInPresets(qc?.defaultBindings || []);
    return [...userPresets, ...builtInPresets];
  }

  _getSelectedPreset() {
    const all = this._getAllPresets();
    return all.find((p) => p.id === this.selectedPresetId) || all[0] || null;
  }

  _collectBindingsToSave() {
    const qc = this.getState();
    const result = [];
    if (this.saveIncludeDefaults && !qc.overrideDefaults && !qc.disableAllDefaults) {
      const disabledSet = new Set((qc.disabledDefaults || []).map((x) => String(x).toLowerCase()));
      (qc.defaultBindings || []).forEach((b, idx) => {
        if (!b || b.enabled === false) return;
        const id = getDefaultId(b, idx);
        if (disabledSet.has(id.toLowerCase())) return;
        result.push(cleanBindingForPreset(b));
      });
    }
    (qc.bindings || []).forEach((b) => {
      if (b) result.push(cleanBindingForPreset(b));
    });
    return result;
  }

  render() {
    this.titleEl.textContent = "Quick-Cast Hotkey Presets";
    this.bodyEl.innerHTML = "";
    this.footerEl.innerHTML = "";

    // View tabs (Load Preset | Save Current as Preset)
    const tabBar = document.createElement("div");
    tabBar.className = "qc-preset-tabs";

    const loadTabBtn = document.createElement("button");
    loadTabBtn.type = "button";
    loadTabBtn.className = `btn btn-sm ${this.activeView === "load" ? "btn-primary" : "btn-ghost"}`;
    loadTabBtn.textContent = "Load Preset (Merge / Replace)";
    loadTabBtn.addEventListener("click", () => {
      this.activeView = "load";
      this.render();
    });

    const saveTabBtn = document.createElement("button");
    saveTabBtn.type = "button";
    saveTabBtn.className = `btn btn-sm ${this.activeView === "save" ? "btn-primary" : "btn-ghost"}`;
    saveTabBtn.textContent = "Save Current as Preset";
    saveTabBtn.addEventListener("click", () => {
      this.activeView = "save";
      this.render();
    });

    tabBar.append(loadTabBtn, saveTabBtn);
    this.bodyEl.appendChild(tabBar);

    if (this.activeView === "load") {
      this._renderLoadView();
    } else {
      this._renderSaveView();
    }
  }

  _renderLoadView() {
    const qc = this.getState();
    const userPresets = (this.getUserPresets() || []).map((p) => ({ ...p, builtIn: false }));
    const builtInPresets = getBuiltInPresets(qc?.defaultBindings || []);
    const selected = this._getSelectedPreset();

    const layout = document.createElement("div");
    layout.className = "qc-preset-layout";

    // Left column: Preset list
    const listCol = document.createElement("div");
    listCol.className = "qc-preset-list";

    const addGroup = (title, items) => {
      const h = document.createElement("div");
      h.className = "qc-preset-group-title";
      h.textContent = title;
      listCol.appendChild(h);

      if (!items.length) {
        const empty = document.createElement("div");
        empty.className = "qc-preset-empty";
        empty.textContent = "No saved presets yet. Switch to 'Save Current as Preset' to create one.";
        listCol.appendChild(empty);
        return;
      }

      items.forEach((p) => {
        const card = document.createElement("div");
        card.className = `qc-preset-card${selected && selected.id === p.id ? " active" : ""}`;
        card.addEventListener("click", () => {
          this.selectedPresetId = p.id;
          this.render();
        });

        const top = document.createElement("div");
        top.className = "qc-preset-card-top";
        top.innerHTML = `<strong>${escapeHtml(p.name)}</strong><span class="count-pill">${(p.bindings || []).length}</span>`;

        if (!p.builtIn) {
          const delBtn = document.createElement("button");
          delBtn.type = "button";
          delBtn.className = "btn btn-danger btn-xs";
          delBtn.textContent = "×";
          delBtn.title = "Delete saved preset";
          delBtn.addEventListener("click", (e) => {
            e.stopPropagation();
            const next = (this.getUserPresets() || []).filter((up) => up.id !== p.id);
            this.onSaveUserPresets(next, `Deleted preset '${p.name}'.`);
            if (this.selectedPresetId === p.id) {
              this.selectedPresetId = null;
            }
            this.render();
          });
          top.appendChild(delBtn);
        }

        card.appendChild(top);
        if (p.description) {
          const desc = document.createElement("div");
          desc.className = "qc-preset-card-desc";
          desc.textContent = p.description;
          card.appendChild(desc);
        }
        listCol.appendChild(card);
      });
    };

    addGroup("Your Saved Presets", userPresets);
    addGroup("Built-In Starter Presets", builtInPresets);

    // Right column: Preview + Conflict check
    const previewCol = document.createElement("div");
    previewCol.className = "qc-preset-preview";

    if (!selected) {
      previewCol.innerHTML = `<div class="qc-preset-empty">Select a preset to preview its bindings.</div>`;
    } else {
      const preview = previewQuickCastPreset(qc, selected.bindings || [], {
        mode: this.loadMode,
        disableAllDefaults: this.disableDefaultsOnApply,
      });

      const header = document.createElement("div");
      header.className = "qc-preset-preview-header";
      header.innerHTML = `
        <div>
          <h4>${escapeHtml(selected.name)}</h4>
          ${selected.description ? `<p class="qc-preset-preview-desc">${escapeHtml(selected.description)}</p>` : ""}
        </div>
      `;

      // Mode & Options bar
      const controls = document.createElement("div");
      controls.className = "qc-preset-controls";

      const modeSel = document.createElement("select");
      modeSel.className = "select";
      modeSel.style.width = "auto";
      modeSel.innerHTML = `
        <option value="merge" ${this.loadMode === "merge" ? "selected" : ""}>Merge with existing custom bindings</option>
        <option value="replace" ${this.loadMode === "replace" ? "selected" : ""}>Replace existing custom bindings</option>
      `;
      modeSel.addEventListener("change", () => {
        this.loadMode = modeSel.value;
        this.render();
      });

      const disableDefLbl = document.createElement("label");
      disableDefLbl.className = "toggle-label";
      disableDefLbl.style.fontSize = "12px";
      const disableDefChk = document.createElement("input");
      disableDefChk.type = "checkbox";
      disableDefChk.checked = this.disableDefaultsOnApply;
      disableDefChk.addEventListener("change", () => {
        this.disableDefaultsOnApply = disableDefChk.checked;
        this.render();
      });
      disableDefLbl.append(disableDefChk, document.createTextNode(" Disable all mod defaults on apply"));

      controls.append(modeSel, disableDefLbl);

      // Summary bar
      const summary = document.createElement("div");
      summary.className = "qc-preset-summary";
      const replaceNote =
        preview.mode === "replace" && preview.replacedCount > 0
          ? `<span class="status-pill status-standalone">Replaces ${preview.replacedCount} existing custom</span>`
          : preview.mode === "merge" && preview.existingCount > 0
            ? `<span class="status-pill status-schema">Keeps ${preview.existingCount} existing custom</span>`
            : "";
      const conflictPill =
        preview.conflictCount > 0
          ? `<span class="status-pill status-error">⚠ ${preview.conflictCount} Conflict${preview.conflictCount === 1 ? "" : "s"}</span>`
          : `<span class="status-pill status-connected">✓ No Conflicts</span>`;
      summary.innerHTML = `
        <span class="status-pill status-schema">+${preview.incomingCount} Incoming</span>
        ${replaceNote}
        <span class="status-pill status-schema">Result: ${preview.resultingCount} Custom</span>
        ${conflictPill}
      `;

      previewCol.append(header, controls, summary);

      // Conflict callout if any
      if (preview.conflictCount > 0) {
        const conflictBox = document.createElement("div");
        conflictBox.className = "qc-conflict-banner";
        const lines = preview.conflicts.map((c) => {
          const who = c.items.map((it) => `<strong>${escapeHtml(it.target)}</strong> <em>(${escapeHtml(it.source)})</em>`).join(" vs ");
          return `<li><code>${escapeHtml(c.chord)}</code> → ${who}</li>`;
        });
        const defHint =
          preview.defaultConflictCount > 0 && !this.disableDefaultsOnApply
            ? `<p class="qc-conflict-desc" style="margin-top:6px;">Tip: Check <strong>Disable all mod defaults on apply</strong> above to avoid overlapping with mod defaults.</p>`
            : "";
        conflictBox.innerHTML = `
          <div class="qc-conflict-title">⚠ ${preview.conflictCount} Hotkey Conflict${preview.conflictCount === 1 ? "" : "s"} After ${this.loadMode === "replace" ? "Replace" : "Merge"}</div>
          <ul class="qc-conflict-list">${lines.join("")}</ul>
          ${defHint}
        `;
        previewCol.appendChild(conflictBox);
      }

      // Bindings preview table
      const tableWrap = document.createElement("div");
      tableWrap.className = "qc-preset-table";
      preview.incomingPreview.forEach(({ binding, conflicts }) => {
        const row = document.createElement("div");
        row.className = `qc-preset-preview-row${conflicts.length ? " qc-preset-row-conflict" : ""}`;
        const modText = binding.controllerModifier
          ? `${escapeHtml(binding.modifier || "BLOCK")} / Ctrl: ${escapeHtml(binding.controllerModifier)}`
          : escapeHtml(binding.modifier || "BLOCK");
        const keysText = escapeHtml(parseKeysArray(binding.keys).join(", "));
        const conflictBadge = conflicts.length
          ? `<span class="qc-conflict-pill">⚠ ${escapeHtml(conflicts.join(", "))}</span>`
          : "";
        row.innerHTML = `
          <span class="qc-readonly-pill">${modText}</span>
          <span class="qc-readonly-pill qc-readonly-mono">${keysText}</span>
          <span class="qc-preset-target-cell">${formatTargetSummary(binding)} ${conflictBadge}</span>
        `;
        tableWrap.appendChild(row);
      });
      previewCol.appendChild(tableWrap);
    }

    layout.append(listCol, previewCol);
    this.bodyEl.appendChild(layout);

    // Footer buttons
    const cancelBtn = document.createElement("button");
    cancelBtn.type = "button";
    cancelBtn.className = "btn btn-ghost";
    cancelBtn.textContent = "Cancel";
    cancelBtn.addEventListener("click", () => this.close());

    const applyBtn = document.createElement("button");
    applyBtn.type = "button";
    applyBtn.className = this.loadMode === "replace" ? "btn btn-danger" : "btn btn-primary";
    applyBtn.textContent = this.loadMode === "replace" ? "Replace Custom Bindings" : "Merge into Custom Bindings";
    applyBtn.disabled = !selected || !(selected.bindings && selected.bindings.length);
    applyBtn.addEventListener("click", () => {
      if (!selected) return;
      this.onApplyPreset({
        preset: selected,
        mode: this.loadMode,
        disableAllDefaults: this.disableDefaultsOnApply,
      });
      this.close();
    });

    this.footerEl.append(cancelBtn, applyBtn);
  }

  _renderSaveView() {
    const bindingsToSave = this._collectBindingsToSave();
    const userPresets = this.getUserPresets() || [];

    const formWrap = document.createElement("div");
    formWrap.className = "qc-preset-save-form";

    const nameField = document.createElement("div");
    nameField.className = "field";
    nameField.innerHTML = `<label for="qc-preset-name-input">Preset Name</label>`;
    const nameInp = document.createElement("input");
    nameInp.id = "qc-preset-name-input";
    nameInp.type = "text";
    nameInp.className = "input";
    nameInp.placeholder = "e.g. Bossing Setup, Controller Farming, Mage Utility";
    nameInp.value = this.saveName;
    nameField.appendChild(nameInp);

    const descField = document.createElement("div");
    descField.className = "field";
    descField.innerHTML = `<label for="qc-preset-desc-input">Description (optional)</label>`;
    const descInp = document.createElement("input");
    descInp.id = "qc-preset-desc-input";
    descInp.type = "text";
    descInp.className = "input";
    descInp.placeholder = "Short note describing this hotkey preset";
    descInp.value = this.saveDescription;
    descField.appendChild(descInp);

    const includeDefLbl = document.createElement("label");
    includeDefLbl.className = "toggle-label";
    const includeDefChk = document.createElement("input");
    includeDefChk.type = "checkbox";
    includeDefChk.checked = this.saveIncludeDefaults;
    includeDefChk.addEventListener("change", () => {
      this.saveIncludeDefaults = includeDefChk.checked;
      this.render();
    });
    includeDefLbl.append(
      includeDefChk,
      document.createTextNode(" Include currently enabled Mod Defaults in this preset")
    );

    const overwriteWarn = document.createElement("div");
    overwriteWarn.className = "qc-preset-overwrite-warn hidden";

    const updateSaveState = () => {
      this.saveName = nameInp.value;
      this.saveDescription = descInp.value;
      const trimmed = this.saveName.trim();
      const existingMatch = userPresets.find((p) => p.name.trim().toLowerCase() === trimmed.toLowerCase());
      if (trimmed && existingMatch) {
        overwriteWarn.classList.remove("hidden");
        overwriteWarn.innerHTML = `<strong>Overwrite Warning:</strong> A saved preset named <code>${escapeHtml(existingMatch.name)}</code> (${(existingMatch.bindings || []).length} bindings) already exists and will be overwritten.`;
      } else {
        overwriteWarn.classList.add("hidden");
        overwriteWarn.innerHTML = "";
      }
      saveBtn.disabled = !trimmed || bindingsToSave.length === 0;
      saveBtn.textContent = existingMatch ? "Overwrite Preset" : "Save Preset";
    };

    nameInp.addEventListener("input", updateSaveState);
    descInp.addEventListener("input", updateSaveState);

    // Preview of bindings to be saved
    const previewHeader = document.createElement("div");
    previewHeader.className = "qc-preset-summary";
    previewHeader.innerHTML = `<span class="status-pill status-schema">Preview: ${bindingsToSave.length} binding${bindingsToSave.length === 1 ? "" : "s"} will be saved</span>`;

    const tableWrap = document.createElement("div");
    tableWrap.className = "qc-preset-table";
    if (!bindingsToSave.length) {
      tableWrap.innerHTML = `<div class="qc-preset-empty">No bindings selected to save. Add custom bindings or check <strong>Include currently enabled Mod Defaults</strong> above.</div>`;
    } else {
      bindingsToSave.forEach((b) => {
        const row = document.createElement("div");
        row.className = "qc-preset-preview-row";
        const modText = b.controllerModifier
          ? `${escapeHtml(b.modifier || "BLOCK")} / Ctrl: ${escapeHtml(b.controllerModifier)}`
          : escapeHtml(b.modifier || "BLOCK");
        row.innerHTML = `
          <span class="qc-readonly-pill">${modText}</span>
          <span class="qc-readonly-pill qc-readonly-mono">${escapeHtml(parseKeysArray(b.keys).join(", "))}</span>
          <span class="qc-preset-target-cell">${formatTargetSummary(b)}</span>
        `;
        tableWrap.appendChild(row);
      });
    }

    formWrap.append(nameField, descField, includeDefLbl, overwriteWarn, previewHeader, tableWrap);
    this.bodyEl.appendChild(formWrap);

    const cancelBtn = document.createElement("button");
    cancelBtn.type = "button";
    cancelBtn.className = "btn btn-ghost";
    cancelBtn.textContent = "Cancel";
    cancelBtn.addEventListener("click", () => this.close());

    const saveBtn = document.createElement("button");
    saveBtn.type = "button";
    saveBtn.className = "btn btn-success";
    saveBtn.textContent = "Save Preset";
    saveBtn.addEventListener("click", () => {
      const trimmed = this.saveName.trim();
      if (!trimmed || !bindingsToSave.length) return;
      const nowIso = new Date().toISOString();
      const next = [...userPresets];
      const existingIdx = next.findIndex((p) => p.name.trim().toLowerCase() === trimmed.toLowerCase());
      const presetObj = {
        id: existingIdx >= 0 ? next[existingIdx].id : `user.${Date.now()}`,
        name: trimmed,
        description: this.saveDescription.trim(),
        savedAt: nowIso,
        bindings: structuredClone(bindingsToSave),
      };
      if (existingIdx >= 0) {
        next[existingIdx] = presetObj;
      } else {
        next.unshift(presetObj);
      }
      this.onSaveUserPresets(next, `Saved preset '${trimmed}' (${bindingsToSave.length} bindings).`);
      this.selectedPresetId = presetObj.id;
      this.activeView = "load";
      this.render();
    });

    this.footerEl.append(cancelBtn, saveBtn);
    updateSaveState();
  }
}
