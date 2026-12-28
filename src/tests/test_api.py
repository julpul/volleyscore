import pytest
from fastapi.testclient import TestClient
from prometheus_client import REGISTRY

from app.config import Settings
from app.db import Base
from app.main import create_app

VALID_MATCH = {
    "home_team": "Warsaw Eagles",
    "away_team": "Krakow Hawks",
    "home_sets": 3,
    "away_sets": 1,
}


@pytest.fixture
def client(tmp_path):
    settings = Settings(
        database_url=f"sqlite:///{tmp_path}/test.db", app_version="test", environment="test"
    )
    # The context manager runs the lifespan (database start-up), like a real server would.
    with TestClient(create_app(settings)) as test_client:
        yield test_client


def test_health_reports_version(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "version": "test", "env": "test"}


def test_ready_when_database_is_up(client):
    assert client.get("/ready").json() == {"status": "ready"}


def test_create_and_read_match(client):
    created = client.post("/matches", json=VALID_MATCH)
    assert created.status_code == 201
    body = created.json()
    assert body["winner"] == "Warsaw Eagles"

    fetched = client.get(f"/matches/{body['id']}")
    assert fetched.status_code == 200
    assert fetched.json()["home_sets"] == 3


def test_list_returns_newest_first(client):
    client.post("/matches", json=VALID_MATCH)
    client.post("/matches", json={**VALID_MATCH, "home_sets": 2, "away_sets": 3})
    matches = client.get("/matches").json()
    assert [m["winner"] for m in matches] == ["Krakow Hawks", "Warsaw Eagles"]


@pytest.mark.parametrize(
    ("home_sets", "away_sets"),
    [(3, 3), (2, 1), (4, 0), (0, 0)],
)
def test_invalid_scores_are_rejected(client, home_sets, away_sets):
    payload = {**VALID_MATCH, "home_sets": home_sets, "away_sets": away_sets}
    assert client.post("/matches", json=payload).status_code == 422


def test_team_cannot_play_itself(client):
    payload = {**VALID_MATCH, "away_team": "warsaw eagles"}
    assert client.post("/matches", json=payload).status_code == 422


def test_delete_match(client):
    match_id = client.post("/matches", json=VALID_MATCH).json()["id"]
    assert client.delete(f"/matches/{match_id}").status_code == 204
    assert client.get(f"/matches/{match_id}").status_code == 404


def test_missing_match_returns_404(client):
    assert client.get("/matches/999").status_code == 404


def test_stats_are_zero_without_matches(client):
    response = client.get("/stats")
    assert response.status_code == 200
    assert response.json() == {"matches": 0, "home_wins": 0, "away_wins": 0}


def test_stats_count_home_and_away_wins(client):
    client.post("/matches", json=VALID_MATCH)
    client.post("/matches", json={**VALID_MATCH, "home_sets": 3, "away_sets": 2})
    client.post("/matches", json={**VALID_MATCH, "home_sets": 0, "away_sets": 3})
    assert client.get("/stats").json() == {"matches": 3, "home_wins": 2, "away_wins": 1}


def test_metrics_use_route_templates(client):
    match_id = client.post("/matches", json=VALID_MATCH).json()["id"]
    client.get(f"/matches/{match_id}")
    metrics = client.get("/metrics").text
    assert "http_requests_total" in metrics
    assert 'path="/matches/{match_id}"' in metrics
    assert f'path="/matches/{match_id}"' not in metrics


def test_metrics_count_unhandled_errors(client):
    def errors() -> float:
        labels = {"method": "GET", "path": "/matches", "status": "500"}
        return REGISTRY.get_sample_value("http_requests_total", labels) or 0

    before = errors()
    # Without the table the query raises, like a real database failure would.
    Base.metadata.drop_all(client.app.state.engine)
    # Return the 500 like a real server instead of re-raising the exception in the test.
    broken = TestClient(client.app, raise_server_exceptions=False)
    assert broken.get("/matches").status_code == 500
    assert errors() == before + 1
