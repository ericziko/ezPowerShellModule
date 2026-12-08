function Get-EzExecutableFile {
    <#
    .SYNOPSIS
        Walks directory trees and returns FileInfo objects whose extension matches.
    .DESCRIPTION
        Depth-first walk with an explicit stack so excluded directories are pruned
        (never entered) and unreadable directories are recorded rather than ending
        the walk. Hidden and system files are included. Reparse points (junctions,
        symlinks, OneDrive placeholders, app execution aliases) are skipped, which
        prevents cycles and avoids triggering cloud downloads.

        Writes progress as activity id ProgressId and records statistics in the
        caller-supplied Stats hashtable: Directories (int) and
        InaccessibleDirectories (List[string]).
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Path,

        [Parameter(Mandatory)]
        [string[]]$Extension,

        [string[]]$ExcludePath = @(),

        [Parameter(Mandatory)]
        [hashtable]$Stats,

        [int]$ProgressId = 1
    )

    $comparer = Get-EzPathComparer
    $extensionSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$Extension, [System.StringComparer]::OrdinalIgnoreCase)
    $excludeSet = [System.Collections.Generic.HashSet[string]]::new($comparer)
    foreach ($exclude in $ExcludePath) {
        if ($exclude) { $null = $excludeSet.Add($exclude) }
    }

    $options = [System.IO.EnumerationOptions]@{
        RecurseSubdirectories    = $false
        IgnoreInaccessible       = $false
        ReturnSpecialDirectories = $false
        # The default also skips Hidden and System; an inventory must include those.
        AttributesToSkip         = [System.IO.FileAttributes]::ReparsePoint
    }

    $Stats.Directories = 0
    $Stats.InaccessibleDirectories = [System.Collections.Generic.List[string]]::new()

    $found = 0
    $progressTimer = [System.Diagnostics.Stopwatch]::StartNew()
    $nextProgressMs = 0

    $stack = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
    for ($i = $Path.Count - 1; $i -ge 0; $i--) {
        if (-not $excludeSet.Contains($Path[$i])) {
            $stack.Push([System.IO.DirectoryInfo]::new($Path[$i]))
        }
    }

    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        $Stats.Directories++

        if ($progressTimer.ElapsedMilliseconds -ge $nextProgressMs) {
            $nextProgressMs = $progressTimer.ElapsedMilliseconds + 250
            Write-Progress -Id $ProgressId -Activity 'Executable inventory: scanning folders' `
                -Status ('{0:N0} folders scanned, {1:N0} files found' -f $Stats.Directories, $found) `
                -CurrentOperation $directory.FullName
        }

        # Collect this directory's entries before emitting anything, so the catch
        # below only ever sees enumeration errors, never downstream pipeline errors.
        $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
        $subdirectories = [System.Collections.Generic.List[System.IO.DirectoryInfo]]::new()
        try {
            foreach ($entry in $directory.EnumerateFileSystemInfos('*', $options)) {
                if ($entry -is [System.IO.DirectoryInfo]) {
                    if (-not $excludeSet.Contains($entry.FullName)) { $subdirectories.Add($entry) }
                }
                elseif ($extensionSet.Contains($entry.Extension)) {
                    $files.Add($entry)
                }
            }
        }
        catch [System.UnauthorizedAccessException], [System.IO.IOException], [System.Security.SecurityException] {
            $Stats.InaccessibleDirectories.Add($directory.FullName)
            Write-Verbose "Skipped '$($directory.FullName)': $($_.Exception.Message)"
        }

        # Push in reverse so the walk visits subdirectories in enumeration order.
        for ($i = $subdirectories.Count - 1; $i -ge 0; $i--) {
            $stack.Push($subdirectories[$i])
        }

        $found += $files.Count
        foreach ($file in $files) { $file }
    }

    Write-Progress -Id $ProgressId -Activity 'Executable inventory: scanning folders' -Completed
}
