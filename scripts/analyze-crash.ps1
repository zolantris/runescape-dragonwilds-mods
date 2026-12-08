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

# Helper to unpack and parse a Windows Minidump (.dmp) natively in PowerShell (zero dependencies)
function Get-MinidumpSummary {
    param(
        [string]$DumpPath,
        [string]$UnpackDir = ''
    )

    $utf8NoBomLocal = New-Object System.Text.UTF8Encoding($false)
    if (-not [string]::IsNullOrWhiteSpace($UnpackDir)) {
        if (Test-Path -LiteralPath $UnpackDir -PathType Container) {
            Remove-Item -LiteralPath $UnpackDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        New-Item -ItemType Directory -Path $UnpackDir -Force | Out-Null
        Copy-Item -LiteralPath $DumpPath -Destination (Join-Path $UnpackDir 'crash.dmp') -Force -ErrorAction SilentlyContinue
    }

    $fs = [System.IO.File]::OpenRead($DumpPath)
    $br = New-Object System.IO.BinaryReader($fs)
    try {
        $sig = [System.Text.Encoding]::ASCII.GetString($br.ReadBytes(4))
        if ($sig -ne 'MDMP') {
            return "Not a valid MDMP minidump (signature: $sig)"
        }
        $null = $br.ReadUInt32() # version
        $numStreams = $br.ReadUInt32()
        $streamDirRva = $br.ReadUInt32()

        $streams = @{}
        $fs.Position = $streamDirRva
        for ($i = 0; $i -lt $numStreams; $i++) {
            $stype = [int]$br.ReadUInt32()
            $dsize = $br.ReadUInt32()
            $rva = $br.ReadUInt32()
            $streams[$stype] = @{ Rva = $rva; Size = $dsize }
        }

        # Stream 4: ModuleListStream
        $modules = @()
        if ($streams.ContainsKey(4)) {
            $fs.Position = $streams[4].Rva
            $numMods = $br.ReadUInt32()
            $modBaseOff = $streams[4].Rva + 4
            for ($i = 0; $i -lt $numMods; $i++) {
                $fs.Position = $modBaseOff + ($i * 108)
                $base = $br.ReadUInt64()
                $size = $br.ReadUInt32()
                $null = $br.ReadUInt32()
                $null = $br.ReadUInt32()
                $nameRva = $br.ReadUInt32()
                $fs.Position = $nameRva
                $nlen = $br.ReadUInt32()
                $name = [System.Text.Encoding]::Unicode.GetString($br.ReadBytes($nlen))
                $leaf = Split-Path -Leaf $name
                $displayName = if ($name -match '(?i)\\ue4ss\\Mods\\([^\\]+)\\dlls\\([^\\]+\.dll)$') {
                    "$($Matches[1])/$($Matches[2])"
                } else {
                    $leaf
                }
                $modules += [PSCustomObject]@{ Base = $base; End = ($base + $size); Size = $size; Name = $name; Leaf = $leaf; DisplayName = $displayName }
            }
        }

        $resolveAddr = {
            param([uint64]$addr)
            foreach ($m in $modules) {
                if ($addr -ge $m.Base -and $addr -lt $m.End) {
                    return ("{0}+0x{1:X}" -f $m.DisplayName, ($addr - $m.Base))
                }
            }
            return ("0x{0:X16}" -f $addr)
        }

        # Stream 6: ExceptionStream
        $crashTid = [uint32]0
        $crashRsp = [uint64]0
        $crashRip = [uint64]0
        $out = New-Object System.Text.StringBuilder
        [void]$out.AppendLine("Dump File : $DumpPath")
        if ($streams.ContainsKey(6)) {
            $fs.Position = $streams[6].Rva
            $crashTid = $br.ReadUInt32()
            $null = $br.ReadUInt32()
            $exCode = $br.ReadUInt32()
            $null = $br.ReadUInt32() # flags
            $null = $br.ReadUInt64() # record
            $exAddr = $br.ReadUInt64()
            $numParams = $br.ReadUInt32()
            $null = $br.ReadUInt32()
            $params = @()
            for ($i = 0; $i -lt 15; $i++) { $params += $br.ReadUInt64() }
            $ctxSize = $br.ReadUInt32()
            $ctxRva = $br.ReadUInt32()
            if ($ctxSize -ge 256 -and $ctxRva -gt 0 -and ($ctxRva + 256) -le $fs.Length) {
                $fs.Position = $ctxRva + 152
                $crashRsp = $br.ReadUInt64()
                $fs.Position = $ctxRva + 248
                $crashRip = $br.ReadUInt64()
            }

            $exHex = "{0:X8}" -f $exCode
            $exName = switch ($exHex) {
                'C0000005' { 'STATUS_ACCESS_VIOLATION' }
                'C00000FD' { 'STATUS_STACK_OVERFLOW' }
                'C000001D' { 'STATUS_ILLEGAL_INSTRUCTION' }
                'C0000409' { 'STATUS_STACK_BUFFER_OVERRUN' }
                'E06D7363' { 'MSVC_CPP_EXCEPTION' }
                default { 'UNKNOWN_EXCEPTION' }
            }

            [void]$out.AppendLine("ThreadId         : $crashTid")
            [void]$out.AppendLine("ExceptionCode    : 0x$exHex ($exName)")
            [void]$out.AppendLine(("ExceptionAddress : 0x{0:X16} ({1})" -f $exAddr, (& $resolveAddr $exAddr)))
            if ($numParams -gt 0) {
                $pStr = ($params[0..($numParams - 1)] | ForEach-Object { "0x{0:X}" -f $_ }) -join ', '
                [void]$out.AppendLine("ExceptionParams  : $pStr")
                if ($exHex -eq 'C0000005' -and $numParams -ge 2) {
                    $op = switch ($params[0]) { 0 { 'READ' } 1 { 'WRITE' } 8 { 'DEP_EXECUTE' } default { "OP_$($params[0])" } }
                    [void]$out.AppendLine(("AccessViolation  : {0} at address 0x{1:X}" -f $op, $params[1]))
                }
            }
        }
        else {
            [void]$out.AppendLine('ExceptionStream not found in minidump.')
        }

        $modDlls = @($modules | Where-Object { $_.Name -match '(?i)\\ue4ss\\Mods\\[^\\]+\\dlls\\[^\\]+\.dll$' } |
            ForEach-Object {
                if ($_.Name -match '(?i)\\ue4ss\\Mods\\([^\\]+)\\') { $Matches[1] } else { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) }
            } | Sort-Object -Unique)
        if ($modDlls.Count -gt 0) {
            [void]$out.AppendLine(("Loaded Mod DLLs  : ({0}) {1}" -f $modDlls.Count, ($modDlls -join ', ')))
        }

        # Locate crashing thread stack from MemoryListStream (Stream 5) using RSP from ExceptionStream.ThreadContext,
        # and scan all of Stream 5 for in-memory Lua errors & active mod scripts.
        $callFrames = New-Object System.Collections.Generic.List[string]
        $seenFrames = New-Object System.Collections.Generic.HashSet[string]
        $luaErrors = New-Object System.Collections.Generic.List[string]
        $seenLuaErrors = New-Object System.Collections.Generic.HashSet[string]
        $luaScripts = New-Object System.Collections.Generic.List[string]
        $seenLuaScripts = New-Object System.Collections.Generic.HashSet[string]

        if ($crashRip -gt 0x10000) {
            $ripFrame = & $resolveAddr $crashRip
            if ($seenFrames.Add($ripFrame)) { $callFrames.Add($ripFrame) }
        }

        $scanBuffer = {
            param([byte[]]$buf)
            if ($null -eq $buf -or $buf.Length -eq 0) { return }
            $ascii = [System.Text.Encoding]::ASCII.GetString($buf)
            foreach ($m in [regex]::Matches($ascii, '[A-Za-z0-9_\\/\.\-]+\.lua:\d+:[^\x00-\x1F\x7F]{3,160}')) {
                $val = $m.Value.Trim()
                if ($seenLuaErrors.Add($val)) { $luaErrors.Add($val) }
            }
            foreach ($m in [regex]::Matches($ascii, 'attempt to (?:call|index|perform|concatenate|compare)[^\x00-\x1F\x7F]{2,140}')) {
                $val = $m.Value.Trim()
                if ($seenLuaErrors.Add($val)) { $luaErrors.Add($val) }
            }
            foreach ($m in [regex]::Matches($ascii, '(?i)Mods[\\/]([A-Za-z0-9_-]+)[\\/]Scripts[\\/]([A-Za-z0-9_\\/\.\-]+\.lua)')) {
                $val = "$($m.Groups[1].Value)\Scripts\$($m.Groups[2].Value)"
                if ($seenLuaScripts.Add($val)) { $luaScripts.Add($val) }
            }
        }

        if ($streams.ContainsKey(5)) {
            $fs.Position = $streams[5].Rva
            $numMem = $br.ReadUInt32()
            $memBaseOff = $streams[5].Rva + 4
            for ($i = 0; $i -lt $numMem; $i++) {
                $fs.Position = $memBaseOff + ($i * 16)
                $memStart = $br.ReadUInt64()
                $memSize = $br.ReadUInt32()
                $memRva = $br.ReadUInt32()
                if ($memSize -eq 0 -or $memRva -eq 0 -or ($memRva + $memSize) -gt $fs.Length) { continue }

                # If this range contains the crashing thread's RSP, walk the stack for return addresses
                if ($crashRsp -ge $memStart -and $crashRsp -lt ($memStart + $memSize)) {
                    $delta = [int64]($crashRsp - $memStart)
                    $avail = [int64]$memSize - $delta
                    $walkLen = [int][math]::Min($avail, 65536)
                    if ($walkLen -ge 8) {
                        $fs.Position = $memRva + $delta
                        $stackBytes = $br.ReadBytes($walkLen)
                        for ($off = 0; $off -le ($stackBytes.Length - 8); $off += 8) {
                            $ptr = [System.BitConverter]::ToUInt64($stackBytes, $off)
                            if ($ptr -lt 0x10000) { continue }
                            foreach ($m in $modules) {
                                if ($ptr -ge $m.Base -and $ptr -lt $m.End) {
                                    if ($m.Leaf -match '(?i)^(RSDragonwilds|UE4SS|vcruntime|msvcp|ntdll|kernel)' -or $m.Name -match '(?i)\\ue4ss\\Mods\\') {
                                        $frame = ("{0}+0x{1:X}" -f $m.DisplayName, ($ptr - $m.Base))
                                        if ($seenFrames.Add($frame)) {
                                            $callFrames.Add($frame)
                                        }
                                    }
                                    break
                                }
                            }
                        }
                    }
                }

                # Scan memory range for Lua errors & active mod scripts
                $fs.Position = $memRva
                $buf = $br.ReadBytes([int]$memSize)
                & $scanBuffer $buf
            }
        }

        # Optional PDB symbolication for UE4SS.dll frames when UE4SS.pdb is present next to UE4SS.dll
        $ue4ssMod = $modules | Where-Object { $_.Leaf -ieq 'UE4SS.dll' } | Select-Object -First 1
        if ($null -ne $ue4ssMod -and $callFrames.Count -gt 0 -and (Test-Path -LiteralPath $ue4ssMod.Name -PathType Leaf)) {
            $ue4ssDirLocal = Split-Path -Parent $ue4ssMod.Name
            $ue4ssPdbPath = Join-Path $ue4ssDirLocal 'UE4SS.pdb'
            if (Test-Path -LiteralPath $ue4ssPdbPath -PathType Leaf) {
                try {
                    if (-not ('CrashDbgHelpResolver' -as [type])) {
                        $dbgHelpCode = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class CrashDbgHelpResolver {
    [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Ansi)]
    public static extern bool SymInitialize(IntPtr hProcess, string UserSearchPath, bool fInvadeProcess);
    [DllImport("dbghelp.dll", SetLastError=true)]
    public static extern uint SymSetOptions(uint SymOptions);
    [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Ansi)]
    public static extern ulong SymLoadModuleEx(IntPtr hProcess, IntPtr hFile, string ImageName, string ModuleName, ulong BaseOfDll, uint DllSize, IntPtr Data, uint Flags);
    [DllImport("dbghelp.dll", SetLastError=true, CharSet=CharSet.Ansi)]
    public static extern bool SymFromAddr(IntPtr hProcess, ulong Address, out ulong Displacement, IntPtr Symbol);
    [DllImport("dbghelp.dll", SetLastError=true)]
    public static extern bool SymCleanup(IntPtr hProcess);

    public static Dictionary<ulong, string> ResolveOffsets(string dllPath, string pdbDir, uint dllSize, ulong[] offsets) {
        var result = new Dictionary<ulong, string>();
        IntPtr hProc = new IntPtr(0x4147);
        SymSetOptions(0x00000002 | 0x00000010); // SYMOPT_UNDNAME | SYMOPT_DEFERRED_LOADS
        if (!SymInitialize(hProc, pdbDir, false)) return result;
        ulong baseAddr = 0x10000000UL;
        uint modSize = dllSize > 0 ? dllSize : 0x2000000U;
        ulong loaded = SymLoadModuleEx(hProc, IntPtr.Zero, dllPath, "UE4SS", baseAddr, modSize, IntPtr.Zero, 0);
        if (loaded == 0) { SymCleanup(hProc); return result; }
        int maxName = 512;
        int structSize = 88;
        IntPtr buf = Marshal.AllocHGlobal(structSize + maxName);
        try {
            foreach (ulong off in offsets) {
                if (result.ContainsKey(off)) continue;
                for (int i = 0; i < structSize + maxName; i++) Marshal.WriteByte(buf, i, 0);
                Marshal.WriteInt32(buf, 0, structSize);
                Marshal.WriteInt32(buf, 80, maxName);
                ulong disp;
                if (SymFromAddr(hProc, baseAddr + off, out disp, buf)) {
                    string name = Marshal.PtrToStringAnsi(IntPtr.Add(buf, 84));
                    if (!string.IsNullOrEmpty(name)) {
                        result[off] = string.Format("{0}+0x{1:X}", name, disp);
                    }
                }
            }
        } finally {
            Marshal.FreeHGlobal(buf);
            SymCleanup(hProc);
        }
        return result;
    }
}
'@
                        Add-Type -TypeDefinition $dbgHelpCode -ErrorAction Stop
                    }

                    $ue4ssOffsets = New-Object System.Collections.Generic.List[uint64]
                    foreach ($f in $callFrames) {
                        if ($f -match '^UE4SS\.dll\+0x([0-9A-Fa-f]+)$') {
                            $ue4ssOffsets.Add([Convert]::ToUInt64($Matches[1], 16))
                        }
                    }
                    if ($ue4ssOffsets.Count -gt 0) {
                        $symMap = [CrashDbgHelpResolver]::ResolveOffsets($ue4ssMod.Name, $ue4ssDirLocal, [uint32]$ue4ssMod.Size, $ue4ssOffsets.ToArray())
                        for ($fi = 0; $fi -lt $callFrames.Count; $fi++) {
                            if ($callFrames[$fi] -match '^UE4SS\.dll\+0x([0-9A-Fa-f]+)$') {
                                $offVal = [Convert]::ToUInt64($Matches[1], 16)
                                if ($symMap.ContainsKey($offVal)) {
                                    $callFrames[$fi] = "$($callFrames[$fi]) [$($symMap[$offVal])]"
                                }
                            }
                        }
                    }
                }
                catch {
                    # Non-fatal: fall back to raw module+offset frames if dbghelp/PDB resolution fails
                }
            }
        }

        if ($callFrames.Count -gt 0) {
            $topFrames = @($callFrames | Select-Object -First 16)
            [void]$out.AppendLine("Call Path (stack): " + ($topFrames -join ' < '))
        }

        if ($luaErrors.Count -gt 0) {
            [void]$out.AppendLine("Lua Errors (mem) : " + (($luaErrors | Select-Object -First 8) -join ' | '))
        }
        if ($luaScripts.Count -gt 0) {
            [void]$out.AppendLine("Lua Scripts (mem): " + (($luaScripts | Select-Object -First 12) -join ', '))
        }

        # Write full unpacked dump artifacts to UnpackDir
        if (-not [string]::IsNullOrWhiteSpace($UnpackDir)) {
            [System.IO.File]::WriteAllText((Join-Path $UnpackDir 'exception.txt'), $out.ToString().TrimEnd(), $utf8NoBomLocal)

            $modSb = New-Object System.Text.StringBuilder
            [void]$modSb.AppendLine("Total Modules: $($modules.Count)")
            if ($modDlls.Count -gt 0) {
                [void]$modSb.AppendLine("Loaded Mod DLLs ($($modDlls.Count)): $($modDlls -join ', ')")
            }
            [void]$modSb.AppendLine('')
            foreach ($m in ($modules | Sort-Object Base)) {
                [void]$modSb.AppendLine(("0x{0:X16} - 0x{1:X16} (0x{2:X8})  {3}" -f $m.Base, $m.End, $m.Size, $m.Name))
            }
            [System.IO.File]::WriteAllText((Join-Path $UnpackDir 'modules.txt'), $modSb.ToString().TrimEnd(), $utf8NoBomLocal)

            $csSb = New-Object System.Text.StringBuilder
            [void]$csSb.AppendLine("Crashing ThreadId: $crashTid | Stack Frames Found: $($callFrames.Count)")
            foreach ($f in $callFrames) { [void]$csSb.AppendLine($f) }
            [System.IO.File]::WriteAllText((Join-Path $UnpackDir 'callstack.txt'), $csSb.ToString().TrimEnd(), $utf8NoBomLocal)

            $luaSb = New-Object System.Text.StringBuilder
            [void]$luaSb.AppendLine("=== In-Memory Lua Errors ($($luaErrors.Count)) ===")
            foreach ($e in $luaErrors) { [void]$luaSb.AppendLine($e) }
            [void]$luaSb.AppendLine('')
            [void]$luaSb.AppendLine("=== In-Memory Lua Mod Scripts ($($luaScripts.Count)) ===")
            foreach ($s in $luaScripts) { [void]$luaSb.AppendLine($s) }
            [System.IO.File]::WriteAllText((Join-Path $UnpackDir 'lua-strings.txt'), $luaSb.ToString().TrimEnd(), $utf8NoBomLocal)
        }

        return $out.ToString().TrimEnd()
    }
    finally {
        $br.Dispose()
        $fs.Dispose()
    }
}

# 1. Resolve latest crash source (UE4SS crash_*.dmp OR UE5 Saved\Crashes folder, whichever is newer)
$resolvedCrashDir = $null
$resolvedDumpFile = $null
$ue4ssDir = if (-not [string]::IsNullOrWhiteSpace($Ue4ssLogPath)) { Split-Path -Parent $Ue4ssLogPath } else { '' }

if (-not [string]::IsNullOrWhiteSpace($CrashDir)) {
    if (Test-Path -LiteralPath $CrashDir -PathType Leaf) {
        $resolvedDumpFile = Get-Item -LiteralPath $CrashDir
    }
    elseif (Test-Path -LiteralPath $CrashDir -PathType Container) {
        $resolvedCrashDir = Get-Item -LiteralPath $CrashDir
    }
    else {
        throw "Specified crash path does not exist: $CrashDir"
    }
}
else {
    $latestUe5Dir = $null
    try {
        if (Test-Path -LiteralPath $CrashesRoot -PathType Container) {
            $latestUe5Dir = Get-ChildItem -LiteralPath $CrashesRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        }
    }
    catch {
        $latestUe5Dir = $null
    }

    $latestUe4ssDump = $null
    if ($ue4ssDir -and (Test-Path -LiteralPath $ue4ssDir -PathType Container)) {
        $latestUe4ssDump = Get-ChildItem -LiteralPath $ue4ssDir -Filter 'crash_*.dmp' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    }

    if ($null -eq $latestUe5Dir -and $null -eq $latestUe4ssDump) {
        throw "No UE5 crash folders under '$CrashesRoot' and no UE4SS crash_*.dmp under '$ue4ssDir'."
    }
    elseif ($null -ne $latestUe4ssDump -and ($null -eq $latestUe5Dir -or $latestUe4ssDump.LastWriteTime -ge $latestUe5Dir.LastWriteTime)) {
        $resolvedDumpFile = $latestUe4ssDump
    }
    else {
        $resolvedCrashDir = $latestUe5Dir
    }
}

$crashSourcePath = if ($null -ne $resolvedDumpFile) { $resolvedDumpFile.FullName } else { $resolvedCrashDir.FullName }
$crashTime = if ($null -ne $resolvedDumpFile) { $resolvedDumpFile.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') } else { $resolvedCrashDir.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') }
$crashFolderPath = if ($null -ne $resolvedCrashDir) { $resolvedCrashDir.FullName } else { '' }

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
[void]$sb.AppendLine("Crash Source : $crashSourcePath")
[void]$sb.AppendLine("Crash Time   : $crashTime")
[void]$sb.AppendLine("Extracted At : $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
[void]$sb.AppendLine('')

$latestDumpDir = Join-Path (Split-Path -Parent $OutputPath) 'latest-dump'
if ($null -ne $resolvedDumpFile) {
    # 2a. Unpack and parse UE4SS crash_*.dmp minidump into .crash-logs\latest-dump\
    [void]$sb.AppendLine('--- UE4SS Minidump Exception Summary ---')
    [void]$sb.AppendLine((Get-MinidumpSummary -DumpPath $resolvedDumpFile.FullName -UnpackDir $latestDumpDir))
    [void]$sb.AppendLine("Unpacked Dump Dir: $latestDumpDir")
    [void]$sb.AppendLine('')

    # Include sibling Relic Mod Manager crash report if present (contains in-memory Lua errors & call path)
    $relicReportPath = Join-Path $resolvedDumpFile.DirectoryName ($resolvedDumpFile.BaseName + '-RelicCrashReport.txt')
    if (Test-Path -LiteralPath $relicReportPath -PathType Leaf) {
        Copy-Item -LiteralPath $relicReportPath -Destination (Join-Path $latestDumpDir 'RelicCrashReport.txt') -Force -ErrorAction SilentlyContinue
        [void]$sb.AppendLine('--- Relic Mod Manager Crash Report ---')
        $relicText = Get-Content -LiteralPath $relicReportPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($relicText) {
            [void]$sb.AppendLine($relicText.Trim())
        }
        [void]$sb.AppendLine('')
    }
}
else {
    # 2b. Parse CrashContext.runtime-xml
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
}

# 4. Extract tail of UE4SS.log if present
$ue4ssTail = @()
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

# Helper to gather relevant codebase snippets based on recent UE4SS mod log lines and explicit -ContextFiles
function Get-CrashCodebaseContext {
    param(
        [string]$RepoRoot,
        [string[]]$Ue4ssLines,
        [string[]]$ExplicitFiles,
        [int]$MaxChars = 14000
    )

    $ctxSb = New-Object System.Text.StringBuilder
    $seenBlocks = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)

    # 1. Explicit -ContextFiles
    foreach ($filePath in @($ExplicitFiles)) {
        if ([string]::IsNullOrWhiteSpace($filePath)) { continue }
        $resolved = if ([System.IO.Path]::IsPathRooted($filePath)) { $filePath } else { Join-Path $RepoRoot $filePath }
        if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) { continue }
        $rel = $resolved.Replace($RepoRoot, '').TrimStart('\', '/')
        $content = Get-Content -LiteralPath $resolved -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($content) {
            [void]$ctxSb.AppendLine("=== File: $rel ===")
            [void]$ctxSb.AppendLine($content)
            [void]$ctxSb.AppendLine('')
        }
    }

    # 2. Auto-match recent Lua mod log lines against repo Lua scripts
    $modLogLines = @($Ue4ssLines | Where-Object { $_ -match '\[Lua\]\s+\[([A-Za-z0-9_-]+)\]' } | Select-Object -Last 12)
    $searchPhrases = New-Object System.Collections.Generic.List[string]
    foreach ($line in $modLogLines) {
        # Strip timestamp and [Lua] [ModName][DEBUG] prefixes
        $msg = [regex]::Replace($line, '^\[[^\]]+\]\s*\[Lua\]\s*(?:\[[^\]]+\]\s*)+', '').Trim()
        # Take the static prefix before dynamic brackets/colons (e.g. "Played custom montage directly on pawn")
        if ($msg -match '^([A-Za-z][A-Za-z0-9 /_-]{7,45})') {
            $phrase = $Matches[1].Trim()
            if ($phrase.Length -ge 8 -and -not $searchPhrases.Contains($phrase)) {
                $searchPhrases.Add($phrase)
            }
        }
    }

    if ($searchPhrases.Count -gt 0) {
        $luaFiles = @(Get-ChildItem -LiteralPath $RepoRoot -Filter '*.lua' -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\tests\\' -and $_.FullName -notmatch '\\archives\\' })

        foreach ($phrase in $searchPhrases) {
            if ($ctxSb.Length -ge $MaxChars) { break }
            $matches = @($luaFiles | Select-String -SimpleMatch -Pattern $phrase -ErrorAction SilentlyContinue | Select-Object -First 3)
            foreach ($m in $matches) {
                if ($ctxSb.Length -ge $MaxChars) { break }
                $startLine = [math]::Max(1, $m.LineNumber - 15)
                $endLine = $m.LineNumber + 25
                $blockKey = "$($m.Path):$startLine-$endLine"
                if (-not $seenBlocks.Add($blockKey)) { continue }

                $rel = $m.Path.Replace($RepoRoot, '').TrimStart('\', '/')
                $allLines = @(Get-Content -LiteralPath $m.Path -Encoding UTF8 -ErrorAction SilentlyContinue)
                $sliceEnd = [math]::Min($allLines.Count, $endLine)
                [void]$ctxSb.AppendLine("=== Codebase Match: $rel (L$startLine-L$sliceEnd, matched: '$phrase') ===")
                for ($ln = $startLine; $ln -le $sliceEnd; $ln++) {
                    [void]$ctxSb.AppendLine(("{0,4}: {1}" -f $ln, $allLines[$ln - 1]))
                }
                [void]$ctxSb.AppendLine('')
            }
        }
    }

    $result = $ctxSb.ToString().Trim()
    if ($result.Length -gt $MaxChars) {
        $result = $result.Substring(0, $MaxChars) + "`n... [codebase context truncated at $MaxChars chars]"
    }
    return $result
}

$summaryText = $sb.ToString()
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutputPath, $summaryText, $utf8NoBom)

# Also save a timestamped copy next to latest-crash.txt so older crashes are preserved
$crashStamp = if ($null -ne $resolvedDumpFile) {
    $resolvedDumpFile.LastWriteTime.ToString('yyyy-MM-dd_HH-mm-ss')
}
else {
    $resolvedCrashDir.LastWriteTime.ToString('yyyy-MM-dd_HH-mm-ss')
}
$outDir = Split-Path -Parent $OutputPath
$archivedPath = Join-Path $outDir "crash-$crashStamp.txt"
if ($archivedPath -ine $OutputPath) {
    [System.IO.File]::WriteAllText($archivedPath, $summaryText, $utf8NoBom)
}

Write-Host "[crash-analyzer] Extracted latest crash report:" -ForegroundColor Cyan
Write-Host "  Source  : $crashSourcePath"
Write-Host "  Latest  : $OutputPath"
if ($archivedPath -ine $OutputPath) {
    Write-Host "  Archive : $archivedPath"
}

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

$codebaseContext = Get-CrashCodebaseContext -RepoRoot $repoRoot -Ue4ssLines $ue4ssTail -ExplicitFiles $ContextFiles

$agentPromptPath = Join-Path $repoRoot '.agents\crash-debugger-agent.md'
if (Test-Path -LiteralPath $agentPromptPath -PathType Leaf) {
    $systemPrompt = (Get-Content -LiteralPath $agentPromptPath -Raw -Encoding UTF8).Trim()
}
else {
    $systemPrompt = @"
You are an expert Unreal Engine 5 (UE5) and UE4SS Lua modding crash analyst for RuneScape: Dragonwilds.
Analyze the provided UE5 crash context, native callstack, game log tail, UE4SS Lua log tail, and relevant mod source code.
Be concise, concrete, and technical. Structure your response with:
1. **Crash Summary**: Exception/assertion type and failing subsystem/function.
2. **Root Cause**: Correlate the UE4SS Lua mod action and source code with the native UE5 crash stack.
3. **Likely Fix / Next Steps**: Specific actionable code changes (referencing file paths and line numbers when available) to fix the crash.
"@
}

$userPrompt = @"
Analyze this RuneScape: Dragonwilds crash report and determine the most likely cause:

$analysisInput
"@

if (-not [string]::IsNullOrWhiteSpace($codebaseContext)) {
    $userPrompt += @"

--- Relevant Mod Source Code Context ---
$codebaseContext
"@
}

$aiResult = Invoke-AiTieredChat `
    -SystemPrompt $systemPrompt `
    -UserPrompt $userPrompt `
    -Temperature 0.2 `
    -TimeoutSec $resolvedTimeout `
    -ModelOverride $modelOverride `
    -TiersFile $tiersFile `
    -Profile 'Analysis' `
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
