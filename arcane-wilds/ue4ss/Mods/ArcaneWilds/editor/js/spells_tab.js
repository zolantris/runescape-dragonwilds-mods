// Arcane Wilds - Spells Tab (Custom Spell & Timeline Cue Builder)

import { createCombobox } from "./combobox.js";

const CUE_TYPES = [
  "stamina",
  "surge",
  "vfx",
  "sfx",
  "spell",
  "custom_spell",
  "hit",
  "chainstrike",
  "anim",
  "weaponAnim",
  "targetAnim",
  "actor",
  "decal",
  "shake",
];

const DAMAGE_CLASSES = ["Magical", "Melee", "Ranged", "None"];
const DAMAGE_SCALING_MODES = ["", "full", "staff", "magic", "none"];
const OVERLAP_POLICIES = ["replace", "parallel", "ignore"];
const RUNE_ELEMENTS = ["", "air", "fire", "water", "earth", "blood", "death", "chaos", "law", "nature", "astral"];
const ANIM_SLOTS = ["auto", "FullBody", "Spine", "RightArm", "LeftArm", "Legs", "Pelvis", "Head", "Curves"];

export const SPATIAL_TARGET_OPTIONS = [
  { value: "", label: "(Default)" },
  { value: "player", label: "player — Caster" },
  { value: "impact", label: "impact — Spell Impact / Fallback" },
  { value: "lock", label: "lock — Locked / Aimed Enemy" },
  { value: "hit_targets", label: "hit_targets — Enemies Hit by Previous Cue" },
  { value: "targets", label: "targets — Nearby Enemies" },
  { value: "nearest_enemy", label: "nearest_enemy — Nearest Enemy" },
  { value: "weapon_right", label: "weapon_right — Right Weapon" },
  { value: "weapon_left", label: "weapon_left — Left Weapon" },
  { value: "world", label: "world — World Space" },
  { value: "2d", label: "2d — Non-Spatial / 2D" },
  { value: "forward:", label: "forward:<dist> — In Front of Player" },
  { value: "actor:", label: "actor:<id> — Spawned Actor Cue" },
];

const STATIC_SPATIAL_TARGETS = new Set([
  "player",
  "impact",
  "lock",
  "locked",
  "lockon",
  "auto_target",
  "aim",
  "crosshair",
  "look",
  "aimed_enemy",
  "hit_targets",
  "hit_area",
  "targets",
  "nearest_enemy",
  "weapon_right",
  "weapon_left",
  "weapon",
  "world",
  "2d",
]);

const TARGET_ALIAS_TO_CANONICAL = {
  locked: "lock",
  lockon: "lock",
  auto_target: "lock",
  aim: "lock",
  crosshair: "lock",
  look: "lock",
  aimed_enemy: "lock",
  hit_area: "hit_targets",
  weapon: "weapon_right",
};

export function validateCueTarget(raw) {
  if (raw === undefined || raw === null || String(raw).trim() === "") {
    return { valid: true, mode: "", param: "", canonical: "" };
  }
  const str = String(raw).trim();
  const lower = str.toLowerCase();

  if (STATIC_SPATIAL_TARGETS.has(lower)) {
    const canonical = TARGET_ALIAS_TO_CANONICAL[lower] || lower;
    return { valid: true, mode: canonical, param: "", canonical };
  }

  const fwdMatch = lower.match(/^forward:(-?\d+(?:\.\d+)?)$/);
  if (fwdMatch) {
    return { valid: true, mode: "forward:", param: fwdMatch[1], canonical: `forward:${fwdMatch[1]}` };
  }
  if (lower.startsWith("forward:")) {
    return {
      valid: false,
      mode: "forward:",
      param: str.slice(8),
      error: "forward:<dist> requires a valid number (e.g. forward:250).",
    };
  }

  const actorMatch = str.match(/^actor:([A-Za-z0-9_-]+)$/i);
  if (actorMatch) {
    return { valid: true, mode: "actor:", param: actorMatch[1], canonical: `actor:${actorMatch[1]}` };
  }
  if (lower.startsWith("actor:")) {
    return {
      valid: false,
      mode: "actor:",
      param: str.slice(6),
      error: "actor:<id> requires a non-empty cue ID (letters, numbers, _ or -).",
    };
  }

  return {
    valid: false,
    mode: "__invalid__",
    param: str,
    error: `Unknown target "${str}". Select a valid spatial target from the dropdown.`,
  };
}

export function validateSpellTargets(spellsMap) {
  const errors = [];
  if (!spellsMap || typeof spellsMap !== "object") return errors;
  for (const [spellId, def] of Object.entries(spellsMap)) {
    if (!def || !Array.isArray(def.cues)) continue;
    def.cues.forEach((cue, idx) => {
      if (!cue || cue.target === undefined || cue.target === null || String(cue.target).trim() === "") return;
      const res = validateCueTarget(cue.target);
      if (!res.valid) {
        errors.push({
          spellId,
          cueIndex: idx,
          target: cue.target,
          message: `Spell "${spellId}" cue #${idx + 1}: ${res.error}`,
        });
      }
    });
  }
  return errors;
}

export class SpellsTab {
  constructor({
    listEl,
    editorEl,
    searchInputEl,
    catalogStore,
    getDefaultSpells,
    getUserSpellsState,
    onDirty,
    onWarn,
  }) {
    this.listEl = listEl;
    this.editorEl = editorEl;
    this.searchInputEl = searchInputEl;
    this.catalogStore = catalogStore;
    this.getDefaultSpells = getDefaultSpells;
    this.getUserSpellsState = getUserSpellsState;
    this.onDirty = onDirty;
    this.onWarn = onWarn || (() => {});
    this.selectedId = null;
    this.selectedLayer = "user"; // "user" | "default"
    this.viewMode = "gui"; // "gui" | "json"
    this.filterText = "";
    this.spellModeOverrides = new Map(); // id -> "single" | "timeline"

    this.searchInputEl.addEventListener("input", () => {
      this.filterText = this.searchInputEl.value.trim().toLowerCase();
      this.renderList();
    });
  }

  getSpellMode(id, def) {
    if (this.spellModeOverrides.has(id)) {
      return this.spellModeOverrides.get(id);
    }
    if (def && typeof def.baseSpell === "string" && def.baseSpell.trim() !== "") {
      return "single";
    }
    return "timeline";
  }

  hasBuiltInId(id) {
    const defaults = this.getDefaultSpells() || {};
    const lower = String(id || "").toLowerCase();
    return Object.keys(defaults).some((k) => k.toLowerCase() === lower);
  }

  createSpellFromDefinition(suggestedName, spellDef) {
    const uState = this.getUserSpellsState();
    const spells = uState.spells;
    let baseId = suggestedName || "ComboSpell";
    let candidate = baseId;
    let n = 1;
    while (spells[candidate] || this.hasBuiltInId(candidate)) {
      n++;
      candidate = `${baseId}${n}`;
    }
    spells[candidate] = structuredClone(spellDef);
    this.selectedId = candidate;
    this.selectedLayer = "user";
    this.onDirty();
    this.render();
    return candidate;
  }

  createNewSpell(suggestedName = "") {
    const uState = this.getUserSpellsState();
    const spells = uState.spells;
    let baseId = suggestedName || "MyCustomSpell";
    let candidate = baseId;
    let n = 1;
    while (spells[candidate] || this.hasBuiltInId(candidate)) {
      n++;
      candidate = `${baseId}${n}`;
    }
    spells[candidate] = {
      enabled: true,
      displayName: candidate.replace(/([A-Z])/g, " $1").trim(),
      description: "",
      category: "Air",
      baseSpell: null,
      speed: 1.5,
      clamp: true,
      requiredMagicLevel: 0,
      scaleWithStaff: true,
      damageScaling: "full",
      runeCost: { type: "air", count: 1 },
      timelineDuration: "auto",
      overlapPolicy: "parallel",
      cues: [],
    };
    this.selectedId = candidate;
    this.selectedLayer = "user";
    this.onDirty();
    this.render();
    return candidate;
  }

  cloneDefaultToUser(defaultId, disableOriginal = false) {
    const defaults = this.getDefaultSpells() || {};
    const src = defaults[defaultId];
    if (!src) return null;

    const uState = this.getUserSpellsState();
    let baseId = `My${defaultId}`;
    let candidate = baseId;
    let n = 1;
    while (uState.spells[candidate] || this.hasBuiltInId(candidate)) {
      n++;
      candidate = `${baseId}${n}`;
    }
    const copy = structuredClone(src);
    copy.enabled = true;
    copy.displayName = `${src.displayName || defaultId} (Custom)`;
    uState.spells[candidate] = copy;

    if (disableOriginal) {
      const set = new Set((uState.disabledDefaults || []).map((x) => String(x)));
      set.add(defaultId);
      uState.disabledDefaults = [...set];
    }

    this.selectedId = candidate;
    this.selectedLayer = "user";
    this.onDirty();
    this.render();
    return candidate;
  }

  render() {
    const uState = this.getUserSpellsState();
    const userSpells = uState.spells || {};
    const defaultSpells = this.getDefaultSpells() || {};

    if (this.selectedLayer === "user" && (!this.selectedId || !userSpells[this.selectedId])) {
      const uIds = Object.keys(userSpells);
      const dIds = Object.keys(defaultSpells);
      if (uIds.length) {
        this.selectedId = uIds[0];
        this.selectedLayer = "user";
      } else if (dIds.length) {
        this.selectedId = dIds[0];
        this.selectedLayer = "default";
      } else {
        this.selectedId = null;
      }
    } else if (this.selectedLayer === "default" && (!this.selectedId || !defaultSpells[this.selectedId])) {
      const dIds = Object.keys(defaultSpells);
      this.selectedId = dIds[0] || null;
    }

    this.renderList();
    this.renderEditor();
  }

  getAllMergedSpells() {
    const defaults = this.getDefaultSpells() || {};
    const userSpells = (this.getUserSpellsState() || {}).spells || {};
    const merged = {};
    Object.entries(defaults).forEach(([k, v]) => { merged[k.toLowerCase()] = { id: k, def: v }; });
    Object.entries(userSpells).forEach(([k, v]) => { merged[k.toLowerCase()] = { id: k, def: v }; });
    return merged;
  }

  getCustomSpellOptions() {
    const merged = this.getAllMergedSpells();
    return Object.values(merged)
      .sort((a, b) => a.id.localeCompare(b.id))
      .map(({ id, def }) => ({
        value: id,
        label: def?.displayName ? `${id} — ${def.displayName}` : id,
      }));
  }

  validateAllSpells() {
    const merged = this.getAllMergedSpells();
    const bySpell = new Map();
    const addErr = (keyLower, field, code, message) => {
      if (!bySpell.has(keyLower)) bySpell.set(keyLower, []);
      bySpell.get(keyLower).push({ field, code, message });
    };

    const adj = new Map();
    Object.entries(merged).forEach(([keyLower, { def }]) => {
      const refs = [];
      const cues = Array.isArray(def?.cues) ? def.cues : [];
      cues.forEach((cue, idx) => {
        if (cue && String(cue.type || "").toLowerCase() === "custom_spell") {
          const target = String(cue.asset || "").trim();
          refs.push({ cueIndex: idx, target, targetKey: target.toLowerCase() });
        }
      });
      adj.set(keyLower, refs);

      if (def?.speed !== undefined && def?.speed !== null && (typeof def.speed !== "number" || Number.isNaN(def.speed) || def.speed <= 0)) {
        addErr(keyLower, "speed", "INVALID_RANGE", "Speed must be a positive number.");
      }
      if (Array.isArray(def?.runeCost)) {
        def.runeCost.forEach((rc, rIdx) => {
          const cnt = typeof rc === "object" && rc ? rc.count : 1;
          if (cnt !== undefined && (Number(cnt) < 1 || Number.isNaN(Number(cnt)))) {
            addErr(keyLower, `runeCost[${rIdx}].count`, "INVALID_RANGE", "Rune count must be at least 1.");
          }
        });
      } else if (def?.runeCost && typeof def.runeCost === "object" && def.runeCost.count !== undefined && (Number(def.runeCost.count) < 1 || Number.isNaN(Number(def.runeCost.count)))) {
        addErr(keyLower, "runeCost.count", "INVALID_RANGE", "Rune count must be at least 1.");
      }
      if (def?.requiredMagicLevel !== undefined && (Number(def.requiredMagicLevel) < 0 || Number.isNaN(Number(def.requiredMagicLevel)))) {
        addErr(keyLower, "requiredMagicLevel", "INVALID_RANGE", "Required magic level cannot be negative.");
      }
    });

    const findCyclePath = (startKey, firstTargetKey) => {
      const startName = merged[startKey]?.id || startKey;
      if (firstTargetKey === startKey) return [startName, startName];
      const visited = new Set([startKey]);
      const stack = [startName];
      const dfs = (currKey) => {
        if (currKey === startKey) return true;
        if (visited.has(currKey)) return false;
        visited.add(currKey);
        stack.push(merged[currKey]?.id || currKey);
        for (const ref of adj.get(currKey) || []) {
          if (ref.targetKey && merged[ref.targetKey]) {
            if (ref.targetKey === startKey) {
              stack.push(startName);
              return true;
            }
            if (dfs(ref.targetKey)) return true;
          }
        }
        stack.pop();
        return false;
      };
      return dfs(firstTargetKey) ? stack : null;
    };

    adj.forEach((refs, keyLower) => {
      refs.forEach((ref) => {
        const field = `cues[${ref.cueIndex}].asset`;
        if (!ref.targetKey) {
          addErr(keyLower, field, "EMPTY_REF", "Select a custom spell to invoke.");
        } else if (!merged[ref.targetKey]) {
          addErr(keyLower, field, "MISSING_REF", `Referenced custom spell '${ref.target}' does not exist.`);
        } else {
          const cycle = findCyclePath(keyLower, ref.targetKey);
          if (cycle) {
            addErr(keyLower, field, "CYCLE", `Circular custom_spell reference: ${cycle.join(" → ")}`);
          }
        }
      });
    });

    return bySpell;
  }

  renderList() {
    const uState = this.getUserSpellsState();
    const userSpells = uState.spells || {};
    const defaultSpells = this.getDefaultSpells() || {};
    const disabledSet = new Set((uState.disabledDefaults || []).map((x) => String(x).toLowerCase()));
    const enabledSet = new Set((uState.enabledDefaults || []).map((x) => String(x).toLowerCase()));
    const validationBySpell = this.validateAllSpells();

    this.listEl.innerHTML = "";

    // Group 1: User Custom Spells
    const uHead = document.createElement("div");
    uHead.className = "layer-section-title";
    uHead.innerHTML = `<span>My Custom Spells (${Object.keys(userSpells).length})</span><span class="badge-user">User</span>`;
    this.listEl.appendChild(uHead);

    const userIds = Object.keys(userSpells).sort((a, b) => a.localeCompare(b));
    if (!userIds.length) {
      const empty = document.createElement("div");
      empty.className = "combo-row-meta";
      empty.style.padding = "6px 8px";
      empty.textContent = "Click + New Spell or clone a Mod Default below.";
      this.listEl.appendChild(empty);
    }

    userIds.forEach((id) => {
      const def = userSpells[id];
      if (this.filterText) {
        const hay = `${id} ${def?.displayName || ""} ${def?.category || ""}`.toLowerCase();
        if (!hay.includes(this.filterText)) return;
      }

      const item = document.createElement("div");
      const isSelected = this.selectedLayer === "user" && id === this.selectedId;
      const spellErrs = validationBySpell.get(id.toLowerCase()) || [];
      item.className = `spell-list-item${isSelected ? " active" : ""}${def?.enabled === false ? " disabled" : ""}${spellErrs.length ? " invalid" : ""}`;
      item.addEventListener("click", () => {
        this.selectedId = id;
        this.selectedLayer = "user";
        this.render();
      });

      const left = document.createElement("div");
      const nameEl = document.createElement("div");
      nameEl.className = "spell-item-name";
      nameEl.textContent = def?.displayName || id;
      if (spellErrs.length) {
        const badge = document.createElement("span");
        badge.className = "spell-invalid-badge";
        badge.textContent = "!";
        badge.title = spellErrs.map((e) => e.message).join("\n");
        nameEl.appendChild(badge);
      }
      const subEl = document.createElement("div");
      subEl.className = "spell-item-sub";
      const mode = this.getSpellMode(id, def);
      const cueCount = Array.isArray(def?.cues) ? def.cues.length : 0;
      const modeLabel = mode === "single" ? "Single Spell" : `Combo · ${cueCount} cue(s)`;
      subEl.textContent = `${id} · ${def?.category || "Custom"} · ${modeLabel}`;
      left.append(nameEl, subEl);

      const chk = document.createElement("input");
      chk.type = "checkbox";
      chk.checked = def?.enabled !== false;
      chk.title = "Enable / Disable custom spell";
      chk.addEventListener("click", (e) => e.stopPropagation());
      chk.addEventListener("change", () => {
        def.enabled = chk.checked;
        this.onDirty();
        this.renderList();
      });

      item.append(left, chk);
      this.listEl.appendChild(item);
    });

    // Group 2: Read-Only Mod Default Spells
    const defIds = Object.keys(defaultSpells).sort((a, b) => a.localeCompare(b));
    if (defIds.length) {
      const dHead = document.createElement("div");
      dHead.className = "layer-section-title";
      dHead.style.marginTop = "14px";
      dHead.innerHTML = `<span>Mod Defaults (${defIds.length})</span><span class="badge-builtin">Built-in</span>`;
      this.listEl.appendChild(dHead);

      defIds.forEach((id) => {
        const def = defaultSpells[id];
        if (this.filterText) {
          const hay = `${id} ${def?.displayName || ""} ${def?.category || ""}`.toLowerCase();
          if (!hay.includes(this.filterText)) return;
        }

        const idLower = id.toLowerCase();
        const shippedEnabled = def?.enabled !== false;
        let isEffectivelyOn;
        if (disabledSet.has(idLower)) isEffectivelyOn = false;
        else if (enabledSet.has(idLower)) isEffectivelyOn = true;
        else isEffectivelyOn = shippedEnabled;
        const isSelected = this.selectedLayer === "default" && id === this.selectedId;

        const item = document.createElement("div");
        item.className = `spell-list-item${isSelected ? " active" : ""}${!isEffectivelyOn ? " disabled" : ""}`;
        item.addEventListener("click", () => {
          this.selectedId = id;
          this.selectedLayer = "default";
          this.render();
        });

        const left = document.createElement("div");
        const nameEl = document.createElement("div");
        nameEl.className = "spell-item-name";
        nameEl.textContent = def?.displayName || id;
        const subEl = document.createElement("div");
        subEl.className = "spell-item-sub";
        subEl.textContent = `${id} · ${def?.category || "Built-in"}${!isEffectivelyOn ? " · Off" : ""}`;
        left.append(nameEl, subEl);

        const chk = document.createElement("input");
        chk.type = "checkbox";
        chk.checked = isEffectivelyOn;
        chk.title = "Enable / Disable this built-in mod spell";
        chk.addEventListener("click", (e) => e.stopPropagation());
        chk.addEventListener("change", () => {
          const disSet = new Set((uState.disabledDefaults || []).map((x) => String(x)));
          const enSet = new Set((uState.enabledDefaults || []).map((x) => String(x)));
          for (const x of [...disSet]) { if (x.toLowerCase() === idLower) disSet.delete(x); }
          for (const x of [...enSet]) { if (x.toLowerCase() === idLower) enSet.delete(x); }
          if (chk.checked && !shippedEnabled) {
            enSet.add(id);
          } else if (!chk.checked && shippedEnabled) {
            disSet.add(id);
          }
          uState.disabledDefaults = [...disSet];
          uState.enabledDefaults = [...enSet];
          this.onDirty();
          this.render();
        });

        item.append(left, chk);
        this.listEl.appendChild(item);
      });
    }
  }

  renderViewModeToggle() {
    const wrap = document.createElement("div");
    wrap.className = "view-mode-toggle";
    wrap.setAttribute("role", "group");
    wrap.setAttribute("aria-label", "View mode");

    const guiBtn = document.createElement("button");
    guiBtn.type = "button";
    guiBtn.className = `view-mode-btn${this.viewMode === "gui" ? " active" : ""}`;
    guiBtn.textContent = "GUI";
    guiBtn.addEventListener("click", () => {
      if (this.viewMode === "gui") return;
      this.viewMode = "gui";
      this.renderEditor();
    });

    const jsonBtn = document.createElement("button");
    jsonBtn.type = "button";
    jsonBtn.className = `view-mode-btn${this.viewMode === "json" ? " active" : ""}`;
    jsonBtn.textContent = "JSON";
    jsonBtn.addEventListener("click", () => {
      if (this.viewMode === "json") return;
      this.viewMode = "json";
      this.renderEditor();
    });

    wrap.append(guiBtn, jsonBtn);
    return wrap;
  }

  renderEditor() {
    const uState = this.getUserSpellsState();
    const userSpells = uState.spells || {};
    const defaultSpells = this.getDefaultSpells() || {};
    this.editorEl.innerHTML = "";

    if (!this.selectedId) {
      this.editorEl.innerHTML = `<div class="empty-state"><p>Select a spell on the left or click <strong>+ New Spell</strong> to create one.</p></div>`;
      return;
    }

    const readOnly = this.selectedLayer === "default";
    const id = this.selectedId;
    const def = readOnly ? defaultSpells[id] : userSpells[id];
    if (!def) return;

    if (readOnly) {
      const banner = document.createElement("div");
      banner.className = "readonly-banner";
      banner.innerHTML = `
        <div>
          <span class="badge-builtin">Built-in Mod Spell</span>
          <strong>${escapeHtml(def.displayName || id)}</strong> (<code>${escapeHtml(id)}</code>) is managed by Arcane Wilds so it automatically receives mod updates.
          You can toggle it off on the left, or clone it into <strong>My Custom Spells</strong> to customize your own version.
        </div>
      `;
      const btnGroup = document.createElement("div");
      btnGroup.className = "combo-row-actions";
      btnGroup.appendChild(makeBtn("Clone to My Spells", "btn-primary btn-sm", () => {
        this.cloneDefaultToUser(id, false);
      }));
      btnGroup.appendChild(makeBtn("Clone & Disable Built-in", "btn-secondary btn-sm", () => {
        this.cloneDefaultToUser(id, true);
      }));
      banner.appendChild(btnGroup);
      this.editorEl.appendChild(banner);
    }

    // Header actions
    const topBar = document.createElement("div");
    topBar.className = "toolbar";
    topBar.style.marginBottom = "12px";

    const titleWrap = document.createElement("div");
    titleWrap.innerHTML = `<h3 style="margin:0;font-size:16px;">${escapeHtml(def.displayName || id)}</h3><span class="combo-row-meta">Internal ID: <code>${escapeHtml(id)}</code>${readOnly ? " · Read-Only" : ""}</span>`;

    const topBtns = document.createElement("div");
    topBtns.className = "combo-row-actions";
    topBtns.appendChild(this.renderViewModeToggle());
    if (!readOnly) {
      topBtns.appendChild(makeBtn("Duplicate", "btn-secondary btn-sm", () => {
        let copyId = `${id}Copy`;
        let n = 1;
        while (userSpells[copyId]) copyId = `${id}Copy${++n}`;
        userSpells[copyId] = structuredClone(def);
        userSpells[copyId].displayName = `${def.displayName || id} (Copy)`;
        this.selectedId = copyId;
        this.onDirty();
        this.render();
      }));
      topBtns.appendChild(makeBtn("Delete Spell", "btn-danger btn-sm", () => {
        delete userSpells[id];
        this.spellModeOverrides.delete(id);
        this.selectedId = Object.keys(userSpells)[0] || null;
        this.onDirty();
        this.render();
      }));
    }
    topBar.append(titleWrap, topBtns);
    this.editorEl.appendChild(topBar);

    if (this.viewMode === "json") {
      this.renderSpellJsonView(id, def, readOnly);
      return;
    }

    this.renderSpellGuiForm(id, def, { readOnly, spells: userSpells });
  }

  renderSpellJsonView(id, def, readOnly) {
    const title = readOnly
      ? "Built-in Spell Definition (JSON · Read-Only)"
      : "Custom Spell Definition (JSON Preview)";
    const summaryCard = makeSectionCard(title);
    const header = summaryCard.querySelector("h3");
    const copyBtn = makeBtn("Copy JSON", "btn-secondary btn-xs", () => {
      navigator.clipboard?.writeText(JSON.stringify(def, null, 2));
      copyBtn.textContent = "Copied!";
      setTimeout(() => { copyBtn.textContent = "Copy JSON"; }, 1200);
    });
    header.appendChild(copyBtn);

    const pre = document.createElement("pre");
    pre.className = "json-preview-pre";
    pre.textContent = JSON.stringify(def, null, 2);
    summaryCard.appendChild(pre);
    this.editorEl.appendChild(summaryCard);
  }

  renderSpellGuiForm(id, def, { readOnly = false, spells = {} } = {}) {
    const formHost = readOnly ? document.createElement("fieldset") : document.createDocumentFragment();
    if (readOnly) {
      formHost.disabled = true;
      formHost.className = "readonly-fieldset";
    }

    const spellMode = this.getSpellMode(id, def);
    const isSingle = spellMode === "single";

    // Section 1: Core Properties
    const coreCard = makeSectionCard("Core Properties");

    // Spell Type Selector (Single Spell vs Combo / Multi-Step Timeline)
    const modeRow = document.createElement("div");
    modeRow.className = "spell-type-row";

    const modeLabel = document.createElement("div");
    modeLabel.className = "spell-type-label";
    modeLabel.innerHTML = `<label>Spell Type</label>`;

    const modeToggle = document.createElement("div");
    modeToggle.className = "view-mode-toggle spell-type-toggle";
    modeToggle.setAttribute("role", "group");
    modeToggle.setAttribute("aria-label", "Spell type");

    const singleBtn = document.createElement("button");
    singleBtn.type = "button";
    singleBtn.className = `view-mode-btn${isSingle ? " active" : ""}`;
    singleBtn.textContent = "Single Spell (Base Spell)";
    singleBtn.disabled = readOnly;
    singleBtn.addEventListener("click", () => {
      if (readOnly || isSingle) return;
      this.spellModeOverrides.set(id, "single");
      if (Array.isArray(def.cues) && def.cues.length > 0) {
        def.cues = [];
        this.onWarn("Timeline cues were cleared because Single Spell mode casts a single Base Spell.");
      }
      this.onDirty();
      this.render();
    });

    const timelineBtn = document.createElement("button");
    timelineBtn.type = "button";
    timelineBtn.className = `view-mode-btn${!isSingle ? " active" : ""}`;
    timelineBtn.textContent = "Combo / Multi-Step Timeline";
    timelineBtn.disabled = readOnly;
    timelineBtn.addEventListener("click", () => {
      if (readOnly || !isSingle) return;
      this.spellModeOverrides.set(id, "timeline");
      def.baseSpell = null;
      if (!Array.isArray(def.cues)) def.cues = [];
      this.onDirty();
      this.render();
    });

    modeToggle.append(singleBtn, timelineBtn);

    const modeHint = document.createElement("div");
    modeHint.className = "spell-type-hint";
    modeHint.textContent = isSingle
      ? "Casts one in-game Base Spell with custom speed, rune cost, and scaling. Timeline cues are disabled."
      : "Chains multiple spells, VFX, SFX, hits, and animations on a custom Spell Combo Timeline (no single Base Spell).";

    modeRow.append(modeLabel, modeToggle, modeHint);
    coreCard.appendChild(modeRow);

    const coreGrid = document.createElement("div");
    coreGrid.className = "grid-3";

    // Renameable Spell ID
    const idField = makeTextField("Spell ID (referenced in combos)", id, () => {});
    const idInput = idField.querySelector("input");
    idInput.addEventListener("change", () => {
      const nextId = idInput.value.trim().replace(/[^A-Za-z0-9_]/g, "");
      if (!nextId || nextId === id) {
        idInput.value = id;
        return;
      }
      if (spells[nextId] || this.hasBuiltInId(nextId)) {
        this.onWarn(`Cannot use '${nextId}': that spell ID is already taken or reserved by a built-in mod spell.`);
        idInput.value = id;
        return;
      }
      spells[nextId] = def;
      delete spells[id];
      if (this.spellModeOverrides.has(id)) {
        this.spellModeOverrides.set(nextId, this.spellModeOverrides.get(id));
        this.spellModeOverrides.delete(id);
      }
      this.selectedId = nextId;
      this.onDirty();
      this.render();
    });
    coreGrid.appendChild(idField);

    coreGrid.appendChild(makeTextField("Display Name", def.displayName || "", (v) => {
      def.displayName = v;
      this.onDirty();
      this.renderList();
    }));

    const catField = document.createElement("div");
    catField.className = "field";
    catField.innerHTML = `<label>Category</label>`;
    catField.appendChild(createCombobox({
      value: def.category || "",
      placeholder: "Air, Fire, Water, Earth…",
      getOptions: () => this.catalogStore.getCategoryOptions(),
      onChange: (v) => {
        def.category = v;
        this.onDirty();
        this.renderList();
      },
    }));
    coreGrid.appendChild(catField);

    if (isSingle) {
      const baseSpellField = document.createElement("div");
      baseSpellField.className = "field";
      baseSpellField.innerHTML = `<label>Base Spell (Detected)</label>`;
      baseSpellField.appendChild(createCombobox({
        value: def.baseSpell ?? "",
        placeholder: "Pick an in-game base spell…",
        getOptions: () => this.catalogStore.getDetectedSpellOptions(false),
        onChange: (v) => {
          def.baseSpell = v.trim() === "" ? null : v.trim();
          this.onDirty();
        },
      }));
      coreGrid.appendChild(baseSpellField);
    }

    coreGrid.appendChild(makeNumberField("Cast Speed Multiplier", def.speed ?? 1.0, 0.1, 0.1, (v) => {
      def.speed = v;
      this.onDirty();
    }, false, 10));

    const clampWrap = makeCheckboxField("Speed Clamp (Notify-Safe)", def.clamp === true, (checked) => {
      def.clamp = checked;
      this.onDirty();
    });
    coreGrid.appendChild(clampWrap);

    const isContinuous = def.continuous === true;
    const holdIvWrap = makeNumberField("Hold Repeat Interval (sec)", def.holdInterval ?? 0.35, 0.08, 0.05, (v) => {
      if (v === null || v <= 0) delete def.holdInterval;
      else def.holdInterval = Math.max(0.08, Math.min(10, v));
      this.onDirty();
    }, false, 10);
    holdIvWrap.style.display = isContinuous ? "" : "none";

    const contWrap = makeCheckboxField("Continuous / Hold-to-Channel", isContinuous, (checked) => {
      if (checked) {
        def.continuous = true;
        if (def.holdInterval === undefined || def.holdInterval === null || def.holdInterval <= 0) {
          def.holdInterval = 0.35;
          const inp = holdIvWrap.querySelector("input");
          if (inp) inp.value = "0.35";
        }
        holdIvWrap.style.display = "";
      } else {
        delete def.continuous;
        delete def.holdInterval;
        holdIvWrap.style.display = "none";
      }
      this.onDirty();
    });
    contWrap.title = "When enabled, holding the Quick-Cast or Dodge key continuously repeats this spell every Hold Repeat Interval until released.";
    coreGrid.appendChild(contWrap);
    coreGrid.appendChild(holdIvWrap);

    const costSkills = [
      { value: "", label: "None (Flat Cost)" },
      { value: "Agility", label: "Agility" },
      { value: "Magic", label: "Magic" },
      { value: "Attack", label: "Attack" },
      { value: "Strength", label: "Strength" },
      { value: "Defence", label: "Defence" },
      { value: "Ranged", label: "Ranged" },
      { value: "Runecrafting", label: "Runecrafting" },
    ];
    const hasCostSkill = !!(def.costScalingSkill && def.costScalingSkill !== "none");
    const refundPctWrap = makeNumberField("Max Stamina Refund % (at Lv 99)", def.costMaxRefundPct ?? 50, 0, 5, (v) => {
      if (v === null || v <= 0) delete def.costMaxRefundPct;
      else def.costMaxRefundPct = Math.max(0, Math.min(95, v));
      this.onDirty();
    }, false, 95);
    refundPctWrap.style.display = hasCostSkill ? "" : "none";

    const costSkillWrap = makeSelectField("Stamina Cost Scaling Skill", def.costScalingSkill || "", costSkills, (v) => {
      if (!v) {
        delete def.costScalingSkill;
        delete def.costMaxRefundPct;
        refundPctWrap.style.display = "none";
      } else {
        def.costScalingSkill = v;
        if (def.costMaxRefundPct === undefined || def.costMaxRefundPct === null || def.costMaxRefundPct <= 0) {
          def.costMaxRefundPct = 50;
          const inp = refundPctWrap.querySelector("input");
          if (inp) inp.value = "50";
        }
        refundPctWrap.style.display = "";
      }
      this.onDirty();
    });
    coreGrid.appendChild(costSkillWrap);
    coreGrid.appendChild(refundPctWrap);

    coreCard.appendChild(coreGrid);

    const descField = document.createElement("div");
    descField.className = "field";
    descField.style.marginTop = "10px";
    descField.innerHTML = `<label>Description</label>`;
    const descArea = document.createElement("textarea");
    descArea.className = "textarea";
    descArea.value = def.description || "";
    descArea.addEventListener("input", () => {
      def.description = descArea.value;
      this.onDirty();
    });
    descField.appendChild(descArea);
    coreCard.appendChild(descField);
    formHost.appendChild(coreCard);

    // Section 2: Rune Cost, Progression & Scaling
    const progCard = makeSectionCard("Rune Cost, Progression & Scaling");

    const normalizeRuneList = () => {
      if (Array.isArray(def.runeCost)) {
        return def.runeCost.map((rc) =>
          typeof rc === "string"
            ? { type: rc, count: 1 }
            : { type: (rc && rc.type) || "air", count: Math.max(1, Math.floor(Number(rc && rc.count) || 1)) }
        );
      }
      if (def.runeCost && typeof def.runeCost === "object" && def.runeCost.type) {
        return [{ type: def.runeCost.type, count: Math.max(1, Math.floor(Number(def.runeCost.count) || 1)) }];
      }
      if (typeof def.runeCost === "string" && def.runeCost.trim() !== "") {
        return [{ type: def.runeCost.trim(), count: Math.max(1, Math.floor(Number(def.runeCount) || 1)) }];
      }
      return [];
    };

    const syncRuneList = (list) => {
      delete def.runeCount;
      const cleaned = list.filter((r) => r && r.type && String(r.type).trim() !== "");
      if (cleaned.length === 0) {
        delete def.runeCost;
      } else if (cleaned.length === 1) {
        def.runeCost = { type: cleaned[0].type, count: Math.max(1, Math.floor(Number(cleaned[0].count) || 1)) };
      } else {
        def.runeCost = cleaned.map((r) => ({ type: r.type, count: Math.max(1, Math.floor(Number(r.count) || 1)) }));
      }
      this.onDirty();
    };

    const runeList = normalizeRuneList();
    const nonEmptyRunes = RUNE_ELEMENTS.filter((r) => r !== "");
    const runeSection = document.createElement("div");
    runeSection.style.marginBottom = "12px";

    const runeHead = document.createElement("div");
    runeHead.style.display = "flex";
    runeHead.style.alignItems = "center";
    runeHead.style.justifyContent = "space-between";
    runeHead.style.marginBottom = "6px";
    runeHead.innerHTML = `<label style="font-size:11px;font-weight:600;letter-spacing:0.05em;color:var(--text-muted);text-transform:uppercase;">Rune Costs (${runeList.length})</label>`;
    const addRuneBtn = makeBtn("+ Add Rune", "btn-secondary btn-xs", () => {
      const used = new Set(runeList.map((r) => String(r.type).toLowerCase()));
      const nextType = nonEmptyRunes.find((r) => !used.has(r.toLowerCase())) || "air";
      runeList.push({ type: nextType, count: 1 });
      syncRuneList(runeList);
      this.render();
    });
    runeHead.appendChild(addRuneBtn);
    runeSection.appendChild(runeHead);

    if (runeList.length === 0) {
      const noRuneHint = document.createElement("div");
      noRuneHint.style.fontSize = "12px";
      noRuneHint.style.color = "var(--text-muted)";
      noRuneHint.style.marginBottom = "4px";
      noRuneHint.textContent = "No explicit rune cost (falls back to category rune or free). Click + Add Rune to require one or more runes.";
      runeSection.appendChild(noRuneHint);
    } else {
      runeList.forEach((rc, rIdx) => {
        const row = document.createElement("div");
        row.style.display = "grid";
        row.style.gridTemplateColumns = "1fr 120px auto";
        row.style.gap = "8px";
        row.style.alignItems = "end";
        row.style.marginBottom = "6px";

        const typeField = makeSelectField(rIdx === 0 ? "Rune Type" : "", rc.type, nonEmptyRunes, (v) => {
          runeList[rIdx].type = v;
          syncRuneList(runeList);
        });
        const countField = makeNumberField(rIdx === 0 ? "Count" : "", rc.count, 1, 1, (v) => {
          runeList[rIdx].count = Math.max(1, Math.floor(v || 1));
          syncRuneList(runeList);
        });
        const rmBtn = makeBtn("×", "btn-danger btn-xs", () => {
          runeList.splice(rIdx, 1);
          syncRuneList(runeList);
          this.render();
        });
        rmBtn.title = "Remove rune cost";
        rmBtn.style.height = "34px";
        row.append(typeField, countField, rmBtn);
        runeSection.appendChild(row);
      });
    }
    progCard.appendChild(runeSection);

    const progGrid = document.createElement("div");
    progGrid.className = "grid-4";

    progGrid.appendChild(makeNumberField("Required Magic Level", def.requiredMagicLevel ?? 0, 0, 1, (v) => {
      def.requiredMagicLevel = Math.max(0, Math.floor(v));
      this.onDirty();
    }));

    const effectiveScaling = def.damageScaling || (def.scaleWithStaff === false ? "none" : "full");
    progGrid.appendChild(makeSelectField("Damage Scaling", effectiveScaling, ["full", "staff", "magic", "none"], (v) => {
      def.damageScaling = v;
      def.scaleWithStaff = (v === "full" || v === "staff");
      this.onDirty();
    }));

    progGrid.appendChild(makeSelectField("Overlap Policy", def.overlapPolicy || "replace", OVERLAP_POLICIES, (v) => {
      def.overlapPolicy = v;
      this.onDirty();
    }));

    progGrid.appendChild(makeNumberField("Step Advance At (sec)", def.stepAdvanceAt ?? "", 0, 0.05, (v) => {
      if (v === null) delete def.stepAdvanceAt;
      else def.stepAdvanceAt = v;
      this.onDirty();
    }, true));

    progGrid.appendChild(makeNumberField("Hold Repeat Interval (sec)", def.holdInterval ?? "", 0, 0.05, (v) => {
      if (v === null || v <= 0) delete def.holdInterval;
      else def.holdInterval = v;
      this.onDirty();
    }, true, 10));

    progGrid.appendChild(makeNumberField("Auto-Target Range (cm)", def.autoTarget?.range ?? "", 100, 100, (v) => {
      if (v === null) {
        if (def.autoTarget) delete def.autoTarget.range;
      } else {
        def.autoTarget = def.autoTarget || {};
        def.autoTarget.range = v;
      }
      this.onDirty();
    }, true));

    const balancePreview = document.createElement("div");
    balancePreview.className = "weapon-balance-pill";
    // Staff/Wand speed multipliers were removed (they never affected casting); drop stale values on save.
    delete def.staffSpeedMultiplier;
    delete def.wandSpeedMultiplier;
    const updateBalancePreview = () => {
      const sDmg = def.staffDamageMultiplier ?? 1.0;
      const wDmg = def.wandDamageMultiplier ?? 0.75;
      const wLabel = def.wandDamageMultiplier !== undefined ? `${Number(wDmg).toFixed(2)}x` : `${Number(wDmg).toFixed(2)}x (global)`;
      balancePreview.innerHTML = `<span><strong>Staff:</strong> ${Number(sDmg).toFixed(2)}x dmg</span><span class="weapon-balance-sep">|</span><span><strong>Wand:</strong> ${wLabel} dmg</span>`;
    };

    progGrid.appendChild(makeNumberField("Staff Damage Mult", def.staffDamageMultiplier ?? "", 0.05, 0.05, (v) => {
      if (v === null) delete def.staffDamageMultiplier;
      else def.staffDamageMultiplier = v;
      updateBalancePreview();
      this.onDirty();
    }, true));

    progGrid.appendChild(makeNumberField("Wand Damage Mult", def.wandDamageMultiplier ?? "", 0.05, 0.05, (v) => {
      if (v === null) delete def.wandDamageMultiplier;
      else def.wandDamageMultiplier = v;
      updateBalancePreview();
      this.onDirty();
    }, true));

    progCard.appendChild(progGrid);
    updateBalancePreview();
    progCard.appendChild(balancePreview);
    formHost.appendChild(progCard);

    // Section 3: Spell Combo Timeline (only shown for Combo / Multi-Step Timeline spells)
    if (!isSingle) {
      const cuesCard = makeSectionCard("Spell Combo Timeline (Multi-Step Cues)");
      const cuesHeader = cuesCard.querySelector("h3");
      if (!readOnly) {
        const addCueWrap = document.createElement("div");
        addCueWrap.className = "combo-row-actions";

        const cueTypeSelect = document.createElement("select");
        cueTypeSelect.className = "select";
        cueTypeSelect.style.width = "140px";
        CUE_TYPES.forEach((t) => {
          const opt = document.createElement("option");
          opt.value = t;
          opt.textContent = t;
          cueTypeSelect.appendChild(opt);
        });

        addCueWrap.append(cueTypeSelect, makeBtn("+ Add Cue", "btn-primary btn-xs", () => {
          if (!Array.isArray(def.cues)) def.cues = [];
          def.cues.push(createDefaultCue(cueTypeSelect.value));
          this.onDirty();
          this.render();
        }));
        cuesHeader.appendChild(addCueWrap);
      }

      const timelineHint = document.createElement("div");
      timelineHint.className = "combo-row-meta";
      timelineHint.style.marginBottom = "8px";
      timelineHint.textContent = "Orchestrate multi-step spells by adding timed cues (spell, custom_spell, vfx, sfx, hit, chainstrike, anim…).";
      cuesCard.appendChild(timelineHint);

      const cueGuide = document.createElement("details");
      cueGuide.className = "cue-guide";
      cueGuide.innerHTML = `
        <summary>What do the cue types &amp; timings mean?</summary>
        <div class="cue-guide-grid">
          <div><code>spell</code> — Casts a built-in game spell (e.g. <em>DA_Spell_Primary_Air_04</em>). Enable <strong>Track Impact</strong> to trigger follow-up cues when its projectile hits.</div>
          <div><code>custom_spell</code> — Invokes another one of your custom spells (loops are blocked automatically).</div>
          <div><code>vfx</code> — Plays a visual effect (particles, lightning, fire, explosions).</div>
          <div><code>sfx</code> — Plays a sound effect.</div>
          <div><code>hit</code> — Deals an area-of-effect damage pulse around a target.</div>
          <div><code>chainstrike</code> — Fires a multi-hit barrage that chains between nearby enemies.</div>
      <div><code>stamina</code> — Drains the set amount of player stamina when it fires (any cue can also set an optional Stamina Cost).</div>
      <div><code>surge</code> — Launches the player horizontally (or directionally) with optional zero-gravity hover so you don't lose height in the air.</div>
          <div><code>anim</code> — Plays a casting animation on your character.</div>
          <div><code>weaponAnim</code> — Plays an animation on your equipped staff or wand.</div>
          <div><code>targetAnim</code> — Plays a hit-reaction animation on enemies hit by the spell.</div>
          <div><code>actor</code> — Spawns an in-world blueprint/object.</div>
          <div><code>decal</code> — Projects a ground mark or scorch effect.</div>
          <div><code>shake</code> — Triggers a camera shake for impact feel.</div>
        </div>
        <div class="cue-guide-timing">
          <strong>Timing (AT):</strong>
          <code>@0.00</code> exact seconds from cast start ·
          <code>&gt;id</code> wait until cue <em>id</em> finishes/impacts ·
          <code>&amp;id+0.1</code> run at the same time as cue <em>id</em> (with optional delay).
          <br>
          <strong>Impact Chaining:</strong>
          Give a <code>spell</code> cue an ID (e.g. <code>proj</code>) and enable <strong>Track Impact</strong>, then set later <code>hit</code>, <code>vfx</code>, <code>sfx</code>, <code>targetAnim</code>, <code>decal</code>, <code>actor</code>, <code>shake</code>, or <code>chainstrike</code> cues to <code>At: &gt;proj</code> and <code>Target: impact</code>.
        </div>
      `;
      cuesCard.appendChild(cueGuide);

      const cuesList = document.createElement("div");
      cuesList.className = "cues-list";
      const cues = Array.isArray(def.cues) ? def.cues : [];

      if (cues.length === 0) {
        const empty = document.createElement("div");
        empty.className = "combo-row-meta";
        empty.textContent = readOnly
          ? "This built-in spell has no timeline cues."
          : "No timeline cues yet. Pick a cue type (spell, vfx, sfx, hit, anim, chainstrike…) and click + Add Cue.";
        cuesList.appendChild(empty);
      } else {
        const validationBySpell = this.validateAllSpells();
        const spellErrs = validationBySpell.get(String(this.selectedId || "").toLowerCase()) || [];
        cues.forEach((cue, cIdx) => {
          cuesList.appendChild(this.renderCueCard(def, cue, cIdx, { readOnly, spellErrors: spellErrs }));
        });
      }

      cuesCard.appendChild(cuesList);
      formHost.appendChild(cuesCard);
    }
    this.editorEl.appendChild(formHost);
  }

  renderCueCard(def, cue, cIdx, { readOnly = false, spellErrors = [] } = {}) {
    const isEnabled = cue.enabled !== false;
    const card = document.createElement("div");
    card.className = "cue-card" + (isEnabled ? "" : " disabled");

    const head = document.createElement("div");
    head.className = "cue-header";

    const left = document.createElement("div");
    left.className = "combo-row-actions";

    const enableWrap = document.createElement("label");
    enableWrap.className = "cue-enable-toggle";
    enableWrap.title = "Enable or temporarily skip this cue without deleting it";
    const enableCb = document.createElement("input");
    enableCb.type = "checkbox";
    enableCb.checked = isEnabled;
    enableCb.disabled = readOnly;
    enableCb.addEventListener("change", () => {
      if (enableCb.checked) delete cue.enabled;
      else cue.enabled = false;
      this.onDirty();
      this.render();
    });
    enableWrap.appendChild(enableCb);
    left.appendChild(enableWrap);

    const badge = document.createElement("span");
    badge.className = "cue-type-badge";
    badge.textContent = `#${cIdx + 1} ${cue.type}` + (isEnabled ? "" : " (SKIPPED)");
    left.appendChild(badge);

    if (!readOnly) {
      const right = document.createElement("div");
      right.className = "combo-row-actions";
      const upBtn = makeBtn("↑", "btn-ghost btn-xs", () => {
        if (cIdx === 0) return;
        [def.cues[cIdx - 1], def.cues[cIdx]] = [def.cues[cIdx], def.cues[cIdx - 1]];
        this.onDirty();
        this.render();
      });
      upBtn.disabled = cIdx === 0;
      const downBtn = makeBtn("↓", "btn-ghost btn-xs", () => {
        if (cIdx >= def.cues.length - 1) return;
        [def.cues[cIdx + 1], def.cues[cIdx]] = [def.cues[cIdx], def.cues[cIdx + 1]];
        this.onDirty();
        this.render();
      });
      downBtn.disabled = cIdx >= def.cues.length - 1;
      const delBtn = makeBtn("Delete", "btn-danger btn-xs", () => {
        def.cues.splice(cIdx, 1);
        this.onDirty();
        this.render();
      });
      right.append(upBtn, downBtn, delBtn);
      head.append(left, right);
    } else {
      head.append(left);
    }
    card.appendChild(head);

    const grid = document.createElement("div");
    grid.className = "grid-4";

    // Structured timing picker (replaces error-prone raw '@0.00 / & / >id' string entry)
    const earlierIds = [];
    for (let i = 0; i < cIdx; i++) {
      const prev = def.cues[i];
      if (prev && typeof prev.id === "string" && prev.id.trim() !== "") {
        earlierIds.push({ id: prev.id.trim(), label: `#${i + 1} ${prev.type} (${prev.id.trim()})` });
      }
    }

    const rawAt = String(cue.at ?? "@0.00").trim();
    let atMode = "time";
    let atTimeSec = 0;
    let selectedCueIds = [];
    let atOffsetSec = 0;

    if (rawAt === "&" || rawAt.startsWith("&+")) {
      atMode = "with_prev";
      atOffsetSec = rawAt.startsWith("&+") ? (parseFloat(rawAt.slice(2)) || 0) : 0;
    } else if (rawAt === ">" || rawAt.startsWith(">+")) {
      atMode = "after_prev";
      atOffsetSec = rawAt.startsWith(">+") ? (parseFloat(rawAt.slice(2)) || 0) : 0;
    } else if (rawAt.startsWith(">")) {
      atMode = "after_cue";
      const m = rawAt.match(/^>([A-Za-z0-9_,-]+)(?:\+([0-9.]+))?$/);
      if (m) {
        selectedCueIds = m[1].split(",").map((s) => s.trim()).filter(Boolean);
        atOffsetSec = m[2] ? (parseFloat(m[2]) || 0) : 0;
      }
    } else {
      atMode = "time";
      atTimeSec = parseFloat(rawAt.replace(/^@/, "")) || 0;
    }

    const rebuildAtString = () => {
      if (atMode === "time") {
        cue.at = `@${Number(atTimeSec || 0).toFixed(2)}`;
      } else if (atMode === "with_prev") {
        cue.at = atOffsetSec > 0 ? `&+${Number(atOffsetSec).toFixed(2)}` : "&";
      } else if (atMode === "after_prev") {
        cue.at = atOffsetSec > 0 ? `>+${Number(atOffsetSec).toFixed(2)}` : ">";
      } else if (atMode === "after_cue") {
        const refs = selectedCueIds.length > 0 ? selectedCueIds : (earlierIds[0] ? [earlierIds[0].id] : []);
        if (refs.length > 0) {
          const joined = refs.join(",");
          cue.at = atOffsetSec > 0 ? `>${joined}+${Number(atOffsetSec).toFixed(2)}` : `>${joined}`;
        } else {
          cue.at = ">";
        }
      }
      this.onDirty();
    };

    const timingWrap = document.createElement("div");
    timingWrap.className = "field";
    const timingLbl = document.createElement("label");
    timingLbl.textContent = "When To Fire";
    timingWrap.appendChild(timingLbl);

    const timingRow = document.createElement("div");
    timingRow.style.display = "flex";
    timingRow.style.gap = "6px";
    timingRow.style.alignItems = "center";

    const modeSel = document.createElement("select");
    modeSel.className = "select";
    modeSel.disabled = readOnly;
    modeSel.style.flex = "1 1 auto";
    const modeOpts = [
      { value: "time", label: "At Time (@)" },
      { value: "after_cue", label: "After Cue (>id)" },
      { value: "with_prev", label: "With Previous (&)" },
      { value: "after_prev", label: "After Previous (>)" }
    ];
    for (const o of modeOpts) {
      const opt = document.createElement("option");
      opt.value = o.value;
      opt.textContent = o.label;
      if (o.value === atMode) opt.selected = true;
      modeSel.appendChild(opt);
    }
    modeSel.addEventListener("change", () => {
      atMode = modeSel.value;
      if (atMode === "after_cue") {
        selectedCueIds = selectedCueIds.filter((id) => earlierIds.some((e) => e.id === id));
        if (selectedCueIds.length === 0 && earlierIds[0]) {
          selectedCueIds = [earlierIds[0].id];
        }
      }
      rebuildAtString();
      this.render();
    });
    timingRow.appendChild(modeSel);

    if (atMode === "time") {
      const secInput = document.createElement("input");
      secInput.className = "input";
      secInput.type = "number";
      secInput.step = "0.05";
      secInput.min = "0";
      secInput.value = String(atTimeSec);
      secInput.disabled = readOnly;
      secInput.style.width = "76px";
      secInput.style.flexShrink = "0";
      secInput.title = "Seconds after cast start";
      secInput.addEventListener("input", () => {
        atTimeSec = Math.max(0, parseFloat(secInput.value) || 0);
        rebuildAtString();
      });
      timingRow.appendChild(secInput);
    } else if (atMode === "after_cue") {
      const offInput = document.createElement("input");
      offInput.className = "input";
      offInput.type = "number";
      offInput.step = "0.05";
      offInput.min = "0";
      offInput.value = String(atOffsetSec);
      offInput.disabled = readOnly;
      offInput.style.width = "68px";
      offInput.style.flexShrink = "0";
      offInput.title = "Optional extra delay (sec) after each selected cue finishes";
      offInput.placeholder = "+0s";
      offInput.addEventListener("input", () => {
        atOffsetSec = Math.max(0, parseFloat(offInput.value) || 0);
        rebuildAtString();
      });
      timingRow.appendChild(offInput);
    } else {
      const offInput = document.createElement("input");
      offInput.className = "input";
      offInput.type = "number";
      offInput.step = "0.05";
      offInput.min = "0";
      offInput.value = String(atOffsetSec);
      offInput.disabled = readOnly;
      offInput.style.width = "68px";
      offInput.style.flexShrink = "0";
      offInput.title = "Optional extra delay (sec)";
      offInput.placeholder = "+0s";
      offInput.addEventListener("input", () => {
        atOffsetSec = Math.max(0, parseFloat(offInput.value) || 0);
        rebuildAtString();
      });
      timingRow.appendChild(offInput);
    }

    timingWrap.appendChild(timingRow);

    if (atMode === "after_cue") {
      const multiBox = document.createElement("div");
      multiBox.style.display = "flex";
      multiBox.style.flexWrap = "wrap";
      multiBox.style.gap = "6px";
      multiBox.style.marginTop = "5px";

      if (earlierIds.length === 0) {
        const hint = document.createElement("span");
        hint.style.fontSize = "11px";
        hint.style.color = "var(--text-muted)";
        hint.textContent = "Add a Cue ID to an earlier cue above to select it here.";
        multiBox.appendChild(hint);
      } else {
        const selectedSet = new Set(selectedCueIds);
        for (const e of earlierIds) {
          const pill = document.createElement("label");
          pill.style.display = "inline-flex";
          pill.style.alignItems = "center";
          pill.style.gap = "4px";
          pill.style.padding = "2px 8px";
          pill.style.borderRadius = "99px";
          pill.style.fontSize = "12px";
          pill.style.textTransform = "none";
          pill.style.letterSpacing = "normal";
          pill.style.color = "var(--text)";
          pill.style.border = "1px solid var(--border)";
          pill.style.background = selectedSet.has(e.id) ? "var(--surface-3)" : "var(--surface-2)";
          pill.style.cursor = readOnly ? "default" : "pointer";
          const cb = document.createElement("input");
          cb.type = "checkbox";
          cb.checked = selectedSet.has(e.id);
          cb.disabled = readOnly;
          cb.addEventListener("change", () => {
            if (cb.checked) selectedSet.add(e.id);
            else selectedSet.delete(e.id);
            selectedCueIds = earlierIds.map((x) => x.id).filter((id) => selectedSet.has(id));
            rebuildAtString();
            this.render();
          });
          pill.append(cb, document.createTextNode(e.label));
          multiBox.appendChild(pill);
        }
      }
      timingWrap.appendChild(multiBox);
    }

    if (atMode === "after_cue" || cue.target === "impact" || cue.requireImpact === true) {
      const reqWrap = document.createElement("label");
      reqWrap.style.display = "inline-flex";
      reqWrap.style.alignItems = "center";
      reqWrap.style.gap = "6px";
      reqWrap.style.marginTop = "4px";
      reqWrap.style.fontSize = "12px";
      reqWrap.style.textTransform = "none";
      reqWrap.style.letterSpacing = "normal";
      reqWrap.style.color = "var(--text)";
      reqWrap.style.cursor = "pointer";
      reqWrap.title = "Cancel/skip this cue if the tracked projectile times out without an actual impact";
      const reqCb = document.createElement("input");
      reqCb.type = "checkbox";
      reqCb.checked = cue.requireImpact === true;
      reqCb.disabled = readOnly;
      reqCb.addEventListener("change", () => {
        if (reqCb.checked) cue.requireImpact = true;
        else delete cue.requireImpact;
        this.onDirty();
      });
      reqWrap.append(reqCb, document.createTextNode("Cancel if no impact"));
      timingWrap.appendChild(reqWrap);
    }

    grid.appendChild(timingWrap);

    const cueIdField = makeTextField("Cue ID (Optional)", cue.id || "", (v) => {
      if (v.trim() === "") delete cue.id;
      else cue.id = v.trim();
      this.onDirty();
    });
    const cueIdInput = cueIdField.querySelector("input");
    if (cueIdInput) {
      cueIdInput.addEventListener("blur", () => this.render());
    }
    grid.appendChild(cueIdField);

    grid.appendChild(makeCheckboxField("Instant (Once on Hold)", cue.instant === true, (v) => {
      if (v) cue.instant = true;
      else delete cue.instant;
      this.onDirty();
    }));

    // Asset dropdown tailored to cue.type!
    const t = cue.type;
    if (t === "vfx" || t === "chainstrike") {
      grid.appendChild(this.makeAssetField("VFX Asset (Detected)", cue.asset || "", () => this.catalogStore.getVfxOptions(), (v) => {
        cue.asset = v;
        this.onDirty();
      }));
    } else if (t === "sfx") {
      grid.appendChild(this.makeAssetField("SFX Asset (Detected)", cue.asset || "", () => this.catalogStore.getSfxOptions(), (v) => {
        cue.asset = v;
        this.onDirty();
      }));
    } else if (t === "spell") {
      grid.appendChild(this.makeAssetField("Spell Asset (Detected)", cue.asset || "", () => this.catalogStore.getDetectedSpellOptions(false), (v) => {
        cue.asset = v;
        this.onDirty();
      }));
    } else if (t === "custom_spell") {
      const fieldEl = this.makeAssetField("Custom Spell", cue.asset || "", () => this.getCustomSpellOptions(), (v) => {
        cue.asset = v;
        this.onDirty();
        this.render();
      });
      const cueErrs = spellErrors.filter((e) => e.field === `cues[${cIdx}].asset`);
      if (cueErrs.length) {
        fieldEl.classList.add("field-invalid");
        const errEl = document.createElement("div");
        errEl.className = "field-error-msg";
        errEl.textContent = cueErrs.map((e) => e.message).join(" ");
        fieldEl.appendChild(errEl);
      }
      grid.appendChild(fieldEl);
    } else if (t === "anim" || t === "weaponAnim" || t === "targetAnim") {
      grid.appendChild(this.makeAssetField("Montage Asset (Detected)", cue.asset || "", () => this.catalogStore.getMontageOptions(), (v) => {
        if (!v || v.trim() === "") delete cue.asset;
        else cue.asset = v;
        this.onDirty();
      }));
      if (t === "anim") {
        const updateDir = (key, val) => {
          if (!cue.directional) cue.directional = {};
          if (!val || val.trim() === "") delete cue.directional[key];
          else cue.directional[key] = val.trim();
          const hasAny = ["forward", "back", "right", "left"].some((d) => cue.directional[d]);
          if (!hasAny) delete cue.directional;
          this.onDirty();
        };
        const dir = cue.directional || {};
        grid.appendChild(this.makeAssetField("Directional Forward", dir.forward || "", () => this.catalogStore.getMontageOptions(), (v) => updateDir("forward", v)));
        grid.appendChild(this.makeAssetField("Directional Back", dir.back || "", () => this.catalogStore.getMontageOptions(), (v) => updateDir("back", v)));
        grid.appendChild(this.makeAssetField("Directional Right", dir.right || "", () => this.catalogStore.getMontageOptions(), (v) => updateDir("right", v)));
        grid.appendChild(this.makeAssetField("Directional Left", dir.left || "", () => this.catalogStore.getMontageOptions(), (v) => updateDir("left", v)));
        grid.appendChild(makeSelectField("Directional Default", dir.default || "back", ["back", "forward", "right", "left"], (v) => {
          if (!cue.directional) return;
          cue.directional.default = v;
          this.onDirty();
        }));
        const loopVal = cue.loop === true ? 0 : (cue.loop ?? 1);
        grid.appendChild(makeNumberField("Loop Count (0 = infinite)", loopVal, 0, 1, (v) => {
          if (v === null || v === 1) delete cue.loop;
          else cue.loop = Math.max(0, Math.floor(v));
          this.onDirty();
        }, true, 999));
        grid.appendChild(makeCheckboxField("Loop Until Hold Release", cue.loopUntilRelease === true, (v) => {
          if (v) cue.loopUntilRelease = true;
          else delete cue.loopUntilRelease;
          this.onDirty();
        }));
        grid.appendChild(makeCheckboxField("Stop On Hold Release", cue.stopOnRelease === true, (v) => {
          if (v) cue.stopOnRelease = true;
          else delete cue.stopOnRelease;
          this.onDirty();
        }));
        grid.appendChild(makeNumberField("Max Loop Guard (default 60)", cue.maxLoops ?? "", 1, 1, (v) => {
          if (v === null || v === 60) delete cue.maxLoops;
          else cue.maxLoops = Math.max(1, Math.min(300, Math.floor(v)));
          this.onDirty();
        }, true, 300));
        grid.appendChild(makeCheckboxField("Disable Root Motion", cue.disableRootMotion === true, (v) => {
          if (v) cue.disableRootMotion = true;
          else delete cue.disableRootMotion;
          this.onDirty();
        }));
      }
    } else if (t === "actor" || t === "decal" || t === "shake") {
      grid.appendChild(makeTextField("Asset Path / Name", cue.asset || "", (v) => {
        cue.asset = v;
        this.onDirty();
      }));
    }

    // Spatial target
    if (t !== "anim" && t !== "weaponAnim" && t !== "stamina" && t !== "surge") {
      grid.appendChild(makeSpatialTargetField(cue, def, (v) => {
        if (!v || v.trim() === "") delete cue.target;
        else cue.target = v.trim();
        this.onDirty();
      }));
    }

    // Type-specific fields
    if (t === "vfx") {
      grid.appendChild(makeNumberField("Duration (sec)", cue.duration ?? 0.5, 0, 0.1, (v) => {
        cue.duration = v;
        this.onDirty();
      }));
      grid.appendChild(makeTextField("Scale (e.g. 1.0 or 0.5,0.5,0.5)", formatVecOrNum(cue.scale), (v) => {
        const parsed = parseVecOrNum(v);
        if (parsed === undefined) delete cue.scale;
        else cue.scale = parsed;
        this.onDirty();
      }));
      grid.appendChild(makeTextField("Offset X,Y,Z (e.g. -150,0,50)", formatVecOrNum(cue.offset), (v) => {
        const parsed = parseVec3(v);
        if (parsed === undefined) delete cue.offset;
        else cue.offset = parsed;
        this.onDirty();
      }));
      grid.appendChild(makeTextField("Rotation P,Y,R (e.g. 0,180,0)", formatVecOrNum(cue.rot), (v) => {
        const parsed = parseVec3(v);
        if (parsed === undefined) delete cue.rot;
        else cue.rot = parsed;
        this.onDirty();
      }));
      const vfxLoopVal = cue.loop === true ? 0 : (cue.loop ?? 1);
      grid.appendChild(makeNumberField("Loop Count (0 = until release)", vfxLoopVal, 0, 1, (v) => {
        if (v === null || v === 1) delete cue.loop;
        else cue.loop = Math.max(0, Math.floor(v));
        this.onDirty();
      }, true, 300));
      grid.appendChild(makeNumberField("Loop Interval (sec, optional)", cue.loopInterval ?? "", 0, 0.05, (v) => {
        if (v === null || v <= 0) delete cue.loopInterval;
        else cue.loopInterval = v;
        this.onDirty();
      }, true, 5.0));
      grid.appendChild(makeCheckboxField("Loop Until Hold Release", cue.loopUntilRelease === true, (v) => {
        if (v) cue.loopUntilRelease = true;
        else delete cue.loopUntilRelease;
        this.onDirty();
      }));
      grid.appendChild(makeCheckboxField("Stop On Hold Release", cue.stopOnRelease === true, (v) => {
        if (v) cue.stopOnRelease = true;
        else delete cue.stopOnRelease;
        this.onDirty();
      }));
      grid.appendChild(makeNumberField("Max Loop Guard (default 60)", cue.maxLoops ?? "", 1, 1, (v) => {
        if (v === null || v === 60) delete cue.maxLoops;
        else cue.maxLoops = Math.max(1, Math.min(300, Math.floor(v)));
        this.onDirty();
      }, true, 300));
    }

    if (t === "sfx") {
      grid.appendChild(makeNumberField("Volume", cue.volume ?? 1.0, 0, 0.1, (v) => {
        cue.volume = v;
        this.onDirty();
      }));
      grid.appendChild(makeNumberField("Pitch", cue.pitch ?? 1.0, 0.1, 0.1, (v) => {
        cue.pitch = v;
        this.onDirty();
      }));
      const sfxLoopVal = cue.loop === true ? 0 : (cue.loop ?? 1);
      grid.appendChild(makeNumberField("Loop Count (0 = until release)", sfxLoopVal, 0, 1, (v) => {
        if (v === null || v === 1) delete cue.loop;
        else cue.loop = Math.max(0, Math.floor(v));
        this.onDirty();
      }, true, 300));
      grid.appendChild(makeNumberField("Loop Interval (sec, optional)", cue.loopInterval ?? "", 0, 0.05, (v) => {
        if (v === null || v <= 0) delete cue.loopInterval;
        else cue.loopInterval = v;
        this.onDirty();
      }, true, 5.0));
      grid.appendChild(makeCheckboxField("Loop Until Hold Release", cue.loopUntilRelease === true, (v) => {
        if (v) cue.loopUntilRelease = true;
        else delete cue.loopUntilRelease;
        this.onDirty();
      }));
      grid.appendChild(makeCheckboxField("Stop On Hold Release", cue.stopOnRelease === true, (v) => {
        if (v) cue.stopOnRelease = true;
        else delete cue.stopOnRelease;
        this.onDirty();
      }));
      grid.appendChild(makeNumberField("Max Loop Guard (default 60)", cue.maxLoops ?? "", 1, 1, (v) => {
        if (v === null || v === 60) delete cue.maxLoops;
        else cue.maxLoops = Math.max(1, Math.min(300, Math.floor(v)));
        this.onDirty();
      }, true, 300));
    }

    if (t === "stamina") {
      grid.appendChild(makeNumberField("Stamina Cost", cue.cost ?? cue.staminaCost ?? 10, 0, 1, (v) => {
        cue.cost = v;
        delete cue.staminaCost;
        this.onDirty();
      }));
      grid.appendChild(makeCheckboxField("Scale Cost with Spell Skill", cue.scaleCost !== false, (checked) => {
        if (checked) delete cue.scaleCost;
        else cue.scaleCost = false;
        this.onDirty();
      }));
    }

    if (t === "surge") {
      grid.appendChild(makeSelectField("Direction", cue.direction ?? "input", [
        "input", "camera", "forward", "back", "left", "right", "hover", "none", "xyz",
      ], (v) => {
        cue.direction = v;
        if (v !== "xyz") delete cue.velocity;
        if (v !== "camera" && v !== "aim") {
          delete cue.minPitch;
          delete cue.maxPitch;
        }
        this.onDirty();
        this.render();
      }));
      if (cue.direction === "camera" || cue.direction === "aim") {
        grid.appendChild(makeNumberField("Min Pitch (deg, down limit)", cue.minPitch ?? -45, -89, 5, (v) => {
          if (v === null || v === -45) delete cue.minPitch;
          else cue.minPitch = Math.max(-89, Math.min(89, v));
          this.onDirty();
        }, true, 89));
        grid.appendChild(makeNumberField("Max Pitch (deg, up limit)", cue.maxPitch ?? 45, -89, 5, (v) => {
          if (v === null || v === 45) delete cue.maxPitch;
          else cue.maxPitch = Math.max(-89, Math.min(89, v));
          this.onDirty();
        }, true, 89));
      }
      grid.appendChild(makeSelectField("Movement Mode", cue.mode ?? "continuous", [
        "continuous", "burst", "instant",
      ], (v) => {
        if (v === "continuous") delete cue.mode;
        else cue.mode = v;
        this.onDirty();
      }));
      if (cue.direction === "xyz") {
        const velStr = typeof cue.velocity === "string"
          ? cue.velocity
          : (Array.isArray(cue.velocity)
            ? cue.velocity.join(",")
            : (cue.velocity && typeof cue.velocity === "object"
              ? `${cue.velocity.x ?? 0},${cue.velocity.y ?? 0},${cue.velocity.z ?? 0}`
              : "0,0,0"));
        grid.appendChild(makeTextField("Velocity (Forward, Right, Up cm/s)", velStr, (v) => {
          const parts = v.split(",").map((s) => Number(s.trim()));
          if (parts.length === 3 && parts.every((n) => Number.isFinite(n))) {
            cue.velocity = { x: parts[0], y: parts[1], z: parts[2] };
          } else if (v.trim() === "") {
            delete cue.velocity;
          }
          this.onDirty();
        }));
      }
      grid.appendChild(makeNumberField("Distance (cm, optional)", cue.distance ?? "", 0, 50, (v) => {
        if (v === null || v === 0) delete cue.distance;
        else cue.distance = v;
        this.onDirty();
      }, true, 3000));
      grid.appendChild(makeNumberField("Speed (cm/s, 0=hover)", cue.speed ?? 1400, 0, 50, (v) => {
        cue.speed = v;
        this.onDirty();
      }, false, 6000));
      grid.appendChild(makeNumberField("Lift Z (cm/s)", cue.liftZ ?? 0, -1500, 25, (v) => {
        cue.liftZ = v;
        this.onDirty();
      }, false, 2000));
      grid.appendChild(makeNumberField("Hover Duration (sec)", cue.duration ?? 0.25, 0, 0.05, (v) => {
        cue.duration = v;
        this.onDirty();
      }, false, 5.0));
      grid.appendChild(makeNumberField("Gravity Scale", cue.gravityScale ?? 0.0, 0, 0.1, (v) => {
        cue.gravityScale = v;
        this.onDirty();
      }, false, 5.0));
      grid.appendChild(makeNumberField("Hold Loop Interval (sec, 0=once)", cue.loopInterval ?? 0, 0, 0.05, (v) => {
        if (v === null || v <= 0) delete cue.loopInterval;
        else cue.loopInterval = v;
        this.onDirty();
      }, true, 5.0));
      grid.appendChild(makeCheckboxField("Air Only", cue.airOnly === true, (v) => {
        cue.airOnly = v;
        this.onDirty();
      }));
      grid.appendChild(makeCheckboxField("Preserve Momentum", cue.preserveMomentum === true, (v) => {
        if (v) cue.preserveMomentum = true;
        else delete cue.preserveMomentum;
        this.onDirty();
      }));
      grid.appendChild(makeCheckboxField("Use Windstep Glide Rig", cue.useWindstepGlide === true, (v) => {
        if (v) cue.useWindstepGlide = true;
        else delete cue.useWindstepGlide;
        this.onDirty();
      }));
      grid.appendChild(this.makeAssetField("Glide Anim (optional)", cue.glideAnim || "", () => this.catalogStore.getMontageOptions(), (v) => {
        if (!v || v.trim() === "") delete cue.glideAnim;
        else cue.glideAnim = v.trim();
        this.onDirty();
      }));
    }

    if (t === "spell" || t === "custom_spell") {
      grid.appendChild(makeNumberField("Cast Speed (Rate)", cue.rate ?? 1.0, 0.1, 0.1, (v) => {
        cue.rate = v;
        this.onDirty();
      }, false, 10));
      grid.appendChild(makeNumberField("Staff Rate Mult (optional)", cue.staffRate ?? "", 0.1, 0.1, (v) => {
        if (v === null) delete cue.staffRate;
        else cue.staffRate = v;
        this.onDirty();
      }, true, 10));
      grid.appendChild(makeNumberField("Wand Rate Mult (optional)", cue.wandRate ?? "", 0.1, 0.1, (v) => {
        if (v === null) delete cue.wandRate;
        else cue.wandRate = v;
        this.onDirty();
      }, true, 10));
    }

    if (t === "anim" || t === "weaponAnim" || t === "targetAnim") {
      grid.appendChild(makeNumberField("Playback Rate", cue.rate ?? 1.0, 0.1, 0.1, (v) => {
        cue.rate = v;
        this.onDirty();
      }, false, 10));
      grid.appendChild(makeNumberField("Staff Rate Mult (optional)", cue.staffRate ?? "", 0.1, 0.1, (v) => {
        if (v === null) delete cue.staffRate;
        else cue.staffRate = v;
        this.onDirty();
      }, true, 10));
      grid.appendChild(makeNumberField("Wand Rate Mult (optional)", cue.wandRate ?? "", 0.1, 0.1, (v) => {
        if (v === null) delete cue.wandRate;
        else cue.wandRate = v;
        this.onDirty();
      }, true, 10));
      grid.appendChild(makeSelectField("Anim Slot", cue.slot || "auto", ANIM_SLOTS, (v) => {
        cue.slot = v;
        this.onDirty();
      }));
    }

    if (t === "hit" || t === "chainstrike") {
      const dmgMin = Array.isArray(cue.damage) ? cue.damage[0] : (cue.damageMin ?? 50);
      const dmgMax = Array.isArray(cue.damage) ? cue.damage[1] : (cue.damageMax ?? 100);

      grid.appendChild(makeNumberField("Damage Min", dmgMin, 0, 5, (v) => {
        const curMax = Array.isArray(cue.damage) ? cue.damage[1] : dmgMax;
        cue.damage = [v, curMax];
        this.onDirty();
      }));
      grid.appendChild(makeNumberField("Damage Max", dmgMax, 0, 5, (v) => {
        const curMin = Array.isArray(cue.damage) ? cue.damage[0] : dmgMin;
        cue.damage = [curMin, v];
        this.onDirty();
      }));
      grid.appendChild(makeSelectField("Damage Class", cue.class || "Magical", DAMAGE_CLASSES, (v) => {
        cue.class = v;
        this.onDirty();
      }));
      grid.appendChild(makeSelectField("Damage Type (Element)", cue.damageType || cue.element || "", ["", "Air", "Wind", "Fire", "Water", "Ice", "Earth", "None"], (v) => {
        delete cue.element;
        if (!v) delete cue.damageType;
        else cue.damageType = v;
        this.onDirty();
      }));
      grid.appendChild(makeNumberField(t === "chainstrike" ? "Chain Radius (cm)" : "Hit Radius (cm)", t === "chainstrike" ? (cue.chainRadius ?? 650) : (cue.radius ?? 350), 10, 25, (v) => {
        if (t === "chainstrike") cue.chainRadius = v;
        else cue.radius = v;
        this.onDirty();
      }));
      grid.appendChild(makeNumberField("Stun (sec)", cue.stun ?? "", 0, 0.1, (v) => {
        if (v === null) delete cue.stun;
        else cue.stun = v;
        this.onDirty();
      }, true));
      grid.appendChild(this.makeAssetField("Secondary SFX (Detected)", cue.sfx || "", () => this.catalogStore.getSfxOptions(), (v) => {
        if (v.trim() === "") delete cue.sfx;
        else cue.sfx = v.trim();
        this.onDirty();
      }));
      if (t === "hit") {
        grid.appendChild(this.makeAssetField("Secondary VFX (Detected)", cue.vfx || "", () => this.catalogStore.getVfxOptions(), (v) => {
          if (v.trim() === "") delete cue.vfx;
          else cue.vfx = v.trim();
          this.onDirty();
        }));
        grid.appendChild(makeNumberField("Pushback (cm/s)", cue.pushback ?? "", -2000, 50, (v) => {
          if (v === null) delete cue.pushback;
          else cue.pushback = v;
          this.onDirty();
        }, true));
      } else {
        grid.appendChild(makeNumberField("Max Strikes", cue.maxStrikes ?? 5, 1, 1, (v) => {
          cue.maxStrikes = Math.max(1, Math.floor(v));
          this.onDirty();
        }));
        grid.appendChild(makeNumberField("Interval (sec)", cue.interval ?? 0.4, 0.05, 0.05, (v) => {
          cue.interval = v;
          this.onDirty();
        }));
      }
    }

    card.appendChild(grid);

    if (t === "spell") {
      const impactBox = document.createElement("div");
      impactBox.className = "cue-impact-box";

      const impactRow = document.createElement("div");
      impactRow.className = "cue-impact-row";

      const chkLabel = document.createElement("label");
      chkLabel.className = "cue-impact-toggle";
      const chk = document.createElement("input");
      chk.type = "checkbox";
      chk.checked = cue.trackImpact === true;
      const chkText = document.createElement("span");
      chkText.textContent = "Track Projectile Impact";
      chkLabel.append(chk, chkText);

      const timeoutWrap = document.createElement("div");
      timeoutWrap.className = "cue-impact-timeout";
      const timeoutLbl = document.createElement("label");
      timeoutLbl.textContent = "Impact Timeout (sec)";
      timeoutLbl.title = "Max time to wait for projectile collision before falling back to aim/last known location.";
      const timeoutInp = document.createElement("input");
      timeoutInp.type = "number";
      timeoutInp.className = "input";
      timeoutInp.min = "0.1";
      timeoutInp.step = "0.1";
      timeoutInp.value = cue.impactTimeout ?? 1.8;
      timeoutInp.addEventListener("input", () => {
        const n = Number(timeoutInp.value);
        if (!Number.isNaN(n)) {
          cue.impactTimeout = n;
          this.onDirty();
        }
      });
      timeoutWrap.append(timeoutLbl, timeoutInp);

      const syncTimeoutState = () => {
        timeoutWrap.classList.toggle("is-dimmed", !chk.checked);
      };
      syncTimeoutState();

      chk.addEventListener("change", () => {
        cue.trackImpact = chk.checked;
        syncTimeoutState();
        this.onDirty();
      });

      impactRow.append(chkLabel, timeoutWrap);

      const cueIdHint = cue.id ? escapeHtml(cue.id) : "proj";
      const impactHelp = document.createElement("details");
      impactHelp.className = "cue-impact-help";
      impactHelp.innerHTML =
        `<summary>What does Track Impact do?</summary>` +
        `<div class="cue-impact-help-body">` +
        `Follows this spell's projectile until it hits (or times out), recording the impact spot &amp; struck enemy for later cues. ` +
        `Set a later cue's <strong>At</strong> to <code>&gt;${cueIdHint}</code> to fire on impact, and <strong>Target</strong> to <code>impact</code> ` +
        `on <code>hit</code>, <code>vfx</code>, <code>sfx</code>, <code>targetAnim</code>, <code>decal</code>, <code>actor</code>, <code>shake</code>, or <code>chainstrike</code> cues ` +
        `(<code>targetAnim</code> plays on the hit enemy). <em>Auto-enabled if a later cue already uses <code>&gt;id</code> or <code>target: impact</code>.</em>` +
        `</div>`;

      impactBox.append(impactRow, impactHelp);
      card.appendChild(impactBox);
    }
    return card;
  }

  makeAssetField(label, value, getOptions, onChange) {
    const f = document.createElement("div");
    f.className = "field";
    f.innerHTML = `<label>${escapeHtml(label)}</label>`;
    f.appendChild(createCombobox({
      value,
      placeholder: "Select detected asset or type…",
      getOptions,
      onChange,
    }));
    return f;
  }
}

function createDefaultCue(type) {
  switch (type) {
    case "vfx":
      return { type: "vfx", at: "@0.00", asset: "lightning", target: "impact", scale: 1.0, duration: 0.8 };
    case "sfx":
      return { type: "sfx", at: "@0.00", asset: "lightning", target: "player", volume: 1.0, pitch: 1.0 };
    case "stamina":
      return { type: "stamina", at: "@0.00", cost: 10 };
    case "surge":
      return { type: "surge", at: "@0.00", direction: "input", speed: 1400, liftZ: 0, duration: 0.25, gravityScale: 0.0, airOnly: true };
    case "spell":
      return { type: "spell", id: "proj", at: "@0.00", asset: "DA_Spell_Primary_Air_01", trackImpact: true, impactTimeout: 1.8 };
    case "custom_spell":
      return { type: "custom_spell", at: "@0.00", asset: "" };
    case "hit":
      return { type: "hit", at: "@0.10", target: "impact", radius: 350, damage: [65, 125], class: "Magical", force: 260 };
    case "chainstrike":
      return { type: "chainstrike", at: "@0.00", asset: "lightning", maxStrikes: 5, interval: 0.35, chainRadius: 650, damage: [65, 125], class: "Magical", sfx: "lightning" };
    case "anim":
    case "weaponAnim":
    case "targetAnim":
      return { type, at: "@0.00", asset: "AM_Spell_Primary_Air_01", rate: 1.0, slot: "FullBody" };
    default:
      return { type, at: "@0.00", asset: "" };
  }
}

function formatVecOrNum(val) {
  if (val === undefined || val === null) return "";
  if (Array.isArray(val)) return val.join(", ");
  return String(val);
}

function parseVecOrNum(str) {
  const s = (str || "").trim();
  if (!s) return undefined;
  if (s.includes(",")) {
    const parts = s.split(",").map((x) => parseFloat(x.trim())).filter((n) => !Number.isNaN(n));
    return parts.length ? parts : undefined;
  }
  const n = parseFloat(s);
  return Number.isNaN(n) ? undefined : n;
}

function parseVec3(str) {
  const s = (str || "").trim();
  if (!s) return undefined;
  const parts = s.split(",").map((x) => parseFloat(x.trim()));
  if (parts.length === 0 || parts.some((n) => Number.isNaN(n))) return undefined;
  return [parts[0] || 0, parts[1] || 0, parts[2] || 0];
}

function makeSectionCard(title) {
  const card = document.createElement("div");
  card.className = "section-card";
  const h = document.createElement("h3");
  h.textContent = title;
  card.appendChild(h);
  return card;
}

function makeBtn(text, cls, onClick) {
  const b = document.createElement("button");
  b.type = "button";
  b.className = `btn ${cls}`;
  b.textContent = text;
  b.addEventListener("click", onClick);
  return b;
}

function makeTextField(label, value, onChange) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>${escapeHtml(label)}</label>`;
  const inp = document.createElement("input");
  inp.type = "text";
  inp.className = "input";
  inp.value = String(value ?? "");
  inp.addEventListener("input", () => onChange(inp.value));
  f.appendChild(inp);
  return f;
}

function makeNumberField(label, value, min, step, onChange, allowBlank = false, max = undefined) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>${escapeHtml(label)}</label>`;
  const inp = document.createElement("input");
  inp.type = "number";
  inp.className = "input";
  inp.value = value === "" || value === undefined || value === null ? "" : String(value);
  if (min !== undefined) inp.min = String(min);
  if (max !== undefined) inp.max = String(max);
  if (step !== undefined) inp.step = String(step);
  inp.addEventListener("input", () => {
    if (allowBlank && inp.value.trim() === "") {
      onChange(null);
      return;
    }
    let n = parseFloat(inp.value);
    if (!Number.isNaN(n)) {
      if (min !== undefined && n < min) n = min;
      if (max !== undefined && n > max) n = max;
      onChange(n);
    }
  });
  f.appendChild(inp);
  return f;
}

function makeSpatialTargetField(cue, def, onChange) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>Target</label>`;

  const parsed = validateCueTarget(cue.target);

  const sel = document.createElement("select");
  sel.className = "select";

  if (parsed.mode === "__invalid__") {
    const invOpt = document.createElement("option");
    invOpt.value = "__invalid__";
    invOpt.textContent = `⚠ Invalid: "${parsed.param}"`;
    invOpt.selected = true;
    sel.appendChild(invOpt);
  }

  SPATIAL_TARGET_OPTIONS.forEach((o) => {
    const opt = document.createElement("option");
    opt.value = o.value;
    opt.textContent = o.label;
    if (o.value === parsed.mode) opt.selected = true;
    sel.appendChild(opt);
  });

  const paramWrap = document.createElement("div");
  paramWrap.className = "target-param-wrap";

  const errEl = document.createElement("div");
  errEl.className = "field-error";

  const actorCueIds = (Array.isArray(def?.cues) ? def.cues : [])
    .filter((c) => c && c.type === "actor" && typeof c.id === "string" && c.id.trim() !== "")
    .map((c) => c.id.trim());

  function updateValidationUI(val) {
    const check = validateCueTarget(val);
    sel.classList.toggle("select-invalid", !check.valid && check.mode === "__invalid__");
    const paramInput = paramWrap.querySelector("input, select");
    if (paramInput) {
      paramInput.classList.toggle("input-invalid", !check.valid);
    }
    errEl.textContent = check.valid ? "" : (check.error || "Invalid target.");
    errEl.style.display = check.valid ? "none" : "block";
  }

  function renderParamControl(mode, initialParam) {
    paramWrap.innerHTML = "";
    if (mode === "forward:") {
      const inp = document.createElement("input");
      inp.type = "number";
      inp.className = "input";
      inp.step = "25";
      inp.placeholder = "Distance in cm (e.g. 250)";
      inp.value = initialParam !== "" ? initialParam : "250";
      inp.addEventListener("input", () => {
        const raw = inp.value.trim();
        const combined = `forward:${raw}`;
        onChange(combined);
        updateValidationUI(combined);
      });
      paramWrap.appendChild(inp);
      paramWrap.style.display = "block";
    } else if (mode === "actor:") {
      const inp = document.createElement("input");
      inp.type = "text";
      inp.className = "input";
      inp.placeholder = actorCueIds.length ? `Actor cue ID (e.g. ${actorCueIds[0]})` : "Actor cue ID (e.g. orb1)";
      inp.value = initialParam || actorCueIds[0] || "";
      if (actorCueIds.length) {
        const listId = `actor-ids-${Math.random().toString(36).slice(2, 8)}`;
        const dl = document.createElement("datalist");
        dl.id = listId;
        actorCueIds.forEach((aid) => {
          const opt = document.createElement("option");
          opt.value = aid;
          dl.appendChild(opt);
        });
        inp.setAttribute("list", listId);
        paramWrap.appendChild(dl);
      }
      inp.addEventListener("input", () => {
        const raw = inp.value.trim();
        const combined = `actor:${raw}`;
        onChange(combined);
        updateValidationUI(combined);
      });
      paramWrap.appendChild(inp);
      paramWrap.style.display = "block";
    } else {
      paramWrap.style.display = "none";
    }
  }

  sel.addEventListener("change", () => {
    const mode = sel.value;
    if (mode === "__invalid__") return;
    // Remove temporary invalid option once user picks a valid mode
    const invOpt = sel.querySelector('option[value="__invalid__"]');
    if (invOpt) invOpt.remove();

    if (mode === "forward:") {
      const dist = parsed.mode === "forward:" && parsed.param ? parsed.param : "250";
      renderParamControl("forward:", dist);
      const val = `forward:${dist}`;
      onChange(val);
      updateValidationUI(val);
    } else if (mode === "actor:") {
      const aid = parsed.mode === "actor:" && parsed.param ? parsed.param : (actorCueIds[0] || "");
      renderParamControl("actor:", aid);
      const val = `actor:${aid}`;
      onChange(val);
      updateValidationUI(val);
    } else {
      renderParamControl(mode, "");
      onChange(mode);
      updateValidationUI(mode);
    }
  });

  renderParamControl(parsed.mode, parsed.param);
  f.append(sel, paramWrap, errEl);
  updateValidationUI(cue.target);
  return f;
}

function makeSelectField(label, value, options, onChange) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>${escapeHtml(label)}</label>`;
  const sel = document.createElement("select");
  sel.className = "select";
  options.forEach((o) => {
    const opt = document.createElement("option");
    const optVal = typeof o === "object" && o !== null ? o.value : o;
    const optLabel = typeof o === "object" && o !== null ? o.label : (o === "" ? "(Default / None)" : o);
    opt.value = optVal;
    opt.textContent = optLabel;
    if (optVal === value) opt.selected = true;
    sel.appendChild(opt);
  });
  sel.addEventListener("change", () => onChange(sel.value));
  f.appendChild(sel);
  return f;
}

function makeCheckboxField(label, checked, onChange) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>&nbsp;</label>`;
  const wrap = document.createElement("label");
  wrap.className = "field-inline";
  const chk = document.createElement("input");
  chk.type = "checkbox";
  chk.checked = checked;
  chk.addEventListener("change", () => onChange(chk.checked));
  const lbl = document.createElement("span");
  lbl.textContent = label;
  wrap.append(chk, lbl);
  f.appendChild(wrap);
  return f;
}

function escapeHtml(str) {
  return String(str ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}
