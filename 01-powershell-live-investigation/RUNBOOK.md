# Screenshot runbook: PowerShell live investigation

Paste one block at a time, top to bottom, into the **same elevated PowerShell window**. Each 📸 marks a screenshot I took for the [write-up](README.md); save yours as `fig-NN.png` if you want to document your own run.

**Before every 📸 block, type `cls` and press Enter, then paste the block.** That way the screen holds only the command you pasted and its output, so the command shows in the screenshot. The blocks keep PIDs and ports in variables, so you never have to retype a number. Stay in one PowerShell window from Step 0 to Shot 25, because closing it clears the variables.

---

## Step 0: prep (no screenshots)

1. Take a VM snapshot and name it `pre-lab`.
2. Copy the [`kit/`](kit/) folder to the VM, for example `C:\Lab-kit`.
3. Open **Windows PowerShell as Administrator** and maximise the window so no columns get cut off.

```powershell
$kit = 'C:\Lab-kit'            # where you copied setup.ps1 / bonus.ps1 / teardown.ps1
$lab = 'C:\LabInvestigation'
Set-ExecutionPolicy -Scope Process Bypass -Force
cd $kit
```

---

## Round 1: triage

### 📸 Shot 01: listeners before setup

```powershell
Get-NetTCPConnection -State Listen | Sort-Object LocalPort | Select-Object LocalAddress, LocalPort, State, OwningProcess
```

### Run setup (no screenshot)

```powershell
.\setup.ps1
```
Type `YES` when asked.

### 📸 Shot 02: listeners after setup

```powershell
Get-NetTCPConnection -State Listen | Sort-Object LocalPort | Select-Object LocalAddress, LocalPort, State, OwningProcess
```
On screen: a new row for port **4444**.

### 📸 Shot 03: process running from Temp

```powershell
Get-Process | Select-Object Path, Name, Id | Where-Object Path -Like "*temp*"
```

### 📸 Shot 04: port 4444 → process

```powershell
$p = (Get-NetTCPConnection -State Listen -LocalPort 4444).OwningProcess
"PID listening on 4444: $p"
Get-Process -Id $p | Select-Object Path, Name, Id
```

### 📸 Shot 05: parent and command line

```powershell
Get-CimInstance Win32_Process -Filter "ProcessId=$p" | Select-Object ProcessId, Name, ParentProcessId, CommandLine | Format-List
```

### 📸 Shot 06: Run / RunOnce keys

```powershell
foreach ($k in 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
               'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
               'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
               'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce') {
    "===== $k"
    Get-ItemProperty $k -ErrorAction SilentlyContinue | Select-Object * -ExcludeProperty PS* | Format-List
}
```
On screen: `Calcache` under HKCU Run.

### 📸 Shot 07: kill the process

```powershell
Get-Process -Id $p | Stop-Process
Get-Process calcache
```
On screen: the red "Cannot find a process" error. That's your proof.

### 📸 Shot 08: remove the Run value

```powershell
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Calcache'
Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Calcache'
```

### 📸 Shot 09: delete the file

```powershell
Remove-Item "$env:TEMP\calcache.exe"
"calcache.exe still exists? " + (Test-Path "$env:TEMP\calcache.exe")
```

---

## Round 2: differential analysis

### Collect the current state (no screenshot)

```powershell
cd $lab
Get-Service       | Select-Object -ExpandProperty Name     | Out-File services.txt
Get-ScheduledTask | Select-Object -ExpandProperty TaskName | Out-File scheduledtasks.txt
Get-LocalUser     | Select-Object -ExpandProperty Name     | Out-File localusers.txt
```

### 📸 Shot 10: services diff

```powershell
Compare-Object (Get-Content baseline\services.txt) (Get-Content services.txt)
```

### 📸 Shot 11: users diff

```powershell
Compare-Object (Get-Content baseline\localusers.txt) (Get-Content localusers.txt)
```

### 📸 Shot 12: scheduled tasks diff

```powershell
Compare-Object (Get-Content baseline\scheduledtasks.txt) (Get-Content scheduledtasks.txt)
```

### 📸 Shot 13: task XML

```powershell
Export-ScheduledTask -TaskName 'Microsoft eDynamics'
```
If the XML is too long for one screen, scroll so that `<Triggers>`, `<RunLevel>` and `<Actions>` are all visible. Blur your user SID before sharing.

### 📸 Shot 14: service detail

```powershell
Get-CimInstance Win32_Service -Filter "Name='Dynamics'" | Select-Object Name, State, StartMode, StartName, PathName | Format-List
```

### 📸 Shot 15: remove Dynamics

```powershell
Stop-Service -Name Dynamics -Force
Get-Process dynamics -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 1
Remove-Item C:\Windows\dynamics.exe
sc.exe delete dynamics
Unregister-ScheduledTask -TaskName 'Microsoft eDynamics' -Confirm:$false
Remove-LocalUser -Name dynamics
"Done."
```

### 📸 Shot 16: verify the host is clean

```powershell
Get-Service       | Select-Object -ExpandProperty Name     | Out-File services.txt
Get-ScheduledTask | Select-Object -ExpandProperty TaskName | Out-File scheduledtasks.txt
Get-LocalUser     | Select-Object -ExpandProperty Name     | Out-File localusers.txt
"--- services diff:";  Compare-Object (Get-Content baseline\services.txt)       (Get-Content services.txt)
"--- users diff:";     Compare-Object (Get-Content baseline\localusers.txt)     (Get-Content localusers.txt)
"--- tasks diff:";     Compare-Object (Get-Content baseline\scheduledtasks.txt) (Get-Content scheduledtasks.txt)
"--- listener on 4444: " + [bool](Get-NetTCPConnection -State Listen -LocalPort 4444 -ErrorAction SilentlyContinue)
```
On screen: three empty diffs and `False` for 4444.

---

## Round 3: bonus

### Save a listener baseline, then start part 1 (no screenshot)

```powershell
$fmt = { '{0}:{1} pid={2}' -f $_.LocalAddress, $_.LocalPort, $_.OwningProcess }
$before = Get-NetTCPConnection -State Listen | ForEach-Object $fmt
& "$kit\bonus.ps1" -Part 1
Start-Sleep 3
```

### 📸 Shot 17: listener diff

```powershell
$now = Get-NetTCPConnection -State Listen | ForEach-Object $fmt
Compare-Object $before $now
```

### 📸 Shot 18: port → PID

```powershell
$new   = (Compare-Object $before $now | Where-Object SideIndicator -eq '=>').InputObject | Select-Object -First 1
$bport = [int]($new -replace '^.*:(\d+) pid=.*$', '$1')
Get-NetTCPConnection -State Listen -LocalPort $bport | Select-Object LocalAddress, LocalPort, OwningProcess
$bpid  = (Get-NetTCPConnection -State Listen -LocalPort $bport).OwningProcess
```

### 📸 Shot 19: process and its parent

```powershell
$bproc = Get-CimInstance Win32_Process -Filter "ProcessId=$bpid"
$bproc | Select-Object ProcessId, Name, ParentProcessId
"--- parent:"
Get-CimInstance Win32_Process -Filter "ProcessId=$($bproc.ParentProcessId)" | Select-Object ProcessId, Name
```

### 📸 Shot 20: banner grab

```powershell
"Connecting to 127.0.0.1:$bport ..."
$c = [Net.Sockets.TcpClient]::new('127.0.0.1', $bport)
[IO.StreamReader]::new($c.GetStream()).ReadLine()
$c.Close()
```
(Have `nc.exe`? `nc 127.0.0.1 $bport` works too, then press Ctrl+C.)

### 📸 Shot 21: kill it

```powershell
Get-Process -Id $bpid | Stop-Process
Start-Sleep 1
"Still listening on ${bport}? " + [bool](Get-NetTCPConnection -State Listen -LocalPort $bport -ErrorAction SilentlyContinue)
```

### Start part 2 (no screenshot)

```powershell
& "$kit\bonus.ps1" -Part 2
Start-Sleep 3
```

### 📸 Shot 22: which PowerShell isn't mine?

```powershell
"My session PID: $PID"
Get-Process powershell | Sort-Object StartTime | Select-Object Id, StartTime
$bd2 = (Get-Process powershell | Where-Object Id -ne $PID | Sort-Object StartTime -Descending | Select-Object -First 1).Id
```

### 📸 Shot 23: its command line

```powershell
$cl = (Get-CimInstance Win32_Process -Filter "ProcessId=$bd2").CommandLine
$cl
```
On screen: `-nop -exec bypass -enc` followed by the Base64 blob.

### 📸 Shot 24: decode it

```powershell
$blob = ($cl.Trim() -split '\s+')[-1]
[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($blob))
```


### 📸 Shot 25: kill and confirm

```powershell
Stop-Process -Id $bd2
Start-Sleep 1
Get-Process powershell | Select-Object Id, StartTime
"My session PID: $PID"
```
On screen: only your own session is left.

---

## Finish

```powershell
& "$kit\teardown.ps1"
```
Then revert to the `pre-lab` snapshot if you want a fully clean VM.

