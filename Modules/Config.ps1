function Assert-DsShape($Object,[string[]]$Fields,[string]$Label) {
    if (!$Object) { throw "Missing $Label" }
    $keys=$Object.PSObject.Properties.Name
    foreach ($key in $Fields) {
        if ($key -notin $keys -or $null -eq $Object.$key) { throw "$Label requires $key." }
    }
    foreach ($key in $keys) {
        if ($key -notin $Fields) { throw "Unexpected $Label key $key." }
    }
}

function Assert-DsId([string]$Id) {
    if ($Id -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$' -or
        $Id -match '^(con|prn|aux|nul|com\d|lpt\d)$') { throw "Invalid identifier '$Id'." }
}

function Assert-DsName([string]$Name) {
    if ($Name -notmatch '^(?![0-9]+$)[A-Za-z0-9](?:[A-Za-z0-9-]{0,13}[A-Za-z0-9])?$') {
        throw 'Use a 1-15 character computer name with letters, digits or internal hyphens. Numeric-only names are invalid.'
    }
    Assert-DsId $Name
}

function Get-DsName([string]$Pattern,[string]$Serial) {
    $serialPart = ($Serial -replace '[^a-zA-Z0-9]','').ToUpperInvariant()
    if (!$serialPart -or $serialPart -match '^(DEFAULTSTRING|TOBEFILLEDBYOEM|NONE|UNKNOWN|0+)$') { return '' }
    $limit = 15 - $Pattern.Replace('%SERIAL%','').Length
    if ($limit -lt 1) { return '' }
    $Pattern.Replace('%SERIAL%',$serialPart.Substring([Math]::Max(0,$serialPart.Length-$limit))).ToUpperInvariant()
}

function Assert-DsBootstrap($Boot) {
    $fields=@('DeploymentShare','LogShare','CaptureShares','JoinShare','AllowConsole')
    if ($Boot.PSObject.Properties['SmbAuthentication']) {
        $fields+='SmbAuthentication'
        if ($Boot.SmbAuthentication -isnot [string] -or $Boot.SmbAuthentication -notin 'SingleUser','PerServer','TwoUser') {
            throw 'SmbAuthentication must be SingleUser, PerServer or TwoUser.'
        }
    }
    Assert-DsShape $Boot $fields 'Bootstrap'
    if ($Boot.CaptureShares -isnot [array] -or $Boot.AllowConsole -isnot [bool] -or !$Boot.DeploymentShare) {
        throw 'Configure Bootstrap deployment UNC, capture array and console boolean before building.'
    }
    $roots=@($Boot.DeploymentShare,$Boot.LogShare,$Boot.JoinShare)+$Boot.CaptureShares
    if ($Boot.DeploymentShare -isnot [string] -or $Boot.LogShare -isnot [string] -or $Boot.JoinShare -isnot [string]) {
        throw 'Bootstrap endpoints must be strings.'
    }
    foreach ($dest in $Boot.CaptureShares) {
        if ($dest -isnot [string] -or !$dest) { throw 'CaptureShares must contain only non-empty UNC strings.' }
    }
    $seen=@()
    foreach ($path in $roots) {
        if (!$path) { continue }
        if ($path -notmatch '^\\\\[a-z0-9][a-z0-9.-]*\\[a-z0-9_-][a-z0-9_$-]*$' -or $path -in $seen) {
            throw 'Use separate UNC share roots such as \\server\DSDT$ without subfolders or duplicates.'
        }
        $seen+=$path
    }
}

function Assert-DsImage($Item) {
    Assert-DsShape $Item @('Id','Name','ImagePath','ImageIndex','Architecture','Type','Enabled','SHA256','Size','Version','Edition','DriverGroup') 'image'
    Assert-DsId $Item.Id
    Assert-DsId $Item.DriverGroup
    if ($Item.Version -notmatch '^10\.0\.\d+(\.\d+)?$' -or $Item.DriverGroup -eq 'WinPE' -or
        $Item.ImagePath -notmatch '^OperatingSystems\\[a-z0-9_-]+\\install\.wim$' -or
        $Item.SHA256 -notmatch '^[a-f0-9]{64}$' -or $Item.ImageIndex -notmatch '^[1-9]\d*$' -or
        $Item.Size -notmatch '^[1-9]\d*$' -or $Item.Architecture -ne 'amd64' -or
        $Item.Type -notin 'Client','Server' -or $Item.Enabled -isnot [bool] -or !$Item.Name -or !$Item.Edition) {
        throw "Invalid WIM metadata for $($Item.Id). Reimport it."
    }
}

function Get-DsConfig([string]$Share) {
    $s=Read-DsJson "$Share\Config\Settings.json"
    $p=Read-DsJson "$Share\Config\Profiles.json"
    $o=Read-DsJson "$Share\Config\OperatingSystems.json"
    ConvertTo-DsConfiguration $Share $s $p $o
}

# Use the same validation for disk reads and pending Manager edits.
function ConvertTo-DsConfiguration([string]$Share,$s,$p,$o) {
    Assert-DsShape $s ('DefaultProfile DefaultLanguage DefaultKeyboard DefaultTimeZone ComputerNamePattern EnableDomainJoin DomainName DefaultOU EnableDriverInjection EnableImageCapture VerifyImageIntegrity RequireDiskConfirmation EnableDebugLogging MinimumDiskGiB RecoveryMiB UseBootEx ModelAliases'.Split(' ')) 'Settings'
    Assert-DsShape $p @('Profiles') 'Profiles.json'
    Assert-DsShape $o @('OperatingSystems') 'OperatingSystems.json'
    foreach ($field in 'EnableDomainJoin','EnableDriverInjection','EnableImageCapture','VerifyImageIntegrity','RequireDiskConfirmation','EnableDebugLogging','UseBootEx') {
        if ($s.$field -isnot [bool]) { throw "$field must be true or false." }
    }
    if (!$s.VerifyImageIntegrity -or !$s.RequireDiskConfirmation) { throw 'Integrity and wipe confirmation are mandatory.' }
    if ($s.MinimumDiskGiB -notmatch '^\d+$' -or [int]$s.MinimumDiskGiB -lt 32 -or
        $s.RecoveryMiB -notmatch '^\d+$' -or [int]$s.RecoveryMiB -lt 1024 -or [int]$s.RecoveryMiB -gt 16384) {
        throw 'Check MinimumDiskGiB (32+) and RecoveryMiB (1024-16384).'
    }
    if ($p.Profiles -isnot [array] -or $o.OperatingSystems -isnot [array] -or $s.ModelAliases -isnot [pscustomobject]) {
        throw 'Expected Profiles and OperatingSystems arrays and a ModelAliases object.'
    }
    foreach ($field in 'DefaultProfile','DefaultLanguage','DefaultKeyboard','DefaultTimeZone','ComputerNamePattern','DomainName','DefaultOU') {
        if ($s.$field -isnot [string]) { throw "Settings $field must be a string." }
    }
    foreach ($field in 'DefaultLanguage','DefaultKeyboard') {
        if ($s.$field -notmatch '^[a-z]{2,3}(-[a-z0-9]{2,8})+$') { throw "Check locale in $field." }
    }
    if (!$s.DefaultTimeZone -or !$s.ComputerNamePattern) { throw 'Configure DefaultTimeZone and ComputerNamePattern.' }
    foreach ($alias in $s.ModelAliases.PSObject.Properties) {
        if ($alias.Name -notmatch '^[a-z0-9_-]+/[a-z0-9_-]+$' -or $alias.Value -notmatch '^[a-z0-9_-]+\\[a-z0-9_-]+$') {
            throw 'ModelAliases maps detected make/model to a manufacturer\model driver folder.'
        }
    }
    $ids=@()
    foreach ($item in $o.OperatingSystems) {
        Assert-DsImage $item
        if ($item.Id -in $ids) { throw "Duplicate image $($item.Id)" }
        $ids+=$item.Id
    }
    $profiles=@()
    $names=@()
    foreach ($profile in $p.Profiles) {
        Assert-DsShape $profile ('Id Name Type DefaultOS ComputerNamePattern Join DomainName OU Language Keyboard TimeZone Drivers'.Split(' ')) 'profile'
        foreach ($field in $profile.PSObject.Properties) {
            if ($field.Value -isnot [string]) { throw "Expected a string in profile $($field.Name)." }
        }
        Assert-DsId $profile.Id
        if ($profile.Id -in $profiles -or $profile.Name -in $names -or !$profile.Name -or $profile.Type -notin 'Any','Client','Server' -or
            $profile.Join -notin 'None','Interactive','Offline' -or ($profile.DefaultOS -and $profile.DefaultOS -notin $ids) -or
            $profile.Drivers -notmatch '^(Auto|None|[A-Za-z0-9_-]+\\[A-Za-z0-9_-]+)$') {
            throw "Check profile $($profile.Id), type, default OS, join and driver settings."
        }
        $names+=$profile.Name
        $profiles+=$profile.Id
    }
    if ($s.DefaultProfile -notin $profiles) { throw 'DefaultProfile must identify an existing profile.' }
    [pscustomobject]@{Settings=$s; Profiles=$p.Profiles; Images=$o.OperatingSystems; Share=$Share}
}
