-- 92_check_dwh.sql
-- Checks of the DWH layer. Run with F5 in SSMS.
USE BudaStay;
SET NOCOUNT ON;

-- 1) Surrogate key lookups: every clean stage row must arrive in the fact (lost_in_lookup = 0)
SELECT d.full_date AS snapshot_date,
       (SELECT COUNT(*) FROM stage.listing l
         WHERE l.snapshot_date = d.full_date AND l.exclusion_reason IS NULL) AS clean_stage_rows,
       COUNT(f.listing_key)                                                AS fact_rows,
       (SELECT COUNT(*) FROM stage.listing l
         WHERE l.snapshot_date = d.full_date AND l.exclusion_reason IS NULL) - COUNT(f.listing_key) AS lost_in_lookup
FROM dwh.dim_date d
LEFT JOIN dwh.fact_listing_snapshot f ON f.date_key = d.date_key
WHERE d.is_snapshot = 1
GROUP BY d.full_date
ORDER BY d.full_date;

-- 2) Dimension sizes
SELECT 'dim_listing' AS dim, COUNT(*) AS rows FROM dwh.dim_listing
UNION ALL SELECT 'dim_host', COUNT(*) FROM dwh.dim_host
UNION ALL SELECT 'dim_district', COUNT(*) FROM dwh.dim_district
UNION ALL SELECT 'dim_room_type', COUNT(*) FROM dwh.dim_room_type
UNION ALL SELECT 'dim_date (snapshots)', COUNT(*) FROM dwh.dim_date WHERE is_snapshot = 1;

-- 3) Two 12-month revenue figures side by side (entire homes with both values)
SELECT d.full_date AS snapshot_date,
       COUNT(*)                                                          AS listings,
       CAST(AVG(f.yearly_revenue_calendar_huf) AS BIGINT)                AS avg_calendar_365d,
       CAST(AVG(f.insideairbnb_revenue_l365d) AS BIGINT)                 AS avg_insideairbnb_l365d,
       CAST(AVG(f.yearly_revenue_calendar_huf) / AVG(f.insideairbnb_revenue_l365d) AS DECIMAL(5,2)) AS ratio,
       CAST(AVG(f.occupancy_365d * 365) AS INT)                          AS avg_nights_calendar,
       AVG(f.insideairbnb_occupancy_l365d)                               AS avg_nights_insideairbnb
FROM dwh.fact_listing_snapshot f
JOIN dwh.dim_date d       ON d.date_key = f.date_key
JOIN dwh.dim_room_type r  ON r.room_type_key = f.room_type_key
WHERE r.room_type = 'Entire home/apt'
  AND f.yearly_revenue_calendar_huf IS NOT NULL AND f.insideairbnb_revenue_l365d IS NOT NULL
GROUP BY d.full_date
ORDER BY d.full_date;

-- 4) District aggregates for the newest snapshot: ranked districts by yield, then "too few listings"
SELECT a.yield_rank, dd.district_name, dd.side, a.active_listings, a.avg_price_huf,
       CAST(a.avg_occupancy_30d * 100 AS DECIMAL(4,1))          AS occ_30d_pct,
       a.avg_monthly_revenue_huf,
       CAST(a.share_professional_hosts * 100 AS DECIMAL(4,1))   AS pro_hosts_pct,
       a.yield_listings,
       ISNULL(CAST(CAST(a.gross_yield * 100 AS DECIMAL(5,1)) AS VARCHAR(20)), a.yield_status) AS gross_yield_pct,
       CAST(a.gross_yield_calendar * 100 AS DECIMAL(5,1))       AS upper_limit_calendar_pct
FROM dwh.agg_district_snapshot a
JOIN dwh.dim_district dd ON dd.district_key = a.district_key
WHERE a.date_key = 20260921
ORDER BY CASE WHEN a.yield_rank IS NULL THEN 1 ELSE 0 END, a.yield_rank, a.active_listings DESC;
