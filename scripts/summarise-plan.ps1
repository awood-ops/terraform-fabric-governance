<#
.SYNOPSIS
Summarises a tenant-settings plan: which settings really change, which groups are added and removed,
and which go from on for the whole organisation to specific groups.

.DESCRIPTION
The plan's own count overstates what will change, because property and group ordering and similar
noise show up as updates. This compares each planned setting with the tenant's current value (from the
plan's prior state, or the catalogue data source when the provider has no state for it yet, since
create is just an update) and reports only real differences.

The output contains the tenant's own settings and group IDs. Never run it anywhere its output is public.

.PARAMETER PlanJson
Path to the output of `terraform show -json <planfile>` for the tenant-settings root.

.EXAMPLE
terraform -chdir=tenant-settings plan -out=tfplan
terraform -chdir=tenant-settings show -json tfplan > plan.json
./scripts/summarise-plan.ps1 -PlanJson plan.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$PlanJson
)

$ErrorActionPreference = 'Stop'
$plan = Get-Content $PlanJson -Raw | ConvertFrom-Json -Depth 50

# The catalogue module reads every setting's live value; use it where the resource has no prior state.
function Find-LiveSettings {
    param($Module)
    if (-not $Module) { return $null }
    foreach ($r in @($Module.resources)) {
        if ($r.mode -eq 'data' -and $r.type -eq 'fabric_tenant_settings') { return $r.values.values }
    }
    foreach ($m in @($Module.child_modules)) {
        $found = Find-LiveSettings -Module $m
        if ($found) { return $found }
    }
    return $null
}
$live = @{}
foreach ($s in @(Find-LiveSettings -Module $plan.prior_state.values.root_module)) {
    if ($s) { $live[$s.setting_name] = $s }
}

function Get-GroupIds { param($Groups) @($Groups | Where-Object { $_ } | ForEach-Object { $_.graph_id } | Sort-Object -Unique) }

function Get-PropertyMap {
    param($Properties)
    $map = @{}
    foreach ($p in @($Properties | Where-Object { $_ })) { $map[$p.name] = [string]$p.value }
    return $map
}

$groupNames = @{}
foreach ($s in $live.Values) {
    foreach ($g in @($s.enabled_security_groups | Where-Object { $_ })) { if ($g.name) { $groupNames[$g.graph_id] = $g.name } }
}
function Format-Group { param($Id) if ($groupNames[$Id]) { "$($groupNames[$Id]) ($Id)" } else { $Id } }

$planned = @($plan.resource_changes | Where-Object {
    $_.type -eq 'fabric_tenant_setting' -and (Compare-Object @($_.change.actions) @('no-op'))
})

$rows = [System.Collections.Generic.List[object]]::new()
foreach ($rc in $planned) {
    $after = $rc.change.after
    $name = if ($after.setting_name) { $after.setting_name } else { $rc.index }
    $current = if ($rc.change.before) { $rc.change.before } else { $live[$name] }

    # Group IDs of persona groups created in the same apply aren't known yet.
    $groupsUnknown = [bool]$rc.change.after_unknown.enabled_security_groups

    if (-not $current) {
        $rows.Add([pscustomobject]@{ Setting = $name; Change = 'current value unknown'; Added = ''; Removed = ''; Flag = '' })
        continue
    }

    $wasOn = [bool]$current.enabled
    $willBeOn = [bool]$after.enabled
    $before = Get-GroupIds $current.enabled_security_groups
    $afterIds = Get-GroupIds $after.enabled_security_groups
    $added = @($afterIds | Where-Object { $_ -notin $before })
    $removed = @($before | Where-Object { $_ -notin $afterIds })
    if ($groupsUnknown) { $added = @('(groups created by this apply)'); $removed = @($before) }

    $propsBefore = Get-PropertyMap $current.properties
    $propsAfter = Get-PropertyMap $after.properties
    $propChanges = @($propsAfter.Keys | Where-Object { $propsBefore[$_] -ne $propsAfter[$_] } | Sort-Object)

    $changes = @()
    if ($wasOn -ne $willBeOn) { $changes += $(if ($willBeOn) { 'off -> on' } else { 'on -> off' }) }
    if ($willBeOn -and ($added.Count -or $removed.Count)) { $changes += 'groups' }
    if ($propChanges.Count) { $changes += "properties: $($propChanges -join ', ')" }
    if (-not $changes) { continue }   # ordering or other noise

    $flag = ''
    if ($wasOn -and $before.Count -eq 0 -and $willBeOn -and ($afterIds.Count -or $groupsUnknown)) {
        $flag = 'On for the whole organisation today, groups only after'
    }
    elseif ($wasOn -and -not $willBeOn -and $before.Count -eq 0) {
        $flag = 'On for the whole organisation today, off after'
    }
    elseif ($wasOn -and $removed.Count) {
        # On the admin API settings this is usually an existing automation identity losing access.
        $flag = 'Removes access for the groups removed'
    }

    $rows.Add([pscustomobject]@{
        Setting = $name
        Change  = $changes -join '; '
        Added   = ($added | ForEach-Object { Format-Group $_ }) -join '<br>'
        Removed = ($removed | ForEach-Object { Format-Group $_ }) -join '<br>'
        Flag    = $flag
    })
}

$sb = [System.Text.StringBuilder]::new()
[void]$sb.AppendLine("Plan lists **$($planned.Count)** tenant setting changes; **$($rows.Count)** are real, the rest are ordering or other noise.")
[void]$sb.AppendLine()
$flagged = @($rows | Where-Object Flag)
if ($flagged.Count) {
    [void]$sb.AppendLine("**$($flagged.Count) setting(s) take access away from people or identities that have it today.** Check their groups are filled before applying.")
    [void]$sb.AppendLine()
}
if ($rows.Count) {
    [void]$sb.AppendLine('| Setting | Change | Groups added | Groups removed | Flag |')
    [void]$sb.AppendLine('| --- | --- | --- | --- | --- |')
    foreach ($r in ($rows | Sort-Object { -not $_.Flag }, Setting)) {
        [void]$sb.AppendLine("| ``$($r.Setting)`` | $($r.Change) | $($r.Added) | $($r.Removed) | $($r.Flag) |")
    }
}
$sb.ToString()
