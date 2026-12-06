# BudaStay Insights

This is my homework for the Business Intelligence course at BME (BMEVIAUMA24, autumn 2026).

BudaStay Insights helps someone who wants to buy a flat in Budapest and rent it out on Airbnb.
It shows which districts give the best rental yield, how much listings earn, how often they are
booked, and what drives the price.

**Demo video:** https://drive.google.com/drive/folders/1eyVZ6WGkJIIgxAA8gmC5vOVbxVFq8VxM?usp=sharing

## Architecture

- Three public data sources: Inside Airbnb (Budapest listings and calendar, 4 snapshots),
  BKK GTFS (public transport stops) and KSH (flat prices per m² by district).
- One SQL Server database, `BudaStay`, with three layers: `raw` (files as loaded), `stage`
  (cleaned and enriched) and `dwh` (star schema).
- The transformations are T-SQL stored procedures. SSIS packages run them in order, and a
  SQL Server Agent job runs the master package.
- Power BI reads the `dwh` schema and shows the reports.

More details are in `docs/BudaStay_Documentation.pdf` and `docs/design_notes.md`.

## Folders

```
sql/        SQL scripts, numbered in the order to run them
ssis/       Visual Studio SSIS project (00_Master and packages 01-06)
powerbi/    Power BI report (BudaStay.pbix) and the DAX measures (measures.tmdl)
scripts/    extract_raw.ps1, unpacks the downloaded files
docs/       documentation (PDF), design notes, screenshots
data/raw/   downloaded source files (not in the repository)
```

## How to run

You need SQL Server 2025 with Integration Services and SQL Server Agent, SSMS, Visual Studio with
the SSIS extension, and Power BI Desktop. The project must be in `C:\BudaStay`.

1. Download the data into `data\raw`:
   - Inside Airbnb (https://insideairbnb.com/get-the-data/): `listings.csv.gz` and
     `calendar.csv.gz` for 2025-12-28, 2026-03-29, 2026-06-28 and 2026-09-21 into
     `data\raw\airbnb\<date>\`, plus `neighbourhoods.geojson` and `reviews.csv` for 2026-09-21.
   - BKK GTFS (https://go.bkk.hu/api/static/v1/public-gtfs/budapest_gtfs.zip) into `data\raw\bkk\`.
   - KSH Ingatlanadattár (https://www.ksh.hu/s/ingatlanadattar/adattar), 2025, Budapest, saved as
     `data\raw\ksh\ksh_2025_budapest.csv`.

   The SQL Server service account needs read access to `C:\BudaStay\data`.
2. Run the SQL scripts in order: `00_create_db.sql`, `10_raw_tables.sql`, `20_load_raw.sql`,
   `30_stage.sql`, `40_enrich.sql`, `50_dwh.sql`, `60_reporting_views.sql`.
   For example: `sqlcmd -S localhost -E -C -i sql\00_create_db.sql`.
3. Open `ssis\BudaStayETL\BudaStayETL.slnx` in Visual Studio. Run `00_Master.dtsx` once for each
   snapshot date (parameter `SnapshotDate`).
4. Deploy the SSIS project: create the SSIS Catalog (SSISDB) in SSMS, then right-click the project
   in Visual Studio and choose Deploy, to `/SSISDB/BudaStay/BudaStayETL`.
5. Create a SQL Server Agent job that runs `00_Master.dtsx` from the catalog. Mine runs every three
   months on day 1 at 03:00. The Agent account (`NT SERVICE\SQLSERVERAGENT`) needs Modify rights on
   `C:\BudaStay\data` and Read & Execute on `C:\BudaStay\scripts`.
6. Check the results with `sql\90_check_raw_counts.sql`, `91_check_stage.sql` and `92_check_dwh.sql`.
7. Open `powerbi\BudaStay.pbix` and click Refresh.

## Limitations

- Only the June and September 2026 files have prices.
- The March 2026 file is incomplete, so it is left out of the trends.
- Occupancy from the calendar is an upper estimate, because blocked nights count as booked.
- Airbnb gives no flat size, so the rental yield uses an assumed size per number of bedrooms.
