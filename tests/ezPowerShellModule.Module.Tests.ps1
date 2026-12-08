#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeDiscovery {
    $script:moduleRoot = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'src', 'PowerShell', 'ezPowerShellModule'
    $script:publicFunctions = @(Get-ChildItem (Join-Path $moduleRoot 'Public') -Filter '*.ps1' -File).BaseName
}

BeforeAll {
    $moduleRoot = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'src', 'PowerShell', 'ezPowerShellModule'
    $manifestPath = Join-Path $moduleRoot 'ezPowerShellModule.psd1'
    Import-Module $manifestPath -Force
}

AfterAll {
    Remove-Module ezPowerShellModule -ErrorAction SilentlyContinue
}

Describe 'Module manifest' {
    BeforeAll {
        $manifest = Test-ModuleManifest -Path $manifestPath -ErrorAction Stop
    }

    It 'is a valid manifest' {
        $manifest | Should -Not -BeNullOrEmpty
    }

    It 'targets PowerShell 7 (Core edition)' {
        $manifest.PowerShellVersion | Should -BeGreaterOrEqual ([version]'7.0')
        $manifest.CompatiblePSEditions | Should -Be @('Core')
    }

    It 'has a description and author' {
        $manifest.Description | Should -Not -BeNullOrEmpty
        $manifest.Author | Should -Not -BeNullOrEmpty
    }

    It 'lists exactly the functions in Public/ in FunctionsToExport' {
        $publicFiles = @(Get-ChildItem (Join-Path $moduleRoot 'Public') -Filter '*.ps1' -File).BaseName
        @($manifest.ExportedFunctions.Keys | Sort-Object) | Should -Be @($publicFiles | Sort-Object)
    }

    It 'exports no cmdlets, variables or aliases' {
        $manifest.ExportedCmdlets.Count | Should -Be 0
        $manifest.ExportedVariables.Count | Should -Be 0
        $manifest.ExportedAliases.Count | Should -Be 0
    }
}

Describe 'Module exports' {
    It 'does not export private functions' {
        $privateFiles = @(Get-ChildItem (Join-Path $moduleRoot 'Private') -Filter '*.ps1' -File).BaseName
        $exported = (Get-Module ezPowerShellModule).ExportedFunctions.Keys
        foreach ($name in $privateFiles) {
            $exported | Should -Not -Contain $name
        }
    }

    It 'uses the Ez noun prefix for every exported function' {
        foreach ($name in (Get-Module ezPowerShellModule).ExportedFunctions.Keys) {
            $name | Should -Match '^[A-Z][a-z]+-Ez[A-Z]'
        }
    }

    It 'uses only approved verbs' {
        $approved = (Get-Verb).Verb
        foreach ($name in (Get-Module ezPowerShellModule).ExportedFunctions.Keys) {
            $approved | Should -Contain ($name -split '-')[0]
        }
    }
}

Describe 'Help for <_>' -ForEach $publicFunctions {
    BeforeAll {
        $help = Get-Help -Name $_ -Full
        $command = Get-Command -Name $_ -Module ezPowerShellModule
    }

    It 'has a synopsis' {
        $help.Synopsis | Should -Not -BeNullOrEmpty
        $help.Synopsis | Should -Not -Match "^\s*$([regex]::Escape($_))\s*$"
    }

    It 'has a description' {
        ($help.description.Text -join '') | Should -Not -BeNullOrEmpty
    }

    It 'has at least one example' {
        @($help.examples.example).Count | Should -BeGreaterThan 0
    }

    It 'documents every parameter' {
        $common = [System.Management.Automation.PSCmdlet]::CommonParameters +
        [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
        $parameters = $command.Parameters.Keys | Where-Object { $_ -notin $common }
        foreach ($parameter in $parameters) {
            $parameterHelp = $help.parameters.parameter | Where-Object Name -EQ $parameter
            ($parameterHelp.description.Text -join '') | Should -Not -BeNullOrEmpty -Because "parameter -$parameter needs help text"
        }
    }
}
