<#
.SYNOPSIS
    Generates or updates a semantic git commit message using a local Ollama model.
.DESCRIPTION
    Called by .githooks/prepare-commit-msg when a commit is created without
    -n / --no-verify. Inspects the staged diff and any existing commit message,
    prompts Ollama (defaulting to qwen3-coder:30b), and writes the resulting
    Conventional Commit message back to COMMIT_EDITMSG while preserving Git's
    comment lines.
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

$model = if ($env:AI_COMMIT_MODEL) { $env:AI_COMMIT_MODEL } else { 'qwen3-coder:30b' }
$maxDiffChars = if ($env:AI_COMMIT_MAX_DIFF_CHARS) { [int]$env:AI_COMMIT_MAX_DIFF_CHARS } else { 24000 }
$timeoutSec = if ($env:AI_COMMIT_TIMEOUT_SEC) { [int]$env:AI_COMMIT_TIMEOUT_SEC } else { 120 }

# Collect staged diff
$diffStat = (git diff --cached --stat 2>$null) -join "`n"
if ([string]::IsNullOrWhiteSpace($diffStat)) {
    exit 0
}

$diffBody = (git diff --cached --no-color 2>$null) -join "`n"
if ($diffBody.Length -gt $maxDiffChars) {
    $diffBody = $diffBody.Substring(0, $maxDiffChars) + "`n... [diff truncated at $maxDiffChars chars]"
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
            [Console]::Error.WriteLine("[ai-commit] Model '$model' not found; using '$fallback'.")
            $model = $fallback
        }
    }
} catch {
    [Console]::Error.WriteLine("[ai-commit] Warning: Ollama not reachable at $ollamaHost ($($_.Exception.Message)). Skipping commit message generation.")
    exit 0
}

$systemPrompt = @"
You are a concise git commit message generator following Conventional Commits (semantic commits).
Analyze the staged diff and return ONLY valid JSON matching the schema.

Rules:
- type: pick the single best Conventional Commit type: feat, fix, refactor, chore, docs, test, build, ci, perf, style.
- scope: short lowercase scope if changes are focused on one area (e.g. arcane-wilds, agility-adds-stamina, scripts, hooks), or empty string "" if repo-wide.
- breaking: true ONLY if this introduces a breaking change; otherwise false.
- subject: ultra-concise imperative summary, <= 60 chars, lowercase start, no trailing period, no type/scope prefix.
- body: leave as empty string "" for single-purpose commits. Only include 1-3 brief '- ' bullet lines if there are multiple distinct changes that cannot fit in the subject. Never be verbose.
"@

if (-not [string]::IsNullOrWhiteSpace($existingMessage)) {
    $userPrompt = @"
Refine and convert the following draft commit message into a concise semantic commit message that accurately reflects the staged changeset while preserving the author's intent.

Draft commit message:
$existingMessage

Staged diff summary:
$diffStat

Staged diff:
$diffBody
"@
} else {
    $userPrompt = @"
Generate a concise semantic commit message for the following staged changeset.

Staged diff summary:
$diffStat

Staged diff:
$diffBody
"@
}

$jsonSchema = @{
    type       = 'object'
    properties = @{
        type     = @{
            type = 'string'
            enum = @('feat', 'fix', 'refactor', 'chore', 'docs', 'test', 'build', 'ci', 'perf', 'style')
        }
        scope    = @{ type = 'string' }
        breaking = @{ type = 'boolean' }
        subject  = @{ type = 'string' }
        body     = @{ type = 'string' }
    }
    required   = @('type', 'scope', 'breaking', 'subject', 'body')
}

$payload = @{
    model    = $model
    stream   = $false
    format   = $jsonSchema
    messages = @(
        @{ role = 'system'; content = $systemPrompt },
        @{ role = 'user'; content = $userPrompt }
    )
    options  = @{
        temperature = 0.2
        num_ctx     = 32768
    }
} | ConvertTo-Json -Depth 10

[Console]::Error.WriteLine("[ai-commit] Generating semantic commit message with $model...")

try {
    $response = Invoke-RestMethod `
        -Uri "$ollamaHost/api/chat" `
        -Method Post `
        -ContentType 'application/json; charset=utf-8' `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($payload)) `
        -TimeoutSec $timeoutSec
} catch {
    [Console]::Error.WriteLine("[ai-commit] Warning: Failed to generate commit message ($($_.Exception.Message)). Keeping original message.")
    exit 0
}

$rawContent = ''
if ($response -and $response.message -and $response.message.content) {
    $rawContent = [string]$response.message.content
}

# Strip any <think>...</think> blocks or accidental markdown code fences
$cleanJson = [regex]::Replace($rawContent, '(?is)<think>[\s\S]*?</think>', '').Trim()
if ($cleanJson -match '^```(?:json)?\s*([\s\S]*?)\s*```$') {
    $cleanJson = $Matches[1].Trim()
}

try {
    $parsed = $cleanJson | ConvertFrom-Json
} catch {
    [Console]::Error.WriteLine("[ai-commit] Warning: Could not parse JSON from $model. Keeping original message.")
    exit 0
}

$allowedTypes = @('feat', 'fix', 'refactor', 'chore', 'docs', 'test', 'build', 'ci', 'perf', 'style')
$commitType = if ($parsed.PSObject.Properties['type']) { ([string]$parsed.type).Trim().ToLowerInvariant() } else { '' }
$commitScope = if ($parsed.PSObject.Properties['scope']) { ([string]$parsed.scope).Trim().ToLowerInvariant() } else { '' }
$isBreaking = if ($parsed.PSObject.Properties['breaking']) { [bool]$parsed.breaking } else { $false }
$commitSubject = if ($parsed.PSObject.Properties['subject']) { ([string]$parsed.subject).Trim().TrimEnd('.') } else { '' }
$commitBody = if ($parsed.PSObject.Properties['body']) { ([string]$parsed.body).Trim() } else { '' }

# Sanity guardrails to prevent sketchy/hallucinated commit messages
if ($allowedTypes -notcontains $commitType) {
    [Console]::Error.WriteLine("[ai-commit] Warning: Invalid commit type '$commitType' from $model. Keeping original message.")
    exit 0
}
if ([string]::IsNullOrWhiteSpace($commitSubject) -or $commitSubject.Length -gt 100 -or $commitSubject -match '[\r\n]') {
    [Console]::Error.WriteLine("[ai-commit] Warning: Subject failed sanity check from $model. Keeping original message.")
    exit 0
}
if ($commitSubject -match '(?i)^(i cannot|i''m sorry|as an ai|sorry,|here is|sure,|cannot generate)') {
    [Console]::Error.WriteLine("[ai-commit] Warning: Refusal/chatter detected from $model. Keeping original message.")
    exit 0
}
if (-not [string]::IsNullOrWhiteSpace($commitScope) -and ($commitScope.Length -gt 30 -or $commitScope -notmatch '^[a-z0-9._/-]+$')) {
    $commitScope = ''
}

$bang = if ($isBreaking) { '!' } else { '' }
$header = if (-not [string]::IsNullOrWhiteSpace($commitScope)) {
    "${commitType}(${commitScope})${bang}: ${commitSubject}"
} else {
    "${commitType}${bang}: ${commitSubject}"
}

$outputLines = @($header)
if (-not [string]::IsNullOrWhiteSpace($commitBody)) {
    $outputLines += ''
    $outputLines += ($commitBody -split '\r?\n')
}
if ($commentLines.Count -gt 0) {
    $outputLines += ''
    $outputLines += $commentLines
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($CommitMsgFile, ($outputLines -join "`n") + "`n", $utf8NoBom)

# Record marker for post-commit hook so it displays the AI-updated message
$gitDir = (git rev-parse --git-dir 2>$null | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($gitDir)) {
    $markerPath = Join-Path $gitDir '.ai-commit-modified'
    [System.IO.File]::WriteAllText($markerPath, $existingMessage, $utf8NoBom)
}
