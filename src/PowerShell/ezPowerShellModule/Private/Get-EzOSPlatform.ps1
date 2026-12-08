function Get-EzOSPlatform {
    <#
    .SYNOPSIS
        Returns the current OS platform as 'Windows', 'Linux' or 'macOS'.
    .DESCRIPTION
        Thin wrapper over the $IsWindows / $IsLinux / $IsMacOS automatic variables.
        Those variables are read-only, so functions call this helper instead and
        tests mock it to exercise every platform branch on any host.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ($IsWindows) { return 'Windows' }
    if ($IsMacOS) { return 'macOS' }
    if ($IsLinux) { return 'Linux' }
    return 'Unknown'
}
