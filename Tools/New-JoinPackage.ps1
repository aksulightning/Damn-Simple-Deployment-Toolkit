<#
.SYNOPSIS
Provision a new machine account with delegated rights in a restricted package share. Never reuse accounts.
.EXAMPLE
.\New-JoinPackage.ps1 -Name PC-42 -Domain corp.example.com -OU 'OU=Lab,DC=corp,DC=example,DC=com' -Path '\\join\Packages$'
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Name,[Parameter(Mandatory)][string]$Domain,
      [Parameter(Mandatory)][string]$Path,[string]$OU='')
$ErrorActionPreference='Stop'
Import-Module "$PSScriptRoot\..\Modules\DSDT.psm1" -Force
Assert-DsName $Name
Assert-DsDomain @{Config=@{Settings=@{EnableDomainJoin=$true}};Join='Offline';Domain=$Domain;OU=$OU}
$null=Resolve-DnsName "_ldap._tcp.dc._msdcs.$Domain" -Type SRV
$folder=(Get-Item -LiteralPath $Path).FullName
$file="$folder\$Name.odj"
if ((Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath "$file.json")) { throw 'Existing package. Review it and the account manually.' }
$arguments=@('/provision','/domain',$Domain,'/machine',$Name,'/savefile',$file)
if ($OU) { $arguments+=@('/machineou',$OU) }
& djoin.exe @arguments *> $null
if ($LASTEXITCODE -ne 0) { throw "Provisioning failed ($LASTEXITCODE). Check delegation and account conflicts. Review partial files." }
Save-DsJson "$file.json" @{Name=$Name;Domain=$Domain;OU=$OU;SHA256=(Get-DsHash $file)}
Write-Output "Provisioned $Name. Restrict both files to its designated technician and retire after use."
