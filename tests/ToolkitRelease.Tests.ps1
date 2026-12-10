#Requires -Version 5.1
# Dependency-free ordinary-file fixtures. No elevated builder, ADK tools,
# downloaded code, physical media, network requests or disk operations execute.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $repo 'src\ToolkitRelease.psm1') -Force
$script:ReleaseChecks = 0
function Check-Release([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:ReleaseChecks++
}
function Refuses-Release([scriptblock]$Action, [string]$Message) {
    $refused = $false
    try { & $Action | Out-Null } catch { $refused = $true }
    Check-Release $refused $Message
}
function Write-FixtureText([string]$Path, [string]$Content) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Content, (New-Object Text.UTF8Encoding($false)))
}
function Write-FixtureLock($Lock, [string]$Path) {
    Write-FixtureText $Path ($Lock | ConvertTo-Json -Depth 12)
}
function Copy-FixtureObject($Object) {
    $Object | ConvertTo-Json -Depth 12 | ConvertFrom-Json
}
$fixtureParent = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$fixture = Join-Path $fixtureParent ('pnwc-release-' + [guid]::NewGuid().ToString('N'))
$junctions = New-Object 'System.Collections.Generic.List[string]'
[void][IO.Directory]::CreateDirectory($fixture)
try {
    foreach ($relative in @('src\ToolkitRelease.psm1','Get-PnwcRelease.ps1','New-PnwcBuildInputManifest.ps1')) {
        $tokens = $null; $parseErrors = $null
        [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $repo $relative), [ref]$tokens, [ref]$parseErrors)
        Check-Release (@($parseErrors).Count -eq 0) "Release source did not parse: $relative"
    }
    $source = Join-Path $fixture 'source'
    $lockPath = Join-Path $fixture 'lock.json'
    $global:PnwcFixtureDownloadBytes = @{}
    $projects = @()
    foreach ($name in @('SystemTester','DeployWorkstation')) {
        $files = @()
        $commit = if ($name -eq 'SystemTester') { ('a' * 40) } else { ('b' * 40) }
        foreach ($path in @('Entry.ps1','toolkit/PNWC.Toolkit.psm1','toolkit/stage-result.schema.json')) {
            $text = 'Synthetic fixture ' + $name + '/' + $path
            $local = Join-Path (Join-Path $source $name) $path.Replace('/','\')
            Write-FixtureText $local $text
            $hash = (Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLowerInvariant()
            $files += [pscustomobject]@{ path = $path; sha256 = $hash }
            $global:PnwcFixtureDownloadBytes['https://raw.githubusercontent.com/Pnwcomputers/' + $name + '/' + $commit + '/' + $path] = [IO.File]::ReadAllBytes($local)
        }
        $projects += [pscustomobject]@{ name = $name; repository = 'Pnwcomputers/' + $name; commit = $commit; files = $files }
    }
    $baseline = [pscustomobject]@{ schemaVersion = 1; channel = 'candidate'; projects = $projects }
    Write-FixtureLock $baseline $lockPath
    $decoded = Read-PnwcReleaseLock $lockPath
    Check-Release (@($decoded.projects).Count -eq 2 -and $decoded.projects[0].commit.Length -eq 40) 'Pinned commit lock was not preserved.'
    $verified = Test-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source
    Check-Release ($verified.projects[0].files[1].sha256.Length -eq 64) 'Pinned content hashes were not preserved.'

    $bundle = Join-Path $fixture 'verified-bundle'
    $null = Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source -DestinationDirectory $bundle
    foreach ($project in $baseline.projects) {
        foreach ($file in $project.files) {
            $staged = Join-Path (Join-Path $bundle $project.name) $file.path.Replace('/','\')
            Check-Release ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -eq $file.sha256) 'Release bundle lost or changed a dependency.'
        }
    }
    Check-Release ([IO.File]::ReadAllText((Join-Path $bundle 'pnwc-release-lock.json')) -ceq [IO.File]::ReadAllText($lockPath)) 'Embedded lock changed.'
    Refuses-Release { Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source -DestinationDirectory $bundle } 'Existing bundle could be overwritten.'
    Check-Release ((Get-ChildItem -LiteralPath $bundle -Recurse -File).Count -eq 7) 'Rejected repeat copy changed the existing bundle.'
    $emptyOutput = Join-Path $fixture 'existing-empty-output'
    [void][IO.Directory]::CreateDirectory($emptyOutput)
    Refuses-Release { Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source -DestinationDirectory $emptyOutput } 'Existing empty output was accepted.'

    $changed = Join-Path $source 'SystemTester\Entry.ps1'
    $originalBytes = [IO.File]::ReadAllBytes($changed)
    Write-FixtureText $changed 'Changed fixture source'
    $badOutput = Join-Path $fixture 'changed-input-output'
    Refuses-Release { Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source -DestinationDirectory $badOutput } 'Changed source hash was accepted.'
    Check-Release (-not (Test-Path -LiteralPath $badOutput)) 'Changed input created output before full verification.'
    [IO.File]::WriteAllBytes($changed, $originalBytes)
    $missing = Join-Path $source 'DeployWorkstation\toolkit\PNWC.Toolkit.psm1'
    $missingBytes = [IO.File]::ReadAllBytes($missing)
    [IO.File]::Delete($missing)
    $missingOutput = Join-Path $fixture 'missing-input-output'
    Refuses-Release { Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $source -DestinationDirectory $missingOutput } 'Missing dependency was accepted.'
    Check-Release (-not (Test-Path -LiteralPath $missingOutput)) 'Missing input created output before full verification.'
    [IO.File]::WriteAllBytes($missing, $missingBytes)

    foreach ($example in @(
        @{ name = 'string schema version'; edit = { param($l) $l.schemaVersion = '1' } },
        @{ name = 'unknown repository'; edit = { param($l) $l.projects[0].repository = 'Other/SystemTester' } },
        @{ name = 'unknown project'; edit = { param($l) $l.projects[0].name = 'Unknown'; $l.projects[0].repository = 'Pnwcomputers/Unknown' } },
        @{ name = 'latest ref'; edit = { param($l) $l.projects[0].commit = 'latest' } },
        @{ name = 'short commit'; edit = { param($l) $l.projects[0].commit = 'abcdef0' } },
        @{ name = 'nonhex commit'; edit = { param($l) $l.projects[0].commit = 'z' * 40 } },
        @{ name = 'missing hash'; edit = { param($l) $l.projects[0].files[0].PSObject.Properties.Remove('sha256') } },
        @{ name = 'short hash'; edit = { param($l) $l.projects[0].files[0].sha256 = 'abc123' } },
        @{ name = 'duplicate project'; edit = { param($l) $l.projects = @($l.projects) + @($l.projects[0]) } },
        @{ name = 'duplicate path'; edit = { param($l) $l.projects[0].files = @($l.projects[0].files) + @($l.projects[0].files[0]) } },
        @{ name = 'traversal'; edit = { param($l) $l.projects[0].files[0].path = 'toolkit/../escape.ps1' } },
        @{ name = 'absolute path'; edit = { param($l) $l.projects[0].files[0].path = 'C:/escape.ps1' } },
        @{ name = 'backslash traversal'; edit = { param($l) $l.projects[0].files[0].path = '..\escape.ps1' } },
        @{ name = 'duplicate separators'; edit = { param($l) $l.projects[0].files[0].path = 'toolkit//file.ps1' } },
        @{ name = 'reserved device'; edit = { param($l) $l.projects[0].files[0].path = 'toolkit/CON.txt' } },
        @{ name = 'unsupported channel'; edit = { param($l) $l.channel = 'production' } }
    )) {
        $invalid = Copy-FixtureObject $baseline
        & $example.edit $invalid
        Write-FixtureLock $invalid $lockPath
        Refuses-Release { Read-PnwcReleaseLock $lockPath } ("Accepted invalid lock: " + $example.name)
    }
    Write-FixtureLock $baseline $lockPath

    # The downloader uses an explicit fake and never invokes a network cmdlet.
    $global:PnwcFixtureDownloadCalls = New-Object 'System.Collections.Generic.List[string]'
    $global:PnwcFixtureCorruptDownload = $false
    function Invoke-WebRequest {
        [CmdletBinding()]
        param([switch]$UseBasicParsing,[string]$Uri,[int]$MaximumRedirection,[int]$TimeoutSec,[string]$OutFile)
        if (-not $global:PnwcFixtureDownloadBytes.ContainsKey($Uri)) { throw "Unexpected fixture URL: $Uri" }
        $global:PnwcFixtureDownloadCalls.Add($Uri)
        Check-Release ($Uri -match '/[a-f0-9]{40}/' -and $MaximumRedirection -eq 0 -and $TimeoutSec -gt 0) 'Download did not use a pinned bounded request.'
        $bytes = if ($global:PnwcFixtureCorruptDownload) { [Text.Encoding]::UTF8.GetBytes('Corrupt fixture download') } else { $global:PnwcFixtureDownloadBytes[$Uri] }
        [IO.File]::WriteAllBytes($OutFile, $bytes)
    }
    Check-Release ((Get-Command Invoke-WebRequest).CommandType -eq 'Function') 'Network fake is not in effect.'
    $download = Join-Path $fixture 'downloaded'
    & (Join-Path $repo 'Get-PnwcRelease.ps1') -LockPath $lockPath -DestinationDirectory $download | Out-Null
    Check-Release ($global:PnwcFixtureDownloadCalls.Count -eq 6) 'Downloader lost dependencies or made unexpected requests.'
    $null = Test-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $download
    Check-Release (Test-Path -LiteralPath (Join-Path $download 'pnwc-release-lock.json') -PathType Leaf) 'Downloader omitted the release lock.'
    $beforeRepeat = $global:PnwcFixtureDownloadCalls.Count
    Refuses-Release { & (Join-Path $repo 'Get-PnwcRelease.ps1') -LockPath $lockPath -DestinationDirectory $download } 'Downloader accepted existing output.'
    Check-Release ($global:PnwcFixtureDownloadCalls.Count -eq $beforeRepeat) 'Downloader requested files before refusing existing output.'
    $global:PnwcFixtureCorruptDownload = $true
    $corruptOutput = Join-Path $fixture 'corrupt-download'
    Refuses-Release { & (Join-Path $repo 'Get-PnwcRelease.ps1') -LockPath $lockPath -DestinationDirectory $corruptOutput } 'Downloader accepted a content hash mismatch.'
    Check-Release (-not (Test-Path -LiteralPath (Join-Path $corruptOutput 'SystemTester\Entry.ps1'))) 'Hash mismatch published a final downloaded file.'
    Check-Release (@(Get-ChildItem -LiteralPath $corruptOutput -Recurse -File).Count -eq 0) 'Failed download retained temporary bytes as bundle content.'
    $global:PnwcFixtureCorruptDownload = $false

    # Reproducible input inventory uses exact paths, lengths and SHA-256 bytes,
    # including hidden files. Three tiny fixture roots stand in for ADK/source.
    $build = Join-Path $fixture 'build'
    $adk = Join-Path $fixture 'adk'
    $roots = @{
        Source = (Join-Path $build 'Source')
        WinPE = (Join-Path $adk 'Windows Preinstallation Environment\amd64')
        DeploymentTools = (Join-Path $adk 'Deployment Tools\amd64')
    }
    foreach ($name in @('Source','WinPE','DeploymentTools')) {
        Write-FixtureText (Join-Path $roots[$name] 'fixture.bin') ('Fixture bytes: ' + $name)
    }
    $hidden = Join-Path $roots.Source 'hidden.txt'
    Write-FixtureText $hidden 'Hidden input'
    [IO.File]::SetAttributes($hidden, [IO.FileAttributes]::Hidden)
    $inputs = Get-PnwcBuildInputs -Roots $roots
    Check-Release ($inputs.schemaVersion -eq 1 -and $inputs.algorithm -ceq 'SHA256' -and @($inputs.files).Count -eq 4) 'Input inventory header/count changed.'
    Check-Release (@($inputs.files | Where-Object { $_.path -eq 'hidden.txt' }).Count -eq 1) 'Hidden build input was omitted.'
    $alternate = @{ DeploymentTools = $roots.DeploymentTools; WinPE = $roots.WinPE; Source = $roots.Source }
    Check-Release (($inputs | ConvertTo-Json -Depth 6 -Compress) -ceq ((Get-PnwcBuildInputs -Roots $alternate) | ConvertTo-Json -Depth 6 -Compress)) 'Inventory depends on hashtable iteration order.'
    $manifestPath = Join-Path $fixture 'inputs.json'
    & (Join-Path $repo 'New-PnwcBuildInputManifest.ps1') -BuildRoot $build -AdkRoot $adk -OutputPath $manifestPath | Out-Null
    $null = Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots
    Check-Release ([IO.File]::Exists($manifestPath)) 'Input-manifest wrapper did not create output.'
    $savedManifest = [IO.File]::ReadAllText($manifestPath)
    $invalidManifest = $savedManifest | ConvertFrom-Json
    $invalidManifest.schemaVersion = '1'
    $invalidManifestPath = Join-Path $fixture 'invalid-inputs.json'
    Write-FixtureText $invalidManifestPath ($invalidManifest | ConvertTo-Json -Depth 6)
    Refuses-Release { Assert-PnwcBuildInputs -ManifestPath $invalidManifestPath -Roots $roots } 'String input-manifest schema version was accepted.'
    Refuses-Release { & (Join-Path $repo 'New-PnwcBuildInputManifest.ps1') -BuildRoot $build -AdkRoot $adk -OutputPath $manifestPath } 'Input manifest could be overwritten.'
    Check-Release ([IO.File]::ReadAllText($manifestPath) -ceq $savedManifest) 'Rejected manifest rewrite changed earlier content.'
    $overlap = Join-Path $roots.Source 'inputs.json'
    Refuses-Release { & (Join-Path $repo 'New-PnwcBuildInputManifest.ps1') -BuildRoot $build -AdkRoot $adk -OutputPath $overlap } 'Manifest could include itself in inventoried input.'
    Check-Release (-not [IO.File]::Exists($overlap)) 'Overlapping input manifest was written.'

    $drift = Join-Path $roots.Source 'fixture.bin'
    $driftBytes = [IO.File]::ReadAllBytes($drift)
    $different = [byte[]]$driftBytes.Clone(); $different[0] = $different[0] -bxor 1
    [IO.File]::WriteAllBytes($drift, $different)
    Refuses-Release { Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots } 'Same-length content drift was accepted.'
    [IO.File]::WriteAllBytes($drift, $driftBytes)
    $added = Join-Path $roots.WinPE 'added.bin'
    Write-FixtureText $added 'Added input'
    Refuses-Release { Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots } 'Added build input was accepted.'
    [IO.File]::Delete($added)
    [IO.File]::Delete($drift)
    Refuses-Release { Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots } 'Removed build input was accepted.'
    [IO.File]::WriteAllBytes($drift, $driftBytes)
    $renamed = Join-Path $roots.Source 'renamed.bin'
    [IO.File]::Move($drift, $renamed)
    Refuses-Release { Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots } 'Renamed build input with identical content was accepted.'
    [IO.File]::Move($renamed, $drift)
    [IO.File]::SetLastWriteTimeUtc($drift, [DateTime]::UtcNow.AddDays(-7))
    $null = Assert-PnwcBuildInputs -ManifestPath $manifestPath -Roots $roots
    Check-Release $true 'Metadata-only timestamp change should not change exact content inputs.'
    $missingRootOutput = Join-Path $fixture 'missing-root-manifest.json'
    Refuses-Release { & (Join-Path $repo 'New-PnwcBuildInputManifest.ps1') -BuildRoot (Join-Path $fixture 'missing-build') -AdkRoot $adk -OutputPath $missingRootOutput } 'Missing inventory root was accepted.'
    Check-Release (-not [IO.File]::Exists($missingRootOutput)) 'Missing inventory root created manifest output.'

    # NTFS junction fixtures need no administrator privilege. If this filesystem
    # cannot create one, record the unavailable fixture explicitly.
    $junction = Join-Path $fixture 'source-link'
    $linkCreated = $false
    try {
        New-Item -Path $junction -ItemType Junction -Value $source -ErrorAction Stop | Out-Null
        $junctions.Add($junction); $linkCreated = $true
    } catch { Write-Output ('SKIP: Junction fixture unavailable: ' + $_.Exception.Message) }
    if ($linkCreated) {
        Refuses-Release { Test-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $junction } 'Linked release input root was accepted.'
        $linkedOutput = Join-Path $fixture 'linked-output'
        Refuses-Release { Copy-PnwcReleaseFiles -LockPath $lockPath -SourceRoot $junction -DestinationDirectory $linkedOutput } 'Linked source bundle was accepted.'
        Check-Release (-not (Test-Path -LiteralPath $linkedOutput)) 'Linked input created release output.'
        Refuses-Release { Get-PnwcBuildInputs -Roots @{ Source = $junction } } 'Linked build input root was accepted.'
        $nestedLink = Join-Path $roots.Source 'dependency-link'
        New-Item -Path $nestedLink -ItemType Junction -Value $roots.WinPE -ErrorAction Stop | Out-Null
        $junctions.Add($nestedLink)
        Refuses-Release { Get-PnwcBuildInputs -Roots $roots } 'Nested linked build input was followed.'
    }
    # Pinned checkout coherence against a disposable local git repository.
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        $pinRoot = Join-Path $fixture 'pins'
        $pinRepo = Join-Path $pinRoot 'SystemTester'
        [void][IO.Directory]::CreateDirectory($pinRepo)
        $pinBytes = (New-Object Text.UTF8Encoding($false)).GetBytes("Write-Output 'pinned fixture'`n")
        [IO.File]::WriteAllBytes((Join-Path $pinRepo 'tool.ps1'), $pinBytes)
        $prior = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try {
            & git -C $pinRepo -c init.defaultBranch=main init -q 2>&1 | Out-Null
            & git -C $pinRepo add tool.ps1 2>&1 | Out-Null
            & git -C $pinRepo -c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit -q -m fixture 2>&1 | Out-Null
            $pinCommit = (& git -C $pinRepo rev-parse HEAD).Trim()
        } finally { $ErrorActionPreference = $prior }
        $pinSha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($pinBytes)).Replace('-', '').ToLowerInvariant()
        $pinLock = [pscustomobject]@{ schemaVersion = 1; channel = 'candidate'; projects = @([pscustomobject]@{ name = 'SystemTester'; repository = 'Pnwcomputers/SystemTester'; commit = $pinCommit; files = @([pscustomobject]@{ path = 'tool.ps1'; sha256 = $pinSha }) }) }
        $pinLockPath = Join-Path $fixture 'pin-lock.json'
        Write-FixtureLock $pinLock $pinLockPath
        $pinned = @(Test-PnwcPinnedCheckouts -LockPath $pinLockPath -CheckoutRoot $pinRoot)
        Check-Release ($pinned.Count -eq 1 -and $pinned[0].Commit -eq $pinCommit -and $pinned[0].Files -eq 1) 'Matching pinned checkout was not accepted.'
        $wrongHash = Copy-FixtureObject $pinLock; $wrongHash.projects[0].files[0].sha256 = ('0' * 64)
        Write-FixtureLock $wrongHash $pinLockPath
        Refuses-Release { Test-PnwcPinnedCheckouts -LockPath $pinLockPath -CheckoutRoot $pinRoot } 'Locked hash differing from the committed blob was accepted.'
        $wrongCommit = Copy-FixtureObject $pinLock; $wrongCommit.projects[0].commit = ('c' * 40)
        Write-FixtureLock $wrongCommit $pinLockPath
        Refuses-Release { Test-PnwcPinnedCheckouts -LockPath $pinLockPath -CheckoutRoot $pinRoot } 'Checkout at a different commit than the lock was accepted.'
        $missingRepo = Copy-FixtureObject $pinLock; $missingRepo.projects[0].name = 'DeployWorkstation'; $missingRepo.projects[0].repository = 'Pnwcomputers/DeployWorkstation'
        Write-FixtureLock $missingRepo $pinLockPath
        Refuses-Release { Test-PnwcPinnedCheckouts -LockPath $pinLockPath -CheckoutRoot $pinRoot } 'Missing pinned checkout was accepted.'
        # Uncommitted working-tree edits do not satisfy or break the committed pin.
        [IO.File]::WriteAllText((Join-Path $pinRepo 'tool.ps1'), 'edited after commit')
        Write-FixtureLock $pinLock $pinLockPath
        Check-Release (@(Test-PnwcPinnedCheckouts -LockPath $pinLockPath -CheckoutRoot $pinRoot).Count -eq 1) 'Pin verification read working files instead of committed blobs.'
    } else { Write-Output 'SKIP: git unavailable; pinned checkout fixture not run.' }
    Write-Output ("PASS: {0} release/input fixture checks; no network or physical build." -f $script:ReleaseChecks)
} finally {
    # Delete links themselves first, then only the verified generated fixture.
    foreach ($link in $junctions) {
        if ([IO.Directory]::Exists($link)) { [IO.Directory]::Delete($link) }
    }
    $resolved = [IO.Path]::GetFullPath($fixture)
    if ((Split-Path $resolved -Leaf) -like 'pnwc-release-*' -and
        (Split-Path $resolved -Parent) -eq ([IO.Path]::GetFullPath($fixtureParent).TrimEnd('\'))) {
        Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Stop
    }
}
