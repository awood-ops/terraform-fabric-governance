# Security tests. Three things a careless PR could break without any other test noticing:
#
#   1. The posture: a handful of settings whose loosening is a security decision, not a tidy-up. They're
#      listed here as well as in postures.json, so loosening one takes a deliberate edit to this file too.
#      The same list is in bicep-fabric-extension's tests; keep them in step.
#   2. Tenant data staying out of this public repo: committed files, the drift PR summary, and the drift
#      root's outputs, which are printed in public CI logs.
#   3. The workflows' trust boundaries: who can get a tenant token, what every job may do, and that the
#      plan file (which holds the tenant's values) never leaves the runner.
BeforeDiscovery {
    $script:MustBeOff = @(
        'PublishToWeb'                                    # anonymous public access to report data
        'ShareLinkToEntireOrg'                            # org-wide links defeat item-level least privilege
        'ExternalDatasetSharingTenant'                    # data leaves the tenant's control plane
        'ElevatedGuestsTenant'                            # guests browse what exists, not what they were given
        'AllowGuestLookup'                                # guests in people pickers, accidental sharing
        'EmailSubscriptionsToB2BUsers'                    # recurring delivery to external identities
        'EmailSubscriptionsToExternalUsers'               # delivery to ungoverned addresses
        'AllowCVToExportDataToFileTenant'                 # custom visuals bypass export controls
        'AllowCVAuthenticationTenant'                     # Entra tokens to third-party visual code
        'WebContentTilesTenant'                           # arbitrary web content on dashboards
        'InstallNonvalidatedTemplateApps'                 # unvalidated packages that create workspaces
        'ThirdPartyPrivateWorkloads'                      # unvalidated workloads with token access
        'EnableAnonymousDataAccessForFabricApps'          # unauthenticated queries over your data
        'AllowAnonymousAccessForStaticHostedFabricApps'   # public app frontends
        'GitIntegrationSensitivityLabelsTenantSwitch'     # labelled content into Git, labels don't follow
        'AllowNonEntraADAuthInEventStream'                # key-based auth on Eventstream endpoints
        'ODSPRefreshEnforcementTenantAllowAutomaticUpdate'  # unreviewed new data connections
        'UsageMetricsTrackUserLevelInfo'                  # viewers' identities to every content creator
        'AllowSendAOAIDataToOtherRegions'                 # AI data out of the compliance boundary
        'AllowStoreAOAIDataInOtherRegions'
        'AllowServicePrincipalsCreateAndUseProfiles'
    )
    $script:MustBeOn = @(
        'BlockResourceKeyAuthentication'                  # removes a shared-secret auth path
        'CertifiedCustomVisualsTenant'                    # visuals that can't call external services
        'BlockProtectedLabelSharingToEntireOrg'
        'EnforceStrictCspForStaticHostedFabricApps'
        'ASShareableCloudConnectionBindingSecurityModeTenant'
    )
    # Never on for the whole organisation. The admin API settings grant read or write over the entire tenant.
    $script:MustBeScoped = @(
        'AllowServicePrincipalsUseReadAdminAPIs'
        'AllowServicePrincipalsUseWriteAdminAPIs'
        'ServicePrincipalAccessGlobalAPIs'
        'ServicePrincipalAccessPermissionAPIs'
        'CreateAppWorkspaces'
        'ExportToCsv'
        'ExportToExcelSetting'
        'LiveConnection'
        'EnableAOAI'
    )
    $script:Workflows = Get-ChildItem (Join-Path $PSScriptRoot '../.github/workflows') -Filter *.yml |
        ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
}

BeforeAll {
    $root = Resolve-Path (Join-Path $PSScriptRoot '..')
    $map = Get-Content (Join-Path $root 'tenant-settings/postures.json') -Raw | ConvertFrom-Json
    $script:Postures = @{}
    foreach ($p in $map.PSObject.Properties | Where-Object Name -ne '$comment') {
        $script:Postures[$p.Name] = if ($p.Value -is [string]) { $p.Value } else { $p.Value.posture }
    }
    $script:Guid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
}

Describe 'Posture guardrails' {
    It '<_> stays off' -ForEach $MustBeOff {
        $Postures[$_] | Should -Be 'off' -Because 'loosening it is a security decision; change this test with it'
    }

    It '<_> stays on' -ForEach $MustBeOn {
        $Postures[$_] | Should -Be 'on'
    }

    It '<_> is never on for the whole organisation' -ForEach $MustBeScoped {
        $Postures[$_] | Should -BeIn 'on-scoped', 'off'
    }
}

Describe 'No tenant data in the repository' {
    BeforeAll {
        Push-Location (Join-Path $PSScriptRoot '..')
        $script:Files = @(git ls-files | Where-Object { $_ -notmatch '\.(png|jpe?g|gif|ico|pdf)$' -and (Test-Path $_ -PathType Leaf) })
        Pop-Location
        $script:RepoRoot = Join-Path $PSScriptRoot '..'
        $script:AllowedGuids = @()
    }

    It 'contains no GUIDs other than built-in role IDs and placeholders' {
        $found = foreach ($f in $Files) {
            foreach ($m in [regex]::Matches((Get-Content (Join-Path $RepoRoot $f) -Raw), $Guid)) {
                $g = $m.Value.ToLowerInvariant()
                # Placeholders: mostly zeros (24 or more of 32 digits) or at most two distinct characters.
                # A real, randomly generated ID essentially never looks like either.
                $digits = $g -replace '-', ''
                $placeholder = ($digits -replace '[^0]', '').Length -ge 24 -or @($digits.ToCharArray() | Select-Object -Unique).Count -le 2
                if ($g -notin $AllowedGuids -and -not $placeholder) { "${f}: $g" }
            }
        }
        $found | Should -BeNullOrEmpty -Because 'object, tenant and app IDs are tenant data; use placeholders'
    }

    It 'contains no email addresses outside example domains' {
        $found = foreach ($f in $Files) {
            foreach ($m in [regex]::Matches((Get-Content (Join-Path $RepoRoot $f) -Raw), '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}')) {
                if ($m.Value -notmatch '@(example\.(com|org)|your-domain|users\.noreply\.github\.com|anthropic\.com)$') { "${f}: $($m.Value)" }
            }
        }
        $found | Should -BeNullOrEmpty
    }

    It 'contains no tokens or private keys' {
        $found = foreach ($f in $Files) {
            $text = Get-Content (Join-Path $RepoRoot $f) -Raw
            if ($text -match 'eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.') { "${f}: JWT" }
            if ($text -match '-----BEGIN [A-Z ]*PRIVATE KEY-----') { "${f}: private key" }
            if ($text -match '(?i)client_?secret\s*[:=]\s*[''"][^''"<$]{8,}') { "${f}: client secret" }
        }
        $found | Should -BeNullOrEmpty
    }
}

Describe 'Drift root' {
    BeforeAll {
        $script:DriftTf = Get-Content (Join-Path $PSScriptRoot '../drift/main.tf') -Raw
        $script:CatalogueTf = Get-Content (Join-Path $PSScriptRoot '../modules/catalogue/main.tf') -Raw
        # Every output block in both files, which is all the drift check ever prints.
        $script:Outputs = [regex]::Matches($DriftTf + "`n" + $CatalogueTf, '(?ms)^output "[^"]+" \{.*?^\}') | ForEach-Object Value
    }

    It 'declares no resources, so it needs no state and can change nothing' {
        $DriftTf + $CatalogueTf | Should -Not -Match '(?m)^resource "'
    }

    It 'never outputs the tenant''s values, groups, properties or delegation' {
        # The data source returns them; only Microsoft's metadata may reach the outputs.
        $bad = $Outputs | Where-Object { $_ -match '\.(enabled|enabled_security_groups|excluded_security_groups|properties|delegate_to_\w+)\b' }
        $bad | Should -BeNullOrEmpty
    }

    It 'never outputs a whole setting object' {
        $bad = $Outputs | Where-Object { $_ -match 'live_by_name\[[^\]]+\]\s*$' -or $_ -match '(?m)value\s*=\s*data\.' }
        $bad | Should -BeNullOrEmpty
    }
}

Describe 'update-postures.ps1' {
    BeforeAll {
        $script:Work = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory $Work | Out-Null
        [ordered]@{ '$comment' = @('fixture'); Known = 'on'; RetiredSetting = 'off' } | ConvertTo-Json | Set-Content (Join-Path $Work 'postures.json')

        # The plan JSON holds the data source's full read in prior_state, as a real one does. The script must
        # only ever use the outputs.
        $secretGroup = [guid]::NewGuid().ToString()   # random, so no ID-shaped literal sits in the repo
        $script:Secrets = @($secretGroup, 'Finance Secret Squirrels', 'intranet.contoso.internal')
        function New-Plan {
            param([int]$LiveCount)
            @{
                planned_values = @{ outputs = @{
                    live_count       = @{ value = $LiveCount }
                    new_settings     = @{ value = @(@{ setting_name = 'BrandNewSetting'; title = 'A brand new setting'; tenant_setting_group = 'Test'; can_specify_security_groups = $true }) }
                    retired_settings = @{ value = @('RetiredSetting') }
                } }
                prior_state = @{ values = @{ root_module = @{ child_modules = @(@{ resources = @(@{
                    mode = 'data'; type = 'fabric_tenant_settings'
                    values = @{ values = @(@{
                        setting_name = 'BrandNewSetting'; enabled = $true; delegate_to_workspace = $true
                        enabled_security_groups = @(@{ graph_id = $secretGroup; name = 'Finance Secret Squirrels' })
                        properties = @(@{ name = 'Url'; type = 'Url'; value = 'https://intranet.contoso.internal/private' })
                    }) }
                }) }) } } }
            } | ConvertTo-Json -Depth 20
        }
        New-Plan -LiveCount 187 | Set-Content (Join-Path $Work 'plan.json')
        New-Plan -LiveCount 12 | Set-Content (Join-Path $Work 'short.json')

        function Invoke-Update {
            param([string]$Plan)
            & (Join-Path $PSScriptRoot '../scripts/update-postures.ps1') -PlanJson $Plan `
                -PosturesPath (Join-Path $Work 'postures.json') -SummaryPath (Join-Path $Work 'summary.md') *> $null
        }
    }

    AfterAll { Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue }

    It 'adds a new setting as decide, never managed until someone classifies it' {
        Invoke-Update -Plan (Join-Path $Work 'plan.json')
        $LASTEXITCODE | Should -Be 1
        $p = Get-Content (Join-Path $Work 'postures.json') -Raw | ConvertFrom-Json
        $p.BrandNewSetting | Should -Be 'decide'
        $p.PSObject.Properties.Name | Should -Not -Contain 'RetiredSetting'
    }

    It 'keeps the tenant''s values, groups and properties out of the PR summary and postures.json' {
        $summary = Get-Content (Join-Path $Work 'summary.md') -Raw
        $postures = Get-Content (Join-Path $Work 'postures.json') -Raw
        $summary | Should -Match 'BrandNewSetting'
        foreach ($s in $Secrets) {
            $summary | Should -Not -Match ([regex]::Escape($s))
            $postures | Should -Not -Match ([regex]::Escape($s))
        }
    }

    It 'refuses a truncated settings list rather than proposing to remove settings' {
        [ordered]@{ '$comment' = @('fixture'); Known = 'on'; RetiredSetting = 'off' } | ConvertTo-Json | Set-Content (Join-Path $Work 'postures.json')
        Invoke-Update -Plan (Join-Path $Work 'short.json')
        $LASTEXITCODE | Should -Be 2
        (Get-Content (Join-Path $Work 'postures.json') -Raw | ConvertFrom-Json).RetiredSetting | Should -Be 'off'
    }
}

Describe 'Workflow <Name>' -ForEach $Workflows {
    BeforeAll {
        Import-Module powershell-yaml
        $script:Wf = Get-Content $Path -Raw | ConvertFrom-Yaml -Ordered
        $script:Jobs = @($Wf.jobs.GetEnumerator() | ForEach-Object { @{ Id = $_.Key; Def = $_.Value } })
        $script:Steps = @($Jobs | ForEach-Object { $_.Def.steps } | Where-Object { $_ })
    }

    It 'grants nothing by default' {
        $Wf.Contains('permissions') | Should -BeTrue
        @($Wf.permissions.Keys).Count | Should -Be 0
    }

    It 'pins every action to a full commit SHA' {
        $bad = $Steps | Where-Object { $_.uses -and $_.uses -notmatch '^\./' -and $_.uses -notmatch '@[0-9a-f]{40}$' } | ForEach-Object { $_.uses }
        $bad | Should -BeNullOrEmpty
    }

    It 'never leaves the checkout token on disk' {
        $bad = $Steps | Where-Object { $_.uses -like 'actions/checkout@*' -and "$($_.with.'persist-credentials')" -ne 'False' }
        $bad | Should -BeNullOrEmpty
    }

    It 'only lets a job get an Entra token inside the main-only fabric-drift environment' {
        # The federated credential trusts that environment's subject, and the environment only deploys from main.
        $bad = $Jobs | Where-Object { $_.Def.permissions -and $_.Def.permissions.'id-token' -eq 'write' -and $_.Def.environment -ne 'fabric-drift' } |
            ForEach-Object Id
        $bad | Should -BeNullOrEmpty
    }

    It 'never combines a tenant token with write access to the repository' {
        $bad = $Jobs | Where-Object {
            $p = $_.Def.permissions
            $p -and $p.'id-token' -eq 'write' -and @($p.Keys | Where-Object { $_ -ne 'id-token' -and $p[$_] -eq 'write' }).Count -gt 0
        } | ForEach-Object Id
        $bad | Should -BeNullOrEmpty
    }

    It 'never runs on pull_request_target' {
        $triggers = if ($Wf.on -is [string]) { @($Wf.on) } else { @($Wf.on.Keys) }
        $triggers | Should -Not -Contain 'pull_request_target'
    }
}

Describe 'Plan files in workflows' {
    BeforeAll {
        $script:AllWorkflows = (Get-ChildItem (Join-Path $PSScriptRoot '../.github/workflows') -Filter *.yml | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n"
    }

    It 'never plans or applies tenant-settings in CI, since that prints the tenant''s values' {
        $AllWorkflows | Should -Not -Match 'tenant-settings"?\s+(plan|apply)\b'
        $AllWorkflows | Should -Not -Match '-chdir="?tenant-settings"?\s+(plan|apply)'
    }

    It 'writes plan files only to the runner''s temp directory' {
        $bad = [regex]::Matches($AllWorkflows, '(?:-out=|show -json [^\n>]*> *)"?([^"\s]+)') | ForEach-Object { $_.Groups[1].Value } |
            Where-Object { $_ -notmatch '^\$(RUNNER_TEMP|\{\{ *runner\.temp)' }
        $bad | Should -BeNullOrEmpty
    }

    It 'never prints a plan as JSON to the log' {
        $bad = [regex]::Matches($AllWorkflows, '(?m)terraform[^\n]* show -json[^\n]*$') | ForEach-Object Value | Where-Object { $_ -notmatch '>' }
        $bad | Should -BeNullOrEmpty
    }

    # A relative path can collide with the repo's own folders: drift/ did, and the job uploaded main.tf.
    It 'only uploads artifacts packaged under the runner temp folder' {
        $bad = [regex]::Matches($AllWorkflows, '(?m)uses: actions/upload-artifact@[^\n]*\n(?:(?!\s+- )[^\n]*\n)*?\s+path: *([^\n]+)') |
            ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notmatch '^\$\{\{ *runner\.temp *\}\}/' }
        $bad | Should -BeNullOrEmpty
    }

    It 'never uploads or caches a plan' {
        $AllWorkflows | Should -Not -Match '(?ms)uses: actions/(upload-artifact|cache)@[^\n]*\n(?:\s+[^\n]*\n){0,6}?\s+path:[^\n]*(plan|tfplan)'
    }
}
