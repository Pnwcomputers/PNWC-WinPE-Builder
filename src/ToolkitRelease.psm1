#Requires -Version 5.1
Set-StrictMode -Version 2
Import-Module (Join-Path $PSScriptRoot 'BuildSafety.psm1')

function Read-PnwcReleaseLock {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$LockPath)
    $path = Get-SafeLocalPath $LockPath
    Assert-NoReparsePath $path
    if ((Get-Item -LiteralPath $path -ErrorAction Stop).Length -gt 1MB) { throw 'Lock file exceeds 1 MiB.' }
    $lock = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
    if ($lock.schemaVersion -isnot [int] -and $lock.schemaVersion -isnot [long]) { throw 'Lock schemaVersion must be an integer.' }
    if ($lock.schemaVersion -ne 1 -or $lock.channel -cnotin @('candidate','reviewed') -or
        @($lock.projects).Count -lt 1 -or @($lock.projects).Count -gt 4) { throw 'Invalid release lock header.' }
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $total = 0
    foreach ($project in $lock.projects) {
        if ($project.name -notin @('SystemTester','Fix-DriveAccess','DeployWorkstation','PNWC-WinPE-Builder') -or
            $project.repository -cne ('Pnwcomputers/' + $project.name) -or $project.commit -notmatch '^[a-fA-F0-9]{40}$' -or
            -not $names.Add($project.name) -or @($project.files).Count -lt 1) { throw 'Invalid/duplicate pinned project.' }
        $files = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($file in $project.files) {
            $total++
            if ($total -gt 100 -or $file.path -notmatch '^[A-Za-z0-9_-][A-Za-z0-9._/-]*$' -or
                $file.path -match '(^|/)(\.|\.\.|CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(/|\.|$)|[.](/|$)|//' -or
                $file.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or -not $files.Add($file.path)) { throw 'Invalid/duplicate locked file.' }
        }
    }
    return $lock
}

function Test-PnwcReleaseFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$LockPath, [Parameter(Mandatory)][string]$SourceRoot)
    $lock = Read-PnwcReleaseLock $LockPath
    $root = Get-SafeLocalPath $SourceRoot
    Assert-NoReparsePath $root
    foreach ($project in $lock.projects) {
        foreach ($file in $project.files) {
            $path = Join-Path (Join-Path $root $project.name) $file.path.Replace('/', '\')
            Assert-NoReparsePath $path
            if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
                (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.sha256) { throw "Missing or changed locked input: $($project.name)/$($file.path)" }
        }
    }
    return $lock
}

function Copy-PnwcReleaseFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$LockPath, [Parameter(Mandatory)][string]$SourceRoot, [Parameter(Mandatory)][string]$DestinationDirectory)
    # Verify every source before writing anything. A fresh output keeps previous bundles intact.
    $lock = Test-PnwcReleaseFiles -LockPath $LockPath -SourceRoot $SourceRoot
    $destination = Get-SafeLocalPath $DestinationDirectory
    Assert-NoReparsePath $destination
    if (Test-Path -LiteralPath $destination) { throw 'Release output must be a new directory.' }
    foreach ($project in $lock.projects) {
        foreach ($file in $project.files) {
            $source = Join-Path (Join-Path $SourceRoot $project.name) $file.path.Replace('/', '\')
            $target = Join-Path (Join-Path $destination $project.name) $file.path.Replace('/', '\')
            Assert-NoReparsePath $source; Assert-NoReparsePath $target
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            [IO.File]::Copy($source, $target, $false)
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $file.sha256) { throw 'Embedded release hash mismatch.' }
        }
    }
    [IO.File]::Copy([IO.Path]::GetFullPath($LockPath), (Join-Path $destination 'pnwc-release-lock.json'), $false)
    return $lock
}

function Get-PnwcBuildInputs {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Roots)
    $files = New-Object 'System.Collections.Generic.List[object]'
    foreach ($name in @($Roots.Keys | Sort-Object)) {
        $root = Get-SafeLocalPath $Roots[$name]
        Assert-NoReparsePath $root
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "Input root missing: $name" }
        $queue = New-Object 'System.Collections.Generic.Queue[string]'; $queue.Enqueue($root)
        while ($queue.Count) {
            $directory = $queue.Dequeue()
            foreach ($entry in Get-ChildItem -LiteralPath $directory -Force -ErrorAction Stop) {
                Assert-NoReparsePath $entry.FullName
                if ($entry.PSIsContainer) { $queue.Enqueue($entry.FullName); continue }
                if ($files.Count -ge 100000) { throw 'Input inventory exceeds 100000 files.' }
                $files.Add([pscustomobject][ordered]@{ root = $name; path = $entry.FullName.Substring($root.Length + 1).Replace('\','/'); length = $entry.Length; sha256 = (Get-FileHash -LiteralPath $entry.FullName -Algorithm SHA256).Hash.ToLowerInvariant() })
            }
        }
    }
    [pscustomobject][ordered]@{ schemaVersion = 1; algorithm = 'SHA256'; files = @($files | Sort-Object root,path) }
}

function Assert-PnwcBuildInputs {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ManifestPath, [Parameter(Mandatory)][hashtable]$Roots)
    $path = Get-SafeLocalPath $ManifestPath
    Assert-NoReparsePath $path
    if ((Get-Item -LiteralPath $path).Length -gt 32MB) { throw 'Input manifest exceeds size limit.' }
    $expected = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
    $actual = Get-PnwcBuildInputs -Roots $Roots
    if (($expected.schemaVersion -isnot [int] -and $expected.schemaVersion -isnot [long]) -or $expected.schemaVersion -ne 1 -or $expected.algorithm -cne 'SHA256' -or @($expected.files).Count -ne @($actual.files).Count) { throw 'Build input manifest differs (schema or file count).' }
    for ($i = 0; $i -lt @($actual.files).Count; $i++) {
        $a = $actual.files[$i]; $e = $expected.files[$i]
        if ($a.root -cne $e.root -or $a.path -cne $e.path -or $a.length -ne $e.length -or $a.sha256 -ine $e.sha256) { throw "Build input changed: $($a.root)/$($a.path)" }
    }
    return $actual
}

function Invoke-PnwcGitBytes {
    # Captures raw stdout bytes. PowerShell native pipelines would decode and
    # re-encode text, and checkouts may apply eol conversion to working files.
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][string[]]$Arguments)
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = 'git'
    # Repository passed Get-SafeLocalPath (no quotes/metacharacters); arguments
    # are fixed verbs plus lock-validated commits and paths.
    $info.Arguments = '-C "' + $Repository + '" ' + ($Arguments -join ' ')
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($info)
    try {
        $stderr = $process.StandardError.ReadToEndAsync()
        $buffer = New-Object IO.MemoryStream
        $process.StandardOutput.BaseStream.CopyTo($buffer)
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) { throw ('git {0} failed with exit {1}: {2}' -f $Arguments[0], $process.ExitCode, $stderr.Result.Trim()) }
        return ,$buffer.ToArray()
    } finally { $process.Dispose() }
}

function Test-PnwcPinnedCheckouts {
    <#
    Proves that sibling checkouts are the exact commits named by the lock and
    that every locked SHA-256 matches the committed blob bytes. Read-only git
    plumbing (rev-parse, cat-file); nothing is fetched, built or executed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$LockPath, [Parameter(Mandatory)][string]$CheckoutRoot)
    $lock = Read-PnwcReleaseLock $LockPath
    $root = Get-SafeLocalPath $CheckoutRoot
    Assert-NoReparsePath $root
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($project in $lock.projects) {
            $checkout = Join-Path $root $project.name
            Assert-NoReparsePath $checkout
            if (-not (Test-Path -LiteralPath (Join-Path $checkout '.git'))) { throw "Pinned checkout missing: $($project.name)" }
            $head = [Text.Encoding]::ASCII.GetString((Invoke-PnwcGitBytes $checkout @('rev-parse', '--verify', 'HEAD^{commit}'))).Trim()
            if ($head -ine $project.commit) { throw "Checkout $($project.name) is at $head; the lock pins $($project.commit)." }
            foreach ($file in $project.files) {
                $bytes = Invoke-PnwcGitBytes $checkout @('cat-file', 'blob', ($project.commit + ':' + $file.path))
                $actual = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
                if ($actual -ine $file.sha256) { throw "Locked SHA-256 differs from the pinned blob: $($project.name)/$($file.path)" }
            }
            [pscustomobject]@{ Project = $project.name; Commit = $head; Files = @($project.files).Count }
        }
    } finally { $sha.Dispose() }
}

Export-ModuleMember -Function Read-PnwcReleaseLock,Test-PnwcReleaseFiles,Copy-PnwcReleaseFiles,Get-PnwcBuildInputs,Assert-PnwcBuildInputs,Test-PnwcPinnedCheckouts
