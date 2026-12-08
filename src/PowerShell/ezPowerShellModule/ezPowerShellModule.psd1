@{
    RootModule           = 'ezPowerShellModule.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = 'e901f0d8-7a9c-459f-b15a-dacf267d4832'
    Author               = 'Eric Ziko'
    Copyright            = '(c) Eric Ziko. All rights reserved.'
    Description          = 'Miscellaneous PowerShell utility functions. Mostly cross-platform (Windows, macOS, Linux); some functions are Windows-only.'
    # 7.4 (.NET 8) is the oldest supported PowerShell 7 release; SHA256.HashData
    # and Convert.ToHexString need .NET 5+.
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')

    # Keep in sync with the files in Public/. A test enforces this.
    FunctionsToExport    = @(
        'Get-EzExecutableInventory'
        'Get-EzPlatformInfo'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags       = @('Utility', 'CrossPlatform', 'Windows', 'Linux', 'MacOS', 'PSEdition_Core')
            ProjectUri = ''
        }
    }
}
