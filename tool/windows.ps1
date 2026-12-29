# Requires PowerShell 7. Run in a new pwsh process. Nothing is installed globally.
[CmdletBinding()]
param(
    [ValidateSet('Setup', 'NuGet', 'Doctor', 'Analyze', 'AnalyzeGate', 'Test', 'Build', 'Check', 'Widgets', 'Preview', 'Compare', 'Prepare', 'Package')]
    [string] $Task = 'Test',
    [string] $Tag = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location -LiteralPath $root
if ($Task -in 'Check', 'Build', 'Package', 'Prepare') {
    & ./tool/check_windows.ps1
    if ($Task -eq 'Check') {
        & python -B ./test/windows/package_paths.py
        if ($LASTEXITCODE) { throw 'Windows path regression failed' }
        & python -B ./test/windows/package_typography.py
        if ($LASTEXITCODE) { throw 'Windows font regression failed' }
        & python -B ./test/windows/release_workflow_gate.py
        if ($LASTEXITCODE) { throw 'Windows workflow scope regression failed' }
        & python -B ./test/windows/analysis_gate_test.py
        if ($LASTEXITCODE) { throw 'Windows analyzer gate regression failed' }
        & python -B ./test/windows/build_inputs_test.py
        if ($LASTEXITCODE) { throw 'Windows pinned build input regression failed' }
        & ./test/windows/release_gate_test.ps1
        & ./test/windows/final_import_gate_test.ps1
        & ./test/windows/external_runtime_gate_test.ps1
        & ./test/windows/verified_download_test.ps1
        & python -B ./test/windows/compat_source_gate.py
        if ($LASTEXITCODE) { throw 'Compatibility source regression failed' }
        & python -B ./test/windows/attribution_gate.py
        if ($LASTEXITCODE) { throw 'Windows attribution regression failed' }
        return
    }
}
$local = Join-Path $root '.pilidesk'
$env:FLUTTER_ROOT = Join-Path $local 'flutter'
$env:PUB_CACHE = Join-Path $local 'pub'
$env:GITHUB_WORKSPACE = $root
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.googleapis.com'
$env:PUB_HOSTED_URL = 'https://pub.dev'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:DART_SUPPRESS_ANALYTICS = 'true'
$env:GIT_TERMINAL_PROMPT = '0'
$env:Path = "$env:FLUTTER_ROOT\bin;$env:Path"
$flutter = Join-Path $env:FLUTTER_ROOT 'bin\flutter.bat'
$version = '3.50.4'
$commit = 'fd84ba6db81a704a5cc59ea539c3ecc244c930b3'
# Pinned from https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json
$sha256 = 'e0a7cffff696d6ecb906d4d67b1366a2b35889927f833c47aa994266693bece2'
if ((Get-Content .fvmrc -Raw | ConvertFrom-Json).flutter -ne $version) {
    throw 'SDK pin differs from .fvmrc. Review the version, checksum and patches together.'
}
function Invoke-PiliCommand {
    param([string] $Executable)
    & $Executable @args
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE): $args" }
}
if ($Task -in 'NuGet', 'Build', 'Package') {
    # The Windows WebView plugin invokes nuget.exe through CMake find_program.
    # Verify the executable before admitting its directory to this process.
    $nugetDir = Join-Path $local 'tools/nuget'
    $nuget = Join-Path $nugetDir 'nuget.exe'
    $expectedNuGetHash = '9D5477E6945035F9200391F20E42446590F8EAB173A0FEF5DD34C00E6F2E67B7'
    $candidate = $nuget
    if (!(Test-Path -LiteralPath $nuget -PathType Leaf)) {
        if ($Task -ne 'NuGet') { throw 'Run pwsh -File tool/windows.ps1 NuGet to provision the project-local NuGet CLI.' }
        New-Item -ItemType Directory -Path $nugetDir -Force | Out-Null
        $candidate = Join-Path $nugetDir "candidate-$([guid]::NewGuid()).exe"
        Invoke-PiliCommand curl.exe --fail --proto '=https' --retry 2 --output $candidate 'https://dist.nuget.org/win-x86-commandline/v8.0.1/nuget.exe'
    }
    if ((Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ne $expectedNuGetHash) {
        throw "Unexpected NuGet checksum. Inspect $candidate before retrying."
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $candidate
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)' -or
        (Get-Item -LiteralPath $candidate).VersionInfo.FileVersion -ne '8.0.1.101') {
        throw 'NuGet 8.0.1.101 requires a valid Microsoft signature.'
    }
    if ($candidate -ne $nuget) { Move-Item -LiteralPath $candidate -Destination $nuget }
    $env:Path = "$nugetDir;$env:Path"
    # Get-Command -CommandType Application can return all PATH matches. Only
    # the first executable is the command that PATH resolves for this build.
    $resolvedNuGet = Get-Command nuget.exe -CommandType Application | Select-Object -First 1
    if (!$resolvedNuGet -or [IO.Path]::GetFullPath($resolvedNuGet.Source) -ine [IO.Path]::GetFullPath($nuget)) {
        throw "Unexpected NuGet PATH resolution: '$($resolvedNuGet.Source)' (expected '$nuget')"
    }
    $cache = Join-Path $root 'build/windows/x64/CMakeCache.txt'
    if (Test-Path -LiteralPath $cache) {
        $entry = Select-String -LiteralPath $cache -Pattern '^NUGET:FILEPATH=(.+)$' | Select-Object -First 1
        if ($entry -and $entry.Matches[0].Groups[1].Value.Replace('/', '\') -notin @($nuget, 'NUGET-NOTFOUND')) {
            throw 'CMake cached a different NuGet executable. Review the Windows build directory before rebuilding.'
        }
    }
    Write-Host 'PASS local NuGet CLI 8.0.1.101 version, SHA-256, Microsoft signature and process PATH'
    if ($Task -eq 'NuGet') { return }
}
if ($Task -eq 'Setup' -and !(Test-Path $flutter)) {
    New-Item -ItemType Directory -Force -Path $local | Out-Null
    if (Test-Path $env:FLUTTER_ROOT) { throw 'Incomplete SDK directory. Inspect it before retrying.' }
    $archive = "flutter_windows_$version-stable.zip"
    $zip = Join-Path $local $archive
    . (Join-Path $PSScriptRoot 'windows_verified_download.ps1')
    # Limit local downloads to avoid monopolizing the owner's connection.
    $downloadRate = if ($env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted') { '24M' } else { '3M' }
    Get-PiliVerifiedArchive -Destination $zip -ExpectedSha256 $sha256 -Fetch {
        param($candidate)
        Invoke-PiliCommand curl.exe --limit-rate $downloadRate --fail --location --proto '=https' --proto-redir '=https' --retry 2 --output $candidate "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/$archive"
    }
    # Extract in a unique owned directory; never publish a half-extracted SDK.
    $stage = Join-Path $local ('flutter-stage-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    try {
        Invoke-PiliCommand tar.exe -xf $zip -C $stage
        $stagedSdk = Join-Path $stage 'flutter'
        if (!(Test-Path -LiteralPath (Join-Path $stagedSdk 'bin/flutter.bat') -PathType Leaf)) {
            throw 'The verified Flutter archive has no expected SDK entry point.'
        }
        if ((git -C $stagedSdk rev-parse HEAD) -ne $commit -or $LASTEXITCODE) {
            throw 'Unexpected staged Flutter SDK revision.'
        }
        [IO.Directory]::Move($stagedSdk, $env:FLUTTER_ROOT)
    } finally {
        $localRoot = [IO.Path]::GetFullPath($local).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $stagePath = [IO.Path]::GetFullPath($stage)
        if (!$stagePath.StartsWith($localRoot, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Unexpected SDK staging cleanup boundary.'
        }
        if (Test-Path -LiteralPath $stagePath -PathType Container) {
            if ((Get-Item -LiteralPath $stagePath).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
                throw 'Unexpected SDK staging reparse point.'
            }
            Remove-Item -LiteralPath $stagePath -Recurse -Force
        }
    }
}
if (!(Test-Path $flutter)) { throw 'Run pwsh -File tool/windows.ps1 Setup first.' }
if ((git -C $env:FLUTTER_ROOT rev-parse HEAD) -ne $commit) { throw 'Unexpected Flutter SDK revision.' }
switch ($Task) {
    'Preview' { & ./tool/windows_widgets.ps1 -Preview -Update }
    'Compare' { & ./tool/windows_widgets.ps1 -Preview }
    'Widgets' { & ./tool/windows_widgets.ps1 }
    'Doctor' { Invoke-PiliCommand $flutter doctor -v }
    'Setup' {
        Invoke-PiliCommand $flutter --version
        Invoke-PiliCommand $flutter precache --windows
        Invoke-PiliCommand "$env:FLUTTER_ROOT\bin\dart.bat" pub get --enforce-lockfile
        $plan = & ./lib/scripts/patch.ps1 windows -WindowsPlan
        $packages = (Get-Content .dart_tool/package_config.json -Raw | ConvertFrom-Json).packages
        foreach ($target in 'framework', 'material_ui', 'cupertino_ui') {
            $base = $env:FLUTTER_ROOT
            $options = @()
            if ($target -ne 'framework') {
                $uri = ($packages | Where-Object name -eq $target).rootUri
                $packageRoot = [Uri]::new([Uri]::new("$root\.dart_tool\package_config.json"), $uri).LocalPath
                $relative = [IO.Path]::GetRelativePath($root, $packageRoot).Replace('\', '/')
                if (!$relative.StartsWith(".pilidesk/pub/hosted/pub.dev/$target-")) {
                    throw "Package outside project cache: $relative"
                }
                $base = $root
                $options = @("--directory=$relative")
            }
            $patches = @($plan[$target] | ForEach-Object { Join-Path $root $_ })
            $reversed = $patches.Clone()
            [array]::Reverse($reversed)
            git -C $base apply @options --reverse --check @reversed 2>$null
            if ($LASTEXITCODE -eq 0) {
                Write-Host "$target patches already applied"
                continue
            }
            Invoke-PiliCommand git -C $base apply @options --check @patches
            Invoke-PiliCommand git -C $base apply @options @patches
        }
    }
    'Analyze' { Invoke-PiliCommand $flutter analyze --no-pub }
    'AnalyzeGate' {
        $PSNativeCommandUseErrorActionPreference = $false
        $analysis = & $flutter analyze --no-pub 2>&1
        $analyzerExit = $LASTEXITCODE
        $analysis | Write-Host
        $log = Join-Path $local 'analyzer-gate.log'
        $analysis | Set-Content -LiteralPath $log -Encoding utf8
        Invoke-PiliCommand python -B ./tool/windows_analysis_gate.py $log ./test/windows/analyzer_baseline.json --exit-code $analyzerExit
    }
    'Test' { Invoke-PiliCommand $flutter test --no-pub }
    { $_ -in 'Build', 'Package', 'Prepare' } {
        $metadata = Join-Path $local 'release.json'
        $info = & ./tool/windows_metadata.ps1 -Tag $Tag
        $name = $info['pili.name']
        $number = $info['pili.code']
        $info | ConvertTo-Json | Set-Content -Encoding utf8 $metadata
        & ./tool/windows_package.ps1 -PrepareOnly
        if ($Task -eq 'Prepare') {
            $fixture = Join-Path $local 'qa-archive/fixture'
            $testZip = Join-Path $local 'qa-archive/fixture.zip'
            New-Item -ItemType Directory -Path "$fixture/data/assets" -Force | Out-Null
            Copy-Item -LiteralPath "$root/LICENSE","$root/NOTICE.md","$root/UPSTREAM.md","$root/WINDOWS_DEPENDENCIES.md" -Destination $fixture
            'Offline test fixture only' | Set-Content "$fixture/data/assets/测试 文件.txt" -Encoding utf8
            & ./tool/windows_archive.ps1 -Bundle $fixture -Zip $testZip
            $archive = [IO.Compression.ZipFile]::OpenRead($testZip)
            try {
                foreach ($name in 'LICENSE', 'NOTICE.md', 'UPSTREAM.md', 'WINDOWS_DEPENDENCIES.md', 'data/assets/测试 文件.txt') {
                    if (!$archive.GetEntry("PiliDesk-Win/$name")) { throw "Missing archive fixture $name" }
                }
            } finally { $archive.Dispose() }
            Write-Host 'PASS ZIP fixture with nested Unicode paths, LICENSE, NOTICE.md and Windows inventory'
            return
        }
        $r5Args = @()
        if ($env:PILIDESK_R5_ARCHIVE) { $r5Args = @('--archive', $env:PILIDESK_R5_ARCHIVE) }
        Invoke-PiliCommand python -B ./tool/windows_r5.py @r5Args
        Invoke-PiliCommand python -B ./tool/windows_build_inputs.py stage
        $env:NUGET_PACKAGES = Join-Path $local "pinned-build-inputs/global-packages"
        Invoke-PiliCommand $flutter pub get --offline --enforce-lockfile
        # Flutter passes the generated plugin registrant URI to the front
        # end. Give this generated file a stable package URI instead of an
        # absolute file:/// path. Do not modify pubspec, the lock or the SDK.
        $configPath = Join-Path $root '.dart_tool/package_config.json'
        $original = [IO.File]::ReadAllBytes($configPath)
        $packages = [Text.Encoding]::UTF8.GetString($original) | ConvertFrom-Json -AsHashtable
        if ('pilidesk_generated' -in $packages.packages.name) {
            throw 'Generated package alias conflict. Refresh the package configuration.'
        }
        $packages.packages += @{
            name = 'pilidesk_generated'
            rootUri = 'flutter_build/'
            packageUri = './'
            languageVersion = ($packages.packages | Where-Object name -eq 'PiliPlus').languageVersion
        }
        try {
            [IO.File]::WriteAllText($configPath, ($packages | ConvertTo-Json -Depth 20))
            Invoke-PiliCommand $flutter build windows --release --no-pub "--dart-define-from-file=$metadata" "--build-name=$name" "--build-number=$number"
        } finally {
            [IO.File]::WriteAllBytes($configPath, $original)
        }
        $bundle = 'build/windows/x64/runner/Release'
        & ./tool/windows_runtime.ps1 -Bundle $bundle
        & ./tool/windows_candidate.ps1 -Bundle $bundle
        & ./tool/windows_runtime.ps1 -Bundle $bundle -VerifyFinalImports
        & ./tool/check_windows.ps1 -Bundle $bundle
        $info = (Get-Item "$bundle/PiliDesk.exe").VersionInfo
        $actual = "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart).$($info.FilePrivatePart)"
        if ($actual -ne "$name.$number") { throw "Unexpected EXE version $actual" }
        if ($Task -eq 'Package') { & ./tool/windows_package.ps1 }
    }
}
