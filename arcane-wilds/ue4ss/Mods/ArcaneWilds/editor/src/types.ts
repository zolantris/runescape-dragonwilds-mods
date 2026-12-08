// Shared TypeScript definitions for Arcane Wilds Spell Studio (zero-build checkJs / JSDoc).
// Mirrors arcane-wilds/ue4ss/Mods/ArcaneWilds/schemas/*.schema.json.

export type Vec3 =
  | number
  | [number]
  | [number, number]
  | [number, number, number]
  | { x?: number; y?: number; z?: number }
  | string;

export type Rot3 =
  | number
  | [number]
  | [number, number]
  | [number, number, number]
  | { pitch?: number; yaw?: number; roll?: number }
  | string;

export type DamageRange =
  | number
  | [number, number]
  | { min: number; max: number }
  | string;

export type CueTiming =
  | string
  | number
  | {
      mode?: "abs" | "sync_start" | "after_end";
      after?: string;
      syncWith?: string;
      offset?: number;
    };

export type SpawnPattern =
  | string
  | {
      kind: "point" | "ring" | "line" | "arc";
      count?: number;
      radius?: number;
      step?: number;
      arcDeg?: number;
    };

export interface DirectionalMap {
  forward?: string;
  back?: string;
  right?: string;
  left?: string;
  default?: string;
}

export interface RuneCostEntry {
  type: string;
  count?: number;
}

export type RuneCost = string | null | RuneCostEntry | Array<string | RuneCostEntry>;

export interface TimelineCue {
  type: string;
  id?: string;
  at?: CueTiming;
  duration?: number;
  delay?: number;
  pattern?: SpawnPattern;
  offset?: Vec3;
  rotation?: Rot3;
  scale?: Vec3;
  damage?: DamageRange;
  [key: string]: unknown;
}

export interface CustomSpell {
  name?: string;
  description?: string;
  category?: string;
  baseSpell?: string | null;
  suppressBaseSpell?: boolean;
  speed?: number;
  clamp?: boolean;
  runeCost?: RuneCost;
  runeCosts?: Array<string | RuneCostEntry>;
  runeCount?: number;
  requiredMagicLevel?: number;
  requiredSkill?: string;
  unlockedByDefault?: boolean;
  scaleWithStaff?: boolean;
  damageScaling?: "full" | "staff" | "magic" | "none";
  staffBaselineTier?: number;
  staffDamageMultiplier?: number;
  timeline?: TimelineCue[];
  cues?: TimelineCue[];
  [key: string]: unknown;
}

export interface ComboStage {
  category?: string;
  spells?: string[];
  spell?: string;
  speed?: number;
  enabled?: boolean;
}

export interface ComboRule {
  id?: string;
  name?: string;
  description?: string;
  enabled?: boolean;
  weight?: number;
  stages?: ComboStage[];
  chain?: string;
}

export type QuickCastModifier = "BLOCK" | "RUN" | "SECONDARY" | "SHIFT" | "ALT" | "CTRL" | "NONE";
export type QuickCastControllerModifier =
  | ""
  | "BLOCK"
  | "RUN"
  | "SECONDARY"
  | "GP_L3"
  | "GP_R3"
  | "GP_LT"
  | "GP_LB"
  | "GP_RB"
  | "GP_RT"
  | "NONE";

export interface QuickCastUpgrade {
  target: string;
  requiredMagicLevel?: number;
  skill?: string;
}

export interface QuickCastBinding {
  id?: string;
  enabled?: boolean;
  modifier?: QuickCastModifier;
  controllerModifier?: QuickCastControllerModifier;
  keys: string[];
  target: string;
  upgrades?: QuickCastUpgrade[];
}

export interface EditorState {
  connected: boolean;
  modVersion: string;
  userDir: string;
  activeTab: string;
  defaults: {
    spells: Record<string, CustomSpell>;
    rules: ComboRule[];
    quickCast: QuickCastBinding[];
  };
  userSpells: Record<string, unknown>;
  [key: string]: unknown;
}
