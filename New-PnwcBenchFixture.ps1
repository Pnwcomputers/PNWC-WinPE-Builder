#Requires -Version 5.1
<#
.SYNOPSIS
    Creates disposable recovery-test source trees for a VM bench run.
.DESCRIPTION
    Writes only inside a NEW Destination directory, typically on the
    disposable source virtual disk (for example E:\PNWC-Bench). It creates:
      Default\     ordinary files only: nested text, an empty file and a large
                   random file for interruption tests
      RecordMode\  the same ordinary files plus a junction (to a sibling
                   folder inside RecordMode) and a tilde-digit file name, for
                   -RecordUnsupported tests
      fixture-hashes.csv  SHA-256 of every ordinary file, for independent
                   comparison against recovered copies
    Contents are synthetic. They are not crash dumps, event logs or customer
    data and must not be reported as such. No drive, partition, ACL or
    encryption state is changed.
.EXAMPLE
    .\New-PnwcBenchFixture.ps1 -Destination E:\PNWC-Bench -LargeFileMiB 512
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Destination,
    [ValidateRange(1, 4096)][int]$LargeFileMiB = 256
)
$ErrorActionPreference = 'Stop'
if ($Destination -notmatch '^[A-Za-z]:\\[^\\]' -or $Destination -match '[*?"<>|]|(^|\\)\.\.?(\\|$)|[. ]$') {
    throw 'Use an absolute local path below a drive root, for example E:\PNWC-Bench.'
}
$full = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
if ($full.Substring(0, 2) -ieq 'X:') { throw 'X: is the volatile WinPE RAM drive; use the disposable source disk.' }
if ($env:SystemDrive -and $full.Substring(0, 2) -ieq $env:SystemDrive -and -not (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT')) {
    Write-Warning "Destination is on the running system drive $($env:SystemDrive). Prefer a separate disposable data disk."
}
if (Test-Path -LiteralPath $full) { throw 'Destination already exists. Fixtures are only written to a new directory.' }
for ($cursor = [IO.Path]::GetDirectoryName($full); $cursor; $cursor = [IO.Path]::GetDirectoryName($cursor)) {
    if ((Test-Path -LiteralPath $cursor) -and ((Get-Item -LiteralPath $cursor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Refusing a reparse point in the destination path: $cursor" }
    if ($cursor.Length -le 3) { break }
}

function Write-Ordinary([string]$Root) {
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'nested\deeper'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'empty-folder'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'large'))
    $utf8 = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $Root 'readme.txt'), "PNWC bench fixture. Synthetic data only.`r`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $Root 'nested\b.txt'), "nested ordinary file`r`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $Root 'nested\deeper\c.txt'), "deeper ordinary file`r`n", $utf8)
    [IO.File]::WriteAllBytes((Join-Path $Root 'empty.bin'), [byte[]]@())
    $random = [Security.Cryptography.RandomNumberGenerator]::Create()
    $buffer = New-Object byte[] 1048576
    $stream = [IO.File]::Open((Join-Path $Root 'large\large.bin'), [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        for ($i = 0; $i -lt $LargeFileMiB; $i++) { $random.GetBytes($buffer); $stream.Write($buffer, 0, $buffer.Length) }
        $stream.Flush()
    } finally { $stream.Dispose(); $random.Dispose() }
}

[void][IO.Directory]::CreateDirectory($full)
$default = Join-Path $full 'Default'
$record = Join-Path $full 'RecordMode'
Write-Ordinary $default
Write-Ordinary $record
# Record-mode extras: a junction to a sibling inside the same fixture and a
# name that the recovery path rules refuse. Both are expected to be recorded,
# not copied, under -RecordUnsupported and to stop a default-mode run.
New-Item -ItemType Junction -Path (Join-Path $record 'link-to-nested') -Value (Join-Path $record 'nested') | Out-Null
[IO.File]::WriteAllText((Join-Path $record 'Report~1.txt'), "tilde-digit name`r`n", (New-Object Text.UTF8Encoding($false)))

$rows = foreach ($tree in @($default, $record)) {
    foreach ($file in Get-ChildItem -LiteralPath $tree -Recurse -File -Force | Where-Object { -not ($_.FullName -like '*\link-to-nested\*') }) {
        [pscustomobject][ordered]@{
            Tree = Split-Path $tree -Leaf
            RelativePath = $file.FullName.Substring($tree.Length + 1)
            Length = $file.Length
            Sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
}
$csvPath = Join-Path $full 'fixture-hashes.csv'
[IO.File]::WriteAllText($csvPath, ((@($rows | Sort-Object Tree, RelativePath) | ConvertTo-Csv -NoTypeInformation) -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))
Write-Host "Created synthetic fixtures under $full"
Write-Host "  Default\     ordinary files (default-mode recovery, resume, interruption, conflict tests)"
Write-Host "  RecordMode\  adds link-to-nested (junction) and Report~1.txt (-RecordUnsupported tests)"
Write-Host "  fixture-hashes.csv  independent SHA-256 list ($(@($rows).Count) files)"
[pscustomobject]@{ Destination = $full; Default = $default; RecordMode = $record; HashList = $csvPath; Files = @($rows).Count }
