function Connect-DsShare([string]$Path,[string]$Purpose='deployment',[switch]$WriteOnly) {
    Assert-DsPE
    if (!$Path) { throw "No $Purpose share configured on boot media." }
    if (!$WriteOnly -and (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return }
    # New-PSDrive with Persist sets up the SMB connection without a password in argv.
    $cred=Get-Credential -Message "Connect to $Purpose share $Path. Use the delegated $Purpose account."
    if (!$cred) { throw 'Connection cancelled.' }
    $letter=Get-DsFreeLetter
    try {
        $null=New-PSDrive -Name $letter -PSProvider FileSystem -Root $Path -Credential $cred -Scope Global -Persist -ErrorAction Stop
    } catch { throw "Cannot connect to $Path. Check SMB permissions and DNS. Use separate server names for different SMB identities." }
    finally { $cred=$null }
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
