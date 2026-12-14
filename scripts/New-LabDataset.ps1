#Requires -Version 5.1
[CmdletBinding()]
param([string]$RunId = 'R001')
. "$PSScriptRoot\Lab.Common.ps1"
Assert-LabMachine FS01
Assert-LabRunId $RunId
$gold = 'D:\LAB\Golden'
$run = "D:\LAB\Runs\$RunId"
$ev = "D:\LAB\Evidence\$RunId"
foreach ($dir in 'D:\LAB','D:\LAB\Runs','D:\LAB\Evidence','D:\LAB\Recovery') {
    $null = Get-LabItem $dir -Directory
}
Assert-LabNew $run
Assert-LabNew $ev
if ($RunId -eq 'R001') {
    Assert-LabNew $gold
    New-Item -ItemType Directory -Path $gold,"$gold\Work","$gold\Protected" | Out-Null
    1..20 | ForEach-Object {
        $name = 'asset-{0:D3}.txt' -f $_
        Set-Content -LiteralPath "$gold\Work\$name" -Value "LAB29 FIXTURE $name VERSION B0" -Encoding UTF8
    }
    Set-Content -LiteralPath "$gold\Protected\sentinel.txt" -Value 'LAB29 PROTECTED B0' -Encoding UTF8
}
Assert-LabLayout $gold -Golden
$source = @(Get-LabRows $gold)
foreach ($row in $source) {
    $name = Split-Path $row.relative_path -Leaf
    $expected = if ($name -eq 'sentinel.txt') { 'LAB29 PROTECTED B0' } else { "LAB29 FIXTURE $name VERSION B0" }
    if ((Get-Content -LiteralPath (Join-Path $gold $row.relative_path) -Raw).Trim() -cne $expected) {
        throw "Invalid Golden fixture: $name"
    }
}
New-Item -ItemType Directory -Path $run,"$run\Meta",$ev | Out-Null
Copy-Item -LiteralPath "$gold\Work","$gold\Protected" -Destination $run -Recurse
if (Get-LabDifferences $source @(Get-LabRows $run)) { throw 'Copy verification failed' }
Write-Output "Created $RunId with 21 fixtures. Apply and check ACLs before baseline."
