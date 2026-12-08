// Arcane Wilds - Detected Asset Catalog Store (Spells, VFX, SFX, Montages + Custom Spells)

const DEFAULT_CATEGORIES = ["Air", "Fire", "Water", "Earth", "Air_Wand", "Fire_Wand", "Water_Wand", "Earth_Wand", "AncientMagicks", "Custom"];

function normalizeGameVersion(v: any): string {
  return String(v || "").trim().toLowerCase();
}

function createEmptyCatalog(gameVersion = "unknown") {
  return {
    schemaVersion: 1,
    modVersion: "1.0.0",
    gameVersion,
    categories: [...DEFAULT_CATEGORIES],
    spells: [],
    vfx: [],
    sfx: [],
    montages: [],
  };
}

function normalizeCatalogDoc(rawCatalog: any) {
  return {
    schemaVersion: rawCatalog.schemaVersion || 1,
    modVersion: rawCatalog.modVersion || "1.0.0",
    gameVersion: normalizeGameVersion(rawCatalog.gameVersion) || "unknown",
    categories: Array.isArray(rawCatalog.categories) ? rawCatalog.categories : [],
    spells: Array.isArray(rawCatalog.spells) ? rawCatalog.spells : [],
    vfx: Array.isArray(rawCatalog.vfx) ? rawCatalog.vfx : [],
    sfx: Array.isArray(rawCatalog.sfx) ? rawCatalog.sfx : [],
    montages: Array.isArray(rawCatalog.montages) ? rawCatalog.montages : [],
  };
}

export class CatalogStore {
  catalog: any;
  detectedCatalog: any;
  fallbackSnapshots: Map<string, { version: string; label: string; catalog: any }>;
  selectedGameVersion: string;
  snapshotStatus: {
    mode: "detected" | "fallback" | "mismatch" | "empty";
    effectiveVersion: string;
    detectedVersion: string;
    selectedVersion: string;
    matched: boolean;
    message: string;
  };
  defaultSpells: Record<string, any>;
  userSpells: Record<string, any>;
  disabledDefaults: Set<string>;
  enabledDefaults: Set<string>;

  constructor() {
    this.catalog = createEmptyCatalog("unknown");
    this.detectedCatalog = null;
    this.fallbackSnapshots = new Map();
    this.selectedGameVersion = "auto";
    this.snapshotStatus = {
      mode: "empty",
      effectiveVersion: "unknown",
      detectedVersion: "",
      selectedVersion: "auto",
      matched: false,
      message: "No catalog loaded",
    };
    this.defaultSpells = {};
    this.userSpells = {};
    this.disabledDefaults = new Set();
    this.enabledDefaults = new Set();
  }

  setCatalog(rawCatalog) {
    if (!rawCatalog || typeof rawCatalog !== "object") return;
    this.detectedCatalog = normalizeCatalogDoc(rawCatalog);
    this._resolveActiveCatalog();
  }

  registerFallbackSnapshot(gameVersion: string, rawCatalog: any, label?: string) {
    const key = normalizeGameVersion(gameVersion || rawCatalog?.gameVersion);
    if (!key || key === "unknown" || !rawCatalog || typeof rawCatalog !== "object") return false;
    const normalized = normalizeCatalogDoc({ ...rawCatalog, gameVersion: key });
    this.fallbackSnapshots.set(key, {
      version: key,
      label: label || key,
      catalog: normalized,
    });
    this._resolveActiveCatalog();
    return true;
  }

  setSelectedGameVersion(version: string) {
    const norm = normalizeGameVersion(version);
    this.selectedGameVersion = norm || "auto";
    this._resolveActiveCatalog();
  }

  getAvailableGameVersions() {
    const seen = new Map<string, { version: string; label: string; hasFallback: boolean; isDetected: boolean }>();
    for (const [key, snap] of this.fallbackSnapshots.entries()) {
      seen.set(key, {
        version: key,
        label: snap.label,
        hasFallback: true,
        isDetected: false,
      });
    }
    const detVer = this.detectedCatalog?.gameVersion || "";
    if (detVer && detVer !== "unknown") {
      const existing = seen.get(detVer);
      if (existing) {
        existing.isDetected = true;
      } else {
        seen.set(detVer, {
          version: detVer,
          label: detVer,
          hasFallback: false,
          isDetected: true,
        });
      }
    }
    return [...seen.values()].sort((a, b) => a.version.localeCompare(b.version));
  }

  getSnapshotStatus() {
    return {
      ...this.snapshotStatus,
      availableVersions: this.getAvailableGameVersions(),
    };
  }

  _resolveActiveCatalog() {
    const detVer = this.detectedCatalog?.gameVersion || "";
    const sel = this.selectedGameVersion || "auto";

    if (sel === "auto") {
      if (this.detectedCatalog) {
        this.catalog = this.detectedCatalog;
        const effective = detVer || "unknown";
        const hasMatchingSnap = effective !== "unknown" && this.fallbackSnapshots.has(effective);
        this.snapshotStatus = {
          mode: "detected",
          effectiveVersion: effective,
          detectedVersion: detVer,
          selectedVersion: "auto",
          matched: true,
          message: hasMatchingSnap
            ? `Detected (${effective}) — snapshot matched`
            : `Detected (${effective})`,
        };
        return;
      }
      this.catalog = createEmptyCatalog("unknown");
      this.snapshotStatus = {
        mode: "empty",
        effectiveVersion: "unknown",
        detectedVersion: "",
        selectedVersion: "auto",
        matched: false,
        message: "No detected catalog — pick a game version snapshot",
      };
      return;
    }

    // Explicit game version selected: prefer live detected catalog if its version matches
    if (this.detectedCatalog && detVer === sel) {
      this.catalog = this.detectedCatalog;
      this.snapshotStatus = {
        mode: "detected",
        effectiveVersion: sel,
        detectedVersion: detVer,
        selectedVersion: sel,
        matched: true,
        message: `Live detected catalog (${sel})`,
      };
      return;
    }

    // Otherwise ONLY resolve fallback if a snapshot exists for this exact game version
    const snap = this.fallbackSnapshots.get(sel);
    if (snap) {
      this.catalog = snap.catalog;
      this.snapshotStatus = {
        mode: "fallback",
        effectiveVersion: sel,
        detectedVersion: detVer,
        selectedVersion: sel,
        matched: true,
        message: `Fallback snapshot (${snap.label})`,
      };
      return;
    }

    this.catalog = createEmptyCatalog(sel);
    this.snapshotStatus = {
      mode: "mismatch",
      effectiveVersion: sel,
      detectedVersion: detVer,
      selectedVersion: sel,
      matched: false,
      message: `No fallback snapshot for '${sel}' (cross-version fallbacks blocked)`,
    };
  }

  setSpellLayers(defaultSpells, userSpells, disabledDefaults = [], enabledDefaults = []) {
    this.defaultSpells = defaultSpells && typeof defaultSpells === "object" ? defaultSpells : {};
    this.userSpells = userSpells && typeof userSpells === "object" ? userSpells : {};
    this.disabledDefaults = new Set((disabledDefaults || []).map((s) => String(s).toLowerCase()));
    this.enabledDefaults = new Set((enabledDefaults || []).map((s) => String(s).toLowerCase()));
  }

  getActiveCustomSpellsMap() {
    const merged = {};
    for (const [id, def] of Object.entries(this.defaultSpells)) {
      const k = id.toLowerCase();
      const active = this.disabledDefaults.has(k)
        ? false
        : this.enabledDefaults.has(k)
          ? true
          : def?.enabled !== false;
      if (active) {
        merged[id] = { ...def, _layer: "Built-in" };
      }
    }
    for (const [id, def] of Object.entries(this.userSpells)) {
      if (!this.defaultSpells[id] && def?.enabled !== false) {
        merged[id] = { ...def, _layer: "My Spell" };
      }
    }
    return merged;
  }

  getStats() {
    const activeCustom = Object.keys(this.getActiveCustomSpellsMap()).length;
    return {
      spells: this.catalog.spells.length + activeCustom,
      detectedSpells: this.catalog.spells.length,
      customSpells: activeCustom,
      vfx: this.catalog.vfx.length,
      sfx: this.catalog.sfx.length,
      montages: this.catalog.montages.length,
    };
  }

  getCategoryOptions() {
    const set = new Set(["Air", "Fire", "Water", "Earth", "Air_Wand", "Fire_Wand", "Water_Wand", "Earth_Wand", "AncientMagicks", "Custom"]);
    for (const c of this.catalog.categories) {
      if (c) set.add(c);
    }
    for (const sp of Object.values(this.getActiveCustomSpellsMap()) as any[]) {
      if (sp?.category) set.add(sp.category);
    }
    return [...set].sort((a, b) => a.localeCompare(b)).map((c) => ({
      value: c,
      label: c,
      badge: "Category",
      sub: "",
    }));
  }

  /**
   * Options for combo stage spell dropdowns (optionally prioritized by category).
   * Includes friendly aliases, detected DA_Spell_* assets, active built-in spells, and user spells.
   */
  getComboSpellOptions(category = "") {
    const catLower = (category || "").trim().toLowerCase();
    const options = [];
    const seen = new Set();

    const push = (opt) => {
      const key = `${opt.value.toLowerCase()}|${opt.badge}`;
      if (seen.has(key)) return;
      seen.add(key);
      options.push(opt);
    };

    // 1. Active Built-in & User custom spells
    for (const [id, def] of Object.entries(this.getActiveCustomSpellsMap()) as Array<[string, any]>) {
      push({
        value: id,
        label: def?.displayName ? `${id} (${def.displayName})` : id,
        badge: def._layer || "Custom",
        sub: def?.category ? `Category: ${def.category}` : "Custom Spell",
        priority: def._layer === "My Spell" ? 0.8 : 1,
      });
    }

    // 2. Detected spells (category matches first, then others)
    for (const sp of this.catalog.spells) {
      const spCatLower = (sp.category || "").toLowerCase();
      const matchesCat = catLower && spCatLower === catLower;
      const priority = matchesCat ? 0 : 2;
      const aliases = Array.isArray(sp.aliases) ? sp.aliases : [];

      for (const al of aliases) {
        push({
          value: al,
          label: al,
          badge: sp.category || "Alias",
          sub: sp.shortName,
          priority,
        });
      }

      push({
        value: sp.shortName,
        label: sp.shortName,
        badge: sp.category || "Spell",
        sub: aliases.length ? `Aliases: ${aliases.join(", ")}` : (sp.montage || ""),
        priority: priority + 0.5,
      });
    }

    options.sort((a, b) => (a.priority - b.priority) || a.label.localeCompare(b.label));
    return options;
  }

  getDetectedSpellOptions(includeNone = false) {
    const opts = [];
    if (includeNone) {
      opts.push({
        value: "",
        label: "(None — Pure Custom / Timeline Spell)",
        badge: "None",
        sub: "baseSpell: null",
      });
    }
    for (const sp of this.catalog.spells) {
      opts.push({
        value: sp.shortName,
        label: sp.shortName,
        badge: sp.category || "Spell",
        sub: sp.aliases?.length ? `Aliases: ${sp.aliases.join(", ")}` : (sp.fullName || ""),
      });
    }
    return opts;
  }

  getVfxOptions() {
    const opts = [];
    const seen = new Set();
    const push = (o) => {
      const k = o.value.toLowerCase();
      if (seen.has(k)) return;
      seen.add(k);
      opts.push(o);
    };

    // Built-in helpful keywords
    for (const kw of ["lightning", "fire", "water", "air", "earth"]) {
      push({ value: kw, label: kw, badge: "Keyword", sub: `Dynamic keyword lookup: '${kw}'` });
    }

    for (const v of this.catalog.vfx) {
      if (Array.isArray(v.aliases)) {
        for (const al of v.aliases) {
          push({ value: al, label: al, badge: "VFX Alias", sub: v.path });
        }
      }
      push({
        value: v.path,
        label: v.shortName,
        badge: v.kind || "VFX",
        sub: v.path,
      });
    }
    return opts;
  }

  getSfxOptions() {
    const opts = [];
    const seen = new Set();
    const push = (o) => {
      const k = o.value.toLowerCase();
      if (seen.has(k)) return;
      seen.add(k);
      opts.push(o);
    };

    for (const kw of ["lightning", "explosion", "impact", "whoosh"]) {
      push({ value: kw, label: kw, badge: "Keyword", sub: `Dynamic keyword lookup: '${kw}'` });
    }

    for (const s of this.catalog.sfx) {
      if (Array.isArray(s.aliases)) {
        for (const al of s.aliases) {
          push({ value: al, label: al, badge: "SFX Alias", sub: s.path });
        }
      }
      push({
        value: s.path,
        label: s.shortName,
        badge: s.kind || "SFX",
        sub: s.path,
      });
    }
    return opts;
  }

  getMontageOptions() {
    return this.catalog.montages.map((m) => ({
      value: m.shortName,
      label: m.shortName,
      badge: "Montage",
      sub: m.path !== m.shortName ? m.path : "",
    }));
  }
}
