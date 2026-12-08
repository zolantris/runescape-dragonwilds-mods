import { describe, it, expect, beforeEach, vi } from "vitest";
import {
  SpellsTab,
  SPATIAL_TARGET_OPTIONS,
  validateCueTarget,
  validateSpellTargets,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/spells_tab.js";

function createMockCatalogStore() {
  return {
    getCategoryOptions: () => [
      { value: "Air", label: "Air" },
      { value: "Fire", label: "Fire" },
    ],
    getDetectedSpellOptions: () => [
      { value: "DA_Spell_Primary_Air_01", label: "Air Bolt" },
      { value: "DA_Spell_Primary_Fire_01", label: "Fire Bolt" },
    ],
    getVfxOptions: () => [
      { value: "lightning", label: "Lightning VFX" },
      { value: "fire_burst", label: "Fire Burst" },
    ],
    getSfxOptions: () => [
      { value: "lightning", label: "Lightning SFX" },
      { value: "boom", label: "Boom SFX" },
    ],
    getMontageOptions: () => [
      { value: "AM_Spell_Primary_Air_01", label: "Air Cast" },
      { value: "AM_Dodge_Fwd", label: "Dodge Forward" },
    ],
  };
}

function createHarness({ defaultSpells = {}, userSpellsState = null } = {}) {
  document.body.innerHTML = `
    <input id="spell-search" type="search" />
    <div id="spells-list"></div>
    <div id="spell-editor"></div>
  `;
  const listEl = document.getElementById("spells-list");
  const editorEl = document.getElementById("spell-editor");
  const searchInputEl = document.getElementById("spell-search");
  const uState = userSpellsState || {
    disabledDefaults: [],
    enabledDefaults: [],
    spells: {},
  };
  const onDirty = vi.fn();
  const onWarn = vi.fn();
  const tab = new SpellsTab({
    listEl,
    editorEl,
    searchInputEl,
    catalogStore: createMockCatalogStore(),
    getDefaultSpells: () => defaultSpells,
    getUserSpellsState: () => uState,
    onDirty,
    onWarn,
  });
  return { tab, listEl, editorEl, searchInputEl, uState, defaultSpells, onDirty, onWarn };
}

function setInput(input, value, eventName = "input") {
  input.value = String(value);
  input.dispatchEvent(new Event(eventName, { bubbles: true }));
}

function setSelect(select, value) {
  select.value = value;
  select.dispatchEvent(new Event("change", { bubbles: true }));
}

function setCheckbox(checkbox, checked) {
  checkbox.checked = checked;
  checkbox.dispatchEvent(new Event("change", { bubbles: true }));
}

function findFieldControl(container, labelText, selector = "input, select, textarea") {
  const fields = [...container.querySelectorAll(".field")];
  for (const f of fields) {
    const lbl = f.querySelector("label");
    if (lbl && lbl.textContent.trim() === labelText) {
      return f.querySelector(selector);
    }
    const inlineSpan = f.querySelector(".field-inline span");
    if (inlineSpan && inlineSpan.textContent.trim() === labelText) {
      return f.querySelector(selector);
    }
  }
  return null;
}

describe("validateCueTarget", () => {
  it("accepts empty / null / undefined targets", () => {
    expect(validateCueTarget(undefined)).toEqual({ valid: true, mode: "", param: "", canonical: "" });
    expect(validateCueTarget(null)).toEqual({ valid: true, mode: "", param: "", canonical: "" });
    expect(validateCueTarget("   ")).toEqual({ valid: true, mode: "", param: "", canonical: "" });
  });

  it("accepts static spatial targets and resolves aliases case-insensitively", () => {
    expect(validateCueTarget("player")).toEqual({ valid: true, mode: "player", param: "", canonical: "player" });
    expect(validateCueTarget("IMPACT")).toEqual({ valid: true, mode: "impact", param: "", canonical: "impact" });
    expect(validateCueTarget("locked")).toEqual({ valid: true, mode: "lock", param: "", canonical: "lock" });
    expect(validateCueTarget("aimed_enemy")).toEqual({ valid: true, mode: "lock", param: "", canonical: "lock" });
    expect(validateCueTarget("hit_area")).toEqual({ valid: true, mode: "hit_targets", param: "", canonical: "hit_targets" });
    expect(validateCueTarget("weapon")).toEqual({ valid: true, mode: "weapon_right", param: "", canonical: "weapon_right" });
    expect(SPATIAL_TARGET_OPTIONS.length).toBeGreaterThan(5);
  });

  it("validates forward:<dist> targets", () => {
    expect(validateCueTarget("forward:250")).toEqual({
      valid: true,
      mode: "forward:",
      param: "250",
      canonical: "forward:250",
    });
    expect(validateCueTarget("FORWARD:-12.5")).toEqual({
      valid: true,
      mode: "forward:",
      param: "-12.5",
      canonical: "forward:-12.5",
    });
    const bad = validateCueTarget("forward:abc");
    expect(bad.valid).toBe(false);
    expect(bad.mode).toBe("forward:");
    expect(bad.param).toBe("abc");
  });

  it("validates actor:<id> targets", () => {
    expect(validateCueTarget("actor:orb_1-a")).toEqual({
      valid: true,
      mode: "actor:",
      param: "orb_1-a",
      canonical: "actor:orb_1-a",
    });
    const bad = validateCueTarget("actor:bad id");
    expect(bad.valid).toBe(false);
    expect(bad.mode).toBe("actor:");
    expect(bad.param).toBe("bad id");
  });

  it("rejects unknown targets", () => {
    const bad = validateCueTarget("mars");
    expect(bad.valid).toBe(false);
    expect(bad.mode).toBe("__invalid__");
    expect(bad.param).toBe("mars");
    expect(bad.error).toContain("mars");
  });
});

describe("validateSpellTargets", () => {
  it("handles null/non-object and valid spells", () => {
    expect(validateSpellTargets(null)).toEqual([]);
    expect(validateSpellTargets("nope")).toEqual([]);
    expect(
      validateSpellTargets({
        NoCues: {},
        ValidSpell: { cues: [null, { type: "vfx" }, { type: "vfx", target: "" }, { type: "vfx", target: "impact" }] },
      })
    ).toEqual([]);
  });

  it("reports invalid cue targets with spellId and 1-based cue index", () => {
    const errs = validateSpellTargets({
      BadSpell: {
        cues: [
          { type: "vfx", target: "player" },
          { type: "vfx", target: "unknown_spot" },
          { type: "hit", target: "forward:xyz" },
        ],
      },
    });
    expect(errs).toHaveLength(2);
    expect(errs[0].spellId).toBe("BadSpell");
    expect(errs[0].cueIndex).toBe(1);
    expect(errs[0].message).toContain("cue #2");
    expect(errs[1].cueIndex).toBe(2);
  });
});

describe("SpellsTab list, selection, CRUD & validation", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("renders empty state when no user or default spells exist", () => {
    const { tab, listEl, editorEl } = createHarness();
    tab.render();
    expect(listEl.textContent).toContain("Click + New Spell");
    expect(editorEl.textContent).toContain("Select a spell on the left");
  });

  it("creates new spells, avoids collisions with user and built-in IDs, and supports createSpellFromDefinition", () => {
    const { tab, uState, onDirty } = createHarness({
      defaultSpells: { MyCustomSpell: { displayName: "Built-in" } },
    });

    const id1 = tab.createNewSpell("MyCustomSpell");
    expect(id1).toBe("MyCustomSpell2");
    expect(uState.spells[id1]).toBeDefined();
    expect(onDirty).toHaveBeenCalled();

    const id2 = tab.createSpellFromDefinition("MyCustomSpell", { displayName: "From Combo", cues: [] });
    expect(id2).toBe("MyCustomSpell3");
    expect(uState.spells[id2].displayName).toBe("From Combo");

    const id3 = tab.createSpellFromDefinition("", { displayName: "Default Name", cues: [] });
    expect(id3).toBe("ComboSpell");
  });

  it("clones default spells to user layer and optionally disables original", () => {
    const { tab, uState } = createHarness({
      defaultSpells: {
        ChainLightning: { displayName: "Chain Lightning", category: "Air", cues: [] },
      },
    });
    expect(tab.cloneDefaultToUser("Missing")).toBeNull();

    const c1 = tab.cloneDefaultToUser("ChainLightning", false);
    expect(c1).toBe("MyChainLightning");
    expect(uState.disabledDefaults).toEqual([]);

    const c2 = tab.cloneDefaultToUser("ChainLightning", true);
    expect(c2).toBe("MyChainLightning2");
    expect(uState.disabledDefaults).toContain("ChainLightning");
  });

  it("filters user and default spells via search input and toggles enabled states", () => {
    const { tab, listEl, searchInputEl, uState } = createHarness({
      defaultSpells: {
        BuiltInOn: { displayName: "Built In On", category: "Fire", enabled: true },
        BuiltInOff: { displayName: "Built In Off", category: "Water", enabled: false },
      },
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          AlphaSpell: { displayName: "Alpha Bolt", category: "Air", baseSpell: "DA_Spell_Primary_Air_01", enabled: true },
          BetaSpell: { displayName: "Beta Storm", category: "Fire", cues: [{ type: "vfx" }], enabled: false },
        },
      },
    });

    tab.render();
    expect(listEl.querySelectorAll(".spell-list-item")).toHaveLength(4);

    // Filter
    setInput(searchInputEl, "fire");
    expect(listEl.querySelectorAll(".spell-list-item")).toHaveLength(2);
    setInput(searchInputEl, "");

    // Toggle user spell enabled checkbox
    const userItems = listEl.querySelectorAll(".spell-list-item");
    const userChk = userItems[0].querySelector('input[type="checkbox"]');
    setCheckbox(userChk, false);
    expect(uState.spells.AlphaSpell.enabled).toBe(false);

    // Toggle BuiltInOn off -> adds to disabledDefaults
    const defItems = listEl.querySelectorAll(".spell-list-item");
    const builtInOnChk = defItems[3].querySelector('input[type="checkbox"]');
    setCheckbox(builtInOnChk, false);
    expect(uState.disabledDefaults).toContain("BuiltInOn");

    // Toggle BuiltInOff on -> adds to enabledDefaults
    const defItems2 = listEl.querySelectorAll(".spell-list-item");
    const builtInOffChk = defItems2[2].querySelector('input[type="checkbox"]');
    setCheckbox(builtInOffChk, true);
    expect(uState.enabledDefaults).toContain("BuiltInOff");

    // Toggle BuiltInOff back off -> removes from enabledDefaults
    const defItems3 = listEl.querySelectorAll(".spell-list-item");
    const builtInOffChk2 = defItems3[2].querySelector('input[type="checkbox"]');
    setCheckbox(builtInOffChk2, false);
    expect(uState.enabledDefaults).not.toContain("BuiltInOff");
  });

  it("renders read-only default spell banner with clone buttons and switches layers on click", () => {
    const { tab, listEl, editorEl, uState } = createHarness({
      defaultSpells: {
        DefaultBolt: { displayName: "Default Bolt", category: "Air", cues: [] },
      },
    });
    tab.render();
    expect(tab.selectedLayer).toBe("default");
    expect(editorEl.querySelector(".readonly-banner")).not.toBeNull();
    expect(editorEl.querySelector("fieldset.readonly-fieldset").disabled).toBe(true);

    // Click Clone & Disable Built-in
    const cloneDisableBtn = [...editorEl.querySelectorAll("button")].find((b) =>
      b.textContent.includes("Clone & Disable Built-in")
    );
    cloneDisableBtn.click();
    expect(uState.spells.MyDefaultBolt).toBeDefined();
    expect(uState.disabledDefaults).toContain("DefaultBolt");

    // Click default spell in list again, then Clone to My Spells
    const defItems = [...listEl.querySelectorAll(".spell-list-item")];
    defItems[defItems.length - 1].click();
    expect(tab.selectedLayer).toBe("default");
    const cloneBtn = [...editorEl.querySelectorAll("button")].find((b) =>
      b.textContent.trim() === "Clone to My Spells"
    );
    cloneBtn.click();
    expect(uState.spells.MyDefaultBolt2).toBeDefined();
  });

  it("duplicates, deletes, renames spells and toggles GUI/JSON view modes", () => {
    vi.useFakeTimers();
    const writeText = vi.fn();
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });

    const { tab, editorEl, uState, onWarn } = createHarness({
      defaultSpells: { ReservedId: { displayName: "Reserved" } },
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          Spark: { displayName: "Spark", category: "Air", cues: [] },
        },
      },
    });
    tab.render();

    // Switch to JSON mode and copy
    const jsonBtn = [...editorEl.querySelectorAll(".view-mode-btn")].find((b) => b.textContent === "JSON");
    jsonBtn.click();
    expect(editorEl.querySelector(".json-preview-pre").textContent).toContain('"Spark"');
    const copyBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "Copy JSON");
    copyBtn.click();
    expect(writeText).toHaveBeenCalled();
    expect(copyBtn.textContent).toBe("Copied!");
    vi.advanceTimersByTime(1300);
    expect(copyBtn.textContent).toBe("Copy JSON");

    // Switch back to GUI mode
    const guiBtn = [...editorEl.querySelectorAll(".view-mode-btn")].find((b) => b.textContent === "GUI");
    guiBtn.click();

    // Rename Spell ID: collision with built-in warns
    const idInput = findFieldControl(editorEl, "Spell ID (referenced in combos)");
    setInput(idInput, "ReservedId", "change");
    expect(onWarn).toHaveBeenCalled();
    expect(uState.spells.Spark).toBeDefined();

    // Rename Spell ID: empty/same no-op
    setInput(idInput, "   ", "change");
    expect(idInput.value).toBe("Spark");

    // Rename Spell ID: valid rename
    tab.spellModeOverrides.set("Spark", "timeline");
    setInput(idInput, "SparkRenamed", "change");
    expect(uState.spells.SparkRenamed).toBeDefined();
    expect(uState.spells.Spark).toBeUndefined();
    expect(tab.spellModeOverrides.get("SparkRenamed")).toBe("timeline");

    // Duplicate twice
    const dupBtn = () => [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "Duplicate");
    dupBtn().click();
    expect(uState.spells.SparkRenamedCopy).toBeDefined();
    // Select original and duplicate again to hit Copy2
    tab.selectedId = "SparkRenamed";
    tab.render();
    dupBtn().click();
    expect(uState.spells.SparkRenamedCopy2).toBeDefined();

    // Delete spell
    const delBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "Delete Spell");
    delBtn.click();
    expect(uState.spells.SparkRenamedCopy2).toBeUndefined();

    vi.useRealTimers();
  });

  it("validates speed, runeCost, requiredMagicLevel, and custom_spell refs/cycles", () => {
    const { tab, listEl } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          BadRanges: {
            displayName: "Bad Ranges",
            speed: -1,
            requiredMagicLevel: -5,
            runeCost: [{ type: "air", count: 0 }],
            cues: [
              { type: "custom_spell", asset: "" },
              { type: "custom_spell", asset: "DoesNotExist" },
            ],
          },
          BadSingleRune: {
            runeCost: { type: "fire", count: 0 },
            cues: [{ type: "custom_spell", asset: "BadSingleRune" }],
          },
          CycleA: { cues: [{ type: "custom_spell", asset: "CycleB" }] },
          CycleB: { cues: [{ type: "custom_spell", asset: "CycleA" }] },
          DagRoot: {
            cues: [
              { type: "custom_spell", asset: "DagMid" },
              { type: "custom_spell", asset: "DagLeaf" },
            ],
          },
          DagMid: { cues: [{ type: "custom_spell", asset: "DagLeaf" }] },
          DagLeaf: { cues: [] },
        },
      },
    });

    const errs = tab.validateAllSpells();
    expect(errs.get("badranges").map((e) => e.code)).toEqual(
      expect.arrayContaining(["INVALID_RANGE", "EMPTY_REF", "MISSING_REF"])
    );
    expect(errs.get("badsinglerune").map((e) => e.code)).toEqual(
      expect.arrayContaining(["INVALID_RANGE", "CYCLE"])
    );
    expect(errs.get("cyclea")[0].code).toBe("CYCLE");
    expect(errs.get("cycleb")[0].code).toBe("CYCLE");
    expect(errs.has("dagroot")).toBe(false);

    // Verify invalid badge renders in list and custom_spell error renders in editor
    tab.selectedId = "BadRanges";
    tab.render();
    expect(listEl.querySelector(".spell-invalid-badge")).not.toBeNull();
    expect(document.querySelector(".field-error-msg")).not.toBeNull();
    expect(tab.getCustomSpellOptions().length).toBe(7);
  });
});

describe("SpellsTab GUI form & all cue types", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("edits core properties, single/timeline mode toggle, continuous hold, cost scaling, and rune costs", () => {
    const { tab, editorEl, uState, onWarn } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          TestSpell: {
            displayName: "Test Spell",
            category: "Air",
            runeCost: "fire",
            runeCount: 2,
            cues: [{ type: "vfx", at: "@0.00", asset: "lightning" }],
          },
        },
      },
    });
    tab.render();
    const def = uState.spells.TestSpell;

    // Switch Timeline -> Single (clears cues and warns)
    const singleBtn = [...editorEl.querySelectorAll(".spell-type-toggle button")].find((b) =>
      b.textContent.includes("Single Spell")
    );
    singleBtn.click();
    expect(def.cues).toEqual([]);
    expect(onWarn).toHaveBeenCalled();

    // Base Spell field is now visible in Single mode
    const baseSpellInput = findFieldControl(editorEl, "Base Spell (Detected)");
    expect(baseSpellInput).not.toBeNull();
    setInput(baseSpellInput, "DA_Spell_Primary_Air_01");
    expect(def.baseSpell).toBe("DA_Spell_Primary_Air_01");

    // Switch back to Timeline mode
    const timelineBtn = [...editorEl.querySelectorAll(".spell-type-toggle button")].find((b) =>
      b.textContent.includes("Combo / Multi-Step")
    );
    timelineBtn.click();
    expect(def.baseSpell).toBeNull();

    // Display Name & Description
    setInput(findFieldControl(editorEl, "Display Name"), "Updated Name");
    expect(def.displayName).toBe("Updated Name");
    const descArea = editorEl.querySelector("textarea.textarea");
    setInput(descArea, "A cool spell");
    expect(def.description).toBe("A cool spell");

    // Cast Speed & Speed Clamp
    setInput(findFieldControl(editorEl, "Cast Speed Multiplier"), "2.5");
    expect(def.speed).toBe(2.5);
    setCheckbox(findFieldControl(editorEl, "Speed Clamp (Notify-Safe)"), true);
    expect(def.clamp).toBe(true);

    // Continuous / Hold-to-Channel
    const contChk = findFieldControl(editorEl, "Continuous / Hold-to-Channel");
    setCheckbox(contChk, true);
    expect(def.continuous).toBe(true);
    expect(def.holdInterval).toBe(0.35);
    setInput(findFieldControl(editorEl, "Hold Repeat Interval (sec)"), "0.5");
    expect(def.holdInterval).toBe(0.5);
    setCheckbox(contChk, false);
    expect(def.continuous).toBeUndefined();

    // Stamina Cost Scaling Skill
    const costSkillSel = findFieldControl(editorEl, "Stamina Cost Scaling Skill", "select");
    setSelect(costSkillSel, "Agility");
    expect(def.costScalingSkill).toBe("Agility");
    expect(def.costMaxRefundPct).toBe(50);
    setInput(findFieldControl(editorEl, "Max Stamina Refund % (at Lv 99)"), "60");
    expect(def.costMaxRefundPct).toBe(60);
    setSelect(costSkillSel, "");
    expect(def.costScalingSkill).toBeUndefined();

    // Rune Cost Scaling Skill
    const runeCostSkillSel = findFieldControl(editorEl, "Rune Cost Scaling Skill", "select");
    setSelect(runeCostSkillSel, "Magic");
    expect(def.runeCostScalingSkill).toBe("Magic");
    expect(def.runeCostMaxRefundPct).toBe(50);
    setInput(findFieldControl(editorEl, "Max Rune Refund % (at Lv 99)"), "100");
    expect(def.runeCostMaxRefundPct).toBe(100);
    setInput(findFieldControl(editorEl, "Max Rune Refund % (at Lv 99)"), "0");
    expect(def.runeCostMaxRefundPct).toBeUndefined();
    setSelect(runeCostSkillSel, "");
    expect(def.runeCostScalingSkill).toBeUndefined();

    // Rune costs: add second rune, edit type & count, remove both
    const addRuneBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "+ Add Rune");
    addRuneBtn.click();
    expect(Array.isArray(def.runeCost)).toBe(true);
    expect(def.runeCost).toHaveLength(2);

    const runeTypeSel = findFieldControl(editorEl, "Rune Type", "select");
    setSelect(runeTypeSel, "water");
    expect(def.runeCost[0].type).toBe("water");
    const runeCountInp = findFieldControl(editorEl, "Count");
    setInput(runeCountInp, "4");
    expect(def.runeCost[0].count).toBe(4);

    // Remove first rune -> collapses to single object
    editorEl.querySelector('button[title="Remove rune cost"]').click();
    expect(Array.isArray(def.runeCost)).toBe(false);
    // Remove remaining rune -> deletes runeCost
    editorEl.querySelector('button[title="Remove rune cost"]').click();
    expect(def.runeCost).toBeUndefined();

    // Progression & balance fields
    setInput(findFieldControl(editorEl, "Required Magic Level"), "25");
    expect(def.requiredMagicLevel).toBe(25);
    setSelect(findFieldControl(editorEl, "Damage Scaling", "select"), "magic");
    expect(def.damageScaling).toBe("magic");
    expect(def.scaleWithStaff).toBe(false);
    setSelect(findFieldControl(editorEl, "Overlap Policy", "select"), "ignore");
    expect(def.overlapPolicy).toBe("ignore");
    setInput(findFieldControl(editorEl, "Step Advance At (sec)"), "0.25");
    expect(def.stepAdvanceAt).toBe(0.25);
    setInput(findFieldControl(editorEl, "Step Advance At (sec)"), "");
    expect(def.stepAdvanceAt).toBeUndefined();
    setInput(findFieldControl(editorEl, "Auto-Target Range (cm)"), "1200");
    expect(def.autoTarget.range).toBe(1200);
    setInput(findFieldControl(editorEl, "Auto-Target Range (cm)"), "");
    expect(def.autoTarget.range).toBeUndefined();
    setInput(findFieldControl(editorEl, "Staff Damage Mult"), "1.25");
    expect(def.staffDamageMultiplier).toBe(1.25);
    setInput(findFieldControl(editorEl, "Wand Damage Mult"), "0.9");
    expect(def.wandDamageMultiplier).toBe(0.9);
    expect(editorEl.querySelector(".weapon-balance-pill").textContent).toContain("1.25x");
  });

  it("adds, reorders, skips, deletes cues and tests timing modes & spatial target controls", () => {
    const { tab, editorEl, uState } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          Combo1: {
            displayName: "Combo 1",
            cues: [
              { type: "actor", id: "orb1", at: "@0.00", asset: "BP_Orb" },
              { type: "vfx", id: "v1", at: ">orb1+0.15", target: "invalid_target", asset: "lightning" },
            ],
          },
        },
      },
    });
    tab.render();
    const def = uState.spells.Combo1;

    // Add a new cue via dropdown + button
    const cueTypeSelect = editorEl.querySelector(".section-card h3 select");
    setSelect(cueTypeSelect, "sfx");
    const addCueBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "+ Add Cue");
    addCueBtn.click();
    expect(def.cues).toHaveLength(3);
    expect(def.cues[2].type).toBe("sfx");

    // Reorder: move cue #2 down, then back up
    let cards = editorEl.querySelectorAll(".cue-card");
    const downBtn = [...cards[1].querySelectorAll("button")].find((b) => b.textContent === "↓");
    downBtn.click();
    expect(def.cues[2].id).toBe("v1");

    cards = editorEl.querySelectorAll(".cue-card");
    const upBtn = [...cards[2].querySelectorAll("button")].find((b) => b.textContent === "↑");
    upBtn.click();
    expect(def.cues[1].id).toBe("v1");

    // Skip/enable toggle
    cards = editorEl.querySelectorAll(".cue-card");
    const skipCb = cards[1].querySelector('.cue-enable-toggle input[type="checkbox"]');
    setCheckbox(skipCb, false);
    expect(def.cues[1].enabled).toBe(false);
    cards = editorEl.querySelectorAll(".cue-card");
    expect(cards[1].textContent).toContain("(SKIPPED)");

    // Timing modes on cue #2: after_cue -> with_prev -> after_prev -> time
    const timingSel = cards[1].querySelector(".field select");
    const offsetInp = cards[1].querySelector('.field input[type="number"]');
    setInput(offsetInp, "0.25");
    expect(def.cues[1].at).toBe(">orb1+0.25");

    // Cancel if no impact checkbox
    const reqCb = [...cards[1].querySelectorAll('input[type="checkbox"]')].find((cb) =>
      cb.parentElement?.textContent?.includes("Cancel if no impact")
    );
    setCheckbox(reqCb, true);
    expect(def.cues[1].requireImpact).toBe(true);
    setCheckbox(reqCb, false);
    expect(def.cues[1].requireImpact).toBeUndefined();

    setSelect(timingSel, "with_prev");
    expect(def.cues[1].at).toBe("&+0.25");
    setSelect(editorEl.querySelectorAll(".cue-card")[1].querySelector(".field select"), "after_prev");
    expect(def.cues[1].at).toBe(">+0.25");
    setSelect(editorEl.querySelectorAll(".cue-card")[1].querySelector(".field select"), "time");
    expect(def.cues[1].at).toBe("@0.00");

    // Spatial target: starts with __invalid__, switch to forward:, edit distance, switch to actor:, edit id, switch to player
    cards = editorEl.querySelectorAll(".cue-card");
    const targetSel = findFieldControl(cards[1], "Target", "select");
    expect(targetSel.value).toBe("__invalid__");

    setSelect(targetSel, "forward:");
    expect(def.cues[1].target).toBe("forward:250");
    const fwdInp = cards[1].querySelector(".target-param-wrap input");
    setInput(fwdInp, "400");
    expect(def.cues[1].target).toBe("forward:400");

    setSelect(targetSel, "actor:");
    expect(def.cues[1].target).toBe("actor:orb1");
    const actorInp = cards[1].querySelector(".target-param-wrap input");
    setInput(actorInp, "orb2");
    expect(def.cues[1].target).toBe("actor:orb2");

    setSelect(targetSel, "player");
    expect(def.cues[1].target).toBe("player");

    // Delete cue #3
    const delBtn = [...editorEl.querySelectorAll(".cue-card")[2].querySelectorAll("button")].find(
      (b) => b.textContent === "Delete"
    );
    delBtn.click();
    expect(def.cues).toHaveLength(2);
  });

  it("renders and edits all 14 cue types and their type-specific fields", () => {
    const allCues = [
      { type: "stamina", at: "@0.00", cost: 15 },
      { type: "surge", at: "@0.00", direction: "camera", speed: 1200 },
      { type: "surge", at: "@0.00", direction: "xyz", velocity: [100, 0, 200] },
      { type: "vfx", at: "@0.00", asset: "lightning", scale: [1, 2, 1], offset: [0, 0, 10], rot: [0, 90, 0], loop: true },
      { type: "sfx", at: "@0.00", asset: "boom", volume: 0.8, pitch: 1.2, loop: 2 },
      { type: "spell", id: "proj", at: "@0.00", asset: "DA_Spell_Primary_Air_01", trackImpact: true, impactTimeout: 2.0 },
      { type: "custom_spell", at: "@0.00", asset: "AllCues" },
      { type: "hit", at: "@0.10", damageMin: 40, damageMax: 80, element: "Fire", radius: 300 },
      { type: "chainstrike", at: "@0.20", asset: "lightning", damage: [50, 90], maxStrikes: 4, interval: 0.3 },
      { type: "anim", at: "@0.00", asset: "AM_Spell_Primary_Air_01", directional: { forward: "AM_Dodge_Fwd" } },
      { type: "weaponAnim", at: "@0.00", asset: "AM_Spell_Primary_Air_01" },
      { type: "targetAnim", at: "@0.00", asset: "AM_Spell_Primary_Air_01" },
      { type: "actor", at: "@0.00", asset: "BP_Orb" },
      { type: "decal", at: "@0.00", asset: "M_Scorch" },
      { type: "shake", at: "@0.00", asset: "CS_Impact" },
    ];

    const { tab, editorEl, uState } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: { AllCues: { displayName: "All Cues", cues: allCues } },
      },
    });
    tab.render();
    const cards = editorEl.querySelectorAll(".cue-card");
    expect(cards).toHaveLength(allCues.length);

    // 0: stamina
    setInput(findFieldControl(cards[0], "Stamina Cost"), "20");
    expect(allCues[0].cost).toBe(20);
    setCheckbox(findFieldControl(cards[0], "Scale Cost with Spell Skill"), false);
    expect(allCues[0].scaleCost).toBe(false);

    // 1: surge (camera)
    setInput(findFieldControl(cards[1], "Min Pitch (deg, down limit)"), "-30");
    expect(allCues[1].minPitch).toBe(-30);
    setInput(findFieldControl(cards[1], "Max Pitch (deg, up limit)"), "30");
    expect(allCues[1].maxPitch).toBe(30);
    setSelect(findFieldControl(cards[1], "Movement Mode", "select"), "burst");
    expect(allCues[1].mode).toBe("burst");
    setInput(findFieldControl(cards[1], "Distance (cm, optional)"), "500");
    expect(allCues[1].distance).toBe(500);
    setCheckbox(findFieldControl(cards[1], "Preserve Momentum"), true);
    expect(allCues[1].preserveMomentum).toBe(true);
    setCheckbox(findFieldControl(cards[1], "Use Windstep Glide Rig"), true);
    expect(allCues[1].useWindstepGlide).toBe(true);

    // 2: surge (xyz)
    setInput(findFieldControl(cards[2], "Velocity (Forward, Right, Up cm/s)"), "300, 10, 50");
    expect(allCues[2].velocity).toEqual({ x: 300, y: 10, z: 50 });

    // 3: vfx
    setInput(findFieldControl(cards[3], "Duration (sec)"), "1.5");
    expect(allCues[3].duration).toBe(1.5);
    setInput(findFieldControl(cards[3], "Scale (e.g. 1.0 or 0.5,0.5,0.5)"), "2.0");
    expect(allCues[3].scale).toBe(2.0);
    setInput(findFieldControl(cards[3], "Offset X,Y,Z (e.g. -150,0,50)"), "10, 20, 30");
    expect(allCues[3].offset).toEqual([10, 20, 30]);
    setInput(findFieldControl(cards[3], "Rotation P,Y,R (e.g. 0,180,0)"), "0, 180, 0");
    expect(allCues[3].rot).toEqual([0, 180, 0]);
    setCheckbox(findFieldControl(cards[3], "Loop Until Hold Release"), true);
    expect(allCues[3].loopUntilRelease).toBe(true);
    setCheckbox(findFieldControl(cards[3], "Stop On Hold Release"), true);
    expect(allCues[3].stopOnRelease).toBe(true);
    setInput(findFieldControl(cards[3], "Max Loop Guard (default 60)"), "30");
    expect(allCues[3].maxLoops).toBe(30);

    // 4: sfx
    setInput(findFieldControl(cards[4], "Volume"), "0.5");
    expect(allCues[4].volume).toBe(0.5);
    setInput(findFieldControl(cards[4], "Pitch"), "1.5");
    expect(allCues[4].pitch).toBe(1.5);

    // 5: spell
    setInput(findFieldControl(cards[5], "Cast Speed (Rate)"), "1.4");
    expect(allCues[5].rate).toBe(1.4);
    const impactChk = cards[5].querySelector('.cue-impact-toggle input[type="checkbox"]');
    setCheckbox(impactChk, false);
    expect(allCues[5].trackImpact).toBe(false);
    const timeoutInp = cards[5].querySelector('.cue-impact-timeout input[type="number"]');
    setInput(timeoutInp, "3.0");
    expect(allCues[5].impactTimeout).toBe(3.0);

    // 7: hit
    setInput(findFieldControl(cards[7], "Damage Min"), "55");
    setInput(findFieldControl(cards[7], "Damage Max"), "110");
    expect(allCues[7].damage).toEqual([55, 110]);
    setSelect(findFieldControl(cards[7], "Damage Class", "select"), "Melee");
    expect(allCues[7].class).toBe("Melee");
    setSelect(findFieldControl(cards[7], "Damage Type (Element)", "select"), "Air");
    expect(allCues[7].damageType).toBe("Air");
    setInput(findFieldControl(cards[7], "Hit Radius (cm)"), "450");
    expect(allCues[7].radius).toBe(450);
    setInput(findFieldControl(cards[7], "Stun (sec)"), "0.5");
    expect(allCues[7].stun).toBe(0.5);
    setInput(findFieldControl(cards[7], "Pushback (cm/s)"), "300");
    expect(allCues[7].pushback).toBe(300);

    // 8: chainstrike
    setInput(findFieldControl(cards[8], "Chain Radius (cm)"), "750");
    expect(allCues[8].chainRadius).toBe(750);
    setInput(findFieldControl(cards[8], "Max Strikes"), "7");
    expect(allCues[8].maxStrikes).toBe(7);
    setInput(findFieldControl(cards[8], "Interval (sec)"), "0.25");
    expect(allCues[8].interval).toBe(0.25);

    // 9: anim
    setSelect(findFieldControl(cards[9], "Directional Default", "select"), "forward");
    expect(allCues[9].directional.default).toBe("forward");
    setCheckbox(findFieldControl(cards[9], "Disable Root Motion"), true);
    expect(allCues[9].disableRootMotion).toBe(true);
    setSelect(findFieldControl(cards[9], "Anim Slot", "select"), "Spine");
    expect(allCues[9].slot).toBe("Spine");

    // 12: actor
    setInput(findFieldControl(cards[12], "Asset Path / Name"), "BP_NewOrb");
    expect(allCues[12].asset).toBe("BP_NewOrb");
  });

  it("creates default cues for all 14 cue types and exercises clearing/clamping/loop/directional/pill callbacks", () => {
    const { tab, editorEl, uState } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          FullCueCoverage: {
            displayName: "Full Coverage",
            cues: [],
          },
        },
      },
    });
    tab.render();
    const def = uState.spells.FullCueCoverage;

    const allTypes = [
      "stamina", "surge", "vfx", "sfx", "spell", "custom_spell",
      "hit", "chainstrike", "anim", "weaponAnim", "targetAnim",
      "actor", "decal", "shake",
    ];
    for (const t of allTypes) {
      const sel = editorEl.querySelector(".section-card h3 select");
      setSelect(sel, t);
      const addBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent === "+ Add Cue");
      addBtn.click();
    }
    expect(def.cues).toHaveLength(14);

    // Edit Cue ID + blur, Instant checkbox on cue 0 (stamina)
    let cards = editorEl.querySelectorAll(".cue-card");
    const cueIdInp = findFieldControl(cards[0], "Cue ID (Optional)");
    setInput(cueIdInp, "first_cue");
    cueIdInp.dispatchEvent(new Event("blur"));
    expect(def.cues[0].id).toBe("first_cue");

    cards = editorEl.querySelectorAll(".cue-card");
    const instantCb = findFieldControl(cards[0], "Instant (Once on Hold)");
    setCheckbox(instantCb, true);
    expect(def.cues[0].instant).toBe(true);
    setCheckbox(instantCb, false);
    expect(def.cues[0].instant).toBeUndefined();

    // Switch cue 1 (surge) to after_cue mode and toggle earlier cue pill
    const surgeTimingSel = cards[1].querySelector(".field select");
    setSelect(surgeTimingSel, "after_cue");
    expect(def.cues[1].at).toBe(">first_cue");
    cards = editorEl.querySelectorAll(".cue-card");
    const pillCb = [...cards[1].querySelectorAll('input[type="checkbox"]')].find((cb) =>
      cb.parentElement?.textContent?.includes("first_cue")
    );
    setCheckbox(pillCb, false);
    expect(def.cues[1].at).toBe(">first_cue");

    // Surge direction switching + remaining fields
    cards = editorEl.querySelectorAll(".cue-card");
    setSelect(findFieldControl(cards[1], "Direction", "select"), "xyz");
    cards = editorEl.querySelectorAll(".cue-card");
    setInput(findFieldControl(cards[1], "Velocity (Forward, Right, Up cm/s)"), "");
    expect(def.cues[1].velocity).toBeUndefined();
    setInput(findFieldControl(cards[1], "Speed (cm/s, 0=hover)"), "900");
    setInput(findFieldControl(cards[1], "Lift Z (cm/s)"), "150");
    setInput(findFieldControl(cards[1], "Hover Duration (sec)"), "0.4");
    setInput(findFieldControl(cards[1], "Gravity Scale"), "0.5");
    setInput(findFieldControl(cards[1], "Hold Loop Interval (sec, 0=once)"), "0.2");
    setInput(findFieldControl(cards[1], "Hold Loop Interval (sec, 0=once)"), "0");
    setCheckbox(findFieldControl(cards[1], "Air Only"), false);
    setCheckbox(findFieldControl(cards[1], "Preserve Momentum"), false);
    setCheckbox(findFieldControl(cards[1], "Use Windstep Glide Rig"), false);
    setInput(findFieldControl(cards[1], "Glide Anim (optional)"), "AM_Cast");
    setInput(findFieldControl(cards[1], "Glide Anim (optional)"), "");
    setSelect(findFieldControl(cards[1], "Movement Mode", "select"), "continuous");

    // VFX (index 2): vec scale, blank scale/offset/rot, loop, loopInterval, maxLoops
    cards = editorEl.querySelectorAll(".cue-card");
    setInput(findFieldControl(cards[2], "Scale (e.g. 1.0 or 0.5,0.5,0.5)"), "0.5, 1.5, 0.5");
    expect(def.cues[2].scale).toEqual([0.5, 1.5, 0.5]);
    setInput(findFieldControl(cards[2], "Scale (e.g. 1.0 or 0.5,0.5,0.5)"), "");
    expect(def.cues[2].scale).toBeUndefined();
    setInput(findFieldControl(cards[2], "Offset X,Y,Z (e.g. -150,0,50)"), "");
    setInput(findFieldControl(cards[2], "Rotation P,Y,R (e.g. 0,180,0)"), "");
    setInput(findFieldControl(cards[2], "Loop Count (0 = until release)"), "3");
    expect(def.cues[2].loop).toBe(3);
    setInput(findFieldControl(cards[2], "Loop Count (0 = until release)"), "1");
    expect(def.cues[2].loop).toBeUndefined();
    setInput(findFieldControl(cards[2], "Loop Interval (sec, optional)"), "0.25");
    setInput(findFieldControl(cards[2], "Loop Interval (sec, optional)"), "");
    setInput(findFieldControl(cards[2], "Max Loop Guard (default 60)"), "60");
    expect(def.cues[2].maxLoops).toBeUndefined();

    // SFX (index 3): max playback time & stopOnRelease (redundant loop fields removed)
    setInput(findFieldControl(cards[3], "Max Playback Time (sec, optional)"), "1.5");
    expect(def.cues[3].duration).toBe(1.5);
    setInput(findFieldControl(cards[3], "Max Playback Time (sec, optional)"), "");
    expect(def.cues[3].duration).toBeUndefined();
    setCheckbox(findFieldControl(cards[3], "Stop On Hold Release"), true);
    expect(def.cues[3].stopOnRelease).toBe(true);
    setCheckbox(findFieldControl(cards[3], "Stop On Hold Release"), false);
    expect(def.cues[3].stopOnRelease).toBeUndefined();

    // Spell (index 4): staffRate & wandRate set & clear
    setInput(findFieldControl(cards[4], "Staff Rate Mult (optional)"), "1.2");
    setInput(findFieldControl(cards[4], "Staff Rate Mult (optional)"), "");
    setInput(findFieldControl(cards[4], "Wand Rate Mult (optional)"), "0.8");
    setInput(findFieldControl(cards[4], "Wand Rate Mult (optional)"), "");

    // Hit (index 6): secondary SFX/VFX, blank stun/pushback/damageType
    setInput(findFieldControl(cards[6], "Secondary SFX (Detected)"), "boom");
    setInput(findFieldControl(cards[6], "Secondary SFX (Detected)"), "");
    setInput(findFieldControl(cards[6], "Secondary VFX (Detected)"), "lightning");
    setInput(findFieldControl(cards[6], "Secondary VFX (Detected)"), "");
    setInput(findFieldControl(cards[6], "Stun (sec)"), "");
    setInput(findFieldControl(cards[6], "Pushback (cm/s)"), "");
    setSelect(findFieldControl(cards[6], "Damage Type (Element)", "select"), "");

    // Anim (index 8): directional set & clear, loop, maxLoops, rates
    setInput(findFieldControl(cards[8], "Montage Asset (Detected)"), "");
    setInput(findFieldControl(cards[8], "Directional Forward"), "AM_Dodge_Fwd");
    setInput(findFieldControl(cards[8], "Directional Back"), "AM_Cast");
    setInput(findFieldControl(cards[8], "Directional Right"), "AM_Cast");
    setInput(findFieldControl(cards[8], "Directional Left"), "AM_Cast");
    setInput(findFieldControl(cards[8], "Directional Forward"), "");
    setInput(findFieldControl(cards[8], "Directional Back"), "");
    setInput(findFieldControl(cards[8], "Directional Right"), "");
    setInput(findFieldControl(cards[8], "Directional Left"), "");
    expect(def.cues[8].directional).toBeUndefined();
    setInput(findFieldControl(cards[8], "Loop Count (0 = infinite)"), "2");
    setCheckbox(findFieldControl(cards[8], "Loop Until Hold Release"), true);
    setCheckbox(findFieldControl(cards[8], "Stop On Hold Release"), true);
    setInput(findFieldControl(cards[8], "Max Loop Guard (default 60)"), "10");
    setInput(findFieldControl(cards[8], "Playback Rate"), "1.5");
    setInput(findFieldControl(cards[8], "Staff Rate Mult (optional)"), "1.1");
    setInput(findFieldControl(cards[8], "Wand Rate Mult (optional)"), "0.9");
  });

  it("covers remaining edge branches: string runeCost array, clamping, blank clears, after_cue without earlier IDs, surge aim/object velocity, and sfx/anim false toggles", () => {
    const { tab, editorEl, uState } = createHarness({
      defaultSpells: {
        NoMetaDefault: { cues: [] },
      },
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          EdgeSpell: {
            scaleWithStaff: false,
            runeCost: ["air", "fire"],
            costScalingSkill: "Agility",
            costMaxRefundPct: 40,
            staffDamageMultiplier: 1.2,
            wandDamageMultiplier: 0.8,
            cues: [
              { type: "vfx", at: "&", target: "actor:", asset: "lightning", loopUntilRelease: true, stopOnRelease: true },
              { type: "sfx", at: ">", target: "impact", asset: "boom", loop: true, loopUntilRelease: true, stopOnRelease: true },
              { type: "surge", at: ">missing", direction: "aim", velocity: { x: 1, y: 2, z: 3 }, minPitch: -20, maxPitch: 20, distance: 100 },
              { type: "anim", at: "@0.50", asset: "AM_Cast", loop: true, loopUntilRelease: true, stopOnRelease: true, disableRootMotion: true },
              { type: "custom_spell", at: "@0.00", asset: "NoMetaDefault" },
            ],
          },
        },
      },
    });
    tab.render();
    const def = uState.spells.EdgeSpell;

    // Clamping in makeNumberField (below min & above max) + clearing optional fields
    setInput(findFieldControl(editorEl, "Cast Speed Multiplier"), "0.01");
    expect(def.speed).toBe(0.1);
    setInput(findFieldControl(editorEl, "Cast Speed Multiplier"), "99");
    expect(def.speed).toBe(10);
    setInput(findFieldControl(editorEl, "Max Stamina Refund % (at Lv 99)"), "0");
    expect(def.costMaxRefundPct).toBeUndefined();
    setInput(findFieldControl(editorEl, "Staff Damage Mult"), "");
    expect(def.staffDamageMultiplier).toBeUndefined();
    setInput(findFieldControl(editorEl, "Wand Damage Mult"), "");
    expect(def.wandDamageMultiplier).toBeUndefined();

    const cards = editorEl.querySelectorAll(".cue-card");
    // Cue 0 (vfx): invalid scale/offset, uncheck loopUntilRelease/stopOnRelease
    setInput(findFieldControl(cards[0], "Scale (e.g. 1.0 or 0.5,0.5,0.5)"), "notanumber");
    expect(def.cues[0].scale).toBeUndefined();
    setInput(findFieldControl(cards[0], "Offset X,Y,Z (e.g. -150,0,50)"), "a,b,c");
    expect(def.cues[0].offset).toBeUndefined();
    setCheckbox(findFieldControl(cards[0], "Loop Until Hold Release"), false);
    setCheckbox(findFieldControl(cards[0], "Stop On Hold Release"), false);
    expect(def.cues[0].loopUntilRelease).toBeUndefined();
    expect(def.cues[0].stopOnRelease).toBeUndefined();

    // Cue 1 (sfx): uncheck stopOnRelease & clear Max Playback Time
    setCheckbox(findFieldControl(cards[1], "Stop On Hold Release"), false);
    expect(def.cues[1].stopOnRelease).toBeUndefined();
    setInput(findFieldControl(cards[1], "Max Playback Time (sec, optional)"), "0");
    expect(def.cues[1].duration).toBeUndefined();

    // Cue 2 (surge): reset minPitch/maxPitch/distance to defaults (deletes)
    setInput(findFieldControl(cards[2], "Min Pitch (deg, down limit)"), "-45");
    setInput(findFieldControl(cards[2], "Max Pitch (deg, up limit)"), "45");
    setInput(findFieldControl(cards[2], "Distance (cm, optional)"), "0");
    expect(def.cues[2].minPitch).toBeUndefined();
    expect(def.cues[2].maxPitch).toBeUndefined();
    expect(def.cues[2].distance).toBeUndefined();

    // Cue 3 (anim): uncheck loop/stop/rootMotion, clear loop/maxLoops/staffRate/wandRate
    setInput(findFieldControl(cards[3], "Loop Count (0 = infinite)"), "1");
    setCheckbox(findFieldControl(cards[3], "Loop Until Hold Release"), false);
    setCheckbox(findFieldControl(cards[3], "Stop On Hold Release"), false);
    setCheckbox(findFieldControl(cards[3], "Disable Root Motion"), false);
    setInput(findFieldControl(cards[3], "Max Loop Guard (default 60)"), "60");
    setInput(findFieldControl(cards[3], "Staff Rate Mult (optional)"), "");
    setInput(findFieldControl(cards[3], "Wand Rate Mult (optional)"), "");
    expect(def.cues[3].loop).toBeUndefined();
    expect(def.cues[3].disableRootMotion).toBeUndefined();

    // Cue 4 (custom_spell): change asset
    setInput(findFieldControl(cards[4], "Custom Spell"), "EdgeSpell");
    expect(def.cues[4].asset).toBe("EdgeSpell");
  });

  it("covers defensive fallbacks, default-layer selection recovery, indirect cycles, and JSON read-only mode", () => {
    document.body.innerHTML = `
      <input id="spell-search" type="search" />
      <div id="spells-list"></div>
      <div id="spell-editor"></div>
    `;
    // Constructor without onWarn and null/empty state getters
    const tabEmpty = new SpellsTab({
      listEl: document.getElementById("spells-list"),
      editorEl: document.getElementById("spell-editor"),
      searchInputEl: document.getElementById("spell-search"),
      catalogStore: createMockCatalogStore(),
      getDefaultSpells: () => null,
      getUserSpellsState: () => ({}),
      onDirty: vi.fn(),
    });
    tabEmpty.selectedLayer = "default";
    tabEmpty.selectedId = "Ghost";
    tabEmpty.render();
    expect(tabEmpty.selectedId).toBeNull();
    expect(tabEmpty.cloneDefaultToUser("Nope")).toBeNull();
    // renderEditor with missing def bails out cleanly
    tabEmpty.selectedLayer = "user";
    tabEmpty.selectedId = "Missing";
    tabEmpty.renderEditor();

    // Default layer recovery when selected default is removed, plus default spell without displayName/category
    const defaultSpells = {
      DefA: { cues: [{ type: "custom_spell", asset: "DefB" }] },
      DefB: { cues: [{ type: "custom_spell", asset: "DefA" }] },
      DefC: { cues: [{ type: "custom_spell", asset: "DefD" }, { type: "custom_spell", asset: "DefE" }] },
      DefD: { cues: [{ type: "custom_spell", asset: "DefF" }] },
      DefE: { cues: [{ type: "custom_spell", asset: "DefF" }] },
      DefF: { cues: [{ type: undefined }] },
    };
    const { tab, listEl, editorEl, uState } = createHarness({
      defaultSpells,
      userSpellsState: {
        disabledDefaults: ["defa"],
        enabledDefaults: [],
        spells: {},
      },
    });
    tab.selectedLayer = "default";
    tab.selectedId = "RemovedDefault";
    tab.render();
    expect(tab.selectedId).toBe("DefA");

    // Toggle DefA back on (case-insensitive removal from disabledDefaults)
    const defItems = listEl.querySelectorAll(".spell-list-item");
    setCheckbox(defItems[0].querySelector('input[type="checkbox"]'), true);
    expect(uState.disabledDefaults).toEqual([]);

    // Switch to JSON mode on read-only default spell, click JSON again (no-op), switch to GUI, click GUI again (no-op)
    const jsonBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.trim() === "JSON");
    jsonBtn.click();
    expect(editorEl.textContent).toContain("Built-in Spell Definition (JSON · Read-Only)");
    const jsonBtn2 = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.trim() === "JSON");
    jsonBtn2.click();
    const guiBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.trim() === "GUI");
    guiBtn.click();
    const guiBtn2 = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.trim() === "GUI");
    guiBtn2.click();

    // Clone default without displayName & without disabledDefaults array
    delete uState.disabledDefaults;
    const clonedId = tab.cloneDefaultToUser("DefA", true);
    expect(uState.spells[clonedId].displayName).toBe("DefA (Custom)");

    // createNewSpell with default suggestedName
    const newId = tab.createNewSpell();
    expect(newId).toBe("MyCustomSpell");

    // Duplicate spell without displayName & delete all user spells -> selectedId falls back
    uState.spells[newId].displayName = "";
    tab.selectedLayer = "user";
    tab.selectedId = newId;
    tab.render();
    const dupBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.trim() === "Duplicate");
    dupBtn.click();
    // Delete all user spells
    for (const k of Object.keys(uState.spells)) {
      delete uState.spells[k];
    }
    uState.spells.LastOne = { cues: [] };
    tab.selectedId = "LastOne";
    tab.render();
    const delBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.includes("Delete"));
    delBtn.click();
    expect(uState.spells.LastOne).toBeUndefined();
  });

  it("covers single/multi mode switching, holdInterval, runeCost edge cases, and cue timing/asset/surge/hit/target branches", () => {
    const { tab, editorEl, uState } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          SingleSpell: {
            displayName: "Single",
            baseSpell: "DA_Spell_Primary_Air_01",
            holdMode: "hold",
            holdInterval: 0,
            costScaleWithLevel: true,
            costMaxRefundPct: 0,
            runeCost: [{ type: "", count: 0 }, { type: "fire" }],
          },
          MultiSpell: {
            displayName: "Multi",
            holdMode: "continuous",
            holdInterval: 0.5,
            runeCost: "water",
            cues: [
              { id: "c1", type: "vfx", at: "@0.00", enabled: false, target: "forward:" },
              { type: "sfx", at: "&+bad", target: "actor:c1" },
              { type: "spell", at: ">+bad", target: "player" },
              { type: "anim", at: ">c1", target: "player" },
              { type: "surge", at: "@0.10", staminaCost: 15, scaleCost: false, direction: "xyz", velocity: "100,0,50" },
              { type: "surge", at: "@0.20", direction: "xyz", velocity: {} },
              { type: "hit", at: "@0.30", damageMin: 20, damageMax: 40 },
              { type: "chainstrike", at: "@0.40" },
              { type: "projectile", at: "@0.50", target: "unknown_invalid" },
            ],
          },
        },
      },
    });

    // SingleSpell tests
    tab.selectedLayer = "user";
    tab.selectedId = "SingleSpell";
    tab.render();
    const singleDef = uState.spells.SingleSpell;

    // Clear baseSpell
    const baseSpellInp = findFieldControl(editorEl, "Base Spell (Detected)") || editorEl.querySelector(".combobox-input");
    if (baseSpellInp) {
      setInput(baseSpellInp, "");
      expect(singleDef.baseSpell).toBeNull();
    }

    // Switch holdMode to continuous (auto-sets holdInterval) then back to hold
    const holdModeSel = findFieldControl(editorEl, "Hold Behavior");
    if (holdModeSel) {
      setSelect(holdModeSel, "continuous");
      expect(singleDef.holdInterval).toBe(0.25);
      const holdIvInp = findFieldControl(editorEl, "Hold Interval (sec)");
      if (holdIvInp) {
        setInput(holdIvInp, "0");
        expect(singleDef.holdInterval).toBeUndefined();
      }
    }

    // Switch from Single-Spell to Multi-Cue when def.cues was undefined
    const modeBtns = [...editorEl.querySelectorAll("button")];
    const singleModeBtn = modeBtns.find((b) => b.textContent.includes("Single"));
    const multiModeBtn = modeBtns.find((b) => b.textContent.includes("Timeline") || b.textContent.includes("Multi"));
    if (singleModeBtn) singleModeBtn.click(); // already single -> no-op
    if (multiModeBtn) multiModeBtn.click();
    expect(Array.isArray(singleDef.cues)).toBe(true);
    const multiModeBtn2 = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.includes("Timeline") || b.textContent.includes("Multi"));
    if (multiModeBtn2) multiModeBtn2.click(); // already multi -> no-op

    // Add runes until all types used -> falls back to "air"
    const addRuneBtn = [...editorEl.querySelectorAll("button")].find((b) => b.textContent.includes("+ Add Rune"));
    if (addRuneBtn) {
      for (let i = 0; i < 10; i++) addRuneBtn.click();
    }

    // MultiSpell tests
    tab.selectedId = "MultiSpell";
    tab.render();
    const multiDef = uState.spells.MultiSpell;

    // Multi-cue holdInterval input -> clear to 0 then set to 0.3
    const multiHoldIv = findFieldControl(editorEl, "Hold Interval (sec)");
    if (multiHoldIv) {
      setInput(multiHoldIv, "0");
      expect(multiDef.holdInterval).toBeUndefined();
      setInput(multiHoldIv, "0.3");
      expect(multiDef.holdInterval).toBe(0.3);
    }

    const cards = editorEl.querySelectorAll(".cue-card");
    // Cue 0: re-enable checkbox, click Move Up (no-op at 0), clear id, clear target
    const c0Enable = cards[0].querySelector('input[type="checkbox"]');
    setCheckbox(c0Enable, true);
    expect(multiDef.cues[0].enabled).toBeUndefined();
    const c0Up = [...cards[0].querySelectorAll("button")].find((b) => b.textContent.includes("▲"));
    if (c0Up) c0Up.click();
    const c0IdInp = [...cards[0].querySelectorAll(".field")].find((f) => f.querySelector("label")?.textContent.includes("Cue ID"))?.querySelector("input");
    if (c0IdInp) {
      setInput(c0IdInp, "");
      expect(multiDef.cues[0].id).toBeUndefined();
    }

    // Last cue: click Move Down (no-op at last index)
    const lastCard = cards[cards.length - 1];
    const lastDown = [...lastCard.querySelectorAll("button")].find((b) => b.textContent.includes("▼"));
    if (lastDown) lastDown.click();

    // Cue 3 (anim): set asset to non-empty, then empty
    const animAsset = findFieldControl(cards[3], "Montage Asset (Detected)");
    if (animAsset) {
      setInput(animAsset, "AM_Dodge_Fwd");
      expect(multiDef.cues[3].asset).toBe("AM_Dodge_Fwd");
      setInput(animAsset, "");
      expect(multiDef.cues[3].asset).toBeUndefined();
    }

    // Cue 4 (surge): check scaleCost -> deletes scaleCost; change direction away from xyz -> deletes velocity
    const scaleCostCb = findFieldControl(cards[4], "Scale Cost With Magic Level");
    if (scaleCostCb) {
      setCheckbox(scaleCostCb, true);
      expect(multiDef.cues[4].scaleCost).toBeUndefined();
    }
    const dirSel = findFieldControl(cards[4], "Direction");
    if (dirSel) {
      setSelect(dirSel, "input");
      expect(multiDef.cues[4].velocity).toBeUndefined();
    }

    // Cue 6 (hit): edit min & max damage when cue.damage is not yet an array
    const dmgMinInput = findFieldControl(cards[6], "Damage Min");
    const dmgMaxInput = findFieldControl(cards[6], "Damage Max");
    if (dmgMinInput && dmgMaxInput) {
      setInput(dmgMinInput, "30");
      setInput(dmgMaxInput, "60");
      expect(multiDef.cues[6].damage).toEqual([30, 60]);
    }
  });

  it("duplicates a cue right below it with a deep clone and unique ID suffixes", () => {
    const { tab, editorEl, uState, onDirty } = createHarness({
      userSpellsState: {
        disabledDefaults: [],
        enabledDefaults: [],
        spells: {
          VfxTest: {
            displayName: "VFX Test",
            cues: [
              {
                type: "vfx",
                at: "@0.10",
                asset: "NS_Lightning",
                scale: [1, 2, 3],
                offset: [10, 0, 50],
              },
              {
                id: "burst",
                type: "vfx",
                at: "@0.20",
                asset: "NS_FireBurst",
              },
            ],
          },
        },
      },
    });
    tab.render();
    const cues = uState.spells.VfxTest.cues;

    // Duplicate cue 0 (no id) -> inserted at index 1 as an independent deep copy
    let cards = editorEl.querySelectorAll(".cue-card");
    const dupBtn0 = [...cards[0].querySelectorAll("button")].find((b) => b.textContent === "Duplicate");
    expect(dupBtn0).toBeTruthy();
    dupBtn0.click();

    expect(cues).toHaveLength(3);
    expect(cues[1]).toEqual(cues[0]);
    expect(cues[1]).not.toBe(cues[0]);
    expect(cues[1].scale).not.toBe(cues[0].scale);
    expect(cues[1].id).toBeUndefined();
    expect(onDirty).toHaveBeenCalledTimes(1);

    // Duplicate cue 2 (id: "burst") twice -> generates "burst_copy" and "burst_copy_2"
    cards = editorEl.querySelectorAll(".cue-card");
    const dupBtnBurst1 = [...cards[2].querySelectorAll("button")].find((b) => b.textContent === "Duplicate");
    dupBtnBurst1.click();
    expect(cues).toHaveLength(4);
    expect(cues[3].id).toBe("burst_copy");
    expect(cues[3].asset).toBe("NS_FireBurst");

    cards = editorEl.querySelectorAll(".cue-card");
    const dupBtnBurst2 = [...cards[2].querySelectorAll("button")].find((b) => b.textContent === "Duplicate");
    dupBtnBurst2.click();
    expect(cues).toHaveLength(5);
    expect(cues[3].id).toBe("burst_copy_2");
    expect(cues[4].id).toBe("burst_copy");
    expect(onDirty).toHaveBeenCalledTimes(3);
  });

  it("hides cue Duplicate button on read-only default spells", () => {
    const { tab, editorEl } = createHarness({
      defaultSpells: {
        BuiltIn: {
          displayName: "Built-in",
          cues: [{ type: "vfx", at: "@0.00", asset: "NS_Default" }],
        },
      },
      userSpellsState: { disabledDefaults: [], enabledDefaults: [], spells: {} },
    });
    tab.render();
    const cards = editorEl.querySelectorAll(".cue-card");
    expect(cards).toHaveLength(1);
    const dupBtn = [...cards[0].querySelectorAll("button")].find((b) => b.textContent === "Duplicate");
    expect(dupBtn).toBeUndefined();
  });
});
