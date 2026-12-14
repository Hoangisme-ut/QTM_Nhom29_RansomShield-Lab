#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Execute)
. "$PSScriptRoot\Lab.Common.ps1"
$base = '\\10.29.10.10\LAB_WORK'
$names = 'asset-001.txt','asset-002.txt','asset-003.txt'

function Assert-LabClient {
    Assert-LabMachine CL01
    $connection = @(Get-CimInstance Win32_NetworkConnection | Where-Object {
        $_.LocalName -eq 'Z:' -and $_.RemoteName -eq $base -and $_.UserName -eq 'FS01\lab_user01'
    })
    if ($connection.Count -ne 1) { throw 'Check Z: mapping and FS01\lab_user01' }
    $null = Get-LabItem $base -Directory
}

function Assert-LabFixtureText([string]$Name, [string]$Text) {
    $expected = "LAB29 FIXTURE $Name VERSION B0" + [Environment]::NewLine
    if ($Name -cnotin $names -or -not [string]::Equals($Text, $expected, [StringComparison]::Ordinal)) {
        throw "Not a clean fixture: $Name"
    }
}

function Assert-LabOpenFixture([string]$Name, [IO.Stream]$Stream) {
    if ($Stream.Position -ne 0 -or $Stream.Length -gt 256) { throw 'Fixture size or position changed' }
    $reader = [IO.StreamReader]::new($Stream, [Text.UTF8Encoding]::new($true, $true), $false, 256, $true)
    try {
        Assert-LabFixtureText $Name ($reader.ReadToEnd())
    } finally { $reader.Dispose() }
    if ($Stream.Position -ne $Stream.Length) { throw 'Expected end of fixture' }
}

function Assert-LabFixture([string]$Name) {
    if ($Name -cnotin $names) { throw 'Not allowed' }
    $path = Join-Path $base $Name
    $f = Get-LabItem $path
    if ($f.Length -gt 256) { throw "Oversized fixture: $Name" }
    Assert-LabFixtureText $Name (Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}

Assert-LabClient
foreach ($name in $names) { Assert-LabFixture $name }
foreach ($name in $names) { Write-Host "Would append LAB marker to $name" }
if (-not $Execute) { return }
if ((Read-Host 'Confirm R001, backup verified, watcher ready. Type LAB29-R001') -cne 'LAB29-R001') { return }
$log = Join-Path $env:LOCALAPPDATA 'LAB29-R001-actions.log'
"$([DateTime]::UtcNow.ToString('o')),R001,START" | Out-File -LiteralPath $log -NoClobber -Encoding UTF8
foreach ($name in $names) {
    try {
        Assert-LabClient
        Assert-LabFixture $name
        # Open only an existing fixture. Recheck and append on the very same handle.
        $stream = [IO.File]::Open((Join-Path $base $name), [IO.FileMode]::Open,
            [IO.FileAccess]::ReadWrite, [IO.FileShare]::Read)
        try {
            Assert-LabOpenFixture $name $stream
            $marker = [Text.Encoding]::UTF8.GetBytes('LAB29 BENIGN TEST MARKER' + [Environment]::NewLine)
            $stream.Write($marker, 0, $marker.Length)
        } finally { $stream.Dispose() }
        $line = "$([DateTime]::UtcNow.ToString('o')),$name,MARKER_APPENDED"
        Write-Output $line
        Add-Content -LiteralPath $log -Value $line -Encoding UTF8
    } catch {
        Add-Content -LiteralPath $log -Value "$([DateTime]::UtcNow.ToString('o')),$name,STOP_VERIFY_LAST_ACTION" -Encoding UTF8
        throw
    }
    Start-Sleep -Seconds 2
}
