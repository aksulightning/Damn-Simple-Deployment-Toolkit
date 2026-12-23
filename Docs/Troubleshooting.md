# Troubleshooting and updates

## Find the last completed stage

In PE, open **Diagnostics → View logs**. Capture the deployment ID before shutting down. Each operation writes under `%TEMP%\DSDT\<ID>`. This is volatile RAM. **Export diagnostics** sends hardware, storage details and available runs to a configured log root. An authorized technician can also copy the run to restricted persistent storage. Do not copy domain packages into logs.

After Windows application, the engine persists logs to `%SystemRoot%\DSDT\Logs\<ID>` on the target and attempts a copy to `LogShare\<name>\<ID>`. A run contains Deployment.log, Hardware.json, DeploymentResult.json and applicable DISM logs. The remote copy is best effort. Windows SYSTEM does not inherit the PE SMB identity, so the installed local result is authoritative. Grant per-computer access only if remote updates are needed. Do not put credentials in the state file.

| Result or symptom | What to check | Safe response |
| --- | --- | --- |
| PreviewOnly | Simulation or dry run | No deployment occurred. Read the planned steps. |
| No menu or no GUI | PowerShell and component versions, Startnet.cmd, 1024×768 display | Test console mode on the same media. Check `wpeinit.log` and the build log. |
| No NIC, IP or SMB | Hardware and Network diagnostics, DHCP, name resolution, credentials and SMB rights | Add the specific WinPE NIC driver, renew DHCP or select a verified static configuration. Test read-only access. Use **Reconnect share** after restoring the network. Choose **Change SMB user** to replace a login. Restart PE if Windows still has stale sessions. |
| Another SMB prompt | Check the booted image version, `SmbAuthentication`, server names and the first login result. | Use `SingleUser` for trusted servers sharing one account. Rebuild the boot media. Failed or cancelled logins are discarded. The installed Windows AD prompt is separate. |
| TwoUser account menu missing | Verify `SmbAuthentication` is `TwoUser` in the local bootstrap used for the build. | Rebuild and boot the new image. Sign in with the intended account. Confirm the operator cannot change the image library. |
| Logs or capture denied | Verify share and filesystem ACLs for the signed-in user. | Grant only the intended drop or intake permissions. Check local PE logs before reboot. Keep the image catalog read-only. |
| Missing disk | WinPE storage driver, firmware mode, unique ID, removable flag and source detection | Add the correct storage driver or boot a marked ISO. Inspect the controller. Never circumvent identity checks. |
| Missing match or index | Profile type, Enabled, DriverGroup, aliases, metadata and checksum | Run `Test-DeploymentShare.ps1`. Import trusted media under a new ID. Choose None only where inbox drivers are sufficient. |
| Failed after confirmation | Last stage, native exit code, Apply.log or Drivers.log | Keep PE running and preserve logs. A partially written disk is unsafe to boot. Resolve the cause and start a fresh reviewed deployment only when authorized. |
| Boot fails | UEFI entry, selected disk, EFI files, platform trust, multiple attached disks | Remove boot media, check boot order and trust chain. Review BCDBoot output. Never turn off Secure Boot to continue. |
| AwaitingWindowsSetup | Panther setupact.log and setuperr.log, OOBE and scheduled task | Finish the required screens. Check `Get-ScheduledTask -TaskName 'DSDT-Verify-*'`. Run the installed verifier elevated after setup if it did not trigger. |
| JoinPending or JoinRetry | DNS SRV records, DC reachability, time, OU rights, existing computer object | Follow [join recovery](JoinAndCapture.md). Preserve the installation. |
| RebootRequired or VerificationRetry | Computer restart and domain trust | Reboot after joining. Restore DC access and rerun verification before declaring success. |
| Capture blocked | Volume visibility, BitLocker, Sysprep state, quota and destination permissions | Fully decrypt and generalize the reference. Verify the intake account can rename and delete its own files. Review any orphan before retrying. |
| Captured | Matching WIM, JSON, SHA-256 and provenance | Import separately after review. Capture alone does not publish to the catalog. |

The PowerShell diagnostic shell is opt-in on boot media. It has administrative access. Use it only under technician supervision. Static IP changes affect PE networking for that boot. The diagnostic menu does not offer a disk wipe, repair or image application command.

## Failed build

Check the matching ADK paths, amd64 en-US CAB files, Windows servicing requirements and free space. Inspect mounts before taking action. Close file handles and use the exact mount path printed by the failed build. Never discard an unrelated mount.

```powershell
Get-WindowsImage -Mounted
# Only after checking ownership and confirming this failed mount
Dismount-WindowsImage -Path 'D:\Lab\Build01\WinPE\mount' -Discard
```

Keep the previous working build and use a new output directory. Review the technician computer’s `%SystemRoot%\Logs\DISM\dism.log`. Investigate pending servicing restarts before retrying.

## Update or roll back

1. Save a versioned offline backup of the current share, ACLs, boot media and image checksums. Preserve a matching pair of boot templates and share templates.
2. Review the proposed Git revision and [changelog](../CHANGELOG.md). Run `.\Tests\Run.ps1`. Rehearse on a copy of the share. The initializer preserves existing files and does not migrate changed schemas.
3. Validate with `Test-DeploymentShare.ps1`, then test in isolated VMs. Changes to ordinary settings, images and installed OS drivers need no rebuild. Changes to bootstrap endpoints, code, templates, the kit or PE drivers require new media.
4. Switch only after lab approval. Keep the last working ISO, PXE entry and share snapshot. Roll back the matching pair if needed. Retiring a build cannot reverse a disk wipe.
5. For source distribution run `.\Build\New-SourcePackage.ps1` in a reviewed Git checkout. It archives committed, allowlisted source and creates a SHA-256 sidecar. Verify the package contents and hash. Store site-specific configuration separately.
