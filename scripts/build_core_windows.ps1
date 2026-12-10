# Build softphone_core.dll for Windows x64 (MSVC).
#
# Prerequisites: Visual Studio 2022 or newer (Desktop C++; CMake picks the newest), CMake 3.18+, Git, and
# vcpkg (https://github.com/microsoft/vcpkg, MIT) for OpenSSL.
#
#   $env:VCPKG_ROOT = "C:\src\vcpkg"
#   powershell -ExecutionPolicy Bypass -File scripts\build_core_windows.ps1
#
# Output: app\windows\runner\native\softphone_core.dll
$ErrorActionPreference = "Stop"

$Root = Resolve-Path "$PSScriptRoot\.."
$Src  = "$Root\build\src"
$Out  = "$Root\build\windows-x64"
$Prefix = "$Out\prefix"

# --- read pinned versions from deps.env --------------------------------------
$deps = @{}
Get-Content "$Root\scripts\deps.env" | ForEach-Object {
  if ($_ -match '^\s*([A-Z_]+)=([^#\s]+)') { $deps[$Matches[1]] = $Matches[2].Trim('"') }
}
$Modules = ($deps["BARESIP_MODULES_COMMON"] -replace '"', '') + ";wasapi"

function Fetch($name, $repo, $tag) {
  if (-not (Test-Path "$Src\$name\.git")) {
    Write-Host "==> fetch $name $tag" -ForegroundColor Cyan
    git -c advice.detachedHead=false clone -q --depth 1 -b $tag $repo "$Src\$name"
    if ($LASTEXITCODE) { throw "git clone $name failed" }
  }
}

function CMakeBuild($name, $srcDir, [string[]]$extra, [switch]$NoInstall, $target) {
  Write-Host "==> $name" -ForegroundColor Cyan
  $b = "$Out\$name"
  cmake -S $srcDir -B $b -A x64 `
    "-DCMAKE_INSTALL_PREFIX=$Prefix" "-DCMAKE_PREFIX_PATH=$Prefix;$Vcpkg" `
    "-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded`$<`$<CONFIG:Debug>:Debug>DLL" @extra
  if ($LASTEXITCODE) { throw "configure $name failed" }
  if ($target) { cmake --build $b --config Release --target $target -- /m }
  else         { cmake --build $b --config Release -- /m }
  if ($LASTEXITCODE) { throw "build $name failed" }
  if (-not $NoInstall) { cmake --install $b --config Release | Out-Null }
}

if (-not $env:VCPKG_ROOT) { throw "Set VCPKG_ROOT to your vcpkg checkout" }
New-Item -ItemType Directory -Force -Path $Src, $Out | Out-Null

Write-Host "==> vcpkg: openssl (x64-windows-static-md)" -ForegroundColor Cyan
& "$env:VCPKG_ROOT\vcpkg.exe" install openssl:x64-windows-static-md
if ($LASTEXITCODE) { throw "vcpkg install openssl failed" }
$Vcpkg = "$env:VCPKG_ROOT\installed\x64-windows-static-md"

Fetch opus    $deps["OPUS_REPO"]    $deps["OPUS_VERSION"]
Fetch re      $deps["RE_REPO"]      $deps["RE_VERSION"]
Fetch baresip $deps["BARESIP_REPO"] $deps["BARESIP_VERSION"]

$ssl = @("-DOPENSSL_ROOT_DIR=$Vcpkg", "-DOPENSSL_USE_STATIC_LIBS=ON")

CMakeBuild opus "$Src\opus" @("-DOPUS_BUILD_SHARED_LIBRARY=OFF",
  "-DOPUS_BUILD_TESTING=OFF", "-DOPUS_BUILD_PROGRAMS=OFF")

CMakeBuild re "$Src\re" ($ssl + @("-DLIBRE_BUILD_SHARED=OFF",
  "-DLIBRE_BUILD_STATIC=ON", "-DUSE_BFCP=OFF", "-DUSE_RTMP=OFF", "-DUSE_PCP=OFF"))

CMakeBuild baresip "$Src\baresip" ($ssl + @("-DSTATIC=ON",
  "-DOPUS_HINTS=$Prefix", "-DMODULES=$Modules")) -NoInstall -target baresip

CMakeBuild core "$Root\core" ($ssl + @("-DSP_SHARED=ON",
  "-DBARESIP_BUILD_DIR=$Out\baresip\Release", "-DBARESIP_SOURCE_DIR=$Src\baresip",
  "-DSP_BUILD_TESTS=OFF")) -NoInstall

$dst = "$Root\app\windows\runner\native"
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item "$Out\core\Release\softphone_core.dll" $dst -Force
Write-Host "==> done: $dst\softphone_core.dll" -ForegroundColor Green
