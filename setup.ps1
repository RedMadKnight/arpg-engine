# Sets up the engine on Windows: asks for the folder of your game's .cpk files, downloads Godot,
# fetches godot-cpp, builds the native module, imports the project and writes start-game.cmd.
# Run it with setup.cmd (double-click), or: powershell -ExecutionPolicy Bypass -File setup.ps1
#
#   -GameDir <folder>   the folder with Act1.cpk, Common.cpk ... (asked for when not given)
#   -NoLaunch           do not start the game at the end
#   -Rebuild            build the native module again even when it is there
param(
    [string]$GameDir = "",
    [switch]$NoLaunch,
    [switch]$Rebuild
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest is slow with its progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$GodotVersion = "4.7.2"
$GodotCppCommit = "e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77"   # native/godot-cpp, as the repository pins it
$Root = $PSScriptRoot
$GodotDir = Join-Path $Root "tools\godot"
$GodotExe = Join-Path $GodotDir "Godot_v$GodotVersion-stable_win64.exe"
$GodotConsole = Join-Path $GodotDir "Godot_v$GodotVersion-stable_win64_console.exe"
$Library = Join-Path $Root "bin\libd3native.windows.template_release.x86_64.dll"

function Step($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Fail($text) { Write-Host $text -ForegroundColor Red; exit 1 }
function Ask($question) {
    $answer = Read-Host "$question [Y/n]"
    return ($answer -eq "" -or $answer -match "^[YyTt]")
}

# --- 1. the game folder ---
Step "The game folder"
while ($true) {
    if ($GameDir -ne "") {
        $GameDir = $GameDir.Trim().Trim('"')
        if ((Test-Path (Join-Path $GameDir "Common.cpk")) -and (Test-Path (Join-Path $GameDir "CoreCommon.cpk"))) { break }
        if ((Test-Path $GameDir) -and (Get-ChildItem $GameDir -Recurse -Filter "*.mpq" -ErrorAction SilentlyContinue | Select-Object -First 1)) { break }
        if ((Test-Path (Join-Path $GameDir ".build.info")) -and (Test-Path (Join-Path $GameDir "Data"))) { break }
        if ((Split-Path $GameDir -Leaf) -eq "Data" -and (Test-Path (Join-Path $GameDir "../.build.info"))) { break }
        Write-Host "No Common.cpk and CoreCommon.cpk, and no PC copy (.build.info or .mpq files), in: $GameDir" -ForegroundColor Yellow
    }
    $GameDir = Read-Host "Folder with the game's .cpk files (Act1.cpk, Common.cpk, CoreCommon.cpk ...), or a PC copy's folder (with .build.info, or .mpq files)"
}
$GameDir = (Resolve-Path $GameDir).Path
Write-Host "Game files: $GameDir"

# --- 2. Godot ---
Step "Godot $GodotVersion"
if (Test-Path $GodotExe) {
    Write-Host "Already in tools\godot"
} else {
    New-Item -ItemType Directory -Force $GodotDir | Out-Null
    $zipName = "Godot_v$GodotVersion-stable_win64.exe.zip"
    $base = "https://github.com/godotengine/godot/releases/download/$GodotVersion-stable"
    $zip = Join-Path $GodotDir $zipName
    $sums = Join-Path $GodotDir "SHA512-SUMS.txt"
    Write-Host "Downloading $base/$zipName"
    Invoke-WebRequest "$base/$zipName" -OutFile $zip -UseBasicParsing
    Invoke-WebRequest "$base/SHA512-SUMS.txt" -OutFile $sums -UseBasicParsing
    $line = Get-Content $sums | Where-Object { $_ -match [regex]::Escape($zipName) + "$" } | Select-Object -First 1
    if ($null -eq $line) { Fail "SHA512-SUMS.txt has no line for $zipName" }
    $want = ($line -split "\s+")[0].ToUpper()
    $got = (Get-FileHash $zip -Algorithm SHA512).Hash.ToUpper()
    if ($want -ne $got) { Remove-Item $zip; Fail "The Godot download does not match its SHA-512: removed" }
    Write-Host "SHA-512 checked"
    Expand-Archive $zip $GodotDir -Force
    Remove-Item $zip, $sums
}
if (-not (Test-Path $GodotConsole)) { Fail "No $GodotConsole after unpacking" }

# --- 3. godot-cpp (the native module's Godot bindings) ---
Step "godot-cpp"
$cppDir = Join-Path $Root "native\godot-cpp"
if (Test-Path (Join-Path $cppDir "CMakeLists.txt")) {
    Write-Host "Already in native\godot-cpp"
} elseif ((Get-Command git -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path $Root ".git"))) {
    git -C $Root submodule update --init native/godot-cpp
    if ($LASTEXITCODE -ne 0) { Fail "git submodule update failed" }
} else {
    $zip = Join-Path $Root "native\godot-cpp.zip"
    Write-Host "Downloading godot-cpp $GodotCppCommit"
    Invoke-WebRequest "https://github.com/godotengine/godot-cpp/archive/$GodotCppCommit.zip" -OutFile $zip -UseBasicParsing
    $unpack = Join-Path $Root "native\godot-cpp-unpack"
    Expand-Archive $zip $unpack -Force
    if (Test-Path $cppDir) { Remove-Item $cppDir -Recurse -Force }   # an empty submodule folder
    Move-Item (Join-Path $unpack "godot-cpp-$GodotCppCommit") $cppDir
    Remove-Item $zip
    Remove-Item $unpack -Recurse -Force
}

# --- 4. the build tools: Visual Studio's C++ tools and CMake ---
Step "Build tools"
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
function Find-VS {
    if (-not (Test-Path $vswhere)) { return $null }
    $path = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($path) { return ($path | Select-Object -First 1) }
    return $null
}
$needBuild = $Rebuild -or -not (Test-Path $Library)
if ($needBuild) {
    $vs = Find-VS
    if ($null -eq $vs) {
        Write-Host "No Visual Studio with the C++ tools (MSVC) found." -ForegroundColor Yellow
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Fail "Install Visual Studio 2022 Build Tools with 'Desktop development with C++', then run setup again." }
        if (-not (Ask "Install Visual Studio 2022 Build Tools (C++, about 6 GB) with winget now?")) { Fail "The native module needs a C++ compiler: run setup again once it is installed." }
        winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-package-agreements --accept-source-agreements `
            --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
        $vs = Find-VS
        if ($null -eq $vs) { Fail "The C++ tools are still not found: run setup again after the installer has finished." }
    }
    Write-Host "Visual Studio: $vs"
    $cmake = (Get-Command cmake -ErrorAction SilentlyContinue).Source
    if (-not $cmake) {
        $bundled = Join-Path $vs "Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
        if (Test-Path $bundled) { $cmake = $bundled }
    }
    if (-not $cmake) {
        if (-not (Ask "CMake is missing. Install it with winget now?")) { Fail "Install CMake 3.17 or later, then run setup again." }
        winget install --id Kitware.CMake -e --accept-package-agreements --accept-source-agreements
        $cmake = Join-Path $env:ProgramFiles "CMake\bin\cmake.exe"
        if (-not (Test-Path $cmake)) { Fail "CMake is still not found: run setup again in a new window." }
    }
    Write-Host "CMake: $cmake"

    # --- 5. the native module ---
    Step "Building the native module (a few minutes the first time)"
    & $cmake -S (Join-Path $Root "native") -B (Join-Path $Root "native\build")
    if ($LASTEXITCODE -ne 0) { Fail "cmake configure failed" }
    & $cmake --build (Join-Path $Root "native\build") --config Release --parallel
    if ($LASTEXITCODE -ne 0) { Fail "cmake build failed" }
} else {
    Step "Native module"
    Write-Host "Already built (use -Rebuild to build it again)"
}
if (-not (Test-Path $Library)) { Fail "No $Library after the build" }

# --- 6. the project's import ---
Step "Importing the project"
& $GodotConsole --headless --path $Root --import 2>&1 | Out-Null
Write-Host "Done"

# --- 7. the launcher ---
Step "start-game.cmd"
$launcher = Join-Path $Root "start-game.cmd"
@(
    "@echo off",
    "rem Written by setup.ps1: starts the game with your game folder.",
    "start """" ""%~dp0tools\godot\Godot_v$GodotVersion-stable_win64.exe"" --path ""%~dp0."" -- --game=""$GameDir"""
) | Set-Content -Path $launcher -Encoding ASCII
Write-Host "Start the game with start-game.cmd (double-click)."

if (-not $NoLaunch) {
    Step "Starting the game"
    Start-Process -FilePath $launcher -WorkingDirectory $Root
}
