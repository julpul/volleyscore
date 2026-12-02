"""Runtime configuration.

Everything that differs between environments (laptop, CI, Docker Compose, Kubernetes, AWS)
comes from environment variables, never from code. That is the 12-factor "config" rule:
the same container image runs everywhere, only the environment changes.
"""

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    database_url: str
    app_version: str
    environment: str


def get_settings() -> Settings:
    return Settings(
        # SQLite by default so `uvicorn app.main:app` works with zero setup.
        # Compose, Kubernetes and AWS override it with a PostgreSQL URL.
        database_url=os.getenv("DATABASE_URL", "sqlite:///./volleyscore.db"),
        app_version=os.getenv("APP_VERSION", "dev"),
        environment=os.getenv("APP_ENV", "local"),
    )
