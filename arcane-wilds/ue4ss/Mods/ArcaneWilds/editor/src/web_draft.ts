// @ts-check
// Arcane Wilds - LocalStorage Web Draft Persistence (offline / static preview mode)

export const WEB_DRAFT_STORAGE_KEY = "arcane_wilds_web_draft_v1";

/**
 * Persist current in-memory editor state to localStorage when not connected to the local server.
 * @param {any} state
 */
export function saveWebDraft(state) {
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

/**
 * Restore saved draft from localStorage into editor state.
 * @param {any} state
 * @returns {boolean}
 */
export function loadWebDraft(state) {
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
