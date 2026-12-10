#Requires -Version 5.1
#Requires -RunAsAdministrator
<# ISO-only candidate build. No physical media target or tool-execution opt-in is exposed. #>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildRoot,
    [Parameter(Mandatory)][string]$ToolkitSourceRoot,
    [Parameter(Mandatory)][string]$InputManifestPath,
    [string]$ToolkitLockPath,
    [switch]$BootEx
)
$ErrorActionPreference = 'Stop'
if (-not $ToolkitLockPath) { $ToolkitLockPath = Join-Path $PSScriptRoot 'data\pnwc-release-lock.json' }
& (Join-Path $PSScriptRoot 'Test-PnwcBuildReadiness.ps1') -BuildRoot $BuildRoot -ToolkitLockPath $ToolkitLockPath -ToolkitSourceRoot $ToolkitSourceRoot | Format-List | Out-Host
if ($LASTEXITCODE -ne 0) { throw 'Build preflight did not pass; inspect the reported prerequisites.' }
& (Join-Path $PSScriptRoot 'build-pnwc-winpe.ps1') -Root $BuildRoot -IsoName 'PNWC-Toolkit-VM.iso' -SkipDownloads -SkipVentoyExtras -ToolkitLockPath $ToolkitLockPath -ToolkitSourceRoot $ToolkitSourceRoot -InputManifestPath $InputManifestPath -BootEx:$BootEx
$iso = Join-Path $BuildRoot 'PNWC-Toolkit-VM.iso'
if (-not (Test-Path -LiteralPath $iso -PathType Leaf)) { throw 'Builder returned without the expected ISO.' }
Get-FileHash -LiteralPath $iso -Algorithm SHA256 | Format-List | Out-Host
Write-Host "ISO candidate created: $iso. Boot/runtime validation is still required."
exit 0
