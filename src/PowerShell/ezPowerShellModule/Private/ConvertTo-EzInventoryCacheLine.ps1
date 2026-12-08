function ConvertTo-EzInventoryCacheLine {
    <#
    .SYNOPSIS
        Formats a cache entry as one tab-separated line, or returns $null if the
        path contains a tab or newline (legal on Linux) and so cannot be cached.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Entry
    )

    if ($Entry.FullPath -match '[\t\r\n]') { return $null }

    # Version strings are cleaned of control characters when read, so they are tab-safe.
    @(
        $Entry.FullPath
        $Entry.Length
        $Entry.LastWriteTimeUtcTicks
        $Entry.SHA256
        $Entry.FileId
        $Entry.LinkCount
        $Entry.FileVersion
        $Entry.ProductName
        $Entry.CompanyName
    ) -join "`t"
}
