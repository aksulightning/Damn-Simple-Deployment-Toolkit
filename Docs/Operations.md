# Operating DSDT

## Trust boundaries and permissions

Use reviewed code and controlled boot media. Treat the SMB image owners as operating system administrators. A hash protects against a changed file when its catalog is trusted. An attacker with write access to both can replace both. Protect the server, backups, DNS, provisioning LAN and boot infrastructure accordingly. Require authenticated SMB, signing and encryption according to your security baseline. Never enable guest access, SMB1 or broad firewall exceptions.

The initializer only creates directories and copies missing defaults. Use [the quick start](QuickStart.md) for a read-only lab share. For other roles create **separate physical directory trees** outside that read-only root. Disable inherited broad grants on each fresh root. Retain SYSTEM and the responsible administrators with Full Control. Grant only the following additional rights. Validate the effective permissions from a different computer.

| Share | SMB access | NTFS and operational boundary |
| --- | --- | --- |
| Deployment | Readers get Read. Publishing admins get Full. | Readers get Read & execute. Only publishers can modify Config, Templates, Drivers or OperatingSystems. |
| Logs | Delegated log writers get Change. | Allow creating run folders. Use CREATOR OWNER rights or per-machine folders for writes within a run. Auditors can read. Deny visibility into unrelated runs through scoped grants. |
| Captures | Designated capture technicians get Change on their own intake share. | Modify only their private intake directory. They need free-space queries, verification, rename and deletion of partial files. Publishers review before import. |
| Offline join | Provisioners can publish. An assigned technician can read the specific machine pair. | Keep packages separate from images and logs. Scope NTFS to the provisioning service and assigned recipient. Remove access after use. |

Check `Get-SmbShareAccess`, `Get-Acl` and the effective-access tab. Test reads, denied writes, cross-role denial and capture rename/delete. No share should expose the parent tree through another alias. A hidden share name does not enforce permissions. Empty Logs and Captures folders under the initialized root are organizational defaults only. Keep actual writable data elsewhere.

## Single-user SMB sign-in

For one Samba account, use the same host name on every share. Set these values in `Boot\Bootstrap.local.json` and rebuild WinPE with `Build\Build-WinPE.ps1`. Use share roots without subfolders or trailing separators.

```json
{
  "SmbAuthentication": "SingleUser",
  "DeploymentShare": "\\\\nas\\DSDT",
  "LogShare": "\\\\nas\\DSDT-Logs",
  "CaptureShares": ["\\\\nas\\DSDT-Captures"],
  "JoinShare": "",
  "AllowConsole": false
}
```

At startup, enter the Samba username (for example `dsdt`) and password once at the protected console prompt. Windows keeps the connection to `nas`. DSDT uses it for the other UNC paths and maps capture drives with the same account for free-space checks. Multiple drive letters do not require multiple logins. Empty optional roots disable their network function.

Give this account read access to `DSDT`. Keep write permissions limited to the designated log and capture locations in both Samba and the underlying filesystem. A shared account grants every holder that account's access. Use separate identities if operators must be isolated. Leave `JoinShare` empty unless the account is authorized to read the specific offline join packages. Interactive AD enrollment in installed Windows still uses a separate delegated sign-in.

| Bootstrap setting | Behavior |
| --- | --- |
| `SingleUser` (new template) | The first successful login is reused for every configured root. Different hosts open their own SMB connections using that identity. Only list servers trusted to receive that login. |
| [`TwoUser`](TwoUser.md) | Choose `dsdt-user` or `dsdt-admin` once per session. Both can deploy, log and capture. Only the admin can change deployment files under the supplied Samba rules. |
| `PerServer` or field omitted | One login per server name. Existing configurations with one server get single sign-in automatically. Separate server names retain separate identities. |

Use the same spelling of the server across shares. Where policy requires different identities, use `PerServer` and separate servers or correctly registered service names. Windows [restricts simultaneous logins under different names](https://learn.microsoft.com/troubleshoot/windows-server/networking/cannot-connect-to-network-share) to a single server.

DSDT keeps the protected credential in memory during the WinPE menu session. It never writes it to bootstrap, logs, the WIM or installed Windows. **Diagnostics → Reconnect share** reopens the deployment configuration. **Diagnostics → Change SMB user** clears the current logins, disconnects DSDT-created drives and starts a fresh login. Exit or reboot releases the DSDT session. If a mapping is still in use, close open files and reboot WinPE before handing off the computer. DSDT leaves external drive mappings alone. If a conflicting sign-in already exists, close that connection before starting DSDT or reboot WinPE.

Boot media grants physical administrative access. Do not leave an authenticated PE session unattended. `AllowConsole` controls only the diagnostic shell entry. Enable it solely on controlled technician media.

## Images and profiles

Use the same `-Path` for all utilities. Without it, tools use the source checkout’s DeploymentShare. Never commit a populated customer configuration to the public repository.

```powershell
.\Tools\Import-OperatingSystem.ps1 -Source D:\Media\install.wim -List
.\Tools\Import-OperatingSystem.ps1 -Source D:\Media\install.wim -Path D:\Lab\DSDT -Id ClientA -DriverGroup Windows11 -Indexes 1,3
.\Tools\Import-OperatingSystem.ps1 -Source D:\Media\server.esd -Path D:\Lab\DSDT -Id ServerA -DriverGroup Server2025
.\Tools\Test-DeploymentShare.ps1 -Path D:\Lab\DSDT
```

Select indexes that exist on your media. Omit `-Indexes` to export all supported indexes. The utility mounts an ISO read-only if needed, releases only mounts it created, exports indexes into a new WIM, reads the output metadata, hashes it twice and registers entries under a file lock. It refuses to overwrite a directory. Split WIMs, encrypted ESDs and non-amd64 indexes are outside this build. A single import must contain only compatible images. Keep image IDs short enough for the appended index.

Edit `Config\Profiles.json` on the server. `DefaultProfile` is a profile ID. `DefaultOS` identifies an exported catalog entry, for example `ClientA-1`. Type filters are `Client`, `Server` and `Any`. Empty language, keyboard, domain, OU, naming and time zone fields inherit Settings values. Keep serial-based names unique. Long serials keep the rightmost characters. Enter a manual name when firmware supplies no usable serial. Enable domain join only after preparing delegation.

Use Windows locale names, installed UI languages and a [Windows time zone ID](https://learn.microsoft.com/windows-hardware/manufacture/desktop/default-time-zones). The defaults are en-US, fi-FI input and FLE Standard Time. The engine does not add missing language packs. Minimum disk size defaults to 64 GiB. DSDT increases this requirement to allow the expanded OS, servicing space and the recovery partition. Set `RecoveryMiB` to fit the image’s WinRE payload plus at least 250 MiB free and filesystem overhead. The default is 2048 MiB.

Edit `Enabled` to retire an image. Import replacements with new IDs, update profile references, validate, pilot and then remove old files when no clients are using them. Templates contain setup commands. To change one, review it in source, validate with Windows System Image Manager against the exact WIM, deploy the same bytes to the server and rebuild boot media. The share template must match its trusted local copy.

## Drivers

```powershell
.\Tools\Import-Drivers.ps1 -Path D:\Lab\DSDT -Source D:\Drivers\Dell5450 -Manufacturer Dell -Model Latitude-5450 -OperatingSystem Windows11
.\Tools\Import-Drivers.ps1 -Path D:\Lab\DSDT -Source D:\Drivers\NIC -WinPE Network
.\Tools\Import-Drivers.ps1 -Path D:\Lab\DSDT -Source D:\Drivers\RAID -WinPE Storage
```

Use verified signed INF packages with all catalog and payload files. Keep packages for unrelated models out of the selected directory. `Auto` uses the image’s DriverGroup and lowercases make/model, replacing runs of non-alphanumeric characters with a hyphen. Map inventory names in Settings when they differ from the stored path.

```json
"ModelAliases": {
  "dell-inc/latitude-5450": "dell\\latitude-5450"
}
```

A missing match stops preflight. Choose **Edit settings** and enter an explicit `make\model` or `None` for inbox drivers. The PE builder injects only the two WinPE subtrees. Rebuild when boot-critical NIC or storage drivers change.

## Media

Run `Build-WinPE.ps1` as in the quick start. DSDT uses the matching en-US optional components in dependency order, adding WMI, NetFX, Scripting, PowerShell, StorageWMI, DismCmdlets and SecureStartup. It writes `DSDT.MEDIA` for source identification. Keep the marker intact. The builder mounts only its own WIM and attempts to discard it on failure.

```powershell
.\Build\New-BootISO.ps1 -Work D:\Lab\Build01\WinPE -Destination D:\Lab\Second.iso
Get-Disk | Format-Table Number,FriendlyName,SerialNumber,BusType,Size
$letter = Read-Host 'Enter the verified spare USB volume letter only'
.\Build\New-BootUSB.ps1 -Work D:\Lab\Build01\WinPE -DriveLetter $letter -WhatIf
```

After backing up the spare device and checking the output, repeat the USB command without `-WhatIf`. Formatting destroys data. The command checks for a unique single-partition USB device, excludes build and system disks, requests typed confirmation and rechecks the identity. Use a disposable FAT32-compatible USB stick. MakeWinPEMedia may ask for its own confirmation.

**Boot signing.** Choose media signing based on the test fleet’s enrolled trust and revocations. Use `-BootEx` on the build and any separately regenerated media for Windows UEFI CA 2023 when required. For the installed OS, set `UseBootEx` in Settings only after validating the boot files, BCDBoot version and target trust. These are separate operations. Never disable Secure Boot to hide a mismatch.

**PXE.** Import the exported `boot.wim` into an existing isolated, UEFI-compatible service as a new boot entry. Keep the previous entry available. Use a compatible signed network boot loader and matching boot support files. Test a one-time network boot, DHCP, storage drivers and identification of the network boot source. If PE cannot identify the source, deployment stops. Use the ISO for diagnosis. DSDT does not install a PXE server.

## Microsoft references

- [WinPE PowerShell installation](https://learn.microsoft.com/windows-hardware/manufacture/desktop/winpe-adding-powershell-support-to-windows-pe) and [optional components](https://learn.microsoft.com/windows-hardware/manufacture/desktop/winpe-add-packages--optional-components-reference)
- [MakeWinPEMedia](https://learn.microsoft.com/windows-hardware/manufacture/desktop/makewinpemedia-command-line-options) and [Wpeutil](https://learn.microsoft.com/windows-hardware/manufacture/desktop/wpeutil-command-line-options)
- [UEFI and GPT partitions](https://learn.microsoft.com/windows-hardware/manufacture/desktop/configure-uefigpt-based-hard-drive-partitions) and [WIM application and recovery](https://learn.microsoft.com/windows-hardware/manufacture/desktop/capture-and-apply-windows-using-a-single-wim)
- [SMB share permissions and encryption](https://learn.microsoft.com/powershell/module/smbshare/new-smbshare)
