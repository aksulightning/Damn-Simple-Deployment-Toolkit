# Common helpers for an elevated x64 Windows PowerShell session.
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Import-Module "$root\Modules\DSDT.psm1" -Force

function Get-DsKit {
    $principal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or ![Environment]::Is64BitProcess) {
        throw 'Use an elevated 64-bit Windows PowerShell session.'
    }
    $kits=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10 -ErrorAction SilentlyContinue
    if (!$kits) { $kits=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots' -Name KitsRoot10 -ErrorAction SilentlyContinue }
    if (!$kits) { throw 'Windows Kits root missing. Install ADK Deployment Tools and the corresponding WinPE add-on.' }
    $adk=Join-Path $kits.KitsRoot10 'Assessment and Deployment Kit'
    $pe="$adk\Windows Preinstallation Environment"
    $tools="$adk\Deployment Tools"
    $kit=@{Environment="$tools\DandISetEnv.bat"; Copy="$pe\copype.cmd"; Media="$pe\MakeWinPEMedia.cmd"
        Dism="$tools\amd64\DISM\dism.exe"; OC="$pe\amd64\WinPE_OCs"; Base="$pe\amd64\en-us\winpe.wim"}
    foreach ($path in $kit.Values) {
        if (!(Test-Path -LiteralPath $path)) { throw "Install matching x64 ADK Deployment Tools and en-US WinPE add-on. Missing $path" }
    }
    $version=(Get-Item $kit.Dism).VersionInfo.FileBuildPart
    $base=Get-DsMetadata $kit.Base 1
    if ($version -ne 26100 -or ([version]$base.Version).Build -ne $version) {
        throw "Expected matching 26100 ADK and amd64 WinPE. Found DISM $version and WinPE $($base.Version)."
    }
    $kit
}

function Invoke-DsKit($Kit,[ValidateSet('Copy','Media')]$Tool,[string[]]$Params) {
    $all=@($Kit.Environment,$Kit[$Tool])+$Params
    foreach ($arg in $all) {
        if ($arg -match '[\r\n"%!&|<>^]') { throw 'ADK batch paths cannot contain shell metacharacters.' }
    }
    $batch=Join-Path $env:TEMP "DSDT-$([guid]::NewGuid()).cmd"
    $quoted=($Params | ForEach-Object { if ($_.StartsWith('/')) { $_ } else { '"'+$_+'"' } }) -join ' '
    try {
        @(
            '@echo off'
            "call `"$($Kit.Environment)`" >nul"
            'if errorlevel 1 exit /b 1'
            "call `"$($Kit[$Tool])`" $quoted"
            'exit /b %errorlevel%'
        ) | Set-Content -LiteralPath $batch -Encoding Default
        Invoke-DsNative -File $batch -Display
    } finally { if (Test-Path -LiteralPath $batch) { Remove-Item -LiteralPath $batch } }
}

function Get-DsFullPath([string]$Path) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}
