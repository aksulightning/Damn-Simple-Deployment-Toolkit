<#
.SYNOPSIS
Validate a deployment root, templates and every registered hash and index.
#>
[CmdletBinding()]
param([string]$Path="$PSScriptRoot\..\DeploymentShare")
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
$config=Get-DsConfig $Path
foreach ($type in 'Client','Server') { $null=Get-DsTemplate $Path $type }
foreach ($item in $config.Images) {
    Assert-DsWim (Join-Path $Path $item.ImagePath) $item
    Write-Output "Verified $($item.Id)"
}
if (!$config.Images.Count) { Write-Warning 'No operating systems. Import licensed media before deployment.' }
Write-Output 'Configuration and registered files checked.'
