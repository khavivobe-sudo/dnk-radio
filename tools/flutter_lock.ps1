# Serialises flutter invocations across parallel workers (they share apps/mobile/build).
# Usage:  powershell -File C:\dnk\tools\flutter_lock.ps1 test --no-pub test/foo_test.dart
#         powershell -File C:\dnk\tools\flutter_lock.ps1 analyze --no-pub lib/features/gift
param([Parameter(ValueFromRemainingArguments = $true)] [string[]] $FlutterArgs)
$mutex = New-Object System.Threading.Mutex($false, "Global\dnk-flutter-lock")
$got = $false
try {
  $got = $mutex.WaitOne([TimeSpan]::FromMinutes(45))
  if (-not $got) { Write-Error "flutter_lock: timed out waiting for lock"; exit 99 }
  Set-Location C:\dnk\apps\mobile
  # a crashed earlier run can leave this directory locked/half deleted
  Remove-Item -Recurse -Force build\unit_test_assets -ErrorAction SilentlyContinue
  & flutter @FlutterArgs
  exit $LASTEXITCODE
}
finally {
  if ($got) { $mutex.ReleaseMutex() }
  $mutex.Dispose()
}
