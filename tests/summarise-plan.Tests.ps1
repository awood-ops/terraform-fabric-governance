# scripts/summarise-plan.ps1 against a hand-made `terraform show -json` plan (tests/fixtures/plan.json) that
# covers ordering noise, settings with and without prior state, groups not known until apply, group and
# property changes, and every flag.
BeforeAll {
    $script:Out = & (Join-Path $PSScriptRoot '../scripts/summarise-plan.ps1') -PlanJson (Join-Path $PSScriptRoot 'fixtures/plan.json')

    # Table rows keyed by setting name: Change, Added, Removed, Flag.
    $script:Rows = @{}
    foreach ($line in $Out -split "`n" | Where-Object { $_ -match '^\| `' }) {
        $cells = $line.Trim('|', ' ', "`r") -split '\s*\|\s*'
        $script:Rows[$cells[0].Trim('`')] = [pscustomobject]@{ Change = $cells[1]; Added = $cells[2]; Removed = $cells[3]; Flag = $cells[4] }
    }
}

Describe 'summarise-plan.ps1' {
    It 'counts the plan''s tenant setting changes and the real ones' {
        $Out | Should -Match 'Plan lists \*\*7\*\* tenant setting changes; \*\*6\*\* are real'
    }

    It 'drops changes that are only group ordering' {
        $Rows.Keys | Should -Not -Contain 'Order'
    }

    It 'ignores no-op changes and other resource types' {
        $Rows.Keys | Should -Not -Contain 'Same'
        $Rows.Keys | Should -Not -Contain 'x'
    }

    It 'compares a new resource with the tenant''s live value' {
        $Rows['PowerBIMCP'].Change | Should -Be 'off -> on'
        $Rows['PowerBIMCP'].Flag | Should -BeNullOrEmpty
    }

    It 'says when it can''t tell the current value' {
        $Rows['Unknown'].Change | Should -Be 'current value unknown'
    }

    It 'flags on for everyone today, groups only after' {
        $Rows['ExportToCsv'].Flag | Should -Be 'On for the whole organisation today, groups only after'
        $Rows['ExportToCsv'].Added | Should -Be '(groups created by this apply)'
    }

    It 'flags on for everyone today, off after' {
        $Rows['CertifyDatasets'].Change | Should -Be 'on -> off'
        $Rows['CertifyDatasets'].Flag | Should -Be 'On for the whole organisation today, off after'
    }

    It 'names groups added and removed, and flags the removal' {
        $r = $Rows['AllowServicePrincipalsUseReadAdminAPIs']
        $r.Added | Should -Be 'g-new'
        $r.Removed | Should -Be 'Legacy scanner (g-old)'
        $r.Flag | Should -Be 'Removes access for the groups removed'
    }

    It 'reports changed property values' {
        $Rows['Ret'].Change | Should -Be 'properties: P'
    }

    It 'leads with how many settings take access away' {
        $Out | Should -Match '\*\*3 setting\(s\) take access away'
    }
}
