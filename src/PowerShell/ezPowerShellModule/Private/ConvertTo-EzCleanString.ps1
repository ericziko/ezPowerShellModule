function ConvertTo-EzCleanString {
    <#
    .SYNOPSIS
        Trims a string, collapses control characters (including tabs and newlines) to
        spaces, and maps null/empty/whitespace to $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    return ($Value -replace '[\x00-\x1F]+', ' ').Trim()
}
