<#
.SYNOPSIS
Creates or updates a GitHub Pull Request with AI-generated Description and Risks using a local Ollama Llama model.

.DESCRIPTION
- Syncs origin/<base> (default: main) and origin/<target> (default: current branch) before running.
- When running on the current branch, pushes latest commits to origin first.
- Computes the diff strictly against remote refs (origin/<base>...origin/<target>), never local uncommitted changes.
- Summarizes the diff via local Ollama (default: qwen3-coder:30b) into a Description and a color-coded Risks table.
- With -u / --update, updates ONLY the Description and Risks sections of the existing PR, preserving all other content.

.EXAMPLE
.\scripts\create-pr.ps1
.\scripts\create-pr.ps1 --base develop --target feature/my-branch
.\scripts\create-pr.ps1 -u
.\scripts\create-pr.ps1 --update --model qwen3-coder:30b --dry-run
#>

[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RawArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$script:DefaultBase = "main"
$script:DefaultModel = if ($env:PR_AI_MODEL) { $env:PR_AI_MODEL } else { "qwen3-coder:30b" }
$script:OllamaUrl = if ($env:OLLAMA_HOST) { $env:OLLAMA_HOST.TrimEnd("/") } else { "http://127.0.0.1:11434" }
$script:MaxDiffChars = 24000

function Show-Usage {
    @"
Usage:
  .\scripts\create-pr.ps1 [options]
  .\mod.ps1 pr [options]

Options:
  --base <branch>      Base branch to target (default: main)
  --target <branch>    Head branch to summarize (default: current branch)
  -u, --update         Update existing PR's Description and Risks sections only
  --model <name>       Local Ollama model (default: qwen3-coder:30b or `$env:PR_AI_MODEL)
  --title <text>       Explicit PR title (create mode only)
  --draft              Create PR as a draft (create mode only)
  --skip-summary       Skip Ollama AI summarization; just push and create PR from template
  --dry-run            Print generated Description & Risks without creating/updating PR
  -h, --help           Show this help message
"@ | Write-Host
}

function Parse-PrCliArgs {
    param([string[]]$Arguments = @())

    $opts = [ordered]@{
        Base        = $script:DefaultBase
        Target      = $null
        Update      = $false
        Model       = $script:DefaultModel
        Title       = $null
        Draft       = $false
        SkipSummary = $false
        DryRun      = $false
        Help        = $false
    }

    $i = 0
    while ($i -lt $Arguments.Count) {
        $arg = $Arguments[$i]
        if ([string]::IsNullOrWhiteSpace($arg)) {
            $i++
            continue
        }
        switch -Regex ($arg) {
            '^(--help|-h|-Help)$' {
                $opts.Help = $true
                $i++
            }
            '^(--update|-u|-Update)$' {
                $opts.Update = $true
                $i++
            }
            '^(--draft|-Draft)$' {
                $opts.Draft = $true
                $i++
            }
            '^(--skip-summary|-SkipSummary)$' {
                $opts.SkipSummary = $true
                $i++
            }
            '^(--dry-run|-DryRun)$' {
                $opts.DryRun = $true
                $i++
            }
            '^(--base|-Base)$' {
                if ($i + 1 -ge $Arguments.Count) { throw "Missing value for '$arg'." }
                $opts.Base = $Arguments[$i + 1]
                $i += 2
            }
            '^(--target|-Target)$' {
                if ($i + 1 -ge $Arguments.Count) { throw "Missing value for '$arg'." }
                $opts.Target = $Arguments[$i + 1]
                $i += 2
            }
            '^(--model|-Model)$' {
                if ($i + 1 -ge $Arguments.Count) { throw "Missing value for '$arg'." }
                $opts.Model = $Arguments[$i + 1]
                $i += 2
            }
            '^(--title|-Title)$' {
                if ($i + 1 -ge $Arguments.Count) { throw "Missing value for '$arg'." }
                $opts.Title = $Arguments[$i + 1]
                $i += 2
            }
            default {
                throw "Unknown argument: '$arg'. Run with --help for usage."
            }
        }
    }

    return [PSCustomObject]$opts
}

function Invoke-Git {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$GitArgs,
        [switch]$AllowFailure
    )
    $output = & git -C $script:RepoRoot @GitArgs 2>&1
    $exitCode = $LASTEXITCODE
    if (-not $AllowFailure -and $exitCode -ne 0) {
        $msg = ($output | Out-String).Trim()
        throw "git $($GitArgs -join ' ') failed (exit $exitCode): $msg"
    }
    return [PSCustomObject]@{
        ExitCode = $exitCode
        Output   = ($output | Out-String)
        Lines    = @($output | ForEach-Object { [string]$_ })
    }
}

function Format-RiskLevelBadge {
    param([string]$Level)
    if ([string]::IsNullOrWhiteSpace($Level)) {
        return "🟢 Low"
    }
    switch ($Level.Trim().ToLowerInvariant()) {
        "high" { return "🔴 High" }
        "medium" { return "🟡 Medium" }
        "low" { return "🟢 Low" }
        default { return "🟢 Low" }
    }
}

function Escape-MarkdownCell {
    param([string]$Text)
    if ($null -eq $Text) { return "" }
    $cleaned = ($Text -replace "`r?`n", " ").Trim()
    return ($cleaned -replace '\|', '\|')
}

function Format-RisksMarkdown {
    param([object[]]$Risks)

    if ($null -eq $Risks -or $Risks.Count -eq 0) {
        return "No risks identified."
    }

    $validRisks = @()
    foreach ($r in $Risks) {
        if ($null -eq $r) { continue }
        $desc = if ($r.PSObject.Properties['description']) { [string]$r.description } else { "" }
        if ([string]::IsNullOrWhiteSpace($desc)) { continue }
        $type = if ($r.PSObject.Properties['type'] -and -not [string]::IsNullOrWhiteSpace([string]$r.type)) {
            [string]$r.type
        }
        else {
            "General"
        }
        $level = if ($r.PSObject.Properties['level']) { [string]$r.level } else { "Low" }
        $validRisks += [PSCustomObject]@{
            Description = Escape-MarkdownCell $desc
            Type        = Escape-MarkdownCell $type
            Level       = Format-RiskLevelBadge $level
        }
    }

    if ($validRisks.Count -eq 0) {
        return "No risks identified."
    }

    $lines = @(
        "| Risk Description | Risk Type | Risk Level |"
        "| --- | --- | --- |"
    )
    foreach ($vr in $validRisks) {
        $lines += "| $($vr.Description) | $($vr.Type) | $($vr.Level) |"
    }
    return ($lines -join "`n")
}

function Replace-MarkerOrHeadingSection {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Body,
        [Parameter(Mandatory = $true)]
        [string]$MarkerName,
        [Parameter(Mandatory = $true)]
        [string]$HeadingTitle,
        [Parameter(Mandatory = $true)]
        [string]$NewContent
    )

    $startMarker = "<!-- AI:$($MarkerName):START -->"
    $endMarker = "<!-- AI:$($MarkerName):END -->"
    $normalizedNew = $NewContent.Trim()
    $wrappedBlock = "$startMarker`n$normalizedNew`n$endMarker"

    # Normalize line endings to LF for reliable matching
    $normalized = $Body -replace "`r`n", "`n"

    # 1. Prefer HTML comment markers
    $markerPattern = [regex]::Escape($startMarker) + '[\s\S]*?' + [regex]::Escape($endMarker)
    if ([regex]::IsMatch($normalized, $markerPattern)) {
        return [regex]::Replace(
            $normalized,
            $markerPattern,
            [System.Text.RegularExpressions.MatchEvaluator] { param($m) $wrappedBlock },
            1
        )
    }

    # 2. Fallback: match Markdown heading (## Description / ## Risks) up to next ## heading or EOF
    $headingPattern = '(?ms)(^##\s+' + [regex]::Escape($HeadingTitle) + '\s*\n)(.*?)(?=^##\s+|\z)'
    if ([regex]::IsMatch($normalized, $headingPattern)) {
        return [regex]::Replace(
            $normalized,
            $headingPattern,
            [System.Text.RegularExpressions.MatchEvaluator] {
                param($m)
                return "$($m.Groups[1].Value)$wrappedBlock`n`n"
            },
            1
        )
    }

    # 3. If neither marker nor heading exists, append the section cleanly
    $trimmed = $normalized.TrimEnd()
    if ([string]::IsNullOrEmpty($trimmed)) {
        return "## $HeadingTitle`n$wrappedBlock`n"
    }
    return "$trimmed`n`n## $HeadingTitle`n$wrappedBlock`n"
}

function Update-PrBodySections {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExistingBody,
        [Parameter(Mandatory = $true)]
        [string]$DescriptionMarkdown,
        [Parameter(Mandatory = $true)]
        [string]$RisksMarkdown
    )

    $updated = Replace-MarkerOrHeadingSection `
        -Body $ExistingBody `
        -MarkerName "DESCRIPTION" `
        -HeadingTitle "Description" `
        -NewContent $DescriptionMarkdown

    $updated = Replace-MarkerOrHeadingSection `
        -Body $updated `
        -MarkerName "RISKS" `
        -HeadingTitle "Risks" `
        -NewContent $RisksMarkdown

    return $updated.TrimEnd() + "`n"
}

function Test-OllamaModelAvailable {
    param([string]$ModelName)

    try {
        $resp = Invoke-RestMethod -Uri "$($script:OllamaUrl)/api/tags" -Method Get -TimeoutSec 5
    }
    catch {
        throw "Could not reach local Ollama at $($script:OllamaUrl). Start Ollama (e.g. 'ollama serve') and try again. Details: $($_.Exception.Message)"
    }

    $models = @()
    if ($resp -and $resp.models) {
        $models = @($resp.models | ForEach-Object { [string]$_.name })
    }

    $found = $false
    foreach ($m in $models) {
        if ($m -ieq $ModelName -or $m -ieq "${ModelName}:latest") {
            $found = $true
            break
        }
    }

    if (-not $found) {
        $availableList = if ($models.Count -gt 0) { $models -join ", " } else { "(none)" }
        $msg = @"
Ollama model '$ModelName' is not installed locally.

Recommended: install it with:
  ollama pull $ModelName

Or specify another installed/newer model via --model <name> (or set `$env:PR_AI_MODEL).
Installed local models: $availableList
"@
        throw $msg.TrimEnd()
    }
}

function Invoke-OllamaPrSummary {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ModelName,
        [Parameter(Mandatory = $true)]
        [string]$BaseBranch,
        [Parameter(Mandatory = $true)]
        [string]$TargetBranch,
        [Parameter(Mandatory = $true)]
        [string]$CommitLog,
        [Parameter(Mandatory = $true)]
        [string]$DiffStat,
        [Parameter(Mandatory = $true)]
        [string]$DiffPatch
    )

    $systemPrompt = @"
You are a senior software engineer writing a concise, accurate GitHub Pull Request summary and risk assessment based strictly on the provided git commits and diff.

Return ONLY valid JSON matching this exact schema:
{
  "description": "string (concise markdown summary of what changed and why; use bullet points when helpful)",
  "risks": [
    {
      "description": "string (concrete, specific risk introduced by this diff)",
      "type": "string (e.g., Breaking Change, Regression, Performance, Security, Data/Config, Compatibility)",
      "level": "High | Medium | Low"
    }
  ]
}

Rules for risks:
- Be conservative and realistic. Do NOT invent or pad risks.
- Only include real, concrete risks directly evidenced by the diff (e.g., breaking API/config changes, data loss, subtle regressions, security issues, performance bottlenecks).
- Routine refactors, documentation updates, tests, and low-impact additions with no meaningful risk MUST result in an empty risks array: [].
- Level must be strictly one of: High, Medium, Low.
"@

    $userPrompt = @"
Base branch: origin/$BaseBranch
Target branch: origin/$TargetBranch

Commits:
$CommitLog

Diff stat:
$DiffStat

Diff:
$DiffPatch
"@

    $jsonSchema = @{
        type       = "object"
        properties = @{
            description = @{ type = "string" }
            risks       = @{
                type  = "array"
                items = @{
                    type       = "object"
                    properties = @{
                        description = @{ type = "string" }
                        type        = @{ type = "string" }
                        level       = @{ type = "string"; enum = @("High", "Medium", "Low") }
                    }
                    required   = @("description", "type", "level")
                }
            }
        }
        required   = @("description", "risks")
    }

    $body = @{
        model    = $ModelName
        stream   = $false
        format   = $jsonSchema
        options  = @{
            temperature = 0.2
            num_ctx     = 32768
        }
        messages = @(
            @{ role = "system"; content = $systemPrompt }
            @{ role = "user"; content = $userPrompt }
        )
    } | ConvertTo-Json -Depth 10

    Write-Host "Summarizing diff with local Ollama model '$ModelName'..." -ForegroundColor Cyan
    $resp = Invoke-RestMethod `
        -Uri "$($script:OllamaUrl)/api/chat" `
        -Method Post `
        -ContentType "application/json; charset=utf-8" `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) `
        -TimeoutSec 300

    $rawContent = [string]$resp.message.content
    if ([string]::IsNullOrWhiteSpace($rawContent)) {
        throw "Ollama returned an empty response."
    }

    # Strip any <think>...</think> blocks (e.g. Qwen3 reasoning tokens) and accidental markdown code fences
    $cleanJson = ([regex]::Replace($rawContent, '(?is)<think>[\s\S]*?</think>', '')).Trim()
    if ($cleanJson -match '^```(?:json)?\s*([\s\S]*?)\s*```$') {
        $cleanJson = $Matches[1].Trim()
    }

    try {
        $parsed = $cleanJson | ConvertFrom-Json
    }
    catch {
        throw "Failed to parse JSON from Ollama response: $($_.Exception.Message)`nRaw response:`n$rawContent"
    }

    if (-not $parsed.PSObject.Properties['description'] -or [string]::IsNullOrWhiteSpace([string]$parsed.description)) {
        throw "Ollama response did not include a non-empty 'description' field.`nRaw response:`n$rawContent"
    }
    $desc = ([string]$parsed.description).Trim()

    $risks = @()
    if ($parsed.PSObject.Properties['risks'] -and $null -ne $parsed.risks) {
        $risks = @($parsed.risks)
    }

    return [PSCustomObject]@{
        Description = $desc
        Risks       = $risks
    }
}

function Get-FilteredRemoteDiff {
    param(
        [string]$BaseBranch,
        [string]$TargetBranch,
        [int]$MaxChars = $script:MaxDiffChars
    )

    $range = "origin/$BaseBranch...origin/$TargetBranch"
    $diffArgs = @(
        "diff", $range, "--",
        ".",
        ":(exclude)*package-lock.json",
        ":(exclude)*pnpm-lock.yaml",
        ":(exclude)*yarn.lock",
        ":(exclude)*.min.js",
        ":(exclude)*.min.css",
        ":(exclude)*.lcov"
    )
    $res = Invoke-Git -GitArgs $diffArgs
    $patch = $res.Output
    if ($patch.Length -gt $MaxChars) {
        $patch = $patch.Substring(0, $MaxChars) + "`n`n[Diff truncated at $MaxChars characters; see diff stat above for full file list.]"
    }
    return $patch
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Get-DefaultPrTitle {
    param(
        [string]$TargetBranch,
        [string[]]$CommitLines
    )
    if ($CommitLines.Count -eq 1 -and $CommitLines[0] -match '^[0-9a-f]+\s+(.+)$') {
        return $Matches[1].Trim()
    }
    $cleanBranch = ($TargetBranch -replace '^[^/]+/', '') -replace '[-_]+', ' '
    if ([string]::IsNullOrWhiteSpace($cleanBranch)) {
        return $TargetBranch
    }
    return (Get-Culture).TextInfo.ToTitleCase($cleanBranch.ToLowerInvariant())
}

function Invoke-CreatePrMain {
    param([string[]]$Arguments = @())

    $opts = Parse-PrCliArgs -Arguments $Arguments
    if ($opts.Help) {
        Show-Usage
        return
    }

    # Preflight: git & gh
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "git is not installed or not in PATH."
    }
    if (-not $opts.DryRun) {
        if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
            throw "GitHub CLI (gh) is not installed or not in PATH."
        }
        & gh auth status 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "GitHub CLI is not authenticated. Run 'gh auth login' first."
        }
    }

    if ($opts.SkipSummary -and $opts.Update) {
        throw "Cannot combine --skip-summary with -u/--update (update mode only updates AI-generated Description and Risks)."
    }

    if (-not $opts.SkipSummary) {
        Test-OllamaModelAvailable -ModelName $opts.Model
    }

    # Resolve current branch and target branch
    $currentBranch = (Invoke-Git -GitArgs @("rev-parse", "--abbrev-ref", "HEAD")).Output.Trim()
    if ($currentBranch -eq "HEAD" -and [string]::IsNullOrWhiteSpace($opts.Target)) {
        throw "Repository is in detached HEAD state. Specify --target <branch>."
    }

    $targetBranch = if ([string]::IsNullOrWhiteSpace($opts.Target)) { $currentBranch } else { $opts.Target.Trim() }
    $baseBranch = $opts.Base.Trim()
    $isCurrentBranch = ($targetBranch -ceq $currentBranch)

    if ($targetBranch -ceq $baseBranch) {
        throw "Target branch '$targetBranch' cannot be the same as base branch '$baseBranch'."
    }

    # Push latest commits if running on the current branch
    if ($isCurrentBranch) {
        $status = (Invoke-Git -GitArgs @("status", "--porcelain")).Output.Trim()
        if (-not [string]::IsNullOrWhiteSpace($status)) {
            Write-Warning "You have uncommitted local changes. The PR summary only inspects pushed commits on origin/$targetBranch."
        }
        Write-Host "Pushing current branch '$targetBranch' to origin..." -ForegroundColor Cyan
        Invoke-Git -GitArgs @("push", "-u", "origin", $targetBranch) | Out-Null
    }

    # Always sync origin/<base> and origin/<target>
    Write-Host "Syncing origin/$baseBranch and origin/$targetBranch..." -ForegroundColor Cyan
    Invoke-Git -GitArgs @("fetch", "origin", $baseBranch) | Out-Null
    Invoke-Git -GitArgs @("fetch", "origin", $targetBranch) | Out-Null

    # Gather strictly remote commit log and diff
    $logRes = Invoke-Git -GitArgs @("log", "origin/$baseBranch..origin/$targetBranch", "--oneline")
    $commitLines = @($logRes.Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($commitLines.Count -eq 0) {
        throw "No commits found on origin/$targetBranch ahead of origin/$baseBranch."
    }

    $summary = $null
    $risksMarkdown = $null
    if (-not $opts.SkipSummary) {
        $diffStat = (Invoke-Git -GitArgs @("diff", "--stat", "origin/$baseBranch...origin/$targetBranch")).Output.Trim()
        $diffPatch = Get-FilteredRemoteDiff -BaseBranch $baseBranch -TargetBranch $targetBranch

        # Run local Ollama summarization
        $summary = Invoke-OllamaPrSummary `
            -ModelName $opts.Model `
            -BaseBranch $baseBranch `
            -TargetBranch $targetBranch `
            -CommitLog ($commitLines -join "`n") `
            -DiffStat $diffStat `
            -DiffPatch $diffPatch

        $risksMarkdown = Format-RisksMarkdown -Risks $summary.Risks
    }

    if ($opts.DryRun) {
        Write-Host "`n--- DRY RUN OUTPUT ---" -ForegroundColor Yellow
        Write-Host "Base:   origin/$baseBranch"
        Write-Host "Target: origin/$targetBranch"
        Write-Host "Mode:   $(if ($opts.Update) { 'Update' } else { 'Create' })"
        if ($opts.SkipSummary) {
            Write-Host "Summary: Skipped (--skip-summary; PR will use .github/pull_request_template.md as-is)"
        }
        else {
            Write-Host "`n## Description`n$($summary.Description)"
            Write-Host "`n## Risks`n$risksMarkdown"
        }
        Write-Host "`n--- END DRY RUN ---" -ForegroundColor Yellow
        return
    }

    $tempBodyFile = [System.IO.Path]::GetTempFileName()
    try {
        if ($opts.Update) {
            Write-Host "Fetching existing PR for branch '$targetBranch'..." -ForegroundColor Cyan
            $prJsonRaw = & gh pr view $targetBranch --json number, body, url 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "No existing PR found for branch '$targetBranch' (run without -u/--update to create one). Details: $($prJsonRaw | Out-String)"
            }
            $prInfo = ($prJsonRaw | Out-String) | ConvertFrom-Json
            $existingBody = if ($null -ne $prInfo.body) { [string]$prInfo.body } else { "" }

            $updatedBody = Update-PrBodySections `
                -ExistingBody $existingBody `
                -DescriptionMarkdown $summary.Description `
                -RisksMarkdown $risksMarkdown

            Write-Utf8NoBom -Path $tempBodyFile -Content $updatedBody
            Write-Host "Updating PR #$($prInfo.number) ($($prInfo.url))..." -ForegroundColor Cyan
            & gh pr edit $prInfo.number --body-file $tempBodyFile
            if ($LASTEXITCODE -ne 0) {
                throw "gh pr edit failed with exit code $LASTEXITCODE."
            }
            Write-Host "Updated PR #$($prInfo.number): $($prInfo.url)" -ForegroundColor Green
        }
        else {
            # Load PR template
            $templatePath = Join-Path $script:RepoRoot ".github\pull_request_template.md"
            $templateBody = if (Test-Path -LiteralPath $templatePath -PathType Leaf) {
                Get-Content -LiteralPath $templatePath -Raw
            }
            else {
                "## Description`n<!-- AI:DESCRIPTION:START -->`n<!-- AI:DESCRIPTION:END -->`n`n## Risks`n<!-- AI:RISKS:START -->`n<!-- AI:RISKS:END -->`n"
            }

            $prBody = if ($opts.SkipSummary) {
                $templateBody
            }
            else {
                Update-PrBodySections `
                    -ExistingBody $templateBody `
                    -DescriptionMarkdown $summary.Description `
                    -RisksMarkdown $risksMarkdown
            }

            Write-Utf8NoBom -Path $tempBodyFile -Content $prBody

            $title = if (-not [string]::IsNullOrWhiteSpace($opts.Title)) {
                $opts.Title.Trim()
            }
            else {
                Get-DefaultPrTitle -TargetBranch $targetBranch -CommitLines $commitLines
            }

            $ghArgs = @("pr", "create", "--base", $baseBranch, "--head", $targetBranch, "--title", $title, "--body-file", $tempBodyFile)
            if ($opts.Draft) {
                $ghArgs += "--draft"
            }

            Write-Host "Creating PR '$title' ($targetBranch -> $baseBranch)..." -ForegroundColor Cyan
            & gh @ghArgs
            if ($LASTEXITCODE -ne 0) {
                throw "gh pr create failed with exit code $LASTEXITCODE."
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempBodyFile) {
            Remove-Item -LiteralPath $tempBodyFile -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-CreatePrMain -Arguments $RawArgs
}
