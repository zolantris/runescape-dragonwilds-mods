import { describe, it, expect, vi, beforeEach } from "vitest";
import { ImportModal } from "../../ue4ss/Mods/ArcaneWilds/editor/src/io_modal.js";

function createModalFixture(onApplyImport = vi.fn()) {
  const modalEl = document.createElement("div");
  modalEl.className = "modal hidden";
  const titleEl = document.createElement("h2");
  const bodyEl = document.createElement("div");
  const footerEl = document.createElement("div");
  const closeBtn = document.createElement("button");
  modalEl.append(titleEl, bodyEl, footerEl, closeBtn);
  document.body.appendChild(modalEl);

  const modal = new ImportModal({
    modalEl,
    titleEl,
    bodyEl,
    footerEl,
    closeBtn,
    onApplyImport,
  });

  return { modal, modalEl, titleEl, bodyEl, footerEl, closeBtn, onApplyImport };
}

describe("ImportModal", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("sets title according to expectedKind and toggles visibility on open/close/backdrop/cancel", () => {
    const { modal, modalEl, titleEl, closeBtn, footerEl } = createModalFixture();

    modal.open("user_spells");
    expect(titleEl.textContent).toBe("Import Custom Spells JSON");
    expect(modalEl.classList.contains("hidden")).toBe(false);

    modal.open("custom_spells");
    expect(titleEl.textContent).toBe("Import Custom Spells JSON");

    modal.open("user_combos");
    expect(titleEl.textContent).toBe("Import Combo Rules JSON");

    modal.open("combo_rules");
    expect(titleEl.textContent).toBe("Import Combo Rules JSON");

    modal.open("user_quick_cast");
    expect(titleEl.textContent).toBe("Import Quick-Cast JSON");

    modal.open();
    expect(titleEl.textContent).toBe("Import Arcane Wilds JSON");

    // Clicking a child does not close
    titleEl.click();
    expect(modalEl.classList.contains("hidden")).toBe(false);

    // Clicking backdrop closes
    modalEl.click();
    expect(modalEl.classList.contains("hidden")).toBe(true);

    // Clicking closeBtn closes
    modal.open();
    closeBtn.click();
    expect(modalEl.classList.contains("hidden")).toBe(true);

    // Clicking Cancel button in footer closes
    modal.open();
    const cancelBtn = footerEl.querySelector(".btn-ghost");
    cancelBtn.click();
    expect(modalEl.classList.contains("hidden")).toBe(true);
  });

  it("shows errors for invalid JSON, unrecognized documents, detected_catalog, and migration errors", () => {
    const { modal, bodyEl } = createModalFixture();
    modal.open();

    // Invalid JSON
    modal.analyzeRawText("{ bad json");
    expect(bodyEl.querySelector(".error-box").textContent).toContain("JSON Parse Error:");
    expect(modal.confirmBtn.disabled).toBe(true);

    // Unrecognized object
    modal.analyzeRawText(JSON.stringify({ unrelated: true }));
    expect(bodyEl.querySelector(".error-box").textContent).toContain("Could not recognize");
    expect(modal.confirmBtn.disabled).toBe(true);

    // detected_catalog rejected
    modal.analyzeRawText(JSON.stringify({ schemaVersion: 1, vfx: [], sfx: [] }));
    expect(bodyEl.querySelector(".error-box").textContent).toContain("Could not recognize");

    // Migration error (newer schema version)
    modal.analyzeRawText(JSON.stringify({ schemaVersion: 99, spells: {} }));
    expect(bodyEl.querySelector(".error-box").textContent).toContain("schemaVersion 99");
    expect(modal.confirmBtn.disabled).toBe(true);
  });

  it("analyzes v0 custom_spells with migration notes and applies import with selected mode", () => {
    const onApplyImport = vi.fn();
    const { modal, modalEl, bodyEl } = createModalFixture(onApplyImport);
    modal.open("custom_spells");

    // Clicking confirm before valid parse is a no-op
    modal.confirmBtn.disabled = false;
    modal.confirmBtn.click();
    expect(onApplyImport).not.toHaveBeenCalled();

    const pasteArea = bodyEl.querySelector("textarea");
    // Whitespace-only input does nothing
    pasteArea.value = "   ";
    pasteArea.dispatchEvent(new Event("input"));
    expect(modal.parsedResult).toBeNull();

    // Valid v0 custom_spells JSONC
    pasteArea.value = '// comment\n{ "spells": { "S1": { "displayName": "Bolt" } } }';
    pasteArea.dispatchEvent(new Event("input"));

    expect(modal.confirmBtn.disabled).toBe(false);
    const migBox = bodyEl.querySelector(".migration-box");
    expect(migBox.textContent).toContain("custom_spells");
    expect(migBox.textContent).toContain("v0 → v1");
    expect(migBox.textContent).toContain("Custom Spells: 1");
    expect(migBox.textContent).toContain("Migrations Applied:");

    modal.mergeRadio.value = "replace";
    modal.confirmBtn.click();

    expect(onApplyImport).toHaveBeenCalledTimes(1);
    const arg = onApplyImport.mock.calls[0][0];
    expect(arg.kind).toBe("custom_spells");
    expect(arg.mode).toBe("replace");
    expect(arg.doc.schemaVersion).toBe(1);
    expect(modalEl.classList.contains("hidden")).toBe(true);
  });

  it("renders summary counts for combo_rules, user_quick_cast, user_utility_spells, and full bundle", () => {
    const { modal, bodyEl } = createModalFixture();
    modal.open();

    // combo_rules
    modal.analyzeRawText(JSON.stringify({ schemaVersion: 1, rules: [{ id: "r1" }, { id: "r2" }] }));
    expect(bodyEl.querySelector(".migration-box").textContent).toContain("Combo Rules: 2");

    // user_quick_cast
    modal.analyzeRawText(JSON.stringify({ schemaVersion: 1, bindings: [{ key: "1", spell: "S1" }] }));
    expect(bodyEl.querySelector(".migration-box").textContent).toContain("Quick-Cast Bindings: 1");

    // user_utility_spells
    modal.analyzeRawText(
      JSON.stringify({
        schemaVersion: 1,
        format: "arcane-wilds.user_utility_spells",
        speeds: { SpellA: 1.5 },
        effectSpeeds: { SpellA: 1.2, SpellB: 2.0 },
      })
    );
    expect(bodyEl.querySelector(".migration-box").textContent).toContain("Utility Spell Overrides: 2");

    // Full bundle with fileName containing HTML characters
    modal.analyzeRawText(
      JSON.stringify({
        schemaVersion: 1,
        format: "arcane-wilds.bundle",
        spells: { S1: {} },
        rules: [{ id: "r1" }],
        quickCast: { bindings: [{ key: "1" }, { key: "2" }] },
        utilitySpells: { speeds: { U1: 1.5 } },
        modConfig: { debug: true, scale: 1.2 },
      }),
      'my_<bundle>&"1".json'
    );
    const text = bodyEl.querySelector(".migration-box").textContent;
    expect(text).toContain('my_<bundle>&"1".json');
    expect(text).toContain("Custom Spells: 1");
    expect(text).toContain("Combo Rules: 1");
    expect(text).toContain("Quick-Cast Bindings: 2");
    expect(text).toContain("Utility Spell Overrides: 1");
    expect(text).toContain("Config Settings: 2");
  });

  it("handles dropzone click, dragover, dragleave, drop, and fileInput change via FileReader", async () => {
    const { modal, bodyEl } = createModalFixture();
    modal.open();

    const dropzone = bodyEl.querySelector(".dropzone");
    const fileInput = dropzone.querySelector('input[type="file"]');
    const clickSpy = vi.spyOn(fileInput, "click").mockImplementation(() => {});

    dropzone.click();
    expect(clickSpy).toHaveBeenCalled();

    // dragover / dragleave
    const dragOverEvt = new Event("dragover", { cancelable: true });
    dropzone.dispatchEvent(dragOverEvt);
    expect(dragOverEvt.defaultPrevented).toBe(true);
    expect(dropzone.classList.contains("dragover")).toBe(true);

    dropzone.dispatchEvent(new Event("dragleave"));
    expect(dropzone.classList.contains("dragover")).toBe(false);

    // drop without files is a no-op
    const emptyDrop = new Event("drop", { cancelable: true });
    dropzone.dispatchEvent(emptyDrop);
    expect(emptyDrop.defaultPrevented).toBe(true);
    expect(modal.parsedResult).toBeNull();

    // fileInput change without files is a no-op
    fileInput.dispatchEvent(new Event("change"));
    expect(modal.parsedResult).toBeNull();

    // drop with a valid JSON file
    const file = new File(
      [JSON.stringify({ schemaVersion: 1, spells: { DropSpell: {} } })],
      "dropped.json",
      { type: "application/json" }
    );
    const dropEvt = new Event("drop", { cancelable: true });
    Object.defineProperty(dropEvt, "dataTransfer", {
      value: { files: [file] },
    });
    dropzone.dispatchEvent(dropEvt);

    await vi.waitFor(() => {
      expect(modal.parsedResult).not.toBeNull();
    });
    expect(modal.parsedResult.kind).toBe("custom_spells");
    expect(bodyEl.querySelector(".migration-box").textContent).toContain("dropped.json");

    // fileInput change with a file
    const readSpy = vi.spyOn(modal, "readFile");
    Object.defineProperty(fileInput, "files", {
      value: [file],
      configurable: true,
    });
    fileInput.dispatchEvent(new Event("change"));
    expect(readSpy).toHaveBeenCalledWith(file);
  });
});
