<#
.SYNOPSIS
Create a deployment folder without overwriting existing files or granting access.
.EXAMPLE
.\Initialize-DeploymentShare.ps1 -Path D:\DSDT
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference='Stop'
$source="$PSScriptRoot\..\DeploymentShare"
foreach ($folder in 'Config','Templates','OperatingSystems','Drivers\WinPE\Network','Drivers\WinPE\Storage','Logs','Captures') {
    [void][IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath("$Path\$folder"))
}
foreach ($pattern in 'Config\*.json','Templates\*.xml') {
    foreach ($file in Get-ChildItem "$source\$pattern" -File) {
        $dest=Join-Path $Path "$($file.Directory.Name)\$($file.Name)"
        if (!(Test-Path -LiteralPath $dest)) { Copy-Item -LiteralPath $file.FullName -Destination $dest }
    }
}
Write-Output "Initialized $Path. Configure NTFS and SMB access separately. See Docs/Operations.md."
