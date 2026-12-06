-- 20_load_raw.sql
-- Procedures that load the files into the RAW layer with BULK INSERT (like the instructor's
-- RelaciosAdatbazis-BI-rendszer demo). Each procedure first deletes what it loaded before,
-- so running it again gives the same result (no duplicates).
--   raw.usp_load_ksh                    KSH flat prices
--   raw.usp_load_bkk                    BKK GTFS stops, routes, trips, stop_times
--   raw.usp_load_airbnb @SnapshotDate   one Inside Airbnb snapshot
-- Run scripts\extract_raw.ps1 first: BULK INSERT cannot read .gz / .zip files.

USE BudaStay;
GO

-- Helper: BULK INSERT needs the file name as fixed text, so we build the statement as a string.
CREATE OR ALTER PROCEDURE raw.usp_bulk_insert
    @Target  NVARCHAR(300),     -- table or load view
    @File    NVARCHAR(400),     -- full path of the file
    @Options NVARCHAR(1000)     -- the WITH (...) options
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql NVARCHAR(MAX) =
        N'BULK INSERT ' + @Target +
        N' FROM ''' + REPLACE(@File, N'''', N'''''') + N''' WITH (' + @Options + N');';
    EXEC (@sql);
    PRINT CONCAT(@Target, N' <- ', @File);
END;
GO

-- Standard options for a comma-separated UTF-8 file with a header row and LF line endings.
-- MAXERRORS = 0: stop on the first bad row instead of silently skipping it.
CREATE OR ALTER FUNCTION raw.fn_csv_options()
RETURNS NVARCHAR(1000)
AS
BEGIN
    RETURN N'FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, CODEPAGE = ''65001'', '
         + N'ROWTERMINATOR = ''0x0a'', MAXERRORS = 0, TABLOCK';
END;
GO

/* ---------- KSH ---------- */
CREATE OR ALTER PROCEDURE raw.usp_load_ksh
    @DataRoot NVARCHAR(260) = N'C:\BudaStay\data',
    @FileName NVARCHAR(100) = N'ksh_2025_budapest.csv'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    TRUNCATE TABLE raw.ksh_flat_prices;
    DECLARE @file NVARCHAR(400) = @DataRoot + N'\raw\ksh\' + @FileName;
    -- KSH uses semicolons between fields; the first line is the header (it also holds the UTF-8 BOM)
    DECLARE @options NVARCHAR(1000) = REPLACE(raw.fn_csv_options(), N'FIRSTROW', N'FIELDTERMINATOR = '';'', FIRSTROW');
    EXEC raw.usp_bulk_insert N'raw.ksh_flat_prices', @file, @options;
END;
GO

/* ---------- BKK GTFS ---------- */
CREATE OR ALTER PROCEDURE raw.usp_load_bkk
    @DataRoot NVARCHAR(260) = N'C:\BudaStay\data'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @dir NVARCHAR(400) = @DataRoot + N'\extracted\bkk\';
    DECLARE @options NVARCHAR(1000) = raw.fn_csv_options();

    TRUNCATE TABLE raw.bkk_stops;
    TRUNCATE TABLE raw.bkk_routes;
    TRUNCATE TABLE raw.bkk_trips;
    TRUNCATE TABLE raw.bkk_stop_times;

    DECLARE @f NVARCHAR(400);
    SET @f = @dir + N'stops.txt';      EXEC raw.usp_bulk_insert N'raw.bkk_stops',      @f, @options;
    SET @f = @dir + N'routes.txt';     EXEC raw.usp_bulk_insert N'raw.bkk_routes',     @f, @options;
    SET @f = @dir + N'trips.txt';      EXEC raw.usp_bulk_insert N'raw.bkk_trips',      @f, @options;
    SET @f = @dir + N'stop_times.txt'; EXEC raw.usp_bulk_insert N'raw.bkk_stop_times', @f, @options;
END;
GO

/* ---------- Inside Airbnb, one snapshot ---------- */
CREATE OR ALTER PROCEDURE raw.usp_load_airbnb
    @SnapshotDate DATE,
    @DataRoot     NVARCHAR(260) = N'C:\BudaStay\data'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @d       CHAR(10)       = CONVERT(CHAR(10), @SnapshotDate, 23);   -- yyyy-mm-dd
    DECLARE @xdir    NVARCHAR(400)  = @DataRoot + N'\extracted\airbnb\' + @d + N'\';  -- unpacked .gz
    DECLARE @rdir    NVARCHAR(400)  = @DataRoot + N'\raw\airbnb\' + @d + N'\';        -- plain files
    DECLARE @options NVARCHAR(1000) = raw.fn_csv_options();
    DECLARE @f NVARCHAR(400), @exists INT;

    -- 1) Remove this snapshot's earlier load, and rows left without a date by a failed load
    DELETE raw.airbnb_listings       WHERE snapshot_date = @SnapshotDate OR snapshot_date IS NULL;
    DELETE raw.airbnb_calendar       WHERE snapshot_date = @SnapshotDate OR snapshot_date IS NULL;
    DELETE raw.airbnb_reviews        WHERE snapshot_date = @SnapshotDate OR snapshot_date IS NULL;
    DELETE raw.airbnb_neighbourhoods WHERE snapshot_date = @SnapshotDate OR snapshot_date IS NULL;

    -- 2) listings.csv: read the header line to see whether the file has the price_quote_* columns
    --    (90-column format) or not (old 85-column format), then load through the matching view
    SET @f = @xdir + N'listings.csv';
    CREATE TABLE #header (line NVARCHAR(MAX));
    EXEC raw.usp_bulk_insert N'#header', @f,
         N'CODEPAGE = ''65001'', FIELDTERMINATOR = ''0x01'', ROWTERMINATOR = ''0x0a'', LASTROW = 1';
    DECLARE @view NVARCHAR(100) =
        CASE WHEN (SELECT line FROM #header) LIKE N'%price_quote_raw%'
             THEN N'raw.v_load_airbnb_listings' ELSE N'raw.v_load_airbnb_listings_85' END;
    EXEC raw.usp_bulk_insert @view, @f, @options;
    UPDATE raw.airbnb_listings SET snapshot_date = @SnapshotDate WHERE snapshot_date IS NULL;

    -- 3) calendar.csv
    SET @f = @xdir + N'calendar.csv';
    EXEC raw.usp_bulk_insert N'raw.v_load_airbnb_calendar', @f, @options;
    UPDATE raw.airbnb_calendar SET snapshot_date = @SnapshotDate WHERE snapshot_date IS NULL;

    -- 4) reviews.csv (only downloaded for some snapshots, so load it only if it is there)
    SET @f = @rdir + N'reviews.csv';
    EXEC master.dbo.xp_fileexist @f, @exists OUTPUT;
    IF @exists = 1
    BEGIN
        EXEC raw.usp_bulk_insert N'raw.v_load_airbnb_reviews', @f, @options;
        UPDATE raw.airbnb_reviews SET snapshot_date = @SnapshotDate WHERE snapshot_date IS NULL;
    END;

    -- 5) neighbourhoods.geojson: read the whole file as one text value, then split it into one row
    --    per district with OPENJSON (the boundary stays as GeoJSON text; stage turns it into geography)
    SET @f = @rdir + N'neighbourhoods.geojson';
    EXEC master.dbo.xp_fileexist @f, @exists OUTPUT;
    IF @exists = 1
    BEGIN
        CREATE TABLE #geo (doc NVARCHAR(MAX));
        EXEC raw.usp_bulk_insert N'#geo', @f,
             N'CODEPAGE = ''65001'', FIELDTERMINATOR = ''0x01'', ROWTERMINATOR = ''0x0a''';
        INSERT raw.airbnb_neighbourhoods (neighbourhood, neighbourhood_group, geometry_json, snapshot_date)
        SELECT JSON_VALUE(f.value, '$.properties.neighbourhood'),
               JSON_VALUE(f.value, '$.properties.neighbourhood_group'),
               JSON_QUERY(f.value, '$.geometry'),
               @SnapshotDate
        FROM #geo
        CROSS APPLY OPENJSON(#geo.doc, '$.features') AS f;
    END;
END;
GO
