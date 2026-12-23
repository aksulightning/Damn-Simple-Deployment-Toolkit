# Two Samba accounts

Choose `TwoUser` when technicians can deploy Windows and capture reference images, and only administrators should update the shared library. `SingleUser` stays the default. `PerServer` remains available for sites with a different login on each server.

| Operation | `dsdt-user` | `dsdt-admin` |
| --- | --- | --- |
| Read deployment files, traverse folders and execute approved tools | Yes | Yes |
| Install Windows on the selected computer after confirmation | Yes | Yes |
| Write deployment logs and export diagnostics | Yes | Yes |
| Create, verify, rename and clean up captures in the intake | Yes | Yes |
| Copy files into the deployment share, create, write or modify images, drivers, configuration and templates | Denied | Yes |
| Register a reviewed capture for deployment | Denied | Yes |

WinPE offers both names, with `dsdt-user` selected first. Enter the selected account's password once at the protected console prompt. The main menu shows the active account. To switch, select **Diagnostics → Change SMB user**. DSDT releases its own mappings and asks for a fresh sign-in. The accounts are alternatives for the current session. Deployment never silently switches to the administrator.

**Samba and filesystem permissions enforce access.** Selecting the mode does not create accounts or change an existing server. A reader can copy readable data out. Only administrators can write it back to the catalog. Disk selection, image verification and wipe confirmation apply to both accounts. WinPE executes its trusted local code. A share login does not grant AD join rights.

## 1. Configure a standalone Samba server

The example uses a fresh Debian-style Samba server named `nas`. Use an isolated deployment LAN. Keep the two passwords distinct. Use your NAS permissions UI for an appliance or existing storage. Do not run first-install commands over a live deployment tree.

On a new server with Samba installed, run the following from the source directory. Use a dedicated `dsdt` group containing only these accounts.

```sh
sudo groupadd --system dsdt
sudo useradd --system --no-create-home --gid dsdt --shell /usr/sbin/nologin dsdt-admin
sudo useradd --system --no-create-home --gid dsdt --shell /usr/sbin/nologin dsdt-user
sudo smbpasswd -a dsdt-admin
sudo smbpasswd -a dsdt-user
sudo sh Samba/Prepare-Directories.sh
```

The [directory helper](../Samba/Prepare-Directories.sh) refuses an existing `/srv/dsdt`. For existing NAS shares, apply these equivalent access rules. Keep all three paths separate and prevent write access through parent shares, alternate exports or links.

| Share | Linux directory | Access |
| --- | --- | --- |
| `DSDT` | `/srv/dsdt/deployment` | Owner `dsdt-admin` can modify. Group `dsdt` can read and traverse. |
| `DSDT-Logs` | `/srv/dsdt/logs` | Both accounts can write. |
| `DSDT-Captures` | `/srv/dsdt/captures` | Both accounts can write. Administrators can retrieve captures for review. |

Review [dsdt.conf](../Samba/dsdt.conf). The deployment share is read-only with a Samba `write list` exception for the administrator. The other shares allow writes by the two accounts. Each share requires SMB encryption. Keep the host's authentication and signing policies in force. Install the file at `/etc/samba/dsdt.conf`, back up your Samba configuration and add this line at the end of `/etc/samba/smb.conf`. Avoid duplicate share definitions.

```ini
include = /etc/samba/dsdt.conf
```

Run `sudo testparm -s` and check the effective paths, allowed users and write lists before reloading the service with `sudo systemctl reload smbd`. On existing trees, verify group read and directory traversal throughout the catalog. Give approved executable tools mode `0750` with owner `dsdt-admin` and group `dsdt`. Ordinary data files need no execute bit. Do not grant the accounts Samba superuser rights.

Each shared account represents all its operators. Anyone with the operator password can change files in the two writable areas. Archive logs separately if audit retention matters. Treat incoming WIMs as untrusted until reviewed. Do not publish the intake as a deployment image source. Keep machine-specific domain join packages off these three shares.

## 2. Configure Windows and build media

On the technician PC, connect to `\\nas\DSDT` as `dsdt-admin`. Initialize the catalog, import licensed media following [Quick Start](QuickStart.md), then validate the published files. If the share is already prepared, skip initialization.

```powershell
.\Tools\Initialize-DeploymentShare.ps1 -Path '\\nas\DSDT'
```

For an existing `Boot\Bootstrap.local.json`, set `"SmbAuthentication": "TwoUser"` and update its UNC roots. For a new installation copy the [example bootstrap](../Boot/Bootstrap.TwoUser.json) to that local filename and replace `nas` with the actual host. The bootstrap contains no passwords. Keep `JoinShare` empty unless the selected account is specifically authorized to retrieve the requested package.

```powershell
.\Tools\Test-DeploymentShare.ps1 -Path '\\nas\DSDT'
.\Build\Build-WinPE.ps1 -Share '\\nas\DSDT' -Bootstrap .\Boot\Bootstrap.local.json -Output D:\Lab\TwoUser01
```

Use a fresh output directory and update your boot media. Changing only the server configuration cannot update the code inside an existing WinPE image.

## 3. Verify both accounts

1. On a disposable VM, choose `dsdt-user`. Run **Preview only**, export diagnostics, then perform a confirmed test deployment. Check the log share and the resulting Windows installation. The installed verifier retains its own local result and does not inherit the WinPE login.
2. On a prepared reference VM, use the same operator account for **Capture Image**. Verify the WIM and sidecar appear only in the capture share. Check that the account cannot create or change a file in a disposable copy of the deployment catalog.
3. Switch accounts through Diagnostics. Use `dsdt-admin` on the technician PC for [capture review and registration](JoinAndCapture.md). Verify the catalog contains the newly reviewed image. Confirm that a bad admin password does not fall back to another user.

For an isolated permissions check, run the following from the repository root on a Docker host. It creates a disposable Samba server with test accounts inside the container. No host paths or external network are attached at runtime.

```sh
docker build -f Tests/Samba.Dockerfile -t dsdt-samba-test .
docker run --rm --network none dsdt-samba-test
```

This exercises real SMB file operations with small text fixtures and checks POSIX execute permission. It does not boot WinPE or install Windows. See the [Samba configuration reference](https://www.samba.org/samba/docs/current/man-html/smb.conf.5.html) for the share and file permission settings.
