<#
.SYNOPSIS
Creates or updates a GitHub Pull Request with AI-generated Description and Risks using a local Ollama Llama model.

.DESCRIPTION
- Syncs origin/<base> (default: main) and origin/<target> (default: current branch) before running.
- When running on the current branch, pushes latest commits to origin first (unless --squash is used).
- Computes the diff strictly against remote refs (origin/<base>...origin/<target>), never local uncommitted changes (or origin/<base>...HEAD when --squash is used).
- Summarizes the diff via local Ollama (default: qwen2.5-coder:14b) into a Description and a color-coded Risks table.
- With -u / --update, updates ONLY the Description and Risks sections of the existing PR, preserving all other content.
- With --squash, generates a Conventional Commit message summarizing the entire PR diff, squashes all branch commits into a single commit, and force-pushes with lease.

.EXAMPLE
.\scripts\create-pr.ps1
.\scripts\create-pr.ps1 --base develop --target feature/my-branch
.\scripts\create-pr.ps1 -u
.\scripts\create-pr.ps1 --update --model qwen3-coder:30b --dry-run
.\scripts\create-pr.ps1 --squash --dry-run
.\scripts\create-pr.ps1 --squash -u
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
$script:DefaultModel = if ($env:PR_AI_MODEL) { $env:PR_AI_MODEL } else { "" }
$script:MaxDiffChars = 24000

. (Join-Path $PSScriptRoot "ai-ollama-tier.ps1")

function Show-Usage {
    @"
Usage:
  .\scripts\create-pr.ps1 [options]
  .\mod.ps1 pr [options]

Options:
  --base <branch>      Base branch to target (default: main)
  --target <branch>    Head branch to summarize (default: current branch)
  -u, --update         Update existing PR's Description and Risks (creates PR if none exists)
  --model <name>       Override local Ollama model (default: VRAM-aware tier via ai-ollama-tier.ps1, or `$env:PR_AI_MODEL)
  --title <text>       Explicit PR title (create mode only)
  --draft              Create PR as a draft (create mode only)
  --auto-merge         Enable rebase auto-merge on the PR after creating/updating it
  --squash             Squash branch commits into one AI-summarized commit and force-push with lease
  --skip-summary       Skip Ollama AI summarization; just push and create PR from template
  --dry-run            Print generated output (including squash message) without squashing, pushing, or updating PR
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
        AutoMerge   = $false
        Squash      = $false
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
            '^(--auto-merge|-AutoMerge)$' {
                $opts.AutoMerge = $true
                $i++
            }
            '^(--squash|-Squash)$' {
                $opts.Squash = $true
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

function Format-BulletLines {
    param([object[]]$Items)
    $lines = @()
    if ($null -eq $Items) { return $lines }
    foreach ($item in $Items) {
        if ($null -eq $item) { continue }
        $text = ([string]$item -replace "`r?`n", " ").Trim()
        $text = [regex]::Replace($text, '^[-*•]\s+', '').Trim()
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $lines += "- $text"
        }
    }
    return $lines
}

function Format-PrDescriptionMarkdown {
    param(
        [object[]]$UserFacingChanges,
        [object[]]$TechnicalChanges
    )

    $userLines = @(Format-BulletLines -Items $UserFacingChanges)
    $techLines = @(Format-BulletLines -Items $TechnicalChanges)

    $sections = @()
    if ($userLines.Count -gt 0) {
        $sections += "### User-Facing Changes`n" + ($userLines -join "`n")
    }
    else {
        $sections += "### User-Facing Changes`n_No user-facing changes (internal/maintenance only)._"
    }

    if ($techLines.Count -gt 0) {
        $sections += "### Technical Changes`n" + ($techLines -join "`n")
    }

    return ($sections -join "`n`n")
}

function Invoke-OllamaPrSummary {
    param(
        [Parameter(Mandatory = $false)]
        [string]$ModelName = "",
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

These PR notes are used directly to write user-facing update notes / changelogs, so you MUST separate user-facing functionality improvements from internal code/technical changes.
Treat the git diff as the primary source of truth. Do NOT parrot vague or inaccurate commit messages (e.g., "enhance X handling", "improve Y"); derive the actual concrete behavior/feature/bug fix directly from the diff.

Return ONLY valid JSON matching this exact schema:
{
  "user_facing_changes": [
    "string (plain-language bullet explaining what feature, gameplay behavior, UI/editor capability, config option, or bug fix is new, improved, or now usable by players/users)"
  ],
  "technical_changes": [
    "string (concise bullet summarizing the underlying code, architecture, schema, script, or test changes)"
  ],
  "risks": [
    {
      "description": "string (concrete, specific risk introduced by this diff)",
      "type": "string (e.g., Breaking Change, Regression, Performance, Security, Data/Config, Compatibility)",
      "level": "High | Medium | Low"
    }
  ]
}

Rules for user_facing_changes:
- Focus on what players, mod users, or Spell Studio editor users can now do, notice, or configure differently (e.g., new spells/effects, improved reliability/performance, bug fixes, new settings, better editor UX).
- Write in clear, release-note-ready language without code jargon (avoid naming internal helper functions or file paths unless they are user-facing config files).
- Be concrete: NEVER write vague filler like "enhanced combat handling" or "various improvements"; state the exact feature added or bug fixed.
- Do NOT repeat pure code refactors or internal test changes here. If the PR has genuinely no user-facing impact (e.g., pure CI, internal refactor, or test-only PR), return an empty array: [].

Rules for technical_changes:
- Summarize the key implementation details, code patterns, refactors, schemas, scripts, and test coverage changes.
- Keep bullets concise and concrete.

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
            user_facing_changes = @{
                type  = "array"
                items = @{ type = "string" }
            }
            technical_changes   = @{
                type  = "array"
                items = @{ type = "string" }
            }
            risks               = @{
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
        required   = @("user_facing_changes", "technical_changes", "risks")
    }

    $aiResult = Invoke-AiTieredChat `
        -SystemPrompt $systemPrompt `
        -UserPrompt $userPrompt `
        -JsonSchema $jsonSchema `
        -Temperature 0.2 `
        -TimeoutSec 300 `
        -ModelOverride $ModelName `
        -Profile 'Analysis' `
        -LogPrefix 'pr' `
        -TaskDescription 'Summarizing PR diff'

    if (-not $aiResult.Success) {
        throw "Ollama PR summary failed: $($aiResult.Error)"
    }

    $cleanJson = $aiResult.Content
    $rawContent = $aiResult.RawContent
    if ([string]::IsNullOrWhiteSpace($cleanJson)) {
        throw "Ollama returned an empty response."
    }

    try {
        $parsed = $cleanJson | ConvertFrom-Json
    }
    catch {
        throw "Failed to parse JSON from Ollama response: $($_.Exception.Message)`nRaw response:`n$rawContent"
    }

    $userChanges = @(if ($parsed.PSObject.Properties['user_facing_changes'] -and $null -ne $parsed.user_facing_changes) { $parsed.user_facing_changes })
    $techChanges = @(if ($parsed.PSObject.Properties['technical_changes'] -and $null -ne $parsed.technical_changes) { $parsed.technical_changes })

    if ($userChanges.Count -eq 0 -and $techChanges.Count -eq 0) {
        throw "Ollama response did not include any 'user_facing_changes' or 'technical_changes'.`nRaw response:`n$rawContent"
    }

    $desc = Format-PrDescriptionMarkdown -UserFacingChanges $userChanges -TechnicalChanges $techChanges

    $risks = @()
    if ($parsed.PSObject.Properties['risks'] -and $null -ne $parsed.risks) {
        $risks = @($parsed.risks)
    }

    return [PSCustomObject]@{
        Description = $desc
        Risks       = $risks
    }
}

function Format-SquashCommitMessage {
    param(
        [Parameter(Mandatory = $true)]
        [psobject]$Parsed
    )

    $allowedTypes = @('feat', 'fix', 'refactor', 'chore', 'docs', 'test', 'build', 'ci', 'perf', 'style')
    $commitType = if ($Parsed.PSObject.Properties['type']) { ([string]$Parsed.type).Trim().ToLowerInvariant() } else { '' }
    $commitScope = if ($Parsed.PSObject.Properties['scope']) { ([string]$Parsed.scope).Trim().ToLowerInvariant() } else { '' }
    $isBreaking = if ($Parsed.PSObject.Properties['breaking']) { [bool]$Parsed.breaking } else { $false }
    $commitSubject = if ($Parsed.PSObject.Properties['subject']) { ([string]$Parsed.subject).Trim().TrimEnd('.') } else { '' }
    $commitSubject = [regex]::Replace($commitSubject, '^(?:feat|fix|refactor|chore|docs|test|build|ci|perf|style)(?:\([^)]+\))?!?:\s*', '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase).Trim()

    if ($allowedTypes -notcontains $commitType) {
        throw "Invalid squash commit type '$commitType' returned by Ollama."
    }
    if ([string]::IsNullOrWhiteSpace($commitSubject) -or $commitSubject.Length -gt 100 -or $commitSubject -match '[\r\n]') {
        throw "Squash commit subject failed validation: '$commitSubject'."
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

    $userLines = @(if ($Parsed.PSObject.Properties['user_facing_changes'] -and $null -ne $Parsed.user_facing_changes) {
        Format-BulletLines -Items @($Parsed.user_facing_changes)
    })

    $techLines = @(if ($Parsed.PSObject.Properties['technical_changes'] -and $null -ne $Parsed.technical_changes) {
        Format-BulletLines -Items @($Parsed.technical_changes)
    })

    if ($userLines.Count -gt 0 -or $techLines.Count -gt 0) {
        $sections = @()
        if ($userLines.Count -gt 0) {
            $sections += "User-Facing Changes:`n" + ($userLines -join "`n")
        }
        if ($techLines.Count -gt 0) {
            $sections += "Technical Changes:`n" + ($techLines -join "`n")
        }
        return "$header`n`n" + ($sections -join "`n`n")
    }

    $commitBody = if ($Parsed.PSObject.Properties['body']) { ([string]$Parsed.body).Trim() } else { '' }
    if ([string]::IsNullOrWhiteSpace($commitBody)) {
        return $header
    }

    $normalizedBody = ($commitBody -replace "`r`n", "`n").Trim()
    return "$header`n`n$normalizedBody"
}

function Invoke-OllamaSquashCommitMessage {
    param(
        [Parameter(Mandatory = $false)]
        [string]$ModelName = "",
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
You are a senior software engineer writing a single Conventional Commit squash message that summarizes the final end result of an entire Pull Request across all changed files.
Analyze the full PR diff and commit history, focusing on the net end result (ignoring intermediate WIP/fixup churn), and return ONLY valid JSON matching the schema.

Commit subjects and bodies are used to build user-facing update notes / changelogs, so clearly distinguish user-facing functionality improvements from internal technical changes.
Treat the git diff as the primary source of truth. Do NOT copy vague or inaccurate original commit messages (e.g., "enhance X handling", "improve Y"); describe the actual concrete feature or bug fix evidenced by the diff.

Rules:
- type: pick the single best Conventional Commit type: feat, fix, refactor, chore, docs, test, build, ci, perf, style.
  - Use "fix" for bug fixes, broken triggers/combos, crash guards, or correcting wrong behavior. Do NOT label bug fixes as "feat".
- scope: short lowercase scope if changes are focused on one area (e.g. arcane-wilds, agility-adds-stamina, scripts, hooks), or empty string "" if repo-wide.
- breaking: true ONLY if the PR introduces a breaking change; otherwise false.
- subject: specific, concrete imperative summary of the overall PR result, <= 72 chars, lowercase start, no trailing period, no type/scope prefix. Describe the actual user-facing improvement or bug fix; NEVER use vague filler like "enhance X handling", "improve Y logic", or "various improvements".
- user_facing_changes: array of concise plain-language strings explaining what features, gameplay behaviors, UI/editor capabilities, config options, or bug fixes users get (suitable for release/update notes). Be specific; no vague filler. Return [] if strictly internal/maintenance with no user-facing impact.
- technical_changes: array of concise strings summarizing the key underlying code, architecture, schema, or test changes (or [] if the PR is a single trivial change).
"@

    $userPrompt = @"
Base branch: origin/$BaseBranch
Target branch: $TargetBranch

Original commits being squashed:
$CommitLog

Full PR diff stat (all files):
$DiffStat

Full PR diff:
$DiffPatch
"@

    $jsonSchema = @{
        type       = "object"
        properties = @{
            type                = @{
                type = "string"
                enum = @("feat", "fix", "refactor", "chore", "docs", "test", "build", "ci", "perf", "style")
            }
            scope               = @{ type = "string" }
            breaking            = @{ type = "boolean" }
            subject             = @{ type = "string" }
            user_facing_changes = @{
                type  = "array"
                items = @{ type = "string" }
            }
            technical_changes   = @{
                type  = "array"
                items = @{ type = "string" }
            }
        }
        required   = @("type", "scope", "breaking", "subject", "user_facing_changes", "technical_changes")
    }

    $aiResult = Invoke-AiTieredChat `
        -SystemPrompt $systemPrompt `
        -UserPrompt $userPrompt `
        -JsonSchema $jsonSchema `
        -Temperature 0.2 `
        -TimeoutSec 300 `
        -ModelOverride $ModelName `
        -Profile 'Commit' `
        -LogPrefix 'pr-squash' `
        -TaskDescription 'Generating squash commit message'

    if (-not $aiResult.Success) {
        throw "Ollama squash commit message generation failed: $($aiResult.Error)"
    }

    $cleanJson = $aiResult.Content
    $rawContent = $aiResult.RawContent
    if ([string]::IsNullOrWhiteSpace($cleanJson)) {
        throw "Ollama returned an empty response while generating squash commit message."
    }

    try {
        $parsed = $cleanJson | ConvertFrom-Json
    }
    catch {
        throw "Failed to parse JSON from Ollama squash commit response: $($_.Exception.Message)`nRaw response:`n$rawContent"
    }

    return Format-SquashCommitMessage -Parsed $parsed
}

function Get-FilteredRemoteDiff {
    param(
        [string]$BaseBranch,
        [string]$TargetBranch,
        [string]$TargetRef = $null,
        [int]$MaxChars = $script:MaxDiffChars
    )

    $resolvedTargetRef = if ([string]::IsNullOrWhiteSpace($TargetRef)) { "origin/$TargetBranch" } else { $TargetRef }
    $range = "origin/$BaseBranch...$resolvedTargetRef"
    $diffArgs = @(
        "diff", $range, "--",
        ".",
        ":(exclude)*package-lock.json",
        ":(exclude)*pnpm-lock.yaml",
        ":(exclude)*yarn.lock",
        ":(exclude)*.min.js",
        ":(exclude)*.min.css",
        ":(exclude)*.lcov",
        ":(exclude)*/editor/dist/*"
    )
    $res = Invoke-Git -GitArgs $diffArgs
    $patch = $res.Output
    if ($MaxChars -gt 0 -and $patch.Length -gt $MaxChars) {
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
    if ($opts.SkipSummary -and $opts.Squash) {
        throw "Cannot combine --skip-summary with --squash (squash mode requires AI summarization to generate the squash commit message)."
    }
    if ($opts.AutoMerge -and $opts.Draft) {
        throw "Cannot combine --auto-merge with --draft (GitHub does not allow auto-merge on draft PRs)."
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

    if ($opts.Squash -and -not $isCurrentBranch) {
        throw "--squash can only be used on the current branch ('$currentBranch'). Switch to '$targetBranch' first."
    }

    $targetRef = "origin/$targetBranch"
    $mergeBase = $null

    if ($opts.Squash) {
        $status = (Invoke-Git -GitArgs @("status", "--porcelain")).Output.Trim()
        if (-not [string]::IsNullOrWhiteSpace($status)) {
            if ($opts.DryRun) {
                Write-Warning "You have uncommitted local changes. In --dry-run mode, the squash summary only inspects committed changes on HEAD."
            }
            else {
                throw "Cannot --squash with uncommitted local changes. Commit or stash your changes first."
            }
        }

        Write-Host "Syncing origin/$baseBranch..." -ForegroundColor Cyan
        Invoke-Git -GitArgs @("fetch", "origin", $baseBranch) | Out-Null
        # Also fetch origin/<target> if it exists so --force-with-lease has up-to-date remote tracking info
        Invoke-Git -GitArgs @("fetch", "origin", $targetBranch) -AllowFailure | Out-Null

        $mergeBase = (Invoke-Git -GitArgs @("merge-base", "origin/$baseBranch", "HEAD")).Output.Trim()
        $targetRef = "HEAD"
    }
    else {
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
    }

    # Gather commit log and diff
    $logRes = Invoke-Git -GitArgs @("log", "origin/$baseBranch..$targetRef", "--oneline")
    $commitLines = @($logRes.Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($commitLines.Count -eq 0) {
        throw "No commits found on $targetRef ahead of origin/$baseBranch."
    }

    $summary = $null
    $risksMarkdown = $null
    $squashCommitMessage = $null
    if (-not $opts.SkipSummary) {
        $diffStat = (Invoke-Git -GitArgs @("diff", "--stat", "origin/$baseBranch...$targetRef")).Output.Trim()
        $fullDiffPatch = Get-FilteredRemoteDiff -BaseBranch $baseBranch -TargetBranch $targetBranch -TargetRef $targetRef -MaxChars 0
        $perFileSummaries = Invoke-AiPerFileDiffSummary `
            -DiffText $fullDiffPatch `
            -ModelOverride $opts.Model `
            -Profile 'Analysis' `
            -LogPrefix 'pr' `
            -TimeoutSec 180 `
            -MaxSinglePassChars $script:MaxDiffChars

        $diffContext = if (-not [string]::IsNullOrWhiteSpace($perFileSummaries)) {
            "Per-file change summaries (derived from full PR diff):`n$perFileSummaries"
        }
        elseif ($fullDiffPatch.Length -gt $script:MaxDiffChars) {
            $fullDiffPatch.Substring(0, $script:MaxDiffChars) + "`n`n[Diff truncated at $($script:MaxDiffChars) characters; see diff stat above for full file list.]"
        }
        else {
            $fullDiffPatch
        }

        if ($opts.Squash) {
            $squashCommitMessage = Invoke-OllamaSquashCommitMessage `
                -ModelName $opts.Model `
                -BaseBranch $baseBranch `
                -TargetBranch $targetBranch `
                -CommitLog ($commitLines -join "`n") `
                -DiffStat $diffStat `
                -DiffPatch $diffContext
        }

        # Run local Ollama summarization for PR Description & Risks
        $summary = Invoke-OllamaPrSummary `
            -ModelName $opts.Model `
            -BaseBranch $baseBranch `
            -TargetBranch $targetBranch `
            -CommitLog ($commitLines -join "`n") `
            -DiffStat $diffStat `
            -DiffPatch $diffContext

        $risksMarkdown = Format-RisksMarkdown -Risks $summary.Risks
    }

    if ($opts.DryRun) {
        Write-Host "`n--- DRY RUN OUTPUT ---" -ForegroundColor Yellow
        Write-Host "Base:   origin/$baseBranch"
        Write-Host "Target: $targetRef"
        Write-Host "Mode:   $(if ($opts.Update) { 'Update' } else { 'Create' })$(if ($opts.Squash) { ' + Squash (force-with-lease)' } else { '' })$(if ($opts.AutoMerge) { ' + Auto-Merge (rebase)' } else { '' })"
        if ($opts.Squash) {
            Write-Host "`n## Squash Commit Message ($($commitLines.Count) commit(s) -> 1)`n$squashCommitMessage"
        }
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

    if ($opts.Squash) {
        $tempCommitFile = [System.IO.Path]::GetTempFileName()
        try {
            Write-Utf8NoBom -Path $tempCommitFile -Content ($squashCommitMessage + "`n")
            Write-Host "Squashing $($commitLines.Count) commit(s) onto merge-base $mergeBase..." -ForegroundColor Cyan
            Invoke-Git -GitArgs @("reset", "--soft", $mergeBase) | Out-Null
            Invoke-Git -GitArgs @("commit", "--no-verify", "-F", $tempCommitFile) | Out-Null
            Write-Host "Force-pushing squashed branch '$targetBranch' with lease..." -ForegroundColor Cyan
            Invoke-Git -GitArgs @("push", "--force-with-lease", "-u", "origin", $targetBranch) | Out-Null
            # Refresh commitLines so default PR title reflects the single squashed commit
            $squashedSubject = ($squashCommitMessage -split "`r?`n")[0].Trim()
            $commitLines = @("0000000 $squashedSubject")
        }
        finally {
            if (Test-Path -LiteralPath $tempCommitFile) {
                Remove-Item -LiteralPath $tempCommitFile -Force -ErrorAction SilentlyContinue
            }
        }
    }

    $tempBodyFile = [System.IO.Path]::GetTempFileName()
    try {
        $existingPr = $null
        if ($opts.Update) {
            Write-Host "Checking for existing PR on branch '$targetBranch'..." -ForegroundColor Cyan
            $prJsonRaw = & gh pr view $targetBranch --json "number,body,url" 2>&1
            if ($LASTEXITCODE -eq 0) {
                $existingPr = ($prJsonRaw | Out-String) | ConvertFrom-Json
            }
            else {
                Write-Host "No existing PR found for branch '$targetBranch'; creating a new PR instead..." -ForegroundColor Yellow
            }
        }

        if ($null -ne $existingPr) {
            $existingBody = if ($null -ne $existingPr.body) { [string]$existingPr.body } else { "" }

            $updatedBody = Update-PrBodySections `
                -ExistingBody $existingBody `
                -DescriptionMarkdown $summary.Description `
                -RisksMarkdown $risksMarkdown

            Write-Utf8NoBom -Path $tempBodyFile -Content $updatedBody
            Write-Host "Updating PR #$($existingPr.number) ($($existingPr.url))..." -ForegroundColor Cyan
            $editOut = & gh pr edit $existingPr.number --body-file $tempBodyFile 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "gh pr edit failed with exit code $LASTEXITCODE. Details: $(($editOut | Out-String).Trim())"
            }
            Write-Host "Updated PR #$($existingPr.number): $($existingPr.url)" -ForegroundColor Green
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
            $createOut = & gh @ghArgs 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "gh pr create failed with exit code $LASTEXITCODE. Details: $(($createOut | Out-String).Trim())"
            }
            $createOutStr = ($createOut | Out-String).Trim()
            if (-not [string]::IsNullOrWhiteSpace($createOutStr)) {
                Write-Host $createOutStr -ForegroundColor Green
            }
        }

        if ($opts.AutoMerge) {
            $prRef = if ($null -ne $existingPr) { [string]$existingPr.number } else { $targetBranch }
            Write-Host "Enabling rebase auto-merge on PR '$prRef'..." -ForegroundColor Cyan
            $mergeOut = & gh pr merge $prRef --auto --rebase 2>&1
            if ($LASTEXITCODE -ne 0) {
                throw "gh pr merge --auto --rebase failed with exit code $LASTEXITCODE. Details: $(($mergeOut | Out-String).Trim())"
            }
            Write-Host "Rebase auto-merge enabled." -ForegroundColor Green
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
