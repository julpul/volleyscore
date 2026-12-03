# VolleyScore Platform

[![CI](https://github.com/julpul/volleyscore/workflows/CI/badge.svg)](https://github.com/julpul/volleyscore/actions/workflows/ci.yml)

A small API for volleyball match results (FastAPI + PostgreSQL).

The app is simple on purpose. I use this repo to learn everything around it:
containers, CI, and next infrastructure on AWS and Kubernetes.

## Run it

With Docker (app + Postgres):

```bash
docker compose up -d --build --wait
bash scripts/smoke_test.sh        # end-to-end check against the running stack
```

Without Docker (SQLite, needs [uv](https://docs.astral.sh/uv/)):

```bash
uv sync
uv run uvicorn app.main:app --reload    # http://localhost:8000/docs
uv run pytest -v
```

## API

| Endpoint | What it does |
|---|---|
| `GET /health` | Is the process alive? Does not touch the database. |
| `GET /ready` | Can it take traffic? Checks the database. |
| `GET /metrics` | Prometheus metrics. |
| `GET /matches` | Latest matches, newest first. |
| `POST /matches` | Add a result. Best of five: one team must win exactly 3 sets. |
| `GET /matches/{id}` | One match. |
| `DELETE /matches/{id}` | Remove a match. |
| `GET /stats` | Number of matches, home wins and away wins. |

## CI

Every pull request and every push to `main` runs three jobs in GitHub Actions:

1. **test**: ruff and unit tests.
2. **integration**: starts the Compose stack and runs the smoke test against it.
3. **image**: builds the image and scans it with Trivy. On `main` it is pushed to
   `ghcr.io/julpul/volleyscore` (linux/amd64).

## Roadmap

- [x] API with health, readiness and metrics endpoints
- [x] Multi-stage Docker image, Compose stack with Postgres
- [x] CI: lint, tests, smoke test, image scan, push to GHCR
- [ ] Terraform: run it on AWS (EC2)
- [ ] Kubernetes manifests, tested on kind
