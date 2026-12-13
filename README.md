# Boston Airbnb Data Warehouse

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17-336791?logo=postgresql&logoColor=white)
![Python](https://img.shields.io/badge/Python-3-3776AB?logo=python&logoColor=white)
![pandas](https://img.shields.io/badge/pandas-150458?logo=pandas&logoColor=white)
![Jupyter](https://img.shields.io/badge/Jupyter-F37626?logo=jupyter&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

An end-to-end data warehouse built with **PostgreSQL** and **Python** on the public
[Inside Airbnb](https://insideairbnb.com/get-the-data/) dataset for Boston, MA. Raw CSV files are loaded
as text, cleaned and typed with enforced keys, modelled as a star schema, tested with automated data
quality checks, and analysed with charts and a stakeholder report.

**At a glance**

- 4,378 listings · 1,406 hosts · 26 neighbourhoods · 252,417 reviews (2009 to 2026)
- 9 data quality problems found, documented and fixed
- 8 automated quality checks, all passing
- Rebuilds from an empty database by following [How to run it](#how-to-run-it)
- Business report with findings and recommendations: [`reports.docx`](reports.docx)

## Contents

- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Data model](#data-model)
- [Key findings](#key-findings)
- [Data quality](#data-quality)
- [How to run it](#how-to-run-it)
- [Project structure](#project-structure)
- [What I'd improve](#what-id-improve)
- [Data source and license](#data-source-and-license)

## Architecture

```mermaid
flowchart LR
    A["CSV files<br/>data/raw"] -->|"src/load_bronze.py"| B[("bronze<br/>raw, all text")]
    B -->|"notebooks/02_clean.ipynb"| C[("silver<br/>cleaned, typed, keys")]
    C -->|"sql/gold.sql"| D[("gold<br/>star schema + views")]
    D -->|"sql/quality_checks.sql"| E{{"8 quality checks"}}
    D -->|"notebooks/03_insights.ipynb"| F["charts and report"]
```

The warehouse uses the **medallion architecture**: three schemas in one PostgreSQL database, each a
cleaner version of the one before.

| Layer | What it holds | Rules |
|---|---|---|
| **Bronze** | The three CSV files, loaded as-is | Every column is text and nothing is changed, so a bad value can't break the load. Two audit columns record the source file and load time. |
| **Silver** | Cleaned, correctly typed tables | Primary keys and foreign keys enforce integrity. Every cleaning rule is listed under [Data quality](#data-quality). |
| **Gold** | A star schema plus reporting views | Shaped for analysis: one fact table and three dimensions. |

Every step can be re-run: each table is dropped and rebuilt, and the Gold build runs in a single
transaction, so a failure never leaves half-built tables.

## Tech stack

| Tool | Used for |
|---|---|
| PostgreSQL 17 | Storage, Gold transformations, constraints, views and quality checks |
| Python and pandas | Loading the CSVs (Bronze) and cleaning (Silver) |
| SQLAlchemy and psycopg2 | Connecting Python to PostgreSQL |
| python-dotenv | Keeping the connection string out of the code |
| Jupyter | Exploration, cleaning and analysis notebooks |
| matplotlib | Charts |

## Data model

The Gold layer is a **star schema**. The grain of the fact table is **one review**: each row records
that a listing was reviewed on a given day. Every dimension joins directly to the fact table.

```mermaid
erDiagram
    dim_listing ||--o{ fact_reviews : "receives"
    dim_host ||--o{ fact_reviews : "hosts"
    dim_neighbourhood ||--o{ fact_reviews : "located in"
    dim_host ||--o{ dim_listing : "runs"
    dim_neighbourhood ||--o{ dim_listing : "contains"

    fact_reviews {
        bigserial review_key PK
        bigint listing_id FK
        bigint host_id FK
        int neighbourhood_key FK
        date review_date
    }
    dim_listing {
        bigint listing_id PK
        text name
        text property_type
        text room_type
        int accommodates
        int bedrooms
        numeric price
        numeric review_scores_rating
        float latitude
        float longitude
        bigint host_id FK
        int neighbourhood_key FK
    }
    dim_host {
        bigint host_id PK
        text host_name
        boolean is_superhost
        boolean is_identity_verified
        int listings_count
    }
    dim_neighbourhood {
        serial neighbourhood_key PK
        text neighbourhood_name
    }
```

| Table | Rows | Built from |
|---|---|---|
| `gold.fact_reviews` | 252,417 | `silver.reviews` joined to `dim_listing` |
| `gold.dim_listing` | 4,378 | `silver.listings` joined to `dim_neighbourhood` |
| `gold.dim_host` | 1,406 | `DISTINCT ON (host_id)` from `silver.listings` |
| `gold.dim_neighbourhood` | 26 | `silver.neighbourhoods` |

Reporting views:

- `gold.vw_neighbourhood_summary`: listings, average price, average rating and total reviews per
  neighbourhood. Listings and reviews are aggregated separately before joining, so a listing with many
  reviews isn't counted many times in the price average.
- `gold.vw_monthly_reviews`: number of reviews per month.

## Key findings

All charts come from [`notebooks/03_insights.ipynb`](notebooks/03_insights.ipynb), which queries only the
Gold layer. The full write-up, with recommendations and limitations, is in [`reports.docx`](reports.docx).

### Demand collapsed in 2020, then grew well past pre-COVID levels

Reviews fell 60% in 2020, to just 101 in April 2020. By 2025 there were 49,008 reviews, 2.6 times the
2019 level. June and July 2026 are left out because the data was collected part-way through those months.

![Reviews per month](docs/images/monthly_reviews.png)

### Demand is strongly seasonal

October brings 12.7% of a year's reviews, about three times as many as January or February (3.9% each).

![Share of each year's reviews by month](docs/images/seasonality.png)

### Room type and location drive price

Bay Village has the highest average price ($747 against a Boston average of $350), mostly because of
34 hotel rooms averaging about $1,360. The typical (median) listing costs $279.

![Average price in the ten most expensive neighbourhoods](docs/images/price_by_neighbourhood.png)

### Entire homes dominate the market

68.6% of listings are entire homes or apartments, and 29.1% are private rooms.

![Share of listings by room type](docs/images/room_types.png)

### Superhosts charge more and are rated higher

$392 against $320 a night, and 4.85 against 4.67 out of 5. This is a link, not a cause: superhost
status is awarded for good ratings.

![Superhosts compared with other hosts](docs/images/superhosts.png)

## Data quality

### Cleaning decisions

Every problem below was found in [`notebooks/01_explore.ipynb`](notebooks/01_explore.ipynb)
and fixed in [`notebooks/02_clean.ipynb`](notebooks/02_clean.ipynb) on the way from Bronze to Silver.

| # | Problem | What I did | Why |
|---|---------|------------|-----|
| 1 | `price` is text such as `$347.40` and `$1,200.00` (154 values contain a comma) | Removed `$` and `,`, then stored it as `NUMERIC(10, 2)` | Prices must be numbers to average or compare. `NUMERIC` is exact, while floating point is not, which matters for money. |
| 2 | 685 listings have no price | Left them as NULL | Filling with 0 would drag every average down, and filling with the mean would invent data. SQL's `avg()` already skips NULLs. |
| 3 | Booleans stored as `'t'` / `'f'` | Mapped to `TRUE` / `FALSE`; the 18 blanks became NULL | Real booleans can be filtered and counted directly (`WHERE host_is_superhost`). |
| 4 | 12 columns are completely empty, and `host_verifications` is the text `'None'` in every row | Kept only the 26 columns the analysis needs | Empty columns add nothing and make the tables harder to read. |
| 5 | `maximum_nights = 2147483647` in 9 rows | Set to NULL | 2,147,483,647 is the largest 32-bit integer, used as a "no limit" placeholder. It isn't a real number of nights, and it would distort any statistic. |
| 6 | 493 reviews (from 23 listings) point to listings that don't exist | Removed them from Silver and logged the count | They can't be linked to a price, room type or neighbourhood. Removing them lets a foreign key from reviews to listings enforce integrity. |
| 7 | 2,439 rows share the same `(listing_id, date)` (2,354 remain after removing orphans) | Kept them | The file has no review ID, and several guests can review the same listing on the same day. Removing them would undercount reviews. Not every duplicate is an error. |
| 8 | `wc -l` counts 7,783 lines but there are only 4,378 listings | Counted rows with the CSV parser, never with line counts | Descriptions contain line breaks inside quoted fields. It's not a data error, but it's a trap when checking row counts. |
| 9 | `neighbourhood_group` is 100% empty in the neighbourhoods lookup | Dropped the column | It holds no values. |

The Silver tables enforce these rules with constraints. `silver.listings` and `silver.neighbourhoods` have
primary keys, and foreign keys link reviews → listings and listings → neighbourhoods. Adding a foreign key
fails if a single row breaks it, so the constraints prove the cleaned data is consistent.

| Table | Rows |
|---|---|
| `silver.listings` | 4,378 |
| `silver.reviews` | 252,417 (252,910 minus 493 orphan reviews) |
| `silver.neighbourhoods` | 26 |

### Automated quality checks

[`sql/quality_checks.sql`](sql/quality_checks.sql) runs 8 checks on the Gold layer. Each one counts the
rows that break a rule, so 0 means PASS. If any check fails, the script exits with an error, so it can
stop a scheduled pipeline.

```
 # |                       check_name                        | failures | status
---+---------------------------------------------------------+----------+--------
 1 | Duplicate listing_id in dim_listing                     |        0 | PASS
 2 | Negative or zero prices                                 |        0 | PASS
 3 | Fact rows with no matching listing                      |        0 | PASS
 4 | Fact rows with no matching neighbourhood                |        0 | PASS
 5 | Null keys in fact_reviews                               |        0 | PASS
 6 | Reviews dated in the future                             |        0 | PASS
 7 | Ratings outside 0-5                                     |        0 | PASS
 8 | Row count mismatch: silver.reviews vs gold.fact_reviews |        0 | PASS
```

## How to run it

These steps assume macOS with [Homebrew](https://brew.sh/) and Python 3 (tested with Python 3.15).

1. **Clone the repository.**

   ```bash
   git clone https://github.com/Nafiz-kodar/boston-airbnb-warehouse.git
   cd boston-airbnb-warehouse
   ```

2. **Install PostgreSQL and create the database.**

   ```bash
   brew install postgresql@17
   brew services start postgresql@17
   export PATH="/opt/homebrew/opt/postgresql@17/bin:$PATH"   # add this line to ~/.zshrc to keep it
   createdb airbnb_dw
   ```

3. **Create a virtual environment and install the Python packages.**

   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r requirements.txt
   ```

4. **Configure the connection.** Copy the example file and put in your database user. With Homebrew's
   PostgreSQL, the user is your macOS username and no password is needed:

   ```bash
   cp .env.example .env
   # edit .env, for example:
   # DATABASE_URL=postgresql+psycopg2://your_mac_username@localhost:5432/airbnb_dw
   ```

5. **Create the schemas.**

   ```bash
   psql -d airbnb_dw -f sql/00_setup.sql
   ```

6. **Load Bronze.**

   ```bash
   python src/load_bronze.py
   ```

7. **Build Silver** by running the cleaning notebook top to bottom:

   ```bash
   jupyter nbconvert --to notebook --execute --inplace notebooks/02_clean.ipynb
   ```

8. **Build Gold.**

   ```bash
   psql -d airbnb_dw -v ON_ERROR_STOP=1 -f sql/gold.sql
   ```

9. **Run the data quality checks.** Every check should show `PASS`.

   ```bash
   psql -d airbnb_dw -v ON_ERROR_STOP=1 -f sql/quality_checks.sql
   ```

10. **See the charts.** Open `notebooks/03_insights.ipynb` in Jupyter or VS Code, choose the `.venv`
    kernel, and run all cells. `notebooks/01_explore.ipynb` shows the exploration that led to the
    cleaning rules.

### Troubleshooting

| Problem | Fix |
|---|---|
| `psql: command not found` | Homebrew doesn't add `postgresql@17` to your PATH. Run the `export PATH=...` line from step 2. |
| `ModuleNotFoundError: No module named 'psycopg'` | The URL in `.env` must start with `postgresql+psycopg2://`. SQLAlchemy 2.1 otherwise looks for a different driver. |
| `KeyError` or `RuntimeError` about `DATABASE_URL` in a notebook | The notebook is running on the wrong kernel (for example a cloud kernel). Choose the project's `.venv` kernel. |
| `database "airbnb_dw" does not exist` | Run `createdb airbnb_dw` (step 2). |

## Project structure

```
boston-airbnb-warehouse/
├── data/raw/                  source CSV files from Inside Airbnb
│   ├── listings_detailed.csv
│   ├── reviews_summary.csv
│   └── neighbourhoods.csv
├── src/
│   └── load_bronze.py         CSV → bronze, every column as text
├── notebooks/
│   ├── 01_explore.ipynb       profiling the raw data, finding the problems
│   ├── 02_clean.ipynb         bronze → silver: cleaning, types, keys
│   └── 03_insights.ipynb      charts from the gold layer
├── sql/
│   ├── 00_setup.sql           bronze, silver and gold schemas
│   ├── gold.sql               star schema and reporting views
│   └── quality_checks.sql     8 automated data quality checks
├── docs/images/               charts used in this README
├── reports.docx               business report: findings and recommendations
├── requirements.txt
└── .env.example               connection string template
```

## What I'd improve

- **Incremental loads**: load only new or changed rows instead of rebuilding every table on each run.
- **Scheduling** with Airflow, running the steps in order and alerting when a quality check fails.
- **dbt for transformations**: move the cleaning from pandas into SQL models with built-in tests and lineage.
- **Regular snapshots**: collect the data monthly to track prices and availability over time, not just
  one point in time.
- **Maps with PostGIS**: use the listing coordinates for spatial analysis and neighbourhood maps.
- **NLP on review text**: the full review text (`reviews_detailed.csv`, 71 MB, not included) could explain
  what drives high and low ratings.
- **A date dimension** (`dim_date`) for easier analysis by weekday, month and season.

## Data source and license

Data from [Inside Airbnb](https://insideairbnb.com/), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

The code in this project is licensed under the [MIT License](LICENSE).
