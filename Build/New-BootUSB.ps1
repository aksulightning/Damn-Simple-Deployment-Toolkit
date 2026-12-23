<#
.SYNOPSIS
Create boot media on one explicitly confirmed single-partition USB disk. Formatting deletes data.
#>
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][ValidatePattern('^[A-Za-z]$')][string]$DriveLetter,
      [string]$Work="$PSScriptRoot\..\out\WinPE",[switch]$BootEx)
. "$PSScriptRoot\ADK.ps1"
$kit=Get-DsKit
$Work=Get-DsFullPath $Work
if (!(Test-Path "$Work\media\DSDT.MEDIA")) { throw 'Build DSDT WinPE first.' }
function Get-DsUSBIdentity {
    $p=Get-Partition -DriveLetter $DriveLetter
    $d=Get-Disk -Number $p.DiskNumber
    $all=@(Get-Disk | Where-Object { $_.UniqueId -eq $d.UniqueId })
    if ($d.BusType -ne 'USB' -or !$d.UniqueId -or $all.Count -ne 1 -or $d.IsBoot -or $d.IsSystem -or
        $d.IsReadOnly -or $d.IsOffline -or $d.NumberOfPartitions -ne 1) { throw 'Expected an unambiguous single-partition USB data disk.' }
    foreach ($source in $Work,$root,$kit.Media,$env:TEMP,$env:SystemRoot) {
        if ($source -notmatch '^[A-Za-z]:\\' -or (Get-Partition -DriveLetter $source[0]).DiskNumber -eq $d.Number) {
            throw 'Cannot exclude the source or operating system disk.'
        }
    }
    "$DriveLetter`: disk $($d.Number) $($d.FriendlyName) $($d.SerialNumber) $($d.UniqueId) $($d.Size) bytes partition $($p.PartitionNumber) $($p.Size) bytes"
}
$before=Get-DsUSBIdentity
if (!$PSCmdlet.ShouldProcess($before,'Format USB and create DSDT boot media')) { return }
Write-Warning "ALL DATA on this USB will be erased. $before"
if ((Read-Host "Type FORMAT $DriveLetter to proceed") -cne "FORMAT $DriveLetter") { throw 'Cancelled.' }
$options=@('/UFD',$Work,"$DriveLetter`:")
if ($BootEx) { $options+='/bootex' }
if ((Get-DsUSBIdentity) -cne $before) { throw 'USB identity changed. Aborting.' }
Invoke-DsKit $kit Media $options
if (!(Test-Path "$DriveLetter`:\DSDT.MEDIA")) { throw 'USB media marker missing. Check the drive.' }
