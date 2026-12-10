#Requires -Version 5.1
# Disposable ordinary files and stub scripts only. Never downloads, builds,
# mounts, formats, elevates or runs the real builder or ADK tools.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$shell = (Get-Process -Id $PID).Path
$script:BenchChecks = 0
function Check-Bench([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message }; $script:BenchChecks++ }
function Invoke-Child([string]$Script, [string[]]$Arguments) {
    $prior = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $output = & $shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Script @Arguments 2>&1 | Out-String
        [pscustomobject]@{ Exit = $LASTEXITCODE; Output = $output }
    } finally { $ErrorActionPreference = $prior }
}
function Write-Utf8([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}
$parent = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$fixture = Join-Path $parent ('pnwc-bench-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    foreach ($relative in @('Initialize-PnwcVmBench.ps1', 'New-PnwcBenchFixture.ps1')) {
        $tokens = $null; $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $repo $relative), [ref]$tokens, [ref]$errors)
        Check-Bench (@($errors).Count -eq 0) "Did not parse: $relative"
    }

    # --- Fixture generator -------------------------------------------------
    $generator = Join-Path $repo 'New-PnwcBenchFixture.ps1'
    $bench = Join-Path $fixture 'source-disk\PNWC-Bench'
    $made = Invoke-Child $generator @('-Destination', $bench, '-LargeFileMiB', '1')
    Check-Bench ($made.Exit -eq 0) "Fixture generator failed: $($made.Output)"
    Check-Bench ((Get-Item -LiteralPath (Join-Path $bench 'Default\large\large.bin')).Length -eq 1MB) 'Large fixture has the wrong size.'
    Check-Bench ((Get-Item -LiteralPath (Join-Path $bench 'Default\empty.bin')).Length -eq 0) 'Empty fixture missing.'
    $link = Get-Item -LiteralPath (Join-Path $bench 'RecordMode\link-to-nested') -Force
    Check-Bench ([bool]($link.Attributes -band [IO.FileAttributes]::ReparsePoint)) 'RecordMode junction missing.'
    Check-Bench (-not (Test-Path -LiteralPath (Join-Path $bench 'Default\link-to-nested'))) 'Default tree must contain only ordinary items.'
    Check-Bench (Test-Path -LiteralPath (Join-Path $bench 'RecordMode\Report~1.txt') -PathType Leaf) 'Tilde-digit fixture missing.'
    $rows = @(Import-Csv -LiteralPath (Join-Path $bench 'fixture-hashes.csv'))
    Check-Bench ($rows.Count -eq 11 -and @($rows | Where-Object RelativePath -like 'link-to-nested*').Count -eq 0) "Hash list should hold 11 ordinary files, got $($rows.Count)."
    $bad = @($rows | Where-Object { (Get-FileHash -LiteralPath (Join-Path (Join-Path $bench $_.Tree) $_.RelativePath) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $_.Sha256 })
    Check-Bench ($bad.Count -eq 0) 'Hash list disagrees with fixture contents.'
    $again = Invoke-Child $generator @('-Destination', $bench, '-LargeFileMiB', '1')
    Check-Bench ($again.Exit -ne 0 -and $again.Output -match 'already exists') 'Existing fixture destination was reused.'
    Check-Bench ((Invoke-Child $generator @('-Destination', 'X:\PNWC-Bench')).Exit -ne 0) 'RAM drive destination accepted.'
    Check-Bench ((Invoke-Child $generator @('-Destination', 'relative\path')).Exit -ne 0) 'Relative destination accepted.'
    Check-Bench ((Invoke-Child $generator @('-Destination', 'E:\')).Exit -ne 0) 'Drive root destination accepted.'

    # --- Host prep orchestration against stub steps ---------------------------
    $builder = Join-Path $fixture 'builder'
    foreach ($relative in @('Initialize-PnwcVmBench.ps1', 'src\BuildSafety.psm1', 'src\ToolkitRelease.psm1')) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName((Join-Path $builder $relative)))
        Copy-Item -LiteralPath (Join-Path $repo $relative) -Destination (Join-Path $builder $relative)
    }
    $bundleSource = Join-Path $fixture 'bundle-source'
    Write-Utf8 (Join-Path $bundleSource 'SystemTester\tool.ps1') "Write-Output 'stub'`n"
    $toolSha = (Get-FileHash -LiteralPath (Join-Path $bundleSource 'SystemTester\tool.ps1') -Algorithm SHA256).Hash.ToLowerInvariant()
    $lock = [ordered]@{ schemaVersion = 1; channel = 'candidate'; projects = @([ordered]@{ name = 'SystemTester'; repository = 'Pnwcomputers/SystemTester'; commit = ('a' * 40); files = @([ordered]@{ path = 'tool.ps1'; sha256 = $toolSha }) }) }
    Write-Utf8 (Join-Path $builder 'data\pnwc-release-lock.json') ($lock | ConvertTo-Json -Depth 6)
    $log = Join-Path $fixture 'stub-calls.log'
    Write-Utf8 (Join-Path $builder 'Get-PnwcRelease.ps1') (@'
param($LockPath, $DestinationDirectory)
Add-Content -LiteralPath '__LOG__' -Value "release $DestinationDirectory"
Copy-Item -LiteralPath '__BUNDLE__' -Destination $DestinationDirectory -Recurse
'@).Replace('__LOG__', $log).Replace('__BUNDLE__', $bundleSource)
    Write-Utf8 (Join-Path $builder 'New-PnwcBuildInputManifest.ps1') (@'
param($BuildRoot, $AdkRoot, $OutputPath)
Add-Content -LiteralPath '__LOG__' -Value "manifest $BuildRoot $OutputPath"
[IO.File]::WriteAllText($OutputPath, '{"schemaVersion":1,"algorithm":"SHA256","files":[]}')
'@).Replace('__LOG__', $log)
    Write-Utf8 (Join-Path $builder 'Test-PnwcBuildReadiness.ps1') (@'
param($BuildRoot, $AdkRoot, $ToolkitLockPath, $ToolkitSourceRoot)
Add-Content -LiteralPath '__LOG__' -Value "readiness $BuildRoot $ToolkitSourceRoot"
$code = [int][IO.File]::ReadAllText('__EXIT__')
[pscustomobject]@{ RequiredFilesPresent = ($code -eq 0); Bundle = 'HashesVerified' }
exit $code
'@).Replace('__LOG__', $log).Replace('__EXIT__', (Join-Path $fixture 'readiness-exit.txt'))
    $prep = Join-Path $builder 'Initialize-PnwcVmBench.ps1'
    $adk = Join-Path $fixture 'adk'
    $buildRoot = Join-Path $fixture 'vm-build'
    $reviewed = Join-Path $fixture 'reviewed'

    Write-Utf8 (Join-Path $fixture 'readiness-exit.txt') '0'
    $ok = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$reviewed\bundle", '-ManifestPath', "$reviewed\inputs.json", '-AdkRoot', $adk)
    Check-Bench ($ok.Exit -eq 0 -and $ok.Output -match 'Build-PnwcVmIso\.ps1 -BuildRoot') "Prep did not finish ready: $($ok.Exit) $($ok.Output)"
    foreach ($relative in @('Source\Tools','Source\Drop','Source\Updates','Source\Drivers\Storage','Source\Drivers\Network','Source\Drivers\GPU')) {
        Check-Bench (Test-Path -LiteralPath (Join-Path $buildRoot $relative) -PathType Container) "Missing input folder $relative"
    }
    $record = [IO.File]::ReadAllText("$reviewed\inputs.prep.json") | ConvertFrom-Json
    Check-Bench ($record.readinessExitCode -eq 0 -and $record.stagingMode -eq 'Downloaded' -and $record.pinnedProjects[0].commit -eq ('a' * 40)) 'Prep record lacks readiness/lock identity.'
    Check-Bench ($record.inputManifestSha256 -eq (Get-FileHash -LiteralPath "$reviewed\inputs.json" -Algorithm SHA256).Hash.ToLowerInvariant()) 'Prep record manifest hash mismatch.'
    $calls = @([IO.File]::ReadAllLines($log))
    Check-Bench ($calls.Count -eq 3 -and $calls[0] -like 'release *' -and $calls[1] -like 'manifest *' -and $calls[2] -like 'readiness *') "Steps ran out of order: $($calls -join ' | ')"

    $reuse = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$reviewed\bundle", '-ManifestPath', "$reviewed\inputs.json", '-AdkRoot', $adk, '-UseExistingStaging')
    Check-Bench ($reuse.Exit -ne 0 -and $reuse.Output -match 'already exists') 'Existing reviewed manifest could be replaced.'
    $noReuse = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$reviewed\bundle", '-ManifestPath', "$reviewed\inputs2.json", '-AdkRoot', $adk)
    Check-Bench ($noReuse.Exit -ne 0 -and $noReuse.Output -match 'StagingDirectory already exists') 'Existing staging was silently reused.'

    Write-Utf8 (Join-Path $fixture 'readiness-exit.txt') '1'
    $notReady = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$reviewed\bundle", '-ManifestPath', "$reviewed\inputs3.json", '-AdkRoot', $adk, '-UseExistingStaging')
    $notReadyRecord = [IO.File]::ReadAllText("$reviewed\inputs3.prep.json") | ConvertFrom-Json
    Check-Bench ($notReady.Exit -eq 1 -and $notReadyRecord.readinessExitCode -eq 1 -and $notReadyRecord.stagingMode -eq 'VerifiedExisting' -and $notReady.Output -notmatch 'Ready\. Review') 'Failed readiness was reported as ready.'

    Write-Utf8 "$reviewed\bundle\SystemTester\tool.ps1" 'tampered'
    $tampered = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$reviewed\bundle", '-ManifestPath', "$reviewed\inputs4.json", '-AdkRoot', $adk, '-UseExistingStaging')
    Check-Bench ($tampered.Exit -ne 0 -and -not (Test-Path -LiteralPath "$reviewed\inputs4.json")) 'Tampered staging passed before the manifest step.'

    $inside = Invoke-Child $prep @('-BuildRoot', $buildRoot, '-StagingDirectory', "$buildRoot\Source\bundle", '-ManifestPath', "$reviewed\inputs5.json", '-AdkRoot', $adk)
    Check-Bench ($inside.Exit -ne 0 -and $inside.Output -match 'outside the build root') 'Staging inside the build root was accepted.'

    Write-Host "$script:BenchChecks VM bench prep/fixture checks passed. No download, build, mount or VM action."
} finally {
    $resolved = [IO.Path]::GetFullPath($fixture)
    if ([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-bench-*') { throw 'Unsafe cleanup target.' }
    Get-ChildItem -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | ForEach-Object { [IO.Directory]::Delete($_.FullName) }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
exit 0
