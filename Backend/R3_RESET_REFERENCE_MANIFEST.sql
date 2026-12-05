SET NOCOUNT ON;
WITH live AS (
  SELECT s.name AS schema_name, t.name AS table_name, ISNULL(SUM(p.rows),0) AS current_row_count
  FROM sys.tables t
  JOIN sys.schemas s ON s.schema_id=t.schema_id
  LEFT JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN (0,1)
  WHERE t.is_ms_shipped=0
  GROUP BY s.name,t.name
), protected(table_name) AS (
  SELECT table_name FROM (VALUES (N'__EFMigrationsHistory'),(N'AccountingEventDefinitions'),(N'AccountRoleMappings'),(N'BackupTrustRecords'),(N'CashAccounts'),(N'EmployeeContractTemplates'),(N'InventoryClassCatalog'),(N'InventoryFoundationProcedureBackups'),(N'InventoryUnitCatalog'),(N'LedgerAccounts'),(N'LoyaltyPiecePointSettings'),(N'LoyaltyProgramSettings'),(N'LoyaltyReadyMadeProductTypePointSettings'),(N'LoyaltyRules'),(N'MessageTemplates'),(N'Messages_Templates'),(N'PricingApprovalHistory'),(N'PricingAuditLogs'),(N'PricingConsumptionRules'),(N'PricingCostItems'),(N'PricingCostMatrices'),(N'PricingCostMatrixItems'),(N'PricingMarginPolicies'),(N'PricingMeasurementCostGroupVersions'),(N'PricingMeasurementCostBands'),(N'PricingMeasurementFields'),(N'PricingMeasurementProfiles'),(N'PricingProductTypes'),(N'PricingRules'),(N'PricingSimulationRuns'),(N'PricingSizeClasses'),(N'PricingWastePolicies'),(N'RolePermissionMappings'),(N'ScannerStageProductPermissions'),(N'Scanners'),(N'SecurityPermissions'),(N'SecurityRoles'),(N'UserClaimMappings'),(N'UserRoleAssignments'),(N'VipLevelEvaluationCriteria'),(N'VipLevels'),(N'Warehouses'),(N'Departments'),(N'System_Settings'),(N'PieceWageRates')) v(table_name)
)
SELECT l.schema_name,l.table_name,l.current_row_count,
       CASE WHEN l.table_name=N'Users' THEN N'MIXED_RULE' WHEN p.table_name IS NOT NULL THEN N'PRESERVE_BASELINE' ELSE N'PURE_OPERATIONAL' END AS current_state_role,
       CASE WHEN l.table_name=N'Users' OR p.table_name IS NULL THEN N'RESET_OPERATIONAL_SCOPE' ELSE N'PRESERVE_BASELINE_SCOPE' END AS reset_scope,
       CASE WHEN l.table_name=N'Users' THEN N'PRESERVE_ADMIN_ONLY' WHEN p.table_name IS NOT NULL THEN N'PROTECT_CURRENT_BASELINE' ELSE N'RETAIN_CURRENT_IDENTITY' END AS preserve_scope,
       CASE WHEN l.table_name=N'Users' THEN N'ADMIN_ROWSET_AND_LOGIN_CONTINUITY' WHEN p.table_name IS NOT NULL THEN N'CURRENT_ROWSET_AND_FK_INTEGRITY' ELSE N'PARENT_CHILD_FK_AND_OPERATIONAL_ZERO' END AS baseline_verification_method,
       CASE WHEN l.table_name=N'Users' THEN N'Mixed identity table: preserve active Admin accounts and remove operational Customer, Employee, and Supplier accounts.' WHEN p.table_name IS NOT NULL THEN N'Protected reference, security foundation, configuration, template, or immutable identity baseline.' ELSE N'Operational test-created lifecycle data; delete all rows with FK-child-first ordering.' END AS notes
FROM live l LEFT JOIN protected p ON p.table_name=l.table_name
ORDER BY l.schema_name,l.table_name;