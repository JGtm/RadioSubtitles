@echo off
REM ============================================================
REM  RadioSubtitulos - Automatic Installer for GTA VI (VISE)
REM  Installs the mod into your selected VISE/VODKA/LARP folder
REM  (no Python, no ScriptHook, no admin rights required).
REM ============================================================
cd /d "%~dp0"
powershell -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install_vise_mod.ps1" %*
echo.
pause
