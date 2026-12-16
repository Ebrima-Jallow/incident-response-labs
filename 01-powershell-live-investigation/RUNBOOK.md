# Lab setup runbook: PowerShell live investigation

How to build the lab environment. The investigation itself is up to you; my walkthrough is in the [write-up](README.md).

## 1. Prepare the VM

1. Build a Windows 10 or 11 VM (VirtualBox, VMware or Hyper-V) that is **not** joined to a domain.
2. Take a snapshot and name it `pre-lab`.
3. Copy the [`kit/`](kit/) folder to the VM, for example `C:\Lab-kit`.
4. Optional: install `nc.exe` (Nmap's ncat works) for banner grabbing. `Test-NetConnection` works without it.

## 2. Open an elevated PowerShell window

Open **Windows PowerShell as Administrator**, then:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
cd C:\Lab-kit
```

## 3. Plant the implants

```powershell
.\setup.ps1
```

Type `YES` when asked. The script:

- saves a clean baseline of services, scheduled tasks, local users and listeners to `C:\LabInvestigation\baseline`
- plants the Temp-folder backdoor, its Run key, the service, the scheduled task and the local user

Microsoft Defender may flag a step. That is a detection working. If it blocks setup, note what it caught, then add an exclusion for the kit folder on the lab VM only.

## 4. Bonus round (optional)

Start each part when you are ready to hunt it:

```powershell
.\bonus.ps1 -Part 1   # hidden, encoded PowerShell listener on a random loopback port
.\bonus.ps1 -Part 2   # hidden, encoded PowerShell loop with no port
```

## 5. Tear down

```powershell
.\teardown.ps1                # removes everything, including C:\LabInvestigation
.\teardown.ps1 -KeepBaseline  # keeps your baseline and notes
```

Or revert to the `pre-lab` snapshot.
