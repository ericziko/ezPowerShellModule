Set-StrictMode -Version Latest

# Module-wide constants.
# First line of a Get-EzExecutableInventory cache file. Bump the version when the
# column layout changes; files with any other first line are discarded and rebuilt.
$script:EzInventoryCacheHeader = '#ezPowerShellModule ExecutableInventory cache v1'
$script:EzInventoryCacheColumns = '#FullPath	Length	LastWriteTimeUtcTicks	SHA256	FileId	LinkCount	FileVersion	ProductName	CompanyName'

# Dot-source private helpers first, then public functions. One function per file,
# file name matches the function name.
$private = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)
$public = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -File -ErrorAction SilentlyContinue)

foreach ($file in @($private + $public)) {
    try {
        . $file.FullName
    }
    catch {
        throw "Failed to import '$($file.FullName)': $_"
    }
}

Export-ModuleMember -Function $public.BaseName
