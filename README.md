# Who should the bank lend to? Small business loan risk

**Credit risk analysis on 432,000 US small business loans: an SQL data pipeline, a default prediction model, and a profit-based approval cut-off, presented in a Power BI dashboard.**

![Dashboard](images/dashboard.jpg)

## The question

Banks lose money when a loan isn't repaid, but they also lose profit when they turn away a good borrower. This project asks:

1. Which small business loans are most likely to fail?
2. At what risk level should a bank say no, if the goal is to **lose the least money** (not to be the most "accurate")?
3. How much money would that save, and who actually saves it?

## Data

- **Source:** [U.S. Small Business Administration, 7(a) loan data (FOIA)](https://data.sba.gov/dataset/7-a-504-foia), loans approved in fiscal years 2010 to 2019 (public domain).
- **Raw file:** 545,751 loans, 42 columns.
- **After cleaning:** 431,981 finished loans (paid in full or charged off), of which **34,554 failed (8.0%)**, losing **$5.37 billion** in total.

The raw CSV (255 MB) is not included in this repository. Download it and the data dictionary from the link above, and place them in `data/` to reproduce the work.

## Tools and workflow

| Stage | Tool | What it does |
|---|---|---|
| 1 | **SQL Server** | Load the raw file, clean it and answer business questions |
| 2 | **Python (pandas)** | Explore the data and find the warning signs of risky loans |
| 3 | **Python (scikit-learn)** | Build a simple model and a stronger one, and compare them |
| 4 | **Python** | Choose the approval cut-off that loses the least money |
| 5 | **Power BI** | One-page dashboard for a bank manager |

SQL Server is the single source of truth: Python reads the cleaned table straight from the database, and writes its predictions back for Power BI.

## 1. SQL: loading and cleaning ([`SQL/`](SQL))

- Loaded every column as text into a **staging table** (`loans_raw`) so no unusual value could stop the load, then checked that all 545,751 rows arrived.
- Kept only **finished loans** (paid in full or charged off), since loans that are cancelled or still running have no final outcome.
- Removed **1,136 exact duplicate rows**. The file has no loan ID, so rows identical in all 42 columns were treated as the same loan recorded twice (an assumption).
- Built `loans_clean` with proper number and date types, a new `loan_id`, a `failed` flag (1 = charged off), and **no borrower names or addresses** (not needed, and better for privacy).
- Created a `banks` table and a `sectors` lookup table, and used joins to compare groups.

**Business questions answered in SQL**
- Raw counts can mislead: Wells Fargo had the most failed loans (3,172), but only 9% of its loans failed, while BayFirst National Bank's failure rate was 36.4%, against 8% overall.
- By sector, arts and recreation failed most often (10.6%) and finance and insurance least (4.8%).
- Businesses running for 5+ years failed 6.3% of the time, compared with 9.8% for startups.

## 2. Python: what risky loans have in common ([`Python/01_explore.ipynb`](Python/01_explore.ipynb))

- **Higher interest rates signal higher risk.** The failure rate rose from 3.2% for rates under 5% to 12.5% for rates of 8% or more.
- **Big loans fail least but cost the most.** Loans over $500k failed only 5.4% of the time, yet caused about **$2.85 billion** of losses, more than half of the total.
- **Collateral matters.** Loans without collateral failed 10.3% of the time, compared with 7.0% with collateral.
- Missing values were labelled rather than deleted: loans with a blank business age failed 42% of the time, so the gap itself is a warning sign.

## 3. Models ([`Python/02_model.ipynb`](Python/02_model.ipynb))

Loans were split 80/20 into training and test sets (stratified, so both keep the 8% failure rate). All results below are on the **86,397 test loans** the models never saw.

| Model | Clues used | ROC AUC |
|---|---|---|
| Logistic regression (baseline) | loan amount, interest rate, jobs supported | 0.62 |
| **Gradient boosting** | + guaranteed share, collateral, revolving line, business type, business age, sector, state | **0.71** |

**Why not accuracy?** The baseline model scored **92% accuracy while catching zero failed loans**: it simply predicted "repaid" for everyone. With only 8% of loans failing, accuracy hides the problem, so the models are compared with ROC AUC and judged on money instead.

**Data leakage found and removed.** Two columns would have given away the answer:
- `amount_lost` is only known after a loan fails.
- `term_months`: repaid loans have standard terms (60, 84, 120 months), while failed loans have irregular ones (52, 53, 54 months...), which suggests the term was updated after the loan failed. Including it pushed the baseline to a misleading 0.78 AUC, so it was excluded.

## 4. Choosing the cut-off by money

Each test loan was given a dollar value:
- **Repaid loan:** earns **6%** of its amount (**assumption**: roughly 2.5% a year after costs over about 4.9 years on a shrinking balance; the data has no profit figures).
- **Failed loan:** costs its actual charged-off amount.

| Strategy | Profit on test loans |
|---|---|
| Approve everyone | $607.6M |
| **Refuse loans with predicted risk ≥ 10%** | **$823.9M (+$216.3M, +36%)** |

- A 0.08 cut-off gave almost the same profit ($826.6M) but approves only 64% of loans instead of 76%, so **0.10** was chosen.
- **Sensitivity check:** with a 4% or 8% profit assumption, the best cut-off stayed between 0.08 and 0.10, so the recommendation is robust.
- Refused loans failed **16.8%** of the time, compared with **5.3%** for approved loans.

**Who actually saves the money?** The SBA guarantees a large share of each loan. Counting only the bank's own share of each loss, the model adds only about **$4M** for the bank (best cut-off around 0.30). Most of the savings go to the guarantor, the SBA. A lender without a guarantee would benefit far more.

## 5. Power BI dashboard ([`Power BI/`](Power%20BI))

Connected directly to SQL Server, with `loans_clean` and `loan_predictions` linked on `loan_id`.

- **Headline cards:** total loans, failure rate, money lost, and money saved by the model (DAX measures; the $216.28M matches the Python result exactly).
- **Fail rate by business age**, with groups of fewer than 1,000 loans filtered out.
- **Fail rate of approved vs refused loans**, showing the model's decisions work.
- **Money lost by loan size**, showing that the largest losses come from the safest-looking loans.

## Limitations

- Only **finished** loans are included. Long loans approved in this period that are still being repaid are missing, which can bias the results.
- The 6% profit figure is an assumption, tested at 4% and 8%.
- Duplicate removal assumes identical rows are the same loan.
- An ROC AUC of 0.71 is a useful guide, not a perfect judge: much of what drives repayment (owner experience, local economy) isn't in the data.

## How to reproduce

1. Download `FOIA - 7(a) (FY2010-FY2019)` from the SBA link above into `data/`.
2. In SQL Server, run `SQL/01_create_database.sql`, then `SQL/02_load_explore_clean.sql` (update the file path in the `BULK INSERT` statement).
3. Install the Python packages: `pip install pandas sqlalchemy pyodbc matplotlib scikit-learn jupyter`
4. Run `Python/01_explore.ipynb`, then `Python/02_model.ipynb` (update the server name in `create_engine` if needed). The second notebook writes the `loan_predictions` table.
5. Open `Power BI/loan_risk_dashboard.pbix` and refresh.

## Author

**Mohammed Irfaan Ally Bundhee**, Computer Science (Data Analytics) student at Asia Pacific University, Kuala Lumpur
