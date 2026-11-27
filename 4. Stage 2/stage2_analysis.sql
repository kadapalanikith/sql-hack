-- Meridian Crest Bank / Project Ekatra / Stage 2
-- Run only after Stage 0 and Stage 1 have completed in meridian_crest_bank.
-- This script uses Stage 1 clean tables and creates reproducible Stage 2 outputs.
-- Payment policy: count SUCCESS payments only. A SUCCESS payment is removed
-- from the balance on/after the date a matching REVERSED attempt is recorded.
-- Payments are applied FIFO to the oldest scheduled instalments. For a snapshot,
-- cumulative paid is compared with cumulative EMI due to find the oldest unpaid.

USE meridian_crest_bank;
SET SQL_SAFE_UPDATES = 0;

DROP TABLE IF EXISTS stage2_branch_collection_efficiency;
DROP TABLE IF EXISTS stage2_watchlist_loans;
DROP TABLE IF EXISTS stage2_branch_product_risk;
DROP TABLE IF EXISTS stage2_channel_cohort_risk;
DROP TABLE IF EXISTS stage2_book_movement;
DROP TABLE IF EXISTS stage2_npa_reconciliation;
DROP TABLE IF EXISTS stage2_npa_bridge_summary;
DROP TABLE IF EXISTS stage2_loan_dpd;
DROP TABLE IF EXISTS stage2_loan_dpd_individual;

-- 2.1: Individual contractual delinquency at the two requested month ends.
-- If cumulative receipts do not cover cumulative instalments, the first due
-- instalment beyond the receipt total is the oldest unpaid EMI (partial EMI
-- payments therefore do not reset its clock).
CREATE TABLE stage2_loan_dpd_individual AS
WITH snapshots AS (
  SELECT DATE('2026-09-30') AS snapshot_date
  UNION ALL SELECT DATE('2026-10-31')
), due_cumulative AS (
  SELECT s.snapshot_date, e.loan_id, e.instalment_no, e.due_date, e.emi_due,
         SUM(e.emi_due) OVER (
           PARTITION BY s.snapshot_date, e.loan_id
           ORDER BY e.due_date, e.instalment_no
           ROWS UNBOUNDED PRECEDING
         ) AS cumulative_due
  FROM snapshots s
  JOIN emi_schedule e ON e.due_date <= s.snapshot_date
), paid AS (
  SELECT s.snapshot_date, r.loan_id,
         SUM(r.amount) AS paid_amount
  FROM snapshots s
  JOIN repayments r ON r.payment_date <= s.snapshot_date
       AND r.payment_status = 'SUCCESS'
       AND NOT EXISTS (
         SELECT 1 FROM repayments rev
         WHERE rev.reversal_of = r.payment_id
           AND rev.payment_status = 'REVERSED'
           AND rev.payment_date <= s.snapshot_date
       )
  GROUP BY s.snapshot_date, r.loan_id
), loan_snapshot AS (
  SELECT l.loan_id, l.borrower_id, l.source_system, l.product_code,
         l.current_branch_ifsc, l.branch_resolution, raw.sourcing_channel,
         l.outstanding_principal, s.snapshot_date,
         COALESCE(p.paid_amount, 0) AS cumulative_successful_receipts
  FROM loan_stage1_validation l
  JOIN loan_accounts_clean raw ON raw.loan_id=l.loan_id
  CROSS JOIN snapshots s
  LEFT JOIN paid p ON p.snapshot_date = s.snapshot_date AND p.loan_id = l.loan_id
), oldest_unpaid AS (
  SELECT d.snapshot_date, d.loan_id, d.due_date, d.cumulative_due,
         ROW_NUMBER() OVER (
           PARTITION BY d.snapshot_date, d.loan_id
           ORDER BY d.due_date, d.instalment_no
         ) AS rn
  FROM due_cumulative d
  JOIN paid p ON p.snapshot_date = d.snapshot_date AND p.loan_id = d.loan_id
  WHERE d.cumulative_due > p.paid_amount
  UNION ALL
  SELECT d.snapshot_date, d.loan_id, d.due_date, d.cumulative_due,
         ROW_NUMBER() OVER (
           PARTITION BY d.snapshot_date, d.loan_id
           ORDER BY d.due_date, d.instalment_no
         ) AS rn
  FROM due_cumulative d
  WHERE NOT EXISTS (SELECT 1 FROM paid p WHERE p.snapshot_date=d.snapshot_date AND p.loan_id=d.loan_id)
), first_unpaid AS (
  SELECT snapshot_date, loan_id, due_date
  FROM oldest_unpaid WHERE rn = 1
)
SELECT ls.loan_id, ls.borrower_id, ls.source_system, ls.product_code,
       ls.current_branch_ifsc, ls.branch_resolution, ls.sourcing_channel,
       ls.snapshot_date, ls.outstanding_principal,
       ls.cumulative_successful_receipts,
       fu.due_date AS oldest_unpaid_due_date,
       CASE WHEN fu.due_date IS NULL THEN 0
            ELSE DATEDIFF(ls.snapshot_date, fu.due_date) + 1 END AS individual_dpd,
       CASE WHEN fu.due_date IS NULL THEN 'STANDARD'
            WHEN DATEDIFF(ls.snapshot_date, fu.due_date) + 1 <= 30 THEN 'SMA-0'
            WHEN DATEDIFF(ls.snapshot_date, fu.due_date) + 1 <= 60 THEN 'SMA-1'
            WHEN DATEDIFF(ls.snapshot_date, fu.due_date) + 1 <= 90 THEN 'SMA-2'
            ELSE 'NPA' END AS individual_category
FROM loan_snapshot ls
LEFT JOIN first_unpaid fu ON fu.snapshot_date=ls.snapshot_date AND fu.loan_id=ls.loan_id;
ALTER TABLE stage2_loan_dpd_individual ADD PRIMARY KEY (loan_id, snapshot_date);
ALTER TABLE stage2_loan_dpd_individual ADD KEY ix_s2_dpd_borrower (borrower_id, snapshot_date);

-- RBI borrower-level contagion: if one loan is NPA, all loans for that mapped
-- borrower are reported NPA. Preserve individual and borrower-level results.
CREATE TABLE stage2_loan_dpd AS
SELECT i.*,
       CASE WHEN MAX(i.individual_category='NPA') OVER (
                    PARTITION BY COALESCE(i.borrower_id, CONCAT('LOAN:',i.loan_id)), i.snapshot_date
                  ) = 1 THEN 'NPA' ELSE i.individual_category END AS borrower_category,
       CASE WHEN MAX(i.individual_category='NPA') OVER (
                    PARTITION BY COALESCE(i.borrower_id, CONCAT('LOAN:',i.loan_id)), i.snapshot_date
                  ) = 1 THEN 1 ELSE 0 END AS borrower_npa_flag
FROM stage2_loan_dpd_individual i;
ALTER TABLE stage2_loan_dpd ADD PRIMARY KEY (loan_id, snapshot_date);
ALTER TABLE stage2_loan_dpd ADD KEY ix_s2_npa_branch (snapshot_date, current_branch_ifsc);

-- 2.2: Loan-by-loan bridge. Finance/Risk membership is preserved as reported;
-- the defensible truth uses October DPD from repayments, borrower contagion,
-- and clean CBS outstanding. The bridge exposes each report's value and delta.
CREATE TABLE stage2_npa_reconciliation AS
SELECT l.loan_id, l.borrower_id, l.source_system, l.product_code,
       l.current_branch_ifsc, l.outstanding_principal AS clean_outstanding_rupees,
       d.individual_dpd, d.individual_category, d.borrower_category,
       COALESCE(f.asset_class='NPA',0) AS finance_included,
       ROUND(CASE WHEN f.asset_class='NPA' THEN COALESCE(f.outstanding_principal,0) ELSE 0 END,2) AS finance_reported_rupees,
       f.asset_class AS finance_asset_class,
       COALESCE(r.asset_class='NPA',0) AS risk_included,
       ROUND(CASE WHEN r.asset_class='NPA' THEN COALESCE(r.outstanding_principal,0) ELSE 0 END,2) AS risk_reported_rupees,
       r.dpd AS risk_reported_dpd, r.asset_class AS risk_asset_class,
       CASE WHEN d.borrower_npa_flag=1 THEN 1 ELSE 0 END AS true_npa,
       CASE
         WHEN f.loan_id IS NULL AND r.loan_id IS NULL AND d.borrower_npa_flag=0 THEN 'AGREEMENT_NOT_NPA'
         WHEN f.loan_id IS NOT NULL AND r.loan_id IS NOT NULL AND d.borrower_npa_flag=1 THEN 'AGREEMENT_NPA'
         WHEN d.borrower_npa_flag=1 AND f.loan_id IS NULL AND r.loan_id IS NOT NULL THEN 'FINANCE_OMISSION'
         WHEN d.borrower_npa_flag=1 AND f.loan_id IS NOT NULL AND r.loan_id IS NULL THEN 'RISK_OMISSION'
         WHEN d.borrower_npa_flag=0 AND f.loan_id IS NOT NULL AND r.loan_id IS NULL THEN 'FINANCE_FALSE_POSITIVE'
         WHEN d.borrower_npa_flag=0 AND f.loan_id IS NULL AND r.loan_id IS NOT NULL THEN 'RISK_FALSE_POSITIVE'
         WHEN d.borrower_npa_flag=1 AND f.loan_id IS NULL AND r.loan_id IS NULL THEN 'BOTH_OMIT_TRUE_NPA'
         ELSE 'BOTH_REPORT_NPA_BUT_TRUE_NOT_NPA'
       END AS reconciliation_reason,
       ROUND(l.outstanding_principal * (CASE WHEN d.borrower_npa_flag=1 THEN 1 ELSE 0 END),2) AS true_npa_rupees,
       ROUND(CASE WHEN f.asset_class='NPA' THEN COALESCE(f.outstanding_principal,0) ELSE 0 END,2) AS finance_report_rupees,
       ROUND(CASE WHEN r.asset_class='NPA' THEN COALESCE(r.outstanding_principal,0) ELSE 0 END,2) AS risk_report_rupees,
       ROUND(l.outstanding_principal * (CASE WHEN d.borrower_npa_flag=1 THEN 1 ELSE 0 END)
             - CASE WHEN f.asset_class='NPA' THEN COALESCE(f.outstanding_principal,0) ELSE 0 END,2) AS true_minus_finance_rupees,
       ROUND(l.outstanding_principal * (CASE WHEN d.borrower_npa_flag=1 THEN 1 ELSE 0 END)
             - CASE WHEN r.asset_class='NPA' THEN COALESCE(r.outstanding_principal,0) ELSE 0 END,2) AS true_minus_risk_rupees
FROM loan_stage1_validation l
JOIN stage2_loan_dpd d ON d.loan_id=l.loan_id AND d.snapshot_date='2026-10-31'
LEFT JOIN finance_npa_oct2026 f ON f.loan_id=l.loan_id
LEFT JOIN risk_npa_oct2026 r ON r.loan_id=l.loan_id;
ALTER TABLE stage2_npa_reconciliation ADD PRIMARY KEY (loan_id);

CREATE TABLE stage2_npa_bridge_summary AS
SELECT 'Finance reported' AS bridge_step,
       ROUND(SUM(finance_report_rupees),2) AS npa_rupees,
       COUNT(CASE WHEN finance_included=1 THEN 1 END) AS loan_count
FROM stage2_npa_reconciliation
UNION ALL
SELECT 'True clean DPD + borrower rule', ROUND(SUM(true_npa_rupees),2),
       COUNT(CASE WHEN true_npa=1 THEN 1 END)
FROM stage2_npa_reconciliation
UNION ALL
SELECT 'Risk reported', ROUND(SUM(risk_report_rupees),2),
       COUNT(CASE WHEN risk_included=1 THEN 1 END)
FROM stage2_npa_reconciliation;

-- Each loan row supplies an auditable reconciliation to either department.
-- Ratio denominator is the Stage 1 clean October book (not number of loans).

-- 2.3: month-on-month balance movement and NPA leakage by key dimensions.
CREATE TABLE stage2_book_movement AS
SELECT snapshot_date, source_system, product_code, current_branch_ifsc,
       COUNT(*) AS loans,
       ROUND(SUM(outstanding_principal),2) AS outstanding_rupees,
       SUM(borrower_npa_flag=1) AS npa_loans,
       ROUND(SUM(CASE WHEN borrower_npa_flag=1 THEN outstanding_principal ELSE 0 END),2) AS npa_rupees,
       ROUND(100 * SUM(CASE WHEN borrower_npa_flag=1 THEN outstanding_principal ELSE 0 END)
             / NULLIF(SUM(outstanding_principal),0),4) AS gross_npa_pct
FROM stage2_loan_dpd
GROUP BY snapshot_date, source_system, product_code, current_branch_ifsc;

CREATE TABLE stage2_channel_cohort_risk AS
SELECT CASE WHEN l.sanction_date IS NULL THEN 'UNKNOWN_DATE'
            WHEN DAYOFMONTH(l.sanction_date) >= DAYOFMONTH(LAST_DAY(l.sanction_date))-4 THEN 'LAST_5_DAYS'
            ELSE 'EARLIER_IN_MONTH' END AS sanction_timing,
       COALESCE(raw.sourcing_channel,'UNKNOWN') AS sourcing_channel,
       COUNT(*) AS loans,
       ROUND(SUM(l.outstanding_principal),2) AS outstanding_rupees,
       SUM(d.borrower_npa_flag=1) AS npa_loans,
       ROUND(SUM(CASE WHEN d.borrower_npa_flag=1 THEN l.outstanding_principal ELSE 0 END),2) AS npa_rupees,
       ROUND(100*SUM(CASE WHEN d.borrower_npa_flag=1 THEN l.outstanding_principal ELSE 0 END)
             / NULLIF(SUM(l.outstanding_principal),0),4) AS gross_npa_pct,
       ROUND(100*SUM(d.borrower_category IN ('SMA-1','SMA-2'))/NULLIF(COUNT(*),0),2) AS early_warning_loan_pct
FROM loan_stage1_validation l
JOIN loan_accounts_clean raw ON raw.loan_id=l.loan_id
JOIN stage2_loan_dpd d ON d.loan_id=l.loan_id AND d.snapshot_date='2026-10-31'
GROUP BY sanction_timing, COALESCE(raw.sourcing_channel,'UNKNOWN');

CREATE TABLE stage2_branch_product_risk AS
SELECT 'BRANCH' AS dimension_type, COALESCE(b.branch_name,'UNRESOLVED') AS dimension_name,
       d.current_branch_ifsc, NULL AS product_code,
       COUNT(*) AS loans, ROUND(SUM(d.outstanding_principal),2) AS outstanding_rupees,
       SUM(d.borrower_npa_flag=1) AS npa_loans,
       ROUND(SUM(CASE WHEN d.borrower_npa_flag=1 THEN d.outstanding_principal ELSE 0 END),2) AS npa_rupees,
       ROUND(100*SUM(CASE WHEN d.borrower_npa_flag=1 THEN d.outstanding_principal ELSE 0 END)
         / NULLIF(SUM(d.outstanding_principal),0),4) AS gross_npa_pct,
       SUM(d.borrower_category IN ('SMA-1','SMA-2')) AS sma1_sma2_loans
FROM stage2_loan_dpd d
LEFT JOIN branches b ON b.ifsc=d.current_branch_ifsc
WHERE d.snapshot_date='2026-10-31'
GROUP BY b.branch_name,d.current_branch_ifsc
UNION ALL
SELECT 'PRODUCT', COALESCE(p.product_name,d.product_code), NULL, d.product_code,
       COUNT(*), ROUND(SUM(d.outstanding_principal),2),
       SUM(d.borrower_npa_flag=1),
       ROUND(SUM(CASE WHEN d.borrower_npa_flag=1 THEN d.outstanding_principal ELSE 0 END),2),
       ROUND(100*SUM(CASE WHEN d.borrower_npa_flag=1 THEN d.outstanding_principal ELSE 0 END)
         / NULLIF(SUM(d.outstanding_principal),0),4),
       SUM(d.borrower_category IN ('SMA-1','SMA-2'))
FROM stage2_loan_dpd d
LEFT JOIN products p ON p.product_code=d.product_code
WHERE d.snapshot_date='2026-10-31'
GROUP BY p.product_name,d.product_code;

-- 2.4: loan and borrower watchlist. Individual DPD is included alongside the
-- RBI borrower category so the underlying loan-level lateness remains visible.
CREATE TABLE stage2_watchlist_loans AS
SELECT d.loan_id, d.borrower_id, c.customer_name_clean AS borrower_name,
       d.source_system, d.product_code, d.current_branch_ifsc,
       b.branch_name, d.sourcing_channel, d.individual_dpd,
       d.individual_category, d.borrower_category, d.outstanding_principal,
       l.sanction_date, l.first_emi_date, l.terms_status,
       CASE WHEN d.borrower_npa_flag=1 THEN 'NPA'
            WHEN d.borrower_category='SMA-2' THEN 'SMA-2'
            WHEN d.borrower_category='SMA-1' THEN 'SMA-1'
            WHEN d.borrower_category='SMA-0' THEN 'SMA-0'
            ELSE 'STANDARD' END AS watch_priority
FROM stage2_loan_dpd d
LEFT JOIN loan_stage1_validation l ON l.loan_id=d.loan_id
LEFT JOIN customer_clean c ON c.customer_id=l.customer_id
LEFT JOIN branches b ON b.ifsc=d.current_branch_ifsc
WHERE d.snapshot_date='2026-10-31'
  AND (d.borrower_npa_flag=1 OR d.borrower_category IN ('SMA-1','SMA-2'));
ALTER TABLE stage2_watchlist_loans ADD PRIMARY KEY (loan_id);

-- Collection efficiency May-Oct 2026. Receipts are allocated FIFO across all
-- scheduled dues by each month end; current-month collections are the amount
-- allocated to instalments due in that month, not all cash received in-month.
CREATE TABLE stage2_branch_collection_efficiency AS
WITH months AS (
  SELECT DATE('2026-05-01') AS month_start UNION ALL
  SELECT DATE('2026-06-01') UNION ALL SELECT DATE('2026-07-01')
  UNION ALL SELECT DATE('2026-08-01') UNION ALL SELECT DATE('2026-09-01')
  UNION ALL SELECT DATE('2026-10-01')
), month_end AS (
  SELECT month_start, LAST_DAY(month_start) AS month_end FROM months
), loan_month_paid AS (
  SELECT m.month_end, r.loan_id, SUM(r.amount) AS paid_by_month_end
  FROM month_end m JOIN repayments r ON r.payment_date<=m.month_end
    AND r.payment_status='SUCCESS'
    AND NOT EXISTS (SELECT 1 FROM repayments rev WHERE rev.reversal_of=r.payment_id
      AND rev.payment_status='REVERSED' AND rev.payment_date<=m.month_end)
  GROUP BY m.month_end,r.loan_id
), due_running AS (
  SELECT e.loan_id,e.instalment_no,e.due_date,e.emi_due,
         SUM(e.emi_due) OVER (PARTITION BY e.loan_id ORDER BY e.due_date,e.instalment_no
            ROWS UNBOUNDED PRECEDING) AS cum_due,
         SUM(e.emi_due) OVER (PARTITION BY e.loan_id ORDER BY e.due_date,e.instalment_no
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_cum_due
  FROM emi_schedule e
), branch_month AS (
  SELECT me.month_start,lb.current_branch_ifsc,e.loan_id,e.emi_due,
         COALESCE(p.paid_by_month_end,0) AS paid_by_month_end,
         COALESCE(e.prior_cum_due,0) AS prior_cum_due,
         e.cum_due
  FROM month_end me
  JOIN due_running e ON e.due_date BETWEEN me.month_start AND me.month_end
  JOIN loan_branch_clean lb ON lb.loan_id=e.loan_id
  LEFT JOIN loan_month_paid p ON p.loan_id=e.loan_id AND p.month_end=me.month_end
)
SELECT bm.month_start, bm.current_branch_ifsc, b.branch_name,
       COUNT(DISTINCT bm.loan_id) AS loans_with_dues,
       ROUND(SUM(bm.emi_due),2) AS instalments_due_rupees,
       ROUND(SUM(LEAST(bm.emi_due,GREATEST(0,bm.paid_by_month_end-bm.prior_cum_due))),2)
         AS amount_collected_against_month_dues_rupees,
       ROUND(100*SUM(LEAST(bm.emi_due,GREATEST(0,bm.paid_by_month_end-bm.prior_cum_due)))
         / NULLIF(SUM(bm.emi_due),0),2) AS collection_efficiency_pct
FROM branch_month bm LEFT JOIN branches b ON b.ifsc=bm.current_branch_ifsc
GROUP BY bm.month_start,bm.current_branch_ifsc,b.branch_name;

-- RESULT SETS TO EXPORT AS CSV (set Workbench row limit to Don't Limit first).
-- Export each result grid separately using its suggested filename.

-- stage2_loan_dpd.csv (all loans x both dates)
SELECT * FROM stage2_loan_dpd ORDER BY snapshot_date,loan_id;

-- stage2_npa_bridge_summary.csv
SELECT bridge_step,npa_rupees,loan_count,
       ROUND(100*npa_rupees/(SELECT SUM(outstanding_principal) FROM loan_stage1_validation),4) AS gross_npa_pct
FROM stage2_npa_bridge_summary;

-- stage2_npa_reconciliation.csv (loan-by-loan rupee bridge)
SELECT * FROM stage2_npa_reconciliation ORDER BY loan_id;

-- stage2_book_movement.csv (compare Sep and Oct)
SELECT * FROM stage2_book_movement ORDER BY snapshot_date,source_system,product_code,current_branch_ifsc;

-- stage2_channel_cohort_risk.csv
SELECT * FROM stage2_channel_cohort_risk ORDER BY sanction_timing,sourcing_channel;

-- stage2_branch_product_risk.csv
SELECT * FROM stage2_branch_product_risk ORDER BY dimension_type,npa_rupees DESC;

-- stage2_watchlist_loans.csv
SELECT * FROM stage2_watchlist_loans ORDER BY FIELD(watch_priority,'NPA','SMA-2','SMA-1','SMA-0'),outstanding_principal DESC;

-- stage2_branch_collection_efficiency.csv (each branch, each of six months)
SELECT * FROM stage2_branch_collection_efficiency ORDER BY current_branch_ifsc,month_start;

-- Control totals and data-quality guardrails.
SELECT snapshot_date, borrower_category, COUNT(*) AS loans,
       ROUND(SUM(outstanding_principal),2) AS outstanding_rupees
FROM stage2_loan_dpd GROUP BY snapshot_date,borrower_category ORDER BY snapshot_date,borrower_category;

SELECT COUNT(*) AS clean_loans,
       SUM(outstanding_principal) AS clean_book_rupees,
       (SELECT SUM(true_npa_rupees) FROM stage2_npa_reconciliation) AS true_npa_rupees,
       ROUND(100*(SELECT SUM(true_npa_rupees) FROM stage2_npa_reconciliation)/SUM(outstanding_principal),4) AS true_gross_npa_pct
FROM loan_stage1_validation;
