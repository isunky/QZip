[CmdletBinding()]
param(
  [string]$Version,
  [string]$OutputDirectory,
  [ValidateSet('x64')]
  [string]$Architecture = 'x64',
  [string]$IdentityName,
  [string]$Publisher,
  [string]$PublisherDisplayName,
  [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Desktop') {
  $windowsPowerShellModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
  if (-not [string]::IsNullOrWhiteSpace($windowsPowerShellModulePath)) { $env:PSModulePath = $windowsPowerShellModulePath }
}
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$rootPackagePath = Join-Path $repoRoot 'package.json'
$tauriConfigPath = Join-Path $repoRoot 'apps\desktop\src-tauri\tauri.conf.json'
$templatePath = Join-Path $repoRoot 'native\windows\qzip-msix\AppxManifest.xml.in'

function Resolve-Setting([string]$Value, [string]$EnvironmentName, [string]$DefaultValue) {
  if (-not [string]::IsNullOrWhiteSpace($Value)) { return $Value.Trim() }
  $environmentValue = [Environment]::GetEnvironmentVariable($EnvironmentName)
  if (-not [string]::IsNullOrWhiteSpace($environmentValue)) { return $environmentValue.Trim() }
  return $DefaultValue
}

function Escape-Xml([string]$Value) {
  return [System.Security.SecurityElement]::Escape($Value)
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

$rootPackage = Get-Content -LiteralPath $rootPackagePath -Raw -Encoding UTF8 | ConvertFrom-Json
$tauriConfig = Get-Content -LiteralPath $tauriConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$projectVersion = [string]$rootPackage.version
if ($projectVersion -notmatch '^\d+\.\d+\.\d+$' -or [string]$tauriConfig.version -ne $projectVersion) {
  throw "Project and Tauri versions must be synchronized stable SemVer values. Root: $projectVersion; Tauri: $($tauriConfig.version)."
}

$requestedVersion = Resolve-Setting $Version 'QZIP_MSIX_VERSION' $projectVersion
$requestedVersion = $requestedVersion -replace '^v', ''
if ($requestedVersion -ne $projectVersion) {
  throw "MSIX version $requestedVersion does not match the project version $projectVersion."
}
$appxVersion = "$projectVersion.0"

# These defaults match the identity reserved in Partner Center. Repository or
# local environment variables can override them without putting credentials in
# the source tree.
$identityName = Resolve-Setting $IdentityName 'QZIP_MSIX_IDENTITY_NAME' 'Sunky.QZip'
$publisher = Resolve-Setting $Publisher 'QZIP_MSIX_PUBLISHER' 'CN=974DA2D2-9F3E-4E4C-BD31-E93F54CCB210'
$publisherDisplayName = Resolve-Setting $PublisherDisplayName 'QZIP_MSIX_PUBLISHER_DISPLAY_NAME' 'Sunky'

if ($identityName -notmatch '^[A-Za-z0-9.\-]{3,50}$') { throw "Invalid MSIX identity name: $identityName" }
if ($publisher -notmatch '^CN=[^,]{1,255}$') { throw "Invalid MSIX publisher: $publisher" }
if ($publisherDisplayName.Length -lt 1 -or $publisherDisplayName.Length -gt 256) { throw 'MSIX publisher display name must contain 1-256 characters.' }

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = Join-Path $repoRoot 'artifacts\msix' }
if (-not [IO.Path]::IsPathRooted($OutputDirectory)) { $OutputDirectory = Join-Path $repoRoot $OutputDirectory }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

$workRoot = Join-Path $repoRoot 'target\msix-package'
if (Test-Path -LiteralPath $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force }
$packageRoot = Join-Path $workRoot 'payload'
$verifyRoot = Join-Path $workRoot 'verify'
$uploadRoot = Join-Path $workRoot 'upload'
New-Item -ItemType Directory -Force -Path $packageRoot, $verifyRoot, $uploadRoot | Out-Null

$packageBaseName = "QZip-v$projectVersion-windows-$Architecture"
$msixPath = Join-Path $OutputDirectory "$packageBaseName.msix"
$msixUploadPath = Join-Path $OutputDirectory "$packageBaseName.msixupload"
$appxSymPath = Join-Path $OutputDirectory "$packageBaseName.appxsym"
$checksumsPath = Join-Path $OutputDirectory 'checksums-msix-sha256.txt'
foreach ($path in @($msixPath, $msixUploadPath, $appxSymPath, $checksumsPath)) {
  if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
}

$verifySidecar = Join-Path $PSScriptRoot 'fetch-sevenzip.ps1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $verifySidecar -VerifyOnly
if ($LASTEXITCODE -ne 0) { throw 'The official 7-Zip sidecar is missing or failed verification.' }

if (-not $SkipBuild) {
  if (-not (Get-Command node -ErrorAction SilentlyContinue)) { throw 'Node.js is required to build the Tauri executable.' }
  Write-Host 'Building the Windows Release executable for MSIX...'
  & node (Join-Path $repoRoot 'scripts\run-pnpm.mjs') --filter '@qzip/desktop' tauri build --no-bundle --config 'tauri.windows.unsigned.bundle.json'
  if ($LASTEXITCODE -ne 0) { throw 'Tauri Release executable build failed.' }
}

$releaseRoot = Join-Path $repoRoot 'target\release'
$executable = Join-Path $releaseRoot 'qzip-desktop.exe'
Assert-File $executable 'Tauri Release executable'
Assert-File (Join-Path $releaseRoot '7zip\7z.exe') 'Bundled 7-Zip executable'
Assert-File (Join-Path $releaseRoot '7zip\7z.dll') 'Bundled 7-Zip library'

Copy-Item -LiteralPath $executable -Destination (Join-Path $packageRoot 'qzip-desktop.exe') -Force
Copy-Item -LiteralPath (Join-Path $releaseRoot '7zip') -Destination (Join-Path $packageRoot '7zip') -Recurse -Force
$fileIcons = Join-Path $releaseRoot 'file-icons'
if (-not (Test-Path -LiteralPath $fileIcons -PathType Container)) { throw "Bundled file icons were not found: $fileIcons" }
Copy-Item -LiteralPath $fileIcons -Destination (Join-Path $packageRoot 'file-icons') -Recurse -Force
$runtimeIcon = Join-Path $releaseRoot 'resources\icon.ico'
if (Test-Path -LiteralPath $runtimeIcon -PathType Leaf) {
  New-Item -ItemType Directory -Force -Path (Join-Path $packageRoot 'resources') | Out-Null
  Copy-Item -LiteralPath $runtimeIcon -Destination (Join-Path $packageRoot 'resources\icon.ico') -Force
}

$iconsRoot = Join-Path $repoRoot 'apps\desktop\src-tauri\icons'
$assetMap = @{
  'StoreLogo.png' = 'StoreLogo.png'
  'Square44x44Logo.png' = 'Square44x44Logo.png'
  'Square150x150Logo.png' = 'Square150x150Logo.png'
  'Square310x310Logo.png' = 'Square310x310Logo.png'
}
$assetsRoot = Join-Path $packageRoot 'Assets'
New-Item -ItemType Directory -Force -Path $assetsRoot | Out-Null
foreach ($asset in $assetMap.GetEnumerator()) {
  $source = Join-Path $iconsRoot $asset.Key
  Assert-File $source "MSIX app icon $($asset.Key)"
  Copy-Item -LiteralPath $source -Destination (Join-Path $assetsRoot $asset.Value) -Force
}

$manifestContent = Get-Content -LiteralPath $templatePath -Raw -Encoding UTF8
$manifestContent = $manifestContent.Replace('@IDENTITY_NAME@', (Escape-Xml $identityName))
$manifestContent = $manifestContent.Replace('@PUBLISHER@', (Escape-Xml $publisher))
$manifestContent = $manifestContent.Replace('@PUBLISHER_DISPLAY_NAME@', (Escape-Xml $publisherDisplayName))
$manifestContent = $manifestContent.Replace('@VERSION@', $appxVersion)
$manifestContent = $manifestContent.Replace('@ARCHITECTURE@', $Architecture)
try { [void]([xml]$manifestContent) } catch { throw "Generated MSIX manifest is not valid XML: $($_.Exception.Message)" }
[IO.File]::WriteAllText((Join-Path $packageRoot 'AppxManifest.xml'), $manifestContent, [Text.UTF8Encoding]::new($false))

$makeAppx = Find-WindowsSdkTool 'makeappx.exe'
if (-not $makeAppx) { throw 'Windows SDK x64 makeappx.exe was not found.' }
Write-Host "Packing unsigned Microsoft Store MSIX with identity $identityName..."
& $makeAppx.FullName pack /o /d $packageRoot /nv /p $msixPath
if ($LASTEXITCODE -ne 0) { throw 'MSIX packaging failed.' }
Assert-File $msixPath 'MSIX package'

Write-Host 'Unpacking the MSIX for structural verification...'
& $makeAppx.FullName unpack /o /p $msixPath /d $verifyRoot
if ($LASTEXITCODE -ne 0) { throw 'MSIX structural verification failed while unpacking the package.' }
Assert-File (Join-Path $verifyRoot 'AppxManifest.xml') 'Unpacked MSIX manifest'
Assert-File (Join-Path $verifyRoot 'qzip-desktop.exe') 'Unpacked MSIX executable'
Assert-File (Join-Path $verifyRoot '7zip\7z.exe') 'Unpacked MSIX 7-Zip executable'
Assert-File (Join-Path $verifyRoot '7zip\7z.dll') 'Unpacked MSIX 7-Zip library'

$pdbPath = Join-Path $releaseRoot 'qzip_desktop.pdb'
$hasSymbols = Test-Path -LiteralPath $pdbPath -PathType Leaf
if ($hasSymbols) {
  $symbolsRoot = Join-Path $workRoot 'symbols'
  New-Item -ItemType Directory -Force -Path $symbolsRoot | Out-Null
  Copy-Item -LiteralPath $pdbPath -Destination (Join-Path $symbolsRoot 'qzip_desktop.pdb') -Force
  $symbolsZip = Join-Path $workRoot 'symbols.zip'
  Compress-Archive -Path (Join-Path $symbolsRoot '*') -DestinationPath $symbolsZip -Force
  Move-Item -LiteralPath $symbolsZip -Destination $appxSymPath -Force
}

Copy-Item -LiteralPath $msixPath -Destination $uploadRoot -Force
if ($hasSymbols) { Copy-Item -LiteralPath $appxSymPath -Destination $uploadRoot -Force }
$uploadZip = Join-Path $workRoot 'upload.zip'
Compress-Archive -Path (Join-Path $uploadRoot '*') -DestinationPath $uploadZip -Force
Move-Item -LiteralPath $uploadZip -Destination $msixUploadPath -Force

$checksumTargets = @($msixPath, $msixUploadPath)
if ($hasSymbols) { $checksumTargets += $appxSymPath }
$checksumLines = foreach ($target in $checksumTargets) {
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $target).Hash.ToLowerInvariant()
  "$hash *$([IO.Path]::GetFileName($target))"
}
[IO.File]::WriteAllLines($checksumsPath, [string[]]$checksumLines, [Text.UTF8Encoding]::new($false))

Write-Host "MSIX package built: $msixPath"
Write-Host "Store upload package built: $msixUploadPath"
if ($hasSymbols) { Write-Host "Partner Center symbols included: $appxSymPath" }
