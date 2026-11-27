-- Meridian Crest Bank / Project Ekatra
-- Stage 1: load the 18 supplied CSVs into the Stage 0 raw tables.
-- Source folder: D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/
-- Workbench connection option OPT_LOCAL_INFILE=1 is also required.
-- This script truncates the raw tables first, so it can be rerun before cleaning.

USE meridian_crest_bank;
SET GLOBAL local_infile = 1;
SET FOREIGN_KEY_CHECKS = 0;

TRUNCATE TABLE load_manifest;
TRUNCATE TABLE dw_snapshot_oct2026;
TRUNCATE TABLE cbs_extract_oct2026;
TRUNCATE TABLE risk_npa_oct2026;
TRUNCATE TABLE finance_npa_oct2026;
TRUNCATE TABLE nach_mandates;
TRUNCATE TABLE repayments;
TRUNCATE TABLE emi_schedule;
TRUNCATE TABLE collateral;
TRUNCATE TABLE disbursements;
TRUNCATE TABLE loan_accounts;
TRUNCATE TABLE legacy_id_map;
TRUNCATE TABLE customer_contacts;
TRUNCATE TABLE customers;
TRUNCATE TABLE officers;
TRUNCATE TABLE branches;
TRUNCATE TABLE products;
TRUNCATE TABLE regions;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/regions.csv'
INTO TABLE regions CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/products.csv'
INTO TABLE products CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/branches.csv'
INTO TABLE branches CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@ifsc, @branch_code, @source_system, @branch_name, @city, @district, @region_id, @branch_status, @opened_on, @closed_on, @merged_into_ifsc)
SET ifsc=@ifsc, branch_code=@branch_code, source_system=@source_system,
    branch_name=@branch_name, city=@city, district=@district, region_id=@region_id,
    branch_status=@branch_status, opened_on=@opened_on,
    closed_on=NULLIF(@closed_on,''), merged_into_ifsc=NULLIF(@merged_into_ifsc,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/officers.csv'
INTO TABLE officers CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/customers.csv'
INTO TABLE customers CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/customer_contacts.csv'
INTO TABLE customer_contacts CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@contact_id, @customer_id, @contact_type, @contact_value, @is_primary, @updated_on)
SET contact_id=@contact_id, customer_id=@customer_id, contact_type=@contact_type,
    contact_value=NULLIF(@contact_value,''), is_primary=@is_primary,
    updated_on=NULLIF(@updated_on,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/legacy_id_map.csv'
INTO TABLE legacy_id_map CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/loan_accounts.csv'
INTO TABLE loan_accounts CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@record_id, @loan_id, @source_system, @load_batch, @load_timestamp, @customer_id, @branch_code, @product, @sourcing_channel, @sanctioning_officer_id, @sanction_date, @sanction_amount, @interest_rate, @tenure, @emi_amount, @first_emi_date, @outstanding_principal, @cbs_asset_class)
SET record_id=@record_id, loan_id=NULLIF(@loan_id,''), source_system=NULLIF(@source_system,''),
    load_batch=NULLIF(@load_batch,''), load_timestamp=NULLIF(@load_timestamp,''),
    customer_id=NULLIF(@customer_id,''), branch_code=NULLIF(@branch_code,''),
    product=NULLIF(@product,''), sourcing_channel=NULLIF(@sourcing_channel,''),
    sanctioning_officer_id=NULLIF(@sanctioning_officer_id,''), sanction_date=NULLIF(@sanction_date,''),
    sanction_amount=NULLIF(@sanction_amount,''), interest_rate=NULLIF(@interest_rate,''),
    tenure=NULLIF(@tenure,''), emi_amount=NULLIF(@emi_amount,''),
    first_emi_date=NULLIF(@first_emi_date,''), outstanding_principal=NULLIF(@outstanding_principal,''),
    cbs_asset_class=NULLIF(@cbs_asset_class,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/disbursements.csv'
INTO TABLE disbursements CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@disbursement_id, @loan_id, @tranche_no, @disbursement_date, @amount, @payment_mode)
SET disbursement_id=@disbursement_id, loan_id=@loan_id, tranche_no=@tranche_no,
    disbursement_date=NULLIF(@disbursement_date,''), amount=NULLIF(@amount,''),
    payment_mode=NULLIF(@payment_mode,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/collateral.csv'
INTO TABLE collateral CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@collateral_id, @loan_id, @collateral_type, @description, @gold_weight_grams, @valuation_amount, @valuation_date)
SET collateral_id=@collateral_id, loan_id=@loan_id, collateral_type=NULLIF(@collateral_type,''),
    description=NULLIF(@description,''), gold_weight_grams=NULLIF(@gold_weight_grams,''),
    valuation_amount=NULLIF(@valuation_amount,''), valuation_date=NULLIF(@valuation_date,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/emi_schedule.csv'
INTO TABLE emi_schedule CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/repayments.csv'
INTO TABLE repayments CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@payment_id, @loan_id, @payment_date, @amount, @payment_mode, @payment_status, @reversal_of)
SET payment_id=@payment_id, loan_id=@loan_id, payment_date=@payment_date,
    amount=@amount, payment_mode=@payment_mode, payment_status=@payment_status,
    reversal_of=NULLIF(@reversal_of,'');

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/nach_mandates.csv'
INTO TABLE nach_mandates CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@mandate_id, @loan_id, @debit_bank, @account_last4, @max_amount, @start_date, @end_date, @mandate_status)
SET mandate_id=@mandate_id, loan_id=@loan_id, debit_bank=@debit_bank, account_last4=@account_last4,
    max_amount=@max_amount, start_date=@start_date, end_date=NULLIF(@end_date,''), mandate_status=@mandate_status;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/finance_npa_oct2026.csv'
INTO TABLE finance_npa_oct2026 CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/risk_npa_oct2026.csv'
INTO TABLE risk_npa_oct2026 CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/cbs_extract_oct2026.csv'
INTO TABLE cbs_extract_oct2026 CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/dw_snapshot_oct2026.csv'
INTO TABLE dw_snapshot_oct2026 CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'D:/Ganesh/Hackathon/Hackathon/2. Stage 0/Meridian_Crest_Bank_Data_Pack/load_manifest.csv'
INTO TABLE load_manifest CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@file_name, @source_system, @extract_date, @expected_rows, @control_column, @control_total, @delivered_on)
SET file_name=@file_name, source_system=@source_system, extract_date=@extract_date,
    expected_rows=@expected_rows, control_column=NULLIF(@control_column,''),
    control_total=NULLIF(@control_total,''), delivered_on=@delivered_on;

SET FOREIGN_KEY_CHECKS = 1;

-- Row-count reconciliation against the delivery manifest is the first Stage 1 check.
SELECT m.file_name,
       m.expected_rows,
       CASE m.file_name
         WHEN 'regions.csv' THEN (SELECT COUNT(*) FROM regions)
         WHEN 'branches.csv' THEN (SELECT COUNT(*) FROM branches)
         WHEN 'products.csv' THEN (SELECT COUNT(*) FROM products)
         WHEN 'officers.csv' THEN (SELECT COUNT(*) FROM officers)
         WHEN 'customers.csv' THEN (SELECT COUNT(*) FROM customers)
         WHEN 'customer_contacts.csv' THEN (SELECT COUNT(*) FROM customer_contacts)
         WHEN 'legacy_id_map.csv' THEN (SELECT COUNT(*) FROM legacy_id_map)
         WHEN 'loan_accounts.csv' THEN (SELECT COUNT(*) FROM loan_accounts)
         WHEN 'disbursements.csv' THEN (SELECT COUNT(*) FROM disbursements)
         WHEN 'collateral.csv' THEN (SELECT COUNT(*) FROM collateral)
         WHEN 'emi_schedule.csv' THEN (SELECT COUNT(*) FROM emi_schedule)
         WHEN 'repayments.csv' THEN (SELECT COUNT(*) FROM repayments)
         WHEN 'nach_mandates.csv' THEN (SELECT COUNT(*) FROM nach_mandates)
         WHEN 'finance_npa_oct2026.csv' THEN (SELECT COUNT(*) FROM finance_npa_oct2026)
         WHEN 'risk_npa_oct2026.csv' THEN (SELECT COUNT(*) FROM risk_npa_oct2026)
         WHEN 'cbs_extract_oct2026.csv' THEN (SELECT COUNT(*) FROM cbs_extract_oct2026)
         WHEN 'dw_snapshot_oct2026.csv' THEN (SELECT COUNT(*) FROM dw_snapshot_oct2026)
         WHEN 'load_manifest.csv' THEN (SELECT COUNT(*) FROM load_manifest)
       END AS loaded_rows,
       CASE
         WHEN m.expected_rows = CASE m.file_name
           WHEN 'regions.csv' THEN (SELECT COUNT(*) FROM regions)
           WHEN 'branches.csv' THEN (SELECT COUNT(*) FROM branches)
           WHEN 'products.csv' THEN (SELECT COUNT(*) FROM products)
           WHEN 'officers.csv' THEN (SELECT COUNT(*) FROM officers)
           WHEN 'customers.csv' THEN (SELECT COUNT(*) FROM customers)
           WHEN 'customer_contacts.csv' THEN (SELECT COUNT(*) FROM customer_contacts)
           WHEN 'legacy_id_map.csv' THEN (SELECT COUNT(*) FROM legacy_id_map)
           WHEN 'loan_accounts.csv' THEN (SELECT COUNT(*) FROM loan_accounts)
           WHEN 'disbursements.csv' THEN (SELECT COUNT(*) FROM disbursements)
           WHEN 'collateral.csv' THEN (SELECT COUNT(*) FROM collateral)
           WHEN 'emi_schedule.csv' THEN (SELECT COUNT(*) FROM emi_schedule)
           WHEN 'repayments.csv' THEN (SELECT COUNT(*) FROM repayments)
           WHEN 'nach_mandates.csv' THEN (SELECT COUNT(*) FROM nach_mandates)
           WHEN 'finance_npa_oct2026.csv' THEN (SELECT COUNT(*) FROM finance_npa_oct2026)
           WHEN 'risk_npa_oct2026.csv' THEN (SELECT COUNT(*) FROM risk_npa_oct2026)
           WHEN 'cbs_extract_oct2026.csv' THEN (SELECT COUNT(*) FROM cbs_extract_oct2026)
           WHEN 'dw_snapshot_oct2026.csv' THEN (SELECT COUNT(*) FROM dw_snapshot_oct2026)
           WHEN 'load_manifest.csv' THEN (SELECT COUNT(*) FROM load_manifest)
         END THEN 'MATCH' ELSE 'CHECK' END AS reconciliation
FROM load_manifest AS m
ORDER BY m.file_name;
