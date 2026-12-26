USE LoanRisk;
GO
CREATE TABLE loans_raw (
    AsOfDate NVARCHAR(200),
    Program NVARCHAR(200),
    LocationID NVARCHAR(200),
    BorrName NVARCHAR(200),
    BorrStreet NVARCHAR(200),
    BorrCity NVARCHAR(200),
    BorrState NVARCHAR(200),
    BorrZip NVARCHAR(200),
    BankName NVARCHAR(200),
    BankFDICNumber NVARCHAR(200),
    BankNCUANumber NVARCHAR(200),
    BankStreet NVARCHAR(200),
    BankCity NVARCHAR(200),
    BankState NVARCHAR(200),
    BankZip NVARCHAR(200),
    GrossApproval NVARCHAR(200),
    SBAGuaranteedApproval NVARCHAR(200),
    ApprovalDate NVARCHAR(200),
    ApprovalFY NVARCHAR(200),
    FirstDisbursementDate NVARCHAR(200),
    ProcessingMethod NVARCHAR(200),
    InitialInterestRate NVARCHAR(200),
    FixedorVariableInterestInd NVARCHAR(200),
    TermInMonths NVARCHAR(200),
    NaicsCode NVARCHAR(200),
    NaicsDescription NVARCHAR(200),
    FranchiseCode NVARCHAR(200),
    FranchiseName NVARCHAR(200),
    ProjectCounty NVARCHAR(200),
    ProjectState NVARCHAR(200),
    SBADistrictOffice NVARCHAR(200),
    CongressionalDistrict NVARCHAR(200),
    BusinessType NVARCHAR(200),
    BusinessAge NVARCHAR(200),
    LoanStatus NVARCHAR(200),
    PaidInFullDate NVARCHAR(200),
    ChargeOffDate NVARCHAR(200),
    GrossChargeOffAmount NVARCHAR(200),
    RevolverStatus NVARCHAR(200),
    JobsSupported NVARCHAR(200),
    CollateralInd NVARCHAR(200),
    SoldSecMrktInd NVARCHAR(200)
);

SELECT COUNT(*) AS column_count
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'loans_raw';

BULK INSERT loans_raw
FROM 'C:\Users\user\Desktop\loan risk\data\FOIA_7a_FY2010_FY2019_asof_260930.csv'
WITH (
    FORMAT = 'CSV',
    FIRSTROW = 2,
    FIELDQUOTE = '"',
    ROWTERMINATOR = '0x0a',
    CODEPAGE = '65001',
    TABLOCK
);

SELECT COUNT(*) AS row_count
FROM loans_raw;

USE LoanRisk;
GO

SELECT LoanStatus, COUNT(*) AS loans
FROM loans_raw
GROUP BY LoanStatus
ORDER BY loans DESC;

SELECT 
   COUNT(*) AS finished_loans,
   SUM(CASE WHEN LoanStatus='CHGOFF' THEN 1 ELSE 0 END) AS failed_loans,
   100.0* SUM(CASE WHEN LoanStatus='CHGOFF' THEN 1 ELSE 0 END)/COUNT(*) AS failed_percent
FROM loans_raw
WHERE LoanStatus IN ('P I F','CHGOFF');

SELECT
    SUM(CAST(GrossChargeOffAmount AS DECIMAL(18,2))) AS total_lost,
    AVG(CAST(GrossChargeOffAmount AS DECIMAL(18,2))) AS average_lost
FROM loans_raw
WHERE LoanStatus = 'CHGOFF';

SELECT
    AVG(CAST(GrossApproval AS DECIMAL(18,2))) AS average_loan,
    AVG(CAST(InitialInterestRate AS DECIMAL(6,2))) AS average_rate,
    AVG(DATEDIFF(DAY, CAST(FirstDisbursementDate AS DATE), CAST(PaidInFullDate AS DATE)) / 365.25) AS average_years
FROM loans_raw
WHERE LoanStatus = 'P I F';

SELECT COUNT(*) AS unique_rows
FROM (
   SELECT DISTINCT *
   FROM loans_raw
) AS d;

USE LoanRisk;
GO

WITH unique_loans AS (
    SELECT DISTINCT *
    FROM loans_raw
    WHERE LoanStatus IN ('P I F', 'CHGOFF')
)
SELECT
    IDENTITY(INT, 1, 1) AS loan_id,
    LocationID AS bank_id,
    BankName AS bank_name,
    BorrState AS borrower_state,
    NaicsCode AS industry_code,
    NaicsDescription AS industry_name,
    BusinessType AS business_type,
    BusinessAge AS business_age,
    CAST(GrossApproval AS DECIMAL(18,2)) AS loan_amount,
    CAST(SBAGuaranteedApproval AS DECIMAL(18,2)) AS guaranteed_amount,
    CAST(InitialInterestRate AS DECIMAL(6,2)) AS interest_rate,
    CAST(CAST(TermInMonths AS DECIMAL(6,1)) AS INT) AS term_months,
    CAST(CAST(JobsSupported AS DECIMAL(8,1)) AS INT) AS jobs_supported,
    CAST(ApprovalDate AS DATE) AS approval_date,
    RevolverStatus AS is_revolving,
    CollateralInd AS has_collateral,
    CAST(GrossChargeOffAmount AS DECIMAL(18,2)) AS amount_lost,
    CASE WHEN LoanStatus = 'CHGOFF' THEN 1 ELSE 0 END AS failed
INTO loans_clean
FROM unique_loans;
USE LoanRisk;
GO

SELECT DISTINCT bank_id, bank_name
INTO banks
FROM loans_clean;

SELECT COUNT(*) AS banks, COUNT(DISTINCT bank_id) AS unique_ids
FROM banks;

SELECT TOP 10
    b.bank_name,
    COUNT(*) AS loans,
    SUM(l.failed) AS failed_loans,
    CAST(100.0 * SUM(l.failed) / COUNT(*) AS DECIMAL(5,1)) AS failed_percent
FROM loans_clean AS l
INNER JOIN banks AS b
    ON l.bank_id = b.bank_id
GROUP BY b.bank_id, b.bank_name
ORDER BY failed_loans DESC;

CREATE TABLE sectors (
    sector_code CHAR(2) PRIMARY KEY,
    sector_name NVARCHAR(50)
);

INSERT INTO sectors VALUES
('11','Farming'), ('21','Mining, oil and gas'), ('22','Utilities'),
('23','Construction'), ('31','Manufacturing'), ('32','Manufacturing'),
('33','Manufacturing'), ('42','Wholesale'), ('44','Retail'),
('45','Retail'), ('48','Transport and storage'), ('49','Transport and storage'),
('51','Media and information'), ('52','Finance and insurance'), ('53','Real estate and rental'),
('54','Professional services'), ('55','Company management'), ('56','Admin and support'),
('61','Education'), ('62','Health care'), ('71','Arts and recreation'),
('72','Hotels and restaurants'), ('81','Other services'), ('92','Public administration');

SELECT
    s.sector_name,
    COUNT(*) AS loans,
    CAST(100.0 * SUM(l.failed) / COUNT(*) AS DECIMAL(5,1)) AS failed_percent
FROM loans_clean AS l
INNER JOIN sectors AS s
    ON LEFT(l.industry_code, 2) = s.sector_code
GROUP BY s.sector_name
HAVING COUNT(*) >= 1000
ORDER BY failed_percent DESC;

USE LoanRisk;
SELECT
   business_age,
   COUNT(*) AS loans,
   CAST(100.0 * SUM(failed)/COUNT(*) AS DECIMAL(5,1)) AS failed_percent,
   CAST(SUM(amount_lost)/1000000 AS DECIMAL(10,1)) AS millions_lost
FROM loans_clean
GROUP BY business_age
HAVING COUNT(*) >=1000
ORDER BY failed_percent DESC;
