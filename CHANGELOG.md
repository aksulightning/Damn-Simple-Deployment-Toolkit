# Changelog

## 0.1.0-dev · 2026-12-23

Added language, keyboard and Windows time zone dropdowns in Manager profiles, deployment defaults and the WinPE GUI. Each profile can inherit the three settings independently.

Added [DSDT Manager](Docs/Manager.md), a Windows Forms editor for local and SMB deployment shares. Manager validates edits, checks for conflicting changes, supports read-only inspection and reuses the technician tools. Capture registration can pin the checksum reviewed by the administrator.

Added optional `TwoUser` sign-in with `dsdt-user` and `dsdt-admin`, an example Samba configuration and isolated permissions tests. Both accounts can deploy, log and capture. Only the administrator can change the catalog with these permissions.

The bootstrap template uses `SingleUser` for one SMB sign-in per WinPE session. Existing bootstraps without `SmbAuthentication` use one login per server. Rebuild boot media to enable the updated network module. Diagnostics includes **Change SMB user**.

Initial lab implementation for amd64 UEFI WinPE and Windows PowerShell 5.1.

- Added local boot code, JSON profiles, GUI and console paths, simulation and read-only deployment preview.
- Added ISO/WIM/ESD import, image verification, guarded GPT preparation, DISM application, scoped driver injection, answer templates, boot and WinRE setup.
- Added offline and interactive AD paths, installed verification, capture preparation, publication and administrator registration.
- Added ADK media scripts, Windows checks, source packaging and lab procedures.

No production or hardware qualification is implied. See [validation](Docs/Validation.md).
