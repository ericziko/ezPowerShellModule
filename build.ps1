#Requires -Version 7.0
<#
.SYNOPSIS
    Lint and test the ezPowerShellModule.
.DESCRIPTION
    Analyze : run PSScriptAnalyzer over src/ and tests/; any finding fails the build.
    Test    : run Pester; writes NUnit results and JaCoCo coverage to ./out.
    All     : Analyze then Test (default).
.PARAMETER Task
    Which task to run: Analyze, Test or All.
.PARAMETER Bootstrap
    Install the required versions of Pester and PSScriptAnalyzer for the current user first.
.EXAMPLE
    ./build.ps1
.EXAMPLE
    ./build.ps1 -Task Test
#>
[CmdletBinding()]
param(
    [ValidateSet('Analyze', 'Test', 'All')]
    [string]$Task = 'All',

    [switch]$Bootstrap
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$requirements = @{
    Pester           = '5.5.0'
    PSScriptAnalyzer = '1.21.0'
}

$InformationPreference = 'Continue'

$moduleRoot = Join-Path -Path $PSScriptRoot -ChildPath 'src' -AdditionalChildPath 'PowerShell', 'ezPowerShellModule'
$testsRoot = Join-Path $PSScriptRoot 'tests'
$outRoot = Join-Path $PSScriptRoot 'out'

if ($Bootstrap) {
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    foreach ($name in $requirements.Keys) {
        if (-not (Get-Module -ListAvailable $name | Where-Object Version -GE $requirements[$name])) {
            Install-Module $name -MinimumVersion $requirements[$name] -Scope CurrentUser -Force -SkipPublisherCheck
        }
    }
}

foreach ($name in $requirements.Keys) {
    Import-Module $name -MinimumVersion $requirements[$name] -ErrorAction Stop
}

function Invoke-Analyze {
    $settings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
    $results = @(
        Invoke-ScriptAnalyzer -Path $moduleRoot -Recurse -Settings $settings
        Invoke-ScriptAnalyzer -Path $PSCommandPath -Settings $settings
        # Pester's BeforeAll/It scoping defeats this rule's analysis: variables set in
        # BeforeAll and used in It are reported as unused. Exclude it for tests only.
        Invoke-ScriptAnalyzer -Path $testsRoot -Recurse -Settings $settings |
            Where-Object RuleName -NE 'PSUseDeclaredVarsMoreThanAssignments'
    )
    if ($results.Count -gt 0) {
        $results |
            Format-Table -AutoSize -Property RuleName, Severity, ScriptName, Line, Message |
            Out-String -Width 200 |
            Write-Information
        throw "PSScriptAnalyzer reported $($results.Count) finding(s)."
    }
    Write-Information 'PSScriptAnalyzer: no findings.'
}

function Invoke-Test {
    $null = New-Item -ItemType Directory -Path $outRoot -Force

    $config = New-PesterConfiguration
    $config.Run.Path = $testsRoot
    $config.Run.Exit = $false
    $config.Run.PassThru = $true
    $config.Output.Verbosity = 'Detailed'
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputFormat = 'NUnitXml'
    $config.TestResult.OutputPath = Join-Path $outRoot 'testResults.xml'
    $config.CodeCoverage.Enabled = $true
    $config.CodeCoverage.Path = @(
        (Join-Path $moduleRoot 'Public'),
        (Join-Path $moduleRoot 'Private')
    )
    $config.CodeCoverage.OutputFormat = 'JaCoCo'
    $config.CodeCoverage.OutputPath = Join-Path $outRoot 'coverage.xml'

    $result = Invoke-Pester -Configuration $config
    if ($result.FailedCount -gt 0 -or $result.Result -ne 'Passed') {
        throw "Pester: $($result.FailedCount) test(s) failed."
    }
}

switch ($Task) {
    'Analyze' { Invoke-Analyze }
    'Test' { Invoke-Test }
    'All' { Invoke-Analyze; Invoke-Test }
}
