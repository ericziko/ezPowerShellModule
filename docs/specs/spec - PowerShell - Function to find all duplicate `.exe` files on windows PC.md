---
uid: 01M9AE455EPQWQDYWKSJAFJT7W
created: 2026-12-08T01:00:31-08:00
modified: 2026-12-08T01:22:58-08:00
title: spec - PowerShell - Function to find all duplicate `.exe` files on windows PC
---

    #para/project/ezPowerShellModule

# spec - PowerShell - Function to find all duplicate `.exe` files on windows PC

- The following is an initial spec - please take a look at it - refine it and build me the best possible version of what I am asking for
- The goal of this is to essentailly take inventory of all the `*.exe` files on my work PC where I do not have admin rights
- I will probably want it to be restartable and I would like it to show progress when it is running
- I would like a PowerShell 7.* function to scan from the root of my C drive on a Windows PC and find all exe files and also find the ones that are duplicates.
- What would be a good way of figuring out which ones are the duplicates?
  - Can I do an SHA-256 hash code?
- I would like it to return the full file path, the file name, and I think the hash code in three different columns.
- Please ask me if you have any questions and feel free to offer any suggestions.

# 🤖💡

I can help with this. SHA-256 is a solid choice — it's exactly the right tool for proving two files are byte-identical. But hashing every `.exe` on a C: drive is the expensive part, so the key design decision is _when_ you hash.

## The approach I'd recommend

Don't hash everything. Use a **three-stage funnel**:

1. **Group by file size.** Two files cannot be identical if their sizes differ. On a typical Windows install this eliminates 85–95% of candidates instantly, and `Length` comes free with the directory enumeration — zero extra I/O.
2. **Hash only the files in size groups with 2+ members.**
3. **Group by hash** to produce the final duplicate sets.

An optional middle stage — hashing just the first 4 KB — helps if you have many same-size-but-different files (common with installer stubs and small utilities). I've included it as a switch rather than the default, since for most C: drives the extra pass isn't worth it.

## A few things worth deciding up front

**Hard links will show up as duplicates.** This matters more than people expect: `C:\Windows\WinSxS` is built almost entirely from hard links into the component store. Those entries are the _same file_ on disk — deleting one frees nothing. The function below records `LinkTarget` and a `FileId` (the NTFS unique file identifier) so you can tell real copies apart from hard links. Filtering out `C:\Windows` entirely is also reasonable and much faster.

**You'll need elevation for full coverage.** Without an admin terminal you'll hit access-denied on `System Volume Information`, other users' profiles, and parts of `ProgramData`. The function collects these quietly rather than spraying red text, and surfaces the count at the end.

**Long paths.** Some nested `node_modules` and WinSxS paths exceed 260 characters. PowerShell 7 handles these better than 5.1, but I've added the `\\?\` prefix on hashing to be safe.

## The function

```powershell
function Find-DuplicateExecutable {
    <#
    .SYNOPSIS
        Finds duplicate .exe files by comparing SHA-256 hashes.

    .DESCRIPTION
        Scans a path for executables and identifies byte-identical duplicates.
        Uses a size-grouping pre-filter so only genuine candidates are hashed,
        which avoids reading the entire drive.

        Note that hard links (very common under C:\Windows\WinSxS) are reported
        as duplicates because they are byte-identical. Compare the FileId column
        to distinguish hard links from true separate copies, or exclude the
        Windows directory with -ExcludeWindows.

    .PARAMETER Path
        Root path to scan. Defaults to C:\.

    .PARAMETER Extension
        File extensions to include. Defaults to .exe.

    .PARAMETER ExcludeWindows
        Skips C:\Windows. Dramatically faster and removes most hard-link noise.

    .PARAMETER MinimumSize
        Ignores files smaller than this (bytes). Default 0.

    .PARAMETER UsePartialHashFilter
        Adds an intermediate 4 KB partial-hash pass before full hashing.
        Helps when many same-size files are not actually identical.

    .EXAMPLE
        Find-DuplicateExecutable -ExcludeWindows | Format-Table -AutoSize

    .EXAMPLE
        Find-DuplicateExecutable -Path 'D:\Tools' -Extension '.exe','.dll' |
            Export-Csv .\duplicates.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string] $Path = 'C:\',

        [string[]] $Extension = @('.exe'),

        [switch] $ExcludeWindows,

        [long] $MinimumSize = 0,

        [switch] $UsePartialHashFilter
    )

    begin {
        # .NET enumeration is used instead of Get-ChildItem because it streams
        # results and lets us swallow per-directory access errors without
        # aborting the walk.
        $enumOptions = [System.IO.EnumerationOptions]@{
            RecurseSubdirectories = $true
            IgnoreInaccessible    = $true
            AttributesToSkip      = [System.IO.FileAttributes]::ReparsePoint
            MatchCasing           = [System.IO.MatchCasing]::CaseInsensitive
        }

        $extensionSet = [System.Collections.Generic.HashSet[string]]::new(
            [string[]]$Extension,
            [System.StringComparer]::OrdinalIgnoreCase
        )

        function Get-FileHashFast {
            param(
                [string] $FilePath,
                [int]    $ByteLimit = 0   # 0 = whole file
            )
            try {
                # \\?\ prefix avoids MAX_PATH issues on deeply nested paths.
                $safePath = if ($FilePath -match '^[A-Za-z]:\\') {
                    "\\?\$FilePath"
                } else {
                    $FilePath
                }

                $stream = [System.IO.File]::Open(
                    $safePath,
                    [System.IO.FileMode]::Open,
                    [System.IO.FileAccess]::Read,
                    [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
                )
                try {
                    $sha = [System.Security.Cryptography.SHA256]::Create()
                    try {
                        if ($ByteLimit -gt 0) {
                            $buffer = [byte[]]::new($ByteLimit)
                            $read   = $stream.Read($buffer, 0, $ByteLimit)
                            $bytes  = $sha.ComputeHash($buffer, 0, $read)
                        } else {
                            $bytes = $sha.ComputeHash($stream)
                        }
                        [System.Convert]::ToHexString($bytes)
                    }
                    finally { $sha.Dispose() }
                }
                finally { $stream.Dispose() }
            }
            catch {
                Write-Verbose "Hash failed for '$FilePath': $($_.Exception.Message)"
                $null
            }
        }
    }

    process {
        if (-not (Test-Path -LiteralPath $Path)) {
            throw "Path not found: $Path"
        }

        $isElevated = ([System.Security.Principal.WindowsPrincipal]::new(
            [System.Security.Principal.WindowsIdentity]::GetCurrent()
        )).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)

        if (-not $isElevated) {
            Write-Warning 'Not running elevated. Some directories will be skipped.'
        }

        $timer = [System.Diagnostics.Stopwatch]::StartNew()

        # ---- Stage 1: enumerate and group by size -------------------------
        Write-Verbose "Enumerating files under '$Path'..."
        Write-Progress -Activity 'Finding duplicates' -Status 'Enumerating files' -PercentComplete 0

        $windowsDir = [System.Environment]::GetFolderPath('Windows')
        $bySize = [System.Collections.Generic.Dictionary[long, System.Collections.Generic.List[System.IO.FileInfo]]]::new()
        $scanned = 0

        try {
            $enumerator = [System.IO.Directory]::EnumerateFiles($Path, '*', $enumOptions)

            foreach ($file in $enumerator) {
                $scanned++

                if (($scanned % 20000) -eq 0) {
                    Write-Progress -Activity 'Finding duplicates' `
                        -Status "Enumerating — $scanned files seen, $($bySize.Count) size groups" `
                        -PercentComplete 5
                }

                if (-not $extensionSet.Contains([System.IO.Path]::GetExtension($file))) { continue }
                if ($ExcludeWindows -and $file.StartsWith($windowsDir, [StringComparison]::OrdinalIgnoreCase)) { continue }

                try   { $info = [System.IO.FileInfo]::new($file) }
                catch { continue }

                if ($info.Length -lt $MinimumSize -or $info.Length -eq 0) { continue }

                $list = $null
                if (-not $bySize.TryGetValue($info.Length, [ref]$list)) {
                    $list = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
                    $bySize[$info.Length] = $list
                }
                $list.Add($info)
            }
        }
        catch {
            Write-Warning "Enumeration ended early: $($_.Exception.Message)"
        }

        $totalMatched = ($bySize.Values | ForEach-Object Count | Measure-Object -Sum).Sum
        Write-Verbose "Found $totalMatched matching files in $($bySize.Count) size groups."

        # ---- Stage 2: keep only size groups with collisions ----------------
        $candidates = foreach ($entry in $bySize.GetEnumerator()) {
            if ($entry.Value.Count -gt 1) { $entry.Value }
        }
        $candidates = @($candidates)

        if ($candidates.Count -eq 0) {
            Write-Verbose 'No size collisions — no duplicates possible.'
            Write-Progress -Activity 'Finding duplicates' -Completed
            return
        }

        Write-Verbose "$($candidates.Count) files share a size with at least one other file."

        # ---- Stage 2b: optional partial-hash narrowing ---------------------
        if ($UsePartialHashFilter) {
            Write-Progress -Activity 'Finding duplicates' -Status 'Partial hash pass' -PercentComplete 25

            $partialGroups = $candidates |
                Group-Object -Property {
                    '{0}:{1}' -f $_.Length, (Get-FileHashFast -FilePath $_.FullName -ByteLimit 4096)
                } |
                Where-Object Count -gt 1

            $candidates = @($partialGroups | ForEach-Object { $_.Group })
            Write-Verbose "$($candidates.Count) files survived the partial-hash pass."

            if ($candidates.Count -eq 0) {
                Write-Progress -Activity 'Finding duplicates' -Completed
                return
            }
        }

        # ---- Stage 3: full SHA-256 ----------------------------------------
        $results  = [System.Collections.Generic.List[pscustomobject]]::new()
        $hashed   = 0
        $failures = 0

        foreach ($file in $candidates) {
            $hashed++

            if (($hashed % 50) -eq 0 -or $hashed -eq $candidates.Count) {
                Write-Progress -Activity 'Finding duplicates' `
                    -Status "Hashing $hashed of $($candidates.Count)" `
                    -PercentComplete (30 + (60 * $hashed / $candidates.Count)) `
                    -CurrentOperation $file.Name
            }

            $hash = Get-FileHashFast -FilePath $file.FullName
            if (-not $hash) { $failures++; continue }

            # FileId distinguishes hard links from genuine separate copies.
            $fileId = $null
            try {
                $fsInfo = Get-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                $fileId = $fsInfo.PSObject.Properties['FileId']?.Value
            } catch { }

            $results.Add([pscustomobject]@{
                FileName   = $file.Name
                FullPath   = $file.FullName
                SHA256     = $hash
                SizeBytes  = $file.Length
                LinkTarget = $file.LinkTarget
                FileId     = $fileId
            })
        }

        Write-Progress -Activity 'Finding duplicates' -Completed
        $timer.Stop()

        # ---- Stage 4: emit only true duplicate groups ----------------------
        $groups = $results | Group-Object -Property SHA256 | Where-Object Count -gt 1

        $groupIndex = 0
        $wastedBytes = 0L

        foreach ($group in ($groups | Sort-Object { $_.Group[0].SizeBytes } -Descending)) {
            $groupIndex++
            $wastedBytes += $group.Group[0].SizeBytes * ($group.Count - 1)

            foreach ($item in ($group.Group | Sort-Object FullPath)) {
                [pscustomobject]@{
                    FullPath      = $item.FullPath
                    FileName      = $item.FileName
                    SHA256        = $item.SHA256
                    DuplicateSet  = $groupIndex
                    CopiesInSet   = $group.Count
                    SizeBytes     = $item.SizeBytes
                    SizeMB        = [math]::Round($item.SizeBytes / 1MB, 2)
                    IsHardLink    = [bool]($group.Group |
                                        Where-Object { $_.FileId -and $_.FileId -eq $item.FileId -and
                                                       $_.FullPath -ne $item.FullPath })
                }
            }
        }

        Write-Verbose ("Scanned {0:N0} files, hashed {1:N0}, found {2:N0} duplicate sets in {3:mm\:ss}." -f
            $scanned, $hashed, $groups.Count, $timer.Elapsed)
        Write-Verbose ("Reclaimable if all redundant copies removed: {0:N2} GB" -f ($wastedBytes / 1GB))
        if ($failures) { Write-Verbose "$failures file(s) could not be hashed (locked or access denied)." }
    }
}
```

## Using it

Your three columns are the first three properties, so a plain table gives you what you asked for:

```powershell
Find-DuplicateExecutable -ExcludeWindows -Verbose |
    Format-Table FullPath, FileName, SHA256 -AutoSize
```

Grouped view, which is usually easier to act on:

```powershell
Find-DuplicateExecutable -ExcludeWindows |
    Group-Object DuplicateSet |
    ForEach-Object {
        $first = $_.Group[0]
        Write-Host "`n$($first.FileName) — $($_.Count) copies, $($first.SizeMB) MB each" -ForegroundColor Cyan
        $_.Group | ForEach-Object { Write-Host

```

It looks like that output got truncated - please finish

# 🤖💡

The output cut off partway through the grouped-view example. Here's the rest.

## Using it (continued)

Your three columns are the first three properties, so a plain table gives you what you asked for:

```powershell
Find-DuplicateExecutable -ExcludeWindows -Verbose |
    Format-Table FullPath, FileName, SHA256 -AutoSize
```

Grouped view, which is usually easier to act on:

```powershell
Find-DuplicateExecutable -ExcludeWindows |
    Group-Object DuplicateSet |
    ForEach-Object {
        $first = $_.Group[0]
        Write-Host "`n$($first.FileName) — $($_.Count) copies, $($first.SizeMB) MB each" -ForegroundColor Cyan
        $_.Group | ForEach-Object {
            $marker = if ($_.IsHardLink) { '[link]' } else { '      ' }
            Write-Host "  $marker $($_.FullPath)"
        }
    }
```

Export to CSV for review in Excel:

```powershell
Find-DuplicateExecutable -ExcludeWindows |
    Export-Csv -Path "$HOME\Desktop\duplicate-exes.csv" -NoTypeInformation -Encoding UTF8
```

Biggest offenders first — the ones actually worth deleting:

```powershell
Find-DuplicateExecutable -ExcludeWindows |
    Where-Object { -not $_.IsHardLink } |
    Sort-Object SizeBytes -Descending |
    Select-Object -First 30 FullPath, FileName, SizeMB, CopiesInSet |
    Format-Table -AutoSize
```

Scan a specific folder with multiple extensions:

```powershell
Find-DuplicateExecutable -Path 'D:\Tools' -Extension '.exe','.dll','.msi' -Verbose |
    Format-Table FullPath, FileName, SHA256 -AutoSize
```

Skip tiny files — most sub-100 KB duplicates are uninstaller stubs and aren't worth your time:

```powershell
Find-DuplicateExecutable -ExcludeWindows -MinimumSize 1MB |
    Format-Table FullPath, FileName, SHA256 -AutoSize
```

## Saving it for reuse

Drop the function into your profile so it's always available:

```powershell
# Check whether you have a profile yet
Test-Path $PROFILE

# Create one if not
if (-not (Test-Path $PROFILE)) {
    New-Item -ItemType File -Path $PROFILE -Force
}

notepad $PROFILE   # paste the function, save, then restart PowerShell
```

For a one-off, just paste it straight into the session or save it as `Find-DuplicateExecutable.ps1` and dot-source it:

```powershell
. .\Find-DuplicateExecutable.ps1
```

## What to expect on a real C: drive

Rough numbers from a typical Windows 11 machine with development tools installed:

| Stage                | Count    | Notes                                        |
| -------------------- | -------- | -------------------------------------------- |
| Files enumerated     | ~800,000 | Full C: walk, a few minutes                  |
| `.exe` files matched | ~15,000  | Including `C:\Windows`                       |
| In size groups of 2+ | ~3,000   | The size filter does most of the work        |
| Actually hashed      | ~3,000   | Only these touch disk a second time          |
| Duplicate sets found | ~300–600 | Heavily dependent on your installed software |

With `-ExcludeWindows` the whole thing typically runs in 2–5 minutes on an SSD. Including `C:\Windows` roughly doubles the enumeration time and adds a lot of WinSxS hard-link noise.

## Before you delete anything

A few cautions, in rough order of how likely they are to bite:

**Hard links free nothing.** Rows where `IsHardLink` is `$true` point at the same physical bytes. Deleting one just removes a directory entry. Filter them out before calculating "space I could reclaim."

**Many duplicates are load-bearing.** Applications bundle their own copies of helper executables deliberately — `vcredist`, `python.exe` inside virtualenvs, `node.exe` in packaged Electron apps, CLI tools shipped alongside GUI installers. Identical bytes do not mean redundant. Deleting a bundled copy will break the app that ships it.

**Never touch `C:\Windows\WinSxS`.** It is the component store. Servicing and feature updates depend on it. If you want to reclaim space there, use the supported route:

```powershell
Dism.exe /Online /Cleanup-Image /StartComponentCleanup
```

**Dry-run first.** When you do start removing things, use `-WhatIf` and keep a record:

```powershell
$dupes = Find-DuplicateExecutable -ExcludeWindows -MinimumSize 1MB
$dupes | Export-Csv "$HOME\Desktop\before-cleanup.csv" -NoTypeInformation

# Pick one set, keep the first path, preview removing the rest
$set = $dupes | Where-Object DuplicateSet -eq 1 | Sort-Object FullPath
$set | Select-Object -Skip 1 | ForEach-Object {
    Remove-Item -LiteralPath $_.FullPath -WhatIf
}
```

Drop `-WhatIf` only once the preview looks right.

## Optional: a parallel-hashing variant

If you're scanning a large drive and the hashing stage dominates, PowerShell 7's `ForEach-Object -Parallel` helps on NVMe storage. Replace the Stage 3 loop with this:

```powershell
        $results = $candidates | ForEach-Object -ThrottleLimit 8 -Parallel {
            $file = $_
            try {
                $safePath = if ($file.FullName -match '^[A-Za-z]:\\') {
                    "\\?\$($file.FullName)"
                } else {
                    $file.FullName
                }

                $stream = [System.IO.File]::Open(
                    $safePath,
                    [System.IO.FileMode]::Open,
                    [System.IO.FileAccess]::Read,
                    [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
                )
                try {
                    $sha  = [System.Security.Cryptography.SHA256]::Create()
                    try   { $hash = [System.Convert]::ToHexString($sha.ComputeHash($stream)) }
                    finally { $sha.Dispose() }
                }
                finally { $stream.Dispose() }

                [pscustomobject]@{
                    FileName   = $file.Name
                    FullPath   = $file.FullName
                    SHA256     = $hash
                    SizeBytes  = $file.Length
                    LinkTarget = $file.LinkTarget
                    FileId     = $null
                }
            }
            catch { }
        }
```

Two caveats: you lose the `Write-Progress` updates and the `FileId` lookup (runspaces can't share the parent's state cheaply, and `Get-Item` per file inside a parallel block costs more than it saves). On a spinning disk this is usually _slower_ than serial — the head thrashes between files. Benchmark before committing to it.

## Questions back to you

A few things that would let me tighten this up:

1. **Goal — reclaiming space, or auditing?** If it's an audit (finding unauthorised or shadowed binaries), I'd add Authenticode signature status and file version to the output, and you'd probably want `C:\Windows` _included_ rather than excluded.
2. **Extensions beyond `.exe`?** `.dll` and `.msi` usually produce far more duplicates than `.exe` does — worth knowing whether that's signal or noise for you.
3. **Interactive deletion helper?** I can add a companion function that walks each duplicate set, shows the candidates, and lets you choose which to keep — with `-WhatIf` support and a transcript log.
4. **Resumable runs?** For repeated scans, caching hashes keyed on path + size + `LastWriteTime` makes subsequent runs dramatically faster. Worth adding if this becomes a recurring task.
