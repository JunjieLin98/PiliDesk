# Run the native presentation-state assertions with the verified x64 toolchain.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$isHosted = $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted'
$product = if ($isHosted) { 'Microsoft.VisualStudio.Product.Enterprise' } else { '*' }
$instance = @((& $vswhere -latest -products $product -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json | ConvertFrom-Json) | Where-Object { $_.isComplete -eq $true -and $_.installationVersion -match '^17\.' -and !$_.isPrerelease })
if ($LASTEXITCODE -or $instance.Count -ne 1) { throw 'Expected one complete VS2022 x64 compiler for native tests.' }
$cmakeDir = Join-Path $instance[0].installationPath 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin'
$cmake = Join-Path $cmakeDir 'cmake.exe'
$ctest = Join-Path $cmakeDir 'ctest.exe'
foreach ($exe in $cmake, $ctest) { if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing expected native test tool: $exe" } }
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-native-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    & $cmake -S (Join-Path $root 'test/windows') -B $scratch -G 'Visual Studio 17 2022' -A x64 "-DCMAKE_GENERATOR_INSTANCE=$($instance[0].installationPath)"
    if ($LASTEXITCODE) { throw 'Native test configuration failed.' }
    & $cmake --build $scratch --config Debug
    if ($LASTEXITCODE) { throw 'Native test build failed.' }
    & $ctest --test-dir $scratch -C Debug --output-on-failure --no-tests=error
    if ($LASTEXITCODE) { throw 'Native assertions failed.' }
} finally {
    $base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if (!$resolved.StartsWith("$base\pilidesk-native-tests-", [StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected native test cleanup path.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
