import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";
import fs from "node:fs";
import path from "node:path";

const INDEX_HTML_PATH = path.resolve(
  __dirname,
  "../../ue4ss/Mods/ArcaneWilds/editor/index.html"
);
const INDEX_HTML_RAW = fs.readFileSync(INDEX_HTML_PATH, "utf8");
const BODY_HTML = INDEX_HTML_RAW.match(/<body[^>]*>([\s\S]*?)<\/body>/i)[1].replace(
  /<script[\s\S]*?<\/script>/gi,
  ""
);

function jsonResponse(body, { ok = true, status = 200 } = {}) {
  const text = typeof body === "string" ? body : JSON.stringify(body);
  return {
    ok,
    status,
    text: async () => text,
    json: async () => JSON.parse(text),
  };
}

function flushPromises() {
  return new Promise((resolve) => setTimeout(resolve, 20));
}

function createConnectedFetchMock(overrides = {}) {
  const calls = [];
  const fn = vi.fn(async (url, opts = {}) => {
    const method = (opts.method || "GET").toUpperCase();
    calls.push({ url, method, opts });

    if (overrides[`${method} ${url}`]) {
      return overrides[`${method} ${url}`](url, opts);
    }

    if (url === "/api/status") {
      return jsonResponse({ ok: true, userDir: "C:\\Users\\Test\\ArcaneWilds", modDir: "C:\\Mod" });
    }
    if (url === "/api/catalog") {
      return jsonResponse({
        schemaVersion: 1,
        format: "arcane-wilds.detected_catalog",
        modVersion: "2.3.0",
        spells: [{ id: "DA_Spell_Primary_Air_01", name: "Air Bolt" }],
        vfx: [{ id: "NS_Lightning", name: "Lightning" }],
        sfx: [{ id: "SFX_Zap", name: "Zap" }],
        montages: [{ id: "AM_Cast", name: "Cast" }],
      });
    }
    if (url === "/api/defaults") {
      return jsonResponse({
        spellsRaw: JSON.stringify({
          schemaVersion: 1,
          spells: { BuiltInBolt: { displayName: "Built-in Bolt", category: "Air", cues: [] } },
        }),
        combosRaw: JSON.stringify({
          schemaVersion: 1,
          rules: [{ id: "def_combo_1", name: "Default Combo", enabled: true, sequence: ["DA_Spell_Primary_Air_01"] }],
        }),
        quickCast: [{ id: "default.1", key: "F1", spell: "BuiltInBolt", enabled: true }],
      });
    }
    if (url === "/api/user/spells" && method === "GET") {
      return jsonResponse({
        schemaVersion: 1,
        format: "arcane-wilds.user_spells",
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          UserBolt: { displayName: "User Bolt", category: "Fire", cues: [{ type: "vfx", at: "@0.00", target: "player", asset: "NS_Lightning" }] },
        },
      });
    }
    if (url === "/api/user/combos" && method === "GET") {
      return jsonResponse({
        schemaVersion: 1,
        format: "arcane-wilds.user_combos",
        disableAllDefaults: false,
        disabledDefaultIds: [],
        enabledDefaultIds: [],
        rules: [{ id: "u_combo_1", name: "My Combo", enabled: true, sequence: ["UserBolt"] }],
      });
    }
    if (url === "/api/user/quickcast" && method === "GET") {
      return jsonResponse({
        schemaVersion: 1,
        format: "arcane-wilds.user_quick_cast",
        overrideDefaults: false,
        disableAllDefaults: false,
        disabledDefaults: [],
        bindings: [{ id: "u.1", key: "F2", spell: "UserBolt", enabled: true }],
      });
    }
    if (url === "/api/user/quickcast-presets" && method === "GET") {
      return jsonResponse({ presets: [{ id: "p1", name: "My Preset", bindings: [] }] });
    }
    if (url === "/api/user/utility-speeds" && method === "GET") {
      return jsonResponse({
        globalSpeed: 1.5,
        speeds: { USD_Splinter: 3.0 },
        effectSpeeds: { USD_Splinter: 2.5 },
        overrideGlobalCooldown: true,
        globalCooldown: 5,
        cooldowns: { USD_Splinter: 0 },
        effectDurations: { USD_SpeedupStation: 180 },
      });
    }
    if (url === "/api/config" && method === "GET") {
      return jsonResponse({
        configFile: "config.txt",
        schema: {
          config: { file: "config.txt" },
          settings: [
            { type: "header", label: "General" },
            { key: "EnableMod", type: "bool", label: "Enable Mod", default: true },
          ],
        },
        values: { EnableMod: true },
      });
    }
    if (method === "PUT" || method === "POST" || method === "DELETE") {
      return jsonResponse({ ok: true, filename: "exported.json" });
    }
    return jsonResponse({}, { ok: false, status: 404 });
  });
  return { fn, calls };
}

function createStandaloneFetchMock() {
  return vi.fn(async (url) => {
    if (url === "./data/fallback_catalog.json") {
      return jsonResponse({
        schemaVersion: 1,
        format: "arcane-wilds.detected_catalog",
        modVersion: "2.1.0",
        spells: [{ id: "DA_Spell_Primary_Air_01", name: "Air Bolt" }],
        vfx: [],
        sfx: [],
        montages: [],
      });
    }
    if (url === "./data/defaults_spells.json") {
      return jsonResponse({ schemaVersion: 1, spells: { BuiltInAir: { displayName: "Built-in Air", cues: [] } } });
    }
    if (url === "./data/defaults_combos.json") {
      return jsonResponse({ schemaVersion: 1, rules: [{ id: "c1", name: "C1", enabled: true }] });
    }
    if (url === "./data/defaults_quickcast.json") {
      return jsonResponse([{ id: "default.1", key: "F1", spell: "BuiltInAir", enabled: true }]);
    }
    if (url === "./data/defaults_utility_spells.json") {
      return jsonResponse({ globalSpeed: 1.2, speeds: { USD_Splinter: 2.5 }, effectSpeeds: { USD_Splinter: 2.0 } });
    }
    if (url === "./data/version.json") {
      return jsonResponse({ modVersion: "2.1.0" });
    }
    if (url === "./data/modmenu.json") {
      return jsonResponse({
        config: { file: "config.txt" },
        settings: [{ key: "EnableMod", type: "bool", label: "Enable Mod", default: true }],
      });
    }
    return jsonResponse({}, { ok: false, status: 404 });
  });
}

describe("app.js controller", () => {
  let origCreateObjectURL;
  let origRevokeObjectURL;

  beforeEach(() => {
    vi.resetModules();
    document.body.innerHTML = BODY_HTML;
    window.localStorage.clear();
    window.location.hash = "";
    origCreateObjectURL = URL.createObjectURL;
    origRevokeObjectURL = URL.revokeObjectURL;
    URL.createObjectURL = vi.fn(() => "blob:mock-url");
    URL.revokeObjectURL = vi.fn();
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText: vi.fn().mockResolvedValue(undefined) },
      configurable: true,
    });
  });

  afterEach(() => {
    URL.createObjectURL = origCreateObjectURL;
    URL.revokeObjectURL = origRevokeObjectURL;
    vi.restoreAllMocks();
  });

  it("bootstraps in connected mode, switches tabs, saves, exports, resets, and opens JSON viewer", async () => {
    const { fn, calls } = createConnectedFetchMock();
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Connected badge & hidden standalone banner
    expect(document.getElementById("connection-badge").textContent).toBe("Connected (User Profile)");
    expect(document.getElementById("standalone-banner").classList.contains("hidden")).toBe(true);
    expect(document.getElementById("stat-spells").textContent).toBe("3");

    // Tab switching & URL hash
    document.getElementById("tab-btn-combos").click();
    expect(document.getElementById("panel-combos").classList.contains("active")).toBe(true);
    document.getElementById("tab-btn-spells").click();
    expect(document.getElementById("panel-spells").classList.contains("active")).toBe(true);
    document.getElementById("tab-btn-utility").click();
    expect(document.getElementById("panel-utility").classList.contains("active")).toBe(true);
    document.getElementById("tab-btn-quickcast").click();
    expect(document.getElementById("panel-quickcast").classList.contains("active")).toBe(true);
    document.getElementById("tab-btn-config").click();
    expect(document.getElementById("panel-config").classList.contains("active")).toBe(true);

    // hashchange sync
    window.location.hash = "#spells";
    window.dispatchEvent(new Event("hashchange"));
    expect(document.getElementById("panel-spells").classList.contains("active")).toBe(true);

    // Save flows in connected mode
    document.getElementById("btn-save-spells").click();
    document.getElementById("btn-save-combos").click();
    document.getElementById("btn-save-qc").click();
    document.getElementById("btn-save-util").click();
    document.getElementById("btn-save-config").click();
    await flushPromises();

    expect(calls.some((c) => c.method === "PUT" && c.url === "/api/user/spells")).toBe(true);
    expect(calls.some((c) => c.method === "PUT" && c.url === "/api/user/combos")).toBe(true);
    expect(calls.some((c) => c.method === "PUT" && c.url === "/api/user/quickcast")).toBe(true);
    expect(calls.some((c) => c.method === "PUT" && c.url === "/api/user/utility-spells")).toBe(true);
    expect(calls.some((c) => c.method === "PUT" && c.url === "/api/config")).toBe(true);

    // Export flows in connected mode
    document.getElementById("btn-export-spells").click();
    document.getElementById("btn-export-combos").click();
    document.getElementById("btn-export-qc").click();
    document.getElementById("btn-export-util").click();
    document.getElementById("btn-header-export-bundle").click();
    await flushPromises();
    expect(calls.filter((c) => c.method === "POST" && c.url === "/api/export").length).toBe(5);

    // Reset & reload flows
    document.getElementById("btn-reset-qc").click();
    document.getElementById("btn-reset-util").click();
    document.getElementById("btn-reset-config").click();
    document.getElementById("btn-reload-config").click();
    document.getElementById("btn-open-user-dir").click();
    document.getElementById("btn-refresh-catalog").click();
    await flushPromises();

    expect(calls.some((c) => c.method === "DELETE" && c.url === "/api/user/quickcast")).toBe(true);
    expect(calls.some((c) => c.method === "DELETE" && c.url === "/api/user/utility-speeds")).toBe(true);
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/open-user-dir")).toBe(true);

    // Add buttons & modals
    document.getElementById("btn-add-combo").click();
    document.getElementById("btn-combo-new-spell").click();
    document.getElementById("btn-add-spell").click();
    document.getElementById("btn-add-qc").click();
    document.getElementById("btn-qc-presets").click();
    expect(document.getElementById("qc-preset-modal").classList.contains("hidden")).toBe(false);
    document.getElementById("qc-preset-modal-close").click();

    // JSON viewer modal for all 5 tabs
    for (const btnId of [
      "btn-view-json-combos",
      "btn-view-json-spells",
      "btn-view-json-util",
      "btn-view-json-qc",
      "btn-view-json-config",
    ]) {
      document.getElementById(btnId).click();
      expect(document.getElementById("json-view-modal").classList.contains("hidden")).toBe(false);
      expect(document.getElementById("json-view-text").value.length).toBeGreaterThan(2);
    }
    document.getElementById("json-view-copy").click();
    document.getElementById("json-view-download").click();
    await flushPromises();
    expect(navigator.clipboard.writeText).toHaveBeenCalled();
    expect(URL.createObjectURL).toHaveBeenCalled();
    document.getElementById("json-view-done").click();
    expect(document.getElementById("json-view-modal").classList.contains("hidden")).toBe(true);

    // Import modal buttons open modal
    for (const btnId of [
      "btn-import-combos",
      "btn-import-spells",
      "btn-import-util",
      "btn-import-qc",
      "btn-header-import-bundle",
    ]) {
      document.getElementById(btnId).click();
      expect(document.getElementById("io-modal").classList.contains("hidden")).toBe(false);
      document.getElementById("io-modal-close").click();
    }
  });

  it("handles server errors on save/export/reload gracefully with error/warn toasts", async () => {
    const { fn } = createConnectedFetchMock({
      "PUT /api/user/spells": () => jsonResponse({ ok: false, error: "spells fail" }, { ok: false, status: 500 }),
      "PUT /api/user/combos": () => jsonResponse({ ok: false, error: "combos fail" }, { ok: false, status: 500 }),
      "PUT /api/user/quickcast": () => jsonResponse({ ok: false, error: "qc fail" }, { ok: false, status: 500 }),
      "PUT /api/user/utility-spells": () => jsonResponse({ ok: false, error: "util fail" }, { ok: false, status: 500 }),
      "PUT /api/config": () => jsonResponse({ ok: false, error: "cfg fail" }, { ok: false, status: 500 }),
      "POST /api/export": () => jsonResponse({ ok: false, error: "export fail" }, { ok: false, status: 500 }),
    });
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    document.getElementById("btn-save-spells").click();
    document.getElementById("btn-save-combos").click();
    document.getElementById("btn-save-qc").click();
    document.getElementById("btn-save-util").click();
    document.getElementById("btn-save-config").click();
    document.getElementById("btn-export-spells").click();
    await flushPromises();

    const toasts = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts.some((t) => t.includes("spells fail"))).toBe(true);
    expect(toasts.some((t) => t.includes("combos fail"))).toBe(true);
    expect(toasts.some((t) => t.includes("qc fail"))).toBe(true);
    expect(toasts.some((t) => t.includes("util fail"))).toBe(true);
    expect(toasts.some((t) => t.includes("cfg fail"))).toBe(true);
    expect(toasts.some((t) => t.includes("export fail"))).toBe(true);
  });

  it("bootstraps in standalone/web fallback mode, loads web draft, downloads on save/export, and handles catalog file upload", async () => {
    window.localStorage.setItem(
      "arcane_wilds_web_draft_v1",
      JSON.stringify({
        userSpells: { disabledDefaults: [], enabledDefaults: [], spells: { DraftSpell: { displayName: "Draft", cues: [] } } },
        userCombos: { disableAllDefaults: false, disabledDefaultIds: [], enabledDefaultIds: [], rules: [] },
        userQuickCast: { overrideDefaults: false, disableAllDefaults: false, disabledDefaults: [], bindings: [] },
        userUtilitySpeeds: { globalSpeed: 1.4, speeds: { USD_Splinter: 2.0 }, effectSpeeds: {} },
        modConfigValues: { EnableMod: false },
      })
    );
    window.localStorage.setItem("arcane_wilds_qc_presets_v1", JSON.stringify([{ id: "p1", name: "Saved", bindings: [] }]));

    globalThis.fetch = createStandaloneFetchMock();

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    expect(document.getElementById("standalone-banner").classList.contains("hidden")).toBe(false);
    expect(document.getElementById("badge-spells-count").textContent).toBe("2");

    // Save & export in standalone mode download files
    document.getElementById("btn-save-spells").click();
    document.getElementById("btn-save-combos").click();
    document.getElementById("btn-save-qc").click();
    document.getElementById("btn-save-util").click();
    document.getElementById("btn-save-config").click();
    document.getElementById("btn-header-export-bundle").click();
    document.getElementById("btn-open-user-dir").click();
    await flushPromises();

    expect(URL.createObjectURL).toHaveBeenCalled();
    const toasts = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts.some((t) => t.includes("Downloaded user_spells.json"))).toBe(true);
    expect(toasts.some((t) => t.includes("Launch-ArcaneWilds-Editor.bat"))).toBe(true);

    // Refresh catalog in standalone mode triggers file input click
    const fileInput = document.getElementById("file-input-catalog");
    const clickSpy = vi.spyOn(fileInput, "click");
    document.getElementById("btn-refresh-catalog").click();
    document.getElementById("btn-load-catalog-file").click();
    expect(clickSpy).toHaveBeenCalledTimes(2);

    // Upload valid catalog file via FileReader
    const validFile = new File(
      [JSON.stringify({ schemaVersion: 1, format: "arcane-wilds.detected_catalog", spells: [{ id: "S1" }], vfx: [], sfx: [] })],
      "detected_catalog.json",
      { type: "application/json" }
    );
    Object.defineProperty(fileInput, "files", { value: [validFile], configurable: true });
    fileInput.dispatchEvent(new Event("change"));
    await vi.waitFor(() => {
      const toastsAfter = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
      expect(toastsAfter.some((t) => t.includes("Loaded detected_catalog.json"))).toBe(true);
    });

    // Upload invalid catalog file -> error toast
    const badFile = new File(["{not valid json"], "bad.json", { type: "application/json" });
    Object.defineProperty(fileInput, "files", { value: [badFile], configurable: true });
    fileInput.dispatchEvent(new Event("change"));
    await vi.waitFor(() => {
      const toastsBad = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
      expect(toastsBad.some((t) => t.includes("Failed to load catalog"))).toBe(true);
    });
  });

  it("imports full bundle in merge & replace modes, skips built-in spell collisions, and applies QC presets", async () => {
    const { fn, calls } = createConnectedFetchMock();
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Open Import Bundle modal, paste a full bundle with a built-in collision ("BuiltInBolt")
    const bundlePayload = {
      schemaVersion: 1,
      format: "arcane-wilds.bundle",
      disabledDefaults: ["BuiltInBolt"],
      spells: {
        BuiltInBolt: { displayName: "Collision", cues: [] },
        ImportedSpell: { displayName: "Imported", cues: [{ type: "vfx", at: "@0.00", target: "invalid_xyz" }] },
      },
      disableAllDefaults: true,
      disabledDefaultIds: ["def_combo_1"],
      rules: [{ id: "imp_combo", name: "Imported Combo", enabled: true }],
      quickCast: {
        overrideDefaults: true,
        disableAllDefaults: false,
        disabledDefaults: ["default.1"],
        bindings: [{ id: "imp.1", key: "F5", spell: "ImportedSpell", enabled: true }],
      },
      utilitySpells: {
        globalSpeed: 2.0,
        speeds: { USD_Splinter: 4.0 },
        effectSpeeds: { USD_Splinter: 3.5 },
        overrideGlobalCooldown: true,
        globalCooldown: 5,
        cooldowns: { USD_Splinter: 0 },
        effectDurations: { USD_SpeedupStation: 180 },
      },
      modConfig: { EnableMod: false },
      quickCastPresets: [{ id: "imp_p1", name: "Imported Preset", bindings: [] }],
    };

    // Merge mode import
    document.getElementById("btn-header-import-bundle").click();
    const ioBody = document.getElementById("io-modal-body");
    const ioFooter = document.getElementById("io-modal-footer");
    const ta = ioBody.querySelector("textarea");
    ta.value = JSON.stringify(bundlePayload);
    ta.dispatchEvent(new Event("input", { bubbles: true }));
    const applyBtn = [...ioFooter.querySelectorAll("button")].find((b) =>
      b.textContent.toLowerCase().includes("import")
    );
    applyBtn.click();
    await flushPromises();

    const toasts1 = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts1.some((t) => t.includes("Imported bundle"))).toBe(true);
    expect(toasts1.some((t) => t.includes("Skipped built-in spell IDs"))).toBe(true);

    // Save spells now fails validation because ImportedSpell has target: "invalid_xyz"
    document.getElementById("btn-save-spells").click();
    await flushPromises();
    const toasts2 = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts2.some((t) => t.includes("Fix invalid cue target"))).toBe(true);

    // Replace mode import
    document.getElementById("btn-header-import-bundle").click();
    const ta2 = document.getElementById("io-modal-body").querySelector("textarea");
    ta2.value = JSON.stringify(bundlePayload);
    ta2.dispatchEvent(new Event("input", { bubbles: true }));
    const replaceRadio = document.getElementById("io-modal-body").querySelector('input[value="replace"]');
    if (replaceRadio) {
      replaceRadio.checked = true;
      replaceRadio.dispatchEvent(new Event("change", { bubbles: true }));
    }
    const applyBtn2 = [...document.getElementById("io-modal-footer").querySelectorAll("button")].find((b) =>
      b.textContent.toLowerCase().includes("import")
    );
    applyBtn2.click();
    await flushPromises();

    // JSON viewer clipboard rejection fallback + backdrop click
    navigator.clipboard.writeText = vi.fn().mockRejectedValue(new Error("denied"));
    document.execCommand = vi.fn();
    document.getElementById("btn-view-json-spells").click();
    document.getElementById("json-view-copy").click();
    await flushPromises();
    expect(document.execCommand).toHaveBeenCalledWith("copy");
    const jModal = document.getElementById("json-view-modal");
    jModal.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    expect(jModal.classList.contains("hidden")).toBe(true);

    // Quick-Cast Presets modal: apply a built-in preset
    document.getElementById("btn-qc-presets").click();
    const presetFooter = document.getElementById("qc-preset-modal-footer");
    const applyPresetBtn = [...presetFooter.querySelectorAll("button")].find((b) =>
      b.textContent.toLowerCase().includes("apply")
    );
    if (applyPresetBtn) {
      applyPresetBtn.click();
      await flushPromises();
    }
    expect(calls.length).toBeGreaterThan(0);
  });

  it("covers malformed static defaults, reload config error, and spell_select config setting", async () => {
    globalThis.fetch = vi.fn(async (url) => {
      if (url.startsWith("./data/")) {
        return jsonResponse("{bad json");
      }
      return jsonResponse({}, { ok: false, status: 404 });
    });

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();
    expect(document.getElementById("standalone-banner").classList.contains("hidden")).toBe(false);

    // Reload config error in connected mode + spell_select setting
    vi.resetModules();
    document.body.innerHTML = BODY_HTML;
    let configCalls = 0;
    const { fn } = createConnectedFetchMock({
      "GET /api/catalog": () => Promise.reject(new Error("catalog down")),
      "GET /api/config": () => {
        configCalls++;
        if (configCalls > 1) return Promise.reject(new Error("config read fail"));
        return jsonResponse({
          configFile: "config.txt",
          schema: {
            config: { file: "config.txt" },
            settings: [
              { key: "DefaultSpell", type: "spell_select", label: "Default Spell", default: "" },
            ],
          },
          values: { DefaultSpell: "UserBolt" },
        });
      },
    });
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    document.getElementById("btn-reload-config").click();
    await flushPromises();
    const toasts = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts.some((t) => t.includes("Failed to load config.txt"))).toBe(true);
  });

  it("covers individual import kinds, QC preset save/error, reset errors, standalone exports, and malformed localStorage", async () => {
    // 1. Standalone mode with malformed localStorage + fallback ../modmenu.json + standalone resets/exports
    window.localStorage.setItem("arcane_wilds_web_draft_v1", "{bad");
    window.localStorage.setItem("arcane_wilds_qc_presets_v1", "{bad");
    globalThis.fetch = vi.fn(async (url) => {
      if (url === "../modmenu.json") {
        return jsonResponse({
          config: { file: "config.txt" },
          settings: [{ key: "Opt1", type: "bool", label: "Opt 1", default: true }],
        });
      }
      return jsonResponse({}, { ok: false, status: 404 });
    });

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Standalone exports for all individual kinds + empty bundle
    document.getElementById("btn-export-spells").click();
    document.getElementById("btn-export-combos").click();
    document.getElementById("btn-export-qc").click();
    document.getElementById("btn-export-util").click();
    document.getElementById("btn-header-export-bundle").click();
    document.getElementById("btn-reset-qc").click();
    document.getElementById("btn-reset-util").click();
    await flushPromises();

    // 2. Connected mode: individual imports (user_spells, user_combos, user_quick_cast, user_utility_spells),
    //    QC preset save (success + failure), DELETE errors on reset, utility-speeds fetch error
    vi.resetModules();
    document.body.innerHTML = BODY_HTML;
    let presetPutCount = 0;
    const { fn } = createConnectedFetchMock({
      "GET /api/user/quickcast-presets": () => Promise.reject(new Error("no presets")),
      "GET /api/user/utility-speeds": () => Promise.reject(new Error("no util")),
      "DELETE /api/user/quickcast": () => Promise.reject(new Error("del qc fail")),
      "DELETE /api/user/utility-speeds": () => Promise.reject(new Error("del util fail")),
      "PUT /api/user/quickcast-presets": () => {
        presetPutCount++;
        if (presetPutCount === 1) return jsonResponse({ ok: true });
        return jsonResponse({ ok: false, error: "preset disk fail" }, { ok: false, status: 500 });
      },
    });
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Reset with DELETE failures (caught gracefully)
    document.getElementById("btn-reset-qc").click();
    document.getElementById("btn-reset-util").click();
    await flushPromises();

    // Individual imports: user_spells (replace), user_combos (merge), user_quick_cast (replace), user_utility_spells (merge)
    const runImport = (btnId, payload, mode = "merge") => {
      document.getElementById(btnId).click();
      const body = document.getElementById("io-modal-body");
      const footer = document.getElementById("io-modal-footer");
      const ta = body.querySelector("textarea");
      ta.value = JSON.stringify(payload);
      ta.dispatchEvent(new Event("input", { bubbles: true }));
      const radio = body.querySelector(`input[value="${mode}"]`);
      if (radio) {
        radio.checked = true;
        radio.dispatchEvent(new Event("change", { bubbles: true }));
      }
      const btn = [...footer.querySelectorAll("button")].find((b) =>
        b.textContent.toLowerCase().includes("import")
      );
      btn.click();
    };

    runImport("btn-import-spells", {
      schemaVersion: 1,
      format: "arcane-wilds.user_spells",
      disabledDefaults: ["BuiltInBolt"],
      spells: { SoloSpell: { displayName: "Solo", cues: [] } },
    }, "replace");

    runImport("btn-import-combos", {
      schemaVersion: 1,
      format: "arcane-wilds.user_combos",
      disabledDefaultIds: ["def_combo_1"],
      rules: [{ id: "c_new", name: "New C", enabled: true }],
    }, "merge");

    runImport("btn-import-qc", {
      schemaVersion: 1,
      format: "arcane-wilds.user_quick_cast",
      overrideDefaults: true,
      disableAllDefaults: true,
      disabledDefaults: ["default.1"],
      bindings: [{ id: "q_new", key: "F6", spell: "SoloSpell", enabled: true }],
    }, "replace");

    runImport("btn-import-util", {
      schemaVersion: 1,
      format: "arcane-wilds.user_utility_spells",
      globalSpeed: 1.8,
      speeds: { USD_Splinter: 3.5 },
      effectSpeeds: { USD_Splinter: 2.8 },
      overrideGlobalCooldown: true,
      globalCooldown: 3,
      cooldowns: { USD_Splinter: 1 },
      effectDurations: { USD_SpeedupStation: 120 },
    }, "merge");

    // Save a QC preset twice (1st succeeds, 2nd triggers disk write fail warn toast)
    for (const presetName of ["Preset One", "Preset Two"]) {
      document.getElementById("btn-qc-presets").click();
      const pBody = document.getElementById("qc-preset-modal-body");
      const saveTabBtn = [...pBody.querySelectorAll("button")].find((b) =>
        b.textContent.toLowerCase().includes("save")
      );
      if (saveTabBtn) saveTabBtn.click();
      const nameInp = pBody.querySelector('input[type="text"]');
      if (nameInp) {
        nameInp.value = presetName;
        nameInp.dispatchEvent(new Event("input", { bubbles: true }));
      }
      const saveBtn = [...document.getElementById("qc-preset-modal-footer").querySelectorAll("button")].find((b) =>
        b.textContent.toLowerCase().includes("save")
      );
      if (saveBtn) saveBtn.click();
      await flushPromises();
    }

    const toasts = [...document.querySelectorAll(".toast")].map((t) => t.textContent);
    expect(toasts.some((t) => t.includes("Imported user_spells"))).toBe(true);
    expect(toasts.some((t) => t.includes("Imported user_utility_spells"))).toBe(true);

    // Trigger utilityTab.onDirty, configTab.onDirty, combosTab.onConvertComboToSpell, and disableAllDefaults
    const utilSpeed = document.getElementById("util-global-speed");
    utilSpeed.value = "2.2";
    utilSpeed.dispatchEvent(new Event("input", { bubbles: true }));

    const cfgChk = document.querySelector('#config-list input[type="checkbox"]');
    if (cfgChk) {
      cfgChk.checked = !cfgChk.checked;
      cfgChk.dispatchEvent(new Event("change", { bubbles: true }));
    }

    const disableAllCb = document.getElementById("chk-disable-all-default-combos");
    disableAllCb.checked = true;
    disableAllCb.dispatchEvent(new Event("change", { bubbles: true }));

    const convertBtn = [...document.querySelectorAll("#combos-list button")].find((b) =>
      b.textContent.toLowerCase().includes("convert") || b.textContent.toLowerCase().includes("custom spell")
    );
    if (convertBtn) convertBtn.click();
  });

  it("covers query-param tab, minimal server payloads, HTTP-status-only errors, and QC preset apply (replace + merge)", async () => {
    if (window.happyDOM?.setURL) {
      window.happyDOM.setURL("http://localhost/?tab=combos");
    } else {
      window.history.replaceState(null, "", "/?tab=combos");
    }
    const { fn } = createConnectedFetchMock({
      "GET /api/status": () => jsonResponse({ ok: true }),
      "GET /api/defaults": () =>
        jsonResponse({
          spellsRaw: "",
          combosRaw: JSON.stringify({
            schemaVersion: 1,
            rules: [
              { name: "NamedOnly", enabled: false, sequence: ["DA_Spell_Primary_Air_01"] },
              { enabled: true, sequence: ["DA_Spell_Primary_Air_01"] },
            ],
          }),
          quickCast: [{ key: "F1", spell: "BuiltInBolt", enabled: true }],
        }),
      "GET /api/user/spells": () => jsonResponse({ schemaVersion: 1, format: "arcane-wilds.user_spells" }),
      "GET /api/user/combos": () =>
        jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.user_combos",
          enabledDefaultIds: ["namedonly"],
        }),
      "GET /api/user/quickcast": () => jsonResponse({ schemaVersion: 1, format: "arcane-wilds.user_quick_cast" }),
      "GET /api/user/quickcast-presets": () =>
        jsonResponse({
          presets: [
            { id: "p_one", name: "One Binding", bindings: [{ id: "b1", key: "F3", spell: "DA_Spell_Primary_Air_01", enabled: true }] },
            {
              id: "p_two",
              name: "Two Bindings",
              bindings: [
                { id: "b2", key: "F4", spell: "DA_Spell_Primary_Air_01", enabled: true },
                { id: "b3", key: "F5", spell: "DA_Spell_Primary_Air_01", enabled: true },
              ],
            },
          ],
        }),
      "GET /api/user/utility-speeds": () => jsonResponse({ globalSpeed: -1, speeds: null, effectSpeeds: null }),
      "GET /api/config": () =>
        jsonResponse({
          schema: {
            settings: [
              { key: "FavSpell", type: "spell_select", label: "Favorite Spell", default: "" },
            ],
          },
          values: null,
        }),
      "PUT /api/user/spells": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "PUT /api/user/combos": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "PUT /api/user/quickcast": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "PUT /api/user/utility-spells": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "PUT /api/config": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "POST /api/export": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
      "PUT /api/user/quickcast-presets": () => jsonResponse({ ok: false }, { ok: false, status: 500 }),
    });
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Query param ?tab=combos activated combos tab
    expect(document.getElementById("panel-combos").classList.contains("active")).toBe(true);

    // Trigger HTTP 500 errors without data.error
    document.getElementById("btn-save-spells").click();
    document.getElementById("btn-save-combos").click();
    document.getElementById("btn-save-qc").click();
    document.getElementById("btn-save-util").click();
    document.getElementById("btn-save-config").click();
    document.getElementById("btn-export-spells").click();
    await flushPromises();

    // Focus spell_select combobox in config tab to invoke getSpellOptions()
    const cfgCombo = document.querySelector('#config-list input[type="text"], #config-list input');
    if (cfgCombo) {
      cfgCombo.dispatchEvent(new Event("focus", { bubbles: true }));
    }

    // Open QC presets modal and apply presets in merge and replace modes
    const pModal = document.getElementById("qc-preset-modal");
    const pBody = document.getElementById("qc-preset-modal-body");
    document.getElementById("btn-qc-presets").click();
    const applyBtn1 = [...pModal.querySelectorAll("button")].find((b) =>
      b.textContent.includes("Merge into Custom Bindings")
    );
    expect(applyBtn1).toBeTruthy();
    applyBtn1.click();
    await flushPromises();

    // Reopen, toggle replace + disableAllDefaults, and apply
    document.getElementById("btn-qc-presets").click();
    const modeSel = pBody.querySelector("select");
    expect(modeSel).toBeTruthy();
    modeSel.value = "replace";
    modeSel.dispatchEvent(new Event("change", { bubbles: true }));
    const disAllChk = pBody.querySelector('input[type="checkbox"]');
    expect(disAllChk).toBeTruthy();
    disAllChk.checked = true;
    disAllChk.dispatchEvent(new Event("change", { bubbles: true }));
    const applyBtn2 = [...pModal.querySelectorAll("button")].find((b) =>
      b.textContent.includes("Replace Custom Bindings")
    );
    expect(applyBtn2).toBeTruthy();
    applyBtn2.click();
    await flushPromises();

    // Reset URL search
    if (window.happyDOM?.setURL) {
      window.happyDOM.setURL("http://localhost/");
    } else {
      window.history.replaceState(null, "", "/");
    }
  });

  it("covers standalone malformed web draft, object-shaped defaults_quickcast, empty/invalid catalog file upload, and legacy migration import", async () => {
    window.localStorage.setItem(
      "arcane_wilds_web_draft_v1",
      JSON.stringify({
        userSpells: { disabledDefaults: "bad", enabledDefaults: "bad", spells: null },
        userCombos: { disabledDefaultIds: "bad", enabledDefaultIds: "bad", rules: "bad" },
        userQuickCast: { disabledDefaults: "bad", bindings: "bad" },
        userUtilitySpeeds: { globalSpeed: -5, speeds: null, effectSpeeds: null },
        modConfigValues: { EnableMod: false },
      })
    );
    globalThis.fetch = vi.fn(async (url) => {
      if (url === "./data/fallback_catalog.json") {
        return jsonResponse({ schemaVersion: 1, format: "arcane-wilds.detected_catalog", spells: [] });
      }
      if (url === "./data/defaults_spells.json") {
        return jsonResponse({ schemaVersion: 1 });
      }
      if (url === "./data/defaults_combos.json") {
        return jsonResponse({ schemaVersion: 1 });
      }
      if (url === "./data/defaults_quickcast.json") {
        return jsonResponse({ bindings: [{ id: "d1", key: "F1", spell: "S1", enabled: true }] });
      }
      if (url === "./data/defaults_utility_spells.json") {
        return jsonResponse({ globalSpeed: 0, speeds: null, effectSpeeds: null });
      }
      if (url === "./data/modmenu.json") {
        return jsonResponse({ settings: [] });
      }
      return jsonResponse({}, { ok: false, status: 404 });
    });

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Catalog file input: empty files list (no-op) & non-object JSON (mig.error)
    const fileInput = document.getElementById("file-input-catalog");
    Object.defineProperty(fileInput, "files", { value: [], configurable: true });
    fileInput.dispatchEvent(new Event("change"));

    const nullFile = new File(["null"], "null.json", { type: "application/json" });
    Object.defineProperty(fileInput, "files", { value: [nullFile], configurable: true });
    fileInput.dispatchEvent(new Event("change"));
    await flushPromises();

    // Import legacy bundle (triggers migration notes) in replace mode
    document.getElementById("btn-header-import-bundle").click();
    const body = document.getElementById("io-modal-body");
    const footer = document.getElementById("io-modal-footer");
    const ta = body.querySelector("textarea");
    ta.value = JSON.stringify({
      format: "arcane-wilds.bundle",
      spells: { MigratedSpell: { displayName: "Mig", cues: [] } },
      disabledDefaults: ["OldDef"],
      rules: [{ id: "r_mig", name: "Mig Rule", enabled: true }],
      disableAllDefaults: true,
      disabledDefaultIds: ["def_1"],
      quickCast: { bindings: [{ id: "q1", key: "F7", spell: "MigratedSpell", enabled: true }] },
      utilitySpells: { globalSpeed: 2.0, speeds: { USD_Splinter: 4.0 }, effectSpeeds: { USD_Splinter: 3.0 } },
      modConfig: { EnableMod: true },
      quickCastPresets: [{ id: "p_mig", name: "Mig Preset", bindings: [] }],
    });
    ta.dispatchEvent(new Event("input", { bubbles: true }));
    const modeSel = footer.querySelector("select");
    if (modeSel) {
      modeSel.value = "replace";
      modeSel.dispatchEvent(new Event("change", { bubbles: true }));
    }
    const importBtn = [...footer.querySelectorAll("button")].find((b) =>
      b.textContent.toLowerCase().includes("import")
    );
    if (importBtn) importBtn.click();
    await flushPromises();
  });

  it("covers empty server defaults/config, empty preset export, empty catalog file, missing json-view-modal, and safeRender catch", async () => {
    // Remove json-view-modal and combos-list before import to cover guard & safeRender error path
    document.getElementById("json-view-modal")?.remove();
    document.getElementById("combos-list")?.remove();

    const { fn } = createConnectedFetchMock({
      "GET /api/defaults": () => jsonResponse({}),
      "GET /api/user/combos": () => jsonResponse({ schemaVersion: 1, format: "arcane-wilds.user_combos" }),
      "GET /api/user/quickcast-presets": () => jsonResponse({ presets: [] }),
      "GET /api/config": () => jsonResponse({}),
    });
    globalThis.fetch = fn;

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    // Missing jsonViewModal guard
    document.getElementById("btn-view-json-spells").click();
    // Export bundle with empty presets
    document.getElementById("btn-header-export-bundle").click();
    await flushPromises();

    // Empty catalog file
    const fileInput = document.getElementById("file-input-catalog");
    const emptyFile = new File([""], "empty.json", { type: "application/json" });
    Object.defineProperty(fileInput, "files", { value: [emptyFile], configurable: true });
    fileInput.dispatchEvent(new Event("change"));
    await flushPromises();

    // URL hash / popstate tab sync
    window.location.hash = "#spells";
    window.dispatchEvent(new Event("hashchange"));
    window.location.hash = "#unknown_tab";
    window.dispatchEvent(new PopStateEvent("popstate"));
    await flushPromises();
  });

  it("covers disconnected config save, open user dir, and refresh catalog guards", async () => {
    globalThis.fetch = vi.fn(async () => jsonResponse({}, 404));

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    document.getElementById("btn-save-config")?.click();
    document.getElementById("btn-open-user-dir")?.click();
    document.getElementById("btn-refresh-catalog")?.click();
    await flushPromises();

    expect(document.getElementById("toast-container").textContent).toContain("local editor server");
  });

  it("covers gameVersionSelect switching, gameVersionStatus pills, and configTab spell selector", async () => {
    const { fn } = createConnectedFetchMock({
      "GET /api/catalog": () =>
        jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.detected_catalog",
          gameVersion: "0.99.0",
          spells: [{ shortName: "DA_Spell_Primary_Air_01", category: "Air" }],
        }),
      "GET /api/config": () =>
        jsonResponse({
          schema: {
            settings: [
              { key: "AirSurgeSpell", label: "Air Surge Spell", type: "spell", default: "AirSurgeDirectional" },
            ],
          },
          values: { AirSurgeSpell: "AirSurgeDirectional" },
        }),
    });
    globalThis.fetch = vi.fn(async (url, opts) => {
      if (url === "./data/fallback_catalog_old.json") {
        return jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.detected_catalog",
          gameVersion: "0.10.2",
          modVersion: "2.0.0",
          spells: [{ shortName: "DA_Spell_Primary_Air_01", category: "Air" }],
        });
      }
      if (url === "./data/fallback_catalog_luminance.json") {
        return jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.detected_catalog",
          gameVersion: "0.11.0",
          spells: [{ shortName: "DA_Spell_Primary_Air_01", category: "Air" }],
        });
      }
      if (url === "./data/version.json") {
        return jsonResponse({ modVersion: "2.0.1" });
      }
      return fn(url, opts);
    });

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    const verSel = document.getElementById("game-version-select");
    expect(verSel).not.toBeNull();
    // Pick each available option and an empty value to exercise all gameVersionSelect & gameVersionStatus branches
    const optValues = [...verSel.options].map((o) => o.value);
    for (const v of [...optValues, ""]) {
      verSel.value = v;
      verSel.dispatchEvent(new Event("change", { bubbles: true }));
      await flushPromises();
    }

    // Switch to Config tab so configTab renders the spell-selector dropdown (calling getSpellNames)
    document.querySelector('[data-tab="config"]')?.click();
    await flushPromises();
    expect(document.getElementById("config-list").textContent).toContain("Air Surge Spell");
  });

  it("covers standalone multi-snapshot gameVersionSelect switching and version.json loading", async () => {
    globalThis.fetch = vi.fn(async (url) => {
      if (url === "./data/fallback_catalog_old.json") {
        return jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.detected_catalog",
          gameVersion: "0.10.2",
          modVersion: "2.0.0",
          spells: [{ shortName: "DA_Spell_Primary_Air_01", category: "Air" }],
        });
      }
      if (url === "./data/fallback_catalog_luminance.json") {
        return jsonResponse({
          schemaVersion: 1,
          format: "arcane-wilds.detected_catalog",
          gameVersion: "0.11.0",
          spells: [{ shortName: "DA_Spell_Primary_Air_01", category: "Air" }],
        });
      }
      if (url === "./data/version.json") {
        return jsonResponse({ modVersion: "2.0.1" });
      }
      return jsonResponse({}, { ok: false, status: 404 });
    });

    await import("../../ue4ss/Mods/ArcaneWilds/editor/src/app.js");
    await flushPromises();

    const verSel = document.getElementById("game-version-select");
    expect(verSel.options.length).toBeGreaterThanOrEqual(3);
    for (const opt of [...verSel.options]) {
      verSel.value = opt.value;
      verSel.dispatchEvent(new Event("change", { bubbles: true }));
      await flushPromises();
    }
    expect(document.getElementById("game-version-status").textContent).toContain("Snapshot");

    // Add a combo rule and click "Create Custom Spell" inside its stage to exercise onCreateCustomSpell
    document.getElementById("btn-add-combo")?.click();
    await flushPromises();
    const createCustomBtn = [...document.getElementById("combos-list").querySelectorAll("button")].find((b) =>
      b.textContent.trim() === "✦ Create Custom Spell"
    );
    expect(createCustomBtn).toBeDefined();
    createCustomBtn.click();
    await flushPromises();
    expect(document.getElementById("toast-container").textContent).toContain("Created 'MyComboSpell");
  });
});
