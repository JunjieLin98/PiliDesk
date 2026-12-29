# Pure presentation tests. No native plugin builds, credentials or live APIs.
param([switch] $Preview, [switch] $Update)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$harness = Join-Path $root '.pilidesk/qa-layout-harness'
$manifest = Join-Path $harness 'pubspec.yaml'
if (!(Test-Path $manifest)) {
    New-Item -ItemType Directory -Force -Path $harness | Out-Null
    @'
name: PiliPlus
publish_to: none
environment:
  sdk: ^3.14.0
dependencies:
  flutter:
    sdk: flutter
  material_ui: 1.14.0
dev_dependencies:
  flutter_test:
    sdk: flutter
'@ | Set-Content $manifest -Encoding utf8
}
$files = @(
    'lib/common/style.dart'
    'lib/common/widgets/keep_alive_wrapper.dart'
    'lib/utils/extension/size_ext.dart'
    'lib/pages/video/widgets/video_layout_constraints.dart'
    'lib/pages/video/widgets/video_layout_builder.dart'
    'test/desktop/windows_aurora_test.dart'
    'test/desktop/windows_wide_player_test.dart'
    'test/desktop/windows_review_test.dart'
    'test/desktop/windows_refresh_test.dart'
    'test/desktop/windows_library_test.dart'
    'lib/desktop/windows/library.dart'
    'test/desktop/windows_rose_test.dart'
    'test/desktop/windows_followup_test.dart'
    'lib/desktop/windows/web_session.dart'
    'test/desktop/windows_web_session_test.dart'
    'lib/desktop/windows/continuation.dart'
    'lib/desktop/windows/home.dart'
    'lib/desktop/windows/surface.dart'
    'lib/desktop/windows/discovery.dart'
    'lib/desktop/windows/window_bounds.dart'
    'lib/desktop/windows/navigation.dart'
    'lib/desktop/windows/keys.dart'
    'lib/desktop/windows/refresh.dart'
    'lib/desktop/windows/panes.dart'
    'lib/desktop/windows/categories.dart'
    'lib/desktop/windows/shell.dart'
    'lib/desktop/windows/playback.dart'
    'lib/desktop/windows/danmaku_panel.dart'
    'test/desktop/windows_layout_test.dart'
    'test/desktop/windows_keys_test.dart'
    'test/desktop/windows_sections_test.dart'
)
$previewFile = 'test/desktop/windows_preview_test.dart'
if ($Preview) { $files += $previewFile }
foreach ($file in $files) {
    $source = Join-Path $root $file
    $copy = Join-Path $harness $file
    New-Item -ItemType Directory -Force -Path (Split-Path $copy -Parent) | Out-Null
    Copy-Item -LiteralPath $source -Destination $copy
    if ((Get-FileHash $source).Hash -ne (Get-FileHash $copy).Hash) {
        throw "Source mismatch: $file"
    }
}
Push-Location $harness
try {
    $config = '.dart_tool/package_config.json'
    if (!(Test-Path $config)) {
        Invoke-PiliCommand $flutter pub get --offline
    }
    $packages = (Get-Content (Join-Path $root $config) -Raw | ConvertFrom-Json).packages
    $localPackages = (Get-Content $config -Raw | ConvertFrom-Json).packages
    foreach ($item in $localPackages) {
        if ($item.name -eq 'PiliPlus') { continue }
        $original = $packages | Where-Object name -eq $item.name
        if (!$original) { throw "Unknown package: $($item.name)" }
        $expected = [uri]::new([uri](Join-Path $root $config), $original.rootUri)
        $resolved = [uri]::new([uri](Join-Path $harness $config), $item.rootUri)
        if ($expected.LocalPath -ne $resolved.LocalPath) { throw "Different package: $($item.name)" }
    }
    Write-Host 'Source hashes and package paths match. Running isolated desktop widgets.'
    if ($Preview) {
        if ($Update) {
            Invoke-PiliCommand $flutter test --no-pub --reporter expanded --dart-define=PILIDESK_PREVIEW=true --update-goldens $previewFile
        }
        Invoke-PiliCommand $flutter test --no-pub --reporter expanded --dart-define=PILIDESK_PREVIEW=true $previewFile
        return
    }
    $tests = @($files | Where-Object { $_ -like 'test/*' })
    Invoke-PiliCommand $flutter test --no-pub --reporter expanded @tests
} finally {
    Pop-Location
}
