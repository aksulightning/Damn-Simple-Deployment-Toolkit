# Domain join and image capture

## Standalone or domain

Leave `EnableDomainJoin` false for workgroup use. A profile requesting a join requires explicit administrator opt-in. For AD set it true, configure `DomainName` and `DefaultOU` in the published Settings, and choose a profile with `Join` set to `Offline` or `Interactive`. Override the profile values in **Edit settings**. Use an AD-capable edition. Check the desired computer name against AD inventory and DNS. Delegate rights only to the intended OU.

### Provision a machine-specific offline package

From a trusted domain-connected admin machine running as the delegated provisioner, use a protected package location as described in [Operations](Operations.md). Ensure only the designated technician can read this machine’s files. Avoid a directory where every deployment reader can retrieve every package.

```powershell
.\Tools\New-JoinPackage.ps1 -Name LAB-PC42 -Domain corp.example.com -OU 'OU=Lab,DC=corp,DC=example,DC=com' -Path '\\join.lab.example\Packages$'
```

The utility checks DNS and calls djoin without account reuse. It creates `LAB-PC42.odj` and a metadata and hash sidecar. A provisioning failure may leave an AD account or partial file. Investigate both before trying again. Do not weaken account ownership policies, delete an existing object automatically or override an account conflict.

Set `JoinShare` on the boot media. Select the same name, domain and OU. DSDT validates the manifest before wiping, checks the local RAM copy again and uses the applied image’s djoin with the offline Windows path. It deletes its temporary copy in a finally block. The OU is fixed during provisioning. The sidecar checks consistency but does not authenticate the publisher. Protect both files and remove the server pair after use. Investigate any exposure as an account credential incident.

After boot, complete Windows setup. The temporary verifier checks the installed name, AD domain and secure channel. Keep the machine connected to AD DNS and a reachable DC for verification. A DC outage leaves verification pending. Do not mistake an offline provisioning request for verified membership.

### Interactive join or safe retry

Finish setup and sign in as an authorized local administrator. In an elevated Windows PowerShell console run the following command. This is also the retry path for a failed offline request that left the machine in a workgroup.

```powershell
& "$env:SystemRoot\DSDT\Complete.ps1" -Join
```

Supply delegated credentials at the prompt. The script checks DNS SRV records and DC discovery, then calls Add-Computer with the selected OU if supplied. Restart Windows after `RebootRequired`. A temporary startup/logon task verifies membership. It removes itself and the DSDT state on success. A pending interactive join requires the elevated command above.

For `VerificationRetry`, restore AD network and time service, then run `Complete.ps1` **without** `-Join`. If the machine is already in a different domain or its name is unexpected, the script stops. Review the local result, `%SystemRoot%\debug\NetSetup.log` and account ownership. Follow [Microsoft domain join guidance](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/active-directory-domain-join-permissions) and [account reuse troubleshooting](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/failure-when-you-use-an-existing-computer-account-to-join-a-domain). A join problem does not require wiping Windows.

## Generalize, capture and redeploy

1. Build a clean, licensed reference VM in a workgroup. Prefer Audit Mode. Fully decrypt its Windows volume, finish servicing, remove secrets, private data, answer files containing credentials and unrelated deployment logs. Check for pending restarts. Back up or checkpoint before generalizing.
2. On the running reference, run `.\Tools\Prepare-ReferenceImage.ps1 -WhatIf`, read the warning, then run without `-WhatIf`. Verify the computer name before typing confirmation. Sysprep runs with `/generalize /oobe /shutdown`. Stop on any error and review the Sysprep Panther logs.
3. After shutdown, boot **directly into DSDT WinPE**. Booting the reference OS consumes its generalized state. Use **Capture Image**, choose the offline Windows volume, enter a short new image ID and description and choose a configured intake root. With [TwoUser](TwoUser.md), either account can capture. Use `dsdt-admin` for registration after review. With single-user sign-in, the active SMB account needs access to this intake. For a separate capture account use `PerServer` with a dedicated intake host. Confirm the summary.
4. DSDT checks the BitLocker provider, the offline `IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE` state, access, existing names and free space. Plan for the used bytes of the source plus 1 GiB. The destination must be remote. DISM captures only the Windows partition into a unique temporary WIM. The engine checks its single amd64 index, hashes it, then renames it and its sidecar without replacing files.
5. On a technician PC, independently inspect the source, provenance, image contents and sidecar. Protect the intake during review. A matching checksum alone does not establish trust. The two-file publish is not an atomic transaction. A WIM without its matching JSON remains unregistered. Quarantine orphaned files.
6. As an image publisher, register the reviewed capture and validate the share.

```powershell
.\Tools\Register-Capture.ps1 -Path D:\Lab\DSDT -Source '\\capture.lab.example\Intake$\LabGold.wim' -DriverGroup Windows11
.\Tools\Test-DeploymentShare.ps1 -Path D:\Lab\DSDT
```

7. Boot a **different disposable VM**. Choose **Custom Corporate Image** and the new catalog entry. Use a fresh name and an appropriate driver choice. Preview, deploy and verify the resulting Windows installation. The deployment creates new EFI, MSR and recovery partitions. A captured WIM must contain a usable WinRE payload for recovery setup.

Consult [Windows Setup states](https://learn.microsoft.com/windows-hardware/manufacture/desktop/windows-setup-states), [Sysprep](https://learn.microsoft.com/windows-hardware/manufacture/desktop/sysprep--system-preparation--overview) and [DISM image management](https://learn.microsoft.com/windows-hardware/manufacture/desktop/dism-image-management-command-line-options-s14) before qualifying a new reference image.
