# Reproduction kit: PowerShell live investigation

Hunt down three planted "backdoors" on a Windows VM using nothing but built-in PowerShell: process and network triage, registry persistence, differential analysis against a baseline, scheduled-task analysis, process ancestry and decoding an encoded PowerShell command.

> **Disposable VM only.** These scripts create a service, a scheduled task, a local user, a Run key and files in `%TEMP%` and `C:\Windows`. Nothing here is malware: every stand-in only listens on `127.0.0.1` or sleeps, and nothing makes outbound connections. Take a snapshot first and run `teardown.ps1` (or revert) when you finish.

Write-up of my own run: **[../README.md](../README.md)**. Step-by-step commands with screenshots: **[../RUNBOOK.md](../RUNBOOK.md)**.

## What you need

- A Windows 10 or 11 VM (VirtualBox, VMware, Hyper-V), not domain-joined, with a snapshot
- Windows PowerShell 5.1 (built in), run as Administrator
- Optional: `nc.exe` (Nmap's ncat works) for the banner step. Without it, use `Test-NetConnection 127.0.0.1 -Port <port>`
- Microsoft Defender may flag a step. That is a detection working. If it blocks setup, note what it caught, then add an exclusion for the lab files on the VM only

## Files

| File | What it does |
| --- | --- |
| `setup.ps1` | Saves a clean baseline to `C:\LabInvestigation\baseline`, then plants stand-ins 1 and 2 |
| `bonus.ps1 -Part 1` | Starts a hidden, encoded PowerShell listener on a random loopback port |
| `bonus.ps1 -Part 2` | Starts a hidden, encoded PowerShell loop with no port |
| `teardown.ps1` | Removes everything and reports anything left over |

## Run it

```powershell
# In an elevated PowerShell window on the VM
Set-ExecutionPolicy -Scope Process Bypass
cd <folder you copied the kit to>
.\setup.ps1
```

Then investigate without peeking at the scripts. Hints and the commands I used are below.

## The hunt

### Round 1: triage

- Which listening port wasn't in the baseline? `Get-NetTCPConnection -State Listen`
- Which processes run from a temp folder? `Get-Process | Select-Object Path, Name, Id | Where-Object Path -Like "*temp*"`
- Map the port's `OwningProcess` to a process with `Get-Process -Id <PID>`
- What starts it at logon? Check the four Run/RunOnce keys under HKLM and HKCU with `Get-ItemProperty`

### Round 2: differential analysis

```powershell
cd C:\LabInvestigation
Get-Service       | Select-Object -ExpandProperty Name     | Out-File services.txt
Get-ScheduledTask | Select-Object -ExpandProperty TaskName | Out-File scheduledtasks.txt
Get-LocalUser     | Select-Object -ExpandProperty Name     | Out-File localusers.txt
Compare-Object (Get-Content baseline\services.txt) (Get-Content services.txt)
# repeat for scheduledtasks.txt and localusers.txt
```

Then read the suspicious task with `Export-ScheduledTask -TaskName "<name>"` and look at its `<Actions>`.

### Round 3: bonus

Run `.\bonus.ps1 -Part 1`, then:

- Diff the listeners against `baseline\listeners-before-bonus.txt` with `Compare-Object`
- Find the owning PID and its parent: `Get-CimInstance Win32_Process -Filter "ProcessId=<PID>" | Select-Object ProcessId, Name, ParentProcessId`
- Connect to the port and read the banner, then stop the process

Run `.\bonus.ps1 -Part 2`, then:

- There's no port this time. List PowerShell processes that aren't yours: `Get-Process powershell | Where-Object Id -ne $PID | Select-Object Id, StartTime`
- Pull its full command line from `Win32_Process` with `Select-Object -ExpandProperty CommandLine`
- Decode the `-enc` blob: `[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String("<blob>"))`

<details>
<summary>Spoiler: what you should find</summary>

- `calcache.exe` in `%TEMP%`, listening on `127.0.0.1:4444`, started by HKCU Run value `Calcache`
- Service `Dynamics`, scheduled task `Microsoft eDynamics` (runs `C:\Windows\dynamics.exe` and `sc.exe start dynamics`), disabled local user `dynamics`
- Bonus 1: `powershell.exe` on a random high port, parent is the PowerShell window that ran `bonus.ps1`
- Bonus 2: `powershell.exe -nop -exec bypass -enc ...` that decodes to a sleep loop holding a `LAB-REPRO-######` marker

</details>

## Clean up

```powershell
.\teardown.ps1              # removes everything, including C:\LabInvestigation
.\teardown.ps1 -KeepBaseline  # keeps your baseline and notes
```

## MITRE ATT&CK techniques simulated

| Technique | ID |
| --- | --- |
| Registry Run Keys | T1547.001 |
| Scheduled Task | T1053.005 |
| Windows Service | T1543.003 |
| Local Account | T1136.001 |
| Masquerade Task or Service | T1036.004 |
| Match Legitimate Name or Location | T1036.005 |
| PowerShell | T1059.001 |
| Command Obfuscation | T1027.010 |

## Differences from my write-up

The training VM in my write-up wrapped the Dynamics service in NSSM (`C:\Tools\nssm.exe`). This kit registers `dynamics.exe` as the service binary directly, so no third-party tool is needed. Everything else matches.

## Credit

Inspired by a live-investigation exercise from my incident-handling training. The scripts and stand-ins here are my own and contain no course material.
