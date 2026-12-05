param(
    [string]$Server = 'YASIN-YASIN\SQLEXPRESS',
    [string]$Database = 'LUMAR_ERP_ES_VALIDATION_R3',
    [string]$ManifestPath = '',
    [string]$DependencyPath = '',
    [ValidateSet('Preview','Execute','Verify')]
    [string]$Mode = 'Preview',
    [switch]$AllowExecute,
    [switch]$AllowTestClone,
    [switch]$SimulateFailure
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
    $ManifestPath = Join-Path $PSScriptRoot 'R3_RESET_REFERENCE_MANIFEST.csv'
}

if ([string]::IsNullOrWhiteSpace($DependencyPath)) {
    $DependencyPath = Join-Path $PSScriptRoot 'R3_RESET_DEPENDENCY_GRAPH.csv'
}

$approvedDb = 'LUMAR_ERP_ES_VALIDATION_R3'
$testCloneDb = 'LUMAR_ERP_ES_VALIDATION_R3_RESET_PROOF'

function Get-ManifestData {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        throw "Manifest file not found: $Path"
    }
    $rows = Import-Csv -Path $Path -Delimiter ';'
    if (-not $rows) {
        throw "Manifest file is empty: $Path"
    }
    return $rows
}

function Invoke-SqlQuery {
    param(
        [string]$Query,
        [string]$Server,
        [string]$Database
    )

    $args = @(
        '-S', $Server,
        '-d', $Database,
        '-E',
        '-I',
        '-h', '-1',
        '-W',
        '-b'
    )

    $queryFile = $null
    if ($Query.Length -gt 24000) {
        $queryFile = Join-Path ([IO.Path]::GetTempPath()) ("r3-reset-{0}.sql" -f [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($queryFile, $Query, [Text.UTF8Encoding]::new($false))
        $args += @('-i', $queryFile)
    }
    else {
        $args += @('-Q', $Query)
    }

    try {
        $output = & sqlcmd @args 2>&1
        $outputText = $output | Out-String
        if ($LASTEXITCODE -ne 0 -or $outputText -match '(^|\r?\n)Msg\s+\d+[,\s]') {
            throw "sqlcmd failed: $outputText"
        }
        return $output
    }
    finally {
        if ($queryFile -and (Test-Path -LiteralPath $queryFile)) {
            Remove-Item -LiteralPath $queryFile -Force
        }
    }
}

function Get-CurrentTableCount {
    param(
        [string]$Server,
        [string]$Database,
        [string]$Schema,
        [string]$Table
    )

    $query = "SET NOCOUNT ON; SELECT COUNT_BIG(*) FROM [$Schema].[$Table];"
    $output = Invoke-SqlQuery -Query $query -Server $Server -Database $Database
    $value = ($output | Select-String -Pattern '\d+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1)
    if ($null -eq $value) { return 0 }
    return [long]$value
}

function Get-TableSqlName {
    param([pscustomobject]$Row)
    $schema = if ($null -ne $Row.schema_name) { $Row.schema_name } elseif ($null -ne $Row.schemaName) { $Row.schemaName } else { 'dbo' }
    $table = if ($null -ne $Row.table_name) { $Row.table_name } elseif ($null -ne $Row.tableName) { $Row.tableName } elseif ($null -ne $Row.table) { $Row.table } else { '' }
    return @($schema.Trim(), $table.Trim())
}

function Assert-AuthorizedTarget {
    param([string]$TargetDb,[switch]$AllowTestClone)
    $isExactLive = $TargetDb -eq $approvedDb
    $isApprovedClone = $AllowTestClone -and $TargetDb -eq $testCloneDb
    if (-not ($isExactLive -or $isApprovedClone)) {
        throw "Unauthorized database target: $TargetDb. Only $approvedDb is permitted for the live reset; an isolated clone may be used only when -AllowTestClone is set and the database name matches $testCloneDb."
    }
}

function Assert-ManifestConsistency {
    param(
        [System.Collections.IEnumerable]$ManifestRows,
        [System.Collections.IEnumerable]$DependencyRows,
        [string]$Server,
        [string]$Database
    )

    $tableNames = @($ManifestRows | ForEach-Object { $_.table_name })

    $dups = $tableNames | Group-Object | Where-Object { $_.Count -gt 1 }
    if ($dups) {
        throw "Duplicate table names in manifest: $($dups.Name -join ', ')"
    }

    $liveTableOutput = Invoke-SqlQuery -Query "SET NOCOUNT ON; SELECT t.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE s.name=N'dbo' ORDER BY t.name;" -Server $Server -Database $Database
    $liveTableNames = @($liveTableOutput | ForEach-Object { [string]$_ } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $liveTableCount = $liveTableNames.Count

    if ($tableNames.Count -ne $liveTableCount) {
        throw "Manifest table count mismatch. Manifest has $($tableNames.Count) user tables, live database has $liveTableCount."
    }

    $missingLiveTables = @($liveTableNames | Where-Object { $_ -notin $tableNames })
    $missingManifestTables = @($tableNames | Where-Object { $_ -notin $liveTableNames })
    if ($missingLiveTables.Count -gt 0 -or $missingManifestTables.Count -gt 0) {
        throw "Manifest/live table classification mismatch. Unclassified live tables: $($missingLiveTables -join ', '); missing live tables: $($missingManifestTables -join ', ')."
    }

    $liveDependencyOutput = Invoke-SqlQuery -Query "SET NOCOUNT ON; SELECT CONVERT(nvarchar(128),fk.name) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),SCHEMA_NAME(fk.schema_id)) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),OBJECT_NAME(fk.parent_object_id)) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),COL_NAME(fkc.parent_object_id,fkc.parent_column_id)) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),OBJECT_NAME(fk.referenced_object_id)) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),COL_NAME(fkc.referenced_object_id,fkc.referenced_column_id)) COLLATE Latin1_General_CI_AS + N'|' COLLATE Latin1_General_CI_AS + CONVERT(nvarchar(128),fk.delete_referential_action_desc) COLLATE Latin1_General_CI_AS FROM sys.foreign_keys fk JOIN sys.foreign_key_columns fkc ON fk.object_id=fkc.constraint_object_id ORDER BY fk.name,fkc.constraint_column_id;" -Server $Server -Database $Database
    $liveDependencyKeys = @($liveDependencyOutput | ForEach-Object { [string]$_ } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

    $dependencyKeys = @($DependencyRows | ForEach-Object {
        "$($_.foreign_key_name)|$($_.schema_name)|$($_.child_table)|$($_.child_column)|$($_.parent_table)|$($_.parent_column)|$($_.delete_referential_action)"
    })

    if (@($DependencyRows).Count -ne $liveDependencyKeys.Count) {
        throw "Dependency graph count mismatch. Graph has $(@($DependencyRows).Count) rows, live database has $($liveDependencyKeys.Count)."
    }

    $missingDependencies = @($liveDependencyKeys | Where-Object { $_ -notin $dependencyKeys })
    $extraDependencies = @($dependencyKeys | Where-Object { $_ -notin $liveDependencyKeys })
    if ($missingDependencies.Count -gt 0 -or $extraDependencies.Count -gt 0) {
        throw "Dependency graph mismatch. Missing live dependencies: $($missingDependencies -join '; '); extra graph dependencies: $($extraDependencies -join '; ')."
    }

    $pure = @($ManifestRows | Where-Object { $_.current_state_role -eq 'PURE_OPERATIONAL' })
    $preserve = @($ManifestRows | Where-Object { $_.current_state_role -eq 'PRESERVE_BASELINE' })
    $mixed = @($ManifestRows | Where-Object { $_.current_state_role -eq 'MIXED_RULE' })
    $validRoles = @('PURE_OPERATIONAL', 'PRESERVE_BASELINE', 'MIXED_RULE')
    $invalid = @($ManifestRows | Where-Object { $_.current_state_role -notin $validRoles })

    if ($pure.Count -lt 1) { throw 'No PURE_OPERATIONAL tables were found in the manifest.' }
    if ($preserve.Count -lt 1) { throw 'No PRESERVE_BASELINE tables were found in the manifest.' }
    if ($mixed.Count -lt 1) { throw 'No MIXED_RULE tables were found in the manifest.' }
    if ($invalid.Count -gt 0) { throw "Invalid manifest roles found: $($invalid.table_name -join ', ')" }
}

function Get-CyclicForeignKeyNames {
    param(
        [System.Collections.IEnumerable]$OperationalTables,
        [System.Collections.IEnumerable]$DependencyRows
    )

    $edges = @(
        $DependencyRows |
        Group-Object foreign_key_name |
        ForEach-Object {
            $first = $_.Group[0]
            if ($first.child_table -in $OperationalTables -and $first.parent_table -in $OperationalTables -and $first.child_table -ne $first.parent_table -and $first.delete_referential_action -eq 'NO_ACTION') {
                [pscustomobject]@{ Name = [string]$_.Name; Child = [string]$first.child_table; Parent = [string]$first.parent_table }
            }
        }
    )

    $cyclicNames = @()
    foreach ($edge in $edges) {
        $visited = @{}
        $pending = [System.Collections.Generic.Stack[string]]::new()
        $pending.Push($edge.Parent)
        $found = $false
        while ($pending.Count -gt 0 -and -not $found) {
            $node = $pending.Pop()
            if ($node -eq $edge.Child) { $found = $true; break }
            if ($visited.ContainsKey($node)) { continue }
            $visited[$node] = $true
            foreach ($next in @($edges | Where-Object { $_.Child -eq $node })) {
                $pending.Push($next.Parent)
            }
        }
        if ($found) { $cyclicNames += $edge.Name }
    }
    return @($cyclicNames | Select-Object -Unique)
}

function Build-DeletePlan {
    param(
        [System.Collections.IEnumerable]$ManifestRows,
        [System.Collections.IEnumerable]$DependencyRows
    )

    $operationalRows = @($ManifestRows | Where-Object { $_.reset_scope -eq 'RESET_OPERATIONAL_SCOPE' })
    $operationalTables = @($operationalRows | ForEach-Object { $_.table_name } | Select-Object -Unique | Sort-Object)
    if (-not $operationalTables -or $operationalTables.Count -eq 0) {
        throw 'No operational reset candidates were found in the manifest.'
    }

    $blockedByProtectedChild = @(
        $DependencyRows |
        Where-Object {
            $_.parent_table -in $operationalTables -and
            $_.child_table -notin $operationalTables -and
            $_.parent_table -ne 'Users'
        }
    )
    if ($blockedByProtectedChild.Count -gt 0) {
        $first = $blockedByProtectedChild | Select-Object -First 1
        throw "Protected child $($first.child_table) still references operational parent $($first.parent_table) through $($first.foreign_key_name)."
    }

    $cyclicNames = Get-CyclicForeignKeyNames -OperationalTables $operationalTables -DependencyRows $DependencyRows
    $blockingDependencies = @()
    foreach ($constraint in @($DependencyRows | Group-Object foreign_key_name)) {
        $rows = @($constraint.Group)
        $first = $rows[0]
        if ($first.child_table -notin $operationalTables -or $first.parent_table -notin $operationalTables -or $first.child_table -eq $first.parent_table) {
            continue
        }

        $allNullable = @($rows | Where-Object { [int]$_.child_column_is_nullable -ne 1 }).Count -eq 0
        $outsideChecks = @($rows | Where-Object { [int]$_.child_column_in_check_constraint -ne 0 }).Count -eq 0
        $eventPreparation = $first.child_table -eq 'AccountingEvents' -and $allNullable
        $canBreakCycle = $first.foreign_key_name -in $cyclicNames -and ($eventPreparation -or ($outsideChecks -and $allNullable))
        $requiresChildFirst = $first.delete_referential_action -eq 'CASCADE' -or ($first.delete_referential_action -eq 'NO_ACTION' -and -not $canBreakCycle)
        if ($requiresChildFirst) {
            $blockingDependencies += $rows
        }
    }

    $remaining = [System.Collections.Generic.List[string]]::new()
    foreach ($table in $operationalTables) { $remaining.Add($table) }
    $ordered = [System.Collections.Generic.List[object]]::new()

    while ($remaining.Count -gt 0) {
        $ready = @(
            $remaining |
            Where-Object {
                $table = $_
                -not @(
                    $blockingDependencies |
                    Where-Object {
                        $_.parent_table -eq $table -and
                        $_.child_table -in $remaining
                    }
                ).Count
            } |
            Sort-Object
        )

        if ($ready.Count -eq 0) {
            throw "Dependency cycle detected among operational tables: $($remaining -join ', '). Foreign-key constraints will not be disabled."
        }

        foreach ($table in $ready) {
            $ordered.Add([pscustomobject]@{ TableName = $table })
            [void]$remaining.Remove($table)
        }
    }

    return @($ordered)
}

function Build-ExecutionSql {
    param(
        [System.Collections.IEnumerable]$DeletePlan,
        [System.Collections.IEnumerable]$DependencyRows,
        [switch]$SimulateFailure
    )

    if (-not $DeletePlan -or $DeletePlan.Count -eq 0) {
        throw 'No operational delete targets were found for the approved reset plan.'
    }

    $operationalTables = @($DeletePlan | ForEach-Object { $_.TableName })
    $cyclicNames = Get-CyclicForeignKeyNames -OperationalTables $operationalTables -DependencyRows $DependencyRows
    $nullableForeignKeys = @(
        $DependencyRows |
        Group-Object foreign_key_name |
        Where-Object {
            $rows = @($_.Group)
            $first = $rows[0]
            $first.child_table -in $operationalTables -and
            $first.parent_table -in $operationalTables -and
            $first.foreign_key_name -in $cyclicNames -and
            $first.delete_referential_action -eq 'NO_ACTION' -and
            @($rows | Where-Object { [int]$_.child_column_is_nullable -ne 1 }).Count -eq 0 -and
            @($rows | Where-Object { [int]$_.child_column_in_check_constraint -ne 0 }).Count -eq 0
        }
    )

    $sqlStatements = @(
        @"
PRINT 'ACCOUNTING_EVENTS_DETACH=START';
BEGIN TRY
    UPDATE [dbo].[AccountingEvents]
    SET [AccountingEventType] = 20,
        [SourceType] = N'ResetCleanup',
        [SourceId] = [AccountingEventId],
        [SourceOperationId] = NEWID(),
        [OriginalAccountingEventId] = NULL,
        [PaymentId] = NULL,
        [OrderId] = NULL,
        [MeasurementCardPrintHistoryId] = NULL,
        [ReadyMadeInventoryProductId] = NULL,
        [CustomerAdvanceApplicationId] = NULL,
        [InventoryReceiptPostingId] = NULL,
        [FabricConsumptionSourceId] = NULL,
        [ProductionMaterialConsumptionId] = NULL,
        [ReadyMadeSaleCostPostingId] = NULL,
        [ImportedReadyMadeInventoryReceiptId] = NULL,
        [ImportedReadyMadeSaleCostPostingId] = NULL,
        [ToolIssuanceId] = NULL,
        [ToolIssuanceReversalId] = NULL;
END TRY
BEGIN CATCH
    PRINT 'FIRST_FAILED_TABLE=[dbo].[AccountingEvents]';
    PRINT 'FIRST_FAILED_COMMAND=DETACH_OPERATIONAL_SOURCE_LINKS';
    PRINT 'ROLLBACK_REQUIRED=YES';
    THROW;
END CATCH;
PRINT 'ACCOUNTING_EVENTS_DETACH=COMPLETE';
"@
    )
    foreach ($group in $nullableForeignKeys) {
        $columns = @($group.Group | ForEach-Object { $_.child_column } | Select-Object -Unique)
        $assignments = $columns | ForEach-Object { "[$_] = NULL" }
        $predicates = $columns | ForEach-Object { "[$_] IS NOT NULL" }
        $sqlStatements += "PRINT 'CYCLE_BREAK=$($group.Group[0].foreign_key_name)'; UPDATE [dbo].[$($group.Group[0].child_table)] SET $($assignments -join ', ') WHERE $($predicates -join ' OR ');"
    }

    foreach ($item in $DeletePlan) {
        $deleteSql = if ($item.TableName -eq 'Users') {
            "DELETE FROM [dbo].[Users] WHERE [UserRole] <> N'Admin';"
        }
        else {
            "DELETE FROM [dbo].[$($item.TableName)];"
        }

        $failureLabel = "[dbo].[$($item.TableName)]"
        $escapedDeleteSql = $deleteSql.Replace("'", "''")
        $sqlStatements += @"
PRINT 'DELETE_START=$failureLabel';
BEGIN TRY
    $deleteSql
END TRY
BEGIN CATCH
    PRINT 'FIRST_FAILED_TABLE=$failureLabel';
    PRINT 'FIRST_FAILED_COMMAND=$escapedDeleteSql';
    PRINT 'ROLLBACK_REQUIRED=YES';
    THROW;
END CATCH;
"@
    }

    if ($SimulateFailure) {
        $sqlStatements += "PRINT 'FIRST_FAILED_TABLE=SYNTHETIC_FAIL_CLOSED_TEST'; PRINT 'FIRST_FAILED_COMMAND=THROW 51000'; THROW 51000, 'Synthetic fail-closed reset test.', 1;"
    }

    return $sqlStatements
}

function Build-DatabaseAssertionsSql {
    param(
        [System.Collections.IEnumerable]$ManifestRows
    )

    $statements = @()

    $auditBaselineValidation = @"
IF (SELECT COUNT_BIG(*) FROM dbo.PricingAuditLogs) < (SELECT COUNT_BIG(*) FROM #ProtectedPricingAuditLogs)
    THROW 51001, 'Protected PricingAuditLogs history was reduced.', 1;
IF EXISTS (
    SELECT PricingAuditLogId,RowHash FROM #ProtectedPricingAuditLogs
    EXCEPT
    SELECT PricingAuditLogId,
           HASHBYTES('SHA2_256', CONCAT(CAST(PricingAuditLogId AS nvarchar(19)),N'|',ISNULL(EntityType,N''),N'|',ISNULL(EntityId,N''),N'|',ISNULL(Action,N''),N'|',ISNULL(BeforeJson,N''),N'|',ISNULL(AfterJson,N''),N'|',ISNULL(Reason,N''),N'|',ISNULL(PerformedBy,N''),N'|',CONVERT(nvarchar(34),PerformedAt,127)))
    FROM dbo.PricingAuditLogs
)
    THROW 51001, 'Protected PricingAuditLogs history was modified or deleted.', 1;
"@
    $statements += $auditBaselineValidation

    foreach ($row in @($ManifestRows | Where-Object { $_.current_state_role -eq 'PRESERVE_BASELINE' -and $_.table_name -ne 'PricingAuditLogs' })) {
        $expected = [long]$row.current_row_count
        $table = $row.table_name
        $statements += "IF (SELECT COUNT_BIG(*) FROM [dbo].[$table]) <> $expected THROW 51001, 'Protected baseline count changed for $table.', 1;"
    }
    $statements += "IF (SELECT COUNT_BIG(*) FROM [dbo].[Users] WHERE [UserRole] = N'Admin' AND [IsActive] = 1) < 1 THROW 51002, 'No active Admin account remains.', 1;"
    return $statements
}

function Build-OperationalZeroAssertionsSql {
    param([System.Collections.IEnumerable]$DeletePlan)

    $statements = @()
    foreach ($item in $DeletePlan) {
        $predicate = if ($item.TableName -eq 'Users') { "[UserRole] <> N'Admin'" } else { '1=1' }
        $statements += "IF (SELECT COUNT_BIG(*) FROM [dbo].[$($item.TableName)] WHERE $predicate) <> 0 THROW 51003, 'Operational rows remain in $($item.TableName).', 1;"
    }
    return $statements
}

function Build-OrphanCheckSql {
    param([System.Collections.IEnumerable]$DependencyRows)

    $checks = @()
    foreach ($constraint in @($DependencyRows | Group-Object foreign_key_name)) {
        $rows = @($constraint.Group)
        $first = $rows[0]
        $joins = @($rows | ForEach-Object { "c.[$($_.child_column)] = p.[$($_.parent_column)]" })
        $nonNull = @($rows | ForEach-Object { "c.[$($_.child_column)] IS NOT NULL" })
        $nullParent = "p.[$($first.parent_column)] IS NULL"
        $checks += "SELECT COUNT_BIG(*) AS OrphanRows FROM [dbo].[$($first.child_table)] c LEFT JOIN [dbo].[$($first.parent_table)] p ON $($joins -join ' AND ') WHERE $($nonNull -join ' AND ') AND $nullParent"
    }

    return "SET NOCOUNT ON; SELECT ISNULL(SUM(OrphanRows),0) FROM (`n$($checks -join "`nUNION ALL`n")`n) allChecks;"
}

function Get-OperationalTableCount {
    param(
        [string]$Server,
        [string]$Database,
        [string]$Table
    )

    if ($Table -eq 'Users') {
        $query = "SET NOCOUNT ON; SELECT COUNT_BIG(*) FROM [dbo].[Users] WHERE [UserRole] <> N'Admin';"
    }
    else {
        $query = "SET NOCOUNT ON; SELECT COUNT_BIG(*) FROM [dbo].[$Table];"
    }
    $output = Invoke-SqlQuery -Query $query -Server $Server -Database $Database
    $value = ($output | Select-String -Pattern '\d+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1)
    if ($null -eq $value) { throw "Unable to read current count for operational table $Table." }
    return [long]$value
}

Assert-AuthorizedTarget -TargetDb $Database -AllowTestClone:$AllowTestClone
$manifestRows = Get-ManifestData -Path $ManifestPath
$dependencyRows = Get-ManifestData -Path $DependencyPath
Assert-ManifestConsistency -ManifestRows $manifestRows -DependencyRows $dependencyRows -Server $Server -Database $Database

$pureRows = @($manifestRows | Where-Object { $_.current_state_role -eq 'PURE_OPERATIONAL' })
$preserveRows = @($manifestRows | Where-Object { $_.current_state_role -eq 'PRESERVE_BASELINE' })
$mixedRows = @($manifestRows | Where-Object { $_.current_state_role -eq 'MIXED_RULE' })
$exceptionRows = @($manifestRows | Where-Object { $_.current_state_role -eq 'EXCEPTION_REVIEW' })
$operationalRows = @(
    $manifestRows |
    Where-Object { $_.current_state_role -in @('PURE_OPERATIONAL', 'MIXED_RULE', 'EXCEPTION_REVIEW') } |
    Where-Object { $_.table_name -notin $preserveRows.table_name }
)

$baselineCheck = @(
    'System_Settings','CashAccounts','LedgerAccounts','AccountingEventDefinitions','AccountRoleMappings',
    'InventoryClassCatalog','InventoryUnitCatalog','PricingProductTypes','MessageTemplates','Messages_Templates',
    'SecurityRoles','SecurityPermissions','RolePermissionMappings','UserRoleAssignments','UserClaimMappings','Users'
)

if ($Mode -eq 'Preview') {
    $previewPlan = Build-DeletePlan -ManifestRows $manifestRows -DependencyRows $dependencyRows

    Write-Host 'R3 SAFE ZERO-OPERATIONAL RESET PREVIEW'
    Write-Host "Target database: $Database"
    Write-Host "Pure operational tables: $($pureRows.Count)"
    Write-Host "Preserve baseline tables: $($preserveRows.Count)"
    Write-Host "Mixed-rule tables: $($mixedRows.Count)"
    Write-Host "Exception tables: $($exceptionRows.Count)"
    Write-Host "Operational cleanup candidates: $($previewPlan.Count)"
    Write-Host ''

    foreach ($item in $previewPlan) {
        Write-Host "DELETE_PLAN_ORDER=$($item.TableName)"
    }
    Write-Host ''

    foreach ($row in $operationalRows) {
        $schema = 'dbo'
        $table = $row.table_name
        $current = Get-CurrentTableCount -Server $Server -Database $Database -Schema $schema -Table $table
        $action = if ($table -eq 'Users') { 'DELETE non-Admin roles only' } else { 'DELETE ALL rows' }
        Write-Host "[$schema].[$table] -> current rows = $current ; planned action = $action"
    }

    foreach ($table in $baselineCheck) {
        $current = Get-CurrentTableCount -Server $Server -Database $Database -Schema 'dbo' -Table $table
        Write-Host "Protected baseline check [$table] -> current rows = $current"
    }

    Write-Host ''
    Write-Host 'Preview guard status: PASS'
    Write-Host 'No DELETE has been executed. This is a read-only preview.'
    exit 0
}

if ($Mode -eq 'Verify') {
    $deletePlan = Build-DeletePlan -ManifestRows $manifestRows -DependencyRows $dependencyRows
    $nonZeroTables = @()
    [long]$operationalRowsAfter = 0

    Write-Host 'R3 SAFE ZERO-OPERATIONAL RESET VERIFY (read-only)'
    Write-Host "Target database: $Database"

    foreach ($item in $deletePlan) {
        $count = Get-OperationalTableCount -Server $Server -Database $Database -Table $item.TableName
        $operationalRowsAfter += $count
        if ($count -ne 0) { $nonZeroTables += $item.TableName }
        Write-Host "OPERATIONAL_TABLE=$($item.TableName);ROWS=$count"
    }

    $protectedMismatches = @()
    foreach ($row in $preserveRows) {
        if ($row.table_name -eq 'PricingAuditLogs') {
            $actual = Get-CurrentTableCount -Server $Server -Database $Database -Schema 'dbo' -Table $row.table_name
            $minimum = [long]$row.current_row_count
            if ($actual -lt $minimum) { $protectedMismatches += "$($row.table_name):$actual/$minimum(minimum)" }
            continue
        }
        $actual = Get-CurrentTableCount -Server $Server -Database $Database -Schema 'dbo' -Table $row.table_name
        $expected = [long]$row.current_row_count
        if ($actual -ne $expected) { $protectedMismatches += "$($row.table_name):$actual/$expected" }
    }

    $adminQuery = "SET NOCOUNT ON; SELECT COUNT_BIG(*) FROM [dbo].[Users] WHERE [UserRole] = N'Admin' AND [IsActive] = 1;"
    $adminOutput = Invoke-SqlQuery -Query $adminQuery -Server $Server -Database $Database
    $adminCount = [long](($adminOutput | Select-String -Pattern '\d+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1))

    $orphanOutput = Invoke-SqlQuery -Query (Build-OrphanCheckSql -DependencyRows $dependencyRows) -Server $Server -Database $Database
    $orphanCount = [long](($orphanOutput | Select-String -Pattern '\d+' -AllMatches | ForEach-Object { $_.Matches.Value } | Select-Object -Last 1))

    $financialTables = @('AccountingEvents','CashMovements','CustomerAdvanceApplications','CustomerLedgerEntries','EmployeeLedgerEntries','FinancialTransactions','JournalEntries','JournalEntryLines','Payments','PaymentDisputes','SupplierLedgerEntries','SupplierPayments','SupplierPaymentAllocations','SupplierFinancialInvoices','SupplierFinancialPayments','SupplierFinancialPaymentAllocations','TailoringCostPostings')
    $financialRows = 0
    foreach ($table in $financialTables) {
        if ($table -in $deletePlan.TableName) {
            $financialRows += Get-OperationalTableCount -Server $Server -Database $Database -Table $table
        }
    }

    $verifyPass = $operationalRowsAfter -eq 0 -and $nonZeroTables.Count -eq 0 -and $protectedMismatches.Count -eq 0 -and $orphanCount -eq 0 -and $financialRows -eq 0 -and $adminCount -ge 1
    Write-Host "VERIFY_RESULT=$(if ($verifyPass) { 'PASS' } else { 'FAIL' })"
    Write-Host "OPERATIONAL_ROWS_AFTER=$operationalRowsAfter"
    Write-Host "NONZERO_OPERATIONAL_TABLES_AFTER=$(if ($nonZeroTables.Count -eq 0) { 'NONE' } else { $nonZeroTables -join ',' })"
    Write-Host "PROTECTED_ROWS_PRESERVED=$(if ($protectedMismatches.Count -eq 0) { 'PASS' } else { 'FAIL' })"
    Write-Host "ORPHAN_CHECK=$(if ($orphanCount -eq 0) { 'PASS' } else { 'FAIL' })"
    Write-Host "FINANCIAL_INTEGRITY=$(if ($financialRows -eq 0) { 'PASS' } else { 'FAIL' })"
    Write-Host "ADMIN_LOGIN_PRESERVED=$(if ($adminCount -ge 1) { 'PASS' } else { 'FAIL' })"
    Write-Host "PROTECTED_BASELINE_MISMATCHES=$(if ($protectedMismatches.Count -eq 0) { 'NONE' } else { $protectedMismatches -join ',' })"
    if (-not $verifyPass) { exit 1 }
    exit 0
}

if ($Mode -eq 'Execute') {
    if (-not $AllowExecute) {
        throw 'Execute mode requires -AllowExecute. No destructive reset was executed.'
    }

    if ($SimulateFailure -and -not $AllowTestClone) {
        throw 'Synthetic failure is permitted only for the approved isolated test clone with -AllowTestClone.'
    }

    $deletePlan = Build-DeletePlan -ManifestRows $manifestRows -DependencyRows $dependencyRows
    $deleteSql = Build-ExecutionSql -DeletePlan $deletePlan -DependencyRows $dependencyRows -SimulateFailure:$SimulateFailure

    Write-Host 'Executing fail-closed safe reset plan...'
    Write-Host "Delete targets: $($deletePlan.Count)"
    Write-Host "Protected baseline tables: $($preserveRows.Count)"
    Write-Host 'Foreign-key constraints remain enabled.'

    $preflightAssertions = Build-DatabaseAssertionsSql -ManifestRows $manifestRows
    $postDeleteAssertions = Build-OperationalZeroAssertionsSql -DeletePlan $deletePlan
    $transactionSql = @"
SET QUOTED_IDENTIFIER ON;
SET ANSI_WARNINGS ON;
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    SELECT PricingAuditLogId,
           HASHBYTES('SHA2_256', CONCAT(CAST(PricingAuditLogId AS nvarchar(19)),N'|',ISNULL(EntityType,N''),N'|',ISNULL(EntityId,N''),N'|',ISNULL(Action,N''),N'|',ISNULL(BeforeJson,N''),N'|',ISNULL(AfterJson,N''),N'|',ISNULL(Reason,N''),N'|',ISNULL(PerformedBy,N''),N'|',CONVERT(nvarchar(34),PerformedAt,127))) AS RowHash
    INTO #ProtectedPricingAuditLogs
    FROM dbo.PricingAuditLogs;
    $($preflightAssertions -join "`n    ")
    $($deleteSql -join "`n")
    $($postDeleteAssertions -join "`n    ")
    $($preflightAssertions -join "`n    ")
    COMMIT TRANSACTION;
    PRINT 'COMMIT_PROVEN=YES';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT 'ROLLBACK_PROVEN=YES';
    THROW;
END CATCH;
"@

    $executionOutput = Invoke-SqlQuery -Query $transactionSql -Server $Server -Database $Database
    $executionText = $executionOutput | Out-String
    if ($executionText -notmatch 'COMMIT_PROVEN=YES') {
        throw 'Reset transaction completed without provable COMMIT evidence.'
    }
    $executionOutput | ForEach-Object { Write-Host $_ }
    Write-Host 'EXECUTE_RESULT=COMMITTED'
    Write-Host 'Real execution completed successfully after proven COMMIT.'
    exit 0
}

throw "Unknown mode: $Mode"
