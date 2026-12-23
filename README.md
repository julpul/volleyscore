# VolleyScore Platform

[![CI](https://github.com/julpul/volleyscore/workflows/CI/badge.svg)](https://github.com/julpul/volleyscore/actions/workflows/ci.yml)

A small API for volleyball match results (FastAPI + PostgreSQL).

The app is simple on purpose. I use this repo to learn everything around it:
containers, CI, infrastructure on AWS, Kubernetes and Helm.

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

## Kubernetes (Helm)

The app and Postgres are packaged as a Helm chart in `charts/volleyscore`.
The first iteration (plain `kubectl apply` manifests) is kept under the git tag `k8s-plain`.

```
charts/volleyscore/
  Chart.yaml               # chart metadata
  values.yaml              # image, replicas, resources, db, postgres, gateway
  templates/app.yaml       # ConfigMap + Deployment (2 replicas, probes, limits) + Service
  templates/postgres.yaml  # headless Service + StatefulSet with a PVC
  templates/gateway.yaml   # Gateway + HTTPRoute, behind gateway.enabled
k8s/                       # cluster-level resources, applied outside the chart
  namespace.yaml
  gatewayclass.yaml
```

### Run locally on kind

```bash
make kind-up            # create the cluster
make kind-deploy        # install Envoy Gateway, build and load the image, create the Secret, deploy the chart
make gateway-forward    # http://localhost:8080, keep it running
make smoke URL=http://localhost:8080    # in a second terminal
```

`make kind-forward` skips the gateway and connects straight to the app Service.

### Traffic through the Gateway

```
localhost:8080 -> port-forward -> Envoy proxy (Gateway) -> HTTPRoute -> Service volleyscore -> pods
```

- `make kind-gateway` installs [Envoy Gateway](https://gateway.envoyproxy.io/) (Gateway API CRDs and the
  controller) and the `GatewayClass`. These are shared by the whole cluster, so they live outside the chart.
- The `Gateway` and `HTTPRoute` belong to the app and are part of the chart. They are off by default
  (`gateway.enabled=false`), because they need the CRDs. `make kind-deploy` turns them on.
- kind has no load balancer, so the `Gateway` shows `PROGRAMMED: False` and a port-forward is needed.

The database password lives in a Secret that `make kind-deploy` generates once per cluster,
outside the chart, so it never lands in git. In production this would come from HashiCorp Vault via External Secrets.

### Everyday operations

| Task | Command |
|---|---|
| Check the chart | `helm lint charts/volleyscore` |
| See the rendered YAML | `helm template volleyscore charts/volleyscore -n volleyscore` |
| Deploy a specific image | `helm upgrade volleyscore charts/volleyscore -n volleyscore --reuse-values --set image.tag=sha-abc123` |
| Scale | `... --set replicaCount=3` |
| Use an external database | `... --set postgres.enabled=false --set db.host=<host>` |
| History | `helm history volleyscore -n volleyscore` |
| Roll back | `helm rollback volleyscore <revision> -n volleyscore` |

### How a bad release is handled

The Deployment uses a rolling update with `maxUnavailable: 0` and a readiness probe on `/ready`.
A broken image (for example a tag that does not exist) never becomes Ready, so the old pods keep
serving traffic. `helm rollback` restores the previous revision as a new revision.

Postgres runs as a StatefulSet with a `volumeClaimTemplate`, so its data (`data-postgres-0`)
survives pod restarts and even reinstalling the release.

## CI

Every pull request and every push to `main` runs four jobs in GitHub Actions:

1. **test**: ruff and unit tests.
2. **iac**: `terraform fmt`, `terraform validate` and a Trivy config scan.
3. **integration**: starts the Compose stack and runs the smoke test against it.
4. **image**: builds the image and scans it with Trivy. On `main` it is pushed to
   `ghcr.io/julpul/volleyscore` (linux/amd64).

## Roadmap

- [x] API with health, readiness and metrics endpoints
- [x] Multi-stage Docker image, Compose stack with Postgres
- [x] CI: lint, tests, smoke test, image scan, push to GHCR
- [x] Terraform: run it on AWS (EC2)
- [x] Kubernetes manifests, tested on kind (tag `k8s-plain`)
- [x] Helm chart: install, upgrade, rollback on kind
- [x] Gateway API with Envoy Gateway on kind
- [ ] Autoscaling (HPA) under k6 load
- [ ] Helm lint and kubeconform in CI
- [ ] Observability: Prometheus + Grafana (ServiceMonitor, RED dashboard, alert)
- [ ] Ansible: k3s and Envoy Gateway on EC2
- [ ] CD: GitHub Actions to AWS through OIDC, `helm upgrade` with rollback
