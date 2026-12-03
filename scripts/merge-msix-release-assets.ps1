[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [ValidatePattern('^v\d+\.\d+\.\d+$')]
  [string]$Version,
  [Parameter(Mandatory)]
  [ValidateNotNullOrEmpty()]
  [string]$ReleaseDirectory,
  [ValidateSet('x64')]
  [string]$Architecture = 'x64'
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not [IO.Path]::IsPathRooted($ReleaseDirectory)) { $ReleaseDirectory = Join-Path $repoRoot $ReleaseDirectory }
$ReleaseDirectory = [IO.Path]::GetFullPath($ReleaseDirectory)
if (-not (Test-Path -LiteralPath $ReleaseDirectory -PathType Container)) { throw "Release directory was not found: $ReleaseDirectory" }

$baseName = "QZip-$Version-windows-$Architecture"
$msixName = "$baseName.msix"
$msixUploadName = "$baseName.msixupload"
$appxSymName = "$baseName.appxsym"
$msixChecksumName = 'checksums-msix-sha256.txt'
$manifestPath = Join-Path $ReleaseDirectory 'release-manifest.json'
$checksumsPath = Join-Path $ReleaseDirectory 'checksums-sha256.txt'
$msixChecksumsPath = Join-Path $ReleaseDirectory $msixChecksumName
foreach ($name in @($msixName, $msixUploadName, $msixChecksumName)) {
  if (-not (Test-Path -LiteralPath (Join-Path $ReleaseDirectory $name) -PathType Leaf)) { throw "MSIX release asset was not found: $name" }
}
$hasSymbols = Test-Path -LiteralPath (Join-Path $ReleaseDirectory $appxSymName) -PathType Leaf
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "Release manifest was not found: $manifestPath" }
if (-not (Test-Path -LiteralPath $checksumsPath -PathType Leaf)) { throw "Release checksum file was not found: $checksumsPath" }

$releaseManifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ([string]$releaseManifest.version -ne $Version) { throw 'Release manifest version does not match the requested version.' }
$assetNames = [System.Collections.Generic.List[string]]::new()
foreach ($asset in @($releaseManifest.assets)) { [void]$assetNames.Add([string]$asset) }
$msixAssets = @($msixName, $msixUploadName)
if ($hasSymbols) { $msixAssets += $appxSymName }
foreach ($name in $msixAssets) {
  if (-not $assetNames.Contains($name)) { [void]$assetNames.Add($name) }
}
$releaseManifest.assets = @($assetNames | ForEach-Object { $_ })

$existingChecksumLines = @(Get-Content -LiteralPath $checksumsPath)
$newChecksumLines = @(Get-Content -LiteralPath $msixChecksumsPath)
$checksumNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($line in $existingChecksumLines + $newChecksumLines) {
  if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*(.+)$') { throw "Invalid release checksum entry: $line" }
  if (-not $checksumNames.Add($Matches[2])) { throw "Duplicate release checksum entry: $($Matches[2])" }
}
[IO.File]::WriteAllText($manifestPath, ($releaseManifest | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllLines($checksumsPath, [string[]]($existingChecksumLines + $newChecksumLines), [Text.UTF8Encoding]::new($false))
Write-Host "Merged MSIX assets into the release manifest: $ReleaseDirectory"
