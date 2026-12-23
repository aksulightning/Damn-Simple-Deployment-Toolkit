function Assert-DsDomain($Plan) {
    if ($Plan.Join -eq 'None') { return }
    if (!$Plan.Config.Settings.EnableDomainJoin -or $Plan.Join -notin 'Offline','Interactive' -or
        $Plan.Domain -notmatch '^(?:[A-Za-z0-9][A-Za-z0-9-]*\.)+[A-Za-z]{2,63}$' -or
        ($Plan.OU -and $Plan.OU -notmatch '^OU=[^\r\n]+,DC=[^\r\n]+$')) {
        throw 'Check EnableDomainJoin, join mode, AD DNS name and OU distinguished name.'
    }
}

function Get-DsPackage($Plan) {
    $root=$Plan.Boot.JoinShare
    Connect-DsShare $root 'offline join'
    $file="$root\$($Plan.Name).odj"
    $record=Read-DsJson "$file.json"
    if ($record.Name -ne $Plan.Name -or $record.Domain -ne $Plan.Domain -or $record.OU -ne $Plan.OU) {
        throw 'Provision a fresh offline join package matching this name, domain and OU.'
    }
    Assert-DsHash $file $record.SHA256
    [pscustomobject]@{File=$file; Hash=$record.SHA256}
}

function Set-DsOfflineJoin($Package,$Windows,$Run) {
    Assert-DsPE
    $temp="$env:TEMP\$([guid]::NewGuid()).odj"
    try {
        [IO.File]::Copy($Package.File,$temp,$false)
        Assert-DsHash $temp $Package.Hash
        # The trusted target image supplies djoin. Never log its output or the package.
        & "$Windows\System32\djoin.exe" /requestODJ /loadfile $temp /windowspath $Windows *> $null
        $code=$LASTEXITCODE
        Write-DsLog $Run 'Offline join request' INFO $code
        if ($code -ne 0) { throw 'Offline domain join request failed.' }
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Install-DsCompletion($Plan,$Windows,$Run) {
    $dir="$Windows\DSDT"
    [void][IO.Directory]::CreateDirectory($dir)
    Copy-Item -LiteralPath "$script:Root\Boot\Complete.ps1" -Destination $dir -Force
    $Run.Local="$dir\Logs\$($Run.Id)"
    Save-DsJson "$dir\State.json" ([ordered]@{
        Id=$Run.Id; Name=$Plan.Name; Join=$Plan.Join; Domain=$Plan.Domain; OU=$Plan.OU
        Remote=$Run.Remote; AnswerHash=(Get-DsHash "$Windows\Panther\Unattend.xml")
    })
}
