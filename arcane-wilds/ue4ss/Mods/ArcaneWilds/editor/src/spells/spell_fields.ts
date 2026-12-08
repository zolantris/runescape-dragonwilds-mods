// @ts-check
// Arcane Wilds - Spells Tab DOM Field & Parsing Helpers

import { SPATIAL_TARGET_OPTIONS, validateCueTarget } from "./spell_constants.js";

/**
 * @typedef {import("../types.js").CustomSpell} CustomSpell
 * @typedef {import("../types.js").TimelineCue} TimelineCue
 */

/**
 * @param {unknown} val
 * @returns {string}
 */
export function formatVecOrNum(val) {
  if (val === undefined || val === null) return "";
  if (Array.isArray(val)) return val.join(", ");
  return String(val);
}

/**
 * @param {string} str
 * @returns {number | number[] | undefined}
 */
export function parseVecOrNum(str) {
  const s = (str || "").trim();
  if (!s) return undefined;
  if (s.includes(",")) {
    const parts = s.split(",").map((x) => parseFloat(x.trim())).filter((n) => !Number.isNaN(n));
    return parts.length ? parts : undefined;
  }
  const n = parseFloat(s);
  return Number.isNaN(n) ? undefined : n;
}

/**
 * @param {string} str
 * @returns {[number, number, number] | undefined}
 */
export function parseVec3(str) {
  const s = (str || "").trim();
  if (!s) return undefined;
  const parts = s.split(",").map((x) => parseFloat(x.trim()));
  if (parts.length === 0 || parts.some((n) => Number.isNaN(n))) return undefined;
  return [parts[0] || 0, parts[1] || 0, parts[2] || 0];
}

/**
 * @param {string} title
 * @returns {HTMLDivElement}
 */
export function makeSectionCard(title) {
  const card = document.createElement("div");
  card.className = "section-card";
  const h = document.createElement("h3");
  h.textContent = title;
  card.appendChild(h);
  return card;
}

/**
 * @param {string} text
 * @param {string} cls
 * @param {(e: MouseEvent) => void} onClick
 * @returns {HTMLButtonElement}
 */
export function makeBtn(text, cls, onClick) {
  const b = document.createElement("button");
  b.type = "button";
  b.className = `btn ${cls}`;
  b.textContent = text;
  b.addEventListener("click", onClick);
  return b;
}

/**
 * @param {string} label
 * @param {unknown} value
 * @param {(val: string) => void} onChange
 * @returns {HTMLDivElement}
 */
export function makeTextField(label, value, onChange) {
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

/**
 * @param {string} label
 * @param {string | number | null | undefined} value
 * @param {number | undefined} min
 * @param {number | undefined} step
 * @param {(val: number | null) => void} onChange
 * @param {boolean} [allowBlank]
 * @param {number | undefined} [max]
 * @returns {HTMLDivElement}
 */
export function makeNumberField(label, value, min, step, onChange, allowBlank = false, max = undefined) {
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

/**
 * @param {TimelineCue} cue
 * @param {CustomSpell | null | undefined} def
 * @param {(val: string) => void} onChange
 * @returns {HTMLDivElement}
 */
export function makeSpatialTargetField(cue, def, onChange) {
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
    .map((c) => String(c.id).trim());

  /** @param {unknown} val */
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

  /**
   * @param {string} mode
   * @param {string} initialParam
   */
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

/**
 * @param {string} label
 * @param {string} value
 * @param {Array<string | { value: string, label: string }>} options
 * @param {(val: string) => void} onChange
 * @returns {HTMLDivElement}
 */
export function makeSelectField(label, value, options, onChange) {
  const f = document.createElement("div");
  f.className = "field";
  f.innerHTML = `<label>${escapeHtml(label)}</label>`;
  const sel = document.createElement("select");
  sel.className = "select";
  options.forEach((o) => {
    const opt = document.createElement("option");
    const optVal = typeof o === "string" ? o : o.value;
    const optLabel = typeof o === "string" ? (o === "" ? "(Default / None)" : o) : o.label;
    opt.value = optVal;
    opt.textContent = optLabel;
    if (optVal === value) opt.selected = true;
    sel.appendChild(opt);
  });
  sel.addEventListener("change", () => onChange(sel.value));
  f.appendChild(sel);
  return f;
}

/**
 * @param {string} label
 * @param {boolean} checked
 * @param {(checked: boolean) => void} onChange
 * @returns {HTMLDivElement}
 */
export function makeCheckboxField(label, checked, onChange) {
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

/**
 * @param {unknown} str
 * @returns {string}
 */
export function escapeHtml(str) {
  return String(str ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}
