param([string]$Root)
foreach ($p in 'src', 'tests', 'build.ps1') {
    Invoke-ScriptAnalyzer -Path (Join-Path $Root $p) -Recurse -Settings (Join-Path $Root 'PSScriptAnalyzerSettings.psd1') |
        ForEach-Object { '{0}:{1} {2} | {3}' -f $_.ScriptName, $_.Line, $_.RuleName, $_.Extent.Text.Split("`n")[0] }
}
