-- 90_check_raw_counts.sql
-- Row counts of the RAW layer, per table and snapshot. Compare them with the files' line counts.
USE BudaStay;
SET NOCOUNT ON;

SELECT table_name, snapshot_date, row_count
FROM (
    SELECT 'raw.airbnb_listings' AS table_name, snapshot_date, COUNT(*) AS row_count FROM raw.airbnb_listings GROUP BY snapshot_date
    UNION ALL SELECT 'raw.airbnb_calendar', snapshot_date, COUNT(*) FROM raw.airbnb_calendar GROUP BY snapshot_date
    UNION ALL SELECT 'raw.airbnb_reviews', snapshot_date, COUNT(*) FROM raw.airbnb_reviews GROUP BY snapshot_date
    UNION ALL SELECT 'raw.airbnb_neighbourhoods', snapshot_date, COUNT(*) FROM raw.airbnb_neighbourhoods GROUP BY snapshot_date
    UNION ALL SELECT 'raw.bkk_stops', NULL, COUNT(*) FROM raw.bkk_stops
    UNION ALL SELECT 'raw.bkk_routes', NULL, COUNT(*) FROM raw.bkk_routes
    UNION ALL SELECT 'raw.bkk_trips', NULL, COUNT(*) FROM raw.bkk_trips
    UNION ALL SELECT 'raw.bkk_stop_times', NULL, COUNT(*) FROM raw.bkk_stop_times
    UNION ALL SELECT 'raw.ksh_flat_prices', NULL, COUNT(*) FROM raw.ksh_flat_prices
) AS counts
ORDER BY table_name, snapshot_date;

-- Position check for the old 85-column file: these columns come after the price_quote_* gap,
-- so they would hold wrong values if the columns had shifted.
-- Note: price is empty in the whole 2025-12-28 and 2026-03-29 files (checked in the files themselves),
-- and instant_bookable is empty in every file, so those zeros are not load errors.
SELECT snapshot_date,
       COUNT(*)                                                         AS listings,
       SUM(CASE WHEN price LIKE '$%' THEN 1 ELSE 0 END)                 AS price_looks_like_money,
       SUM(CASE WHEN price_quote_raw IS NOT NULL THEN 1 ELSE 0 END)     AS has_price_quote,
       SUM(CASE WHEN TRY_CAST(estimated_occupancy_l365d AS INT) IS NOT NULL THEN 1 ELSE 0 END) AS occupancy_is_number,
       SUM(CASE WHEN TRY_CAST(calendar_last_scraped AS DATE) IS NOT NULL THEN 1 ELSE 0 END) AS calendar_last_scraped_is_date,
       SUM(CASE WHEN TRY_CAST(reviews_per_month AS DECIMAL(9,2)) IS NOT NULL OR reviews_per_month IS NULL THEN 1 ELSE 0 END) AS last_column_ok
FROM raw.airbnb_listings
GROUP BY snapshot_date
ORDER BY snapshot_date;
