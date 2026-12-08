import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "happy-dom",
    include: ["arcane-wilds/tests/editor/**/*.test.js"],
    coverage: {
      provider: "v8",
      reporter: ["text", "lcov", "json-summary"],
      include: ["arcane-wilds/ue4ss/Mods/ArcaneWilds/editor/src/**/*.ts"],
      exclude: ["arcane-wilds/ue4ss/Mods/ArcaneWilds/editor/src/types.ts"],
      thresholds: {
        perFile: true,
        lines: 90,
        functions: 90,
        statements: 90,
        branches: 90,
      },
    },
  },
});
