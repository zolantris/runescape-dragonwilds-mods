import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { createCombobox } from "../../ue4ss/Mods/ArcaneWilds/editor/src/combobox.js";

describe("createCombobox rendering & interaction", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  const sampleOptions = [
    { value: "SP_AirBolt", label: "Air Bolt", badge: "Air", sub: "/Game/Spells/SP_AirBolt" },
    { value: "SP_FireStrike", label: "Fire Strike", badge: "Fire", sub: "/Game/Spells/SP_FireStrike" },
    { value: "SP_WaterSurge", label: "Water Surge", badge: "Water", sub: "/Game/Spells/SP_WaterSurge" },
  ];

  it("renders initial value, placeholder, toggle button, and hidden menu", () => {
    const comboEl = createCombobox({
      value: "SP_AirBolt",
      placeholder: "Pick a spell",
      getOptions: () => sampleOptions,
      onChange: vi.fn(),
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");
    const toggle = comboEl.querySelector(".combobox-toggle");

    expect(input).not.toBeNull();
    expect(input.value).toBe("SP_AirBolt");
    expect(input.placeholder).toBe("Pick a spell");
    expect(toggle).not.toBeNull();
    expect(menu.classList.contains("hidden")).toBe(true);
  });

  it("handles null value, default placeholder, missing getOptions, and missing onChange", () => {
    const comboEl = createCombobox({
      value: null,
      getOptions: null,
      onChange: null,
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    expect(input.value).toBe("");
    expect(input.placeholder).toBe("Select or type…");

    input.dispatchEvent(new Event("focus"));
    expect(menu.classList.contains("hidden")).toBe(false);
    expect(menu.querySelector(".combobox-empty").textContent).toContain("No detected options yet");

    input.value = "custom_val";
    input.dispatchEvent(new Event("input"));
    expect(menu.querySelector(".combobox-empty").textContent).toContain("custom_val");
  });

  it("opens and closes menu on toggle mousedown and renders options with/without badge and sub", () => {
    const comboEl = createCombobox({
      value: "",
      getOptions: () => [
        { value: "SP_AirBolt", label: "Air Bolt", badge: "Air", sub: "/Game/Spells/SP_AirBolt" },
        { value: "SP_Minimal" },
      ],
      onChange: vi.fn(),
    });
    document.body.appendChild(comboEl);

    const toggle = comboEl.querySelector(".combobox-toggle");
    const menu = comboEl.querySelector(".combobox-menu");

    toggle.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(false);

    const items = menu.querySelectorAll(".combobox-option");
    expect(items.length).toBe(2);
    expect(items[0].querySelector(".combobox-option-label").textContent).toBe("Air Bolt");
    expect(items[0].querySelector(".combobox-option-badge").textContent).toBe("Air");
    expect(items[0].querySelector(".combobox-option-sub").textContent).toBe("/Game/Spells/SP_AirBolt");

    expect(items[1].querySelector(".combobox-option-label").textContent).toBe("SP_Minimal");
    expect(items[1].querySelector(".combobox-option-badge")).toBeNull();
    expect(items[1].querySelector(".combobox-option-sub")).toBeNull();

    // Clicking toggle again closes the menu
    toggle.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(true);
  });

  it("filters rendered options by label, value, badge, and sub, and shows empty state when unmatched", () => {
    const onChange = vi.fn();
    const comboEl = createCombobox({
      value: "",
      getOptions: () => [
        ...sampleOptions,
        { value: "SP_Bare" },
      ],
      onChange,
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    // Match by label
    input.value = "fire";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    expect(onChange).toHaveBeenCalledWith("fire");
    expect(menu.querySelectorAll(".combobox-option").length).toBe(1);
    expect(menu.querySelector(".combobox-option-label").textContent).toBe("Fire Strike");

    // Match by value
    input.value = "SP_WaterSurge";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    expect(menu.querySelectorAll(".combobox-option").length).toBe(1);

    // Match by badge
    input.value = "air";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    expect(menu.querySelectorAll(".combobox-option").length).toBe(1);

    // Match by sub
    input.value = "/Game/Spells/SP_Fire";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    expect(menu.querySelectorAll(".combobox-option").length).toBe(1);

    // Unmatched
    input.value = "nonexistent_spell";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    expect(menu.querySelectorAll(".combobox-option").length).toBe(0);
    expect(menu.querySelector(".combobox-empty").textContent).toContain("nonexistent_spell");
  });

  it("caps rendered options at 120 and displays a truncation notice", () => {
    const manyOptions = Array.from({ length: 150 }, (_, i) => ({
      value: `SP_${i}`,
      label: `Spell ${i}`,
    }));
    const comboEl = createCombobox({
      value: "",
      getOptions: () => manyOptions,
      onChange: vi.fn(),
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    input.dispatchEvent(new Event("focus"));
    expect(menu.querySelectorAll(".combobox-option").length).toBe(120);
    expect(menu.querySelector(".combobox-empty").textContent).toContain("Showing 120 of 150 matches");
  });

  it("selects an option on mousedown, updates input value, closes menu, and fires onChange", () => {
    const onChange = vi.fn();
    const comboEl = createCombobox({
      value: "",
      getOptions: () => sampleOptions,
      onChange,
    });
    document.body.appendChild(comboEl);

    const toggle = comboEl.querySelector(".combobox-toggle");
    const menu = comboEl.querySelector(".combobox-menu");
    const input = comboEl.querySelector("input.combobox-input");

    toggle.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    const secondOption = menu.querySelectorAll(".combobox-option")[1];
    secondOption.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));

    expect(input.value).toBe("SP_FireStrike");
    expect(onChange).toHaveBeenCalledWith("SP_FireStrike");
    expect(menu.classList.contains("hidden")).toBe(true);
  });

  it("selects an option safely when onChange is omitted", () => {
    const comboEl = createCombobox({
      value: "",
      getOptions: () => sampleOptions,
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    input.dispatchEvent(new Event("focus"));
    menu.querySelectorAll(".combobox-option")[0].dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    expect(input.value).toBe("SP_AirBolt");
    expect(menu.classList.contains("hidden")).toBe(true);
  });

  it("closes menu after blur timeout", () => {
    vi.useFakeTimers();
    const comboEl = createCombobox({
      value: "",
      getOptions: () => sampleOptions,
      onChange: vi.fn(),
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    input.dispatchEvent(new Event("focus"));
    expect(menu.classList.contains("hidden")).toBe(false);

    input.dispatchEvent(new Event("blur"));
    expect(menu.classList.contains("hidden")).toBe(false);

    vi.advanceTimersByTime(120);
    expect(menu.classList.contains("hidden")).toBe(true);
  });

  it("supports keyboard navigation (ArrowDown, ArrowUp, Enter, Escape)", () => {
    const onChange = vi.fn();
    const comboEl = createCombobox({
      value: "",
      getOptions: () => sampleOptions,
      onChange,
    });
    document.body.appendChild(comboEl);

    const input = comboEl.querySelector("input.combobox-input");
    const menu = comboEl.querySelector(".combobox-menu");

    // ArrowDown when closed opens menu
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(false);

    // Escape closes menu
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(true);

    // ArrowUp when closed opens menu
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(false);

    // Mock scrollIntoView on rendered options
    const items = menu.querySelectorAll(".combobox-option");
    items.forEach((el) => {
      el.scrollIntoView = vi.fn();
    });

    // Enter before any arrow selection does nothing
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    expect(onChange).not.toHaveBeenCalled();

    // Navigate down twice -> index 1
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(items[0].classList.contains("active")).toBe(true);
    expect(items[0].scrollIntoView).toHaveBeenCalled();

    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(items[1].classList.contains("active")).toBe(true);

    // Navigate up -> index 0
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true }));
    expect(items[0].classList.contains("active")).toBe(true);

    // Navigate up at 0 stays at 0
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true }));
    expect(items[0].classList.contains("active")).toBe(true);

    // Unrelated key does nothing
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Tab", bubbles: true }));
    expect(menu.classList.contains("hidden")).toBe(false);

    // Enter selects active option (index 0)
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    expect(input.value).toBe("SP_AirBolt");
    expect(onChange).toHaveBeenCalledWith("SP_AirBolt");
    expect(menu.classList.contains("hidden")).toBe(true);
  });
});
