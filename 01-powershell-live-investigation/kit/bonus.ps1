#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Bonus round: harmless PowerShell "backdoors" to hunt.

.DESCRIPTION
    FOR A DISPOSABLE LAB VM ONLY. Both parts start a hidden powershell.exe with an
    encoded command (-nop -exec bypass -enc), like real attackers often do.
    Part 1: listens on a random high port on 127.0.0.1 and sends a one-line banner.
    Part 2: listens on nothing; it just loops and sleeps. Find it by start time and command line.
    No outbound traffic. teardown.ps1 removes both.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet(1, 2)][int]$Part
)

$ErrorActionPreference = 'Stop'
$Baseline = 'C:\LabInvestigation\baseline'
New-Item -ItemType Directory -Path $Baseline -Force | Out-Null

function Start-EncodedPowerShell([string]$Script) {
    $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Script))
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList "-nop -exec bypass -enc $b64" | Out-Null
}

$marker = 'LAB-REPRO-' + (Get-Random -Minimum 100000 -Maximum 999999)

if ($Part -eq 1) {
    # Fresh listener baseline right before the backdoor starts
    Get-NetTCPConnection -State Listen | Out-File (Join-Path $Baseline 'listeners-before-bonus.txt')
    $port = Get-Random -Minimum 20000 -Maximum 40000
    $script = @"
# $marker
`$l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
`$l.Start()
`$b = [Text.Encoding]::ASCII.GetBytes("LAB STAND-IN banner: $marker``r``n")
while (`$true) { `$c = `$l.AcceptTcpClient(); `$c.GetStream().Write(`$b, 0, `$b.Length); `$c.Close() }
"@
    Start-EncodedPowerShell $script
    Write-Host '[+] Bonus part 1 running. Which port is new, which PID owns it, and who is its parent?' -ForegroundColor Green
    Write-Host "    Your listener baseline is $Baseline\listeners-before-bonus.txt"
}
else {
    $script = "while (`$true) { `$flag = '$marker'; Start-Sleep -Seconds 10 }"
    Start-EncodedPowerShell $script
    Write-Host '[+] Bonus part 2 running. It has no port. Find it, then decode what it runs.' -ForegroundColor Green
}
