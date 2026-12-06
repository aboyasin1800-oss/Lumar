SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52810, N'Enterprise expense center is restricted to the approved development database.', 1;

DECLARE @expenseAccountId int = (
    SELECT TOP (1) LedgerAccountId
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'5300'
      AND AccountName = N'Operating Consumables Expense'
      AND AccountType = N'Expense'
      AND IsActive = 1
    ORDER BY LedgerAccountId
);

IF @expenseAccountId IS NULL
    THROW 52811, N'Ledger account 5300 is unavailable or no longer matches enterprise expense contract.', 1;

IF EXISTS (
    SELECT 1 FROM dbo.AccountRoleMappings
    WHERE AccountRole = N'EnterpriseExpense'
      AND (LedgerAccountId IS NULL OR LedgerAccountId <> @expenseAccountId)
)
    THROW 52812, N'The EnterpriseExpense account role conflicts with ledger account 5300.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountRoleMappings WHERE AccountRole = N'EnterpriseExpense')
    INSERT dbo.AccountRoleMappings(AccountRole, LedgerAccountId, IsEnabled)
    VALUES(N'EnterpriseExpense', @expenseAccountId, 1);
ELSE
    UPDATE dbo.AccountRoleMappings
    SET LedgerAccountId = @expenseAccountId, IsEnabled = 1
    WHERE AccountRole = N'EnterpriseExpense';

IF EXISTS (
    SELECT 1 FROM dbo.AccountingEventDefinitions
    WHERE AccountingEventType = 38
      AND (EventName <> N'EnterpriseExpense'
           OR SourceType <> N'EnterpriseExpense'
           OR DebitAccountRole <> N'EnterpriseExpense'
           OR CreditAccountRole <> N'Cash'
           OR CashDirection <> 2
           OR RequiresCashMovement <> 1)
)
    THROW 52813, N'Accounting event type 38 conflicts with an existing event contract.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountingEventDefinitions WHERE AccountingEventType = 38)
    INSERT dbo.AccountingEventDefinitions
        (AccountingEventType, EventName, SourceType, DebitAccountRole, CreditAccountRole,
         CashDirection, RequiresCashMovement, LiabilityImpact, ExpenseImpact, InventoryImpact,
         IsEnabled, IsBusinessRuntimeEnabled)
    VALUES(38, N'EnterpriseExpense', N'EnterpriseExpense', N'EnterpriseExpense', N'Cash',
           2, 1, 0, 1, 0, 1, 0);
ELSE
    UPDATE dbo.AccountingEventDefinitions
    SET EventName = N'EnterpriseExpense',
        SourceType = N'EnterpriseExpense',
        DebitAccountRole = N'EnterpriseExpense',
        CreditAccountRole = N'Cash',
        CashDirection = 2,
        RequiresCashMovement = 1,
        LiabilityImpact = 0,
        ExpenseImpact = 1,
        InventoryImpact = 0,
        IsEnabled = 1,
        IsBusinessRuntimeEnabled = 0
    WHERE AccountingEventType = 38;

IF OBJECT_ID(N'dbo.EnterpriseExpenses', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.EnterpriseExpenses
    (
        EnterpriseExpenseId bigint IDENTITY(1,1) NOT NULL,
        BatchOperationId uniqueidentifier NOT NULL,
        CashAccountId int NOT NULL,
        Amount decimal(18,2) NOT NULL,
        ExpenseDate date NOT NULL,
        Details nvarchar(500) NOT NULL,
        Notes nvarchar(1000) NULL,
        ReferenceNumber nvarchar(200) NOT NULL,
        SourceOperationId uniqueidentifier NOT NULL,
        AccountingEventId bigint NULL,
        Status nvarchar(20) NOT NULL CONSTRAINT DF_EnterpriseExpenses_Status DEFAULT N'Posted',
        FirstSavedAt datetime2(7) NOT NULL CONSTRAINT DF_EnterpriseExpenses_FirstSavedAt DEFAULT SYSUTCDATETIME(),
        CreatedAt datetime2(7) NOT NULL CONSTRAINT DF_EnterpriseExpenses_CreatedAt DEFAULT SYSUTCDATETIME(),
        CreatedBy nvarchar(100) NOT NULL,
        UpdatedAt datetime2(7) NULL,
        UpdatedBy nvarchar(100) NULL,
        OriginalEnterpriseExpenseId bigint NULL,
        ReversalReason nvarchar(500) NULL,
        ReversedAt datetime2(7) NULL,
        ReversedBy nvarchar(100) NULL,
        ReversalAccountingEventId bigint NULL,
        ReversalSourceOperationId uniqueidentifier NULL,
        CONSTRAINT PK_EnterpriseExpenses PRIMARY KEY (EnterpriseExpenseId),
        CONSTRAINT FK_EnterpriseExpenses_CashAccounts FOREIGN KEY (CashAccountId)
            REFERENCES dbo.CashAccounts(CashAccountId),
        CONSTRAINT FK_EnterpriseExpenses_AccountingEvents FOREIGN KEY (AccountingEventId)
            REFERENCES dbo.AccountingEvents(AccountingEventId),
        CONSTRAINT FK_EnterpriseExpenses_Original FOREIGN KEY (OriginalEnterpriseExpenseId)
            REFERENCES dbo.EnterpriseExpenses(EnterpriseExpenseId),
        CONSTRAINT FK_EnterpriseExpenses_ReversalAccountingEvents FOREIGN KEY (ReversalAccountingEventId)
            REFERENCES dbo.AccountingEvents(AccountingEventId),
        CONSTRAINT CK_EnterpriseExpenses_Amount CHECK (Amount > 0),
        CONSTRAINT CK_EnterpriseExpenses_Status CHECK (Status IN (N'Posted', N'Reversed')),
        CONSTRAINT CK_EnterpriseExpenses_Details CHECK (LEN(LTRIM(RTRIM(Details))) > 0)
    );

    CREATE UNIQUE INDEX UX_EnterpriseExpenses_SourceOperation
        ON dbo.EnterpriseExpenses(SourceOperationId);

    CREATE UNIQUE INDEX UX_EnterpriseExpenses_AccountingEvent
        ON dbo.EnterpriseExpenses(AccountingEventId)
        WHERE AccountingEventId IS NOT NULL;

    CREATE UNIQUE INDEX UX_EnterpriseExpenses_ReversalSourceOperation
        ON dbo.EnterpriseExpenses(ReversalSourceOperationId)
        WHERE ReversalSourceOperationId IS NOT NULL;

    CREATE INDEX IX_EnterpriseExpenses_ExpenseDate
        ON dbo.EnterpriseExpenses(ExpenseDate, EnterpriseExpenseId);

    CREATE INDEX IX_EnterpriseExpenses_CashStatus
        ON dbo.EnterpriseExpenses(CashAccountId, Status, ExpenseDate);

    CREATE INDEX IX_EnterpriseExpenses_Batch
        ON dbo.EnterpriseExpenses(BatchOperationId, EnterpriseExpenseId);
END;

IF OBJECT_ID(N'dbo.usp_EnterpriseExpenseEdit', N'P') IS NULL
BEGIN
    EXEC(N'
    CREATE PROCEDURE dbo.usp_EnterpriseExpenseEdit
        @EnterpriseExpenseId bigint,
        @Amount decimal(18,2),
        @ExpenseDate date,
        @Details nvarchar(500),
        @Notes nvarchar(1000),
        @UpdatedBy nvarchar(100)
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;
        IF @@TRANCOUNT=0 THROW 52820,N''Enterprise expense edit requires a caller-owned transaction.'',1;
        DECLARE @firstSavedAt datetime2(7),@status nvarchar(20);
        SELECT @firstSavedAt=FirstSavedAt,@status=Status
        FROM dbo.EnterpriseExpenses WITH(UPDLOCK,HOLDLOCK)
        WHERE EnterpriseExpenseId=@EnterpriseExpenseId;
        IF @firstSavedAt IS NULL OR @status<>N''Posted'' THROW 52821,N''Enterprise expense cannot be edited.'',1;
        IF DATEDIFF(SECOND,@firstSavedAt,SYSUTCDATETIME())>=86400 THROW 52822,N''The 24-hour edit window has expired.'',1;
        IF @Amount<=0 OR LEN(LTRIM(RTRIM(@Details)))=0 THROW 52823,N''Enterprise expense edit is invalid.'',1;
        UPDATE dbo.EnterpriseExpenses
        SET Amount=@Amount,ExpenseDate=@ExpenseDate,Details=@Details,Notes=@Notes,
            UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@UpdatedBy
        WHERE EnterpriseExpenseId=@EnterpriseExpenseId;
    END;');
END;

IF EXISTS (
    SELECT 1 FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND name = N'CK_AccountingEvents_Type'
)
BEGIN
    ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_Type;
    ALTER TABLE dbo.AccountingEvents
    ADD CONSTRAINT CK_AccountingEvents_Type
    CHECK (
        ([AccountingEventType] >= 1 AND [AccountingEventType] <= 15)
        OR ([AccountingEventType] >= 20 AND [AccountingEventType] <= 38)
    );
END;
