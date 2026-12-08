// @ts-check
// Arcane Wilds - View / Copy / Download JSON Modal

import { buildExportEnvelope } from "./schema_migrator.js";
import { cleanRuleForSave } from "./combos_tab.js";

/**
 * Build display metadata and formatted JSON text for a given tab kind.
 * @param {string} kind
 * @param {any} state
 * @returns {{ title: string, filename: string, text: string }}
 */
export function buildJsonForTab(kind, state) {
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

/**
 * Wire up the View / Copy / Download JSON modal and tab buttons.
 * @param {{ state: any, toast: (msg: string, type?: string) => void, downloadJsonFile: (filename: string, text: string) => void }} opts
 */
export function initJsonViewer({ state, toast, downloadJsonFile }) {
  let currentJsonViewFilename = "export.json";
  const jsonViewModal = document.getElementById("json-view-modal");
  const jsonViewTitle = document.getElementById("json-view-title");
  const jsonViewText = document.getElementById("json-view-text") as HTMLTextAreaElement | null;

  /** @param {string} kind */
  function openJsonViewer(kind) {
    if (!jsonViewModal || !jsonViewText) return;
    const { title, filename, text } = buildJsonForTab(kind, state);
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

  return { openJsonViewer, closeJsonViewer };
}
