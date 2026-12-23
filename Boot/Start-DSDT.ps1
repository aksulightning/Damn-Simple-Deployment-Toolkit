<#
.SYNOPSIS
Start DSDT in amd64 WinPE, or explore the UI safely with -Simulation.
.EXAMPLE
.\Start-DSDT.ps1 -Simulation -Console
#>
[CmdletBinding()]
param([switch]$Simulation,[switch]$Console,[switch]$DryRun,[switch]$NonInteractive)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
if ($NonInteractive -and !$Simulation) { throw '-NonInteractive is only allowed in simulation.' }
if (!$Simulation) { Assert-DsPE }
Initialize-DsUI -Console:($Console -or $NonInteractive)
Start-DsMenu -Simulation:$Simulation -DryRun:$DryRun -NonInteractive:$NonInteractive
