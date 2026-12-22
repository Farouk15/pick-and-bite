# Writes this computer's current addresses into lib\server.dart, so a real phone can find it.
$list = @(Get-NetIPAddress -AddressFamily IPv4 |
  Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
  ForEach-Object { $_.IPAddress })
$list += "$($env:COMPUTERNAME.ToLower()).local"
$lines = @(
  '// Where the app looks for the PHP backend. Nobody has to type an address.',
  '// find_computer.bat rewrites this file with the addresses of your computer.',
  'const computerAddresses = <String>['
)
$lines += $list | ForEach-Object { "  '$_'," }
$lines += '];'
Set-Content -Path (Join-Path $PSScriptRoot 'lib\server.dart') -Value $lines -Encoding ascii
Write-Host "Saved: $($list -join ', ')"
