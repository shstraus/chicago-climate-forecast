# chicago-climate-forecast
## Overview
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
   - Characterize urban heat island effects specific to Chicago/Cook County using land surface temperature (LST) data (see [LST-UHI_eda.ipynb](src/data/LST-UHI_eda.ipynb)).
2. **Price the fix.** Catalog candidate adaptations (cooling centers, tree canopy/albedo changes, building codes, worker heat-safety rules, emergency response), estimate their cost, and rank them by projected damage reduction per dollar.
3. **Put findings in front of decision-makers.** Package the damage and adaptation findings for Cook County and municipal leaders, and assess their baseline awareness and willingness to act.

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
