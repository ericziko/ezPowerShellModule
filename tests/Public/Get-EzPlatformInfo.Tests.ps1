#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $manifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'src', 'PowerShell', 'ezPowerShellModule', 'ezPowerShellModule.psd1'
    Import-Module $manifestPath -Force
}

AfterAll {
    Remove-Module ezPowerShellModule -ErrorAction SilentlyContinue
}

Describe 'Get-EzPlatformInfo' {
    Context 'on the current host' {
        BeforeAll {
            $info = Get-EzPlatformInfo
        }

        It 'returns exactly one EzPlatformInfo object' {
            @($info).Count | Should -Be 1
            $info.PSTypeNames | Should -Contain 'EzPlatformInfo'
        }

        It 'reports the platform matching the automatic variables' {
            $expected = if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }
            $info.Platform | Should -Be $expected
        }

        It 'reports the running PowerShell version and Core edition' {
            $info.PSVersion | Should -Be $PSVersionTable.PSVersion
            $info.PSEdition | Should -Be 'Core'
        }

        It 'populates OS description and architectures' {
            $info.OSDescription | Should -Not -BeNullOrEmpty
            $info.OSArchitecture | Should -BeIn ([enum]::GetNames([System.Runtime.InteropServices.Architecture]))
            $info.ProcessArchitecture | Should -BeIn ([enum]::GetNames([System.Runtime.InteropServices.Architecture]))
        }
    }

    Context 'platform detection' {
        It 'reports <Platform> when the OS helper says so' -ForEach @(
            @{ Platform = 'Windows' }
            @{ Platform = 'Linux' }
            @{ Platform = 'macOS' }
        ) {
            Mock -ModuleName ezPowerShellModule Get-EzOSPlatform { $Platform }

            (Get-EzPlatformInfo).Platform | Should -Be $Platform
            Should -Invoke -ModuleName ezPowerShellModule Get-EzOSPlatform -Times 1 -Exactly
        }
    }
}
