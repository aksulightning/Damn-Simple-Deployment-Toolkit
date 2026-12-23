<#
.SYNOPSIS
Open the DSDT administration GUI on a Windows technician PC.
.EXAMPLE
.\Manager\Start-DSDTManager.ps1 -Path '\\nas\DSDT' -ReadOnly
#>
#requires -Version 5.1
[CmdletBinding()]
param([string]$Path="$PSScriptRoot\..\DeploymentShare",[switch]$ReadOnly)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess -or
    [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA' -or
    (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {
    throw 'Start Manager in a 64-bit Windows PowerShell 5.1 STA console on full Windows.'
}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
foreach ($part in 'Store','Fields','Controls','Views','Actions','Shell') { . "$PSScriptRoot\$part.ps1" }
$session=@{ReadOnly=[bool]$ReadOnly; BootFile=[IO.Path]::GetFullPath("$PSScriptRoot\..\Boot\Bootstrap.local.json")}
Open-DmShare $session $Path
$ui=New-DmShell $session
try { [void]$ui.Form.ShowDialog() }
finally { $ui.Form.Dispose() }
