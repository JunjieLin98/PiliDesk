# No network, native build, installation or existing archive access.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../tool/windows_verified_download.ps1')
$root = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-archive-fixture-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
function Assert-Equal($Actual, $Expected, [string]$Label) {
    if ($Actual -cne $Expected) { throw "Fixture failed: $Label" }
}
try {
    $known = Join-Path $root 'known.bin'
    $archive = Join-Path $root 'archive.zip'
    [IO.File]::WriteAllText($known, 'valid pinned payload')
    $hash = (Get-FileHash -LiteralPath $known -Algorithm SHA256).Hash
    [IO.File]::WriteAllText($archive, 'damaged cache')
    $before = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    $failed = $false
    try {
        Get-PiliVerifiedArchive -Destination $archive -ExpectedSha256 $hash -Fetch {
            param($candidate)
            [IO.File]::WriteAllText($candidate, 'bad candidate')
        }
    } catch { $failed = $true }
    if (!$failed) { throw 'Unverified candidate accepted' }
    Assert-Equal (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash $before 'existing cache preserved'
    $failed = $false
    try {
        Get-PiliVerifiedArchive -Destination $archive -ExpectedSha256 $hash -Fetch {
            param($candidate)
            [IO.File]::WriteAllText($candidate, 'interrupted transfer')
            throw 'fixture interruption'
        }
    } catch { $failed = $true }
    if (!$failed) { throw 'Interrupted candidate accepted' }
    Assert-Equal (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash $before 'interrupted cache preserved'
    Get-PiliVerifiedArchive -Destination $archive -ExpectedSha256 $hash -Fetch {
        param($candidate)
        Copy-Item -LiteralPath $known -Destination $candidate
    }
    Assert-Equal (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash $hash 'verified candidate promoted'
    Get-PiliVerifiedArchive -Destination $archive -ExpectedSha256 $hash -Fetch {
        throw 'valid cached archive must avoid fetching'
    }
    Assert-Equal @(Get-ChildItem -LiteralPath $root -File -Filter '.archive-candidate-*').Count 0 'owned staging cleaned'
    Write-Host 'PASS verified offline archive staging, failed and interrupted downloads, cache reuse'
} finally {
    foreach ($file in @('known.bin','archive.zip')) {
        $fixture = Join-Path $root $file
        if (Test-Path -LiteralPath $fixture -PathType Leaf) { Remove-Item -LiteralPath $fixture -Force }
    }
    # Only an empty newly-owned fixture directory may be removed.
    if (Test-Path -LiteralPath $root -PathType Container) { Remove-Item -LiteralPath $root }
}
