# Boston Airbnb Data Warehouse

An end-to-end data warehouse built with **PostgreSQL** and **Python** on the public
[Inside Airbnb](https://insideairbnb.com/get-the-data/) dataset for Boston, MA (4,378 listings and
252,910 reviews, scraped June–July 2026). Raw CSV files are loaded as text, cleaned and typed with
enforced keys, modelled as a star schema, tested with data quality checks, and analysed with charts.

## Architecture

```
CSV files ──► bronze (raw) ──► silver (cleaned) ──► gold (star schema) ──► quality checks ──► insights
              load_bronze.py    02_clean.ipynb       gold.sql               quality_checks.sql  03_insights.ipynb
```

| Layer | What it holds | Rules |
|---|---|---|
| **Bronze** | The three CSV files, loaded as-is | Every column is text; nothing is changed. Two audit columns record the source file and load time. |
| **Silver** | Cleaned, correctly typed tables | Primary keys and foreign keys enforce integrity. Every cleaning rule is documented below. |
| **Gold** | A star schema plus reporting views | Shaped for analysis: one fact table, three dimensions. |

Every step can be re-run from scratch: each table is dropped and rebuilt, and the Gold build runs in a
single transaction.

## Tech stack

- **PostgreSQL 17**: storage, transformations (Gold), constraints and quality checks
- **Python**: pandas and SQLAlchemy (loading and cleaning), psycopg2 (driver), python-dotenv (configuration)
- **Jupyter**: exploration, cleaning and analysis notebooks
- **matplotlib**: charts

## Data model

The Gold layer is a star schema. The grain of the fact table is **one review**.

```
 dim_neighbourhood        dim_host        dim_listing
          \                  |                /
           +─────────── fact_reviews ─────────+
```

| Table | Rows | Key | Columns |
|---|---|---|---|
| `gold.fact_reviews` | 252,417 | `review_key` (BIGSERIAL) | `listing_id`, `host_id`, `neighbourhood_key`, `review_date` |
| `gold.dim_listing` | 4,378 | `listing_id` | `name`, `property_type`, `room_type`, `accommodates`, `bedrooms`, `price`, `review_scores_rating`, `latitude`, `longitude`, `host_id`, `neighbourhood_key` |
| `gold.dim_host` | 1,406 | `host_id` | `host_name`, `is_superhost`, `is_identity_verified`, `listings_count` |
| `gold.dim_neighbourhood` | 26 | `neighbourhood_key` (SERIAL) | `neighbourhood_name` |

Reporting views:

- `gold.vw_neighbourhood_summary`: listings, average price, average rating and total reviews per neighbourhood
- `gold.vw_monthly_reviews`: number of reviews per month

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

9. **Run the data quality checks.** Every check should show `PASS`, and the command fails if any check fails.

   ```bash
   psql -d airbnb_dw -v ON_ERROR_STOP=1 -f sql/quality_checks.sql
   ```

10. **See the charts.** Open `notebooks/03_insights.ipynb` in Jupyter or VS Code, choose the `.venv`
    kernel, and run all cells. `notebooks/01_explore.ipynb` shows the data exploration that led to the
    cleaning rules.

## Project structure

```
data/raw/        source CSV files from Inside Airbnb
src/             load_bronze.py: CSV → bronze
notebooks/       01_explore (profiling) · 02_clean (bronze → silver) · 03_insights (charts)
sql/             00_setup.sql (schemas) · gold.sql (star schema + views) · quality_checks.sql
```

## Data cleaning decisions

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
| `silver.reviews` | 252,417 |
| `silver.neighbourhoods` | 26 |

## Key findings

From [`notebooks/03_insights.ipynb`](notebooks/03_insights.ipynb):

- **COVID-19 is clearly visible.** Reviews fell 60% in 2020 and bottomed out at 101 in April 2020, against
  about 1,000 a month before. Activity then recovered strongly: 2025 had 49,008 reviews, 2.6 times 2019.
- **Hotel rooms drive the most expensive neighbourhood.** Bay Village has the highest average price
  ($747 a night against a Boston average of $350), mostly because of 34 hotel rooms averaging about $1,360.
- **Entire homes dominate the market**, with 68.6% of listings. Private rooms make up 29.1%.
- **Superhosts charge more and are rated higher**: $392 against $320 a night, and 4.85 against 4.67 out of 5.

## What I'd improve

- **Incremental loads**: load only new or changed rows instead of rebuilding every table each run.
- **Scheduling** with Airflow, running the steps in order and alerting when a quality check fails.
- **dbt for transformations**: move the cleaning from pandas into SQL models with built-in tests and lineage.
- **Maps with PostGIS**: use the listing coordinates for spatial analysis and neighbourhood maps.
- **NLP on review text**: the full review text (`reviews_detailed.csv`, 71 MB, not included) could support
  sentiment analysis.
- **A date dimension** (`dim_date`) for easier analysis by weekday, month and season.

## Data source

Data from [Inside Airbnb](https://insideairbnb.com/), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## License

The code in this project is licensed under the [MIT License](LICENSE).
