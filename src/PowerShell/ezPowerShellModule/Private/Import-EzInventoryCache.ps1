function Import-EzInventoryCache {
    <#
    .SYNOPSIS
        Loads a Get-EzExecutableInventory hash cache file.
    .DESCRIPTION
        The cache is an append-only, tab-separated log written one line per hashed
        file. Later lines for the same path win. Malformed lines (for example a
        line cut short by a crash or power loss) are skipped.

        Returns an object with:
          Entries      Dictionary keyed by full path (platform path casing)
          IsValid      $false when the file exists but is not a cache of this version
          SkippedLines number of malformed lines ignored
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $entries = [System.Collections.Generic.Dictionary[string, pscustomobject]]::new((Get-EzPathComparer))
    $isValid = $true
    $skipped = 0

    if ([System.IO.File]::Exists($Path) -and ([System.IO.FileInfo]::new($Path)).Length -gt 0) {
        $reader = [System.IO.StreamReader]::new($Path, [System.Text.Encoding]::UTF8)
        try {
            if ($reader.ReadLine() -ne $script:EzInventoryCacheHeader) {
                $isValid = $false
            }
            else {
                while ($null -ne ($line = $reader.ReadLine())) {
                    if ($line.Length -eq 0 -or $line[0] -eq '#') { continue }
                    $entry = ConvertFrom-EzInventoryCacheLine -Line $line
                    if ($entry) { $entries[$entry.FullPath] = $entry } else { $skipped++ }
                }
            }
        }
        finally {
            $reader.Dispose()
        }
    }

    [pscustomobject]@{
        Entries      = $entries
        IsValid      = $isValid
        SkippedLines = $skipped
    }
}
