Collect-AllLogs-README.txt
Instructions and switches for Collect-AllLogs.cmd (v5, single-file .cmd/.ps1 hybrid)
Author: Marnin Somerman, DST - LACMTA ITS
Taken from the script's own help (.SYNOPSIS / .PARAMETER / .EXAMPLE).

WHAT IT DOES
------------
Collects Windows Event Logs, Cortex/SentinelOne agent logs, and/or Win11 and
hardware diagnostic artifacts from the local PC or a remote PC.
It replaces Run-Collect-AllLogs.bat + Collect-AllLogs.ps1 with one file.
It elevates itself and runs PowerShell with -ExecutionPolicy Bypass for this
process only; machine and user execution policy are not changed.

Three modes:
  Software  Event logs + Cortex + SentinelOne                   ~5-25+ min
  Hardware  Dumps/WER/SetupAPI/CBS/DISM/WU/Panther/Dell
            + reports (powercfg /energy takes ~60 s)            ~2-5+ min
  Both      Everything                                          ~10-45+ min

OUTPUT
------
  Folder : C:\Temp\Logs\<HOST>_<MODE>_<yyyyMMdd_HHmm>
  Zip    : C:\Temp\Logs\<HOST>_<MODE>_<yyyyMMdd_HHmm>.zip  (skip with -NoZip)
  Inside : Collection_Summary.txt  - what was collected, MISSING/EMPTY key logs
           Files.csv               - every file collected, with its size
Saved to local disk; no OneDrive needed. Change the root with -Destination.

HOW TO RUN
----------
1. Double-click Collect-AllLogs.cmd
   Accept UAC, pick Software / Hardware / Both from the menu.
   Explorer opens the output folder at the end.

2. Command prompt, short form:  Collect-AllLogs.cmd [PC] [mode] [/auto]
     Collect-AllLogs.cmd MTA278271              menu, remote host
     Collect-AllLogs.cmd Software               Software only, local
     Collect-AllLogs.cmd MTA278271 Hardware     Hardware, remote host
     Collect-AllLogs.cmd Both                   everything, local
     Collect-AllLogs.cmd Both /auto             no menu, no pause, no Explorer
     Collect-AllLogs.cmd /auto                  same, defaults to Both

3. Command prompt, named switches (any switch below passes through;
   quote values that contain spaces):
     Collect-AllLogs.cmd -CollectionMode Hardware -NoZip
     Collect-AllLogs.cmd MTA278271 Both -Destination "D:\My Logs" -IncludeSecurity

4. BeyondTrust Endpoint Automation (Jump Client, no session):
     Collect-AllLogs.cmd /auto      (or: Collect-AllLogs.cmd Software /auto)
   /auto is the same as -Unattended. It never raises a UAC prompt: the run must
   already be SYSTEM or elevated, otherwise it stops with exit code 5.

5. Renamed to Collect-AllLogs.ps1 and run directly from elevated PowerShell:
     .\Collect-AllLogs.ps1 -CollectionMode Software
     .\Collect-AllLogs.ps1 -ComputerName MTA278271 -CollectionMode Both

SWITCHES (with defaults)
------------------------
  -CollectionMode     Software | Hardware | Both.
                      Default: none - shows the menu with time estimates
                      (Both when -Unattended / /auto).
  -ComputerName       Target PC name or IP.  Default: this PC.
  -Destination        Root folder for output.  Default: C:\Temp\Logs
  -RemoveEmpty        Skip event channels with 0 events.  Default: $true
                      (turn off with: -RemoveEmpty $false)
  -MaxSizeMB          Skip event logs larger than this on disk (MB).
                      Default: 0 = no limit.
  -FilterChannel      Wildcard filter for event channels.  Default: *
  -MaxDumpMB          Per-file cap (MB) for dumps from Minidump and
                      LiveKernelReports.  Default: 1024
  -IncludeSecurity    Also export the Security log (large; only for sign-in
                      cases).  Default: off
  -NoZip              Don't create the .zip at the end.  Default: off (zip made)
  -Unattended         No prompts, no pause, no Explorer window; same as /auto.
                      Default: off
  -EnergyDurationSec  Seconds for powercfg /energy.  Default: 60

EXIT CODES
----------
  0  success
  1  error (bad arguments or elevation failed; see the messages on screen)
  5  /auto or -Unattended run without SYSTEM/admin rights (no UAC prompt)

NOTES
-----
- Requires PowerShell 5.1+ and admin rights (the .cmd elevates itself).
- Remote collection needs wevtutil /r: access to the target, and WinRM for
  the hardware reports.
- C:\Windows\MEMORY.DMP is never copied; only its size and date are recorded.
- The Security log is off by default because it is large.
- Long paths: folders are copied with robocopy and zipped with tar.exe.
