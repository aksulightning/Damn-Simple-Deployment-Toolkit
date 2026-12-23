@echo off
wpeinit
if errorlevel 1 echo Network initialization failed. Use DSDT diagnostics.
:menu
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%SystemDrive%\DSDT\Boot\Start-DSDT.ps1"
if errorlevel 1 echo DSDT stopped. Check local logs and boot configuration.
pause
goto menu
