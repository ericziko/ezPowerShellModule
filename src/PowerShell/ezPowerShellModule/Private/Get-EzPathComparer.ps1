function Get-EzPathComparer {
    <#
    .SYNOPSIS
        Returns the string comparer that matches the current platform's path casing rules.
    .DESCRIPTION
        Windows and macOS file systems are case-insensitive by default; Linux is case-sensitive.
    #>
    [CmdletBinding()]
    [OutputType([System.StringComparer])]
    param()

    if ((Get-EzOSPlatform) -eq 'Linux') {
        return [System.StringComparer]::Ordinal
    }
    return [System.StringComparer]::OrdinalIgnoreCase
}
