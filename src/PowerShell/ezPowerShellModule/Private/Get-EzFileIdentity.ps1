function Get-EzFileIdentity {
    <#
    .SYNOPSIS
        Returns the physical identity (volume + file index) and hard-link count of an open file.
    .DESCRIPTION
        Two paths with the same FileId are hard links to the same bytes on disk.
        Windows: GetFileInformationByHandle (volume serial number + NTFS file index).
        Linux/macOS: PowerShell's UnixStat (device id + inode).
        Returns $null properties when the identity cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [System.IO.FileStream]$Stream
    )

    $fileId = $null
    $linkCount = $null

    if ((Get-EzOSPlatform) -eq 'Windows') {
        if (-not ('EzPowerShellModule.NativeMethods' -as [type])) {
            Add-Type -Namespace EzPowerShellModule -Name NativeMethods -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
public struct BY_HANDLE_FILE_INFORMATION {
    public uint FileAttributes;
    public System.Runtime.InteropServices.ComTypes.FILETIME CreationTime;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastAccessTime;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWriteTime;
    public uint VolumeSerialNumber;
    public uint FileSizeHigh;
    public uint FileSizeLow;
    public uint NumberOfLinks;
    public uint FileIndexHigh;
    public uint FileIndexLow;
}

[DllImport("kernel32.dll", SetLastError = true)]
[return: MarshalAs(UnmanagedType.Bool)]
public static extern bool GetFileInformationByHandle(
    Microsoft.Win32.SafeHandles.SafeFileHandle hFile,
    out BY_HANDLE_FILE_INFORMATION lpFileInformation);
'@
        }
        $info = [EzPowerShellModule.NativeMethods+BY_HANDLE_FILE_INFORMATION]::new()
        if ([EzPowerShellModule.NativeMethods]::GetFileInformationByHandle($Stream.SafeFileHandle, [ref]$info)) {
            $fileId = '{0:X8}-{1:X8}{2:X8}' -f $info.VolumeSerialNumber, $info.FileIndexHigh, $info.FileIndexLow
            $linkCount = [int]$info.NumberOfLinks
        }
    }
    else {
        # UnixStat is a note property the FileSystem provider attaches on Unix, so it
        # is only present on items from Get-Item, not on raw .NET FileInfo objects.
        $item = Get-Item -LiteralPath $Stream.Name -Force -ErrorAction SilentlyContinue
        $stat = if ($item) { $item.PSObject.Properties['UnixStat'] } else { $null }
        if ($stat -and $stat.Value) {
            $fileId = '{0}-{1}' -f $stat.Value.DeviceId, $stat.Value.Inode
            $linkCount = [int]$stat.Value.HardlinkCount
        }
    }

    [pscustomobject]@{
        FileId    = $fileId
        LinkCount = $linkCount
    }
}
