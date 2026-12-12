param(
    [ValidateSet('rc1', 'rc2')][string] $Toolchain = 'rc2',
    [string] $Destination = (Join-Path ([IO.Path]::GetTempPath()) "moonbit-$Toolchain")
)

$ErrorActionPreference = 'Stop'
$version = if ($Toolchain -eq 'rc1') { '1.0.0-rc1%2B3c0520448' } else { '1.0.0-rc2%2Bca74ebe6d' }
$base = 'https://cli.moonbitlang.com'
if ($IsWindows) {
    $bundle = 'moonbit-windows-x86_64.zip'
    $core = "core-$version.zip"
    if ($Toolchain -eq 'rc1') {
        $bundleHash = '6f2d0b32a2327decbcee14b39bd037c831ab055b6faf5bb9d1afe5db28fda0ab'
        $coreHash = '77e1b9c73a9aba7bfa7a5c06687ba7ab2335305c8328e168bdc25d9f6237a08c'
    } else {
        $bundleHash = '013bff21cc02fe9e88136a7fdc0411bdbe5955e40f6a0cb093643fd3d3d849ae'
        $coreHash = 'bec6d79ccd6a3c70992c0de346d52f9eb85f068e7ffacc0de62db36bd28fcecf'
    }
} else {
    $bundle = 'moonbit-linux-x86_64.tar.gz'
    $core = "core-$version.tar.gz"
    if ($Toolchain -eq 'rc1') {
        $bundleHash = '113527a9037fe12e463e6ac1e7698116bf703730243096328e4ac7e2774307c0'
        $coreHash = 'a3f7d82f1195e28ad9aad7b9b8b4cbca490cbf8146b306a376ea3beba4173751'
    } else {
        $bundleHash = 'bfc70b6806cc3f4bee8a15ef5ead4b74f152982801168cee663de4cc77d2d4ca'
        $coreHash = '34512ac4ba2847b4c372424dd068baf82a862a7c103bedac259f5b977cff8b64'
    }
}

$install = New-Item -ItemType Directory -Path $Destination
$library = New-Item -ItemType Directory -Path (Join-Path $install 'lib')
function Extract-MoonArchive($Url, $Expected, $File, $Output) {
    curl -fsSL --retry 2 --retry-all-errors $Url -o $File
    if ($LASTEXITCODE -or (Get-FileHash -LiteralPath $File).Hash -ine $Expected) {
        throw "MoonBit archive checksum mismatch: $File"
    }
    if ($IsWindows) {
        Expand-Archive -LiteralPath $File -DestinationPath $Output -Force
    } else {
        tar -xzf $File -C $Output
        if ($LASTEXITCODE) { throw "Failed to extract $File" }
    }
    Remove-Item -LiteralPath $File
}
Extract-MoonArchive "$base/binaries/$version/$bundle" $bundleHash (Join-Path $install $bundle) $install
Extract-MoonArchive "$base/cores/$core" $coreHash (Join-Path $install $core) $library
$bin = Join-Path $install 'bin'
if (-not $IsWindows) {
    $binaries = (Get-ChildItem -LiteralPath $bin -File).FullName
    chmod +x -- @binaries
    if ($LASTEXITCODE) { throw 'Could not make the toolchain binaries executable.' }
}
$env:MOON_HOME = $install.FullName
$env:PATH = $bin + [IO.Path]::PathSeparator + $env:PATH
moon -C (Join-Path $library 'core') bundle --target js
if ($LASTEXITCODE) { throw 'Failed to bundle the JS core.' }
if ($env:GITHUB_PATH) { Add-Content -LiteralPath $env:GITHUB_PATH -Value $bin }
if ($env:GITHUB_ENV) { Add-Content -LiteralPath $env:GITHUB_ENV -Value "MOON_HOME=$($install.FullName)" }
