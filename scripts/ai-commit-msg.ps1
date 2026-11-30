<#
.SYNOPSIS
    Generates or updates a semantic git commit message using a local Ollama model
    with configurable VRAM-aware GPU/CPU routing tiers.
.DESCRIPTION
    Called by .githooks/prepare-commit-msg (with -CommitMsgFile) or run standalone
    from the terminal. Inspects available VRAM per GPU and selects the first
    matching tier from $RoutingTiers (evaluated top-to-bottom).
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

# ==============================================================================
# Routing Tiers (evaluated top-to-bottom; first matching tier wins)
# Override directly here, or point $env:AI_COMMIT_TIERS_FILE to a JSON file.
# ==============================================================================
$RoutingTiers = @(
    @{ Name = 'High'; MinFreeVramGb = 12.0; UseGpu = $true; Model = 'qwen3-coder:30b'; NumCtx = 32768 }
    @{ Name = 'Medium'; MinFreeVramGb = 5.5; UseGpu = $true; Model = 'qwen2.5-coder:7b'; NumCtx = 32768 }
    @{ Name = 'Compact'; MinFreeVramGb = 2.5; UseGpu = $true; Model = 'qwen2.5-coder:3b'; NumCtx = 16384 }
    @{ Name = 'Fallback'; MinFreeVramGb = 0.0; UseGpu = $false; Model = 'qwen2.5-coder:7b'; NumCtx = 16384 }
)

if ($env:AI_COMMIT_TIERS_FILE -and (Test-Path -LiteralPath $env:AI_COMMIT_TIERS_FILE)) {
    try {
        $loadedTiers = Get-Content -LiteralPath $env:AI_COMMIT_TIERS_FILE -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($loadedTiers) {
            $RoutingTiers = @($loadedTiers | ForEach-Object {
                    @{
                        Name          = [string]$_.Name
                        MinFreeVramGb = [double]$_.MinFreeVramGb
                        UseGpu        = [bool]$_.UseGpu
                        Model         = [string]$_.Model
                        NumCtx        = if ($_.PSObject.Properties['NumCtx']) { [int]$_.NumCtx } else { 16384 }
                    }
                })
        }
    }
    catch {
        [Console]::Error.WriteLine("[ai-commit] Warning: Failed to load tiers from '$($env:AI_COMMIT_TIERS_FILE)' ($($_.Exception.Message)). Using built-in tiers.")
    }
}

$isHookMode = -not [string]::IsNullOrWhiteSpace($CommitMsgFile)
if ($isHookMode -and -not (Test-Path -LiteralPath $CommitMsgFile)) {
    exit 0
}

$ollamaHost = if ($env:OLLAMA_HOST) { $env:OLLAMA_HOST.TrimEnd('/') } else { 'http://127.0.0.1:11434' }
if ($ollamaHost -notmatch '^https?://') {
    $ollamaHost = "http://$ollamaHost"
}

$maxDiffChars = if ($env:AI_COMMIT_MAX_DIFF_CHARS) { [int]$env:AI_COMMIT_MAX_DIFF_CHARS } else { 24000 }
$timeoutSec = if ($env:AI_COMMIT_TIMEOUT_SEC) { [int]$env:AI_COMMIT_TIMEOUT_SEC } else { 120 }

function Get-NvidiaSmiPath {
    $cmd = Get-Command 'nvidia-smi' -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) {
        return $cmd.Source
    }
    $candidates = @(
        'C:\Windows\System32\nvidia-smi.exe',
        'C:\Windows\Sysnative\nvidia-smi.exe',
        'C:\Program Files\NVIDIA Corporation\NVSMI\nvidia-smi.exe'
    )
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path) {
            return $path
        }
    }
    return $null
}

function Get-NvidiaGpuVramInfo {
    try {
        $smiPath = Get-NvidiaSmiPath
        if (-not $smiPath) {
            [Console]::Error.WriteLine('[ai-commit] Warning: nvidia-smi not found in PATH or standard locations.')
            return @()
        }
        $rawLines = & $smiPath '--query-gpu=index,name,memory.free,memory.total' '--format=csv,noheader,nounits' 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $rawLines) {
            [Console]::Error.WriteLine("[ai-commit] Warning: nvidia-smi exited with code $LASTEXITCODE.")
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
                    Vendor  = 'NVIDIA'
                    FreeGb  = [math]::Round($freeMb / 1024.0, 2)
                    TotalGb = [math]::Round($totalMb / 1024.0, 2)
                }
            }
        }
        return $gpus
    }
    catch {
        [Console]::Error.WriteLine("[ai-commit] Warning: Failed to query nvidia-smi ($($_.Exception.Message)).")
        return @()
    }
}

function Get-IntegratedGpuVramInfo {
    try {
        $adapters = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -and $_.Name -notmatch 'NVIDIA' -and $_.AdapterRAM -gt 0 })
        $gpus = @()
        foreach ($adapter in $adapters) {
            $totalGb = [math]::Round([double]$adapter.AdapterRAM / 1GB, 2)
            $gpus += [PSCustomObject]@{
                Index   = $gpus.Count
                Name    = $adapter.Name.Trim()
                Vendor  = 'Integrated'
                FreeGb  = $totalGb
                TotalGb = $totalGb
            }
        }
        return $gpus
    }
    catch {
        return @()
    }
}

function Select-RoutingTier {
    param(
        [array]$Tiers,
        [object]$PrimaryGpu,
        [object]$IntegratedGpu
    )

    $gpuFreeGb = if ($null -ne $PrimaryGpu) { [double]$PrimaryGpu.FreeGb } else { -1.0 }
    $igpuFreeGb = if ($null -ne $IntegratedGpu) { [double]$IntegratedGpu.FreeGb } else { 0.0 }

    foreach ($tier in $Tiers) {
        if ($tier.UseGpu) {
            # Prefer main GPU whenever it meets the tier's VRAM requirement and has at least as much space as the iGPU
            if ($null -eq $PrimaryGpu) {
                continue
            }
            if ($gpuFreeGb -ge [double]$tier.MinFreeVramGb -and $gpuFreeGb -ge $igpuFreeGb) {
                return $tier
            }
        }
        else {
            return $tier
        }
    }

    return $Tiers[-1]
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
        }
        else {
            $messageLines += $line
        }
    }

    $existingMessage = (($messageLines -join "`n").Trim())
}

# Check available VRAM per GPU and select routing tier
$nvidiaGpus = @(Get-NvidiaGpuVramInfo)
$igpus = @(Get-IntegratedGpuVramInfo)
$primaryGpu = if ($nvidiaGpus.Count -gt 0) { $nvidiaGpus[0] } else { $null }
$integratedGpu = if ($igpus.Count -gt 0) { $igpus[0] } else { $null }

foreach ($gpu in $nvidiaGpus) {
    [Console]::Error.WriteLine("[ai-commit] GPU $($gpu.Index) ($($gpu.Name)): $($gpu.FreeGb.ToString('F2')) GB available / $($gpu.TotalGb.ToString('F2')) GB total")
}
foreach ($igpu in $igpus) {
    [Console]::Error.WriteLine("[ai-commit] iGPU $($igpu.Index) ($($igpu.Name)): $($igpu.FreeGb.ToString('F2')) GB available / $($igpu.TotalGb.ToString('F2')) GB total")
}

$selectedTier = Select-RoutingTier -Tiers $RoutingTiers -PrimaryGpu $primaryGpu -IntegratedGpu $integratedGpu
$useCpuOffload = -not [bool]$selectedTier.UseGpu
$model = if ($env:AI_COMMIT_MODEL) { $env:AI_COMMIT_MODEL } else { [string]$selectedTier.Model }
$numCtx = [int]$selectedTier.NumCtx

$previousCudaVisibleDevices = $env:CUDA_VISIBLE_DEVICES
$hadCudaVisibleDevices = Test-Path Env:CUDA_VISIBLE_DEVICES

try {
    if ($useCpuOffload) {
        $env:CUDA_VISIBLE_DEVICES = '-1'
        $selectedTarget = 'CPU/iGPU fallback (num_gpu=0, CUDA_VISIBLE_DEVICES=-1)'
    }
    else {
        $env:CUDA_VISIBLE_DEVICES = '0'
        $selectedTarget = if ($null -ne $primaryGpu) { "GPU $($primaryGpu.Index) ($($primaryGpu.Name))" } else { 'Default GPU' }
    }

    # Verify Ollama is reachable and resolve model if needed
    try {
        $tagsResp = Invoke-RestMethod -Uri "$ollamaHost/api/tags" -Method Get -TimeoutSec 5
        $availableModels = @($tagsResp.models | ForEach-Object { $_.name })
        if ($availableModels.Count -gt 0 -and ($availableModels -notcontains $model)) {
            $fallback = $null
            if ($useCpuOffload -or $selectedTier.Name -ne 'High') {
                $fallback = $availableModels | Where-Object { $_ -match 'qwen.*coder.*:(7b|3b|1\.5b)' } | Select-Object -First 1
            }
            if (-not $fallback) {
                $fallback = $availableModels | Where-Object { $_ -like 'qwen*coder*' } | Select-Object -First 1
            }
            if ($fallback) {
                [Console]::Error.WriteLine("[ai-commit] Model '$model' not found; using '$fallback'.")
                $model = $fallback
            }
        }
    }
    catch {
        [Console]::Error.WriteLine("[ai-commit] Warning: Ollama not reachable at $ollamaHost ($($_.Exception.Message)). Skipping commit message generation.")
        exit 0
    }

    [Console]::Error.WriteLine("[ai-commit] Selected tier: $($selectedTier.Name) | Target: $selectedTarget | Model: $model")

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
    }
    else {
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
        num_ctx     = $numCtx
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
    }
    catch {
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
    }
    catch {
        [Console]::Error.WriteLine("[ai-commit] Warning: Could not parse JSON from $model. Keeping original message.")
        exit 0
    }

    $allowedTypes = @('feat', 'fix', 'refactor', 'chore', 'docs', 'test', 'build', 'ci', 'perf', 'style')
    $commitType = if ($parsed.PSObject.Properties['type']) { ([string]$parsed.type).Trim().ToLowerInvariant() } else { '' }
    $commitScope = if ($parsed.PSObject.Properties['scope']) { ([string]$parsed.scope).Trim().ToLowerInvariant() } else { '' }
    $isBreaking = if ($parsed.PSObject.Properties['breaking']) { [bool]$parsed.breaking } else { $false }
    $commitSubject = if ($parsed.PSObject.Properties['subject']) { ([string]$parsed.subject).Trim().TrimEnd('.') } else { '' }
    # Strip accidental duplicate Conventional Commit prefix from subject (common with smaller models)
    $commitSubject = [regex]::Replace($commitSubject, '^(?:feat|fix|refactor|chore|docs|test|build|ci|perf|style)(?:\([^)]+\))?!?:\s*', '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase).Trim()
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
    }
    else {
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
    }
    else {
        $finalMessage = $commitMessageLines -join "`n"
        if ($Commit) {
            & git commit --no-verify -m $finalMessage
        }
        else {
            Write-Output $finalMessage
        }
    }
}
finally {
    if ($hadCudaVisibleDevices) {
        $env:CUDA_VISIBLE_DEVICES = $previousCudaVisibleDevices
    }
    else {
        Remove-Item Env:CUDA_VISIBLE_DEVICES -ErrorAction SilentlyContinue
    }
}
