/* 60_reporting_views.sql
   Small reporting views in dwh for Power BI. They add display columns only (labels, bands and
   sort orders); every number still comes from the star schema tables built by 50_dwh.sql.
   Power BI imports these three views instead of dim_date, dim_listing and fact_listing_snapshot.
   Safe to re-run. */
USE BudaStay;
GO

/* Date dimension, only the 4 snapshot dates (dim_date has 1,095 calendar days), plus the key of
   the previous COMPLETE snapshot, used for the KPI trend (March 2026 is a known incomplete file). */
CREATE OR ALTER VIEW dwh.v_dim_snapshot AS
SELECT d.date_key,
       d.full_date,
       d.snapshot_label,
       d.snapshot_label + CASE WHEN d.is_complete_snapshot = 0 THEN ' *' ELSE '' END AS trend_label,
       ROW_NUMBER() OVER (ORDER BY d.date_key) AS snapshot_order,          -- sort column for labels
       d.has_price,
       d.is_complete_snapshot,
       (SELECT MAX(p.date_key) FROM dwh.dim_date p
        WHERE p.is_snapshot = 1 AND p.is_complete_snapshot = 1
          AND p.date_key < d.date_key) AS previous_complete_date_key
FROM dwh.dim_date d
WHERE d.is_snapshot = 1;
GO

/* Listing dimension with a unique label for the drill-down (listing names are not unique). */
CREATE OR ALTER VIEW dwh.v_dim_listing AS
SELECT l.listing_key,
       l.listing_id,
       l.listing_name,
       LEFT(COALESCE(l.listing_name, N'(no name)'), 60)
           + N' (' + CAST(l.listing_id AS NVARCHAR(20)) + N')' AS listing_label,
       l.listing_url,
       l.property_type,
       l.latitude,
       l.longitude
FROM dwh.dim_listing l;
GO

/* Fact table with the bands for the "Price drivers" page and the yield flag.
   in_yield_calc repeats the rule of dwh.usp_build_district_agg: entire homes with a flat value
   and both 12-month revenue figures. */
CREATE OR ALTER VIEW dwh.v_fact_listing_snapshot AS
SELECT f.*,
       CASE f.metro_band WHEN '<300 m' THEN 1 WHEN '300-600 m' THEN 2
                         WHEN '600-1000 m' THEN 3 WHEN '1000 m+' THEN 4 END AS metro_band_order,
       CASE WHEN f.bedrooms IS NULL THEN 'unknown'
            WHEN f.bedrooms = 0 THEN '0 (studio)'
            WHEN f.bedrooms >= 4 THEN '4+'
            ELSE CAST(f.bedrooms AS VARCHAR(2)) END AS bedrooms_band,
       CASE WHEN f.bedrooms IS NULL THEN 9
            WHEN f.bedrooms >= 4 THEN 4
            ELSE f.bedrooms END AS bedrooms_band_order,
       CASE WHEN f.number_of_reviews IS NULL THEN 'unknown'
            WHEN f.number_of_reviews = 0 THEN '0'
            WHEN f.number_of_reviews < 10 THEN '1-9'
            WHEN f.number_of_reviews < 50 THEN '10-49'
            WHEN f.number_of_reviews < 200 THEN '50-199'
            ELSE '200+' END AS reviews_band,
       CASE WHEN f.number_of_reviews IS NULL THEN 9
            WHEN f.number_of_reviews = 0 THEN 1
            WHEN f.number_of_reviews < 10 THEN 2
            WHEN f.number_of_reviews < 50 THEN 3
            WHEN f.number_of_reviews < 200 THEN 4
            ELSE 5 END AS reviews_band_order,
       CASE WHEN r.room_type = 'Entire home/apt'
             AND f.flat_value_huf > 0
             AND f.yearly_revenue_calendar_huf IS NOT NULL
             AND f.insideairbnb_revenue_l365d IS NOT NULL
            THEN 1 ELSE 0 END AS in_yield_calc
FROM dwh.fact_listing_snapshot f
JOIN dwh.dim_room_type r ON r.room_type_key = f.room_type_key;
GO
