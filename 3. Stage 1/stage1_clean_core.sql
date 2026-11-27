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
