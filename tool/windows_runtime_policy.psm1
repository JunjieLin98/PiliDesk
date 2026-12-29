# External Windows runtime policy. These names are prerequisites, never payload.
function ConvertTo-PiliV14Version([string]$Value) {
    if ($Value -cnotmatch '^14\.(?:0|[1-9]\d{0,4})\.(?:0|[1-9]\d{0,4})\.(?:0|[1-9]\d{0,4})$') {
        throw "Invalid four-part VC v14 version: $Value"
    }
    $parsed = [version]$Value
    if ($parsed.Minor -gt 65535 -or $parsed.Build -gt 65535 -or $parsed.Revision -gt 65535) {
        throw 'VC runtime version exceeds the installer Word component limits.'
    }
    return $parsed
}

function Assert-PiliRuntimeNames([string[]]$Actual,[string[]]$Expected) {
    if ($Actual.Count -ne $Expected.Count -or (Compare-Object $Expected $Actual -CaseSensitive)) {
        throw 'Unexpected external runtime inventory.'
    }
}

function Get-PiliRuntimePolicy {
    param([Parameter(Mandatory)][string]$LockPath)
    $lock = Get-Content -LiteralPath $LockPath -Raw | ConvertFrom-Json -AsHashtable
    $policy = $lock.external_runtime
    if ($policy -isnot [System.Collections.IDictionary] -or $policy.Count -ne 4 -or
        $policy.vcFiles -isnot [System.Collections.IList] -or
        $policy.windowsFiles -isnot [System.Collections.IList]) {
        throw 'Missing locked external runtime policy.'
    }
    Assert-PiliRuntimeNames -Actual @($policy.vcFiles) -Expected @('msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')
    Assert-PiliRuntimeNames -Actual @($policy.windowsFiles) -Expected @('d3dcompiler_47.dll')
    if ($policy.vcMinimum -cne '14.44.35211.0' -or
        $policy.vcDownloadUrl -cne 'https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist/') {
        throw 'Unexpected verified runtime floor or official runtime download address.'
    }
    $external = @($policy.vcFiles) + @($policy.windowsFiles)
    if (@($lock.app | Where-Object { $_ -in $external }).Count -or @($lock.dlls.Keys | Where-Object { $_ -in $external }).Count) {
        throw 'External runtime files are forbidden in the app-local inventory.'
    }
    return $policy
}

function Get-PiliRuntimeMinimum {
    param(
        [Parameter(Mandatory)]$Policy,
        [Parameter(Mandatory)][string]$ToolsetVersion,
        [Parameter(Mandatory)][string[]]$RedistVersions
    )
    if ($RedistVersions.Count -ne 3) { throw 'Expected all three verified VC file versions.' }
    if ($ToolsetVersion -cmatch '^14\.\d+\.\d+$') { $ToolsetVersion += '.0' }
    $all = @($Policy.vcMinimum, $ToolsetVersion) + $RedistVersions
    $versions = @($all | ForEach-Object { ConvertTo-PiliV14Version $_ })
    return ($versions | Sort-Object -Descending | Select-Object -First 1).ToString()
}

function New-PiliRuntimeManifest {
    param([Parameter(Mandatory)]$Policy,[Parameter(Mandatory)][string]$Minimum)
    if ((ConvertTo-PiliV14Version $Minimum) -lt (ConvertTo-PiliV14Version $Policy.vcMinimum)) {
        throw 'VC runtime prerequisite cannot be below the verified floor.'
    }
    return [ordered]@{
        schema = 'pilidesk.windows.runtime-prerequisites.v1'
        architecture = 'x64'
        deployment = 'system'
        vcMinimum = $Minimum
        vcFiles = @($Policy.vcFiles)
        windowsFiles = @($Policy.windowsFiles)
        vcDownloadUrl = $Policy.vcDownloadUrl
    }
}

function Read-PiliRuntimeManifest {
    param([Parameter(Mandatory)]$Policy,[Parameter(Mandatory)][string]$Path,[string]$ExpectedMinimum)
    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
    if ($manifest -isnot [System.Collections.IDictionary] -or $manifest.Count -ne 7 -or
        $manifest.schema -cne 'pilidesk.windows.runtime-prerequisites.v1' -or
        $manifest.architecture -cne 'x64' -or $manifest.deployment -cne 'system' -or
        $manifest.vcDownloadUrl -cne $Policy.vcDownloadUrl -or
        $manifest.vcMinimum -isnot [string] -or
        $manifest.vcFiles -isnot [System.Collections.IList] -or
        $manifest.windowsFiles -isnot [System.Collections.IList]) {
        throw 'Invalid external runtime manifest.'
    }
    $null = New-PiliRuntimeManifest -Policy $Policy -Minimum $manifest.vcMinimum
    Assert-PiliRuntimeNames -Actual @($manifest.vcFiles) -Expected @($Policy.vcFiles)
    Assert-PiliRuntimeNames -Actual @($manifest.windowsFiles) -Expected @($Policy.windowsFiles)
    if ($ExpectedMinimum -and $manifest.vcMinimum -cne $ExpectedMinimum) {
        throw 'Runtime prerequisite does not match verified build toolchain.'
    }
    return $manifest
}

function Get-PiliBundledExternalRuntime {
    param([Parameter(Mandatory)][string]$Bundle,[Parameter(Mandatory)]$Policy)
    $root = (Resolve-Path -LiteralPath $Bundle).Path
    if ((Get-Item -LiteralPath $root).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected bundle reparse point.'
    }
    $names = @($Policy.vcFiles) + @($Policy.windowsFiles)
    $items = @(Get-ChildItem -LiteralPath $root -Force -Recurse)
    if (@($items | Where-Object { $_.PSIsContainer -and $_.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint) }).Count) {
        throw 'Linked directory in runtime bundle.'
    }
    return @($items | Where-Object { $_.Name -in $names })
}

function Assert-PiliExternalRuntimeAbsent {
    param([Parameter(Mandatory)][string]$Bundle,[Parameter(Mandatory)]$Policy)
    $found = @(Get-PiliBundledExternalRuntime -Bundle $Bundle -Policy $Policy)
    if ($found.Count) { throw "External Microsoft runtime file present in app payload: $($found.Name -join ', ')" }
}

function Move-PiliExternalRuntime {
    param(
        [Parameter(Mandatory)][string]$Bundle,
        [Parameter(Mandatory)]$Policy,
        [Parameter(Mandatory)][string]$Quarantine,
        [Parameter(Mandatory)][AllowEmptyCollection()][hashtable]$KnownHashes
    )
    $root = (Resolve-Path -LiteralPath $Bundle).Path
    $files = @(Get-PiliBundledExternalRuntime -Bundle $root -Policy $Policy)
    if (!$files.Count) { return }
    $destination = [IO.Path]::GetFullPath($Quarantine)
    if ($destination -ieq $root -or $destination.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase) -or
        (Test-Path -LiteralPath $destination)) {
        throw 'Unsafe or reused runtime quarantine directory.'
    }
    # Verify all four possible files before moving any. A nested, linked or
    # unknown build artifact must fail closed, never be silently deleted.
    foreach ($file in $files) {
        if ($file.PSIsContainer -or $file.DirectoryName -ine $root -or $file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected external runtime location: $($file.Name)"
        }
        $digest = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        if ($digest -notin @($KnownHashes[$file.Name])) {
            throw "Unknown build-intermediate external runtime: $($file.Name)"
        }
    }
    New-Item -ItemType Directory -Path $destination -ErrorAction Stop | Out-Null
    if ((Get-Item -LiteralPath $destination).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
        throw 'Unexpected runtime quarantine reparse point.'
    }
    foreach ($file in $files) {
        Move-Item -LiteralPath $file.FullName -Destination (Join-Path $destination $file.Name)
    }
    Assert-PiliExternalRuntimeAbsent -Bundle $root -Policy $Policy
}
Export-ModuleMember -Function Get-PiliRuntimePolicy,Get-PiliRuntimeMinimum,New-PiliRuntimeManifest,Read-PiliRuntimeManifest,Assert-PiliExternalRuntimeAbsent,Move-PiliExternalRuntime
