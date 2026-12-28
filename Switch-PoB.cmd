@echo off
rem Shows which Path of Building (PoE 1) is installed, and switches it to the patched version or back.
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

function Get-Copy($folder) {
    # Describes the Path of Building in a folder, or returns nothing if it can't be switched
    if (-not $folder) { return }
    $file = [IO.Path]::Combine($folder, 'manifest.xml')
    if (-not [IO.File]::Exists($file)) { return }
    $text = [IO.File]::ReadAllText($file)
    if ($text -notmatch '<Version[^>]*\sbranch="([^"]*)"') { return }
    $branch = $Matches[1]
    if ($text.Contains($patched)) { $source = 'patched' }
    elseif ($text.Contains($official)) { $source = 'official' }
    else { return }
    $version = if ($text -match '<Version[^>]*\snumber="([^"]*)"') { $Matches[1] } else { '?' }
    # The program files show which version is really installed, the manifest shows where updates come from
    # (the first patched version had no 'Patched Version' label in Main.lua, but has patch330 in Data.lua)
    $installed = 'official'
    foreach ($marker in @('Main.lua', 'Patched Version'), @('Data.lua', 'patch330')) {
        $program = [IO.Path]::Combine($folder, 'Modules', $marker[0])
        if ([IO.File]::Exists($program) -and [IO.File]::ReadAllText($program).Contains($marker[1])) { $installed = 'patched' }
    }
    $status = "$installed version $version"
    if ($installed -ne $source) { $status += ", will update to the $source version" }
    [pscustomobject]@{ Folder = (Resolve-Path -LiteralPath $folder).ProviderPath.TrimEnd('\'); File = $file; Text = $text
        Branch = $branch; Source = $source; Installed = $installed; Status = $status }
}

function Find-Folders {
    Join-Path $env:APPDATA 'Path of Building Community'
    # Copies that are open, and copies that have a shortcut
    Get-Process | Where-Object { $_.Path -and $_.Path -like '*\Path of Building*.exe' } | ForEach-Object { Split-Path $_.Path }
    try {
        $shell = New-Object -ComObject WScript.Shell
        $places = @('Desktop', 'CommonDesktopDirectory', 'Programs', 'CommonPrograms' | ForEach-Object { [Environment]::GetFolderPath($_) })
        $places += Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
        foreach ($place in $places) {
            if (-not $place) { continue }
            Get-ChildItem -LiteralPath $place -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                $target = $shell.CreateShortcut($_.FullName).TargetPath
                if ($target -like '*\Path of Building*.exe') { Split-Path $target }
            }
        }
    }
    catch { Write-Host 'Could not look for shortcuts, so other copies of Path of Building may be missing here.' }
}

try {
    if ($env:SWITCH_PATH) { $copies = @(Get-Copy $env:SWITCH_PATH) }
    else {
        $copies = @(Get-Copy $env:SWITCH_HERE)
        if (-not $copies) {
            $seen = @{}
            $copies = @(Find-Folders | ForEach-Object { Get-Copy $_ } | Where-Object {
                $new = -not $seen.ContainsKey($_.Folder); $seen[$_.Folder] = $true; $new })
        }
    }
    if (-not $copies) {
        throw "No Path of Building for PoE 1 that can be switched was found. Install the official one first, or put this file in its folder and run it from there."
    }
    $copy = $copies[0]
    if ($copies.Count -gt 1) {
        Write-Host 'You have more than one Path of Building:'
        for ($i = 0; $i -lt $copies.Count; $i++) { Write-Host "  $($i + 1). $($copies[$i].Folder)`n     $($copies[$i].Status)" }
        $choice = 0
        if (-not [int]::TryParse((Read-Host 'Type the number of the one you use'), [ref]$choice) -or $choice -lt 1 -or $choice -gt $copies.Count) {
            throw 'That is not one of the numbers, so nothing was changed.'
        }
        $copy = $copies[$choice - 1]
    }
    Write-Host "Path of Building: $($copy.Folder)"
    Write-Host "Now: $($copy.Status)" -ForegroundColor Cyan

    $to = 'patched'
    if ($copy.Source -eq 'patched') {
        if ((Read-Host 'Type Y to go back to the official version, or press Enter to keep the patched one') -eq 'Y') { $to = 'official' }
    }
    if ($to -eq 'patched') { $url = $patched; $branch = 'patched' } else { $url = $official; $branch = 'master' }

    # Saving the options in Path of Building used to change the branch, which stopped the patched updates
    if ($to -ne $copy.Source -or ($to -eq 'patched' -and $copy.Branch -ne 'patched')) {
        while (Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith("$($copy.Folder)\", 'OrdinalIgnoreCase') }) {
            Write-Host 'Path of Building is open. Save your build and close it.' -ForegroundColor Yellow
            if ($env:SWITCH_NOPAUSE -or (Read-Host 'Then press Enter to try again, or type N to cancel') -eq 'N') { throw 'Nothing was changed.' }
        }
        # It may have changed its files while it was open
        $copy = Get-Copy $copy.Folder
        if (-not $copy) { throw 'Path of Building changed while it was open. Run this again.' }
        $text = $copy.Text.Replace($official, $url).Replace($patched, $url) -replace '(<Version[^>]*\sbranch=")[^"]*"', ('${1}' + $branch + '"')
        [IO.File]::WriteAllText($copy.File, $text, (New-Object Text.UTF8Encoding $false))
        Write-Host "Done. Updates now come from the $to version."
    }
    Write-Host ''
    if ($copy.Installed -ne $to) {
        Write-Host "To finish, start Path of Building, wait for 'Update Ready' at the bottom left, and click it to get the $to version."
    }
    Write-Host "The patched version shows a green 'Patched Version' at the bottom left. The official one shows 'PoB Community Fork'."
    if ($to -eq 'patched' -and $copy.Installed -eq 'patched') { Write-Host "If the green text isn't there yet, install the next update." }
    $exe = [IO.Path]::Combine($copy.Folder, 'Path of Building.exe')
    if (-not $env:SWITCH_NOPAUSE -and [IO.File]::Exists($exe)) {
        if ((Read-Host 'Type Y to start this Path of Building now, or press Enter to close') -eq 'Y') {
            Start-Process -FilePath $exe -WorkingDirectory $copy.Folder
        }
    }
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
