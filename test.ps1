# Runs the tests: .\test.ps1   or   .\test.ps1 test\start_mark_test.dart
# Two packages compile a C file for the tests, and that fails when the path has spaces. So this goes through a link.
# Always the same name: the build remembers it. Known limit: one run at a time
$link = Join-Path $env:TEMP 'linemark-test'
if (Test-Path $link) {
  if ((Get-Item $link -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($link) }
  else { Remove-Item $link -Recurse -Force } # empty folders that a build made while the link was away
}
New-Item -ItemType Junction -Path $link -Target $PSScriptRoot | Out-Null
Push-Location $link
try { flutter test @args } finally {
  Pop-Location
  [IO.Directory]::Delete($link) # only the link. Left there, a cleanup of the temp folder could follow it into the project
}
exit $LASTEXITCODE
