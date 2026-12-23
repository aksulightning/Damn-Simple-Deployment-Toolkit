# First deployment in an isolated lab

Use a **new disposable VM** with a single empty virtual disk. Keep host disks, existing production networks and real customer data disconnected. Run examples from the source directory in elevated x64 Windows PowerShell 5.1. Replace example paths, accounts, DNS names and image selections with lab values.

## 1. Prepare the technician PC

1. Use a serviced x64 Windows technician machine with space for the source, imported WIM and mounted WinPE. Reserve at least 30 GiB beyond the source media for a small lab.
2. Install [Windows ADK Deployment Tools and the separate matching Windows PE add-on](https://learn.microsoft.com/windows-hardware/get-started/adk-install/). Use the serviced **26100** line with the en-US amd64 components. Apply Microsoft’s applicable ADK and WinPE updates. The builder checks the DISM and PE build family. It does not install or patch the kit.
3. Get the [dev source](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/tree/dev) or the DSDT-source artifact from a successful Actions run. Review the revision. Follow local code-signing and execution policies. Keep the checkout outside the published SMB directory.

```powershell
git clone --branch dev https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit.git DSDT-src
Set-Location .\DSDT-src
.\Tests\Run.ps1
.\Boot\Start-DSDT.ps1 -Simulation -Console -NonInteractive
```

A packaged source tree starts at the last two commands. Expect zero failed checks and a `PreviewOnly` result. The tests create and remove a private temporary directory.

## 2. Create and publish a fresh share

For this lab the technician PC also hosts SMB. Use a dedicated fresh NTFS directory on an isolated network. Create a local non-administrator account named `DSDTReader` on this PC with a unique, managed password. The following example changes permissions **only on that fresh directory**. Confirm that no other share exposes its parent.

```powershell
$share = 'D:\Lab\DSDT'
if (Test-Path -LiteralPath $share) { throw 'Use an empty new location' }
.\Tools\Initialize-DeploymentShare.ps1 -Path $share
$reader = "$env:COMPUTERNAME\DSDTReader"
$admins = ([Security.Principal.SecurityIdentifier]'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value
& icacls.exe $share /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "$($reader):(OI)(CI)RX"
if ($LASTEXITCODE -ne 0) { throw 'Check the NTFS ACL before publishing' }
New-SmbShare -Name 'DSDT$' -Path $share -ReadAccess $reader -FullAccess $admins -EncryptData $true
Get-SmbShareAccess -Name 'DSDT$'
```

Use existing approved SMB firewall rules scoped to the lab subnet. Verify reader access from another lab machine and confirm creation or modification fails. Keep writable logs, captures and offline join packages outside this tree. The first standalone test needs only the read-only root. [Operations](Operations.md) covers the other roles.

## 3. Import Windows

Supply a licensed, supported x64 Windows 11 ISO. List its indexes first. Choose an edition whose setup requirements you can satisfy in the lab.

```powershell
$iso = 'D:\Media\Windows11.iso'
.\Tools\Import-OperatingSystem.ps1 -Source $iso -List
$index = [int](Read-Host 'Enter the displayed index to import')
.\Tools\Import-OperatingSystem.ps1 -Source $iso -Path $share -Id LabClient -DriverGroup Windows11 -Indexes $index
.\Tools\Test-DeploymentShare.ps1 -Path $share
```

Export renumbers indexes. Read the resulting ID, edition, checksum and index in `Config\OperatingSystems.json`. Set `DefaultProfile` to `Standalone` in the share’s `Config\Settings.json` to use inbox Hyper-V drivers. Match `DefaultLanguage` to the installed language. Keep confirmation and integrity checks enabled.

## 4. Point WinPE at the share and build

The new template uses `SingleUser`. To separate deployment and publishing, follow the [TwoUser Samba setup](TwoUser.md). For a single Samba account, substitute the actual UNC root and add the separate log and capture roots as in the [single-user example](Operations.md#single-user-smb-sign-in). Keep passwords out of the JSON. Rebuild the ISO, USB or PXE image to pick up changes to the bootstrap or networking code.

```powershell
$boot = Get-Content .\Boot\Bootstrap.json -Raw | ConvertFrom-Json
$boot.DeploymentShare = "\\$env:COMPUTERNAME\DSDT$"
$boot | ConvertTo-Json | Set-Content .\Boot\Bootstrap.local.json -Encoding UTF8
.\Tools\Test-DeploymentShare.ps1 -Path $share
.\Build\Build-WinPE.ps1 -Share $share -Output D:\Lab\Build01
```

The output path must be new. For a lab that trusts Windows UEFI CA 2023 media, review [boot signing options](Operations.md) and pass `-BootEx` when appropriate. Keep Secure Boot enabled. A successful build contains `DSDT.iso`, `boot.wim` and a `WinPE` working tree. Do not copy the deployment images into the ISO.

## 5. Boot and verify

1. Create a Generation 2 Hyper-V VM with two or more processors, 8 GiB fixed RAM, vTPM 2.0, Secure Boot using the Microsoft Windows template and one blank 96 GiB VHDX. Attach the isolated DHCP/DNS network and the ISO. Boot from DVD once.
2. At the console, enter the file server account as `SERVER\DSDTReader` and the password at the protected prompt. Check the IP, firmware, model, serial and connection. If disconnected, use **Diagnostics**.
3. Select **Deploy Windows**, **Standalone Workstation**, the imported edition, a unique name and the blank disk. Choose **Preview only**. Review the image hash result and disk details. No wipe prompt should appear.
4. Repeat with **Continue** only after approval to erase this VM disk. Compare the summary to the virtual disk and type the exact displayed phrase. Wait for the handoff message. Detach the ISO and acknowledge it to reboot.
5. Finish any edition-specific account, license or OOBE screens. Never embed an administrator password in an answer file. Sign in, then check the result below. Allow the temporary verification task time to finish.

```powershell
Get-ChildItem "$env:SystemRoot\DSDT\Logs\*\DeploymentResult.json" |
    ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json }
Get-CimInstance Win32_ComputerSystem | Select-Object Name,Domain,PartOfDomain
& reagentc.exe /info
if ($LASTEXITCODE -ne 0) { throw 'Check the Windows recovery configuration' }
```

Require `Succeeded`, the expected computer name, workgroup membership, boot from the new disk and the expected recovery status. Archive the evidence. A failed join is recoverable without another deployment.
