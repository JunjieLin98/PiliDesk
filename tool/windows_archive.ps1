# Use the same verified archive path for a release bundle and offline QA fixtures.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Bundle,
    [Parameter(Mandatory)] [string] $Zip
)
$ErrorActionPreference = 'Stop'
$bundle = (Resolve-Path -LiteralPath $Bundle).Path
$zip = [IO.Path]::GetFullPath($Zip)
$temporary = "$zip.$([guid]::NewGuid()).tmp"
$archive = [IO.Compression.ZipFile]::Open($temporary, 'Create')
$expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
try {
    foreach ($file in Get-ChildItem -LiteralPath $bundle -Force -Recurse -File) {
        $name = 'PiliDesk-Win/' + [IO.Path]::GetRelativePath($bundle, $file.FullName).Replace('\','/')
        $expected[$name] = (Get-FileHash -LiteralPath $file.FullName).Hash
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $name) | Out-Null
    }
} finally { $archive.Dispose() }
$archive = [IO.Compression.ZipFile]::OpenRead($temporary)
try {
    foreach ($entry in $archive.Entries) {
        $stream = $entry.Open()
        try { $hash = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
        if ($expected[$entry.FullName] -ne $hash) { throw "ZIP mismatch: $($entry.FullName)" }
        $null = $expected.Remove($entry.FullName)
    }
    if (!$archive.Entries.Count) { throw 'Empty archive' }
    if ($expected.Count) { throw "Incomplete ZIP: $($expected.Keys)" }
} finally { $archive.Dispose() }
Move-Item -LiteralPath $temporary -Destination $zip -Force
