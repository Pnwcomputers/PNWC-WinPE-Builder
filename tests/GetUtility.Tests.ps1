#Requires -Version 5.1
# Runs Get-PnwcUtility.ps1 against a stand-in for Invoke-WebRequest. Ordinary
# files in a temporary folder only: no network, and the staged file never runs.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$script:UtilityChecks = 0
function Check-Utility([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message }; $script:UtilityChecks++ }
$bytes = [Text.Encoding]::ASCII.GetBytes('# made-up utility, never run')
$sha = [Security.Cryptography.SHA256]::Create()
try { $goodHash = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '') } finally { $sha.Dispose() }
$commit = 'a' * 40
$global:PnwcUtilityWeb = @{ Bytes = $bytes; Fail = $false; Requests = @() }
function global:Invoke-WebRequest {
    param([switch]$UseBasicParsing, [string]$Uri, [int]$MaximumRedirection = -1, [int]$TimeoutSec, [string]$OutFile)
    $global:PnwcUtilityWeb.Requests += [pscustomobject]@{ Uri = $Uri; MaximumRedirection = $MaximumRedirection }
    [IO.File]::WriteAllBytes($OutFile, $global:PnwcUtilityWeb.Bytes)
    if ($global:PnwcUtilityWeb.Fail) { throw 'The connection was closed.' }
}
# Returns the error text, or $null when the script accepted the request.
function Get-Refusal([hashtable]$Arguments) {
    $global:PnwcUtilityWeb.Requests = @()
    $script:Staged = $null
    try { $script:Staged = & (Join-Path $repo 'Get-PnwcUtility.ps1') @Arguments; return $null } catch { return "$_" }
}
function Get-Names([string]$Directory) { return (@(Get-ChildItem -LiteralPath $Directory -Force | ForEach-Object { $_.Name }) -join ' ') }

$parent = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$fixture = Join-Path $parent ('pnwc-utility-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    $stage = Join-Path $fixture 'staging folder'
    [void][IO.Directory]::CreateDirectory($stage)
    $request = @{ Utility = 'SystemTester'; Commit = $commit; ExpectedSha256 = $goodHash; DestinationDirectory = $stage }

    # A wrong hash is refused and leaves nothing.
    $wrong = $request.Clone(); $wrong.ExpectedSha256 = 'b' * 64
    Check-Utility ((Get-Refusal $wrong) -match 'do not match the reviewed expected hash') 'A wrong hash was not refused.'
    Check-Utility ($global:PnwcUtilityWeb.Requests.Count -eq 1) 'The wrong-hash check did not reach the download.'
    Check-Utility ((Get-Names $stage) -eq '') 'A wrong hash left a file behind.'

    # An interrupted download leaves nothing.
    $global:PnwcUtilityWeb.Fail = $true
    Check-Utility ((Get-Refusal $request) -match 'connection was closed') 'A failed download was not reported.'
    Check-Utility ((Get-Names $stage) -eq '') 'A failed download left a file behind.'
    $global:PnwcUtilityWeb.Fail = $false

    # A missing folder is refused, not created, and nothing is downloaded.
    $missing = $request.Clone(); $missing.DestinationDirectory = Join-Path $fixture 'missing'
    Check-Utility ((Get-Refusal $missing) -match 'must be an existing') 'A missing folder was not refused.'
    Check-Utility ($global:PnwcUtilityWeb.Requests.Count -eq 0) 'A download started for a missing folder.'
    Check-Utility (-not (Test-Path -LiteralPath $missing.DestinationDirectory)) 'The missing folder was created.'

    # A commit or hash that is not a full one is refused before any download.
    foreach ($bad in @(@{ Commit = 'main' }, @{ Commit = 'abcdef0' }, @{ ExpectedSha256 = 'abc123' }, @{ Utility = 'Other' })) {
        $arguments = $request.Clone()
        foreach ($key in $bad.Keys) { $arguments[$key] = $bad[$key] }
        Check-Utility ([bool](Get-Refusal $arguments) -and $global:PnwcUtilityWeb.Requests.Count -eq 0) "Accepted a bad value for $($bad.Keys)."
    }

    # A matching file is kept, under its own name, from the pinned commit.
    foreach ($case in @(@('SystemTester', 'SystemTester-Recovery.ps1'), @('Fix-DriveAccess', 'Fix-DriveAccess.ps1'))) {
        $directory = Join-Path $fixture ('kept-' + $case[0])
        [void][IO.Directory]::CreateDirectory($directory)
        $arguments = $request.Clone(); $arguments.Utility = $case[0]; $arguments.DestinationDirectory = $directory
        Check-Utility ($null -eq (Get-Refusal $arguments)) "$($case[0]): a matching file was refused."
        $target = Join-Path $directory $case[1]
        Check-Utility ((Get-Names $directory) -eq $case[1]) "$($case[0]): expected only $($case[1])."
        Check-Utility ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq $goodHash) "$($case[0]): the kept file changed."
        Check-Utility ($script:Staged.Path -eq $target -and $script:Staged.SHA256 -eq $goodHash -and $script:Staged.Commit -eq $commit) "$($case[0]): the result does not describe the file."
        $sent = @($global:PnwcUtilityWeb.Requests)
        Check-Utility ($sent.Count -eq 1 -and $sent[0].MaximumRedirection -eq 0 -and
            $sent[0].Uri -ceq "https://raw.githubusercontent.com/Pnwcomputers/$($case[0])/$commit/$($case[1])") "$($case[0]): the request is not the pinned address."
    }

    # An existing file is never replaced.
    $existing = Join-Path $stage 'SystemTester-Recovery.ps1'
    [IO.File]::WriteAllText($existing, 'earlier file')
    Check-Utility ((Get-Refusal $request) -match 'Refusing to replace existing file') 'An existing file was not refused.'
    Check-Utility ($global:PnwcUtilityWeb.Requests.Count -eq 0) 'A download started although the file exists.'
    Check-Utility ([IO.File]::ReadAllText($existing) -ceq 'earlier file' -and (Get-Names $stage) -eq 'SystemTester-Recovery.ps1') 'The existing file changed.'

    Write-Host "$script:UtilityChecks download helper checks passed. No network request was made."
} finally {
    Remove-Item -LiteralPath Function:\Invoke-WebRequest -ErrorAction SilentlyContinue
    Remove-Variable -Name PnwcUtilityWeb -Scope Global -ErrorAction SilentlyContinue
    $resolved = [IO.Path]::GetFullPath($fixture)
    if ([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-utility-*') { throw 'Unsafe fixture cleanup.' }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
exit 0
