// @vitest-environment happy-dom
import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  getBuiltInPresets,
  previewQuickCastPreset,
  QuickCastPresetsModal,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/qc_presets_modal.js";

function createModalFixture(overrides = {}) {
  document.body.innerHTML = `
    <div id="modal" class="hidden">
      <div class="modal-dialog">
        <div id="title"></div>
        <button id="close-btn" type="button">×</button>
        <div id="body"></div>
        <div id="footer"></div>
      </div>
    </div>
  `;

  const modalEl = document.getElementById("modal");
  const titleEl = document.getElementById("title");
  const bodyEl = document.getElementById("body");
  const footerEl = document.getElementById("footer");
  const closeBtn = document.getElementById("close-btn");

  const state = overrides.state || {
    overrideDefaults: false,
    disableAllDefaults: false,
    disabledDefaults: [],
    bindings: [
      { enabled: true, modifier: "BLOCK", keys: ["1"], target: "CustomSpell1" },
    ],
    defaultBindings: [
      { id: "def_1", enabled: true, modifier: "BLOCK", keys: ["1", "GP_X"], target: "WaterfallTsunami" },
      { id: "def_2", enabled: false, modifier: "BLOCK", keys: ["2"], target: "DisabledDef" },
    ],
  };

  let userPresets = overrides.userPresets || [
    {
      id: "user.1",
      name: "My Saved Preset",
      description: "Bossing keys",
      bindings: [
        {
          enabled: true,
          modifier: "BLOCK",
          controllerModifier: "GP_LT",
          keys: ["1", "GP_X"],
          target: "AirBlast",
          upgrades: [{ target: "StormOfArmadyl", requiredMagicLevel: 77 }],
        },
      ],
    },
  ];

  const onSaveUserPresets = vi.fn((next) => {
    userPresets = next;
  });
  const onApplyPreset = vi.fn();

  const modal = new QuickCastPresetsModal({
    modalEl,
    titleEl,
    bodyEl,
    footerEl,
    closeBtn,
    getState: () => state,
    getUserPresets: () => userPresets,
    onSaveUserPresets,
    onApplyPreset,
  });

  return {
    modal,
    modalEl,
    titleEl,
    bodyEl,
    footerEl,
    closeBtn,
    state,
    getUserPresets: () => userPresets,
    onSaveUserPresets,
    onApplyPreset,
  };
}

describe("getBuiltInPresets", () => {
  it("returns built-in presets with fallback mod defaults when empty", () => {
    const presets = getBuiltInPresets([]);
    expect(presets).toHaveLength(4);
    expect(presets[0].id).toBe("builtin.mod_defaults_full");
    expect(presets[0].bindings.length).toBeGreaterThan(0);
  });

  it("cleans provided defaultBindings including controllerModifier and upgrades", () => {
    const presets = getBuiltInPresets([
      {
        enabled: true,
        modifier: "rmb",
        controllerModifier: "special",
        keys: "1, GP_X",
        target: "  AirBlast  ",
        upgrades: [
          { target: "StormOfArmadyl", requiredMagicLevel: 77, skill: "magic" },
          { target: "  " },
        ],
      },
    ]);
    expect(presets[0].bindings).toEqual([
      {
        enabled: true,
        modifier: "BLOCK",
        controllerModifier: "SECONDARY",
        keys: ["1", "GP_X"],
        target: "AirBlast",
        upgrades: [{ target: "StormOfArmadyl", requiredMagicLevel: 77, skill: "magic" }],
      },
    ]);
  });
});

describe("previewQuickCastPreset", () => {
  it("computes merge conflicts against defaults and existing custom bindings", () => {
    const currentQc = {
      overrideDefaults: false,
      disableAllDefaults: false,
      disabledDefaults: ["def_off"],
      defaultBindings: [
        { id: "def_1", enabled: true, modifier: "BLOCK", keys: ["1"], target: "DefaultSpell" },
        { id: "def_off", enabled: true, modifier: "BLOCK", keys: ["2"], target: "DisabledById" },
        { id: "def_disabled", enabled: false, modifier: "BLOCK", keys: ["3"], target: "DisabledFlag" },
      ],
      bindings: [
        { enabled: true, modifier: "RUN", keys: ["GP_X"], target: "ExistingCustom" },
      ],
    };

    const incoming = [
      { enabled: true, modifier: "BLOCK", keys: ["1"], target: "Incoming1" },
      { enabled: true, modifier: "RUN", keys: ["GP_X", "GP_X"], target: "" },
      { enabled: false, modifier: "BLOCK", keys: ["1"], target: "DisabledIncoming" },
    ];

    const preview = previewQuickCastPreset(currentQc, incoming, { mode: "merge" });
    expect(preview.mode).toBe("merge");
    expect(preview.incomingCount).toBe(3);
    expect(preview.existingCount).toBe(1);
    expect(preview.replacedCount).toBe(0);
    expect(preview.resultingCount).toBe(4);
    expect(preview.conflictCount).toBe(2);
    expect(preview.defaultConflictCount).toBe(1);
    expect(preview.incomingPreview[0].conflicts).toEqual(["BLOCK + 1"]);
    expect(preview.incomingPreview[1].conflicts).toEqual(["RUN + GP_X"]);
  });

  it("computes replace mode and disableAllDefaults override", () => {
    const currentQc = {
      defaultBindings: [{ id: "d1", enabled: true, modifier: "BLOCK", keys: ["1"], target: "Def" }],
      bindings: [{ enabled: true, modifier: "BLOCK", keys: ["1"], target: "Old" }],
    };
    const incoming = [{ enabled: true, modifier: "BLOCK", keys: ["1"], target: "New" }];

    const preview = previewQuickCastPreset(currentQc, incoming, {
      mode: "replace",
      disableAllDefaults: true,
    });
    expect(preview.replacedCount).toBe(1);
    expect(preview.resultingCount).toBe(1);
    expect(preview.conflictCount).toBe(0);
    expect(preview.defaultConflictCount).toBe(0);
  });
});

describe("QuickCastPresetsModal", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("opens, renders load view with user and built-in presets, closes via button and backdrop click", () => {
    const { modal, modalEl, titleEl, bodyEl, closeBtn } = createModalFixture();
    modal.open("load");

    expect(modalEl.classList.contains("hidden")).toBe(false);
    expect(titleEl.textContent).toBe("Quick-Cast Hotkey Presets");
    expect(bodyEl.textContent).toContain("My Saved Preset");
    expect(bodyEl.textContent).toContain("Mod Defaults (Full Set)");

    // Close via backdrop click
    modalEl.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    expect(modalEl.classList.contains("hidden")).toBe(true);

    // Reopen and close via closeBtn
    modal.open("load");
    closeBtn.click();
    expect(modalEl.classList.contains("hidden")).toBe(true);
  });

  it("handles preset selection, merge/replace mode, disableDefaults toggle, conflict box, apply, and delete user preset", () => {
    const { modal, modalEl, bodyEl, footerEl, onApplyPreset, onSaveUserPresets } = createModalFixture();
    modal.open("load");

    // Conflict box should be rendered for user.1 (BLOCK + 1 conflicts with existing + default)
    expect(bodyEl.querySelector(".qc-conflict-banner")).not.toBeNull();
    expect(bodyEl.textContent).toContain("Disable all mod defaults on apply");

    // Switch mode to replace
    const modeSel = bodyEl.querySelector(".qc-preset-controls select");
    modeSel.value = "replace";
    modeSel.dispatchEvent(new Event("change"));
    expect(modal.loadMode).toBe("replace");
    expect(footerEl.textContent).toContain("Replace Custom Bindings");

    // Toggle disableDefaultsOnApply checkbox
    const disableDefChk = bodyEl.querySelector('.qc-preset-controls input[type="checkbox"]');
    disableDefChk.checked = true;
    disableDefChk.dispatchEvent(new Event("change"));
    expect(modal.disableDefaultsOnApply).toBe(true);

    // Apply preset
    const applyBtn = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent.includes("Replace Custom Bindings")
    );
    applyBtn.click();
    expect(onApplyPreset).toHaveBeenCalledTimes(1);
    expect(onApplyPreset.mock.calls[0][0]).toMatchObject({
      mode: "replace",
      disableAllDefaults: true,
    });
    expect(modalEl.classList.contains("hidden")).toBe(true);

    // Reopen, select a built-in preset, then delete user preset
    modal.open("load");
    const cards = Array.from(bodyEl.querySelectorAll(".qc-preset-card"));
    cards[1].click();
    expect(modal.selectedPresetId).toBe("builtin.mod_defaults_full");

    const delBtn = bodyEl.querySelector(".qc-preset-card button.btn-danger");
    delBtn.click();
    expect(onSaveUserPresets).toHaveBeenCalledTimes(1);
    expect(bodyEl.textContent).toContain("No saved presets yet");
  });

  it("switches to Save view, previews bindings with/without defaults, warns on overwrite, and saves new & overwritten presets", () => {
    const { modal, bodyEl, footerEl, onSaveUserPresets } = createModalFixture();
    modal.open("load");

    // Click "Save Current as Preset" tab
    const saveTabBtn = Array.from(bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Save Current as Preset")
    );
    saveTabBtn.click();
    expect(modal.activeView).toBe("save");

    const nameInp = bodyEl.querySelector("#qc-preset-name-input");
    const descInp = bodyEl.querySelector("#qc-preset-desc-input");
    const saveBtn = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent.includes("Save Preset")
    );
    expect(saveBtn.disabled).toBe(true);

    // Type existing preset name -> overwrite warning appears
    nameInp.value = "my saved preset";
    nameInp.dispatchEvent(new Event("input"));
    const warn = bodyEl.querySelector(".qc-preset-overwrite-warn");
    expect(warn.classList.contains("hidden")).toBe(false);
    expect(saveBtn.textContent).toBe("Overwrite Preset");
    expect(saveBtn.disabled).toBe(false);

    // Include mod defaults checkbox
    const includeDefChk = bodyEl.querySelector('.qc-preset-save-form input[type="checkbox"]');
    includeDefChk.checked = true;
    includeDefChk.dispatchEvent(new Event("change"));
    expect(modal.saveIncludeDefaults).toBe(true);
    expect(bodyEl.textContent).toContain("2 bindings will be saved");

    // Re-enter name & description and save (overwrites user.1)
    const nameInp2 = bodyEl.querySelector("#qc-preset-name-input");
    const descInp2 = bodyEl.querySelector("#qc-preset-desc-input");
    nameInp2.value = "My Saved Preset";
    nameInp2.dispatchEvent(new Event("input"));
    descInp2.value = "Updated description";
    descInp2.dispatchEvent(new Event("input"));

    const overwriteBtn = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent.includes("Overwrite Preset")
    );
    overwriteBtn.click();
    expect(onSaveUserPresets).toHaveBeenCalledTimes(1);
    expect(modal.activeView).toBe("load");

    // Switch back to save view and save a brand new preset
    const saveTabBtn2 = Array.from(bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Save Current as Preset")
    );
    saveTabBtn2.click();
    const nameInp3 = bodyEl.querySelector("#qc-preset-name-input");
    nameInp3.value = "Brand New Preset";
    nameInp3.dispatchEvent(new Event("input"));
    const saveBtn3 = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent === "Save Preset"
    );
    saveBtn3.click();
    expect(onSaveUserPresets).toHaveBeenCalledTimes(2);
    expect(modal.activeView).toBe("load");

    // Cancel button in Save view closes modal
    const saveTabBtn3 = Array.from(bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Save Current as Preset")
    );
    saveTabBtn3.click();
    const cancelBtn = Array.from(footerEl.querySelectorAll("button")).find((b) => b.textContent === "Cancel");
    cancelBtn.click();
    expect(modal.modalEl.classList.contains("hidden")).toBe(true);
  });

  it("handles empty bindings to save in Save view", () => {
    const { modal, bodyEl, footerEl } = createModalFixture({
      state: {
        overrideDefaults: false,
        disableAllDefaults: true,
        disabledDefaults: [],
        bindings: [],
        defaultBindings: [],
      },
      userPresets: [],
    });
    modal.open("save");

    expect(bodyEl.textContent).toContain("No bindings selected to save");
    const nameInp = bodyEl.querySelector("#qc-preset-name-input");
    nameInp.value = "Empty";
    nameInp.dispatchEvent(new Event("input"));
    const saveBtn = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent === "Save Preset"
    );
    expect(saveBtn.disabled).toBe(true);
  });

  it("covers branch edge cases in getBuiltInPresets, previewQuickCastPreset, and QuickCastPresetsModal", () => {
    // getBuiltInPresets with undefined and edge-case bindings
    const builtInsDefault = getBuiltInPresets();
    expect(builtInsDefault).toHaveLength(4);

    const builtInsEdge = getBuiltInPresets([
      {
        enabled: false,
        controllerModifier: "   ",
        keys: [],
        upgrades: [{ target: "   " }],
      },
      {
        enabled: true,
        modifier: "RUN",
        keys: ["1"],
        target: "SpellA",
        upgrades: [{ target: "SpellB", requiredMagicLevel: 0, skill: "  " }],
      },
    ]);
    expect(builtInsEdge[0].bindings[0]).toEqual({
      enabled: false,
      modifier: "BLOCK",
      keys: [],
      target: "",
    });
    expect(builtInsEdge[0].bindings[1].upgrades).toEqual([{ target: "SpellB" }]);

    // previewQuickCastPreset with null/missing inputs, overrideDefaults, multi-chord conflicts, and empty keys
    const emptyPreview = previewQuickCastPreset(null, null);
    expect(emptyPreview.incomingCount).toBe(0);
    expect(emptyPreview.conflictCount).toBe(0);

    const multiConflictPreview = previewQuickCastPreset(
      {
        overrideDefaults: true,
        defaultBindings: [null, { id: "d1", enabled: true, modifier: "BLOCK", keys: ["1"], target: "Def" }],
        bindings: [
          null,
          { enabled: true, keys: ["1", "2"], target: "ExistingMulti" },
        ],
      },
      [
        { enabled: true, keys: [], target: "NoKeys" },
        { enabled: true, controllerModifier: "GP_R3", keys: ["1", "2", "GP_X"], target: "IncomingMulti" },
      ],
      { mode: "merge" }
    );
    // overrideDefaults=true skips defaults, so defaultConflictCount is 0, but 2 chords conflict with ExistingMulti
    expect(multiConflictPreview.defaultConflictCount).toBe(0);
    expect(multiConflictPreview.conflictCount).toBe(2);
    expect(multiConflictPreview.incomingPreview[1].conflicts).toEqual(["BLOCK + 1", "BLOCK + 2"]);
  });

  it("covers load/save tab switching, deleting selected preset, null selected preset, cancel in load view, and singular counts", () => {
    const { modal, modalEl, bodyEl, footerEl, onSaveUserPresets } = createModalFixture({
      state: {
        overrideDefaults: false,
        disableAllDefaults: false,
        disabledDefaults: ["def_disabled_id"],
        bindings: [
          null,
          { enabled: true, controllerModifier: "GP_R3", keys: ["GP_X"], target: "CtrlOnly" },
        ],
        defaultBindings: [
          { id: "def_disabled_id", enabled: true, modifier: "BLOCK", keys: ["9"], target: "SkippedDef" },
        ],
      },
      userPresets: [
        {
          id: "user.no_desc",
          name: "Minimal Preset",
          bindings: [
            {
              enabled: true,
              keys: ["GP_X"],
              target: "",
              upgrades: [{ target: "UpNoLv" }, { target: "" }],
            },
          ],
        },
      ],
    });

    // Open with default argument ("load")
    modal.open();
    expect(modal.activeView).toBe("load");
    expect(bodyEl.textContent).toContain("(unnamed)");
    expect(bodyEl.textContent).toContain("UpNoLv");

    // Click inside modal dialog (not backdrop) -> stays open
    bodyEl.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    expect(modalEl.classList.contains("hidden")).toBe(false);

    // Click Cancel in load view -> closes modal
    const cancelLoadBtn = Array.from(footerEl.querySelectorAll("button")).find((b) => b.textContent === "Cancel");
    cancelLoadBtn.click();
    expect(modalEl.classList.contains("hidden")).toBe(true);

    // Reopen when selectedPresetId is still valid
    modal.open("load");
    expect(modal.selectedPresetId).toBe("user.no_desc");

    // Delete the CURRENTLY SELECTED user preset -> selectedPresetId resets to null
    const delBtn = bodyEl.querySelector(".qc-preset-card button.btn-danger");
    delBtn.click();
    expect(onSaveUserPresets).toHaveBeenCalledTimes(1);
    expect(modal.selectedPresetId).toBeNull();

    // Switch to Save view, then click Load Preset tab back to Load view
    const saveTabBtn = Array.from(bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Save Current as Preset")
    );
    saveTabBtn.click();
    expect(modal.activeView).toBe("save");
    expect(bodyEl.textContent).toContain("1 binding will be saved");
    expect(bodyEl.textContent).toContain("Ctrl: GP_R3");

    // Toggle include defaults in save view (def_disabled_id is skipped, null is skipped)
    const incChk = bodyEl.querySelector('.qc-preset-save-form input[type="checkbox"]');
    incChk.checked = true;
    incChk.dispatchEvent(new Event("change"));
    expect(bodyEl.textContent).toContain("1 binding will be saved");

    // Click Load Preset tab
    const loadTabBtn = Array.from(bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Load Preset")
    );
    loadTabBtn.click();
    expect(modal.activeView).toBe("load");

    // Render load view when _getSelectedPreset returns null
    vi.spyOn(modal, "_getSelectedPreset").mockReturnValue(null);
    modal.render();
    expect(bodyEl.textContent).toContain("Select a preset to preview its bindings.");
    const applyBtn = Array.from(footerEl.querySelectorAll("button")).find((b) =>
      b.textContent.includes("Merge into Custom Bindings")
    );
    expect(applyBtn.disabled).toBe(true);
  });

  it("covers single conflict singular text, empty preset bindings, null getUserPresets, and overwrite with missing bindings", () => {
    // 1) Singular conflict (1 conflict, 0 default conflicts), empty existing bindings in merge mode, and preset with missing modifier + controllerModifier
    const f1 = createModalFixture({
      state: {
        overrideDefaults: true,
        disableAllDefaults: false,
        bindings: [{ enabled: true, modifier: "BLOCK", keys: ["1"], target: "ExistingOne" }],
        defaultBindings: [],
      },
      userPresets: [
        {
          id: "user.one_conflict",
          name: "One Conflict",
          bindings: [
            { enabled: true, controllerModifier: "GP_R3", keys: ["1"], target: "IncomingOne" },
          ],
        },
        {
          id: "user.empty_bindings",
          name: "Empty Preset",
          // no bindings property -> tests (p.bindings || []).length and applyBtn.disabled
        },
      ],
    });
    f1.modal.open("load");
    expect(f1.bodyEl.textContent).toContain("1 Conflict");
    expect(f1.bodyEl.textContent).not.toContain("1 Conflicts");
    expect(f1.bodyEl.textContent).not.toContain("Tip: Check");

    // Select Empty Preset -> applyBtn disabled
    const cards = Array.from(f1.bodyEl.querySelectorAll(".qc-preset-card"));
    cards[1].click();
    const applyBtn = Array.from(f1.footerEl.querySelectorAll("button")).find((b) =>
      b.textContent.includes("Merge into Custom Bindings")
    );
    expect(applyBtn.disabled).toBe(true);

    // Switch to Save view and type "Empty Preset" -> overwrite warning with (existingMatch.bindings || []).length
    const saveTabBtn = Array.from(f1.bodyEl.querySelectorAll(".qc-preset-tabs button")).find((b) =>
      b.textContent.includes("Save Current as Preset")
    );
    saveTabBtn.click();
    const nameInp = f1.bodyEl.querySelector("#qc-preset-name-input");
    nameInp.value = "Empty Preset";
    nameInp.dispatchEvent(new Event("input"));
    expect(f1.bodyEl.textContent).toContain("(0 bindings)");

    // 2) getUserPresets returning null + empty existing bindings in merge mode + missing qc arrays
    const f2 = createModalFixture({
      state: {},
    });
    f2.modal.getUserPresets = () => null;
    f2.modal.selectedPresetId = "nonexistent.id";
    f2.modal.open("load");
    expect(f2.modal._getSelectedPreset()).not.toBeNull();
    f2.modal.open("save");
    expect(f2.bodyEl.textContent).toContain("0 bindings will be saved");
  });
});
