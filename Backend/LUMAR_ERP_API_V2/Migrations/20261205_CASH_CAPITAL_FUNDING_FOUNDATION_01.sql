SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52610, N'Cash capital funding is restricted to the approved development database.', 1;

IF EXISTS (
    SELECT 1
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'3000'
      AND (AccountName <> N'رأس مال المنشأة' OR AccountType <> N'Equity')
)
    THROW 52611, N'Account code 3000 conflicts with an existing ledger account.', 1;

IF NOT EXISTS (
    SELECT 1
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'3000'
)
    INSERT dbo.LedgerAccounts (AccountCode, AccountName, AccountType, IsActive, CreatedAt)
    VALUES (N'3000', N'رأس مال المنشأة', N'Equity', 1, SYSUTCDATETIME());

DECLARE @capitalLedgerId int = (
    SELECT TOP (1) LedgerAccountId
    FROM dbo.LedgerAccounts
    WHERE AccountCode = N'3000'
      AND AccountName = N'رأس مال المنشأة'
      AND AccountType = N'Equity'
      AND IsActive = 1
    ORDER BY LedgerAccountId
);

IF @capitalLedgerId IS NULL
    THROW 52612, N'The approved owner capital ledger account is unavailable.', 1;

IF EXISTS (
    SELECT 1
    FROM dbo.AccountRoleMappings
    WHERE AccountRole = N'OwnerCapital'
      AND (LedgerAccountId IS NULL OR LedgerAccountId <> @capitalLedgerId)
)
    THROW 52613, N'The OwnerCapital account role conflicts with the approved capital account.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountRoleMappings WHERE AccountRole = N'OwnerCapital')
    INSERT dbo.AccountRoleMappings (AccountRole, LedgerAccountId, IsEnabled)
    VALUES (N'OwnerCapital', @capitalLedgerId, 1);
ELSE
    UPDATE dbo.AccountRoleMappings
    SET LedgerAccountId = @capitalLedgerId,
        IsEnabled = 1
    WHERE AccountRole = N'OwnerCapital';

IF EXISTS (
    SELECT 1
    FROM dbo.AccountingEventDefinitions
    WHERE AccountingEventType = 36
      AND (EventName <> N'CapitalCashFunding'
           OR SourceType <> N'CapitalFunding'
           OR DebitAccountRole <> N'Cash'
           OR CreditAccountRole <> N'OwnerCapital'
           OR CashDirection <> 1
           OR RequiresCashMovement <> 1)
)
    THROW 52614, N'Accounting event type 36 conflicts with an existing event contract.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.AccountingEventDefinitions WHERE AccountingEventType = 36)
    INSERT dbo.AccountingEventDefinitions
        (AccountingEventType, EventName, SourceType, DebitAccountRole, CreditAccountRole,
         CashDirection, RequiresCashMovement, LiabilityImpact, ExpenseImpact, InventoryImpact,
         IsEnabled, IsBusinessRuntimeEnabled)
    VALUES
        (36, N'CapitalCashFunding', N'CapitalFunding', N'Cash', N'OwnerCapital',
         1, 1, 0, 0, 0, 1, 0);
ELSE
    UPDATE dbo.AccountingEventDefinitions
    SET EventName = N'CapitalCashFunding',
        SourceType = N'CapitalFunding',
        DebitAccountRole = N'Cash',
        CreditAccountRole = N'OwnerCapital',
        CashDirection = 1,
        RequiresCashMovement = 1,
        LiabilityImpact = 0,
        ExpenseImpact = 0,
        InventoryImpact = 0,
        IsEnabled = 1,
        IsBusinessRuntimeEnabled = 0
    WHERE AccountingEventType = 36;

IF OBJECT_ID(N'dbo.CapitalFundingTransactions', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.CapitalFundingTransactions
    (
        CapitalFundingTransactionId bigint IDENTITY(1,1) NOT NULL,
        CashAccountId int NOT NULL,
        Amount decimal(18,2) NOT NULL,
        FundingDate date NOT NULL,
        ReferenceNumber nvarchar(200) NOT NULL,
        Notes nvarchar(1000) NULL,
        SourceOperationId uniqueidentifier NOT NULL,
        AccountingEventId bigint NULL,
        Status nvarchar(20) NOT NULL CONSTRAINT DF_CapitalFundingTransactions_Status DEFAULT N'Posted',
        CreatedBy nvarchar(100) NOT NULL,
        CreatedAt datetime2(7) NOT NULL CONSTRAINT DF_CapitalFundingTransactions_CreatedAt DEFAULT SYSUTCDATETIME(),
        ReversedAt datetime2(7) NULL,
        ReversalReason nvarchar(500) NULL,
        ReversedBy nvarchar(100) NULL,
        ReversalAccountingEventId bigint NULL,
        ReversalSourceOperationId uniqueidentifier NULL,
        CONSTRAINT PK_CapitalFundingTransactions PRIMARY KEY (CapitalFundingTransactionId),
        CONSTRAINT FK_CapitalFundingTransactions_CashAccounts FOREIGN KEY (CashAccountId)
            REFERENCES dbo.CashAccounts(CashAccountId),
        CONSTRAINT FK_CapitalFundingTransactions_AccountingEvents FOREIGN KEY (AccountingEventId)
            REFERENCES dbo.AccountingEvents(AccountingEventId),
        CONSTRAINT CK_CapitalFundingTransactions_Amount CHECK (Amount > 0),
        CONSTRAINT CK_CapitalFundingTransactions_Status CHECK (Status IN (N'Posted', N'Reversed'))
    );

    CREATE UNIQUE INDEX UX_CapitalFundingTransactions_SourceOperation
        ON dbo.CapitalFundingTransactions(SourceOperationId);

    CREATE UNIQUE INDEX UX_CapitalFundingTransactions_AccountingEvent
        ON dbo.CapitalFundingTransactions(AccountingEventId)
        WHERE AccountingEventId IS NOT NULL;
END;

IF COL_LENGTH(N'dbo.CapitalFundingTransactions', N'ReversalAccountingEventId') IS NULL
    ALTER TABLE dbo.CapitalFundingTransactions ADD ReversalAccountingEventId bigint NULL;
GO

IF COL_LENGTH(N'dbo.CapitalFundingTransactions', N'ReversalSourceOperationId') IS NULL
    ALTER TABLE dbo.CapitalFundingTransactions ADD ReversalSourceOperationId uniqueidentifier NULL;
GO

IF NOT EXISTS (
    SELECT 1
    FROM sys.foreign_keys
    WHERE name = N'FK_CapitalFundingTransactions_ReversalAccountingEvents'
)
    ALTER TABLE dbo.CapitalFundingTransactions
    ADD CONSTRAINT FK_CapitalFundingTransactions_ReversalAccountingEvents
        FOREIGN KEY (ReversalAccountingEventId) REFERENCES dbo.AccountingEvents(AccountingEventId);
GO

IF NOT EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.CapitalFundingTransactions')
      AND name = N'UX_CapitalFundingTransactions_ReversalSourceOperation'
)
    CREATE UNIQUE INDEX UX_CapitalFundingTransactions_ReversalSourceOperation
        ON dbo.CapitalFundingTransactions(ReversalSourceOperationId)
        WHERE ReversalSourceOperationId IS NOT NULL;
GO

EXEC(N'
CREATE OR ALTER PROCEDURE dbo.usp_ReverseFoundationAccountingEvent
 @OriginalAccountingEventId bigint,@SourceOperationId uniqueidentifier,@ReferenceNumber nvarchar(200),@Reason nvarchar(500),@ReversedBy nvarchar(100)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @@TRANCOUNT=0 THROW 51942,N''Foundation reversals require a caller-owned transaction.'',1;
 IF @SourceOperationId IS NULL OR @Reason IS NULL OR @ReversedBy IS NULL THROW 51943,N''The reversal is incomplete.'',1;
 DECLARE @amount decimal(18,2),@originalType tinyint,@originalStatus nvarchar(20),@originalSourceType nvarchar(50),@originalSourceId bigint;
 SELECT @amount=PostingAmount,@originalType=AccountingEventType,@originalStatus=Status,@originalSourceType=SourceType,@originalSourceId=SourceId FROM dbo.AccountingEvents WITH(UPDLOCK,HOLDLOCK) WHERE AccountingEventId=@OriginalAccountingEventId;
 IF @amount IS NULL OR (@originalType NOT BETWEEN 20 AND 32 AND @originalType NOT IN(5,7,8,9,11,13,35,36)) OR @originalStatus<>N''Posted'' THROW 51944,N''The original event cannot be reversed.'',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.AccountingEventDefinitions WHERE AccountingEventType=33 AND IsEnabled=1 AND IsBusinessRuntimeEnabled=0) THROW 51945,N''The reversal definition is disabled.'',1;
 IF EXISTS(SELECT 1 FROM dbo.AccountingEvents WHERE OriginalAccountingEventId=@OriginalAccountingEventId) THROW 51946,N''The original event has already been reversed.'',1;
 DECLARE @existing bigint; SELECT @existing=AccountingEventId FROM dbo.AccountingEvents WITH(UPDLOCK,HOLDLOCK) WHERE SourceOperationId=@SourceOperationId AND AccountingEventType=33;
 IF @existing IS NOT NULL BEGIN SELECT @existing AS AccountingEventId,CAST(1 AS bit) AS IsExisting; RETURN; END;
 INSERT dbo.AccountingEvents(AccountingEventType,PostingAmount,SourceType,SourceId,SourceOperationId,OriginalAccountingEventId,ReversalReason,ReversedBy,ReversedAt,Status) VALUES(33,@amount,N''AccountingEvent'',@OriginalAccountingEventId,@SourceOperationId,@OriginalAccountingEventId,@Reason,@ReversedBy,SYSUTCDATETIME(),N''Posted''); DECLARE @eventId bigint=SCOPE_IDENTITY();
 INSERT dbo.FinancialTransactions(ReferenceNumber,TransactionType,Amount,Description,CreatedAt,AccountingEventId) VALUES(@ReferenceNumber,N''Reversal'',@amount,@Reason,SYSUTCDATETIME(),@eventId);
 INSERT dbo.JournalEntries(ReferenceNumber,Description,EntryDate,CreatedAt,AccountingEventId) VALUES(@ReferenceNumber,@Reason,SYSUTCDATETIME(),SYSUTCDATETIME(),@eventId); DECLARE @journalId int=SCOPE_IDENTITY();
 INSERT dbo.JournalEntryLines(JournalEntryId,LedgerAccountId,DebitAmount,CreditAmount,Description) SELECT @journalId,LedgerAccountId,CreditAmount,DebitAmount,@Reason FROM dbo.JournalEntryLines WHERE JournalEntryId=(SELECT JournalEntryId FROM dbo.JournalEntries WHERE AccountingEventId=@OriginalAccountingEventId);
 DECLARE @originalCashId bigint,@cashAccountId int,@cashDirection tinyint,@recipientType nvarchar(50),@recipientId bigint;
 SELECT @originalCashId=CashMovementId,@cashAccountId=CashAccountId,@cashDirection=CashDirection,@recipientType=RecipientType,@recipientId=RecipientId FROM dbo.CashMovements WITH(UPDLOCK,HOLDLOCK) WHERE AccountingEventId=@OriginalAccountingEventId;
 DECLARE @reversalCashDirection tinyint=CASE WHEN @cashDirection=1 THEN 2 ELSE 1 END;
 IF @originalCashId IS NOT NULL EXEC dbo.usp_PostFoundationCashMovement @AccountingEventId=@eventId,@CashAccountId=@cashAccountId,@CashDirection=@reversalCashDirection,@Amount=@amount,@CurrencyCode=N''YER'',@ReferenceNumber=@ReferenceNumber,@RecipientType=@recipientType,@RecipientId=@recipientId,@SourceType=N''AccountingEvent'',@SourceId=@OriginalAccountingEventId,@SourceOperationId=@SourceOperationId,@CreatedBy=@ReversedBy,@OriginalCashMovementId=@originalCashId;
 UPDATE dbo.AccountingEvents SET Status=N''Reversed'' WHERE AccountingEventId=@OriginalAccountingEventId;
 UPDATE dbo.CashMovements SET Status=N''Reversed'' WHERE CashMovementId=@originalCashId;
 SELECT @eventId AS AccountingEventId,CAST(0 AS bit) AS IsExisting;
END;');
