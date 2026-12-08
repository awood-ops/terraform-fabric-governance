<#
.SYNOPSIS
Turns the drift root's outputs into an updated postures.json and a markdown summary.

.DESCRIPTION
Reads the JSON from `terraform show -json <plan>` for the drift root. New settings are added to
tenant-settings/postures.json as "decide" (never managed until someone classifies them) and retired
ones are removed. Writes drift-summary.md for use as a PR body or job summary. The input carries
Microsoft's metadata only, so the summary is safe to publish.

Exits 0 when nothing changed, 1 when something did, and 2 when the check itself can't be trusted, the
same contract as the Bicep repo's check-tenant-settings-drift.ps1.

.PARAMETER PlanJson
Path to the `terraform show -json` output for the drift root's plan.
#>
param(
    [Parameter(Mandatory)] [string]$PlanJson,
    [string]$PosturesPath = (Join-Path $PSScriptRoot '../tenant-settings/postures.json'),
    [string]$SummaryPath  = 'drift-summary.md'
)
$ErrorActionPreference = 'Stop'

$outputs = (Get-Content $PlanJson -Raw | ConvertFrom-Json).planned_values.outputs
$liveCount = [int]$outputs.live_count.value
$new       = @($outputs.new_settings.value)
$retired   = @($outputs.retired_settings.value)

# An identity that can't see every setting gets a shorter list rather than an error, which would read as
# Microsoft retiring dozens of settings. Fail instead of proposing to delete them.
if ($liveCount -lt 50) {
    Write-Error "Only $liveCount settings returned; the identity is probably missing read-only admin API access." -ErrorAction Continue
    exit 2
}

$sb = [System.Text.StringBuilder]::new()
if ($new.Count -eq 0 -and $retired.Count -eq 0) {
    [void]$sb.AppendLine("No drift. Tenant exposes **$liveCount** settings, all listed in ``postures.json``.")
    Set-Content -Path $SummaryPath -Value $sb.ToString() -Encoding utf8
    Write-Host "No drift. $liveCount settings."
    exit 0
}

$postures = Get-Content $PosturesPath -Raw | ConvertFrom-Json
foreach ($s in $new)     { $postures | Add-Member -NotePropertyName $s.setting_name -NotePropertyValue 'decide' }
foreach ($n in $retired) { $postures.PSObject.Properties.Remove($n) }
($postures | ConvertTo-Json -Depth 10) + "`n" | Set-Content -Path $PosturesPath -Encoding utf8 -NoNewline

[void]$sb.AppendLine("Tenant now exposes **$liveCount** settings.")
[void]$sb.AppendLine()
if ($new.Count) {
    [void]$sb.AppendLine("## New settings ($($new.Count))")
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('Added to `postures.json` as `decide`, so nothing is managed until you classify them.')
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('| Setting | Title | Group | Group-scopable |')
    [void]$sb.AppendLine('| --- | --- | --- | --- |')
    foreach ($s in $new) {
        $scope = if ($s.can_specify_security_groups) { 'yes' } else { 'no' }
        [void]$sb.AppendLine("| ``$($s.setting_name)`` | $($s.title) | $($s.tenant_setting_group) | $scope |")
    }
    [void]$sb.AppendLine()
}
if ($retired.Count) {
    [void]$sb.AppendLine("## Settings no longer present ($($retired.Count))")
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('Removed from `postures.json`. Usually Microsoft retiring a setting.')
    [void]$sb.AppendLine()
    foreach ($n in $retired) { [void]$sb.AppendLine("- ``$n``") }
}
Set-Content -Path $SummaryPath -Value $sb.ToString() -Encoding utf8
Write-Host "Drift: $($new.Count) new, $($retired.Count) retired."
exit 1
