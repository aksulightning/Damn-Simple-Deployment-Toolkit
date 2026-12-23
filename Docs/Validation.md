# Compatibility and Hyper-V validation

## Evidence

A Windows Server 2022 GitHub-hosted runner executed the non-destructive suite under Windows PowerShell 5.1.20348.6016. [Run 51402322756](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/actions/runs/51402322756) recorded **24 passes**. It instantiated Forms controls on full Windows, ran a memory-only deployment preview, generated answers and a partition script, and used real DISM to capture, export and reapply a temporary text fixture to a directory. No Windows partition or boot image was applied. See [subsequent runs](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/actions/workflows/checks.yml) for the current revision.

To repeat locally, run `.\Tests\Run.ps1` from x64 Windows PowerShell 5.1. The three runner-only tests exercise Forms, DISM and source packaging on an ephemeral Windows runner. The rest use temporary files or in-memory fixtures. No unit test executes DiskPart, formats a volume, changes domain membership or reboots a machine.

[Run 51407584392](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/actions/runs/51407584392) passed 30 checks including six SMB tests. The SMB tests replace drive operations and console input with in-memory fixtures. They verify the login count, account isolation, failures, retries and cleanup. The end-to-end WinPE connection to Samba remains a lab check.

[Run 51411222135](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/actions/runs/51411222135) passed 34 Windows checks with simulated SMB prompts and drive mappings. A separate Linux job ran a real isolated Samba server and verified the two accounts against the supplied share configuration. Both could write logs and capture files. Catalog creation and modification succeeded only for `dsdt-admin`. See [TwoUser](TwoUser.md) for reproduction and the remaining WinPE checks.

## Intended compatibility

All target rows below remain **unverified**. A passing Windows runner is not evidence that a specific Windows edition deploys or that Forms works in WinPE.

| Target | Intended scope | Required evidence |
| --- | --- | --- |
| Windows 10 and 10 LTSC x64 | Eligible, licensed and supported builds only | Confirm lifecycle, ADK servicing and each edition’s setup |
| Windows 11 and 11 LTSC x64 | Supported mixed-fleet builds on compatible hardware | Validate CPU eligibility, TPM 2.0, Secure Boot, drivers, OOBE and recovery |
| Server 2019 x64 | Compatibility candidate | Qualify separately. Verify tooling support before use. |
| Server 2022 and 2025 x64 | Core and Desktop Experience where the image supplies required components | Validate setup, local admin provisioning, recovery and installed verification task |
| Generalized WIMs | Reviewed amd64 Windows 10.0 family images with real edition metadata | Test every index and custom answer combination |
| Physical x64, Hyper-V Gen 2, VMware UEFI | GPT, Secure Boot enabled and uniquely identifiable local disks | Record model, firmware, controller, NIC, VM settings, media signing and boot results |
| BIOS, ARM64, x86, Windows 11 26H1-specific tooling | Outside this builder’s scope | Do not use this build |

Check [current lifecycle dates](https://learn.microsoft.com/lifecycle/), [ADK coverage](https://learn.microsoft.com/windows-hardware/get-started/adk-install/), [Windows 11 hardware requirements](https://learn.microsoft.com/windows/whats-new/windows-11-requirements) and [Windows Server requirements](https://learn.microsoft.com/windows-server/get-started/hardware-requirements) for the actual SKU. DSDT implements conservative platform checks. They do not certify supported CPU models, graphics, firmware, storage controllers, licensing or release eligibility. Never use direct WIM application to evade vendor requirements.

## Isolated test bench

1. On a dedicated Hyper-V host create a private virtual switch. Provide a disposable lab file server, DHCP and DNS. For join cases use an isolated AD forest, a delegated OU and a separate technician identity. Prevent routes to production. Never use production images containing secrets.
2. Follow the [quick start](QuickStart.md). Build an ISO on an elevated lab build VM with matching patched tools. Record the ADK version, WIM version, media SHA-256, Git commit and component list. Confirm the working WIM is no longer mounted and contains no customer credentials.
3. Create two Gen 2 VMs with unique empty VHDX files, at least 8 GiB fixed RAM, two vCPUs, a 96 GiB boot disk, vTPM and Microsoft Windows Secure Boot. Use the private switch. Never pass through a physical disk. Keep separate baseline checkpoints and a powered-off reference backup.
4. Boot the ISO. Use **Diagnostics → WinPE capabilities** and export WinPE.json. Record the actual WinPE version and whether the Forms probe and all controls work at 1024×768. Exercise the console path on a controlled lab image. From an authorized PE PowerShell console use `& "$env:SystemDrive\DSDT\Boot\Start-DSDT.ps1" -Console -DryRun`. Validate local CIM, storage, DISM, BitLocker provider, DHCP, SMB and source identification. Failure of any required provider blocks qualification.
5. Start with preview. Only authorize a wipe after matching the disposable disk to the VM inventory. Detach the ISO at handoff. Inspect the GPT partition order, EFI boot, WinRE and final installed logs. Run the failure cases on restored VM and share copies.

## Cases to execute

| Scenario | Procedure and expected result |
| --- | --- |
| Windows 11 standalone | Use the Standalone profile, inbox drivers and a unique name. Finish OOBE, boot twice without media and confirm name, workgroup, recovery and Succeeded. |
| Windows Server | Select a verified Server index and the Server profile. Use None for inbox drivers. Set the required administrator password locally. Verify boot, edition and result. |
| Multiple disks | Add a second disk with a distinctive test file. Target only the blank disk. Verify the canary survives. In a separate preview remove or replace the selected VHDX before confirmation. Require rejection. |
| Bad or missing media | On a cloned share alter one byte of a WIM, then test an absent index separately. Expect a pre-wipe error in both cases. Restore the original and compare disk contents. |
| Capacity and confirmation | Attach an undersized VHDX. It must not be selectable. Cancel a valid deployment and then enter an incorrect phrase. The partition table must remain intact. |
| Two-user Samba | Follow the [two-account test](TwoUser.md#3-verify-both-accounts). Deploy on a blank VM as `dsdt-user`, check remote logs and capture to intake. Require admin authentication for catalog changes. |
| Single-user Samba | Use the [single-user bootstrap](Operations.md#single-user-smb-sign-in) and a fresh PE boot. Sign in once. Preview, export diagnostics, reconnect and access a prepared capture intake. Verify the same identity in Samba’s `smbstatus` and confirm deployment files remain read-only. Expect no new SMB prompt. |
| Switch accounts | Cancel or mistype the first login, then retry. Select **Diagnostics → Change SMB user** and sign in with a different lab account. Confirm the old user's access is gone and that a denied capture cannot be written. Check that unrelated drives are untouched. |
| Lost network or bad credentials | Try an invalid account, disconnect the switch and reconnect via diagnostics. Confirm local logging, no automatic wipe and working retries. Test loss during apply only on a disposable disk. |
| Missing drivers | Test unmatched Auto, an explicitly matched signed set and None. Verify mismatches stop before confirmation. Exercise PE NIC and storage driver imports separately. |
| Offline and interactive AD | Test fresh names with a restricted package and a prompted delegated join separately. Check the OU on the DC, reboot and verify secure channel and final local result. |
| Join failure | Use a conflicting account or block DC access after apply. Expect a pending or failed state. Restore connectivity and delegation, retry **without reimaging**, then verify membership. |
| Capture | Refuse an unprepared or encrypted reference and a full intake root. Generalize the test reference and capture. Verify SHA-256 and metadata. Test duplicate names and interrupted capture. No incomplete entry may appear in the catalog. |
| Redeployment | Review and register the capture. Apply it to the second VM with a new name. Verify specialization, boot, recovery, drivers, identity and final result. |
| Boot paths | Repeat with an approved spare USB on isolated hardware and a test-only PXE entry. Check source exclusion, console fallback, boot trust and rollback to the old entry. |
| Failure recovery | Simulate a missing CAB and a failed servicing step. Check that the build releases its mount. Reboot PE after a failed deployment and verify it returns to the menu. |

For every case, record date, operator, Git SHA, kit and OS builds, selected WIM hash and index, firmware, hardware IDs, storage topology, expected outcome, observed outcome, sanitized log path and pass/fail. Keep unexecuted cases open. Require repeatable passes on the exact hardware and recovery procedures before any production rollout.
