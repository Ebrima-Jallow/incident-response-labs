#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Plants HARMLESS stand-ins for a PowerShell live-investigation exercise.

.DESCRIPTION
    FOR A DISPOSABLE, SNAPSHOTTED WINDOWS 10/11 LAB VM ONLY.
    Nothing here is malware. Every stand-in only listens on 127.0.0.1 or sleeps,
    makes no outbound connections and changes nothing outside what it lists below.
    Run teardown.ps1 (or revert the VM snapshot) when you are done.

    What it plants:
      1. calcache.exe in %TEMP%, listening on 127.0.0.1:4444, started at logon by an HKCU Run value
      2. A "Dynamics" Windows service (C:\Windows\dynamics.exe)
      3. A scheduled task "Microsoft eDynamics" that runs dynamics.exe and starts the service
      4. A disabled local user "dynamics"
    Before planting, it saves a clean baseline of services, tasks, users and listeners
    to C:\LabInvestigation\baseline so you can practise differential analysis.
#>
[CmdletBinding()]
param(
    [switch]$Force   # skip the confirmation prompt and the domain-joined check
)

$ErrorActionPreference = 'Stop'
$LabRoot    = 'C:\LabInvestigation'
$Baseline   = Join-Path $LabRoot 'baseline'
$CalcPath   = Join-Path $env:TEMP 'calcache.exe'
$DynPath    = 'C:\Windows\dynamics.exe'
$RunKey     = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$TaskName   = 'Microsoft eDynamics'

# ---- Safety checks -------------------------------------------------------
if (-not $Force) {
    if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
        throw 'This machine is domain-joined. Use a standalone lab VM (or pass -Force if you are sure).'
    }
    Write-Host 'This script plants lab artefacts (a service, a scheduled task, a local user, a Run key).' -ForegroundColor Yellow
    Write-Host 'Only run it on a disposable VM you have snapshotted.' -ForegroundColor Yellow
    if ((Read-Host 'Type YES to continue') -ne 'YES') { Write-Host 'Aborted.'; return }
}

# ---- 1. Clean baseline ---------------------------------------------------
New-Item -ItemType Directory -Path $Baseline -Force | Out-Null
Get-Service       | Select-Object -ExpandProperty Name     | Out-File (Join-Path $Baseline 'services.txt')
Get-ScheduledTask | Select-Object -ExpandProperty TaskName | Out-File (Join-Path $Baseline 'scheduledtasks.txt')
Get-LocalUser     | Select-Object -ExpandProperty Name     | Out-File (Join-Path $Baseline 'localusers.txt')
Get-NetTCPConnection -State Listen | Out-File (Join-Path $Baseline 'listeners.txt')
Write-Host "[+] Baseline saved to $Baseline"

# ---- 2. Stand-in #1: calcache (Temp exe + 4444 listener + Run key) -------
$calcSrc = @'
using System;
using System.Net;
using System.Net.Sockets;
using System.Text;
public static class Program {
    public static void Main() {
        // LAB-REPRO harmless stand-in: loopback-only listener that sends one line and hangs up.
        var listener = new TcpListener(IPAddress.Loopback, 4444);
        listener.Start();
        var banner = Encoding.ASCII.GetBytes("LAB STAND-IN: calcache says hello\r\n");
        while (true) {
            using (var client = listener.AcceptTcpClient()) {
                client.GetStream().Write(banner, 0, banner.Length);
            }
        }
    }
}
'@
Add-Type -TypeDefinition $calcSrc -OutputAssembly $CalcPath -OutputType WindowsApplication
Set-ItemProperty -Path $RunKey -Name 'Calcache' -Value $CalcPath
Start-Process -FilePath $CalcPath
Write-Host '[+] Stand-in 1 planted'

# ---- 3. Stand-in #2: Dynamics (service + task + user) --------------------
$dynSrc = @'
using System;
using System.ServiceProcess;
using System.Threading;
public class DynamicsService : ServiceBase {
    public DynamicsService() { ServiceName = "Dynamics"; }
    protected override void OnStart(string[] args) { }
    protected override void OnStop() { }
    public static void Main() {
        // LAB-REPRO harmless stand-in: does nothing but stay alive.
        if (Environment.UserInteractive) { while (true) Thread.Sleep(10000); }
        else { ServiceBase.Run(new DynamicsService()); }
    }
}
'@
Add-Type -TypeDefinition $dynSrc -OutputAssembly $DynPath -OutputType WindowsApplication -ReferencedAssemblies 'System.ServiceProcess'

New-Service -Name 'Dynamics' -BinaryPathName $DynPath -DisplayName 'Dynamics' -StartupType Manual | Out-Null
Start-Service -Name 'Dynamics'

$actions = @(
    New-ScheduledTaskAction -Execute $DynPath
    New-ScheduledTaskAction -Execute 'C:\Windows\System32\sc.exe' -Argument 'start dynamics'
)
$trigger   = New-ScheduledTaskTrigger -Daily -At '1:00AM'
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $actions -Trigger $trigger -Principal $principal | Out-Null
Start-Process -FilePath $DynPath   # an interactive copy, so Get-Process shows "dynamics"

New-LocalUser -Name 'dynamics' -NoPassword -Description 'LAB-REPRO stand-in account' | Out-Null
Disable-LocalUser -Name 'dynamics'
Write-Host '[+] Stand-in 2 planted'

Write-Host ''
Write-Host 'Setup finished. Start investigating. Hint: compare against C:\LabInvestigation\baseline.' -ForegroundColor Green
Write-Host 'For the bonus round run .\bonus.ps1 -Part 1, then later .\bonus.ps1 -Part 2.'
