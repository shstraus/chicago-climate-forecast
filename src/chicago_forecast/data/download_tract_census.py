"""Download Cook County tract geometry (TIGER/Line) and tract-level ACS 5-year estimates,
then join them into one GeoDataFrame for spatially joining LST pixels to tracts.

Outputs
-------
data/raw/census/tiger_tracts_<year>.zip            Untouched TIGER/Line shapefile archive
data/raw/census/acs5_cook_county_tracts_<year>.json Untouched ACS API response
data/processed/cook_county_tracts.geojson           Tract geometry + ACS, one row per tract
                                                     (GeoJSON, not parquet, so it isn't
                                                     gitignored and graders can run the
                                                     notebooks without regenerating it)
data/provenance/downloads.jsonl                     One log line per raw file

Usage
-----
    python -m chicago_forecast.data.download_tract_census

Requires CENSUS_API_KEY in .env (free: https://api.census.gov/data/key_signup.html).
The API also works without a key at a low rate limit, so a missing key only warns.
"""

from __future__ import annotations

import logging
import os
import zipfile
from pathlib import Path

import geopandas as gpd
import pandas as pd
import requests
from dotenv import load_dotenv

from chicago_forecast.utils.provenance import load_config, log_download, repo_root
from chicago_forecast.data.download_census import SENTINEL_THRESHOLD, build_params, fetch_acs, make_session

log = logging.getLogger(__name__)

API_URL = "https://api.census.gov/data/{year}/acs/acs5"


def download_tract_geometry(year: int, raw_dir: Path) -> gpd.GeoDataFrame:
    """Download and unzip the statewide (IL) TIGER/Line tract shapefile, filter to Cook County."""
    cfg = load_config("data_sources")["tract_acs5"]
    url = cfg["tiger_url"].format(year=year)
    zip_path = raw_dir / f"tiger_tracts_{year}.zip"

    if not zip_path.exists():
        resp = requests.get(url, timeout=120)
        resp.raise_for_status()
        zip_path.write_bytes(resp.content)
        log_download(source="US Census TIGER/Line", url=url, params=None, out_path=zip_path)
        log.info("Downloaded %s", zip_path.name)
    else:
        log.info("Skipping %s (exists)", zip_path.name)

    extract_dir = raw_dir / f"tiger_tracts_{year}"
    if not extract_dir.exists():
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(extract_dir)

    shp = next(extract_dir.glob("*.shp"))
    gdf = gpd.read_file(shp)
    gdf = gdf[gdf["COUNTYFP"] == "031"].copy()  # Cook County only
    return gdf[["GEOID", "geometry"]].to_crs("EPSG:4326")


def download_tract_acs(year: int, raw_dir: Path) -> pd.DataFrame:
    """Tract-level ACS for Cook County, tidied and with the age-65+ aggregation computed."""
    load_dotenv(repo_root() / ".env")
    api_key = os.getenv("CENSUS_API_KEY")
    if not api_key:
        log.warning("CENSUS_API_KEY not set; using the keyless (rate-limited) API.")

    geos = load_config("geography")["geographies"]
    cfg = load_config("data_sources")["tract_acs5"]
    rename: dict[str, str] = cfg["variables"]

    out_path = raw_dir / f"acs5_cook_county_tracts_{year}.json"
    params = build_params(list(rename), geos["cook_county_tracts"], api_key)

    session = make_session()
    if out_path.exists():
        log.info("Skipping %s (exists)", out_path.name)
        import json

        raw = json.loads(out_path.read_text())
    else:
        raw = fetch_acs(session, year, params)
        import json

        out_path.write_text(json.dumps(raw))
        safe_params = {k: v for k, v in params.items() if k != "key"}
        log_download(source="US Census Bureau ACS 5-year API", url=API_URL.format(year=year), params=safe_params, out_path=out_path)
        log.info("Downloaded %s", out_path.name)

    df = pd.DataFrame(raw[1:], columns=raw[0])
    for col in rename:
        df[col] = pd.to_numeric(df[col], errors="coerce")
        df.loc[df[col] <= SENTINEL_THRESHOLD, col] = pd.NA
    df = df.rename(columns=rename)

    # GEOID = state + county + tract, zero-padded, matching TIGER's GEOID.
    df["GEOID"] = df["state"] + df["county"] + df["tract"]

    age_65_cols = [c for c in df.columns if c.startswith(("male_", "female_"))]
    df["pop_65_plus"] = df[age_65_cols].sum(axis=1, min_count=1)
    df["pct_65_plus"] = df["pop_65_plus"] / df["total_population"]
    df["pct_below_poverty"] = df["population_below_poverty"] / df["total_population"]

    keep = ["GEOID", "total_population", "median_household_income", "pop_65_plus", "pct_65_plus", "pct_below_poverty"]
    return df[keep]


def run(year: int | None = None) -> gpd.GeoDataFrame:
    cfg = load_config("data_sources")["tract_acs5"]
    year = year or cfg["years"][-1]

    raw_dir = repo_root() / "data" / "raw" / "census"
    processed_dir = repo_root() / "data" / "processed"
    raw_dir.mkdir(parents=True, exist_ok=True)
    processed_dir.mkdir(parents=True, exist_ok=True)

    tracts = download_tract_geometry(cfg["tiger_year"], raw_dir)
    acs = download_tract_acs(year, raw_dir)

    merged = tracts.merge(acs, on="GEOID", how="left")
    missing = merged["total_population"].isna().sum()
    if missing:
        log.warning("%d of %d tracts have no matching ACS row", missing, len(merged))

    out_path = processed_dir / "cook_county_tracts.geojson"
    out_path.unlink(missing_ok=True)  # always rebuild from scratch, never append
    merged.to_file(out_path, driver="GeoJSON")
    log.info("Wrote %d tracts to %s", len(merged), out_path)
    return merged


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    run()
