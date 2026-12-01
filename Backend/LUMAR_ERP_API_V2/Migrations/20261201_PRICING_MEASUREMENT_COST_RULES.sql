SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

ALTER TABLE dbo.PricingMeasurementProfiles
    ADD CONSTRAINT UQ_PricingMeasurementProfiles_Product_Profile
    UNIQUE (ProductTypeId, MeasurementProfileId);

ALTER TABLE dbo.PricingMeasurementFields
    ADD CONSTRAINT UQ_PricingMeasurementFields_Profile_Field
    UNIQUE (MeasurementProfileId, MeasurementFieldId);

CREATE TABLE dbo.PricingMeasurementCostGroupVersions
(
    GroupVersionId bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
    ProductTypeId int NOT NULL,
    MeasurementProfileId int NOT NULL,
    MeasurementFieldId int NOT NULL,
    GroupNumber tinyint NOT NULL,
    Version int NOT NULL,
    PublishedAt datetime2(7) NOT NULL,
    RetiredAt datetime2(7) NULL,
    PublishedBy nvarchar(128) NOT NULL,
    ChangeReason nvarchar(400) NOT NULL,
    CONSTRAINT FK_MeasurementCostVersion_Profile FOREIGN KEY (ProductTypeId, MeasurementProfileId)
        REFERENCES dbo.PricingMeasurementProfiles(ProductTypeId, MeasurementProfileId),
    CONSTRAINT FK_MeasurementCostVersion_Field FOREIGN KEY (MeasurementProfileId, MeasurementFieldId)
        REFERENCES dbo.PricingMeasurementFields(MeasurementProfileId, MeasurementFieldId),
    CONSTRAINT UQ_MeasurementCostVersion_Number UNIQUE (ProductTypeId, GroupNumber, Version),
    CONSTRAINT UQ_MeasurementCostVersion_Group UNIQUE (GroupVersionId, GroupNumber),
    CONSTRAINT CK_MeasurementCostVersion_Group CHECK (GroupNumber IN (1, 2) AND Version > 0),
    CONSTRAINT CK_MeasurementCostVersion_Dates CHECK (RetiredAt IS NULL OR PublishedAt <= RetiredAt)
);

CREATE UNIQUE INDEX UX_MeasurementCostVersion_Open
    ON dbo.PricingMeasurementCostGroupVersions(ProductTypeId, GroupNumber)
    WHERE RetiredAt IS NULL;

CREATE TABLE dbo.PricingMeasurementCostBands
(
    BandId bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
    GroupVersionId bigint NOT NULL,
    GroupNumber tinyint NOT NULL,
    Minimum decimal(18,4) NOT NULL,
    Maximum decimal(18,4) NOT NULL,
    ConsumablesCost decimal(18,4) NULL,
    IroningAndPackagingCost decimal(18,4) NULL,
    FixedOperatingCost decimal(18,4) NULL,
    CONSTRAINT FK_MeasurementCostBand_Group FOREIGN KEY (GroupVersionId, GroupNumber)
        REFERENCES dbo.PricingMeasurementCostGroupVersions(GroupVersionId, GroupNumber),
    CONSTRAINT UQ_MeasurementCostBand_Start UNIQUE (GroupVersionId, Minimum),
    CONSTRAINT CK_MeasurementCostBand_Range CHECK (Minimum >= 0 AND Minimum < Maximum),
    CONSTRAINT CK_MeasurementCostBand_Costs CHECK
    (
        (GroupNumber = 1 AND ConsumablesCost IS NOT NULL AND ConsumablesCost > 0
            AND IroningAndPackagingCost IS NULL AND FixedOperatingCost IS NULL)
        OR
        (GroupNumber = 2 AND ConsumablesCost IS NULL
            AND IroningAndPackagingCost IS NOT NULL AND IroningAndPackagingCost > 0
            AND FixedOperatingCost IS NOT NULL AND FixedOperatingCost > 0)
    )
);

COMMIT TRANSACTION;