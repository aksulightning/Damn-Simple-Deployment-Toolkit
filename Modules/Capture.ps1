function Get-DsInstallations {
    Assert-DsPE
    foreach ($v in Get-Volume) {
        if (!$v.DriveLetter -or $v.DriveType -ne 'Fixed' -or "$($v.DriveLetter):" -eq $env:SystemDrive) { continue }
        $root="$($v.DriveLetter):\"
        if ([IO.File]::Exists("$($root)Windows\System32\config\SYSTEM")) { $root }
    }
}

function Assert-DsReference([string]$Source) {
    $id=$Source.Substring(0,2)
    $v=Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$id'"
    if (!$v) { throw 'Cannot verify BitLocker state. Check WinPE SecureStartup and volume access.' }
    $lock=Invoke-CimMethod -InputObject $v -MethodName GetLockStatus
    $state=Invoke-CimMethod -InputObject $v -MethodName GetConversionStatus
    if ($lock.ReturnValue -ne 0 -or $lock.LockStatus -ne 0 -or $state.ReturnValue -ne 0 -or $state.ConversionStatus -ne 0) {
        throw 'Unlock and fully decrypt the reference in Windows before capture.'
    }
    $ini=Get-Content -LiteralPath (Join-Path $Source 'Windows\Setup\State\State.ini') -Raw
    if ($ini -notmatch '(?im)^\s*ImageState\s*=\s*"?IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE"?\s*$') {
        throw 'Reference is not generalized for OOBE. Run Prepare-ReferenceImage.ps1 and boot directly into WinPE.'
    }
}

function Assert-DsDestination($Source,$Destination,[int64]$Required,[int64]$Free,[bool]$Exists) {
    if ($Source -notmatch '^[A-Za-z]:\\$' -or $Destination -notmatch '^\\\\[a-z0-9][a-z0-9.-]*\\[a-z0-9_$-]+\\[a-z0-9_-]+\.wim$' -or
        $Destination -match '^\\\\(localhost|127\.|0\.0\.0\.0)' -or $Destination.StartsWith("\\$env:COMPUTERNAME\",[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Use a separate remote SMB capture share. Local, loopback and source volumes are forbidden.'
    }
    if ($Exists) { throw 'Image or metadata already exists. Choose a new name.' }
    if ($Free -lt $Required -or $Required -lt 1) { throw 'Insufficient or unknown free space on the capture share.' }
}

function Invoke-DsCapture($Config,$Boot,$Hardware,$Run) {
    Assert-DsPE
    if (!$Config.Settings.EnableImageCapture -or !$Boot.CaptureShares.Count) { throw 'Enable capture and configure a restricted capture share.' }
    $sources=@(Get-DsInstallations)
    if (!$sources.Count) { throw 'No readable Windows installation. Inspect disks, storage drivers and BitLocker.' }
    $source=Read-DsField 'Reference installation' '' $sources 'Select a fully decrypted, generalized installation.'
    Assert-DsReference $source
    $name=Read-DsField 'Image name' '' @() 'Use letters, numbers, underscores and hyphens.'
    Assert-DsId $name
    $description=Read-DsField 'Description' $name
    if ($description -notmatch '^[a-z0-9 .,_()-]{1,160}$') { throw 'Use a short description with letters, numbers, spaces or simple punctuation.' }
    $dest=Read-DsField 'Capture destination' '' $Boot.CaptureShares 'Use the delegated capture account.'
    Connect-DsShare $dest 'capture' -WriteOnly
    $mapping=Get-PSDrive -PSProvider FileSystem | Where-Object { $_.DisplayRoot -eq $dest -or $_.Root -eq $dest } | Select-Object -First 1
    if (!$mapping) { throw 'Cannot identify the mapped capture drive.' }
    $free=([IO.DriveInfo]::new("$($mapping.Name):\")).AvailableFreeSpace
    $volume=Get-Volume -DriveLetter $source[0]
    $final="$dest\$name.wim"
    $tmp="$dest\$($Run.Id).partial.wim"
    $meta="$dest\$($Run.Id).partial.json"
    $exists=(Test-Path -LiteralPath $final) -or (Test-Path -LiteralPath "$final.json") -or (Test-Path -LiteralPath $tmp)
    Assert-DsDestination $source $final ($volume.Size-$volume.SizeRemaining+1GB) $free $exists
    $Run.Name=$name
    if ($Boot.LogShare) { $Run.Remote="$($Boot.LogShare)\$name\$($Run.Id)" }
    Save-DsJson "$($Run.Dir)\Hardware.json" $Hardware
    $probe="$dest\$($Run.Id).probe"
    [IO.File]::Open($probe,'CreateNew','Write','None').Dispose()
    [IO.File]::Delete($probe)
    if ((Read-DsField 'Capture Image' 'Cancel' @('Cancel','Capture') "$source to $final`n$description") -ne 'Capture') { return }
    Show-DsProgress $Run
    try {
        Invoke-DsStage $Run 'Capture' {
            Assert-DsReference $source
            Invoke-DsNative dism.exe @('/Capture-Image',"/ImageFile:$tmp","/CaptureDir:$source","/Name:$name",
                "/Description:$description",'/Compress:fast','/CheckIntegrity','/Verify',"/LogPath:$($Run.Dir)\Capture.log") $Run
        }
        Invoke-DsStage $Run 'Validate and publish' {
            $m=Get-DsMetadata $tmp 1
            if ($m.ImageName -ne $name -or $m.ImageSize -lt 1 -or @(Get-WindowsImage -ImagePath $tmp).Count -ne 1) {
                throw 'Capture validation failed. A single named, nonempty x64 index was expected.'
            }
            $hash=Get-DsHash $tmp $Run
            Save-DsJson $meta ([ordered]@{Name=$name; Description=$description; SHA256=$hash; ImageIndex=1
                Edition=$m.EditionId; Version=[string]$m.Version; Size=$m.ImageSize; Captured=(Get-Date).ToString('o')})
            [IO.File]::Move($tmp,$final)
            [IO.File]::Move($meta,"$final.json")
        }
        Save-DsRun $Run 'Captured'
    } finally {
        Close-DsProgress $Run
        foreach ($partial in $tmp,$meta) { if ([IO.File]::Exists($partial)) { [IO.File]::Delete($partial) } }
    }
    Show-DsMessage "Captured $final. Review and register from a technician PC using Register-Capture.ps1."
}
