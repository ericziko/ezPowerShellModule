function Get-EzExecutableInventory {
    <#
    .SYNOPSIS
        Inventories every executable under a path, with SHA-256 hashes and duplicate sets.
    .DESCRIPTION
        Walks one or more folder trees (default: the system drive, C:\ on Windows),
        hashes every matching file with SHA-256, and returns one row per file with
        its full path, name and hash, plus size, timestamps, version information,
        hard-link identity and duplicate-set membership.

        Designed for machines where you are not an administrator:
          * Folders you cannot read are skipped and counted; a single warning at the
            end reports how many (use -Verbose to list them).
          * Hidden and system files are included. Reparse points (junctions,
            symlinks, OneDrive online-only placeholders, app execution aliases) are
            skipped, which avoids loops and never triggers cloud downloads.
          * The Windows directory is excluded unless -IncludeWindows is given.

        Restartable: each hash is appended to a cache file as soon as it is
        computed. If a run is interrupted (Ctrl+C, reboot, crash), run the same
        command again; every file whose path, size and last-write time are
        unchanged is taken from the cache, so only the remaining files are read.
        The same cache makes repeat inventories fast. After a completed run the
        cache is compacted. Use -NoCache to neither read nor write it.

        Progress is shown in two phases: scanning folders (count and current
        folder), then hashing (percent by bytes, ETA, current file).

        Duplicates: rows with the same SHA-256 share a DuplicateSet number. Sets
        are numbered by disk space used by redundant copies (hard links not
        counted), largest first. Rows whose
        IsHardLink is $true share their FileId with another row in the set: they
        are the same bytes on disk under two names, so deleting one frees nothing.

    .PARAMETER Path
        One or more folders to scan. Defaults to the system drive root on Windows
        (for example C:\) and to your home folder on Linux and macOS.
    .PARAMETER Extension
        File extensions to include. Defaults to .exe. The leading dot is optional.
    .PARAMETER ExcludePath
        Folders to skip entirely, including everything beneath them.
    .PARAMETER IncludeWindows
        Also scan the Windows directory (for example C:\Windows), which is excluded
        by default. It roughly doubles scan time and contains many hard links.
    .PARAMETER CachePath
        Hash cache file. Defaults to
        %LOCALAPPDATA%\ezPowerShellModule\ExecutableInventoryCache.tsv
        (~/.local/share/ezPowerShellModule/... on Linux and macOS).
    .PARAMETER NoCache
        Do not read or write the cache; hash every file.

    .EXAMPLE
        Get-EzExecutableInventory | Format-Table FullPath, FileName, SHA256 -AutoSize

        Inventories every .exe on the system drive outside C:\Windows and shows the
        path, name and hash columns.
    .EXAMPLE
        $inventory = Get-EzExecutableInventory -Verbose
        $inventory | Export-Csv "$HOME\Desktop\exe-inventory.csv" -NoTypeInformation

        Saves the full inventory to a CSV file for Excel. If the scan is interrupted,
        rerun the first line and it resumes from the cache.
    .EXAMPLE
        Get-EzExecutableInventory |
            Where-Object DuplicateSet |
            Sort-Object DuplicateSet, FullPath |
            Format-Table DuplicateSet, CopiesInSet, IsHardLink, SizeBytes, FullPath

        Shows only duplicated executables, grouped by set, largest waste first.
    .EXAMPLE
        Get-EzExecutableInventory -Path D:\Tools, "$env:LOCALAPPDATA\Programs" -Extension .exe, .dll

        Scans two folders for both .exe and .dll files.
    .OUTPUTS
        EzExecutableInventoryItem (PSCustomObject), one per file, sorted by FullPath.
    #>
    [CmdletBinding()]
    [OutputType('EzExecutableInventoryItem')]
    param(
        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,

        [ValidateNotNullOrEmpty()]
        [string[]]$Extension = @('.exe'),

        [string[]]$ExcludePath = @(),

        [switch]$IncludeWindows,

        [ValidateNotNullOrEmpty()]
        [string]$CachePath,

        [switch]$NoCache
    )

    $activity = 'Executable inventory'
    $isWindowsPlatform = (Get-EzOSPlatform) -eq 'Windows'
    $comparer = Get-EzPathComparer

    # ---- Resolve parameters --------------------------------------------------
    if (-not $PSBoundParameters.ContainsKey('Path')) {
        $Path = if ($isWindowsPlatform) { [System.IO.Path]::GetPathRoot([System.Environment]::SystemDirectory) } else { $HOME }
    }
    $roots = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Path) {
        $full = ConvertTo-EzFullPath -Path $item -Cmdlet $PSCmdlet
        if ([System.IO.Directory]::Exists($full)) {
            $roots.Add($full)
        }
        else {
            Write-Error -Message "Folder not found: $item" -Category ObjectNotFound -TargetObject $item -ErrorId 'EzFolderNotFound'
        }
    }
    if ($roots.Count -eq 0) { return }

    $excludes = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $ExcludePath) {
        if ($item) { $excludes.Add((ConvertTo-EzFullPath -Path $item -Cmdlet $PSCmdlet)) }
    }
    if ($isWindowsPlatform -and -not $IncludeWindows) {
        $windowsDirectory = [System.Environment]::GetFolderPath('Windows')
        if ($windowsDirectory) { $excludes.Add($windowsDirectory.TrimEnd('\')) }
    }

    $extensions = @(
        foreach ($item in $Extension) {
            if ($item.StartsWith('.')) { $item } else { ".$item" }
        }
    )

    if (-not $NoCache) {
        if (-not $PSBoundParameters.ContainsKey('CachePath')) {
            $CachePath = Join-Path -Path ([System.Environment]::GetFolderPath('LocalApplicationData')) -ChildPath 'ezPowerShellModule' -AdditionalChildPath 'ExecutableInventoryCache.tsv'
        }
        $CachePath = ConvertTo-EzFullPath -Path $CachePath -Cmdlet $PSCmdlet
    }

    $writer = $null
    try {
        # ---- Phase 1: find files ---------------------------------------------
        $stats = @{
            Directories             = 0
            InaccessibleDirectories = [System.Collections.Generic.List[string]]::new()
        }
        $seen = [System.Collections.Generic.HashSet[string]]::new($comparer)
        $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
        foreach ($file in (Get-EzExecutableFile -Path $roots -Extension $extensions -ExcludePath $excludes -Stats $stats)) {
            # Overlapping roots (C:\ and C:\Tools) must not produce duplicate rows.
            if ($seen.Add($file.FullName)) { $files.Add($file) }
        }
        $files.Sort([System.Comparison[System.IO.FileInfo]] { param($a, $b) $comparer.Compare($a.FullName, $b.FullName) })
        Write-Verbose ('Found {0:N0} matching files in {1:N0} folders.' -f $files.Count, $stats.Directories)

        # ---- Phase 2: hash, reusing the cache --------------------------------
        $cache = $null
        if (-not $NoCache) {
            $cache = Import-EzInventoryCache -Path $CachePath
            if (-not $cache.IsValid) {
                Write-Warning "Ignoring '$CachePath': it is not a cache file this version understands. It will be replaced."
            }
            if ($cache.SkippedLines) {
                Write-Verbose "Ignored $($cache.SkippedLines) malformed line(s) in '$CachePath'."
            }
            $writer = Open-EzInventoryCacheWriter -Path $CachePath -Reset:(-not $cache.IsValid)
        }

        $details = [System.Collections.Generic.Dictionary[string, pscustomobject]]::new($comparer)
        $errors = [System.Collections.Generic.Dictionary[string, string]]::new($comparer)
        $toHash = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
        $bytesToHash = 0L
        foreach ($file in $files) {
            $cached = $null
            if ($cache -and $cache.Entries.TryGetValue($file.FullName, [ref]$cached) -and
                $cached.Length -eq $file.Length -and
                $cached.LastWriteTimeUtcTicks -eq $file.LastWriteTimeUtc.Ticks) {
                $details[$file.FullName] = $cached
            }
            else {
                $toHash.Add($file)
                $bytesToHash += $file.Length
            }
        }
        Write-Verbose ('{0:N0} files reused from cache; {1:N0} files ({2:N1} MB) to hash.' -f $details.Count, $toHash.Count, ($bytesToHash / 1MB))

        $hashTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $nextProgressMs = 0
        $bytesHashed = 0L
        for ($i = 0; $i -lt $toHash.Count; $i++) {
            $file = $toHash[$i]

            if ($hashTimer.ElapsedMilliseconds -ge $nextProgressMs) {
                $nextProgressMs = $hashTimer.ElapsedMilliseconds + 250
                $percent = if ($bytesToHash -gt 0) { [int](100 * $bytesHashed / $bytesToHash) } else { 0 }
                $progress = @{
                    Id               = 1
                    Activity         = "${activity}: hashing"
                    Status           = '{0:N0} of {1:N0} files, {2:N0} of {3:N0} MB ({4:N0} reused from cache)' -f
                    $i, $toHash.Count, ($bytesHashed / 1MB), ($bytesToHash / 1MB), $details.Count
                    PercentComplete  = [Math]::Min($percent, 100)
                    CurrentOperation = $file.FullName
                }
                if ($bytesHashed -gt 0 -and $hashTimer.Elapsed.TotalSeconds -ge 2) {
                    $bytesPerSecond = $bytesHashed / $hashTimer.Elapsed.TotalSeconds
                    $progress.SecondsRemaining = [int](($bytesToHash - $bytesHashed) / $bytesPerSecond)
                }
                Write-Progress @progress
            }

            try {
                $detail = Get-EzFileDetail -Path $file.FullName
                $entry = [pscustomobject]@{
                    FullPath              = $file.FullName
                    Length                = $file.Length
                    LastWriteTimeUtcTicks = $file.LastWriteTimeUtc.Ticks
                    SHA256                = $detail.SHA256
                    FileId                = $detail.FileId
                    LinkCount             = $detail.LinkCount
                    FileVersion           = $detail.FileVersion
                    ProductName           = $detail.ProductName
                    CompanyName           = $detail.CompanyName
                }
                $details[$file.FullName] = $entry
                if ($writer) {
                    $line = ConvertTo-EzInventoryCacheLine -Entry $entry
                    if ($null -ne $line) { $writer.WriteLine($line) }
                }
            }
            catch [System.UnauthorizedAccessException], [System.IO.IOException], [System.Security.SecurityException] {
                # Locked, access denied, or deleted since the scan. Reported in the
                # row's Error column and retried on the next run (not cached).
                $errors[$file.FullName] = $_.Exception.Message
            }
            $bytesHashed += $file.Length
        }
        Write-Progress -Id 1 -Activity "${activity}: hashing" -Completed

        # ---- Phase 3: compact the cache --------------------------------------
        if ($writer) {
            $writer.Dispose()
            $writer = $null
            # Keep this run's entries plus entries outside the scanned roots; drop
            # entries for files under the roots that no longer exist.
            $rootPrefixes = @(foreach ($root in $roots) { $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar })
            $comparison = if ([object]::ReferenceEquals($comparer, [System.StringComparer]::Ordinal)) { [System.StringComparison]::Ordinal } else { [System.StringComparison]::OrdinalIgnoreCase }
            $keep = [System.Collections.Generic.List[object]]::new()
            foreach ($old in $cache.Entries.Values) {
                if ($details.ContainsKey($old.FullPath)) { continue }
                $underRoot = $false
                foreach ($prefix in $rootPrefixes) {
                    if ($old.FullPath.StartsWith($prefix, $comparison)) { $underRoot = $true; break }
                }
                if (-not $underRoot) { $keep.Add($old) }
            }
            foreach ($entry in $details.Values) { $keep.Add($entry) }
            Save-EzInventoryCache -Path $CachePath -Entry $keep.ToArray()
        }

        # ---- Phase 4: duplicate sets and output ------------------------------
        $bySha = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[pscustomobject]]]::new()
        foreach ($entry in $details.Values) {
            $group = $null
            if (-not $bySha.TryGetValue($entry.SHA256, [ref]$group)) {
                $group = [System.Collections.Generic.List[pscustomobject]]::new()
                $bySha[$entry.SHA256] = $group
            }
            $group.Add($entry)
        }

        # Number duplicate sets by bytes used by redundant copies, largest first
        # (ties broken by hash so numbering is stable across runs). Hard links share
        # bytes on disk, so each physical file (FileId) counts once.
        $sets = [System.Collections.Generic.List[object]]::new()
        foreach ($group in $bySha.Values) {
            if ($group.Count -lt 2) { continue }
            $physical = [System.Collections.Generic.HashSet[string]]::new()
            foreach ($member in $group) {
                $null = $physical.Add($(if ($member.FileId) { $member.FileId } else { "path:$($member.FullPath)" }))
            }
            $sets.Add([pscustomobject]@{
                    SHA256      = $group[0].SHA256
                    WastedBytes = $group[0].Length * ($physical.Count - 1)
                })
        }
        $sets.Sort([System.Comparison[object]] {
                param($x, $y)
                $byWaste = $y.WastedBytes.CompareTo($x.WastedBytes)
                if ($byWaste -ne 0) { return $byWaste }
                return [string]::CompareOrdinal($x.SHA256, $y.SHA256)
            })
        $setNumber = @{}
        $wastedBytes = 0L
        for ($i = 0; $i -lt $sets.Count; $i++) {
            $setNumber[$sets[$i].SHA256] = $i + 1
            $wastedBytes += $sets[$i].WastedBytes
        }

        foreach ($file in $files) {
            $entry = $null
            $null = $details.TryGetValue($file.FullName, [ref]$entry)
            $duplicateSet = $null
            $copies = 1
            $isHardLink = $false
            if ($entry -and $setNumber.ContainsKey($entry.SHA256)) {
                $set = $bySha[$entry.SHA256]
                $duplicateSet = $setNumber[$entry.SHA256]
                $copies = $set.Count
                if ($entry.FileId) {
                    foreach ($other in $set) {
                        if (-not [object]::ReferenceEquals($other, $entry) -and $other.FileId -eq $entry.FileId) { $isHardLink = $true; break }
                    }
                }
            }

            [pscustomobject]@{
                PSTypeName    = 'EzExecutableInventoryItem'
                FullPath      = $file.FullName
                FileName      = $file.Name
                SHA256        = if ($entry) { $entry.SHA256 } else { $null }
                SizeBytes     = $file.Length
                LastWriteTime = $file.LastWriteTime
                FileVersion   = if ($entry) { $entry.FileVersion } else { $null }
                ProductName   = if ($entry) { $entry.ProductName } else { $null }
                CompanyName   = if ($entry) { $entry.CompanyName } else { $null }
                DuplicateSet  = $duplicateSet
                CopiesInSet   = $copies
                IsHardLink    = $isHardLink
                FileId        = if ($entry) { $entry.FileId } else { $null }
                LinkCount     = if ($entry) { $entry.LinkCount } else { $null }
                Error         = if ($errors.ContainsKey($file.FullName)) { $errors[$file.FullName] } else { $null }
            }
        }

        Write-Verbose ('{0:N0} files: {1:N0} hashed this run, {2:N0} from cache, {3:N0} unreadable. {4:N0} duplicate sets; redundant copies use {5:N1} MB (hard links not counted).' -f
            $files.Count, ($toHash.Count - $errors.Count), ($details.Count - ($toHash.Count - $errors.Count)), $errors.Count, $sets.Count, ($wastedBytes / 1MB))
        if ($errors.Count -gt 0) {
            Write-Warning "$($errors.Count) file(s) could not be read; see the Error column."
        }
        if ($stats.InaccessibleDirectories.Count -gt 0) {
            Write-Warning "$($stats.InaccessibleDirectories.Count) folder(s) could not be read and were skipped (access denied). Use -Verbose to list them."
        }
    }
    finally {
        if ($writer) { $writer.Dispose() }
        Write-Progress -Id 1 -Activity "${activity}: hashing" -Completed
    }
}
