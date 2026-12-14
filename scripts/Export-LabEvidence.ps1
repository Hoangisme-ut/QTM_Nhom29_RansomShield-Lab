#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][DateTimeOffset]$StartUtc, [string]$RunId = 'R001')
. "$PSScriptRoot\Lab.Common.ps1"
Assert-LabMachine FS01
$context = Get-LabContext $RunId
$ev = $context.Evidence
$end = [DateTimeOffset]::UtcNow
if ($StartUtc.Offset -ne [TimeSpan]::Zero -or $StartUtc -ge $end) { throw 'Supply a past UTC start time' }
$dir = Join-Path $ev ('export-' + $end.ToString('yyyyMMddTHHmmssfffffffZ'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    foreach ($channel in 'Security','Application') {
        & wevtutil.exe epl $channel "$dir\$channel.evtx"
        if ($LASTEXITCODE -ne 0) { throw "Export failed: $channel" }
    }
    Assert-LabShares $context.Root
    foreach ($share in 'LAB_WORK','LAB_PROTECTED','LAB_BACKUP_READ') {
        Get-SmbShareAccess -Name $share | Export-Csv -LiteralPath "$dir\$share.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
    }
    $filter = @{Path="$dir\Security.evtx"; Id=4663,4656,5145; StartTime=$StartUtc.LocalDateTime; EndTime=$end.LocalDateTime}
    Get-WinEvent -FilterHashtable $filter |
        Select-Object @{n='utc';e={$_.TimeCreated.ToUniversalTime().ToString('o')}},Id,RecordId,MachineName,Message |
        Export-Csv -LiteralPath "$dir\audit.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
} finally {
    # Freeze the list before writing index.csv, even on partial export failure.
    $files = @(Get-ChildItem -LiteralPath $dir -File)
    $index = foreach ($file in $files) {
        $id = if ($file.Name -like 'LAB_*') { 'E02' } else { 'E05' }
        [pscustomobject]@{
            evidence_id=$id; run_id=$RunId; source='FS01'; collector=[Environment]::UserName
            utc=[DateTime]::UtcNow.ToString('o'); path=$file.FullName
            sha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
    if ($index) {
        $index | Export-Csv -LiteralPath "$dir\index.csv" -NoTypeInformation -Encoding UTF8 -NoClobber
    }
}
Write-Output $dir
