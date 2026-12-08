"""Assemble the SQLite database used for the SQL deliverable and the models.

Inputs (must already exist; run the download scripts / notebook export cell first)
------------------------------------------------------------------------------
data/interim/lst_pixel_month.parquet   One row per pixel x month x observation_time.
                                        Exported from the notebook's `lst_combined_ds`.
data/processed/cook_county_tracts.geojson Tract geometry + ACS. From download_tract_census.py.
data/interim/noaa_monthly.csv          Monthly O'Hare TMAX/TMIN/TAVG. From download_noaa.py.
data/interim/bls_qcew_annual.csv       Cook County annual employment/wages by industry.
                                        From download_bls_qcew.py.

Output
------
data/processed/chicago_climate.db   SQLite database with tables:
    pixel          - dimension: one row per distinct pixel (lat, lon, land_cover_group)
    pixel_month    - fact table: pixel_id (int FK) x month x observation_time -> LST
    pixel_tract    - pixel_id -> GEOID crosswalk (spatial join, nearest-containing tract)
    tract_acs      - tract-level ACS attributes (no geometry; SQLite has no native GIS type)
    noaa_monthly   - O'Hare monthly air temperature
    bls_qcew_annual - Cook County annual employment/wages, total + heat-exposed industries

The pixel's lat/lon string and land-cover label are pulled out into the `pixel` dimension
table so the ~5M-row fact table only carries a small integer FK, not repeated text -- this
is what keeps the database under GitHub's 100 MB file limit.

Physically implausible LST readings (below -40C or above 45C -- impossible for this region;
see sql/chicago_climate_queries.sql's data-validity queries, which document 208 such rows
before this filter existed) are dropped here, before anything is written to the database, so
every table, SQL query, and model downstream sees only plausible values. Re-running the SQL
file's own validity queries against the current database will correctly return 0 rows.

Usage
-----
    python -m chicago_forecast.data.build_sqlite
"""

from __future__ import annotations

import logging
import sqlite3

import geopandas as gpd
import pandas as pd

from chicago_forecast.utils.provenance import repo_root

log = logging.getLogger(__name__)


def build_dim_pixel(pixel_month: pd.DataFrame) -> pd.DataFrame:
    """One row per distinct pixel, with a compact integer id replacing the lat/lon string."""
    pixels = pixel_month[["pixel_id", "lat", "lon", "land_cover_group"]].drop_duplicates("pixel_id")
    pixels = pixels.reset_index(drop=True)
    pixels.insert(0, "pixel_key", pixels.index)
    return pixels


def build_pixel_tract_crosswalk(dim_pixel: pd.DataFrame, tracts: gpd.GeoDataFrame) -> pd.DataFrame:
    """Spatial-join each pixel's centroid to the tract that contains it.

    Pixels outside Cook County (the LST bbox is deliberately larger than the county)
    get no match and are dropped from this crosswalk, but stay in pixel_month itself.
    """
    points = gpd.GeoDataFrame(
        dim_pixel[["pixel_key"]],
        geometry=gpd.points_from_xy(dim_pixel["lon"], dim_pixel["lat"]),
        crs="EPSG:4326",
    )
    joined = gpd.sjoin(points, tracts[["GEOID", "geometry"]], how="inner", predicate="within")
    return joined[["pixel_key", "GEOID"]].rename(columns={"GEOID": "geoid"})


def run() -> None:
    interim_dir = repo_root() / "data" / "interim"
    processed_dir = repo_root() / "data" / "processed"
    processed_dir.mkdir(parents=True, exist_ok=True)

    pixel_month = pd.read_parquet(interim_dir / "lst_pixel_month.parquet")
    tracts = gpd.read_file(processed_dir / "cook_county_tracts.geojson")
    noaa_monthly = pd.read_csv(interim_dir / "noaa_monthly.csv", parse_dates=["month"])
    bls_qcew_annual = pd.read_csv(interim_dir / "bls_qcew_annual.csv")

    log.info("land_cover_group unique values: %s", sorted(pixel_month["land_cover_group"].dropna().unique()))

    n_before = len(pixel_month)
    pixel_month = pixel_month[pixel_month["lst_c"].between(-40, 45)]
    log.info(
        "Dropped %d of %d pixel-months as physically implausible (lst_c outside -40..45 C)",
        n_before - len(pixel_month), n_before,
    )

    dim_pixel = build_dim_pixel(pixel_month)
    crosswalk = build_pixel_tract_crosswalk(dim_pixel, tracts)
    log.info("%d of %d distinct pixels matched to a Cook County tract", crosswalk["pixel_key"].nunique(), len(dim_pixel))

    # The LST bbox deliberately extends beyond Cook County (see config/geography.yml), but
    # pixels outside it have no tract to join to and aren't part of this analysis's scope.
    # Restricting the fact table to in-county pixels keeps the database well under GitHub's
    # 100 MB file limit; the full pixel-month parquet (data/interim/) still has everything.
    in_county_keys = set(crosswalk["pixel_key"])
    dim_pixel = dim_pixel[dim_pixel["pixel_key"].isin(in_county_keys)]

    fact = pixel_month.merge(dim_pixel[["pixel_id", "pixel_key"]], on="pixel_id", how="inner")
    fact["year_month"] = fact["time"].dt.year * 100 + fact["time"].dt.month  # e.g. 202307, not a string
    fact["is_day"] = (fact["observation_time"] == "day").astype("int8")      # 1 = day, 0 = night
    fact = fact[["pixel_key", "year_month", "is_day", "lst_c", "lst_uncertainty", "n"]]

    tract_acs = pd.DataFrame(tracts.drop(columns="geometry"))

    db_path = processed_dir / "chicago_climate.db"
    db_path.unlink(missing_ok=True)  # always rebuild from scratch, never append
    con = sqlite3.connect(db_path)
    try:
        dim_pixel[["pixel_key", "lat", "lon", "land_cover_group"]].to_sql("pixel", con, index=False)
        fact.to_sql("pixel_month", con, index=False)
        crosswalk.to_sql("pixel_tract", con, index=False)
        tract_acs.to_sql("tract_acs", con, index=False)
        noaa_monthly.to_sql("noaa_monthly", con, index=False)
        bls_qcew_annual.to_sql("bls_qcew_annual", con, index=False)

        con.execute("CREATE INDEX idx_pixel_month_key ON pixel_month(pixel_key)")
        con.execute("CREATE INDEX idx_pixel_month_ym ON pixel_month(year_month, is_day)")
        con.execute("CREATE INDEX idx_pixel_tract_key ON pixel_tract(pixel_key)")
        con.execute("CREATE INDEX idx_tract_acs_geoid ON tract_acs(GEOID)")
        con.execute("CREATE INDEX idx_bls_qcew_year ON bls_qcew_annual(year, industry_code)")
        con.commit()
        con.execute("VACUUM")
    finally:
        con.close()

    log.info("Wrote %s (%.1f MB)", db_path, db_path.stat().st_size / 1e6)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    run()
