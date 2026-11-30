# Release builds, small.
#
#   .\scripts\build-release.ps1          # one APK per CPU type (~40 MB each instead of ~107 MB)
#   .\scripts\build-release.ps1 -Bundle  # .aab for Google Play, which serves each phone only its part
#
# --obfuscate shortens Dart symbols (smaller, harder to read); the symbols go
# to build\symbols so a crash stack can still be decoded:
#   flutter symbolize -i <stack.txt> -d build\symbols\app.android-arm64.symbols
param([switch]$Bundle)
Set-Location (Split-Path $PSScriptRoot -Parent)
if ($Bundle) {
    flutter build appbundle --release --obfuscate --split-debug-info=build\symbols
} else {
    flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build\symbols
    Get-ChildItem build\app\outputs\flutter-apk\*-release.apk |
        Select-Object Name, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }
}
