# Run only bundled tools. Pass arguments as objects and keep the UI responsive during DISM operations.
function Invoke-DmTool($Session,[string]$Tool,[Collections.IDictionary]$Parameters,$Owner=$null) {
    $commands=@{
        Initialize='Tools\Initialize-DeploymentShare.ps1'; Verify='Tools\Test-DeploymentShare.ps1'
        Media='Tools\Import-OperatingSystem.ps1'; Driver='Tools\Import-Drivers.ps1'
        Register='Tools\Register-Capture.ps1'; Package='Tools\New-JoinPackage.ps1'
        Build='Build\Build-WinPE.ps1'; ISO='Build\New-BootISO.ps1'
    }
    if (!$commands.ContainsKey($Tool)) { throw 'Unsupported Manager operation.' }
    if ($Tool -ne 'Verify') { Assert-DmWritable $Session }
    Assert-DmCurrent $Session
    $worker=[Management.Automation.PowerShell]::Create()
    $progressForm=$null
    $timer=$null
    try {
        $command=[IO.Path]::GetFullPath("$PSScriptRoot\..\$($commands[$Tool])")
        $null=$worker.AddCommand($command).AddParameters($Parameters)
        if ($Owner) {
            $progressForm=New-DmWindow 'Working' 470 132
            $progressForm.ControlBox=$false
            $null=New-DmControl $progressForm Label "Running $([IO.Path]::GetFileNameWithoutExtension($command))" 20 12 430 35
            $bar=New-DmControl $progressForm ProgressBar '' 20 55 430 10
            $bar.Style='Marquee'
            $null=New-DmControl $progressForm Label 'Keep Manager open until this operation finishes.' 20 76 430 32 Muted
            $timer=New-Object Windows.Forms.Timer
            $timer.Interval=180
            $timer.Add_Tick({ if ($this.Tag.Async.IsCompleted) { $this.Stop(); $this.Tag.Form.Close() } })
        }
        $pending=$worker.BeginInvoke()
        if ($Owner) {
            $timer.Tag=@{Async=$pending; Form=$progressForm}
            $timer.Start()
            [void]$progressForm.ShowDialog($Owner)
        }
        $results=$worker.EndInvoke($pending)
        if ($worker.HadErrors) { throw ($worker.Streams.Error | Out-String) }
        [pscustomobject]@{Output=@($results); Warnings=@($worker.Streams.Warning)}
    } finally {
        if ($timer) { $timer.Dispose() }
        if ($progressForm) { $progressForm.Dispose() }
        $worker.Dispose()
    }
}

function Invoke-DmAction($Ui,[string]$Action) {
    $session=$Ui.Session
    $owner=$Ui.Form
    $item=$Ui.Selected
    if (!(Test-DmAction $session $Action $item)) { throw 'Action unavailable. Check your selection and read-only mode.' }
    $id=if ($item -and $item.PSObject.Properties['Id']) { $item.Id } else { '' }
    $result=$null
    $message=''
    switch ($Action) {
        'Refresh' { Open-DmShare $session $session.Path }
        'Open' {
            $v=Read-DmFields $owner (Get-DmSpec $session Open) { param($v) Open-DmShare $session $v.Path }
            if (!$v) { return }
        }
        'Initialize' {
            $v=Read-DmFields $owner (Get-DmSpec $session Initialize) {
                param($v)
                $v.Path=Get-DmNewFolder $v.Path
            }
            if (!$v) { return }
            if (!(Confirm-Dm $owner "Initialize a deployment folder at $($v.Path) using bundled defaults?")) { return }
            $v.Path=Get-DmNewFolder $v.Path
            $result=Invoke-DmTool $session Initialize $v $owner
            Open-DmShare $session $v.Path
        }
        { $_ -in 'Logs','Captures' } {
            $v=Read-DmFields $owner (Get-DmSpec $session $Action) {
                param($v)
                if (!(Test-Path -LiteralPath $v.Path -PathType Container)) { throw 'Choose an accessible folder.' }
            }
            if (!$v) { return }
            $session.$Action=(Get-Item -LiteralPath $v.Path).FullName
        }
        { $_ -in 'New','Edit','Duplicate','Image','Settings','Bootstrap','Domain','Alias' } {
            $spec=Get-DmSpec $session $Action $item
            $v=Read-DmFields $owner $spec {
                param($v)
                if ($Action -eq 'Alias') {
                    $key="$(ConvertTo-DsKey $v.Manufacturer)/$(ConvertTo-DsKey $v.Model)"
                    if ($session.Config.Settings.ModelAliases.PSObject.Properties[$key] -and
                        !(Confirm-Dm $owner "Replace the folder assignment for $key?")) { throw 'Alias left unchanged.' }
                }
                Save-DmEdit $session $Action $v $id
            }
            if (!$v) { return }
            $message=if ($Action -eq 'Bootstrap') { 'Sign-in settings saved. Rebuild WinPE to apply.' } else { 'Changes saved.' }
        }
        { $_ -in 'Delete','RemoveAlias' } {
            if (!(Confirm-Dm $owner "Remove $id from the deployment configuration?")) { return }
            Save-DmEdit $session $Action $null $id
            $message="Removed $id."
        }
        'Verify' { $result=Invoke-DmTool $session Verify @{Path=$session.Path} $owner }
        { $_ -in 'Access','Probe' } {
            $probe=$Action -eq 'Probe'
            if ($probe -and !(Confirm-Dm $owner 'Create and delete a unique empty test file in each listed share, the current folder and its Config folder?')) { return }
            $lines=Test-DmAccess $session -Probe:$probe
            Show-DmReport $owner 'Current Windows session' ($lines -join [Environment]::NewLine)
            return
        }
        'ReadLog' { Show-DmReport $owner "Deployment log   /   $($item.Name)" (Read-DmLog $item); return }
        'Source' {
            $v=Read-DmFields $owner (Get-DmSpec $session Source)
            if (!$v) { return }
            $source=(Get-Item -LiteralPath $v.Source).FullName
            $list=Invoke-DmTool $session Media @{Source=$source; List=$true} $owner
            if (!$list.Output.Count) { throw 'No indexes found.' }
            $v=Read-DmFields $owner (Get-DmSpec $session Import $list.Output) {
                param($v)
                Assert-DsId $v.Id
                Assert-DsId $v.DriverGroup
            }
            if (!$v) { return }
            $v.Source=$source
            $v.Path=$session.Path
            $result=Invoke-DmTool $session Media $v $owner
        }
        'Driver' {
            $v=Read-DmFields $owner (Get-DmSpec $session Driver) {
                param($v)
                if ($v.Target -eq 'Windows') {
                    Assert-DsId $v.OperatingSystem
                    $null=ConvertTo-DsKey $v.Manufacturer
                    $null=ConvertTo-DsKey $v.Model
                }
            }
            if (!$v) { return }
            $params=@{Source=(Get-Item -LiteralPath $v.Source).FullName; Path=$session.Path}
            if ($v.Target -eq 'Windows') {
                foreach ($k in 'Manufacturer','Model','OperatingSystem') { $params[$k]=$v[$k] }
            } else { $params.WinPE=$v.Target }
            $result=Invoke-DmTool $session Driver $params $owner
        }
        'Register' {
            $v=Read-DmFields $owner (Get-DmSpec $session Register) { param($v) Assert-DsId $v.DriverGroup }
            if (!$v) { return }
            if (!(Confirm-Dm $owner "Trust the publisher and register $($item.Path)?`r`n`r`nSHA-256   $($item.Hash)")) { return }
            $v.Path=$session.Path
            $v.Source=$item.Path
            $v.ExpectedHash=$item.Hash
            $result=Invoke-DmTool $session Register $v $owner
        }
        'Package' {
            $v=Read-DmFields $owner (Get-DmSpec $session Package) {
                param($v)
                Assert-DsName $v.Name
                Assert-DsDomain @{Config=$session.Config; Join='Offline'; Domain=$v.Domain; OU=$v.OU}
                if (!(Test-Path -LiteralPath $v.Path -PathType Container)) { throw 'Choose a restricted package folder.' }
            }
            if (!$v) { return }
            if (!(Confirm-Dm $owner "Create a machine account for $($v.Name) in $($v.Domain)?`r`n$($v.OU)`r`nWrite its sensitive package to $($v.Path)?")) { return }
            $result=Invoke-DmTool $session Package $v $owner
        }
        { $_ -in 'Build','ISO','USB' } {
            if ($Action -eq 'Build' -and $session.BootRev -eq 'new') { throw 'Save sign-in settings under Users and permissions first.' }
            $v=Read-DmFields $owner (Get-DmSpec $session $Action)
            if (!$v) { return }
            if ($Action -eq 'Build') {
                $v.Bootstrap=$session.BootFile
                $v.Share=$session.Path
                if (!(Confirm-Dm $owner "Build for $($session.Boot.DeploymentShare) using trusted drivers from $($session.Path)?")) { return }
            }
            if ($Action -eq 'USB') {
                Assert-DmWritable $session
                Assert-DmCurrent $session
                if ($v.DriveLetter -notmatch '^[a-z]$' -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) {
                    throw 'Run Manager in an interactive Windows PowerShell console and enter one USB drive letter.'
                }
                if (!(Confirm-Dm $owner "Erase USB drive $($v.DriveLetter)? Switch to the original console to verify the disk and type the final confirmation.")) { return }
                # Keep the existing identity checks, ShouldProcess and exact Read-Host prompt intact.
                & "$PSScriptRoot\..\Build\New-BootUSB.ps1" @v
                $message='USB tool finished. Review the console output.'
            } else { $result=Invoke-DmTool $session $Action $v $owner }
        }
        default { throw "Unknown command $Action." }
    }
    if ($result) {
        $summary=(@($result.Warnings)+@($result.Output) | Out-String -Width 160).Trim()
        if ($summary) { Show-DmReport $owner 'Operation results' $summary }
        Open-DmShare $session $session.Path
    }
    if ($Action -in 'Open','Initialize') { Set-DmPage $Ui Profiles }
    else { Set-DmPage $Ui $Ui.Page }
    if ($message) { $Ui.Status.Text=$message }
}
