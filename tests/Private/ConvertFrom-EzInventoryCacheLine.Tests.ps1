#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $manifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'src', 'PowerShell', 'ezPowerShellModule', 'ezPowerShellModule.psd1'
    Import-Module $manifestPath -Force
}

AfterAll {
    Remove-Module ezPowerShellModule -ErrorAction SilentlyContinue
}

Describe 'Inventory cache lines' {
    It 'round-trips a full entry through ConvertTo- and ConvertFrom-EzInventoryCacheLine' {
        InModuleScope ezPowerShellModule {
            $entry = [pscustomobject]@{
                FullPath              = 'C:\Program Files\Tool\tool.exe'
                Length                = 12345L
                LastWriteTimeUtcTicks = 638000000000000000L
                SHA256                = 'A' * 64
                FileId                = '1234ABCD-0000000100000002'
                LinkCount             = 2
                FileVersion           = '1.2.3.4'
                ProductName           = 'Tool'
                CompanyName           = 'Contoso'
            }

            $parsed = ConvertFrom-EzInventoryCacheLine -Line (ConvertTo-EzInventoryCacheLine -Entry $entry)

            foreach ($property in $entry.PSObject.Properties.Name) {
                $parsed.$property | Should -Be $entry.$property -Because $property
            }
        }
    }

    It 'round-trips empty optional fields as $null' {
        InModuleScope ezPowerShellModule {
            $line = "/opt/tool.exe`t5`t1`t$('B' * 64)`t`t`t`t`t"
            $parsed = ConvertFrom-EzInventoryCacheLine -Line $line
            $parsed.FullPath | Should -Be '/opt/tool.exe'
            $parsed.FileId | Should -BeNullOrEmpty
            $parsed.LinkCount | Should -BeNullOrEmpty
            $parsed.CompanyName | Should -BeNullOrEmpty
        }
    }

    It 'rejects a malformed line: <Case>' -ForEach @(
        @{ Case = 'too few fields'; Line = "/opt/tool.exe`t5`t1" }
        @{ Case = 'empty path'; Line = "`t5`t1`t$('B' * 64)`t`t`t`t`t" }
        @{ Case = 'non-numeric length'; Line = "/opt/t.exe`tx`t1`t$('B' * 64)`t`t`t`t`t" }
        @{ Case = 'non-numeric ticks'; Line = "/opt/t.exe`t5`tx`t$('B' * 64)`t`t`t`t`t" }
        @{ Case = 'short hash'; Line = "/opt/t.exe`t5`t1`tABC`t`t`t`t`t" }
        @{ Case = 'non-numeric link count'; Line = "/opt/t.exe`t5`t1`t$('B' * 64)`t`tx`t`t`t" }
    ) {
        InModuleScope ezPowerShellModule -Parameters @{ Line = $Line } {
            ConvertFrom-EzInventoryCacheLine -Line $Line | Should -BeNullOrEmpty
        }
    }

    It 'refuses to write a path containing a tab or newline' {
        InModuleScope ezPowerShellModule {
            $entry = [pscustomobject]@{
                FullPath = "/tmp/odd`tname.exe"; Length = 1L; LastWriteTimeUtcTicks = 1L; SHA256 = 'C' * 64
                FileId = $null; LinkCount = $null; FileVersion = $null; ProductName = $null; CompanyName = $null
            }
            ConvertTo-EzInventoryCacheLine -Entry $entry | Should -BeNullOrEmpty
        }
    }
}

Describe 'ConvertTo-EzCleanString' {
    It 'maps <Case> to <Expected>' -ForEach @(
        @{ Case = 'null'; Value = $null; Expected = $null }
        @{ Case = 'whitespace'; Value = "  `t "; Expected = $null }
        @{ Case = 'padded text'; Value = '  1.0  '; Expected = '1.0' }
        @{ Case = 'embedded tab and newline'; Value = "Contoso`tLtd`r`nInc"; Expected = 'Contoso Ltd Inc' }
    ) {
        InModuleScope ezPowerShellModule -Parameters @{ Value = $Value } {
            ConvertTo-EzCleanString -Value $Value
        } | Should -Be $Expected
    }
}
