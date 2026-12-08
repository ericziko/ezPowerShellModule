#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeDiscovery {
    # chmod-based permission tests need a non-root Unix user (root ignores permissions).
    $script:canTestPermissions = -not $IsWindows -and (& id -u) -ne '0'
}

BeforeAll {
    $manifestPath = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath '..', 'src', 'PowerShell', 'ezPowerShellModule', 'ezPowerShellModule.psd1'
    Import-Module $manifestPath -Force

    function Write-TestFile {
        param([string]$Path, [string]$Content)
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $Path -Parent) -Force
        [System.IO.File]::WriteAllText($Path, $Content)
    }

    # Fresh tree per test:
    #   a/tool.exe        "same"      \
    #   b/copy.exe        "same"       > one duplicate set of 3
    #   c/link.exe        hard link to a/tool.exe
    #   c/unique.exe      "uniq"      same size as "same" but different bytes
    #   c/big.exe         "bigger!!"  a second, larger duplicate set with d/big.exe
    #   d/big.exe         "bigger!!"
    #   c/readme.txt      "same"      wrong extension: ignored
    #   c/lib.dll         "dll!"      ignored unless -Extension includes .dll
    # 'a/tool.exe' -> full path under $Base (default: the current test's $root),
    # with separators normalized for the platform.
    function Get-TestPath {
        param([string]$RelativePath, [string]$Base = $root)
        [System.IO.Path]::Combine($Base, $RelativePath.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
    }

    function Initialize-TestTree {
        $base = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('n'))
        Write-TestFile -Path (Get-TestPath 'a/tool.exe' $base) -Content 'same'
        Write-TestFile -Path (Get-TestPath 'b/copy.exe' $base) -Content 'same'
        Write-TestFile -Path (Get-TestPath 'c/unique.exe' $base) -Content 'uniq'
        Write-TestFile -Path (Get-TestPath 'c/big.exe' $base) -Content 'bigger!!'
        Write-TestFile -Path (Get-TestPath 'd/big.exe' $base) -Content 'bigger!!'
        Write-TestFile -Path (Get-TestPath 'c/readme.txt' $base) -Content 'same'
        Write-TestFile -Path (Get-TestPath 'c/lib.dll' $base) -Content 'dll!'
        $null = New-Item -ItemType HardLink -Path (Get-TestPath 'c/link.exe' $base) -Target (Get-TestPath 'a/tool.exe' $base)
        $base
    }

    function Get-Sha256 {
        param([string]$Path)
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    }

    function Get-Row {
        param([object[]]$Rows, [string]$RelativePath)
        $Rows | Where-Object FullPath -EQ (Get-TestPath $RelativePath)
    }
}

AfterAll {
    Remove-Module ezPowerShellModule -ErrorAction SilentlyContinue
}

Describe 'Get-EzExecutableInventory' {
    BeforeEach {
        $root = Initialize-TestTree
        $cache = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid().ToString('n')).tsv"
    }

    Context 'inventory rows' {
        BeforeEach {
            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache)
        }

        It 'returns one row per .exe and ignores other extensions' {
            $rows.Count | Should -Be 6
            $rows.FileName | Should -Not -Contain 'readme.txt'
            $rows.FileName | Should -Not -Contain 'lib.dll'
        }

        It 'returns rows sorted by full path with the EzExecutableInventoryItem type' {
            $rows.FullPath | Should -Be @($rows.FullPath | Sort-Object)
            $rows[0].PSTypeNames | Should -Contain 'EzExecutableInventoryItem'
        }

        It 'puts FullPath, FileName and SHA256 first' {
            $rows[0].PSObject.Properties.Name[0..2] | Should -Be @('FullPath', 'FileName', 'SHA256')
        }

        It 'reports the SHA-256 that Get-FileHash computes' {
            foreach ($row in $rows) {
                $row.SHA256 | Should -Be (Get-Sha256 $row.FullPath)
            }
        }

        It 'reports size and last write time' {
            $row = Get-Row $rows 'c/big.exe'
            $row.SizeBytes | Should -Be 8
            $row.LastWriteTime | Should -Be (Get-Item -LiteralPath $row.FullPath).LastWriteTime
        }

        It 'groups byte-identical files into a duplicate set' {
            $set = (Get-Row $rows 'a/tool.exe').DuplicateSet
            $set | Should -Not -BeNullOrEmpty
            (Get-Row $rows 'b/copy.exe').DuplicateSet | Should -Be $set
            (Get-Row $rows 'c/link.exe').DuplicateSet | Should -Be $set
            (Get-Row $rows 'a/tool.exe').CopiesInSet | Should -Be 3
        }

        It 'does not treat same-size files with different bytes as duplicates' {
            $row = Get-Row $rows 'c/unique.exe'
            $row.DuplicateSet | Should -BeNullOrEmpty
            $row.CopiesInSet | Should -Be 1
        }

        It 'numbers duplicate sets by redundant bytes, largest first' {
            (Get-Row $rows 'c/big.exe').DuplicateSet | Should -Be 1
            (Get-Row $rows 'a/tool.exe').DuplicateSet | Should -Be 2
        }

        It 'flags hard links and shares their FileId' {
            $tool = Get-Row $rows 'a/tool.exe'
            $link = Get-Row $rows 'c/link.exe'
            $copy = Get-Row $rows 'b/copy.exe'

            $tool.FileId | Should -Not -BeNullOrEmpty
            $link.FileId | Should -Be $tool.FileId
            $copy.FileId | Should -Not -Be $tool.FileId
            $tool.IsHardLink | Should -BeTrue
            $link.IsHardLink | Should -BeTrue
            $copy.IsHardLink | Should -BeFalse
            $tool.LinkCount | Should -Be 2
            $copy.LinkCount | Should -Be 1
        }

        It 'has no Error for readable files' {
            $rows.Error | Where-Object { $_ } | Should -BeNullOrEmpty
        }
    }

    Context 'parameters' {
        It 'includes other extensions, with or without the leading dot' {
            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -Extension 'exe', 'DLL')
            $rows.FileName | Should -Contain 'lib.dll'
            $rows.Count | Should -Be 7
        }

        It 'prunes -ExcludePath folders, with or without a trailing separator' {
            $exclude = (Get-TestPath 'c') + [System.IO.Path]::DirectorySeparatorChar
            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -ExcludePath $exclude)
            $rows.FullPath | Where-Object { $_ -like "*$([System.IO.Path]::DirectorySeparatorChar)c$([System.IO.Path]::DirectorySeparatorChar)*" } |
                Should -BeNullOrEmpty
            $rows.Count | Should -Be 3
        }

        It 'resolves relative paths against the current PowerShell location' {
            Push-Location $root
            try {
                $rows = @(Get-EzExecutableInventory -Path 'a' -CachePath $cache)
            }
            finally {
                Pop-Location
            }
            $rows.FullPath | Should -Be @(Get-TestPath 'a/tool.exe')
        }

        It 'does not report a file twice when roots overlap' {
            $rows = @(Get-EzExecutableInventory -Path $root, (Get-TestPath 'a') -CachePath $cache)
            $rows.Count | Should -Be 6
        }

        It 'writes a non-terminating error for a missing folder and still scans the others' {
            $missing = Get-TestPath 'does-not-exist'
            $rows = @(Get-EzExecutableInventory -Path $missing, $root -CachePath $cache -ErrorVariable errs -ErrorAction SilentlyContinue)
            $errs.Count | Should -Be 1
            $errs[0].FullyQualifiedErrorId | Should -BeLike 'EzFolderNotFound*'
            $rows.Count | Should -Be 6
        }

        It 'excludes the Windows directory by default on Windows' -Skip:(-not $IsWindows) {
            Mock -ModuleName ezPowerShellModule Get-EzExecutableFile { }
            Get-EzExecutableInventory -Path $root -CachePath $cache
            $windows = [System.Environment]::GetFolderPath('Windows')
            Should -Invoke -ModuleName ezPowerShellModule Get-EzExecutableFile -Times 1 -Exactly -ParameterFilter { $ExcludePath -contains $windows }
        }

        It 'scans the Windows directory with -IncludeWindows' -Skip:(-not $IsWindows) {
            Mock -ModuleName ezPowerShellModule Get-EzExecutableFile { }
            Get-EzExecutableInventory -Path $root -CachePath $cache -IncludeWindows
            $windows = [System.Environment]::GetFolderPath('Windows')
            Should -Invoke -ModuleName ezPowerShellModule Get-EzExecutableFile -Times 1 -Exactly -ParameterFilter { $ExcludePath -notcontains $windows }
        }
    }

    Context 'progress' {
        It 'reports scanning and hashing progress' {
            Mock -ModuleName ezPowerShellModule Write-Progress { }
            $null = Get-EzExecutableInventory -Path $root -CachePath $cache
            Should -Invoke -ModuleName ezPowerShellModule Write-Progress -ParameterFilter { $Activity -like '*scanning*' -and -not $Completed }
            Should -Invoke -ModuleName ezPowerShellModule Write-Progress -ParameterFilter { $Activity -like '*hashing*' -and -not $Completed }
        }
    }

    Context 'cache and restart' {
        It 'reuses cached hashes on the next run instead of reading files again' {
            $first = @(Get-EzExecutableInventory -Path $root -CachePath $cache)

            Mock -ModuleName ezPowerShellModule Get-EzFileDetail { throw 'should not hash' }
            $second = @(Get-EzExecutableInventory -Path $root -CachePath $cache)

            Should -Invoke -ModuleName ezPowerShellModule Get-EzFileDetail -Times 0 -Exactly
            $second.SHA256 | Should -Be $first.SHA256
            $second.DuplicateSet | Should -Be $first.DuplicateSet
            $second.IsHardLink | Should -Be $first.IsHardLink
        }

        It 'rehashes only files whose size or last write time changed' {
            $null = Get-EzExecutableInventory -Path $root -CachePath $cache
            $changed = Get-TestPath 'c/unique.exe'
            [System.IO.File]::WriteAllText($changed, 'changed content')

            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -Verbose 4>&1)
            $verbose = $rows | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
            $items = $rows | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }

            ($verbose.Message -join "`n") | Should -Match '5 files reused from cache; 1 files'
            (Get-Row $items 'c/unique.exe').SHA256 | Should -Be (Get-Sha256 $changed)
        }

        It 'resumes an interrupted run, keeping every hash written before the interruption' {
            $script:calls = 0
            Mock -ModuleName ezPowerShellModule Get-EzFileDetail {
                $script:calls++
                if ($script:calls -gt 2) { throw [System.OperationCanceledException]::new('simulated Ctrl+C') }
                [pscustomobject]@{ SHA256 = 'F' * 64; FileId = $null; LinkCount = $null; FileVersion = $null; ProductName = $null; CompanyName = $null }
            }
            { Get-EzExecutableInventory -Path $root -CachePath $cache } | Should -Throw -ExceptionType ([System.OperationCanceledException])

            $cached = @(Get-Content -LiteralPath $cache | Where-Object { $_ -notlike '#*' })
            $cached.Count | Should -Be 2
        }

        It 'continues from the hashes an interrupted run saved' {
            # The cache an interrupted run leaves behind: header plus two entries. The
            # marker hash proves that the rerun takes those two from the cache.
            $marker = 'F' * 64
            $header = InModuleScope ezPowerShellModule { $script:EzInventoryCacheHeader }
            $lines = @($header)
            foreach ($relative in 'a/tool.exe', 'b/copy.exe') {
                $file = Get-Item -LiteralPath (Get-TestPath $relative)
                $lines += @($file.FullName, $file.Length, $file.LastWriteTimeUtc.Ticks, $marker, '', '', '', '', '') -join "`t"
            }
            Set-Content -LiteralPath $cache -Value $lines

            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache)

            (Get-Row $rows 'a/tool.exe').SHA256 | Should -Be $marker
            (Get-Row $rows 'b/copy.exe').SHA256 | Should -Be $marker
            @($rows | Where-Object SHA256 -NE $marker).Count | Should -Be 4
            @(Get-Content -LiteralPath $cache | Where-Object { $_ -notlike '#*' }).Count | Should -Be 6
        }

        It 'ignores a truncated last line, as left by a power loss' {
            $null = Get-EzExecutableInventory -Path $root -CachePath $cache
            Add-Content -LiteralPath $cache -Value (Get-TestPath 'a/tool.exe') -NoNewline

            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache)

            (Get-Row $rows 'a/tool.exe').SHA256 | Should -Be (Get-Sha256 (Get-TestPath 'a/tool.exe'))
        }

        It 'replaces a file that is not a cache of this version, with a warning' {
            Set-Content -LiteralPath $cache -Value 'not a cache'

            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -WarningVariable warnings -WarningAction SilentlyContinue)

            $rows.Count | Should -Be 6
            ($warnings -join "`n") | Should -Match 'not a cache file'
            (Get-Content -LiteralPath $cache -TotalCount 1) | Should -BeLike '#ezPowerShellModule ExecutableInventory cache v*'
        }

        It 'drops cache entries for deleted files and keeps entries outside the scanned folder' {
            $null = Get-EzExecutableInventory -Path $root -CachePath $cache
            $null = Get-EzExecutableInventory -Path (Get-TestPath 'b') -CachePath $cache
            Move-Item -LiteralPath (Get-TestPath 'b/copy.exe') -Destination (Get-TestPath 'b/copy.bak')

            $null = Get-EzExecutableInventory -Path (Get-TestPath 'b') -CachePath $cache

            $lines = @(Get-Content -LiteralPath $cache | Where-Object { $_ -notlike '#*' })
            $lines.Count | Should -Be 5
            $lines | Where-Object { $_ -like "*copy.exe*" } | Should -BeNullOrEmpty
        }

        It 'creates the cache folder when it does not exist' {
            $nested = Get-TestPath 'new/folder/cache.tsv' $TestDrive
            $null = Get-EzExecutableInventory -Path $root -CachePath $nested
            Test-Path -LiteralPath $nested | Should -BeTrue
        }

        It 'neither reads nor writes a cache with -NoCache' {
            $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -NoCache)
            $rows.Count | Should -Be 6
            Test-Path -LiteralPath $cache | Should -BeFalse
        }
    }

    Context 'unreadable files and folders' -Skip:(-not $canTestPermissions) {
        It 'reports an unreadable file in the Error column with a warning, and does not cache it' {
            $locked = Get-TestPath 'c/unique.exe'
            & chmod 000 $locked
            try {
                $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -WarningVariable warnings -WarningAction SilentlyContinue)
            }
            finally {
                & chmod 644 $locked
            }

            $row = Get-Row $rows 'c/unique.exe'
            $row.SHA256 | Should -BeNullOrEmpty
            $row.Error | Should -Not -BeNullOrEmpty
            ($warnings -join "`n") | Should -Match '1 file\(s\) could not be read'
            (Get-Content -LiteralPath $cache) | Where-Object { $_ -like '*unique.exe*' } | Should -BeNullOrEmpty
        }

        It 'skips an unreadable folder, keeps scanning, and warns with the count' {
            $denied = Get-TestPath 'd'
            & chmod 000 $denied
            try {
                $rows = @(Get-EzExecutableInventory -Path $root -CachePath $cache -WarningVariable warnings -WarningAction SilentlyContinue)
            }
            finally {
                & chmod 755 $denied
            }

            $rows.Count | Should -Be 5
            ($warnings -join "`n") | Should -Match '1 folder\(s\) could not be read'
        }
    }
}
