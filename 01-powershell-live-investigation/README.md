# Hunting three backdoors on a live Windows host with nothing but PowerShell

![Windows](https://img.shields.io/badge/platform-Windows%2010-0078D6) ![PowerShell](https://img.shields.io/badge/tooling-PowerShell%205.1-5391FE) ![Focus](https://img.shields.io/badge/focus-live%20response-critical)

**Skills shown:** live-response triage · network-to-process pivoting · persistence hunting (Run keys, services, scheduled tasks, local accounts) · baseline differential analysis · process ancestry · decoding encoded PowerShell · containment, eradication and verification · ATT&CK mapping · detection engineering

**Reproduce it yourself:** [`kit/`](kit/) plants harmless stand-ins for every implant below, and [`RUNBOOK.md`](RUNBOOK.md) shows how to set the lab up.

---

## Summary

I investigated a Windows 10 lab host that had been seeded with malware, using only built-in PowerShell. A backdoor was listening on TCP 4444 from the user's Temp folder and persisting through a Run key. Differential analysis against a known-good baseline then exposed a second implant: a rogue service, a disguised scheduled task and a new local account. I contained and removed both and verified the host was clean. In a bonus round I tracked down two PowerShell backdoors with no file on disk, using parent process, start time and a Base64-encoded command line.

## Lab setup

| | |
| --- | --- |
| Host | Windows 10 VM (build 19041), PowerShell 5.1 as Administrator |
| Tools | Built-in cmdlets only: `Get-Process`, `Get-NetTCPConnection`, `Get-ItemProperty`, `Compare-Object`, `Export-ScheduledTask`, `Get-CimInstance` |
| Scenario | Based on a training lab from my SANS SEC504 studies, then rebuilt with my own harmless kit (in this folder) |
| Evidence | Baseline lists of services, scheduled tasks, local users and listeners captured before compromise |

> The screenshots come from two runs of the same scenario: the original training VM and my rebuild with the kit. That is why PIDs differ between some figures. Usernames, IPs and the user SID are blurred.

## Why PowerShell for live response

On a real incident you often can't install tools on the box first. PowerShell is already there, it returns objects instead of text, and every finding can be piped straight into the next question. Task Manager tells you a process exists; PowerShell lets you ask where it runs from, what port it owns and what launches it, in one pipeline.

## Round 1: the loud backdoor

**1. Something new is listening.** I captured listening sockets before and after the compromise. One new line stood out: `0.0.0.0:4444`. Binding to every interface on a port with no Windows role is a red flag, and 4444 is the default for Metasploit payloads.

![Listening ports before: nothing on 4444](screenshots/fig-01-listeners-before.png)
![Listening ports after: new 0.0.0.0:4444 row highlighted](screenshots/fig-02-listeners-after.png)

**2. A process running from Temp.** Legitimate software rarely runs from a user's Temp folder, so I filtered every process by path:

```powershell
Get-Process | Select-Object Path, Name, Id | Where-Object Path -Like "*temp*"
```

One hit: `calcache.exe` in `AppData\Local\Temp`.

![calcache.exe running from Temp](screenshots/fig-03-temp-process.png)

**3. Tying the port to the process.** The PID that owned port 4444 was the same `calcache.exe`. Two independent indicators pointing at one binary moved it from "odd" to "malicious".

```powershell
$p = (Get-NetTCPConnection -State Listen -LocalPort 4444).OwningProcess
Get-Process -Id $p | Select-Object Path, Name, Id
```

![Port 4444 resolves to calcache.exe](screenshots/fig-04-port-to-process.png)

Its parent was not Explorer, as you'd expect for something a user launched, but a background `powershell.exe` that was still running after I killed calcache. On a real case, that parent is the next thing to investigate.

![Parent PID and command line](screenshots/fig-05-parent-cmdline.png)

**4. How does it survive a reboot?** I checked the four Run and RunOnce keys in HKLM and HKCU. HKLM Run held only the expected SecurityHealth and VMware Tools entries. HKCU Run had a value named `Calcache` that launched the Temp binary at every logon.

![HKCU Run value Calcache](screenshots/fig-06-run-keys.png)

**5. Contain and remove.** I killed the process, deleted the Run value and deleted the binary, and confirmed each step with a check that came back empty.

| Process gone | Run value gone | File gone |
| --- | --- | --- |
| ![](screenshots/fig-07-process-killed.png) | ![](screenshots/fig-08-run-value-removed.png) | ![](screenshots/fig-09-file-deleted.png) |

## Round 2: the quiet implant

**6. Differential analysis.** Hunting by intuition only finds what you think to look for. So I exported the current services, scheduled tasks and local users and compared each list with the clean baseline:

```powershell
Compare-Object (Get-Content baseline\services.txt) (Get-Content services.txt)
```

Three new entries came back: a service named `Dynamics`, a local user named `dynamics`, and a scheduled task named `Microsoft eDynamics`.

![Services diff](screenshots/fig-10-services-diff.png)
![Users diff](screenshots/fig-11-users-diff.png)
![Scheduled tasks diff](screenshots/fig-12-tasks-diff.png)

**7. Reading the scheduled task.** Exporting the task to XML showed what it really does: it runs daily with the highest privileges available, launches `C:\Windows\dynamics.exe` and starts the Dynamics service with `sc.exe`. The "Microsoft" prefix is camouflage, meant to blend in with the hundreds of genuine Microsoft tasks.

![Task XML with trigger, run level and actions highlighted](screenshots/fig-13-task-xml.png)

The service had its own surprise. Its binary path was `C:\Tools\nssm.exe`, not `dynamics.exe`. NSSM is a legitimate tool that wraps any program as a Windows service, so a glance at the service list shows a harmless-looking utility rather than the payload. The program it really runs sits under the service's `Parameters` registry key.

![Service binary path is the NSSM wrapper](screenshots/fig-14-service.png)

**8. Remove Dynamics.** I stopped the service and process, deleted `dynamics.exe`, deleted the service, unregistered the task and removed the account. Re-running the comparisons showed no differences from baseline and nothing on 4444.

![Cleanup](screenshots/fig-15-cleanup.png)

## Round 3: PowerShell backdoors with no file on disk

This time the backdoor was a PowerShell process, so there was no odd exe path to filter for.

**9. Diff the listeners.** I saved the listening sockets before and after the backdoor started and compared them. Exactly one line differed: a new listener on `127.0.0.1:29004`.

![Listener diff](screenshots/fig-17-listener-diff.png)

**10. Port to process to parent.** The port's owning PID (8544) was `powershell.exe`. `Get-Process` can't show the parent, so I asked WMI/CIM, which can. The parent (PID 4036) was another `powershell.exe`: the console session that launched it. Knowing the parent tells you what spawned the backdoor, which is where you look next on a real case.

```powershell
Get-CimInstance Win32_Process -Filter "ProcessId=$bpid" | Select-Object ProcessId, Name, ParentProcessId
```

![Port to PID](screenshots/fig-18-port-to-pid.png)
![Backdoor and its parent](screenshots/fig-19-parent.png)

**11. Talk to it, then kill it.** Connecting to the port returned a banner, which confirmed this was the backdoor and not a legitimate service. I stopped the process and the port closed.

![Banner grab](screenshots/fig-20-banner.png)
![Process killed, port closed](screenshots/fig-21-killed.png)

**12. It comes back, quieter.** A new PowerShell process started that listened on nothing. With no network clue, I listed every PowerShell process with its start time and excluded my own session (`$PID`). The one that started after mine was the backdoor.

```powershell
Get-Process powershell | Where-Object Id -ne $PID | Select-Object Id, StartTime
```

![Which PowerShell isn't mine?](screenshots/fig-22-which-powershell.png)

**13. Read its command line.** It was `powershell.exe -nop -exec bypass -enc <Base64>`: no profile, execution policy bypassed, and the script hidden as Base64. `-enc` takes UTF-16LE text, so I decoded it the same way:

```powershell
[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($blob))
```

The decoded script was an endless loop that set a variable and slept for 10 seconds. Harmless here, but the same shape as a real beacon waiting for orders. I stopped it and confirmed only my session remained.

![Encoded command line](screenshots/fig-23-cmdline.png)
![Decoded script](screenshots/fig-24-decoded.png)
![Only my session left](screenshots/fig-25-clean.png)

## Timeline

| Step | Event |
| --- | --- |
| T+0 | Baseline listener check: no port 4444 |
| T+1 | Implants planted |
| T+2 | New listener `0.0.0.0:4444` observed |
| T+3 | `calcache.exe` found in Temp and tied to port 4444 |
| T+4 | HKCU Run persistence found |
| T+5 | calcache contained and removed |
| T+6 | Baseline diff finds the Dynamics service, user and task |
| T+7 | Task XML and service config reviewed; Dynamics removed |
| T+8 | Host re-checked against baseline: clean |
| T+9 | Bonus: PowerShell listener on 29004 found via listener diff, traced to parent, killed |
| T+10 | Bonus: portless encoded PowerShell found by start time, decoded, killed |

## Indicators of compromise

| Type | Indicator | Notes |
| --- | --- | --- |
| File | `%LOCALAPPDATA%\Temp\calcache.exe` | Backdoor binary |
| Network | TCP `0.0.0.0:4444` listener | Owned by calcache.exe |
| Registry | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` → `Calcache` | Logon persistence |
| File | `C:\Windows\dynamics.exe` | Second implant |
| Service | `Dynamics` | Binary path `C:\Tools\nssm.exe` (service wrapper) |
| Scheduled task | `\Microsoft eDynamics` | Daily trigger, HighestAvailable, runs dynamics.exe and `sc.exe start dynamics` |
| Account | Local user `dynamics` | Backdoor account |
| Network | TCP `127.0.0.1:29004` listener | Owned by powershell.exe (bonus) |
| Process | `powershell.exe -nop -exec bypass -enc …` | Encoded, fileless loop (bonus) |

## MITRE ATT&CK mapping

| Technique | ID | Evidence |
| --- | --- | --- |
| Boot or Logon Autostart: Registry Run Keys | T1547.001 | HKCU Run value `Calcache` |
| Scheduled Task | T1053.005 | `\Microsoft eDynamics` |
| Create or Modify System Process: Windows Service | T1543.003 | `Dynamics` service |
| Create Account: Local Account | T1136.001 | Local user `dynamics` |
| Masquerading: Masquerade Task or Service | T1036.004 | Task named to look like Microsoft's |
| Masquerading: Match Legitimate Name or Location | T1036.005 | `dynamics.exe` in `C:\Windows` |
| Non-Standard Port | T1571 | Listeners on 4444 and 29004 *(my inference; no traffic was observed)* |
| Command and Scripting Interpreter: PowerShell | T1059.001 | Bonus backdoors ran as powershell.exe |
| Obfuscated Files or Information: Command Obfuscation | T1027.010 | Script passed as Base64 with `-enc` |

## Detection ideas

What I would alert on so this is caught without a manual hunt:

- **Security 4698** (scheduled task created) and **System 7045** (service installed), especially when the binary sits in `C:\Windows` root, a user-writable path, or behind a wrapper like NSSM
- **Security 4720** (local account created) outside a change window
- **Sysmon 13** (registry value set) on any `\CurrentVersion\Run` or `RunOnce` key pointing into Temp or AppData
- **Sysmon 1** for any process image under `\AppData\Local\Temp`, and **Sysmon 3** or **firewall 5156** for a listener on 4444
- **PowerShell 4104** (Script Block Logging), which records the decoded script even when it arrives as `-enc`, plus alerts on command lines containing `-enc`, `-EncodedCommand` or `-exec bypass` (**Security 4688** with command-line auditing, or Sysmon 1)

Hunting query for Microsoft Defender for Endpoint *(KQL, untested; adjust to your schema)*:

```kql
DeviceRegistryEvents
| where RegistryKey has @"\CurrentVersion\Run"
| where RegistryValueData has_any (@"\AppData\Local\Temp\", @"\Windows\Temp\")
| project Timestamp, DeviceName, RegistryKey, RegistryValueName, RegistryValueData, InitiatingProcessFileName
```

A one-liner triage check I now keep handy:

```powershell
Get-NetTCPConnection -State Listen | ForEach-Object {
  $p = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
  [pscustomobject]@{ Port = $_.LocalPort; Address = $_.LocalAddress; PID = $_.OwningProcess; Name = $p.Name; Path = $p.Path }
} | Sort-Object Port
```

## Lessons learned

- **Start with what talks to the network.** The 4444 listener was the fastest route to the first implant.
- **Pivot across data sources.** Port, path and Run key each looked suspicious alone; together they were conclusive.
- **Baselines win.** The second implant hid behind a Microsoft-looking name, and I would likely have scrolled past it. `Compare-Object` found it in seconds, and the same trick works on listener output.
- **No port and no odd path? Look at ancestry, start time and command line.** `Get-Process` won't show those; `Win32_Process` will.
- **Encoded doesn't mean hidden.** One line of PowerShell turns `-enc` Base64 back into readable script.
- **Collect before you clean.** Next time I'll save hashes (`Get-FileHash`), the task XML, the service config and full command lines to a case folder before deleting anything.
- **Verify after you clean.** Re-running the same checks is the proof that remediation worked.
- In a real incident, removal waits for the incident lead's decision; in a lab I could act straight away.

## Reproduce this lab

The [`kit/`](kit/) folder plants harmless stand-ins for every implant above. They only listen on `127.0.0.1` or sleep, and they make no outbound connections.

1. Build a Windows 10 or 11 VM that isn't joined to a domain, and take a snapshot.
2. Copy this folder to the VM and open Windows PowerShell as Administrator.
3. Run `.\kit\setup.ps1`. It saves a clean baseline, then plants the Temp backdoor, the Run key, the service, the scheduled task and the local user.
4. Hunt using the commands above, ideally without reading the scripts first.
5. Run `.\kit\bonus.ps1 -Part 1`, then later `.\kit\bonus.ps1 -Part 2`, for the PowerShell backdoors.
6. Run `.\kit\teardown.ps1`, or revert the snapshot.

Full details and safety notes: [`kit/README.md`](kit/README.md). Setup steps: [`RUNBOOK.md`](RUNBOOK.md).
