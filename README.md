# Project Ekatra — Meridian Crest Bank Loan Data Case

## What this project is

This is a MySQL and Excel case study about a fictional bank merger. Meridian Crest Bank acquired Pavanpur Urban Co-operative Bank. Their loan files came from two core banking systems and were copied into a reporting warehouse. Finance and Risk then reported different bad-loan rates for the same Hubballi Zone portfolio.

The project follows the full data journey:

1. Create a database that can hold the bank's files.
2. Load, check and clean those files without hiding problems.
3. Recalculate loan delinquency and reconcile Finance and Risk in rupees.
4. Turn the results into an Excel model, dashboard and Board recommendation.

The bank and the data are simulated for the case. This is not a report about a real bank.

## The story to explain to faculty

> “The case asked whether the Board could trust two different NPA numbers. We built the raw MySQL structure, loaded and checked the two banks' data, cleaned it with traceable rules, calculated DPD from EMI schedules and successful payments, and applied the borrower-level NPA rule. The clean October loanbook has 8,266 loans and INR 9,745.14 million outstanding. The defensible NPA result is INR 361.84 million, or 3.71%. Finance was too low at 3.08%; Risk was too high at 4.42%. We then showed the rupee corrections, identified concentrations and approval-limit exceptions, and recommended a tested 60-day recovery and approval-control pilot.”

Say **why** each step is needed, not just the software used. The key idea is traceability: every dashboard number should connect to a Stage 2 result, which connects to a SQL calculation, which connects to the source data.

## Banking words in plain English

- **Loan principal / outstanding:** the money the borrower still owes, before interest not yet due.
- **EMI:** the scheduled monthly instalment.
- **DPD:** days past due. We use the age of the oldest EMI that has not been fully paid.
- **SMA-0 / SMA-1 / SMA-2:** progressively later payment warnings. In this case: 1–30, 31–60 and 61–90 days past due.
- **NPA:** in this case, more than 90 days past due. The bank reports NPA in rupees, not by counting how many loans are late.
- **Borrower-level rule:** when one loan of a linked borrower is an NPA, all of that borrower's loans are reported as NPAs. That is why correct customer identity matters.
- **Gross NPA ratio:** outstanding rupees in NPA loans divided by outstanding rupees in the whole loanbook.
- **FIFO payment allocation:** first in, first out. A payment clears the oldest unpaid EMI first.
- **Provision:** an amount the bank sets aside against possible loan losses. The Stage 3 workbook's amount is an estimate and has a collateral limitation described below.
- **Delegation limit:** the largest single loan an officer of a given grade may approve for a given product.

## What we did in each stage

### Stage 0 — database structure

`2. Stage 0/stage0_create_database.sql` creates the `meridian_crest_bank` schema and the 18 raw tables specified by the data dictionary. Columns that arrive as messy text are kept as text in raw tables; this preserves what the source system actually sent. The next stages add clean tables instead of silently changing the raw data.

The 18 tables cover reference data, customers, accounts, disbursements, collateral, EMI schedules, payment attempts, auto-debit mandates, Finance/Risk reports, the core-banking snapshot, the warehouse snapshot and the delivery manifest.

### Stage 1 — completeness, cleaning and validation

The combined script `3. Stage 1/meridian_crest_stage0_stage1.sql` runs Stage 0 and Stage 1 together. The smaller scripts are available when you want to see each part separately.

We compare the files loaded into MySQL with the delivery manifest, compare the core system snapshot with the warehouse, and record data-quality findings. Clean tables keep the source tables intact. Important rules include:

- Keep the latest loan-account version by load timestamp, then highest record ID.
- Normalize currency strings and dates before using them in calculations.
- Validate PAN and mobile formats and make customer identity links only when the available evidence supports a match. Record accepted and refused legacy-ID matches.
- Normalize old branch codes and move loans from closed branches to their declared successor where a successor is available.
- Check EMI terms, first EMI date, total disbursements against sanctioned amount, borrower age at maturity and Gold Loan LTV.
- Preserve questionable loans and record the issue, rule, affected row and rupees in `data_quality_log`; do not delete a loan just because a control failed.
- Recover the two loan IDs missing from the loan-account extract using the CBS snapshot and Finance customer ID. Their original sanction terms remain missing, so they are explicitly provisional and cannot be treated as normal approvals.

The exported Stage 1 log contains **8,192 issue entries**. Entries can describe different issues on the same loan or customer, so this is not 8,192 bad loans. The most common recorded findings were nonstandard amount formats (3,996), EMI-term mismatches (1,973), closed-branch reassignment (712), invalid PAN (350), accepted legacy identity links (309), duplicate valid PAN groups (294), and borrowers over age 70 at maturity (191). An issue entry can be a successful correction or a warning, not necessarily an unresolved defect.

### Stage 2 — calculate the loanbook risk

`4. Stage 2/stage2_analysis.sql` uses the Stage 1 clean tables. It rebuilds September and October month-end results and exports eight CSV result sets. Its payment policy is explicit:

1. Count only `SUCCESS` repayments.
2. If a successful payment is later reversed, stop counting it from the reversal date onward.
3. Compare cumulative payments by the snapshot date with cumulative EMI amounts due.
4. The first EMI beyond the cumulative amount paid is the oldest unpaid EMI. A partial EMI payment does not clear it.
5. DPD is the number of days from that due date through the snapshot date, inclusive.
6. Apply the RBI DPD category to each loan, then apply the borrower-level NPA rule to all loans linked to the same borrower.

This is stronger than trusting the labels in the Finance or Risk spreadsheet: it independently reconstructs delinquency from the contract schedule and payment history.

#### Main Stage 2 results

| Measure | September 30, 2026 | October 31, 2026 |
|---|---:|---:|
| Clean loans | 8,266 | 8,266 |
| Outstanding book | INR 9,745.14m | INR 9,745.14m |
| NPA loans | 490 | 529 |
| NPA exposure | INR 351.92m | INR 361.84m |
| Gross NPA ratio | 3.61% | 3.71% |

October rose by 39 NPA loans and INR 9.92m of NPA exposure month over month. The October borrower-category counts are 6,429 Standard, 1,105 SMA-0, 151 SMA-1, 52 SMA-2 and 529 NPA. Category totals are loan counts; the gross NPA percentage uses rupees.

#### Why Finance and Risk disagree

Use this bridge when presenting. Do **not** average the two departmental percentages. The clean calculation is the independent middle value, based on the payments, schedules, borrower links and clean outstanding balance.

| Step | Amount | Running total |
|---|---:|---:|
| Finance reported | — | INR 300.212m (3.08%) |
| Add true NPAs Finance omitted | +INR 64.706m | INR 364.918m |
| Remove Finance false positives | -INR 3.083m | INR 361.835m true NPA (3.71%) |
| Remove true NPAs Risk omitted | -INR 0.468m | INR 361.368m |
| Add Risk false positives | +INR 69.366m | INR 430.734m Risk (4.42%) |

The finance-to-truth net correction is **+INR 61.623m**. Truth-to-Risk is **+INR 68.899m**. Revaluation of loans that both the department and the clean calculation classify as NPA is zero in this dataset. The detailed loan-level source flags and amounts are in `stage2_npa_reconciliation.csv`.

A verbal explanation: Finance omitted more true NPA money than it incorrectly included, so its number is low. Risk's false-positive amount is much larger than the true NPA amount it missed, so its total is high.

#### Other risk signals

- Personal Loans have the highest product NPA ratio in the Stage 2 table: **11.39%** (INR 101.51m NPA). Home Loans have the largest product NPA balance: **INR 136.69m**, but a lower ratio of **2.49%**. A large balance and a high rate answer different questions.
- Belagavi Station Road has the largest branch NPA exposure among the first-ranked branches at **INR 32.08m**. Bailhongal Pavanpur is **INR 26.11m**; Dharwad Station Road is **INR 25.61m**.
- Average branch collection efficiency in the six-month output declined from **82.29% in May** to **79.41% in October**. The CSV contains each branch/month result; the average quoted here is an unweighted average of branch percentages.
- Loans sanctioned in the last five days of the month have higher NPA ratios than earlier loans in both channels: Branch 4.47% versus 3.25%; Digital Partner 8.13% versus 5.89%. The digital samples are small (180 late-month and 299 earlier loans), so this is a warning association, not proof that the channel or timing caused defaults.
- Watchlist aging is calculated on the watchlist population, not the whole healthy-and-unhealthy loanbook. October watchlist NPA balances by loan age were INR 31.98m (0–12 months), INR 148.91m (13–24 months) and INR 180.94m (25–36 months).

The Stage 2 CSVs are `stage2_loan_dpd.csv`, `stage2_npa_bridge_summary.csv`, `stage2_npa_reconciliation.csv`, `stage2_book_movement.csv`, `stage2_channel_cohort_risk.csv`, `stage2_branch_product_risk.csv`, `stage2_watchlist_loans.csv` and `stage2_branch_collection_efficiency.csv`.

### Stage 3 — decision model and Board pack

The Excel file `5. Stage 3/stage3_board_pack.xlsx` contains the dashboard, model sheets, Stage 2 input tabs and RBI/delegation/branch reference tabs. Excel recalculates formulas when the file opens. On the dashboard, the blue cells are filters for product, source bank, sourcing channel and region. Change them to focus the applicable current-book panels.

- **Panel 1 — provision stress:** estimates the base provision from the supplied RBI rates. Cell B10 is the editable share of SMA-2 assumed to worsen; D10 shows the incremental provision. The current 25% scenario adds about INR 2.37m to the INR 111.66m base estimate.
- **Provision limitation:** the permitted Stage 2 exports do not include loan-level collateral flags. For the estimate, HL/LAP are treated as secured and other products as unsecured. It is a transparent proxy, not a booked provision; validate against collateral records before accounting.
- **Panel 2 — risk and approvals:** shows product and branch concentrations and the delegation review. The approval CSV was built from the October loanbook IDs, the latest Stage 1 loan-account version rule, officer grades and the supplied delegation matrix. This is supplemental Stage 0/1 source data because the Stage 2 CSVs do not contain officer grade and sanctioned amount.
- **Approval results:** 40 loans exceed the matched officer-grade/product limit: 32 Personal Loans, 3 LAP, 3 Vehicle Loans and 2 MSME loans. Their total sanctioned amount is INR 37.77m and the total amount above the individual limits is INR 16.27m. Another 112 cannot be classified: 110 have no matched officer grade and 2 reconstructed loans have no original account terms. Those 112 are marked for review, not treated as compliant. See `stage3_approval_review.csv` and the `Approval_Review` sheet.
- **Panel 3 — movement and age:** compares September and October and shows watchlist age bands. Age results apply to watchlist loans only.
- **Panel 4 — department bridge:** shows a loan-level, filter-aware bridge from Finance to the clean DPD truth and then to Risk. The bridge uses the inclusion flags and rupee values, not the `reconciliation_reason` text field.
- The one-page PDF dashboard is `stage3_dashboard.pdf`; the one-page decision note is `stage3_board_recommendation.pdf`.

The recommendation proposes a 60-day pilot for 25 recovery officers: 15 focused on major NPA concentrations, 6 on early SMA-2 intervention in weak-collection locations, and 4 on borrower-level case and payment reconciliation. Bailhongal Pavanpur and Chikkodi Pavanpur receive temporary second-signature review for high-risk products and exceptions, not a blanket lending freeze. The note gives a control-group test, affected people and a cost formula. Salary/travel rates were not supplied, so Finance must fill the rate before authorizing incremental spend.

Data fixes target April 2027 readiness: canonical borrower/loan/branch identifiers, captured sanction amount and officer grade, collateral/security fields, corrected payment reversals/FIFO allocation, and reliable source/channel lineage. Each fix should be tested by reconciliation and independent samples.

## How to present it tomorrow

A simple 5-minute order:

1. **The question (30 seconds):** “One bank merger, two departments, two NPA rates. Which rate should guide the Board?”
2. **Trust first (45 seconds):** explain raw tables, manifest checks, the latest-record rule, customer matching and the quality log. Emphasize that problems were recorded and corrected or flagged, not hidden.
3. **How DPD works (60 seconds):** explain successful unreversed payments, FIFO allocation, oldest unpaid EMI and inclusive DPD. Mention that partial payment does not reset the clock.
4. **The answer (60 seconds):** 8,266 loans, INR 9,745.14m total outstanding; October true NPA INR 361.84m / 529 loans = 3.71%. Show the rupee bridge and explain why Finance is low and Risk is high.
5. **What needs attention (45 seconds):** Personal Loans have the highest NPA rate; Home Loans the largest NPA balance. Mention branch concentrations and the late-month cohort as a signal, not a cause.
6. **What the Board should do (60 seconds):** explain the 25-officer pilot, second-signature control at selected branches, the 40 over-limit approvals and 112 unresolved records, then the falsification test and April 2027 data work.
7. **Close (10 seconds):** “The answer is testable because each number ties back to loan-level rows and explicit rules.”

### Likely faculty questions

**Why is the true percentage not the average of 3.08% and 4.42%?**  
Because the department totals are based on different included loans and reported balances. The independent rule-based calculation classifies each loan from EMI/payment history, applies borrower contagion and uses the clean outstanding balance. An average would have no accounting or classification basis.

**Why is NPA ratio in rupees, not number of loans?**  
Because the balance at risk matters. One INR 10m loan has ten times the principal exposure of one INR 1m loan, even though both count as one loan.

**Why can a current-paying car loan become NPA?**  
Under the case's borrower-level classification rule, if another loan of the same mapped borrower is NPA, all that borrower's loans are reported as NPA.

**What does “above the limit” mean?**  
Compare the original sanctioned amount of each loan with the maximum for that officer grade and product. It does not mean the current balance exceeds the limit. A finding means the approval needs an authority-trail review; it is not, by itself, proof of misconduct.

**Why are 112 approvals unresolved?**  
110 records do not have a matched officer grade, and two loans were reconstructed from CBS/Finance because their original loan-account rows were missing. Do not call these within-limit.

**Is INR 111.66m the exact RBI provision to book?**  
No. It is a model estimate using supplied rates and a product-based secured/unsecured proxy because Stage 2 did not export loan-level collateral flags. Finance/Risk must validate each loan's collateral and classification before posting.

**What would prove the recovery pilot wrong?**  
Compare 30+ DPD inflows, cures, approval exceptions and customer turnaround against matched control branches for 60 days. If risk-adjusted outcomes do not improve or customer turnaround worsens, redesign or stop the pilot.

**What did we not establish?**  
The cohort results show association, not causation; digital samples are relatively small. The approval panel has 112 unclassified cases. The provision is a proxy. The Stage 2 reflection also says no numerical estimate was recorded before analysis, so do not invent one after the fact.

## How to run the SQL and use the workbook

### Requirements

- MySQL Server and MySQL Workbench.
- The supplied `Meridian_Crest_Bank_Data_Pack` folder.
- Workbench connection permission for `LOAD DATA LOCAL INFILE` (the combined script calls this out as `OPT_LOCAL_INFILE=1`).
- Keep the data folder and SQL project together, or update the `LOAD DATA LOCAL INFILE` paths in the scripts to your local clone path.

### Run Stage 0 and Stage 1

Recommended: open `3. Stage 1/meridian_crest_stage0_stage1.sql` in Workbench and execute it as the combined Stage 0 + Stage 1 build. It recreates raw tables, loads the CSVs, builds clean tables and runs the validation summaries. It is repeatable but resets the raw/clean tables it owns.

If you want to run smaller pieces, use this order instead:

1. `2. Stage 0/stage0_create_database.sql`
2. `2. Stage 0/stage1_load_csvs.sql`
3. `3. Stage 1/stage1_initial_checks.sql`
4. `3. Stage 1/stage1_clean_core.sql`
5. `3. Stage 1/stage1_business_validation.sql`

Do not run both the combined script and the individual setup scripts in one pass; the combined file already contains them. Check that the scripts finish without red error icons in the Workbench Action Output.

### Run Stage 2 and export CSVs

1. Open `4. Stage 2/stage2_analysis.sql` after Stage 1 has finished in the same `meridian_crest_bank` schema.
2. Execute the full script. It recreates the Stage 2 analysis tables and ends with the export result queries.
3. Set the result limit dropdown to **Don't Limit** before exporting the full loan-level results.
4. For each result grid, use the grid's Export control and save as CSV with the exact filenames listed above into `4. Stage 2`.
5. Confirm the loan DPD CSV contains 16,532 data rows (8,266 loans × 2 snapshots) and the NPA reconciliation CSV contains 8,266 data rows. Keep the header row.

The current CSVs are already included in the project folder, so you do not need to rerun SQL merely to open the Stage 3 files.

### Open Stage 3

Open `5. Stage 3/stage3_board_pack.xlsx` in Excel. If Excel asks, enable editing and allow calculation. Change the blue dashboard selector cells to explore product, source bank, channel and region. Use the `Approval_Review` sheet to inspect each approval decision; filter its `approval_result` column to `OVER_LIMIT` or a `REVIEW_...` status.

## Push the project to GitHub

The root `README.md` is now written, so the `echo "# sql-hack" >> README.md` line is unnecessary and would add a duplicate title. Also, a backslash at the end of each line is not a PowerShell line-continuation character. Run each command separately in PowerShell from the project root:

```powershell
cd "D:\Ganesh\Hackathon\Hackathon"
git init
git add .
git status
git commit -m "Add Project Ekatra SQL case study"
git branch -M main
git remote add origin https://github.com/kadapalanikith/sql-hack.git
git push -u origin main
```

Review the `git status` output before committing. If Git says `origin` already exists, use this instead of `git remote add origin`:

```powershell
git remote set-url origin https://github.com/kadapalanikith/sql-hack.git
git remote -v
```

Then push with `git push -u origin main`. If the GitHub repository already contains a separate README or commit and rejects the first push, stop and reconcile the remote history before retrying; do not force-push blindly. GitHub may ask you to sign in in a browser or through Git Credential Manager; never put a password or access token directly in the remote URL.

## Files to know

- `2. Stage 0/stage0_create_database.sql` — raw schema.
- `2. Stage 0/stage1_load_csvs.sql` — standalone CSV load.
- `3. Stage 1/meridian_crest_stage0_stage1.sql` — combined Stage 0/1 build.
- `3. Stage 1/stage1_data_quality_log.csv` — exported issue/correction log.
- `4. Stage 2/stage2_analysis.sql` — DPD, NPA reconciliation, movement, cohorts, watchlist and collections.
- `4. Stage 2/*.csv` — Stage 2 result sets used for the board analysis.
- `5. Stage 3/stage3_board_pack.xlsx` — Excel model and dashboard.
- `5. Stage 3/stage3_dashboard.pdf` — one-page board dashboard.
- `5. Stage 3/stage3_board_recommendation.pdf` — one-page decision memo.
- `5. Stage 3/stage3_approval_review.csv` — loan-by-loan officer-limit outcome.
- `5. Stage 3/stage3_approval_review.sql` — Workbench query for exporting the cleaned approval fields.
