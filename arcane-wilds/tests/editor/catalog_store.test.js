import { describe, it, expect, beforeEach } from "vitest";
import { CatalogStore } from "../../ue4ss/Mods/ArcaneWilds/editor/src/catalog_store.js";

describe("CatalogStore", () => {
  let store;

  beforeEach(() => {
    store = new CatalogStore();
  });

  it("initializes with default catalog and empty spell layers", () => {
    const stats = store.getStats();
    expect(stats).toEqual({
      spells: 0,
      detectedSpells: 0,
      customSpells: 0,
      vfx: 0,
      sfx: 0,
      montages: 0,
    });
    expect(store.catalog.categories).toContain("Air");
    expect(store.catalog.categories).toContain("Custom");
  });

  it("ignores invalid rawCatalog in setCatalog and fills defaults for partial objects", () => {
    store.setCatalog(null);
    store.setCatalog("invalid");
    expect(store.catalog.schemaVersion).toBe(1);

    store.setCatalog({});
    expect(store.catalog).toEqual({
      schemaVersion: 1,
      modVersion: "1.0.0",
      gameVersion: "unknown",
      categories: [],
      spells: [],
      vfx: [],
      sfx: [],
      montages: [],
    });

    store.setCatalog({
      schemaVersion: 2,
      modVersion: "2.3.0",
      categories: ["Void", ""],
      spells: [{ shortName: "DA_Spell_AirBolt", category: "Air", aliases: ["air_bolt"] }],
      vfx: [{ shortName: "NS_Lightning", path: "/Game/VFX/NS_Lightning", kind: "Niagara" }],
      sfx: [{ shortName: "SFX_Zap", path: "/Game/SFX/SFX_Zap", kind: "SoundCue" }],
      montages: [{ shortName: "AM_Cast", path: "/Game/Anim/AM_Cast" }],
    });
    expect(store.catalog.schemaVersion).toBe(2);
    expect(store.catalog.modVersion).toBe("2.3.0");
    expect(store.getStats()).toEqual({
      spells: 1,
      detectedSpells: 1,
      customSpells: 0,
      vfx: 1,
      sfx: 1,
      montages: 1,
    });
  });

  it("computes active custom spells across default/user layers with disabledDefaults and enabledDefaults", () => {
    // Non-object inputs fall back safely
    store.setSpellLayers(null, null, null, null);
    expect(store.getActiveCustomSpellsMap()).toEqual({});

    store.setSpellLayers(
      {
        DefaultEnabled: { displayName: "Default Enabled", category: "Air" },
        DefaultDisabledByFlag: { displayName: "Flag Off", enabled: false, category: "Fire" },
        DefaultForceDisabled: { displayName: "Force Off", enabled: true },
        DefaultForceEnabled: { displayName: "Force On", enabled: false, category: "Earth" },
      },
      {
        MyCustomSpell: { displayName: "My Custom", category: "Shadow" },
        MyDisabledSpell: { displayName: "Off", enabled: false },
        DefaultEnabled: { displayName: "Shadowed By Default" },
      },
      ["defaultforcedisabled"],
      ["defaultforceenabled"]
    );

    const active = store.getActiveCustomSpellsMap();
    expect(Object.keys(active).sort()).toEqual([
      "DefaultEnabled",
      "DefaultForceEnabled",
      "MyCustomSpell",
    ]);
    expect(active.DefaultEnabled._layer).toBe("Built-in");
    expect(active.DefaultForceEnabled._layer).toBe("Built-in");
    expect(active.MyCustomSpell._layer).toBe("My Spell");
    expect(store.getStats().customSpells).toBe(3);
  });

  it("merges and sorts category options from defaults, catalog, and active custom spells", () => {
    store.setCatalog({ categories: ["Necromancy", "", null] });
    store.setSpellLayers(
      { S1: { category: "Astral" }, S2: {} },
      { U1: { category: "Blood" } }
    );

    const cats = store.getCategoryOptions();
    const values = cats.map((c) => c.value);
    expect(values).toContain("Air");
    expect(values).toContain("Necromancy");
    expect(values).toContain("Astral");
    expect(values).toContain("Blood");
    expect(cats[0].badge).toBe("Category");
    expect(cats[0].sub).toBe("");
    // Sorted alphabetically
    const sorted = [...values].sort((a, b) => a.localeCompare(b));
    expect(values).toEqual(sorted);
  });

  it("builds prioritized and deduplicated combo spell options", () => {
    store.setCatalog({
      spells: [
        {
          shortName: "DA_Spell_FireStrike",
          category: "Fire",
          aliases: ["fire_strike", "fire_strike"],
          montage: "AM_Fire",
        },
        {
          shortName: "DA_Spell_AirBolt",
          category: "Air",
          aliases: ["air_bolt"],
        },
        {
          shortName: "DA_Spell_NoCat",
          montage: "AM_NoCat",
        },
        {
          shortName: "DA_Spell_Bare",
        },
      ],
    });
    store.setSpellLayers(
      {
        BuiltInBolt: { displayName: "Built-In Bolt", category: "Air" },
        BuiltInNoDisplay: {},
      },
      {
        MyBolt: { displayName: "My Bolt", category: "Fire" },
      }
    );

    const opts = store.getComboSpellOptions("Fire");
    // Priority 0: Fire aliases
    expect(opts[0].value).toBe("fire_strike");
    expect(opts[0].badge).toBe("Fire");
    // Priority 0.5: Fire shortName
    expect(opts[1].value).toBe("DA_Spell_FireStrike");
    expect(opts[1].sub).toContain("Aliases: fire_strike");
    // Priority 0.8: My Spell
    expect(opts[2].value).toBe("MyBolt");
    expect(opts[2].label).toBe("MyBolt (My Bolt)");
    expect(opts[2].badge).toBe("My Spell");
    // Priority 1: Built-in spells
    const builtIn = opts.find((o) => o.value === "BuiltInBolt");
    expect(builtIn.badge).toBe("Built-in");
    expect(builtIn.sub).toBe("Category: Air");
    const builtInNoDisp = opts.find((o) => o.value === "BuiltInNoDisplay");
    expect(builtInNoDisp.label).toBe("BuiltInNoDisplay");
    expect(builtInNoDisp.sub).toBe("Custom Spell");
    // Non-matching category spells have priority 2 / 2.5
    const noCat = opts.find((o) => o.value === "DA_Spell_NoCat");
    expect(noCat.badge).toBe("Spell");
    expect(noCat.sub).toBe("AM_NoCat");
    const bare = opts.find((o) => o.value === "DA_Spell_Bare");
    expect(bare.sub).toBe("");
    // Duplicate alias was deduplicated
    expect(opts.filter((o) => o.value === "fire_strike").length).toBe(1);
  });

  it("builds detected spell options with and without the None entry", () => {
    store.setCatalog({
      spells: [
        { shortName: "DA_Spell_A", category: "Air", aliases: ["a1", "a2"] },
        { shortName: "DA_Spell_B", fullName: "/Game/DA_Spell_B" },
        { shortName: "DA_Spell_C" },
      ],
    });

    const withoutNone = store.getDetectedSpellOptions(false);
    expect(withoutNone.length).toBe(3);
    expect(withoutNone[0].sub).toBe("Aliases: a1, a2");
    expect(withoutNone[1].badge).toBe("Spell");
    expect(withoutNone[1].sub).toBe("/Game/DA_Spell_B");
    expect(withoutNone[2].sub).toBe("");

    const withNone = store.getDetectedSpellOptions(true);
    expect(withNone.length).toBe(4);
    expect(withNone[0].value).toBe("");
    expect(withNone[0].badge).toBe("None");
  });

  it("builds VFX and SFX options with built-in keywords, aliases, fallbacks, and deduplication", () => {
    store.setCatalog({
      vfx: [
        {
          shortName: "NS_Spark",
          path: "/Game/VFX/NS_Spark",
          kind: "Niagara",
          aliases: ["lightning", "spark_vfx"],
        },
        {
          shortName: "PS_Smoke",
          path: "/Game/VFX/PS_Smoke",
        },
        {
          shortName: "PS_Smoke_Dup",
          path: "/game/vfx/ps_smoke",
        },
      ],
      sfx: [
        {
          shortName: "SFX_Boom",
          path: "/Game/SFX/SFX_Boom",
          kind: "SoundWave",
          aliases: ["explosion", "boom_sfx"],
        },
        {
          shortName: "SFX_Hum",
          path: "/Game/SFX/SFX_Hum",
        },
      ],
    });

    const vfx = store.getVfxOptions();
    expect(vfx.slice(0, 5).map((o) => o.value)).toEqual(["lightning", "fire", "water", "air", "earth"]);
    expect(vfx.filter((o) => o.value.toLowerCase() === "lightning").length).toBe(1);
    expect(vfx.find((o) => o.value === "spark_vfx").badge).toBe("VFX Alias");
    expect(vfx.find((o) => o.value === "/Game/VFX/NS_Spark").badge).toBe("Niagara");
    expect(vfx.find((o) => o.value === "/Game/VFX/PS_Smoke").badge).toBe("VFX");
    expect(vfx.filter((o) => o.value.toLowerCase() === "/game/vfx/ps_smoke").length).toBe(1);

    const sfx = store.getSfxOptions();
    expect(sfx.slice(0, 4).map((o) => o.value)).toEqual(["lightning", "explosion", "impact", "whoosh"]);
    expect(sfx.filter((o) => o.value.toLowerCase() === "explosion").length).toBe(1);
    expect(sfx.find((o) => o.value === "boom_sfx").badge).toBe("SFX Alias");
    expect(sfx.find((o) => o.value === "/Game/SFX/SFX_Boom").badge).toBe("SoundWave");
    expect(sfx.find((o) => o.value === "/Game/SFX/SFX_Hum").badge).toBe("SFX");
  });

  it("builds montage options with path sub-label only when distinct from shortName", () => {
    store.setCatalog({
      montages: [
        { shortName: "AM_Cast", path: "/Game/Anim/AM_Cast" },
        { shortName: "AM_Same", path: "AM_Same" },
      ],
    });

    const montages = store.getMontageOptions();
    expect(montages).toEqual([
      { value: "AM_Cast", label: "AM_Cast", badge: "Montage", sub: "/Game/Anim/AM_Cast" },
      { value: "AM_Same", label: "AM_Same", badge: "Montage", sub: "" },
    ]);
  });

  it("gates fallback snapshots strictly by game version and supports manual version selection", () => {
    // Invalid registrations are rejected
    expect(store.registerFallbackSnapshot("", { spells: [] })).toBe(false);
    expect(store.registerFallbackSnapshot("unknown", { spells: [] })).toBe(false);
    expect(store.registerFallbackSnapshot("luminance", null)).toBe(false);

    // Register pre-luminance fallback snapshot
    expect(
      store.registerFallbackSnapshot(
        "pre-luminance",
        {
          spells: [{ shortName: "DA_Spell_Old", category: "Air" }],
        },
        "Pre-Luminance"
      )
    ).toBe(true);

    // In auto mode with no detected catalog, does NOT blindly serve a fallback snapshot
    let status = store.getSnapshotStatus();
    expect(status.mode).toBe("empty");
    expect(status.matched).toBe(false);
    expect(store.getStats().detectedSpells).toBe(0);

    // Selecting matching snapshot resolves its fallback assets
    store.setSelectedGameVersion("pre-luminance");
    status = store.getSnapshotStatus();
    expect(status.mode).toBe("fallback");
    expect(status.matched).toBe(true);
    expect(store.getStats().detectedSpells).toBe(1);

    // Selecting an un-snapshotted version blocks cross-version fallbacks
    store.setSelectedGameVersion("luminance");
    status = store.getSnapshotStatus();
    expect(status.mode).toBe("mismatch");
    expect(status.matched).toBe(false);
    expect(store.getStats().detectedSpells).toBe(0);

    // Loading live detected catalog for luminance satisfies both explicit luminance and auto modes
    store.setCatalog({
      gameVersion: "luminance",
      spells: [{ shortName: "DA_Ability_New", category: "Air" }],
    });
    status = store.getSnapshotStatus();
    expect(status.mode).toBe("detected");
    expect(status.matched).toBe(true);
    expect(store.getStats().detectedSpells).toBe(1);

    // Switching back to auto uses live detected catalog and reports available versions
    store.setSelectedGameVersion("auto");
    status = store.getSnapshotStatus();
    expect(status.mode).toBe("detected");
    expect(status.effectiveVersion).toBe("luminance");
    expect(status.availableVersions.map((v) => v.version)).toEqual(["luminance", "pre-luminance"]);
    expect(status.availableVersions.find((v) => v.version === "luminance").isDetected).toBe(true);
    expect(status.availableVersions.find((v) => v.version === "pre-luminance").hasFallback).toBe(true);

    // Registering a luminance fallback snapshot marks auto mode as snapshot-matched
    store.registerFallbackSnapshot("luminance", { spells: [{ shortName: "DA_Snap", category: "Air" }] });
    status = store.getSnapshotStatus();
    expect(status.message).toContain("snapshot matched");
  });
});
