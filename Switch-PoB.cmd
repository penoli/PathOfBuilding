@echo off
rem Switches an installed Path of Building (PoE 1) to the patched version, or back to the official one.
rem Usage: double-click it, or run: Switch-PoB.cmd ["folder of Path of Building"]
setlocal
set "SWITCH_SELF=%~f0"
set "SWITCH_HERE=%~dp0"
set "SWITCH_PATH=%~1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SWITCH_SELF); & ([scriptblock]::Create($t.Substring($t.LastIndexOf('#--- script ---'))))"
set "RESULT=%ERRORLEVEL%"
echo.
if not defined SWITCH_NOPAUSE pause
exit /b %RESULT%

#--- script ---
$ErrorActionPreference = 'Stop'
$official = 'https://raw.githubusercontent.com/PathOfBuildingCommunity/PathOfBuilding/'
$patched = 'https://raw.githubusercontent.com/penoli/PathOfBuilding/'
try {
    if ($env:SWITCH_PATH) { $folders = @($env:SWITCH_PATH) }
    else { $folders = @($env:SWITCH_HERE, (Join-Path $env:APPDATA 'Path of Building Community')) }
    $folder = $folders | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'manifest.xml') } | Select-Object -First 1
    if (-not $folder) {
        throw "Path of Building wasn't found. Install it first, or put this file in its folder and run it from there."
    }
    $folder = (Resolve-Path -LiteralPath $folder).ProviderPath.TrimEnd('\')
    $file = Join-Path $folder 'manifest.xml'
    $text = [IO.File]::ReadAllText($file)
    if ($text -notmatch '<Version[^>]*\sbranch="[^"]*"') { throw "$folder isn't a normal installation, so it can't be switched." }
    if ($text.Contains($official)) { $from = $official; $to = $patched; $branch = 'patched'; $name = 'patched' }
    elseif ($text.Contains($patched)) { $from = $patched; $to = $official; $branch = 'master'; $name = 'official' }
    else { throw "$folder isn't the official Path of Building for PoE 1, so nothing was changed." }

    Write-Host "Found Path of Building in $folder"
    if ($name -eq 'official') {
        Write-Host 'It already uses the patched version.'
        if ((Read-Host 'Type Y to go back to the official version, or press Enter to keep it') -ne 'Y') { exit 0 }
    }
    $running = Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith("$folder\", 'OrdinalIgnoreCase') }
    if ($running) { throw 'Path of Building is open. Save your build, close it, and run this again.' }

    $text = $text.Replace($from, $to) -replace '(<Version[^>]*\sbranch=")[^"]*"', ('${1}' + $branch + '"')
    [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding $false))
    Write-Host ''
    Write-Host "Done. Start Path of Building, wait for 'Update Ready' at the bottom left, and click it to get the $name version."
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
