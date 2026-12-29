# One Windows version for the executable, Dart defines, installer and ZIPs.
[CmdletBinding()]
param([string] $Tag = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$gitRoot = git -C $root rev-parse --show-toplevel
if ($LASTEXITCODE -or !$gitRoot -or
    ([IO.Path]::GetFullPath($gitRoot)) -ine
    ([IO.Path]::GetFullPath($root))) {
    throw 'Build only from the verified clean PiliDesk Git repository, not a nested checkout.'
}
if ((git -C $root rev-parse --is-shallow-repository) -cne 'false') {
    throw 'Full Git history required. Use git clone or git fetch --unshallow --tags.'
}
$name = (Get-Content "$root/windows/version.txt" -Raw).Trim()
if ($name -notmatch '^\d+\.\d+\.\d+$' -or @($name.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count) {
    throw 'Invalid Windows version'
}
$commit = git -C $root rev-parse HEAD
# Continue build numbering above the last validated private upstream-based RC.
# This offset is required in the clean source repository with fresh Git history.
$baseText = (Get-Content "$root/windows/build-base.txt" -Raw).Trim()
if ($baseText -notmatch '^\d{1,5}$' -or [int]$baseText -gt 65534) {
    throw 'Invalid Windows build-number baseline'
}
$number = [int]$baseText + [int](git -C $root rev-list --count HEAD)
$time = [long](git -C $root show -s --format=%ct HEAD)
if ($commit -notmatch '^[0-9a-f]{40}$' -or $number -lt 1 -or $number -gt 65535 -or $time -lt 1) {
    throw 'Invalid Git version metadata'
}
if ($env:GITHUB_REF_TYPE -eq 'tag') {
    if ($Tag -and $Tag -cne $env:GITHUB_REF_NAME) { throw 'Mismatched CI tag' }
    $Tag = $env:GITHUB_REF_NAME
}
$changes = @(git -C $root status --porcelain=v1 --untracked-files=normal)
if ($LASTEXITCODE) { throw 'Unable to verify Git working tree' }
if ($Tag) {
    $candidate = Get-Content -LiteralPath "$root/tool/windows_native_candidate.json" -Raw | ConvertFrom-Json -AsHashtable
    if (!$candidate.ContainsKey('approved_to_ship') -or
        $candidate['approved_to_ship'] -isnot [bool] -or
        !$candidate['approved_to_ship']) {
        throw 'Tagged packages require approved_to_ship=true after native distribution and release acceptance.'
    }
    if ($Tag -cne "v$name" -or (git -C $root rev-parse --verify "refs/tags/$Tag^{commit}") -cne $commit) {
        throw 'The requested tag must match windows/version.txt and point to HEAD.'
    }
    if ($changes.Count) { throw 'Tagged packages require a clean Git working tree.' }
}
[ordered]@{
    'pili.name' = $name
    'pili.code' = $number
    'pili.hash' = $commit
    'pili.time' = $time
    'pili.tag' = $Tag
    'pili.runtime' = 'R5'
    'pili.dirty' = $changes.Count -ne 0
}
