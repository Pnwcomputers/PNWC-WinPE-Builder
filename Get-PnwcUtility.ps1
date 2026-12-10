#Requires -Version 5.1
<#
.SYNOPSIS
    Stage an explicitly pinned PNWC script from GitHub for a later WinPE build.
.DESCRIPTION
    Downloads bytes only. Never executes the downloaded script or overwrites
    an existing staged file. A trusted expected hash is mandatory.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('SystemTester','Fix-DriveAccess')][string]$Utility,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{40}$')][string]$Commit,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ExpectedSha256,
    [Parameter(Mandatory)][string]$DestinationDirectory
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\BuildSafety.psm1') -Force
$directory = Get-SafeLocalPath $DestinationDirectory
Assert-NoReparsePath $directory
if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
    throw 'DestinationDirectory must be an existing dedicated staging directory.'
}
$filename = if ($Utility -eq 'SystemTester') { 'SystemTester-Recovery.ps1' } else { 'Fix-DriveAccess.ps1' }
$url = "https://raw.githubusercontent.com/Pnwcomputers/$Utility/$Commit/$filename"
$target = Join-Path $directory $filename
if (Test-Path -LiteralPath $target) { throw "Refusing to replace existing file: $target" }
$temp = Join-Path $directory ('.pnwc-download-' + [guid]::NewGuid().ToString('N') + '.tmp')
try {
    Invoke-WebRequest -UseBasicParsing -Uri $url -MaximumRedirection 0 -TimeoutSec 120 -OutFile $temp
    $observed = (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash
    if ($observed -ne $ExpectedSha256) { throw 'Downloaded bytes do not match the reviewed expected hash.' }
    Assert-NoReparsePath $directory
    Assert-NoReparsePath $temp
    [IO.File]::Move($temp, $target)
    [pscustomobject]@{ Utility = $Utility; Commit = $Commit; SHA256 = $observed; Path = $target; Source = $url }
} finally {
    if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force }
}
