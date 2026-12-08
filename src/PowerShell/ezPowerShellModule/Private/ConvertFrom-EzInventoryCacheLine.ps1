function ConvertFrom-EzInventoryCacheLine {
    <#
    .SYNOPSIS
        Parses one tab-separated cache line into an entry, or returns $null if malformed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Line
    )

    $fields = $Line.Split("`t")
    if ($fields.Count -ne 9) { return $null }

    $length = 0L
    $ticks = 0L
    $linkCount = 0
    if (-not $fields[0] -or
        -not [long]::TryParse($fields[1], [ref]$length) -or
        -not [long]::TryParse($fields[2], [ref]$ticks) -or
        $fields[3] -notmatch '^[0-9A-F]{64}$' -or
        ($fields[5] -and -not [int]::TryParse($fields[5], [ref]$linkCount))) {
        return $null
    }

    [pscustomobject]@{
        FullPath              = $fields[0]
        Length                = $length
        LastWriteTimeUtcTicks = $ticks
        SHA256                = $fields[3]
        FileId                = if ($fields[4]) { $fields[4] } else { $null }
        LinkCount             = if ($fields[5]) { $linkCount } else { $null }
        FileVersion           = if ($fields[6]) { $fields[6] } else { $null }
        ProductName           = if ($fields[7]) { $fields[7] } else { $null }
        CompanyName           = if ($fields[8]) { $fields[8] } else { $null }
    }
}
