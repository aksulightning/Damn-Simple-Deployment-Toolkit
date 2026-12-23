<#
.SYNOPSIS
Non-destructive Windows PowerShell checks. No ADK, privileges, network or disk management required.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$root=Split-Path $PSScriptRoot -Parent
$share=Join-Path $env:TEMP "DSDT-Tests-$([guid]::NewGuid())"
$script:passed=0
$script:failed=0
function Test-Case([string]$Title,[scriptblock]$Body) {
    try { $null=& $Body; Write-Host "PASS $Title"; $script:passed++ }
    catch {
        Write-Host "FAIL $Title - $($_.Exception.Message)`n$($_.ScriptStackTrace)"
        $script:failed++
    }
}
function Assert-True($Value) { if (!$Value) { throw 'Assertion failed.' } }
function Assert-Rejected([scriptblock]$Body,[string]$Pattern) {
    try { $null=& $Body } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected rejection matching '$Pattern'."
}
try {
    Import-Module "$root\Modules\DSDT.psm1" -Force
    Initialize-DsUI -Console
    . "$PSScriptRoot\SmbSession.ps1"
    . "$PSScriptRoot\Manager.ps1"
    & "$root\Tools\Initialize-DeploymentShare.ps1" -Path $share
    $config=Get-DsConfig $share
    $hw=Get-DsHardware -Simulation
    $boot=Read-DsJson "$root\Boot\Bootstrap.json"
    $boot.DeploymentShare='\\files\DSDT$'
    Test-Case 'all scripts parse on the host' {
        foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Extension -in ".ps1",".psm1" }) {
            $errors=$null
            $null=[Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$errors)
            if ($errors) { throw "$($file.FullName) $($errors | Out-String)" }
        }
    }
    Test-Case 'configuration defaults and idempotent initialization' {
        Assert-DsBootstrap $boot
        & "$root\Tools\Initialize-DeploymentShare.ps1" -Path $share
        & "$root\Tools\Test-DeploymentShare.ps1" -Path $share
        Assert-True ($config.Profiles.Count -eq 5 -and $config.Images.Count -eq 0)
    }
    Test-Case 'invalid settings and credential fields rejected' {
        $path="$share\Config\Settings.json"
        $original=Read-DsJson $path
        try {
            $copy=Read-DsJson $path
            $copy.RequireDiskConfirmation=$false
            Save-DsJson $path $copy
            Assert-Rejected { Get-DsConfig $share } 'mandatory'
            $copy | Add-Member NoteProperty Password 'example'
            Save-DsJson $path $copy
            Assert-Rejected { Get-DsConfig $share } 'Unexpected'
        } finally { Save-DsJson $path $original }
    }
    Test-Case 'bootstrap rejects local or mixed permission roots' {
        $b=Read-DsJson "$root\Boot\Bootstrap.json"
        $b.DeploymentShare='D:\Temp'
        Assert-Rejected { Assert-DsBootstrap $b } 'UNC'
        $b.DeploymentShare=$boot.DeploymentShare
        $b.LogShare=$boot.DeploymentShare
        Assert-Rejected { Assert-DsBootstrap $b } 'UNC'
    }
    Test-Case 'names preserve serial suffix and reject unsafe input' {
        Assert-True ((Get-DsName 'PC-%SERIAL%' 'AB 1234-56789012') -eq 'PC-123456789012')
        foreach ($bad in '123','-abc','abc-','abcdefghijklmnop','bad name') { Assert-Rejected { Assert-DsName $bad } 'computer name' }
        Assert-DsName 'LAB-123'
    }
    Test-Case 'WIM index exact match, duplicate and absent' {
        $x=@(@{ImageIndex=2},@{ImageIndex=4})
        Assert-True ((Get-DsIndex $x 4).ImageIndex -eq 4)
        Assert-Rejected { Get-DsIndex $x 1 } 'missing'
        Assert-Rejected { Get-DsIndex ($x+$x) 2 } 'ambiguous'
    }
    Test-Case 'SHA-256 detects a changed file' {
        $path="$share\sample.bin"
        [IO.File]::WriteAllText($path,'abc')
        $expected='ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
        Assert-DsHash $path $expected
        Assert-DsHash $path $expected (New-DsRun $true)
        [IO.File]::AppendAllText($path,'x')
        Assert-Rejected { Assert-DsHash $path $expected } 'mismatch'
    }
    Test-Case 'driver normalization, alias, missing and manual selection' {
        $local=Get-DsConfig $share
        $folder="$share\Drivers\Lab\example\model"
        $null=New-Item $folder -ItemType Directory -Force
        Set-Content "$folder\example.inf" '[Version]'
        $image=@{DriverGroup='Lab'}
        Assert-Rejected { Resolve-DsDriver $local $image $hw Auto } 'No INF'
        $local.Settings.ModelAliases | Add-Member NoteProperty 'example/lab-vm' 'example\model'
        Assert-True ((Resolve-DsDriver $local $image $hw Auto) -eq $folder)
        Assert-True ((Resolve-DsDriver $local $image $hw 'example\model') -eq $folder)
        Assert-True ($null -eq (Resolve-DsDriver $local $image $hw None))
        Assert-Rejected { Resolve-DsDriver $local $image $hw '..\bad' } 'Invalid'
    }
    Test-Case 'GPT command generation has dynamic disk and volume identities' {
        $layout=New-DsLayout 12 @('L','P','Q') 2048
        Assert-True ($layout -match 'select disk 12' -and $layout -match 'assign letter=P' -and $layout -match 'size=300' -and $layout -match 'minimum=2048')
        Assert-Rejected { New-DsLayout 5 @('L','P','L') 2048 } 'layout'
        Assert-Rejected { New-DsLayout 5 @('L','P','Q') 0 } 'layout'
    }
    Test-Case 'disk identity, bus, capacity, partitions and protection' {
        $d=@{Number=3;Identity='abc';Size=90GB;Serial='s1';Model='lab';Bus='SCSI';Path='path';Partitions='empty';Protected=$false}
        Assert-True (Test-DsTarget $d @($d) 64GB)
        Assert-True (!(Test-DsTarget $d @($d,$d) 64GB))
        Assert-True (!(Test-DsTarget $d @($d) 100GB))
        foreach ($key in 'Number','Serial','Identity','Partitions','Path') {
            $copy=$d.Clone()
            $copy[$key]='42'
            Assert-True (!(Test-DsTarget $d @($copy) 64GB))
        }
        $d.Protected=$true
        Assert-True (!(Test-DsTarget $d @($d) 64GB))
        $d.Protected=$false
        $d.Bus='USB'
        Assert-True (!(Test-DsTarget $d @($d) 64GB))
    }
    Test-Case 'WinPE regional selections reach the Windows answer file as locale tags and zone IDs' {
        $plan=New-DsPlan $config $hw $boot $true $false $true
        $picked=& (Get-Module DSDT) {
            # Simulate GUI selection without needing an interactive WinPE desktop.
            function Read-DsField($Title,$Default,$Options,$Detail) {
                if (!$Options) { return $Default }
                if ($Default -notin $Options) { throw 'Missing selected regional option.' }
                if ($Title -eq 'Zone') { return $Default }
                $Options | Where-Object { $_.EndsWith("[$Title]") } | Select-Object -First 1
            }
            $old=$script:Forms
            try {
                $script:Forms=$true
                Read-DsRegionalOption Language 'fi-FI' 'en-US'
                Read-DsRegionalOption Keyboard 'en-GB' 'fi-FI'
                Read-DsRegionalOption TimeZone 'Zone' 'FLE Standard Time'
                $script:Forms=$false
                Read-DsRegionalOption Language 'Console' 'en-US'
            } finally { $script:Forms=$old }
        }
        Assert-True (($picked -join '|') -ceq 'fi-FI|en-GB|FLE Standard Time|en-US')
        $plan.Language=$picked[0]; $plan.Keyboard=$picked[1]; $plan.TimeZone=$picked[2]
        $xml=(New-DsAnswer $plan).OuterXml
        Assert-True ($xml.Contains('<UILanguage>fi-FI</UILanguage>') -and $xml.Contains('<InputLocale>en-GB</InputLocale>') -and
            $xml.Contains('<TimeZone>FLE Standard Time</TimeZone>'))
    }
    Test-Case 'client and server answers, trusted template pinning' {
        $plan=New-DsPlan $config $hw $boot $true $false $true
        foreach ($kind in 'Client','Server') {
            $plan.Image.Type=$kind
            $answer=New-DsAnswer $plan
            Assert-True ($answer.OuterXml -match '<ComputerName>PC-SIM1234</ComputerName>' -and $answer.OuterXml -notmatch 'Password')
        }
        $file="$share\Templates\Server-Unattend.xml"
        Add-Content $file '<!-- changed -->'
        Assert-Rejected { New-DsAnswer $plan } 'mismatch'
    }
    Test-Case 'redaction covers whitespace, JSON and URL forms' {
        foreach ($msg in 'Password="test secret"','{"Password":"test"}','Authorization: test','https://user:test@example.com') {
            Assert-True ((Protect-DsText $msg) -notmatch 'test')
        }
    }
    Test-Case 'stage transitions and stop on error' {
        $run=New-DsRun $true
        Invoke-DsStage $run 'First' { }
        Assert-Rejected { Invoke-DsStage $run 'First' { } } 'transition'
        Assert-Rejected { Invoke-DsStage $run 'Second' { throw 'Test failure' } } 'Test failure'
        Assert-True ($run.Tasks.First -eq 'Done' -and $run.Tasks.Second -eq 'Failed' -and $run.Result -eq 'Failed')
        Assert-Rejected { Invoke-DsStage $run 'Third' { } } 'transition'
    }
    Test-Case 'external command failure propagates and simulation blocks it' {
        Assert-Rejected { Invoke-DsNative $env:ComSpec @('/d','/c','exit 7') } 'exit 7'
        Assert-Rejected { Invoke-DsNative $env:ComSpec @('/d','/c','exit 0') (New-DsRun $true) } 'forbidden'
    }
    Test-Case 'capture rejects source, traversal, loopback, overwrite and low space' {
        $dest='\\capture\Drop$\ref.wim'
        Assert-DsDestination 'D:\' $dest 1024 4096 $false
        foreach ($invalid in 'D:\ref.wim','\\localhost\drop\ref.wim','\\capture\drop\..\ref.wim') {
            Assert-Rejected { Assert-DsDestination 'D:\' $invalid 1 4 $false } 'remote'
        }
        Assert-Rejected { Assert-DsDestination 'D:\' $dest 1 4 $true } 'exists'
        Assert-Rejected { Assert-DsDestination 'D:\' $dest 5 4 $false } 'space'
    }
    Test-Case 'workstation cannot start live operations' {
        Assert-Rejected { Assert-DsPE } 'WinPE'
        Assert-Rejected { & "$root\Boot\Start-DSDT.ps1" -NonInteractive } 'simulation'
    }
    Test-Case 'end-to-end noninteractive simulation is memory only' {
        $run=& "$root\Boot\Start-DSDT.ps1" -Simulation -Console -NonInteractive
        Assert-True ($run.Result -eq 'PreviewOnly' -and !$run.Dir -and $run.Tasks['Partition GPT'] -eq 'Planned')
    }
    Test-Case 'Windows 11 platform requirements fail closed' {
        $image=@{Type='Client';Version='10.0.26100.0'}
        $machine=Get-DsHardware -Simulation
        Assert-DsHardware $machine $image
        foreach ($field in 'SecureBoot','Tpm2','Cores','MemoryGiB') {
            $bad=Get-DsHardware -Simulation
            $bad.$field=0
            Assert-Rejected { Assert-DsHardware $bad $image } 'Windows 11|Insufficient'
        }
    }
    Test-Case 'stage preserves the operator-selected image name' {
        $name='Corporate-Reference'
        $run=New-DsRun $true
        $captured=Invoke-DsStage $run 'Capture' { $name }
        Assert-True ($captured -eq 'Corporate-Reference')
    }
    Test-Case 'offline membership intent requires opt-in and a valid OU' {
        $p=New-DsPlan (Get-DsConfig $share) $hw $boot $true $false $true
        $p.Join='Offline'
        $p.Domain='corp.example.com'
        $p.OU='OU=Lab,DC=corp,DC=example,DC=com'
        Assert-Rejected { Assert-DsDomain $p } 'EnableDomainJoin'
        $p.Config.Settings.EnableDomainJoin=$true
        Assert-DsDomain $p
        $p.OU='malformed'
        Assert-Rejected { Assert-DsDomain $p } 'distinguished'
    }
    Test-Case 'local log persistence with terminal state and safe text' {
        $live=New-DsRun
        try {
            $live.Local="$share\Logs\local"
            Write-DsLog $live 'pwd=sensitive-value' WARNING
            Save-DsRun $live 'AwaitingWindowsSetup'
            Assert-True ((Read-DsJson "$($live.Local)\DeploymentResult.json").Status -eq 'AwaitingWindowsSetup')
            Assert-True ((Get-Content "$($live.Local)\Deployment.log" -Raw) -notmatch 'sensitive-value')
        } finally { Remove-Item -LiteralPath $live.Dir -Recurse -Force }
    }
    if ($env:GITHUB_ACTIONS -eq 'true') {
        Test-Case 'Windows Forms controls instantiate on the Windows runner' {
            Add-Type -AssemblyName System.Windows.Forms,System.Drawing
            $form=New-DsForm 'Smoke test'
            try {
                $c=New-DsControl $form Button 'Deploy Windows' 24 240 812 46
                Assert-True ($c.Text -eq 'Deploy Windows' -and $form.ClientSize.Width -le 1024)
            } finally { $form.Dispose() }
        }
        Test-Case 'DISM round trip using only disposable text files' {
            $src="$share\sample"
            $dest="$share\restored"
            $null=New-Item $src,$dest -ItemType Directory
            Set-Content "$src\sample.txt" 'fixture'
            $wim="$share\fixture.wim"
            $copy="$share\export.wim"
            Invoke-DsNative dism.exe @('/Capture-Image',"/ImageFile:$wim","/CaptureDir:$src",'/Name:Sample','/Verify','/CheckIntegrity')
            $info=Get-DsIndex @(Get-WindowsImage -ImagePath $wim) 1
            Assert-True ($info.ImageName -eq 'Sample')
            & {
                . "$root\Manager\Store.ps1"
                . "$root\Manager\Actions.ps1"
                $state=@{ReadOnly=$false; BootFile="$share\Bootstrap.local.json"}
                Open-DmShare $state $share
                $media=Invoke-DmTool $state Media @{Source=$wim; List=$true}
                Assert-True ($media.Output.Count -eq 1 -and $media.Output[0].ImageName -eq 'Sample')
            }
            $null=Export-WindowsImage -SourceImagePath $wim -SourceIndex 1 -DestinationImagePath $copy -CompressionType Max -CheckIntegrity -ErrorAction Stop
            Invoke-DsNative dism.exe @('/Apply-Image',"/ImageFile:$copy",'/Index:1',"/ApplyDir:$dest",'/Verify','/CheckIntegrity')
            Assert-DsHash "$dest\sample.txt" (Get-DsHash "$src\sample.txt")
        }
        Test-Case 'release archive contains scripts and no local data' {
            $null=& "$root\Build\New-SourcePackage.ps1" -Destination "$share\dist"
            $zip=Get-ChildItem "$share\dist\*.zip"
            Expand-Archive -LiteralPath $zip.FullName -DestinationPath "$share\package"
            foreach ($path in 'Manager\Start-DSDTManager.ps1','Manager\Shell.ps1','Manager\Store.ps1','Manager\Actions.ps1',
                'Manager\Fields.ps1','Manager\Views.ps1','Manager\Controls.ps1','Boot\Start-DSDT.ps1','Boot\Startnet.cmd','Modules\DSDT.psm1','Docs\QuickStart.md',
                'Boot\Bootstrap.TwoUser.json','Samba\dsdt.conf','Samba\Prepare-Directories.sh','Tests\Test-Samba.sh','Tests\Samba.Dockerfile',
                'Docs\Manager.md','Docs\TwoUser.md','Docs\JoinAndCapture.md','Docs\Operations.md','Docs\Troubleshooting.md','Docs\Validation.md','TASKS.md','CHANGELOG.md',
                'DeploymentShare\Config\Settings.json','DeploymentShare\Templates\Server-Unattend.xml') {
                if (!(Test-Path -LiteralPath "$share\package\DSDT\$path")) { throw "Missing $path in release archive." }
            }
            $forbidden=@(Get-ChildItem "$share\package" -File -Recurse | Where-Object { $_.Extension -in '.wim','.iso','.odj','.esd','.pfx','.log' })
            Assert-True ($forbidden.Count -eq 0)
            $packaged=& "$share\package\DSDT\Boot\Start-DSDT.ps1" -Simulation -NonInteractive
            Assert-True ($packaged.Result -eq 'PreviewOnly')
            Assert-True (!(Test-Path "$share\package\DSDT\Boot\Bootstrap.local.json"))
        }
    }
    Write-Output "$script:passed passed, $script:failed failed"
    if ($script:failed) { throw 'One or more DSDT tests failed.' }
} finally { if (Test-Path -LiteralPath $share) { Remove-Item -LiteralPath $share -Recurse -Force } }
