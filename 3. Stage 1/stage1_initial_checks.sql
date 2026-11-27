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
