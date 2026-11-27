# Project Ekatra: Meridian Crest Bank Loan Case

## What this project does

This is a fictional bank-merger case study. Meridian Crest Bank and Pavanpur Urban Co-operative Bank have combined loan data, but Finance and Risk report different bad-loan totals. The project uses MySQL to check and analyse the data, then Excel to present a Board recommendation.

### Short explanation for faculty

> “We built the database, checked and cleaned the source files, and recalculated how late each loan was from its EMI schedule and payment history. We applied the borrower-level NPA rule, then reconciled the result against Finance and Risk. The October book has 8,266 loans and INR 9,745.14 million outstanding. True NPA exposure is INR 361.84 million, or 3.71%. Finance is low at 3.08%; Risk is high at 4.42%. We used those findings to recommend a tested recovery and lending-control pilot.”

The case and its data are simulated. The key principle is traceability: every Board figure should tie back to a Stage 2 result and a documented rule.

## Key terms

- **EMI:** scheduled monthly loan payment.
- **DPD:** days past due, measured from the oldest EMI that is not fully paid.
- **SMA-0 / SMA-1 / SMA-2:** warning bands for 1–30, 31–60 and 61–90 days past due.
- **NPA:** over 90 days past due in this case.
- **Borrower-level rule:** if one loan of a linked borrower is NPA, all loans of that borrower are reported as NPA.
- **Gross NPA ratio:** NPA outstanding rupees divided by all outstanding loan rupees.
- **FIFO:** payments clear the oldest unpaid EMI first.
- **Delegation limit:** the maximum single loan an officer grade may approve for a product.

## What we did

### Stage 0 — create the database

[`2. Stage 0/stage0_create_database.sql`](2.%20Stage%200/stage0_create_database.sql) creates the `meridian_crest_bank` schema and 18 raw tables from the data dictionary. Raw source values are preserved; cleaning happens in separate tables.

### Stage 1 — check and clean the data

The combined build is [`3. Stage 1/meridian_crest_stage0_stage1.sql`](3.%20Stage%201/meridian_crest_stage0_stage1.sql). It creates the tables, loads the source CSVs, checks the delivery manifest and warehouse, builds clean customer/loan tables, and records validation results.

Main rules: choose the latest loan version by load timestamp and record ID; normalize dates and money; check customer identity, branch mapping, EMI terms and dates, disbursements, borrower age and Gold Loan LTV. PAN/DOB/mobile evidence is used for identity links; weak matches are refused instead of guessed. Old branch codes are normalized and closed branches are mapped to successor branches where the evidence allows it. Problems are logged and corrected or flagged, not silently deleted.

The exported quality log has 8,192 issue entries. These are findings, not 8,192 bad loans; one loan or customer can have multiple entries, and some entries record successful corrections. Common findings include 3,996 nonstandard amount strings, 1,973 EMI-term mismatches, 712 closed-branch reassignments and 350 invalid PANs. Two loans absent from the account extract were reconstructed from CBS/Finance data; their original sanction terms remain unavailable.

### Stage 2 — calculate delinquency and reconcile reports

[`4. Stage 2/stage2_analysis.sql`](4.%20Stage%202/stage2_analysis.sql) uses the clean Stage 1 tables and writes the CSV results in `4. Stage 2`.

For each September and October month-end, the SQL counts successful payments, removes a payment from the balance on/after a matching reversal, and allocates paid amounts FIFO to EMIs. The first EMI not covered by cumulative payments is the oldest unpaid. DPD is inclusive of the due date: `DATEDIFF(snapshot date, oldest unpaid due date) + 1`. If there is no overdue EMI, the loan is Standard; 1–30 DPD is SMA-0, 31–60 SMA-1, 61–90 SMA-2, and more than 90 is NPA. It then applies the borrower-level NPA rule. This independently tests the Finance and Risk labels.

| Measure | Sep 30, 2026 | Oct 31, 2026 |
|---|---:|---:|
| Loans / total outstanding | 8,266 / INR 9,745.14m | 8,266 / INR 9,745.14m |
| NPA loans | 490 | 529 |
| NPA exposure | INR 351.92m | INR 361.84m |
| Gross NPA ratio | 3.61% | 3.71% |

The NPA balance rose INR 9.92m and 39 loans month over month. October categories: 6,429 Standard, 1,105 SMA-0, 151 SMA-1, 52 SMA-2 and 529 NPA. The ratio is based on rupees, not loan counts. Finance labelled 413 loans NPA; Risk labelled 591; the clean borrower-level result is 529.

#### Finance-to-truth-to-Risk bridge

Do not average the departmental rates. Their reported populations and balances differ. The clean result is recalculated from payment history, borrower links and clean loan balances.

| Bridge step | Adjustment | Running total |
|---|---:|---:|
| Finance reported (3.08%) | — | INR 300.212m |
| Add true NPAs Finance omitted | +INR 64.706m | INR 364.918m |
| Remove Finance false positives | -INR 3.083m | **INR 361.835m true (3.71%)** |
| Remove true NPAs Risk omitted | -INR 0.468m | INR 361.368m |
| Add Risk false positives | +INR 69.366m | **INR 430.734m Risk (4.42%)** |

Finance's net correction is +INR 61.623m. Truth-to-Risk is +INR 68.899m. Finance is low because omitted true NPA money is greater than its false positives. Risk is high because its false-positive amount is much greater than the true NPA money it omitted.

The eight Stage 2 CSVs serve different purposes: `stage2_loan_dpd.csv` has each loan at both snapshots; `stage2_npa_bridge_summary.csv` has the three headline totals; `stage2_npa_reconciliation.csv` shows the department flags and rupee differences loan by loan; `stage2_book_movement.csv` compares balances by month, bank, product and branch; `stage2_channel_cohort_risk.csv` compares sanction timing and channel; `stage2_branch_product_risk.csv` shows concentrations; `stage2_watchlist_loans.csv` lists NPA and early-warning loans; and `stage2_branch_collection_efficiency.csv` gives each branch's efficiency for each month May–October. Collection efficiency is collections allocated to that month's scheduled instalments divided by instalments due that month.

Other useful findings:

- Personal Loans have the highest product NPA ratio: 11.39% (INR 101.51m). Home Loans have the highest NPA balance: INR 136.69m, with a 2.49% rate. Rate and total exposure are different measures.
- Largest branch exposures include Belagavi Station Road (INR 32.08m), Bailhongal Pavanpur (INR 26.11m) and Dharwad Station Road (INR 25.61m).
- Average branch collection efficiency declined from 82.29% in May to 79.41% in October. The detailed CSV has each branch and month; these averages are unweighted across branches.
- Last-five-day sanctions have higher NPA rates in both channels: Branch 4.47% vs 3.25% earlier; Digital Partner 8.13% vs 5.89%. Digital samples are small, so this is a warning association, not proof of cause.

### Stage 3 — make a Board pack

[`5. Stage 3/stage3_board_pack.xlsx`](5.%20Stage%203/stage3_board_pack.xlsx) contains the dashboard, model sheets, Stage 2 data, reference data, and loan-level approval review. Open it in Excel and allow formulas to recalculate. Blue dashboard cells filter by product, source bank, channel and region.

- **Provision panel:** base estimate INR 111.66m. The editable SMA-2 stress assumes a share of current SMA-2 balances worsens; at 25%, estimated additional provision is INR 2.37m. This is a proxy because the model does not include loan-level collateral flags: HL/LAP are treated as secured, other products as unsecured. Validate collateral before booking.
- **Approval panel:** compares original sanctioned amount with the supplied limit for the officer grade and product. It found 40 over-limit loans (32 PL, 3 LAP, 3 vehicle, 2 MSME), with INR 37.77m sanctioned and INR 16.27m above the individual limits. Another 112 are unclassified: 110 have no matched officer grade and two reconstructed loans lack original account terms. They are marked for review, not treated as compliant. Detail is in `stage3_approval_review.csv` and the workbook's `Approval_Review` sheet.
- **Movement/age panel:** compares September and October and summarizes watchlist loans by loan age. The age figures describe watchlist loans, not the full book.
- **NPA bridge panel:** uses loan-level inclusion flags and amounts. It does not rely on the `reconciliation_reason` text field.

Stage 2 exports do not include approval amount or officer grade. The approval review therefore supplements them with the latest Stage 1 account version, officer records and the supplied delegation matrix. The 25-officer recommendation is specific: 15 focus on the six largest NPA concentrations (Belagavi Station Road, Bailhongal Pavanpur, Dharwad Station Road, Chikkodi Pavanpur, Kalghatgi Court Circle and Mudhol Pavanpur); 6 support early intervention in the three weakest Sep/Oct collection locations (Chikkodi Pavanpur, Chikkodi Main Road and Belagavi Pavanpur); 4 form a central borrower/payment-reconciliation team. Redeploy staff where possible. For Bailhongal Pavanpur (INR 26.11m NPA; 70.72% collection efficiency) and Chikkodi Pavanpur (INR 16.38m; 67.14%), the note proposes temporary second-signature review on high-risk products and exceptions, not a blanket lending freeze.

The pilot should run 60 days. Compare 30+ DPD inflows, cure rates, approval exceptions and customer turnaround against matched branches, accounting for product mix and opening delinquency. Redesign or stop if risk-adjusted results do not improve or customer turnaround worsens. Cost is `25 × Finance-approved loaded monthly officer cost × 2 months + field travel/allowances`; the case supplies no pay/travel rates, so Finance must fill them in before approving added spend.

By April 2027, fix canonical borrower/loan/branch IDs, capture sanction amount and officer grade, capture collateral/security, correct payment reversal and FIFO allocation, and enforce source/channel lineage. Test with monthly reconciliation of all originations and independent samples. Data fixes are incomplete if exceptions remain unexplained. This is a case recommendation, not a claim that the underlying data gives exact salary or collateral values.

The one-page outputs are [`stage3_dashboard.pdf`](5.%20Stage%203/stage3_dashboard.pdf) and [`stage3_board_recommendation.pdf`](5.%20Stage%203/stage3_board_recommendation.pdf). The board pack is a decision aid: the provision is a proxy, the cohort result is association rather than cause, and 112 approval records are unresolved. Say these limits clearly if asked.

## How to explain it in five minutes

1. State the problem: one loanbook, Finance at 3.08%, Risk at 4.42%.
2. Explain why trust comes first: verify what arrived, choose a documented clean version, log problems.
3. Explain DPD simply: successful unreversed payments clear the oldest EMI first; partial payment does not clear it.
4. Give the clean answer and bridge: INR 361.84m / 529 loans / 3.71%; Finance is low, Risk is high for different reasons.
5. Show where risk sits: high Personal Loan rate, large Home Loan balance, branch concentrations, and the late-month signal with a small-sample caveat.
6. Finish with the Board actions: recovery pilot, measured lending controls, 40 approval exceptions, 112 unresolved records, and April 2027 data fixes.

Likely questions:

- **Why not average the two rates?** Because they classify different loans and use different balances. The answer is recalculated loan by loan.
- **Why use rupees instead of loan counts?** A large loan carries more exposure than a small loan; the gross ratio measures outstanding money at risk.
- **Is every over-limit sanction misconduct?** No. It is an exception to investigate against the approval trail; the data alone does not establish intent.
- **Is the provision exact?** No. It is a proxy until collateral and classifications are validated.
- **What could disprove the pilot?** No improvement in risk-adjusted 30+ DPD inflows/cures versus matched branches, or worse customer turnaround after 60 days.

Do not invent an initial Stage 2 estimate: the reflection note says none was recorded before analysis. Also distinguish cohort association from causation. For approval checks, an above-limit flag is a reason to inspect the approval authority trail; the data alone does not prove misconduct.

## How to run it

Requirements: MySQL Server, MySQL Workbench, and the supplied `2. Stage 0/Meridian_Crest_Bank_Data_Pack` folder. Workbench must allow `LOAD DATA LOCAL INFILE` (`OPT_LOCAL_INFILE=1`). If the project is in a different folder, update the CSV paths in the SQL scripts.

1. Recommended: open and run `3. Stage 1/meridian_crest_stage0_stage1.sql`. It runs Stage 0 and Stage 1 together. Do not also run the individual setup scripts in the same pass.
2. Open and run `4. Stage 2/stage2_analysis.sql` in the same schema after Stage 1 completes. It recreates Stage 2 analysis tables.
3. Set Workbench's result limit to **Don't Limit**. Export each of the eight result grids as CSV to `4. Stage 2`, keeping headers and the filenames already used there. Check for 16,532 rows in the two-snapshot DPD export and 8,266 rows in the NPA reconciliation export.
4. Open the Stage 3 workbook in Excel and allow recalculation. The supplied CSVs are already in the project, so running the SQL is not necessary just to view the board pack.

The standalone scripts are `2. Stage 0/stage0_create_database.sql`, `2. Stage 0/stage1_load_csvs.sql`, `3. Stage 1/stage1_initial_checks.sql`, `3. Stage 1/stage1_clean_core.sql` and `3. Stage 1/stage1_business_validation.sql`.
