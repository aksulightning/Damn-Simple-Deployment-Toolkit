<#
.SYNOPSIS
Build a fresh en-US amd64 WinPE tree, ISO and PXE WIM. Optionally start a separate confirmed USB creation.
.EXAMPLE
.\Build-WinPE.ps1 -Share D:\DSDT -Bootstrap .\Boot\Bootstrap.local.json -Output D:\Builds\lab01 -BootEx
#>
[CmdletBinding()]
param([string]$Share="$PSScriptRoot\..\DeploymentShare",[string]$Bootstrap="$PSScriptRoot\..\Boot\Bootstrap.local.json",
      [string]$Output="$PSScriptRoot\..\out",[switch]$BootEx,[ValidatePattern('^[a-zA-Z]$')][string]$USB)
. "$PSScriptRoot\ADK.ps1"
$kit=Get-DsKit
$boot=Read-DsJson $Bootstrap
Assert-DsBootstrap $boot
$config=Get-DsConfig $Share
foreach ($type in 'Client','Server') { $null=Get-DsTemplate $Share $type }
$Output=Get-DsFullPath $Output
if ($Output -notmatch '^[A-Za-z]:\\' -or (Test-Path -LiteralPath $Output)) { throw 'Choose a new, local output directory.' }
$packages=foreach ($name in 'WMI','NetFX','Scripting','PowerShell','StorageWMI','DismCmdlets','SecureStartup') {
    "$($kit.OC)\WinPE-$name.cab"
    "$($kit.OC)\en-us\WinPE-$($name)_en-us.cab"
}
foreach ($cab in $packages) { if (!(Test-Path -LiteralPath $cab)) { throw "Missing matching WinPE component $cab" } }
$work="$Output\WinPE"
$mount="$work\mount"
$wim="$work\media\sources\boot.wim"
$null=New-Item -ItemType Directory -Path $Output
Invoke-DsKit $kit Copy @('amd64',$work)
$mounted=$false
try {
    Invoke-DsNative $kit.Dism @('/Mount-Image',"/ImageFile:$wim",'/Index:1',"/MountDir:$mount") -Display
    $mounted=$true
    foreach ($cab in $packages) {
        Invoke-DsNative $kit.Dism @("/Image:$mount",'/Add-Package',"/PackagePath:$cab",'/NoRestart') -Success @(0,3010) -Display
    }
    foreach ($group in 'Network','Storage') {
        $path=Get-DsFullPath "$Share\Drivers\WinPE\$group"
        if ((Test-Path -LiteralPath $path) -and (Get-ChildItem -LiteralPath $path -File -Recurse -Filter *.inf)) {
            Invoke-DsNative $kit.Dism @("/Image:$mount",'/Add-Driver',"/Driver:$path",'/Recurse') -Success @(0,3010) -Display
        }
    }
    $dsdt="$mount\DSDT"
    [void][IO.Directory]::CreateDirectory("$dsdt\Boot")
    [void][IO.Directory]::CreateDirectory("$dsdt\DeploymentShare")
    Copy-Item "$root\Boot\Start-DSDT.ps1","$root\Boot\Complete.ps1" -Destination "$dsdt\Boot"
    Save-DsJson "$dsdt\Boot\Bootstrap.json" $boot
    Copy-Item "$root\Modules" $dsdt -Recurse
    Copy-Item "$root\DeploymentShare\Templates" "$dsdt\DeploymentShare" -Recurse
    Copy-Item "$root\Boot\Startnet.cmd" "$mount\Windows\System32\startnet.cmd" -Force
    if (!(Test-Path "$mount\Windows\System32\WindowsPowerShell\v1.0\powershell.exe")) { throw 'PowerShell missing from mounted PE.' }
    Invoke-DsNative $kit.Dism @('/Unmount-Image',"/MountDir:$mount",'/Commit') -Display
    $mounted=$false
} finally {
    if ($mounted) {
        try { Invoke-DsNative $kit.Dism @('/Unmount-Image',"/MountDir:$mount",'/Discard') -Display }
        catch { Write-Warning "Inspect DISM mounts. Discard only the failed mount at $mount. $($_.Exception.Message)" }
    }
}
'DSDT boot media' | Set-Content "$work\media\DSDT.MEDIA" -Encoding ASCII
Copy-Item $wim "$Output\boot.wim"
& "$PSScriptRoot\New-BootISO.ps1" -Work $work -Destination "$Output\DSDT.iso" -BootEx:$BootEx
if ($USB) { & "$PSScriptRoot\New-BootUSB.ps1" -Work $work -DriveLetter $USB -BootEx:$BootEx }
Write-Output "Built $Output\DSDT.iso and $Output\boot.wim"
