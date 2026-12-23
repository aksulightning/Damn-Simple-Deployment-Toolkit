function Get-DsBootReport {
    Assert-DsPE
    $capabilities=[ordered]@{
        WindowsPE=[Environment]::OSVersion.Version.ToString()
        PowerShell=$PSVersionTable.PSVersion.ToString()
        Interface=if ($script:Forms) { 'Forms probe passed' } else { 'Console active' }
        BootType=(Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Control').GetValue('PEBootType','Unknown')
    }
    foreach ($tool in 'Get-CimInstance','Get-Disk','Get-Volume','Get-Partition','Get-WindowsImage',
        'dism.exe','diskpart.exe','bcdboot.exe','netsh.exe','wpeutil.exe') {
        $capabilities[$tool]=[bool](Get-Command $tool -ErrorAction SilentlyContinue)
    }
    foreach ($provider in @(
        @{Namespace='root\CIMV2\Security\MicrosoftVolumeEncryption'; Name='Win32_EncryptableVolume'},
        @{Namespace='root\CIMV2\Security\MicrosoftTpm'; Name='Win32_Tpm'}
    )) {
        try {
            $null=Get-CimClass -Namespace $provider.Namespace -ClassName $provider.Name -ErrorAction Stop
            $capabilities[$provider.Name]=$true
        } catch { $capabilities[$provider.Name]=$false }
    }
    [pscustomobject]$capabilities
}

function Show-DsDiagnostics($Boot,$Hardware) {
    $items=@('Hardware','WinPE capabilities','Network','Renew DHCP','Static IPv4','Reconnect share','Change SMB user','DNS lookup','Disks and partitions',
        'Windows installations','Inspect WIM','View logs','Export diagnostics','Restart','Shutdown','Return')
    if ($Boot.AllowConsole) { $items+='PowerShell console' }
    $action=Read-DsField 'Diagnostics' 'Hardware' $items 'Choose a diagnostic action.'
    switch ($action) {
        'WinPE capabilities' { Show-DsMessage (Get-DsBootReport | Format-List | Out-String) }
        'Hardware' { Show-DsMessage ($Hardware | Format-List | Out-String) }
        'Network' { Invoke-DsNative ipconfig.exe @('/all') -Display; [void](Read-Host 'Enter to return') }
        'Renew DHCP' { Invoke-DsNative ipconfig.exe @('/renew') -Display }
        'Static IPv4' {
            $nics=@(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.NetConnectionID } | ForEach-Object { $_.NetConnectionID })
            if (!$nics.Count) { throw 'No adapters. Check WinPE drivers.' }
            $nic=Read-DsField 'Adapter' '' $nics 'Select an interface.'
            $values=foreach ($field in 'Address','Subnet mask','Gateway','DNS server') {
                $addr=[ipaddress](Read-DsField $field)
                if ($addr.AddressFamily -ne 'InterNetwork') { throw 'IPv4 required.' }
                $addr.IPAddressToString
            }
            Invoke-DsNative netsh.exe @('interface','ipv4','set','address',"name=$nic",'static',$values[0],$values[1],$values[2])
            Invoke-DsNative netsh.exe @('interface','ipv4','set','dnsservers',"name=$nic",'static',$values[3])
        }
        'Reconnect share' { return 'Reconnect' }
        'Change SMB user' {
            Close-DsSmbSession
            Initialize-DsSmbSession $Boot
            return 'Reconnect'
        }
        'DNS lookup' { Show-DsMessage ([Net.Dns]::GetHostAddresses((Read-DsField 'DNS name')) -join "`n") }
        'Disks and partitions' { Show-DsMessage ((Get-Disk | Format-Table | Out-String)+(Get-Partition | Format-Table | Out-String)) }
        'Windows installations' { Show-DsMessage (@(Get-DsInstallations) -join "`n") }
        'Inspect WIM' { Show-DsMessage (Get-WindowsImage -ImagePath (Read-DsField 'WIM path') | Format-Table | Out-String) }
        'View logs' {
            $logs=@(Get-ChildItem "$env:TEMP\DSDT\*\Deployment.log" -File | ForEach-Object { $_.FullName })
            if (!$logs.Count) { throw 'No logs in this PE session.' }
            $log=Read-DsField 'Open log' '' $logs 'Select a run.'
            Show-DsMessage (Get-Content -LiteralPath $log -Raw -Encoding UTF8)
        }
        'Export diagnostics' {
            Connect-DsShare $Boot.LogShare 'logging'
            $dest="$($Boot.LogShare)\Diagnostics\$([guid]::NewGuid())"
            [void][IO.Directory]::CreateDirectory($dest)
            Save-DsJson "$dest\Hardware.json" $Hardware
            Save-DsJson "$dest\WinPE.json" (Get-DsBootReport)
            Get-Disk | Format-List | Out-File "$dest\Disks.txt"
            Get-Partition | Format-List | Out-File "$dest\Partitions.txt"
            if (Test-Path "$env:TEMP\DSDT") { Copy-Item "$env:TEMP\DSDT" $dest -Recurse }
            Show-DsMessage "Saved to $dest"
        }
        'PowerShell console' {
            if (!$Boot.AllowConsole) { throw 'Console disabled on this media.' }
            & powershell.exe -NoProfile
            if ($LASTEXITCODE -ne 0) { throw "Shell returned $LASTEXITCODE" }
        }
        { $_ -in 'Restart','Shutdown' } {
            if ((Read-DsField "$action now?" 'No' @('No','Yes')) -eq 'Yes') {
                if ($action -eq 'Restart') { $action='Reboot' }
                Invoke-DsPower $action $Boot
            }
        }
    }
}
