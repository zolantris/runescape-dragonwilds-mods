// Arcane Wilds - Main Web GUI Controller (Two-Layer: Immutable Mod Defaults + Persistent User Profile)

import { CatalogStore } from "./catalog_store.js";
import { CombosTab, cleanRuleForSave, buildCustomSpellFromCombo } from "./combos_tab.js";
import { SpellsTab, validateSpellTargets } from "./spells_tab.js";
import { QuickCastTab } from "./quickcast_tab.js";
import { QuickCastPresetsModal } from "./qc_presets_modal.js";
import { UtilityTab } from "./utility_tab.js";
import { ConfigTab, coerceSettingValue } from "./config_tab.js";
import { ImportModal } from "./io_modal.js";
import {
  MOD_SCHEMA_VERSION,
  CURRENT_VERSIONS,
  FORMAT_IDS,
  parseJsonc,
  migrateDocument,
  buildExportEnvelope,
} from "./schema_migrator.js";

const state = {
  connected: false,
  modVersion: "1.0.0",
  userDir: "",
  activeTab: "config",
  defaults: {
    spells: {},
    rules: [],
    quickCast: [],
  },
  userSpells: {
    disabledDefaults: [],
    enabledDefaults: [],
    spells: {},
  },
  userCombos: {
    disableAllDefaults: false,
    disabledDefaultIds: [],
    enabledDefaultIds: [],
    rules: [],
  },
  userQuickCast: {
    overrideDefaults: false,
    disableAllDefaults: false,
    disabledDefaults: [],
    bindings: [],
    defaultBindings: [],
  },
  userQuickCastPresets: [],
  userUtilitySpeeds: {
    globalSpeed: 1.0,
    speeds: {
      USD_Rocksplosion: 3.0,
      USD_AxtralProjection: 3.0,
      USD_Splinter: 3.0,
      USD_AccessPersonalChest: 3.0,
      USD_EnchantWeapon_Water: 3.0,
      USD_EnchantWeapon_Fire: 3.0,
      USD_EnchantWeapon_Earth: 3.0,
      USD_EnchantWeapon_Air: 3.0,
      USD_FerociousFurnace: 3.0,
      USD_HomeTeleport: 3.0,
      USD_MagicalMending: 3.0,
      USD_SpeedupStation: 3.0,
      USD_PhaseDash: 3.0,
      USD_Windstep: 3.0,
      USD_Vengeance: 3.0,
      USD_TempestShield: 3.0,
    },
    effectSpeeds: {
      USD_AxtralProjection: 3.0,
      USD_Rocksplosion: 1.5,
      USD_Splinter: 3.0,
      USD_AccessPersonalChest: 3.0,
      USD_FerociousFurnace: 3.0,
      USD_HomeTeleport: 3.0,
    },
  },
  modConfig: {
    configFile: "config.txt",
    schema: null,
    values: {},
  },
  dirtySpells: false,
  dirtyCombos: false,
  dirtyQuickCast: false,
  dirtyUtility: false,
  dirtyConfig: false,
};

const catalogStore = new CatalogStore();

const el = {
  tabBtnCombos: document.getElementById("tab-btn-combos"),
  tabBtnSpells: document.getElementById("tab-btn-spells"),
  tabBtnQuickCast: document.getElementById("tab-btn-quickcast"),
  tabBtnUtility: document.getElementById("tab-btn-utility"),
  tabBtnConfig: document.getElementById("tab-btn-config"),
  panelCombos: document.getElementById("panel-combos"),
  panelSpells: document.getElementById("panel-spells"),
  panelQuickCast: document.getElementById("panel-quickcast"),
  panelUtility: document.getElementById("panel-utility"),
  panelConfig: document.getElementById("panel-config"),
  badgeCombosCount: document.getElementById("badge-combos-count"),
  badgeSpellsCount: document.getElementById("badge-spells-count"),
  badgeQcCount: document.getElementById("badge-qc-count"),
  badgeUtilCount: document.getElementById("badge-util-count"),
  badgeConfigCount: document.getElementById("badge-config-count"),
  statSpells: document.getElementById("stat-spells"),
  statVfx: document.getElementById("stat-vfx"),
  statSfx: document.getElementById("stat-sfx"),
  statMontages: document.getElementById("stat-montages"),
  connectionBadge: document.getElementById("connection-badge"),
  schemaBadge: document.getElementById("schema-badge"),
  standaloneBanner: document.getElementById("standalone-banner"),
  standaloneBannerText: document.getElementById("standalone-banner-text"),
  btnRefreshCatalog: document.getElementById("btn-refresh-catalog"),
  btnOpenUserDir: document.getElementById("btn-open-user-dir"),
  btnLoadCatalogFile: document.getElementById("btn-load-catalog-file"),
  fileInputCatalog: document.getElementById("file-input-catalog"),
  toastContainer: document.getElementById("toast-container"),
};

el.schemaBadge.textContent = `Schema v${MOD_SCHEMA_VERSION}`;

function toast(message, type = "info") {
  const div = document.createElement("div");
  div.className = `toast toast-${type}`;
  div.textContent = message;
  el.toastContainer.appendChild(div);
  setTimeout(() => div.remove(), 4500);
}

const VALID_TABS = new Set(["config", "combos", "spells", "utility", "quickcast"]);
const DEFAULT_TAB = "config";

function getTabFromUrl() {
  const hashTab = window.location.hash.replace(/^#\/?/, "").trim().toLowerCase();
  if (VALID_TABS.has(hashTab)) return hashTab;
  try {
    const queryTab = new URLSearchParams(window.location.search).get("tab")?.trim().toLowerCase();
    if (queryTab && VALID_TABS.has(queryTab)) return queryTab;
  } catch {
    // Ignore malformed search params
  }
  return DEFAULT_TAB;
}

function syncUrlTab(tab, { replace = false } = {}) {
  const targetHash = `#${tab}`;
  if (window.location.hash === targetHash) return;
  try {
    if (replace) {
      window.history.replaceState(null, "", targetHash);
    } else {
      window.history.pushState(null, "", targetHash);
    }
  } catch {
    window.location.hash = tab;
  }
}

function switchTab(tab, { updateUrl = true, replaceUrl = false } = {}) {
  const resolvedTab = VALID_TABS.has(tab) ? tab : DEFAULT_TAB;
  state.activeTab = resolvedTab;
  const tabs = [
    ["combos", el.tabBtnCombos, el.panelCombos],
    ["spells", el.tabBtnSpells, el.panelSpells],
    ["utility", el.tabBtnUtility, el.panelUtility],
    ["quickcast", el.tabBtnQuickCast, el.panelQuickCast],
    ["config", el.tabBtnConfig, el.panelConfig],
  ];
  for (const [name, btn, panel] of tabs) {
    const active = name === resolvedTab;
    btn.classList.toggle("active", active);
    btn.setAttribute("aria-selected", String(active));
    panel.classList.toggle("active", active);
  }
  if (updateUrl) {
    syncUrlTab(resolvedTab, { replace: replaceUrl });
  }
}

function updateCountsAndStats() {
  catalogStore.setSpellLayers(
    state.defaults.spells,
    state.userSpells.spells,
    state.userSpells.disabledDefaults,
    state.userSpells.enabledDefaults
  );
  const stats = catalogStore.getStats();

  const disabledComboSet = new Set(state.userCombos.disabledDefaultIds.map((x) => String(x).toLowerCase()));
  const enabledComboSet = new Set(state.userCombos.enabledDefaultIds.map((x) => String(x).toLowerCase()));
  const activeDefaultCombos = state.userCombos.disableAllDefaults
    ? 0
    : state.defaults.rules.filter((r, i) => {
      const k = (r.id || r.name || `default_${i}`).toLowerCase();
      if (disabledComboSet.has(k)) return false;
      if (enabledComboSet.has(k)) return true;
      return r.enabled !== false;
    }).length;

  const disabledQcSet = new Set(state.userQuickCast.disabledDefaults.map((x) => String(x).toLowerCase()));
  const activeCustomQc = state.userQuickCast.bindings.filter((b) => b && b.enabled !== false).length;
  const activeDefaultQc = (state.userQuickCast.overrideDefaults || state.userQuickCast.disableAllDefaults)
    ? 0
    : state.defaults.quickCast.filter((b, i) => {
      const id = String(b?.id || `default.${i + 1}`).toLowerCase();
      return b && b.enabled !== false && !disabledQcSet.has(id);
    }).length;
  const activeQc = activeCustomQc + activeDefaultQc;

  el.badgeCombosCount.textContent = String(state.userCombos.rules.length + activeDefaultCombos);
  el.badgeSpellsCount.textContent = String(stats.customSpells);
  el.badgeQcCount.textContent = String(activeQc);
  el.statSpells.textContent = String(stats.spells);
  el.statVfx.textContent = String(stats.vfx);
  el.statSfx.textContent = String(stats.sfx);
  el.statMontages.textContent = String(stats.montages);
}

const combosTab = new CombosTab({
  containerEl: document.getElementById("combos-list"),
  searchInputEl: document.getElementById("combo-search"),
  disableAllDefaultsEl: document.getElementById("chk-disable-all-default-combos"),
  catalogStore,
  getDefaultRules: () => state.defaults.rules,
  getUserCombosState: () => state.userCombos,
  onDirty: () => {
    state.dirtyCombos = true;
    saveWebDraft();
    updateCountsAndStats();
  },
  onCreateCustomSpell: (onCreatedCb) => {
    const newId = spellsTab.createNewSpell("MyComboSpell");
    switchTab("spells");
    toast(`Created '${newId}' in My Custom Spells — customize it and switch back to Combos!`, "success");
    if (typeof onCreatedCb === "function") onCreatedCb(newId);
  },
  onConvertComboToSpell: (rule) => {
    const { suggestedId, spellDef } = buildCustomSpellFromCombo(rule, catalogStore);
    const newId = spellsTab.createSpellFromDefinition(suggestedId, spellDef);
    switchTab("spells");
    toast(`Created custom spell '${newId}' from combo '${rule?.name || suggestedId}' (${spellDef.cues.length} step(s))!`, "success");
  },
});

const spellsTab = new SpellsTab({
  listEl: document.getElementById("spells-list"),
  editorEl: document.getElementById("spell-editor-container"),
  searchInputEl: document.getElementById("spell-search"),
  catalogStore,
  getDefaultSpells: () => state.defaults.spells,
  getUserSpellsState: () => state.userSpells,
  onDirty: () => {
    state.dirtySpells = true;
    saveWebDraft();
    updateCountsAndStats();
  },
  onWarn: (msg) => toast(msg, "warn"),
});

const quickCastTab = new QuickCastTab({
  containerEl: document.getElementById("qc-list"),
  modeBadgeEl: document.getElementById("qc-mode-badge"),
  catalogStore,
  getState: () => state.userQuickCast,
  onDirty: () => {
    state.dirtyQuickCast = true;
    saveWebDraft();
    updateCountsAndStats();
  },
});

function filterBuiltInSpellCollisions(incomingSpells) {
  const builtInLower = new Set(Object.keys(state.defaults.spells).map((k) => k.toLowerCase()));
  const accepted = {};
  const skipped = [];
  for (const [id, def] of Object.entries(incomingSpells || {})) {
    if (builtInLower.has(id.toLowerCase())) {
      skipped.push(id);
    } else {
      accepted[id] = def;
    }
  }
  return { accepted, skipped };
}

const importModal = new ImportModal({
  modalEl: document.getElementById("io-modal"),
  titleEl: document.getElementById("io-modal-title"),
  bodyEl: document.getElementById("io-modal-body"),
  footerEl: document.getElementById("io-modal-footer"),
  closeBtn: document.getElementById("io-modal-close"),
  onApplyImport: ({ kind, doc, notes, mode }) => {
    let skippedBuiltIns = [];

    if (kind === "custom_spells" || kind === "user_spells" || kind === "bundle") {
      const { accepted, skipped } = filterBuiltInSpellCollisions(doc.spells || {});
      skippedBuiltIns = skipped;
      if (mode === "replace") {
        state.userSpells.spells = structuredClone(accepted);
        if (Array.isArray(doc.disabledDefaults)) {
          state.userSpells.disabledDefaults = [...doc.disabledDefaults];
        }
      } else {
        state.userSpells.spells = { ...state.userSpells.spells, ...accepted };
        if (Array.isArray(doc.disabledDefaults)) {
          state.userSpells.disabledDefaults = [
            ...new Set([...state.userSpells.disabledDefaults, ...doc.disabledDefaults]),
          ];
        }
      }
      state.dirtySpells = true;
    }

    if (kind === "combo_rules" || kind === "user_combos" || kind === "bundle") {
      const incomingRules = Array.isArray(doc.rules) ? doc.rules : [];
      if (mode === "replace") {
        state.userCombos.rules = structuredClone(incomingRules);
        if (typeof doc.disableAllDefaults === "boolean") state.userCombos.disableAllDefaults = doc.disableAllDefaults;
        if (Array.isArray(doc.disabledDefaultIds)) state.userCombos.disabledDefaultIds = [...doc.disabledDefaultIds];
      } else {
        state.userCombos.rules = [...state.userCombos.rules, ...incomingRules];
        if (Array.isArray(doc.disabledDefaultIds)) {
          state.userCombos.disabledDefaultIds = [
            ...new Set([...state.userCombos.disabledDefaultIds, ...doc.disabledDefaultIds]),
          ];
        }
      }
      state.dirtyCombos = true;
    }

    if (kind === "user_quick_cast" || (kind === "bundle" && doc.quickCast)) {
      const qcDoc = kind === "bundle" ? doc.quickCast : doc;
      if (Array.isArray(qcDoc.bindings)) {
        state.userQuickCast.overrideDefaults = qcDoc.overrideDefaults === true;
        state.userQuickCast.disableAllDefaults = qcDoc.disableAllDefaults === true;
        state.userQuickCast.disabledDefaults = Array.isArray(qcDoc.disabledDefaults) ? [...qcDoc.disabledDefaults] : [];
        state.userQuickCast.bindings =
          mode === "replace"
            ? structuredClone(qcDoc.bindings)
            : [...state.userQuickCast.bindings, ...qcDoc.bindings];
        state.dirtyQuickCast = true;
      }
    }

    if (kind === "user_utility_spells" || (kind === "bundle" && doc.utilitySpells)) {
      const uDoc = kind === "bundle" ? doc.utilitySpells : doc;
      if (typeof uDoc.globalSpeed === "number" && uDoc.globalSpeed > 0) {
        state.userUtilitySpeeds.globalSpeed = uDoc.globalSpeed;
      }
      if (uDoc.speeds && typeof uDoc.speeds === "object") {
        state.userUtilitySpeeds.speeds =
          mode === "replace"
            ? structuredClone(uDoc.speeds)
            : { ...state.userUtilitySpeeds.speeds, ...uDoc.speeds };
      }
      if (uDoc.effectSpeeds && typeof uDoc.effectSpeeds === "object") {
        state.userUtilitySpeeds.effectSpeeds =
          mode === "replace"
            ? structuredClone(uDoc.effectSpeeds)
            : { ...state.userUtilitySpeeds.effectSpeeds, ...uDoc.effectSpeeds };
      }
      state.dirtyUtility = true;
    }

    if (kind === "bundle" && doc.modConfig && typeof doc.modConfig === "object") {
      state.modConfig.values =
        mode === "replace"
          ? structuredClone(doc.modConfig)
          : { ...state.modConfig.values, ...doc.modConfig };
      state.dirtyConfig = true;
    }

    if (kind === "bundle" && Array.isArray(doc.quickCastPresets)) {
      state.userQuickCastPresets =
        mode === "replace"
          ? structuredClone(doc.quickCastPresets)
          : [...state.userQuickCastPresets, ...doc.quickCastPresets];
    }

    saveWebDraft();
    updateCountsAndStats();
    combosTab.render();
    spellsTab.render();
    quickCastTab.render();
    utilityTab.render();
    configTab.render();

    const migSuffix = notes.length ? ` (${notes.length} migration step(s) applied)` : "";
    toast(`Imported ${kind} (${mode})${migSuffix}. Click Save to persist to your user profile.`, "success");
    if (skippedBuiltIns.length) {
      toast(`Skipped built-in spell IDs (${skippedBuiltIns.join(", ")}) to protect mod defaults.`, "warn");
    }
  },
});

const WEB_DRAFT_STORAGE_KEY = "arcane_wilds_web_draft_v1";

function saveWebDraft() {
  if (state.connected) return;
  try {
    const payload = {
      userSpells: state.userSpells,
      userCombos: state.userCombos,
      userQuickCast: {
        overrideDefaults: state.userQuickCast.overrideDefaults === true,
        disableAllDefaults: state.userQuickCast.disableAllDefaults === true,
        disabledDefaults: state.userQuickCast.disabledDefaults,
        bindings: state.userQuickCast.bindings,
      },
      userUtilitySpeeds: {
        globalSpeed: state.userUtilitySpeeds.globalSpeed,
        speeds: state.userUtilitySpeeds.speeds,
        effectSpeeds: state.userUtilitySpeeds.effectSpeeds,
      },
      modConfigValues: state.modConfig.values,
    };
    window.localStorage.setItem(WEB_DRAFT_STORAGE_KEY, JSON.stringify(payload));
  } catch {
    // Ignore storage errors (private mode / quota)
  }
}

function loadWebDraft() {
  try {
    const raw = window.localStorage.getItem(WEB_DRAFT_STORAGE_KEY);
    if (!raw) return false;
    const saved = JSON.parse(raw);
    if (saved?.userSpells) {
      state.userSpells.disabledDefaults = Array.isArray(saved.userSpells.disabledDefaults) ? saved.userSpells.disabledDefaults : [];
      state.userSpells.enabledDefaults = Array.isArray(saved.userSpells.enabledDefaults) ? saved.userSpells.enabledDefaults : [];
      state.userSpells.spells = saved.userSpells.spells && typeof saved.userSpells.spells === "object" ? saved.userSpells.spells : {};
    }
    if (saved?.userCombos) {
      state.userCombos.disableAllDefaults = saved.userCombos.disableAllDefaults === true;
      state.userCombos.disabledDefaultIds = Array.isArray(saved.userCombos.disabledDefaultIds) ? saved.userCombos.disabledDefaultIds : [];
      state.userCombos.enabledDefaultIds = Array.isArray(saved.userCombos.enabledDefaultIds) ? saved.userCombos.enabledDefaultIds : [];
      state.userCombos.rules = Array.isArray(saved.userCombos.rules) ? saved.userCombos.rules : [];
    }
    if (saved?.userQuickCast) {
      state.userQuickCast.overrideDefaults = saved.userQuickCast.overrideDefaults === true;
      state.userQuickCast.disableAllDefaults = saved.userQuickCast.disableAllDefaults === true;
      state.userQuickCast.disabledDefaults = Array.isArray(saved.userQuickCast.disabledDefaults) ? saved.userQuickCast.disabledDefaults : [];
      state.userQuickCast.bindings = Array.isArray(saved.userQuickCast.bindings) ? saved.userQuickCast.bindings : [];
    }
    if (saved?.userUtilitySpeeds && typeof saved.userUtilitySpeeds === "object") {
      state.userUtilitySpeeds.globalSpeed =
        typeof saved.userUtilitySpeeds.globalSpeed === "number" && saved.userUtilitySpeeds.globalSpeed > 0
          ? saved.userUtilitySpeeds.globalSpeed
          : 1.0;
      state.userUtilitySpeeds.speeds =
        saved.userUtilitySpeeds.speeds && typeof saved.userUtilitySpeeds.speeds === "object"
          ? saved.userUtilitySpeeds.speeds
          : {};
      state.userUtilitySpeeds.effectSpeeds =
        saved.userUtilitySpeeds.effectSpeeds && typeof saved.userUtilitySpeeds.effectSpeeds === "object"
          ? saved.userUtilitySpeeds.effectSpeeds
          : {};
    }
    if (saved?.modConfigValues && typeof saved.modConfigValues === "object") {
      state.modConfig.values = { ...state.modConfig.values, ...saved.modConfigValues };
    }
    return true;
  } catch {
    return false;
  }
}

async function fetchJsonText(url) {
  const res = await fetch(url, { cache: "no-store" });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return await res.text();
}

async function tryFetchJsonText(url) {
  try {
    return await fetchJsonText(url);
  } catch {
    return null;
  }
}

async function loadStaticDefaultsAndCatalog() {
  const [catalogRaw, spellsRaw, combosRaw, qcRaw, utilRaw, versionRaw] = await Promise.all([
    tryFetchJsonText("./data/fallback_catalog.json"),
    tryFetchJsonText("./data/defaults_spells.json"),
    tryFetchJsonText("./data/defaults_combos.json"),
    tryFetchJsonText("./data/defaults_quickcast.json"),
    tryFetchJsonText("./data/defaults_utility_spells.json"),
    tryFetchJsonText("./data/version.json"),
  ]);

  if (versionRaw) {
    try {
      const ver = JSON.parse(versionRaw);
      if (ver?.modVersion) state.modVersion = String(ver.modVersion);
    } catch {
      // Ignore malformed version.json
    }
  }

  if (catalogRaw) {
    try {
      const mig = migrateDocument("detected_catalog", parseJsonc(catalogRaw));
      if (!mig.error && mig.doc) {
        catalogStore.setCatalog(mig.doc);
        if (mig.doc.modVersion && mig.doc.modVersion !== "local-fallback") {
          state.modVersion = mig.doc.modVersion;
        }
      }
    } catch (err) {
      console.warn("Static fallback catalog load failed:", err);
    }
  }

  if (spellsRaw) {
    try {
      const defSpMig = migrateDocument("custom_spells", parseJsonc(spellsRaw));
      if (!defSpMig.error && defSpMig.doc) state.defaults.spells = defSpMig.doc.spells || {};
    } catch (err) {
      console.warn("Static default spells load failed:", err);
    }
  }

  if (combosRaw) {
    try {
      const defCbMig = migrateDocument("combo_rules", parseJsonc(combosRaw));
      if (!defCbMig.error && defCbMig.doc) state.defaults.rules = defCbMig.doc.rules || [];
    } catch (err) {
      console.warn("Static default combos load failed:", err);
    }
  }

  if (qcRaw) {
    try {
      const parsedQc = JSON.parse(qcRaw);
      const list = Array.isArray(parsedQc) ? parsedQc : Array.isArray(parsedQc?.bindings) ? parsedQc.bindings : [];
      state.defaults.quickCast = list;
      state.userQuickCast.defaultBindings = structuredClone(list);
    } catch (err) {
      console.warn("Static default quick-cast load failed:", err);
    }
  }

  if (utilRaw) {
    try {
      const parsedUtil = JSON.parse(utilRaw);
      if (typeof parsedUtil?.globalSpeed === "number" && parsedUtil.globalSpeed > 0) {
        state.userUtilitySpeeds.globalSpeed = parsedUtil.globalSpeed;
      }
      if (parsedUtil?.speeds && typeof parsedUtil.speeds === "object") {
        state.userUtilitySpeeds.speeds = parsedUtil.speeds;
      }
      if (parsedUtil?.effectSpeeds && typeof parsedUtil.effectSpeeds === "object") {
        state.userUtilitySpeeds.effectSpeeds = parsedUtil.effectSpeeds;
      }
    } catch (err) {
      console.warn("Static default utility spells load failed:", err);
    }
  }
}

async function loadCatalogFromServer() {
  try {
    const raw = await fetchJsonText("/api/catalog");
    const mig = migrateDocument("detected_catalog", parseJsonc(raw));
    if (!mig.error && mig.doc) {
      catalogStore.setCatalog(mig.doc);
      if (mig.doc.modVersion) state.modVersion = mig.doc.modVersion;
      updateCountsAndStats();
    }
  } catch (err) {
    console.warn("Catalog load failed:", err);
  }
}

function safeRenderTab(name, fn) {
  try {
    fn();
  } catch (err) {
    console.error(`[ArcaneWilds Studio] Failed to render ${name} tab:`, err);
    toast(`Error rendering ${name} tab: ${err?.message || err}`, "error");
  }
}

async function bootstrap() {
  let status = null;
  try {
    status = JSON.parse(await fetchJsonText("/api/status"));
  } catch {
    status = null;
  }

  if (status?.ok) {
    state.connected = true;
    state.userDir = status.userDir || "";
    el.connectionBadge.textContent = "Connected (User Profile)";
    el.connectionBadge.title = `User Profile: ${state.userDir}\nMod Dir: ${status.modDir || ""}`;
    el.connectionBadge.className = "status-pill status-connected";
    el.standaloneBanner.classList.add("hidden");

    await loadCatalogFromServer();

    const [defaultsRaw, userSpellsRaw, userCombosRaw, userQcRaw] = await Promise.all([
      fetchJsonText("/api/defaults"),
      fetchJsonText("/api/user/spells"),
      fetchJsonText("/api/user/combos"),
      fetchJsonText("/api/user/quickcast"),
    ]);

    const defs = JSON.parse(defaultsRaw);
    const defSpMig = migrateDocument("custom_spells", parseJsonc(defs.spellsRaw || "{}"));
    if (!defSpMig.error && defSpMig.doc) state.defaults.spells = defSpMig.doc.spells || {};
    const defCbMig = migrateDocument("combo_rules", parseJsonc(defs.combosRaw || "{}"));
    if (!defCbMig.error && defCbMig.doc) state.defaults.rules = defCbMig.doc.rules || [];
    state.defaults.quickCast = Array.isArray(defs.quickCast) ? defs.quickCast : [];
    state.userQuickCast.defaultBindings = structuredClone(state.defaults.quickCast);

    const uSpMig = migrateDocument("user_spells", parseJsonc(userSpellsRaw));
    if (!uSpMig.error && uSpMig.doc) {
      state.userSpells.disabledDefaults = Array.isArray(uSpMig.doc.disabledDefaults) ? uSpMig.doc.disabledDefaults : [];
      state.userSpells.enabledDefaults = Array.isArray(uSpMig.doc.enabledDefaults) ? uSpMig.doc.enabledDefaults : [];
      state.userSpells.spells = uSpMig.doc.spells || {};
    }

    const uCbMig = migrateDocument("user_combos", parseJsonc(userCombosRaw));
    if (!uCbMig.error && uCbMig.doc) {
      state.userCombos.disableAllDefaults = uCbMig.doc.disableAllDefaults === true;
      state.userCombos.disabledDefaultIds = Array.isArray(uCbMig.doc.disabledDefaultIds) ? uCbMig.doc.disabledDefaultIds : [];
      state.userCombos.enabledDefaultIds = Array.isArray(uCbMig.doc.enabledDefaultIds) ? uCbMig.doc.enabledDefaultIds : [];
      state.userCombos.rules = Array.isArray(uCbMig.doc.rules) ? uCbMig.doc.rules : [];
    }

    const uQcMig = migrateDocument("user_quick_cast", parseJsonc(userQcRaw));
    if (!uQcMig.error && uQcMig.doc) {
      state.userQuickCast.overrideDefaults = uQcMig.doc.overrideDefaults === true;
      state.userQuickCast.disableAllDefaults = uQcMig.doc.disableAllDefaults === true;
      state.userQuickCast.disabledDefaults = Array.isArray(uQcMig.doc.disabledDefaults) ? uQcMig.doc.disabledDefaults : [];
      state.userQuickCast.bindings = Array.isArray(uQcMig.doc.bindings) ? uQcMig.doc.bindings : [];
    }

    updateCountsAndStats();
    safeRenderTab("Combos", () => combosTab.render());
    safeRenderTab("Spells", () => spellsTab.render());
    safeRenderTab("Quick-Cast", () => quickCastTab.render());
    await Promise.all([
      loadUserQuickCastPresets(),
      loadUserUtilitySpeeds(),
      loadModConfig(),
    ]);
    return;
  }

  state.connected = false;
  const isHostedWeb = window.location.protocol === "http:" || window.location.protocol === "https:";
  if (isHostedWeb) {
    el.connectionBadge.textContent = "Web Mode";
    el.connectionBadge.title = "Hosted Web Studio — edits auto-save in your browser; download JSON to install.";
    if (el.standaloneBannerText) {
      el.standaloneBannerText.innerHTML =
        '<strong>Web Mode:</strong> Your edits auto-save in this browser. Click <strong>Save</strong> or <strong>Bundle</strong> to download JSON and drop it into <code>%LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds</code>, or run <code>Launch-ArcaneWilds-Editor.bat</code> for 1-click Save.';
    }
  } else {
    el.connectionBadge.textContent = "Standalone Mode";
  }
  el.connectionBadge.className = "status-pill status-standalone";
  el.standaloneBanner.classList.remove("hidden");

  await loadStaticDefaultsAndCatalog();
  loadWebDraft();

  updateCountsAndStats();
  safeRenderTab("Combos", () => combosTab.render());
  safeRenderTab("Spells", () => spellsTab.render());
  safeRenderTab("Quick-Cast", () => quickCastTab.render());
  await Promise.all([
    loadUserQuickCastPresets(),
    loadUserUtilitySpeeds(),
    loadModConfig(),
  ]);
}

async function saveUserSpells() {
  const targetErrors = validateSpellTargets(state.userSpells.spells);
  if (targetErrors.length > 0) {
    toast(`Fix invalid cue target(s) before saving: ${targetErrors[0].message}`, "error");
    return;
  }

  const payload = {
    schemaVersion: CURRENT_VERSIONS.user_spells,
    format: FORMAT_IDS.user_spells,
    disabledDefaults: state.userSpells.disabledDefaults,
    enabledDefaults: state.userSpells.enabledDefaults,
    spells: state.userSpells.spells,
  };
  const jsonText = JSON.stringify(payload, null, 2);

  if (state.connected) {
    try {
      const res = await fetch("/api/user/spells", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: jsonText,
      });
      const data = await res.json();
      if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
      state.dirtySpells = false;
      toast("Saved user_spells.json to %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds — persists across mod updates!", "success");
    } catch (err) {
      toast(`Failed to save user_spells.json: ${err.message}`, "error");
    }
  } else {
    downloadJsonFile("user_spells.json", jsonText);
    toast("Downloaded user_spells.json (place in %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds\\).", "warn");
  }
}

async function saveUserCombos() {
  const payload = {
    schemaVersion: CURRENT_VERSIONS.user_combos,
    format: FORMAT_IDS.user_combos,
    disableAllDefaults: state.userCombos.disableAllDefaults === true,
    disabledDefaultIds: state.userCombos.disabledDefaultIds,
    enabledDefaultIds: state.userCombos.enabledDefaultIds,
    rules: state.userCombos.rules.map(cleanRuleForSave),
  };
  const jsonText = JSON.stringify(payload, null, 2);

  if (state.connected) {
    try {
      const res = await fetch("/api/user/combos", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: jsonText,
      });
      const data = await res.json();
      if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
      state.dirtyCombos = false;
      toast("Saved user_combos.json to %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds — persists across mod updates!", "success");
    } catch (err) {
      toast(`Failed to save user_combos.json: ${err.message}`, "error");
    }
  } else {
    downloadJsonFile("user_combos.json", jsonText);
    toast("Downloaded user_combos.json (place in %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds\\).", "warn");
  }
}

async function saveUserQuickCast() {
  const payload = {
    schemaVersion: CURRENT_VERSIONS.user_quick_cast,
    format: FORMAT_IDS.user_quick_cast,
    overrideDefaults: state.userQuickCast.overrideDefaults === true,
    disableAllDefaults: state.userQuickCast.disableAllDefaults === true,
    disabledDefaults: state.userQuickCast.disabledDefaults,
    bindings: state.userQuickCast.bindings,
  };
  const jsonText = JSON.stringify(payload, null, 2);

  if (state.connected) {
    try {
      const res = await fetch("/api/user/quickcast", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: jsonText,
      });
      const data = await res.json();
      if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
      state.dirtyQuickCast = false;
      toast("Saved user_quick_cast.json to %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds!", "success");
    } catch (err) {
      toast(`Failed to save user_quick_cast.json: ${err.message}`, "error");
    }
  } else {
    downloadJsonFile("user_quick_cast.json", jsonText);
    toast("Downloaded user_quick_cast.json (place in %LOCALAPPDATA%\\RSDragonwilds\\Saved\\Config\\ArcaneWilds\\).", "warn");
  }
}

async function resetUserQuickCast() {
  state.userQuickCast.overrideDefaults = false;
  state.userQuickCast.disableAllDefaults = false;
  state.userQuickCast.disabledDefaults = [];
  state.userQuickCast.bindings = [];
  if (state.connected) {
    try {
      await fetch("/api/user/quickcast", { method: "DELETE" });
    } catch {
      // Ignore
    }
  } else {
    saveWebDraft();
  }
  updateCountsAndStats();
  quickCastTab.render();
  toast("Reset Quick-Cast to mod defaults.", "info");
}

async function exportAndReveal(kind) {
  const stamp = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19);
  let envelope;
  let filename;

  if (kind === "user_spells") {
    envelope = buildExportEnvelope("user_spells", {
      disabledDefaults: state.userSpells.disabledDefaults,
      spells: state.userSpells.spells,
    }, state.modVersion);
    filename = `user_spells-${stamp}.json`;
  } else if (kind === "user_combos") {
    envelope = buildExportEnvelope("user_combos", {
      disableAllDefaults: state.userCombos.disableAllDefaults,
      disabledDefaultIds: state.userCombos.disabledDefaultIds,
      rules: state.userCombos.rules.map(cleanRuleForSave),
    }, state.modVersion);
    filename = `user_combos-${stamp}.json`;
  } else if (kind === "user_quick_cast") {
    envelope = buildExportEnvelope("user_quick_cast", {
      overrideDefaults: state.userQuickCast.overrideDefaults === true,
      disableAllDefaults: state.userQuickCast.disableAllDefaults === true,
      disabledDefaults: state.userQuickCast.disabledDefaults,
      bindings: state.userQuickCast.bindings,
    }, state.modVersion);
    filename = `user_quick_cast-${stamp}.json`;
  } else if (kind === "user_utility_spells") {
    envelope = buildExportEnvelope("user_utility_spells", {
      globalSpeed: state.userUtilitySpeeds.globalSpeed,
      speeds: state.userUtilitySpeeds.speeds,
      effectSpeeds: state.userUtilitySpeeds.effectSpeeds,
    }, state.modVersion);
    filename = `user_utility_spells-${stamp}.json`;
  } else {
    const hasCustomQc =
      state.userQuickCast.overrideDefaults ||
      state.userQuickCast.disableAllDefaults ||
      state.userQuickCast.disabledDefaults.length > 0 ||
      state.userQuickCast.bindings.length > 0;
    envelope = buildExportEnvelope("bundle", {
      disabledDefaults: state.userSpells.disabledDefaults,
      spells: state.userSpells.spells,
      disableAllDefaults: state.userCombos.disableAllDefaults,
      disabledDefaultIds: state.userCombos.disabledDefaultIds,
      rules: state.userCombos.rules.map(cleanRuleForSave),
      quickCast: hasCustomQc
        ? {
          schemaVersion: CURRENT_VERSIONS.user_quick_cast,
          format: FORMAT_IDS.user_quick_cast,
          overrideDefaults: state.userQuickCast.overrideDefaults === true,
          disableAllDefaults: state.userQuickCast.disableAllDefaults === true,
          disabledDefaults: state.userQuickCast.disabledDefaults,
          bindings: state.userQuickCast.bindings,
        }
        : undefined,
      utilitySpells: {
        schemaVersion: CURRENT_VERSIONS.user_utility_spells,
        format: FORMAT_IDS.user_utility_spells,
        globalSpeed: state.userUtilitySpeeds.globalSpeed,
        speeds: state.userUtilitySpeeds.speeds,
        effectSpeeds: state.userUtilitySpeeds.effectSpeeds,
      },
      modConfig: Object.keys(state.modConfig.values).length > 0
        ? structuredClone(state.modConfig.values)
        : undefined,
      quickCastPresets: state.userQuickCastPresets.length > 0
        ? structuredClone(state.userQuickCastPresets)
        : undefined,
    }, state.modVersion);
    filename = `arcane-wilds-user-bundle-${stamp}.json`;
  }

  const content = JSON.stringify(envelope, null, 2);

  if (state.connected) {
    try {
      const res = await fetch("/api/export", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ filename, content, openExplorer: true }),
      });
      const data = await res.json();
      if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
      toast(`Exported ${data.filename} and opened Windows Explorer!`, "success");
    } catch (err) {
      downloadJsonFile(filename, content);
      toast(`Server export failed (${err.message}); downloaded ${filename} directly instead.`, "warn");
    }
  } else {
    downloadJsonFile(filename, content);
    toast(`Downloaded ${filename} (schema v${envelope.schemaVersion}).`, "info");
  }
}

function downloadJsonFile(filename, text) {
  const blob = new Blob([text + "\n"], { type: "application/json" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

// Event bindings
el.tabBtnCombos.addEventListener("click", () => switchTab("combos"));
el.tabBtnSpells.addEventListener("click", () => switchTab("spells"));
el.tabBtnQuickCast.addEventListener("click", () => switchTab("quickcast"));

document.getElementById("btn-add-combo").addEventListener("click", () => combosTab.addNewCombo());
document.getElementById("btn-combo-new-spell").addEventListener("click", () => {
  const newId = spellsTab.createNewSpell("MyCustomSpell");
  switchTab("spells");
  toast(`Created '${newId}' — edit it here, then pick it in any Combo dropdown!`, "success");
});
document.getElementById("btn-import-combos").addEventListener("click", () => importModal.open("user_combos"));
document.getElementById("btn-export-combos").addEventListener("click", () => exportAndReveal("user_combos"));
document.getElementById("btn-save-combos").addEventListener("click", () => saveUserCombos());

document.getElementById("btn-add-spell").addEventListener("click", () => spellsTab.createNewSpell("MyCustomSpell"));
document.getElementById("btn-import-spells").addEventListener("click", () => importModal.open("user_spells"));
document.getElementById("btn-export-spells").addEventListener("click", () => exportAndReveal("user_spells"));
document.getElementById("btn-save-spells").addEventListener("click", () => saveUserSpells());

const QC_PRESETS_STORAGE_KEY = "arcane_wilds_qc_presets_v1";

async function loadUserQuickCastPresets() {
  if (state.connected) {
    try {
      const res = await fetch("/api/user/quickcast-presets", { cache: "no-store" });
      if (res.ok) {
        const doc = await res.json();
        if (Array.isArray(doc.presets)) {
          state.userQuickCastPresets = doc.presets;
          return;
        }
      }
    } catch {
      // Fall through to localStorage
    }
  }
  try {
    const raw = window.localStorage.getItem(QC_PRESETS_STORAGE_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) state.userQuickCastPresets = parsed;
    }
  } catch {
    // Ignore storage errors
  }
}

async function persistUserQuickCastPresets(nextPresets, successMsg) {
  state.userQuickCastPresets = Array.isArray(nextPresets) ? nextPresets : [];
  try {
    window.localStorage.setItem(QC_PRESETS_STORAGE_KEY, JSON.stringify(state.userQuickCastPresets));
  } catch {
    // Ignore storage errors
  }
  if (state.connected) {
    try {
      const payload = {
        schemaVersion: 1,
        format: "arcane-wilds.user_quick_cast_presets",
        presets: state.userQuickCastPresets,
      };
      const res = await fetch("/api/user/quickcast-presets", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload, null, 2),
      });
      const data = await res.json();
      if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    } catch (err) {
      toast(`Saved preset locally, but disk write failed: ${err.message}`, "warn");
      return;
    }
  }
  if (successMsg) toast(successMsg, "success");
}

const qcPresetsModal = new QuickCastPresetsModal({
  modalEl: document.getElementById("qc-preset-modal"),
  titleEl: document.getElementById("qc-preset-modal-title"),
  bodyEl: document.getElementById("qc-preset-modal-body"),
  footerEl: document.getElementById("qc-preset-modal-footer"),
  closeBtn: document.getElementById("qc-preset-modal-close"),
  getState: () => state.userQuickCast,
  getUserPresets: () => state.userQuickCastPresets,
  onSaveUserPresets: (nextPresets, msg) => {
    persistUserQuickCastPresets(nextPresets, msg);
  },
  onApplyPreset: ({ preset, mode, disableAllDefaults }) => {
    const incoming = structuredClone(preset.bindings || []);
    if (mode === "replace") {
      state.userQuickCast.bindings = incoming;
    } else {
      state.userQuickCast.bindings = [...state.userQuickCast.bindings, ...incoming];
    }
    if (disableAllDefaults) {
      state.userQuickCast.disableAllDefaults = true;
    }
    state.dirtyQuickCast = true;
    saveWebDraft();
    updateCountsAndStats();
    quickCastTab.render();
    toast(
      `Applied preset '${preset.name}' (${mode}, ${incoming.length} binding${incoming.length === 1 ? "" : "s"}). Click Save Quick-Cast to persist.`,
      "success"
    );
  },
});

document.getElementById("btn-add-qc").addEventListener("click", () => quickCastTab.addBinding());
document.getElementById("btn-qc-presets").addEventListener("click", () => qcPresetsModal.open("load"));
document.getElementById("btn-reset-qc").addEventListener("click", () => resetUserQuickCast());
document.getElementById("btn-import-qc").addEventListener("click", () => importModal.open("user_quick_cast"));
document.getElementById("btn-export-qc").addEventListener("click", () => exportAndReveal("user_quick_cast"));
const utilityTab = new UtilityTab({
  listEl: document.getElementById("util-list"),
  searchEl: document.getElementById("util-search"),
  globalSpeedEl: document.getElementById("util-global-speed"),
  badgeEl: el.badgeUtilCount,
  catalogStore,
  getState: () => state.userUtilitySpeeds,
  onDirty: () => {
    state.dirtyUtility = true;
    saveWebDraft();
  },
});

async function loadUserUtilitySpeeds() {
  if (!state.connected) {
    utilityTab.render();
    return;
  }
  try {
    const res = await fetch("/api/user/utility-speeds");
    if (res.ok) {
      const doc = await res.json();
      state.userUtilitySpeeds.globalSpeed = typeof doc.globalSpeed === "number" && doc.globalSpeed > 0 ? doc.globalSpeed : 1.0;
      state.userUtilitySpeeds.speeds = (doc.speeds && typeof doc.speeds === "object") ? doc.speeds : {};
      state.userUtilitySpeeds.effectSpeeds = (doc.effectSpeeds && typeof doc.effectSpeeds === "object") ? doc.effectSpeeds : {};
    }
  } catch {
    // Keep defaults
  }
  utilityTab.render();
}

async function saveUserUtilitySpeeds() {
  const payload = {
    schemaVersion: 1,
    format: "arcane-wilds.user_utility_spells",
    globalSpeed: state.userUtilitySpeeds.globalSpeed,
    speeds: state.userUtilitySpeeds.speeds,
    effectSpeeds: state.userUtilitySpeeds.effectSpeeds,
  };
  const jsonText = JSON.stringify(payload, null, 2) + "\n";
  if (!state.connected) {
    saveWebDraft();
    downloadJsonFile("user_utility_spells.json", jsonText.trimEnd());
    state.dirtyUtility = false;
    toast("Saved draft to browser localStorage & downloaded user_utility_spells.json!", "success");
    return;
  }
  try {
    const res = await fetch("/api/user/utility-spells", {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: jsonText,
    });
    const data = await res.json();
    if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    state.dirtyUtility = false;
    toast("Saved user_utility_spells.json (hot-reloaded automatically in-game)!", "success");
  } catch (err) {
    toast(`Failed to save user_utility_spells.json: ${err.message}`, "error");
  }
}

async function resetUserUtilitySpeeds() {
  state.userUtilitySpeeds = {
    globalSpeed: 1.0,
    speeds: {
      USD_Rocksplosion: 3.0,
      USD_AxtralProjection: 3.0,
      USD_Splinter: 3.0,
      USD_AccessPersonalChest: 3.0,
      USD_EnchantWeapon_Water: 3.0,
      USD_EnchantWeapon_Fire: 3.0,
      USD_EnchantWeapon_Earth: 3.0,
      USD_EnchantWeapon_Air: 3.0,
      USD_FerociousFurnace: 3.0,
      USD_HomeTeleport: 3.0,
      USD_MagicalMending: 3.0,
      USD_SpeedupStation: 3.0,
      USD_PhaseDash: 3.0,
      USD_Windstep: 3.0,
      USD_Vengeance: 3.0,
      USD_TempestShield: 3.0,
    },
    effectSpeeds: {
      USD_AxtralProjection: 3.0,
      USD_Rocksplosion: 1.5,
      USD_Splinter: 3.0,
      USD_AccessPersonalChest: 3.0,
      USD_FerociousFurnace: 3.0,
      USD_HomeTeleport: 3.0,
    },
  };
  state.dirtyUtility = false;
  if (state.connected) {
    try {
      await fetch("/api/user/utility-speeds", { method: "DELETE" });
    } catch {
      // Ignore
    }
  }
  utilityTab.render();
  toast("Reset Utility Spell speeds to mod defaults (3.0x on Splinter, Axtral Projection, Rocksplosion).", "info");
}

el.tabBtnUtility?.addEventListener("click", () => {
  switchTab("utility");
  utilityTab.render();
});
document.getElementById("btn-save-util")?.addEventListener("click", () => saveUserUtilitySpeeds());
document.getElementById("btn-reset-util")?.addEventListener("click", () => resetUserUtilitySpeeds());
document.getElementById("btn-import-util")?.addEventListener("click", () => importModal.open("user_utility_spells"));
document.getElementById("btn-export-util")?.addEventListener("click", () => exportAndReveal("user_utility_spells"));
document.getElementById("btn-header-import-bundle")?.addEventListener("click", () => importModal.open("bundle"));
document.getElementById("btn-header-export-bundle")?.addEventListener("click", () => exportAndReveal("bundle"));

// --- View / Copy JSON Modal (available on every tab) ---
let currentJsonViewFilename = "export.json";
const jsonViewModal = document.getElementById("json-view-modal");
const jsonViewTitle = document.getElementById("json-view-title");
const jsonViewText = document.getElementById("json-view-text");

function buildJsonForTab(kind) {
  if (kind === "mod_config") {
    return {
      title: "Mod Settings (config.txt values)",
      filename: "config_settings.json",
      text: JSON.stringify(state.modConfig.values, null, 2),
    };
  }
  if (kind === "user_spells") {
    const env = buildExportEnvelope("user_spells", {
      disabledDefaults: state.userSpells.disabledDefaults,
      spells: state.userSpells.spells,
    }, state.modVersion);
    return { title: "user_spells.json", filename: "user_spells.json", text: JSON.stringify(env, null, 2) };
  }
  if (kind === "user_combos") {
    const env = buildExportEnvelope("user_combos", {
      disableAllDefaults: state.userCombos.disableAllDefaults,
      disabledDefaultIds: state.userCombos.disabledDefaultIds,
      rules: state.userCombos.rules.map(cleanRuleForSave),
    }, state.modVersion);
    return { title: "user_combos.json", filename: "user_combos.json", text: JSON.stringify(env, null, 2) };
  }
  if (kind === "user_quick_cast") {
    const env = buildExportEnvelope("user_quick_cast", {
      overrideDefaults: state.userQuickCast.overrideDefaults === true,
      disableAllDefaults: state.userQuickCast.disableAllDefaults === true,
      disabledDefaults: state.userQuickCast.disabledDefaults,
      bindings: state.userQuickCast.bindings,
    }, state.modVersion);
    return { title: "user_quick_cast.json", filename: "user_quick_cast.json", text: JSON.stringify(env, null, 2) };
  }
  const env = buildExportEnvelope("user_utility_spells", {
    globalSpeed: state.userUtilitySpeeds.globalSpeed,
    speeds: state.userUtilitySpeeds.speeds,
    effectSpeeds: state.userUtilitySpeeds.effectSpeeds,
  }, state.modVersion);
  return { title: "user_utility_spells.json", filename: "user_utility_spells.json", text: JSON.stringify(env, null, 2) };
}

function openJsonViewer(kind) {
  if (!jsonViewModal || !jsonViewText) return;
  const { title, filename, text } = buildJsonForTab(kind);
  currentJsonViewFilename = filename;
  if (jsonViewTitle) jsonViewTitle.textContent = `View JSON — ${title}`;
  jsonViewText.value = text;
  jsonViewModal.classList.remove("hidden");
  jsonViewText.focus();
  jsonViewText.select();
}

function closeJsonViewer() {
  jsonViewModal?.classList.add("hidden");
}

document.getElementById("json-view-close")?.addEventListener("click", closeJsonViewer);
document.getElementById("json-view-done")?.addEventListener("click", closeJsonViewer);
jsonViewModal?.addEventListener("click", (e) => { if (e.target === jsonViewModal) closeJsonViewer(); });
document.getElementById("json-view-copy")?.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(jsonViewText.value);
    toast(`Copied ${currentJsonViewFilename} to clipboard!`, "success");
  } catch {
    jsonViewText.select();
    document.execCommand("copy");
    toast(`Copied ${currentJsonViewFilename} to clipboard!`, "success");
  }
});
document.getElementById("json-view-download")?.addEventListener("click", () => {
  downloadJsonFile(currentJsonViewFilename, jsonViewText.value);
  toast(`Downloaded ${currentJsonViewFilename}.`, "info");
});

document.getElementById("btn-view-json-combos")?.addEventListener("click", () => openJsonViewer("user_combos"));
document.getElementById("btn-view-json-spells")?.addEventListener("click", () => openJsonViewer("user_spells"));
document.getElementById("btn-view-json-util")?.addEventListener("click", () => openJsonViewer("user_utility_spells"));
document.getElementById("btn-view-json-qc")?.addEventListener("click", () => openJsonViewer("user_quick_cast"));
document.getElementById("btn-view-json-config")?.addEventListener("click", () => openJsonViewer("mod_config"));

const configTab = new ConfigTab({
  containerEl: document.getElementById("config-list"),
  searchEl: document.getElementById("config-search"),
  badgeEl: el.badgeConfigCount,
  modeBadgeEl: document.getElementById("config-mode-badge"),
  getState: () => state.modConfig,
  getSpellNames: () => {
    const names = new Set();
    for (const k of Object.keys(state.userSpells.spells)) names.add(k);
    for (const k of Object.keys(state.defaults.spells)) names.add(k);
    return Array.from(names).sort((a, b) => a.localeCompare(b));
  },
  onDirty: () => {
    state.dirtyConfig = true;
  },
});

async function loadModConfig({ showToast = false } = {}) {
  if (!state.connected) {
    // Try loading staged ./data/modmenu.json (GitHub Pages / standalone bundle) first,
    // then fall back to ../modmenu.json when opened directly from the mod's editor/ folder.
    const rawMenu =
      (await tryFetchJsonText("./data/modmenu.json")) ||
      (await tryFetchJsonText("../modmenu.json"));
    if (rawMenu) {
      try {
        const schema = JSON.parse(rawMenu);
        state.modConfig.schema = schema;
        state.modConfig.configFile = schema?.config?.file || "config.txt";
        const existingVals = (state.modConfig.values && typeof state.modConfig.values === "object")
          ? state.modConfig.values
          : {};
        const vals = {};
        for (const s of schema?.settings || []) {
          if (s && s.type !== "header" && s.key) {
            vals[s.key] = Object.prototype.hasOwnProperty.call(existingVals, s.key)
              ? coerceSettingValue(s, existingVals[s.key])
              : s.default;
          }
        }
        state.modConfig.values = vals;
      } catch {
        // Ignore parse error
      }
    }
    configTab.render();
    return;
  }
  try {
    const res = await fetch("/api/config", { cache: "no-store" });
    if (res.ok) {
      const data = await res.json();
      state.modConfig.configFile = data.configFile || "config.txt";
      state.modConfig.schema = data.schema || null;
      const rawVals = (data.values && typeof data.values === "object") ? data.values : {};
      const coerced = {};
      for (const s of state.modConfig.schema?.settings || []) {
        if (!s || s.type === "header" || !s.key) continue;
        coerced[s.key] = coerceSettingValue(s, rawVals[s.key]);
      }
      state.modConfig.values = coerced;
      state.dirtyConfig = false;
      if (showToast) {
        toast(`Reloaded ${state.modConfig.configFile} from mod folder.`, "info");
      }
    }
  } catch (err) {
    if (showToast) {
      toast(`Failed to load config.txt: ${err.message}`, "error");
    }
  }
  configTab.render();
}

async function saveModConfig() {
  if (!state.connected) {
    toast("Start the local editor server (Launch-ArcaneWilds-Editor.bat or SHIFT + F9) to save config.txt directly.", "warn");
    return;
  }
  try {
    const res = await fetch("/api/config", {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ values: state.modConfig.values }),
    });
    const data = await res.json();
    if (!res.ok || !data.ok) throw new Error(data.error || `HTTP ${res.status}`);
    state.dirtyConfig = false;
    configTab.updateBadges();
    toast(`Saved ${state.modConfig.configFile} (hot-reloaded automatically in-game)!`, "success");
  } catch (err) {
    toast(`Failed to save ${state.modConfig.configFile}: ${err.message}`, "error");
  }
}

el.tabBtnConfig?.addEventListener("click", () => {
  switchTab("config");
  configTab.render();
});
document.getElementById("btn-save-config")?.addEventListener("click", () => saveModConfig());
document.getElementById("btn-reload-config")?.addEventListener("click", () => loadModConfig({ showToast: true }));
document.getElementById("btn-reset-config")?.addEventListener("click", () => {
  configTab.resetAllToDefaults();
  toast("Reset all settings to defaults. Click Save Settings to write to config.txt.", "info");
});

document.getElementById("btn-save-qc").addEventListener("click", () => saveUserQuickCast());


el.btnOpenUserDir.addEventListener("click", async () => {
  if (!state.connected) {
    toast("Run Launch-ArcaneWilds-Editor.bat to open the persistent user folder directly.", "warn");
    return;
  }
  await fetch("/api/open-user-dir", { method: "POST" });
});

el.btnRefreshCatalog.addEventListener("click", async () => {
  if (!state.connected) {
    el.fileInputCatalog.click();
    return;
  }
  await loadCatalogFromServer();
  combosTab.render();
  spellsTab.render();
  quickCastTab.render();
  toast("Refreshed detected asset catalog from mod folder.", "info");
});

el.btnLoadCatalogFile.addEventListener("click", () => el.fileInputCatalog.click());
el.fileInputCatalog.addEventListener("change", () => {
  const file = el.fileInputCatalog.files?.[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onload = () => {
    try {
      const mig = migrateDocument("detected_catalog", parseJsonc(String(reader.result || "")));
      if (mig.error) throw new Error(mig.error);
      catalogStore.setCatalog(mig.doc);
      updateCountsAndStats();
      combosTab.render();
      spellsTab.render();
      quickCastTab.render();
      toast(`Loaded ${file.name} (${catalogStore.getStats().detectedSpells} spells, ${catalogStore.getStats().vfx} VFX, ${catalogStore.getStats().sfx} SFX).`, "success");
    } catch (err) {
      toast(`Failed to load catalog: ${err.message}`, "error");
    }
  };
  reader.readAsText(file);
});

function syncTabFromUrl() {
  switchTab(getTabFromUrl(), { updateUrl: false });
}

window.addEventListener("hashchange", syncTabFromUrl);
window.addEventListener("popstate", syncTabFromUrl);

// Restore active tab from URL hash/query on initial load
switchTab(getTabFromUrl(), { updateUrl: true, replaceUrl: true });

bootstrap();
