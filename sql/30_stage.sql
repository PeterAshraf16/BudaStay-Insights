-- 30_stage.sql
-- STAGE layer: cleaned and typed data (data cleansing in the staging area).
--   stage.district       23 Budapest districts: Buda/Pest side, boundary polygon, KSH price per m2
--   stage.listing        one row per listing per snapshot, typed, with a map point and exclusion_reason
--   stage.calendar       one row per listing per night, typed; unavailable = 1/0
--   stage.bkk_rail_stop  metro and tram stops with their lines and a map point
-- Bad rows are MARKED (exclusion_reason), not deleted, so we can count what each rule removed.
-- The rules are written down in docs\design_notes.md.
-- Procedures (all safe to run again):
--   stage.usp_build_districts, stage.usp_clean_bkk,
--   stage.usp_clean_listings @SnapshotDate, stage.usp_clean_calendar @SnapshotDate

USE BudaStay;
GO

DROP TABLE IF EXISTS stage.listing, stage.calendar, stage.district, stage.bkk_rail_stop;
GO

CREATE TABLE stage.district (
    district_no           TINYINT       NOT NULL PRIMARY KEY,   -- 1..23
    roman                 VARCHAR(5)    NOT NULL,               -- 'VII'
    district_name         NVARCHAR(50)  NOT NULL,               -- 'VII. kerület' (as in Airbnb)
    side                  VARCHAR(4)    NOT NULL,               -- 'Buda' or 'Pest'
    boundary              GEOGRAPHY     NULL,                   -- polygon from neighbourhoods.geojson
    area_km2              DECIMAL(8,2)  NULL,
    ksh_price_per_m2_huf  INT           NULL,                   -- KSH 2025 average price, Ft per m2
    ksh_price_source      VARCHAR(30)   NULL,                   -- 'apartment building' or 'all flats'
    ksh_sales_count       INT           NULL                    -- number of sales behind that average
);

CREATE TABLE stage.listing (
    snapshot_date               DATE           NOT NULL,
    listing_id                  BIGINT         NOT NULL,
    listing_url                 NVARCHAR(200)  NULL,
    listing_name                NVARCHAR(500)  NULL,
    host_id                     BIGINT         NULL,
    host_name                   NVARCHAR(200)  NULL,
    host_since                  DATE           NULL,
    host_is_superhost           BIT            NULL,
    host_listings_count         INT            NULL,   -- calculated_host_listings_count
    host_entire_home_count      INT            NULL,   -- calculated_host_listings_count_entire_homes
    district_name               NVARCHAR(50)   NULL,   -- neighbourhood_cleansed
    district_no                 TINYINT        NULL,   -- looked up in stage.district
    latitude                    DECIMAL(9,6)   NULL,
    longitude                   DECIMAL(9,6)   NULL,
    location                    GEOGRAPHY      NULL,
    property_type               NVARCHAR(100)  NULL,
    room_type                   NVARCHAR(50)   NULL,
    accommodates                INT            NULL,
    bathrooms                   DECIMAL(4,1)   NULL,
    bedrooms                    INT            NULL,
    beds                        INT            NULL,
    price_huf                   DECIMAL(12,2)  NULL,   -- per night; NULL where the file has no price
    minimum_nights              INT            NULL,
    availability_365            INT            NULL,
    has_availability            BIT            NULL,
    number_of_reviews           INT            NULL,
    number_of_reviews_ltm       INT            NULL,   -- reviews in the last 12 months
    first_review                DATE           NULL,
    last_review                 DATE           NULL,
    review_scores_rating        DECIMAL(4,2)   NULL,
    estimated_occupancy_l365d   INT            NULL,   -- Airbnb's own estimate, nights per year
    estimated_revenue_l365d     DECIMAL(14,2)  NULL,   -- Airbnb's own estimate, Ft per year
    exclusion_reason            VARCHAR(20)    NULL,   -- NULL = clean; else duplicate/inactive/long_term/price_outlier
    copy_no                     INT            NOT NULL DEFAULT 1,  -- 1 = first copy; >1 only for duplicates
    CONSTRAINT pk_stage_listing PRIMARY KEY (snapshot_date, listing_id, copy_no)
);

CREATE TABLE stage.calendar (
    snapshot_date  DATE    NOT NULL,
    listing_id     BIGINT  NOT NULL,
    night          DATE    NOT NULL,
    unavailable    BIT     NOT NULL   -- 1 = not available (booked OR blocked by the host), 0 = free
);
CREATE CLUSTERED INDEX cx_stage_calendar ON stage.calendar (snapshot_date, listing_id, night);

CREATE TABLE stage.bkk_rail_stop (
    stop_id         NVARCHAR(50)   NOT NULL PRIMARY KEY,
    stop_name       NVARCHAR(200)  NOT NULL,
    parent_station  NVARCHAR(50)   NULL,
    latitude        DECIMAL(9,6)   NOT NULL,
    longitude       DECIMAL(9,6)   NOT NULL,
    location        GEOGRAPHY      NOT NULL,
    is_metro        BIT            NOT NULL,
    is_tram         BIT            NOT NULL,
    metro_lines     NVARCHAR(100)  NULL,    -- e.g. 'M2, M4'
    tram_lines      NVARCHAR(400)  NULL     -- e.g. '4, 6'
);
GO

/* ---------- Districts: GeoJSON boundary + KSH price ---------- */
CREATE OR ALTER PROCEDURE stage.usp_build_districts
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    TRUNCATE TABLE stage.district;

    -- the newest snapshot that has a neighbourhoods file
    DECLARE @snap DATE = (SELECT MAX(snapshot_date) FROM raw.airbnb_neighbourhoods);

    WITH roman AS (
        SELECT * FROM (VALUES (1,'I'),(2,'II'),(3,'III'),(4,'IV'),(5,'V'),(6,'VI'),(7,'VII'),(8,'VIII'),
            (9,'IX'),(10,'X'),(11,'XI'),(12,'XII'),(13,'XIII'),(14,'XIV'),(15,'XV'),(16,'XVI'),(17,'XVII'),
            (18,'XVIII'),(19,'XIX'),(20,'XX'),(21,'XXI'),(22,'XXII'),(23,'XXIII')) v(district_no, roman)
    ),
    -- GeoJSON coordinates -> WKT text that SQL Server understands:
    --   [[[[19.07,47.40],[19.06,47.40]]]]  ->  MULTIPOLYGON(((19.07 47.40, 19.06 47.40)))
    -- placeholders first, because the separators themselves contain commas
    geo AS (
        SELECT n.neighbourhood,
               JSON_VALUE(n.geometry_json, '$.type') AS geo_type,
               REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
                   JSON_QUERY(n.geometry_json, '$.coordinates'),
                   ' ', ''),
                   ']]],[[[', '#P#'),       -- between polygons
                   ']],[[',   '#R#'),       -- between rings of one polygon
                   '],[',     '#T#'),       -- between points
                   ',', ' '),               -- the comma left inside a point: "lon,lat" -> "lon lat"
                   '#P#', ')),(('), '#R#', '),('), '#T#', ', ') AS coords
        FROM raw.airbnb_neighbourhoods n
        WHERE n.snapshot_date = @snap
    ),
    wkt AS (
        SELECT neighbourhood,
               CASE geo_type
                   WHEN 'MultiPolygon' THEN 'MULTIPOLYGON' + REPLACE(REPLACE(coords, '[[[[', '((('), ']]]]', ')))')
                   WHEN 'Polygon'      THEN 'POLYGON'      + REPLACE(REPLACE(coords, '[[[',  '(('),  ']]]',  '))')
               END AS wkt
        FROM geo
    ),
    ksh AS (
        SELECT TRY_CAST(SUBSTRING(location, 10, 2) AS INT) AS district_no,      -- 'Budapest 07th district'
               TRY_CAST(REPLACE(NULLIF(apartment_building_price, ''), ',', '') AS INT) AS ab_price,
               TRY_CAST(REPLACE(NULLIF(apartment_building_count, ''), ',', '') AS INT) AS ab_count,
               TRY_CAST(REPLACE(NULLIF(all_flats_price, ''), ',', '') AS INT)          AS af_price,
               TRY_CAST(REPLACE(NULLIF(all_flats_count, ''), ',', '') AS INT)          AS af_count
        FROM raw.ksh_flat_prices
        WHERE location LIKE N'Budapest [0-9][0-9]%'
    )
    INSERT stage.district (district_no, roman, district_name, side, boundary, area_km2,
                           ksh_price_per_m2_huf, ksh_price_source, ksh_sales_count)
    SELECT r.district_no, r.roman, w.neighbourhood,
           CASE WHEN r.district_no IN (1, 2, 3, 11, 12, 22) THEN 'Buda' ELSE 'Pest' END,
           g.boundary,
           CAST(g.boundary.STArea() / 1e6 AS DECIMAL(8,2)),
           COALESCE(k.ab_price, k.af_price) * 1000,                               -- thousand Ft -> Ft
           CASE WHEN k.ab_price IS NOT NULL THEN 'apartment building'
                WHEN k.af_price IS NOT NULL THEN 'all flats' END,
           CASE WHEN k.ab_price IS NOT NULL THEN k.ab_count ELSE k.af_count END
    FROM wkt w
    JOIN roman r ON r.roman = LEFT(w.neighbourhood, CHARINDEX('.', w.neighbourhood) - 1)  -- 'VII. kerület' -> 'VII'
    LEFT JOIN ksh k ON k.district_no = r.district_no
    -- build the polygon; if the ring order makes it "the whole world minus the district", flip it
    CROSS APPLY (SELECT geography::STGeomFromText(w.wkt, 4326).MakeValid() AS g0) a
    CROSS APPLY (SELECT CASE WHEN a.g0.EnvelopeAngle() > 90 THEN a.g0.ReorientObject() ELSE a.g0 END AS boundary) g;
END;
GO

/* ---------- Listings, one snapshot ---------- */
CREATE OR ALTER PROCEDURE stage.usp_clean_listings
    @SnapshotDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DELETE stage.listing WHERE snapshot_date = @SnapshotDate;

    WITH typed AS (
        SELECT r.snapshot_date,
               TRY_CAST(r.id AS BIGINT)                                   AS listing_id,
               LEFT(r.listing_url, 200)                                   AS listing_url,
               LEFT(r.name, 500)                                          AS listing_name,
               TRY_CAST(r.host_id AS BIGINT)                              AS host_id,
               LEFT(r.host_name, 200)                                     AS host_name,
               TRY_CAST(r.host_since AS DATE)                             AS host_since,
               CASE r.host_is_superhost WHEN 't' THEN 1 WHEN 'f' THEN 0 END AS host_is_superhost,
               TRY_CAST(r.calculated_host_listings_count AS INT)          AS host_listings_count,
               TRY_CAST(r.calculated_host_listings_count_entire_homes AS INT) AS host_entire_home_count,
               LEFT(r.neighbourhood_cleansed, 50)                         AS district_name,
               TRY_CAST(r.latitude  AS DECIMAL(9,6))                      AS latitude,
               TRY_CAST(r.longitude AS DECIMAL(9,6))                      AS longitude,
               LEFT(r.property_type, 100)                                 AS property_type,
               LEFT(r.room_type, 50)                                      AS room_type,
               TRY_CAST(r.accommodates AS INT)                            AS accommodates,
               TRY_CAST(r.bathrooms AS DECIMAL(4,1))                      AS bathrooms,
               TRY_CAST(r.bedrooms AS INT)                                AS bedrooms,
               TRY_CAST(r.beds AS INT)                                    AS beds,
               TRY_CAST(REPLACE(REPLACE(r.price, '$', ''), ',', '') AS DECIMAL(12,2)) AS price_huf,  -- '$35,109.00'
               TRY_CAST(r.minimum_nights AS INT)                          AS minimum_nights,
               TRY_CAST(r.availability_365 AS INT)                        AS availability_365,
               CASE r.has_availability WHEN 't' THEN 1 WHEN 'f' THEN 0 END AS has_availability,
               TRY_CAST(r.number_of_reviews AS INT)                       AS number_of_reviews,
               TRY_CAST(r.number_of_reviews_ltm AS INT)                   AS number_of_reviews_ltm,
               TRY_CAST(r.first_review AS DATE)                           AS first_review,
               TRY_CAST(r.last_review AS DATE)                            AS last_review,
               TRY_CAST(r.review_scores_rating AS DECIMAL(4,2))           AS review_scores_rating,
               TRY_CAST(r.estimated_occupancy_l365d AS INT)               AS estimated_occupancy_l365d,
               TRY_CAST(r.estimated_revenue_l365d AS DECIMAL(14,2))       AS estimated_revenue_l365d,
               -- 1 for the first copy of an id, 2, 3... for duplicates (newest scrape first)
               ROW_NUMBER() OVER (PARTITION BY r.id ORDER BY r.last_scraped DESC) AS copy_no
        FROM raw.airbnb_listings r
        WHERE r.snapshot_date = @SnapshotDate
    )
    INSERT stage.listing (snapshot_date, listing_id, listing_url, listing_name, host_id, host_name,
           host_since, host_is_superhost, host_listings_count, host_entire_home_count, district_name,
           district_no, latitude, longitude, location, property_type, room_type, accommodates,
           bathrooms, bedrooms, beds, price_huf, minimum_nights, availability_365, has_availability,
           number_of_reviews, number_of_reviews_ltm, first_review, last_review, review_scores_rating,
           estimated_occupancy_l365d, estimated_revenue_l365d, exclusion_reason, copy_no)
    SELECT t.snapshot_date, t.listing_id, t.listing_url, t.listing_name, t.host_id, t.host_name,
           t.host_since, t.host_is_superhost, t.host_listings_count, t.host_entire_home_count, t.district_name,
           d.district_no,                                               -- lookup: 'VII. kerület' -> 7
           t.latitude, t.longitude,
           CASE WHEN t.latitude IS NOT NULL AND t.longitude IS NOT NULL
                THEN geography::Point(t.latitude, t.longitude, 4326) END,
           t.property_type, t.room_type, t.accommodates,
           t.bathrooms, t.bedrooms, t.beds, t.price_huf, t.minimum_nights, t.availability_365, t.has_availability,
           t.number_of_reviews, t.number_of_reviews_ltm, t.first_review, t.last_review, t.review_scores_rating,
           t.estimated_occupancy_l365d, t.estimated_revenue_l365d,
           -- cleaning rules, first match wins (see docs\design_notes.md)
           CASE WHEN t.copy_no > 1                                             THEN 'duplicate'
                WHEN ISNULL(t.has_availability, 0) = 0 OR t.availability_365 = 0 THEN 'inactive'
                WHEN t.minimum_nights >= 30                                    THEN 'long_term'
                WHEN t.price_huf < 5000 OR t.price_huf > 500000                THEN 'price_outlier'
           END,
           t.copy_no
    FROM typed t
    LEFT JOIN stage.district d ON d.district_name = t.district_name
    WHERE t.listing_id IS NOT NULL;
END;
GO

/* ---------- Calendar, one snapshot ---------- */
CREATE OR ALTER PROCEDURE stage.usp_clean_calendar
    @SnapshotDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DELETE stage.calendar WHERE snapshot_date = @SnapshotDate;

    INSERT stage.calendar WITH (TABLOCK) (snapshot_date, listing_id, night, unavailable)
    SELECT c.snapshot_date,
           TRY_CAST(c.listing_id AS BIGINT),
           TRY_CAST(c.date AS DATE),
           CASE c.available WHEN 'f' THEN 1 ELSE 0 END      -- 'f' = not available (booked or blocked)
    FROM raw.airbnb_calendar c
    WHERE c.snapshot_date = @SnapshotDate
      AND TRY_CAST(c.listing_id AS BIGINT) IS NOT NULL
      AND TRY_CAST(c.date AS DATE) IS NOT NULL
      AND c.available IN ('t', 'f');
END;
GO

/* ---------- BKK: keep only stops served by metro (route_type 1) or tram (route_type 0) ---------- */
CREATE OR ALTER PROCEDURE stage.usp_clean_bkk
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    TRUNCATE TABLE stage.bkk_rail_stop;

    WITH rail_route AS (
        SELECT route_id, route_short_name,
               CASE route_type WHEN '1' THEN 'metro' WHEN '0' THEN 'tram' END AS mode
        FROM raw.bkk_routes
        WHERE route_type IN ('0', '1')
    ),
    rail_trip AS (
        SELECT CAST(t.trip_id AS VARCHAR(50)) AS trip_id, r.route_short_name, r.mode
        FROM raw.bkk_trips t
        JOIN rail_route r ON r.route_id = t.route_id
    ),
    stop_line AS (      -- which line stops where (from the timetable)
        SELECT DISTINCT CAST(st.stop_id AS NVARCHAR(50)) AS stop_id, rt.route_short_name, rt.mode
        FROM raw.bkk_stop_times st
        JOIN rail_trip rt ON rt.trip_id = st.trip_id
    ),
    per_stop AS (
        SELECT stop_id,
               MAX(CASE WHEN mode = 'metro' THEN 1 ELSE 0 END) AS is_metro,
               MAX(CASE WHEN mode = 'tram'  THEN 1 ELSE 0 END) AS is_tram,
               STRING_AGG(CASE WHEN mode = 'metro' THEN route_short_name END, ', ')
                   WITHIN GROUP (ORDER BY route_short_name) AS metro_lines,
               STRING_AGG(CASE WHEN mode = 'tram' THEN route_short_name END, ', ')
                   WITHIN GROUP (ORDER BY route_short_name) AS tram_lines
        FROM stop_line
        GROUP BY stop_id
    )
    INSERT stage.bkk_rail_stop (stop_id, stop_name, parent_station, latitude, longitude, location,
                                is_metro, is_tram, metro_lines, tram_lines)
    SELECT s.stop_id, s.stop_name, NULLIF(s.parent_station, ''),
           TRY_CAST(s.stop_lat AS DECIMAL(9,6)), TRY_CAST(s.stop_lon AS DECIMAL(9,6)),
           geography::Point(TRY_CAST(s.stop_lat AS FLOAT), TRY_CAST(s.stop_lon AS FLOAT), 4326),
           p.is_metro, p.is_tram, p.metro_lines, p.tram_lines
    FROM per_stop p
    JOIN raw.bkk_stops s ON s.stop_id = p.stop_id
    WHERE TRY_CAST(s.stop_lat AS FLOAT) IS NOT NULL AND TRY_CAST(s.stop_lon AS FLOAT) IS NOT NULL;
END;
GO
