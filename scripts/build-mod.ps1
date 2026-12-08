param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$ModFolder,
    [string]$Version,
    [string]$Channel,
    [ValidateSet("", "patch", "minor", "major")]
    [string]$Bump = "",
    [string]$EngineDir = "C:\Program Files\Epic Games\UE_5.6",
    [switch]$SkipPak,
    [switch]$ForceRebuildPak,
    [Alias("Production")]
    [switch]$Prod
)

$ErrorActionPreference     = "Stop"
$ProgressPreference        = "SilentlyContinue"
$global:ProgressPreference = "SilentlyContinue"
$repoRoot = Split-Path -Parent $PSScriptRoot
$modRoot  = Join-Path $repoRoot $ModFolder
$ue4ssSrc = Join-Path $modRoot "ue4ss"

if (-not (Test-Path $ue4ssSrc)) {
    throw "Missing 'ue4ss' directory inside '$modRoot'"
}

$modDirs = Get-ChildItem -Path (Join-Path $ue4ssSrc "Mods") -Directory
if ($modDirs.Count -ne 1) {
    throw "Expected exactly 1 mod folder inside '$ue4ssSrc\Mods', found $($modDirs.Count)"
}
$modName = $modDirs.Name

# Read version.json at the mod folder root
$versionFile = Join-Path $modRoot "version.json"
$verData = if (Test-Path $versionFile) {
    Get-Content $versionFile -Raw | ConvertFrom-Json
} else {
    [PSCustomObject]@{ version = "1.0.0"; channel = "stable" }
}

if (-not $Version) {
    $Version = if ($verData.version) { [string]$verData.version } else { "1.0.0" }
}
if (-not $Channel) {
    $Channel = if ($verData.channel) { [string]$verData.channel } else { "stable" }
}

# Optional semantic version bump (updates version.json in place)
if ($Bump) {
    $nums = $Version -split '\.'
    $maj = if ($nums.Count -ge 1) { [int]$nums[0] } else { 1 }
    $min = if ($nums.Count -ge 2) { [int]$nums[1] } else { 0 }
    $pat = if ($nums.Count -ge 3) { [int]$nums[2] } else { 0 }
    switch ($Bump) {
        "major" { $maj++; $min = 0; $pat = 0 }
        "minor" { $min++; $pat = 0 }
        "patch" { $pat++ }
    }
    $Version = "$maj.$min.$pat"
    $verData.version = $Version
    $verData.channel = $Channel
    $verData | ConvertTo-Json -Depth 5 | Set-Content -Path $versionFile -Encoding UTF8
}

$fullVersion = if ($Channel -and $Channel.ToLower() -ne "stable") { "$Version-$Channel" } else { $Version }

# Keep source modmenu.json, Scripts/main.lua, and README.md version heading synced with version.json
$srcModDir = Join-Path $ue4ssSrc "Mods\$modName"
$srcMenu   = Join-Path $srcModDir "modmenu.json"
if (Test-Path $srcMenu) {
    $srcMenuText = Get-Content $srcMenu -Raw -Encoding UTF8
    $updatedSrcMenu = [regex]::Replace($srcMenuText, '("version"\s*:\s*")[^"]*(")', "`${1}$fullVersion`${2}")
    if ($updatedSrcMenu -ne $srcMenuText) {
        [System.IO.File]::WriteAllText($srcMenu, $updatedSrcMenu, (New-Object System.Text.UTF8Encoding($false)))
    }
}
$srcMain = Join-Path $srcModDir "Scripts\main.lua"
if (Test-Path $srcMain) {
    $srcLuaText = Get-Content $srcMain -Raw -Encoding UTF8
    $updatedSrcLua = [regex]::Replace($srcLuaText, '(local\s+(?:MOD_)?VERSION\s*=\s*")[^"]*(")', "`${1}$fullVersion`${2}")
    if ($updatedSrcLua -ne $srcLuaText) {
        [System.IO.File]::WriteAllText($srcMain, $updatedSrcLua, (New-Object System.Text.UTF8Encoding($false)))
    }
}
$srcReadme = Join-Path $modRoot "README.md"
if (Test-Path $srcReadme) {
    $srcReadmeText = Get-Content $srcReadme -Raw -Encoding UTF8
    $updatedSrcReadme = [regex]::Replace(
        $srcReadmeText,
        '(?m)^(#\s+.+?`[^`]+`\s+v)[^\)\r\n]+(\))',
        "`${1}$fullVersion`${2}",
        1
    )
    if ($updatedSrcReadme -ne $srcReadmeText) {
        [System.IO.File]::WriteAllText($srcReadme, $updatedSrcReadme, (New-Object System.Text.UTF8Encoding($false)))
    }
}

# Optional UE Blueprint .pak pipeline when <ModFolder>/pak.json is present
$pakConfigPath = Join-Path $modRoot "pak.json"
$staticPaksDir = Join-Path $modRoot "paks"
$builtPakFiles = @()
$pakInstallFolder = "~mods"

function Get-UnrealPakSourceHash {
    param(
        [string]$RepoRoot,
        [string]$PakConfigPath
    )
    $relFiles = @()
    $gitFiles = @(git -C $RepoRoot ls-files "unreal-engine/" 2>$null)
    foreach ($f in $gitFiles) {
        if (-not [string]::IsNullOrWhiteSpace($f) -and $f -ne "unreal-engine/README.md") {
            $relFiles += $f
        }
    }
    $repoPrefix = $RepoRoot.TrimEnd('\', '/') + '\'
    $pakRel = if ($PakConfigPath.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        $PakConfigPath.Substring($repoPrefix.Length) -replace '\\', '/'
    } else {
        "$ModFolder/pak.json"
    }
    $relFiles += $pakRel
    $relFiles = @($relFiles | Sort-Object -Unique)

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($rel in $relFiles) {
        $full = Join-Path $RepoRoot ($rel -replace '/', '\')
        if (Test-Path $full) {
            # Use git hash-object so CRLF/LF checkout differences between local Windows and CI runners produce identical hashes
            $h = (git -C $RepoRoot hash-object -- $rel 2>$null)
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($h)) {
                $h = (Get-FileHash -Path $full -Algorithm SHA256).Hash
            }
            $lines.Add("${rel}:$($h.Trim())")
        }
    }
    $joined = ($lines -join "`n")
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($joined)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

if (Test-Path $pakConfigPath) {
    $pakCfg = Get-Content $pakConfigPath -Raw | ConvertFrom-Json
    $pakName          = if ($pakCfg.pakName) { [string]$pakCfg.pakName } else { "${modName}_P" }
    $pakInstallFolder = if ($pakCfg.installFolder) { [string]$pakCfg.installFolder } else { "~mods" }
    $currentSourceHash = Get-UnrealPakSourceHash -RepoRoot $repoRoot -PakConfigPath $pakConfigPath
    $manifestPath     = Join-Path $staticPaksDir "pak-manifest.json"
    $requiredExts     = @(".pak", ".utoc", ".ucas")

    $prebuiltPakUpToDate = $false
    if ((Test-Path $manifestPath)) {
        $existingManifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
        $allPrebuiltExist = $true
        foreach ($ext in $requiredExts) {
            if (-not (Test-Path (Join-Path $staticPaksDir ($pakName + $ext)))) {
                $allPrebuiltExist = $false
                break
            }
        }
        if ($allPrebuiltExist -and [string]$existingManifest.sourceHash -eq $currentSourceHash) {
            $prebuiltPakUpToDate = $true
        }
    }
}

if (-not $SkipPak -and (Test-Path $pakConfigPath) -and $prebuiltPakUpToDate -and -not $ForceRebuildPak) {
    Write-Host "Pre-built pak in $staticPaksDir is up to date (sourceHash=$currentSourceHash); skipping UE 5.6 compile (use -ForceRebuildPak to force)." -ForegroundColor Green
} elseif (-not $SkipPak -and (Test-Path $pakConfigPath)) {
    $contentSubPath   = if ($pakCfg.contentSubPath) { [string]$pakCfg.contentSubPath } else { "Mods/$modName" }
    $ueProjectRel     = if ($pakCfg.ueProject) { [string]$pakCfg.ueProject } else { "unreal-engine/RSDragonwilds/RSDragonwilds.uproject" }
    $editorTarget     = if ($pakCfg.editorTarget) { [string]$pakCfg.editorTarget } else { "RSDragonwildsEditor" }
    $genCommandlet    = if ($pakCfg.generatorCommandlet) { [string]$pakCfg.generatorCommandlet } else { $null }
    $syncScriptRel    = if ($pakCfg.syncStubsScript) { [string]$pakCfg.syncStubsScript } else { "scripts/sync-ue-damage-stubs.ps1" }

    $uprojectPath = Join-Path $repoRoot ($ueProjectRel -replace '/', '\')
    $projectDir   = Split-Path -Parent $uprojectPath
    $buildBat     = Join-Path $EngineDir "Engine\Build\BatchFiles\Build.bat"
    $runUAT       = Join-Path $EngineDir "Engine\Build\BatchFiles\RunUAT.bat"
    $ueCmd        = Join-Path $EngineDir "Engine\Binaries\Win64\UnrealEditor-Cmd.exe"
    $syncScript   = Join-Path $repoRoot ($syncScriptRel -replace '/', '\')
    $chunkId      = if ($pakCfg.chunkId) { [int]$pakCfg.chunkId } else { 101 }

    if (-not (Test-Path $uprojectPath)) { throw "Missing UE project configured in pak.json: $uprojectPath" }
    if (-not (Test-Path $buildBat))     { throw "Missing UE Build.bat at '$buildBat'. Pass -EngineDir or -SkipPak." }
    if (-not (Test-Path $runUAT))       { throw "Missing UE RunUAT.bat at '$runUAT'." }
    if (-not (Test-Path $ueCmd))        { throw "Missing UnrealEditor-Cmd.exe at '$ueCmd'." }

    Write-Host "=== Building UE 5.6 IoStore Blueprint Pak ($pakName) for $modName ===" -ForegroundColor Cyan

    # 1. Sync minimal Dominion damage stubs from gitignored UHTHeaderDump/ if needed
    $dominionStubDir = Join-Path $projectDir "Source\Dominion"
    if (($ForceRebuildPak -or -not (Test-Path $dominionStubDir)) -and (Test-Path $syncScript)) {
        Write-Host "[Pak 1/4] Syncing minimal Dominion interface stubs from UHTHeaderDump..." -ForegroundColor Yellow
        & $syncScript
    }

    # 2. Compile Editor target (fast incremental build once compiled)
    Write-Host "[Pak 2/4] Building $editorTarget (Win64 Development)..." -ForegroundColor Yellow
    & $buildBat $editorTarget Win64 Development "$uprojectPath" -WaitMutex -FromMsBuild
    if ($LASTEXITCODE -ne 0) {
        throw "UE Editor build failed (Exit Code: $LASTEXITCODE)."
    }

    # 3. Auto-generate Blueprint asset + PrimaryAssetLabel (Chunk $chunkId) via Editor commandlet
    $modContentDisk = Join-Path $projectDir ("Content\" + ($contentSubPath -replace '/', '\'))
    $palFile        = Join-Path $modContentDisk "PAL_ArcaneWildsDamageBridge.uasset"
    $hasUassets     = (Test-Path $modContentDisk) -and ((Get-ChildItem -Path $modContentDisk -Filter "*.uasset" -Recurse -ErrorAction SilentlyContinue).Count -gt 0) -and (Test-Path $palFile)
    if ($genCommandlet -and ($ForceRebuildPak -or -not $hasUassets)) {
        Write-Host "[Pak 3/4] Generating Blueprint & PrimaryAssetLabel via -run=$genCommandlet..." -ForegroundColor Yellow
        & $ueCmd "$uprojectPath" "-run=$genCommandlet" -unattended -nop4 -stdout -NoLogTimes
        if ($LASTEXITCODE -ne 0) {
            throw "Blueprint generator commandlet '$genCommandlet' failed (Exit Code: $LASTEXITCODE)."
        }
    }

    # 4. Cook & stage Chunk $chunkId as UE 5.6 IoStore (.pak + .utoc + .ucas) via RunUAT BuildCookRun
    $pakStageDir = Join-Path $env:TEMP "rsdw-pak-$modName"
    $uatStageDir = Join-Path $pakStageDir "UATStaged"
    if (Test-Path $pakStageDir) { Remove-Item $pakStageDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $uatStageDir | Out-Null

    $shippingExe = Join-Path $projectDir "Binaries\Win64\RSDragonwilds-Win64-Shipping.exe"
    $needsShippingBuild = $ForceRebuildPak -or -not (Test-Path $shippingExe)
    $uatArgs = @(
        "BuildCookRun",
        "-project=`"$uprojectPath`"",
        "-platform=Win64",
        "-clientconfig=Shipping",
        "-cook",
        "-stage",
        "-pak",
        "-iostore",
        "-nocompile",
        "-nocompileuat",
        "-nodebuginfo",
        "-nop4",
        "-unattended",
        "-utf8output",
        "-CookDir=/Game/$contentSubPath",
        "-stagingdirectory=`"$uatStageDir`""
    )
    if ($needsShippingBuild) {
        $uatArgs += "-build"
        Write-Host "[Pak 4/4] Building Shipping stub + cooking IoStore Chunk $chunkId ($pakName.pak/.utoc/.ucas)..." -ForegroundColor Yellow
    } else {
        $uatArgs += "-skipbuild"
        Write-Host "[Pak 4/4] Cooking & packaging IoStore Chunk $chunkId ($pakName.pak/.utoc/.ucas)..." -ForegroundColor Yellow
    }

    & $runUAT @uatArgs
    if ($LASTEXITCODE -ne 0) {
        throw "UE BuildCookRun IoStore packaging failed (Exit Code: $LASTEXITCODE)."
    }

    $stagedPaksDir = Join-Path $uatStageDir "Windows\RSDragonwilds\Content\Paks"
    $chunkBase     = "pakchunk$chunkId-Windows"
    $requiredExts  = @(".pak", ".utoc", ".ucas")
    foreach ($ext in $requiredExts) {
        $srcChunkFile = Join-Path $stagedPaksDir ($chunkBase + $ext)
        if (-not (Test-Path $srcChunkFile)) {
            $avail = (Get-ChildItem -Path $stagedPaksDir -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name) -join ", "
            throw "Expected IoStore chunk file '$srcChunkFile' not found. Available in staged Paks: [$avail]"
        }
        $dstModPakFile = Join-Path $pakStageDir ($pakName + $ext)
        Copy-Item -Path $srcChunkFile -Destination $dstModPakFile -Force
        $builtPakFiles += $dstModPakFile
    }

    Write-Host "Built IoStore Blueprint container: $pakName.{pak,utoc,ucas}" -ForegroundColor Green

    # Sync built pak files + manifest into <ModFolder>/paks/ for git-tracked CI releases
    New-Item -ItemType Directory -Force -Path $staticPaksDir | Out-Null
    foreach ($ext in $requiredExts) {
        $srcFile = Join-Path $pakStageDir ($pakName + $ext)
        Copy-Item -Path $srcFile -Destination (Join-Path $staticPaksDir ($pakName + $ext)) -Force
    }
    $manifestObj = [ordered]@{
        pakName    = $pakName
        sourceHash = $currentSourceHash
        builtAt    = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    }
    $manifestObj | ConvertTo-Json -Depth 4 | Set-Content -Path $manifestPath -Encoding UTF8
    Write-Host "Synced pre-built pak + manifest to $staticPaksDir" -ForegroundColor DarkGray
} elseif ($SkipPak -and (Test-Path $pakConfigPath)) {
    # Guardrail: -SkipPak is ONLY allowed if pre-built paks exist AND no UE game code changed since last compile/release
    $missingPakFiles = @()
    foreach ($ext in $requiredExts) {
        $p = Join-Path $staticPaksDir ($pakName + $ext)
        if (-not (Test-Path $p)) {
            $missingPakFiles += ($pakName + $ext)
        }
    }
    if ($missingPakFiles.Count -gt 0) {
        throw "Cannot use -SkipPak for '$ModFolder': missing pre-built pak file(s) in '$staticPaksDir': $($missingPakFiles -join ', '). Run '.\mod.ps1 build $ModFolder' locally with UE 5.6 and commit '$ModFolder/paks/'."
    }

    if (-not (Test-Path $manifestPath)) {
        throw "Cannot use -SkipPak for '$ModFolder': missing '$manifestPath'. Run '.\mod.ps1 build $ModFolder' locally with UE 5.6 and commit '$ModFolder/paks/'."
    }

    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
    if ([string]$manifest.sourceHash -ne $currentSourceHash) {
        throw "Cannot use -SkipPak for '$ModFolder': Unreal Engine / pak source files have changed since the committed pak was compiled (manifest=$($manifest.sourceHash), current=$currentSourceHash). Run '.\mod.ps1 build $ModFolder' locally with UE 5.6 and commit the updated '$ModFolder/paks/'."
    }

    # Also verify git delta since the latest release tag has no uncompiled unreal-engine/ changes
    $latestTag = @(git -C $repoRoot tag -l "$modName-v*" --sort=-v:refname 2>$null | Select-Object -First 1)
    if ($latestTag.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($latestTag[0])) {
        $ueDelta = @(git -C $repoRoot diff --name-only "$($latestTag[0])..HEAD" -- "unreal-engine/" "$ModFolder/pak.json" 2>$null | Where-Object { $_ -and $_ -ne "unreal-engine/README.md" })
        if ($ueDelta.Count -gt 0) {
            $pakDelta = @(git -C $repoRoot diff --name-only "$($latestTag[0])..HEAD" -- "$ModFolder/paks/" 2>$null | Where-Object { $_ })
            if ($pakDelta.Count -eq 0) {
                throw "Cannot use -SkipPak for '$ModFolder': Unreal Engine files changed since '$($latestTag[0])' ($($ueDelta -join ', ')) without an updated '$ModFolder/paks/'. Run '.\mod.ps1 build $ModFolder' locally with UE 5.6 and commit '$ModFolder/paks/'."
            }
        }
    }

    Write-Host "Using verified pre-built pak from $staticPaksDir (sourceHash=$currentSourceHash)" -ForegroundColor Green
}

# Collect pre-built .pak/.utoc/.ucas from <ModFolder>/paks/ if not already staged by a fresh compile
if ($builtPakFiles.Count -eq 0 -and (Test-Path $staticPaksDir)) {
    $builtPakFiles += @(Get-ChildItem -Path $staticPaksDir -File | Where-Object { $_.Extension -in ".pak", ".utoc", ".ucas" } | ForEach-Object { $_.FullName })
}

# Compile TypeScript Spell Studio editor (editor/src -> editor/dist) if present so release archives ship prebuilt JS
$editorSrcDir = Join-Path $srcModDir "editor\src"
if (Test-Path -LiteralPath $editorSrcDir -PathType Container) {
    Write-Host "[Editor] Building TypeScript Spell Studio (npm run build:editor)..." -ForegroundColor Cyan
    Push-Location $repoRoot
    try {
        & npm run build:editor
        if ($LASTEXITCODE -ne 0) {
            throw "TypeScript editor build failed (Exit Code: $LASTEXITCODE)."
        }
    } finally {
        Pop-Location
    }
}

$stageRoot = Join-Path $env:TEMP "rsdw-build-$modName"
if (Test-Path $stageRoot) { Remove-Item $stageRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stageRoot | Out-Null

$hasPak = ($builtPakFiles.Count -gt 0)
if ($hasPak) {
    # Vortex Combo / Root Folder layout:
    #   RSDragonwilds/Binaries/Win64/ue4ss/Mods/<ModName>/...
    #   RSDragonwilds/Content/Paks/<installFolder>/*.pak
    $win64Dest = Join-Path $stageRoot "RSDragonwilds\Binaries\Win64"
    $paksDest  = Join-Path $stageRoot "RSDragonwilds\Content\Paks\$pakInstallFolder"
    New-Item -ItemType Directory -Force -Path $win64Dest, $paksDest | Out-Null

    Copy-Item -Path $ue4ssSrc -Destination $win64Dest -Recurse
    foreach ($pf in $builtPakFiles) {
        Copy-Item -Path $pf -Destination $paksDest -Force
    }
    $stagedModDir = Join-Path $win64Dest "ue4ss\Mods\$modName"
    $archiveInputPath = Join-Path $stageRoot "RSDragonwilds"
} else {
    # Pure UE4SS Mod layout: ue4ss/Mods/<ModName>/...
    Copy-Item -Path $ue4ssSrc -Destination $stageRoot -Recurse
    $stagedModDir = Join-Path $stageRoot "ue4ss\Mods\$modName"
    $archiveInputPath = Join-Path $stageRoot "ue4ss"
}

# Strip local snapshots, logs, runtime layout overrides, exports, backups, dev config overlays, detected catalogs, and raw TS sources from release archive
Get-ChildItem -Path $stageRoot -Recurse -Include "snapshots","exports","*.log","*.bak","panel_layouts.lua","detected_catalog.json","config.dev.txt" |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
$stagedEditorSrc = Join-Path $stagedModDir "editor\src"
if (Test-Path -LiteralPath $stagedEditorSrc -PathType Container) {
    Remove-Item -LiteralPath $stagedEditorSrc -Recurse -Force
}

# Apply dev config overlay (config.dev.txt -> staged config.txt) for non-production builds
$srcDevConfig = Join-Path $srcModDir "config.dev.txt"
$stagedConfig = Join-Path $stagedModDir "config.txt"
$configProfile = if ($Prod) { "prod" } else { "dev" }
if (-not $Prod -and (Test-Path -LiteralPath $srcDevConfig -PathType Leaf) -and (Test-Path -LiteralPath $stagedConfig -PathType Leaf)) {
    $overrideLines = Get-Content -LiteralPath $srcDevConfig -Encoding UTF8
    $overrides = [ordered]@{}
    foreach ($line in $overrideLines) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#") -or $trimmed.StartsWith(";")) { continue }
        $eqIdx = $trimmed.IndexOf("=")
        if ($eqIdx -le 0) { continue }
        $k = $trimmed.Substring(0, $eqIdx).Trim()
        $v = $trimmed.Substring($eqIdx + 1).Trim()
        if (-not [string]::IsNullOrWhiteSpace($k)) {
            $overrides[$k] = $v
        }
    }
    if ($overrides.Count -gt 0) {
        $cfgLines = [System.Collections.Generic.List[string]]::new()
        foreach ($l in (Get-Content -LiteralPath $stagedConfig -Encoding UTF8)) {
            $cfgLines.Add($l)
        }
        foreach ($k in $overrides.Keys) {
            $pattern = '^\s*' + [regex]::Escape($k) + '\s*='
            $replaced = $false
            for ($i = 0; $i -lt $cfgLines.Count; $i++) {
                if ($cfgLines[$i] -match $pattern) {
                    $cfgLines[$i] = "$k=$($overrides[$k])"
                    $replaced = $true
                }
            }
            if (-not $replaced) {
                $cfgLines.Add("$k=$($overrides[$k])")
            }
        }
        [System.IO.File]::WriteAllText($stagedConfig, ($cfgLines -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    }
}

# Sync version into staged modmenu.json (updates top-level version and/or nested mod.version if present)
$stagedMenu = Join-Path $stagedModDir "modmenu.json"
if (Test-Path $stagedMenu) {
    $menuObj = Get-Content $stagedMenu -Raw | ConvertFrom-Json
    $updatedMenuVersion = $false

    if ($menuObj.PSObject.Properties.Match("version").Count -gt 0) {
        $menuObj.version = $fullVersion
        $updatedMenuVersion = $true
    }
    if ($menuObj.PSObject.Properties.Match("mod").Count -gt 0 -and $menuObj.mod) {
        $menuObj.mod.version = $fullVersion
        $updatedMenuVersion = $true
    }
    if (-not $updatedMenuVersion) {
        $menuObj | Add-Member -NotePropertyName "version" -NotePropertyValue $fullVersion
    }

    $menuObj | ConvertTo-Json -Depth 10 | Set-Content -Path $stagedMenu -Encoding UTF8
}

# Sync VERSION / MOD_VERSION constant into staged Scripts/main.lua
$stagedMain = Join-Path $stagedModDir "Scripts\main.lua"
if (Test-Path $stagedMain) {
    $luaText = Get-Content $stagedMain -Raw
    $luaText = $luaText -replace '(local\s+(?:MOD_)?VERSION\s*=\s*")[^"]*(")', "`${1}$fullVersion`${2}"
    Set-Content -Path $stagedMain -Value $luaText -Encoding UTF8 -NoNewline
}

# Copy top-level README.md into staged mod folder
$readme = Join-Path $modRoot "README.md"
if (Test-Path $readme) {
    Copy-Item -Path $readme -Destination (Join-Path $stagedModDir "README.md") -Force
}

$archivesDir = Join-Path $repoRoot "archives"
New-Item -ItemType Directory -Force -Path $archivesDir | Out-Null
$zipPath = Join-Path $archivesDir "$modName-v$fullVersion.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Compress-Archive -Path $archiveInputPath -DestinationPath $zipPath
Remove-Item $stageRoot -Recurse -Force
$pakStageCleanup = Join-Path $env:TEMP "rsdw-pak-$modName"
if (Test-Path $pakStageCleanup) { Remove-Item $pakStageCleanup -Recurse -Force -ErrorAction SilentlyContinue }

$layoutNote = if ($hasPak) { "Combo UE4SS + Pak ($pakInstallFolder)" } else { "UE4SS only" }
Write-Host "Built: $zipPath (version: $fullVersion, profile: $configProfile, layout: $layoutNote)" -ForegroundColor Green
