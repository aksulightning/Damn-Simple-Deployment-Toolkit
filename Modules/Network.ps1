# Private to the running WinPE menu. Never put this state in the boot object or a run record.
$script:DsSmb=$null

function Initialize-DsSmbSession($Boot) {
    Assert-DsPE
    Assert-DsBootstrap $Boot
    if ($script:DsSmb) { throw 'An SMB session is already active.' }
    $roots=@($Boot.DeploymentShare,$Boot.LogShare,$Boot.JoinShare)+$Boot.CaptureShares
    $mode=if ($Boot.PSObject.Properties['SmbAuthentication']) { $Boot.SmbAuthentication } else { 'PerServer' }
    $script:DsSmb=@{
        Roots=@($roots | Where-Object { $_ })
        Mode=$mode
        Logins=@{}
        Drives=@{}
    }
}

function Get-DsShareDrive([string]$Path) {
    Get-PSDrive -PSProvider FileSystem | Where-Object {
        $_.Name -match '^[A-Za-z]$' -and ($_.DisplayRoot -eq $Path -or $_.Root -eq $Path)
    }
}

function Get-DsOwnedDrive([string]$Path) {
    $letter=$script:DsSmb.Drives[$Path]
    if ($letter) {
        Get-DsShareDrive $Path | Where-Object { $_.Name -eq $letter } | Select-Object -First 1
    }
}

function Close-DsSmbSession {
    if (!$script:DsSmb) { return }
    $session=$script:DsSmb
    foreach ($login in $session.Logins.Values) { $login.Password.Dispose() }
    $session.Logins.Clear()
    # Never remove a technician's mapping, including a reassigned drive letter.
    foreach ($entry in $session.Drives.GetEnumerator()) {
        try {
            if (Get-DsOwnedDrive $entry.Key) {
                Remove-PSDrive -Name $entry.Value -Scope Global -ErrorAction Stop
            }
        } catch { Write-Warning "Could not disconnect DSDT drive $($entry.Value). Restart WinPE before handing off this machine." }
    }
    $script:DsSmb=$null
}

function Connect-DsShare([string]$Path,[string]$Purpose='deployment',[switch]$RequireDrive) {
    Assert-DsPE
    if (!$Path) { throw "No $Purpose share configured on boot media." }
    $session=$script:DsSmb
    if (!$session -or $Path -notin $session.Roots) { throw 'Only configured boot media shares can use the SMB session.' }
    $server=$Path.Split('\')[2]
    $key=if ($session.Mode -eq 'PerServer') { $server } else { '*' }
    $login=$session.Logins[$key]

    # A drive created outside this session might belong to a different user.
    # Ask Windows to establish our own mapping if we don't own one already.
    $existing=Get-DsOwnedDrive $Path
    if ($existing) {
        if ($RequireDrive) { return $existing.Name }
        return
    }

    # The Windows redirector can open the other UNC paths on an authenticated
    # server directly. A drop folder need not grant directory listing rights.
    if (!$RequireDrive -and $login) {
        foreach ($root in $session.Drives.Keys) {
            if ($root.Split('\')[2] -ne $server) { continue }
            if (Get-DsOwnedDrive $root) { return }
        }
    }

    $letter=Get-DsFreeLetter
    $secret=$null
    try {
        if (!$login) {
            $targets=if ($session.Mode -ne 'PerServer') {
                ($session.Roots | ForEach-Object { $_.Split('\')[2] } | Sort-Object -Unique) -join ', '
            } else { $server }
            if ($session.Mode -eq 'TwoUser') {
                # Select one identity for this session. Samba enforces the share permissions.
                $accounts=@('dsdt-user','dsdt-admin')
                $detail="Servers  $targets`n`ndsdt-user    Deploy Windows, save logs and capture images.`ndsdt-admin    Also publish images and manage deployment files.`n`nEnter the password at the console after choosing an account."
                $user=Read-DsField 'SMB account' $accounts[0] $accounts $detail
                if ($user -notin $accounts) { throw 'Choose dsdt-user or dsdt-admin.' }
            } else {
                $user=Read-Host "SMB sign-in for $targets. Enter user or DOMAIN\user (Enter cancels)"
                if ([string]::IsNullOrWhiteSpace($user)) { throw 'Connection cancelled.' }
            }
            $secret=Read-Host 'Password' -AsSecureString
            $login=[pscredential]::new($user,$secret)
        }
        try {
            # Native tools need a Windows mapping. Use the same identity for
            # extra capture drives and first use of other trusted servers.
            $null=New-PSDrive -Name $letter -PSProvider FileSystem -Root $Path -Credential $login -Scope Global -Persist -ErrorAction Stop
        } catch {
            throw "Cannot connect to $Path. Check DNS and share permissions. Use Diagnostics > Change SMB user to sign in again."
        }
        $session.Drives[$Path]=$letter
        $session.Logins[$key]=$login
        $secret=$null
        if ($RequireDrive) { return $letter }
    } finally {
        # Only a successfully mapped connection retains a protected credential.
        if ($secret) { $secret.Dispose() }
    }
}

function Get-DsFreeLetter {
    $used=@(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name })
    $used+=@([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0,1) })
    foreach ($i in 90..68) {
        $letter=[string][char]$i
        if ($letter -notin $used) { return $letter }
    }
    throw 'No available drive letter.'
}

function Open-DsConfig($Boot) {
    Connect-DsShare $Boot.DeploymentShare
    Get-DsConfig $Boot.DeploymentShare
}

function Open-DsLogShare($Boot,$Run) {
    if (!$Boot.LogShare) { return }
    try {
        Connect-DsShare $Boot.LogShare 'logging'
        $Run.LogShare=$Boot.LogShare
    } catch { Write-DsLog $Run 'Log share unavailable. Using local logs.' WARNING }
}
