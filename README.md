# Damn Simple Deployment Toolkit

**Powered by PowerShell & WinPE** · 0.1.0-dev · [Windows checks](https://github.com/aksulightning/Damn-Simple-Deployment-Toolkit/actions/workflows/checks.yml)

DSDT installs a selected Windows WIM index, captures generalized reference machines and diagnoses boot or network problems. A technician boots trusted x64 WinPE media and connects to an SMB share. The share holds images, drivers and JSON. There is no backend service or resident management agent.

**Lab build.** A real deployment erases the entire selected disk. Start with the memory-only simulation, then use an isolated disposable Generation 2 VM. The Windows checks cover scripts and a small DISM fixture. Real ADK, WinPE, setup, Active Directory and hardware validation remain open in [TASKS.md](TASKS.md).

## Try it without media

Run from the repository root in 64-bit Windows PowerShell 5.1. The simulation uses sample hardware and an in-memory image record. It never invokes a disk, network, domain, capture or reboot command.

```powershell
.\Boot\Start-DSDT.ps1 -Simulation
.\Boot\Start-DSDT.ps1 -Simulation -Console -NonInteractive
.\Tests\Run.ps1
```

Choose **Deploy Windows**, accept the sample defaults and select the simulated disk. The preview labels unexecuted stages as planned. **Back** at the main simulation menu exits. Use `-Console` to force text controls. In real WinPE, **Preview only** verifies the chosen image and hardware and stops before confirmation.

## DSDT Manager

Open the desktop editor from a trusted local copy on a Windows technician PC. Use 64-bit Windows PowerShell 5.1. Start with the bundled profiles in read-only mode or open a prepared Samba share with your existing Windows connection.

```powershell
.\Manager\Start-DSDTManager.ps1 -ReadOnly
.\Manager\Start-DSDTManager.ps1 -Path '\\nas\DSDT'
```

[Manager guide](Docs/Manager.md) covers profile editing, imports, drivers, sign-in settings, offline domain join, captures, boot media and logs. **Open** changes the active share. **Users and permissions** changes the local bootstrap for the next WinPE build. Server permissions still govern writes.

## Samba sign-in

Use `"SmbAuthentication": "SingleUser"` in `Boot\Bootstrap.local.json` and rebuild WinPE. Sign in once for deployment, logs, capture, diagnostic exports and any authorized offline join share. [See the Samba example](Docs/Operations.md#single-user-smb-sign-in) for permissions and separate-server support.

For a deployment operator and a publisher, choose [TwoUser](Docs/TwoUser.md). `dsdt-user` can install Windows, save logs and capture images. `dsdt-admin` can also update the deployment catalog. The optional Samba configuration and directory helper are included.

## Administrator guides

| Task | Where to start |
| --- | --- |
| Create a first lab deployment from licensed media | [Quick start](Docs/QuickStart.md) |
| Configure shares, profiles, drivers, ISO, USB and PXE | [Operations and security](Docs/Operations.md) |
| Join an existing domain or capture and redeploy a reference | [Domain join and capture](Docs/JoinAndCapture.md) |
| Investigate failures and update safely | [Troubleshooting](Docs/Troubleshooting.md) |
| Check support boundaries and reproduce tests | [Compatibility and Hyper-V](Docs/Validation.md) |

## What runs where

| Location | Responsibility |
| --- | --- |
| `Manager/` | Windows Forms editor for administrators on full Windows |
| `Build/` and `Tools/` | Technician scripts for ADK media, imports, verification and source packaging |
| `Boot/` | WinPE startup, local share endpoints, installed Windows verifier |
| `Modules/` | One engine for GUI and console. Storage is isolated from diagnostics. |
| `DeploymentShare/` | Initial configuration and pinned answer templates. The initializer creates empty data folders. |
| `Tests/` | Dependency-free checks, run on Windows PowerShell 5.1 |

WinPE runs code from local boot media. It opens the WIM read-only, verifies its digest and index, checks capacity and identity, and waits for a typed confirmation. DiskPart creates GPT partitions using free letters. DISM applies Windows and selected drivers. The engine stages a Panther answer, calls BCDBoot, registers available WinRE and stages post-install checks. A successful PE run means **AwaitingWindowsSetup**. A temporary scheduled task in Windows verifies setup, name and requested domain trust before recording **Succeeded** locally.

No OS binaries, drivers, ADK, accounts, credentials or sample deployable WIM records are included. Obtain and license these separately. The toolkit needs no internet during deployment. Choose an edition and setup process suitable for your network and licensing requirements.
