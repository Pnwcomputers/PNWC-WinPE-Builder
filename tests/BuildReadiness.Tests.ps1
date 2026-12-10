#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\src\BuildReadiness.psm1') -Force
$parent = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$root = Join-Path $parent ('pnwc-preflight-' + [guid]::NewGuid().ToString('N'))
try {
    $missing = @(Get-PnwcAdkReadiness -AdkRoot $root)
    if ($missing.Count -ne 13 -or @($missing | Where-Object Status -eq Missing).Count -ne 13 -or (Test-Path -LiteralPath $root)) { throw 'Missing ADK inventory must be complete and read-only.' }
    foreach ($entry in $missing) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($entry.Path)); [IO.File]::WriteAllText($entry.Path,'fixture') }
    $present = @(Get-PnwcAdkReadiness -AdkRoot $root)
    if (@($present | Where-Object Status -ne Present).Count) { throw 'Complete fixture layout refused.' }
    [IO.File]::Delete($present[0].Path)
    if (@(Get-PnwcAdkReadiness -AdkRoot $root | Where-Object Status -eq Missing).Count -ne 1) { throw 'Missing deployment prerequisite not detected.' }
    $rejected = $false; try { Get-PnwcAdkReadiness -AdkRoot 'C:\a\..\b' | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw 'Traversal accepted.' }
    Write-Host '4 build readiness fixture checks passed. No ADK command executed.'
} finally {
    $resolved = [IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-preflight-*') { throw 'Unsafe cleanup target.' }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
