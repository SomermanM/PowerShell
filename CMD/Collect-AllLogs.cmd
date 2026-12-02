<# : batch section - PowerShell ignores this block (cmd runs it; PowerShell sees a block comment)
@echo off
:: ============================================================================
::  Collect-AllLogs.cmd  (v5 - single-file .cmd/.ps1 hybrid)
::  Replaces Run-Collect-AllLogs.bat + Collect-AllLogs.ps1 (one file to copy)
::
::  Usage:
::    Double-click                              -> menu, LOCAL
::    Collect-AllLogs.cmd MTA278271             -> menu, remote host
::    Collect-AllLogs.cmd Software              -> Software only, LOCAL
::    Collect-AllLogs.cmd MTA278271 Hardware
::    Collect-AllLogs.cmd Both
::    Collect-AllLogs.cmd Both /auto            -> no menu, no pause, no Explorer
::    Collect-AllLogs.cmd /auto                 -> same, defaults to Both
::                                                 (BeyondTrust Endpoint Automation / SYSTEM)
::    Collect-AllLogs.cmd -CollectionMode Hardware -NoZip
::    Collect-AllLogs.cmd MTA278271 Both -Destination "D:\My Logs" -IncludeSecurity
::                                              -> any Collect-AllLogs parameter passes
::                                                 through (quote values with spaces)
::
::  Modes:
::    Software  Event logs + Cortex + SentinelOne (~5-25+ min)
::    Hardware  Dumps/WER/SetupAPI/CBS... + reports (~2-5+ min; energy ~60s)
::    Both      Everything (~10-45+ min)
::
::  How it works: cmd runs only this block. It elevates (re-launching this same
::  .cmd with the same arguments), then starts powershell.exe with
::  -ExecutionPolicy Bypass (this process only - machine/user policy is not
::  changed) and runs the whole file as a ScriptBlock. To PowerShell this
::  block is a comment. Arguments travel in the PS_ARGS env var, not on the
::  -Command line, so quoted paths survive cmd quoting.
::
::  REMOTE: needs wevtutil /r: (and WinRM for hardware reports).
::  Author : Marnin Somerman, DST - LACMTA ITS
:: ============================================================================

setlocal
set "PS_SELF=%~f0"
set "PS_ARGS=%*"
set "CAL_ELEV="
:: Marker added by our own elevation relaunch - strip it and remember we already tried
if "%~1"=="__CAL_ELEV__" (set "CAL_ELEV=1" & call set "PS_ARGS=%%PS_ARGS:~13%%")
set "CAL_STAGE=launcher"
set "PS_AUTO="

:: /auto (or -Unattended) anywhere = unattended: never raise a UAC prompt.
for %%A in (%*) do if /I "%%~A"=="/auto" set "PS_AUTO=1"
for %%A in (%*) do if /I "%%~A"=="-Unattended" set "PS_AUTO=1"

:: Elevate - re-launch this same .cmd with the same arguments
net session >nul 2>&1
if not errorlevel 1 goto :cal_run
if defined CAL_ELEV (
    echo  [ERROR] Elevation ran but this window still has no admin rights.
    echo          UAC is likely turned off or this account is not a local admin.
    echo          Right-click the .cmd, Run as administrator, and use an admin account.
    pause
    exit /b 1
)
echo  [INFO] Requesting Administrator elevation...
if defined PS_AUTO (
    echo  [ERROR] /auto needs an elevated or SYSTEM context - no UAC prompt in unattended mode.
    exit /b 5
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$q = [char]34; try { Start-Process -FilePath $env:ComSpec -ArgumentList ('/c ' + $q + $q + $env:PS_SELF + $q + ' __CAL_ELEV__ ' + $env:PS_ARGS + $q) -Verb RunAs -ErrorAction Stop } catch { Write-Host (' [ERROR] Elevation failed: ' + $_.Exception.Message); exit 1 }"
if errorlevel 1 (echo  [ERROR] Could not start the elevated copy. Right-click the .cmd and choose Run as administrator. & pause & exit /b 1)
exit /b

:cal_run
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([ScriptBlock]::Create((Get-Content -LiteralPath $env:PS_SELF -Raw)))"
set "PS_RC=%errorlevel%"
if not "%PS_RC%"=="0" if not defined PS_AUTO (echo. & echo  [ERROR] PowerShell exited with code %PS_RC%. See the messages above. & pause)
exit /b %PS_RC%
#>
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Collects Windows Event Logs, Cortex/SentinelOne agent logs, and/or Win11/hardware
    diagnostic artifacts from a local or remote machine.
    Single-file .cmd/.ps1 hybrid: run Collect-AllLogs.cmd (double-click or command line)
    and it self-launches PowerShell with -ExecutionPolicy Bypass (process scope only -
    machine/user policy is not changed). Replaces Run-Collect-AllLogs.bat + Collect-AllLogs.ps1.

.DESCRIPTION
    CollectionMode controls scope:
      Software  - Event logs + Cortex + SentinelOne (~5-25+ min typical)
      Hardware  - Dumps/WER/SetupAPI/CBS/DISM/WU/Panther/Dell + reports (~2-5+ min; energy ~60s)
      Both      - Everything (~10-45+ min)

.PARAMETER CollectionMode
    Software | Hardware | Both. If omitted in an interactive host, prompts with time estimates.

.PARAMETER ComputerName
    Target computer name or IP. Defaults to the local machine.

.PARAMETER Destination
    Root folder where logs will be saved. Defaults to C:\Temp\Logs.

.PARAMETER RemoveEmpty
    Skip channels with 0 events (wevtutil gli numberOfLogRecords). Default: $true.

.PARAMETER MaxSizeMB
    Skip event logs whose on-disk size exceeds this MB. 0 = no limit.

.PARAMETER FilterChannel
    Wildcard filter for event channels. Default: "*".

.PARAMETER MaxDumpMB
    Per-file cap (MB) for dumps copied from Minidump / LiveKernelReports. Default: 1024.
    C:\Windows\MEMORY.DMP is never copied - only its size and date are recorded.

.PARAMETER IncludeSecurity
    Also export the Security log (big; only needed for sign-in cases). Default: off.

.PARAMETER NoZip
    Skip creating <SaveRoot>.zip at the end.

.PARAMETER Unattended
    No prompts, no Explorer window. Defaults to Both if no -CollectionMode.
    Use for BeyondTrust Endpoint Automation / SYSTEM runs.

.PARAMETER EnergyDurationSec
    Seconds for powercfg /energy. Default: 60.

.EXAMPLE
    Collect-AllLogs.cmd
    Double-click: elevates (UAC), shows the Software / Hardware / Both menu, opens the folder at the end.

.EXAMPLE
    Collect-AllLogs.cmd MTA278271 Hardware /auto
    Old .bat syntax still works: [host] [mode] [/auto]. /auto = -Unattended, no menu, no pause,
    and an error (exit 5) instead of a UAC prompt when not already elevated / SYSTEM.

.EXAMPLE
    Collect-AllLogs.cmd -CollectionMode Hardware -NoZip -Destination "D:\My Logs"
    Any parameter passes through from the .cmd command line.

.EXAMPLE
    .\Collect-AllLogs.ps1 -CollectionMode Software
    (File renamed to .ps1 and run directly - works as the old standalone script.)

.EXAMPLE
    .\Collect-AllLogs.ps1 -ComputerName MTA278271 -CollectionMode Both

.NOTES
    Author  : Marnin Somerman, DST - LACMTA ITS
    Requires: PowerShell 5.1+, Run As Administrator
    Output  : C:\Temp\Logs\<HOST>_<MODE>_<yyyyMMdd_HHmm> + .zip (local disk, no OneDrive needed)
    Long paths: folders copied with robocopy, inventory via robocopy /L, zip via tar.exe.
    2026-10-08: named key-log check (MISSING/EMPTY lines), LiveKernelReports, MEMORY.DMP
                record-only, ESRT/BIOS, systeminfo, pnputil, monitor/display/dock CSVs,
                Security off by default, Files.csv + zip + one-screen result table.
    2026-10-21: merged with Run-Collect-AllLogs.bat into one self-launching Collect-AllLogs.cmd
                (cmd header = PowerShell block comment; launcher/menu now in PowerShell).
#>

[CmdletBinding()]
param (
    [ValidateSet('Software','Hardware','Both','')]
    [string]$CollectionMode     = '',
    [string]$ComputerName       = $env:COMPUTERNAME,
    [string]$Destination        = "C:\Temp\Logs",
    [bool]  $RemoveEmpty        = $true,
    [int]   $MaxSizeMB          = 0,
    [string]$FilterChannel      = "*",
    [int]   $MaxDumpMB          = 1024,
    [int]   $EnergyDurationSec  = 60,
    [switch]$IncludeSecurity,
    [switch]$NoZip,
    [switch]$Unattended
)

# ===================== SCRIPT LOCATION (.cmd hybrid) =====================
# Run from Collect-AllLogs.cmd the body executes as a ScriptBlock, so $PSScriptRoot /
# $PSCommandPath are empty there. The .cmd section exports its own full path in PS_SELF.
# If this file is renamed .ps1 and run directly, fall back to the normal automatic vars.
if ($env:PS_SELF) {
    $ScriptPath = $env:PS_SELF
    $ScriptRoot = Split-Path -Parent $env:PS_SELF
} else {
    $ScriptPath = $PSCommandPath
    $ScriptRoot = $PSScriptRoot
}

# ===================== LAUNCHER STAGE (.cmd only) =====================
# Former Run-Collect-AllLogs.bat logic: banner, Software/Hardware/Both menu, /auto,
# then runs the collector in a child powershell.exe (same window) and waits.
# Only active when the .cmd section set CAL_STAGE=launcher; a direct .ps1 run skips it.
if ($env:CAL_STAGE -eq 'launcher') {
    $env:CAL_STAGE = 'collect'   # inherited by the child -> child runs the collector

    # Launcher defaults (same as the old .bat DEST / REMOVE_EMPTY / MAX_SIZE_MB / FILTER)
    $LaunchDefaults = [ordered]@{
        Destination   = "'C:\Temp\Logs'"
        RemoveEmpty   = '$true'
        MaxSizeMB     = '0'
        FilterChannel = "'*'"
    }
    $paramNames  = @('CollectionMode','ComputerName','Destination','RemoveEmpty','MaxSizeMB','FilterChannel',
                     'MaxDumpMB','EnergyDurationSec','IncludeSecurity','NoZip','Unattended',
                     'Verbose','Debug','ErrorAction','WarningAction','InformationAction','ErrorVariable',
                     'WarningVariable','InformationVariable','OutVariable','OutBuffer','PipelineVariable')
    $switchNames = @('IncludeSecurity','NoZip','Unattended','Verbose','Debug')

    function Exit-Launcher([int]$Code, [switch]$Pause) {
        if ($Pause) { & cmd.exe /c pause }
        exit $Code
    }

    # --- Parse the raw cmd arguments (PS_ARGS) with the PowerShell parser ---
    $auto       = $false
    $mode       = ''
    $target     = ''
    $dest       = 'C:\Temp\Logs'
    $named      = @{}
    $passArgs   = New-Object System.Collections.Generic.List[string]
    $positional = New-Object System.Collections.Generic.List[string]

    if (-not [string]::IsNullOrWhiteSpace($env:PS_ARGS)) {
        $tokens = $null; $parseErrors = $null
        $argAst = [System.Management.Automation.Language.Parser]::ParseInput(('& x ' + $env:PS_ARGS), [ref]$tokens, [ref]$parseErrors)
        $cmdAst = $null
        if (-not $parseErrors -and $argAst.EndBlock -and $argAst.EndBlock.Statements.Count -eq 1) {
            $pipe = $argAst.EndBlock.Statements[0]
            if ($pipe -is [System.Management.Automation.Language.PipelineAst] -and $pipe.PipelineElements.Count -eq 1) {
                $cmdAst = $pipe.PipelineElements[0]
            }
        }
        if (-not ($cmdAst -is [System.Management.Automation.Language.CommandAst])) {
            Write-Host ""
            Write-Host " [ERROR] Could not parse the arguments: $env:PS_ARGS" -ForegroundColor Red
            if ($parseErrors) { $parseErrors | ForEach-Object { Write-Host "         $($_.Message)" -ForegroundColor Red } }
            Write-Host ""
            Exit-Launcher 1 -Pause:($env:PS_ARGS -notmatch '(?i)(^|\s)(/auto|-Unattended)(\s|$)')
        }

        $elems = @($cmdAst.CommandElements | Select-Object -Skip 1)
        for ($i = 0; $i -lt $elems.Count; $i++) {
            $e = $elems[$i]
            if ($e -is [System.Management.Automation.Language.CommandParameterAst]) {
                # Resolve abbreviations (-Coll -> CollectionMode) like PowerShell does
                $pn = $e.ParameterName
                $hit = @($paramNames | Where-Object { $_ -eq $pn })
                if ($hit.Count -eq 0) { $hit = @($paramNames | Where-Object { $_ -like "$pn*" }) }
                $canon = if ($hit.Count -eq 1) { $hit[0] } else { $pn }

                # CollectionMode / ComputerName are re-added below from the resolved $mode / $target
                $keep = $canon -notin @('CollectionMode','ComputerName')
                if ($keep) { $passArgs.Add($e.Extent.Text) }
                $valAst = $null
                if ($e.Argument) {
                    $valAst = $e.Argument
                } elseif ($canon -notin $switchNames -and ($i + 1) -lt $elems.Count -and
                          -not ($elems[$i + 1] -is [System.Management.Automation.Language.CommandParameterAst])) {
                    $i++
                    $valAst = $elems[$i]
                    if ($keep) { $passArgs.Add($valAst.Extent.Text) }
                }
                $val = $true
                if ($valAst) {
                    try { $val = $valAst.SafeGetValue() } catch { $val = $valAst.Extent.Text.Trim("'", '"') }
                }
                $named[$canon] = $val
            } else {
                $text = $e.Extent.Text
                try { $text = [string]$e.SafeGetValue() } catch { }
                if ($text -ieq '/auto') { $auto = $true } else { $positional.Add($text) }
            }
        }
    }

    # Positional args keep the old .bat meaning: [host] [Software|Hardware|Both]
    $modeWords = @('Software','Hardware','Both')
    $pos = @($positional)
    if ($pos.Count -ge 1) {
        $m1 = $modeWords | Where-Object { $_ -ieq $pos[0] }
        if ($m1) {
            $mode = $m1
            $extra = @($pos | Select-Object -Skip 1)
        } else {
            $target = $pos[0]
            if ($pos.Count -ge 2) {
                $m2 = $modeWords | Where-Object { $_ -ieq $pos[1] }
                if ($m2) { $mode = $m2 }
            }
            $extra = @($pos | Select-Object -Skip 2)
        }
        foreach ($x in $extra) { Write-Host " [WARN] Ignoring extra argument: $x" -ForegroundColor Yellow }
    }
    # Named parameters win over positional ones
    if ($named.ContainsKey('CollectionMode') -and $named['CollectionMode']) {
        $mode = [string]$named['CollectionMode']
        $m = $modeWords | Where-Object { $_ -ieq $mode }
        if ($m) { $mode = $m }
    }
    if ($named.ContainsKey('ComputerName') -and $named['ComputerName']) { $target = [string]$named['ComputerName'] }
    if ($named.ContainsKey('Destination')  -and $named['Destination'])  { $dest   = [string]$named['Destination'] }
    if ($named.ContainsKey('Unattended')   -and $named['Unattended'])   { $auto   = $true }

    Write-Host ""
    Write-Host " ========================================================="
    Write-Host "  MTA Full Log Collector - LACMTA ITS DST"
    Write-Host " ========================================================="
    if ($target) {
        Write-Host "  Target       : $target"
        Write-Host "  REMOTE NOTE  : Needs WinRM / wevtutil /r: access on target"
    } else {
        Write-Host "  Target       : LOCAL MACHINE ($env:COMPUTERNAME)"
    }
    Write-Host "  Save to      : $dest"
    Write-Host "  Script       : $ScriptPath"
    Write-Host " ========================================================="
    Write-Host ""

    if ($auto -and -not $mode) { $mode = 'Both' }

    if (-not $mode) {
        Write-Host "  What do you want to collect?"
        Write-Host "  ---------------------------------------------------------------"
        Write-Host "  [1] Software only   Event logs + Cortex + SentinelOne"
        Write-Host "                      Typical time: ~5-25+ min"
        Write-Host "                      (larger if Security log is huge or S1 LogCollector runs)"
        Write-Host "  [2] Hardware only   Dumps, WER, SetupAPI, CBS/DISM/WU/Panther, Dell,"
        Write-Host "                      msinfo / dxdiag / powercfg reports"
        Write-Host "                      Typical time: ~2-5+ min (powercfg /energy ~60 sec alone)"
        Write-Host "  [3] Both            Software + Hardware"
        Write-Host "                      Typical time: ~10-45+ min"
        Write-Host "  ---------------------------------------------------------------"
        Write-Host ""
        Write-Host -NoNewline "  Enter 1, 2, or 3 [default 3]: "
        $choice = [Console]::ReadLine()
        if ($null -eq $choice) { $choice = '' }
        $choice = $choice.Trim()
        if ($choice -eq '') { $choice = '3' }
        switch ($choice) {
            '1'        { $mode = 'Software' }
            '2'        { $mode = 'Hardware' }
            '3'        { $mode = 'Both' }
            'Software' { $mode = 'Software' }
            'Hardware' { $mode = 'Hardware' }
            'Both'     { $mode = 'Both' }
        }
        if (-not $mode) {
            Write-Host " [ERROR] Invalid choice."
            Exit-Launcher 1 -Pause
        }
    }

    Write-Host "  Mode         : $mode"
    if ($mode -ieq 'Software') { Write-Host "  Est. time    : ~5-25+ min" }
    if ($mode -ieq 'Hardware') { Write-Host "  Est. time    : ~2-5+ min (energy ~60 sec)" }
    if ($mode -ieq 'Both')     { Write-Host "  Est. time    : ~10-45+ min" }
    Write-Host ""
    Write-Host "  A progress bar will appear in the PowerShell window."
    Write-Host ""

    # --- Build the collector call (values single-quoted; user's own args passed verbatim) ---
    function ConvertTo-PSLiteral([string]$s) { "'" + ($s -replace "'", "''") + "'" }
    $callArgs = New-Object System.Collections.Generic.List[string]
    $callArgs.Add('-CollectionMode ' + (ConvertTo-PSLiteral $mode))
    if ($target) { $callArgs.Add('-ComputerName ' + (ConvertTo-PSLiteral $target)) }
    foreach ($k in $LaunchDefaults.Keys) {
        if (-not $named.ContainsKey($k)) { $callArgs.Add("-$k " + $LaunchDefaults[$k]) }
    }
    foreach ($a in $passArgs) { $callArgs.Add($a) }
    if ($auto -and -not $named.ContainsKey('Unattended')) { $callArgs.Add('-Unattended') }

    $childCmd = '& ([ScriptBlock]::Create((Get-Content -LiteralPath ' + (ConvertTo-PSLiteral $ScriptPath) + ' -Raw))) ' + ($callArgs -join ' ')
    $encoded  = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCmd))
    $psExe    = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }

    & $psExe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded
    $psExit = $LASTEXITCODE
    if ($null -eq $psExit) { $psExit = 1 }

    $lastRun = [System.IO.Path]::Combine($dest, 'last_run.txt')   # string join, like the .bat (no drive lookup)
    if ($auto) {
        Write-Host " [DONE] exit $psExit"
        if (Test-Path -LiteralPath $lastRun) { Get-Content -LiteralPath $lastRun | Write-Host }
        exit $psExit
    }

    Write-Host ""
    if ($psExit -eq 0) {
        Write-Host " [SUCCESS] Log collection completed."
        Write-Host "           Files saved under: $dest"
    } else {
        Write-Host " [WARNING] PowerShell exited with code $psExit."
        Write-Host "           Check the output above for errors."
    }

    $openDir = $dest
    if (Test-Path -LiteralPath $lastRun) {
        $first = Get-Content -LiteralPath $lastRun -TotalCount 1 -ErrorAction SilentlyContinue
        if ($first) { $openDir = $first.Trim() }
    }

    Write-Host ""
    Write-Host " Press any key to open the log folder..."
    & cmd.exe /c 'pause >nul'
    if ($openDir -and (Test-Path -LiteralPath $openDir)) {
        Start-Process explorer.exe -ArgumentList ('"' + $openDir + '"')
    } elseif (Test-Path -LiteralPath $dest) {
        Start-Process explorer.exe -ArgumentList ('"' + $dest + '"')
    }
    exit $psExit
}

function Write-Status($Message, $Color = "Cyan") {
    Write-Host "[$(Get-Date -Format 'HH:mm:ss')] $Message" -ForegroundColor $Color
}
function Write-OK($m)   { Write-Status "  [OK]    $m" "Green"  }
function Write-SKIP($m) { Write-Status " [SKIP]   $m" "Yellow" }
function Write-ERR($m)  { Write-Status " [ERR]    $m" "Red"    }
function Write-CLEAN($m){ Write-Status " [CLEAN]  $m" "DarkGray" }

function Resolve-CollectionMode {
    param([string]$Mode)
    if ($Mode -in @('Software','Hardware','Both')) { return $Mode }

    $interactive = $Host.Name -ne 'ServerRemoteHost' -and -not [Console]::IsInputRedirected
    if (-not $interactive) {
        Write-SKIP "No CollectionMode and non-interactive host - defaulting to Both"
        return 'Both'
    }

    Write-Host ""
    Write-Host "  What do you want to collect?" -ForegroundColor White
    Write-Host "  ---------------------------------------------------------------"
    Write-Host "  [1] Software only   Event logs + Cortex + SentinelOne"
    Write-Host "                      Typical time: ~5-25+ min (big Security logs / S1 LogCollector slower)"
    Write-Host "  [2] Hardware only   Dumps, WER, SetupAPI, CBS/DISM/WU/Panther, Dell,"
    Write-Host "                      msinfo/dxdiag/powercfg reports"
    Write-Host "                      Typical time: ~2-5+ min (powercfg /energy alone ~60 sec)"
    Write-Host "  [3] Both            Software + Hardware"
    Write-Host "                      Typical time: ~10-45+ min"
    Write-Host "  ---------------------------------------------------------------"
    Write-Host ""

    while ($true) {
        $choice = Read-Host "  Enter 1, 2, or 3 (default 3)"
        if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '3' }
        switch ($choice.Trim()) {
            '1' { return 'Software' }
            '2' { return 'Hardware' }
            '3' { return 'Both' }
            'Software' { return 'Software' }
            'Hardware' { return 'Hardware' }
            'Both' { return 'Both' }
            default { Write-Host "  Invalid choice. Enter 1, 2, or 3." -ForegroundColor Yellow }
        }
    }
}

if ($Unattended -and $CollectionMode -notin @('Software','Hardware','Both')) { $CollectionMode = 'Both' }
$CollectionMode = Resolve-CollectionMode -Mode $CollectionMode
$DoSoftware = $CollectionMode -in @('Software','Both')
$DoHardware = $CollectionMode -in @('Hardware','Both')

$TargetHost = $ComputerName.ToUpper()
$Timestamp  = Get-Date -Format "yyyyMMdd_HHmm"
$modeTag = switch ($CollectionMode) {
    'Software' { 'SW' }
    'Hardware' { 'HW' }
    default    { 'ALL' }
}
$SaveRoot = Join-Path $Destination ($TargetHost + "_" + $modeTag + "_" + $Timestamp)

$IsRemote = ($TargetHost -ne $env:COMPUTERNAME.ToUpper()) -and
            ($TargetHost -ne "LOCALHOST") -and
            ($TargetHost -ne "127.0.0.1")

function Get-TargetPath {
    param([string]$LocalPath)
    if (-not $IsRemote) { return $LocalPath }
    if ($LocalPath -match '^[A-Za-z]:\\(.*)$') {
        return ("\\{0}\{1}$\{2}" -f $TargetHost, $LocalPath.Substring(0,1), $Matches[1])
    }
    return $LocalPath
}

# Long-path-safe file inventory (robocopy /L list mode - no copy happens)
function Get-TreeFiles {
    param([string]$Root)
    if (-not (Test-Path -LiteralPath $Root)) { return }
    $listDest = Join-Path $env:TEMP ("_list_" + $PID)
    $out = & robocopy.exe $Root $listDest /L /S /XJ /BYTES /FP /NC /NDL /NJH /NJS /R:0 /W:0 2>$null
    foreach ($line in $out) {
        if ($line -match '^\s*(\d+)\s+(\S.*)$') {
            [PSCustomObject]@{ Path = $Matches[2].Trim(); Bytes = [long]$Matches[1] }
        }
    }
}

function Copy-AgentLogFolder {
    param(
        [string]$SourcePath,
        [string]$DestDir,
        [string]$Label,
        [int]$MaxFileMB = 0
    )
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        Write-SKIP "$Label path not found: $SourcePath"
        return "NOT FOUND"
    }
    try {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
        $roboArgs = @(
            $SourcePath, $DestDir,
            "/E", "/XJ", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"
        )
        if ($MaxFileMB -gt 0) { $roboArgs += ("/MAX:{0}" -f ([long]$MaxFileMB * 1MB)) }
        & robocopy.exe @roboArgs | Out-Null
        $roboExit = $LASTEXITCODE
        if ($roboExit -ge 8) { throw "robocopy exit code $roboExit" }
        $copied = @(Get-TreeFiles $DestDir)
        $fileCount = $copied.Count
        $bytes = ($copied | Measure-Object -Property Bytes -Sum).Sum
        if (-not $bytes) { $bytes = [long]0 }
        $sizeMB = [math]::Round($bytes / 1MB, 2)
        Write-OK "$Label`: $fileCount file(s), $sizeMB MB"
        return "OK ($fileCount files, $sizeMB MB)"
    } catch {
        Write-ERR "$Label copy failed: $_"
        return "ERROR ($_)"
    }
}

function Copy-SingleFileSafe {
    param(
        [string]$SourceFile,
        [string]$DestDir,
        [string]$Label,
        [int]$MaxMB = 0
    )
    if (-not (Test-Path -LiteralPath $SourceFile)) {
        Write-SKIP "$Label not found: $SourceFile"
        return "NOT FOUND"
    }
    try {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
        $item = Get-Item -LiteralPath $SourceFile
        $sizeMB = [math]::Round($item.Length / 1MB, 2)
        if ($MaxMB -gt 0 -and $item.Length -gt ($MaxMB * 1MB)) {
            Write-SKIP "$Label too large ($sizeMB MB > $MaxMB MB): $SourceFile"
            return "SKIPPED (${sizeMB}MB > ${MaxMB}MB)"
        }
        Copy-Item -LiteralPath $SourceFile -Destination (Join-Path $DestDir $item.Name) -Force
        Write-OK "$Label`: $($item.Name) ($sizeMB MB)"
        return "OK ($sizeMB MB)"
    } catch {
        Write-ERR "$Label copy failed: $_"
        return "ERROR ($_)"
    }
}

$HardwareStatus = New-Object System.Collections.Generic.List[string]
$Results  = New-Object System.Collections.Generic.List[PSCustomObject]
$Exported = 0
$Removed  = 0
$Skipped  = 0
$Errors   = 0
$AllChannels = @()
$CortexStatus = "SKIPPED (software not selected)"
$DefenderStatus = "SKIPPED (software not selected)"
$S1Status = "SKIPPED (software not selected)"
$S1CollectorStatus = "SKIPPED"
$CortexSrc = "n/a"
$S1LogSrc = "n/a"

$timeHint = switch ($CollectionMode) {
    'Software' { '~5-25+ min typical' }
    'Hardware' { '~2-5+ min typical (energy ~60 sec)' }
    default    { '~10-45+ min typical' }
}

Write-Status "=== MTA Full Log Collector ===" "White"
Write-Status "Mode         : $CollectionMode  ($timeHint)"
Write-Status "Target       : $TargetHost"
Write-Status "Save to      : $SaveRoot"
if ($DoSoftware) {
    Write-Status "Remove empty : $RemoveEmpty"
    Write-Status "Max size     : $(if ($MaxSizeMB -gt 0) { "$MaxSizeMB MB" } else { "No limit" })"
    Write-Status "Filter       : $FilterChannel"
    Write-Status "Security log : $(if ($IncludeSecurity) { 'included' } else { 'excluded (use -IncludeSecurity)' })"
}
Write-Status "Remote/Local : $(if ($IsRemote) { 'REMOTE' } else { 'LOCAL' })"
if ($DoSoftware) {
    Write-Status "Software     : Event logs + Cortex + SentinelOne"
}
if ($DoHardware) {
    Write-Status "Hardware     : dumps, LiveKernelReports, WER, SetupAPI, CBS/DISM/WU/Panther, Dell, reports, snapshots"
}
Write-Status ""

try {
    New-Item -ItemType Directory -Path $SaveRoot -Force | Out-Null
    if ($DoSoftware) {
        foreach ($sub in @("Classic","Microsoft","Other","Cortex","SentinelOne")) {
            New-Item -ItemType Directory -Path (Join-Path $SaveRoot $sub) -Force | Out-Null
        }
    }
    if ($DoHardware) {
        $hwRoot = Join-Path $SaveRoot "Hardware"
        New-Item -ItemType Directory -Path $hwRoot -Force | Out-Null
        foreach ($sub in @("Minidump","LiveKernelReports","WER","SetupAPI","CBS","DISM","WindowsUpdate","Panther","Dell","Reports")) {
            New-Item -ItemType Directory -Path (Join-Path $hwRoot $sub) -Force | Out-Null
        }
    }
    Write-OK "Output folder created: $SaveRoot"
} catch {
    Write-ERR "Cannot create output folder: $_"
    exit 1
}

function Invoke-Wevtutil {
    param([string]$Arguments)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName               = "wevtutil.exe"
    $psi.Arguments              = $Arguments
    $psi.UseShellExecute        = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.CreateNoWindow         = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $stdoutTask = $p.StandardOutput.ReadToEndAsync()
    $stderrTask = $p.StandardError.ReadToEndAsync()
    $p.WaitForExit()
    return @{
        Stdout   = $stdoutTask.Result
        Stderr   = $stderrTask.Result
        ExitCode = $p.ExitCode
    }
}

function Get-SafeFileName($ChannelName) {
    $safe = $ChannelName -replace '[/\\:*?"<>| ]', '_'
    if ($safe.Length -gt 150) { $safe = $safe.Substring(0, 150) }
    return $safe + ".evtx"
}

function Get-LogFileSize($Channel) {
    $glArgs = "gl `"$Channel`""
    if ($IsRemote) { $glArgs += " /r:$TargetHost" }
    $r = Invoke-Wevtutil $glArgs
    if ($r.Stdout -match "fileSize:\s*(\d+)") {
        return [long]$Matches[1]
    }
    return 0
}

function Get-LogRecordCount($Channel) {
    $gliArgs = "gli `"$Channel`""
    if ($IsRemote) { $gliArgs += " /r:$TargetHost" }
    $r = Invoke-Wevtutil $gliArgs
    if ($r.ExitCode -eq 0 -and $r.Stdout -match "numberOfLogRecords:\s*(\d+)") {
        return [long]$Matches[1]
    }
    return -1
}

# Logs Win Logs needs by name on every case. Exported even if the channel filter
# missed them; a log that doesn't exist gets a MISSING line instead of stopping.
$KeyLogs = @(
    'System','Application','Setup',
    'Microsoft-Windows-Kernel-PnP/Configuration',
    'Microsoft-Windows-Kernel-Boot/Operational',
    'Microsoft-Windows-Diagnostics-Performance/Operational',
    'Microsoft-Windows-WindowsUpdateClient/Operational',
    'Microsoft-Windows-DeviceSetupManager/Admin',
    'Microsoft-Windows-BitLocker/BitLocker Management',
    'Microsoft-Windows-Windows Defender/Operational',
    'Microsoft-Windows-GroupPolicy/Operational',
    'Microsoft-Windows-WLAN-AutoConfig/Operational',
    'Microsoft-Windows-NetworkProfile/Operational',
    'Microsoft-Windows-Dhcp-Client/Admin',
    'Microsoft-Windows-Storage-Storport/Operational',
    'Microsoft-Windows-Ntfs/Operational',
    'Intel-Gfx-Display-External/GfxDisplayExEventViewer',
    'Intel-GFX-Info/Application',
    'Intel-GFX-Info/System',
    'Intel Graphics Software',
    'Microsoft-Windows-PowerShell/Operational',
    'Microsoft-Windows-TaskScheduler/Operational',
    'Microsoft-Windows-Sysmon/Operational'
)
$KeyCheck = New-Object System.Collections.Generic.List[PSCustomObject]

function Export-Channel {
    param([string]$Channel, [switch]$IgnoreSizeLimit)

    if ($Channel -match "^(System|Application|Security|Setup|ForwardedEvents|HardwareEvents)$") {
        $SubFolder = "Classic"
    } elseif ($Channel -match "^Microsoft-") {
        $SubFolder = "Microsoft"
    } else {
        $SubFolder = "Other"
    }
    $FileName = Get-SafeFileName $Channel
    $OutFile  = Join-Path (Join-Path $SaveRoot $SubFolder) $FileName
    $remote   = if ($IsRemote) { " /r:$TargetHost" } else { "" }

    $recCount = Get-LogRecordCount $Channel
    if ($recCount -lt 0) {
        $gl = Invoke-Wevtutil ("gl `"$Channel`"" + $remote)
        if ($gl.ExitCode -ne 0) {
            Write-SKIP "MISSING (not on this PC): $Channel"
            $row = [PSCustomObject]@{ Channel = $Channel; File = "-"; Status = "MISSING"; Records = -1; SizeKB = 0 }
            $script:Results.Add($row); return $row
        }
    }

    if ($RemoveEmpty -and $recCount -eq 0) {
        Write-CLEAN "EMPTY (0 events): $Channel"
        $script:Removed++
        $row = [PSCustomObject]@{ Channel = $Channel; File = "$SubFolder\$FileName"; Status = "REMOVED (empty, 0 events)"; Records = 0; SizeKB = 0 }
        $script:Results.Add($row); return $row
    }

    if ($MaxSizeMB -gt 0 -and -not $IgnoreSizeLimit) {
        $diskSize = Get-LogFileSize $Channel
        if ($diskSize -gt ($MaxSizeMB * 1MB)) {
            $sizeMB = [math]::Round($diskSize / 1MB, 1)
            Write-SKIP "TOO LARGE ($sizeMB MB): $Channel"
            $script:Skipped++
            $row = [PSCustomObject]@{ Channel = $Channel; File = "$SubFolder\$FileName"; Status = "SKIPPED (${sizeMB}MB > ${MaxSizeMB}MB limit)"; Records = $recCount; SizeKB = [math]::Round($diskSize / 1KB, 1) }
            $script:Results.Add($row); return $row
        }
    }

    $r = Invoke-Wevtutil ("epl `"$Channel`" `"$OutFile`" /ow:true" + $remote)
    if ($r.ExitCode -eq 0) {
        $item   = Get-Item -LiteralPath $OutFile -ErrorAction SilentlyContinue
        $sizeKB = if ($item) { [math]::Round($item.Length / 1KB, 1) } else { 0 }
        Write-OK "$Channel ($recCount rec, $sizeKB KB)"
        $script:Exported++
        $row = [PSCustomObject]@{ Channel = $Channel; File = "$SubFolder\$FileName"; Status = "OK"; Records = $recCount; SizeKB = $sizeKB }
    } else {
        $errMsg = $r.Stderr.Trim() -replace "`r`n"," "
        Write-ERR "$Channel -- exit $($r.ExitCode): $errMsg"
        $script:Errors++
        $row = [PSCustomObject]@{ Channel = $Channel; File = "$SubFolder\$FileName"; Status = "ERROR (exit $($r.ExitCode))"; Records = $recCount; SizeKB = 0 }
    }
    $script:Results.Add($row); return $row
}

# ===================== SOFTWARE =====================
if ($DoSoftware) {
    Write-Status "Enumerating event log channels on $TargetHost..."

    $elArgs = "el"
    if ($IsRemote) { $elArgs = "el /r:$TargetHost" }

    $elResult    = Invoke-Wevtutil $elArgs
    $AllChannels = $elResult.Stdout -split "`n" |
                   ForEach-Object { $_.Trim() } |
                   Where-Object { $_ -ne "" }

    if ($FilterChannel -ne "*") {
        $AllChannels = $AllChannels | Where-Object { $_ -like $FilterChannel }
    }
    if (-not $IncludeSecurity) {
        $AllChannels = $AllChannels | Where-Object { $_ -ne 'Security' }
    }

    Write-Status "Found $(@($AllChannels).Count) channels matching filter '$FilterChannel'"
    Write-Status ""

    $Total = @($AllChannels).Count
    $Index = 0

    foreach ($Channel in $AllChannels) {
        $Index++
        $Pct = if ($Total -gt 0) { [math]::Round(($Index / $Total) * 100) } else { 100 }
        Write-Progress -Activity "Exporting Event Logs from $TargetHost" `
                       -Status "$Index of $Total ($Pct%) - $Channel" `
                       -PercentComplete $Pct
        $null = Export-Channel $Channel
    }

    # Named key-log pass: reuse what the sweep got, export by name if the sweep missed it
    Write-Status ""
    Write-Status "Checking key logs by name ..."
    foreach ($k in $KeyLogs) {
        $row = $Results | Where-Object { $_.Channel -eq $k } | Select-Object -First 1
        if (-not $row) { $row = Export-Channel $k -IgnoreSizeLimit }
        $kStatus = switch -Wildcard ($row.Status) {
            'OK'        { 'OK' }
            'MISSING'   { 'MISSING' }
            'REMOVED*'  { 'EMPTY' }
            'SKIPPED*'  { 'SKIPPED-SIZE' }
            default     { $row.Status }
        }
        $KeyCheck.Add([PSCustomObject]@{ Log = $k; Records = $row.Records; KB = $row.SizeKB; Status = $kStatus })
    }

    Write-Progress -Activity "Exporting Event Logs" -Completed

    Write-Status ""
    # Defender MPLog / MPDetection: what Defender scanned, detected, quarantined
    $DefenderStatus = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\ProgramData\Microsoft\Windows Defender\Support") -DestDir (Join-Path $SaveRoot "Defender") -Label "Defender Support"
    if ($DefenderStatus -like "ERROR*") { $Errors++ }

    Write-Status ""
    $CortexSrc = Get-TargetPath "C:\ProgramData\Cyvera\Logs"
    $CortexStatus = Copy-AgentLogFolder -SourcePath $CortexSrc -DestDir (Join-Path $SaveRoot "Cortex") -Label "Cortex"
    if ($CortexStatus -like "ERROR*") { $Errors++ }

    Write-Status ""
    $S1LogSrc = Get-TargetPath "C:\ProgramData\Sentinel\logs"
    $S1Dest   = Join-Path $SaveRoot "SentinelOne"
    $S1Status = Copy-AgentLogFolder -SourcePath $S1LogSrc -DestDir (Join-Path $S1Dest "logs") -Label "SentinelOne"

    $S1UserMode = Get-TargetPath "C:\ProgramData\Sentinel\UserModeLogs"
    if (Test-Path -LiteralPath $S1UserMode) {
        $umStatus = Copy-AgentLogFolder -SourcePath $S1UserMode -DestDir (Join-Path $S1Dest "UserModeLogs") -Label "SentinelOne UserMode"
        $S1Status = "$S1Status; UserMode: $umStatus"
    }

    $S1CollectorStatus = "SKIPPED (remote or not installed)"
    if (-not $IsRemote) {
        $collector = Get-ChildItem -Path "C:\Program Files\SentinelOne" -Recurse -Filter "LogCollector.exe" -ErrorAction SilentlyContinue |
                     Select-Object -First 1
        if ($collector) {
            Write-Status "Running SentinelOne LogCollector.exe ..."
            $bundleDir = Join-Path $S1Dest "LogCollector"
            New-Item -ItemType Directory -Path $bundleDir -Force | Out-Null
            try {
                $p = Start-Process -FilePath $collector.FullName `
                        -ArgumentList "WorkingDirectory=$bundleDir" `
                        -Wait -PassThru -NoNewWindow
                $gz = Get-ChildItem -LiteralPath $bundleDir -Filter "*.gz" -ErrorAction SilentlyContinue
                if ($gz) {
                    Write-OK ("SentinelOne LogCollector: {0}" -f ($gz | Select-Object -ExpandProperty Name -First 1))
                    $S1CollectorStatus = "OK ($($gz.Count) gz)"
                } else {
                    Write-SKIP "LogCollector finished (exit $($p.ExitCode)) but no .gz found"
                    $S1CollectorStatus = "NO OUTPUT (exit $($p.ExitCode))"
                }
            } catch {
                Write-ERR "LogCollector failed: $_"
                $S1CollectorStatus = "ERROR ($_)"
                $Errors++
            }
        } else {
            Write-SKIP "LogCollector.exe not found under C:\Program Files\SentinelOne"
            $S1CollectorStatus = "NOT INSTALLED"
        }
    } else {
        Write-SKIP "LogCollector skipped on remote targets"
    }

    if ($S1Status -like "ERROR*") { $Errors++ }
} else {
    Write-SKIP "Software collection skipped (mode=$CollectionMode)"
}

# ===================== HARDWARE =====================
if ($DoHardware) {
    Write-Status ""
    Write-Status "Collecting Hardware / SystemHealth artifacts ..."
    $hwRoot = Join-Path $SaveRoot "Hardware"

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\Minidump") -DestDir (Join-Path $hwRoot "Minidump") -Label "Minidump" -MaxFileMB $MaxDumpMB
    $HardwareStatus.Add("Minidump: $st")
    if ($st -like "ERROR*") { $Errors++ }

    # Display driver timeouts (TDR / WATCHDOG) land here - key for screen blackout cases
    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\LiveKernelReports") -DestDir (Join-Path $hwRoot "LiveKernelReports") -Label "LiveKernelReports" -MaxFileMB $MaxDumpMB
    $HardwareStatus.Add("LiveKernelReports: $st (per-file cap $MaxDumpMB MB)")
    if ($st -like "ERROR*") { $Errors++ }

    # MEMORY.DMP: record size/date only, never copied
    $memDmp = Get-TargetPath "C:\Windows\MEMORY.DMP"
    $memItem = Get-Item -LiteralPath $memDmp -ErrorAction SilentlyContinue
    if ($memItem) {
        $st = "PRESENT {0} MB, {1} (not copied)" -f [math]::Round($memItem.Length / 1MB, 0), $memItem.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
        Write-OK "MEMORY.DMP $st"
    } else {
        $st = "NOT FOUND"
        Write-SKIP "MEMORY.DMP not found"
    }
    $HardwareStatus.Add("MEMORY.DMP: $st")

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\ProgramData\Microsoft\Windows\WER") `
            -DestDir (Join-Path $hwRoot "WER") -Label "WER"
    $HardwareStatus.Add("WER: $st")
    if ($st -like "ERROR*") { $Errors++ }

    $setupDest = Join-Path $hwRoot "SetupAPI"
    $s1 = Copy-SingleFileSafe -SourceFile (Get-TargetPath "C:\Windows\INF\setupapi.dev.log") -DestDir $setupDest -Label "setupapi.dev.log"
    $s2 = Copy-SingleFileSafe -SourceFile (Get-TargetPath "C:\Windows\INF\setupapi.app.log") -DestDir $setupDest -Label "setupapi.app.log"
    $HardwareStatus.Add("SetupAPI: dev=$s1; app=$s2")
    if ($s1 -like "ERROR*" -or $s2 -like "ERROR*") { $Errors++ }

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\Logs\CBS") -DestDir (Join-Path $hwRoot "CBS") -Label "CBS"
    $HardwareStatus.Add("CBS: $st")
    if ($st -like "ERROR*") { $Errors++ }

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\Logs\DISM") -DestDir (Join-Path $hwRoot "DISM") -Label "DISM"
    $HardwareStatus.Add("DISM: $st")
    if ($st -like "ERROR*") { $Errors++ }

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\Logs\WindowsUpdate") -DestDir (Join-Path $hwRoot "WindowsUpdate") -Label "WindowsUpdate"
    $HardwareStatus.Add("WindowsUpdate: $st")
    if ($st -like "ERROR*") { $Errors++ }

    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\Windows\Panther") -DestDir (Join-Path $hwRoot "Panther") -Label "Panther"
    $HardwareStatus.Add("Panther: $st")
    if ($st -like "ERROR*") { $Errors++ }

    # Whole Dell tree: includes UpdateService\UpdatePackage\log (BIOS/driver installer logs),
    # UpdateService\Log, CommandUpdate, SupportAssist
    $st = Copy-AgentLogFolder -SourcePath (Get-TargetPath "C:\ProgramData\Dell") -DestDir (Join-Path $hwRoot "Dell") -Label "Dell"
    $HardwareStatus.Add("Dell: $st")
    if ($st -like "ERROR*") { $Errors++ }

    $reportDir = Join-Path $hwRoot "Reports"

    function Invoke-LocalReport {
        param(
            [string]$Name,
            [scriptblock]$Action
        )
        Write-Status "Generating report: $Name ..."
        try {
            & $Action
            Write-OK "Report: $Name"
            return "OK"
        } catch {
            Write-ERR "Report $Name failed: $_"
            return "ERROR ($_)"
        }
    }

    if ($IsRemote) {
        Write-Status "Attempting remote report generation via WinRM on $TargetHost ..."
        $remoteScript = {
            param($OutDir, $EnergySec)
            $ErrorActionPreference = 'Continue'
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
            $results = @{}

            try {
                $nfo = Join-Path $OutDir "msinfo32.nfo"
                $txt = Join-Path $OutDir "msinfo32.txt"
                Start-Process -FilePath "$env:SystemRoot\System32\msinfo32.exe" -ArgumentList "/nfo `"$nfo`"" -Wait -NoNewWindow
                Start-Process -FilePath "$env:SystemRoot\System32\msinfo32.exe" -ArgumentList "/report `"$txt`"" -Wait -NoNewWindow
                $results['msinfo32'] = 'OK'
            } catch { $results['msinfo32'] = "ERROR $_" }

            try {
                $dx = Join-Path $OutDir "dxdiag.txt"
                Start-Process -FilePath "$env:SystemRoot\System32\dxdiag.exe" -ArgumentList "/whql:off /t `"$dx`"" -Wait -NoNewWindow
                $deadline = (Get-Date).AddSeconds(90); $last = -1; $stable = 0
                while ((Get-Date) -lt $deadline -and $stable -lt 3) {
                    Start-Sleep -Seconds 1
                    $len = if (Test-Path -LiteralPath $dx) { (Get-Item -LiteralPath $dx).Length } else { -1 }
                    if ($len -gt 0 -and $len -eq $last) { $stable++ } else { $stable = 0 }
                    $last = $len
                }
                $results['dxdiag'] = if ($stable -ge 3) { 'OK' } elseif ($last -gt 0) { 'PARTIAL (still growing at 90s)' } else { 'NO OUTPUT' }
            } catch { $results['dxdiag'] = "ERROR $_" }

            try {
                $energyHtml = Join-Path $OutDir "energy-report.html"
                & powercfg.exe /energy /output $energyHtml /duration $EnergySec | Out-Null
                $results['energy'] = "OK (exit $LASTEXITCODE)"
            } catch { $results['energy'] = "ERROR $_" }

            try {
                $sleepHtml = Join-Path $OutDir "sleepstudy-report.html"
                & powercfg.exe /sleepstudy /output $sleepHtml | Out-Null
                $results['sleepstudy'] = "OK (exit $LASTEXITCODE)"
            } catch { $results['sleepstudy'] = "ERROR $_" }

            try {
                $battHtml = Join-Path $OutDir "battery-report.html"
                & powercfg.exe /batteryreport /output $battHtml | Out-Null
                $results['battery'] = "OK (exit $LASTEXITCODE)"
            } catch { $results['battery'] = "ERROR $_" }

            try {
                systeminfo.exe > (Join-Path $OutDir "systeminfo.txt")
                $bios = Get-CimInstance Win32_BIOS | Select-Object Manufacturer, SMBIOSBIOSVersion, ReleaseDate, SerialNumber
                $esrt = Get-ChildItem HKLM:\HARDWARE\UEFI\ESRT -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } |
                        Select-Object PSChildName, Type, Version, LowestSupportedVersion, LastAttemptVersion, LastAttemptStatus
                ($bios | Format-List | Out-String) + "`r`nESRT firmware table:`r`n" + ($esrt | Format-Table -AutoSize | Out-String -Width 300) |
                    Out-File (Join-Path $OutDir "bios_esrt.txt") -Encoding UTF8
                pnputil.exe /enum-drivers > (Join-Path $OutDir "pnputil_drivers.txt")
                Get-PnpDevice -Class Monitor,Display -ErrorAction SilentlyContinue | Select-Object Status, Class, FriendlyName, InstanceId |
                    Export-Csv (Join-Path $OutDir "pnp_monitor_display.csv") -NoTypeInformation
                Get-PnpDevice -FriendlyName '*WD*','*Dock*','*Thunderbolt*','*USB4*' -ErrorAction SilentlyContinue | Select-Object Status, Class, FriendlyName, InstanceId |
                    Export-Csv (Join-Path $OutDir "pnp_dock.csv") -NoTypeInformation
                $results['snapshots'] = 'OK'
            } catch { $results['snapshots'] = "ERROR $_" }

            return $results
        }

        $remoteOut = "C:\Temp\MTA_HardwareReports_$Timestamp"
        try {
            $null = Test-WSMan -ComputerName $TargetHost -ErrorAction Stop
            $remoteResult = Invoke-Command -ComputerName $TargetHost -ScriptBlock $remoteScript `
                                -ArgumentList $remoteOut, $EnergyDurationSec -ErrorAction Stop
            foreach ($k in $remoteResult.Keys) {
                $HardwareStatus.Add("Report/$k (remote): $($remoteResult[$k])")
            }
            $pull = Copy-AgentLogFolder -SourcePath (Get-TargetPath $remoteOut) -DestDir $reportDir -Label "RemoteReports"
            $HardwareStatus.Add("RemoteReports pull: $pull")
            if ($pull -like "ERROR*") { $Errors++ }
        } catch {
            Write-SKIP "Remote reports unavailable (WinRM): $_"
            $HardwareStatus.Add("Reports: SKIPPED (no WinRM - $_)")
        }
    } else {
        $r = Invoke-LocalReport "msinfo32" {
            $nfo = Join-Path $reportDir "msinfo32.nfo"
            $txt = Join-Path $reportDir "msinfo32.txt"
            $p1 = Start-Process -FilePath "$env:SystemRoot\System32\msinfo32.exe" -ArgumentList "/nfo `"$nfo`"" -Wait -PassThru -NoNewWindow
            $p2 = Start-Process -FilePath "$env:SystemRoot\System32\msinfo32.exe" -ArgumentList "/report `"$txt`"" -Wait -PassThru -NoNewWindow
            if (-not (Test-Path -LiteralPath $nfo) -and -not (Test-Path -LiteralPath $txt)) {
                throw "msinfo32 produced no output (exits $($p1.ExitCode)/$($p2.ExitCode))"
            }
        }
        $HardwareStatus.Add("msinfo32: $r")
        if ($r -like "ERROR*") { $Errors++ }

        $r = Invoke-LocalReport "dxdiag" {
            $dx = Join-Path $reportDir "dxdiag.txt"
            $p = Start-Process -FilePath "$env:SystemRoot\System32\dxdiag.exe" -ArgumentList "/whql:off /t `"$dx`"" -Wait -PassThru -NoNewWindow
            # dxdiag can exit before it finishes writing: wait for the file, then for its size to hold steady
            $deadline = (Get-Date).AddSeconds(90); $last = -1; $stable = 0
            while ((Get-Date) -lt $deadline -and $stable -lt 3) {
                Start-Sleep -Seconds 1
                $len = if (Test-Path -LiteralPath $dx) { (Get-Item -LiteralPath $dx).Length } else { -1 }
                if ($len -gt 0 -and $len -eq $last) { $stable++ } else { $stable = 0 }
                $last = $len
            }
            if (-not (Test-Path -LiteralPath $dx)) { throw "dxdiag produced no output (exit $($p.ExitCode))" }
            if ($stable -lt 3) { Write-SKIP "dxdiag.txt still growing after 90s - may be partial" }
        }
        $HardwareStatus.Add("dxdiag: $r")
        if ($r -like "ERROR*") { $Errors++ }

        $r = Invoke-LocalReport "powercfg /energy ($EnergyDurationSec sec)" {
            $energyHtml = Join-Path $reportDir "energy-report.html"
            & powercfg.exe /energy /output $energyHtml /duration $EnergyDurationSec | Out-Null
            if (-not (Test-Path -LiteralPath $energyHtml)) {
                throw "energy report missing (exit $LASTEXITCODE)"
            }
        }
        $HardwareStatus.Add("energy: $r")
        if ($r -like "ERROR*") { $Errors++ }

        $r = Invoke-LocalReport "powercfg /sleepstudy" {
            $sleepHtml = Join-Path $reportDir "sleepstudy-report.html"
            & powercfg.exe /sleepstudy /output $sleepHtml | Out-Null
            if (-not (Test-Path -LiteralPath $sleepHtml)) {
                $fallback = Join-Path $env:USERPROFILE "Desktop\sleepstudy-report.html"
                if (Test-Path -LiteralPath $fallback) {
                    Copy-Item -LiteralPath $fallback -Destination $sleepHtml -Force
                } else {
                    throw "sleepstudy report missing (exit $LASTEXITCODE)"
                }
            }
        }
        $HardwareStatus.Add("sleepstudy: $r")
        if ($r -like "ERROR*") { $Errors++ }

        $r = Invoke-LocalReport "powercfg /batteryreport" {
            $battHtml = Join-Path $reportDir "battery-report.html"
            & powercfg.exe /batteryreport /output $battHtml | Out-Null
            if (-not (Test-Path -LiteralPath $battHtml)) {
                throw "battery report missing (exit $LASTEXITCODE) - normal on desktops with no battery"
            }
        }
        if ($r -like "ERROR*" -and $r -match "battery report missing") {
            Write-SKIP "Battery report not available (typical on desktop)"
            $r = "SKIPPED (no battery / desktop)"
        } elseif ($r -like "ERROR*") {
            $Errors++
        }
        $HardwareStatus.Add("battery: $r")

        $r = Invoke-LocalReport "systeminfo" {
            systeminfo.exe > (Join-Path $reportDir "systeminfo.txt")
        }
        $HardwareStatus.Add("systeminfo: $r")

        $r = Invoke-LocalReport "BIOS + ESRT firmware table" {
            $bios = Get-CimInstance Win32_BIOS | Select-Object Manufacturer, SMBIOSBIOSVersion, ReleaseDate, SerialNumber
            $esrt = Get-ChildItem HKLM:\HARDWARE\UEFI\ESRT -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } |
                    Select-Object PSChildName, Type, Version, LowestSupportedVersion, LastAttemptVersion, LastAttemptStatus
            ($bios | Format-List | Out-String) + "`r`nESRT firmware table:`r`n" + ($esrt | Format-Table -AutoSize | Out-String -Width 300) |
                Out-File (Join-Path $reportDir "bios_esrt.txt") -Encoding UTF8
            Write-Status "    BIOS $($bios.SMBIOSBIOSVersion)"
        }
        $HardwareStatus.Add("bios_esrt: $r")

        $r = Invoke-LocalReport "pnputil /enum-drivers" {
            pnputil.exe /enum-drivers > (Join-Path $reportDir "pnputil_drivers.txt")
        }
        $HardwareStatus.Add("pnputil: $r")

        $r = Invoke-LocalReport "Monitor / display / dock inventory" {
            Get-PnpDevice -Class Monitor,Display -ErrorAction SilentlyContinue | Select-Object Status, Class, FriendlyName, InstanceId |
                Export-Csv (Join-Path $reportDir "pnp_monitor_display.csv") -NoTypeInformation
            Get-PnpDevice -FriendlyName '*WD*','*Dock*','*Thunderbolt*','*USB4*' -ErrorAction SilentlyContinue | Select-Object Status, Class, FriendlyName, InstanceId |
                Export-Csv (Join-Path $reportDir "pnp_dock.csv") -NoTypeInformation
        }
        $HardwareStatus.Add("pnp inventory: $r")
    }
} else {
    Write-SKIP "Hardware collection skipped (mode=$CollectionMode)"
}

# - Summary -
$ReportFile = Join-Path $SaveRoot "Collection_Summary.txt"
$lines = @()
$lines += "MTA Full Log Collection Summary"
$lines += "================================"
$lines += "Computer     : $TargetHost"
$lines += "Mode         : $CollectionMode ($timeHint)"
$lines += "Collected    : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
$lines += "Saved to     : $SaveRoot"
$lines += "Collector    : $env:USERNAME on $env:COMPUTERNAME"
$lines += "Filter       : $FilterChannel"
$lines += ""
$lines += ("Security log     : {0}" -f $(if ($IncludeSecurity) { 'included' } else { 'excluded' }))
$lines += ("Total channels   : {0}" -f @($AllChannels).Count)
$lines += ("Exported (OK)    : {0}" -f $Exported)
$lines += ("Removed (empty)  : {0}" -f $Removed)
$lines += ("Skipped (size)   : {0}" -f $Skipped)
$lines += ("Errors           : {0}" -f $Errors)
$lines += ("Defender support : {0}" -f $DefenderStatus)
$lines += ("Cortex logs      : {0}" -f $CortexStatus)
$lines += ("Cortex source    : {0}" -f $CortexSrc)
$lines += ("SentinelOne logs : {0}" -f $S1Status)
$lines += ("S1 source        : {0}" -f $S1LogSrc)
$lines += ("S1 LogCollector  : {0}" -f $S1CollectorStatus)
$lines += ""
$lines += "--- Hardware / SystemHealth ---"
if ($HardwareStatus.Count -eq 0) {
    $lines += "  (not collected)"
} else {
    foreach ($h in $HardwareStatus) { $lines += "  $h" }
}
$lines += ""
$lines += "--- Key Logs (by name) ---"
foreach ($k in $KeyCheck) {
    $lines += ("  {0,-13} {1,9} rec {2,10} KB  {3}" -f $k.Status, $k.Records, $k.KB, $k.Log)
}
$lines += ""
$lines += "--- Exported Event Logs ---"
foreach ($r in ($Results | Where-Object { $_.Status -eq "OK" } | Sort-Object SizeKB -Descending)) {
    $lines += ("  {0,-70}  {1,9} rec  {2,10} KB" -f $r.Channel, $r.Records, $r.SizeKB)
}
$lines += ""
$lines += "--- Errors ---"
foreach ($r in ($Results | Where-Object { $_.Status -like "ERROR*" })) {
    $lines += ("  [{0}]  {1}" -f $r.Status, $r.Channel)
}
$lines += ""
$lines += "--- Skipped / Removed ---"
foreach ($r in ($Results | Where-Object { $_.Status -notlike "OK" -and $_.Status -notlike "ERROR*" })) {
    $lines += ("  [{0,-35}]  {1}" -f $r.Status, $r.Channel)
}
# --- File inventory (long-path safe) ---
$AllFiles = @(Get-TreeFiles $SaveRoot)
$FilesCsv = Join-Path $SaveRoot "Files.csv"
$AllFiles | ForEach-Object {
    [PSCustomObject]@{ RelativePath = $_.Path.Substring($SaveRoot.Length).TrimStart('\'); KB = [math]::Round($_.Bytes / 1KB, 1) }
} | Export-Csv -LiteralPath $FilesCsv -NoTypeInformation

$FolderRollup = $AllFiles | ForEach-Object {
    $rel  = $_.Path.Substring($SaveRoot.Length).TrimStart('\')
    $segs = $rel -split '\\'
    $key  = if ($segs.Count -eq 1) { '(root)' } elseif ($segs[0] -eq 'Hardware' -and $segs.Count -gt 2) { "Hardware\$($segs[1])" } else { $segs[0] }
    [PSCustomObject]@{ Folder = $key; Bytes = $_.Bytes }
} | Group-Object Folder | ForEach-Object {
    [PSCustomObject]@{ Folder = $_.Name; Files = $_.Count; MB = [math]::Round((($_.Group | Measure-Object Bytes -Sum).Sum) / 1MB, 2) }
} | Sort-Object Folder

$lines += ""
$lines += "--- Folders ---"
foreach ($f in $FolderRollup) { $lines += ("  {0,-28} {1,6} files {2,10} MB" -f $f.Folder, $f.Files, $f.MB) }
$lines += ""
$lines += "Full per-file list: Files.csv"

# --- Zip (tar.exe handles long paths and >2 GB; .NET ZipFile fallback) ---
$ZipPath   = "$SaveRoot.zip"
$ZipStatus = "SKIPPED (-NoZip)"
$lines += ("Zip              : {0}" -f $(if ($NoZip) { 'skipped' } else { $ZipPath }))
$lines | Out-File -FilePath $ReportFile -Encoding UTF8

if (-not $NoZip) {
    Write-Status "Zipping to $ZipPath ..."
    $tar = Join-Path $env:SystemRoot "System32\tar.exe"
    try {
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
        if (Test-Path -LiteralPath $tar) {
            & $tar -a -c -f $ZipPath -C $SaveRoot . 2>$null
            $tarExit = $LASTEXITCODE
        } else {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::CreateFromDirectory($SaveRoot, $ZipPath)
            $tarExit = 0
        }
        if (-not (Test-Path -LiteralPath $ZipPath)) { throw "no zip produced (exit $tarExit)" }
        $zipMB = [math]::Round((Get-Item -LiteralPath $ZipPath).Length / 1MB, 1)
        $ZipStatus = if ($tarExit -eq 0) { "OK ($zipMB MB)" } else { "PARTIAL ($zipMB MB, tar exit $tarExit - a locked file was skipped)" }
        Write-OK "Zip: $ZipStatus"
    } catch {
        $ZipStatus = "ERROR ($_)"
        Write-ERR "Zip failed: $_ - copy the folder instead"
    }
}

$LastRunFile = Join-Path $Destination "last_run.txt"
try {
    $SaveRoot | Out-File -FilePath $LastRunFile -Encoding ASCII -Force
} catch {
    Write-SKIP "Could not write last_run.txt: $_"
}

# --- One-screen result (photo this) ---
Write-Host ""
Write-Status "=== Collection Complete: $TargetHost ($CollectionMode) ===" "White"
Write-Status ("Event logs  : {0} exported, {1} empty, {2} size-skipped, {3} errors" -f $Exported, $Removed, $Skipped, $Errors)
if ($DoSoftware) {
    Write-Status "Defender    : $DefenderStatus"
    Write-Status "Cortex      : $CortexStatus"
    Write-Status "SentinelOne : $S1Status"
    Write-Status "S1 collector: $S1CollectorStatus"
}
if ($KeyCheck.Count -gt 0) {
    $KeyCheck | Format-Table Status, Records, KB, Log -AutoSize | Out-String -Width 200 | Write-Host
}
if ($FolderRollup) {
    $FolderRollup | Format-Table Folder, Files, MB -AutoSize | Out-String -Width 200 | Write-Host
}
$memLine = $HardwareStatus | Where-Object { $_ -like 'MEMORY.DMP*' }
if ($memLine) { Write-Status $memLine }
Write-Status "Folder      : $SaveRoot"
Write-Status "Zip         : $ZipPath  [$ZipStatus]"
Write-Status "Details     : Collection_Summary.txt, Files.csv (every file + size)"
Write-Host ""

if (-not $IsRemote -and -not $Unattended) {
    Start-Process explorer.exe $SaveRoot
}
