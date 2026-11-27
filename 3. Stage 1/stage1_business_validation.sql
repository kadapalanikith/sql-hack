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
