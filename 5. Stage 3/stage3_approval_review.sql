USE meridian_crest_bank;

-- Export all approved loans with their officer and product delegation context.
-- Save the result as stage2_approval_review.csv for the Approval_Limits panel.
SELECT
    l.loan_id,
    l.borrower_id,
    l.source_system,
    l.product_code,
    l.current_branch_ifsc,
    l.branch_resolution,
    a.sourcing_channel,
    a.sanctioning_officer_id AS officer_id,
    o.officer_name,
    o.grade AS officer_grade,
    a.sanction_date,
    a.sanction_amount
FROM loan_stage1_validation AS l
LEFT JOIN loan_accounts_clean AS a
    ON a.loan_id = l.loan_id
LEFT JOIN officers AS o
    ON o.officer_id = a.sanctioning_officer_id
ORDER BY l.current_branch_ifsc, l.loan_id;
