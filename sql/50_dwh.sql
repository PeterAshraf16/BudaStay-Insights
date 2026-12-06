-- 50_dwh.sql
-- DWH layer: star schema that Power BI reads.
--   Fact:       dwh.fact_listing_snapshot   grain = one clean listing in one snapshot
--   Dimensions: dwh.dim_date, dwh.dim_district, dwh.dim_room_type, dwh.dim_host, dwh.dim_listing
--   Aggregate:  dwh.agg_district_snapshot   one row per district per snapshot (incl. rental yield)
-- Dimensions get SURROGATE KEYS (IDENTITY). Dimension loads use MERGE: new business keys are
-- inserted, changed descriptions overwritten (SCD type 1). The fact load looks the surrogate keys
-- up by the business keys (listing_id, host_id, district_no, room_type).
-- Values that change between snapshots (price, host listing count, metro distance, ...) are in the fact.
-- Procedures (safe to run again):
--   dwh.usp_load_dimensions, dwh.usp_load_fact @SnapshotDate, dwh.usp_build_district_agg @SnapshotDate

USE BudaStay;
GO

DROP TABLE IF EXISTS dwh.agg_district_snapshot, dwh.fact_listing_snapshot,
                     dwh.dim_date, dwh.dim_district, dwh.dim_room_type, dwh.dim_host, dwh.dim_listing;
GO

CREATE TABLE dwh.dim_date (
    date_key              INT          NOT NULL PRIMARY KEY,   -- yyyymmdd, e.g. 20260921
    full_date             DATE         NOT NULL,
    [year]                SMALLINT     NOT NULL,
    [quarter]             TINYINT      NOT NULL,
    [month]               TINYINT      NOT NULL,
    month_name            VARCHAR(10)  NOT NULL,
    is_snapshot           BIT          NOT NULL,               -- 1 = an Inside Airbnb snapshot date
    snapshot_label        VARCHAR(20)  NULL,                   -- e.g. '2026-09 (Sep)'
    has_price             BIT          NULL,                   -- snapshot file contains prices
    is_complete_snapshot  BIT          NULL                    -- 0 = known incomplete file (2026-03-29)
);

CREATE TABLE dwh.dim_district (
    district_key          INT IDENTITY(1,1) PRIMARY KEY,
    district_no           TINYINT       NOT NULL UNIQUE,       -- business key
    roman                 VARCHAR(5)    NOT NULL,
    district_name         NVARCHAR(50)  NOT NULL,
    side                  VARCHAR(4)    NOT NULL,              -- Buda / Pest (top of the drill-down)
    area_km2              DECIMAL(8,2)  NULL,
    ksh_price_per_m2_huf  INT           NULL,
    ksh_price_source      VARCHAR(30)   NULL,
    centre_latitude       DECIMAL(9,6)  NULL,                  -- for Power BI maps
    centre_longitude      DECIMAL(9,6)  NULL
);

CREATE TABLE dwh.dim_room_type (
    room_type_key         INT IDENTITY(1,1) PRIMARY KEY,
    room_type             NVARCHAR(50)  NOT NULL UNIQUE        -- business key
);

CREATE TABLE dwh.dim_host (
    host_key              INT IDENTITY(1,1) PRIMARY KEY,
    host_id               BIGINT        NOT NULL UNIQUE,       -- business key
    host_name             NVARCHAR(200) NULL,
    host_since            DATE          NULL,
    host_is_superhost     BIT           NULL
);

CREATE TABLE dwh.dim_listing (
    listing_key           INT IDENTITY(1,1) PRIMARY KEY,
    listing_id            BIGINT        NOT NULL UNIQUE,       -- business key
    listing_name          NVARCHAR(500) NULL,
    listing_url           NVARCHAR(200) NULL,
    property_type         NVARCHAR(100) NULL,
    latitude              DECIMAL(9,6)  NULL,
    longitude             DECIMAL(9,6)  NULL
);

CREATE TABLE dwh.fact_listing_snapshot (
    date_key                        INT            NOT NULL REFERENCES dwh.dim_date (date_key),
    listing_key                     INT            NOT NULL REFERENCES dwh.dim_listing (listing_key),
    host_key                        INT            NOT NULL REFERENCES dwh.dim_host (host_key),
    district_key                    INT            NOT NULL REFERENCES dwh.dim_district (district_key),
    room_type_key                   INT            NOT NULL REFERENCES dwh.dim_room_type (room_type_key),
    -- listing in this snapshot
    price_huf                       DECIMAL(12,2)  NULL,      -- per night; NULL in Dec/Mar files
    accommodates                    INT            NULL,
    bedrooms                        INT            NULL,
    number_of_reviews               INT            NULL,
    number_of_reviews_ltm           INT            NULL,
    review_scores_rating            DECIMAL(4,2)   NULL,
    -- host in this snapshot
    host_listings_count             INT            NULL,
    is_professional_host            TINYINT        NULL,      -- 1/0, so SUM and AVERAGE work
    -- metro
    metro_distance_m                INT            NULL,
    metro_band                      VARCHAR(12)    NULL,
    nearest_metro_stop              NVARCHAR(200)  NULL,
    -- our calendar estimates (upper estimates: blocked nights count as unavailable)
    occupancy_30d                   DECIMAL(5,4)   NULL,
    unavailable_nights_30d          INT            NULL,
    monthly_revenue_huf             DECIMAL(14,2)  NULL,
    occupancy_365d                  DECIMAL(5,4)   NULL,
    yearly_revenue_calendar_huf     DECIMAL(14,2)  NULL,
    -- Inside Airbnb's own estimates (calculated by Inside Airbnb from reviews)
    insideairbnb_occupancy_l365d    INT            NULL,      -- nights in the last 365 days
    insideairbnb_revenue_l365d      DECIMAL(14,2)  NULL,      -- Ft in the last 365 days
    -- flat value assumption (for the rental yield)
    flat_m2_assumed                 INT            NULL,
    flat_value_huf                  DECIMAL(16,0)  NULL,
    CONSTRAINT pk_fact_listing_snapshot PRIMARY KEY (date_key, listing_key)
);

CREATE TABLE dwh.agg_district_snapshot (
    date_key                         INT            NOT NULL REFERENCES dwh.dim_date (date_key),
    district_key                     INT            NOT NULL REFERENCES dwh.dim_district (district_key),
    active_listings                  INT            NOT NULL,
    entire_home_listings             INT            NOT NULL,
    avg_price_huf                    DECIMAL(12,0)  NULL,
    avg_occupancy_30d                DECIMAL(5,4)   NULL,
    avg_monthly_revenue_huf          DECIMAL(14,0)  NULL,
    share_professional_hosts         DECIMAL(5,4)   NULL,     -- share of listings run by 2+ listing hosts
    -- rental yield, entire homes with price, bedrooms and district price only (yield_listings)
    yield_listings                   INT            NULL,
    avg_flat_value_huf               DECIMAL(16,0)  NULL,
    avg_yearly_revenue_calendar_huf  DECIMAL(14,0)  NULL,
    avg_yearly_revenue_insideairbnb_huf DECIMAL(14,0) NULL,
    gross_yield_calendar             DECIMAL(6,4)   NULL,     -- UPPER LIMIT: sum(calendar revenue) / sum(flat value)
    gross_yield_insideairbnb         DECIMAL(6,4)   NULL,     -- sum(Inside Airbnb revenue) / sum(flat value)
    gross_yield                      DECIMAL(6,4)   NULL,     -- the yield we report = Inside Airbnb figure
    yield_status                     VARCHAR(20)    NOT NULL, -- 'ranked' or 'too few listings' (< 20 yield_listings)
    yield_rank                       INT            NULL,     -- 1 = best gross_yield among ranked districts
    CONSTRAINT pk_agg_district_snapshot PRIMARY KEY (date_key, district_key)
);
GO

/* ---------- Dimensions ---------- */
CREATE OR ALTER PROCEDURE dwh.usp_load_dimensions
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;

    -- dim_date: every day of 2025-2027, snapshot days marked
    IF NOT EXISTS (SELECT 1 FROM dwh.dim_date)
    BEGIN
        WITH n AS (SELECT TOP (DATEDIFF(DAY, '2025-01-01', '2027-12-31') + 1)
                          ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
                   FROM sys.all_objects a CROSS JOIN sys.all_objects b)
        INSERT dwh.dim_date (date_key, full_date, [year], [quarter], [month], month_name, is_snapshot)
        SELECT CONVERT(INT, CONVERT(CHAR(8), d, 112)), d, YEAR(d), DATEPART(QUARTER, d), MONTH(d),
               LEFT(DATENAME(MONTH, d), 10), 0
        FROM n CROSS APPLY (SELECT DATEADD(DAY, n.i, CAST('2025-01-01' AS DATE)) AS d) x;
    END;
    UPDATE dd
    SET is_snapshot          = 1,
        snapshot_label       = CONCAT(FORMAT(dd.full_date, 'yyyy-MM'), ' (', LEFT(dd.month_name, 3), ')'),
        has_price            = CASE WHEN EXISTS (SELECT 1 FROM stage.listing l
                                                 WHERE l.snapshot_date = dd.full_date AND l.price_huf IS NOT NULL)
                                    THEN 1 ELSE 0 END,
        is_complete_snapshot = CASE WHEN dd.full_date = '2026-03-29' THEN 0 ELSE 1 END  -- see docs\design_notes.md
    FROM dwh.dim_date dd
    WHERE dd.full_date IN (SELECT DISTINCT snapshot_date FROM stage.listing);

    -- dim_district
    MERGE dwh.dim_district AS t
    USING (SELECT district_no, roman, district_name, side, area_km2, ksh_price_per_m2_huf, ksh_price_source,
                  CAST(boundary.EnvelopeCenter().Lat  AS DECIMAL(9,6)) AS lat,
                  CAST(boundary.EnvelopeCenter().Long AS DECIMAL(9,6)) AS lon
           FROM stage.district) AS s
    ON t.district_no = s.district_no
    WHEN MATCHED THEN UPDATE SET roman = s.roman, district_name = s.district_name, side = s.side,
         area_km2 = s.area_km2, ksh_price_per_m2_huf = s.ksh_price_per_m2_huf,
         ksh_price_source = s.ksh_price_source, centre_latitude = s.lat, centre_longitude = s.lon
    WHEN NOT MATCHED THEN INSERT (district_no, roman, district_name, side, area_km2, ksh_price_per_m2_huf,
         ksh_price_source, centre_latitude, centre_longitude)
         VALUES (s.district_no, s.roman, s.district_name, s.side, s.area_km2, s.ksh_price_per_m2_huf,
                 s.ksh_price_source, s.lat, s.lon);

    -- dim_room_type
    MERGE dwh.dim_room_type AS t
    USING (SELECT DISTINCT room_type FROM stage.listing WHERE room_type IS NOT NULL) AS s
    ON t.room_type = s.room_type
    WHEN NOT MATCHED THEN INSERT (room_type) VALUES (s.room_type);

    -- dim_host: description from the host's newest snapshot (SCD type 1)
    MERGE dwh.dim_host AS t
    USING (SELECT host_id, host_name, host_since, host_is_superhost
           FROM (SELECT host_id, host_name, host_since, host_is_superhost,
                        ROW_NUMBER() OVER (PARTITION BY host_id ORDER BY snapshot_date DESC) AS rn
                 FROM stage.listing WHERE host_id IS NOT NULL AND exclusion_reason IS NULL) x
           WHERE rn = 1) AS s
    ON t.host_id = s.host_id
    WHEN MATCHED THEN UPDATE SET host_name = s.host_name, host_since = s.host_since,
         host_is_superhost = s.host_is_superhost
    WHEN NOT MATCHED THEN INSERT (host_id, host_name, host_since, host_is_superhost)
         VALUES (s.host_id, s.host_name, s.host_since, s.host_is_superhost);

    -- dim_listing: description from the listing's newest snapshot (SCD type 1)
    MERGE dwh.dim_listing AS t
    USING (SELECT listing_id, listing_name, listing_url, property_type, latitude, longitude
           FROM (SELECT listing_id, listing_name, listing_url, property_type, latitude, longitude,
                        ROW_NUMBER() OVER (PARTITION BY listing_id ORDER BY snapshot_date DESC) AS rn
                 FROM stage.listing WHERE exclusion_reason IS NULL) x
           WHERE rn = 1) AS s
    ON t.listing_id = s.listing_id
    WHEN MATCHED THEN UPDATE SET listing_name = s.listing_name, listing_url = s.listing_url,
         property_type = s.property_type, latitude = s.latitude, longitude = s.longitude
    WHEN NOT MATCHED THEN INSERT (listing_id, listing_name, listing_url, property_type, latitude, longitude)
         VALUES (s.listing_id, s.listing_name, s.listing_url, s.property_type, s.latitude, s.longitude);
END;
GO

/* ---------- Fact, one snapshot: surrogate key lookups ---------- */
CREATE OR ALTER PROCEDURE dwh.usp_load_fact
    @SnapshotDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @date_key INT = CONVERT(INT, CONVERT(CHAR(8), @SnapshotDate, 112));
    DELETE dwh.agg_district_snapshot WHERE date_key = @date_key;   -- depends on the fact
    DELETE dwh.fact_listing_snapshot WHERE date_key = @date_key;

    INSERT dwh.fact_listing_snapshot
    SELECT @date_key,
           dl.listing_key, dh.host_key, dd.district_key, dr.room_type_key,     -- looked up below
           l.price_huf, l.accommodates, l.bedrooms, l.number_of_reviews, l.number_of_reviews_ltm,
           l.review_scores_rating,
           l.host_listings_count, m.is_professional_host,
           m.metro_distance_m, m.metro_band, m.nearest_metro_stop,
           m.occupancy_30d, m.unavailable_nights_30d, m.monthly_revenue_huf,
           m.occupancy_365d, m.yearly_revenue_calendar_huf,
           l.estimated_occupancy_l365d, l.estimated_revenue_l365d,
           m.flat_m2_assumed, m.flat_value_huf
    FROM stage.listing l
    JOIN stage.listing_metrics m ON m.snapshot_date = l.snapshot_date AND m.listing_id = l.listing_id
    -- surrogate key lookups: business key -> surrogate key
    JOIN dwh.dim_listing   dl ON dl.listing_id  = l.listing_id
    JOIN dwh.dim_host      dh ON dh.host_id     = l.host_id
    JOIN dwh.dim_district  dd ON dd.district_no = l.district_no
    JOIN dwh.dim_room_type dr ON dr.room_type   = l.room_type
    WHERE l.snapshot_date = @SnapshotDate
      AND l.exclusion_reason IS NULL;          -- only clean rows enter the warehouse
END;
GO

/* ---------- District aggregates, one snapshot ---------- */
CREATE OR ALTER PROCEDURE dwh.usp_build_district_agg
    @SnapshotDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @date_key INT = CONVERT(INT, CONVERT(CHAR(8), @SnapshotDate, 112));
    DECLARE @min_yield_listings INT = 20;      -- below this a district is not ranked (design_notes.md)
    DELETE dwh.agg_district_snapshot WHERE date_key = @date_key;

    INSERT dwh.agg_district_snapshot (date_key, district_key, active_listings, entire_home_listings,
           avg_price_huf, avg_occupancy_30d, avg_monthly_revenue_huf, share_professional_hosts,
           yield_listings, avg_flat_value_huf, avg_yearly_revenue_calendar_huf,
           avg_yearly_revenue_insideairbnb_huf, gross_yield_calendar, gross_yield_insideairbnb,
           yield_status)
    SELECT f.date_key, f.district_key,
           COUNT(*),
           SUM(CASE WHEN r.room_type = 'Entire home/apt' THEN 1 ELSE 0 END),
           AVG(f.price_huf),
           AVG(f.occupancy_30d),
           AVG(f.monthly_revenue_huf),
           AVG(CAST(f.is_professional_host AS DECIMAL(5,4))),
           -- yield: entire homes that have price, flat value and both revenue figures
           SUM(y.ok),
           AVG(CASE WHEN y.ok = 1 THEN f.flat_value_huf END),
           AVG(CASE WHEN y.ok = 1 THEN f.yearly_revenue_calendar_huf END),
           AVG(CASE WHEN y.ok = 1 THEN f.insideairbnb_revenue_l365d END),
           SUM(CASE WHEN y.ok = 1 THEN f.yearly_revenue_calendar_huf END)
               / NULLIF(SUM(CASE WHEN y.ok = 1 THEN f.flat_value_huf END), 0),
           SUM(CASE WHEN y.ok = 1 THEN f.insideairbnb_revenue_l365d END)
               / NULLIF(SUM(CASE WHEN y.ok = 1 THEN f.flat_value_huf END), 0),
           CASE WHEN SUM(y.ok) >= @min_yield_listings THEN 'ranked' ELSE 'too few listings' END
    FROM dwh.fact_listing_snapshot f
    JOIN dwh.dim_room_type r ON r.room_type_key = f.room_type_key
    CROSS APPLY (SELECT CASE WHEN r.room_type = 'Entire home/apt'
                              AND f.flat_value_huf > 0
                              AND f.yearly_revenue_calendar_huf IS NOT NULL
                              AND f.insideairbnb_revenue_l365d IS NOT NULL
                             THEN 1 ELSE 0 END AS ok) y
    WHERE f.date_key = @date_key
    GROUP BY f.date_key, f.district_key;

    -- the reported yield, and the ranking of districts with enough listings
    UPDATE dwh.agg_district_snapshot
    SET gross_yield = CASE WHEN yield_status = 'ranked' THEN gross_yield_insideairbnb END
    WHERE date_key = @date_key;

    WITH r AS (
        SELECT yield_rank, RANK() OVER (ORDER BY gross_yield DESC) AS new_rank
        FROM dwh.agg_district_snapshot
        WHERE date_key = @date_key AND yield_status = 'ranked' AND gross_yield IS NOT NULL
    )
    UPDATE r SET yield_rank = new_rank;
END;
GO
