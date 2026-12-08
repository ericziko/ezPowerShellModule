# ezPowerShellModule

Miscellaneous PowerShell utility functions for PowerShell 7.4+. Most functions run on
Windows, macOS and Linux; some are Windows-only.

## Usage

```powershell
Import-Module ./src/PowerShell/ezPowerShellModule/ezPowerShellModule.psd1
Get-Command -Module ezPowerShellModule
Get-Help Get-EzExecutableInventory -Full
```

## Functions

| Function | Platforms | What it does |
| --- | --- | --- |
| `Get-EzExecutableInventory` | All (built for Windows) | Inventories every `.exe` under a path with SHA-256 hashes and duplicate sets. Restartable, shows progress, needs no admin rights. |
| `Get-EzPlatformInfo` | All | OS, architecture and PowerShell version of the current session. |

### Get-EzExecutableInventory

```powershell
# Every .exe on C:\ (outside C:\Windows) with path, name and hash
Get-EzExecutableInventory | Format-Table FullPath, FileName, SHA256 -AutoSize

# Save to CSV; if interrupted, run the same line again and it resumes
Get-EzExecutableInventory | Export-Csv "$HOME\Desktop\exe-inventory.csv" -NoTypeInformation

# Only duplicates, biggest waste first
Get-EzExecutableInventory | Where-Object DuplicateSet |
    Sort-Object DuplicateSet, FullPath |
    Format-Table DuplicateSet, CopiesInSet, IsHardLink, SizeBytes, FullPath
```

Each row has: `FullPath`, `FileName`, `SHA256`, `SizeBytes`, `LastWriteTime`, `FileVersion`,
`ProductName`, `CompanyName`, `DuplicateSet`, `CopiesInSet`, `IsHardLink`, `FileId`,
`LinkCount`, `Error`.

How it works:

- **Every file is hashed** (SHA-256), so the result is a complete inventory, not just a
  duplicate report. Rows with the same hash share a `DuplicateSet` number; set 1 wastes
  the most disk space.
- **Hard links are identified.** `IsHardLink` rows share a `FileId` with another row in
  their set: they are one file on disk under two names, and deleting one frees nothing.
  Wasted-space figures count each physical file once.
- **Restartable.** Each hash is appended to a cache file
  (`%LOCALAPPDATA%\ezPowerShellModule\ExecutableInventoryCache.tsv`) the moment it is
  computed. After an interruption, rerun the same command: files whose path, size and
  last-write time are unchanged come from the cache. Repeat inventories are much
  faster for the same reason. `-NoCache` turns this off; `-CachePath` moves it.
- **Progress** in two phases: scanning folders (count and current folder), then
  hashing (percent by bytes, ETA, current file).
- **No admin rights needed.** Unreadable folders are skipped and counted in one warning
  at the end (`-Verbose` lists them); unreadable files get a row with an `Error`
  message and are retried on the next run. Hidden and system files are included.
  Junctions, symlinks and OneDrive online-only files are skipped, so nothing is
  downloaded.
- **`C:\Windows` is excluded by default** (`-IncludeWindows` to scan it). Use
  `-ExcludePath` for other folders, `-Path` for other roots and `-Extension` for other
  file types, such as `.dll` or `.msi`.

## Layout

```
src/PowerShell/ezPowerShellModule/
  ezPowerShellModule.psd1   manifest (FunctionsToExport must list every Public/ function)
  ezPowerShellModule.psm1   loader: dot-sources Private/ then Public/, exports Public/
  Public/                   exported functions, one per file, file name = function name
  Private/                  internal helpers, same convention
tests/
  ezPowerShellModule.Module.Tests.ps1   manifest, export and help checks for every public function
  Public/<Function>.Tests.ps1           one test file per public function
  Private/<Function>.Tests.ps1          helper tests (via InModuleScope)
build.ps1                   lint + test entry point
PSScriptAnalyzerSettings.psd1
.github/workflows/ci.yml    runs build.ps1 on ubuntu, windows and macos
```

## Building and testing

Requires PowerShell 7.4+, Pester 5.5+ and PSScriptAnalyzer 1.21+.

```powershell
./build.ps1                  # Analyze + Test
./build.ps1 -Task Analyze    # PSScriptAnalyzer only; any finding fails
./build.ps1 -Task Test       # Pester; results and coverage go to ./out
./build.ps1 -Bootstrap       # install Pester/PSScriptAnalyzer for the current user first
```

## Conventions for new functions

- Name: approved verb + `Ez` noun prefix, e.g. `Get-EzSomething`. Tests enforce both.
- Add the file to `Public/`, add the name to `FunctionsToExport` in the manifest, and
  add `tests/Public/<Name>.Tests.ps1`.
- Comment-based help is required: synopsis, description, at least one example, and help
  for every parameter. The module tests fail without it.
- Don't read `$IsWindows`/`$IsLinux`/`$IsMacOS` directly. Call the private `Get-EzOSPlatform`
  so tests can mock every platform on any host.
- **Windows-only functions** are exported on every platform and start with:

  ```powershell
  Assert-EzWindowsPlatform -CommandName $MyInvocation.MyCommand.Name
  ```

  On macOS/Linux this throws a `PlatformNotSupportedException` with error id `EzWindowsOnly`.
  For tests that need real Windows APIs, use `It ... -Skip:(-not $IsWindows)`.
