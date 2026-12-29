# Offline checks only. Never start an installer or open a user profile.
[CmdletBinding()]
param([string] $Bundle)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Assert-PiliFile {
    param([string] $File, [string[]] $Required, [string[]] $Forbidden = @())
    $contents = Get-Content -LiteralPath (Join-Path $root $File) -Raw
    foreach ($text in $Required) {
        if (!$contents.Contains($text)) { throw "$File is missing $text" }
    }
    foreach ($text in $Forbidden) {
        if ($contents.Contains($text, [StringComparison]::OrdinalIgnoreCase)) {
            throw "$File contains $text"
        }
    }
}
Assert-PiliFile 'windows/CMakeLists.txt' @('set(BINARY_NAME "PiliDesk")', '/LICENSE', '/NOTICE.md', '/UPSTREAM.md', '/WINDOWS_DEPENDENCIES.md')
Assert-PiliFile 'windows/runner/Runner.rc' @('"OriginalFilename", "PiliDesk.exe"', '"ProductName", "PiliDesk"', '"pilidesk.ico"')
Assert-PiliFile 'windows/runner/CMakeLists.txt' @('assets/images/logo/ico')
Assert-PiliFile 'lib/common/assets.dart' @('ico/pilidesk.ico', 'ico/pilidesk.png')
Assert-PiliFile 'lib/pages/about/view.dart' @('Platform.isWindows ? Assets.windowsLogo : Assets.logo')
Assert-PiliFile 'WINDOWS_DEPENDENCIES.md' @('1.0.2792.45','1.0.231216.1','3.11.2','43b14a4','ANGLE.7z','pilidesk_webview.cmake','relink/inputs.json')
Assert-PiliFile 'windows/CMakeLists.txt' @('include(cmake/pilidesk_webview.cmake)')
Assert-PiliFile 'tool/windows_candidate.ps1' @('windows_paths.py','windows_typography.py')
& python -B "$PSScriptRoot/test_windows_paths.py"
if ($LASTEXITCODE) { throw 'Windows path guard regression check failed' }
& python -B "$PSScriptRoot/windows_licensed_compat.py"
if ($LASTEXITCODE) { throw 'Licensed compatibility source check failed' }
& python -B "$PSScriptRoot/windows_manifest_test.py"
if ($LASTEXITCODE) { throw 'Windows manifest and launch-directory regression check failed' }
& python -B "$PSScriptRoot/windows_typography.py"
if ($LASTEXITCODE) { throw 'Font source and notice check failed' }
Add-Type -AssemblyName PresentationCore
$icon = Join-Path $root 'assets/images/logo/ico/pilidesk.ico'
$decoder = [Windows.Media.Imaging.IconBitmapDecoder]::new([uri]$icon,
    [Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
$frames = $decoder.Frames | ForEach-Object {
    if ($_.PixelWidth -ne $_.PixelHeight) { throw 'Invalid icon aspect ratio' }
    $_.PixelWidth
}
if (($frames -join ',') -ne '16,20,24,32,40,48,64,128,256') { throw 'Missing Windows icon resolution' }
Write-Host 'PASS Windows icon references and nine decoded sizes'
Assert-PiliFile 'windows/runner/main.cpp' @('Local\\PiliDesk.Runner', 'window.Create(L"PiliDesk"', 'Win32Window::kClassName') @('SendAppLinkToInstance')
Assert-PiliFile 'windows/runner/win32_window.h' @('PiliDesk.Runner.Window')
Assert-PiliFile 'windows/packaging/exe/make_config.yaml' @(
    'app_id: 18b97e9e-0517-4e88-bf9b-55b3a8cd3126',
    'display_name: PiliDesk',
    'Programs\PiliDesk',
    'setup_icon_file: assets\images\logo\ico\pilidesk.ico',
    'privileges_required: lowest'
) @('5ef970f9-2b9e-4155-b7d6-a9d4dbd6b226', 'PiliPlus')
Assert-PiliFile 'windows/packaging/exe/inno_setup.iss' @(
    'AppMutex=Local\PiliDesk.Runner', 'PiliDesk.exe', 'recursesubdirs', '{userstartup}'
) @('taskkill', '[Registry]', 'uninsdeletekey', 'PiliPlus', 'bilibili')
Assert-PiliFile 'lib/common/constants.dart' @("appName = 'PiliDesk'", 'upstreamUrl')
Assert-PiliFile 'lib/main.dart' @(
    "Platform.environment['LOCALAPPDATA']", "path.join(root, Constants.appName, 'Profile')",
    "path.join(appSupportDirPath, 'temp')"
) @('WebViewEnvironment.create(')
Assert-PiliFile 'lib/utils/login_utils.dart' @(
    "path.join(appSupportDirPath, 'flutter_inappwebview')", 'windowsWeb.ifActive(', 'windowsWeb.clearOnLogout(', 'identical(Accounts.main, owner)'
)
foreach ($page in 'lib/pages/webview/view.dart', 'lib/pages/login/geetest/geetest_webview_dialog.dart') {
    Assert-PiliFile $page @('WindowsWebFrame(', 'webViewEnvironment: webViewEnvironment')
}
Assert-PiliFile 'lib/utils/storage.dart' @("Hive.init(path.join(appSupportDirPath, 'hive'))")
Assert-PiliFile 'lib/utils/cache_manager.dart' @("path.join(appSupportDirPath, 'cache')")
Assert-PiliFile 'lib/services/logger.dart' @('? appSupportDirPath')
Assert-PiliFile 'lib/pages/main/controller.dart' @('class MainController') @('Update.checkUpdate', 'Pref.autoUpdate')
Assert-PiliFile 'lib/utils/update.dart' @('showStatus()', 'unavailable') @('Request(', 'launchURL', 'github.com', 'onDownload')
Assert-PiliFile 'lib/build_config.dart' @("'pili.name'", "'pili.code'", "'pili.hash'", "'pili.time'")
Assert-PiliFile 'lib/http/api.dart' @('class Api') @('latestApp', 'PiliPlus/releases')
Assert-PiliFile '.github/workflows/win_x64.yml' @('PiliDesk_windows_', 'PiliDesk-qualification.cms', 'PiliDesk-qualification.cms.sha256', 'windows_qualification.ps1', 'qualification_recipient', './tool/windows.ps1 NuGet', './tool/windows.ps1 Package', 'windows_inno.ps1 -ProvisionCI', 'fetch-depth: 0', 'persist-credentials: false', 'gh release download', 'contents: read', 'runs-on: windows-2022', 'CMAKE_GENERATOR_INSTANCE', 'WINDOWS_TOOLCHAIN_PROVENANCE.json', 'retention-days: 1') @('PiliPlus_windows_', 'lib/scripts/patch.ps1', 'action-gh-release', 'write-all', 'dist/PiliDesk_windows_*_x64_portable.zip', 'dist/PiliDesk_windows_*_x64_setup.exe', 'dist/PiliDesk_windows_*_x64_native-source.zip')
Assert-PiliFile 'tool/windows_qualification.ps1' @('cms -encrypt', '-aes-256-gcm', 'rsa_padding_mode:oaep', 'rsa_oaep_md:sha256', 'reports and hashes only', 'never a private key')
Assert-PiliFile 'tool/windows_package.ps1' @('$pinnedCompiler', 'Hosted CI requires the verified pinned Inno Setup compiler.')
Assert-PiliFile 'tool/windows_runtime.ps1' @('CMAKE_GENERATOR_INSTANCE', 'CMake generator instance not verified by vswhere', 'WINDOWS_TOOLCHAIN_PROVENANCE.json', 'Move-PiliExternalRuntime', 'New-PiliRuntimeManifest')
Assert-PiliFile 'tool/windows_package.ps1' @('Read-PiliRuntimeManifest', 'VC_MIN_MAJOR')
Assert-PiliFile 'windows/packaging/exe/inno_setup.iss' @('InitializeSetup', 'PrepareToInstall', 'ComparePackedVersion', 'GetPackedVersion')
$plan = & (Join-Path $root 'lib/scripts/patch.ps1') windows -WindowsPlan
foreach ($group in 'framework', 'material_ui', 'cupertino_ui') {
    if (!$plan[$group]) { throw "No patches for $group" }
    foreach ($patch in $plan[$group]) {
        if (!(Test-Path -LiteralPath (Join-Path $root $patch) -PathType Leaf)) { throw "Missing $patch" }
    }
}
Write-Host 'PASS Windows identity, installer, profile paths, disabled updater and patch inventory (source checks)'
if (!$Bundle) { return }

$directory = (Resolve-Path -LiteralPath $Bundle).Path
foreach ($item in 'PiliDesk.exe', 'flutter_windows.dll', 'data/app.so', 'data/icudtl.dat',
    'data/flutter_assets/NOTICES.Z', 'LICENSE', 'NOTICE.md', 'UPSTREAM.md', 'WINDOWS_DEPENDENCIES.md', 'libmpv-2.dll',
    'libEGL.dll', 'libGLESv2.dll', 'WINDOWS_RUNTIME.json') {
    $file = Get-Item -LiteralPath (Join-Path $directory $item)
    if ($file.PSIsContainer -or !$file.Length) { throw "Invalid bundle file: $file" }
}
& "$PSScriptRoot/windows_candidate.ps1" -Bundle $directory -VerifyOnly
if (Test-Path (Join-Path $directory 'PiliPlus.exe')) { throw 'Unexpected upstream binary' }
if (Test-Path (Join-Path $directory 'zlib.dll')) { throw 'Unexpected unverified debug zlib.dll' }
Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
$policy = Get-PiliRuntimePolicy -LockPath "$PSScriptRoot/windows_native_candidate.json"
$provenance = Get-Content -LiteralPath (Join-Path $root 'build/windows/x64/WINDOWS_TOOLCHAIN_PROVENANCE.json') -Raw | ConvertFrom-Json
$names = @($policy.vcFiles) + @($policy.windowsFiles)
if ($provenance.schema -cne 'pilidesk.windows.toolchain.provenance.v1' -or
    $provenance.runtimeDeployment -cne 'system' -or @($provenance.redistFiles).Count -ne 4 -or
    (Compare-Object $names @($provenance.redistFiles | ForEach-Object file))) {
    throw 'Missing verified external runtime build provenance.'
}
foreach ($record in $provenance.redistFiles) {
    if ($record.sha256 -notmatch '^[a-fA-F0-9]{64}$' -or
        $record.signerSubject -notmatch '(^|, )O=Microsoft Corporation(,|$)') {
        throw 'Invalid runtime build provenance identity.'
    }
}
$versions = foreach ($name in $policy.vcFiles) {
    $record = @($provenance.redistFiles | Where-Object file -ieq $name)
    if ($record.Count -ne 1) { throw "Runtime build evidence mismatch: $name" }
    $record[0].versionNumeric
}
$minimum = Get-PiliRuntimeMinimum -Policy $policy -ToolsetVersion $provenance.msvcToolsetVersion -RedistVersions @($versions)
if ($provenance.vcRuntimeMinimum -cne $minimum) { throw 'Runtime build minimum mismatch.' }
$null = Read-PiliRuntimeManifest -Policy $policy -Path (Join-Path $directory 'WINDOWS_RUNTIME.json') -ExpectedMinimum $minimum
Assert-PiliExternalRuntimeAbsent -Bundle $directory -Policy $policy
foreach ($file in 'LICENSE', 'NOTICE.md', 'UPSTREAM.md', 'WINDOWS_DEPENDENCIES.md') {
    if ((Get-FileHash (Join-Path $directory $file)).Hash -ne (Get-FileHash (Join-Path $root $file)).Hash) {
        throw "License or notice mismatch: $file"
    }
}
$exe = Get-Item -LiteralPath (Join-Path $directory 'PiliDesk.exe')
if ($exe.VersionInfo.ProductName -cne 'PiliDesk') { throw 'Unexpected Windows product identity' }
if (!(Get-ChildItem -LiteralPath $directory -File -Filter '*plugin*.dll')) { throw 'Missing plugin DLLs' }
Write-Host 'PASS Windows bundle core files and product metadata'
