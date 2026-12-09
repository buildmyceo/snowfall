param(
    [switch]$Install
)

$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $RootDir
$DistDir = Join-Path $RepoRoot "dist"

Write-Host "1) Running Windows core tests..."
cargo test --manifest-path (Join-Path $RootDir "Cargo.toml")

Write-Host "2) Building Snowfall.exe (release)..."
cargo build --release --manifest-path (Join-Path $RootDir "Cargo.toml")

$ExeSrc = Join-Path $RootDir "target\release\Snowfall.exe"
if (!(Test-Path $ExeSrc)) {
    throw "Release binary not found at $ExeSrc"
}

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
$ExeDst = Join-Path $DistDir "Snowfall-Windows-x64.exe"
Copy-Item -Force $ExeSrc $ExeDst

Write-Host ""
Write-Host "Built Windows binary:"
Write-Host "  $ExeDst"
if ($Install) {
    Start-Process $ExeDst
}
