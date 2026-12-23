function Get-DmPages {
    [ordered]@{
        Profiles='Deployment profiles'; Images='Operating systems'; Drivers='Drivers'
        Settings='Settings'; Users='Users and permissions'; Domain='Domain join'
        Captures='Captured images'; Media='Boot media'; Logs='Logs'
    }
}

function Get-DmView($Session,[string]$Page) {
    $data=$Session.Config
    $s=$data.Settings
    $b=$Session.Boot
    $columns=@('Setting','Value')
    $empty='No entries.'
    function Row($Cells,$Detail='',$Item=$null) {
        [pscustomobject]@{Cells=[string[]]$Cells; Detail=[string]$Detail; Item=$Item}
    }
    function Display($Value,$Fallback='Not configured') {
        if ([string]$Value) { return [string]$Value }
        $Fallback
    }
    $rows=switch ($Page) {
        'Profiles' {
            $hint="Default profile   /   $($s.DefaultProfile)      -      Select a profile to inspect its Windows setup options."
            $actions=[ordered]@{New='New profile'; Edit='Edit'; Duplicate='Duplicate'; Delete='Delete'}
            $columns=@('Profile','ID','Type','Default image','Join','Drivers')
            foreach ($p in $data.Profiles) {
                $note="Name   $(Display $p.ComputerNamePattern $s.ComputerNamePattern)     /     Language   $(Display $p.Language $s.DefaultLanguage)     /     Keyboard   $(Display $p.Keyboard $s.DefaultKeyboard)     /     $(Display $p.TimeZone $s.DefaultTimeZone)"
                if ($p.Join -ne 'None') {
                    if (!$s.EnableDomainJoin) { $note+="`r`nEnable domain join before using this profile." }
                    else { $note+="`r`n$(Display $p.DomainName $s.DomainName)    $(Display $p.OU $s.DefaultOU)" }
                }
                Row @($p.Name,$p.Id,$p.Type,(Display $p.DefaultOS 'First enabled'),$p.Join,$p.Drivers) $note $p
            }
        }
        'Images' {
            $hint='Inspect licensed media, import selected indexes and control what appears in WinPE.'
            $actions=[ordered]@{Source='Import media'; Image='Edit image'; Verify='Verify share'}
            $columns=@('Image','ID','Edition','Index','Driver group','Enabled')
            $empty='No images yet. Import a licensed ISO, WIM or ESD to get started.'
            foreach ($image in $data.Images) {
                Row @($image.Name,$image.Id,$image.Edition,$image.ImageIndex,$image.DriverGroup,$image.Enabled) "$($image.Type)   /   $($image.Version)   /   $($image.ImagePath)`r`nSHA-256   $($image.SHA256)" $image
            }
        }
        'Drivers' {
            $hint='Windows packages use a driver group and model. WinPE packages are included at build time.'
            $actions=[ordered]@{Driver='Import drivers'; Alias='Assign alias'; RemoveAlias='Remove alias'}
            $columns=@('Type','Group','Detected model','Folder')
            $empty='No packages yet. Import extracted INF drivers for Windows or WinPE.'
            foreach ($driver in Get-DmDrivers $Session.Path) {
                Row @('Package',$driver.Group,'',$driver.Target) $driver.Path $driver
            }
            foreach ($alias in $s.ModelAliases.PSObject.Properties) {
                $entry=[pscustomobject]@{Group='Alias'; Id=$alias.Name; Target=$alias.Value}
                Row @('Alias','All Windows groups',$alias.Name,$alias.Value) 'Auto selection uses the matching folder in the image driver group.' $entry
            }
        }
        'Settings' {
            $hint='These defaults apply to the open deployment share. Profiles can override regional and naming options.'
            $actions=[ordered]@{Settings='Edit defaults'; Verify='Verify share'}
            foreach ($field in $s.PSObject.Properties) {
                if ($field.Name -in 'DomainName','DefaultOU','EnableDomainJoin','ModelAliases') { continue }
                $note=if ($field.Name -in 'RequireDiskConfirmation','VerifyImageIntegrity') { 'Mandatory safeguard.' }
                      else { "$($Session.Path)\Config\Settings.json" }
                Row @($field.Name,$field.Value) $note
            }
        }
        'Users' {
            $hint='WinPE sign-in settings are local to the build PC. Access checks use your current Windows connections.'
            $actions=[ordered]@{Bootstrap='Edit sign-in'; Access='Test access'; Probe='Test writes'}
            $note='Server permissions control access. Rebuild WinPE after editing sign-in settings.'
            Row @('Authentication',$b.SmbAuthentication) $note
            Row @('Deployment',(Display $b.DeploymentShare)) $note
            Row @('Logs',(Display $b.LogShare)) $note
            Row @('Captures',(Display ($b.CaptureShares -join ', '))) $note
            Row @('Offline join',(Display $b.JoinShare)) $note
            Row @('Allow console',$b.AllowConsole) $note
            if ($b.SmbAuthentication -eq 'TwoUser') {
                Row @('dsdt-admin','Publish and maintain the deployment share') 'Read, run, copy, create, write and modify deployment content.'
                Row @('dsdt-user','Install Windows, write logs and capture images') 'Read and run deployment content. Write only to authorized log and capture destinations.'
            }
        }
        'Domain' {
            $hint='Profiles select the join method. Offline packages require a restricted folder and delegated rights.'
            $actions=[ordered]@{Domain='Edit defaults'; Package='New package'}
            Row @('Domain join',$s.EnableDomainJoin) 'Enable before deploying a profile that requests domain membership.'
            Row @('Domain',(Display $s.DomainName)) 'Use an Active Directory DNS name.'
            Row @('Default OU',(Display $s.DefaultOU 'Domain default')) 'Provide the distinguished name of the organizational unit.'
            Row @('Offline package share',(Display $b.JoinShare)) 'Edit this endpoint under Users and permissions.'
            foreach ($p in $data.Profiles | Where-Object { $_.Join -ne 'None' }) {
                Row @($p.Name,$p.Join) "$(Display $p.DomainName $s.DomainName)   $(Display $p.OU $s.DefaultOU)"
            }
        }
        'Captures' {
            $hint=$Session.Captures
            $actions=[ordered]@{Register='Register WIM'; Captures='Open folder'}
            $columns=@('Capture','Edition','Captured')
            $empty='No published WIM and sidecar pairs. Choose another capture folder.'
            if (Test-Path -LiteralPath $Session.Captures -PathType Container) {
                foreach ($c in Get-DmCaptures $Session.Captures) { Row @($c.Name,$c.Edition,$c.Captured) $c.Detail $c }
            } else { $empty='Folder unavailable. Choose a capture folder.' }
        }
        'Media' {
            $hint='Build locally with the matching ADK and WinPE add-on. USB creation requires console confirmation.'
            $actions=[ordered]@{Build='Build WinPE'; ISO='Create ISO'; USB='Create USB'}
            Row @('Bootstrap',(Display $b.DeploymentShare 'Configure sign-in first')) $Session.BootFile
            Row @('Driver source',"$($Session.Path)\Drivers\WinPE") 'Review these drivers and the deployment endpoint before building.'
            Row @('BootEx',$s.UseBootEx) 'Review the certificate requirements of your target machines.'
            Row @('ISO','DSDT.iso') 'Build WinPE creates both boot files. Create ISO reuses an existing work folder.'
            Row @('PXE','boot.wim') 'Publish the exported WIM using your PXE infrastructure.'
            Row @('USB','Single-partition USB data disk') 'Formatting erases the selected drive. The original console requires typed approval.'
        }
        'Logs' {
            $hint=$Session.Logs
            $actions=[ordered]@{ReadLog='View log'; Logs='Open folder'}
            $columns=@('Computer','Status','Updated','Run ID')
            $empty='No deployment results found. Choose a folder with deployment logs.'
            if (Test-Path -LiteralPath $Session.Logs -PathType Container) {
                foreach ($r in Get-DmLogs $Session.Logs) { Row @($r.Name,$r.Status,$r.Updated,$r.Id) $r.Detail $r }
            } else { $empty='Folder unavailable. Choose a log folder.' }
        }
        default { throw "Unknown page $Page." }
    }
    @{Title=(Get-DmPages)[$Page]; Hint=$hint; Actions=$actions; Columns=$columns; Empty=$empty; Rows=@($rows)}
}

function Test-DmAction($Session,$Action,$Item) {
    if ($Session.ReadOnly -and $Action -notin 'Open','Refresh','Access','Verify','Logs','Captures','ReadLog') { return $false }
    if ($Action -in 'Edit','Duplicate','Delete','Image','RemoveAlias','Register','ReadLog' -and !$Item) { return $false }
    if ($Action -eq 'Delete' -and $Item.Id -eq $Session.Config.Settings.DefaultProfile) { return $false }
    if ($Action -eq 'RemoveAlias' -and $Item.Group -ne 'Alias') { return $false }
    if ($Action -eq 'Register' -and !$Item.Hash) { return $false }
    return $true
}
