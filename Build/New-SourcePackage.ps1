<#
.SYNOPSIS
Package the committed toolkit from a reviewed Git checkout, excluding local boot settings, customer data and media.
#>
[CmdletBinding()]
param([string]$Destination="$PSScriptRoot\..\dist")
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$null=New-Item $Destination -ItemType Directory -Force
$folder=(Get-Item -LiteralPath $Destination).FullName
$rev=& git -C $root rev-parse --short=12 HEAD
if ($LASTEXITCODE -ne 0) { throw 'Package from a Git checkout with Git on PATH.' }
$zip="$folder\DSDT-$rev.zip"
if (Test-Path -LiteralPath $zip) { throw 'Archive exists. Choose a new directory.' }
$files=@(& git -C $root ls-files)
if ($LASTEXITCODE -ne 0) { throw 'Could not list tracked source files.' }
$include=@($files | Where-Object {
    $_ -match '^(Boot/Bootstrap(\.TwoUser)?\.json|Samba/dsdt\.conf|Samba/Prepare-Directories\.sh|Tests/Samba\.Dockerfile|Tests/Test-Samba\.sh|Boot/Startnet\.cmd|(?:Boot|Build|Manager|Tools|Modules|Tests)/[a-z0-9._-]+\.ps(m)?1|DeploymentShare/Config/(Settings|OperatingSystems|Profiles)\.json|DeploymentShare/Templates/(Client|Server)-Unattend\.xml|(?:Docs/)?[a-z0-9._-]+\.md)$'
})
& git -C $root archive --format=zip "--output=$zip" --prefix=DSDT/ HEAD -- @include
if ($LASTEXITCODE -ne 0) { throw 'Git archive failed.' }
$hash=Get-FileHash $zip
"$($hash.Hash)  $([IO.Path]::GetFileName($zip))" | Set-Content "$zip.sha256" -Encoding ASCII
$hash
