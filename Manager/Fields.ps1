# Describe the editable fields separately from their Windows Forms controls.
function Get-DmSpec($Session,$Action,$Item=$null) {
    $s=$Session.Config.Settings
    $boot=$Session.Boot
    $outDir=[IO.Path]::GetFullPath("$PSScriptRoot\..\out")
    $title=$Action
    $accept='Save'
    $hint=''
    function Field($Key,$Label,$Value='',$Kind='Text',$Options=@()) {
        [pscustomobject]@{Key=$Key; Label=$Label; Value=$Value; Kind=$Kind; Options=$Options}
    }
    $fields=switch ($Action) {
        'Open' {
            $title='Open deployment share'; $accept='Open'
            $hint='Choose an existing deployment folder or enter a UNC path. Boot settings stay on this PC.'
            Field Path 'Deployment folder' $Session.Path Folder
        }
        'Initialize' {
            $title='Create deployment share'; $accept='Create'
            $hint='Choose a new folder or empty share. Manager copies the bundled configuration and templates. Set SMB permissions separately.'
            Field Path 'New folder' '' Folder
        }
        { $_ -in 'Logs','Captures' } {
            $title="Open $Action folder"; $accept='Open'
            $hint='Use a folder or share root. This changes only the current view.'
            if ($Action -eq 'Captures' -and $boot.CaptureShares.Count) {
                Field Path 'Capture folder' $Session.Captures Suggest $boot.CaptureShares
            } else { Field Path 'Folder' $Session.$Action Folder }
        }
        { $_ -in 'Edit','New','Duplicate' } {
            $title="$Action deployment profile"
            $hint='"Use default" follows Settings. Choose a language installed in the Windows image.'
            if ($Action -eq 'New') { $p=New-DmProfile } else { $p=Copy-DmObject $Item }
            if ($Action -eq 'Duplicate') { $p.Id=''; $p.Name+=' (copy)' }
            $kind=if ($Action -eq 'Edit') { 'Fixed' } else { 'Text' }
            Field Id 'Profile ID' $p.Id $kind
            Field Name 'Display name' $p.Name
            Field Type 'Windows type' $p.Type Choice @('Any','Client','Server')
            $images=@('')+@($Session.Config.Images | Where-Object { $_.Enabled } | ForEach-Object { $_.Id })
            Field DefaultOS 'Default image' $p.DefaultOS Choice $images
            Field ComputerNamePattern 'Name pattern' $p.ComputerNamePattern
            Field Drivers 'Drivers' $p.Drivers Suggest @('Auto','None')
            Field Join 'Domain join' $p.Join Choice @('None','Interactive','Offline')
            Field DomainName 'Domain DNS name' $p.DomainName
            Field OU 'OU distinguished name' $p.OU
            Field Language 'Language' $p.Language Regional @(Get-DsRegionalOptions Language $p.Language $s.DefaultLanguage)
            Field Keyboard 'Keyboard' $p.Keyboard Regional @(Get-DsRegionalOptions Keyboard $p.Keyboard $s.DefaultKeyboard)
            Field TimeZone 'Windows time zone' $p.TimeZone Regional @(Get-DsRegionalOptions TimeZone $p.TimeZone $s.DefaultTimeZone)
        }
        'Settings' {
            $title='Deployment defaults'
            $hint='Use %SERIAL% for hardware-based naming. Image integrity and disk confirmation always stay on.'
            Field DefaultProfile 'Default profile' $s.DefaultProfile Choice @($Session.Config.Profiles | ForEach-Object { $_.Id })
            Field ComputerNamePattern 'Name pattern' $s.ComputerNamePattern
            Field DefaultLanguage 'Language' $s.DefaultLanguage Regional @(Get-DsRegionalOptions Language $s.DefaultLanguage)
            Field DefaultKeyboard 'Keyboard' $s.DefaultKeyboard Regional @(Get-DsRegionalOptions Keyboard $s.DefaultKeyboard)
            Field DefaultTimeZone 'Windows time zone' $s.DefaultTimeZone Regional @(Get-DsRegionalOptions TimeZone $s.DefaultTimeZone)
            Field MinimumDiskGiB 'Minimum disk (GiB)' $s.MinimumDiskGiB Number
            Field RecoveryMiB 'Recovery size (MiB)' $s.RecoveryMiB Number
            Field EnableDriverInjection 'Inject drivers' $s.EnableDriverInjection Check
            Field EnableImageCapture 'Allow image capture' $s.EnableImageCapture Check
            Field EnableDebugLogging 'Debug logging' $s.EnableDebugLogging Check
            Field UseBootEx 'Use BootEx by default' $s.UseBootEx Check
        }
        'Bootstrap' {
            $title='WinPE sign-in and shares'
            $hint='Saves Boot\Bootstrap.local.json on this PC. Enter separate UNC roots and rebuild WinPE to apply. No passwords are saved.'
            Field SmbAuthentication 'Authentication' $boot.SmbAuthentication Choice @('SingleUser','PerServer','TwoUser')
            $deployment=$boot.DeploymentShare
            if (!$deployment -and $Session.Path.TrimEnd('\') -match '^\\\\[^\\]+\\[^\\]+$') {
                $deployment=$Session.Path.TrimEnd('\')
            }
            Field DeploymentShare 'Deployment share' $deployment
            Field LogShare 'Log share' $boot.LogShare
            Field CaptureShares 'Captures (one per line)' ($boot.CaptureShares -join [Environment]::NewLine) Lines
            Field JoinShare 'Offline join share' $boot.JoinShare
            Field AllowConsole 'Allow WinPE console' $boot.AllowConsole Check
        }
        'Domain' {
            $title='Domain join defaults'
            $hint='Select Interactive or Offline on individual profiles. Leave the domain empty to supply it per profile.'
            Field EnableDomainJoin 'Enable domain join' $s.EnableDomainJoin Check
            Field DomainName 'Domain DNS name' $s.DomainName
            Field DefaultOU 'OU distinguished name' $s.DefaultOU
        }
        'Package' {
            $title='Provision offline join package'; $accept='Review'
            $hint='Creates a machine account using your delegated rights. Store the package in a restricted location.'
            Field Name 'Computer name'
            Field Domain 'Domain DNS name' $s.DomainName
            Field OU 'OU distinguished name' $s.DefaultOU
            Field Path 'Restricted folder' $boot.JoinShare Folder
        }
        'Image' {
            $title="Edit image $($Item.Id)"
            $hint="$($Item.Name)   |   $($Item.Edition)   |   Index $($Item.ImageIndex)"
            Field Enabled 'Show in WinPE' $Item.Enabled Check
            Field DriverGroup 'Driver group' $Item.DriverGroup
        }
        'Source' {
            $title='Inspect installation media'; $accept='List indexes'
            $hint='Select a trusted ISO, WIM or supported ESD. Choose editions in the next step.'
            Field Source 'Installation media' '' File
        }
        'Import' {
            $title='Import operating system'; $accept='Import'
            $hint='Choose at least one source index. Exported indexes receive new numbers in the destination WIM.'
            Field Id 'New image ID'
            Field DriverGroup 'Driver group'
            Field Indexes 'Editions to import' '' Indexes $Item
        }
        'Driver' {
            $title='Import driver package'; $accept='Import'
            $hint='Use a trusted extracted INF folder. WinPE Network and Storage packages ignore Windows group, manufacturer and model.'
            Field Source 'Driver folder' '' Folder
            Field Target 'Target' 'Windows' Choice @('Windows','Network','Storage')
            Field OperatingSystem 'Windows driver group' '' Suggest @($Session.Config.Images | ForEach-Object { $_.DriverGroup } | Sort-Object -Unique)
            Field Manufacturer 'Manufacturer'
            Field Model 'Model'
        }
        'Alias' {
            $title='Assign model alias'
            $hint='Auto selection maps the detected manufacturer and model to this relative folder in each image driver group.'
            $target=if ($Item -and $Item.Group -ne 'WinPE') { $Item.Target } else { '' }
            Field Manufacturer 'Detected manufacturer'
            Field Model 'Detected model'
            Field Target 'Folder (make\model)' $target
        }
        'Register' {
            $title='Register captured image'; $accept='Review'
            $hint='Review the publisher and checksum separately. Registration verifies the WIM against its sidecar and imports index 1.'
            Field DriverGroup 'Driver group'
        }
        'Build' {
            $title='Build WinPE'; $accept='Build'
            $hint='Create a WinPE tree, DSDT.iso and PXE boot.wim in a new local directory. Requires an elevated shell and the ADK.'
            Field Output 'New output directory' $outDir Folder
            Field BootEx 'Use BootEx' $s.UseBootEx Check
        }
        'ISO' {
            $title='Create ISO'; $accept='Create ISO'
            $hint='Use an existing WinPE work folder and a new ISO filename.'
            Field Work 'WinPE work folder' "$outDir\WinPE" Folder
            Field Destination 'New ISO file' "$outDir\DSDT.iso" SaveISO
            Field BootEx 'Use BootEx' $s.UseBootEx Check
        }
        'USB' {
            $title='Create USB media'; $accept='Review'
            $hint='Formatting erases the entire selected USB drive. Verify the device and type the confirmation in the original PowerShell console.'
            Field Work 'WinPE work folder' "$outDir\WinPE" Folder
            Field DriveLetter 'USB letter (e.g. E)'
            Field BootEx 'Use BootEx' $s.UseBootEx Check
        }
        default { throw "Unknown form $Action." }
    }
    [pscustomobject]@{Title=$title; Hint=$hint; Accept=$accept; Fields=@($fields)}
}
