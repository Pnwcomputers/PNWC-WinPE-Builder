#Requires -Version 5.1
# Real harmless cmd children only. No ADK programs or media commands execute.
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'build-pnwc-winpe.ps1'),[ref]$tokens,[ref]$errors)
$function=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-Adk'},$true)
. ([scriptblock]::Create($function.Extent.Text))
$parent=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$root=Join-Path $parent ('pnwc-adk-command-'+[guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory($root)
    $DandI=Join-Path $root 'fixture-env.cmd'
    [IO.File]::WriteAllText($DandI,"@echo off`r`nexit /b 0`r`n")
    $before=@(Get-ChildItem -LiteralPath $env:TEMP -Filter 'pnwcpe-*.cmd' | ForEach-Object FullName)
    $text=Invoke-Adk 'echo 0% complete 1>&2' 6>&1 | Out-String
    if($text -notmatch '0% complete'){throw 'Native stderr progress was lost.'}
    if($ErrorActionPreference -ne 'Stop'){throw 'Caller preference changed after success.'}
    $failed=$false;try{Invoke-Adk 'exit /b 7' 6>$null}catch{$failed=$_.Exception.Message -match 'Failed \(7\)'}
    if(-not $failed){throw 'Native failure exit was accepted.'}
    if($ErrorActionPreference -ne 'Stop'){throw 'Caller preference changed after failure.'}
    $after=@(Get-ChildItem -LiteralPath $env:TEMP -Filter 'pnwcpe-*.cmd' | ForEach-Object FullName)
    if(@($after | Where-Object {$_ -notin $before}).Count){throw 'Command file cleanup failed.'}
    Write-Host '5 native command fixture checks passed; no ADK executable run.'
} finally {
    $resolved=[IO.Path]::GetFullPath($root)
    if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($parent).TrimEnd('\') -or [IO.Path]::GetFileName($resolved) -notlike 'pnwc-adk-command-*'){throw 'Unsafe cleanup.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
exit 0
