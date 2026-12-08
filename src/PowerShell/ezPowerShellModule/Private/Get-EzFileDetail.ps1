function Get-EzFileDetail {
    <#
    .SYNOPSIS
        Hashes a file with SHA-256 and reads its physical identity and version resource.
    .DESCRIPTION
        Opens the file once, sharing read/write/delete so files in use by other
        processes can still be read. I/O and access errors propagate to the caller.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    $stream = [System.IO.File]::Open(
        $Path,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete)
    try {
        $sha256 = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($stream))
        $identity = Get-EzFileIdentity -Stream $stream
    }
    finally {
        $stream.Dispose()
    }

    $fileVersion = $null
    $productName = $null
    $companyName = $null
    try {
        $version = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $fileVersion = ConvertTo-EzCleanString -Value $version.FileVersion
        $productName = ConvertTo-EzCleanString -Value $version.ProductName
        $companyName = ConvertTo-EzCleanString -Value $version.CompanyName
    }
    catch {
        Write-Verbose "No version information for '$Path': $($_.Exception.Message)"
    }

    [pscustomobject]@{
        SHA256      = $sha256
        FileId      = $identity.FileId
        LinkCount   = $identity.LinkCount
        FileVersion = $fileVersion
        ProductName = $productName
        CompanyName = $companyName
    }
}
