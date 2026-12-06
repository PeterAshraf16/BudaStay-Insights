# Design decisions and assumptions

Written down as we decide them, so they can go into the documentation PDF.

## Scope approved by the instructor (2026-12-03)
- The instructor approved the scope and the ELT design: transformation logic in T-SQL stored
  procedures, called by SSIS packages.
- He will offer a grade if a **Git repository and a video** are submitted by **Sunday 2026-12-06**.
- Therefore: **no optional extras** (no price model, no suspicious-listings rules), and the SSIS
  packages stay **thin** (mostly Execute SQL Tasks calling the procedures).
- Exception, on purpose: the KSH loader is a real **Data Flow** (Flat File Source → OLE DB
  Destination), so the video shows SSIS moving data itself.

## Data
- Airbnb snapshots used: 2025-12-28, 2026-03-29, 2026-06-28, 2026-09-21 (all that Inside Airbnb
  offers for free; older data needs a data request). Newest = 2026-09-21. Trend = Dec 2025 → Sep 2026.
- The 2025-12-28 listings file has 85 columns; later files have 90. The 5 extra `price_quote_*`
  columns sit at positions 48–52 (right after `price`), so the old file is loaded through a view that
  lists its 85 columns in file order. The 5 columns stay NULL for that snapshot.
- `price` and `estimated_revenue_l365d` are EMPTY in the whole 2025-12-28 and 2026-03-29 listings
  files (checked in the files, not a load error), and calendar.csv has no price column. So price and
  revenue exist only for 2026-06-28 and 2026-09-21. Listing counts, room types, hosts and
  `estimated_occupancy_l365d` exist in all 4 snapshots.
- Trend report (decided 2026-12-01): listing counts and occupancy across all 4 snapshots; price and
  revenue trend for June → September 2026 only. A KPI's trend compares with the previous snapshot
  that has that value (so price/revenue: 2026-09-21 vs 2026-06-28).
- `instant_bookable` is empty in every snapshot.
- Prices are in HUF (median about 32,000–35,000 Ft per night).

## Cleaning rules (stage layer, decided 2026-12-01)
Rows are marked with `exclusion_reason`, not deleted; the DWH loads only rows where it is NULL.
If several rules match, the first in this order wins: duplicate → inactive → long_term → price_outlier.
- **duplicate**: same listing id twice in one snapshot (none found, rule kept for safety).
- **inactive**: cannot be booked: `has_availability` is not 't', or `availability_365` = 0.
  "No review in the last 12 months" is NOT used (it would also remove new, active listings);
  `number_of_reviews_ltm` is kept as a column instead.
- **long_term**: `minimum_nights` ≥ 30 (monthly rentals, not short-term tourist rentals).
- **price_outlier**: price outside 5,000–500,000 Ft per night. 5,000 Ft is the 0.28th percentile
  (2026-06-28) / 0.02nd percentile (2026-09-21) of listed prices; 500,000 Ft is the 99.14th / 98.94th
  percentile. Listings with no price are NOT excluded (counts and occupancy still need them).
- The 2026-03-29 listings file caps `minimum_nights` at 7 (other snapshots go up to 730), so the
  long_term rule finds nothing in that snapshot. This is a limitation of the source file.
- **The snapshots are not fully comparable.** The March 2026 file caps minimum stay at 7 nights,
  and the share of inactive listings varies from 0.5% (2026-03-29) to 9.2% (2026-09-21).
  **Checked in step 5 (5a):**
  - **March 2026 is an incomplete file (an artifact of how it was made).** 1,176 listings that are in
    both the December and the June file are missing from March (738 of them clean in both); not one
    March listing has a fully blocked calendar (other snapshots: 2.2–8.5%); minimum_nights is capped
    at 7; the scrape took 1 day instead of 2–8. → `dwh.dim_date.is_complete_snapshot = 0` for March;
    its listing counts are an undercount. The trend report must say so (or leave March out).
  - **Dec → Jun → Sep (2.7% → 6.2% → 9.2% inactive) is mostly real.** Measured independently from
    the calendar, the share of listings whose next 365 nights are all unavailable rises the same way
    (2.2% → 6.0% → 8.5%). The same listings stay inactive (566 of September's 1,035 were already
    inactive in June; only 87 inactive June listings became active again), and 244 of September's
    inactive listings had a review in the last 3 months, i.e. were recently rented and then blocked.
    Small file effect: `has_availability = 'f'` appears only in the September file (67 listings).
## Deployment and scheduling (2026-12-04)
- SQL Server 2025 had been installed with the Database Engine only. The **Integration Services**
  feature was added with setup (`C:\SQL2025\StdDev_ENU\SETUP.EXE` → Add features). It provides
  `SSISDBBackup.bak`, `ISServerExec.exe` and the "SQL Server Integration Services 17.0" service.
- The **SSIS Catalog `SSISDB`** was created in SSMS, and the project was deployed to
  **/SSISDB/BudaStay/BudaStayETL**.
- **SQL Server Agent job "BudaStay ETL"**: one step that runs `00_Master.dtsx` from the catalog,
  `SnapshotDate` = 2026-09-21, run as the SQL Server Agent service account
  (`NT SERVICE\SQLSERVERAGENT`). Schedule: quarterly, day 1 every 3 months at 03:00; it can also be
  started by hand. First run: succeeded, 1:37; `92_check_dwh.sql` gave the same results as the
  Visual Studio runs (9,893 fact rows for 2026-09-21, 0 lost in lookups, same district ranking).
- **Folder permissions** for `NT SERVICE\SQLSERVERAGENT` (it had no explicit rights before):
  Modify on `C:\BudaStay\data` and Read & Execute on `C:\BudaStay\scripts`, both inherited by
  subfolders and files (granted with icacls).
- The SSIS project and all packages use ProtectionLevel **DontSaveSensitive**: the connection uses
  Windows authentication, so there is nothing secret to store, and the project opens on any machine.

## District VI (Terézváros) short-term rental ban from January 2026 (checked 2026-12-02)

| Snapshot | VI listings (all) | share of Budapest | VI active (clean) | share of active | VI inactive |
|---|---|---|---|---|---|
| 2025-12-28 | 1,344 | 12.4% | 1,184 | 11.3% | 124 |
| 2026-03-29 (INCOMPLETE) | 633 | 6.7% | 631 | 6.7% | 2 |
| 2026-06-28 | 1,276 | 11.1% | 853 | 8.1% | 302 |
| 2026-09-21 | 1,214 | 10.8% | 764 | 7.7% | 315 |

- Before → after the ban (Dec 2025 → Sep 2026): active VI listings fell from 1,184 to 764 (−35%),
  share of Budapest's active listings from 11.3% to 7.7%; inactive VI listings rose from 124 to 315.
  Most VI listings are still on the site (1,214), many as blocked/inactive.
- The March file is missing 44.6% of the VI listings that exist in both December and June
  (9.4% in other districts). They reappear in June, so March's 633 must NOT be read as the ban's
  effect. Whether hosts hid listings temporarily or the scrape missed them cannot be told from the data.
- Listings still active in VI in September (764) may be legal exceptions or non-compliant; the data
  cannot tell which. Say this in the report rather than claiming a violation.

## Enrichment and DWH (decided 2026-12-01)
- **Monthly KPI**: occupancy = share of unavailable nights in the next 30 days after the snapshot;
  monthly revenue = price × unavailable nights in the next 30 days.
- **Yearly figures (yield) are NOT 30 days × 12**, because the June snapshot looks at July (peak month).
  Two 12-month candidates are computed side by side: (a) our calendar estimate = price × unavailable
  nights in the next 365 days; (b) Inside Airbnb's `estimated_revenue_l365d`.
  **Decided 2026-12-02: the yield uses (b), Inside Airbnb's figure** (district yields 3–8%).
  Our calendar figure is about 1.7× higher (blocked nights count as booked; yields 8–23%), so it is
  kept and reported in the documentation as an **upper limit** (`gross_yield_calendar`).
- **Yield ranking**: only districts with at least 20 entire-home listings that have a yield value
  are ranked; smaller districts get `yield_status = 'too few listings'` and no rank.
- `estimated_occupancy_l365d` / `estimated_revenue_l365d` are **Inside Airbnb's** estimates
  (calculated by Inside Airbnb from reviews), not Airbnb's; column names say `insideairbnb_`.
- **Professional host**: 2 or more listings in that snapshot (`calculated_host_listings_count` ≥ 2),
  Inside Airbnb's single vs multi-listing split. Decided per snapshot (it changes over time).
- **Flat size assumption** (Airbnb gives no m²): 0 bedrooms / studio = 30 m², 1 = 45 m², 2 = 65 m²,
  3 = 85 m², 4 or more = 110 m². Flat value = m² × district KSH price per m².
- **Gross rental yield** = yearly revenue ÷ flat value, only for "Entire home/apt" listings.
- **Metro distance**: straight-line distance to the nearest metro stop (geography), with bands
  <300 m, 300–600 m, 600–1000 m, 1000 m+.
- Calendar: column `unavailable` = 1 when the night is not available. This includes nights the
  host blocked, not only booked nights, so occupancy from it is an upper estimate.
- KSH (Ingatlanadattár 2025, Budapest): unit is thousand Ft/m². Numbers use a comma as thousands
  separator, but not always (`1,485` and `1170` both appear). Missing = empty field.
- KSH price used for rental yield: the apartment-building price ("Többlakásos társasház átlagár"),
  falling back to all flats ("Lakások összesen átlagár") only where it is empty, because "all flats"
  includes family houses. In the 2025 file the apartment-building price is filled for all 23 districts.

## KPI targets for Power BI (agreed 2026-12-04)
Fixed planning values (assumptions, not data), used for the "target" and "difference" of each KPI.
- **Active listings: 10,500**: keep the market at its size before the District VI ban took effect (Dec 2025: 10,461, Jun 2026: 10,473).
- **Average nightly price: 46,000 Ft**: the June 2026 price (44,103 Ft) plus about 4% assumed yearly growth, rounded.
- **Occupancy (30 days): 60%**: planning assumption for a healthy short-term rental; our occupancy is an upper estimate.
- **Monthly revenue: 828,000 Ft**: follows from the two above: 46,000 Ft × 30 nights × 60%.
- **Professional host share: at most 70%** (lower is better): about the Dec 2025 level (68.5%), rounded.
