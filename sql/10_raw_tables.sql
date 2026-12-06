-- 10_raw_tables.sql
-- RAW layer: one table per source file, every column stored as text, nothing changed.
-- Cleaning and data types come later, in the stage layer.
-- The Airbnb tables hold all snapshots; snapshot_date says which file a row came from.
-- BULK INSERT fills a table by column POSITION, so each file is loaded through a "load view"
-- that lists exactly the file's columns in the file's order. Columns outside the view
-- (snapshot_date, loaded_at) are filled by the load procedure / default.
-- Re-running this script drops and recreates the raw tables (raw data can always be reloaded).

USE BudaStay;
GO

DROP VIEW  IF EXISTS raw.v_load_airbnb_listings, raw.v_load_airbnb_listings_85,
                     raw.v_load_airbnb_calendar, raw.v_load_airbnb_reviews;
DROP TABLE IF EXISTS raw.airbnb_listings, raw.airbnb_calendar, raw.airbnb_reviews,
                     raw.airbnb_neighbourhoods, raw.bkk_stops, raw.bkk_routes, raw.bkk_trips,
                     raw.bkk_stop_times, raw.ksh_flat_prices;
GO

/* ---------- Inside Airbnb ---------- */

-- listings.csv: 90 columns in the file (the 2025-12-28 file has 85, without price_quote_*)
CREATE TABLE raw.airbnb_listings (
    id                                            NVARCHAR(MAX) NULL,
    listing_url                                   NVARCHAR(MAX) NULL,
    scrape_id                                     NVARCHAR(MAX) NULL,
    last_scraped                                  NVARCHAR(MAX) NULL,
    source                                        NVARCHAR(MAX) NULL,
    name                                          NVARCHAR(MAX) NULL,
    description                                   NVARCHAR(MAX) NULL,
    neighborhood_overview                         NVARCHAR(MAX) NULL,
    picture_url                                   NVARCHAR(MAX) NULL,
    host_id                                       NVARCHAR(MAX) NULL,
    host_url                                      NVARCHAR(MAX) NULL,
    host_profile_id                               NVARCHAR(MAX) NULL,
    host_profile_url                              NVARCHAR(MAX) NULL,
    host_name                                     NVARCHAR(MAX) NULL,
    host_since                                    NVARCHAR(MAX) NULL,
    hosts_time_as_user_years                      NVARCHAR(MAX) NULL,
    hosts_time_as_user_months                     NVARCHAR(MAX) NULL,
    hosts_time_as_host_years                      NVARCHAR(MAX) NULL,
    hosts_time_as_host_months                     NVARCHAR(MAX) NULL,
    host_location                                 NVARCHAR(MAX) NULL,
    host_about                                    NVARCHAR(MAX) NULL,
    host_response_time                            NVARCHAR(MAX) NULL,
    host_response_rate                            NVARCHAR(MAX) NULL,
    host_acceptance_rate                          NVARCHAR(MAX) NULL,
    host_is_superhost                             NVARCHAR(MAX) NULL,
    host_thumbnail_url                            NVARCHAR(MAX) NULL,
    host_picture_url                              NVARCHAR(MAX) NULL,
    host_neighbourhood                            NVARCHAR(MAX) NULL,
    host_listings_count                           NVARCHAR(MAX) NULL,
    host_total_listings_count                     NVARCHAR(MAX) NULL,
    host_verifications                            NVARCHAR(MAX) NULL,
    host_has_profile_pic                          NVARCHAR(MAX) NULL,
    host_identity_verified                        NVARCHAR(MAX) NULL,
    neighbourhood                                 NVARCHAR(MAX) NULL,
    neighbourhood_cleansed                        NVARCHAR(MAX) NULL,
    neighbourhood_group_cleansed                  NVARCHAR(MAX) NULL,
    latitude                                      NVARCHAR(MAX) NULL,
    longitude                                     NVARCHAR(MAX) NULL,
    property_type                                 NVARCHAR(MAX) NULL,
    room_type                                     NVARCHAR(MAX) NULL,
    accommodates                                  NVARCHAR(MAX) NULL,
    bathrooms                                     NVARCHAR(MAX) NULL,
    bathrooms_text                                NVARCHAR(MAX) NULL,
    bedrooms                                      NVARCHAR(MAX) NULL,
    beds                                          NVARCHAR(MAX) NULL,
    amenities                                     NVARCHAR(MAX) NULL,
    price                                         NVARCHAR(MAX) NULL,
    price_quote_checkin_date                      NVARCHAR(MAX) NULL,
    price_quote_checkout_date                     NVARCHAR(MAX) NULL,
    price_quote_total_price                       NVARCHAR(MAX) NULL,
    price_quote_price_per_night                   NVARCHAR(MAX) NULL,
    price_quote_raw                               NVARCHAR(MAX) NULL,
    minimum_nights                                NVARCHAR(MAX) NULL,
    maximum_nights                                NVARCHAR(MAX) NULL,
    minimum_minimum_nights                        NVARCHAR(MAX) NULL,
    maximum_minimum_nights                        NVARCHAR(MAX) NULL,
    minimum_maximum_nights                        NVARCHAR(MAX) NULL,
    maximum_maximum_nights                        NVARCHAR(MAX) NULL,
    minimum_nights_avg_ntm                        NVARCHAR(MAX) NULL,
    maximum_nights_avg_ntm                        NVARCHAR(MAX) NULL,
    calendar_updated                              NVARCHAR(MAX) NULL,
    has_availability                              NVARCHAR(MAX) NULL,
    availability_30                               NVARCHAR(MAX) NULL,
    availability_60                               NVARCHAR(MAX) NULL,
    availability_90                               NVARCHAR(MAX) NULL,
    availability_365                              NVARCHAR(MAX) NULL,
    calendar_last_scraped                         NVARCHAR(MAX) NULL,
    number_of_reviews                             NVARCHAR(MAX) NULL,
    number_of_reviews_ltm                         NVARCHAR(MAX) NULL,
    number_of_reviews_l30d                        NVARCHAR(MAX) NULL,
    availability_eoy                              NVARCHAR(MAX) NULL,
    number_of_reviews_ly                          NVARCHAR(MAX) NULL,
    estimated_occupancy_l365d                     NVARCHAR(MAX) NULL,
    estimated_revenue_l365d                       NVARCHAR(MAX) NULL,
    first_review                                  NVARCHAR(MAX) NULL,
    last_review                                   NVARCHAR(MAX) NULL,
    review_scores_rating                          NVARCHAR(MAX) NULL,
    review_scores_accuracy                        NVARCHAR(MAX) NULL,
    review_scores_cleanliness                     NVARCHAR(MAX) NULL,
    review_scores_checkin                         NVARCHAR(MAX) NULL,
    review_scores_communication                   NVARCHAR(MAX) NULL,
    review_scores_location                        NVARCHAR(MAX) NULL,
    review_scores_value                           NVARCHAR(MAX) NULL,
    license                                       NVARCHAR(MAX) NULL,
    instant_bookable                              NVARCHAR(MAX) NULL,
    calculated_host_listings_count                NVARCHAR(MAX) NULL,
    calculated_host_listings_count_entire_homes   NVARCHAR(MAX) NULL,
    calculated_host_listings_count_private_rooms  NVARCHAR(MAX) NULL,
    calculated_host_listings_count_shared_rooms   NVARCHAR(MAX) NULL,
    reviews_per_month                             NVARCHAR(MAX) NULL,
    snapshot_date                                 DATE          NULL,
    loaded_at                                     DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE TABLE raw.airbnb_calendar (
    listing_id      VARCHAR(30)  NULL,
    date            VARCHAR(30)  NULL,
    available       VARCHAR(30)  NULL,
    minimum_nights  VARCHAR(30)  NULL,
    maximum_nights  VARCHAR(30)  NULL,
    snapshot_date   DATE         NULL,
    loaded_at       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE raw.airbnb_reviews (           -- visualisations/reviews.csv: one row per review
    listing_id      VARCHAR(30)  NULL,
    date            VARCHAR(30)  NULL,
    snapshot_date   DATE         NULL,
    loaded_at       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE raw.airbnb_neighbourhoods (    -- neighbourhoods.geojson: one row per district
    neighbourhood        NVARCHAR(200) NULL,
    neighbourhood_group  NVARCHAR(200) NULL,
    geometry_json        NVARCHAR(MAX) NULL,   -- the district boundary, still as GeoJSON text
    snapshot_date        DATE          NULL,
    loaded_at            DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME()
);
GO

-- Load views: the file's columns, in the file's order
CREATE VIEW raw.v_load_airbnb_listings AS SELECT
    id,
    listing_url,
    scrape_id,
    last_scraped,
    source,
    name,
    description,
    neighborhood_overview,
    picture_url,
    host_id,
    host_url,
    host_profile_id,
    host_profile_url,
    host_name,
    host_since,
    hosts_time_as_user_years,
    hosts_time_as_user_months,
    hosts_time_as_host_years,
    hosts_time_as_host_months,
    host_location,
    host_about,
    host_response_time,
    host_response_rate,
    host_acceptance_rate,
    host_is_superhost,
    host_thumbnail_url,
    host_picture_url,
    host_neighbourhood,
    host_listings_count,
    host_total_listings_count,
    host_verifications,
    host_has_profile_pic,
    host_identity_verified,
    neighbourhood,
    neighbourhood_cleansed,
    neighbourhood_group_cleansed,
    latitude,
    longitude,
    property_type,
    room_type,
    accommodates,
    bathrooms,
    bathrooms_text,
    bedrooms,
    beds,
    amenities,
    price,
    price_quote_checkin_date,
    price_quote_checkout_date,
    price_quote_total_price,
    price_quote_price_per_night,
    price_quote_raw,
    minimum_nights,
    maximum_nights,
    minimum_minimum_nights,
    maximum_minimum_nights,
    minimum_maximum_nights,
    maximum_maximum_nights,
    minimum_nights_avg_ntm,
    maximum_nights_avg_ntm,
    calendar_updated,
    has_availability,
    availability_30,
    availability_60,
    availability_90,
    availability_365,
    calendar_last_scraped,
    number_of_reviews,
    number_of_reviews_ltm,
    number_of_reviews_l30d,
    availability_eoy,
    number_of_reviews_ly,
    estimated_occupancy_l365d,
    estimated_revenue_l365d,
    first_review,
    last_review,
    review_scores_rating,
    review_scores_accuracy,
    review_scores_cleanliness,
    review_scores_checkin,
    review_scores_communication,
    review_scores_location,
    review_scores_value,
    license,
    instant_bookable,
    calculated_host_listings_count,
    calculated_host_listings_count_entire_homes,
    calculated_host_listings_count_private_rooms,
    calculated_host_listings_count_shared_rooms,
    reviews_per_month
FROM raw.airbnb_listings;
GO
CREATE VIEW raw.v_load_airbnb_listings_85 AS SELECT     -- old format, no price_quote_* columns
    id,
    listing_url,
    scrape_id,
    last_scraped,
    source,
    name,
    description,
    neighborhood_overview,
    picture_url,
    host_id,
    host_url,
    host_profile_id,
    host_profile_url,
    host_name,
    host_since,
    hosts_time_as_user_years,
    hosts_time_as_user_months,
    hosts_time_as_host_years,
    hosts_time_as_host_months,
    host_location,
    host_about,
    host_response_time,
    host_response_rate,
    host_acceptance_rate,
    host_is_superhost,
    host_thumbnail_url,
    host_picture_url,
    host_neighbourhood,
    host_listings_count,
    host_total_listings_count,
    host_verifications,
    host_has_profile_pic,
    host_identity_verified,
    neighbourhood,
    neighbourhood_cleansed,
    neighbourhood_group_cleansed,
    latitude,
    longitude,
    property_type,
    room_type,
    accommodates,
    bathrooms,
    bathrooms_text,
    bedrooms,
    beds,
    amenities,
    price,
    minimum_nights,
    maximum_nights,
    minimum_minimum_nights,
    maximum_minimum_nights,
    minimum_maximum_nights,
    maximum_maximum_nights,
    minimum_nights_avg_ntm,
    maximum_nights_avg_ntm,
    calendar_updated,
    has_availability,
    availability_30,
    availability_60,
    availability_90,
    availability_365,
    calendar_last_scraped,
    number_of_reviews,
    number_of_reviews_ltm,
    number_of_reviews_l30d,
    availability_eoy,
    number_of_reviews_ly,
    estimated_occupancy_l365d,
    estimated_revenue_l365d,
    first_review,
    last_review,
    review_scores_rating,
    review_scores_accuracy,
    review_scores_cleanliness,
    review_scores_checkin,
    review_scores_communication,
    review_scores_location,
    review_scores_value,
    license,
    instant_bookable,
    calculated_host_listings_count,
    calculated_host_listings_count_entire_homes,
    calculated_host_listings_count_private_rooms,
    calculated_host_listings_count_shared_rooms,
    reviews_per_month
FROM raw.airbnb_listings;
GO
CREATE VIEW raw.v_load_airbnb_calendar AS
    SELECT listing_id, date, available, minimum_nights, maximum_nights FROM raw.airbnb_calendar;
GO
CREATE VIEW raw.v_load_airbnb_reviews AS
    SELECT listing_id, date FROM raw.airbnb_reviews;
GO

/* ---------- BKK GTFS (only the current timetable, no snapshots) ---------- */

CREATE TABLE raw.bkk_stops (
    stop_id NVARCHAR(50), stop_name NVARCHAR(200), stop_lat NVARCHAR(30), stop_lon NVARCHAR(30),
    stop_code NVARCHAR(50), location_type NVARCHAR(10), location_sub_type NVARCHAR(50),
    parent_station NVARCHAR(50), wheelchair_boarding NVARCHAR(10)
);
CREATE TABLE raw.bkk_routes (
    agency_id NVARCHAR(50), route_id NVARCHAR(50), route_short_name NVARCHAR(100),
    route_long_name NVARCHAR(400), route_type NVARCHAR(10), route_desc NVARCHAR(400),
    route_color NVARCHAR(10), route_text_color NVARCHAR(10), route_sort_order NVARCHAR(10)
);
CREATE TABLE raw.bkk_trips (
    route_id NVARCHAR(50), trip_id NVARCHAR(50), service_id NVARCHAR(50),
    trip_headsign NVARCHAR(200), direction_id NVARCHAR(10), block_id NVARCHAR(50),
    shape_id NVARCHAR(50), wheelchair_accessible NVARCHAR(10), bikes_allowed NVARCHAR(10)
);
CREATE TABLE raw.bkk_stop_times (           -- the big one (~470 MB file)
    trip_id VARCHAR(50), stop_id VARCHAR(50), arrival_time VARCHAR(10), departure_time VARCHAR(10),
    stop_sequence VARCHAR(10), stop_headsign NVARCHAR(200), pickup_type VARCHAR(10),
    drop_off_type VARCHAR(10), shape_dist_traveled VARCHAR(20)
);
GO

/* ---------- KSH Ingatlanadattár (prices in thousand Ft per m2) ---------- */

CREATE TABLE raw.ksh_flat_prices (
    location                    NVARCHAR(100),  -- "Az ingatlan helye", e.g. "Budapest 01st district"
    family_house_price          NVARCHAR(30),   -- Családi ház átlagár, ezer Ft/m2
    family_house_count          NVARCHAR(30),   -- Családi ház darab
    apartment_building_price    NVARCHAR(30),   -- Többlakásos társasház átlagár, ezer Ft/m2
    apartment_building_count    NVARCHAR(30),   -- Többlakásos társasház darab
    panel_price                 NVARCHAR(30),   -- Lakótelepi panel átlagár, ezer Ft/m2
    panel_count                 NVARCHAR(30),   -- Lakótelepi panel darab
    all_flats_price             NVARCHAR(30),   -- Lakások összesen átlagár, ezer Ft/m2
    all_flats_count             NVARCHAR(30),   -- Lakások összesen darab
    all_flats_rel_spread_pct    NVARCHAR(30)    -- Lakások összesen relatív szórás, %
);
GO
