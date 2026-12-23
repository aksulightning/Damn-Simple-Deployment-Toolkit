<#
.SYNOPSIS
Register a temporary Windows verifier during specialize. Run elevated with -Join to join or retry.
#>
[CmdletBinding()]
param([switch]$Register,[switch]$Join)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$state=Get-Content "$PSScriptRoot\State.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$task="DSDT-Verify-$($state.Id)"
$log="$PSScriptRoot\Logs\$($state.Id)"
$result="$log\DeploymentResult.json"
function Set-DsResult($Status,$Message) {
    $data=Get-Content $result -Raw -Encoding UTF8 | ConvertFrom-Json
    $data.Status=$Status
    $data.Updated=(Get-Date).ToString('o')
    $level=if ($Status -match 'Failed|Retry') { 'ERROR' } else { 'INFO' }
    Add-Content "$log\Deployment.log" "$($data.Updated) [$level] [Installed] $Message" -Encoding UTF8
    $data | ConvertTo-Json -Depth 10 | Set-Content $result -Encoding UTF8
    Write-Output $Message
    if ($state.Remote) {
        try { Copy-Item "$log\Deployment.log",$result -Destination $state.Remote -Force }
        catch { Write-Warning "Network log destination unavailable. Final records at $log." }
    }
}

function Register-DsVerifier {
    $program="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $action=New-ScheduledTaskAction -Execute $program -Argument "-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File `"$PSCommandPath`""
    $triggers=@((New-ScheduledTaskTrigger -AtStartup),(New-ScheduledTaskTrigger -AtLogOn))
    $settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    $null=Register-ScheduledTask -TaskName $task -User 'SYSTEM' -RunLevel Highest -Action $action -Trigger $triggers -Settings $settings -Force
}

if ($Register) { Register-DsVerifier; return }
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State').ImageState -ne 'IMAGE_STATE_COMPLETE') {
    if ($Join) { throw 'Finish Windows setup before joining.' }
    return
}
$system=Get-CimInstance Win32_ComputerSystem
if ($system.Name -ne $state.Name) {
    Set-DsResult 'Failed' 'Computer name mismatch. Inspect Setup logs and account state before making changes.'
    return
}
if ($system.PartOfDomain -and ($state.Join -eq 'None' -or $system.Domain -ne $state.Domain)) {
    Set-DsResult 'Failed' 'Unexpected domain. Investigate the image and account. No changes were made.'
    return
}
if ($state.Join -ne 'None' -and !$system.PartOfDomain) {
    if (!$Join) {
        Set-DsResult 'JoinPending' 'Run Complete.ps1 -Join as administrator after checking DNS, delegation and existing accounts.'
        Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        return
    }
    try {
        $null=Resolve-DnsName "_ldap._tcp.dc._msdcs.$($state.Domain)" -Type SRV
        & nltest.exe "/dsgetdc:$($state.Domain)" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Domain controller discovery failed ($LASTEXITCODE)." }
        $params=@{DomainName=$state.Domain; Credential=(Get-Credential -Message 'Delegated domain join account'); ErrorAction='Stop'}
        if ($state.OU) { $params.OUPath=$state.OU }
        Register-DsVerifier
        Add-Computer @params
        Set-DsResult 'RebootRequired' 'Join requested. Restart Windows to verify membership.'
    } catch {
        Set-DsResult 'JoinRetry' 'Join failed. Check AD DNS, account ownership, OU and NetSetup.log. Retry Complete.ps1 -Join without reimaging.'
        throw 'Domain join failed. See the local deployment log.'
    } finally { $params=$null }
    return
}
if ($system.PartOfDomain) {
    $trusted=$false
    for ($i=0; $i -lt 6 -and !$trusted; $i++) {
        try { $trusted=Test-ComputerSecureChannel -ErrorAction Stop }
        catch { Write-Warning 'Waiting for domain connectivity.' }
        if (!$trusted) { Start-Sleep 10 }
    }
    if (!$trusted) { Set-DsResult 'VerificationRetry' 'Restore DC connectivity and rerun Complete.ps1. Check the secure channel.'; return }
}
$answer="$env:SystemRoot\Panther\Unattend.xml"
if ((Test-Path $answer) -and (Get-FileHash $answer).Hash -eq $state.AnswerHash) { Remove-Item $answer -Force }
Set-DsResult 'Succeeded' 'Windows setup, computer name and requested membership verified.'
Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
Remove-Item "$PSScriptRoot\State.json" -Force
Remove-Item -LiteralPath $PSCommandPath -Force
