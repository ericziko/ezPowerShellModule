# ezPowerShellModule

Miscellaneous PowerShell utility functions for PowerShell 7+. Most functions run on
Windows, macOS and Linux; some are Windows-only.

## Usage

```powershell
Import-Module ./src/PowerShell/ezPowerShellModule/ezPowerShellModule.psd1
Get-Command -Module ezPowerShellModule
Get-EzPlatformInfo
```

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

Requires PowerShell 7, Pester 5.5+ and PSScriptAnalyzer 1.21+.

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
