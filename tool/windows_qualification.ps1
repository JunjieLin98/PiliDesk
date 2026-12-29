# Private qualification on a public repository: publish ciphertext, never runnable files.
[CmdletBinding()]
param([AllowEmptyString()][string]$RecipientBase64 = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $root 'dist'
$sealed = Join-Path $dist 'PiliDesk-qualification.cms'
$receipt = "$sealed.sha256"
if ((Test-Path -LiteralPath $sealed) -or (Test-Path -LiteralPath $receipt)) {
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
$setup = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_setup.exe')
$portable = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_portable.zip')
$checksums = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_SHA256SUMS.txt')
if ($setup.Count -ne 1 -or $portable.Count -ne 1 -or $checksums.Count -ne 1) { throw 'Expected exactly one versioned package pair and checksum manifest.' }
$prefix = $setup[0].Name -creplace '_setup\.exe$', ''
if ($portable[0].Name -cne "${prefix}_portable.zip" -or $checksums[0].Name -cne "${prefix}_SHA256SUMS.txt") { throw 'Mixed package versions.' }
$git = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
$gitRoot = Split-Path (Split-Path $git -Parent) -Parent
$openssl = Join-Path $gitRoot 'mingw64/bin/openssl.exe'
if (!(Test-Path -LiteralPath $openssl -PathType Leaf)) { throw 'Expected Git for Windows OpenSSL on the build host.' }
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-qualification-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
$certificate = Join-Path $scratch 'recipient.pem'
$archive = Join-Path $scratch 'unsigned-qualification.zip'
$encrypted = Join-Path $scratch 'qualification.cms'
try {
    [IO.File]::WriteAllBytes($certificate, $der)
    & $openssl x509 -in $certificate -noout -checkend 0
    if ($LASTEXITCODE) { throw 'Invalid or expired recipient certificate.' }
    Compress-Archive -LiteralPath @($setup[0].FullName, $portable[0].FullName, $checksums[0].FullName) -DestinationPath $archive -CompressionLevel Fastest
    # Standard CMS AuthEnvelopedData: authenticated content, RSA-OAEP key transport.
    & $openssl cms -encrypt -binary -aes-256-gcm -recip $certificate -keyopt rsa_padding_mode:oaep -keyopt rsa_oaep_md:sha256 -in $archive -outform DER -out $encrypted
    if ($LASTEXITCODE -or !(Test-Path -LiteralPath $encrypted -PathType Leaf)) { throw 'Qualification envelope encryption failed.' }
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
