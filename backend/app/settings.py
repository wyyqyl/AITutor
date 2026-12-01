import os
from dataclasses import dataclass, field
from pathlib import Path
from typing import Self

from sqlalchemy import URL


@dataclass(frozen=True)
class Settings:
    database_host: str
    database_name: str
    database_user: str
    database_password: str = field(repr=False)
    database_port: int = 5432
    identity_mode: str = "disabled"
    identity_key: str = field(default="", repr=False)
    material_root: Path = Path("private-materials")
    web_root: Path | None = None
    privacy_maintenance: bool = False
    exercise_push: bool = False

    @classmethod
    def from_environment(cls) -> Self:
        return cls(
            database_host=os.getenv("DB_HOST", "127.0.0.1"),
            database_name=os.getenv("DB_NAME", "learning_companion"),
            database_user=os.getenv("DB_USER", "learning_companion"),
            database_password=os.getenv("DB_PASSWORD", ""),
            database_port=int(os.getenv("DB_PORT", "5432")),
            identity_mode=os.getenv("IDENTITY_MODE", "disabled"),
            identity_key=os.getenv("IDENTITY_KEY", ""),
            material_root=Path(os.getenv("MATERIAL_ROOT", "private-materials")).resolve(),
            web_root=Path(value).resolve() if (value := os.getenv("WEB_ROOT")) else None,
            privacy_maintenance=os.getenv("PRIVACY_MAINTENANCE") == "true",
            exercise_push=os.getenv("EXERCISE_PUSH_ENABLED") == "true",
        )

    def database_url(self) -> URL:
        return URL.create(
            "postgresql+psycopg",
            username=self.database_user,
            password=self.database_password,
            host=self.database_host,
            port=self.database_port,
            database=self.database_name,
        )
