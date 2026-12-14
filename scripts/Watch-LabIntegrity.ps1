#Requires -Version 5.1
[CmdletBinding()]
param([string]$RunId = 'R001', [ValidateSet('B0','Approved')][string]$Baseline = 'B0')
. "$PSScriptRoot\Lab.Common.ps1"

function Get-LabObservation([string]$Root, [object[]]$Rows) {
    $changed = @()
    $failed = @()
    foreach ($row in $Rows) {
        $key = $row.relative_path
        $part = $key.Split('/')[0]
        $file = Join-Path $Root $key
        try {
            $null = Get-LabItem "$Root\$part" -Directory
            $item = Get-LabItem $file
            if ($item.Length -gt 256 -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $row.sha256) {
                $changed += "$($key):HASH_CHANGED"
            }
        } catch [System.Management.Automation.ItemNotFoundException] {
            $changed += "$($key):MISSING_AT_PATH"
        } catch {
            $failed += "$key READ_FAILED $($_.Exception.Message)"
        }
    }
    [pscustomobject]@{ Changed=$changed; Failed=$failed; ThresholdReached=($changed.Count -ge 3) }
}

Assert-LabMachine FS01
$context = Get-LabContext $RunId
$root = $context.Root
Assert-LabShares $root
$ev = $context.Evidence
Assert-LabLayout $root
Assert-LabMetadata $root $ev
$path = "$ev\$Baseline-manifest.csv"
$null = Get-LabItem $path
$rows = @(Import-Csv -LiteralPath $path)
Assert-LabManifest $rows
if ($Baseline -eq 'B0' -and (Test-Path -LiteralPath "$ev\Approved-manifest.csv")) {
    throw 'TC12: use -Baseline Approved'
}
$log = "$ev\fim-observations.log"
$alertLog = "$ev\alerts.log"
Assert-LabNew $log
Assert-LabNew $alertLog
"$([DateTime]::UtcNow.ToString('o')) START baseline=$Baseline threshold=3" |
    Out-File -LiteralPath $log -NoClobber -Encoding UTF8
$alerted = $false
$blocked = $false
for ($poll = 1; $poll -le 120; $poll++) {
    $observation = Get-LabObservation $root $rows
    $changed = $observation.Changed
    $utc = [DateTime]::UtcNow.ToString('o')
    foreach ($failure in $observation.Failed) {
        $blocked = $true
        $message = "$utc BLOCKED $failure"
        Add-Content -LiteralPath $log -Value $message -Encoding UTF8
        Write-Warning $message
    }
    if ($changed.Count) {
        Add-Content -LiteralPath $log -Value "$utc,$($changed.Count),$($changed -join ';')" -Encoding UTF8
    }
    if ($observation.ThresholdReached -and -not $alerted) {
        $message = "$utc ALERT threshold=3 count=$($changed.Count)"
        $message | Out-File -LiteralPath $alertLog -Encoding UTF8 -NoClobber
        Write-Output $message
        $alerted = $true
    }
    if ($poll -lt 120) { Start-Sleep -Seconds 1 }
}
Add-Content -LiteralPath $log -Value "$([DateTime]::UtcNow.ToString('o')) END polls=120" -Encoding UTF8
if ($blocked) { throw 'BLOCKED: inspect read failures' }
