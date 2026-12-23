<#
.SYNOPSIS
After administrator review, verify the capture sidecar and import into the read-only deployment catalog.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$DriverGroup,
      [string]$Path="$PSScriptRoot\..\DeploymentShare",[string]$ExpectedHash='')
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
$file=Get-Item -LiteralPath $Source
if ($file.Name -match '\.partial\.' -or $file.Extension -ne '.wim') { throw 'Select a published capture.' }
$record=Read-DsJson "$Source.json"
if ($record.Name -ne $file.BaseName -or $record.ImageIndex -ne 1) { throw 'Capture sidecar mismatch.' }
if ($ExpectedHash -and $record.SHA256 -ne $ExpectedHash) { throw 'Capture checksum changed since review. Refresh and verify the publisher again.' }
$guard=[IO.File]::Open($file.FullName,'Open','Read','Read')
try {
    Assert-DsHash $file.FullName $record.SHA256
    & "$PSScriptRoot\Import-OperatingSystem.ps1" -Source $file.FullName -Path $Path -Id $record.Name -DriverGroup $DriverGroup -Indexes 1
} finally { $guard.Dispose() }
