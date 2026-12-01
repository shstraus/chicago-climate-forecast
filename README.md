# chicago-climate-forecast
## Overview
One paragraph: research question, geography, horizon, and the core contribution
(conventional growth baseline + climate damages from CMIP6-driven projections).

## Research Questions
1. ...
2. ...

## Method Summary
Baseline projection → climate projection → damage functions → adjusted forecast
(include a simple diagram)

## Data Sources
| Dataset | Provider | Geography | Years | Script |
(table linking each source to the script that downloads it)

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
│   ├── HHI Data 2024 United States.csv
│   ├── NOAA_CookCountyClimate_2023_2025.csv
│   └── lst_data/                # land surface temp NetCDF (gitignored, ~170 MB)
│       ├── day/
│       └── night/
│
├── src/
│   ├── data/
│   │   ├── download_census.py
│   │   ├── download_nex_gddp.py
│   │   ├── test_download_census.py
│   │   └── LST-UHI_eda.ipynb    # LST / urban heat island exploration
│   └── utils/
│       └── provenance.py        # logs source, date, checksum of downloads
│
│   Planned (not yet created):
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
- Environment creation (conda/pip) commands
- API keys needed (Census, BEA, FRED...) and where to put them (.env)

## Reproducing the Analysis
Ordered commands (e.g., `make data`, `make climate`, `make forecast`)

## Scenarios and Assumptions
SSPs used, models used, discount rate, base period, key limitations

## Limitations
Be upfront: downscaling uncertainty, damage-function transferability,
no adaptation modeling, etc.

## Citation / License / Contact
