<#
.SYNOPSIS
Import x64 indexes from a licensed ISO, WIM or supported ESD. Use -List first.
.EXAMPLE
.\Import-OperatingSystem.ps1 -Path D:\DSDT -Source D:\ISO\client.iso -Id Lab -DriverGroup Windows11 -Indexes 6
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source,[string]$Path="$PSScriptRoot\..\DeploymentShare",
      [string]$Id,[string]$DriverGroup,[int[]]$Indexes,[switch]$List)
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
$file=Get-Item -LiteralPath $Source
if (!$Id) { $Id=($file.BaseName -replace '[^a-z0-9_-]','-') }
if (!$DriverGroup) { $DriverGroup=$Id }
$mounted=$false
try {
    $image=$file.FullName
    if ($file.Extension -eq '.iso') {
        $disk=Get-DiskImage -ImagePath $image
        if (!$disk.Attached) {
            $disk=Mount-DiskImage -ImagePath $image -PassThru -Access ReadOnly
            $mounted=$true
        }
        $volume=$disk | Get-Volume
        $media=@('install.wim','install.esd' | ForEach-Object { "$($volume.DriveLetter):\sources\$_" } | Where-Object { Test-Path -LiteralPath $_ })
        if ($media.Count -ne 1) { throw 'Expected one install.wim or install.esd in ISO sources. Split or encrypted media are unsupported.' }
        $image=$media[0]
    } elseif ($file.Extension -notin '.wim','.esd') { throw 'Expected ISO, WIM or ESD.' }
    if ($List) { Get-WindowsImage -ImagePath $image | Select-Object ImageIndex,ImageName,ImageSize; return }
    $root=(Get-Item -LiteralPath $Path).FullName
    Add-DsImage -Path $root -Source $image -Id $Id -DriverGroup $DriverGroup -Indexes $Indexes
} finally { if ($mounted) { Dismount-DiskImage -ImagePath $file.FullName | Out-Null } }
