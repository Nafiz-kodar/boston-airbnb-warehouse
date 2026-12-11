-- Create the three layers of the warehouse.
--   bronze: raw data loaded as-is (all text)
--   silver: cleaned and typed data
--   gold:   star schema for analysis
--
-- Run with: psql -d airbnb_dw -f sql/00_setup.sql

CREATE SCHEMA IF NOT EXISTS bronze;
CREATE SCHEMA IF NOT EXISTS silver;
CREATE SCHEMA IF NOT EXISTS gold;
