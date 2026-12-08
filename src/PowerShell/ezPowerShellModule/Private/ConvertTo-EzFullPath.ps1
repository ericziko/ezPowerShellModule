function ConvertTo-EzFullPath {
    <#
    .SYNOPSIS
        Resolves a possibly relative, possibly non-existent path against the caller's
        PowerShell location and removes any trailing separator (except on a root).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]$Cmdlet
    )

    # Resolve against the caller's PowerShell location, which can differ from the
    # process working directory that [IO.Path]::GetFullPath alone would use.
    $full = [System.IO.Path]::GetFullPath($Cmdlet.GetUnresolvedProviderPathFromPSPath($Path))
    $root = [System.IO.Path]::GetPathRoot($full)
    if ($full.Length -gt $root.Length) {
        $full = $full.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    }
    $full
}
