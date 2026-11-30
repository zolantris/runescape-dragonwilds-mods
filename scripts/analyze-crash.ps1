<#
.SYNOPSIS
    Extracts the latest RuneScape: Dragonwilds UE5 crash report and optionally
    analyzes it using the shared VRAM-aware tiered Ollama AI helper.
.DESCRIPTION
    1. Finds the most recent crash folder under %LOCALAPPDATA%\RSDragonwilds\Saved\Crashes
       (or uses -CrashDir if specified).
    2. Extracts CrashContext.runtime-xml (ErrorMessage, CallStack, PCallStack, metadata),
       the tail of the crash folder's UE5 log, and the tail of UE4SS.log into a single
       workspace-readable file (.crash-logs\latest-crash.txt by default).
    3. Prints the extracted file path so developers or AI assistants can inspect it.
    4. Unless -ExtractOnly is passed, invokes scripts/ai-ollama-tier.ps1 to determine
       the crash root cause and suggested next steps using the best available GPU/CPU tier.
.PARAMETER CrashDir
    Optional explicit path to a UE5 crash directory. Defaults to the newest directory
    in -CrashesRoot.
.PARAMETER CrashesRoot
    Root directory containing UE5 crash folders.
    Defaults to %LOCALAPPDATA%\RSDragonwilds\Saved\Crashes.
.PARAMETER Ue4ssLogPath
    Path to UE4SS.log to correlate Lua mod activity with the native crash.
.PARAMETER OutputPath
    Destination path for the extracted crash summary file.
    Defaults to <repo>\.crash-logs\latest-crash.txt.
.PARAMETER GameLogTailLines
    Number of trailing lines to include from the UE5 crash log (default: 120).
.PARAMETER Ue4ssTailLines
    Number of trailing lines to include from UE4SS.log (default: 80).
.PARAMETER ExtractOnly
    Extract the crash summary and print its path without running AI analysis.
.PARAMETER Model
    Optional Ollama model override (defaults to VRAM-selected tier or $env:AI_CRASH_MODEL).
.PARAMETER TimeoutSec
    Ollama request timeout in seconds (default: 180 or $env:AI_CRASH_TIMEOUT_SEC).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$CrashDir = '',

    [Parameter(Mandatory = $false)]
    [string]$CrashesRoot = (Join-Path $env:LOCALAPPDATA 'RSDragonwilds\Saved\Crashes'),

    [Parameter(Mandatory = $false)]
    [string]$Ue4ssLogPath = 'C:\steam\steamapps\common\RSDragonwilds\RSDragonwilds\Binaries\Win64\ue4ss\UE4SS.log',

    [Parameter(Mandatory = $false)]
    [string]$OutputPath = '',

    [Parameter(Mandatory = $false)]
    [int]$GameLogTailLines = 120,

    [Parameter(Mandatory = $false)]
    [int]$Ue4ssTailLines = 80,

    [Parameter(Mandatory = $false)]
    [switch]$ExtractOnly,

    [Parameter(Mandatory = $false)]
    [string]$Model = '',

    [Parameter(Mandatory = $false)]
    [int]$TimeoutSec = 0,

    [Parameter(Mandatory = $false)]
    [string[]]$ContextFiles = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'ai-ollama-tier.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $crashOutDir = Join-Path $repoRoot '.crash-logs'
    if (-not (Test-Path -LiteralPath $crashOutDir -PathType Container)) {
        New-Item -ItemType Directory -Path $crashOutDir -Force | Out-Null
    }
    $OutputPath = Join-Path $crashOutDir 'latest-crash.txt'
}
else {
    $parentDir = Split-Path -Parent $OutputPath
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
}

# 1. Resolve latest crash directory
$resolvedCrashDir = $null
if (-not [string]::IsNullOrWhiteSpace($CrashDir)) {
    if (-not (Test-Path -LiteralPath $CrashDir -PathType Container)) {
        throw "Specified crash directory does not exist: $CrashDir"
    }
    $resolvedCrashDir = Get-Item -LiteralPath $CrashDir
}
else {
    if (-not (Test-Path -LiteralPath $CrashesRoot -PathType Container)) {
        throw "UE5 crashes directory not found: $CrashesRoot"
    }
    $resolvedCrashDir = Get-ChildItem -LiteralPath $CrashesRoot -Directory |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if ($null -eq $resolvedCrashDir) {
        throw "No crash folders found under: $CrashesRoot"
    }
}

$crashFolderPath = $resolvedCrashDir.FullName
$crashTime = $resolvedCrashDir.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')

# Helper to safely extract XML element text
function Get-XmlElementText {
    param(
        [xml]$XmlDoc,
        [string]$XPath
    )
    if ($null -eq $XmlDoc) { return '' }
    $node = $XmlDoc.SelectSingleNode($XPath)
    if ($null -eq $node) { return '' }
    return ([string]$node.InnerText).Trim()
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('================================================================================')
[void]$sb.AppendLine('RUNESCAPE: DRAGONWILDS CRASH REPORT SUMMARY')
[void]$sb.AppendLine('================================================================================')
[void]$sb.AppendLine("Crash Folder : $crashFolderPath")
[void]$sb.AppendLine("Crash Time   : $crashTime")
[void]$sb.AppendLine("Extracted At : $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
[void]$sb.AppendLine('')

# 2. Parse CrashContext.runtime-xml
$contextXmlPath = Join-Path $crashFolderPath 'CrashContext.runtime-xml'
if (Test-Path -LiteralPath $contextXmlPath -PathType Leaf) {
    try {
        [xml]$ctxXml = Get-Content -LiteralPath $contextXmlPath -Raw -Encoding UTF8
        $errorMessage = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/ErrorMessage'
        $callStack = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/CallStack'
        $pCallStack = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/PCallStack'
        $crashType = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/CrashType'
        $buildVersion = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/BuildVersion'
        $secondsSinceStart = Get-XmlElementText -XmlDoc $ctxXml -XPath '//RuntimeProperties/SecondsSinceStart'

        [void]$sb.AppendLine('--- CrashContext.runtime-xml ---')
        if ($crashType) { [void]$sb.AppendLine("CrashType         : $crashType") }
        if ($buildVersion) { [void]$sb.AppendLine("BuildVersion      : $buildVersion") }
        if ($secondsSinceStart) { [void]$sb.AppendLine("SecondsSinceStart : $secondsSinceStart") }
        [void]$sb.AppendLine('')

        if ($errorMessage) {
            [void]$sb.AppendLine('ErrorMessage:')
            [void]$sb.AppendLine($errorMessage)
            [void]$sb.AppendLine('')
        }
        if ($callStack) {
            [void]$sb.AppendLine('CallStack:')
            [void]$sb.AppendLine($callStack)
            [void]$sb.AppendLine('')
        }
        elseif ($pCallStack) {
            [void]$sb.AppendLine('PCallStack:')
            [void]$sb.AppendLine($pCallStack)
            [void]$sb.AppendLine('')
        }
    }
    catch {
        [void]$sb.AppendLine("--- CrashContext.runtime-xml (parse warning: $($_.Exception.Message)) ---")
        $rawXml = Get-Content -LiteralPath $contextXmlPath -TotalCount 120 -Encoding UTF8
        [void]$sb.AppendLine(($rawXml -join "`n"))
        [void]$sb.AppendLine('')
    }
}
else {
    [void]$sb.AppendLine('--- CrashContext.runtime-xml not found in crash folder ---')
    [void]$sb.AppendLine('')
}

# 3. Extract tail of UE5 log inside crash folder
$gameLogFile = Get-ChildItem -LiteralPath $crashFolderPath -Filter '*.log' -File |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if ($null -ne $gameLogFile) {
    [void]$sb.AppendLine("--- UE5 Crash Log Tail ($($gameLogFile.Name), last $GameLogTailLines lines) ---")
    $gameLogTail = @(Get-Content -LiteralPath $gameLogFile.FullName -Tail $GameLogTailLines -Encoding UTF8 -ErrorAction SilentlyContinue)
    [void]$sb.AppendLine(($gameLogTail -join "`n"))
    [void]$sb.AppendLine('')
}
else {
    [void]$sb.AppendLine('--- No *.log file found in crash folder ---')
    [void]$sb.AppendLine('')
}

# 4. Extract tail of UE4SS.log if present
if (-not [string]::IsNullOrWhiteSpace($Ue4ssLogPath) -and (Test-Path -LiteralPath $Ue4ssLogPath -PathType Leaf)) {
    [void]$sb.AppendLine("--- UE4SS.log Tail (last $Ue4ssTailLines lines) ---")
    $ue4ssTail = @(Get-Content -LiteralPath $Ue4ssLogPath -Tail $Ue4ssTailLines -Encoding UTF8 -ErrorAction SilentlyContinue)
    [void]$sb.AppendLine(($ue4ssTail -join "`n"))
    [void]$sb.AppendLine('')
}
else {
    [void]$sb.AppendLine("--- UE4SS.log not found at '$Ue4ssLogPath' ---")
    [void]$sb.AppendLine('')
}

$summaryText = $sb.ToString()
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutputPath, $summaryText, $utf8NoBom)

Write-Host "[crash-analyzer] Extracted latest crash report:" -ForegroundColor Cyan
Write-Host "  Source : $crashFolderPath"
Write-Host "  Output : $OutputPath"

if ($ExtractOnly) {
    Write-Output $OutputPath
    exit 0
}

# 5. Analyze crash using shared VRAM-aware tiered Ollama helper
$resolvedTimeout = if ($TimeoutSec -gt 0) {
    $TimeoutSec
}
elseif ($env:AI_CRASH_TIMEOUT_SEC) {
    [int]$env:AI_CRASH_TIMEOUT_SEC
}
else {
    180
}

$modelOverride = if (-not [string]::IsNullOrWhiteSpace($Model)) {
    $Model
}
elseif ($env:AI_CRASH_MODEL) {
    $env:AI_CRASH_MODEL
}
else {
    ''
}

$tiersFile = if ($env:AI_CRASH_TIERS_FILE) { $env:AI_CRASH_TIERS_FILE } else { '' }
$maxPromptChars = if ($env:AI_CRASH_MAX_CHARS) { [int]$env:AI_CRASH_MAX_CHARS } else { 28000 }
$analysisInput = $summaryText
if ($analysisInput.Length -gt $maxPromptChars) {
    $analysisInput = $analysisInput.Substring(0, $maxPromptChars) + "`n... [truncated at $maxPromptChars chars]"
}

$systemPrompt = @"
You are an expert Unreal Engine 5 (UE5) and UE4SS Lua modding crash analyst for RuneScape: Dragonwilds.
Analyze the provided UE5 crash context, native callstack, game log tail, and UE4SS Lua log tail.
Be concise, concrete, and technical. Structure your response with:
1. **Crash Summary**: Exception/assertion type and failing subsystem/function.
2. **Root Cause**: Correlate the UE4SS Lua mod action (if any) with the native UE5 crash stack.
3. **Likely Fix / Next Steps**: Specific actionable steps to investigate or fix the crash in the mod.
"@

$userPrompt = @"
Analyze this RuneScape: Dragonwilds crash report and determine the most likely cause:

$analysisInput
"@

$aiResult = Invoke-AiTieredChat `
    -SystemPrompt $systemPrompt `
    -UserPrompt $userPrompt `
    -Temperature 0.2 `
    -TimeoutSec $resolvedTimeout `
    -ModelOverride $modelOverride `
    -TiersFile $tiersFile `
    -LogPrefix 'crash-analyzer' `
    -TaskDescription 'Analyzing crash log'

if (-not $aiResult.Success) {
    [Console]::Error.WriteLine("[crash-analyzer] Warning: $($aiResult.Error)")
    [Console]::Error.WriteLine("[crash-analyzer] Crash summary is still available at: $OutputPath")
    exit 1
}

Write-Host ''
Write-Host "================ AI Crash Analysis ($($aiResult.Tier) | $($aiResult.Model)) ================" -ForegroundColor Green
Write-Output $aiResult.Content
