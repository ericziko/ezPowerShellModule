param([string]$Repo, [string]$Work)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'src/PowerShell/ezPowerShellModule/ezPowerShellModule.psd1') -Force
$root = Join-Path $Work 'tree'
$null = New-Item -ItemType Directory -Force (Join-Path $root 'a'), (Join-Path $root 'b'), (Join-Path $root 'c')
Set-Content (Join-Path $root 'a/tool.exe') 'same'
Set-Content (Join-Path $root 'b/copy.exe') 'same'
Set-Content (Join-Path $root 'c/unique.exe') 'uniq'
if (-not (Test-Path (Join-Path $root 'c/link.exe'))) {
    $null = New-Item -ItemType HardLink -Path (Join-Path $root 'c/link.exe') -Target (Join-Path $root 'a/tool.exe')
}
$cache = Join-Path $Work 'cache.tsv'
Get-EzExecutableInventory -Path $root -CachePath $cache -Verbose | Format-Table FullPath, SHA256, DuplicateSet, CopiesInSet, IsHardLink, LinkCount, Error -AutoSize | Out-String -Width 250
Get-EzExecutableInventory -Path $root -CachePath $cache -Verbose | Out-Null
Get-Content $cache
