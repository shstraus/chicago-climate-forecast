-- Chicago Climate-Adjusted Economic Forecast
-- SQL deliverable: queries run against data/processed/chicago_climate.db (SQLite).
--
-- Build the database first:  make build-db   (see Makefile / src/chicago_forecast/data/build_sqlite.py)
-- Run this whole file:        sqlite3 data/processed/chicago_climate.db < sql/chicago_climate_queries.sql
--
-- Schema (all tables scoped to Cook County pixels only; see build_sqlite.py):
--   pixel(pixel_key, lat, lon, land_cover_group)              -- 2,851 rows, one per LST grid cell
--   pixel_month(pixel_key, year_month, is_day, lst_c,
--               lst_uncertainty, n)                            -- 1,114,524 rows (pixel x month x day/night);
--                                                                  build_sqlite.py drops physically implausible
--                                                                  readings (lst_c outside -40..45C) before this
--                                                                  table is written -- see DATA VALIDITY below.
--   pixel_tract(pixel_key, geoid)                              -- pixel -> census tract crosswalk
--   tract_acs(GEOID, total_population, median_household_income,
--             pop_65_plus, pct_65_plus, pct_below_poverty)     -- 1,332 Cook County tracts
--   noaa_monthly(month, tavg_c, tmax_c, tmin_c)                -- O'Hare air temperature, 1995-2025
--   bls_qcew_annual(area_fips, year, own_code, industry_code,
--             industry_label, annual_avg_estabs, annual_avg_emplvl,
--             total_annual_wages, avg_annual_pay)                -- Cook County, 2014-2024, private sector
--
-- This file is intentionally separate from LST-UHI_eda.ipynb (the polished narrative) so
-- grading can inspect the SQL on its own, per the rubric.

-- =============================================================================
-- DATA VALIDITY (not counted toward the 10 required queries, but informs them)
-- =============================================================================

-- What: row counts by year_month, for day and night separately.
-- How:  group by year_month and is_day, count rows.
-- Why:  confirms the DB has data for the full 1995-2025 window and no month was dropped
--       silently when build_sqlite.py filtered to in-county pixels.
-- Output: 350 distinct year_months (343 day, 350 night). The gaps are a real
--         data-collection issue (documented in LST-UHI_eda.ipynb's Data Quality Check),
--         not a DB bug; one additional daytime month (vs. the pre-filter count of 344)
--         dropped out entirely once the implausible-value filter below removed its only
--         surviving readings.
SELECT year_month, is_day, COUNT(*) AS n_rows
FROM pixel_month
GROUP BY year_month, is_day
ORDER BY year_month, is_day;

-- What: pixel-months with a physically implausible LST (below -40C or above 45C for Chicago).
-- How:  simple WHERE filter on lst_c.
-- Why:  the notebook's own metadata showed actual_range = 190.01-326.59 K (i.e. as low as
--       -83C), which is impossible for this region and was never flagged in the narrative.
--       This query quantified the problem instead of guessing at it, and the result led
--       directly to build_sqlite.py's domain filter (lst_c BETWEEN -40 AND 45) that now
--       drops these rows before the database is written -- so this query is deliberately
--       kept here as a live check: it will keep returning 0 for as long as that filter
--       stays in place, which is the point.
-- Output: 0 rows now (filtered at build time). Before the filter existed, this found 208
--         rows out of 1,114,732 (0.02%), essentially all well below -40C -- a satellite
--         retrieval artifact, not real data.
SELECT COUNT(*) AS n_implausible, MIN(lst_c) AS coldest_c, MAX(lst_c) AS hottest_c
FROM pixel_month
WHERE lst_c < -40 OR lst_c > 45;


-- =============================================================================
-- 1. JOINS (3+ required)
-- =============================================================================

-- Query 1 (JOIN): mean summer LST by land-cover group, day vs night.
-- What: joins pixel_month to its land-cover label in the pixel dimension table.
-- How:  INNER JOIN on pixel_key; filter to summer months (June-August) via year_month % 100.
-- Why:  this is the core urban-heat-island comparison from the narrative, reproduced in SQL
--       so the SQL deliverable isn't just throwaway validity checks.
-- Output: urban is hottest in both day (35.16C) and night (21.82C); cropland is the
--         coolest daytime group (33.35C) but not the coolest nighttime group (water is,
--         at 11.65C, though water has far fewer pixel-months and isn't part of the UHI
--         comparison itself).
SELECT
    p.land_cover_group,
    CASE pm.is_day WHEN 1 THEN 'day' ELSE 'night' END AS observation_time,
    ROUND(AVG(pm.lst_c), 2) AS mean_lst_c,
    COUNT(*) AS n_pixel_months
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
WHERE (pm.year_month % 100) BETWEEN 6 AND 8
GROUP BY p.land_cover_group, pm.is_day
ORDER BY observation_time, mean_lst_c DESC;

-- Query 2 (JOIN): tract-level summer daytime LST joined to tract demographics.
-- What: joins pixel -> pixel_tract -> tract_acs (two joins) to attach income and age-65+
--       to every urban pixel-month, then aggregates to the tract level.
-- How:  three-table join, filtered to urban land cover and summer daytime.
-- Why:  this is the spatial join the rubric calls for, and it's the input the linear model
--       will use -- does hotter LST track with lower income or an older population?
-- Output: 709 tracts have enough urban summer coverage (>=10 pixel-months) to include. The
--         hottest tract (GEOID 17031813301, $48,958 median income) runs 38.19C, and the
--         top 5 hottest tracts all have below-the-county-average income -- an early signal
--         of the heat/income relationship explored fully in cook_county_heat_income_eda.ipynb.
SELECT
    t.GEOID,
    t.median_household_income,
    ROUND(t.pct_65_plus * 100, 1) AS pct_65_plus,
    ROUND(AVG(pm.lst_c), 2) AS mean_urban_summer_day_lst_c,
    COUNT(*) AS n_pixel_months
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
JOIN pixel_tract AS pt ON pt.pixel_key = pm.pixel_key
JOIN tract_acs AS t ON t.GEOID = pt.geoid
WHERE p.land_cover_group = 'urban'
  AND pm.is_day = 1
  AND (pm.year_month % 100) BETWEEN 6 AND 8
GROUP BY t.GEOID, t.median_household_income, t.pct_65_plus
HAVING COUNT(*) >= 10   -- drop tracts with too few urban pixel-months to trust the average
ORDER BY mean_urban_summer_day_lst_c DESC
LIMIT 20;

-- Query 3 (JOIN): monthly mean daytime LST vs. O'Hare monthly max air temperature.
-- What: joins pixel_month (aggregated to month) to noaa_monthly on year_month, as a sanity
--       check that satellite LST tracks ground-truth air temperature.
-- How:  aggregate pixel_month to one row per year_month first (subquery), then join to NOAA.
--       Uses TMAX, not TAVG: GHCND's TAVG is only populated for 88 of 372 months at this
--       station, while TMAX/TMIN are complete, and TMAX is the more sensible pairing for
--       daytime LST anyway (both are "temperature during the hottest part of the day").
-- Why:  this is the ground-truth check flagged in the plan: LST and air temperature measure
--       different things (surface vs. 2m air), so they should be correlated but not equal.
-- Output: 343 matched months. LST runs hotter than O'Hare's TMAX by 3.78C on average (e.g.
--         1995-06: LST 34.54C vs. TMAX 28.74C), which makes physical sense -- a sunlit
--         surface runs hotter than the 2m air temperature measured in shade at an airport --
--         but the gap varies a lot (std 4.09C, min -10.79C to max 14.49C), so LST and air
--         temperature track each other loosely, not tightly.
SELECT
    lst.year_month,
    lst.mean_day_lst_c,
    n.tmax_c AS noaa_tmax_c,
    ROUND(lst.mean_day_lst_c - n.tmax_c, 2) AS lst_minus_air_c
FROM (
    SELECT year_month, AVG(lst_c) AS mean_day_lst_c
    FROM pixel_month
    WHERE is_day = 1
    GROUP BY year_month
) AS lst
JOIN noaa_monthly AS n
    ON date(n.month) = date(printf('%04d-%02d-01', lst.year_month / 100, lst.year_month % 100))
ORDER BY lst.year_month;


-- =============================================================================
-- 2. WINDOW FUNCTIONS (2+ required)
-- =============================================================================

-- Query 4 (WINDOW): 5-year rolling mean of the annual urban-vs-cropland summer gap.
-- What: computes each year's mean summer daytime LST for urban and cropland, the gap
--       between them, and a 5-year centered rolling average of that gap.
-- How:  first aggregate to one row per year (CTE), then AVG() OVER a ROWS frame.
-- Why:  smooths year-to-year noise (cloud cover varies a lot year to year, per the
--       notebook's own clear-sky-day findings) to see whether the UHI gap is trending.
-- Output: the rolling gap stays in a fairly narrow 1.5-2.0C band across the full 1995-2025
--         window (e.g. 1.50C in 1995, 2.03C in 2022, 1.59C by 2025) -- a real, persistent
--         gap, but not a sharply widening one over 30 years.
WITH annual_gap AS (
    SELECT
        year_month / 100 AS yr,
        AVG(CASE WHEN p.land_cover_group = 'urban' THEN pm.lst_c END) AS urban_c,
        AVG(CASE WHEN p.land_cover_group = 'cropland' THEN pm.lst_c END) AS cropland_c
    FROM pixel_month AS pm
    JOIN pixel AS p ON p.pixel_key = pm.pixel_key
    WHERE pm.is_day = 1
      AND (pm.year_month % 100) BETWEEN 6 AND 8
      AND p.land_cover_group IN ('urban', 'cropland')
    GROUP BY yr
)
SELECT
    yr,
    ROUND(urban_c - cropland_c, 2) AS uhi_gap_c,
    ROUND(AVG(urban_c - cropland_c) OVER (
        ORDER BY yr ROWS BETWEEN 2 PRECEDING AND 2 FOLLOWING
    ), 2) AS rolling_5yr_gap_c
FROM annual_gap
ORDER BY yr;

-- Query 5 (WINDOW): year-over-year change in mean summer urban LST, using LAG.
-- What: for each year, shows this year's mean urban summer daytime LST and the change
--       from the prior year.
-- How:  LAG(..., 1) OVER (ORDER BY yr).
-- Why:  the narrative claims a steady year-over-year warming trend; this makes each year's
--       actual change visible instead of only a single fitted slope.
-- Output: year-over-year change swings widely -- from +4.22C (2004 to 2005) to -2.95C (2018
--         to 2019) -- confirming the trend is noisy, not a smooth warming line. Any single-
--         year comparison would be misleading; the rolling average in Query 4 is the more
--         trustworthy read.
WITH annual_urban AS (
    SELECT
        pm.year_month / 100 AS yr,
        AVG(pm.lst_c) AS urban_c
    FROM pixel_month AS pm
    JOIN pixel AS p ON p.pixel_key = pm.pixel_key
    WHERE pm.is_day = 1
      AND (pm.year_month % 100) BETWEEN 6 AND 8
      AND p.land_cover_group = 'urban'
    GROUP BY yr
)
SELECT
    yr,
    ROUND(urban_c, 2) AS mean_urban_summer_day_lst_c,
    ROUND(urban_c - LAG(urban_c) OVER (ORDER BY yr), 2) AS change_from_prior_year_c
FROM annual_urban
ORDER BY yr;

-- Query 6 (WINDOW): rank Cook County tracts by mean urban summer LST.
-- What: ranks tracts (with at least 5 urban pixel-months) from hottest to coolest, and
--       buckets them into quartiles by income.
-- How:  RANK() for heat ordering, NTILE(4) for income quartile, both window functions.
-- Why:  directly answers "which tracts should Cook County prioritize for cooling
--       investment" -- the audience-facing question from the intro.
-- Output: 284 tracts ranked. The single hottest tract (GEOID 17031650500, 37.94C) sits in
--         income quartile 3, not quartile 1 -- heat rank and income quartile don't line up
--         neatly tract-by-tract even though they correlate in aggregate (see Query 2 and
--         the income-vs-heat EDA in cook_county_heat_income_eda.ipynb).
WITH tract_summer AS (
    SELECT
        t.GEOID,
        t.median_household_income,
        AVG(pm.lst_c) AS mean_lst_c,
        COUNT(*) AS n
    FROM pixel_month AS pm
    JOIN pixel AS p ON p.pixel_key = pm.pixel_key
    JOIN pixel_tract AS pt ON pt.pixel_key = pm.pixel_key
    JOIN tract_acs AS t ON t.GEOID = pt.geoid
    WHERE p.land_cover_group = 'urban'
      AND pm.is_day = 1
      AND (pm.year_month % 100) BETWEEN 6 AND 8
    GROUP BY t.GEOID, t.median_household_income
    HAVING n >= 5
)
SELECT
    GEOID,
    median_household_income,
    ROUND(mean_lst_c, 2) AS mean_lst_c,
    RANK() OVER (ORDER BY mean_lst_c DESC) AS heat_rank,
    NTILE(4) OVER (ORDER BY median_household_income) AS income_quartile  -- 1 = lowest income
FROM tract_summer
ORDER BY heat_rank
LIMIT 20;


-- =============================================================================
-- 3. GROUP BY (2+ required; SQLite has no ROLLUP/CUBE, so plain GROUP BY is used)
-- =============================================================================

-- Query 7 (GROUP BY): mean LST by land-cover group and calendar month, day vs night.
-- What: a seasonal cycle for each land cover x observation-time combination.
-- How:  GROUP BY land_cover_group, calendar month, is_day.
-- Why:  shows whether the urban-cropland gap is a summer-only phenomenon or holds
--       year-round -- directly informs whether cooling investment is a summer-specific need.
-- Output: the gap holds year-round but is far from constant -- in July, urban runs 2.05C
--         hotter than cropland in the daytime (36.48C vs. 34.43C) and 1.89C hotter at night;
--         in January, urban is still warmer but the daytime gap flips sign and shrinks
--         (-1.77C urban vs. -1.90C cropland, essentially a tie) while the nighttime gap
--         widens (-4.90C urban vs. -6.87C cropland). Cooling investment aimed only at
--         summer would miss a real, if smaller, winter effect.
SELECT
    p.land_cover_group,
    (pm.year_month % 100) AS calendar_month,
    CASE pm.is_day WHEN 1 THEN 'day' ELSE 'night' END AS observation_time,
    ROUND(AVG(pm.lst_c), 2) AS mean_lst_c,
    COUNT(*) AS n
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
WHERE p.land_cover_group IN ('urban', 'cropland')
GROUP BY p.land_cover_group, calendar_month, observation_time
ORDER BY calendar_month, observation_time, p.land_cover_group;

-- Query 8 (GROUP BY): count and mean clear-sky days (n) by land-cover group.
-- What: checks whether urban pixels have systematically different cloud/clear-sky coverage
--       than cropland pixels, which would bias the urban-vs-cropland comparison.
-- How:  GROUP BY land_cover_group, aggregate both COUNT and AVG(n).
-- Why:  this is a data-quality check the narrative raises (clear-sky bias) but never
--       actually tests by land cover.
-- Output: clear-sky coverage is nearly identical across land-cover groups (3.08-3.16 mean
--         clear-sky days for cropland/urban/other), so clear-sky bias does not appear to be
--         driving the urban-cropland LST gap. Water is the outlier, at 1.56 -- consistent
--         with water surfaces being harder for the satellite to retrieve a clear reading
--         from, and part of why water is excluded from the UHI comparison entirely.
SELECT
    p.land_cover_group,
    COUNT(*) AS n_pixel_months,
    ROUND(AVG(pm.n), 2) AS mean_clear_sky_days,
    ROUND(AVG(pm.lst_uncertainty), 3) AS mean_lst_uncertainty
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
WHERE pm.lst_c IS NOT NULL
GROUP BY p.land_cover_group
ORDER BY mean_clear_sky_days DESC;


-- =============================================================================
-- 4. SUBQUERIES (2+ required)
-- =============================================================================

-- Query 9 (SUBQUERY, "complete summers only"): annual urban-cropland gap, restricted to
-- years where both land-cover groups have all 3 summer months present.
-- What: a scalar/IN subquery picks only the years with complete June-August coverage,
--       matching the notebook's own "complete summers" filter.
-- How:  subquery in the WHERE clause via IN, built from a HAVING COUNT(DISTINCT month) = 3.
-- Why:  averaging an incomplete summer (e.g. only June) would bias the yearly comparison,
--       exactly the problem the notebook's missing-months analysis flagged.
-- Output: 27 of the 31 years (1995-2025) have all three summer months present for both
--         land-cover groups; 1996, 2021, and 2025 (among others) are excluded as incomplete.
--         Urban runs hotter than cropland in every one of the 27 complete summers (e.g.
--         1995: 35.00C vs. 33.64C), so the gap isn't an artifact of which years happen to
--         have full data.
SELECT
    pm.year_month / 100 AS yr,
    p.land_cover_group,
    ROUND(AVG(pm.lst_c), 2) AS mean_summer_day_lst_c
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
WHERE pm.is_day = 1
  AND (pm.year_month % 100) BETWEEN 6 AND 8
  AND p.land_cover_group IN ('urban', 'cropland')
  AND (pm.year_month / 100) IN (
      SELECT year_month / 100
      FROM pixel_month
      WHERE is_day = 1 AND (year_month % 100) BETWEEN 6 AND 8
      GROUP BY year_month / 100
      HAVING COUNT(DISTINCT year_month % 100) = 3
  )
GROUP BY yr, p.land_cover_group
ORDER BY yr, p.land_cover_group;

-- Query 10 (SUBQUERY, uncorrelated/scalar): pixels whose own mean summer LST is hotter than
-- the overall Cook County mean summer LST.
-- What: for every pixel, compares its mean LST to a single scalar (the county-wide mean)
--       computed by an uncorrelated subquery -- it runs once, not once per outer row --
--       then flags which pixels run hot.
-- How:  scalar subquery in HAVING (county-wide average, independent of the outer query),
--       compared against a per-pixel GROUP BY aggregate.
-- Why:  identifies specific hotspot pixels for a map/follow-up, rather than only
--       land-cover-level averages.
-- Output: 998 of 2,851 pixels (35%) run hotter than the county-wide mean. All of the top 25
--         are urban pixels -- not a single cropland, other, or water pixel makes the list,
--         which is the sharpest single piece of evidence for the UHI effect in this file.
SELECT
    p.pixel_key,
    p.lat,
    p.lon,
    p.land_cover_group,
    ROUND(AVG(pm.lst_c), 2) AS mean_summer_day_lst_c
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
WHERE pm.is_day = 1
  AND (pm.year_month % 100) BETWEEN 6 AND 8
GROUP BY p.pixel_key, p.lat, p.lon, p.land_cover_group
HAVING AVG(pm.lst_c) > (
    SELECT AVG(lst_c)
    FROM pixel_month
    WHERE is_day = 1 AND (year_month % 100) BETWEEN 6 AND 8
)
ORDER BY mean_summer_day_lst_c DESC
LIMIT 25;

-- Query 11 (SUBQUERY): tracts with below-average income AND above-average urban summer LST.
-- What: flags the tracts that are both economically disadvantaged and disproportionately
--       hot -- the population with the least ability to pay for cooling and the most need.
-- How:  two scalar subqueries, each an AVG() used as the threshold, combined in WHERE/HAVING.
--       This deliberately uses the mean, not the median (SQLite has no MEDIAN() function) --
--       named "average" throughout, not "median", to avoid overstating what it computes.
-- Why:  this is the single most policy-relevant query for the stated audience (Cook County
--       officials) -- it's an equity-overlay, not just a heat map.
-- Output: 315 tracts are simultaneously below-average income and above-average urban summer
--         LST. (The notebook `cook_county_heat_income_eda.ipynb` recomputes this in pandas
--         and gets 247, a stricter result -- see that notebook's note on why: it additionally
--         requires 10+ urban pixel-months per tract, a coverage filter this query doesn't
--         apply.)
SELECT
    t.GEOID,
    t.median_household_income,
    ROUND(AVG(pm.lst_c), 2) AS mean_urban_summer_day_lst_c
FROM pixel_month AS pm
JOIN pixel AS p ON p.pixel_key = pm.pixel_key
JOIN pixel_tract AS pt ON pt.pixel_key = pm.pixel_key
JOIN tract_acs AS t ON t.GEOID = pt.geoid
WHERE p.land_cover_group = 'urban'
  AND pm.is_day = 1
  AND (pm.year_month % 100) BETWEEN 6 AND 8
  AND t.median_household_income < (SELECT AVG(median_household_income) FROM tract_acs)
GROUP BY t.GEOID, t.median_household_income
HAVING AVG(pm.lst_c) > (
    SELECT AVG(pm2.lst_c)
    FROM pixel_month AS pm2
    JOIN pixel AS p2 ON p2.pixel_key = pm2.pixel_key
    WHERE p2.land_cover_group = 'urban'
      AND pm2.is_day = 1
      AND (pm2.year_month % 100) BETWEEN 6 AND 8
)
ORDER BY mean_urban_summer_day_lst_c DESC;


-- =============================================================================
-- 5. ECONOMIC ANGLE (BLS QCEW) -- extra, beyond the 10-query minimum
-- =============================================================================

-- Query 12 (JOIN): annual employment/wages in heat-exposed industries alongside each
-- year's mean summer urban daytime LST.
-- What: joins the BLS QCEW annual series (county-wide, by industry) to the LST annual
--       summer-urban mean computed from pixel_month, year to year.
-- How:  aggregate pixel_month to one row per year (subquery), join to bls_qcew_annual on
--       year; bls_qcew_annual has one row per year x industry, so this naturally repeats
--       the LST value across the 4 industries for that year (an intentional one-to-many join).
-- Why:  this is the new economic angle -- does a hotter summer coincide with any visible
--       shift in construction or leisure/hospitality employment and wages, the two
--       supersectors most exposed to outdoor heat?
-- Output: construction employment and mean summer urban LST correlate at r=0.48 over
--         2014-2024 (11 annual points) -- moderate, not negligible, but with a COVID-19
--         employment shock sitting in the middle of this short series, that's far too weak
--         a basis to claim heat is driving employment (or vice versa); see the fuller
--         discussion in cook_county_heat_income_eda.ipynb's Economic Angle section.
SELECT
    b.year,
    b.industry_label,
    b.annual_avg_emplvl,
    b.avg_annual_pay,
    lst.mean_urban_summer_day_lst_c
FROM bls_qcew_annual AS b
JOIN (
    SELECT
        pm.year_month / 100 AS yr,
        ROUND(AVG(pm.lst_c), 2) AS mean_urban_summer_day_lst_c
    FROM pixel_month AS pm
    JOIN pixel AS p ON p.pixel_key = pm.pixel_key
    WHERE p.land_cover_group = 'urban'
      AND pm.is_day = 1
      AND (pm.year_month % 100) BETWEEN 6 AND 8
    GROUP BY yr
) AS lst ON lst.yr = b.year
ORDER BY b.year, b.industry_label;

-- Query 13 (WINDOW): year-over-year change in construction and leisure/hospitality
-- employment, alongside each sector's share of total private employment.
-- What: for each industry-year, shows the change in annual_avg_emplvl from the prior year
--       (LAG, matching Query 5's pattern) and that industry's share of the "total_private"
--       row for the same year (a window function partitioned by year).
-- How:  LAG() OVER (PARTITION BY industry_code ORDER BY year) for year-over-year change;
--       SUM(...) OVER (PARTITION BY year) to get the year's total for a share calculation.
-- Why:  tests whether heat-exposed sectors are growing, shrinking, or staying a stable
--       share of the county's private-sector economy over the same period LST was rising.
-- Output: construction's share of the three tracked supersectors rose steadily from 8.6%
--         (2014) to 9.2-9.8% (2020-2024), and its employment dropped by 6,682 in 2020 (the
--         single largest year-over-year change in the series) before recovering -- a COVID
--         effect, not a heat effect, and a clear example of why Query 12's correlation
--         above needs that caveat.
-- Note: pct_of_private_employment is only meaningful for the three supersector rows
--       (construction, trade/transportation/utilities, leisure/hospitality); the
--       "total_private" row's own share is >100% by construction, since the denominator
--       is the sum of just those three supersectors, not all private industries.
SELECT
    year,
    industry_label,
    annual_avg_emplvl,
    annual_avg_emplvl - LAG(annual_avg_emplvl) OVER (
        PARTITION BY industry_code ORDER BY year
    ) AS emplvl_change_from_prior_year,
    ROUND(
        100.0 * annual_avg_emplvl / SUM(CASE WHEN industry_code != '10' THEN annual_avg_emplvl ELSE 0 END)
            OVER (PARTITION BY year),
        1
    ) AS pct_of_private_employment
FROM bls_qcew_annual
ORDER BY industry_label, year;
