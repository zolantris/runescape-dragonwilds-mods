<#
.SYNOPSIS
    Generates or updates a semantic git commit message using a local Ollama model
    with automatic VRAM-aware GPU/CPU routing.
.DESCRIPTION
    Called by .githooks/prepare-commit-msg (with -CommitMsgFile) or run standalone
    from the terminal. Checks free VRAM on the NVIDIA GPU via nvidia-smi:
      - High VRAM (> 12000 MB free): uses RTX 5080 (CUDA_VISIBLE_DEVICES="0") and
        the large model (default: qwen3-coder:30b).
      - Low VRAM (<= 12000 MB free): hides the RTX 5080 (CUDA_VISIBLE_DEVICES="-1",
        Ollama num_gpu=0) to offload inference to CPU and switches to a small coding
        model (default: qwen2.5-coder:7b or qwen2.5-coder:3b).
    Always passes keep_alive=0 so Ollama unloads the model immediately after
    generating the commit message, and restores CUDA_VISIBLE_DEVICES on exit.
.PARAMETER CommitMsgFile
    Path to COMMIT_EDITMSG when invoked from .githooks/prepare-commit-msg.
    When omitted, prints the generated commit message to stdout.
.PARAMETER CommitSource
    Optional second argument passed by Git's prepare-commit-msg hook.
.PARAMETER Commit
    In standalone mode (without -CommitMsgFile), immediately runs `git commit`
    with the generated message.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$CommitMsgFile = '',

    [Parameter(Mandatory = $false)]
    [string]$CommitSource = '',

    [Parameter(Mandatory = $false)]
    [switch]$Commit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$isHookMode = -not [string]::IsNullOrWhiteSpace($CommitMsgFile)
if ($isHookMode -and -not (Test-Path -LiteralPath $CommitMsgFile)) {
    exit 0
}

$ollamaHost = if ($env:OLLAMA_HOST) { $env:OLLAMA_HOST.TrimEnd('/') } else { 'http://127.0.0.1:11434' }
if ($ollamaHost -notmatch '^https?://') {
    $ollamaHost = "http://$ollamaHost"
}

$largeModel = if ($env:AI_COMMIT_MODEL) { $env:AI_COMMIT_MODEL } else { 'qwen3-coder:30b' }
$smallModelCandidates = if ($env:AI_COMMIT_SMALL_MODEL) {
    @($env:AI_COMMIT_SMALL_MODEL)
} else {
    @('qwen2.5-coder:7b', 'qwen2.5-coder:3b')
}
$vramThresholdMb = if ($env:AI_COMMIT_VRAM_THRESHOLD_MB) { [int]$env:AI_COMMIT_VRAM_THRESHOLD_MB } else { 12000 }
$maxDiffChars = if ($env:AI_COMMIT_MAX_DIFF_CHARS) { [int]$env:AI_COMMIT_MAX_DIFF_CHARS } else { 24000 }
$timeoutSec = if ($env:AI_COMMIT_TIMEOUT_SEC) { [int]$env:AI_COMMIT_TIMEOUT_SEC } else { 120 }

function Get-NvidiaGpuVramInfo {
    try {
        $smi = Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue
        if (-not $smi) {
            return @()
        }
        $rawLines = & $smi.Source --query-gpu=index,name,memory.free,memory.total --format=csv,noheader,nounits 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $rawLines) {
            return @()
        }
        $gpus = @()
        foreach ($line in @($rawLines)) {
            $parts = $line.ToString().Split(',')
            if ($parts.Count -lt 4) {
                continue
            }
            $idx = 0
            $freeMb = 0
            $totalMb = 0
            if ([int]::TryParse($parts[0].Trim(), [ref]$idx) -and
                [int]::TryParse($parts[2].Trim(), [ref]$freeMb) -and
                [int]::TryParse($parts[3].Trim(), [ref]$totalMb)) {
                $gpus += [PSCustomObject]@{
                    Index   = $idx
                    Name    = $parts[1].Trim()
                    FreeMb  = $freeMb
                    TotalMb = $totalMb
                    FreeGb  = [math]::Round($freeMb / 1024.0, 2)
                    TotalGb = [math]::Round($totalMb / 1024.0, 2)
                }
            }
        }
        return $gpus
    } catch {
        return @()
    }
}

# Collect staged diff
$diffStat = (git diff --staged --stat 2>$null) -join "`n"
if ([string]::IsNullOrWhiteSpace($diffStat)) {
    if (-not $isHookMode) {
        [Console]::Error.WriteLine('[ai-commit] No staged changes found.')
    }
    exit 0
}

$diffBody = (git diff --staged --no-color 2>$null) -join "`n"
if ($diffBody.Length -gt $maxDiffChars) {
    $diffBody = $diffBody.Substring(0, $maxDiffChars) + "`n... [diff truncated at $maxDiffChars chars]"
}

# Read existing commit message in hook mode, separating user text from git '#' comment lines
$commentLines = @()
$messageLines = @()
$existingMessage = ''
if ($isHookMode) {
    $rawLines = @(Get-Content -LiteralPath $CommitMsgFile -Encoding UTF8)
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
}

# Check free VRAM per GPU and decide hardware + model routing
$gpuInfos = @(Get-NvidiaGpuVramInfo)
$primaryGpu = if ($gpuInfos.Count -gt 0) { $gpuInfos[0] } else { $null }
$freeVramMb = if ($null -ne $primaryGpu) { $primaryGpu.FreeMb } else { $null }
$vramThresholdGb = [math]::Round($vramThresholdMb / 1024.0, 2)

foreach ($gpu in $gpuInfos) {
    [Console]::Error.WriteLine("[ai-commit] GPU $($gpu.Index) ($($gpu.Name)): $($gpu.FreeGb.ToString('F2')) GB free / $($gpu.TotalGb.ToString('F2')) GB total")
}

$useCpuOffload = $false
if ($null -ne $freeVramMb -and $freeVramMb -le $vramThresholdMb) {
    $useCpuOffload = $true
}

$previousCudaVisibleDevices = $env:CUDA_VISIBLE_DEVICES
$hadCudaVisibleDevices = Test-Path Env:CUDA_VISIBLE_DEVICES

try {
    if ($useCpuOffload) {
        $env:CUDA_VISIBLE_DEVICES = '-1'
        $model = $smallModelCandidates[0]
        $selectedTarget = 'CPU offload (num_gpu=0, CUDA_VISIBLE_DEVICES=-1)'
        [Console]::Error.WriteLine("[ai-commit] Low VRAM ($($primaryGpu.FreeGb.ToString('F2')) GB free <= $($vramThresholdGb.ToString('F2')) GB threshold) -> routing to $selectedTarget.")
    } else {
        $env:CUDA_VISIBLE_DEVICES = '0'
        $model = $largeModel
        $selectedTarget = if ($null -ne $primaryGpu) { "GPU $($primaryGpu.Index) ($($primaryGpu.Name))" } else { 'Default GPU (nvidia-smi unavailable)' }
        if ($null -ne $primaryGpu) {
            [Console]::Error.WriteLine("[ai-commit] High VRAM ($($primaryGpu.FreeGb.ToString('F2')) GB free > $($vramThresholdGb.ToString('F2')) GB threshold) -> routing to $selectedTarget.")
        } else {
            [Console]::Error.WriteLine("[ai-commit] nvidia-smi unavailable -> routing to $selectedTarget.")
        }
    }

    # Verify Ollama is reachable and resolve model if needed
    try {
        $tagsResp = Invoke-RestMethod -Uri "$ollamaHost/api/tags" -Method Get -TimeoutSec 5
        $availableModels = @($tagsResp.models | ForEach-Object { $_.name })
        if ($availableModels.Count -gt 0 -and ($availableModels -notcontains $model)) {
            $fallback = $null
            if ($useCpuOffload) {
                foreach ($candidate in $smallModelCandidates) {
                    if ($availableModels -contains $candidate) {
                        $fallback = $candidate
                        break
                    }
                }
                if (-not $fallback) {
                    $fallback = $availableModels | Where-Object { $_ -match 'qwen.*coder.*:(3b|7b|1\.5b)' } | Select-Object -First 1
                }
            }
            if (-not $fallback) {
                $fallback = $availableModels | Where-Object { $_ -like 'qwen*coder*' } | Select-Object -First 1
            }
            if ($fallback) {
                [Console]::Error.WriteLine("[ai-commit] Model '$model' not found; using '$fallback'.")
                $model = $fallback
            }
        }
    } catch {
        [Console]::Error.WriteLine("[ai-commit] Warning: Ollama not reachable at $ollamaHost ($($_.Exception.Message)). Skipping commit message generation.")
        exit 0
    }

    [Console]::Error.WriteLine("[ai-commit] Selected: $selectedTarget | Model: $model")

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

    $ollamaOptions = @{
        temperature = 0.2
        num_ctx     = if ($useCpuOffload) { 16384 } else { 32768 }
    }
    if ($useCpuOffload) {
        # Force Ollama daemon to keep 0 layers on GPU so the active game's VRAM is untouched
        $ollamaOptions['num_gpu'] = 0
    }

    $payload = @{
        model      = $model
        stream     = $false
        keep_alive = 0
        format     = $jsonSchema
        messages   = @(
            @{ role = 'system'; content = $systemPrompt },
            @{ role = 'user'; content = $userPrompt }
        )
        options    = $ollamaOptions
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

    $commitMessageLines = @($header)
    if (-not [string]::IsNullOrWhiteSpace($commitBody)) {
        $commitMessageLines += ''
        $commitMessageLines += ($commitBody -split '\r?\n')
    }

    if ($isHookMode) {
        $outputLines = @($commitMessageLines)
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
    } else {
        $finalMessage = $commitMessageLines -join "`n"
        if ($Commit) {
            & git commit --no-verify -m $finalMessage
        } else {
            Write-Output $finalMessage
        }
    }
} finally {
    if ($hadCudaVisibleDevices) {
        $env:CUDA_VISIBLE_DEVICES = $previousCudaVisibleDevices
    } else {
        Remove-Item Env:CUDA_VISIBLE_DEVICES -ErrorAction SilentlyContinue
    }
}
