SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52830, N'Enterprise expense reversal is restricted to the approved development database.', 1;

EXEC(N'
CREATE OR ALTER PROCEDURE dbo.usp_ReverseFoundationAccountingEvent
 @OriginalAccountingEventId bigint,@SourceOperationId uniqueidentifier,@ReferenceNumber nvarchar(200),@Reason nvarchar(500),@ReversedBy nvarchar(100)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @@TRANCOUNT=0 THROW 51942,N''Foundation reversals require a caller-owned transaction.'',1;
 IF @SourceOperationId IS NULL OR @Reason IS NULL OR @ReversedBy IS NULL THROW 51943,N''The reversal is incomplete.'',1;
 DECLARE @amount decimal(18,2),@originalType tinyint,@originalStatus nvarchar(20);
 SELECT @amount=PostingAmount,@originalType=AccountingEventType,@originalStatus=Status
 FROM dbo.AccountingEvents WITH(UPDLOCK,HOLDLOCK)
 WHERE AccountingEventId=@OriginalAccountingEventId;
 IF @amount IS NULL OR (@originalType NOT BETWEEN 20 AND 32 AND @originalType NOT IN(5,7,8,9,11,13,35,36,37,38)) OR @originalStatus<>N''Posted'' THROW 51944,N''The original event cannot be reversed.'',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.AccountingEventDefinitions WHERE AccountingEventType=33 AND IsEnabled=1 AND IsBusinessRuntimeEnabled=0) THROW 51945,N''The reversal definition is disabled.'',1;
 IF EXISTS(SELECT 1 FROM dbo.AccountingEvents WHERE OriginalAccountingEventId=@OriginalAccountingEventId) THROW 51946,N''The original event has already been reversed.'',1;
 DECLARE @existing bigint;
 SELECT @existing=AccountingEventId FROM dbo.AccountingEvents WITH(UPDLOCK,HOLDLOCK)
 WHERE SourceOperationId=@SourceOperationId AND AccountingEventType=33;
 IF @existing IS NOT NULL BEGIN SELECT @existing AS AccountingEventId,CAST(1 AS bit) AS IsExisting; RETURN; END;
 INSERT dbo.AccountingEvents(AccountingEventType,PostingAmount,SourceType,SourceId,SourceOperationId,OriginalAccountingEventId,ReversalReason,ReversedBy,ReversedAt,Status)
 VALUES(33,@amount,N''AccountingEvent'',@OriginalAccountingEventId,@SourceOperationId,@OriginalAccountingEventId,@Reason,@ReversedBy,SYSUTCDATETIME(),N''Posted'');
 DECLARE @eventId bigint=SCOPE_IDENTITY();
 INSERT dbo.FinancialTransactions(ReferenceNumber,TransactionType,Amount,Description,CreatedAt,AccountingEventId)
 VALUES(@ReferenceNumber,N''Reversal'',@amount,@Reason,SYSUTCDATETIME(),@eventId);
 INSERT dbo.JournalEntries(ReferenceNumber,Description,EntryDate,CreatedAt,AccountingEventId)
 VALUES(@ReferenceNumber,@Reason,SYSUTCDATETIME(),SYSUTCDATETIME(),@eventId);
 DECLARE @journalId int=SCOPE_IDENTITY();
 INSERT dbo.JournalEntryLines(JournalEntryId,LedgerAccountId,DebitAmount,CreditAmount,Description)
 SELECT @journalId,LedgerAccountId,CreditAmount,DebitAmount,@Reason
 FROM dbo.JournalEntryLines
 WHERE JournalEntryId=(SELECT JournalEntryId FROM dbo.JournalEntries WHERE AccountingEventId=@OriginalAccountingEventId);
 DECLARE @originalCashId bigint,@cashAccountId int,@cashDirection tinyint,@recipientType nvarchar(50),@recipientId bigint;
 SELECT @originalCashId=CashMovementId,@cashAccountId=CashAccountId,@cashDirection=CashDirection,@recipientType=RecipientType,@recipientId=RecipientId
 FROM dbo.CashMovements WITH(UPDLOCK,HOLDLOCK)
 WHERE AccountingEventId=@OriginalAccountingEventId;
 DECLARE @reversalCashDirection tinyint=CASE WHEN @cashDirection=1 THEN 2 ELSE 1 END;
 IF @originalCashId IS NOT NULL
     EXEC dbo.usp_PostFoundationCashMovement @AccountingEventId=@eventId,@CashAccountId=@cashAccountId,@CashDirection=@reversalCashDirection,@Amount=@amount,@CurrencyCode=N''YER'',@ReferenceNumber=@ReferenceNumber,@RecipientType=@recipientType,@RecipientId=@recipientId,@SourceType=N''AccountingEvent'',@SourceId=@OriginalAccountingEventId,@SourceOperationId=@SourceOperationId,@CreatedBy=@ReversedBy,@OriginalCashMovementId=@originalCashId;
 UPDATE dbo.AccountingEvents SET Status=N''Reversed'' WHERE AccountingEventId=@OriginalAccountingEventId;
 UPDATE dbo.CashMovements SET Status=N''Reversed'' WHERE CashMovementId=@originalCashId;
 SELECT @eventId AS AccountingEventId,CAST(0 AS bit) AS IsExisting;
END;');

IF EXISTS (
    SELECT 1 FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND name = N'CK_AccountingEvents_SourceCardinality'
)
BEGIN
    DECLARE @sourceCardinality nvarchar(max) = (
        SELECT cc.definition FROM sys.check_constraints cc
        WHERE cc.parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
          AND cc.name = N'CK_AccountingEvents_SourceCardinality'
    );
    ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_SourceCardinality;
    DECLARE @sourceCardinalityInner nvarchar(max) = SUBSTRING(@sourceCardinality, 2, LEN(@sourceCardinality) - 2);
    DECLARE @sourceCardinalitySql nvarchar(max) =
        N'ALTER TABLE dbo.AccountingEvents ADD CONSTRAINT CK_AccountingEvents_SourceCardinality CHECK (((' +
        @sourceCardinalityInner + N') OR [AccountingEventType]=(36) OR [AccountingEventType]=(37) OR [AccountingEventType]=(38)))';
    EXEC sys.sp_executesql @sourceCardinalitySql;
END;
