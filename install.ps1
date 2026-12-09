<#
.SYNOPSIS
Snowfall One-Command Installer for Windows 10 / 11.

.DESCRIPTION
Run locally inside the repo (`.\install.ps1`) or download and run:
  iwr -UseBasicParsing https://raw.githubusercontent.com/<owner>/<repo>/main/install.ps1 -OutFile install.ps1; powershell -ExecutionPolicy Bypass -File .\install.ps1
Downloads the latest prebuilt Snowfall release (or builds from source if local/no release exists),
installs Snowfall.exe into %LOCALAPPDATA%\Snowfall, creates Start Menu + Desktop shortcuts, and launches it.
#>
param(
    [string]$Repo = $(if ($env:SNOWFALL_REPO) { $env:SNOWFALL_REPO } else { "buildmyceo/snowfall" })
)

$ErrorActionPreference = "Stop"

$InstallDir = Join-Path $env:LOCALAPPDATA "Snowfall"
$ExeTarget  = Join-Path $InstallDir "Snowfall.exe"
$StartMenu  = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Snowfall.lnk"
$DesktopLnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Snowfall.lnk"

function Stop-RunningSnowfall {
    Get-Process -Name "Snowfall" -ErrorAction SilentlyContinue | ForEach-Object {
        try { $_.Kill(); $_.WaitForExit(3000) | Out-Null } catch {}
    }
}

function New-Shortcut([string]$Path, [string]$Target) {
    try {
        $shell = New-Object -ComObject WScript.Shell
        $sc = $shell.CreateShortcut($Path)
        $sc.TargetPath = $Target
        $sc.WorkingDirectory = Split-Path -Parent $Target
        $sc.Description = "Snowfall Interactive Desktop Overlay"
        $sc.Save()
    } catch {
        Write-Warning "Could not create shortcut at ${Path}: $_"
    }
}

function Write-BlockText([string]$Text, [string]$Color, [switch]$NoNewline) {
    $blk = [string][char]0x2588
    $rendered = $Text.Replace('#', $blk)
    if ($NoNewline) {
        Write-Host -NoNewline $rendered -ForegroundColor $Color
    } else {
        Write-Host $rendered -ForegroundColor $Color
    }
}

function Write-MultiColorRows([array]$Rows, [string[]]$Colors, [string]$Indent) {
    foreach ($row in $Rows) {
        Write-Host -NoNewline $Indent
        for ($i = 0; $i -lt $row.Length; $i++) {
            $col = $Colors[$i % $Colors.Length]
            Write-BlockText $row[$i] $col -NoNewline
        }
        Write-Host ""
    }
}

function Write-SparkleLine([string[]]$Colors) {
    Write-Host -NoNewline "  "
    for ($i = 0; $i -lt 17; $i++) {
        $col = $Colors[$i % $Colors.Length]
        $sep = if ($i -lt 16) { "  " } else { "" }
        Write-Host -NoNewline ("*" + $sep) -ForegroundColor $col
    }
    Write-Host ""
}

function Show-ChristmasBanner {
    Write-Host ""
    Write-SparkleLine @("White", "Red", "Green", "Yellow")
    Write-Host ""

    $happyRows = @(
        @("#   # ", " ###  ", "####  ", "####  ", "#   #"),
        @("#   # ", "#   # ", "#   # ", "#   # ", " # # "),
        @("##### ", "##### ", "####  ", "####  ", "  #  "),
        @("#   # ", "#   # ", "#     ", "#     ", "  #  "),
        @("#   # ", "#   # ", "#     ", "#     ", "  #  ")
    )
    Write-MultiColorRows $happyRows @("Red", "White", "Green", "Yellow", "Red") "            "
    Write-Host ""

    $christmasRows = @(
        @(" #### ", "#   # ", "####  ", "### ", " #### ", "##### ", "#   # ", " ###  ", " ####"),
        @("#     ", "#   # ", "#   # ", " #  ", "#     ", "  #   ", "## ## ", "#   # ", "#    "),
        @("#     ", "##### ", "####  ", " #  ", " ###  ", "  #   ", "# # # ", "##### ", " ### "),
        @("#     ", "#   # ", "#  #  ", " #  ", "    # ", "  #   ", "#   # ", "#   # ", "    #"),
        @(" #### ", "#   # ", "#   # ", "### ", "####  ", "  #   ", "#   # ", "#   # ", "#### ")
    )
    Write-MultiColorRows $christmasRows @("Green", "Red", "Yellow", "White", "Green", "Red", "Yellow", "White", "Green") "  "
    Write-Host ""

    $babeRows = @(
        @("####  ", " ###  ", "####  ", "#####"),
        @("#   # ", "#   # ", "#   # ", "#    "),
        @("####  ", "##### ", "####  ", "#### "),
        @("#   # ", "#   # ", "#   # ", "#    "),
        @("####  ", "#   # ", "####  ", "#####")
    )
    Write-MultiColorRows $babeRows @("Red", "White", "Green", "Yellow") "               "
    Write-Host ""

    Write-SparkleLine @("Yellow", "Green", "Red", "White")
    Write-Host ""
}

function Install-SnowfallExe([string]$SourceExe) {
    Stop-RunningSnowfall
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    Copy-Item -Force $SourceExe $ExeTarget
    New-Shortcut $StartMenu $ExeTarget
    New-Shortcut $DesktopLnk $ExeTarget
    Write-Host "Launching Snowfall..." -ForegroundColor Cyan
    Start-Process -FilePath $ExeTarget
}

function Ensure-RustToolchain {
    if (Get-Command cargo -ErrorAction SilentlyContinue) {
        return
    }
    Write-Host "Rust toolchain not found. Installing via winget / rustup..." -ForegroundColor Yellow
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install --id Rustlang.Rustup -e --source winget --accept-package-agreements --accept-source-agreements
    } else {
        $rustup = Join-Path $env:TEMP "rustup-init.exe"
        Invoke-WebRequest -Uri "https://win.rustup.rs/x86_64" -OutFile $rustup -UseBasicParsing
        Start-Process -FilePath $rustup -ArgumentList "-y" -Wait -NoNewWindow
        Remove-Item -Force $rustup -ErrorAction SilentlyContinue
    }
    $env:Path = "$env:USERPROFILE\.cargo\bin;$env:Path"
    if (!(Get-Command cargo -ErrorAction SilentlyContinue)) {
        throw "Rust installed, please open a new PowerShell window and run the command again."
    }
}

Write-Host "=== Snowfall Windows Setup ===" -ForegroundColor Cyan

$LocalCargo = if ($PSScriptRoot) { Join-Path $PSScriptRoot "windows\Cargo.toml" } else { ".\windows\Cargo.toml" }
if (Test-Path $LocalCargo) {
    $LocalPrebuilt = if ($PSScriptRoot) { Join-Path $PSScriptRoot "dist\Snowfall-Windows-x64.exe" } else { ".\dist\Snowfall-Windows-x64.exe" }
    if (Test-Path $LocalPrebuilt) {
        Install-SnowfallExe $LocalPrebuilt
    } else {
        Ensure-RustToolchain
        Write-Host "Building Snowfall.exe from local source..."
        cargo build --release --manifest-path $LocalCargo
        $BuiltExe = Join-Path (Split-Path -Parent $LocalCargo) "target\release\Snowfall.exe"
        Install-SnowfallExe $BuiltExe
    }
    Write-Host "Done! Installed to $ExeTarget (check System Tray for snowflake menu)." -ForegroundColor Green
    Show-ChristmasBanner
    return
}

$TmpDir = Join-Path $env:TEMP ("snowfall-setup-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $TmpDir | Out-Null

try {
    $ZipUrl = "https://github.com/$Repo/releases/latest/download/Snowfall-Windows-x64.zip"
    $ZipFile = Join-Path $TmpDir "Snowfall-Windows-x64.zip"
    Write-Host "Checking prebuilt release from $Repo..."
    $Downloaded = $false
    try {
        Invoke-WebRequest -Uri $ZipUrl -OutFile $ZipFile -UseBasicParsing
        Expand-Archive -Path $ZipFile -DestinationPath (Join-Path $TmpDir "pkg") -Force
        $RelExe = Get-ChildItem -Path (Join-Path $TmpDir "pkg") -Filter "Snowfall.exe" -Recurse | Select-Object -First 1
        if ($RelExe) {
            Install-SnowfallExe $RelExe.FullName
            $Downloaded = $true
        }
    } catch {
        Write-Host "No prebuilt release ZIP available yet; falling back to building from source..." -ForegroundColor Yellow
    }

    if (-not $Downloaded) {
        $SrcZip = Join-Path $TmpDir "src.zip"
        Invoke-WebRequest -Uri "https://github.com/$Repo/archive/refs/heads/main.zip" -OutFile $SrcZip -UseBasicParsing
        Expand-Archive -Path $SrcZip -DestinationPath (Join-Path $TmpDir "src") -Force
        $CargoToml = Get-ChildItem -Path (Join-Path $TmpDir "src") -Filter "Cargo.toml" -Recurse |
            Where-Object { $_.DirectoryName -match "windows$" } | Select-Object -First 1
        if (-not $CargoToml) {
            throw "Could not locate windows/Cargo.toml inside $Repo."
        }
        Ensure-RustToolchain
        cargo build --release --manifest-path $CargoToml.FullName
        $BuiltExe = Join-Path $CargoToml.DirectoryName "target\release\Snowfall.exe"
        Install-SnowfallExe $BuiltExe
    }

    Write-Host "Done! Installed to $ExeTarget (check your System Tray for the snowflake icon)." -ForegroundColor Green
    Show-ChristmasBanner
} finally {
    Remove-Item -Recurse -Force $TmpDir -ErrorAction SilentlyContinue
}
