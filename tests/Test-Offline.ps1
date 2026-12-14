# Parse every PowerShell file. Only extract pure validators and mocked fixture checks.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$source = Join-Path $PSScriptRoot '..\scripts'
$pure = 'Assert-LabRunId','Get-LabPaths','Assert-LabManifest','Get-LabDifferences','Assert-LabFixture','Get-LabObservation','Assert-LabShares'
$pure += 'Assert-LabLayout','Assert-LabMetadata','Get-LabContext','Assert-LabFixtureText','Assert-LabOpenFixture'
foreach ($file in Get-ChildItem -LiteralPath $source -Filter '*.ps1') {
    $errors = $null
    $tree = [Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$errors)
    if ($errors) { throw ($errors | Out-String) }
    foreach ($fn in $tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]}, $false)) {
        if ($fn.Name -in $pure) { . ([scriptblock]::Create($fn.Extent.Text)) }
    }
}
function Expect-Rejection([scriptblock]$Action) {
    try { & $Action } catch { return }
    throw 'Expected rejection'
}
Assert-LabRunId 'R001'
Expect-Rejection { Assert-LabRunId '..\Golden' }
Expect-Rejection { Assert-LabRunId 'R000' }
$rows = @(Get-LabPaths | ForEach-Object {
    [pscustomobject]@{ relative_path=$_; size_bytes=42; sha256=('a' * 64) }
})
Assert-LabManifest $rows
$csvRows = @($rows | ConvertTo-Csv -NoTypeInformation | ConvertFrom-Csv)
if (Get-LabDifferences $csvRows $rows) { throw 'CSV round trip changed rows' }
$csvRows[0].sha256 = 'b' * 64
$delta = @(Get-LabDifferences $csvRows $rows)
if ($delta.Count -ne 1 -or $delta[0] -ne 'Work/asset-001.txt') { throw 'Delta mismatch' }
Expect-Rejection { Assert-LabManifest $rows[0..19] }
$csvRows[0].relative_path = $csvRows[1].relative_path
Expect-Rejection { Assert-LabManifest $csvRows }
$csvRows[0].relative_path = '../Evidence'
Expect-Rejection { Assert-LabManifest $csvRows }
$base = 'FAKE'
$names = 'asset-001.txt','asset-002.txt','asset-003.txt'
function Join-Path($Path, $ChildPath) { "$Path/$ChildPath" }
function Get-LabItem($Path) { [pscustomobject]@{Length=$size} }
function Get-Content($LiteralPath,[switch]$Raw,$Encoding) { $fixture }
$size = 42
$fixture = 'LAB29 FIXTURE asset-001.txt VERSION B0' + [Environment]::NewLine
Assert-LabFixture 'asset-001.txt'
Expect-Rejection { Assert-LabFixtureText 'asset-001.txt' $fixture.Trim() }
Expect-Rejection { Assert-LabFixtureText 'asset-001.txt' ($fixture + 'LAB29 BENIGN TEST MARKER') }
Expect-Rejection { Assert-LabFixtureText 'asset-001.txt' (' ' + $fixture) }
foreach ($bom in $true,$false) {
    $utf8 = [Text.UTF8Encoding]::new($bom)
    $bytes = [byte[]]($utf8.GetPreamble() + $utf8.GetBytes($fixture))
    $memory = [IO.MemoryStream]::new($bytes, $false)
    try {
        Assert-LabOpenFixture 'asset-001.txt' $memory
        if ($memory.Position -ne $bytes.Length) { throw 'Unexpected stream position' }
        $memory.Position = 0
        Expect-Rejection { Assert-LabOpenFixture 'asset-003.txt' $memory }
    } finally { $memory.Dispose() }
}
Expect-Rejection { Assert-LabFixture 'asset-004.txt' }
Expect-Rejection { Assert-LabFixture 'asset-002.txt' }
$size = 257
Expect-Rejection { Assert-LabFixture 'asset-001.txt' }
function Get-SmbShare($Name) {
    $suffix = @{LAB_WORK='\Work'; LAB_PROTECTED='\Protected'; LAB_BACKUP_READ=''}
    [pscustomobject]@{Path='R001' + $suffix[$Name]}
}
Assert-LabShares 'R001'
Expect-Rejection { Assert-LabShares 'R002' }
function Get-LabItem($Path, [switch]$Directory) {
    if ($Path -like '*003.txt' -and $missing) { throw [System.Management.Automation.ItemNotFoundException]::new() }
    if ($Path -like '*004.txt') { throw 'Access denied' }
    [pscustomobject]@{Length=42}
}
function Get-FileHash($LiteralPath, $Algorithm) {
    $value = if ($LiteralPath -like '*00[12].txt') { 'b' } else { 'a' }
    [pscustomobject]@{Hash=$value * 64}
}
$missing = $false
$first = Get-LabObservation 'FAKE' $rows
if ($first.ThresholdReached -or $first.Changed.Count -ne 2 -or $first.Failed.Count -ne 1) {
    throw 'FIM must distinguish read failures from changes'
}
$missing = $true
$second = Get-LabObservation 'FAKE' $rows
if (-not $second.ThresholdReached -or $second.Changed.Count -ne 3 -or
    $second.Changed -notcontains 'Work/asset-003.txt:MISSING_AT_PATH') { throw 'FIM threshold' }
function Get-LabItem($Path, [switch]$Directory) {
    if ($Path -like 'D:\LAB\Runs*') { throw 'Original data unavailable' }
    [pscustomobject]@{FullName=$Path;Length=64}
}
function Get-ChildItem($LiteralPath,[switch]$Force) {
    foreach ($entry in $entries) { [pscustomobject]@{Name=$entry} }
}
function Get-FileHash($LiteralPath, $Algorithm) {
    $hash = if ($LiteralPath -eq $altered) { 'e' } else { 'a' }
    [pscustomobject]@{Hash=$hash * 64}
}
$ctx = Get-LabContext R001 -Recovery
if ($ctx.Root -ne 'D:\LAB\Recovery\R001') { throw 'Recovery checked wrong path' }
$entries = 'Work','Protected','Meta'
Assert-LabLayout $ctx.Root
$entries += 'unapproved'
Expect-Rejection { Assert-LabLayout $ctx.Root }
$entries = 'Work','Protected'
Assert-LabLayout 'FAKE' -Golden
Expect-Rejection { Assert-LabLayout $ctx.Root }
$entries = 'manifest.csv','folder-acl.csv','source_utc.txt'
$altered = ''
Assert-LabMetadata $ctx.Root $ctx.Evidence
foreach ($entryName in $entries) {
    $altered = "$($ctx.Root)\Meta\$entryName"
    Expect-Rejection { Assert-LabMetadata $ctx.Root $ctx.Evidence }
}
$altered = ''
$entries += 'extra'
Expect-Rejection { Assert-LabMetadata $ctx.Root $ctx.Evidence }
Write-Output 'PowerShell syntax, runs, manifests, mock shares, fixtures, FIM and recovery checks OK'
