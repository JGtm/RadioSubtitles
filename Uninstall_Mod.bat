@echo off
REM ============================================================
REM  RadioSubtitulos - Uninstaller for GTA VI (VISE)
REM  Cleanly removes all mod files from your VISE/VODKA folder.
REM ============================================================
cd /d "%~dp0"
powershell -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install_vise_mod.ps1" -Uninstall %*
echo.
pause
