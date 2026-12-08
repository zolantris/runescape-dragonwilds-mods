import { describe, it, expect, vi, beforeEach } from "vitest";
import { ConfigTab, coerceSettingValue, valuesEqual } from "../../ue4ss/Mods/ArcaneWilds/editor/src/config_tab.js";

describe("ConfigTab rendering & value coercion", () => {
  let containerEl;
  let searchEl;
  let badgeEl;
  let modeBadgeEl;

  beforeEach(() => {
    document.body.innerHTML = `
      <input id="search" type="search" />
      <span id="badge"></span>
      <span id="mode-badge"></span>
      <div id="container"></div>
    `;
    containerEl = document.getElementById("container");
    searchEl = document.getElementById("search");
    badgeEl = document.getElementById("badge");
    modeBadgeEl = document.getElementById("mode-badge");
  });

  function makeState(overrides = {}) {
    return {
      configFile: "config.txt",
      schema: {
        settings: [
          { type: "header", label: "General Settings" },
          {
            key: "EnableCombos",
            type: "toggle",
            label: "Enable Combos",
            description: "Toggle combo system",
            default: true,
          },
          {
            key: "ComboWindowSec",
            type: "slider",
            label: "Combo Window (s)",
            description: "Time window between casts",
            min: 0.5,
            max: 5.0,
            step: 0.1,
            default: 2.0,
          },
          {
            key: "AirSurgeSpell",
            type: "text",
            label: "Air Surge Spell",
            description: "Spell to trigger on air surge",
            default: "",
          },
          {
            key: "CustomNote",
            type: "text",
            label: "Custom Note",
            default: "default-note",
          },
          {
            key: "DetectedVersion",
            type: "text",
            label: "Detected Version (Read-Only)",
            default: "1.0.0",
          },
        ],
      },
      values: {
        EnableCombos: true,
        ComboWindowSec: 2.0,
        AirSurgeSpell: "",
        CustomNote: "default-note",
        DetectedVersion: "1.0.0",
      },
      ...overrides,
    };
  }

  describe("coerceSettingValue & valuesEqual", () => {
    it("handles missing setting/key and null/undefined raw values", () => {
      expect(coerceSettingValue(null, "abc")).toBe("abc");
      expect(coerceSettingValue({}, "abc")).toBe("abc");
      expect(coerceSettingValue({ key: "A", type: "toggle", default: true }, undefined)).toBe(true);
      expect(coerceSettingValue({ key: "A", type: "toggle", default: false }, null)).toBe(false);
    });

    it("coerces toggle values from booleans, numbers, strings, and fallbacks", () => {
      const s = { key: "A", type: "toggle", default: false };
      expect(coerceSettingValue(s, true)).toBe(true);
      expect(coerceSettingValue(s, false)).toBe(false);
      expect(coerceSettingValue(s, 1)).toBe(true);
      expect(coerceSettingValue(s, 0)).toBe(false);
      expect(coerceSettingValue(s, "true")).toBe(true);
      expect(coerceSettingValue(s, " 1 ")).toBe(true);
      expect(coerceSettingValue(s, "YES")).toBe(true);
      expect(coerceSettingValue(s, "on")).toBe(true);
      expect(coerceSettingValue(s, "false")).toBe(false);
      expect(coerceSettingValue(s, "0")).toBe(false);
      expect(coerceSettingValue(s, "NO")).toBe(false);
      expect(coerceSettingValue(s, "off")).toBe(false);
      expect(coerceSettingValue({ key: "A", type: "toggle", default: true }, "unknown")).toBe(true);
      expect(coerceSettingValue({ key: "A", type: "toggle", default: false }, {})).toBe(false);
    });

    it("coerces slider values with min/max clamping and non-finite fallbacks", () => {
      const s = { key: "B", type: "slider", min: 1, max: 10, default: 5 };
      expect(coerceSettingValue(s, 25)).toBe(10);
      expect(coerceSettingValue(s, -3)).toBe(1);
      expect(coerceSettingValue(s, "4.5")).toBe(4.5);
      expect(coerceSettingValue(s, "abc")).toBe(5);
      expect(coerceSettingValue({ key: "B", type: "slider", min: 2 }, "bad")).toBe(2);
      expect(coerceSettingValue({ key: "B", type: "slider" }, "bad")).toBe(0);
      expect(coerceSettingValue({ key: "B", type: "slider" }, 42)).toBe(42);
    });

    it("coerces text/other setting types to string", () => {
      expect(coerceSettingValue({ key: "C", type: "text", default: "" }, 123)).toBe("123");
    });

    it("compares toggle, slider (finite & non-finite), and string values", () => {
      expect(valuesEqual({ type: "toggle" }, 1, true)).toBe(true);
      expect(valuesEqual({ type: "toggle" }, 0, true)).toBe(false);
      expect(valuesEqual({ type: "slider" }, 1.0, 1.0000001)).toBe(true);
      expect(valuesEqual({ type: "slider" }, 1.0, 2.0)).toBe(false);
      expect(valuesEqual({ type: "slider" }, "bad", "bad")).toBe(true);
      expect(valuesEqual({ type: "slider" }, "bad", 1)).toBe(false);
      expect(valuesEqual({ type: "text" }, null, "")).toBe(true);
      expect(valuesEqual({ type: "text" }, "a", "b")).toBe(false);
    });
  });

  describe("rendering, grouping, badges, and empty states", () => {
    it("returns early when containerEl is missing", () => {
      const tab = new ConfigTab({
        containerEl: null,
        getState: () => makeState(),
        onDirty: vi.fn(),
      });
      expect(() => tab.render()).not.toThrow();
    });

    it("renders empty state when schema has no settings", () => {
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => ({ schema: null, values: {} }),
        onDirty: vi.fn(),
      });
      tab.render();
      expect(containerEl.querySelector(".empty-state")).not.toBeNull();
      expect(containerEl.textContent).toContain("No mod settings schema loaded.");
      expect(badgeEl.textContent).toBe("0");
      expect(modeBadgeEl.textContent).toBe("config.txt • All defaults");
    });

    it("groups settings across multiple headers, ignores null/headerless items, and handles default titles", () => {
      const state = {
        configFile: "custom.txt",
        schema: {
          settings: [
            null,
            { key: "PreHeader", type: "toggle", default: false },
            { type: "header" },
            { key: "InUntitled", type: "text", default: "x" },
            { type: "header", label: "Empty Header" },
            { type: "header", label: "Final Section" },
            { key: "InFinal", type: "slider", default: 10 },
            { type: "unknown_no_key" },
          ],
        },
        values: { PreHeader: true },
      };
      const tab = new ConfigTab({
        containerEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty: vi.fn(),
      });
      tab.render();

      const headers = Array.from(containerEl.querySelectorAll(".config-section-header h3")).map((h) => h.textContent);
      expect(headers).toEqual(["General Settings", "Settings", "Final Section"]);
      expect(badgeEl.textContent).toBe("3");
      expect(modeBadgeEl.textContent).toBe("custom.txt • 1 customized");
      // Singular "1 setting"
      expect(containerEl.querySelector(".config-section-count").textContent).toBe("1 setting");
    });

    it("renders section headers, toggle, slider, spell picker, text, and read-only controls", () => {
      const state = makeState({
        values: {
          EnableCombos: true,
          ComboWindowSec: 3.5,
          AirSurgeSpell: "LegacySpell",
          CustomNote: "default-note",
          DetectedVersion: "2.0.0",
        },
      });
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        getSpellNames: () => ["Fireball", "Fireball", "IceShard"],
        onDirty: vi.fn(),
      });

      tab.render();

      expect(badgeEl.textContent).toBe("5");
      // ComboWindowSec and AirSurgeSpell are modified; DetectedVersion is read-only so ignored
      expect(modeBadgeEl.textContent).toBe("config.txt • 2 customized");

      const checkbox = containerEl.querySelector('input[type="checkbox"]');
      expect(checkbox.checked).toBe(true);

      const range = containerEl.querySelector('input[type="range"]');
      const num = containerEl.querySelector('input[type="number"]');
      expect(Number(range.value)).toBeCloseTo(3.5);
      expect(Number(num.value)).toBeCloseTo(3.5);

      const sel = containerEl.querySelector("select");
      const optVals = Array.from(sel.options).map((o) => o.value);
      expect(optVals).toEqual(["", "Fireball", "IceShard", "LegacySpell"]);
      expect(sel.options[0].textContent).toBe("(None / Built-in Launch)");

      const textInputs = containerEl.querySelectorAll('input[type="text"]');
      expect(textInputs.length).toBe(2);
      expect(textInputs[0].readOnly).toBe(false);
      expect(textInputs[1].readOnly).toBe(true);
      expect(textInputs[1].title).toContain("Auto-populated");
    });
  });

  describe("search filtering", () => {
    it("filters by label, description, key, section title, and shows empty state when nothing matches", () => {
      const state = makeState();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty: vi.fn(),
      });

      tab.render();

      // Match by label
      searchEl.value = "window";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(containerEl.textContent).toContain("Combo Window (s)");
      expect(containerEl.textContent).not.toContain("Enable Combos");

      // Match by description
      searchEl.value = "toggle combo";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(containerEl.textContent).toContain("Enable Combos");
      expect(containerEl.textContent).not.toContain("Combo Window (s)");

      // Match by key
      searchEl.value = "customnote";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(containerEl.textContent).toContain("Custom Note");

      // Match by section title includes all items in section
      searchEl.value = "general settings";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(containerEl.querySelectorAll(".config-row").length).toBe(5);

      // No match
      searchEl.value = "zzzz-no-match";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(containerEl.querySelector(".empty-state").textContent).toContain('No settings match "zzzz-no-match".');
    });
  });

  describe("interactive controls & reset", () => {
    it("handles toggle change and per-row reset button", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty,
      });

      tab.render();
      const rows = containerEl.querySelectorAll(".config-row");
      const toggleRow = rows[0];
      const checkbox = toggleRow.querySelector('input[type="checkbox"]');
      const stateText = toggleRow.querySelector(".config-toggle-text");
      const resetBtn = toggleRow.querySelector(".config-reset-btn");

      expect(resetBtn.classList.contains("hidden")).toBe(true);

      checkbox.checked = false;
      checkbox.dispatchEvent(new Event("change", { bubbles: true }));
      expect(state.values.EnableCombos).toBe(false);
      expect(stateText.textContent).toBe("OFF");
      expect(toggleRow.classList.contains("config-row-modified")).toBe(true);
      expect(toggleRow.querySelector(".config-modified-pill")).not.toBeNull();
      expect(resetBtn.classList.contains("hidden")).toBe(false);
      expect(onDirty).toHaveBeenCalledTimes(1);

      // Reset back to default
      resetBtn.click();
      expect(state.values.EnableCombos).toBe(true);
      expect(checkbox.checked).toBe(true);
      expect(stateText.textContent).toBe("ON");
      expect(toggleRow.classList.contains("config-row-modified")).toBe(false);
      expect(toggleRow.querySelector(".config-modified-pill")).toBeNull();
      expect(resetBtn.classList.contains("hidden")).toBe(true);
    });

    it("handles slider range input, number change, clamping, and reset", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty,
      });

      tab.render();
      const sliderRow = containerEl.querySelectorAll(".config-row")[1];
      const range = sliderRow.querySelector('input[type="range"]');
      const num = sliderRow.querySelector('input[type="number"]');
      const resetBtn = sliderRow.querySelector(".config-reset-btn");

      range.value = "3.2";
      range.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.values.ComboWindowSec).toBeCloseTo(3.2);
      expect(num.value).toBe("3.2");

      num.value = "99";
      num.dispatchEvent(new Event("change", { bubbles: true }));
      expect(state.values.ComboWindowSec).toBe(5);
      expect(range.value).toBe("5");
      expect(num.value).toBe("5");

      resetBtn.click();
      expect(state.values.ComboWindowSec).toBe(2.0);
      expect(range.value).toBe("2");
      expect(num.value).toBe("2");
    });

    it("handles spell picker select change and reset", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        getSpellNames: () => ["Fireball", "IceShard"],
        onDirty,
      });

      tab.render();
      const pickerRow = containerEl.querySelectorAll(".config-row")[2];
      const sel = pickerRow.querySelector("select");
      const resetBtn = pickerRow.querySelector(".config-reset-btn");

      sel.value = "Fireball";
      sel.dispatchEvent(new Event("change", { bubbles: true }));
      expect(state.values.AirSurgeSpell).toBe("Fireball");
      expect(onDirty).toHaveBeenCalledTimes(1);

      resetBtn.click();
      expect(state.values.AirSurgeSpell).toBe("");
      expect(sel.value).toBe("");
    });

    it("handles text input change and reset", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty,
      });

      tab.render();
      const textRow = containerEl.querySelectorAll(".config-row")[3];
      const input = textRow.querySelector('input[type="text"]');
      const resetBtn = textRow.querySelector(".config-reset-btn");

      input.value = "hello world";
      input.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.values.CustomNote).toBe("hello world");

      resetBtn.click();
      expect(state.values.CustomNote).toBe("default-note");
      expect(input.value).toBe("default-note");
    });

    it("resetAllToDefaults resets all editable non-readonly settings and initializes missing values object", () => {
      const state = makeState({ values: undefined });
      const onDirty = vi.fn();
      const tab = new ConfigTab({
        containerEl,
        searchEl,
        badgeEl,
        modeBadgeEl,
        getState: () => state,
        onDirty,
      });

      tab.resetAllToDefaults();
      expect(state.values.EnableCombos).toBe(true);
      expect(state.values.ComboWindowSec).toBe(2.0);
      expect(state.values.CustomNote).toBe("default-note");
      expect(state.values.DetectedVersion).toBeUndefined();
      expect(onDirty).toHaveBeenCalledTimes(1);
      expect(modeBadgeEl.textContent).toBe("config.txt • All defaults");
    });
  });
});
