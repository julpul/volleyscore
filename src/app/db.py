"""Database plumbing: engine creation and a start-up wait loop."""

import logging
import time

from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import DeclarativeBase

log = logging.getLogger(__name__)


class Base(DeclarativeBase):
    pass


def make_engine(url: str) -> Engine:
    connect_args = {"check_same_thread": False} if url.startswith("sqlite") else {}
    # pool_pre_ping: test a pooled connection before using it, so a restarted
    # database does not leave the app with dead connections.
    return create_engine(url, pool_pre_ping=True, connect_args=connect_args)


def wait_for_db(engine: Engine, attempts: int = 15, delay: float = 2.0) -> None:
    """Block until the database answers.

    Containers start in any order (Compose, Kubernetes, EC2 user data), so the app
    must not crash just because PostgreSQL is still booting.
    """
    for attempt in range(1, attempts + 1):
        try:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            log.info("database is reachable")
            return
        except Exception as exc:  # noqa: BLE001 - any connection error means "not yet"
            log.warning("database not ready (attempt %s/%s): %s", attempt, attempts, exc)
            time.sleep(delay)
    raise RuntimeError("database is not reachable, giving up")
