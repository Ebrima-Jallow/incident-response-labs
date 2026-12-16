#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Removes everything setup.ps1 and bonus.ps1 planted. Safe to run more than once.
#>
[CmdletBinding()]
param(
    [switch]$KeepBaseline   # keep C:\LabInvestigation (baseline files and your notes)
)

$ErrorActionPreference = 'SilentlyContinue'
$CalcPath = Join-Path $env:TEMP 'calcache.exe'
$DynPath  = 'C:\Windows\dynamics.exe'
$RunKey   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

# Bonus processes: hidden powershell.exe whose encoded command contains the LAB-REPRO marker
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ForEach-Object {
    if ($_.CommandLine -match '-enc(?:odedcommand)?\s+(\S+)') {
        try {
            $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
            if ($decoded -match 'LAB-REPRO') { Stop-Process -Id $_.ProcessId -Force; Write-Host "[-] Stopped bonus process $($_.ProcessId)" }
        } catch { }
    }
}

# Stand-in 1
Get-Process -Name 'calcache' | Stop-Process -Force
Remove-ItemProperty -Path $RunKey -Name 'Calcache'
Start-Sleep -Milliseconds 500
Remove-Item -Path $CalcPath -Force
Write-Host '[-] calcache removed'

# Stand-in 2
Unregister-ScheduledTask -TaskName 'Microsoft eDynamics' -Confirm:$false
Stop-Service -Name 'Dynamics' -Force
Get-Process -Name 'dynamics' | Stop-Process -Force
& sc.exe delete Dynamics | Out-Null
Start-Sleep -Milliseconds 500
Remove-Item -Path $DynPath -Force
Remove-LocalUser -Name 'dynamics'
Write-Host '[-] Dynamics removed'

if (-not $KeepBaseline) { Remove-Item -Path 'C:\LabInvestigation' -Recurse -Force; Write-Host '[-] C:\LabInvestigation removed' }

# Report anything left over
$left = @()
if (Test-Path $CalcPath) { $left += $CalcPath }
if (Test-Path $DynPath)  { $left += $DynPath }
if (Get-Service -Name 'Dynamics')                         { $left += 'service Dynamics' }
if (Get-ScheduledTask -TaskName 'Microsoft eDynamics')     { $left += 'task Microsoft eDynamics' }
if (Get-LocalUser -Name 'dynamics')                       { $left += 'user dynamics' }
if ((Get-ItemProperty -Path $RunKey).Calcache)            { $left += 'Run value Calcache' }
if ($left) { Write-Warning "Still present: $($left -join ', '). Reboot and run teardown again, or revert the snapshot." }
else { Write-Host 'Teardown complete. The VM is back to its pre-lab state.' -ForegroundColor Green }
