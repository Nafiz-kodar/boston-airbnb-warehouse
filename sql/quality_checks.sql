-- Data quality checks for the gold layer.
--
-- Every check counts the rows that break a rule, so 0 means PASS.
-- The script prints one result table, then fails (non-zero exit code)
-- if any check found a problem, so it can stop a pipeline:
--
--   psql -d airbnb_dw -v ON_ERROR_STOP=1 -f sql/quality_checks.sql

CREATE TEMP TABLE dq_results AS

-- 1. Each listing appears once in dim_listing
SELECT 1 AS check_no, 'Duplicate listing_id in dim_listing' AS check_name,
       (SELECT count(*) - count(DISTINCT listing_id) FROM gold.dim_listing) AS failures

UNION ALL
-- 2. Prices must be positive (NULL means "unknown" and is allowed)
SELECT 2, 'Negative or zero prices',
       (SELECT count(*) FROM gold.dim_listing WHERE price <= 0)

UNION ALL
-- 3. Every fact row points to a listing
SELECT 3, 'Fact rows with no matching listing',
       (SELECT count(*)
        FROM gold.fact_reviews f
        LEFT JOIN gold.dim_listing l ON l.listing_id = f.listing_id
        WHERE l.listing_id IS NULL)

UNION ALL
-- 4. Every fact row points to a neighbourhood
SELECT 4, 'Fact rows with no matching neighbourhood',
       (SELECT count(*)
        FROM gold.fact_reviews f
        LEFT JOIN gold.dim_neighbourhood n ON n.neighbourhood_key = f.neighbourhood_key
        WHERE n.neighbourhood_key IS NULL)

UNION ALL
-- 5. No fact row is missing a key or its date
SELECT 5, 'Null keys in fact_reviews',
       (SELECT count(*)
        FROM gold.fact_reviews
        WHERE listing_id IS NULL
           OR host_id IS NULL
           OR neighbourhood_key IS NULL
           OR review_date IS NULL)

UNION ALL
-- 6. Reviews can't come from the future
SELECT 6, 'Reviews dated in the future',
       (SELECT count(*) FROM gold.fact_reviews WHERE review_date > current_date)

UNION ALL
-- 7. Ratings use a 0-5 scale
SELECT 7, 'Ratings outside 0-5',
       (SELECT count(*) FROM gold.dim_listing WHERE review_scores_rating NOT BETWEEN 0 AND 5)

UNION ALL
-- 8. Gold has exactly as many reviews as Silver: none lost, none duplicated
SELECT 8, 'Row count mismatch: silver.reviews vs gold.fact_reviews',
       (SELECT abs((SELECT count(*) FROM silver.reviews) - (SELECT count(*) FROM gold.fact_reviews)));

SELECT
    check_no AS "#",
    check_name,
    failures,
    CASE WHEN failures = 0 THEN 'PASS' ELSE 'FAIL' END AS status
FROM dq_results
ORDER BY check_no;

-- Fail the run if any check failed.
DO $$
DECLARE
    failed INTEGER;
BEGIN
    SELECT count(*) INTO failed FROM dq_results WHERE failures > 0;
    IF failed > 0 THEN
        RAISE EXCEPTION '% data quality check(s) failed', failed;
    END IF;
    RAISE NOTICE 'All data quality checks passed';
END $$;
