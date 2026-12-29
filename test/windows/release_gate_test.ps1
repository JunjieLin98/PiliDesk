# Exercise the real metadata entry point in disposable, local-only Git repos.
$ErrorActionPreference = 'Stop'
$source = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$root = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-release-gate-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$previousRef = $env:GITHUB_REF_TYPE
$previousName = $env:GITHUB_REF_NAME
function New-Fixture([string]$Name,[string]$CandidateJson) {
    $fixture = Join-Path $root $Name
    New-Item -ItemType Directory -Path (Join-Path $fixture 'tool'), (Join-Path $fixture 'windows') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'tool/windows_metadata.ps1') -Destination "$fixture/tool/windows_metadata.ps1"
    Set-Content -LiteralPath "$fixture/tool/windows_native_candidate.json" -Value $CandidateJson -Encoding utf8
    Set-Content -LiteralPath "$fixture/windows/version.txt" -Value '0.1.0' -Encoding ascii
    Set-Content -LiteralPath "$fixture/windows/build-base.txt" -Value '5717' -Encoding ascii
    & git -C $fixture init --quiet --initial-branch=main
    if ($LASTEXITCODE) { throw 'Fixture Git init failed.' }
    & git -C $fixture add -- tool windows
    if ($LASTEXITCODE) { throw 'Fixture Git add failed.' }
    & git -C $fixture -c user.name='PiliDesk Fixture' -c user.email='fixture@example.invalid' -c commit.gpgsign=false commit --quiet -m 'Fixture'
    if ($LASTEXITCODE) { throw 'Fixture Git commit failed.' }
    & git -C $fixture -c tag.gpgsign=false tag v0.1.0
    if ($LASTEXITCODE) { throw 'Fixture Git tag failed.' }
    return $fixture
}
function Assert-Rejected([string]$Fixture) {
    try {
        & "$Fixture/tool/windows_metadata.ps1" -Tag v0.1.0 | Out-Null
        throw 'Unsafe tagged qualification was accepted.'
    } catch {
        if ($_.Exception.Message -notmatch 'approved_to_ship') { throw }
    }
}
try {
    Remove-Item Env:GITHUB_REF_TYPE, Env:GITHUB_REF_NAME -ErrorAction SilentlyContinue
    $blocked = New-Fixture 'blocked' '{"approved_to_ship":false}'
    $untagged = & "$blocked/tool/windows_metadata.ps1"
    if ($untagged['pili.tag'] -ne '' -or $untagged['pili.dirty'] -ne $false) { throw 'Untagged qualification should remain allowed.' }
    Write-Host 'PASS untagged qualification permitted while ship approval false'
    Assert-Rejected $blocked
    $wrongType = New-Fixture 'wrong-type' '{"approved_to_ship":"true"}'
    Assert-Rejected $wrongType
    $missing = New-Fixture 'missing' '{}'
    Assert-Rejected $missing
    $approved = New-Fixture 'approved' '{"approved_to_ship":true}'
    $tagged = & "$approved/tool/windows_metadata.ps1" -Tag v0.1.0
    if ($tagged['pili.tag'] -cne 'v0.1.0' -or $tagged['pili.dirty']) { throw 'Approved clean tagged fixture failed.' }
    Write-Host 'PASS strictly boolean ship flag, clean matching tag, missing/wrong flag rejected'
} finally {
    $env:GITHUB_REF_TYPE = $previousRef
    $env:GITHUB_REF_NAME = $previousName
    $resolved = (Resolve-Path -LiteralPath $root).Path
    if (!$resolved.StartsWith("$base\pilidesk-release-gate-", [StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing to clean unexpected fixture path.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
