import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  UtilityTab,
  UTILITY_ALIASES,
  getUtilityAliases,
  hasDirectOverride,
  matchesUtilityFilter,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/utility_tab.js";

describe("UtilityTab & helpers", () => {
  let listEl;
  let searchEl;
  let globalSpeedEl;
  let badgeEl;

  beforeEach(() => {
    document.body.innerHTML = `
      <input id="search" type="search" />
      <input id="global-speed" type="number" />
      <span id="badge"></span>
      <div id="list"></div>
    `;
    listEl = document.getElementById("list");
    searchEl = document.getElementById("search");
    globalSpeedEl = document.getElementById("global-speed");
    badgeEl = document.getElementById("badge");
  });

  function makeState(overrides = {}) {
    return {
      globalSpeed: 1.0,
      speeds: {},
      effectSpeeds: {},
      ...overrides,
    };
  }

  describe("helper functions", () => {
    it("getUtilityAliases resolves aliases case-insensitively and returns empty array for unknown", () => {
      expect(getUtilityAliases("USD_SpeedupStation")).toEqual(UTILITY_ALIASES.USD_SpeedupStation);
      expect(getUtilityAliases("usd_phasedash")).toEqual(["Blink", "Dash"]);
      expect(getUtilityAliases("USD_Unknown")).toEqual([]);
      expect(getUtilityAliases("")).toEqual([]);
      expect(getUtilityAliases(null)).toEqual([]);
    });

    it("hasDirectOverride detects direct and case-insensitive overrides in speeds and effectSpeeds", () => {
      expect(hasDirectOverride("", { USD_Surge: 2 }, {})).toBe(false);
      expect(hasDirectOverride("USD_Surge", { USD_Surge: 2 }, {})).toBe(true);
      expect(hasDirectOverride("USD_Surge", {}, { USD_Surge: 1.5 })).toBe(true);
      expect(hasDirectOverride("USD_Surge", { usd_surge: 2 }, {})).toBe(true);
      expect(hasDirectOverride("USD_Surge", {}, { usd_surge: 1.5 })).toBe(true);
      expect(hasDirectOverride("USD_Surge", { USD_Surge: 0 }, { USD_Surge: 0 })).toBe(false);
      expect(hasDirectOverride("USD_Surge", null, null)).toBe(false);
    });

    it("matchesUtilityFilter matches by name, shortName, explicit aliases, or lookup aliases", () => {
      const sp = { name: "Phase Dash", shortName: "USD_PhaseDash" };
      expect(matchesUtilityFilter(sp, "")).toBe(true);
      expect(matchesUtilityFilter(sp, "phase")).toBe(true);
      expect(matchesUtilityFilter(sp, "usd_phasedash")).toBe(true);
      expect(matchesUtilityFilter(sp, "blink")).toBe(true);
      expect(matchesUtilityFilter(sp, "nonexistent")).toBe(false);
      expect(matchesUtilityFilter({ name: "Custom", shortName: "USD_Custom", aliases: ["MyAlias"] }, "myalias")).toBe(true);
      expect(matchesUtilityFilter(null, "anything")).toBe(false);
      expect(matchesUtilityFilter({}, "anything")).toBe(false);
    });
  });

  describe("UtilityTab rendering, sorting, and badges", () => {
    it("merges detected, known, and custom state spells and sorts modified -> featured -> known -> unknown", () => {
      const state = makeState({
        speeds: {
          USD_Windstep: 2.0,
          USD_CustomSavedSpell: 1.5,
        },
        effectSpeeds: {
          USD_Rocksplosion: 1.0,
        },
      });
      const catalogStore = {
        catalog: {
          spells: [
            { shortName: "USD_Rocksplosion", category: "utility", montage: "AM_Rocksplosion" },
            { shortName: "USD_DetectedUnknown", category: "utility", montage: "AM_Unknown" },
            { shortName: "SD_Fireball", category: "combat", montage: "AM_Fireball" },
          ],
        },
      };

      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        badgeEl,
        catalogStore,
        getState: () => state,
        onDirty: vi.fn(),
      });

      const all = tab.getAllUtilitySpells();
      // Modified featured (USD_Rocksplosion) comes before modified non-featured
      expect(all[0].shortName).toBe("USD_Rocksplosion");
      expect(all[0].modified).toBe(true);
      expect(all[0].montage).toBe("AM_Rocksplosion");

      // Next are the other two modified spells alphabetically
      const nextTwo = [all[1].shortName, all[2].shortName];
      expect(nextTwo).toEqual(["USD_CustomSavedSpell", "USD_Windstep"]);

      // Then remaining featured (USD_AxtralProjection, USD_Splinter)
      expect(all[3].shortName).toBe("USD_AxtralProjection");
      expect(all[4].shortName).toBe("USD_Splinter");

      // Unknown detected spell is formatted cleanly and placed at the end
      const unknownItem = all.find((s) => s.shortName === "USD_DetectedUnknown");
      expect(unknownItem).toBeDefined();
      expect(unknownItem.name).toBe("Detected Unknown");
      expect(unknownItem.known).toBe(false);
      expect(all[all.length - 1].shortName).toBe("USD_DetectedUnknown");

      tab.render();
      expect(badgeEl.textContent).toBe("3");
      expect(globalSpeedEl.value).toBe("1");
      expect(listEl.textContent).toContain("Montage: AM_Rocksplosion");
      expect(listEl.textContent).toContain("Modified");
      expect(listEl.textContent).toContain("(aka Super Jump, Jump)");
    });

    it("handles missing optional elements (badgeEl, globalSpeedEl, catalogStore) and initializes state maps", () => {
      const state = {};
      const tab = new UtilityTab({
        listEl,
        getState: () => state,
        onDirty: vi.fn(),
      });
      tab.render();
      expect(state.speeds).toEqual({});
      expect(state.effectSpeeds).toEqual({});
      expect(listEl.querySelectorAll(".combo-card").length).toBeGreaterThan(0);
    });

    it("filters list via search input and renders empty state when no spells match", () => {
      const state = makeState();
      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        badgeEl,
        getState: () => state,
        onDirty: vi.fn(),
      });

      tab.render();

      searchEl.value = "overdrive";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      const cards = listEl.querySelectorAll(".combo-card");
      expect(cards.length).toBe(1);
      expect(cards[0].textContent).toContain("Speedup Station");

      searchEl.value = "zzzz-no-match";
      searchEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(listEl.querySelector(".empty-state").textContent).toBe("No utility spells match your filter.");
    });
  });

  describe("interactive inputs and clear button", () => {
    it("updates globalSpeed on valid input, clamps to [0.1, 10.0], and ignores invalid/zero input", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        badgeEl,
        getState: () => state,
        onDirty,
      });

      tab.render();

      globalSpeedEl.value = "25";
      globalSpeedEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalSpeed).toBe(10);
      expect(onDirty).toHaveBeenCalledTimes(1);

      globalSpeedEl.value = "0.01";
      globalSpeedEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalSpeed).toBe(0.1);
      expect(onDirty).toHaveBeenCalledTimes(2);

      globalSpeedEl.value = "0";
      globalSpeedEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalSpeed).toBe(0.1);
      expect(onDirty).toHaveBeenCalledTimes(2);

      globalSpeedEl.value = "not-a-number";
      globalSpeedEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalSpeed).toBe(0.1);
      expect(onDirty).toHaveBeenCalledTimes(2);
    });

    it("handles anim speed input, effect speed input, change rerender, and Global reset button", () => {
      const state = makeState();
      const onDirty = vi.fn();
      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        badgeEl,
        getState: () => state,
        onDirty,
      });

      tab.render();
      const firstRow = listEl.querySelector(".combo-card");
      const [animInp, effInp] = firstRow.querySelectorAll('input[type="number"]');
      const clearBtn = firstRow.querySelector("button");

      // Set anim speed
      animInp.value = "2.5";
      animInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.speeds.USD_Rocksplosion).toBe(2.5);
      expect(effInp.placeholder).toBe("2.5 (anim)");
      expect(badgeEl.textContent).toBe("1");

      // Set anim speed to 0 deletes it
      animInp.value = "0";
      animInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.speeds.USD_Rocksplosion).toBeUndefined();
      expect(effInp.placeholder).toBe("1.0 (anim)");

      // Set anim speed to blank deletes it
      state.speeds.USD_Rocksplosion = 3.0;
      animInp.value = "";
      animInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.speeds.USD_Rocksplosion).toBeUndefined();

      // Trigger change when modified did not change (still false) -> no rerender
      animInp.dispatchEvent(new Event("change", { bubbles: true }));
      expect(listEl.querySelector(".combo-card").textContent).not.toContain("Modified");

      // Set effect speed
      effInp.value = "1.5";
      effInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.effectSpeeds.USD_Rocksplosion).toBe(1.5);
      expect(badgeEl.textContent).toBe("1");

      // Trigger change -> modified changed from false to true -> triggers render()
      effInp.dispatchEvent(new Event("change", { bubbles: true }));
      expect(listEl.querySelector(".combo-card").textContent).toContain("Modified");

      // Re-query after rerender
      const rerenderedRow = listEl.querySelector(".combo-card");
      const [, rerenderedEffInp] = rerenderedRow.querySelectorAll('input[type="number"]');
      const rerenderedClearBtn = rerenderedRow.querySelector("button");

      // Set effect speed to 0 deletes it
      rerenderedEffInp.value = "0";
      rerenderedEffInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.effectSpeeds.USD_Rocksplosion).toBeUndefined();

      // Set effect speed to blank deletes it
      state.effectSpeeds.USD_Rocksplosion = 2.0;
      rerenderedEffInp.value = "";
      rerenderedEffInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.effectSpeeds.USD_Rocksplosion).toBeUndefined();

      // Set both and click Global reset button
      state.speeds.USD_Rocksplosion = 2.0;
      state.effectSpeeds.USD_Rocksplosion = 1.2;
      rerenderedClearBtn.click();
      expect(state.speeds.USD_Rocksplosion).toBeUndefined();
      expect(state.effectSpeeds.USD_Rocksplosion).toBeUndefined();
      expect(badgeEl.textContent).toBe("0");
    });

    it("covers edge cases: focused globalSpeedEl, undefined globalSpeed, zero/NaN speed inputs, and USD_ without utility category", () => {
      const state = {
        speeds: { USD_Rocksplosion: 0, USD_SavedOnly: 2.0 },
        effectSpeeds: { USD_Rocksplosion: 0, USD_EffectOnly: 1.5 },
      };
      const catalogStore = {
        catalog: {
          spells: [
            { shortName: "USD_PrefixOnly", category: "other" },
            { shortName: "", category: "utility" },
          ],
        },
      };
      const onDirty = vi.fn();
      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        badgeEl,
        catalogStore,
        getState: () => state,
        onDirty,
      });

      // Focus globalSpeedEl before render so render() skips overwriting its value
      globalSpeedEl.value = "3.3";
      globalSpeedEl.focus();
      tab.render();
      expect(globalSpeedEl.value).toBe("3.3");
      // Badge counts only > 0 entries (USD_SavedOnly + USD_EffectOnly = 2)
      expect(badgeEl.textContent).toBe("2");

      // Non-numeric input on anim & effect inputs is ignored (clamped === null)
      const firstRow = listEl.querySelector(".combo-card");
      const [animInp, effInp] = firstRow.querySelectorAll('input[type="number"]');
      animInp.value = "not-a-number";
      animInp.dispatchEvent(new Event("input", { bubbles: true }));
      effInp.value = "not-a-number";
      effInp.dispatchEvent(new Event("input", { bubbles: true }));
      expect(onDirty).toHaveBeenCalledTimes(2);

      // updateBadge with undefined speeds/effectSpeeds
      const emptyTab = new UtilityTab({
        listEl,
        badgeEl,
        getState: () => ({}),
        onDirty: vi.fn(),
      });
      emptyTab.updateBadge();
      expect(badgeEl.textContent).toBe("0");
    });

    it("supports global cooldown checkbox/input, base cooldown & effect duration display, per-spell overrides, and reset", () => {
      document.body.innerHTML += `
        <input id="override-cd" type="checkbox" />
        <input id="global-cd" type="number" value="0" />
      `;
      const overrideGlobalCooldownEl = document.getElementById("override-cd");
      const globalCooldownEl = document.getElementById("global-cd");
      const state = makeState({
        overrideGlobalCooldown: false,
        globalCooldown: 0,
        cooldowns: {},
        effectDurations: {},
      });
      const catalogStore = {
        catalog: {
          spells: [
            {
              shortName: "USD_SpeedupStation",
              category: "utility",
              montage: "AM_SpeedupStation",
              cooldown: 45,
              effectDuration: 60,
            },
          ],
        },
      };
      const onDirty = vi.fn();
      const tab = new UtilityTab({
        listEl,
        searchEl,
        globalSpeedEl,
        overrideGlobalCooldownEl,
        globalCooldownEl,
        badgeEl,
        catalogStore,
        getState: () => state,
        onDirty,
      });

      tab.render();
      expect(globalCooldownEl.disabled).toBe(true);

      const stationRow = Array.from(listEl.querySelectorAll(".combo-card")).find((el) =>
        el.textContent.includes("USD_SpeedupStation")
      );
      expect(stationRow).toBeDefined();
      expect(stationRow.textContent).toContain("Base Cooldown: 45s");
      expect(stationRow.textContent).toContain("Base Effect: 60s");

      const [, , cdInp, durInp] = stationRow.querySelectorAll('input[type="number"]');
      expect(cdInp.placeholder).toBe("45s (base)");
      expect(durInp.placeholder).toBe("60s (base)");

      // Enable global cooldown override checkbox & set global cooldown to 5s
      overrideGlobalCooldownEl.checked = true;
      overrideGlobalCooldownEl.dispatchEvent(new Event("change", { bubbles: true }));
      expect(state.overrideGlobalCooldown).toBe(true);
      expect(globalCooldownEl.disabled).toBe(false);

      globalCooldownEl.value = "5";
      globalCooldownEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalCooldown).toBe(5);

      tab.render();
      const stationRow2 = Array.from(listEl.querySelectorAll(".combo-card")).find((el) =>
        el.textContent.includes("USD_SpeedupStation")
      );
      const [, , cdInp2, durInp2] = stationRow2.querySelectorAll('input[type="number"]');
      expect(cdInp2.placeholder).toBe("5s (global)");

      // Per-spell 0s cooldown and 180s effect duration
      cdInp2.value = "0";
      cdInp2.dispatchEvent(new Event("input", { bubbles: true }));
      cdInp2.dispatchEvent(new Event("change", { bubbles: true }));
      durInp2.value = "180";
      durInp2.dispatchEvent(new Event("input", { bubbles: true }));
      durInp2.dispatchEvent(new Event("change", { bubbles: true }));
      expect(state.cooldowns.USD_SpeedupStation).toBe(0);
      expect(state.effectDurations.USD_SpeedupStation).toBe(180);
      expect(hasDirectOverride("USD_SpeedupStation", {}, {}, state.cooldowns, {})).toBe(true);
      expect(hasDirectOverride("USD_SpeedupStation", {}, {}, { usd_speedupstation: 0 }, {})).toBe(true);
      expect(hasDirectOverride("USD_SpeedupStation", {}, {}, {}, state.effectDurations)).toBe(true);
      expect(hasDirectOverride("USD_SpeedupStation", {}, {}, {}, { usd_speedupstation: 180 })).toBe(true);
      expect(badgeEl.textContent).toBe("1");

      // Invalid/empty/zero inputs on cooldown & duration inputs
      const stationRow3 = Array.from(listEl.querySelectorAll(".combo-card")).find((el) =>
        el.textContent.includes("USD_SpeedupStation")
      );
      const [, , cdInp3, durInp3] = stationRow3.querySelectorAll('input[type="number"]');
      cdInp3.value = "-5";
      cdInp3.dispatchEvent(new Event("input", { bubbles: true }));
      cdInp3.value = "";
      cdInp3.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.cooldowns.USD_SpeedupStation).toBeUndefined();

      durInp3.value = "abc";
      durInp3.dispatchEvent(new Event("input", { bubbles: true }));
      durInp3.value = "0";
      durInp3.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.effectDurations.USD_SpeedupStation).toBeUndefined();
      durInp3.value = "90.5";
      durInp3.dispatchEvent(new Event("input", { bubbles: true }));
      durInp3.value = "";
      durInp3.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.effectDurations.USD_SpeedupStation).toBeUndefined();

      // Decimal global cooldown + focused globalCooldownEl skip
      state.globalCooldown = null;
      overrideGlobalCooldownEl.checked = true;
      overrideGlobalCooldownEl.dispatchEvent(new Event("change", { bubbles: true }));
      globalCooldownEl.value = "2.5";
      globalCooldownEl.dispatchEvent(new Event("input", { bubbles: true }));
      expect(state.globalCooldown).toBe(2.5);
      globalCooldownEl.focus();
      tab.render();
      expect(globalCooldownEl.value).toBe("2.5");

      // Row reset clears cooldown and effectDuration too
      state.cooldowns.USD_SpeedupStation = 10;
      state.effectDurations.USD_SpeedupStation = 120;
      tab.render();
      const stationRow4 = Array.from(listEl.querySelectorAll(".combo-card")).find((el) =>
        el.textContent.includes("USD_SpeedupStation")
      );
      const resetBtn = stationRow4.querySelector("button");
      resetBtn.click();
      expect(state.cooldowns.USD_SpeedupStation).toBeUndefined();
      expect(state.effectDurations.USD_SpeedupStation).toBeUndefined();
      expect(badgeEl.textContent).toBe("0");
    });
  });
});
