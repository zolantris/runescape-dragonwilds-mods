import { describe, it, expect } from "vitest";
import {
  MOD_SCHEMA_VERSION,
  CURRENT_VERSIONS,
  FORMAT_IDS,
  stripJsonc,
  parseJsonc,
  readVersion,
  detectKind,
  migrateDocument,
  buildExportEnvelope,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/schema_migrator.js";

describe("schema_migrator", () => {
  describe("stripJsonc & parseJsonc", () => {
    it("strips UTF-8 BOM, line comments, block comments, and trailing commas", () => {
      const raw = `\uFEFF{
        // line comment
        "url": "https://example.com//not-a-comment",
        "escaped": "quote \\" and /* not comment */ and ,}",
        /* block
           comment */
        "arr": [1, 2, ],
      }// trailing comment at EOF`;

      const parsed = parseJsonc(raw);
      expect(parsed).toEqual({
        url: "https://example.com//not-a-comment",
        escaped: 'quote " and /* not comment */ and ,}',
        arr: [1, 2],
      });
    });

    it("handles null/undefined input in stripJsonc", () => {
      expect(stripJsonc(null)).toBe("");
      expect(stripJsonc(undefined)).toBe("");
    });

    it("throws on unterminated block comment", () => {
      expect(() => stripJsonc('{ "a": 1 /* unterminated')).toThrow(
        "Unterminated block comment in JSON"
      );
    });
  });

  describe("readVersion", () => {
    it("rejects non-objects", () => {
      expect(readVersion(null)).toEqual({
        version: null,
        error: "Document must be a JSON object.",
      });
      expect(readVersion("str")).toEqual({
        version: null,
        error: "Document must be a JSON object.",
      });
    });

    it("defaults missing or null schemaVersion to 0", () => {
      expect(readVersion({})).toEqual({ version: 0, error: null });
      expect(readVersion({ schemaVersion: null })).toEqual({ version: 0, error: null });
    });

    it("rejects invalid schemaVersion values", () => {
      expect(readVersion({ schemaVersion: "1" }).error).toContain("Invalid 'schemaVersion'");
      expect(readVersion({ schemaVersion: 1.5 }).error).toContain("Invalid 'schemaVersion'");
      expect(readVersion({ schemaVersion: -1 }).error).toContain("Invalid 'schemaVersion'");
    });

    it("accepts valid non-negative integer schemaVersion", () => {
      expect(readVersion({ schemaVersion: 0 })).toEqual({ version: 0, error: null });
      expect(readVersion({ schemaVersion: 1 })).toEqual({ version: 1, error: null });
    });
  });

  describe("detectKind", () => {
    it("returns null for non-objects or unrecognized shapes", () => {
      expect(detectKind(null)).toBeNull();
      expect(detectKind(42)).toBeNull();
      expect(detectKind({ foo: "bar" })).toBeNull();
    });

    it("detects every kind via explicit format field", () => {
      for (const [kind, fmt] of Object.entries(FORMAT_IDS)) {
        expect(detectKind({ format: fmt })).toBe(kind);
      }
      // Legacy utility speeds format alias
      expect(detectKind({ format: "arcane-wilds.user_utility_speeds" })).toBe("user_utility_spells");
    });

    it("detects kinds structurally when format is absent or unknown", () => {
      expect(detectKind({ format: "unknown", spells: {}, rules: [] })).toBe("bundle");
      expect(detectKind({ bindings: [] })).toBe("user_quick_cast");
      expect(detectKind({ speeds: { A: 1.2 } })).toBe("user_utility_spells");
      expect(detectKind({ vfx: [] })).toBe("detected_catalog");
      expect(detectKind({ sfx: [] })).toBe("detected_catalog");
      expect(detectKind({ categories: [] })).toBe("detected_catalog");
      expect(detectKind({ disabledDefaults: [], spells: {} })).toBe("user_spells");
      expect(detectKind({ disabledDefaultIds: [], rules: [] })).toBe("user_combos");
      expect(detectKind({ disableAllDefaults: false, rules: [] })).toBe("user_combos");
      expect(detectKind({ spells: {} })).toBe("custom_spells");
      expect(detectKind({ rules: [] })).toBe("combo_rules");
      expect(detectKind([{ id: "r1" }])).toBe("combo_rules");
    });
  });

  describe("migrateDocument", () => {
    it("returns errors for unknown kind, invalid version, newer version, and missing migration step", () => {
      expect(migrateDocument("nonexistent", {}).error).toContain("Unknown schema kind");
      expect(migrateDocument("custom_spells", null).error).toContain("must be a JSON object");
      expect(migrateDocument("custom_spells", { schemaVersion: 99 }).error).toContain("newer than supported");
      // user_utility_spells has no v0->v1 migration step
      expect(migrateDocument("user_utility_spells", { speeds: {} }).error).toContain(
        "Missing migration step"
      );
    });

    it("returns a cloned document with no notes when already at current version", () => {
      const input = { schemaVersion: MOD_SCHEMA_VERSION, spells: { A: { dmg: 10 } } };
      const res = migrateDocument("custom_spells", input);
      expect(res.error).toBeNull();
      expect(res.notes).toEqual([]);
      expect(res.fromVersion).toBe(1);
      expect(res.toVersion).toBe(1);
      expect(res.doc).toEqual(input);
      expect(res.doc).not.toBe(input);
    });

    it("migrates all v0 document kinds to v1", () => {
      // custom_spells (with and without spells)
      const cs1 = migrateDocument("custom_spells", { spells: { S1: {} } });
      expect(cs1.doc.schemaVersion).toBe(1);
      expect(cs1.doc.$schema).toBe("./schemas/custom_spells.schema.json");
      expect(cs1.notes.length).toBe(1);

      const cs2 = migrateDocument("custom_spells", { $schema: "custom", spells: "bad" });
      expect(cs2.doc.$schema).toBe("custom");
      expect(cs2.doc.spells).toEqual({});

      // combo_rules (array form & object form)
      const crArr = migrateDocument("combo_rules", [{ id: "r1" }]);
      expect(crArr.doc.rules).toEqual([{ id: "r1" }]);
      expect(crArr.doc.schemaVersion).toBe(1);

      const crObj = migrateDocument("combo_rules", { rules: "bad" });
      expect(crObj.doc.rules).toEqual([]);
      expect(crObj.doc.schemaVersion).toBe(1);

      // detected_catalog
      const cat = migrateDocument("detected_catalog", { vfx: [] });
      expect(cat.doc.format).toBe(FORMAT_IDS.detected_catalog);
      expect(cat.doc.schemaVersion).toBe(1);

      // bundle
      const bun = migrateDocument("bundle", { spells: {}, rules: [] });
      expect(bun.doc.format).toBe(FORMAT_IDS.bundle);
      expect(bun.doc.schemaVersion).toBe(1);

      // user_spells
      const us = migrateDocument("user_spells", {});
      expect(us.doc.format).toBe(FORMAT_IDS.user_spells);
      expect(us.doc.disabledDefaults).toEqual([]);
      expect(us.doc.spells).toEqual({});

      // user_combos
      const uc = migrateDocument("user_combos", { disableAllDefaults: 1 });
      expect(uc.doc.format).toBe(FORMAT_IDS.user_combos);
      expect(uc.doc.disableAllDefaults).toBe(true);
      expect(uc.doc.disabledDefaultIds).toEqual([]);
      expect(uc.doc.rules).toEqual([]);

      // user_quick_cast
      const uqc1 = migrateDocument("user_quick_cast", {});
      expect(uqc1.doc.overrideDefaults).toBe(true);
      expect(uqc1.doc.bindings).toEqual([]);

      const uqc2 = migrateDocument("user_quick_cast", { overrideDefaults: false, bindings: [{ key: "1" }] });
      expect(uqc2.doc.overrideDefaults).toBe(false);
      expect(uqc2.doc.bindings).toEqual([{ key: "1" }]);
    });
  });

  describe("buildExportEnvelope", () => {
    it("builds envelopes for all supported export kinds and throws on unsupported kind", () => {
      const cs = buildExportEnvelope("custom_spells", { S1: {} }, "2.0.0");
      expect(cs.schemaVersion).toBe(CURRENT_VERSIONS.custom_spells);
      expect(cs.format).toBe(FORMAT_IDS.custom_spells);
      expect(cs.modVersion).toBe("2.0.0");
      expect(cs.spells).toEqual({ S1: {} });

      const us = buildExportEnvelope("user_spells", {});
      expect(us.disabledDefaults).toEqual([]);
      expect(us.spells).toEqual({});
      expect(us.modVersion).toBe("1.0.0");

      const cr = buildExportEnvelope("combo_rules", [{ id: "r1" }]);
      expect(cr.rules).toEqual([{ id: "r1" }]);

      const uc = buildExportEnvelope("user_combos", { disableAllDefaults: true });
      expect(uc.disableAllDefaults).toBe(true);
      expect(uc.disabledDefaultIds).toEqual([]);
      expect(uc.rules).toEqual([]);

      const uqc = buildExportEnvelope("user_quick_cast", { overrideDefaults: false });
      expect(uqc.overrideDefaults).toBe(false);
      expect(uqc.bindings).toEqual([]);

      const uus = buildExportEnvelope("user_utility_spells", {});
      expect(uus.globalSpeed).toBe(1.0);
      expect(uus.speeds).toEqual({});
      expect(uus.effectSpeeds).toEqual({});

      const bun = buildExportEnvelope("bundle", {
        spells: { S1: {} },
        rules: [{ id: "r1" }],
        quickCast: { bindings: [] },
        utilitySpells: { speeds: {} },
        modConfig: { debug: true },
        quickCastPresets: [{ name: "P1" }],
      });
      expect(bun.format).toBe(FORMAT_IDS.bundle);
      expect(bun.quickCast).toEqual({ bindings: [] });
      expect(bun.modConfig).toEqual({ debug: true });

      const bunMin = buildExportEnvelope("bundle", {});
      expect(bunMin.disabledDefaults).toEqual([]);
      expect(bunMin.quickCast).toBeUndefined();

      expect(() => buildExportEnvelope("detected_catalog", {})).toThrow(
        "Unsupported export kind: detected_catalog"
      );
    });
  });
});
