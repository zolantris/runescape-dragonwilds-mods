// @vitest-environment happy-dom
import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  cleanRuleForSave,
  buildCustomSpellFromCombo,
  CombosTab,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/combos_tab.js";

function makeCatalogStore() {
  return {
    catalog: {
      spells: [
        { shortName: "AirBolt_1", category: "Air", aliases: ["bolt_1", "air_bolt"] },
        { shortName: "FireSurge", category: "Fire", aliases: ["surge"] },
        { shortName: "WaterfallTsunami", category: "Water", aliases: [] },
      ],
    },
    getCategoryOptions: vi.fn(() => [
      { value: "Air", label: "Air" },
      { value: "Fire", label: "Fire" },
    ]),
    getComboSpellOptions: vi.fn((cat) => [
      { value: "bolt_1", label: `bolt_1 (${cat || "any"})` },
      { value: "FireSurge", label: "FireSurge" },
    ]),
  };
}

function createTabFixture(overrides = {}) {
  document.body.innerHTML = `
    <input id="search" type="text" />
    <input id="disable-all" type="checkbox" />
    <div id="container"></div>
  `;
  const containerEl = document.getElementById("container");
  const searchInputEl = document.getElementById("search");
  const disableAllDefaultsEl =
    overrides.noDisableAllEl ? null : document.getElementById("disable-all");

  const userState = overrides.userState || {
    rules: [],
    disabledDefaultIds: [],
    enabledDefaultIds: [],
    disableAllDefaults: false,
  };
  const defaultRules = overrides.defaultRules || [];
  const catalogStore = overrides.catalogStore || makeCatalogStore();
  const onDirty = vi.fn();
  const onCreateCustomSpell =
    "onCreateCustomSpell" in overrides ? overrides.onCreateCustomSpell : vi.fn();
  const onConvertComboToSpell =
    "onConvertComboToSpell" in overrides ? overrides.onConvertComboToSpell : vi.fn();

  const tab = new CombosTab({
    containerEl,
    searchInputEl,
    disableAllDefaultsEl,
    catalogStore,
    getDefaultRules: () => defaultRules,
    getUserCombosState: () => userState,
    onDirty,
    onCreateCustomSpell,
    onConvertComboToSpell,
  });

  return {
    tab,
    containerEl,
    searchInputEl,
    disableAllDefaultsEl,
    userState,
    defaultRules,
    catalogStore,
    onDirty,
    onCreateCustomSpell,
    onConvertComboToSpell,
  };
}

describe("cleanRuleForSave", () => {
  it("cleans a full multi-stage rule with category, single spell without category, empty spells, and speed clamping", () => {
    const cleaned = cleanRuleForSave({
      name: "  Storm Chain  ",
      description: "  Fast combo  ",
      enabled: false,
      weight: 3.5,
      stages: [
        { category: " Air ", spells: [" bolt_1 ", "", "bolt_2"], speed: 2.5 },
        { category: "", spells: ["  CustomSpell  "], speed: 0.5 },
        { category: "  ", spells: ["  ", null], speed: 0 },
      ],
    });

    expect(cleaned).toEqual({
      name: "Storm Chain",
      description: "Fast combo",
      enabled: false,
      weight: 3.5,
      stages: [
        { category: "Air", spells: ["bolt_1", "bolt_2"], speed: 2.5 },
        { spell: "CustomSpell", speed: 1.0 },
        { spells: ["bolt"], speed: 1.0 },
      ],
    });
  });

  it("preserves legacy chain when no stages exist", () => {
    const cleaned = cleanRuleForSave({
      name: "   ",
      description: "",
      weight: 0,
      chain: "  Air:bolt -> Fire:surge  ",
    });

    expect(cleaned).toEqual({
      enabled: true,
      weight: 1,
      chain: "Air:bolt -> Fire:surge",
    });
  });

  it("falls back to default Air bolt stage when neither stages nor chain exist", () => {
    const cleaned = cleanRuleForSave({ weight: -5 });
    expect(cleaned).toEqual({
      enabled: true,
      weight: 0.01,
      stages: [{ category: "Air", spells: ["bolt"], speed: 1.0 }],
    });
  });
});

describe("buildCustomSpellFromCombo", () => {
  it("resolves aliases by category, falls back to shortName, then raw token, and chains cues", () => {
    const catalogStore = makeCatalogStore();
    const res = buildCustomSpellFromCombo(
      {
        name: "my-epic_combo!",
        stages: [
          { category: "Air", spells: ["bolt_1", "  ", "WaterfallTsunami"], speed: 2.0 },
          { category: "Fire", spell: "UnknownSpell", speed: 0.1 },
        ],
      },
      catalogStore
    );

    expect(res.suggestedId).toBe("MyEpicCombo");
    expect(res.spellDef.displayName).toBe("my-epic_combo!");
    expect(res.spellDef.category).toBe("Air");
    expect(res.spellDef.cues).toEqual([
      { id: "step_1", at: "@0.00", type: "spell", asset: "AirBolt_1", speed: 2.0 },
      { id: "step_2", at: ">step_1", type: "spell", asset: "WaterfallTsunami", speed: 2.0 },
      { id: "step_3", at: ">step_2", type: "spell", asset: "UnknownSpell", speed: 0.25 },
    ]);
  });

  it("handles missing/punctuation-only name, missing stages, and missing catalogStore", () => {
    const res = buildCustomSpellFromCombo({ name: "!!!" }, null);
    expect(res.suggestedId).toBe("ComboSpell");
    expect(res.spellDef.category).toBe("Air");
    expect(res.spellDef.cues).toEqual([
      { id: "step_1", at: "@0.00", type: "spell", asset: "bolt", speed: 1.5 },
    ]);
  });

  it("handles stage with empty spells array and no category", () => {
    const res = buildCustomSpellFromCombo(
      { name: "Test", stages: [{ category: "", spells: [], speed: 1.0 }] },
      makeCatalogStore()
    );
    expect(res.spellDef.category).toBe("Air");
    expect(res.spellDef.cues).toEqual([]);
  });
});

describe("CombosTab", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("renders empty state and adds a new combo", () => {
    const { tab, containerEl, userState, onDirty } = createTabFixture();
    tab.render();

    expect(containerEl.textContent).toContain("My Custom Combos (0)");
    expect(containerEl.querySelector(".empty-state")).not.toBeNull();

    tab.addNewCombo();
    expect(userState.rules).toHaveLength(1);
    expect(userState.rules[0].name).toBe("My Combo 1");
    expect(tab.expandedIndex).toBe(0);
    expect(onDirty).toHaveBeenCalledTimes(1);
    expect(containerEl.querySelector(".combo-row-editor")).not.toBeNull();
  });

  it("handles disableAllDefaults toggle and works when disableAllDefaultsEl is null", () => {
    const { tab, disableAllDefaultsEl, userState, onDirty } = createTabFixture({
      defaultRules: [{ id: "def_1", name: "Default 1", enabled: true, stages: [] }],
    });
    tab.render();

    disableAllDefaultsEl.checked = true;
    disableAllDefaultsEl.dispatchEvent(new Event("change"));
    expect(userState.disableAllDefaults).toBe(true);
    expect(onDirty).toHaveBeenCalledTimes(1);

    const f2 = createTabFixture({ noDisableAllEl: true });
    expect(() => f2.tab.render()).not.toThrow();
  });

  it("filters custom and default combos via searchInputEl", () => {
    const { tab, containerEl, searchInputEl } = createTabFixture({
      userState: {
        rules: [
          { name: "Alpha Air", enabled: true, stages: [{ category: "Air", spells: ["bolt"], speed: 1 }] },
          { name: "Beta Fire", enabled: true, stages: [{ category: "Fire", spells: ["surge"], speed: 1 }] },
        ],
      },
      defaultRules: [
        { id: "d1", name: "Default Alpha", enabled: true, stages: [{ category: "Air", spells: ["bolt"], speed: 1 }] },
        { id: "d2", name: "Default Gamma", enabled: true, stages: [{ category: "Water", spells: ["wave"], speed: 1 }] },
      ],
    });
    tab.render();
    expect(containerEl.querySelectorAll(".combo-row")).toHaveLength(4);

    searchInputEl.value = "alpha";
    searchInputEl.dispatchEvent(new Event("input"));
    expect(containerEl.querySelectorAll(".combo-row")).toHaveLength(2);
    expect(containerEl.textContent).toContain("Alpha Air");
    expect(containerEl.textContent).toContain("Default Alpha");
  });

  it("renders custom combo flow previews (multi-stage, disabled stage, legacy spell, empty, chain) and row actions", () => {
    const { tab, containerEl, userState, onDirty, onConvertComboToSpell } = createTabFixture({
      userState: {
        rules: [
          {
            name: "First",
            enabled: true,
            weight: 2,
            stages: [
              { category: "Air", spells: ["bolt_1", "bolt_2"], speed: 1.5 },
              { category: "", spell: "FireSurge", speed: 2.0, enabled: false },
              { category: "Water", spells: [], speed: 1.0 },
            ],
          },
          {
            name: "",
            enabled: false,
            chain: "Air:bolt -> Fire:surge",
          },
        ],
      },
    });
    tab.render();

    const rows = containerEl.querySelectorAll(".combo-row");
    expect(rows).toHaveLength(2);
    expect(rows[0].querySelectorAll(".stage-arrow")).toHaveLength(2);
    expect(rows[0].querySelector(".stage-pill.disabled")).not.toBeNull();
    expect(rows[0].textContent).toContain("(empty)");
    expect(rows[1].classList.contains("disabled")).toBe(true);
    expect(rows[1].textContent).toContain("Combo #2");
    expect(rows[1].textContent).toContain("Air:bolt -> Fire:surge");

    // Toggle enabled checkbox on row 0
    const chk = rows[0].querySelector('input[type="checkbox"]');
    chk.checked = false;
    chk.dispatchEvent(new Event("change"));
    expect(userState.rules[0].enabled).toBe(false);
    expect(onDirty).toHaveBeenCalled();

    // Edit / Close button
    const getButtons = (rowIdx) =>
      Array.from(containerEl.querySelectorAll(".combo-row")[rowIdx].querySelectorAll(".combo-row-actions button"));
    const editBtn = getButtons(0).find((b) => b.textContent === "Edit");
    editBtn.click();
    expect(tab.expandedIndex).toBe(0);

    // Move down row 0 -> becomes index 1, expandedIndex follows to 1
    const downBtn = getButtons(0).find((b) => b.textContent === "↓");
    downBtn.click();
    expect(userState.rules[1].name).toBe("First");
    expect(tab.expandedIndex).toBe(1);

    // Move up row 1 -> back to index 0, expandedIndex follows to 0
    const upBtn = getButtons(1).find((b) => b.textContent === "↑");
    upBtn.click();
    expect(userState.rules[0].name).toBe("First");
    expect(tab.expandedIndex).toBe(0);

    // Duplicate row 0
    const dupBtn = getButtons(0).find((b) => b.textContent === "Duplicate");
    dupBtn.click();
    expect(userState.rules).toHaveLength(3);
    expect(userState.rules[1].name).toBe("First (Copy)");
    expect(tab.expandedIndex).toBe(1);

    // Create Custom Spell button
    const toSpellBtn = getButtons(0).find((b) => b.textContent === "Create Custom Spell");
    toSpellBtn.click();
    expect(onConvertComboToSpell).toHaveBeenCalledWith(userState.rules[0]);

    // Delete row 0 while expandedIndex is 1 -> expandedIndex decrements to 0
    const delBtn0 = getButtons(0).find((b) => b.textContent === "Delete");
    delBtn0.click();
    expect(userState.rules).toHaveLength(2);
    expect(tab.expandedIndex).toBe(0);

    // Delete row 0 while expandedIndex is 0 -> expandedIndex becomes null
    const delBtnNow0 = getButtons(0).find((b) => b.textContent === "Delete");
    delBtnNow0.click();
    expect(userState.rules).toHaveLength(1);
    expect(tab.expandedIndex).toBeNull();
  });

  it("handles default combos toggling (shipped on/off), cloning, and converting to spell", () => {
    const { tab, containerEl, userState, defaultRules, onConvertComboToSpell } = createTabFixture({
      defaultRules: [
        {
          id: "def_on",
          name: "Shipped On",
          enabled: true,
          weight: 4,
          stages: [
            { category: "Air", spells: ["bolt"], speed: 1.2 },
            { spell: "FireSurge", speed: 1.5 },
          ],
        },
        {
          id: "def_off",
          name: "Shipped Off",
          enabled: false,
          stages: [{ category: "Water", spells: ["wave"], speed: 1.0 }],
        },
      ],
    });
    tab.render();

    const getDefRows = () => Array.from(containerEl.querySelectorAll(".combo-row"));
    expect(getDefRows()).toHaveLength(2);
    expect(getDefRows()[0].classList.contains("disabled")).toBe(false);
    expect(getDefRows()[1].classList.contains("disabled")).toBe(true);
    expect(getDefRows()[1].textContent).toContain("Off by default");

    // Disable shipped-on default -> added to disabledDefaultIds
    const chk0 = getDefRows()[0].querySelector('input[type="checkbox"]');
    chk0.checked = false;
    chk0.dispatchEvent(new Event("change"));
    expect(userState.disabledDefaultIds).toContain("def_on");

    // Re-enable shipped-on default -> removed from disabledDefaultIds
    const chk0Again = getDefRows()[0].querySelector('input[type="checkbox"]');
    chk0Again.checked = true;
    chk0Again.dispatchEvent(new Event("change"));
    expect(userState.disabledDefaultIds).not.toContain("def_on");

    // Enable shipped-off default -> added to enabledDefaultIds
    const chk1 = getDefRows()[1].querySelector('input[type="checkbox"]');
    chk1.checked = true;
    chk1.dispatchEvent(new Event("change"));
    expect(userState.enabledDefaultIds).toContain("def_off");
    expect(getDefRows()[1].classList.contains("disabled")).toBe(false);

    // Disable shipped-off default again -> removed from enabledDefaultIds
    const chk1Again = getDefRows()[1].querySelector('input[type="checkbox"]');
    chk1Again.checked = false;
    chk1Again.dispatchEvent(new Event("change"));
    expect(userState.enabledDefaultIds).not.toContain("def_off");

    // Convert default to custom spell
    const btns0 = Array.from(getDefRows()[0].querySelectorAll("button"));
    btns0.find((b) => b.textContent === "Create Custom Spell").click();
    expect(onConvertComboToSpell).toHaveBeenCalledWith(defaultRules[0]);

    // Clone default to user combos
    btns0.find((b) => b.textContent === "Clone to My Combos").click();
    expect(userState.rules).toHaveLength(1);
    expect(userState.rules[0].name).toBe("Shipped On (Custom)");
    expect(userState.rules[0].id).toBeUndefined();
    expect(tab.expandedIndex).toBe(0);
  });

  it("exercises full row editor: metadata, stage CRUD/reorder/toggle, comboboxes, and spell CRUD", () => {
    const onCreateCustomSpell = vi.fn((cb) => cb("BrandNewSpell"));
    const { tab, containerEl, userState, onDirty } = createTabFixture({
      userState: {
        rules: [
          {
            name: "Legacy Chain",
            enabled: true,
            weight: 2,
            chain: "Air:bolt",
          },
        ],
      },
      onCreateCustomSpell,
    });

    tab.expandedIndex = 0;
    tab.render();

    const rule = userState.rules[0];
    // Legacy chain should have been normalized into stages
    expect(Array.isArray(rule.stages)).toBe(true);
    expect(rule.chain).toBeUndefined();

    // Edit Combo Name, Roll Weight, Description, Status checkbox
    const editor = containerEl.querySelector(".combo-row-editor");
    const textInputs = editor.querySelectorAll('.grid-4 input[type="text"]');
    textInputs[0].value = "Updated Combo";
    textInputs[0].dispatchEvent(new Event("input"));
    expect(rule.name).toBe("Updated Combo");

    textInputs[1].value = "My description";
    textInputs[1].dispatchEvent(new Event("input"));
    expect(rule.description).toBe("My description");

    const weightInput = editor.querySelector('.grid-4 input[type="number"]');
    weightInput.value = "4.5";
    weightInput.dispatchEvent(new Event("input"));
    expect(rule.weight).toBe(4.5);
    weightInput.value = "not-a-number";
    weightInput.dispatchEvent(new Event("input"));
    expect(rule.weight).toBe(4.5);

    const statusChk = editor.querySelector('.grid-4 input[type="checkbox"]');
    statusChk.checked = false;
    statusChk.dispatchEvent(new Event("change"));
    expect(rule.enabled).toBe(false);

    // Add a second stage
    const addStageBtn = Array.from(containerEl.querySelectorAll("button")).find(
      (b) => b.textContent === "+ Add Stage"
    );
    addStageBtn.click();
    expect(rule.stages).toHaveLength(2);

    // Toggle stage 0 disabled
    const stage0Chk = containerEl.querySelector('.stage-card input[type="checkbox"]');
    stage0Chk.checked = false;
    stage0Chk.dispatchEvent(new Event("change"));
    expect(rule.stages[0].enabled).toBe(false);
    expect(containerEl.querySelector(".stage-card.disabled")).not.toBeNull();

    // Move stage 0 down
    const stage0Down = Array.from(
      containerEl.querySelectorAll(".stage-card")[0].querySelectorAll("button")
    ).find((b) => b.textContent === "↓");
    stage0Down.click();
    expect(rule.stages[1].enabled).toBe(false);

    // Move stage 1 up
    const stage1Up = Array.from(
      containerEl.querySelectorAll(".stage-card")[1].querySelectorAll("button")
    ).find((b) => b.textContent === "↑");
    stage1Up.click();
    expect(rule.stages[0].enabled).toBe(false);

    // Edit stage 0 category combobox and speed
    const stage0Card = containerEl.querySelectorAll(".stage-card")[0];
    const catInput = stage0Card.querySelector(".grid-2 input.input");
    catInput.value = "Fire";
    catInput.dispatchEvent(new Event("input"));
    expect(rule.stages[0].category).toBe("Fire");

    const speedInput = stage0Card.querySelector('.grid-2 input[type="number"]');
    speedInput.value = "0.5";
    speedInput.dispatchEvent(new Event("input"));
    expect(rule.stages[0].speed).toBe(1.0);
    speedInput.value = "2.5";
    speedInput.dispatchEvent(new Event("input"));
    expect(rule.stages[0].speed).toBe(2.5);

    // Add Spell in stage 0
    const addSpellBtn = Array.from(stage0Card.querySelectorAll("button")).find(
      (b) => b.textContent === "+ Add Spell"
    );
    addSpellBtn.click();
    expect(rule.stages[0].spells).toHaveLength(2);

    // Create Custom Spell in stage 0
    const createSpellBtn = Array.from(
      containerEl.querySelectorAll(".stage-card")[0].querySelectorAll("button")
    ).find((b) => b.textContent === "✦ Create Custom Spell");
    createSpellBtn.click();
    expect(onCreateCustomSpell).toHaveBeenCalledTimes(1);
    expect(rule.stages[0].spells).toContain("BrandNewSpell");

    // Edit spell combobox in stage 0
    const spellInput = containerEl.querySelector(".stage-spell-row input.input");
    spellInput.value = "FireSurge";
    spellInput.dispatchEvent(new Event("input"));
    expect(rule.stages[0].spells[0]).toBe("FireSurge");

    // Remove spells until empty -> pushes ""
    const initialSpellCount = rule.stages[0].spells.length;
    for (let i = 0; i < initialSpellCount; i++) {
      const rmBtn = containerEl
        .querySelectorAll(".stage-card")[0]
        .querySelector(".stage-spell-row button:not(.combobox-toggle)");
      rmBtn.click();
    }
    expect(rule.stages[0].spells).toEqual([""]);

    // Remove stage 1
    const rmStageBtn = Array.from(
      containerEl.querySelectorAll(".stage-card")[1].querySelectorAll("button")
    ).find((b) => b.textContent === "Remove Stage");
    rmStageBtn.click();
    expect(rule.stages).toHaveLength(1);
    expect(onDirty).toHaveBeenCalled();
  });

  it("covers branch edge cases in cleanRuleForSave, buildCustomSpellFromCombo, and CombosTab", () => {
    // cleanRuleForSave with missing spells array and whitespace-only chain
    expect(cleanRuleForSave({ stages: [{ category: "Air" }] })).toEqual({
      enabled: true,
      weight: 1,
      stages: [{ category: "Air", spells: ["bolt"], speed: 1.0 }],
    });
    expect(cleanRuleForSave({ chain: "   " })).toEqual({
      enabled: true,
      weight: 1,
      stages: [{ category: "Air", spells: ["bolt"], speed: 1.0 }],
    });

    // buildCustomSpellFromCombo with empty rule, missing catalog fields, and non-matching aliases
    const fromNull = buildCustomSpellFromCombo({}, {
      catalog: {
        spells: [
          { category: "Air", aliases: ["bolt"] }, // no shortName -> falls back to clean
          { aliases: null }, // no category, no shortName
        ],
      },
    });
    expect(fromNull.suggestedId).toBe("ComboSpell");
    expect(fromNull.spellDef.cues[0].asset).toBe("bolt");

    const fromNoSpellStage = buildCustomSpellFromCombo(
      { name: "NoSpell", stages: [{}] },
      makeCatalogStore()
    );
    expect(fromNoSpellStage.spellDef.cues).toEqual([]);

    // CombosTab edge cases: null callbacks, missing stages/chain, default rules without id/name/stages, close/reorder/delete branches
    const { tab, containerEl, userState } = createTabFixture({
      userState: {
        rules: [
          { name: "", enabled: true }, // no stages, no chain, no weight
          {
            name: "Second",
            enabled: true,
            stages: [{ spell: "LegacySingle" }, {}],
          },
        ],
      },
      defaultRules: [
        { name: "NoIdDefault", enabled: true }, // no id, no stages
        { enabled: false, stages: [{}] }, // no id, no name, empty stage
      ],
      onCreateCustomSpell: vi.fn((cb) => cb("")), // returns empty string
      onConvertComboToSpell: null,
    });

    // Expand rule 0 (no stages and no chain -> hits line 467 normalizeStages)
    tab.expandedIndex = 0;
    tab.render();
    expect(Array.isArray(userState.rules[0].stages)).toBe(true);

    // Click Close on expanded row 0 -> collapses
    const getButtons = (rowIdx) =>
      Array.from(containerEl.querySelectorAll(".combo-row")[rowIdx].querySelectorAll(".combo-row-actions button"));
    getButtons(0).find((b) => b.textContent === "Close").click();
    expect(tab.expandedIndex).toBeNull();

    // Move down row 0 when expandedIndex is null, then move up row 1
    getButtons(0).find((b) => b.textContent === "↓").click();
    expect(tab.expandedIndex).toBeNull();
    getButtons(1).find((b) => b.textContent === "↑").click();
    expect(tab.expandedIndex).toBeNull();

    // Duplicate unnamed rule 0 -> "Combo (Copy)"
    getButtons(0).find((b) => b.textContent === "Duplicate").click();
    expect(userState.rules[1].name).toBe("Combo (Copy)");

    // Click Create Custom Spell when onConvertComboToSpell is null (no-op)
    getButtons(0).find((b) => b.textContent === "Create Custom Spell").click();

    // Expand row 0, then delete row 2 (expandedIndex < idx -> unchanged)
    tab.expandedIndex = 0;
    tab.render();
    getButtons(2).find((b) => b.textContent === "Delete").click();
    expect(tab.expandedIndex).toBe(0);

    // Expand row 1 (which has legacy single spell and empty stage) and click Create Custom Spell returning ""
    tab.expandedIndex = 1;
    tab.render();
    const createSpellBtn = Array.from(
      containerEl.querySelectorAll(".stage-card")[0].querySelectorAll("button")
    ).find((b) => b.textContent === "✦ Create Custom Spell");
    createSpellBtn.click();

    // Default rules: toggle with unrelated ids in disabledDefaultIds/enabledDefaultIds, clone unnamed default, convert when null
    userState.disabledDefaultIds = ["other_id"];
    userState.enabledDefaultIds = ["other_enabled"];
    tab.render();
    const allRows = Array.from(containerEl.querySelectorAll(".combo-row"));
    const defRow0 = allRows[allRows.length - 2];
    const defRow1 = allRows[allRows.length - 1];
    const defChk0 = defRow0.querySelector('input[type="checkbox"]');
    defChk0.checked = false;
    defChk0.dispatchEvent(new Event("change"));
    expect(userState.disabledDefaultIds).toContain("NoIdDefault");
    expect(userState.disabledDefaultIds).toContain("other_id");

    Array.from(defRow1.querySelectorAll("button"))
      .find((b) => b.textContent === "Create Custom Spell")
      .click();
    Array.from(defRow1.querySelectorAll("button"))
      .find((b) => b.textContent === "Clone to My Combos")
      .click();
    expect(userState.rules[userState.rules.length - 1].name).toBe("Combo (Custom)");
  });

  it("toggles per-combo JSON preview and copies formatted JSON for custom and default combos", () => {
    vi.useFakeTimers();
    const writeText = vi.fn();
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });

    const userRule = {
      name: "  Storm Chain  ",
      enabled: true,
      weight: 3,
      stages: [{ category: "Air", spells: ["bolt_1", ""], speed: 2.0 }],
    };
    const defaultRule = {
      id: "builtin_fire",
      name: "Fire Barrage",
      enabled: true,
      weight: 2,
      stages: [{ category: "Fire", spells: ["surge"], speed: 1.5 }],
    };

    const { tab, containerEl } = createTabFixture({
      userState: {
        rules: [userRule],
        disabledDefaultIds: [],
        enabledDefaultIds: [],
        disableAllDefaults: false,
      },
      defaultRules: [defaultRule],
    });

    tab.render();

    // Initially no JSON panels are visible
    expect(containerEl.querySelectorAll(".combo-json-panel").length).toBe(0);

    // Open JSON for custom combo
    const getRows = () => Array.from(containerEl.querySelectorAll(".combo-row"));
    const userJsonBtn = Array.from(getRows()[0].querySelectorAll("button")).find(
      (b) => b.textContent === "JSON"
    );
    expect(userJsonBtn).toBeTruthy();
    userJsonBtn.click();

    const userPanel = getRows()[0].querySelector(".combo-json-panel");
    expect(userPanel).toBeTruthy();
    expect(userPanel.querySelector(".combo-json-header strong").textContent).toBe(
      "Combo JSON (Save Format)"
    );
    const expectedUserJson = JSON.stringify(cleanRuleForSave(userRule), null, 2);
    expect(userPanel.querySelector("pre.json-preview-pre").textContent).toBe(expectedUserJson);

    // Copy JSON from custom combo panel
    const copyBtn = Array.from(userPanel.querySelectorAll("button")).find(
      (b) => b.textContent === "Copy JSON"
    );
    copyBtn.click();
    expect(writeText).toHaveBeenCalledWith(expectedUserJson);
    expect(copyBtn.textContent).toBe("Copied!");
    vi.advanceTimersByTime(1200);
    expect(copyBtn.textContent).toBe("Copy JSON");

    // Open JSON for built-in default combo
    const defJsonBtn = Array.from(getRows()[1].querySelectorAll("button")).find(
      (b) => b.textContent === "JSON"
    );
    defJsonBtn.click();

    const defPanel = getRows()[1].querySelector(".combo-json-panel");
    expect(defPanel).toBeTruthy();
    expect(defPanel.querySelector(".combo-json-header strong").textContent).toBe(
      "Built-in Combo JSON (Read-Only)"
    );
    expect(defPanel.querySelector("pre.json-preview-pre").textContent).toBe(
      JSON.stringify(defaultRule, null, 2)
    );

    // Toggle both closed
    Array.from(getRows()[0].querySelectorAll("button"))
      .find((b) => b.textContent === "Hide JSON")
      .click();
    Array.from(getRows()[1].querySelectorAll("button"))
      .find((b) => b.textContent === "Hide JSON")
      .click();
    expect(containerEl.querySelectorAll(".combo-json-panel").length).toBe(0);

    vi.useRealTimers();
  });
});
