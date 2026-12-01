import asyncio
from pathlib import Path

from alembic.config import Config
from alembic.script import ScriptDirectory
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncEngine, create_async_engine

from app.settings import Settings


def migration_head() -> str:
    folder = Path(__file__).resolve().parent.parent
    config = Config(str(folder / "alembic.ini"))
    config.set_main_option("script_location", str(folder / "alembic"))
    head = ScriptDirectory.from_config(config).get_current_head()
    if head is None:
        raise RuntimeError("Missing initial schema migration")
    return head


def open_engine(settings: Settings) -> AsyncEngine:
    return create_async_engine(
        settings.database_url(),
        connect_args={"connect_timeout": 3},
        hide_parameters=True,
    )


async def schema_ready(engine: AsyncEngine, expected_head: str) -> bool:
    try:
        async with asyncio.timeout(4), engine.connect() as connection:
            versions = await connection.scalars(text("SELECT version_num FROM alembic_version"))
            return versions.all() == [expected_head]
    except (SQLAlchemyError, TimeoutError):
        return False
