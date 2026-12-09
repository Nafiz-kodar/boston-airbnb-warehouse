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

## Status

🚧 Work in progress

## Data source

Data from [Inside Airbnb](https://insideairbnb.com/), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## License

The code in this project is licensed under the [MIT License](LICENSE).
