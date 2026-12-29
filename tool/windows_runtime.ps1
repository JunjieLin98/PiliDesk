# Postprocess only a freshly built PiliDesk release bundle. Never change system directories.
[CmdletBinding()]
param([Parameter(Mandatory)] [string] $Bundle)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$directory = (Resolve-Path -LiteralPath $Bundle).Path
$build = Join-Path $root 'build\windows\x64\runner\Release'
$fixture = Join-Path $root '.pilidesk\qa-native-runtime\Release'
if ($directory -ine $build -and $directory -ine $fixture) { throw "Unexpected runtime bundle path: $directory" }
if ((Get-Item -LiteralPath (Join-Path $directory 'PiliDesk.exe')).VersionInfo.ProductName -cne 'PiliDesk') {
    throw 'Expected PiliDesk release binary'
}
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = (& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1)
if ($LASTEXITCODE -or !$vs) { throw 'Unable to locate supported MSVC build tools' }
$toolset = Get-ChildItem -LiteralPath (Join-Path $vs 'VC\Tools\MSVC') -Directory |
    Where-Object { $_.Name -as [version] } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
$dump = Join-Path $toolset.FullName 'bin\Hostx64\x64\dumpbin.exe'
if (!(Test-Path -LiteralPath $dump -PathType Leaf)) { throw 'Missing x64 dumpbin' }
$zlib = Join-Path $directory 'zlib.dll'
# The pinned ANGLE archive contains a debug zlib DLL unused by the Windows
# x64 payload. Do not distribute debug CRT or remove a DLL if referenced.
if (Test-Path -LiteralPath $zlib) {
    foreach ($file in Get-ChildItem -LiteralPath $directory -File | Where-Object { $_.Extension -in '.exe','.dll' -and $_.Name -ine 'zlib.dll' }) {
        $imports = & $dump /dependents $file.FullName
        if ($LASTEXITCODE) { throw "Cannot inspect $($file.Name)" }
        if ($imports -match '^\s+zlib\.dll\s*$') { throw "zlib.dll required by $($file.Name)" }
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        if ([Text.Encoding]::ASCII.GetString($bytes).IndexOf('zlib.dll',[StringComparison]::OrdinalIgnoreCase) -ge 0 -or
            [Text.Encoding]::Unicode.GetString($bytes).IndexOf('zlib.dll',[StringComparison]::OrdinalIgnoreCase) -ge 0) {
            throw "Possible dynamic zlib.dll reference in $($file.Name)"
        }
    }
    Remove-Item -LiteralPath $zlib
}
$redist = Get-ChildItem -LiteralPath (Join-Path $vs 'VC\Redist\MSVC') -Directory |
    Where-Object { $_.Name -as [version] } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
$crt = Get-ChildItem -LiteralPath (Join-Path $redist.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'vcruntime140.dll') } | Select-Object -First 1
if (!$crt) { throw 'Missing x64 MSVC redistributable folder' }
$d3d = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Redist\D3D\x64\d3dcompiler_47.dll'
$source = @(
    @{ File = $d3d; Origin = 'Microsoft Windows SDK Redist D3D x64' }
    foreach ($name in 'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll') {
        @{ File = (Join-Path $crt.FullName $name); Origin = 'Microsoft Visual C++ x64 redistributable' }
    }
)
$manifest = foreach ($item in $source) {
    $file = Get-Item -LiteralPath $item.File
    $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') {
        throw "Microsoft redistributable signature invalid: $($file.Name)"
    }
    $target = Join-Path $directory $file.Name
    Copy-Item -LiteralPath $file.FullName -Destination $target -Force
    $sha = (Get-FileHash -LiteralPath $file.FullName).Hash
    if ((Get-FileHash -LiteralPath $target).Hash -ne $sha) { throw "Copy verification failed: $($file.Name)" }
    [ordered]@{ file = $file.Name; origin = $item.Origin; version = $file.VersionInfo.FileVersion.Trim(); sha256 = $sha; publisher = 'Microsoft Corporation' }
}
# Ensure no release executable imports debug redistributables.
foreach ($file in Get-ChildItem -LiteralPath $directory -File | Where-Object Extension -in '.exe','.dll') {
    $imports = & $dump /dependents $file.FullName
    if ($LASTEXITCODE) { throw "Cannot inspect $($file.Name)" }
    if ($imports -match '^\s+(VCRUNTIME\d+(?:_\d+)?D|MSVCP\d+(?:_\d+)?D|ucrtbased)\.dll\s*$') {
        throw "Debug runtime imported by $($file.Name)"
    }
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $directory 'WINDOWS_RUNTIME.json') -Encoding utf8
Write-Host 'PASS Windows runtime: verified Microsoft SDK/VC redistributables; no debug CRT; unused zlib omitted'
