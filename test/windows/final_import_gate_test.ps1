$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$build = Get-Content -LiteralPath "$root/tool/windows.ps1" -Raw
$stage = $build.IndexOf('& ./tool/windows_candidate.ps1 -Bundle $bundle')
$verify = $build.IndexOf('& ./tool/windows_runtime.ps1 -Bundle $bundle -VerifyFinalImports')
if ($stage -lt 0 -or $verify -le $stage) { throw 'Final staged PE imports are not verified after R5 substitution.' }
Import-Module "$root/tool/windows_pe_import_policy.psm1" -Force
$system = @('kernel32.dll','api-ms-win-crt-runtime-l1-1-0.dll')
$bundle = @('pili.dll','libc++.dll')
$external = @('vcruntime140.dll')
$report = @(
  '  Image has the following dependencies:', '', '    KERNEL32.dll', '    pili.dll', '    libc++.dll', '',
  '  Image has the following delay load dependencies:', '', '    VCRUNTIME140.dll',
  '    api-ms-win-crt-runtime-l1-1-0.dll', '', '  Summary', '', '        1000 .text'
)
$imports = @(Get-PiliDumpDependencies -Output $report)
if ($imports.Count -ne 5) { throw 'Direct/delay import parser lost an entry.' }
Assert-PiliImportClosure -Image 'fixture.exe' -Imports $imports -BundledNames $bundle -SystemNames $system -ExternalNames $external
foreach ($bad in 'missing_fixture.dll','VCRUNTIME140D.dll','jvm.dll','vcruntime140_1.dll','../pili.dll') {
    try {
        Assert-PiliImportClosure -Image 'fixture.exe' -Imports @($bad) -BundledNames $bundle -SystemNames $system -ExternalNames $external
        throw "Unexpected import accepted: $bad"
    } catch {
        if ($_.Exception.Message -notmatch 'unapproved|debug|invalid') { throw }
    }
}
Write-Host 'PASS final PE gate ordering, direct and delay imports, missing/debug/path imports rejected'
