$d = Join-Path ([IO.Path]::GetTempPath()) "ezprobe-$PID"
$null = New-Item -ItemType Directory $d
Set-Content (Join-Path $d a.exe) 'x'
$null = New-Item -ItemType HardLink -Path (Join-Path $d b.exe) -Target (Join-Path $d a.exe)
$i = Get-Item (Join-Path $d a.exe)
'UnixStat present: ' + [bool]$i.PSObject.Properties['UnixStat']
$i.UnixStat | Format-List | Out-String
'LocalAppData: ' + [Environment]::GetFolderPath('LocalApplicationData')
'Experimental: ' + ((Get-ExperimentalFeature | Where-Object Enabled).Name -join ',')
'FileVersionInfo on text: ' + ([Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $d a.exe)).FileVersion -eq $null)
"probe dir: $d"
