# Called by windows.ps1. PrepareOnly renders the template without compiling or launching anything.
[CmdletBinding()]
param([switch] $PrepareOnly, [ValidatePattern('^[a-z0-9][a-z0-9-]{0,36}$')] [string] $CandidateTag)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$local = Join-Path $root '.pilidesk'
$bundle = Join-Path $root 'build/windows/x64/runner/Release'
$output = Join-Path $root 'dist'
if ($CandidateTag) {
    if ($PrepareOnly) { throw 'Use a fresh local qualification tag after Build' }
    $work = Join-Path $local "qa-native-packages/$CandidateTag"
    if (Test-Path -LiteralPath $work) { throw 'Choose an unused local qualification tag' }
    $bundle = Join-Path $work 'Release'
    $output = Join-Path $work 'artifacts'
}
$metadata = Get-Content "$local/release.json" -Raw | ConvertFrom-Json
$version = $metadata.'pili.name'
$number = $metadata.'pili.code'
$expected = & "$PSScriptRoot/windows_metadata.ps1" -Tag $metadata.'pili.tag'
foreach ($key in $expected.Keys) {
    if ($metadata.$key -cne $expected[$key]) { throw "Stale build metadata: $key" }
}
$base = "PiliDesk_windows_$version+$($number)_x64"
$source = Join-Path $root 'windows/packaging/exe'
$config = @{}
foreach ($line in Get-Content "$source/make_config.yaml") {
    if ($line -match '^(\w+):\s+(.+)$') { $config[$Matches[1]] = $Matches[2].Trim("'") }
}
Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
$policy = Get-PiliRuntimePolicy -LockPath "$PSScriptRoot/windows_native_candidate.json"
$minimum = if ($PrepareOnly) { $policy.vcMinimum } else {
    # The build is the source even when a named local qualification copy will
    # be created below. Never use the baseline floor to compile a real package.
    $runtimePath = Join-Path $root 'build/windows/x64/runner/Release/WINDOWS_RUNTIME.json'
    (Read-PiliRuntimeManifest -Policy $policy -Path $runtimePath).vcMinimum
}
$versionParts = [version]$minimum
$values = @{
    VC_MIN_MAJOR = [string]$versionParts.Major
    VC_MIN_MINOR = [string]$versionParts.Minor
    VC_MIN_REVISION = [string]$versionParts.Build
    VC_MIN_BUILD = [string]$versionParts.Revision
    VC_DOWNLOAD_URL = $policy.vcDownloadUrl
    APP_ID = $config.app_id
    APP_VERSION = "$version+$number"
    FILE_VERSION = "$version.$number"
    DISPLAY_NAME = $config.display_name
    PUBLISHER_NAME = $config.publisher
    INSTALL_DIR_NAME = $config.install_dir_name
    OUTPUT_BASE_FILENAME = "$($base)_setup"
    SETUP_ICON_FILE = (Resolve-Path (Join-Path $root $config.setup_icon_file)).Path
    PRIVILEGES_REQUIRED = $config.privileges_required
    SOURCE_DIR = $bundle
    LANGUAGE_FILE = (Resolve-Path "$source/ChineseSimplified.isl").Path
}
$template = Get-Content "$source/inno_setup.iss" -Raw
foreach ($name in $values.Keys) {
    if (!$values[$name]) { throw "Missing template value $name" }
    $template = $template.Replace("{{$name}}", $values[$name])
}
if ($template.Contains('{{') -or !$template.Contains('AppName=PiliDesk') -or
    !$template.Contains('DefaultDirName={localappdata}\Programs\PiliDesk') -or
    !$template.Contains('AppId=18b97e9e-0517-4e88-bf9b-55b3a8cd3126') -or
    !$template.Contains('PrivilegesRequired=lowest') -or
    !$template.Contains("Source: ""$bundle\*""") -or
    $template -match '(?i)taskkill|PiliPlus|uninsdeletekey|\[Registry\]') {
    throw 'Invalid Inno template expansion'
}
if ($CandidateTag) {
    New-Item -ItemType Directory -Path $work | Out-Null
    Copy-Item -LiteralPath "$root/build/windows/x64/runner/Release" -Destination $bundle -Recurse
    $script = Join-Path $work 'PiliDesk.iss'
} else {
    $script = Join-Path $local 'PiliDesk.iss'
}
$template | Set-Content -LiteralPath $script -Encoding utf8BOM
Write-Host "PASS rendered Inno script and build defines for $base"
if ($PrepareOnly) { return }
& "$PSScriptRoot/check_windows.ps1" -Bundle $bundle
& python -B "$PSScriptRoot/windows_r5.py"
if ($LASTEXITCODE) { throw 'Invalid source and runtime material' }
$pinnedCompiler = Join-Path $root '.pilidesk/tools/inno/portable/ISCC.exe'
if (Test-Path -LiteralPath $pinnedCompiler -PathType Leaf) {
    & (Join-Path $PSScriptRoot 'windows_inno.ps1')
    $compiler = (Resolve-Path -LiteralPath $pinnedCompiler).Path
} elseif ($env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted') {
    throw 'Hosted CI requires the verified pinned Inno Setup compiler.'
} else {
    $compiler = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6/ISCC.exe'
    if (!(Test-Path -LiteralPath $compiler -PathType Leaf)) {
        $compiler = (Get-Command ISCC.exe -ErrorAction Stop).Source
    }
}
$compilerMajor = (Get-Item $compiler).VersionInfo.FileMajorPart
if ($compilerMajor -ne 6) {
    # Some official Inno Setup 6 builds expose FileVersion 0.0.0.0.
    # Only fall back to the compiler's strict major-version banner in that case.
    $compilerHelp = if ($compilerMajor -eq 0) { (& $compiler '/?' 2>&1 | Out-String) } else { '' }
    if ($compilerHelp -notmatch '(?m)^Inno Setup 6 Command-Line Compiler\s*$') {
        throw 'Inno Setup 6 is required'
    }
}
New-Item -ItemType Directory -Force -Path $output | Out-Null
& $compiler "/O$output" $script
if ($LASTEXITCODE) { throw 'Inno compilation failed' }
$installer = Get-Item "$output/$($base)_setup.exe"
# Inno Setup reserves padding in version-resource strings. Validate the
# unpadded product name and fixed numeric file-version fields instead.
$installerInfo = $installer.VersionInfo
$installerVersion = "$($installerInfo.FileMajorPart).$($installerInfo.FileMinorPart).$($installerInfo.FileBuildPart).$($installerInfo.FilePrivatePart)"
if (!$installer.Length -or ([string]$installerInfo.ProductName).TrimEnd() -cne 'PiliDesk' -or
    $installerVersion -ne "$version.$number") {
    throw 'Invalid installer version or product name'
}

$zip = Join-Path $output "$($base)_portable.zip"
& "$PSScriptRoot/windows_archive.ps1" -Bundle $bundle -Zip $zip
$nativeSource = Join-Path $output "$($base)_native-source.zip"
Copy-Item -LiteralPath "$local/windows-r5/native-source.zip" -Destination $nativeSource -Force
if ((Get-FileHash $nativeSource).Hash -ne (Get-FileHash "$local/windows-r5/native-source.zip").Hash) { throw 'Native source copy failed' }
$checksums = foreach ($path in $zip, $installer.FullName, $nativeSource) {
    '{0}  {1}' -f (Get-FileHash -LiteralPath $path).Hash, (Split-Path $path -Leaf)
}
$checksums | Set-Content "$output/$($base)_SHA256SUMS.txt" -Encoding ascii
Write-Host 'PASS installer metadata and byte-for-byte ZIP contents'
