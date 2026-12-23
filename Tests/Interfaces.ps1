# Windows-only visual checks. Use disposable files, sample metadata and the
# built-in simulation. Only the application's own form is rendered to PNG.
Test-Case 'Manager displays sample catalog, permissions, history and media dialogs' {
    $state=New-DmFixture (Get-DmNewFolder "$env:RUNNER_TEMP\DSDT\LabShare")
    $state.Boot=Read-DsJson "$root\Boot\Bootstrap.TwoUser.json"
    $state.Boot.JoinShare='\\nas\DSDT-Join'
    $state.Config.Settings.EnableDomainJoin=$true
    $state.Config.Settings.DomainName='lab.example'
    $state.Config.Settings.DefaultOU='OU=Workstations,DC=lab,DC=example'
    $state.Config.Settings.ModelAliases | Add-Member NoteProperty 'lab/laptop-14' 'lab\notebook'
    $state.Config.Images=@(
        [pscustomobject]@{Id='Win11-1'; Name='Windows 11 Pro'; Edition='Professional'; ImageIndex=1; DriverGroup='Windows11'; Enabled=$true}
        [pscustomobject]@{Id='Win11-2'; Name='Windows 11 Enterprise'; Edition='Enterprise'; ImageIndex=2; DriverGroup='Windows11'; Enabled=$true}
        [pscustomobject]@{Id='Server-1'; Name='Windows Server 2025'; Edition='ServerStandard'; ImageIndex=1; DriverGroup='Server2025'; Enabled=$false}
    )
    foreach ($image in $state.Config.Images) {
        $image | Add-Member NoteProperty Type $(if ($image.Id -like 'Win*') { 'Client' } else { 'Server' })
        $image | Add-Member NoteProperty Version '10.0.26100.1'
        $image | Add-Member NoteProperty ImagePath "OperatingSystems\$($image.DriverGroup)\install.wim"
        $image | Add-Member NoteProperty SHA256 ('0'*64)
    }
    foreach ($folder in 'Windows11\lab\notebook','Windows11\lab\desktop','WinPE\Network\ethernet','WinPE\Storage\nvme') {
        [void][IO.Directory]::CreateDirectory("$($state.Path)\Drivers\$folder")
    }
    foreach ($n in 1,2,3) {
        $pc="LAB-0$n"
        $folder="$($state.Logs)\$pc\Demo"
        [void][IO.Directory]::CreateDirectory($folder)
        $status=@('Succeeded','AwaitingWindowsSetup','Failed')[$n-1]
        Save-DsJson "$folder\DeploymentResult.json" @{ComputerName=$pc; Id="Sample-0$n"; Status=$status
            Updated="2026-12-23 09:1$n"; Tasks=@{Preflight='Done'; 'Image verification'='Done'; Deployment=$status}}
    }
    $wim="$($state.Captures)\Lab-Reference.wim"
    Set-Content -LiteralPath $wim -Value 'Sample file for the catalog view only'
    Save-DsJson "$wim.json" @{Name='Lab-Reference'; Edition='Professional'; Captured='2026-12-23 08:30'
        Description='Lab reference image'; Version='10.0.26100.1'; ImageIndex=1; SHA256=(Get-DsHash $wim)}
    $ui=New-DmShell $state
    try {
        $ui.Form.Show()
        $ui.Form.ClientSize=New-Object Drawing.Size(1240,754)
        foreach ($page in (Get-DmPages).Keys) {
            Set-DmPage $ui $page
            [Windows.Forms.Application]::DoEvents()
            Assert-True ($ui.Grid.Rows.Count -gt 0)
            Save-DmTestWindow $ui.Form "Screens\Manager-$page"
        }
    } finally { $ui.Form.Dispose() }

    foreach ($action in 'Open','Initialize','Image','Import','Source','Driver','Alias','Bootstrap','Domain','Package','Register','Build','ISO','USB') {
        $item=switch ($action) {
            'Image' { $state.Config.Images[0] }
            'Import' { $state.Config.Images[0..1] | Select-Object ImageIndex,@{Name='ImageName';Expression={$_.Name}} }
        }
        $editor=New-DmEditor (Get-DmSpec $state $action $item)
        try {
            $editor.Show()
            $boxes=$editor.Tag.Boxes
            switch ($action) {
                'Import' { $boxes.Id.Text='Win11'; $boxes.DriverGroup.Text='Windows11'; $boxes.Indexes.SetItemChecked(0,$true) }
                'Driver' { $boxes.OperatingSystem.Text='Windows11'; $boxes.Manufacturer.Text='Lab'; $boxes.Model.Text='Notebook' }
                'Package' { $boxes.Name.Text='LAB-01' }
                'Register' { $boxes.DriverGroup.Text='Windows11' }
                'Build' { $boxes.Output.Text='D:\Builds\Lab01' }
                'ISO' { $boxes.Work.Text='D:\Builds\Lab01\WinPE'; $boxes.Destination.Text='D:\Builds\Lab01\DSDT.iso' }
                'USB' { $boxes.Work.Text='D:\Builds\Lab01\WinPE' }
            }
            [Windows.Forms.Application]::DoEvents()
            Save-DmTestWindow $editor "Screens\Editor-$action"
        } finally { $editor.Dispose() }
    }
}

Test-Case 'Deployment wizard renders in simulation and returns a preview plan' {
    Initialize-DsUI
    $timer=New-Object Windows.Forms.Timer
    $timer.Interval=120
    $timer.Tag=@{Seen=@{}; Error=$null}
    $timer.Add_Tick({
        $window=[Windows.Forms.Application]::OpenForms | Where-Object { $_.Modal -and $_.Text -like 'DSDT  |  *' } | Select-Object -First 1
        if (!$window) { return }
        $this.Stop()
        try {
            $title=$window.Text.Split('|')[-1].Trim()
            $combo=$window.Controls | Where-Object { $_ -is [Windows.Forms.ComboBox] } | Select-Object -First 1
            if ($title -eq 'Select the target disk') { $combo.SelectedIndex=0 }
            if ($title -eq 'Deployment settings') { $combo.SelectedItem='Edit settings' }
            $name=$title -replace '[^a-z0-9]+','-'
            Save-DmTestWindow $window "Screens\Wizard-$name"
            $this.Tag.Seen[$title]=$true
            if ($title -in 'Main menu','Diagnostics') { $window.CancelButton.PerformClick() }
            else { $window.AcceptButton.PerformClick() }
        } catch {
            $this.Tag.Error=$_.Exception.Message
            $window.DialogResult='Cancel'
        } finally { $this.Start() }
    })
    try {
        $timer.Start()
        Start-DsMenu -Simulation
        $sample=Read-DsJson "$root\Boot\Bootstrap.json"
        $hardware=Get-DsHardware -Simulation
        $plan=New-DsPlan (Get-DsConfig "$root\DeploymentShare") $hardware $sample $true $true $false
        Assert-True ($plan.DryRun -and $plan.Disk.Model -eq 'Simulation only')
        Assert-Rejected { & (Get-Module DSDT) { param($b,$hw) Show-DsDiagnostics $b $hw } $sample $hardware } 'Cancelled'
        $timer.Stop()
        if ($timer.Tag.Error) { throw $timer.Tag.Error }
        foreach ($title in 'Main menu','Deployment profile','Operating system and edition','Computer name',
            'Select the target disk','Deployment settings','Installed UI language','Keyboard layout','Windows time zone','Diagnostics') {
            if (!$timer.Tag.Seen[$title]) { throw "Missing $title." }
        }
        $preview=New-DsRun $true
        & (Get-Module DSDT) { param($p,$r) Invoke-DsDeployment $p $r } $plan $preview
        Assert-True ($preview.Result -eq 'PreviewOnly')
        # Reopen the progress view with the simulation result after its automatic close.
        try {
            & (Get-Module DSDT) { param($r) Show-DsProgress $r; Update-DsProgress $r } $preview
            $preview.Window.Form.Controls | Where-Object { $_.Text -eq 'Technical log' } | ForEach-Object { $_.PerformClick() }
            Save-DmTestWindow $preview.Window.Form 'Screens\Wizard-Progress'
        } finally { if ($preview.Window) { $preview.Window.Form.Dispose() } }
    } finally { $timer.Dispose(); Initialize-DsUI -Console }
}
