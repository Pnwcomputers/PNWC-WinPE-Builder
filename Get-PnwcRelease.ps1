#Requires -Version 5.1
<# Download only: immutable commits, required hashes, preserved bundle layout. #>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$LockPath, [Parameter(Mandatory)][string]$DestinationDirectory)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\ToolkitRelease.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'src\BuildSafety.psm1') -Force
$lock = Read-PnwcReleaseLock $LockPath
$destination = Get-SafeLocalPath $DestinationDirectory
Assert-NoReparsePath $destination
if (Test-Path -LiteralPath $destination) { throw 'Choose a new dedicated staging directory.' }
# Failed downloads are left clearly incomplete and cannot pass Test-PnwcReleaseFiles.
[void][IO.Directory]::CreateDirectory($destination)
foreach ($project in $lock.projects) {
    foreach ($file in $project.files) {
        $target = Join-Path (Join-Path $destination $project.name) $file.path.Replace('/', '\')
        Assert-NoReparsePath $target
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        $temp = $target + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
        try {
            $url = 'https://raw.githubusercontent.com/' + $project.repository + '/' + $project.commit + '/' + $file.path
            Invoke-WebRequest -UseBasicParsing -Uri $url -MaximumRedirection 0 -TimeoutSec 120 -OutFile $temp
            if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $file.sha256) { throw "Pinned download hash mismatch: $($file.path)" }
            Assert-NoReparsePath $target
            [IO.File]::Move($temp, $target)
        } finally { if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force } }
    }
}
Test-PnwcReleaseFiles -LockPath $LockPath -SourceRoot $destination | Out-Null
[IO.File]::Copy([IO.Path]::GetFullPath($LockPath), (Join-Path $destination 'pnwc-release-lock.json'), $false)
Write-Host "Verified candidate bundle staged at $destination. No downloaded code was executed."
