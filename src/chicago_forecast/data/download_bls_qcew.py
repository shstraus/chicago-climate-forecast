"""Download annual BLS QCEW (Quarterly Census of Employment and Wages) data for Cook
County, to add an economic angle: does employment/wages in heat-exposed industries
(construction, outdoor trade/transport, leisure & hospitality) track the LST/UHI trends?

Outputs
-------
data/raw/bls/qcew_<area_fips>_<year>.csv   Untouched CSV slices (one per year; BLS
                                            publishes one "area" file per year covering
                                            every industry and ownership type)
data/interim/bls_qcew_annual.csv           Filtered to the industries/ownership in
                                            config/data_sources.yml (total + supersectors)
data/provenance/downloads.jsonl            One log line per raw file

Usage
-----
    python -m chicago_forecast.data.download_bls_qcew

No API key is required: this uses BLS's public CSV "data slice" endpoint
(data.bls.gov/cew/data/api/{year}/a/area/{area_fips}.csv), not the registered BLS API v2
time-series endpoint. BLS_API_KEY in .env is not used here but is harmless to have set.
"""

from __future__ import annotations

import logging

import pandas as pd
import requests

from chicago_forecast.utils.provenance import load_config, log_download, repo_root

log = logging.getLogger(__name__)

URL_TEMPLATE = "https://data.bls.gov/cew/data/api/{year}/a/area/{area_fips}.csv"


def fetch_year(session: requests.Session, area_fips: str, year: int) -> pd.DataFrame:
    url = URL_TEMPLATE.format(year=year, area_fips=area_fips)
    resp = session.get(url, timeout=60)
    resp.raise_for_status()
    return pd.read_csv(pd.io.common.BytesIO(resp.content))


def run(force: bool = False) -> pd.DataFrame:
    geo = load_config("geography")["bls_area"]
    cfg = load_config("data_sources")["bls_qcew"]
    area_fips = geo["fips"]

    raw_dir = repo_root() / "data" / "raw" / "bls"
    interim_dir = repo_root() / "data" / "interim"
    raw_dir.mkdir(parents=True, exist_ok=True)
    interim_dir.mkdir(parents=True, exist_ok=True)

    session = requests.Session()
    frames: list[pd.DataFrame] = []

    for year in cfg["years"]:
        out_path = raw_dir / f"qcew_{area_fips}_{year}.csv"
        if out_path.exists() and not force:
            log.info("Skipping %s (exists; pass force=True to re-download)", out_path.name)
            frames.append(pd.read_csv(out_path))
            continue

        try:
            df = fetch_year(session, area_fips, year)
        except requests.HTTPError as err:
            log.warning("FAILED %s: %s", year, err)
            continue

        df.to_csv(out_path, index=False)
        log_download(
            source="BLS QCEW (CSV data slice, annual, by area)",
            url=URL_TEMPLATE.format(year=year, area_fips=area_fips),
            params={"area_fips": area_fips, "year": year},
            out_path=out_path,
        )
        log.info("Downloaded %s (%d rows)", out_path.name, len(df))
        frames.append(df)

    if not frames:
        raise SystemExit("No data retrieved; see warnings above.")

    all_years = pd.concat(frames, ignore_index=True)

    # Keep only total covered employment (own_code) x the industries we configured.
    industries = cfg["industries"]
    keep = all_years[
        (all_years["own_code"].astype(str) == str(cfg["own_code"]))
        & (all_years["industry_code"].astype(str).isin(industries.keys()))
    ].copy()
    keep["industry_label"] = keep["industry_code"].astype(str).map(industries)

    cols = [
        "area_fips", "year", "own_code", "industry_code", "industry_label",
        "annual_avg_estabs", "annual_avg_emplvl", "total_annual_wages", "avg_annual_pay",
    ]
    keep = keep[cols].sort_values(["year", "industry_code"]).reset_index(drop=True)

    out_path = interim_dir / "bls_qcew_annual.csv"
    keep.to_csv(out_path, index=False)
    log.info("Wrote %d rows to %s", len(keep), out_path)
    return keep


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    run()
