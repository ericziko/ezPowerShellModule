function Get-EzPlatformInfo {
    <#
    .SYNOPSIS
        Gets information about the current operating system and PowerShell runtime.
    .DESCRIPTION
        Returns a single object describing the OS platform, OS description, OS and
        process architecture, and the PowerShell version and edition. Works on
        Windows, macOS and Linux.
    .EXAMPLE
        Get-EzPlatformInfo

        Returns platform details for the current session.
    .EXAMPLE
        (Get-EzPlatformInfo).Platform -eq 'Windows'

        Tests whether the current session is running on Windows.
    .OUTPUTS
        EzPlatformInfo (PSCustomObject)
    #>
    [CmdletBinding()]
    [OutputType('EzPlatformInfo')]
    param()

    $runtime = [System.Runtime.InteropServices.RuntimeInformation]

    [PSCustomObject]@{
        PSTypeName          = 'EzPlatformInfo'
        Platform            = Get-EzOSPlatform
        OSDescription       = $runtime::OSDescription.Trim()
        OSArchitecture      = $runtime::OSArchitecture.ToString()
        ProcessArchitecture = $runtime::ProcessArchitecture.ToString()
        PSVersion           = $PSVersionTable.PSVersion
        PSEdition           = $PSVersionTable.PSEdition
    }
}
