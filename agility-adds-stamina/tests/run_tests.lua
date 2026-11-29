-- AgilityAddsStamina - Offline Lua Unit & Regression Test Runner
-- Run via: lua agility-adds-stamina/tests/run_tests.lua (or .\mod.ps1 test agility-adds-stamina)

local thisPath = debug.getinfo(1, "S").source:match("^@?(.*)$")
local testsDir = thisPath:match("^(.*)[\\/][^\\/]+$") or "."
local agilityRoot = testsDir:match("^(.*)[\\/][^\\/]+$") or ".."
local repoRoot = agilityRoot:match("^(.*)[\\/][^\\/]+$") or (agilityRoot .. "/..")
local modRoot = agilityRoot .. "/ue4ss/Mods/AgilityAddsStamina"
local scriptsDir = modRoot .. "/Scripts"
local sharedTestsDir = repoRoot .. "/arcane-wilds/tests"

_G.MOD_ROOT = modRoot
package.path = testsDir .. "/?.lua;" .. sharedTestsDir .. "/?.lua;" .. scriptsDir .. "/?.lua;" .. package.path

local opts = {
    coverage = true,
    showMissed = false,
    lcovPath = nil,
    markdownPath = nil,
    minCoverage = nil,
    minFileCoverage = nil,
}

if type(arg) == "table" then
    local i = 1
    while i <= #arg do
        local tok = arg[i]
        if tok == "--no-coverage" then
            opts.coverage = false
        elseif tok == "--coverage-details" or tok == "--show-missed" then
            opts.showMissed = true
        elseif tok == "--lcov" and arg[i + 1] then
            opts.lcovPath = arg[i + 1]
            i = i + 1
        elseif tok == "--coverage-markdown" and arg[i + 1] then
            opts.markdownPath = arg[i + 1]
            i = i + 1
        elseif tok == "--min-coverage" and arg[i + 1] then
            local val = tonumber(arg[i + 1])
            if not val then
                io.stderr:write("Invalid --min-coverage value: " .. tostring(arg[i + 1]) .. "\n")
                os.exit(2)
            end
            opts.minCoverage = val
            i = i + 1
        elseif tok == "--min-file-coverage" and arg[i + 1] then
            local val = tonumber(arg[i + 1])
            if not val then
                io.stderr:write("Invalid --min-file-coverage value: " .. tostring(arg[i + 1]) .. "\n")
                os.exit(2)
            end
            opts.minFileCoverage = val
            i = i + 1
        end
        i = i + 1
    end
end

local Mock = require("ue4ss_mock")
Mock.InstallGlobals()

local T = require("test_harness")
local Coverage = require("coverage")

local collector = nil
if opts.coverage then
    collector = Coverage.New({
        sourceDir = scriptsDir,
        displayPrefix = "agility-adds-stamina/ue4ss/Mods/AgilityAddsStamina/Scripts",
    })
    collector:Start()
end

require("test_config_loader")
require("test_stamina_scaler")
require("test_json")
require("test_main")

local coverageOk = true
if collector then
    collector:Stop()
    local report = collector:ComputeReport()
    print(Coverage.FormatConsoleReport(report, { showMissed = opts.showMissed }))

    if opts.lcovPath then
        local ok, err = Coverage.WriteFile(opts.lcovPath, Coverage.FormatLcov(report, "agility-adds-stamina"))
        if ok then
            print("LCOV report written to: " .. opts.lcovPath)
        else
            io.stderr:write("Failed to write LCOV report to " .. opts.lcovPath .. ": " .. tostring(err) .. "\n")
            coverageOk = false
        end
    end

    if opts.markdownPath then
        local ok, err = Coverage.WriteFile(opts.markdownPath, Coverage.FormatMarkdownReport(report))
        if ok then
            print("Markdown coverage summary written to: " .. opts.markdownPath)
        else
            io.stderr:write("Failed to write Markdown report to " .. opts.markdownPath .. ": " .. tostring(err) .. "\n")
            coverageOk = false
        end
    end

    local thresholdsOk, thresholdFailures = Coverage.CheckThresholds(report, {
        minTotal = opts.minCoverage,
        minFile = opts.minFileCoverage,
    })
    if not thresholdsOk then
        for _, msg in ipairs(thresholdFailures) do
            print(msg)
        end
        coverageOk = false
    end
end

local testsOk = T.Summary()
if not testsOk or not coverageOk then
    os.exit(1)
end
