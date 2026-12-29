# The caller owns the project-local archive path. Fetch into an isolated file,
# verify the exact pinned SHA-256, then promote only a verified candidate.
function Get-PiliVerifiedArchive {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256,
        [Parameter(Mandatory)][scriptblock]$Fetch
    )
    $Destination = [IO.Path]::GetFullPath($Destination)
    if (Test-Path -LiteralPath $Destination) {
        $existing = Get-Item -LiteralPath $Destination
        if ($existing.PSIsContainer -or $existing.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
            throw 'Archive cache is not an ordinary file.'
        }
        if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ieq $ExpectedSha256) {
            return
        }
    }
    $parent = Split-Path -Parent $Destination
    $candidate = Join-Path $parent ('.archive-candidate-' + [guid]::NewGuid().ToString('N'))
    try {
        & $Fetch $candidate
        if (!(Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw 'Archive download did not produce a candidate.'
        }
        $file = Get-Item -LiteralPath $candidate
        if ($file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint) -or
            (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ine $ExpectedSha256) {
            throw 'Archive candidate failed pinned SHA-256 verification.'
        }
        [IO.File]::Move($candidate, $Destination, $true)
        if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ine $ExpectedSha256) {
            throw 'Archive changed after verified promotion.'
        }
    } finally {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            Remove-Item -LiteralPath $candidate -Force
        }
    }
}
