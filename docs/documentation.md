# BudaStay Insights

*Deryas Peter Ashraf (BQC348) · Business Intelligence (BMEVIAUMA24) · December 2026*
Video: [https://drive.google.com/drive/folders/1eyVZ6WGkJIIgxAA8gmC5vOVbxVFq8VxM?usp=sharing](https://drive.google.com/drive/folders/1eyVZ6WGkJIIgxAA8gmC5vOVbxVFq8VxM?usp=sharing)  
Repository: [https://github.com/PeterAshraf16/BudaStay-Insights](https://github.com/PeterAshraf16/BudaStay-Insights)

## 1 Problem and goal

If someone wants to buy a flat in Budapest and rent it out on Airbnb, they need to know where it pays off and what price they can ask. The market also changed recently: since January 2026, short-term rental is banned in District VI (Terézváros).

My project, BudaStay Insights, tries to answer three questions:

- Which district gives the best rental income compared to the price of a flat?
- How much does a listing earn, and how often is it booked?
- What makes a listing more expensive: its size, the room type, the reviews, or being close to the metro?

To answer them, I built a small BI system. It loads three public data sources into a SQL Server data warehouse and shows the results in Power BI.

## 2 Data sources

| Source | What I used |
|---|---|
| Inside Airbnb, Budapest | Listings and the availability calendar for 4 snapshots (Dec 2025, Mar 2026, Jun 2026, Sep 2026). About 11,000 listings and 4 million calendar rows per snapshot. |
| BKK GTFS | The Budapest public transport timetable. I used it to find the metro and tram stops. |
| KSH Ingatlanadattár | The average flat price per m² in each of the 23 districts (2025). |

The data was not perfect, and this affected some decisions:

- The prices look like dollars ("$25,000.00"), but they are actually forints.
- The December and March files have no prices, so price and revenue only exist for June and September.
- The March file is incomplete (about 1,200 listings are missing), so I marked it and left it out of the trends.
- The KSH file writes numbers in two different ways (1,485 and 1170).

## 3 Architecture

Everything is in one SQL Server database called BudaStay, with three layers:

- **raw**: the files loaded as they are, with every column as text. If something goes wrong later, I can always reload from here.
- **stage**: the cleaned data. I convert the types and mark bad rows instead of deleting them, so I can count how many rows each rule removed. The rules are: duplicates, inactive listings, long-term rentals (30 nights or more), and prices outside 5,000–500,000 Ft. For September, 11,240 listings became 9,893 clean ones. In this layer I also add information the sources don't have: the distance to the nearest metro stop (with SQL Server's geography type), the occupancy from the calendar, the monthly revenue, and whether the host is "professional" (2 or more listings).
- **dwh**: the data warehouse, built as a star schema (Figure 1). One row in the fact table is one listing in one snapshot. Around it are dimensions for date, district, room type, host and listing. They use surrogate keys, and a check script shows that no row is lost when the keys are looked up.

![Power BI Model view: the star schema with the fact table, the 5 dimensions and the district aggregate](screenshots/07a_powerbi_model.png)

I also made an aggregate table per district and snapshot. It holds the gross rental yield: the yearly revenue divided by the value of the flat. Airbnb doesn't give the flat size, so I assumed it from the number of bedrooms (from 30 m² for a studio to 110 m² for 4 or more bedrooms) and multiplied it by the KSH price. For the revenue I used Inside Airbnb's own yearly estimate, because my calendar-based estimate was about 1.7 times too high (a blocked night is not always a booked night). Districts with fewer than 20 entire homes are not ranked.

## 4 ETL and scheduling

I used an ELT approach: first I load the files into raw, then I transform the data inside SQL Server. The transformations are T-SQL stored procedures, so I could test each one in SSMS. Every procedure can be run again without creating duplicates.

SSIS runs the whole process. A master package starts six packages in order and passes them the snapshot date as a parameter (Figure 2):

| Package | What it does |
|---|---|
| 01 Load Airbnb | unpacks the files with PowerShell, then loads them into raw |
| 02 Load BKK | loads the timetable into raw |
| 03 Load KSH | a data flow: flat file source to OLE DB destination |
| 04 Clean Stage | cleans the districts, stops, listings and calendar |
| 05 Enrich | adds metro distance, occupancy, revenue and host type |
| 06 Load DWH | loads the dimensions, the fact table and the district aggregates |

![SSIS master package 00_Master: the six Execute Package Tasks after a successful run](screenshots/06f_ssis_master.png)

I deployed the project to the SSIS Catalog (SSISDB). A SQL Server Agent job runs the master package every three months, on the first day at 3 AM, because Inside Airbnb publishes new data about every quarter. It can also be started by hand. The first run took 1 minute 37 seconds (Figure 3).

![SQL Server Agent job "BudaStay ETL": successful run of 00_Master.dtsx from the SSIS Catalog (1:37)](screenshots/06h_agent_job_history.png)

For testing, I ran a check script after each layer. It compares row counts and makes sure every listing has a district and no key is lost. I also compared the results of the Agent job with the earlier run from Visual Studio, and they were the same.

## 5 Reports

Power BI reads only the dwh schema, and the calculations are DAX measures. The report has three pages:

- **Overview** (Figure 4): five KPIs: active listings, average nightly price, occupancy, monthly revenue and the share of professional hosts. As in the lecture, each KPI shows four values: the current value, a target, the difference, and the trend compared to the previous complete snapshot. The targets are my own assumptions: 10,500 listings, 46,000 Ft per night, 60% occupancy, 828,000 Ft per month, and at most 70% professional hosts. A line chart shows all four snapshots.
- **Where to invest** (Figure 5): a map of the districts, a ranking by rental yield, and a table with drill-down from Buda/Pest to district to single listings.
- **Price drivers** (Figure 6): the average price by metro distance, bedrooms, room type and reviews, and the occupancy by metro distance.

The pages have slicers for snapshot, district and room type. Page 2 has no room type slicer, because the yield is only calculated for entire homes.

![Page 1 Overview: the 5 KPIs with current value, target, difference and trend, and the trend across snapshots](screenshots/07b_powerbi_overview.png)

![Page 2 Where to invest: district map, yield ranking and drill-down Buda/Pest → district → listing](screenshots/07c_powerbi_where_to_invest.png)

![Page 3 Price drivers: price by bedrooms, room type, metro distance and reviews; occupancy by metro distance](screenshots/07d_powerbi_price_drivers.png)

## 6 Conclusions

1. **The District VI ban is clearly visible.** Active listings there fell from 1,184 in December 2025 to 764 in September 2026 (−35%). In the yield ranking, District VI dropped from 1st place in June to 7th in September.
2. **The best yields are in inner Pest.** In September, District VII is first with 7.8%, followed by IX and VIII with 6.7%. Pest gives 6.9% on average and Buda 5.6%.
3. **Size and room type decide the price, but the metro doesn't.** A studio costs about 33,000 Ft a night, and a flat with 4 or more bedrooms about 122,000 Ft. The price is almost the same at every distance from the metro (44,000–48,000 Ft). What the metro changes is how often a flat is booked: occupancy is 67% within 300 m but only 51% beyond 1 km, so the monthly revenue is about 23% lower far from the metro.
4. **The market is becoming more professional.** The share of listings run by hosts with 2 or more listings rose from 68.5% to 73.4%. In September, 133 hosts with 10 or more listings ran 38% of all listings.

Limits: the occupancy from the calendar is an upper estimate, because blocked nights count as booked, and the flat sizes are assumptions.
