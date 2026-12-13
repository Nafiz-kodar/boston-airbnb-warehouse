# Boston Airbnb Data Warehouse

A data warehouse built with **PostgreSQL** and **Python** on the public
[Inside Airbnb](https://insideairbnb.com/get-the-data/) dataset for Boston, MA.

Raw CSV files are loaded and refined through three layers:

```
CSV files  →  bronze (raw)  →  silver (cleaned)  →  gold (star schema)  →  insights
```

- **Bronze**: raw data loaded as-is, every column stored as text
- **Silver**: cleaned and correctly typed data with primary and foreign keys
- **Gold**: a star schema (fact and dimension tables) ready for analysis

## Tech stack

- PostgreSQL
- Python (pandas, SQLAlchemy)
- Jupyter Notebooks
- matplotlib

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

## Status

🚧 Work in progress

## Data source

Data from [Inside Airbnb](https://insideairbnb.com/), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## License

The code in this project is licensed under the [MIT License](LICENSE).
