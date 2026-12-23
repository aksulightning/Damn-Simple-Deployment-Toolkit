# Only load named scripts from the trusted local toolkit.
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$script:Version = '0.1.0-dev'
foreach ($part in 'Core','Config','Network','Hardware','UI','Images','Storage','Drivers','Domain','Deployment','Capture','Diagnostics','Menu') {
    . (Join-Path $PSScriptRoot "$part.ps1")
}
Export-ModuleMember -Function *-Ds*
