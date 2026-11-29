<#
.SYNOPSIS
    Generates or updates a git commit message using local Qwen Coder via Ollama.
.DESCRIPTION
    Called by .githooks/prepare-commit-msg when a commit is created without
    -n / --no-verify. Inspects the staged diff and any existing commit message,
    prompts Ollama (defaulting to qwen3-coder:30b), and writes the resulting
    message back to COMMIT_EDITMSG while preserving Git's comment lines.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$CommitMsgFile,

    [Parameter(Mandatory = $false)]
    [string]$CommitSource = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $CommitMsgFile)) {
    exit 0
}

$ollamaHost = if ($env:OLLAMA_HOST) { $env:OLLAMA_HOST.TrimEnd('/') } else { 'http://127.0.0.1:11434' }
if ($ollamaHost -notmatch '^https?://') {
    $ollamaHost = "http://$ollamaHost"
}

$model = if ($env:QWEN_COMMIT_MODEL) { $env:QWEN_COMMIT_MODEL } else { 'qwen3-coder:30b' }
$maxDiffChars = if ($env:QWEN_COMMIT_MAX_DIFF_CHARS) { [int]$env:QWEN_COMMIT_MAX_DIFF_CHARS } else { 24000 }
$timeoutSec = if ($env:QWEN_COMMIT_TIMEOUT_SEC) { [int]$env:QWEN_COMMIT_TIMEOUT_SEC } else { 120 }

# Collect staged diff
$diffStat = (git diff --cached --stat 2>$null) -join "`n"
if ([string]::IsNullOrWhiteSpace($diffStat)) {
    exit 0
}

$diffBody = (git diff --cached --no-color 2>$null) -join "`n"
$truncated = $false
if ($diffBody.Length -gt $maxDiffChars) {
    $diffBody = $diffBody.Substring(0, $maxDiffChars) + "`n... [diff truncated at $maxDiffChars chars]"
    $truncated = $true
}

# Read existing commit message, separating user text from git '#' comment lines
$rawLines = @(Get-Content -LiteralPath $CommitMsgFile -Encoding UTF8)
$commentLines = @()
$messageLines = @()
$inComments = $false

foreach ($line in $rawLines) {
    if (-not $inComments -and $line -match '^\s*#') {
        $inComments = $true
    }
    if ($inComments) {
        $commentLines += $line
    } else {
        $messageLines += $line
    }
}

$existingMessage = (($messageLines -join "`n").Trim())

# Verify Ollama is reachable and resolve model if needed
try {
    $tagsResp = Invoke-RestMethod -Uri "$ollamaHost/api/tags" -Method Get -TimeoutSec 5
    $availableModels = @($tagsResp.models | ForEach-Object { $_.name })
    if ($availableModels.Count -gt 0 -and ($availableModels -notcontains $model)) {
        $fallback = $availableModels | Where-Object { $_ -like 'qwen*coder*' } | Select-Object -First 1
        if ($fallback) {
            [Console]::Error.WriteLine("[qwen-commit] Model '$model' not found; using '$fallback'.")
            $model = $fallback
        }
    }
} catch {
    [Console]::Error.WriteLine("[qwen-commit] Warning: Ollama not reachable at $ollamaHost ($($_.Exception.Message)). Skipping commit message generation.")
    exit 0
}

$systemPrompt = @"
You are a concise git commit message assistant.
Write a clear, accurate git commit message based strictly on the staged changeset.
Rules:
- First line: imperative mood subject, <= 72 characters, no trailing period.
- If the changeset has multiple distinct changes, add a blank line followed by concise '- ' bullet points.
- If the changeset is small and focused, a single subject line is enough.
- Output ONLY the commit message text. Do NOT wrap in markdown code fences, quotes, or add any preamble/explanation.
"@

if (-not [string]::IsNullOrWhiteSpace($existingMessage)) {
    $userPrompt = @"
Update and refine the following draft commit message so it accurately reflects the full staged changeset while preserving the author's intent.

Draft commit message:
$existingMessage

Staged diff summary:
$diffStat

Staged diff:
$diffBody
"@
} else {
    $userPrompt = @"
Generate a git commit message for the following staged changeset.

Staged diff summary:
$diffStat

Staged diff:
$diffBody
"@
}

$payload = @{
    model    = $model
    stream   = $false
    messages = @(
        @{ role = 'system'; content = $systemPrompt },
        @{ role = 'user'; content = $userPrompt }
    )
    options  = @{
        temperature = 0.2
    }
} | ConvertTo-Json -Depth 6

[Console]::Error.WriteLine("[qwen-commit] Generating commit message with $model...")

try {
    $response = Invoke-RestMethod `
        -Uri "$ollamaHost/api/chat" `
        -Method Post `
        -ContentType 'application/json; charset=utf-8' `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($payload)) `
        -TimeoutSec $timeoutSec
} catch {
    [Console]::Error.WriteLine("[qwen-commit] Warning: Failed to generate commit message ($($_.Exception.Message)). Keeping original message.")
    exit 0
}

$generated = ''
if ($response -and $response.message -and $response.message.content) {
    $generated = [string]$response.message.content
}

# Strip any <think>...</think> blocks or accidental markdown code fences
$generated = [regex]::Replace($generated, '(?s)<think>.*?</think>', '').Trim()
$generated = [regex]::Replace($generated, '(?s)^```[a-zA-Z0-9_-]*\r?\n', '')
$generated = [regex]::Replace($generated, '(?s)\r?\n```$', '').Trim()

if ([string]::IsNullOrWhiteSpace($generated)) {
    [Console]::Error.WriteLine("[qwen-commit] Warning: Empty response from $model. Keeping original message.")
    exit 0
}

$outputLines = @($generated -split '\r?\n')
if ($commentLines.Count -gt 0) {
    $outputLines += ''
    $outputLines += $commentLines
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($CommitMsgFile, ($outputLines -join "`n") + "`n", $utf8NoBom)
