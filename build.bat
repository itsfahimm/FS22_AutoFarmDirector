@echo off
title Build FS22_AutoFarmDirector
setlocal

set "PROJECT_DIR=%~dp0"
set "ZIP_NAME=FS22_AutoFarmDirector.zip"
set "OUT_ZIP=%PROJECT_DIR%%ZIP_NAME%"
set "MODS_DIR=E:\Documents\My Games\FarmingSimulator2022\mods"

if exist "%OUT_ZIP%" del /f /q "%OUT_ZIP%"

echo Packaging %ZIP_NAME%...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "Add-Type -AssemblyName System.IO.Compression.FileSystem; " ^
  "$root = (Resolve-Path '%PROJECT_DIR%').Path.TrimEnd('\'); " ^
  "$zipPath = '%OUT_ZIP%'; " ^
  "$zip = [System.IO.Compression.ZipFile]::Open($zipPath, 'Create'); " ^
  "$files = @('modDesc.xml', 'icon.dds'); " ^
  "$scriptFiles = Get-ChildItem -Path (Join-Path $root 'scripts') -Recurse -File | ForEach-Object { $_.FullName.Substring($root.Length + 1) }; " ^
  "$all = $files + $scriptFiles; " ^
  "foreach ($rel in $all) { " ^
  "  $full = Join-Path $root $rel; " ^
  "  if (Test-Path $full) { " ^
  "    $entry = $rel.Replace('\', '/'); " ^
  "    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $full, $entry, 'Optimal') | Out-Null; " ^
  "    Write-Host ('  + ' + $entry); " ^
  "  } " ^
  "} " ^
  "$zip.Dispose();"

if not exist "%OUT_ZIP%" (
  echo [ERROR] Failed to create %ZIP_NAME%
  exit /b 1
)

if exist "%MODS_DIR%" (
  copy /y "%OUT_ZIP%" "%MODS_DIR%\%ZIP_NAME%" >nul
  echo.
  echo [OK] Copied to: %MODS_DIR%\%ZIP_NAME%
) else (
  echo.
  echo [WARN] Mods folder not found at: %MODS_DIR%
  echo [OK] Built at: %OUT_ZIP%
)

echo.
pause
