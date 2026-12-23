function Get-DsTemplate($Share,[ValidateSet('Client','Server')]$Type) {
    $relative="Templates\$Type-Unattend.xml"
    $local="$script:Root\DeploymentShare\$relative"
    # Answer files contain executable setup directives. Pin them to the boot copy.
    Assert-DsHash "$Share\$relative" (Get-DsHash $local)
    [xml](Get-Content -LiteralPath $local -Raw -Encoding UTF8)
}

function New-DsAnswer($Plan) {
    Assert-DsName $Plan.Name
    foreach ($locale in $Plan.Language,$Plan.Keyboard) {
        if ($locale -notmatch '^[a-z]{2,3}(-[a-z0-9]{2,8})+$') { throw 'Enter locale names such as en-US and fi-FI.' }
        $null=[Globalization.CultureInfo]::GetCultureInfo($locale)
    }
    $null=[TimeZoneInfo]::FindSystemTimeZoneById($Plan.TimeZone)
    $xml=Get-DsTemplate $Plan.Config.Share $Plan.Image.Type
    $values=@{ComputerName=$Plan.Name; TimeZone=$Plan.TimeZone; InputLocale=$Plan.Keyboard
        SystemLocale=$Plan.Language; UILanguage=$Plan.Language; UserLocale=$Plan.Language}
    foreach ($field in $values.Keys) {
        $node=$xml.SelectSingleNode("//*[local-name()='$field']")
        if (!$node) { throw "Missing $field in template." }
        $node.InnerText=$values[$field]
    }
    $xml
}

function Get-DsRequiredBytes($Settings,$Image) {
    $min=[int64]$Settings.MinimumDiskGiB*1GB
    if ($Image.Type -eq 'Client' -and ([version]$Image.Version).Build -ge 22000) {
        $min=[math]::Max([int64]64GB,$min)
    }
    [math]::Max($min,([int64]$Image.Size+17GB+([int64]$Settings.RecoveryMiB*1MB)))
}

function Set-DsBoot($Volumes,$Settings,$Run) {
    Assert-DsPE
    $win="$($Volumes.Windows)\Windows"
    $params=@($win,'/s',$Volumes.System,'/f','UEFI')
    if ($Settings.UseBootEx) { $params+='/bootex' }
    Invoke-DsNative bcdboot.exe $params $Run
    if (!(Test-Path "$($Volumes.System)\EFI\Microsoft\Boot\BCD")) { throw 'EFI BCD store missing after BCDBoot.' }
    $winre="$win\System32\Recovery\Winre.wim"
    if (![IO.File]::Exists($winre)) { Write-DsLog $Run 'Image has no WinRE payload. Review recovery requirements.' WARNING; return }
    $target="$($Volumes.Recovery)\Recovery\WindowsRE"
    [void][IO.Directory]::CreateDirectory($target)
    [IO.File]::Copy($winre,"$target\Winre.wim")
    if ((Get-Volume -DriveLetter $Volumes.Recovery[0]).SizeRemaining -lt 250MB) { throw 'Increase RecoveryMiB to leave 250 MiB free for servicing.' }
    Invoke-DsNative "$win\System32\reagentc.exe" @('/setreimage','/path',$target,'/target',$win) $Run
    Invoke-DsNative "$win\System32\reagentc.exe" @('/info','/target',$win) $Run
}

function Format-DsPlan($Plan) {
    @(
        "Profile  $($Plan.Profile.Name)"
        "Windows  $($Plan.Image.Name)   |   $($Plan.Image.Edition)   |   Index $($Plan.Image.ImageIndex)"
        "Computer  $($Plan.Name)"
        "Locale  $($Plan.Language)   |   $($Plan.Keyboard)   |   $($Plan.TimeZone)"
        "Join  $($Plan.Join)   $($Plan.Domain)   $($Plan.OU)"
        "Drivers  $($Plan.Drivers)"
        (Format-DsDisk $Plan.Disk)
    ) -join "`n"
}

function Invoke-DsDeployment($Plan,$Run) {
    $Run.Name=$Plan.Name
    $Run.Debug=$Plan.Config.Settings.EnableDebugLogging
    $guard=$null
    try {
        Show-DsProgress $Run
        $answer=Invoke-DsStage $Run 'Preflight' {
            if (!$Run.Simulation) {
                Assert-DsPE
                Assert-DsBootstrap $Plan.Boot
                if ($Plan.Config.Share -ne $Plan.Boot.DeploymentShare) { throw 'Use the configured SMB deployment share.' }
                Save-DsJson "$($Run.Dir)\Hardware.json" $Plan.Hardware
                if ($Plan.Boot.LogShare -and !$Plan.DryRun) { $Run.Remote="$($Plan.Boot.LogShare)\$($Plan.Name)\$($Run.Id)" }
            }
            if ($Plan.Hardware.Firmware -ne 'UEFI' -or !$Plan.Image.Enabled) { throw 'An enabled image and UEFI are required.' }
            Assert-DsHardware $Plan.Hardware $Plan.Image
            Assert-DsDomain $Plan
            Assert-DsImage $Plan.Image
            if ($Plan.Required -lt (Get-DsRequiredBytes $Plan.Config.Settings $Plan.Image)) { throw 'Invalid capacity requirement.' }
            New-DsAnswer $Plan
        }
        $path=Join-Path $Plan.Config.Share $Plan.Image.ImagePath
        if (!$Run.Simulation) {
            # Deny writers and deletion from validation until DISM finishes.
            $guard=[IO.File]::Open($path,'Open','Read','Read')
            Invoke-DsStage $Run 'Image verification' {
                Assert-DsWim $path $Plan.Image $Run
                $Run.ImageVerified=$true
            }
            $driver=Resolve-DsDriver $Plan.Config $Plan.Image $Plan.Hardware $Plan.Drivers
            if ($Plan.Join -eq 'Offline') { $package=Get-DsPackage $Plan }
            $available=@(Get-DsDisks)
        } else { $available=@($Plan.Disk) }
        Invoke-DsStage $Run 'Disk validation' {
            if (!(Test-DsTarget $Plan.Disk $available $Plan.Required)) { throw 'Disk changed, too small, duplicated or protected.' }
        }
        $summary=Format-DsPlan $Plan
        Write-DsLog $Run $summary DEBUG
        if ($Run.Simulation -or $Plan.DryRun) {
            Write-Host $summary
            foreach ($task in 'Partition GPT','Apply image','Offline drivers','Answer file','Boot and recovery','First boot and join','Persist logs','Reboot and verify') {
                $Run.Tasks[$task]='Planned'
                Write-DsLog $Run "Plan only - $task"
            }
            Save-DsRun $Run 'PreviewOnly'
            return
        }
        Close-DsProgress $Run
        $phrase="WIPE $($Plan.Disk.Number) $($Plan.Name)"
        $confirm=Read-DsField "Deploy Windows   |   Type $phrase" '' @() "$summary`n`nALL partitions on this disk will be lost. Confirm backup and hardware eligibility. Type $phrase to deploy."
        if ($confirm -cne $phrase) { throw 'Cancelled. Confirmation did not match.' }
        Show-DsProgress $Run
        $vol=Invoke-DsStage $Run 'Partition GPT' { Initialize-DsTarget $Plan $Run $confirm }
        $win="$($vol.Windows)\Windows"
        Invoke-DsStage $Run 'Apply image' {
            Invoke-DsNative dism.exe @('/Apply-Image',"/ImageFile:$path","/Index:$($Plan.Image.ImageIndex)",
                "/ApplyDir:$($vol.Windows)\",'/CheckIntegrity','/Verify',"/LogPath:$($Run.Dir)\Apply.log") $Run
        }
        $Run.Local="$win\DSDT\Logs\$($Run.Id)"
        Invoke-DsStage $Run 'Offline drivers' { Add-DsDriver $driver $vol.Windows $Run }
        Invoke-DsStage $Run 'Answer file' {
            [void][IO.Directory]::CreateDirectory("$win\Panther")
            $answer.Save("$win\Panther\Unattend.xml")
        }
        Invoke-DsStage $Run 'Boot and recovery' { Set-DsBoot $vol $Plan.Config.Settings $Run }
        Invoke-DsStage $Run 'First boot' { Install-DsCompletion $Plan $win $Run }
        if ($Plan.Join -eq 'Offline') {
            try { Set-DsOfflineJoin $package $win $Run }
            catch { Write-DsLog $Run 'Offline join failed. Boot Windows and run Complete.ps1 -Join as administrator.' WARNING }
        }
        Save-DsRun $Run 'AwaitingWindowsSetup'
    } catch {
        if ($Run.Result -ne 'Failed') {
            Write-DsLog $Run $_.Exception.Message ERROR
            Save-DsRun $Run 'Failed'
        }
        throw
    } finally {
        if ($guard) { $guard.Dispose() }
        Close-DsProgress $Run
    }
}
