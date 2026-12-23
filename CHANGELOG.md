# Changelog

## 0.1.0-dev · 2026-12-23

Added optional `TwoUser` sign-in with `dsdt-user` and `dsdt-admin`, an example Samba configuration and isolated permissions tests. Both accounts can deploy, log and capture. Only the administrator can change the catalog with these permissions.

The bootstrap template uses `SingleUser` for one SMB sign-in per WinPE session. Existing bootstraps without `SmbAuthentication` use one login per server. Rebuild boot media to enable the updated network module. Diagnostics includes **Change SMB user**.

Initial lab implementation for amd64 UEFI WinPE and Windows PowerShell 5.1.

- Added local boot code, JSON profiles, GUI and console paths, simulation and read-only deployment preview.
- Added ISO/WIM/ESD import, image verification, guarded GPT preparation, DISM application, scoped driver injection, answer templates, boot and WinRE setup.
- Added offline and interactive AD paths, installed verification, capture preparation, publication and administrator registration.
- Added ADK media scripts, Windows checks, source packaging and lab procedures.

No production or hardware qualification is implied. See [validation](Docs/Validation.md).
