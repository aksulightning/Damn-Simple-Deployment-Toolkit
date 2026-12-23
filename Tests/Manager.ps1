# Each test has a disposable deployment share. Do not read the developer's local bootstrap.
& {
    foreach ($part in 'Store','Fields','Controls','Views','Actions','Shell') { . "$root\Manager\$part.ps1" }
    function New-DmFixture([string]$dest="$share\$([guid]::NewGuid())") {
        $null=& "$root\Tools\Initialize-DeploymentShare.ps1" -Path $dest
        $state=@{ReadOnly=$false; BootFile="$dest\Bootstrap.local.json"}
        Open-DmShare $state $dest
        $state
    }
    Test-Case 'Manager initializes new and empty folders without overlaying other files' {
        $state=New-DmFixture
        $next=Get-DmNewFolder "$($state.Path)\empty share"
        [void][IO.Directory]::CreateDirectory($next)
        $v=[ordered]@{Path=(Get-DmNewFolder $next)}
        $null=Invoke-DmTool $state Initialize $v
        Open-DmShare $state $next
        Assert-True ($state.Path -eq $next -and $state.Config.Profiles.Count -eq 5)
        Assert-Rejected { Get-DmNewFolder $next } 'empty folder'
    }
    Test-Case 'Manager creates, duplicates, edits and removes profiles and protects the default' {
        $state=New-DmFixture
        $p=New-DmProfile
        $p.Id='PC2'; $p.Name='Second PC'
        Save-DmEdit $state New $p
        $p.Id='PC3'; $p.Name='Third PC'
        Save-DmEdit $state Duplicate $p
        $p.TimeZone='UTC'
        Save-DmEdit $state Edit $p PC3
        Assert-True ($state.Config.Profiles.Count -eq 7 -and $state.Config.Profiles[-1].TimeZone -eq 'UTC')
        Save-DmEdit $state Delete $null PC2
        Assert-Rejected { Save-DmEdit $state Delete $null Workstation } 'default profile'
        Assert-Rejected { Save-DmEdit $state New $p } 'profile'
        Assert-True ((Get-DsConfig $state.Path).Profiles.Count -eq 6)
    }
    Test-Case 'Manager checks revisions, import locks and configuration before saving' {
        $state=New-DmFixture
        $second=$state.Clone()
        $s=Copy-DmObject $state.Config.Settings
        $s.RecoveryMiB=1
        Assert-Rejected { Save-DmEdit $state Settings $s } 'RecoveryMiB'
        Assert-True ((Get-DmRevision $state.Path) -eq $state.Rev)
        $s.RecoveryMiB=3072
        $lock=[IO.File]::Open("$($state.Path)\Config\Import.lock",'OpenOrCreate','ReadWrite','None')
        try { Assert-Rejected { Save-DmEdit $state Settings $s } 'Open|process' } finally { $lock.Dispose() }
        Save-DmEdit $state Settings $s
        Assert-Rejected { Save-DmEdit $second Settings $s } 'changed'
        Assert-True ((Get-DsConfig $state.Path).Settings.RecoveryMiB -eq 3072)
        $s.EnableDomainJoin=$true; $s.DomainName='dsdt.test'
        Save-DmEdit $state Domain $s
        Assert-True ($state.Config.Settings.DomainName -eq 'dsdt.test')
    }
    Test-Case 'Manager isolates local boot settings and rejects secrets and stale changes' {
        $state=New-DmFixture
        $other=$state.Clone()
        $rev=$state.Rev
        $b=Read-DsJson "$root\Boot\Bootstrap.TwoUser.json"
        Save-DmEdit $state Bootstrap $b
        Assert-True ($state.Boot.SmbAuthentication -eq 'TwoUser' -and $state.Rev -eq $rev)
        Assert-Rejected { Save-DmEdit $other Bootstrap $b } 'changed'
        $b | Add-Member NoteProperty Password 'invalid'
        Assert-Rejected { Save-DmEdit $state Bootstrap $b } 'Unexpected'
        Assert-True ((Get-Content $state.BootFile -Raw) -notmatch 'Password')
        $b.PSObject.Properties.Remove('Password')
        $b.PSObject.Properties.Remove('SmbAuthentication')
        Save-DsJson $state.BootFile $b
        Open-DmShare $state $state.Path
        Assert-True ($state.Boot.SmbAuthentication -eq 'PerServer')
    }
    Test-Case 'Manager read-only mode prevents all mutations and still verifies the share' {
        $state=New-DmFixture
        $state.ReadOnly=$true
        foreach ($action in 'New','Edit','Delete','Duplicate','Driver','Alias','Settings','Domain','Package','Bootstrap',
            'Image','Source','Register','Initialize','Build','ISO','USB','Probe') {
            Assert-True (!(Test-DmAction $state $action $state.Config.Profiles[0]))
        }
        Assert-Rejected { Save-DmEdit $state Settings $state.Config.Settings } 'read-only'
        Assert-Rejected { Invoke-DmTool $state Driver @{} } 'read-only'
        Assert-Rejected { Test-DmAccess $state -Probe } 'read-only'
        Assert-Rejected { Invoke-DmTool $state Unknown @{} } 'Unsupported'
        $verified=Invoke-DmTool $state Verify @{Path=$state.Path}
        Assert-True ($verified.Output -contains 'Configuration and registered files checked.')
        Assert-True (!(Test-Path "$($state.Path)\Config\Import.lock"))
        Assert-True ((Get-DmRevision $state.Path) -eq $state.Rev)
    }
    Test-Case 'Manager imports extracted drivers, maps models and cleans up access probes' {
        $state=New-DmFixture
        $source="$($state.Path)\test driver"
        $null=New-Item $source -ItemType Directory
        Set-Content "$source\sample.inf" 'fixture'
        $params=@{Source=$source; Path=$state.Path; Manufacturer='Lab'; Model='PC'; OperatingSystem='Test'}
        $null=Invoke-DmTool $state Driver $params
        Assert-True ((Get-DmDrivers $state.Path).Target -eq 'lab\pc')
        Save-DmEdit $state Alias @{Manufacturer='Lab';Model='PC 2';Target='lab\pc'}
        Assert-True ($state.Config.Settings.ModelAliases.'lab/pc-2' -eq 'lab\pc')
        Save-DmEdit $state RemoveAlias $null 'lab/pc-2'
        Assert-True (!$state.Config.Settings.ModelAliases.PSObject.Properties['lab/pc-2'])
        Assert-True (@(Test-DmAccess $state -Probe | Where-Object { $_ -match 'delete OK' }).Count -eq 2)
        Assert-True (!(Get-ChildItem -LiteralPath $state.Path -Filter '*.probe' -Recurse))
    }
    Test-Case 'Manager changes catalog availability and driver group without changing WIM identity' {
        $state=New-DmFixture
        $record=@{Id='Lab-1'; Name='Windows'; ImagePath='OperatingSystems\Lab\install.wim'; ImageIndex=1
            Type='Client'; Edition='Sample'; Architecture='amd64'; Version='10.0.26100.1'; Enabled=$true
            Size=1GB; SHA256=('a'*64); DriverGroup='Lab'}
        Save-DsJson "$($state.Path)\Config\OperatingSystems.json" @{OperatingSystems=@($record)}
        Open-DmShare $state $state.Path
        Save-DmEdit $state Image @{Enabled=$false;DriverGroup='Test'} Lab-1
        $entry=$state.Config.Images[0]
        Assert-True (!$entry.Enabled -and $entry.DriverGroup -eq 'Test' -and $entry.SHA256 -eq $record.SHA256)
        $p=Copy-DmObject $state.Config.Profiles[0]
        $p.DefaultOS='Lab-1'
        Assert-Rejected { Save-DmEdit $state Edit $p Workstation } 'enabled default'
    }
    Test-Case 'Manager filters incomplete captures, pins reviewed metadata and redacts logs' {
        $state=New-DmFixture
        $dir="$($state.Logs)\PC\Run"
        $null=New-Item $dir -ItemType Directory -Force
        Save-DsJson "$dir\DeploymentResult.json" @{Id='Run';ComputerName='PC';Updated='Today';Status='Failed';Tasks=@{Setup='Failed'}}
        Set-Content "$dir\Deployment.log" "Visible`r`nPassword=must-not-appear"
        $logs=@(Get-DmLogs $state.Logs)
        Assert-True ($logs.Count -eq 1 -and $logs[0].Name -eq 'PC')
        $content=Read-DmLog $logs[0]
        Assert-True ($content -match 'Visible' -and $content -notmatch 'must-not-appear')
        $wim="$($state.Captures)\Sample.wim"
        Set-Content $wim 'fixture'
        Set-Content "$($state.Captures)\Other.partial.wim" 'fixture'
        Set-Content "$($state.Captures)\Unpublished.wim" 'fixture'
        Save-DsJson "$wim.json" @{Name='Sample'; ImageIndex=1; Description='Fixture'; Edition='Lab'; Version='1'; Captured='Today'; SHA256=('a'*64)}
        $captures=@(Get-DmCaptures $state.Captures)
        Assert-True ($captures.Count -eq 1 -and $captures[0].Name -eq 'Sample')
        Assert-Rejected { Invoke-DmTool $state Register @{Path=$state.Path;Source=$wim;ExpectedHash=('b'*64);DriverGroup='Lab'} } 'checksum changed'
    }
    Test-Case 'Manager regional choices retain saved values and distinguish inherited settings' {
        $options=@(Get-DsRegionalOptions TimeZone 'Saved zone' 'FLE Standard Time')
        Assert-True ($options[0].Value -ceq '' -and $options[0].Label -like 'Use default*')
        Assert-True ('Saved zone' -in $options.Value -and 'FLE Standard Time' -in $options.Value)
        $languages=@(Get-DsRegionalOptions Language 'en-us')
        Assert-True ('en-us' -cin $languages.Value -and 'fi-FI' -in $languages.Value -and '' -notin $languages.Value)
        $keyboards=@(Get-DsRegionalOptions Keyboard 'fi-FI')
        Assert-True ('fi-FI' -in $keyboards.Value -and 'en-GB' -in $keyboards.Value)
    }
    if ($env:GITHUB_ACTIONS -eq 'true') {
        Add-Type -AssemblyName System.Windows.Forms,System.Drawing
        [Windows.Forms.Application]::EnableVisualStyles()
        # Capture only the test window and bundled sample data on hosted Windows runners.
        function Save-DmTestWindow($Window,$Name) {
            $bitmap=[Drawing.Bitmap]::new($Window.Width,$Window.Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
            try {
                $Window.Refresh()
                $Window.DrawToBitmap($bitmap,[Drawing.Rectangle]::new([Drawing.Point]::Empty,$Window.Size))
                if ($env:RUNNER_ENVIRONMENT -eq 'github-hosted') {
                    [void][IO.Directory]::CreateDirectory("$root\dist\Screens")
                    $bitmap.Save("$root\dist\$Name.png",[Drawing.Imaging.ImageFormat]::Png)
                }
            } finally { $bitmap.Dispose() }
        }
        if ($env:RUNNER_ENVIRONMENT -eq 'github-hosted' -and $env:RUNNER_TEMP) {
            . "$PSScriptRoot\Interfaces.ps1"
        }
        Test-Case 'Manager renders every page, filters rows, invokes refresh and displays read-only controls' {
            $state=New-DmFixture
            $state.ReadOnly=$true
            $ui=New-DmShell $state
            function Show-DmError($Owner,$Message) { $ui.LastError=$Message }
            try {
                $ui.Form.Show()
                [Windows.Forms.Application]::DoEvents()
                foreach ($page in (Get-DmPages).Keys) {
                    $ui.Nav[$page].PerformClick()
                    if ($ui['LastError']) { throw $ui.LastError }
                    Assert-True ($ui.Page -eq $page -and $ui.Grid.Columns.Count -ge 2)
                }
                $ui.Nav.Profiles.PerformClick()
                Assert-True ($ui.Grid.Rows.Count -eq 5 -and !$ui.Tools.Controls[0].Enabled)
                $ui.Filter.Text='Standard Workstation'
                Assert-True ($ui.Grid.Rows.Count -eq 1)
                Invoke-DmAction $ui Refresh
                Assert-True ($ui.Grid.Rows.Count -eq 5)
                $check=Invoke-DmTool $state Verify @{Path=$state.Path} $ui.Form
                Assert-True ($check.Output.Count -gt 0)
            } finally { $ui.Form.Dispose() }
        }
        Test-Case 'Manager saves through the New profile button and respects Cancel' {
            $state=if ($env:RUNNER_ENVIRONMENT -eq 'github-hosted' -and $env:RUNNER_TEMP) {
                New-DmFixture (Get-DmNewFolder "$env:RUNNER_TEMP\DSDT\DeploymentShare")
            } else { New-DmFixture }
            $ui=New-DmShell $state
            function Show-DmError($Owner,$Message) { $ui.LastError=$Message }
            $timer=New-Object Windows.Forms.Timer
            $timer.Interval=120
            $timer.Tag=@{Saved=$false; Cancel=$false}
            $timer.Add_Tick({
                $dialog=[Windows.Forms.Application]::OpenForms | Where-Object { $_.Text -like '*New deployment profile' } | Select-Object -First 1
                if (!$dialog) { return }
                if ($this.Tag.Cancel -or $this.Tag.Saved) {
                    $dialog.CancelButton.PerformClick()
                } else {
                    $this.Tag.Saved=$true
                    $dialog.Tag.Boxes.Id.Text='FromGUI'
                    $dialog.Tag.Boxes.Name.Text='Profile from Manager'
                    $dialog.AcceptButton.PerformClick()
                }
            })
            try {
                $ui.Form.Show()
                [Windows.Forms.Application]::DoEvents()
                Save-DmTestWindow $ui.Form 'DSDT-Manager'
                $timer.Start()
                $ui.Tools.Controls[0].PerformClick()
                if ($ui["LastError"]) { throw $ui.LastError }
                $again=Get-DsConfig $state.Path
                Assert-True ($again.Profiles[-1].Id -eq 'FromGUI' -and $ui.Grid.Rows.Count -eq 6)
                $rev=$state.Rev
                $timer.Tag.Cancel=$true
                $ui.Tools.Controls[0].PerformClick()
                Assert-True ($rev -eq (Get-DmRevision $state.Path))
            } finally { $timer.Dispose(); $ui.Form.Dispose() }
        }
        Test-Case 'Manager regional dropdowns save IDs, reload overrides and restore inheritance' {
            $state=New-DmFixture
            $ids=@{Language='fi-FI'; Keyboard='en-GB'; TimeZone='UTC'}
            foreach ($action in 'Edit','Settings') {
                $prefix=if ($action -eq 'Edit') { '' } else { 'Default' }
                $dialog=New-DmEditor (Get-DmSpec $state $action $state.Config.Profiles[0])
                try {
                    $dialog.Show()
                    [Windows.Forms.Application]::DoEvents()
                    foreach ($key in $ids.Keys) {
                        $field=$dialog.Tag.Fields | Where-Object { $_.Key -eq "$prefix$key" }
                        $box=$dialog.Tag.Boxes[$field.Key]
                        Assert-True ($box.DropDownStyle -eq 'DropDownList' -and $box.Items.Count -gt 10)
                        if ($action -eq 'Edit') { Assert-True ($box.SelectedIndex -eq 0 -and $box.Text -like 'Use default*') }
                        else { Assert-True ($box.SelectedIndex -ge 0 -and '' -notin $field.Options.Value) }
                        $box.SelectedIndex=[array]::IndexOf([string[]]$field.Options.Value,$ids[$key])
                        Assert-True ($box.SelectedIndex -ge 0 -and $box.Text -ne $ids[$key])
                    }
                    Save-DmEdit $state $action (Get-DmValues $dialog) Workstation
                } finally { $dialog.Dispose() }
                $saved=Get-DsConfig $state.Path
                $record=if ($action -eq 'Edit') { $saved.Profiles[0] } else { $saved.Settings }
                foreach ($key in $ids.Keys) { Assert-True ($record."$prefix$key" -ceq $ids[$key]) }
            }
            $dialog=New-DmEditor (Get-DmSpec $state Edit $state.Config.Profiles[0])
            try {
                $v=Get-DmValues $dialog
                foreach ($key in $ids.Keys) {
                    Assert-True ($v[$key] -ceq $ids[$key])
                    $dialog.Tag.Boxes[$key].SelectedIndex=0
                }
                Save-DmEdit $state Edit (Get-DmValues $dialog) Workstation
                $profile=(Get-DsConfig $state.Path).Profiles[0]
                foreach ($key in $ids.Keys) { Assert-True ($profile.$key -ceq '') }
            } finally { $dialog.Dispose() }
        }
        Test-Case 'Manager creates every editor, round trips typed settings and selects DISM indexes' {
            $state=New-DmFixture
            foreach ($action in 'Open','Initialize','Logs','Captures','Edit','Duplicate','New','Settings','Bootstrap',
                'Domain','Package','Image','Source','Import','Driver','Alias','Register','Build','ISO','USB') {
                $item=switch ($action) {
                    'Import' { [pscustomobject]@{ImageIndex=6;ImageName='Test'} }
                    'Image' { [pscustomobject]@{Id='Lab';Name='Lab';Edition='Pro';ImageIndex=1;DriverGroup='Lab';Enabled=$true} }
                    { $_ -in 'Edit','Duplicate' } { $state.Config.Profiles[0] }
                }
                $spec=Get-DmSpec $state $action $item
                $dialog=New-DmEditor $spec
                try {
                    $dialog.Show()
                    [Windows.Forms.Application]::DoEvents()
                    if ($action -eq 'Edit') { Save-DmTestWindow $dialog 'DSDT-Profile-Editor' }
                    if ($action -eq 'Settings') { Save-DmTestWindow $dialog 'DSDT-Deployment-Defaults' }
                    Assert-True ($dialog.Tag.Boxes.Count -eq $spec.Fields.Count)
                    if ($action -eq 'Import') {
                        Assert-Rejected { Get-DmValues $dialog } 'Select one'
                        $dialog.Tag.Boxes.Indexes.SetItemChecked(0,$true)
                    }
                    $v=Get-DmValues $dialog
                    if ($action -eq 'Import') { Assert-True ($v.Indexes[0] -eq 6) }
                    if ($action -eq 'Edit') { Save-DmEdit $state Edit $v Workstation }
                    if ($action -eq 'Settings') { Save-DmEdit $state Settings $v }
                    if ($action -eq 'Bootstrap') { Assert-True ($v.CaptureShares -is [array] -and !$v.AllowConsole) }
                } finally { $dialog.Dispose() }
            }
        }
    }
}
