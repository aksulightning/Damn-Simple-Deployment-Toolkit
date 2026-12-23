# Dot-source the production connection code in an isolated test scope.
# No Windows share, network drive, real credential or WinPE environment is used.
& {
    . "$PSScriptRoot\..\Modules\Network.ps1"
    . "$PSScriptRoot\..\Modules\Diagnostics.ps1"
    function Assert-DsPE {}
    function Read-DsField($Title,$Default,$Options,$Detail) {
        if ($Title -eq 'SMB account') {
            $fake.Choices++
            if ($Default -ne 'dsdt-user' -or ($Options -join ',') -ne 'dsdt-user,dsdt-admin') { throw 'Unexpected account list.' }
            if ($fake.Cancel) { throw 'Cancelled.' }
            if ($fake.Selection) { return $fake.Selection }
            return $Default
        }
        'Change SMB user'
    }
    function Get-DsConfig($Share) { [pscustomobject]@{Share=$Share} }
    function Get-PSDrive($PSProvider) { $fake.Drives.Values }
    function Read-Host($Prompt,[switch]$AsSecureString) {
        if ($AsSecureString) {
            $fake.Passwords++
            $fake.LastSecret=New-Object Security.SecureString
            $fake.LastSecret.AppendChar([char]65)
            return $fake.LastSecret
        }
        $fake.Users++
        if (!$fake.Cancel) { $fake.UserName }
    }
    function New-PSDrive($Name,$Root,$Credential,$Scope,$PSProvider,[switch]$Persist,$ErrorAction) {
        if ($Credential -isnot [pscredential] -or !$Persist -or $Scope -ne 'Global') { throw 'Invalid drive arguments.' }
        if ($Root -eq $fake.Deny) { throw 'Private provider error' }
        $fake.Drives[$Name]=[pscustomobject]@{Name=$Name;DisplayRoot=$Root;Root="$($Name):\"}
        $fake.Used[$Root]=$Credential
    }
    function Remove-PSDrive($Name,$Scope,$ErrorAction) {
        $fake.Removed+=$Name
        $fake.Drives.Remove($Name)
    }
    function Invoke-SmbFixture([scriptblock]$Body) {
        $fake=@{Drives=@{}; Used=@{}; Users=0; UserName='fixture-user'; Passwords=0; Cancel=$false; Deny=''; Removed=@(); LastSecret=$null; Choices=0; Selection=''}
        $settings=[pscustomobject]@{
            SmbAuthentication='SingleUser'; DeploymentShare='\\nas\DSDT'; LogShare='\\NAS\Logs'
            CaptureShares=@('\\nas\Captures','\\nas\Intake'); JoinShare='\\nas\Join'; AllowConsole=$false
        }
        try { & $Body } finally { Close-DsSmbSession }
    }

    Test-Case 'SMB TwoUser template is optional and defaults to the deployment operator' {
        Invoke-SmbFixture {
            $template=Read-DsJson "$PSScriptRoot\..\Boot\Bootstrap.json"
            Assert-True ($template.SmbAuthentication -eq 'SingleUser')
            $two=Read-DsJson "$PSScriptRoot\..\Boot\Bootstrap.TwoUser.json"
            Initialize-DsSmbSession $two
            $config=Open-DsConfig $two
            $run=New-DsRun $true
            Open-DsLogShare $two $run
            $drive=Connect-DsShare $two.CaptureShares[0] 'capture' -RequireDrive
            Assert-True ($config.Share -eq $two.DeploymentShare -and $run.LogShare -eq $two.LogShare -and $drive)
            Assert-True ($fake.Used[$two.DeploymentShare].UserName -eq 'dsdt-user')
            Assert-True ([object]::ReferenceEquals($fake.Used[$two.DeploymentShare],$fake.Used[$two.CaptureShares[0]]))
            Assert-True ($fake.Users -eq 0 -and $fake.Choices -eq 1 -and $fake.Passwords -eq 1)
        }
    }
    Test-Case 'SMB TwoUser switching requires a new sign-in and keeps admin access separate' {
        Invoke-SmbFixture {
            $settings.SmbAuthentication='TwoUser'
            Initialize-DsSmbSession $settings
            $null=Open-DsConfig $settings
            $operator=$fake.LastSecret
            $null=Show-DsDiagnostics $settings $null
            Assert-Rejected { $operator.Copy() } 'disposed'
            $fake.Selection='dsdt-admin'
            $null=Open-DsConfig $settings
            $null=Open-DsConfig $settings
            $null=Connect-DsShare $settings.CaptureShares[0] 'capture' -RequireDrive
            Assert-True ($fake.Used[$settings.DeploymentShare].UserName -eq 'dsdt-admin')
            Assert-True ($fake.Used[$settings.CaptureShares[0]].UserName -eq 'dsdt-admin')
            Assert-True ($fake.Passwords -eq 2 -and $fake.Choices -eq 2)
        }
    }
    Test-Case 'SMB TwoUser refuses unknown accounts, cancellations and failed admin logins' {
        Invoke-SmbFixture {
            $settings.SmbAuthentication='TwoUser'
            Initialize-DsSmbSession $settings
            $fake.Selection='somebody-else'
            Assert-Rejected { Open-DsConfig $settings } 'Choose dsdt-user'
            $fake.Cancel=$true
            Assert-Rejected { Open-DsConfig $settings } 'Cancelled'
            Assert-True ($fake.Passwords -eq 0)
            $fake.Cancel=$false
            $fake.Selection='dsdt-admin'
            $fake.Deny=$settings.DeploymentShare
            Assert-Rejected { Open-DsConfig $settings } 'Cannot connect'
            Assert-True ($script:DsSmb.Logins.Count -eq 0 -and $fake.Drives.Count -eq 0)
            $fake.Selection='dsdt-user'
            $fake.Deny=''
            $null=Open-DsConfig $settings
            Assert-True ($fake.Used[$settings.DeploymentShare].UserName -eq 'dsdt-user' -and $fake.Passwords -eq 2)
        }
    }
    Test-Case 'SMB login reused across deployment, logs, diagnostics, offline join and capture' {
        Invoke-SmbFixture {
            Initialize-DsSmbSession $settings
            $run=New-DsRun $true
            $null=Open-DsConfig $settings
            $null=Open-DsConfig $settings
            Open-DsLogShare $settings $run
            Connect-DsShare $settings.LogShare 'logging'
            Connect-DsShare $settings.JoinShare 'offline join'
            Assert-True ($fake.Drives.Count -eq 1 -and $run.LogShare -eq $settings.LogShare)
            foreach ($path in $settings.CaptureShares) {
                $letter=Connect-DsShare $path 'capture' -RequireDrive
                Assert-True ($letter -match '^[A-Z]$' -and (Connect-DsShare $path 'capture' -RequireDrive) -eq $letter)
                Assert-True ([object]::ReferenceEquals($fake.Used[$settings.DeploymentShare],$fake.Used[$path]))
            }
            Assert-True ($fake.Users -eq 1 -and $fake.Passwords -eq 1 -and $fake.Drives.Count -eq 3)
            Assert-True ((@($settings,$run) | ConvertTo-Json -Depth 8) -notmatch 'fixture-user|SecureString|PSCredential')
        }
    }
    Test-Case 'SMB refuses unconfigured paths and invalid modes before prompting' {
        Invoke-SmbFixture {
            $settings.SmbAuthentication='invalid'
            Assert-Rejected { Initialize-DsSmbSession $settings } 'SmbAuthentication'
            $settings.SmbAuthentication='SingleUser'
            Initialize-DsSmbSession $settings
            Assert-Rejected { Connect-DsShare '\\other\DSDT' } 'configured'
            Assert-Rejected { Connect-DsShare '\\nas\other' } 'configured'
            Assert-True ($fake.Users -eq 0 -and $fake.Drives.Count -eq 0)
        }
    }
    Test-Case 'SMB cancelled and failed attempts leave no login and allow retry' {
        Invoke-SmbFixture {
            Initialize-DsSmbSession $settings
            $fake.Cancel=$true
            Assert-Rejected { Open-DsConfig $settings } 'cancelled'
            Assert-True ($fake.Passwords -eq 0)
            $fake.Cancel=$false
            $fake.Deny=$settings.DeploymentShare
            Assert-Rejected { Open-DsConfig $settings } '^Cannot connect'
            Assert-True ($script:DsSmb.Logins.Count -eq 0 -and $fake.Drives.Count -eq 0)
            Assert-Rejected { $fake.LastSecret.Copy() } 'disposed'
            $fake.Deny=''
            $null=Open-DsConfig $settings
            Assert-True ($fake.Passwords -eq 2 -and $script:DsSmb.Logins.Count -eq 1)
        }
    }
    Test-Case 'SMB reuses one protected login on explicitly configured additional servers' {
        Invoke-SmbFixture {
            $settings.LogShare='\\logs\Runs'
            $settings.JoinShare='\\join\Packages'
            Initialize-DsSmbSession $settings
            $null=Open-DsConfig $settings
            $run=New-DsRun $true
            $fake.Deny=$settings.LogShare
            Open-DsLogShare $settings $run
            Assert-True (!$run.LogShare -and ($run.Lines -join '') -notmatch 'Private provider error|fixture-user')
            $fake.Deny=''
            Open-DsLogShare $settings $run
            Connect-DsShare $settings.JoinShare
            Assert-True ($fake.Passwords -eq 1 -and $fake.Drives.Count -eq 3)
            Assert-True ([object]::ReferenceEquals($fake.Used[$settings.JoinShare],$fake.Used[$settings.DeploymentShare]))
        }
    }
    Test-Case 'SMB per-server mode and legacy bootstrap keep distinct server logins' {
        foreach ($mode in 'PerServer','Legacy') {
            Invoke-SmbFixture {
                if ($mode -eq 'Legacy') { $settings.PSObject.Properties.Remove('SmbAuthentication') }
                else { $settings.SmbAuthentication=$mode }
                $settings.JoinShare='\\join\Packages'
                Initialize-DsSmbSession $settings
                $null=Open-DsConfig $settings
                Connect-DsShare $settings.LogShare
                Connect-DsShare $settings.JoinShare
                Connect-DsShare $settings.JoinShare
                Assert-True ($fake.Passwords -eq 2 -and $fake.Drives.Count -eq 2)
                Assert-True (![object]::ReferenceEquals($fake.Used[$settings.JoinShare],$fake.Used[$settings.DeploymentShare]))
            }
        }
    }
    Test-Case 'SMB account switch never adopts a pre-existing mapping to the same share' {
        Invoke-SmbFixture {
            $fake.Drives['F']=[pscustomobject]@{Name='F';DisplayRoot=$settings.DeploymentShare;Root='F:\'}
            Initialize-DsSmbSession $settings
            $null=Open-DsConfig $settings
            $previous=$fake.LastSecret
            $fake.UserName='second-fixture-user'
            $result=Show-DsDiagnostics $settings $null
            Assert-True ($result -eq 'Reconnect' -and $fake.Drives.Count -eq 1)
            Assert-Rejected { $previous.Copy() } 'disposed'
            $null=Open-DsConfig $settings
            Connect-DsShare $settings.LogShare
            Assert-True ($fake.Passwords -eq 2 -and $fake.Used[$settings.DeploymentShare].UserName -eq $fake.UserName)
            Close-DsSmbSession
            Assert-True ($fake.Drives.Count -eq 1 -and $fake.Drives.ContainsKey('F'))
        }
    }
    Test-Case 'SMB remaps a lost drive, releases secrets and preserves unrelated mappings' {
        Invoke-SmbFixture {
            $fake.Drives['F']=[pscustomobject]@{Name='F';DisplayRoot='\\existing\Keep';Root='F:\'}
            Initialize-DsSmbSession $settings
            $null=Open-DsConfig $settings
            $letter=Connect-DsShare $settings.CaptureShares[0] 'capture' -RequireDrive
            $fake.Drives[$letter].DisplayRoot='\\replacement\Keep'
            $replacement=Connect-DsShare $settings.CaptureShares[0] 'capture' -RequireDrive
            Assert-True ($letter -ne $replacement -and $fake.Passwords -eq 1)
            Close-DsSmbSession
            Close-DsSmbSession
            Assert-True ($fake.Drives.Count -eq 2 -and $fake.Drives.ContainsKey('F') -and $fake.Drives.ContainsKey($letter))
            Assert-True ($null -eq $script:DsSmb)
            Assert-Rejected { $fake.LastSecret.Copy() } 'disposed'
            Initialize-DsSmbSession $settings
            $null=Open-DsConfig $settings
            Assert-True ($fake.Passwords -eq 2)
        }
    }
}
