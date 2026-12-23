function Connect-DsShare([string]$Path,[string]$Purpose='deployment',[switch]$WriteOnly) {
    Assert-DsPE
    if (!$Path) { throw "No $Purpose share configured on boot media." }
    $existing=Get-PSDrive -PSProvider FileSystem | Where-Object { $_.DisplayRoot -eq $Path -or $_.Root -eq $Path }
    if ($existing -and (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return }
    if (!$WriteOnly -and (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return }
    # New-PSDrive with Persist sets up the SMB connection without a password in argv.
    $user=Read-Host "Connect to $Purpose share $Path. Enter DOMAIN\user or press Enter to cancel"
    if (!$user) { throw 'Connection cancelled.' }
    $secret=Read-Host 'Password' -AsSecureString
    $cred=[pscredential]::new($user,$secret)
    $letter=Get-DsFreeLetter
    try {
        $null=New-PSDrive -Name $letter -PSProvider FileSystem -Root $Path -Credential $cred -Scope Global -Persist -ErrorAction Stop
    } catch { throw "Cannot connect to $Path. Check SMB permissions and DNS. Use separate server names for different SMB identities." }
    finally { $cred=$null; $secret.Dispose() }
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
    try { Connect-DsShare $Boot.LogShare 'logging' -WriteOnly }
    catch { Write-DsLog $Run 'Log share unavailable. Using local logs.' WARNING }
}
