-- Tests for AgilityAddsStamina Scripts/json.lua

local T = require("test_harness")
local Json = require("json")

T.Suite("json.lua", function()
    T.Test("decodes standard nested objects, arrays, numbers, booleans, and null", function()
        local raw = [[{
            "str": "hello \"world\"\nline2\t\r\b\f\/\\",
            "int": 42,
            "neg": -3.14,
            "exp": 1.5e2,
            "expNeg": 2.5E-1,
            "flagTrue": true,
            "flagFalse": false,
            "empty": null,
            "emptyArr": [],
            "emptyObj": {},
            "arr": [1, "two", {"three": 3}]
        }]]
        local val, err = Json.Decode(raw)
        T.AssertNil(err)
        T.AssertEq(val.int, 42)
        T.AssertNear(val.neg, -3.14, 1e-6)
        T.AssertNear(val.exp, 150, 1e-6)
        T.AssertNear(val.expNeg, 0.25, 1e-6)
        T.AssertEq(val.flagTrue, true)
        T.AssertEq(val.flagFalse, false)
        T.AssertNil(val.empty)
        T.AssertEq(#val.arr, 3)
        T.AssertEq(val.arr[3].three, 3)
    end)

    T.Test("supports JSONC comments, trailing commas, UTF-8 BOM, and unicode escapes", function()
        local raw = "\239\187\191" .. [[
        // Top comment
        {
            /* block
               comment */
            "a": [1, 2, 3, ],
            "ascii": "\u0041",
            "twoByte": "\u00E9",
            "arrow": "\u2192",
            "spark": "\uD83D\uDD25",
        }
        ]]
        local val, err = Json.Decode(raw)
        T.AssertNil(err)
        T.AssertEq(#val.a, 3)
        T.AssertEq(val.ascii, "A")
        T.AssertEq(val.twoByte, "\195\169")
        T.AssertEq(val.arrow, "\226\134\146")
        T.AssertEq(val.spark, "\240\159\148\165")
    end)

    T.Test("reports syntax errors cleanly across invalid inputs", function()
        local cases = {
            { nil, "expected JSON string" },
            { "", "unexpected end of input" },
            { "/* unterminated", "unterminated block comment" },
            { '{"a": "unterminated}', "unterminated string" },
            { '{"a": "\n"}', "unescaped control" },
            { '{"a": "\\x"}', "invalid escape" },
            { '{"a": "\\u123"}', "invalid unicode" },
            { '{"a": "\\uZZZZ"}', "invalid unicode" },
            { '{"a": 1} extra', "unexpected trailing token" },
            { '{123: 1}', "expected string key" },
            { '{"a" 1}', "expected ':'" },
            { '{"a": 1 "b": 2}', "expected ',' or '}'" },
            { '[1 2]', "expected ',' or ']'" },
            { 'tru', "unexpected" },
            { 'fals', "unexpected" },
            { 'nul', "unexpected" },
            { '-', "invalid number" },
            { '01', "invalid number" },
            { '1.', "invalid number" },
            { '1e', "invalid number" },
            { '@', "unexpected" },
        }
        for _, c in ipairs(cases) do
            local val, err = Json.Decode(c[1])
            T.AssertNil(val)
            T.AssertNotNil(err)
        end
    end)

    T.Test("LooksLikeJson distinguishes JSON/JSONC from non-JSON text", function()
        T.AssertFalse(Json.LooksLikeJson(nil))
        T.AssertFalse(Json.LooksLikeJson(""))
        T.AssertTrue(Json.LooksLikeJson('{"spells":{}}'))
        T.AssertTrue(Json.LooksLikeJson('\239\187\191 // comment\n /* c */ [1, 2]'))
        T.AssertFalse(Json.LooksLikeJson('[Section]\nKey = Val'))
        T.AssertFalse(Json.LooksLikeJson('plain text'))
    end)

    T.Test("Encode handles primitives, escapes, arrays, objects, compact and indented", function()
        local orig = {
            str = 'a"b\\c\nd\re\tf\b\f\001',
            num = 42,
            flt = 3.5,
            flag = false,
            emptyArr = Json.EmptyArray(),
            arr = { 1, true, "x" },
            emptyObj = {},
            nested = { b = 2, a = 1 },
        }
        local compact, err1 = Json.Encode(orig)
        T.AssertNil(err1)
        T.AssertNotNil(compact)

        local pretty, err2 = Json.Encode(orig, { indent = 2 })
        T.AssertNil(err2)
        T.AssertNotNil(pretty)

        local decoded, decErr = Json.Decode(pretty)
        T.AssertNil(decErr)
        T.AssertEq(decoded.num, 42)
        T.AssertEq(decoded.flag, false)
        T.AssertEq(decoded.nested.a, 1)

        -- Encode primitives directly
        T.AssertEq((Json.Encode(nil)), "null")
        T.AssertEq((Json.Encode(true)), "true")
        T.AssertEq((Json.Encode(0/0)), "null")
        T.AssertEq((Json.Encode(math.huge)), "null")

        -- Cycle detection and unsupported types
        local cyc = {}
        cyc.self = cyc
        local _, cycErr = Json.Encode(cyc)
        T.AssertNotNil(cycErr)

        local fnEnc = Json.Encode(function() end)
        T.AssertNotNil(fnEnc)

        -- AsArray helper
        local a = Json.AsArray(nil)
        T.AssertEq((Json.Encode(a)), "[]")
        local b = Json.AsArray({ 1, 2 })
        T.AssertEq((Json.Encode(b)), "[1,2]")
    end)
end)
