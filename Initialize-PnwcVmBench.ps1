#Requires -Version 5.1
<#
.SYNOPSIS
    One-command host preparation for the VMware ISO bench test.
.DESCRIPTION
    Runs the reviewed preparation steps in order and stops at the first
    failure:
      1. Stage the pinned release bundle into a NEW directory with
         Get-PnwcRelease.ps1 (download and hash check only), or verify an
         existing reviewed staging directory with -UseExistingStaging.
      2. Create the empty Source input folders under the dedicated build root.
      3. Capture the reviewed input manifest with New-PnwcBuildInputManifest.ps1.
      4. Run Test-PnwcBuildReadiness.ps1 against the staged bundle.
      5. Write a prep record (JSON) next to the manifest and print the exact
         Build-PnwcVmIso.ps1 command.
    It never builds, mounts, formats, executes downloaded code or touches a
    VM. Review the manifest and prep record before running the build command.
.EXAMPLE
    .\Initialize-PnwcVmBench.ps1 -BuildRoot C:\PNWC-VM-Build `
      -StagingDirectory C:\Reviewed\PNWC-VM -ManifestPath C:\Reviewed\pnwc-vm-inputs.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildRoot,
    [Parameter(Mandatory)][string]$StagingDirectory,
    [Parameter(Mandatory)][string]$ManifestPath,
    [string]$AdkRoot,
    [string]$LockPath,
    [switch]$UseExistingStaging
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\BuildSafety.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'src\ToolkitRelease.psm1') -Force

function Get-Sha256Hex([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

if (-not $LockPath) { $LockPath = Join-Path $PSScriptRoot 'data\pnwc-release-lock.json' }
if (-not $AdkRoot) {
    $kits = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue).KitsRoot10
    if (-not $kits) { $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10' }
    $AdkRoot = Join-Path $kits 'Assessment and Deployment Kit'
}
$root = Assert-BuildRoot $BuildRoot
Assert-OwnedBuildDirectory $root
$staging = Get-SafeLocalPath $StagingDirectory
$manifest = Get-SafeLocalPath $ManifestPath
$recordPath = [IO.Path]::ChangeExtension($manifest, $null).TrimEnd('.') + '.prep.json'
foreach ($path in @($staging, $manifest, $recordPath)) { Assert-NoReparsePath $path }
# Inputs and evidence stay outside the inventoried build Source tree.
foreach ($path in @($staging, $manifest, $recordPath)) {
    if ((Test-PathWithin $path $root) -or (Test-PathWithin $root $path)) { throw "Keep staging, manifest and prep record outside the build root: $path" }
}
if (Test-Path -LiteralPath $manifest) { throw 'ManifestPath already exists; choose a new name so the reviewed manifest is never replaced.' }
if (Test-Path -LiteralPath $recordPath) { throw "Prep record already exists: $recordPath" }
$lock = Read-PnwcReleaseLock $LockPath

Write-Host '[1/4] Release bundle'
if ($UseExistingStaging) {
    if (-not (Test-Path -LiteralPath $staging -PathType Container)) { throw 'UseExistingStaging requires an existing staging directory.' }
    $null = Test-PnwcReleaseFiles -LockPath $LockPath -SourceRoot $staging
} else {
    if (Test-Path -LiteralPath $staging) { throw 'StagingDirectory already exists. Use a new directory, or -UseExistingStaging to verify a reviewed one.' }
    & (Join-Path $PSScriptRoot 'Get-PnwcRelease.ps1') -LockPath $LockPath -DestinationDirectory $staging
    $null = Test-PnwcReleaseFiles -LockPath $LockPath -SourceRoot $staging
}

Write-Host '[2/4] Build input folders'
foreach ($relative in @('Source\Tools','Source\Drop','Source\Updates','Source\Drivers\Storage','Source\Drivers\Network','Source\Drivers\GPU')) {
    $folder = Join-Path $root $relative
    Assert-NoReparsePath $folder
    [void][IO.Directory]::CreateDirectory($folder)
}

Write-Host '[3/4] Reviewed input manifest'
& (Join-Path $PSScriptRoot 'New-PnwcBuildInputManifest.ps1') -BuildRoot $root -AdkRoot $AdkRoot -OutputPath $manifest
if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw 'Input manifest was not written.' }

Write-Host '[4/4] Build readiness'
$readinessOutput = @(& (Join-Path $PSScriptRoot 'Test-PnwcBuildReadiness.ps1') -BuildRoot $root -AdkRoot $AdkRoot -ToolkitLockPath $LockPath -ToolkitSourceRoot $staging)
$readinessExit = $LASTEXITCODE
$readinessOutput | Format-List | Out-Host

$commit = $null
try {
    $prior = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $commit = (& git -C $PSScriptRoot rev-parse HEAD 2>$null | Select-Object -First 1)
    $dirty = [bool](& git -C $PSScriptRoot status --porcelain --untracked-files=no 2>$null)
} catch { $commit = $null; $dirty = $null } finally { $ErrorActionPreference = $prior }
$record = [ordered]@{
    schemaVersion = 1
    preparedUtc = [DateTime]::UtcNow.ToString('o')
    builderCommit = $commit
    builderWorkingTreeModified = $dirty
    lockPath = [IO.Path]::GetFullPath($LockPath)
    lockSha256 = Get-Sha256Hex $LockPath
    lockChannel = $lock.channel
    pinnedProjects = @($lock.projects | ForEach-Object { [ordered]@{ name = $_.name; commit = $_.commit; files = @($_.files).Count } })
    stagingDirectory = $staging
    stagingMode = $(if ($UseExistingStaging) { 'VerifiedExisting' } else { 'Downloaded' })
    buildRoot = $root
    adkRoot = $AdkRoot
    inputManifest = $manifest
    inputManifestSha256 = Get-Sha256Hex $manifest
    readinessExitCode = $readinessExit
    readiness = $(if ($readinessOutput.Count) { $readinessOutput[-1] } else { $null })
    scope = 'Preparation only. No image was built, mounted or booted.'
}
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes(($record | ConvertTo-Json -Depth 6))
$stream = [IO.File]::Open($recordPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
Write-Host "Prep record: $recordPath"
if ($dirty) { Write-Warning 'The builder working tree has uncommitted changes; the recorded commit does not fully identify this builder.' }
if ($readinessExit -ne 0) {
    Write-Warning 'Build readiness did not pass. Fix the reported prerequisites (elevation, Windows PowerShell 5.1 x64, ADK files, free space), then rerun with a new ManifestPath and -UseExistingStaging.'
    exit 1
}
$command = ".\Build-PnwcVmIso.ps1 -BuildRoot '{0}' -ToolkitSourceRoot '{1}' -InputManifestPath '{2}'" -f $root, $staging, $manifest
Write-Host ''
Write-Host 'Ready. Review the manifest and prep record, then run in elevated Windows PowerShell 5.1:'
Write-Host "  $command"
exit 0
