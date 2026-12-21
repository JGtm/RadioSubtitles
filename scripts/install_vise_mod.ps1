# Installer for RadioSubtitulos (GTA VI Police-Radio Subtitles via VISE)
#
# Prompts the user to select their VISE / VODKA / LARP runner folder (no hardcoded
# default path) and cleanly installs or uninstalls the mod:
#   - plugins\radio_subtitles.asi
#   - plugins\radio_subtitles.ini  (preserved if already customized)
#   - plugins\lang\*.tsv           (all translated language packs)
#   - scripts\radio_subtitles.luau
#   - scripts\fonts\subtitle_bold.ttf
#
# Usage:
#   .\scripts\install_vise_mod.ps1
#   .\scripts\install_vise_mod.ps1 -RunnerDir "D:\Games\VODKA"
#   .\scripts\install_vise_mod.ps1 -Uninstall
param(
    [string]$RunnerDir = "",
    [string]$ModRoot = (Join-Path $PSScriptRoot "..\mod_files\vise"),
    [switch]$Uninstall
)

$ErrorActionPreference = "Stop"

# Ensure game is not running so radio_subtitles.asi is not locked
$procs = Get-Process -Name "vodka", "larp", "game_scarlett_master" -ErrorAction SilentlyContinue
if ($procs) {
    Write-Host "[RadioSubtitulos] GTA VI is currently running. Please close it before installing or uninstalling." -ForegroundColor Yellow
    exit 3
}

function Select-RunnerFolder([string]$ActionLabel) {
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = "RadioSubtitulos - Select your VISE-compatible launcher/runner folder (e.g. VODKA or LARP) to $ActionLabel"
        $dlg.ShowNewFolderButton = $false
        $res = $dlg.ShowDialog()
        if ($res -eq [System.Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dlg.SelectedPath)) {
            return $dlg.SelectedPath
        }
        return ""
    } catch {
        $typed = Read-Host "Enter the path to your VISE / VODKA / LARP folder"
        return $typed.Trim('"').Trim()
    }
}

if ([string]::IsNullOrWhiteSpace($RunnerDir)) {
    $label = if ($Uninstall) { "uninstall the mod" } else { "install the mod" }
    Write-Host "[RadioSubtitulos] Please select your VISE runner/launcher folder (where vise.ini / plugins / scripts live)..." -ForegroundColor Cyan
    $RunnerDir = Select-RunnerFolder $label
    if ([string]::IsNullOrWhiteSpace($RunnerDir)) {
        Write-Host "[RadioSubtitulos] Operation cancelled by user." -ForegroundColor Yellow
        exit 0
    }
}

if (-not (Test-Path $RunnerDir)) {
    Write-Host "[RadioSubtitulos] Selected folder does not exist: $RunnerDir" -ForegroundColor Red
    exit 1
}

# Sanity check: warn if the chosen folder does not look like a VISE root
$looksLikeVise = (Test-Path (Join-Path $RunnerDir "vise.ini")) -or
                 (Test-Path (Join-Path $RunnerDir "vise_core.dll")) -or
                 (Test-Path (Join-Path $RunnerDir "plugins"))
if (-not $looksLikeVise) {
    Write-Host "[RadioSubtitulos] Warning: '$RunnerDir' does not look like a VISE folder (vise.ini, vise_core.dll, or plugins folder not found)." -ForegroundColor Yellow
    $ans = Read-Host "Do you want to continue anyway? (Y/N)"
    if ($ans -notin @("y", "Y", "yes", "YES")) {
        Write-Host "[RadioSubtitulos] Cancelled." -ForegroundColor Yellow
        exit 0
    }
}

$pluginsDir = Join-Path $RunnerDir "plugins"
$langDir    = Join-Path $pluginsDir "lang"
$scriptsDir = Join-Path $RunnerDir "scripts"
$fontsDir   = Join-Path $scriptsDir "fonts"

if ($Uninstall) {
    foreach ($p in @(
        (Join-Path $pluginsDir "radio_subtitles.asi"),
        (Join-Path $pluginsDir "radio_subtitles.ini"),
        (Join-Path $pluginsDir "radio_subtitles_asi.log"),
        (Join-Path $pluginsDir "radio_subtitles_es.tsv"),
        (Join-Path $scriptsDir "radio_subtitles.luau"),
        (Join-Path $scriptsDir ".data\radio_subtitles.json")
    )) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    # Only remove unmodified resources shipped with this copy.
    foreach ($rel in @("scripts\fonts\subtitle_bold.ttf","plugins\lang\de-DE.tsv","plugins\lang\es-ES.tsv","plugins\lang\fr-FR.tsv","plugins\lang\hi-IN.tsv","plugins\lang\it-IT.tsv","plugins\lang\pt-BR.tsv","plugins\lang\ru-RU.tsv")) {
        $dst = Join-Path $RunnerDir $rel
        $src = Join-Path $ModRoot ($rel -replace '^scripts\\','')
        if ((Test-Path -LiteralPath $dst -PathType Leaf) -and (Test-Path -LiteralPath $src -PathType Leaf)) {
            if ((Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $src).Hash) {
                Remove-Item -LiteralPath $dst -Force
            }
        }
    }
    Write-Host "[RadioSubtitulos] Mod successfully uninstalled from: $RunnerDir" -ForegroundColor Green
    exit 0
}

$srcAsi = Join-Path $ModRoot "plugins\radio_subtitles.asi"
if (-not (Test-Path $srcAsi)) {
    Write-Host "[RadioSubtitulos] Missing mod file: $srcAsi. Please re-extract the release archive." -ForegroundColor Red
    exit 2
}

New-Item -ItemType Directory -Force -Path $pluginsDir, $langDir, $scriptsDir, $fontsDir | Out-Null

# 1. Native plugin (.asi)
Copy-Item $srcAsi (Join-Path $pluginsDir "radio_subtitles.asi") -Force

# 2. INI config (do not overwrite existing user preference)
$dstIni = Join-Path $pluginsDir "radio_subtitles.ini"
if (-not (Test-Path $dstIni)) {
    Copy-Item (Join-Path $ModRoot "plugins\radio_subtitles.ini") $dstIni -Force
}

# 3. All translated language packs (skip TEMPLATE_EN.tsv if present)
$langFiles = Get-ChildItem (Join-Path $ModRoot "plugins\lang") -Filter "*.tsv" | Where-Object { $_.Name -ne "TEMPLATE_EN.tsv" }
foreach ($lf in $langFiles) {
    Copy-Item $lf.FullName (Join-Path $langDir $lf.Name) -Force
}

# 4. Luau overlay + crisp bold font (loaded relative to scripts\fonts\)
Copy-Item (Join-Path $ModRoot "radio_subtitles.luau") (Join-Path $scriptsDir "radio_subtitles.luau") -Force
if (Test-Path (Join-Path $ModRoot "fonts\subtitle_bold.ttf")) {
    Copy-Item (Join-Path $ModRoot "fonts\subtitle_bold.ttf") (Join-Path $fontsDir "subtitle_bold.ttf") -Force
}

$legacyTsv = Join-Path $pluginsDir "radio_subtitles_es.tsv"
if (Test-Path $legacyTsv) { Remove-Item $legacyTsv -Force }

$langs = ($langFiles | ForEach-Object { $_.BaseName }) -join ", "
Write-Host ""
Write-Host "[RadioSubtitulos] Installation complete in: $RunnerDir" -ForegroundColor Green
Write-Host "  - Native plugin : plugins\radio_subtitles.asi"
Write-Host "  - Configuration : plugins\radio_subtitles.ini"
Write-Host "  - Languages     : $langs"
Write-Host "  - HUD overlay   : scripts\radio_subtitles.luau"
Write-Host "  - Font          : scripts\fonts\subtitle_bold.ttf"
Write-Host ""
Write-Host "Launch GTA VI normally and press INSERT in-game to customize language, position, color, and size." -ForegroundColor Cyan
