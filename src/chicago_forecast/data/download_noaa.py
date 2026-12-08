"""Download daily NOAA GHCND air-temperature data for O'Hare, to check LST against
ground-truth air temperature and to flag the physically-impossible LST pixels.

Outputs
-------
data/raw/noaa/ghcnd_<station>_<year>.json   Untouched API responses (one per year; the
                                             CDO API caps requests at 1 year of daily data)
data/interim/noaa_monthly.csv               Monthly mean TMAX/TMIN/TAVG (degrees C)
data/provenance/downloads.jsonl             One log line per raw file

Usage
-----
    python -m chicago_forecast.data.download_noaa

Requires NOAA_API_KEY in .env (free, instant: https://www.ncdc.noaa.gov/cdo-web/token).
Unlike the Census API, NOAA's CDO API has no keyless fallback — a token is required.

Note: this requests units=metric, so values come back in whole degrees C already, NOT
GHCND's native tenths-of-degree. Don't divide by 10 (a bug here originally did).
"""

from __future__ import annotations

import logging
import os
import time
from pathlib import Path

import pandas as pd
import requests
from dotenv import load_dotenv

from chicago_forecast.utils.provenance import load_config, log_download, repo_root

log = logging.getLogger(__name__)

API_URL = "https://www.ncdc.noaa.gov/cdo-web/api/v2/data"


def fetch_year(session: requests.Session, station: str, datatypes: list[str], year: int, units: str, api_key: str) -> list[dict]:
    """NOAA CDO caps `data` requests at 1 year and 1000 rows per page; paginate just in case."""
    results: list[dict] = []
    offset = 1
    while True:
        params = {
            "datasetid": "GHCND",
            "stationid": station,
            "datatypeid": datatypes,
            "startdate": f"{year}-01-01",
            "enddate": f"{year}-12-31",
            "units": units,
            "limit": 1000,
            "offset": offset,
        }
        resp = session.get(API_URL, params=params, headers={"token": api_key}, timeout=60)
        resp.raise_for_status()
        batch = resp.json().get("results", [])
        results.extend(batch)
        if len(batch) < 1000:
            break
        offset += 1000
        time.sleep(0.3)  # NOAA CDO allows 5 req/sec, 10,000 req/day
    return results


def run(start_year: int, end_year: int, force: bool = False) -> pd.DataFrame:
    load_dotenv(repo_root() / ".env")
    api_key = os.getenv("NOAA_API_KEY")
    if not api_key:
        raise SystemExit("NOAA_API_KEY not set in .env (get one at https://www.ncdc.noaa.gov/cdo-web/token)")

    geo = load_config("geography")["noaa_station"]
    cfg = load_config("data_sources")["noaa_ghcnd"]
    station = geo["id"]

    raw_dir = repo_root() / "data" / "raw" / "noaa"
    interim_dir = repo_root() / "data" / "interim"
    raw_dir.mkdir(parents=True, exist_ok=True)
    interim_dir.mkdir(parents=True, exist_ok=True)

    session = requests.Session()
    station_slug = station.replace(":", "_")
    rows: list[dict] = []

    for year in range(start_year, end_year + 1):
        out_path = raw_dir / f"ghcnd_{station_slug}_{year}.json"
        if out_path.exists() and not force:
            log.info("Skipping %s (exists; pass force=True to re-download)", out_path.name)
            import json

            rows.extend(json.loads(out_path.read_text()))
            continue

        try:
            year_rows = fetch_year(session, station, cfg["datatypes"], year, cfg["units"], api_key)
        except requests.HTTPError as err:
            log.warning("FAILED %s: %s", year, err)
            continue

        import json

        out_path.write_text(json.dumps(year_rows))
        log_download(
            source="NOAA Climate Data Online (GHCND)",
            url=API_URL,
            params={"stationid": station, "datatypeid": cfg["datatypes"], "year": year},
            out_path=out_path,
        )
        log.info("Downloaded %s (%d rows)", out_path.name, len(year_rows))
        rows.extend(year_rows)

    if not rows:
        raise SystemExit("No data retrieved; see warnings above.")

    df = pd.DataFrame(rows)
    df["date"] = pd.to_datetime(df["date"])
    # GHCND raw values are tenths-of-degree-C, but the CDO API already converts to whole
    # degrees when `units` is passed (we pass units=metric), so no /10 here.
    df["value_c"] = df["value"]
    daily = df.pivot_table(index="date", columns="datatype", values="value_c")
    monthly = daily.resample("MS").mean()
    monthly.columns = [f"{c.lower()}_c" for c in monthly.columns]
    monthly = monthly.reset_index().rename(columns={"date": "month"})

    out_path = interim_dir / "noaa_monthly.csv"
    monthly.to_csv(out_path, index=False)
    log.info("Wrote %d monthly rows to %s", len(monthly), out_path)
    return monthly


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    cfg = load_config("data_sources")["noaa_ghcnd"]
    start = pd.Timestamp(cfg["start_date"]).year
    end = pd.Timestamp(cfg["end_date"]).year
    run(start, end)
