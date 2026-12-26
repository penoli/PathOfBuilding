# Makes an installed Path of Building update from this fork instead of from the official repository.
# Close Path of Building first. Undo by putting manifest.xml.bak back.
param(
    [Parameter(Mandatory)][string]$Repo,
    [string]$Path = "$env:APPDATA\Path of Building Community"
)
$ErrorActionPreference = "Stop"
$file = Join-Path $Path "manifest.xml"
$text = [IO.File]::ReadAllText($file)
if (-not (Test-Path "$file.bak")) { Copy-Item $file "$file.bak" }
$text = $text -replace 'https://raw\.githubusercontent\.com/[^/]+/PathOfBuilding[^/]*/', "https://raw.githubusercontent.com/$Repo/"
$text = $text -replace '(<Version[^>]*branch=")[^"]*"', '${1}patched"'
[IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding $false))
"Path of Building in '$Path' now updates from $Repo"
