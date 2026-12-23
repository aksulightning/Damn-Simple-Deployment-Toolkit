function Get-DsDefault($Value,$Fallback) {
    if ($Value) { return $Value }
    $Fallback
}

function New-DsPlan($Config,$Hardware,$Boot,[bool]$Simulation,[bool]$DryRun,[bool]$Automatic) {
    $s=$Config.Settings
    $profile=$Config.Profiles | Where-Object { $_.Id -eq $s.DefaultProfile }
    if (!$Automatic) {
        $profileName=Read-DsField 'Deployment profile' $profile.Name @($Config.Profiles.Name) 'Choose deployment defaults.'
        $profile=$Config.Profiles | Where-Object { $_.Name -eq $profileName }
    }
    if (!$Simulation -and $profile.Join -ne 'None' -and !$s.EnableDomainJoin) {
        throw 'This profile requests domain membership. Enable joining or select a standalone profile.'
    }
    $images=@($Config.Images | Where-Object { $_.Enabled -and ($profile.Type -eq 'Any' -or $_.Type -eq $profile.Type) })
    if ($Simulation) {
        $kind=if ($profile.Type -eq 'Server') { 'Server' } else { 'Client' }
        $images=@([pscustomobject]@{Id='LAB-1';Name="Example Windows $kind"; Edition='Lab'; ImageIndex=1; Version='10.0.26100.0'
            SHA256=('0'*64); ImagePath='OperatingSystems\LAB\install.wim'; DriverGroup='Lab'; Architecture='amd64'; Type=$kind; Enabled=$true; Size=20GB})
    }
    if (!$images.Count) { throw 'No enabled images for this profile. Import media or change the profile.' }
    $options=@($images | ForEach-Object { "$($_.Id)  |  $($_.Name)  |  $($_.Edition)  |  Index $($_.ImageIndex)" })
    $default=$options[0]
    for ($i=0;$i -lt $images.Count;$i++) { if ($images[$i].Id -eq $profile.DefaultOS) { $default=$options[$i] } }
    $chosen=if ($Automatic) { $default } else { Read-DsField 'Operating system and edition' $default $options 'Choose the exact edition and WIM index.' }
    $image=$images[[array]::IndexOf($options,$chosen)]
    $computer=Get-DsName (Get-DsDefault $profile.ComputerNamePattern $s.ComputerNamePattern) $Hardware.Serial
    if (!$Automatic) { $computer=Read-DsField 'Computer name' $computer }
    Assert-DsName $computer
    $required=Get-DsRequiredBytes $s $image
    if ($Simulation) {
        $all=@([pscustomobject]@{Number=7;Model='Simulation only';Size=100GB;Serial='LAB';Identity='Example';Bus='Virtual';Path='example';Protected=$false;Partitions='Empty'})
    } else { $all=@(Get-DsDisks) }
    $allowed=@($all | Where-Object { Test-DsTarget $_ $all $required })
    if (!$allowed.Count) { throw "No safe target with $([math]::Ceiling($required/1GB)) GiB. Inspect disks and drivers in Diagnostics." }
    $labels=@($allowed | ForEach-Object { Format-DsDisk $_ })
    $idx=0
    if (!$Automatic) {
        $pick=Read-DsField 'Select the target disk' '' $labels ($labels -join "`n`n")
        $idx=[array]::IndexOf($labels,$pick)
        if ($idx -lt 0) { throw 'No disk selected.' }
    }
    $plan=[pscustomobject]@{
        Boot=$Boot; Config=$Config; Hardware=$Hardware; Profile=$profile; Image=$image; Name=$computer
        Disk=$allowed[$idx]; Required=$required; DryRun=$DryRun
        Language=Get-DsDefault $profile.Language $s.DefaultLanguage
        Keyboard=Get-DsDefault $profile.Keyboard $s.DefaultKeyboard
        TimeZone=Get-DsDefault $profile.TimeZone $s.DefaultTimeZone
        Join=if ($s.EnableDomainJoin) { $profile.Join } else { 'None' }
        Domain=Get-DsDefault $profile.DomainName $s.DomainName
        OU=Get-DsDefault $profile.OU $s.DefaultOU
        Drivers=if ($s.EnableDriverInjection -and !$Simulation) { $profile.Drivers } else { 'None' }
    }
    $action='Continue'
    if (!$Automatic) {
        $action=Read-DsField 'Deployment settings' 'Continue' @('Continue','Edit settings','Preview only') (Format-DsPlan $plan)
        if ($action -eq 'Preview only') { $plan.DryRun=$true }
    }
    if ($action -eq 'Edit settings') {
        $plan.Language=Read-DsRegionalOption Language 'Installed UI language' $plan.Language
        $plan.Keyboard=Read-DsRegionalOption Keyboard 'Keyboard layout' $plan.Keyboard
        $plan.TimeZone=Read-DsRegionalOption TimeZone 'Windows time zone' $plan.TimeZone
        if ($s.EnableDomainJoin) {
            $join=if ($plan.Join -ne 'None') { 'Yes' } else { 'No' }
            if ((Read-DsField 'Join domain' $join -Check) -eq 'Yes') {
                $plan.Join=Read-DsField 'Join method' 'Offline' @('Offline','Interactive')
                $plan.Domain=Read-DsField 'Domain DNS name' $plan.Domain
                $plan.OU=Read-DsField 'Organizational unit (optional)' $plan.OU
            } else { $plan.Join='None' }
        }
        if ($s.EnableDriverInjection) {
            $plan.Drivers=Read-DsField 'Drivers' $plan.Drivers @() 'Auto, None or a manufacturer\model folder under the image driver group.'
        }
    }
    $plan
}

function Start-DsMenu([switch]$Simulation,[switch]$DryRun,[switch]$NonInteractive) {
    if ($NonInteractive -and !$Simulation) { throw 'Unattended live deployment is forbidden.' }
    $boot=Read-DsJson "$script:Root\Boot\Bootstrap.json"
    if (!$Simulation) { Initialize-DsSmbSession $boot }
    try {
        Invoke-DsMenu $boot -Simulation:$Simulation -DryRun:$DryRun -NonInteractive:$NonInteractive
    } finally {
        if (!$Simulation) { Close-DsSmbSession }
    }
}

function Invoke-DsPower([ValidateSet('Reboot','Shutdown')]$Operation,$Boot) {
    Assert-DsPE
    Close-DsSmbSession
    try { Invoke-DsNative wpeutil.exe @($Operation) }
    finally { Initialize-DsSmbSession $Boot }
}

function Invoke-DsMenu($Boot,[switch]$Simulation,[switch]$DryRun,[switch]$NonInteractive) {
    $config=$null
    if ($Simulation) {
        $config=Get-DsConfig "$script:Root\DeploymentShare"
    } else {
        try { $config=Open-DsConfig $boot } catch { Show-DsMessage $_.Exception.Message }
    }
    $hw=Get-DsHardware -Simulation:$Simulation
    while ($true) {
        $status=if ($Simulation) { 'SIMULATION' } elseif ($config) { "Connected $($config.Share)" } else { 'Disconnected' }
        if (!$Simulation -and $script:DsSmb.Mode -eq 'TwoUser' -and $script:DsSmb.Logins['*']) {
            $status+=" | $($script:DsSmb.Logins['*'].UserName)"
        }
        if ($DryRun) { $status+=' | DRY RUN' }
        $info="$status`n$($hw.Manufacturer) $($hw.Model)  |  $($hw.Serial)`n$($hw.CPU)  |  $($hw.MemoryGiB) GiB  |  $($hw.Firmware)`n$($hw.IP)  |  $($hw.MAC)  |  DSDT $($hw.Version)"
        Write-Host "Damn Simple Deployment Toolkit`nPowered by PowerShell & WinPE"
        try {
            $choice=if ($NonInteractive) { 'Deploy Windows' } else {
                Read-DsField 'Main menu' '' @('Deploy Windows','Capture Image','Diagnostics','Restart','Shutdown') $info
            }
        } catch {
            if ($Simulation) { return }
            if ($_.Exception.Message -ne 'Cancelled.') {
                Write-Warning $_.Exception.Message
                Initialize-DsUI -Console
            }
            continue
        }
        $run=$null
        try {
            if ($choice -in 'Restart','Shutdown') {
                if ($Simulation) { return }
                if ((Read-DsField "$choice now?" 'No' @('No','Yes')) -eq 'Yes') {
                    $op=if ($choice -eq 'Restart') { 'Reboot' } else { 'Shutdown' }
                    Invoke-DsPower $op $boot
                }
                continue
            }
            if ($choice -eq 'Diagnostics') {
                if ($Simulation) { Show-DsMessage $info; continue }
                $result=Show-DsDiagnostics $boot $hw
                if ($result -eq 'Reconnect') {
                    $config=$null
                    $config=Open-DsConfig $boot
                    Show-DsMessage 'Deployment configuration accessible.'
                }
                $hw=Get-DsHardware
                continue
            }
            if (!$Simulation) { $config=Open-DsConfig $boot }
            if ($choice -eq 'Capture Image' -and ($Simulation -or $DryRun)) {
                Show-DsMessage 'Capture preview only. Check Sysprep state, unlocked source, destination and space. Capture to a temporary WIM, verify and publish.'
                continue
            }
            $run=New-DsRun $Simulation.IsPresent
            if ($choice -eq 'Capture Image') {
                Open-DsLogShare $boot $run
                Invoke-DsExclusive { Invoke-DsCapture $config $boot $hw $run }
            } else {
                $plan=New-DsPlan $config $hw $boot $Simulation.IsPresent $DryRun.IsPresent $NonInteractive.IsPresent
                if ($Simulation) { Invoke-DsDeployment $plan $run }
                else {
                    if (!$plan.DryRun) { Open-DsLogShare $boot $run }
                    Invoke-DsExclusive { Invoke-DsDeployment $plan $run }
                }
                if ($NonInteractive) { return $run }
                if ($Simulation -or $plan.DryRun) { Show-DsMessage ($run.Lines -join "`n"); continue }
                Show-DsMessage 'Image applied. Remove boot media and boot the target disk. Finish Windows setup. For an interactive join run Complete.ps1 -Join as administrator.'
                Invoke-DsPower 'Reboot' $boot
            }
        } catch {
            if ($NonInteractive) { throw }
            $message=$_.Exception.Message
            if ($run -and $run.Dir) { $message+="`nReview $($run.Dir) before reboot. Check configuration and Diagnostics." }
            Show-DsMessage $message
        }
    }
}
