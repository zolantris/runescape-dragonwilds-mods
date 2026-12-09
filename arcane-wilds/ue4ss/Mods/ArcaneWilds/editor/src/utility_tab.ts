// Arcane Wilds Studio - Utility Spells Configurator Tab
// Lists every detected UtilitySpellData (USD_*) with clean human-readable names, sorted with
// featured/known utilities first, per-spell animation speed multipliers (0.1x - 10.0x, 0/blank = inherit global),
// and a global default speed saved to user_utility_speeds.json (hot-reloaded automatically).

const FEATURED_ORDER = [
  "USD_Rocksplosion",
  "USD_AxtralProjection",
  "USD_Splinter",
];

const KNOWN_UTILITY_NAMES = {
  USD_AccessPersonalChest: "Access Personal Chest",
  USD_AxtralProjection: "Axtral Projection",
  USD_BonesToPeaches: "Bones to Peaches",
  USD_CabbageRain: "Cabbage Rain",
  USD_Confuse: "Confuse",
  USD_CorruptionArrows: "Corruption Arrows",
  USD_DetectAnimaVents: "Detect Anima Vents",
  USD_DetectOre: "Detect Ore (Stone Spirits)",
  USD_DetectOreAlt: "Detect Ore Alt (Radar)",
  USD_DivineRock: "Divine Rock",
  USD_EnchantChefsTools: "Enchant Chef's Tools",
  USD_EnchantWeapon_Air: "Enchant Weapon: Air",
  USD_EnchantWeapon_Earth: "Enchant Weapon: Earth",
  USD_EnchantWeapon_Fire: "Enchant Weapon: Fire",
  USD_EnchantWeapon_Water: "Enchant Weapon: Water",
  USD_Enfeeble: "Enfeeble",
  USD_EyeOfOculus: "Eye of Oculus",
  USD_Farming_Compost: "Compost",
  USD_Farming_RapidGrowth: "Rapid Growth (Farming)",
  USD_FerociousFurnace: "Ferocious Furnace",
  USD_FireSpirit: "Fire Spirit",
  USD_FishCyclone: "Fish Cyclone",
  USD_FishingFrenzy: "Fishing Frenzy",
  USD_Harvest: "Harvest",
  USD_HomeTeleport: "Home Teleport",
  USD_Humidify: "Humidify",
  USD_InfernalRod: "Infernal Rod",
  USD_InternalAlchemy: "Internal Alchemy",
  USD_MagicFocus: "Magic Focus",
  USD_MagicalMending: "Magical Mending",
  USD_PhaseDash: "Phase Dash",
  USD_PileEmUp: "Pile 'Em Up",
  USD_RapidGrowth: "Rapid Growth",
  USD_Recall: "Recall",
  USD_Rocksplosion: "Rocksplosion",
  USD_RunesToRuneEssence: "Runes to Rune Essence",
  USD_ShadowVeil: "Shadow Veil",
  USD_SnareTrap: "Snare Trap",
  USD_SpeedupStation: "Speedup Station",
  USD_Splinter: "Splinter",
  USD_SummonShelter: "Summon Shelter",
  USD_Surge: "Surge",
  USD_TempestShield: "Tempest Shield",
  USD_Treequipment: "Treequipment",
  USD_Vengeance: "Vengeance",
  USD_WeaponBarbs: "Weapon Barbs",
  USD_WeaponPoison: "Weapon Poison",
  USD_Whetstone: "Whetstone",
  USD_Windstep: "Windstep",
};

const KNOWN_LOOKUP_LOWER = new Map(
  Object.entries(KNOWN_UTILITY_NAMES).map(([k, v]) => [k.toLowerCase(), { shortName: k, name: v }])
);

export const UTILITY_ALIASES = {
  USD_SpeedupStation: ["Overdrive"],
  USD_AccessPersonalChest: ["Personal Chest", "Bank", "Vault"],
  USD_DetectOre: ["Stone Spirits", "Ore Radar"],
  USD_DetectOreAlt: ["Stone Spirits", "Ore Radar"],
  USD_FerociousFurnace: ["Superheat", "Smelt"],
  USD_MagicalMending: ["Repair", "Item Repair"],
  USD_HomeTeleport: ["Lodestone", "Teleport"],
  USD_SummonShelter: ["Shelter", "Tent"],
  USD_EnchantWeapon_Air: ["Air Enchant"],
  USD_EnchantWeapon_Earth: ["Earth Enchant"],
  USD_EnchantWeapon_Fire: ["Fire Enchant"],
  USD_EnchantWeapon_Water: ["Water Enchant"],
  USD_PhaseDash: ["Blink", "Dash"],
  USD_Windstep: ["Super Jump", "Jump"],
  USD_RunesToRuneEssence: ["Essence"],
};

const ALIAS_LOOKUP_LOWER = new Map(
  Object.entries(UTILITY_ALIASES).map(([k, v]) => [k.toLowerCase(), v])
);

export function getUtilityAliases(shortName) {
  return ALIAS_LOOKUP_LOWER.get(String(shortName || "").toLowerCase()) || [];
}

export function hasDirectOverride(shortName, speeds, effectSpeeds, cooldowns = null, effectDurations = null) {
  if (!shortName) return false;
  if (
    Number(speeds?.[shortName]) > 0 ||
    Number(effectSpeeds?.[shortName]) > 0 ||
    (cooldowns?.[shortName] !== undefined && Number(cooldowns?.[shortName]) >= 0) ||
    Number(effectDurations?.[shortName]) > 0
  ) {
    return true;
  }
  const lower = String(shortName).toLowerCase();
  for (const [k, v] of Object.entries(speeds || {})) {
    if (k.toLowerCase() === lower && Number(v) > 0) return true;
  }
  for (const [k, v] of Object.entries(effectSpeeds || {})) {
    if (k.toLowerCase() === lower && Number(v) > 0) return true;
  }
  for (const [k, v] of Object.entries(cooldowns || {})) {
    if (k.toLowerCase() === lower && v !== undefined && v !== null && v !== "" && Number(v) >= 0) return true;
  }
  for (const [k, v] of Object.entries(effectDurations || {})) {
    if (k.toLowerCase() === lower && Number(v) > 0) return true;
  }
  return false;
}

export function matchesUtilityFilter(sp, filterText) {
  const q = String(filterText || "").trim().toLowerCase();
  if (!q) return true;
  if (String(sp?.name || "").toLowerCase().includes(q)) return true;
  if (String(sp?.shortName || "").toLowerCase().includes(q)) return true;
  const aliases = Array.isArray(sp?.aliases) ? sp.aliases : getUtilityAliases(sp?.shortName);
  return aliases.some((alias) => String(alias).toLowerCase().includes(q));
}

function clampSpeed(v) {
  const n = parseFloat(v);
  if (Number.isNaN(n)) return null;
  if (n <= 0) return 0;
  return Math.max(0.1, Math.min(10.0, n));
}

function clampCooldown(v) {
  const n = parseFloat(v);
  if (Number.isNaN(n) || n < 0) return null;
  return Math.max(0, Math.min(3600, n));
}

function clampDuration(v) {
  const n = parseFloat(v);
  if (Number.isNaN(n)) return null;
  if (n <= 0) return 0;
  return Math.max(0.1, Math.min(36000, n));
}

function formatSeconds(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return "";
  return Number.isInteger(n) ? `${n}s` : `${Number(n.toFixed(1))}s`;
}

function formatReadableName(shortName) {
  const known = KNOWN_LOOKUP_LOWER.get(String(shortName || "").toLowerCase());
  if (known) return known.name;
  return String(shortName || "")
    .replace(/^USD_/i, "")
    .replace(/_/g, " ")
    .replace(/([a-z])([A-Z])/g, "$1 $2")
    .trim();
}

export class UtilityTab {
  listEl: any;
  searchEl: any;
  globalSpeedEl: any;
  overrideGlobalCooldownEl: any;
  globalCooldownEl: any;
  badgeEl: any;
  catalogStore: any;
  getState: any;
  onDirty: any;
  filterText: string;

  constructor({
    listEl,
    searchEl,
    globalSpeedEl,
    overrideGlobalCooldownEl = null,
    globalCooldownEl = null,
    badgeEl,
    catalogStore,
    getState,
    onDirty,
  }) {
    this.listEl = listEl;
    this.searchEl = searchEl;
    this.globalSpeedEl = globalSpeedEl;
    this.overrideGlobalCooldownEl = overrideGlobalCooldownEl;
    this.globalCooldownEl = globalCooldownEl;
    this.badgeEl = badgeEl;
    this.catalogStore = catalogStore;
    this.getState = getState;
    this.onDirty = onDirty;
    this.filterText = "";

    this.searchEl?.addEventListener("input", () => {
      this.filterText = (this.searchEl.value || "").trim().toLowerCase();
      this.render();
    });

    this.globalSpeedEl?.addEventListener("input", () => {
      const st = this.getState();
      const clamped = clampSpeed(this.globalSpeedEl.value);
      if (clamped !== null && clamped > 0) {
        st.globalSpeed = clamped;
        this.onDirty();
        this.updateBadge();
      }
    });

    this.overrideGlobalCooldownEl?.addEventListener("change", () => {
      const st = this.getState();
      st.overrideGlobalCooldown = Boolean(this.overrideGlobalCooldownEl.checked);
      if (this.globalCooldownEl) {
        this.globalCooldownEl.disabled = !st.overrideGlobalCooldown;
      }
      if (st.overrideGlobalCooldown && (st.globalCooldown === undefined || st.globalCooldown === null)) {
        const parsed = clampCooldown(this.globalCooldownEl?.value ?? 0);
        st.globalCooldown = parsed !== null ? parsed : 0;
      }
      this.onDirty();
      this.render();
    });

    this.globalCooldownEl?.addEventListener("input", () => {
      const st = this.getState();
      const clamped = clampCooldown(this.globalCooldownEl.value);
      if (clamped !== null) {
        st.globalCooldown = clamped;
        this.onDirty();
      }
    });
  }

  getAllUtilitySpells() {
    const map = new Map();
    const detected = this.catalogStore?.catalog?.spells || [];
    for (const sp of detected) {
      const sn = String(sp?.shortName || "");
      const cat = String(sp?.category || "").toLowerCase();
      if (cat === "utility" || sn.startsWith("USD_")) {
        const key = sn.toLowerCase();
        map.set(key, {
          shortName: sn,
          name: formatReadableName(sn),
          montage: sp.montage || "",
          baseCooldown: typeof sp.cooldown === "number" && sp.cooldown >= 0 ? sp.cooldown : null,
          baseEffectDuration: typeof sp.effectDuration === "number" && sp.effectDuration > 0 ? sp.effectDuration : null,
          detected: true,
          known: KNOWN_LOOKUP_LOWER.has(key),
        });
      }
    }
    for (const [sn, name] of Object.entries(KNOWN_UTILITY_NAMES)) {
      const key = sn.toLowerCase();
      if (!map.has(key)) {
        map.set(key, {
          shortName: sn,
          name,
          montage: "",
          baseCooldown: null,
          baseEffectDuration: null,
          detected: false,
          known: true,
        });
      }
    }
    const st = this.getState();
    for (const sn of [
      ...Object.keys(st.speeds || {}),
      ...Object.keys(st.effectSpeeds || {}),
      ...Object.keys(st.cooldowns || {}),
      ...Object.keys(st.effectDurations || {}),
    ]) {
      const key = sn.toLowerCase();
      if (!map.has(key)) {
        map.set(key, {
          shortName: sn,
          name: formatReadableName(sn),
          montage: "",
          baseCooldown: null,
          baseEffectDuration: null,
          detected: false,
          known: KNOWN_LOOKUP_LOWER.has(key),
        });
      }
    }

    const speeds = st.speeds || {};
    const effectSpeeds = st.effectSpeeds || {};
    const cooldowns = st.cooldowns || {};
    const effectDurations = st.effectDurations || {};
    const items = Array.from(map.values()).map((item) => ({
      ...item,
      aliases: getUtilityAliases(item.shortName),
      modified: hasDirectOverride(item.shortName, speeds, effectSpeeds, cooldowns, effectDurations),
    }));

    const rankOf = (item) => {
      const fIdx = FEATURED_ORDER.findIndex((f) => f.toLowerCase() === item.shortName.toLowerCase());
      if (item.modified) {
        return [0, fIdx >= 0 ? fIdx : FEATURED_ORDER.length];
      }
      if (fIdx >= 0) return [1, fIdx];
      if (item.known) return [2, 0];
      return [3, 0];
    };

    return items.sort((a, b) => {
      const [ga, fa] = rankOf(a);
      const [gb, fb] = rankOf(b);
      if (ga !== gb) return ga - gb;
      if (fa !== fb) return fa - fb;
      return a.name.localeCompare(b.name);
    });
  }

  updateBadge() {
    if (!this.badgeEl) return;
    const st = this.getState();
    const keys = new Set();
    for (const [k, v] of Object.entries(st.speeds || {})) {
      if (Number(v) > 0) keys.add(k.toLowerCase());
    }
    for (const [k, v] of Object.entries(st.effectSpeeds || {})) {
      if (Number(v) > 0) keys.add(k.toLowerCase());
    }
    for (const [k, v] of Object.entries(st.cooldowns || {})) {
      if (v !== undefined && v !== null && v !== "" && Number(v) >= 0) keys.add(k.toLowerCase());
    }
    for (const [k, v] of Object.entries(st.effectDurations || {})) {
      if (Number(v) > 0) keys.add(k.toLowerCase());
    }
    this.badgeEl.textContent = String(keys.size);
  }

  render() {
    const st = this.getState();
    st.speeds = st.speeds || {};
    st.effectSpeeds = st.effectSpeeds || {};
    st.cooldowns = st.cooldowns || {};
    st.effectDurations = st.effectDurations || {};
    if (this.globalSpeedEl && document.activeElement !== this.globalSpeedEl) {
      this.globalSpeedEl.value = String(st.globalSpeed ?? 1.0);
    }
    if (this.overrideGlobalCooldownEl) {
      this.overrideGlobalCooldownEl.checked = Boolean(st.overrideGlobalCooldown);
    }
    if (this.globalCooldownEl) {
      this.globalCooldownEl.disabled = !st.overrideGlobalCooldown;
      if (document.activeElement !== this.globalCooldownEl) {
        this.globalCooldownEl.value = String(st.globalCooldown ?? 0);
      }
    }
    this.updateBadge();

    const spells = this.getAllUtilitySpells().filter((sp) => matchesUtilityFilter(sp, this.filterText));

    this.listEl.innerHTML = "";
    if (!spells.length) {
      const empty = document.createElement("div");
      empty.className = "empty-state";
      empty.textContent = "No utility spells match your filter.";
      this.listEl.appendChild(empty);
      return;
    }

    for (const sp of spells) {
      const row = document.createElement("div");
      row.className = "combo-card";
      row.style.display = "flex";
      row.style.alignItems = "center";
      row.style.justifyContent = "space-between";
      row.style.padding = "10px 14px";
      row.style.gap = "12px";

      const info = document.createElement("div");
      info.style.display = "flex";
      info.style.flexDirection = "column";
      info.style.gap = "2px";

      const title = document.createElement("div");
      title.style.fontWeight = "600";
      title.style.display = "flex";
      title.style.alignItems = "center";
      title.style.flexWrap = "wrap";
      title.style.gap = "6px";

      const nameSpan = document.createElement("span");
      nameSpan.textContent = sp.name;
      title.appendChild(nameSpan);

      const code = document.createElement("code");
      code.style.opacity = "0.65";
      code.style.fontSize = "11px";
      code.textContent = sp.shortName;
      title.appendChild(code);

      if (sp.aliases && sp.aliases.length > 0) {
        const aliasSpan = document.createElement("span");
        aliasSpan.style.fontSize = "11px";
        aliasSpan.style.fontWeight = "400";
        aliasSpan.style.opacity = "0.65";
        aliasSpan.textContent = `(aka ${sp.aliases.join(", ")})`;
        title.appendChild(aliasSpan);
      }

      if (sp.modified) {
        const modPill = document.createElement("span");
        modPill.className = "status-pill status-schema";
        modPill.style.fontSize = "10px";
        modPill.style.padding = "1px 6px";
        modPill.textContent = "Modified";
        title.appendChild(modPill);
      }

      info.appendChild(title);

      const metaParts = [];
      if (sp.montage) metaParts.push(`Montage: ${sp.montage}`);
      if (sp.baseCooldown !== null) metaParts.push(`Base Cooldown: ${formatSeconds(sp.baseCooldown)}`);
      if (sp.baseEffectDuration !== null) metaParts.push(`Base Effect: ${formatSeconds(sp.baseEffectDuration)}`);
      if (metaParts.length > 0) {
        const sub = document.createElement("div");
        sub.style.fontSize = "11px";
        sub.style.opacity = "0.65";
        sub.textContent = metaParts.join(" · ");
        info.appendChild(sub);
      }

      const controls = document.createElement("div");
      controls.style.display = "flex";
      controls.style.alignItems = "center";
      controls.style.flexWrap = "wrap";
      controls.style.gap = "8px";

      const lbl = document.createElement("span");
      lbl.style.fontSize = "12px";
      lbl.style.opacity = "0.8";
      lbl.textContent = "Anim Speed (0 = global):";

      const inp = document.createElement("input");
      inp.type = "number";
      inp.className = "input";
      inp.min = "0";
      inp.max = "10";
      inp.step = "0.1";
      inp.placeholder = `${Number(st.globalSpeed ?? 1.0).toFixed(1)} (global)`;
      inp.style.width = "110px";
      const curVal = st.speeds[sp.shortName];
      inp.value = (curVal !== undefined && Number(curVal) > 0) ? String(curVal) : "";

      const effLbl = document.createElement("span");
      effLbl.style.fontSize = "12px";
      effLbl.style.opacity = "0.8";
      effLbl.textContent = "Effect Speed (0 = anim):";
      effLbl.title = "Optional override for the spawned spell effect/windup speed (e.g. set 1.0 on Rocksplosion to keep the rock visible while casting fast)";

      const effInp = document.createElement("input");
      effInp.type = "number";
      effInp.className = "input";
      effInp.min = "0";
      effInp.max = "10";
      effInp.step = "0.1";
      const updateEffPlaceholder = () => {
        const effFallback = (st.speeds[sp.shortName] !== undefined && Number(st.speeds[sp.shortName]) > 0)
          ? Number(st.speeds[sp.shortName])
          : Number(st.globalSpeed ?? 1.0);
        effInp.placeholder = `${effFallback.toFixed(1)} (anim)`;
      };
      updateEffPlaceholder();
      effInp.style.width = "110px";
      const curEffVal = st.effectSpeeds[sp.shortName];
      effInp.value = (curEffVal !== undefined && Number(curEffVal) > 0) ? String(curEffVal) : "";

      inp.addEventListener("input", () => {
        const raw = inp.value.trim();
        if (raw === "") {
          delete st.speeds[sp.shortName];
        } else {
          const clamped = clampSpeed(raw);
          if (clamped === 0) {
            delete st.speeds[sp.shortName];
          } else if (clamped !== null) {
            st.speeds[sp.shortName] = clamped;
          }
        }
        updateEffPlaceholder();
        this.onDirty();
        this.updateBadge();
      });

      effInp.addEventListener("input", () => {
        const raw = effInp.value.trim();
        if (raw === "") {
          delete st.effectSpeeds[sp.shortName];
        } else {
          const clamped = clampSpeed(raw);
          if (clamped === 0) {
            delete st.effectSpeeds[sp.shortName];
          } else if (clamped !== null) {
            st.effectSpeeds[sp.shortName] = clamped;
          }
        }
        this.onDirty();
        this.updateBadge();
      });

      const cdLbl = document.createElement("span");
      cdLbl.style.fontSize = "12px";
      cdLbl.style.opacity = "0.8";
      cdLbl.textContent = "Cooldown (s):";
      cdLbl.title = "Per-spell cooldown override in seconds (0 = no cooldown; blank = global override or base game default)";

      const cdInp = document.createElement("input");
      cdInp.type = "number";
      cdInp.className = "input";
      cdInp.min = "0";
      cdInp.max = "3600";
      cdInp.step = "0.5";
      cdInp.style.width = "105px";
      cdInp.placeholder = st.overrideGlobalCooldown
        ? `${formatSeconds(st.globalCooldown ?? 0)} (global)`
        : sp.baseCooldown !== null
          ? `${formatSeconds(sp.baseCooldown)} (base)`
          : "base";
      const curCdVal = st.cooldowns[sp.shortName];
      cdInp.value = (curCdVal !== undefined && curCdVal !== null && Number(curCdVal) >= 0) ? String(curCdVal) : "";

      const durLbl = document.createElement("span");
      durLbl.style.fontSize = "12px";
      durLbl.style.opacity = "0.8";
      durLbl.textContent = "Effect Duration (s):";
      durLbl.title = "Override how long this utility spell's effect lasts in seconds (blank = base game default)";

      const durInp = document.createElement("input");
      durInp.type = "number";
      durInp.className = "input";
      durInp.min = "0";
      durInp.max = "36000";
      durInp.step = "1";
      durInp.style.width = "110px";
      durInp.placeholder = sp.baseEffectDuration !== null
        ? `${formatSeconds(sp.baseEffectDuration)} (base)`
        : "base";
      const curDurVal = st.effectDurations[sp.shortName];
      durInp.value = (curDurVal !== undefined && Number(curDurVal) > 0) ? String(curDurVal) : "";

      cdInp.addEventListener("input", () => {
        const raw = cdInp.value.trim();
        if (raw === "") {
          delete st.cooldowns[sp.shortName];
        } else {
          const clamped = clampCooldown(raw);
          if (clamped !== null) {
            st.cooldowns[sp.shortName] = clamped;
          }
        }
        this.onDirty();
        this.updateBadge();
      });

      durInp.addEventListener("input", () => {
        const raw = durInp.value.trim();
        if (raw === "") {
          delete st.effectDurations[sp.shortName];
        } else {
          const clamped = clampDuration(raw);
          if (clamped === 0) {
            delete st.effectDurations[sp.shortName];
          } else if (clamped !== null) {
            st.effectDurations[sp.shortName] = clamped;
          }
        }
        this.onDirty();
        this.updateBadge();
      });

      const rerenderIfModifiedChanged = () => {
        const nowModified = hasDirectOverride(sp.shortName, st.speeds, st.effectSpeeds, st.cooldowns, st.effectDurations);
        if (nowModified !== sp.modified) {
          this.render();
        }
      };

      inp.addEventListener("change", rerenderIfModifiedChanged);
      effInp.addEventListener("change", rerenderIfModifiedChanged);
      cdInp.addEventListener("change", rerenderIfModifiedChanged);
      durInp.addEventListener("change", rerenderIfModifiedChanged);

      const clearBtn = document.createElement("button");
      clearBtn.className = "btn btn-ghost";
      clearBtn.textContent = "Global";
      clearBtn.title = "Reset Anim Speed, Effect Speed, Cooldown, and Effect Duration to defaults";
      clearBtn.addEventListener("click", () => {
        delete st.speeds[sp.shortName];
        delete st.effectSpeeds[sp.shortName];
        delete st.cooldowns[sp.shortName];
        delete st.effectDurations[sp.shortName];
        inp.value = "";
        effInp.value = "";
        cdInp.value = "";
        durInp.value = "";
        updateEffPlaceholder();
        this.onDirty();
        this.updateBadge();
        this.render();
      });

      controls.appendChild(lbl);
      controls.appendChild(inp);
      controls.appendChild(effLbl);
      controls.appendChild(effInp);
      controls.appendChild(cdLbl);
      controls.appendChild(cdInp);
      controls.appendChild(durLbl);
      controls.appendChild(durInp);
      controls.appendChild(clearBtn);
      row.appendChild(info);
      row.appendChild(controls);
      this.listEl.appendChild(row);
    }
  }
}
