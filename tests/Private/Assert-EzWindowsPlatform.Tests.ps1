#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $manifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'src', 'PowerShell', 'ezPowerShellModule', 'ezPowerShellModule.psd1'
    Import-Module $manifestPath -Force
}

AfterAll {
    Remove-Module ezPowerShellModule -ErrorAction SilentlyContinue
}

Describe 'Assert-EzWindowsPlatform' {
    It 'does nothing on Windows' {
        Mock -ModuleName ezPowerShellModule Get-EzOSPlatform { 'Windows' }

        InModuleScope ezPowerShellModule {
            { Assert-EzWindowsPlatform -CommandName 'Test-Thing' } | Should -Not -Throw
        }
    }

    It 'throws PlatformNotSupportedException on <Platform>' -ForEach @(
        @{ Platform = 'Linux' }
        @{ Platform = 'macOS' }
    ) {
        Mock -ModuleName ezPowerShellModule Get-EzOSPlatform { $Platform }

        InModuleScope ezPowerShellModule -Parameters @{ Platform = $Platform } {
            $err = { Assert-EzWindowsPlatform -CommandName 'Test-Thing' } |
                Should -Throw -ExceptionType ([System.PlatformNotSupportedException]) -PassThru
            $err.FullyQualifiedErrorId | Should -BeLike 'EzWindowsOnly*'
            $err.Exception.Message | Should -BeLike "*Test-Thing*only supported on Windows*$Platform*"
        }
    }
}

Describe 'Get-EzOSPlatform' {
    It 'returns the platform matching the automatic variables' {
        $expected = if ($IsWindows) { 'Windows' } elseif ($IsMacOS) { 'macOS' } else { 'Linux' }

        InModuleScope ezPowerShellModule { Get-EzOSPlatform } | Should -Be $expected
    }
}
