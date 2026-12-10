#Requires -Version 5.1
<# Requires the four checkouts as siblings. Never runs the builder or provisioning. #>
[CmdletBinding()]
param(
    [string]$CheckoutRoot,
    # Local candidate development only. CI never passes this switch.
    [switch]$AllowUnpinnedCheckouts
)
$ErrorActionPreference = 'Stop'
if (-not $CheckoutRoot) { $CheckoutRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent }
$builder = Split-Path $PSScriptRoot -Parent
# The workflow refs and the lock are separate pins; prove they name the same
# commits and that every locked hash matches the committed bytes.
Import-Module (Join-Path $builder 'src\ToolkitRelease.psm1') -Force
$lockPath = Join-Path $builder 'data\pnwc-release-lock.json'
if ($AllowUnpinnedCheckouts) {
    Write-Warning 'Pinned checkout verification skipped; this run does not validate the release lock.'
} else {
    $pins = @(Test-PnwcPinnedCheckouts -LockPath $lockPath -CheckoutRoot $CheckoutRoot)
    foreach ($pin in $pins) { Write-Host ("Pinned {0} at {1}: {2} locked files match committed blobs." -f $pin.Project, $pin.Commit, $pin.Files) }
}
$shell = (Get-Process -Id $PID).Path
$repos = @('SystemTester','Fix-DriveAccess','DeployWorkstation')
foreach ($file in @('PNWC.Toolkit.psm1','stage-result.schema.json','Test-PnwcToolkit.ps1')) {
    $expected = (Get-FileHash -LiteralPath (Join-Path (Join-Path $builder 'toolkit') $file) -Algorithm SHA256).Hash
    foreach ($repo in $repos) {
        $path = Join-Path (Join-Path (Join-Path $CheckoutRoot $repo) 'toolkit') $file
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected) { throw "Vendored contract differs: $repo/toolkit/$file" }
    }
}
$suites = @(
    (Join-Path $builder 'tests\AdkCommand.Tests.ps1'),
    (Join-Path $builder 'tests\BuildReadiness.Tests.ps1'),
    (Join-Path $builder 'tests\LauncherIntegration.Tests.ps1'),
    (Join-Path $builder 'toolkit\Test-PnwcToolkit.ps1'),
    (Join-Path $builder 'tests\ToolkitRelease.Tests.ps1'),
    (Join-Path $CheckoutRoot 'SystemTester\tests\reporting.Tests.ps1'),
    (Join-Path $CheckoutRoot 'SystemTester\tests\offline.Tests.ps1'),
    (Join-Path $CheckoutRoot 'Fix-DriveAccess\tests\Run-SafeTests.ps1'),
    (Join-Path $CheckoutRoot 'Fix-DriveAccess\tests\Run-VerifiedRecoveryTests.ps1'),
    (Join-Path $CheckoutRoot 'DeployWorkstation\tests\Invoke-CaseContractTests.ps1')
)
foreach ($suite in $suites) {
    if (-not (Test-Path -LiteralPath $suite -PathType Leaf)) { throw "Missing ecosystem fixture suite: $suite" }
    & $shell -NoProfile -ExecutionPolicy Bypass -File $suite
    if ($LASTEXITCODE -ne 0) { throw "Ecosystem fixture suite failed: $suite (exit $LASTEXITCODE)" }
}
Write-Host "Cross-project contract parity and $($suites.Count) fixture suites passed on $($PSVersionTable.PSVersion). No physical build, boot, drive recovery or provisioning was performed."
