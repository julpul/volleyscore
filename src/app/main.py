"""HTTP API.

Endpoints that matter for operations (not just for users):
  /health   liveness  - "is the process alive?"   (no database check on purpose)
  /ready    readiness - "can I receive traffic?"  (checks the database)
  /metrics  Prometheus metrics
"""

import logging
from collections.abc import Iterator
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, HTTPException, Request, Response, status
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from sqlalchemy import func, select, text
from sqlalchemy.orm import Session

from app import __version__
from app.config import Settings, get_settings
from app.db import Base, make_engine, wait_for_db
from app.metrics import metrics_middleware
from app.models import Match
from app.schemas import MatchIn, MatchOut, StatsOut

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        engine = make_engine(settings.database_url)
        wait_for_db(engine)
        # Good enough for a demo. A real service would run migrations (Alembic) instead.
        Base.metadata.create_all(engine)
        app.state.engine = engine
        yield
        engine.dispose()

    app = FastAPI(title="VolleyScore", version=__version__, lifespan=lifespan)
    app.middleware("http")(metrics_middleware)

    def get_session(request: Request) -> Iterator[Session]:
        with Session(request.app.state.engine) as session:
            yield session

    @app.get("/health")
    def health() -> dict:
        # Liveness must NOT depend on the database. If it did, a database outage would make
        # Kubernetes restart every app pod at once, which fixes nothing and adds load.
        return {"status": "ok", "version": settings.app_version, "env": settings.environment}

    @app.get("/ready")
    def ready(session: Session = Depends(get_session)) -> dict:
        try:
            session.execute(text("SELECT 1"))
        except Exception as exc:
            raise HTTPException(
                status.HTTP_503_SERVICE_UNAVAILABLE, "database unavailable"
            ) from exc
        return {"status": "ready"}

    @app.get("/metrics", include_in_schema=False)
    def metrics() -> Response:
        return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)

    @app.get("/matches", response_model=list[MatchOut])
    def list_matches(session: Session = Depends(get_session)):
        return session.scalars(select(Match).order_by(Match.id.desc()).limit(100)).all()

    @app.post("/matches", response_model=MatchOut, status_code=status.HTTP_201_CREATED)
    def create_match(payload: MatchIn, session: Session = Depends(get_session)):
        match = Match(**payload.model_dump())
        session.add(match)
        session.commit()
        session.refresh(match)
        return match

    @app.get("/matches/{match_id}", response_model=MatchOut)
    def get_match(match_id: int, session: Session = Depends(get_session)):
        match = session.get(Match, match_id)
        if match is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "match not found")
        return match

    @app.delete("/matches/{match_id}", status_code=status.HTTP_204_NO_CONTENT)
    def delete_match(match_id: int, session: Session = Depends(get_session)) -> Response:
        match = session.get(Match, match_id)
        if match is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "match not found")
        session.delete(match)
        session.commit()
        return Response(status_code=status.HTTP_204_NO_CONTENT)

    @app.get("/stats", response_model=StatsOut)
    def stats(session: Session = Depends(get_session)):
        # One query, counted by the database: the table never has to be loaded into Python.
        matches, home_wins, away_wins = session.execute(
            select(
                func.count(Match.id),
                func.count(Match.id).filter(Match.home_sets > Match.away_sets),
                func.count(Match.id).filter(Match.away_sets > Match.home_sets),
            )
        ).one()
        return StatsOut(matches=matches, home_wins=home_wins, away_wins=away_wins)

    return app


app = create_app()
