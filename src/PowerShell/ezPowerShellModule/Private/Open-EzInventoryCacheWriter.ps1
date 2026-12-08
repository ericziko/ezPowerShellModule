function Open-EzInventoryCacheWriter {
    <#
    .SYNOPSIS
        Opens a cache file for appending, creating it (with header) when missing,
        empty, or when -Reset is given. The returned StreamWriter auto-flushes so
        every hashed file survives an interrupted run. Caller disposes it.
    #>
    [CmdletBinding()]
    [OutputType([System.IO.StreamWriter])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Reset
    )

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    if ($directory) { $null = [System.IO.Directory]::CreateDirectory($directory) }

    $isNew = $Reset -or -not [System.IO.File]::Exists($Path) -or ([System.IO.FileInfo]::new($Path)).Length -eq 0
    $mode = if ($isNew) { [System.IO.FileMode]::Create } else { [System.IO.FileMode]::Append }

    # FileShare.Read: a second concurrent run fails to open the cache rather than
    # interleaving writes; readers (Import-EzInventoryCache) are still allowed.
    $stream = [System.IO.FileStream]::new($Path, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    $writer = [System.IO.StreamWriter]::new($stream, [System.Text.UTF8Encoding]::new($false))
    $writer.AutoFlush = $true
    if ($isNew) {
        $writer.WriteLine($script:EzInventoryCacheHeader)
        $writer.WriteLine($script:EzInventoryCacheColumns)
    }
    $writer
}
