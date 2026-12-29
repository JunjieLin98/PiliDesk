# Private qualification on a public repository: publish ciphertext, never runnable files.
[CmdletBinding()]
param([AllowEmptyString()][string]$RecipientBase64 = '', [switch]$Preflight)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root 'dist'
$sealed = Join-Path $dist 'PiliDesk-qualification.cms'
$receipt = "$sealed.sha256"
if (!$Preflight -and ((Test-Path -LiteralPath $sealed) -or (Test-Path -LiteralPath $receipt))) {
    throw 'Qualification envelope already exists; use a fresh output directory.'
}
if ([string]::IsNullOrWhiteSpace($RecipientBase64)) {
    Write-Host 'No recipient supplied. Qualification publishes reports and hashes only.'
    return
}
if ($RecipientBase64.Length -gt 16384) { throw 'Recipient certificate exceeds limit.' }
$der = [Convert]::FromBase64String($RecipientBase64)
$certText = [Text.Encoding]::ASCII.GetString($der)
if ($certText -cnotmatch '\A-----BEGIN CERTIFICATE-----\r?\n(?:[A-Za-z0-9+/=]+\r?\n)+-----END CERTIFICATE-----\r?\n?\z') {
    throw 'Expected exactly one public PEM certificate, never a private key.'
}

# Hosted image installs its checksum-verified OpenSSL independently from Git.
# Do not rely on PATH or the layout of Git for Windows on hosted runners.
$isHosted = $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted'
if ($isHosted) {
    $programFiles64 = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
    $openssl = Join-Path $programFiles64 'OpenSSL/bin/openssl.exe'
    $origin = 'GitHub-hosted image OpenSSL'
} else {
    $git = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
    $gitRoot = Split-Path (Split-Path $git -Parent) -Parent
    $openssl = Join-Path $gitRoot 'mingw64/bin/openssl.exe'
    $origin = 'local Git for Windows OpenSSL'
}
if (!(Test-Path -LiteralPath $openssl -PathType Leaf)) { throw "Expected $origin at the verified installation path." }
$file = Get-Item -LiteralPath $openssl
if ($file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected OpenSSL executable reparse point.' }
$openssl = $file.FullName
$version = (& $openssl version | Out-String).Trim()
if ($LASTEXITCODE -or $version -notmatch '^OpenSSL 3\.\d+\.\d+\b') { throw 'Expected OpenSSL 3.x at the approved installation location.' }
$toolHash = (Get-FileHash -LiteralPath $openssl -Algorithm SHA256).Hash
Write-Host "Verified $origin ($version); SHA-256 $toolHash"

if (!$Preflight) {
    $setup = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_setup.exe')
    $portable = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_portable.zip')
    $checksums = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_SHA256SUMS.txt')
    if ($setup.Count -ne 1 -or $portable.Count -ne 1 -or $checksums.Count -ne 1) { throw 'Expected exactly one versioned package pair and checksum manifest.' }
    $prefix = $setup[0].Name -creplace '_setup\.exe$', ''
    if ($portable[0].Name -cne "${prefix}_portable.zip" -or $checksums[0].Name -cne "${prefix}_SHA256SUMS.txt") { throw 'Mixed package versions.' }
}
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-qualification-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
$certificate = Join-Path $scratch 'recipient.pem'
$archive = Join-Path $scratch 'unsigned-qualification.zip'
$encrypted = Join-Path $scratch 'qualification.cms'
try {
    [IO.File]::WriteAllBytes($certificate, $der)
    & $openssl x509 -in $certificate -noout -checkend 0
    if ($LASTEXITCODE) { throw 'Invalid or expired recipient certificate.' }
    if ($Preflight) {
        # Exercise the real provider, recipient key and algorithms before the
        # expensive native build; this fixture contains no application files.
        [IO.File]::WriteAllText($archive, 'PiliDesk qualification preflight')
    } else {
        Compress-Archive -LiteralPath @($setup[0].FullName, $portable[0].FullName, $checksums[0].FullName) -DestinationPath $archive -CompressionLevel Fastest
    }
    # Standard CMS AuthEnvelopedData: authenticated content, RSA-OAEP key transport.
    & $openssl cms -encrypt -binary -aes-256-gcm -recip $certificate -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256 -in $archive -outform DER -out $encrypted
    if ($LASTEXITCODE -or !(Test-Path -LiteralPath $encrypted -PathType Leaf) -or (Get-Item -LiteralPath $encrypted).Length -le 0) { throw 'Qualification envelope encryption failed.' }
    & $openssl cms -cmsout -inform DER -in $encrypted -noout
    if ($LASTEXITCODE) { throw 'Invalid qualification CMS envelope.' }
    if ($Preflight) {
        Write-Host 'PASS authenticated CMS qualification preflight; no package created or uploaded.'
        return
    }
    Move-Item -LiteralPath $encrypted -Destination $sealed
    $digest = (Get-FileHash -LiteralPath $sealed -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath $receipt -Value "$digest  PiliDesk-qualification.cms" -Encoding ascii
    Write-Host 'PASS authenticated CMS qualification envelope; only ciphertext is eligible for upload.'
} finally {
    # These are the three exact files created in our unique scratch directory.
    foreach ($file in @($certificate, $archive, $encrypted)) {
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
    }
    [IO.Directory]::Delete($scratch, $false)
}
