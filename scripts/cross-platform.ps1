# Run from the project root on Windows after moon build --target js.
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'This fixture requires a Windows target host.' }
$root = (Get-Location).Path
$proof = Join-Path $root ('_build/case-proof-' + [guid]::NewGuid().ToString('N'))
$target = Join-Path $proof 'windows-target'
New-Item -ItemType Directory -Path $proof, $target | Out-Null

$createAndMove = @'
set -eu
mkdir /tmp/source
printf 'UPPER Linux original\n' > /tmp/source/Report.pdf
printf 'lower Linux original\n' > /tmp/source/report.pdf
test "$(find /tmp/source -type f | wc -l)" -eq 2
uname -s
sha256sum /tmp/source/* > /proof/linux-sha256.txt
node /work/bin/moonmovecheck.cjs scan /tmp/source /proof/inventory.json
node /work/bin/moonmovecheck.cjs plan /proof/inventory.json windows /proof/draft.json
node /work/bin/moonmovecheck.cjs approve /proof/draft.json /proof/approved.json
node /work/bin/moonmovecheck.cjs repair /proof/approved.json /tmp/source /proof/windows-target
'@
docker run --rm --mount "type=bind,source=$root,target=/work,readonly" `
  --mount "type=bind,source=$proof,target=/proof" `
  'node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8' `
  sh -c ($createAndMove -replace "`r", '')
if ($LASTEXITCODE) { throw 'Linux fixture failed.' }

$caseInfo = fsutil file queryCaseSensitiveInfo $target
if ($LASTEXITCODE) { throw 'Could not inspect the target directory.' }
Write-Output $caseInfo
$caseProbe = Join-Path $target 'REPORT.PDF'
if (-not (Test-Path -LiteralPath $caseProbe)) { throw 'Target directory distinguishes case.' }

$approved = Join-Path $proof 'approved.json'
$report = node bin/moonmovecheck.cjs verify $approved $target --html (Join-Path $proof 'report.html')
if ($LASTEXITCODE -or ($report | ConvertFrom-Json).matched -ne 2) { throw 'Windows verification failed.' }
$sourceHashes = @{}
Get-Content (Join-Path $proof 'linux-sha256.txt') | ForEach-Object {
    $digest, $file = $_ -split '\s+', 2
    # Distinguish the Linux paths with case-sensitive comparisons.
    if ($file -ceq '/tmp/source/Report.pdf') { $sourceHashes['upper'] = $digest }
    if ($file -ceq '/tmp/source/report.pdf') { $sourceHashes['lower'] = $digest }
}
if ((Get-FileHash (Join-Path $target 'Report.pdf')).Hash -ine $sourceHashes['upper'] -or
    (Get-FileHash (Join-Path $target 'report-2.pdf')).Hash -ine $sourceHashes['lower']) {
    throw 'Windows Get-FileHash disagrees with Linux sha256sum.'
}
Write-Output 'Linux-to-Windows fixture passed: both approved paths and independent SHA-256 digests match.'
Write-Output $proof
