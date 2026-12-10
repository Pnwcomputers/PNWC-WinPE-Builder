#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$BuildRoot, [Parameter(Mandatory)][string]$AdkRoot, [Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\ToolkitRelease.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'src\BuildSafety.psm1') -Force
$output = Get-SafeLocalPath $OutputPath
Assert-NoReparsePath $output
$roots = @{ Source = (Join-Path $BuildRoot 'Source'); WinPE = (Join-Path $AdkRoot 'Windows Preinstallation Environment\amd64'); DeploymentTools = (Join-Path $AdkRoot 'Deployment Tools\amd64') }
foreach ($root in $roots.Values) { if (Test-PathWithin $output $root) { throw 'Write the input manifest outside the inventoried roots.' } }
$manifest = Get-PnwcBuildInputs -Roots $roots
$bytes = (New-Object Text.UTF8Encoding($false)).GetBytes(($manifest | ConvertTo-Json -Depth 6))
$stream = [IO.File]::Open($output, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
Write-Host "Wrote $(@($manifest.files).Count) reviewed-input candidates. Review and retain this manifest before building."
