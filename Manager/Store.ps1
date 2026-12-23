# A session tracks the deployment share and the technician's separate boot settings.
function Get-DmRevision($Folder) {
    @('Settings','Profiles','OperatingSystems' | ForEach-Object {
        Get-DsHash "$Folder\Config\$_.json"
    }) -join '/'
}

function Get-DmBootRevision($File) {
    if (Test-Path -LiteralPath $File) { return Get-DsHash $File }
    'new'
}

function Open-DmShare($Session,[string]$Path) {
    $dir=Get-Item -LiteralPath $Path
    if ($dir -isnot [IO.DirectoryInfo]) { throw 'Choose a deployment folder or UNC share root.' }
    $folder=$dir.FullName
    $rev=Get-DmRevision $folder
    $data=Get-DsConfig $folder
    if ($rev -ne (Get-DmRevision $folder)) { throw 'Share changed while loading. Refresh and retry.' }
    $bootRev=Get-DmBootRevision $Session.BootFile
    if ($bootRev -eq 'new') { $boot=Read-DsJson "$PSScriptRoot\..\Boot\Bootstrap.json" }
    else { $boot=Read-DsJson $Session.BootFile; Assert-DsBootstrap $boot }
    if ($bootRev -ne (Get-DmBootRevision $Session.BootFile)) { throw 'Bootstrap changed while loading. Refresh and retry.' }
    if (!$boot.PSObject.Properties['SmbAuthentication']) {
        $boot | Add-Member NoteProperty SmbAuthentication PerServer
    }
    if ($folder -ne $Session["Path"] -or $Session["BootRev"] -ne $bootRev) {
        $Session.Logs=if ($boot.LogShare) { $boot.LogShare } else { "$folder\Logs" }
        $Session.Captures=if ($boot.CaptureShares.Count) { $boot.CaptureShares[0] } else { "$folder\Captures" }
    }
    $Session.Path=$folder
    $Session.Config=$data
    $Session.Rev=$rev
    $Session.Boot=$boot
    $Session.BootRev=$bootRev
}

function Get-DmNewFolder([string]$Path) {
    if (!$Path) { throw 'Enter a new or empty deployment folder.' }
    $folder=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (Test-Path -LiteralPath $folder) {
        if (!(Test-Path -LiteralPath $folder -PathType Container) -or
            (Get-ChildItem -LiteralPath $folder -Force | Select-Object -First 1)) {
            throw 'Choose an empty folder or open an existing deployment share.'
        }
    }
    $folder
}

function Assert-DmWritable($Session) {
    if ($Session.ReadOnly) { throw 'Manager is in read-only mode.' }
}

function Assert-DmCurrent($Session) {
    if ($Session.Rev -ne (Get-DmRevision $Session.Path) -or
        $Session.BootRev -ne (Get-DmBootRevision $Session.BootFile)) {
        throw 'Files changed since opening this view. Refresh before editing again.'
    }
}

function Copy-DmObject($Value) {
    ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Value -Depth 12)
}

function New-DmProfile {
    [pscustomobject]@{
        Id=''; Name=''; Type='Client'; DefaultOS=''; ComputerNamePattern=''; Join='None'
        DomainName=''; OU=''; Language=''; Keyboard=''; TimeZone=''; Drivers='Auto'
    }
}

function Save-DmEdit($Session,[string]$Action,$Values,[string]$Id='') {
    Assert-DmWritable $Session
    $folder=$Session.Path
    if ($Action -eq 'Bootstrap') {
        $target=$Session.BootFile
        $lockPath="$target.lock"
    } else {
        $lockPath="$folder\Config\Import.lock"
    }
    # Cooperate with Add-DsImage. Check for manual edits as well as other managers.
    $lock=[IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')
    try {
        Assert-DmCurrent $Session
        if ($Action -eq 'Bootstrap') {
            $boot=[pscustomobject]$Values
            Assert-DsBootstrap $boot
            Save-DsJson $target $boot
        } else {
            $data=Copy-DmObject $Session.Config
            $settings=$data.Settings
            $file='Settings'
            $value=$settings
            switch ($Action) {
                { $_ -in 'New','Duplicate','Edit','Delete' } {
                    $file='Profiles'
                    $items=@($data.Profiles)
                    $index=[array]::IndexOf([string[]]@($items | ForEach-Object { $_.Id }),$Id)
                    if ($Action -in 'Edit','Delete' -and $index -lt 0) { throw 'Select an existing profile.' }
                    if ($Action -eq 'Delete') {
                        if ($settings.DefaultProfile -eq $Id) { throw 'Choose another default profile in Settings first.' }
                        $items=@($items | Where-Object { $_.Id -ne $Id })
                    } else {
                        $item=[pscustomobject]$Values
                        if ($Action -eq 'Edit') {
                            if ($item.Id -cne $Id) { throw 'Duplicate a profile to give it a new ID.' }
                            $items[$index]=$item
                        } else { $items+=$item }
                        if ($item.DefaultOS) {
                            $image=$data.Images | Where-Object { $_.Id -eq $item.DefaultOS }
                            if (!$image -or !$image.Enabled -or ($item.Type -ne 'Any' -and $image.Type -ne $item.Type)) {
                                throw 'Choose an enabled default image matching the profile type, or leave it blank.'
                            }
                        }
                        foreach ($key in 'Language','Keyboard') {
                            if ($item.$key -and $item.$key -notmatch '^[a-z]{2,3}(-[a-z0-9]{2,8})+$') { throw "Check $key locale." }
                        }
                    }
                    $data.Profiles=$items
                    $value=[pscustomobject]@{Profiles=$items}
                }
                'Image' {
                    $file='OperatingSystems'
                    $image=$data.Images | Where-Object { $_.Id -eq $Id }
                    if (!$image) { throw 'Select an existing image.' }
                    if (!$Values.Enabled -and ($data.Profiles | Where-Object { $_.DefaultOS -eq $Id })) {
                        throw 'Change the default OS in profiles using this image before disabling it.'
                    }
                    $image.Enabled=$Values.Enabled
                    $image.DriverGroup=$Values.DriverGroup
                    $value=[pscustomobject]@{OperatingSystems=$data.Images}
                }
                'Settings' {
                    foreach ($key in 'DefaultProfile','DefaultLanguage','DefaultKeyboard','DefaultTimeZone','ComputerNamePattern',
                        'EnableDriverInjection','EnableImageCapture','EnableDebugLogging','MinimumDiskGiB','RecoveryMiB','UseBootEx') {
                        $settings.$key=$Values.$key
                    }
                }
                'Domain' {
                    $settings.EnableDomainJoin=$Values.EnableDomainJoin
                    $settings.DomainName=$Values.DomainName
                    $settings.DefaultOU=$Values.DefaultOU
                    if ($settings.EnableDomainJoin -and $settings.DomainName) {
                        Assert-DsDomain @{Config=$data; Join='Offline'; Domain=$settings.DomainName; OU=$settings.DefaultOU}
                    }
                }
                'Alias' {
                    $key="$(ConvertTo-DsKey $Values.Manufacturer)/$(ConvertTo-DsKey $Values.Model)"
                    $settings.ModelAliases | Add-Member NoteProperty $key $Values.Target -Force
                }
                'RemoveAlias' { $settings.ModelAliases.PSObject.Properties.Remove($Id) }
                default { throw "Unknown edit $Action." }
            }
            $null=ConvertTo-DsConfiguration $folder $settings ([pscustomobject]@{Profiles=$data.Profiles}) ([pscustomobject]@{OperatingSystems=$data.Images})
            Assert-DmCurrent $Session
            Save-DsJson "$folder\Config\$file.json" $value
        }
    } finally { $lock.Dispose() }
    Open-DmShare $Session $folder
}

function Get-DmDrivers($Folder) {
    if (!(Test-Path -LiteralPath "$Folder\Drivers")) { return }
    foreach ($group in Get-ChildItem -LiteralPath "$Folder\Drivers" -Directory) {
        foreach ($make in Get-ChildItem -LiteralPath $group.FullName -Directory) {
            foreach ($model in Get-ChildItem -LiteralPath $make.FullName -Directory) {
                [pscustomobject]@{Group=$group.Name; Target="$($make.Name)\$($model.Name)"; Path=$model.FullName}
            }
        }
    }
}

function Get-DmCaptures($Folder) {
    foreach ($wim in Get-ChildItem -LiteralPath $Folder -File -Filter '*.wim' | Sort-Object LastWriteTime -Descending) {
        if ($wim.Name -match '\.partial\.' -or !(Test-Path -LiteralPath "$($wim.FullName).json")) { continue }
        try {
            $meta=Read-DsJson "$($wim.FullName).json"
            if ($meta.Name -ne $wim.BaseName -or $meta.ImageIndex -ne 1 -or $meta.SHA256 -notmatch '^[0-9a-f]{64}$') {
                throw 'Invalid capture sidecar.'
            }
            [pscustomobject]@{Path=$wim.FullName; Name=$wim.BaseName; Edition=$meta.Edition; Captured=$meta.Captured
                Hash=$meta.SHA256; Detail="$($meta.Description)  |  $($meta.Version)  |  SHA-256 $($meta.SHA256)"}
        } catch {
            [pscustomobject]@{Path=$wim.FullName; Name=$wim.BaseName; Edition='Invalid metadata'; Captured=''; Hash=''; Detail=$_.Exception.Message}
        }
    }
}

function Get-DmLogs($Folder) {
    # Support both flat installed logs and computer/run folders, without an unbounded recursive scan.
    foreach ($file in Get-ChildItem -LiteralPath $Folder -File -Filter DeploymentResult.json -Depth 2 | Sort-Object LastWriteTime -Descending) {
        try {
            $result=Read-DsJson $file.FullName
            [pscustomobject]@{Path=$file.DirectoryName; Name=$result.ComputerName; Updated=$result.Updated
                Status=$result.Status; Detail=($result.Tasks | ConvertTo-Json -Compress); Id=$result.Id}
        } catch {
            [pscustomobject]@{Path=$file.DirectoryName; Name='Invalid result'; Updated=''; Status='Unknown'; Detail=$_.Exception.Message; Id=''}
        }
    }
}

function Read-DmLog($Record) {
    $path="$($Record.Path)\Deployment.log"
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
    Protect-DsText ((Get-Content -LiteralPath $path -Encoding UTF8 -Tail 1000) -join [Environment]::NewLine)
}

function Test-DmAccess($Session,[switch]$Probe) {
    if ($Probe) { Assert-DmWritable $Session; Assert-DmCurrent $Session }
    $b=$Session.Boot
    $targets=@($Session.Path,"$($Session.Path)\Config",$b.DeploymentShare,$b.LogShare,$b.JoinShare)+$b.CaptureShares
    foreach ($path in $targets | Where-Object { $_ } | Select-Object -Unique) {
        $status='List failed'
        try {
            $null=[IO.Directory]::GetFileSystemEntries($path)
            $status='List OK'
            if ($Probe) {
                $file=Join-Path $path "DSDT-$([guid]::NewGuid()).probe"
                $status+=' / create failed'
                [IO.File]::Open($file,'CreateNew','Write','None').Dispose()
                $status="Created $file but cleanup failed"
                [IO.File]::Delete($file)
                $status='List + create + delete OK'
            }
            "$path    $status"
        } catch { "$path    $status - $($_.Exception.Message)" }
    }
}
