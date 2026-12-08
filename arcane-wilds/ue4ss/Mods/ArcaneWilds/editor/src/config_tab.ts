// Arcane Wilds Studio - Mod Settings Tab (modmenu.json + config.txt)
// Reads the exact same modmenu.json schema and config.txt key=value file used by Mod Menu,
// allowing players to view and edit all mod settings directly in Arcane Wilds Studio
// without requiring Mod Menu to be installed.

function parseBoolValue(raw, fallback = false) {
  if (typeof raw === "boolean") return raw;
  if (typeof raw === "number") return raw !== 0;
  if (typeof raw === "string") {
    const lower = raw.trim().toLowerCase();
    if (lower === "true" || lower === "1" || lower === "yes" || lower === "on") return true;
    if (lower === "false" || lower === "0" || lower === "no" || lower === "off") return false;
  }
  return Boolean(fallback);
}

function parseSliderValue(raw, setting) {
  const n = typeof raw === "number" ? raw : parseFloat(String(raw ?? ""));
  if (!Number.isFinite(n)) {
    return typeof setting.default === "number" ? setting.default : (setting.min ?? 0);
  }
  let v = n;
  if (typeof setting.min === "number") v = Math.max(setting.min, v);
  if (typeof setting.max === "number") v = Math.min(setting.max, v);
  return v;
}

export function coerceSettingValue(setting, rawValue) {
  if (!setting || !setting.key) return rawValue;
  if (rawValue === undefined || rawValue === null) {
    return setting.default;
  }
  if (setting.type === "toggle") {
    return parseBoolValue(rawValue, setting.default);
  }
  if (setting.type === "slider") {
    return parseSliderValue(rawValue, setting);
  }
  return String(rawValue);
}

export function valuesEqual(setting, a, b) {
  if (setting.type === "toggle") {
    return Boolean(a) === Boolean(b);
  }
  if (setting.type === "slider") {
    const na = Number(a);
    const nb = Number(b);
    if (!Number.isFinite(na) || !Number.isFinite(nb)) return String(a) === String(b);
    return Math.abs(na - nb) < 1e-6;
  }
  return String(a ?? "") === String(b ?? "");
}

function isReadOnlyHint(setting) {
  const label = String(setting.label || "").toLowerCase();
  return label.includes("(read-only)");
}

const SPELL_PICKER_KEYS = new Set([
  "AirSurgeSpell",
  "AirSurgeHoldSpell",
]);

export class ConfigTab {
  containerEl: any;
  searchEl: any;
  badgeEl: any;
  modeBadgeEl: any;
  getState: any;
  getSpellNames: any;
  onDirty: any;
  filterText: string;

  constructor({ containerEl, searchEl, badgeEl, modeBadgeEl, getState, getSpellNames, onDirty }) {
    this.containerEl = containerEl;
    this.searchEl = searchEl;
    this.badgeEl = badgeEl;
    this.modeBadgeEl = modeBadgeEl;
    this.getState = getState;
    this.getSpellNames = getSpellNames || (() => []);
    this.onDirty = onDirty;
    this.filterText = "";

    this.searchEl?.addEventListener("input", () => {
      this.filterText = (this.searchEl.value || "").trim().toLowerCase();
      this.render();
    });
  }

  getSettingsList() {
    const st = this.getState();
    return Array.isArray(st?.schema?.settings) ? st.schema.settings : [];
  }

  getEditableSettings() {
    return this.getSettingsList().filter((s) => s && s.type !== "header" && s.key);
  }

  getModifiedCount() {
    const st = this.getState();
    const values = st?.values || {};
    let count = 0;
    for (const s of this.getEditableSettings()) {
      if (isReadOnlyHint(s)) continue;
      const cur = values[s.key] !== undefined ? values[s.key] : s.default;
      if (!valuesEqual(s, cur, s.default)) count++;
    }
    return count;
  }

  updateBadges() {
    const editable = this.getEditableSettings();
    if (this.badgeEl) {
      this.badgeEl.textContent = String(editable.length);
    }
    if (this.modeBadgeEl) {
      const st = this.getState();
      const modCount = this.getModifiedCount();
      const fileLabel = st?.configFile || "config.txt";
      this.modeBadgeEl.textContent =
        modCount > 0
          ? `${fileLabel} • ${modCount} customized`
          : `${fileLabel} • All defaults`;
    }
  }

  resetAllToDefaults() {
    const st = this.getState();
    if (!st.values) st.values = {};
    for (const s of this.getEditableSettings()) {
      if (isReadOnlyHint(s)) continue;
      st.values[s.key] = s.default;
    }
    this.onDirty();
    this.render();
  }

  groupSections() {
    const settings = this.getSettingsList();
    const sections = [];
    let current = { title: "General Settings", items: [] };

    for (const item of settings) {
      if (!item) continue;
      if (item.type === "header") {
        if (current.items.length > 0) {
          sections.push(current);
        }
        current = { title: item.label || "Settings", items: [] };
      } else if (item.key) {
        current.items.push(item);
      }
    }
    if (current.items.length > 0) {
      sections.push(current);
    }
    return sections;
  }

  render() {
    if (!this.containerEl) return;
    this.updateBadges();

    const st = this.getState();
    const sections = this.groupSections();
    this.containerEl.innerHTML = "";

    if (sections.length === 0) {
      const empty = document.createElement("div");
      empty.className = "empty-state";
      empty.innerHTML =
        "<strong>No mod settings schema loaded.</strong><br/>" +
        "Start the local server (<code>Launch-ArcaneWilds-Editor.bat</code> or <code>SHIFT + F9</code> in-game) to read <code>modmenu.json</code> and <code>config.txt</code> directly.";
      this.containerEl.appendChild(empty);
      return;
    }

    const q = this.filterText;
    let renderedCount = 0;

    for (const sec of sections) {
      const secMatch = q !== "" && sec.title.toLowerCase().includes(q);
      const visibleItems = sec.items.filter((s) => {
        if (!q || secMatch) return true;
        return (
          String(s.label || "").toLowerCase().includes(q) ||
          String(s.description || "").toLowerCase().includes(q) ||
          String(s.key || "").toLowerCase().includes(q)
        );
      });
      if (visibleItems.length === 0) continue;
      renderedCount += visibleItems.length;

      const card = document.createElement("section");
      card.className = "config-section-card";

      const header = document.createElement("div");
      header.className = "config-section-header";
      const h3 = document.createElement("h3");
      h3.textContent = sec.title;
      const countSpan = document.createElement("span");
      countSpan.className = "config-section-count";
      countSpan.textContent = `${visibleItems.length} setting${visibleItems.length === 1 ? "" : "s"}`;
      header.append(h3, countSpan);
      card.appendChild(header);

      const list = document.createElement("div");
      list.className = "config-rows";

      for (const setting of visibleItems) {
        list.appendChild(this.renderSettingRow(setting, st));
      }

      card.appendChild(list);
      this.containerEl.appendChild(card);
    }

    if (renderedCount === 0) {
      const empty = document.createElement("div");
      empty.className = "empty-state";
      empty.textContent = `No settings match "${this.filterText}".`;
      this.containerEl.appendChild(empty);
    }
  }

  renderSettingRow(setting, st) {
    const readOnly = isReadOnlyHint(setting);
    const curVal =
      st.values && st.values[setting.key] !== undefined
        ? st.values[setting.key]
        : setting.default;
    const isModified = !readOnly && !valuesEqual(setting, curVal, setting.default);

    const row = document.createElement("div");
    row.className = `config-row${isModified ? " config-row-modified" : ""}${readOnly ? " config-row-readonly" : ""}`;

    // Left: label, key, description
    const info = document.createElement("div");
    info.className = "config-row-info";

    const titleLine = document.createElement("div");
    titleLine.className = "config-row-title";

    const labelEl = document.createElement("span");
    labelEl.className = "config-label";
    labelEl.textContent = setting.label || setting.key;
    titleLine.appendChild(labelEl);

    const keyCode = document.createElement("code");
    keyCode.className = "config-key-tag";
    keyCode.textContent = setting.key;
    titleLine.appendChild(keyCode);

    if (isModified) {
      const modPill = document.createElement("span");
      modPill.className = "config-modified-pill";
      modPill.textContent = "Modified";
      titleLine.appendChild(modPill);
    }

    info.appendChild(titleLine);

    if (setting.description) {
      const desc = document.createElement("p");
      desc.className = "config-desc";
      desc.textContent = setting.description;
      info.appendChild(desc);
    }

    // Right: control + reset button
    const controlWrap = document.createElement("div");
    controlWrap.className = "config-row-control";

    const commitValue = (newVal) => {
      st.values[setting.key] = newVal;
      this.onDirty();
      this.updateBadges();
      const nowMod = !readOnly && !valuesEqual(setting, newVal, setting.default);
      row.classList.toggle("config-row-modified", nowMod);
      resetBtn.classList.toggle("hidden", !nowMod);
      let pill = titleLine.querySelector(".config-modified-pill");
      if (nowMod && !pill) {
        pill = document.createElement("span");
        pill.className = "config-modified-pill";
        pill.textContent = "Modified";
        titleLine.appendChild(pill);
      } else if (!nowMod && pill) {
        pill.remove();
      }
    };

    let syncControlVisual: (v?: any) => void = () => {};

    if (setting.type === "toggle") {
      const toggleLabel = document.createElement("label");
      toggleLabel.className = "config-toggle";

      const checkbox = document.createElement("input");
      checkbox.type = "checkbox";
      checkbox.checked = Boolean(curVal);
      checkbox.disabled = readOnly;

      const sliderSpan = document.createElement("span");
      sliderSpan.className = "config-toggle-track";

      const stateText = document.createElement("span");
      stateText.className = "config-toggle-text";
      stateText.textContent = checkbox.checked ? "ON" : "OFF";

      checkbox.addEventListener("change", () => {
        const checked = checkbox.checked;
        stateText.textContent = checked ? "ON" : "OFF";
        commitValue(checked);
      });

      syncControlVisual = (v) => {
        checkbox.checked = Boolean(v);
        stateText.textContent = checkbox.checked ? "ON" : "OFF";
      };

      toggleLabel.append(checkbox, sliderSpan, stateText);
      controlWrap.appendChild(toggleLabel);
    } else if (setting.type === "slider") {
      const sliderWrap = document.createElement("div");
      sliderWrap.className = "config-slider-wrap";

      const min = typeof setting.min === "number" ? setting.min : 0;
      const max = typeof setting.max === "number" ? setting.max : 100;
      const step = typeof setting.step === "number" ? setting.step : 1;

      const range = document.createElement("input");
      range.type = "range";
      range.className = "config-range";
      range.min = String(min);
      range.max = String(max);
      range.step = String(step);
      range.value = String(curVal);
      range.disabled = readOnly;

      const num = document.createElement("input");
      num.type = "number";
      num.className = "input config-number";
      num.min = String(min);
      num.max = String(max);
      num.step = String(step);
      num.value = String(curVal);
      num.disabled = readOnly;

      range.addEventListener("input", () => {
        const v = parseSliderValue(range.value, setting);
        num.value = String(v);
        commitValue(v);
      });

      num.addEventListener("change", () => {
        const v = parseSliderValue(num.value, setting);
        range.value = String(v);
        num.value = String(v);
        commitValue(v);
      });

      syncControlVisual = (v) => {
        range.value = String(v);
        num.value = String(v);
      };

      sliderWrap.append(range, num);
      controlWrap.appendChild(sliderWrap);
    } else if (!readOnly && SPELL_PICKER_KEYS.has(setting.key)) {
      const sel = document.createElement("select");
      sel.className = "select config-text-input";
      const curStr = String(curVal ?? "");
      const spellNames = this.getSpellNames();
      const options = [""];
      for (const name of spellNames) {
        if (!options.includes(name)) options.push(name);
      }
      if (curStr && !options.includes(curStr)) options.push(curStr);

      for (const optVal of options) {
        const opt = document.createElement("option");
        opt.value = optVal;
        opt.textContent = optVal === "" ? "(None / Built-in Launch)" : optVal;
        if (optVal === curStr) opt.selected = true;
        sel.appendChild(opt);
      }
      sel.addEventListener("change", () => {
        commitValue(sel.value);
      });

      syncControlVisual = (v) => {
        sel.value = String(v ?? "");
      };

      controlWrap.appendChild(sel);
    } else {
      const textInput = document.createElement("input");
      textInput.type = "text";
      textInput.className = "input config-text-input";
      textInput.value = String(curVal ?? "");
      textInput.readOnly = readOnly;
      if (readOnly) {
        textInput.title = "Auto-populated by Arcane Wilds at runtime";
      } else {
        textInput.addEventListener("input", () => {
          commitValue(textInput.value);
        });
      }

      syncControlVisual = (v) => {
        textInput.value = String(v ?? "");
      };

      controlWrap.appendChild(textInput);
    }

    const resetBtn = document.createElement("button");
    resetBtn.type = "button";
    resetBtn.className = `btn btn-ghost btn-sm config-reset-btn${isModified ? "" : " hidden"}`;
    resetBtn.title = `Reset to default (${String(setting.default)})`;
    resetBtn.textContent = "↺";
    resetBtn.addEventListener("click", () => {
      syncControlVisual(setting.default);
      commitValue(setting.default);
    });
    controlWrap.appendChild(resetBtn);

    row.append(info, controlWrap);
    return row;
  }
}
