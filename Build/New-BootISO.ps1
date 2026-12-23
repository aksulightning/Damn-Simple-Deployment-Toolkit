<#
.SYNOPSIS
Create a new ISO from a completed DSDT WinPE working tree.
#>
[CmdletBinding()]
param([string]$Work="$PSScriptRoot\..\out\WinPE",[string]$Destination="$PSScriptRoot\..\out\DSDT.iso",[switch]$BootEx)
. "$PSScriptRoot\ADK.ps1"
$kit=Get-DsKit
$Work=Get-DsFullPath $Work
$Destination=Get-DsFullPath $Destination
if ((Test-Path -LiteralPath $Destination) -or $Destination -notmatch '\.iso$' -or !(Test-Path "$Work\media\DSDT.MEDIA")) {
    throw 'Select a new ISO filename and a completed DSDT work tree.'
}
$options=@('/ISO',$Work,$Destination)
if ($BootEx) { $options+='/bootex' }
Invoke-DsKit $kit Media $options
if (!(Test-Path -LiteralPath $Destination -PathType Leaf)) { throw 'ISO was not created.' }
Get-FileHash -LiteralPath $Destination
