# DSDT Manager

Use Manager on the technician PC to prepare deployment data. The separate WinPE menu installs Windows, captures reference computers and runs diagnostics.

## Open a share

Keep a reviewed copy of DSDT on the technician PC, outside the published deployment folder. From that copy, open **64-bit Windows PowerShell 5.1** on full Windows. The editor uses Windows Forms. No web server or database is required.

```powershell
# Explore the included profiles without changing files
.\Manager\Start-DSDTManager.ps1 -ReadOnly

# Manage an initialized deployment folder on Samba
.\Manager\Start-DSDTManager.ps1 -Path '\\nas\DSDT'

# Work with a local deployment folder
.\Manager\Start-DSDTManager.ps1 -Path 'D:\Lab\DSDT'
```

Without `-Path`, Manager opens the bundled `DeploymentShare`. Changes there affect the defaults used by the initializer. To keep them intact, use **New share** to initialize a new folder or an empty SMB share before editing. The initializer copies the bundled settings and templates and creates the folder structure. Configure sharing and permissions separately. For a populated share, use **Open**.

Connect to Samba through Windows first. Manager uses the current Windows SMB connections and never stores passwords. The Windows account shown in the sidebar can differ from the account used for an SMB connection. If you elevate the PowerShell console, make sure that session can access the UNC path.

## Prepare a first deployment

1. Open **Operating systems → Import media**. Choose a trusted, licensed x64 ISO, WIM or supported ESD. Select indexes, a new ID and a driver group such as `Windows11`. Exported indexes are renumbered. Review the catalog, then run **Verify share** to check configuration, templates, WIM hashes and metadata.
2. Open **Drivers → Import drivers**. Select an extracted INF folder. For Windows, supply the matching group, manufacturer and model. **Assign alias** maps the detected hardware to a relative folder such as `dell\latitude-5450`. Network and Storage are for WinPE. Rebuild boot media after changing these.
3. In **Deployment profiles**, select an existing row and choose **Duplicate**. Give the profile a unique ID and name. Choose a matching default image. Leave **Use default** selected for any regional field that should follow **Settings**. Use `Auto` for matched drivers or explicitly select `None` for a lab VM without a driver package.
4. In **Settings**, choose the default profile, language, keyboard, Windows time zone, computer name pattern and disk sizing. Integrity verification and disk confirmation stay enabled. To delete the current default profile, select another default first.
5. Under **Users and permissions → Edit sign-in**, enter the deployment UNC root and any separate log, capture or restricted offline join endpoints. Save and review the endpoint on **Boot media** before building.
6. Follow [Quick start](QuickStart.md) for ADK prerequisites and isolated VM testing. Run media servicing from an elevated PowerShell console. **Build WinPE** creates `DSDT.iso`, PXE `boot.wim` and a `WinPE` work folder in a new local directory. **Create ISO** reuses a completed work folder. **Create USB** erases the selected USB drive. Verify its identity and type the required confirmation in the original console.

## Choose regional settings

Open **Settings → Edit defaults** to set the share defaults. In a profile, **Use default** shows the inherited choice and follows later changes. Selecting a specific value pins it to that profile. Start typing a name in a dropdown to jump to matching entries.

- **Language** lists Windows display languages with their locale tags. Choose a language installed in your image. Manager does not install or inspect language packs.
- **Keyboard** independently selects the default keyboard for a locale. For example, choose English (United States) for the display and Finnish (Finland) for the keyboard.
- **Windows time zone** lists Windows zones by place and UTC offset. Choose the entry containing Helsinki for `FLE Standard Time`.

The dropdowns save the same Windows identifiers as earlier versions. A saved value missing from this PC's lists stays selectable. The graphical **Edit settings** step in WinPE uses the same choices for a single deployment after you rebuild boot media. The console retains its direct entry prompts.

## Understand what changes

| Location | Scope |
| --- | --- |
| Open share, `Config\Profiles.json` | Deployment profile definitions |
| Open share, `Config\Settings.json` | Defaults, model aliases and domain settings |
| Open share, `Config\OperatingSystems.json` | Catalog, visibility and driver assignments. Reimport to change image identity. |
| Technician copy, `Boot\Bootstrap.local.json` | WinPE endpoints, SMB sign-in mode and console policy. Rebuild media after edits. |
| **Logs** and **Captured images** folder pickers | Current view only. Choose a different folder without changing the boot configuration. |

**Open** changes the share you edit. It leaves the boot configuration in place. If you maintain several environments, check the deployment endpoint before each build. Use separate technician copies for independent bootstrap files.

Manager validates an edit before replacing the affected JSON file. It checks for changes since the last load and coordinates catalog writes with the image importer through `Config\Import.lock`. If another editor saved changes, cancel, **Refresh**, review and reapply your edit. An idle lock file may remain after the handle closes. Keep normal backups of shared configuration. Test your server's rename and replacement behavior before live use.

## Sign-in and permissions

`SingleUser` is the default. `PerServer` supports separate logins per server. `TwoUser` offers `dsdt-user` and `dsdt-admin` at WinPE sign-in. See the [Samba setup](TwoUser.md) for server-side accounts and permissions. The operator can install Windows, save logs and create captures. Only the publisher should modify the catalog.

- **Test access** lists folders through your current connections. It does not impersonate a WinPE account.
- **Test writes** asks before creating and deleting an empty, uniquely named probe in each configured root, the open folder and its Config folder. Review any reported cleanup failure. Permissions on existing files can differ.
- `-ReadOnly` disables saves, imports, provisioning, builds and write probes. Use server permissions to enforce access for every client.

## Domain join, captures and troubleshooting

- **Domain join** controls shared defaults. Choose `Offline` or `Interactive` per profile. **New package** creates a real AD computer account with your delegated rights after confirmation. Use a restricted package folder and retire each package after use.
- **Captured images** lists published WIMs with matching sidecars. Verify the publisher and checksum independently before **Register WIM**. Manager passes the reviewed digest to registration, which checks the file and imports index 1. Treat the intake as untrusted.
- **Logs** reads deployment result records from machine and run folders. Filter by computer or status, then use **View log** for the last 1,000 lines of `Deployment.log` with sensitive labels redacted. Keep logs private.

See [Join and capture](JoinAndCapture.md), [Operations](Operations.md) and [Troubleshooting](Troubleshooting.md) for the corresponding scripts and recovery procedures.
