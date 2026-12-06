SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52615, N'Cash capital funding entry-date support is restricted to the approved development database.', 1;

EXEC(N'
CREATE OR ALTER PROCEDURE dbo.usp_PostFoundationAccountingEvent
 @AccountingEventType tinyint,@PostingAmount decimal(18,2),@SourceType nvarchar(50),@SourceId bigint,@SourceOperationId uniqueidentifier,
 @ReferenceNumber nvarchar(200),@Description nvarchar(1000),@CreatedBy nvarchar(100),@CurrencyCode char(3)=N''YER'',@CashAccountId int=NULL,@RecipientType nvarchar(50)=NULL,@RecipientId bigint=NULL,@EntryDate date=NULL
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @@TRANCOUNT=0 THROW 51930,N''Foundation accounting events require a caller-owned transaction.'',1;
 DECLARE @debitRole nvarchar(50),@creditRole nvarchar(50),@cashDirection tinyint,@requiresCash bit,@definitionSource nvarchar(50),@debitId int,@creditId int;
 SELECT @debitRole=DebitAccountRole,@creditRole=CreditAccountRole,@cashDirection=CashDirection,@requiresCash=RequiresCashMovement,@definitionSource=SourceType
 FROM dbo.AccountingEventDefinitions WITH(UPDLOCK,HOLDLOCK)
 WHERE AccountingEventType=@AccountingEventType AND IsEnabled=1 AND IsBusinessRuntimeEnabled=0;
 IF @definitionSource IS NULL OR @definitionSource<>@SourceType OR @PostingAmount<=0 OR @SourceOperationId IS NULL
     THROW 51931,N''The event definition is disabled or invalid.'',1;
 SELECT @debitId=LedgerAccountId FROM dbo.AccountRoleMappings WHERE AccountRole=@debitRole AND IsEnabled=1;
 SELECT @creditId=LedgerAccountId FROM dbo.AccountRoleMappings WHERE AccountRole=@creditRole AND IsEnabled=1;
 IF @debitId IS NULL OR @creditId IS NULL THROW 51932,N''Posting is disabled until account mappings are approved.'',1;
 DECLARE @existing bigint;
 SELECT @existing=AccountingEventId FROM dbo.AccountingEvents WITH(UPDLOCK,HOLDLOCK)
 WHERE SourceOperationId=@SourceOperationId AND AccountingEventType=@AccountingEventType;
 IF @existing IS NOT NULL BEGIN
  IF EXISTS(SELECT 1 FROM dbo.AccountingEvents WHERE AccountingEventId=@existing AND (PostingAmount<>@PostingAmount OR SourceId<>@SourceId OR SourceType<>@SourceType)) THROW 51933,N''IDEMPOTENCY CONFLICT'',1;
  IF NOT EXISTS(SELECT 1 FROM dbo.FinancialTransactions WHERE AccountingEventId=@existing)
     OR NOT EXISTS(SELECT 1 FROM dbo.JournalEntries WHERE AccountingEventId=@existing)
     OR (@requiresCash=1 AND NOT EXISTS(SELECT 1 FROM dbo.CashMovements WHERE AccountingEventId=@existing)) THROW 51934,N''The existing event is incomplete.'',1;
  SELECT @existing AS AccountingEventId,CAST(1 AS bit) AS IsExisting; RETURN;
 END;
 DECLARE @journalEntryDate datetime2(7)=COALESCE(CAST(@EntryDate AS datetime2(7)),SYSUTCDATETIME());
 INSERT dbo.AccountingEvents(AccountingEventType,PostingAmount,SourceType,SourceId,SourceOperationId,Status)
 VALUES(@AccountingEventType,@PostingAmount,@SourceType,@SourceId,@SourceOperationId,N''Posted'');
 DECLARE @eventId bigint=SCOPE_IDENTITY();
 INSERT dbo.FinancialTransactions(ReferenceNumber,TransactionType,Amount,Description,CreatedAt,AccountingEventId)
 VALUES(@ReferenceNumber,(SELECT EventName FROM dbo.AccountingEventDefinitions WHERE AccountingEventType=@AccountingEventType),@PostingAmount,@Description,SYSUTCDATETIME(),@eventId);
 INSERT dbo.JournalEntries(ReferenceNumber,Description,EntryDate,CreatedAt,AccountingEventId)
 VALUES(@ReferenceNumber,@Description,@journalEntryDate,SYSUTCDATETIME(),@eventId);
 DECLARE @journalId int=SCOPE_IDENTITY();
 INSERT dbo.JournalEntryLines(JournalEntryId,LedgerAccountId,DebitAmount,CreditAmount,Description)
 VALUES(@journalId,@debitId,@PostingAmount,0,@Description),(@journalId,@creditId,0,@PostingAmount,@Description);
 IF @requiresCash=1 EXEC dbo.usp_PostFoundationCashMovement @eventId,@CashAccountId,@cashDirection,@PostingAmount,@CurrencyCode,@ReferenceNumber,@RecipientType,@RecipientId,@SourceType,@SourceId,@SourceOperationId,@CreatedBy,NULL;
 SELECT @eventId AS AccountingEventId,CAST(0 AS bit) AS IsExisting;
END;');
