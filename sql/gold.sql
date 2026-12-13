-- Gold layer: a star schema built from the silver tables.
--
--   dim_neighbourhood   dim_host   dim_listing
--            \             |            /
--             +------ fact_reviews ----+
--
-- One row in fact_reviews = one review. Dimensions describe the who/where/what.
-- The whole script runs in one transaction and can be re-run at any time:
--   psql -d airbnb_dw -v ON_ERROR_STOP=1 -f sql/gold.sql

BEGIN;

-- Hide the "table does not exist, skipping" and "drop cascades to" notices.
SET LOCAL client_min_messages = warning;

-- ---------------------------------------------------------------------------
-- dim_neighbourhood: one row per neighbourhood, with a surrogate key
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS gold.dim_neighbourhood CASCADE;

CREATE TABLE gold.dim_neighbourhood (
    neighbourhood_key   SERIAL PRIMARY KEY,
    neighbourhood_name  TEXT NOT NULL UNIQUE
);

INSERT INTO gold.dim_neighbourhood (neighbourhood_name)
SELECT neighbourhood
FROM silver.neighbourhoods
ORDER BY neighbourhood;

-- ---------------------------------------------------------------------------
-- dim_host: one row per host. A host appears once per listing in silver,
-- so DISTINCT ON keeps one row per host_id: the most recently scraped one.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS gold.dim_host CASCADE;

CREATE TABLE gold.dim_host (
    host_id               BIGINT PRIMARY KEY,
    host_name             TEXT,
    is_superhost          BOOLEAN,
    is_identity_verified  BOOLEAN,
    listings_count        INTEGER
);

INSERT INTO gold.dim_host (host_id, host_name, is_superhost, is_identity_verified, listings_count)
SELECT DISTINCT ON (host_id)
    host_id,
    host_name,
    host_is_superhost,
    host_identity_verified,
    host_listings_count
FROM silver.listings
ORDER BY host_id, last_scraped DESC;

-- ---------------------------------------------------------------------------
-- dim_listing: one row per listing, linked to its host and neighbourhood
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS gold.dim_listing CASCADE;

CREATE TABLE gold.dim_listing (
    listing_id            BIGINT PRIMARY KEY,
    name                  TEXT,
    property_type         TEXT,
    room_type             TEXT,
    accommodates          INTEGER,
    bedrooms              INTEGER,
    price                 NUMERIC(10, 2),
    review_scores_rating  NUMERIC(3, 2),
    latitude              DOUBLE PRECISION,
    longitude             DOUBLE PRECISION,
    host_id               BIGINT  NOT NULL REFERENCES gold.dim_host (host_id),
    neighbourhood_key     INTEGER NOT NULL REFERENCES gold.dim_neighbourhood (neighbourhood_key)
);

INSERT INTO gold.dim_listing (
    listing_id, name, property_type, room_type, accommodates, bedrooms, price,
    review_scores_rating, latitude, longitude, host_id, neighbourhood_key
)
SELECT
    l.id,
    l.name,
    l.property_type,
    l.room_type,
    l.accommodates,
    l.bedrooms,
    l.price,
    l.review_scores_rating,
    l.latitude,
    l.longitude,
    l.host_id,
    n.neighbourhood_key
FROM silver.listings AS l
JOIN gold.dim_neighbourhood AS n
    ON n.neighbourhood_name = l.neighbourhood;

-- ---------------------------------------------------------------------------
-- fact_reviews: one row per review. The fact table holds keys to every
-- dimension, so queries can slice reviews by listing, host or neighbourhood.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS gold.fact_reviews CASCADE;

CREATE TABLE gold.fact_reviews (
    review_key         BIGSERIAL PRIMARY KEY,
    listing_id         BIGINT  NOT NULL REFERENCES gold.dim_listing (listing_id),
    host_id            BIGINT  NOT NULL REFERENCES gold.dim_host (host_id),
    neighbourhood_key  INTEGER NOT NULL REFERENCES gold.dim_neighbourhood (neighbourhood_key),
    review_date        DATE    NOT NULL
);

INSERT INTO gold.fact_reviews (listing_id, host_id, neighbourhood_key, review_date)
SELECT
    r.listing_id,
    d.host_id,
    d.neighbourhood_key,
    r.review_date
FROM silver.reviews AS r
JOIN gold.dim_listing AS d
    ON d.listing_id = r.listing_id
ORDER BY r.review_date, r.listing_id;

-- Indexes on the fact table's foreign keys and date, for joins and time filters.
CREATE INDEX ix_fact_reviews_listing       ON gold.fact_reviews (listing_id);
CREATE INDEX ix_fact_reviews_host          ON gold.fact_reviews (host_id);
CREATE INDEX ix_fact_reviews_neighbourhood ON gold.fact_reviews (neighbourhood_key);
CREATE INDEX ix_fact_reviews_date          ON gold.fact_reviews (review_date);

COMMIT;
