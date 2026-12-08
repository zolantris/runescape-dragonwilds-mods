import { describe, it, expect, vi } from "vitest";
import {
  formatVecOrNum,
  parseVecOrNum,
  parseVec3,
  makeNumberField,
  makeSpatialTargetField,
  makeSelectField,
  escapeHtml,
} from "../../ue4ss/Mods/ArcaneWilds/editor/src/spells/spell_fields.js";

describe("spell_fields.js", () => {
  it("formats and parses vectors and numbers across edge cases", () => {
    expect(formatVecOrNum(null)).toBe("");
    expect(formatVecOrNum(undefined)).toBe("");
    expect(formatVecOrNum([1, 2, 3])).toBe("1, 2, 3");
    expect(formatVecOrNum(42)).toBe("42");

    expect(parseVecOrNum("")).toBeUndefined();
    expect(parseVecOrNum("abc")).toBeUndefined();
    expect(parseVecOrNum("1, 2, 3")).toEqual([1, 2, 3]);
    expect(parseVecOrNum("a, b")).toBeUndefined();
    expect(parseVecOrNum("2.5")).toBe(2.5);

    expect(parseVec3("")).toBeUndefined();
    expect(parseVec3("1, x, 3")).toBeUndefined();
    expect(parseVec3("10, 20")).toEqual([10, 20, 0]);
    expect(parseVec3("1, 2, 3")).toEqual([1, 2, 3]);
  });

  it("clamps number field values and supports allowBlank", () => {
    const onChange = vi.fn();
    const field = makeNumberField("Speed", 1, 0.5, 0.1, onChange, true, 5);
    const inp = field.querySelector("input");

    inp.value = "";
    inp.dispatchEvent(new Event("input"));
    expect(onChange).toHaveBeenLastCalledWith(null);

    inp.value = "0.1";
    inp.dispatchEvent(new Event("input"));
    expect(onChange).toHaveBeenLastCalledWith(0.5);

    inp.value = "99";
    inp.dispatchEvent(new Event("input"));
    expect(onChange).toHaveBeenLastCalledWith(5);
  });

  it("handles spatial target field invalid/forward/actor modes", () => {
    const onChange = vi.fn();
    const def = { cues: [{ type: "actor", id: "orb1" }] };
    const field = makeSpatialTargetField({ type: "vfx", target: "bad_target" }, def, onChange);
    const sel = field.querySelector("select");
    expect(sel.value).toBe("__invalid__");

    // Re-selecting __invalid__ is a no-op
    sel.dispatchEvent(new Event("change"));
    expect(onChange).not.toHaveBeenCalled();

    // Switch to actor:
    sel.value = "actor:";
    sel.dispatchEvent(new Event("change"));
    expect(onChange).toHaveBeenLastCalledWith("actor:orb1");

    // Switch to forward:
    sel.value = "forward:";
    sel.dispatchEvent(new Event("change"));
    expect(onChange).toHaveBeenLastCalledWith("forward:250");

    // Switch to player
    sel.value = "player";
    sel.dispatchEvent(new Event("change"));
    expect(onChange).toHaveBeenLastCalledWith("player");

    // Existing forward: and actor: values with no actor cues in def
    const fwdField = makeSpatialTargetField({ type: "vfx", target: "forward:150" }, {}, onChange);
    const fwdSel = fwdField.querySelector("select");
    fwdSel.value = "forward:";
    fwdSel.dispatchEvent(new Event("change"));
    expect(onChange).toHaveBeenLastCalledWith("forward:150");

    const actorField = makeSpatialTargetField({ type: "vfx", target: "actor:beam1" }, {}, onChange);
    const actorSel = actorField.querySelector("select");
    actorSel.value = "actor:";
    actorSel.dispatchEvent(new Event("change"));
    expect(onChange).toHaveBeenLastCalledWith("actor:beam1");
  });

  it("renders select fields for string and object options and escapes HTML", () => {
    const onChange = vi.fn();
    const field = makeSelectField("Mode", "a", ["", "a", { value: "b", label: "B" }], onChange);
    const sel = field.querySelector("select");
    expect(sel.options[0].textContent).toBe("(Default / None)");
    expect(sel.options[2].textContent).toBe("B");
    expect(escapeHtml('<a & "b">')).toBe("&lt;a &amp; &quot;b&quot;&gt;");
    expect(escapeHtml(null)).toBe("");
  });
});
