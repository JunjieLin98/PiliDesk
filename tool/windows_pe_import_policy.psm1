# Static x64 PE direct/delay import closure of the final, hash-verified bundle.
function Get-PiliDumpDependencies {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Output)
    $inDependencies = $false
    $seen = $false
    $imports = [Collections.Generic.List[string]]::new()
    foreach ($line in $Output) {
        if ($line -match 'LNK\d{4}') { throw 'Invalid dumpbin diagnostic while reading imports.' }
        if ($line -match '^\s*Image has the following (?:delay load )?dependencies:\s*$') {
            $seen = $true
            $inDependencies = $true
            continue
        }
        if ($line -match '^\s*Summary\s*$') { break }
        if (!$inDependencies -or [string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -notmatch '^\s+([A-Za-z0-9._+-]+\.dll)\s*$') { throw 'Invalid or unrecognized dependency entry in dumpbin output.' }
        $imports.Add($Matches[1])
    }
    if (!$seen -or !$imports.Count) { throw 'No recognized direct or delay import section in dumpbin output.' }
    return $imports.ToArray()
}

function Assert-PiliImportClosure {
    param(
        [Parameter(Mandatory)][string]$Image,
        [Parameter(Mandatory)][string[]]$Imports,
        [Parameter(Mandatory)][string[]]$BundledNames,
        [Parameter(Mandatory)][string[]]$SystemNames,
        [string[]]$ExternalNames = @()
    )
    foreach ($dependency in $Imports) {
        if ($dependency -notmatch '^[A-Za-z0-9._+-]+\.dll$') { throw "Invalid import name in $Image`: $dependency" }
        if ($dependency -match '^(?:vcruntime\d+(?:_\d+)?d|msvcp\d+(?:_\d+)?d|msvcr\d+d|ucrtbased|mfc\d+u?d|mfcm\d+u?d|vcomp\d+d)\.dll$') {
            throw "Debug runtime imported by $Image`: $dependency"
        }
        if ($dependency -in $BundledNames -or $dependency -in $SystemNames -or $dependency -in $ExternalNames) { continue }
        throw "Unapproved or missing import in $Image`: $dependency"
    }
}

function Assert-PiliPe64 {
    param([Parameter(Mandatory)][string]$Path)
    $file = Get-Item -LiteralPath $Path
    if ($file.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { throw "Unexpected PE reparse point: $Path" }
    $stream = [IO.File]::OpenRead($file.FullName)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { throw "Invalid PE DOS signature: $Path" }
        $stream.Position = 0x3C
        $offset = $reader.ReadUInt32()
        if ($offset -lt 64 -or $offset -gt $stream.Length - 26) { throw "Invalid PE header offset: $Path" }
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) { throw "Expected AMD64 PE: $Path" }
        $stream.Position = $offset + 24
        if ($reader.ReadUInt16() -ne 0x20B) { throw "Expected PE32+ optional header: $Path" }
    } finally { $reader.Dispose() }
}

function Assert-PiliFinalImports {
    param(
        [Parameter(Mandatory)][string]$Bundle,
        [Parameter(Mandatory)][string]$Dumpbin,
        [Parameter(Mandatory)][string]$LockPath,
        [Parameter(Mandatory)][string]$SystemImportsPath
    )
    $directory = (Resolve-Path -LiteralPath $Bundle).Path
    if ((Get-Item -LiteralPath $directory).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected final bundle reparse point.' }
    if (!(Test-Path -LiteralPath $Dumpbin -PathType Leaf)) { throw 'Missing verified dumpbin.' }
    Import-Module "$PSScriptRoot/windows_runtime_policy.psm1" -Force
    $policy = Get-PiliRuntimePolicy -LockPath $LockPath
    $null = Read-PiliRuntimeManifest -Policy $policy -Path (Join-Path $directory 'WINDOWS_RUNTIME.json')
    Assert-PiliExternalRuntimeAbsent -Bundle $directory -Policy $policy
    $external = @($policy.vcFiles) + @($policy.windowsFiles)
    $lock = Get-Content -LiteralPath $LockPath -Raw | ConvertFrom-Json -AsHashtable
    $expected = @($lock.app) + @($lock.dlls.Keys)
    $files = @(Get-ChildItem -LiteralPath $directory -File -Recurse -Force | Where-Object Extension -in '.exe','.dll')
    $actual = @($files | ForEach-Object { [IO.Path]::GetRelativePath($directory, $_.FullName) })
    if ($expected.Count -ne 35 -or $actual.Count -ne 35 -or (Compare-Object $expected $actual)) { throw 'Final PE inventory differs from locked 35-file inventory.' }
    $system = @(Get-Content -LiteralPath $SystemImportsPath -Raw | ConvertFrom-Json)
    if (@($system | Where-Object { $_ -in $external }).Count) { throw 'External runtime names must be separately declared.' }
    $all = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($file in $files) {
        Assert-PiliPe64 -Path $file.FullName
        $output = @(& $Dumpbin /dependents $file.FullName)
        if ($LASTEXITCODE) { throw "Cannot inspect final PE: $($file.Name)" }
        $imports = @(Get-PiliDumpDependencies -Output $output)
        Assert-PiliImportClosure -Image $file.Name -Imports $imports -BundledNames $expected -SystemNames $system -ExternalNames $external
        foreach ($dependency in $imports) { [void]$all.Add($dependency) }
    }
    Write-Host "PASS final x64 PE static direct/delay imports: $($files.Count) images, $($all.Count) distinct imports; bundled, explicit Windows OS/API-set or locked external runtime only."
}
Export-ModuleMember -Function Get-PiliDumpDependencies,Assert-PiliImportClosure,Assert-PiliPe64,Assert-PiliFinalImports
