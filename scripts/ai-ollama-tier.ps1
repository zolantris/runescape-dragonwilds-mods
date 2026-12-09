<#
.SYNOPSIS
    Shared VRAM-aware tiered Ollama GPU/CPU routing and chat invocation helper.
.DESCRIPTION
    Dot-source this script from AI-powered tooling (e.g. ai-commit-msg.ps1,
    analyze-crash.ps1) to inspect available GPU/iGPU VRAM, select the best
    routing tier, manage CUDA_VISIBLE_DEVICES safely, and call Ollama's
    /api/chat endpoint with keep_alive=0 so VRAM is immediately freed.
#>

function Get-AiDefaultRoutingTiers {
    param(
        [ValidateSet('Commit', 'Analysis')]
        [string]$Profile = 'Commit'
    )

    if ($Profile -eq 'Analysis') {
        return @(
            # qwen3-coder:30b takes too long for this.
            # @{ Name = 'High'; MinFreeVramGb = 12.0; UseGpu = $true; Model = 'qwen3-coder:30b'; NumCtx = 65536 }
            @{ Name = 'High'; MinFreeVramGb = 12.0; UseGpu = $true; Model = 'qwen2.5-coder:14b'; NumCtx = 65536 }
            @{ Name = 'Medium'; MinFreeVramGb = 8.0; UseGpu = $true; Model = 'qwen2.5-coder:14b'; NumCtx = 32768 }
            @{ Name = 'Compact'; MinFreeVramGb = 5.0; UseGpu = $true; Model = 'qwen2.5-coder:7b'; NumCtx = 32768 }
            @{ Name = 'Fallback'; MinFreeVramGb = 0.0; UseGpu = $false; Model = 'qwen2.5-coder:14b'; NumCtx = 32768 }
        )
    }

    return @(
        # qwen3-coder:30b takes too long for this.
        @{ Name = 'High'; MinFreeVramGb = 12.0; UseGpu = $true; Model = 'qwen2.5-coder:14b'; NumCtx = 32768 }
        @{ Name = 'Medium'; MinFreeVramGb = 5.5; UseGpu = $true; Model = 'qwen2.5-coder:7b'; NumCtx = 32768 }
        @{ Name = 'Compact'; MinFreeVramGb = 2.5; UseGpu = $true; Model = 'qwen2.5-coder:3b'; NumCtx = 16384 }
        @{ Name = 'Fallback'; MinFreeVramGb = 0.0; UseGpu = $false; Model = 'qwen2.5-coder:7b'; NumCtx = 16384 }
    )
}

function Get-AiRoutingTiers {
    param(
        [string]$TiersFile = '',
        [ValidateSet('Commit', 'Analysis')]
        [string]$Profile = 'Commit',
        [string]$LogPrefix = 'ai'
    )

    $tiers = Get-AiDefaultRoutingTiers -Profile $Profile
    $resolvedFile = if (-not [string]::IsNullOrWhiteSpace($TiersFile)) {
        $TiersFile
    }
    elseif ($env:AI_TIERS_FILE) {
        $env:AI_TIERS_FILE
    }
    else {
        ''
    }

    if ($resolvedFile -and (Test-Path -LiteralPath $resolvedFile)) {
        try {
            $loadedTiers = Get-Content -LiteralPath $resolvedFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($loadedTiers) {
                $tiers = @($loadedTiers | ForEach-Object {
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
            [Console]::Error.WriteLine("[$LogPrefix] Warning: Failed to load tiers from '$resolvedFile' ($($_.Exception.Message)). Using built-in tiers.")
        }
    }

    return $tiers
}

function Get-AiOllamaHost {
    $ollamaHost = if ($env:OLLAMA_HOST) { $env:OLLAMA_HOST.TrimEnd('/') } else { 'http://127.0.0.1:11434' }
    if ($ollamaHost -notmatch '^https?://') {
        $ollamaHost = "http://$ollamaHost"
    }
    return $ollamaHost
}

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
    param(
        [string]$LogPrefix = 'ai'
    )

    try {
        $smiPath = Get-NvidiaSmiPath
        if (-not $smiPath) {
            [Console]::Error.WriteLine("[$LogPrefix] Warning: nvidia-smi not found in PATH or standard locations.")
            return @()
        }
        $rawLines = & $smiPath '--query-gpu=index,name,memory.free,memory.total' '--format=csv,noheader,nounits' 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $rawLines) {
            [Console]::Error.WriteLine("[$LogPrefix] Warning: nvidia-smi exited with code $LASTEXITCODE.")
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
        [Console]::Error.WriteLine("[$LogPrefix] Warning: Failed to query nvidia-smi ($($_.Exception.Message)).")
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

function Select-AiRoutingTier {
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

function Invoke-AiTieredChat {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SystemPrompt,

        [Parameter(Mandatory = $true)]
        [string]$UserPrompt,

        [Parameter(Mandatory = $false)]
        [hashtable]$JsonSchema = $null,

        [Parameter(Mandatory = $false)]
        [double]$Temperature = 0.2,

        [Parameter(Mandatory = $false)]
        [int]$TimeoutSec = 120,

        [Parameter(Mandatory = $false)]
        [string]$ModelOverride = '',

        [Parameter(Mandatory = $false)]
        [string]$TiersFile = '',

        [Parameter(Mandatory = $false)]
        [ValidateSet('Commit', 'Analysis')]
        [string]$Profile = 'Commit',

        [Parameter(Mandatory = $false)]
        [string]$LogPrefix = 'ai',

        [Parameter(Mandatory = $false)]
        [string]$TaskDescription = 'Generating response',

        [Parameter(Mandatory = $false)]
        [object]$KeepAlive = 0
    )

    $ollamaHost = Get-AiOllamaHost
    $routingTiers = Get-AiRoutingTiers -TiersFile $TiersFile -Profile $Profile -LogPrefix $LogPrefix

    $nvidiaGpus = @(Get-NvidiaGpuVramInfo -LogPrefix $LogPrefix)
    $igpus = @(Get-IntegratedGpuVramInfo)
    $primaryGpu = if ($nvidiaGpus.Count -gt 0) { $nvidiaGpus[0] } else { $null }
    $integratedGpu = if ($igpus.Count -gt 0) { $igpus[0] } else { $null }

    foreach ($gpu in $nvidiaGpus) {
        [Console]::Error.WriteLine("[$LogPrefix] GPU $($gpu.Index) ($($gpu.Name)): $($gpu.FreeGb.ToString('F2')) GB available / $($gpu.TotalGb.ToString('F2')) GB total")
    }
    foreach ($igpu in $igpus) {
        [Console]::Error.WriteLine("[$LogPrefix] iGPU $($igpu.Index) ($($igpu.Name)): $($igpu.FreeGb.ToString('F2')) GB available / $($igpu.TotalGb.ToString('F2')) GB total")
    }

    $selectedTier = Select-AiRoutingTier -Tiers $routingTiers -PrimaryGpu $primaryGpu -IntegratedGpu $integratedGpu
    $useCpuOffload = -not [bool]$selectedTier.UseGpu
    $model = if (-not [string]::IsNullOrWhiteSpace($ModelOverride)) { $ModelOverride } else { [string]$selectedTier.Model }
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
                if ($Profile -eq 'Analysis') {
                    foreach ($pattern in @('qwen.*coder.*:(30b|32b)', 'deepseek-r1.*:(32b|14b)', 'qwen3.*:(30b|32b|14b)', 'qwen.*coder.*:(14b|7b)')) {
                        $fallback = $availableModels | Where-Object { $_ -match $pattern } | Select-Object -First 1
                        if ($fallback) { break }
                    }
                }
                elseif ($useCpuOffload -or $selectedTier.Name -ne 'High') {
                    $fallback = $availableModels | Where-Object { $_ -match 'qwen.*coder.*:(7b|3b|1\.5b)' } | Select-Object -First 1
                }
                if (-not $fallback) {
                    $fallback = $availableModels | Where-Object { $_ -like 'qwen*coder*' } | Select-Object -First 1
                }
                if ($fallback) {
                    [Console]::Error.WriteLine("[$LogPrefix] Model '$model' not found; using '$fallback'.")
                    $model = $fallback
                }
            }
        }
        catch {
            return [PSCustomObject]@{
                Success    = $false
                Error      = "Ollama not reachable at $ollamaHost ($($_.Exception.Message))"
                Content    = ''
                RawContent = ''
                Model      = $model
                Tier       = [string]$selectedTier.Name
                Target     = $selectedTarget
            }
        }

        [Console]::Error.WriteLine("[$LogPrefix] Selected tier: $($selectedTier.Name) | Target: $selectedTarget | Model: $model")

        $ollamaOptions = @{
            temperature = $Temperature
            num_ctx     = $numCtx
        }
        if ($useCpuOffload) {
            # Force Ollama daemon to keep 0 layers on GPU so the active game's VRAM is untouched
            $ollamaOptions['num_gpu'] = 0
        }

        $payloadObj = @{
            model      = $model
            stream     = $false
            keep_alive = $KeepAlive
            messages   = @(
                @{ role = 'system'; content = $SystemPrompt },
                @{ role = 'user'; content = $UserPrompt }
            )
            options    = $ollamaOptions
        }
        if ($null -ne $JsonSchema) {
            $payloadObj['format'] = $JsonSchema
        }

        $payload = $payloadObj | ConvertTo-Json -Depth 10

        [Console]::Error.WriteLine("[$LogPrefix] $TaskDescription with $model...")

        try {
            $response = Invoke-RestMethod `
                -Uri "$ollamaHost/api/chat" `
                -Method Post `
                -ContentType 'application/json; charset=utf-8' `
                -Body ([System.Text.Encoding]::UTF8.GetBytes($payload)) `
                -TimeoutSec $TimeoutSec
        }
        catch {
            return [PSCustomObject]@{
                Success    = $false
                Error      = "Failed to generate response ($($_.Exception.Message))"
                Content    = ''
                RawContent = ''
                Model      = $model
                Tier       = [string]$selectedTier.Name
                Target     = $selectedTarget
            }
        }

        $rawContent = ''
        if ($response -and $response.message -and $response.message.content) {
            $rawContent = [string]$response.message.content
        }

        # Strip any <think>...</think> blocks
        $cleanContent = [regex]::Replace($rawContent, '(?is)<think>[\s\S]*?</think>', '').Trim()
        if ($null -ne $JsonSchema -and $cleanContent -match '^```(?:json)?\s*([\s\S]*?)\s*```$') {
            $cleanContent = $Matches[1].Trim()
        }

        return [PSCustomObject]@{
            Success    = $true
            Error      = ''
            Content    = $cleanContent
            RawContent = $rawContent
            Model      = $model
            Tier       = [string]$selectedTier.Name
            Target     = $selectedTarget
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
}

function Split-UnifiedDiffByFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DiffText
    )

    $files = @()
    if ([string]::IsNullOrWhiteSpace($DiffText)) {
        return $files
    }

    $normalized = $DiffText -replace "`r`n", "`n"
    $parts = [regex]::Split($normalized, '(?m)(?=^diff --git )')
    foreach ($part in $parts) {
        if ([string]::IsNullOrWhiteSpace($part)) { continue }
        $trimmed = $part.Trim()
        if (-not $trimmed.StartsWith('diff --git ')) { continue }

        $firstLine = ($trimmed -split "`n", 2)[0]
        $filePath = 'unknown'
        if ($firstLine -match '^diff --git a/(.+?) b/(.+)$') {
            $filePath = $Matches[2].Trim()
        }

        $files += [PSCustomObject]@{
            Path = $filePath
            Diff = $trimmed
        }
    }

    return $files
}

function Invoke-AiPerFileDiffSummary {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DiffText,

        [Parameter(Mandatory = $false)]
        [string]$ModelOverride = '',

        [Parameter(Mandatory = $false)]
        [string]$TiersFile = '',

        [Parameter(Mandatory = $false)]
        [ValidateSet('Commit', 'Analysis')]
        [string]$Profile = 'Commit',

        [Parameter(Mandatory = $false)]
        [string]$LogPrefix = 'ai',

        [Parameter(Mandatory = $false)]
        [int]$TimeoutSec = 120,

        [Parameter(Mandatory = $false)]
        [int]$MaxSinglePassChars = 24000,

        [Parameter(Mandatory = $false)]
        [int]$MaxCharsPerFile = 12000
    )

    if ($DiffText.Length -le $MaxSinglePassChars) {
        return $null
    }

    $fileDiffs = @(Split-UnifiedDiffByFile -DiffText $DiffText)
    if ($fileDiffs.Count -lt 2) {
        return $null
    }

    $fileSystemPrompt = @"
You are a senior software engineer summarizing the exact change in a SINGLE file diff.
Return ONLY valid JSON matching the schema.

Rules:
- change_type: one of feat, fix, refactor, test, docs, config, chore.
  - Use "fix" for bug fixes, broken triggers/combos, nil/crash guards, or correcting wrong behavior.
  - Use "feat" ONLY for genuinely new user-facing capabilities or options.
- user_impact: plain-language description of what players/users notice or can now do because of this file's change, or empty string "" if internal/test/refactor only.
- summary: 1-2 concise, concrete sentences explaining what actually changed in this file. NEVER use vague filler like "enhanced handling", "improved logic", or "various updates".
"@

    $fileSchema = @{
        type       = 'object'
        properties = @{
            change_type = @{
                type = 'string'
                enum = @('feat', 'fix', 'refactor', 'test', 'docs', 'config', 'chore')
            }
            user_impact = @{ type = 'string' }
            summary     = @{ type = 'string' }
        }
        required   = @('change_type', 'user_impact', 'summary')
    }

    $summaryLines = @()
    $index = 0
    foreach ($f in $fileDiffs) {
        $index++
        $patch = $f.Diff
        if ($patch.Length -gt $MaxCharsPerFile) {
            $patch = $patch.Substring(0, $MaxCharsPerFile) + "`n... [file diff truncated at $MaxCharsPerFile chars]"
        }

        $fileUserPrompt = @"
File: $($f.Path)

Diff:
$patch
"@

        $res = Invoke-AiTieredChat `
            -SystemPrompt $fileSystemPrompt `
            -UserPrompt $fileUserPrompt `
            -JsonSchema $fileSchema `
            -Temperature 0.2 `
            -TimeoutSec $TimeoutSec `
            -ModelOverride $ModelOverride `
            -TiersFile $TiersFile `
            -Profile $Profile `
            -LogPrefix $LogPrefix `
            -TaskDescription "Summarizing file $index/$($fileDiffs.Count): $($f.Path)" `
            -KeepAlive '2m'

        if (-not $res.Success -or [string]::IsNullOrWhiteSpace($res.Content)) {
            $summaryLines += "- ``$($f.Path)``: [summary unavailable; see diff stat]"
            continue
        }

        try {
            $parsed = $res.Content | ConvertFrom-Json
            $ctype = if ($parsed.PSObject.Properties['change_type']) { ([string]$parsed.change_type).Trim().ToLowerInvariant() } else { 'chore' }
            $fsum = if ($parsed.PSObject.Properties['summary']) { ([string]$parsed.summary -replace "`r?`n", ' ').Trim() } else { '' }
            $uimp = if ($parsed.PSObject.Properties['user_impact']) { ([string]$parsed.user_impact -replace "`r?`n", ' ').Trim() } else { '' }

            $line = "- ``$($f.Path)`` [$ctype]: $fsum"
            if (-not [string]::IsNullOrWhiteSpace($uimp)) {
                $line += " | User impact: $uimp"
            }
            $summaryLines += $line
        }
        catch {
            $summaryLines += "- ``$($f.Path)``: [summary parse failed; see diff stat]"
        }
    }

    if ($summaryLines.Count -eq 0) {
        return $null
    }

    return ($summaryLines -join "`n")
}
