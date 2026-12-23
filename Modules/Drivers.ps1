function ConvertTo-DsKey([string]$Value) {
    $key=($Value.Trim().ToLowerInvariant() -replace '[^a-z0-9]+','-').Trim('-')
    Assert-DsId $key
    $key
}

function Resolve-DsDriver($Config,$Image,$Hardware,[string]$Selection) {
    if (!$Config.Settings.EnableDriverInjection -or $Selection -eq 'None') { return }
    $group=Join-Path $Config.Share "Drivers\$($Image.DriverGroup)"
    if ($Image.DriverGroup -eq 'WinPE') { throw 'WinPE drivers are boot-only.' }
    if ($Selection -eq 'Auto') {
        $make=ConvertTo-DsKey $Hardware.Manufacturer
        $model=ConvertTo-DsKey $Hardware.Model
        $alias=$Config.Settings.ModelAliases.PSObject.Properties["$make/$model"]
        if ($alias) { $Selection=$alias.Value } else { $Selection="$make\$model" }
    }
    if ($Selection -notmatch '^[a-z0-9_-]+\\[a-z0-9_-]+$') { throw 'Invalid driver override or alias. Use make\model.' }
    $dir=Join-Path $group $Selection
    if (!(Test-Path -LiteralPath $dir -PathType Container) -or !(Get-ChildItem -LiteralPath $dir -Recurse -Filter *.inf -File)) {
        throw "No INF drivers found at $dir. Import trusted drivers or explicitly select None."
    }
    $dir
}

function Add-DsDriver($Path,$Volume,$Run) {
    if (!$Path) { Write-DsLog $Run 'No additional drivers selected.'; return }
    Assert-DsPE
    Invoke-DsNative dism.exe @("/Image:$Volume\",'/Add-Driver',"/Driver:$Path",'/Recurse',"/LogPath:$($Run.Dir)\Drivers.log") $Run -Success @(0,3010)
}
