#Requires -Version 5.1
# Evaluate only pure launcher argument helpers; never execute its menu or builder.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'build-pnwc-winpe.ps1'),[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Builder parse failed.' }
$assignment=$ast.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$launcher'},$true)
$launcher=$assignment.Right.Find({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true).Value
$menu=[Management.Automation.Language.Parser]::ParseInput($launcher,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Launcher parse failed.' }
$helper=$menu.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-CaseArguments'},$true)
. ([scriptblock]::Create($helper.Extent.Text))
$parent=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$root=Join-Path $parent ('pnwc-launcher-' + [guid]::NewGuid().ToString('N'))
$redirects=New-Object 'System.Collections.Generic.List[string]'
$script:LauncherChecks=0
function Assert-Launcher([bool]$Condition,[string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:LauncherChecks++
}
try {
    [void][IO.Directory]::CreateDirectory($root)

    # --- Tools folder selection. Folders stand in for drives. ---
    # The build ID and the marker are written by the builder's own two commands.
    $writers=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-Content' -and $n.Extent.Text -match "PNWC-BuildId\.txt|'\.pnwc-pe'"},$true))
    Assert-Launcher ($writers.Count -eq 2) 'The builder must write one image build ID and one Tools marker.'
    function New-FixtureMedia([string]$Name,[string]$BuildId) {
        $Mount=Join-Path $root "$Name-image"; $MediaTools=Join-Path (Join-Path $root $Name) 'Tools'
        foreach ($d in @((Join-Path $Mount 'Windows\System32'),$MediaTools)) { [void](New-Item -ItemType Directory -Path $d -Force) }
        foreach ($writer in $writers) { . ([scriptblock]::Create($writer.Extent.Text)) }
        Set-Content -LiteralPath (Join-Path $MediaTools 'tools.csv') -Value @('"Category","Name","Path","Args","Console"',"`"Hardware`",`"$Name tool`",`"x.exe`",`"`",`"False`"")
        return (Join-Path $root $Name)
    }
    function New-MarkedDrive([string]$Name,[string[]]$Marker) {
        $folder=Join-Path (Join-Path $root $Name) 'Tools'
        [void](New-Item -ItemType Directory -Path $folder -Force)
        Set-Content -LiteralPath (Join-Path $folder '.pnwc-pe') -Value $Marker
        Set-Content -LiteralPath (Join-Path $folder 'tools.csv') -Value @('"Category","Name","Path","Args","Console"','"Hardware","foreign tool","y.exe","","False"')
        return (Join-Path $root $Name)
    }
    $find=$menu.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Find-Tools'},$true)
    $ramLogs=Join-Path $root 'ram-logs'
    . ([scriptblock]::Create($find.Extent.Text.Replace('X:\PNWC-Logs',$ramLogs)))
    $script:FixtureDrives=@()
    function Get-PSDrive { param($PSProvider) $script:FixtureDrives | ForEach-Object { [pscustomobject]@{ Root=$_ } } }

    $own=New-FixtureMedia 'own' ([guid]::NewGuid().ToString('N'))
    $ownTools=Join-Path $own 'Tools'
    $rebuilt=New-FixtureMedia 'other-build' ([guid]::NewGuid().ToString('N'))
    $older=New-MarkedDrive 'older-build' @('Built 2026-12-01T10:00:00')
    $empty=New-MarkedDrive 'empty-marker' @('')
    $BuildIdPath=Join-Path $root 'own-image\Windows\System32\PNWC-BuildId.txt'

    # One disk layout for ISO and USB (Tools at the root), and the VHD data partition, which mirrors the same folder.
    $script:FixtureDrives=@($own); Find-Tools
    Assert-Launcher ($ToolsRoot -eq $ownTools -and @($Tools).Count -eq 1 -and @($Tools)[0].Name -eq 'own tool') 'Media from this build was not accepted.'
    Assert-Launcher ($ToolsNotes.Count -eq 0) 'Matching media needs no note.'
    Assert-Launcher ($LogRoot -eq (Join-Path $own 'PNWC-Logs')) 'Logs must stay on the matching media.'

    $script:FixtureDrives=@($older,$rebuilt,$empty,$own); Find-Tools
    Assert-Launcher ($ToolsRoot -eq $ownTools) 'A Tools folder on an earlier drive was used instead of this build''s media.'
    foreach ($drive in @($older,$rebuilt,$empty)) { Assert-Launcher (($ToolsNotes -join ' ').Contains((Join-Path $drive 'Tools'))) 'An unused Tools folder was not named.' }

    $script:FixtureDrives=@($older,$rebuilt,$empty); Find-Tools
    Assert-Launcher (-not $ToolsRoot -and @($Tools).Count -eq 0) 'Tools from another build were offered.'
    Assert-Launcher ($LogRoot -eq $ramLogs) 'Logs were sent to a drive that is not from this build.'
    Assert-Launcher (($ToolsNotes -join ' ') -match 'no external tools are offered') 'The missing Tools folder was not reported.'
    Assert-Launcher (-not (Test-Path -LiteralPath (Join-Path $older 'PNWC-Logs'))) 'A folder was created on another drive.'

    $copy=Join-Path $root 'copy'
    [void](New-Item -ItemType Directory -Path $copy)
    Copy-Item -LiteralPath $ownTools -Destination $copy -Recurse -Force
    $script:FixtureDrives=@($copy,$own); Find-Tools
    Assert-Launcher (-not $ToolsRoot -and ($ToolsNotes -join ' ') -match 'more than one drive') 'Two matching drives must not be chosen between silently.'

    $savedId=$BuildIdPath; $BuildIdPath=Join-Path $root 'no-such-file.txt'
    $script:FixtureDrives=@($own,$empty); Find-Tools
    Assert-Launcher (-not $ToolsRoot) 'An image without a build ID accepted a Tools folder.'
    $BuildIdPath=$savedId

    # A drive whose Tools folder or marker only points at the real one is not this build's media.
    $linkType=if ($env:OS -eq 'Windows_NT') { 'Junction' } else { 'SymbolicLink' }
    $linked=Join-Path $root 'linked'
    [void](New-Item -ItemType Directory -Path $linked)
    $link=Join-Path $linked 'Tools'
    [void](New-Item -ItemType $linkType -Path $link -Value $ownTools)
    $redirects.Add($link)
    $script:FixtureDrives=@($linked,$own); Find-Tools
    Assert-Launcher ($ToolsRoot -eq $ownTools) 'A redirected Tools folder was treated as this build''s media.'
    $pointed=New-MarkedDrive 'pointed' @('x')
    $pointedMarker=Join-Path (Join-Path $pointed 'Tools') '.pnwc-pe'
    [IO.File]::Delete($pointedMarker)
    $made=$false
    try { [void](New-Item -ItemType SymbolicLink -Path $pointedMarker -Value (Join-Path $ownTools '.pnwc-pe')); $made=$true } catch { Write-Warning "Redirected marker check not run, no right to create symbolic links: $_" }
    if ($made) {
        $script:FixtureDrives=@($pointed,$own); Find-Tools
        Assert-Launcher ($ToolsRoot -eq $ownTools) 'A redirected marker was treated as this build''s media.'
        [IO.File]::Delete($pointedMarker)
    }
    Assert-Launcher ($launcher -match 'foreach \(\$note in \$ToolsNotes\)') 'The menu must show the notes about the Tools folder.'
    Write-Host "$script:LauncherChecks Tools folder checks passed."

    $probe=Join-Path $root 'probe.ps1'
    [IO.File]::WriteAllText($probe,@'
param([string]$ReportDir,[string]$CaseRoot,[string]$CaseId,[string]$OfflineDrive)
if ($ReportDir -and $CaseRoot) { throw 'Conflicting report selection.' }
if (-not $ReportDir -and -not ($CaseRoot -and $CaseId)) { throw 'No output selected.' }
[pscustomobject]@{ ReportDir=$ReportDir; CaseRoot=$CaseRoot; CaseId=$CaseId; OfflineDrive=$OfflineDrive } | ConvertTo-Json -Compress
exit 0
'@)
    $shell=(Get-Process -Id $PID).Path
    $LogRoot=Join-Path $root 'logs with spaces'; $Case=$null
    $arguments=@(Get-CaseArguments $probe)
    if ($arguments.Count -ne 2 -or $arguments[0] -ne '-ReportDir') { throw 'Standalone output arguments changed.' }
    $result=(& $shell -NoProfile -File $probe @arguments | ConvertFrom-Json)
    if ($LASTEXITCODE -ne 0 -or $result.ReportDir -ne $LogRoot) { throw 'Standalone launch failed.' }
    $Case=[pscustomobject]@{CaseDirectory=(Join-Path $root 'cases with spaces\VM-001');CaseId='VM-001'}
    $arguments=@(Get-CaseArguments $probe)
    if ('-ReportDir' -in $arguments -or $arguments.Count -ne 4) { throw 'Case launch has conflicting output arguments.' }
    $result=(& $shell -NoProfile -File $probe @arguments -OfflineDrive E: | ConvertFrom-Json)
    if ($LASTEXITCODE -ne 0 -or $result.CaseId -ne 'VM-001' -or $result.OfflineDrive -ne 'E:' -or $result.CaseRoot -ne (Split-Path $Case.CaseDirectory -Parent)) { throw 'Case/offline launch failed.' }
    # Guard both real Recovery invocation sites against reintroducing a second
    # output selector outside the helper.
    $calls=@($menu.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.Extent.Text -match '\$recovery\b.*@caseArguments'},$true))
    if ($calls.Count -ne 2 -or @($calls | Where-Object { $_.Extent.Text -match '-ReportDir' }).Count) { throw 'Recovery launch sites bypass argument selection.' }
    Write-Host '5 launcher integration checks passed. No inventory provider or builder executed.'
} finally {
    foreach ($path in $redirects) { if (Test-Path -LiteralPath $path) { [IO.Directory]::Delete($path) } }
    $resolved=[IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-launcher-*') { throw 'Unsafe fixture cleanup.' }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
exit 0
