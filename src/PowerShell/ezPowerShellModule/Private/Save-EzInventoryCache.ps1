function Save-EzInventoryCache {
    <#
    .SYNOPSIS
        Rewrites a cache file with exactly the given entries (compaction).
    .DESCRIPTION
        Writes to a temporary file next to the cache and then replaces the cache in
        one move, so an interruption never leaves a half-written cache behind.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Entry
    )

    $tempPath = "$Path.tmp"
    $writer = Open-EzInventoryCacheWriter -Path $tempPath -Reset
    try {
        foreach ($item in $Entry) {
            $line = ConvertTo-EzInventoryCacheLine -Entry $item
            if ($null -ne $line) { $writer.WriteLine($line) }
        }
    }
    finally {
        $writer.Dispose()
    }
    [System.IO.File]::Move($tempPath, $Path, $true)
}
