[CmdletBinding()]
param(
  [ValidatePattern('^v?\d+\.\d+\.\d+$')]
  [string]$Version,
  [string]$PackageDirectory,
  [ValidateSet('x64')]
  [string]$Architecture = 'x64',
  [string]$IdentityName,
  [string]$Publisher,
  [string]$PublisherDisplayName
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Desktop') {
  $windowsPowerShellModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
  if (-not [string]::IsNullOrWhiteSpace($windowsPowerShellModulePath)) { $env:PSModulePath = $windowsPowerShellModulePath }
}
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
function Resolve-Setting([string]$Value, [string]$EnvironmentName, [string]$DefaultValue) {
  if (-not [string]::IsNullOrWhiteSpace($Value)) { return $Value.Trim() }
  $environmentValue = [Environment]::GetEnvironmentVariable($EnvironmentName)
  if (-not [string]::IsNullOrWhiteSpace($environmentValue)) { return $environmentValue.Trim() }
  return $DefaultValue
}
function Find-WindowsSdkTool([string]$Name) {
  return Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin' -Recurse -Filter $Name -File -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\x64\\' } |
    Sort-Object FullName -Descending |
    Select-Object -First 1
}
function Assert-File([string]$Path, [string]$Description) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Description was not found: $Path" }
}

$rootPackage = Get-Content -LiteralPath (Join-Path $repoRoot 'package.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$normalizedVersion = if ([string]::IsNullOrWhiteSpace($Version)) { [string]$rootPackage.version } else { ($Version.Trim() -replace '^v', '') }
if ($normalizedVersion -notmatch '^\d+\.\d+\.\d+$') { throw "Invalid MSIX version: $normalizedVersion" }
$versionTag = "v$normalizedVersion"
if ([string]::IsNullOrWhiteSpace($PackageDirectory)) { $PackageDirectory = Join-Path $repoRoot 'artifacts\msix' }
if (-not [IO.Path]::IsPathRooted($PackageDirectory)) { $PackageDirectory = Join-Path $repoRoot $PackageDirectory }
$PackageDirectory = [IO.Path]::GetFullPath($PackageDirectory)
if (-not (Test-Path -LiteralPath $PackageDirectory -PathType Container)) { throw "MSIX package directory was not found: $PackageDirectory" }

$identityName = Resolve-Setting $IdentityName 'QZIP_MSIX_IDENTITY_NAME' 'Sunky.QZip'
$publisher = Resolve-Setting $Publisher 'QZIP_MSIX_PUBLISHER' 'CN=974DA2D2-9F3E-4F4C-BD31-E93F54CCB210'
$publisherDisplayName = Resolve-Setting $PublisherDisplayName 'QZIP_MSIX_PUBLISHER_DISPLAY_NAME' 'Sunky'
$baseName = "QZip-$versionTag-windows-$Architecture"
$msixPath = Join-Path $PackageDirectory "$baseName.msix"
$msixUploadPath = Join-Path $PackageDirectory "$baseName.msixupload"
$appxSymPath = Join-Path $PackageDirectory "$baseName.appxsym"
$checksumsPath = Join-Path $PackageDirectory 'checksums-msix-sha256.txt'
Assert-File $msixPath 'MSIX package'
Assert-File $msixUploadPath 'MSIX Store upload package'
Assert-File $checksumsPath 'MSIX checksums'

$expectedAssets = @($msixPath, $msixUploadPath)
if (Test-Path -LiteralPath $appxSymPath -PathType Leaf) { $expectedAssets += $appxSymPath }
$expectedNames = @($expectedAssets | ForEach-Object { [IO.Path]::GetFileName($_) })
$checksumLines = @(Get-Content -LiteralPath $checksumsPath)
if ($checksumLines.Count -ne $expectedNames.Count) {
  throw "MSIX checksum count mismatch: expected $($expectedNames.Count), got $($checksumLines.Count)."
}
$seenNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($line in $checksumLines) {
  if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*(.+)$') { throw "Invalid MSIX checksum entry: $line" }
  $checksumName = $Matches[2]
  if (-not $seenNames.Add($checksumName)) { throw "Duplicate MSIX checksum entry: $checksumName" }
  if ($checksumName -notin $expectedNames) { throw "Unexpected MSIX checksum asset: $checksumName" }
  $assetPath = Join-Path $PackageDirectory $checksumName
  Assert-File $assetPath 'MSIX checksum asset'
  $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $assetPath).Hash
  if ($actualHash -ine $Matches[1]) { throw "MSIX checksum mismatch: $checksumName" }
}

$makeAppx = Find-WindowsSdkTool 'makeappx.exe'
if (-not $makeAppx) { throw 'Windows SDK x64 makeappx.exe was not found.' }
$verifyRoot = Join-Path $repoRoot 'target\msix-asset-verify'
if (Test-Path -LiteralPath $verifyRoot) { Remove-Item -LiteralPath $verifyRoot -Recurse -Force }
$unpackedRoot = Join-Path $verifyRoot 'package'
$uploadExtractRoot = Join-Path $verifyRoot 'upload'
New-Item -ItemType Directory -Force -Path $unpackedRoot, $uploadExtractRoot | Out-Null
try {
  & $makeAppx.FullName unpack /o /p $msixPath /d $unpackedRoot
  if ($LASTEXITCODE -ne 0) { throw 'MSIX package could not be unpacked by MakeAppx.' }
  $manifestPath = Join-Path $unpackedRoot 'AppxManifest.xml'
  Assert-File $manifestPath 'Unpacked MSIX manifest'
  $manifest = [xml](Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8)
  $identity = $manifest.SelectSingleNode("/*[local-name()='Package']/*[local-name()='Identity']")
  if (-not $identity) { throw 'MSIX manifest does not contain an Identity element.' }
  if ([string]$identity.Name -ne $identityName) { throw "MSIX identity mismatch: expected $identityName, got $($identity.Name)." }
  if ([string]$identity.Publisher -ne $publisher) { throw "MSIX publisher mismatch: expected $publisher, got $($identity.Publisher)." }
  if ([string]$identity.Version -ne "$normalizedVersion.0") { throw "MSIX version mismatch: expected $normalizedVersion.0, got $($identity.Version)." }
  if ([string]$identity.ProcessorArchitecture -ne $Architecture) { throw "MSIX architecture mismatch: expected $Architecture, got $($identity.ProcessorArchitecture)." }
  $properties = $manifest.SelectSingleNode("/*[local-name()='Package']/*[local-name()='Properties']/*[local-name()='PublisherDisplayName']")
  if (-not $properties -or [string]$properties.InnerText -ne $publisherDisplayName) { throw 'MSIX publisher display name does not match the configured Store identity.' }
  foreach ($required in @('qzip-desktop.exe', '7zip\7z.exe', '7zip\7z.dll', 'Assets\StoreLogo.png', 'Assets\Square150x150Logo.png', 'Assets\Square44x44Logo.png')) {
    Assert-File (Join-Path $unpackedRoot $required) "Unpacked MSIX payload $required"
  }

  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $uploadZip = Join-Path $verifyRoot 'upload.zip'
  Copy-Item -LiteralPath $msixUploadPath -Destination $uploadZip -Force
  [IO.Compression.ZipFile]::ExtractToDirectory($uploadZip, $uploadExtractRoot)
  Assert-File (Join-Path $uploadExtractRoot ([IO.Path]::GetFileName($msixPath))) 'MSIX upload package payload'
  if (Test-Path -LiteralPath $appxSymPath -PathType Leaf) {
    Assert-File (Join-Path $uploadExtractRoot ([IO.Path]::GetFileName($appxSymPath))) 'MSIX upload symbol payload'
  }
}
finally {
  if (Test-Path -LiteralPath $verifyRoot) { Remove-Item -LiteralPath $verifyRoot -Recurse -Force }
}

Write-Host "MSIX Store assets verified: $PackageDirectory"
