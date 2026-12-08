// @ts-check
// Arcane Wilds - Spells Tab Constants, Target Validation & Default Cue Templates

/**
 * @typedef {import("../types.js").CustomSpell} CustomSpell
 * @typedef {import("../types.js").TimelineCue} TimelineCue
 */

export const CUE_TYPES = [
  "stamina",
  "surge",
  "vfx",
  "sfx",
  "spell",
  "custom_spell",
  "hit",
  "chainstrike",
  "anim",
  "weaponAnim",
  "targetAnim",
  "actor",
  "decal",
  "shake",
];

export const DAMAGE_CLASSES = ["Magical", "Melee", "Ranged", "None"];
export const DAMAGE_SCALING_MODES = ["", "full", "staff", "magic", "none"];
export const OVERLAP_POLICIES = ["replace", "parallel", "ignore"];
export const RUNE_ELEMENTS = ["", "air", "fire", "water", "earth", "blood", "death", "chaos", "law", "nature", "astral"];
export const ANIM_SLOTS = ["auto", "FullBody", "Spine", "RightArm", "LeftArm", "Legs", "Pelvis", "Head", "Curves"];

export const SPATIAL_TARGET_OPTIONS = [
  { value: "", label: "(Default)" },
  { value: "player", label: "player — Caster" },
  { value: "impact", label: "impact — Spell Impact / Fallback" },
  { value: "lock", label: "lock — Locked / Aimed Enemy" },
  { value: "hit_targets", label: "hit_targets — Enemies Hit by Previous Cue" },
  { value: "targets", label: "targets — Nearby Enemies" },
  { value: "nearest_enemy", label: "nearest_enemy — Nearest Enemy" },
  { value: "weapon_right", label: "weapon_right — Right Weapon" },
  { value: "weapon_left", label: "weapon_left — Left Weapon" },
  { value: "world", label: "world — World Space" },
  { value: "2d", label: "2d — Non-Spatial / 2D" },
  { value: "forward:", label: "forward:<dist> — In Front of Player" },
  { value: "actor:", label: "actor:<id> — Spawned Actor Cue" },
];

const STATIC_SPATIAL_TARGETS = new Set([
  "player",
  "impact",
  "lock",
  "locked",
  "lockon",
  "auto_target",
  "aim",
  "crosshair",
  "look",
  "aimed_enemy",
  "hit_targets",
  "hit_area",
  "targets",
  "nearest_enemy",
  "weapon_right",
  "weapon_left",
  "weapon",
  "world",
  "2d",
]);

/** @type {Record<string, string>} */
const TARGET_ALIAS_TO_CANONICAL = {
  locked: "lock",
  lockon: "lock",
  auto_target: "lock",
  aim: "lock",
  crosshair: "lock",
  look: "lock",
  aimed_enemy: "lock",
  hit_area: "hit_targets",
  weapon: "weapon_right",
};

/**
 * @param {unknown} raw
 * @returns {{ valid: boolean, mode: string, param: string, canonical?: string, error?: string }}
 */
export function validateCueTarget(raw) {
  if (raw === undefined || raw === null || String(raw).trim() === "") {
    return { valid: true, mode: "", param: "", canonical: "" };
  }
  const str = String(raw).trim();
  const lower = str.toLowerCase();

  if (STATIC_SPATIAL_TARGETS.has(lower)) {
    const canonical = TARGET_ALIAS_TO_CANONICAL[lower] || lower;
    return { valid: true, mode: canonical, param: "", canonical };
  }

  const fwdMatch = lower.match(/^forward:(-?\d+(?:\.\d+)?)$/);
  if (fwdMatch) {
    return { valid: true, mode: "forward:", param: fwdMatch[1], canonical: `forward:${fwdMatch[1]}` };
  }
  if (lower.startsWith("forward:")) {
    return {
      valid: false,
      mode: "forward:",
      param: str.slice(8),
      error: "forward:<dist> requires a valid number (e.g. forward:250).",
    };
  }

  const actorMatch = str.match(/^actor:([A-Za-z0-9_-]+)$/i);
  if (actorMatch) {
    return { valid: true, mode: "actor:", param: actorMatch[1], canonical: `actor:${actorMatch[1]}` };
  }
  if (lower.startsWith("actor:")) {
    return {
      valid: false,
      mode: "actor:",
      param: str.slice(6),
      error: "actor:<id> requires a non-empty cue ID (letters, numbers, _ or -).",
    };
  }

  return {
    valid: false,
    mode: "__invalid__",
    param: str,
    error: `Unknown target "${str}". Select a valid spatial target from the dropdown.`,
  };
}

/**
 * @param {Record<string, CustomSpell> | null | undefined} spellsMap
 * @returns {Array<{ spellId: string, cueIndex: number, target: unknown, message: string }>}
 */
export function validateSpellTargets(spellsMap: Record<string, any> | null | undefined) {
  const errors = [];
  if (!spellsMap || typeof spellsMap !== "object") return errors;
  for (const [spellId, def] of Object.entries(spellsMap)) {
    if (!def || !Array.isArray(def.cues)) continue;
    def.cues.forEach((cue, idx) => {
      if (!cue || cue.target === undefined || cue.target === null || String(cue.target).trim() === "") return;
      const res = validateCueTarget(cue.target);
      if (!res.valid) {
        errors.push({
          spellId,
          cueIndex: idx,
          target: cue.target,
          message: `Spell "${spellId}" cue #${idx + 1}: ${res.error}`,
        });
      }
    });
  }
  return errors;
}

/**
 * @param {string} type
 * @returns {TimelineCue}
 */
export function createDefaultCue(type) {
  switch (type) {
    case "vfx":
      return { type: "vfx", at: "@0.00", asset: "lightning", target: "impact", scale: 1.0, duration: 0.8 };
    case "sfx":
      return { type: "sfx", at: "@0.00", asset: "lightning", target: "player", volume: 1.0, pitch: 1.0 };
    case "stamina":
      return { type: "stamina", at: "@0.00", cost: 10 };
    case "surge":
      return { type: "surge", at: "@0.00", direction: "input", speed: 1400, liftZ: 0, duration: 0.25, gravityScale: 0.0, airOnly: true };
    case "spell":
      return { type: "spell", id: "proj", at: "@0.00", asset: "DA_Spell_Primary_Air_01", trackImpact: true, impactTimeout: 1.8 };
    case "custom_spell":
      return { type: "custom_spell", at: "@0.00", asset: "" };
    case "hit":
      return { type: "hit", at: "@0.10", target: "impact", radius: 350, damage: [65, 125], class: "Magical", force: 260 };
    case "chainstrike":
      return { type: "chainstrike", at: "@0.00", asset: "lightning", maxStrikes: 5, interval: 0.35, chainRadius: 650, damage: [65, 125], class: "Magical", sfx: "lightning" };
    case "anim":
    case "weaponAnim":
    case "targetAnim":
      return { type, at: "@0.00", asset: "AM_Spell_Primary_Air_01", rate: 1.0, slot: "FullBody" };
    default:
      return { type, at: "@0.00", asset: "" };
  }
}
