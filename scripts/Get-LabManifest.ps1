#Requires -Version 5.1
[CmdletBinding()]
param([string]$RunId = 'R001', [ValidateSet('B0','Approved','Recovery')][string]$Mode = 'B0')
. "$PSScriptRoot\Lab.Common.ps1"
Assert-LabMachine FS01
$context = Get-LabContext $RunId -Recovery:($Mode -eq 'Recovery')
$root = $context.Root
$ev = $context.Evidence
$meta = "$root\Meta"
$baseline = "$ev\B0-manifest.csv"
Assert-LabLayout $root
if ($Mode -ne 'Recovery') { Assert-LabShares $root }
$rows = @(Get-LabRows $root | Sort-Object relative_path)
$utc = [DateTime]::UtcNow.ToString('o')
if ($Mode -eq 'B0') {
    Assert-LabNew $baseline
    Assert-LabNew "$ev\B0-source_utc.txt"
    Assert-LabNew "$ev\B0-folder-acl.csv"
    Assert-LabLayout 'D:\LAB\Golden' -Golden
    if (Get-ChildItem -LiteralPath $meta -Force) { throw 'Meta must be empty' }
    if (Get-LabDifferences @(Get-LabRows 'D:\LAB\Golden') $rows) { throw 'Not clean B0' }
    $acls = foreach ($part in 'Work','Protected') {
        $acl = Get-Acl -LiteralPath "$root\$part"
        [pscustomobject]@{ part = $part; Owner = $acl.Owner; Sddl = $acl.Sddl }
    }
    $acls | Export-Csv -LiteralPath "$meta\folder-acl.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
    $rows | Export-Csv -LiteralPath "$meta\manifest.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
    $utc | Out-File -LiteralPath "$meta\source_utc.txt" -Encoding UTF8 -NoClobber
    foreach ($name in 'source_utc.txt','folder-acl.csv','manifest.csv') {
        [IO.File]::Copy("$meta\$name", "$ev\B0-$name", $false)
    }
    Assert-LabMetadata $root $ev
    Write-Output "$utc SOURCE_CLEAN"
    Write-Output (Get-FileHash -LiteralPath $baseline -Algorithm SHA256).Hash
    return
}
Assert-LabMetadata $root $ev
$delta = @(Get-LabDifferences @(Import-Csv -LiteralPath $baseline) $rows)
if ($Mode -eq 'Approved') {
    if ($delta.Count -ne 1 -or $delta[0] -cne 'Work/asset-020.txt') { throw 'Expected only TC12 fixture change' }
    if ((Get-Content -LiteralPath "$root\Work\asset-020.txt" -Raw).Trim() -cne 'LAB29 FIXTURE asset-020.txt VERSION B1') {
        throw 'Unexpected TC12 version'
    }
}
$rows | Export-Csv -LiteralPath "$ev\$Mode-manifest.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
if ($Mode -eq 'Recovery' -and $delta.Count) { throw "B0 mismatch: $delta" }
Write-Output "$utc $Mode inventory verified. Verify ACLs and effective access separately."
