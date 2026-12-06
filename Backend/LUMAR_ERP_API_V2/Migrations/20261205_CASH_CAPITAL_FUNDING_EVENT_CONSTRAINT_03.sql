SET XACT_ABORT ON;
SET NOCOUNT ON;

IF DB_NAME() NOT IN (N'LUMAR_ERP_ES_VALIDATION_R3')
    THROW 52616, N'Cash capital funding event constraints are restricted to the approved development database.', 1;

IF EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND name = N'CK_AccountingEvents_Type'
)
    ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_Type;

ALTER TABLE dbo.AccountingEvents
ADD CONSTRAINT CK_AccountingEvents_Type
CHECK (
    ([AccountingEventType] >= 1 AND [AccountingEventType] <= 15)
    OR ([AccountingEventType] >= 20 AND [AccountingEventType] <= 36)
);
GO

DECLARE @sourceCardinality nvarchar(max) = (
    SELECT cc.definition
    FROM sys.check_constraints cc
    WHERE cc.parent_object_id = OBJECT_ID(N'dbo.AccountingEvents')
      AND cc.name = N'CK_AccountingEvents_SourceCardinality'
);

IF @sourceCardinality IS NULL
    THROW 52617, N'The existing accounting event source-cardinality contract is missing.', 1;

ALTER TABLE dbo.AccountingEvents DROP CONSTRAINT CK_AccountingEvents_SourceCardinality;

DECLARE @sourceCardinalityInner nvarchar(max) = SUBSTRING(@sourceCardinality, 2, LEN(@sourceCardinality) - 2);
DECLARE @sourceCardinalitySql nvarchar(max) =
    N'ALTER TABLE dbo.AccountingEvents ADD CONSTRAINT CK_AccountingEvents_SourceCardinality CHECK (((' +
    @sourceCardinalityInner + N') OR [AccountingEventType]=(36)))';

EXEC sys.sp_executesql @sourceCardinalitySql;
