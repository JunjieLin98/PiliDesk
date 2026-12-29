# Fresh install-directory qualification for a verified local/hosted package.
# Never launch the application, install a system dependency or use a user profile.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ArtifactDirectory,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string] $ExpectedCommit,
    [string] $ReportPath
)
$ErrorActionPreference = 'Stop'
$dist = (Resolve-Path -LiteralPath $ArtifactDirectory).Path
if ([string]::IsNullOrWhiteSpace($ReportPath)) { $ReportPath = Join-Path $dist 'WINDOWS_INSTALLER_QUALIFICATION.json' }
$report = [IO.Path]::GetFullPath($ReportPath)
if (Test-Path -LiteralPath $report) { throw 'Qualification report already exists; use a fresh report path.' }
if (Get-Process -Name PiliDesk -ErrorAction SilentlyContinue) { throw 'PiliDesk already running; do not close it for qualification.' }
$setup = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_setup.exe')
$portable = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_portable.zip')
$nativeSource = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_native-source.zip')
$checksums = @(Get-ChildItem -LiteralPath $dist -File -Filter 'PiliDesk_windows_*_x64_SHA256SUMS.txt')
if ($setup.Count -ne 1 -or $portable.Count -ne 1 -or $nativeSource.Count -ne 1 -or $checksums.Count -ne 1) {
    throw 'Expected exactly one versioned package and checksum set.'
}
$prefix = $setup[0].Name -creplace '_setup\.exe$', ''
if ($prefix -cnotmatch '^PiliDesk_windows_\d+\.\d+\.\d+\+\d+_x64$' -or
    $portable[0].Name -cne "${prefix}_portable.zip" -or
    $nativeSource[0].Name -cne "${prefix}_native-source.zip" -or
    $checksums[0].Name -cne "${prefix}_SHA256SUMS.txt") {
    throw 'Mixed package versions.'
}
$hashes = [ordered]@{}
foreach ($line in Get-Content -LiteralPath $checksums[0].FullName) {
    if ($line -notmatch '^([a-fA-F0-9]{64})  ([A-Za-z0-9._+-]+)$' -or $hashes.Contains($Matches[2])) {
        throw 'Invalid checksum manifest.'
    }
    $hashes[$Matches[2]] = $Matches[1].ToLowerInvariant()
}
if ($hashes.Count -ne 3) { throw 'Unexpected checksum inventory.' }
foreach ($artifact in @($setup[0], $portable[0], $nativeSource[0])) {
    if (!$hashes.Contains($artifact.Name) -or
        (Get-FileHash -LiteralPath $artifact.FullName -Algorithm SHA256).Hash -ine $hashes[$artifact.Name]) {
        throw "Package checksum mismatch: $($artifact.Name)"
    }
}
Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
$lockPath = Join-Path $PSScriptRoot 'windows_native_candidate.json'
$policy = Get-PiliRuntimePolicy -LockPath $lockPath
$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
$externalNames = @($policy.vcFiles) + @($policy.windowsFiles)
$expectedPe = @($lock.app) + @($lock.dlls.Keys)
$expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
$actualPe = @()
$buildText = $null
$runtimeText = $null
$archive = [IO.Compression.ZipFile]::OpenRead($portable[0].FullName)
try {
    foreach ($entry in $archive.Entries) {
        if ($entry.FullName -cnotmatch '^PiliDesk-Win/(.+)$') { throw 'Invalid portable archive root.' }
        $name = $Matches[1]
        if ($name -match '[:\\]' -or $name.Split('/') -contains '..' -or
            $name.Split('/') -contains '.' -or $name.Split('/') -contains '' -or
            $expected.ContainsKey($name)) { throw "Unsafe or duplicate portable entry: $name" }
        if ([IO.Path]::GetFileName($name) -in $externalNames) { throw 'External runtime is present in portable archive.' }
        $stream = $entry.Open()
        try { $expected.Add($name, (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant()) }
        finally { $stream.Dispose() }
        if ([IO.Path]::GetExtension($name) -in '.exe','.dll') { $actualPe += $name }
        if ($name -cin @('PILIDESK_BUILD.json','WINDOWS_RUNTIME.json')) {
            $reader = [IO.StreamReader]::new($entry.Open())
            try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
            if ($name -ceq 'PILIDESK_BUILD.json') { $buildText = $text } else { $runtimeText = $text }
        }
    }
} finally { $archive.Dispose() }
if ($expected.Count -le 0 -or $actualPe.Count -ne 35 -or (Compare-Object $expectedPe $actualPe)) {
    throw 'Invalid portable PE inventory.'
}
if (!$expected.ContainsKey('WINDOWS_NATIVE.json') -or
    $expected['WINDOWS_NATIVE.json'] -ine (Get-FileHash -LiteralPath $lockPath).Hash) {
    throw 'Portable candidate lock differs from the source lock.'
}
if (!$buildText -or !$runtimeText) { throw 'Missing portable metadata.' }
$build = $buildText | ConvertFrom-Json
if ($build.'pili.hash' -cne $ExpectedCommit -or $build.'pili.dirty' -isnot [bool] -or $build.'pili.dirty' -ne $false -or
    $prefix -cne "PiliDesk_windows_$($build.'pili.name')+$($build.'pili.code')_x64") {
    throw 'Portable build identity does not match the intended clean commit.'
}

function Capture-UserInstallFootprint {
    $data = [ordered]@{}
    $appIds = @('18b97e9e-0517-4e88-bf9b-55b3a8cd3126_is1','{18b97e9e-0517-4e88-bf9b-55b3a8cd3126}_is1')
    foreach ($hive in 'HKCU:','HKLM:') {
        foreach ($subkey in 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
            foreach ($appId in $appIds) {
                $key = "$hive\$subkey\$appId"
                $exists = Test-Path -LiteralPath $key
                $data[$key] = @{ exists = $exists; install = if ($exists) { (Get-Item -LiteralPath $key).GetValue('InstallLocation') } else { $null } }
            }
        }
    }
    foreach ($folderName in 'Desktop','Programs','Startup','CommonDesktopDirectory','CommonPrograms','CommonStartup') {
        $folder = [Environment]::GetFolderPath($folderName)
        if (!$folder) { continue }
        $path = Join-Path $folder 'PiliDesk.lnk'
        $data[$path] = if (Test-Path -LiteralPath $path -PathType Leaf) { (Get-FileHash -LiteralPath $path).Hash } else { $null }
    }
    return ($data | ConvertTo-Json -Compress -Depth 4)
}

function Compare-InstalledFiles {
    $actual = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($file in Get-ChildItem -LiteralPath $target -File -Force -Recurse) {
        $name = [IO.Path]::GetRelativePath($target,$file.FullName).Replace('\','/')
        if ($name -match '^unins\d{3}\.(exe|dat|msg)$') { continue }
        if ($file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { throw "Unexpected linked installed file: $name" }
        $actual.Add($name,(Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant())
    }
    if ($actual.Count -ne $expected.Count) { throw "Installed file count $($actual.Count) differs from portable $($expected.Count)." }
    foreach ($name in $expected.Keys) {
        if (!$actual.ContainsKey($name) -or $actual[$name] -cne $expected[$name]) {
            throw "Installed file differs from portable archive: $name"
        }
    }
    return $actual.Count
}

function Invoke-Install([string]$Phase) {
    $log = Join-Path $scratch "$Phase.log"
    $process = Start-Process -FilePath $setup[0].FullName -ArgumentList @(
        '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/PILIDESKQA=1',
        ('/DIR="'+$target+'"'),('/LOG="'+$log+'"')
    ) -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Installer phase $Phase returned $($process.ExitCode)." }
    $count = Compare-InstalledFiles
    if ((Capture-UserInstallFootprint) -cne $before) { throw 'QA install changed user registration or shortcuts.' }
    Write-Host "PASS $($Phase): $count exact portable payload hashes."
}

function Invoke-Uninstall {
    $uninstallers = @(Get-ChildItem -LiteralPath $target -File -Filter 'unins*.exe')
    if ($uninstallers.Count -ne 1) { throw 'Missing or ambiguous uninstaller.' }
    $log = Join-Path $scratch 'uninstall.log'
    $process = Start-Process -FilePath $uninstallers[0].FullName -ArgumentList @(
        '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/LOG="'+$log+'"')
    ) -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Uninstaller returned $($process.ExitCode)." }
    $deadline = (Get-Date).AddSeconds(10)
    while ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force -Recurse -File) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 200
    }
    if ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force -Recurse -File)) {
        throw 'QA uninstall left files.'
    }
    if ((Capture-UserInstallFootprint) -cne $before) { throw 'QA uninstall changed user registration or shortcuts.' }
    Write-Host 'PASS silent uninstall and unchanged user registration/shortcuts.'
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pilidesk-install-qa-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
$target = Join-Path $scratch 'installed'
$uninstalled = $false
try {
    $runtimeManifestPath = Join-Path $scratch 'runtime.json'
    $runtimeText | Set-Content -LiteralPath $runtimeManifestPath -Encoding utf8
    $runtime = Read-PiliRuntimeManifest -Policy $policy -Path $runtimeManifestPath
    $before = Capture-UserInstallFootprint
    Invoke-Install 'install'
    Invoke-Install 'same-version-reinstall'
    Invoke-Uninstall
    $uninstalled = $true
    [ordered]@{
        schema = 'pilidesk.windows.installer-qualification.v1'
        environment = if ($env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted') { 'github-hosted' } else { 'local' }
        cleanInstallDirectory = $true
        cleanOperatingSystemWithNoRuntime = $false
        commit = $ExpectedCommit
        version = $prefix
        payloadFileCount = $expected.Count
        peFileCount = $actualPe.Count
        runtimeMinimum = $runtime.vcMinimum
        checksums = $hashes
        install = 'pass'
        reinstall = 'pass'
        uninstall = 'pass'
        userRegistrationAndShortcutsUnchanged = $true
        appLaunched = $false
    } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $report -Encoding utf8
    Write-Host 'PASS verified installer qualification report.'
} finally {
    $base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if (!$resolved.StartsWith("$base\pilidesk-install-qa-", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Refusing to clean unexpected installer qualification path.'
    }
    # If a verification failed after a partial install, run only the actual
    # uninstaller in our fresh QA target before removing its scratch material.
    if (!$uninstalled -and (Test-Path -LiteralPath $target -PathType Container)) {
        $uninstallers = @(Get-ChildItem -LiteralPath $target -File -Filter 'unins*.exe')
        if ($uninstallers.Count -eq 1) {
            try { Invoke-Uninstall } catch { Write-Warning 'Failed QA installation could not be fully uninstalled.' }
        }
    }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
