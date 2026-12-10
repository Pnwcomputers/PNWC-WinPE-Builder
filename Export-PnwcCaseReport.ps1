#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CaseDirectory, [string]$ReportName)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'toolkit\PNWC.Toolkit.psm1') -Force
$options = @{ CaseDirectory = $CaseDirectory }
if ($ReportName) { $options.ReportName = $ReportName }
Export-PnwcCaseReport @options
