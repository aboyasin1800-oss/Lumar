SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52710, N'Supplier fixed asset invoice foundation is restricted to the approved development database.', 1;

IF EXISTS (
    SELECT 1
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'1500'
      AND (AccountName <> N'الأصول الثابتة' OR AccountType <> N'Asset')
)
    THROW 52711, N'Account code 1500 conflicts with an existing ledger account.', 1;

IF NOT EXISTS (
    SELECT 1
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'1500'
)
    INSERT dbo.LedgerAccounts (AccountCode, AccountName, AccountType, IsActive, CreatedAt)
    VALUES (N'1500', N'الأصول الثابتة', N'Asset', 1, SYSUTCDATETIME());

DECLARE @fixedAssetLedgerId int = (
    SELECT TOP (1) LedgerAccountId
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'1500'
      AND AccountName = N'الأصول الثابتة'
      AND AccountType = N'Asset'
      AND IsActive = 1
    ORDER BY LedgerAccountId
);

IF @fixedAssetLedgerId IS NULL
    THROW 52712, N'The approved fixed asset ledger account is unavailable.', 1;

IF EXISTS (
    SELECT 1
    FROM dbo.AccountRoleMappings
    WHERE AccountRole = N'FixedAsset'
      AND (LedgerAccountId IS NULL OR LedgerAccountId <> @fixedAssetLedgerId)
)
    THROW 52713, N'The FixedAsset account role conflicts with the approved fixed asset account.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountRoleMappings WHERE AccountRole = N'FixedAsset')
    INSERT dbo.AccountRoleMappings (AccountRole, LedgerAccountId, IsEnabled)
    VALUES (N'FixedAsset', @fixedAssetLedgerId, 1);
ELSE
    UPDATE dbo.AccountRoleMappings
    SET LedgerAccountId = @fixedAssetLedgerId,
        IsEnabled = 1
    WHERE AccountRole = N'FixedAsset';

IF EXISTS (
    SELECT 1
    FROM dbo.AccountingEventDefinitions
    WHERE AccountingEventType = 37
      AND (EventName <> N'SupplierFixedAssetInvoice'
           OR SourceType <> N'SupplierInvoice'
           OR DebitAccountRole <> N'FixedAsset'
           OR CreditAccountRole <> N'SupplierLiability'
           OR CashDirection IS NOT NULL
           OR RequiresCashMovement <> 0)
)
    THROW 52714, N'Accounting event type 37 conflicts with an existing event contract.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountingEventDefinitions WHERE AccountingEventType = 37)
    INSERT dbo.AccountingEventDefinitions
        (AccountingEventType, EventName, SourceType, DebitAccountRole, CreditAccountRole,
         CashDirection, RequiresCashMovement, LiabilityImpact, ExpenseImpact, InventoryImpact,
         IsEnabled, IsBusinessRuntimeEnabled)
    VALUES
        (37, N'SupplierFixedAssetInvoice', N'SupplierInvoice', N'FixedAsset', N'SupplierLiability',
         NULL, 0, 1, 0, 0, 1, 0);
ELSE
    UPDATE dbo.AccountingEventDefinitions
    SET EventName = N'SupplierFixedAssetInvoice',
        SourceType = N'SupplierInvoice',
        DebitAccountRole = N'FixedAsset',
        CreditAccountRole = N'SupplierLiability',
        CashDirection = NULL,
        RequiresCashMovement = 0,
        LiabilityImpact = 1,
        ExpenseImpact = 0,
        InventoryImpact = 0,
        IsEnabled = 1,
        IsBusinessRuntimeEnabled = 0
    WHERE AccountingEventType = 37;

IF OBJECT_ID(N'dbo.FixedAssets', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FixedAssets
    (
        FixedAssetId bigint IDENTITY(1,1) NOT NULL,
        AssetName nvarchar(200) NOT NULL,
        Category nvarchar(100) NOT NULL,
        Description nvarchar(1000) NULL,
        OriginalValue decimal(18,2) NOT NULL,
        Quantity decimal(18,6) NOT NULL,
        AcquisitionDate date NOT NULL,
        Status nvarchar(20) NOT NULL CONSTRAINT DF_FixedAssets_Status DEFAULT N'Active',
        ReferenceNumber nvarchar(200) NOT NULL,
        SupplierId int NOT NULL,
        SupplierInvoiceId int NOT NULL,
        SupplierInvoiceLineId bigint NOT NULL,
        SourceOperationId uniqueidentifier NOT NULL,
        CreatedBy nvarchar(100) NOT NULL,
        CreatedAt datetime2(7) NOT NULL CONSTRAINT DF_FixedAssets_CreatedAt DEFAULT SYSUTCDATETIME(),
        ReversedAt datetime2(7) NULL,
        ReversalReason nvarchar(500) NULL,
        ReversedBy nvarchar(100) NULL,
        ReversalAccountingEventId bigint NULL,
        ReversalSourceOperationId uniqueidentifier NULL,
        CONSTRAINT PK_FixedAssets PRIMARY KEY (FixedAssetId),
        CONSTRAINT FK_FixedAssets_Suppliers FOREIGN KEY (SupplierId)
            REFERENCES dbo.Suppliers(SupplierId),
        CONSTRAINT FK_FixedAssets_SupplierInvoices FOREIGN KEY (SupplierInvoiceId)
            REFERENCES dbo.SupplierFinancialInvoices(SupplierInvoiceId),
        CONSTRAINT FK_FixedAssets_SupplierInvoiceLines FOREIGN KEY (SupplierInvoiceLineId)
            REFERENCES dbo.SupplierInvoiceLines(SupplierInvoiceLineId),
        CONSTRAINT FK_FixedAssets_ReversalAccountingEvents FOREIGN KEY (ReversalAccountingEventId)
            REFERENCES dbo.AccountingEvents(AccountingEventId),
        CONSTRAINT CK_FixedAssets_OriginalValue CHECK (OriginalValue > 0),
        CONSTRAINT CK_FixedAssets_Quantity CHECK (Quantity > 0),
        CONSTRAINT CK_FixedAssets_Status CHECK (Status IN (N'Active', N'Reversed'))
    );

    CREATE UNIQUE INDEX UX_FixedAssets_SupplierInvoiceLine
        ON dbo.FixedAssets(SupplierInvoiceLineId);

    CREATE UNIQUE INDEX UX_FixedAssets_SourceOperation
        ON dbo.FixedAssets(SourceOperationId);

    CREATE UNIQUE INDEX UX_FixedAssets_ReversalSourceOperation
        ON dbo.FixedAssets(ReversalSourceOperationId)
        WHERE ReversalSourceOperationId IS NOT NULL;

    CREATE INDEX IX_FixedAssets_SupplierInvoice
        ON dbo.FixedAssets(SupplierInvoiceId, SupplierInvoiceLineId);

    CREATE INDEX IX_FixedAssets_Status
        ON dbo.FixedAssets(Status, AcquisitionDate);
END;

IF NOT EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND name = N'CK_AccountingEvents_Type'
)
    THROW 52715, N'The accounting event type constraint is missing.', 1;

ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_Type;
ALTER TABLE dbo.AccountingEvents
ADD CONSTRAINT CK_AccountingEvents_Type
CHECK (
    ([AccountingEventType] >= 1 AND [AccountingEventType] <= 15)
    OR ([AccountingEventType] >= 20 AND [AccountingEventType] <= 37)
);
GO

IF EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND name = N'CK_AccountingEvents_SourceCardinality'
)
BEGIN
    DECLARE @sourceCardinality nvarchar(max) = (
        SELECT cc.definition
        FROM sys.check_constraints cc
        WHERE cc.parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
          AND cc.name = N'CK_AccountingEvents_SourceCardinality'
    );

    ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_SourceCardinality;

    IF @sourceCardinality IS NULL
        THROW 52716, N'The existing accounting event source-cardinality contract is missing.', 1;

    DECLARE @sourceCardinalityInner nvarchar(max) = SUBSTRING(@sourceCardinality, 2, LEN(@sourceCardinality) - 2);
    DECLARE @sourceCardinalitySql nvarchar(max) =
        N'ALTER TABLE dbo.AccountingEvents ADD CONSTRAINT CK_AccountingEvents_SourceCardinality CHECK (((' +
        @sourceCardinalityInner + N') OR [AccountingEventType]=(36) OR [AccountingEventType]=(37)))';

    EXEC sys.sp_executesql @sourceCardinalitySql;
END;
