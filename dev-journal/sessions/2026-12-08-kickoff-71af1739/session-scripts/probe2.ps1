param([string]$File)
'Via .NET FileInfo: ' + [bool]([IO.FileInfo]::new($File)).PSObject.Properties['UnixStat']
'Via Get-Item: ' + [bool](Get-Item -LiteralPath $File).PSObject.Properties['UnixStat']
(Get-Item -LiteralPath $File).PSObject.Properties['UnixStat'].GetType().FullName
(Get-TypeData System.IO.FileInfo).Members.Keys -join ','
(Get-TypeData System.IO.FileSystemInfo).Members.Keys -join ','
