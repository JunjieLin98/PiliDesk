# Verify the same compiler used by the Windows candidate. Installation is
# opt-in and limited to ephemeral GitHub-hosted Windows runners.
[CmdletBinding()]
param([switch]$ProvisionCI)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dir = Join-Path $root '.pilidesk/tools/inno'
$portable = Join-Path $dir 'portable'
$installer = Join-Path $dir 'innosetup-6.7.4.exe'
$compiler = Join-Path $portable 'ISCC.exe'
function Assert-PiliInno([string]$File, [string]$Digest) {
    if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ine $Digest) {
        throw "Unexpected Inno Setup payload: $File"
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $File
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|, )CN=Pyrsys B\.V\.(,|$)') {
        throw 'Expected the verified Inno Setup publisher.'
    }
}

if ($ProvisionCI) {
    if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_WORKSPACE -ine $root) {
        throw 'Automatic provisioning is restricted to a hosted Windows CI workspace.'
    }
    if (!(Test-Path -LiteralPath $compiler -PathType Leaf)) {
        if (Test-Path -LiteralPath $portable) { throw 'Unexpected partial Inno Setup folder.' }
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $url = 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe'
        curl.exe --proto '=https' --proto-redir '=https' -fLsS --retry 2 -o $installer $url
        if ($LASTEXITCODE) { throw 'Inno Setup fetch failed' }
        Assert-PiliInno $installer 'A549929319F9120716677C685535CA4671E4B937B5FDC87E2585F32D8EB30E8C'
        $options = @('/PORTABLE=1','/CURRENTUSER','/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-',('/DIR="{0}"' -f $portable))
        $result = Start-Process -FilePath $installer -WindowStyle Hidden -ArgumentList $options -Wait -PassThru
        if ($result.ExitCode) { throw "Inno Setup bootstrap failed: $($result.ExitCode)" }
    }
}

Assert-PiliInno $compiler 'F02FA0E5F237B47D7ED1EDAE9B991866EC94FE02AF61EB6A73E94F92FE8E0604'
if ((Get-FileHash -LiteralPath "$portable/ISCmplr.dll").Hash -ine '236555054ca65194c69544b4ef1d49ea345259745f5c4a2005aca7b5674e7cff') {
    throw 'Unexpected Inno Setup compiler library'
}
$env:Path = "$portable;$env:Path"
# windows_package.ps1 normally prefers a standard installation. If the
# runner image gains one, never silently use a different compiler.
$standard = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe'
if ($ProvisionCI -and (Test-Path -LiteralPath $standard)) {
    Assert-PiliInno $standard 'F02FA0E5F237B47D7ED1EDAE9B991866EC94FE02AF61EB6A73E94F92FE8E0604'
    if ((Get-FileHash -LiteralPath (Join-Path (Split-Path $standard -Parent) 'ISCmplr.dll')).Hash -ne
        (Get-FileHash -LiteralPath "$portable/ISCmplr.dll").Hash) { throw 'Conflicting preinstalled Inno Setup' }
}
Write-Host 'PASS verified Inno Setup 6.7.4 in the current process'
