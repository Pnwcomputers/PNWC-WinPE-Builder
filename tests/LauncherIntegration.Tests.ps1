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
try {
    [void][IO.Directory]::CreateDirectory($root)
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
    $resolved=[IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-launcher-*') { throw 'Unsafe fixture cleanup.' }
    if (Test-Path -LiteralPath $resolved) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
exit 0
