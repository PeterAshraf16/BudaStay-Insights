-- 40_enrich.sql
-- ENRICHMENT: values the source files do not contain, calculated per listing and snapshot.
--   stage.listing_metrics  one row per stage.listing row (same snapshot_date + listing_id)
-- Rules are in docs\design_notes.md ("Enrichment and DWH").
-- Procedure (safe to run again): stage.usp_enrich_listings @SnapshotDate

USE BudaStay;
GO

DROP TABLE IF EXISTS stage.listing_metrics;
GO

CREATE TABLE stage.listing_metrics (
    snapshot_date                DATE           NOT NULL,
    listing_id                   BIGINT         NOT NULL,
    -- metro (SQL Server geography: straight-line distance in metres)
    nearest_metro_stop           NVARCHAR(200)  NULL,
    nearest_metro_lines          NVARCHAR(100)  NULL,
    metro_distance_m             INT            NULL,
    metro_band                   VARCHAR(12)    NULL,   -- '<300 m', '300-600 m', '600-1000 m', '1000 m+'
    -- calendar, next 30 nights after the snapshot date (monthly KPI)
    calendar_nights_30d          INT            NULL,
    unavailable_nights_30d       INT            NULL,
    occupancy_30d                DECIMAL(5,4)   NULL,   -- 0..1, upper estimate (blocked nights count too)
    monthly_revenue_huf          DECIMAL(14,2)  NULL,   -- price x unavailable nights in the next 30 days
    -- calendar, next 365 nights (12-month candidate (a) for the yield)
    calendar_nights_365d         INT            NULL,
    unavailable_nights_365d      INT            NULL,
    occupancy_365d               DECIMAL(5,4)   NULL,
    yearly_revenue_calendar_huf  DECIMAL(14,2)  NULL,   -- price x unavailable nights in the next 365 days
    -- host
    is_professional_host         BIT            NULL,   -- host has 2+ listings in this snapshot
    -- flat size assumption and value (for the gross rental yield)
    flat_m2_assumed              INT            NULL,   -- from bedrooms: 0->30, 1->45, 2->65, 3->85, 4+->110
    flat_value_huf               DECIMAL(16,0)  NULL,   -- m2 x district KSH price per m2
    CONSTRAINT pk_listing_metrics PRIMARY KEY (snapshot_date, listing_id)
);
GO

CREATE OR ALTER PROCEDURE stage.usp_enrich_listings
    @SnapshotDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DELETE stage.listing_metrics WHERE snapshot_date = @SnapshotDate;

    -- calendar windows start the day AFTER the snapshot date (the files start on day 0 or day 1)
    DECLARE @d1   DATE = DATEADD(DAY, 1,   @SnapshotDate);
    DECLARE @d30  DATE = DATEADD(DAY, 30,  @SnapshotDate);
    DECLARE @d365 DATE = DATEADD(DAY, 365, @SnapshotDate);

    WITH cal AS (
        SELECT listing_id,
               SUM(CASE WHEN night <= @d30 THEN 1 ELSE 0 END)                         AS nights_30,
               SUM(CASE WHEN night <= @d30 THEN CAST(unavailable AS INT) ELSE 0 END)  AS unavail_30,
               COUNT(*)                                                               AS nights_365,
               SUM(CAST(unavailable AS INT))                                          AS unavail_365
        FROM stage.calendar
        WHERE snapshot_date = @SnapshotDate
          AND night BETWEEN @d1 AND @d365
        GROUP BY listing_id
    )
    INSERT stage.listing_metrics
    SELECT l.snapshot_date, l.listing_id,
           m.stop_name, m.metro_lines, m.distance_m,
           CASE WHEN m.distance_m < 300  THEN '<300 m'
                WHEN m.distance_m < 600  THEN '300-600 m'
                WHEN m.distance_m < 1000 THEN '600-1000 m'
                WHEN m.distance_m IS NOT NULL THEN '1000 m+' END,
           c.nights_30, c.unavail_30,
           CAST(1.0 * c.unavail_30 / NULLIF(c.nights_30, 0) AS DECIMAL(5,4)),
           l.price_huf * c.unavail_30,
           c.nights_365, c.unavail_365,
           CAST(1.0 * c.unavail_365 / NULLIF(c.nights_365, 0) AS DECIMAL(5,4)),
           l.price_huf * c.unavail_365,
           CASE WHEN l.host_listings_count >= 2 THEN 1 WHEN l.host_listings_count = 1 THEN 0 END,
           f.m2,
           f.m2 * d.ksh_price_per_m2_huf
    FROM stage.listing l
    LEFT JOIN cal c            ON c.listing_id = l.listing_id
    LEFT JOIN stage.district d ON d.district_no = l.district_no
    -- nearest metro stop: compare the listing's point with every metro stop, keep the closest
    OUTER APPLY (
        SELECT TOP (1) s.stop_name, s.metro_lines,
               CAST(ROUND(s.location.STDistance(l.location), 0) AS INT) AS distance_m
        FROM stage.bkk_rail_stop s
        WHERE s.is_metro = 1
        ORDER BY s.location.STDistance(l.location)
    ) m
    -- flat size assumption from the number of bedrooms (NULL bedrooms -> no flat value)
    CROSS APPLY (
        SELECT CASE WHEN l.bedrooms IS NULL THEN NULL
                    WHEN l.bedrooms = 0 THEN 30
                    WHEN l.bedrooms = 1 THEN 45
                    WHEN l.bedrooms = 2 THEN 65
                    WHEN l.bedrooms = 3 THEN 85
                    ELSE 110 END AS m2
    ) f
    WHERE l.snapshot_date = @SnapshotDate
      AND l.copy_no = 1;
END;
GO
