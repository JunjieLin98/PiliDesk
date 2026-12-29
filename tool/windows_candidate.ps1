# Stage only verified media dependencies. The unmodified Flutter intermediate
# is never a packaging input. Run verification separately before archiving.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Bundle, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$local = Join-Path $root '.pilidesk'
$stage = Join-Path $local 'windows-r5'
$lockPath = Join-Path $PSScriptRoot 'windows_native_candidate.json'
$lock = Get-Content $lockPath -Raw | ConvertFrom-Json -AsHashtable
Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
$runtimePolicy = Get-PiliRuntimePolicy -LockPath $lockPath
$bundle = (Resolve-Path -LiteralPath $Bundle).Path
if ($lock.dlls.Count -ne 19 -or $lock.app.Count -ne 16 -or
    $lock.notices.Count -ne 61 -or $lock.app_notices.Count -ne 11) { throw 'Unexpected R5 inventory' }

function Test-PiliCandidateHash([string]$Path,[string]$Hash) {
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ine $Hash) { throw "Candidate hash mismatch: $Path" }
}
if (!$VerifyOnly) {
    if ($bundle -ine (Join-Path $root 'build\windows\x64\runner\Release') -or
        (Get-Item $bundle).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected build directory' }
    # This plugin also installs upstream libraries on every Flutter build.
    # Move its obsolete renderers out of the build and replace the media DLLs.
    $saved = Join-Path $local "plugin-intermediate/$([guid]::NewGuid())"
    foreach ($name in 'vk_swiftshader.dll','vulkan-1.dll') {
        $path = Join-Path $bundle $name
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            New-Item -ItemType Directory -Force -Path $saved | Out-Null
            Move-Item -LiteralPath $path -Destination $saved
        }
    }
    foreach ($name in $lock.dlls.Keys) {
        Test-PiliCandidateHash "$stage/bin/$name" $lock.dlls[$name]
        Copy-Item -LiteralPath "$stage/bin/$name" -Destination "$bundle/$name" -Force
    }
    foreach ($folder in 'app-notices','native-notices') {
        Copy-Item -LiteralPath "$stage/$folder" -Destination $bundle -Recurse -Force
    }
    Copy-Item -LiteralPath $lockPath -Destination "$bundle/WINDOWS_NATIVE.json" -Force
    Copy-Item -LiteralPath "$local/release.json" -Destination "$bundle/PILIDESK_BUILD.json" -Force
}
Test-PiliCandidateHash "$bundle/WINDOWS_NATIVE.json" (Get-FileHash $lockPath).Hash
Test-PiliCandidateHash "$bundle/PILIDESK_BUILD.json" (Get-FileHash "$local/release.json").Hash
Assert-PiliExternalRuntimeAbsent -Bundle $bundle -Policy $runtimePolicy
$expected = @($lock.app) + @($lock.dlls.Keys)
$actual = @(Get-ChildItem -LiteralPath $bundle -File -Recurse | Where-Object Extension -in '.exe','.dll' |
    ForEach-Object { [IO.Path]::GetRelativePath($bundle, $_.FullName) })
$diff = @(Compare-Object $expected $actual)
if ($diff.Count) {
    $missing = @($diff | Where-Object SideIndicator -eq '<=' | ForEach-Object InputObject)
    $unexpected = @($diff | Where-Object SideIndicator -eq '=>' | ForEach-Object InputObject)
    throw "Unexpected PE inventory (expected $($expected.Count), actual $($actual.Count)); missing: [$($missing -join ', ')]; unexpected: [$($unexpected -join ', ')]."
}
foreach ($name in $lock.dlls.Keys) { Test-PiliCandidateHash "$bundle/$name" $lock.dlls[$name] }
foreach ($name in $lock.app_runtime.Keys) { Test-PiliCandidateHash "$bundle/$name" $lock.app_runtime[$name] }
foreach ($folder in 'app-notices','native-notices') {
    $files = @(Get-ChildItem -LiteralPath "$bundle/$folder" -File -Recurse -Force |
        ForEach-Object { [IO.Path]::GetRelativePath("$bundle/$folder", $_.FullName).Replace('\','/') })
    $names = if ($folder -eq 'native-notices') { $lock.notices.Keys } else { @($lock.app_notices.Keys) + 'APP-NOTICES.json' }
    if (Compare-Object $names $files -CaseSensitive) { throw "Unexpected notice inventory: $folder" }
}
foreach ($name in $lock.notices.Keys) { Test-PiliCandidateHash "$bundle/native-notices/$name" $lock.notices[$name] }
foreach ($name in $lock.app_notices.Keys) { Test-PiliCandidateHash "$bundle/app-notices/$name" $lock.app_notices[$name] }
Test-PiliCandidateHash "$bundle/app-notices/APP-NOTICES.json" $lock.app_notices_hash
& python -B "$PSScriptRoot/windows_typography.py" (Join-Path $bundle 'data')
if ($LASTEXITCODE) { throw 'Windows font inventory check failed' }
& python -B "$PSScriptRoot/windows_paths.py" $bundle
if ($LASTEXITCODE) { throw 'Windows bundle workstation path check failed' }
Write-Host 'PASS R5: 35 app-local PE files, 19 media DLLs, Flutter/WebView2 pins, 61 native and 11 application notices'
