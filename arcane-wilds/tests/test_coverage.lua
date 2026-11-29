-- Unit tests for tests/coverage.lua (line classification, hook collection, LCOV & summary formatting)

local T = require("test_harness")
local Coverage = require("coverage")

T.Suite("coverage.lua", function()
    T.Test("AnalyzeExecutableLines ignores comments, long comments, blank lines, and pure closing tokens", function()
        local src = table.concat({
            "-- Header comment",
            "",
            "--[[",
            "  Multi-line block comment",
            "  local ignored = 123",
            "]]",
            "local M = {",
            "    value = 1,",
            "}",
            "function M.Compute(x)",
            "    if x > 0 then",
            "        return x * 2 -- inline comment",
            "    else",
            "        return 0",
            "    end",
            "end",
            "return M",
        }, "\n")

        local execLines, execSet = Coverage.AnalyzeExecutableLines(src)
        -- Non-executable lines: 1 (comment), 2 (blank), 3-6 (long comment), 9 (}), 13 (else), 15 (end), 16 (end)
        T.AssertNil(execSet[1], "single-line comment must not be executable")
        T.AssertNil(execSet[2], "blank line must not be executable")
        T.AssertNil(execSet[3], "long comment start must not be executable")
        T.AssertNil(execSet[5], "long comment body must not be executable")
        T.AssertNil(execSet[6], "long comment end must not be executable")
        T.AssertNil(execSet[9], "pure closing brace must not be executable")
        T.AssertNil(execSet[13], "pure else must not be executable")
        T.AssertNil(execSet[15], "pure end must not be executable")
        T.AssertNil(execSet[16], "pure end must not be executable")

        -- Executable lines: 7, 8, 10, 11, 12, 14, 17
        T.AssertTrue(execSet[7], "table opener assignment is executable")
        T.AssertTrue(execSet[8], "table field is executable")
        T.AssertTrue(execSet[10], "function declaration is executable")
        T.AssertTrue(execSet[11], "if condition is executable")
        T.AssertTrue(execSet[12], "return with inline comment is executable")
        T.AssertTrue(execSet[14], "else branch return is executable")
        T.AssertTrue(execSet[17], "module return is executable")
        T.AssertEq(#execLines, 7)
    end)

    T.Test("AnalyzeExecutableLines handles strings containing --, multi-line strings, and runtime hit invariant", function()
        local src = table.concat({
            'local s = "not -- a comment"',
            "local multi = [=[",
            "  line inside long string",
            "  still inside",
            "]=]",
            "local y = 1",
            "end", -- even if syntactically structural, a recorded hit keeps invariant hit <= exec
        }, "\n")

        local _, execSet = Coverage.AnalyzeExecutableLines(src, { [7] = 1 })
        T.AssertTrue(execSet[1], "string containing -- must stay executable")
        T.AssertTrue(execSet[2], "opening line of long string assignment must be executable")
        T.AssertNil(execSet[3], "interior of long string must not be executable")
        T.AssertNil(execSet[4], "interior of long string must not be executable")
        T.AssertNil(execSet[5], "pure long string closer must not be executable")
        T.AssertTrue(execSet[6], "statement after long string must be executable")
        T.AssertTrue(execSet[7], "hit line must always be counted as executable")
    end)

    T.Test("FormatLineRanges compresses consecutive lines and truncates when over maxRanges", function()
        T.AssertEq(Coverage.FormatLineRanges({}), "")
        T.AssertEq(Coverage.FormatLineRanges({ 5 }), "5")
        T.AssertEq(Coverage.FormatLineRanges({ 1, 2, 3, 7, 10, 11 }), "1-3, 7, 10-11")
        T.AssertEq(Coverage.FormatLineRanges({ 1, 3, 5, 7 }, 2), "1, 3 (+2 more)")
    end)

   T.Test("tracks executed vs missed lines in an isolated temp script and restores previous debug hook", function()
        local tempDir = os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"
        tempDir = tempDir:gsub("\\", "/"):gsub("/+$", "")

        local tempName = "arcanewilds_cov_sample_" .. tostring(os.time()) .. ".lua"
        local tempPath = tempDir .. "/" .. tempName

        local sampleSource = table.concat({
            "-- sample module",
            "local S = {}",
            "function S.Branch(flag)",
            "    if flag then",
            "        return 1",
            "    else",
            "        return 2",
            "    end",
            "end",
            "return S",
        }, "\n")

        local f, err = io.open(tempPath, "w")
        if not f then
            -- Fallback to current working directory if /tmp is unavailable
            tempDir = "."
            tempPath = tempName
            f, err = io.open(tempPath, "w")
        end
        T.AssertNotNil(f, "failed to create temp script: " .. tostring(err))
        f:write(sampleSource)
        f:close()

        local prevHookBefore, prevMaskBefore, prevCountBefore = debug.gethook()

        local okRun, errRun = pcall(function()
            local cov = Coverage.New({
                sourceDir = tempDir,
                files = { tempName },
            })

            cov:Start()
            local chunk, loadErr = loadfile(tempPath)
            T.AssertNil(loadErr, "failed to load temp script: " .. tostring(loadErr))
            local mod = chunk()
            T.AssertEq(mod.Branch(true), 1)
            cov:Stop()

            local report = cov:ComputeReport()
            T.AssertEq(#report.files, 1)

            local fr = report.files[1]
            T.AssertEq(fr.name, tempName)
            T.AssertEq(fr.missed, 1, "only the unexecuted else branch (line 7) should be missed")
            T.AssertEq(fr.missedLines[1], 7)
            T.AssertTrue(fr.hit > 0, "expected at least one executed line to be recorded")
            T.AssertEq(fr.hit + fr.missed, fr.total)

            local lcov = Coverage.FormatLcov(report, "unit")
            T.AssertContains(lcov, "TN:unit")
            T.AssertContains(lcov, "DA:5,1")
            T.AssertContains(lcov, "DA:7,0")
            T.AssertContains(lcov, "LF:" .. tostring(fr.total))
            T.AssertContains(lcov, "LH:" .. tostring(fr.hit))
            T.AssertContains(lcov, "end_of_record")

            local md = Coverage.FormatMarkdownReport(report)
            T.AssertContains(md, "| `" .. tempName .. "` |")
            T.AssertContains(md, "| **TOTAL** |")
        end)

        pcall(os.remove, tempPath)

        local hookAfter, maskAfter, countAfter = debug.gethook()
        T.AssertEq(hookAfter, prevHookBefore, "Coverage:Stop must restore outer debug hook function")
        T.AssertEq(maskAfter, prevMaskBefore, "Coverage:Stop must restore outer debug hook mask")
        T.AssertEq(countAfter, prevCountBefore, "Coverage:Stop must restore outer debug hook count")

        if not okRun then
            error(errRun)
        end
    end)

    T.Test("CheckThresholds validates total and per-file coverage thresholds", function()
        local report = {
            totalPct = 90.0,
            files = {
                { name = "a.lua", pct = 95.0 },
                { name = "b.lua", pct = 90.0 },
                { name = "c.lua", pct = 85.0 },
            },
        }

        local okPass, failPass = Coverage.CheckThresholds(report, { minTotal = 90, minFile = 85 })
        T.AssertTrue(okPass, "exact boundary match should pass")
        T.AssertEq(#failPass, 0)

        local okFileFail, failFile = Coverage.CheckThresholds(report, { minTotal = 90, minFile = 90 })
        T.AssertFalse(okFileFail, "file below minFile must fail")
        T.AssertEq(#failFile, 1)
        T.AssertContains(failFile[1], "c.lua")
        T.AssertContains(failFile[1], "85.0%")

        local okBothFail, failBoth = Coverage.CheckThresholds(report, { minTotal = 92, minFile = 90 })
        T.AssertFalse(okBothFail, "total and file below thresholds must both be reported")
        T.AssertEq(#failBoth, 2)
        T.AssertContains(failBoth[1], "total line coverage 90.0%")
        T.AssertContains(failBoth[2], "c.lua")
    end)
end)
