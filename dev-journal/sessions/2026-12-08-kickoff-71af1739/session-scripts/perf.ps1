param([string]$Repo, [string]$Cache)
Import-Module (Join-Path $Repo 'src/PowerShell/ezPowerShellModule/ezPowerShellModule.psd1') -Force
$ProgressPreference = 'SilentlyContinue'
foreach ($run in 'cold', 'cached') {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $rows = @(Get-EzExecutableInventory -Path /usr/lib -Extension .so -CachePath $Cache -WarningAction SilentlyContinue)
    $dupSets = @($rows | Where-Object DuplicateSet | Select-Object -ExpandProperty DuplicateSet -Unique).Count
    '{0}: {1:N0} files, {2:N0} MB, {3} duplicate sets, {4:N1}s' -f $run, $rows.Count, (($rows | Measure-Object SizeBytes -Sum).Sum / 1MB), $dupSets, $sw.Elapsed.TotalSeconds
}
