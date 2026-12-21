@echo off
rem hostd-toolkit launcher: double-click it.
rem It starts hostd-toolkit.ps1 in a PowerShell window (minimized after the first start) and opens the dashboard.
rem -ExecutionPolicy Bypass applies to this one PowerShell process only: it lets Windows run this downloaded script.
rem The window stays in the taskbar while hostd-toolkit runs. To stop it, use "Quit" in the dashboard.
if exist "%~dp0data\hostd-password.dat" (
  start "hostd-toolkit" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0hostd-toolkit.ps1"
) else (
  start "hostd-toolkit" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0hostd-toolkit.ps1"
)
