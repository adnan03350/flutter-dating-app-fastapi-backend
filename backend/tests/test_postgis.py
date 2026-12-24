"""Runs only where the database provides PostGIS (CI uses infra/postgres)."""
import os

import pytest
from sqlalchemy import text

from app import db as dbmod

pytestmark = pytest.mark.skipif(
    not os.environ.get("TEST_DATABASE_URL"), reason="needs PostgreSQL with PostGIS (CI)")


@pytest.mark.asyncio
async def test_postgis_available_and_coarse_cells_work_with_spatial_queries(client):
    async with dbmod.session_factory()() as s:
        ver = (await s.execute(text("SELECT postgis_version()"))).scalar()
        assert ver
        # Cell centres (all we ever store) can be indexed and range-queried geographically.
        await s.execute(text("CREATE TEMP TABLE c (id int, g geography(Point,4326))"))
        await s.execute(text("CREATE INDEX ON c USING gist (g)"))
        await s.execute(text("INSERT INTO c VALUES (1, ST_MakePoint(-0.1278, 51.5074)::geography), (2, ST_MakePoint(2.3522, 48.8566)::geography)"))
        near = (await s.execute(text("SELECT id FROM c WHERE ST_DWithin(g, ST_MakePoint(-0.12, 51.5)::geography, 50000)"))).scalars().all()
        assert near == [1]
