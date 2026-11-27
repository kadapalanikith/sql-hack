-- Meridian Crest Bank / Project Ekatra
-- Combined Stage 0 and Stage 1 delivery script.
-- Run in MySQL Workbench with OPT_LOCAL_INFILE=1 configured for the connection.
-- Source CSV path is set to the extracted folder under D:/Ganesh/Hackathon/Hackathon.
-- This script recreates raw tables, reloads all CSVs, then rebuilds clean tables and checks.
-- Final result sets include file reconciliation, validation summaries and the full DQ log.



-- ============================================================
-- STAGE 0 - DATABASE STRUCTURE
-- ============================================================

-- Meridian Crest Bank / Project Ekatra
-- Stage 0: create the raw database structure from the supplied data dictionary.
-- Run this in MySQL Workbench as one script. It creates the database if needed
-- and safely recreates the 18 tables so the script can be rerun from the start.

CREATE DATABASE IF NOT EXISTS meridian_crest_bank
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE meridian_crest_bank;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS load_manifest;
DROP TABLE IF EXISTS dw_snapshot_oct2026;
DROP TABLE IF EXISTS cbs_extract_oct2026;
DROP TABLE IF EXISTS risk_npa_oct2026;
DROP TABLE IF EXISTS finance_npa_oct2026;
DROP TABLE IF EXISTS nach_mandates;
DROP TABLE IF EXISTS repayments;
DROP TABLE IF EXISTS emi_schedule;
DROP TABLE IF EXISTS collateral;
DROP TABLE IF EXISTS disbursements;
DROP TABLE IF EXISTS loan_accounts;
DROP TABLE IF EXISTS legacy_id_map;
DROP TABLE IF EXISTS customer_contacts;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS officers;
DROP TABLE IF EXISTS branches;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS regions;
SET FOREIGN_KEY_CHECKS = 1;

CREATE TABLE regions (
  region_id VARCHAR(4) NOT NULL,
  region_name VARCHAR(40) NOT NULL,
  region_hq_city VARCHAR(40) NOT NULL,
  PRIMARY KEY (region_id)
) ENGINE=InnoDB;

CREATE TABLE branches (
  ifsc CHAR(11) NOT NULL,
  branch_code VARCHAR(6) NOT NULL,
  source_system VARCHAR(5) NOT NULL,
  branch_name VARCHAR(60) NOT NULL,
  city VARCHAR(40) NOT NULL,
  district VARCHAR(40) NOT NULL,
  region_id VARCHAR(4) NOT NULL,
  branch_status VARCHAR(10) NOT NULL,
  opened_on DATE NOT NULL,
  closed_on DATE NULL,
  merged_into_ifsc CHAR(11) NULL,
  PRIMARY KEY (ifsc),
  CONSTRAINT fk_branches_region FOREIGN KEY (region_id) REFERENCES regions(region_id),
  CONSTRAINT fk_branches_merged_into FOREIGN KEY (merged_into_ifsc) REFERENCES branches(ifsc)
) ENGINE=InnoDB;

CREATE TABLE products (
  product_code VARCHAR(6) NOT NULL,
  product_name VARCHAR(40) NOT NULL,
  secured_flag CHAR(1) NOT NULL,
  max_tenure_months SMALLINT NOT NULL,
  min_rate DECIMAL(5,2) NOT NULL,
  max_rate DECIMAL(5,2) NOT NULL,
  PRIMARY KEY (product_code)
) ENGINE=InnoDB;

CREATE TABLE officers (
  officer_id VARCHAR(10) NOT NULL,
  officer_name VARCHAR(60) NOT NULL,
  grade VARCHAR(10) NOT NULL,
  home_ifsc CHAR(11) NOT NULL,
  joined_on DATE NOT NULL,
  officer_status VARCHAR(10) NOT NULL,
  PRIMARY KEY (officer_id),
  CONSTRAINT fk_officers_branch FOREIGN KEY (home_ifsc) REFERENCES branches(ifsc)
) ENGINE=InnoDB;

CREATE TABLE customers (
  customer_id VARCHAR(15) NOT NULL,
  source_system VARCHAR(5) NULL,
  customer_name VARCHAR(80) NULL,
  pan VARCHAR(12) NULL,
  date_of_birth VARCHAR(20) NULL,
  gender VARCHAR(10) NULL,
  occupation VARCHAR(30) NULL,
  kyc_status VARCHAR(12) NULL,
  created_on VARCHAR(20) NULL,
  PRIMARY KEY (customer_id)
) ENGINE=InnoDB;

CREATE TABLE customer_contacts (
  contact_id INT NOT NULL,
  customer_id VARCHAR(15) NOT NULL,
  contact_type VARCHAR(10) NOT NULL,
  contact_value VARCHAR(150) NULL,
  is_primary CHAR(1) NOT NULL,
  updated_on DATE NULL,
  PRIMARY KEY (contact_id),
  CONSTRAINT fk_customer_contacts_customer FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
) ENGINE=InnoDB;

CREATE TABLE legacy_id_map (
  pavanpur_customer_id VARCHAR(15) NOT NULL,
  meridian_customer_id VARCHAR(15) NOT NULL,
  match_basis VARCHAR(20) NOT NULL,
  mapped_on DATE NOT NULL,
  PRIMARY KEY (pavanpur_customer_id)
) ENGINE=InnoDB;

CREATE TABLE loan_accounts (
  record_id INT NOT NULL,
  loan_id VARCHAR(20) NULL,
  source_system VARCHAR(5) NULL,
  load_batch VARCHAR(12) NULL,
  load_timestamp DATETIME NULL,
  customer_id VARCHAR(15) NULL,
  branch_code VARCHAR(6) NULL,
  product VARCHAR(30) NULL,
  sourcing_channel VARCHAR(15) NULL,
  sanctioning_officer_id VARCHAR(10) NULL,
  sanction_date VARCHAR(20) NULL,
  sanction_amount VARCHAR(20) NULL,
  interest_rate VARCHAR(10) NULL,
  tenure VARCHAR(10) NULL,
  emi_amount VARCHAR(20) NULL,
  first_emi_date VARCHAR(20) NULL,
  outstanding_principal VARCHAR(20) NULL,
  cbs_asset_class VARCHAR(10) NULL,
  PRIMARY KEY (record_id)
) ENGINE=InnoDB;

CREATE TABLE disbursements (
  disbursement_id VARCHAR(16) NOT NULL,
  loan_id VARCHAR(20) NOT NULL,
  tranche_no SMALLINT NOT NULL,
  disbursement_date VARCHAR(20) NULL,
  amount VARCHAR(20) NULL,
  payment_mode VARCHAR(10) NULL,
  PRIMARY KEY (disbursement_id)
) ENGINE=InnoDB;

CREATE TABLE collateral (
  collateral_id VARCHAR(16) NOT NULL,
  loan_id VARCHAR(20) NOT NULL,
  collateral_type VARCHAR(20) NULL,
  description VARCHAR(100) NULL,
  gold_weight_grams DECIMAL(8,2) NULL,
  valuation_amount VARCHAR(20) NULL,
  valuation_date VARCHAR(20) NULL,
  PRIMARY KEY (collateral_id)
) ENGINE=InnoDB;

CREATE TABLE emi_schedule (
  loan_id VARCHAR(20) NOT NULL,
  instalment_no SMALLINT NOT NULL,
  due_date DATE NOT NULL,
  emi_due DECIMAL(12,2) NOT NULL,
  principal_component DECIMAL(12,2) NOT NULL,
  interest_component DECIMAL(12,2) NOT NULL,
  PRIMARY KEY (loan_id, instalment_no)
) ENGINE=InnoDB;

CREATE TABLE repayments (
  payment_id VARCHAR(16) NOT NULL,
  loan_id VARCHAR(20) NOT NULL,
  payment_date DATE NOT NULL,
  amount DECIMAL(12,2) NOT NULL,
  payment_mode VARCHAR(10) NOT NULL,
  payment_status VARCHAR(10) NOT NULL,
  reversal_of VARCHAR(16) NULL,
  PRIMARY KEY (payment_id)
) ENGINE=InnoDB;

CREATE TABLE nach_mandates (
  mandate_id VARCHAR(16) NOT NULL,
  loan_id VARCHAR(20) NOT NULL,
  debit_bank VARCHAR(40) NOT NULL,
  account_last4 CHAR(4) NOT NULL,
  max_amount DECIMAL(12,2) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NULL,
  mandate_status VARCHAR(10) NOT NULL,
  PRIMARY KEY (mandate_id)
) ENGINE=InnoDB;

CREATE TABLE finance_npa_oct2026 (
  loan_id VARCHAR(20) NOT NULL,
  customer_id VARCHAR(15) NOT NULL,
  branch_code VARCHAR(6) NOT NULL,
  outstanding_principal DECIMAL(14,2) NOT NULL,
  asset_class VARCHAR(10) NOT NULL,
  report_date DATE NOT NULL,
  PRIMARY KEY (loan_id)
) ENGINE=InnoDB;

CREATE TABLE risk_npa_oct2026 (
  loan_id VARCHAR(20) NOT NULL,
  customer_id VARCHAR(15) NOT NULL,
  branch_code VARCHAR(6) NOT NULL,
  outstanding_principal DECIMAL(14,2) NOT NULL,
  dpd INT NOT NULL,
  asset_class VARCHAR(10) NOT NULL,
  report_date DATE NOT NULL,
  PRIMARY KEY (loan_id)
) ENGINE=InnoDB;

CREATE TABLE cbs_extract_oct2026 (
  loan_id VARCHAR(20) NOT NULL,
  branch_code VARCHAR(6) NOT NULL,
  product_code VARCHAR(6) NOT NULL,
  outstanding_principal DECIMAL(14,2) NOT NULL,
  emi_amount DECIMAL(12,2) NOT NULL,
  cbs_asset_class VARCHAR(10) NOT NULL,
  extract_date DATE NOT NULL,
  PRIMARY KEY (loan_id)
) ENGINE=InnoDB;

CREATE TABLE dw_snapshot_oct2026 (
  loan_id VARCHAR(20) NOT NULL,
  branch_code VARCHAR(6) NOT NULL,
  product_code VARCHAR(6) NOT NULL,
  outstanding_principal DECIMAL(14,2) NOT NULL,
  emi_amount DECIMAL(12,2) NOT NULL,
  cbs_asset_class VARCHAR(10) NOT NULL,
  dw_load_date DATE NOT NULL,
  PRIMARY KEY (loan_id)
) ENGINE=InnoDB;

CREATE TABLE load_manifest (
  file_name VARCHAR(60) NOT NULL,
  source_system VARCHAR(10) NOT NULL,
  extract_date DATE NOT NULL,
  expected_rows INT NOT NULL,
  control_column VARCHAR(40) NULL,
  control_total DECIMAL(16,2) NULL,
  delivered_on DATETIME NOT NULL,
  PRIMARY KEY (file_name)
) ENGINE=InnoDB;

-- Stage 0 complete: all 18 raw tables are defined. Stage 1 will add
-- repeatable CSV loading, profiling, cleaning and reconciliation below.



-- ============================================================
-- STAGE 1 - LOAD SOURCE CSV FILES
-- ============================================================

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



-- ============================================================
-- STAGE 1 - INITIAL SOURCE RECONCILIATION AND PROFILING
-- ============================================================

-- Meridian Crest Bank / Project Ekatra
-- Stage 1: initial source, duplicate and warehouse reconciliation checks.
-- Read-only checks: these queries do not alter the imported raw data.

USE meridian_crest_bank;

-- 1) Compare imported row counts with the delivery manifest.
SELECT m.file_name, m.expected_rows, x.loaded_rows,
       CASE WHEN m.expected_rows = x.loaded_rows THEN 'MATCH' ELSE 'INVESTIGATE' END AS row_check
FROM load_manifest AS m
JOIN (
    SELECT 'regions.csv' AS file_name, COUNT(*) AS loaded_rows FROM regions
    UNION ALL SELECT 'branches.csv', COUNT(*) FROM branches
    UNION ALL SELECT 'products.csv', COUNT(*) FROM products
    UNION ALL SELECT 'officers.csv', COUNT(*) FROM officers
    UNION ALL SELECT 'customers.csv', COUNT(*) FROM customers
    UNION ALL SELECT 'customer_contacts.csv', COUNT(*) FROM customer_contacts
    UNION ALL SELECT 'legacy_id_map.csv', COUNT(*) FROM legacy_id_map
    UNION ALL SELECT 'loan_accounts.csv', COUNT(*) FROM loan_accounts
    UNION ALL SELECT 'disbursements.csv', COUNT(*) FROM disbursements
    UNION ALL SELECT 'collateral.csv', COUNT(*) FROM collateral
    UNION ALL SELECT 'emi_schedule.csv', COUNT(*) FROM emi_schedule
    UNION ALL SELECT 'repayments.csv', COUNT(*) FROM repayments
    UNION ALL SELECT 'nach_mandates.csv', COUNT(*) FROM nach_mandates
    UNION ALL SELECT 'finance_npa_oct2026.csv', COUNT(*) FROM finance_npa_oct2026
    UNION ALL SELECT 'risk_npa_oct2026.csv', COUNT(*) FROM risk_npa_oct2026
    UNION ALL SELECT 'cbs_extract_oct2026.csv', COUNT(*) FROM cbs_extract_oct2026
    UNION ALL SELECT 'dw_snapshot_oct2026.csv', COUNT(*) FROM dw_snapshot_oct2026
    UNION ALL SELECT 'load_manifest.csv', COUNT(*) FROM load_manifest
) AS x ON x.file_name = m.file_name
ORDER BY m.file_name;

-- 2) Loan extract duplicates: record_id is the extract-row key; loan_id is the
-- business key and can have multiple versions that must be resolved explicitly.
SELECT COUNT(*) AS extract_rows,
       COUNT(DISTINCT loan_id) AS distinct_loan_ids,
       COUNT(*) - COUNT(DISTINCT loan_id) AS rows_beyond_one_per_loan,
       COUNT(DISTINCT record_id) AS distinct_record_ids
FROM loan_accounts;

SELECT loan_id, COUNT(*) AS versions,
       GROUP_CONCAT(CONCAT('record=', record_id, ', batch=', load_batch,
                           ', loaded=', load_timestamp,
                           ', outstanding=', outstanding_principal)
                    ORDER BY load_timestamp SEPARATOR ' | ') AS version_detail
FROM loan_accounts
GROUP BY loan_id
HAVING COUNT(*) > 1
ORDER BY COUNT(*) DESC, loan_id;

-- 3) Core banking snapshot against the warehouse, by loan ID.
SELECT 'CBS rows' AS comparison, COUNT(*) AS row_count FROM cbs_extract_oct2026
UNION ALL SELECT 'DW rows', COUNT(*) FROM dw_snapshot_oct2026
UNION ALL SELECT 'CBS loans absent from DW', COUNT(*)
FROM cbs_extract_oct2026 c
LEFT JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id
WHERE d.loan_id IS NULL
UNION ALL SELECT 'DW loans absent from CBS', COUNT(*)
FROM dw_snapshot_oct2026 d
LEFT JOIN cbs_extract_oct2026 c ON c.loan_id = d.loan_id
WHERE c.loan_id IS NULL;

SELECT c.loan_id, 'MISSING_FROM_DW' AS issue,
       c.branch_code AS cbs_branch, c.product_code AS cbs_product,
       c.outstanding_principal AS cbs_outstanding
FROM cbs_extract_oct2026 c
LEFT JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id
WHERE d.loan_id IS NULL
UNION ALL
SELECT d.loan_id, 'DW_ONLY' AS issue,
       d.branch_code, d.product_code, d.outstanding_principal
FROM dw_snapshot_oct2026 d
LEFT JOIN cbs_extract_oct2026 c ON c.loan_id = d.loan_id
WHERE c.loan_id IS NULL
ORDER BY issue, loan_id;

-- 4) Report-format differences between the CBS extract and warehouse rows
-- for loans present in both snapshots.
SELECT COUNT(*) AS common_loans,
       SUM(c.branch_code <> d.branch_code) AS branch_mismatches,
       SUM(c.product_code <> d.product_code) AS product_mismatches,
       SUM(c.outstanding_principal <> d.outstanding_principal) AS balance_mismatches,
       SUM(c.emi_amount <> d.emi_amount) AS emi_mismatches,
       SUM(c.cbs_asset_class <> d.cbs_asset_class) AS asset_class_mismatches
FROM cbs_extract_oct2026 c
JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id;

-- 5) Customer identity field exception counts before any cleaning.
SELECT
  SUM(customer_name IS NULL OR TRIM(customer_name) = '') AS blank_names,
  SUM(pan IS NULL OR TRIM(pan) = '') AS blank_pan,
  SUM(pan IS NOT NULL AND TRIM(pan) <> '' AND
      NOT REGEXP_LIKE(UPPER(TRIM(pan)), '^[A-Z]{5}[0-9]{4}[A-Z]$')) AS malformed_pan,
  SUM(pan IS NOT NULL AND TRIM(pan) <> '' AND
      REGEXP_LIKE(UPPER(TRIM(pan)), '^[A-Z]{5}[0-9]{4}[A-Z]$') AND
      SUBSTRING(UPPER(TRIM(pan)), 4, 1) NOT IN ('P','C')) AS unsupported_pan_holder_type
FROM customers;

SELECT contact_type, COUNT(*) AS contact_rows,
       SUM(contact_value IS NULL OR TRIM(contact_value) = '') AS blank_values,
       SUM(contact_type = 'MOBILE' AND contact_value IS NOT NULL AND TRIM(contact_value) <> '' AND
           NOT REGEXP_LIKE(REGEXP_REPLACE(contact_value, '[^0-9]', ''), '^[6-9][0-9]{9}$')) AS invalid_mobile_after_digit_cleanup
FROM customer_contacts
GROUP BY contact_type
ORDER BY contact_type;

-- 6) Delimited/invalid amount strings in the extract: preserve original text;
-- normalize only in a later clean table after exceptions are logged.
SELECT
  SUM(sanction_amount IS NULL OR TRIM(sanction_amount) = '') AS blank_sanction_amount,
  SUM(sanction_amount REGEXP '[^0-9., -]') AS sanction_amount_other_characters,
  SUM(sanction_amount LIKE '%,%') AS sanction_amount_with_commas,
  SUM(outstanding_principal IS NULL OR TRIM(outstanding_principal) = '') AS blank_outstanding,
  SUM(outstanding_principal REGEXP '[^0-9., -]') AS outstanding_other_characters,
  SUM(outstanding_principal LIKE '%,%') AS outstanding_with_commas
FROM loan_accounts;



-- ============================================================
-- STAGE 1 - CLEAN CUSTOMER AND LOAN CORE
-- ============================================================

-- Meridian Crest Bank / Project Ekatra
-- Stage 1: create clean customer and loan tables plus a row-level quality log.
-- The raw imported tables are read only inputs and are never updated here.

USE meridian_crest_bank;

DROP TABLE IF EXISTS data_quality_log;
DROP TABLE IF EXISTS customer_clean;
DROP TABLE IF EXISTS customer_mobile_clean;
DROP TABLE IF EXISTS loan_accounts_clean;

CREATE TABLE customer_mobile_clean (
  contact_id INT NOT NULL,
  customer_id VARCHAR(15) NOT NULL,
  mobile_raw VARCHAR(150) NULL,
  mobile_digits VARCHAR(30) NULL,
  mobile_clean CHAR(10) NULL,
  is_primary CHAR(1) NOT NULL,
  updated_on DATE NULL,
  mobile_valid TINYINT NOT NULL,
  PRIMARY KEY (contact_id),
  KEY ix_mobile_customer (customer_id)
) ENGINE=InnoDB;

INSERT INTO customer_mobile_clean
  (contact_id, customer_id, mobile_raw, mobile_digits, mobile_clean, is_primary, updated_on, mobile_valid)
SELECT contact_id,
       customer_id,
       contact_value,
       d.digits,
       CASE
         WHEN CHAR_LENGTH(d.digits) = 12 AND LEFT(d.digits, 2) = '91' THEN RIGHT(d.digits, 10)
         WHEN CHAR_LENGTH(d.digits) = 11 AND LEFT(d.digits, 1) = '0' THEN RIGHT(d.digits, 10)
         WHEN CHAR_LENGTH(d.digits) = 10 THEN d.digits
         ELSE NULL
       END AS mobile_clean,
       is_primary,
       updated_on,
       CASE
         WHEN REGEXP_LIKE(
           CASE
             WHEN CHAR_LENGTH(d.digits) = 12 AND LEFT(d.digits, 2) = '91' THEN RIGHT(d.digits, 10)
             WHEN CHAR_LENGTH(d.digits) = 11 AND LEFT(d.digits, 1) = '0' THEN RIGHT(d.digits, 10)
             WHEN CHAR_LENGTH(d.digits) = 10 THEN d.digits
             ELSE ''
           END,
           '^[6-9][0-9]{9}$'
         ) THEN 1 ELSE 0
       END AS mobile_valid
FROM customer_contacts
CROSS JOIN LATERAL (
  SELECT REGEXP_REPLACE(COALESCE(contact_value, ''), '[^0-9]', '') AS digits
) AS d
WHERE contact_type = 'MOBILE';

CREATE TABLE customer_clean (
  customer_id VARCHAR(15) NOT NULL,
  source_system VARCHAR(5) NULL,
  customer_name_raw VARCHAR(80) NULL,
  customer_name_clean VARCHAR(80) NULL,
  pan_raw VARCHAR(12) NULL,
  pan_clean VARCHAR(12) NULL,
  pan_valid TINYINT NOT NULL,
  date_of_birth_raw VARCHAR(20) NULL,
  primary_mobile CHAR(10) NULL,
  mobile_valid TINYINT NOT NULL,
  clean_status VARCHAR(30) NOT NULL,
  PRIMARY KEY (customer_id)
) ENGINE=InnoDB;

INSERT INTO customer_clean
  (customer_id, source_system, customer_name_raw, customer_name_clean, pan_raw, pan_clean,
   pan_valid, date_of_birth_raw, primary_mobile, mobile_valid, clean_status)
SELECT c.customer_id,
       c.source_system,
       c.customer_name,
       NULLIF(UPPER(TRIM(REGEXP_REPLACE(COALESCE(c.customer_name, ''), '[[:space:]]+', ' '))), ''),
       c.pan,
       CASE WHEN REGEXP_LIKE(p.pan_norm, '^[A-Z]{5}[0-9]{4}[A-Z]$')
                  AND SUBSTRING(p.pan_norm, 4, 1) IN ('P','C')
            THEN p.pan_norm ELSE NULL END,
       CASE WHEN REGEXP_LIKE(p.pan_norm, '^[A-Z]{5}[0-9]{4}[A-Z]$')
                  AND SUBSTRING(p.pan_norm, 4, 1) IN ('P','C')
            THEN 1 ELSE 0 END,
       c.date_of_birth,
       m.mobile_clean,
       COALESCE(m.mobile_valid, 0),
       CASE
         WHEN c.customer_name IS NULL OR TRIM(c.customer_name) = '' THEN 'UNRESOLVED_NAME'
         WHEN NOT (REGEXP_LIKE(p.pan_norm, '^[A-Z]{5}[0-9]{4}[A-Z]$')
                   AND SUBSTRING(p.pan_norm, 4, 1) IN ('P','C')) THEN 'UNRESOLVED_PAN'
         WHEN COALESCE(m.mobile_valid, 0) = 0 THEN 'UNRESOLVED_MOBILE'
         ELSE 'CLEAN'
       END
FROM customers c
CROSS JOIN LATERAL (
  SELECT UPPER(REGEXP_REPLACE(TRIM(COALESCE(c.pan, '')), '[^A-Za-z0-9]', '')) AS pan_norm
) p
LEFT JOIN (
  SELECT customer_id, mobile_clean, mobile_valid
  FROM (
    SELECT cm.*,
           ROW_NUMBER() OVER (
             PARTITION BY customer_id
             ORDER BY mobile_valid DESC, (is_primary = 'Y') DESC, updated_on DESC, contact_id
           ) AS rn
    FROM customer_mobile_clean cm
  ) ranked_mobile
  WHERE rn = 1
) m ON m.customer_id = c.customer_id;

CREATE TABLE loan_accounts_clean (
  loan_id VARCHAR(20) NOT NULL,
  source_record_id INT NULL,
  source_version_count INT NOT NULL,
  version_rule VARCHAR(40) NOT NULL,
  source_system VARCHAR(5) NULL,
  customer_id VARCHAR(15) NULL,
  branch_code VARCHAR(6) NULL,
  product_raw VARCHAR(30) NULL,
  sourcing_channel VARCHAR(15) NULL,
  sanctioning_officer_id VARCHAR(10) NULL,
  sanction_date_raw VARCHAR(20) NULL,
  sanction_date DATE NULL,
  sanction_amount_raw VARCHAR(20) NULL,
  sanction_amount DECIMAL(16,2) NULL,
  interest_rate_raw VARCHAR(10) NULL,
  interest_rate DECIMAL(7,3) NULL,
  tenure_raw VARCHAR(10) NULL,
  tenure_months SMALLINT NULL,
  emi_amount_raw VARCHAR(20) NULL,
  emi_amount DECIMAL(14,2) NULL,
  first_emi_date_raw VARCHAR(20) NULL,
  first_emi_date DATE NULL,
  outstanding_principal_raw VARCHAR(20) NULL,
  outstanding_principal DECIMAL(16,2) NULL,
  cbs_asset_class VARCHAR(10) NULL,
  reconstructed_from_cbs TINYINT NOT NULL DEFAULT 0,
  PRIMARY KEY (loan_id),
  KEY ix_loan_customer (customer_id),
  KEY ix_loan_branch (branch_code)
) ENGINE=InnoDB;

-- Keep the latest source version by timestamp. The later B07 correction rows
-- therefore supersede their earlier versions; record_id breaks timestamp ties.
INSERT INTO loan_accounts_clean (
  loan_id, source_record_id, source_version_count, version_rule, source_system, customer_id,
  branch_code, product_raw, sourcing_channel, sanctioning_officer_id,
  sanction_date_raw, sanction_date, sanction_amount_raw, sanction_amount,
  interest_rate_raw, interest_rate, tenure_raw, tenure_months,
  emi_amount_raw, emi_amount, first_emi_date_raw, first_emi_date,
  outstanding_principal_raw, outstanding_principal, cbs_asset_class, reconstructed_from_cbs
)
SELECT loan_id, record_id, version_count, 'LATEST_LOAD_TIMESTAMP_THEN_RECORD_ID', source_system, customer_id,
       branch_code, product, sourcing_channel, sanctioning_officer_id,
       sanction_date_raw,
       CASE
         WHEN sanction_date_raw REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN STR_TO_DATE(sanction_date_raw, '%Y-%m-%d')
         WHEN sanction_date_raw REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND source_system = 'CBS-M' THEN STR_TO_DATE(sanction_date_raw, '%m/%d/%Y')
         WHEN sanction_date_raw REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND source_system = 'CBS-P' THEN STR_TO_DATE(sanction_date_raw, '%d/%m/%Y')
         WHEN sanction_date_raw REGEXP '^[0-9]{1,2}-[A-Za-z]{3}-[0-9]{4}$' THEN STR_TO_DATE(sanction_date_raw, '%d-%b-%Y')
         WHEN sanction_date_raw REGEXP '^[0-9]{5}$' THEN DATE_ADD('1899-12-30', INTERVAL CAST(sanction_date_raw AS UNSIGNED) DAY)
         ELSE NULL
       END,
       sanction_amount_raw,
       CASE
         WHEN UPPER(TRIM(sanction_amount_raw)) REGEXP 'L$'
           THEN CAST(REPLACE(REPLACE(REPLACE(UPPER(TRIM(sanction_amount_raw)), '₹', ''), ',', ''), 'L', '') AS DECIMAL(16,4)) * 100000
         ELSE CAST(REPLACE(REPLACE(TRIM(sanction_amount_raw), '₹', ''), ',', '') AS DECIMAL(16,2))
       END,
       interest_rate_raw,
       CAST(REPLACE(TRIM(interest_rate_raw), '%', '') AS DECIMAL(7,3)),
       tenure_raw,
       CASE
         WHEN UPPER(TRIM(tenure_raw)) REGEXP '^[0-9]+Y$' THEN CAST(REPLACE(UPPER(TRIM(tenure_raw)), 'Y', '') AS UNSIGNED) * 12
         WHEN UPPER(TRIM(tenure_raw)) REGEXP '^[0-9]+M$' THEN CAST(REPLACE(UPPER(TRIM(tenure_raw)), 'M', '') AS UNSIGNED)
         WHEN TRIM(tenure_raw) REGEXP '^[0-9]+$' THEN CAST(TRIM(tenure_raw) AS UNSIGNED)
         ELSE NULL
       END,
       emi_amount_raw,
       CAST(REPLACE(REPLACE(TRIM(emi_amount_raw), '₹', ''), ',', '') AS DECIMAL(14,2)),
       first_emi_date_raw,
       CASE
         WHEN first_emi_date_raw REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN STR_TO_DATE(first_emi_date_raw, '%Y-%m-%d')
         WHEN first_emi_date_raw REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND source_system = 'CBS-M' THEN STR_TO_DATE(first_emi_date_raw, '%m/%d/%Y')
         WHEN first_emi_date_raw REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND source_system = 'CBS-P' THEN STR_TO_DATE(first_emi_date_raw, '%d/%m/%Y')
         WHEN first_emi_date_raw REGEXP '^[0-9]{1,2}-[A-Za-z]{3}-[0-9]{4}$' THEN STR_TO_DATE(first_emi_date_raw, '%d-%b-%Y')
         WHEN first_emi_date_raw REGEXP '^[0-9]{5}$' THEN DATE_ADD('1899-12-30', INTERVAL CAST(first_emi_date_raw AS UNSIGNED) DAY)
         ELSE NULL
       END,
       outstanding_principal_raw,
       CAST(REPLACE(REPLACE(TRIM(outstanding_principal_raw), '₹', ''), ',', '') AS DECIMAL(16,2)),
       cbs_asset_class,
       0
FROM (
  SELECT la.*,
         COUNT(*) OVER (PARTITION BY loan_id) AS version_count,
         ROW_NUMBER() OVER (PARTITION BY loan_id ORDER BY load_timestamp DESC, record_id DESC) AS rn,
         la.sanction_date AS sanction_date_raw,
         la.sanction_amount AS sanction_amount_raw,
         la.interest_rate AS interest_rate_raw,
         la.tenure AS tenure_raw,
         la.emi_amount AS emi_amount_raw,
         la.first_emi_date AS first_emi_date_raw,
         la.outstanding_principal AS outstanding_principal_raw
  FROM loan_accounts la
  WHERE loan_id IS NOT NULL AND TRIM(loan_id) <> ''
) AS ranked_loans
WHERE rn = 1;

-- Recover only the two loan IDs absent from the loan-account extract using the
-- CBS snapshot and Finance borrower ID. Unavailable terms stay NULL and the
-- reconstruction flag keeps these records visibly provisional.
INSERT INTO loan_accounts_clean (
  loan_id, source_record_id, source_version_count, version_rule, source_system, customer_id,
  branch_code, product_raw, sourcing_channel, sanctioning_officer_id,
  sanction_date_raw, sanction_date, sanction_amount_raw, sanction_amount,
  interest_rate_raw, interest_rate, tenure_raw, tenure_months,
  emi_amount_raw, emi_amount, first_emi_date_raw, first_emi_date,
  outstanding_principal_raw, outstanding_principal, cbs_asset_class, reconstructed_from_cbs
)
SELECT c.loan_id, NULL, 0, 'RECOVERED_FROM_CBS_AND_FINANCE',
       CASE WHEN c.loan_id LIKE 'PUC%' THEN 'CBS-P' ELSE 'CBS-M' END,
       f.customer_id, c.branch_code, p.product_name, NULL, NULL,
       NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
       CAST(c.emi_amount AS CHAR), c.emi_amount, NULL, NULL,
       CAST(c.outstanding_principal AS CHAR), c.outstanding_principal,
       c.cbs_asset_class, 1
FROM cbs_extract_oct2026 c
JOIN finance_npa_oct2026 f ON f.loan_id = c.loan_id
LEFT JOIN loan_accounts_clean clean ON clean.loan_id = c.loan_id
LEFT JOIN products p ON p.product_code = c.product_code
WHERE clean.loan_id IS NULL;

CREATE TABLE data_quality_log (
  issue_id BIGINT NOT NULL AUTO_INCREMENT,
  issue_type VARCHAR(50) NOT NULL,
  source_table VARCHAR(40) NOT NULL,
  source_key VARCHAR(40) NOT NULL,
  source_field VARCHAR(40) NULL,
  raw_value VARCHAR(200) NULL,
  rule_applied VARCHAR(250) NOT NULL,
  affected_rupees DECIMAL(16,2) NULL,
  PRIMARY KEY (issue_id),
  KEY ix_dq_type (issue_type),
  KEY ix_dq_key (source_table, source_key)
) ENGINE=InnoDB;

-- Every discarded loan version is listed; rupee differences are included when
-- an older version's normalized balance differs from the selected latest one.
INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'DUPLICATE_LOAN_VERSION', 'loan_accounts', old.loan_id, 'record_id',
       CONCAT('record_id=', old.record_id, '; batch=', old.load_batch,
              '; loaded=', old.load_timestamp, '; outstanding=', old.outstanding_principal),
       'Keep latest load_timestamp, then highest record_id; retain discarded version here.',
       CASE
         WHEN old.outstanding_principal REGEXP '^[₹0-9, .-]+$'
         THEN ABS(
           CAST(REPLACE(REPLACE(TRIM(old.outstanding_principal), '₹', ''), ',', '') AS DECIMAL(16,2))
           - chosen.outstanding_principal
         ) ELSE NULL
       END
FROM loan_accounts old
JOIN loan_accounts_clean chosen ON chosen.loan_id = old.loan_id
WHERE old.record_id <> chosen.source_record_id;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'LOAN_MISSING_FROM_ACCOUNT_EXTRACT', 'cbs_extract_oct2026', c.loan_id,
       'loan_id', c.loan_id,
       'Recover CBS branch/product/balance/EMI and Finance customer ID; missing original sanction terms are left unresolved.',
       c.outstanding_principal
FROM cbs_extract_oct2026 c
JOIN loan_accounts_clean l ON l.loan_id = c.loan_id AND l.reconstructed_from_cbs = 1;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'WAREHOUSE_MISSING_CBS_LOAN', 'cbs_extract_oct2026', c.loan_id, 'loan_id', c.loan_id,
       'Loan is in the CBS snapshot but not in the warehouse snapshot; retain as a pipeline exception.',
       c.outstanding_principal
FROM cbs_extract_oct2026 c
LEFT JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id
WHERE d.loan_id IS NULL;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'WAREHOUSE_ONLY_LOAN', 'dw_snapshot_oct2026', d.loan_id, 'loan_id', d.loan_id,
       'Loan is in the warehouse snapshot but not in the CBS snapshot; retain as a pipeline exception.',
       d.outstanding_principal
FROM dw_snapshot_oct2026 d
LEFT JOIN cbs_extract_oct2026 c ON c.loan_id = d.loan_id
WHERE c.loan_id IS NULL;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'NONSTANDARD_AMOUNT_FORMAT', 'loan_accounts', record_id, 'sanction_amount', sanction_amount,
       'Parse ₹ and Indian comma grouping; convert an L suffix to rupees (1 L = 100,000 rupees).',
       CASE
         WHEN UPPER(TRIM(sanction_amount)) REGEXP 'L$'
           THEN CAST(REPLACE(REPLACE(REPLACE(UPPER(TRIM(sanction_amount)), '₹', ''), ',', ''), 'L', '') AS DECIMAL(16,4)) * 100000
         ELSE CAST(REPLACE(REPLACE(TRIM(sanction_amount), '₹', ''), ',', '') AS DECIMAL(16,2))
       END
FROM loan_accounts
WHERE sanction_amount REGEXP '[₹,L]';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'NONSTANDARD_AMOUNT_FORMAT', 'loan_accounts', record_id, 'outstanding_principal', outstanding_principal,
       'Parse ₹ and Indian comma grouping; preserve the exact rupee amount in the clean table.',
       CAST(REPLACE(REPLACE(TRIM(outstanding_principal), '₹', ''), ',', '') AS DECIMAL(16,2))
FROM loan_accounts
WHERE outstanding_principal REGEXP '[₹,]';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'INVALID_CUSTOMER_PAN', 'customers', c.customer_id, 'pan', c.pan,
       'Normalize to uppercase alphanumeric; accept only 10-character AAAAA9999A PAN with P or C in position 4. Invalid values remain unresolved.',
       NULL
FROM customers c
JOIN customer_clean cc ON cc.customer_id = c.customer_id
WHERE cc.pan_valid = 0;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'INVALID_OR_MISSING_MOBILE', 'customer_contacts', CAST(contact_id AS CHAR), 'contact_value', mobile_raw,
       'Remove punctuation; remove one leading India country code 91 or trunk zero; accept only a 10-digit number beginning 6-9.',
       NULL
FROM customer_mobile_clean
WHERE mobile_valid = 0;

-- Reconciliation controls: the clean book should now have the same loan count
-- and principal total as the manifest, with reconstructed terms separately flagged.
SELECT COUNT(*) AS clean_loan_rows,
       COUNT(DISTINCT loan_id) AS distinct_clean_loan_ids,
       SUM(outstanding_principal) AS clean_outstanding_rupees,
       SUM(reconstructed_from_cbs) AS reconstructed_from_cbs
FROM loan_accounts_clean;

SELECT issue_type, COUNT(*) AS rows_affected,
       SUM(affected_rupees) AS affected_rupees
FROM data_quality_log
GROUP BY issue_type
ORDER BY issue_type;

SELECT clean_status, COUNT(*) AS customer_rows
FROM customer_clean
GROUP BY clean_status
ORDER BY clean_status;



-- ============================================================
-- STAGE 1 - IDENTITY AND BUSINESS VALIDATION
-- ============================================================

-- Meridian Crest Bank / Project Ekatra
-- Stage 1: complete borrower, branch, EMI, disbursement, collateral and policy checks.
-- This script reads raw tables and the clean core tables. It does not alter raw imports.

USE meridian_crest_bank;

-- Keep enough scale for calculated excess amounts and decimal rate products.
ALTER TABLE data_quality_log MODIFY COLUMN affected_rupees DECIMAL(24,4) NULL;

DROP TABLE IF EXISTS customer_dob_clean;
DROP TABLE IF EXISTS legacy_id_review;
DROP TABLE IF EXISTS customer_identity_map;
DROP TABLE IF EXISTS disbursements_clean;
DROP TABLE IF EXISTS collateral_clean;
DROP TABLE IF EXISTS loan_branch_clean;
DROP TABLE IF EXISTS loan_stage1_validation;

DELETE FROM data_quality_log
WHERE issue_type IN (
  'LEGACY_ID_ACCEPTED', 'LEGACY_ID_REFUSED', 'DUPLICATE_VALID_PAN',
  'EMI_TERM_MISMATCH', 'EMI_DATE_MISMATCH', 'BRANCH_UNRESOLVED',
  'BRANCH_CODE_NORMALIZED', 'CLOSED_BRANCH_REASSIGNED',
  'DISBURSED_ABOVE_SANCTION', 'FIRST_EMI_BEFORE_PAYOUT',
  'BORROWER_OVER_70_AT_MATURITY', 'GOLD_LTV_BREACH',
  'COLLATERAL_AMOUNT_INVALID', 'DISBURSEMENT_AMOUNT_INVALID',
  'DISBURSEMENT_DATE_INVALID', 'COLLATERAL_DATE_INVALID',
  'WAREHOUSE_BALANCE_MISMATCH', 'WAREHOUSE_ASSET_CLASS_MISMATCH',
  'LOAN_TERMS_UNRESOLVED'
);

-- Parse borrower birth dates using the source-system convention.
CREATE TABLE customer_dob_clean AS
SELECT c.customer_id,
       c.source_system,
       c.date_of_birth AS dob_raw,
       CASE
         WHEN c.date_of_birth REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
           THEN STR_TO_DATE(c.date_of_birth, '%Y-%m-%d')
         WHEN c.date_of_birth REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND c.source_system = 'CBS-M'
           THEN STR_TO_DATE(c.date_of_birth, '%m/%d/%Y')
         WHEN c.date_of_birth REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND c.source_system = 'CBS-P'
           THEN STR_TO_DATE(c.date_of_birth, '%d/%m/%Y')
         ELSE NULL
       END AS dob_clean
FROM customers c;
ALTER TABLE customer_dob_clean ADD PRIMARY KEY (customer_id);

-- Assess every vendor legacy match. Accept only same valid PAN + DOB, or, when
-- at least one PAN is unavailable, same DOB + same normalized valid mobile.
CREATE TABLE legacy_id_review AS
SELECT m.pavanpur_customer_id,
       m.meridian_customer_id,
       m.match_basis,
       a.pan_clean AS pavanpur_pan,
       b.pan_clean AS meridian_pan,
       da.dob_clean AS pavanpur_dob,
       db.dob_clean AS meridian_dob,
       a.primary_mobile AS pavanpur_mobile,
       b.primary_mobile AS meridian_mobile,
       CASE
         WHEN a.pan_valid = 1 AND b.pan_valid = 1
              AND a.pan_clean = b.pan_clean
              AND da.dob_clean IS NOT NULL AND da.dob_clean = db.dob_clean
           THEN 'ACCEPT_VALID_PAN_AND_DOB'
         WHEN (a.pan_valid = 0 OR b.pan_valid = 0)
              AND da.dob_clean IS NOT NULL AND da.dob_clean = db.dob_clean
              AND a.primary_mobile IS NOT NULL AND a.primary_mobile = b.primary_mobile
           THEN 'ACCEPT_DOB_AND_MOBILE_PAN_UNAVAILABLE'
         ELSE 'REFUSE_VENDOR_MATCH_INSUFFICIENT_OR_CONFLICTING_EVIDENCE'
       END AS decision
FROM legacy_id_map m
JOIN customer_clean a ON a.customer_id = m.pavanpur_customer_id
JOIN customer_clean b ON b.customer_id = m.meridian_customer_id
LEFT JOIN customer_dob_clean da ON da.customer_id = a.customer_id
LEFT JOIN customer_dob_clean db ON db.customer_id = b.customer_id;
ALTER TABLE legacy_id_review ADD PRIMARY KEY (pavanpur_customer_id);

-- Valid duplicate PANs with matching DOB are strong cross-system identity
-- evidence; keep a canonical Meridian ID for each group.
CREATE TABLE customer_identity_map AS
SELECT c.customer_id,
       COALESCE(pg.canonical_customer_id, accepted.meridian_customer_id, c.customer_id) AS borrower_id,
       CASE
         WHEN pg.canonical_customer_id IS NOT NULL THEN 'MATCHED_VALID_PAN_AND_DOB'
         WHEN accepted.meridian_customer_id IS NOT NULL THEN 'MATCHED_DOB_AND_MOBILE_WITH_PAN_UNAVAILABLE'
         WHEN refused.pavanpur_customer_id IS NOT NULL THEN 'VENDOR_MATCH_REFUSED'
         ELSE 'NO_CROSS_SYSTEM_MATCH_EVIDENCE'
       END AS identity_basis
FROM customer_clean c
LEFT JOIN (
  SELECT cc.pan_clean,
         MIN(cc.customer_id) AS canonical_customer_id
  FROM customer_clean cc
  JOIN customer_dob_clean dd ON dd.customer_id = cc.customer_id
  WHERE cc.pan_valid = 1 AND dd.dob_clean IS NOT NULL
  GROUP BY cc.pan_clean
  HAVING COUNT(DISTINCT cc.customer_id) > 1
     AND COUNT(DISTINCT dd.dob_clean) = 1
     AND MIN(dd.dob_clean) IS NOT NULL
) pg ON pg.pan_clean = c.pan_clean
LEFT JOIN (
  SELECT pavanpur_customer_id, meridian_customer_id
  FROM legacy_id_review
  WHERE decision LIKE 'ACCEPT%'
) accepted ON accepted.pavanpur_customer_id = c.customer_id
LEFT JOIN (
  SELECT pavanpur_customer_id
  FROM legacy_id_review
  WHERE decision LIKE 'REFUSE%'
) refused ON refused.pavanpur_customer_id = c.customer_id;
ALTER TABLE customer_identity_map ADD PRIMARY KEY (customer_id);
ALTER TABLE customer_identity_map ADD KEY ix_identity_borrower (borrower_id);

-- Normalize all payouts to dates and rupees.
CREATE TABLE disbursements_clean AS
SELECT d.disbursement_id, d.loan_id, d.tranche_no,
       d.disbursement_date AS disbursement_date_raw,
       CASE
         WHEN d.disbursement_date REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
           THEN STR_TO_DATE(d.disbursement_date, '%Y-%m-%d')
         WHEN d.disbursement_date REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND COALESCE(l.source_system, IF(d.loan_id LIKE 'PUC%', 'CBS-P', 'CBS-M')) = 'CBS-M'
           THEN STR_TO_DATE(d.disbursement_date, '%m/%d/%Y')
         WHEN d.disbursement_date REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$'
           THEN STR_TO_DATE(d.disbursement_date, '%d/%m/%Y')
         WHEN d.disbursement_date REGEXP '^[0-9]{5}$'
           THEN DATE_ADD('1899-12-30', INTERVAL CAST(d.disbursement_date AS UNSIGNED) DAY)
         ELSE NULL
       END AS disbursement_date,
       d.amount AS amount_raw,
       CASE
         WHEN TRIM(COALESCE(d.amount,'')) = '' THEN NULL
         WHEN UPPER(TRIM(d.amount)) REGEXP 'L$'
           THEN CAST(REPLACE(REPLACE(REPLACE(REPLACE(UPPER(TRIM(d.amount)), '₹', ''), ',', ''), 'L', ''), ' ', '') AS DECIMAL(16,4)) * 100000
         ELSE CAST(REPLACE(REPLACE(TRIM(d.amount), '₹', ''), ',', '') AS DECIMAL(16,2))
       END AS amount,
       d.payment_mode
FROM disbursements d
LEFT JOIN loan_accounts_clean l ON l.loan_id = d.loan_id;
ALTER TABLE disbursements_clean ADD PRIMARY KEY (disbursement_id);
ALTER TABLE disbursements_clean ADD KEY ix_disb_loan (loan_id);

-- Normalize collateral values and valuation dates.
CREATE TABLE collateral_clean AS
SELECT c.collateral_id, c.loan_id, c.collateral_type, c.description,
       c.gold_weight_grams, c.valuation_amount AS valuation_amount_raw,
       CASE
         WHEN TRIM(COALESCE(c.valuation_amount,'')) = '' THEN NULL
         WHEN UPPER(TRIM(c.valuation_amount)) REGEXP 'L$'
           THEN CAST(REPLACE(REPLACE(REPLACE(REPLACE(UPPER(TRIM(c.valuation_amount)), '₹', ''), ',', ''), 'L', ''), ' ', '') AS DECIMAL(16,4)) * 100000
         ELSE CAST(REPLACE(REPLACE(TRIM(c.valuation_amount), '₹', ''), ',', '') AS DECIMAL(16,2))
       END AS valuation_amount,
       c.valuation_date AS valuation_date_raw,
       CASE
         WHEN c.valuation_date REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
           THEN STR_TO_DATE(c.valuation_date, '%Y-%m-%d')
         WHEN c.valuation_date REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$' AND COALESCE(l.source_system, IF(c.loan_id LIKE 'PUC%', 'CBS-P', 'CBS-M')) = 'CBS-M'
           THEN STR_TO_DATE(c.valuation_date, '%m/%d/%Y')
         WHEN c.valuation_date REGEXP '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$'
           THEN STR_TO_DATE(c.valuation_date, '%d/%m/%Y')
         WHEN c.valuation_date REGEXP '^[0-9]{5}$'
           THEN DATE_ADD('1899-12-30', INTERVAL CAST(c.valuation_date AS UNSIGNED) DAY)
         ELSE NULL
       END AS valuation_date
FROM collateral c
LEFT JOIN loan_accounts_clean l ON l.loan_id = c.loan_id;
ALTER TABLE collateral_clean ADD PRIMARY KEY (collateral_id);
ALTER TABLE collateral_clean ADD KEY ix_collateral_loan (loan_id);

-- Resolve branch codes after padding legacy three-character Pavanpur codes.
-- Prefer a code in the loan's original system when duplicated, then an active
-- branch; closed branches map to their declared successor IFSC.
CREATE TABLE loan_branch_clean AS
SELECT loan_id, source_branch_code, branch_code_normalized,
       matched_branch_ifsc, matched_branch_system, matched_branch_status,
       merged_into_ifsc,
       CASE
         WHEN matched_branch_status = 'Active' THEN matched_branch_ifsc
         WHEN matched_branch_status = 'Closed' THEN merged_into_ifsc
         ELSE NULL
       END AS current_branch_ifsc,
       CASE
         WHEN matched_branch_ifsc IS NULL THEN 'UNRESOLVED'
         WHEN matched_branch_status = 'Closed' AND merged_into_ifsc IS NOT NULL THEN 'MAPPED_TO_SUCCESSOR'
         WHEN matched_branch_status = 'Active' THEN 'ACTIVE_BRANCH'
         ELSE 'CLOSED_NO_SUCCESSOR'
       END AS branch_resolution
FROM (
  SELECT l.loan_id, l.branch_code AS source_branch_code,
         LPAD(TRIM(l.branch_code), 4, '0') AS branch_code_normalized,
         b.ifsc AS matched_branch_ifsc, b.source_system AS matched_branch_system,
         b.branch_status AS matched_branch_status, b.merged_into_ifsc,
         ROW_NUMBER() OVER (
           PARTITION BY l.loan_id
           ORDER BY (b.source_system = l.source_system) DESC,
                    (b.branch_status = 'Active') DESC, b.ifsc
         ) AS rn
  FROM loan_accounts_clean l
  LEFT JOIN branches b
    ON LPAD(TRIM(b.branch_code), 4, '0') = LPAD(TRIM(l.branch_code), 4, '0')
) branch_candidates
WHERE rn = 1;
ALTER TABLE loan_branch_clean ADD PRIMARY KEY (loan_id);

-- One validation row per clean loan, with derived EMI, age-at-maturity,
-- disbursement totals, current branch and Gold LTV tests.
CREATE TABLE loan_stage1_validation AS
SELECT l.loan_id, l.source_record_id, l.source_version_count,
       l.reconstructed_from_cbs, l.source_system, l.customer_id,
       im.borrower_id, l.branch_code, b.current_branch_ifsc, b.branch_resolution,
       l.product_raw,
       CASE UPPER(TRIM(l.product_raw))
         WHEN 'HL' THEN 'HL' WHEN 'HOME LN' THEN 'HL' WHEN 'HOME LOAN' THEN 'HL' WHEN 'HOUSING LOAN' THEN 'HL'
         WHEN 'LAP' THEN 'LAP' WHEN 'LOAN AGAINST PROPERTY' THEN 'LAP' WHEN 'MORTGAGE LOAN' THEN 'LAP'
         WHEN 'VL' THEN 'VL' WHEN 'VEHICLE' THEN 'VL' WHEN 'VEHICLE LOAN' THEN 'VL' WHEN '2W/4W LOAN' THEN 'VL'
         WHEN 'PL' THEN 'PL' WHEN 'PERSONAL' THEN 'PL' WHEN 'PERSONAL LOAN' THEN 'PL' WHEN 'PERS LOAN' THEN 'PL'
         WHEN 'GL' THEN 'GL' WHEN 'GOLD' THEN 'GL' WHEN 'GOLD LOAN' THEN 'GL' WHEN 'JEWEL LOAN' THEN 'GL'
         WHEN 'MSME' THEN 'MSME' WHEN 'MSME TL' THEN 'MSME' WHEN 'BUSINESS LOAN' THEN 'MSME'
         ELSE NULL
       END AS product_code,
       l.sanction_date, l.sanction_amount, l.interest_rate, l.tenure_months,
       l.emi_amount, l.outstanding_principal,
       CASE WHEN l.sanction_amount > 0 AND l.interest_rate > 0 AND l.tenure_months > 0
            THEN ROUND(
              l.sanction_amount * (l.interest_rate / 1200) *
              POWER(1 + l.interest_rate / 1200, l.tenure_months) /
              (POWER(1 + l.interest_rate / 1200, l.tenure_months) - 1), 0
            ) ELSE NULL END AS expected_emi_rupees,
       d.total_disbursed, d.first_disbursement_date,
       g.gold_collateral_value,
       CASE
         WHEN l.sanction_amount <= 250000 THEN 0.85
         WHEN l.sanction_amount <= 500000 THEN 0.80
         ELSE 0.75
       END AS gold_ltv_limit,
       CASE WHEN UPPER(TRIM(l.product_raw)) IN ('GL','GOLD','GOLD LOAN','JEWEL LOAN')
                  AND g.gold_collateral_value > 0
            THEN l.sanction_amount / g.gold_collateral_value ELSE NULL END AS gold_ltv_actual,
       dob.dob_clean,
       CASE WHEN dob.dob_clean IS NOT NULL AND l.sanction_date IS NOT NULL AND l.tenure_months IS NOT NULL
            THEN TIMESTAMPDIFF(YEAR, dob.dob_clean,
                 DATE_ADD(l.sanction_date, INTERVAL l.tenure_months MONTH)) ELSE NULL END AS age_at_maturity,
       due.first_schedule_due_date,
       l.first_emi_date,
       CASE WHEN l.reconstructed_from_cbs = 1 THEN 'MISSING_ORIGINAL_SANCTION_TERMS'
            WHEN l.sanction_date IS NULL OR l.sanction_amount IS NULL OR l.interest_rate IS NULL
                 OR l.tenure_months IS NULL OR l.emi_amount IS NULL OR l.first_emi_date IS NULL
              THEN 'UNUSABLE_OR_UNPARSED_LOAN_TERMS'
            ELSE 'TERMS_PARSED' END AS terms_status
FROM loan_accounts_clean l
LEFT JOIN loan_branch_clean b ON b.loan_id = l.loan_id
LEFT JOIN customer_identity_map im ON im.customer_id = l.customer_id
LEFT JOIN customer_dob_clean dob ON dob.customer_id = l.customer_id
LEFT JOIN (
  SELECT loan_id, SUM(amount) AS total_disbursed, MIN(disbursement_date) AS first_disbursement_date
  FROM disbursements_clean GROUP BY loan_id
) d ON d.loan_id = l.loan_id
LEFT JOIN (
  SELECT loan_id, SUM(valuation_amount) AS gold_collateral_value
  FROM collateral_clean
  WHERE collateral_type = 'Gold Ornaments'
  GROUP BY loan_id
) g ON g.loan_id = l.loan_id
LEFT JOIN (
  SELECT loan_id, MIN(due_date) AS first_schedule_due_date
  FROM emi_schedule GROUP BY loan_id
) due ON due.loan_id = l.loan_id;
ALTER TABLE loan_stage1_validation ADD PRIMARY KEY (loan_id);

-- Add row-level findings to the Stage 1 quality log. These preserve the source
-- loan and show the rule and the amount at stake for each policy breach.
INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'LEGACY_ID_ACCEPTED', 'legacy_id_map', pavanpur_customer_id, 'meridian_customer_id', meridian_customer_id,
       CONCAT('Accepted vendor match using ', decision, '; both source customer IDs map through customer_identity_map.'),
       NULL
FROM legacy_id_review WHERE decision LIKE 'ACCEPT%';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'LEGACY_ID_REFUSED', 'legacy_id_map', pavanpur_customer_id, 'meridian_customer_id', meridian_customer_id,
       'Refused vendor match because identifiers conflict or independent evidence is insufficient; keep as separate borrower IDs pending documentary review.',
       NULL
FROM legacy_id_review WHERE decision LIKE 'REFUSE%';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'DUPLICATE_VALID_PAN', 'customers', pan_clean, 'pan', pan_clean,
       'Use a valid PAN plus matching date of birth as cross-system identity evidence; canonical borrower ID is the lowest customer_id in the group.',
       NULL
FROM customer_clean
WHERE pan_valid = 1 AND pan_clean IN (
  SELECT pan_clean FROM customer_clean WHERE pan_valid = 1 GROUP BY pan_clean HAVING COUNT(*) > 1
)
GROUP BY pan_clean;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'EMI_TERM_MISMATCH', 'loan_accounts', loan_id, 'emi_amount', CAST(emi_amount AS CHAR),
       'Compare recorded EMI with the reducing-balance formula using sanctioned amount, annual rate / 12 / 100 and tenure; round calculated EMI to the nearest rupee.',
       ABS(emi_amount - expected_emi_rupees)
FROM loan_stage1_validation
WHERE expected_emi_rupees IS NOT NULL
  AND ABS(emi_amount - expected_emi_rupees) > 1;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'EMI_DATE_MISMATCH', 'loan_accounts', loan_id, 'first_emi_date', CAST(first_emi_date AS CHAR),
       'Compare parsed first EMI date with the first scheduled instalment due date; preserve both and flag disagreement.',
       NULL
FROM loan_stage1_validation
WHERE first_emi_date IS NOT NULL AND first_schedule_due_date IS NOT NULL
  AND first_emi_date <> first_schedule_due_date;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'BRANCH_UNRESOLVED', 'loan_accounts', loan_id, 'branch_code', branch_code,
       'Normalize legacy branch codes with left zero-padding and resolve closed branches through merged_into_ifsc; no valid branch match remains.',
       outstanding_principal
FROM loan_stage1_validation
WHERE branch_resolution IN ('UNRESOLVED','CLOSED_NO_SUCCESSOR');

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'BRANCH_CODE_NORMALIZED', 'loan_accounts', loan_id, 'branch_code', branch_code,
       CONCAT('Left-pad the legacy branch code to four characters and resolve to IFSC ', current_branch_ifsc, '.'),
       outstanding_principal
FROM loan_stage1_validation
WHERE current_branch_ifsc IS NOT NULL
  AND branch_code <> LPAD(TRIM(branch_code), 4, '0');

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'CLOSED_BRANCH_REASSIGNED', 'loan_accounts', loan_id, 'branch_code', branch_code,
       CONCAT('Closed branch ', matched_branch_ifsc, ' is mapped to successor IFSC ', merged_into_ifsc, '.'),
       outstanding_principal
FROM loan_stage1_validation v
JOIN loan_branch_clean b USING (loan_id)
WHERE v.branch_resolution = 'MAPPED_TO_SUCCESSOR';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'DISBURSED_ABOVE_SANCTION', 'disbursements', loan_id, 'amount', CAST(total_disbursed AS CHAR),
       'Flag when sum of all payout tranches exceeds sanctioned amount; retain the loan and report only the excess.',
       total_disbursed - sanction_amount
FROM loan_stage1_validation
WHERE total_disbursed > sanction_amount;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'FIRST_EMI_BEFORE_PAYOUT', 'loan_accounts', loan_id, 'first_emi_date', CAST(first_emi_date AS CHAR),
       'Flag where the parsed first EMI due date precedes the earliest payout date.',
       outstanding_principal
FROM loan_stage1_validation
WHERE first_emi_date IS NOT NULL AND first_disbursement_date IS NOT NULL
  AND first_emi_date < first_disbursement_date;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'BORROWER_OVER_70_AT_MATURITY', 'loan_accounts', loan_id, 'customer_id', customer_id,
       'Flag borrower age above 70 on sanction date plus contractual tenure; preserve the loan and report outstanding principal at risk.',
       outstanding_principal
FROM loan_stage1_validation
WHERE age_at_maturity > 70;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'GOLD_LTV_BREACH', 'collateral', loan_id, 'valuation_amount', CAST(gold_collateral_value AS CHAR),
       CONCAT('Flag sanctioned amount / gold valuation above the RBI limit of ', gold_ltv_limit * 100, '% for the sanctioned amount band.'),
       CAST(GREATEST(sanction_amount - gold_collateral_value * gold_ltv_limit, 0) AS DECIMAL(24,4))
FROM loan_stage1_validation
WHERE product_code = 'GL' AND gold_collateral_value > 0
  AND gold_ltv_actual > gold_ltv_limit;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'LOAN_TERMS_UNRESOLVED', 'loan_accounts', loan_id, 'loan_id', loan_id,
       CONCAT('Loan is retained in the clean book, but original sanction terms are unavailable: ', terms_status, '.'),
       outstanding_principal
FROM loan_stage1_validation
WHERE terms_status <> 'TERMS_PARSED';

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'DISBURSEMENT_AMOUNT_INVALID', 'disbursements', disbursement_id, 'amount', amount_raw,
       'Amount could not be parsed as rupees; preserve the raw value and exclude from sum until repaired.', NULL
FROM disbursements_clean WHERE amount IS NULL;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'DISBURSEMENT_DATE_INVALID', 'disbursements', disbursement_id, 'disbursement_date', disbursement_date_raw,
       'Parse ISO, source-specific slash dates, or Excel serial dates; invalid dates remain NULL and must be resolved.', NULL
FROM disbursements_clean WHERE disbursement_date IS NULL;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'COLLATERAL_AMOUNT_INVALID', 'collateral', collateral_id, 'valuation_amount', valuation_amount_raw,
       'Valuation could not be parsed as rupees; preserve the raw value and exclude from secured exposure until repaired.', NULL
FROM collateral_clean WHERE valuation_amount IS NULL;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'COLLATERAL_DATE_INVALID', 'collateral', collateral_id, 'valuation_date', valuation_date_raw,
       'Parse ISO, source-specific slash dates, or Excel serial dates; invalid valuation dates remain NULL.', valuation_amount
FROM collateral_clean WHERE valuation_date IS NULL;

-- Include value/class discrepancies among rows present in both CBS and DW.
INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'WAREHOUSE_BALANCE_MISMATCH', 'dw_snapshot_oct2026', c.loan_id,
       'outstanding_principal', CONCAT('CBS=', c.outstanding_principal, '; DW=', d.outstanding_principal),
       'For common loan IDs, retain the CBS month-end balance as source of truth and preserve the absolute difference in the reconciliation.',
       ABS(c.outstanding_principal - d.outstanding_principal)
FROM cbs_extract_oct2026 c
JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id
WHERE c.outstanding_principal <> d.outstanding_principal;

INSERT INTO data_quality_log
  (issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees)
SELECT 'WAREHOUSE_ASSET_CLASS_MISMATCH', 'dw_snapshot_oct2026', c.loan_id,
       'cbs_asset_class', CONCAT('CBS=', c.cbs_asset_class, '; DW=', d.cbs_asset_class),
       'For common loan IDs, preserve the CBS classification and flag the warehouse value for correction.',
       c.outstanding_principal
FROM cbs_extract_oct2026 c
JOIN dw_snapshot_oct2026 d ON d.loan_id = c.loan_id
WHERE c.cbs_asset_class <> d.cbs_asset_class;

-- Stage 1 acceptance summaries.
SELECT COUNT(*) AS clean_loan_rows,
       COUNT(DISTINCT loan_id) AS distinct_loans,
       SUM(outstanding_principal) AS clean_outstanding_rupees,
       SUM(reconstructed_from_cbs) AS loans_recovered_from_cbs,
       SUM(terms_status <> 'TERMS_PARSED') AS loans_with_unresolved_terms
FROM loan_stage1_validation;

SELECT expected_rows AS manifest_rows,
       (SELECT COUNT(*) FROM loan_accounts) AS raw_extract_rows,
       (SELECT COUNT(DISTINCT loan_id) FROM loan_accounts) AS raw_distinct_loan_ids,
       (SELECT COUNT(*) FROM loan_accounts_clean) AS clean_loan_rows,
       control_total AS manifest_outstanding_rupees,
       (SELECT SUM(outstanding_principal) FROM loan_accounts_clean) AS clean_outstanding_rupees,
       (SELECT SUM(outstanding_principal) FROM loan_accounts_clean) - control_total AS rupee_reconciliation_delta
FROM load_manifest
WHERE file_name = 'loan_accounts.csv';

SELECT decision, COUNT(*) AS legacy_customer_links
FROM legacy_id_review GROUP BY decision ORDER BY decision;

SELECT COUNT(*) AS customer_records,
       COUNT(DISTINCT borrower_id) AS borrower_count
FROM customer_identity_map;

SELECT product_code, COUNT(*) AS loans,
       SUM(expected_emi_rupees IS NOT NULL AND ABS(emi_amount - expected_emi_rupees) <= 1) AS emi_matches,
       SUM(expected_emi_rupees IS NOT NULL AND ABS(emi_amount - expected_emi_rupees) > 1) AS emi_mismatches
FROM loan_stage1_validation
GROUP BY product_code ORDER BY product_code;

SELECT issue_type, COUNT(*) AS rows_affected,
       SUM(affected_rupees) AS affected_rupees
FROM data_quality_log
GROUP BY issue_type ORDER BY issue_type;

SELECT source_system, branch_resolution, COUNT(*) AS loans
FROM loan_stage1_validation
GROUP BY source_system, branch_resolution
ORDER BY source_system, branch_resolution;


-- Final Stage 1 handover extract: export this result grid as CSV for the data quality log.
SELECT issue_id, issue_type, source_table, source_key, source_field, raw_value, rule_applied, affected_rupees
FROM data_quality_log
ORDER BY issue_type, source_table, source_key;
