# Only load named scripts from the trusted local toolkit.
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$script:Version = '0.1.0-dev'
foreach ($part in 'Core','Config','Network','Hardware','UI','Regional','Images','Storage','Drivers','Domain','Deployment','Capture','Diagnostics','Menu') {
    . (Join-Path $PSScriptRoot "$part.ps1")
}
# Keep the destructive primitives private to the guarded engine.
Export-ModuleMember -Function @(
    'Add-DsImage','Assert-DsBootstrap','Assert-DsDestination','Assert-DsDomain','Assert-DsHardware',
    'Assert-DsHash','Assert-DsId','Assert-DsName','Assert-DsPE','Assert-DsWim','ConvertTo-DsConfiguration','ConvertTo-DsKey',
    'Get-DsConfig','Get-DsHardware','Get-DsHash','Get-DsIndex','Get-DsMetadata','Get-DsName','Get-DsRegionalOptions',
    'Get-DsTemplate','Initialize-DsUI','Invoke-DsNative','Invoke-DsStage','New-DsAnswer','New-DsControl',
    'New-DsForm','New-DsLayout','New-DsPlan','New-DsRun','Protect-DsText','Read-DsJson','Resolve-DsDriver',
    'Save-DsJson','Save-DsRun','Start-DsMenu','Test-DsTarget','Write-DsLog'
)
