<#
.SYNOPSIS
Import one trusted, extracted INF package tree. WinPE uses Network or Storage.
.EXAMPLE
.\Import-Drivers.ps1 -Source D:\Dell -Manufacturer Dell -Model Latitude-5450 -OperatingSystem Windows11
#>
[CmdletBinding(DefaultParameterSetName='Windows')]
param([Parameter(Mandatory)][string]$Source,[string]$Path="$PSScriptRoot\..\DeploymentShare",
      [Parameter(Mandatory,ParameterSetName='Windows')][string]$Manufacturer,
      [Parameter(Mandatory,ParameterSetName='Windows')][string]$Model,
      [Parameter(Mandatory,ParameterSetName='Windows')][string]$OperatingSystem,
      [Parameter(Mandatory,ParameterSetName='PE')][ValidateSet('Network','Storage')][string]$WinPE)
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
$dir=Get-Item -LiteralPath $Source
if (!$dir.PSIsContainer -or !(Get-ChildItem -LiteralPath $Source -Filter *.inf -File -Recurse)) { throw 'Expected an extracted INF driver directory.' }
if ($WinPE) { $dest="$Path\Drivers\WinPE\$WinPE\$(ConvertTo-DsKey $dir.Name)" }
else {
    Assert-DsId $OperatingSystem
    if ($OperatingSystem -eq 'WinPE') { throw 'Use -WinPE Network or -WinPE Storage.' }
    $dest="$Path\Drivers\$OperatingSystem\$(ConvertTo-DsKey $Manufacturer)\$(ConvertTo-DsKey $Model)"
}
if (Test-Path -LiteralPath $dest) { throw "Destination already exists at $dest. Review and archive it first." }
$null=New-Item -ItemType Directory -Force -Path (Split-Path $dest)
Copy-Item -LiteralPath $dir.FullName -Destination $dest -Recurse
Write-Output "Imported to $dest"
