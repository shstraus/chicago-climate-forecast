# Chicago Climate Forecast

## Final Project: Start Here

This repo is part of a larger ongoing project. The final project deliverables consist of the following three files:

**Files to grade:**
- [`src/chicago_forecast/data/cook_county_heat_income_eda.ipynb`](src/chicago_forecast/data/cook_county_heat_income_eda.ipynb) —
  the polished final notebook: introduction (target audience: Cook County officials and
  equity policymakers), a data-quality check, EDA (tract-level heat vs. income, geographic
  heatmaps, equity-flagged tracts), a summary of the SQL findings, a BLS employment/wages
  angle, two predictive models (linear + logistic) with full metrics, and a conclusion.
- [`src/chicago_forecast/data/LST-UHI_eda.ipynb`](src/chicago_forecast/data/LST-UHI_eda.ipynb) —
  the data pipeline and general UHI exploration notebook the final notebook builds on:
  downloading and combining the raw satellite LST data, data-quality checks (missing months,
  missing pixel-months, clear-sky coverage, implausible readings), land-cover classification,
  and the urban-vs-cropland day/night comparison. Functions as this project's appendix.
- [`sql/chicago_climate_queries.sql`](sql/chicago_climate_queries.sql) — the 13 required SQL
  queries (3+ joins, 2+ window functions, 2+ group-bys, 2+ subqueries), run separately from
  both notebooks per the rubric, each commented with what it does, how, why, and its actual
  output.
  
This repo's graded deliverable is a two-notebook analysis of the Chicago/Cook County urban heat island (UHI) effect and its relationship to median household income. **Everything from "Overview" through "Limitations & Use of AI" below describes a larger, longer-term forecasting project this final project is a first step toward.** Most of that larger project (damage functions, adaptation ranking, a 2060 economic forecast) is not yet built and not applicable for the BUSN 32120 final project.

**How to run the analysis:** `data/processed/chicago_climate.db` and
`data/processed/cook_county_tracts.geojson` are committed to this repo (both well under
GitHub's 100MB file limit), so both notebooks run out of the box from a fresh clone — no
API keys or re-downloading required just to open and execute them. If you want to
regenerate everything from scratch instead (e.g. to pull a newer year of data), see
[Setup](#setup) below for the API keys that requires, then run:

```bash
make env && conda activate chicago-climate   # or the pip fallback in Setup
make data && make build-db
```

## Overview

**Note:** this section and everything through [Limitations & Use of AI](#limitations--use-of-ai)
below describes the larger multi-part forecasting project referenced above, not the final
project itself — see [Final Project: Start Here](#final-project-start-here).

This project assesses the economic and human cost of climate change to Cook County, IL. Using historical and projected climate data, global warming scenarios, and local economic data, we quantify how climate change is likely to reduce economic growth, quality of life, and labor productivity for Cook County residents relative to a conventional (no-additional-warming) growth baseline. The project has three parts:

1. **Damage estimation.** Combine climate projections with empirically estimated dose-response functions (heat-related mortality, labor productivity loss, energy demand) to build a Cook County-specific damage function, and use it to adjust a conventional economic growth forecast through 2060.
2. **Adaptation assessment.** Identify and rank climate adaptations (e.g., cooling infrastructure, building codes, emergency heat response) by their potential to reduce the damages estimated in part 1, both in terms of cost and effectiveness.
3. **Policy engagement.** Share damage and adaptation findings with local government leaders to gauge their current awareness of climate-driven economic risk and their willingness to invest in adaptation.

## Research Questions
1. **Primary:** Will climate change produce a statistically significant negative deviation from conventional economic growth forecasts for Cook County, IL?
2. If so, what is the type and scale of those damages (e.g., excess mortality, lost labor hours, increased energy costs), and which channels drive most of the loss?
3. Can we build an adjusted economic forecast through 2060 that incorporates these climate-driven negative externalities, with defensible uncertainty bounds?
4. Which adaptations most cost-effectively reduce projected damages, and how aware/willing are local decision-makers to pursue them?

## Method Summary
Baseline economic projection → climate projection → damage functions → adjusted forecast → adaptation ranking → decision-maker engagement

1. **Measure the risk.** Estimate Cook County's exposure using:
   - Historical and projected daily temperature distributions (NOAA weather station data, NEX-GDDP climate projections, land surface temperature / urban heat island data).
   - Heat-related illness and mortality, following the temperature-mortality dose-response approach in [Deschênes & Greenstone (2011)](https://www.aeaweb.org/articles?id=10.1257/app.3.4.152) — nonlinear, bin-based temperature response functions estimated from historical weather and mortality fluctuations, applied to projected changes in Cook County's temperature distribution.
   - Labor productivity and energy demand impacts, following the sector-specific empirical damage function approach in [Hsiang et al. (2017)](https://www.science.org/doi/10.1126/science.aal4369) (the EPA/USA climate damage framework), adapted to Cook County where local data allow.
   - Monetize mortality risk using the Value of a Statistical Life (VSL) / value of a statistical life-year, and cross-check monetized totals against IPCC loss-and-damage accounting conventions.
   - Characterize urban heat island effects specific to Chicago/Cook County using land surface temperature (LST) data (see [LST-UHI_eda.ipynb](src/chicago_forecast/data/LST-UHI_eda.ipynb), the data pipeline and general UHI exploration) and its heat-vs-income analysis (see [cook_county_heat_income_eda.ipynb](src/chicago_forecast/data/cook_county_heat_income_eda.ipynb), the polished final deliverable).
2. **Price the fix.** Catalog candidate adaptations (cooling centers, tree canopy/albedo changes, building codes, worker heat-safety rules, emergency response), estimate their cost, and rank them by projected damage reduction per dollar.
3. **Put findings in front of decision-makers.** Package the damage and adaptation findings for Cook County and municipal leaders, and assess their baseline awareness and willingness to act.

## Data Sources
| Dataset | Provider | Geography | Years | Script |
|---|---|---|---|---|
| ACS 5-year estimates (population, income, labor force, housing) | U.S. Census Bureau | Cook County, City of Chicago, Chicago–Naperville–Elgin MSA | 2012–2023 (configurable; see [config/data_sources.yml](config/data_sources.yml)) | [download_census.py](src/chicago_forecast/data/download_census.py) |
| ACS 5-year tract-level estimates + TIGER/Line tract boundaries (income, poverty, age 65+) | U.S. Census Bureau | Cook County census tracts (1,332 tracts) | 2022 | [download_tract_census.py](src/chicago_forecast/data/download_tract_census.py) |
| QCEW annual employment and wages by industry (construction, trade/transport/utilities, leisure & hospitality, private-sector total) | U.S. Bureau of Labor Statistics | Cook County | 2014–2024 | [download_bls_qcew.py](src/chicago_forecast/data/download_bls_qcew.py) — public CSV data slices, no API key needed |
| NEX-GDDP-CMIP6 daily climate projections (temperature, precip; SSP2-4.5, SSP5-8.5) | NASA, via AWS Open Data | Chicago bounding box (see [config/geography.yml](config/geography.yml)) | Projections to 2099 | [download_nex_gddp.py](src/chicago_forecast/data/download_nex_gddp.py) — **skeleton, not yet functional**; bucket paths need confirming via `--list` |
| NOAA GHCND daily air temperature (O'Hare), used as the LST ground-truth check | NOAA Climate Data Online (CDO) API | Chicago O'Hare Intl Airport (station USW00094846) | 1995–2025 | [download_noaa.py](src/chicago_forecast/data/download_noaa.py) — **requires `NOAA_API_KEY`**, unlike most other sources here |
| ESA CCI Land Surface Temperature (LST), monthly, 0.01°, day/night | ESA Climate Change Initiative, via Copernicus Climate Data Store | Chicago-area subset (~41–42°N, -88 to -87.4°W) | 1995–2025 | Downloaded in [LST-UHI_eda.ipynb](src/chicago_forecast/data/LST-UHI_eda.ipynb) via the `cdsapi` client (see [Setup](#setup) for `.cdsapirc`) |
| NOAA local climate observations (daily/hourly temperature, heat index inputs) — *broader-project source, not used by the final project* | NOAA NCEI | Cook County weather stations | 2023–2025 | *(manually downloaded; no script yet)* — [NOAA_CookCountyClimate_2023_2025.csv](data/NOAA_CookCountyClimate_2023_2025.csv) |
| Heat & Health-type hazard/vulnerability index — *broader-project source, not used by the final project* (population, chronic disease prevalence, impervious surface, tree canopy, heat exposure) | *(source TBD — appears to be a CDC/ATSDR-style Heat & Health Index; confirm exact provider)* | National, ZCTA-level (not pre-filtered to Cook County) | 2024 | *(manually downloaded; no script yet)* — [HHI Data 2024 United States.csv](data/HHI%20Data%202024%20United%20States.csv) |

### Planned additions (not yet integrated)

The sources above cover demographics, basic local climate observations, and heat vulnerability. The gaps below still need to be filled to support the mortality, labor, economic-baseline, and adaptation-cost pieces of the method summary. These are recommendations, not commitments — confirm fit and access before building a download script for any of them.

| Dataset | Provider | Why it's needed |
|---|---|---|
| Multiple Cause of Death / CDC WONDER mortality microdata (county, cause, age group, daily/monthly) | CDC NCHS | Needed to estimate a Cook-County-specific temperature–mortality dose-response function, following the annual-mortality approach in Deschênes & Greenstone (2011); the NOAA 2023–2025 window alone is too short to estimate this. |
| Cook County Medical Examiner heat-related death records | Cook County Government (public data portal) | Local ground-truth for heat-attributable deaths, to validate/calibrate the dose-response estimate above. |
| BEA Local Area GDP and Personal Income | U.S. Bureau of Economic Analysis | Needed for the "conventional growth baseline" the climate damages are measured against (Research Question 1). |
| EIA residential/commercial energy consumption and prices, Illinois | U.S. Energy Information Administration | State Energy Data System used in Deschênes & Greenstone (2011) for the energy-demand response function; needed to estimate increased cooling costs under warming. |
| CMIP6 historical + projected daily temperature/precipitation (alternative/backup to NEX-GDDP-CMIP6) | NASA / NOAA NClimGrid-Daily | Backup historical daily climate source if the NEX-GDDP pull (still a skeleton) stalls, and for validating downscaled projections against observed data. |
| EPA Value of a Statistical Life / value of a statistical life-year guidance | U.S. EPA, National Center for Environmental Economics | Provides the monetization parameters for the mortality channel (VSL / VSLY), as used in both attached papers. |
| CDC/ATSDR Social Vulnerability Index (SVI) | CDC/ATSDR | Identifies which Cook County tracts are most vulnerable to heat and least able to adapt — informs both damage distribution and adaptation targeting. |
| NOAA Storm Events Database (heat wave events) | NOAA NCEI | Historical record of Cook County/Chicago heat wave events (e.g., 1995, 1999, 2012) for context and validation against the mortality dose-response estimate. |
| Local adaptation program data (cooling centers, tree canopy / CAPA Heat Watch, building codes, Chicago heat emergency plans) | City of Chicago / Cook County agencies | Needed for Part 2 (adaptation assessment) — catalog of existing and candidate adaptations and their costs. |
| FEMA National Risk Index | FEMA | Cross-check / supplementary hazard and social-vulnerability scoring at the county level. |

## Repository Structure
```text
chicago-climate-forecast/
├── README.md
├── .gitignore
├── .env.example                 # API key names only, never real keys
├── Makefile                     # pipeline entry point
│
├── config/
│   ├── data_sources.yml         # URLs, versions, access dates
│   ├── environment.yml          # conda environment
│   └── geography.yml            # FIPS codes, bounding box, station IDs
│
├── data/
│   ├── HHI Data 2024 United States.csv          # broader-project source, not used by the final project
│   ├── NOAA_CookCountyClimate_2023_2025.csv     # broader-project source, not used by the final project
│   ├── processed/
│   │   ├── chicago_climate.db                   # committed; built by build_sqlite.py, read by both notebooks
│   │   └── cook_county_tracts.geojson            # committed; tract geometry + ACS, from download_tract_census.py
│   └── lst_data/                # land surface temp NetCDF (gitignored, ~170 MB)
│       ├── day/
│       └── night/
│
├── sql/
│   └── chicago_climate_queries.sql  # the 13 required SQL queries, graded separately from the notebooks
│
├── src/
│   └── chicago_forecast/
│       ├── data/
│       │   ├── download_census.py
│       │   ├── download_tract_census.py
│       │   ├── download_noaa.py
│       │   ├── download_bls_qcew.py
│       │   ├── download_nex_gddp.py             # broader-project source, skeleton only
│       │   ├── build_sqlite.py                   # assembles data/processed/chicago_climate.db
│       │   ├── test_download_census.py
│       │   ├── LST-UHI_eda.ipynb                 # data pipeline + general UHI exploration
│       │   └── cook_county_heat_income_eda.ipynb # final project: the graded deliverable
│       └── utils/
│           └── provenance.py        # logs source, date, checksum of downloads
│
│   Planned (not yet created, broader project only):
├── LICENSE
├── CITATION.cff
├── config/scenarios.yml         # SSPs, models, time horizons
├── data/raw/, interim/, processed/
├── data/provenance/             # committed download log
├── src/climate/                 # downscaling, bias correction, degree-days
├── src/baseline/                # conventional growth projection
├── src/damages/                 # damage functions, one module per sector
├── src/forecast/                # combine baseline + damages, uncertainty
├── notebooks/                   # numbered exploration notebooks
├── tests/                       # unit tests
├── docs/                        # methodology and decision log
├── results/figures/, tables/
└── references/                  # .bib file
```

## Setup

1. **Create the environment** (conda recommended; the geo/NetCDF stack is much easier via conda-forge than pip):
   ```bash
   make env                      # conda env create -f environment.yml
   conda activate chicago-climate
   ```
   After pulling changes that edit `environment.yml`, update in place instead of recreating:
   ```bash
   make update-env
   ```

   **pip fallback (no conda available):** there's no `requirements.txt` yet; install the same packages listed in [environment.yml](config/environment.yml) via pip into a virtual environment:
   ```bash
   python -m venv .venv
   source .venv/bin/activate          # Windows: .venv\Scripts\activate
   pip install numpy pandas pyarrow scipy xarray dask netcdf4 h5netcdf zarr fsspec \
       s3fs gcsfs intake-esm cftime geopandas rioxarray regionmask cartopy \
       statsmodels linearmodels scikit-learn matplotlib seaborn requests pyyaml \
       python-dotenv pytest ruff pre-commit jupyterlab ipykernel nbstripout "cdsapi>=0.7.7"
   ```
   `cartopy`, `geopandas`, and `rioxarray` depend on GDAL/GEOS/PROJ, which pip does not bundle — on Windows especially, this install can fail without those system libraries already present. If it does, use conda (above) or WSL instead of debugging GDAL by hand.

2. **Set up API keys.** Copy [.env.example](.env.example) to `.env` (gitignored — never commit real keys) and fill in the ones you have:
   ```bash
   cp .env.example .env
   ```
   | Variable | Needed for | Get a key |
   |---|---|---|
   | `CENSUS_API_KEY` | `download_census.py`, `download_tract_census.py` | [api.census.gov/data/key_signup.html](https://api.census.gov/data/key_signup.html) (free; the scripts also work keyless at a low rate limit) |
   | `NOAA_API_KEY` | `download_noaa.py` — **required**, unlike most sources in this repo; NOAA's CDO API v2 has no keyless fallback | [ncdc.noaa.gov/cdo-web/token](https://www.ncdc.noaa.gov/cdo-web/token) (free, instant) |
   | `BLS_API_KEY` *(not needed)* | `download_bls_qcew.py` uses BLS's public CSV data-slice endpoint, which needs no key; this variable is only useful if you later switch to the registered BLS API v2 | [data.bls.gov/registrationEngine](https://data.bls.gov/registrationEngine/) |
   | `BEA_API_KEY` *(planned, broader project only)* | Local GDP/personal income download, once written | [apps.bea.gov/API/signup](https://apps.bea.gov/API/signup/) |
   | `FRED_API_KEY` *(planned, broader project only)* | Any FRED-sourced macro series | [fred.stlouisfed.org/docs/api/api_key.html](https://fred.stlouisfed.org/docs/api/api_key.html) |

   NASA NEX-GDDP-CMIP6 (via AWS Open Data) is anonymous/public and needs no key. NOAA's CDO
   API (used for the O'Hare ground-truth temperature check) does require a key, unlike NOAA
   NCEI's bulk/manual-download data used elsewhere in this repo — don't conflate the two.

   **Copernicus Climate Data Store (CDS)** — needed if we pull ERA5 reanalysis or other CDS-hosted climate data; uses a different mechanism than the rest of our keys, so it does *not* go in `.env`:
   1. Register/log in at [cds.climate.copernicus.eu](https://cds.climate.copernicus.eu/how-to-api) and accept each dataset's Terms of Use on its own download page before requesting it.
   2. Copy the personal access token shown there into a `.cdsapirc` file in your home directory (`%USERPROFILE%\.cdsapirc` on Windows, `$HOME/.cdsapirc` on macOS/Linux — see the [Windows setup guide](https://confluence.ecmwf.int/spaces/CKB/pages/121847376/How+to+install+and+use+CDS+API+on+Windows) for Windows-specific steps):
      ```
      url: https://cds.climate.copernicus.eu/api
      key: <PERSONAL-ACCESS-TOKEN>
      ```
   3. Install the client: `pip install "cdsapi>=0.7.7"` (listed in the pip section of [environment.yml](config/environment.yml)).
   4. `.cdsapirc` is a dotfile outside the repo, so it's never gitignored or committed by mistake — but treat it like a secret all the same.

3. **Verify the environment** by running the test suite and the one working download script:
   ```bash
   make test
   make data-census   # downloads ACS data to data/raw/census/
   ```

## Reproducing the Analysis

For the final project (the two notebooks and the SQL file), see
[Final Project: Start Here](#final-project-start-here) above — the committed database means
no commands are required at all unless you want to regenerate the data from scratch.

For the broader forecasting project: TBD - ordered commands (e.g., `make climate`, `make forecast`).

## Scenarios and Assumptions
TBD - SSPs used, models used, discount rate, base period, key limitations

## Limitations & Use of AI

- **Downscaling and climate-model uncertainty.** NEX-GDDP-CMIP6 projections are bias-corrected and statistically downscaled from global models; each model/scenario is a single run, not an ensemble, so our estimates do not fully capture inter-model or internal-variability uncertainty. Following [Hsiang et al. (2017)](https://www.science.org/doi/10.1126/science.aal4369), we should report damages as distributions across climate realizations and scenarios (e.g., SSP2-4.5 vs. SSP5-8.5) rather than single point estimates.
- **Damage-function transferability.** The mortality and labor/energy dose-response functions we plan to use ([Deschênes & Greenstone 2011](https://www.aeaweb.org/articles?id=10.1257/app.3.4.152); Hsiang et al. 2017) are estimated on national (or other-geography) samples. Applying them to Cook County assumes the county's temperature-response relationship resembles the national average; local factors — Chicago's housing stock, AC penetration, demographic composition, and the urban heat island effect — may make Cook County's true sensitivity higher or lower than the national estimate. We treat this as an open calibration question, not a solved one.
- **Adaptation is likely overstated as a cost.** The dose-response functions estimated from *year-to-year* weather variation will tend to overstate the damage from *permanent* climate change, because they don't capture adaptations only worth making in response to a lasting shift (e.g., building retrofits, migration, institutional changes). Our baseline damage estimates (Part 1) inherit this limitation; Part 2 (adaptation assessment) is a separate, deliberate attempt to quantify how much adaptation could close that gap — not a model of adaptation that's already baked into Part 1.
- **No adaptation is modeled in the baseline forecast.** Until Part 2 is complete, the adjusted 2060 forecast should be read as "no further adaptation beyond what's already reflected in historical data," not as a prediction of actual outcomes.
- **Data gaps.** Several needed data sources are not yet integrated (see [Planned additions](#planned-additions-not-yet-integrated)), and some current sources were manually downloaded without a reproducible script (NOAA climate CSV, ESA CCI LST NetCDFs, HHI index). Findings should be treated as provisional until these are resolved.
- **Monetization choices matter.** Value of a Statistical Life (VSL) and life-year valuations are contested and sensitive to the age/income profile of those affected; results should always be reported alongside the valuation assumptions used, not as a single "true" dollar figure.
- **Use of AI.** Portions of this repository — including code scaffolding, documentation (such as this README), and exploratory data analysis — were drafted with the assistance of Claude Code (Anthropic). AI-assisted output has been reviewed by the project author, but all econometric specifications, results, and conclusions are independently verified before usage. AI tools were not used to generate or alter underlying data.

## Citation / License / Contact

**Citation.** A `CITATION.cff` is planned but not yet added. Preliminary citation:

> Straus, S. (2026). *chicago-climate-forecast* [Software/dataset]. GitHub. https://github.com/shstraus/chicago-climate-forecast

**License.**
- **Code** (scripts, notebooks' code cells, configuration): [MIT License](LICENSE).
- **Data and written outputs** (processed datasets, figures, tables, report text produced by this project — not the third-party raw data it ingests): [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Give attribution to this repository when reusing.
- Third-party data retained in `data/` (Census, NOAA, ESA CCI, etc.) remain under their original providers' terms — see [Data Sources](#data-sources) for each provider.

**Contact.** Sam Straus — [github.com/shstraus](https://github.com/shstraus). Open an issue on this repository for questions or to report a problem.
