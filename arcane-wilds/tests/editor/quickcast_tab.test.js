// @vitest-environment happy-dom
import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  normalizeMod,
  isGamepadKey,
  getDefaultId,
  parseKeysArray,
  detectQuickCastConflicts,
  QuickCastTab,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/quickcast_tab.js";

function makeCatalogStore() {
  return {
    getComboSpellOptions: vi.fn(() => [
      { value: "WaterfallTsunami", label: "WaterfallTsunami" },
      { value: "StormOfArmadyl", label: "StormOfArmadyl" },
      { value: "AirBlast", label: "AirBlast" },
    ]),
  };
}

function createQuickCastFixture(stateOverrides = {}) {
  document.body.innerHTML = `
    <span id="mode-badge"></span>
    <div id="container"></div>
  `;
  const containerEl = document.getElementById("container");
  const modeBadgeEl = document.getElementById("mode-badge");
  const catalogStore = makeCatalogStore();
  const state = {
    overrideDefaults: false,
    disableAllDefaults: false,
    disabledDefaults: [],
    bindings: [],
    defaultBindings: [],
    ...stateOverrides,
  };
  const onDirty = vi.fn();

  const tab = new QuickCastTab({
    containerEl,
    modeBadgeEl,
    catalogStore,
    getState: () => state,
    onDirty,
  });

  return { tab, containerEl, modeBadgeEl, state, onDirty, catalogStore };
}

describe("quickcast_tab helper functions", () => {
  it("normalizeMod maps aliases and falsy values", () => {
    expect(normalizeMod("")).toBe("NONE");
    expect(normalizeMod("off")).toBe("NONE");
    expect(normalizeMod("FALSE")).toBe("NONE");
    expect(normalizeMod("rmb")).toBe("BLOCK");
    expect(normalizeMod("modifier")).toBe("BLOCK");
    expect(normalizeMod("MOD")).toBe("BLOCK");
    expect(normalizeMod("special")).toBe("SECONDARY");
    expect(normalizeMod("SpecialAction")).toBe("SECONDARY");
    expect(normalizeMod("SPECIAL_ACTION")).toBe("SECONDARY");
    expect(normalizeMod("shift")).toBe("SHIFT");
  });

  it("isGamepadKey detects GP_ and GAMEPAD_ prefixes", () => {
    expect(isGamepadKey("GP_X")).toBe(true);
    expect(isGamepadKey("gamepad_a")).toBe(true);
    expect(isGamepadKey("1")).toBe(false);
    expect(isGamepadKey(null)).toBe(false);
  });

  it("getDefaultId uses b.id or falls back to default.<idx+1>", () => {
    expect(getDefaultId({ id: "combat.1" }, 0)).toBe("combat.1");
    expect(getDefaultId({}, 2)).toBe("default.3");
    expect(getDefaultId(null, 0)).toBe("default.1");
  });

  it("parseKeysArray handles arrays, delimited strings, and empty values", () => {
    expect(parseKeysArray([" 1 ", "", "GP_X"])).toEqual(["1", "GP_X"]);
    expect(parseKeysArray("1, GP_X | GP_Y ; 2")).toEqual(["1", "GP_X", "GP_Y", "2"]);
    expect(parseKeysArray("")).toEqual([]);
    expect(parseKeysArray(null)).toEqual([]);
  });

  it("detectQuickCastConflicts detects chord overlaps across defaults and custom bindings", () => {
    const qc = {
      overrideDefaults: false,
      disableAllDefaults: false,
      disabledDefaults: ["def_disabled"],
      defaultBindings: [
        { id: "def_1", enabled: true, modifier: "BLOCK", keys: ["1", "GP_X"], target: "WaterfallTsunami" },
        { id: "def_disabled", enabled: true, modifier: "BLOCK", keys: ["2"], target: "Ignored" },
        { id: "def_off", enabled: false, modifier: "BLOCK", keys: ["1"], target: "DisabledDef" },
      ],
      bindings: [
        { enabled: true, modifier: "BLOCK", controllerModifier: "RUN", keys: ["1", "1", "GP_X"], target: "CustomSpell" },
        { enabled: true, modifier: "BLOCK", keys: [], target: "EmptyKeys" },
        { enabled: false, modifier: "BLOCK", keys: ["1"], target: "DisabledCustom" },
        { enabled: true, modifier: "RUN", keys: ["GP_X"], target: "" },
      ],
    };

    const { conflicts, byRowKey } = detectQuickCastConflicts(qc);
    expect(conflicts).toHaveLength(2);
    // BLOCK + 1 conflicts between def_1 and user:0
    expect(conflicts.find((c) => c.chord === "BLOCK + 1")).toBeDefined();
    // RUN + GP_X conflicts between user:0 (via controllerModifier) and user:3
    expect(conflicts.find((c) => c.chord === "RUN + GP_X")).toBeDefined();
    expect(byRowKey.get("user:0")).toEqual(["BLOCK + 1", "RUN + GP_X"]);
    expect(byRowKey.get("default:def_1")).toEqual(["BLOCK + 1"]);
  });

  it("detectQuickCastConflicts skips defaults when overrideDefaults or disableAllDefaults is true", () => {
    const { conflicts } = detectQuickCastConflicts({
      overrideDefaults: true,
      defaultBindings: [{ id: "d1", enabled: true, modifier: "BLOCK", keys: ["1"], target: "A" }],
      bindings: [{ enabled: true, modifier: "BLOCK", keys: ["1"], target: "B" }],
    });
    expect(conflicts).toHaveLength(0);
  });
});

describe("QuickCastTab", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("renders empty custom state and mod defaults mode badge", () => {
    const { tab, containerEl, modeBadgeEl } = createQuickCastFixture();
    tab.render();

    expect(containerEl.querySelector(".qc-empty-inline")).not.toBeNull();
    expect(modeBadgeEl.textContent).toContain("Using Mod Defaults");
    expect(modeBadgeEl.className).toContain("status-schema");
  });

  it("addBinding creates a new binding, marks dirty, and updates mode badge", () => {
    const { tab, state, modeBadgeEl, onDirty } = createQuickCastFixture({ bindings: null });
    tab.addBinding();

    expect(state.bindings).toHaveLength(1);
    expect(state.bindings[0]).toEqual({
      enabled: true,
      modifier: "BLOCK",
      keys: ["9"],
      target: "",
    });
    expect(onDirty).toHaveBeenCalledTimes(1);
    expect(modeBadgeEl.textContent).toContain("Layered: Mod Defaults + 1 Custom");
  });

  it("renders legacy overrideDefaults banner and switches back to layered mode", () => {
    const { tab, containerEl, modeBadgeEl, state, onDirty } = createQuickCastFixture({
      overrideDefaults: true,
      bindings: [{ enabled: true, modifier: "BLOCK", keys: ["1"], target: "AirBlast" }],
    });
    tab.render();

    expect(modeBadgeEl.textContent).toContain("Legacy Replace Mode (1 Custom)");
    const switchBtn = containerEl.querySelector(".qc-legacy-banner button");
    expect(switchBtn).not.toBeNull();
    switchBtn.click();

    expect(state.overrideDefaults).toBe(false);
    expect(onDirty).toHaveBeenCalledTimes(1);
    expect(containerEl.querySelector(".qc-legacy-banner")).toBeNull();
  });

  it("handles custom binding controls: toggle, modifier, controllerModifier, keys, keyPicker, target, upgrades, hold, reorder, duplicate, delete", () => {
    const { tab, containerEl, state, onDirty } = createQuickCastFixture({
      bindings: [
        {
          enabled: true,
          modifier: "SPECIAL",
          controllerModifier: "CUSTOM_CTRL",
          keys: ["1"],
          target: "AirBlast",
          upgrades: [{ target: "StormOfArmadyl", requiredMagicLevel: 77 }],
          holdTarget: "WaterfallTsunami",
          holdThresholdMs: 200,
        },
        {
          enabled: false,
          modifier: "CUSTOM_MOD",
          controllerModifier: "SPECIAL",
          keys: "2, GP_Y",
          target: "SurgeDirectional",
        },
      ],
    });
    tab.render();

    const getUserRows = () =>
      Array.from(containerEl.querySelectorAll(".qc-row:not(.qc-row-header):not(.qc-row-default)"));
    expect(getUserRows()).toHaveLength(2);
    expect(getUserRows()[1].style.opacity).toBe("0.6");

    // Toggle enabled checkbox on row 0
    const chk0 = getUserRows()[0].querySelector('input[type="checkbox"]');
    chk0.checked = false;
    chk0.dispatchEvent(new Event("change"));
    expect(state.bindings[0].enabled).toBe(false);

    // Change modifier select
    const selects0 = getUserRows()[0].querySelectorAll("select");
    selects0[0].value = "RUN";
    selects0[0].dispatchEvent(new Event("change"));
    expect(state.bindings[0].modifier).toBe("RUN");

    // Change controllerModifier select to empty (deletes property) and back to GP_R3
    selects0[1].value = "";
    selects0[1].dispatchEvent(new Event("change"));
    expect(state.bindings[0].controllerModifier).toBeUndefined();
    selects0[1].value = "GP_R3";
    selects0[1].dispatchEvent(new Event("change"));
    expect(state.bindings[0].controllerModifier).toBe("GP_R3");

    // Keys input & keyPicker
    const keysInp = getUserRows()[0].querySelector(".qc-keys-wrap input");
    keysInp.value = "1, GP_X";
    keysInp.dispatchEvent(new Event("input"));
    expect(state.bindings[0].keys).toEqual(["1", "GP_X"]);

    const keyPicker = getUserRows()[0].querySelector(".qc-key-picker");
    // Picking duplicate key does nothing
    keyPicker.value = "GP_X";
    keyPicker.dispatchEvent(new Event("change"));
    expect(state.bindings[0].keys).toEqual(["1", "GP_X"]);
    // Picking new key appends
    keyPicker.value = "GP_Y";
    keyPicker.dispatchEvent(new Event("change"));
    expect(state.bindings[0].keys).toEqual(["1", "GP_X", "GP_Y"]);
    // Picking empty value does nothing
    keyPicker.value = "";
    keyPicker.dispatchEvent(new Event("change"));

    // Target combobox input
    const targetInput = getUserRows()[0].querySelector(".qc-target-wrap .combobox input");
    targetInput.value = "WaterfallTsunami";
    targetInput.dispatchEvent(new Event("input"));
    expect(state.bindings[0].target).toBe("WaterfallTsunami");

    // Hold threshold input (valid, clamped, and invalid/empty)
    const holdThrInput = getUserRows()[0].querySelector('.qc-hold-split-wrap input[type="number"]');
    holdThrInput.value = "1500";
    holdThrInput.dispatchEvent(new Event("input"));
    expect(state.bindings[0].holdThresholdMs).toBe(1000);
    holdThrInput.value = "10";
    holdThrInput.dispatchEvent(new Event("input"));
    expect(state.bindings[0].holdThresholdMs).toBeUndefined();

    // Hold combobox clear & set
    const holdComboInput = getUserRows()[0].querySelector(".qc-hold-split-wrap .combobox input");
    holdComboInput.value = "";
    holdComboInput.dispatchEvent(new Event("input"));
    expect(state.bindings[0].holdTarget).toBeUndefined();
    expect(holdThrInput.style.display).toBe("none");

    holdComboInput.value = "StormOfArmadyl";
    holdComboInput.dispatchEvent(new Event("input"));
    expect(state.bindings[0].holdTarget).toBe("StormOfArmadyl");
    expect(state.bindings[0].holdThresholdMs).toBe(150);
    expect(holdThrInput.style.display).toBe("");

    // Upgrade level input (valid & empty) and target combobox
    const upLvlInp = getUserRows()[0].querySelector('.qc-upgrades-wrap input[type="number"]');
    upLvlInp.value = "85";
    upLvlInp.dispatchEvent(new Event("input"));
    expect(state.bindings[0].upgrades[0].requiredMagicLevel).toBe(85);
    upLvlInp.value = "";
    upLvlInp.dispatchEvent(new Event("input"));
    expect(state.bindings[0].upgrades[0].requiredMagicLevel).toBeUndefined();

    const upTargetInp = getUserRows()[0].querySelector(".qc-upgrades-wrap .combobox input");
    upTargetInp.value = "ElementalCataclysm";
    upTargetInp.dispatchEvent(new Event("input"));
    expect(state.bindings[0].upgrades[0].target).toBe("ElementalCataclysm");

    // Add upgrade tier & remove upgrade tiers
    const addUpBtn = Array.from(getUserRows()[0].querySelectorAll(".qc-upgrades-wrap button")).find(
      (b) => b.textContent === "+ Upgrade Tier"
    );
    addUpBtn.click();
    expect(state.bindings[0].upgrades).toHaveLength(2);

    // Remove both upgrades -> deletes upgrades array
    getUserRows()[0].querySelector(".qc-upgrades-wrap button.btn-danger").click();
    expect(state.bindings[0].upgrades).toHaveLength(1);
    getUserRows()[0].querySelector(".qc-upgrades-wrap button.btn-danger").click();
    expect(state.bindings[0].upgrades).toBeUndefined();

    // Move down row 0, then move up row 1
    const getActionBtns = (rowIdx) =>
      Array.from(getUserRows()[rowIdx].querySelectorAll(".qc-row-actions button"));
    getActionBtns(0).find((b) => b.textContent === "↓").click();
    expect(state.bindings[1].target).toBe("WaterfallTsunami");
    getActionBtns(1).find((b) => b.textContent === "↑").click();
    expect(state.bindings[0].target).toBe("WaterfallTsunami");

    // Duplicate row 0
    getActionBtns(0).find((b) => b.textContent === "Duplicate").click();
    expect(state.bindings).toHaveLength(3);

    // Delete row 0
    getActionBtns(0).find((b) => b.textContent === "Delete").click();
    expect(state.bindings).toHaveLength(2);
    expect(onDirty).toHaveBeenCalled();
  });

  it("renders mod defaults with upgrades, handles disableAllDefaults, individual toggle, clone, and conflict banner", () => {
    const { tab, containerEl, modeBadgeEl, state, onDirty } = createQuickCastFixture({
      bindings: [
        { enabled: true, modifier: "BLOCK", keys: ["1"], target: "CustomConflict" },
      ],
      defaultBindings: [
        {
          id: "def_1",
          enabled: true,
          modifier: "BLOCK",
          controllerModifier: "GP_LT",
          keys: ["1"],
          target: "AirBlast",
          upgrades: [
            { target: "StormOfArmadyl", requiredMagicLevel: 77, skill: "magic" },
          ],
        },
        {
          id: "def_2",
          enabled: true,
          modifier: "BLOCK",
          keys: ["2"],
          target: "SurgeDirectional",
        },
      ],
    });
    tab.render();

    // Conflict banner & badge should be visible
    const banner = containerEl.querySelector(".qc-conflict-banner");
    expect(banner.classList.contains("hidden")).toBe(false);
    expect(banner.textContent).toContain("1 Conflicting Quick-Cast Hotkey Detected");
    expect(modeBadgeEl.textContent).toContain("1 Hotkey Conflict");
    expect(modeBadgeEl.className).toContain("status-error");

    const defRows = Array.from(containerEl.querySelectorAll(".qc-row-default"));
    expect(defRows).toHaveLength(2);
    expect(defRows[0].textContent).toContain("Below Lv 77");
    expect(defRows[0].textContent).toContain("Magic 77+");
    expect(defRows[0].classList.contains("qc-row-conflict")).toBe(true);

    // Disable def_1 -> resolves conflict
    const defChk0 = defRows[0].querySelector('input[type="checkbox"]');
    defChk0.checked = false;
    defChk0.dispatchEvent(new Event("change"));
    expect(state.disabledDefaults).toContain("def_1");
    expect(containerEl.querySelector(".qc-conflict-banner").classList.contains("hidden")).toBe(true);

    // Clone def_2 -> adds to bindings and disables def_2
    const cloneBtn1 = containerEl.querySelectorAll(".qc-row-default")[1].querySelector("button");
    cloneBtn1.click();
    expect(state.bindings).toHaveLength(2);
    expect(state.disabledDefaults).toContain("def_2");

    // Toggle disableAllDefaults checkbox
    const disableAllChk = containerEl.querySelector('.qc-section-header-defaults input[type="checkbox"]');
    disableAllChk.checked = true;
    disableAllChk.dispatchEvent(new Event("change"));
    expect(state.disableAllDefaults).toBe(true);
    expect(onDirty).toHaveBeenCalled();
  });

  it("covers edge cases: multiple conflicts, combobox dropdown options, re-enabling defaults, multi-tier default upgrades, and minimal state", () => {
    // normalizeMod whitespace-only -> NONE
    expect(normalizeMod("   ")).toBe("NONE");

    // detectQuickCastConflicts with minimal state, null entries, whitespace target, and disableAllDefaults
    expect(detectQuickCastConflicts({}).conflicts).toEqual([]);
    const { conflicts: cDisableAll } = detectQuickCastConflicts({
      disableAllDefaults: true,
      defaultBindings: [null, { id: "d1", keys: ["1"], target: "   " }],
      bindings: [null, { keys: ["1"], target: "   " }],
    });
    expect(cDisableAll).toHaveLength(0);

    // QuickCastTab with minimal state (no bindings/disabledDefaults/defaultBindings arrays)
    const minimal = createQuickCastFixture({
      bindings: null,
      disabledDefaults: null,
      defaultBindings: null,
    });
    expect(minimal.tab._esc(null)).toBe("");
    minimal.tab._updateConflictVisuals();
    minimal.tab.render();
    expect(minimal.state.bindings).toEqual([]);
    expect(minimal.state.disabledDefaults).toEqual([]);

    // Multiple conflicts (plural banner & badge) + multi-tier default upgrades + cloning already-disabled default + re-enabling default
    const { tab, containerEl, modeBadgeEl, state, catalogStore } = createQuickCastFixture({
      disabledDefaults: ["def_already_disabled"],
      bindings: [
        { enabled: true, keys: ["1", "2"], target: "SpellA", holdTarget: "HoldA", holdThresholdMs: 250 },
        { enabled: true, keys: null, target: "" },
      ],
      defaultBindings: [
        {
          id: "def_multi",
          enabled: true,
          keys: ["1", "2"],
          target: "",
          upgrades: [
            { target: "Tier2", requiredMagicLevel: 60 },
            { target: "", requiredMagicLevel: 0 },
          ],
        },
        {
          id: "def_already_disabled",
          enabled: false,
          keys: ["3"],
          target: "DisabledDefault",
        },
      ],
    });
    tab.render();

    // Plural conflict banner & mode badge
    expect(containerEl.querySelector(".qc-conflict-banner").textContent).toContain("2 Conflicting Quick-Cast Hotkeys Detected");
    expect(modeBadgeEl.textContent).toContain("2 Hotkey Conflicts");

    // Focus target, hold, and upgrade comboboxes to exercise getOptions callbacks
    const userRows = Array.from(containerEl.querySelectorAll(".qc-row:not(.qc-row-header):not(.qc-row-default)"));
    const targetInp = userRows[0].querySelector(".qc-target-wrap .combobox input");
    targetInp.dispatchEvent(new Event("focus"));
    const holdInp = userRows[0].querySelector(".qc-hold-split-wrap .combobox input");
    holdInp.dispatchEvent(new Event("focus"));
    // Change holdTarget while holdThresholdMs is already set (preserves 250)
    holdInp.value = "HoldB";
    holdInp.dispatchEvent(new Event("input"));
    expect(state.bindings[0].holdThresholdMs).toBe(250);

    // Click "+ Upgrade Tier" on row 1 (which has no upgrades array yet)
    const addUpBtn1 = Array.from(userRows[1].querySelectorAll(".qc-upgrades-wrap button")).find(
      (b) => b.textContent === "+ Upgrade Tier"
    );
    addUpBtn1.click();
    expect(state.bindings[1].upgrades).toHaveLength(1);

    // Focus newly created upgrade combobox to exercise its getOptions callback
    const upInp = containerEl.querySelectorAll(".qc-row:not(.qc-row-header):not(.qc-row-default)")[1].querySelector(".qc-upgrades-wrap .combobox input");
    upInp.dispatchEvent(new Event("focus"));
    expect(catalogStore.getComboSpellOptions).toHaveBeenCalled();

    // Clone already-disabled default (does not duplicate in disabledDefaults)
    const defRows = Array.from(containerEl.querySelectorAll(".qc-row-default"));
    defRows[1].querySelector("button").click();
    expect(state.disabledDefaults.filter((d) => d === "def_already_disabled")).toHaveLength(1);

    // Re-enable disabled default via checkbox
    const defChk1 = containerEl.querySelectorAll(".qc-row-default")[1].querySelector('input[type="checkbox"]');
    defChk1.checked = true;
    defChk1.dispatchEvent(new Event("change"));
    expect(state.disabledDefaults).not.toContain("def_already_disabled");
  });
});
