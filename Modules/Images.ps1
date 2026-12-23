function Get-DsHash([string]$Path,$Run) {
    $Path=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $stream=[IO.File]::Open($Path,'Open','Read','Read')
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        if (!$Run) { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
        $buffer=New-Object byte[] (4MB)
        $last=-1
        while (($n=$stream.Read($buffer,0,$buffer.Length)) -gt 0) {
            $null=$sha.TransformBlock($buffer,0,$n,$buffer,0)
            $percent=[int][math]::Floor(100.0*$stream.Position/$stream.Length)
            if ($percent -ne $last) {
                Update-DsProgress $Run "SHA-256 $percent%"
                if (!$Run.Window -and $percent % 10 -eq 0) { Write-Host "SHA-256 $percent%" }
                $last=$percent
            }
        }
        $null=$sha.TransformFinalBlock($buffer,0,0)
        [BitConverter]::ToString($sha.Hash).Replace('-','')
    }
    finally { $sha.Dispose(); $stream.Dispose() }
}

function Assert-DsHash($Path,$Expected,$Run) {
    if ((Get-DsHash $Path $Run) -ne $Expected) { throw "SHA-256 mismatch on $Path. Restore a known good image." }
}

function Get-DsIndex($Images,[int]$Index) {
    $found=@($Images | Where-Object { $_.ImageIndex -eq $Index })
    if ($Index -lt 1 -or $found.Count -ne 1) { throw "WIM index $Index missing or ambiguous." }
    $found[0]
}

function Get-DsMetadata([string]$Path,[int]$Index) {
    $image=Get-WindowsImage -ImagePath $Path -Index $Index -ErrorAction Stop
    if ($image.Architecture -notin '9','x64','amd64' -or $image.ImageIndex -ne $Index) {
        throw "Expected an amd64 image at index $Index."
    }
    $image
}

function Assert-DsWim($Path,$Item,$Run) {
    Assert-DsImage $Item
    Assert-DsHash $Path $Item.SHA256 $Run
    $info=Get-DsMetadata $Path $Item.ImageIndex
    $isServer=$info.InstallationType -match 'Server' -or $info.EditionId -match '^Server'
    if ($isServer -ne ($Item.Type -eq 'Server') -or $info.ImageName -ne $Item.Name -or $info.ImageSize -ne $Item.Size -or
        [string]$info.Version -ne $Item.Version -or $info.EditionId -ne $Item.Edition) {
        throw 'WIM index metadata has changed. Reimport trusted media before deploying.'
    }
}

function Add-DsImage {
    [CmdletBinding()]
    param([string]$Path,[string]$Source,[string]$Id,[string]$DriverGroup,[int[]]$Indexes)
    Assert-DsId $Id
    Assert-DsId $DriverGroup
    if ($DriverGroup -eq 'WinPE') { throw 'WinPE is reserved for boot drivers.' }
    if ($Id.Length -gt 54) { throw 'Use an image ID of at most 54 characters to leave space for the index.' }
    $lock=[IO.File]::Open("$Path\Config\Import.lock",'OpenOrCreate','ReadWrite','None')
    $folder="$Path\OperatingSystems\$Id"
    $created=$false
    $committed=$false
    try {
        $config=Get-DsConfig $Path
        $list=@($config.Images)
        $found=@(Get-WindowsImage -ImagePath $Source)
        if (!$Indexes) { $Indexes=@($found | ForEach-Object { $_.ImageIndex }) }
        if (!$Indexes) { throw 'No indexes were found.' }
        $null=New-Item -ItemType Directory -Path $folder -ErrorAction Stop
        $created=$true
        $wim="$folder\install.wim"
        # Export selected indexes, including supported unencrypted ESD sources.
        foreach ($index in $Indexes) {
            $null=Get-DsIndex $found $index
            $null=Get-DsMetadata $Source $index
            $null=Export-WindowsImage -SourceImagePath $Source -SourceIndex $index -DestinationImagePath $wim -CompressionType Max -CheckIntegrity -ErrorAction Stop
        }
        $hash=Get-DsHash $wim
        $exported=@(Get-WindowsImage -ImagePath $wim)
        if ($exported.Count -ne $Indexes.Count) { throw 'Exported index count mismatch.' }
        $new=foreach ($entry in $exported) {
            $m=Get-DsMetadata $wim $entry.ImageIndex
            $type=if ($m.InstallationType -match 'Server' -or $m.EditionId -match '^Server') { 'Server' } else { 'Client' }
            $record=[pscustomobject]@{
                Id="$Id-$($m.ImageIndex)"; Name=$m.ImageName; ImagePath="OperatingSystems\$Id\install.wim"
                ImageIndex=$m.ImageIndex; Architecture='amd64'; Type=$type; Enabled=$true; SHA256=$hash
                Size=[int64]$m.ImageSize; Version=[string]$m.Version; Edition=$m.EditionId; DriverGroup=$DriverGroup
            }
            Assert-DsImage $record
            if ($list | Where-Object { $_.Id -eq $record.Id }) { throw "Duplicate image $($record.Id)" }
            $record
        }
        Assert-DsHash $wim $hash
        Save-DsJson "$Path\Config\OperatingSystems.json" @{OperatingSystems=@($list)+@($new)}
        $committed=$true
        $new
    } finally {
        if ($created -and !$committed) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Continue }
        $lock.Dispose()
    }
}
