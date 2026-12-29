# Postprocess only a freshly built PiliDesk release bundle. Never change system directories.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Bundle,
    [switch] $RequireVS2022Enterprise,
    [switch] $VerifyFinalImports
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
Import-Module "$PSScriptRoot/windows_pe_import_policy.psm1" -Force
$policy = Get-PiliRuntimePolicy -LockPath "$PSScriptRoot/windows_native_candidate.json"
$directory = (Resolve-Path -LiteralPath $Bundle).Path
$build = Join-Path $root 'build\windows\x64\runner\Release'
$fixture = Join-Path $root '.pilidesk\qa-native-runtime\Release'
if ($directory -ine $build -and $directory -ine $fixture) { throw "Unexpected runtime bundle path: $directory" }
if ((Get-Item -LiteralPath (Join-Path $directory 'PiliDesk.exe')).VersionInfo.ProductName -cne 'PiliDesk') {
    throw 'Expected PiliDesk release binary'
}

function Normalize-WinPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    return [IO.Path]::GetFullPath($Path.Trim().Trim('"')).TrimEnd('\', '/')
}
function Test-IsUnderDir([string]$Child, [string]$Parent) {
    $c = Normalize-WinPath $Child
    $p = Normalize-WinPath $Parent
    return $c.StartsWith("$p\", [StringComparison]::OrdinalIgnoreCase)
}
function Read-CMakeCache([string]$Path) {
    $map = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^([A-Za-z0-9_]+):[^=]+=(.*)$') {
            $map[$Matches[1]] = $Matches[2].Trim()
        }
    }
    return $map
}
function Read-CMakeSetVars([string]$Path) {
    $map = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match '^\s*set\(\s*([A-Za-z0-9_]+)\s+"([^"]*)"\s*\)\s*$') {
            $map[$Matches[1]] = $Matches[2]
        } elseif ($line -match '^\s*set\(\s*([A-Za-z0-9_]+)\s+([^\s")]+)\s*\)\s*$') {
            $map[$Matches[1]] = $Matches[2]
        }
    }
    return $map
}

$isHostedCI = $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted'
$requireEnterprise = [bool]($RequireVS2022Enterprise -or $isHostedCI)
$programFiles64 = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
$expectedEnterpriseDir = Normalize-WinPath (Join-Path $programFiles64 'Microsoft Visual Studio\2022\Enterprise')

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (!(Test-Path -LiteralPath $vswhere -PathType Leaf)) { throw 'Missing vswhere.exe' }
$vsRaw = (& $vswhere -all -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json | Out-String)
if ($LASTEXITCODE -or [string]::IsNullOrWhiteSpace($vsRaw)) { throw 'Unable to locate supported MSVC build tools' }
$vsInstances = @($vsRaw | ConvertFrom-Json | ForEach-Object { $_ })
if ($vsInstances.Count -eq 0) { throw 'Unable to locate supported MSVC build tools' }

$kitsRoot = Normalize-WinPath (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10')
$kitsRedistBase = Normalize-WinPath (Join-Path $kitsRoot 'Redist')
$isRealBuild = ($directory -ieq $build)

$vsInfo = $null
$vs = ''
$toolsetVersion = ''
$compilerHostArch = 'x64'
$platformToolset = ''
$windowsSdkVersion = ''
$cache = @{}
$cxxVars = @{}
$cmakeVerDirName = ''
$cmakePlatform = ''
$msbuildPath = ''
$cxxCompiler = ''
$linkerPath = ''

if ($isRealBuild) {
    $cmakeDir = Join-Path $root 'build\windows\x64'
    $cachePath = Join-Path $cmakeDir 'CMakeCache.txt'
    if (!(Test-Path -LiteralPath $cachePath -PathType Leaf)) {
        throw "Missing fresh CMakeCache.txt for release bundle: $cachePath"
    }
    $cache = Read-CMakeCache $cachePath
    $expectedHome = Normalize-WinPath (Join-Path $root 'windows')
    if ([string]::IsNullOrWhiteSpace($cache['CMAKE_HOME_DIRECTORY']) -or
        ![IO.Path]::IsPathRooted($cache['CMAKE_HOME_DIRECTORY']) -or
        (Normalize-WinPath $cache['CMAKE_HOME_DIRECTORY']) -ine $expectedHome) {
        throw "CMakeCache.txt home directory mismatch: $($cache['CMAKE_HOME_DIRECTORY'])"
    }
    $cmakePlatform = if ($cache['CMAKE_VS_PLATFORM_NAME']) { $cache['CMAKE_VS_PLATFORM_NAME'] } else { $cache['CMAKE_GENERATOR_PLATFORM'] }
    if ($cmakePlatform -cne 'x64') { throw "Unexpected CMake target platform: $cmakePlatform" }

    $rawInstance = $cache['CMAKE_GENERATOR_INSTANCE']
    if ([string]::IsNullOrWhiteSpace($rawInstance) -or ![IO.Path]::IsPathRooted($rawInstance)) {
        throw 'Missing rooted CMAKE_GENERATOR_INSTANCE in CMakeCache.txt'
    }
    $vs = Normalize-WinPath $rawInstance
    $vsInfo = $vsInstances | Where-Object { (Normalize-WinPath $_.installationPath) -ieq $vs } | Select-Object -First 1
    if (!$vsInfo) { throw "CMake generator instance not verified by vswhere: $vs" }
    if ($vsInfo.isComplete -ne $true) { throw "Visual Studio instance is incomplete: $vs" }

    if ($requireEnterprise) {
        if ($cache['CMAKE_GENERATOR'] -cne 'Visual Studio 17 2022' -or
            $vsInfo.productId -cne 'Microsoft.VisualStudio.Product.Enterprise' -or
            $vsInfo.installationVersion -notmatch '^17\.' -or
            $vsInfo.isPrerelease -eq $true -or
            $vs -ine $expectedEnterpriseDir) {
            throw "Expected preinstalled VS2022 Enterprise instance; actual: $($vsInfo.productId) $($vsInfo.installationVersion) at $vs ($($cache['CMAKE_GENERATOR']))"
        }
    }

    # CMake 3.31 does not necessarily persist CMAKE_VS_MSBUILD_COMMAND in the
    # cache. Bind the actual generated VCTargetsPath plus compiler metadata to
    # the selected instance; report the instance's MSBuild path separately.
    $rawMsbuild = $cache['CMAKE_VS_MSBUILD_COMMAND']
    if ($rawMsbuild -and ![IO.Path]::IsPathRooted($rawMsbuild)) { throw 'Unrooted CMake MSBuild command' }
    $msbuildPath = Normalize-WinPath $(if ($rawMsbuild) { $rawMsbuild } else { Join-Path $vs 'MSBuild\Current\Bin\MSBuild.exe' })
    if (!(Test-Path -LiteralPath $msbuildPath -PathType Leaf) -or !(Test-IsUnderDir $msbuildPath $vs)) {
        throw "MSBuild path outside verified VS instance: $msbuildPath"
    }

    $cmakeFilesRoot = Join-Path $cmakeDir 'CMakeFiles'
    $verDirs = @(Get-ChildItem -LiteralPath $cmakeFilesRoot -Directory | Where-Object {
        Test-Path -LiteralPath (Join-Path $_.FullName 'CMakeCXXCompiler.cmake') -PathType Leaf
    })
    if ($verDirs.Count -ne 1) {
        throw "Expected single fresh CMake compiler metadata folder under $cmakeFilesRoot; found $($verDirs.Count)"
    }
    $cmakeVerDirName = $verDirs[0].Name
    $targetsFile = Join-Path $verDirs[0].FullName 'VCTargetsPath.txt'
    if (!(Test-Path -LiteralPath $targetsFile -PathType Leaf)) { throw 'Missing generated VCTargetsPath.txt' }
    $vcTargetsPath = Normalize-WinPath (Get-Content -LiteralPath $targetsFile -Raw)
    if (!(Test-IsUnderDir $vcTargetsPath (Join-Path $vs 'MSBuild')) -or !(Test-Path -LiteralPath $vcTargetsPath -PathType Container)) {
        throw "CMake VCTargetsPath outside verified VS instance: $vcTargetsPath"
    }
    $cmakeMajMinPat = "$($cache['CMAKE_CACHE_MAJOR_VERSION']).$($cache['CMAKE_CACHE_MINOR_VERSION']).$($cache['CMAKE_CACHE_PATCH_VERSION'])"
    if (!$cmakeVerDirName.StartsWith($cmakeMajMinPat, [StringComparison]::Ordinal)) {
        throw "CMake version folder mismatch: $cmakeVerDirName vs $cmakeMajMinPat"
    }
    $cxxVars = Read-CMakeSetVars (Join-Path $verDirs[0].FullName 'CMakeCXXCompiler.cmake')
    $sysFile = Join-Path $verDirs[0].FullName 'CMakeSystem.cmake'
    $sysVars = if (Test-Path -LiteralPath $sysFile -PathType Leaf) { Read-CMakeSetVars $sysFile } else { @{} }

    if ($cxxVars['CMAKE_CXX_COMPILER_ID'] -cne 'MSVC') {
        throw "Expected MSVC C++ compiler; got '$($cxxVars['CMAKE_CXX_COMPILER_ID'])'"
    }
    $rawCompiler = if ($cxxVars['CMAKE_CXX_COMPILER']) { $cxxVars['CMAKE_CXX_COMPILER'] } else { $cache['CMAKE_CXX_COMPILER'] }
    if ([string]::IsNullOrWhiteSpace($rawCompiler) -or ![IO.Path]::IsPathRooted($rawCompiler)) {
        throw 'Missing rooted CMAKE_CXX_COMPILER in CMake metadata'
    }
    $cxxCompiler = Normalize-WinPath $rawCompiler
    if (!(Test-Path -LiteralPath $cxxCompiler -PathType Leaf)) { throw "Missing CMake C++ compiler: $cxxCompiler" }
    $escapedVs = [regex]::Escape($vs)
    $clPattern = '^' + $escapedVs + '\\VC\\Tools\\MSVC\\([0-9]+\.[0-9]+\.[0-9]+)\\bin\\Host(x64|x86)\\x64\\cl\.exe$'
    if ($cxxCompiler -notmatch $clPattern) {
        throw "CMake C++ compiler is outside verified Visual Studio instance: $cxxCompiler"
    }
    $toolsetVersion = $Matches[1]
    $compilerHostArch = $Matches[2]

    $rawLinker = $cache['CMAKE_LINKER']
    if ([string]::IsNullOrWhiteSpace($rawLinker) -or ![IO.Path]::IsPathRooted($rawLinker)) {
        throw 'Missing rooted CMAKE_LINKER in CMakeCache.txt'
    }
    $linkerPath = Normalize-WinPath $rawLinker
    $linkPattern = '^' + $escapedVs + '\\VC\\Tools\\MSVC\\' + [regex]::Escape($toolsetVersion) + '\\bin\\Host(x64|x86)\\x64\\link\.exe$'
    if (!(Test-Path -LiteralPath $linkerPath -PathType Leaf) -or $linkerPath -notmatch $linkPattern) {
        throw "CMake linker mismatch with verified toolset ${toolsetVersion}: $linkerPath"
    }

    $vcxprojPlatformToolset = ''
    $vcxprojSdkVersion = ''
    $allBuildProj = Join-Path $cmakeDir 'ALL_BUILD.vcxproj'
    if (Test-Path -LiteralPath $allBuildProj -PathType Leaf) {
        [xml]$projXml = Get-Content -LiteralPath $allBuildProj -Raw
        $nsm = New-Object Xml.XmlNamespaceManager($projXml.NameTable)
        $nsm.AddNamespace('ms', 'http://schemas.microsoft.com/developer/msbuild/2003')
        $ptValues = @($projXml.SelectNodes('//ms:PlatformToolset', $nsm) | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ } | Select-Object -Unique)
        if ($ptValues.Count -gt 1) { throw "Ambiguous PlatformToolset in ALL_BUILD.vcxproj: $($ptValues -join ', ')" }
        if ($ptValues.Count -eq 1) { $vcxprojPlatformToolset = $ptValues[0] }
        $sdkValues = @($projXml.SelectNodes('//ms:WindowsTargetPlatformVersion', $nsm) | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ } | Select-Object -Unique)
        if ($sdkValues.Count -gt 1) { throw "Ambiguous WindowsTargetPlatformVersion in ALL_BUILD.vcxproj: $($sdkValues -join ', ')" }
        if ($sdkValues.Count -eq 1) { $vcxprojSdkVersion = $sdkValues[0] }
    }

    $cmakePlatformToolset = if ($cache['CMAKE_VS_PLATFORM_TOOLSET']) { $cache['CMAKE_VS_PLATFORM_TOOLSET'] } else { $sysVars['CMAKE_VS_PLATFORM_TOOLSET'] }
    if ($cmakePlatformToolset -and $vcxprojPlatformToolset -and $cmakePlatformToolset -ine $vcxprojPlatformToolset) {
        throw "PlatformToolset mismatch: CMake '$cmakePlatformToolset' vs vcxproj '$vcxprojPlatformToolset'"
    }
    $platformToolset = if ($cmakePlatformToolset) { $cmakePlatformToolset } else { $vcxprojPlatformToolset }
    if ($platformToolset -notmatch '^v\d+$') { throw "Unable to determine PlatformToolset from CMake/vcxproj: '$platformToolset'" }
    if ($requireEnterprise -and $platformToolset -ine 'v143') {
        throw "Expected VS2022 PlatformToolset v143; actual: $platformToolset"
    }

    $cmakeSdkVersion = if ($cache['CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION']) { $cache['CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION'] } else { $sysVars['CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION'] }
    if ($cmakeSdkVersion -and $vcxprojSdkVersion -and $cmakeSdkVersion -ine $vcxprojSdkVersion) {
        throw "Windows SDK mismatch: CMake '$cmakeSdkVersion' vs vcxproj '$vcxprojSdkVersion'"
    }
    $windowsSdkVersion = if ($cmakeSdkVersion) { $cmakeSdkVersion } else { $vcxprojSdkVersion }
    if ($windowsSdkVersion -notmatch '^10\.0\.\d+\.\d+$') {
        throw "Unable to determine WindowsTargetPlatformVersion from CMake/vcxproj: '$windowsSdkVersion'"
    }
    if (!(Test-Path -LiteralPath (Join-Path $kitsRoot "Include\$windowsSdkVersion") -PathType Container) -or
        !(Test-Path -LiteralPath (Join-Path $kitsRoot "Lib\$windowsSdkVersion") -PathType Container)) {
        throw "Windows SDK $windowsSdkVersion selected by CMake is not installed under $kitsRoot"
    }
} else {
    if ($requireEnterprise) {
        $vsInfo = $vsInstances | Where-Object {
            $_.productId -ceq 'Microsoft.VisualStudio.Product.Enterprise' -and
            $_.installationVersion -match '^17\.' -and
            $_.isComplete -eq $true -and
            $_.isPrerelease -ne $true -and
            (Normalize-WinPath $_.installationPath) -ieq $expectedEnterpriseDir
        } | Select-Object -First 1
        if (!$vsInfo) { throw 'Expected preinstalled VS2022 Enterprise instance for hosted fixture verification' }
    } else {
        $vsInfo = $vsInstances | Sort-Object { [version]$_.installationVersion } -Descending | Select-Object -First 1
    }
    $vs = Normalize-WinPath $vsInfo.installationPath
    $toolsetDir = Get-ChildItem -LiteralPath (Join-Path $vs 'VC\Tools\MSVC') -Directory |
        Where-Object { $_.Name -as [version] } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    if (!$toolsetDir) { throw "Missing MSVC toolset under $vs" }
    $toolsetVersion = $toolsetDir.Name
}

$dump = Join-Path $vs "VC\Tools\MSVC\$toolsetVersion\bin\Host$compilerHostArch\x64\dumpbin.exe"
if (!(Test-Path -LiteralPath $dump -PathType Leaf)) { throw "Missing x64 dumpbin: $dump" }

if ($VerifyFinalImports) {
    # Candidate substitution happens after the first runtime pass. Re-use the
    # actual verified compiler instance and inspect the finished payload before it is archived.
    Import-Module "$PSScriptRoot/windows_pe_import_policy.psm1" -Force
    Assert-PiliFinalImports -Bundle $directory -Dumpbin $dump -LockPath "$PSScriptRoot/windows_native_candidate.json" -SystemImportsPath "$PSScriptRoot/windows_system_imports.json"
    return
}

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

$vcRedistBase = Normalize-WinPath (Join-Path $vs 'VC\Redist\MSVC')
if (!(Test-Path -LiteralPath $vcRedistBase -PathType Container)) { throw "Missing VC Redist directory: $vcRedistBase" }
$crtSubdirName = if ($platformToolset -match '^v(\d+)$') { "Microsoft.VC$($Matches[1]).CRT" } else { '' }
$redist = $null
$crt = $null

if ($isRealBuild) {
    $exactRedist = Join-Path $vcRedistBase $toolsetVersion
    if (Test-Path -LiteralPath (Join-Path $exactRedist "x64\$crtSubdirName\vcruntime140.dll") -PathType Leaf) {
        $redist = Get-Item -LiteralPath $exactRedist
    }
    if (!$redist) {
        $defaultToolsFile = Join-Path $vs 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt'
        if (Test-Path -LiteralPath $defaultToolsFile -PathType Leaf) {
            $defaultToolsVer = (Get-Content -LiteralPath $defaultToolsFile -Raw).Trim()
            if ($defaultToolsVer -eq $toolsetVersion) {
                foreach ($rf in @(
                    (Join-Path $vs "VC\Auxiliary\Build\Microsoft.VCRedistVersion.$platformToolset.default.txt"),
                    (Join-Path $vs 'VC\Auxiliary\Build\Microsoft.VCRedistVersion.default.txt')
                )) {
                    if (Test-Path -LiteralPath $rf -PathType Leaf) {
                        $mappedVer = (Get-Content -LiteralPath $rf -Raw).Trim()
                        $candidate = Join-Path $vcRedistBase $mappedVer
                        if (($mappedVer -as [version]) -and (Test-Path -LiteralPath (Join-Path $candidate "x64\$crtSubdirName\vcruntime140.dll") -PathType Leaf)) {
                            $redist = Get-Item -LiteralPath $candidate
                            break
                        }
                    }
                }
            }
        }
    }
    if (!$redist) {
        $tv = [version]$toolsetVersion
        $redist = Get-ChildItem -LiteralPath $vcRedistBase -Directory |
            Where-Object {
                $v = $_.Name -as [version]
                $v -and $v.Major -eq $tv.Major -and $v.Minor -eq $tv.Minor -and $v -ge $tv -and
                (Test-Path -LiteralPath (Join-Path $_.FullName "x64\$crtSubdirName\vcruntime140.dll") -PathType Leaf)
            } |
            Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    }
    if (!$redist) { throw "Missing matching x64 MSVC redistributable for toolset $toolsetVersion ($crtSubdirName) in $vcRedistBase" }
    $crt = Get-Item -LiteralPath (Join-Path $redist.FullName "x64\$crtSubdirName")
} else {
    $redist = Get-ChildItem -LiteralPath $vcRedistBase -Directory |
        Where-Object { $_.Name -as [version] } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    if (!$redist) { throw "Missing x64 MSVC redistributable under $vcRedistBase" }
    $crt = Get-ChildItem -LiteralPath (Join-Path $redist.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'vcruntime140.dll') -PathType Leaf } | Select-Object -First 1
    if (!$crt) { throw 'Missing x64 MSVC redistributable folder' }
}

if (!(Test-IsUnderDir $crt.FullName $vcRedistBase) -or
    $crt.FullName -match '\\debug_nonredist\\' -or
    ($crt.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    throw "Unexpected MSVC CRT redistributable directory: $($crt.FullName)"
}

$versionedD3d = if ($windowsSdkVersion) { Join-Path $kitsRedistBase "$windowsSdkVersion\D3D\x64\d3dcompiler_47.dll" } else { '' }
$unversionedD3d = Join-Path $kitsRedistBase 'D3D\x64\d3dcompiler_47.dll'
$d3d = if ($versionedD3d -and (Test-Path -LiteralPath $versionedD3d -PathType Leaf)) { $versionedD3d } else { $unversionedD3d }
if (!(Test-Path -LiteralPath $d3d -PathType Leaf) -or !(Test-IsUnderDir $d3d $kitsRedistBase)) {
    throw "Missing Windows SDK Redist D3D x64 DLL under $kitsRedistBase"
}

$source = @(
    @{ File = $d3d; Origin = 'Microsoft Windows SDK Redist D3D x64'; AllowedRoot = $kitsRedistBase }
    foreach ($name in 'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll') {
        @{ File = (Join-Path $crt.FullName $name); Origin = 'Microsoft Visual C++ x64 redistributable'; AllowedRoot = $crt.FullName }
    }
)

$provenanceRedist = New-Object Collections.Generic.List[object]
$knownRuntimeHashes = @{}
foreach ($item in $source) {
    if (!(Test-Path -LiteralPath $item.File -PathType Leaf)) { throw "Missing redistributable file: $($item.File)" }
    $file = Get-Item -LiteralPath $item.File
    if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Unexpected reparse point for redistributable: $($file.FullName)"
    }
    if (!(Test-IsUnderDir $file.FullName $item.AllowedRoot)) {
        throw "Redistributable outside verified REDIST directory: $($file.FullName)"
    }
    if (([string]$file.VersionInfo.OriginalFilename).Trim() -ine $file.Name) {
        throw "Unexpected OriginalFilename '$($file.VersionInfo.OriginalFilename)' for $($file.Name)"
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
    if ($signature.Status -ne 'Valid' -or
        $signature.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)') {
        throw "Microsoft redistributable signature invalid: $($file.FullName)"
    }
    Assert-PiliPe64 -Path $file.FullName
    $sha = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    $knownRuntimeHashes[$file.Name] = @($sha)
    $ver = $file.VersionInfo.FileVersion.Trim()
    $numeric = "$($file.VersionInfo.FileMajorPart).$($file.VersionInfo.FileMinorPart).$($file.VersionInfo.FileBuildPart).$($file.VersionInfo.FilePrivatePart)"
    $provenanceRedist.Add([ordered]@{
        file = $file.Name
        source = $file.FullName
        origin = $item.Origin
        version = $ver
        versionNumeric = $numeric
        sha256 = $sha
        signerSubject = $signature.SignerCertificate.Subject
    })
}
# ANGLE's historical build input may install its own d3dcompiler_47.dll.
# Check its pinned hash and move only these known files out of the payload.
$inputs = Get-Content -LiteralPath "$PSScriptRoot/windows_build_inputs.json" -Raw | ConvertFrom-Json -AsHashtable
$angle = @($inputs.artifacts | Where-Object filename -ceq 'ANGLE.7z')
if ($angle.Count -ne 1 -or $angle[0].files['d3dcompiler_47.dll'] -notmatch '^[a-fA-F0-9]{64}$') {
    throw 'Missing pinned ANGLE D3D compiler intermediate.'
}
$knownRuntimeHashes['d3dcompiler_47.dll'] += $angle[0].files['d3dcompiler_47.dll']
$quarantine = Join-Path $root ".pilidesk/plugin-intermediate/runtime-$([guid]::NewGuid())"
Move-PiliExternalRuntime -Bundle $directory -Policy $policy -Quarantine $quarantine -KnownHashes $knownRuntimeHashes
$versions = @($provenanceRedist | Where-Object { $_.file -in $policy.vcFiles } | ForEach-Object { $_.versionNumeric })
$minimum = Get-PiliRuntimeMinimum -Policy $policy -ToolsetVersion $toolsetVersion -RedistVersions $versions
$manifest = New-PiliRuntimeManifest -Policy $policy -Minimum $minimum

# Ensure no release executable imports debug redistributables.
foreach ($file in Get-ChildItem -LiteralPath $directory -File | Where-Object Extension -in '.exe','.dll') {
    $imports = & $dump /dependents $file.FullName
    if ($LASTEXITCODE) { throw "Cannot inspect $($file.Name)" }
    if ($imports -match '^\s+(VCRUNTIME\d+(?:_\d+)?D|MSVCP\d+(?:_\d+)?D|ucrtbased)\.dll\s*$') {
        throw "Debug runtime imported by $($file.Name)"
    }
}

$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $directory 'WINDOWS_RUNTIME.json') -Encoding utf8

if ($isRealBuild) {
    $provenance = [ordered]@{
        schema = 'pilidesk.windows.toolchain.provenance.v1'
        licensingNote = 'Technical build and redistributable provenance only; does not assert or resolve Visual Studio or runner licensing compliance.'
        runnerEnvironment = if ($isHostedCI) { 'github-hosted' } else { 'local' }
        cmakeGenerator = $cache['CMAKE_GENERATOR']
        cmakeGeneratorPlatform = $cmakePlatform
        cmakeGeneratorInstance = $vs
        cmakeVersion = $cmakeVerDirName
        cmakeMsbuildCommand = $cache['CMAKE_VS_MSBUILD_COMMAND']
        vsMsbuildExecutable = $msbuildPath
        cmakeVcTargetsPath = $vcTargetsPath
        vsInstanceId = $vsInfo.instanceId
        vsProductId = $vsInfo.productId
        vsDisplayName = $vsInfo.displayName
        vsInstallationVersion = $vsInfo.installationVersion
        vsIsPrerelease = [bool]$vsInfo.isPrerelease
        cxxCompiler = $cxxCompiler
        cxxCompilerId = $cxxVars['CMAKE_CXX_COMPILER_ID']
        cxxCompilerVersion = $cxxVars['CMAKE_CXX_COMPILER_VERSION']
        linker = $linkerPath
        msvcToolsetVersion = $toolsetVersion
        platformToolset = $platformToolset
        msvcRedistVersion = $redist.Name
        vcRuntimeMinimum = $minimum
        runtimeDeployment = 'system'
        msvcCrtRedistDir = $crt.FullName
        windowsSdkVersion = $windowsSdkVersion
        windowsKitsRoot = $kitsRoot
        d3dRedistFile = $d3d
        redistFiles = $provenanceRedist
    }
    $provenance | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $root 'build\windows\x64\WINDOWS_TOOLCHAIN_PROVENANCE.json') -Encoding utf8
}

Write-Host 'PASS Windows runtime: verified CMake/toolchain evidence; System32 runtime prerequisite; no bundled Microsoft DLLs, debug CRT or unused zlib'
