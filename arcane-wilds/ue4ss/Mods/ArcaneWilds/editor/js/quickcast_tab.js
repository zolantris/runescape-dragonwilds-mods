// Arcane Wilds - Quick-Cast Hotkey Tab (Saved to %LOCALAPPDATA%\RSDragonwilds\Saved\Config\ArcaneWilds\user_quick_cast.json)

import { createCombobox } from "./combobox.js";

const MODIFIERS = [
  { value: "BLOCK", label: "BLOCK (RMB / LT)" },
  { value: "RUN", label: "RUN (Shift / L3)" },
  { value: "SPECIAL", label: "SPECIAL (MMB / RB)" },
  { value: "SHIFT", label: "SHIFT" },
  { value: "ALT", label: "ALT" },
  { value: "CTRL", label: "CTRL" },
  { value: "NONE", label: "NONE" },
];

const CTRL_MODIFIERS = [
  { value: "", label: "Controller: Same" },
  { value: "BLOCK", label: "Controller: BLOCK (LT / LB)" },
  { value: "RUN", label: "Controller: RUN (L3)" },
  { value: "SPECIAL", label: "Controller: SPECIAL (RB / RT)" },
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
      { value: "RUN", label: "RUN (Shift / L3)" },
      { value: "SPECIAL", label: "SPECIAL (MMB / RB/RT)" },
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

export class QuickCastTab {
  constructor({ containerEl, modeBadgeEl, catalogStore, getState, onDirty }) {
    this.containerEl = containerEl;
    this.modeBadgeEl = modeBadgeEl;
    this.catalogStore = catalogStore;
    this.getState = getState;
    this.onDirty = onDirty;
  }

  addBinding() {
    const qc = this.getState();
    if (!qc.overrideDefaults) {
      qc.bindings = structuredClone(qc.defaultBindings || []);
      qc.overrideDefaults = true;
    }
    qc.bindings.push({
      enabled: true,
      modifier: "BLOCK",
      keys: [String(qc.bindings.length + 1)],
      target: "",
    });
    this.onDirty();
    this.render();
  }

  render() {
    const qc = this.getState();
    const isCustom = qc.overrideDefaults === true;
    const list = isCustom ? qc.bindings : (qc.defaultBindings || []);

    this.modeBadgeEl.textContent = isCustom
      ? "Custom User Bindings (Persists Across Updates)"
      : "Using Mod Defaults (Edit Any Slot to Customize)";
    this.modeBadgeEl.className = `status-pill ${isCustom ? "status-connected" : "status-schema"}`;

    this.containerEl.innerHTML = "";
    if (!list.length) {
      this.containerEl.innerHTML = `<div class="empty-state"><p>No quick-cast bindings configured. Click <strong>+ Add Binding</strong> to bind a spell to a hotkey.</p></div>`;
      return;
    }

    const hint = document.createElement("div");
    hint.className = "qc-hint";
    hint.innerHTML =
      `<strong>Shared Actions:</strong> <code>RUN</code> (Shift / L3 Stick Down), <code>SPECIAL</code> (MMB / RB / RT) work across both PC &amp; Xbox Controller when Controller Modifier is set to <em>Same</em>. Use <strong>+ Key</strong> to insert thumbstick (<code>GP_L3</code>, <code>GP_R3</code>), face, D-pad, or shared action tokens.`;
    this.containerEl.appendChild(hint);

    const header = document.createElement("div");
    header.className = "qc-row qc-row-header";
    header.innerHTML =
      `<span>On</span><span>Modifier (PC / Shared)</span><span>Controller Override</span><span>Keys (PC / Controller / Shared)</span><span>Target Spell / Combo</span><span></span>`;
    this.containerEl.appendChild(header);

    const ensureUserCopy = () => {
      if (!qc.overrideDefaults) {
        qc.bindings = structuredClone(qc.defaultBindings || []);
        qc.overrideDefaults = true;
      }
    };

    list.forEach((b, idx) => {
      const row = document.createElement("div");
      row.className = "qc-row";
      if (b.enabled === false) row.style.opacity = "0.6";

      const chk = document.createElement("input");
      chk.type = "checkbox";
      chk.checked = b.enabled !== false;
      chk.title = "Enable / Disable binding";
      chk.addEventListener("change", () => {
        ensureUserCopy();
        qc.bindings[idx].enabled = chk.checked;
        this.onDirty();
        this.render();
      });

      const modSel = document.createElement("select");
      modSel.className = "select";
      modSel.title = "PC or Shared modifier (e.g. BLOCK, RUN, SPECIAL)";
      const curMod = b.modifier || "BLOCK";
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
        ensureUserCopy();
        qc.bindings[idx].modifier = modSel.value;
        this.onDirty();
        this.render();
      });

      const ctrlModSel = document.createElement("select");
      ctrlModSel.className = "select";
      ctrlModSel.title = "Optional controller-only modifier override (leave as Same to share BLOCK / RUN / SPECIAL)";
      const curCtrlMod = b.controllerModifier || "";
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
        ensureUserCopy();
        if (ctrlModSel.value) {
          qc.bindings[idx].controllerModifier = ctrlModSel.value;
        } else {
          delete qc.bindings[idx].controllerModifier;
        }
        this.onDirty();
        this.render();
      });

      const keysWrap = document.createElement("div");
      keysWrap.className = "qc-keys-wrap";

      const keysInp = document.createElement("input");
      keysInp.type = "text";
      keysInp.className = "input";
      keysInp.placeholder = "e.g. 1, GP_X, GP_L3, RUN";
      keysInp.value = Array.isArray(b.keys) ? b.keys.join(", ") : String(b.keys || "");
      keysInp.addEventListener("input", () => {
        ensureUserCopy();
        qc.bindings[idx].keys = keysInp.value.split(/[,|;]/).map((k) => k.trim()).filter(Boolean);
        this.onDirty();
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
        ensureUserCopy();
        const existing = Array.isArray(qc.bindings[idx].keys)
          ? [...qc.bindings[idx].keys]
          : String(qc.bindings[idx].keys || "").split(/[,|;]/).map((k) => k.trim()).filter(Boolean);
        if (!existing.some((k) => k.toUpperCase() === picked.toUpperCase())) {
          existing.push(picked);
          qc.bindings[idx].keys = existing;
          keysInp.value = existing.join(", ");
          this.onDirty();
        }
      });

      keysWrap.append(keysInp, keyPicker);

      const targetCombo = createCombobox({
        value: b.target || "",
        placeholder: "Select spell or type combo chain…",
        getOptions: () => this.catalogStore.getComboSpellOptions(""),
        onChange: (val) => {
          ensureUserCopy();
          qc.bindings[idx].target = val;
          this.onDirty();
        },
      });

      const delBtn = document.createElement("button");
      delBtn.type = "button";
      delBtn.className = "btn btn-danger btn-sm";
      delBtn.textContent = "Delete";
      delBtn.addEventListener("click", () => {
        ensureUserCopy();
        qc.bindings.splice(idx, 1);
        this.onDirty();
        this.render();
      });

      row.append(chk, modSel, ctrlModSel, keysWrap, targetCombo, delBtn);
      this.containerEl.appendChild(row);
    });
  }
}
