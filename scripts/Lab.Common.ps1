# Shared checks. Loading this file makes no changes.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-LabMachine([string]$Machine) {
    if ($env:COMPUTERNAME -cne $Machine) { throw "Requires $Machine" }
    $system = Get-CimInstance Win32_ComputerSystem
    if ($system.Manufacturer -notlike 'VMware*') { throw 'Requires VMware guest' }
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($admin -ne ($Machine -eq 'FS01')) { throw 'Wrong privilege level' }
    $expected = if ($Machine -eq 'FS01') { '10.29.10.10','10.29.20.10' } else { '10.29.10.21' }
    $addresses = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -ne '127.0.0.1' })
    if ((Compare-Object @($expected) @($addresses.IPAddress)) -or
        ($addresses | Where-Object { $_.PrefixLength -ne 24 }) -or
        (Get-NetRoute -AddressFamily IPv4 | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' })) {
        throw 'Check lab IPs, masks and routes'
    }
}

function Get-LabItem([string]$Path, [switch]$Directory) {
    $item = Get-Item -LiteralPath $Path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ($item.PSIsContainer -ne [bool]$Directory)) { throw "Unexpected type or link: $Path" }
    return $item
}

function Assert-LabRunId([string]$RunId) {
    if ($RunId -cnotmatch '\AR[0-9]{3}\z' -or $RunId -eq 'R000') { throw 'Expected R001..R999' }
}

function Assert-LabNew([string]$Path) {
    if (Test-Path -LiteralPath $Path) { throw "Already exists: $Path" }
}

function Assert-LabShares([string]$Root) {
    $paths = @{
        LAB_WORK = "$Root\Work"
        LAB_PROTECTED = "$Root\Protected"
        LAB_BACKUP_READ = $Root
    }
    foreach ($name in $paths.Keys) {
        $share = Get-SmbShare -Name $name
        if ($share.Path -ne $paths[$name]) { throw "Check $name mapping for $Root" }
    }
}

function Assert-LabLayout([string]$Root, [switch]$Golden) {
    $null = Get-LabItem $Root -Directory
    $expected = @('Work','Protected')
    if (-not $Golden) { $expected += 'Meta' }
    $items = @(Get-ChildItem -LiteralPath $Root -Force)
    if ($items.Count -ne $expected.Count -or (Compare-Object $expected @($items.Name) -CaseSensitive)) {
        throw "Unexpected top-level inventory: $Root"
    }
    foreach ($dir in $expected) { $null = Get-LabItem "$Root\$dir" -Directory }
}

function Assert-LabMetadata([string]$Root, [string]$Evidence) {
    $meta = "$Root\Meta"
    $null = Get-LabItem $meta -Directory
    $expected = 'manifest.csv','folder-acl.csv','source_utc.txt'
    $files = @(Get-ChildItem -LiteralPath $meta -Force)
    if ($files.Count -ne 3 -or (Compare-Object $expected @($files.Name) -CaseSensitive)) {
        throw 'Unexpected Meta inventory'
    }
    foreach ($name in $expected) {
        $original = Get-LabItem "$Evidence\B0-$name"
        $copy = Get-LabItem "$meta\$name"
        if ($copy.Length -ne $original.Length -or $copy.Length -gt 65536 -or $copy.Length -eq 0 -or
            (Get-FileHash -LiteralPath $original.FullName -Algorithm SHA256).Hash -ne
            (Get-FileHash -LiteralPath $copy.FullName -Algorithm SHA256).Hash) {
            throw "Metadata differs from independent B0: $name"
        }
    }
}

function Get-LabPaths {
    1..20 | ForEach-Object { 'Work/asset-{0:D3}.txt' -f $_ }
    'Protected/sentinel.txt'
}

function Get-LabRows([string]$Root) {
    $null = Get-LabItem $Root -Directory
    foreach ($part in 'Work','Protected') {
        $folder = Join-Path $Root $part
        $null = Get-LabItem $folder -Directory
        $expected = @(Get-LabPaths | Where-Object { $_ -like "$part/*" })
        $files = @(Get-ChildItem -LiteralPath $folder -Force)
        if ($files.Count -ne $expected.Count) { throw "Unexpected inventory: $part" }
        foreach ($file in $files) {
            $relative = "$part/$($file.Name)"
            if ($relative -cnotin $expected) { throw "Unexpected path: $relative" }
            $f = Get-LabItem $file.FullName
            if ($f.Length -gt 256) { throw "Oversized fixture: $relative" }
            [pscustomobject]@{
                relative_path = $relative
                size_bytes = $f.Length
                sha256 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            }
        }
    }
}

function Assert-LabManifest([object[]]$Rows) {
    $expected = @(Get-LabPaths)
    if ($Rows.Count -ne 21 -or (Compare-Object $expected @($Rows.relative_path) -CaseSensitive)) {
        throw 'Invalid inventory, duplicate or unsafe path'
    }
    foreach ($row in $Rows) {
        if ($row.sha256 -notmatch '\A[0-9a-f]{64}\z' -or $row.size_bytes -notmatch '\A[0-9]{1,3}\z' -or
            [int]$row.size_bytes -gt 256) { throw 'Invalid manifest row' }
    }
}

function Get-LabDifferences([object[]]$Expected, [object[]]$Actual) {
    Assert-LabManifest $Expected
    Assert-LabManifest $Actual
    foreach ($entry in $Expected) {
        $other = $Actual | Where-Object { $_.relative_path -ceq $entry.relative_path }
        if ($entry.sha256 -ne $other.sha256 -or [long]$entry.size_bytes -ne [long]$other.size_bytes) {
            $entry.relative_path
        }
    }
}

function Get-LabContext([string]$RunId, [switch]$Recovery) {
    Assert-LabRunId $RunId
    $parent = if ($Recovery) { 'D:\LAB\Recovery' } else { 'D:\LAB\Runs' }
    $root = "$parent\$RunId"
    $ev = "D:\LAB\Evidence\$RunId"
    foreach ($dir in 'D:\LAB',$parent,'D:\LAB\Evidence',$root,$ev,"$root\Meta") {
        $null = Get-LabItem $dir -Directory
    }
    [pscustomobject]@{ Root = $root; Evidence = $ev }
}
