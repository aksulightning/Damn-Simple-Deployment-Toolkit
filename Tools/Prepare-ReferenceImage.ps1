<#
.SYNOPSIS
Generalize a disposable reference installation with Sysprep and shut it down.
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference='Stop'
if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') { throw 'Run inside the reference Windows installation.' }
if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'Use an isolated workgroup reference image.' }
if (Test-Path "$env:SystemRoot\DSDT\State.json") { throw 'Resolve the pending deployment before preparing this reference.' }
$program="$env:SystemRoot\System32\Sysprep\Sysprep.exe"
if (!(Test-Path $program)) { throw 'Sysprep is unavailable.' }
Write-Warning 'This removes machine-specific identity and shuts Windows down for OOBE. Back up the reference, fully decrypt it, remove secrets and snapshots of sensitive data, then boot WinPE next. Do not boot Windows before capture.'
if (!$PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Generalize Windows and shut down')) { return }
if ((Read-Host "Type GENERALIZE $env:COMPUTERNAME to continue") -cne "GENERALIZE $env:COMPUTERNAME") { throw 'Cancelled.' }
$p=Start-Process -FilePath $program -ArgumentList '/generalize','/oobe','/shutdown' -PassThru -Wait
if ($p.ExitCode -ne 0) { throw "Sysprep failed ($($p.ExitCode)). Review System32\Sysprep\Panther." }
