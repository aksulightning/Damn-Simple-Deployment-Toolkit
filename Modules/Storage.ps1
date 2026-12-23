function Get-DsProtectedDisks {
    Assert-DsPE
    Invoke-DsNative wpeutil.exe @('UpdateBootInfo')
    $key=Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Control'
    $source=[string]$key.GetValue('PEBootRamdiskSourceDrive','')
    $mode=[string]$key.GetValue('PEBootType','')
    $known=$mode -in 'Remote','Ramdisk:OpticalDrive' -or !!$key.GetValue('PEBootServerName','')
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -eq 'Network' -or $drive.Name -eq "$env:SystemDrive\") { continue }
        $fromBoot=$source -and $source.Substring(0,1) -eq $drive.Name.Substring(0,1)
        if ($fromBoot -or ($drive.IsReady -and [IO.File]::Exists("$($drive.Name)DSDT.MEDIA"))) {
            if ($drive.DriveType -ne 'CDRom') {
                $part=@(Get-Partition -DriveLetter $drive.Name[0] -ErrorAction Stop)
                if ($part.Count -ne 1) { throw 'Cannot map boot media to a single physical disk.' }
                $part[0].DiskNumber
            }
            $known=$true
        }
    }
    if (!$known) { throw "Cannot identify boot source ($mode). Boot from a DSDT ISO or marked USB." }
}

function Get-DsDisks {
    $excluded=@(Get-DsProtectedDisks)
    $inventory=@(Get-CimInstance Win32_DiskDrive)
    $partitions=@(Get-Partition)
    foreach ($d in Get-Disk) {
        $device=@($inventory | Where-Object { $_.Index -eq $d.Number })
        if ($device.Count -ne 1) { continue }
        $parts=@($partitions | Where-Object { $_.DiskNumber -eq $d.Number } | Sort-Object Offset | ForEach-Object {
            '#{0} {1} {2} {3} MiB at {4}' -f $_.PartitionNumber,$_.DriveLetter,$_.Type,[math]::Round($_.Size/1MB),$_.Offset
        })
        $serial=([string]$d.SerialNumber).Trim()
        $uid=([string]$d.UniqueId).Trim()
        if (!$uid) { $uid=$serial }
        [pscustomobject]@{
            Number=$d.Number; Model=$d.FriendlyName; Size=$d.Size; Serial=$serial; Identity=$uid
            Bus=[string]$d.BusType; Path=$d.Path; Partitions=($parts -join ', ')
            Protected=($d.Number -in $excluded -or $d.IsBoot -or $d.IsSystem -or $d.IsOffline -or
                $d.IsReadOnly -or $device[0].MediaType -match 'removable' -or
                $device[0].PNPDeviceID -match '^USB' -or $d.HealthStatus -ne 'Healthy')
        }
    }
}

function Format-DsDisk($Disk) {
    "Disk $($Disk.Number) | $($Disk.Model) | $([math]::Round($Disk.Size/1GB,1)) GiB | Serial $($Disk.Serial) | ID $($Disk.Identity) | $($Disk.Partitions)"
}

function Test-DsTarget($Disk,$All,[uint64]$Required) {
    if (!$Disk -or $Disk.Protected -or $Disk.Bus -notin 'NVMe','SATA','SAS','SCSI','ATA','RAID','Virtual','File Backed Virtual' -or
        $Disk.Size -lt $Required -or !$Disk.Identity -or $Disk.Identity -match '^(0+|unknown|none)$') { return $false }
    $same=@($All | Where-Object { $_.Identity -eq $Disk.Identity })
    if ($same.Count -ne 1) { return $false }
    foreach ($field in 'Number','Serial','Model','Bus','Path','Size','Partitions','Protected') {
        if ($same[0].$field -ne $Disk.$field) { return $false }
    }
    return $true
}

function New-DsLayout([int]$Number,[string[]]$Letters,[int]$Reserve) {
    if ($Number -lt 0 -or $Letters.Count -ne 3 -or @($Letters | Sort-Object -Unique).Count -ne 3 -or
        ($Letters -join '') -notmatch '^[A-Za-z]{3}$' -or $Reserve -lt 1024 -or $Reserve -gt 16384) {
        throw 'Invalid GPT layout input.'
    }
    $efi,$os,$re=$Letters
    @"
select disk $number
clean
convert gpt
create partition efi size=300
format quick fs=fat32 label="System"
assign letter=$efi
create partition msr size=16
create partition primary
shrink minimum=$reserve desired=$reserve
format quick fs=ntfs label="Windows"
assign letter=$os
create partition primary
format quick fs=ntfs label="Recovery"
assign letter=$re
set id=de94bba4-06d1-4d40-a16a-bfd50179d6ac
gpt attributes=0x8000000000000001
exit
"@
}

function Initialize-DsTarget($Plan,$Run,[string]$Confirmation) {
    Assert-DsPE
    if ($Run.Simulation -or $Plan.DryRun -or $Confirmation -cne "WIPE $($Plan.Disk.Number) $($Plan.Name)") {
        throw 'Disk wipe not authorized.'
    }
    $used=@(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name })
    $used+=@([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0,1) })
    $letters=@(90..68 | ForEach-Object { [string][char]$_ } | Where-Object { $_ -notin $used } | Select-Object -First 3)
    if ($letters.Count -ne 3) { throw 'Need three unused volume letters.' }
    $efi,$os,$re=$letters
    $number=[int]$Plan.Disk.Number
    $reserve=[int]$Plan.Config.Settings.RecoveryMiB
    $file="$($Run.Dir)\Partitions.txt"
    New-DsLayout $number $letters $reserve | Set-Content -LiteralPath $file -Encoding ASCII
    if (!$Run.ImageVerified -or ![IO.File]::Exists((Join-Path $Plan.Config.Share $Plan.Image.ImagePath))) {
        throw 'Verified image unavailable. No disk changes were made.'
    }
    if (!(Test-DsTarget $Plan.Disk @(Get-DsDisks) $Plan.Required)) { throw 'Disk identity, capacity or partition map changed. Start over.' }
    Invoke-DsNative diskpart.exe @('/s',$file) $Run
    foreach ($letter in $letters) {
        $part=Get-Partition -DriveLetter $letter
        if ($part.DiskNumber -ne $number -or !(Test-Path "$letter`:\") ) { throw 'Partition assignment check failed.' }
    }
    [pscustomobject]@{System="$efi`:"; Windows="$os`:"; Recovery="$re`:"}
}
