$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$lockPath = Join-Path $root 'tool/windows_native_candidate.json'
$lock = Get-Content $lockPath -Raw | ConvertFrom-Json -AsHashtable
$excluded = @('d3dcompiler_47.dll','msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')
if (@($lock.app).Count -ne 16 -or @($lock.dlls.Keys).Count -ne 19 -or @($lock.app | Where-Object { $_ -in $excluded }).Count) {
    throw 'External-runtime package must contain exactly 35 app-local PE files and no bundled Microsoft runtime.'
}
Import-Module (Join-Path $root 'tool/windows_runtime_policy.psm1') -Force
$policy = Get-PiliRuntimePolicy -LockPath $lockPath
if ($policy.vcMinimum -ne '14.44.35211.0') { throw 'Unexpected prior verified floor.' }
$min = Get-PiliRuntimeMinimum -Policy $policy -ToolsetVersion '14.44.35207' -RedistVersions @('14.44.35211.0','14.44.35211.0','14.44.35211.0')
if ($min -ne '14.44.35211.0') { throw 'Known qualified runtime floor changed.' }
$higher = Get-PiliRuntimeMinimum -Policy $policy -ToolsetVersion '14.44.50000' -RedistVersions @('14.44.50001.0','14.44.50000.0','14.44.50000.0')
if ($higher -ne '14.44.50001.0') { throw 'Actual build toolchain requirement was not retained.' }
function Assert-Rejected([scriptblock]$action) {
    $accepted = $false
    try { & $action; $accepted = $true } catch {}
    if ($accepted) { throw 'Unsafe runtime input unexpectedly accepted.' }
}
foreach ($bad in '14.44.35211','14.44.65536.0','14.44.-1.0','15.1.1.0','junk','14.44.35211.0 extra') {
    Assert-Rejected { New-PiliRuntimeManifest -Policy $policy -Minimum $bad }
}
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-runtime-policy-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $bundle = Join-Path $scratch 'bundle'
    $quarantine = Join-Path $scratch 'quarantine'
    New-Item -ItemType Directory -Path $bundle | Out-Null
    $manifestPath = Join-Path $bundle 'WINDOWS_RUNTIME.json'
    $manifest = New-PiliRuntimeManifest -Policy $policy -Minimum $higher
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    $result = Read-PiliRuntimeManifest -Policy $policy -Path $manifestPath -ExpectedMinimum $higher
    if ($result.vcMinimum -ne $higher) { throw 'Runtime manifest lost minimum.' }
    Assert-Rejected { Read-PiliRuntimeManifest -Policy $policy -Path $manifestPath -ExpectedMinimum $min }
    $manifest.vcMinimum = '14.10.0.0'
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    Assert-Rejected { Read-PiliRuntimeManifest -Policy $policy -Path $manifestPath }
    $manifest = New-PiliRuntimeManifest -Policy $policy -Minimum $min
    $manifest.vcFiles = @('msvcp140.dll','vcruntime140.dll','anything.dll')
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    Assert-Rejected { Read-PiliRuntimeManifest -Policy $policy -Path $manifestPath }
    $manifest = New-PiliRuntimeManifest -Policy $policy -Minimum $min
    $manifest.windowsFiles = 'd3dcompiler_47.dll'
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    Assert-Rejected { Read-PiliRuntimeManifest -Policy $policy -Path $manifestPath }
    $manifest = New-PiliRuntimeManifest -Policy $policy -Minimum $min
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    Assert-PiliExternalRuntimeAbsent -Bundle $bundle -Policy $policy
    $runtime = Join-Path $bundle 'msvcp140.dll'
    [IO.File]::WriteAllText($runtime, 'fixture, not a real DLL')
    Assert-Rejected { Assert-PiliExternalRuntimeAbsent -Bundle $bundle -Policy $policy }
    $goodHash = (Get-FileHash -LiteralPath $runtime).Hash
    Assert-Rejected {
        Move-PiliExternalRuntime -Bundle $bundle -Policy $policy -Quarantine $quarantine -KnownHashes @{'msvcp140.dll'=@('0' * 64)}
    }
    if (!(Test-Path -LiteralPath $runtime)) { throw 'Unrecognized file removed.' }
    Move-PiliExternalRuntime -Bundle $bundle -Policy $policy -Quarantine $quarantine -KnownHashes @{'msvcp140.dll'=@($goodHash)}
    Assert-PiliExternalRuntimeAbsent -Bundle $bundle -Policy $policy
    if ((Get-FileHash -LiteralPath (Join-Path $quarantine 'msvcp140.dll')).Hash -ne $goodHash) { throw 'Quarantined file changed.' }
    $nested = New-Item -ItemType Directory -Path (Join-Path $bundle 'nested')
    [IO.File]::WriteAllText((Join-Path $nested.FullName 'VCRUNTIME140.DLL'), 'nested fixture')
    Assert-Rejected { Assert-PiliExternalRuntimeAbsent -Bundle $bundle -Policy $policy }
    Assert-Rejected { Move-PiliExternalRuntime -Bundle $bundle -Policy $policy -Quarantine (Join-Path $scratch 'nested-quarantine') -KnownHashes @{} }
    if (!(Test-Path -LiteralPath (Join-Path $nested.FullName 'VCRUNTIME140.DLL'))) { throw 'Nested forbidden file removed silently.' }
    Write-Host 'PASS external runtime manifest, numeric version, pinned quarantine, nested/unknown files rejected'
} finally {
    $base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if (!$resolved.StartsWith("$base\pilidesk-runtime-policy-", [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected fixture cleanup path.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
