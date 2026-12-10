#Requires -Version 5.1
<# Read-only preflight; does not download, mount images, write media or invoke the builder. #>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildRoot,
    [string]$AdkRoot,
    [string]$ToolkitLockPath,
    [string]$ToolkitSourceRoot,
    [ValidatePattern('^[a-zA-Z]{2,3}-[a-zA-Z]{2,4}$')][string]$Lang = 'en-us'
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\BuildSafety.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'src\BuildReadiness.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'src\ToolkitRelease.psm1') -Force
$root = Assert-BuildRoot $BuildRoot
Assert-OwnedBuildDirectory $root
if (-not $AdkRoot) {
    $kits = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue).KitsRoot10
    if (-not $kits) { $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10' }
    $AdkRoot = Join-Path $kits 'Assessment and Deployment Kit'
}
if ([bool]$ToolkitLockPath -ne [bool]$ToolkitSourceRoot) { throw 'Supply both ToolkitLockPath and ToolkitSourceRoot.' }
$files = @(Get-PnwcAdkReadiness -AdkRoot $AdkRoot -Lang $Lang)
$bundle = 'NotSelected'
if ($ToolkitLockPath) { $null = Test-PnwcReleaseFiles -LockPath $ToolkitLockPath -SourceRoot $ToolkitSourceRoot; $bundle = 'HashesVerified' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$administrator = (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$shellReady = $PSVersionTable.PSEdition -eq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and [Environment]::Is64BitProcess
$free = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))).AvailableFreeSpace
$missing = @($files | Where-Object Status -eq Missing)
[pscustomobject][ordered]@{
    RequiredFilesPresent = $missing.Count -eq 0
    BuildShellSupported = $shellReady
    Elevated = $administrator
    BuildRoot = $root
    AdkRoot = $AdkRoot
    DismVersion = $(if (Test-Path -LiteralPath (Join-Path $AdkRoot 'Deployment Tools\amd64\DISM\dism.exe') -PathType Leaf) { (Get-Item -LiteralPath (Join-Path $AdkRoot 'Deployment Tools\amd64\DISM\dism.exe')).VersionInfo.FileVersion } else { $null })
    FreeBytes = $free
    SpaceGuidance = 'Allow at least 15 GiB for the base ISO build; optional tools require additional space.'
    Bundle = $bundle
    MissingFiles = @($missing | ForEach-Object { $_.Name })
    Scope = 'File presence and selected bundle hashes only. ADK/add-on servicing compatibility, WIM servicing, boot and runtime behavior require build and VM tests.'
}
if ($missing.Count -or -not $shellReady -or -not $administrator -or $free -lt 15GB) { exit 1 }
exit 0
