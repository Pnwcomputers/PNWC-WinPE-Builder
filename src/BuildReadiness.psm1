#Requires -Version 5.1
Set-StrictMode -Version 2
Import-Module (Join-Path $PSScriptRoot 'BuildSafety.psm1')
function Get-PnwcAdkReadiness {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$AdkRoot, [ValidatePattern('^[a-zA-Z]{2,3}-[a-zA-Z]{2,4}$')][string]$Lang = 'en-us')
    $root = Get-SafeLocalPath $AdkRoot
    Assert-NoReparsePath $root
    $paths = @(
        'Deployment Tools\DandISetEnv.bat',
        'Deployment Tools\amd64\DISM\dism.exe',
        'Deployment Tools\amd64\Oscdimg\oscdimg.exe',
        'Windows Preinstallation Environment\copype.cmd',
        'Windows Preinstallation Environment\MakeWinPEMedia.cmd',
        "Windows Preinstallation Environment\amd64\$Lang\winpe.wim",
        'Windows Preinstallation Environment\amd64\Media\Boot\boot.sdi'
    )
    $ocs = @('WinPE-WMI','WinPE-NetFx','WinPE-Scripting','WinPE-PowerShell','WinPE-StorageWMI','WinPE-DismCmdlets')
    foreach ($oc in $ocs) { $paths += "Windows Preinstallation Environment\amd64\WinPE_OCs\$oc.cab" }
    foreach ($relative in $paths) {
        $path = Join-Path $root $relative
        Assert-NoReparsePath $path
        $available = Test-Path -LiteralPath $path -PathType Leaf
        [pscustomobject]@{ Name = $relative; Status = $(if ($available) { 'Present' } else { 'Missing' }); Path = $path }
    }
}
Export-ModuleMember -Function Get-PnwcAdkReadiness
