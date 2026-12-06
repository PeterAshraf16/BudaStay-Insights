-- 91_check_stage.sql
-- Checks of the STAGE layer. Run with F5 in SSMS.
USE BudaStay;
SET NOCOUNT ON;

-- 1) Rows per exclusion reason and snapshot (NULL reason = clean row that goes to the DWH)
SELECT snapshot_date,
       ISNULL(exclusion_reason, '(clean)') AS exclusion_reason,
       COUNT(*)                            AS listings,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY snapshot_date) AS DECIMAL(5,1)) AS pct
FROM stage.listing
GROUP BY snapshot_date, exclusion_reason
ORDER BY snapshot_date, CASE WHEN exclusion_reason IS NULL THEN 0 ELSE 1 END, exclusion_reason;

-- 2) Same data as one row per snapshot: raw rows in, stage rows out (must be equal), and checks
SELECT l.snapshot_date,
       (SELECT COUNT(*) FROM raw.airbnb_listings r WHERE r.snapshot_date = l.snapshot_date) AS raw_rows,
       COUNT(*)                                                         AS stage_rows,
       SUM(CASE WHEN l.exclusion_reason IS NULL THEN 1 ELSE 0 END)      AS clean_rows,
       SUM(CASE WHEN l.district_no IS NULL THEN 1 ELSE 0 END)           AS no_district,
       SUM(CASE WHEN l.location IS NULL THEN 1 ELSE 0 END)              AS no_location,
       SUM(CASE WHEN l.price_huf IS NULL THEN 1 ELSE 0 END)             AS no_price,
       SUM(CASE WHEN l.exclusion_reason IS NULL AND l.price_huf IS NOT NULL THEN 1 ELSE 0 END) AS clean_with_price
FROM stage.listing l
GROUP BY l.snapshot_date
ORDER BY l.snapshot_date;

-- 3) Calendar: raw rows vs stage rows, and the share of unavailable nights
SELECT c.snapshot_date,
       (SELECT COUNT(*) FROM raw.airbnb_calendar r WHERE r.snapshot_date = c.snapshot_date) AS raw_rows,
       COUNT(*)                                                   AS stage_rows,
       CAST(100.0 * SUM(CAST(c.unavailable AS INT)) / COUNT(*) AS DECIMAL(5,1)) AS pct_unavailable,
       MIN(c.night) AS first_night, MAX(c.night) AS last_night
FROM stage.calendar c
GROUP BY c.snapshot_date
ORDER BY c.snapshot_date;

-- 4) Districts and BKK stops
SELECT COUNT(*) AS districts, SUM(area_km2) AS total_km2,
       SUM(CASE WHEN ksh_price_per_m2_huf IS NULL THEN 1 ELSE 0 END) AS no_ksh_price
FROM stage.district;

-- metro stops per line combination (one station has a stop per platform/direction), then all tram stops
SELECT metro_lines, COUNT(*) AS stops, COUNT(DISTINCT stop_name) AS station_names
FROM stage.bkk_rail_stop
WHERE is_metro = 1
GROUP BY metro_lines
UNION ALL
SELECT '(all tram)', COUNT(*), COUNT(DISTINCT stop_name)
FROM stage.bkk_rail_stop
WHERE is_tram = 1;
